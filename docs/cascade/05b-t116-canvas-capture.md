# 05b Spec — `t116-canvas-capture` (C4 Version-Bound PNG Capture & Safe Review Export/Import)

## Summary

Implements slice C4 (`FR-10`, `FR-11`, `AC-10`, `AC-11`, and Rendered-image review from [`canvas-spec.md`](canvas-spec.md)):
version-bound full-diagram PNG capture (`canvas/capture.py`, `canvas/public/export.js`, `POST /api/captures`,
`GET /api/captures/<id>`, `POST /api/captures/<id>/upload`, `bdd canvas capture`), explicit host image-tool inspection
metadata (never claiming visual review on text-only hosts), and safe JSON/Markdown/SVG/PNG review export and
schema-validated JSON import (`GET /api/export`, `bdd canvas export`, `bdd canvas import`) that preserves node/edge IDs
and thread anchors/history while scrubbing bearer tokens, session cookies, launch secrets, local absolute paths,
collection stderr by default, and active HTML/script vectors. Also closes deferred switch-review hardening items from
`t114` (`R2`, `R7`, `R8`, `R10`) and `t115` (`R1`, `R2` pause-flush & `editor.js` context-switch stack clear) with direct
frozen oracle coverage.

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`, `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not modify `.claude/hooks/*`, `install.sh`, `tests/inv/*`, or any human-owned `<EDIT>` block.

## Before vs after

```mermaid
flowchart TD
    subgraph Before["Before (C3 — browser review & editing only, no version-bound PNG capture or safe export/import)"]
        B_UI["review.js + editor.js (in-browser SVG only)"] -.->|"no PNG render upload or export controls"| B_NONE["No version-bound capture or portable export"]
        B_CLI["canvas CLI (context, publish, feedback, evidence)"] -.->|"no capture / export / import subcommands"| B_NONE
        B_PAU["POST /api/agent/pause & /resume"] -->|"uncaught flush error or error-dict flush"| B_PUMP["CanvasServer._poll_events_once()"]
        B_EV["canvas/evidence.py (loose status/schema check, single-PID kill)"] --> B_RES["Evidence freshness & receipts"]
    end
```

```mermaid
flowchart TD
    subgraph After["After (t116 C4 — version-bound PNG capture, safe scrubbed export/import & carryover hardening)"]
        A_CLI["canvas capture / POST /api/captures"] -->|"binds exact revision + document_hash; 503 unavailable if 0 SSE clients; 202 pending if connected"| A_CAP["canvas/capture.py (.cascade/canvas/captures/<id>.json + .png)"]
        A_CAP -->|"SSE capture_requested"| A_EXP["canvas/public/export.js (full SVG->PNG <=4096px, zero remote URLs)"]
        A_EXP -->|"POST /api/captures/<id>/upload (validates PNG magic/IHDR/CRC/IEND + live rev/hash; 409 on mid-render edit)"| A_CAP
        A_CAP -->|"explicit --inspect --host-image-tool (unavailable on text-only hosts; bdd_acceptance: false)"| A_REV["Recorded visual-inspection metadata"]
        A_EX["canvas export / GET /api/export (json, md, svg, png)"] -->|"scrubs tokens, cookies, launch_secret, local abs paths, active HTML/scripts"| A_OUT["Portable review artifacts with provenance & freshness"]
        A_IM["canvas import (strict schema + hostile-content rejection)"] -->|"preserves node/edge IDs & thread anchors/history via CanvasStore"| A_ST["docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json"]
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Version-bound browser PNG capture (`POST /api/captures`, `GET /api/captures/<id>`, `POST /api/captures/<id>/upload`) | Agents can request a full-diagram PNG tied to exact `revision` and `document_hash` (`202 pending`, 15 s expiry, `409` on mid-render edits, `<=4,096` px edge, PNG IHDR/CRC/IEND checks) without launching unapproved headless browsers or agents. | Requires an already-connected browser SSE session; when zero browsers are connected, capture explicitly reports `503 unavailable` instead of fabricating an image. |
| Explicit visual-inspection metadata (`--inspect --host-image-tool`) | Separates image generation from visual review: text-only hosts record `visual_inspection.status: "unavailable"` instead of claiming visual inspection, and inspected captures always retain `bdd_acceptance: false`. | Hosts that want `status: "inspected"` must explicitly record the host image tool after opening the PNG. |
| Scrubbed JSON/Markdown/SVG/PNG export & strict JSON import | Reviews can leave the browser cleanly with exact provenance (`revision`, `document_hash`, `evidence_freshness`) and lossless JSON round-tripping of node/edge IDs and thread anchors/history while stripping bearer tokens, session cookies, launch secrets, local absolute paths, and unsafe HTML/scripts. | Strict scrubbing replaces local absolute paths and token-shaped strings inside exported prose and rejects active HTML/script payloads on import rather than attempting permissive sanitization. |
| Deferred carryover hardening (`t114 R2/R7/R8/R10`, `t115 R1/R2`) | Eliminates post-pause `500`/drop on flush errors, avoids doomed flushes on owner error dicts, clears stale `editor.js` undo stacks across context switches, reaps grandchild processes on evidence timeouts, and closes fail-open freshness/corrupt-receipt edge cases. | Adds targeted assertions in `t116`'s frozen oracle covering `evidence.py`, `server.py`, `cli.py`, and `editor.js`. |

## Requirements

### 1. Version-Bound Rendered PNG Capture (`canvas/capture.py`, `canvas/server.py`, `canvas/cli.py`)
- **FR-C1 (Capture storage & PNG byte validation):**
  - Store capture metadata and rendered PNGs only inside ignored `.cascade/canvas/captures/<capture_id>.{json,png}` (ID format `^cap_[0-9a-f]{16}\Z`); never write capture artifacts under tracked `docs/cascade/canvas/`.
  - `validate_png_bytes(data: bytes) -> tuple[int, int]` enforces:
    - Payload size `<= 16 MiB` (`MAX_PNG_BYTES`, raising `CaptureTooLargeError` -> HTTP `413`).
    - Length `>= 33` bytes and exact 8-byte PNG signature (`\x89PNG\r\n\x1a\n`).
    - Exact 13-byte `IHDR` chunk immediately after signature with valid IEEE CRC32 checksum.
    - Dimensions `1 <= width <= 4096` and `1 <= height <= 4096` (`MAX_PNG_EDGE = 4096`).
    - Valid `IEND` trailer (`\x00\x00\x00\x00IEND\xaeB`\x82`) at the end of the stream.
    - Malformed headers, corrupt CRCs, zero/oversize (>4,096 px) dimensions, or truncated bytes fail with `CaptureError` (`400`) without writing a PNG or marking `ready`.
- **FR-C2 (`POST /api/captures` — create capture request):**
  - Authenticated loopback API (`_require_api`), accepts optional JSON fields `view` (`"before"` or `"after"`, default `"after"`), `revision` (optional strict `int`), `document_hash` (optional `str`), and `timeout_seconds` (optional finite float in `(0, 15.0]`, default `15.0`). Unknown keys or invalid field types fail with `400`.
  - Reads live `graph.json` for the active slice; missing graph returns `404`. If supplied `revision` or `document_hash` disagrees with the live graph, fails with `409 Conflict`.
  - Checks connected browser SSE client count (`server_ref.browser_client_count()`):
    - If `0` browsers are connected: persists capture record with `status: "unavailable"`, `error: "no connected browser client for capture"`, `output_path: None`, NEVER launches a fallback browser or agent, and returns HTTP `503` with the capture JSON (never `2xx`).
    - If `>= 1` browser is connected: persists capture record with `status: "pending"`, exact `revision`, `document_hash`, `stage`, `slice`, `view`, live `evidence_freshness`, `timeout_seconds`, `expires_at_epoch`, and `visual_inspection: {"status": "not_inspected", "host_image_tool": None, "notes": "", "bdd_acceptance": False}`, broadcasts SSE event `capture_requested`, and returns HTTP `202` with the capture JSON.
- **FR-C3 (`GET /api/captures/<id>` & 15-second expiration):**
  - Validates `<id>` against `SAFE_CAPTURE_ID` (`400` on invalid ID, `404` on unknown ID).
  - If `status == "pending"` and current time `>= expires_at_epoch`, atomically transitions `status` to `"failed"` with `error: "capture timed out after waiting for browser render"` before returning HTTP `200` with exact metadata (`status`, `capture_id`, `stage`, `slice`, `view`, `revision`, `document_hash`, `evidence_freshness`, `width`, `height`, `output_path`, `visual_inspection`, `error`). Never reports a false-ready capture.
- **FR-C4 (`POST /api/captures/<id>/upload` — authenticated browser PNG upload):**
  - Validates `<id>`, rejects unknown keys, enforces upload payload size limit (`MAX_CAPTURE_UPLOAD_BYTES = 22 MiB`, `413` on oversize), and verifies capture is still `"pending"` (expired or already completed/failed captures return `409`).
  - Supports explicit failure reporting (`{"failed_reason": "..."}`) transitioning the capture to `"failed"` (`200`).
  - For PNG uploads (`{"rendered_revision": int, "rendered_hash": str, "png_base64": str}`):
    - Verifies `rendered_revision == rec["revision"]` and `rendered_hash == rec["document_hash"]`; mismatch transitions capture to `"failed"` and returns `409`.
    - Re-reads live `graph.json` from `CanvasStore`; if the graph was deleted or mutated mid-render (`revision` or `document_hash` changed), transitions capture to `"failed"` (`"graph mutated during capture"`) and returns `409`.
    - Decodes strict base64 (`validate=True`), runs `validate_png_bytes()`, atomically writes `.cascade/canvas/captures/<id>.png`, updates capture record to `status: "ready"` with `width`, `height`, `output_path`, `completed_at`, broadcasts SSE `capture_updated`, and returns HTTP `200`.
- **FR-C5 (Visual inspection metadata & CLI `canvas capture`):**
  - `record_visual_inspection(repo, capture_id, *, host_image_tool, notes="")`:
    - When `host_image_tool` is omitted, empty, or `"none"`, records `visual_inspection = {"status": "unavailable", "host_image_tool": None, "notes": notes or "host lacks image input; visual inspection not claimed", "bdd_acceptance": False}` without claiming visual review.
    - When `host_image_tool` is a non-empty tool name, requires `rec["status"] == "ready"` and `Path(rec["output_path"]).is_file()` (else `CaptureConflictError` `409`), and records `visual_inspection = {"status": "inspected", "host_image_tool": tool, "inspected_at": <utc>, "notes": notes[:2000], "bdd_acceptance": False}`.
  - `python3 -m canvas capture`:
    - `--inspect <capture_id> [--host-image-tool <name>] [--notes <text>]`: records visual inspection metadata locally on the capture record and prints JSON.
    - Otherwise requests a capture via the running server (`--view before|after`, `--revision`, `--hash`, `--timeout`, `--wait`/`--no-wait`, `--host-image-tool`). If no server is running, NEVER launches a server or browser — prints JSON error with `"status": "unavailable"` and exits `1`. With `--wait` (default), polls `GET /api/captures/<id>` until `ready` (exit `0`) or `failed`/`unavailable` (exit `1` with JSON error). When `--host-image-tool` is `"none"` or omitted on a completed capture, explicitly sets `visual_inspection.status = "unavailable"` so text-only hosts never claim visual inspection.

### 2. Safe Review Export & Schema-Validated Import (`canvas/capture.py`, `canvas/store.py`, `canvas/server.py`, `canvas/cli.py`)
- **FR-C6 (Strict secret, path, and hostile-markup scrubbing):**
  - `scrub_text(text, repo, extra_secrets=None)` strips:
    - Live secrets read from `.cascade/canvas/server.json` (`bearer_token`, `launch_secret`, `connection_file`) and any `extra_secrets`.
    - Token/cookie patterns (`Bearer <token>`, `bdd_canvas_session=<val>`, `launch=<val>`, `launch_secret=<val>`).
    - Local absolute paths (`os.path.realpath(repo)`, `os.path.abspath(repo)`, and `/Users/...`, `/home/...`, `/private/var/...`, `/private/tmp/...`, `/var/folders/...`, `/tmp/...`).
    - Active HTML/script vectors (`<script>...</script>`, `<iframe>...</iframe>`, inline `on[a-z]+=` attributes, `javascript:`, `data:text/html`).
  - Export deliberately omits unattached repository file contents, omits raw `source_refs` file excerpts, and omits collection `stderr` unless `--include-stderr` is explicitly passed to CLI export (and `GET /api/export` never includes stderr).
- **FR-C7 (JSON, Markdown, SVG, and PNG export via CLI `canvas export` & read-only `GET /api/export`):**
  - `export_review(repo, *, fmt, stage=None, slice_name=None, view="after", output=None, capture_id=None, include_stderr=False)`:
    - `json`: produces schema-v1 JSON bundle (`export_schema_version: 1`, `exported_at`, `provenance` with `repo_name`, `branch`, `hop`, `stage`, `slice`, `graph_revision`, `graph_document_hash`, `feedback_revision`, `feedback_document_hash`, `evidence_freshness`, `bdd_acceptance: False`, scrubbed `graph`, scrubbed `feedback`, and scrubbed `evidence` summary).
    - `md`: renders clean Markdown summary with provenance header, evidence freshness, reconciliation status, Before/After component & edge tables, and anchored threads/messages (including orphan markers), all scrubbed.
    - `svg`: generates pure deterministic XML/SVG from validated graph fields (`xml.sax.saxutils.escape` on all text, zero `<script>`, zero `<foreignObject>`, zero remote `href`, zero `on*` attributes) with a top provenance/freshness banner (`stage/slice • view • rev N • hash • evidence: <freshness>`).
    - `png`: requires a `ready` capture (explicit `capture_id` or latest `ready` capture for `stage`/`slice`/`view`) whose `revision` AND `document_hash` STILL match the live graph (stale/missing captures fail with `409`/`404`), re-validates PNG bytes with `validate_png_bytes()`, and writes atomically to `output` (CLI `canvas export --format png --output <file>`).
  - `GET /api/export?format=<json|md|svg>[&view=before|after]`: strictly read-only authenticated endpoint returning scrubbed JSON (`application/json`), Markdown (`text/markdown; charset=utf-8`), or SVG (`image/svg+xml; charset=utf-8`) with `CSP_HEADER` and `X-Content-Type-Options: nosniff` (rejecting unsupported formats like `png` or arbitrary strings with `400`).
- **FR-C8 (Schema-validated JSON import & lossless round-trip via `canvas import` & `CanvasStore.import_feedback()`):**
  - `import_review(repo, raw_bytes, *, stage=None, slice_name=None)`:
    - Enforces `len(raw_bytes) <= MAX_IMPORT_BYTES` (`10 MiB`, `CaptureTooLargeError`), strict JSON parsing (rejecting `NaN`/`Infinity`, non-object roots), exact top-level key allowlist (`{"export_schema_version", "exported_at", "provenance", "graph", "feedback", "evidence"}`, required `export_schema_version`, `provenance`, `graph`, `feedback`), and `type(export_schema_version) is int and export_schema_version == 1`.
    - Rejects unsafe active HTML/script/image-protocol strings (`<script`, `<iframe`, `<svg`, `javascript:`, `data:text/html`, `onerror=`, `onload=`) anywhere inside imported graph/feedback text fields (`ValidationError` / `CaptureError`).
    - Validates `graph` with `validate_graph()` (preserving exact node/edge IDs, coordinates, labels, `source_refs`, `law_ids`, `ac_ids`) and validates `feedback` strictly (`schema_version == 1`, unique thread IDs, valid `view`/`anchor_kind`/`state`, non-empty message lists, unique message IDs, valid `author_role`, bounded `body <= 64 KiB`, finite integer `observed_graph_revision`).
    - Writes graph via `CanvasStore.write_graph(..., author_role="human", edit_summary="imported review bundle")` (setting `reconciliation.status: "human_proposed"`, `bdd_acceptance: False`) and writes feedback atomically via `CanvasStore.import_feedback(stage, slice_name, threads=..., acknowledgments=...)` preserving exact thread IDs, anchors, message IDs/history, reconciling `orphaned` against the imported graph, bumping `feedback.json` revision, and keeping `bdd_acceptance: False`.
    - `python3 -m canvas import --file <path> [--stage S --slice L]` runs `import_review()` and outputs JSON summary (or error JSON with exit `1`).

### 3. Browser Capture & Export Client (`canvas/public/export.js`, `index.html`, `review.js`, `style.css`)
- **FR-C9 (Safe static capture & export UI):**
  - `STATIC_FILES` serves `"/export.js": ("export.js", "application/javascript; charset=utf-8")` with `CSP_HEADER` and `X-Content-Type-Options: nosniff`.
  - Add `<section id="export-panel" class="panel">` with `#export-status`, `#btn-export-json`, `#btn-export-md`, `#btn-export-svg` and `<script src="/export.js" defer></script>` in `canvas/public/index.html`.
  - `canvas/public/export.js` exposes `window.CanvasExport = { init, buildSvg, handleCaptureRequest, exportFormat }` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero inline handlers, never claiming BDD acceptance).
  - `review.js` initializes `CanvasExport` in `bootstrap()` and listens for SSE `'capture_requested'` events, dispatching them to `window.CanvasExport.handleCaptureRequest()`.
  - `handleCaptureRequest(req)`:
    - Verifies live `state.graph` matches `req.revision` and `req.document_hash`; on mismatch (or missing graph), POSTs `{"failed_reason": "browser graph revision/hash mismatch"}` to `/api/captures/<id>/upload`.
    - Builds full XML-escaped SVG with `buildSvg(state, req.view || state.view)` targeting `1440×900` reference viewport (expanding cleanly to encompass all nodes up to `4096` px long edge) including slice/view/revision/evidence-freshness labels.
    - Rasterizes locally via browser `<canvas>` (or injected renderer hook in headless test environments), checks dimensions `<= 4096`, and POSTs `{"rendered_revision", "rendered_hash", "png_base64"}` to `/api/captures/<id>/upload`. On rasterization failure, explicitly reports `failed_reason` to `/api/captures/<id>/upload` and updates `#export-status`.
  - Clicking `#btn-export-json`, `#btn-export-md`, or `#btn-export-svg` fetches read-only `GET /api/export?format=<fmt>&view=<state.view>`, triggers a local Blob download, and reports status in `#export-status`.

### 4. Carryover Hardening (`t114 R2/R7/R8/R10`, `t115 R1/R2`) & Docs
- **FR-C10 (`server.py` pause/resume flush hardening — `t115 R1/R2`):**
  - On `POST /api/agent/pause` and `POST /api/agent/resume`: return `409` when `resp is None` OR `"error" in resp` without calling `_poll_events_once()`. Only flush `_poll_events_once()` when `resp is not None and "error" not in resp`, wrapped in `try: ... except (StoreError, OSError): pass` so a store or I/O error during post-pause/resume flushing never turns a completed pause/resume into HTTP `500` or drops the connection.
- **FR-C11 (`editor.js` context-change stack reset — `t115 R1`):**
  - Track `lastCtxKey` (`repo_id:branch:hop:stage:slice`) in `editor.js`; whenever `state.context` switches to a different context key, clear `undoStack` and `redoStack` and disable `#btn-undo`/`#btn-redo`.
- **FR-C12 (`evidence.py` & `cli.py` strictness & process-group timeout cleanup — `t114 R2/R7/R8/R10`):**
  - `evaluate_receipt_freshness()` enforces strict allowlists: `type(schema_version) is int and schema_version == 1`, `status in ("pass", "fail", "incomplete")`, `type(exit_code) is int`, `worktree_before` and `worktree_after` both non-empty strings `!= "unknown"`, and `live["source_tree_fingerprint"]` non-empty string `!= "unknown"`.
  - `_read_collections()` uses `parse_constant=_reject_constant` and safe integer sorting (`_safe_ns`) so corrupt `collected_at_ns` or `NaN`/`Infinity` in one receipt never crashes `GET /api/evidence`.
  - `_read_source_snapshot()` guards structurally invalid `graph.json` (`isinstance(views, dict)`) and catches `ForbiddenPathError`, and sets `matches_current_tree: bool(graph_fp) and fp != "unknown" and graph_fp == fp`.
  - `collect_evidence()` verifies `root.is_dir()` (raising `EvidenceError` if absent), runs `subprocess.Popen(..., start_new_session=True)`, and on timeout terminates the entire process group via `os.killpg(proc.pid, signal.SIGKILL)` before collecting output so grandchild processes are reaped cleanly.
  - `cmd_evidence()` checks `args.collect is not None` so `--collect ""` fails with exit `1` rather than falling back to read-only mode.
- **FR-C13 (`USAGE.md §B30`):** Document C4 version-bound PNG capture (`bdd canvas capture`), visual inspection metadata (`--inspect --host-image-tool`), safe scrubbed export (`bdd canvas export --format json|md|svg|png`), and schema-validated import (`bdd canvas import --file ...`) for `t111–t116`.

## In scope this execute

- `canvas/capture.py`
- `canvas/store.py`
- `canvas/server.py`
- `canvas/cli.py`
- `canvas/evidence.py`
- `canvas/public/export.js`
- `canvas/public/index.html`
- `canvas/public/review.js`
- `canvas/public/editor.js`
- `canvas/public/style.css`
- `USAGE.md`
- `docs/cascade/goal.md`
- `docs/cascade/regress.md`
- `docs/cascade/05b-briefs.md`
- `docs/cascade/05b-briefs-archive.md`
- `docs/cascade/05b-t116-canvas-capture-switch-review.md`

## Definition of done

- `bash tests/ac/t116_canvas_capture.sh` exits `0` (`T116 AC all PASS`).
- `bash tests/mutants.sh` kills 100% of sampled mutants (`40/40`, 0 waivers).
- `bash tests/inv/D1_context_budget.sh --grow 400` exits `0` (`D1 GREEN`).
- `bash tests/loop.sh` exits `0` (`LOOP 6/6`: AC, mutants, D1, lint, enforcement, regress including `t111`–`t115`).
- `bash tests/scorecard.sh` reports `SCORECARD pass` with `drift pass`.

## What the user can do when this slice is done

- Request a full-diagram version-bound PNG (`bdd canvas capture`) tied to exact graph revision and `document_hash`, with explicit unavailable/timeout/conflict handling and honest host image-tool inspection metadata.
- Export scrubbed JSON, Markdown, SVG, and verified PNG review artifacts (`bdd canvas export` or browser export controls) and round-trip JSON bundles (`bdd canvas import`) preserving node/edge IDs and thread anchors/history under strict schema and hostile-content validation.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t116_canvas_capture.sh`)

- **AC1 (Version-bound PNG capture lifecycle, validation, 409 mid-render mutation, timeout & unavailable browser):**
  - `POST /api/captures` with zero SSE clients returns `503` (`status: "unavailable"`, `output_path: null`) and launches zero fallback processes.
  - `POST /api/captures` with wrong `revision`/`document_hash` returns `409`; unknown keys or invalid `view`/`timeout_seconds` return `400`; missing graph returns `404`.
  - With a connected SSE client, `POST /api/captures` returns `202` (`status: "pending"`) and broadcasts SSE `capture_requested` containing exact `capture_id`, `revision`, `document_hash`, `evidence_freshness`.
  - Uploading invalid PNG signature, corrupt IHDR CRC, oversize dimensions (`4097×100`), zero dimensions (`0×100`), or truncated PNG (missing `IEND`) fails with `400` without marking `ready`; valid `1440×900` PNG upload returns `200` (`status: "ready"`, `width: 1440`, `height: 900`, `.cascade/canvas/captures/<id>.png` exists and passes PNG validation).
  - Mutating `graph.json` between `POST /api/captures` and `POST /api/captures/<id>/upload` returns `409` and transitions capture to `status: "failed"` (`graph mutated during capture`).
  - Waiting past `timeout_seconds` transitions pending capture to `status: "failed"` on `GET /api/captures/<id>` (never false-ready), and late upload returns `409`.
  - Host image-tool inspection: `canvas capture --inspect <id> --host-image-tool none` records `visual_inspection.status: "unavailable"` (never claims visual review); `--host-image-tool read_image --notes "..."` on a `ready` capture records `visual_inspection.status: "inspected"` with `bdd_acceptance: False`; inspecting a non-ready capture fails nonzero.
  - `canvas capture` with no running server exits `1` with JSON `status: "unavailable"` (never launches server/browser).
- **AC2 (Scrubbed JSON/Markdown/SVG/PNG export & read-only `GET /api/export`):**
  - Embed bearer token, session cookie (`bdd_canvas_session=...`), launch secret (`launch=...`), local absolute repo path + `/Users/victim/secret.txt`, and `<script>alert(1)</script><img src=x onerror=alert(2)>` inside graph descriptions/feedback messages + evidence receipts with stderr.
  - `canvas export --format json`, `--format md`, `--format svg`, and `GET /api/export?format=json|md|svg` ALL scrub every token, cookie, launch secret, local absolute path, active script/event vector, and default evidence stderr while retaining exact `revision`, `document_hash`, `evidence_freshness`, `bdd_acceptance: False`, and clean node/edge/thread data.
  - `canvas export --format png --output <path>` exports the verified ready capture matching live `revision`/`document_hash`, and refuses stale captures after a graph edit (`exit 1`).
  - `GET /api/export?format=invalid` returns `400`; `GET /export.js` returns `200` with restrictive CSP.
- **AC3 (Schema-validated JSON round-trip import & hostile rejection):**
  - Export JSON from slice `s1` (with Before/After nodes, labeled edges, open/answered/resolved/orphaned threads, and multi-message history), import into slice `s2` via `canvas import --file <bundle> --stage 05b --slice s2`, and verify exact preservation of all node IDs, edge IDs, thread IDs, anchors, message IDs/history, `orphaned` status, `reconciliation.status == "human_proposed"`, and `bdd_acceptance == False`.
  - Reject malformed JSON, `NaN`/`Infinity`, unsupported `export_schema_version` (e.g. `2` or `True`), unknown top-level keys, duplicate node/edge/thread/message IDs, dangling edges, oversize payloads, and hostile `<script>`/`javascript:`/`onerror=`/`data:text/html` payloads in graph or feedback without clobbering existing canonical files.
- **AC4 (Browser capture/export UI & `editor.js` context-reset harness):**
  - `node tests/fixtures/t116/check_capture_export_ui.mjs canvas/public` verifies:
    - Static hygiene (`index.html` includes `#export-panel`, `#export-status`, `#btn-export-json`, `#btn-export-md`, `#btn-export-svg`, `<script src="/export.js" defer>`, zero remote URLs, zero inline scripts, zero `innerHTML` in `export.js`).
    - SSE `capture_requested` triggers `CanvasExport.handleCaptureRequest()`, builds XML-escaped SVG with `1440×900` reference dimensions and slice/view/revision/evidence-freshness labels, uploads base64 PNG to `POST /api/captures/<id>/upload`, and reports explicit `failed_reason` on revision mismatch or render failure.
    - Browser export buttons (`JSON`, `Markdown`, `SVG`) fetch read-only `GET /api/export?format=...` and never issue mutating/exec requests.
    - `t115 R1` carryover: switching `state.context.slice` clears `editor.js` `undoStack`/`redoStack` and disables `#btn-undo`/`#btn-redo`.
    - Prior UI harnesses (`t112`, `t114`, `t115`) all continue to pass unchanged.
- **AC5 (Carryover hardening — `t115 R1/R2`, `t114 R2/R7/R8/R10` — & `USAGE.md §B30` docs):**
  - `POST /api/agent/pause` and `POST /api/agent/resume`: owner error dict (`{"error": "rpc_timeout"}`) returns `409` with zero `_poll_events_once()` calls; `CorruptDocumentError` or `OSError` raised inside `_poll_events_once()` on a healthy `{"ok": True}` pause/resume STILL returns `200`; healthy `POST /api/agent/resume` flushes buffered events.
  - `canvas/evidence.py`: `evaluate_receipt_freshness()` returns `"unknown"` on `schema_version=True`, bogus `status="bogus"`, non-int `exit_code="0"`, or `"unknown"` worktree fingerprints; `_read_collections()` survives non-int `collected_at_ns: "bad"` and `NaN` JSON without crashing `read_evidence_bundle()`; `_read_source_snapshot()` survives structurally corrupt `graph.json` (`{"views": []}`) and returns `matches_current_tree: False` when both fingerprints are `"unknown"`; `collect_evidence()` rejects nonexistent `--repo` dir without creating files and reaps grandchild processes on timeout; `canvas evidence --collect ""` exits `1`.
  - `USAGE.md §B30` documents `t111–t116`, `canvas capture`, `canvas export`, and `canvas import`.

## Out of Scope

- Remote hosting, headless browser auto-installation/spawning, multiuser sync, telemetry, automatic promotion of captured images or imported bundles to BDD acceptance, and prompt-hook modifications.
