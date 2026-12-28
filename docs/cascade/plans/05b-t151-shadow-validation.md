# Plan — Stage 05b t151-shadow-validation

## Objective

Implement T151 shadow validation and missed-failure detection ([spec](../05b-t151-shadow-validation.md),
[brief](../05b-briefs.md#L222), [series](../selective-validation-spec.md#t151)): save T150 predictions
before a full run (with commit, worktree fingerprint, and selector version), compare predictions against
T149 telemetry results after the run, record hits, misses, excluded wall time, and full-selection fraction
per change category, promote accepted evidence into committed git storage (`docs/cascade/shadow-evidence.jsonl`),
enforce human-signed `<EDIT>` miss resolutions (`docs/cascade/shadow-resolutions.md`), and wire best-effort,
non-blocking shadow hooks into `tests/loop.sh` and telemetry hooks into `tests/regress.sh` without ever
changing a loop or regression verdict.

## In scope this execute

- `tests/lib/shadow_val.py` — new Python module implementing `predict`, `compare`, `promote`, `report`,
  `selector-version`, category classification, strict anti-backdating / worktree-drift / completeness /
  skip validation, flock-protected local JSONL storage (`.cascade/shadow/observations.jsonl`, 5000-line cap),
  committed evidence promotion (`docs/cascade/shadow-evidence.jsonl`), and human `<EDIT>` miss resolution
  verification (`docs/cascade/shadow-resolutions.md`).
- `tests/shadow.sh` — new executable thin CLI wrapper invoking `tests/lib/shadow_val.py`.
- `tests/loop.sh` — wire best-effort pre-run `predict` (before `_tel start`) and post-run `compare` (after
  `_tel finish`) gated on `BDD_SHADOW != off`, unset `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE`, and presence of
  `tests/enforcement.sh` or `REGRESS:` lines; zero stdout/stderr and fail-open (`|| true`).
- `tests/regress.sh` — wire best-effort T149 telemetry hooks (`kind=regress`, `parent=${BDD_TELEMETRY_PARENT:--}`,
  zero stdout/stderr, fail-open) recording per-line `pass`/`fail`/`skip` and `dur_ms` plus `regress:run` and
  `regress:setup` in `.cascade/telemetry.tsv`.
- `.gitignore` — ignore `.cascade/shadow/`.
- `install.sh` — add `.cascade/shadow/` to the managed `.gitignore` pattern list so installed repos ignore
  local shadow state while committing `docs/cascade/shadow-evidence.jsonl` and `docs/cascade/shadow-resolutions.md`.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/shadow.sh` and `./tests/lib/shadow_val.py` to `expected_install`.
- `USAGE.md` — document `bash tests/shadow.sh` (`predict`, `compare`, `promote`, `report`), `BDD_SHADOW`,
  local vs committed evidence, and human `<EDIT>` miss resolution syntax.
- `docs/cascade/05b-t151-shadow-validation-execution-review.md` — T145 execution law discovery review.

## Out of scope

- Any change to `.claude/hooks/seam.py` (D1 prompt budget stays unchanged).
- Any change to `tests/lib/affected.py`, `tests/affected.sh`, `.githooks/*`, `tests/inv/*`, `tests/enforcement.sh`,
  `tests/lib/test_select.py`, `tests/lib/select_deps.json`, `tests/barbar.sh`, or CI/nightly workflows.
- Automatic escalation (T152) or selective acceptance / skipping any validator at a hop edge (T153).

## Implementation steps

1. **Core engine (`tests/lib/shadow_val.py`) & CLI (`tests/shadow.sh`)**:
   - Compute `selector_version` deterministically as the first 16 hex chars of SHA-256 over
     `tests/lib/test_select.py` and `tests/lib/select_deps.json` (`"unknown"` if missing/unreadable).
   - Classify diff `category` deterministically from changed paths (`unknown`, `shared-infra`, `docs-only`,
     `tests-only`, `isolated-product`, `multi-module`).
   - Implement `predict`: refuse if prediction already exists for `run_id` OR any telemetry row already exists
     for `run_id`/`parent == run_id`; invoke `tests/lib/test_select.py` read-only with timeout (falling back
     to all-`unknown` on selector failure per Rule #1); save `.cascade/shadow/pred-<run_id>.json` atomically
     with `created_ms`, `telemetry_lines`, `commit`, `worktree_fp` (via `cascade_worktree_sha`), `slice`,
     `selector_version`, `category`, `source` (`real`|`seeded`), and `items`.
   - Implement `compare`: load prediction, gather matched telemetry rows (`run_id` or `parent`, or `--results-run`),
     collect all invalidity conditions (`missing-prediction`, `late-prediction`, `tree-changed`, `incomplete-run`,
     `skipped-check`, `missing-result`), append valid/invalid record to `.cascade/shadow/observations.jsonl`
     under `fcntl.flock` with 5000-line cap, compute hits, misses (`miss_id`), `excluded_ms`, `total_ms`,
     `all_selected`, and `green_run`.
   - Implement `promote`: append valid deduplicated observations from `.cascade/shadow/observations.jsonl` to
     `docs/cascade/shadow-evidence.jsonl` (skipping invalid rows, idempotent across re-runs).
   - Implement `report` (`--committed-only`, `--source`, `--json`): combine committed and local observations
     (deduplicated by `observation_id`, committed winning), separate `real` and `seeded` buckets, count
     attempts, distinct slices, green runs, failing runs, distinct failing slices, hits, misses, open vs
     human-resolved misses (parsing only `<EDIT>...</EDIT>` blocks in `docs/cascade/shadow-resolutions.md`
     with non-empty non-placeholder `cause=` and existing in-repo `test=`), median excluded ms, full-selection
     fraction, and report zero failures strictly as `no evidence` (never `100%`).
2. **Loop & regress wiring (`tests/loop.sh`, `tests/regress.sh`)**:
   - In `tests/loop.sh`: run `shadow_val.py predict` before `_tel start` and `shadow_val.py compare` after
     `_tel finish` (both pass and fail paths) when `BDD_SHADOW != off`, `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE`
     are unset, `shadow_val.py` exists, and `tests/enforcement.sh` or `REGRESS:` lines exist; silence stdout/stderr
     and ignore non-zero exits so verdicts never change.
   - In `tests/regress.sh`: add silent fail-open T149 telemetry hooks (`kind=regress`, `parent=${BDD_TELEMETRY_PARENT:--}`)
     for each `pass`/`fail`/`skip` line and `regress:run`/`regress:setup`.
3. **Install, gitignore, T69 parity, and docs**:
   - Add `.cascade/shadow/` to `.gitignore` and `install.sh`.
   - Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to include `./tests/shadow.sh` and `./tests/lib/shadow_val.py`.
   - Document `bash tests/shadow.sh` and resolution workflow in `USAGE.md`.
4. **Verification**:
   - Run `bash tests/ac/t151_shadow_validation.sh`, `bash tests/ac/t149_validator_runtime_telemetry.sh`,
     `bash tests/ac/t150_dependency_aware_test_selection.sh`, `bash tests/ac/t69_gradle_tuning.sh`,
     `bash tests/mutants.sh`, `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`,
     and `bash tests/loop.sh`.

## Definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t151-shadow-validation

VALIDATOR: bash tests/ac/t151_shadow_validation.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
