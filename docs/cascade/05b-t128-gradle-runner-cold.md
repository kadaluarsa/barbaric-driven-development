# 05b — `t128-gradle-runner-cold`: a cold gradle-runner job shows why it fails, and a download fault does not fail it

Stage 05b, slice `t128-gradle-runner-cold`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t128). Release 3.5.19.

## Summary

t121 split the `gradle-runner` job of `pack-self-check` into 5 matrix jobs, one for each stress script. Since then, 2
of 16 job runs failed, each time a different script. The scripts send Gradle's output to `/dev/null` or to a temp
file, so the job log does not show why. PR #46 is green now, but only after a rerun of the failed job.

| Fact | Evidence |
|---|---|
| Before t121 the job passed | `f571a09`, run 49489529134: one serial job, 23.8 min, success |
| 2 of 16 job runs failed since t121 | run 49553035537 (`0b25d5b`): `verdict_cache.sh` FAIL ("the fixture is not 4 GREEN of 6 with the cache off: DSHARP 0/6"). Run 49576430477 (`5c17c07`), attempt 1: `affected.sh` FAIL ("the full run failed", "the affected run failed"). Every other job run passed, also all 5 of run 49580276892 (`9a24e97`) |
| The failure is intermittent | `gh run rerun 49576430477 --failed`: attempt 2 of `affected.sh` passed in 1 min |
| The fault lasted minutes | in run 49553035537 every score of `verdict_cache.sh` failed from 13:38 to 13:43, also E2c's new fixture; E2d, which runs no JUnit test, passed |
| A cold Gradle home alone does not cause it | locally, `GRADLE_USER_HOME=<empty dir> bash tests/stress/affected.sh <gradle 9.1.0>` passed, and so did `verdict_cache.sh` |
| The scripts hide the cause | with a fake Gradle whose builds fail, `law_harness.sh`, `affected.sh` and `verdict_cache.sh` print no Gradle line; the checks run inside `tests/dsharp_strength.sh`, which keeps Gradle's output in its own temp files (`tests/dsharp_strength.sh:117`) |
| Every script downloads | each fixture gets `junit-jupiter:5.10.2` from `mavenCentral()`; `law_harness.sh` and `verdict_cache.sh` also download the 9.1.0 wrapper distribution |

The most probable cause is a dependency download that fails on some runners for some minutes (for example a Maven
Central rate limit). Before t121 one job downloaded once, and the later scripts used its files. Now 5 cold jobs
download. This is not proven, because the output is hidden. So this slice does two things: it shows Gradle's output
when a script fails, and it removes most downloads (a cache per job) and retries the rest before any check runs.

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook.

## Changes from the brief

- The brief says "one of them fails on each push" and "`pack-self-check` on PR #46 stays red". The runs show 2
  failures in 16 job runs, and PR #46 is green after a rerun (critique C1). The problem stays: a red job blocks a push
  until a human reruns it, and the log does not say why.
- The brief asks to "find the cause" before the fix. The cause cannot be found while the output is hidden, and a
  local cold run passes. So this spec makes the output visible (R1, R2) and also adds the two fixes that the brief
  names as examples: a cache (R3) and a warm-up with retries (R1, R2). Each retry line names Gradle's error, so the
  next fault shows its cause.
- The brief asks for "the last 40 lines of that Gradle output" of a failed fixture run. Most checks run inside
  `tests/dsharp_strength.sh` or `tests/loop.sh`, which keep that output in their own temp files. So a log wrapper on
  each fixture's `gradlew` copies every Gradle run to one log, and the script prints the last 60 lines of that log
  when it fails (`GRADLE LOG`). A failed warm-up prints its own last 40 lines (`WARM FAIL`). (Critique C3.)
- The brief's done-when has "two pushes in a row" green. At 2 failures in 16 job runs, 10 job runs are all green by
  chance with p ≈ 0.26 (critique C2). This spec asks for one push and two reruns (15 job runs, p ≈ 0.13 by chance),
  and it does not use them as the proof. The proof is the frozen oracle, the local cold run on real Gradle, and the
  `WARM` lines in the CI logs (Definition of done).

## Decisions

- **Default taken:** the cache is an `actions/cache@v4` step, not a new `run:` step. T121 AC6 requires that the
  `gradle-runner` job has exactly one `run:` step, equal to `tests/fixtures/t121/gradle_runner_block.txt`. A `uses:`
  step keeps T121 green with no change to another slice's test.
- **Default taken:** one cache for each matrix job (`strategy.job-index` in the key). With one shared key, only the
  first job to finish saves the cache (`affected.sh`, Gradle 9.1.0 only, no wrapper distribution), and Gradle 8.5
  cannot use Gradle 9.1.0's metadata. So the other jobs would still download (critique C4).
- **Default taken:** only the warm-up is retried. A check is never retried, and no verdict comes from a retried run.
  The warm-up only resolves the fixture's test dependencies; it does not compile or test.
- **Default taken:** 4 attempts, with waits of 30, 90 and 180 s (5 min in total). The fault in run 49553035537 lasted
  at least 5 min (critique C6). `STRESS_WARM_WAIT` changes the waits. After a `WARM FAIL`, the same script skips its
  later warm-ups, so a long fault costs 5 min once, not once for each fixture.
- **Default taken:** a retry line names the last `Could not` line of the attempt. On real Gradle the first one is the
  generic "Could not resolve all files for configuration …", and the last one is the cause (critique C7).
- **Default taken:** the change to each script is three new lines, plus the fixture() call in `gradle_runner.sh` and
  `gradle_tuning.sh`, which ignore fixture()'s status today (critique C9). No other line of a script changes, so each
  changed line is one that the oracle can see fail.
- **Default taken:** the helper is `tests/stress/common.sh`. `install.sh` does not ship `tests/stress/`, so products
  do not get it, and T69's list of shipped paths does not change.
- `tests/stress/ten_year.sh` is not a `gradle-runner` job and does not change.

## Before vs after

```mermaid
flowchart LR
  A[gradle-runner job, fresh runner] --> B[fixture build: download JUnit and the wrapper]
  B --> |download fault| C[every check fails]
  C --> D[FAIL with no cause: Gradle output in /dev/null or in temp files]
  B --> |download works| E[checks run]
```

```mermaid
flowchart LR
  A[gradle-runner job, fresh runner] --> K[actions/cache restores this job's ~/.gradle modules and wrapper]
  K --> B[fixture: gradlew copies each run to STRESS_GLOG]
  B --> W[stress_warm: bddWarm resolves the test dependencies]
  W --> |fault| R[WARM retry k/4 with the last Could not line, wait 30, 90 or 180 s]
  R --> W
  W --> |4 faults| F[WARM FAIL with Gradle's last 40 lines; later warm-ups skipped]
  W --> |pass| E[checks run]
  E --> |a check fails| G[GRADLE LOG: the last 60 lines of every Gradle run]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| Each `gradlew` run copied to a log, shown on a FAIL | the job log shows Gradle's error, also for a check inside `tests/dsharp_strength.sh` | a failed run's log is 60 lines longer; two `tee` processes for each Gradle run |
| One cache of `~/.gradle` modules and wrapper for each job | after one green run, a job downloads only what changed | about 10 s to restore; 5 cache entries on GitHub |
| Warm-up with retries | a fault of up to 5 min does not fail the job, and the log names it | a job with a fault waits up to 5 min more (the slowest job is 8.1 min today) |

## Requirements

### R1. The helper (`tests/stress/common.sh`)

1. `stress_glog_init`: the script calls it after it sets `TMP`. It sets `STRESS_GLOG="$TMP/gradle.log"` and replaces
   the script's EXIT trap (today each one only removes `$TMP`). When the script exits with a status that is not 0,
   the new trap prints one line `GRADLE LOG (last 60 of <n> lines)` and then the last 60 lines of `$STRESS_GLOG`,
   each with two spaces in front. Then it removes `$TMP` and keeps the exit status. With exit status 0 it prints
   nothing.
2. `stress_log_gradlew <dir>`: renames `<dir>/gradlew.real` (when it is there) or else `<dir>/gradlew` to
   `<dir>/.gradlew.t128`, and writes in its place a bash script that runs `.gradlew.t128` (found beside itself) with
   the same arguments. That script appends the run's stdout and stderr to the log that `$STRESS_GLOG` named when the
   wrapper was written. The caller gets the same stdout, the same stderr and the same exit status. The script ends
   only after the copies are written (a pipeline, not a process substitution), so a caller that reads its output file
   next reads all of it.
3. `stress_warm <dir>`: runs `<dir>/gradlew -q --no-configuration-cache --init-script <file> bddWarm` in `<dir>`. The
   init script registers a `bddWarm` task in every project that resolves the project's `testCompileClasspath` and
   `testRuntimeClasspath`. It works with Gradle 8.5 and 9.1.0. The init script is in a new temp directory under
   `${TMPDIR:-/tmp}`, which `stress_warm` removes before it returns.
4. Attempts: at most 4. After a failed attempt 1, 2 or 3, print on standard error
   `WARM retry <k>/4 <basename of dir>: <line>`, where `<line>` is the last output line that has `Could not`, with
   the spaces and `>` marks in front removed, else the last output line. Then wait. The waits are the words of
   `STRESS_WARM_WAIT` (default `30 90 180`).
5. After 4 failed attempts, print on standard error `WARM FAIL <basename of dir>: 4 attempts` and then the last 40
   lines of the last attempt's output, each with two spaces in front, and return 1. When an attempt passes, return 0
   and print nothing.
6. After a `WARM FAIL`, each later `stress_warm` of the same script prints
   `WARM FAIL <basename of dir>: skipped after an earlier WARM FAIL` and returns 1 with no Gradle run. This also works
   when fixture() runs in a subshell (`$(fixture …)`): a marker file `$STRESS_GLOG.warmdead` records the `WARM FAIL`.
7. Append the output of each attempt to `$STRESS_GLOG` when it is set.
8. It works when the caller has `set -u`.

### R2. The five scripts (`tests/stress/{gradle_runner,law_harness,affected,verdict_cache,gradle_tuning}.sh`)

1. After the line that sets `TMP`, add `source "$ROOT/tests/stress/common.sh"; stress_glog_init`.
2. In `fixture()`, before the line that makes the fixture's first git commit, add `stress_log_gradlew "$d"`. The
   wrapper is in that commit, so the fixture's tree stays clean.
3. In `fixture()`, after that commit line and before the function returns, add `stress_warm "$d" || return 1`. No
   other Gradle build of the fixture runs before it.
4. `gradle_runner.sh` and `gradle_tuning.sh` read fixture()'s status: when it is not 0, record a FAIL for that Gradle
   (`AC7[<gradle>]`, `T69[<gradle>]`) and skip to the next Gradle. `law_harness.sh`, `affected.sh` and
   `verdict_cache.sh` already record a FAIL and stop or skip on a failed fixture.
5. No other line changes. No check, assertion or expected verdict changes.

### R3. The cache (`.github/workflows/pack-self-check.yml`)

1. In the `gradle-runner` job, between `actions/checkout@v4` and the run step, add:

   ```yaml
         - uses: actions/cache@v4
           with:
             path: |
               ~/.gradle/caches/modules-2
               ~/.gradle/wrapper/dists
             key: ${{ runner.os }}-stress-gradle-${{ strategy.job-index }}-${{ hashFiles('tests/stress/*.sh') }}
             restore-keys: ${{ runner.os }}-stress-gradle-${{ strategy.job-index }}-
   ```

2. Do not change the run step. It stays `tests/fixtures/t121/gradle_runner_block.txt` (T121 AC6).

### R4. Release 3.5.19

1. Set `VERSION` and the three manifests to 3.5.19.
2. Add a `## 3.5.19` CHANGELOG entry. It says that the change is to the pack's CI only (`pack-self-check`), and it
   names `tests/stress/common.sh`, `stress_warm`, `GRADLE LOG` and `actions/cache`.
3. `README.md` names the current release and `t128 in 3.5.19`.

### Files this slice changes

`tests/stress/common.sh` (new), `tests/stress/gradle_runner.sh`, `tests/stress/law_harness.sh`,
`tests/stress/affected.sh`, `tests/stress/verdict_cache.sh`, `tests/stress/gradle_tuning.sh`,
`.github/workflows/pack-self-check.yml`, `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `CHANGELOG.md`, `README.md`, `goal.md`, and this slice's docs in `docs/cascade/`.

## In scope this execute

R1 to R4.

## Definition of done

- `bash tests/ac/t128_gradle_runner_cold.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.
- On this machine, each of the 5 scripts passes on real Gradle 8.5 and 9.1.0, each with its own empty
  `GRADLE_USER_HOME` (as on a fresh runner, with the network). This is the test of the real init script and of the
  log wrapper on real Gradle (critique C10).
- After `LOOP n/n`, EXECUTE commits and pushes `feature/canvas`. The `pack-self-check` run passes, and then two reruns
  of it (`gh run rerun <id>`) pass too: 15 `gradle-runner` job runs with no FAIL. The first run starts with no cache
  (new key), so its warm-ups download. The hop report names each run, each job's time, the cache hits, and each
  `WARM` line in the job logs. At the old failure rate, 15 green job runs happen by chance with p ≈ 0.13, so these
  runs support the fix but do not prove it (critique C2, C8).

## What the user can do when this slice is done

- See in the job log why a `gradle-runner` script failed: `WARM retry`, `WARM FAIL` and `GRADLE LOG` show Gradle's
  error, also for a check that ran inside `tests/dsharp_strength.sh` or `tests/loop.sh`.
- Get a green `pack-self-check` on PR #46 when Maven Central or the Gradle download has a fault of up to 5 min.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t128_gradle_runner_cold.sh`)

The oracle uses no real Gradle and no network. A fake Gradle 8.5 and 9.1.0 makes a fake wrapper: `--version` works,
`bddWarm` fails `$T128_FAILS` times in each directory and then passes, and every other build fails. A failure prints
Gradle's real shape: the generic `Could not resolve all files …` line first, the `Could not GET … 429` cause last.

- **AC1** `tests/stress/common.sh`. `stress_warm`: two failures and a pass give exactly two
  `WARM retry k/4 fx: <the 429 line>` lines and exit 0, with 3 `bddWarm` calls, `--init-script`, an init script that
  names `bddWarm`, `testCompileClasspath` and `testRuntimeClasspath`, the output in `$STRESS_GLOG`, and an empty
  `TMPDIR` after; four failures give 3 retry lines, `WARM FAIL fx2: 4 attempts`, then the error and `BUILD FAILED`,
  exit 1, 4 calls and an empty `TMPDIR`; the next `stress_warm` prints
  `WARM FAIL fx2b: skipped after an earlier WARM FAIL`, exits 1 and runs nothing; with no `Could not` line the retry
  line names the last line; the default waits are 30, 90 and 180; `STRESS_WARM_WAIT="5 7 9"` waits 5, 7 and 9; a pass
  at once prints nothing, makes 1 call and does not wait. `stress_glog_init`: exit 0 prints nothing; exit 3 prints
  exactly `GRADLE LOG (last 60 of 1 lines)` and the line, and keeps status 3; both remove `TMP`.
  `stress_log_gradlew`: a wrapped `gradlew` gives the caller the same stdout, stderr and status 5, and the log holds
  both lines.
- **AC2** each of the 5 scripts, on the fake. With 2 warm-up failures: in each fixture directory the first build is
  `bddWarm`, it runs 3 times, there is a `WARM retry 1/4` line and no `WARM FAIL`. With warm-ups that always fail:
  a `WARM FAIL` line, a `FAIL` line, exit not 0, exactly 4 `bddWarm` builds (later warm-ups skipped), and no other
  build.
- **AC3** each of the 5 scripts, with 2 warm-up failures, exits non-zero and prints one `GRADLE LOG` line; the lines
  after it hold the 429 line and the output of the script's last build (also when that build ran inside
  `tests/dsharp_strength.sh` or `tests/loop.sh`, or wrote to its own log file).
- **AC4** the `gradle-runner` job has one `- uses: actions/cache@v4` step before its run step, with both paths, a key
  with `${{ strategy.job-index }}` and `hashFiles('tests/stress/*.sh')`, and restore-keys with the job index and no
  hash; its run steps are exactly T121's pinned block; every workflow parses (`tests/lib/workflow_yaml.sh`).
- **AC5** release 3.5.19.

Goal `run:` lines: `bash tests/ac/t128_gradle_runner_cold.sh` and `bash tests/mutants.sh`.

On the tree before the fix, every AC fails (`T128 AC FAILED (5)`). On a scratch copy with R1–R4 applied, every AC
passes.

GENERATE also ran the 5 scripts of that scratch copy on real Gradle 8.5 and 9.1.0 on this machine, each with its own
empty `GRADLE_USER_HOME` (the Definition of done's local cold run). Each one passed, with no `WARM` line and no
`GRADLE LOG`: `affected.sh` 35 s (1 PASS), `verdict_cache.sh` 102 s (4 PASS), `law_harness.sh` 301 s (8 PASS),
`gradle_runner.sh` 423 s (10 PASS), `gradle_tuning.sh` 484 s (6 PASS). So the init script resolves the fixtures'
dependencies on both versions, and the log wrapper changes no verdict and no timing check.

## Out of Scope

A change to what a stress script asserts; `tests/stress/ten_year.sh`; `tests/dsharp_strength.sh`, `tests/loop.sh`
and the other shipped scripts; the `control-line` workflow; the `self-check` job; a change to T121 or T97;
prompt-hook changes (D1).

## Evidence limits

- The cause is not proven. The fix removes most downloads (cache) and carries a fault of up to 5 min (retries). A
  longer fault, or a cause that is not a download, still fails the job, but then `WARM FAIL` or `GRADLE LOG` shows
  Gradle's error.
- The oracle uses a fake Gradle. The real-Gradle evidence is the local cold run of the 5 scripts and the job runs on
  GitHub. A local run cannot make Maven Central fail, so the retry path runs on real Gradle only if CI meets a fault.
- 15 green job runs are weak evidence at the old rate (p ≈ 0.13 by chance).
- A cache miss (a new key, after a change to `tests/stress/*.sh`) downloads again; the retries cover that run.
