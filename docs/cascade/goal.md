# Goal — current hop's definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t150-dependency-aware-test-selection

VALIDATOR: bash tests/ac/t150_dependency_aware_test_selection.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
