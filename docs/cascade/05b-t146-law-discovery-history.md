# Stage 05b — T146 offline recurring-risk discovery — SPEC

Story T146 ([brief](05b-briefs.md#L165), [series](law-discovery-spec.md#t146)). Add
`bash tests/discovery.sh history [--min N] [--json]` (default `--min 2`) as a deterministic,
offline, read-only report over committed git history that detects recurring product risks across
distinct completed slices (never counting retries/attempts), joins committed design/execution
reviews, regression evidence, send-backs, and committed survivor/incident references, groups by
explicit `(subject, property)` first while emitting structural leads separately (each with a
stable `key`), separates `unresolved`, `reopened`, `covered`, and `dismissed` groups, marks
shallow/incomplete history visibly, and never reads local `.cascade/decisions.log` or modifies
the index or working tree.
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
reads committed git history strictly (ignoring local `.cascade/` logs and dirty/staged working
tree edits), collapses retries and send-backs into one distinct completed slice each (preserving
`--no-ff` merged branch history), evaluates each slice's finding digest at its committed review
revision so unrelated later edits never spuriously reopen declined findings, groups explicit
`(subject, property)` findings before emitting structural leads separately, distinguishes
`unresolved`, `reopened`, `covered`, and `dismissed` buckets, and surfaces incomplete/shallow
history explicitly — with zero writes, zero network/model calls, zero executed commands, and zero
gate changes.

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
| Surfaces recurring product risks across completed slices deterministically and offline from git history alone, independent of local `.cascade/decisions.log` or dirty/staged edits. | Only analyzes committed reviews, decisions, regressions, send-backs, and survivor files; uncommitted local work is intentionally excluded for reproducibility. |
| Separates explicit `(subject, property)` groups from structural leads (`shared-file`, `repeated-test-target`, `unpaired-state-transition`, `incompatible-decisions`) and keeps process lessons (`lessons.md`) separate from product risks. | State-pair detection requires explicit `state:<label> event:<label>` markers in source/review evidence (reporting `unknown` when a `transition:` marker lacks explicit labels) rather than guessing from free prose. |
| Evaluates each occurrence against its committed review revision (so unrelated later edits to a busy file do not falsely reopen a declined finding) and exports T147-ready dates, decision IDs, and counts via `--json`. | Requires non-shallow git history for complete slice reconstruction; shallow clones or reviews lacking completion transitions are explicitly flagged as `complete=false`. |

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
2. **Offline, deterministic, `HEAD`-only, read-only**:
   - Reads strictly from committed git state (`HEAD` tree and `git log`). Uncommitted or staged
     edits in the working tree or index MUST NOT change output.
   - **Never** reads `.cascade/decisions.log` or any untracked/gitignored `.cascade/` file, so
     identical git snapshots produce **byte-identical** stdout with or without local logs.
   - **Never** executes any law validator, red twin, or regression command (offline coverage lookup
     reads `Snapshot("HEAD").active_laws()` and `HEAD:docs/cascade/regress.md` text only).
   - **Never** modifies the git index, working tree, or `.cascade/`, makes zero network/model
     calls, writes zero signatures, and adds no blocking gate.

### 2. Distinct completed slices & incomplete history detection

1. Reconstructs slice lifecycle strictly from committed git history of `docs/cascade/hop-state.md`
   (falling back to `docs/cascade/envelope.md`) using `git log --reverse --topo-order -p --unified=0`
   (without `--first-parent`, matching `tests/patterns.sh` and `tests/lib/autopilot.py`, so slices
   developed on a branch and merged via `--no-ff` preserve every `EXECUTE 05b <slug>` transition
   and send-back):
   - A slice `S` is **completed** iff a committed state `EXECUTE 05b S` transitions to a later
     committed state whose `(stage, slice)` is not `(05b, S)` (or whose hop is `NONE`).
   - Send-backs (`EXECUTE 05b S -> GENERATE 05b S -> EXECUTE 05b S`) and multiple commits inside
     one slice are retries of `S` and count `S` **once** (never as multiple slices), while their
     send-back commit SHAs are retained as linked evidence for `S`.
   - Currently open / unaccepted slices (matching `HEAD`'s open `CURRENT_HOP` + `CURRENT_SLICE`)
     are NOT counted as completed slices.
2. **Incomplete / shallow history**:
   - `complete = False` whenever:
     - `git rev-parse --is-shallow-repository` is `true` (`shallow-repository`), OR
     - any committed `docs/cascade/05b-<slug>.md` or `docs/cascade/05b-<slug>-execution-review.md`
       file at `HEAD` that actually contains a `## Law discovery` or `## Execution law discovery`
       JSON section (ignoring non-review docs such as `05b-briefs.md`, `*-critique.md`,
       `*-mutants.md`, `*-switch-review.md`, `*-acceptance.md`) and is not the currently open
       slice lacks a visible completion transition in git history (`unobserved-slice-history:<slug>`).
   - Always emits:
     `HISTORY_STATUS  complete=true|false  completed_slices=<n>  reasons=<r1,r2|none>`.

### 3. Committed evidence joining, revision-stable digests & supersession

For each completed slice `S`, joins committed evidence from `Snapshot("HEAD")` and `git log`:
1. **Committed reviews**: `docs/cascade/05b-<S>.md` (`## Law discovery`) and
   `docs/cascade/05b-<S>-execution-review.md` (`## Execution law discovery`), capturing each
   finding (`subject`, `property`, `severity`, `sequence`, `impact`, `evidence`, `check`, `twin`),
   review `laws`, `examined`, `verdict`, the last commit SHA `rev_sha` modifying that review file,
   and that commit's UTC date (`YYYY-MM-DD`).
2. **Revision-stable digest matching (C2)**:
   - Because `discovery.finding_payload` includes `file_sha256` of each cited evidence file, an
     unrelated later edit to a busy file in a subsequent slice must not invalidate an earlier
     slice's signed decision.
   - Each occurrence computes its digest against `Snapshot(rev_sha)` (the commit where its review
     was committed) AND `Snapshot("HEAD")`; a committed decision matches the occurrence if its
     `digest` equals EITHER digest (and `scope == S`, `group == finding_group(item)`). Thus
     unrelated later edits to a shared file keep `dismissed` / `covered` stable, while modifying
     the finding itself or adding a new slice's finding creates an unmatched digest and reopens!
3. **Full decision history including supersession (C10)**:
   - Parses ALL `DECISION:` records inside `HEAD:docs/cascade/discovery-decisions.md` `EDIT` blocks,
     retaining both `active` decisions (non-superseded) and `superseded` history.
   - A `decline` superseded by `link_law` on the same `(scope, group)` is a valid resolution (NOT
     an `incompatible-decisions` conflict!). Active non-superseded decisions with conflicting
     actions (`decline` vs `link_law`/`redesign`) across occurrences of the same group DO trigger
     `incompatible-decisions`.
4. **Regression evidence, send-backs, survivor/incident refs, process lessons**:
   - `regression_refs`: `HEAD:docs/cascade/regress.md` commands grouped under `### <S>`.
   - `sendback_refs`: committed `EXECUTE 05b S -> GENERATE 05b S` transitions and commits in `S`'s
     range matching `patterns.sh`'s `SEND_BACK` / `SEND_BACK_AUTO` patterns.
   - `survivor_refs`: committed `HEAD:docs/cascade/05b-<S>-mutants.md` survivor IDs (`| <8-hex> |`),
     committed `HEAD:docs/cascade/shadow-evidence.jsonl` misses for `S`, and committed
     `HEAD:docs/cascade/05b-<S>-switch-review.md` finding IDs.
   - `process_lessons_excluded`: count of `LESSON L<n>:` lines in `HEAD:docs/cascade/lessons.md`,
     kept strictly separate from product property groups.

### 4. Explicit property groups first vs separate advisory leads

1. **Explicit product property groups (`kind="property"`)**:
   - Grouped strictly by T143's canonical `(subject, property)` key (`discovery.finding_group(item)`).
     Two unrelated properties touching the exact same busy file ALWAYS remain separate groups.
   - Deduplicates retries/reviews within one slice by distinct completed slice slug (`distinct_slices`);
     a group qualifies when `len(distinct_slices) >= min`.
   - Note on terminology (C1): in T146/T147, dismissible/reopenable candidates are explicit
     property groups backed by T143 decisions (`docs/cascade/discovery-decisions.md`); structural
     leads below carry a stable `key` (`lead:<lead_type>:<sha12>`) so T147 can track whether a
     subsequent GENERATE review promoted or addressed a lead without duplicating it, while
     structural leads themselves are never proof and never block a hop.
   - **Exhaustive 4-bucket classification (C3)**:
     Let each occurrence's active status be `linked` (`action == "link_law"` and `law in active_laws`),
     `declined` (`action == "decline"` matching occurrence digest), or `open` (no matching active
     decision, or `redesign`, or `link_law` pointing to an inactive law):
     - **`covered`**: zero `open` occurrences AND every occurrence is `linked` (no active `decline`).
       Excluded from `ACTION`.
     - **`dismissed`**: zero `open` occurrences AND every occurrence is `declined` (no active
       `link_law`). Excluded from `ACTION`.
     - **`reopened`**: (a) zero `open` occurrences with MIXED active `linked` + `declined` actions
       (contradictory decisions requiring reconciliation!), OR (b) >=1 `open` occurrence AND the
       group has at least one active or historical `decline`/`redesign` decision. Included in `ACTION`.
     - **`unresolved`**: >=1 `open` occurrence and no active or historical `decline`/`redesign`
       decision. Included in `ACTION`.
2. **Structural / heuristic leads (`kind="lead"`, NEVER proof, separate section)**:
   All leads carry a stable `key` (`lead:<lead_type>:<sha12>`) and require `len(distinct_slices) >= min`:
   - `shared-file`: non-doc source file modified across `>= min` distinct completed slices or cited
     in review evidence across `>= min` distinct completed slices (never merges unrelated explicit
     property groups in that file).
   - `repeated-test-target`: regression command in `HEAD:docs/cascade/regress.md` appearing under
     `>= min` distinct completed slice sections.
   - `unpaired-state-transition` (C9 grammar & pairing scope):
     - Scans committed review findings (`sequence`, `interaction`) and cited evidence lines for
       explicit markers `state:<label>` + `event:<label>` (regex
       `\bstate:([A-Za-z0-9_.-]+)\s+event:([A-Za-z0-9_.-]+)\b`) and transition markers
       `\btransition:\s*([^\n]+)`.
     - Inverse event pairs: `debit`/`refund`, `lock`/`unlock`, `open`/`close`, `reserve`/`release`,
       `create`/`delete`, `start`/`stop`.
     - **Pairing scope**: paired strictly within the same `(file, state_label)` across completed
       slices. If both an event and its inverse appear for `(file, state_label)`, NO lead is emitted.
       If an explicit `(file, state_label, event_label)` appears across `>= min` distinct completed
       slices without its inverse for `(file, state_label)`, emits a lead with explicit
       `state_label=<S>`, `event_label=<E>`.
     - **Unknown labels**: if a `transition:` marker appears across `>= min` distinct completed
       slices on a file without explicit `state:<S> event:<E>` labels, emits a lead with
       `state_label="unknown"` and `event_label="unknown"` (never guessing labels!).
   - `incompatible-decisions`: any explicit property group (`>= min` distinct slices) that has
     conflicting non-superseded active decision actions across slices (e.g., `decline` on one slice
     and `link_law` or `redesign` on another; superseding `decline` with `link_law` on the same
     `(scope, group)` is NOT a conflict!).

### 5. Deterministic ranking, text layout & field-level `--json` schema (C6)

1. Groups within each section are ranked deterministically by:
   `(-impact_weight, -slice_count, key)` where `impact_weight` is `critical=3`, `advisory=2`,
   `incompatible-decisions=2`, `unpaired-state-transition=1`, `shared-file=0`,
   `repeated-test-target=0`.
2. **Text output**:
   - `HISTORY_STATUS  complete=true|false  completed_slices=<n>  reasons=<r1,r2|none>`
   - `ACTION  <key>  status=unresolved|reopened  impact=<critical|advisory>  slices=<n> (<csv>)`
     followed by indented `subject:`, `property:`, `revisions:`, `locations:`, `features:`,
     `coverage:`, `question:` (plus `sendbacks:`/`survivors:` when non-empty).
   - `COVERED  <key> ...` and `DISMISSED  <key> ...` (separate from `ACTION`).
   - `LEAD  <key>  type=<lead_type>  impact=<...>  slices=<n> (<csv>)` with `target:`, `revisions:`,
     `locations:`, `features:`, `coverage:`, `question:`, optional `state_label:`/`event_label:`,
     and `note: lead only (not proof)`.
   - `HISTORY_SUMMARY  actionable=<a>  unresolved=<u>  reopened=<r>  covered=<c>  dismissed=<d>  leads=<l>  completed_slices=<s>  min=<m>  complete=<true|false>  process_lessons_excluded=<p>`
3. **Field-level `--json` schema (`version: 1`, T147-ready)**:
   - `version`: `1`
   - `history_status`: `{"complete": bool, "completed_slices": int, "reasons": [str]}`
   - Each item in `actionable`, `covered`, `dismissed`:
     `{"key", "kind": "property", "status", "impact", "subject", "property", "distinct_slices", "slice_count", "revisions", "locations", "affected_features", "regression_refs", "sendback_refs", "survivor_refs", "coverage", "decision_ids", "decision_dates", "first_seen_date", "last_seen_date", "question"}`
   - Each item in `leads`:
     `{"key", "kind": "lead", "lead_type", "impact", "target", "distinct_slices", "slice_count", "revisions", "locations", "affected_features", "coverage", "state_label", "event_label", "question", "note": "lead only (not proof)"}`
   - `summary`:
     `{"actionable", "unresolved", "reopened", "covered", "dismissed", "leads", "completed_slices", "min", "complete", "process_lessons_excluded", "promotions", "declines", "oldest_pending_date"}`

## Acceptance criteria

- **AC1 (Distinct completed slices vs retries, `--no-ff` merged branch slices, 2-slice qualification, busy-file property isolation, process lessons excluded):**
  On an installed copy (`install.sh --no-plugin`), 3 attempts (2 send-backs) in 1 completed slice
  count as **1** slice; a slice developed on a feature branch and merged with `--no-ff` is counted
  as completed; 2 completed slices sharing a `(subject, property)` qualify at `--min 2` with linked
  revisions, locations, regression commands, and survivor refs; 2 unrelated properties on `src/busy.py`
  stay separate groups; an open slice is excluded; and `docs/cascade/lessons.md` stays excluded.
- **AC2 (4-bucket separation, revision-stable decline under unrelated edits, supersession vs conflict, reopening, rigorous ranking):**
  Covered (`link_law` to active D1) and unchanged declined (`dismissed`, even after an unrelated
  later edit to the same evidence file!) stay OUT of `ACTION`; a superseded `decline -> link_law`
  group lands in `covered` with zero `incompatible-decisions` lead; a mixed conflicting group
  (`audit:mode`) lands in `ACTION` as `reopened`; new evidence in a second slice reopens a declined
  group into `ACTION`; ranking proves critical (`zzz:debit`) beats advisory (`mmm:tri`), 3-slice
  advisory (`mmm:tri`) beats 2-slice advisory (`aaa:retry`), and equal-impact equal-count tie-breaks
  by ascending key.
- **AC3 (Advisory leads, explicit vs `unknown` state/event labels, paired state transitions suppressed):**
  `shared-file` (`src/busy.py`), `repeated-test-target`, `incompatible-decisions`, and
  `unpaired-state-transition` (explicit `state=pending event=debit` AND unlabeled `transition:` ->
  `state_label=unknown`, `event_label=unknown`) appear under `LEAD`, while a paired transition
  (`state:cart event:reserve` + `state:cart event:release` in the same file) emits NO lead.
- **AC4 (Complete vs shallow vs unobserved-slice history, byte-identical with/without local logs & dirty/staged working tree, zero writes from first run, offline no-exec):**
  Full-history fixture reports `complete=true` (`reasons=[]`); unobserved committed review
  (`05b-s-ghost.md` with `## Law discovery` and no completion transition) reports `complete=false`
  (`unobserved-slice-history:s-ghost`); `git clone --depth 1` reports `complete=false`
  (`shallow-repository`); output is byte-identical with vs without `.cascade/decisions.log` AND with
  dirty/staged working-tree edits; full-tree+index hash taken BEFORE the first run proves zero
  writes; and trap commands in `envelope.md`/`regress.md` are never executed.
- **AC5 (`--json` T147 schema, `--min` validation, live pack determinism & clean tree):**
  `--json` emits all required top-level, group, lead, and T147 summary fields (`first_seen_date`,
  `decision_ids`, `promotions`, `declines`, `oldest_pending_date`); invalid `--min 0` and unknown
  flags exit non-zero; live pack repo runs produce byte-identical output and leave `git status`
  unchanged.
