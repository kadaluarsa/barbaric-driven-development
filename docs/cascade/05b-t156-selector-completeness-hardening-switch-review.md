# Switch review — 05b t156-selector-completeness-hardening

Independent review of `9ded7a6..a52a307` after the second send-back.
The [first review](05b-t156-selector-completeness-hardening-switch-review-9672db4.md) retains its own findings and dispositions.

## Review

| R# | severity | finding | evidence |
|---|---|---|---|
| R1 | info | Early t156 registration satisfies F01 after goal reset carried the command into regress.md. | `docs/cascade/regress.md:239` matches `tests/lib/select_deps.json:1258`. `--check-inventory` passed with 76 enforcement and 81 regression checks. |
| R2 | info | The diff preserves all ten validators, the frozen oracle, guards and D1. | `9ded7a6..a52a307` restores goal metadata without changing a validator. The acceptance script SHA-256 matches the oracle pin `5d361e2a…4544d22f`. No guard or law files changed. |

## Dispositions

| R# | DISPOSITION |
|---|---|
| R1 | fixed in a52a307. The t156 dependency entry matches the command carried into regress.md. Rechecking inventory confirmed all 76 enforcement and 81 regression checks. |
| R2 | fixed in a52a307. The goal identifies stage 05b and t156. Comparing validator lines against 9ded7a6 showed no changes, and the acceptance test still matches its frozen hash. |
