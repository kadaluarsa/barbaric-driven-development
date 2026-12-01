# Plan — `05b` `t113-canvas-hardening`

## Files to Modify

1. **`canvas/bridge.py`**
   - Include `"epoch": self.epoch` in `SessionBridge.events()` return payload.

2. **`canvas/store.py`**
   - Add `TooManyRequestsError(StoreError)` (`status_code = 429`).
   - Require `isinstance(obj, dict)` in `parse_strict_json()`.
   - Add optional `max_bytes: int | None = None` parameter to `CanvasStore._atomic_write()`, raising `PayloadTooLargeError` when serialized UTF-8 bytes exceed `max_bytes`; pass `max_bytes=MAX_GRAPH_BYTES` for `graph.json` writes in `write_graph()`.
   - Update `_sync_orphans_locked(sdir, stage, slice_name, graph)` to increment `fb_doc["context"]["revision"]` and refresh `fb_doc["context"]` via `self._live_context(stage, slice_name, new_rev)` when orphan flags change.
   - Update `CanvasStore.add_comment()` to accept optional `precheck=None` (invoked inside `mutator` under `store.lock()` after dedup and base checks) and set `thread["state"] = "answered" if author_role == "agent" else "open"`.
   - Update `CanvasStore.add_acknowledgment()` to reject non-int or negative `feedback_revision` with `ValidationError`.

3. **`canvas/publish.py`**
   - Import `MAX_GRAPH_BYTES` from `.store` and reject decoded `GRAPH_JSON_BASE64` payloads larger than `MAX_GRAPH_BYTES` with `CheckpointError` before `json.loads`.

4. **`canvas/context.py`**
   - Update `_check_sensitive_parts()` to match `FORBIDDEN_TOKENS` across every path segment (`any(tok in part for part in lower for tok in FORBIDDEN_TOKENS)`).
   - Add `_parse_line_bound(val, default)` rejecting booleans and non-integer values with `SourceRefError`.
   - Update `read_source_ref()` to check path syntax, traversal, repo containment, and sensitive segments first, then return `freshness: "missing"` when the target file does not exist (`not os.path.exists(target_real)`), and still reject non-files (e.g., directories) with `SourceRefError`.

5. **`canvas/server.py`**
   - Add `self._owner_epoch: str | None = None` and `self._submit_lock = threading.Lock()`.
   - Add `reconcile_needed` open-batch check to `_current_blocker()`.
   - Update `_reconcile_canonical_to_outbox()` to skip only `state == "resolved"` threads (reconciling queued human messages on `open` and `answered` threads).
   - Refactor `_dispatch_loop()` -> `_dispatch_once()` with `except (StoreError, OSError): pass`; stamp `dispatched_at`/`dispatch_ms` only when `tick` returns truthy `resp.get("dispatched")`.
   - Refactor `_event_pump_loop()` -> `_poll_events_once()` with `except (StoreError, OSError): pass`; reset `self._last_seq = 0` and immediately re-poll when `epoch` changes or `seq < self._last_seq`.
   - Update `_handle_completed_batch()` to persist terminal `delivery_status` for non-completed turns (`cancelled`, `interrupted`, `budget_exhausted`) and `unacknowledged` messages in `completed` turns, while continuing to extract checkpoints only on `completed` turns.
   - Reject missing/empty `Host` headers in `_check_host_and_origin()` (`403`).
   - Add `_safe_int(val, field, default=None)` helper; validate `Content-Length` safely (`400`) in `_read_json()` and use `_safe_int()` on `base_revision`, `observed_graph_revision`, and `feedback_revision` (required, no `-1` default).
   - Support `stage` and `slice` query params in `GET /api/feedback`.
   - Serialize connected `POST /api/feedback` (`action == "comment"`) with `self._submit_lock`, passing a `precheck` raising `TooManyRequestsError` into `store.add_comment()` so corrupt writes return `409`, duplicates return `200`, and concurrent 100-cap races return `429` without writing `feedback.json`.
   - In `POST /api/feedback/<id>/cancel`, persist `"cancelled"` to `feedback.json` only when `resp.get("status") == "cancelled"` (not `"cancelling"`).
   - Extract `CanvasServer.install_signal_handlers()` and call it from `canvas.server.main()`.

6. **`canvas/cli.py`**
   - Call `srv.install_signal_handlers()` in `cmd_serve --foreground`.
   - Forward `--stage` and `--slice` query params in `cmd_feedback()`.
   - Catch `StoreError` and `(UnsupportedHostError, OSError, ValueError, KeyError, RuntimeError)` in `main()` so every CLI command prints one clean JSON error line and exits `1` without tracebacks; remove redundant inner `except StoreError` blocks in `cmd_publish`/`cmd_acknowledge`/`cmd_reply`.

7. **`canvas/public/review.js`**
   - Handle non-2xx `/api/graph` (`404`/`500`) cleanly in `loadSnapshot()` without aborting `bootstrap()`/`connectEvents()`.
   - Add `renderContextMeta()`, `setView(v)` (toggling `.active` and `aria-selected`), and `scheduleReconnect()` (try/catch retry + clearing `#offline-banner` on recovery).
   - Listen for `checkpoint_error` SSE events and clear `#stream-preview` on `feedback_updated`.
   - Update `renderInspector()` `source_refs` matching to support truncated (>200-line), EOF-clamped, unbounded, and `missing` refs; guard `renderGraph()`, `renderInspector()`, and `handleSubmit()` when `!state.graph`.

8. **Operator Docs (`USAGE.md`, `README.md`, `INTEGRATION.md`)**
   - `USAGE.md`: append `### B30. Optional connected canvas review (t111–t113)`.
   - `README.md`: add one canvas row to `## Feature reference`.
   - `INTEGRATION.md`: add `## Optional canvas bridge`.

## Verification Strategy

- Frozen oracle: `tests/ac/t113_canvas_hardening.sh` + `tests/fixtures/t113/check_ui_hardening.mjs` (pinned via `tests/oracle.sh --write --run "bash tests/mutants.sh"`).
- Every added/modified branch in `canvas/` and `canvas/public/review.js` has direct assertions in the oracle so `bash tests/mutants.sh` kills 40/40 sampled mutants with 0 equivalent waivers.
- Full `bash tests/loop.sh` (`LOOP 6/6`: `t113_canvas_hardening.sh`, `mutants.sh`, `D1`, `lint.sh`, `enforcement.sh`, `regress.sh` including `t111` + `t112`).
