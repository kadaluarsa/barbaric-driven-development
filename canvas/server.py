"""Loopback HTTP/SSE review server for C1 canvas (t112).

Binds strictly to 127.0.0.1 under `.cascade/canvas/server.lock`, enforces Host/Origin/CSP/auth checks, persists
canonical graph & feedback documents via `CanvasStore`, and runs two background loops when connected to a `C0`
`BridgeOwner` (auto-dispatching queued questions and pumping live streaming deltas + async turn completions).
"""
from __future__ import annotations

import fcntl
import json
import os
import queue as std_queue
import secrets
import signal
import subprocess
import sys
import threading
import time
import urllib.parse
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from . import capture as cap_mod
from . import owner as owner_mod
from .bridge import context as bridge_context
from .bridge import halted, hop_state, signature_pending
from .context import SourceRefError, live_expected_context, read_context
from .evidence import evidence_watch_token, read_evidence_bundle
from .publish import CheckpointError, extract_graph_payload, publish_checkpoint
from . import specgraph as spec_mod
from .queue import MAX_OUTSTANDING_PER_SLICE, FeedbackQueue, QueueOverflowError
from .store import (
    MAX_FEEDBACK_MUTATION_BYTES,
    MAX_GRAPH_BYTES,
    MAX_MESSAGE_BYTES,
    SAFE_SEG,
    CanvasStore,
    CorruptDocumentError,
    PayloadTooLargeError,
    StoreError,
    TooManyRequestsError,
    ValidationError,
    parse_strict_json,
)

CSP_HEADER = (
    "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; "
    "connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
)
PUBLIC_DIR = Path(__file__).resolve().parent / "public"
STATIC_FILES = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/index.html": ("index.html", "text/html; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
    "/review.js": ("review.js", "application/javascript; charset=utf-8"),
    "/evidence.js": ("evidence.js", "application/javascript; charset=utf-8"),
    "/editor.js": ("editor.js", "application/javascript; charset=utf-8"),
    "/export.js": ("export.js", "application/javascript; charset=utf-8"),
}
DEFAULT_TICK_BUDGET_S = 600.0
LAUNCH_TTL_MAX_S = 120
OPEN_HINT = "bdd canvas open"
_UNSET = object()


def launch_ttl(raw: str | None) -> float:
    """The lifetime of a minted launch secret (t119 B2): CANVAS_LAUNCH_TTL_S can only make it shorter than 120 s."""
    try:
        val = float(raw)
    except (TypeError, ValueError):
        return LAUNCH_TTL_MAX_S
    if not 0 < val <= LAUNCH_TTL_MAX_S:
        return LAUNCH_TTL_MAX_S
    return int(val) if val.is_integer() else val


def _safe_int(val, field: str, default: int | None = None) -> int:
    if val is None and default is not None:
        return default
    if isinstance(val, bool) or not isinstance(val, int):
        raise ValidationError(f"{field} must be an integer")
    return val


def server_json_path(repo: Path) -> Path:
    return owner_mod.canvas_dir(repo) / "server.json"


def read_server_info(repo: Path) -> dict | None:
    p = server_json_path(repo)
    if not p.is_file():
        return None
    try:
        info = json.loads(p.read_text(encoding="utf-8"))
        os.kill(int(info["pid"]), 0)
        return info
    except (OSError, ValueError, KeyError):
        return None


def launch_server(
    repo: Path, *, port: int, auto_open: bool, auto_dispatch: bool, timeout: float = 20.0,
) -> dict:
    directory = owner_mod.ensure_state_dir(repo)
    read_fd, write_fd = os.pipe()
    log = open(directory / "server.log", "ab")
    argv = [sys.executable, "-m", "canvas.server", "--repo", str(repo), "--port", str(port), "--ready-fd", str(write_fd)]
    if auto_open:
        argv.append("--open")
    if not auto_dispatch:
        argv.append("--no-auto-dispatch")
    env = dict(os.environ)
    pkg_root = str(Path(__file__).resolve().parent.parent)
    env["PYTHONPATH"] = pkg_root + (os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else "")
    try:
        proc = subprocess.Popen(
            argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log, cwd=str(repo), env=env,
            start_new_session=True, pass_fds=(write_fd,), close_fds=True,
        )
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
        return {"error": "server did not start; see .cascade/canvas/server.log"}
    return report


def stop_server(repo: Path) -> dict:
    directory = owner_mod.canvas_dir(repo)
    info = read_server_info(repo)
    if not info:
        for name in ("server.json", "server.pid"):
            try:
                (directory / name).unlink()
            except FileNotFoundError:
                pass
        return {"status": "stopped", "running": False}
    pid = int(info["pid"])
    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    deadline = time.monotonic() + 10.0
    while time.monotonic() < deadline:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            break
        time.sleep(0.05)
    for name in ("server.json", "server.pid"):
        try:
            (directory / name).unlink()
        except FileNotFoundError:
            pass
    return {"status": "stopped", "pid": pid}


class CanvasServer:
    def __init__(self, repo: Path, *, port: int = 0, auto_open: bool = False, auto_dispatch: bool = True):
        self.repo = Path(os.path.realpath(repo))
        self.dir = owner_mod.ensure_state_dir(self.repo)
        self.requested_port = port
        self.port = 0
        self.auto_open = auto_open
        self.auto_dispatch = auto_dispatch
        self.store = CanvasStore(self.repo)
        self.queue = FeedbackQueue(self.dir / "bridge.db")
        self.bearer_token = secrets.token_hex(32)
        self.launch_secret = secrets.token_hex(32)
        self.launch_consumed = False
        self.launch_expires: float | None = None   # the start-up secret has no expiry (t119 B3)
        self.launch_ttl = launch_ttl(os.environ.get("CANVAS_LAUNCH_TTL_S"))
        self.issued_secrets: set[str] = set()      # every secret minted in this run, for the export scrubber
        self.sessions: set[str] = set()
        self.auth_lock = threading.Lock()
        self.sse_lock = threading.Lock()
        self.sse_clients: list[std_queue.Queue] = []
        self.stopping = threading.Event()
        self.lock_fh = None
        self.locked = False
        self.httpd: ThreadingHTTPServer | None = None
        self.active_batch_id: str | None = None
        self.recent_deltas: deque[dict] = deque(maxlen=200)
        self.checkpoint_errors: deque[dict] = deque(maxlen=50)
        self.latencies: dict[str, dict] = {}
        self.lat_lock = threading.Lock()
        self._last_seq = 0
        self._owner_epoch: str | None = None
        self._opened_checkpoints: set[tuple[str, str, str]] = set()
        self._open_lock = threading.Lock()
        self._checkpoint_lock = threading.Lock()
        self._submit_lock = threading.Lock()
        self._watch_lock = threading.Lock()
        self._poll_lock = threading.Lock()
        self._evidence_token = evidence_watch_token(self.repo)
        self._spec_sig = None
        self._spec_seen: dict = {}
        self._spec_notice_rev = None
        self._ctx_seen = None     # t120 punch: last (hop, stage, slice) pushed as context_updated
        self._agent_seen = None   # t120 punch: last /api/agent snapshot pushed as agent_state

    def acquire_lock(self) -> None:
        self.lock_fh = open(self.dir / "server.lock", "a", encoding="utf-8")
        try:
            fcntl.flock(self.lock_fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            self.lock_fh.close()
            self.lock_fh = None
            raise RuntimeError("busy: another canvas server holds .cascade/canvas/server.lock") from exc
        self.locked = True

    def _owner_hello(self) -> dict | None:
        resp = owner_mod.request(self.repo, {"op": "hello"}, timeout=3.0)
        return resp if resp and "error" not in resp else None

    def is_connected(self) -> bool:
        return self._owner_hello() is not None

    def capabilities(self, hello=_UNSET) -> dict:
        conn = self.is_connected() if hello is _UNSET else bool(hello)
        return {"mode": "connected" if conn else "disconnected", "connected": conn, "auto_delivery": conn and self.auto_dispatch}

    def _current_blocker(self, hello: dict | None = None) -> str | None:
        if hello and hello.get("host_alive") is False:
            return "reconcile_needed"
        q = self.queue
        if q.flag("paused"):
            return "paused"
        if halted(self.repo):
            return "halted"
        if signature_pending(self.repo):
            return "awaiting_signature"
        if q.count_state("delivery_uncertain"):
            return "delivery_uncertain"
        if any(b["batch_id"] != self.active_batch_id for b in q.open_batches()):
            return "reconcile_needed"
        if q.flag("foreign_driver"):
            return "foreign_driver"
        if q.pending_approvals():
            return "native_approval"
        if q.flag("budget_exhausted"):
            return "budget_exhausted"
        return None

    def broadcast(self, event: str, data: dict) -> None:
        msg = f"event: {event}\ndata: {json.dumps(data)}\n\n".encode("utf-8")
        with self.sse_lock:
            for q in list(self.sse_clients):
                try:
                    q.put_nowait(msg)
                except std_queue.Full:
                    pass

    def browser_client_count(self) -> int:
        with self.sse_lock:
            return len(self.sse_clients)

    def _check_evidence_watch(self) -> None:
        token = evidence_watch_token(self.repo)
        with self._watch_lock:
            changed = token != self._evidence_token
            self._evidence_token = token
        if changed:
            self.broadcast("evidence_updated", {})

    def mint_launch(self) -> str:
        """A new one-time launch secret that replaces the current one, used or not (t119 R1.2); returns its URL."""
        secret = secrets.token_hex(32)
        with self.auth_lock:
            self.launch_secret = secret
            self.launch_consumed = False
            self.launch_expires = time.monotonic() + self.launch_ttl
            self.issued_secrets.add(secret)
        return f"http://127.0.0.1:{self.port}/#launch={secret}"

    def _open_at_start(self) -> None:
        """t119 R2.2: with --open, open once at start when the current slice already has a graph."""
        hs = hop_state(self.repo)
        try:
            graph = self.store.read_graph(hs["stage"], hs["slice"])
        except (StoreError, OSError):
            return
        if graph is not None:
            self.maybe_auto_open(hs["stage"], hs["slice"], hs["hop"])

    def spec_publish(self) -> dict:
        """t120 R2/R3.3/R3.4: one spec publish now, under the checkpoint lock; the R4.3 object with its HTTP code."""
        hs = hop_state(self.repo)
        rel = spec_mod.spec_rel(hs["stage"], hs["slice"])
        try:
            with self._checkpoint_lock:
                res = spec_mod.publish_spec(self.store, self.repo)
        except spec_mod.SpecError as exc:
            err = {"source": "spec", "path": rel, "line": exc.line, "error": str(exc), "ts": time.time()}
            with self.lat_lock:
                self.checkpoint_errors.append(err)
            self.broadcast("checkpoint_error", err)
            return {"error": str(exc), "line": exc.line, "code": 400}
        except (spec_mod.NoSection, spec_mod.NoHop) as exc:
            return {"error": str(exc), "code": 400}
        except StoreError as exc:
            return {"error": str(exc), "code": exc.status_code, "retry": True}
        except Exception as exc:   # 05b-t120 R3.2: any other error records nothing, so the next poll tries again
            return {"error": f"spec publish failed ({type(exc).__name__}); the next poll tries again", "code": 500,
                    "retry": True}
        with self.lat_lock:   # any R2 result ends the spec's converter errors (R3.4)
            self.checkpoint_errors = deque((e for e in self.checkpoint_errors if e.get("source") != "spec"),
                                           maxlen=self.checkpoint_errors.maxlen)
        if res["result"] == "published":
            self.broadcast("graph_updated", {"revision": res["revision"], "document_hash": res["document_hash"]})
            self.maybe_auto_open(hs["stage"], hs["slice"], hs["hop"])
        code, body = spec_mod.outcome(res, rel)
        return {**body, "code": code}

    def _spec_poll(self) -> None:
        """t120 R3: read the hop spec when its path, size or mtime changes; publish each distinct section text once.
        A "kept" result after the first poll sets the notice (R3.5)."""
        hs = hop_state(self.repo)
        if hs["hop"] not in ("GENERATE", "EXECUTE") or not hs["stage"] or not hs["slice"]:
            return
        rel = spec_mod.spec_rel(hs["stage"], hs["slice"])
        try:
            stt = os.stat(self.repo / rel)
        except OSError:
            return
        sig = (rel, stt.st_size, stt.st_mtime_ns)
        if sig == self._spec_sig:
            return
        try:
            h = spec_mod.section_sha((self.repo / rel).read_bytes().decode("utf-8", "replace")) or ""   # "": no section
        except OSError:
            return
        key = (hs["stage"], hs["slice"])
        first = key not in self._spec_seen
        if first or h != self._spec_seen[key]:
            out = self.spec_publish()
            if out.get("retry"):
                return
            if out["code"] == 409 and not first:
                self._spec_notice_rev = out["revision"]
                self.broadcast("spec_changed", {"revision": out["revision"]})
            self._spec_seen[key] = h
        self._spec_sig = sig

    def _context_poll(self) -> None:
        """t120 punch (10-audit FR-14): a change of the hop, stage, slice or branch (the browser's
        `expected_context`) reaches the browser as `context_updated`."""
        ctx = live_expected_context(self.repo)
        key = (ctx["hop"], ctx["stage"], ctx["slice"], ctx["branch"])
        if self._ctx_seen is not None and key != self._ctx_seen:
            self.broadcast("context_updated", {"hop": ctx["hop"], "stage": ctx["stage"], "slice": ctx["slice"],
                                               "branch": ctx["branch"]})
        self._ctx_seen = key

    def _agent_poll(self) -> None:
        """05b-t112 `agent_state` (10-audit FR-14): each change of the /api/agent snapshot reaches the browser."""
        snap = self.agent_snapshot()
        if self._agent_seen is not None and snap != self._agent_seen:
            self.broadcast("agent_state", snap)
        self._agent_seen = snap

    def agent_snapshot(self) -> dict:
        """The `GET /api/agent` object: capabilities, binding, paused, busy, blocker, pending approvals (no secrets)."""
        hello = self._owner_hello()
        approvals = [
            {"request_id": a["request_id"], "host": a["host"], "turn_id": a["turn_id"], "info": json.loads(a["info"] or "{}")}
            for a in self.queue.pending_approvals()
        ] if hello else []
        return {
            **self.capabilities(hello),
            "host": hello.get("host") if hello else None,
            "session_id": hello.get("session_id") if hello else None,
            "paused": bool(self.queue.flag("paused")) if hello else False,
            "busy": bool(hello and self.active_batch_id),
            "blocked_reason": self._current_blocker(hello) if hello else None,
            "pending_approvals": approvals,
        }

    def _spec_watch_loop(self) -> None:
        """t120 R3.1: the first poll at start, then one each second until the server stops. The same tick pushes
        hop-state and agent-state changes (t120 punch); one failing poll does not stop the others."""
        while True:
            for poll in (self._spec_poll, self._context_poll, self._agent_poll):
                try:
                    poll()
                except Exception:
                    pass
            if self.stopping.wait(1.0):
                return

    def spec_notice(self) -> bool:
        hs = hop_state(self.repo)
        try:
            g = self.store.read_graph(hs["stage"], hs["slice"])
        except (StoreError, OSError):
            return False
        return g is not None and self._spec_notice_rev == int(g["context"]["revision"])

    def maybe_auto_open(self, stage: str, slice_name: str, hop: str) -> bool:
        if not self.auto_open:
            return False
        key = (stage, slice_name, hop)
        with self._open_lock:
            if key in self._opened_checkpoints:
                return False
            self._opened_checkpoints.add(key)
        launch_url = self.mint_launch()
        open_cmd = os.environ.get("CANVAS_OPEN_CMD")
        cmd = [open_cmd, launch_url] if open_cmd else (["open", launch_url] if sys.platform == "darwin" else ["xdg-open", launch_url])
        try:
            proc = subprocess.Popen(
                cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            if open_cmd:
                proc.wait(timeout=5.0)
            return True
        except (OSError, subprocess.TimeoutExpired):
            return False

    def _reconcile_canonical_to_outbox(self) -> None:
        if not self.is_connected():
            return
        self.queue.reconcile_unenqueued()
        hs = hop_state(self.repo)
        st, sl = hs["stage"], hs["slice"]
        if not st or not sl:
            return
        try:
            fb = self.store.read_feedback(st, sl)
        except CorruptDocumentError:
            return
        bctx = bridge_context(self.repo)
        for th in fb.get("threads") or []:
            if th.get("state") == "resolved":
                continue
            for m in th.get("messages") or []:
                if m.get("author_role") == "human" and m.get("delivery_status") == "queued" and self.queue.message(m["id"]) is None:
                    now = time.time()
                    self.queue.submit(
                        slice_name=sl, thread_id=th["id"], anchor_id=th["anchor_id"],
                        body=m["body"], client_request_id=m["client_request_id"],
                        context=bctx, now=now, message_id=m["id"],
                    )
                    with self.lat_lock:
                        self.latencies[m["id"]] = {"message_id": m["id"], "submitted_at": now, "receipt_ms": 0.0}

    def _dispatch_once(self) -> None:
        if not self.auto_dispatch or self.queue.queued_count() == 0:
            return
        hello = self._owner_hello()
        if hello is None or self._current_blocker(hello) is not None:
            return
        owner_mod.request(self.repo, {"op": "tick", "now": time.time(), "budget": DEFAULT_TICK_BUDGET_S}, timeout=None)

    def _dispatch_loop(self) -> None:
        while not self.stopping.wait(0.05):
            try:
                self._dispatch_once()
            except (StoreError, OSError):
                pass

    def _handle_completed_batch(self, co: dict, host_label: str) -> None:
        bid = co["batch_id"]
        hs = hop_state(self.repo)
        st, sl = hs["stage"], hs["slice"]
        now = time.time()
        if co.get("status") != "completed":
            for r in co.get("results") or []:
                mid, r_st = r.get("message_id"), r.get("status")
                if mid and r_st and st and sl:
                    self.store.update_message_status(st, sl, mid, r_st)
            self.broadcast("feedback_updated", {"batch_id": bid})
            return
        for r in co.get("results") or []:
            mid, r_st = r.get("message_id"), r.get("status")
            if not (mid and st and sl):
                continue
            if r_st == "answered":
                self.store.record_agent_reply(st, sl, message_id=mid, turn_id=co["turn_id"],
                                              body=r.get("reply") or "", author_label=host_label)
                with self.lat_lock:
                    entry = self.latencies.get(mid)
                    if entry:
                        entry["answered_at"] = now
                        entry["answered_ms"] = round((now - entry["submitted_at"]) * 1000.0, 2)
            elif r_st == "unacknowledged":
                self.store.update_message_status(st, sl, mid, "unacknowledged")
        try:
            payload = extract_graph_payload(co.get("text") or "")
            if payload is not None and st and sl:
                with self._checkpoint_lock:
                    pub = publish_checkpoint(self.store, self.repo, st, sl, payload, client_request_id=f"checkpoint:{bid}")
                    self.broadcast("graph_updated", {"revision": pub["revision"], "document_hash": pub["document_hash"]})
                    self.maybe_auto_open(st, sl, hs["hop"])
        except (CheckpointError, StoreError) as exc:
            err = {"batch_id": bid, "error": str(exc), "ts": now}
            with self.lat_lock:
                self.checkpoint_errors.append(err)
            self.broadcast("checkpoint_error", err)
        self._check_evidence_watch()
        self.broadcast("feedback_updated", {"batch_id": bid})

    def _fetch_events(self, since_seq: int) -> dict | None:
        resp = owner_mod.request(self.repo, {"op": "events", "since_seq": since_seq}, timeout=3.0)
        return resp if resp and "error" not in resp else None

    def _poll_events_once(self) -> None:
        with self._poll_lock:
            self._poll_events_locked()

    def _poll_events_locked(self) -> None:
        self._check_evidence_watch()
        ev_resp = self._fetch_events(self._last_seq)
        if ev_resp is None:
            return
        epoch = ev_resp.get("epoch")
        owner_seq = int(ev_resp.get("seq") or 0)
        if (self._owner_epoch is not None and epoch and epoch != self._owner_epoch) or owner_seq < self._last_seq:
            self._last_seq = 0
            ev_resp = self._fetch_events(0)
            if ev_resp is None:
                return
            epoch = ev_resp.get("epoch")
        if epoch:
            self._owner_epoch = epoch
        self.active_batch_id = ev_resp.get("active_batch_id")
        now = time.time()
        host_label = ev_resp.get("host") or "agent"
        for ev in ev_resp.get("events") or []:
            kind = ev.get("kind")
            if kind == "batch_dispatched":
                ts = float(ev.get("ts") or now)
                with self.lat_lock:
                    for mid in ev.get("message_ids") or []:
                        entry = self.latencies.get(mid)
                        if entry and "dispatched_at" not in entry:
                            entry["dispatched_at"] = ts
                            entry["dispatch_ms"] = round(max(0.0, (ts - entry["submitted_at"]) * 1000.0), 2)
            elif kind == "text_delta" and ev.get("delta"):
                mids = ev.get("message_ids") or []
                with self.lat_lock:
                    for mid in mids:
                        entry = self.latencies.get(mid)
                        if entry and "first_delta_at" not in entry:
                            entry["first_delta_at"] = now
                            entry["first_delta_ms"] = round((now - entry["submitted_at"]) * 1000.0, 2)
                delta_ev = {
                    "batch_id": ev.get("batch_id"), "turn_id": ev.get("turn_id"),
                    "message_ids": mids, "delta": ev["delta"],
                }
                with self.lat_lock:
                    self.recent_deltas.append(delta_ev)
                self.broadcast("delivery_delta", delta_ev)
            elif kind == "turn_completed":
                self._handle_completed_batch(ev, host_label)
            self._last_seq = int(ev.get("seq") or self._last_seq)

    def _event_pump_loop(self) -> None:
        while not self.stopping.is_set():
            try:
                self._poll_events_once()
            except (StoreError, OSError):
                pass
            self.stopping.wait(0.05)

    def _write_server_json(self) -> Path:
        conn_file = server_json_path(self.repo)
        old_umask = os.umask(0o077)
        try:
            payload = {
                "pid": os.getpid(), "port": self.port, "url": f"http://127.0.0.1:{self.port}",
                "repo": str(self.repo), "bearer_token": self.bearer_token,
                "launch_secret": self.launch_secret, "mode": self.capabilities()["mode"],
            }
            conn_file.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
            os.chmod(conn_file, 0o600)
            (self.dir / "server.pid").write_text(str(os.getpid()), encoding="utf-8")
        finally:
            os.umask(old_umask)
        return conn_file

    def start(self) -> dict:
        self.acquire_lock()
        server_ref = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, fmt, *args):
                return

            def _sec_headers(self) -> None:
                self.send_header("Content-Security-Policy", CSP_HEADER)
                self.send_header("X-Content-Type-Options", "nosniff")
                self.send_header("Referrer-Policy", "no-referrer")
                self.send_header("Cache-Control", "no-store")

            def _send_bytes(self, status: int, data: bytes, ctype: str, extra: dict | None = None) -> None:
                self.send_response(status)
                self._sec_headers()
                self.send_header("Content-Type", ctype)
                self.send_header("Content-Length", str(len(data)))
                for k, v in (extra or {}).items():
                    self.send_header(k, v)
                self.end_headers()
                self.wfile.write(data)

            def _send_json(self, status: int, obj: dict, extra: dict | None = None) -> None:
                self._send_bytes(status, json.dumps(obj).encode("utf-8"), "application/json; charset=utf-8", extra)

            def _allowed_origins(self) -> set[str]:
                return {f"http://127.0.0.1:{server_ref.port}", f"http://localhost:{server_ref.port}"}

            def _check_host_and_origin(self) -> bool:
                host = self.headers.get("Host") or ""
                if host not in {f"127.0.0.1:{server_ref.port}", f"localhost:{server_ref.port}"}:
                    self._send_json(403, {"error": "forbidden host"})
                    return False
                origin = self.headers.get("Origin")
                if origin is not None and origin not in self._allowed_origins():
                    self._send_json(403, {"error": "forbidden origin"})
                    return False
                return True

            def _bearer_ok(self) -> bool:
                supplied = (self.headers.get("Authorization") or "").encode("utf-8")
                return secrets.compare_digest(supplied, f"Bearer {server_ref.bearer_token}".encode("utf-8"))

            def _has_session(self) -> bool:
                jar = dict(part.strip().partition("=")[::2] for part in (self.headers.get("Cookie") or "").split(";"))
                with server_ref.auth_lock:
                    return jar.get("bdd_canvas_session") in server_ref.sessions

            def _handle_launch(self) -> None:
                """POST /api/launch (t119 R1): the CLI's bearer token mints a one-time launch URL; a browser never can."""
                if self.headers.get("Origin") is not None:
                    self._send_json(403, {"error": "browser origin"})
                    return
                if not self._bearer_ok():
                    self._send_json(403 if self._has_session() else 401, {"error": "unauthorized"})
                    return
                data = self._read_json(4096) if self.headers.get("Content-Length", "0") != "0" else {}
                if data:
                    raise ValidationError("the launch body must be empty or {}")
                url = server_ref.mint_launch()
                self._send_json(200, {"url": url, "expires_in": server_ref.launch_ttl})

            def _handle_spec_publish(self) -> None:
                """POST /api/spec-publish (t120 R4.1): the /api/launch rules, then one spec publish now."""
                if self.headers.get("Origin") is not None:
                    return self._send_json(403, {"error": "browser origin"})
                if not self._bearer_ok():
                    return self._send_json(403 if self._has_session() else 401, {"error": "unauthorized"})
                data = self._read_json(4096) if self.headers.get("Content-Length", "0") != "0" else {}
                if data:
                    raise ValidationError("the spec-publish body must be empty or {}")
                res = server_ref.spec_publish()
                self._send_json(res.pop("code"), res)

            def _require_api(self, parsed) -> bool:
                auth_kind = None
                auth_h = self.headers.get("Authorization") or ""
                if auth_h.startswith("Bearer ") and secrets.compare_digest(auth_h[7:], server_ref.bearer_token):
                    auth_kind = "bearer"
                else:
                    for part in (self.headers.get("Cookie") or "").split(";"):
                        k, _, v = part.strip().partition("=")
                        with server_ref.auth_lock:
                            is_sess = k == "bdd_canvas_session" and v in server_ref.sessions
                        if is_sess:
                            auth_kind = "cookie"
                if not auth_kind:
                    self._send_json(401, {"error": "unauthorized"})
                    return False
                if self.command != "GET" and auth_kind == "cookie" and self.headers.get("Origin") not in self._allowed_origins():
                    self._send_json(403, {"error": "missing same-origin Origin header"})
                    return False
                qs = urllib.parse.parse_qs(parsed.query, keep_blank_values=True)
                for key in ("repo", "path"):
                    if key in qs:
                        self._send_json(403, {"error": f"query override {key!r} is forbidden"})
                        return False
                for key in ("stage", "slice"):
                    for val in qs.get(key) or []:
                        if not SAFE_SEG.match(val) or ".." in val or "%2e" in val.lower():
                            self._send_json(400, {"error": f"invalid query param {key!r}"})
                            return False
                return True

            def _read_json(self, max_bytes: int) -> dict:
                cl_raw = self.headers.get("Content-Length")
                try:
                    length = int(cl_raw) if cl_raw is not None else 0
                except ValueError:
                    raise ValidationError("invalid Content-Length") from None
                if length < 0:
                    raise ValidationError("invalid Content-Length")
                if length > max_bytes:
                    rem = min(length, max_bytes + 16 * 1024 * 1024)
                    while rem > 0:
                        chunk = self.rfile.read(min(65536, rem))
                        if not chunk:
                            break
                        rem -= len(chunk)
                    raise PayloadTooLargeError(f"payload exceeds {max_bytes} bytes")
                raw = self.rfile.read(length) if length > 0 else b""
                return parse_strict_json(raw)

            def _slice(self) -> tuple[str, str]:
                hs = hop_state(server_ref.repo)
                return hs["stage"], hs["slice"]

            def do_GET(self):
                if not self._check_host_and_origin():
                    return
                parsed = urllib.parse.urlsplit(self.path)
                path = parsed.path
                if path in STATIC_FILES:
                    fname, ctype = STATIC_FILES[path]
                    fpath = PUBLIC_DIR / fname
                    self._send_bytes(200, fpath.read_bytes(), ctype)
                    return
                if not self._require_api(parsed):
                    return
                try:
                    if path == "/api/context":
                        self._send_json(200, read_context(server_ref.repo, capabilities=server_ref.capabilities()))
                    elif path == "/api/graph":
                        st, sl = self._slice()
                        with server_ref._checkpoint_lock:
                            doc = server_ref.store.read_graph(st, sl)
                        self._send_json(404, {"error": "no graph published"}) if doc is None else self._send_json(200, doc)
                    elif path == "/api/feedback":
                        st, sl = self._slice()
                        qs = urllib.parse.parse_qs(parsed.query)
                        st = (qs.get("stage") or [st])[0]
                        sl = (qs.get("slice") or [sl])[0]
                        fb = server_ref.store.read_feedback(st, sl)
                        wanted = (qs.get("state") or ["all"])[0]
                        if wanted != "all":
                            fb = {**fb, "threads": [t for t in fb["threads"] if t.get("state") == wanted]}
                        self._send_json(200, fb)
                    elif path == "/api/agent":
                        self._send_json(200, server_ref.agent_snapshot())
                    elif path == "/api/delivery":
                        with server_ref.lat_lock:
                            lats = list(server_ref.latencies.values())
                            deltas = list(server_ref.recent_deltas)
                            cp_errs = list(server_ref.checkpoint_errors)
                        self._send_json(200, {
                            "mode": server_ref.capabilities()["mode"],
                            "queued": server_ref.queue.queued_count(),
                            "active_batch_id": server_ref.active_batch_id,
                            "deltas": deltas,
                            "latencies": lats,
                            "checkpoint_errors": cp_errs,
                            "spec_changed_after_graph": server_ref.spec_notice(),
                        })
                    elif path == "/api/evidence":
                        self._send_json(200, read_evidence_bundle(server_ref.repo))
                    elif path == "/api/export":
                        qs = urllib.parse.parse_qs(parsed.query)
                        fmt = (qs.get("format") or [""])[0]
                        if fmt not in ("json", "md", "svg"):
                            self._send_json(400, {"error": f"unsupported browser export format: {fmt!r}"})
                            return
                        view = (qs.get("view") or ["after"])[0]
                        with server_ref.auth_lock:
                            sess_secrets = [*server_ref.sessions, *server_ref.issued_secrets]
                        raw_out, ctype, _ = cap_mod.export_review(
                            server_ref.repo, fmt=fmt, view=view, include_stderr=False, extra_secrets=sess_secrets,
                        )
                        self._send_bytes(200, raw_out, ctype)
                    elif path.startswith("/api/captures/"):
                        cid = path[len("/api/captures/"):]
                        self._send_json(200, cap_mod.get_capture(server_ref.repo, cid))
                    elif path == "/api/events":
                        self._handle_sse()
                    else:
                        self._send_json(404, {"error": "not found"})
                except CorruptDocumentError as exc:
                    self._send_json(500, {"error": str(exc)})
                except (StoreError, SourceRefError) as exc:
                    self._send_json(exc.status_code, {"error": str(exc)})
                except Exception as exc:   # t120 punch: one JSON reply, never a dropped connection
                    self._send_json(500, {"error": f"internal error: {type(exc).__name__}"})

            def _handle_sse(self) -> None:
                self.send_response(200)
                self._sec_headers()
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "keep-alive")
                self.end_headers()
                sub: std_queue.Queue = std_queue.Queue(maxsize=200)
                with server_ref.sse_lock:
                    server_ref.sse_clients.append(sub)
                try:
                    self.wfile.write(f"event: connected\ndata: {json.dumps(server_ref.capabilities())}\n\n".encode("utf-8"))
                    self.wfile.flush()
                    while not server_ref.stopping.is_set():
                        try:
                            chunk = sub.get(timeout=0.5)
                        except std_queue.Empty:
                            chunk = b": keepalive\n\n"
                        self.wfile.write(chunk)
                        self.wfile.flush()
                except OSError:
                    pass
                finally:
                    with server_ref.sse_lock:
                        if sub in server_ref.sse_clients:
                            server_ref.sse_clients.remove(sub)

            def do_PUT(self):
                if not self._check_host_and_origin():
                    return
                parsed = urllib.parse.urlsplit(self.path)
                if not self._require_api(parsed):
                    return
                if parsed.path != "/api/graph":
                    self._send_json(404, {"error": "not found"})
                    return
                try:
                    data = self._read_json(MAX_GRAPH_BYTES)
                    st, sl = self._slice()
                    role = data.get("author_role", "agent")
                    res = server_ref.store.write_graph(
                        st, sl, data.get("graph"),
                        base_revision=_safe_int(data.get("base_revision"), "base_revision", -1),
                        base_document_hash=str(data.get("base_document_hash", "")),
                        expected_context=data.get("expected_context"),
                        client_request_id=str(data.get("client_request_id", "")),
                        author_role=role,
                        edit_summary=data.get("edit_summary", ""),
                        reconcile=data.get("reconcile", False),
                    )
                    if not res.get("duplicate"):
                        server_ref.broadcast("graph_updated", {"revision": res["revision"], "document_hash": res["document_hash"]})
                        if res.get("orphans_changed"):
                            server_ref.broadcast("feedback_updated", {"revision": res["revision"]})
                        if role == "agent":
                            server_ref.maybe_auto_open(st, sl, hop_state(server_ref.repo)["hop"])
                    self._send_json(200, res)
                except StoreError as exc:
                    self._send_json(exc.status_code, {"error": str(exc)})
                except Exception as exc:   # t120 punch: one JSON reply, never a dropped connection
                    self._send_json(500, {"error": f"internal error: {type(exc).__name__}"})

            def do_POST(self):
                if not self._check_host_and_origin():
                    return
                parsed = urllib.parse.urlsplit(self.path)
                path = parsed.path
                try:
                    if path == "/api/launch":
                        return self._handle_launch()
                    if path == "/api/spec-publish":
                        return self._handle_spec_publish()
                    if path == "/api/session":
                        if self.headers.get("Origin") not in self._allowed_origins():
                            self._send_json(403, {"error": "missing same-origin Origin header"})
                            return
                        data = self._read_json(65536)
                        supplied = str(data.get("launch_secret") or "")
                        with server_ref.auth_lock:
                            expires = server_ref.launch_expires
                            expired = expires is not None and time.monotonic() > expires
                            if expired or server_ref.launch_consumed or not secrets.compare_digest(supplied, server_ref.launch_secret):
                                self._send_json(401, {"error": "invalid or consumed launch_secret"})
                                return
                            server_ref.launch_consumed = True
                            cookie_val = secrets.token_hex(32)
                            server_ref.sessions.add(cookie_val)
                        self._send_json(200, {"authenticated": True},
                                        {"Set-Cookie": f"bdd_canvas_session={cookie_val}; HttpOnly; SameSite=Strict; Path=/"})
                        return

                    if not self._require_api(parsed):
                        return

                    if path == "/api/feedback":
                        data = self._read_json(MAX_FEEDBACK_MUTATION_BYTES)
                        action = data.get("action")
                        st, sl = self._slice()
                        if action in ("resolve", "reopen"):
                            res = server_ref.store.set_thread_state(
                                st, sl, action=action, thread_id=str(data.get("thread_id", "")),
                                author_role=str(data.get("author_role", "")),
                                author_label=str(data.get("author_label", "")),
                                base_revision=_safe_int(data.get("base_revision"), "base_revision", -1),
                                base_document_hash=str(data.get("base_document_hash", "")),
                                expected_context=data.get("expected_context"),
                                client_request_id=str(data.get("client_request_id", "")),
                            )
                            server_ref.broadcast("feedback_updated", {"revision": res["revision"]})
                            self._send_json(200, res)
                        elif action == "comment":
                            body_text = data.get("body", "")
                            if isinstance(body_text, str) and len(body_text.encode("utf-8")) > MAX_MESSAGE_BYTES:
                                raise PayloadTooLargeError(f"message body exceeds {MAX_MESSAGE_BYTES} bytes")
                            role = str(data.get("author_role", "human"))
                            obs_rev = _safe_int(data.get("observed_graph_revision"), "observed_graph_revision", 0)
                            base_rev = _safe_int(data.get("base_revision"), "base_revision", -1)
                            rid = str(data.get("client_request_id", ""))
                            with server_ref._submit_lock:
                                enqueue = server_ref.is_connected() and role == "human"

                                def check_cap():
                                    if enqueue and server_ref.queue.outstanding_count(sl) >= MAX_OUTSTANDING_PER_SLICE:
                                        raise TooManyRequestsError("queue_full: too many outstanding messages")

                                t_sub = time.time()
                                d_status = "answered" if role == "agent" else ("queued" if enqueue else "saved_disconnected")
                                res = server_ref.store.add_comment(
                                    st, sl, view=str(data.get("view", "after")),
                                    anchor_kind=str(data.get("anchor_kind", "node")),
                                    anchor_id=str(data.get("anchor_id", "")),
                                    author_role=role, author_label=str(data.get("author_label", role)),
                                    body=body_text, observed_graph_revision=obs_rev,
                                    base_revision=base_rev,
                                    base_document_hash=str(data.get("base_document_hash", "")),
                                    expected_context=data.get("expected_context"),
                                    client_request_id=rid, thread_id=data.get("thread_id"),
                                    delivery_status=d_status, precheck=check_cap,
                                )
                                if res.get("duplicate"):
                                    self._send_json(200, res)
                                    return
                                if enqueue:
                                    server_ref.queue.submit(
                                        slice_name=sl, thread_id=res["thread_id"],
                                        anchor_id=str(data.get("anchor_id", "")), body=body_text,
                                        client_request_id=rid, context=bridge_context(server_ref.repo),
                                        now=t_sub, message_id=res["message_id"],
                                    )
                                    with server_ref.lat_lock:
                                        server_ref.latencies[res["message_id"]] = {
                                            "message_id": res["message_id"], "submitted_at": t_sub,
                                            "receipt_ms": round((time.time() - t_sub) * 1000.0, 2),
                                        }
                            server_ref.broadcast("feedback_updated", {"revision": res["revision"]})
                            self._send_json(201, res)
                        else:
                            self._send_json(400, {"error": f"unsupported feedback action: {action!r}"})
                    elif path == "/api/feedback/acknowledgments":
                        data = self._read_json(MAX_FEEDBACK_MUTATION_BYTES)
                        st, sl = self._slice()
                        res = server_ref.store.add_acknowledgment(
                            st, sl, agent_label=str(data.get("agent_label", "agent")),
                            feedback_revision=_safe_int(data.get("feedback_revision"), "feedback_revision"),
                            feedback_hash=str(data.get("feedback_hash", "")),
                            message_ids=data.get("message_ids") or [],
                            base_revision=_safe_int(data.get("base_revision"), "base_revision", -1),
                            base_document_hash=str(data.get("base_document_hash", "")),
                            expected_context=data.get("expected_context"),
                            client_request_id=str(data.get("client_request_id", "")),
                        )
                        server_ref.broadcast("feedback_updated", {"revision": res["revision"]})
                        self._send_json(200, res)
                    elif path.startswith("/api/feedback/") and path.endswith("/cancel"):
                        mid = path[len("/api/feedback/"):-len("/cancel")]
                        if not SAFE_SEG.match(mid):
                            self._send_json(400, {"error": "invalid message id"})
                            return
                        resp = owner_mod.request(server_ref.repo, {"op": "cancel", "message": mid})
                        if resp is None:
                            self._send_json(409, {"error": "no connected bridge owner"})
                            return
                        st, sl = self._slice()
                        if "error" not in resp and resp.get("status") == "cancelled" and all((st, sl)):
                            server_ref.store.update_message_status(st, sl, mid, "cancelled")
                            server_ref.broadcast("feedback_updated", {"message_id": mid})
                        self._send_json(200 if "error" not in resp else 409, resp)
                    elif path == "/api/captures":
                        data = self._read_json(65536)
                        opts = cap_mod.parse_capture_create(data)
                        st, sl = self._slice()
                        connected = server_ref.browser_client_count() > 0
                        rec = cap_mod.create_capture(
                            server_ref.repo, stage=st, slice_name=sl, browser_connected=connected, **opts,
                        )
                        if not connected:
                            self._send_json(503, rec)
                        else:
                            server_ref.broadcast("capture_requested", {
                                "capture_id": rec["capture_id"], "stage": st, "slice": sl,
                                "view": rec["view"], "revision": rec["revision"],
                                "document_hash": rec["document_hash"],
                                "evidence_freshness": rec["evidence_freshness"],
                                "max_edge": cap_mod.MAX_PNG_EDGE,
                            })
                            self._send_json(202, rec)
                    elif path.startswith("/api/captures/") and path.endswith("/upload"):
                        cid = path[len("/api/captures/"):-len("/upload")]
                        data = self._read_json(cap_mod.MAX_CAPTURE_UPLOAD_BYTES)
                        up = cap_mod.parse_capture_upload(data)
                        rec = cap_mod.upload_capture(server_ref.repo, cid, **up)
                        server_ref.broadcast("capture_updated", {"capture_id": cid, "status": rec["status"]})
                        self._send_json(200, rec)
                    elif path in ("/api/agent/pause", "/api/agent/resume"):
                        op = "pause" if path.endswith("/pause") else "resume"
                        resp = owner_mod.request(server_ref.repo, {"op": op})
                        if resp is None:
                            self._send_json(409, {"error": "no connected bridge owner"})
                        elif "error" in resp:
                            self._send_json(409, resp)
                        else:
                            try:
                                server_ref._poll_events_once()
                            except (StoreError, OSError):
                                pass
                            self._send_json(200, resp)
                    else:
                        self._send_json(404, {"error": "not found"})
                except StoreError as exc:
                    self._send_json(exc.status_code, {"error": str(exc)})
                except QueueOverflowError as exc:
                    self._send_json(429, {"error": str(exc)})
                except Exception as exc:   # t120 punch: one JSON reply, never a dropped connection
                    self._send_json(500, {"error": f"internal error: {type(exc).__name__}"})

        class LoopbackServer(ThreadingHTTPServer):
            allow_reuse_address = True
            daemon_threads = True

        self.httpd = LoopbackServer(("127.0.0.1", self.requested_port), Handler)
        self.port = int(self.httpd.server_address[1])
        conn_file = self._write_server_json()
        self._reconcile_canonical_to_outbox()
        threading.Thread(target=self._dispatch_loop, daemon=True).start()
        threading.Thread(target=self._event_pump_loop, daemon=True).start()
        threading.Thread(target=self._spec_watch_loop, daemon=True).start()
        self._open_at_start()
        return {
            "url": f"http://127.0.0.1:{self.port}", "port": self.port, "pid": os.getpid(),
            "connection_file": str(conn_file), "mode": self.capabilities()["mode"], "status": "running",
            "open": OPEN_HINT,
        }

    def install_signal_handlers(self) -> None:
        def on_term(*_):
            self.stopping.set()
            if self.httpd is not None:
                threading.Thread(target=self.httpd.shutdown).start()

        signal.signal(signal.SIGTERM, on_term)
        signal.signal(signal.SIGINT, on_term)

    def serve_forever(self) -> None:
        try:
            self.httpd.serve_forever(poll_interval=0.2)
        finally:
            self.shutdown()

    def shutdown(self) -> None:
        self.stopping.set()
        if not self.locked:
            return
        if self.httpd is not None:
            try:
                self.httpd.server_close()
            except OSError:
                pass
        for name in ("server.json", "server.pid"):
            try:
                (self.dir / name).unlink()
            except FileNotFoundError:
                pass
        if self.lock_fh is not None:
            try:
                fcntl.flock(self.lock_fh, fcntl.LOCK_UN)
                self.lock_fh.close()
            except OSError:
                pass
            self.lock_fh = None


def main(argv: list[str] | None = None) -> int:
    import argparse
    ap = argparse.ArgumentParser(prog="canvas.server")
    ap.add_argument("--repo", required=True)
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--open", action="store_true")
    ap.add_argument("--no-auto-dispatch", action="store_true")
    ap.add_argument("--ready-fd", type=int)
    args = ap.parse_args(argv)

    srv = CanvasServer(Path(args.repo), port=args.port, auto_open=args.open, auto_dispatch=not args.no_auto_dispatch)
    ready = os.fdopen(args.ready_fd, "w") if args.ready_fd is not None else None

    def emit(obj: dict) -> None:
        line = json.dumps(obj) + "\n"
        if ready is not None:
            ready.write(line)
            ready.flush()
            ready.close()
        else:
            sys.stdout.write(line)
            sys.stdout.flush()

    try:
        report = srv.start()
    except Exception as exc:
        emit({"error": str(exc)})
        srv.shutdown()
        return 1

    srv.install_signal_handlers()
    emit(report)
    srv.serve_forever()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
