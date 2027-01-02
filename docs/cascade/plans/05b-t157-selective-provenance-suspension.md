# Stage 05b — t157 selective provenance and suspension — PLAN

## Goal

Close W1 items F13, F14, F16, F21 and the two T153 hook findings. A green targeted run must have reproducible evidence. Full gates remain authoritative.

## In scope this execute

- `tests/lib/selective.py` — trace each activation to origin, validate receipts and commit-bound manifests, join failures against pending exclusions, and persist category suspension. Extend the existing CLI.
- `.githooks/pre-commit` — reject selective diff errors and unavailable verification on governed changes. Reject invalid targeted evidence on an acceptance transition before human shortcuts.
- `.claude/hooks/hop_guard.py` — protect all three selective evidence paths on Codex patches, including creation and deletion.
- `tests/selective.sh` — add a capture-ci shell mode that preserves the exact workflow run lines and fails when the suite or log write fails.
- `tests/loop.sh` — publish a targeted receipt atomically only after a stable selection and durable manifest. Preserve the full receipt and OFF fast path.
- `.claude/hooks/stop_guard.py` — require current targeted evidence before accepting the loop result, including plugin mode.
- `tests/lib/autopilot.py` — recheck the receipt after a successful rerun using the pre-edge hop context.
- `tests/barbar.sh` — retain full gates, expose enforcement failure IDs for CI and propagate reconciliation errors.
- `.github/workflows/control-line.yml` — capture exact failures from the farm and regression shards with original exit status. Report only matched exclusions.
- `.github/workflows/nightly.yml` — apply the same read-only attribution to enforcement and regression jobs.
- `USAGE.md` — document evidence lifecycle, publication, missing history, rotation and operator recovery.

- `docs/cascade/05b-t157-selective-provenance-suspension-execution-review.md` — record the actual diff, law assessment and impact evidence.

## Order and verification

1. Reproduce the failing cases with `bash tests/ac/t157_selective_provenance_suspension.sh`. Fix provenance and staged/patch guards first.
2. Add manifest validation and atomic receipt publication, then verify both acceptance paths. Test writes, retries, rotation and ancestry before wiring the same join to CI.
3. Refresh execution evidence with `bash tests/discovery.sh impact --diff` and `bash tests/discovery.sh review-exec`. Inspect the diff against the eleven product and documentation paths plus the execution review.
4. At EXECUTE start use `bash tests/goal.sh reset` and retain the generated GOAL_STAGE and GOAL_SLICE. Set these validators for `bash tests/loop.sh`.

```
VALIDATOR: bash tests/ac/t157_selective_provenance_suspension.sh
VALIDATOR: bash tests/ac/t151_shadow_validation.sh
VALIDATOR: bash tests/ac/t152_validation_escalation.sh
VALIDATOR: bash tests/ac/t153_selective_acceptance.sh
VALIDATOR: bash tests/ac/t156_selector_completeness_hardening.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/enforcement.sh # standing
```

## Out of scope this execute

No activation, publication to a remote, new dependencies, change to human signatures, D1, the oracle, T153 fixtures, selector classification, or t158 discovery rules. No narrowing of merge, CI or nightly. Keep the existing regression inventory exact.

## Definition of done

Every listed validator passes with T153 OFF, review-exec passes, and each fixture produces the expected outcome for both matching and mismatching evidence. Preserve the original failures in full CI jobs.

## Risks and decisions

A clean clone cannot infer local exclusions. Published manifests are optional diagnostic input only. Missing data must be visible. A verified activation origin establishes Git history, not the identity of a signer. The full-run marker uses the installed ignore rule for .cascade/loop/ in install.sh:247. No installer change or new authority is required.
