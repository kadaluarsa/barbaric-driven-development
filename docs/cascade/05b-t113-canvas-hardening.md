# 05b Spec — `t113-canvas-hardening` (C1 Hardening & Operator Docs)

## Summary

Closes every deferred independent switch-review finding (`R2`–`R9`) from
[`05b-t112-canvas-review-switch-review.md`](05b-t112-canvas-review-switch-review.md) and documents the optional
connected canvas operator workflow in `USAGE.md`, `README.md`, and `INTEGRATION.md`, without changing core BDD
enforcement, `install.sh`, `.claude/hooks/`, or law `D1`.

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`, `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not modify `.claude/hooks/*`, `install.sh`, `tests/inv/*`, or any human-owned `<EDIT>` block.

## Before vs after

```mermaid
flowchart TD
    subgraph Before["Before (C1 baseline with deferred R2-R9 gaps)"]
        B_OWN["BridgeOwner restarts (seq resets to 0)"] -->|"stale _last_seq drops events"| B_PUMP["_event_pump_loop / _dispatch_loop (uncaught StoreError/OSError kills thread)"]
        B_SRV["CanvasServer HTTP/Store"] -->|"missing Host allowed, bare int() crashes, MAX_GRAPH_BYTES unenforced in store, feedback write races 100-cap"| B_FB["feedback.json (corrupt=500, follow-up stays answered, cancelling stuck, orphan sync keeps old rev)"]
        B_CTX["read_source_ref"] -->|"only checks leaf filename; missing file skipped; strict end_line match drops truncated refs"| B_UI["review.js (404/500 graph crashes before SSE, reconnect uncaught, stale #context-meta/#stream-preview/tabs)"]
        B_CLI["canvas CLI"] -->|"feedback ignores --stage/--slice, tracebacks leak, serve --foreground leaks files on SIGTERM"| B_DOCS["No operator docs in USAGE/README/INTEGRATION"]
    end
```

```mermaid
flowchart TD
    subgraph After["After (t113 hardened C1 + operator docs)"]
        A_OWN["BridgeOwner exposes epoch + seq"] -->|"epoch change or seq < _last_seq resets _last_seq to 0"| A_PUMP["_event_pump_loop / _dispatch_loop catch StoreError/OSError, skip reconcile_needed, stamp dispatched_at only on dispatched=True"]
        A_SRV["CanvasServer HTTP/Store"] -->|"missing Host=403, object-only JSON + safe int=400, 8 MiB MAX_GRAPH_BYTES in store+publish, negative ack rev=400, serialized 100-cap inside lock"| A_FB["feedback.json (corrupt write=409, human follow-up reopens answered, terminal cancelled/interrupted persisted, orphan sync bumps rev)"]
        A_CTX["read_source_ref"] -->|"blocks sensitive dirs (secrets/, credentials/), missing -> freshness: missing, safe int bounds, prefix/start_line UI match"| A_UI["review.js (404/500 empty-state still opens SSE, catch+retry clears #offline-banner, live #context-meta, tab aria-selected/.active, checkpoint_error SSE, clears #stream-preview)"]
        A_CLI["canvas CLI"] -->|"feedback forwards --stage/--slice, single-JSON errors in main(), SIGTERM handler in serve --foreground"| A_DOCS["USAGE.md §B30 + README.md row + INTEGRATION.md canvas section"]
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Daemon & loop resilience (`R2`, `R7`) | `BridgeOwner` restarts never silently drop events; transient store/IO errors cannot kill background threads; open batches surface `reconcile_needed` instead of spinning `tick`; `dispatched_at` measures real dispatches only. | Adds `epoch` field to `SessionBridge.events()` and a small lock/helper layer in `CanvasServer`. |
| Browser empty-state & live UX (`R3`, `R8`) | Opening canvas before the first graph checkpoint (`404`) or during corrupt disk state (`500`) keeps SSE alive so subsequent `graph_updated` and `checkpoint_error` events render live; reconnect errors keep retrying and clear `#offline-banner` on recovery. | Slight additional state handling in `canvas/public/review.js` (`graphError`, `scheduleReconnect`, `setView`). |
| Feedback & source/HTTP validation (`R4`, `R5`, `R6`) | Eliminates race conditions at the 100-item queue cap, aligns corrupt writes to `409`, persists terminal `cancelled`/`interrupted` outcomes, blocks sensitive directories (`secrets/`, `credentials/`), reports missing files cleanly, and enforces 8 MiB graph cap across HTTP/CLI/checkpoint paths. | Stricter validation rejects missing `Host`, non-object JSON roots, non-integer numeric fields, and negative `feedback_revision` with `403`/`400`. |
| CLI hygiene & operator docs (`R9`, docs) | Consistent single-JSON errors across all CLI subcommands, clean `SIGTERM` shutdown on `serve --foreground`, consistent `feedback.json` revision bump on orphan sync, and complete operator guidance in `USAGE.md`, `README.md`, and `INTEGRATION.md`. | Adds one section each to `USAGE.md` and `INTEGRATION.md` and one table row to `README.md`. |

## Requirements

### 1. Bridge & Server Resilience (`R2`, `R7`)
- **FR-H1 (Owner restart sequence reset):** `SessionBridge.events()` includes `"epoch": self.epoch`. `CanvasServer._poll_events_once()` tracks `self._owner_epoch` and resets `self._last_seq = 0` and immediately re-polls `since_seq: 0` whenever `epoch` changes or `ev_resp["seq"] < self._last_seq`.
- **FR-H2 (Background thread fault isolation):** `_dispatch_loop()` and `_event_pump_loop()` catch `(StoreError, OSError)` per iteration so transient disk/corruption errors never terminate the threads; normal operation resumes once the error clears.
- **FR-H3 (`reconcile_needed` blocker & accurate `dispatched_at`):** `CanvasServer._current_blocker()` checks `any(b["batch_id"] != self.active_batch_id for b in q.open_batches())` and returns `"reconcile_needed"`. `_dispatch_once()` stamps `dispatched_at` and `dispatch_ms` on latency entries only after `owner.request(..., {"op": "tick", ...})` returns truthy `resp.get("dispatched")`.

### 2. Browser UI Empty-State & Live UX (`R3`, `R8`, `R5` UI)
- **FR-H4 (Pre-graph 404 / corrupt 500 bootstrap):** `loadSnapshot()` handles non-2xx `/api/graph` (`404` or `500`) by setting `state.graph = null` and `state.graphError` instead of throwing, renders an empty SVG and status message, and lets `bootstrap()` open `/api/events` so later `graph_updated` checkpoints render automatically.
- **FR-H5 (Reconnect loop resilience & recovery):** `es.onerror` schedules `scheduleReconnect()`, wrapping `loadSnapshot()` + `connectEvents()` in `try/catch`; failures keep `#offline-banner` visible and re-schedule retry; successful recovery hides `#offline-banner` (`hidden = true`).
- **FR-H6 (Header, tabs, alerts, stream clear):** `loadSnapshot()` populates `#context-meta` with live repo/branch/hop/stage/slice/revision metadata; switching Before/After tabs updates both `.active` class and `aria-selected` (`"true"`/`"false"`); `connectEvents()` listens for `checkpoint_error` (triggering snapshot refresh into `#drawer-alerts`) and clears `#stream-preview` on `feedback_updated`.
- **FR-H7 (Inspector truncated/clamped/unbounded source matching):** `renderInspector()` matches `node.source_refs` against `state.context.source_refs` by `path`, `start_line === (ref.start_line || 1)`, and `ref.end_line == null || r.end_line <= ref.end_line`, rendering truncated (>200-line), EOF-clamped, unbounded, and `freshness: "missing"` refs without silent drops.

### 3. Feedback, Source & HTTP/Store Validation (`R4`, `R5`, `R6`)
- **FR-H8 (Serialized 100-item capacity & corrupt feedback write `409`):** `CanvasServer` serializes connected `POST /api/feedback` (`action: "comment"`) submissions with `self._submit_lock` and passes a pre-commit capacity check callback (`precheck`) into `CanvasStore.add_comment()` so duplicate `client_request_id` checks and corrupt-file detection (`CorruptDocumentError` → `ConflictError` `409`) run inside `store.lock()` before checking `outstanding_count(sl) >= MAX_OUTSTANDING_PER_SLICE` (raising `TooManyRequestsError`, HTTP `429`) and before writing `feedback.json` or calling `queue.submit()`.
- **FR-H9 (Human follow-up on `answered` thread):** `CanvasStore.add_comment()` sets `thread["state"] = "answered" if author_role == "agent" else "open"`, and `CanvasServer._reconcile_canonical_to_outbox()` skips only `resolved` threads so human follow-ups on `answered` threads are always open and reconciled into the outbox.
- **FR-H10 (Terminal cancel & interrupted persistence):** `POST /api/feedback/<id>/cancel` persists `"cancelled"` in `feedback.json` only when `resp.get("status") == "cancelled"` (never writing non-spec `"cancelling"`). `_handle_completed_batch()` handles both `completed` turns (persisting `"answered"` replies and `"unacknowledged"` statuses + checkpoint extraction) and non-completed turns (`cancelled`, `interrupted`, `budget_exhausted`), persisting each result's terminal `delivery_status` in `feedback.json` before broadcasting `feedback_updated`.
- **FR-H11 (Sensitive directory segments & `freshness: "missing"`):** `_check_sensitive_parts()` checks `FORBIDDEN_TOKENS` (`id_rsa`, `id_ed25519`, `secret`, `credentials`) across every path segment (not just leaf filename). `read_source_ref()` checks path syntax, traversal, containment, and sensitive segments first, then returns `{"path", "start_line", "end_line", "excerpt": "", "sha256": "", "freshness": "missing", "truncated": False}` when the target file does not exist, and validates `start_line`/`end_line` via safe integer parsing (raising `SourceRefError` instead of uncaught `ValueError`).
- **FR-H12 (Strict HTTP & store validation):**
  - `_check_host_and_origin()` rejects missing or empty `Host` headers with `403`.
  - `parse_strict_json()` requires a JSON object root (`dict`), returning `400` on arrays/primitives.
  - HTTP handlers validate `Content-Length` and integer body fields (`base_revision`, `observed_graph_revision`, `feedback_revision`) with safe integer coercion returning `400` on non-int/boolean/negative `Content-Length`.
  - `CanvasStore._atomic_write(..., max_bytes=MAX_GRAPH_BYTES)` enforces 8 MiB `MAX_GRAPH_BYTES` directly on `write_graph()` (covering HTTP, stopped-server CLI `canvas publish`, and checkpoint publication), and `extract_graph_payload()` rejects decoded payloads exceeding `MAX_GRAPH_BYTES` with `CheckpointError`.
  - `CanvasStore.add_acknowledgment()` rejects negative or non-integer `feedback_revision` with `ValidationError` (`400`), and `POST /api/feedback/acknowledgments` requires `feedback_revision` rather than defaulting to `-1`.

### 4. CLI Hygiene, Orphan Revision Bump & Operator Docs (`R9`, Docs)
- **FR-H13 (`canvas feedback` `--stage`/`--slice` forwarding):** `GET /api/feedback` honors validated `stage` and `slice` query parameters, and `cmd_feedback()` forwards `--stage`/`--slice` when communicating with a running server.
- **FR-H14 (Single-JSON CLI errors & `serve --foreground` `SIGTERM`):** `canvas.cli.main()` catches `StoreError` and `(UnsupportedHostError, OSError, ValueError, KeyError, RuntimeError)` and outputs a single JSON `{"error": ...}` object with exit code `1`. `CanvasServer.install_signal_handlers()` is shared by `canvas.server.main()` and `cmd_serve --foreground` so `SIGTERM`/`SIGINT` removes `server.json` and `server.pid` and releases `server.lock`.
- **FR-H15 (Orphan sync revision bump):** `CanvasStore._sync_orphans_locked()` increments `feedback.json`'s `context.revision` and updates `context` whenever orphan flags change.
- **FR-H16 (Operator documentation):**
  - `USAGE.md`: add `### B30. Optional connected canvas review (t111–t113)` documenting probe, start/connect/serve/serve-stop, context/publish/feedback/acknowledge/reply/ask, pause/resume/reconcile/approve/cancel/stop, loopback security, and BDD governance boundaries.
  - `README.md`: add one row to `## Feature reference` referencing `USAGE.md#b30-optional-connected-canvas-review-t111t113`.
  - `INTEGRATION.md`: add `## Optional canvas bridge` explaining how canvas runs outside Layers 0–2 without weakening any layer (`I18`) or modifying `.claude/hooks/`.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t113_canvas_hardening.sh`)

- **AC1 (Bridge/server resilience):** Owner restart resets `_last_seq` on epoch change and seq drop without dropping events; transient `StoreError`/`OSError` leaves `_dispatch_loop` and `_event_pump_loop` alive; open batches report `blocked_reason: "reconcile_needed"` on `GET /api/agent` and halt dispatch ticks; `batch_wait` ticks do not stamp `dispatched_at`, while real dispatches do.
- **AC2 (Browser UI hardening):** `node tests/fixtures/t113/check_ui_hardening.mjs canvas/public` verifies pre-graph `404` and corrupt `500` keep SSE alive and render subsequent `graph_updated`; reconnect timer survives a failing retry and clears `#offline-banner` upon recovery; `#context-meta` populates live context; Before/After tabs toggle `.active` and `aria-selected`; `checkpoint_error` SSE surfaces alerts in `#drawer-alerts`; `feedback_updated` clears `#stream-preview`; truncated (>200-line), EOF-clamped, unbounded, and `missing` `source_refs` render in `#inspector-sources`. Existing `tests/fixtures/t112/check_ui.mjs` also passes.
- **AC3 (Feedback, source & HTTP/store validation):** Concurrent `POST /api/feedback` at 99 outstanding messages yields exactly `[201, 429]` with no orphan write; corrupt `feedback.json` write returns `409`; human follow-up on `answered` thread sets `state == "open"` and legacy `answered` thread with queued message reconciles; in-flight cancel does not persist `"cancelling"` and persists `"cancelled"` on turn completion; interrupted turn persists `"interrupted"`; `secrets/api.txt` and `credentials/prod.json` raise `SourceRefError`; absent in-repo file returns `freshness: "missing"`; non-int line bounds raise `SourceRefError`; missing `Host` returns `403`; JSON array root / non-int `base_revision` / invalid `Content-Length` / negative or omitted `feedback_revision` return `400`; >8 MiB graph is refused by `CanvasStore.write_graph()` (stopped server) and `extract_graph_payload()`.
- **AC4 (CLI hygiene & orphan revision):** Running-server `canvas feedback --stage 05b --slice other` returns `other`'s feedback instead of active slice's; invalid CLI calls (`publish` missing file, corrupt JSON, `serve --foreground` lock busy) emit one valid JSON error line and exit `1` without tracebacks; `SIGTERM` to `serve --foreground` removes `server.json` and `server.pid`; deleting an anchored node bumps `feedback.json` `context.revision`.
- **AC5 (Operator docs & isolation):** `USAGE.md`, `README.md`, and `INTEGRATION.md` contain the documented optional canvas sections/links; `D1` prompt budget holds (`tests/inv/D1_context_budget.sh --grow 400`); `tests/lint.sh` passes.

## Out of Scope

- C2 BDD evidence collector (`t114-canvas-evidence`), C3 interactive graph editor (`t115-canvas-editor`), C4 PNG capture/export (`t116-canvas-capture`), prompt-hook changes, remote access.
