#!/usr/bin/env bash
# Stage 10 Execute punch-list verification (FR-05, FR-10, FR-11, and doc anchor fixes).
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/s10-punch-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PYTHONPATH="$ROOT" python3 -B - "$ROOT" "$TMP" <<'PY'
import base64
import fcntl
import http.client
import json
import os
import struct
import subprocess
import sys
import threading
import zlib
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])

from canvas import capture as cap_mod
from canvas import evidence as ev_mod
from canvas import server as srv_mod
from canvas.store import CanvasStore, CorruptDocumentError, PayloadTooLargeError


def run_cli(*args: str, expect_rc: int = 0) -> dict:
    env = {**os.environ, "PYTHONPATH": str(ROOT)}
    p = subprocess.run([sys.executable, "-m", "canvas", *args], capture_output=True, text=True, env=env, timeout=20)
    assert p.returncode == expect_rc, f"{args} rc={p.returncode}\nout={p.stdout}\nerr={p.stderr}"
    return json.loads(p.stdout.strip()) if p.stdout.strip() else {}


def make_png(w: int, h: int) -> bytes:
    def ch(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return (b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + ch(b"IDAT", zlib.compress(b"\x00\xff\x00\x00")) + ch(b"IEND", b""))


# 1. FR-05: non-string fingerprints return "unknown" (never "stale")
live = {"repo_id": "r", "branch": "b", "hop": "EXECUTE", "stage": "05b", "slice": "s1",
        "head_sha": "a", "source_tree_fingerprint": "fp1"}
rec = {"schema_version": 1, "collector_version": "1", "status": "pass", "exit_code": 0,
       "worktree_before": "fp1", "worktree_after": "fp1", "changed_during_collection": False,
       "repo_id": "r", "branch": "b", "hop": "EXECUTE", "stage": "05b", "slice": "s1", "head_sha": "a"}
assert ev_mod.evaluate_receipt_freshness({**rec, "worktree_before": 123}, live) == "unknown"
assert ev_mod.evaluate_receipt_freshness({**rec, "worktree_after": ["fp1"]}, live) == "unknown"
assert ev_mod.evaluate_receipt_freshness(rec, {**live, "source_tree_fingerprint": 999}) == "unknown"

# 2. Docs: README.md and INTEGRATION.md §B30 anchor matches USAGE.md heading
anchor = "USAGE.md#b30-optional-connected-canvas-review-evidence-editing--capture-t111t116"
readme = (ROOT / "README.md").read_text(encoding="utf-8")
integ = (ROOT / "INTEGRATION.md").read_text(encoding="utf-8")
assert anchor in readme and anchor in integ
for tfile in ("t114_canvas_evidence.sh", "t115_canvas_editor.sh", "t116_canvas_capture.sh"):
    assert tfile in readme, f"README missing {tfile}"

# Prepare disposable git repo for FR-10 & FR-11 checks
repo = TMP / "repo"
repo.mkdir()
subprocess.run(["git", "init", "-q", "-b", "feature/canvas"], cwd=repo, check=True)
subprocess.run(["git", "config", "user.email", "s10@example.test"], cwd=repo, check=True)
subprocess.run(["git", "config", "user.name", "s10"], cwd=repo, check=True)
(repo / "docs" / "cascade").mkdir(parents=True)
(repo / "docs" / "cascade" / "hop-state.md").write_text(
    "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n", encoding="utf-8",
)
(repo / "app.py").write_text("x = 1\n", encoding="utf-8")
(repo / ".gitignore").write_text(".cascade/\n", encoding="utf-8")
subprocess.run(["git", "add", "."], cwd=repo, check=True)
subprocess.run(["git", "commit", "-q", "-m", "init"], cwd=repo, check=True)

store = CanvasStore(repo)
ctx = {k: store._live_context("05b", "s1", 0)[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
g = {
    "schema_version": 1, "title": "Punch", "spec_ref": "docs/cascade/05b-s1.md", "source_tree_fingerprint": "fp",
    "views": {
        "before": {"nodes": [{"id": "b1", "title": "B", "kind": "service", "x": 0, "y": 0, "description": "",
                              "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []},
        "after": {"nodes": [{"id": "n1", "title": "A", "kind": "service", "x": 0, "y": 0, "description": "",
                             "source_refs": [{"path": "app.py", "start_line": 1, "end_line": 1}],
                             "law_ids": [], "ac_ids": []}], "edges": []},
    },
}
g1 = store.write_graph("05b", "s1", g, base_revision=0, base_document_hash="", expected_context=ctx, client_request_id="g1")

# 3. FR-10: corrupt capture JSON raises CorruptDocumentError and returns HTTP 500 cleanly
cdir = cap_mod.captures_dir(repo)
cdir.mkdir(parents=True, exist_ok=True)
bad_cid = "cap_deadbeef00000001"
(cdir / f"{bad_cid}.json").write_text("{corrupt json", encoding="utf-8")
try:
    cap_mod.get_capture(repo, bad_cid)
    raise AssertionError("corrupt capture meta must raise CorruptDocumentError")
except CorruptDocumentError:
    pass

srv = srv_mod.CanvasServer(repo, port=0, auto_open=False, auto_dispatch=False)
info = srv.start()
th = threading.Thread(target=srv.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
th.start()
try:
    conn = http.client.HTTPConnection("127.0.0.1", int(info["port"]), timeout=10)
    conn.request("GET", f"/api/captures/{bad_cid}",
                 headers={"Host": f"127.0.0.1:{info['port']}", "Authorization": f"Bearer {srv.bearer_token}"})
    resp = conn.getresponse()
    assert resp.status == 500, resp.status
    conn.close()
finally:
    srv.stopping.set(); srv.httpd.shutdown(); th.join(timeout=3.0); srv.shutdown()

# 4. FR-11: PNG export cross-view capture_id refusal, invalid view, escaping output_path, missing --output
before_cap = cap_mod.create_capture(repo, stage="05b", slice_name="s1", view="before", browser_connected=True)
cap_mod.upload_capture(repo, before_cap["capture_id"], png_bytes=make_png(100, 80),
                       rendered_revision=1, rendered_hash=g1["document_hash"])
try:
    cap_mod.export_review(repo, fmt="png", view="after", capture_id=before_cap["capture_id"], include_stderr=False)
    raise AssertionError("cross-view capture_id export must fail")
except cap_mod.CaptureConflictError:
    pass
try:
    cap_mod.export_review(repo, fmt="png", view="sideways", include_stderr=False)
    raise AssertionError("invalid png view must fail")
except cap_mod.CaptureError:
    pass
run_cli("export", "--repo", str(repo), "--format", "png", "--view", "before", expect_rc=1)

# Escaping output_path inside capture metadata must fail
meta_p = cdir / f"{before_cap['capture_id']}.json"
meta_d = json.loads(meta_p.read_text(encoding="utf-8"))
outside_png = TMP / "outside.png"
outside_png.write_bytes(make_png(10, 10))
meta_d["output_path"] = str(outside_png)
meta_p.write_text(json.dumps(meta_d), encoding="utf-8")
try:
    cap_mod.export_review(repo, fmt="png", view="before", capture_id=before_cap["capture_id"], include_stderr=False)
    raise AssertionError("escaping output_path must fail")
except cap_mod.CaptureConflictError:
    pass

# FR-11: hostile dict key rejected on import
try:
    cap_mod._reject_hostile_strings({"<script>alert(1)</script>": "ok"})
    raise AssertionError("hostile dict key must be rejected")
except cap_mod.CaptureError:
    pass

# FR-11: _validate_source_refs rejects %2e, backslash, and end_line < start_line
for bad_ref in ({"path": "a/%2e%2e/b"}, {"path": "a\\b.py"}, {"path": "app.py", "start_line": 5, "end_line": 2}):
    g_bad = json.loads(json.dumps(g))
    g_bad["views"]["after"]["nodes"][0]["source_refs"] = [bad_ref]
    try:
        cap_mod._validate_source_refs(g_bad)
        raise AssertionError(f"bad source_ref must fail: {bad_ref}")
    except cap_mod.CaptureError:
        pass

# FR-11: import_review_docs rejects oversize fb_doc BEFORE writing graph.json (zero partial clobber!)
orig_g_hash = store.read_graph("05b", "s1")["document_hash"]
huge_threads = [{"id": f"t{i}", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
                 "state": "open", "messages": [{"id": f"m{i}", "body": "a" * 60000}]} for i in range(40)]
try:
    store.import_review_docs(
        "05b", "s1", graph={**g, "title": "ClobberAttempt"}, threads=huge_threads, acknowledgments=[],
        expected_context=ctx, base_graph_revision=1, base_graph_hash=orig_g_hash,
        base_feedback_revision=0, base_feedback_hash="",
    )
    raise AssertionError("oversize fb_doc must raise PayloadTooLargeError")
except PayloadTooLargeError:
    assert store.read_graph("05b", "s1")["document_hash"] == orig_g_hash, "graph.json was partially clobbered!"

# FR-11: cmd_import refuses when server.lock is held via flock even without server.json
ctx_f = TMP / "ctx.json"
run_cli("context", "--repo", str(repo), "--output", str(ctx_f), expect_rc=0)
exp_f = TMP / "exp.json"
run_cli("export", "--repo", str(repo), "--format", "json", "--output", str(exp_f), expect_rc=0)
lock_p = repo / ".cascade" / "canvas" / "server.lock"
lock_p.parent.mkdir(parents=True, exist_ok=True)
fh = open(lock_p, "a", encoding="utf-8")
fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
try:
    res = run_cli("import", "--repo", str(repo), "--file", str(exp_f), "--context", str(ctx_f), expect_rc=1)
    assert res.get("status") == 409, res
finally:
    fcntl.flock(fh, fcntl.LOCK_UN)
    fh.close()

print("STAGE10_PY_PUNCH_PASS")
PY

# Verify FR-05 evidence.js exit_code == null AND FR-10 export.js non-2xx upload / reload error / img.onload error
node - "$ROOT/canvas/public" <<'NODE'
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const pub = process.argv[2];
const evJs = fs.readFileSync(path.join(pub, 'evidence.js'), 'utf8');
const expJs = fs.readFileSync(path.join(pub, 'export.js'), 'utf8');

// Check evidence.js renders "no exit" when exit_code is omitted (undefined)
class N {
  constructor(t) { this.tag = t; this.children = []; this.className = ''; this._t = ''; }
  set textContent(v) { this._t = String(v); this.children = []; }
  get textContent() { return this.children.length ? this.children.map((c) => c.textContent).join(' ') : this._t; }
  appendChild(c) { this.children.push(c); }
  replaceChildren(...cs) { this.children = cs; }
}
const elEv = new N('div');
const c1 = {
  window: null,
  document: { getElementById: (id) => (id === 'inspector-evidence' ? elEv : null), createElement: (t) => new N(t) },
};
c1.window = c1;
vm.createContext(c1);
vm.runInContext(evJs, c1);
c1.window.CanvasEvidence.render({
  graph: null, view: 'after', selectedNodeId: null,
  evidence: {
    freshness: 'unknown', gate_evidence: { freshness: 'unknown', receipt: null },
    source_snapshot: { graph_fingerprint: '', matches_current_tree: false, refs: [] },
    collections: [{ id: 'ev1', kind: 'scorecard', status: 'error', freshness: 'unknown' }],
    mirrored_events: [],
  },
});
assert.ok(elEv.textContent.includes('no exit') && !elEv.textContent.includes('undefined'), elEv.textContent);

// Check export.js: non-2xx upload reports failure status; reload failure reports failed_reason; img.onload throw reports failed_reason
const statusEl = new N('div');
const posts = [];
let uploadStatus = 409;
let throwInCanvas = false;
let failReload = false;

class Img {
  set src(v) { if (this.onload) this.onload(); }
}
const c2 = {
  window: null,
  Image: Img,
  document: {
    getElementById: (id) => (id === 'export-status' ? statusEl : null),
    createElement: (t) => ({
      width: 0, height: 0,
      getContext: () => {
        if (throwInCanvas) throw new Error('tainted canvas');
        return { fillStyle: '', fillRect() {}, drawImage() {} };
      },
      toDataURL: () => 'data:image/png;base64,AAAA',
    }),
  },
  fetch: async (url, opts = {}) => {
    posts.push({ url, body: JSON.parse(opts.body) });
    return { ok: uploadStatus < 400, status: uploadStatus };
  },
};
c2.window = c2;
vm.createContext(c2);
vm.runInContext(expJs, c2);
const st = {
  view: 'after',
  context: { stage: '05b', slice: 's1' },
  evidence: { freshness: 'current' },
  graph: {
    title: 'T', context: { revision: 1 }, document_hash: 'h1',
    views: { after: { nodes: [{ id: 'n1', title: 'N', x: 0, y: 0 }], edges: [] } },
  },
};
c2.window.CanvasExport.init({
  getState: () => st,
  reload: async () => { if (failReload) throw new Error('reload failed'); },
});
await c2.window.CanvasExport.handleCaptureRequest({ capture_id: 'cap_1', view: 'after', revision: 1, document_hash: 'h1' });
assert.ok(statusEl.textContent.includes('409') && !statusEl.textContent.includes('Captured rev'), statusEl.textContent);

throwInCanvas = true;
uploadStatus = 200;
await c2.window.CanvasExport.handleCaptureRequest({ capture_id: 'cap_2', view: 'after', revision: 1, document_hash: 'h1' });
assert.ok(posts.at(-1).body.failed_reason.includes('tainted canvas'), JSON.stringify(posts.at(-1)));

throwInCanvas = false;
failReload = true;
await c2.window.CanvasExport.handleCaptureRequest({ capture_id: 'cap_3', view: 'after', revision: 99, document_hash: 'h99' });
assert.ok(posts.at(-1).body.failed_reason.includes('reload failed'), JSON.stringify(posts.at(-1)));

console.log('STAGE10_UI_PUNCH_PASS');
NODE

echo "STAGE10 PUNCH ALL PASS"
