#!/usr/bin/env bash
# Frozen acceptance oracle for t116-canvas-capture (C4: version-bound PNG capture, safe export/import & hardening).
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/t116-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PYTHONPATH="$ROOT" python3 -B - "$ROOT" "$TMP" <<'PY'
import base64
import http.client
import json
import os
import struct
import subprocess
import sys
import threading
import time
import zlib
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])

from canvas import capture as cap_mod
from canvas import evidence as ev_mod
from canvas import owner as owner_mod
from canvas import server as srv_mod
from canvas.store import CanvasStore, CorruptDocumentError


def run_cli(*args: str, expect_rc: int | None = 0) -> tuple[int, dict]:
    env = dict(os.environ)
    env["PYTHONPATH"] = str(ROOT)
    proc = subprocess.run(
        [sys.executable, "-m", "canvas", *args],
        capture_output=True, text=True, env=env, timeout=30,
    )
    if expect_rc is not None:
        assert proc.returncode == expect_rc, (
            f"CLI {args} expected rc={expect_rc}, got {proc.returncode}\n"
            f"stdout={proc.stdout}\nstderr={proc.stderr}"
        )
    data = json.loads(proc.stdout.strip()) if proc.stdout.strip() else {}
    return proc.returncode, data


def _png_chunk(ctype: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)


def make_png(w: int, h: int, *, extra_chunks: list[tuple[bytes, bytes]] | None = None,
             include_idat: bool = True, interlace: int = 0) -> bytes:
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, interlace)
    parts = [b"\x89PNG\r\n\x1a\n", _png_chunk(b"IHDR", ihdr)]
    for ct, cd in (extra_chunks or []):
        parts.append(_png_chunk(ct, cd))
    if include_idat:
        parts.append(_png_chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00")))
    parts.append(_png_chunk(b"IEND", b""))
    return b"".join(parts)


def mkrepo(name: str) -> Path:
    repo = TMP / name
    repo.mkdir(parents=True)
    subprocess.run(["git", "init", "-q", "-b", "feature/canvas"], cwd=repo, check=True)
    subprocess.run(["git", "config", "user.email", "t116@example.test"], cwd=repo, check=True)
    subprocess.run(["git", "config", "user.name", "t116"], cwd=repo, check=True)
    (repo / "docs" / "cascade").mkdir(parents=True)
    (repo / "docs" / "cascade" / "hop-state.md").write_text(
        "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n", encoding="utf-8",
    )
    (repo / "docs" / "cascade" / "05b-s1.md").write_text(
        "# Spec s1\n\n```mermaid\nflowchart TD\n  A --> B\n```\n", encoding="utf-8",
    )
    (repo / "tests" / "lib").mkdir(parents=True)
    (repo / "tests" / "lib" / "cascade.sh").write_text(
        "cascade_worktree_sha() { printf 'fp_static_123\\n'; }\n", encoding="utf-8",
    )
    (repo / "app.py").write_text("def handle():\n    return 42\n", encoding="utf-8")
    (repo / ".gitignore").write_text(".cascade/\n", encoding="utf-8")
    subprocess.run(["git", "add", "."], cwd=repo, check=True)
    subprocess.run(["git", "commit", "-q", "-m", "init"], cwd=repo, check=True)
    return repo


def start_bg_server(repo: Path, *, before_start=None):
    srv = srv_mod.CanvasServer(repo, port=0, auto_open=False, auto_dispatch=False)
    if before_start is not None:
        before_start(srv)
    info = srv.start()
    th = threading.Thread(target=srv.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
    th.start()

    def stop():
        srv.stopping.set()
        srv.httpd.shutdown()
        th.join(timeout=3.0)
        srv.shutdown()

    return srv, int(info["port"]), srv.bearer_token, stop


def http_req(port: int, method: str, path: str, token: str | None, body=None,
             extra_headers: dict | None = None) -> tuple[int, dict, bytes, dict]:
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
    headers = {"Host": f"127.0.0.1:{port}"}
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    if extra_headers:
        headers.update(extra_headers)
    raw = None
    if body is not None:
        raw = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    conn.request(method, path, body=raw, headers=headers)
    resp = conn.getresponse()
    raw_out = resp.read()
    hdrs = {k.lower(): v for k, v in resp.getheaders()}
    conn.close()
    try:
        parsed = json.loads(raw_out.decode("utf-8"))
    except ValueError:
        parsed = {}
    return resp.status, parsed, raw_out, hdrs


def sample_graph(title="Capture Demo", desc="API service", edge_label="writes", extra_node=False) -> dict:
    nodes = [
        {"id": "n1", "title": "Gateway", "kind": "service", "x": 80, "y": 100,
         "description": desc, "source_refs": [{"path": "app.py", "start_line": 1, "end_line": 2}],
         "law_ids": ["D1"], "ac_ids": ["AC-10"]},
        {"id": "n2", "title": "Store", "kind": "store", "x": 360, "y": 100,
         "description": "Canonical JSON", "source_refs": [], "law_ids": [], "ac_ids": ["AC-11"]},
    ]
    if extra_node:
        nodes.append({"id": "n3", "title": "Audit", "kind": "queue", "x": 620, "y": 100,
                      "description": "Audit log", "source_refs": [], "law_ids": [], "ac_ids": []})
    return {
        "schema_version": 1, "title": title, "spec_ref": "docs/cascade/05b-s1.md",
        "source_tree_fingerprint": "fp_static_123",
        "views": {
            "before": {
                "nodes": [{"id": "b1", "title": "Old", "kind": "service", "x": 60, "y": 80,
                           "description": "legacy", "source_refs": [], "law_ids": [], "ac_ids": []}],
                "edges": [],
            },
            "after": {
                "nodes": nodes,
                "edges": [{"id": "e1", "from": "n1", "to": "n2", "label": edge_label, "delivery": "direct"}],
            },
        },
    }


def open_sse_collector(port: int, token: str):
    events: list[tuple[str, dict]] = []
    ready_ev = threading.Event()
    stop_ev = threading.Event()
    conn_box = []

    def worker():
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
        conn_box.append(conn)
        conn.request("GET", "/api/events", headers={"Host": f"127.0.0.1:{port}", "Authorization": f"Bearer {token}"})
        resp = conn.getresponse()
        assert resp.status == 200
        ev_name = ""
        while not stop_ev.is_set():
            line = resp.fp.readline()
            if not line:
                break
            text = line.decode("utf-8", errors="replace").strip()
            if text.startswith("event:"):
                ev_name = text.split(":", 1)[1].strip()
                if ev_name == "connected":
                    ready_ev.set()
            elif text.startswith("data:"):
                try:
                    events.append((ev_name, json.loads(text.split(":", 1)[1].strip())))
                except ValueError:
                    pass

    t = threading.Thread(target=worker, daemon=True)
    t.start()
    assert ready_ev.wait(timeout=5.0), "SSE client did not connect"

    def close():
        stop_ev.set()
        if conn_box:
            try:
                conn_box[0].close()
            except Exception:
                pass
        t.join(timeout=2.0)

    return events, close


# =========================================================================
# AC1: Version-bound PNG capture lifecycle, strict PNG validation, auth, 409, timeout, visual inspection
# =========================================================================
repo = mkrepo("ac1_repo")

# Offline CLI capture with no server running MUST fail unavailable without launching anything
_, off_res = run_cli("capture", "--repo", str(repo), expect_rc=1)
assert off_res.get("status") == "unavailable" and "error" in off_res, off_res

# Direct PNG byte validation oversize check (413)
try:
    cap_mod.validate_png_bytes(b"\x89PNG\r\n\x1a\n" + b"0" * (cap_mod.MAX_PNG_BYTES + 1))
    raise AssertionError("oversize PNG bytes must fail")
except cap_mod.CaptureTooLargeError as exc:
    assert exc.status_code == 413

srv, port, token, stop_srv = start_bg_server(repo)
try:
    # Auth, Origin, and query override guards on /api/captures and /api/export
    assert http_req(port, "POST", "/api/captures", None, {"view": "after"})[0] == 401
    assert http_req(port, "GET", "/api/export?format=json", None)[0] == 401
    assert http_req(port, "POST", "/api/captures", token, {"view": "after"},
                    extra_headers={"Origin": "https://evil.example"})[0] == 403
    assert http_req(port, "GET", "/api/export?format=json&repo=/etc", token)[0] == 403
    assert http_req(port, "GET", "/api/export?format=json&path=/etc/passwd", token)[0] == 403

    # Missing graph -> 404 on capture and export
    assert http_req(port, "POST", "/api/captures", token, {"view": "after"})[0] == 404
    assert http_req(port, "GET", "/api/export?format=json", token)[0] == 404

    # Publish rev 1 graph
    st, ctx, _, _ = http_req(port, "GET", "/api/context", token)
    assert st == 200
    exp_ctx = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
    st, g1, _, _ = http_req(port, "PUT", "/api/graph", token, {
        "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
        "client_request_id": "pub-1", "graph": sample_graph(),
    })
    assert st == 200 and g1["revision"] == 1, (st, g1)
    h1 = g1["document_hash"]

    # Validation errors on POST /api/captures
    for bad_body in (
        {"bogus": 1},
        {"view": "sideways"},
        {"timeout_seconds": 0},
        {"timeout_seconds": 20.0},
        {"timeout_seconds": True},
        {"revision": "1"},
        {"revision": True},
        {"document_hash": 123},
    ):
        st, d, _, _ = http_req(port, "POST", "/api/captures", token, bad_body)
        assert st == 400, (bad_body, st, d)

    # Wrong revision / wrong document_hash -> 409
    assert http_req(port, "POST", "/api/captures", token, {"revision": 99})[0] == 409
    assert http_req(port, "POST", "/api/captures", token, {"document_hash": "wronghash"})[0] == 409

    # Zero connected browsers -> 503 unavailable, persisted metadata says unavailable
    st, u_rec, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after", "revision": 1, "document_hash": h1})
    assert st == 503 and u_rec["status"] == "unavailable" and u_rec["output_path"] is None, (st, u_rec)
    st, u_get, _, _ = http_req(port, "GET", f"/api/captures/{u_rec['capture_id']}", token)
    assert st == 200 and u_get["status"] == "unavailable" and u_get["evidence_fingerprint"] == "fp_static_123", (st, u_get)

    # Invalid / missing capture IDs on GET and POST upload
    assert http_req(port, "GET", "/api/captures/bad-id", token)[0] == 400
    assert http_req(port, "GET", "/api/captures/cap_0000000000000000", token)[0] == 404
    assert http_req(port, "POST", "/api/captures/bad-id/upload", token, {"failed_reason": "x"})[0] == 400
    assert http_req(port, "POST", "/api/captures/cap_0000000000000000/upload", token, {"failed_reason": "x"})[0] == 404

    # Connect SSE browser client -> POST /api/captures returns 202 pending + SSE capture_requested
    sse_events, close_sse = open_sse_collector(port, token)
    try:
        st, p_rec, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after", "revision": 1, "document_hash": h1})
        assert st == 202 and p_rec["status"] == "pending" and p_rec["revision"] == 1 and p_rec["document_hash"] == h1
        assert p_rec["evidence_fingerprint"] == "fp_static_123"
        cap_id = p_rec["capture_id"]

        deadline = time.time() + 3.0
        while time.time() < deadline and not any(k == "capture_requested" and v.get("capture_id") == cap_id for k, v in sse_events):
            time.sleep(0.02)
        req_ev = [v for k, v in sse_events if k == "capture_requested" and v.get("capture_id") == cap_id]
        assert len(req_ev) == 1 and req_ev[0]["document_hash"] == h1 and req_ev[0]["revision"] == 1, sse_events

        # Strict PNG validation rejects bad headers, CRCs, interlace, missing IDAT, forbidden tEXt, trailing polyglot bytes, oversize dims
        good_png = make_png(1440, 900)
        bad_crc = bytearray(good_png)
        bad_crc[29] ^= 0xFF
        bad_ihdr_type = bytearray(good_png)
        bad_ihdr_type[12:16] = b"XXXX"
        text_chunk_png = make_png(1440, 900, extra_chunks=[(b"tEXt", b"Comment\x00<script>alert(1)</script>")])
        no_idat_png = make_png(1440, 900, include_idat=False)
        bad_interlace_png = make_png(1440, 900, interlace=9)
        polyglot_png = good_png + b"<script>trailing</script>"
        bad_uploads = [
            {"unknown_key": 1},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": "!!!not-base64!!!"},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(b"NOT_PNG_BYTES_AT_ALL_0000000000000").decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(bytes(bad_crc)).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(bytes(bad_ihdr_type)).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(text_chunk_png).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(no_idat_png).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(bad_interlace_png).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(polyglot_png).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(make_png(0, 100)).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(make_png(4097, 100)).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(make_png(100, 4097)).decode()},
            {"rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(good_png[:-4]).decode()},
            {"rendered_revision": "1", "rendered_hash": h1, "png_base64": base64.b64encode(good_png).decode()},
        ]
        for bu in bad_uploads:
            st, d, _, _ = http_req(port, "POST", f"/api/captures/{cap_id}/upload", token, bu)
            assert st == 400, (bu, st, d)
        assert http_req(port, "GET", f"/api/captures/{cap_id}", token)[1]["status"] == "pending"

        # Valid 1440x900 PNG upload -> 200 ready
        st, r_rec, _, _ = http_req(port, "POST", f"/api/captures/{cap_id}/upload", token, {
            "rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(good_png).decode(),
        })
        assert st == 200 and r_rec["status"] == "ready" and r_rec["width"] == 1440 and r_rec["height"] == 900, (st, r_rec)
        png_path = Path(r_rec["output_path"])
        assert png_path.is_file() and ".cascade/canvas/captures/" in str(png_path)
        assert cap_mod.validate_png_bytes(png_path.read_bytes()) == (1440, 900)

        # Duplicate upload after ready -> 409
        assert http_req(port, "POST", f"/api/captures/{cap_id}/upload", token, {
            "rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(good_png).decode(),
        })[0] == 409

        # Honest visual inspection metadata:
        # - text-only (--host-image-tool none) -> unavailable
        _, vi_none = run_cli("capture", "--repo", str(repo), "--inspect", cap_id, "--host-image-tool", "none", expect_rc=0)
        assert vi_none["visual_inspection"]["status"] == "unavailable"
        assert vi_none["visual_inspection"]["host_image_tool"] is None
        assert vi_none["visual_inspection"]["bdd_acceptance"] is False
        assert "visual inspection not claimed" in vi_none["visual_inspection"]["notes"]

        # - real image tool with EMPTY notes MUST fail (exit 1)
        run_cli("capture", "--repo", str(repo), "--inspect", cap_id, "--host-image-tool", "read_image", expect_rc=1)

        # - real image tool WITH findings notes on live-matching ready PNG -> inspected (bdd_acceptance: False)
        _, vi_ok = run_cli("capture", "--repo", str(repo), "--inspect", cap_id,
                           "--host-image-tool", "read_image", "--notes", "Layout readable at 1440x900", expect_rc=0)
        assert vi_ok["visual_inspection"]["status"] == "inspected"
        assert vi_ok["visual_inspection"]["host_image_tool"] == "read_image"
        assert vi_ok["visual_inspection"]["bdd_acceptance"] is False

        # Mismatched rendered_revision on upload -> 409 and capture transitions to failed
        st, p_mis, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after"})
        assert st == 202
        assert http_req(port, "POST", f"/api/captures/{p_mis['capture_id']}/upload", token, {
            "rendered_revision": 99, "rendered_hash": h1, "png_base64": base64.b64encode(good_png).decode(),
        })[0] == 409
        assert http_req(port, "GET", f"/api/captures/{p_mis['capture_id']}", token)[1]["status"] == "failed"

        # Inspecting a failed capture MUST fail nonzero
        run_cli("capture", "--repo", str(repo), "--inspect", p_mis["capture_id"],
                "--host-image-tool", "read_image", "--notes", "n/a", expect_rc=1)

        # Explicit failed_reason upload -> 200 failed
        st, p_fail, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after"})
        assert st == 202
        st, f_rec, _, _ = http_req(port, "POST", f"/api/captures/{p_fail['capture_id']}/upload", token, {
            "failed_reason": "browser canvas blocked",
        })
        assert st == 200 and f_rec["status"] == "failed" and f_rec["error"] == "browser canvas blocked"

        # Timeout expiry -> GET transitions pending to failed, late upload returns 409
        st, p_to, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after", "timeout_seconds": 0.15})
        assert st == 202
        time.sleep(0.22)
        st, to_get, _, _ = http_req(port, "GET", f"/api/captures/{p_to['capture_id']}", token)
        assert st == 200 and to_get["status"] == "failed" and "timed out" in (to_get["error"] or ""), to_get
        assert http_req(port, "POST", f"/api/captures/{p_to['capture_id']}/upload", token, {
            "rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(good_png).decode(),
        })[0] == 409

        # CLI --no-wait returns pending immediately; CLI --view before + --text-only completes via responder
        _, nw_rec = run_cli("capture", "--repo", str(repo), "--view", "before", "--no-wait", expect_rc=0)
        assert nw_rec["status"] == "pending" and nw_rec["view"] == "before"

        seen_before = len(sse_events)

        def auto_responder():
            dl = time.time() + 5.0
            while time.time() < dl:
                for k, v in sse_events[seen_before:]:
                    if k == "capture_requested":
                        http_req(port, "POST", f"/api/captures/{v['capture_id']}/upload", token, {
                            "rendered_revision": v["revision"], "rendered_hash": v["document_hash"],
                            "png_base64": base64.b64encode(good_png).decode(),
                        })
                        return
                time.sleep(0.02)

        rt = threading.Thread(target=auto_responder, daemon=True)
        rt.start()
        _, cli_cap = run_cli("capture", "--repo", str(repo), "--view", "before", "--revision", "1",
                             "--hash", h1, "--timeout", "5", "--text-only", expect_rc=0)
        rt.join(timeout=3.0)
        assert cli_cap["status"] == "ready" and cli_cap["view"] == "before" and cli_cap["revision"] == 1
        assert cli_cap["visual_inspection"]["status"] == "unavailable"

        # Mid-render graph mutation -> upload returns 409 & capture marked failed; inspecting stale cap_id fails!
        st, p_mut, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after"})
        assert st == 202
        st, g2, _, _ = http_req(port, "PUT", "/api/graph", token, {
            "base_revision": 1, "base_document_hash": h1, "expected_context": exp_ctx,
            "client_request_id": "pub-2", "graph": sample_graph(extra_node=True),
        })
        assert st == 200 and g2["revision"] == 2
        assert http_req(port, "POST", f"/api/captures/{p_mut['capture_id']}/upload", token, {
            "rendered_revision": 1, "rendered_hash": h1, "png_base64": base64.b64encode(good_png).decode(),
        })[0] == 409
        mut_rec = http_req(port, "GET", f"/api/captures/{p_mut['capture_id']}", token)[1]
        assert mut_rec["status"] == "failed" and "mutated" in (mut_rec["error"] or ""), mut_rec
        run_cli("capture", "--repo", str(repo), "--inspect", cap_id,
                "--host-image-tool", "read_image", "--notes", "stale check", expect_rc=1)
    finally:
        close_sse()

    # =====================================================================
    # AC2: Scrubbed JSON/Markdown/SVG/PNG export & read-only GET /api/export
    # =====================================================================
    # Establish an active browser session cookie to prove GET /api/export scrubs active session cookies too
    st, _, _, set_hdrs = http_req(
        port, "POST", "/api/session", None, {"launch_secret": srv.launch_secret},
        extra_headers={"Origin": f"http://127.0.0.1:{port}"},
    )
    assert st == 200
    active_cookie_val = set_hdrs["set-cookie"].split("bdd_canvas_session=", 1)[1].split(";", 1)[0]

    hostile_desc = (
        f"Keep online=true once=1. Leak {token} and {srv.launch_secret} and {active_cookie_val} "
        f"Bearer fakeSuperSecret12345 bdd_canvas_session=sessSecret999 launch=launchSecret888 "
        f"{repo} /Users/alice/private/key.pem /etc/hosts /tmp/leaked_file.txt "
        f"<script>alert(1)</script><iframe src='x'></iframe><object data='x'></object>"
        f"<img src=x onerror=alert(2)> javascript:evil() data:image/svg+xml,<svg/> "
        f"![remote](https://evil.example/a.png)"
    )
    st, g3, _, _ = http_req(port, "PUT", "/api/graph", token, {
        "base_revision": 2, "base_document_hash": g2["document_hash"], "expected_context": exp_ctx,
        "client_request_id": "pub-3", "graph": sample_graph(desc=hostile_desc, edge_label="calls <script>bad()</script>"),
    })
    assert st == 200 and g3["revision"] == 3
    h3 = g3["document_hash"]

    st, _, _, _ = http_req(port, "POST", "/api/feedback", token, {
        "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
        "client_request_id": "c-1", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
        "author_role": "human", "author_label": "rev", "observed_graph_revision": 3,
        "body": f"Check {repo}/app.py Bearer topSecretToken999 <script>x()</script>",
    })
    assert st == 201

    # Add evidence receipt with stderr to verify default stderr exclusion
    ev_dir = repo / ".cascade" / "canvas" / "evidence"
    ev_dir.mkdir(parents=True, exist_ok=True)
    (ev_dir / "ev_100_a.json").write_text(json.dumps({
        "schema_version": 1, "id": "ev_100_a", "kind": "scorecard", "collector_version": "1",
        "command": ["bash", f"{repo}/tests/scorecard.sh"],
        "repo_id": exp_ctx["repo_id"], "branch": "feature/canvas", "hop": "EXECUTE", "stage": "05b", "slice": "s1",
        "head_sha": ctx["head_sha"], "worktree_before": "fp_static_123", "worktree_after": "fp_static_123",
        "changed_during_collection": False, "exit_code": 1, "status": "fail",
        "stdout": "SCORECARD fail", "stderr": f"SECRET_STDERR_LINE {repo}/secret",
        "truncated": False, "collected_at": "2026-12-07T00:00:00Z", "collected_at_ns": 100,
    }), encoding="utf-8")

    # GET /export.js serves static JS with restrictive CSP
    st, _, exp_js_raw, hdrs = http_req(port, "GET", "/export.js", token)
    assert st == 200 and b"CanvasExport" in exp_js_raw and "content-security-policy" in hdrs

    # GET /api/export rejects invalid format, png, and invalid view
    assert http_req(port, "GET", "/api/export?format=bad", token)[0] == 400
    assert http_req(port, "GET", "/api/export?format=png", token)[0] == 400
    assert http_req(port, "GET", "/api/export?format=svg&view=sideways", token)[0] == 400

    forbidden = [
        token, srv.launch_secret, active_cookie_val, "fakeSuperSecret12345", "topSecretToken999",
        "sessSecret999", "launchSecret888", str(repo), "/Users/alice/private/key.pem", "/etc/hosts",
        "/tmp/leaked_file.txt", "<script", "<iframe", "<object", "onerror=", "javascript:",
        "data:image/svg+xml", "https://evil.example/a.png", "SECRET_STDERR_LINE",
    ]
    for fmt, want_ct in (("json", "application/json"), ("md", "text/markdown"), ("svg", "image/svg+xml")):
        st, _, raw_body, hdrs = http_req(port, "GET", f"/api/export?format={fmt}&view=after", token)
        assert st == 200 and want_ct in hdrs.get("content-type", ""), (fmt, st, hdrs)
        txt = raw_body.decode("utf-8")
        for bad in forbidden:
            assert bad not in txt, f"GET /api/export?format={fmt} leaked {bad!r}"
        if fmt == "json":
            jb = json.loads(txt)
            assert jb["provenance"]["graph_revision"] == 3 and jb["provenance"]["graph_document_hash"] == h3
            assert jb["provenance"]["bdd_acceptance"] is False
            assert "online=true" in jb["graph"]["views"]["after"]["nodes"][0]["description"]
        elif fmt == "md":
            assert "**Gateway**" in txt and "`n1`" in txt and "bdd_acceptance: false" in txt
        elif fmt == "svg":
            assert txt.startswith("<svg ") and "s1" in txt and "rev 3" in txt and "<foreignObject" not in txt

    # CLI export for json (default & --include-stderr), md, svg
    out_json = TMP / "out.json"
    out_md = TMP / "out.md"
    out_svg = TMP / "out.svg"
    run_cli("export", "--repo", str(repo), "--format", "json", "--output", str(out_json), expect_rc=0)
    run_cli("export", "--repo", str(repo), "--format", "md", "--output", str(out_md), expect_rc=0)
    run_cli("export", "--repo", str(repo), "--format", "svg", "--view", "after", "--output", str(out_svg), expect_rc=0)
    for p in (out_json, out_md, out_svg):
        txt = p.read_text(encoding="utf-8")
        for bad in forbidden:
            if bad == active_cookie_val:
                continue  # in-memory cookie lives in CanvasServer; active_cookie_val verified on GET /api/export above
            assert bad not in txt, f"CLI export {p.name} leaked {bad!r}"

    out_json_err = TMP / "out_err.json"
    run_cli("export", "--repo", str(repo), "--format", "json", "--include-stderr", "--output", str(out_json_err), expect_rc=0)
    err_txt = out_json_err.read_text(encoding="utf-8")
    assert "SECRET_STDERR_LINE" in err_txt and str(repo) not in err_txt

    # CLI export PNG fails when no ready capture matches rev 3 (stale rev 1 capture refused!)
    out_png = TMP / "out.png"
    run_cli("export", "--repo", str(repo), "--format", "png", "--output", str(out_png), expect_rc=1)

    # Create fresh rev 3 ready capture and export PNG successfully
    sse2, close_sse2 = open_sse_collector(port, token)
    try:
        st, p3, _, _ = http_req(port, "POST", "/api/captures", token, {"view": "after", "revision": 3, "document_hash": h3})
        assert st == 202
        st, _, _, _ = http_req(port, "POST", f"/api/captures/{p3['capture_id']}/upload", token, {
            "rendered_revision": 3, "rendered_hash": h3, "png_base64": base64.b64encode(make_png(1440, 900)).decode(),
        })
        assert st == 200
    finally:
        close_sse2()
    _, png_res = run_cli("export", "--repo", str(repo), "--format", "png", "--output", str(out_png), expect_rc=0)
    assert png_res["format"] == "png" and png_res["revision"] == 3 and png_res["document_hash"] == h3
    assert cap_mod.validate_png_bytes(out_png.read_bytes()) == (1440, 900)

    # Active running server MUST refuse direct-to-disk CLI canvas import (409)
    ctx_ac1 = TMP / "ctx_ac1.json"
    run_cli("context", "--repo", str(repo), "--output", str(ctx_ac1), expect_rc=0)
    _, busy_imp = run_cli("import", "--repo", str(repo), "--file", str(out_json), "--context", str(ctx_ac1), expect_rc=1)
    assert busy_imp.get("status") == 409, busy_imp
finally:
    stop_srv()


# =========================================================================
# AC3: Context-bound schema-validated JSON round-trip import, queue neutralization & hostile rejection
# =========================================================================
repo3 = mkrepo("ac3_repo")
store3 = CanvasStore(repo3)
ctx3 = {
    "repo_id": store3._live_context("05b", "s1", 0)["repo_id"],
    "branch": "feature/canvas", "hop": "EXECUTE", "stage": "05b", "slice": "s1",
}
g_orig = sample_graph(title="Roundtrip Graph", desc="Clean component", edge_label="sends", extra_node=True)
r1 = store3.write_graph("05b", "s1", g_orig, base_revision=0, base_document_hash="",
                        expected_context=ctx3, client_request_id="rt-g1")
# Open queued human message (MUST be neutralized on import!), answered+resolved thread, acknowledgment, and orphaned thread
c_open = store3.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="n1",
                            author_role="human", author_label="alice", body="Why gateway?",
                            observed_graph_revision=1, base_revision=0, base_document_hash="",
                            expected_context=ctx3, client_request_id="rt-c1", delivery_status="queued")
c_res = store3.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="n2",
                           author_role="human", author_label="alice", body="Store atomic?",
                           observed_graph_revision=1, base_revision=1, base_document_hash=c_open["document_hash"],
                           expected_context=ctx3, client_request_id="rt-c2")
c_rep = store3.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="n2",
                           author_role="agent", author_label="codex", body="Yes, fsync + replace.",
                           observed_graph_revision=1, base_revision=2, base_document_hash=c_res["document_hash"],
                           expected_context=ctx3, client_request_id="rt-c3", thread_id=c_res["thread_id"],
                           delivery_status="answered")
c_ack = store3.add_acknowledgment("05b", "s1", agent_label="codex", feedback_revision=3,
                                  feedback_hash=c_rep["document_hash"], message_ids=[c_open["message_id"]],
                                  base_revision=3, base_document_hash=c_rep["document_hash"],
                                  expected_context=ctx3, client_request_id="rt-ack")
c_done = store3.set_thread_state("05b", "s1", action="resolve", thread_id=c_res["thread_id"],
                                 author_role="human", author_label="alice", base_revision=4,
                                 base_document_hash=c_ack["document_hash"], expected_context=ctx3,
                                 client_request_id="rt-c4")
c_orph = store3.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="n3",
                            author_role="human", author_label="alice", body="Audit thread",
                            observed_graph_revision=1, base_revision=5, base_document_hash=c_done["document_hash"],
                            expected_context=ctx3, client_request_id="rt-c5")
store3.write_graph("05b", "s1", sample_graph(title="Roundtrip Graph", desc="Clean component", edge_label="sends", extra_node=False),
                   base_revision=1, base_document_hash=r1["document_hash"], expected_context=ctx3, client_request_id="rt-g2")

rt_file = TMP / "roundtrip.json"
run_cli("export", "--repo", str(repo3), "--format", "json", "--stage", "05b", "--slice", "s1", "--output", str(rt_file), expect_rc=0)

# Switch active slice to s2, capture s2 context, and import with --context
(repo3 / "docs" / "cascade" / "hop-state.md").write_text(
    "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s2\n", encoding="utf-8",
)
ctx_s2_file = TMP / "ctx_s2.json"
run_cli("context", "--repo", str(repo3), "--stage", "05b", "--slice", "s2", "--output", str(ctx_s2_file), expect_rc=0)

_, imp_res = run_cli("import", "--repo", str(repo3), "--file", str(rt_file), "--context", str(ctx_s2_file),
                     "--stage", "05b", "--slice", "s2", expect_rc=0)
assert imp_res["imported"] is True and imp_res["bdd_acceptance"] is False
assert imp_res["reconciliation"]["status"] == "human_proposed"

g_s1 = store3.read_graph("05b", "s1")
g_s2 = store3.read_graph("05b", "s2")
fb_s1 = store3.read_feedback("05b", "s1")
fb_s2 = store3.read_feedback("05b", "s2")
assert [n["id"] for n in g_s2["views"]["after"]["nodes"]] == [n["id"] for n in g_s1["views"]["after"]["nodes"]]
assert g_s2["views"]["after"]["nodes"][0]["source_refs"] == [{"path": "app.py", "start_line": 1, "end_line": 2}]
assert [e["id"] for e in g_s2["views"]["after"]["edges"]] == [e["id"] for e in g_s1["views"]["after"]["edges"]]
assert len(fb_s2["threads"]) == len(fb_s1["threads"]) == 3
assert len(fb_s2["acknowledgments"]) == 1 and fb_s2["acknowledgments"][0]["agent_label"] == "codex"
# Verify delivery_status="queued" was neutralized to "imported" so no unsolicited agent turn can fire
assert fb_s2["threads"][0]["messages"][0]["delivery_status"] == "imported", fb_s2["threads"][0]["messages"][0]
for t1, t2 in zip(fb_s1["threads"], fb_s2["threads"]):
    assert (t2["id"], t2["view"], t2["anchor_kind"], t2["anchor_id"], t2["state"], t2["orphaned"]) == (
        t1["id"], t1["view"], t1["anchor_kind"], t1["anchor_id"], t1["state"], t1["orphaned"]
    )
    assert [(m["id"], m["author_role"], m["body"]) for m in t2["messages"]] == [
        (m["id"], m["author_role"], m["body"]) for m in t1["messages"]
    ]

# Stale --context (reusing pre-import ctx_s2_file) MUST fail 409 without clobbering either file
orig_g_hash = g_s2["document_hash"]
orig_fb_hash = fb_s2["document_hash"]
_, stale_res = run_cli("import", "--repo", str(repo3), "--file", str(rt_file), "--context", str(ctx_s2_file),
                       "--stage", "05b", "--slice", "s2", expect_rc=1)
assert stale_res.get("status") == 409, stale_res
assert store3.read_graph("05b", "s2")["document_hash"] == orig_g_hash
assert store3.read_feedback("05b", "s2")["document_hash"] == orig_fb_hash

# Refresh s2 context and test hostile / schema-invalid bundles (MUST NOT clobber graph.json OR feedback.json!)
ctx_s2_fresh = TMP / "ctx_s2_fresh.json"
run_cli("context", "--repo", str(repo3), "--stage", "05b", "--slice", "s2", "--output", str(ctx_s2_fresh), expect_rc=0)
good_bundle = json.loads(rt_file.read_text(encoding="utf-8"))


def check_bad_import(name: str, raw: bytes):
    p = TMP / f"bad_{name}.json"
    p.write_bytes(raw)
    run_cli("import", "--repo", str(repo3), "--file", str(p), "--context", str(ctx_s2_fresh),
            "--stage", "05b", "--slice", "s2", expect_rc=1)
    assert store3.read_graph("05b", "s2")["document_hash"] == orig_g_hash, f"{name} clobbered s2 graph"
    assert store3.read_feedback("05b", "s2")["document_hash"] == orig_fb_hash, f"{name} clobbered s2 feedback"


check_bad_import("malformed", b"{not valid json")
check_bad_import("nan", b'{"export_schema_version": 1, "x": NaN}')
check_bad_import("ver2", json.dumps({**good_bundle, "export_schema_version": 2}).encode())
check_bad_import("ver_bool", json.dumps({**good_bundle, "export_schema_version": True}).encode())
check_bad_import("extra_key", json.dumps({**good_bundle, "unexpected_root": 1}).encode())

bad_dup_node = json.loads(json.dumps(good_bundle))
bad_dup_node["graph"]["views"]["after"]["nodes"].append(bad_dup_node["graph"]["views"]["after"]["nodes"][0])
check_bad_import("dup_node", json.dumps(bad_dup_node).encode())

bad_dangling = json.loads(json.dumps(good_bundle))
bad_dangling["graph"]["views"]["after"]["edges"][0]["to"] = "missing_node"
check_bad_import("dangling_edge", json.dumps(bad_dangling).encode())

bad_ref = json.loads(json.dumps(good_bundle))
bad_ref["graph"]["views"]["after"]["nodes"][0]["source_refs"] = [{"path": "../.env"}]
check_bad_import("bad_source_ref", json.dumps(bad_ref).encode())

bad_dup_th = json.loads(json.dumps(good_bundle))
bad_dup_th["feedback"]["threads"].append(bad_dup_th["feedback"]["threads"][0])
check_bad_import("dup_thread", json.dumps(bad_dup_th).encode())

bad_dup_msg = json.loads(json.dumps(good_bundle))
bad_dup_msg["feedback"]["threads"][0]["messages"].append(bad_dup_msg["feedback"]["threads"][0]["messages"][0])
check_bad_import("dup_msg", json.dumps(bad_dup_msg).encode())

bad_state = json.loads(json.dumps(good_bundle))
bad_state["feedback"]["threads"][0]["state"] = "approved"
check_bad_import("bad_state", json.dumps(bad_state).encode())

bad_dstat = json.loads(json.dumps(good_bundle))
bad_dstat["feedback"]["threads"][0]["messages"][0]["delivery_status"] = "magic_auto_exec"
check_bad_import("bad_dstat", json.dumps(bad_dstat).encode())

bad_empty_msgs = json.loads(json.dumps(good_bundle))
bad_empty_msgs["feedback"]["threads"][0]["messages"] = []
check_bad_import("empty_msgs", json.dumps(bad_empty_msgs).encode())

bad_ack = json.loads(json.dumps(good_bundle))
bad_ack["feedback"]["acknowledgments"] = [{"id": "a1", "feedback_revision": -1}]
check_bad_import("bad_ack", json.dumps(bad_ack).encode())

# Oversize feedback (> 2 MiB) inside <10 MiB bundle must fail without writing graph.json
big_fb = json.loads(json.dumps(good_bundle))
big_fb["feedback"]["threads"] = [
    {**big_fb["feedback"]["threads"][0], "id": f"th_big_{i}",
     "messages": [{**big_fb["feedback"]["threads"][0]["messages"][0], "id": f"m_big_{i}", "body": "x" * 60000}]}
    for i in range(40)
]
check_bad_import("oversize_fb", json.dumps(big_fb).encode())

for hname, payload in (
    ("script", "<script>alert(1)</script>"),
    ("js_uri", "click javascript:alert(1)"),
    ("data_svg", "data:image/svg+xml,<svg/>"),
    ("onerror", "<img src=x onerror = alert(1)>"),
    ("remote_img", "![p](https://evil.example/a.png)"),
):
    hb = json.loads(json.dumps(good_bundle))
    hb["graph"]["title"] = payload
    check_bad_import(f"hostile_graph_{hname}", json.dumps(hb).encode())
    hf = json.loads(json.dumps(good_bundle))
    hf["feedback"]["threads"][0]["messages"][0]["body"] = payload
    check_bad_import(f"hostile_fb_{hname}", json.dumps(hf).encode())

ctx_s2_obj = json.loads(ctx_s2_fresh.read_text(encoding="utf-8"))
try:
    cap_mod.import_review(
        repo3, b" " * (cap_mod.MAX_IMPORT_BYTES + 1),
        expected_context={k: ctx_s2_obj[k] for k in ("repo_id", "branch", "hop", "stage", "slice")},
        base_graph_revision=ctx_s2_obj["graph_revision"], base_graph_hash=ctx_s2_obj["graph_hash"],
        base_feedback_revision=ctx_s2_obj["feedback_revision"], base_feedback_hash=ctx_s2_obj["feedback_hash"],
        stage="05b", slice_name="s2",
    )
    raise AssertionError("oversize import must fail")
except cap_mod.CaptureTooLargeError:
    pass


# =========================================================================
# AC5: Carryover hardening (t115 pause/resume + _poll_lock, t114 evidence) & USAGE.md
# =========================================================================
repo5 = mkrepo("ac5_repo")
srv5, p5, tok5, stop_srv5 = start_bg_server(
    repo5, before_start=lambda s: setattr(s, "_event_pump_loop", lambda: None),
)
orig_owner_req = owner_mod.request
try:
    poll_calls = []

    # 1. Owner error dict -> 409 and ZERO _poll_events_once calls (t115 refreshed R2)
    owner_mod.request = lambda r, payload, timeout=30.0: {"error": "rpc_timeout"}
    orig_poll = srv5._poll_events_once
    srv5._poll_events_once = lambda: poll_calls.append("called")
    for ep in ("/api/agent/pause", "/api/agent/resume"):
        st, d, _, _ = http_req(p5, "POST", ep, tok5, {})
        assert st == 409 and d.get("error") == "rpc_timeout", (ep, st, d)
    assert poll_calls == [], f"must not poll on error dict: {poll_calls}"

    # 2. StoreError / OSError inside _poll_events_once on healthy pause/resume -> STILL returns 200 (t115 refreshed R1)
    owner_mod.request = lambda r, payload, timeout=30.0: {"ok": True, "op": payload["op"]}

    def raise_corrupt():
        raise CorruptDocumentError("corrupt feedback.json")

    def raise_os():
        raise OSError("disk unavailable")

    srv5._poll_events_once = raise_corrupt
    st, d, _, _ = http_req(p5, "POST", "/api/agent/pause", tok5, {})
    assert st == 200 and d.get("ok") is True, (st, d)

    srv5._poll_events_once = raise_os
    st, d, _, _ = http_req(p5, "POST", "/api/agent/resume", tok5, {})
    assert st == 200 and d.get("ok") is True, (st, d)

    # 3. Healthy POST /api/agent/resume flushes real turn_completed event into feedback.json
    srv5._poll_events_once = orig_poll
    st5 = CanvasStore(repo5)
    c5 = {
        "repo_id": st5._live_context("05b", "s1", 0)["repo_id"],
        "branch": "feature/canvas", "hop": "EXECUTE", "stage": "05b", "slice": "s1",
    }
    st5.write_graph("05b", "s1", sample_graph(), base_revision=0, base_document_hash="",
                    expected_context=c5, client_request_id="p5-g1")
    cm5 = st5.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="n1",
                          author_role="human", author_label="h", body="cancel me",
                          observed_graph_revision=1, base_revision=0, base_document_hash="",
                          expected_context=c5, client_request_id="p5-c1", delivery_status="queued")
    mid5 = cm5["message_id"]
    sent_events = False

    def fake_owner(r, payload, timeout=30.0):
        global sent_events
        if payload["op"] == "events":
            if sent_events:
                return {"epoch": "ep1", "seq": 1, "events": []}
            sent_events = True
            return {
                "epoch": "ep1", "seq": 1,
                "events": [{
                    "seq": 1, "kind": "turn_completed", "batch_id": "b_1", "status": "cancelled",
                    "results": [{"message_id": mid5, "status": "cancelled"}],
                }],
            }
        return {"ok": True}

    owner_mod.request = fake_owner
    st, d, _, _ = http_req(p5, "POST", "/api/agent/resume", tok5, {})
    assert st == 200
    fb5 = st5.read_feedback("05b", "s1")
    assert fb5["threads"][0]["messages"][0]["delivery_status"] == "cancelled", fb5

    # 4. Contested _poll_lock serialization (t115 refreshed R5)
    in_cs = 0
    max_cs = 0
    cs_guard = threading.Lock()
    orig_locked = srv5._poll_events_locked

    def slow_locked():
        global in_cs, max_cs
        with cs_guard:
            in_cs += 1
            max_cs = max(max_cs, in_cs)
        time.sleep(0.05)
        with cs_guard:
            in_cs -= 1

    srv5._poll_events_locked = slow_locked
    t_a = threading.Thread(target=srv5._poll_events_once)
    t_b = threading.Thread(target=srv5._poll_events_once)
    t_a.start(); t_b.start(); t_a.join(); t_b.join()
    srv5._poll_events_locked = orig_locked
    assert max_cs == 1, f"_poll_lock failed mutual exclusion: max_cs={max_cs}"
finally:
    owner_mod.request = orig_owner_req
    stop_srv5()

# 5. t114 R7 strict evaluate_receipt_freshness()
live_ok = {
    "repo_id": "r1", "branch": "b", "hop": "EXECUTE", "stage": "05b",
    "slice": "s1", "head_sha": "abc", "source_tree_fingerprint": "fp1",
}
base_rec = {
    "schema_version": 1, "collector_version": "1", "status": "pass", "exit_code": 0,
    "worktree_before": "fp1", "worktree_after": "fp1", "changed_during_collection": False,
    "repo_id": "r1", "branch": "b", "hop": "EXECUTE", "stage": "05b", "slice": "s1", "head_sha": "abc",
}
assert ev_mod.evaluate_receipt_freshness(base_rec, live_ok) == "current"
for patch in (
    {"schema_version": True},
    {"status": "bogus"},
    {"status": None},
    {"exit_code": "0"},
    {"exit_code": True},
    {"worktree_before": "unknown"},
    {"worktree_after": "unknown"},
):
    assert ev_mod.evaluate_receipt_freshness({**base_rec, **patch}, live_ok) == "unknown", patch
assert ev_mod.evaluate_receipt_freshness(base_rec, {**live_ok, "source_tree_fingerprint": ""}) == "unknown"

# 6. t114 R2: _read_collections survives non-int collected_at_ns and NaN JSON; _read_source_snapshot survives corrupt views & ForbiddenPathError & unknown fp
ev5 = repo5 / ".cascade" / "canvas" / "evidence"
ev5.mkdir(parents=True, exist_ok=True)
(ev5 / "ev_1_badns.json").write_text(json.dumps({**base_rec, "id": "ev_1_badns", "collected_at_ns": "not-an-int"}), encoding="utf-8")
(ev5 / "ev_2_nan.json").write_text('{"id": "ev_2_nan", "collected_at_ns": NaN}', encoding="utf-8")
g_path5 = repo5 / "docs" / "cascade" / "canvas" / "05b-s1" / "graph.json"
for bad_g in (
    {"views": [], "source_tree_fingerprint": "unknown"},
    {"views": {"after": None}, "source_tree_fingerprint": "unknown"},
):
    g_path5.write_text(json.dumps(bad_g), encoding="utf-8")
    bundle5 = ev_mod.read_evidence_bundle(repo5)
    assert len(bundle5["collections"]) == 2
    assert any(c["id"] == "ev_2_nan" and c["freshness"] == "unknown" for c in bundle5["collections"])
    snap_unk = ev_mod._read_source_snapshot(repo5, "05b", "s1", "unknown")
    assert snap_unk["matches_current_tree"] is False, snap_unk
# ForbiddenPathError from invalid stage/slice in _read_source_snapshot must not crash
snap_forb = ev_mod._read_source_snapshot(repo5, "../escape", "s1", "fp1")
assert snap_forb["graph_fingerprint"] == "" and snap_forb["refs"] == []

# 7. t114 R10: nonexistent --repo rejected without creating files, and --collect "" exits 1
missing_dir = TMP / "does_not_exist_repo"
try:
    ev_mod.collect_evidence(missing_dir, "scorecard")
    raise AssertionError("missing repo dir must raise EvidenceError")
except ev_mod.EvidenceError:
    assert not missing_dir.exists(), "must not create directories for nonexistent repo"
run_cli("evidence", "--repo", str(repo5), "--collect", "", expect_rc=1)

# 8. t114 R8: process-group timeout reaping kills grandchild process
pid_file = TMP / "grandchild.pid"
sc_script = repo5 / "tests" / "scorecard.sh"
sc_script.write_text(
    f"#!/usr/bin/env bash\nsleep 30 &\necho $! > {pid_file}\nwait\n", encoding="utf-8",
)
sc_script.chmod(0o755)
to_ev = ev_mod.collect_evidence(repo5, "scorecard", timeout=0.35)
assert to_ev["status"] == "timeout"
assert pid_file.is_file(), "grandchild did not start"
gc_pid = int(pid_file.read_text(encoding="utf-8").strip())
time.sleep(0.1)
alive = True
try:
    os.kill(gc_pid, 0)
except ProcessLookupError:
    alive = False
assert not alive, f"grandchild PID {gc_pid} leaked after timeout!"

# 9. USAGE.md §B30 updated for C4 (t111-t116)
usage_txt = (ROOT / "USAGE.md").read_text(encoding="utf-8")
for needle in ("t111–t116", "canvas capture", "canvas export", "canvas import"):
    assert needle in usage_txt, f"USAGE.md missing {needle!r}"

print("AC1_AC2_AC3_AC5_PASS")
PY

# AC4: Browser capture/export UI harness + prior UI regression checks
node "$ROOT/tests/fixtures/t116/check_capture_export_ui.mjs" "$ROOT/canvas/public"
node "$ROOT/tests/fixtures/t112/check_ui.mjs" "$ROOT/canvas/public"
node "$ROOT/tests/fixtures/t114/check_evidence_ui.mjs" "$ROOT/canvas/public"
node "$ROOT/tests/fixtures/t115/check_editor_ui.mjs" "$ROOT/canvas/public"

echo "T116 AC all PASS"
