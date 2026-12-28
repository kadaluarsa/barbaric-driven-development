# Stage 05b — T149 validator runtime telemetry — SPEC

Story T149 ([brief](05b-briefs.md#L193), no separate PRD ID). Record wall time and outcome for every
goal validator in `tests/loop.sh` and every enforcement check in `tests/enforcement.sh` to a bounded,
gitignored, lock-protected local file (`.cascade/telemetry.tsv`), paired with a read-only
median-sorted report (`bash tests/telemetry.sh`), while keeping all verdicts, exit codes, output
lines, affected-law selection, and D1 prompt budget completely unchanged.
[Series](selective-validation-spec.md#t149) · [Plan](plans/05b-t149-validator-runtime-telemetry.md).

## Before vs after

Today `.cascade/loop-history` stores only one summary line per `tests/loop.sh` pass (score and first
failure), with no per-validator timings and no per-check timings inside `tests/enforcement.sh`.

```mermaid
flowchart LR
  Loop[tests/loop.sh] --> Hist[.cascade/loop-history: 1 line per pass]
  Enf[tests/enforcement.sh: 76 checks] -. no timing .-> Loop
```

After T149, `tests/loop.sh` and `tests/enforcement.sh` emit lock-protected, fail-open per-check and
setup rows (linked via `parent_run_id`) into bounded `.cascade/telemetry.tsv` (never changing a
verdict or stdout), and `bash tests/telemetry.sh` renders a read-only median-sorted report
separating incompatible run modes and highlighting incomplete runs.

```mermaid
flowchart LR
  Loop[tests/loop.sh: alone / cached / batched / setup] -. locked fail-open .-> Store[.cascade/telemetry.tsv <= 5000 lines]
  Enf[tests/enforcement.sh: T8-T96 / t_skip / setup] -. locked fail-open .-> Store
  Store --> Rep[bash tests/telemetry.sh: read-only median report + INCOMPLETE runs]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Measures real per-validator and per-enforcement-check median durations across slices (with `parent_run_id` linking nested enforcement runs to their parent loop) so T150–T153 and speedup work rely on measured timings rather than check counts. | Adds lightweight per-check timestamp/locked-append calls (~2–3 s across 76 enforcement checks) to local `.cascade/telemetry.tsv`. |
| Separates `alone`, `cached`, `batched` (including failed batch fallbacks), `enforcement`, and `setup` modes so incomparable times never distort medians, and marks interrupted runs `incomplete`. | Telemetry is strictly local and gitignored; cross-machine aggregation requires running reports where loops ran. |
| Strictly fail-open (Rule #7): unwritable `.cascade/`, missing helper, or malformed rows never alter any verdict, exit code, or stdout/stderr byte, and no gate reads telemetry. | Corrupt or truncated local lines are skipped rather than blocking work. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t149-validator-runtime-telemetry",
  "phase": "design",
  "examined": [
    "tests/loop.sh:310",
    "tests/enforcement.sh:21",
    "tests/ac/t69_gradle_tuning.sh:371",
    "install.sh:247",
    ".gitignore:4",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T149 instruments tests/loop.sh and tests/enforcement.sh to write local telemetry under .cascade/, adds .cascade/telemetry.tsv and .cascade/telemetry.lock to .gitignore and install.sh, and ships tests/telemetry.sh + tests/lib/telemetry.py; any stdout/stderr output or failure from telemetry would break t69_gradle_tuning.sh baseline parity or alter loop verdicts, and new shipped files must be listed in t69_gradle_tuning.sh expected_install.",
  "verdict": "clear",
  "reason": "D1 prompt budget is unchanged because seam.py is untouched. All telemetry writes use flock + atomic replace and are strictly fail-open with zero stdout/stderr output, no gate reads telemetry, tests/lib/affected.py is untouched, .gitignore and install.sh ignore the new .cascade/ files, and t69_gradle_tuning.sh expected_install is updated in scope.",
  "findings": [],
  "impact": {
    "digest": "91025ceff395e5e82b3294d8cd990ca0576a026b66a0d497fe0cb8d5016378aa",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T149 appends documentation to USAGE.md without touching discovery-decisions behavior; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T149 appends documentation to USAGE.md without modifying discovery.py or affected.py; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "T149 instruments tests/enforcement.sh cleanly without altering T27/T36 execution-review fixtures or discovery.py; t145_discovery_execution.sh stays green."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "reason": "docs/cascade/regress.md:178 runs tests/ac/t69_gradle_tuning.sh; T149 adds ./tests/telemetry.sh and ./tests/lib/telemetry.py to expected_install and preserves byte-identical loop.sh output when BDD_GRADLE_TUNING=off."
      },
      "UNK-717858c5": {
        "status": "scope_reviewed",
        "reason": "The pack repo is non-Gradle; all planned paths (telemetry.py, telemetry.sh, loop.sh, enforcement.sh, .gitignore, install.sh, t69_gradle_tuning.sh, USAGE.md, and T149's execution review) were reviewed manually."
      },
      "UNK-36cb5a1c": {
        "status": "scope_reviewed",
        "reason": "Only trailing advisory text-hint rows over historical slice docs were truncated; all direct accepted-spec, regression, and unknown rows are preserved and dispositioned."
      }
    }
  }
}
```

## Contract

1. **Bounded, locked, gitignored local storage (`.cascade/telemetry.tsv`).** Add
   `tests/lib/telemetry.py` managing `.cascade/telemetry.tsv` (gitignored alongside
   `.cascade/telemetry.lock` in both `.gitignore` and `install.sh`). Each row has exactly 11
   tab-separated fields:
   `ts_ms\trun_id\tkind\tcommit\tfingerprint\tslice\tcheck_id\tresult\tduration_ms\tmode\tparent_run_id`
   - `ts_ms`: integer epoch milliseconds.
   - `run_id`: unique per-invocation identifier (`<kind>-<ts>-<pid>-<hex>`).
   - `kind`: `loop` or `enforcement`.
   - `commit`: 40-hex `HEAD` commit SHA, or `-` when unavailable.
   - `fingerprint`: worktree fingerprint (`cascade_worktree_sha`), or `-` when unavailable.
   - `slice`: current slice slug, or `-`.
   - `check_id`: sanitized check identifier (`\t`, `\r`, `\n` collapsed to single spaces, max 200
     chars). **Never** record command stdout/stderr or environment variable values.
   - `result`: one of `pass`, `fail`, `skip`, `incomplete`.
   - `duration_ms`: non-negative integer milliseconds (measured via monotonic clock).
   - `mode`: one of `alone`, `cached`, `batched`, `enforcement`, `setup`, `run`.
   - `parent_run_id`: parent `loop` `run_id` when executed as a validator inside `tests/loop.sh`
     (passed via `BDD_TELEMETRY_PARENT`), or `-` when standalone.
   - **Concurrency & crash safety:** All mutations acquire an exclusive `fcntl.flock` lock on
     `.cascade/telemetry.lock` and commit rewrites/trims via a sibling temp file + atomic
     `os.replace` so concurrent writers (e.g. standalone `enforcement.sh` overlapping a loop) and
     `SIGKILL` never drop or corrupt rows.
   - **Whole-run size cap:** Enforce `MAX_LINES = 5000` rows on writes. When exceeding 5,000 rows,
     drop the oldest **whole runs** (by first appearance of `run_id`) until `<= 5000` rows remain
     (falling back to newest-line slicing only if a single run exceeds 5,000 rows), so a kept run
     never loses its `run` lifecycle row.
2. **Run lifecycle (`start`, `record`, `finish`) and true wall-time accounting.**
   - `telemetry.py start <root> <run_id> <kind> <commit> <fingerprint> <slice> [parent_run_id]`:
     writes an initial run row (`check_id=<kind>:run`, `result=incomplete`, `duration_ms=0`,
     `mode=run`) immediately before checks execute so any interruption (`SIGINT`, `SIGTERM`,
     `SIGKILL`, or crash) leaves the run visibly `incomplete` while retaining every
     already-completed check row.
   - `telemetry.py record <root> <run_id> <kind> <commit> <fingerprint> <slice> <check_id> <result> <duration_ms> <mode> [parent_run_id]`:
     appends one sanitized check row immediately under the lock.
   - `telemetry.py finish <root> <run_id> <kind> <commit> <fingerprint> <slice> <result> <total_ms> [parent_run_id]`:
     under the lock, sums `checks_sum_ms` over all non-`run` rows for `run_id`, appends one
     `check_id=<kind>:setup`, `result=pass`, `duration_ms=max(0, total_ms - checks_sum_ms)`,
     `mode=setup` row, and atomically updates `run_id`'s `<kind>:run` row to `result=<pass|fail>`
     and the **actual measured** `duration_ms=total_ms` (never inflating `total_ms` to
     `max(total_ms, checks_sum_ms)` so any double-counting bug is exposed by sum-vs-total checks!).
   - **Fail-open (Rule #7):** All write commands swallow `OSError`/`PermissionError` (unwritable
     `.cascade/`, read-only or directory `.cascade/telemetry.tsv`), emit zero stdout/stderr, and
     exit `0`. No gate reads telemetry.
3. **Loop instrumentation (`tests/loop.sh`).**
   - Instrument `tests/loop.sh` (only when `--list` is not set and after `LOOP REFUSED` preflight
     checks pass) using monotonic milliseconds, guarded so a missing `tests/lib/telemetry.py` or
     empty timestamp never triggers arithmetic errors or prints output:
     - emit `start` with `kind=loop` and export `BDD_TELEMETRY_PARENT="$_tel_run"` to child
       validators;
     - for each cache-hit validator, record `result=pass`, `mode=cached`, elapsed ms;
     - for each Gradle batched segment (`run_segment`):
       - if it proves `m >= 1` lines in `seg_ms` ms, record each proven validator row with
         `result=pass`, `mode=batched`, and `seg_ms // m` ms (with `seg_ms % m` on the first proven
         line of the segment) so batched rows are separated from `alone` and their sum equals
         `seg_ms` without double-counting;
       - if it proves `m == 0` lines in `seg_ms` ms (failed batch falling back to alone runs),
         record one `check_id=gradle:batch-fallback#<from>`, `result=fail`, `duration_ms=seg_ms`,
         `mode=batched` row so costly failed batches are accounted visibly instead of hidden in
         `loop:setup`;
     - for each validator run alone (including zero-test-guard failures), record `result=pass|fail`,
       `mode=alone`, elapsed ms;
     - on normal completion (just before `exit 0` or `exit 1`, never in the `EXIT` lock-cleanup trap
       so interrupted runs stay `incomplete`), call `finish` with `pass` or `fail` and true elapsed
       ms.
   - Preserve every verdict line, exit code, stdout/stderr byte, and validator execution order.
4. **Enforcement instrumentation (`tests/enforcement.sh`).**
   - Instrument `tests/enforcement.sh` (best-effort fail-open, safe when `telemetry.py` is missing,
     zero stdout/stderr change):
     - emit `start` with `kind=enforcement` and `parent_run_id=${BDD_TELEMETRY_PARENT:--}`;
     - call `_enf_mark` immediately before the first check (`T8`) so header/helper setup time is
       excluded from `T8` and captured in `enforcement:setup`;
     - inside `t()` record each check ID (`T8`–`T96`) with `pass`/`fail`, elapsed ms since
       `_enf_prev_ms`, `mode=enforcement`, and reset `_enf_prev_ms` **after** the telemetry write so
       telemetry write time is not charged to the following check;
     - provide public helper `t_skip <ID> <msg>` (printing `SKIP  <ID>  <msg>` and recording
       `result=skip`, `mode=enforcement`, resetting `_enf_prev_ms` after the write) and use it from
       `layer2()` and direct `SKIP` paths (recording individual IDs where a skip covers T22–T24);
     - at normal script completion (right before final `exit`), call `finish` with `pass` or `fail`
       and true total elapsed ms so `enforcement:setup` accounts for setup/teardown time and
       interrupted runs stay `incomplete`.
5. **Read-only report (`bash tests/telemetry.sh`).** Add `tests/telemetry.sh` invoking
   `python3 -B "$ROOT/tests/lib/telemetry.py" report "$ROOT" "$@"`:
   - Supports `--root <dir>`, `--kind loop|enforcement|all` (default `all`), `--mode <mode>`.
   - Strictly read-only: never creates or modifies `.cascade/telemetry.tsv`, `.cascade/telemetry.lock`,
     or any repo file; ignores malformed lines cleanly; prints `TELEMETRY empty` (exit `0`) when no
     valid rows exist.
   - Groups non-`run` check rows by `(kind, check_id, mode)` so `alone`, `cached`, `batched`,
     `enforcement`, and `setup` are never mixed.
   - Sorts checks by median `duration_ms` descending (tie-break by `check_id`, `kind`, `mode`
     ascending) and prints:
     `CHECK  <check_id>  kind=<kind>  mode=<mode>  median_ms=<int>  samples=<n>  pass=<p>  fail=<f>  skip=<s>`
   - Prints each incomplete run as:
     `INCOMPLETE  run_id=<id>  kind=<kind>  slice=<slice>  commit=<sha>  completed_checks=<c>`
   - Prints final summary line:
     `SUMMARY  runs=<total>  complete=<comp>  incomplete=<inc>  checks=<distinct>`
     where `runs`, `complete`, and `incomplete` count runs having a `run` lifecycle row (`complete`
     = `pass`/`fail`, `incomplete` = `incomplete`); any externally orphaned check rows without a
     `run` row still contribute to `CHECK` medians and `checks=<distinct>` without being miscounted
     as incomplete runs.
6. **Packaging & documentation.**
   - Update `.gitignore` and `install.sh` to ignore `.cascade/telemetry.tsv` and
     `.cascade/telemetry.lock`.
   - `install.sh` automatically ships `tests/telemetry.sh` and `tests/lib/telemetry.py`; update
     `expected_install` in `tests/ac/t69_gradle_tuning.sh` to require both paths.
   - Document `bash tests/telemetry.sh` and `.cascade/telemetry.tsv` in `USAGE.md`.
   - No gate (`.githooks/pre-commit`, `.claude/hooks/stop_guard.py`, `tests/lib/autopilot.py`,
     `.claude/hooks/seam.py`, `tests/lib/affected.py`) reads telemetry.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t149_validator_runtime_telemetry.sh |
|---|---|
| AC1 | In an installed copy (`install.sh --no-plugin`) using `install.sh`'s actual `.gitignore` (no blanket `.cascade/`), running `tests/loop.sh` with a slow helper script (`bash slow_check.sh`, 0.45s, emitting a secret token and `$SECRET_ENV_KEY`), a fast check (`true`), and a failing helper script (`bash fail_check.sh`, 0.25s, emitting a secret token and exiting 1) records 11-column rows in gitignored `.cascade/telemetry.tsv` (and `.cascade/telemetry.lock` is gitignored) without leaking command stdout or environment variable values; `bash tests/telemetry.sh` is strictly read-only, sorts slow before fast by median duration descending, reports accurate sample/pass/fail counts, preserves the failed check's time and `fail` result, and agrees with externally measured wall time. |
| AC2 | Cache-hit validators (`mode=cached`), successful shared Gradle-batched validators (`mode=batched`, proving 2 lines in 1 build without double-counting), and failed Gradle batch fallback (`gradle:batch-fallback#<from>`, `result=fail`, `mode=batched`) are recorded and reported in separate modes from `mode=alone`; for every completed run, `loop:setup` is present and `sum(check rows + setup row)` agrees with both the stored `loop:run` `duration_ms` (within `±150 ms`) and externally measured wall time (within `±1500 ms`). |
| AC3 | Interrupting `tests/loop.sh` mid-run (`SIGKILL` after check 1 finishes and while check 2 sleeps) leaves the run visibly marked `incomplete` in `.cascade/telemetry.tsv`, retains completed check 1's row, and causes `bash tests/telemetry.sh` to print an `INCOMPLETE` line and `incomplete=1` in `SUMMARY`. |
| AC4 | Running an extracted slice of the installed `tests/enforcement.sh` (`T8`–`T10`, plus fail and `t_skip` checks) inside `tests/loop.sh` records per-check `kind=enforcement` rows (`mode=enforcement`) linked via `parent_run_id == loop_run_id`, with setup charged to `enforcement:setup` rather than `T8`, and sum agreeing with total wall time; making `.cascade/` unwritable (`chmod 555` / read-only file) AND removing `tests/lib/telemetry.py` each leave full normalized stdout+stderr, verdicts, and exit codes of both `tests/loop.sh` and `tests/enforcement.sh` identical. |
| AC5 | Whole-run trimming enforces the 5,000-line cap by dropping oldest whole runs (keeping complete newest runs intact, verified in `SUMMARY`), while externally orphaned check rows still contribute to medians without breaking `SUMMARY`; two concurrent writers (`flock` + atomic replace) lose zero rows and produce zero malformed lines; `--kind` and `--mode` filters work; an empty repo prints `TELEMETRY empty` (exit `0`); malformed lines are ignored cleanly. |
| AC6 | `install.sh --no-plugin` ships `tests/telemetry.sh` and `tests/lib/telemetry.py`; root `.gitignore` ignores `.cascade/telemetry.tsv` and `.cascade/telemetry.lock`; no gate (`pre-commit`, `stop_guard.py`, `autopilot.py`, `seam.py`, `affected.py`) references `telemetry.tsv` or `telemetry.py`; `USAGE.md` documents `tests/telemetry.sh` and `.cascade/telemetry.tsv`. |

## Exclusions

No dependency-aware test selection (T150), no shadow validation (T151), no escalation policy (T152),
no selective acceptance (T153), no gate reading telemetry, and no prompt-hook changes (`D1`
unchanged).
