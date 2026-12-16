# Stage 05b — t112-canvas-review — SPEC

## Problem and scope

Slice `C0` (`t111-canvas-session-bridge`, accepted at `8e7c51c`) proved the native-session control path, durable SQLite
outbox, exclusive bridge owner, BDD guards, and crash recovery. The operator still has to run manual CLI commands
(`submit`, `tick`, `status`) and read terminal Markdown/Mermaid to review an architecture change.

Slice `C1` (`t112-canvas-review`) builds **connected canvas review** on top of `C0`: a local loopback Python HTTP
server, schema-validated canonical graph and feedback documents, read-only BDD context and source-reference inspection,
automatic checkpoint graph publication, automatic queued delivery with streamed replies on the original thread,
rate-limited auto-open at review checkpoints, a terminal prompt command (`canvas ask`) driving the same managed
session, and an accessible static HTML/CSS/SVG review client.

This slice builds the **first usable seamless review release** defined in [canvas-spec.md](canvas-spec.md) and
[canvas-plan.md](plans/canvas-plan.md) (Task 1 / C1): after one-time explicit session connection in the terminal, an
operator submits one anchored question in the browser and receives a streamed answer and complete graph checkpoint
update in the same browser view, with zero manual terminal relay, read, publish, or refresh commands. Approvals,
signatures, hop transitions, and laws stay strictly in the existing BDD flow.

Where this slice spec settles concrete module contracts, HTTP/CLI interfaces, error codes, or file layouts for `C1`,
this spec governs over the proposal in `canvas-spec.md` and `canvas-plan.md`. Two brief-level decisions (`C1` fixture
vs live connected proof on this machine; `C2` C0 decision 3 browser approval confirmation vs terminal-only approvals)
are raised explicitly in `## Ask of you` for human sign-off before `EXECUTE`.

Out of scope:
- Explicit evidence collector execution (`canvas evidence --collect scorecard`) and `canvas/evidence.py` (`C2`).
- Interactive human graph editing (`canvas/public/editor.js`, add/move/rename/delete nodes/edges) (`C3`).
- Rendered PNG capture and safe bundle export (`canvas/capture.py`, `export.js`) (`C4`).
- Remote/LAN access (`0.0.0.0`), public tunnels, multiuser sync, external CDNs/fonts, or a mandatory Node runtime.
- A second hidden AI chat/model runtime or any modification to prompt hooks (`.claude/hooks/*`, `D1` budget stays
  unchanged), `tests/inv/*`, `envelope.md`, `hop-state.md`, or `install.sh` core shipping.

## Existing behavior to preserve

| Existing component | Preserved behavior | C1 integration |
|---|---|---|
| `canvas/{cli,owner,bridge,queue}.py`, `canvas/adapters/*` | All `C0` subcommands (`probe`, `start`, `connect`, `stop`, `status`, `submit`, `tick`, `approve`, `pause`, `resume`, `cancel`, `reconcile`) and `tests/ac/t111_canvas_session_bridge.sh` (AC1–AC6) pass unchanged | `server.py` talks to the running `BridgeOwner` over `owner.sock`; `queue.py` adds optional `message_id` param to `submit()`; adapters gain additive `text_delta` events; `owner.py` adds read-only `events` op |
| `docs/cascade/hop-state.md`, `envelope.md`, `laws/*.md` | Human-owned BDD truth; laws read by `tests/lib/laws.py` | Read-only via `canvas/context.py` delegating to `tests/lib/laws.py`; zero canvas write path |
| `tests/lib/critique.py`, `docs/cascade/*-critique.md` | Required before/after Mermaid blocks in spec + verbatim critic findings/dispositions | Exposed read-only in inspector/drawer using `critique.findings()`/`cells()` and `provenance.section()`; Mermaid remains canonical in the spec |
| `tests/lib/cascade.sh`, `.cascade/loop-receipt` | Worktree fingerprint (`cascade_worktree_sha`) binds loop receipts to every tracked/untracked file outside `.cascade/` | Reused unchanged; canonical `docs/cascade/canvas/` writes are ordinary repo files (never exempted); live streaming/latency cache stays in ignored `.cascade/canvas/` |
| `install.sh`, core BDD scripts, `.claude/hooks/*` | Core BDD works with `canvas/` absent; `install.sh` never ships `canvas/`; `D1` stays `GREEN` | `install.sh` untouched; `install-global.sh` adds optional `bdd canvas` dispatch; `tests/doctor.sh` reports optional canvas status as a non-counting `skip` without claiming unprobed host support |

## Approaches considered

| Approach | Decision | Reason |
|---|---|---|
| A. Separate Node/React SPA + build pipeline | rejected | Violates zero-Node runtime constraint in `canvas-spec.md` and adds build/dependency surface before review value is measured. |
| B. Embed HTTP server inside `BridgeOwner` process | rejected | Couples long-lived host stdio ownership and crash recovery (`C0`) with HTTP request handling and browser SSE connections; makes disconnected `canvas serve` mode awkward. |
| C. **Separate loopback `CanvasServer` (`canvas/server.py`) attaching to `BridgeOwner` over `owner.sock` + static HTML/CSS/SVG/JS client** | **chosen** | Keeps `C0` `BridgeOwner` isolated and unchanged for terminal/CLI use; supports both `connected` mode (auto-dispatching via `owner.sock`) and visibly labeled `disconnected` compatibility mode (`canvas serve`); uses only Python 3 stdlib and zero-build static assets. |
| D. Exempt `docs/cascade/canvas/` from `cascade_worktree_sha` | rejected | Violates `canvas-spec.md` Evidence rule 5 and AC-08; hiding canonical doc writes from the worktree fingerprint would mask stale receipts. |

## Before vs after

Before (`C0` only — manual terminal relay, direct SQLite submit, and manual CLI `tick`/`status`):

```mermaid
flowchart LR
  H["Human reads spec & Mermaid in terminal"] --> SUB["canvas submit (direct write)"]
  SUB --> Q["SQLite outbox (.cascade/canvas/bridge.db)"]
  H --> CLI["canvas tick / approve / status (manual CLI)"]
  CLI -->|"owner.sock"| O["BridgeOwner"]
  O <--> Q
  O <-->|"stdio"| A["Native host (Codex / Claude Code)"]
  H --> SIGN["Existing human BDD signing flow"]
```

After (`C1` connected review — single-Send browser review + dual-path CLI + automatic checkpoint publish on top of `C0`):

```mermaid
flowchart LR
  UI["Browser SVG Canvas (127.0.0.1, HttpOnly cookie)"] <-->|"JSON API + SSE /api/events"| S["CanvasServer (canvas/server.py, server.lock)"]
  CLI["CLI: bdd canvas serve / ask / publish / context / feedback / reply (install-global.sh; doctor.sh optional status)"] -->|"Bearer HTTP when running; CanvasStore when stopped"| S
  S <-->|"atomic JSON + flock"| ST["CanvasStore (docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json)"]
  S -->|"read-only"| CTX["BDD Context & Safe Source Reader (canvas/context.py)"]
  S <-->|"SQLite bridge.db + owner.sock (dispatch thread + events pump)"| O["C0 BridgeOwner & FeedbackQueue"]
  O <-->|"stdio + text_delta + GRAPH_JSON_BASE64"| A["Native Host Session + BDD Guards"]
  S -->|"validate schema v1"| PUB["Checkpoint Publisher (canvas/publish.py)"]
  PUB --> ST
  S -. "rate-limited once per checkpoint" .-> OPEN["Local Browser Launcher"]
  UI -. "routes review, never signs" .-> SIGN["Existing Human BDD Signing Flow (terminal / host)"]
```

## Benefits and trade-offs

| Item | Effect | Kind |
|---|---|---|
| Separate `CanvasServer` attaching to `owner.sock` | Preserves `C0` transport isolation and supports explicit `disconnected` viewing (`canvas serve`) when no host is connected. | benefit |
| Canonical `graph.json` & `feedback.json` with atomic `fsync`+`os.replace` and optimistic concurrency (`409`) | Review history is durable in git, crash-safe, idempotent across restarts (1,000 mutation IDs), and never silently clobbers external edits. | benefit |
| Pure Python 3 stdlib + static zero-build SVG/JS client | Zero Node/CDN dependency to run the companion; strict CSP and DOM-text rendering prevent script/HTML injection. | benefit |
| Canonical canvas files stay inside `cascade_worktree_sha` | Publishing a graph or saving a comment can invalidate an existing whole-tree loop receipt until the normal BDD gate refreshes it. | trade-off (intentional per AC-08 / `canvas-spec.md`) |
| Single-process `ThreadingHTTPServer` on `127.0.0.1` | Simple and auditable for one local reviewer; not designed for remote or multi-user concurrent hosting (explicitly out of scope). | trade-off |
| Two-step persist (`feedback.json` then SQLite enqueue) with startup reconciliation | Preserves canonical comments as truth even if a crash occurs between canonical save and enqueue, at the cost of a small reconciliation pass on startup. | trade-off |

## Module contracts and file boundaries

All `C1` runtime code lives under `canvas/` using only the Python 3 standard library plus static browser assets under
`canvas/public/`. Core BDD (`install.sh`, `tests/handover.sh`, `tests/loop.sh`, `.claude/hooks/*`, `.githooks/*`) stays
runnable with `canvas/` absent.

### 1. `canvas/store.py` — `CanvasStore(repo: Path)`
- **Allowlisted paths:** validates `stage` and `slice` against `^[A-Za-z0-9._-]+$` (rejecting `/`, `\`, `..`, `%2e`, NUL,
  or empty strings). Canonical files are strictly `<repo>/docs/cascade/canvas/<stage>-<slice>/graph.json` and
  `feedback.json`. Any resolved path outside `realpath(repo)/docs/cascade/canvas/` raises `ForbiddenPathError` (`403`).
- **Process lock:** acquires `fcntl.flock(LOCK_EX)` on `<repo>/.cascade/canvas/store.lock` around every read-check-write
  mutation.
- **`document_hash` semantics (no fixed-point embedding):**
  - `document_hash` is ALWAYS the live SHA-256 hex digest of the exact on-disk file bytes (`""` when the file does not
    exist yet at `revision: 0`).
  - `document_hash` is **never** written inside `graph.json` or `feedback.json`. Instead, it is computed from the exact
    on-disk bytes and returned alongside the document in read/write responses (`PUT /api/graph`, `GET /api/graph`,
    `GET /api/feedback`, `POST /api/feedback`, `GET /api/context`, `canvas context`, `canvas publish`). Any external
    byte change on disk immediately changes `document_hash` and causes stale writes to fail with `409`.
- **Schema v1 & limits:**
  - Limits enforced before writes: `MAX_NODES = 1000`, `MAX_EDGES = 4000`, `MAX_GRAPH_BYTES = 8 * 1024 * 1024`,
    `MAX_FEEDBACK_MUTATION_BYTES = 2 * 1024 * 1024`, `MAX_MESSAGE_BYTES = 65536`, `MAX_MUTATION_IDS = 1000`.
  - Unsupported `schema_version != 1`, malformed JSON, unknown fields, duplicate node/edge IDs within a view, non-finite
    coordinates (`NaN`, `Infinity`, bool, non-numeric), dangling edge `from`/`to` node references, or invalid `delivery`
    values (`direct` | `async` | `unspecified`) fail with `ValidationError` (`400`) or `PayloadTooLargeError` (`413`)
    before any write.
  - Submitted `graph` input payload keys (exact allowlist): `schema_version`, `title`, `spec_ref`,
    `source_tree_fingerprint`, `views` (`before` and `after`, each containing `nodes`, `edges`, optional `groups`).
  - Stored `graph.json` adds server-managed `context` (`repo_id`, `branch`, `stage`, `slice`, `hop`, `head_sha`,
    `revision`) and `mutation_ids` (at most 1,000 `{id, payload_hash, result}` entries).
  - Node keys (exact allowlist): `id`, `title`, `kind`, `x`, `y`, `description`, `source_refs`, `law_ids`, `ac_ids`.
  - Edge keys (exact allowlist): `id`, `from`, `to`, `label`, `delivery`.
  - Stored `feedback.json`: `schema_version: 1`, `context` (`repo_id`, `branch`, `stage`, `slice`, `hop`, `head_sha`,
    `revision`), `threads`, `acknowledgments`, `mutation_ids` (at most 1,000).
  - Thread fields: `id`, `view` (`before`|`after`), `anchor_kind` (`node`|`edge`), `anchor_id`, `orphaned` (bool),
    `state` (`open`|`answered`|`resolved`), `created_context`, `messages`.
  - Message fields: `id`, `client_request_id`, `author_role` (`human`|`agent`), `author_label`, `body`, `created_at`,
    `observed_graph_revision`, `delivery_status` (`queued` | `saved_disconnected` | `received` | `investigating` |
    `answered` | `cancelled` | `needs_rebase`), optional `turn_id`.
- **Optimistic concurrency & idempotency:**
  - Every mutation requires `base_revision`, `base_document_hash`, `expected_context` (`repo_id`, `branch`, `hop`,
    `stage`, `slice`), and `client_request_id`.
  - Under `store.lock`, `CanvasStore` rereads the on-disk bytes, computes live SHA-256 `document_hash`, verifies
    `expected_context` matches live repo context (`repo_id` = SHA-256 of `realpath(repo)`), and compares
    `base_revision` + `base_document_hash`.
  - Matching `client_request_id` + identical `payload_hash` returns the original stored result (`duplicate: True`, HTTP
    `200`) even after server restart. Matching `client_request_id` + different `payload_hash` raises `ConflictError`
    (`409`). Any stale revision, external disk hash change, or context mismatch raises `ConflictError` (`409`) before
    writing.
  - `POST /api/feedback` new anchored comments verify the target `(view, anchor_kind, anchor_id)` exists in the current
    `graph.json` before writing `feedback.json` (else `409`).
- **Atomic writes, corrupt JSON & orphan handling:**
  - Writes to same-directory temp file `.<filename>.tmp.<pid>.<rand>`, calls `flush()` + `os.fsync()`, then
    `os.replace()`. A failure before `os.replace()` preserves the prior canonical document untouched.
  - Corrupt JSON on disk raises `CorruptDocumentError` (`500` on reads, `409` on writes) and NEVER overwrites the
    corrupt bytes with an empty default.
  - `scan_orphan_temps(stage, slice)` detects leftover `.*.tmp.*` files in the slice canvas directory and reports their
    names without deleting or overwriting readable canonical documents.
  - Publishing a new `graph.json` revision automatically updates `thread["orphaned"]` on existing threads in
    `feedback.json`: a thread whose anchor node/edge was removed is marked `orphaned: true` and keeps its full message
    history (never deleted).
- **Thread state & acknowledgments:**
  - An agent reply moves `open` → `answered`; only `author_role == "human"` may transition to `resolved` (explicitly
    carrying `bdd_acceptance: false`). Reopening moves `resolved`/`answered` → `open` while preserving full history.
  - `add_acknowledgment` requires `agent_label`, `feedback_revision` (`<= current revision`, never future),
    `feedback_hash` (matching current on-disk hash), and `message_ids` (all existing in `feedback.json`). Recording an
    acknowledgment never changes thread `state` to `resolved`.

### 2. `canvas/context.py` — Read-only BDD Context & Safe Source Inspector
- `repo_id(repo: Path)`: SHA-256 hex of `os.path.realpath(repo)`.
- `read_context(repo: Path, stage: str | None = None, slice_name: str | None = None)`:
  - Reads `hop-state.md`, `branch`, `head_sha`, and `source_tree_fingerprint` (via `tests/lib/cascade.sh`
    `cascade_worktree_sha` when present).
  - Reads declared/in-force laws by delegating to `tests/lib/laws.py` (never re-implementing law parsing).
  - Reads critique findings & dispositions for `<stage>-<slice>` from `docs/cascade/<stage>-<slice>-critique.md` by
    reusing `tests/lib/critique.py` (`findings()`, `cells()`) and `tests/lib/provenance.py` (`section()`) to parse both
    findings and the `## Dispositions` table.
  - Reads existing `.cascade/loop-receipt` (if any) read-only and computes freshness (`current` iff hop, stage, and
    worktree fingerprint all match; `stale` if present and mismatched; `unknown` if missing or unreadable). Never runs
    any test, collector, or git write on read!
  - Resolves attached `source_refs` from the current `graph.json` into a list of safe excerpt objects
    `[{path, start_line, end_line, excerpt, sha256, freshness, truncated}, ...]` (list-based so multiple line ranges in
    one file never collide).
- `read_source_ref(repo: Path, ref: dict)`:
  - Accepts only repository-relative regular text files beneath `realpath(repo)`.
  - Rejects (`SourceRefError`, mapped to `403`/`400`): absolute paths, `..`, URL-encoded `%2e`, NUL bytes, symlinks
    whose resolved target escapes `realpath(repo)`, binary files (NUL bytes or invalid UTF-8), and sensitive/credential
    paths (`.env`, `.env.*`, `.git/`, `.ssh/`, `.cascade/canvas/`, `*.pem`, `*.key`, `*id_rsa*`, `*id_ed25519*`,
    `*secret*`, `*credentials*`).
  - Caps excerpts at at most **200 lines** and **32 KiB** (UTF-8), setting `"truncated": true` whenever either cap trims
    the requested range; computes live file SHA-256 and compares against optional captured `sha256`
    (`current` | `stale` | `missing` | `unverified`).

### 3. `canvas/publish.py` — Checkpoint Validator & Publisher
- `extract_graph_payload(text: str)`: extracts a complete JSON graph from a `GRAPH_JSON_BASE64: <b64>` line in a
  completed agent reply (returns `None` when absent; raises `CheckpointError` if present but invalid base64/JSON).
- `publish_checkpoint(store, repo, stage, slice_name, graph_obj, *, client_request_id, base_revision, base_document_hash, expected_context)`:
  validates the complete graph via `store.write_graph()`. Partial or malformed graph output raises `ValidationError` /
  `CheckpointError`, preserves the last valid `graph.json` untouched, and records a derived `checkpoint_error` event.
- Publishes once per completed checkpoint (never on partial streaming deltas or intermediate tool calls).

### 4. Additive C0 Queue, Streaming & Owner Events (`canvas/queue.py`, `canvas/adapters/`, `canvas/bridge.py`, `canvas/owner.py`)
- `canvas/queue.py`:
  - `FeedbackQueue.submit()` gains optional `message_id: str | None = None` (default `f"m_{uuid.uuid4().hex[:16]}"`).
    This keeps `t111` 100% unchanged while letting `CanvasServer` persist `feedback.json` FIRST with its minted
    `message_id` and enqueue that exact ID into SQLite `bridge.db` using `canvas.bridge.context(repo)` (so C0's
    `dequeue_compatible_batch()`, `bridge.cancel(message_id)`, and startup crash reconciliation share identical IDs and
    never trigger spurious `needs_rebase`).
- `canvas/adapters/codex.py`: emits `text_delta(turn_id, delta)` on `item/agentMessage/delta` notifications.
- `canvas/adapters/claude_code.py`:
  - Adds `"--include-partial-messages"` to `ClaudeCodeAdapter.command()` (preserving `--replay-user-messages` and zero
    bypass flags; verified compatible with `t111`).
  - Emits `text_delta(turn_id=self._turn, delta=text)` on `stream_event` (`content_block_delta` with `delta.type ==
    "text_delta"`) and on incremental `assistant` text blocks when partial stream events were not emitted for that turn.
- `canvas/bridge.py`:
  - Adds one additive checkpoint instruction line to `build_prompt()` so real connected hosts know the wire contract:
    `"If this review turn updates the architecture diagram at a completed checkpoint, append one line \`GRAPH_JSON_BASE64: <base64 UTF-8 schema-v1 graph JSON>\`."`
    (All `[BATCH:]`, `ACK`, and `REPLY` lines stay unchanged for `t111`.)
  - Records ephemeral in-memory streaming events (`seq`, `kind`, `batch_id`, `turn_id`, `message_ids`, `delta`/`status`,
    `ts`) in a bounded ring buffer (`deque(maxlen=500)`) and stores completed turn raw outputs (`completed_outputs`:
    `{batch_id, turn_id, status, text, results, completed_at}`, capped at 200 entries) inside `_finish()` so even a turn
    that finishes asynchronously AFTER `tick()` returned `native_approval` is reliably captured for reply persistence
    and checkpoint extraction. Never writes partial deltas to canonical `feedback.json`.
- `canvas/owner.py`:
  - Adds read-only op `events` (in `READ_ONLY_OPS`) accepting `since_seq` (int, default `0`) and returning:
    `{seq, events, active_batch_id, active_turn_id, host, session_id, completed_outputs}`.
  - Because `BridgeOwner.serve()` spawns one thread per socket connection and `events` acquires only `state_lock` (never
    `dispatch_lock`), `CanvasServer` polls `events` concurrently while a blocking `tick` is in flight.

### 5. `canvas/server.py` — `CanvasServer` (Loopback HTTP + SSE + Two-Thread Connected Bridge Sync)
- **Binding & single writer:** binds strictly IPv4 `127.0.0.1` (`port=0` ephemeral default, or `--port`). Acquires
  `fcntl.flock(LOCK_EX | LOCK_NB)` on `<repo>/.cascade/canvas/server.lock`; refuses a second server for the same repo
  with `busy`.
- **Auth & headers:**
  - Generates per-run 256-bit `bearer_token` and one-time `launch_secret`. Writes `<repo>/.cascade/canvas/server.json`
    with mode `0600` containing `{pid, port, url, repo, bearer_token, launch_secret, mode}`. Never logs `bearer_token`
    or `launch_secret` to stdout, stderr, HTTP access logs, or API responses.
  - Validates `Host` (`127.0.0.1:<port>` or `localhost:<port>`, else `403`) and `Origin`:
    - `POST /api/session` and all cookie-authenticated mutating requests (`PUT`, `POST`, `DELETE`) REQUIRE a valid
      same-origin `Origin` header (`http://127.0.0.1:<port>` or `http://localhost:<port>`); missing, `null`, or foreign
      `Origin` returns `403`.
    - Any request carrying an `Origin` header (including Bearer-authenticated reads) is rejected with `403` if `Origin`
      is `null` or foreign. No `Access-Control-Allow-Origin` header is ever sent.
  - Requires `Authorization: Bearer <bearer_token>` or valid `bdd_canvas_session` `HttpOnly; SameSite=Strict` cookie on
    every `/api/*` endpoint except `POST /api/session` (else `401`).
  - Rejects unknown query parameters attempting repo/path override (`repo`, `path`, `slice`, `stage` containing `/`,
    `..`, `%2e`, or differing from the pinned repo) with `400`/`403` BEFORE checking resource existence.
  - Enforces body size caps BEFORE JSON parsing (`413`: 8 MiB for `PUT /api/graph`, 2 MiB for feedback mutations, 64 KiB
    for control calls).
  - Sets strict headers on all responses (HTML, CSS, JS, and API):
    `Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'`,
    `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store`.
- **HTTP routes:**
  - `GET /`, `/style.css`, `/review.js` — static assets from `canvas/public/`.
  - `POST /api/session` — Origin-checked one-time exchange of `launch_secret` for `HttpOnly; SameSite=Strict` cookie;
    consumes `launch_secret` atomically (second attempt → `401`).
  - `GET /api/context` — repo context, revisions/hashes, orphan temps, capability flags, laws, critique, resolved
    `source_refs` list (validated via `context.py`; never runs collectors).
  - `GET /api/graph`, `PUT /api/graph` — read/replace bound slice `graph.json` (`GET` includes live `document_hash`).
  - `GET /api/feedback`, `POST /api/feedback` — read/mutate bound slice `feedback.json`; human comments persist to
    `feedback.json` FIRST (with minted `message_id`), then enqueue that exact `message_id` in SQLite `bridge.db` using
    `bridge.context(repo)` (`429` before write if >= 100 outstanding). Returns `delivery_status: "queued"` in connected
    mode or `"saved_disconnected"` in disconnected mode.
  - `POST /api/feedback/acknowledgments` — record observed agent read acknowledgment (never resolves; refuses future
    revision or unknown message IDs with `400`/`409`).
  - `POST /api/feedback/<id>/cancel` — cancel undispatched queued message or request native stop for in-flight message
    via owner (`status: "cancelled"|"cancelling"`).
  - `GET /api/agent`, `POST /api/agent/pause`, `POST /api/agent/resume` — agent state (no secrets) & pause/resume.
  - `GET /api/delivery` — read-only queue/batch/turn/delta status, latency records (`{message_id, submitted_at,
    dispatched_at, first_delta_at, answered_at, receipt_ms, dispatch_ms, first_delta_ms, answered_ms}`), and
    `checkpoint_errors`; NEVER triggers a model turn.
  - `GET /api/evidence` — read-only existing `.cascade/loop-receipt` metadata & freshness; NEVER runs a command.
  - `GET /api/events` — authenticated SSE stream of `connected`, `graph_updated`, `feedback_updated`, `delivery_delta`,
    `agent_state`, `checkpoint_error` events; reconnect tells client to refetch full snapshot.
- **Two-thread connected bridge sync & rate-limited auto-open:**
  - Detects running `C0` `BridgeOwner` via `owner.sock` (`hello`). When present, `mode = "connected"`; otherwise
    `mode = "disconnected"` (`auto_delivery: false`).
  - On startup, reconciles any persisted human messages in `feedback.json` whose `delivery_status == "queued"` and whose
    `id` is missing from SQLite `bridge.db`, enqueuing each once with its canonical `message_id` and `bridge.context(repo)`
    so a crash between canonical save and enqueue never loses or duplicates a question (AC-15).
  - **Thread 1 (`_dispatch_loop`):** polls `queue.queued_count()`; when `0` or blocked (`paused`, `halted`,
    `awaiting_signature`, `delivery_uncertain`, `reconcile_needed`, `foreign_driver`, `native_approval`,
    `budget_exhausted`), makes **zero** host turn calls. When queued items exist and ready, calls owner `tick` with
    `budget=600.0` (10-minute default per `canvas-spec.md:296`, `timeout=None`).
  - **Thread 2 (`_event_pump_loop`):** polls read-only owner `events(since_seq)` on a separate `owner.sock` connection
    every 50 ms while connected. Immediately broadcasts `text_delta` events as SSE `delivery_delta` (recording
    `first_delta_at` latency while the turn is still in progress!). Whenever `completed_outputs` contains a newly
    completed `batch_id` (whether finished inside `tick` OR asynchronously after a human resolved a `native_approval`),
    persists each `answered` reply ONCE into `feedback.json` (deduplicated by `(message_id, turn_id)`), validates and
    publishes any `GRAPH_JSON_BASE64` checkpoint via `publish.py` (triggering rate-limited auto-open on a valid review
    graph), and broadcasts `feedback_updated` / `graph_updated` / `checkpoint_error` SSE events!
  - **Rate-limited auto-open:** when `--open` is active and a complete graph is published (either via `PUT /api/graph`,
    CLI `publish`, or automatic `GRAPH_JSON_BASE64` checkpoint) for a review checkpoint, launches the browser
    (`CANVAS_OPEN_CMD` if set, else `open`/`xdg-open`) with `http://127.0.0.1:<port>/#launch=<secret>` at most once per
    `(stage, slice, hop)`.
  - Zero canvas writes to `hop-state.md`, `envelope.md`, `laws/*`, `tests/inv/*`, frozen oracles, or `.git/cascade-*`.

### 6. `canvas/public/{index.html,style.css,review.js}` — Static Accessible Review UI
- Implements all required layout regions from `canvas-spec.md` with stable IDs:
  - Header (`#canvas-header`), Main Canvas (`#canvas-stage`, `#graph-svg`, `#tab-before`, `#tab-after`, `#btn-zoom-in`,
    `#btn-zoom-out`, `#btn-fit`), Component Inspector (`#inspector`, `#inspector-body`, `#inspector-sources`,
    `#inspector-laws`, `#inspector-threads`), Review Drawer (`#review-drawer`, `#drawer-orphans`, `#drawer-findings`,
    `#drawer-alerts`), Footer (`#canvas-footer`, `#agent-status`, `#offline-banner`), Thread Composer (`#composer-form`,
    `#composer-kind`, `#composer-input`, `#composer-send`, `#composer-status`, `#stream-preview`), and Review Action
    panel (`#review-action`, routing to the existing terminal/host signing flow; never labeling anything "Accepted",
    "Approved", "Safe", or "Ready to merge").
- Bootstrap strips `#launch=...` immediately via `history.replaceState(null, "", location.pathname + location.search)`
  before `POST /api/session`, loads initial snapshot without auto-selecting a node so keyboard/click selection is
  explicit, and opens `EventSource('/api/events')` (on SSE error, schedules a bounded reconnect timer that reloads the
  full snapshot).
- All untrusted text (Markdown, node titles, edge labels, comments, excerpts) rendered exclusively through safe DOM text
  nodes (`createTextNode` / `textContent`) and safe SVG `createElementNS` attributes — zero `innerHTML` assignments,
  zero script/event-handler execution, zero `javascript:`/`file:`/`data:` active links, zero remote URLs.
- Responsive CSS supporting `1,440×900` and `768×1,024` viewports; keyboard focus and navigation on SVG nodes
  (`[data-node-id]`, Enter/click selection, tabs, zoom/fit, drawer).

### 7. CLI & Optional Distribution (`canvas/cli.py`, `install-global.sh`, `tests/doctor.sh`)
- `canvas/cli.py` adds:
  - `serve --repo <path> [--port 0] [--open | --no-open] [--auto-dispatch | --no-auto-dispatch] [--foreground]`
    (detaches by default like `start`, prints redacted `url`, `port`, `pid`, `connection_file`, `mode`, `status` — never
    secrets).
  - `serve-stop --repo <path>` (stops running server, removes `server.json` and `server.pid`, releases `server.lock`).
  - `ask --repo <path> --body <text> [--slice <sl>] [--thread <id>] [--anchor <id>] [--request-id <id>]` (submits a
    terminal review/task turn into the managed connected session without opening a competing TUI).
  - `context --repo <path> [--stage <st>] [--slice <sl>] --output <abs_path>` (writes exact version/context file
    including live `graph_hash` and `feedback_hash`).
  - `publish --repo <path> --file <abs_path> --context <abs_path> [--client-request-id <id>]` (routes through running
    `CanvasServer` via Bearer token when running, or directly via `CanvasStore` when stopped).
  - `feedback --repo <path> [--stage <st>] [--slice <sl>] [--state open|answered|resolved|all]`.
  - `acknowledge --repo <path> --context <abs_path> [--agent <label>] [--client-request-id <id>]`.
  - `reply --repo <path> --thread <id> --file <abs_path> --context <abs_path> [--agent <label>] [--client-request-id <id>]`.
  - Optional `--serve` (and `--open`) flags on `start` and `connect` (default off, keeping all `t111` tests unchanged).
  All subcommands emit one JSON object, preserve nonzero exit codes on error, and never log secrets.
- `install-global.sh` adds `canvas)` dispatch to `bdd` (`PYTHONPATH="$PACK${PYTHONPATH:+:$PYTHONPATH}" exec python3 -m canvas "${@:2}"`). Core `install.sh` stays untouched and never ships `canvas/`.
- `tests/doctor.sh` adds one non-counting optional `skip` line reporting `"optional companion absent (terminal-only BDD unaffected)"` vs `"optional companion present (not probed — run bdd canvas probe --live)"` without claiming unprobed host support (`AC-12`).

## Acceptance criteria mapping (C1: AC-01–AC-06, AC-12, AC-14–AC-17)

- **AC1 (`AC-01` — Launch, binding, auth, origin, single writer, static CSP):** server binds `127.0.0.1` only; serves
  `/`, `/style.css`, `/review.js` with strict CSP; rejects wrong `Host`, foreign/`null`/missing `Origin` on bootstrap
  and cookie-auth mutations (`403`), missing/invalid token (`401`), replayed one-time `launch_secret` (`401`), query
  param traversal/override on an existing graph (`400`/`403`, never `404`), and a second server on the same repo
  (`busy`); `server.json` is `0600` and secrets never leak to stdout or `/api/agent`; valid bootstrap sets
  `HttpOnly; SameSite=Strict` cookie; disconnected mode explicitly labeled.
- **AC2 (`AC-02` — Graph publish & validation):** stopped-server CLI `publish` and running-server `publish` /
  `PUT /api/graph` publish valid before/after graph; `GET /api/graph` and `canvas context` match exact `revision` and
  live on-disk SHA-256 `document_hash` (with no self-referential `document_hash` stored inside `graph.json`); bad
  `schema_version`, unknown fields, duplicate node/edge IDs, `NaN`/bool coords, dangling edges, >1,000 nodes, >4,000
  edges, >8 MiB graph, >2 MiB feedback, and >64 KiB message fail with `400`/`413` before writing.
- **AC3 (`AC-03`, `AC-14`, `AC-15`, `AC-16`, `AC-17` — Connected seamless review journey):** `build_prompt()` includes
  the `GRAPH_JSON_BASE64` response contract; `ClaudeCodeAdapter` includes `--include-partial-messages` and emits
  `text_delta` on `stream_event` and `assistant` messages; `canvas start --host codex --serve --open` + terminal
  `canvas ask` triggers automatic initial agent checkpoint graph publication (rev 1) and rate-limited auto-open (second
  checkpoint publish does not re-open); single browser `POST /api/feedback` with zero manual `tick`/read/publish/refresh
  streams live `delivery_delta` over SSE BEFORE turn completion, persists one agent reply (`open` → `answered`),
  publishes valid checkpoint rev 2 automatically, and records numeric latencies in `GET /api/delivery`; malformed
  checkpoint preserves rev 2 and surfaces `checkpoint_error`; posting `"approved"` leaves `hop-state.md`, `envelope.md`,
  `docs/cascade/laws/*`, `tests/inv/*`, and `.git/cascade-human-ok` SHA-256 unchanged; empty queue, `paused`, `HALT`,
  `cascade-sign-pending`, and `awaiting_approval` block automatic dispatch with zero extra turns; resolving
  `native_approval` via `canvas approve` asynchronously completes and persists the reply; in-flight cancel calls native
  `interrupt`; 101st outstanding question returns `429` before writing; crash between `feedback.json` write and SQLite
  enqueue reconciles on restart with **exactly one** agent reply; `connect --serve` attaches to existing session;
  `GET /api/context` exposes `laws`, `critique`, `orphan_temp_files`, and `source_refs`; CLI `feedback`, `acknowledge`,
  and `reply` work end-to-end.
- **AC4 (`AC-04` — Optimistic concurrency, restart idempotency, external edits):** two concurrent writers against one
  revision → `[200, 409]`; repeated `client_request_id` after server restart returns `200` `duplicate: true` with no
  second comment; reused `client_request_id` with different payload returns `409`; external on-disk edit invalidates
  stale write (`409`, using genuine prior `document_hash` from `GET /api/graph` and valid graph payload) without
  clobbering; branch/hop/slice mismatch returns `409`; stale graph anchor returns `409`; `acknowledge` records exact
  read revision/hash/IDs without resolving threads and refuses future revisions; only human may `resolve`, `reopen`
  preserves history.
- **AC5 (`AC-05` — Atomic writes, corrupt JSON, orphan temps, orphan threads):** forced failure before `os.replace()`
  keeps prior canonical document readable; corrupt JSON on disk returns error (`500`/`409`) and preserves exact bytes;
  leftover `.*.tmp.*` files are reported in `GET /api/context` without clobbering canonical files; deleting a node in a
  new graph revision marks anchored threads `orphaned: true` while retaining all messages.
- **AC6 (`AC-06` — Source security, CSP, safe client rendering):** allowed repository-relative text excerpt displays with
  SHA-256 freshness; excerpts exceeding 200 lines or 32 KiB are capped with `truncated: true`; escaping path (`../`),
  encoded traversal (`%2e%2e`), symlink escaping root, binary file, `.env`, `.git/`, `.ssh/`, `*.key`, and NUL byte are
  refused (`SourceRefError`); `check_ui.mjs` running the exact `canvas/public/review.js` + parsed `index.html` verifies
  `#launch=` stripping via `history.replaceState`, non-vacuous keyboard `Enter` node selection, post-selection XSS-inert
  DOM walk (zero `<script>`, zero `on*`, zero `javascript:` links), Before/After tabs, `#btn-zoom-in`/`#btn-zoom-out`/
  `#btn-fit`, orphan-thread drawer, preserved unsent composer draft on both `409` and offline network failure,
  `#offline-banner`, SSE `delivery_delta` & error-reconnect snapshot reload, disconnected notice, and no "Accepted"
  review-action label.
- **AC7 (`AC-12` — Optional isolation, CLI launcher, doctor):** core BDD scripts and `install.sh` work with `canvas/`
  absent (`install.sh` does not ship `canvas/`); `tests/doctor.sh` exits `0` with `DOCTOR k/n` (`k == n`) and reports
  `"optional companion absent"` vs `"optional companion present"` as a non-counting `skip` without claiming live host
  support; running `install-global.sh` in a temp `HOME` installs `bdd` and `bdd canvas --help` exits `0`.
- **AC8 (No command execution from HTTP & fingerprint integrity):** `GET /api/evidence` and `GET /api/events` never
  execute collectors or model calls and accurately report `unknown`/`current`/`stale` against `.cascade/loop-receipt`;
  canonical canvas writes change `cascade_worktree_sha` (no fingerprint exemption).

---

# Stage 05b — PLAN

## Goal

Implement the `C1` connected canvas review stack (`canvas/store.py`, `canvas/context.py`, `canvas/publish.py`,
`canvas/server.py`, `canvas/public/{index.html,style.css,review.js}`, additive `message_id`/streaming/prompt/events
extensions in `canvas/{queue,bridge,owner,cli}.py` and `canvas/adapters/{codex,claude_code}.py`, and optional
launcher/doctor integration in `install-global.sh` and `tests/doctor.sh`) so that a single browser review question flows
end-to-end through the accepted `C0` bridge with zero manual terminal relay, passing the frozen `C1` oracle
(`AC1`–`AC8`), `tests/mutants.sh`, `t111` regression, and `D1`.

## In scope this execute

- [ ] Run frozen oracle `bash tests/ac/t112_canvas_review.sh` first and confirm baseline failures before writing code.
- [ ] Build `canvas/store.py` (schema v1 validation, limits, `flock`, external on-disk SHA-256 `document_hash`,
  optimistic concurrency, 1,000-ID restart idempotency, atomic `fsync`+`os.replace`, corrupt JSON preservation, orphan
  temp detection, orphan thread syncing).
- [ ] Build `canvas/context.py` (read-only BDD state, `laws.py` & `critique.py`/`provenance.py` delegation,
  `cascade_worktree_sha` reuse, loop-receipt freshness, safe bounded `source_refs` list reader blocking
  traversal/symlinks/binaries/secrets and capping at 200 lines / 32 KiB with `truncated`).
- [ ] Build `canvas/publish.py` (checkpoint extraction from `GRAPH_JSON_BASE64`, strict schema-v1 publish, malformed
  graph preservation with `checkpoint_error`).
- [ ] Extend `canvas/queue.py` (`submit(..., message_id=None)`), `canvas/adapters/{codex,claude_code}.py`
  (`--include-partial-messages` on Claude Code, `text_delta` events on both), `canvas/bridge.py` (`GRAPH_JSON_BASE64`
  line in `build_prompt()`, ephemeral delta ring buffer, `completed_outputs` in `_finish()`), and `canvas/owner.py`
  (read-only `events` op), keeping all `t111` contracts 100% passing.
- [ ] Build `canvas/server.py` (127.0.0.1 loopback HTTP/SSE server, `server.lock`, `0600` `server.json` with
  `bearer_token` + `launch_secret`, Host/Origin/auth/CSP checks, all C1 `/api/*` routes, two-thread connected
  auto-dispatcher + 50 ms `events` pump handling live deltas and post-approval async completion, startup canonical-to-
  outbox reconciliation, latency recording, rate-limited auto-open).
- [ ] Build `canvas/public/{index.html,style.css,review.js}` (accessible Before/After SVG canvas, inspector, review
  drawer, composer with draft preservation & streaming preview, safe DOM rendering, keyboard navigation, responsive
  1,440×900 and 768×1,024 layout).
- [ ] Extend `canvas/cli.py` (`serve`, `serve-stop`, `ask`, `context`, `publish`, `feedback`, `acknowledge`, `reply`,
  optional `start --serve` / `connect --serve`), add optional `bdd canvas` dispatch in `install-global.sh`, and add
  non-counting optional canvas `skip` line to `tests/doctor.sh`.
- [ ] Verify headless browser rendering at 1,440×900 and 768×1,024 (using local Chrome if available) and run
  `bash tests/loop.sh` until `LOOP n/n` with `t112_canvas_review.sh`, `tests/mutants.sh`, `D1`, `lint.sh`,
  `enforcement.sh`, and `regress.sh` (including `t111_canvas_session_bridge.sh`) all passing.

## Out of scope this execute

- `canvas/evidence.py` / `canvas/public/evidence.js` (`C2`), `canvas/public/editor.js` (`C3`), `canvas/capture.py` /
  `export.js` (`C4`).
- Any edits to `install.sh` (core BDD never ships `canvas/`), `.claude/hooks/*`, `tests/inv/*`, `docs/cascade/laws/*`,
  human-owned lines in `hop-state.md` or `envelope.md`, or frozen oracle files.
- Any network calls to external CDNs or adding Node as a runtime requirement for the delivered product.

## Definition of done

1. `bash tests/loop.sh` prints `LOOP n/n` with `bash tests/ac/t112_canvas_review.sh` (`AC1`–`AC8`),
   `bash tests/mutants.sh`, `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`,
   `bash tests/enforcement.sh`, and `bash tests/regress.sh` (including `t111_canvas_session_bridge.sh`) all passing.
2. Connected review journey runs end-to-end with zero manual terminal relay/read/publish/refresh actions after initial
   connection and records measured local receipt, dispatch, and delta latencies — proven against `fake_codex_c1.py` +
   `ClaudeCodeAdapter` streaming unit check (and live Claude Code if Ask #1 requires it after human `claude auth login`).
3. `git diff` touches no `tests/inv/*`, law shards, human-owned cascade lines, `.claude/hooks/*`, `install.sh`, or
   frozen oracle files.

## What the user can do when this slice is done

- Connect a probed session (`bdd canvas start --repo . --host claude-code --serve --open` or `bdd canvas serve --repo .`),
  submit an initial prompt via `bdd canvas ask`, open the local review canvas automatically at a review checkpoint,
  inspect Before/After SVG graphs alongside safe source snippets, laws, and critique findings, submit an anchored
  question with one click, watch the streamed answer arrive on its original thread, and see valid checkpoint graph
  updates appear automatically — with approvals staying in the existing BDD signing flow.

## Files likely touched

- `canvas/store.py`, `canvas/context.py`, `canvas/publish.py`, `canvas/server.py`
- `canvas/public/index.html`, `canvas/public/style.css`, `canvas/public/review.js`
- `canvas/cli.py`, `canvas/owner.py`, `canvas/bridge.py`, `canvas/queue.py`, `canvas/adapters/codex.py`,
  `canvas/adapters/claude_code.py`
- `install-global.sh`, `tests/doctor.sh`

## What the agent must not touch

- `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`, `docs/cascade/laws/*`, `tests/inv/*`.
- `docs/cascade/05b-t112-canvas-review.oracle`, `tests/ac/t112_canvas_review.sh`,
  `tests/fixtures/t112/fake_codex_c1.py`, `tests/fixtures/t112/check_ui.mjs` during EXECUTE.
- `tests/ac/t111_canvas_session_bridge.sh`, `tests/fixtures/t111/*`, `install.sh`, `.claude/hooks/*`.

## D# IDs this slice can break

- `D1` (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6
  — validator `bash tests/inv/D1_context_budget.sh --grow 400` (must be in `/goal` on EXECUTE).

## Risks / UNKNOWNs that still block

1. **Mutation testing on `canvas/public/review.js`:** `tests/lib/mutants.py` mutates `.js` files (`C_EXT`) using
   operator flips (`==`/`!=`, `<=`/`>=`, `&&`/`||`, `true`/`false`, `!`). The frozen oracle runs `check_ui.mjs` against
   the exact `canvas/public/review.js` via Node `vm` to kill JS mutants quickly; `node` is present on macOS and
   `ubuntu-latest` CI, while the delivered companion itself requires zero Node to run.
2. **Live host availability (Ask #1):** Live Claude Code currently requires human `claude auth login` (and re-probe for
   `read_only`), and Codex `0.171.0` still lacks the `bdd` plugin. Closing `C1` without a live host turn requires an
   explicit human decision (Ask #1), mirroring `C0` decisions (2) and (5).
3. **Browser visual check at `1,440×900` and `768×1,024`:** The frozen oracle validates DOM/SVG/CSS semantics without a
   browser binary so it runs on headless Linux CI; during EXECUTE we will additionally inspect rendered layouts via
   local headless Chrome (`/Applications/Google Chrome.app`) and record observations in the EXECUTE report.

## Ask of you

1. **(Critique C1 — fixture vs live host proof for `C1`):** Neither host currently passes a live probe on this machine
   (Claude Code login expired; Codex lacks the `bdd` plugin). Recommend: **accept `C1` closing on the deterministic
   protocol fixture (`fake_codex_c1.py` + `ClaudeCodeAdapter` streaming test + real loopback HTTP/SQLite/UI), mirroring
   `C0` decisions (2) and (5)**, while keeping connected mode gated on a real passing live probe once you run
   `claude auth login`. Alternative: run `claude auth login` before EXECUTE and require a live connected review turn.
2. **(Critique C2 — `C0` decision 3 browser approval confirmation):** `C0` decision (3) noted that a stronger human
   confirmation than process ancestry belongs to the `C1` browser UI, whereas the `t112` brief keeps approvals in the
   existing BDD flow. Recommend: **keep native approvals terminal-only (`canvas approve` / existing BDD signing flow) in
   `C1`** (showing pending approvals read-only in the browser footer/drawer) and defer browser-triggered approval
   confirmation to a separate scoped decision/slice. Alternative: send back to add an authenticated `POST /api/agent/approve`
   confirmation flow to `C1`.
3. **Confirm optional launcher/doctor scope:** `C1` adds optional `bdd canvas` dispatch in `install-global.sh` and one
   non-counting optional `skip` line in `tests/doctor.sh`, while leaving `install.sh` completely untouched.
4. Review the spec, plan, critique dispositions (`C1`–`C10`), and re-pinned frozen oracle. Approve `EXECUTE`, or send
   back.

## Invariants this hop

- Handover: `bash tests/handover.sh --as antigravity/gemini`.
- `/goal`: n/a (GENERATE; set at EXECUTE start).
- Builder: `antigravity/gemini`.
- Plan inline under `# Stage 05b — PLAN`.
- INVARIANTS I1–I18: held.
- Reads: `envelope.md`, `hop-state.md`, `05b-briefs.md`, `laws/context.md`, `canvas-spec.md`, `plans/canvas-plan.md`,
  `canvas/{cli,owner,bridge,queue}.py`, `canvas/adapters/{base,codex,claude_code}.py`, `install.sh`,
  `install-global.sh`, `tests/doctor.sh`, `tests/lib/{laws,critique,mutants}.py`, `05b-t112-canvas-review-critique.md`.
