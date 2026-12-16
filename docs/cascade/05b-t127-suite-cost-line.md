# 05b — `t127-suite-cost-line`: one advisory line shows what the regression suite and the audit cost

Stage 05b, slice `t127-suite-cost-line`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t127). Release 3.5.21.

## Summary

Two lists grow with each accepted slice and set the CI time: the `REGRESS:` lines of `docs/cascade/regress.md` and the
rows of `docs/cascade/10-audit.md`. Only the human can remove a `REGRESS:` line (AGENTS.md), so the suite does not get
shorter by itself. No command shows the cost before a CI job reaches its `timeout-minutes`.

| Fact | Evidence |
|---|---|
| The suite has 46 lines | `python3 tests/lib/regress_lines.py suite . local \| grep -c '^L'` at `1d79e2d` → 46 (the brief, written earlier, says 43) |
| The durations file exists and the shard split uses it | `docs/cascade/regress-durations.tsv` (t121, 42 rows); `tests/lib/regress_lines.py:132` `weights()`, `:146` `split()`, `:34` `DEFAULT_WEIGHT = 60.0` |
| The audit has 16 rows | `tests/audit.sh:32-39` reads a row as `\| <ID> \| claim \| evidence \| status \|`; 16 rows match at `1d79e2d` (the brief says 18) |
| The audit runs each script call once | `tests/audit.sh:54-71` (t121): a `test:` value made only of script calls runs each call once per audit run |
| The CI job that runs the suite has 4 shards and 60 min | `.github/workflows/control-line.yml:33-55`: `timeout-minutes: 60`, `bash tests/regress.sh --gate --ci --shard ${{ matrix.shard }}/4` |
| CI time at the last push | `control-line` run 49720473377 at `99e76e5`: regress shard 1 21.1 min, shards 2-4 4.5-4.6 min, eval 15.8 min |
| One line costs most of shard 1, and the durations file lists it at 0 s | `docs/cascade/regress-durations.tsv:33` `0	bash tests/mutants.sh`; in run 49720473377 (an EXECUTE hop) shard 1 ran it from 04:44:22 to 05:01:01, about 16.6 min (`gh run view 49720473377 --log --job 153162553491 \| grep 'PASS  bash tests/'`). Off an EXECUTE hop it prints `MUTANTS n/a` at once (critique C1, C7) |
| Doctor and the merge gate print no cost | `tests/doctor.sh:268-270`, `tests/barbar.sh:157-167` |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`) or the docs that it reads parts of.

## Changes from the brief

- **The limit check.** The brief compares the serial estimate with "the slowest CI job limit". The CI job that runs the
  suite runs it in 4 shards in parallel, each with its own 60 minutes. Serial time against 60 minutes would warn while
  each shard needs a quarter of that, and the slowest limit in `.github/workflows/` (180 min,
  `pack-install-repair.yml`) is a job that does not run the suite. So the line compares, for each CI job that runs
  `tests/regress.sh`, the time that job runs (per shard when it passes `--shard`, else serial) with that job's
  `timeout-minutes` (GitHub's default, 360, when the job sets none).
- **The line names more.** `~<s> min per shard (<N> shards)` and `over <workflow>/<job> limit (<L> min): retire or merge
  lines (human)`, so the human sees which job and which limit.
- **Counts on this tree.** 46 lines and 16 audit rows, not the brief's 43 and 18 (the brief's numbers are older; the
  rows are the ones `tests/audit.sh` reads).
- **`tests/barbar.sh merge`** prints the line before the farm runs, so it shows on both verdict paths (a red farm, and
  the gate's own verdict).
- **Docs.** `USAGE.md` documents the line; the brief does not name a doc.

## Decisions

- **Default taken:** a new helper, `tests/lib/suite_cost.py <root>`, prints the line. It uses `regress_lines.parse`,
  `weights`, `split` and `DEFAULT_WEIGHT`, so the numbers are the ones `tests/regress.sh --shard` uses. It copies the
  row and script-call patterns of `tests/audit.sh` (a comment says so); `tests/audit.sh` does not change.
- **Default taken:** `<d>` counts the distinct script calls of the `test:` values of IMPLEMENTED rows, split on ` && `
  as `tests/audit.sh` splits them. A value that is not made only of script calls counts once, whole. The row of a
  declared law (`laws.load` of the envelope and its shards, a retired law included) does not count: `tests/audit.sh`
  scores it with `tests/dsharp_strength.sh` and does not run its `test:`. A `D<n>` row that no law declares counts.
- **Default taken:** the helper reads `.github/workflows/*.yml` and `*.yaml` line by line, with no YAML library. A
  two-space key with no value (`  regress:`) starts a job; a top-level key (`env:`) ends it; a line outside a job is
  not read. A job's limit is its `timeout-minutes` at job level (four spaces), not a step's. A job runs the suite
  when a line of it, without its comment, has `bash tests/regress.sh` (or `sh`) and no `--join` (that step only
  checks receipts). `<N>` is the largest `--shard <i>/<N>` of those jobs, else 1. Each job is judged by its own
  estimate: per shard for its own `<N>` when it passes `--shard`, else serial.
- **Human decision (2026-12-16, asked at this GENERATE hop):** the new helper is a new shipped path, so T69 AC9's
  list of `tests/lib` files accepted after t69 adds it (R6), as for t102, t104, t110, t118, t121 and t125.
- **Default taken:** minutes have one decimal (`~6.3 min`); a limit is passed only when the estimate is more than it.
- **Default taken:** doctor prints the line at column 0, after the checks and before the skipped note and
  `DOCTOR k/n`. A missing helper prints nothing (a file check first). A helper that fails changes nothing, and its
  error text does not show (stderr goes to `/dev/null`): in doctor it runs with no `set -e`; in `barbar.sh` it runs
  inside an `if` condition, so `set -e` cannot stop the gate.

## Before vs after

```mermaid
flowchart LR
  A[a slice is accepted] --> B[its tests join regress.md, its rows join 10-audit.md]
  B --> C[CI time grows]
  C --> D[a CI job reaches timeout-minutes: the first signal]
```

```mermaid
flowchart LR
  A[a slice is accepted] --> B[its tests join regress.md, its rows join 10-audit.md]
  B --> S[tests/lib/suite_cost.py]
  R[regress.md, regress-durations.tsv] --> S
  W[.github/workflows: jobs that run tests/regress.sh, their shards and timeout-minutes] --> S
  U[10-audit.md, declared laws] --> S
  S --> L[one SUITE COST line; it adds over workflow/job limit: retire or merge lines - human, for each job whose own estimate is over its limit]
  L --> D1[tests/doctor.sh: before DOCTOR k/n, not counted]
  L --> M[tests/barbar.sh merge: before the farm runs, so before the verdict; not read]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| The SUITE COST line | the human sees the suite's cost at each doctor run and at the merge gate, before CI times out | one more line of output; about 0.1 s |
| `over … limit` text | names the job and the limit, and says that the action is the human's | it is as good as the durations file (see Evidence limits) |
| A copy of two `tests/audit.sh` patterns | no change to the audit | the copy can drift from `tests/audit.sh`; the comment names it |

## Requirements

### R1. `tests/lib/suite_cost.py <root>`

1. It prints one line:
   `SUITE COST  REGRESS <n> lines, ~<m> min serial, ~<s> min per shard (<N> shards); AUDIT <r> rows, <d> distinct test commands`
   (`(1 shard)` when `<N>` is 1), and exits 0.
2. `<n>`: the `REGRESS:` lines of `docs/cascade/regress.md` (`regress_lines.parse`). `<m>`: their seconds from
   `docs/cascade/regress-durations.tsv`, 60 s for a line that it does not list, in minutes. `<s>`: the largest shard
   total when `regress_lines.split` puts the lines into `<N>` shards.
3. `<N>`, and the jobs that run the suite: as in Decisions.
4. For each job that runs the suite whose own estimate (per shard for its own `<N>` when it passes `--shard`, else
   serial) is more than its `timeout-minutes` (360 when unset), it adds `; over <workflow>/<job> limit (<L> min): retire or merge lines (human)`.
5. `<r>` and `<d>`: as in Decisions. A row with fewer than three cells after its ID is not a row (as `tests/audit.sh`).
   The helper reads the declared laws with `tests/lib/laws.py`. A law file that `laws.load` refuses (one id twice)
   stops the helper (a traceback, exit 1); doctor and merge then print no line (R2, R3), and doctor's own checks name
   the broken law file.
6. Missing files count as empty. Any other command line (no root, a missing folder, an extra argument) prints a usage
   to stderr and exits 64.

### R2. `tests/doctor.sh`

1. After the checks, before the skipped note and `DOCTOR k/n`, it prints the helper's line when
   `tests/lib/suite_cost.py` exists. The line is not a check: it does not change `k`, `n` or the exit code.

### R3. `tests/barbar.sh merge`

1. Before the farm runs, it prints the helper's line when `tests/lib/suite_cost.py` exists, inside an `if` condition.
   The verdict and the exit code do not change.

### R4. Docs

1. `USAGE.md`, the `/doctor` paragraph: the line, where the minutes come from, the `over … limit` text, and that no gate
   reads it and only the human retires or merges a `REGRESS:` line.

### R5. Release 3.5.21

1. `VERSION` and the three manifests: 3.5.21.
2. A `## 3.5.21` CHANGELOG entry that names `SUITE COST`, `tests/doctor.sh`, `tests/barbar.sh merge`,
   `regress-durations.tsv` and `timeout-minutes`.
3. `README.md`: the current release and `t127 in 3.5.21`.

### R6. T69's shipped paths (`tests/ac/t69_gradle_tuning.sh`)

1. Add `suite_cost` to AC9's list of `tests/lib` files accepted after t69 (human decision 2026-12-16, asked in the
   session at this GENERATE hop; recorded in the `## Decisions` section of `docs/cascade/05b-t69-gradle-tuning.md`).
   `install.sh` ships `tests/lib` as one directory, so R1's new file is a shipped path that `8d5b269` did not have,
   and `bash tests/enforcement.sh` T69 fails without this change. The AC9 parity checks do not change.

### Files this slice changes

`tests/lib/suite_cost.py` (new), `tests/doctor.sh`, `tests/barbar.sh`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `CHANGELOG.md`,
`README.md`, `tests/ac/t69_gradle_tuning.sh` (R6), `docs/cascade/goal.md`, `docs/cascade/regress.md` (`tests/goal.sh reset` carries t126's line), and this
slice's docs in `docs/cascade/`.

## In scope this execute

R1 to R6.

## Definition of done

- `bash tests/ac/t127_suite_cost_line.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.
- After `LOOP n/n`, EXECUTE commits and pushes `feature/canvas`; `control-line` and `pack-self-check` pass on GitHub.

## What the user can do when this slice is done

- See, in `bdd doctor` and at `/barbar merge`, how many regression lines and audit rows there are and how long the
  suite takes, serial and per shard.
- Be told, by job name, when the suite would pass a CI job's limit — before CI times out.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t127_suite_cost_line.sh`)

- **AC1** the helper on fixtures (3 lines: 300 s, 120 s and one not listed; 7 audit rows: D1 is a declared law, D2 a retired
  law, D9 is not a law, and a row with two cells after its ID is not read; a sharded regress job, a nightly regress job with no
  `timeout-minutes`, and decoys that do not run the suite: a `--join` step, a comment, a top-level `env:` value):
  `REGRESS 3 lines`, `~8.0 min serial`, `~5.0 min per shard (2 shards)`, `AUDIT 7 rows, 4 distinct test commands`, no
  `over`; no durations file: `~3.0` and `~2.0`; a 4-minute limit: exactly one
  `over control-line/regress limit (4 min): retire or merge lines (human)`; 5 minutes: no `over`; no `--shard` and 7
  minutes: `(1 shard)` and `over … (7 min)`; 8 minutes: no `over`; a 30000 s line: `over` both the 60-minute job and
  the nightly job (360); each job by its own estimate: on 120 s, 120 s and 60 s a 2-shard job (~3.0 min) is over 2
  minutes and a 4-shard job (~2.0) is not; a 2-shard job (60 min) is not over while an unsharded nightly job (7 min,
  ~8.0 serial) is; an empty root: all zero; no root, a missing folder, an extra argument: usage, exit 64.
- **AC2** `DOCTOR_FAST=1 bash tests/doctor.sh` on a copy of this tree prints the helper's line once, before
  `DOCTOR k/n`; with no helper, and with a helper that writes to stderr and exits 3, the output is the same except that
  line, with the same exit code.
- **AC3** `bash tests/barbar.sh merge` in a fixture (its farm is red) prints the helper's line, with its `over` text,
  before `BARBAR merge REFUSED`; with no helper, and with a helper that writes to stderr and exits 3, the verdict line
  and the exit code are the same, and no helper error text shows.
- **AC4** on this tree: `REGRESS <n> lines` with `<n>` from `regress_lines.py suite`, the shard count of the CI job,
  and at least one audit row.
- **AC5** the `/doctor` paragraph of `USAGE.md` names the advisory `SUITE COST` line, `regress-durations.tsv` and its
  60 s default, the `over <workflow>/<job> limit` text, `timeout-minutes`, `tests/barbar.sh merge`, and that only the
  human may retire or merge a line; release 3.5.21.

Goal `run:` lines: `bash tests/ac/t127_suite_cost_line.sh` and `bash tests/mutants.sh`.

On the tree before the slice every AC fails (`T127 AC FAILED (5)`). On a scratch clone with R1–R5 applied, every AC
passes, in about 3 s. On that clone, a driver that uses `tests/lib/mutants.py` (the gate's own mutant list, all of it,
not only the 40 the gate takes) kills 78 of 78 mutants with this oracle. On that clone `bash tests/lint.sh` is clean
and `bash tests/inv/D1_context_budget.sh --grow 400` passes; `bash tests/enforcement.sh` fails only T69 (AC9, the
new shipped path), which R6 answers.

## Out of Scope

Removing, merging or retiring a test; a gate on cost; refreshing `regress-durations.tsv`; a change to
`tests/audit.sh`, `tests/regress.sh` or the CI workflows; prompt-hook changes (D1).

## Evidence limits

- The estimate is as good as `regress-durations.tsv`. On this tree it gives `~6.3 min per shard (4 shards)`, but CI
  shard 1 took 21.1 min at `99e76e5`. The cause is one listed line: `bash tests/mutants.sh` is listed at 0 s (measured
  off an EXECUTE hop, where it prints `MUTANTS n/a`), and it took about 16.6 min in shard 1 on an EXECUTE hop. Its cost
  depends on the hop, so no one weight is right, and the helper cannot see it. The unlisted lines add 60 s each and
  are not the cause (`t121_ci_speed.sh` took about 9 s). Refreshing the file is out of scope (the brief); retiring the
  line or giving it a weight is the human's. The line shows the weights that `tests/regress.sh --shard` splits by.
- The workflow reader is line-based. A job that runs the suite through another script is not seen:
  `pack-self-check/self-check` (60 min) runs `bash tests/barbar.sh gate`, which runs the audit and, once stage 11 READY
  is signed, the whole suite in series. The line shows no `over` text for that job. A step written in a form other
  than `bash tests/regress.sh` is not seen either.
- The line gives no audit minutes: the audit keeps no time per row (critique C2).
