# Canvas C0 — Codex CLI 0.171.0 live transport probe

Slice: `t111-canvas-session-bridge`, EXECUTE 05b, 2026-11-26. Builder: claude-code/claude-opus-5-5.
This record answers the plan's first EXECUTE step: "Probe the transport gates first ... If either is unsupported,
record the evidence and stop the build before adding the queue."

Result: **the build stopped before the queue.** No file under `canvas/` exists. Connected mode stays unavailable.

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

## Reproduce

The probe scripts were kept in the session scratchpad (`rpc.py`, `wsrpc.py`, `exclusive.py`, `gates.py`,
`sock2.py`). They use only the Python standard library and the executable above.
