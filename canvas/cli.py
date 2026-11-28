"""`python3 -m canvas` — the C0 session bridge CLI (t111). Each call prints one JSON object; errors exit nonzero.

`submit`, `status` and `probe` run in this process; every call that touches the host goes through the owner.
No call writes hop-state.md, envelope.md, tests/inv/*, the signature ledger or a frozen oracle.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

from . import owner as owner_mod
from .adapters import HOSTS, make_adapter
from .adapters.base import ProbeFailed, ProbeResult, TransportError, UnsupportedHostError, platform_id
from .bridge import context, read_only_phase
from .queue import ConflictError, FeedbackQueue, PayloadTooLargeError, QueueOverflowError


class CliError(Exception):
    def __init__(self, message: str, **extra):
        super().__init__(message)
        self.extra = extra


def out(obj: dict) -> int:
    print(json.dumps(obj))
    return 1 if "error" in obj else 0


def probe_file(repo: Path, host: str) -> Path:
    return owner_mod.canvas_dir(repo) / f"probe-{host}.json"


def queue_for(repo: Path) -> FeedbackQueue:
    return FeedbackQueue(owner_mod.canvas_dir(repo) / "bridge.db")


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
    path = probe_file(repo, args.host)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    return record


def cmd_start(args, repo: Path) -> dict:
    running = owner_mod.request(repo, {"op": "hello"})
    if running and "error" not in running:
        raise CliError(f"busy: an owner already runs for this repository (pid {running['owner_pid']})")
    require_evidence(repo, args.host)
    return owner_mod.launch(repo, args.host, "start", None)


def cmd_connect(args, repo: Path) -> dict:
    running = owner_mod.request(repo, {"op": "hello"})
    if running and "error" not in running:
        if running.get("session_id") != args.session or running.get("host") != args.host:
            raise CliError(f"busy: the running owner drives {running.get('host')} session {running.get('session_id')}")
        return {"session_id": running["session_id"], "owner_pid": running["owner_pid"], "host": args.host,
                "status": "running"}
    require_evidence(repo, args.host)
    binding = queue_for(repo).binding(args.session)
    if not binding or binding["host"] != args.host or binding["repo"] != str(repo):
        raise CliError(f"foreign session: {args.session} was not started by this bridge for this repository")
    return owner_mod.launch(repo, args.host, "connect", args.session)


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


def cmd_simple(op: str):
    def run(args, repo: Path) -> dict:
        return owner_call(repo, {"op": op}, timeout=None if op == "reconcile" else 30.0)
    return run


def parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog="canvas", description="BDD canvas C0 session bridge")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def add(name, fn, host=False):
        p = sub.add_parser(name)
        p.add_argument("--repo", default=".")
        if host:
            p.add_argument("--host", required=True)
        p.set_defaults(fn=fn)
        return p

    add("probe", cmd_probe, host=True).add_argument("--live", action="store_true")
    add("start", cmd_start, host=True)
    add("connect", cmd_connect, host=True).add_argument("--session", required=True)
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
    return ap


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    repo = Path(os.path.realpath(args.repo))
    try:
        return out(args.fn(args, repo))
    except CliError as exc:
        return out({"error": str(exc), **exc.extra})
    except UnsupportedHostError as exc:
        return out({"error": str(exc)})


if __name__ == "__main__":
    sys.exit(main())
