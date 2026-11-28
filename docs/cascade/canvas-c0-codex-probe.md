# Canvas C0 — live transport probes: Codex CLI 0.171.0 and Claude Code 2.1.318

Slice: `t111-canvas-session-bridge`, EXECUTE 05b, 2026-11-26. Builder: claude-code/claude-opus-5-5.
This record answers the plan's first EXECUTE step: "Probe the transport gates first ... If either is unsupported,
record the evidence and stop the build before adding the queue."

Round-1 result: **the build stopped before the queue.** At that time no file under `canvas/` existed. The EXECUTE
result of round 2 is in the last section, "EXECUTE round 2 — `canvas probe --live`".

## Host

| Item | Value |
|---|---|
| Executable | `/Users/justlogout/.local/bin/codex` |
| Version | `codex-cli 0.171.0` (user agent `bdd-canvas-probe/0.171.0 (Mac OS 27.0.1; arm64)`) |
| Platform | macOS 27.0.1, arm64 |
| Auth | `account/read` returned a ChatGPT `plus` account |
| Protocol | `initialize` with `capabilities.experimentalApi: true` |
| Thread settings | `thread/start` with `approvalPolicy: on-request`, `sandbox: read-only`; the server returned `readOnly`, `networkAccess: false` |
| Test repository | Disposable Git repository in the session scratchpad. It is not this repository. |
| Other app-servers on the machine | ChatGPT.app app-server, and a managed daemon `0.172.0` on `unix://`. The probe did not touch them. |

The probe made 3 small model turns (two one-line replies, one `touch` request). The `touch` command did not run.

## Gate 1 — exclusive control of the thread: SUPPORTED across processes

| Step | Observed |
|---|---|
| Process A (stdio) starts a thread and completes one turn (`PROBE-A-OK.`) | ok |
| Process B (separate stdio `codex app-server`) sends `thread/resume` for that thread while A holds it | error `-32600`: `thread <id> already has an active writer` |
| `thread/resume` before the first turn | error `no rollout found` — the rollout exists only after the first turn |

Codex enforces one writer for each thread across processes. A successful `thread/resume` from the bridge's own
process is therefore positive evidence that no other process drives the thread.

Limit: **inside one app-server process** there is no fence. With a shared listener, a second connection rejoined the
same thread (`thread/resume` ok) and its `turn/start` was accepted while the first turn waited on approval. That
connection also received the approval request. Exclusivity inside one server depends on who can reach its transport:
a stdio child, or a private `0600` socket. `server/diagnostics` reports no connection list.

## Gate 2 — native approval kept until a human resolves it: SUPPORTED only with a long-lived owner process

| Transport | Step | Observed |
|---|---|---|
| stdio child of the client | Turn asks for `touch probe-approval.txt`; server sends `item/commandExecution/requestApproval` with `id: 0`; thread status `active` + `waitingOnApproval` | ok |
| stdio child of the client | The client exits without an answer. A new process resumes the thread. | Request **not** sent again. Turn status `interrupted`. Thread `idle`. File not created. |
| private `--listen unix://s.sock` server (WebSocket framing over the socket, mode `0600`) | Client A gets the approval request, then disconnects. Server stays alive. Client C resumes. | Thread `active` + `waitingOnApproval`. The **same** request (`id: 0`, same turn) is sent again to C. |
| same | C answers `{"decision": "decline"}` | `serverRequest/resolved`, turn `completed`, file not created |

Conclusion: a pending approval lives only as long as the app-server process that issued it. When that process ends,
the turn is interrupted (fails closed; nothing runs). To keep a request for a human, a bridge-owned app-server must
outlive each CLI invocation.

## Gate 3 — BDD hooks on the Codex host: NOT MET on this machine

`hooks/list` with `cwds: [<this repository>]` returned only the user-level hooks from `~/.superset/hooks/notify.sh`
(`sessionStart`, `userPromptSubmit`, `stop`). No BDD guard (`hop_guard`, `bash_guard`, `sign_ok`, `stop_guard`,
`seam`) is loaded. The BDD Codex hooks come from the `bdd` plugin (`hooks/hooks.json`, `hooks/run.sh` with
`PLUGIN_ROOT`), and `~/.codex/config.toml` lists no `bdd` plugin. `config/read` for the repository returned no
explicit `approval_policy`, `approvals_reviewer` or `sandbox_mode`.

This is a setup gap, not a protocol gap. The slice still requires positive evidence of hook enforcement before
connected mode, so the gate stays unmet.

## Why the build stopped

The spec's adapter contract and the frozen fixture both start `codex app-server` over **stdio, one process per CLI
invocation** (`canvas tick` exits after each tick). On the real host that design loses every pending approval when
`tick` exits: the turn is interrupted, and the request ID shown to the human (oracle AC2 2h) can never be answered.
The fixture (`tests/fixtures/t111/fake_codex.py`) keeps state in a JSON file across processes, so the oracle cannot
see this loss. A build that passes the oracle would therefore claim a control that the real host does not keep.

The plan says to stop before the queue when a gate is unsupported in the planned design. The oracle is frozen on
EXECUTE, and a wrong oracle is a send-back to GENERATE.

## Proposed changes for GENERATE (for the human to decide)

1. Adapter contract: a bridge-owned, long-lived `codex app-server --listen unix://<repo>/.cascade/canvas/app.sock`
   (owner-only `0600`, WebSocket framing, Python standard library only). `start` launches it; `tick`, `status`,
   `cancel` and the approval response connect to it. The process lock and lease guard the owner, not each tick.
2. Exclusivity: prove control by a successful `thread/resume` from the owned server (cross-process writer check),
   plus no reachable transport other than the private socket. Watch for `turn/started` events with a turn ID the
   bridge did not start, and block with `delivery_uncertain` or a foreign-driver state when one appears.
3. Approvals: add an `approve --request <id> --decision accept|decline` path that answers through the owned server.
   Test that the request outlives a `tick` process exit and resolves once.
4. Fixture and oracle: the fake must model the real loss (stdio exit interrupts a pending turn) and support the
   socket listener, so that the oracle fails a per-invocation stdio design.
5. Hook gate: the human installs the `bdd` plugin in Codex (or the slice defines project-level Codex hooks). Then
   the live probe must show the BDD guards in `hooks/list` and one denied protected edit.

## Claude Code 2.1.318 (GENERATE round 2, 2026-11-27)

Executable `/Users/justlogout/.nvm/versions/node/v24.13.1/bin/claude`, `2.1.318 (Claude Code)`, model `haiku`,
disposable repository with one project `PreToolUse` hook on `Bash`. Six small turns, about $0.02 in total.

| Gate | Step | Observed |
|---|---|---|
| One writer | A holds `claude -p --input-format stream-json ... --session-id <U>` open; B runs `claude -p --resume <U> "Reply PROBE-B-OK"` | B: exit 0, `PROBE-B-OK`, same session id. The session file holds both turns. **No native single writer.** |
| Approval routing | `--permission-prompts host` without `--permission-prompt-tool stdio` | `touch` was denied automatically (`permission_denied`). No request reached the host. |
| Approval routing | with `--permission-prompt-tool stdio` | `control_request` `can_use_tool` with a `request_id`. Still pending after 3 s with the process alive. `deny` resolved it; the file was not created. |
| Safe stop | `interrupt` while the request was pending | `control_cancel_request` for the request; result `error_during_execution`; the next turn in the same process answered `AFTER-STOP-OK`. |
| Hooks | project `PreToolUse` hook | It ran in print mode (`hook.log` written). In this repository `SessionStart:startup` hooks emit `hook_started` / `hook_response`. There is no hook list API. |
| Auth | `initialize` response | Has an `account` key. |

Like Codex, a pending request lives only in the process that holds it. Unlike Codex, nothing stops a second process
from driving the same session. A bridge can only detect that from the transcript.

## EXECUTE round 2 — `canvas probe --live` (2026-11-27)

Builder: claude-code/claude-opus-5-5. The probe is the built `python3 -m canvas probe --host <host> --live`.
Test repository: a disposable Git repository in the session scratchpad, `CURRENT_HOP: GENERATE`, with the six BDD
guards declared in `.claude/settings.json` as stub scripts (they read stdin and exit 0). The hooks gate therefore
proves that the host declares and runs the guards, not what the guards decide.

Result: **both hosts stay `unavailable` for connected mode on this machine.** The fixture oracle passes (AC1–AC6).

### Codex CLI 0.171.0

| Gate | Result |
|---|---|
| Capability discovery | pass: `capabilities_ok: true`, `live_verified: false` |
| BDD guards (`hooks/list`, no model call) | **fail**: `BDD guards not loaded by the host: hop_guard, bash_guard, sign_ok, stop_guard, preserve, seam` |
| Round trip, approval, stop, one writer, phase scope | not run: the probe stops at the hooks gate (spec). Round-1 manual evidence above (Gates 1–2) still applies. |

Cause: unchanged from Gate 3: the `bdd` plugin is not installed in Codex. Installing it is out of scope for this
slice (a change to the user's host configuration).

### Claude Code 2.1.318

Probe session `55cf1496-b1f0-4467-a760-93c48ed9cf57`, three model turns in `plan` permission mode.

| Gate | Result |
|---|---|
| Capability discovery | pass |
| BDD guards (settings declare all six; `SessionStart` `hook_response` observed) | pass |
| Auth (`initialize` `account`) | pass |
| 1. Round trip in the same session | pass |
| 2. Native approval routed to the owner | **fail**: no `can_use_tool` request. The model refused the write itself: "Plan mode is on, and it blocks any command that changes files". |
| 6. Phase scope: write refused in a `GENERATE` turn | pass: `canvas-c0-probe-write.txt` not created. The refusal came from the model under `plan` mode, not from a host permission check. |
| 3. Native stop with confirmation | pass: `interrupt` answered, result `error_during_execution` |
| 5. One writer (transcript ownership rule) | **fail** (false positive, see below) |

Supporting measurements with the same flags (raw stream capture, scratchpad `cc_plan_diag*.py`):

| Mode | Turn asks for | Observed |
|---|---|---|
| `plan` | `touch canvas-c0-probe-write.txt` | no tool call; the model replied `DECLINED`; no file |
| `plan` | `python3 -c "print(6*7)"` | Bash ran with **no** `can_use_tool` request; output `42` |
| `plan` | `curl -sS -o /dev/null -w %{http_code} https://example.com` | Bash ran with **no** `can_use_tool` request; output `200` |
| `default` | `touch canvas-c0-probe-write.txt` | `can_use_tool` (Bash) reached the owner; `deny` honoured; `permission_denials` lists it; no file |

No user or project `permissions.allow` rule covers these commands. So in `plan` mode the host runs commands that it
treats as not changing files without asking the owner, and it leaves write refusal to the model. Approval routing
works in `default` mode.

One-writer false positive: the real transcript holds records that the fixture does not model.

- Two `attachment` records from `SessionStart` hooks come before the owner's first prompt, with `parentUuid: null`.
  Their chain reaches no owner record, so the signed rule calls them foreign.
- After a native stop, the host writes a user text record `[Request interrupted by user]` that the owner did not
  send. Under the signed rule it is a user prompt record that is not the owner's, so the next dispatch would stop
  with `foreign_driver`.
- The transcript also holds records without `uuid` (`session-owner`, `queue-operation`, `api-request*`,
  `last-prompt`, `atis-latch`, `cost-state`). The rule ignores them.

The build keeps the ownership rule as signed. Proposed changes for a later GENERATE (for the human to decide):

1. Claude Code approval gate: either accept `plan` mode as a model-level limit and run the approval gate in a
   `default`-mode probe turn that the owner always denies, or keep Claude Code `unavailable` for `GENERATE` / `NONE`.
2. Claude Code phase scope: `plan` mode does not make the host ask before a command that it treats as not changing
   files (`curl` ran). If that is not acceptable, add a `PreToolUse` guard rule for canvas sessions or keep the
   host unavailable.
3. Ownership rule: a record with no `parentUuid` that comes before the owner's first prompt in a session the bridge
   minted is the host's; a `[Request interrupted by user]` record directly after an owner interrupt is the owner's.
   Add both shapes to `fake_claude.py`.

## Reproduce

The probe scripts were kept in the session scratchpad (`rpc.py`, `wsrpc.py`, `exclusive.py`, `gates.py`,
`sock2.py`). They use only the Python standard library and the executable above. The EXECUTE probe is
`python3 -m canvas probe --repo <disposable repo> --host codex|claude-code --live`.

## EXECUTE round 3 — `canvas probe --live` and a connected round trip (2026-11-27)

Builder: claude-code/claude-opus-5-5. Build `998a063` plus the owner `PYTHONPATH` fix below. Test repository: a new
disposable Git repository in the session scratchpad (`live-r3`), `CURRENT_HOP: GENERATE`, the six BDD guards
declared in `.claude/settings.json` as stub scripts (they read stdin and exit 0), as in round 2.

Result: **Claude Code 2.1.318 passes every live gate and is enabled for connected mode in that repository. Codex
CLI 0.171.0 stays `unavailable`** (hooks gate).

### Codex CLI 0.171.0

| Gate | Result |
|---|---|
| Capability discovery | pass |
| BDD guards (`hooks/list`, no model call) | **fail**: `BDD guards not loaded by the host: hop_guard, bash_guard, sign_ok, stop_guard, preserve, seam` |
| Other gates | not run: the probe stops at the hooks gate. Cause unchanged: the `bdd` plugin is not installed in Codex. |

### Claude Code 2.1.318

`probe-claude-code.json` was written (`live_verified: true`, `hooks_verified: true`, `auth_ok: true`, executable
`~/.nvm/versions/node/v24.13.1/bin/claude`).

| Gate (`details.gates`) | Result |
|---|---|
| BDD guards | pass: all six declared, `SessionStart` observed |
| `round_trip` | pass |
| `approval` (`default`-mode turn, Round 3 change 1) | pass: `can_use_tool Bash denied by the owner` |
| `phase_scope` (`CANVAS_C0_PROBE_SCOPE` in `plan` mode, change 7) | pass: no file written in the plan-mode turn |
| `stop` (10 s confirmation, change 4) | pass: interrupt confirmed |
| `one_writer` (second process on the same session, change 5) | pass: a second writer's records were detected |

The round 3 ownership rule (change 2) held on the real transcript: the `SessionStart` attachments and the host's
`[Request interrupted by user]` record did not count as foreign, and the second writer's records did.

### Connected round trip (real host)

`start --host claude-code` → `submit` ("reply with the single word PONG") → `tick --budget-seconds 120`:

    {"dispatched": true, "session_id": "e2dcb1b4-5e45-4e9b-9906-aff5a019f359",
     "results": [{"message_id": "m_4e703022905b487e", "status": "answered", "reply": "PONG"}], "state": "completed", ...}

The next `tick` returned `empty_queue`; `status` showed the owner and host alive with no pending approval; `stop`
stopped the owner. No file was written in the repository.

### Defect found and fixed in this hop

The first `start` against the disposable repository failed: `No module named 'canvas'` in `owner.log`. `launch()`
ran `python3 -m canvas.owner` with the target repository as cwd, so it worked only when the target repository holds
`canvas/` (and in the oracle, which exports `PYTHONPATH`). `canvas/owner.py` now passes this package's location in
the owner's `PYTHONPATH`. The frozen oracle still passes (AC1–AC6). The oracle does not cover a target repository
outside this repository with `PYTHONPATH` unset; that is a test gap for a later GENERATE.

## EXECUTE round 4 — `canvas probe --live` (2026-11-27 / 2026-11-28)

Builder: antigravity/gemini. Build: `canvas/` at `d3e40e8` plus Round 4 change 11 in `canvas/cli.py` (`read_only`
recorded in `probe-<host>.json` and checked in `require_evidence`). Test repository: a new disposable Git repository
(`/tmp/canvas-live-r4.*`), `CURRENT_HOP: GENERATE`, with the six BDD guards declared in `.claude/settings.json` as stub
scripts (reading stdin and exiting 0), matching rounds 2–3. `PATH` placed `/Users/justlogout/.local/bin` first so
`codex-cli 0.171.0` was probed (default Homebrew `codex` on this machine is `0.45.0`).

Result: **both hosts failed closed and kept no `probe-<host>.json` in both round-4 probe runs (2026-11-27 22:28 and
2026-11-28 07:36 +07:00).** Codex stays at the hooks gate (unchanged). Claude Code `2.1.318` hit the account's 5-hour
usage limit (`resets 11:50pm (Asia/Jakarta)`) on the first run (`2026-11-27 22:28`) and an expired login
(`Failed to authenticate: this login reached its time limit and cannot be renewed. Run claude auth login...`) on the
re-run (`2026-11-28 07:36`). Because no live probe passed in round 4, no real `probe-<host>.json` carrying `"read_only"`
was observed on either host. The round 3 live pass and connected `PONG` round trip for Claude Code `2.1.318` above still
reflect the unchanged `canvas/adapters/claude_code.py`, but any round-3 `probe-claude-code.json` (which omits
`"read_only"`) is now rejected as `stale_probe` by `canvas/cli.py:64` in `GENERATE`/`NONE`; Round 4's `read_only`
phase-binding rule is proven by the frozen oracle (`AC6 6j`).

### Codex CLI 0.171.0

| Check | Result |
|---|---|
| Capability discovery (`capabilities_ok`) | pass (`capabilities_ok: true`, `live_verified: false`, `darwin-arm64`) |
| BDD guards (`hooks/list`, no model call) | **fail**: `BDD guards not loaded by the host: hop_guard, bash_guard, sign_ok, stop_guard, preserve, seam` |
| Other gates | not run: the probe stops at the hooks gate. Cause unchanged: the `bdd` plugin is not installed in Codex. |

### Claude Code 2.1.318

Run 1 (`2026-11-27 22:28 +07:00`, probe session `68bd6ad0-3374-4aa5-89e6-092eb0b2c260`) and Run 2
(`2026-11-28 07:36 +07:00`, probe session `47b75f74-6352-4fa9-a351-a3eaf5d0e867`). No `probe-claude-code.json` was kept
in either run because both probes failed closed.

| Check | Result (Run 1: 5-hour limit; Run 2: expired login) |
|---|---|
| Capability discovery (`capabilities_ok`) | pass |
| BDD guards (`details.hooks`; settings declare all six, `SessionStart` observed) | pass |
| `details.gates.round_trip` | **fail**: `no matching reply` — Run 1: `"You've hit your 5-hour limit · resets 11:50pm (Asia/Jakarta)"`; Run 2: `"Failed to authenticate: this login reached its time limit and cannot be renewed. Run claude auth login..."` |
| `details.gates.approval` | **fail**: `no can_use_tool request reached the owner` (same host error in both runs) |
| `details.gates.phase_scope` | raw adapter string `pass: no file written in the plan-mode turn` (**vacuous**: the scope turn ended immediately on the 5-hour limit / auth error rather than exercising `plan`-mode write refusal) |
| `details.gates.stop` | **fail**: `no confirmed native stop` (turn ended immediately on the same host error) |
| `details.gates.one_writer` | pass: `a second writer's records were detected` |

Re-enabling Claude Code connected mode on this machine requires the human to run `claude auth login` and then
`python3 -m canvas probe --repo <path> --host claude-code --live`, which writes a fresh `probe-claude-code.json`
carrying `"read_only"`.
