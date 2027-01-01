# Goal — 05b t156-selector-completeness-hardening

Goal: close Stage 11 Waiver W1 hardening slice 2 (`F01`–`F05`, `F07`–`F08`, T150 `R2`–`R4`) across `test_select.py`, `select_deps.json`, `lint.sh`, `shadow_val.py`, `val_escalate.py`, `selective.py`, and `t150_dependency_aware_test_selection.sh` while keeping `affected.py` byte-identical to `cc59ed4`, `T153` OFF, and `D1` GREEN.

VALIDATOR: bash tests/ac/t156_selector_completeness_hardening.sh
VALIDATOR: bash tests/ac/t150_dependency_aware_test_selection.sh
VALIDATOR: bash tests/ac/t151_shadow_validation.sh
VALIDATOR: bash tests/ac/t152_validation_escalation.sh
VALIDATOR: bash tests/ac/t153_selective_acceptance.sh
VALIDATOR: bash tests/ac/t155_shadow_escalation_hardening.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/enforcement.sh # standing
