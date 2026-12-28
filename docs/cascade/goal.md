# Goal — current hop's definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t151-shadow-validation

VALIDATOR: bash tests/ac/t151_shadow_validation.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
