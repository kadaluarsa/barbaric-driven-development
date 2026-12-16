# 05b t121-ci-speed

## Summary

The pack's CI on a pull request takes about 60 minutes. The `eval` job took 59 min 26 s on PR #46 (`f571a09`), and its
limit is 60 minutes. This slice makes the PR wall-clock time about 14 minutes at hop NONE. Every check that runs on a
PR today still runs on each PR, with the same power to find a defect. After this slice, `eval` is the slowest job: it
is mostly the farm's `tests/enforcement.sh` (the farm step took 13.7 min on 2026-11-26, when T32's audit took 34 s).

Measured on PR #46 (GitHub `ubuntu-latest`, 4 vCPU). The repository is public, so standard runners and matrix jobs
cost nothing. `main` has no required status checks.

| Job | Minutes | Where the time goes |
|---|---|---|
| `eval` | 59.4 | `tests/enforcement.sh` runs as a step and again in the `/barbar` farm. In each run, T32 runs the full `tests/audit.sh` on the pack (about 1151 s; 34 s on 2026-11-26) |
| `regress` | 21.4 | 42 lines in series; t111 215 s, t99 157 s, t108 129 s, t105 112 s |
| `self-check` | 37.5 | the gate runs the audit (33 test runs, 12 different) and then the whole regression suite again |
| `gradle-runner` | 23.8 | six Gradle scripts in series |

The bug: the `self-check` log has `RG FAIL bash tests/ac/t101_goal_verdict_cache.sh`. That job has no Gradle. When
stage 11 is READY and signed, the gate needs `REGRESS n/n`, so `self-check` cannot pass.

## Domain Laws in Force

- **D1** — the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  `check: bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook. D1 stays in the
  goal and must stay GREEN. This slice does not change `tests/inv/`.

## Changes from the brief

- Item (b): T32 keeps its four scripts. Only the `audit.sh` call changes: it gets `--root` on a fixture with one row.
- Item (e): each shard writes a receipt. A separate join job reads the receipts. The `regress` job keeps its name.
- Item (h): one helper, `tests/lib/nested.sh`, holds the skip rule. The four tests call it.
- Item (i): t99 collects AC2 after its last AC (AC6), not after AC3. AC3 to AC6 then all run during the 90 s wait.
- The brief's "list of each test command before and after" is part of AC1 and AC6 of the oracle. The oracle names
  each command that ran on a PR before this slice and the place where it runs after this slice.
- Exact texts: the lines that this slice adds to frozen tests and workflows are pinned in `tests/fixtures/t121/`.
  The oracle compares the files with them. EXECUTE copies them; it does not write its own version.
- Item (a) adds a guard (critique C1): the farm skips a missing `lint.sh` or `enforcement.sh`, so the eval job gets a
  step that fails when one of the four farm scripts is missing. Removing the old steps then makes no check weaker.
- Item (c) is narrower than the brief (critique C3): only a script call is split and reused, and only a PASS is
  reused. A `cd`, an `export`, a `.` or a bare assignment changes the shell, so such a value runs whole, as now.
- The brief's "a READY-signed fixture pack makes `self-check` pass with t101 executed" is proved in parts
  (critique C6): AC5 proves that the gate runs the suite once READY is signed; AC6 proves that `self-check` fetches
  the same pinned Gradle as the `regress` job; the `regress` jobs run t101's line with that Gradle on each PR. A full
  READY run needs real Gradle and about 25 min, so no oracle runs it. The first full proof is the first `self-check`
  run after the human signs READY.
- Products (critique C2): `install.sh` ships `control-line.yml`, so products get the shards and the join too. The
  join job reports as `regress`, the check name that the `regress` job had, so a product that requires `regress`
  still gets that check. On a private repository each shard is billed separately; USAGE.md B31 says so.

## Decisions

- **2026-12-15, human (brief scope):** items (a) to (i), with the frozen tests t99, t105, t106, t107, t108 and t111.
  Each changed slice's spec gets a `## Decisions` entry. Their `.oracle` manifests become stale, as for t117 and t119.
- **2026-12-15, human (item d, in the dialog):** change T97 (`tests/ac/t97_self_check_gate.sh`) and add a Gradle step
  to the `self-check` job. T97's stub runs only the gate step. A new T97 check accepts exactly one more step, and that
  step only fetches the pinned Gradle 9.1.0.
- **Default taken (standing preference):** 4 regress shards. The weight of a line comes from
  `docs/cascade/regress-durations.tsv`. A line with no weight counts as 60 s.
- **Default taken:** `gradle-runner` is a matrix with one job for each Gradle script. Each job fetches both Gradle
  versions, as now.
- **Default taken (critique C2):** products get the same 4 shards; the join job keeps the check name `regress`.
  A product that wants fewer billed minutes can edit its copy; `bdd check .` then reports the drift, as for any edit.
- **2026-12-16, human decision (05b t129-ci-network-retry, asked at its GENERATE hop):** the pinned Gradle steps
  (`tests/fixtures/t121/gradle_step.txt`, `tests/fixtures/t121/gradle_runner_block.txt`) pin the `curl` line with
  `--retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 --max-time 300`. The checksums and the rest of
  each step do not change. The `regress` job also gets a cache step, a warm-up step and a line-log upload (t129);
  the shard split, the receipts and the join do not change.

## Before vs after

```mermaid
flowchart LR
  PR[Pull request] --> Eval[eval: drift, control-line, lint, critique, diverge, i17, enforcement, farm with enforcement again]
  PR --> Reg[regress: 42 lines in series]
  PR --> SC[self-check: gate = full audit + full regress again; no Gradle]
  PR --> GR[gradle-runner: 6 scripts in series]
  Eval --> T32[T32: full audit of the pack, two times]
```

```mermaid
flowchart LR
  PR[Pull request] --> Eval[eval: drift, critique, diverge, i17, farm with enforcement once]
  PR --> Reg[regress: 4 shards in parallel, each writes a receipt]
  Reg --> Join[regress-join: every line ran once, at this commit, and passed]
  PR --> SC[self-check: Gradle step, then gate = audit with each test once; regress only when READY]
  PR --> GR[gradle-runner: 5 parallel jobs]
  Eval --> T32[T32: audit of a one-row fixture]
```

## Benefits and trade-offs

| Item | Saves (estimate) | Trade-off |
|---|---|---|
| (a) eval duplicates | about 30 min on `eval` | a failing check shows inside the farm's output, not as a separate step |
| (b) T32 on a fixture | about 19 min per enforcement run | T32 proves the property on a fixture, not on the pack's own audit |
| (c) audit runs each test once | about 14 min per audit | a flaky test that passes once is not run again; values with `cd`, `export` or other shell words get no saving |
| (d) Gradle in `self-check` | none; it repairs the READY path | about 10 s for the download |
| (e) regress shards | 21 → about 6 min | five more runner jobs; a receipt and a join job to keep; more billed minutes for a product on a private repository |
| (f) gradle-runner matrix | 24 → about 9 min | four more runner jobs |
| (g) gate skips regress before READY | about 22 min on `self-check` | before READY, only the `regress` jobs show regress lines |
| (h) nested reruns | about 3 min of runner time | four frozen tests change |
| (i) overlap long waits | about 2.5 min of runner time | the AC lines of t99 and t111 print in a new order |

## Requirements

### R1. The eval job (`.github/workflows/control-line.yml`)

1. Remove the steps that run `bash tests/control-line.sh`, `bash tests/lint.sh` and `bash tests/enforcement.sh`.
2. Keep the steps `run: bash tests/drift.sh`, `run: bash tests/critique.sh`, `run: bash tests/diverge.sh`,
   `run: bash tests/i17_dune.sh` and `run: bash tests/barbar.sh`. Keep `timeout-minutes: 60` and `fetch-depth: 0`.
3. Do not write `CASCADE_FAST` or `continue-on-error` anywhere in the file, not even in a comment (T48, T3).
   The farm (`tests/barbar.sh`) still runs `control-line.sh`, `lint.sh`, `i17_dune.sh` and `enforcement.sh`.
4. Before the farm step, add the step
   `run: ls tests/control-line.sh tests/lint.sh tests/i17_dune.sh tests/enforcement.sh`. It fails when a file is
   missing, because the farm skips a missing `lint.sh` or `enforcement.sh` (`tests/barbar.sh:76`, `:84`).

### R2. T32 (`tests/enforcement.sh`)

1. Keep the T32 block between the lines that start with `# ---- T32 ` and `# ---- T34 `. Keep its loop line
   `for script in barbar.sh loop.sh dsharp_strength.sh audit.sh; do` without a change.
2. T32 makes a fixture audit root: a directory with `README.md` and a `docs/cascade/10-audit.md` that has one
   IMPLEMENTED row with `path: README.md` and a `test:` that runs `git`.
3. T32 runs `audit.sh` with `--root` on that fixture. It runs the other three scripts as now.
4. When the shim log for `audit.sh` is empty, T32 fails with the text
   `tests/audit.sh called no git under the shim — the check proves nothing`.
5. The T32 block uses no function or variable from outside the block, except `t`, `ROOT`, `TMP` and the exported
   git author variables. (The oracle runs the block alone.)

### R3. Each test once in an audit run (`tests/audit.sh`)

1. A part is a script call when it matches
   `^(?:[A-Za-z_][A-Za-z0-9_]*=[A-Za-z0-9_./:+,@%-]* )*(?:bash|sh|python3) [A-Za-z0-9_./-]+(?: [A-Za-z0-9_./=:+,@%-]+)*$`:
   optional `NAME=value` words, then `bash`, `sh` or `python3`, a script path and plain arguments. A `test:` value is
   plain when it splits on ` && ` into script calls only. A `cd`, `export`, `.`, `source` or bare assignment is not
   a script call, so its value is not plain.
2. For a plain value, run the parts in order, each as its own command. Stop at the first part that fails. When a part
   passes, keep its PASS for the rest of this audit run. A later row that names the same part uses that PASS and does
   not run the part again. Do not keep a failure: a later row runs a failed part again.
3. Run any other value as one shell command, as now. Do not reuse its result.
4. Keep no result after the audit run ends. The next run runs each test again.
5. The 600 s limit applies to a row. A part gets the time that is left of its row's 600 s. A reused PASS takes no
   time. A part that the limit stops has failed, so a later row runs it again with its own 600 s.
6. For tests that give the same result each time, verdicts, output lines and the exit code do not change.

### R4. The Gradle step in self-check (`.github/workflows/pack-self-check.yml`, `tests/ac/t97_self_check_gate.sh`)

1. Before the gate step, add one step whose first two lines are `      - name: real Gradle 9.1.0 for t101` and
   `        run: |`, and whose block is exactly `tests/fixtures/t121/gradle_step.txt` (the `regress` job's step:
   sha256 `a17ddd85…c806`, then `BDD_T101_GRADLE` and `JAVA_HOME` to `$GITHUB_ENV`).
2. T97's stub runs only the run block that calls `tests/barbar.sh gate`. There must be exactly one such block.
3. A new T97 check fails when the job's other run blocks are not exactly one block equal to the pinned Gradle text,
   or when that block comes after the gate. The check holds the six pinned lines itself.
4. Record the change in the `## Decisions` section of `docs/cascade/05b-t97-self-check-gate.md`.

### R5. Regress shards and join (`tests/regress.sh`, `.github/workflows/control-line.yml`)

1. `--shard I/N` (1 ≤ I ≤ N): run only the lines of shard I. Any other value exits 64 and runs nothing. `--shard`
   together with `--join` exits 64 and runs nothing (round 2).
2. The split is longest-first. Sort the lines by weight, high first; a tie keeps suite order. Give each line to the
   shard with the lowest total; a tie goes to the lowest shard number. A shard runs its lines in suite order.
3. Weights come from `docs/cascade/regress-durations.tsv` under `--root`: one line for each command,
   `<seconds><TAB><command>`. Seconds is an integer or a decimal. Other lines are ignored. A command with no weight
   counts as 60 s. The file is optional.
4. A shard writes `.cascade/regress/shard-<I>-of-<N>.tsv`. Line 1 is `HEAD<TAB><git rev-parse HEAD>` for the root
   (`-` when git finds no HEAD there; round 2: no separate test for a root that is not the top of its repository). Then one line for each line of the shard, in run order: `PASS`, `FAIL` or `SKIP`,
   a tab, then the command.
5. `--join DIR` runs no line and removes no file. It reads every `shard-<I>-of-<N>.tsv` in DIR and exits 0 only when:
   all receipts have one N; receipts 1 to N are all there; each has the current HEAD; each suite line is in exactly
   one receipt; no receipt has a line that is not in the suite; no line is `FAIL`; a `SKIP` is only on a line that
   ends in `# gate-only`. It prints `REGRESS JOIN k/n`: n is the number of suite lines that are not `SKIP`, k is the
   number of `PASS` lines. It uses the same suite as the shards (`--gate`, `--ci` as given).
   Before that line it prints one `JOIN  <reason>` line for each failed check (round 2), with these texts:
   `no shard-<I>-of-<N>.tsv receipt in <DIR>`; `receipts of more than one shard count: <N>, <N>`;
   `no receipt for shard <I…> of <N>`; `<receipt> was not written at this commit (<sha>)`;
   `<receipt>: not a receipt line: <line>` (a line that is not `PASS|FAIL|SKIP<TAB><command>`); `FAIL  <command>`;
   `<receipt>: SKIP for a line that is not '# gate-only' under --ci: <command>`; `in no receipt: <command>`;
   `in more than one receipt: <command>`; `not a suite line: <command>`. Under `--ci`, a `# gate-only` line must
   also be in exactly one receipt (as `SKIP`), although n does not count it.
6. Each line that a regress run executes gets the environment variable `BDD_REGRESS_LINES`: every line that this run
   executes in all its shards, in suite order, one per line. In `--ci`, the `# gate-only` lines are not in it.
7. The `regress` job: `strategy:` with `fail-fast: false` and `matrix: shard: [1, 2, 3, 4]`; `fetch-depth: 0`; the
   pinned Gradle step before the suite; `run: bash tests/regress.sh --gate --ci --shard ${{ matrix.shard }}/4`; then
   an `actions/upload-artifact@v4` step with `if: ${{ !cancelled() }}`, `name: regress-shard-${{ matrix.shard }}`,
   `path: .cascade/regress/shard-*.tsv` and `include-hidden-files: true` (`.cascade/` is a hidden directory).
8. A `regress-join` job: `name: regress` (the check name that products may require), `needs: regress`,
   `if: ${{ !cancelled() }}`, `fetch-depth: 0`, an
   `actions/download-artifact@v4` step with `pattern: regress-shard-*`, `merge-multiple: true` and
   `path: .cascade/regress-receipts`, then `run: bash tests/regress.sh --gate --ci --join .cascade/regress-receipts`.
9. Keep the string `bash tests/regress.sh --gate --ci` in the `regress` job (t78 AC10). Keep the line
   `    echo "SKIP  gate-only  $l"; skipped=$((skipped + 1)); continue` of `regress.sh` word for word (t78 red twin).
10. Commit `docs/cascade/regress-durations.tsv` with the time of each line in the PR #46 `regress` job (42 lines).

### R6. The gradle-runner matrix (`.github/workflows/pack-self-check.yml`)

1. `gradle-runner` has `strategy:` with `fail-fast: false` and `matrix: include:` with exactly these five entries,
   each as `- cmd: <command>`:
   `CONF_MS=1000 bash tests/stress/gradle_runner.sh "$G85" "$G91"`, `bash tests/stress/law_harness.sh "$G85" "$G91"`,
   `bash tests/stress/affected.sh "$G91"`, `bash tests/stress/verdict_cache.sh "$G91"`,
   `bash tests/stress/gradle_tuning.sh "$G85" "$G91"`.
2. Its one run block is exactly `tests/fixtures/t121/gradle_runner_block.txt`: the current download of both
   versions (both sha256 values kept), then `G85=…; G91=…`, then `${{ matrix.cmd }}`. Comment lines may be added.
3. Remove `tests/ac/t101_goal_verdict_cache.sh` from this job. The `regress` jobs run it with the same Gradle 9.1.0.
4. Keep the job name `gradle-runner` (T97 AC5).

### R7. The gate skips regress before READY (`tests/barbar.sh`)

1. When stage 11 is not READY or not human-signed, the gate does not run `tests/regress.sh`. It prints this line:
   `  RG SKIPPED  stage 11 is not READY and human-signed — the merge gate runs the regression suite once it is`.
   The REFUSED line then ends its regress part with `(REGRESS skipped)`.
2. When stage 11 is READY and signed, the gate runs the regression suite as now.

### R8. Nested reruns (`tests/lib/nested.sh`; t105, t106, t107, t108)

1. `tests/lib/nested.sh` defines `bdd_nested_skip <name>`. It returns 0 only when one line of `$BDD_REGRESS_LINES`
   is exactly `bash tests/ac/<name>.sh`. Otherwise it returns 1, also when the variable is not set (`set -u` safe).
   It changes no variable of its caller.
2. Each of the four files has the line `. "$ROOT/tests/lib/nested.sh"` one time, before its nested run.
3. t105, t107 and t108: the line after the nested loop's `for x in …; do` is `  bdd_nested_skip "$x" && continue`.
   The line after it is the old call (`tests/fixtures/t121/nested_call.txt`), not changed. The `for` lines do not
   change, so t63 still runs.
4. t106: line 1 of `tests/fixtures/t121/t106_call.txt` becomes line 2 of that file.
5. Record the change in the `## Decisions` section of each of the four specs.

### R9. Overlap long waits (t111, t99)

1. t111: the code between `t AC6 "$ok" …` and the final `echo` is exactly `tests/fixtures/t121/t111_collect.txt`
   (comment lines may differ). AC1's body ends with `ok1=$ok` after its last `export FAKE_CODEX_STATE=…` line.
   `wait "$LOST_PID"` and `wait "$NOAPP_PID"` each occur one time.
2. t99: the code between the r2k stub's `PY2` and the AC3 header is exactly `tests/fixtures/t121/t99_launch.txt`.
   The code between `ac AC6 "$ok" …` and the final `echo` is exactly `tests/fixtures/t121/t99_collect.txt`.
   `ac AC2` occurs one time.
3. No assertion is removed. No wait becomes shorter. Record the change in each spec's `## Decisions` section.

### R10. Docs and release 3.5.17

1. `USAGE.md` gets `### B31.` that names `--shard`, `--join`, `regress-durations.tsv`, `RG SKIPPED`,
   `BDD_REGRESS_LINES` and `regress-join`. It says that the shard checks are `regress (1)` to `regress (4)`, that the
   join reports as `regress`, and that a private repository pays for each shard.
2. Set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `.codex-plugin/plugin.json` to
   3.5.17. Add a `## 3.5.17` CHANGELOG entry that names `--shard`, `--join`, `regress-join`, `RG SKIPPED` and
   `bdd_nested_skip`. `README.md` names the current release and `t121 in 3.5.17`.

## In scope this execute

R1 to R10, the T97 change (R4), the frozen test changes (R8, R9) and their `## Decisions` entries.

## Definition of done

- `bash tests/ac/t121_ci_speed.sh` passes, and `bash tests/mutants.sh` kills every mutant.
- The goal's standing validators stay green: `tests/lint.sh`, `tests/enforcement.sh`, `tests/regress.sh` and D1.
- After the push, one PR run on GitHub at hop NONE has a slowest job of 15 min or less.

## What the user can do when this slice is done

- Get a PR verdict in about 15 minutes, not 60.
- Sign Stage 11 READY on the pack, and see `self-check` pass with t101 executed.
- Shard a product's own regression suite: `control-line.yml` ships to products with the matrix and the join.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t121_ci_speed.sh`)

Fixtures pinned with it: `tests/fixtures/t121/` (`gradle_step.txt`, `gradle_runner_block.txt`, `nested_call.txt`,
`t106_call.txt`, `t111_collect.txt`, `t99_launch.txt`, `t99_collect.txt`).

- **AC1** the eval job: the five kept steps and the presence step before the farm, no `bash tests/control-line.sh`,
  `bash tests/lint.sh` or `bash tests/enforcement.sh` run line, the timeout and the history; no `CASCADE_FAST` or
  `continue-on-error`; the farm still runs the four scripts.
- **AC2** T32, run alone for `audit.sh`: it passes and never audits the pack root; red twins: an `audit.sh` with no
  `unset GIT_DIR …` line turns T32 red; an `audit.sh` that runs no git turns T32 red with `called no git`.
- **AC3** the audit on an 11-row fixture: each script call that passes runs once per run; a failed part runs again
  in each row that names it (a setup part before it can make it pass); a part after a failure does not run (`c1`
  occurs only there); `cd …`, `export …` and other values run whole for each row; a second run runs everything again;
  verdicts, `AUDIT 8/11`, DIRTY, exit 1 and the `test red:` note do not change.
- **AC4** regress: the split of six weighted lines into 3 shards, the receipts, the join (all; a missing receipt, a
  full set with one suite line in no receipt, a duplicate, a FAIL, a stray line, a malformed line, a SKIP that is not
  gate-only, two shard counts, two complete sets of 1 and 2 shards with each line once, no receipt, another commit;
  each failed join must print its R5.5 reason), a bad `--shard`, `--shard` with `--join`, no `--shard` runs all,
  `BDD_REGRESS_LINES`, the `--gate --ci` receipts and join (a FAIL gives `REGRESS JOIN 1/2`; all PASS gives `2/2`; the
  `# gate-only` line in no receipt fails), and the committed weights (at least 40, the four slowest lines at 60 s or
  more).
- **AC5** the gate: a signed READY fixture runs the suite (ALLOWED, `+ REGRESS 1/1.`); an unsigned READY and a
  fixture with no stage 11 skip it, print the `RG SKIPPED` line and show `(REGRESS skipped)`; a red line refuses.
- **AC6** the workflows: the regress matrix and receipt upload, t78's own check, the join job named `regress`, t101's
  REGRESS line, the named `self-check` Gradle step before the gate, the gradle-runner matrix and block, no t101
  there; T97 passes the tree; red twins: T97 fails an extra step, another checksum, an extra `$GITHUB_ENV` line, the
  Gradle step after the gate, and two gate steps.
- **AC7** `bdd_nested_skip` on 11 inputs, under `set -u`, with no caller variable changed; its use in t105 to t108.
- **AC8** the t111 and t99 order, against the pinned fixtures.
- **AC9** USAGE.md B31 and release 3.5.17.

Goal `run:` lines: `bash tests/ac/t121_ci_speed.sh` and `bash tests/mutants.sh`.

## Round 2 (send-back 2026-12-15, chosen in the dialog)

EXECUTE round 1 reached `T121 AC all PASS` (9/9), lint clean and t78 green, and `MUTANTS 35/40` (the 40 lowest ids
of 157). The five survivors are in the new join code, and none is equivalent:

| Mutant | Deleted line | Why round 1 did not see it |
|---|---|---|
| `1b16376d` | the two-shard-counts check (`tests/lib/regress_lines.py:184`) | the round 1 case also repeats a line, so the duplicate check failed it |
| `40ef0ad1` | `in no receipt` (`:213`) | `k < n` failed each round 1 case; under `--ci` a missing `# gate-only` line is not in n |
| `1459e5ff` | `not a receipt line` (`:201`) | no case had a malformed receipt line |
| `3f7a5ce9` | `--shard` with `--join` (`tests/regress.sh:41`) | no case gave both |
| `2d302b29` | `head()`'s own-repository branch (`:160`) | no case had a root inside another repository |

- **AC4 (stronger checks)** each failed join must print its R5.5 reason, so a check that another check hides still
  fails the oracle. New cases: two complete receipt sets (1 and 2 shards) with each line once; a malformed line; a
  `--ci` join of all PASS (`REGRESS JOIN 2/2`) and the same join without the `# gate-only` line; `--shard` with
  `--join`.
- **R5.4** `head()` loses the own-repository branch: git's HEAD for the root, else `-`. Shards and the join use the
  same function, so they still agree.
- R1–R4 and R6–R10 do not change. The other ACs do not change. EXECUTE round 2 starts from a clean tree, applies the
  round 1 build again (kept in `git stash`), makes the R5.4 change and runs the loop again.
- Checked at GENERATE round 2 on a scratch copy of the round 1 build with the R5.4 change: `T121 AC all PASS`, and
  each of `1b16376d`, `40ef0ad1`, `1459e5ff` and `3f7a5ce9` fails AC4. `2d302b29` has no line to mutate.

## Out of Scope

Larger runners (paid, organization plans only); caching (it saves less than 1 min); parallel tests on one runner
(`tests/mutants.sh` changes files in place, Gradle lines run in series, and short sleeps become flaky);
`concurrency:` groups; the D1 validator and `tests/inv/`; any `REGRESS:` line; automatic refresh of the weights.

## Evidence limits

- The minutes are from one PR run (`f571a09`). The speed of a hosted runner changes from run to run.
- The shard balance uses those times. A test that becomes slower changes the balance until a human refreshes the file.
- The 15-minute target is measured on GitHub after the push, at hop NONE. No local test proves it. The margin is
  small: `eval` is about 14 min, almost all of it the farm's `tests/enforcement.sh`.
- During an open EXECUTE 05b hop, CI is slower: the regress line `bash tests/mutants.sh` runs the full mutant sweep in
  its shard (its committed weight is the 0 s of a NONE-hop run), and T32's `loop.sh` runs the hop's goal.
- No oracle runs `self-check` with a signed READY and real Gradle (see Changes from the brief). The first proof is the
  first such run on GitHub.
- A flaky test that passes once is reused as a PASS for the rest of the audit run (R3.2).
- When stage 11 is READY and signed on the pack, `self-check` runs the whole suite (about 22 min). The 15-minute
  target is for a PR before READY.
- The oracle runs T32 for `audit.sh` only. The other three scripts in T32 do not change, and the full
  `tests/enforcement.sh` in the goal still runs them.
- No local test proves `include-hidden-files`, `merge-multiple` or the matrix syntax. The first GitHub run does.
- Item (c)'s saving assumes the 16 audit rows of `docs/cascade/10-audit.md`.
