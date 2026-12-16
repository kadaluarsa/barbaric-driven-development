"""BridgeOwner: one detached process per repository that holds the host child's stdio (t111, C0).

The CLI talks to it over `.cascade/canvas/owner.sock` (mode 0600), one JSON request and one JSON response per
connection. A pending native approval lives only as long as the host process that issued it, so the owner must
outlive every CLI call. A request from a process whose ancestry contains the host child is refused
(`self_approval_refused`); only `status` stays readable.
"""
from __future__ import annotations

import fcntl
import json
import os
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

from .adapters import make_adapter
from .adapters.base import TransportError
from .bridge import SessionBridge, read_only_phase
from .queue import FeedbackQueue

READ_ONLY_OPS = {"hello", "status", "events"}
_IN_DIR_LOCK = threading.Lock()


def canvas_dir(repo: Path) -> Path:
    return repo / ".cascade" / "canvas"


def ensure_state_dir(repo: Path) -> Path:
    """Create `.cascade/canvas/` and, once, its own `.gitignore` (`*`): local state and secrets stay out of git in any
    repository, whatever its own ignore rules (t117). An existing `.gitignore` there is never read or replaced."""
    directory = canvas_dir(repo)
    directory.mkdir(parents=True, exist_ok=True)
    try:
        fd = os.open(directory / ".gitignore", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
    except FileExistsError:
        return directory
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write("*\n")
    return directory


@contextmanager
def in_dir(path: Path):
    """Unix socket paths are limited to ~104 bytes; bind and connect by a short relative name."""
    with _IN_DIR_LOCK:
        old = os.getcwd()
        os.chdir(path)
        try:
            yield
        finally:
            os.chdir(old)


# ---------- client side ----------
def request(repo: Path, payload: dict, timeout: float | None = 30.0) -> dict | None:
    """Send one request to the running owner. None when no owner answers."""
    directory = canvas_dir(repo)
    if not (directory / "owner.sock").exists():
        return None
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        with in_dir(directory):
            sock.connect("owner.sock")
    except OSError:
        sock.close()
        return None
    try:
        sock.settimeout(timeout)
        sock.sendall((json.dumps(payload) + "\n").encode())
        data = b""
        while not data.endswith(b"\n"):
            chunk = sock.recv(65536)
            if not chunk:
                break
            data += chunk
    except OSError as exc:
        return {"error": f"owner did not answer: {exc}"}
    finally:
        sock.close()
    try:
        return json.loads(data.decode() or "null")
    except ValueError:
        return {"error": "owner sent an invalid response"}


def launch(repo: Path, host: str, mode: str, session: str | None, timeout: float = 25.0) -> dict:
    """Start a detached owner and wait for its one-line ready report on a private pipe."""
    directory = ensure_state_dir(repo)
    read_fd, write_fd = os.pipe()
    log = open(directory / "owner.log", "ab")
    argv = [sys.executable, "-m", "canvas.owner", "--repo", str(repo), "--host", host, "--mode", mode,
            "--ready-fd", str(write_fd)]
    if session:
        argv += ["--session", session]
    # The owner runs with the target repository as cwd; give it this package's location so `-m canvas.owner`
    # resolves for any target repository, not only the one that holds canvas/.
    env = dict(os.environ)
    package_root = str(Path(__file__).resolve().parent.parent)
    env["PYTHONPATH"] = package_root + (os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else "")
    try:
        proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log, cwd=str(repo), env=env,
                                start_new_session=True, pass_fds=(write_fd,), close_fds=True)
    finally:
        os.close(write_fd)
        log.close()
    data = b""
    deadline = time.monotonic() + timeout
    with os.fdopen(read_fd, "rb") as pipe:
        os.set_blocking(pipe.fileno(), False)
        while time.monotonic() < deadline:
            try:
                chunk = pipe.read()
            except BlockingIOError:
                chunk = None
            if chunk:
                data += chunk
                if data.endswith(b"\n"):
                    break
            elif chunk == b"":
                break
            time.sleep(0.02)
    try:
        report = json.loads(data.decode() or "null")
    except ValueError:
        report = None
    if not report:
        if proc.poll() is None:
            proc.kill()
        return {"error": "owner did not start; see .cascade/canvas/owner.log"}
    return report


# ---------- peer identity ----------
def peer_pid(conn: socket.socket) -> int | None:
    try:
        if sys.platform == "darwin":
            return struct.unpack("i", conn.getsockopt(0, 0x002, 4))[0]  # SOL_LOCAL, LOCAL_PEERPID
        so_peercred = getattr(socket, "SO_PEERCRED", 17)
        return struct.unpack("3i", conn.getsockopt(socket.SOL_SOCKET, so_peercred, struct.calcsize("3i")))[0]
    except OSError:
        return None


def ancestry(pid: int) -> list[int]:
    chain, seen = [], set()
    while pid and pid > 1 and pid not in seen:
        seen.add(pid)
        chain.append(pid)
        try:
            out = subprocess.run(["ps", "-o", "ppid=", "-p", str(pid)], capture_output=True, text=True, timeout=5)
            pid = int(out.stdout.strip() or 0)
        except (OSError, ValueError, subprocess.TimeoutExpired):
            break
    return chain


# ---------- owner ----------
class BridgeOwner:
    def __init__(self, repo: Path, host: str):
        self.repo = repo
        self.host = host
        self.dir = ensure_state_dir(repo)
        self.queue = FeedbackQueue(self.dir / "bridge.db")
        self.epoch = uuid.uuid4().hex
        self.log = open(self.dir / "owner.log", "ab", buffering=0)
        self.bridge: SessionBridge | None = None
        self.server: socket.socket | None = None
        self.stopping = threading.Event()
        self.lock_fh = None
        self.locked = False

    def acquire(self) -> None:
        self.lock_fh = open(self.dir / "bridge.lock", "a")
        try:
            fcntl.flock(self.lock_fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise TransportError("busy: another process holds .cascade/canvas/bridge.lock") from exc
        self.locked = True

    def open_session(self, mode: str, session: str | None) -> str:
        adapter = make_adapter(self.host)
        if mode == "connect":
            binding = self.queue.binding(session or "")
            if not binding or binding["host"] != self.host or binding["repo"] != str(self.repo):
                raise TransportError(f"foreign session: {session} is not bound to this repository for {self.host}")
            if hasattr(adapter, "seen"):
                adapter.seen = self.queue.seen()
        self.bridge = SessionBridge(self.repo, adapter, self.queue, self.epoch)
        sid = adapter.spawn(self.repo, session, resume=(mode == "connect"), log=self.log,
                            read_only=read_only_phase(self.repo))
        if mode == "start":
            self.queue.bind(sid, self.host, str(self.repo))
        return sid

    def listen(self) -> None:
        for stale in ("owner.sock",):
            try:
                (self.dir / stale).unlink()
            except FileNotFoundError:
                pass
        old = os.umask(0o077)
        try:
            self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            with in_dir(self.dir):
                self.server.bind("owner.sock")
                os.chmod("owner.sock", 0o600)
        finally:
            os.umask(old)
        self.server.listen(16)
        (self.dir / "owner.pid").write_text(str(os.getpid()))

    def serve(self) -> None:
        self.server.settimeout(0.5)
        while not self.stopping.is_set():
            try:
                conn, _ = self.server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle, args=(conn,), daemon=True).start()
        self.shutdown()

    def _handle(self, conn: socket.socket) -> None:
        with conn:
            try:
                data = b""
                while not data.endswith(b"\n"):
                    chunk = conn.recv(65536)
                    if not chunk:
                        break
                    data += chunk
                req = json.loads(data.decode() or "{}")
                resp = self.dispatch(req, peer_pid(conn))
            except Exception as exc:
                resp = {"error": f"owner error: {exc!r}"}
            try:
                conn.sendall((json.dumps(resp) + "\n").encode())
            except OSError:
                pass
        if resp.get("stopping"):
            self.stopping.set()

    def dispatch(self, req: dict, pid: int | None) -> dict:
        op = req.get("op")
        bridge = self.bridge
        if op not in READ_ONLY_OPS:
            host_pid = bridge.adapter.pid if bridge else None
            if pid is None or (host_pid and host_pid in ancestry(pid)):
                return {"error": "self_approval_refused: the request comes from the managed host session",
                        "code": "self_approval_refused"}
        if op == "hello":
            return {"owner_pid": os.getpid(), "session_id": bridge.session_id, "host": self.host,
                    "host_alive": bridge.adapter.alive(), "host_pid": bridge.adapter.pid}
        if op == "events":
            return bridge.events(int(req.get("since_seq") or 0))
        if op == "tick":
            return bridge.tick(float(req.get("now") or time.time()), req.get("budget"))
        if op == "approve":
            return bridge.approve(req["request"], req["decision"])
        if op == "cancel":
            return bridge.cancel(req["message"])
        if op == "reconcile":
            return bridge.reconcile(self.log)
        if op == "pause":
            self.queue.set_flag("paused", "1")
            return {"status": "paused"}
        if op == "resume":
            for name in ("paused", "budget_exhausted", "foreign_driver"):
                self.queue.set_flag(name, None)
            for uid in bridge.adapter.foreign_records():  # the human reviewed them: adopt
                bridge.adapter.seen.add(uid)
                self.queue.add_seen(uid)
            return {"status": "resumed"}
        if op == "stop":
            return {"status": "stopped", "owner_pid": os.getpid(), "stopping": True}
        return {"error": f"unknown op {op!r}"}

    def shutdown(self) -> None:
        if not self.locked:
            return
        if self.bridge:
            try:
                self.bridge.adapter.close()
            except Exception:
                pass
        for name in ("owner.sock", "owner.pid"):
            try:
                (self.dir / name).unlink()
            except FileNotFoundError:
                pass
        if self.server:
            self.server.close()
        if self.lock_fh:
            fcntl.flock(self.lock_fh, fcntl.LOCK_UN)
            self.lock_fh.close()


def main(argv: list[str] | None = None) -> int:
    import argparse
    ap = argparse.ArgumentParser(prog="canvas.owner")
    ap.add_argument("--repo", required=True)
    ap.add_argument("--host", required=True)
    ap.add_argument("--mode", choices=("start", "connect"), required=True)
    ap.add_argument("--session")
    ap.add_argument("--ready-fd", type=int, required=True)
    args = ap.parse_args(argv)
    ready = os.fdopen(args.ready_fd, "w")

    def report(obj: dict) -> None:
        ready.write(json.dumps(obj) + "\n")
        ready.flush()
        ready.close()

    owner = BridgeOwner(Path(args.repo), args.host)
    try:
        owner.acquire()
        sid = owner.open_session(args.mode, args.session)
        owner.listen()
    except Exception as exc:
        report({"error": str(exc)})
        owner.shutdown()
        return 1
    signal.signal(signal.SIGTERM, lambda *_: owner.stopping.set())
    report({"session_id": sid, "owner_pid": os.getpid(), "host": args.host, "status": "running"})
    owner.serve()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
