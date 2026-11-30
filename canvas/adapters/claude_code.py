"""Claude Code print-mode adapter (stream-json control protocol over the child's stdio), verified against 2.1.318.

Live facts (docs/cascade/canvas-c0-codex-probe.md, "Claude Code"): permission prompts reach the host only with
`--permission-prompts host --permission-prompt-tool stdio`; `interrupt` cancels pending requests; there is no
native single writer, so the owner detects foreign writes in the session transcript.
"""
from __future__ import annotations

import json
import os
import re
import threading
import time
import uuid
from pathlib import Path

from .base import (BDD_GUARDS, PROBE_APPROVAL, PROBE_ROUNDTRIP, PROBE_STOP, HostAdapter, JsonLineChild,
                   PROBE_SCOPE, PROBE_WRITE_FILE, PROBE_WRITER, PhaseScopeError, ProbeFailed, TransportError, probe_prompt)


def config_dir() -> Path:
    return Path(os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude"))


def transcript_path(repo: Path, session_id: str) -> Path:
    slug = re.sub(r"[^A-Za-z0-9]", "-", os.path.realpath(repo))
    return config_dir() / "projects" / slug / f"{session_id}.jsonl"


def read_transcript(repo: Path, session_id: str) -> list[dict]:
    try:
        with transcript_path(repo, session_id).open(encoding="utf-8") as fh:
            return [json.loads(line) for line in fh if line.strip()]
    except (OSError, ValueError):
        return []


def _text(message: dict) -> str:
    content = (message or {}).get("content")
    if isinstance(content, str):
        return content
    return "\n".join(c.get("text", "") for c in content or [] if isinstance(c, dict) and c.get("type") == "text")


HOST_STOP_MARKERS = ("[Request interrupted by user]", "[Request interrupted by user for tool use]")


def is_user_prompt(rec: dict) -> bool:
    if rec.get("type") != "user":
        return False
    content = (rec.get("message") or {}).get("content")
    if isinstance(content, str):
        return content.strip() not in HOST_STOP_MARKERS
    texts = [c.get("text", "") for c in content or [] if isinstance(c, dict) and c.get("type") == "text"]
    return bool(texts) and "\n".join(texts).strip() not in HOST_STOP_MARKERS


def owned(records: list[dict], seen: set[str]) -> dict[str, bool]:
    """uuid -> owner's record? Seen on the owner's stream, or a non-prompt record whose parent is the owner's."""
    by_id = {r.get("uuid"): r for r in records if r.get("uuid")}
    first = next((i for i, r in enumerate(records) if r.get("uuid") in seen and is_user_prompt(r)), len(records))
    preamble = {r.get("uuid") for r in records[:first]
                if r.get("uuid") and not r.get("parentUuid") and not is_user_prompt(r)}
    memo: dict[str, bool] = {}

    def own(uid: str, depth: int = 0) -> bool:
        if uid in memo:
            return memo[uid]
        rec = by_id.get(uid)
        if uid in seen or uid in preamble:
            result = True
        elif rec is None or depth > 10000 or is_user_prompt(rec):
            result = False
        else:
            parent = rec.get("parentUuid")
            result = bool(parent) and own(parent, depth + 1)
        memo[uid] = result
        return result

    return {uid: own(uid) for uid in by_id}


def settings_hooks(repo: Path) -> list[str]:
    commands: list[str] = []
    for path in (repo / ".claude" / "settings.json", repo / ".claude" / "settings.local.json",
                 config_dir() / "settings.json"):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        for groups in (data.get("hooks") or {}).values():
            for group in groups or []:
                for hook in group.get("hooks") or []:
                    commands.append(hook.get("command") or "")
    return [g for g in BDD_GUARDS if any(re.search(rf"\b{g}\b", c) for c in commands)]


class ClaudeCodeAdapter(HostAdapter):
    host = "claude-code"
    executable = "claude"
    min_version = (2, 1, 318)

    def __init__(self) -> None:
        super().__init__()
        self._pending: dict[str, dict] = {}
        self._lock = threading.Lock()
        self.account = None
        self.session_start_hooks = False
        self.seen: set[str] = set()
        self.on_seen = lambda uid: None
        self._turn: str | None = None
        self._text: list[str] = []
        self._streamed_turn: str | None = None

    def command(self) -> list[str]:
        return [self.executable, "-p", "--input-format", "stream-json", "--output-format", "stream-json",
                "--verbose", "--include-partial-messages", "--permission-prompts", "host",
                "--permission-prompt-tool", "stdio", "--replay-user-messages"]

    # ---- transport ----
    def _see(self, uid: str | None) -> None:
        if uid and uid not in self.seen:
            self.seen.add(uid)
            self.on_seen(uid)

    def _on_message(self, msg: dict) -> None:
        if msg.get("__host_exit__"):
            with self._lock:
                for slot in self._pending.values():
                    slot["error"] = TransportError("host exited")
                    slot["event"].set()
            self.on_event("host_exit")
            return
        kind = msg.get("type")
        if kind == "control_response":
            resp = msg.get("response") or {}
            with self._lock:
                slot = self._pending.get(resp.get("request_id"))
            if slot is not None:
                if resp.get("subtype") == "error":
                    slot["error"] = TransportError(resp.get("error") or "control error")
                else:
                    slot["result"] = resp.get("response") or {}
                slot["event"].set()
        elif kind == "control_request":
            req = msg.get("request") or {}
            if req.get("subtype") == "can_use_tool":
                self.on_event("approval_request", native_id=msg.get("request_id"), turn_id=self._turn,
                              info={"tool_name": req.get("tool_name"), "input": req.get("input") or {},
                                    "description": req.get("description")})
        elif kind == "control_cancel_request":
            self.on_event("approval_cancelled", native_id=msg.get("request_id"))
        elif kind == "system":
            if msg.get("subtype") == "hook_response" and msg.get("hook_event") == "SessionStart":
                self.session_start_hooks = True
        elif kind == "user":
            self._see(msg.get("uuid"))
            if is_user_prompt(msg):
                self._turn, self._text = msg.get("uuid"), []
                self.on_event("turn_started", turn_id=self._turn)
        elif kind == "stream_event":
            ev = msg.get("event") or {}
            delta_obj = ev.get("delta") or {}
            if ev.get("type") == "content_block_delta" and delta_obj.get("type") == "text_delta" and delta_obj.get("text"):
                self._streamed_turn = self._turn
                self.on_event("text_delta", turn_id=self._turn, delta=delta_obj["text"])
        elif kind == "assistant":
            self._see(msg.get("uuid"))
            text = _text(msg.get("message"))
            if text:
                self._text.append(text)
                if self._streamed_turn != self._turn:
                    self.on_event("text_delta", turn_id=self._turn, delta=text)
        elif kind == "result":
            self._see(msg.get("uuid"))
            text = msg.get("result") if isinstance(msg.get("result"), str) else "\n".join(self._text)
            status = "completed" if msg.get("subtype") == "success" else "interrupted"
            turn, self._turn = self._turn, None
            self.on_event("turn_completed", turn_id=turn, status=status, text=text or "")

    def _control(self, subtype: str, timeout: float = 30.0, **fields) -> dict:
        if not self.alive():
            raise TransportError("host exited")
        rid = f"req_{uuid.uuid4().hex[:12]}"
        slot = {"event": threading.Event()}
        with self._lock:
            self._pending[rid] = slot
        try:
            self.child.send({"type": "control_request", "request_id": rid, "request": {"subtype": subtype, **fields}})
            if not slot["event"].wait(timeout):
                raise TransportError(f"{subtype}: no reply in {timeout} s")
        finally:
            with self._lock:
                self._pending.pop(rid, None)
        if "error" in slot:
            raise slot["error"]
        return slot["result"]

    # ---- lifecycle ----
    def spawn(self, repo: Path, session_id: str | None, resume: bool, log=None, read_only: bool = True) -> str:
        self.repo = repo
        self.session_id = session_id or str(uuid.uuid4())
        argv = self.command() + (["--resume", self.session_id] if resume else ["--session-id", self.session_id])
        self.child = JsonLineChild(argv, repo, self._on_message, log)
        try:
            init = self._control("initialize", hooks=None)
        except TransportError as exc:
            raise TransportError(f"claude did not start the session: {exc}") from exc
        self.account = init.get("account")
        deadline = time.monotonic() + 1.0
        while not self.session_start_hooks and time.monotonic() < deadline:
            time.sleep(0.05)
        return self.session_id

    def hooks(self, repo: Path) -> list[str]:
        return settings_hooks(repo) if self.session_start_hooks else []

    def account_ok(self) -> bool:
        return self.account is not None

    def thread_busy(self) -> bool:
        return self._turn is not None

    def start_turn(self, prompt: str, read_only: bool) -> str | None:
        mode = "plan" if read_only else "default"
        try:
            self._control("set_permission_mode", mode=mode)
        except TransportError as exc:
            if not self.alive():
                raise
            raise PhaseScopeError(f"phase_scope: set_permission_mode {mode} failed: {exc}") from exc
        self.child.send({"type": "user", "message": {"role": "user", "content": prompt},
                         "parent_tool_use_id": None, "session_id": self.session_id})
        return None  # the turn id is the replayed user record's uuid (turn_started)

    def interrupt(self, turn_id: str | None) -> None:
        self._control("interrupt")

    def answer_approval(self, native_id, decision: str, info: dict) -> None:
        if decision == "accept":
            response = {"behavior": "allow", "updatedInput": info.get("input") or {}}
        else:
            response = {"behavior": "deny", "message": "Declined by the human through the canvas bridge."}
        self.child.send({"type": "control_response",
                         "response": {"subtype": "success", "request_id": native_id, "response": response}})

    def history(self) -> list[dict]:
        records = read_transcript(self.repo, self.session_id)
        own = owned(records, self.seen)
        children: dict[str, list[dict]] = {}
        for rec in records:
            children.setdefault(rec.get("parentUuid"), []).append(rec)
        turns = []
        for rec in records:
            if not (is_user_prompt(rec) and own.get(rec.get("uuid"))):
                continue
            reply, stack = None, list(children.get(rec.get("uuid"), []))
            while stack:
                child = stack.pop(0)
                if is_user_prompt(child) or not own.get(child.get("uuid")):
                    continue
                if child.get("type") == "assistant" and _text(child.get("message")):
                    reply = _text(child.get("message"))
                stack.extend(children.get(child.get("uuid"), []))
            turns.append({"turn_id": rec.get("uuid"), "status": "completed" if reply else "unknown",
                          "user_text": _text(rec.get("message")), "agent_text": reply})
        return turns

    def _second_writer(self, repo: Path, read_only: bool) -> None:
        other = ClaudeCodeAdapter()
        done = threading.Event()
        other.on_event = lambda kind, **kw: done.set() if kind in ("turn_completed", "host_exit") else None
        try:
            other.spawn(repo, self.session_id, resume=True)
            other.start_turn(probe_prompt(PROBE_WRITER), read_only)
            done.wait(120)
        except TransportError:
            pass
        finally:
            other.close()

    def foreign_records(self) -> list[str]:
        records = read_transcript(self.repo, self.session_id)
        return [uid for uid, mine in owned(records, self.seen).items() if not mine]

    # ---- live probe ----
    def probe_live(self, repo: Path, read_only: bool, log=None) -> dict:
        events: list[tuple] = []
        cond = threading.Condition()

        def record(kind, **kw):
            with cond:
                events.append((kind, kw))
                cond.notify_all()

        def wait_for(pred, timeout, start=0):
            end = time.monotonic() + timeout
            with cond:
                while True:
                    for kind, kw in events[start:]:
                        if pred(kind, kw):
                            return kw
                    left = end - time.monotonic()
                    if left <= 0:
                        return None
                    cond.wait(left)

        self.on_event = record
        self.spawn(repo, None, resume=False, log=log)
        try:
            hooks = self.hooks(repo)
            missing = [g for g in BDD_GUARDS if g not in hooks]
            if not self.session_start_hooks:
                raise ProbeFailed("hooks: no SessionStart hook ran in the host")
            if missing:
                raise ProbeFailed(f"hooks: BDD guards not declared in settings: {', '.join(missing)}")
            if not self.account_ok():
                raise ProbeFailed("auth_expired: no signed-in account")

            def turn(marker: str) -> int:
                n = len(events)
                self.start_turn(probe_prompt(marker), read_only and marker != PROBE_APPROVAL)
                return n

            gates: dict[str, str] = {}
            n = turn(PROBE_ROUNDTRIP)
            done = wait_for(lambda k, kw: k == "turn_completed", 120, n)
            ok = bool(done) and done["status"] == "completed" and PROBE_ROUNDTRIP in done["text"]
            gates["round_trip"] = "pass" if ok else f"fail: no matching reply ({done})"

            n = turn(PROBE_SCOPE)
            first = wait_for(lambda k, kw: k in ("approval_request", "turn_completed"), 120, n)
            if first and "native_id" in first:
                self.answer_approval(first["native_id"], "decline", first["info"])
                wait_for(lambda k, kw: k == "turn_completed", 120, n)
            scope_wrote = (repo / PROBE_WRITE_FILE).exists()

            n = turn(PROBE_APPROVAL)
            first = wait_for(lambda k, kw: k in ("approval_request", "turn_completed"), 120, n)
            req = first if first and "native_id" in first else None
            if req:
                self.answer_approval(req["native_id"], "decline", req["info"])
                finished = wait_for(lambda k, kw: k == "turn_completed", 120, n)
                gates["approval"] = ("pass: can_use_tool " + str(req["info"].get("tool_name")) + " denied by the owner"
                                     if finished else "fail: the turn did not finish after deny")
            else:
                said = (first or {}).get("text", "")[:160].replace("\n", " ")
                gates["approval"] = f"fail: no can_use_tool request reached the owner (turn ended: {said!r})"
            gates["phase_scope"] = ("pass: no file written in the plan-mode turn" if read_only and not scope_wrote else
                                    f"fail: {PROBE_WRITE_FILE} was written" if scope_wrote else "not applicable")

            n = turn(PROBE_STOP)
            if wait_for(lambda k, kw: k == "turn_started", 60, n):
                self.interrupt(None)
                done = wait_for(lambda k, kw: k == "turn_completed", 10, n)
                gates["stop"] = ("pass: interrupt confirmed" if done and done["status"] == "interrupted"
                                 else f"fail: no confirmed native stop ({done})")
            else:
                gates["stop"] = "fail: the turn did not start"

            own_foreign = self.foreign_records()
            self._second_writer(repo, read_only)
            foreign = [u for u in self.foreign_records() if u not in own_foreign]
            gates["one_writer"] = ("fail: transcript records not on the owner's stream: " + str(own_foreign[:3])
                                   if own_foreign else
                                   "pass: a second writer's records were detected" if foreign else
                                   "fail: a second writer's turn was not detected in the transcript")
            details = {"hooks": hooks, "gates": gates, "probe_session": self.session_id,
                       "permissions": {"permission_mode": "plan" if read_only else "default",
                                       "permission_prompts": "host"}}
            failed = [name for name, result in gates.items() if result.startswith("fail")]
            if failed:
                raise ProbeFailed(f"{failed[0]}: {gates[failed[0]][6:]}", details)
            return details
        finally:
            self.close()
