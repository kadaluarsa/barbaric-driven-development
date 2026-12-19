# 05b — `t134-scope-drift-gate`: a signed scope gate refuses an accept edge with unlisted paths

Stage 05b, slice `t134-scope-drift-gate`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t134). Release 3.5.27.
Source: an external review of the pack (2026-12-19), claim 1 ("creative compliance"), part 1.
v2 answers the spec critic (C1–C10, `codex/gpt-6.3-astra`) in `docs/cascade/05b-t134-scope-drift-gate-critique.md`.

## Summary

On an EXECUTE accept edge, the Stop hook names the changed paths that the plan does not list (t84). It is a notice:
the edge passes, and an autopilot edge passes too. Most notices name files that every slice changes (the release
files, the briefs that `goal.sh reset` moves), so the notice is noise, and a real out-of-scope edit looks the same as a
version bump. This slice lets the human turn the notice into a refusal. A signed `- DRIFT_GATE: on` makes an
unlisted path refuse the accept edge, in the Stop hook and in the autopilot edge gate. A signed `- DRIFT_ALLOW: <glob>
…` names the paths every slice may change. Without `DRIFT_GATE` nothing changes except that the notice stops naming
the files the edge machinery itself writes.

| Fact | Evidence |
|---|---|
| The notice is computed on the accept edge and only logged | `.claude/hooks/stop_guard.py:166-179` (`drift_note`), `:589-591` |
| The drift list: changed paths since the hop-open commit, not covered by `## In scope this execute` | `tests/lib/watchdog.py:117-160` (`in_scope`, `covered`, `drift`) |
| Built-in exemptions: `goal.md`, `regress.md`, `.cascade/` | `tests/lib/watchdog.py:30-31` |
| The autopilot EXECUTE edge checks the loop and the switch review, not drift | `tests/lib/autopilot.py:310-340` (`decide`) |
| The autopilot gate hands the pre-edge hop state to its checks | `tests/lib/autopilot.py:38-51` (`gate_env`), `tests/lib/affected.py:62-69` (`hop_now_path`) |
| The noise | `.cascade/decisions.log`: 31 DRIFT lines; most name `VERSION`, `CHANGELOG.md`, `.claude-plugin/*.json`, `.codex-plugin/plugin.json`; t133's notice named `VERSION`, `05b-briefs.md`, `05b-briefs-archive.md` (`tests/scorecard.sh`, 2026-12-19) |
| `goal.sh reset` moves closed briefs on every EXECUTE | `tests/briefs.sh:2-4` (t102), `docs/cascade/goal.md` header |
| The plan parser drops a backticked name with no `/` and no extension, so `VERSION` is never in scope (C1) | `tests/lib/watchdog.py:34`, `:129`; t132 and t133 list `VERSION` (`05b-t132-regress-dup-mutants.md:108`, `05b-t133-cross-model-critic.md:118`) and their notices still named it |
| `hop_base` is the newest hop-state commit; `slice_base` is the oldest of this hop (t130), so a signed hop-state edit inside the hop does not move it (C5) | `tests/lib/affected.py:72-121` |
| The drift helpers turn every error into an empty list (C4) | `tests/lib/watchdog.py:42-49`, `:119-122`, `:145-158`; `.claude/hooks/stop_guard.py:154-163` |
| Signed settings are read inside `<EDIT>`; on-wins for a gate that only tightens | `tests/lib/mutants.py:53-70`; `tests/lib/critique.py` `cross_model_on` (t133) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice changes the Stop hook, not the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The gate is on when `- DRIFT_GATE: on` is the last such line inside an EDIT block in `docs/cascade/envelope.md` at HEAD **or** in the working tree (not a line with `{{`, never from the environment). | The t133 rule: an unsigned edit can make the gate stricter, never turn a committed `on` off. No line: no new refusal (I18). C2: the brief made a `DRIFT_ALLOW` line the switch; then an unsigned removal of the allow line would turn the gate off. A separate on-wins switch keeps loosening and tightening apart. |
| 2 | `- DRIFT_ALLOW: <glob> <glob> …` (space-separated) inside an EDIT block counts only when HEAD and the working tree give the same text (the `MUTANTS_MAX` rule). Otherwise the allow list is empty. A glob matches as the plan's entries do (`watchdog.covered`): `x/` is a prefix, `*` is `fnmatch`, else an exact path. | An allow list loosens the gate, so only a committed, signed one counts. |
| 3 | The plan parser also takes a backticked token with no `/` and no extension when it names a file or directory that exists at the root (for example `VERSION`). This changes the notice too. | C1: `VERSION` is in every release slice's list, and the parser drops it today; that is most of the "noise" the brief names. |
| 4 | The built-in exemptions add `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md` and `docs/cascade/05b-briefs-archive.md`, for the notice and the gate. | The edge machinery writes them, never the slice: the autopilot edge changes `hop-state.md` before its gate runs, and `goal.sh reset` moves briefs (t102). |
| 5 | For the gate (not the notice) the plan is the spec's `## In scope this execute` as committed at the commit that opened this EXECUTE state (`affected.hop_open`: the oldest commit of the newest run of the current hop state), never the working tree. The diff base is `affected.slice_base` (t130). | C3: an edit to the spec during EXECUTE cannot widen or remove the scope. C5: a signed hop-state edit inside the hop does not hide earlier commits. After an autopilot send-back, the plan is the one that opened the new EXECUTE (it may list more), and the base is the first build of the chain. |
| 6 | When the gate is on, `tests/lib/watchdog.py <root> --drift-block <spec>` prints the blocking paths (the drift list minus `DRIFT_ALLOW` matches), one per line, exit 0. It exits 2 with `error: <why>` on stderr when it cannot judge: no hop base, the spec is not in the open commit, or the changed-paths query fails. A spec in the open commit with no `## In scope this execute` gives no paths, exit 0. Gate off: no output, exit 0. | C4: a check that cannot run must not read as clean. An old spec with no list (t84 AC8d) is a known answer, not an error. |
| 7 | Stop hook, on `STITCH NEEDED: accept execute` on EXECUTE (not stage 10): `drift_note` runs first, as today (the notice and its DRIFT log stay, C10). Then, before the autopilot branch, `--drift-block`: blocking paths or an error log `DRIFTBLOCK` and refuse. Not `stop_hook_active`: a nudge to the agent with `DRIFT REFUSED: <n> changed path(s) the plan does not list: <paths>` (or `DRIFT REFUSED: the scope gate could not run: <why>`) and the fixes. `stop_hook_active`: no nudge, the same text to the human, and the autopilot branch does not continue. | The spec-gate refusal's place and shape (`stop_guard.py:580-587`). C6: a repeated stop cannot slip into the autopilot continuation. |
| 8 | Autopilot: in `decide`, EXECUTE → next, after the loop and the switch review pass, for a stage other than 10, run `--drift-block` on the current slice's spec with the pre-edge hop state (`gate_env`). Blocking paths refuse: `scope gate: changed path(s) the plan does not list: <paths>`. A non-zero exit refuses with its error. | The hop-guard and pre-commit run `decide` on every autopilot edge; a refusal there is an `AUTOPILOT HALT` (barbar.md step 2). |
| 9 | A human's own signed hop-state edge is not gated by `decide` (`.githooks/pre-commit:229-233`). The gate stops the agent and autopilot; the human can still accept. | C6: the human owns the edge (I15). The refusal tells the agent not to ask for it. |
| 10 | The fixes: revert the path; or send the slice back to GENERATE to list it; or the human adds it to `DRIFT_ALLOW`. The gate never edits a file. | The plan is the scope the human signed. |

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE accept edge] --> N[drift notice from the working-tree plan: VERSION, briefs, lib/b.txt]
  N --> A[edge passes; autopilot advances]
```

```mermaid
flowchart LR
  E[EXECUTE accept edge] --> N[drift notice as before, without hop-state, briefs, and with VERSION read as a path]
  N --> G{DRIFT_GATE: on at HEAD or working tree?}
  G -->|no| P0[edge passes, as before]
  G -->|yes| B[plan at the EXECUTE open commit, diff since slice_base, minus signed DRIFT_ALLOW]
  B -->|empty| P[edge passes]
  B -->|lib/b.txt, or the check cannot run| R[Stop hook: DRIFT REFUSED, no autopilot continue / autopilot decide: scope gate refuses]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| a signed `DRIFT_GATE` that refuses unlisted paths | an out-of-scope edit stops the edge, also under autopilot | a slice that must touch an unplanned file needs a send-back or a signed allow entry |
| a signed `DRIFT_ALLOW` | release files do not block every slice | one more signed line to keep |
| hop-state and briefs exempt | the notice stops naming files the edge machinery writes | none known: no slice owns those files |
| path-level only | simple and exact | a magic constant inside a listed file is not caught (Out of Scope) |

## Requirements

### R1. `tests/lib/affected.py`

- Add `hop_open(root) -> tuple[str | None, str]`: the oldest commit of the newest run of the current hop state on
  the first-parent history of the hop-state file, from `hop_base` (the `runs[0][1]` of `slice_base`). Refactor
  `slice_base` to share the walk; its result does not change (t130 stays green).

### R2. `tests/lib/watchdog.py`

- Add the three paths of Decision 4 to `EXEMPT`.
- In `in_scope`, also keep a `PATHLIKE` token with no `/` and no extension when `os.path.exists(<root>/<token>)`
  (Decision 3). `in_scope` gets the root (a new keyword argument; existing callers pass it).
- Add `drift_gate(root) -> tuple[bool, list[str]]` (Decisions 1, 2) and `drift_block(root, spec)` (Decisions 5, 6):
  the plan from `git show <hop_open>:<spec>`, the changed paths since `slice_base`, the exemptions, the allow list.
  It raises a `ValueError(<why>)` for the error cases of Decision 6.
- The CLI form `watchdog.py <root> --drift-block <spec>` (Decision 6). Update the module docstring.

### R3. `.claude/hooks/stop_guard.py`

- Add `drift_block_check(root, said) -> tuple[list[str], str]` (paths, error) with the conditions of `drift_note`; it
  runs the CLI with `subprocess.run` (not the `watchdog` helper, which hides the exit code) and returns the error on
  a non-zero exit or an exception.
- In `main`, after `drift_note` and before the autopilot branch, Decision 7.

### R4. `tests/lib/autopilot.py`

- Decision 8, in the `rc == 0` branch of the EXECUTE → next edge, after the switch review, before `return None`.

### R5. Docs (`USAGE.md`)

- A new section `### B34. The scope gate (t134)`: `DRIFT_GATE`, `DRIFT_ALLOW`, the plan and base rules, the
  exemptions, the `VERSION` parser fix, the refusal texts (`DRIFT REFUSED`, `scope gate`), the error refusal, the
  fixes, and that a human's own edge is not gated.
- Change the troubleshooting row `scope: … / DRIFT log entry` to say it refuses when `DRIFT_GATE` is signed, and add
  a row for `DRIFT REFUSED`.
- Do not write the literal EDIT tag in USAGE.md or CHANGELOG.md prose: the pre-commit hook pairs tags in every `*.md`
  (t71). Write "an EDIT block".

### R6. Release 3.5.27

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.27**" and `t134 in 3.5.27` in the release list), `CHANGELOG.md` (a 3.5.27
  entry that names t134).

## In scope this execute` | `tests/lib/watchdog.py:117-160` (`in_scope`, `covered`, `drift`) |
| Built-in exemptions: `goal.md`, `regress.md`, `.cascade/` | `tests/lib/watchdog.py:30-31` |
| The autopilot EXECUTE edge checks the loop and the switch review, not drift | `tests/lib/autopilot.py:310-340` (`decide`) |
| The autopilot gate hands the pre-edge hop state to its checks | `tests/lib/autopilot.py:38-51` (`gate_env`), `tests/lib/affected.py:62-69` (`hop_now_path`) |
| The noise | `.cascade/decisions.log`: 31 DRIFT lines; most name `VERSION`, `CHANGELOG.md`, `.claude-plugin/*.json`, `.codex-plugin/plugin.json`; t133's notice named `VERSION`, `05b-briefs.md`, `05b-briefs-archive.md` (`tests/scorecard.sh`, 2026-12-19) |
| `goal.sh reset` moves closed briefs on every EXECUTE | `tests/briefs.sh:2-4` (t102), `docs/cascade/goal.md` header |
| The plan parser drops a backticked name with no `/` and no extension, so `VERSION` is never in scope (C1) | `tests/lib/watchdog.py:34`, `:129`; t132 and t133 list `VERSION` (`05b-t132-regress-dup-mutants.md:108`, `05b-t133-cross-model-critic.md:118`) and their notices still named it |
| `hop_base` is the newest hop-state commit; `slice_base` is the oldest of this hop (t130), so a signed hop-state edit inside the hop does not move it (C5) | `tests/lib/affected.py:72-121` |
| The drift helpers turn every error into an empty list (C4) | `tests/lib/watchdog.py:42-49`, `:119-122`, `:145-158`; `.claude/hooks/stop_guard.py:154-163` |
| Signed settings are read inside `<EDIT>`; on-wins for a gate that only tightens | `tests/lib/mutants.py:53-70`; `tests/lib/critique.py` `cross_model_on` (t133) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice changes the Stop hook, not the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The gate is on when `- DRIFT_GATE: on` is the last such line inside an EDIT block in `docs/cascade/envelope.md` at HEAD **or** in the working tree (not a line with `{{`, never from the environment). | The t133 rule: an unsigned edit can make the gate stricter, never turn a committed `on` off. No line: no new refusal (I18). C2: the brief made a `DRIFT_ALLOW` line the switch; then an unsigned removal of the allow line would turn the gate off. A separate on-wins switch keeps loosening and tightening apart. |
| 2 | `- DRIFT_ALLOW: <glob> <glob> …` (space-separated) inside an EDIT block counts only when HEAD and the working tree give the same text (the `MUTANTS_MAX` rule). Otherwise the allow list is empty. A glob matches as the plan's entries do (`watchdog.covered`): `x/` is a prefix, `*` is `fnmatch`, else an exact path. | An allow list loosens the gate, so only a committed, signed one counts. |
| 3 | The plan parser also takes a backticked token with no `/` and no extension when it names a file or directory that exists at the root (for example `VERSION`). This changes the notice too. | C1: `VERSION` is in every release slice's list, and the parser drops it today; that is most of the "noise" the brief names. |
| 4 | The built-in exemptions add `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md` and `docs/cascade/05b-briefs-archive.md`, for the notice and the gate. | The edge machinery writes them, never the slice: the autopilot edge changes `hop-state.md` before its gate runs, and `goal.sh reset` moves briefs (t102). |
| 5 | For the gate (not the notice) the plan is the spec's `## In scope this execute` as committed at the commit that opened this EXECUTE state (`affected.hop_open`: the oldest commit of the newest run of the current hop state), never the working tree. The diff base is `affected.slice_base` (t130). | C3: an edit to the spec during EXECUTE cannot widen or remove the scope. C5: a signed hop-state edit inside the hop does not hide earlier commits. After an autopilot send-back, the plan is the one that opened the new EXECUTE (it may list more), and the base is the first build of the chain. |
| 6 | When the gate is on, `tests/lib/watchdog.py <root> --drift-block <spec>` prints the blocking paths (the drift list minus `DRIFT_ALLOW` matches), one per line, exit 0. It exits 2 with `error: <why>` on stderr when it cannot judge: no hop base, the spec is not in the open commit, or the changed-paths query fails. A spec in the open commit with no `## In scope this execute` gives no paths, exit 0. Gate off: no output, exit 0. | C4: a check that cannot run must not read as clean. An old spec with no list (t84 AC8d) is a known answer, not an error. |
| 7 | Stop hook, on `STITCH NEEDED: accept execute` on EXECUTE (not stage 10): `drift_note` runs first, as today (the notice and its DRIFT log stay, C10). Then, before the autopilot branch, `--drift-block`: blocking paths or an error log `DRIFTBLOCK` and refuse. Not `stop_hook_active`: a nudge to the agent with `DRIFT REFUSED: <n> changed path(s) the plan does not list: <paths>` (or `DRIFT REFUSED: the scope gate could not run: <why>`) and the fixes. `stop_hook_active`: no nudge, the same text to the human, and the autopilot branch does not continue. | The spec-gate refusal's place and shape (`stop_guard.py:580-587`). C6: a repeated stop cannot slip into the autopilot continuation. |
| 8 | Autopilot: in `decide`, EXECUTE → next, after the loop and the switch review pass, for a stage other than 10, run `--drift-block` on the current slice's spec with the pre-edge hop state (`gate_env`). Blocking paths refuse: `scope gate: changed path(s) the plan does not list: <paths>`. A non-zero exit refuses with its error. | The hop-guard and pre-commit run `decide` on every autopilot edge; a refusal there is an `AUTOPILOT HALT` (barbar.md step 2). |
| 9 | A human's own signed hop-state edge is not gated by `decide` (`.githooks/pre-commit:229-233`). The gate stops the agent and autopilot; the human can still accept. | C6: the human owns the edge (I15). The refusal tells the agent not to ask for it. |
| 10 | The fixes: revert the path; or send the slice back to GENERATE to list it; or the human adds it to `DRIFT_ALLOW`. The gate never edits a file. | The plan is the scope the human signed. |

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE accept edge] --> N[drift notice from the working-tree plan: VERSION, briefs, lib/b.txt]
  N --> A[edge passes; autopilot advances]
```

```mermaid
flowchart LR
  E[EXECUTE accept edge] --> N[drift notice as before, without hop-state, briefs, and with VERSION read as a path]
  N --> G{DRIFT_GATE: on at HEAD or working tree?}
  G -->|no| P0[edge passes, as before]
  G -->|yes| B[plan at the EXECUTE open commit, diff since slice_base, minus signed DRIFT_ALLOW]
  B -->|empty| P[edge passes]
  B -->|lib/b.txt, or the check cannot run| R[Stop hook: DRIFT REFUSED, no autopilot continue / autopilot decide: scope gate refuses]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| a signed `DRIFT_GATE` that refuses unlisted paths | an out-of-scope edit stops the edge, also under autopilot | a slice that must touch an unplanned file needs a send-back or a signed allow entry |
| a signed `DRIFT_ALLOW` | release files do not block every slice | one more signed line to keep |
| hop-state and briefs exempt | the notice stops naming files the edge machinery writes | none known: no slice owns those files |
| path-level only | simple and exact | a magic constant inside a listed file is not caught (Out of Scope) |

## Requirements

### R1. `tests/lib/watchdog.py`

- Add `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md`, `docs/cascade/05b-briefs-archive.md` to `EXEMPT`.
- Add `drift_gate(root) -> tuple[bool, list[str]]`: Decision 1 and Decision 2. Read `docs/cascade/envelope.md` from the
  working tree and from `git show HEAD:docs/cascade/envelope.md`.
- Add `drift_block(root, spec) -> list[str]`: `[]` when the gate is off; else `drift(root, spec)` without the paths
  that `covered(path, allow)` matches.
- Add the CLI form `watchdog.py <root> --drift-block <spec>`: print `drift_block`, one path per line; exit 0.
  Update the module docstring's usage.

### R2. `.claude/hooks/stop_guard.py`

- Add `drift_block_paths(root, said)`: the same conditions as `drift_note` (accept edge, EXECUTE, not stage 10, a
  slice), then `watchdog(root, "--drift-block", spec)`.
- In `main`, right after the spec-gate block and before `drift_note`, when not `stop_hook_active` and the list is not
  empty: `log(root0, ACTOR, "DRIFTBLOCK", <note>)` and `return nudge(root0, …)` with the text of Decision 5 and the
  fixes of Decision 7.

### R3. `tests/lib/autopilot.py`

- In `decide`, EXECUTE → next, after the switch-review check passes (`rc == 0` branch, before `return None`), for a
  stage other than 10: run `python3 -B tests/lib/watchdog.py <root> --drift-block docs/cascade/<stage>-<slug>.md`
  with `clean_env(gate_env(root, before_path))`; a non-empty output refuses with the text of Decision 6; an error
  running it refuses with the error (never passes on an error).

### R4. Docs (`USAGE.md`)

- A new section `### B34. The scope gate (t134)`: `DRIFT_GATE`, `DRIFT_ALLOW`, the exemptions, the refusal texts,
  the fixes, and a suggested allow line for this pack (`VERSION CHANGELOG.md README.md USAGE.md .claude-plugin/
  .codex-plugin/`).
- Change the troubleshooting row `scope: … / DRIFT log entry` (`USAGE.md`, near line 189) to say it refuses when
  `DRIFT_GATE` is signed, and add a row for `DRIFT REFUSED`.
- Do not write the literal EDIT tag in USAGE.md or CHANGELOG.md prose: the pre-commit hook pairs tags in every `*.md`
  (t71). Write "an EDIT block".

### R5. Release 3.5.27

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.27**" and `t134 in 3.5.27` in the release list), `CHANGELOG.md` (a 3.5.27
  entry that names t134).

## In scope this execute

R1 to R6. EXECUTE changes only these files: `tests/lib/affected.py`, `tests/lib/watchdog.py`, `.claude/hooks/stop_guard.py`,
`tests/lib/autopilot.py`, `USAGE.md`, `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `README.md`, `CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`
(`tests/goal.sh reset`). The plugin runs these hooks from the repo (`hooks/run.sh`); no copy ships. GENERATE wrote this
spec, its critique, the oracle manifest and `tests/ac/t134_scope_drift_gate.sh`. The envelope is not changed: the
human signs `DRIFT_GATE` and `DRIFT_ALLOW` after the accept, if they want them.

## Definition of done

- `bash tests/ac/t134_scope_drift_gate.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t84_progress_watchdog.sh`, `bash tests/ac/t81_autopilot_edge_envelope.sh` and
  `bash tests/ac/t130_autopilot_sendback.sh` pass unchanged.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Sign `- DRIFT_GATE: on` and `- DRIFT_ALLOW: …` and have every accept edge, manual or autopilot, refuse a changed
  file that the plan does not list.
- Read a drift notice that no longer names hop-state and the briefs files.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t134_scope_drift_gate.sh`)

Each fixture is a scratch repo (the t84 fixture shape) at EXECUTE 05b `a`, with the real `tests/loop.sh`,
`tests/lib` and the real hooks, a plan whose `## In scope this execute` lists `lib/a.txt` and `VERSION`, and a
committed envelope. The slice changes `lib/a.txt` and `VERSION` (in scope) and `lib/b.txt` (not in scope); the loop
must pass in every fixture. "On" means `- DRIFT_GATE: on` in an EDIT block of the committed envelope. The Stop hook
gets `STITCH NEEDED: accept execute for stage 05b, or send back.` "Refused" means the text the agent reads (the
`additionalContext` of the hook's JSON) has `DRIFT REFUSED`; "passes" means no output field has `DRIFT REFUSED`.

- **AC1** on: refused, naming `lib/b.txt` and not `lib/a.txt` or `VERSION`; `decisions.log` has `DRIFTBLOCK` and
  `DRIFT`.
- **AC2** on + signed `DRIFT_ALLOW: lib/b.txt`: passes. **AC2b** `lib/`: passes. **AC2c** `lib/*.txt`: passes.
  **AC2d** `lib/*.md`: refused, naming `lib/b.txt`. **AC2e** `lib/b.txt` with `lib/c.txt` also changed: refused,
  naming `lib/c.txt` and not `lib/b.txt`.
- **AC3** no setting: passes; the human's notice names `lib/b.txt`.
- **AC4** `on` only in the working tree: refused. **AC4b** `on` at HEAD, removed in the working tree: refused.
- **AC5** on + `DRIFT_ALLOW: lib/b.txt` only in the working tree: refused, naming `lib/b.txt`.
- **AC6** on + a signed list: refused, no `signed edges remain`. **AC6b** the same with `stop_hook_active`: no
  `signed edges remain`, and the human's text has `DRIFT REFUSED`.
- **AC7** on + a signed list: `tests/lib/autopilot.py <before> <after> <root>` for EXECUTE `a` → GENERATE `b` exits 1
  with `scope gate` and `lib/b.txt`. **AC7b** `lib/b.txt` reverted: exits 0. **AC7c** a signed
  `DRIFT_ALLOW: lib/b.txt`: exits 0.
- **AC8** only `docs/cascade/hop-state.md` and the two briefs files changed (gate on): passes, and no output names
  them.
- **AC9** on, a plan committed with no `## In scope this execute`: passes. **AC9b** the section removed in the
  working tree only: refused. **AC9c** the section removed in a commit inside the hop: refused.
- **AC11** no setting: the notice does not name `VERSION` (listed in the plan) (C1).
- **AC12** on: `lib/b.txt` committed, then a signed hop-state commit that keeps the hop: refused, naming `lib/b.txt`
  (C5).
- **AC13** on, the spec is not in the commit that opened the hop: refused, with `could not run`.
- **AC10** release 3.5.27 or later in `VERSION`, the three manifests and README; USAGE.md has `DRIFT_GATE`,
  `DRIFT_ALLOW` and `DRIFT REFUSED`; CHANGELOG.md names t134.

AC2, AC2b, AC2c, AC3, AC7b, AC7c and AC9 pass before the slice (guards: nothing refuses today). Every other AC fails
before the slice. A scratch prototype of R1 to R4 (not committed) passed every AC except AC10.

## Out of Scope

- Line-level or AST checks (magic constants, new branches): claim 1's second half is t135 (law twins), not a diff
  parser.
- Stage 10, the switch review, the send-back trigger (t130).
- Prompt-hook changes (D1).
- Signing the settings in this repo's envelope (the human's, after the accept).

## Evidence limits

- The plan's list is path-level: a slice can still put out-of-scope behaviour inside a listed file.
- `.cascade/` is local; `DRIFTBLOCK` in `decisions.log` is a record, not a gate.
- A human's own signed edge is not gated (Decision 9).
- The noise estimate is from this repo's own 31 DRIFT lines; a product repo may have other always-changed files.
