# Stage 05b — PLAN

## Goal

Deliver the [T145 contract](../05b-t145-law-discovery-execution.md) by adding execution-time law
discovery (`bash tests/discovery.sh impact --diff [--head | --edge]` and
`bash tests/discovery.sh review-exec [--head | --edge]`) bound to a separate execution review file,
wiring the EXECUTE acceptance gate across pre-commit, Stop hook, and autopilot without weakening
scope, frozen-oracle, loop, send-back, cancellation, or D1 prompt-budget enforcement.

## In scope this execute

- [ ] Run goal reset at EXECUTE start, verify carry-out of T144 to the regression suite and brief
  archival, write the EXECUTE goal with the validators below, and confirm the T145 frozen oracle
  fails before implementation.
- [ ] Extend `tests/lib/discovery.py` with:
  - execution hop base resolution reusing `affected.hop_open` (for frozen plan, frozen design
    review, and frozen-artifact tamper checks) and `affected.slice_base` (for the slice diff across
    send-backs), with exact single-marker prospective applicability (`exec_due`: opening commit has
    `tests/discovery.sh` and `tests/lib/discovery.py` containing `review-exec`, or opt-in when an
    execution review file exists), failing closed on shallow history or missing plan/spec on a due
    hop;
  - `impact --diff [--head | --edge]` computing observed changes (modified, added, deleted, renamed,
    type-changed `T`, mode-changed, and untracked worktree paths) excluding only the execution review
    file, generated edge receipts, pre-split hop-field-only envelope edits, and send-back GENERATE
    artifacts unchanged since `plan_base`; computing the frozen baseline in a temp checkout of
    `plan_base` when Gradle build files changed during EXECUTE; keying regression and locked-decision
    diff rows by content hash so line shifts in `regress.md` or `envelope.md` never churn digests;
    emitting `planned-behavior` (for `M`/`A`/`T`/`??` on planned paths), `unexpected-write`,
    `path-deleted`, `path-renamed`, newly reached `new-*` rows, and explicit `unknown` rows, plus
    `design_digest`, `inputs_digest`, `diff_digest` (hashing old+new modes and content), and
    `impact_digest`;
  - `review-exec [--head | --edge]` validating `docs/cascade/05b-<slug>-execution-review.md`
    (`## Execution law discovery` JSON, `phase: "execution"`), rejecting post-`plan_base` frozen
    spec/oracle edits, checking all four digests without self-hashing cycles, requiring hunk-line
    `evidence` on `planned-behavior` dispositions, rejecting `conflict` and `send_back`, and reusing
    T143 decisions and `pending`/`compute_delta` for execution findings.
- [ ] Update `.githooks/pre-commit` to run `review-exec --edge` (and inspect the opening commit via
  git before failing closed on a missing reader) before human shortcuts whenever leaving
  `EXECUTE 05b <slug>` to accept, keeping send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`),
  cancellation (`GENERATE -> NONE`), pre-T145 hops, and in-hop commits unblocked.
- [ ] Update `.claude/hooks/stop_guard.py` to enforce `review-exec` on `EXECUTE 05b` accept edges
  before `continue_autopilot` on every stop (including `stop_hook_active=True`, matching
  `DRIFT_GATE`) and in `unfinished_step`, checking the opening commit via git before failing closed
  on a missing reader so pre-T145 plugin-mode repos stay `n/a`.
- [ ] Update `tests/lib/autopilot.py` to enforce `review-exec` on `EXECUTE 05b -> next` against the
  pre-edge hop state (checking the opening commit via git before failing closed on a missing reader)
  while keeping t130 autopilot send-back (`EXECUTE X -> GENERATE X`) unblocked.
- [ ] Update current-pack EXECUTE 05b fixtures in `tests/enforcement.sh`,
  `tests/ac/t81_autopilot_edge_envelope.sh`, and `tests/ac/t144_discovery_impact.sh` so due T145
  fixtures carry a slice plan and execution review without weakening any existing assertion.
- [ ] Document `impact --diff`, `review-exec`, the separate execution review file schema, plan
  allowlisting, and the two-step abandon/send-back workflow in `USAGE.md`.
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
