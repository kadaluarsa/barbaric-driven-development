# Goal — current hop's definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t148-discovery-exempt-rename

VALIDATOR: bash tests/ac/t148_discovery_exempt_rename.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/ac/t145_discovery_execution.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
