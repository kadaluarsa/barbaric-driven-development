# Plan — Stage 05b t146-law-discovery-history

## Objective

Implement T146 offline recurring-risk discovery ([spec](../05b-t146-law-discovery-history.md),
[brief](../05b-briefs.md#L165), [series](../law-discovery-spec.md#t146)): add
`bash tests/discovery.sh history [--min N] [--json]` (default `--min 2`) as a deterministic,
offline, `HEAD`-only, read-only report over committed git history that counts distinct completed
slices (preserving `--no-ff` merge branches, never counting retries/attempts), joins committed
design/execution reviews, regression evidence, send-backs, and committed survivor/incident
references, evaluates finding digests at each review's committed revision, groups by explicit
`(subject, property)` first while emitting structural leads separately, separates `unresolved`,
`reopened`, `covered`, and `dismissed` buckets exhaustively, marks shallow/unobserved history
visibly, and exports T147-ready dates, decision IDs, and counts via `--json`.

## In scope this execute

- `tests/lib/discovery_history.py` — new Python module implementing `history(args)` for
  `tests/discovery.sh history [--min N] [--json]`: `--reverse --topo-order` completed-slice
  detection from committed hop-state history, shallow and `unobserved-slice-history` detection
  (scanning only committed files containing `## Law discovery` / `## Execution law discovery`),
  joining committed reviews + `docs/cascade/regress.md` + committed send-backs + committed
  survivor/incident refs (`05b-*-mutants.md`, `shadow-evidence.jsonl`, `*-switch-review.md`),
  revision-stable digest matching (`Snapshot(rev_sha)` + `Snapshot("HEAD")`), full decision history
  parsing including supersession, exhaustive 4-bucket classification (`unresolved`, `reopened`,
  `covered`, `dismissed`), separate advisory leads (`shared-file`, `repeated-test-target`,
  `unpaired-state-transition` with explicit `state:`/`event:` pairing by `(file, state_label)` or
  `unknown` on unlabeled `transition:`, `incompatible-decisions`), deterministic ranking, and
  T147-ready `--json` schema.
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
   - Discover completed slices strictly from committed git history (`git log --reverse --topo-order -p --unified=0 -- docs/cascade/hop-state.md docs/cascade/envelope.md`) so `--no-ff` merged branch slices and send-backs are preserved while 3 attempts in 1 slice count once.
   - Detect shallow clones (`shallow-repository`) and committed review files (`## Law discovery` / `## Execution law discovery`) lacking completion transitions (`unobserved-slice-history:<slug>`), excluding the currently open slice; emit `history_status.complete` and `history_status.reasons`.
   - Join committed per-slice evidence (`HEAD` + `git log`, never `.cascade/decisions.log` or dirty/staged files): reviews, `regress.md`, send-backs, survivor/incident refs, keeping `lessons.md` process lessons separate (`process_lessons_excluded`).
   - Match each occurrence against committed `discovery-decisions.md` (preserving superseded records) at both `Snapshot(rev_sha)` and `Snapshot("HEAD")` so unrelated later edits never falsely reopen dismissed groups, while superseding `decline -> link_law` resolves cleanly and mixed non-superseded actions reopen + emit `incompatible-decisions`.
   - Emit explicit `(subject, property)` groups (`finding_group`) separated into `actionable` (`unresolved`/`reopened`), `covered`, and `dismissed`, plus separate advisory `leads` (`shared-file`, `repeated-test-target`, `unpaired-state-transition`, `incompatible-decisions`) ranked by `(-impact_weight, -slice_count, key)`, with T147 dates/decision IDs/counts in `--json`.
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
