# Plan — `05b` `t115-canvas-editor`

## Files to Create / Modify

1. **Modify `canvas/store.py`**
   - Extend `CanvasStore.write_graph()` with optional `author_role: str = "agent"`, `edit_summary: str = ""`, `reconcile: bool = False`.
   - Validate `author_role in AUTHOR_ROLES`, `isinstance(edit_summary, str)` with `len(edit_summary) <= 500`, `isinstance(reconcile, bool)`, and reject `author_role == "human" and reconcile` with `ForbiddenActionError` (`403`).
   - Compute server-managed `reconciliation` dict (`human_proposed` | `reconciled` | `unresolved_disagreement` | `agent_published`, always `bdd_acceptance: False`), write onto `graph.json`, and include `reconciliation` and `bdd_acceptance: False` in the returned result.
   - Return `bool` from `_sync_orphans_locked()` indicating whether `feedback.json` changed so the server can broadcast `feedback_updated` when an edit orphans or un-orphans threads.

2. **Modify `canvas/server.py`**
   - Add `"/editor.js": ("editor.js", "application/javascript; charset=utf-8")` to `STATIC_FILES`.
   - Update `PUT /api/graph` to validate/forward `author_role`, `edit_summary`, `reconcile` into `write_graph()`, broadcast `graph_updated` (and `feedback_updated` if orphans changed), and call `_check_evidence_watch()`.
   - `t114 R5`: In `_dispatch_once()`, call `hello = self._owner_hello()` once and pass `hello` to `_current_blocker(hello)` so dead hosts (`host_alive is False`) stop dispatch ticks.

3. **Modify `canvas/cli.py`**
   - Add optional `--reconcile` (`action="store_true"`) and `--edit-summary` (`default=""`) flags to `canvas publish`, forwarding them in both HTTP `PUT /api/graph` and stopped-server `CanvasStore.write_graph()`.

4. **Modify `canvas/context.py` and `canvas/evidence.py`**
   - In `canvas/context.py` (`t113 R7` + C3): include `"reconciliation": g_doc.get("reconciliation")` in `read_context()` (`None` when absent); enforce strict `type(val) is int` in `_parse_line_bound()`; block any path segment starting with `".env"` in `_check_sensitive_parts()`.
   - In `canvas/evidence.py` (`t114 R9`): catch `OSError` directly around `os.stat(path)` inside `_stat_sig()` and return `(st.st_ino, st.st_mtime_ns, st.st_ctime_ns, st.st_size)`.

5. **Create `canvas/public/editor.js` and update `canvas/public/{index.html,review.js,style.css}`**
   - Add `#editor-panel`, `#reconciliation-banner`, `#editor-status`, undo/redo buttons, node add/rename/delete/nudge controls, edge add/delete controls, and `<script src="/editor.js" defer></script>` to `index.html`.
   - Implement `window.CanvasEditor = { init(api), render(state) }` in `canvas/public/editor.js` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero acceptance claims): pointer drag & keyboard arrow move, add/rename/delete nodes (pruning incident edges), add/delete labeled directed edges (`direct`/`async`/`unspecified`), undo/redo persisted via `PUT /api/graph` as new canonical revisions, `409` conflict reload, offline save failure handling, and reconciliation status banner.
   - Update `canvas/public/review.js`: wire `window.CanvasEditor` initialization/render + drag/keyboard hooks on `.node-group`, clear stale `state.selectedNodeId` in `setView()` (`t113 R10`), guard non-2xx `/api/feedback` in `loadSnapshot()` and deduplicate reconnect timers (`t113 R5`).
   - Add editor/banner styles in `canvas/public/style.css`.

6. **Modify `USAGE.md`**
   - Update `§B30` (`t111–t115`) to document browser graph editing, undo/redo as new canonical revisions, proposal reconciliation (`human_proposed` / `unresolved_disagreement` / `reconciled`), and `bdd canvas publish --reconcile`.
