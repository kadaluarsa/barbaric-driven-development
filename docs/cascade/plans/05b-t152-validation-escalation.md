# Plan — Stage 05b t152-validation-escalation

## Objective

Implement T152 automatic escalation to full validation ([spec](../05b-t152-validation-escalation.md),
[brief](../05b-briefs.md#L226), [series](../selective-validation-spec.md#t152)): add one canonical,
read-only, advisory decision function `decide()` in `tests/lib/val_escalate.py` (with CLI wrapper
`tests/val_escalate.sh`) that returns `targeted` or `full` with every applicable escalation reason
across all seven safety conditions plus explicit `--full` / `BDD_FORCE_FULL=1` and fail-closed
error/timeout/corrupt-evidence handling, ready for T153 to invoke directly.

## In scope this execute

- `tests/lib/val_escalate.py` — new Python module implementing the single canonical `decide()`
  function and CLI (`--root`, `--base`, `--full`, `--failures-json`, `--timeout`, `--json`)
  evaluating all seven escalation conditions independently without short-circuiting, never
  narrowing `full` to `targeted` via any flag or environment variable, and returning `full` on
  any internal error, timeout, or corrupt evidence.
- `tests/val_escalate.sh` — new executable thin read-only CLI wrapper invoking
  `tests/lib/val_escalate.py`.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/val_escalate.sh` and `./tests/lib/val_escalate.py`
  to `expected_install`.
- `USAGE.md` — document `bash tests/val_escalate.sh`, the seven escalation conditions, advisory
  semantics, `--full` / `BDD_FORCE_FULL=1`, and fail-closed error handling.
- `docs/cascade/05b-t152-validation-escalation-execution-review.md` — T145 execution law discovery
  review.

## Out of scope

- Any change to `.claude/hooks/seam.py` (D1 prompt budget stays unchanged).
- Any change to `tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`, `tests/barbar.sh`,
  `tests/lib/affected.py`, `tests/affected.sh`, `tests/lib/test_select.py`,
  `tests/lib/select_deps.json`, `tests/lib/shadow_val.py`, `.githooks/*`, `tests/inv/*`,
  `install.sh`, or CI/nightly workflows.
- Skipping or narrowing any check during a real hop (deferred to human-signed T153).

## Implementation steps

1. **Decision engine (`tests/lib/val_escalate.py`) & CLI (`tests/val_escalate.sh`)**:
   - Reuse `tests/lib/test_select.py` (subprocess with bounded timeout for timeout/crash safety,
     plus `_collect_diff`) and `tests/lib/shadow_val.py` (`selector_version`, `classify_category`,
     committed `docs/cascade/shadow-evidence.jsonl`, and `HEAD:docs/cascade/shadow-resolutions.md`).
   - Implement seven independent condition checks (never short-circuiting so simultaneous triggers
     are all returned):
     1. `_check_shared_enforcement` -> `shared-enforcement-changed`
     2. `_check_selector_changed` -> `selector-changed`
     3. `_check_unproven_scope` -> `unproven-scope` (unknown item, no hop base, unmapped file,
        shallow clone, selector failure/timeout, or empty item list)
     4. `_check_law_ci_install` -> `law-ci-install-changed` (`docs/cascade/laws/`, `tests/inv/`,
        `docs/cascade/envelope.md`, `install.sh`, `.github/`, law/retirement scripts)
     5. `_check_category_open_miss` -> `category-open-miss` (open miss in committed T151 evidence
        for the diff's category)
     6. `_check_evidence_current` -> `evidence-stale-or-absent` (and `corrupt-evidence` on
        malformed/invalid committed JSONL; requires >=1 valid committed `real` observation for the
        category at the current `selector_version`)
     7. `_check_out_of_scope_failure` -> `out-of-scope-failure` (a selected check failed citing a
        repo path outside the union of planned paths and hop diff paths, read from `--failures-json`
        or latest `.cascade/telemetry.tsv` + `.cascade/loop/*.log` on the current commit/worktree).
   - Support `--full` and `BDD_FORCE_FULL=1` (`forced-full`); ignore any narrowing env vars; catch
     all exceptions in `decide()` and return `decision="full"` (`internal-error`).
   - Emit deterministic text (`ESCALATE` + `REASON` lines) and `--json` for T153 consumption.
2. **Install parity & docs**:
   - Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to include `./tests/val_escalate.sh`
     and `./tests/lib/val_escalate.py`.
   - Document T152 in `USAGE.md`.
3. **Verification**:
   - Run `bash tests/ac/t152_validation_escalation.sh` (including 7 red twins), `bash tests/ac/t69_gradle_tuning.sh`,
     `bash tests/ac/t150_dependency_aware_test_selection.sh`, `bash tests/ac/t151_shadow_validation.sh`,
     `bash tests/mutants.sh`, `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`,
     and `bash tests/loop.sh`.

## Definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t152-validation-escalation

VALIDATOR: bash tests/ac/t152_validation_escalation.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
