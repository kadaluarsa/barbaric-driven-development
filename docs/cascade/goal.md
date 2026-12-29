# Goal — current hop's definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t146-law-discovery-history

VALIDATOR: bash tests/ac/t146_law_discovery_history.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
