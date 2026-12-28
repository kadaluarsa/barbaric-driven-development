# Selective validation

**Proposed series for review · 2026-12-28 · baseline 6a0e658**

The five [05b briefs](05b-briefs.md) below are ordered inputs to GENERATE. Each slice needs its own reviewed
spec, plan and frozen oracle. This document grants no approval, creates no law and starts no hop.
All new paths, commands and field names below are proposals. GENERATE can change them.

## Outcome

A small, isolated slice gets its verdict in less time. The validation cost of a slice follows the scope of its
diff, and not the size of the repository. Full validation stays mandatory before merge. BDD measures the
accuracy of its own selection before a human lets that selection decide an edge.

| Order | Slice | What becomes possible |
|---|---|---|
| 1 | [t149](#t149) | See the time and the result of each check |
| 2 | [t150](#t150) | Predict which checks a diff can break, with a reason for each |
| 3 | [t151](#t151) | Compare each prediction with a full run and record each miss |
| 4 | [t152](#t152) | Force a full run when the scope is not proven |
| 5 | [t153](#t153) | Accept a slice on selected checks, after a human signs |

The signed queue runs t146 and t147 between t152 and t153. The time between them collects more evidence.
From t149 to t152, each required check still runs. Only t153 can remove a check from an edge.

## Evidence and its limits

The pilot replayed one slice, t142. A copy of the pilot is in `~/bdd-shadow-pilot`.

| Policy | Checks selected | Recorded failures covered |
|---|---:|---:|
| Full | 76 of 76 | 7 of 7 |
| File names in the check block | 32 of 76 | 5 of 7 (missed T68, T69) |
| File names, also in the acceptance scripts that the block calls | 42 of 76 | 7 of 7 |
| Conservative: a shared file selects everything | 76 of 76 | 7 of 7 |

- The full t142 loop took 2,022 s. `tests/enforcement.sh` used approximately 1,678 s of it. The mutation run
  used approximately 294 s. These values come from log write times.
- The second name-match policy found T68 and T69 by coincidence. The text match was not related to the cause.
- A count of checks does not give a time saving. No time for each check exists today.
- The conservative policy gave no reduction for t142, because t142 changed shared files. Slices of this pack often
  change hooks and `tests/lib/`. The benefit can be small here and larger in a product repository.
- 13 of 49 slices recorded an enforcement failure. Failures are the only data that can show a miss, and they
  are not frequent.

## Rules for all five slices

1. **Unknown means full.** A missing map, an unreadable input, a crash or a timeout selects every check.
   `tests/lib/affected.py` already obeys this rule for laws.
2. **An agent can add checks. An agent cannot remove checks.** Only mechanical evidence can exclude a check.
3. **A check that did not run is never a pass.** Print it as its own state, as `tests/loop.sh` does for
   `not affected`.
4. **No environment variable, flag or local file can make a real hop narrower.**
5. **The merge gate, CI and the nightly job stay full.** No slice in this series changes them.
6. **No law changes.** Affected-law selection (t66) keeps its results. Do not add text to the prompt hook (D1).
7. **Telemetry is not a gate.** A telemetry failure does not change a verdict.

## t149

### Runtime telemetry for each validator

**Problem.** `.cascade/loop-history` holds one line for each loop pass. It has the score but no time for each
validator. `tests/enforcement.sh` is one validator with 76 checks, and it uses most of the loop time.

**Scope.** Record one row for each goal validator and one row for each enforcement check. Each row holds the run ID,
the commit, the worktree fingerprint, the slice, the check ID, the result, the wall time and the run mode. Record
cache hits and Gradle builds that prove more than one line as different modes, because their times are not comparable.
Write to a local, gitignored file under `.cascade/` with a size limit. Add a read-only report that sorts checks by
median time and shows the sample count.

**Constraints.** The verdict lines, the exit codes and the order of `tests/loop.sh` and `tests/enforcement.sh` stay
the same. Do not record command output or environment values. Mark an interrupted run as incomplete. Setup time that
belongs to no check gets its own row, so that the sum agrees with the total.

**Acceptance** — A fixture with one slow check and one fast check shows the correct order. A failed check keeps its
time and its result. An interrupted run is visible as incomplete. An unwritable `.cascade/` leaves the verdict
the same. The sum of the rows agrees with the wall time of the run within a stated tolerance.

## t150

### Dependency-aware test selection

**Problem.** `tests/affected.sh` selects laws only. No tool answers the same question for enforcement checks and
regression lines.

**Scope.** Add a read-only command that reads the hop diff and prints each enforcement check and each `REGRESS:` line
as `selected`, `excluded` or `unknown`, with a reason and a source location. Reuse the hop base from `affected.py`
and the interaction rows from t144 and t145. Follow the scripts that a check calls, and the files that those scripts
load or copy. Give each reason a type: changed check, direct dependency, indirect dependency or text match.

**Constraints.** The command runs no checks. A text match can select a check but does not prove a dependency.
A check with no complete dependency record is `unknown`, and `unknown` counts as selected. Include deleted and
renamed files. The checks share one script, so GENERATE must find out if one check uses state from an earlier check.
Record each such link as a dependency. Do not split `tests/enforcement.sh` in this slice.

**Acceptance** — The t142 replay selects T68 and T69 for the correct cause, or reports them as `unknown`. A changed
helper selects each check that loads it through a second script. A cycle terminates. A check with a removed
dependency record becomes `unknown`. Two runs on one tree give identical bytes. The output of `tests/affected.sh`
does not change.

## t151

### Shadow validation and missed-failure detection

**Problem.** The accuracy of the selection is not known. One replay is not sufficient evidence.

**Scope.** Before a full run starts, save the t150 prediction with the commit, the worktree fingerprint and the
selector version. After the run, compare the prediction with the results. A **miss** is a check that failed and that
the prediction excluded. Record hits, misses, the excluded time from t149, and the fraction of runs that selected
everything. Add a report with those values for each category of change.

**Constraints.** The full run decides the verdict. Do not write a prediction after the results are known. Reject a
comparison when the tree changed, a result is missing or a check was skipped. A green run gives no information about
misses, so count it separately. Report zero failures as `no evidence`, and never as 100%. Count distinct slices as
well as attempts. Keep failures from seeded faults separate from real failures. A miss stays open until a
person records its cause and a test reproduces it. Keep the accepted evidence in git, because `.cascade/` is local.

**Acceptance** — A fixture with an excluded check that fails records one miss and names the check. An edit between
the prediction and the result makes the comparison invalid. A late prediction is refused. A series of green runs
reports `no evidence`. Repeated attempts in one slice count as one slice. The loop verdict is the same with shadow
mode on, off and broken.

## t152

### Automatic escalation to full validation

**Problem.** A selection is safe only when the system knows the limits of its own evidence.

**Scope.** Add one decision function that returns `targeted` or `full` with all of its reasons. t153 must use this
function. Return `full` for each condition below.

| Condition | Example |
|---|---|
| Shared enforcement files changed | `.githooks/`, `.claude/hooks/`, `tests/lib/`, `tests/loop.sh`, `tests/enforcement.sh` |
| The selector or its dependency records changed | t150 code or data |
| The scope is not proven | An `unknown` row, no hop base, an unmapped file, a shallow clone |
| A law, the envelope, CI or install files changed | `docs/cascade/laws/`, `install.sh`, `.github/` |
| The category has an open miss | From t151 |
| The evidence is old or absent | A different selector version |
| A selected check failed for a reason outside the planned scope | A new failure in an area that the diff does not reach |

**Constraints.** In this slice the decision is advisory, and the full run continues. No flag can change `full` to
`targeted`. A person or an agent can always request `full`. An error in the function returns `full`.

**Acceptance** — One fixture for each condition returns `full` and names the condition. A fixture with two
conditions names both. An isolated change with complete records returns `targeted`. A crash, a timeout and corrupt
evidence each return `full`. A red twin that deletes a condition makes its fixture fail.

## t153

### Selective acceptance

**Problem.** The time saving starts only when an edge can use the selected checks.

**Scope.** Let `tests/loop.sh` run only the selected enforcement checks and regression lines at a slice edge. All of
these conditions must be true: a human signed the category, the t152 decision is `targeted`, and the evidence is
current. Print the selected count, the excluded count and the time saved. The loop receipt records the mode, the
selection digest and the signature that allowed it. Acceptance tests, affected laws, the oracle check, the mutation
gate and the t145 execution review always run.

**Human signature.** The AUTOPILOT list lets an agent build this slice. It does not activate the feature. The slice
ships with selective acceptance **off**. Activation needs a separate human-owned line that names the category, the
evidence digest and an expiry. An agent that writes the line is refused by the git hook and by CI.

**Constraints.** Merge, CI and nightly runs stay full. A failure there that the selection excluded is a miss: it
records evidence and suspends the category automatically. Only a human can activate the category again. Removal of
the signed line restores the full run immediately.

**Acceptance** — With no signature, the loop is identical to the loop before this slice. A forged, expired or
stale signature gives a full run. A signed category with an isolated change runs only the selection. The merge gate
does not accept a targeted receipt as full evidence. An excluded check that fails at merge blocks the merge and
suspends the category.

## Decisions for the human

| # | Question | Recommendation |
|---|---|---|
| 1 | How much evidence does a category need before t153 can activate? | No open miss, and at least 30 failures with no miss. With 0 misses in 30 independent failures, the 95% upper limit of the miss rate is approximately 10%. |
| 2 | Can seeded faults count toward the 30? | Yes, but report them separately and require some real failures. At 13 failing slices in 49, 30 real failing slices need approximately 113 slices. |
| 3 | What result stops the series? | After t151 has data from 10 slices, stop before t153 if most runs select everything or if the median time saved is less than 25%. |
| 4 | Is a faster full run a better first step? | Examine this when t149 has data. If a few checks use most of the time, make them faster or run them in parallel. That keeps full coverage. |

The values 30, 10 and 25% are proposals. No measurement supports them yet.

## Out of scope

- Selection of mutants, a change to a law, a change to a frozen oracle
- A model call that decides which checks to exclude
- A smaller merge gate, CI run or nightly run
- A paid service or a new runtime

## Verification and rollout

Freeze a failing fixture first in the GENERATE hop of each slice. Prove the intended result and a counterexample on
EXECUTE. Test an installed copy as well as the source tree. Run `bash tests/enforcement.sh`, `bash tests/lint.sh` and
`bash tests/inv/D1_context_budget.sh --grow 400`. Roll back a faulty slice through a reviewed revert. Keep the
recorded misses after a rollback.
