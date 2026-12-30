# Switch review — 05b t153-selective-acceptance

Builders: `antigravity/gemini → claude/unknown` (spurious `claude/unknown` hook entry from `tests/enforcement.sh`; no Claude session edited repo files).
Range reviewed: `1166e2c..3f0ac29`.

## Review

| R1 | medium | tests/lib/selective.py:86 | Local `evaluate()` calls `_check_activation_provenance(root)` with `base_rev=""`, inspecting only `git log -n 1 -- docs/cascade/selective-acceptance.md`; a follow-up commit touching the file without adding a new `SELECTIVE_ACCEPT:` line leaves `new_lines - old_lines` empty and bypasses local provenance (Layer 0 CI `verify --base` still scans `base..HEAD` and rejects the earlier mixed/open-hop commit). |
| R2 | low | .githooks/pre-commit:125 | Unlike T143 (`:93`) and T151 (`:110`), the T153 staged check does not fail closed if `tests/lib/selective.py` is missing or `git diff --cached` exits `>1`; Layer 0 (`control-line.yml:24`), Layer 1 (`edit_tags.py:21`), and Layer 2 (`hop_guard.py` via `edit_tags.py`) ownership guards otherwise hold. |
| R3 | low | tests/loop.sh:246 | Verified shipped-OFF default (`docs/cascade/selective-acceptance.md` absent in tree and `HEAD`; `selective.sh verify` outputs `n/a`), byte-identical OFF fast-path (skips `selective.py`, unsets `BDD_SELECTIVE_EDGE`, writes exact 3-token receipt), and 100% full merge/CI/nightly (`tests/barbar.sh:11,27,65,174`, `control-line.yml:34,75`, `nightly.yml:99,136`). |
| R4 | low | tests/regress.sh:111 | Verified `tests/lib/edit_tags.py:21`, `.claude/hooks/stop_guard.py:507`, `tests/enforcement.sh:150`, `tests/regress.sh:111` (work-mode-only narrowing preserving T78 `SKIP  gate-only`), `install.sh:247`, `USAGE.md:1535`, and `tests/ac/t69_gradle_tuning.sh:374` match the spec; all 22 changed files are accounted for (15 planned + execution review + 6 send-back/cascade files) and no forbidden files were touched. |

## Dispositions

| R# | DISPOSITION |
|---|---|
| R1 | rejected deferred to pre-activation hardening slice (matches Codex audit F16: T153 ships OFF, Layer 0 CI `selective.sh verify --base` already scans full `base..HEAD`, and verifying every effective signature's originating commit belongs in the hardening follow-up before activation) |
| R2 | rejected deferred to pre-activation hardening slice (T153 ships OFF; Layer 0 CI `control-line.yml:24`, Layer 1 `edit_tags.py:21` SIGNATURE check, and Layer 2 `hop_guard.py` all enforce ownership; fail-closed check when `selective.py` is deleted will be added in hardening follow-up) |
| R3 | rejected verification-only row — confirms shipped-OFF default, byte-identical OFF fast-path, and 100% full merge/CI/nightly |
| R4 | rejected verification-only row — confirms planned file scope, T78/T69 parity, and no unintended changes |
