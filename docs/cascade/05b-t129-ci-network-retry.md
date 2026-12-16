# 05b — `t129-ci-network-retry`: CI downloads try again, and t101's test dependencies are cached

Stage 05b, slice `t129-ci-network-retry`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t129). Release 3.5.22.

## Summary

Two CI failures on 2026-12-16 came from a download on a fresh GitHub runner, not from the code. Each passed when the
job ran again. This slice makes the downloads try again and puts t101's test dependencies into a Gradle cache before
the regression suite runs. It never tries a check again.

| Fact | Evidence |
|---|---|
| A Gradle download failed with a 504 | `pack-self-check` run 49771266783 at `f8b842c`, job `gradle-runner (CONF_MS=1000 bash tests/stress/gradle_runner.sh …)`: `curl: (22) The requested URL returned error: 504` 11 s into the step, before a test ran; the job passed when it ran again (6.7 min) |
| t101 failed in a regress shard, then passed | `control-line` run 49786044215 at `315bba2`, `regress (3)`: `FAIL  bash tests/ac/t101_goal_verdict_cache.sh` after 9 min (`LOOP 0/3`, its fixture's `./gradlew :core:test` failed on each pass, `T101 AC FAILED (7)`). At `f8b842c` the same line passed in the same shard in 1.5 min, and in 1.2 min when the job ran again |
| The shard's Gradle download was not the cause | the same log: `/home/runner/work/_temp/gradle-9.1.0.zip: OK` |
| t101's fixture gets JUnit from Maven Central | `tests/ac/t101_goal_verdict_cache.sh:70-79`: `repositories { mavenCentral() }`, `junit-jupiter:5.10.2`, `junit-platform-launcher`; its `gradlew` calls the pinned Gradle (`:87`), with the default Gradle home |
| The regress job has no Gradle cache and no warm-up | `.github/workflows/control-line.yml:33-63`; t128 gave a cache and `stress_warm` to `gradle-runner` only (`pack-self-check.yml:62-69`, `tests/stress/common.sh:34-64`) |
| The three Gradle downloads have no retry | `control-line.yml:49`, `pack-self-check.yml:23`, `pack-self-check.yml:75`: `curl -fsSL -o …` |
| Three tests pin those lines word for word | `tests/fixtures/t121/gradle_step.txt:2` (T121 AC6: the regress and self-check steps), `tests/fixtures/t121/gradle_runner_block.txt:4` (T121 AC6 and t128 AC4), `tests/ac/t97_self_check_gate.sh:71` (T97's `GRADLE` list) |
| `install.sh` does not ship `tests/stress/` | `install.sh:97-98` ships `tests/lib` and the top-level `tests/*.sh`; it copies `control-line.yml` as it is (`:81`) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`) or the docs that it reads parts of.

## Changes from the brief

- **Retry lines.** The brief names `WARM retry` and "Gradle's last lines after a failed attempt". `stress_warm`
  (t128) names Gradle's last `Could not` line after each failed attempt, and Gradle's last 40 lines with `WARM FAIL`.
  This slice reuses it as it is.
- **Every shard warms.** `tests/regress.sh` has no command that lists one shard's lines, and a copy of its selection
  (`--gate`, the merge base's dropped lines, the retired lines, the split) could pick the wrong shard. So each of the
  4 shards restores its own cache and warms. With a cache hit this takes some seconds and no download.
- **Two guards (critique C8).** The brief says the warm-up does nothing where t101's test is absent. The steps run
  only where `tests/stress/warm_t101.sh` is (the file that the step runs), and the script prints `WARM SKIP` and
  calls no Gradle when `tests/ac/t101_goal_verdict_cache.sh` is absent or is not a `REGRESS:` line of
  `docs/cascade/regress.md`. `install.sh` ships neither file to a product.
- **Gradle's daemon logs (critique C1).** The brief's line logs alone do not show a Gradle fault in t101: t101 removes
  its fixture and prints only the last 12 lines of each loop run. Gradle's daemon log
  (`~/.gradle/daemon/<version>/daemon-*.out.log`) keeps the full error, so the line-log step uploads it too.
- **The warm-up step is not soft.** See Decisions: `continue-on-error` would turn the `eval` job red.
- **Not in the self-check job.** `tests/barbar.sh gate` runs the suite only after stage 11 READY is signed, and T97
  allows exactly one step besides the gate. The self-check job gets the retrying download (R1), not the warm-up.

## Decisions

- **Human decision (2026-12-16, asked at this GENERATE hop):** the three pinned copies change to the new `curl` line
  (R4). Recorded in the `## Decisions` sections of `docs/cascade/05b-t97-self-check-gate.md` and
  `docs/cascade/05b-t121-ci-speed.md`. Each copy still pins the exact text, so a later change still fails T97, T121
  and t128.
- **Default taken (critique C6):** the `curl` flags are `--retry 5 --retry-all-errors --retry-delay 10
  --connect-timeout 30 --max-time 120`. `--retry-all-errors` also tries again after a 404 or a cut connection, which
  `--retry` alone does not. On GitHub the download and its check take less than 1 s (run 49786044215, `regress (3)`:
  11:42:37.06 to 11:42:37.76), so 120 s per attempt is a wide margin. The worst case for one download is 6 attempts
  of 120 s and 5 waits of 10 s, about 13 min: `gradle-runner` (two downloads) about 26 min of its 45, `regress` about
  13 min plus about 5 min of warm-up waits plus the suite, of its 60. The sha256 check after the download does not
  change, so a wrong file still stops the step.
- **Default taken:** the warm-up is a new script, `tests/stress/warm_t101.sh <gradle>`. When t101 is not in the
  suite, it prints `WARM SKIP …` and exits 0. Else it writes a one-project build (its own `settings.gradle`, and
  t101's plugin, repository and dependency lines), a `gradlew` that calls the given Gradle, and calls `stress_warm`
  (4 attempts, waits 30, 90 and 180 s). Then (critique C4) an offline Gradle run (`--offline`, task `t101Files`)
  must list `junit-jupiter-5.10.2.jar` and a `junit-platform-launcher` jar, so `WARM OK` means that both are in the
  cache, also when the cache was full before. It prints `WARM OK …` and exits 0, or exits 1 after `WARM FAIL` (with
  Gradle's last lines), or 64 with a usage line. It removes its temp folder. It lives in `tests/stress/` with t128's
  helpers, so `install.sh` does not ship it and T69 AC9's list of shipped paths does not change.
- **Default taken (critique C5):** the warm-up step is an ordinary step. A `WARM FAIL` fails the shard at that step,
  before the suite runs, and the step's log shows Gradle's last lines. A soft step is not possible:
  `tests/i17_dune.sh` T3 and T121 AC1 (both in the `eval` job) fail when `control-line.yml` has `continue-on-error`
  (T121 AC1 failed on a scratch build with it), and a `|| …` on the step would get round that human-owned check
  (I18). A `WARM FAIL` comes after 4 attempts and about 5 min of waits, so t101 would very probably fail too. Every
  shard warms, so each one fails at the same step and shows the same cause; the other lines do not run in that push.
- **Default taken:** the cache step keeps `~/.gradle/caches/modules-2` (the `gradlew` of t101's fixture calls the
  pinned Gradle, so no wrapper distribution is needed), key
  `${{ runner.os }}-regress-gradle-${{ matrix.shard }}-${{ hashFiles('tests/stress/warm_t101.sh') }}`, and the
  per-shard prefix as `restore-keys`. One cache per shard, as t128 has one per matrix job, so two shards never save
  the same key.
- **Default taken:** the cache step and the warm-up step have
  `if: ${{ hashFiles('tests/stress/warm_t101.sh') != '' }}`. A product's `control-line.yml` is the pack's (`install.sh`
  copies it), and a product has no `tests/stress/`, so its `regress` job skips both steps.
- **Default taken (critique C1, C6):** the line-log step (`if: ${{ failure() || cancelled() }}`, so a timeout also
  uploads; `actions/upload-artifact@v4`) uploads `.cascade/regress/*.log` and `~/.gradle/daemon/*/daemon-*.out.log`
  as `regress-logs-<shard>` (`include-hidden-files: true`, `if-no-files-found: ignore`, `retention-days: 7`). The
  name does not match the join's `pattern: regress-shard-*`. With the network blocked, a Gradle 9.1.0 build that
  resolves JUnit printed 6 `What went wrong` and `Could not` lines, and its daemon log held the same 6 lines
  (`Could not get resource 'https://repo.maven.apache.org/…/junit-jupiter-5.10.2.pom'`).

## Before vs after

```mermaid
flowchart LR
  subgraph G1[pack-self-check: gradle-runner and self-check]
    A1[fresh runner] --> B1[curl -fsSL: Gradle zip, no retry]
    B1 -- 504 --> X1[job fails; a person runs it again]
  end
  subgraph G2[control-line: regress shard]
    A2[fresh runner] --> B2[curl -fsSL: Gradle zip, no retry] --> C2[suite: t101's fixture gets JUnit from Maven Central inside its checks]
    C2 -- download fault --> X2[t101 FAIL after 9 min; no Gradle error kept]
  end
```

```mermaid
flowchart LR
  subgraph G1[pack-self-check: gradle-runner and self-check]
    A1[fresh runner] --> B1[curl with --retry 5 --retry-all-errors --max-time 120, then the sha256 check]
  end
  subgraph G2[control-line: regress shard]
    A2[fresh runner] --> K[actions/cache: this shard's ~/.gradle/caches/modules-2]
    K --> B2[curl with retries: Gradle zip, then the sha256 check]
    B2 --> W[warm_t101.sh: t101's JUnit, up to 4 attempts, WARM retry k/4; an offline run lists both jars]
    W -- WARM OK or WARM SKIP --> C[suite: t101 finds its dependencies in the cache]
    W -- WARM FAIL --> F[the shard fails at this step, with Gradle's last lines]
    C --> R[receipt regress-shard-N]
    C -- a line fails --> L[regress-logs-N: line logs and Gradle's daemon logs]
    F --> L
    T[a timeout] --> L
  end
  P[a product: no tests/stress/] -. skips K and W .-> C
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| `curl` retries | a short fault at services.gradle.org (a 504, a cut connection) no longer fails a job | a download that keeps failing takes up to about 13 min to fail |
| cache and warm-up in `regress` | t101's checks no longer download; a fault is tried again before the suite; `WARM OK` proves the jars are in the cache | about 2–30 s per shard; 4 small caches; a fault that lasts longer than the 4 attempts fails all 4 shards at the warm-up step, and the other lines do not run in that push; `actions/cache` saves only when the job passes, so a shard with a red line does not store its cache and the next push warms again (with retries); the 5 `gradle-runner` cache keys (`hashFiles('tests/stress/*.sh')`) change once now and at each later edit of `warm_t101.sh` |
| line and daemon logs on a failure or a timeout | the next fault shows each line's whole output and Gradle's own error | an artifact on a failed or timed-out shard only |
| new pins | the pinned text still catches any later change | three accepted tests change (human decision) |

## Requirements

### R1. The three Gradle downloads

1. `control-line.yml` (`regress`), `pack-self-check.yml` (`self-check` and the `fetch()` of `gradle-runner`): the
   `curl` line is `curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 --max-time 120 -o …`.
   The URL, the sha256 line and the rest of each step do not change.

### R2. The warm-up script

1. `tests/stress/warm_t101.sh <gradle-executable>` as in Decisions. Its build has its own `settings.gradle` (with
   `rootProject.name`), so Gradle does not use a settings file from a parent folder, and the same `apply plugin:`,
   `mavenCentral()`, `testImplementation` and `testRuntimeOnly` lines as the fixture in
   `tests/ac/t101_goal_verdict_cache.sh`.
2. It skips (`WARM SKIP`, exit 0, no Gradle call) when `tests/ac/t101_goal_verdict_cache.sh` is absent or no line of
   `docs/cascade/regress.md` starts with `REGRESS: bash tests/ac/t101_goal_verdict_cache.sh` followed by a space or
   the line end.
3. `WARM OK` only after the offline `t101Files` run lists `junit-jupiter-5.10.2.jar` and a
   `junit-platform-launcher-<version>.jar`; else `WARM FAIL` with that run's last lines, exit 1.

### R3. The `regress` job (`control-line.yml`)

1. The steps are, in this order: checkout; the cache step; the pinned Gradle step; the warm-up step
   (`run: bash tests/stress/warm_t101.sh "$BDD_T101_GRADLE"`, nothing more); the suite; the receipt; the line-log
   step (line logs and Gradle's daemon logs, on a failure or a timeout). The cache, the warm-up and the line-log steps are as in Decisions. `control-line.yml` has no
   `continue-on-error`. The shard matrix, the receipt and the `regress-join` job do not change.

### R4. The pins

1. `tests/fixtures/t121/gradle_step.txt`, `tests/fixtures/t121/gradle_runner_block.txt` and the `GRADLE` list of
   `tests/ac/t97_self_check_gate.sh` hold the R1 line in place of the old one. Nothing else in them changes.

### R5. Docs

1. `USAGE.md` §B31: the retrying download (with `--max-time 120`), the cache and warm-up (`WARM retry k/4`,
   `WARM OK` after the offline run, `WARM SKIP`, `WARM FAIL`; a `WARM FAIL` fails the shard at that step), the
   `regress-logs-<shard>` artifact with `~/.gradle/daemon/*/daemon-*.out.log`, that only downloads are tried again,
   and that a product skips the cache and warm-up steps.

### R6. Release 3.5.22

1. `VERSION` and the three manifests: 3.5.22. A `## 3.5.22` CHANGELOG entry that names `--retry-all-errors`,
   `tests/stress/warm_t101.sh`, `WARM SKIP`, `actions/cache`, `regress-logs-`, `~/.gradle/daemon/*/daemon-*.out.log`,
   `gradle_step.txt`, `gradle_runner_block.txt` and `t97_self_check_gate.sh`. `README.md`: the current release and `t129 in 3.5.22`.

## In scope this execute

R1 to R6. EXECUTE changes only these files:
`.github/workflows/control-line.yml`, `.github/workflows/pack-self-check.yml`, `tests/stress/warm_t101.sh` (new),
`tests/fixtures/t121/gradle_step.txt`, `tests/fixtures/t121/gradle_runner_block.txt`,
`tests/ac/t97_self_check_gate.sh`, `USAGE.md`, `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `CHANGELOG.md`, `README.md`, `docs/cascade/goal.md` and `docs/cascade/regress.md`
(`tests/goal.sh reset` carries t127's line). GENERATE wrote the decision into `docs/cascade/05b-t97-self-check-gate.md`
and `docs/cascade/05b-t121-ci-speed.md`, and this slice's spec, critique, oracle and `tests/ac/t129_ci_network_retry.sh`.

## Definition of done

- `bash tests/ac/t129_ci_network_retry.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass. In the suite, T97 (`t97_self_check_gate.sh`), T121, t125
  and t128 pass with the new pins.
- After `LOOP n/n`, EXECUTE commits and pushes `feature/canvas`; `control-line` and `pack-self-check` pass on GitHub,
  and each `regress` shard's warm-up step prints `WARM OK` (the offline run found both jars).
- A green push alone does not prove the t101 fix (critique C2): t101 also passed on a plain re-run. The proof is
  the coverage run below (after the warm-up, t101 downloads nothing), which EXECUTE runs again on its build:
  with an empty `GRADLE_USER_HOME`, `bash tests/stress/warm_t101.sh <gradle>`, a list of the files in
  `caches/modules-2/files-2.1`, `bash tests/ac/t101_goal_verdict_cache.sh <gradle>`, and the list again: the two
  lists are the same.

## What the user can do when this slice is done

- Push without a re-run for a short fault at services.gradle.org or Maven Central.
- Open `regress-logs-<shard>` on a failed or timed-out shard and read each line's whole output and Gradle's own
  error (the daemon logs).

## Acceptance Criteria (Frozen Oracle: `tests/ac/t129_ci_network_retry.sh`)

- **AC1** every `curl` in `.github/workflows/` has `--retry N` and `--retry-all-errors`; there are 3 Gradle
  downloads, each with the R1 flags and followed by its sha256 check; the three pins hold the R1 line and no old
  line; the `regress`, `self-check` and `gradle-runner` jobs each have a run step equal to its pin.
- **AC2** the lines taken from `control-line.yml`, with the URL pointed at a local server, run as the workflow runs
  them (`bash -c "set -euo pipefail; …"`, the real `curl`): the download line gets the file after two 504s, in 3
  requests, and after a cut connection (no answer; only `--retry-all-errors` tries it again), in 2 requests; the
  download line and its sha256 line with a file that is not Gradle's zip fail the step (`FAILED`).
- **AC3** `tests/stress/warm_t101.sh`, copied with `common.sh` and t101's test into a scratch tree with its own
  `docs/cascade/regress.md`, and a stub Gradle (`STRESS_WARM_WAIT="0 0 0"`): its build has its own `settings.gradle`
  with `rootProject.name` and t101's `apply plugin:`, repository and dependency lines; two failures, then a pass:
  `WARM retry 1/4`, `WARM retry 2/4`, Gradle's `Could not` line, `WARM OK`, exit 0, 3 `bddWarm` calls with
  `--init-script`, then 1 `t101Files` call with `--offline`; four failures: `WARM FAIL` with Gradle's last lines,
  exit 1, 4 calls and no `t101Files`; an offline run without `junit-jupiter-5.10.2.jar`: `WARM FAIL`, exit 1; t101
  not a column-0 `REGRESS:` line (commented, indented, another file) or no t101 file: `WARM SKIP`, exit 0, no Gradle
  call; a `REGRESS:` line with arguments after t101's test warms; no Gradle, a missing file, an extra argument:
  usage, exit 64; no temp files left. With a real Gradle 8.5 to <9.2 (`BDD_T101_GRADLE`, or one in
  `~/.gradle/wrapper/dists`, as t101 finds it): `WARM OK` and `junit-jupiter/5.10.2` in the Gradle cache. With no
  such Gradle or no JDK it says so and does not run that part.
- **AC4** the `regress` job's steps in the R3 order, with the cache key, `restore-keys`, the `if:` guards, the
  warm-up's exact `run:` line, and the line-log step's `if: ${{ failure() || cancelled() }}`, its two paths and its
  other fields; no `continue-on-error` in `control-line.yml`; the workflows parse (`tests/lib/workflow_yaml.sh`);
  `install.sh --no-plugin` into a new repository ships no `tests/stress/` and the pack's `control-line.yml` as it is.
- **AC5** `USAGE.md` §B31 names `--retry-all-errors`, `--max-time 120`, `tests/stress/warm_t101.sh`, `WARM FAIL`,
  `WARM SKIP`, `regress-logs-`, `~/.gradle/daemon/*/daemon-*.out.log` and `actions/cache`; the t97 and t121 specs'
  Decisions record the 2026-12-16 t129 re-pin; release 3.5.22.

Goal `run:` lines: `bash tests/ac/t129_ci_network_retry.sh` and `bash tests/mutants.sh`.

On the tree before the slice every AC fails (`T129 AC FAILED (5)`). On a scratch clone with R1–R6 applied, every AC
passes, in about 37 s. With an empty Gradle home, the warm-up got 29 files from Maven Central in 16 s, and t101
then got no more files (`T101 AC all PASS`): the warm-up covers all that t101 downloads.

## Out of Scope

A change to what t101, T97, T121, t128 or the stress scripts check (only the pinned `curl` line changes); a retry of
a check; the warm-up in the `self-check` job (see Changes from the brief); a cache for the Gradle zip (critique C3:
each push still downloads it about 15 times, now with retries; a follow-up for the human); the `eval` job;
prompt-hook changes (D1).

## Evidence limits

- That a download fault caused both failures is the most probable cause, not a proven one: the `gradle-runner` log
  shows the 504, but the shard did not keep t101's Gradle error, and t101's own output does not show it (critique
  C1). If t101 fails again, `regress-logs-<shard>` holds Gradle's daemon logs, which keep that error.
- A green push does not prove the fix (critique C2). The coverage run in the Definition of done proves that, after
  the warm-up, t101 downloads nothing; each shard's `WARM OK` proves that the jars were in its cache.
- The cache makes t101's checks download nothing only while the cache is there. GitHub removes a cache that no job
  used for 7 days, and `actions/cache` does not save it when the job fails; then the warm-up downloads again, with
  retries.
- A fault that lasts longer than the retries (about 13 min for a download, about 5 min of waits for the warm-up)
  still fails a job. A `WARM FAIL` fails every shard, also the 3 shards that do not run t101, so the other lines do
  not run in that push; the join fails in any case, because t101's shard fails.
- `warm_t101.sh` reads only `docs/cascade/regress.md`. Under `--gate`, a line that the merge base had and HEAD
  dropped still runs; if that line is t101's, the warm-up skips and t101 downloads inside its checks, as before.
- The `self-check` job runs the suite only after stage 11 READY is signed. It gets the retrying download, not the
  warm-up (T97 allows one step besides the gate), so its t101 line still downloads JUnit inside t101's checks.
