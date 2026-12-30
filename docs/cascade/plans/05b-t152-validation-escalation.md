# Plan — Stage 05b t152-validation-escalation

## Objective

Implement T152 automatic escalation to full validation ([spec](../05b-t152-validation-escalation.md),
[brief](../05b-briefs.md#L226), [series](../selective-validation-spec.md#t152)): add one canonical,
read-only, advisory decision function `decide()` in `tests/lib/val_escalate.py` (with CLI wrapper
`tests/val_escalate.sh`) that evaluates the full slice from `affected.slice_base`, returns `targeted`
or `full` with every applicable escalation reason across all seven safety conditions plus explicit
`--full` / `BDD_FORCE_FULL=1` and per-step fail-closed error/timeout/corrupt-evidence handling,
and exposes T153-ready selection IDs and digests from the same evaluation.

## In scope this execute

- `tests/lib/val_escalate.py` — new Python module implementing the single canonical `decide()`
  function and CLI (`--root`, `--base`, `--full`, `--failures-json`, `--timeout`, `--json`)
  evaluating all seven named escalation checks independently without short-circuiting, using
  `affected.slice_base` (unioning any explicit `--base` additively and ignoring `CASCADE_HOPSTATE`/
  `CASCADE_ENVELOPE` overrides), reading committed evidence from `HEAD` while widening on working-tree
  corruption or unpromoted local misses via deadline-bounded `shadow_val.py` subprocesses, failing
  closed on unattributed failures or hop-open plan mismatches, returning T153 selection IDs and
  digests, and isolating per-condition errors (`Exception` + `SystemExit`) without losing earlier
  reasons.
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
   - Resolve `slice_base` and `hop_base` cleanly from `root/tests/lib/affected.py` (stripping
     `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE` so env overrides can never narrow); if `--base` is given,
     union its diff additively with `slice_base` (escalating `unproven-scope` if unresolvable).
   - Run `tests/lib/test_select.py` and `tests/lib/shadow_val.py` (`report --json` and
     `report --committed-only --json`) in subprocesses bounded by a shared monotonic deadline
     (`select_timeout`, default 20s) so hangs or `SystemExit` in either helper cannot block or crash.
   - Read committed evidence strictly from `HEAD:docs/cascade/shadow-evidence.jsonl` (requiring >=1
     valid committed `real` failing observation with `green_run == False` at current `selector_version`),
     and also validate working-tree `docs/cascade/shadow-evidence.jsonl` plus unpromoted local misses
     so local state can only widen, never narrow.
   - Read `planned_paths` from `git show <slice_base>:docs/cascade/plans/<stage>-<slice>.md` (never
     uncommitted EXECUTE plan edits), bind telemetry logs strictly to the current run, and fail closed
     on unattributed failures.
   - Implement the seven single-line-dispatched helper checks (`add(_check_...(...))`):
     1. `_check_shared_enforcement` -> `shared-enforcement-changed` (including gate scripts like `tests/mutants.sh`)
     2. `_check_selector_changed` -> `selector-changed`
     3. `_check_unproven_scope` -> `unproven-scope`
     4. `_check_law_ci_install` -> `law-ci-install-changed` (including `docs/cascade/regress.md` and `AGENTS.md`)
     5. `_check_category_open_miss` -> `category-open-miss` (committed + unpromoted local misses, honoring `HEAD`-committed resolutions and recurrence reopening)
     6. `_check_evidence_current` -> `evidence-stale-or-absent` (and `corrupt-evidence`)
     7. `_check_out_of_scope_failure` -> `out-of-scope-failure`
   - Return T153-ready fields (`commit`, `worktree_fp`, `slice_base`, `hop_base`, `selected_ids`,
     `excluded_ids`, `unknown_ids`, `selection_digest`, `evidence_digest`) from the same evaluation.
2. **Install parity & docs**:
   - Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to include `./tests/val_escalate.sh`
     and `./tests/lib/val_escalate.py`.
   - Document T152 in `USAGE.md`.
3. **Verification**:
   - Run `bash tests/ac/t152_validation_escalation.sh` (including 7/7 red twins),
     `bash tests/ac/t69_gradle_tuning.sh`, `bash tests/ac/t150_dependency_aware_test_selection.sh`,
     `bash tests/ac/t151_shadow_validation.sh`, `bash tests/mutants.sh`,
     `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`, and `bash tests/loop.sh`.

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
