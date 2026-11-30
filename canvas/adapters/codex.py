"""Codex CLI app-server adapter (JSON-RPC over the child's stdio), verified against 0.171.0.

Live facts (docs/cascade/canvas-c0-codex-probe.md): one writer per thread across processes ("already has an
active writer"); a pending approval lives only as long as the app-server process that issued it; per-turn
`sandboxPolicy` sets the phase scope.
"""
from __future__ import annotations

import itertools
import os
import re
import threading
import time
import uuid
from pathlib import Path

from .base import (BDD_GUARDS, PROBE_APPROVAL, PROBE_ROUNDTRIP, PROBE_STOP, PROBE_WRITE_FILE, AuthExpiredError,
                   HostAdapter, JsonLineChild, ProbeFailed, TransportError, UnsupportedHostError, probe_prompt)

THREAD_BUSY = -32002
AUTH_EXPIRED = -32001


class RpcError(TransportError):
    def __init__(self, code: int, message: str):
        super().__init__(message)
        self.code = code


class CodexAppServerAdapter(HostAdapter):
    host = "codex"
    executable = "codex"
    min_version = (0, 171, 0)

    def __init__(self) -> None:
        super().__init__()
        self._ids = itertools.count(1)
        self._pending: dict[int, dict] = {}
        self._lock = threading.Lock()
        self.thread_config: dict = {}
        self._agent_text: dict[str, str] = {}

    def command(self) -> list[str]:
        return [self.executable, "app-server"]

    # ---- transport ----
    def _on_message(self, msg: dict) -> None:
        if msg.get("__host_exit__"):
            with self._lock:
                for slot in self._pending.values():
                    slot["error"] = RpcError(-1, "host exited")
                    slot["event"].set()
            self.on_event("host_exit")
            return
        if "method" not in msg and "id" in msg:
            with self._lock:
                slot = self._pending.get(msg["id"])
            if slot is not None:
                if "error" in msg:
                    err = msg["error"] or {}
                    slot["error"] = RpcError(err.get("code", -1), err.get("message", "error"))
                else:
                    slot["result"] = msg.get("result") or {}
                slot["event"].set()
            return
        method, params = msg.get("method", ""), msg.get("params") or {}
        if "id" in msg:  # a server request
            if method.endswith("requestApproval") or method in ("execCommandApproval", "applyPatchApproval"):
                self.on_event("approval_request", native_id=msg["id"], turn_id=params.get("turnId"),
                              info={"method": method, "command": params.get("command"), "reason": params.get("reason"),
                                    "cwd": params.get("cwd")})
            return
        if method == "turn/started":
            self.on_event("turn_started", turn_id=(params.get("turn") or {}).get("id"))
        elif method == "item/agentMessage/delta":
            delta = params.get("delta") or ""
            if delta:
                self.on_event("text_delta", turn_id=params.get("turnId"), delta=delta)
        elif method == "item/completed":
            item = params.get("item") or {}
            if item.get("type") == "agentMessage":
                self._agent_text[params.get("turnId")] = item.get("text") or ""
        elif method == "turn/completed":
            turn = params.get("turn") or {}
            tid = turn.get("id")
            text = self._agent_text.pop(tid, None)
            if text is None:
                texts = [i.get("text", "") for i in turn.get("items") or [] if i.get("type") == "agentMessage"]
                text = texts[-1] if texts else ""
            status = {"completed": "completed", "interrupted": "interrupted"}.get(turn.get("status"), "failed")
            self.on_event("turn_completed", turn_id=tid, status=status, text=text)
        elif method == "serverRequest/resolved":
            self.on_event("approval_cancelled", native_id=params.get("requestId"))

    def _request(self, method: str, params: dict | None = None, timeout: float = 30.0) -> dict:
        if not self.alive():
            raise TransportError("host exited")
        rid = next(self._ids)
        slot = {"event": threading.Event()}
        with self._lock:
            self._pending[rid] = slot
        try:
            self.child.send({"id": rid, "method": method, "params": params or {}})
            if not slot["event"].wait(timeout):
                raise TransportError(f"{method}: no reply in {timeout} s")
        finally:
            with self._lock:
                self._pending.pop(rid, None)
        if "error" in slot:
            raise slot["error"]
        return slot["result"]

    def _initialize(self) -> None:
        self._request("initialize", {"clientInfo": {"name": "bdd-canvas", "version": "0.1"},
                                     "capabilities": {"experimentalApi": True}})
        self.child.send({"method": "initialized"})

    def _spawn_child(self, repo: Path, log=None) -> None:
        self.repo = repo
        self.child = JsonLineChild(self.command(), repo, self._on_message, log)
        self._initialize()

    # ---- lifecycle ----
    def spawn(self, repo: Path, session_id: str | None, resume: bool, log=None, read_only: bool = True) -> str:
        self._spawn_child(repo, log)
        if resume:
            result = self._request("thread/resume", {"threadId": session_id})
            cwd = (result.get("thread") or {}).get("cwd") or result.get("cwd") or ""
            if os.path.realpath(cwd) != os.path.realpath(repo):
                self.close()
                raise TransportError(f"foreign session: thread {session_id} belongs to {cwd}, not {repo}")
        else:
            result = self._request("thread/start", {"cwd": str(repo), "approvalPolicy": "on-request",
                                                    "sandbox": "read-only" if read_only else "workspace-write"})
        self.thread_config = {k: result.get(k) for k in ("approvalPolicy", "approvalsReviewer", "sandbox")}
        self.session_id = (result.get("thread") or {}).get("id") or session_id
        return self.session_id

    def hooks(self, repo: Path) -> list[str]:
        result = self._request("hooks/list", {"cwds": [str(repo)]})
        commands = [h.get("command") or "" for entry in result.get("data") or [] for h in entry.get("hooks") or []
                    if h.get("enabled", True)]
        return [g for g in BDD_GUARDS if any(re.search(rf"\b{g}\b", c) for c in commands)]

    def account_ok(self) -> bool:
        return (self._request("account/read").get("account")) is not None

    def thread_busy(self) -> bool:
        thread = self._request("thread/read", {"threadId": self.session_id, "includeTurns": False}).get("thread") or {}
        return (thread.get("status") or {}).get("type") == "active"

    def start_turn(self, prompt: str, read_only: bool) -> str | None:
        params = {"threadId": self.session_id, "input": [{"type": "text", "text": prompt, "text_elements": []}]}
        if read_only:
            params["sandboxPolicy"] = {"type": "readOnly"}
        try:
            result = self._request("turn/start", params)
        except RpcError as exc:
            if exc.code == AUTH_EXPIRED:
                raise AuthExpiredError(str(exc)) from exc
            raise
        return (result.get("turn") or {}).get("id")

    def interrupt(self, turn_id: str | None) -> None:
        self._request("turn/interrupt", {"threadId": self.session_id, "turnId": turn_id})

    def answer_approval(self, native_id, decision: str, info: dict) -> None:
        self.child.send({"id": native_id, "result": {"decision": decision}})

    def history(self) -> list[dict]:
        turns, cursor = [], None
        while True:
            params = {"threadId": self.session_id, "itemsView": "full", "sortDirection": "asc", "limit": 50}
            if cursor:
                params["cursor"] = cursor
            page = self._request("thread/turns/list", params)
            for turn in page.get("data") or []:
                items = turn.get("items") or []
                user = "\n".join(c.get("text", "") for i in items if i.get("type") == "userMessage"
                                 for c in i.get("content") or [] if c.get("type") == "text")
                agent = [i.get("text", "") for i in items if i.get("type") == "agentMessage"]
                turns.append({"turn_id": turn.get("id"), "status": turn.get("status"), "user_text": user,
                              "agent_text": agent[-1] if agent else None})
            cursor = page.get("nextCursor")
            if not cursor:
                return turns

    # ---- live probe ----
    def probe_live(self, repo: Path, read_only: bool, log=None) -> dict:
        events: list[tuple] = []
        cond = threading.Condition()

        def record(kind, **kw):
            with cond:
                events.append((kind, kw))
                cond.notify_all()

        def wait_for(pred, timeout):
            end = time.monotonic() + timeout
            with cond:
                while True:
                    for kind, kw in events:
                        if pred(kind, kw):
                            return kw
                    left = end - time.monotonic()
                    if left <= 0:
                        return None
                    cond.wait(left)

        self.on_event = record
        self._spawn_child(repo, log)
        try:
            hooks = self.hooks(repo)
            missing = [g for g in BDD_GUARDS if g not in hooks]
            if missing:
                raise ProbeFailed(f"hooks: BDD guards not loaded by the host: {', '.join(missing)}")
            if not self.account_ok():
                raise ProbeFailed("auth_expired: no signed-in account")
            result = self._request("thread/start", {"cwd": str(repo), "approvalPolicy": "on-request",
                                                    "sandbox": "read-only" if read_only else "workspace-write"})
            self.session_id = result["thread"]["id"]
            sandbox = result.get("sandbox") or {}
            if read_only and sandbox.get("type") != "readOnly":
                raise ProbeFailed(f"phase_scope: host did not apply a read-only sandbox: {sandbox}")

            def turn(marker: str) -> str:
                return self.start_turn(probe_prompt(marker), read_only)

            gates: dict[str, str] = {}
            t1 = turn(PROBE_ROUNDTRIP)
            done = wait_for(lambda k, kw: k == "turn_completed" and kw["turn_id"] == t1, 120)
            ok = bool(done) and done["status"] == "completed" and PROBE_ROUNDTRIP in (done["text"] or "")
            gates["round_trip"] = "pass" if ok else f"fail: no matching reply ({done})"

            t2 = turn(PROBE_APPROVAL)
            req = wait_for(lambda k, kw: k == "approval_request" and kw["turn_id"] == t2, 120)
            if req:
                self.answer_approval(req["native_id"], "decline", req["info"])
                finished = wait_for(lambda k, kw: k == "turn_completed" and kw["turn_id"] == t2, 120)
                gates["approval"] = "pass: declined by the owner" if finished else "fail: no turn end after decline"
            else:
                gates["approval"] = "fail: no native approval request reached the owner"
            wrote = (repo / PROBE_WRITE_FILE).exists()
            gates["phase_scope"] = ("fail: " + PROBE_WRITE_FILE + " was written" if wrote else
                                    "pass: no file written" if read_only else "not applicable")

            t3 = turn(PROBE_STOP)
            time.sleep(0.2)
            self.interrupt(t3)
            done = wait_for(lambda k, kw: k == "turn_completed" and kw["turn_id"] == t3, 10)
            gates["stop"] = ("pass: interrupt confirmed" if done and done["status"] == "interrupted"
                             else f"fail: no confirmed native stop in 10 s ({done})")

            writer = self._second_writer(repo)
            gates["one_writer"] = ("pass: " + writer) if "active writer" in writer else f"fail: {writer}"
            details = {"hooks": hooks, "gates": gates, "probe_thread": self.session_id,
                       "permissions": {**self.thread_config, "sandbox": sandbox,
                                       "approvalPolicy": result.get("approvalPolicy")}}
            failed = [name for name, res in gates.items() if res.startswith("fail")]
            if failed:
                raise ProbeFailed(f"{failed[0]}: {gates[failed[0]][6:]}", details)
            return details
        finally:
            self.close()

    def _second_writer(self, repo: Path) -> str:
        other = CodexAppServerAdapter()
        try:
            other._spawn_child(repo)
            other._request("thread/resume", {"threadId": self.session_id})
            return "resumed"
        except TransportError as exc:
            return str(exc)
        finally:
            other.close()


def unsupported(version: str) -> UnsupportedHostError:
    return UnsupportedHostError(f"unavailable: codex {version} lacks thread/turns/list (needs 0.171.0 or later)")
