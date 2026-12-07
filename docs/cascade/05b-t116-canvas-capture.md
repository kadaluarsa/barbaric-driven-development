# 05b Spec — `t116-canvas-capture` (C4 Version-Bound PNG Capture & Safe Review Export/Import)

## Summary

Implements slice C4 (`FR-10`, `FR-11`, `AC-10`, `AC-11`, and Rendered-image review from [`canvas-spec.md`](canvas-spec.md)):
version-bound full-diagram PNG capture (`canvas/capture.py`, `canvas/public/export.js`, `POST /api/captures`,
`GET /api/captures/<id>`, `POST /api/captures/<id>/upload`, `bdd canvas capture`), honest host image-tool inspection
metadata (never claiming visual review on text-only hosts or at generation time), and safe JSON/Markdown/SVG/PNG
review export and context-bound schema-validated JSON import (`GET /api/export`, `bdd canvas export`,
`bdd canvas import --context ...`) that preserves node/edge IDs, `source_refs`, `acknowledgments`, and thread
anchors/history while neutralizing active queue states and scrubbing bearer tokens, session cookies, launch secrets,
local absolute paths, collection stderr by default, and active HTML/script/image vectors. Also closes deferred
switch-review hardening items from `t114` (`R2`, `R7`, `R8`, `R10`) and `t115` (`R1` context-switch stack reset from
initial switch review, and `R1`/`R2`/`R5` pause/resume flush hardening from refreshed switch review) with direct frozen
oracle coverage.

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
        A_CLI["canvas capture / POST /api/captures"] -->|"binds exact revision + document_hash under CanvasStore.lock(); 503 unavailable if 0 SSE clients; 202 pending if connected"| A_CAP["canvas/capture.py (.cascade/canvas/captures/<id>.json + .png)"]
        A_CAP -->|"SSE capture_requested"| A_EXP["canvas/public/export.js (scrubbed SVG -> data:image/svg+xml -> <=4096px PNG, fitted viewBox)"]
        A_EXP -->|"POST /api/captures/<id>/upload (strict chunk+CRC+IDAT+IEND, rejects tEXt/iTXt/zTXt, locked live rev/hash -> 409 on mid-render edit)"| A_CAP
        A_CAP -->|"explicit --inspect --host-image-tool --notes (unavailable on text-only hosts; bdd_acceptance: false)"| A_REV["Recorded visual-inspection metadata"]
        A_EX["canvas export / GET /api/export (json, md, svg, png)"] -->|"scrubs bearer tokens, active session cookies, launch secrets, local abs paths, active HTML/scripts/remote imgs"| A_OUT["Portable review artifacts with provenance & live freshness"]
        A_IM["canvas import --context (refuses running server, neutralizes queued status, validates graph+feedback <=2MiB upfront)"] -->|"single locked write preserving node/edge IDs, source_refs, threads & acknowledgments"| A_ST["docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json"]
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Version-bound browser PNG capture (`POST /api/captures`, `GET /api/captures/<id>`, `POST /api/captures/<id>/upload`) | Agents request a full-diagram PNG bound to exact `revision` and `document_hash` (`202 pending`, 15 s expiry, `409` on mid-render edits checked under `CanvasStore.lock()`, `<=4,096` px edge, full PNG chunk/CRC/`IHDR`/`IDAT`/`IEND` validation rejecting `tEXt`/`iTXt`/`zTXt` metadata chunks) without launching unapproved headless browsers or agents. | Requires an already-connected SSE browser session; when zero clients are connected, capture explicitly reports `503 unavailable` instead of fabricating an image. |
| Honest visual-inspection metadata (`--inspect --host-image-tool --notes`) | Strictly separates image generation from visual review (`AC-10`): newly generated captures stay `"not_inspected"` (or `"unavailable"` on text-only hosts), `--inspect` requires non-empty findings `--notes` and a live-matching `ready` PNG, and `bdd_acceptance` is always `false`. | Hosts must run a separate `--inspect` step with findings notes after visibly opening the PNG to record `status: "inspected"`. |
| Scrubbed JSON/Markdown/SVG/PNG export & context-bound JSON import | Reviews leave the browser safely with provenance (`revision`, `document_hash`, `evidence_fingerprint`, live `evidence_freshness`) and lossless JSON round-tripping of node/edge IDs, `source_refs`, `acknowledgments`, and thread anchors/history while stripping bearer tokens, active session cookies, launch secrets, local absolute paths, and hostile markup/images, and neutralizing imported `"queued"` messages so imports never trigger unsolicited native agent turns. | `canvas import` requires an inspected `--context` file (honoring optimistic concurrency) and refuses direct disk writes while `CanvasServer` is running (`409`); hostile markup and active URIs are rejected outright on import. |
| Deferred carryover hardening (`t114 R2/R7/R8/R10`, `t115` initial `R1` & refreshed `R1/R2/R5`) | Eliminates post-pause `500`/drop on flush errors, avoids doomed flushes on owner error dicts, clears stale `editor.js` undo stacks across context switches, reaps grandchild processes on evidence timeouts, and closes fail-open freshness/corrupt-receipt edge cases. | Adds targeted assertions in `t116`'s frozen oracle covering `evidence.py`, `server.py`, `cli.py`, and `editor.js`. |

## Requirements

### 1. Version-Bound Rendered PNG Capture (`canvas/capture.py`, `canvas/server.py`, `canvas/cli.py`)
- **FR-C1 (Capture storage & strict PNG chunk validation):**
  - Store capture metadata and rendered PNGs only inside ignored `.cascade/canvas/captures/<capture_id>.{json,png}` (ID format `^cap_[0-9a-f]{16}\Z`); never write capture artifacts under tracked `docs/cascade/canvas/`.
  - `validate_png_bytes(data: bytes) -> tuple[int, int]` enforces:
    - Payload size `<= 16 MiB` (`MAX_PNG_BYTES`, raising `CaptureTooLargeError` -> HTTP `413`).
    - Length `>= 33` bytes and exact 8-byte PNG signature (`\x89PNG\r\n\x1a\n`).
    - Walks EVERY PNG chunk sequentially from byte 8 to `len(data)`, verifying exact chunk bounds and IEEE CRC32 over `chunk_type + chunk_data`:
      - First chunk MUST be `IHDR` with length `13`; unpack `(w, h, bit_depth, color_type, comp, filt, interlace)` and enforce `1 <= w <= 4096`, `1 <= h <= 4096` (`MAX_PNG_EDGE = 4096`), `bit_depth in (1, 2, 4, 8, 16)`, `color_type in (0, 2, 3, 4, 6)`, `comp == 0`, `filt == 0`, `interlace in (0, 1)`.
      - Reject textual metadata chunks (`tEXt`, `iTXt`, `zTXt`) so un-scrubbed secrets or scripts cannot hide inside PNG metadata (`CaptureError` -> `400`).
      - Require at least one `IDAT` chunk and a zero-length `IEND` chunk ending at exact `len(data)` (zero trailing polyglot bytes).
    - Malformed headers, corrupt CRCs, missing `IDAT`, forbidden text chunks, zero/oversize (>4,096 px) dimensions, or trailing/truncated bytes fail with `CaptureError` (`400`) without writing a PNG or marking `ready`.
- **FR-C2 (`POST /api/captures` — create capture request under lock):**
  - Authenticated loopback API (`_require_api`: `401` without auth, `403` on foreign/missing Origin or `?repo=`/`?path=`), accepts optional JSON fields `view` (`"before"` or `"after"`, default `"after"`), `revision` (optional strict `int`), `document_hash` (optional `str`), and `timeout_seconds` (optional finite float in `(0, 15.0]`, default `15.0`). Unknown keys or invalid field types fail with `400`.
  - Runs under `CanvasStore(repo).lock()`: reads live `graph.json` (`404` if missing; `409` if supplied `revision` or `document_hash` disagrees with live graph), computes live `evidence_fingerprint` (`worktree_fingerprint`) and `evidence_freshness`.
  - Checks connected SSE client count (`server_ref.browser_client_count()`):
    - If `0` clients are connected: persists capture record with `status: "unavailable"`, `error: "no connected browser client for capture"`, `output_path: None`, NEVER launches a fallback browser or agent, and returns HTTP `503` with the capture JSON (never `2xx`).
    - If `>= 1` client is connected: persists capture record with `status: "pending"`, exact `revision`, `document_hash`, `stage`, `slice`, `view`, `evidence_fingerprint`, `evidence_freshness`, `timeout_seconds`, `expires_at_epoch`, and `visual_inspection: {"status": "not_inspected", "host_image_tool": None, "notes": "", "bdd_acceptance": False}`, broadcasts SSE event `capture_requested`, and returns HTTP `202` with the capture JSON.
- **FR-C3 (`GET /api/captures/<id>` — live timeout & live freshness):**
  - Validates `<id>` against `SAFE_CAPTURE_ID` (`400` on invalid ID, `404` on unknown ID).
  - Acquires `CanvasStore(repo).lock()`: if `status == "pending"` and current time `>= expires_at_epoch`, atomically transitions `status` to `"failed"` with `error: "capture timed out after waiting for browser render"`. Recomputes live `evidence_fingerprint` and `evidence_freshness` on read before returning HTTP `200` with exact metadata (`status`, `capture_id`, `stage`, `slice`, `view`, `revision`, `document_hash`, `evidence_fingerprint`, `evidence_freshness`, `width`, `height`, `output_path`, `visual_inspection`, `error`). Never reports a false-ready capture.
- **FR-C4 (`POST /api/captures/<id>/upload` — locked authenticated browser PNG upload):**
  - Validates `<id>` (`400` invalid, `404` missing), rejects unknown keys (`400`), enforces upload payload size limit (`MAX_CAPTURE_UPLOAD_BYTES = 22 MiB`, `413` on oversize), and runs state transition + live graph verification atomically under `CanvasStore(repo).lock()`.
  - Expired or non-pending captures return `409`.
  - Supports explicit failure reporting (`{"failed_reason": "..."}`) transitioning the capture to `"failed"` (`200`).
  - For PNG uploads (`{"rendered_revision": int, "rendered_hash": str, "png_base64": str}`):
    - Verifies `rendered_revision == rec["revision"]` and `rendered_hash == rec["document_hash"]`; mismatch transitions capture to `"failed"` and returns `409`.
    - Re-reads live `graph.json` inside `CanvasStore.lock()`; if deleted or mutated mid-render (`revision` or `document_hash` changed), transitions capture to `"failed"` (`"graph mutated during capture"`) and returns `409`.
    - Decodes strict base64 (`validate=True`), runs `validate_png_bytes()`, atomically writes `.cascade/canvas/captures/<id>.png`, updates capture record to `status: "ready"` with `width`, `height`, `output_path`, `completed_at`, broadcasts SSE `capture_updated`, and returns HTTP `200`.
- **FR-C5 (Honest visual inspection metadata & CLI `canvas capture`):**
  - `record_visual_inspection(repo, capture_id, *, host_image_tool, notes="")` runs under `CanvasStore(repo).lock()`:
    - When `host_image_tool` is omitted, empty, or `"none"`, records `visual_inspection = {"status": "unavailable", "host_image_tool": None, "notes": notes or "host lacks image input; visual inspection not claimed", "bdd_acceptance": False}` without claiming visual review.
    - When `host_image_tool` is a non-empty tool name (other than `"none"`): requires non-empty `notes.strip()` describing visual findings (`CaptureError` `400` if empty), requires `rec["status"] == "ready"` and `Path(rec["output_path"]).is_file()`, and requires live `graph.json` STILL matches `rec["revision"]` and `rec["document_hash"]` (`CaptureConflictError` `409` otherwise), then records `visual_inspection = {"status": "inspected", "host_image_tool": tool, "inspected_at": <utc>, "notes": notes[:2000], "bdd_acceptance": False}`.
  - `python3 -m canvas capture`:
    - `--inspect <capture_id> [--host-image-tool <name>] [--notes <text>]`: records visual inspection metadata on an existing capture record and prints JSON.
    - Otherwise requests a capture via the running server (`--view before|after`, `--revision`, `--hash`, `--timeout`, `--wait`/`--no-wait`, `--text-only`). Creation NEVER sets `visual_inspection.status = "inspected"` (`--text-only` marks `"unavailable"` after completion; default stays `"not_inspected"` until explicitly inspected via `--inspect`). If no server is running, NEVER launches a server or browser — prints JSON error with `"status": "unavailable"` and exits `1`. With `--no-wait`, returns `202 pending` immediately (exit `0`); with `--wait` (default), polls `GET /api/captures/<id>` until `ready` (exit `0`) or `failed`/`unavailable` (exit `1` with JSON error).

### 2. Safe Review Export & Context-Bound Schema-Validated Import (`canvas/capture.py`, `canvas/store.py`, `canvas/server.py`, `canvas/cli.py`)
- **FR-C6 (Strict secret, path, and hostile-markup scrubbing):**
  - `scrub_text(text, repo, extra_secrets=None)` strips:
    - Live secrets read from `.cascade/canvas/server.json` (`bearer_token`, `launch_secret`) plus any `extra_secrets` (including active `server.sessions` cookies on `GET /api/export`).
    - Token/cookie patterns (`Bearer <token>`, `bdd_canvas_session=<val>`, `launch=<val>`, `launch_secret=<val>`).
    - Local absolute paths: exact `os.path.realpath(repo)` and `os.path.abspath(repo)` plus `/(?:Users|home|private/var|private/tmp|var/folders|tmp|etc|opt|var|root|Volumes)/[^\s"'<>|]+`.
    - Active HTML/script/image vectors: `<script>...</script>`, `<iframe>...</iframe>`, `<object>...</object>`, `<embed...>`, `<img...>`, `<meta...>`, DOM event attributes (`\bon(?:error|load|click|focus|blur|mouseover|mouseenter|submit|input|change|keydown|keyup)\s*=`), active URI schemes (`javascript:`, `vbscript:`, `file:`, `data:text/html`, `data:image/svg+xml`), and remote Markdown images (`!\[[^\]]*\]\(\s*https?://[^)]+\)`) — without corrupting ordinary prose like `online=true` or `once=1`.
  - Export omits unattached repository file contents, omits raw `source_refs` file excerpts, and omits collection `stderr` unless `--include-stderr` is explicitly passed to CLI export (`GET /api/export` never includes stderr).
- **FR-C7 (JSON, Markdown, SVG, and PNG export via CLI `canvas export` & read-only `GET /api/export`):**
  - `export_review(repo, *, fmt, stage=None, slice_name=None, view="after", output=None, capture_id=None, include_stderr=False, extra_secrets=None)`:
    - `json`: produces schema-v1 JSON bundle (`export_schema_version: 1`, `exported_at`, `provenance` with `repo_name`, `branch`, `hop`, `stage`, `slice`, `graph_revision`, `graph_document_hash`, `feedback_revision`, `feedback_document_hash`, `evidence_fingerprint`, `evidence_freshness`, `bdd_acceptance: False`, scrubbed `graph`, scrubbed `feedback`, and scrubbed `evidence` summary).
    - `md`: renders clean Markdown summary with provenance header, evidence freshness, reconciliation status, Before/After component & edge tables, and anchored threads/messages (including orphan markers), all scrubbed.
    - `svg`: generates pure deterministic XML/SVG from validated graph fields (`xml.sax.saxutils.escape` on all text after scrubbing, fitted `viewBox` covering all nodes including negative/far coordinates, zero `<script>`, zero `<foreignObject>`, zero remote `href`, zero `on*` attributes) with a top provenance/freshness banner (`stage/slice • view • rev N • hash • evidence: <freshness>`).
    - `png`: requires a `ready` capture (explicit `capture_id` or latest `ready` capture for `stage`/`slice`/`view`) whose `revision` AND `document_hash` STILL match the live graph (stale/missing captures fail with `409`/`404`), re-validates PNG bytes with `validate_png_bytes()` (which rejects `tEXt`/`iTXt`/`zTXt`), and writes atomically to `output` (`canvas export --format png --output <file>`).
  - `GET /api/export?format=<json|md|svg>[&view=before|after]`: strictly read-only authenticated endpoint passing `extra_secrets=list(server_ref.sessions)`, returning scrubbed JSON (`application/json`), Markdown (`text/markdown; charset=utf-8`), or SVG (`image/svg+xml; charset=utf-8`) with `CSP_HEADER` and `X-Content-Type-Options: nosniff` (`400` on invalid `format` or `view`, `404` when no graph is published).
- **FR-C8 (Context-bound schema-validated JSON import & lossless round-trip via `canvas import` & `CanvasStore.import_review_docs()`):**
  - `python3 -m canvas import --file <path> --context <context.json> [--stage S --slice L]`:
    - Requires `--context <context.json>` (containing previously inspected `repo_id`, `branch`, `hop`, `stage`, `slice`, `graph_revision`, `graph_hash`, `feedback_revision`, `feedback_hash`) to enforce optimistic concurrency (`409` on stale revision/hash or context mismatch without clobbering either file).
    - Refuses direct-to-disk import while `CanvasServer` is running (`read_server_info(repo) is not None` -> exit `1` with `status: 409`, preventing a second active writer).
  - `import_review(repo, raw_bytes, *, expected_context, base_graph_revision, base_graph_hash, base_feedback_revision, base_feedback_hash, stage=None, slice_name=None)`:
    - Enforces `len(raw_bytes) <= MAX_IMPORT_BYTES` (`10 MiB`, `CaptureTooLargeError`), strict JSON parsing (`parse_strict_json`), exact top-level allowlist (`{"export_schema_version", "exported_at", "provenance", "graph", "feedback", "evidence"}`, requiring `export_schema_version`, `provenance`, `graph`, `feedback`), and strict `int` `export_schema_version == 1`.
    - Validates ALL of `graph` AND `feedback` upfront BEFORE acquiring lock or writing EITHER file (so no partial overwrite can ever occur):
      - `graph`: passes `validate_graph()`, serialized size `<= MAX_GRAPH_BYTES`, and every item in every node's `source_refs` is a `dict` with repo-relative `path: str` (no leading `/`, no `..`, no sensitive segment) and valid optional `start_line`/`end_line` (strict positive ints).
      - `feedback`: serialized size `<= MAX_FEEDBACK_MUTATION_BYTES` (`2 MiB`), strict `int` `schema_version == 1`, valid `threads` (unique IDs, valid `view`/`anchor_kind`/`state`, non-empty `messages` with unique IDs, valid `author_role`, bounded `body <= 64 KiB`, strict int `observed_graph_revision`), valid `acknowledgments` (list of dicts with `id`, `agent_label`, non-negative strict int `feedback_revision`, `feedback_hash: str`, `message_ids: list[str]`, `acknowledged_at: str`), and **delivery-status neutralization**: any imported `"queued"`, `"received"`, or `"investigating"` message status is rewritten to `"imported"` (rejecting unknown statuses outside `{"queued", "received", "investigating", "answered", "cancelled", "failed", "saved_disconnected", "imported"}`) so importing a bundle can NEVER cause `_reconcile_canonical_to_outbox()` to trigger an unsolicited native agent turn!
      - Hostile-content scan across ALL strings in `graph` and `feedback` rejects `<script`, `<iframe`, `<svg`, `<object`, `<embed`, `<img`, `<meta`, `javascript:`, `vbscript:`, `file:`, `data:text/html`, `data:image/svg+xml`, `\bon[a-z]+\s*=`, and remote Markdown images `!\[[^\]]*\]\(\s*https?://`.
    - Calls `CanvasStore.import_review_docs(...)` under a single `self.lock()` verifying BOTH `graph.json` (`base_graph_revision`/`base_graph_hash`) AND `feedback.json` (`base_feedback_revision`/`base_feedback_hash`) + `expected_context` BEFORE atomically writing both documents, preserving exact node/edge IDs, `source_refs`, thread IDs, anchors, message IDs/history, and `acknowledgments`, setting `reconciliation.status: "human_proposed"`, reconciling `orphaned` against the imported graph, and keeping `bdd_acceptance: False`.

### 3. Browser Capture & Export Client (`canvas/public/export.js`, `index.html`, `review.js`, `style.css`)
- **FR-C9 (Safe static capture & export UI with CSP-compliant rasterizer & fitted `viewBox`):**
  - `STATIC_FILES` serves `"/export.js": ("export.js", "application/javascript; charset=utf-8")` with `CSP_HEADER` and `X-Content-Type-Options: nosniff`.
  - Add `<section id="export-panel" class="panel">` with `#export-status`, `#btn-export-json`, `#btn-export-md`, `#btn-export-svg` and `<script src="/export.js" defer></script>` in `canvas/public/index.html`.
  - `canvas/public/export.js` exposes `window.CanvasExport = { init, buildSvg, handleCaptureRequest, exportFormat, setRasterizer }` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero `eval`, zero inline handlers, never claiming BDD acceptance).
  - `review.js` initializes `CanvasExport.init({ getState: () => state, reload: loadSnapshot })` in `bootstrap()` and listens for SSE `'capture_requested'` events, dispatching them to `window.CanvasExport.handleCaptureRequest()`.
  - `buildSvg(state, view)`:
    - Scrubs tokens, cookies, launch secrets, and local absolute paths from rendered node/edge/title text before XML-escaping so exported PNGs never embed un-scrubbed secrets or local paths.
    - Computes exact bounding box across ALL nodes in `view` (including negative coordinates and coordinates `> 4096`), fits `viewBox` to include the top provenance/freshness header + every node/edge with padding, and outputs `1440×900` reference dimensions by default (scaling down proportionally to `<= 4096` px long edge when bounds exceed `4096` so zero nodes are clipped).
  - Default rasterizer renders SVG via `data:image/svg+xml;charset=utf-8,<encoded>` (compliant with `CSP_HEADER` `img-src 'self' data:` — NEVER `blob:` URLs!) onto a `<canvas>` and extracts base64 PNG from `canvas.toDataURL('image/png')`; `setRasterizer(fn)` allows headless tests to substitute custom error/oversize responses.
  - `handleCaptureRequest(req)`:
    - If `state.graph` is missing or its `revision`/`document_hash` lags `req`, calls `await api.reload()` once before re-checking; if still missing or mismatched, POSTs `{"failed_reason": "browser graph revision/hash mismatch"}` to `/api/captures/<id>/upload`.
    - Checks rasterized dimensions `<= 4096` and POSTs `{"rendered_revision", "rendered_hash", "png_base64"}` to `/api/captures/<id>/upload`; on rasterization error, explicitly reports `failed_reason` and updates `#export-status`.
  - Clicking `#btn-export-json`, `#btn-export-md`, or `#btn-export-svg` fetches read-only `GET /api/export?format=<fmt>&view=<state.view>`, triggers a local Blob download, and updates `#export-status`.

### 4. Carryover Hardening (`t114 R2/R7/R8/R10`, `t115` initial `R1` & refreshed `R1/R2/R5`) & Docs
- **FR-C10 (`server.py` pause/resume flush hardening — `t115` refreshed `R1/R2/R5`):**
  - On `POST /api/agent/pause` and `POST /api/agent/resume`: return `409` when `resp is None` OR `"error" in resp` without calling `_poll_events_once()`. Only flush `_poll_events_once()` when `resp is not None and "error" not in resp`, wrapped in `try: ... except (StoreError, OSError): pass`.
- **FR-C11 (`editor.js` context-change stack reset — `t115` initial `R1`):**
  - Track `lastCtxKey` (`repo_id:branch:hop:stage:slice`) in `editor.js`; whenever `state.context` switches to a different context key, clear `undoStack` and `redoStack` and disable `#btn-undo`/`#btn-redo`.
- **FR-C12 (`evidence.py` & `cli.py` strictness & process-group timeout cleanup — `t114 R2/R7/R8/R10`):**
  - `evaluate_receipt_freshness()` enforces strict allowlists: `type(schema_version) is int and schema_version == 1`, `status in ("pass", "fail", "incomplete")`, `type(exit_code) is int`, `worktree_before` and `worktree_after` non-empty strings `!= "unknown"`, and `live["source_tree_fingerprint"]` non-empty string `!= "unknown"`.
  - `_read_collections()` uses `parse_constant=_reject_constant` and safe integer sorting (`_safe_ns`) so corrupt `collected_at_ns` or `NaN`/`Infinity` in one receipt never crashes `GET /api/evidence`.
  - `_read_source_snapshot()` guards structurally invalid `graph.json` (`views`, `views[vname]`, `nodes`, `source_refs` type checks) and catches `ForbiddenPathError`, and sets `matches_current_tree: bool(graph_fp) and fp != "unknown" and graph_fp == fp`.
  - `collect_evidence()` verifies `root.is_dir()` (raising `EvidenceError` if absent), runs `subprocess.Popen(..., start_new_session=True)`, and on timeout terminates the entire process group via `os.killpg(proc.pid, signal.SIGKILL)` before collecting output.
  - `cmd_evidence()` checks `args.collect is not None` so `--collect ""` fails with exit `1`.
- **FR-C13 (`USAGE.md §B30`):** Document C4 version-bound PNG capture (`bdd canvas capture`), honest visual inspection (`--inspect --host-image-tool --notes`), safe scrubbed export (`bdd canvas export --format json|md|svg|png`), and context-bound schema-validated import (`bdd canvas import --file ... --context ...`) for `t111–t116`.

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

- Request a full-diagram version-bound PNG (`bdd canvas capture`) tied to exact graph revision and `document_hash`, with locked conflict detection, strict PNG chunk validation, and honest host image-tool inspection metadata.
- Export scrubbed JSON, Markdown, SVG, and verified PNG review artifacts (`bdd canvas export` or browser export controls) and round-trip JSON bundles (`bdd canvas import --context ...`) preserving node/edge IDs, `source_refs`, `acknowledgments`, and thread anchors/history safely without triggering unsolicited agent turns.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t116_canvas_capture.sh`)

- **AC1 (Version-bound PNG capture lifecycle, strict chunk validation, auth/origin guards, 409 mid-render mutation, timeout & honest visual inspection):**
  - Auth/origin checks: unauthenticated (`401`), foreign Origin (`403`), and `?repo=`/`?path=` overrides (`403`) fail on `/api/captures` and `/api/export`.
  - Missing graph returns `404`; unknown keys/invalid `view`/`timeout_seconds`/`revision` return `400`; wrong `revision`/`document_hash` returns `409`; zero SSE clients returns `503` (`status: "unavailable"`, zero fallback processes).
  - Connected SSE client receives `capture_requested` and `POST /api/captures` returns `202 pending` with exact `revision`, `document_hash`, `evidence_fingerprint`, and live `evidence_freshness`.
  - Strict PNG validation rejects bad magic, bad IHDR CRC/type/interlace, forbidden `tEXt` metadata chunk, missing `IDAT`, trailing polyglot bytes, zero/oversize (`4097`) dimensions (`400`), and >16 MiB (`413`) without marking `ready`; valid `1440×900` PNG upload returns `200 ready` with verified `.cascade/canvas/captures/<id>.png`; `/upload` on invalid/missing capture ID returns `400`/`404`.
  - Mid-render graph mutation, mismatched `rendered_revision`/`rendered_hash`, and expired timeout return `409` and transition capture to `status: "failed"`; explicit `failed_reason` marks `failed`; CLI `--no-wait` returns `pending` and `--view before` captures Before view; offline CLI `canvas capture` returns `status: "unavailable"` (exit `1`).
  - Visual inspection: `--inspect --host-image-tool none` records `unavailable`; `--inspect --host-image-tool read_image` with empty `--notes` fails (`exit 1`); with findings `--notes` on a live-matching `ready` capture records `inspected` (`bdd_acceptance: False`); fails on stale/non-ready captures.
- **AC2 (Scrubbed JSON/Markdown/SVG/PNG export & read-only `GET /api/export`):**
  - Embeds live bearer token, active session cookie, launch secret, `Bearer` token, repo absolute path, `/Users/...`, `/etc/hosts`, `/tmp/...`, active `<script>`/`<iframe>`/`<object>`/`onerror=`/`javascript:`/`data:image/svg+xml`/remote Markdown image `![x](https://evil.example/a.png)`, benign `online=true` prose, and evidence receipt with `stderr`.
  - `GET /api/export?format=json|md|svg` and `canvas export --format json|md|svg` scrub ALL secrets/cookies/paths/hostile vectors/default stderr while preserving benign `online=true`, provenance (`revision`, `document_hash`, `evidence_fingerprint`, `evidence_freshness`, `bdd_acceptance: False`), and valid SVG without `<foreignObject>`.
  - `canvas export --format png` exports verified live-matching ready PNG and refuses stale captures after graph edits (`exit 1`); `GET /api/export` rejects bad `format`/`view` (`400`) and missing graph (`404`); `GET /export.js` returns `200` with CSP.
- **AC3 (Context-bound schema-validated JSON round-trip import, queue neutralization & hostile rejection):**
  - Export JSON from slice `s1` (with `source_refs`, Before/After nodes/edges, open queued human message, answered/resolved thread, orphaned thread, and `acknowledgments`).
  - Import into `s2` with `canvas import --file bundle.json --context ctx_s2.json --stage 05b --slice s2`: preserves exact node/edge IDs, `source_refs`, thread IDs, anchors, message IDs/history, `orphaned`, and `acknowledgments`; neutralizes imported `"queued"` human message to `"imported"` (never `"queued"`!); sets `reconciliation.status == "human_proposed"` and `bdd_acceptance == False`.
  - Stale `--context` returns `409` without clobbering `graph.json` OR `feedback.json`; running `CanvasServer` refuses direct CLI `canvas import` (`409`).
  - Rejects malformed JSON, `NaN`, unsupported version, unknown keys, duplicate node/edge/thread/message IDs, dangling edges, invalid state/delivery, empty messages, escaping `source_refs`, oversize feedback (>2 MiB) / file (>10 MiB), and hostile `<script>`/`javascript:`/`data:image/svg+xml`/`onerror=`/`![x](http://...)` without clobbering EITHER `graph.json` OR `feedback.json`.
- **AC4 (Browser capture/export UI, default CSP-safe `data:image/svg+xml` rasterizer, fitted `viewBox`, scrubbing & `editor.js` context-reset):**
  - `node tests/fixtures/t116/check_capture_export_ui.mjs canvas/public` verifies static hygiene, SVG scrubbing of secrets/paths before PNG rasterization, fitted `viewBox` enclosing negative `(-200, -100)` and far `(5200, 4800)` coordinates with `<= 4096` px output (`1440×900` default), default `<canvas>` rasterizer using `data:image/svg+xml;charset=utf-8,` (never `blob:`), SSE `capture_requested` reload-on-lag + upload + mismatch/oversize/error/missing-graph `failed_reason`, read-only export buttons, `editor.js` context-switch stack reset, and prior UI harnesses (`t112`, `t114`, `t115`).
- **AC5 (Carryover hardening — `t115` pause/resume + `_poll_lock`, `t114` evidence strictness + grandchild reaping — & `USAGE.md §B30` docs):**
  - `POST /api/agent/pause` & `/resume`: owner error dict -> `409` with 0 poll calls; `CorruptDocumentError`/`OSError` during flush -> still `200`; healthy `/resume` flushes real `turn_completed` (`batch_id` + `results`) to `cancelled`; contested `_poll_lock` serializes concurrent `_poll_events_once()` calls without overlap.
  - `canvas/evidence.py` & `cli.py`: strict `evaluate_receipt_freshness()` allowlists, `_read_collections()` survives non-int `collected_at_ns` & `NaN`, `_read_source_snapshot()` survives `{"views": []}`, `{"views": {"after": null}}`, `ForbiddenPathError`, and `"unknown" == "unknown"` (`matches_current_tree: False`), `collect_evidence()` rejects nonexistent `--repo` dir and reaps grandchild `sleep` PID via `os.killpg` on timeout, and `canvas evidence --collect ""` exits `1`.
  - `USAGE.md §B30` documents `t111–t116`, `canvas capture`, `canvas export`, and `canvas import`.

## Out of Scope

- Remote hosting, headless browser auto-installation/spawning, multiuser sync, telemetry, automatic promotion of captured images or imported bundles to BDD acceptance, and prompt-hook modifications.
