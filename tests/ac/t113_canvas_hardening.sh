#!/usr/bin/env bash
# Acceptance tests for 05b slice t113-canvas-hardening (C1 switch-review R2-R9 hardening + operator docs).
# Frozen oracle written at GENERATE; EXECUTE builds against it and does not edit it.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}"

TMP="$(mktemp -d)"
REPOS=()
PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do
    kill "$p" >/dev/null 2>&1 || true
  done
  for r in "${REPOS[@]:-}"; do
    python3 -m canvas serve-stop --repo "$r" >/dev/null 2>&1 || true
    python3 -m canvas stop --repo "$r" >/dev/null 2>&1 || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

fail=0
t() {
  local id="$1" ok="$2" label="$3"
  if [[ "$ok" -eq 1 ]]; then echo "PASS  $id  $label"
  else echo "FAIL  $id  $label"; fail=1; fi
}

mkrepo() {
  local d="$1"
  mkdir -p "$d/docs/cascade/laws" "$d/.cascade" "$d/src" "$d/secrets" "$d/credentials"
  git -C "$d" init -q -b main
  git -C "$d" config user.email "test@example.com"
  git -C "$d" config user.name "test"
  printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$d/docs/cascade/hop-state.md"
  printf '# Envelope\n<EDIT>\n### D1 — sample law\ncheck:  true\nbreak:  false\n</EDIT>\n' > "$d/docs/cascade/envelope.md"
  printf 'def hello():\n    return "ok"\n' > "$d/src/app.py"
  printf 'API_KEY=topsecret\n' > "$d/secrets/api.txt"
  printf '{"pw":"nope"}\n' > "$d/credentials/prod.json"
  ln -s /etc/hosts "$d/src/escape.txt"
  git -C "$d" add docs/ src/app.py
  git -C "$d" commit -qm init
  REPOS+=("$d")
}

# ---------- AC1: Bridge & server resilience (R2 + R7) ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
python3 - "$R1" <<'PY' || ok=0
import http.client, json, sys, threading, time
from pathlib import Path
from canvas import owner as owner_mod
from canvas.bridge import SessionBridge, context as bridge_context
from canvas.queue import FeedbackQueue
from canvas.server import CanvasServer
from canvas.store import StoreError

repo = Path(sys.argv[1])

# 1. SessionBridge.events() returns epoch AND _dispatch() emits batch_dispatched only on actual dispatch
class DummyAdapter:
    host = "codex"
    session_id = "s_dummy"
    pid = 1234
    on_event = None
    def alive(self): return True
    def foreign_records(self): return []
    def account_ok(self): return True
    def thread_busy(self): return False
    def start_turn(self, prompt, read_only):
        bid = prompt.splitlines()[0][len("[BATCH:"):-1]
        mid = [l.split(": ", 1)[1] for l in prompt.splitlines() if l.startswith("QUESTION_ID: ")][0]
        def finish():
            time.sleep(0.02)
            self.on_event("text_delta", turn_id="t_1", delta="hi ")
            self.on_event("turn_completed", turn_id="t_1", status="completed", text=f"ACK {bid}: {mid}\nREPLY {mid}: ok\n")
        threading.Thread(target=finish, daemon=True).start()
        return "t_1"

q = FeedbackQueue(repo / ".cascade/canvas/bridge.db")
br = SessionBridge(repo, DummyAdapter(), q, "epoch-alpha")
ev0 = br.events(0)
assert ev0.get("epoch") == "epoch-alpha", ev0

t0 = time.time()
s_msg = q.submit(slice_name="s1", thread_id="th0", anchor_id="n1", body="ping",
                 client_request_id="cr-br-1", context=bridge_context(repo), now=t0)
# batch_wait tick must NOT emit batch_dispatched
r_wait = br.tick(t0 + 0.05, 5.0)
assert r_wait["dispatched"] is False and r_wait["reason"] == "batch_wait", r_wait
assert br.events(0)["events"] == [], br.events(0)
# ready tick emits batch_dispatched strictly before text_delta and turn_completed
r_go = br.tick(t0 + 1.0, 5.0)
assert r_go["dispatched"] is True and r_go["state"] == "completed", r_go
evs = br.events(0)["events"]
kinds = [e["kind"] for e in evs]
assert kinds[0] == "batch_dispatched" and "text_delta" in kinds and kinds[-1] == "turn_completed", evs
assert evs[0]["message_ids"] == [s_msg["message_id"]], evs[0]

# 2. Owner restart resets _last_seq independently on:
#    (a) seq < _last_seq with SAME epoch;
#    (b) epoch change at EQUAL seq;
#    (c) steady-state same epoch & seq >= _last_seq does NOT re-poll since_seq=0!
srv = CanvasServer(repo, port=0, auto_dispatch=False)
srv._last_seq = 5
srv._owner_epoch = "epoch-A"
calls = []
orig_req = owner_mod.request
try:
    # (a) seq drop alone (same epoch)
    def req_seq_drop(_repo, payload, timeout=3.0):
        calls.append(payload)
        if payload.get("since_seq", 0) >= 5:
            return {"seq": 2, "epoch": "epoch-A", "host": "codex", "active_batch_id": None, "events": []}
        return {
            "seq": 2, "epoch": "epoch-A", "host": "codex", "active_batch_id": None,
            "events": [{"seq": 2, "kind": "text_delta", "batch_id": "b1", "turn_id": "t1", "message_ids": ["m1"], "delta": "seq-drop"}],
        }
    owner_mod.request = req_seq_drop
    srv._poll_events_once()
    assert [c["since_seq"] for c in calls] == [5, 0], calls
    assert srv._last_seq == 2 and any(d["delta"] == "seq-drop" for d in srv.recent_deltas), (srv._last_seq, list(srv.recent_deltas))

    # (b) steady-state same epoch & seq == _last_seq -> exactly ONE poll (no reset to 0!)
    calls.clear()
    def req_steady(_repo, payload, timeout=3.0):
        calls.append(payload)
        return {"seq": 2, "epoch": "epoch-A", "host": "codex", "active_batch_id": None, "events": []}
    owner_mod.request = req_steady
    srv._poll_events_once()
    assert [c["since_seq"] for c in calls] == [2], f"steady-state poll unexpectedly reset: {calls}"

    # (c) same seq (2 == 2) but NEW epoch (epoch-B) -> resets and delivers event seq=2!
    calls.clear()
    def req_epoch_change(_repo, payload, timeout=3.0):
        calls.append(payload)
        if payload.get("since_seq", 0) >= 2:
            return {"seq": 2, "epoch": "epoch-B", "host": "codex", "active_batch_id": None, "events": []}
        return {
            "seq": 2, "epoch": "epoch-B", "host": "codex", "active_batch_id": None,
            "events": [{"seq": 2, "kind": "text_delta", "batch_id": "b2", "turn_id": "t2", "message_ids": ["m2"], "delta": "epoch-swap"}],
        }
    owner_mod.request = req_epoch_change
    srv._poll_events_once()
    assert [c["since_seq"] for c in calls] == [2, 0], calls
    assert srv._owner_epoch == "epoch-B" and any(d["delta"] == "epoch-swap" for d in srv.recent_deltas)

    # 3. _poll_events_once: error/None responses, active_batch_id, batch_dispatched, text_delta (first_delta_at + SSE), turn_completed dispatch
    for err_resp in (None, {"error": "owner gone"}):
        owner_mod.request = lambda _r, _p, timeout=3.0, _e=err_resp: _e
        srv._poll_events_once()

    # Post-reset error/None response also handled cleanly
    def req_reset_then_err(_repo, payload, timeout=3.0):
        if payload.get("since_seq", 0) > 0:
            return {"seq": 1, "epoch": "epoch-C", "events": []}
        return {"error": "restarted owner crashed"}
    owner_mod.request = req_reset_then_err
    srv._poll_events_once()
    assert srv._last_seq == 0

    now_sub = time.time() - 0.1
    srv.latencies["m_target"] = {"message_id": "m_target", "submitted_at": now_sub, "receipt_ms": 1.0}
    srv.latencies["m_other"] = {"message_id": "m_other", "submitted_at": now_sub, "receipt_ms": 1.0}
    import queue as std_queue
    sse_q1 = std_queue.Queue(maxsize=20)
    with srv.sse_lock:
        srv.sse_clients.append(sse_q1)
    completed_seen = []
    orig_hcb = srv._handle_completed_batch
    srv._handle_completed_batch = lambda co, hl: completed_seen.append((co["batch_id"], hl))
    def req_full_events(_repo, payload, timeout=3.0):
        return {
            "seq": 5, "epoch": "epoch-B", "host": "codex", "active_batch_id": "b3",
            "events": [
                {"seq": 3, "kind": "batch_dispatched", "ts": now_sub + 0.05, "batch_id": "b3", "turn_id": "t3", "message_ids": ["m_target"]},
                {"seq": 4, "kind": "text_delta", "batch_id": "b3", "turn_id": "t3", "message_ids": ["m_target"], "delta": "tok1"},
                {"seq": 5, "kind": "turn_completed", "batch_id": "b3", "turn_id": "t3", "status": "completed", "text": "", "results": []},
            ],
        }
    owner_mod.request = req_full_events
    srv._poll_events_once()
    srv._handle_completed_batch = orig_hcb
    assert srv.active_batch_id == "b3", srv.active_batch_id
    assert "dispatched_at" in srv.latencies["m_target"] and srv.latencies["m_target"]["dispatch_ms"] >= 0, srv.latencies["m_target"]
    assert "first_delta_at" in srv.latencies["m_target"] and srv.latencies["m_target"]["first_delta_ms"] >= 0, srv.latencies["m_target"]
    assert "dispatched_at" not in srv.latencies["m_other"], f"unrelated latency entry stamped: {srv.latencies['m_other']}"
    assert b"event: delivery_delta" in sse_q1.get(timeout=2.0)
    assert completed_seen == [("b3", "codex")], completed_seen

    # _dispatch_once guards (auto_dispatch, connected, queued_count, blocker) AND actually calls tick without premature dispatched_at!
    tick_calls = {"n": 0}
    conn_flag = {"on": True}
    def req_wait_tick(_repo, payload, timeout=None):
        if payload.get("op") == "hello":
            return {"owner_pid": 1, "session_id": "s1", "host": "codex"} if conn_flag["on"] else None
        if payload.get("op") == "tick":
            tick_calls["n"] += 1
            return {"dispatched": False, "reason": "batch_wait"}
        return {}
    owner_mod.request = req_wait_tick
    srv.active_batch_id = None
    # Empty queue -> 0 ticks
    srv.auto_dispatch = True
    srv._dispatch_once()
    assert tick_calls["n"] == 0, tick_calls
    sub2 = srv.queue.submit(slice_name="s1", thread_id="th1", anchor_id="n1", body="q2", client_request_id="cr2",
                            context=bridge_context(repo), now=time.time())
    # auto_dispatch=False -> 0 ticks
    srv.auto_dispatch = False
    srv._dispatch_once()
    assert tick_calls["n"] == 0, tick_calls
    # disconnected -> 0 ticks
    srv.auto_dispatch = True
    conn_flag["on"] = False
    srv._dispatch_once()
    assert tick_calls["n"] == 0, tick_calls
    # paused blocker -> 0 ticks
    conn_flag["on"] = True
    srv.queue.set_flag("paused", "1")
    srv._dispatch_once()
    assert tick_calls["n"] == 0, tick_calls
    srv.queue.set_flag("paused", None)
    # unblocked + connected + queued -> tick IS called once, and m_other still has no dispatched_at!
    srv._dispatch_once()
    assert tick_calls["n"] == 1, tick_calls
    assert "dispatched_at" not in srv.latencies["m_other"], srv.latencies["m_other"]

    # 4. Deterministic fault isolation: BOTH loops must survive StoreError AND OSError and reach hit #3!
    poll_hits, disp_hits = {"n": 0}, {"n": 0}
    poll_done, disp_done = threading.Event(), threading.Event()
    def flaky_poll():
        poll_hits["n"] += 1
        if poll_hits["n"] == 1:
            raise StoreError("transient store error")
        if poll_hits["n"] == 2:
            raise OSError("transient os error")
        poll_done.set()
    def flaky_disp():
        disp_hits["n"] += 1
        if disp_hits["n"] == 1:
            raise StoreError("transient store error")
        if disp_hits["n"] == 2:
            raise OSError("transient os error")
        disp_done.set()

    orig_poll, orig_disp = srv._poll_events_once, srv._dispatch_once
    srv._poll_events_once, srv._dispatch_once = flaky_poll, flaky_disp
    t_pump = threading.Thread(target=srv._event_pump_loop, daemon=True)
    t_disp = threading.Thread(target=srv._dispatch_loop, daemon=True)
    t_pump.start(); t_disp.start()
    assert poll_done.wait(timeout=3.0), f"_event_pump_loop failed to reach hit 3: {poll_hits}"
    assert disp_done.wait(timeout=3.0), f"_dispatch_loop failed to reach hit 3: {disp_hits}"
    srv.stopping.set()
    t_pump.join(timeout=3.0); t_disp.join(timeout=3.0)
    assert poll_hits["n"] >= 3 and disp_hits["n"] >= 3, (poll_hits, disp_hits)
    srv._poll_events_once, srv._dispatch_once = orig_poll, orig_disp
    srv.stopping.clear()

    # 5. Open batch surfaces blocked_reason="reconcile_needed" via GET /api/agent (and skips active_batch_id)
    bid = srv.queue.new_batch([sub2["message_id"]], "codex", 9999, "ep1")
    srv.auto_dispatch = False
    srv.start()
    st_thread = threading.Thread(target=srv.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
    st_thread.start()
    try:
        def get_agent():
            c = http.client.HTTPConnection("127.0.0.1", srv.port, timeout=5)
            c.request("GET", "/api/agent", headers={"Authorization": f"Bearer {srv.bearer_token}"})
            r = c.getresponse(); body = json.loads(r.read()); c.close()
            return r.status, body
        st_a, ag1 = get_agent()
        assert st_a == 200 and ag1["blocked_reason"] == "reconcile_needed", (st_a, ag1)
        srv.active_batch_id = bid
        st_a2, ag2 = get_agent()
        assert st_a2 == 200 and ag2["blocked_reason"] is None, (st_a2, ag2)
        srv.active_batch_id = None
        srv.queue.update_batch(bid, state="done")
        st_a3, ag3 = get_agent()
        assert st_a3 == 200 and ag3["blocked_reason"] is None, (st_a3, ag3)
    finally:
        srv.stopping.set()
        if srv.httpd:
            srv.httpd.shutdown()
        srv.shutdown()
finally:
    owner_mod.request = orig_req
PY
t AC1 "$ok" "owner restart epoch/seq reset, batch_dispatched latency, deterministic loop fault isolation, GET /api/agent reconcile_needed"

# ---------- AC2: Browser UI hardening + t112 UI regression ----------
ok=1
ui_h="$(node "$ROOT/tests/fixtures/t113/check_ui_hardening.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  check_ui_hardening.mjs failed: $ui_h"; }
ui_112="$(node "$ROOT/tests/fixtures/t112/check_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t112 check_ui.mjs failed: $ui_112"; }
t AC2 "$ok" "browser 404/500 SSE bootstrap, submit guards, reconnect catch+banner clear, #context-meta, tab aria/active, checkpoint_error, stream clear, exact-first/truncated/missing source matching"

# ---------- AC3: Feedback, source & HTTP/store validation (R4, R5, R6) ----------
ok=1
R3="$TMP/r3"; mkrepo "$R3"
python3 - "$R3" <<'PY' || ok=0
import base64, concurrent.futures, http.client, json, os, queue as std_queue, socket, sys, threading, time
from pathlib import Path
from canvas import owner as owner_mod
from canvas.context import SourceRefError, read_context, read_source_ref
from canvas.publish import CheckpointError, extract_graph_payload
from canvas.queue import MAX_OUTSTANDING_PER_SLICE
from canvas.server import CanvasServer
from canvas.store import MAX_GRAPH_BYTES, CanvasStore, PayloadTooLargeError, ValidationError, parse_strict_json

repo = Path(sys.argv[1])
store = CanvasStore(repo)
ctx = read_context(repo)
exp = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}

# 1. Source refs: valid file, clamped/default bounds, sensitive dirs, directories, symlink escape, missing file, invalid bounds
good = read_source_ref(repo, {"path": "src/app.py", "start_line": 1, "end_line": 2})
assert good["freshness"] == "unverified" and 'def hello():' in good["excerpt"] and good["start_line"] == 1 and good["end_line"] == 2, good
good_zero = read_source_ref(repo, {"path": "src/app.py", "start_line": 0})
assert good_zero["start_line"] == 1 and good_zero["end_line"] == 2, good_zero

for bad in ("secrets/api.txt", "credentials/prod.json", "secrets/does_not_exist.txt", "src", "src/escape.txt"):
    try:
        read_source_ref(repo, {"path": bad})
        raise AssertionError(f"forbidden path allowed: {bad}")
    except SourceRefError:
        pass

missing = read_source_ref(repo, {"path": "src/no_such_file.py", "start_line": 3, "end_line": 9})
assert missing["freshness"] == "missing" and missing["excerpt"] == "" and missing["start_line"] == 3 and missing["end_line"] == 9, missing

for bad_ref in (
    {"path": "src/app.py", "start_line": "abc"},
    {"path": "src/app.py", "end_line": True},
    {"path": "src/no_such_file.py", "start_line": "bad"},
):
    try:
        read_source_ref(repo, bad_ref)
        raise AssertionError(f"invalid line bound allowed: {bad_ref}")
    except SourceRefError:
        pass

# 2. parse_strict_json requires JSON object; MAX_GRAPH_BYTES enforced directly in store & publish (and small valid payload decodes!)
for bad_json in (b"[1,2,3]", b'"str"', b"42", b"true"):
    try:
        parse_strict_json(bad_json)
        raise AssertionError(f"non-object JSON allowed: {bad_json}")
    except ValidationError:
        pass
assert parse_strict_json(b'{"a":1}') == {"a": 1}

small_graph = {
    "schema_version": 1, "title": "Small", "spec_ref": "s", "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "N1", "kind": "service", "x": 1, "y": 1,
                                   "description": "ok", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
}
small_b64 = base64.b64encode(json.dumps(small_graph).encode("utf-8")).decode("ascii")
assert extract_graph_payload(f"GRAPH_JSON_BASE64: {small_b64}\n")["title"] == "Small"

big_graph = {
    "schema_version": 1, "title": "Big", "spec_ref": "s", "source_tree_fingerprint": "f",
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "N1", "kind": "service", "x": 1, "y": 1,
                                   "description": "x" * (MAX_GRAPH_BYTES + 1024),
                                   "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
}
try:
    store.write_graph("05b", "s1", big_graph, base_revision=0, base_document_hash="", expected_context=exp, client_request_id="big-g")
    raise AssertionError("oversize graph allowed in CanvasStore.write_graph()")
except PayloadTooLargeError:
    pass

big_b64 = base64.b64encode(json.dumps(big_graph).encode("utf-8")).decode("ascii")
for bad_cp in (f"GRAPH_JSON_BASE64: {big_b64}\n", "GRAPH_JSON_BASE64: !!!not-b64!!!\n"):
    try:
        extract_graph_payload(bad_cp)
        raise AssertionError("invalid GRAPH_JSON_BASE64 allowed in extract_graph_payload()")
    except CheckpointError:
        pass

# 3. Start in-process CanvasServer with mocked owner for fast HTTP/R4/R6 verification
srv = CanvasServer(repo, port=0, auto_dispatch=False)
fake_owner_state = {"connected": True, "cancel_status": "cancelling"}
orig_req = owner_mod.request
def fake_owner(_repo, payload, timeout=30.0):
    if not fake_owner_state["connected"]:
        return None
    op = payload.get("op")
    if op == "hello":
        return {"owner_pid": 1, "session_id": "s_mock", "host": "codex"}
    if op == "events":
        return {"seq": 0, "epoch": "ep", "events": [], "active_batch_id": None, "host": "codex"}
    if op == "cancel":
        return {"message_id": payload["message"], "status": fake_owner_state["cancel_status"]}
    return {}

owner_mod.request = fake_owner
try:
    srv.start()
    srv_thread = threading.Thread(target=srv.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
    srv_thread.start()
    port, token = srv.port, srv.bearer_token

    def api(method, path, body=None, raw_body=None, extra_headers=None):
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        h = {"Authorization": f"Bearer {token}", **(extra_headers or {})}
        data = raw_body if raw_body is not None else (json.dumps(body).encode() if body is not None else None)
        if data is not None and "Content-Type" not in h:
            h["Content-Type"] = "application/json"
        c.request(method, path, body=data, headers=h)
        r = c.getresponse(); b = r.read(); c.close()
        return r.status, json.loads(b) if b else {}

    # Valid PUT /api/graph succeeds (and invalid base_revision: "bad" / True returns 400)
    assert api("PUT", "/api/graph", {"base_revision": "bad", "base_document_hash": "", "expected_context": exp, "client_request_id": "x1", "graph": small_graph})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": True, "base_document_hash": "", "expected_context": exp, "client_request_id": "x2", "graph": small_graph})[0] == 400
    st_g, g_res = api("PUT", "/api/graph", {"base_revision": 0, "base_document_hash": "", "expected_context": exp, "client_request_id": "g1", "graph": small_graph})
    assert st_g == 200 and g_res["revision"] == 1, (st_g, g_res)

    # Missing Host header -> 403
    with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
        s.sendall(f"GET /api/context HTTP/1.0\r\nAuthorization: Bearer {token}\r\n\r\n".encode())
        resp_raw = s.recv(4096).decode("utf-8", errors="replace")
    assert "403" in resp_raw.splitlines()[0], f"missing Host did not return 403: {resp_raw!r}"

    # Non-object JSON, non-int/bool base_revision & observed_graph_revision, invalid/negative Content-Length -> 400
    assert api("POST", "/api/feedback", raw_body=b"[1,2]")[0] == 400
    assert api("POST", "/api/feedback", {"action": "comment", "base_revision": "nope", "base_document_hash": "", "expected_context": exp, "client_request_id": "x", "view": "after", "anchor_kind": "node", "anchor_id": "n1", "body": "hi"})[0] == 400
    assert api("POST", "/api/feedback", {"action": "comment", "base_revision": False, "base_document_hash": "", "expected_context": exp, "client_request_id": "x", "view": "after", "anchor_kind": "node", "anchor_id": "n1", "body": "hi"})[0] == 400
    assert api("POST", "/api/feedback", {"action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp, "client_request_id": "x", "view": "after", "anchor_kind": "node", "anchor_id": "n1", "body": "hi", "observed_graph_revision": "bad"})[0] == 400
    assert api("POST", "/api/feedback", {"action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp, "client_request_id": "x", "view": "after", "anchor_kind": "node", "anchor_id": "n1", "body": "hi", "observed_graph_revision": True})[0] == 400
    for bad_len in ("nope", "-5"):
        with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
            s.sendall(f"POST /api/feedback HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nAuthorization: Bearer {token}\r\nContent-Length: {bad_len}\r\n\r\n".encode())
            bad_cl = s.recv(4096).decode("utf-8", errors="replace")
        assert "400" in bad_cl.splitlines()[0], f"bad Content-Length {bad_len} did not return 400: {bad_cl!r}"

    # Create comment; verify receipt latency, negative/omitted/bool feedback_revision -> 400 AND valid ack -> 200 AND direct store.add_acknowledgment validation
    st, c1 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "c1", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "q1", "observed_graph_revision": 1,
    })
    assert st == 201 and c1["delivery_status"] == "queued", (st, c1)
    assert c1["message_id"] in srv.latencies and srv.latencies[c1["message_id"]]["receipt_ms"] >= 0, srv.latencies

    # Disconnected comment -> saved_disconnected, agent comment -> answered, state filter works
    fake_owner_state["connected"] = False
    st_d, cd = api("POST", "/api/feedback", {
        "action": "comment", "thread_id": c1["thread_id"], "base_revision": c1["revision"],
        "base_document_hash": c1["document_hash"], "expected_context": exp,
        "client_request_id": "c1-disc", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "offline q", "observed_graph_revision": 1,
    })
    fake_owner_state["connected"] = True
    assert st_d == 201 and cd["delivery_status"] == "saved_disconnected", (st_d, cd)
    st_ag, cag = api("POST", "/api/feedback", {
        "action": "comment", "thread_id": c1["thread_id"], "base_revision": cd["revision"],
        "base_document_hash": cd["document_hash"], "expected_context": exp,
        "client_request_id": "c1-ag", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "agent", "author_label": "codex", "body": "agent reply", "observed_graph_revision": 1,
    })
    assert st_ag == 201 and cag["delivery_status"] == "answered" and cag["state"] == "answered", (st_ag, cag)
    _, fb_filt = api("GET", "/api/feedback?state=answered")
    assert len(fb_filt["threads"]) == 1 and fb_filt["threads"][0]["state"] == "answered", fb_filt
    _, fb_filt_open = api("GET", "/api/feedback?state=open")
    assert fb_filt_open["threads"] == [], fb_filt_open
    c1 = {**c1, "revision": cag["revision"], "document_hash": cag["document_hash"]}

    for bad_ack_rev in (-1, True, "bad"):
        try:
            store.add_acknowledgment("05b", "s1", agent_label="a", feedback_revision=bad_ack_rev,
                                     feedback_hash=c1["document_hash"], message_ids=[c1["message_id"]],
                                     base_revision=c1["revision"], base_document_hash=c1["document_hash"],
                                     expected_context=exp, client_request_id=f"s-ack-{bad_ack_rev}")
            raise AssertionError(f"bad feedback_revision allowed in store: {bad_ack_rev}")
        except ValidationError:
            pass

    for bad_payload in (
        {"feedback_revision": -1, "client_request_id": "ack-neg"},
        {"feedback_revision": True, "client_request_id": "ack-bool"},
        {"client_request_id": "ack-omit"},
    ):
        assert api("POST", "/api/feedback/acknowledgments", {
            "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp,
            "agent_label": "a", "feedback_hash": c1["document_hash"], "message_ids": [c1["message_id"]], **bad_payload,
        })[0] == 400, bad_payload

    st_ack, ack_ok = api("POST", "/api/feedback/acknowledgments", {
        "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp,
        "client_request_id": "ack-ok", "agent_label": "a", "feedback_revision": c1["revision"],
        "feedback_hash": c1["document_hash"], "message_ids": [c1["message_id"]],
    })
    assert st_ack == 200 and ack_ok["acknowledged"] is True, (st_ack, ack_ok)

    # Resolve/reopen: invalid/bool base_revision -> 400; valid resolve + reopen -> 200
    assert api("POST", "/api/feedback", {
        "action": "resolve", "thread_id": c1["thread_id"], "author_role": "human", "author_label": "h",
        "base_revision": "bad", "base_document_hash": ack_ok["document_hash"], "expected_context": exp, "client_request_id": "res-bad",
    })[0] == 400
    assert api("POST", "/api/feedback", {
        "action": "resolve", "thread_id": c1["thread_id"], "author_role": "human", "author_label": "h",
        "base_revision": True, "base_document_hash": ack_ok["document_hash"], "expected_context": exp, "client_request_id": "res-bool",
    })[0] == 400
    st_r, r_ok = api("POST", "/api/feedback", {
        "action": "resolve", "thread_id": c1["thread_id"], "author_role": "human", "author_label": "h",
        "base_revision": ack_ok["revision"], "base_document_hash": ack_ok["document_hash"], "expected_context": exp, "client_request_id": "res-ok",
    })
    assert st_r == 200 and r_ok["state"] == "resolved"
    st_ro, ro_ok = api("POST", "/api/feedback", {
        "action": "reopen", "thread_id": c1["thread_id"], "author_role": "human", "author_label": "h",
        "base_revision": r_ok["revision"], "base_document_hash": r_ok["document_hash"], "expected_context": exp, "client_request_id": "reopen-ok",
    })
    assert st_ro == 200 and ro_ok["state"] == "open"

    # Subscribe a local SSE client queue to verify feedback_updated broadcasts from _handle_completed_batch
    sse_q = std_queue.Queue(maxsize=50)
    with srv.sse_lock:
        srv.sse_clients.append(sse_q)

    # In-flight cancel returns cancelling without writing "cancelling"; terminal cancelled event ALSO suppresses GRAPH_JSON_BASE64!
    st_can, _ = api("POST", f"/api/feedback/{c1['message_id']}/cancel")
    assert st_can == 200
    _, fb_mid = api("GET", "/api/feedback")
    assert fb_mid["threads"][0]["messages"][0]["delivery_status"] == "queued", fb_mid
    suppressed_b64 = base64.b64encode(json.dumps({**small_graph, "title": "MUST NOT PUBLISH"}).encode()).decode()
    srv._handle_completed_batch({
        "batch_id": "b_can", "turn_id": "t_can", "status": "cancelled",
        "text": f"GRAPH_JSON_BASE64: {suppressed_b64}\n",
        "results": [{"message_id": c1["message_id"], "status": "cancelled"}],
    }, "codex")
    _, fb_can = api("GET", "/api/feedback")
    assert fb_can["threads"][0]["messages"][0]["delivery_status"] == "cancelled", fb_can
    assert store.read_graph("05b", "s1")["title"] == "Small", "cancelled turn must not publish checkpoint"
    assert b"event: feedback_updated" in sse_q.get(timeout=2.0)

    # Queued immediate cancel (status == "cancelled") DOES persist "cancelled" right away
    st, c1q = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_can["revision"], "base_document_hash": fb_can["document_hash"],
        "expected_context": exp, "client_request_id": "c1q", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "q1q", "observed_graph_revision": 1,
    })
    assert st == 201
    fake_owner_state["cancel_status"] = "cancelled"
    assert api("POST", f"/api/feedback/{c1q['message_id']}/cancel")[0] == 200
    fake_owner_state["cancel_status"] = "cancelling"
    _, fb_can = api("GET", "/api/feedback")
    m1q = [m for th in fb_can["threads"] for m in th["messages"] if m["id"] == c1q["message_id"]][0]
    assert m1q["delivery_status"] == "cancelled", m1q

    # Completed turn with answered reply + valid GRAPH_JSON_BASE64 publishes rev 2 AND records agent reply!
    st, c_ans = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_can["revision"], "base_document_hash": fb_can["document_hash"],
        "expected_context": exp, "client_request_id": "c_ans", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "answer me", "observed_graph_revision": 1,
    })
    assert st == 201
    updated_b64 = base64.b64encode(json.dumps({**small_graph, "title": "Checkpoint Rev 2"}).encode()).decode()
    srv._handle_completed_batch({
        "batch_id": "b_ans", "turn_id": "t_ans", "status": "completed",
        "text": f"ACK b_ans: {c_ans['message_id']}\nREPLY {c_ans['message_id']}: done\nGRAPH_JSON_BASE64: {updated_b64}\n",
        "results": [{"message_id": c_ans["message_id"], "status": "answered", "reply": "done"}],
    }, "codex")
    assert store.read_graph("05b", "s1")["title"] == "Checkpoint Rev 2"
    _, fb_ans = api("GET", "/api/feedback")
    th_ans = next(th for th in fb_ans["threads"] if th["id"] == c_ans["thread_id"])
    assert th_ans["state"] == "answered" and any(m["author_role"] == "agent" and m["body"] == "done" for m in th_ans["messages"]), th_ans

    # Interrupted turn persists "interrupted"; completed unacknowledged persists "unacknowledged"
    st, c2 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_ans["revision"], "base_document_hash": fb_ans["document_hash"],
        "expected_context": exp, "client_request_id": "c2", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "q2", "observed_graph_revision": 2,
    })
    assert st == 201
    srv._handle_completed_batch({
        "batch_id": "b_int", "turn_id": "t_int", "status": "interrupted", "text": "",
        "results": [{"message_id": c2["message_id"], "status": "interrupted"}],
    }, "codex")
    _, fb_int = api("GET", "/api/feedback")
    m2 = [m for th in fb_int["threads"] for m in th["messages"] if m["id"] == c2["message_id"]][0]
    assert m2["delivery_status"] == "interrupted", m2
    srv._handle_completed_batch({
        "batch_id": "b_unack", "turn_id": "t_unack", "status": "completed", "text": "no ack",
        "results": [{"message_id": c2["message_id"], "status": "unacknowledged"}],
    }, "codex")
    _, fb_int = api("GET", "/api/feedback")
    m2 = [m for th in fb_int["threads"] for m in th["messages"] if m["id"] == c2["message_id"]][0]
    assert m2["delivery_status"] == "unacknowledged", m2

    # Human follow-up on answered thread flips state back to "open"
    st, fu = api("POST", "/api/feedback", {
        "action": "comment", "thread_id": c_ans["thread_id"], "base_revision": fb_int["revision"],
        "base_document_hash": fb_int["document_hash"], "expected_context": exp, "client_request_id": "fu2",
        "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "follow up", "observed_graph_revision": 2,
    })
    assert st == 201 and fu["state"] == "open", (st, fu)

    # Reconciler: legacy answered thread with queued human message reconciles; resolved thread with queued message stays skipped!
    fb_path = repo / "docs/cascade/canvas/05b-s1/feedback.json"
    fb_raw = json.loads(fb_path.read_text(encoding="utf-8"))
    fb_raw["threads"].append({
        "id": "th_legacy_ans", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "orphaned": False, "state": "answered", "created_context": fb_raw["context"],
        "messages": [{"id": "m_legacy_q", "client_request_id": "cr_legacy_q", "author_role": "human",
                      "author_label": "h", "body": "legacy follow up", "created_at": "2026-01-01T00:00:00Z",
                      "observed_graph_revision": 2, "delivery_status": "queued"}],
    })
    fb_raw["threads"].append({
        "id": "th_legacy_res", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "orphaned": False, "state": "resolved", "created_context": fb_raw["context"],
        "messages": [{"id": "m_resolved_q", "client_request_id": "cr_resolved_q", "author_role": "human",
                      "author_label": "h", "body": "must stay skipped", "created_at": "2026-01-01T00:00:00Z",
                      "observed_graph_revision": 2, "delivery_status": "queued"}],
    })
    fb_path.write_text(json.dumps(fb_raw, indent=2) + "\n", encoding="utf-8")
    srv._reconcile_canonical_to_outbox()
    assert srv.queue.message("m_legacy_q") is not None, "legacy answered-thread queued human message was not reconciled"
    assert srv.queue.message("m_resolved_q") is None, "resolved-thread queued message must remain skipped"

    # Serialized 100-item capacity: fill to 99, fire 2 concurrent POSTs -> [201, 409] with exact 100 outstanding & 1 thread added;
    # then 101st returns 429 with zero feedback.json write; duplicate at 100 returns 200; simulated external QueueOverflowError -> 429!
    cur_out = srv.queue.outstanding_count("s1")
    for i in range(MAX_OUTSTANDING_PER_SLICE - 1 - cur_out):
        srv.queue.submit(slice_name="s1", thread_id="th_fill", anchor_id="n1", body=f"f{i}",
                         client_request_id=f"fill-{i}",
                         context={"repo_id": "r", "branch": "main", "hop": "EXECUTE", "stage": "05b", "slice": "s1"},
                         now=time.time())
    assert srv.queue.outstanding_count("s1") == MAX_OUTSTANDING_PER_SLICE - 1
    _, fb_pre = api("GET", "/api/feedback")
    n_threads_pre = len(fb_pre["threads"])
    def race_post(idx):
        return api("POST", "/api/feedback", {
            "action": "comment", "base_revision": fb_pre["revision"], "base_document_hash": fb_pre["document_hash"],
            "expected_context": exp, "client_request_id": f"cap-race-{idx}", "view": "after", "anchor_kind": "node",
            "anchor_id": "n1", "author_role": "human", "author_label": "h", "body": f"race-{idx}", "observed_graph_revision": 2,
        })
    with concurrent.futures.ThreadPoolExecutor(2) as ex:
        race_res = list(ex.map(race_post, (1, 2)))
    assert sorted(r[0] for r in race_res) == [201, 409], race_res
    win_idx, win_res = next((i + 1, r[1]) for i, r in enumerate(race_res) if r[0] == 201)
    assert srv.queue.outstanding_count("s1") == MAX_OUTSTANDING_PER_SLICE
    _, fb_100 = api("GET", "/api/feedback")
    assert len(fb_100["threads"]) == n_threads_pre + 1

    st101, _ = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": win_res["revision"], "base_document_hash": win_res["document_hash"],
        "expected_context": exp, "client_request_id": "cap-101", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "overflow", "observed_graph_revision": 2,
    })
    assert st101 == 429, st101
    _, fb_after_429 = api("GET", "/api/feedback")
    assert fb_after_429["revision"] == win_res["revision"], "429 overflow must not mutate feedback.json"

    st_dup, dup_res = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_pre["revision"], "base_document_hash": fb_pre["document_hash"],
        "expected_context": exp, "client_request_id": f"cap-race-{win_idx}", "view": "after", "anchor_kind": "node",
        "anchor_id": "n1", "author_role": "human", "author_label": "h", "body": f"race-{win_idx}", "observed_graph_revision": 2,
    })
    assert st_dup == 200 and dup_res.get("duplicate") is True, (st_dup, dup_res)

    # Simulate external CLI race raising QueueOverflowError during queue.submit() -> HTTP 429 (never 500)
    from canvas.queue import QueueOverflowError
    orig_out = srv.queue.outstanding_count
    orig_sub = srv.queue.submit
    srv.queue.outstanding_count = lambda _sl: 0
    def boom_overflow(**_kw):
        raise QueueOverflowError("external race overflow")
    srv.queue.submit = boom_overflow
    try:
        st_ov, _ = api("POST", "/api/feedback", {
            "action": "comment", "base_revision": win_res["revision"], "base_document_hash": win_res["document_hash"],
            "expected_context": exp, "client_request_id": "cap-ext-race", "view": "after", "anchor_kind": "node",
            "anchor_id": "n1", "author_role": "human", "author_label": "h", "body": "ext race", "observed_graph_revision": 2,
        })
        assert st_ov == 429, f"QueueOverflowError returned {st_ov}, expected 429"
    finally:
        srv.queue.outstanding_count = orig_out
        srv.queue.submit = orig_sub

    # Corrupt feedback.json on POST /api/feedback returns 409 (not 500)
    fb_path.write_bytes(b"{corrupt feedback!!!")
    st_corrupt, _ = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "corrupt-write", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "x", "observed_graph_revision": 2,
    })
    assert st_corrupt == 409, f"corrupt feedback write gave {st_corrupt}, expected 409"
finally:
    owner_mod.request = orig_req
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()
PY
t AC3 "$ok" "feedback concurrency+429+corrupt 409, answered follow-up+resolved skip, cancel/interrupted/answered/checkpoint handling, sensitive dir/symlink/missing refs, Host 403/JSON 400/8MiB store+publish/ack validation"

# ---------- AC4: CLI hygiene & orphan revision bump (R9) ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
python3 - "$R4" <<'PY' || ok=0
import json, os, signal, subprocess, sys
from pathlib import Path
from canvas.context import read_context
from canvas.store import CanvasStore

repo = Path(sys.argv[1])
store = CanvasStore(repo)
ctx = read_context(repo)
exp_s1 = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
exp_06_s2 = {**exp_s1, "stage": "06", "slice": "s2"}

# 1. Orphan sync increments feedback.json context.revision
g1 = {
    "schema_version": 1, "title": "G1", "spec_ref": "s", "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [
                  {"id": "keep", "title": "Keep", "kind": "service", "x": 1, "y": 1, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []},
                  {"id": "drop", "title": "Drop", "kind": "service", "x": 2, "y": 2, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []},
              ], "edges": []}},
}
r1 = store.write_graph("05b", "s1", g1, base_revision=0, base_document_hash="", expected_context=exp_s1, client_request_id="g1")
store.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="drop", author_role="human",
                  author_label="h", body="on drop", observed_graph_revision=1, base_revision=0,
                  base_document_hash="", expected_context=exp_s1, client_request_id="c1")
rev_before = store.read_feedback("05b", "s1")["revision"]
g2 = {**g1, "title": "G2", "views": {"before": {"nodes": [], "edges": []}, "after": {"nodes": [g1["views"]["after"]["nodes"][0]], "edges": []}}}
store.write_graph("05b", "s1", g2, base_revision=1, base_document_hash=r1["document_hash"], expected_context=exp_s1, client_request_id="g2")
fb_after = store.read_feedback("05b", "s1")
assert fb_after["threads"][0]["orphaned"] is True and fb_after["revision"] == rev_before + 1, (rev_before, fb_after)

# Seed a DIFFERENT stage AND slice (06-s2 != active 05b-s1) so both --stage and --slice forwarding are proven!
store.write_graph("06", "s2", g2, base_revision=0, base_document_hash="", expected_context=exp_06_s2, client_request_id="s2-g1")
store.add_comment("06", "s2", view="after", anchor_kind="node", anchor_id="keep", author_role="human",
                  author_label="h", body="stage 06 slice s2 unique comment", observed_graph_revision=1, base_revision=0,
                  base_document_hash="", expected_context=exp_06_s2, client_request_id="s2-c1")

# Prepare fixture files for ValueError (bad JSON), KeyError (missing context keys), and StoreError (stopped-server invalid schema)
bad_json = repo / ".cascade/bad.json"
bad_json.write_text("{not valid json", encoding="utf-8")
empty_obj = repo / ".cascade/empty.json"
empty_obj.write_text("{}\n", encoding="utf-8")
valid_ctx = repo / ".cascade/ctx.json"
valid_ctx.write_text(json.dumps(read_context(repo)), encoding="utf-8")
bad_graph = repo / ".cascade/bad_graph.json"
bad_graph.write_text(json.dumps({"schema_version": 99}), encoding="utf-8")

# Stopped-server StoreError -> single JSON error with status 400; valid stopped-server publish/acknowledge/reply also work!
r_store = subprocess.run(
    [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(bad_graph), "--context", str(valid_ctx)],
    capture_output=True, text=True, timeout=10,
)
assert r_store.returncode == 1 and "Traceback" not in r_store.stderr, (r_store.returncode, r_store.stdout, r_store.stderr)
p_store = json.loads(r_store.stdout)
assert "error" in p_store and p_store.get("status") == 400, p_store

good_g_path = repo / ".cascade/good_graph.json"
good_g_path.write_text(json.dumps({**g2, "title": "CLI Stopped Publish"}), encoding="utf-8")
r_pub_ok = subprocess.run(
    [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(good_g_path), "--context", str(valid_ctx)],
    capture_output=True, text=True, timeout=10,
)
assert r_pub_ok.returncode == 0 and json.loads(r_pub_ok.stdout)["revision"] == 3, (r_pub_ok.stdout, r_pub_ok.stderr)
valid_ctx.write_text(json.dumps(read_context(repo)), encoding="utf-8")
r_ack_ok = subprocess.run(
    [sys.executable, "-m", "canvas", "acknowledge", "--repo", str(repo), "--context", str(valid_ctx), "--agent", "codex"],
    capture_output=True, text=True, timeout=10,
)
assert r_ack_ok.returncode == 0 and json.loads(r_ack_ok.stdout)["acknowledged"] is True, (r_ack_ok.stdout, r_ack_ok.stderr)
valid_ctx.write_text(json.dumps(read_context(repo)), encoding="utf-8")
rep_txt = repo / ".cascade/reply.txt"
rep_txt.write_text("stopped cli reply", encoding="utf-8")
th0_id = store.read_feedback("05b", "s1")["threads"][0]["id"]
r_rep_ok = subprocess.run(
    [sys.executable, "-m", "canvas", "reply", "--repo", str(repo), "--thread", th0_id, "--file", str(rep_txt), "--context", str(valid_ctx), "--agent", "codex"],
    capture_output=True, text=True, timeout=10,
)
assert r_rep_ok.returncode == 0 and json.loads(r_rep_ok.stdout)["state"] == "answered", (r_rep_ok.stdout, r_rep_ok.stderr)

# 2. Start serve --foreground, test --stage/--slice forwarding, test OSError/ValueError/KeyError/RuntimeError CLI errors, then SIGTERM cleanup!
proc = subprocess.Popen(
    [sys.executable, "-m", "canvas", "serve", "--repo", str(repo), "--no-open", "--foreground"],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
try:
    ready_line = proc.stdout.readline()
    info = json.loads(ready_line)
    assert info.get("status") == "running", info

    # Running-server `canvas feedback --stage 06 --slice s2` must return 06-s2's comment, not 05b-s1's
    fb_s2_run = subprocess.run(
        [sys.executable, "-m", "canvas", "feedback", "--repo", str(repo), "--stage", "06", "--slice", "s2"],
        capture_output=True, text=True, timeout=10,
    )
    assert fb_s2_run.returncode == 0, fb_s2_run.stderr
    fb_s2 = json.loads(fb_s2_run.stdout)
    assert any(m["body"] == "stage 06 slice s2 unique comment" for th in fb_s2["threads"] for m in th["messages"]), fb_s2

    # Single-JSON errors across OSError, ValueError, KeyError, RuntimeError (zero tracebacks!)
    err_cmds = [
        ["publish", "--repo", str(repo), "--file", str(repo / "missing.json"), "--context", str(valid_ctx)],   # OSError
        ["publish", "--repo", str(repo), "--file", str(bad_json), "--context", str(valid_ctx)],                # ValueError
        ["publish", "--repo", str(repo), "--file", str(empty_obj), "--context", str(empty_obj)],               # KeyError
        ["serve", "--repo", str(repo), "--no-open", "--foreground"],                                           # RuntimeError (busy)
        ["acknowledge", "--repo", str(repo), "--context", str(bad_json)],                                      # ValueError
        ["reply", "--repo", str(repo), "--thread", "th1", "--file", str(repo / "missing.txt"), "--context", str(valid_ctx)],  # OSError
    ]
    for argv in err_cmds:
        r = subprocess.run([sys.executable, "-m", "canvas", *argv], capture_output=True, text=True, timeout=10)
        assert r.returncode == 1, (argv, r.returncode, r.stdout, r.stderr)
        assert "Traceback" not in r.stderr and "Traceback" not in r.stdout, (argv, r.stdout, r.stderr)
        parsed = json.loads(r.stdout)
        assert "error" in parsed and parsed["error"], (argv, parsed)

    # SIGTERM on serve --foreground cleanly removes server.json and server.pid
    proc.send_signal(signal.SIGTERM)
    proc.wait(timeout=10)
    assert not (repo / ".cascade/canvas/server.json").exists(), "server.json leaked after SIGTERM"
    assert not (repo / ".cascade/canvas/server.pid").exists(), "server.pid leaked after SIGTERM"
finally:
    if proc.poll() is None:
        proc.kill()
        proc.wait(timeout=5)
PY
t AC4 "$ok" "orphan revision bump, running-server canvas feedback --stage/--slice, single-JSON CLI errors (OSError/ValueError/KeyError/StoreError/RuntimeError), serve --foreground SIGTERM cleanup"

# ---------- AC5: Operator documentation & core isolation ----------
ok=1
python3 - "$ROOT" <<'PY' || ok=0
import sys
from pathlib import Path

root = Path(sys.argv[1])
usage = (root / "USAGE.md").read_text(encoding="utf-8")
readme = (root / "README.md").read_text(encoding="utf-8")
integ = (root / "INTEGRATION.md").read_text(encoding="utf-8")

assert "### B30." in usage and "bdd canvas" in usage and "serve-stop" in usage and "127.0.0.1" in usage, "USAGE.md missing §B30 canvas docs"
assert "b30-" in readme.lower() and "canvas" in readme.lower(), "README.md missing canvas feature-reference row"
assert "## Optional canvas bridge" in integ and "127.0.0.1" in integ and "I18" in integ, "INTEGRATION.md missing optional canvas section"
PY
t AC5 "$ok" "operator docs in USAGE.md §B30, README.md feature reference, and INTEGRATION.md optional canvas bridge"

if [[ "$fail" -eq 0 ]]; then
  echo "T113 AC all PASS"
  exit 0
fi
echo "T113 AC FAILED"
exit 1
