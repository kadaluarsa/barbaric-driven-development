# Switch review — 05b t156-selector-completeness-hardening

Independent read-only review of the implementation from ffe0a10 through c3479f1 and the pending execution evidence corrections.

## Review

| R# | severity | finding | evidence |
|---|---|---|---|
| R1 | HIGH | JSON `null` bypasses the exact inventory gate. A read-only probe replacing only the map read with `null` printed `INVENTORY ok enforcement=76 regress=80` and returned 0. Reject every non-object map, including `null`. | `tests/lib/test_select.py:558` |
| R2 | MEDIUM | The selector decodes Git diff bytes with replacement while escalation uses text mode, which normalizes CRLF and can reject non-UTF-8 data. The same diff can produce different fingerprints across consumers. Hash raw Git output in both implementations as specified by F07. | `tests/lib/test_select.py:234`, `tests/lib/val_escalate.py:62`, `tests/lib/val_escalate.py:190` |

## Dispositions

| R# | DISPOSITION |
|---|---|
| R1 | fixed in _check_inventory. An isolated copy of the live inventories with a null map now returns a schema error. |
| R2 | fixed in both fingerprint functions. In a temporary Git repo with core.autocrlf=false, both functions matched SHA-256 over the NUL prefix and raw git diff output for CRLF and invalid UTF-8 changes. |
