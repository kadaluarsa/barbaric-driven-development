# Stage 05b — PLAN

## Goal

Deliver the [T145 contract](../05b-t145-law-discovery-execution.md) by adding execution-time law
discovery (`bash tests/discovery.sh impact --diff [--head | --edge]` and
`bash tests/discovery.sh review-exec [--head | --edge]`) bound to a separate execution review file,
wiring the EXECUTE acceptance gate across pre-commit, Stop hook, and autopilot without weakening
scope, frozen-oracle, loop, send-back, or D1 prompt-budget enforcement.

## In scope this execute

- [ ] Run goal reset at EXECUTE start, verify carry-out of T144 to the regression suite and brief
  archival, write the EXECUTE goal with the validators below, and confirm the T145 frozen oracle
  fails before implementation.
- [ ] Extend `tests/lib/discovery.py` with:
  - execution hop base resolution reusing `affected.hop_open` (for the frozen plan and frozen design
    review) and `affected.slice_base` (for the actual slice diff across send-backs), with
    prospective applicability (`exec_due`) and shallow-history fail-closed handling;
  - `impact --diff [--head | --edge]` computing observed changes (modified, added, deleted, renamed,
    and untracked worktree paths) excluding only the execution review file and generated edge
    receipts, comparing against the frozen plan to emit `planned-behavior`, `unexpected-write`,
    `path-deleted`, `path-renamed`, newly reached `new-*` interaction rows, and explicit `unknown`
    rows, together with `design_digest`, `inputs_digest`, `diff_digest`, and `impact_digest`;
  - `review-exec [--head | --edge]` validating the separate execution review file
    (`## Execution law discovery` JSON, `phase: "execution"`), rejecting frozen spec/oracle edits,
    checking all four digests without self-hashing cycles, validating dispositions (including
    same-file `planned-behavior` checks and `send_back` blocking with preserved evidence), and
    reusing T143 decisions and pending projection for execution findings;
  - extending `pending` and `compute_delta` to include committed execution-review findings.
- [ ] Update `.githooks/pre-commit` to run `review-exec --edge` (and fail closed if the reader is
  missing) before human shortcuts whenever leaving `EXECUTE 05b <slug>` to accept (manual `NONE` or
  autopilot next), keeping send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`), cancellation,
  and normal in-hop commits unblocked.
- [ ] Update `.claude/hooks/stop_guard.py` to enforce `review-exec` on `EXECUTE 05b` accept edges
  (both manual and signed autopilot) and in `unfinished_step`, preserving independent blocking by
  scope drift, loop receipt, and switch gates.
- [ ] Update `tests/lib/autopilot.py` to enforce `review-exec` on `EXECUTE 05b -> next` transitions
  against the pre-edge hop state while keeping t130 autopilot send-back (`EXECUTE X -> GENERATE X`)
  unblocked.
- [ ] Document `impact --diff`, `review-exec`, the separate execution review file schema, plan
  allowlisting, and send-back workflow in `USAGE.md`.
- [ ] Author and commit `docs/cascade/05b-t145-law-discovery-execution-review.md` reconciling this
  slice's own execution diff before acceptance.

## Out of scope this execute

No edits to `tests/ac/t145_discovery_execution.sh`,
`docs/cascade/05b-t145-law-discovery-execution.oracle`, `docs/cascade/05b-t145-law-discovery-execution.md`,
`tests/lib/affected.py`, `tests/lib/watchdog.py`, `tests/inv/*`, signed laws,
`.claude/hooks/seam.py` (D1), `install.sh`, or T146–T147 features.

## Definition of done

All ACs in `tests/ac/t145_discovery_execution.sh` and all validators below pass under
`bash tests/loop.sh`, and existing discovery/affected suites (`t142_discovery.sh`,
`t143_discovery_decisions.sh`, `t144_discovery_impact.sh`, `t66_affected_laws.sh`) stay green:

```sh
bash tests/ac/t145_discovery_execution.sh
bash tests/mutants.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None. Keep `tests/lib/discovery.py` and hook additions minimal and cohesive so `tests/mutants.sh`
kills 100% of sampled mutations against the frozen oracle and all existing `tests/enforcement.sh`
and `tests/ac/` EXECUTE fixtures stay green.

## Ask of you

1. Approve the T145 spec, plan and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- PRESERVE re-anchored after context compaction: I1–I18 held; `hop-state.md`, `envelope.md`, and
  `docs/cascade/laws/context.md` verified.
- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400 bytes over
  release 3.5.6.
