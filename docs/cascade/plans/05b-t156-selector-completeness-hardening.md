# Plan — 05b t156-selector-completeness-hardening

## Goal

Close Stage 11 Waiver W1 hardening slice 2 (`F01`–`F05`, `F07`–`F08`, T150 `R2`–`R4`) across dependency inventory completeness, documentation/config/installer edge coverage, hidden-path and missing/unparseable dependency fail-closed handling, independent rename-endpoint coverage and `ls-files` error checks, ownership-aware `isolated-product` classification, versioned JSON reconciliation, and unified enforcement block inventory — without touching `tests/lib/affected.py`, while preserving `val_escalate.py`'s standalone subprocess isolation and keeping `T153` shipped OFF.

## In scope this execute

- `tests/lib/test_select.py` — add `--check-inventory` (`F01`/`F08`), add versioned `--json` output with `selection_digest` (`F07`), add unified `parse_enforcement_inventory(text)` auto-linking shared multi-check blocks and failing closed on orphan/empty/duplicate blocks (`F08`), replace blanket `_is_doc()` with narrow `is_inert_doc()` and expand `REPO_PATH_RE` for doc/config/workflow edges (`F02`), fix `cand.lstrip("./")` hidden-path stripping and propagate missing/unparseable deps as `unknown` with base-snapshot fallback for deleted files (`F03`), remove rename-endpoint suppression and check `git ls-files --others` return code (`F04`), and add canonical ownership-aware `classify_category(root, changed, unproven)` (`F05`).
- `tests/lib/select_deps.json` — register missing regression commands (`t146`, `t147`, `t150`, `t151`, `t152`, `t153`, and `t155` carried into `regress.md`), add missing `install_payload` files (`nightly.yml`, `mutation-types.md`, `skill-binding.md`, `.claude/settings.json`, `opencode.jsonc`, `docs/cascade/laws/README.md`, `.github/copilot-instructions.md`, `.cursor/rules/cascade.mdc`, `CLAUDE.md`, `GEMINI.md`), add explicit `USAGE.md`/`.gitignore` deps for `t145`/`t149`/`t150`/`t153`, and list `["T8", "T9"]` and `["T12", "T13"]` in `shared_groups` (`F01`, `F02`, `F08`).
- `tests/lint.sh` — enforce exact inventory equality via `python3 -B "$ROOT/tests/lib/test_select.py" --root "$ROOT" --check-inventory` in the pack repo (`install.sh` + `regress.md` + `select_deps.json` present) (`F01`).
- `tests/lib/shadow_val.py` — switch `_run_select` to consume & strictly reconcile `test_select.py --json` (version, unique `(kind, id)`, valid statuses, summary totals, `selection_digest`, live inventory) (`F07`) and use `test_select.classify_category` (`F05`).
- `tests/lib/val_escalate.py` — remain standalone (zero sibling imports); check `git ls-files --others` return code in `_diff_paths` (`F04`), mirror narrow `is_inert_doc` + ownership-aware `_classify_category` (`F05`), and consume & strictly reconcile `test_select.py --json` inside the shared monotonic `deadline` (`F07`).
- `tests/lib/selective.py` — reuse `test_select.parse_enforcement_inventory` in `cmd_build_enforcement`, failing closed on block inventory errors (`F08`).
- `tests/ac/t150_dependency_aware_test_selection.sh` — align AC2c (`:277-284`) with `F04`'s supersession of unmapped rename-destination suppression (verify renaming `tests/isolated.sh` to unmapped `tests/isolated_renamed.sh` selects `T2` AND emits `UNMAPPED tests/isolated_renamed.sh` turning `T1` to `unknown`; keep all other assertions intact).

## Out of scope

- `tests/lib/affected.py`, `tests/inv/*`, `docs/cascade/laws/*`, `.claude/hooks/seam.py`, `docs/cascade/skill-binding.md`, `docs/cascade/selective-acceptance.md` (must remain absent — `T153` stays OFF).
- `F13`, `F14`, `F16`, `F21`, `hop_guard.py:301` (`t157`), and `F17`–`F20` (`t158`).

## Verification plan

Single verification command on `EXECUTE`: `bash tests/loop.sh` with goal:
- `bash tests/ac/t156_selector_completeness_hardening.sh` (frozen oracle, AC1–AC6 + external red twins)
- `bash tests/ac/t150_dependency_aware_test_selection.sh`
- `bash tests/ac/t151_shadow_validation.sh`
- `bash tests/ac/t152_validation_escalation.sh`
- `bash tests/ac/t153_selective_acceptance.sh`
- `bash tests/ac/t155_shadow_escalation_hardening.sh`
- `bash tests/mutants.sh`
- `bash tests/lint.sh` `# standing`
- `bash tests/inv/D1_context_budget.sh --grow 400`
- `bash tests/enforcement.sh` `# standing`
