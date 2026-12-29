# Stage 05b — T146 offline recurring-risk discovery — SPEC

Story T146 ([brief](05b-briefs.md#L165), [series](law-discovery-spec.md#t146)). Add
`bash tests/discovery.sh history [--min N] [--json]` (default `--min 2`) as a deterministic,
offline, read-only report over committed git history that detects recurring product risks across
distinct completed slices (never counting retries/attempts), joins committed design/execution
reviews, regression evidence, send-backs, and committed survivor/incident references, groups by
explicit `(subject, property)` first while emitting structural leads separately, separates
`unresolved`, `reopened`, `covered`, and `dismissed` groups, marks shallow/incomplete history
visibly, and never reads local `.cascade/decisions.log` or modifies the index or working tree.
[Plan](plans/05b-t146-law-discovery-history.md).

## Before vs after

Today `tests/discovery.sh` verifies single-slice design reviews (T142), human decisions (T143),
planned impact (T144), and execution reconciliation (T145), while `tests/patterns.sh` analyzes
local `.cascade/decisions.log` process patterns — nothing aggregates recurring product properties
across distinct completed slices from committed git history alone.

```mermaid
flowchart LR
  Rev[Single-slice reviews + decisions] -. per-slice only .-> End[No cross-slice product history]
  Log[Local .cascade/decisions.log] --> Pat[tests/patterns.sh: process lessons]
```

After T146, `bash tests/discovery.sh history --min 2 [--json]` (`tests/lib/discovery_history.py`)
reads committed git history strictly (ignoring local `.cascade/` logs), collapses retries and
send-backs into one distinct completed slice each, groups explicit `(subject, property)` findings
before emitting structural leads separately, distinguishes `unresolved`, `reopened`, `covered`, and
`dismissed` buckets, and surfaces incomplete/shallow history explicitly — with zero writes, zero
network/model calls, zero executed commands, and zero gate changes.

```mermaid
flowchart LR
  Git["Committed git history (hop-state, 05b reviews, decisions, regress.md, mutants, shadow-evidence)"] --> Hist["discovery.sh history --min 2"]
  Hist --> Act["ACTION: unresolved + reopened (ranked)"]
  Hist --> NonAct["COVERED + DISMISSED (excluded from action list)"]
  Hist --> Leads["LEADS: shared-file, repeated-test, state-pair, incompatible-decisions (never proof)"]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Surfaces recurring product risks across completed slices deterministically and offline from git history alone, independent of any developer's local `.cascade/decisions.log`. | Only analyzes committed reviews, decisions, regressions, send-backs, and survivor files; uncommitted local work is intentionally excluded for reproducibility. |
| Separates explicit `(subject, property)` groups from structural leads (`shared-file`, `repeated-test-target`, `unpaired-state-transition`, `incompatible-decisions`) and keeps process lessons (`lessons.md`) separate from product risks. | State-pair detection requires explicit `state:` and `event:` labels in source/review evidence (reporting `unknown` when absent) rather than guessing from free prose. |
| Strictly read-only with zero command execution, zero index/worktree writes, no new gate, and a structured `--json` payload ready for T147 nightly delivery. | Requires non-shallow git history for complete slice reconstruction; shallow clones are explicitly flagged as `complete=false`. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t146-law-discovery-history",
  "phase": "design",
  "examined": [
    "tests/lib/discovery.py:1400",
    "tests/lib/discovery.py:250",
    "tests/patterns.sh:100",
    "tests/ac/t69_gradle_tuning.sh:374",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T146 adds tests/lib/discovery_history.py, adds a 3-line history subcommand dispatch to tests/lib/discovery.py, updates expected_install in tests/ac/t69_gradle_tuning.sh, and documents discovery.sh history in USAGE.md; seam.py, .githooks/pre-commit, loop.sh, enforcement.sh, regress.sh, patterns.sh, affected.py, and tests/inv/* stay untouched.",
  "verdict": "clear",
  "reason": "D1 prompt budget is untouched because .claude/hooks/seam.py is not modified. discovery_history.py is purely read-only and offline, adding no blocking gate and keeping all existing discovery.py subcommands (review, review-exec, impact, pending, verify) unchanged.",
  "findings": [],
  "impact": {
    "digest": "5938fd951a1a3b64e9a764cd5b218905af80a151c0222cb42f45c561e0c5f40f",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T146 reuses discovery.py decision parsing read-only without changing T143 verification or pending projection; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T146 does not modify impact --plan logic in discovery.py; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "T146 does not modify impact --diff or review-exec logic in discovery.py; t145_discovery_execution.sh stays green."
      },
      "IMP-dfd06c9c": {
        "status": "covered",
        "reason": "T146 does not modify _changed_entries rename handling in discovery.py; t148_discovery_exempt_rename.sh stays green."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "reason": "T146 only appends USAGE.md docs and does not modify telemetry.py or loop.sh; t149_validator_runtime_telemetry.sh stays green."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "reason": "T146 does not modify test_select.py or select_deps.json; t150_dependency_aware_test_selection.sh stays green."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "reason": "T146 reads committed docs/cascade/shadow-evidence.jsonl read-only as optional incident evidence without modifying shadow_val.py; t151_shadow_validation.sh stays green."
      },
      "IMP-defd119c": {
        "status": "covered",
        "reason": "T146 does not modify val_escalate.py; t152_validation_escalation.sh stays green."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "reason": "tests/ac/t69_gradle_tuning.sh expected_install is updated in scope to include ./tests/lib/discovery_history.py; T69 AC1-AC9 stay green."
      },
      "UNK-f7803e90": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repository without a Gradle module map; all four planned files (discovery_history.py, discovery.py, t69_gradle_tuning.sh, USAGE.md) were manually verified against D1, T69, and T142-T152."
      },
      "UNK-fc36ee67": {
        "status": "scope_reviewed",
        "reason": "All 9 direct impact rows and 2 unknown rows were emitted before truncation; the 137 truncated trailing rows are advisory text-hint matches across historical docs."
      }
    }
  }
}
```

## Contract

### 1. Command interface, read-only & offline guarantees

```
bash tests/discovery.sh history [--min N] [--json]
```

1. Default `--min` is `2`; `N` must be a positive integer (`>= 1`). Unknown flags or invalid `--min`
   exit non-zero via `discovery.py`'s error handler.
2. **Offline, deterministic, read-only**:
   - Reads strictly from committed git state (`HEAD` tree and `git log`).
   - **Never** reads `.cascade/decisions.log` or any untracked/gitignored `.cascade/` file, so
     identical git snapshots produce **byte-identical** stdout with or without local logs.
   - **Never** executes any law validator, red twin, or regression command (offline coverage lookup
     reads `Snapshot("HEAD").active_laws()` and `docs/cascade/regress.md` text only).
   - **Never** modifies the git index, working tree, or `.cascade/`, makes zero network/model
     calls, writes zero signatures, and adds no blocking gate.

### 2. Distinct completed slices & incomplete history detection

1. Reconstructs slice lifecycle strictly from first-parent committed git history of
   `docs/cascade/hop-state.md` (falling back to `docs/cascade/envelope.md`), following the
   transition convention of `tests/patterns.sh` and `tests/lib/autopilot.py`:
   - A slice `S` is **completed** iff a committed state `EXECUTE 05b S` transitions to a later
     committed state whose `(stage, slice)` is not `(05b, S)` (or whose hop is `NONE`).
   - Send-backs (`EXECUTE 05b S -> GENERATE 05b S -> EXECUTE 05b S`) and multiple commits inside
     one slice are retries of `S` and count `S` **once** (never as multiple slices), while their
     send-back commit SHAs are retained as linked evidence for `S`.
   - Currently open / unaccepted slices are NOT counted as completed slices.
2. **Incomplete / shallow history**:
   - `complete = False` whenever `git rev-parse --is-shallow-repository` is `true`, OR any
     committed `docs/cascade/05b-<slug>.md` / `docs/cascade/05b-<slug>-execution-review.md` slice
     (other than a currently open slice) lacks a visible completion transition in git history
     (`unobserved-slice-history:<slug>`).
   - Always emits:
     `HISTORY_STATUS  complete=true|false  completed_slices=<n>  reasons=<r1,r2|none>`.

### 3. Committed evidence joining & process-lesson separation

For each completed slice `S`, joins committed evidence from `Snapshot("HEAD")` and `git log`:
1. **Committed reviews**: `docs/cascade/05b-<S>.md` (`## Law discovery`) and
   `docs/cascade/05b-<S>-execution-review.md` (`## Execution law discovery`), capturing each
   finding (`subject`, `property`, `severity`, `sequence`, `impact`, `evidence`, `check`, `twin`),
   review `laws`, `examined`, `verdict`, and the last commit SHA modifying that review file.
2. **Regression evidence**: `docs/cascade/regress.md` commands grouped under `### <S>`.
3. **Send-backs**: committed `EXECUTE 05b S -> GENERATE 05b S` transitions and commits in `S`'s
   range whose subject matches `tests/patterns.sh`'s `SEND_BACK` / `SEND_BACK_AUTO` patterns.
4. **Survivor / incident references**: committed `docs/cascade/05b-<S>-mutants.md` survivor rows
   (`| <8-hex> | ... |`), committed `docs/cascade/shadow-evidence.jsonl` misses for `S`, and
   committed `docs/cascade/05b-<S>-switch-review.md` finding IDs.
5. **Process lessons separate**: `docs/cascade/lessons.md` (`LESSON L<n>`) is never merged into
   product property groups (`process_lessons_excluded` count reported in summary/JSON).

### 4. Explicit property groups first vs separate advisory leads

1. **Explicit product property groups (`kind="property"`)**:
   - Grouped strictly by T143's canonical `(subject, property)` key (`finding_group`: normalized
     `subject` + normalized `property`). Two unrelated properties touching the exact same busy file
     ALWAYS remain separate groups.
   - Deduplicates retries/reviews within one slice by distinct completed slice slug (`distinct_slices`);
     a group qualifies when `len(distinct_slices) >= min`.
   - Offline status resolution against committed `docs/cascade/discovery-decisions.md` and
     `active_laws`:
     - **`covered`**: every occurrence is linked to an active in-force `D#` law (`link_law` where
       `law in active_laws`), with no unresolved finding. Excluded from the action list.
     - **`dismissed`**: every occurrence matches an unchanged committed `decline` decision (exact
       `digest` match) and no new unresolved occurrence exists in the group. Excluded from the
       action list.
     - **`reopened`**: had at least one prior committed `decline` or `redesign` decision on the
       group AND now has at least one unresolved occurrence (a new slice's finding or a changed
       digest). Included in the action list.
     - **`unresolved`**: has unresolved occurrences and no prior `decline`/`redesign` decision.
       Included in the action list.
2. **Structural / heuristic leads (`kind="lead"`, NEVER proof, separate section)**:
   - `shared-file`: non-doc source file modified across `>= min` distinct completed slices or cited
     in review evidence across `>= min` distinct completed slices (never merges unrelated explicit
     property groups in that file).
   - `repeated-test-target`: regression command or test path referenced across `>= min` distinct
     completed slices.
   - `unpaired-state-transition`: scans committed review/evidence text for explicit state/event
     markers (`state:<S>` and `event:<E>`). When a completed slice's evidence cites a state/event
     transition (`state:<S> event:<E>`) whose inverse event (`debit`/`refund`, `lock`/`unlock`,
     `open`/`close`, `reserve`/`release`, `create`/`delete`, `start`/`stop`) is not observed across
     the evidence, emits a lead with the explicit `state_label` and `event_label`; when a
     transition marker omits explicit `state:` or `event:` labels, reports `state_label=unknown` /
     `event_label=unknown` instead of guessing.
   - `incompatible-decisions`: same canonical property group has conflicting active/historical
     decision actions (e.g., `decline` alongside `link_law` or `redesign`).

### 5. Deterministic ranking & output format

1. Groups within each section are ranked deterministically by:
   `(-impact_weight, -slice_count, stable_key)` where `impact_weight` is `critical=3`,
   `advisory=2`, `incompatible-decisions=2`, `unpaired-state-transition=1`, `shared-file=0`,
   `repeated-test-target=0`.
2. Every printed group/lead includes: `key`, `kind`, `status`, `impact`, `slices` (`slice_count`
   and sorted distinct slice names), `revisions`, `locations`, `affected_features`, `coverage`
   (in-force laws + regression refs, or `none`), linked `sendbacks`/`survivors` (when present), and
   a concrete `question`.
3. Text layout separates buckets cleanly:
   - `HISTORY_STATUS  complete=...  completed_slices=...  reasons=...`
   - Actionable property groups: `ACTION  <key>  status=unresolved|reopened  impact=...  slices=<n> (<list>)`
     followed by indented `subject:`, `property:`, `revisions:`, `locations:`, `features:`,
     `coverage:`, `question:` (plus `sendbacks:`/`survivors:` when non-empty).
   - Non-actionable buckets: `COVERED  <key> ...` and `DISMISSED  <key> ...` (never under `ACTION`).
   - Advisory leads: `LEAD  <key>  type=<lead_type>  impact=...  slices=<n> (<list>)` with explicit
     `state_label=`/`event_label=` on state-transition leads and `note: lead only (not proof)`.
   - `HISTORY_SUMMARY  actionable=<a>  unresolved=<u>  reopened=<r>  covered=<c>  dismissed=<d>  leads=<l>  completed_slices=<s>  min=<m>  complete=<true|false>  process_lessons_excluded=<p>`
4. `--json` prints a deterministic JSON object (`version: 1`, `history_status`, `actionable`,
   `covered`, `dismissed`, `leads`, `summary`) for T147.

## Acceptance criteria

- **AC1 (Distinct completed slices vs retries, 2-slice qualification, busy-file property isolation, process lessons excluded):**
  On an installed copy (`install.sh --no-plugin`), 3 attempts (2 send-backs) in 1 completed slice
  count as **1** slice (excluded at `--min 2`, `slices=1` with send-back refs at `--min 1`); 2
  completed slices sharing a `(subject, property)` qualify at `--min 2` with linked revisions,
  locations, regression commands, and survivor refs; 2 unrelated properties on the same busy file
  `src/busy.py` stay separate groups while `src/busy.py` appears only as a separate `shared-file`
  lead; an open in-progress slice is not counted; and `docs/cascade/lessons.md` stays excluded.
- **AC2 (Bucket separation, reopening on new evidence, deterministic ranking, concrete question):**
  Covered (`link_law` to active D1) and unchanged declined (`dismissed`) 2-slice groups stay OUT of
  `ACTION` and appear only in `COVERED` / `DISMISSED`; a previously declined group with new
  unresolved evidence in a second slice becomes `reopened` and appears in `ACTION`; groups rank by
  impact (`critical` before `advisory`), then distinct slices, then stable key; every group prints
  revisions, locations, affected features, coverage, and a concrete question.
- **AC3 (Advisory leads & explicit state/event labels vs `unknown`):**
  Shared files, repeated test targets, incompatible historical decisions, and unpaired state
  transitions appear under `LEAD` (labeled as leads, never proof); explicit `state:`/`event:`
  labels are reported verbatim, while absent state/event labels report `state_label=unknown` /
  `event_label=unknown`.
- **AC4 (Shallow history, byte-identical with/without local logs, zero writes, offline no-exec):**
  A `git clone --depth 1` repo reports `complete=false` with `shallow-repository`; identical
  snapshots with vs without `.cascade/decisions.log` yield byte-identical output; full-tree + index
  hashing confirms zero writes; and trap commands in `envelope.md`/`regress.md` are never executed.
- **AC5 (`--json` schema for T147, `--min` validation, live pack determinism):**
  `--json` emits valid JSON with all required keys; invalid `--min 0` and unknown flags fail
  non-zero; running `bash tests/discovery.sh history --min 2` twice on the live pack repo produces
  byte-identical output and zero worktree changes.
