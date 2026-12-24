# 05b — `t136-strict-paths`: a signed list of paths that a human must review

Stage 05b, slice `t136-strict-paths`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t136). Release 3.5.29.
Source: an external review of the pack (2026-12-19), claim 2.
Spec v2: answers the critique C1–C8 (`docs/cascade/05b-t136-strict-paths-critique.md`). Spec v3: send-back 1 (`## Send-back 1`).

## Summary

The human signs an AUTOPILOT list per slice. The agent then takes the accept edge of each listed slice with no human
on it. Nothing looks at what the slice changed: a listed slice can change a git hook, a law shard or a CI workflow,
and the run advances. This slice adds a human-signed `- STRICT_PATHS: <glob> …` line. When the diff of an EXECUTE
hop touches a path on that line, autopilot does not take the accept edge. The edge gate refuses with
`strict path <path> — a human takes this edge`, and the Stop hook tells the human
`AUTOPILOT HALT: strict path <path> — a human takes this edge`. A script computes the paths from the diff; the agent
does not choose them. A manual hop does not change. The slice only adds a human edge; it removes none (I18).

| Fact | Evidence |
|---|---|
| The autopilot edge gate decides every agent edit of the hop state; its EXECUTE accept branch runs the loop, the switch review and the t134 scope gate | `tests/lib/autopilot.py` `decide` (the `hop == "EXECUTE"` branch, after `rc == 0`) |
| The Stop hook continues a signed run on an accept edge, after the t134 scope gate | `.claude/hooks/stop_guard.py` (`drift_block_check`, then `autopilot_status`, `continue_autopilot`) |
| The diff of the slice is computed from the commit that opened its EXECUTE chain, working tree and untracked files included | `tests/lib/affected.py` `slice_base`, `changed` |
| A signed setting is read from the EDIT blocks of the envelope, at HEAD and in the working tree; t134 globs: `x/` a prefix, `*` a glob, else an exact path | `tests/lib/watchdog.py` `_drift_settings`, `drift_gate`, `covered` |
| The edge machinery writes hop-state, goal, regress and the briefs on every hop | `tests/lib/watchdog.py` `EXEMPT` |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The line is `- STRICT_PATHS: <glob> <glob> …` inside an EDIT block of `docs/cascade/envelope.md`. Many lines add up. A line with `{{` is a template and does not count. | The same form as t134's `DRIFT_GATE` and `DRIFT_ALLOW`. |
| 2 | The globs of HEAD and of the working tree count together. | A strict path only adds a human edge. An unsigned edit can make the gate stricter; it can never remove a signed path. |
| 3 | Globs use t134's `covered`: an entry that ends in `/` is a prefix, an entry with `*` is an `fnmatch` glob (`*` crosses `/`, so `.githooks/**` matches every file under `.githooks/`), else an exact path. | One glob rule in the pack. |
| 4 | The paths are the union, since `affected.slice_base`, of: the working-tree diff, the index diff (`--cached`) and the untracked files. Each is read with `-z` and `--no-renames` (a rename counts at both paths; a name is never quoted). The edge machinery's files (`watchdog.EXEMPT`, `.cascade/`) are left out. `affected.changed` is not used. | C1: the index is what the next commit holds; a staged change that the working tree hides must count. C2: `affected.changed` reads quoted, line-split names. The whole build of the slice, also after a send-back. The edge machinery changes on every hop; a listed `docs/cascade/**` must not halt every run. |
| 5 | `tests/lib/watchdog.py <root> --strict` prints one path per line and exits 0. When a line is signed and it cannot judge, it exits 2 with `error: <why>`: no slice base, an unreadable HEAD, an envelope at HEAD that exists but cannot be read, a failed `git log` of the hop state, a failed `git diff` or `git ls-files`. | The paths come from a script (brief, c). C3: `slice_base` reads a failed log as no history (a narrower diff), and t134's reader reads a failed `git show` as no line; the strict check checks both first and fails closed. |
| 6 | `autopilot.decide`, on the EXECUTE accept edge, after the loop, the switch review and the scope gate: a strict path returns `strict path <p1>, <p2> — a human takes this edge`. A check that cannot run returns `strict paths could not be checked: <why>`. This holds on every stage, 10 too. | The edge gate is the mechanical refusal: the hook that guards the hop state runs it. A punch hop on stage 10 can change a hook too. |
| 7 | The Stop hook, on an EXECUTE accept edge with a signed list that has a next entry: a strict path (or a check that cannot run) does not continue the run. It logs `STRICT`, tells the human `AUTOPILOT HALT: strict path <paths> — a human takes this edge`, and tells the agent `STRICT PATH (t136): …` to end with that halt and its instruction block. | The run stops at the edge instead of meeting the refusal on the next edit. |
| 8 | No line: no change. No signed list, or a hop off the list: no change (a manual hop already has a human on its edge). The send-back edge `EXECUTE X -> GENERATE X` is not an accept edge and does not change. | Brief (d); I18. |
| 8b | `strict_edge` is defined after `decide` in `autopilot.py`. | t81's red twin rewrites the first `clean_env(gate_env(root, before_path))` in the file; it must stay the GENERATE gate's. |
| 9 | USAGE.md suggests `.githooks/** .claude/hooks/** .github/workflows/** docs/cascade/laws/** tests/inv/**`, and a product's billing, auth and migration paths. The pack signs nothing for the human. | Brief (a). |

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE accept edge, signed list] --> L[loop n/n, switch, scope gate]
  L --> N[autopilot takes the edge — a changed hook goes through]
```

Two call paths reach the same check (C5):

```mermaid
flowchart LR
  subgraph Stop hook, the accept edge line
    A1[t84 notice, t134 scope gate] --> A2{signed list with a next entry?}
    A2 -->|yes| A3{watchdog.py --strict}
    A3 -->|a path, or cannot judge| A4[no continue — the human reads AUTOPILOT HALT: strict path p — a human takes this edge]
    A3 -->|none| A5[continue_autopilot]
  end
  subgraph Edge gate, the agent's hop-state edit
    B1{stage 10?} -->|no| B2[loop n/n, switch review, scope gate]
    B1 -->|yes| B3[audit CLEAN]
    B2 --> B4{strict_edge: watchdog.py --strict}
    B3 --> B4
    B4 -->|a path| B5[refused: strict path p — a human takes this edge]
    B4 -->|cannot judge| B6[refused: strict paths could not be checked]
    B4 -->|none| B7[edge allowed]
  end
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| `STRICT_PATHS` | the human names what autopilot may never pass alone | a run stops more often; each stop needs a human |
| HEAD and working tree together | the agent cannot remove a signed path | an agent edit can add a strict path, so a run can stop for a path no human signed |
| edge machinery left out | `docs/cascade/**` stays usable | a human who wants the hop state itself strict cannot have it |

## Requirements

### R1. `tests/lib/watchdog.py`

- `STRICT_SETTING`, `_strict_globs`, `strict_globs(root)` (Decisions 1, 2 and 5), `strict_changed(root, base)` with a
  `-z` reader (Decision 4), `strict_hits(root)` (Decisions 3 to 5).
- The mode `--strict` (Decision 5). Update the docstring.

### R2. `tests/lib/autopilot.py`

- `strict_edge(root, before_path)`: runs `watchdog.py --strict` with the pre-edge hop environment (`gate_env`), and
  returns the reason of Decision 6 or None.
- `decide` calls it on the EXECUTE accept edge, after the scope gate, on every stage.

### R3. `.claude/hooks/stop_guard.py`

- `strict_check(root, said)`: on an EXECUTE accept edge, runs `watchdog.py --strict`.
- Before `continue_autopilot`, when the status has a next entry: Decision 7.

### R4. Docs

- `USAGE.md`: a new section `### B36. Strict paths (t136)`: the line, the globs, the halt text, the suggested list,
  what does not change. Write "an EDIT block", not the literal tag (t71).

### R5. Release 3.5.29

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.29**" and `t136 in 3.5.29` in the release list), `CHANGELOG.md` (a 3.5.29
  entry that names t136).

## In scope this execute

R1 to R5. EXECUTE changes only these files: `tests/lib/watchdog.py`, `tests/lib/autopilot.py`,
`.claude/hooks/stop_guard.py`, `USAGE.md`, `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `README.md`, `CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`
(`tests/goal.sh reset`). GENERATE wrote this spec, its critique, the oracle manifest and `tests/ac/t136_strict_paths.sh`.
No law, law shard or `tests/inv/` file changes. The slice does not sign a `STRICT_PATHS` line in this repo.

## Definition of done

- `bash tests/ac/t136_strict_paths.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t81_autopilot_edge_envelope.sh`, `bash tests/ac/t87_autopilot_list_retire.sh`,
  `bash tests/ac/t130_autopilot_sendback.sh`, `bash tests/ac/t134_scope_drift_gate.sh` and
  `bash tests/ac/t84_progress_watchdog.sh` pass unchanged.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Sign `- STRICT_PATHS: .githooks/** .claude/hooks/** docs/cascade/laws/**`, run a long AUTOPILOT list, and know that
  no slice that changes one of those paths goes through without them.
- Read, in the halt, which path stopped the run.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t136_strict_paths.sh`)

Each fixture is a scratch git repo with the real `tests/loop.sh` and `tests/lib`, the hop `EXECUTE 05b a` committed
(the hop-open commit), a goal `VALIDATOR: true`, and then `lib/a.txt` and `.githooks/pre-commit` changed in the
working tree (`NOGH=1`: only `lib/a.txt`). "Signed list" is `AUTOPILOT: 05b a, 05b b`. The edge is
`EXECUTE 05b a -> GENERATE 05b b` through `tests/lib/autopilot.py`; the Stop hook gets the accept edge line.

- **AC1** signed list, `STRICT_PATHS: .githooks/**`: the Stop hook does not continue; the human reads
  `AUTOPILOT HALT: strict path .githooks/pre-commit — a human takes this edge` (not `lib/a.txt`); the agent reads
  `STRICT PATH`; `STRICT` is in `.cascade/decisions.log`.
- **AC2** the same fixture: the edge is refused with `strict path .githooks/pre-commit — a human takes this edge`.
- **AC3** only `lib/a.txt` changed: the Stop hook continues; the edge is allowed.
- **AC4** no line: continues; allowed; no `STRICT`.
- **AC5** the line only in the working tree: refused. **AC5b** at HEAD, removed in the working tree: refused.
- **AC6** `lib/` (a prefix): refused, names `lib/a.txt`. **AC6b** `lib/b.txt docs/cascade/laws/*.md`, both changed:
  refused, names both, not `lib/a.txt`. **AC6c** `lib/*.md`: allowed.
- **AC7** no signed list: the Stop hook prints no `STRICT` and no halt.
- **AC8** the strict path changed in a commit inside the hop, the working tree clean: refused.
- **AC9** a corrupt `.git/index`: `watchdog.py --strict` exits 2 with `error:`; the Stop hook halts with
  `AUTOPILOT HALT: strict paths could not be checked` and does not continue. **AC9b** hop-state.md in no commit:
  exit 2, `no slice base`.
- **AC10** `docs/cascade/**`, only hop-state.md and goal.md changed: `--strict` prints nothing.
- **AC11** `.githooks/** lib/a.txt`, both changed: the reason names both.
- **AC12** release 3.5.29 or later in `VERSION`, in each manifest's `"version"` and in README's `Current release:
  **<ver>**`. **AC12b** USAGE.md's section `### B36. Strict paths (t136)` has `STRICT_PATHS`, `.githooks/**` and
  `a human takes this edge`; CHANGELOG.md's `## 3.5.29` entry names t136.
- **AC4b** a line with `{{` and a line outside the EDIT block, both naming `.githooks/**`: allowed (C6).
- **AC5c** HEAD names `lib/a.txt`, the working tree adds `.githooks/**` (and the other way round): both paths named
  (C6).
- **AC7** (also) the hook exits 0, and its output is empty or valid JSON (C7).
- **AC8b** an untracked `.githooks/pré commit`: refused, named as it is (C2, C6). **AC8c** the strict path changed in
  EXECUTE 1, then hop-state commits GENERATE a and EXECUTE a: still refused (C6).
- **AC9c** `.git/HEAD` moved away: `autopilot.strict_edge` returns `strict paths could not be checked` (C4).
- **AC13** `.githooks/pre-commit` staged, the working tree back to HEAD's content: refused (C1).
- **AC15** `EXECUTE 10 audit` with `AUTOPILOT: 10 audit, 05b b`: the Stop hook halts on the strict path (C5).

AC3, AC4, AC4b, AC6c and AC7 pass before the slice (guards: no change where nothing is strict). Every other AC
fails before the slice. A scratch prototype of R1 to R3 (not committed) passed every AC except AC12 and AC12b, and
kept t81, t84, t87, t130 and t134 green. With the prototype's diff read without `-z` and without `--cached`, AC8b and
AC13 fail.

## Send-back 1

The human sent EXECUTE 1 back (2026-12-21): `MUTANTS 34/40 killed`. The same survivors failed `tests/regress.sh`
too (`docs/cascade/regress.md:100` runs `tests/mutants.sh`), so the autopilot send-back trigger did not hold. The
first build is kept on branch `t136-build-1` (`5ebf961`); main was rewound to `7a7b65d`. Each new check was run in a
scratch worktree: against the build, against the build with the two fixes below, and against the fixed build with
the one mutant applied (fail).

| Survivor | Mutant | Answer |
|---|---|---|
| `41f75088` | `tests/lib/watchdog.py:257` delete `raise ValueError("HEAD cannot be read")` | **AC9d**: a repository with no commit: `--strict` exits 2 and names `HEAD cannot be read` (the mutant says `no slice base`) |
| `202c7bca` | `tests/lib/watchdog.py:261` delete the `at HEAD cannot be read` raise | **AC9e**: a git shim fails only `git show HEAD:docs/cascade/envelope.md`: exit 2 (the mutant reads no line at HEAD) |
| `453d670d` | `tests/lib/watchdog.py:295` delete the `history … cannot be read` raise | **AC9f**: the shim fails `git log --first-parent`, after a send-back whose EXECUTE 1 changed the strict path: exit 2 |
| `32c08145` | `tests/lib/watchdog.py:322` `and` → `or` in the `--strict` argument check | **AC16**: `--strict extra` and `--nosuch`: usage, exit 64, nothing on stdout |
| `64a04e2e` | `.claude/hooks/stop_guard.py:186` delete the early return (no accept edge, or not EXECUTE) | **AC17**: a reply with no accept edge on EXECUTE, and the accept text on GENERATE: no `STRICT` |
| `63785da0` | `.claude/hooks/stop_guard.py:189` delete the return when `watchdog.py` is missing | **AC9g**: the mutant is the right behaviour. A missing `watchdog.py` is a check that cannot run (Decision 7); the edge gate already refuses it. EXECUTE 2 deletes the line |

Two of the new checks fail on `t136-build-1`; EXECUTE 2 changes the build for them:

- **AC9f** (C3, not closed by EXECUTE 1): the build checks `git log -1 -- <hop-state>`, the same call `hop_base` made
  and passed. The read that can fail without a sign is the `--first-parent` walk in `affected._hop_runs`; a failed
  walk gives the newer base and hides the EXECUTE 1 change (`--strict` exited 0, empty). Fix: `strict_hits` runs
  `git log --first-parent --format=%H <hop_base> -- <hop-state>` and raises when it fails.
- **AC9g**: `strict_check` in `.claude/hooks/stop_guard.py` keeps no `isfile` return: a missing script runs, fails,
  and the hook halts with `strict paths could not be checked`.

AC16 and AC17 pass before the slice (guards). AC9d, AC9e, AC9f and AC9g fail before it. With both fixes the oracle
passes in full. EXECUTE 2 starts from `t136-build-1`; the in-scope files do not change.

## Out of Scope

- A lighter route for low-risk slices (fewer gates) — the brief excludes it.
- Signing a `STRICT_PATHS` line for this repo: the human decides.
- A strict path on the GENERATE edge: GENERATE writes no product code.

## Evidence limits

- The halt names paths, not content: a one-character change to a strict path halts like a rewrite.
- The edge machinery's files are never strict (Decision 4).
- The fixtures run the Stop hook and the edge gate directly, not a full autopilot session.
