# Stage 05b — t111-canvas-session-bridge — SPEC

## Problem and scope

The BDD Canvas proposal ([canvas-spec.md](canvas-spec.md), [canvas-plan.md](plans/canvas-plan.md)) aims to let an operator submit an anchored review question from a local canvas and receive a streamed answer from the **same** native coding-agent session, with zero terminal relay and without weakening BDD guards, permissions, or human signatures.

Before building the browser UI and HTTP server (`C1`), slice `C0` (`t111-canvas-session-bridge`) must prove the native transport, durable delivery queue, exclusive session ownership, BDD guards, and crash recovery on one installed host. The operator selected Codex CLI `0.171.0`. Claude Code stays unavailable in C0.

## Native host selection

Resolve the executable before probing. The two locally installed Codex binaries expose different protocols.

| Binary | Verified offline | Decision impact |
|---|---|---|
| `/opt/homebrew/bin/codex` reports `0.45.0` | Its generated request schema uses the legacy conversation API. | Return unavailable for this version. |
| `/Users/justlogout/.local/bin/codex` reports `0.171.0` | Its `app-server generate-json-schema --experimental` output includes `thread/start`, `thread/resume`, `thread/turns/list`, `turn/start`, `turn/interrupt`, `hooks/list`, `account/read`, and native approval requests with request IDs. | Use this version for C0. The live probe must still demonstrate hook enforcement, approvals, ownership, recovery, and safe stopping. |

The fixture uses the generated `0.171.0` schema. A successful fixture run exercises application behavior. Connected support also requires the constrained live probe.

Out of scope (brief): canvas HTTP server and browser UI (`C1`), a second hidden agent loop or model runtime, arbitrary terminal/TUI attachment, Claude Code runtime support in `C0` (left visibly `unavailable`), prompt-hook context changes (`D1` untouched), evidence collection (`C2`), graph editing (`C3`), PNG capture/export (`C4`), and any unsigned BDD hop or signature transition.

## Approaches considered

| Approach | Decision | Reason |
|---|---|---|
| A. Spawn one-shot `codex exec` per canvas question | rejected | Creates disconnected turns instead of one bound native session, and loses interactive session continuity and native approval/hook semantics. |
| B. Drive an uncontrolled terminal tab via PTY/keystroke injection | rejected | Violates `canvas-spec.md` trust boundaries: fragile, no structured input/turn ID acknowledgment, and cannot enforce exclusive ownership or crash reconciliation. |
| C. `codex app-server` JSON-RPC adapter + SQLite durable outbox/lease (`canvas/`) | Chosen | The installed `0.171.0` schema exposes the proposed native surface. Connected support depends on demonstrating each required behavior. |
| D. Implement both Codex and Claude Code adapters in C0 | rejected | `canvas-plan.md` requires proving one exact host/version end to end first; leaving `ClaudeCodeAdapter` visibly unavailable prevents partial, unprobed claims. |

## Before vs after

Before:

```mermaid
flowchart LR
  H["Human in browser or terminal"] -. "no connected bridge" .-> X["Manual relay or ad-hoc new session"]
  X --> C["No durable outbox, lease, or crash reconciliation"]
  C --> G["Risk of lost questions, duplicate turns, or detached context"]
```

After:

```mermaid
flowchart LR
  H["CLI / future UI feedback submit"] --> Q["Durable SQLite outbox + idempotency (canvas/queue.py)"]
  Q --> B["Exclusive SessionBridge + BDD guard check (canvas/bridge.py)"]
  B -->|"idle & allowed"| A["CodexAppServerAdapter via codex app-server (canvas/adapters/codex.py)"]
  B -->|"empty / busy / paused / HALT / awaiting_signature"| W["Zero model calls; explicit state or waiting_blocked"]
  A -->|"native turn ID, input item, streamed deltas, final reply"| Q
  A -. "crash before ack" .-> R["Look for exact persisted native evidence; block if delivery is ambiguous"]
```

| Case | Before | After |
|---|---|---|
| Empty queue / polling | No bridge | `tick` / `status` makes **0** native turn calls |
| Idle bound Codex session | Manual terminal message | Submit persists -> enqueues -> dispatches -> acknowledges (`received` -> `investigating` -> `answered`) in the same `thread_id` |
| Active turn in flight (`busy`) | Manual wait | Submission stays `queued`; dispatches only after active turn completes (no mid-turn interrupt) |
| Paused, `awaiting_signature`, or BDD `HALT` | Uncoordinated | Dispatch blocked (`waiting_blocked`); queued requests preserved; resume requires explicit human action |
| Crash after send before ack | Unknown outcome / manual retry | `reconcile()` recovers only from an exact match in supported native history. Missing or ambiguous evidence yields `delivery_uncertain` and blocks auto-dispatch. |
| Rapid compatible comments vs mixed context | Unbatched | Compatible same-context comments batch (`300 ms` window, `2 s` max delay) with per-question reply mapping; mixed contexts never share a batch; branch/hop/slice changes mark `needs_rebase` |
| Unsupported host (`claude-code` in C0) | Unchecked | Visibly `unavailable`; refuses `start` / `connect` without faking support |

## Benefits and trade-offs

| Item | Effect | Kind |
|---|---|---|
| Exclusive `codex app-server` bridge + SQLite outbox | Deterministic delivery state (`queued` -> `received` -> `investigating` -> `answered`) and crash reconciliation with zero duplicate blind turns | benefit |
| Strict BDD guard & hook preservation | Never uses `--bare`, approval-bypass flags, or `CASCADE_HUMAN`; `HALT` / pending approvals block dispatch visibly | benefit |
| Separate `probe` vs `probe --live` | Prevents `--help` or capability discovery from enabling automatic connected mode without a real constrained probe | benefit |
| Single initial host in C0 | `ClaudeCodeAdapter` remains visibly unavailable until its own probed slice; no silent fallback | trade-off |
| Local `.cascade/canvas/` derived state | Keeps SQLite outbox/leases/locks local and gitignored; adds `.gitignore` entry for `.cascade/canvas/` in EXECUTE | trade-off |

## Module contracts and file boundaries

All C0 runtime modules live under `canvas/` using Python 3 standard library only (`sqlite3`, `json`, `subprocess`, `fcntl`, `hashlib`, `uuid`, `pathlib`). Core BDD scripts (`tests/handover.sh`, `tests/loop.sh`, `tests/doctor.sh`, `.claude/hooks/*.py`, `.githooks/*`) remain runnable with `canvas/` absent.

1. `canvas/adapters/base.py`:
   - `AdapterCapabilities(host: str, version: str, supported: bool, reason: str, supports_stream: bool, supports_interrupt: bool, supports_turn_list: bool, preserves_bdd_hooks: bool)`
   - `ProbeResult(host: str, version: str, platform: str, capabilities_ok: bool, live_verified: bool, hooks_verified: bool, auth_ok: bool, details: dict)`
   - `HostAdapter` protocol: `capabilities()`, `probe_capabilities(repo_root)`, `probe_live(repo_root)`, `start_session(repo_root)`, `resume_session(repo_root, session_id)`, `start_turn(session_id, batch_id, prompt, budget_s)`, `interrupt_turn(session_id, turn_id)`, `list_turns(session_id)`, `read_events(session_id, timeout_s)`, `close()`.
   - Explicit exceptions: `UnsupportedHostError`, `AuthExpiredError`, `ApprovalRequiredError`, `TransportError`.
2. `canvas/adapters/codex.py`:
   - `CodexAppServerAdapter`: spawns `codex app-server` (never passes `--bare` or approval-bypass flags; pins `cwd` to canonical `repo_root`).
   - Use the `0.171.0` schema for handshake, account status, hooks, session, turn, and approval messages. Enable experimental protocol access in `initialize` for experimental requests. Query `thread/turns/list` with `itemsView: "full"` to locate the bridge-generated `[BATCH:<id>]` line in a `userMessage` item from the bound thread, paginating as needed to establish uniqueness. Persist the native turn ID on receipt and the native input item ID when it appears. Agent acknowledgment is structured message text containing `ACK <batch_id>: <space-separated-question-ids>` and per-question `REPLY <id>: <text>` records. Encode untrusted question bodies so they cannot add control records. Require the expected IDs and persist only a native-completed answer.
   - `probe_capabilities()` inspects the handshake and capabilities. `probe_live()` demonstrates the same-session round trip, actual BDD hook enforcement, native approval handling, safe stop, and restart recovery in a trusted repo.
   - Connected dispatch requires a successful live probe tied to the executable/version, platform, canonical repository, hook setup, and effective permission configuration. Missing or stale evidence blocks it. Fake adapters are injected only by tests.
3. `canvas/adapters/claude_code.py`:
   - `ClaudeCodeAdapter`: `capabilities().supported == False`; all lifecycle calls raise `UnsupportedHostError` with C0 unavailable status.
4. `canvas/queue.py`:
   - `FeedbackQueue(db_path: Path)`: SQLite WAL database under `<repo_root>/.cascade/canvas/bridge.db`.
   - Tables: `messages` (canonical persisted feedback before enqueue), `outbox` (queue items, state, `batch_id`, `payload_hash`, `expected_context_json`, `native_turn_id`, `native_input_id`, `attempt`, `lease_epoch`, `uncertain_reason`), `batches`, `replies` (deduplicated by `(message_id, turn_id)`), `session_binding`, `leases`, `idempotency_keys`.
   - Enforces `MAX_OUTSTANDING_PER_SLICE = 100` (`QueueOverflowError`), `MAX_BODY_BYTES = 65536` (`PayloadTooLargeError`), `client_request_id` idempotency (`ConflictError` on payload mismatch).
   - `submit(...)`: persists `messages` row first, then `outbox` row; `reconcile_unenqueued()` inserts missing `outbox` rows after a mid-submit crash.
   - `dequeue_compatible_batch(repo_id, branch, hop, stage, slice_name, graph_hash, source_hash, batch_window_ms=300, max_delay_ms=2000)`: batches only identical contexts and marks wrong-context items `needs_rebase`. Use the earlier of 300 ms since the latest compatible arrival or 2 s since the first queued item. Before that deadline a tick reports `batch_wait` without dispatch. Persist wall-clock enqueue time and use monotonic deadlines for active native work.
5. `canvas/bridge.py`:
   - `SessionBridge(repo_root: Path, adapter: HostAdapter)`:
   - Acquires an exclusive process lock at `.cascade/canvas/bridge.lock` and SQLite `session_lease` for cooperating dispatchers. `connect` reattaches to the exact registered managed session ID after its previous driver has exited, with native repo identity matching the canonical root and proof of sole control through the supported transport. `turn/start` can append to an active turn, so a status read alone cannot fence other clients. Refuse foreign, uncontrolled, or concurrently driven sessions when ownership cannot be proved.
   - Reads BDD phase and HALT from the existing hop and decision records. Use current hook/signing evidence for signature blockers, including unresolved entries in Git's existing `cascade-sign-pending` file when present. In Codex, surface an observed protected-edit denial through the existing external human signing path. Historical log entries alone cannot prove a signature is pending.
   - `tick()`:
     - Reads current BDD & queue state. If queue is empty -> returns `{"dispatched": False, "reason": "empty_queue", "model_calls": 0}` with **0** adapter turn calls.
     - Checks paused / halted / awaiting_signature / auth_expired / delivery_uncertain / busy -> blocks dispatch cleanly with explicit `waiting_blocked` or `busy` status.
     - Revalidates context -> marks mismatched queued items `needs_rebase`.
     - Dispatches one compatible batch via `adapter.start_turn(...)`, handles streamed deltas, explicit agent payload acknowledgment, and final reply persistence. A native approval request is presented with its request ID for a human response through the supported interaction. A pending BDD signature is a separate condition and uses the existing BDD signing path. Feedback text such as “approved” carries ordinary review intent only.
     - Enforces phase scope with native permission settings and existing BDD guards. `NONE` and `GENERATE` feedback runs read-only in C0. `EXECUTE` feedback stays inside the signed slice. Protected records and hop changes continue to require human authorization. If the host cannot enforce these restrictions, leave connected dispatch unavailable.
     - On timeout, request a native stop and block redispatch. Show the actual running or stopped state until native confirmation. In-flight cancellation is a durable request for the active owner to perform the native stop, with the same confirmation rule. Queued cancellation makes zero native turn calls.
   - `recover()`: reconciles pre-enqueue crashes, post-send pre-ack crashes (via `adapter.list_turns`), and post-ack pre-reply crashes.
   - `pause()`, `resume()`, `cancel(message_id)`.
6. `canvas/cli.py` and `canvas/__main__.py`:
   - Subcommands: `probe`, `start`, `connect`, `status`, `submit`, `tick`, `pause`, `resume`, `cancel`, `reconcile`.
   - Outputs single JSON object per invocation; preserves nonzero exit codes on errors; never modifies `hop-state.md`, `envelope.md`, `tests/inv/*`, or frozen oracles.

## Acceptance criteria mapping (C0: AC-13–AC-16)

- **AC1 (`AC-13`)**: Capability discovery vs live probe gating, `ClaudeCodeAdapter` visibly unavailable, `CodexAppServerAdapter` exclusive session binding, explicit `--session` resume only, BDD hook preservation (`hooks/list`), refusal of `--bare`/approval-bypass flags, auth verification.
- **AC2 (`AC-14`)**: Idle/busy/paused/`awaiting_signature`/BDD `HALT`/`CURRENT_HOP: NONE` dispatch state machine; zero model calls when queue is empty or dispatch is blocked; active turns finish before next dispatch.
- **AC3 (`AC-15`)**: Recover missing enqueue and lost replies exactly once. After send before acknowledgment, recover a unique native match and mark missing or ambiguous history `delivery_uncertain` without blind resend. Check idempotency and conflict rejection.
- **AC4 (`AC-16`)**: Compatible batching (`300 ms` / `2 s`) with per-question reply preservation, mixed-context separation, `needs_rebase` on branch/hop/slice/hash change, budget exhaustion (`turn/interrupt` -> `budget_exhausted`), queue overflow (`100` cap -> `queue_full`) and `64 KiB` body cap, auth expiry, and undispatched vs in-flight cancellation.
- **AC5 (Core BDD & D1 preservation)**: Core BDD (`tests/handover.sh`, `tests/dsharp_strength.sh`) works with `canvas/` absent; `D1` prompt hook budget stays green (`bash tests/inv/D1_context_budget.sh --grow 400`).

---

# Stage 05b — PLAN

## Goal

Implement the C0 adapter, queue, dispatcher, and CLI. Verify the frozen acceptance tests and run a real same-session probe against Codex CLI `0.171.0` in a disposable trusted repository.

## Oracle coverage

- Use the selected binary's actual request, event, and history shapes. Test exact persisted marker recovery, missing or ambiguous history, and distinct native and agent acknowledgments.
- Assert both successful connection to a valid managed session and rejection of foreign, missing, and concurrently driven sessions. Assert zero start and interrupt calls for pre-existing busy, signature, pause, and HALT blockers.
- Test ordinary native approval with a request ID separately from a pre-existing BDD signature blocker. Send approval-like feedback and verify protected files and signing state stay intact. Check attempted writes during read-only feedback and off-scope work during EXECUTE through the actual host probe.
- Verify one delivery after a repaired enqueue and one durable reply after repeated post-ack reconciliation.
- Use a controlled clock for the 300 ms batching window and 2 s maximum delay. Test simultaneous mixed contexts and verify each answer maps to its original question. Require stop confirmation and zero redispatch after budget exhaustion. Exercise both queued and in-flight cancellation.
- Run core BDD commands from a copy of the tracked tree with the optional `canvas/` package unavailable and the source checkout absent from `PYTHONPATH`.

## In scope this execute

- [ ] Run frozen oracle (`bash tests/ac/t111_canvas_session_bridge.sh`) first and confirm pre-implementation failures.
- [ ] Probe the transport gates first in a disposable trusted repository. In particular, confirm how the managed client retains the native approval request until the human resolves it, and how it proves exclusive control of the thread. If either is unsupported, record the evidence and stop the build before adding the queue.
- [ ] Add `.cascade/canvas/` to `.gitignore`.
- [ ] Implement `canvas/adapters/base.py`, `canvas/adapters/codex.py`, `canvas/adapters/claude_code.py` -> tested by AC1, AC2, AC3, AC4.
- [ ] Implement `canvas/queue.py` and `canvas/bridge.py` -> SQLite durable outbox, leases, idempotency, batching, state machine, crash recovery, budget/pause/cancel.
- [ ] Implement `canvas/cli.py` and `canvas/__main__.py` -> stable JSON envelopes and nonzero exit codes.
- [ ] Run the end-to-end real constrained probe against the approved binary. Record the exact version, platform, effective permissions, hook and signing evidence, restart reconciliation, stopped-turn confirmation, and same-session round-trip result in `docs/cascade/canvas-c0-codex-probe.md`. Stop if the host cannot preserve the required controls.
- [ ] Run `bash tests/loop.sh` with the frozen oracle (`bash tests/ac/t111_canvas_session_bridge.sh` + `bash tests/mutants.sh`) and standing `D1` check (`bash tests/inv/D1_context_budget.sh --grow 400`).

## Out of scope this execute

- Browser UI, static assets, HTTP server (`canvas/server.py`, `C1`).
- Enabling `ClaudeCodeAdapter` or claiming multi-host support.
- Editing `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`, `docs/cascade/laws/*`, `tests/inv/*`, or frozen oracle files.
- Editing `.claude/hooks/seam.py` or changing `D1`.
- Starting `C1` (`canvas-review`) or adding new `D#` laws.

## Definition of done

1. `bash tests/loop.sh` prints `LOOP n/n` with:
   - `VALIDATOR: bash tests/ac/t111_canvas_session_bridge.sh` passing (`AC1`–`AC5`).
   - `VALIDATOR: bash tests/mutants.sh` passing (`MUTANTS k/n killed` with no unanswered survivors).
   - `VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400` passing (`# standing`).
2. `docs/cascade/canvas-c0-codex-probe.md` documents the observed probe results for the exact approved binary and platform. Connected mode requires positive evidence for every live gate.
3. `git diff` is clean of any edits to `tests/inv/*`, law shards, human-owned cascade lines, or frozen oracle files.

## What the user can do when this slice is done

- Run `python3 -m canvas probe --repo <path> --host codex --live` to verify `codex app-server` transport, auth, and BDD hook compatibility on a trusted repository.
- Run `python3 -m canvas start --repo <path> --host codex` (or `connect --session <id>`), submit an anchored review question via `submit`, advance/reconcile delivery via `tick` / `reconcile`, pause/resume/cancel, and inspect durable state without touching BDD authority or spawning a second model runtime.

## What the agent must not touch

- `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`, `docs/cascade/laws/*`, `tests/inv/*`, `docs/cascade/05b-t111-canvas-session-bridge.oracle`, and `tests/ac/t111_canvas_session_bridge.sh` during EXECUTE.
- `.claude/hooks/seam.py` or any prompt-hook byte budget.

## D# IDs this slice can break

- `D1` (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6 — validator `bash tests/inv/D1_context_budget.sh --grow 400` (must be included in `/goal` on EXECUTE).

## Risks / UNKNOWNs that still block

The constrained live probe must demonstrate runtime hook enforcement, sole ownership, native permission routing, safe stopping, and durable correlation after restart. Start with these transport checks in EXECUTE. Leave connected mode unavailable and report any unmet requirement before investing in the remaining bridge work.

## Ask of you

Review this spec, the plan, and the revised frozen oracle. Approve EXECUTE or send back this stage.

## Invariants this hop

- Handover run with `bash tests/handover.sh --as Codex/GPT-6`.
- /goal set to: n/a (GENERATE hop; `/goal` is set at EXECUTE start)
- Model: Codex/GPT-6.
- Plan recorded inline under `# Stage 05b — PLAN`.
- INVARIANTS I1–I18: held
- reads: manifest for this stage — loaded as written (`envelope.md`, `hop-state.md`, `05b-briefs.md`, `laws/context.md`, `doc_parts.sh` ranges for `GENERATE 05b`)
