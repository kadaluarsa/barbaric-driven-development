# 05b — `t128-gradle-runner-cold`: a cold gradle-runner job shows why it fails, and a download fault does not fail it

Stage 05b, slice `t128-gradle-runner-cold`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t128). Release 3.5.19.

## Summary

t121 split the `gradle-runner` job of `pack-self-check` into 5 matrix jobs, one for each stress script. Since then,
one of the 5 jobs fails on each push, and a different one each time. The scripts send Gradle's output to
`/dev/null`, so the job log does not show why.

| Fact | Evidence |
|---|---|
| Before t121 the job passed | `f571a09`, run 49489529134: one serial job, 23.8 min, success |
| A different job fails each push | `0b25d5b`, run 49553035537: `verdict_cache.sh` FAIL ("the fixture is not 4 GREEN of 6 with the cache off: DSHARP 0/6"), `affected.sh` PASS. `5c17c07`, run 49576430477: `affected.sh` FAIL ("the full run failed", "the affected run failed"), `verdict_cache.sh` PASS |
| The failure is intermittent | `gh run rerun 49576430477 --failed`: attempt 2 of `affected.sh` passed in 1 min |
| A cold Gradle home alone does not cause it | locally, `GRADLE_USER_HOME=<empty dir> bash tests/stress/affected.sh <gradle 9.1.0>` passed, and so did `verdict_cache.sh` |
| The scripts hide the cause | with a fake Gradle whose builds fail, `law_harness.sh`, `affected.sh` and `verdict_cache.sh` print no Gradle line |
| Every script downloads | each fixture gets `junit-jupiter:5.10.2` from `mavenCentral()`; `law_harness.sh` and `verdict_cache.sh` also download the 9.1.0 wrapper distribution |

In the failed `verdict_cache.sh` job, every law run failed for more than 2 minutes, but E2d (which runs no JUnit test)
passed. The most probable cause is a dependency download that fails on some runners for some minutes (for example
a Maven Central rate limit). Before t121 one job downloaded once and the later scripts used its cache. Now 5 cold
jobs download. This is not proven, because the output is hidden. So this slice does two things: it shows Gradle's
output when a script fails, and it removes most downloads and retries the rest before any check runs.

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook.

## Changes from the brief

- The brief asks to "find the cause" before the fix. The cause cannot be found while the output is hidden, and a
  local cold run passes. So this spec makes the output visible (R1, R2) and also adds the two fixes that the brief
  names as examples: a cache (R3) and a warm-up with a retry (R1, R2). The CI evidence (Definition of done) records
  each retry with its first error line, so the next fault shows its cause.

## Decisions

- **Default taken:** the cache is an `actions/cache@v4` step, not a new `run:` step. T121 AC6 requires that the
  `gradle-runner` job has exactly one `run:` step, equal to `tests/fixtures/t121/gradle_runner_block.txt`. A `uses:`
  step keeps T121 green with no change to another slice's test.
- **Default taken:** only the warm-up is retried. A check is never retried, and no verdict comes from a retried run.
  The warm-up only resolves dependencies; it does not compile or test.
- **Default taken:** the waits are 20 s and then 60 s (about 1.5 min in total). `STRESS_WARM_WAIT` changes them.
- **Default taken:** the helper is `tests/stress/common.sh`. `install.sh` does not ship `tests/stress/`, so products
  do not get it, and T69's list of shipped paths does not change.
- `tests/stress/ten_year.sh` is not a `gradle-runner` job and does not change.

## Before vs after

```mermaid
flowchart LR
  A[gradle-runner job, fresh runner] --> B[fixture build: download JUnit and the wrapper]
  B --> |download fault| C[every check fails]
  C --> D[FAIL with no cause: Gradle output went to /dev/null]
  B --> |download works| E[checks run]
```

```mermaid
flowchart LR
  A[gradle-runner job, fresh runner] --> K[actions/cache restores ~/.gradle modules and wrapper]
  K --> B[fixture build]
  B --> W[stress_warm: bddWarm resolves test dependencies]
  W --> |fault| R[WARM retry k/3 with the first error line, wait 20 s or 60 s]
  R --> W
  W --> |3 faults| F[WARM FAIL with Gradle's last 40 lines]
  W --> |pass| E[checks run, Gradle output to STRESS_GLOG]
  E --> |a check fails| G[GRADLE LOG: the last 60 lines]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| Gradle output to a log, shown on a FAIL | the job log shows why a script failed | the log of a failed run is 60 lines longer |
| Cache of `~/.gradle` modules and wrapper | after one green run, a job downloads nothing that the cache has | about 10 s to restore; cache storage on GitHub |
| Warm-up with retries | a short download fault does not fail the job, and the log names it | a job with a fault waits up to 1.5 min more |

## Requirements

### R1. The helper (`tests/stress/common.sh`)

1. `stress_glog_init`: the script calls it after it sets `TMP`. It sets `STRESS_GLOG="$TMP/gradle.log"` and replaces
   the script's EXIT trap. When the script exits with a status that is not 0, the new trap prints one line
   `GRADLE LOG (last 60 of <n> lines)` and then the last 60 lines of `$STRESS_GLOG`, each with two spaces in front. Then
   it removes `$TMP` and keeps the exit status. With exit status 0 it prints nothing.
2. `stress_warm <dir>`: runs `<dir>/gradlew -q --no-configuration-cache --init-script <file> bddWarm` in `<dir>`. The
   init script registers a `bddWarm` task in every project that resolves the project's `testCompileClasspath` and
   `testRuntimeClasspath`. It works with Gradle 8.5 and 9.1.0.
3. Attempts: at most 3. After a failed attempt 1 or 2, print on standard error
   `WARM retry <k>/3 <basename of dir>: <line>`, where `<line>` is the first output line that has `Could not` (with the
   spaces in front removed), else the last output line. Then wait. The waits are the words of `STRESS_WARM_WAIT`
   (default `20 60`).
4. After 3 failed attempts, print on standard error `WARM FAIL <basename of dir>: 3 attempts` and then the last 40
   lines of the last attempt's output, and return 1. When an attempt passes, return 0 and print nothing.
5. Append the output of each attempt to `$STRESS_GLOG` when it is set.
6. It works when the caller has `set -u`.

### R2. The five scripts (`tests/stress/{gradle_runner,law_harness,affected,verdict_cache,gradle_tuning}.sh`)

1. After the line that sets `TMP`, source `tests/stress/common.sh` and call `stress_glog_init`.
2. At the end of `fixture()`, after its files are written and before it returns, call `stress_warm "$d"`. When it
   fails, `fixture()` returns 1, so the script records a FAIL for that fixture. No other Gradle build of the fixture
   runs before the warm-up.
3. Each Gradle, wrapper, `tests/dsharp_strength.sh`, `tests/loop.sh` or `tests/affected.sh` command whose output the
   script does not read appends that output to `$STRESS_GLOG`, not to `/dev/null`. A build whose output goes to its
   own log file (`gradle_runner.sh` `fx-build.log`, `gradle_tuning.sh` `b.log`) also appends that file to
   `$STRESS_GLOG`.
4. No check, assertion or expected verdict changes.

### R3. The cache (`.github/workflows/pack-self-check.yml`)

1. In the `gradle-runner` job, between `actions/checkout@v4` and the run step, add:

   ```yaml
         - uses: actions/cache@v4
           with:
             path: |
               ~/.gradle/caches/modules-2
               ~/.gradle/wrapper/dists
             key: ${{ runner.os }}-stress-gradle-${{ hashFiles('tests/stress/*.sh') }}
             restore-keys: ${{ runner.os }}-stress-gradle-
   ```

2. Do not change the run step. It stays `tests/fixtures/t121/gradle_runner_block.txt` (T121 AC6).

### R4. Release 3.5.19

1. Set `VERSION` and the three manifests to 3.5.19.
2. Add a `## 3.5.19` CHANGELOG entry. It says that the change is to the pack's CI only (`pack-self-check`), and it
   names `tests/stress/common.sh`, `stress_warm`, `GRADLE LOG` and `actions/cache`.
3. `README.md` names the current release and `t128 in 3.5.19`.

## In scope this execute

R1 to R4.

## Definition of done

- `bash tests/ac/t128_gradle_runner_cold.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.
- On real Gradle (8.5 and 9.1.0) on this machine, each of the 5 scripts passes, as before.
- After `LOOP n/n`, EXECUTE commits and pushes `feature/canvas`. The `pack-self-check` run passes, and then two
  reruns of it (`gh run rerun <id>`) pass too: 15 `gradle-runner` job runs with no FAIL. Before the fix, 2 of 11 job
  runs failed; at that rate, 15 green runs by chance has a probability of about 5 %. The hop report names each run,
  each job's time, and each `WARM retry` line in the job logs (its first error line is the evidence of the cause).

## What the user can do when this slice is done

- See in the job log why a `gradle-runner` script failed (`GRADLE LOG`, `WARM FAIL`).
- Get a green `pack-self-check` on PR #46 when Maven Central or the Gradle download has a short fault.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t128_gradle_runner_cold.sh`)

The oracle uses no real Gradle and no network. A fake Gradle 8.5 and 9.1.0 makes a fake wrapper: `--version` works,
`bddWarm` fails twice in each directory and then passes, and every other build fails with a `Could not GET … 429`
line.

- **AC1** `stress_warm`: two failures and a pass give exactly the two `WARM retry` lines and exit 0, with 3
  `bddWarm` calls, an init script that names `bddWarm`, `testCompileClasspath` and `testRuntimeClasspath`, and the
  output in `$STRESS_GLOG`; three failures give `WARM FAIL fx2: 3 attempts`, then the error and `BUILD FAILED`, and
  exit 1; with no `Could not` line the retry line names the last line; the default waits are `20` and `60`;
  `STRESS_WARM_WAIT="5 7"` waits 5 and 7; a pass at once prints nothing, makes 1 call and does not wait.
- **AC2** each of the 5 scripts, on the fake: in each fixture directory, the first build is `bddWarm`, it runs 3
  times, there is a `WARM retry 1/3` line and no `WARM FAIL`.
- **AC3** each of the 5 scripts exits non-zero and prints one `GRADLE LOG` line; the lines after it hold the error
  line and the output of a build that is not the warm-up.
- **AC4** the `gradle-runner` job has one `- uses: actions/cache@v4` step before its run step, with both paths and a
  key on `hashFiles('tests/stress/*.sh')`; its run steps are exactly T121's pinned block; every workflow parses
  (`tests/lib/workflow_yaml.sh`).
- **AC5** release 3.5.19.

Goal `run:` lines: `bash tests/ac/t128_gradle_runner_cold.sh` and `bash tests/mutants.sh`.

On the tree before the fix, every AC fails (`T128 AC FAILED (5)`). On a scratch copy with R1–R4 applied, every AC
passes in about 1 min.

## Out of Scope

A change to what a stress script asserts; `tests/stress/ten_year.sh`; the `control-line` workflow; the `self-check`
job; a change to T121 or T97; prompt-hook changes (D1).

## Evidence limits

- The cause is not proven. The fix removes most downloads (cache) and carries a short fault (retries). A fault that
  lasts more than about 1.5 min, or a cause that is not a download, still fails the job, but then `WARM FAIL` or
  `GRADLE LOG` shows Gradle's error.
- The oracle uses a fake Gradle. The real-Gradle evidence is the local run of the 5 scripts and the 15 job runs on
  GitHub.
- A cache miss (new key) downloads again; the retries cover that run.
