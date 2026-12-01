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
  git -C "$d" add docs/ src/app.py
  git -C "$d" commit -qm init
  REPOS+=("$d")
}

# ---------- AC1: Bridge & server resilience (R2 + R7) ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
python3 - "$R1" <<'PY' || ok=0
import sys, threading, time
from pathlib import Path
from canvas import owner as owner_mod
from canvas.bridge import SessionBridge
from canvas.context import read_context
from canvas.queue import FeedbackQueue
from canvas.server import CanvasServer
from canvas.store import StoreError

repo = Path(sys.argv[1])

# 1. SessionBridge.events() returns epoch
class DummyAdapter:
    host = "codex"
    session_id = "s_dummy"
    pid = 1234
    on_event = None
    def alive(self): return True
    def foreign_records(self): return []
    def account_ok(self): return True
    def thread_busy(self): return False

q = FeedbackQueue(repo / ".cascade/canvas/bridge.db")
br = SessionBridge(repo, DummyAdapter(), q, "epoch-alpha")
ev0 = br.events(0)
assert ev0.get("epoch") == "epoch-alpha", ev0

# 2. Owner restart resets _last_seq on BOTH seq drop AND same-seq epoch change without losing events
srv = CanvasServer(repo, port=0, auto_dispatch=True)
srv._last_seq = 5
srv._owner_epoch = "epoch-old"
calls = []
def fake_req_seq_drop(_repo, payload, timeout=3.0):
    calls.append(payload)
    since = payload.get("since_seq", 0)
    if since >= 5:
        return {"seq": 1, "epoch": "epoch-new-1", "host": "codex", "active_batch_id": None, "events": []}
    return {
        "seq": 1, "epoch": "epoch-new-1", "host": "codex", "active_batch_id": None,
        "events": [{"seq": 1, "kind": "text_delta", "batch_id": "b1", "turn_id": "t1", "message_ids": ["m1"], "delta": "after-restart-1"}],
    }

orig_req = owner_mod.request
owner_mod.request = fake_req_seq_drop
try:
    srv._poll_events_once()
    assert srv._last_seq == 1 and srv._owner_epoch == "epoch-new-1", (srv._last_seq, srv._owner_epoch)
    assert any(d["delta"] == "after-restart-1" for d in srv.recent_deltas), list(srv.recent_deltas)

    # Same seq (1 == 1) but NEW epoch (epoch-new-2) must STILL reset _last_seq and deliver event seq=1!
    def fake_req_same_seq(_repo, payload, timeout=3.0):
        since = payload.get("since_seq", 0)
        if since >= 1:
            return {"seq": 1, "epoch": "epoch-new-2", "host": "codex", "active_batch_id": None, "events": []}
        return {
            "seq": 1, "epoch": "epoch-new-2", "host": "codex", "active_batch_id": None,
            "events": [{"seq": 1, "kind": "text_delta", "batch_id": "b2", "turn_id": "t2", "message_ids": ["m2"], "delta": "same-seq-epoch-change"}],
        }
    owner_mod.request = fake_req_same_seq
    srv._poll_events_once()
    assert srv._owner_epoch == "epoch-new-2"
    assert any(d["delta"] == "same-seq-epoch-change" for d in srv.recent_deltas), list(srv.recent_deltas)

    # 3. _dispatch_loop and _event_pump_loop survive transient StoreError/OSError without dying
    poll_hits = {"n": 0}
    def flaky_poll():
        poll_hits["n"] += 1
        if poll_hits["n"] == 1:
            raise StoreError("transient store error")
        if poll_hits["n"] == 2:
            raise OSError("transient os error")
        srv.stopping.set()
    disp_hits = {"n": 0}
    def flaky_disp():
        disp_hits["n"] += 1
        if disp_hits["n"] == 1:
            raise StoreError("transient store error")
        if disp_hits["n"] == 2:
            raise OSError("transient os error")

    orig_poll, orig_disp = srv._poll_events_once, srv._dispatch_once
    srv._poll_events_once = flaky_poll
    srv._dispatch_once = flaky_disp
    t_pump = threading.Thread(target=srv._event_pump_loop, daemon=True)
    t_disp = threading.Thread(target=srv._dispatch_loop, daemon=True)
    t_pump.start(); t_disp.start()
    t_pump.join(timeout=3.0)
    t_disp.join(timeout=3.0)
    assert poll_hits["n"] >= 3, f"_event_pump_loop died early: {poll_hits}"
    assert disp_hits["n"] >= 2, f"_dispatch_loop died early: {disp_hits}"
    srv._poll_events_once, srv._dispatch_once = orig_poll, orig_disp
    srv.stopping.clear()

    # 4. _current_blocker() detects open batch as reconcile_needed; skips active_batch_id
    ctx = read_context(repo)
    sub = srv.queue.submit(slice_name="s1", thread_id="th1", anchor_id="n1", body="q", client_request_id="cr1",
                           context={"repo_id": "r", "branch": "main", "hop": "EXECUTE", "stage": "05b", "slice": "s1"},
                           now=time.time())
    bid = srv.queue.new_batch([sub["message_id"]], "codex", 9999, "ep1")
    assert srv._current_blocker() == "reconcile_needed", srv._current_blocker()
    srv.active_batch_id = bid
    assert srv._current_blocker() is None, srv._current_blocker()
    srv.active_batch_id = None
    srv.queue.update_batch(bid, state="done")
    assert srv._current_blocker() is None, srv._current_blocker()

    # 5. _dispatch_once records dispatched_at ONLY when tick returns dispatched=True (not batch_wait)
    srv.latencies[sub["message_id"]] = {"message_id": sub["message_id"], "submitted_at": time.time() - 0.1, "receipt_ms": 1.0}
    tick_replies = iter([
        {"dispatched": False, "reason": "batch_wait"},
        {"dispatched": True, "batch_id": "b_ok", "state": "completed"},
    ])
    def fake_dispatch_req(_repo, payload, timeout=None):
        if payload.get("op") == "hello":
            return {"owner_pid": 1, "session_id": "s1", "host": "codex"}
        if payload.get("op") == "tick":
            return next(tick_replies)
        return {}
    owner_mod.request = fake_dispatch_req
    srv._dispatch_once()
    assert "dispatched_at" not in srv.latencies[sub["message_id"]], srv.latencies[sub["message_id"]]
    srv._dispatch_once()
    assert "dispatched_at" in srv.latencies[sub["message_id"]] and "dispatch_ms" in srv.latencies[sub["message_id"]], srv.latencies[sub["message_id"]]
finally:
    owner_mod.request = orig_req
PY
t AC1 "$ok" "owner restart epoch/seq reset, background loop fault isolation, reconcile_needed blocker, accurate dispatched_at"

# ---------- AC2: Browser UI hardening + t112 UI regression ----------
ok=1
ui_h="$(node "$ROOT/tests/fixtures/t113/check_ui_hardening.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  check_ui_hardening.mjs failed: $ui_h"; }
ui_112="$(node "$ROOT/tests/fixtures/t112/check_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t112 check_ui.mjs failed: $ui_112"; }
t AC2 "$ok" "browser 404/500 SSE bootstrap, reconnect catch+banner clear, #context-meta, tab aria/active, checkpoint_error, stream clear, truncated/missing source matching"

# ---------- AC3: Feedback, source & HTTP/store validation (R4, R5, R6) ----------
ok=1
R3="$TMP/r3"; mkrepo "$R3"
python3 - "$R3" <<'PY' || ok=0
import base64, concurrent.futures, http.client, json, os, socket, sys, threading, time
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

# 1. Source refs: sensitive directory segments blocked, absent file -> freshness: "missing", invalid bounds -> SourceRefError
for bad in ("secrets/api.txt", "credentials/prod.json", "secrets/does_not_exist.txt", "src"):
    try:
        read_source_ref(repo, {"path": bad})
        raise AssertionError(f"sensitive or directory path allowed: {bad}")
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

# 2. parse_strict_json requires JSON object; MAX_GRAPH_BYTES enforced directly in store & publish
for bad_json in (b"[1,2,3]", b'"str"', b"42", b"true"):
    try:
        parse_strict_json(bad_json)
        raise AssertionError(f"non-object JSON allowed: {bad_json}")
    except ValidationError:
        pass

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
try:
    extract_graph_payload(f"GRAPH_JSON_BASE64: {big_b64}\n")
    raise AssertionError("oversize GRAPH_JSON_BASE64 allowed in extract_graph_payload()")
except CheckpointError:
    pass

# Publish a small valid graph for feedback/HTTP tests
small_graph = {
    "schema_version": 1, "title": "Small", "spec_ref": "s", "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "N1", "kind": "service", "x": 1, "y": 1,
                                   "description": "ok", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
}
g_res = store.write_graph("05b", "s1", small_graph, base_revision=0, base_document_hash="", expected_context=exp, client_request_id="g1")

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

    # Missing Host header -> 403 (raw socket HTTP/1.0 with no Host header)
    with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
        s.sendall(f"GET /api/context HTTP/1.0\r\nAuthorization: Bearer {token}\r\n\r\n".encode())
        resp_raw = s.recv(4096).decode("utf-8", errors="replace")
    assert "403" in resp_raw.splitlines()[0], f"missing Host did not return 403: {resp_raw!r}"

    # Non-object JSON body, non-int base_revision, invalid Content-Length -> 400
    assert api("POST", "/api/feedback", raw_body=b"[1,2]")[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": "bad", "base_document_hash": "", "expected_context": exp, "client_request_id": "x", "graph": small_graph})[0] == 400
    assert api("POST", "/api/feedback", {"action": "comment", "base_revision": "nope", "base_document_hash": "", "expected_context": exp, "client_request_id": "x", "view": "after", "anchor_kind": "node", "anchor_id": "n1", "body": "hi"})[0] == 400
    for bad_len in ("nope", "-5"):
        with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
            s.sendall(f"POST /api/feedback HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nAuthorization: Bearer {token}\r\nContent-Length: {bad_len}\r\n\r\n".encode())
            bad_cl = s.recv(4096).decode("utf-8", errors="replace")
        assert "400" in bad_cl.splitlines()[0], f"bad Content-Length {bad_len} did not return 400: {bad_cl!r}"

    # Create a comment, verify negative & omitted feedback_revision on /api/feedback/acknowledgments -> 400
    st, c1 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "c1", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "q1", "observed_graph_revision": 1,
    })
    assert st == 201 and c1["delivery_status"] == "queued", (st, c1)
    assert api("POST", "/api/feedback/acknowledgments", {
        "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp,
        "client_request_id": "ack-neg", "agent_label": "a", "feedback_revision": -1,
        "feedback_hash": c1["document_hash"], "message_ids": [c1["message_id"]],
    })[0] == 400
    assert api("POST", "/api/feedback/acknowledgments", {
        "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp,
        "client_request_id": "ack-omit", "agent_label": "a",
        "feedback_hash": c1["document_hash"], "message_ids": [c1["message_id"]],
    })[0] == 400

    # In-flight cancel returns cancelling but must NOT write "cancelling" into feedback.json; terminal event persists "cancelled"
    st_can, _ = api("POST", f"/api/feedback/{c1['message_id']}/cancel")
    assert st_can == 200
    _, fb_mid = api("GET", "/api/feedback")
    assert fb_mid["threads"][0]["messages"][0]["delivery_status"] == "queued", fb_mid
    srv._handle_completed_batch({
        "batch_id": "b_can", "turn_id": "t_can", "status": "cancelled", "text": "",
        "results": [{"message_id": c1["message_id"], "status": "cancelled"}],
    }, "codex")
    _, fb_can = api("GET", "/api/feedback")
    assert fb_can["threads"][0]["messages"][0]["delivery_status"] == "cancelled", fb_can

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

    # Interrupted turn also persists terminal "interrupted" status; completed unacknowledged persists "unacknowledged"
    st, c2 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_can["revision"], "base_document_hash": fb_can["document_hash"],
        "expected_context": exp, "client_request_id": "c2", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "q2", "observed_graph_revision": 1,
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

    # Human follow-up on an answered thread flips state back to "open"
    st, rep = api("POST", "/api/feedback", {
        "action": "comment", "thread_id": c2["thread_id"], "base_revision": fb_int["revision"],
        "base_document_hash": fb_int["document_hash"], "expected_context": exp, "client_request_id": "r2",
        "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "agent", "author_label": "codex", "body": "answer", "observed_graph_revision": 1,
    })
    assert st == 201 and rep["state"] == "answered", (st, rep)
    st, fu = api("POST", "/api/feedback", {
        "action": "comment", "thread_id": c2["thread_id"], "base_revision": rep["revision"],
        "base_document_hash": rep["document_hash"], "expected_context": exp, "client_request_id": "fu2",
        "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "follow up", "observed_graph_revision": 1,
    })
    assert st == 201 and fu["state"] == "open", (st, fu)

    # Legacy answered thread with queued human message also reconciles into bridge.db
    fb_path = repo / "docs/cascade/canvas/05b-s1/feedback.json"
    fb_raw = json.loads(fb_path.read_text(encoding="utf-8"))
    fb_raw["threads"].append({
        "id": "th_legacy", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "orphaned": False, "state": "answered", "created_context": fb_raw["context"],
        "messages": [{"id": "m_legacy_q", "client_request_id": "cr_legacy_q", "author_role": "human",
                      "author_label": "h", "body": "legacy follow up", "created_at": "2026-01-01T00:00:00Z",
                      "observed_graph_revision": 1, "delivery_status": "queued"}],
    })
    fb_path.write_text(json.dumps(fb_raw, indent=2) + "\n", encoding="utf-8")
    srv._reconcile_canonical_to_outbox()
    assert srv.queue.message("m_legacy_q") is not None, "legacy answered-thread queued human message was not reconciled"

    # Serialized 100-item capacity check: fill to 99, race two requests -> one 201 and one 429, no orphan write!
    cur_out = srv.queue.outstanding_count("s1")
    for i in range(MAX_OUTSTANDING_PER_SLICE - 1 - cur_out):
        srv.queue.submit(slice_name="s1", thread_id="th_fill", anchor_id="n1", body=f"f{i}",
                         client_request_id=f"fill-{i}",
                         context={"repo_id": "r", "branch": "main", "hop": "EXECUTE", "stage": "05b", "slice": "s1"},
                         now=time.time())
    assert srv.queue.outstanding_count("s1") == MAX_OUTSTANDING_PER_SLICE - 1
    _, fb_pre = api("GET", "/api/feedback")
    # Submit 100th -> 201; submit 101st -> 429; replay existing id at 100 -> 200 duplicate
    st100, c100 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_pre["revision"], "base_document_hash": fb_pre["document_hash"],
        "expected_context": exp, "client_request_id": "cap-100", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "hundredth", "observed_graph_revision": 1,
    })
    assert st100 == 201, (st100, c100)
    st101, _ = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": c100["revision"], "base_document_hash": c100["document_hash"],
        "expected_context": exp, "client_request_id": "cap-101", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "overflow", "observed_graph_revision": 1,
    })
    assert st101 == 429, st101
    _, fb_after_429 = api("GET", "/api/feedback")
    assert fb_after_429["revision"] == c100["revision"], "429 overflow must not mutate feedback.json"
    st_dup, dup_res = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": fb_pre["revision"], "base_document_hash": fb_pre["document_hash"],
        "expected_context": exp, "client_request_id": "cap-100", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "hundredth", "observed_graph_revision": 1,
    })
    assert st_dup == 200 and dup_res.get("duplicate") is True, (st_dup, dup_res)

    # Corrupt feedback.json on POST /api/feedback returns 409 (not 500)
    fb_path.write_bytes(b"{corrupt feedback!!!")
    st_corrupt, _ = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "corrupt-write", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "x", "observed_graph_revision": 1,
    })
    assert st_corrupt == 409, f"corrupt feedback write gave {st_corrupt}, expected 409"
finally:
    owner_mod.request = orig_req
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()
PY
t AC3 "$ok" "feedback 100-cap lock + corrupt 409 + answered follow-up + cancel/interrupted persistence + sensitive dir/missing refs + Host 403/JSON 400/8MiB store+publish/neg ack 400"

# ---------- AC4: CLI hygiene & orphan revision bump (R9) ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
python3 - "$R4" <<'PY' || ok=0
import json, os, signal, subprocess, sys, time
from pathlib import Path
from canvas.context import read_context
from canvas.store import CanvasStore

repo = Path(sys.argv[1])
store = CanvasStore(repo)
ctx = read_context(repo)
exp_s1 = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
exp_s2 = {**exp_s1, "slice": "s2"}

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
c1 = store.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="drop", author_role="human",
                       author_label="h", body="on drop", observed_graph_revision=1, base_revision=0,
                       base_document_hash="", expected_context=exp_s1, client_request_id="c1")
rev_before = store.read_feedback("05b", "s1")["revision"]
g2 = {**g1, "title": "G2", "views": {"before": {"nodes": [], "edges": []}, "after": {"nodes": [g1["views"]["after"]["nodes"][0]], "edges": []}}}
store.write_graph("05b", "s1", g2, base_revision=1, base_document_hash=r1["document_hash"], expected_context=exp_s1, client_request_id="g2")
fb_after = store.read_feedback("05b", "s1")
assert fb_after["threads"][0]["orphaned"] is True and fb_after["revision"] == rev_before + 1, (rev_before, fb_after)

# Seed slice s2 feedback directly on disk so we test --stage/--slice on running server
store.write_graph("05b", "s2", g2, base_revision=0, base_document_hash="", expected_context=exp_s2, client_request_id="s2-g1")
store.add_comment("05b", "s2", view="after", anchor_kind="node", anchor_id="keep", author_role="human",
                  author_label="h", body="slice s2 unique comment", observed_graph_revision=1, base_revision=0,
                  base_document_hash="", expected_context=exp_s2, client_request_id="s2-c1")

# 2. Start serve --foreground, test --stage/--slice forwarding, test single-JSON CLI errors, then SIGTERM cleanup!
proc = subprocess.Popen(
    [sys.executable, "-m", "canvas", "serve", "--repo", str(repo), "--no-open", "--foreground"],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
try:
    ready_line = proc.stdout.readline()
    info = json.loads(ready_line)
    assert info.get("status") == "running", info

    # Running-server `canvas feedback --stage 05b --slice s2` must return s2's comment, not s1's
    fb_s2_run = subprocess.run(
        [sys.executable, "-m", "canvas", "feedback", "--repo", str(repo), "--stage", "05b", "--slice", "s2"],
        capture_output=True, text=True, timeout=10,
    )
    assert fb_s2_run.returncode == 0, fb_s2_run.stderr
    fb_s2 = json.loads(fb_s2_run.stdout)
    assert any(m["body"] == "slice s2 unique comment" for th in fb_s2["threads"] for m in th["messages"]), fb_s2

    # Single-JSON errors across CLI subcommands (zero tracebacks on stderr!)
    err_cmds = [
        ["publish", "--repo", str(repo), "--file", str(repo / "missing.json"), "--context", str(repo / "missing.json")],
        ["serve", "--repo", str(repo), "--no-open", "--foreground"],  # busy lock RuntimeError
        ["acknowledge", "--repo", str(repo), "--context", str(repo / "missing.json")],
        ["reply", "--repo", str(repo), "--thread", "th1", "--file", str(repo / "missing.txt"), "--context", str(repo / "missing.json")],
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
t AC4 "$ok" "orphan revision bump, running-server canvas feedback --stage/--slice, single-JSON CLI errors, serve --foreground SIGTERM cleanup"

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
