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
        B_OWN["BridgeOwner restarts (seq resets to 0)"] -->|"stale _last_seq drops events"| B_PUMP["_event_pump_loop / _dispatch_loop (uncaught StoreError/OSError kills thread; stamps dispatched_at on batch_wait)"]
        B_SRV["CanvasServer HTTP/Store"] -->|"missing Host allowed, bare int() crashes, MAX_GRAPH_BYTES unenforced in store, feedback write races 100-cap"| B_FB["feedback.json (corrupt=500, follow-up stays answered, cancelling stuck, orphan sync keeps old rev)"]
        B_CTX["read_source_ref"] -->|"only checks leaf filename; missing file skipped; strict end_line match drops truncated refs"| B_UI["review.js (404/500 graph crashes before SSE, reconnect uncaught, stale #context-meta/#stream-preview/tabs)"]
        B_CLI["canvas CLI"] -->|"feedback ignores --stage/--slice, tracebacks leak, serve --foreground leaks files on SIGTERM"| B_DOCS["No operator docs in USAGE/README/INTEGRATION"]
    end
```

```mermaid
flowchart TD
    subgraph After["After (t113 hardened C1 + operator docs)"]
        A_OWN["BridgeOwner exposes epoch + seq + batch_dispatched event"] -->|"epoch change or seq < _last_seq resets _last_seq to 0"| A_PUMP["_event_pump_loop / _dispatch_loop catch StoreError/OSError, skip reconcile_needed, stamp dispatched_at per batch_dispatched event"]
        A_SRV["CanvasServer HTTP/Store"] -->|"missing Host=403, object-only JSON + safe int=400, 8 MiB MAX_GRAPH_BYTES in store+publish, negative ack rev=400, serialized 100-cap + QueueOverflowError=429"| A_FB["feedback.json (corrupt write=409, human follow-up reopens answered, terminal cancelled/interrupted persisted, orphan sync bumps rev)"]
        A_CTX["read_source_ref"] -->|"blocks sensitive dirs (secrets/, credentials/), missing -> freshness: missing, safe int bounds, exact-then-truncated UI match"| A_UI["review.js (404/500 empty-state still opens SSE, catch+retry clears #offline-banner, live #context-meta, tab aria-selected/.active, checkpoint_error SSE, clears #stream-preview)"]
        A_CLI["canvas CLI"] -->|"feedback forwards --stage/--slice, single-JSON errors in main(), SIGTERM handler in serve --foreground"| A_DOCS["USAGE.md §B30 + README.md row + INTEGRATION.md canvas section"]
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Daemon & loop resilience (`R2`, `R7`) | `BridgeOwner` restarts never silently drop events; transient store/IO errors cannot kill background threads; open batches surface `reconcile_needed` via `GET /api/agent` instead of spinning `tick`; `batch_dispatched` events stamp `dispatched_at` on the exact dispatched messages strictly before deltas/completion. | Adds `epoch` and `batch_dispatched` events to `SessionBridge` and small fault-isolation helpers in `CanvasServer`. |
| Browser empty-state & live UX (`R3`, `R8`) | Opening canvas before the first graph checkpoint (`404`) or during corrupt disk state (`500`) keeps SSE alive so subsequent `graph_updated` and `checkpoint_error` events render live; reconnect errors keep retrying and clear `#offline-banner` on recovery. | Adds `graphError`, `scheduleReconnect`, `setView`, and null-safe `renderContextMeta` in `canvas/public/review.js`. |
| Feedback & source/HTTP validation (`R4`, `R5`, `R6`) | Serializes concurrent feedback writes and catches `QueueOverflowError` cleanly (`429`), aligns corrupt writes to `409`, persists terminal `cancelled`/`interrupted`/`unacknowledged` outcomes, blocks sensitive directories (`secrets/`, `credentials/`), reports missing files cleanly, and enforces 8 MiB graph cap across HTTP/CLI/checkpoint paths. | Stricter validation rejects missing `Host`, non-object JSON roots, non-integer/boolean numeric fields, and negative/omitted `feedback_revision` with `403`/`400`. |
| CLI hygiene & operator docs (`R9`, docs) | Consistent single-JSON errors across all CLI subcommands, clean `SIGTERM` shutdown on `serve --foreground`, consistent `feedback.json` revision bump on orphan sync, and complete operator guidance in `USAGE.md`, `README.md`, and `INTEGRATION.md`. | Adds one section each to `USAGE.md` and `INTEGRATION.md` and one table row to `README.md`. |

## Requirements

### 1. Bridge & Server Resilience (`R2`, `R7`)
- **FR-H1 (Owner restart sequence reset):** `SessionBridge.events()` includes `"epoch": self.epoch`. `CanvasServer._poll_events_once()` tracks `self._owner_epoch` and resets `self._last_seq = 0` and immediately re-polls `since_seq: 0` whenever `epoch` changes or `ev_resp["seq"] < self._last_seq` (while steady-state same-epoch `seq >= _last_seq` does not re-poll).
- **FR-H2 (Background thread fault isolation):** `_dispatch_loop()` and `_event_pump_loop()` delegate to `_dispatch_once()` and `_poll_events_once()` inside `try ... except (StoreError, OSError): pass` so transient disk/corruption errors never terminate the daemon threads.
- **FR-H3 (`reconcile_needed` blocker & batch-scoped `dispatched_at`):** `CanvasServer._current_blocker()` checks `any(b["batch_id"] != self.active_batch_id for b in q.open_batches())` and returns `"reconcile_needed"` (surfaced in `GET /api/agent`). `SessionBridge._dispatch()` emits a `batch_dispatched` stream event (`batch_id`, `turn_id`, `message_ids`) immediately after `start_turn()` succeeds (strictly before `text_delta` and `turn_completed`, and never on `batch_wait` or blocked ticks); `CanvasServer._poll_events_once()` stamps `dispatched_at` and `dispatch_ms` only for those `message_ids`.

### 2. Browser UI Empty-State & Live UX (`R3`, `R8`, `R5` UI)
- **FR-H4 (Pre-graph 404 / corrupt 500 bootstrap):** `loadSnapshot()` handles non-2xx `/api/graph` (`404` or `500`) by setting `state.graph = null` and `state.graphError` instead of throwing, renders an empty SVG and status message, and lets `bootstrap()` open `/api/events` so later `graph_updated` checkpoints render automatically. `handleSubmit()` guards `!state.graph || !state.selectedNodeId` cleanly without posting.
- **FR-H5 (Reconnect loop resilience & recovery):** `es.onerror` schedules `scheduleReconnect()`, wrapping `loadSnapshot()` + `connectEvents()` in `try/catch`; failures keep `#offline-banner` visible and re-schedule retry; successful recovery hides `#offline-banner` (`hidden = true`).
- **FR-H6 (Header, tabs, alerts, stream clear):** `renderContextMeta()` null-guards `el('context-meta')` (preserving compatibility with `t112/check_ui.mjs`) and populates live repo/branch/hop/stage/slice/revision metadata; switching Before/After tabs via `setView()` updates both `.active` class and `aria-selected` (`"true"`/`"false"`); `connectEvents()` listens for `checkpoint_error` (triggering snapshot refresh into `#drawer-alerts`) and clears `#stream-preview` on `feedback_updated`.
- **FR-H7 (Inspector exact-first + truncated/clamped/unbounded source matching):** `renderInspector()` matches `node.source_refs` against `state.context.source_refs` by checking an exact `(path, start_line, end_line)` match first when `ref.end_line != null`, falling back to `(path, start_line === (ref.start_line || 1))` with `ref.end_line == null || r.end_line <= ref.end_line`, rendering exact, truncated (>200-line), EOF-clamped, unbounded, and `freshness: "missing"` refs accurately.

### 3. Feedback, Source & HTTP/Store Validation (`R4`, `R5`, `R6`)
- **FR-H8 (Serialized 100-item capacity & corrupt feedback write `409`):** `CanvasServer` serializes connected `POST /api/feedback` (`action: "comment"`) submissions with `self._submit_lock`, passes a `precheck` callback raising `TooManyRequestsError` (`429`) into `CanvasStore.add_comment()` so duplicate `client_request_id` checks (`200`), corrupt-file detection (`CorruptDocumentError` → `ConflictError` `409`), and capacity checks (`outstanding_count(sl) >= MAX_OUTSTANDING_PER_SLICE`) execute inside `store.lock()` before writing `feedback.json`, and catches `QueueOverflowError` in `do_POST` as HTTP `429` if an external CLI write races with HTTP.
- **FR-H9 (Human follow-up on `answered` thread):** `CanvasStore.add_comment()` sets `thread["state"] = "answered" if author_role == "agent" else "open"`, and `CanvasServer._reconcile_canonical_to_outbox()` skips only `resolved` threads so human follow-ups on `answered` threads are always open and reconciled into the outbox while `resolved` threads remain skipped.
- **FR-H10 (Terminal cancel & interrupted persistence):** `POST /api/feedback/<id>/cancel` persists `"cancelled"` in `feedback.json` only when `resp.get("status") == "cancelled"` (never writing non-spec `"cancelling"`). `_handle_completed_batch()` handles `completed` turns (persisting `"answered"` replies, `"unacknowledged"` statuses, and extracting `GRAPH_JSON_BASE64` checkpoints) and non-completed turns (`cancelled`, `interrupted`, `budget_exhausted`), persisting each result's terminal `delivery_status` in `feedback.json` without extracting checkpoints, then broadcasting `feedback_updated`.
- **FR-H11 (Sensitive directory segments & `freshness: "missing"`):** `_check_sensitive_parts()` checks `FORBIDDEN_TOKENS` (`id_rsa`, `id_ed25519`, `secret`, `credentials`) across every path segment (not just leaf filename). `read_source_ref()` checks path syntax, traversal, repo containment, and sensitive segments first, returns `{"path", "start_line", "end_line", "excerpt": "", "sha256": "", "freshness": "missing", "truncated": False}` when the target file does not exist, rejects non-files (directories), and validates `start_line`/`end_line` via safe integer parsing rejecting booleans and non-integers with `SourceRefError`.
- **FR-H12 (Strict HTTP & store validation):**
  - `_check_host_and_origin()` rejects missing or empty `Host` headers with `403`.
  - `parse_strict_json()` requires a JSON object root (`dict`), returning `400` on arrays/primitives.
  - HTTP handlers validate `Content-Length` (non-int or negative → `400`) and integer body fields (`base_revision`, `observed_graph_revision`, `feedback_revision`) via `_safe_int()`, rejecting non-integers and booleans with `400`.
  - `CanvasStore._mutate_doc(..., max_bytes=...)` forwards `max_bytes` to `_atomic_write(..., max_bytes=...)`, and `write_graph()` passes `max_bytes=MAX_GRAPH_BYTES` (covering HTTP, stopped-server CLI `canvas publish`, and checkpoint publication); `extract_graph_payload()` rejects decoded payloads exceeding `MAX_GRAPH_BYTES` with `CheckpointError`.
  - `CanvasStore.add_acknowledgment()` rejects non-int, boolean, or negative `feedback_revision` with `ValidationError` (`400`), and `POST /api/feedback/acknowledgments` requires `feedback_revision` rather than defaulting to `-1`.

### 4. CLI Hygiene, Orphan Revision Bump & Operator Docs (`R9`, Docs)
- **FR-H13 (`canvas feedback` `--stage`/`--slice` forwarding):** `GET /api/feedback` honors validated `stage` and `slice` query parameters, and `cmd_feedback()` forwards `--stage` and `--slice` when communicating with a running server.
- **FR-H14 (Single-JSON CLI errors & `serve --foreground` `SIGTERM`):** `canvas.cli.main()` catches `StoreError` and `(UnsupportedHostError, OSError, ValueError, KeyError, RuntimeError)` and outputs a single JSON `{"error": ...}` object with exit code `1`. `CanvasServer.install_signal_handlers()` is shared by `canvas.server.main()` and `cmd_serve --foreground` so `SIGTERM`/`SIGINT` removes `server.json` and `server.pid` and releases `server.lock`.
- **FR-H15 (Orphan sync revision bump):** `CanvasStore._sync_orphans_locked()` increments `feedback.json`'s `context.revision` and updates `context` whenever orphan flags change.
- **FR-H16 (Operator documentation):**
  - `USAGE.md`: add `### B30. Optional connected canvas review (t111–t113)`.
  - `README.md`: add one row to `## Feature reference` referencing `USAGE.md#b30-optional-connected-canvas-review-t111t113`.
  - `INTEGRATION.md`: add `## Optional canvas bridge`.

## In scope this execute

- `canvas/bridge.py`
- `canvas/store.py`
- `canvas/publish.py`
- `canvas/context.py`
- `canvas/server.py`
- `canvas/cli.py`
- `canvas/public/review.js`
- `USAGE.md`
- `README.md`
- `INTEGRATION.md`
- `docs/cascade/goal.md`
- `docs/cascade/regress.md`

## Definition of done

- `bash tests/ac/t113_canvas_hardening.sh` exits `0` (`T113 AC all PASS`).
- `bash tests/mutants.sh` kills 100% of sampled mutants (`40/40`, 0 waivers).
- `bash tests/inv/D1_context_budget.sh --grow 400` exits `0` (`D1 GREEN`).
- `bash tests/loop.sh` exits `0` (`LOOP 6/6`: AC, mutants, D1, lint, enforcement, regress including `t111` and `t112`).
- `bash tests/scorecard.sh` reports `SCORECARD pass` with zero scope drift.

## What the user can do when this slice is done

- Start `bdd canvas serve` / `bdd canvas start --serve --open` even before any graph checkpoint exists (`404`) or when recovering from corrupt disk state (`500`) without losing live SSE updates or reconnect retries.
- Rely on hardened loopback HTTP/store/source validation, race-free 100-item capacity enforcement, clean single-JSON CLI errors, clean `SIGTERM` shutdown on `serve --foreground`, and complete operator docs in `USAGE.md`, `README.md`, and `INTEGRATION.md`.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t113_canvas_hardening.sh`)

- **AC1 (Bridge/server resilience):** `SessionBridge.events()` exposes `epoch`; owner restart resets `_last_seq` on `seq < _last_seq` alone (same epoch) AND on epoch change at equal `seq`, while steady-state same-epoch polls do not re-poll `since_seq: 0`; `_dispatch_loop` and `_event_pump_loop` deterministically survive both `StoreError` and `OSError` and reach a 3rd iteration; open batches surface `blocked_reason: "reconcile_needed"` via `GET /api/agent` (and halt dispatch ticks); `SessionBridge._dispatch()` emits `batch_dispatched` only on actual dispatch (never on `batch_wait`) and `_poll_events_once()` stamps `dispatched_at`/`dispatch_ms` only for that batch's `message_ids`.
- **AC2 (Browser UI hardening):** `node tests/fixtures/t113/check_ui_hardening.mjs canvas/public` verifies pre-graph `404` and corrupt `500` keep SSE alive and render subsequent `graph_updated`; submit guard blocks both `!state.graph` and graph-loaded-without-selection (`!state.selectedNodeId`); reconnect timer survives a failing retry and clears `#offline-banner` upon recovery; `#context-meta` populates live context; Before/After tabs toggle `.active` and `aria-selected`; `checkpoint_error` SSE surfaces alerts in `#drawer-alerts`; `feedback_updated` clears `#stream-preview`; exact-first + truncated/EOF-clamped/unbounded/missing `source_refs` render accurately (including two refs sharing `(path, start_line)` with different `end_line`s). Existing `tests/fixtures/t112/check_ui.mjs` also passes.
- **AC3 (Feedback, source & HTTP/store validation):** True concurrent `POST /api/feedback` race at 99 outstanding yields `[201, 409]` with exact 1 thread added and 100 outstanding; 101st submission returns `429` with zero `feedback.json` write and replay returns `200 duplicate: True`; `QueueOverflowError` from a racing external enqueue returns `429`; corrupt `feedback.json` write returns `409`; human follow-up on `answered` thread flips `state` to `"open"`; legacy `answered` thread with queued message reconciles while `resolved` thread with queued message is skipped; queued cancel writes `"cancelled"` immediately while in-flight cancel does not persist `"cancelling"` and terminal `cancelled`/`interrupted`/`unacknowledged`/`answered` + valid checkpoint vs non-completed checkpoint suppression all behave per spec with SSE `feedback_updated`; `secrets/api.txt`, `credentials/prod.json`, directories, repo-escaping symlinks, and non-int/bool line bounds raise `SourceRefError`, while existing valid files work and absent in-repo files return `freshness: "missing"`; missing `Host` returns `403`; JSON array root, bad/negative `Content-Length`, non-int/bool `base_revision`/`observed_graph_revision`/`feedback_revision` across `PUT /api/graph`, `POST /api/feedback` (`comment`/`resolve`/`reopen`), and `POST /api/feedback/acknowledgments` return `400` while valid calls succeed; >8 MiB graph is refused by `CanvasStore.write_graph()` and `extract_graph_payload()` (while small valid `GRAPH_JSON_BASE64` decodes cleanly).
- **AC4 (CLI hygiene & orphan revision):** Running-server `canvas feedback --stage 06 --slice s2` (distinct stage AND slice) returns `06-s2`'s feedback; CLI error paths covering `OSError` (missing file), `ValueError` (corrupt JSON), `KeyError` (missing context key), `StoreError` (invalid graph schema on stopped server), and `RuntimeError` (busy lock on `serve --foreground`) emit one valid JSON error object and exit `1` without tracebacks; `SIGTERM` to `serve --foreground` removes `server.json` and `server.pid`; deleting an anchored node bumps `feedback.json` `context.revision`.
- **AC5 (Operator docs & isolation):** `USAGE.md`, `README.md`, and `INTEGRATION.md` contain the documented optional canvas sections/links.

## Out of Scope

- C2 BDD evidence collector (`t114-canvas-evidence`), C3 interactive graph editor (`t115-canvas-editor`), C4 PNG capture/export (`t116-canvas-capture`), prompt-hook changes, remote access.
