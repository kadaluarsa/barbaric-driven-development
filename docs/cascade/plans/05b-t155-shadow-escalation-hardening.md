# Plan — 05b t155-shadow-escalation-hardening

## Goal

Close Stage 11 Waiver W1 hardening slice 1 (`F06`, `F09`, `F10`, `F11`, `F15`, Stage 10 `shadow_val.py:541`, and the `t101` AC9 clock-minute-boundary flake) without weakening any Layer 0–2 gate, without touching `tests/lib/affected.py`, and while keeping `T153` selective acceptance switched OFF.

## In scope this execute

- `tests/lib/telemetry.py` — add deterministic `canonical_check_id(val)` hashing `>200`-char check IDs into collision-free 200-char canonical IDs (`F15`).
- `tests/lib/test_select.py` — add `--extra-base` and shared `resolve_diff_context(root, base_arg="", diff_range="", use_slice_base=False)` so shadow prediction and escalation evaluate one immutable diff context (`F06`).
- `tests/lib/shadow_val.py` — preserve excluded failures and quarantine unattributable failures on invalid/incomplete runs (`F09`), read `HEAD:docs/cascade/shadow-evidence.jsonl` as the immutable safety minimum with corrupt/rewritten/missing/duplicate detection (`F11`, Stage 10 `:541`), unify diff context via `resolve_diff_context` (`F06`), exclude `unknown` failures from `hits` and record `expected_kinds`/`unknown_failures` (`F10`), and preserve earlier failures across attempts using canonical check IDs (`F15`).
- `tests/lib/val_escalate.py` — use shared `resolve_diff_context` and pass `--extra-base` to `test_select.py` (`F06`), enforce `HEAD` immutable safety minimum + missing/rewritten/duplicate working-tree corruption (`F11`), escalate on `quarantined-failure` and `corrupt-evidence` from `shadow_val.py` (`F09`), require `>= 10` distinct real slices (`MIN_EVIDENCE_SLICES = 10`) with complete expected suite coverage, demonstrated exclusions (`excluded_count > 0`, `all_selected is False`), and selected-only `hits > 0` (`F10`), and aggregate all failures across runs in `_live_failures` using canonical check IDs (`F15`).
- `tests/ac/t101_goal_verdict_cache.sh` — replace `ls -la .` with `ls -lA .` in `snap()` (line 257) so parent `.cascade/` (`..`) mtime rollovers across minute boundaries do not flake AC9.
- `tests/ac/t152_validation_escalation.sh` — update fixture seed helpers (`make_obs` / `write_evidence` seeds) to provide 10 distinct representative slices with complete expected suite coverage (`kinds: ["enforcement", "regress"]`) and exclusions to match the hardened `F10` eligibility bar; keep all existing assertions intact.
- `tests/ac/t153_selective_acceptance.sh` — update `mk_targeted_repo` evidence seed to provide 10 distinct representative slices with complete expected suite coverage (`kinds: ["enforcement", "regress"]`) and `excluded_count: 2` to match `F10`; keep all existing assertions intact.

## Out of scope

- `tests/lib/affected.py`, `tests/inv/*`, `docs/cascade/laws/*`, `.claude/hooks/seam.py`, `docs/cascade/skill-binding.md`, `docs/cascade/selective-acceptance.md` (must remain absent — `T153` stays OFF).
- `F01–F05`, `F07–F08` (`t156`), `F13–F14`, `F16`, `F21` (`t157`), and `F17–F20` (`t158`).

## Verification plan

Single verification command on `EXECUTE`: `bash tests/loop.sh` with goal:
- `bash tests/ac/t155_shadow_escalation_hardening.sh` (frozen oracle, AC1–AC6 + red twins)
- `bash tests/ac/t149_validator_runtime_telemetry.sh`
- `bash tests/ac/t150_dependency_aware_test_selection.sh`
- `bash tests/ac/t151_shadow_validation.sh`
- `bash tests/ac/t152_validation_escalation.sh`
- `bash tests/ac/t153_selective_acceptance.sh`
- `bash tests/mutants.sh`
- `bash tests/lint.sh` `# standing`
- `bash tests/inv/D1_context_budget.sh --grow 400` `# standing`
- `bash tests/enforcement.sh` `# standing`
