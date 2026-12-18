# 05b Switch review — `t131-gate-pre-edge-hop`

Independent reviewer (fresh read-only subagent, 2026-12-17) of `git diff fbe3843..HEAD`. The switch was a label
mismatch for one session: `tests/handover.sh --as claude-code/claude-opus-5-5` versus the Stop hook's
`claude/claude-opus-5-5`. Rows below are the reviewer's words, verbatim.

## Review

| R# | severity | finding | evidence |
|---|---|---|---|
| R1 | low | `goal.sh reset` ran the t102 archiver, and it moved the t130 brief into the archive. t130 is not closed: its EXECUTE waits for this slice. The archiver counts it as closed only because its spec file exists and it is not CURRENT_SLICE or an AUTOPILOT entry. `briefs.sh find` still finds it, so nothing breaks. But both brief files are outside the spec's "EXECUTE changes only these files" list. | `git diff fbe3843..HEAD -- docs/cascade/05b-briefs.md docs/cascade/05b-briefs-archive.md`; tests/lib/briefs.py:5-7 |
| R2 | low | The loop passes `CASCADE_GATE_HOP` on exactly as the caller gave it. A relative path would then resolve against the validator's working directory, not the caller's. The real gate passes an absolute scratch file, so in practice this cannot happen. | tests/loop.sh:324-326; .githooks/pre-commit:224 |
| R3 | low | `affected.hop_now_path()` returns the gate file for any `rel`, while the t81 variables each apply to only one `rel`. This is safe today because its only caller, `hop_base`, passes the file where the hop lives. A future caller that passes `ENVELOPE` in a split repo would get the hop-state copy instead. | tests/lib/affected.py:62-69,82 |

Reviewer's notes (verbatim): No file under `tests/inv`, `tests/ac`, `*.oracle`, `docs/cascade/hop-state.md`,
`envelope.md` or `docs/cascade/laws` changed (`git diff --name-only fbe3843..HEAD -- ...` is empty). The oracle hash
matches: `432bd4bc…` (`shasum -a 256 tests/ac/t131_gate_pre_edge_hop.sh`). Checks run: `bash tests/ac/t131_gate_pre_edge_hop.sh`
T131 AC all PASS; `bash tests/ac/t81_autopilot_edge_envelope.sh` T81 AC all PASS; `bash tests/mutants.sh` MUTANTS 14/14
killed; `bash tests/oracle.sh` n/a on EXECUTE. The tree was clean after all runs.

## Dispositions

| R# | DISPOSITION |
|---|---|
| R1 | rejected — `bash tests/goal.sh reset` is the required first step of every EXECUTE hop (AGENTS.md), and the brief move is its own t102 behaviour, as at t129 (`e33a7d9`); `briefs.sh find` still finds t130, and t130's spec, critique and oracle carry its scope. No product change |
| R2 | rejected — the only setter of the t81 variable on the gate is `tests/lib/autopilot.py` via `.githooks/pre-commit:224` and `hop_guard.py`, both with an absolute scratch path; a relative value would also break the loop's own reads of the same variable first |
| R3 | rejected — `hop_base()` is the only caller and passes the file that holds the hop lines; the gate file is a copy of that same file (`gate_env()`), so they always match today. A new caller is a new slice's concern |
