# Stage 05b — PLAN

## Goal

Deliver the [T149 contract](../05b-t149-validator-runtime-telemetry.md) by recording per-validator
and per-enforcement-check runtime telemetry to a bounded, gitignored, lock-protected local file
(`.cascade/telemetry.tsv`) with a read-only median-sorted report (`bash tests/telemetry.sh`),
keeping all loop/enforcement verdicts, exit codes, stdout, affected-law selection, and D1 prompt
budget completely unchanged.

## In scope this execute

- [ ] Run goal reset at EXECUTE start, verify carry-out of T145 to the regression suite and brief
  archival, write the EXECUTE goal with the validators below, and confirm the T149 frozen oracle
  fails before implementation.
- [ ] Add `tests/lib/telemetry.py` implementing:
  - bounded local storage under `.cascade/telemetry.tsv` with 11 tab-separated fields (including
    `parent_run_id` so nested `enforcement.sh` runs link to their parent `loop.sh` run), protected
    by `fcntl.flock` on `.cascade/telemetry.lock` and atomic temp-file `os.replace` rewrites so
    concurrent writers and `SIGKILL` never lose or corrupt rows;
  - whole-run trimming at `MAX_LINES = 5000` (dropping oldest complete runs by `run_id` order so
    run lifecycle rows stay intact), never recording command stdout/stderr or environment values;
  - `start`, `record`, and `finish` subcommands that record true measured wall time on the `run`
    row (never inflating `total_ms` to hide double-counting), compute `setup` as
    `max(0, total_ms - checks_sum_ms)`, leave interrupted runs visibly marked `incomplete`, and
    swallow write errors fail-open (Rule #7);
  - read-only `report` subcommand grouping non-`run` rows by `(kind, check_id, mode)`, sorting by
    median duration descending with sample/pass/fail/skip counts, reporting `INCOMPLETE` runs, and
    clearly defining `SUMMARY` counts (counting runs with a `run` row while still including any
    externally orphaned check rows in check medians).
- [ ] Add `tests/telemetry.sh` thin read-only wrapper invoking `tests/lib/telemetry.py report`.
- [ ] Instrument `tests/loop.sh` (best-effort fail-open, zero stdout/stderr change) to export
  `BDD_TELEMETRY_PARENT` to validators, record `start`, each goal validator (`alone`, `cached`,
  `batched` with exact segment wall-time split when `m >= 1` and a `gradle:batch-fallback#<from>`
  `fail`/`batched` row when `m == 0`), and normal-exit `finish` with `setup` row.
- [ ] Instrument `tests/enforcement.sh` (best-effort fail-open, zero stdout/stderr change) with
  `start`, a pre-check mark before `T8` (so header/helper setup is charged to `enforcement:setup`
  rather than `T8`), per-check `t()` and public `t_skip <ID> <msg>` helpers (resetting the timer
  after each telemetry write so write overhead is not charged to the next check), and normal-exit
  `finish`.
- [ ] Add `.cascade/telemetry.tsv` and `.cascade/telemetry.lock` to `.gitignore` and `install.sh`
  so both the pack repo and installed product repos gitignore telemetry files automatically.
- [ ] Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to include `./tests/telemetry.sh`
  and `./tests/lib/telemetry.py`.
- [ ] Document `bash tests/telemetry.sh` and `.cascade/telemetry.tsv` in `USAGE.md`.
- [ ] Author and commit `docs/cascade/05b-t149-validator-runtime-telemetry-execution-review.md`
  reconciling this slice's execution diff before acceptance.

## Out of scope this execute

No edits to `tests/ac/t149_validator_runtime_telemetry.sh`,
`docs/cascade/05b-t149-validator-runtime-telemetry.oracle`,
`docs/cascade/05b-t149-validator-runtime-telemetry.md`, `tests/lib/affected.py`,
`.claude/hooks/seam.py` (D1), `tests/inv/*`, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`,
`tests/lib/autopilot.py`, or T150–T153 features.

## Definition of done

All ACs in `tests/ac/t149_validator_runtime_telemetry.sh` and all validators below pass under
`bash tests/loop.sh`, and `tests/ac/t69_gradle_tuning.sh` stays green:

```sh
bash tests/ac/t149_validator_runtime_telemetry.sh
bash tests/mutants.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None. Keep `tests/lib/telemetry.py` concise and cohesive so `tests/mutants.sh` kills 100% of
sampled mutations cleanly and `tests/ac/t149_validator_runtime_telemetry.sh` runs fast (<15s per
invocation).

## Ask of you

1. Approve the T149 spec, plan and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. I1–I18 held. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400
  bytes over release 3.5.6.
