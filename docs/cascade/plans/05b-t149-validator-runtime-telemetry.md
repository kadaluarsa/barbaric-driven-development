# Stage 05b — PLAN

## Goal

Deliver the [T149 contract](../05b-t149-validator-runtime-telemetry.md) by recording per-validator
and per-enforcement-check runtime telemetry to a bounded local gitignored file
(`.cascade/telemetry.tsv`) with a read-only median-sorted report (`bash tests/telemetry.sh`),
keeping all loop/enforcement verdicts, exit codes, stdout, affected-law selection, and D1 prompt
budget completely unchanged.

## In scope this execute

- [ ] Run goal reset at EXECUTE start, verify carry-out of T145 to the regression suite and brief
  archival, write the EXECUTE goal with the validators below, and confirm the T149 frozen oracle
  fails before implementation.
- [ ] Add `tests/lib/telemetry.py` implementing:
  - bounded local storage under `.cascade/telemetry.tsv` (5,000-line cap trimming oldest rows while
    preserving the newest runs, never writing command output or environment values);
  - `start`, `record`, and `finish` subcommands that record `ts_ms`, `run_id`, `kind`, `commit`,
    `fingerprint`, `slice`, `check_id`, `result` (`pass`, `fail`, `skip`, `incomplete`, `complete`),
    `duration_ms`, and `mode` (`alone`, `cached`, `batched`, `enforcement`, `setup`, `run`), computing
    the `setup` row so `sum(check rows + setup row)` agrees with run wall time and leaving interrupted
    runs visibly marked `incomplete`;
  - fail-open error handling so an unwritable or missing `.cascade/` never alters exit status or
    emits errors;
  - read-only `report` subcommand grouping checks by `(kind, check_id, mode)` (never mixing cached,
    batched, and alone times), sorting by median duration descending with sample and outcome counts,
    and surfacing any incomplete runs.
- [ ] Add `tests/telemetry.sh` thin read-only wrapper invoking `tests/lib/telemetry.py report`.
- [ ] Instrument `tests/loop.sh` (best-effort fail-open, zero stdout/stderr change) to record
  `start`, each goal validator with exact mode (`alone`, `cached`, `batched` with exact segment
  wall-time split), and normal-exit `finish` with `setup` row.
- [ ] Instrument `tests/enforcement.sh` (best-effort fail-open, zero stdout/stderr change) to record
  `start`, each enforcement check (`T8`–`T96`, pass/fail/skip), and normal-exit `finish` with
  `setup` row.
- [ ] Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to include `./tests/telemetry.sh`
  and `./tests/lib/telemetry.py` (shipped automatically by `install.sh`).
- [ ] Document `bash tests/telemetry.sh` and `.cascade/telemetry.tsv` in `USAGE.md`.
- [ ] Author and commit `docs/cascade/05b-t149-validator-runtime-telemetry-execution-review.md`
  reconciling this slice's execution diff before acceptance.

## Out of scope this execute

No edits to `tests/ac/t149_validator_runtime_telemetry.sh`,
`docs/cascade/05b-t149-validator-runtime-telemetry.oracle`,
`docs/cascade/05b-t149-validator-runtime-telemetry.md`, `tests/lib/affected.py`,
`.claude/hooks/seam.py` (D1), `tests/inv/*`, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`,
`tests/lib/autopilot.py`, `install.sh`, or T150–T153 features.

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
invocation so 40 mutants finish in ~5–8 minutes!).

## Ask of you

1. Approve the T149 spec, plan and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. I1–I18 held. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400
  bytes over release 3.5.6.
