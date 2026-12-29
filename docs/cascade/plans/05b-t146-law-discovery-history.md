# Plan — Stage 05b t146-law-discovery-history

## Objective

Implement T146 offline recurring-risk discovery ([spec](../05b-t146-law-discovery-history.md),
[brief](../05b-briefs.md#L165), [series](../law-discovery-spec.md#t146)): add
`bash tests/discovery.sh history [--min N] [--json]` (default `--min 2`) as a deterministic,
offline, read-only report over committed git history that counts distinct completed slices (never
attempts), joins committed design/execution reviews, regression evidence, send-backs, and committed
survivor/incident references, groups by explicit subject+property first while reporting structural
leads separately, separates `unresolved`, `reopened`, `covered`, and `dismissed` buckets, marks
shallow/incomplete history visibly, and never depends on local `.cascade/decisions.log` or writes
any file.

## In scope this execute

- `tests/lib/discovery_history.py` — new Python module implementing `history(args)` for
  `tests/discovery.sh history [--min N] [--json]`: completed-slice detection from committed
  hop-state history, shallow/incomplete history detection, joining committed design/execution
  reviews + `docs/cascade/regress.md` + committed send-backs + committed survivor/incident refs
  (`05b-*-mutants.md`, `shadow-evidence.jsonl`), explicit `(subject, property)` grouping reusing
  T143 canonical IDs/decisions without running commands, separate advisory leads (`shared-file`,
  `repeated-test-target`, `unpaired-state-transition` with explicit state/event labels or `unknown`,
  `incompatible-decisions`), deterministic impact/slice/key ranking, separate `unresolved`/`reopened`
  action list vs `covered`/`dismissed` buckets, and `--json` output for T147.
- `tests/lib/discovery.py` — add `history` subcommand dispatch delegating to
  `discovery_history.history(args)` and update usage string.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/lib/discovery_history.py` to `expected_install`.
- `USAGE.md` — document `bash tests/discovery.sh history --min 2 [--json]`.
- `docs/cascade/05b-t146-law-discovery-history-execution-review.md` — T145 execution law discovery
  review.

## Out of scope

- Any change to `.claude/hooks/seam.py` (D1 prompt budget stays unchanged).
- Any change to `.githooks/*`, `tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`,
  `tests/barbar.sh`, `tests/patterns.sh`, `tests/lib/affected.py`, `tests/inv/*`, `install.sh`,
  or CI/nightly workflows (nightly delivery is T147).
- Network calls, model invocations, automatic signing, or any new blocking gate.

## Implementation steps

1. **History analyzer (`tests/lib/discovery_history.py`)**:
   - Parse `--min N` (integer >= 1, default 2) and `--json`; exit non-zero on invalid flags.
   - Discover completed slices strictly from committed git history (`hop-state.md` / `envelope.md`
     transitions where `EXECUTE 05b <slug>` transitions away from `EXECUTE/GENERATE 05b <slug>`);
     track send-backs and retries under the same slice slug so 3 attempts count as 1 slice.
   - Detect shallow clones (`git rev-parse --is-shallow-repository`) and committed slices missing
     opening/completion history; expose `complete=true|false` and `incomplete_reasons`.
   - Join per-slice evidence strictly from committed git objects (`HEAD` + `git log`, ignoring
     `.cascade/decisions.log` and all local untracked files): committed `05b-<slug>.md` /
     `05b-<slug>-execution-review.md` reviews, `docs/cascade/regress.md` sections, send-back
     commits, and committed survivor/incident files (`05b-<slug>-mutants.md`,
     `docs/cascade/shadow-evidence.jsonl`). Keep process lessons (`docs/cascade/lessons.md`)
     strictly separate from product properties.
   - Group explicit findings by canonical `(subject, property)` first (keeping unrelated properties
     in the same busy file strictly separate), resolve offline status (`unresolved`, `reopened`,
     `covered`, `dismissed`) against committed `docs/cascade/discovery-decisions.md` and in-force
     laws, reopening whenever new/changed evidence appears after a decline.
   - Emit separate advisory leads (`shared-file`, `repeated-test-target`,
     `unpaired-state-transition` requiring explicit `state:`/`event:` labels and reporting `unknown`
     when absent, `incompatible-decisions`) labeled clearly as leads (never proof).
   - Rank deterministically by `(impact_rank, -distinct_slice_count, stable_key)` and emit
     revisions, locations, affected features, coverage, and a concrete question.
2. **CLI dispatch, install parity & docs**:
   - Wire `history` subcommand in `tests/lib/discovery.py`.
   - Add `./tests/lib/discovery_history.py` to `expected_install` in `tests/ac/t69_gradle_tuning.sh`.
   - Document `bash tests/discovery.sh history` in `USAGE.md`.
3. **Verification**:
   - Run `bash tests/ac/t146_law_discovery_history.sh`, `bash tests/ac/t142_law_discovery_review.sh`,
     `bash tests/ac/t143_discovery_decisions.sh`, `bash tests/ac/t144_discovery_impact.sh`,
     `bash tests/ac/t145_discovery_execution.sh`, `bash tests/ac/t69_gradle_tuning.sh`,
     `bash tests/mutants.sh`, `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/lint.sh`,
     and `bash tests/loop.sh`.

## Definition of done

```
GOAL_STAGE: 05b
GOAL_SLICE: t146-law-discovery-history

VALIDATOR: bash tests/ac/t146_law_discovery_history.sh
VALIDATOR: bash tests/mutants.sh
VALIDATOR: bash tests/inv/D1_context_budget.sh --grow 400
VALIDATOR: bash tests/lint.sh # standing
VALIDATOR: bash tests/enforcement.sh # standing
```
