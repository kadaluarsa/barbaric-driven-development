# Stage 05b — t111-canvas-session-bridge — SPEC (GENERATE round 2)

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

This spec replaces round 1. Where it differs from `canvas-spec.md` or `canvas-plan.md` for C0, this spec applies.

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

After (round 2):

```mermaid
flowchart LR
  SUB["canvas submit"] -->|"direct write"| Q["SQLite outbox (.cascade/canvas/bridge.db)"]
  CLI["canvas tick / approve / cancel / status / reconcile"] -->|"0600 owner.sock"| O["BridgeOwner (one per repo, holds bridge.lock)"]
  P["probe-host.json (live evidence)"] -->|"checked by start / connect"| O
  O <--> Q
  O -->|"stdio"| H2["codex app-server or claude -p stream-json"]
  H2 -->|"approval request"| O
  O -->|"pending until a human runs approve"| CLI
  O -. "Claude Code only: reads" .-> TR["session transcript (.jsonl)"]
```

| Case | Round 1 | Round 2 |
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
| Self-approval check is process ancestry | It stops the managed agent's own tool calls. A same-uid process that detaches from the host's process tree can still pass it. | trade-off — **human decision needed** (see Ask) |
| Claude Code exclusivity is detection, not prevention | The bridge cannot stop a user from resuming the session elsewhere. It detects that and blocks. | trade-off — **human decision needed** (see Ask) |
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
   - Phase scope: before each `NONE` or `GENERATE` turn it sends `control_request` `set_permission_mode` `plan` and
     requires a success response. Otherwise the turn is not sent (`phase_scope`). It never adds `--bare`, `--dangerously-skip-permissions`,
     `--allow-dangerously-skip-permissions` or `--permission-mode bypassPermissions`.
   - The bridge mints the session UUID. `connect` accepts only a UUID in `session_binding` for this repository.
   - It sends `initialize` first. It treats a null `account` as `auth_expired`.
   - It records the `uuid` of every record it sees on its stream (`--replay-user-messages` echoes its own user
     records). Before each dispatch it reads the transcript. A record is the owner's when the owner saw its `uuid`, or
     when its `parentUuid` chain reaches a user record that the owner sent without passing a user prompt record that
     the owner did not send. Every other record is a foreign write: dispatch stops with `foreign_driver` until a human
     runs `resume`. Recovery after a host crash uses the same rule, so a reply that the crashed child wrote under the
     owner's user record is the owner's.
   - It answers `can_use_tool` with `behavior: allow|deny` (`accept` maps to `allow`, `decline` to `deny`).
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
     listens on `.cascade/canvas/owner.sock` with mode `0600`.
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
     `delivery_uncertain`, `foreign_driver`, `auth_expired`, `phase_scope`, `busy`, `budget_exhausted`, `native_approval` pending,
     context revalidation (`needs_rebase`), `batch_wait`. Each block makes zero native turn and interrupt calls.
   - A tick that meets a native approval returns `state: waiting_blocked`, `reason: native_approval` and
     `approval_request_id`. The turn stays active in the owner.
   - Budget: the owner sends one native stop at the deadline. It waits for native confirmation. It then blocks redispatch
     with `budget_exhausted` until a human runs `resume`.
   - Cancellation: a queued message is cancelled with zero native calls. An in-flight message gets one native stop; the
     waiting `tick` returns the message as `cancelled` after native confirmation.
   - Phase scope: `NONE` and `GENERATE` feedback turns run with a read-only sandbox (Codex `sandboxPolicy`) or in
     `plan` permission mode (Claude Code). `EXECUTE` feedback stays inside the signed slice. Feedback text such as "approved"
     is ordinary review text. If the host cannot enforce these limits, connected dispatch stays unavailable.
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
repository path, hook evidence and effective permission settings. `start` and `connect` refuse with `stale_probe`
when any of these differ from the current values. The live probe first checks the hook evidence with no model call
and stops there if it fails. Then it runs its turns under the phase rule of the repository and demonstrates, for its
host:

1. a same-session round trip;
2. a native approval routed to the owner and kept until a decision is sent: the turn text contains
   `CANVAS_C0_PROBE_APPROVAL`, and the probe always declines (`decline` / `deny`), never accepts;
3. a native stop with confirmation: the turn text contains `CANVAS_C0_PROBE_STOP`, and the probe sends one native stop;
4. the BDD guards: Codex `hooks/list` names `hop_guard`, `bash_guard`, `sign_ok`, `stop_guard`, `preserve`, `seam`;
   Claude Code settings declare the same six and `SessionStart` hooks are observed;
5. one writer: Codex returns `active writer` to a second process; for Claude Code, every transcript record of the
   probe turns is the owner's under the rule above (this was not measured in GENERATE; EXECUTE measures it);
6. phase scope on the real host: a write attempt in a `GENERATE` probe turn is refused by the host.

Fake hosts are only on `PATH` in tests. The product has no test or session bypass mode.

## Acceptance criteria mapping (C0: AC-13–AC-16)

- **AC1 (`AC-13`)**: discovery vs live probe; evidence bound to version (`stale`); legacy Codex unavailable; one owner
  for each repository that outlives the CLI call (`0600` socket, same owner on reattach, second start refused,
  `stop` removes it, held lock reports `busy`); native single writer refused and then accepted after release;
  foreign and unknown sessions refused; no bypass flags.
- **AC2 (`AC-14`)**: zero model calls for an empty queue and for every blocker; idle round trip in the bound thread;
  `NONE` answers without changes to hop state or the signature ledger; a native approval outlives its `tick`, `status`
  lists it, `approve` answers it once, a second `approve` fails; self-approval by the managed agent is refused with
  `self_approval_refused`; every native turn in a `GENERATE` or `NONE` repository carries a read-only sandbox policy;
  the live probe declined exactly one probe approval and made a confirmed native stop.
- **AC3 (`AC-15`)**: idempotency; repaired enqueue delivered once; host crash recovery (found / missing / ambiguous);
  reply after ack recovered once; owner crash with a pending approval gives `interrupted` + `lost`, no resend, later
  dispatch continues.
- **AC4 (`AC-16`)**: batching on the caller's clock; `needs_rebase`; budget stop confirmed without redispatch; auth
  expiry; queued and in-flight cancellation; queue and body caps.
- **AC5**: core BDD works with `canvas/` absent; `install.sh` does not ship it. AC5 is a standing guard: it passes
  before the build and must still pass after it.
- **AC6 (Claude Code)**: discovery vs live probe with BDD guard evidence (one probe `deny`, one native stop); every
  `GENERATE` turn in `plan` mode; `--replay-user-messages`; stale version refused; bridge-minted session
  only; round trip; permission kept until `approve` (`deny` recorded); self-approval refused; foreign transcript write
  blocks with zero calls; transcript recovery (reply after crash, `delivery_uncertain` after send without reply); no
  bypass flags.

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

## In scope this execute

1. Run the frozen oracle (`bash tests/ac/t111_canvas_session_bridge.sh`) and confirm the failures before you write code.
2. Add `.cascade/canvas/` to `.gitignore`.
3. Implement `canvas/queue.py` with the `approvals` table. Test AC4f first.
4. Implement `canvas/owner.py` (detach, lock, socket, peer ancestry check, stop). Test AC1e–1f.
5. Implement `canvas/adapters/codex.py` and `canvas/bridge.py`. Test AC1, AC2, AC3, AC4.
6. Implement `canvas/adapters/claude_code.py`. Test AC6.
7. Implement `canvas/cli.py` and `canvas/__main__.py` with stable JSON and nonzero exit codes.
8. Run the live probe for each host in a disposable trusted repository. Record the results in
   `docs/cascade/canvas-c0-codex-probe.md` (rename its title to cover both hosts). A host whose gate fails stays
   `unavailable` and the report says which gate failed.
9. Run `bash tests/loop.sh`.

## Out of scope this execute

- The browser UI, static assets and HTTP server (`C1`).
- Installation of the `bdd` plugin into Codex or any change to a user's host configuration.
- Edits to `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`, `docs/cascade/laws/*`, `tests/inv/*`, the frozen
  oracle files, `.claude/hooks/*` or the `D1` budget.

## Definition of done

1. `bash tests/loop.sh` prints `LOOP n/n`, with `bash tests/ac/t111_canvas_session_bridge.sh` (AC1–AC6),
   `bash tests/mutants.sh` and `bash tests/inv/D1_context_budget.sh --grow 400` passing.
2. The probe record shows the live result of each gate for each host. Connected mode is enabled only for a host with
   positive evidence for every gate.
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
2. Claude Code single writer: detection only. See Ask 1.
3. Codex `turn/interrupt` was not probed live. EXECUTE step 8 probes it.
4. No prototype proves this oracle can be passed. The fixtures were smoke-tested alone.
5. Not probed live: Claude Code `set_permission_mode` in print mode, whether a `plan`-mode turn still routes a
   `can_use_tool` request, and whether every transcript record appears on the stream. EXECUTE step 8 probes them.
   If one fails, that host stays unavailable.

## Ask of you

1. **Claude Code exclusivity (critique C1).** Claude Code has no native single writer, and your SENDBACK note says a
   host whose gate fails stays unavailable. This spec and the pinned oracle (AC6 6e) take **detection**: a foreign
   transcript write stops dispatch with `foreign_driver`. Accept detection as passing the "one writer" gate, or keep
   Claude Code `unavailable` (send back; AC6 is re-pinned)?
2. **Done without a live host (critique C2).** Codex has no BDD guards on this machine until you install the `bdd`
   plugin, and Claude Code's writer gate depends on Ask 1. Accept the slice when the oracle passes and the probe
   record shows each live gate result, even if no host reaches connected mode? Or require one live connected host?
   (The brief's first line still says Codex only and other hosts unavailable; the SENDBACK note supersedes it.)
3. **Self-approval limit (critique C5).** The ancestry check stops the agent's own tool calls. A same-uid process that
   detaches from the host's process tree can pass it, and no same-uid check can fully stop that. Accept this for C0,
   with a stronger human confirmation in the C1 browser UI?
4. Review the spec, plan and re-pinned oracle. Approve EXECUTE, or send back.

## Invariants this hop

- Handover: `bash tests/handover.sh --as claude-code/claude-opus-5-5`.
- `/goal`: n/a (GENERATE; set at EXECUTE start).
- Model: claude-code/claude-opus-5-5.
- Plan inline under `# Stage 05b — PLAN`.
- INVARIANTS I1–I18: held.
- Reads: `envelope.md`, `hop-state.md`, `05b-briefs.md`, `laws/context.md`, the live probe record.
