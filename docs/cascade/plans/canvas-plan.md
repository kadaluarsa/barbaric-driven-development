# BDD Canvas Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. BDD authority takes precedence: these execution skills apply only inside an accepted slice's EXECUTE hop and cannot authorize another slice or human-owned state change.

**Goal:** Let a person submit one anchored review question on the canvas and receive a streamed answer and updated diagram from the same native coding-agent session, with no terminal relay or manual publication.

**Revision:** 2 — seamless connected review; supersedes the manual-relay plan.

**Architecture:** Optional Python loopback service/CLI, static browser/SVG client, durable SQLite delivery queue, and a capability-verified bridge to one native host session. The host owns the model/tool loop and BDD guards; the bridge transports scoped review input and projects events/checkpoints. Five delivery slices separate transport proof, connected review, evidence, editing, and capture; the first complete operator release requires transport plus connected review.

**Tech Stack:** Existing Python 3 runtime and standard library including SQLite, HTML/CSS/JavaScript, SVG, Git, native installed host control transports, and existing BDD helpers. No mandatory Node, hosted service, second model runtime, or CDN. An adapter needing another runtime must be separately proposed rather than silently expanding this baseline.

**Spec:** [../canvas-spec.md](../canvas-spec.md).

## Global constraints

- Status: PROPOSED; `feature/canvas` design work only, with `CURRENT_HOP: NONE` at drafting time.
- No current T-number, hop transition, product implementation, oracle, release change, or accepted artifact is created by this plan.
- Existing D1: the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6. V1 changes no prompt hook.
- Bind only IPv4 `127.0.0.1`. Authenticate CLI/browser; deny foreign origins and arbitrary paths/commands.
- Core BDD remains usable without the optional package, browser, or Node.
- Git artifacts stay canonical. Canvas comments and graph edits cannot sign, accept, advance, or merge.
- Preserve existing Mermaid/critique/oracle/loop/signature semantics. Do not exempt canvas files from the existing worktree fingerprint.
- Schema limits and error semantics are exactly those in the spec; capture wait is 15 seconds and PNG long edge is at most 4,096 px.
- Connected mode requires one-time explicit session binding, native input acknowledgment, exclusive ownership, and actual BDD/permission/signature probes. No implicit most-recent session or uncontrolled-TUI attachment.
- Manual fallback does not satisfy connected-mode acceptance. First release must support at least one exact host/version end to end.
- No feedback means zero model calls; queued delivery waits for safe boundaries. Default batch window 300 ms, maximum batching delay 2 seconds, 100 outstanding messages per slice, and 10-minute active feedback budget or tighter host/BDD budget.
- Native approval requests, pause, HALT, and uncertain delivery block automatic continuation. Never use bare mode, approval-bypass flags, keystroke injection, transcript mutation, or fabricated signatures.

## Plan boundary and promotion

This is a delivery decomposition for design review, not an executable 05b acceptance plan. Before a slice starts, its own authorized GENERATE hop must replace the relevant task below with its precise module interfaces, runnable acceptance tests, frozen oracle, and per-task commands. Do not manufacture an oracle for an inactive or unsigned slice. Human review chooses one slice at a time; no autopilot list is proposed. C0 transport verification is a release prerequisite; it does not imply the native host is already connected or that any model calls ran while writing this plan.

Proposed brief text for the normal brief flow:

> canvas-session-bridge: [feature] Prove a supported control transport to one explicit native Claude Code or Codex session while retaining BDD guards, native permissions, the existing signing path, exclusive ownership, and feedback execution limits. Done when one submitted message is acknowledged and answered in the same session, idle/busy/paused/HALT states behave as specified, and crash recovery never blindly duplicates a turn. Capability discovery alone is insufficient. Out of scope: canvas UI, a second agent runtime, arbitrary terminal attachment, hook context growth, and unsigned BDD transitions. Design: docs/cascade/canvas-spec.md, C0 and AC-13–AC-16.

> canvas-review: [feature] Build connected canvas review on the accepted session bridge: auto-open at review, publish a complete graph at workflow checkpoints, and deliver a single anchored question with a streamed answer on its original thread. Done when the supported journey needs zero manual terminal relay/read/publish/refresh actions after initial connection, while approvals remain in the existing BDD flow. Out of scope: advanced evidence collection, human graph editing, image export, remote access, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C1 and AC-01–AC-06/AC-12/AC-14–AC-17.

The briefs above are proposal text in this document, not entries in the accepted brief queue or signed edges.

## Proposed file boundaries

Paths in this table are implementation proposals, not files created by this spec task. Each accepted GENERATE spec must settle its exact module interfaces, packaging, and native-version protocol before execution.

| Proposed path | Responsibility | First slice |
|---|---|---|
| `canvas/cli.py` | Explicit repository/session selection, connect/start, low-level diagnostics, stable JSON envelopes | C0/C1 |
| `canvas/bridge.py` | Exclusive session binding, native input scheduling, event projection, safe pause/budget/recovery | C0 |
| `canvas/queue.py` | SQLite outbox/leases/IDs, idempotency, reconcile uncertain delivery and canonical feedback | C0 |
| `canvas/adapters/base.py`, `codex.py`, `claude_code.py` | Candidate adapter capability contract; implement/probe only the selected initial host, leave unsupported adapters visibly unavailable | C0 |
| `canvas/server.py` | Bound loopback HTTP/session/event lifecycle; no collection or shell execution routes | C1 |
| `canvas/store.py` | Schema validation, locks, disk hashes/revisions, idempotency, atomic document writes | C1 |
| `canvas/context.py` | Read existing BDD context and expose source/artifact references through bounded adapters | C1 |
| `canvas/public/index.html`, `style.css` | Accessible review shell and responsive layout | C1 |
| `canvas/public/review.js` | Read-only SVG graph, before/after selection, inspector, queued/received/investigating/answered thread UI | C1 |
| `canvas/publish.py` | Validate completed native graph/checkpoint payloads and publish once; keep streamed partial/status state derived | C1 |
| `canvas/evidence.py` | Explicit allowlisted CLI collector and provenance/freshness calculation | C2 |
| `canvas/public/evidence.js` | Original statuses, collector errors, stale/unknown/current indicators | C2 |
| `canvas/public/editor.js` | Human graph edits, proposed-intent labels, undo as new revisions | C3 |
| `canvas/capture.py`, `canvas/public/export.js` | Version-bound browser render requests and safe exports | C4 |
| `tests/ac/canvas_bridge.sh`, `tests/ac/canvas_review.sh`, `tests/ac/canvas_evidence.sh`, `tests/ac/canvas_edit.sh`, `tests/ac/canvas_capture.sh` | Future slice commands; map names to assigned IDs in authorized GENERATE; host probes record exact versions and actual results | C0–C4 |
| `install-global.sh`, `install.sh`, `tests/doctor.sh` | Optional distribution/launcher integration; core compatibility | Relevant accepted slice |
| `USAGE.md`, `INTEGRATION.md`, `README.md` | Operator flow, host limits, installation, trust boundaries, measured support | Relevant accepted slice |

No implementation should modify `tests/inv/*`, law shards, existing signed fields, frozen prior oracles, or signature files. Any later scope conflict goes back to the person.

## Task 0 / C0: Prove the native-session feedback transport

**Depends on:** accepted revised design and a human-signed C0 GENERATE/EXECUTE hop.

**Files:** proposed CLI/bridge/queue and one selected host adapter, transport fixtures/probes, operator trust/setup docs. Do not modify default BDD hooks or host permission policies.

**Consumes:** explicitly chosen repo/branch/session, native transport/version/schema, current BDD hooks and signing requirements.

**Produces:** a tested adapter capability report, exclusive native-session binding, durable input delivery with native IDs, safe scheduling, streamed responses, bounded execution, pause/reconnect handling, and explicit uncertain-delivery state.

- [ ] In C0 GENERATE, freeze AC-13–AC-16 transport tests plus fake-host protocol fixtures. Include idle/busy/paused/HALT/signature states, mixed-context batching, budget exhaustion, queue overflow, expired auth, and crash after native send before acknowledgment.
- [ ] Document the exact native API/flags/schema for the selected installed host. Official documentation and `--help` establish candidates, not runtime support. Preserve BDD hooks and the real signing path; if this fails, stop and propose a different supported transport rather than bypassing it.
- [ ] In C0 EXECUTE, implement one adapter and the SQLite outbox/lease protocol. Use one native session and one dispatcher; never create a second hidden agent loop.
- [ ] Run a real constrained same-session probe in a disposable trusted repository: submit one question, match native input/turn acknowledgment, observe response/permission/BDD behavior, and record the exact host/version/platform and artifacts. A mock-only pass does not establish host support.
- [ ] Kill/reconnect at each send/ack/answer persistence boundary. Reconcile using actual native IDs or show Delivery uncertain with dispatch stopped. Test zero model calls when the queue is empty.
- [ ] Run the slice oracle and existing required BDD checks, review the diff and security implications, and stop at C0 acceptance. Do not start C1.

**Independent result:** proven message transport and recovery semantics for one host. The complete seamless operator release still requires C1.

## Task 1 / C1: Review a diagram and exchange an anchored question

**Depends on:** accepted revised design and C0 transport; separately signed C1 GENERATE/EXECUTE edges.

**Files:** create CLI/server/store/context and static review client from the table; add the C1 acceptance suite; modify optional installer/launcher/doctor and operator docs only as settled in C1's spec.

**Consumes:** existing hop/spec/law readers; explicit graph JSON and repository context.

**Produces:** schema-v1 graph/feedback documents, authenticated local UI, automatic session-aware opening, checkpoint publication, anchored queue submission and streamed answer, exact revision/hash/acknowledgment, and safe source inspection.

- [ ] In C1 GENERATE, freeze AC-01–AC-06/AC-12/AC-14–AC-17, including hostile origin/path/symlink, concurrent revision writes, restart retries, atomic-write failure, corrupt JSON, queue reconciliation, partial graph rejection, and protected-file before/after hashes.
- [ ] In C1 EXECUTE, run those frozen tests first and preserve their failing output; implement only the C1 surface.
- [ ] Verify the connected user journey: initial task in terminal, automatically opened review canvas, one Send on a selected component, native received/investigating acknowledgments, streamed reply, automatic complete graph update, and human resolution. Record zero terminal read/relay/publish/refresh actions after connection. Test restart and wrong-context rebase without lost/duplicate comments.
- [ ] Browser-check 1,440×900 and 768×1,024, keyboard selection/focus, preserved unsent text, disconnected/unsupported/paused states, native approval routing, automatic-open rate limiting, and orphan anchors. Measure local receipt/dispatch/delta display targets from the spec; report actual observations.
- [ ] Run the assigned acceptance commands, applicable existing laws, and required standing checks through the ordinary BDD loop. Review the diff and stop at C1's acceptance edge.

**Independent result:** first complete seamless review release on the probed C0 host; no advanced evidence collector, graph editing, or capture required. Manual fallback is labeled and does not count as seamless.

## Task 2 / C2: Inspect BDD evidence and its freshness

**Depends on:** accepted C1; separate signed C2 hop.

**Files:** create `canvas/evidence.py` and `canvas/public/evidence.js`, add the C2 suite, extend CLI/context and docs. Any shared helper export must preserve the existing default output/exit code and get its own regression assertions.

**Consumes:** selected slice context, exact BDD fingerprint semantics, existing scorecard and source artifacts.

**Produces:** automatic projection of already-emitted BDD check/status events, explicit allowlisted `evidence --collect scorecard` when a fresh computation is requested, original statuses/provenance, server-computed freshness, and component evidence display.

- [ ] In C2 GENERATE, freeze tests for AC-07/AC-08: pass/fail/incomplete, timeout, source edit, context/branch mismatch, missing/malformed receipt, changed tree during collection, and canvas-only changes invalidating an existing whole-tree receipt.
- [ ] In C2 EXECUTE, mirror already-authorized native check/status events automatically and implement explicit collection plus a read-only browser evidence route. Never execute new checks from page load, hover, selection, reconnect, or context read.
- [ ] Prove no browser/API path can supply a shell string, select an executable, mint a loop receipt, or change a check result. Preserve the original script statuses and show unknown values explicitly.
- [ ] Record the case where publishing the graph changes the worktree fingerprint; show source-snapshot freshness separately from current gate evidence without adding a fingerprint exemption.
- [ ] Run the slice oracle and applicable existing regressions through BDD, review, and stop at C2's acceptance edge.

**Independent result:** check progress/results appear automatically, and the reviewer can inspect their original outcome and freshness without extra publication commands.

## Task 3 / C3: Let the person reshape proposed architecture

**Depends on:** accepted C1/C2; separate signed C3 hop.

**Files:** create `canvas/public/editor.js`, add the C3 suite, extend schema/API/CLI and docs only as accepted.

**Consumes:** C1 graph/feedback revision contract and C2 claim/evidence separation.

**Produces:** add/move/rename/delete components and labeled links, undo through new revisions, human-proposed-intent/reconciliation state.

- [ ] In C3 GENERATE, freeze AC-09 tests for edit/reload/undo, orphan-thread preservation, duplicate-ID rejection, stale writes, and evidence remaining stale/unknown after a claim changes.
- [ ] In C3 EXECUTE, implement graph editing without changing BDD authority or automatically rewriting the spec's Mermaid diagrams.
- [ ] Verify the agent reads the changed graph and explicitly reconciles it with the spec. Display unresolved representation disagreement; do not auto-promote the human drawing into an accepted plan.
- [ ] Browser-check pointer/keyboard interaction, pan/zoom/fit, before/after selection, and disconnected save failures.
- [ ] Run the slice oracle and normal BDD checks, review the diff, and stop at C3's acceptance edge.

**Independent result:** human and agent can revise the same proposed graph while the existing spec and signing flow govern implementation.

## Task 4 / C4: Inspect rendered diagrams and export the review

**Depends on:** accepted C1–C3; separate signed C4 hop.

**Files:** create capture/export modules, add the C4 suite, extend bound API/CLI and docs.

**Consumes:** revision/hash-bound graph, thread anchors, freshness metadata, connected browser renderer.

**Produces:** full-diagram PNG with exact version metadata, image-tool inspection workflow, safe JSON/Markdown/SVG/PNG export/import as scoped by AC-10/AC-11.

- [ ] In C4 GENERATE, freeze tests for no browser, 15-second timeout, graph edit during render, wrong hash/revision, malformed PNG bytes/dimensions, maximum long edge, token/path leakage, and JSON round-trip preservation of anchors/history.
- [ ] In C4 EXECUTE, implement pending/ready/failed capture state and explicit authenticated browser upload. Do not launch another agent/browser as a fallback.
- [ ] Request a PNG from the terminal, open it using the agent host's actual image tool, and record readability/flow findings. A host without image input must report unavailable, not visual success.
- [ ] Verify exports exclude launch secrets, cookies, local absolute source paths, and unattached source content; hostile labels remain inert.
- [ ] Run the oracle and ordinary BDD gates, review, and stop at C4's acceptance edge.

**Independent result:** agent can inspect a rendered diagram and the person can carry the review outside the browser without losing provenance labels.

## Validation and decision gates

| Gate | Evidence required | When |
|---|---|---|
| Design review | This spec/plan, source references, before/after diagrams, explicit scope and authority | Current proposal |
| Slice GENERATE | Concrete slice spec/plan, executable tests and frozen oracle, committed independent critique and answered findings | Before each build |
| Slice EXECUTE | Frozen oracle passes, applicable laws/standing checks, actual diff/review, current receipts/scorecard | Existing acceptance edge |
| Host support claim | Exact host/version/platform, actual native same-session delivery/ack/recovery, guards and signing behavior, and observed automatic review journey | C0 and before documenting support |
| Seamless interaction claim | Zero relay/read/publish/refresh actions after connection on a supported host; measured delivery states and local latency; deliberate approval interruptions counted separately | C1 acceptance |
| Benefit claim | Counterbalanced review tasks with accuracy, false positives, time, costs, and window switches | After useful connected prototype |

The current task validates document consistency, links, diff scope, and existing documentation checks only. It does not run a product loop, claim a frozen oracle exists, or start C1.
