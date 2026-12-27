# Stage 05b — T145 law discovery execution review — SPEC

Story T145 ([brief](05b-briefs.md#L160), no separate PRD ID). Reconcile planned risks with the
final implementation at `EXECUTE` acceptance by binding a separate execution review file to the
frozen design review, law and decision inputs, and actual diff content across manual, staged, and
automatic acceptance edges. [Series](law-discovery-spec.md#t145) ·
[Plan](plans/05b-t145-law-discovery-execution.md).

## Before vs after

Today T142–T144 validate design-time law discovery and planned impact before `EXECUTE` opens, but
nothing compares the actual implementation diff (including same-file behavior changes, renames,
deletions, unexpected writes, or newly reached dependencies) against the frozen plan at `EXECUTE`
acceptance.

```mermaid
flowchart LR
  Design[GENERATE review + plan impact] --> Exec[EXECUTE build]
  Exec --> Loop[tests/loop.sh green]
  Loop -. no diff reconciliation .-> Accept[Accept edge]
```

After T145, `bash tests/discovery.sh impact --diff` compares the actual diff since `slice_base`
against the frozen plan at `hop_open`, and `bash tests/discovery.sh review-exec` binds a separate
execution review file to four digests (`design_digest`, `inputs_digest`, `diff_digest`,
`impact_digest`) and enforces it across `stop_guard.py`, `autopilot.py`, and `.githooks/pre-commit`.

```mermaid
flowchart LR
  Base[hop_open plan + slice_base diff] --> Diff[discovery.sh impact --diff]
  Diff -->|4 digests + diff rows| ExecRev[05b-slug-execution-review.md]
  Decisions[T143 discovery-decisions.md] --> Gate[discovery.sh review-exec]
  ExecRev --> Gate
  Gate -->|stale, missing, conflict, send_back, critical| Block[Block accept edge]
  Gate -->|fresh & all dispositions answered| Pass[Allow accept alongside loop/scope/oracle]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Catches undisclosed new interactions, unexpected writes, renames, deletions, and same-file behavior additions even when `tests/loop.sh` passes and the original design review was clean. | Authors must produce and disposition a separate `docs/cascade/05b-<slug>-execution-review.md` file (and list it in the slice plan) before `EXECUTE 05b` acceptance. |
| Excludes only the execution review file and generated edge receipts from self-hashing, preventing digest cycles on review-only edits while immediately invalidating evidence after any code, law, or decision edit. | Every post-review code edit requires re-running `impact --diff` and refreshing the execution review digests and dispositions. |
| Reuses T143 append-only decisions and preserves `send_back` evidence, while keeping manual, staged (`--edge`), and automatic (`autopilot`) acceptance gates aligned on the exact tree without modifying `affected.py`, `watchdog.py`, or `seam.py` (D1). | Prospective rollout activates only for slices whose `EXECUTE` opening commit ships discovery with a design review and slice plan, leaving legacy pre-T145 fixtures unaffected. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t145-law-discovery-execution",
  "phase": "design",
  "examined": [
    "tests/lib/discovery.py:725",
    ".githooks/pre-commit:44",
    ".claude/hooks/stop_guard.py:600",
    "tests/lib/autopilot.py:305",
    "tests/lib/affected.py:121",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T145 gates EXECUTE 05b acceptance across pre-commit (staged index), stop_guard.py (worktree), and autopilot.py (pre-edge hop state), interacting with T130 autopilot send-back, T134 DRIFT_GATE, T89 frozen oracle, and legacy EXECUTE fixtures in tests/enforcement.sh and tests/ac/.",
  "verdict": "clear",
  "reason": "D1 prompt budget is untouched because seam.py is not modified. Prospective exec_due activates only when the EXECUTE opening commit ships discovery with a design review and slice plan, keeping legacy fixtures and send-back/cancellation edges unblocked while enforcing fail-closed checks on current slices.",
  "findings": [],
  "impact": {
    "digest": "93e1c743efa28713e7deabba7d69f6bd277dacb95dede0f0932c8fca605bf5a3",
    "dispositions": {
      "IMP-10c13947": {
        "status": "covered",
        "reason": "T145 extends discovery.py, pre-commit, stop_guard.py, and autopilot.py alongside T142 review without altering GENERATE 05b design review rules; t142_discovery.sh stays green."
      },
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T145 reuses T143 discovery-decisions.md resolution and extends pending/compute_delta to execution review findings while keeping t143_discovery_decisions.sh green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T145 reuses T144 planned-impact helpers to compare observed diffs against the frozen plan while keeping impact --plan and t144_discovery_impact.sh unchanged."
      },
      "UNK-18a8d59b": {
        "status": "scope_reviewed",
        "reason": "The pack repo is non-Gradle; all planned paths (discovery.py, pre-commit, stop_guard.py, autopilot.py, USAGE.md, and T145's own execution review) were reviewed manually against existing enforcement tests."
      },
      "UNK-9e7a0cee": {
        "status": "scope_reviewed",
        "reason": "Only trailing advisory text-hint rows over historical slice docs were truncated; all direct accepted-spec and unknown rows are preserved and dispositioned."
      }
    }
  }
}
```

## Contract

1. **Diff impact command and snapshot parity.** Add `bash tests/discovery.sh impact --diff [--head | --edge]`.
   - Select the active `EXECUTE 05b <slug>` slice from:
     - default (worktree): working-tree hop state (honoring `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE` when passed by a pre-edge gate such as `autopilot.py`) and observed diff from `diff_base` to the working tree (`git diff --name-status -M -z <diff_base>` plus untracked non-ignored files `git ls-files --others --exclude-standard -z`);
     - `--head`: `HEAD` hop state (or `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE`) and observed diff from `diff_base` to `HEAD` (`git diff --name-status -M -z <diff_base> HEAD`);
     - `--edge`: pre-edge `HEAD` hop state (`EXECUTE 05b <slug>`) while verifying the staged index leaves `EXECUTE 05b <slug>` to accept (not equal to `before` and not send-back `GENERATE 05b <slug>`), and observed diff from `diff_base` to the staged git index (`git diff --cached --name-status -M -z <diff_base>`).
   - Resolve `plan_base = affected.hop_open(root)` (the commit opening the current `EXECUTE 05b <slug>` run, where the frozen design review and frozen plan live) and `diff_base = affected.slice_base(root)` (the commit opening the slice's build across any send-back chain) without modifying `tests/lib/affected.py`.
   - Fail closed on missing required inputs (no `HEAD`, missing `plan_base`/`diff_base`, shallow history hiding the opening commit, missing `envelope.md`, unreadable/duplicate laws, missing frozen design review or frozen plan at `plan_base`).
   - Exclude **only** the slice's own execution review file (`docs/cascade/05b-<slug>-execution-review.md`), generated edge receipts (`docs/cascade/goal.md`, `docs/cascade/regress.md`, `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md`, `docs/cascade/05b-briefs-archive.md`, and `.cascade/*`), and (in pre-split repos without `hop-state.md`) hop-field-only (`CURRENT_HOP`/`CURRENT_STAGE`/`CURRENT_SLICE`) edits in `docs/cascade/envelope.md`.
2. **Observed vs planned reconciliation rows.** Read the frozen plan (`extract_planned_paths`) and frozen planned impact (`compute_plan_impact`) from `Snapshot(plan_base)`. Compare against observed non-excluded diff entries:
   - `planned-behavior` (`direct`): emitted for every modified or added file that matches a planned path, forcing an explicit check for new behavior inside already planned files.
   - `unexpected-write` (`direct`): emitted for every added, modified, type-changed, copied, or untracked path outside the planned paths.
   - `path-deleted` (`direct`): emitted for every deleted path (planned or unplanned).
   - `path-renamed` (`direct`): emitted for every renamed path (`source=old_path`, `target=new_path`), and trace **both** old and new paths against modules, laws, specs, decisions, regressions, and pending proposals.
   - Newly reached interactions (`direct` / `dependency` with `rel` prefixed `new-`: `new-module-dependency`, `new-law-path`, `new-law-module`, `new-law-dependency`, `new-accepted-spec`, `new-locked-decision`, `new-discovery-decision`, `new-regression-command`, `new-regression-dependency`, `new-pending-proposal`, `new-pending-dependency`): emitted for any module, law, accepted spec, locked/discovery decision, regression command, or pending proposal reached by the observed changed paths (including Gradle dependency closure via `affected.module_map`) whose `(rel, target)` was not already present in the frozen planned impact at `plan_base`. Never execute commands extracted from docs or linked laws during `impact --diff`.
   - Emit explicit `unknown` rows for `missing-map` (non-Gradle, failing Gradle map, or snapshot/worktree Gradle build-file mismatch on `--head`/`--edge`), `unmapped-path` (observed non-doc path owning no Gradle module), and `truncated` (when rows exceed 100, dropping trailing hints first).
   - Emit deterministic stable row IDs, sorted by `(confidence_rank, rel, target, source, id)`.
3. **Four cycle-free cryptographic digests.** Compute and print:
   - `design_digest`: `sha256` of canonical JSON of `{design_review, planned_paths}` read from `Snapshot(plan_base)`.
   - `inputs_digest`: `sha256` of canonical JSON of active in-force laws and raw signed `DECISION:` lines in `docs/cascade/discovery-decisions.md` in the target snapshot.
   - `diff_digest`: `sha256` of canonical JSON of sorted non-excluded observed diff entries including `status`, `path`, `old_path`, base content `sha256` (at `diff_base`), and target content `sha256` (empty for deletions). Because `docs/cascade/05b-<slug>-execution-review.md` and generated receipts are excluded, editing only the execution review file never changes `diff_digest` (no digest cycle), while any post-review edit to code, tests, docs, laws, or decisions invalidates `diff_digest` or `inputs_digest`.
   - `impact_digest`: `sha256` of canonical JSON of `{version: 1, slice, base: diff_base, plan_base, design_digest, inputs_digest, diff_digest, rows}`.
   - Print header `DIFF_IMPACT  slice=<slug>  base=<diff_base>  design_digest=<64-hex>  inputs_digest=<64-hex>  diff_digest=<64-hex>  impact_digest=<64-hex>  required=<R>  hints=<H>  unknowns=<U>` followed by `ROW     <id>  confidence=<...>  rel=<...>  source=<...>  target=<...>  reason=<...>`.
4. **Separate execution review file and `review-exec` validation.** Add `bash tests/discovery.sh review-exec [--head | --edge]`:
   - Prospective applicability (`exec_due`): returns `n/a` when not on `EXECUTE 05b` (or on `--edge`, when not leaving `EXECUTE 05b <slug>` to accept; send-back `EXECUTE 05b <slug> -> GENERATE 05b <slug>` and cancellation return `n/a`), or when the `EXECUTE` opening commit predates discovery (`tests/discovery.sh` / `review-exec` absent) or has no design review + slice plan. Fails closed on shallow history hiding the opening commit or when `tests/discovery.sh` / `tests/lib/discovery.py` was removed after a due hop opened.
   - Rejects any diff touching the frozen spec (`docs/cascade/05b-<slug>.md`) or frozen oracle (`docs/cascade/05b-<slug>.oracle` or any file pinned inside it at `plan_base`), requiring send-back to `GENERATE`.
   - Reads `docs/cascade/05b-<slug>-execution-review.md` (must be a regular file inside the repo; tracked/staged on `--head`/`--edge`; allowed untracked in worktree mode while still rejecting symlinks), parses a single `## Execution law discovery` JSON fence (`<= 16 KiB`, unique keys), and requires exact keys:
     `version` (`1`), `slice` (`<slug>`), `phase` (`"execution"`), `base`, `design_digest`, `inputs_digest`, `diff_digest`, `impact_digest`, `examined`, `laws`, `interaction`, `verdict`, `reason`, `findings`, `dispositions`.
   - Verifies all five bindings (`base`, `design_digest`, `inputs_digest`, `diff_digest`, `impact_digest`), non-empty valid `examined` `path:line` evidence (rejecting symlinks), and unique in-force `laws`.
   - Verifies `verdict in ("clear", "covered", "conflict", "proposed", "send_back")`:
     - `conflict` requires non-empty `laws` and always blocks acceptance.
     - `send_back` always blocks acceptance while preserving any recorded `findings` and `dispositions` on disk/git for the subsequent `GENERATE` hop.
     - `covered` requires non-empty `laws` and empty `findings`; `clear` requires empty `findings`; `proposed` requires non-empty `findings`.
   - Validates every finding with the T143 finding schema and resolves it against `docs/cascade/discovery-decisions.md` via `resolve_occurrence`: an unresolved, reopened, redesign-pending, or broken-law `critical` finding blocks acceptance; a matching signed `DECISION:` (`decline` or passing `link_law`) resolves only that exact finding; an `advisory` finding remains visible in `bash tests/discovery.sh pending` without blocking acceptance. Extend `pending` and `compute_delta` to read committed `docs/cascade/05b-*-execution-review.md` files as well.
   - Validates `dispositions`: no unknown row IDs; every non-`hint` row must be answered with concrete non-placeholder `reason`:
     - `unknown` rows require `status == "scope_reviewed"`;
     - `planned-behavior` rows require `status in ("unchanged", "covered", "finding", "send_back")`;
     - all other `direct`/`dependency` rows require `status in ("covered", "finding", "unrelated", "send_back")`;
     - `status == "send_back"` blocks acceptance; `status == "finding"` requires matching `subject` in `findings`; `status == "covered"` on a `new-law-*` row requires citing that law in `laws`; `status == "unrelated"` is rejected on critical `new-pending-*` rows.
   - A valid unchanged implementation (dispositions `unchanged`/`covered`, `verdict: "clear"` or `"covered"`, `findings: []`) passes without requiring any new proposal.
5. **Gate wiring across manual, Stop, and automatic acceptance edges.**
   - `.githooks/pre-commit`: when the effective hop file changes in the staged index and `HEAD` is `EXECUTE 05b <slug>` moving to an accept edge (not `EXECUTE 05b <slug>` and not send-back `GENERATE 05b <slug>`), run `review-exec --edge` **before** `CASCADE_HUMAN=1` (failing closed with `missing reader` if `tests/lib/discovery.py` is absent). Keep in-hop iteration commits, cancellation (`GENERATE -> NONE`), and send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`) unblocked.
   - `.claude/hooks/stop_guard.py`: enforce `review-exec` on `EXECUTE 05b` accept edges (`STITCH NEEDED: accept execute`) for both manual and autopilot-signed runs (preventing autopilot continuation when red, while letting `DRIFT_GATE` and `hop_evidence_ok` block independently) and in `unfinished_step`. Fail closed if `tests/lib/discovery.py` is absent.
   - `tests/lib/autopilot.py`: on `EXECUTE 05b <slug> -> GENERATE <next>`, enforce `review-exec` against the pre-edge hop state (`gate_env`) after `loop.sh`, `switch.sh`, and `drift-block`, while keeping t130 autopilot send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`) completely unblocked.
   - Do not modify `tests/lib/affected.py`, `tests/lib/watchdog.py`, `.claude/hooks/seam.py`, `tests/inv/*`, or `install.sh`. Execution review files remain subject to `DRIFT_GATE` unless explicitly listed in the slice plan's `## In scope this execute`.
6. **Documentation.** Document `impact --diff`, `review-exec`, the separate execution review file schema, plan allowlisting, and send-back workflow in `USAGE.md`.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t145_discovery_execution.sh |
|---|---|
| AC1 | In an installed multi-module Gradle repo (`install.sh`), a retry slice with a clean design review adds a second debit inside an already planned file (`retry/src/retry.py`) while `tests/loop.sh` is green: `impact --diff` emits a `planned-behavior` row plus the four digests; a clean design alone cannot pass `review-exec`, `stop_guard.py`, `autopilot.py`, or manual/autopilot `pre-commit`; recording a new critical finding blocks acceptance across all three gates even with a green loop; `bash tests/discovery.sh pending` surfaces the execution finding; a matching signed T143 `DECISION:` unblocks only that exact finding (while an advisory finding stays visible in `pending` without blocking). |
| AC2 | Post-review code edit invalidates `diff_digest` and blocks `review-exec`, `stop_guard.py`, `autopilot.py`, and `pre-commit` (including staged-only index edits vs unstaged worktree edits); a review-only edit to `05b-<slug>-execution-review.md` leaves `diff_digest` and `impact_digest` unchanged (no digest cycle) and passes; editing a law or decision invalidates `inputs_digest`; a valid unchanged implementation passes manual (`EXECUTE -> NONE`) and automatic (`EXECUTE -> GENERATE next`) acceptance without a new proposal. |
| AC3 | Unexpected writes (`unexpected-write`), deletions (`path-deleted`), renames (`path-renamed`, tracing both old and new paths), and newly reached module dependencies / laws / accepted specs / regressions / pending proposals (`new-*`) are reported by `impact --diff` (without executing extracted commands) and require dispositions; omitting any required disposition or dismissing a critical `new-pending-*` row as `unrelated` blocks acceptance; answering them passes. |
| AC4 | `verdict: "send_back"` (or a `send_back` disposition) and any diff touching the frozen spec or frozen oracle block acceptance while send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`, both manual and t130 autopilot) remains unblocked and preserves `05b-<slug>-execution-review.md` evidence; after re-entering `EXECUTE`, `diff_base` (`slice_base`) still covers the slice's build while `design_digest` reflects the updated design at `hop_open`. |
| AC5 | Scope (`DRIFT_GATE: on` when an unlisted path or an unlisted execution review file changes), frozen oracle (`t89`), and `loop.sh` failures each still block independently even when the execution review itself is valid; pre-commit enforces `review-exec --edge` before `CASCADE_HUMAN=1`; deleting `tests/lib/discovery.py` or `tests/discovery.sh` on a due `EXECUTE 05b` hop fails closed across `stop_guard.py`, `autopilot.py`, and `pre-commit` while keeping cancellation and send-back unblocked. |
| AC6 | Non-Gradle repo emits `missing-map` (`scope_reviewed`) and completes cleanly; pre-split repo (hop state in `envelope.md`) passes manual/autopilot acceptance when flipping `CURRENT_HOP` without digest churn while law edits still invalidate `inputs_digest`; shallow repo hiding the opening commit fails closed; `tests/lib/affected.py`, `tests/lib/watchdog.py`, and `.claude/hooks/seam.py` are untouched; `USAGE.md` documents `impact --diff` and `review-exec`. |

## Exclusions

No offline historical recurrence report (`history`, T146), no nightly workflow job (T147), no
changes to `tests/lib/affected.py`, `tests/lib/watchdog.py`, `tests/inv/*`, `install.sh`, or
prompt-hook output (`D1` unchanged).
