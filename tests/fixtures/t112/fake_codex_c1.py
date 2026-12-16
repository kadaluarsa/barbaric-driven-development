#!/usr/bin/env python3
"""Deterministic Codex CLI 0.171.0 app-server fixture for the t112 (C1) oracle.

Extends the C0 Codex JSON-RPC protocol with:
  * multi-chunk `item/agentMessage/delta` streaming notifications (optional `stream_delay_s` in state);
  * optional `checkpoint_graph_b64` or `checkpoint_malformed` appended as `GRAPH_JSON_BASE64: ...` on turn completion;
  * fault modes read from the state file (`normal`, `awaiting_approval`, `auth_expired`, `slow_budget`).
"""
from __future__ import annotations

import base64
import json
import os
import re
import signal
import sys
import time

VERSION = "0.171.0"
BYPASS_FLAGS = {"--bare", "--dangerously-bypass-approvals-and-sandbox", "--yolo"}
OWN_TURNS: set[str] = set()
PENDING: dict[int, dict] = {}
NEXT_REQ = 0


def _state_path() -> str:
    return os.environ.get("FAKE_CODEX_STATE", "/tmp/fake_codex_c1_state.json")


def _load() -> dict:
    state = {
        "mode": "normal",
        "threads": {},
        "turns": {},
        "turn_start_calls": 0,
        "interrupt_calls": 0,
        "approval_decisions": {},
        "writers": {},
        "next_thread": 1,
        "next_turn": 1,
        "stream_delay_s": 0.03,
        "checkpoint_graph_b64": "",
        "checkpoint_malformed": False,
        "checkpoint_consumed": False,
    }
    p = _state_path()
    if os.path.isfile(p):
        with open(p, encoding="utf-8") as fh:
            state.update(json.load(fh))
    return state


def _save(state: dict) -> None:
    p = _state_path()
    os.makedirs(os.path.dirname(p) or ".", exist_ok=True)
    tmp = f"{p}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(state, fh)
    os.replace(tmp, p)


def _alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def _emit(obj: dict) -> None:
    print(json.dumps(obj), flush=True)


def _reply(rid, **result) -> None:
    _emit({"id": rid, "result": result})


def _error(rid, code: int, msg: str) -> None:
    _emit({"id": rid, "error": {"code": code, "message": msg}})


def _event(method: str, **params) -> None:
    _emit({"method": method, "params": params})


def _batch(prompt: str) -> tuple[str, list[str]]:
    bm = re.search(r"^\[BATCH:([^\]]+)\]$", prompt, re.M)
    if not bm:
        raise ValueError("missing [BATCH:id] marker")
    qids = re.findall(r"^QUESTION_ID:\s*(\S+)$", prompt, re.M)
    return bm[1], qids


def _writer_err(state: dict, tid: str) -> str | None:
    holder = state.setdefault("writers", {}).get(tid)
    if holder and holder != os.getpid() and _alive(holder):
        return f"thread {tid} already has an active writer"
    return None


def _handle_start_turn(state: dict, rid, params: dict) -> bool:
    state["turn_start_calls"] += 1
    tid = params.get("threadId")
    if tid not in state["threads"]:
        _error(rid, -32602, f"thread not found: {tid}")
        return True
    if (err := _writer_err(state, tid)):
        _error(rid, -32600, err)
        return True
    mode = state.get("mode", "normal")
    if mode == "auth_expired":
        _save(state)
        _error(rid, -32001, "auth_expired: re-login required")
        return True
    prompt = "\n".join(e.get("text", "") for e in params.get("input") or [] if e.get("type") == "text")
    try:
        batch_id, qids = _batch(prompt)
    except ValueError as exc:
        _error(rid, -32602, str(exc))
        return True

    state["writers"][tid] = os.getpid()
    turn_id = f"turn_{state['next_turn']}"
    state["next_turn"] += 1
    user_item = {"id": f"item_u_{turn_id}", "type": "userMessage",
                 "content": [{"type": "text", "text": prompt, "text_elements": []}]}
    turn = {"id": turn_id, "threadId": tid, "status": "inProgress", "items": [user_item]}
    state["turns"][turn_id] = turn
    state["threads"][tid]["turns"].append(turn_id)
    OWN_TURNS.add(turn_id)
    _save(state)

    started = {**turn, "items": []}
    _reply(rid, turn=started)
    _event("turn/started", threadId=tid, turn=started)
    _event("item/started", threadId=tid, turnId=turn_id, item=user_item)
    _event("item/completed", threadId=tid, turnId=turn_id, item=user_item)

    if mode == "awaiting_approval" or "CANVAS_C0_PROBE_APPROVAL" in prompt:
        global NEXT_REQ
        req_id = NEXT_REQ
        NEXT_REQ += 1
        PENDING[req_id] = {"threadId": tid, "turnId": turn_id, "batch_id": batch_id, "qids": qids}
        _emit({"id": req_id, "method": "item/commandExecution/requestApproval",
               "params": {"threadId": tid, "turnId": turn_id, "command": ["touch", "canvas-c0-probe-write.txt"],
                          "reason": "approval probe"}})
        return True
    if mode == "slow_budget" or "CANVAS_C0_PROBE_STOP" in prompt:
        return True

    if "CANVAS_C0_PROBE_ROUNDTRIP" in prompt:
        text = "CANVAS_C0_PROBE_ROUNDTRIP"
    else:
        lines = [f"ACK {batch_id}: {' '.join(qids)}"]
        for qid in qids:
            lines.append(f"REPLY {qid}: streamed answer on {tid} for {qid}")
        if state.get("checkpoint_malformed") and not state.get("checkpoint_consumed"):
            lines.append("GRAPH_JSON_BASE64: " + base64.b64encode(b'{"schema_version":1,"broken":true}').decode())
            state["checkpoint_consumed"] = True
        elif state.get("checkpoint_graph_b64") and not state.get("checkpoint_consumed"):
            lines.append("GRAPH_JSON_BASE64: " + state["checkpoint_graph_b64"])
            state["checkpoint_consumed"] = True
        text = "\n".join(lines)

    agent_item = {"id": f"item_a_{turn_id}", "type": "agentMessage", "text": text}
    turn["status"] = "completed"
    turn["items"].append(agent_item)
    _save(state)

    _event("item/started", threadId=tid, turnId=turn_id, item={**agent_item, "text": ""})
    delay = float(state.get("stream_delay_s") or 0.0)
    chunks = [text[i:i + 24] for i in range(0, len(text), 24)] or [text]
    for ch in chunks:
        _event("item/agentMessage/delta", threadId=tid, turnId=turn_id, itemId=agent_item["id"], delta=ch)
        if delay > 0 and "CANVAS_C0_PROBE_" not in prompt:
            time.sleep(delay)
    _event("item/completed", threadId=tid, turnId=turn_id, item=agent_item)
    _event("turn/completed", threadId=tid, turn=turn)
    return True


def _release() -> None:
    state = _load()
    for tid_turn in OWN_TURNS:
        t = state["turns"].get(tid_turn)
        if t and t["status"] == "inProgress":
            t["status"] = "interrupted"
    for tid in [k for k, pid in state.get("writers", {}).items() if pid == os.getpid()]:
        del state["writers"][tid]
    _save(state)


def _serve() -> int:
    if BYPASS_FLAGS.intersection(a.split("=", 1)[0] for a in sys.argv[1:]):
        sys.stderr.write("forbidden bypass flag\n")
        return 99
    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        msg = json.loads(raw)
        if "method" not in msg and "id" in msg:
            info = PENDING.pop(msg["id"], None)
            if info:
                state = _load()
                dec = (msg.get("result") or {}).get("decision", "decline")
                state["approval_decisions"][str(msg["id"])] = dec
                turn = state["turns"][info["turnId"]]
                text = (f"ACK {info['batch_id']}: {' '.join(info['qids'])}\n" +
                        "\n".join(f"REPLY {q}: approval {dec}" for q in info["qids"])) if info["qids"] else f"DECLINED ({dec})"
                item = {"id": f"item_a_{info['turnId']}", "type": "agentMessage", "text": text}
                turn["status"] = "completed"
                turn["items"].append(item)
                _save(state)
                _event("serverRequest/resolved", requestId=msg["id"])
                _event("item/completed", threadId=info["threadId"], turnId=info["turnId"], item=item)
                _event("turn/completed", threadId=info["threadId"], turn=turn)
            continue
        method, rid, params = msg.get("method", ""), msg.get("id"), msg.get("params") or {}
        if method == "initialized":
            continue
        state = _load()
        if method == "initialize":
            _reply(rid, userAgent=f"fake-codex-c1/{VERSION}")
        elif method == "account/read":
            _reply(rid, account=None if state.get("mode") == "auth_expired" else {"type": "plus"})
        elif method == "hooks/list":
            hooks = [{"command": f"python3 .claude/hooks/{g}.py", "enabled": True}
                     for g in ("hop_guard", "bash_guard", "sign_ok", "stop_guard", "preserve", "seam")]
            _reply(rid, data=[{"cwd": (params.get("cwds") or ["."])[0], "hooks": hooks}])
        elif method == "thread/start":
            tid = f"thr_{state['next_thread']}"
            state["next_thread"] += 1
            sb = {"type": "readOnly" if params.get("sandbox") == "read-only" else "workspaceWrite"}
            state["threads"][tid] = {"id": tid, "cwd": params.get("cwd") or os.getcwd(), "turns": []}
            state["writers"][tid] = os.getpid()
            _save(state)
            _reply(rid, thread={"id": tid, "cwd": state["threads"][tid]["cwd"]},
                   approvalPolicy=params.get("approvalPolicy", "on-request"), sandbox=sb)
        elif method == "thread/resume":
            tid = params.get("threadId")
            if tid not in state["threads"]:
                _error(rid, -32602, f"thread not found: {tid}")
            elif (err := _writer_err(state, tid)):
                _error(rid, -32600, err)
            else:
                state["writers"][tid] = os.getpid()
                _save(state)
                _reply(rid, thread={"id": tid, "cwd": state["threads"][tid]["cwd"]},
                       approvalPolicy="on-request", sandbox={"type": "readOnly"})
        elif method == "thread/read":
            tid = params.get("threadId")
            turns = [state["turns"][t] for t in state["threads"].get(tid, {}).get("turns", [])]
            active = any(t["status"] == "inProgress" for t in turns)
            _reply(rid, thread={"id": tid, "status": {"type": "active" if active else "idle"}})
        elif method == "thread/turns/list":
            tid = params.get("threadId")
            turns = [state["turns"][t] for t in state["threads"].get(tid, {}).get("turns", [])]
            _reply(rid, data=turns, nextCursor=None)
        elif method == "turn/start":
            if not _handle_start_turn(state, rid, params):
                return 0
        elif method == "turn/interrupt":
            state["interrupt_calls"] += 1
            tid, turn_id = params.get("threadId"), params.get("turnId")
            turn = state["turns"].get(turn_id)
            if turn and turn["status"] == "inProgress":
                turn["status"] = "interrupted"
                _save(state)
                _reply(rid)
                _event("turn/completed", threadId=tid, turn=turn)
            else:
                _save(state)
                _error(rid, -32602, "no active turn")
        else:
            _error(rid, -32601, f"unknown method {method}")
    return 0


def main() -> int:
    if "--version" in sys.argv[1:]:
        print(f"codex-cli {os.environ.get('FAKE_CODEX_VERSION', VERSION)}")
        return 0
    if sys.argv[1:2] == ["app-server"]:
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        try:
            return _serve()
        finally:
            _release()
    sys.stderr.write(f"unsupported fake_codex_c1 args: {sys.argv[1:]}\n")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
