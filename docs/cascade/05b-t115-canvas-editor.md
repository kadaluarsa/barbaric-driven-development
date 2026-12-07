# 05b Spec — `t115-canvas-editor` (C3 Interactive Human Graph Editing & Spec Reconciliation)

## Summary

Implements slice C3 (`FR-09` and `AC-09` from [`canvas-spec.md`](canvas-spec.md)): interactive pointer- and
keyboard-accessible browser graph editing (`canvas/public/editor.js`) backed by canonical `PUT /api/graph` revisions
with optimistic concurrency (`409`), undo/redo persisted as new canonical revisions, orphan-thread preservation on
anchor deletion, and explicit `human_proposed` → `reconciled` / `unresolved_disagreement` reconciliation metadata
without ever rewriting spec Mermaid diagrams, promoting human drawings to BDD acceptance, or transferring stale/unknown
BDD evidence as verified. Also closes deferred switch-review hardening items from `t113` (`R5`, `R7`, `R10`) and
`t114` (`R5`, `R9`) with direct frozen oracle coverage.

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`, `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not modify `.claude/hooks/*`, `install.sh`, `tests/inv/*`, or any human-owned `<EDIT>` block.

## Before vs after

```mermaid
flowchart TD
    subgraph Before["Before (C2 — read-only diagram view, no human editing or reconciliation tracking)"]
        B_UI["review.js (pan/zoom/select/comment only)"] -.->|"no edit controls or undo"| B_SVG["#graph-svg (static positions)"]
        B_API["PUT /api/graph (agent publish only)"] --> B_ST["CanvasStore.write_graph() (no reconciliation metadata)"]
        B_PUB["canvas publish (no --reconcile flag)"] --> B_ST
        B_TAB["setView() retains stale selectedNodeId"] -.->|"blank inspector / 409 submit"| B_UI
    end
```

```mermaid
flowchart TD
    subgraph After["After (t115 C3 — interactive human editor, undo-as-revision, proposal reconciliation)"]
        A_ED["editor.js (pointer drag + keyboard arrows + add/rename/delete node & edge + undo/redo)"] -->|"PUT /api/graph (author_role='human', base_revision, base_document_hash)"| A_API["CanvasServer PUT /api/graph"]
        A_API --> A_ST["CanvasStore.write_graph() (validates schema/IDs/dangling edges, syncs orphan threads, sets reconciliation)"]
        A_ST -->|"human edit -> status: human_proposed, bdd_acceptance: false"| A_GR["docs/cascade/canvas/<stage>-<slice>/graph.json"]
        A_GR -->|"changes cascade_worktree_sha -> evidence stays stale/unknown"| A_EV["canvas/evidence.py (TOCTOU-safe _stat_sig)"]
        A_PUB["canvas publish --reconcile"] -->|"explicit reconciliation -> status: reconciled; blind overwrite -> unresolved_disagreement"| A_ST
        A_SPEC["docs/cascade/<stage>-<slice>.md (Mermaid + critique untouched)"] -.->|"never auto-rewritten by canvas edits"| A_GR
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Interactive browser editor (`canvas/public/editor.js`) | Lets humans directly add, move (pointer + keyboard), rename, connect, delete, and undo/redo components and labeled directed edges in Before/After views without hand-editing JSON. | Every persisted edit/undo bumps canonical `graph.json` revision, creating clean git-reviewable state at the cost of extra revision increments during fine-grained drags (persisted once on drop/step). |
| Explicit proposal reconciliation metadata (`human_proposed` / `unresolved_disagreement` / `reconciled`) | Clearly separates human intent from accepted specs: agent blind overwrites surface `unresolved_disagreement`, explicit `canvas publish --reconcile` marks `reconciled`, and `bdd_acceptance` is always `false`. | Agents must pass `--reconcile` (or `"reconcile": true`) after reviewing a human graph edit to clear the disagreement notice. |
| Preserved BDD governance & evidence honesty | Human graph edits never rewrite spec Mermaid blocks, never alter critique files, never sign hop edges, and immediately invalidate whole-tree receipts via `cascade_worktree_sha`. | After final human/agent graph edits, the normal BDD loop must re-run before stage acceptance. |
| Carryover hardening (`t113 R5/R7/R10`, `t114 R5/R9`) | Eliminates stale cross-view selection, non-2xx `/api/feedback` bootstrap crashes, idle dead-host tick spins, `_stat_sig` TOCTOU races, and loose `.env*`/non-int source bounds in files already touched by C3. | Slightly widens `t115` scope to `canvas/context.py` and `canvas/evidence.py` alongside `store.py`/`server.py`/`cli.py`/`public/`. |

## Requirements

### 1. Canonical Graph Editing & Proposal Reconciliation (`canvas/store.py`, `canvas/server.py`, `canvas/cli.py`, `canvas/context.py`)
- **FR-ED1 (Backward-compatible `write_graph()` proposal metadata):** Extend `CanvasStore.write_graph()` with optional keyword arguments `author_role: str = "agent"`, `edit_summary: str = ""`, and `reconcile: bool = False` (leaving `GRAPH_KEYS` unchanged so strict schema v1 rejection of unknown keys inside `graph` stays intact).
  - Validate `author_role in AUTHOR_ROLES` (`"human"`, `"agent"`), `isinstance(edit_summary, str)` and `len(edit_summary) <= 500`, and `isinstance(reconcile, bool)` (raising `ValidationError` -> HTTP `400` otherwise).
  - Reject `author_role == "human"` with `reconcile=True` (`ForbiddenActionError` -> HTTP `403`: humans propose edits; agents explicitly reconcile against spec/source).
  - Include `author_role`, `edit_summary`, and `reconcile` in `write_graph()`'s idempotency `payload_hash` so reusing a `client_request_id` with the same `graph` but different role/summary/reconcile flag returns `409 Conflict`, while exact retries return `200 duplicate: True`.
  - Persist server-managed top-level `"reconciliation"` on `graph.json` (reading prior `reconciliation` safely via `prev = cur_doc.get("reconciliation") if isinstance(cur_doc, dict) and isinstance(cur_doc.get("reconciliation"), dict) else {}`) and include `"reconciliation"` and `"bdd_acceptance": False` in the `write_graph()` response:
    - If `author_role == "human"`:
      `{"status": "human_proposed", "proposed_by": "human", "proposed_revision": new_rev, "summary": edit_summary, "spec_ref": graph["spec_ref"], "bdd_acceptance": False, "reconciled_at": None, "reconciled_by": None, "reconciled_revision": None}`.
    - If `author_role == "agent"` and `prev.get("status") in ("human_proposed", "unresolved_disagreement")`:
      - When `reconcile` is `True`: `{"status": "reconciled", "proposed_by": prev.get("proposed_by"), "proposed_revision": prev.get("proposed_revision"), "summary": edit_summary or str(prev.get("summary") or ""), "spec_ref": graph["spec_ref"], "bdd_acceptance": False, "reconciled_at": _utc_now(), "reconciled_by": "agent", "reconciled_revision": new_rev}`.
      - When `reconcile` is `False`: `{"status": "unresolved_disagreement", "proposed_by": prev.get("proposed_by"), "proposed_revision": prev.get("proposed_revision"), "summary": str(prev.get("summary") or ""), "spec_ref": graph["spec_ref"], "bdd_acceptance": False, "reconciled_at": None, "reconciled_by": None, "reconciled_revision": None}`.
    - Otherwise (`author_role == "agent"` with no unresolved human proposal):
      `{"status": "agent_published", "proposed_by": None, "proposed_revision": None, "summary": edit_summary, "spec_ref": graph["spec_ref"], "bdd_acceptance": False, "reconciled_at": None, "reconciled_by": None, "reconciled_revision": None}`.
  - Existing validation rules remain enforced before disk writes: duplicate node/edge IDs, dangling edges, invalid `delivery` (outside `direct`|`async`|`unspecified`), non-finite coordinates, unknown graph keys, and >8 MiB payloads fail with `400`/`413`.
  - Optimistic concurrency (`base_revision`, `base_document_hash`, `expected_context`) remains strictly enforced (`409 ConflictError` on stale writes without clobbering disk).
  - Deleting a node or edge runs `_sync_orphans_locked()` and preserves anchored threads as `orphaned: True` (bumping `feedback.json` revision), while restoring that anchor ID (e.g., via undo) flips `orphaned` back to `False`.
- **FR-ED2 (`PUT /api/graph` & SSE broadcasting):**
  - `STATIC_FILES` serves `"/editor.js": ("editor.js", "application/javascript; charset=utf-8")` with `CSP_HEADER` and `X-Content-Type-Options: nosniff`.
  - `PUT /api/graph` parses optional `"author_role"` (default `"agent"`), `"edit_summary"` (default `""`), and `"reconcile"` (default `False`), passes them to `CanvasStore.write_graph()`, and when not duplicate broadcasts `graph_updated` (plus `feedback_updated` ONLY when `_sync_orphans_locked()` actually modified `feedback.json`). `maybe_auto_open()` runs only when `author_role == "agent"` so human edits in the browser never spawn duplicate tabs.
  - Writing a graph NEVER modifies `docs/cascade/<stage>-<slice>.md` (Mermaid diagrams), `*-critique.md`, `hop-state.md`, `envelope.md`, or `.cascade/loop-receipt`.
- **FR-ED3 (`canvas publish --reconcile` & `/api/context`):**
  - `canvas publish` accepts optional `--reconcile` (`action="store_true"`) and `--edit-summary` (`default=""`) and forwards them through HTTP `PUT /api/graph` or direct `CanvasStore.write_graph()`.
  - `read_context()` initializes `reconciliation = None` before checking `st and sl` and sets `reconciliation = g_doc.get("reconciliation")` when `g_doc is not None`.

### 2. Interactive Browser Graph Editor (`canvas/public/editor.js`, `index.html`, `review.js`, `style.css`)
- **FR-ED4 (Safe static editor UI & toolbar):**
  - Add `<section id="editor-panel" class="panel">` with `#reconciliation-banner`, `#editor-status`, undo/redo buttons (`#btn-undo`, `#btn-redo`), node form (`#edit-node-title`, `#edit-node-kind`, `#edit-node-desc`, `#btn-add-node`, `#btn-save-node`, `#btn-delete-node`), and edge form (`#edit-edge-from`, `#edit-edge-to`, `#edit-edge-label`, `#edit-edge-delivery` with `direct`/`async`/`unspecified`, `#btn-add-edge`, `#edit-edge-select`, `#btn-save-edge`, `#btn-delete-edge`), plus `<script src="/editor.js" defer></script>` in `index.html`.
  - `canvas/public/editor.js` exposes `window.CanvasEditor = { init(api), render(state) }` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero inline handlers, never claiming `Accepted`/`Approved`/`Ready to merge`). Populates `<option>` children on `#edit-edge-from`, `#edit-edge-to`, and `#edit-edge-select` from the active view, generates collision-free IDs (`n_<seq>`, `e_<seq>` skipping any existing IDs), and syncs node/edge form fields only when the user changes selection (never overwriting in-progress drafts on background SSE updates).
- **FR-ED5 (Add / move / rename / delete nodes & edges + keyboard & pointer support):**
  - Supports adding a node to the active view (`before` or `after`), renaming/updating the selected node's title/kind/description, moving the selected node via pointer drag (`mousedown`→`mousemove`→`mouseup` on `.node-group`; zero-delta clicks send no `PUT`; scales drag deltas by SVG `viewBox` width/height when `getBoundingClientRect()` returns non-zero dimensions) OR keyboard arrows (`ArrowUp`/`ArrowDown`/`ArrowLeft`/`ArrowRight`, 20 px step, calling `ev.preventDefault()` on focused `.node-group`), deleting the selected node (automatically removing both incoming and outgoing incident edges so no dangling edge is sent), adding a labeled directed edge (`direct`|`async`|`unspecified`), renaming/updating an existing selected edge's `label` and `delivery` in place via `#btn-save-edge` (preserving its stable ID and anchored threads), and deleting a selected edge.
  - Every edit clones the current graph cleanly (retaining strictly `GRAPH_KEYS` = `schema_version`, `title`, `spec_ref`, `source_tree_fingerprint`, `views`), sends `PUT /api/graph` with `author_role: "human"`, current `base_revision`, `base_document_hash`, `expected_context`, and a fresh `client_request_id`, and reloads the snapshot on success.
- **FR-ED6 (Undo / redo as new canonical revisions & conflict/offline resilience):**
  - Each successful edit pushes the prior graph snapshot onto `undoStack` and clears `redoStack` ONLY after `PUT /api/graph` returns `2xx`.
  - Undo (`#btn-undo` or `Ctrl+Z`/`Meta+Z`, ignored when focused inside `INPUT`/`TEXTAREA`) persists the top `undoStack` snapshot via `PUT /api/graph` against the *latest* `base_revision` and `base_document_hash` — creating a **new canonical revision** (`rev + 1`), never rewriting history in place — and only pops `undoStack` / pushes `redoStack` on `2xx` success.
  - Redo (`#btn-redo` or `Ctrl+Y`/`Ctrl+Shift+Z`/`Meta+Shift+Z`, ignored when focused inside `INPUT`/`TEXTAREA`) persists the top `redoStack` snapshot via `PUT /api/graph` as another new revision and only updates stacks on `2xx` success.
  - HTTP `409 Conflict` reports conflict in `#editor-status`, preserves `undoStack`/`redoStack` untouched, and reloads the latest server snapshot via `loadSnapshot()`. Network errors reveal `#offline-banner`, preserve draft fields and stacks, and show a save-failure message without claiming success.
  - `#reconciliation-banner` visibly labels `human_proposed` (`"Proposed human edit — requires agent reconciliation with spec/source (not BDD acceptance)"`), `unresolved_disagreement` (`"Unresolved disagreement between human proposal and published graph"`), and `reconciled` (`"Reconciled proposal — human BDD signing still required"`), and safely renders when `state.graph === null` (`404`/`500`).

### 3. Carryover Hardening (`t113 R5/R7/R10`, `t114 R5/R9`) & Docs
- **FR-ED7 (`review.js` view-switch selection & fault tolerance — `t113 R5/R10`):**
  - `setView(v)` safely handles `state.graph === null` and clears `state.selectedNodeId = null` when the previously selected node does not exist in `state.graph.views[v]` (retaining it when present in both views); `loadSnapshot()` likewise clears `state.selectedNodeId = null` if the selected node was deleted from the current view.
  - `loadSnapshot()` handles non-2xx `/api/feedback` gracefully (empty fallback `{ revision: 0, document_hash: '', threads: [], acknowledgments: [] }`), deduplicates reconnect timers, and catches SSE `loadSnapshot()` errors cleanly without unhandled promise rejections.
- **FR-ED8 (`server.py` idle dead-host blocker & pause event flush — `t114 R5`):**
  - `CanvasServer._dispatch_once()` fetches `hello = self._owner_hello()` once and passes it to `self._current_blocker(hello)` so a dead host (`host_alive: False`) stops `_dispatch_loop()` from dispatching `tick` RPCs.
  - `CanvasServer._poll_events_once()` serializes event pumping under `self._poll_lock`, and `POST /api/agent/pause` / `/resume` flush pending owner events (`_poll_events_once()`) before returning `200` so completed cancellations are persisted before subsequent `GET`/`POST /api/feedback` calls.
- **FR-ED9 (`evidence.py` TOCTOU-safe watch & `context.py` strict bounds/secrets — `t114 R9`, `t113 R7`):**
  - `_stat_sig(path)` in `canvas/evidence.py` catches `OSError` directly around `os.stat(path)` (eliminating TOCTOU race) and returns `(st.st_ino, st.st_mtime_ns, st.st_ctime_ns, st.st_size)`.
  - `_parse_line_bound()` in `canvas/context.py` requires strict `isinstance(val, int)` (rejecting `bool`, `float`, and numeric `str`), and `_check_sensitive_parts()` blocks any path segment starting with `.env` (`.env`, `.env.local`, `.envrc`, `.env_prod`, `.env/token.txt`).
- **FR-ED10 (`USAGE.md §B30`):** Document C3 browser graph editing, undo/redo as new canonical revisions, proposal reconciliation (`human_proposed` / `unresolved_disagreement` / `reconciled`), and `bdd canvas publish --reconcile`.

## In scope this execute

- `canvas/store.py`
- `canvas/server.py`
- `canvas/cli.py`
- `canvas/context.py`
- `canvas/evidence.py`
- `canvas/public/editor.js`
- `canvas/public/index.html`
- `canvas/public/review.js`
- `canvas/public/style.css`
- `USAGE.md`
- `docs/cascade/goal.md`
- `docs/cascade/regress.md`
- `docs/cascade/05b-briefs.md`
- `docs/cascade/05b-briefs-archive.md`
- `docs/cascade/05b-t115-canvas-editor-switch-review.md`

## Definition of done

- `bash tests/ac/t115_canvas_editor.sh` exits `0` (`T115 AC all PASS`).
- `bash tests/mutants.sh` kills 100% of sampled mutants (`40/40`, 0 waivers).
- `bash tests/inv/D1_context_budget.sh --grow 400` exits `0` (`D1 GREEN`).
- `bash tests/loop.sh` exits `0` (`LOOP 6/6`: AC, mutants, D1, lint, enforcement, regress including `t111`–`t114`).
- `bash tests/scorecard.sh` reports `SCORECARD pass` with `drift pass`.

## What the user can do when this slice is done

- Directly add, move (pointer drag or keyboard arrows), rename, connect (`direct`/`async`/`unspecified`), delete, and undo/redo architecture nodes and edges in Before/After views from the browser while persisting every change as a new canonical revision.
- Track human graph edits as explicit proposed intent (`human_proposed` → `unresolved_disagreement` or `reconciled` via `bdd canvas publish --reconcile`) while keeping spec Mermaid blocks, critique files, and stale/unknown BDD evidence completely honest and unbypassed.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t115_canvas_editor.sh`)

- **AC1 (Store/HTTP human edits, validation, orphan preservation & undo-restore, stale 409, evidence & spec integrity):** `PUT /api/graph` with `author_role="human"` writes rev 2 with `reconciliation.status="human_proposed"` and `bdd_acceptance=False`; deleting a node removes incident edges and marks anchored feedback `orphaned=True` (bumping feedback revision), while undoing via rev 3 restores the node and flips `orphaned=False`; duplicate node/edge IDs, dangling edges, invalid `delivery`, invalid `author_role`, oversize `edit_summary`, non-bool `reconcile`, and `author_role="human"` + `reconcile=True` (`403`) fail without mutating disk; stale `base_revision`/`base_document_hash` returns `409`; spec Mermaid and critique files remain byte-identical; prior green `loop-receipt` and collected `scorecard` evidence become `"stale"` immediately after the human edit (never verified).
- **AC2 (Reconciliation lifecycle & CLI `publish --reconcile`):** Agent publishing over a `human_proposed` graph WITHOUT `--reconcile` sets `reconciliation.status="unresolved_disagreement"` (surfaced in `GET /api/context` and `GET /api/graph`); agent publishing WITH `canvas publish --reconcile --edit-summary "..."` transitions to `reconciliation.status="reconciled"` with `bdd_acceptance=False`, `reconciled_by="agent"`, and `reconciled_revision`; `GET /editor.js` returns `200` with restrictive CSP; SSE broadcasts `graph_updated` and `feedback_updated` on orphan changes.
- **AC3 (Interactive browser editor UI — pointer + keyboard + undo/redo + 409 + offline + regressions):** `node tests/fixtures/t115/check_editor_ui.mjs canvas/public` verifies add node, rename node, pointer drag move, keyboard arrow move, add labeled edge (`async`), delete edge, delete node (pruning incident edges), undo & redo creating new canonical revisions (`rev+1`, `rev+2`), `409` conflict handling & reload, offline/network save failure preserving draft & showing `#offline-banner`, `#reconciliation-banner` rendering for `human_proposed`/`unresolved_disagreement`/`reconciled` with zero acceptance claims, zero `innerHTML`/remote URLs, `setView()` clearing stale `selectedNodeId` (`t113 R10`), and non-2xx `/api/feedback` fallback (`t113 R5`); `t112`, `t113`, and `t114` UI harnesses all pass.
- **AC4 (Carryover hardening — `t114 R5`, `t114 R9`, `t113 R7` — & `USAGE.md §B30` docs):** `CanvasServer._dispatch_once()` sends `0` tick RPCs when `hello["host_alive"] is False`; `_stat_sig()` returns `None` on vanished/missing files (including TOCTOU `OSError`) and detects inode/size/ctime changes; `canvas/context.py` rejects float (`3.9`), numeric string (`"5"`), and bool line bounds and blocks `.envrc`, `.env_prod`, and `.env/token.txt`; `USAGE.md §B30` documents C3 editing, undo/redo revisions, and `publish --reconcile`.

## Out of Scope

- C4 version-bound PNG capture & export/import (`t116-canvas-capture`), automatic Mermaid-to-graph or graph-to-Mermaid rewriting, multi-user real-time collaborative editing, prompt-hook modifications.
