# 05b — `t134-scope-drift-gate`: a signed scope gate refuses an accept edge with unlisted paths

Stage 05b, slice `t134-scope-drift-gate`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t134). Release 3.5.27.
Source: an external review of the pack (2026-12-19), claim 1 ("creative compliance"), part 1.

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
| Signed settings are read inside `<EDIT>`; on-wins for a gate that only tightens | `tests/lib/mutants.py:53-70`; `tests/lib/critique.py` `cross_model_on` (t133) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice changes the Stop hook, not the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The gate is on when `- DRIFT_GATE: on` is the last such line inside an `<EDIT>` block in `docs/cascade/envelope.md` at HEAD **or** in the working tree (not a line with `{{`, never from the environment). | The t133 rule: an unsigned edit can make the gate stricter, never turn a committed `on` off. No line: no new refusal (I18). |
| 2 | `- DRIFT_ALLOW: <glob> <glob> …` (space-separated) inside `<EDIT>` counts only when HEAD and the working tree give the same text (the `MUTANTS_MAX` rule). Otherwise the allow list is empty. A glob matches as the plan's entries do (`watchdog.covered`): `x/` is a prefix, `*` is `fnmatch`, else an exact path. | An allow list loosens the gate, so only a committed, signed one counts. An unsigned edit to it makes the gate stricter. |
| 3 | The built-in exemptions add `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md` and `docs/cascade/05b-briefs-archive.md`, for the notice and the gate. | The edge machinery writes them, never the slice: the autopilot edge changes `hop-state.md` before its gate runs, and `goal.sh reset` moves briefs (t102). They are noise in every notice today. |
| 4 | When the gate is on, the blocking paths are the drift list (Decision 3) minus the paths `DRIFT_ALLOW` matches. `tests/lib/watchdog.py <root> --drift-block <spec>` prints them, one per line, and prints nothing when the gate is off. | One function for both callers, so the Stop hook and autopilot cannot disagree. |
| 5 | Stop hook: on `STITCH NEEDED: accept execute` on EXECUTE (not stage 10), when not `stop_hook_active`, with blocking paths: log `DRIFTBLOCK` and nudge, before the autopilot branch, with `DRIFT REFUSED: <n> changed path(s) the plan does not list: <paths>` and the two fixes. The notice (t84) is unchanged and still logged. | The same place and shape as the spec-gate refusal (`stop_guard.py:580-587`). Before the autopilot branch, so a signed run does not continue past it. |
| 6 | Autopilot: in `decide`, on the EXECUTE → next edge, after the loop and the switch review pass, run `--drift-block` on the current slice's spec with the pre-edge hop state (`gate_env`). Blocking paths refuse the edge: `scope gate: changed path(s) the plan does not list: <paths>`. | The hop-guard and pre-commit run `decide` on every autopilot edge; a refusal there is an `AUTOPILOT HALT` for the agent (barbar.md step 2). |
| 7 | The fixes are: revert the path, or list it in the plan's `## In scope this execute` (a GENERATE change: a send-back), or the human adds it to `DRIFT_ALLOW`. The gate never edits a file. | The plan is the scope the human signed. |
| 8 | A spec with no `## In scope this execute` section gives no drift list (as today) and no block. | t84 AC8d. An old slice has no list to compare with. |

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE accept edge] --> N[drift notice: VERSION, briefs, lib/b.txt]
  N --> A[edge passes; autopilot advances]
```

```mermaid
flowchart LR
  E[EXECUTE accept edge] --> X[drift list minus hop-state, briefs, goal, regress]
  X --> G{DRIFT_GATE: on at HEAD or working tree?}
  G -->|no| N[notice only, as before]
  G -->|yes| F[minus signed DRIFT_ALLOW globs]
  F -->|empty| P[edge passes]
  F -->|lib/b.txt| R[Stop hook: DRIFT REFUSED / autopilot decide: scope gate refuses]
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

R1 to R5. EXECUTE changes only these files: `tests/lib/watchdog.py`, `.claude/hooks/stop_guard.py`,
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
`tests/lib` and the real hooks, a plan whose `## In scope this execute` lists `lib/a.txt`, and a committed envelope.
The slice changes `lib/a.txt` (in scope) and `lib/b.txt` (not in scope). "On" means `- DRIFT_GATE: on` in an EDIT
block of the committed envelope. The Stop hook gets `STITCH NEEDED: accept execute for stage 05b, or send back.`

- **AC1** on, no list: the Stop hook output has `DRIFT REFUSED` and `lib/b.txt`; `decisions.log` has `DRIFTBLOCK`.
- **AC2** on, a signed (committed) `- DRIFT_ALLOW: lib/b.txt`: no `DRIFT REFUSED`. **AC2b** `- DRIFT_ALLOW: lib/`:
  the same.
- **AC3** no setting: no `DRIFT REFUSED`; the notice still names `lib/b.txt` (t84 unchanged).
- **AC4** `on` only in the working tree: `DRIFT REFUSED`. **AC4b** `on` at HEAD, removed in the working tree:
  `DRIFT REFUSED`.
- **AC5** on, `DRIFT_ALLOW: lib/b.txt` only in the working tree: `DRIFT REFUSED`.
- **AC6** on, a signed list `05b a, 05b b`: the Stop hook has `DRIFT REFUSED` and not `signed edges remain`.
- **AC7** on, a signed list: `tests/lib/autopilot.py <before> <after> <root>` for EXECUTE `a` → GENERATE `b` exits 1
  and its message has `scope gate` and `lib/b.txt`; with `lib/b.txt` reverted (and the loop run again) it exits 0.
- **AC8** a change to `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md` and
  `docs/cascade/05b-briefs-archive.md` only (gate on): no `DRIFT REFUSED`, and the notice names none of them.
- **AC9** on, a plan with no `## In scope this execute`: no `DRIFT REFUSED`.
- **AC10** release 3.5.27 or later in `VERSION`, the three manifests and README; USAGE.md has `DRIFT_GATE`,
  `DRIFT_ALLOW` and `DRIFT REFUSED`; CHANGELOG.md names t134.

AC2, AC2b, AC3 and AC9 pass before the slice (guards: nothing refuses today). AC1, AC4, AC4b, AC5, AC6, the
refusal of AC7, AC8 and AC10 fail before the slice.

## Out of Scope

- Line-level or AST checks (magic constants, new branches): claim 1's second half is t135 (law twins), not a diff
  parser.
- Stage 10, the switch review, the send-back trigger (t130).
- Prompt-hook changes (D1).
- Signing the settings in this repo's envelope (the human's, after the accept).

## Evidence limits

- The plan's list is path-level: a slice can still put out-of-scope behaviour inside a listed file.
- `.cascade/` is local; `DRIFTBLOCK` in `decisions.log` is a record, not a gate.
- The noise estimate is from this repo's own 31 DRIFT lines; a product repo may have other always-changed files.
