# Plan — 05b t156-selector-completeness-hardening

## Goal

Close Stage 11 Waiver W1 hardening slice 2 (`F01`–`F05`, `F07`–`F08`, T150 `R2`–`R4`) across dependency inventory completeness, documentation/config/installer edge coverage, hidden-path and missing/unparseable dependency fail-closed handling, independent rename-endpoint coverage and git scan error checks, ownership-aware `isolated-product` classification, versioned JSON reconciliation, and unified enforcement block inventory — without touching `tests/lib/affected.py`, while preserving `val_escalate.py`'s standalone subprocess isolation, `shadow_val.py`'s fail-open guarantee, and keeping `T153` shipped OFF.

## In scope this execute

- `tests/lib/test_select.py` — add `--check-inventory` with pattern-aware validation (`F01`/`F08`), add versioned `--json` output with `diff_fp` and `payload_digest` (`F07`), add unified column-zero `parse_enforcement_inventory(text)` with optional footer and fixed-point propagation across block peers + `after` links (`F08`), replace blanket `_is_doc()` with narrow `is_inert_doc()` and root-variable-normalized bounded `REPO_PATH_RE` (`F02`), fix `cand.lstrip("./")` hidden-path stripping, support relative/dotted Python imports and multi-base snapshot fallback with `ls-tree`/`show` error propagation, and propagate missing declared/relative deps and `SyntaxError` as `unknown` (`F03`), remove rename-endpoint suppression and fail closed on non-zero `git ls-files` and `_changed_hunks` `git diff -U0` (`F04`), and add canonical ownership-aware `classify_category(root, changed, unproven)` with Gradle support and co-located test matching (`F05`).
- `tests/lib/select_deps.json` — register missing regression commands currently in `docs/cascade/regress.md` (`t146`, `t147`, `t150`, `t151`, `t152`, `t153`, plus `t155` carried into `regress.md` by `goal.sh reset` at `t156` EXECUTE start; `t156` itself is registered when carried out in `t157`), add the 11 missing `install_payload` files (including envelope, nightly workflow, mutation types, skill binding, hook settings, opencode config, laws README, copilot/cursor rules, and shims), add explicit `USAGE.md`/`.gitignore` deps for `t145`/`t149`/`t150`/`t153`, and list `["T8", "T9"]` and `["T12", "T13"]` in `shared_groups` (`F01`, `F02`, `F08`).
- `tests/lint.sh` — identify the BDD pack repo independently of governed inputs (pack installer marker + ac tests dir) and unconditionally enforce `python3 -B "$ROOT/tests/lib/test_select.py" --root "$ROOT" --check-inventory` (`F01`).
- `tests/lib/shadow_val.py` — guard `import test_select` and context resolution for fail-open fallback (`C21`), switch `_run_select` to reconcile `test_select.py --json` (`version`, `payload_digest`, `diff_fp`, live inventory, context `changed`/`category`/`base`, valid summary/items/blocks) (`F07`), and delegate classification to `test_select.classify_category` (`F05`).
- `tests/lib/val_escalate.py` — remain standalone (zero sibling imports); check `git ls-files --others` return code in `_diff_paths` (`F04`), mirror narrow `is_inert_doc` + ownership-aware `_classify_category` with Gradle/co-located-test parity (`F05`), and strictly reconcile `test_select.py --json` (`payload_digest`, `diff_fp`, live inventory, diff context, blocks) inside the shared monotonic `deadline` while projecting legacy 5-field items to preserve the existing receipt `selection_digest` contract (`F07`).
- `tests/lib/selective.py` — add `build_enforcement_script(text, exc_set)` using `test_select.parse_enforcement_inventory` and wire `cmd_build_enforcement` to fail closed on block inventory errors (`F08`).
- `tests/ac/t150_dependency_aware_test_selection.sh` — align AC2c (`:283-290`, specifically `:285,288-289`) with `F04`'s supersession of unmapped rename-destination suppression (preserve AC2b `:273-281` and `T2` direct-dependency check `:286-287`; capture `unm2c` at `:285` and assert `tests/isolated_renamed.sh` in `unm2c` and `T1` `status == "unknown"`).

## Out of scope

- `tests/lib/affected.py`, `tests/inv/*`, `docs/cascade/laws/*`, `.claude/hooks/seam.py`, `docs/cascade/skill-binding.md`, `docs/cascade/selective-acceptance.md` (must remain absent — `T153` stays OFF).
- `F13`, `F14`, `F16`, `F21`, `hop_guard.py:301` (`t157`), and `F17`–`F20` (`t158`).

## Send-back 2 continuation

Send-back `076a2ec` changes the frozen oracle only. The product code in the tree already passes the revised oracle.

- Do not change product code for survivors `0704a104` and `0905e6b6`. AC5f and AC5g of the oracle now detect them.
- On `EXECUTE`, run `bash tests/mutants.sh` again. It must report both ids as `KILLED`.
- If a different mutant survives, stop. Send the slice back to `GENERATE`. Do not edit the oracle on `EXECUTE`.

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
