# 05b — `t135-law-twin-breadth`: a law may have many red twins and a declared case count

Stage 05b, slice `t135-law-twin-breadth`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t135). Release 3.5.28.
Source: an external review of the pack (2026-12-19), claim 1 ("creative compliance"), part 2.

## Summary

A law has one red twin. One twin proves that the check can fail on one input. It does not prove that the check
catches a tier that a later slice adds (AUDIT.md, "the ceiling, named"). This slice lets a law have more than one
`break:` line. Every twin must fail for the law to be GREEN. The first twin that passes makes the law THEATER, and the
verdict names that twin. A law can also declare `cases: <n>`: its check is a property test over `n` generated inputs.
`tests/dsharp_strength.sh` reports the number; it does not run a generator. `tests/lint.sh` prints a note for a law
with one twin and no `cases:`. It never fails for it. A law with one twin prints exactly what it prints today.

| Fact | Evidence |
|---|---|
| The parser keeps one `break:` per law: a second line overwrites the first (the last one wins) | `tests/lib/laws.py:63-66` (`cur[f.group(1).lower()] = f.group(2)`) |
| The scorer runs one twin per law | `tests/dsharp_strength.sh` `score_one` (`eval "$twin"`), `twins[]` from `laws.py --declared` |
| The `--declared` line is `id\|law\|check\|break\|reason\|path\|tier`; 20 scripts and hooks read `laws.py` | `tests/lib/laws.py:221`; `grep -rln laws.py tests .githooks .claude/hooks` |
| The verdict cache keys a law on its check and its break, and on the files they name | `tests/lib/verdict_cache.py` `named_files`, `env_part`, `keys` (`obj["break"]`) |
| The law-to-file map reads the check and the break | `tests/lib/affected.py` `file_parts` |
| The Gradle harness proves GREEN from one build when `break:` is `INV_MUTANT=<id> <check> --rerun` | `tests/lib/law_harness.py:16`, `:108-120` (`eligible`) |
| A nightly part stores only the status; the join rebuilds the verdict line from it | `tests/dsharp_strength.sh` (`--part` writes `res.<i>`, `--join` reads `head -1`) |
| `break:` and `retired:` lines are human-owned; reason/path/tier are not | `tests/lib/laws.py:38` (`PROTECTED`) |
| The ceiling is named, not tested | `AUDIT.md:198-202` |
| t56 is red before this slice: its fixture expects `DSHARP 3/4`, but `--root` also counts this repo's shard law D1 | `bash tests/ac/t56_dsharp_parallel.sh` on `5f35364`: FAIL AC1, FAIL AC6 (all-green set) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done. D1 has one twin and no `cases:`, so `tests/lint.sh`
  prints a note for it after this slice. The slice does not change D1 (the human owns its lines).

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | Every `break:` line of a law is a red twin, in file order. A blank one (`TODO`, `none`, `-`, empty) is not a twin. `d["break"]` stays the first non-empty twin, or the first line when all are blank; `d["breaks"]` is the list. The `--declared` line does not change. | 20 readers use the `--declared` line and `d["break"]`. A one-twin law must read the same everywhere (I18). Today the last line wins; with one line, first and last are the same. |
| 2 | `laws.py --twins` prints `id\|k\|twin` for every twin (k from 1). `--cases` prints `id\|n` for a law with a `cases:` line, as written. `--notes` prints `id\|law\|one red twin and no cases:` for a law with exactly one twin and no `cases:`. | The bash scorer needs every twin. A new mode keeps the old line format. |
| 3 | The scorer runs the twins in order, each with stdin from `/dev/null`, after the check passes. The first twin that exits 0 makes the law THEATER; the next twins do not run. All twins fail: GREEN. A failing check is RED and no twin runs, as today. | A passing twin is the finding; the rest add time, not information. |
| 4 | Verdict lines. One twin: no change. More than one: `THEATER   <id>  <law>  — red twin <k> of <n> passed, validator cannot fail: <twin k>`, and `GREEN     <id>  <law>  (twins <n>/<n>)`. A valid `cases:` adds `cases <n>` in the same parentheses: `(twins 2/2, cases 500)`, or `(cases 500)` for one twin. A cached GREEN line does not change. | The brief's `GREEN (twins k/k)`; the human reads which twin passed. |
| 5 | `cases:` must be a whole number above 0. Any other value prints `WARNING   <id>  cases: "<value>" is not a whole number above 0` and counts as a metadata error (the exit is 1, as for a bad `reason:`). `cases:` is reported, never checked against the test. | A declared count that is not a number is a wrong claim about the law. The pack does not run fuzzers (Out of Scope). |
| 6 | `cases:` is a human-owned line: `PROTECTED` gets `cases`. | It is a claim about how strong the law is, like `break:`. |
| 7 | The cache key, the named files and the env names of a law read every twin. `dsharp_strength.sh` passes the twins joined with the RS byte (`\x1e`) in the break column of its key rows; `verdict_cache.py` splits on it for `named_files`. With one twin the column is the same as today, so stored keys stay valid. | A changed twin must never reuse a stored GREEN. Today a change to a twin that is not the last one is not seen. |
| 8 | The Gradle harness gets only one-twin laws. A law with more twins is scored by its own commands. | The harness proves one twin from one build; it would call a law GREEN with a passing second twin. |
| 9 | A nightly part writes the index of the passing twin on a second line of a THEATER result; the join reads it. | The joined report must print the same THEATER line as a full run (t69: same bytes for the same verdicts). |
| 10 | `affected.file_parts` reads every twin. | A file that only twin 2 names is a file the law depends on. |
| 11 | `tests/lint.sh` prints `NOTE    <id>  <law> — one red twin and no cases:: one failing input (USAGE.md §B35)` for each `--notes` line. It never sets the lint to red. | The brief: a note, never a failure. No install gets a new refusal (I18). |
| 12 | `goal_cache.law_keys` is not changed. Its key for a multi-twin law then differs from the scorer's key, so a goal line equal to that law's check always misses the cache. A miss runs the line; it never reuses a verdict. | The safe direction; one less file to change. |

## Before vs after

```mermaid
flowchart LR
  L[law: check + break 1 + break 2] --> P[laws.py keeps break 2 only]
  P --> S[dsharp: check passes, break 2 fails]
  S --> G[GREEN — break 1 never ran, and the cache never saw it]
```

```mermaid
flowchart LR
  L[law: check + break 1 + break 2 + cases: 500] --> P[laws.py: break = break 1, breaks = both, cases = 500]
  P --> C{check passes?}
  C -->|no| R[RED, as today]
  C -->|yes| T[run break 1, then break 2]
  T -->|one exits 0| TH[THEATER — red twin k of 2 passed: that twin]
  T -->|all fail| G[GREEN  twins 2/2, cases 500]
  P --> K[cache key, named files, law-to-file map: every twin]
  P --> N[lint NOTE when one twin and no cases:]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| many red twins per law | a law can show that its check catches more than one bug: each tier a twin | a scorer run is one more process per twin |
| `cases: <n>` | the reader sees that the check is a property test, and over how many inputs | the number is a claim; the pack does not check it |
| the lint note | a single-twin law is visible | one more line in every lint output while a law has one twin |
| `cases:` human-owned | the claim needs a signature | one more line the agent cannot write |

## Requirements

### R1. `tests/lib/laws.py`

- `FIELD` reads `cases`. A `break:` line adds a non-blank twin to `d["breaks"]`; `d["break"]` is the first twin
  (Decision 1). The legacy one-line form gives `breaks` of zero or one twin.
- `PROTECTED` matches `cases:` (Decision 6).
- The modes `--twins`, `--cases`, `--notes` (Decision 2). Update the module docstring and its usage line.

### R2. `tests/dsharp_strength.sh`

- Read every twin (`--twins`) and every `cases:` (`--cases`) after the `--declared` read. bash 3.2: no associative
  arrays.
- `score_one` runs every twin (Decision 3); `res_for` prints the lines of Decision 4.
- The key rows give the joined twins (Decision 7). The harness rows leave out a law with more than one twin
  (Decision 8). `--part` and `--join` carry the twin index (Decision 9).
- The `cases:` check of Decision 5, for every law.
- Update the header comment.

### R3. `tests/lib/verdict_cache.py`

- `named_files` splits the break on RS (Decision 7). `env_part` and the key object do not change: they already read
  the whole string.

### R4. `tests/lib/affected.py`

- `file_parts` reads `law["breaks"]` (Decision 10), and `law["break"]` when a caller gives no `breaks`.

### R5. `tests/lint.sh`

- The note of Decision 11, before the final verdict.

### R6. Docs

- `USAGE.md`: a new section `### B35. Many red twins and a case count (t135)`: the rules, the verdict lines, the
  note, the `cases:` rule, and the shape of a property-test check for pytest with hypothesis, jqwik, and a bash loop
  over generated inputs. Write "an EDIT block", not the literal tag (t71).
- `AUDIT.md` "the ceiling, named": one sentence that a law can now hold one twin per known tier, and that a tier no
  one knows yet is still the ceiling.

### R7. Release 3.5.28

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.28**" and `t135 in 3.5.28` in the release list), `CHANGELOG.md` (a 3.5.28
  entry that names t135).

## In scope this execute

R1 to R7. EXECUTE changes only these files: `tests/lib/laws.py`, `tests/dsharp_strength.sh`,
`tests/lib/verdict_cache.py`, `tests/lib/affected.py`, `tests/lint.sh`, `USAGE.md`, `AUDIT.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `README.md`,
`CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md` (`tests/goal.sh reset`). GENERATE wrote this spec,
its critique, the oracle manifest and `tests/ac/t135_law_twin_breadth.sh`. No law, law shard or `tests/inv/` file
changes.

## Definition of done

- `bash tests/ac/t135_law_twin_breadth.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t66_affected_laws.sh`, `bash tests/ac/t67_envelope_shards.sh`, `bash tests/ac/t68_law_retirement.sh`,
  `bash tests/ac/t65_verdict_cache.sh` and `bash tests/ac/t69_gradle_tuning.sh` pass unchanged.
- `bash tests/ac/t56_dsharp_parallel.sh` has no FAIL line other than the two it has before the slice (AC1 and the
  all-green AC6; see Ask 1).
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh`, `bash tests/dsharp_strength.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Give a law one red twin per bug it must catch, and see `GREEN … (twins 3/3)`, or `THEATER … red twin 2 of 3
  passed` with the twin that the check missed.
- Declare `cases: 1000` on a law whose check is a property test, and see it in the verdict.
- See, in every lint run, the laws that one input proves.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t135_law_twin_breadth.sh`)

Each fixture is a scratch git repo with the real `tests/dsharp_strength.sh` and `tests/lib`, and one law
`D1 — the law` in an EDIT block of `docs/cascade/envelope.md`. The check is `bash tests/inv/chk.sh` (exit 0). The
twins are `bash tests/inv/b1.sh` and `bash tests/inv/b2.sh` (exit 1); `B1=0 …` and `B2=0 …` make them pass. The cache
is off unless an AC says on.

- **AC1** twins `b1`, `B2=0 b2`: `THEATER   D1  the law`, `red twin 2 of 2`, names `B2=0 bash tests/inv/b2.sh` and
  not `bash tests/inv/b1.sh`; `DSHARP 0/1`; exit not 0. **AC1b** twins `B1=0 b1`, `b2`: THEATER, `red twin 1 of 2`,
  names twin 1.
- **AC2** twins `b1`, `b2`: the line `GREEN     D1  the law  (twins 2/2)`; `DSHARP 1/1`; exit 0.
- **AC3** one twin: the line `GREEN     D1  the law` and `DSHARP 1/1`; no `twins`, no `cases`; exit 0.
- **AC4** two twins and `cases:  500`: `GREEN     D1  the law  (twins 2/2, cases 500)`. **AC4b** one twin and
  `cases:  500`: `GREEN     D1  the law  (cases 500)`. **AC4c** `cases:  lots`: a line that starts
  `WARNING   D1  cases: "lots"`; exit not 0.
- **AC5** check `bash tests/inv/bad.sh` (exit 1), two twins: `RED       D1  the law  — validator failed: bash
  tests/inv/bad.sh`.
- **AC6** cache on, twins `b1`, `b2`: the second run prints `GREEN     D1  the law  (cached)`; twin 1 changed to
  `B1=0 …`: THEATER, and no `(cached)`.
- **AC7** `laws.py --declared` prints exactly `D1|the law|bash tests/inv/chk.sh|bash tests/inv/b1.sh|||`; `--twins`
  prints `D1|1|bash tests/inv/b1.sh` and `D1|2|bash tests/inv/b2.sh`; `--protected` prints the `cases:  500` line.
- **AC8** laws D1 (one twin), D2 (two twins), D3 (one twin, `cases: 50`): `--notes` names D1 only. In this repo,
  `bash tests/lint.sh` exits 0 with `LINT clean`, and prints a `NOTE` line for every id that `--notes` names here.
- **AC9** twins `b1`, `B2=0 b2`, plan `0 D1 0`: `--part` then `--join` print the THEATER line of the full run.
- **AC10** a `tests/lib/law_harness.py` stub that calls every law it gets GREEN; D1 with twins `b1`, `B2=0 b2` and
  D2 with one twin `B1=0 b1`: D1 is THEATER, and the line `GREEN     D2  one twin` (the stub's GREEN) prints.
- **AC11** twins `b1`, `python3 src/two.py`, `b2`: `affected.file_parts` names `src/two.py`.
- **AC12** release 3.5.28 or later in `VERSION`, the three manifests and README. **AC12b** USAGE.md has `cases:`,
  `twins`, `hypothesis` and `jqwik`; CHANGELOG.md names t135.

AC3 and AC5 pass before the slice (guards: a one-twin law and a red check do not change). Every other AC fails before
the slice. A scratch prototype of R1 to R5 (not committed) passed every AC except AC12 and AC12b, and kept t65, t66,
t67, t68 and t69 green and t56 at its two failures.

## Out of Scope

- Running a generator or a fuzzer in the pack; checking that `cases:` matches the test.
- Changing a law, a law shard or a `tests/inv/` file (D1 keeps its one twin).
- Repairing t56's fixture (Ask 1).
- `goal_cache.py` (Decision 12), `law_harness.py` itself, `nightly_plan.py`, and the 15 other `laws.py` readers that
  only report.

## Evidence limits

- More twins prove the check catches more known bugs. A tier that no one wrote a twin for is still the ceiling.
- `cases:` is the author's claim. The pack reports it; it cannot see how many inputs the test really generates.
- The fixtures use bash twins. A Gradle law with many twins is scored by its own commands (no harness), not tested
  here with Gradle.

## Ask of you

1. t56 is red on main before this slice (AC1 and the all-green AC6: its fixture does not expect this repo's shard
   law D1). Fix it in a later slice, or sign a change to `tests/ac/t56_dsharp_parallel.sh` now? This slice keeps it
   at the same two failures.
