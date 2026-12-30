# Critique — 05b t148-discovery-exempt-rename

critic: claude/claude-opus-5-6

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | The Done-when clause is partly vacuous for `rev_path`. `review-exec` needs a valid `## Execution law discovery` section at that same path, so writing the review replaces most of the moved source. Below git's similarity threshold, the source is then reported as a plain `D`, which already emits `path-deleted` before the fix. The bug shows reliably only in `impact --diff` before the review is written. The brief should ask for that check, not only a `review-exec` block. | `docs/cascade/05b-briefs.md:208-210`, `tests/lib/discovery.py:1230-1239`, `tests/lib/discovery.py:1163-1165` |
| C2 | low | The brief requires `C*` entries into exempt paths to stay skipped, but the diff calls pass only `-M`. Git emits `C*` only when copy detection (`-C`) is on, so this requirement describes a state the code does not reach. Mark it defensive or drop it. | `docs/cascade/05b-briefs.md:207`, `tests/lib/discovery.py:1041-1045` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | medium | The staged path is neither specified nor tested, yet it is the one the pre-commit gate runs. Contract 3 names only worktree and `--head`, and the oracle never calls `--edge`. That mode has its own `git diff --cached` branch and its own hop-state selection, so a regression there would pass the oracle. | `.githooks/pre-commit:83`, `docs/cascade/05b-t148-discovery-exempt-rename.md:112`, `tests/lib/discovery.py:1040-1041`, `tests/lib/discovery.py:1315-1323`, `tests/ac/t148_discovery_exempt_rename.sh:209-217` |
| C4 | medium | The `gen_arts` rule can blame EXECUTE for a rename made during the re-opened GENERATE. If GENERATE renames an old test file to a new `gen_arts` path, `p` equals its `open_snap` copy and `old_p` is already absent at `plan_base`. The new rule still emits `D`, reported as deleted during execution. Contract 2(b) should say whether `old_p` must exist in `open_snap`. AC3 covers only a source that still exists there. | `docs/cascade/05b-t148-discovery-exempt-rename.md:100-102`, `tests/lib/discovery.py:1078`, `tests/lib/discovery.py:1163-1165`, `tests/ac/t148_discovery_exempt_rename.sh:252-260` |
| C5 | medium | AC2 says the `rev_path` rename blocks `review-exec` until dispositioned, and the PASS line says both cases gate it. The `r2b` fixture stops after checking the `path-deleted` row and never runs `review-exec`. | `docs/cascade/05b-t148-discovery-exempt-rename.md:126`, `tests/ac/t148_discovery_exempt_rename.sh:238-247` |
| C6 | medium | The red twin is tied to source layout. It needs the literal loop header `for st, p, old_p in entries:` and a following `out.sort(`, then pastes in a hard-coded copy of the old loop. A correct fix that renames a loop variable or restructures the loop fails the frozen oracle, and the plan does not state this constraint. | `tests/ac/t148_discovery_exempt_rename.sh:298-313`, `docs/cascade/plans/05b-t148-discovery-exempt-rename.md:15-22` |
| C7 | low | Exempt-to-exempt coverage tests only `goal.md` to `.cascade/`. A source-side exemption check that omits `rev_path` or the `.cascade/` prefix would pass, so the plan's claim that the oracle directly covers the conditions is too strong. | `tests/ac/t148_discovery_exempt_rename.sh:280-288`, `docs/cascade/plans/05b-t148-discovery-exempt-rename.md:50-52` |
| C8 | low | Negative `review-exec` checks accept any `FAIL discovery` text, so a stale digest or schema error would satisfy them. They should require `missing disposition` plus the row ID. AC1 also never drops the `new-law-path` disposition alone, although the spec says that row blocks too. | `tests/ac/t148_discovery_exempt_rename.sh:208-217`, `tests/lib/discovery.py:1278`, `docs/cascade/05b-t148-discovery-exempt-rename.md:125` |
| C9 | low | AC5 claims `tests/lib/affected.py` is unchanged, but the oracle compares only `discovery.py` between source and install. Nothing in the oracle checks `affected.py`. | `docs/cascade/05b-t148-discovery-exempt-rename.md:129`, `tests/ac/t148_discovery_exempt_rename.sh:324-326` |
| C10 | low | Contract 2 lists two skip branches but omits the third, the legacy envelope-only hop-field skip. That branch is limited to `M`, so it cannot hide a rename, but the rewrite touches the same loop and no T148 fixture runs without `hop-state.md`. State that it must stay unchanged. | `tests/lib/discovery.py:1073-1077`, `docs/cascade/05b-t148-discovery-exempt-rename.md:98-104`, `tests/ac/t148_discovery_exempt_rename.sh:118` |

## Dispositions

| C# | disposition |
|---|---|
| C1 | fixed BRIEF, SPEC AC2, ORACLE AC2b — made `src/billing.py` large enough (>3KB) that `git diff -M` keeps `R*` similarity even after appending the execution-review JSON block (verified with `assert_git_rename` both before and after writing the review), and required checking `impact --diff` before writing the review. |
| C2 | fixed BRIEF, SPEC Contract 2, PLAN — marked `C*` copy entries as defensive since `git diff -M` only detects renames (`R*`). |
| C3 | fixed BRIEF, SPEC Contract 3 & AC1, ORACLE AC1 — added explicit staged pre-commit testing (`review-exec --edge` over `git diff --cached` with staged `hop-state.md` accept edge) alongside worktree and `--head` modes. |
| C4 | fixed BRIEF, SPEC Contract 2(b) & AC3, PLAN, ORACLE AC3 — scoped the `gen_arts` rename preservation to `old_p in open_snap.files` so EXECUTE renames are caught while GENERATE-phase moves (`AC3b`) are not misattributed to EXECUTE. |
| C5 | fixed SPEC AC2, ORACLE AC2b — added full `review-exec` fail-then-pass checks to `r2b` while verifying `git -M` still detects `R*` after writing the review. |
| C6 | fixed ORACLE AC5 — replaced regex matching of the loop text with layout-independent Python `ast` location of `def _changed_entries` so any valid implementation structure passes the red twin. |
| C7 | fixed BRIEF, SPEC AC4, PLAN, ORACLE AC4 — expanded exempt-to-exempt rename tests to cover all three source exempt classes (`EXEC_EXEMPT` `goal.md`, `EXEC_EXEMPT_PREFIX` `.cascade/pre.txt`, and `rev_path` `05b-exren-execution-review.md`). |
| C8 | fixed SPEC Contract 3 & AC1–AC3, ORACLE AC1–AC3 — tightened negative `review-exec` checks to assert `missing disposition` plus the exact omitted row ID, and added an AC1 negative case dropping only `new-law-path` (`D1`). |
| C9 | fixed SPEC AC5, ORACLE AC5 — updated AC5 to run `bash tests/affected.sh` on the source tree and match the spec claim exactly. |
| C10 | fixed SPEC Contract 2, PLAN — explicitly stated that the legacy envelope-only hop-field skip branch (`STATE not in target_snap.files and p == ENVELOPE and st == "M"`) remains unchanged. |
