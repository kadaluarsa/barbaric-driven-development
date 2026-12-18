# 05b — `t132-regress-dup-mutants`: the standing regress line does not run a goal line again

Stage 05b, slice `t132-regress-dup-mutants`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t132). Release 3.5.25.
Found on EXECUTE 05b t130: one `tests/loop.sh` pass took 4870 s.

## Summary

The goal of a 05b hop runs `bash tests/mutants.sh`. The regression suite has the same line (t109). The goal also
runs `bash tests/regress.sh # standing`. So one loop pass runs the mutants two times on the same tree. Each mutant
runs the slice's acceptance tests again, so the second run can take as long as the first. This slice tells
`tests/regress.sh` which goal lines passed earlier in the same loop pass, so it does not run them again. The merge
gate and CI do not change: they run every line.

| Fact | Evidence |
|---|---|
| The goal runs the mutants and the standing regress line | `docs/cascade/goal.md` (t130 goal: `VALIDATOR: bash tests/mutants.sh`, `VALIDATOR: bash tests/regress.sh # standing`) |
| The suite has the same mutants line | `docs/cascade/regress.md:100` (`REGRESS: bash tests/mutants.sh`, under `### t109-oracle-strength`) |
| The loop runs each goal line alone, in goal order, in a subshell | `tests/loop.sh:302-339`; the subshell is `tests/loop.sh:324-326` |
| Regress runs each line alone and counts skips apart | `tests/regress.sh:89-116` (`gate-only` skip at `:95-98`, summary at `:115`) |
| The merge gate runs regress with `--gate` | `tests/barbar.sh:57` |
| CI runs regress with `--gate --ci` | `.github/workflows/control-line.yml:67`, `:106` |
| The nightly runs regress in work mode, with no loop | `.github/workflows/nightly.yml:98` |
| Measured cost | t130 EXECUTE 2026-12-18: `LOOP 6/6`, 6 lines ran alone (4870s); both mutants runs re-ran the t130 AC (an end-to-end loop) for each of 40 mutants |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The loop gives each validator two variables: `BDD_LOOP_PASSED` (the goal lines that ran alone and passed earlier in this pass, one per line) and `BDD_LOOP_ROOT` (the loop's root). It sets them for every validator, also when the list is empty. | A validator then sees only what this loop proved. An inherited value never reaches a validator (AC4). |
| 2 | Only a line that ran alone and passed counts. A cached PASS (t101) and a Gradle-runner PASS (t62) do not count. | The mutants line has no cache key and is never a Gradle line, so the gain is the same. Fewer branches; each one needs a test. A line that does not count still runs in regress, as before. |
| 3 | `tests/regress.sh` uses the list only in work mode (no `--gate`, no `--ci`) and only when `BDD_LOOP_ROOT` is set and is the same real path as its own root. | The merge gate and CI are the bar (I18): they run every line, whatever the caller sets (AC3). A regress run for another repo (`--root`) runs that repo's lines (AC7). |
| 4 | A line is skipped only when its text is equal to a listed goal line. The regress line is the normalized one from `tests/lib/regress_lines.py` (spaces collapsed). There is no other normalization: `bash x # standing` is not `bash x`. | The same command on the same tree in the same pass gives the same verdict. A different text can be a different command (AC8). |
| 5 | A skipped line prints `SKIP  in goal  <line>`. It is not in `k` or `n`. The summary adds `(<m> in goal, passed earlier in this loop)`. Exit 0 iff k = n, as before. | The same shape as the `gate-only` skip (t78): a skip is never counted as a pass in the suite's own score. The goal's own PASS is the evidence, in the same loop receipt. |
| 6 | `BDD_REGRESS_LINES` (t121) does not change: a skipped line stays in it. | `tests/lib/nested.sh` asks "does this run also run X". The line did run in this loop pass, as a goal line. |
| 7 | A caller can still set both variables on a plain `bash tests/regress.sh`, and that run then skips. The slice accepts this. | That run is not a gate. The loop always sets its own values (Decision 1), the merge gate and CI ignore them (Decision 3), and the loop receipt is the only thing the Stop hook reads. |

## Before vs after

```mermaid
flowchart LR
  G[goal: bash tests/mutants.sh] -->|PASS, 40 mutants x slice AC| R[goal: bash tests/regress.sh # standing]
  R --> M[REGRESS: bash tests/mutants.sh runs again, 40 mutants x slice AC]
  M --> L[LOOP n/n, about 2x the mutants time]
```

```mermaid
flowchart LR
  G[goal: bash tests/mutants.sh] -->|PASS alone: added to BDD_LOOP_PASSED| R[goal: bash tests/regress.sh # standing]
  R -->|work mode, same root, same text| S[SKIP  in goal  bash tests/mutants.sh]
  R --> O[other REGRESS lines run as before]
  S --> L[LOOP n/n, mutants run once]
  X[barbar.sh merge: regress --gate / CI: --gate --ci] --> A[every line runs; the variables are ignored]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| skip a goal line that passed this pass | a 05b loop runs the mutants once; t130's loop would lose about half its time | two more variable names; a regress run in a loop prints a SKIP line |
| work mode only | the merge gate and CI keep their verdicts exactly | the nightly and a plain run do not gain (they have no loop) |

## Requirements

### R1. The loop (`tests/loop.sh`)

- Before the validator loop, set `passed=""`.
- After a validator that ran alone prints `PASS  <line>`, add `<line>` and a newline to `passed`.
- In the validator's subshell, after `unset CASCADE_GATE_HOP CASCADE_GATE_ROOT`, export
  `BDD_LOOP_PASSED="$passed"` and `BDD_LOOP_ROOT="$ROOT"`.
- Keep the text `unset CASCADE_ENVELOPE CASCADE_HOPSTATE && ` on one line (the t81 AC2 red twin finds it).

### R2. The suite (`tests/regress.sh`)

- Before the line loop: when the mode is work, `BDD_LOOP_ROOT` is not empty, and `cd "$BDD_LOOP_ROOT" && pwd -P`
  equals `cd "$ROOT" && pwd -P`, take the list from `BDD_LOOP_PASSED`. Otherwise the list is empty.
- In the line loop, after the `gate-only` skip: when the list holds a line equal to this line, print
  `SKIP  in goal  <line>`, count it, and go to the next line.
- The summary: when the count is more than 0, add ` (<m> in goal, passed earlier in this loop)` to `REGRESS k/n`.
- Update the header comment (usage) with the new skip.

### R3. Docs (`USAGE.md` §B17)

- Add one bullet: inside `tests/loop.sh`, regress does not run a line that passed alone earlier in the same loop
  pass; it prints `SKIP  in goal  <line>`; `--gate` and `--ci` never skip.

### R4. Release 3.5.25

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.25**"), `CHANGELOG.md` (a 3.5.25 entry that names t132).

## In scope this execute

R1 to R4. EXECUTE changes only these files:
`tests/loop.sh`, `tests/regress.sh`, `USAGE.md`, `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `README.md`, `CHANGELOG.md`, `docs/cascade/goal.md` and `docs/cascade/regress.md`
(`tests/goal.sh reset`). GENERATE wrote this spec, its critique, the oracle manifest and
`tests/ac/t132_regress_dup_mutants.sh`.

## Definition of done

- `bash tests/ac/t132_regress_dup_mutants.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t81_autopilot_edge_envelope.sh`, `bash tests/ac/t121_ci_speed.sh` and
  `bash tests/ac/t109_oracle_strength.sh` pass unchanged.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Wait about half as long for a 05b loop whose goal runs the mutants.
- Read `SKIP  in goal` in the regress log and see which line the goal already proved.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t132_regress_dup_mutants.sh`)

Each fixture is a scratch repo at EXECUTE 05b x with no law, the real `tests/loop.sh`, `tests/regress.sh` and
`tests/lib`. `bash c.sh <word>` adds `<word>` to a count file outside the repo and fails only for `bad`.

- **AC1** goal `c.sh a`, `c.sh g`, `tests/regress.sh # standing`; suite `c.sh a`, `c.sh b`: `a` runs once, `b` once,
  the regress log prints `SKIP  in goal  bash c.sh a`, `PASS  bash c.sh b` and `REGRESS 1/1 (1 in goal`; `LOOP 3/3`.
- **AC2** a plain `bash tests/regress.sh`: no SKIP, `REGRESS 2/2`, each line runs once.
- **AC3** `--gate` and `--ci` with both variables set to the repo: no SKIP, `REGRESS 2/2`. The same variables in work
  mode skip. `BDD_LOOP_PASSED` without `BDD_LOOP_ROOT` skips nothing.
- **AC4** an inherited `BDD_LOOP_PASSED='bash c.sh a'` on `tests/loop.sh`, with a goal that does not run `c.sh a`:
  regress runs it, no SKIP.
- **AC5** a goal line that fails (`c.sh bad`) runs again in regress (count 2); the loop is not n/n.
- **AC6** the regress line before the goal line: `c.sh a` runs two times; `LOOP 2/2`.
- **AC7** a goal line `bash tests/regress.sh --root <other repo>` after `c.sh a` passed: the other repo's `c.sh a`
  runs; no SKIP; `LOOP 2/2`.
- **AC8** goal `bash c.sh a # standing`, suite `bash c.sh a`: the suite line runs (count 2); no SKIP.
- **AC9** release 3.5.25 or later in `VERSION`, the three manifests and README; USAGE.md §B17 names `SKIP  in goal`
  and says `--gate` and `--ci` never skip; CHANGELOG.md names t132.

AC2, AC4 to AC8 and the first two parts of AC3 pass before the slice (guards). AC1, the work-mode part of AC3 and
AC9 fail before the slice.

## Out of Scope

- A cache of mutant verdicts, a change to `MUTANTS_MAX` or to what a mutant runs.
- A change to any `REGRESS:` line (human-owned) or to the goal's `# standing` lines.
- Skips in `--gate`, `--ci`, shards' joins or the nightly.
- Prompt-hook changes (D1).

## Evidence limits

- The time saved is an estimate from one t130 loop. This slice does not measure a loop before and after.
- The fixtures use small commands. They prove which lines run, not how long a real mutants run takes.
