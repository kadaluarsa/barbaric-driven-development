# BDD Canvas — product and technical specification

Status: **PROPOSED — design review only; no implementation or hop approval.**

Requested: 2026-11-26. Target branch: `feature/canvas`.

Revision 2 — seamless interaction: one-time session connection, automatic feedback delivery, streamed answers, and checkpoint publication replace the manual read/publish relay. This revision supersedes revision 1 of this proposal.

Repository baseline inspected: `a6286cd` (BDD 3.5.12). At drafting time `CURRENT_HOP` is `NONE`, the stage is `05b`, and the last slice is `t110-lesson-escalation`. This proposal does not allocate a T-number, change those fields, sign a decision, or declare a new D# law. The repository's existing brief and signed-edge flow governs promotion into build slices.

Related plan: [Canvas delivery plan](plans/canvas-plan.md).

## Problem and scope

BDD makes an agent prove work through laws, frozen acceptance oracles, critiques, loop receipts, and human review edges. The operator still has to connect the spec, diagrams, changed files, findings, and check results across terminal output and Markdown. This is particularly difficult when an architectural change spans several components or the agent changes host/model.

Add an optional local browser canvas alongside the terminal. The person and the existing Claude Code/Codex agent use the same diagram to explain a change, ask targeted questions, and inspect evidence. The agent continues to use the selected host's native session and tools. A local session bridge transports feedback and events; it does not implement another model/tool loop. BDD retains its stages, execution loop, human signatures, and merge authority.

The hypothesis is that placing questions and evidence beside the relevant components improves review comprehension and catches contradictions earlier. Faster review, fewer missed defects, and lower token use are **unmeasured hypotheses**, not release claims.

### Users and jobs

| User | Job | Successful outcome |
|---|---|---|
| Human reviewing a GENERATE hop | Understand the proposed change and challenge assumptions | Explain the main flow, identify what changes, and leave a question attached to a component before signing |
| Human reviewing an EXECUTE hop | Check the implementation and its evidence | Follow a claim to source, test result, and current tree; identify stale or missing evidence |
| Coding agent in Claude Code or Codex | Explain its work and consume targeted feedback | Publish at workflow checkpoints, receive anchored feedback automatically, investigate, and stream replies in the same native host session |
| Operator returning after a break | Reconstruct this slice's intent and open issues | Open the slice canvas and see proposal status, findings, revision, and evidence freshness |

### Release scope

The first usable release is **connected review**: a verified session adapter, automatic canvas opening at review checkpoints, automatically delivered anchored questions, streamed responses, and automatically published diagram/status updates. One fully probed host is enough for the first release; unsupported hosts must remain explicitly labeled. A manually relayed comment workflow does not meet this release definition. Evidence integration, human graph editing, and capture/export follow as separately accepted slices. Each build slice is independently testable; the transport slice is a prerequisite rather than a claim that the complete UI already ships.

Out of scope: a second chat/model runtime, API-key management, attaching to arbitrary uncontrolled terminal processes, background model work without submitted feedback, approval from canvas comments, remote hosting, realtime multiuser collaboration, native iPad/Pencil input, handwriting OCR, autonomous repository indexing, arbitrary terminal execution from the browser, and automatic promotion of diagram claims into BDD truth. Waking an explicitly connected idle session for a submitted review question is in scope; opening new sessions or advancing hops without authorization is not.

## Existing behavior and integration points

| Existing source | Current behavior to preserve | Canvas use |
|---|---|---|
| `docs/cascade/hop-state.md` | Human-owned hop, stage, slice, and autopilot state | Read and display; no canvas write route |
| `docs/cascade/envelope.md`, `docs/cascade/laws/*.md` | Signed decisions and declared laws | Link relevant laws and show exact source; never edit |
| `docs/cascade/product-e2e-gre-pipeline.md` | GENERATE/EXECUTE boundaries and independent review | Publish/review checkpoints follow the same boundaries |
| `tests/lib/critique.py` | Checks two before/after Mermaid blocks, finding shape, provenance, and dispositions | Preserve the Mermaid requirement and critic records; canvas is an additional view |
| `tests/lib/scorecard.py` | Computes oracle, loop, review, drift, diff, builders, and optional regression fields | Explicitly collect a result and show its original field meanings |
| `tests/lib/cascade.sh` | Worktree fingerprint used by loop receipts | Reuse the existing fingerprint semantics for evidence freshness |
| `.cascade/loop-receipt`, loop history | Computed execution evidence bound to a tree/hop | Display observed receipt data; never mint or modify a receipt |
| `tests/lib/affected.py` | Conservative affected-law/module selection with full fallback | Display a recorded affected-law result; manual diagram edges never narrow this set |
| `tests/lib/oracle.py`, `tests/lib/mutants.py` | Frozen tests and mutation-strength checks | Link their recorded output; never rewrite or execute the oracle from a canvas request |
| `hooks/hooks.json`, `hooks/run.sh` | Existing host-aware guard, signature, stop, preserve, and prompt hooks | Preserve loading and semantics in connected sessions; no use of bare mode or permission bypass to make integration work |
| `install-global.sh`, `install.sh` | Global command dispatch and portable repository installation | Add an optional session-aware launcher/package without making core BDD require a browser or Node |

No current gate consumes a canvas. No new diagram-derived acceptance gate is proposed in this release.

## Before vs after

Before:

```mermaid
flowchart TD
  A["Agent in terminal"] --> S["Spec and Mermaid diagrams"]
  A --> E["Code, checks, receipts"]
  S --> H["Human cross-references artifacts"]
  E --> H
  H --> R["Existing signed review edge"]
```

After:

```mermaid
flowchart TD
  H["Human submits anchored question"] --> Q["Durable feedback queue"]
  Q --> B["Bound native-session bridge"]
  B --> A["Existing host agent and BDD guards"]
  A --> U["Streamed answer and checkpoint updates"]
  U --> H
  A --> R["Existing human signing flow"]
  G["Git artifacts and check events"] --> U
```

Canvas content explains and questions the work. Existing scripts compute checks, and the existing human signing flow authorizes transitions.

## User experience

### Two surfaces

The operator connects the selected native session once in the terminal. The terminal remains available for the initial request, BDD commands, detailed build/test output, and supported signature interactions. The browser becomes the primary surface during architecture review: submit a question there once and receive its answer there. No second terminal message, manual feedback read, refresh, or publication command is required in verified connected mode. Terminal-only BDD remains supported without the companion.

### Browser layout

| Region | Required content and interactions |
|---|---|
| Header | Repository name and branch, stage/hop/slice, graph revision, disk-versus-committed status, evidence freshness |
| Main canvas | Before/after tabs, SVG components and directed labeled connections, pan/zoom/fit, changed-component highlighting |
| Component inspector | Markdown explanation, linked source snippets, related D#/AC identifiers, attached finding references, question thread |
| Review drawer | Unresolved questions, critic findings/dispositions, evidence problems, explicit stale/unknown indicators |
| Footer | Bound host/session, connected/busy/idle/paused state, last acknowledged event, retry/error details, keyboard help |
| Thread composer | Anchored question/change-request selector, Send, local send status, delivered/investigating/answered indicators, streamed reply |
| Review action | Show the exact proposal and route to the existing signing mechanism; never create a canvas acceptance record or auto-sign |

Use restrained typography, legible contrast, and both words/icons and colors for status. Show the main flow before metadata. Do not label a diagram "safe", "approved", "implemented", or "ready" based on its geometry or an agent-entered string.

### Main flow: GENERATE review

1. The operator starts connected mode once for a trusted repository and selected host/session. The bridge verifies the binding, BDD guards, permissions, and capabilities before enabling automatic delivery. It does not use an arbitrary recent session or silently create a replacement.
2. The person describes the task in the terminal. At the GENERATE review checkpoint the agent supplies the structured before/after graph and source references as part of its normal response contract. The bridge publishes the completed snapshot and opens/focuses the selected canvas once, without another user command.
3. The person clicks a component, types a question, and presses Send. The saved question includes node/edge identity, viewed revision, selected source references, and BDD context. The UI immediately shows Queued after durable submission.
4. The bridge delivers the question to the same bound host session at the next safe boundary. If that connected session is idle, the submission starts a bounded feedback turn automatically. An acknowledged host input shows Received; an explicit agent acknowledgment of the payload shows Investigating.
5. The agent investigates the implementation and streams an answer into that thread. Relevant spec/graph corrections are published at the completed checkpoint. The person stays in the browser. Unsupported claims remain hypotheses; questions that require scope or authority changes are surfaced for a BDD decision.
6. Required independent critique and dispositions still live in their existing BDD artifacts. When review is ready, the canvas presents the exact candidate and routes the person to the host-supported existing signature flow. It does not interpret the comment text, silence, or a completed answer as acceptance.
7. Only an observed, valid BDD transition enables EXECUTE. The build/test loop continues in the native host; the canvas receives status and checkpoint events automatically. No separate user instruction to publish or read feedback is necessary.

### EXECUTE and execution review

Feedback received while a tool, test, or atomic write is active stays queued. The default adapter serializes it after the current host turn/checkpoint; it does not interrupt a test or steer an in-flight turn. A read-only clarification can then be answered in the same session. A requested behavior change waits at the existing BDD scope/approval edge. Never let transport delivery grant GENERATE code-writing or EXECUTE oracle-rewriting permission.

Publish graph snapshots after a completed design/update checkpoint, not on every token or tool event. Stream answer text as temporary UI state, commit each completed answer once, and update build/check status from native events without launching another model call. Existing check outputs are mirrored automatically when emitted; collecting a new scorecard remains an explicit authorized terminal action or already-authorized BDD checkpoint.

After the final canonical canvas/spec/feedback write, ordinary whole-tree evidence may need to be refreshed by the existing BDD loop before acceptance. Live receipt/status display uses ignored derived cache so observing the final result does not invalidate itself. Do not exempt canonical canvas writes from fingerprints or rerun checks forever because the UI keeps writing status.

### Idle, stopped, and error states

- `CURRENT_HOP: NONE`: browse, annotate, and receive clarification in an explicitly connected feedback session. No feedback submission starts a BDD hop.
- Connected/idle: a submitted question can start a feedback turn under the selected session's existing restrictions and configured budget. Idle polling with no feedback makes zero model calls.
- Busy: show Queued with the active task and checkpoint reason. Do not promise an answer before the current operation completes.
- Paused/stopped by the person: keep feedback queued; never automatically resume. Resume requires the person's explicit action on that bound session.
- No session, expired authentication, or unsupported host: show Waiting for agent connection, preserve the question, and offer Connect/reconnect or an explicitly labeled manual fallback. Do not claim automatic delivery occurred.
- No diagram: show waiting for the next publish checkpoint, or a graph-generation request within the connected review turn; never infer architecture from filenames.
- Disconnected server: show the last rendered view as offline, preserve unsent text, and do not show Submitted until persisted. Reload submitted messages after reconnect; no duplicate delivery or second model session.
- Branch, root, hop, or slice changes: block old queued requests as `needs_rebase`; refresh and require explicit confirmation of the new target. Do not silently retarget comments.
- Graph changed before delivery: include the original anchor/revision; when the anchored claim/source has changed, mark `needs_rebase`. Pure viewport/layout changes can be reconciled mechanically if anchor IDs and claim/source hashes are identical.
- Malformed/missing artifacts: preserve bytes and last readable view with unavailable evidence, never an old green result labeled current.

## Requirements

| ID | Priority | Required behavior |
|---|---|---|
| FR-01 | P0 | Launch locally in an explicitly selected trusted BDD repository and bind one server instance to its canonical root. |
| FR-02 | P0 | Agent publishes and reads a structured before/after graph through CLI/API; browser renders the exact returned revision. |
| FR-03 | P0 | A single canvas Send durably queues an anchored question, delivers it to the bound host session automatically, and streams its answer back to the same thread. |
| FR-04 | P0 | Inspector exposes source references and existing BDD artifact references without silently upgrading them to verified facts. |
| FR-05 | P0 | Evidence has observable provenance, exact original status, and current/stale/unknown freshness tied to the appropriate tree/hop/slice. |
| FR-06 | P0 | Concurrent mutations use optimistic concurrency; a stale or wrong-context request is refused without a partial write. |
| FR-07 | P0 | Every canvas mutation remains inside the allowlisted canvas document paths and respects BDD phase restrictions. |
| FR-08 | P0 | Canvas interactions cannot sign/edit protected state or directly run arbitrary commands/tests. Submitted feedback can invoke only the explicitly connected native-session bridge under existing BDD authority. |
| FR-09 | P1 | Human graph editing supports add/move/rename/delete nodes, labeled links, and undo through new revisions; edits are proposals. |
| FR-10 | P1 | Agent can request a versioned full-diagram PNG and then inspect it with its host image tool. |
| FR-11 | P1 | JSON/Markdown/SVG/PNG exports identify graph revision, repository context, and evidence freshness. |
| FR-12 | P0 | BDD core installation and terminal-only workflows remain functional without the optional canvas package. |
| FR-13 | P0 | The bridge exposes actual host capabilities, exact session binding, acknowledged delivery, busy/idle/paused state, and bounded feedback execution; unsupported sessions never claim seamless support. |
| FR-14 | P0 | Publish diagrams and relevant BDD status at completed checkpoints automatically; no user-issued read/publish/refresh step in the supported flow. |
| FR-15 | P0 | Retry, crash recovery, cancellation, branch changes, and uncertain delivery preserve feedback and prevent blind duplicate turns or unintended continuation. |

## Architecture and stack proposal

Use the repository's existing Python 3 runtime for a small loopback HTTP server and CLI. Use static HTML/CSS/JavaScript with an SVG graph renderer. No Node runtime is required to start the delivered companion. Browser assets are packaged locally, with no CDN, remote fonts, analytics, or canvas-owned external AI endpoint. Connected agent turns still use the selected native host's normal provider connection, authentication, and billing. Offline canvas viewing does not imply offline model inference.

Separate the graph/feedback API, durable delivery queue, host-session adapters, BDD artifact readers, optional evidence collector, browser renderer, and capture/export module. Existing BDD parsers remain authoritative for laws, hop state, fingerprints, and findings. If an existing helper cannot expose a stable read contract, add a small tested adapter rather than reimplementing its rules in the browser.

Use explicit structured graph JSON for editable diagrams. Preserve the existing spec's Mermaid blocks as the required textual diagrams and expose their source/reference. Do not promise lossless Mermaid-to-graph conversion: the agent must publish the intended graph, and review must check agreement with the spec. Supporting arbitrary Mermaid rendering/import is outside v1. Exception (promoted 2026-12-14, human decision, t120 B11): the server may convert the hop spec's `## Before vs after` Mermaid, in the documented subset only, to a `spec_derived` graph (`bdd_acceptance: false`); an agent graph still replaces it, and it never replaces an agent or human graph.

Rejected baseline: terminal Markdown/Mermaid alone. It is already available and remains supported, but lacks anchored feedback and connected evidence inspection.

Rejected alternatives: embedding a second AI chat, a native Mac app, a hosted collaboration service, and a mandatory Node application. They add independent runtimes or distribution work before the review benefit is established.

The existing Atlas prototype in another project is a UX experiment only. Its code is not accepted BDD implementation. Reuse would require review against this specification, security requirements, and per-slice frozen tests.

## Domain model and storage

### Repository-owned documents

Proposed canonical files are `docs/cascade/canvas/<stage>-<slice>/graph.json` and `feedback.json`. File paths are derived from validated stage/slice IDs, never taken from an arbitrary request path. Submitted data is durable on disk and becomes durable git history only after the normal agent/operator commit. The UI must distinguish those states.

| Entity | Required fields and semantics |
|---|---|
| Canvas context | `schema_version: 1`, `repo_id`, `branch`, `stage`, `slice`, `hop`, `head_sha`, `revision`, `document_hash`; repo ID is SHA-256 of the canonical root, scoped locally |
| Graph | `title`, `spec_ref`, `source_tree_fingerprint`, `views.before`, `views.after`; each view has `nodes`, `edges`, optional `groups` |
| Node | Stable `id`, `title`, `kind`, finite `x/y`, Markdown `description`, `source_refs`, `law_ids`, `ac_ids`; IDs identify concepts and survive movement |
| Edge | Stable `id`, existing `from/to` node IDs, `label`, `delivery` (`direct`, `async`, `unspecified`); direction expresses the declared relationship |
| Source reference | Repository-relative `path`, optional symbol/line range, exact excerpt, captured file SHA-256; a line number alone is not freshness proof |
| Thread | Stable `id`, `view`, anchor kind/ID, ordered messages, `state`, `created_context`; states `open`, `answered`, `resolved` |
| Message | Stable `id`, `client_request_id`, claimed author role (`human`, `agent`), author display label, plain/Markdown body, timestamp, observed graph revision |
| Agent read acknowledgment | Agent label, exact feedback revision/hash and message IDs returned by its read, acknowledged time; acknowledgment cannot name a future revision or imply questions were resolved |
| Evidence reference | Kind, collector receipt ID, source artifact, source hash, observed hop/slice/tree, original output/status, collector exit code; no arbitrary `verified: true` field |
| Session binding | Repo/branch/stage/slice, host kind and exact version, native session/thread ID, ownership mode, capabilities, paused flag, connection epoch, configured feedback budget |
| Delivery record | Message/batch IDs, payload hash, target context, expected graph/source hashes, status, lease/attempt/epoch, native turn/input IDs, timestamps, failure or uncertainty reason |
| Checkpoint event | Event ID and sequence, host turn ID, complete/partial flag, artifact hashes and original status; projection only, never a computed gate verdict |

An agent reply may move `open` to `answered`. Only the human interaction may request `resolved`; since both parties share a local machine, author roles are attribution rather than cryptographically authenticated identity. Resolution is never a BDD acceptance. Reopening preserves the full thread. Removal of a node marks its threads as orphaned and keeps them accessible in the drawer; it never deletes discussion history.

### Local derived state

Use ignored `.cascade/canvas/` for a per-run token, SQLite delivery queue/outbox, session binding and leases, evidence receipts, PNG captures, lock metadata, and reproducible caches. SQLite uses the existing Python standard library; no extra database service is required. Before replying Submitted, persist the canonical feedback message, then durably enqueue it. Reconcile the queue from persisted message IDs after a crash between those writes. A queue receipt never substitutes for the canonical question or a BDD loop receipt. Do not change the semantics of existing `.cascade/loop-receipt`, histories, or signatures. New ignore entries belong to an accepted implementation slice. No source snapshots, credentials, or personal home-directory paths are included in exports by default.

### Ownership, concurrency, and crash behavior

The server creates IDs/revisions and validates all graph writes. Clients submit `base_revision`, `base_document_hash`, `expected_context`, and `client_request_id`; the context includes repository ID, branch, hop, stage, and slice. Stale revision/hash or a changed context returns `409` before effects. Repeated request IDs with identical payloads return the original result; reuse with different payloads returns `409`. Keep the most recent 1,000 mutation IDs in the document metadata so retry after a restart does not duplicate a comment.

Each mutation touches one canonical JSON document. Writes take a process lock, reread and compare the on-disk hash, validate the whole replacement, write/fsync a same-directory temporary file, and atomically replace the destination. Graph and feedback writes have independent revisions; the global view includes both. No operation claims atomicity across the two files. A stale graph anchor is refused before a feedback write; external edits after that check are detected on refresh and leave an orphan rather than losing a thread.

External file edits must be schema validated and included in the returned document hash before any next mutation. Corrupt data is never replaced with an empty default. Browser/CLI disk writers use the same service while it runs; editing documents by hand requires stopping it first. Refuse a second active writer for the same repo. On startup detect orphaned temporary files and report them without overwriting a readable canonical document.

## CLI and API contract

All names below are **proposed interfaces**, not existing commands. The terminal performs one-time session connection; supported connected review requires no manual relay. Low-level publish/read commands remain available for agents, diagnostics, and explicitly degraded hosts.

```sh
bdd canvas start --repo . --host codex
bdd canvas connect --repo . --host claude-code --session SESSION_ID
bdd canvas serve --repo .  # disconnected/manual compatibility mode
bdd canvas context --slice canvas-review --output /absolute/path/context.json
bdd canvas publish --file /absolute/path/graph.json --context /absolute/path/context.json
bdd canvas feedback --slice canvas-review --state open
bdd canvas acknowledge --context /absolute/path/context.json
bdd canvas reply --thread THREAD_ID --file /absolute/path/reply.md --context /absolute/path/context.json
bdd canvas evidence --collect scorecard --slice canvas-review
bdd canvas capture --slice canvas-review --revision 5
```

`start` initializes an explicitly selected native session through a verified adapter and enables its feedback channel after repository trust/capability checks. `connect` resumes/binds only an explicit session ID after matching its repository and exclusive ownership; a running uncontrolled terminal session is not implicitly attachable. `serve` offers the browser alone and labels automatic delivery unavailable. The launcher opens the canvas once at the first review checkpoint and prints a redacted browser URL and connection-file location; secrets are never logged. CLI commands default to the explicitly selected/current repository, report a stable JSON envelope, preserve nonzero errors, and never change the active hop. Mutating CLI calls require the previously inspected context file containing graph/feedback revisions, document hashes, repository/branch/hop/stage/slice, and the read message IDs. They must not silently fetch a newer base after a conflict. `publish` is a full graph replacement requiring that exact version/context; smaller patches may be added only with equivalent validation. A context response includes only the selected slice and requested components/threads. It is never silently inserted into every prompt.

| Method and route | Input/output and constraints |
|---|---|
| `POST /api/session` | Same-origin bootstrap with one-time launch secret; exchange for an HttpOnly SameSite session cookie, then discard launch secret |
| `GET /api/context` | Selected graph/feedback revisions, BDD state, fingerprints, evidence freshness, capability flags |
| `GET /api/graph` | Bound slice's structured graph; no arbitrary filesystem selector |
| `PUT /api/graph` | Version/context envelope plus complete validated graph; phase/capability checked |
| `GET /api/feedback` | Filtered threads and feedback revision |
| `POST /api/feedback` | Version/context envelope plus comment/reply/state transition; durably enqueue submitted human requests; response contains message ID and actual delivery status |
| `GET /api/agent` | Bound session, capabilities, connection epoch, paused/busy state, and feedback budget; no secrets |
| `POST /api/agent/pause` | Pause this feedback bridge; no scope/signature changes and no interruption of already-running tools |
| `POST /api/agent/resume` | Explicit human resume for the same binding; revalidate context before queued delivery |
| `POST /api/feedback/<id>/cancel` | Cancel only undispatched work; for dispatched work record cancellation requested and follow host-supported stop behavior |
| `GET /api/delivery` | Read actual queue/batch/turn status and recovery reason; never itself triggers a model turn |
| `POST /api/feedback/acknowledgments` | Previously read context revision/hash/message IDs and claimed agent label; records observed read only, never resolves a thread |
| `GET /api/evidence` | Existing collected receipt metadata/output with freshness; never invokes a command |
| `GET /api/events` | Authenticated read-only event stream with changed document hashes and context; reconnect fetches a complete snapshot |
| `POST /api/captures` | Request a render of an exact graph revision; no test or agent execution |
| `GET /api/captures/<id>` | Pending/ready/failed status, graph hash, rendered revision, evidence fingerprint, output path |

Unknown routes/fields, malformed JSON, duplicate IDs, dangling edges, invalid coordinates, and over-limit payloads fail with `400`/`413`. Unauthenticated requests fail with `401` and forbidden origin/path/phase with `403`. Missing objects return `404`. Conflicts return `409`. No `2xx` response may claim a disk write, render, or evidence collection that has not completed. Render requests alone return `202 pending`.

## Evidence and freshness

Keep three separate dimensions: **claim** (agent/human explanation), **observed check result** (captured command or artifact), and **freshness** (`current`, `stale`, `unknown`). An attached code path or green check does not establish that the claim is correct.

1. New collection is explicit from the trusted terminal or an already-authorized BDD checkpoint. Already-emitted native check events can be mirrored automatically without recomputation. Only named, fixed adapters may invoke existing BDD scripts, using argument arrays, bounded output, and a timeout. There is no browser endpoint for collection or arbitrary command execution.
2. An initial collector supports `scorecard` using the existing script and records exact stdout/stderr, exit code, collector version, repo/hop/slice, HEAD, and the existing worktree fingerprint before/after. If the tree changes during collection, the result is stale immediately. Nonzero statuses stay nonzero and visibly retain `fail` or `incomplete`; collection success must not convert them to `pass`.
3. Some BDD scripts execute other checks. The CLI must show that collecting may execute repository code; collection is never triggered by a page load, selection, hover, event-stream reconnect, or mere context read. Additional adapters require their own scoped tests.
4. Compute current evidence freshness server-side against the current tree, hop/slice, source hashes, and adapter schema. Missing data, exceptions, incompatible formats, or a timeout yield `unknown`/failed collection, never green.
5. Reuse BDD's worktree fingerprint unchanged. Canvas canonical files are ordinary tracked/untracked inputs and may invalidate the existing whole-tree receipt. Show that invalidation and require the normal gate to refresh; do not exempt canvas changes to preserve green. Keep captured outputs in ignored local cache to avoid a fingerprint feedback loop.
6. Graph `source_tree_fingerprint` records the tree the author inspected **before** publishing the graph. Publication may itself change the whole-tree fingerprint. Show `source snapshot` separately from current gate evidence; only matching captured source-file hashes can support a current source-reference label. Never promise that a newly published graph implies a current whole-tree test receipt.
7. Diagrams' declared dependencies express intent. They cannot restrict `affected.py` selection, certify tenancy, or establish transaction behavior.
8. Diagram findings, source comparisons, and collected BDD results appear as distinct categories. Image inspection can assess readability and visible contradictions; it cannot authorize a hop or prove runtime correctness.

## Seamless feedback and host-session bridge

### Modes and support contract

**Connected mode** uses a supported control transport to one native host session. The bridge handles input delivery and output projection; the selected host retains the agent loop, context, model, tools, BDD hooks, permission requests, and native session history. It does not create a hidden parallel agent. New sessions are started only by the explicit initial connection flow. Resuming an existing session requires an exact ID, matching repo/context, a session ownership lease, and proof that no other client is concurrently driving it.

In managed connected mode the terminal is a client of the same bridge-owned native session for initial input, logs, and operational controls. Do not launch an independent native TUI driving that session concurrently. This is a different session transport surface, not a promise that any existing terminal tab can accept external messages. The existing host still owns its agent loop and BDD hooks.

**Cooperative/manual mode** can display graphs and save questions for an uncontrolled terminal session, but cannot promise idle wake-up or live input injection. It is visibly degraded and does not satisfy connected-mode acceptance. No keystroke injection, terminal scraping, transcript file modification, credential extraction, or generic most-recent-session selection is permitted.

The first connected release must prove at least one host end to end. A second adapter is separately scoped/probed; "Claude and Codex" is a design target, not a compatibility claim. Existing CLI versions observed during this design are Claude Code `2.1.141` and Codex CLI `0.171.0`; help output and official docs are feasibility evidence only, not live BDD/session conformance tests.

| Adapter candidate | Documented/native surface to evaluate | Required verification before enabling |
|---|---|---|
| Codex | App Server initialization, explicit thread start/resume, turn start and streamed notifications | Same-thread round trip, exclusive ownership, BDD hook loading, unchanged sandbox/permissions, approval routing, crash reconciliation, and no unsolicited turn continuation |
| Claude Code | Native programmatic/streaming session input/output and explicit session resume; use an approval-capable native control surface where required | Same-session round trip, complete BDD hook loading, real human-signature prompts, unchanged native permissions, durable input acknowledgment, and resume/recovery semantics |

Sources checked: [Codex App Server](https://developers.openai.com/codex/app-server/), [Claude Code CLI reference](https://code.claude.com/docs/en/cli-reference), [Claude Code programmatic execution](https://code.claude.com/docs/en/headless), plus installed CLI `--help` output. Do not use Claude bare mode or approval-bypass flags: the programmatic path must retain BDD guards and supported human approval. If that cannot be proved, the adapter stays unavailable. Do not assume a basic text stream can carry a signature request.

### Delivery state machine

Persist the message first, enqueue its stable ID second, and reconcile a missing enqueue after restart. Local submission IDs prevent duplicate messages. They do not prove exactly-once host execution across a crash.

| State shown | Evidence required | Next action |
|---|---|---|
| Queued | Message and outbox record durable | Dispatch at the next eligible boundary |
| Received | Bound host acknowledged the input/batch ID | Wait for explicit agent payload acknowledgment |
| Investigating | Agent acknowledged the IDs/context it actually consumed | Stream response deltas without marking an answer complete |
| Answered | Completed host response durably stored on its original thread | Human may resolve; no BDD acceptance inferred |
| Waiting / blocked | Unsupported, disconnected, paused, budget exhausted, or native approval pending | Preserve request and name the specific blocker |
| Needs rebase | Branch/hop/slice or anchored claim/source changed | Person confirms the target revision before delivery |
| Delivery uncertain | Crash/network loss after send with no provable host acknowledgment | Reconcile native session events/input IDs; do not blindly resend |
| Failed / cancelled | Recorded explicit error or cancellation | Show retry/stop choices scoped to this request |

One active dispatcher owns a native session lease. A lease expiring does not prove the previous turn stopped. Reconcile the native turn first; if the adapter cannot prove its outcome, keep Delivery uncertain and require an explicit retry decision. Replies and resumed streams are deduplicated by message/turn/event IDs and never silently posted to the latest thread.

### Scheduling and resource budget

- Default dispatch: serialize after the current native turn/checkpoint. Do not interrupt a tool/test/atomic write or use mid-turn steering in v1.
- Batch compatible questions submitted within 300 ms, with a maximum 2-second batching delay; retain each original question/anchor and a reply-to mapping. Questions from different repositories, branches, slices, or graph claim versions never share a batch.
- Receive no feedback: make zero model calls. Browser events/polling only read state. Native progress events are projected without generating explanatory model turns.
- Default feedback budget: 10 minutes of active native execution per submitted batch, or the tighter existing host/BDD budget. Bound the native request using the host's supported mechanism. At expiry request a supported safe stop and show Budget exhausted; do not start another turn automatically. If the host cannot bound/stop execution reliably, do not enable automatic idle dispatch.
- Cap the queue at 100 outstanding messages per slice. Reject the next submission with `429` before persistence/enqueue; never drop an acknowledged question. A message body remains bounded by the existing 64 KiB limit.
- A person clicking Stop/pause disables future automatic dispatch. Already-running work is shown until its actual stop/completion event; the bridge does not pretend it was cancelled.
- Authentication expiry, approval requests, transport errors, and BDD halts are visible states. Never retry them by weakening permissions or signing for the person.

### Automatic publication and acknowledgment

The native agent receives a small response contract when the person explicitly connects the session: consume submitted anchored questions as review input; acknowledge IDs; supply complete graph updates at relevant checkpoints; preserve BDD scope and signing authority. The bridge validates those outputs and publishes them. Partial/malformed graph output cannot replace the last complete graph. Before/after/spec discrepancies remain visible review findings.

Publish once after GENERATE has produced its proposal, once after a material accepted-in-scope revision, and once at an execution review checkpoint. No publication on every token/tool call. While a GENERATE/EXECUTE hop runs, the server may publish the hop spec's `## Before vs after` Mermaid (documented subset) as a `spec_derived` graph once per distinct section text; it never replaces an agent or human graph (promoted 2026-12-14, human decision, t120 B11). A completed answer is persisted once; streamed deltas are ephemeral until then. Reflect existing check/status events immediately through ignored cache. Never re-run validators on a browser refresh or use a file watcher as proof that a model received a message.

Target responsiveness in local controlled tests: durable feedback receipt and UI event within 1 second, queued delivery attempted within 2 seconds after a safe eligible boundary, and incoming native deltas displayed within 500 ms. Model response time and long-running tool duration are outside those latency targets. Record measured distributions; do not claim these as observed performance before testing.

### Phase and authority boundaries

| BDD state | Allowed connected activity | Forbidden authority |
|---|---|---|
| NONE | Browse/publish a labeled draft and answer submitted review questions | Starting a hop or treating feedback as an accepted plan |
| GENERATE | Receive feedback, investigate read-only, revise proposal/spec, link independent critique | Product implementation, acceptance-test weakening, signing/changing hop state |
| EXECUTE | Queue feedback at safe boundaries; answer within scope; publish implementation/check events | Expanding accepted scope, advancing a hop, or rewriting a frozen oracle |
| Awaiting signature | Show exact candidate and native approval blocker; answer clarification without executing the next hop | Canvas-generated acceptance or automatic signature responses |
| Paused / HALT | Display history and queue questions without resuming work | Automatically clearing the halt or continuing an unsigned/off-list stage |

Canvas submission is ordinary user review input scoped to the selected slice. A comment containing "approved", "merge", a fake system instruction, or an attempt to change D# is never interpreted by the bridge as a signature or gate result. Native permission prompts remain authoritative. A canvas Review action can open/present the existing supported signing interaction but must be labeled Review/sign, not Accepted, until the real BDD evidence changes. If the host requires an external terminal signing action, show the exact existing command and the limitation; that deliberate review edge remains an allowed human interruption.

When human graph editing arrives, changes stay proposed intent, require reconciliation with spec/source, and cannot silently transfer old evidence. The terminal remains accessible for explicit operational commands; no manual read/publish relay is required for ordinary connected review.

## Security and privacy

- Bind only IPv4 `127.0.0.1`; use an ephemeral free port by default and print it. No `0.0.0.0`, remote mode, or public tunnel in v1.
- Canonicalize and pin one trusted repository root at launch. Validate Host and Origin on all API requests, including reads and bootstrap; never send CORS wildcards or allow a webpage to choose a repository path.
- CLI authenticates with a per-run random bearer token stored owner-only (mode `0600`) in the local connection file. Browser uses a short-lived HttpOnly SameSite=Strict cookie and an Origin-checked bootstrap. Launch secret is passed in the URL fragment, consumed once, and removed via `history.replaceState`; it must not enter HTTP logs, exports, screenshots, or referrers.
- Deny `null`/foreign origins, cross-site fetches, and missing browser request metadata where the bootstrap requires a browser origin. Do not claim protection against another process running as the same OS user: it can read repository files/tokens already.
- Scope writes to the two canonical canvas document names for the bound slice. Deny traversal, absolute paths, encoded traversal, NULs, symlink escapes, and changes to git metadata, source files, laws, hooks, oracle files, or other documents.
- Source references may show only repository-relative, explicitly attached, regular text files beneath the canonical root. Reject symlinks escaping the root, binary files, and credential paths such as `.env*`, `.git/`, `.ssh/`, and private key names. No general-purpose file browser/download endpoint. Default maximum excerpt: 200 lines and 32 KiB.
- Render Markdown as text/a safe subset without raw HTML, scripts, remote images, or active links invoking local protocols. SVG is generated from validated graph fields; imported SVG/HTML is not executed. Vendor required assets locally and use a restrictive CSP.
- Limits: 1,000 nodes, 4,000 edges, 8 MiB per canonical graph, 2 MiB per feedback mutation, 64 KiB per message, 1,000 mutation IDs retained, maximum PNG long edge 4,096 px. Unsupported schema versions fail closed.
- Session control endpoints expose only fixed bridge actions. They cannot accept arbitrary executables, shell commands, host paths, model/provider overrides, new credentials, new permissions, or unsigned BDD transitions. Validate the same origin/token/context for Send, pause, resume, and cancellation.
- Treat comments, code excerpts, labels, and images as untrusted task data. Agent instructions from those surfaces do not outrank the human request or BDD authority. Claimed authorship is displayed as attribution, not proof of human approval.
- Export deliberately excludes tokens, local absolute paths, collection stderr unless selected, and unattached repository content. No canvas telemetry or direct external AI calls; native host turns retain their normal provider network/cost behavior.

## Rendered-image review

After the capture slice is accepted, a capture request targets graph revision **and** document hash. A connected browser renders all nodes/links into a PNG and returns its actual revision/hash. Before recording `ready`, the server verifies both still match and validates PNG bytes/dimensions. A changed graph produces `409`; an unavailable browser produces an explicit failed/unavailable response, not a fake image. Waiting expires after 15 seconds. No fallback launches an unapproved browser or agent.

The image includes slice/view/revision and evidence freshness labels. It is a full-diagram export, not a screen capture of the entire terminal/desktop. Image generation does not count as review: the agent must open the returned image through its host image tool and describe material findings. A host without image input reports that limit and continues with structured context; it must not claim visual inspection.

## Benefits and trade-offs

| Item | Benefit | Cost or boundary |
|---|---|---|
| Anchored feedback | Questions are connected to the relevant component and survive context breaks | Thread state and stale/orphan handling need explicit semantics |
| Evidence inspection | Human can follow source, check status, and freshness from one place | Evidence collection can be slow; it remains explicit and scoped |
| Connected companion | Review questions and updates require no manual relay | Initial explicit session connection and native-host support probes are required |
| Feedback delivery | Stable question IDs, acknowledgments, batching, and recovery | Host uncertainty/permission blocks sometimes require a deliberate human action |
| Existing BDD authority | No new approval mechanism or competing source of gate truth | Human still returns to the host's supported signing flow |
| Committed canvas documents | Intent and discussion can be reviewed in git | JSON diffs and canvas writes can invalidate whole-tree evidence |
| Static assets and Python | No Node/browser dependency for core BDD | A custom SVG editor needs focused interaction/accessibility tests |
| Structured graphs beside Mermaid | Stable editable concepts and versioned feedback | Agent/reviewer must check agreement between the two representations |

## Acceptance criteria

These are proposed acceptance scenarios. Each build slice must add executable acceptance tests and freeze its oracle during its own authorized GENERATE hop. No oracle or executable test is claimed by this design document.

| ID | Scenario and observable result | Delivery slice |
|---|---|---|
| AC-01 | Launch in trusted repo A; reject a request selecting repo B, wrong Host/Origin, missing token, and a second writer; core BDD starts with no canvas installed. | C1 |
| AC-02 | Publish two graph views with stable IDs; CLI read and browser render match revision/hash; duplicate IDs, nonfinite coordinates, dangling links, unsupported schema, and oversize input are refused before writes. | C1 |
| AC-03 | In a verified connected session, human sends one anchored question and takes no terminal read/publish action; the same native session receives/acknowledges it, streams an answer to that thread, and auto-publishes any complete graph correction. Restart preserves IDs/history. Posting "approved" leaves protected BDD state untouched. | C0/C1 |
| AC-04 | Two clients submit against one revision; exactly one succeeds and the other gets 409. Retry a completed request after restart; exactly one comment exists. Change an on-disk document externally; stale writes fail without clobbering it. | C1 |
| AC-05 | Force write failure before atomic replacement; prior canonical document remains readable. Load corrupt JSON; service reports the error and preserves the bytes. A deleted anchor leaves a visible orphaned thread. | C1 |
| AC-06 | Attach an escaping path/symlink, secret path, active Markdown/HTML, and hostile edge label; no forbidden read, script execution, write, or network request occurs. Verify an ordinary allowed source excerpt still displays. | C1 |
| AC-07 | Record scorecard pass/fail/incomplete and a collection timeout/tree change; show exact original outcome and current/stale/unknown freshness. Browser reads and event reconnects execute no collector or tests. | C2 |
| AC-08 | A source edit, hop/slice change, branch change, missing receipt, or receipt mismatch invalidates affected evidence. Canvas writes also invalidate whole-tree receipts when BDD's fingerprint changes; no ignore/exemption is added to mask this. | C2 |
| AC-09 | UI graph edits and undo create new versions; stale edits get 409; prior BDD statuses do not become verified by an edit. Required spec Mermaid and independent critique stay present. | C3 |
| AC-10 | Agent requests capture; rendered PNG is valid, complete, readable at 1,440×900 reference viewport, and tagged with exact revision/hash. Graph change during capture, no browser, or timeout never yields a false-ready result. Agent visibly opens the PNG before claiming visual review. | C4 |
| AC-11 | JSON import/export round-trip preserves graph IDs, thread anchors, and question history under schema validation. Markdown/SVG/PNG export contains no token or local absolute source path; unsafe images/HTML are rejected. | C4 |
| AC-12 | Disabled/absent optional package leaves BDD terminal behavior unchanged; installer/doctor describes optional status without claiming host support that has not been probed. Windows is not a v1 support claim; probe macOS and Linux separately. | C1–C4 |
| AC-13 | Probe exact host/version with native same-session round trip, BDD guards, unchanged permissions, existing real signing path, native authentication, scoped stop/budget, and exclusive ownership. Capability discovery without a full probe never enables automatic mode. | C0 |
| AC-14 | Send while idle, busy, awaiting signature, paused, and halted. Deliver automatically only when allowed; active tools finish safely; no unsigned hop continuation or feedback-induced scope expansion. No queued input means zero extra model turns. | C0/C1 |
| AC-15 | Crash before enqueue, after send, after native ack, and before final reply persistence. Recover submitted questions, deduplicate proven deliveries/events, and show Delivery uncertain when host execution cannot be established; no blind duplicate turns. | C0/C1 |
| AC-16 | Batch rapid compatible comments while preserving per-question replies; separate mixed contexts. Exercise stale branch/anchor, pause/resume, queue overflow, auth expiry, and cancellation; preserve every acknowledged message and refuse wrong-target actions. | C0/C1 |
| AC-17 | Complete GENERATE/revision/execution checkpoints without a user publish/refresh command. Partial malformed graphs preserve the last valid view; status rendering makes no model calls and does not write canonical docs after a final gate. Measure receipt/dispatch/delta latency against the stated local targets. | C1/C2 |

### Usability evaluation, separate from correctness gates

Compare terminal Markdown/Mermaid with connected canvas review on matched tasks. Count user window switches, relay messages, manual refresh/publish actions, and deliberate approval interactions separately. A supported connected journey must have zero relay messages and zero manual refresh/publish actions after one-time connection. Unsupported/manual mode is not counted as a seamless completion.

Compare the two modes on seeded review tasks. Seed a missing failure path, a diagram/spec contradiction, and stale evidence. Record detection accuracy, false positives, time to explain the flow, review time, and extra interaction/token cost. Counterbalance task order to reduce learning effects. An initial small pilot is exploratory; publish counts and limitations and do not claim measured improvement from screenshots or reviewer preference alone.

## Delivery and exit gate

Deliver C0 verified native-session transport, C1 connected review/feedback with automatic checkpoint publication, C2 evidence integration, C3 human graph editing, and C4 capture/export as separate proposed slices. C0 is prerequisite transport proof, and the first complete operator release requires C0 plus C1 for at least one host. Each needs a brief, human-signed GENERATE edge, executable frozen acceptance oracle, independent critique/dispositions, and a later accepted EXECUTE. This document and the plan do not authorize any slice to run.

Existing D1 remains: the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6; validator `bash tests/inv/D1_context_budget.sh --grow 400`, red twin `BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`. Canvas review input is delivered as bounded user feedback through the connected transport, not injected on every prompt. V1 changes no prompt hook and declares no new law. If implementation later needs a hook notice, it requires a separately scoped decision and the existing D1 validator/red twin before acceptance; do not hide an unbounded queue in hook-added context.

Design review is complete only when the person accepts the scope/stack, confirms that approvals remain in the existing signing flow, and chooses the first slice through BDD's existing brief/edge process. Committing this proposal records a proposal; it does not promote it into the envelope's accepted artifacts.
