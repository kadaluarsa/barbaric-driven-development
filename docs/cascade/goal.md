# Goal — current hop's definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t152-validation-escalation

VALIDATOR: bash tests/ac/t152_validation_escalation.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
