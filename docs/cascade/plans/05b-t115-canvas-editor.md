# Plan — `05b` `t115-canvas-editor`

## Files to Create / Modify

1. **Modify `canvas/store.py`**
   - Extend `CanvasStore.write_graph()` with optional `author_role: str = "agent"`, `edit_summary: str = ""`, `reconcile: bool = False`, and include all three in `payload_hash` for strict idempotency.
   - Validate `author_role in AUTHOR_ROLES`, `isinstance(edit_summary, str)` with `len(edit_summary) <= 500`, `isinstance(reconcile, bool)`, and reject `author_role == "human" and reconcile` with `ForbiddenActionError` (`403`).
   - Compute server-managed `reconciliation` dict safely from `prev = cur_doc.get("reconciliation") if isinstance(cur_doc, dict) and isinstance(cur_doc.get("reconciliation"), dict) else {}` (`human_proposed` | `reconciled` | `unresolved_disagreement` | `agent_published`, always `bdd_acceptance: False`), write onto `graph.json`, and include `reconciliation`, `bdd_acceptance: False`, and `orphans_changed` in the returned result.
   - Return `bool` from `_sync_orphans_locked()` and propagate `orphans_changed` via a mutable `[False]` closure in `write_graph()`'s `after_write` callback (returning `{**res, "orphans_changed": orphans_changed[0]}`) so `_mutate_doc()` stays untouched and the server broadcasts `feedback_updated` ONLY when an edit actually orphans or un-orphans threads.

2. **Modify `canvas/server.py`**
   - Add `"/editor.js": ("editor.js", "application/javascript; charset=utf-8")` to `STATIC_FILES`.
   - Update `PUT /api/graph` to validate/forward `author_role`, `edit_summary`, `reconcile` into `write_graph()`, broadcast `graph_updated` (plus `feedback_updated` only when `orphans_changed` is true), and gate `maybe_auto_open()` to `author_role == "agent"`.
   - `t114 R5`: In `_dispatch_once()`, call `hello = self._owner_hello()` once and pass `hello` to `_current_blocker(hello)` so dead hosts (`host_alive is False`) stop dispatch ticks.
   - Serialize `_poll_events_once()` under `self._poll_lock` and flush `server_ref._poll_events_once()` on successful `POST /api/agent/pause` and `/resume` so buffered cancel completions persist before returning `200`.

3. **Modify `canvas/cli.py`**
   - Add optional `--reconcile` (`action="store_true"`) and `--edit-summary` (`default=""`) flags to `canvas publish`, forwarding them in both HTTP `PUT /api/graph` and stopped-server `CanvasStore.write_graph()`.

4. **Modify `canvas/context.py` and `canvas/evidence.py`**
   - In `canvas/context.py` (`t113 R7` + C3): initialize `reconciliation = None` before `if st and sl:`, set `reconciliation = g_doc.get("reconciliation")` when `g_doc is not None`, and return `"reconciliation": reconciliation`; enforce strict `type(val) is int` in `_parse_line_bound()`; block any path segment starting with `".env"` in `_check_sensitive_parts()`.
   - In `canvas/evidence.py` (`t114 R9`): catch `OSError` directly around `os.stat(path)` inside `_stat_sig()` and return `(st.st_ino, st.st_mtime_ns, st.st_ctime_ns, st.st_size)`.

5. **Create `canvas/public/editor.js` and update `canvas/public/{index.html,review.js,style.css}`**
   - Add `#editor-panel`, `#reconciliation-banner`, `#editor-status`, undo/redo buttons, node add/rename/delete controls, edge add/save/delete controls (`#btn-save-edge`), and `<script src="/editor.js" defer></script>` to `index.html`.
   - Implement `window.CanvasEditor = { init(api), render(state) }` in `canvas/public/editor.js` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero acceptance claims): pointer drag (with `viewBox` scale awareness) & keyboard arrow move (`preventDefault()`), add/rename/delete nodes in both `before`/`after` views (pruning incoming & outgoing incident edges), add/in-place-edit/delete labeled directed edges (`direct`/`async`/`unspecified`) preserving stable edge IDs, `<option>` population, draft-preserving render, undo/redo (`Ctrl+Z`/`Meta+Z`/`Ctrl+Y`/`Ctrl+Shift+Z`/`Meta+Shift+Z`, ignored in text inputs, updating stacks only after `2xx` `PUT /api/graph`) as new canonical revisions with strict `GRAPH_KEYS`, `409` conflict reload preserving undo stack, offline save failure handling, safe `state.graph === null` handling, and reconciliation status banner.
   - Update `canvas/public/review.js`: wire `window.CanvasEditor` initialization/render + drag/keyboard hooks on `.node-group`, clear stale `state.selectedNodeId` in `setView()` (with null-graph guard) and `loadSnapshot()` (`t113 R10`), guard non-2xx `/api/feedback` in `loadSnapshot()`, catch SSE reload rejections, and deduplicate reconnect timers (`t113 R5`).
   - Add editor/banner styles in `canvas/public/style.css`.

6. **Modify `USAGE.md`**
   - Update `§B30` (`t111–t115`) to document browser graph editing, undo/redo as new canonical revisions, proposal reconciliation (`human_proposed` / `unresolved_disagreement` / `reconciled`), and `bdd canvas publish --reconcile`.
