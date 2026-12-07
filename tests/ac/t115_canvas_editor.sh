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

# ---------- AC1: Human edits, validation, node+edge orphan preservation & undo-restore, idempotency, 409, evidence & protected-file integrity ----------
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
protected_files = [
    repo / "docs/cascade/05b-s1.md",
    repo / "docs/cascade/05b-s1-critique.md",
    repo / "docs/cascade/hop-state.md",
    repo / "docs/cascade/envelope.md",
]
protected_0 = {p: p.read_bytes() for p in protected_files}

open_calls = []
srv = CanvasServer(repo, port=0, auto_open=True, auto_dispatch=False)
srv.maybe_auto_open = lambda st, sl, hop: open_calls.append((st, sl, hop)) or True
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
    assert st1 == 200 and r1["revision"] == 1 and r1["bdd_acceptance"] is False, (st1, r1)
    assert r1["reconciliation"]["status"] == "agent_published" and r1["reconciliation"]["bdd_acceptance"] is False
    assert len(open_calls) == 1, "agent publish should trigger maybe_auto_open"

    # Anchor feedback threads to BOTH node n2 AND edge e1
    st_f1, r_f1 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp,
        "client_request_id": "fb-node", "view": "after", "anchor_kind": "node", "anchor_id": "n2",
        "author_role": "human", "author_label": "reviewer", "body": "Keep n2 durable?", "observed_graph_revision": 1,
    })
    assert st_f1 == 201
    st_f2, r_f2 = api("POST", "/api/feedback", {
        "action": "comment", "base_revision": r_f1["revision"], "base_document_hash": r_f1["document_hash"], "expected_context": exp,
        "client_request_id": "fb-edge", "view": "after", "anchor_kind": "edge", "anchor_id": "e1",
        "author_role": "human", "author_label": "reviewer", "body": "Should e1 be async?", "observed_graph_revision": 1,
    })
    assert st_f2 == 201

    # Commit clean state and record green gate receipt + current scorecard receipt
    subprocess.run(["git", "-C", str(repo), "add", "docs/cascade/canvas"], check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-qm", "seed graph"], check=True)
    fp_clean = worktree_fingerprint(repo)
    receipt_path = repo / ".cascade/loop-receipt"
    receipt_path.write_text(f"EXECUTE 05b {fp_clean}\n", encoding="utf-8")
    receipt_bytes_0 = receipt_path.read_bytes()
    rec_pre = collect_evidence(repo, "scorecard", slice_name="s1")
    assert rec_pre["freshness"] == "current" and read_evidence_bundle(repo)["gate_evidence"]["freshness"] == "current"

    # Attach SSE subscriber and perform NON-orphaning human edit (500-char summary boundary!) -> graph_updated ONLY, NO feedback_updated, NO duplicate auto_open!
    sse_q = std_queue.Queue(maxsize=50)
    with srv.sse_lock:
        srv.sse_clients.append(sse_q)
    summary_500 = "s" * 500
    g_rename = json.loads(json.dumps(g1)); g_rename["title"] = "Arch v2"
    st_rn, r_rn = api("PUT", "/api/graph", {
        "base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp,
        "client_request_id": "human-rn", "author_role": "human", "edit_summary": summary_500, "graph": g_rename,
    })
    assert st_rn == 200 and r_rn["revision"] == 2 and r_rn["reconciliation"]["status"] == "human_proposed"
    assert r_rn["reconciliation"]["bdd_acceptance"] is False and r_rn["reconciliation"]["summary"] == summary_500
    assert len(open_calls) == 1, "human edit must NOT trigger duplicate maybe_auto_open"
    em_rn = []
    while not sse_q.empty():
        em_rn.append(sse_q.get_nowait().decode("utf-8"))
    assert any("event: graph_updated" in m for m in em_rn) and not any("event: feedback_updated" in m for m in em_rn), em_rn
    assert api("GET", "/api/feedback")[1]["revision"] == r_f2["revision"], "non-orphaning edit must not bump feedback revision"

    # Idempotency check (C4 & C10): exact retry -> 200 duplicate=True; reusing client_request_id with different author_role, edit_summary, or reconcile -> 409!
    st_dup, r_dup = api("PUT", "/api/graph", {
        "base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp,
        "client_request_id": "human-rn", "author_role": "human", "edit_summary": summary_500, "graph": g_rename,
    })
    assert st_dup == 200 and r_dup["duplicate"] is True, (st_dup, r_dup)
    for bad_retry in (
        {"author_role": "agent", "edit_summary": summary_500},
        {"author_role": "human", "edit_summary": "different summary"},
        {"author_role": "agent", "edit_summary": summary_500, "reconcile": True},
    ):
        assert api("PUT", "/api/graph", {
            "base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp,
            "client_request_id": "human-rn", "graph": g_rename, **bad_retry,
        })[0] == 409, f"reusing client_request_id with {bad_retry} must 409"

    # Human edit deleting n2 + incident edge e1 -> orphans BOTH node and edge threads, broadcasts feedback_updated!
    g_del = json.loads(json.dumps(g_rename))
    g_del["views"]["after"]["nodes"] = [g_rename["views"]["after"]["nodes"][0]]
    g_del["views"]["after"]["edges"] = []
    st_del, r_del = api("PUT", "/api/graph", {
        "base_revision": 2, "base_document_hash": r_rn["document_hash"], "expected_context": exp,
        "client_request_id": "human-del-n2", "author_role": "human", "edit_summary": "drop Store", "graph": g_del,
    })
    assert st_del == 200 and r_del["revision"] == 3 and r_del["bdd_acceptance"] is False and r_del["reconciliation"]["bdd_acceptance"] is False
    assert r_del["reconciliation"]["status"] == "human_proposed" and r_del["reconciliation"]["proposed_revision"] == 3
    _, fb_after_del = api("GET", "/api/feedback")
    assert fb_after_del["revision"] == r_f2["revision"] + 1 and all(t["orphaned"] is True for t in fb_after_del["threads"]), fb_after_del
    em_del = []
    while not sse_q.empty():
        em_del.append(sse_q.get_nowait().decode("utf-8"))
    assert any("event: graph_updated" in m for m in em_del) and any("event: feedback_updated" in m for m in em_del), em_del

    # Protected BDD files & loop-receipt byte-identical; evidence immediately invalidated to stale (never verified!)
    for p, b0 in protected_0.items():
        assert p.read_bytes() == b0, f"protected file mutated: {p}"
    assert receipt_path.read_bytes() == receipt_bytes_0
    ev_after = read_evidence_bundle(repo)
    assert ev_after["gate_evidence"]["freshness"] == "stale" and ev_after["collections"][0]["freshness"] == "stale", ev_after

    # Undo as NEW canonical revision (rev 4) restores n2 + e1 and un-orphans BOTH threads!
    st_un, r_un = api("PUT", "/api/graph", {
        "base_revision": 3, "base_document_hash": r_del["document_hash"], "expected_context": exp,
        "client_request_id": "human-undo-n2", "author_role": "human", "edit_summary": "undo", "graph": g_rename,
    })
    assert st_un == 200 and r_un["revision"] == 4 and r_un["reconciliation"]["status"] == "human_proposed"
    _, fb_after_undo = api("GET", "/api/feedback")
    assert all(t["orphaned"] is False for t in fb_after_undo["threads"]) and fb_after_undo["revision"] == fb_after_del["revision"] + 1

    # Persisted graph.json has reconciliation.bdd_acceptance is False
    disk_g = json.loads((repo / "docs/cascade/canvas/05b-s1/graph.json").read_text(encoding="utf-8"))
    assert disk_g["reconciliation"]["bdd_acceptance"] is False and disk_g["reconciliation"]["status"] == "human_proposed"

    # Negative checks: stale 409, dup node/edge, dangling edge, bad delivery, bad author_role, oversize/non-str summary, non-bool reconcile (str & int 1), human reconcile 403
    h4 = r_un["document_hash"]
    assert api("PUT", "/api/graph", {"base_revision": 1, "base_document_hash": r1["document_hash"], "expected_context": exp, "client_request_id": "stale", "author_role": "human", "graph": g1})[0] == 409
    bad_dup_node = json.loads(json.dumps(g1)); bad_dup_node["views"]["after"]["nodes"].append(bad_dup_node["views"]["after"]["nodes"][0])
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "dn", "author_role": "human", "graph": bad_dup_node})[0] == 400
    bad_dup_edge = json.loads(json.dumps(g1)); bad_dup_edge["views"]["after"]["edges"].append(bad_dup_edge["views"]["after"]["edges"][0])
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "de", "author_role": "human", "graph": bad_dup_edge})[0] == 400
    bad_dangle = json.loads(json.dumps(g1)); bad_dangle["views"]["after"]["edges"][0]["to"] = "missing"
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "dg", "author_role": "human", "graph": bad_dangle})[0] == 400
    bad_deliv = json.loads(json.dumps(g1)); bad_deliv["views"]["after"]["edges"][0]["delivery"] = "magic"
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "dv", "author_role": "human", "graph": bad_deliv})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "ar", "author_role": "system", "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "es", "author_role": "human", "edit_summary": "x" * 501, "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "es2", "author_role": "human", "edit_summary": 123, "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "rcb", "author_role": "agent", "reconcile": "yes", "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "rci", "author_role": "agent", "reconcile": 1, "graph": g1})[0] == 400
    assert api("PUT", "/api/graph", {"base_revision": 4, "base_document_hash": h4, "expected_context": exp, "client_request_id": "hrc", "author_role": "human", "reconcile": True, "graph": g1})[0] == 403
    assert CanvasStore(repo).read_graph("05b", "s1")["context"]["revision"] == 4
finally:
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()
PY
t AC1 "$ok" "human PUT /api/graph edits, node+edge orphan preserve/undo-restore, strict validation, idempotency, 409, protected files & stale evidence"

# ---------- AC2: Full reconciliation state machine, CLI publish with & without --reconcile, GET /api/graph & /api/context, /editor.js CSP ----------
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
    # 1. Static /editor.js served with CSP, JS content-type, nosniff
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    c.request("GET", "/editor.js")
    r_js = c.getresponse(); js_bytes = r_js.read()
    js_csp = r_js.getheader("Content-Security-Policy") or ""
    js_ct = r_js.getheader("Content-Type") or ""
    js_ns = r_js.getheader("X-Content-Type-Options") or ""
    c.close()
    assert r_js.status == 200 and len(js_bytes) > 50 and "default-src 'self'" in js_csp and "application/javascript" in js_ct and js_ns == "nosniff", (r_js.status, js_csp, js_ct, js_ns)

    # 2. Empty context & CURRENT_HOP: NONE context both report reconciliation=None safely (C7)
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
        "client_request_id": "hp1", "author_role": "human", "edit_summary": "human intent", "graph": g1,
    })
    assert st1 == 200 and r1["reconciliation"]["status"] == "human_proposed" and r1["reconciliation"]["bdd_acceptance"] is False

    # 3. CLI `canvas publish` WITHOUT `--reconcile` over `human_proposed` -> unresolved_disagreement (proves default reconcile=False!)
    ctx_file = repo / ".cascade/ctx.json"
    g_file = repo / ".cascade/g.json"
    ctx_file.write_text(json.dumps(api("GET", "/api/context")[1]), encoding="utf-8")
    g_file.write_text(json.dumps({**g1, "title": "Agent Blind"}), encoding="utf-8")
    p_blind = subprocess.run(
        [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(g_file), "--context", str(ctx_file)],
        capture_output=True, text=True, timeout=15,
    )
    assert p_blind.returncode == 0, (p_blind.returncode, p_blind.stdout, p_blind.stderr)
    j_dis = json.loads(p_blind.stdout)
    assert j_dis["reconciliation"]["status"] == "unresolved_disagreement" and j_dis["reconciliation"]["bdd_acceptance"] is False
    assert j_dis["reconciliation"]["proposed_revision"] == 1 and j_dis["reconciliation"]["summary"] == "human intent"
    _, g_get = api("GET", "/api/graph")
    _, ctx_dis = api("GET", "/api/context")
    assert g_get["reconciliation"]["status"] == "unresolved_disagreement" and g_get["reconciliation"]["bdd_acceptance"] is False
    assert ctx_dis["reconciliation"]["status"] == "unresolved_disagreement" and ctx_dis["reconciliation"]["bdd_acceptance"] is False

    # 4. Another blind agent publish over `unresolved_disagreement` STAYS `unresolved_disagreement`
    st_d2, r_d2 = api("PUT", "/api/graph", {
        "base_revision": 2, "base_document_hash": j_dis["document_hash"], "expected_context": exp,
        "client_request_id": "ag-blind2", "graph": {**g1, "title": "Agent Blind 2"},
    })
    assert st_d2 == 200 and r_d2["reconciliation"]["status"] == "unresolved_disagreement" and r_d2["reconciliation"]["bdd_acceptance"] is False

    # 5. CLI `canvas publish --reconcile` WITHOUT `--edit-summary` preserves prior summary & transitions to `reconciled`!
    ctx_file.write_text(json.dumps(api("GET", "/api/context")[1]), encoding="utf-8")
    g_file.write_text(json.dumps({**g1, "title": "Reconciled v4"}), encoding="utf-8")
    p_rec = subprocess.run(
        [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(g_file), "--context", str(ctx_file), "--reconcile"],
        capture_output=True, text=True, timeout=15,
    )
    assert p_rec.returncode == 0, (p_rec.returncode, p_rec.stdout, p_rec.stderr)
    j_rec = json.loads(p_rec.stdout)
    assert j_rec["revision"] == 4 and j_rec["bdd_acceptance"] is False
    assert j_rec["reconciliation"]["status"] == "reconciled" and j_rec["reconciliation"]["bdd_acceptance"] is False
    assert j_rec["reconciliation"]["reconciled_by"] == "agent" and j_rec["reconciliation"]["reconciled_revision"] == 4
    assert j_rec["reconciliation"]["reconciled_at"] and j_rec["reconciliation"]["summary"] == "human intent"

    # 6. Next normal agent publish after `reconciled` returns to `agent_published`
    st_ap, r_ap = api("PUT", "/api/graph", {
        "base_revision": 4, "base_document_hash": j_rec["document_hash"], "expected_context": exp,
        "client_request_id": "ag-normal", "graph": {**g1, "title": "Normal v5"},
    })
    assert st_ap == 200 and r_ap["reconciliation"]["status"] == "agent_published" and r_ap["reconciliation"]["bdd_acceptance"] is False
finally:
    srv.stopping.set()
    if srv.httpd:
        srv.httpd.shutdown()
    srv.shutdown()

# 7. Stopped-server CLI `canvas publish --reconcile --edit-summary` path & safe handling of legacy/malformed reconciliation on disk (C10)
store = CanvasStore(repo)
g_disk_path = repo / "docs/cascade/canvas/05b-s1/graph.json"
legacy_doc = json.loads(g_disk_path.read_text(encoding="utf-8"))
legacy_doc["reconciliation"] = None
g_disk_path.write_text(json.dumps(legacy_doc, indent=2) + "\n", encoding="utf-8")
ctx5 = read_context(repo)
exp5 = {k: ctx5[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
r6 = store.write_graph("05b", "s1", {**g1, "title": "Human v6"}, base_revision=ctx5["graph_revision"],
                       base_document_hash=ctx5["graph_hash"], expected_context=exp5,
                       client_request_id="hp6", author_role="human", edit_summary="tweak offline")
assert r6["reconciliation"]["status"] == "human_proposed"
ctx6 = read_context(repo)
ctx_file.write_text(json.dumps(ctx6), encoding="utf-8")
g_file.write_text(json.dumps({**g1, "title": "Reconciled v7"}), encoding="utf-8")
p_off = subprocess.run(
    [sys.executable, "-m", "canvas", "publish", "--repo", str(repo), "--file", str(g_file),
     "--context", str(ctx_file), "--reconcile", "--edit-summary", "offline reconcile"],
    capture_output=True, text=True, timeout=15,
)
assert p_off.returncode == 0, (p_off.returncode, p_off.stdout, p_off.stderr)
j_off = json.loads(p_off.stdout)
assert j_off["revision"] == 7 and j_off["reconciliation"]["status"] == "reconciled" and j_off["reconciliation"]["bdd_acceptance"] is False
assert j_off["reconciliation"]["summary"] == "offline reconcile"
assert (repo / "docs/cascade/05b-s1.md").read_bytes() == spec_bytes_0

# Verify read_context with empty stage/slice (CURRENT_HOP: NONE) returns reconciliation=None without error
hs_path = repo / "docs/cascade/hop-state.md"
hs_orig = hs_path.read_text(encoding="utf-8")
hs_path.write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n", encoding="utf-8")
assert read_context(repo)["reconciliation"] is None
hs_path.write_text(hs_orig, encoding="utf-8")
PY
t AC2 "$ok" "reconciliation state machine, CLI publish with/without --reconcile (running & stopped), GET /api/graph & /api/context, /editor.js headers"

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
t AC3 "$ok" "browser editor UI (strict schema/before+after/drag+arrows/undo+redo/409/offline/404+500/R5+R10) + t112-t114 UI regressions"

# ---------- AC4: Carryover hardening (t114 R5 full matrix, pause event flush, t114 R9, t113 R7) & USAGE.md §B30 docs ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
python3 - "$R4" "$ROOT" <<'PY' || ok=0
import http.client, json, os, sys, threading, time
from pathlib import Path
from canvas import owner as owner_mod
from canvas.bridge import context as bridge_context
from canvas.context import SourceRefError, _parse_line_bound, read_context, read_source_ref
from canvas.evidence import _stat_sig
from canvas.server import CanvasServer
from canvas.store import CanvasStore

repo, root = Path(sys.argv[1]), Path(sys.argv[2])

# 1. t114 R5: exhaustive _dispatch_once guard matrix (auto_dispatch=False, empty queue, disconnected hello=None, host_alive=False, host_alive=True)
srv = CanvasServer(repo, port=0, auto_dispatch=True)
counts = {"hello": 0, "tick": 0}
hello_mode = {"val": {"owner_pid": 1, "session_id": "s1", "host": "codex", "host_alive": True}}
orig_req = owner_mod.request
def fake_req(_r, payload, timeout=30.0):
    op = payload.get("op")
    if op == "hello":
        counts["hello"] += 1
        return hello_mode["val"]
    if op == "tick":
        counts["tick"] += 1
        return {"dispatched": True}
    return {}
owner_mod.request = fake_req
try:
    # (a) empty queue -> 0 ticks
    srv._dispatch_once()
    assert counts["tick"] == 0, counts
    srv.queue.submit(slice_name="s1", thread_id="th1", anchor_id="n1", body="q", client_request_id="r1", context=bridge_context(repo), now=time.time())
    # (b) auto_dispatch=False -> 0 hello, 0 ticks
    counts["hello"] = counts["tick"] = 0
    srv.auto_dispatch = False
    srv._dispatch_once()
    assert counts["hello"] == 0 and counts["tick"] == 0, counts
    srv.auto_dispatch = True
    # (c) disconnected (hello=None) -> 1 hello, 0 ticks
    counts["hello"] = counts["tick"] = 0
    hello_mode["val"] = None
    srv._dispatch_once()
    assert counts["hello"] == 1 and counts["tick"] == 0, counts
    # (d) host_alive=False -> 1 hello, 0 ticks
    counts["hello"] = counts["tick"] = 0
    hello_mode["val"] = {"owner_pid": 1, "session_id": "s1", "host": "codex", "host_alive": False}
    srv._dispatch_once()
    assert counts["hello"] == 1 and counts["tick"] == 0, counts
    # (e) host_alive=True -> 1 hello, 1 tick!
    counts["hello"] = counts["tick"] = 0
    hello_mode["val"] = {"owner_pid": 1, "session_id": "s1", "host": "codex", "host_alive": True}
    srv._dispatch_once()
    assert counts["hello"] == 1 and counts["tick"] == 1, counts
finally:
    owner_mod.request = orig_req

# 1b. POST /api/agent/pause flushes pending owner cancel-completion events synchronously under _poll_lock
store4 = CanvasStore(repo)
ctx4 = read_context(repo)
exp4 = {k: ctx4[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
g4 = {
    "schema_version": 1, "title": "PauseFlush", "spec_ref": "docs/cascade/05b-s1.md",
    "source_tree_fingerprint": ctx4["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "A", "kind": "service", "x": 1, "y": 1, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
}
store4.write_graph("05b", "s1", g4, base_revision=0, base_document_hash="", expected_context=exp4, client_request_id="g4")
c4 = store4.add_comment(
    "05b", "s1", view="after", anchor_kind="node", anchor_id="n1", author_role="human", author_label="r",
    body="flush me", observed_graph_revision=1, base_revision=0, base_document_hash="",
    expected_context=exp4, client_request_id="c4", delivery_status="queued",
)
srv_p = CanvasServer(repo, port=0, auto_dispatch=False)
srv_p._event_pump_loop = lambda: None
pause_mode = {"connected": False}
def fake_pause_req(_r, payload, timeout=30.0):
    if not pause_mode["connected"]:
        return None
    op = payload.get("op")
    if op == "pause":
        return {"paused": True}
    if op == "events":
        return {
            "seq": 1, "epoch": "ep_p", "host": "codex", "active_batch_id": None,
            "events": [{"seq": 1, "kind": "turn_completed", "batch_id": "b_p", "turn_id": "t_p",
                        "status": "cancelled", "results": [{"message_id": c4["message_id"], "status": "cancelled"}]}],
        }
    return {"owner_pid": 1, "session_id": "s1", "host": "codex", "host_alive": True}
owner_mod.request = fake_pause_req
try:
    srv_p.start()
    threading.Thread(target=srv_p.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True).start()
    def post_pause():
        conn = http.client.HTTPConnection("127.0.0.1", srv_p.port, timeout=10)
        conn.request("POST", "/api/agent/pause", headers={"Authorization": f"Bearer {srv_p.bearer_token}"})
        resp = conn.getresponse(); body = resp.read(); conn.close()
        return resp.status, json.loads(body)
    assert post_pause()[0] == 409
    assert store4.read_feedback("05b", "s1")["threads"][0]["messages"][0]["delivery_status"] == "queued"
    pause_mode["connected"] = True
    assert post_pause()[0] == 200
    assert store4.read_feedback("05b", "s1")["threads"][0]["messages"][0]["delivery_status"] == "cancelled"
finally:
    owner_mod.request = orig_req
    srv_p.stopping.set()
    if srv_p.httpd:
        srv_p.httpd.shutdown()
    srv_p.shutdown()

# 2. t114 R9: TOCTOU-safe _stat_sig catching OSError + tracking inode/size/ctime
f_watch = repo / ".cascade/watch_test"
assert _stat_sig(f_watch) is None
f_watch.write_text("abcd", encoding="utf-8")
sig1 = _stat_sig(f_watch)
assert sig1 is not None and len(sig1) == 4, sig1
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

# 3. t113 R7: strict int line bounds (including 0 -> 1 clamping) & .env* blocking across all segments & uppercase
assert _parse_line_bound(None, 1) == 1 and _parse_line_bound(5, 1) == 5 and _parse_line_bound(0, 1) == 1
for bad in (True, False, 3.9, "5", float("inf")):
    try:
        _parse_line_bound(bad, 1)
        raise AssertionError(f"expected SourceRefError for {bad!r}")
    except SourceRefError:
        pass
(repo / ".envrc").write_text("SECRET=1\n", encoding="utf-8")
(repo / ".env_prod").write_text("SECRET=2\n", encoding="utf-8")
(repo / ".ENV_UPPER").write_text("SECRET=4\n", encoding="utf-8")
(repo / ".env").mkdir()
(repo / ".env/token.txt").write_text("SECRET=3\n", encoding="utf-8")
for bad_p in (".envrc", ".env_prod", ".ENV_UPPER", ".env/token.txt"):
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
t AC4 "$ok" "carryover hardening (t114 R5 full _dispatch_once matrix, t114 R9 TOCTOU _stat_sig, t113 R7 strict bounds & .env*) + USAGE.md §B30"

if [[ "$fail" -eq 0 ]]; then
  echo "T115 AC all PASS"
  exit 0
fi
echo "T115 AC FAILED"
exit 1
