# Stage 05b — PLAN

## Goal

Deliver the [T148 contract](../05b-t148-discovery-exempt-rename.md) fixing T145 switch-review
finding R2: in `tests/lib/discovery.py`, ensure `_changed_entries` never drops the deletion of a
non-exempt tracked file when it is renamed (`R*`) into an exempt path (`rev_path`, `EXEC_EXEMPT`,
`EXEC_EXEMPT_PREFIX`, or an unchanged `gen_arts` path after send-back).

## In scope this execute

- [ ] Run `bash tests/goal.sh reset` at EXECUTE start (carrying `t149_validator_runtime_telemetry.sh`
  to `docs/cascade/regress.md`), write `docs/cascade/goal.md` with the validators below, and confirm
  `bash tests/ac/t148_discovery_exempt_rename.sh` fails on the tree before the fix.
- [ ] Update `_changed_entries` in `tests/lib/discovery.py` so that:
  - exempt-path classification is factored cleanly via a helper covering `rev_path`, `EXEC_EXEMPT`,
    and `EXEC_EXEMPT_PREFIX`;
  - whenever an entry's destination `p` is exempt (or is an unchanged `gen_arts` path when
    `plan_base != diff_base`), if `st.startswith("R")` and `old_p` is not exempt, emit
    `("D", old_p, "")` instead of dropping the entry;
  - non-rename exempt entries (`M`, `A`, `D`, `??`, `C*`) and exempt-to-exempt renames (`old_p`
    also exempt) remain skipped.
- [ ] Author and commit `docs/cascade/05b-t148-discovery-exempt-rename-execution-review.md`
  reconciling this slice's execution diff before acceptance.

## Out of scope this execute

No edits to `tests/ac/t148_discovery_exempt_rename.sh`,
`docs/cascade/05b-t148-discovery-exempt-rename.oracle`,
`docs/cascade/05b-t148-discovery-exempt-rename.md`, `tests/lib/affected.py`,
`.claude/hooks/seam.py` (D1), `tests/inv/*`, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`,
`tests/lib/autopilot.py`, `install.sh`, or T150–T153 features.

## Definition of done

All ACs in `tests/ac/t148_discovery_exempt_rename.sh` and all validators below pass under
`bash tests/loop.sh`:

```sh
bash tests/ac/t148_discovery_exempt_rename.sh
bash tests/mutants.sh
bash tests/ac/t145_discovery_execution.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None. The fix is localized to `_changed_entries` in `tests/lib/discovery.py` (~10 lines); keep
conditions minimal and directly covered by the frozen oracle so `tests/mutants.sh` kills 100% of
sampled mutations quickly.

## Ask of you

1. Approve the T148 spec, plan, and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. I1–I18 held. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400
  bytes over release 3.5.6.
