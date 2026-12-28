# Stage 05b — T149 validator runtime telemetry — SPEC

Story T149 ([brief](05b-briefs.md#L193), no separate PRD ID). Record wall time and outcome for every
goal validator in `tests/loop.sh` and every enforcement check in `tests/enforcement.sh` to a bounded
local gitignored file (`.cascade/telemetry.tsv`), paired with a read-only median-sorted report
(`bash tests/telemetry.sh`), while keeping all verdicts, exit codes, output lines, affected-law
selection, and D1 prompt budget completely unchanged.
[Series](selective-validation-spec.md#t149) · [Plan](plans/05b-t149-validator-runtime-telemetry.md).

## Before vs after

Today `.cascade/loop-history` stores only one summary line per `tests/loop.sh` pass (score and first
failure), with no per-validator timings and no per-check timings inside `tests/enforcement.sh`.

```mermaid
flowchart LR
  Loop[tests/loop.sh] --> Hist[.cascade/loop-history: 1 line per pass]
  Enf[tests/enforcement.sh: 76 checks] -. no timing .-> Loop
```

After T149, `tests/loop.sh` and `tests/enforcement.sh` emit best-effort per-check and setup rows
into bounded `.cascade/telemetry.tsv` (never changing a verdict or stdout), and
`bash tests/telemetry.sh` renders a read-only median-sorted report separating incompatible run modes
and highlighting incomplete runs.

```mermaid
flowchart LR
  Loop[tests/loop.sh: alone / cached / batched / setup] -. fail-open .-> Store[.cascade/telemetry.tsv <= 5000 lines]
  Enf[tests/enforcement.sh: T8-T96 / setup] -. fail-open .-> Store
  Store --> Rep[bash tests/telemetry.sh: read-only median report + INCOMPLETE runs]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Measures real per-validator and per-enforcement-check median durations across slices so T150–T153 and speedup work rely on measured timings rather than check counts. | Adds lightweight per-check timestamp/append calls (~2–3 s across 76 enforcement checks) to local `.cascade/telemetry.tsv`. |
| Separates `alone`, `cached`, `batched`, `enforcement`, and `setup` modes so incomparable times never distort medians, and marks interrupted runs `incomplete`. | Telemetry is strictly local and gitignored; cross-machine aggregation requires running reports where loops ran. |
| Strictly fail-open (Rule #7): unwritable `.cascade/`, missing helper, or malformed rows never alter any verdict, exit code, or stdout line, and no gate reads telemetry. | Corrupt or truncated local lines are skipped rather than blocking work. |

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
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T149 instruments tests/loop.sh and tests/enforcement.sh to write local telemetry under .cascade/ and ships tests/telemetry.sh + tests/lib/telemetry.py via install.sh; any stdout/stderr output or failure from telemetry would break t69_gradle_tuning.sh baseline parity or alter loop verdicts, and new shipped files must be listed in t69_gradle_tuning.sh expected_install.",
  "verdict": "clear",
  "reason": "D1 prompt budget is unchanged because seam.py is untouched. All telemetry writes are fail-open (swallowing OSError and suppressing stderr) with zero stdout/stderr output, no gate reads telemetry, tests/lib/affected.py is untouched, and t69_gradle_tuning.sh expected_install is updated in scope.",
  "findings": [],
  "impact": {
    "digest": "841175561dfe4493caaf4b8bec315d477d803443fefa2e2ad626ba602cbfb189",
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
        "reason": "The pack repo is non-Gradle; all planned paths (telemetry.py, telemetry.sh, loop.sh, enforcement.sh, t69_gradle_tuning.sh, USAGE.md, and T149's execution review) were reviewed manually."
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

1. **Bounded local storage (`.cascade/telemetry.tsv`).** Add `tests/lib/telemetry.py` managing
   `.cascade/telemetry.tsv` (gitignored under `.cascade/`). Each row has exactly 10 tab-separated
   fields:
   `ts_ms\trun_id\tkind\tcommit\tfingerprint\tslice\tcheck_id\tresult\tduration_ms\tmode`
   - `ts_ms`: integer epoch milliseconds.
   - `run_id`: unique per-invocation identifier (`<kind>-<ts>-<pid>-<hex>`).
   - `kind`: `loop` or `enforcement`.
   - `commit`: 40-hex `HEAD` commit SHA, or `-` when unavailable.
   - `fingerprint`: worktree fingerprint (`cascade_worktree_sha`), or `-` when unavailable.
   - `slice`: current slice slug, or `-`.
   - `check_id`: sanitized check identifier (`\t`, `\r`, `\n` collapsed to single spaces, max 200
     chars). **Never** record command stdout/stderr or environment variable values.
   - `result`: one of `pass`, `fail`, `skip`, `incomplete`, `complete`.
   - `duration_ms`: non-negative integer milliseconds (measured via monotonic clock when available).
   - `mode`: one of `alone`, `cached`, `batched`, `enforcement`, `setup`, `run`.
   - Enforce a hard size cap of `MAX_LINES = 5000` rows on writes, trimming oldest rows while
     preserving the newest rows.
2. **Run lifecycle (`start`, `record`, `finish`) and setup accounting.**
   - `telemetry.py start <root> <run_id> <kind> <commit> <fingerprint> <slice>`: writes an initial
     run row (`check_id=<kind>:run`, `result=incomplete`, `duration_ms=0`, `mode=run`) immediately
     before checks execute so any interruption (`SIGINT`, `SIGTERM`, `SIGKILL`, or crash) leaves the
     run visibly `incomplete` while retaining every already-completed check row.
   - `telemetry.py record <root> <run_id> <kind> <commit> <fingerprint> <slice> <check_id> <result> <duration_ms> <mode>`:
     appends one sanitized check row immediately (never buffered only in memory).
   - `telemetry.py finish <root> <run_id> <kind> <commit> <fingerprint> <slice> <result> <total_ms>`:
     computes `checks_sum_ms` over all non-`run` rows recorded for `run_id`, emits one
     `check_id=<kind>:setup`, `result=pass`, `duration_ms=max(0, total_ms - checks_sum_ms)`,
     `mode=setup` row, and updates the `run_id`'s `<kind>:run` row in place to
     `result=<pass|fail>` (`complete` lifecycle) and `duration_ms=max(total_ms, checks_sum_ms)` so
     `sum(check rows + setup row)` agrees with the run's wall time within `±150 ms`.
   - **Fail-open (Rule #7):** All write commands swallow `OSError`/`PermissionError` (e.g., unwritable
     `.cascade/` or read-only/directory `.cascade/telemetry.tsv`), emit zero stdout/stderr, and exit
     `0`. No gate reads telemetry.
3. **Loop instrumentation (`tests/loop.sh`).**
   - Instrument `tests/loop.sh` (only when `--list` is not set and after `LOOP REFUSED` preflight
     checks pass) using monotonic milliseconds, wrapped in `2>/dev/null || true`:
     - emit `start` with `kind=loop`;
     - for each cache-hit validator, record `result=pass`, `mode=cached`, elapsed ms;
     - for each Gradle batched segment (`run_segment`) proving `m >= 1` lines in `seg_ms` ms, record
       each proven validator row with `result=pass`, `mode=batched`, and `seg_ms // m` ms (with
       `seg_ms % m` on the first proven line of the segment) so batched rows are separated from
       `alone` and their sum equals `seg_ms` without double-counting;
     - for each validator run alone (including zero-test-guard failures), record `result=pass|fail`,
       `mode=alone`, elapsed ms;
     - on normal completion (just before `exit 0` or `exit 1`, never in the `EXIT` lock-cleanup trap
       so interrupted runs stay `incomplete`), call `finish` with `pass` or `fail` and total elapsed
       ms.
   - Preserve every verdict line, exit code, stdout/stderr byte, and validator execution order.
4. **Enforcement instrumentation (`tests/enforcement.sh`).**
   - Instrument `tests/enforcement.sh` (best-effort fail-open, zero stdout/stderr change):
     - emit `start` with `kind=enforcement` and record monotonic start ms;
     - inside `t()` record each check ID (`T8`–`T96`) with `pass`/`fail`, elapsed ms since previous
       check, `mode=enforcement`;
     - inside `layer2()` (and skipped checks) record `result=skip`, elapsed ms, `mode=enforcement`;
     - at normal script completion (right before final `exit`), call `finish` with `pass` or `fail`
       and total elapsed ms so `enforcement:setup` accounts for setup/teardown time and interrupted
       runs stay `incomplete`.
5. **Read-only report (`bash tests/telemetry.sh`).** Add `tests/telemetry.sh` invoking
   `python3 -B "$ROOT/tests/lib/telemetry.py" report "$ROOT" "$@"`:
   - Supports `--root <dir>`, `--kind loop|enforcement|all` (default `all`), `--mode <mode>`.
   - Strictly read-only: never creates or modifies `.cascade/telemetry.tsv` or any repo file; ignores
     malformed lines cleanly; prints `TELEMETRY empty` (exit `0`) when no valid rows exist.
   - Groups non-`run` check rows by `(kind, check_id, mode)` so `alone`, `cached`, `batched`,
     `enforcement`, and `setup` are never mixed.
   - Sorts checks by median `duration_ms` descending (tie-break by `check_id`, `kind`, `mode`
     ascending) and prints:
     `CHECK  <check_id>  kind=<kind>  mode=<mode>  median_ms=<int>  samples=<n>  pass=<p>  fail=<f>  skip=<s>`
   - Prints each incomplete run as:
     `INCOMPLETE  run_id=<id>  kind=<kind>  slice=<slice>  commit=<sha>  completed_checks=<c>`
   - Prints final summary line:
     `SUMMARY  runs=<total>  complete=<comp>  incomplete=<inc>  checks=<distinct>`
6. **Packaging & documentation.**
   - `install.sh` automatically ships `tests/telemetry.sh` and `tests/lib/telemetry.py`; update
     `expected_install` in `tests/ac/t69_gradle_tuning.sh` to require both paths.
   - Document `bash tests/telemetry.sh` and `.cascade/telemetry.tsv` in `USAGE.md`.
   - Leave `tests/lib/affected.py`, `.claude/hooks/seam.py`, `tests/inv/*`, `.githooks/pre-commit`,
     `.claude/hooks/stop_guard.py`, `tests/lib/autopilot.py`, and `install.sh` untouched.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t149_validator_runtime_telemetry.sh |
|---|---|
| AC1 | In an installed copy (`install.sh --no-plugin`), running `tests/loop.sh` with a slow check (`sleep 0.45`), a fast check (`true`), and a failing check (`sleep 0.25 && exit 1`) records rows in gitignored `.cascade/telemetry.tsv` without leaking command stdout or environment variable values; `bash tests/telemetry.sh` is strictly read-only, sorts slow before fast by median duration descending, reports accurate sample/pass/fail counts, and preserves the failed check's time and `fail` result. |
| AC2 | Cache-hit validators (`mode=cached`) and shared Gradle-batched validators (`mode=batched`, proving 2 lines in 1 build with exact segment time split) are recorded and reported in separate modes from `mode=alone`; for every completed run, a `loop:setup` row is present and `sum(check rows + setup row)` agrees with the run's wall time within `±150 ms`. |
| AC3 | Interrupting `tests/loop.sh` mid-run (`SIGKILL` after check 1 finishes and while check 2 sleeps) leaves the run visibly marked `incomplete` in `.cascade/telemetry.tsv`, retains completed check 1's row, and causes `bash tests/telemetry.sh` to print an `INCOMPLETE` line and `incomplete=1` in `SUMMARY`. |
| AC4 | Running an extracted slice of the installed `tests/enforcement.sh` (`T8`–`T10`, plus fail and skip checks) records per-check `kind=enforcement` rows (`mode=enforcement`) plus `enforcement:setup` and `enforcement:run` whose sum agrees with wall time; making `.cascade/` unwritable (`chmod 555` / read-only file) leaves `tests/loop.sh` and `tests/enforcement.sh` stdout, verdicts, and exit codes identical with zero telemetry errors. |
| AC5 | Writing >5,000 rows trims `.cascade/telemetry.tsv` to `<= 5000` lines keeping the newest rows; `--kind` and `--mode` filters work; an empty repo prints `TELEMETRY empty` (exit `0`); malformed lines in `.cascade/telemetry.tsv` are ignored without crashing `telemetry.sh`. |
| AC6 | `install.sh --no-plugin` ships `tests/telemetry.sh` and `tests/lib/telemetry.py`; `tests/lib/affected.py`, `.claude/hooks/seam.py`, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`, and `tests/lib/autopilot.py` are unchanged; `USAGE.md` documents `tests/telemetry.sh` and `.cascade/telemetry.tsv`. |

## Exclusions

No dependency-aware test selection (T150), no shadow validation (T151), no escalation policy (T152),
no selective acceptance (T153), no gate reading telemetry, and no prompt-hook changes (`D1`
unchanged).
