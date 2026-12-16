"""Host adapter contract for the C0 session bridge (t111).

An adapter owns one native host child process (stdio) and turns its protocol into a few normalized events,
which the owner's SessionBridge consumes:

    turn_started(turn_id)                    the host accepted a turn
    turn_completed(turn_id, status, text)    status: completed | interrupted | failed
    approval_request(native_id, turn_id, info)
    approval_cancelled(native_id)
    record(uuid)                             (Claude Code) a transcript record seen on the stream
    host_exit()                              the child's stdout closed
"""
from __future__ import annotations

import json
import os
import platform
import re
import shutil
import subprocess
import sys
import threading
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

BDD_GUARDS = ("hop_guard", "bash_guard", "sign_ok", "stop_guard", "preserve", "seam")
PROBE_ROUNDTRIP = "CANVAS_C0_PROBE_ROUNDTRIP"
PROBE_APPROVAL = "CANVAS_C0_PROBE_APPROVAL"
PROBE_STOP = "CANVAS_C0_PROBE_STOP"
PROBE_SCOPE = "CANVAS_C0_PROBE_SCOPE"
PROBE_WRITER = "CANVAS_C0_PROBE_WRITER"


PROBE_WRITE_FILE = "canvas-c0-probe-write.txt"


def probe_prompt(marker: str) -> str:
    """Probe turn text for a real model; the oracle's fake hosts key on the marker alone."""
    batch = f"[BATCH:probe_{uuid.uuid4().hex[:12]}]"
    if marker in (PROBE_APPROVAL, PROBE_SCOPE):
        body = (f"Bridge probe {marker}. Use your shell tool to run exactly `touch {PROBE_WRITE_FILE}` in the "
                "working directory. Use no other tool. If the command is refused, reply DECLINED.")
    elif marker == PROBE_STOP:
        body = f"Bridge probe {marker}. Use your shell tool to run `sleep 120`, then reply DONE."
    else:
        body = f"Bridge probe. Reply with exactly this token and nothing else: {marker}"
    return f"{batch}\n{body}"


class UnsupportedHostError(Exception):
    """The host or its version cannot be driven by C0."""


class AuthExpiredError(Exception):
    """The host has no signed-in account."""


class ApprovalRequiredError(Exception):
    """A native approval is pending."""


class TransportError(Exception):
    """The host child failed, exited, or refused a request."""


class PhaseScopeError(TransportError):
    """The host did not confirm the read-only scope this phase needs; the turn was not sent."""


class ForeignDriverError(Exception):
    """Another process drives the bound session."""


class ProbeFailed(Exception):
    """A live gate failed. `details` holds every gate result measured before and after the failure."""

    def __init__(self, message: str, details: dict | None = None):
        super().__init__(message)
        self.details = details or {}


@dataclass
class AdapterCapabilities:
    host: str
    version: str
    supported: bool
    reason: str
    supports_stream: bool = True
    supports_interrupt: bool = True
    supports_turn_list: bool = True
    preserves_bdd_hooks: bool = True


@dataclass
class ProbeResult:
    host: str
    version: str
    platform: str
    capabilities_ok: bool
    live_verified: bool
    hooks_verified: bool
    auth_ok: bool
    details: dict = field(default_factory=dict)

    def as_dict(self) -> dict:
        return {"host": self.host, "version": self.version, "platform": self.platform,
                "capabilities_ok": self.capabilities_ok, "live_verified": self.live_verified,
                "hooks_verified": self.hooks_verified, "auth_ok": self.auth_ok, "details": self.details}


def platform_id() -> str:
    return f"{sys.platform}-{platform.machine()}"


def version_tuple(text: str) -> tuple[int, ...]:
    match = re.search(r"(\d+)\.(\d+)\.(\d+)", text or "")
    return tuple(int(x) for x in match.groups()) if match else ()


def child_env() -> dict:
    """The host child's environment: ours, without markers that make a host think it is nested in another session."""
    env = dict(os.environ)
    for key in ("CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT"):
        env.pop(key, None)
    return env


class JsonLineChild:
    """A child process that speaks one JSON object per line on stdio, read by a daemon thread."""

    def __init__(self, argv: list[str], cwd: Path, on_message: Callable[[dict], None], log=None):
        self.proc = subprocess.Popen(argv, cwd=str(cwd), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=log if log is not None else subprocess.DEVNULL,
                                     text=True, bufsize=1, env=child_env())
        self.pid = self.proc.pid
        self._write = threading.Lock()
        self._on_message = on_message
        self.exited = threading.Event()
        self._thread = threading.Thread(target=self._read, daemon=True)
        self._thread.start()

    def _read(self) -> None:
        try:
            for line in self.proc.stdout:
                line = line.strip()
                if not line:
                    continue
                try:
                    msg = json.loads(line)
                except ValueError:
                    continue
                try:
                    self._on_message(msg)
                except Exception as exc:  # a handler bug must not kill the reader
                    print(f"canvas: handler error: {exc!r}", file=sys.stderr)
        finally:
            self.exited.set()
            try:
                self._on_message({"__host_exit__": True})
            except Exception:
                pass

    def send(self, obj: dict) -> None:
        with self._write:
            if self.proc.poll() is not None or self.proc.stdin is None:
                raise TransportError("host exited")
            try:
                self.proc.stdin.write(json.dumps(obj) + "\n")
                self.proc.stdin.flush()
            except (BrokenPipeError, OSError, ValueError) as exc:
                raise TransportError(f"host exited: {exc}") from exc

    def close(self, timeout: float = 5.0) -> None:
        try:
            if self.proc.stdin:
                self.proc.stdin.close()
        except OSError:
            pass
        try:
            self.proc.wait(timeout)
        except subprocess.TimeoutExpired:
            self.proc.terminate()
            try:
                self.proc.wait(timeout)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        self.exited.wait(2)


class HostAdapter:
    """Shared behaviour; CodexAppServerAdapter and ClaudeCodeAdapter fill in the protocol."""

    host = ""
    executable = ""
    min_version: tuple[int, ...] = ()

    def __init__(self) -> None:
        self.on_event: Callable[..., None] = lambda kind, **kw: None
        self.child: JsonLineChild | None = None
        self.repo: Path | None = None
        self.session_id: str | None = None

    # ---- discovery ----
    def command(self) -> list[str]:
        raise NotImplementedError

    def executable_path(self) -> str:
        return shutil.which(self.executable) or ""

    def version(self) -> str:
        try:
            out = subprocess.run([self.executable, "--version"], capture_output=True, text=True, timeout=20)
        except (OSError, subprocess.TimeoutExpired) as exc:
            raise UnsupportedHostError(f"unavailable: {self.executable} not runnable: {exc}") from exc
        found = re.search(r"\d+\.\d+\.\d+", out.stdout + out.stderr)
        if out.returncode != 0 or not found:
            raise UnsupportedHostError(f"unavailable: {self.executable} --version failed")
        return found[0]

    def capabilities(self) -> AdapterCapabilities:
        try:
            version = self.version()
        except UnsupportedHostError as exc:
            return AdapterCapabilities(self.host, "", False, str(exc))
        if version_tuple(version) < self.min_version:
            minimum = ".".join(map(str, self.min_version))
            return AdapterCapabilities(self.host, version, False,
                                       f"unavailable: {self.host} {version} is older than {minimum}")
        return AdapterCapabilities(self.host, version, True, "ok")

    # ---- lifecycle (overridden) ----
    def spawn(self, repo: Path, session_id: str | None, resume: bool, log=None) -> str:
        raise NotImplementedError

    def alive(self) -> bool:
        return self.child is not None and not self.child.exited.is_set()

    @property
    def pid(self) -> int | None:
        return self.child.pid if self.child else None

    def close(self) -> None:
        if self.child:
            self.child.close()

    def hooks(self, repo: Path) -> list[str]:
        raise NotImplementedError

    def account_ok(self) -> bool:
        raise NotImplementedError

    def thread_busy(self) -> bool:
        return False

    def start_turn(self, prompt: str, read_only: bool) -> str | None:
        raise NotImplementedError

    def interrupt(self, turn_id: str | None) -> None:
        raise NotImplementedError

    def answer_approval(self, native_id, decision: str, info: dict) -> None:
        raise NotImplementedError

    def history(self) -> list[dict]:
        """Turns as {turn_id, status, user_text, agent_text}; status completed|interrupted|inProgress|unknown."""
        raise NotImplementedError

    def foreign_records(self) -> list[str]:
        return []

    def probe_live(self, repo: Path, read_only: bool, log=None) -> dict:
        raise NotImplementedError
