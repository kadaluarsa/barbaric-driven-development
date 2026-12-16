# Plan — `05b` `t113-canvas-hardening`

## Files to Modify

1. **`canvas/bridge.py`**
   - Include `"epoch": self.epoch` in `SessionBridge.events()`.
   - In `SessionBridge._dispatch()`, emit `self._record_event("batch_dispatched", batch_id=bid, turn_id=active.turn_id, message_ids=list(mids))` inside `with self.state_lock:` right after `adapter.start_turn()` succeeds (strictly before `text_delta` and `turn_completed`, and never on `batch_wait` or blocked ticks).

2. **`canvas/store.py`**
   - Add `TooManyRequestsError(StoreError)` (`status_code = 429`).
   - Require `isinstance(obj, dict)` in `parse_strict_json()`.
   - Add optional `max_bytes: int | None = None` to `_atomic_write()` and forward it through `_mutate_doc(..., max_bytes: int | None = None)`; pass `max_bytes=MAX_GRAPH_BYTES` in `write_graph()`.
   - Update `_sync_orphans_locked(sdir, stage, slice_name, graph)` to increment `fb_doc["context"]["revision"]` and refresh `fb_doc["context"]` via `self._live_context(stage, slice_name, new_rev)` when orphan flags change.
   - Update `add_comment()` to accept optional `precheck=None` (invoked inside `mutator` under `store.lock()` after dedup and base checks) and set `thread["state"] = "answered" if author_role == "agent" else "open"`.
   - Update `add_acknowledgment()` to reject non-int, boolean, or negative `feedback_revision` with `ValidationError`.

3. **`canvas/publish.py`**
   - Import `MAX_GRAPH_BYTES` from `.store` and reject decoded `GRAPH_JSON_BASE64` payloads larger than `MAX_GRAPH_BYTES` with `CheckpointError` before `json.loads`.

4. **`canvas/context.py`**
   - Update `_check_sensitive_parts()` to match `FORBIDDEN_TOKENS` across every path segment.
   - Add `_parse_line_bound(val, default)` rejecting booleans and non-integers with `SourceRefError`.
   - Update `read_source_ref()` to check path syntax, traversal, repo containment, and sensitive segments first; return `freshness: "missing"` when `not os.path.exists(target_real)`; reject non-files (directories) with `SourceRefError`.

5. **`canvas/server.py`**
   - Import `QueueOverflowError` from `.queue`, `TooManyRequestsError` and `ValidationError` from `.store`.
   - Add `self._owner_epoch: str | None = None` and `self._submit_lock = threading.Lock()`.
   - Add `reconcile_needed` open-batch check to `_current_blocker()`.
   - Update `_reconcile_canonical_to_outbox()` to skip only `state == "resolved"` threads.
   - Refactor `_dispatch_loop()` -> `_dispatch_once()` with `except (StoreError, OSError): pass`; remove premature `dispatched_at` stamping from `_dispatch_once()`.
   - Refactor `_event_pump_loop()` -> `_poll_events_once()` with `except (StoreError, OSError): pass`; reset `self._last_seq = 0` and immediately re-poll when `epoch` changes or `seq < self._last_seq`; handle `batch_dispatched` events by stamping `dispatched_at`/`dispatch_ms` only on the event's `message_ids`.
   - Update `_handle_completed_batch()` to persist terminal `delivery_status` on non-completed turns (`cancelled`, `interrupted`, `budget_exhausted`) without extracting checkpoints, and on `completed` turns persist `answered` replies + `unacknowledged` statuses + checkpoint extraction, then broadcast `feedback_updated`.
   - Reject missing/empty `Host` headers in `_check_host_and_origin()` (`403`).
   - Add `_safe_int(val, field, default=None)` helper rejecting booleans and non-integers (`400`); validate `Content-Length` safely (`400`, including negative values) in `_read_json()`; use `_safe_int()` on `base_revision`, `observed_graph_revision`, and required `feedback_revision`.
   - Honor validated `stage` and `slice` query parameters in `GET /api/feedback`.
   - Serialize connected `POST /api/feedback` (`action == "comment"`) with `self._submit_lock`, pass capacity `precheck` raising `TooManyRequestsError` into `store.add_comment()`, and catch `QueueOverflowError` in `do_POST` as HTTP `429`.
   - In `POST /api/feedback/<id>/cancel`, persist `"cancelled"` only when `resp.get("status") == "cancelled"`.
   - Extract `CanvasServer.install_signal_handlers()` and call it from `canvas.server.main()`.

6. **`canvas/cli.py`**
   - Call `srv.install_signal_handlers()` in `cmd_serve --foreground`.
   - Forward `--stage` and `--slice` query params in `cmd_feedback()`.
   - Catch `StoreError` and `(UnsupportedHostError, OSError, ValueError, KeyError, RuntimeError)` in `main()` to emit a single JSON `{"error": ...}` line and exit `1`; remove duplicate inner `except StoreError` blocks in `cmd_publish`/`cmd_acknowledge`/`cmd_reply`.

7. **`canvas/public/review.js`**
   - Handle non-2xx `/api/graph` (`404`/`500`) cleanly in `loadSnapshot()` without aborting `bootstrap()`/`connectEvents()`.
   - Add null-guarded `renderContextMeta()`, `setView(v)` (toggling `.active` and `aria-selected`), and `scheduleReconnect()` (try/catch retry + hiding `#offline-banner` on recovery).
   - Listen for `checkpoint_error` SSE events and clear `#stream-preview` on `feedback_updated`.
   - Update `renderInspector()` to check exact `(path, start_line, end_line)` match first before falling back to `(path, start_line === (ref.start_line || 1))` with `ref.end_line == null || r.end_line <= ref.end_line`; guard `renderGraph()`, `renderInspector()`, and `handleSubmit()` (`!state.graph || !state.selectedNodeId`).

8. **Operator Docs (`USAGE.md`, `README.md`, `INTEGRATION.md`)**
   - `USAGE.md`: append `### B30. Optional connected canvas review (t111–t113)`.
   - `README.md`: add one canvas row to `## Feature reference`.
   - `INTEGRATION.md`: add `## Optional canvas bridge`.
