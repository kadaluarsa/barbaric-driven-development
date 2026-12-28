# Switch review — 05b t148-discovery-exempt-rename

## Review

Overall verdict: the EXECUTE diff (`a4c751f..HEAD`) implements the T148 contract faithfully with a clean 7-line change in `_changed_entries` (`tests/lib/discovery.py:1069-1085`). No test, guard, hook, law, or frozen oracle was weakened or bypassed: `tests/ac/t148_discovery_exempt_rename.sh` matches its frozen SHA-256 (`e53ab3d0f5878c52ab9642f9d8fcb07d8d7ef2eaae940e70d718a495bbbc1c49`), `docs/cascade/goal.md` matches the plan's Definition of done verbatim, `docs/cascade/regress.md` only appends `t149-validator-runtime-telemetry`, and `bash tests/discovery.sh review-exec --head` passes against the committed execution review. All protected files (`tests/lib/affected.py`, `.claude/hooks/seam.py`, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`, `tests/lib/autopilot.py`, `tests/inv/*`, `install.sh`) and frozen GENERATE artifacts are untouched. One narrow boundary edge case inherent in Contract §2(b)'s `old_p in open_snap.files` guard (not a spec deviation) is noted below.

| R# | severity | finding | evidence |
|---|---|---|---|
| R1 | low | Pre-send-back `EXECUTE` rename onto a `gen_arts` path is indistinguishable from a re-opened `GENERATE` rename: if an initial `EXECUTE` attempt renames a non-exempt tracked file `old_p` into a non-frozen `gen_arts` file `p` (e.g. `docs/cascade/05b-<slug>-candidates.md`) and an unrewound autopilot send-back (`t130`) cycles through `GENERATE` and re-opens `EXECUTE` at `plan_base` without restoring `old_p` or modifying `p`, `old_p in open_snap.files` evaluates `False` and suppresses `("D", old_p, "")`. This matches Contract §2(b) and AC3(b) verbatim, so it is a narrow specification boundary rather than an implementation bug. | `tests/lib/discovery.py:1082-1085`, `docs/cascade/05b-t148-discovery-exempt-rename.md:101-104`, `tests/lib/affected.py:124-135` |

## Dispositions

| R# | DISPOSITION |
|---|---|
| R1 | rejected intentional contract boundary (C4): `old_p in open_snap.files` is explicitly required by Contract §2(b) and AC3(b) so GENERATE-phase moves into `gen_arts` are not falsely blamed on EXECUTE; pre-send-back product edits are re-evaluated on the re-opened EXECUTE commit and cannot bypass frozen `gen_arts` (`oracle`/`spec`/`plan`) without human review or GENERATE re-pinning. |
