# 05b Plan — `t116-canvas-capture`

Spec: [../05b-t116-canvas-capture.md](../05b-t116-canvas-capture.md)

## Implementation steps (EXECUTE hop only)

1. **Create `canvas/capture.py` (FR-C1..FR-C8):**
   - Implement exception hierarchy (`CaptureError` 400, `CaptureNotFoundError` 404, `CaptureConflictError` 409, `CaptureTooLargeError` 413, `CaptureUnavailableError` 503).
   - Implement `validate_png_bytes(data: bytes) -> tuple[int, int]` validating `<= 16 MiB`, PNG magic, 13-byte `IHDR` chunk + CRC32, `1 <= w, h <= 4096`, and trailing `IEND` chunk.
   - Implement capture lifecycle helpers stored atomically under ignored `.cascade/canvas/captures/<id>.{json,png}`:
     - `create_capture(...)` (binds exact live `revision`, `document_hash`, `evidence_freshness`, `view`, `timeout_seconds <= 15.0`; writes `unavailable` when `not browser_connected` without launching any browser/agent).
     - `get_capture(...)` (enforces expiration to `failed` when `now >= expires_at_epoch`).
     - `upload_capture(...)` (enforces pending state, supports `failed_reason`, verifies reported + live `revision`/`document_hash` returning `409` on mid-render edits, validates PNG bytes, writes PNG atomically, marks `ready`).
     - `record_visual_inspection(...)` (records explicit `unavailable` for text-only hosts or `inspected` with `bdd_acceptance: False` when a real tool inspects a `ready` PNG).
   - Implement strict scrubbing (`scrub_text`, `_scrub_obj`) removing live server secrets, `Bearer` tokens, `bdd_canvas_session=` cookies, `launch=`/`launch_secret=`, local absolute paths, and active HTML/script/event vectors.
   - Implement `render_graph_svg(...)`, `render_review_markdown(...)`, `build_export_bundle(...)`, `export_review(...)` (`json`/`md`/`svg`/`png`), and `import_review(...)` (strict schema + hostile-content validation + `CanvasStore` atomic write preserving node/edge IDs and thread anchors/history).
2. **Extend `canvas/store.py` (FR-C8):**
   - Add `CanvasStore.import_feedback(stage, slice_name, *, threads, acknowledgments=()) -> dict` under `self.lock()` that atomically persists validated imported threads/acknowledgments preserving exact IDs/anchors/messages, runs `_sync_orphans_locked()` against the current graph, bumps `feedback.json` revision, and returns `{"revision": ..., "document_hash": ..., "thread_count": ..., "bdd_acceptance": False}`.
3. **Extend `canvas/server.py` (FR-C2..FR-C4, FR-C7, FR-C9, FR-C10):**
   - Add `"/export.js": ("export.js", "application/javascript; charset=utf-8")` to `STATIC_FILES`.
   - Add `CanvasServer.browser_client_count()` returning active SSE client count under `self.sse_lock`.
   - Add routes:
     - `POST /api/captures` (`202` pending + SSE `capture_requested`, or `503` unavailable when 0 SSE clients, `409` on revision/hash mismatch, `404` if no graph, `400` on invalid payload).
     - `GET /api/captures/<id>` (`200` with live timeout evaluation, `400`/`404` on bad/missing ID).
     - `POST /api/captures/<id>/upload` (`200` ready/failed + SSE `capture_updated`, `409` on stale/non-pending/mutated graph, `400`/`413` on invalid/oversize PNG).
     - `GET /api/export?format=json|md|svg[&view=before|after]` (strictly read-only scrubbed export with `CSP_HEADER`).
   - Harden `POST /api/agent/pause` and `/resume` (`t115 R1/R2`): return `409` without flushing on `None` or `"error" in resp`; wrap `_poll_events_once()` in `try/except (StoreError, OSError)`.
4. **Extend `canvas/cli.py` (FR-C5, FR-C7, FR-C8, FR-C12):**
   - Extend `_server_request()` to expose raw status/data cleanly for `202` and `503` capture responses.
   - Add `capture`, `export`, and `import` subcommands (`cmd_capture`, `cmd_export`, `cmd_import`).
   - Fix `cmd_evidence()` (`t114 R10`): check `if args.collect is not None:`.
5. **Harden `canvas/evidence.py` (FR-C12 / `t114 R2/R7/R8/R10`):**
   - Tighten `evaluate_receipt_freshness()` with strict type/status allowlists and `"unknown"` fingerprint checks.
   - Add `parse_constant=_reject_constant` and safe `_safe_ns()` sorting in `_read_collections()`.
   - Guard malformed `views` and `ForbiddenPathError` plus `fp != "unknown"` in `_read_source_snapshot()`.
   - Verify `root.is_dir()` and reap process groups (`start_new_session=True` + `os.killpg`) on timeout in `collect_evidence()`.
6. **Create `canvas/public/export.js` and update `index.html`, `review.js`, `editor.js`, `style.css` (FR-C9, FR-C11):**
   - Implement `canvas/public/export.js` (`init`, `buildSvg`, `handleCaptureRequest`, `exportFormat`) with zero `innerHTML` and zero remote URLs.
   - Wire `#export-panel`, `/export.js`, and SSE `capture_requested` in `index.html` and `review.js`.
   - Clear `undoStack`/`redoStack` in `editor.js` when `state.context` (`repo_id:branch:hop:stage:slice`) changes (`t115 R1`).
   - Style `#export-panel` cleanly in `style.css`.
7. **Update `USAGE.md §B30` (FR-C13):**
   - Document C4 capture, visual-inspection metadata, scrubbed export, and schema-validated import (`t111–t116`).
8. **Verify & ship EXECUTE hop:**
   - Run `bash tests/goal.sh reset` and set the 6 validators in `docs/cascade/goal.md`.
   - Run `bash tests/ac/t116_canvas_capture.sh`, `bash tests/mutants.sh` (`40/40`, 0 waivers), `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`, and prior canvas suites (`t111`–`t115`).
   - Commit product changes, run `bash tests/enforcement.sh` in parallel with fresh `Switch Review Auditor (t116)`, commit verbatim switch review & dispositions (`SWITCH ok`), and advance `AUTOPILOT` to `GENERATE 10 audit` (which runs `tests/loop.sh` cleanly once).
