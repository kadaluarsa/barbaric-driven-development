# 05b — `t135-law-twin-breadth`: a law may have many red twins and a declared case count

Stage 05b, slice `t135-law-twin-breadth`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t135). Release 3.5.28.
Spec v2: answers the critique C1–C10 (`docs/cascade/05b-t135-law-twin-breadth-critique.md`).
v3 is send-back 1 (human, 2026-12-20): eight mutant survivors; see `## Send-back 1`. It adds AC7b and AC9c and
widens AC11. No decision changes.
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
| Three more readers decide with the break, not only report it: the retirement guard scores a law with `law["break"]`; the goal cache keys a law with it; the pre-commit hook allows a new `tests/inv/` file only when the law's `--declared` line names it | `tests/lib/retirement_guard.py:130`; `tests/lib/goal_cache.py:107`; `.githooks/pre-commit:115-131` |
| A nightly join compares a hash of the `--declared` output only | `tests/dsharp_strength.sh` (`LAWS_SHA`, `scored other laws than these`) |
| t68's red twin edits the exact text `if ok(law["break"]):` / `return "THEATER"` in the retirement guard | `tests/ac/t68_law_retirement.sh:195` |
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
| 7b | The nightly `laws` hash (`LAWS_SHA`) is the hash of the `--declared`, `--twins` and `--cases` outputs together. A join after a change to any twin or `cases:` prints `FATAL     join: … scored other laws than these`. | C3: a part scored with other twins is not this run. |
| 8 | The Gradle harness gets only one-twin laws. A law with more twins is scored by its own commands. | The harness proves one twin from one build; it would call a law GREEN with a passing second twin. |
| 9 | A nightly part writes the index of the passing twin on a second line of a THEATER result; the join reads it. | The joined report must print the same THEATER line as a full run (t69: same bytes for the same verdicts). |
| 10 | `affected.file_parts` reads every twin. | A file that only twin 2 names is a file the law depends on. |
| 11 | `tests/lint.sh` prints `NOTE    <id>  <law> — one red twin and no cases:: one failing input (USAGE.md §B35)` for each `--notes` line. It never sets the lint to red. | The brief: a note, never a failure. No install gets a new refusal (I18). |
| 12 | `goal_cache.law_keys` passes the twins joined with RS in its break column, as the scorer does (Decision 7). With one twin the column is the same as today. | C6: the goal cache compares its key with its own stored PASS, so a key that does not read twin 2 never misses when twin 2 changes. |
| 13 | `retirement_guard.verdict` scores every twin: the `law["break"]` run stays as it is, then twins 2 to n run; the first that passes is THEATER. | C2: the guard must not call a law GREEN that the scorer calls THEATER. t68's red twin edits the twin-1 text, so it stays. |
| 14 | `.githooks/pre-commit` reads `--twins` with `--declared`, and matches the new file against every line of the law's id. A new `tests/inv/` file that only twin k names is the law's own file. A file that no command of the law names is still refused. | C7: today the last twin names its file; with twin 1 in `--declared`, a file of twin 2 or 3 would be refused. This keeps the written rule ("a new file … that its commands do not name"), and refuses no more and no less. |
| 15 | A law that the Gradle harness proves GREEN gets its line from `res_for`, so `cases:` shows there too. | C9: the harness path wrote a plain GREEN line. |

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
  C -->|yes| T[run break 1, then break 2, in order]
  T -->|break k exits 0: stop, the next twins do not run| TH[THEATER — red twin k of 2 passed: that twin]
  T -->|all fail| G[GREEN  twins 2/2, cases 500]
  P --> K[cache key, goal-cache key, nightly laws hash, named files, law-to-file map: every twin]
  P --> RG[retirement guard and pre-commit hook: every twin]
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
- The key rows give the joined twins (Decision 7). `LAWS_SHA` reads every twin and `cases:` (Decision 7b). The
  harness rows leave out a law with more than one twin (Decision 8); a harness GREEN prints through `res_for`
  (Decision 15). `--part` and `--join` carry the twin index (Decision 9).
- The `cases:` check of Decision 5, for every law.
- Update the header comment.

### R3. `tests/lib/verdict_cache.py`

- `named_files` splits the break on RS (Decision 7). `env_part` and the key object do not change: they already read
  the whole string.

### R4. `tests/lib/affected.py`

- `file_parts` reads `law["breaks"]` (Decision 10), and `law["break"]` when a caller gives no `breaks`.

### R5. `tests/lint.sh`

- The note of Decision 11, before the final verdict.

### R5b. The readers that decide

- `tests/lib/goal_cache.py` `law_keys`: the joined twins (Decision 12).
- `tests/lib/retirement_guard.py` `verdict`: every twin; keep the twin-1 lines as they are (Decision 13).
- `.githooks/pre-commit`: `--twins` with `--declared`, every line of the id (Decision 14).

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
`tests/lib/verdict_cache.py`, `tests/lib/affected.py`, `tests/lib/goal_cache.py`, `tests/lib/retirement_guard.py`,
`.githooks/pre-commit`, `tests/lint.sh`, `USAGE.md`, `AUDIT.md`, `VERSION`,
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
twins are `bash tests/inv/b1.sh`, `b2.sh` and `b3.sh` (exit 1); `B1=0 …`, `B2=0 …` and `B3=0 …` make them pass. Each
twin script writes its name to a log outside the repo when it runs, so an AC sees which twins ran and in what order.
The cache is off unless an AC says on.

- **AC1** twins `b1`, `b2`, `B3=0 b3`: `THEATER   D1  the law`, `red twin 3 of 3`, names `B3=0 bash tests/inv/b3.sh`
  and not twin 1 or 2; the log is `b1 b2 b3`; `DSHARP 0/1`; exit not 0. **AC1b** twins `B1=0 b1`, `b2`, `b3`: THEATER,
  `red twin 1 of 3`, names twin 1; the log is `b1` only (the scorer stops).
- **AC2** twins `b1`, `b2`, `b3`: the line `GREEN     D1  the law  (twins 3/3)`; the log is `b1 b2 b3`; `DSHARP 1/1`;
  exit 0.
- **AC3** one twin: the line `GREEN     D1  the law` and `DSHARP 1/1`; no `twins`, no `cases`; exit 0.
- **AC4** two twins and `cases:  500`: `GREEN     D1  the law  (twins 2/2, cases 500)`. **AC4b** one twin and
  `cases:  500`: `GREEN     D1  the law  (cases 500)`. **AC4c** `cases:  lots`: a line that starts
  `WARNING   D1  cases: "lots"`; exit not 0.
- **AC5** check `bash tests/inv/bad.sh` (exit 1), two twins: `RED       D1  the law  — validator failed: bash
  tests/inv/bad.sh`; the log is empty (no twin runs).
- **AC6** cache on, twins `b1`, `b2`, `b3`: the second run prints `GREEN     D1  the law  (cached)`; twin 2 changed to
  `B2=0 …`: THEATER `red twin 2 of 3`, and no `(cached)`.
- **AC7** `laws.py --declared` prints exactly `D1|the law|bash tests/inv/chk.sh|bash tests/inv/b1.sh|||`; `--twins`
  prints `D1|1|bash tests/inv/b1.sh` and `D1|2|bash tests/inv/b2.sh`; `--protected` prints the `cases:  500` line.
  **AC7b** the one-line form: `D9 | legacy | bash tests/inv/chk.sh | bash tests/inv/b2.sh` and `D8 | … | TODO`:
  `--twins` prints `D1|1|bash tests/inv/b1.sh` and `D9|1|bash tests/inv/b2.sh`, and nothing for D8.
- **AC8** envelope laws D1 (one twin), D2 (two twins), D3 (one twin, `cases: 50`) and shard laws D4 (one twin), D5
  (one twin, `cases: 9`): `--notes --shards` names D1 and D4 only. In this repo, `bash tests/lint.sh` exits 0 with
  `LINT clean`, and prints a `NOTE` line for every id that `--notes --shards` names here, and that is at least one
  (this repo's D1).
- **AC9** twins `b1`, `B2=0 b2`, plan `0 D1 0`: `--part` then `--join` print the THEATER line of the full run.
  **AC9b** twins `b1`, `b2`, `b3`: `--part`, then twin 2 changed to `B2=0 …`, then `--join`: `scored other laws than
  these`; exit not 0. **AC9c** `--part` with the plan `0 D1 0`, `--join` with the same plan and one blank line more:
  `was scored from another plan`; exit not 0.
- **AC10** a `tests/lib/law_harness.py` stub that calls every law it gets GREEN; D1 with twins `b1`, `B2=0 b2` and
  D2 with one twin `B1=0 b1` and `cases:  5`: D1 is THEATER, and the line `GREEN     D2  one twin  (cases 5)` (the
  stub's GREEN) prints.
- **AC11** twins `b1`, `python3 src/two.py`, `b2`: `affected.file_parts` names `src/two.py` and `tests/inv/chk.sh`
  (the check's file).
- **AC12** release 3.5.28 or later in `VERSION`, the three manifests and README. **AC12b** USAGE.md has `cases:`,
  `twins`, `hypothesis` and `jqwik`; CHANGELOG.md names t135.
- **AC13** `retirement_guard.verdict(".", "HEAD", law)`: twins `b1`, `B2=0 b2`, `b3` give THEATER; `b1`, `b2`, `b3`
  give GREEN.
- **AC14** `goal_cache.law_keys` for the line `bash tests/inv/chk.sh`, twins `b1`, `b2`, `b3`: a 64-hex key; twin 2
  changed to `B2=0 …`: another 64-hex key.
- **AC15** the real `.githooks/pre-commit` in a fixture with no hop: twins `b1`, `bash tests/inv/D1_two.sh`, `b3`. A
  new staged `tests/inv/D1_two.sh` commits; then a new `tests/inv/D1_other.sh` is refused.

AC3 and AC5 pass before the slice (guards: a one-twin law and a red check do not change). Every other AC fails before
the slice; AC13 to AC15 fail on `a291d37` for the reason they name (the guard says GREEN, the key does not change, the
hook refuses `D1_two.sh`). A three-twin fixture changes twin 2, never the last twin, because today's parser keeps the
last one. A scratch prototype of R1 to R5b (not committed) passed every AC except AC12 and AC12b, and kept t65, t66,
t67, t68 and t69 green.

## Send-back 1

The human sent EXECUTE 1 back (2026-12-20, LOOP 9/11): `MUTANTS 32/40 killed`. The same survivors failed
`tests/regress.sh` too (`docs/cascade/regress.md:100` runs `tests/mutants.sh`), so the autopilot send-back trigger
(only `tests/mutants.sh` red) did not hold. The first build is kept on branch `t135-build-1` (`1d6072c`); main was
rewound to `e174043`. Each new check was run against that build (pass) and against the build with the one mutant
applied (fail), in a scratch worktree.

| Survivor | Mutant | Answer |
|---|---|---|
| `48aed304` | `tests/lib/laws.py:78` `not _blank(parts[2])` → `_blank(…)` (the one-line form's twins) | AC7b: D9's twin is missing, D8's `TODO` is a twin |
| `6d5e146c` | `tests/lib/laws.py:78` `len(parts) > 2` → `<= 2` | AC7b: D9's twin is missing |
| `8c61e361` | `tests/lib/affected.py:215` `or` → `and` (`law.get("check") or ""`, and the `breaks` fallback) | AC11: `tests/inv/chk.sh` or `src/two.py` is missing (both operators checked) |
| `644ae008` | `tests/dsharp_strength.sh:182` `== full` → `!= full` (the plan hash; t135 touched the line for `LAWS_SHA`) | AC9c: the join takes another plan |
| `40d44762`, `1ff1ca25`, `696a6025` | `tests/lib/laws.py:213/218/223` delete `return 0` after `--twins`, `--cases`, `--notes` | equivalent: the final loop prints nothing for these modes and returns 0 (run: same output, same exit). Human-signed rows in `docs/cascade/05b-t135-law-twin-breadth-mutants.md` |
| `57fc3ed7` | `tests/dsharp_strength.sh:96` `\|\| true` → `&& true` inside `done < <(…)` | equivalent: bash never reads a process substitution's status. Signed row, same file |

EXECUTE 2 starts from `t135-build-1`; the build does not change. `docs/cascade/05b-t135-law-twin-breadth-mutants.md`
is GENERATE's file (human-signed), not EXECUTE's.

## Out of Scope

- Running a generator or a fuzzer in the pack; checking that `cases:` matches the test.
- Changing a law, a law shard or a `tests/inv/` file (D1 keeps its one twin).
- Repairing t56's fixture (Ask 1).
- `law_harness.py` itself, `nightly_plan.py`, and the other `laws.py` readers that only report (they read `--declared`
  or `d["break"]`, which keep twin 1).

## Evidence limits

- More twins prove the check catches more known bugs. A tier that no one wrote a twin for is still the ceiling.
- `cases:` is the author's claim. The pack reports it; it cannot see how many inputs the test really generates.
- The fixtures use bash twins. A Gradle law with many twins is scored by its own commands (no harness), not tested
  here with Gradle.

## Ask of you

1. t56 is red on main before this slice (AC1 and the all-green AC6: its fixture does not expect this repo's shard
   law D1). Fix it in a later slice, or sign a change to `tests/ac/t56_dsharp_parallel.sh` now? This slice keeps it
   at the same two failures.
   (Critique C1: the brief says t56 stays green; this spec keeps it at its pre-slice state, which needs your word.)
2. The slice changes `.githooks/pre-commit` (Decision 14, critique C7). It refuses no more and no less than the written
   rule: a new `tests/inv/` file is the law's own when one of its commands names it. Without it, a file that twin 2
   names is refused after this slice. Send back if you want the hook kept and twin files left to a signature.

## Answers (human, 2026-12-20)

1. t56: fix it in a later slice. This slice keeps it at its two pre-slice failures.
2. The `.githooks/pre-commit` change (Decision 14): approved.
