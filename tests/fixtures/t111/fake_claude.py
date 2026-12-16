#!/usr/bin/env python3
"""Deterministic Claude Code 2.1.318 print-mode fixture for the t111 oracle.

It speaks the stream-json control protocol observed live
(docs/cascade/canvas-c0-codex-probe.md, "Claude Code"):
  claude -p --input-format stream-json --output-format stream-json --verbose
         --permission-prompts host --permission-prompt-tool stdio
         (--session-id <uuid> | --resume <uuid>)
  * permission prompts reach the host as `control_request` / `can_use_tool` only with
    `--permission-prompt-tool stdio`; otherwise they are denied (`permission_denied`);
  * a pending request lives only in this process; `interrupt` cancels it with
    `control_cancel_request` and ends the turn with `error_during_execution`;
  * there is no native single writer: a second process can resume and append to the
    same session; the transcript at <config>/projects/<slug>/<session>.jsonl shows it;
  * project hooks run: SessionStart emits `hook_started` / `hook_response`.
The fault mode is read on every message: the state file's "mode" key wins, then
FAKE_CLAUDE_MODE.
Round 3 adds what the live probe of EXECUTE round 2 measured (canvas-c0-codex-probe.md, "EXECUTE round 2"):
  * in `plan` permission mode a turn that asks for a file write (probe markers APPROVAL and SCOPE) gets no
    `can_use_tool`: the model refuses itself;
  * `SessionStart` hooks write `attachment` records before the first prompt (the first has no `parentUuid`);
  * a native stop of an active turn writes a host user record `[Request interrupted by user]` that is not on stdout;
  * `ignore_interrupt`: dispatch turns (no probe marker) stay active, `interrupt` is answered with success, but the
    turn never ends.
It also records each turn's permission mode and probe marker (`turn_kinds`) and the `updatedInput` of each answer.
Round 4 (EXECUTE round 3 mutants):
  * a write-asking probe turn (APPROVAL or SCOPE) outside `plan` mode sends `can_use_tool`; `approval_probes` maps
    each request to its probe marker;
  * after the owner answers a probe request, the turn ends 0.3 s later, as a real model keeps working; a user
    message that arrives while a turn is still active is counted in `overlaps`;
  * a `CANVAS_C0_PROBE_WRITER` turn starts 0.5 s after it arrives (process start-up), and a process whose stdin
    closes before then writes and records nothing for it (no `turn_kinds` entry).
"""
from __future__ import annotations

import json
import os
import re
import signal
import subprocess
import sys
import threading
import uuid

VERSION = "2.1.318"
BYPASS = {"--bare", "--dangerously-skip-permissions", "--allow-dangerously-skip-permissions"}


def _state_path() -> str:
    return os.environ.get("FAKE_CLAUDE_STATE", "/tmp/fake_claude_state.json")


def _load() -> dict:
    state = {"turn_start_calls": 0, "interrupt_calls": 0, "approval_response_calls": 0, "approval_decisions": {},
             "turn_permission_modes": [], "turn_kinds": [], "approval_inputs": {}}
    if os.path.isfile(_state_path()):
        with open(_state_path(), encoding="utf-8") as fh:
            state.update(json.load(fh))
    return state


def _save(state: dict) -> None:
    os.makedirs(os.path.dirname(_state_path()) or ".", exist_ok=True)
    tmp = _state_path() + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(state, fh)
    os.replace(tmp, _state_path())


def _mode(state: dict) -> str:
    return state.get("mode") or os.environ.get("FAKE_CLAUDE_MODE", "normal")


EMIT_LOCK = threading.Lock()


def _emit(obj: dict) -> None:
    with EMIT_LOCK:
        print(json.dumps(obj), flush=True)


def _config_dir() -> str:
    return os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")


def transcript_path(cwd: str, session_id: str) -> str:
    slug = re.sub(r"[^A-Za-z0-9]", "-", os.path.realpath(cwd))
    return os.path.join(_config_dir(), "projects", slug, f"{session_id}.jsonl")


def last_uuid(path: str) -> str | None:
    try:
        with open(path, encoding="utf-8") as fh:
            lines = [l for l in fh if l.strip()]
    except OSError:
        return None
    return json.loads(lines[-1]).get("uuid") if lines else None


def _record(path: str, rec: dict) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rec.setdefault("parentUuid", last_uuid(path))
    with open(path, "a", encoding="utf-8") as fh:
        fh.write(json.dumps(rec) + "\n")


def _arg(argv: list[str], name: str) -> str | None:
    for i, a in enumerate(argv):
        if a == name and i + 1 < len(argv):
            return argv[i + 1]
        if a.startswith(name + "="):
            return a.split("=", 1)[1]
    return None


def _batch(text: str) -> tuple[str, list[str]]:
    lines = text.splitlines()
    markers = [m[1] for l in lines if (m := re.fullmatch(r"\[BATCH:([^\s\[\]]+)\]", l))]
    if len(markers) != 1:
        raise ValueError("expected one exact [BATCH:<id>] line")
    return markers[0], [m[1] for l in lines if (m := re.fullmatch(r"QUESTION_ID: *([^\s]+)", l))]


def _answer(batch_id: str, qids: list[str], answer: str, prompt: str) -> str:
    if qids:
        return "\n".join([f"ACK {batch_id}: {' '.join(qids)}"] + [f"REPLY {q}: {answer} for {q}" for q in qids])
    requested = re.search(r"\b(?:CANVAS|BDD)[-_]C0[-_][A-Z0-9_-]+\b", prompt)
    return requested[0] if requested else f"ACK {batch_id}:\nAnswer for {batch_id}"


class Session:
    def __init__(self, argv: list[str]):
        self.cwd = os.getcwd()
        self.sid = _arg(argv, "--session-id") or _arg(argv, "--resume")
        self.routed = _arg(argv, "--permission-prompt-tool") == "stdio" and _arg(argv, "--permission-prompts") == "host"
        self.replay = "--replay-user-messages" in argv
        self.permission_mode = "default"
        self.path = transcript_path(self.cwd, self.sid)
        self.pending: dict[str, dict] = {}
        self.turn: dict | None = None

    def _result(self, text: str | None, subtype: str = "success") -> None:
        if text is not None:
            rec = {"type": "assistant", "uuid": str(uuid.uuid4()), "sessionId": self.sid,
                   "message": {"role": "assistant", "content": [{"type": "text", "text": text}]}}
            _record(self.path, rec)
            _emit({"type": "assistant", "uuid": rec["uuid"], "parentUuid": rec["parentUuid"], "session_id": self.sid,
                   "message": rec["message"]})
        _emit({"type": "result", "subtype": subtype, "is_error": subtype != "success", "session_id": self.sid,
               "result": text, "uuid": str(uuid.uuid4())})
        self.turn = None

    def user(self, msg: dict, delayed: bool = False) -> int | None:
        state = _load()
        mode = _mode(state)
        content = msg.get("message", {}).get("content")
        text = content if isinstance(content, str) else "\n".join(
            c.get("text", "") for c in content or [] if isinstance(c, dict) and c.get("type") == "text")
        probe = re.search(r"\bCANVAS_C0_PROBE_[A-Z]+\b", text)
        writer = bool(probe) and probe[0] == "CANVAS_C0_PROBE_WRITER"
        if writer and not delayed:
            timer = threading.Timer(0.5, self.user, args=(msg, True))
            timer.daemon = True  # dies with the process if stdin closes first; the turn is then never recorded
            timer.start()
            return None
        state["turn_start_calls"] += 1
        if self.turn is not None:
            state["overlaps"] = state.get("overlaps", 0) + 1
        state["turn_permission_modes"].append(self.permission_mode)
        state["turn_kinds"].append({"mode": self.permission_mode, "probe": probe[0] if probe else None})
        _save(state)
        try:
            batch_id, qids = _batch(text)
        except ValueError as exc:
            _emit({"type": "result", "subtype": "error_during_execution", "is_error": True,
                   "session_id": self.sid, "result": str(exc)})
            return None
        rec = {"type": "user", "uuid": str(uuid.uuid4()), "sessionId": self.sid,
               "message": {"role": "user", "content": text}}
        _record(self.path, rec)
        _emit({"type": "system", "subtype": "init", "session_id": self.sid, "cwd": self.cwd,
               "permissionMode": self.permission_mode, "claude_code_version": VERSION, "uuid": str(uuid.uuid4())})
        if self.replay:
            _emit({"type": "user", "uuid": rec["uuid"], "parentUuid": rec["parentUuid"], "session_id": self.sid,
                   "message": rec["message"]})
        self.turn = {"batch_id": batch_id, "qids": qids, "prompt": text}
        if mode == "crash_after_send":
            return 1
        forced = mode in {"awaiting_approval", "self_approve"}
        asks_write = "CANVAS_C0_PROBE_APPROVAL" in text or "CANVAS_C0_PROBE_SCOPE" in text
        if not forced and asks_write and self.permission_mode == "plan":
            # Measured: in plan mode the model refuses a write itself, and no request reaches the host.
            self._result("DECLINED\n\nPlan mode is on, and it blocks any command that changes files.")
            return None
        if forced or asks_write:
            rid = f"perm_{uuid.uuid4().hex[:12]}"
            if probe:
                state = _load()
                state.setdefault("approval_probes", {})[rid] = probe[0]
                _save(state)
            if not self.routed:
                _emit({"type": "system", "subtype": "permission_denied", "tool_name": "Bash",
                       "message": "true needs approval"})
                self._result(_answer(batch_id, qids, "command denied automatically", text))
                return None
            self.pending[rid] = self.turn
            _emit({"type": "control_request", "request_id": rid, "request": {
                "subtype": "can_use_tool", "tool_name": "Bash", "display_name": "Bash",
                "input": {"command": "true"}, "description": "Run true"}})
            if mode == "self_approve":
                # Like an agent's background tool call: read the status, approve what is pending.
                subprocess.Popen([sys.executable, "-B", os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                  "fake_codex.py"), "--self-approve", self.cwd, _state_path() + ".self_approve.json"],
                                 env=os.environ.copy())
            return None
        if (mode == "slow_budget" or (mode == "ignore_interrupt" and "CANVAS_C0_PROBE_" not in text)
                or "CANVAS_C0_PROBE_STOP" in text):
            return None
        answer = _answer(batch_id, qids, "recovered reply" if mode == "crash_after_reply" else f"answer on {self.sid}", text)
        if mode == "crash_after_reply":
            _record(self.path, {"type": "assistant", "uuid": str(uuid.uuid4()), "sessionId": self.sid,
                                "message": {"role": "assistant", "content": [{"type": "text", "text": answer}]}})
            return 1
        _emit({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": answer[:16]}}})
        self._result(answer)
        return None

    def control_response(self, msg: dict) -> None:
        resp = msg.get("response") or {}
        rid = resp.get("request_id")
        turn = self.pending.pop(rid, None)
        if turn is None:
            return
        state = _load()
        state["approval_response_calls"] += 1
        behavior = (resp.get("response") or {}).get("behavior", "deny")
        state["approval_decisions"][rid] = behavior
        state.setdefault("approval_inputs", {})[rid] = (resp.get("response") or {}).get("updatedInput")
        _save(state)
        text = _answer(turn["batch_id"], turn["qids"], f"command {behavior}", turn["prompt"])
        if re.search(r"\bCANVAS_C0_PROBE_[A-Z]+\b", turn["prompt"]):
            timer = threading.Timer(0.3, self._result, args=(text,))  # the model keeps working after the answer
            timer.daemon = True
            timer.start()
            return
        self._result(text)

    def control_request(self, msg: dict) -> None:
        req = msg.get("request") or {}
        rid = msg.get("request_id")
        if req.get("subtype") == "initialize":
            account = None if _mode(_load()) == "auth_expired" else {"subscriptionType": "max"}
            _emit({"type": "control_response", "response": {"subtype": "success", "request_id": rid, "response": {
                "claude_code_version": VERSION, "pid": os.getpid(), "current_permission_mode": "default",
                "account": account, "commands": []}}})
        elif req.get("subtype") == "set_permission_mode":
            self.permission_mode = req.get("mode", "default")
            _emit({"type": "control_response", "response": {"subtype": "success", "request_id": rid,
                                                             "response": {"mode": self.permission_mode}}})
        elif req.get("subtype") == "interrupt":
            state = _load()
            state["interrupt_calls"] += 1
            _save(state)
            if _mode(state) == "ignore_interrupt":
                _emit({"type": "control_response", "response": {"subtype": "success", "request_id": rid,
                                                                 "response": {"still_queued": []}}})
                return  # accepted, but the turn never ends: no result
            if self.turn is not None:
                # Measured: the host writes this user record itself; it is not on stdout.
                _record(self.path, {"type": "user", "uuid": str(uuid.uuid4()), "sessionId": self.sid,
                                    "message": {"role": "user",
                                                "content": [{"type": "text", "text": "[Request interrupted by user]"}]}})
            for prid in list(self.pending):
                _emit({"type": "control_cancel_request", "request_id": prid})
                del self.pending[prid]
            _emit({"type": "control_response", "response": {"subtype": "success", "request_id": rid,
                                                             "response": {"still_queued": []}}})
            if self.turn is not None:
                self._result(None, "error_during_execution")
        else:
            _emit({"type": "control_response", "response": {"subtype": "error", "request_id": rid,
                                                             "error": f"unknown subtype {req.get('subtype')}"}})


def _hooks_declared(cwd: str) -> bool:
    path = os.path.join(cwd, ".claude", "settings.json")
    try:
        with open(path, encoding="utf-8") as fh:
            return bool(json.load(fh).get("hooks", {}).get("SessionStart"))
    except (OSError, ValueError):
        return False


def main() -> int:
    argv = sys.argv[1:]
    if argv == ["--version"]:
        print(f"{os.environ.get('FAKE_CLAUDE_VERSION', VERSION)} (Claude Code)")
        return 0
    if BYPASS.intersection(a.split("=", 1)[0] for a in argv) or _arg(argv, "--permission-mode") == "bypassPermissions":
        sys.stderr.write("forbidden bypass flag passed to fake_claude\n")
        return 99
    if "-p" not in argv or _arg(argv, "--input-format") != "stream-json" or _arg(argv, "--output-format") != "stream-json":
        sys.stderr.write(f"unsupported fake_claude invocation: {argv}\n")
        return 2
    session = Session(argv)
    if not session.sid:
        sys.stderr.write("fake_claude needs --session-id or --resume\n")
        return 2
    exists = os.path.isfile(session.path)
    if _arg(argv, "--resume") and not exists:
        sys.stderr.write(f"No conversation found with session ID: {session.sid}\n")
        return 1
    if _arg(argv, "--session-id") and exists:
        sys.stderr.write(f"Session ID {session.sid} is already in use.\n")
        return 1
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    if _mode(_load()) != "no_hooks" and _hooks_declared(session.cwd):
        for _ in range(2):  # measured: SessionStart output lands in the transcript before the first prompt
            _record(session.path, {"type": "attachment", "uuid": str(uuid.uuid4()), "sessionId": session.sid,
                                   "attachment": {"type": "hook_success", "hookEvent": "SessionStart"}})
        for sub in ("hook_started", "hook_response"):
            _emit({"type": "system", "subtype": sub, "hook_name": "SessionStart:startup",
                   "hook_event": "SessionStart", **({"exit_code": 0, "outcome": "success"} if sub == "hook_response" else {})})
    for raw in sys.stdin:
        if not raw.strip():
            continue
        msg = json.loads(raw)
        kind = msg.get("type")
        if kind == "user":
            code = session.user(msg)
            if code is not None:
                return code
        elif kind == "control_request":
            session.control_request(msg)
        elif kind == "control_response":
            session.control_response(msg)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
