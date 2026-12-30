# Plan — 05b t155-shadow-escalation-hardening

## Goal

Close Stage 11 Waiver W1 hardening slice 1 (`F06`, `F09`, `F10`, `F11`, `F15`, Stage 10 `shadow_val.py:541`, and the `t101` AC9 clock-minute-boundary flake) without weakening any Layer 0–2 gate, without touching `tests/lib/affected.py`, preserving `val_escalate.py`'s standalone subprocess-bounded timeout isolation (`C8`), and keeping `T153` selective acceptance switched OFF.

## In scope this execute

- `tests/lib/telemetry.py` — add deterministic `canonical_check_id(val)` hashing `>200`-char check IDs into collision-free 200-char canonical IDs (`F15`).
- `tests/lib/test_select.py` — add `--extra-base` CLI option and shared `resolve_diff_context(root, base_arg="", diff_range="", use_slice_base=False)` helper so shadow prediction and escalation evaluate the same unioned `slice_base` (+ optional `--extra-base`) diff (`F06`).
- `tests/lib/shadow_val.py` — preserve excluded failures and quarantine unattributable/drifted failures on invalid/incomplete runs with strict structural negative-evidence validation (`F09`, `C4`), read `HEAD:docs/cascade/shadow-evidence.jsonl` as the immutable safety minimum (including `committed_ids` for trimming/promotion and preventing uncommitted working-tree suffixes from shadowing local misses) with corrupt/rewritten/missing/duplicate detection (`F11`, `C6`, Stage 10 `:541`), unify diff context via `resolve_diff_context(..., use_slice_base=True)` (`F06`), exclude `unknown` failures from `hits` and record `expected_kinds`/`unknown_failures` (`F10`), and preserve earlier failures across attempts using canonical check IDs (`F15`).
- `tests/lib/val_escalate.py` — stay standalone (zero sibling imports so T152's bounded subprocess timeout and external mutants stay intact, `C8`); pass `--base <slice_base>` and `--extra-base <base>` to `test_select.py` via bounded `_run(..., deadline)` (`F06`); enforce `HEAD` immutable safety minimum + missing/rewritten/duplicate/malformed negative-evidence detection (`F11`, `C4`, `C6`); escalate on `quarantined-failure` and `corrupt-evidence` from `shadow_val.py` (`F09`); require `>= 10` distinct real slices (`MIN_EVIDENCE_SLICES = 10`) with complete current and historical `expected_kinds` coverage, demonstrated exclusions (`excluded_count > 0`, `all_selected is False`), and structurally verified selected-only `hits > 0` backed by `failed_checks` (`F10`, `C7`); aggregate all failures across runs in `_live_failures` and match canonical check IDs in both `_live_failures` and `_check_out_of_scope_failure` (`F15`, `C5`).
- `tests/ac/t101_goal_verdict_cache.sh` — replace `ls -la .` with `ls -lA .` in `snap()` (line 257) so parent `.cascade/` (`..`) mtime rollovers across minute boundaries do not flake AC9.
- `tests/ac/t152_validation_escalation.sh` — update fixture seed helpers (`make_obs` / `write_evidence` seeds) to provide 10 distinct representative slices with complete expected suite coverage (`kinds: ["enforcement", "regress"]`, coherent `failed_checks` and `matched_runs`) and exclusions to match `F10`/`C7`; keep all existing assertions intact.
- `tests/ac/t153_selective_acceptance.sh` — update `mk_targeted_repo` evidence seed to provide 10 distinct representative slices with complete expected suite coverage (`kinds: ["enforcement", "regress"]`, coherent `failed_checks` and `matched_runs`) and `excluded_count: 2` to match `F10`/`C7`; keep all existing assertions intact.

## Out of scope

- `tests/lib/affected.py`, `tests/inv/*`, `docs/cascade/laws/*`, `.claude/hooks/seam.py`, `docs/cascade/skill-binding.md`, `docs/cascade/selective-acceptance.md` (must remain absent — `T153` stays OFF).
- `F01–F05`, `F07–F08` (`t156`), `F13–F14`, `F16`, `F21` (`t157`), and `F17–F20` (`t158`).

## Verification plan

Single verification command on `EXECUTE`: `bash tests/loop.sh` with goal:
- `bash tests/ac/t155_shadow_escalation_hardening.sh` (frozen oracle, AC1–AC6 + external red twins, including extracted `t101` `snap()` behavioral check + red twin)
- `bash tests/ac/t149_validator_runtime_telemetry.sh`
- `bash tests/ac/t150_dependency_aware_test_selection.sh`
- `bash tests/ac/t151_shadow_validation.sh`
- `bash tests/ac/t152_validation_escalation.sh`
- `bash tests/ac/t153_selective_acceptance.sh`
- `bash tests/mutants.sh`
- `bash tests/lint.sh` `# standing`
- `bash tests/inv/D1_context_budget.sh --grow 400` `# standing`
- `bash tests/enforcement.sh` `# standing`
*(Note: `tests/ac/t101_goal_verdict_cache.sh` requires a verified Gradle binary and runs in CI `regress (3)` with `BDD_T101_GRADLE`; locally it is also run when a verified Gradle is installed, while AC6 directly verifies `t101`'s `snap()` behavior and red twin on every host.)*
