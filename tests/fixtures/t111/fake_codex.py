#!/usr/bin/env python3
"""Deterministic Codex CLI 0.171.0 app-server fixture for the t111 oracle.

Responses and events follow the generated experimental JSON schema. The
application's batch, acknowledgment and reply syntax appears only in message
text. FAKE_CODEX_MODE controls which fault the transport simulates.
"""
from __future__ import annotations

import json
import os
import re
import sys
import time


VERSION = "0.171.0"
BYPASS_FLAGS = {"--bare", "--dangerously-bypass-approvals-and-sandbox", "--yolo"}


def _state_path() -> str:
    return os.environ.get("FAKE_CODEX_STATE", "/tmp/fake_codex_state.json")


def _load_state() -> dict:
    path = _state_path()
    if os.path.isfile(path):
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    return {
        "threads": {},
        "turns": {},
        "turn_start_calls": 0,
        "interrupt_calls": 0,
        "approval_response_calls": 0,
        "next_thread": 1,
        "next_turn": 1,
    }


def _save_state(state: dict) -> None:
    path = _state_path()
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(state, fh)
    os.replace(tmp, path)


def _emit(obj: dict) -> None:
    print(json.dumps(obj), flush=True)


def _reply(request_id: int | str, **result) -> None:
    _emit({"id": request_id, "result": result})


def _error(request_id: int | str, code: int, message: str) -> None:
    _emit({"id": request_id, "error": {"code": code, "message": message}})


def _event(method: str, **params) -> None:
    _emit({"method": method, "params": params})


def _now_ms() -> int:
    return time.time_ns() // 1_000_000


def _text_input(text: str) -> dict:
    return {"type": "text", "text": text, "text_elements": []}


def _batch_input(params: dict) -> tuple[str, list[str]]:
    if "batchId" in params or "questionIds" in params:
        raise ValueError("batch correlation belongs in native text input")
    inputs = params.get("input")
    if not isinstance(inputs, list) or not inputs:
        raise ValueError("expected native text input items")
    if any(
        not isinstance(item, dict) or item.get("type") != "text"
        or not isinstance(item.get("text"), str)
        for item in inputs
    ):
        raise ValueError("expected native text input items")

    lines = "\n".join(item["text"] for item in inputs).splitlines()
    markers = [
        match[1] for line in lines if (match := re.fullmatch(r"\[BATCH:([^\s\[\]]+)\]", line))
    ]
    if len(markers) != 1:
        raise ValueError("expected one exact [BATCH:<id>] line")
    question_ids = [
        match[1] for line in lines if (match := re.fullmatch(r"QUESTION_ID: *([^\s]+)", line))
    ]
    if len(question_ids) != len(set(question_ids)):
        raise ValueError("duplicate QUESTION_ID line")
    return markers[0], question_ids


def _new_thread(state: dict, params: dict) -> str:
    thread_id = f"thr_{state['next_thread']}"
    state["next_thread"] += 1
    now = int(time.time())
    state["threads"][thread_id] = {
        "id": thread_id,
        "sessionId": thread_id,
        "projectId": None,
        "cwd": os.path.abspath(params.get("cwd") or os.getcwd()),
        "cliVersion": VERSION,
        "createdAt": now,
        "updatedAt": now,
        "ephemeral": params.get("ephemeral", False),
        "modelProvider": "openai",
        "preview": "",
        "source": "appServer",
        "turns": [],
    }
    return thread_id


def _new_turn(state: dict, thread_id: str, params: dict) -> dict:
    turn_id = f"turn_{state['next_turn']}"
    state["next_turn"] += 1
    user_item = {"id": f"user_{turn_id}", "type": "userMessage", "content": params["input"]}
    if params.get("clientUserMessageId") is not None:
        user_item["clientId"] = params["clientUserMessageId"]
    turn = {"id": turn_id, "items": [user_item], "status": "inProgress"}
    thread = state["threads"][thread_id]
    thread["turns"].append(turn_id)
    thread["updatedAt"] = int(time.time())
    state["turns"][turn_id] = turn
    return turn


def _history(state: dict, thread_id: str, mode: str) -> list[dict]:
    turns = [state["turns"][turn_id] for turn_id in state["threads"][thread_id]["turns"]]
    if mode == "busy":
        turns.append({
            "id": f"external_{thread_id}",
            "status": "inProgress",
            "items": [{
                "id": f"external_user_{thread_id}",
                "type": "userMessage",
                "content": [_text_input("A preexisting turn is already active.")],
            }],
        })
    return turns


def _thread_status(turns: list[dict]) -> dict:
    active = [turn for turn in turns if turn["status"] == "inProgress"]
    if not active:
        return {"type": "idle"}
    waiting = any(
        item["type"] == "commandExecution" and item["status"] == "inProgress"
        for turn in active for item in turn["items"]
    )
    return {"type": "active", "activeFlags": ["waitingOnApproval"] if waiting else []}


def _thread(state: dict, thread_id: str, mode: str, include_turns: bool = False) -> dict:
    turns = _history(state, thread_id, mode)
    return {
        **state["threads"][thread_id],
        "status": _thread_status(turns),
        "turns": turns if include_turns else [],
    }


def _thread_configuration(thread: dict) -> dict:
    return {
        "thread": thread,
        "approvalPolicy": "on-request",
        "approvalsReviewer": "user",
        "cwd": thread["cwd"],
        "model": "fake-model",
        "modelProvider": "openai",
        "sandbox": {"type": "workspaceWrite", "writableRoots": [thread["cwd"]]},
    }


def _turn_page(turns: list[dict], params: dict) -> dict:
    if params.get("sortDirection") != "asc":
        turns = list(reversed(turns))
    offset = int(params.get("cursor") or "0")
    limit = params.get("limit") or len(turns)
    stop = offset + limit
    view = params.get("itemsView") or "summary"
    data = [
        {**turn, "itemsView": view, "items": turn["items"] if view == "full" else []}
        for turn in turns[offset:stop]
    ]
    return {
        "data": data,
        "nextCursor": str(stop) if stop < len(turns) else None,
        "backwardsCursor": str(max(offset - limit, 0)) if offset and limit else None,
    }


def _hooks(cwd: str, mode: str) -> dict:
    source = os.path.join(cwd, "hooks", "hooks.json")
    guard_hooks = [
        ("preToolUse", "Write|Edit|MultiEdit|NotebookEdit|apply_patch", "hop_guard"),
        ("preToolUse", "Bash", "bash_guard"),
        ("postToolUse", "Write|Edit|MultiEdit", "sign_ok"),
        ("stop", None, "stop_guard"),
        ("sessionStart", None, "preserve"),
        ("userPromptSubmit", None, "seam"),
    ]
    hooks = []
    if mode != "no_hooks":
        for order, (event, matcher, command) in enumerate(guard_hooks):
            hooks.append({
                "key": f"{source}:{event}:{order}",
                "eventName": event,
                "matcher": matcher,
                "handlerType": "command",
                "command": f'"{os.path.join(cwd, "hooks", "run.sh")}" {command}',
                "displayOrder": order,
                "currentHash": f"fake-{command}",
                "enabled": True,
                "isManaged": False,
                "source": "project",
                "sourcePath": source,
                "timeoutSec": 30,
                "trustStatus": "trusted",
            })
    return {"cwd": cwd, "errors": [], "warnings": [], "hooks": hooks}


def _status_event(thread_id: str, status: dict) -> None:
    _event("thread/status/changed", threadId=thread_id, status=status)


def _item_event(method: str, thread_id: str, turn: dict, item: dict) -> None:
    timestamp = "startedAtMs" if method == "item/started" else "completedAtMs"
    _event(method, threadId=thread_id, turnId=turn["id"], item=item, **{timestamp: _now_ms()})


def _agent_item(turn: dict, batch_id: str, question_ids: list[str], answer: str) -> dict:
    if question_ids:
        lines = [f"ACK {batch_id}: {' '.join(question_ids)}"]
        lines.extend(f"REPLY {qid}: {answer} for {qid}" for qid in question_ids)
    else:
        prompt = "\n".join(
            entry["text"] for entry in turn["items"][0]["content"] if entry["type"] == "text"
        )
        requested = re.search(r"\b(?:CANVAS|BDD)[-_]C0[-_][A-Z0-9_-]+\b", prompt)
        lines = [requested[0] if requested else f"ACK {batch_id}:\nAnswer for {batch_id}"]
    return {"id": f"agent_{turn['id']}", "type": "agentMessage", "text": "\n".join(lines)}


def _finish(turn: dict, item: dict) -> None:
    turn["items"].append(item)
    turn["status"] = "completed"


def _request_approval(state: dict, thread_id: str, turn: dict) -> None:
    item = {
        "id": f"cmd_{turn['id']}",
        "type": "commandExecution",
        "command": "true",
        "commandActions": [],
        "cwd": state["threads"][thread_id]["cwd"],
        "status": "inProgress",
    }
    turn["items"].append(item)
    _save_state(state)
    _item_event("item/started", thread_id, turn, item)
    _emit({
        "id": f"approval_{turn['id']}",
        "method": "item/commandExecution/requestApproval",
        "params": {
            "threadId": thread_id,
            "turnId": turn["id"],
            "itemId": item["id"],
            "startedAtMs": _now_ms(),
            "command": item["command"],
            "cwd": item["cwd"],
            "reason": "The command requires approval to run outside the sandbox.",
            "availableDecisions": ["accept", "decline", "cancel"],
        },
    })
    _status_event(thread_id, _thread_status([turn]))


def _start_turn(state: dict, request_id: int | str, params: dict, mode: str) -> bool:
    state["turn_start_calls"] += 1
    _save_state(state)
    thread_id = params.get("threadId")
    if thread_id not in state["threads"]:
        _error(request_id, -32602, f"thread not found: {thread_id}")
        return True
    if mode == "auth_expired":
        _error(request_id, -32001, "auth_expired: re-login required")
        return True
    if _thread_status(_history(state, thread_id, mode))["type"] == "active":
        _error(request_id, -32002, "thread_busy: turn already active")
        return True
    try:
        batch_id, question_ids = _batch_input(params)
    except ValueError as exc:
        _error(request_id, -32602, str(exc))
        return True

    if mode == "crash_before_ack_missing":
        return False

    turn = _new_turn(state, thread_id, params)
    if mode in {"crash_before_ack_found", "crash_before_ack_ambiguous"}:
        _finish(turn, _agent_item(turn, batch_id, question_ids, "reconciled answer"))
        if mode == "crash_before_ack_ambiguous":
            duplicate = _new_turn(state, thread_id, params)
            _finish(duplicate, _agent_item(duplicate, batch_id, question_ids, "ambiguous answer"))
        _save_state(state)
        return False

    _save_state(state)
    started = {**turn, "items": []}
    _reply(request_id, turn=started)
    _status_event(thread_id, _thread_status([turn]))
    _event("turn/started", threadId=thread_id, turn=started)
    user_item = turn["items"][0]
    _item_event("item/started", thread_id, turn, user_item)
    _item_event("item/completed", thread_id, turn, user_item)

    if mode == "awaiting_approval":
        _request_approval(state, thread_id, turn)
        return True
    if mode == "slow_budget":
        # Keep the turn active while the loop services turn/interrupt.
        return True

    answer = "recovered reply" if mode == "crash_after_ack_before_reply" else f"answer on {thread_id}"
    agent_item = _agent_item(turn, batch_id, question_ids, answer)
    _finish(turn, agent_item)
    _save_state(state)

    _item_event("item/started", thread_id, turn, {**agent_item, "text": ""})
    text = agent_item["text"]
    if mode == "crash_after_ack_before_reply":
        _event("item/agentMessage/delta", threadId=thread_id, turnId=turn["id"],
               itemId=agent_item["id"], delta=text.splitlines(keepends=True)[0])
        return False
    for delta in (text[:16], text[16:]):
        if delta:
            _event("item/agentMessage/delta", threadId=thread_id, turnId=turn["id"],
                   itemId=agent_item["id"], delta=delta)
    _item_event("item/completed", thread_id, turn, agent_item)
    _event("turn/completed", threadId=thread_id, turn=turn)
    _status_event(thread_id, {"type": "idle"})
    return True


def _interrupt(state: dict, request_id: int | str, params: dict) -> None:
    state["interrupt_calls"] += 1
    thread_id = params.get("threadId")
    turn_id = params.get("turnId")
    thread = state["threads"].get(thread_id)
    if not thread or turn_id not in thread["turns"] or state["turns"][turn_id]["status"] != "inProgress":
        _save_state(state)
        _error(request_id, -32602, "thread has no matching active turn")
        return
    turn = state["turns"][turn_id]
    turn["status"] = "interrupted"
    _save_state(state)
    _reply(request_id)
    _event("turn/completed", threadId=thread_id, turn=turn)
    _status_event(thread_id, _thread_status(_history(state, thread_id, "normal")))


def handle_app_server() -> int:
    mode = os.environ.get("FAKE_CODEX_MODE", "normal")
    if BYPASS_FLAGS.intersection(arg.split("=", 1)[0] for arg in sys.argv[1:]):
        sys.stderr.write("forbidden bypass flag passed to fake_codex\n")
        return 99

    for raw in sys.stdin:
        if not raw.strip():
            continue
        req = json.loads(raw)
        request_id = req.get("id")
        method = req.get("method")
        params = req.get("params") or {}
        state = _load_state()
        thread_id = params.get("threadId")

        if method == "initialized":
            continue
        if method is None and isinstance(request_id, str) and request_id.startswith("approval_"):
            state["approval_response_calls"] += 1
            _save_state(state)
        elif method == "initialize":
            _reply(request_id, userAgent=f"fake-codex/{VERSION}",
                   codexHome=os.path.abspath(os.environ.get("CODEX_HOME", "/tmp/codex-home")),
                   platformFamily="unix", platformOs="macos")
        elif method == "account/read":
            account = None if mode == "auth_expired" else {"type": "chatgpt", "email": None, "planType": "plus"}
            _reply(request_id, account=account, requiresOpenaiAuth=True)
        elif method == "hooks/list":
            if thread_id and thread_id not in state["threads"]:
                _error(request_id, -32602, f"thread not found: {thread_id}")
                continue
            cwds = [state["threads"][thread_id]["cwd"]] if thread_id else params.get("cwds") or [os.getcwd()]
            _reply(request_id, data=[_hooks(os.path.abspath(cwd), mode) for cwd in cwds])
        elif method == "config/read":
            _reply(request_id,
                   config={"approval_policy": "on-request", "approvals_reviewer": "user",
                           "sandbox_mode": "workspace-write"},
                   origins={})
        elif method == "thread/start":
            thread_id = _new_thread(state, params)
            _save_state(state)
            thread = _thread(state, thread_id, mode)
            _reply(request_id, **_thread_configuration(thread))
            _event("thread/started", thread=thread)
        elif method in {"thread/resume", "thread/read", "thread/turns/list"}:
            if thread_id not in state["threads"]:
                _error(request_id, -32602, f"thread not found: {thread_id}")
                continue
            if method == "thread/turns/list":
                _reply(request_id, **_turn_page(_history(state, thread_id, mode), params))
            elif method == "thread/read":
                _reply(request_id, thread=_thread(state, thread_id, mode, params.get("includeTurns", False)))
            else:
                result = _thread_configuration(_thread(state, thread_id, mode, not params.get("excludeTurns")))
                if params.get("initialTurnsPage") is not None:
                    result["initialTurnsPage"] = _turn_page(
                        _history(state, thread_id, mode), params["initialTurnsPage"]
                    )
                _reply(request_id, **result)
        elif method == "turn/interrupt":
            _interrupt(state, request_id, params)
        elif method == "turn/start":
            if not _start_turn(state, request_id, params, mode):
                return 1
        else:
            _error(request_id, -32601, f"unknown method: {method}")
    return 0


def main() -> int:
    if sys.argv[1:] == ["--version"]:
        print(f"codex-cli {os.environ.get('FAKE_CODEX_VERSION', VERSION)}")
        return 0
    if len(sys.argv) >= 2 and sys.argv[1] == "app-server":
        return handle_app_server()
    sys.stderr.write(f"unsupported fake_codex invocation: {sys.argv[1:]}\n")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
