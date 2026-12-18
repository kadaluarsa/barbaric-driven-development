# 05b Critique — `t132-regress-dup-mutants`

Independent spec critic (fresh read-only subagent, 2026-12-18). Rows below are the critic's words, verbatim.

## Brief
| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | The spec drops one of the brief's done-when checks. The brief says "t109 and t110 acceptance suites stay green", but the Definition of done lists only t81, t121 and t109. The t110 AC is missing. Otherwise the problem is real (in the t130 goal, `bash tests/mutants.sh` comes before `bash tests/regress.sh # standing`, and regress.md has the same line). I found no conflict with any locked decision or D# law. | `docs/cascade/05b-briefs.md:157` vs `docs/cascade/05b-t132-regress-dup-mutants.md:108-109`; `docs/cascade/regress.md:103` (`REGRESS: bash tests/ac/t110_lesson_escalation.sh`) |
| C2 | low | The brief's done-when asks for "a fixture goal with `bash tests/mutants.sh` and a regress file with the same line". The oracle only uses the `bash c.sh a` stand-in. Nothing checks that the real goal line and the real REGRESS line compare equal after their different parsing. loop.sh only strips leading and trailing space, while regress_lines.py collapses inner spaces. The two real lines match today, so the risk is low, but the brief's literal check is not done. | `tests/loop.sh:75` (sed strip only) vs `tests/lib/regress_lines.py:38-39` (`" ".join(line.split())`); `tests/ac/t132_regress_dup_mutants.sh:48` |

## Spec
| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | medium | R1 is likely to leave mutants survivors. R1 says to export the variables "after `unset CASCADE_GATE_HOP CASCADE_GATE_ROOT`" and to append to `passed` "after … prints `PASS`". The natural place for both is an existing compound line (loop.sh:325 and :331). An edited line counts as "added", and mutants.py mutates the first `&&` / `==` it finds on that line. On those lines that is the old `unset CASCADE_GATE_*` link and the old `[[ "$zt" == uninspected* ]] &&` test. No t132 fixture can see either change: the fixtures unset CASCADE_GATE_* and have no Gradle line, so uninsp_note never prints. The plan should require both changes on new lines of their own. | `tests/lib/mutants.py` (`re.search(pat, mask)`, first match per op); `tests/loop.sh:325`, `tests/loop.sh:331`; `tests/ac/t132_regress_dup_mutants.sh:20` |
| C4 | medium | The oracle does not pin Decision 1's "also when the list is empty". In AC4 the goal line `bash c.sh g` passes before regress runs, so `passed` is never empty there. An implementation such as `[[ -n "$passed" ]] && export BDD_LOOP_PASSED=…` passes every AC, yet lets an inherited `BDD_LOOP_PASSED` / `BDD_LOOP_ROOT` reach a regress line that comes first in the goal. AC6 has regress first but sets no inherited variables. | `tests/ac/t132_regress_dup_mutants.sh:80-83` (AC4 goal `bash c.sh g` then regress), `:92` (AC6, no inherited env) |
| C5 | medium | Decision 2 is untested: a cached PASS (t101), a Gradle-runner PASS (t62) and a `none*` "ran no tests" exit 0 must not enter the list. The oracle turns the cache and the runner off. So an append placed in the cache-hit branch, in the proven branch, or before `case "$zt"` passes all ACs. Decision 2's own rationale says "each one needs a test". | `tests/ac/t132_regress_dup_mutants.sh:25` (`BDD_LOOP_RUNNER=shell BDD_LOOP_CACHE=off`); `tests/loop.sh:305-307`, `:312-316`, `:329-330` |
| C6 | low | Decision 7 lets a work-mode regress run skip lines because of inherited variables, and that reaches evidence producers outside the loop. `scorecard.py --full` runs `bash tests/regress.sh` in work mode with the caller's environment, so run as a goal line it reports `regression: pass` for lines it skipped. The DoD line `bash tests/regress.sh` behaves the same in a shell that has the variables set. This weakens a pass signal that I18 asks to keep whole. The spec does not name these callers. | `tests/lib/scorecard.py:154` (`run(root, "bash", rg, …)`); spec Decision 7 |
| C7 | low | R2 says to "Update the header comment (usage)", but `--help` prints a fixed range, lines 2-17. New header lines will be cut off or move the range, and the plan does not mention it. | `tests/regress.sh:35` (`sed -n '2,17p'`) |
| C8 | low | R2 does not say what a work-mode `--shard` run does with an in-goal skip. Either it is skipped silently, or it is written to the receipt with `mark SKIP`. If it is written, `--join` rejects the receipt, because join accepts a SKIP only on a `# gate-only` line under `--ci`. "Shards' joins" is listed as out of scope, but the behaviour of the code R2 adds is left undefined. | `tests/regress.sh:14-15`, `:83`, `:96` |
| C9 | low | Decision 5 says "The goal's own PASS is the evidence, in the same loop receipt". The receipt holds only hop, stage and fingerprint. The PASS line exists only in the loop's stdout, which no gate keeps. | `tests/loop.sh:398` (`printf '%s %s %s\n' "$hop" "$stage" "$fp" > …/loop-receipt`) |
| C10 | low | The oracle behaves as claimed. Run on the pre-slice tree, AC1, the work-mode part of AC3 and AC9 fail, and AC2, AC4-AC8 and the first two parts of AC3 pass. The fixtures prove which lines run, and the spec's own evidence limits admit they prove no time saving. Still, no AC checks the t78 summary shape after the change: R2 changes line 115, and t78 matches the exact string `REGRESS 1/2 (1 gate-only, not run here)`. That suite is not in the DoD's "pass unchanged" list; it is covered only through `bash tests/regress.sh`. | `bash tests/ac/t132_regress_dup_mutants.sh` (run, 10 s); `tests/ac/t78_carry_out.sh:311`; `tests/regress.sh:115` |

## Dispositions

| C# | disposition |
|---|---|
| C1 | fixed — Definition of done adds `bash tests/ac/t110_lesson_escalation.sh` |
| C2 | fixed — Decision 4: both sides collapse spaces; AC10 checks a two-space goal line, and that this repo's regress.md holds `REGRESS: bash tests/mutants.sh` |
| C3 | fixed — R1 puts the export and the append on new lines of their own and forbids editing the existing lines |
| C4 | fixed — AC4 also runs with the regress line first in the goal (empty list) and inherited variables |
| C5 | rejected — the cache and runner paths need Gradle or signed cache paths that a fast fixture does not have; Decision 2 names the single place of the append (the alone `*)` PASS branch), every other path fails safe (the line still runs in regress), and the diff review checks the place |
| C6 | fixed — Decision 7 names `tests/lib/scorecard.py:154` and the DoD line, and why they are not gates |
| C7 | fixed — R2 changes the `--help` range at `tests/regress.sh:35` |
| C8 | fixed — Decision 8 and R2: a `--shard` run never skips; AC3 checks a work-mode `--shard 1/1` |
| C9 | fixed — Decision 5 now says the evidence is the goal line's PASS in the same pass and the receipt fingerprints the tree; it lists no lines |
| C10 | fixed — Decision 5 and R2: the summary text is unchanged with no in-goal skip; DoD adds `bash tests/ac/t78_carry_out.sh` |
