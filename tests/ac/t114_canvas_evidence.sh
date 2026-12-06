#!/usr/bin/env bash
# Acceptance tests for 05b slice t114-canvas-evidence (C2 — BDD evidence collection & freshness inspection).
# Frozen oracle written at GENERATE; EXECUTE builds against it and does not edit it.
# Covers AC-07, AC-08, C2 portion of AC-17, and t113 switch-review carryovers R1/R3.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}"

TMP="$(mktemp -d)"
REPOS=()
cleanup() {
  for r in "${REPOS[@]:-}"; do
    python3 -m canvas serve-stop --repo "$r" >/dev/null 2>&1 || true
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
  mkdir -p "$d/docs/cascade/laws" "$d/.cascade" "$d/src" "$d/tests/lib"
  cp -R "$ROOT/tests/lib/." "$d/tests/lib/"
  git -C "$d" init -q -b main
  git -C "$d" config user.email "test@example.com"
  git -C "$d" config user.name "test"
  printf '.cascade/\n' > "$d/.gitignore"
  printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$d/docs/cascade/hop-state.md"
  printf '# Envelope\n<EDIT>\n### D1 — sample law\ncheck:  true\nbreak:  false\n</EDIT>\n' > "$d/docs/cascade/envelope.md"
  printf 'def app():\n    return 1\n' > "$d/src/app.py"
  cat > "$d/tests/scorecard.sh" <<'SH'
#!/usr/bin/env bash
set -uo pipefail
COUNT_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.cascade/scorecard_runs"
n=0; [[ -f "$COUNT_FILE" ]] && n="$(cat "$COUNT_FILE")"
echo $((n + 1)) > "$COUNT_FILE"
MODE="${FAKE_SCORECARD_MODE:-pass}"
case "$MODE" in
  pass)
    echo "oracle      pass"
    echo "loop        pass (LOOP 6/6)"
    echo "SCORECARD pass"
    exit 0 ;;
  fail)
    echo "oracle      fail missing"
    echo "SCORECARD fail"
    echo "stderr detail" >&2
    exit 1 ;;
  incomplete)
    echo "loop        unknown (no pass recorded)"
    echo "SCORECARD incomplete"
    exit 2 ;;
  weird)
    echo "unexpected output"
    exit 7 ;;
  mutate)
    REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    echo "# edited mid-run" >> "$REPO_DIR/src/app.py"
    echo "SCORECARD pass"
    exit 0 ;;
  slow)
    echo "partial before timeout"
    sleep 5
    echo "SCORECARD pass"
    exit 0 ;;
  huge)
    python3 -c 'print("A" * 150000); print("SCORECARD pass")'
    exit 0 ;;
esac
SH
  chmod +x "$d/tests/scorecard.sh"
  git -C "$d" add .gitignore docs/ src/app.py tests/scorecard.sh tests/lib/
  git -C "$d" commit -qm init
  REPOS+=("$d")
}

# ---------- AC1: Allowlisted CLI collector verdicts, timeout, mid-collection edit, output cap, refusal ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
python3 - "$R1" <<'PY' || ok=0
import json, os, subprocess, sys
from pathlib import Path
from canvas.context import worktree_fingerprint
from canvas.evidence import ALLOWED_COLLECTORS, COLLECTOR_VERSION, MAX_OUTPUT_BYTES, EvidenceError, collect_evidence, evaluate_receipt_freshness

repo = Path(sys.argv[1])
fp0 = worktree_fingerprint(repo)

def run_cli(*args, mode="pass"):
    env = {**os.environ, "FAKE_SCORECARD_MODE": mode}
    return subprocess.run([sys.executable, "-m", "canvas", *args], capture_output=True, text=True, env=env, timeout=20)

# 1. pass -> exit 0, status="pass", freshness="current", no "verified" key, warning present, tree fingerprint unchanged!
r_pass = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", "--slice", "s1", mode="pass")
assert r_pass.returncode == 0, (r_pass.returncode, r_pass.stdout, r_pass.stderr)
j_pass = json.loads(r_pass.stdout)
assert j_pass["status"] == "pass" and j_pass["exit_code"] == 0 and j_pass["freshness"] == "current", j_pass
assert j_pass["collector_version"] == COLLECTOR_VERSION and j_pass["executed"] is True and j_pass.get("warning"), j_pass
assert "verified" not in j_pass and j_pass["changed_during_collection"] is False, j_pass
assert j_pass["worktree_before"] == fp0 and j_pass["worktree_after"] == fp0, j_pass
assert worktree_fingerprint(repo) == fp0, "collecting evidence into .cascade/canvas/evidence must not alter cascade_worktree_sha"
assert (repo / ".cascade/canvas/evidence" / f"{j_pass['id']}.json").is_file()

# 2. fail -> exit 1, status="fail" (never converted to pass!), stderr preserved
r_fail = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", mode="fail")
assert r_fail.returncode == 1, (r_fail.returncode, r_fail.stdout)
j_fail = json.loads(r_fail.stdout)
assert j_fail["status"] == "fail" and j_fail["exit_code"] == 1 and "stderr detail" in j_fail["stderr"] and j_fail["freshness"] == "current", j_fail

# 3. incomplete -> exit 2, status="incomplete"
r_inc = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", mode="incomplete")
assert r_inc.returncode == 2, (r_inc.returncode, r_inc.stdout)
j_inc = json.loads(r_inc.stdout)
assert j_inc["status"] == "incomplete" and j_inc["exit_code"] == 2 and j_inc["freshness"] == "current", j_inc

# 4. unrecognized exit/output -> status="error", exit 1, freshness="unknown"
r_weird = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", mode="weird")
assert r_weird.returncode == 1, (r_weird.returncode, r_weird.stdout)
j_weird = json.loads(r_weird.stdout)
assert j_weird["status"] == "error" and j_weird["exit_code"] == 7 and j_weird["freshness"] == "unknown", j_weird

# 5. timeout -> status="timeout", exit_code=None, CLI exit 1, freshness="unknown"
r_to = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", "--timeout", "0.3", mode="slow")
assert r_to.returncode == 1, (r_to.returncode, r_to.stdout)
j_to = json.loads(r_to.stdout)
assert j_to["status"] == "timeout" and j_to["exit_code"] is None and j_to["freshness"] == "unknown", j_to

# 6. output cap (>128 KiB) -> truncated=True and bounded <= MAX_OUTPUT_BYTES
r_huge = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", mode="huge")
j_huge = json.loads(r_huge.stdout)
assert j_huge["truncated"] is True and len(j_huge["stdout"].encode("utf-8")) <= MAX_OUTPUT_BYTES, (j_huge["truncated"], len(j_huge["stdout"].encode("utf-8")))

# 7. unsupported collector / shell injection / invalid slice -> refused with JSON error & exit 1, ZERO extra runs!
runs_before = int((repo / ".cascade/scorecard_runs").read_text().strip())
for bad_args in (
    ["evidence", "--repo", str(repo), "--collect", "shell"],
    ["evidence", "--repo", str(repo), "--collect", "scorecard; echo pwned"],
    ["evidence", "--repo", str(repo), "--collect", "scorecard", "--slice", "../escape"],
):
    rb = run_cli(*bad_args)
    assert rb.returncode == 1 and "error" in json.loads(rb.stdout), (bad_args, rb.returncode, rb.stdout)
assert int((repo / ".cascade/scorecard_runs").read_text().strip()) == runs_before

# 8. worktree edited DURING collection -> changed_during_collection=True and immediate freshness="stale"
r_mut = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard", mode="mutate")
j_mut = json.loads(r_mut.stdout)
assert j_mut["changed_during_collection"] is True and j_mut["worktree_before"] != j_mut["worktree_after"] and j_mut["freshness"] == "stale", j_mut

# 9. missing tests/scorecard.sh -> status="error", freshness="unknown", CLI exit 1 (never green!)
(repo / "tests/scorecard.sh").unlink()
r_miss = run_cli("evidence", "--repo", str(repo), "--collect", "scorecard")
assert r_miss.returncode == 1
j_miss = json.loads(r_miss.stdout)
assert j_miss["status"] == "error" and j_miss["exit_code"] is None and j_miss["freshness"] == "unknown", j_miss

# 10. schema/collector version mismatch -> evaluate_receipt_freshness returns "unknown"
live_dummy = {"repo_id": j_pass["repo_id"], "branch": "main", "hop": "EXECUTE", "stage": "05b", "slice": "s1",
              "head_sha": j_pass["head_sha"], "source_tree_fingerprint": fp0}
assert evaluate_receipt_freshness({**j_pass, "schema_version": 99}, live_dummy) == "unknown"
assert evaluate_receipt_freshness({**j_pass, "collector_version": "999"}, live_dummy) == "unknown"
assert evaluate_receipt_freshness(j_pass, {**live_dummy, "source_tree_fingerprint": "unknown"}) == "unknown"
PY
t AC1 "$ok" "allowlisted CLI collector pass/fail/incomplete/error/timeout/cap/mid-run-stale/missing-script/refusal"

# ---------- AC2: Freshness invalidation (source edit, branch, hop/slice, corrupt receipt, canonical canvas write) ----------
ok=1
R2="$TMP/r2"; mkrepo "$R2"
python3 - "$R2" <<'PY' || ok=0
import hashlib, json, os, subprocess, sys
from pathlib import Path
from canvas.context import read_context, worktree_fingerprint
from canvas.evidence import collect_evidence, read_evidence_bundle
from canvas.store import CanvasStore

repo = Path(sys.argv[1])
os.environ["FAKE_SCORECARD_MODE"] = "pass"

# Seed a matching loop-receipt + graph with captured source_ref sha256
fp_clean = worktree_fingerprint(repo)
app_sha = hashlib.sha256((repo / "src/app.py").read_bytes()).hexdigest()
store = CanvasStore(repo)
ctx0 = read_context(repo)
exp0 = {k: ctx0[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
g1 = {
    "schema_version": 1, "title": "G1", "spec_ref": "docs/cascade/05b-s1.md", "source_tree_fingerprint": fp_clean,
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "App", "kind": "service", "x": 10, "y": 10,
                                   "description": "d", "source_refs": [{"path": "src/app.py", "start_line": 1, "end_line": 2, "sha256": app_sha}],
                                   "law_ids": ["D1"], "ac_ids": ["AC-08"]}], "edges": []}},
}
store.write_graph("05b", "s1", g1, base_revision=0, base_document_hash="", expected_context=exp0, client_request_id="g1")
subprocess.run(["git", "-C", str(repo), "add", "docs/cascade/canvas"], check=True)
subprocess.run(["git", "-C", str(repo), "commit", "-qm", "add canvas graph"], check=True)

fp1 = worktree_fingerprint(repo)
(repo / ".cascade/loop-receipt").write_text(f"EXECUTE 05b {fp1}\n", encoding="utf-8")
rec = collect_evidence(repo, "scorecard", slice_name="s1")
assert rec["freshness"] == "current", rec
b_clean = read_evidence_bundle(repo)
assert b_clean["freshness"] == "current" and b_clean["gate_evidence"]["freshness"] == "current", b_clean
assert b_clean["collections"][0]["freshness"] == "current"
# Source snapshot matches src/app.py hash (current) even though graph.source_tree_fingerprint was fp_clean != fp1!
assert b_clean["source_snapshot"]["matches_current_tree"] is False and b_clean["source_snapshot"]["refs"][0]["freshness"] == "current", b_clean["source_snapshot"]

# (a) Canonical canvas write (graph rev 2) changes cascade_worktree_sha and invalidates BOTH loop-receipt and collected scorecard!
g_cur = store.read_graph("05b", "s1")
ctx1 = read_context(repo)
exp1 = {k: ctx1[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
store.write_graph("05b", "s1", {**g1, "title": "G2", "source_tree_fingerprint": fp1},
                  base_revision=g_cur["context"]["revision"], base_document_hash=g_cur["document_hash"],
                  expected_context=exp1, client_request_id="g2")
b_canvas_edit = read_evidence_bundle(repo)
assert b_canvas_edit["gate_evidence"]["freshness"] == "stale", b_canvas_edit
assert b_canvas_edit["collections"][0]["freshness"] == "stale", b_canvas_edit
assert b_canvas_edit["source_snapshot"]["refs"][0]["freshness"] == "current", "source ref stays current separately from gate freshness"

# Commit & refresh to current again
subprocess.run(["git", "-C", str(repo), "add", "docs/cascade/canvas"], check=True)
subprocess.run(["git", "-C", str(repo), "commit", "-qm", "g2"], check=True)
fp2 = worktree_fingerprint(repo)
(repo / ".cascade/loop-receipt").write_text(f"EXECUTE 05b {fp2}\n", encoding="utf-8")
rec2 = collect_evidence(repo, "scorecard", slice_name="s1")
assert rec2["freshness"] == "current"

# (b) Source file edit invalidates collected scorecard AND source_snapshot ref -> stale
(repo / "src/app.py").write_text("def app():\n    return 2\n", encoding="utf-8")
b_src = read_evidence_bundle(repo)
assert b_src["collections"][0]["freshness"] == "stale"
assert b_src["source_snapshot"]["refs"][0]["freshness"] == "stale"
(repo / "src/app.py").write_text("def app():\n    return 1\n", encoding="utf-8")
assert read_evidence_bundle(repo)["collections"][0]["freshness"] == "current"

# (c) Hop/slice change invalidates -> stale
hs_path = repo / "docs/cascade/hop-state.md"
orig_hs = hs_path.read_text(encoding="utf-8")
hs_path.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n", encoding="utf-8")
assert read_evidence_bundle(repo)["collections"][0]["freshness"] == "stale"
hs_path.write_text(orig_hs, encoding="utf-8")
assert read_evidence_bundle(repo)["collections"][0]["freshness"] == "current"

# (d) Branch change invalidates -> stale
subprocess.run(["git", "-C", str(repo), "checkout", "-q", "-b", "other-branch"], check=True)
assert read_evidence_bundle(repo)["collections"][0]["freshness"] == "stale"
subprocess.run(["git", "-C", str(repo), "checkout", "-q", "main"], check=True)
assert read_evidence_bundle(repo)["collections"][0]["freshness"] == "current"

# (e) Missing loop-receipt -> unknown; corrupt receipt JSON -> surfaced safely as status="error", freshness="unknown"
(repo / ".cascade/loop-receipt").unlink()
(repo / ".cascade/canvas/evidence/ev_corrupt.json").write_bytes(b"{bad json!!!")
b_bad = read_evidence_bundle(repo)
assert b_bad["gate_evidence"]["freshness"] == "unknown"
corrupt_rows = [c for c in b_bad["collections"] if c["id"] == "ev_corrupt"]
assert len(corrupt_rows) == 1 and corrupt_rows[0]["status"] == "error" and corrupt_rows[0]["freshness"] == "unknown", corrupt_rows
PY
t AC2 "$ok" "invalidation on canonical canvas write, source edit, hop/slice change, branch switch, missing/corrupt receipts, distinct source vs gate freshness"

# ---------- AC3: Read-only HTTP /api/evidence (zero runs), SSE check mirroring, and R1/R3 server hygiene ----------
ok=1
R3="$TMP/r3"; mkrepo "$R3"
python3 - "$R3" <<'PY' || ok=0
import http.client, json, queue as std_queue, sys, threading
from pathlib import Path
from canvas import owner as owner_mod
from canvas.context import read_context
from canvas.evidence import extract_check_events
from canvas.server import CanvasServer
from canvas.store import CanvasStore, StoreError

repo = Path(sys.argv[1])
store = CanvasStore(repo)
ctx = read_context(repo)
exp = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
g1 = {
    "schema_version": 1, "title": "G", "spec_ref": "s", "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "N1", "kind": "service", "x": 1, "y": 1,
                                   "description": "", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
}
store.write_graph("05b", "s1", g1, base_revision=0, base_document_hash="", expected_context=exp, client_request_id="g1")

# Verify extract_check_events parses all 5 BDD verdict families without subprocess
sample_out = "LOOP 6/6\nSCORECARD pass\nDSHARP 1/1\nMUTANTS 40/40 killed\nAUDIT 5/5 CLEAN\n"
evs = extract_check_events(sample_out, batch_id="b0", turn_id="t0", fingerprint="t2:abc")
assert [e["kind"] for e in evs] == ["loop", "scorecard", "dsharp", "mutants", "audit"], evs
assert all(e["is_gate_verdict"] is False for e in evs)

srv = CanvasServer(repo, port=0, auto_dispatch=False)
cancel_resp = {"error": "already cancelled", "status": "cancelled"}
orig_req = owner_mod.request
def fake_owner(_repo, payload, timeout=30.0):
    op = payload.get("op")
    if op == "hello":
        return {"owner_pid": 1, "session_id": "s1", "host": "codex"}
    if op == "events":
        return {"seq": 0, "epoch": "ep1", "events": [], "active_batch_id": None, "host": "codex"}
    if op == "cancel":
        return cancel_resp
    return {}

owner_mod.request = fake_owner
try:
    srv.start()
    threading.Thread(target=srv.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True).start()
    port, token = srv.port, srv.bearer_token

    def api(method, path, body=None):
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        h = {"Authorization": f"Bearer {token}"}
        data = json.dumps(body).encode() if body is not None else None
        if data is not None:
            h["Content-Type"] = "application/json"
        c.request(method, path, body=data, headers=h)
        r = c.getresponse(); b = r.read(); c.close()
        return r.status, json.loads(b) if b else {}

    # 1. Static /evidence.js served with CSP; GET /api/evidence and GET /api/context execute ZERO scorecard runs; POST /api/evidence -> 404
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    c.request("GET", "/evidence.js")
    r_js = c.getresponse(); js_bytes = r_js.read(); c.close()
    assert r_js.status == 200 and len(js_bytes) > 50, r_js.status

    st_ev, ev_body = api("GET", "/api/evidence")
    assert st_ev == 200 and "gate_evidence" in ev_body and "source_snapshot" in ev_body and "collections" in ev_body and "mirrored_events" in ev_body, ev_body
    st_ctx, _ = api("GET", "/api/context")
    assert st_ctx == 200
    assert api("POST", "/api/evidence", {"collect": "scorecard"})[0] == 404
    assert not (repo / ".cascade/scorecard_runs").exists(), "HTTP reads must NEVER run tests/scorecard.sh"

    # 2. Completed native turn mirrors check lines over SSE evidence_updated without running commands or changing canonical docs
    sse_q = std_queue.Queue(maxsize=50)
    with srv.sse_lock:
        srv.sse_clients.append(sse_q)
    g_hash_before = store.read_graph("05b", "s1")["document_hash"]
    srv._handle_completed_batch({
        "batch_id": "b_ev", "turn_id": "t_ev", "status": "completed",
        "text": "Summary:\nLOOP 6/6\nSCORECARD pass\nDSHARP 1/1\n",
        "results": [],
    }, "codex")
    emitted = []
    while not sse_q.empty():
        emitted.append(sse_q.get_nowait().decode("utf-8"))
    assert any("event: evidence_updated" in m for m in emitted), emitted
    assert store.read_graph("05b", "s1")["document_hash"] == g_hash_before, "mirroring check events must not mutate canonical graph.json"
    assert not (repo / ".cascade/scorecard_runs").exists(), "mirroring must not execute scorecard.sh"
    _, ev_after = api("GET", "/api/evidence")
    assert len(ev_after["mirrored_events"]) == 3 and ev_after["mirrored_events"][0]["original_status"] == "LOOP 6/6", ev_after["mirrored_events"]
    assert all(e["is_gate_verdict"] is False and e["freshness"] == "current" for e in ev_after["mirrored_events"])

    # 3. R1 carryover: transient StoreError inside _handle_completed_batch must NOT advance _last_seq past the completion!
    srv._last_seq = 0
    srv._owner_epoch = "ep1"
    fail_once = {"boom": True}
    orig_hcb = srv._handle_completed_batch
    def flaky_hcb(co, hl):
        if fail_once["boom"]:
            fail_once["boom"] = False
            raise StoreError("transient lock failure")
        return orig_hcb(co, hl)
    srv._handle_completed_batch = flaky_hcb
    owner_mod.request = lambda _r, _p, timeout=3.0: {
        "seq": 7, "epoch": "ep1", "host": "codex", "active_batch_id": None,
        "events": [{"seq": 7, "kind": "turn_completed", "batch_id": "b_retry", "turn_id": "t_retry",
                    "status": "completed", "text": "MUTANTS 40/40 killed\n", "results": []}],
    }
    try:
        srv._poll_events_once()
        raise AssertionError("expected StoreError to propagate")
    except StoreError:
        pass
    assert srv._last_seq == 0, f"_last_seq advanced before completion persisted: {srv._last_seq}"
    srv._poll_events_once()
    assert srv._last_seq == 7, srv._last_seq
    srv._handle_completed_batch = orig_hcb
    _, ev_retry = api("GET", "/api/evidence")
    assert any(e["original_status"] == "MUTANTS 40/40 killed" for e in ev_retry["mirrored_events"]), ev_retry["mirrored_events"]

    # 4. R3 carryover: cancel error response ({"error": ..., "status": "cancelled"}) returns 409 WITHOUT bumping feedback.json revision!
    owner_mod.request = fake_owner
    st_c, c1 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "c1", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "h", "body": "q1", "observed_graph_revision": 1,
    })
    assert st_c == 201
    rev_before = store.read_feedback("05b", "s1")["revision"]
    st_can_err, _ = api("POST", f"/api/feedback/{c1['message_id']}/cancel")
    assert st_can_err == 409
    assert store.read_feedback("05b", "s1")["revision"] == rev_before, "409 cancel error must not rewrite feedback.json"
finally:
    owner_mod.request = orig_req
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()
PY
t AC3 "$ok" "read-only GET /api/evidence (zero runs, POST 404), SSE evidence_updated check mirroring, R1 post-dispatch _last_seq, R3 cancel error guard"

# ---------- AC4: Browser evidence UI + t112/t113 UI regression ----------
ok=1
ui_ev="$(node "$ROOT/tests/fixtures/t114/check_evidence_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  check_evidence_ui.mjs failed: $ui_ev"; }
ui_112="$(node "$ROOT/tests/fixtures/t112/check_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t112 check_ui.mjs failed: $ui_112"; }
ui_113="$(node "$ROOT/tests/fixtures/t113/check_ui_hardening.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t113 check_ui_hardening.mjs failed: $ui_113"; }
t AC4 "$ok" "browser evidence panel (Claim/Source Snapshot/Observed Checks, SSE evidence_updated, XSS-inert) + t112/t113 UI regression"

# ---------- AC5: Read-only CLI `canvas evidence` (zero runs) & USAGE.md §B30 docs ----------
ok=1
R5="$TMP/r5"; mkrepo "$R5"
python3 - "$R5" "$ROOT" <<'PY' || ok=0
import json, subprocess, sys
from pathlib import Path

repo, root = Path(sys.argv[1]), Path(sys.argv[2])
r = subprocess.run([sys.executable, "-m", "canvas", "evidence", "--repo", str(repo)], capture_output=True, text=True, timeout=15)
assert r.returncode == 0, (r.returncode, r.stdout, r.stderr)
data = json.loads(r.stdout)
assert "gate_evidence" in data and "source_snapshot" in data and "collections" in data and "mirrored_events" in data, data
assert not (repo / ".cascade/scorecard_runs").exists(), "read-only canvas evidence CLI must run zero commands"

usage = (root / "USAGE.md").read_text(encoding="utf-8")
assert "evidence --collect scorecard" in usage and "/api/evidence" in usage, "USAGE.md §B30 missing C2 evidence docs"
PY
t AC5 "$ok" "read-only canvas evidence CLI (zero command execution) and USAGE.md §B30 C2 evidence docs"

if [[ "$fail" -eq 0 ]]; then
  echo "T114 AC all PASS"
  exit 0
fi
echo "T114 AC FAILED"
exit 1
