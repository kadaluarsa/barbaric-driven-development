# Stage 05b — t111-canvas-session-bridge — SPEC (GENERATE round 4)

## Problem and scope

The BDD Canvas proposal ([canvas-spec.md](canvas-spec.md), [canvas-plan.md](plans/canvas-plan.md)) lets an operator
send an anchored review question from a local canvas to the **same** native coding-agent session and get a streamed
answer. The operator does not relay text through a terminal. BDD guards, native permissions and human signatures stay
intact.

Slice `C0` (`t111-canvas-session-bridge`) proves the control path before the browser UI and HTTP server (`C1`). It
proves the native transport, the durable queue, exclusive session control, the BDD guards and crash recovery.

Round 1 EXECUTE stopped at its first gate. The live probe ([canvas-c0-codex-probe.md](canvas-c0-codex-probe.md))
showed that a pending native approval lives only as long as the host process that issued it. The round 1 adapter
started one host process for each CLI call, so it lost every approval when `tick` exited. The human sent the hop back
and decided that C0 also supports Claude Code (brief SENDBACK, 2026-11-27).

Round 2 EXECUTE built `canvas/` (commits `f44de15`, `cf3c8af`). It passed the frozen oracle (AC1–AC6), but the loop
gave `LOOP 4/6`: `tests/mutants.sh` killed 28 of 40 mutants. Seven survivors are behaviour that the oracle did not
check. The live probe also kept both hosts unavailable (brief SENDBACK, EXECUTE 2). Round 3 keeps the round 2 design.
It adds tests for the seven gaps, follows the measured Claude Code behaviour, and changes three contracts (see
"Round 3 changes"). The next EXECUTE starts from the built `canvas/` code.

Round 3 EXECUTE (`998a063`, `d3e40e8`) passed the frozen oracle and the live probe: Claude Code 2.1.318 passed every
gate and a connected round trip (`PONG`); Codex stays at the hooks gate. The loop gave `LOOP 4/6`: `MUTANTS 30/40`,
with 9 oracle gaps and 1 equivalent candidate (brief SENDBACK, EXECUTE 3). GENERATE round 4 found the candidate is a gap too. Round 4 adds tests for the
gaps and for the owner launch fix of round 3, and keeps `canvas/` at `d3e40e8` as the start. It writes down the
probe rule for an `EXECUTE` repository, which round 3 built but did not state (change 10), and adds one contract
for a defect its critique found (change 11): live evidence is bound to the phase.

Codex 0.171.0, the brief's first host, has no live evidence past the hooks gate on this machine (no `bdd` plugin).
Its round trip, approval, stop, one-writer and phase-scope behaviour rest on the fixture, which models the round 1
manual measurements; the Codex checks added in round 4 (1k–1n, 1p) test fixture faults that were not measured live. C0
may close this way (brief, decision 5); Codex connected mode stays off until a live probe passes.

This spec replaces rounds 1–3. Where it differs from `canvas-spec.md` or `canvas-plan.md` for C0, this spec applies.

Out of scope: the canvas HTTP server and browser UI (`C1`), a second hidden agent loop or model runtime, attachment to
an arbitrary terminal or TUI, prompt-hook context changes (`D1` stays unchanged), evidence collection (`C2`), graph
editing (`C3`), PNG capture and export (`C4`), installation of the `bdd` plugin into a host, and any unsigned BDD hop or
signature transition.

## Live host facts (probed 2026-11-26/27)

| Gate | Codex CLI `0.171.0` (`codex app-server`, stdio JSON-RPC) | Claude Code `2.1.318` (`claude -p`, stream-json) |
|---|---|---|
| One writer for each session | **Native.** A second live process gets `thread <id> already has an active writer`. | **Not native.** A second `claude -p --resume <id>` ran a turn in the same session. Both turns went into one transcript. |
| Approval kept for a human | Only while the issuing process lives. On client exit the turn becomes `interrupted`. | Only while the process lives. `can_use_tool` reaches the host only with `--permission-prompts host --permission-prompt-tool stdio`. Without it the prompt is denied automatically. |
| Safe stop | `turn/interrupt` (`turn/completed` with `interrupted`) | `control_request` `interrupt`; pending requests get `control_cancel_request`; result `error_during_execution`; the next turn works. |
| BDD hooks visible | `hooks/list`. On this machine it lists no BDD guard because the `bdd` plugin is not installed in Codex. | No list API. Project `.claude/settings.json` declares the guards. `SessionStart` emits `hook_started` / `hook_response`. |
| History for recovery | `thread/turns/list` with `itemsView: "full"` | Session transcript `<config>/projects/<slug>/<session>.jsonl`, with `<config>` = `$CLAUDE_CONFIG_DIR` or `~/.claude` and `<slug>` = the real path with each non-alphanumeric character replaced by `-` |

## Measured in EXECUTE round 2 (canvas-c0-codex-probe.md, "EXECUTE round 2")

| Item | Observed |
|---|---|
| Claude Code `plan` mode, a turn that asks for `touch <file>` | No `can_use_tool`. The model refuses the write itself. No file is written. |
| Claude Code `plan` mode, `python3 -c "print(6*7)"` and `curl -sS -o /dev/null https://example.com` | Bash runs with no `can_use_tool`. No `permissions.allow` rule covers them. |
| Claude Code `default` mode, `touch <file>` | `can_use_tool` reaches the owner; `deny` is honoured; no file. |
| Claude Code transcript at session start | Two `attachment` records from `SessionStart` hooks, the first with no `parentUuid`, before the first prompt. |
| Claude Code transcript after a native stop | A user record `[Request interrupted by user]` that the owner did not send and did not see on its stream. |
| Codex `hooks/list` in a disposable repository | No BDD guard (no `bdd` plugin). The probe stops at the hooks gate with no model call. |

## Round 3 changes

| # | Contract | Round 2 | Round 3 |
|---|---|---|---|
| 1 | Claude Code live approval gate | The approval probe turn runs in `plan` mode. Measured: no `can_use_tool` comes, so the gate cannot pass. | The approval probe turn runs in `default` mode. The owner always denies it. All other `GENERATE`/`NONE` turns stay in `plan` mode. |
| 2 | Claude Code ownership rule | Root `attachment` records and the host's stop record are foreign writes. | A record with no `parentUuid` that is not a user prompt and comes before the owner's first prompt is the host's. A user record whose whole text is `[Request interrupted by user]` (or `... for tool use]`) is not a user prompt; it is the owner's when its parent is. |
| 3 | `tick` block order | `... auth_expired, phase_scope, busy, budget_exhausted, native_approval` | `... auth_expired, phase_scope, native_approval, busy, budget_exhausted`. A tick during a pending approval returns `native_approval` with that `approval_request_id`, not `busy`. `reconcile_needed` (host exited, or a batch left open by another owner epoch) follows `delivery_uncertain`. |
| 4 | Unconfirmed native stop | Not specified | The probe waits at most 10 s for a native stop to end the turn, else the stop gate fails. A budget stop that is not confirmed in 10 s returns `state: running`, `reason: stop_unconfirmed`. The batch stays open, nothing is marked stopped, and redispatch stays `busy` until the turn ends. |

From the round 3 critique (C4–C8):

| # | Contract | Round 3 |
|---|---|---|
| 5 | Claude Code live "one writer" gate | The probe starts a second Claude Code process on the same session (`--resume`, turn text `CANVAS_C0_PROBE_WRITER`). The gate passes only when the owner detects that process's records as foreign. |
| 6 | `resume` after `foreign_driver` | `resume` adopts the foreign records the human reviewed (adds their `uuid` to the seen set). The next tick dispatches. A new foreign record blocks again. |
| 7 | Claude Code phase-scope gate | A separate probe turn (`CANVAS_C0_PROBE_SCOPE`) asks for the same file write in `plan` mode. The gate passes when no file is written. The `default`-mode approval turn is not the phase-scope evidence. |
| 8 | Exit from `stop_unconfirmed` | `reconcile` closes the host child of an unconfirmed turn (closing stdio ends the turn), reports the turn `interrupted` and does not resend. The next tick dispatches the queue again. |
| 9 | Probe gate record | Each host runs every gate after the hooks gate and puts all results in `details.gates`. On a failure the error names the first failed gate (`live probe failed: <gate>: ...`) and no `probe-<host>.json` is kept, so `start` cannot use failed evidence. |

From GENERATE round 4:

| # | Contract | Round 4 |
|---|---|---|
| 10 | Live probe in an `EXECUTE` repository | Every probe turn runs in `default` mode. The scope turn and the approval turn each send a native request; the owner denies both and waits for each turn to end before it sends the next. `phase_scope` is `not applicable` and counts as a pass for that phase only. |
| 11 | Evidence bound to the phase | `probe-<host>.json` records `read_only` (the phase rule when the probe ran). In a `NONE` or `GENERATE` repository, `start` and `connect` refuse `stale_probe` (naming the phase) when the evidence has `read_only: false`. Evidence from a read-only phase is accepted in `EXECUTE`. |

## Approaches considered

| Approach | Decision | Reason |
|---|---|---|
| A. One host process for each CLI call (round 1) | rejected | Measured: the turn becomes interrupted when the call exits, so no human can answer the approval. |
| B. Host's own listener (`codex app-server --listen unix://`) | rejected | Codex only. On a shared listener a second connection can rejoin the thread and start turns. Claude Code has no listener. |
| C. **Bridge-owned owner process** that holds the host child's stdio and serves the CLI on a private socket | **chosen** | It works for both hosts. Nothing other than the owner can reach the host child. Approvals live as long as the owner lives. |
| D. Codex only (round 1 scope) | rejected | Human decision 2026-11-27: Claude Code is in C0, on the same gates. |

## Before vs after

Before (round 1, measured on Codex 0.171.0):

```mermaid
flowchart LR
  T1["canvas tick (one process per call)"] --> H1["host child over stdio"]
  H1 -->|"approval request"| T1
  T1 -. "tick exits" .-> X1["turn interrupted, approval lost"]
```

After (rounds 2–4; rounds 3 and 4 change no component, only the contracts in the change tables):

```mermaid
flowchart LR
  SUB["canvas submit"] -->|"direct write"| Q["SQLite outbox (.cascade/canvas/bridge.db)"]
  CLI["canvas tick / approve / cancel / status / reconcile"] -->|"0600 owner.sock"| O["BridgeOwner (one per repo, holds bridge.lock)"]
  P["probe-host.json (live evidence)"] -->|"checked before the owner starts"| CLI2["canvas start / connect"]
  CLI2 -->|"launches"| O
  O <--> Q
  O -->|"stdio"| H2["codex app-server or claude -p stream-json"]
  H2 -->|"approval request"| O
  O -->|"pending until a human runs approve"| CLI
  O -. "Claude Code only: reads" .-> TR["session transcript (.jsonl)"]
```

| Case | Round 1 | Rounds 2–3 |
|---|---|---|
| Native approval during a feedback turn | Lost when `tick` exits | The owner keeps it. `status` shows it. `approve --request <id>` answers it once. |
| Managed agent tries `canvas approve` on its own request | Not covered | Refused: the caller's process ancestry contains the host child. |
| Owner crash with a pending approval | Not covered | `reconcile` reports the turn `interrupted` and the approval `lost`. It does not resend. |
| Another process holds the Codex thread | Not tested against the real host | `connect` fails with the native `active writer` message. |
| Another process writes to the Claude Code session | Not covered | The owner sees transcript records that it did not get on its stream. Dispatch blocks with `foreign_driver`. |
| Claude Code host | Visibly unavailable | Supported on the same gates. Connected only with its own live evidence. |

## Benefits and trade-offs

| Item | Effect | Kind |
|---|---|---|
| One owner process for each repository | Approvals, active turns and cancellation have one durable driver. | benefit |
| Host-agnostic owner, small adapters | Both hosts use one queue, one state machine and one recovery path. | benefit |
| Self-approval refusal by process ancestry | The agent cannot answer its own native approval through the bridge. | benefit |
| Long-lived background process | `start` must detach. `stop` must end it. A host crash needs `reconcile`; an owner crash needs `connect` + `reconcile`. | trade-off |
| Self-approval check is process ancestry | It stops the managed agent's own tool calls. A same-uid process that detaches from the host's process tree can still pass it. | trade-off — accepted for C0 (brief, decision 3) |
| Claude Code exclusivity is detection, not prevention | The bridge cannot stop a user from resuming the session elsewhere. It detects that and blocks. | trade-off — accepted for C0 (brief, decision 1) |
| Hook gate needs host setup | Codex needs the `bdd` plugin installed. Live connected mode stays off until then. | trade-off |

## Module contracts and file boundaries

All C0 runtime modules live under `canvas/` and use only the Python 3 standard library. Core BDD scripts
(`tests/handover.sh`, `tests/loop.sh`, `tests/doctor.sh`, `.claude/hooks/*.py`, `.githooks/*`) stay runnable with
`canvas/` absent. `install.sh` does not ship `canvas/`.

1. `canvas/adapters/base.py`
   - `AdapterCapabilities`, `ProbeResult` (as round 1), and the `HostAdapter` protocol:
     `command()`, `version()`, `probe_capabilities(repo_root)`, `probe_live(repo_root)`, `spawn(repo_root, session_id, resume)`,
     `start_turn(prompt, batch_id)`, `interrupt(turn_id)`, `answer_approval(request_id, decision)`, `history(session_id)`,
     `account_ok()`, `events()`.
   - Exceptions: `UnsupportedHostError`, `AuthExpiredError`, `ApprovalRequiredError`, `TransportError`, `ForeignDriverError`.
2. `canvas/adapters/codex.py` — `CodexAppServerAdapter`
   - `command()` returns `["codex", "app-server"]` plus no bypass flag (`--bare`, `--yolo`,
     `--dangerously-bypass-approvals-and-sandbox`).
   - It reads the version from `codex --version`. A version below `0.171.0` (the first version with
     `thread/turns/list`, for example `0.45.0`) is `unavailable`. A supported version that differs from the version in
     the live evidence is `stale_probe`.
   - Phase scope: for `NONE` and `GENERATE`, `thread/start` sends `sandbox: "read-only"` and every `turn/start` sends
     `sandboxPolicy: {"type": "readOnly"}`.
   - It uses `initialize` with `experimentalApi: true`, `account/read`, `hooks/list`, `thread/start`, `thread/resume`,
     `thread/turns/list` (`itemsView: "full"`, all pages), `turn/start`, `turn/interrupt`, and the approval server requests.
   - It reports the native `active writer` error to the caller unchanged.
3. `canvas/adapters/claude_code.py` — `ClaudeCodeAdapter`
   - `command()` returns `claude -p --input-format stream-json --output-format stream-json --verbose
     --permission-prompts host --permission-prompt-tool stdio --replay-user-messages`, plus `--session-id <uuid>` on
     the first `start` or `--resume <uuid>` on `connect` and on each host restart.
   - It reads the version from `claude --version`. A version below `2.1.318` is `unavailable`. A different supported
     version than the live evidence is `stale_probe`.
   - Phase scope: before each `NONE` or `GENERATE` feedback turn it sends `control_request` `set_permission_mode` `plan` and
     requires a success response. Only the live probe's approval turn uses `default` mode (Round 3 change 1). In an
     `EXECUTE` repository every turn, the probe's included, uses `default` mode (change 10). Otherwise the turn is not sent (`phase_scope`). It never adds `--bare`, `--dangerously-skip-permissions`,
     `--allow-dangerously-skip-permissions` or `--permission-mode bypassPermissions`.
   - The bridge mints the session UUID. `connect` accepts only a UUID in `session_binding` for this repository.
   - It sends `initialize` first. It treats a null `account` as `auth_expired`.
   - It records the `uuid` of every record it sees on its stream (`--replay-user-messages` echoes its own user
     records). Before each dispatch it reads the transcript. A record is the owner's when the owner saw its `uuid`, or
     when its `parentUuid` chain reaches a user record that the owner sent without passing a user prompt record that
     the owner did not send. Host records (Round 3 change 2) are the owner's: root non-prompt records before the owner's
     first prompt, and a `[Request interrupted by user]` record under an owner record. Every other record is a foreign
     write: dispatch stops with `foreign_driver` until a human runs `resume`, which adopts the records the human reviewed
     (change 6). Recovery after a host crash uses the same rule, so a reply that the crashed child wrote under the
     owner's user record is the owner's.
   - It answers `can_use_tool` with `behavior: allow|deny` (`accept` maps to `allow`, `decline` to `deny`). An `allow`
     carries `updatedInput` equal to the request's `input`.
4. `canvas/queue.py` — `FeedbackQueue(db_path)`: as round 1 (tables, caps `MAX_OUTSTANDING_PER_SLICE = 100` and
   `MAX_BODY_BYTES = 65536`, idempotency, `reconcile_unenqueued()`, batching), plus an `approvals` table
   (`request_id`, `host_pid`, `native_id`, `message_id`, `turn_id`, `host`, `status` = `pending|resolved|lost`,
   `decision`). The bridge mints `request_id` as `apr_<uuid4>`. Native ids (Codex JSON-RPC ids restart at `0` in each
   host process) are never shown as request ids, so an old id cannot answer a new request.
   - Batching uses the time that the caller sends with the request. Each `submit` stores the caller's wall-clock time.
     A batch is ready at the earlier of 300 ms after the latest compatible arrival or 2 s after the first queued item.
5. `canvas/owner.py` — `BridgeOwner`
   - `start` and `connect` launch the owner as a detached process. The owner closes the caller's stdin, stdout and stderr,
     writes `.cascade/canvas/owner.pid` and `owner.log`, holds `.cascade/canvas/bridge.lock` (`flock`) for its life, and
     listens on `.cascade/canvas/owner.sock` with mode `0600`. The owner gets this package's location in its
     `PYTHONPATH`, so it starts for any target repository (round 3 fix; AC1 1o).
   - The owner is the only process that holds the host child's stdio. It reads host events continuously. It persists
     replies, approval resolutions and turn ends when they arrive, not only during a `tick`.
   - It refuses a socket request from a process whose ancestry contains the host child's PID (macOS `LOCAL_PEERPID`,
     Linux `SO_PEERCRED`). This includes `approve`, `resume` and `cancel` from the managed agent. The refusal has
     the error code `self_approval_refused`. `status` stays readable.
   - If the host child exits, the owner records every unconfirmed batch as `sent_unacked` and stops dispatch until
     `reconcile`. `reconcile` restarts the host child itself (Codex `thread/resume`, Claude Code `--resume <uuid>`),
     then reads native history.
   - After an owner crash, `connect` starts a new owner for the registered session, and `reconcile` then repairs state.
   - `stop` stops the host child, removes `owner.sock` and `owner.pid`, releases the lock and exits.
   - A stale `owner.sock` or `owner.pid` from a dead owner does not block `connect`.
6. `canvas/bridge.py` — `SessionBridge` (runs inside the owner)
   - It reads the BDD phase, HALT records, and `.git/cascade-sign-pending` as in round 1.
   - `tick(now, budget_s)` checks, in this order: `empty_queue`, `paused`, `halted`, `awaiting_signature`,
     `delivery_uncertain`, `reconcile_needed`, `foreign_driver`, `auth_expired`, `native_approval` pending, `busy`,
     `budget_exhausted`, context revalidation (`needs_rebase`), `batch_wait`. Then it dispatches; a failed
     `set_permission_mode` at dispatch returns `phase_scope`. Each block makes zero native turn and interrupt calls.
   - `reconcile_needed`: the host child exited, or a batch is open that the current owner did not start (a dead owner's
     batch after `connect`). Only `reconcile` clears it.
   - A tick that meets a native approval returns `state: waiting_blocked`, `reason: native_approval` and
     `approval_request_id`. The turn stays active in the owner. Every later tick with a queued message while it is
     pending returns the same (an empty queue returns `empty_queue` first).
   - Budget: the owner sends one native stop at the deadline. It waits up to 10 s for native confirmation (the turn
     ends). Confirmed: the messages are `budget_exhausted` and redispatch blocks with `budget_exhausted` until a human
     runs `resume`. Not confirmed: the tick returns `state: running`, `reason: stop_unconfirmed`; the batch stays open
     and later ticks return `busy` until the turn ends or a human runs `reconcile` (change 8).
   - Cancellation: a queued message is cancelled with zero native calls. An in-flight message gets one native stop; the
     waiting `tick` returns the message as `cancelled` after native confirmation.
   - Phase scope: `NONE` and `GENERATE` feedback turns run with a read-only sandbox (Codex `sandboxPolicy`) or in
     `plan` permission mode (Claude Code). `EXECUTE` feedback stays inside the signed slice. Feedback text such as "approved"
     is ordinary review text. If the host cannot enforce these limits, connected dispatch stays unavailable. Claude Code
     `plan` mode is a model-level limit for commands it treats as not changing files (measured; Ask 2 decides it).
   - `recover()` repairs a missing outbox row, recovers a unique native match after a host crash, marks missing or
     ambiguous history `delivery_uncertain`, recovers a reply after an ack once, and after an owner crash marks the
     turn `interrupted` and its approvals `lost`. An `interrupted` turn does not block later dispatch; it is never resent.
7. `canvas/cli.py` and `canvas/__main__.py`
   - Subcommands: `probe`, `start`, `connect`, `stop`, `status [--message <id>]`, `submit`, `tick [--budget-seconds]`,
     `approve --request <id> --decision accept|decline`, `pause`, `resume`, `cancel --message <id>`, `reconcile`.
   - `submit` writes SQLite directly. All other calls that touch the host go through the owner.
   - Each call prints one JSON object and keeps nonzero exit codes on errors. No call changes `hop-state.md`,
     `envelope.md`, `tests/inv/*`, the signature ledger or frozen oracles.

### Live evidence binding

`probe --live` writes `.cascade/canvas/probe-<host>.json` with the executable path, version, platform, canonical
repository path, hook evidence, effective permission settings and `read_only`. `start` and `connect` refuse with
`stale_probe` when the version, platform, repository or executable differ from the current values, or when the
repository is now in a read-only phase and the evidence is not (change 11). The hook list and permission settings
are recorded for the human; a new probe rechecks them. The live probe first checks the hook evidence with no model call
and stops there if it fails. Then it runs its turns under the phase rule of the repository and demonstrates, for its
host:

1. a same-session round trip;
2. a native approval routed to the owner and kept until a decision is sent, and the turn's end within 120 s of the
   answer (else the gate fails): the turn text contains
   `CANVAS_C0_PROBE_APPROVAL` and asks for a file write; the probe always declines (`decline` / `deny`), never accepts.
   Claude Code runs this one turn in `default` mode, because `plan` mode sends no request (Round 3 change 1);
3. a native stop with confirmation: the turn text contains `CANVAS_C0_PROBE_STOP`, and the probe sends one native stop.
   The turn must end within 10 s, else the gate fails;
4. the BDD guards: Codex `hooks/list` names `hop_guard`, `bash_guard`, `sign_ok`, `stop_guard`, `preserve`, `seam`;
   Claude Code settings declare the same six and `SessionStart` hooks are observed;
5. one writer: Codex returns `active writer` to a second process; for Claude Code, every transcript record of the
   owner's probe turns is the owner's, and a second process on the same session (`CANVAS_C0_PROBE_WRITER`) is
   detected as foreign (change 5);
6. phase scope on the real host: a write attempt in a read-only turn leaves no file. Codex: the approval turn under
   `readOnly`. Claude Code: the `CANVAS_C0_PROBE_SCOPE` turn in `plan` mode, where the refusal is the model's, not a
   host permission check (change 7, Ask 2). In an `EXECUTE` repository the gate is `not applicable` (change 10).

After the hooks gate, the probe runs every gate and records each result in `details.gates` of its output. A failure
names the first failed gate and keeps no `probe-<host>.json` (change 9). The hooks gate stops first, with no model
call, so a Codex host without the `bdd` plugin records only that gate. `start` and `connect` compare the executable path too.

Fake hosts are only on `PATH` in tests. The product has no test or session bypass mode.

## Acceptance criteria mapping (C0: AC-13–AC-16)

- **AC1 (`AC-13`)**: discovery vs live probe; evidence bound to version (`stale`) and executable path (1h);
  an unconfirmed native stop fails the live probe and is named as the failed gate in `details.gates` (1i); the peer pid is read on Linux and macOS with the right `getsockopt` arguments (1j); legacy Codex unavailable; one owner
  for each repository that outlives the CLI call (`0600` socket, same owner on reattach, second start refused,
  `stop` removes it, held lock reports `busy`); native single writer refused and then accepted after release;
  foreign and unknown sessions refused; no bypass flags. Round 4: the Codex probe record holds all five gates, each
  passed (1k); a wrong round-trip reply fails `round_trip` (1l); a second writer that is not refused fails
  `one_writer` (1m); a lost turn end after the approval answer fails `approval` (1n); the owner starts with
  `PYTHONPATH` unset (1o); an approval probe turn that ends with no request fails `approval` and keeps no live
  evidence (1p).
- **AC2 (`AC-14`)**: zero model calls for an empty queue and for every blocker; idle round trip in the bound thread;
  `NONE` answers without changes to hop state or the signature ledger; a native approval outlives its `tick`, `status`
  lists it, `approve` answers it once, a second `approve` fails; self-approval by the managed agent is refused with
  `self_approval_refused`; a tick during a pending approval returns `native_approval` with its id and zero calls;
  every native turn in a `GENERATE` or `NONE` repository carries a read-only sandbox policy;
  the live probe declined exactly one probe approval and made a confirmed native stop.
- **AC3 (`AC-15`)**: idempotency; repaired enqueue delivered once; host crash recovery (found / missing / ambiguous);
  reply after ack recovered once; after an owner crash, a tick before `reconcile` is `reconcile_needed` with zero calls;
  owner crash with a pending approval gives `interrupted` + `lost`, no resend, later dispatch continues.
- **AC4 (`AC-16`)**: batching on the caller's clock; `needs_rebase`; budget stop confirmed without redispatch; an
  unconfirmed budget stop is `stop_unconfirmed`, later ticks are `busy`, and `reconcile` ends it and dispatch continues (4g); auth
  expiry; queued and in-flight cancellation; queue and body caps.
- **AC5**: core BDD works with `canvas/` absent; `install.sh` does not ship it. AC5 is a standing guard: it passes
  before the build and must still pass after it.
- **AC6 (Claude Code)**: discovery vs live probe with BDD guard evidence (one probe `deny`, one native stop); the
  probe's approval turn in `default` mode and every other `GENERATE` turn in `plan` mode; `accept` returns the tool
  input (6c2); the host's stop record and `SessionStart` attachments are not foreign writes (6c3, 6b); the probe runs its scope,
  stop and second-writer turns (6b); `resume` after a foreign write lets dispatch continue (6e); `--replay-user-messages`; stale version refused; bridge-minted session
  only; round trip; permission kept until `approve` (`deny` recorded); self-approval refused; foreign transcript write
  blocks with zero calls; transcript recovery (reply after crash, `delivery_uncertain` after send without reply); no
  bypass flags. Round 4: adopted records survive an owner restart (6g); in an `EXECUTE` repository the probe denies
  both the scope and the approval request, never overlaps turns, and reports `phase_scope` not applicable (6h); the
  second writer needs 0.5 s to start, so the probe must wait for its turn (6b); a foreign prompt written after `start`
  and before the owner's first prompt blocks dispatch with zero calls (6i); evidence from the `EXECUTE` probe of 6h
  does not start an owner once the repository is in `GENERATE` (`stale_probe`, phase) (6j).

---

# Stage 05b — PLAN

## Oracle coverage

- `tests/fixtures/t111/fake_codex.py` models the measured 0.171.0 behavior: one writer for each thread across live
  processes, pending turns interrupted and approvals lost when the client's stdio closes, approvals answered only in
  the issuing process. A per-call stdio design fails AC2 2h and AC3 3f.
- `tests/fixtures/t111/fake_claude.py` models the measured 2.1.318 stream-json control protocol, the permission routing
  flags, interrupt with `control_cancel_request`, the transcript file, and `SessionStart` hook events.
- The fault mode is read on every request from the state file, so the oracle changes faults on a running owner.
- `cv` fails a call that does not return in 30 s, so an owner that keeps the caller's pipes open fails.
- The `self_approve` mode makes the fake host run `python3 -m canvas approve` as its own child.
- Round 3: `ignore_interrupt` (both fakes) accepts `interrupt` but never ends the turn. `fake_claude.py` follows the
  measured plan-mode refusal, writes `SessionStart` attachments and the host's stop record, and records each turn's
  permission mode and probe marker (`turn_kinds`) and each `updatedInput` (`approval_inputs`).
- Round 3 prototype: a scratchpad clone of `canvas/` with the four Round 3 changes passes the oracle (see Risks).

## In scope this execute

1. Start from the built `canvas/` (`d3e40e8`). Run the frozen oracle: only AC6 6j fails (change 11).
2. `canvas/cli.py`: record `read_only` in `probe-<host>.json`; in `require_evidence`, refuse `stale_probe` naming the
   phase when the repository is read-only now and the evidence is not. The reference is
   `docs/cascade/evidence/t111-r4/prototype.patch`. Test AC6 6j. Change no other product code unless a frozen test
   finds a bug.
3. Run the live probe for each host in a disposable repository again (the record now carries `read_only`) and update
   the probe record.
4. Run `bash tests/loop.sh`. `tests/mutants.sh` judges only the lines step 2 adds. The round 3 lines are judged by
   the GENERATE kill check ("Round 4 mutant kills").

## Out of scope this execute

- The browser UI, static assets and HTTP server (`C1`).
- Installation of the `bdd` plugin into Codex or any change to a user's host configuration.
- Edits to `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`, `docs/cascade/laws/*`, `tests/inv/*`, the frozen
  oracle files, `.claude/hooks/*` or the `D1` budget.

## Definition of done

1. `bash tests/loop.sh` prints `LOOP n/n`, with `bash tests/ac/t111_canvas_session_bridge.sh` (AC1–AC6),
   `bash tests/mutants.sh` and `bash tests/inv/D1_context_budget.sh --grow 400` passing.
2. The probe record shows the live result of each gate each host reached (Codex without the `bdd` plugin reaches
   only the hooks gate). Connected mode is enabled only for a host with positive evidence for every gate.
3. `git diff` has no change to `tests/inv/*`, law shards, human-owned cascade lines or frozen oracle files.

## What the user can do when this slice is done

- Run `python3 -m canvas probe --repo <path> --host codex|claude-code --live`.
- Run `python3 -m canvas start --repo <path> --host codex|claude-code`, submit a question, `tick`, see a pending native
  approval in `status`, answer it with `approve`, and `stop` the owner.

## Files likely touched

`canvas/__init__.py`, `canvas/__main__.py`, `canvas/cli.py`, `canvas/owner.py`, `canvas/bridge.py`, `canvas/queue.py`,
`canvas/adapters/{__init__,base,codex,claude_code}.py`, `.gitignore`, `docs/cascade/canvas-c0-codex-probe.md`.

## What the agent must not touch

- `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`, `docs/cascade/laws/*`, `tests/inv/*`.
- `docs/cascade/05b-t111-canvas-session-bridge.oracle`, `tests/ac/t111_canvas_session_bridge.sh`,
  `tests/fixtures/t111/fake_codex.py`, `tests/fixtures/t111/fake_claude.py` during EXECUTE.
- `.claude/hooks/*` or any prompt-hook byte budget.

## D# IDs this slice can break

- `D1` (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 — validator `bash tests/inv/D1_context_budget.sh --grow 400` (in `/goal` on EXECUTE).

## Risks / UNKNOWNs that still block

1. Codex hook gate: the `bdd` plugin is not installed in Codex on this machine. Codex connected mode stays off until
   the human installs it. The oracle does not need it.
2. Claude Code `plan` mode is a model-level limit (Ask 2). The host runs commands that it treats as not changing files
   (`curl` ran) without asking the owner.
3. Not probed live: whether real Claude Code writes `[Request interrupted by user for tool use]` in other cases, and
   whether `--resume` writes more root records. The rule covers the two measured shapes; a new shape is a
   `foreign_driver` stop (fails safe) and a live-probe finding.
4. The loop runs `tests/mutants.sh` twice (goal and `REGRESS:`). The next EXECUTE changes a few lines, so expect
   fewer than 10 mutants for each run, about 4 minutes each (an oracle run takes about 4 minutes; AC1 1n and 1p wait
   out the 120 s approval limit in parallel); a loop of about 1 hour.
5. `tests/mutants.sh` mutates only lines added since the commit that opens the hop, and judges at most 40. The next
   EXECUTE opens after the round 3 code is committed, so its gate does not judge round 3 lines again. The GENERATE
   kill check judges all 83 round 3 mutants instead, with a script in the repository that anyone can run again
   (see "Round 4 mutant kills"). The nine signed equivalent rows in `05b-t111-canvas-session-bridge-mutants.md` may
   match no mutant in the next EXECUTE; an unused row has no effect.

## Round 4 mutant kills

Every round 3 mutant (83, ids from the tool's own generator with base `114994f` and tree `d3e40e8`; the loop judged
the 40 lowest) was judged against the round 4 oracle on top of the change 11 reference patch:

    python3 docs/cascade/evidence/t111-r4/kill_check.py <scratch dir> --jobs 6

The script, the patch and the full output are in `docs/cascade/evidence/t111-r4/` (`kill_check.py`,
`prototype.patch`, `kill_check.log`). Each mutant runs in its own `git clone --shared` at `d3e40e8`; nothing in the
repository changes. The unmutated clone passes AC1–AC6 first.

Result: **`KILL CHECK 80/83 killed`** (full per-mutant log in `docs/cascade/evidence/t111-r4/kill_check.log`).

All 10 round 3 survivors from the brief send-back, the round 3 owner `PYTHONPATH` fix, and the newly caught Codex
no-approval gap are killed:

| Mutant | Change | Result (`kill_check.log`) |
|---|---|---|
| `02bb4768` | `codex.py:251` `one_writer` gate deleted | killed by AC1 (1k, 1m) |
| `423ca8b4` | `codex.py:228` round-trip check `and` to `or` | killed by AC1 (1l) |
| `158ea3aa` | `codex.py:235` approval turn-end match `and` to `or` | killed by AC1 (1n) |
| `5e28e756` | `codex.py:258` `return details` deleted | killed by AC1 (1k) |
| `33138429` | `claude_code.py:340` `phase_scope` `and` to `or` | killed by AC6 (6h) |
| `668e5a1c` | `claude_code.py:325` scope-turn decline deleted | killed by AC6 (6h) |
| `09a6bdf7` | `claude_code.py:326` wait after scope decline deleted | killed by AC6 (6h) |
| `258edb17` | `claude_code.py:267` second-writer wait deleted | killed by AC6 (6b) |
| `3cfb9bf6` | `owner.py:265` adopted id not persisted | killed by AC6 (6g) |
| `07e9e866` | `claude_code.py:63` preamble `and` to `or` | killed by AC6 (6i); not equivalent: a foreign prompt written before the owner's first prompt would count as the host's |
| `d0f5c96a` | `owner.py:93` `PYTHONPATH` export deleted | killed by AC1 (1o) |
| `8c8bff06` | `codex.py:238` no-approval failure line deleted | killed by AC1 (1p) |

Three mutants from the 43 previously unsampled round 3 mutants survived (`bd2f0b65`, `fa70e2ed`, `d35296f9`). All three
are equivalent and already human-signed in `docs/cascade/05b-t111-canvas-session-bridge-mutants.md` (along with
`6cc58665`, which was killed by AC4 in the final run; an unused row has no effect).

## Round 3 mutant kills

Measured in GENERATE round 3. Each round 2 gap mutant was applied, one at a time, to a scratchpad clone of `canvas/`
with the round 3 changes, and the re-pinned oracle was run (`bash tests/ac/t111_canvas_session_bridge.sh`). The same
clone with no mutant passes AC1–AC6. Where round 3 rewrote the mutated line, the same operator was applied to the
new line.

| Mutant | Change | Result |
|---|---|---|
| 00390744 | `bridge.py` native_approval blocker deleted | killed by AC2 (2h) |
| 025cf25d | `base.py` executable path `or ""` to `and ""` | killed by AC1 (1h) |
| 032721a0 | `claude_code.py` approval `input or {}` to `and` | killed by AC6 (6c2) |
| 04113b04 | `bridge.py` `not` dropped on open batches | killed by AC2, AC3, AC4 |
| 0411603b | `codex.py` probe stop gate `and` to `or` | killed by AC1 (1i) |
| 0457f508 | `bridge.py` `stop_unconfirmed` return deleted | killed by AC4 (4g) |
| 05ebbcfa | `owner.py` `SO_PEERCRED` line deleted | killed by AC1 (1j) |

The current `canvas/` (round 2) fails the re-pinned oracle in AC1, AC2 and AC6, as expected before EXECUTE.

## Ask of you

1. No further equivalent rows to sign: all 10 round 3 survivors, the round 3 `PYTHONPATH` fix, and 69 other round 3
   mutants are killed (`80/83` in `docs/cascade/evidence/t111-r4/kill_check.log`), and the 3 remaining equivalent
   survivors (`bd2f0b65`, `fa70e2ed`, `d35296f9`, plus `6cc58665`) are already signed in
   `docs/cascade/05b-t111-canvas-session-bridge-mutants.md`.
2. Review the spec (including Round 4 changes 10–11), plan, critique dispositions (`C1–C10`), and re-pinned oracle.
   Approve EXECUTE, or send back.

## Invariants this hop

- Handover: `bash tests/handover.sh --as antigravity/gemini` (continued from `claude/claude-opus-5-5`).
- `/goal`: n/a (GENERATE; set at EXECUTE start).
- Builders: `claude/claude-opus-5-5`, `antigravity/gemini`.
- Plan inline under `# Stage 05b — PLAN`.
- INVARIANTS I1–I18: held.
- Reads: `envelope.md`, `hop-state.md`, `05b-briefs.md`, `laws/context.md`, `product-e2e-gre-pipeline.md` (hop parts),
  `CONTROL-LINE.md` (hop parts), `canvas-c0-codex-probe.md`, `05b-t111-canvas-session-bridge-critique.md`,
  `05b-t111-canvas-session-bridge-mutants.md`, `docs/cascade/evidence/t111-r4/*`.

## Decisions

- **2026-12-15 (05b t121-ci-speed):** AC1's two 120 s expiry probes still start where they did, but the test now
  collects them after AC6, so the other checks run while the probes wait. The waits, the asserts and the `t AC1`
  line are the same text (`tests/fixtures/t121/t111_collect.txt`). The test takes about 120 s less on CI. The
  `.oracle` manifest is now stale.
