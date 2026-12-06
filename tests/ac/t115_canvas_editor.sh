#!/usr/bin/env bash
# Acceptance tests for 05b slice t115-canvas-editor (C3 — interactive human graph editing & spec reconciliation).
# Frozen oracle written at GENERATE; EXECUTE builds against it and does not edit it.
# Covers FR-09 / AC-09 and deferred carryovers t113 R5/R7/R10 + t114 R5/R9.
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
  cat > "$d/docs/cascade/05b-s1.md" <<'MD'
# Spec s1
```mermaid
flowchart TD
    A[API] --> B[Store]
```
MD
  printf '## Findings\n| C1 | low | sample | file:1 |\n## Dispositions\n| C1 | fixed |\n' > "$d/docs/cascade/05b-s1-critique.md"
  printf 'def app():\n    return 1\n' > "$d/src/app.py"
  cat > "$d/tests/scorecard.sh" <<'SH'
#!/usr/bin/env bash
echo "SCORECARD pass"
exit 0
SH
  chmod +x "$d/tests/scorecard.sh"
  git -C "$d" add .gitignore docs/ src/app.py tests/scorecard.sh tests/lib/
  git -C "$d" commit -qm init
  REPOS+=("$d")
}

# ---------- AC1: Human edits, validation, orphan preservation & undo-restore, 409 conflict, evidence & spec integrity ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
python3 - "$R1" <<'PY' || ok=0
import http.client, json, queue as std_queue, subprocess, sys, threading
from pathlib import Path
from canvas.context import read_context, worktree_fingerprint
from canvas.evidence import collect_evidence, read_evidence_bundle
from canvas.server import CanvasServer
from canvas.store import CanvasStore

repo = Path(sys.argv[1])
spec_path = repo / "docs/cascade/05b-s1.md"
crit_path = repo / "docs/cascade/05b-s1-critique.md"
spec_bytes_0 = spec_path.read_bytes()
crit_bytes_0 = crit_path.read_bytes()

srv = CanvasServer(repo, port=0, auto_dispatch=False)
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

try:
    ctx0 = read_context(repo)
    exp = {k: ctx0[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
    g1 = {
        "schema_version": 1, "title": "Arch v1", "spec_ref": "docs/cascade/05b-s1.md",
        "source_tree_fingerprint": ctx0["source_tree_fingerprint"],
        "views": {
            "before": {"nodes": [], "edges": []},
            "after": {
                "nodes": [
                    {"id": "n1", "title": "API", "kind": "service", "x": 10, "y": 10, "description": "a", "source_refs": [], "law_ids": ["D1"], "ac_ids": []},
                    {"id": "n2", "title": "Store", "kind": "store", "x": 200, "y": 10, "description": "b", "source_refs": [], "law_ids": [], "ac_ids": []},
                ],
                "edges": [{"id": "e1", "from": "n1", "to": "n2", "label": "writes", "delivery": "direct"}],
            },
        },
    }
    st1, r1 = api("PUT", "/api/graph", {
        "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "g1", "graph": g1,
    })
    assert st1 == 200 and r1["revision"] == 1 and r1["bdd_acceptance"] is False and r1["reconciliation"]["status"] == "agent_published", (st1, r1)

    # Anchor a feedback thread to n2
    st_f, r_f = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "fb1", "view": "after", "anchor_kind": "node", "anchor_id": "n2",
        "author_role": "human", "author_label": "reviewer", "body": "Keep n2 durable?", "observed_graph_revision": 1,
    })
    assert st_f == 201, (st_f, r_f)

    # Commit clean state and record green gate receipt + current scorecard receipt
    subprocess.run(["git", "-C", str(repo), "add", "docs/cascade/canvas"], check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-qm", "seed graph"], check=True)
    fp_clean = worktree_fingerprint(repo)
    (repo / ".cascade/loop-receipt").write_text(f"EXECUTE 05b {fp_clean}\n", encoding="utf-8")
    rec_pre = collect_evidence(repo, "scorecard", slice_name="s1")
    assert rec_pre["freshness"] == "current" and read_evidence_bundle(repo)["gate_evidence"]["freshness"] == "current"

    # Attach SSE subscriber and perform human edit deleting n2 + incident edge e1
    sse_q = std_queue.Queue(maxsize=50)
    with srv.sse_lock:
        srv.sse_clients.append(sse_q)
    g2 = json.loads(json.dumps(g1))
    g2["views"]["after"]["nodes"] = [g1["views"]["after"]["nodes"][0]]
    g2["views"]["after"]["edges"] = []
    st2, r2 = api("PUT", "/api/graph", {
        "base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp,
        "client_request_id": "human-del-n2", "author_role": "human", "edit_summary": "drop Store", "graph": g2,
    })
    assert st2 == 200 and r2["revision"] == 2 and r2["bdd_acceptance"] is False, (st2, r2)
    assert r2["reconciliation"]["status"] == "human_proposed" and r2["reconciliation"]["proposed_by"] == "human"
    assert r2["reconciliation"]["proposed_revision"] == 2 and r2["reconciliation"]["summary"] == "drop Store"

    # Orphan thread preserved & feedback revision bumped; SSE got both graph_updated and feedback_updated
    _, fb_after_del = api("GET", "/api/feedback")
    assert fb_after_del["revision"] == r_f["revision"] + 1 and fb_after_del["threads"][0]["orphaned"] is True, fb_after_del
    emitted = []
    while not sse_q.empty():
        emitted.append(sse_q.get_nowait().decode("utf-8"))
    assert any("event: graph_updated" in m for m in emitted) and any("event: feedback_updated" in m for m in emitted), emitted

    # Spec Mermaid & critique files untouched; evidence immediately invalidated to stale (never verified!)
    assert spec_path.read_bytes() == spec_bytes_0 and crit_path.read_bytes() == crit_bytes_0
    ev_after = read_evidence_bundle(repo)
    assert ev_after["gate_evidence"]["freshness"] == "stale" and ev_after["collections"][0]["freshness"] == "stale", ev_after

    # Undo as NEW canonical revision (rev 3) restores n2 and un-orphans thread!
    st3, r3 = api("PUT", "/api/graph", {
        "base_revision": 2, "base_document_hash": r2["document_hash"], "expected_context": exp,
        "client_request_id": "human-undo-n2", "author_role": "human", "edit_summary": "undo", "graph": g1,
    })
    assert st3 == 200 and r3["revision"] == 3 and r3["reconciliation"]["status"] == "human_proposed", (st3, r3)
    _, fb_after_undo = api("GET", "/api/feedback")
    assert fb_after_undo["threads"][0]["orphaned"] is False and fb_after_undo["revision"] == fb_after_del["revision"] + 1

    # Negative checks: stale 409, duplicate node/edge IDs, dangling edge, bad delivery, bad author_role, oversize summary, bad reconcile, human reconcile 403
    h3 = r3["document_hash"]
    assert api("PUT", "/api/graph", {"base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp, "client_request_id": "stale", "author_role": "human", "graph": g1})[0] == 409
    bad_dup_node = json.loads(json.dumps(g1)); bad_dup_node["views"]["after"]["nodes"].append(bad_dup_node["views"]["after"]["nodes"][0])
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "dn", "author_role": "human", "graph": bad_dup_node})[0] == 400
    bad_dup_edge = json.loads(json.dumps(g1)); bad_dup_edge["views"]["after"]["edges"].append(bad_dup_edge["views"]["after"]["edges"][0])
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "de", "author_role": "human", "graph": bad_dup_edge})[0] == 400
    bad_dangle = json.loads(json.dumps(g1)); bad_dangle["views"]["after"]["edges"][0]["to"] = "missing"
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "dg", "author_role": "human", "graph": bad_dangle})[0] == 400
    bad_deliv = json.loads(json.dumps(g1)); bad_deliv["views"]["after"]["edges"][0]["delivery"] = "magic"
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "dv", "author_role": "human", "graph": bad_deliv})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "ar", "author_role": "system", "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "es", "author_role": "human", "edit_summary": "x" * 501, "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "es2", "author_role": "human", "edit_summary": 123, "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "rcb", "author_role": "agent", "reconcile": "yes", "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 3, "base_document_hash": h3, "expected_context": exp, "client_request_id": "hrc", "author_role": "human", "reconcile": True, "graph": g1})[0] == 403
    assert CanvasStore(repo).read_graph("05b", "s1")["context"]["revision"] == 3, "rejected writes must not mutate disk"
finally:
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()
PY
t AC1 "$ok" "human PUT /api/graph edits, orphan preserve/undo-restore, strict validation, 409 conflict, spec Mermaid & evidence freshness integrity"

# ---------- AC2: Reconciliation lifecycle (unresolved_disagreement -> reconciled), CLI publish --reconcile, /editor.js CSP ----------
ok=1
R2="$TMP/r2"; mkrepo "$R2"
python3 - "$R2" <<'PY' || ok=0
import http.client, json, subprocess, sys, threading
from pathlib import Path
from canvas.context import read_context
from canvas.server import CanvasServer
from canvas.store import CanvasStore

repo = Path(sys.argv[1])
spec_bytes_0 = (repo / "docs/cascade/05b-s1.md").read_bytes()

srv = CanvasServer(repo, port=0, auto_dispatch=False)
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

try:
    # 1. Static /editor.js served with CSP
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    c.request("GET", "/editor.js")
    r_js = c.getresponse(); js_bytes = r_js.read(); js_csp = r_js.getheader("Content-Security-Policy") or ""; c.close()
    assert r_js.status == 200 and len(js_bytes) > 50 and "default-src 'self'" in js_csp, (r_js.status, js_csp)

    # 2. Human proposes rev 1
    ctx0 = read_context(repo)
    assert ctx0["reconciliation"] is None
    exp = {k: ctx0[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
    g1 = {
        "schema_version": 1, "title": "Proposal", "spec_ref": "docs/cascade/05b-s1.md",
        "source_tree_fingerprint": ctx0["source_tree_fingerprint"],
        "views": {"before": {"nodes": [], "edges": []},
                  "after": {"nodes": [{"id": "n1", "title": "API", "kind": "service", "x": 10, "y": 10, "description": "a", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
    }
    st1, r1 = api("PUT", "/api/graph", {
        "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "hp1", "author_role": "human", "edit_summary": "new flow", "graph": g1,
    })
    assert st1 == 200 and r1["reconciliation"]["status"] == "human_proposed"

    # 3. Agent blind overwrite (reconcile=False) -> unresolved_disagreement (surfaced in GET /api/context!)
    st2, r2 = api("PUT", "/api/graph", {
        "base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp,
        "client_request_id": "ag-blind", "graph": {**g1, "title": "Agent Blind"},
    })
    assert st2 == 200 and r2["reconciliation"]["status"] == "unresolved_disagreement" and r2["reconciliation"]["proposed_revision"] == 1 and r2["bdd_acceptance"] is False, r2
    _, ctx_dis = api("GET", "/api/context")
    assert ctx_dis["reconciliation"]["status"] == "unresolved_disagreement", ctx_dis

    # 4. Agent explicit CLI `canvas publish --reconcile --edit-summary` over running server -> reconciled!
    ctx_file = repo / ".cascade/ctx.json"
    g_file = repo / ".cascade/g_rec.json"
    ctx_file.write_text(json.dumps(ctx_dis), encoding="utf-8")
    g_file.write_text(json.dumps({**g1, "title": "Reconciled v3"}), encoding="utf-8")
    p_run = subprocess.run(
        [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(g_file),
         "--context", str(ctx_file), "--reconcile", "--edit-summary", "reconciled against spec"],
        capture_output=True, text=True, timeout=15,
    )
    assert p_run.returncode == 0, (p_run.returncode, p_run.stdout, p_run.stderr)
    j_rec = json.loads(p_run.stdout)
    assert j_rec["revision"] == 3 and j_rec["bdd_acceptance"] is False, j_rec
    assert j_rec["reconciliation"]["status"] == "reconciled" and j_rec["reconciliation"]["reconciled_by"] == "agent"
    assert j_rec["reconciliation"]["reconciled_revision"] == 3 and j_rec["reconciliation"]["reconciled_at"]
    assert j_rec["reconciliation"]["summary"] == "reconciled against spec"
finally:
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()

# 5. Stopped-server CLI `canvas publish --reconcile` path (offline direct CanvasStore write)
store = CanvasStore(repo)
ctx3 = read_context(repo)
exp3 = {k: ctx3[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
r4 = store.write_graph("05b", "s1", {**g1, "title": "Human v4"}, base_revision=ctx3["graph_revision"],
                       base_document_hash=ctx3["graph_hash"], expected_context=exp3,
                       client_request_id="hp4", author_role="human", edit_summary="tweak offline")
assert r4["reconciliation"]["status"] == "human_proposed"
ctx4 = read_context(repo)
ctx_file.write_text(json.dumps(ctx4), encoding="utf-8")
g_file.write_text(json.dumps({**g1, "title": "Reconciled v5"}), encoding="utf-8")
p_off = subprocess.run(
    [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(g_file),
     "--context", str(ctx_file), "--reconcile", "--edit-summary", "offline reconcile"],
    capture_output=True, text=True, timeout=15,
)
assert p_off.returncode == 0, (p_off.returncode, p_off.stdout, p_off.stderr)
j_off = json.loads(p_off.stdout)
assert j_off["revision"] == 5 and j_off["reconciliation"]["status"] == "reconciled" and j_off["reconciliation"]["reconciled_revision"] == 5
assert (repo / "docs/cascade/05b-s1.md").read_bytes() == spec_bytes_0
PY
t AC2 "$ok" "reconciliation lifecycle (unresolved_disagreement -> reconciled), running & stopped CLI publish --reconcile, /editor.js CSP"

# ---------- AC3: Interactive browser editor UI + t112/t113/t114 UI regressions ----------
ok=1
ui_ed="$(node "$ROOT/tests/fixtures/t115/check_editor_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  check_editor_ui.mjs failed: $ui_ed"; }
ui_112="$(node "$ROOT/tests/fixtures/t112/check_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t112 check_ui.mjs failed: $ui_112"; }
ui_113="$(node "$ROOT/tests/fixtures/t113/check_ui_hardening.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t113 check_ui_hardening.mjs failed: $ui_113"; }
ui_114="$(node "$ROOT/tests/fixtures/t114/check_evidence_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  t114 check_evidence_ui.mjs failed: $ui_114"; }
t AC3 "$ok" "browser editor UI (add/rename/pointer+keyboard move/edge/delete/undo+redo revisions/409/offline/R5+R10) + t112-t114 UI regressions"

# ---------- AC4: Carryover hardening (t114 R5, t114 R9, t113 R7) & USAGE.md §B30 docs ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
python3 - "$R4" "$ROOT" <<'PY' || ok=0
import os, sys, time
from pathlib import Path
from canvas import owner as owner_mod
from canvas.bridge import context as bridge_context
from canvas.context import SourceRefError, _parse_line_bound, read_source_ref
from canvas.evidence import _stat_sig
from canvas.server import CanvasServer

repo, root = Path(sys.argv[1]), Path(sys.argv[2])

# 1. t114 R5: _dispatch_once passes hello into _current_blocker so host_alive=False blocks tick RPCs!
srv = CanvasServer(repo, port=0, auto_dispatch=True)
srv.queue.submit(slice_name="s1", thread_id="th1", anchor_id="n1", body="q", client_request_id="r1", context=bridge_context(repo), now=time.time())
ticks = {"n": 0}
alive_flag = {"v": False}
orig_req = owner_mod.request
def fake_req(_r, payload, timeout=30.0):
    if payload.get("op") == "hello":
        return {"owner_pid": 1, "session_id": "s1", "host": "codex", "host_alive": alive_flag["v"]}
    if payload.get("op") == "tick":
        ticks["n"] += 1
        return {"dispatched": True}
    return {}
owner_mod.request = fake_req
try:
    srv._dispatch_once()
    assert ticks["n"] == 0, f"dead host must block _dispatch_once: {ticks}"
    alive_flag["v"] = True
    srv._dispatch_once()
    assert ticks["n"] == 1, f"alive host should dispatch once: {ticks}"
finally:
    owner_mod.request = orig_req

# 2. t114 R9: TOCTOU-safe _stat_sig catching OSError + tracking inode/size/ctime
f_watch = repo / ".cascade/watch_test"
assert _stat_sig(f_watch) is None
f_watch.write_text("abcd", encoding="utf-8")
sig1 = _stat_sig(f_watch)
assert sig1 is not None and len(sig1) == 4, sig1
# Replace with same-size new file (new inode!)
f_tmp = repo / ".cascade/watch_test.new"
f_tmp.write_text("wxyz", encoding="utf-8")
os.replace(f_tmp, f_watch)
sig2 = _stat_sig(f_watch)
assert sig2 is not None and sig2 != sig1, (sig1, sig2)
orig_stat = os.stat
os.stat = lambda _p: (_ for _ in ()).throw(FileNotFoundError("TOCTOU vanish"))
try:
    assert _stat_sig(f_watch) is None
finally:
    os.stat = orig_stat

# 3. t113 R7: strict int line bounds & .env* blocking across all segments
assert _parse_line_bound(None, 1) == 1 and _parse_line_bound(5, 1) == 5
for bad in (True, False, 3.9, "5", float("inf")):
    try:
        _parse_line_bound(bad, 1)
        raise AssertionError(f"expected SourceRefError for {bad!r}")
    except SourceRefError:
        pass
(repo / ".envrc").write_text("SECRET=1\n", encoding="utf-8")
(repo / ".env_prod").write_text("SECRET=2\n", encoding="utf-8")
(repo / ".env").mkdir()
(repo / ".env/token.txt").write_text("SECRET=3\n", encoding="utf-8")
for bad_p in (".envrc", ".env_prod", ".env/token.txt"):
    try:
        read_source_ref(repo, {"path": bad_p, "start_line": 1, "end_line": 1})
        raise AssertionError(f"expected SourceRefError for {bad_p}")
    except SourceRefError:
        pass
ok_ref = read_source_ref(repo, {"path": "src/app.py", "start_line": 1, "end_line": 2})
assert ok_ref["path"] == "src/app.py" and "def app" in ok_ref["excerpt"]

# 4. USAGE.md §B30 docs
usage = (root / "USAGE.md").read_text(encoding="utf-8")
assert "publish --reconcile" in usage and "human_proposed" in usage, "USAGE.md §B30 missing C3 editor/reconcile docs"
PY
t AC4 "$ok" "carryover hardening (t114 R5 dead-host _dispatch_once, t114 R9 TOCTOU _stat_sig, t113 R7 strict bounds & .env*) + USAGE.md §B30"

if [[ "$fail" -eq 0 ]]; then
  echo "T115 AC all PASS"
  exit 0
fi
echo "T115 AC FAILED"
exit 1
