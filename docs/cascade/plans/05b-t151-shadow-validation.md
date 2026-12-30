# Plan — Stage 05b t151-shadow-validation

## Objective

Implement T151 shadow validation and missed-failure detection ([spec](../05b-t151-shadow-validation.md),
[brief](../05b-briefs.md#L222), [series](../selective-validation-spec.md#t151)): save T150 predictions
before a full run (with commit, worktree fingerprint, and full-closure selector version), compare
predictions against T149 telemetry results after the run, record hits, misses, excluded wall time,
and full-selection fraction per change category, promote accepted evidence into append-only committed
git storage (`docs/cascade/shadow-evidence.jsonl`), enforce committed human-signed `EDIT` miss
resolutions (`docs/cascade/shadow-resolutions.md`), and wire best-effort, non-blocking shadow hooks
into `tests/loop.sh` (only when the goal runs `enforcement.sh` or `regress.sh`) and telemetry hooks
into `tests/regress.sh` without ever changing a loop or regression verdict.

## In scope this execute

- `tests/lib/shadow_val.py` — new Python module implementing `predict`, `compare`, `promote`, `report`,
  `selector-version`, and `verify-committed`, with category classification, trim-safe anti-backdating
  (`known_runs` + timestamps), single-use prediction binding, worktree-drift / completeness / skip
  validation (including `regress.sh` `in-goal` reconciliation), miss-preserving flock-protected local
  JSONL storage (`.cascade/shadow/observations.jsonl`, 5000-line cap), append-only committed evidence
  promotion (`docs/cascade/shadow-evidence.jsonl`), and `HEAD`-committed human `EDIT` miss resolution
  verification with git-ancestry recurrence reopening (`docs/cascade/shadow-resolutions.md`).
- `tests/shadow.sh` — new executable thin CLI wrapper invoking `tests/lib/shadow_val.py`.
- `tests/lib/edit_tags.py` — add `shadow-resolutions\.md` to `SIGNATURE` so adding, editing, or
  deleting `EDIT` miss resolutions in `docs/cascade/shadow-resolutions.md` requires a human signature
  in both `.githooks/pre-commit` and `.claude/hooks/hop_guard.py`.
- `.githooks/pre-commit` — enforce append-only JSONL integrity on staged `docs/cascade/shadow-evidence.jsonl`
  via `tests/lib/shadow_val.py verify-committed --staged` (matching T143's `discovery-decisions.md` check).
- `tests/loop.sh` — wire best-effort pre-run `predict` (before `_tel_t0` / `_tel start`) and post-run
  `compare` (after `_tel finish`) gated on `BDD_SHADOW != off`, unset `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE`,
  and at least one `goal.md` validator invoking `enforcement.sh` or `regress.sh`; zero stdout/stderr
  and fail-open (`|| true`).
- `tests/regress.sh` — wire best-effort T149 telemetry hooks (`kind=regress`, `parent=${BDD_TELEMETRY_PARENT:--}`,
  zero stdout/stderr, fail-open) recording per-line `pass`/`fail`/`skip` (and `mode=in-goal` for
  `SKIP in goal` lines proven by the parent loop) and `dur_ms` plus `regress:run` and `regress:setup`
  in `.cascade/telemetry.tsv`.
- `.gitignore` — ignore `.cascade/shadow/`.
- `install.sh` — add `.cascade/shadow/` to the managed `.gitignore` pattern list so installed repos ignore
  local shadow state while committing `docs/cascade/shadow-evidence.jsonl` and `docs/cascade/shadow-resolutions.md`.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/shadow.sh` and `./tests/lib/shadow_val.py` to `expected_install`.
- `USAGE.md` — document `bash tests/shadow.sh` (`predict`, `compare`, `promote`, `report`,
  `selector-version`, `verify-committed`), `BDD_SHADOW`, local vs committed evidence, and committed
  human `EDIT` miss resolution syntax.
- `docs/cascade/05b-t151-shadow-validation-execution-review.md` — T145 execution law discovery review.

## Out of scope

- Any change to `.claude/hooks/seam.py` (D1 prompt budget stays unchanged).
- Any change to `tests/lib/affected.py`, `tests/affected.sh`, `tests/inv/*`, `tests/enforcement.sh`,
  `tests/lib/test_select.py`, `tests/lib/select_deps.json`, `tests/barbar.sh`, or CI/nightly workflows.
- Automatic escalation (T152) or selective acceptance / skipping any validator at a hop edge (T153).

## Implementation steps

1. **Core engine (`tests/lib/shadow_val.py`) & CLI (`tests/shadow.sh`)**:
   - Compute `selector_version` deterministically as the first 16 hex chars of SHA-256 over the full
     selector code closure (`tests/lib/affected.py`, `tests/lib/discovery.py`, `tests/lib/laws.py`,
     `tests/lib/select_deps.json`, `tests/lib/test_select.py`; `"unknown"` if any file is missing).
   - Classify diff `category` deterministically from changed paths (`unknown`, `shared-infra`, `docs-only`,
     `tests-only`, `isolated-product`, `multi-module`).
   - Implement `predict`: refuse if prediction already exists for `run_id` OR any telemetry row already exists
     for `run_id`/`parent == run_id`; invoke `tests/lib/test_select.py` read-only with timeout (falling back
     to all-`unknown` on selector failure per Rule #1); save `.cascade/shadow/pred-<run_id>.json` atomically
     with `created_ms`, `known_runs`, `commit`, `worktree_fp` (via `cascade_worktree_sha`), `slice`,
     `selector_version`, `category`, `source` (`real`|`seeded`), and `items`.
   - Implement `compare`: refuse repeat comparison for an already-compared `run_id` (`already-compared`);
     load prediction, gather matched telemetry rows (`run_id` or `parent`, or `--results-run`), reconcile
     `regress` `mode=in-goal` rows against matching passing parent `loop` rows, collect all invalidity
     conditions (`missing-prediction`, `late-prediction` via `known_runs` + `ts_ms < created_ms`,
     `tree-changed`, `incomplete-run`, `skipped-check`, `missing-result`), derive deterministic
     `observation_id`, include `source` in `miss_id`, append record to `.cascade/shadow/observations.jsonl`
     under `fcntl.flock` with miss-preserving 5000-line cap, and print `SHADOW MISS` / `SHADOW OK` /
     `SHADOW INVALID`.
   - Implement `promote` and `verify-committed`: promote valid deduplicated observations to
     `docs/cascade/shadow-evidence.jsonl` (printing `unpromoted_valid` and `unpromoted_misses`), and verify
     append-only valid JSONL against `HEAD` for `--staged` pre-commit enforcement.
   - Implement `report` (`--committed-only`, `--source`, `--json`): combine committed and local observations
     (committed winning on duplicate `observation_id`), read human miss resolutions strictly from
     `HEAD:docs/cascade/shadow-resolutions.md` (`EDIT` blocks only, non-placeholder `cause=`, existing
     in-repo `test=`), reopen any miss observed at or after its resolution commit via git ancestry, separate
     `real` and `seeded` buckets, count attempts, distinct slices, green runs, failing runs, distinct failing
     slices, hits, misses, open vs resolved misses, `unpromoted_valid`/`unpromoted_misses`, median excluded ms,
     full-selection fraction, and report zero failures strictly as `no evidence` (never `100%`).
2. **Human signature & append-only hook enforcement (`tests/lib/edit_tags.py`, `.githooks/pre-commit`)**:
   - Add `shadow-resolutions\.md` to `SIGNATURE` in `tests/lib/edit_tags.py`.
   - Add a pre-commit check in `.githooks/pre-commit` calling `tests/lib/shadow_val.py verify-committed --staged`
     whenever `docs/cascade/shadow-evidence.jsonl` is staged.
3. **Loop & regress wiring (`tests/loop.sh`, `tests/regress.sh`)**:
   - In `tests/loop.sh`: run `shadow_val.py predict` before `_tel_t0` / `_tel start` and `shadow_val.py compare`
     after `_tel finish` (both pass and fail paths) ONLY when `BDD_SHADOW != off`,
     `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE` are unset, `shadow_val.py` exists, and at least one goal
     validator invokes `enforcement.sh` or `regress.sh`; silence stdout/stderr and ignore non-zero exits.
   - In `tests/regress.sh`: add silent fail-open T149 telemetry hooks (`kind=regress`, `parent=${BDD_TELEMETRY_PARENT:--}`)
     for `pass`/`fail`/`skip` (and `pass` with `mode=in-goal` for `SKIP in goal`) plus `regress:run`/`regress:setup`.
4. **Install, gitignore, T69 parity, and docs**:
   - Add `.cascade/shadow/` to `.gitignore` and `install.sh`.
   - Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to include `./tests/shadow.sh` and `./tests/lib/shadow_val.py`.
   - Document `bash tests/shadow.sh` and resolution workflow in `USAGE.md`.
5. **Verification**:
   - Run `bash tests/ac/t151_shadow_validation.sh`, `bash tests/ac/t139_signed_settings.sh`,
     `bash tests/ac/t149_validator_runtime_telemetry.sh`, `bash tests/ac/t150_dependency_aware_test_selection.sh`,
     `bash tests/ac/t69_gradle_tuning.sh`, `bash tests/mutants.sh`,
     `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`, and `bash tests/loop.sh`.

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
