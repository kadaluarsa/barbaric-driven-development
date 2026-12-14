"""`python3 -m canvas` — the C0 session bridge CLI (t111). Each call prints one JSON object; errors exit nonzero.

`submit`, `status` and `probe` run in this process; every call that touches the host goes through the owner.
No call writes hop-state.md, envelope.md, tests/inv/*, the signature ledger or a frozen oracle.
"""
from __future__ import annotations

import argparse
import fcntl
import http.client
import json
import os
import subprocess
import sys
import time
import urllib.parse
import uuid
from pathlib import Path

from . import capture as cap_mod
from . import owner as owner_mod
from . import server as server_mod
from . import specgraph as spec_mod
from .adapters import HOSTS, make_adapter
from .adapters.base import ProbeFailed, ProbeResult, TransportError, UnsupportedHostError, platform_id
from .bridge import context, hop_state, read_only_phase
from .context import read_context
from .evidence import DEFAULT_TIMEOUT_S, EvidenceError, collect_evidence, read_evidence_bundle
from .queue import ConflictError, FeedbackQueue, PayloadTooLargeError, QueueOverflowError
from .store import CanvasStore, StoreError


NO_SERVER = "no canvas server is running for this repository; start one with `bdd canvas serve`"
PRINT_HINT = "run `bdd canvas open --print` and open the URL yourself"
LAUNCH_WAIT_S = 3.0


class CliError(Exception):
    def __init__(self, message: str, **extra):
        super().__init__(message)
        self.extra = extra


class _JsonParser(argparse.ArgumentParser):
    def error(self, message: str):
        raise CliError(message)


def out(obj: dict) -> int:
    print(json.dumps(obj))
    return 1 if obj.get("error") is not None else 0


def probe_file(repo: Path, host: str) -> Path:
    return owner_mod.canvas_dir(repo) / f"probe-{host}.json"


def queue_for(repo: Path) -> FeedbackQueue:
    return FeedbackQueue(owner_mod.ensure_state_dir(repo) / "bridge.db")


def require_host(host: str):
    if host not in HOSTS:
        raise CliError(f"unavailable: unknown host {host!r} (supported: {', '.join(HOSTS)})")
    return make_adapter(host)


def require_evidence(repo: Path, host: str) -> None:
    adapter = require_host(host)
    caps = adapter.capabilities()
    if not caps.supported:
        raise CliError(caps.reason)
    try:
        evidence = json.loads(probe_file(repo, host).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise CliError(f"no_live_probe: run `probe --host {host} --live` first") from None
    if not evidence.get("live_verified"):
        raise CliError(f"no_live_probe: the last {host} probe did not pass")
    current = {"version": caps.version, "platform": platform_id(), "repo": str(repo),
               "executable": adapter.executable_path()}
    changed = [k for k, v in current.items() if evidence.get(k) != v]
    if changed:
        detail = ", ".join(f"{k} {evidence.get(k)!r} -> {current[k]!r}" for k in changed)
        raise CliError(f"stale_probe: live evidence no longer matches ({detail}); run the live probe again")
    if read_only_phase(repo) and not evidence.get("read_only"):
        raise CliError("stale_probe: live evidence comes from a phase that allows writes (phase scope not shown); "
                       "run the live probe again in this phase")


def owner_call(repo: Path, payload: dict, timeout: float | None = 30.0) -> dict:
    resp = owner_mod.request(repo, payload, timeout)
    if resp is None:
        raise CliError("no_owner: no bridge owner is running for this repository; run start or connect")
    return resp


# ---------- subcommands ----------
def cmd_probe(args, repo: Path) -> dict:
    adapter = require_host(args.host)
    caps = adapter.capabilities()
    if not caps.supported:
        raise CliError(caps.reason, capabilities_ok=False)
    result = ProbeResult(args.host, caps.version, platform_id(), True, False, False, False)
    if not args.live:
        return result.as_dict()
    try:
        details = adapter.probe_live(repo, read_only_phase(repo))
    except (ProbeFailed, TransportError) as exc:
        try:
            probe_file(repo, args.host).unlink()
        except FileNotFoundError:
            pass
        result.details = getattr(exc, "details", {}) or {}
        raise CliError(f"live probe failed: {exc}", **result.as_dict()) from None
    result.live_verified = result.hooks_verified = result.auth_ok = True
    result.details = details
    record = {**result.as_dict(), "repo": str(repo), "executable": adapter.executable_path(),
              "read_only": read_only_phase(repo),
              "probed_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    path = owner_mod.ensure_state_dir(repo) / probe_file(repo, args.host).name
    path.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    return record


def _maybe_start_server(args, repo: Path, res: dict) -> dict:
    if not args.serve or "error" in res:
        return res
    srv = server_mod.launch_server(repo, port=args.port, auto_open=args.open, auto_dispatch=True)
    if "error" in srv:
        raise CliError(srv["error"])
    return {**res, "server": srv, "open": server_mod.OPEN_HINT}


def cmd_start(args, repo: Path) -> dict:
    running = owner_mod.request(repo, {"op": "hello"})
    if running and "error" not in running:
        raise CliError(f"busy: an owner already runs for this repository (pid {running['owner_pid']})")
    require_evidence(repo, args.host)
    return _maybe_start_server(args, repo, owner_mod.launch(repo, args.host, "start", None))


def cmd_connect(args, repo: Path) -> dict:
    running = owner_mod.request(repo, {"op": "hello"})
    if running and "error" not in running:
        if running.get("session_id") != args.session or running.get("host") != args.host:
            raise CliError(f"busy: the running owner drives {running.get('host')} session {running.get('session_id')}")
        res = {"session_id": running["session_id"], "owner_pid": running["owner_pid"], "host": args.host,
               "status": "running"}
        return _maybe_start_server(args, repo, res)
    require_evidence(repo, args.host)
    binding = queue_for(repo).binding(args.session)
    if not binding or binding["host"] != args.host or binding["repo"] != str(repo):
        raise CliError(f"foreign session: {args.session} was not started by this bridge for this repository")
    return _maybe_start_server(args, repo, owner_mod.launch(repo, args.host, "connect", args.session))


def cmd_stop(args, repo: Path) -> dict:
    resp = owner_mod.request(repo, {"op": "stop"})
    if resp is None:
        return {"status": "stopped", "running": False}
    if "error" in resp:
        return resp
    pid = resp.get("owner_pid")
    deadline = time.monotonic() + 10
    while pid and time.monotonic() < deadline:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            break
        time.sleep(0.05)
    return {"status": "stopped", "owner_pid": pid}


def cmd_status(args, repo: Path) -> dict:
    q = queue_for(repo)
    if args.message:
        row = q.message(args.message)
        if not row:
            raise CliError(f"unknown message {args.message}")
        return {"message_id": row["message_id"], "status": row["state"], "reply": row["reply"],
                "batch_id": row["batch_id"], "reason": row["uncertain_reason"]}
    owner = owner_mod.request(repo, {"op": "hello"}, timeout=10)
    approvals = [{"request_id": a["request_id"], "host": a["host"], "turn_id": a["turn_id"],
                  "info": json.loads(a["info"] or "{}")} for a in q.pending_approvals()]
    return {"owner": owner if owner and "error" not in owner else None, "queued": q.queued_count(),
            "pending_approvals": approvals, "paused": bool(q.flag("paused")),
            "budget_exhausted": bool(q.flag("budget_exhausted")), "foreign_driver": bool(q.flag("foreign_driver"))}


def cmd_submit(args, repo: Path) -> dict:
    try:
        return queue_for(repo).submit(slice_name=args.slice, thread_id=args.thread, anchor_id=args.anchor,
                                      body=args.body, client_request_id=args.request_id, context=context(repo),
                                      now=time.time())
    except (PayloadTooLargeError, QueueOverflowError, ConflictError) as exc:
        raise CliError(str(exc), code=type(exc).__name__) from None


def cmd_tick(args, repo: Path) -> dict:
    return owner_call(repo, {"op": "tick", "now": time.time(), "budget": args.budget_seconds}, timeout=None)


def cmd_approve(args, repo: Path) -> dict:
    return owner_call(repo, {"op": "approve", "request": args.request, "decision": args.decision})


def cmd_cancel(args, repo: Path) -> dict:
    return owner_call(repo, {"op": "cancel", "message": args.message})


def _server_request_raw(repo: Path, method: str, path: str, body: dict | None = None) -> tuple[int, dict] | None:
    info = server_mod.read_server_info(repo)
    if not info:
        return None
    conn = http.client.HTTPConnection("127.0.0.1", int(info["port"]), timeout=15)
    headers = {"Authorization": f"Bearer {info['bearer_token']}"}
    raw = json.dumps(body).encode("utf-8") if body is not None else None
    if raw is not None:
        headers["Content-Type"] = "application/json"
    try:
        conn.request(method, path, body=raw, headers=headers)
        resp = conn.getresponse()
        data = json.loads(resp.read().decode("utf-8") or "{}")
    except (OSError, ValueError) as exc:
        raise CliError(f"canvas server request failed: {exc}") from None
    finally:
        conn.close()
    return resp.status, data


def _server_request(repo: Path, method: str, path: str, body: dict | None = None) -> dict | None:
    res = _server_request_raw(repo, method, path, body)
    if res is None:
        return None
    status, data = res
    if status >= 400:
        raise CliError(data.get("error") or f"HTTP {status}", status=status)
    return data


def _expected_ctx(ctx: dict) -> dict:
    return {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}


def cmd_serve(args, repo: Path) -> dict:
    if args.foreground:
        srv = server_mod.CanvasServer(repo, port=args.port, auto_open=args.open, auto_dispatch=args.auto_dispatch)
        report = srv.start()
        srv.install_signal_handlers()
        print(json.dumps(report), flush=True)
        srv.serve_forever()
        return {"status": "stopped"}
    res = server_mod.launch_server(repo, port=args.port, auto_open=args.open, auto_dispatch=args.auto_dispatch)
    if "error" in res:
        raise CliError(res["error"])
    return res


def _open_url(url: str) -> None:
    """t119 R3.5: start the browser launcher in a new session; exit 0, or still running after 3 s, is success."""
    cmd = os.environ.get("CANVAS_OPEN_CMD") or ("open" if sys.platform == "darwin" else "xdg-open")
    try:
        code = subprocess.Popen([cmd, url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, start_new_session=True).wait(timeout=LAUNCH_WAIT_S)
        if code:
            raise subprocess.CalledProcessError(code, cmd)
    except subprocess.TimeoutExpired:
        pass   # the launcher still runs and keeps the browser (B9)
    except (OSError, subprocess.CalledProcessError) as exc:
        raise CliError(f"could not open a browser ({exc}); {PRINT_HINT}") from None


def cmd_open(args, repo: Path) -> dict:
    """t119 R3: a one-time launch URL from the running server; opened here, or printed with --print."""
    data = _server_request(repo, "POST", "/api/launch", {})
    if data is None:
        raise CliError(NO_SERVER)
    if args.print:
        return {"url": data["url"], "expires_in": data["expires_in"]}
    _open_url(data["url"])
    return {"opened": True, "expires_in": data["expires_in"]}


def cmd_serve_stop(args, repo: Path) -> dict:
    return server_mod.stop_server(repo)


def cmd_ask(args, repo: Path) -> dict:
    sl = args.slice or hop_state(repo)["slice"]
    rid = args.request_id or f"ask-{uuid.uuid4().hex[:12]}"
    try:
        return queue_for(repo).submit(
            slice_name=sl, thread_id=args.thread, anchor_id=args.anchor,
            body=args.body, client_request_id=rid, context=context(repo), now=time.time(),
        )
    except (PayloadTooLargeError, QueueOverflowError, ConflictError) as exc:
        raise CliError(str(exc), code=type(exc).__name__) from None


def cmd_context(args, repo: Path) -> dict:
    ctx = read_context(repo, stage=args.stage, slice_name=args.slice)
    if args.output:
        out_path = Path(args.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(ctx, indent=2) + "\n", encoding="utf-8")
        return {
            "output": str(out_path), "stage": ctx["stage"], "slice": ctx["slice"],
            "graph_revision": ctx["graph_revision"], "graph_hash": ctx["graph_hash"],
            "feedback_revision": ctx["feedback_revision"], "feedback_hash": ctx["feedback_hash"],
        }
    return ctx


def cmd_publish(args, repo: Path) -> dict:
    if args.from_spec:
        if args.file or args.context:
            raise CliError("--from-spec cannot go with --file or --context")
        via = _server_request(repo, "POST", "/api/spec-publish", {})
        if via is not None:
            return via
        hs = hop_state(repo)
        try:
            res = spec_mod.publish_spec(CanvasStore(repo), repo)
        except (spec_mod.SpecError, spec_mod.NoSection, spec_mod.NoHop) as exc:
            raise CliError(str(exc)) from None
        return spec_mod.outcome(res, spec_mod.spec_rel(hs["stage"], hs["slice"]))[1]   # "kept" has an error: exit 1
    graph = json.loads(Path(args.file).read_text(encoding="utf-8"))
    ctx = json.loads(Path(args.context).read_text(encoding="utf-8"))
    rid = args.client_request_id or f"pub-{uuid.uuid4().hex[:12]}"
    payload = {
        "base_revision": int(ctx["graph_revision"]),
        "base_document_hash": str(ctx["graph_hash"]),
        "expected_context": _expected_ctx(ctx),
        "client_request_id": rid,
        "edit_summary": args.edit_summary,
        "reconcile": args.reconcile,
        "graph": graph,
    }
    via_http = _server_request(repo, "PUT", "/api/graph", payload)
    if via_http is not None:
        return via_http
    return CanvasStore(repo).write_graph(
        ctx["stage"], ctx["slice"], graph,
        base_revision=payload["base_revision"],
        base_document_hash=payload["base_document_hash"],
        expected_context=payload["expected_context"],
        client_request_id=rid,
        edit_summary=args.edit_summary,
        reconcile=args.reconcile,
    )


def cmd_feedback(args, repo: Path) -> dict:
    params = {"state": args.state}
    if args.stage:
        params["stage"] = args.stage
    if args.slice:
        params["slice"] = args.slice
    via_http = _server_request(repo, "GET", f"/api/feedback?{urllib.parse.urlencode(params)}")
    if via_http is not None:
        return via_http
    hs = hop_state(repo)
    fb = CanvasStore(repo).read_feedback(args.stage or hs["stage"], args.slice or hs["slice"])
    if args.state != "all":
        fb = {**fb, "threads": [t for t in fb["threads"] if t.get("state") == args.state]}
    return fb


def cmd_acknowledge(args, repo: Path) -> dict:
    ctx = json.loads(Path(args.context).read_text(encoding="utf-8"))
    fb = _server_request(repo, "GET", "/api/feedback")
    if fb is None:
        fb = CanvasStore(repo).read_feedback(ctx["stage"], ctx["slice"])
    mids = [m["id"] for t in fb.get("threads") or [] for m in t.get("messages") or []]
    rid = args.client_request_id or f"ack-{uuid.uuid4().hex[:12]}"
    payload = {
        "base_revision": int(ctx["feedback_revision"]),
        "base_document_hash": str(ctx["feedback_hash"]),
        "expected_context": _expected_ctx(ctx),
        "client_request_id": rid,
        "agent_label": args.agent,
        "feedback_revision": int(ctx["feedback_revision"]),
        "feedback_hash": str(ctx["feedback_hash"]),
        "message_ids": mids,
    }
    via_http = _server_request(repo, "POST", "/api/feedback/acknowledgments", payload)
    if via_http is not None:
        return via_http
    return CanvasStore(repo).add_acknowledgment(
        ctx["stage"], ctx["slice"],
        agent_label=args.agent, feedback_revision=payload["feedback_revision"],
        feedback_hash=payload["feedback_hash"], message_ids=mids,
        base_revision=payload["base_revision"], base_document_hash=payload["base_document_hash"],
        expected_context=payload["expected_context"], client_request_id=rid,
    )


def cmd_reply(args, repo: Path) -> dict:
    ctx = json.loads(Path(args.context).read_text(encoding="utf-8"))
    body = Path(args.file).read_text(encoding="utf-8")
    rid = args.client_request_id or f"rep-{uuid.uuid4().hex[:12]}"
    payload = {
        "action": "comment",
        "thread_id": args.thread,
        "view": "after",
        "anchor_kind": "node",
        "anchor_id": "",
        "author_role": "agent",
        "author_label": args.agent,
        "body": body,
        "observed_graph_revision": int(ctx["graph_revision"]),
        "base_revision": int(ctx["feedback_revision"]),
        "base_document_hash": str(ctx["feedback_hash"]),
        "expected_context": _expected_ctx(ctx),
        "client_request_id": rid,
    }
    via_http = _server_request(repo, "POST", "/api/feedback", payload)
    if via_http is not None:
        return via_http
    return CanvasStore(repo).add_comment(
        ctx["stage"], ctx["slice"], view="after", anchor_kind="node", anchor_id="",
        author_role="agent", author_label=args.agent, body=body,
        observed_graph_revision=payload["observed_graph_revision"],
        base_revision=payload["base_revision"], base_document_hash=payload["base_document_hash"],
        expected_context=payload["expected_context"], client_request_id=rid,
        thread_id=args.thread, delivery_status="answered",
    )


_EVIDENCE_EXIT = {"pass": 0, "fail": 1, "incomplete": 2}


def cmd_evidence(args, repo: Path) -> dict | tuple[dict, int]:
    if args.collect is not None:
        rec = collect_evidence(Path(args.repo), args.collect, slice_name=args.slice, timeout=args.timeout)
        payload = {
            **rec,
            "executed": True,
            "warning": "executed allowlisted repository script tests/scorecard.sh",
        }
        return payload, _EVIDENCE_EXIT.get(rec["status"], 1)
    return read_evidence_bundle(repo, stage=args.stage, slice_name=args.slice)


def cmd_capture(args, repo: Path) -> dict | tuple[dict, int]:
    if args.inspect is not None:
        return cap_mod.record_visual_inspection(
            repo, args.inspect, host_image_tool=args.host_image_tool, notes=args.notes or "",
        )
    payload: dict = {"view": args.view, "timeout_seconds": args.timeout}
    if args.revision is not None:
        payload["revision"] = args.revision
    if args.hash is not None:
        payload["document_hash"] = args.hash
    resp = _server_request_raw(repo, "POST", "/api/captures", payload)
    if resp is None:
        return {"error": "no connected canvas server/browser for capture", "status": "unavailable"}, 1
    status, rec = resp
    if status >= 400:
        return {**rec, "error": rec.get("error") or f"HTTP {status}", "status": rec.get("status", status)}, 1
    if not args.wait:
        return rec
    cid = rec["capture_id"]
    deadline = time.monotonic() + float(args.timeout) + 1.0
    while rec.get("status") == "pending" and time.monotonic() < deadline:
        time.sleep(0.05)
        polled = _server_request_raw(repo, "GET", f"/api/captures/{cid}")
        if polled is None:
            break
        rec = polled[1]
    if rec.get("status") != "ready":
        return {**rec, "error": rec.get("error") or f"capture {rec.get('status')}"}, 1
    if args.text_only:
        rec = cap_mod.record_visual_inspection(repo, cid, host_image_tool="none")
    return rec


def cmd_export(args, repo: Path) -> dict:
    out_path = Path(args.output) if args.output else None
    if args.format == "png" and out_path is None:
        raise CliError("--output is required for --format png")
    raw, _, meta = cap_mod.export_review(
        repo, fmt=args.format, stage=args.stage, slice_name=args.slice,
        view=args.view, output=out_path, capture_id=args.capture_id,
        include_stderr=args.include_stderr,
    )
    if out_path is None and args.format != "png":
        return {**meta, "content": raw.decode("utf-8")}
    return meta


def _server_lock_held(repo: Path) -> bool:
    lock_path = owner_mod.canvas_dir(repo) / "server.lock"
    if not lock_path.exists():
        return False
    fh = open(lock_path, "a", encoding="utf-8")
    try:
        fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(fh, fcntl.LOCK_UN)
        return False
    except BlockingIOError:
        return True
    finally:
        fh.close()


def cmd_import(args, repo: Path) -> dict:
    if server_mod.read_server_info(repo) is not None or _server_lock_held(repo):
        raise CliError("active canvas server running; stop server with serve-stop before importing", status=409)
    ctx = json.loads(Path(args.context).read_text(encoding="utf-8"))
    bundle_path = Path(args.file)
    if bundle_path.stat().st_size > cap_mod.MAX_IMPORT_BYTES:
        raise cap_mod.CaptureTooLargeError(f"import bundle exceeds {cap_mod.MAX_IMPORT_BYTES} bytes")
    raw = bundle_path.read_bytes()
    return cap_mod.import_review(
        repo, raw,
        expected_context=_expected_ctx(ctx),
        base_graph_revision=int(ctx["graph_revision"]),
        base_graph_hash=str(ctx["graph_hash"]),
        base_feedback_revision=int(ctx["feedback_revision"]),
        base_feedback_hash=str(ctx["feedback_hash"]),
        stage=args.stage or ctx.get("stage"),
        slice_name=args.slice or ctx.get("slice"),
    )


def cmd_simple(op: str):
    def run(args, repo: Path) -> dict:
        return owner_call(repo, {"op": op}, timeout=None if op == "reconcile" else 30.0)
    return run


def parser(argv: list[str]) -> argparse.ArgumentParser:
    ap = _JsonParser(prog="canvas", description="BDD canvas session bridge and connected review")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def add(name, fn, host=False):
        p = sub.add_parser(name)
        p.add_argument("--repo", default=".")
        if host:
            p.add_argument("--host", required=True)
        p.set_defaults(fn=fn)
        return p

    add("probe", cmd_probe, host=True).add_argument("--live", action="store_true")
    p = add("start", cmd_start, host=True)
    p.add_argument("--serve", action="store_true")
    p.add_argument("--open", action="store_true")
    p.add_argument("--port", type=int, default=0)
    p = add("connect", cmd_connect, host=True)
    p.add_argument("--session", required=True)
    p.add_argument("--serve", action="store_true")
    p.add_argument("--open", action="store_true")
    p.add_argument("--port", type=int, default=0)
    add("stop", cmd_stop)
    add("status", cmd_status).add_argument("--message")
    p = add("submit", cmd_submit)
    for flag in ("--slice", "--thread", "--anchor", "--body", "--request-id"):
        p.add_argument(flag, required=True)
    add("tick", cmd_tick).add_argument("--budget-seconds", type=float)
    p = add("approve", cmd_approve)
    p.add_argument("--request", required=True)
    p.add_argument("--decision", choices=("accept", "decline"), required=True)
    add("cancel", cmd_cancel).add_argument("--message", required=True)
    for op in ("pause", "resume", "reconcile"):
        add(op, cmd_simple(op))

    p = add("serve", cmd_serve)
    p.add_argument("--port", type=int, default=0)
    p.add_argument("--open", dest="open", action="store_true", default=False)
    p.add_argument("--no-open", dest="open", action="store_false")
    p.add_argument("--auto-dispatch", dest="auto_dispatch", action="store_true", default=True)
    p.add_argument("--no-auto-dispatch", dest="auto_dispatch", action="store_false")
    p.add_argument("--foreground", action="store_true")
    add("serve-stop", cmd_serve_stop)
    add("open", cmd_open).add_argument("--print", action="store_true")

    p = add("ask", cmd_ask)
    p.add_argument("--body", required=True)
    p.add_argument("--slice")
    p.add_argument("--thread", default="terminal")
    p.add_argument("--anchor", default="checkpoint")
    p.add_argument("--request-id")

    p = add("context", cmd_context)
    p.add_argument("--stage")
    p.add_argument("--slice")
    p.add_argument("--output")

    p = add("publish", cmd_publish)
    p.add_argument("--file", required="--from-spec" not in argv)   # t120: required only without --from-spec
    p.add_argument("--context", required="--from-spec" not in argv)
    p.add_argument("--from-spec", action="store_true")
    p.add_argument("--client-request-id")
    p.add_argument("--reconcile", action="store_true")
    p.add_argument("--edit-summary", default="")

    p = add("feedback", cmd_feedback)
    p.add_argument("--stage")
    p.add_argument("--slice")
    p.add_argument("--state", choices=("open", "answered", "resolved", "all"), default="all")

    p = add("acknowledge", cmd_acknowledge)
    p.add_argument("--context", required=True)
    p.add_argument("--agent", default="agent")
    p.add_argument("--client-request-id")

    p = add("reply", cmd_reply)
    p.add_argument("--thread", required=True)
    p.add_argument("--file", required=True)
    p.add_argument("--context", required=True)
    p.add_argument("--agent", default="agent")
    p.add_argument("--client-request-id")

    p = add("evidence", cmd_evidence)
    p.add_argument("--collect")
    p.add_argument("--stage")
    p.add_argument("--slice")
    p.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT_S)

    p = add("capture", cmd_capture)
    p.add_argument("--view", choices=("before", "after"), default="after")
    p.add_argument("--revision", type=int)
    p.add_argument("--hash")
    p.add_argument("--timeout", type=float, default=cap_mod.CAPTURE_TIMEOUT_S)
    p.add_argument("--wait", dest="wait", action="store_true", default=True)
    p.add_argument("--no-wait", dest="wait", action="store_false")
    p.add_argument("--text-only", action="store_true")
    p.add_argument("--inspect")
    p.add_argument("--host-image-tool")
    p.add_argument("--notes", default="")

    p = add("export", cmd_export)
    p.add_argument("--format", choices=cap_mod.EXPORT_FORMATS, required=True)
    p.add_argument("--stage")
    p.add_argument("--slice")
    p.add_argument("--view", choices=("before", "after"), default="after")
    p.add_argument("--output")
    p.add_argument("--capture-id")
    p.add_argument("--include-stderr", action="store_true")

    p = add("import", cmd_import)
    p.add_argument("--file", required=True)
    p.add_argument("--context", required=True)
    p.add_argument("--stage")
    p.add_argument("--slice")
    return ap


def main(argv: list[str] | None = None) -> int:
    try:
        argv = sys.argv[1:] if argv is None else argv
        args = parser(argv).parse_args(argv)
        repo = Path(os.path.realpath(args.repo))
        res = args.fn(args, repo)
        if isinstance(res, tuple):
            out(res[0])
            return res[1]
        return out(res)
    except CliError as exc:
        return out({"error": str(exc), **exc.extra})
    except StoreError as exc:
        return out({"error": str(exc), "status": exc.status_code})
    except (
        EvidenceError, QueueOverflowError, UnsupportedHostError,
        OSError, ValueError, KeyError, TypeError, RuntimeError,
    ) as exc:
        return out({"error": str(exc)})
    except Exception as exc:   # t120 punch: one JSON object per call, never a traceback
        return out({"error": f"internal error: {type(exc).__name__}: {exc}"})


if __name__ == "__main__":
    sys.exit(main())
