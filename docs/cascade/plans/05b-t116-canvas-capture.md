# 05b Plan — `t116-canvas-capture`

Spec: [../05b-t116-canvas-capture.md](../05b-t116-canvas-capture.md)

## Implementation steps (EXECUTE hop only)

1. **Create `canvas/capture.py` (FR-C1..FR-C8):**
   - Implement exception hierarchy (`CaptureError` 400, `CaptureNotFoundError` 404, `CaptureConflictError` 409, `CaptureTooLargeError` 413, `CaptureUnavailableError` 503).
   - Implement strict chunk-walking `validate_png_bytes(data: bytes) -> tuple[int, int]` verifying `<= 16 MiB`, PNG signature, every chunk's bounds and CRC32, valid `IHDR` fields (`1 <= w, h <= 4096`, valid bit_depth/color_type/compression/filter/interlace), rejection of `tEXt`/`iTXt`/`zTXt`, presence of `IDAT`, and exact trailing zero-length `IEND`.
   - Implement capture lifecycle helpers stored atomically under ignored `.cascade/canvas/captures/<id>.{json,png}`, synchronized under `CanvasStore(repo).lock()`:
     - `create_capture(...)` (binds exact live `revision`, `document_hash`, `evidence_fingerprint`, `evidence_freshness`, `view`, `timeout_seconds <= 15.0`; writes `unavailable` when `not browser_connected` without launching any browser/agent).
     - `get_capture(...)` (enforces expiration to `failed` under lock and recomputes live `evidence_fingerprint`/`evidence_freshness`).
     - `upload_capture(...)` (runs under `CanvasStore.lock()`, enforces pending state, supports `failed_reason`, verifies reported + live `revision`/`document_hash` returning `409` on mid-render edits, validates PNG bytes, writes PNG atomically, marks `ready`).
     - `record_visual_inspection(...)` (runs under `CanvasStore.lock()`; records explicit `unavailable` for text-only hosts or `inspected` with `bdd_acceptance: False` when a real tool + non-empty findings `notes` inspects a live-matching `ready` PNG).
   - Implement strict scrubbing (`scrub_text`, `_scrub_obj`) removing live `server.json` secrets (`bearer_token`, `launch_secret`), extra session cookies, `Bearer` tokens, `bdd_canvas_session=` cookies, `launch=`/`launch_secret=`, local absolute paths across common root prefixes, and active HTML/script/image/event vectors (without mangling benign prose like `online=true`).
   - Implement `render_graph_svg(...)` (scrubbed + XML-escaped + fitted `viewBox`), `render_review_markdown(...)`, `build_export_bundle(...)`, `export_review(...)` (`json`/`md`/`svg`/`png`), and `import_review(...)` (validating ALL of `graph`, `source_refs`, `feedback <= 2 MiB`, `acknowledgments`, hostile patterns, and neutralizing queued `delivery_status` -> `"imported"` BEFORE calling `CanvasStore.import_review_docs()`).
2. **Extend `canvas/store.py` (FR-C8):**
   - Add `CanvasStore.import_review_docs(stage, slice_name, *, graph, threads, acknowledgments, expected_context, base_graph_revision, base_graph_hash, base_feedback_revision, base_feedback_hash, edit_summary="imported review bundle") -> dict` executing under a single `self.lock()`: verifies `expected_context`, BOTH `graph.json` and `feedback.json` base revisions/hashes (`409` on any conflict before writing either file), writes `graph.json` (`reconciliation.status="human_proposed"`, `bdd_acceptance=False`), writes `feedback.json` preserving exact thread/message IDs, anchors, history, and `acknowledgments` while syncing `orphaned` against the imported graph, and returns summary metadata.
3. **Extend `canvas/server.py` (FR-C2..FR-C4, FR-C7, FR-C9, FR-C10):**
   - Add `"/export.js": ("export.js", "application/javascript; charset=utf-8")` to `STATIC_FILES`.
   - Add `CanvasServer.browser_client_count()` returning active SSE client count under `self.sse_lock`.
   - Add routes under `_require_api`:
     - `POST /api/captures` (`202` pending + SSE `capture_requested`, or `503` unavailable when 0 SSE clients, `409` on revision/hash mismatch, `404` if no graph, `400` on invalid payload).
     - `GET /api/captures/<id>` (`200` with live timeout & live freshness evaluation, `400`/`404` on bad/missing ID).
     - `POST /api/captures/<id>/upload` (`200` ready/failed + SSE `capture_updated`, `409` on stale/non-pending/mutated graph, `400`/`404`/`413` on invalid/missing/oversize upload).
     - `GET /api/export?format=json|md|svg[&view=before|after]` (strictly read-only scrubbed export passing `extra_secrets=list(server_ref.sessions)` with `CSP_HEADER`).
   - Harden `POST /api/agent/pause` and `/resume` (`t115` refreshed `R1/R2/R5`): return `409` without flushing on `None` or `"error" in resp`; wrap `_poll_events_once()` in `try/except (StoreError, OSError)`.
4. **Extend `canvas/cli.py` (FR-C5, FR-C7, FR-C8, FR-C12):**
   - Extend `_server_request()` (or helper `_server_request_raw()`) to preserve HTTP status codes cleanly for `202` and `503` capture responses.
   - Add `capture`, `export`, and `import` subcommands (`cmd_capture`, `cmd_export`, `cmd_import` requiring `--context` and refusing direct-to-disk import while `CanvasServer` is running).
   - Fix `cmd_evidence()` (`t114 R10`): check `if args.collect is not None:`.
5. **Harden `canvas/evidence.py` (FR-C12 / `t114 R2/R7/R8/R10`):**
   - Tighten `evaluate_receipt_freshness()` with strict type/status allowlists and `"unknown"` fingerprint checks.
   - Add `parse_constant=_reject_constant` and safe `_safe_ns()` sorting in `_read_collections()`.
   - Guard nested malformed `views` (`views`, `views[vname]`, `nodes`, `source_refs`) and catch `ForbiddenPathError`, plus `fp != "unknown"` in `_read_source_snapshot()`.
   - Verify `root.is_dir()` and reap process groups (`start_new_session=True` + `os.killpg`) on timeout in `collect_evidence()`.
6. **Create `canvas/public/export.js` and update `index.html`, `review.js`, `editor.js`, `style.css` (FR-C9, FR-C11):**
   - Implement `canvas/public/export.js` (`window.CanvasExport = { init, buildSvg, handleCaptureRequest, exportFormat, setRasterizer }`) with scrubbing before SVG rendering, fitted `viewBox` (including negative and >4096 coords), CSP-safe `data:image/svg+xml;charset=utf-8,` `<canvas>` default rasterizer, reload-once-on-lag in `handleCaptureRequest`, zero `innerHTML`, zero remote URLs, zero `eval`.
   - Wire `#export-panel`, `/export.js`, and SSE `capture_requested` in `index.html` and `review.js`.
   - Clear `undoStack`/`redoStack` in `editor.js` when `state.context` (`repo_id:branch:hop:stage:slice`) changes (`t115` initial `R1`).
   - Style `#export-panel` cleanly in `style.css`.
7. **Update `USAGE.md §B30` (FR-C13):**
   - Document C4 capture, honest visual-inspection metadata, scrubbed export, and context-bound schema-validated import (`t111–t116`).
8. **Verify & ship EXECUTE hop:**
   - Run `bash tests/goal.sh reset` and set the 6 validators in `docs/cascade/goal.md`.
   - Run `bash tests/ac/t116_canvas_capture.sh`, `bash tests/mutants.sh` (`40/40`, 0 waivers), `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`, and prior canvas suites (`t111`–`t115`).
   - Commit product changes, run `bash tests/enforcement.sh` in parallel with fresh `Switch Review Auditor (t116)`, commit verbatim switch review & dispositions (`SWITCH ok`), and advance `AUTOPILOT` to `GENERATE 10 audit`.
