# Goal — current hop's definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t149-validator-runtime-telemetry

VALIDATOR: bash tests/ac/t149_validator_runtime_telemetry.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
