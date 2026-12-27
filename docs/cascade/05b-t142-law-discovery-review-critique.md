# T142 independent review

critic: codex/gpt-6

## Brief

| C1 | medium | The brief requires a real conflict to block signed autopilot, but the reader can only recognize a declared conflict. Specify who judges omitted or misclassified conflicts on unattended edges. | `docs/cascade/law-discovery-spec.md:44`, `docs/cascade/law-discovery-spec.md:89` |

## Spec

| C2 | high | The plan omits fixture migrations. T27 copies the current hook without the wrapper and expects bare specs to pass. The proposed activation marker makes these fixtures subject to discovery, breaking a required validator. | `tests/enforcement.sh:27`, `tests/enforcement.sh:427`, `docs/cascade/05b-t142-law-discovery-review.md:88` |
| C3 | high | Both hook refusals exercise autopilot. A gate placed after either human signature shortcut could pass the oracle. Add an isolated signed manual edge with invalid staged evidence and prove the token survives rejection. | `.githooks/pre-commit:55`, `.githooks/pre-commit:230`, `tests/ac/t142_discovery.sh:105`, `tests/ac/t142_discovery.sh:116` |
| C4 | high | The oracle opens only a fresh current-pack hop. Always requiring discovery would pass while blocking an already open hop after upgrade. Pin legacy opening, upgrade, cancellation and subsequent fresh opening cases. | `tests/ac/t142_discovery.sh:63`, `docs/cascade/plans/05b-t142-law-discovery-review.md:19` |
| C5 | medium | The conflict assertion only exercises draft review. Commit a conflict under the signed list and assert autopilot refuses it by cause, even with a clear working copy. | `tests/ac/t142_discovery.sh:85`, `tests/ac/t142_discovery.sh:97` |
| C6 | medium | The hook test stages a missing section only. Reading referenced lines or laws from the working tree could still pass. Stage a deleted target or law with a valid working copy and unchanged spec. | `tests/ac/t142_discovery.sh:113`, `docs/cascade/05b-t142-law-discovery-review.md:69` |
| C7 | medium | Failure assertions accept any nonzero status containing a substring. An absent script can satisfy a discovery check without a repair action. Assert a structured failure and remedy, including missing module and wrapper cases. | `tests/ac/t142_discovery.sh:14`, `tests/ac/t142_discovery.sh:118`, `docs/cascade/05b-t142-law-discovery-review.md:80` |
