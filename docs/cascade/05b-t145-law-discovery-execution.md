# Stage 05b — T145 law discovery execution review — SPEC

Story T145 ([brief](05b-briefs.md#L160), no separate PRD ID). Reconcile planned risks with the
final implementation at `EXECUTE` acceptance by binding a separate execution review file to the
frozen design review, law and decision inputs, and actual diff content across manual, staged, and
automatic acceptance edges. [Series](law-discovery-spec.md#t145) ·
[Plan](plans/05b-t145-law-discovery-execution.md).

## Before vs after

Today T142–T144 validate design-time law discovery and planned impact before `EXECUTE` opens, but
nothing compares the actual implementation diff (including same-file behavior changes, renames,
deletions, type/mode changes, unexpected writes, or newly reached dependencies) against the frozen
plan at `EXECUTE` acceptance.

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
  Gate -->|fresh & all dispositions + hunk evidence answered| Pass[Allow accept alongside loop/scope/oracle]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Forces a hunk-line-cited attestation for every changed planned file and reconciles unexpected writes, renames, deletions, type/mode changes, and newly reached dependencies even when `tests/loop.sh` passes and the original design review was clean. | Static diff reconciliation forces an explicit hunk-cited attestation rather than semantically executing arbitrary business logic; authors must author `docs/cascade/05b-<slug>-execution-review.md` and list it in the plan. |
| Excludes only the execution review file, generated edge receipts, pre-split hop-field-only envelope edits, and send-back GENERATE artifacts unchanged since `plan_base` from self-hashing, while keying regression/locked-decision rows by content hash so line shifts never churn `impact_digest`. | Every post-review code, mode, law, or decision edit requires re-running `impact --diff` and refreshing the execution review digests and dispositions. |
| Reuses T143 append-only decisions and preserves `send_back` evidence across manual, staged (`--edge`), and automatic (`autopilot`) acceptance gates without modifying `affected.py`, `watchdog.py`, or `seam.py` (D1). | Prospective rollout uses one opening-commit marker (`tests/discovery.sh` + `tests/lib/discovery.py` containing `review-exec`), leaving pre-T145 hops `n/a` while failing closed on omitted plans once T145 is installed. |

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
  "interaction": "T145 gates EXECUTE 05b acceptance across pre-commit (staged index), stop_guard.py (worktree, including stop_hook_active=True), and autopilot.py (pre-edge hop state), interacting with T130 autopilot send-back, T134 DRIFT_GATE, T89 frozen oracle, plugin-mode version skew, and legacy EXECUTE fixtures in tests/enforcement.sh and tests/ac/t81_autopilot_edge_envelope.sh.",
  "verdict": "clear",
  "reason": "D1 prompt budget is untouched because seam.py is not modified. Prospective exec_due checks one exact opening-commit marker (tests/discovery.sh and tests/lib/discovery.py containing review-exec) so pre-T145 repos and plugin-mode skew stay n/a while due hops fail closed even when a plan is omitted. Current-pack fixtures in tests/enforcement.sh and t81_autopilot_edge_envelope.sh are updated in scope without weakening assertions.",
  "findings": [],
  "impact": {
    "digest": "9426c6dcffca4ff4f499e1a547d4dc3806212bc32c88a0b4504f0a829ca22bea",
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
      "IMP-fbab12cf": {
        "status": "covered",
        "reason": "docs/cascade/regress.md:206 runs tests/ac/t144_discovery_impact.sh, whose historical hist-acc seed commit is updated in scope so every existing T144 assertion remains green."
      },
      "IMP-3ab4480f": {
        "status": "covered",
        "reason": "docs/cascade/regress.md:31 runs tests/ac/t81_autopilot_edge_envelope.sh, whose current-pack EXECUTE 05b fixture is updated in scope so every existing T81 assertion remains green."
      },
      "UNK-18a8d59b": {
        "status": "scope_reviewed",
        "reason": "The pack repo is non-Gradle; all planned paths (discovery.py, pre-commit, stop_guard.py, autopilot.py, tests/enforcement.sh, t81_autopilot_edge_envelope.sh, t144_discovery_impact.sh, USAGE.md, and T145's execution review) were reviewed manually."
      },
      "UNK-9e7a0cee": {
        "status": "scope_reviewed",
        "reason": "Only trailing advisory text-hint rows over historical slice docs were truncated; all direct accepted-spec, regression, and unknown rows are preserved and dispositioned."
      }
    }
  }
}
```

## Contract

1. **Diff impact command, bases, and exclusions.** Add `bash tests/discovery.sh impact --diff [--head | --edge]`.
   - Select the active `EXECUTE 05b <slug>` slice from:
     - default (worktree): working-tree hop state (honoring `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE` when passed by a pre-edge gate such as `autopilot.py`) and observed diff from `diff_base` to the working tree (`git diff --name-status -M -z <diff_base>` plus untracked non-ignored files `git ls-files --others --exclude-standard -z`);
     - `--head`: `HEAD` hop state (or `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE`) and observed diff from `diff_base` to `HEAD` (`git diff --name-status -M -z <diff_base> HEAD`);
     - `--edge`: pre-edge `HEAD` hop state (`EXECUTE 05b <slug>`) while verifying the staged index leaves `EXECUTE 05b <slug>` to accept (not equal to `before` and not send-back `GENERATE 05b <slug>`), and observed diff from `diff_base` to the staged git index (`git diff --cached --name-status -M -z <diff_base>`).
   - Resolve `plan_base = affected.hop_open(root)` (the commit opening the current `EXECUTE 05b <slug>` run, where the frozen design review, frozen plan, and frozen oracle live) and `diff_base = affected.slice_base(root)` (the commit opening the slice's build across any send-back chain) without modifying `tests/lib/affected.py`.
   - Fail closed on missing required inputs: no `HEAD`, missing `plan_base`/`diff_base`, shallow history hiding the opening commit (`incomplete shallow history`), missing `envelope.md`, unreadable/duplicate laws, or missing frozen design review or frozen plan at `plan_base`.
   - Exclude **only**:
     - the slice's own execution review file (`docs/cascade/05b-<slug>-execution-review.md`);
     - generated edge receipts (`docs/cascade/goal.md`, `docs/cascade/regress.md`, `docs/cascade/hop-state.md`, `docs/cascade/05b-briefs.md`, `docs/cascade/05b-briefs-archive.md`, and `.cascade/*`);
     - in pre-split repos (no `hop-state.md`), hop-field-only (`CURRENT_HOP`/`CURRENT_STAGE`/`CURRENT_SLICE`) edits in `docs/cascade/envelope.md`;
     - send-back `GENERATE` artifacts of this slice (`docs/cascade/05b-<slug>.md`, `docs/cascade/plans/05b-<slug>.md`, `docs/cascade/05b-<slug>.oracle`, `docs/cascade/05b-<slug>-critique.md`, `docs/cascade/05b-<slug>-candidates.md`, and files pinned inside `05b-<slug>.oracle` at `plan_base`) **only** when their mode and content match `plan_base` (unchanged during the current `EXECUTE` run).
2. **Observed vs planned reconciliation rows.** Read the frozen plan (`extract_planned_paths`) from `Snapshot(plan_base)`. To compute the frozen planned baseline independently of live disk edits during `EXECUTE`, if any tracked Gradle build file in `Snapshot(plan_base)` differs from disk, materialize `Snapshot(plan_base)` (copying ignored `local.properties` if present) into a temporary directory and run `affected.module_map` there so legitimate `build.gradle`/`gradlew` edits during `EXECUTE` preserve planned dependencies instead of falsely re-flagging them as `new-*`. Compare observed non-excluded diff entries against the frozen baseline:
   - `planned-behavior` (`direct`): emitted for every non-delete, non-rename status (`M`, `A`, `T`, `??`, including mode-only changes and symlink type changes `T`) on a path matching `planned_set`, forcing an explicit hunk-line-cited attestation inside already planned files.
   - `unexpected-write` (`direct`): emitted for every added, modified, type-changed `T`, copied, or untracked path outside `planned_set`.
   - `path-deleted` (`direct`): emitted for every deleted path (`D`), planned or unplanned.
   - `path-renamed` (`direct`): emitted for every renamed path (`R*`, `source=old_path`, `target=new_path`), tracing **both** old and new paths against modules, laws, specs, decisions, regressions, and pending proposals.
   - Newly reached interactions (`direct` / `dependency` with `rel` prefixed `new-`: `new-module-dependency`, `new-law-path`, `new-law-module`, `new-law-dependency`, `new-accepted-spec`, `new-locked-decision`, `new-discovery-decision`, `new-regression-command`, `new-regression-dependency`, `new-pending-proposal`, `new-pending-dependency`): emitted for any module, law, accepted spec, locked/discovery decision, regression command, or pending proposal reached by the observed changed paths (including newly owned module directories and Gradle dependency closure via `affected.module_map`) whose baseline key was not already present at `plan_base`. Key `new-regression-*` and `new-locked-decision` rows by normalized content hash (`source=docs/cascade/regress.md`, `target=regress:<12-hex>`; `source=docs/cascade/envelope.md`, `target=locked:<12-hex>`) so inserting or shifting lines in `regress.md` or `envelope.md` never churns row IDs or `impact_digest`. Never execute commands extracted from docs, regressions, findings, or linked laws during `impact --diff`.
   - Emit explicit `unknown` rows for `missing-map` (non-Gradle, failing Gradle map, or snapshot/worktree Gradle build-file mismatch on `--head`/`--edge`), `unmapped-path` (observed non-doc path owning no Gradle module), and `truncated` (when rows exceed 100, dropping trailing hints first).
   - Emit deterministic stable row IDs, sorted by `(confidence_rank, rel, target, source, id)`.
3. **Four cycle-free cryptographic digests.** Compute and print:
   - `design_digest`: `sha256` of canonical JSON of `{design_review, planned_paths}` read from `Snapshot(plan_base)`.
   - `inputs_digest`: `sha256` of canonical JSON of active in-force laws and raw signed `DECISION:` lines in `docs/cascade/discovery-decisions.md` in the target snapshot.
   - `diff_digest`: `sha256` of canonical JSON of sorted non-excluded observed diff entries including `status`, `path`, `old_path`, `base_mode`, `target_mode`, `base_sha256` (at `diff_base`), and `target_sha256` (empty for deletions). Hashing both modes and content catches mode-only edits (`chmod`) and type changes (`T`), while excluding `05b-<slug>-execution-review.md` and generated receipts prevents digest cycles on review-only edits.
   - `impact_digest`: `sha256` of canonical JSON of `{version: 1, slice, base: diff_base, plan_base, design_digest, inputs_digest, diff_digest, rows}`.
   - Print header `DIFF_IMPACT  slice=<slug>  base=<diff_base>  design_digest=<64-hex>  inputs_digest=<64-hex>  diff_digest=<64-hex>  impact_digest=<64-hex>  required=<R>  hints=<H>  unknowns=<U>` followed by `ROW     <id>  confidence=<...>  rel=<...>  source=<...>  target=<...>  reason=<...>`.
4. **Separate execution review file, prospective marker, and `review-exec` validation.** Add `bash tests/discovery.sh review-exec [--head | --edge]`:
   - **Single prospective marker (`exec_due`):** returns `n/a` when not on `EXECUTE 05b` with a non-empty slice slug (or on `--edge`, when not leaving `EXECUTE 05b <slug>` to accept; send-back `EXECUTE 05b <slug> -> GENERATE 05b <slug>` and cancellation `GENERATE -> NONE` return `n/a`). On `EXECUTE 05b <slug>`, `exec_due` is `True` iff the opening commit `Snapshot(plan_base)` contains **both** `tests/discovery.sh` and `tests/lib/discovery.py` with `"review-exec"` in `tests/lib/discovery.py`, **or** `docs/cascade/05b-<slug>-execution-review.md` already exists in the target snapshot (opt-in dogfooding for T145's own hop, whose opening commit still carries T144's `discovery.py`). Once due, missing plan (`## In scope this execute`), missing spec, missing `tests/discovery.sh`/`tests/lib/discovery.py`, or shallow history hiding the opening commit all **fail closed**.
   - **Frozen-artifact tamper check (compared against `plan_base`):** reject any post-`plan_base` change to `docs/cascade/05b-<slug>.md`, `docs/cascade/05b-<slug>.oracle`, or any file pinned inside `docs/cascade/05b-<slug>.oracle` at `plan_base` (`frozen spec or oracle changed during EXECUTE — send back to GENERATE`).
   - Reads `docs/cascade/05b-<slug>-execution-review.md` (regular file inside repo; tracked/staged on `--head`/`--edge`; allowed untracked in worktree mode while rejecting symlinks), parses a single `## Execution law discovery` JSON fence (`<= 16 KiB`, unique keys), and requires exact keys:
     `version` (`1`), `slice` (`<slug>`), `phase` (`"execution"`), `base`, `design_digest`, `inputs_digest`, `diff_digest`, `impact_digest`, `examined`, `laws`, `interaction`, `verdict`, `reason`, `findings`, `dispositions`.
   - Verifies all five bindings (`base`, `design_digest`, `inputs_digest`, `diff_digest`, `impact_digest`), non-empty valid `examined` `path:line` evidence (rejecting symlinks), and unique in-force `laws`.
   - Verifies `verdict in ("clear", "covered", "conflict", "proposed", "send_back")`:
     - `conflict` requires non-empty `laws` and always blocks acceptance.
     - `send_back` always blocks acceptance while preserving any recorded `findings` and `dispositions` on disk/git for the subsequent `GENERATE` hop.
     - `covered` requires non-empty `laws` and empty `findings`; `clear` requires empty `findings`; `proposed` requires non-empty `findings`.
   - Validates every finding with the T143 finding schema and resolves it against `docs/cascade/discovery-decisions.md` via `resolve_occurrence`: an unresolved, reopened, redesign-pending, or broken-law `critical` finding blocks acceptance; a matching signed `DECISION:` (`decline` or passing `link_law`) resolves only that exact finding; an `advisory` finding remains visible in `bash tests/discovery.sh pending` without blocking acceptance. Extend `pending` and `compute_delta` to read committed `docs/cascade/05b-*-execution-review.md` files as well.
   - Validates `dispositions`: no unknown row IDs; every non-`hint` row must be answered with concrete non-placeholder `reason`:
     - `unknown` rows require `status == "scope_reviewed"`;
     - `planned-behavior` rows require `status in ("unchanged", "covered", "finding", "send_back")` **and** a non-empty `"evidence"` list of valid regular-file `path:line` refs where at least one ref points to a changed/added hunk line in that planned file's diff (`git diff -U0 <diff_base> -- <path>`, or any valid line in the file when newly added/untracked/mode-only/pure-deletion); a symlink (`T`) cannot provide valid regular-file evidence and fails closed;
     - all other `direct`/`dependency` rows require `status in ("covered", "finding", "unrelated", "send_back")`;
     - `status == "send_back"` blocks acceptance; `status == "finding"` requires matching `subject` in `findings`; `status == "covered"` on a `new-law-*` row requires citing that law in `laws`; `status == "unrelated"` is rejected on critical `new-pending-*` rows.
   - A valid unchanged implementation (hunk-cited `unchanged`/`covered`, `verdict: "clear"` or `"covered"`, `findings: []`) passes without requiring any new proposal.
5. **Gate wiring, plugin-mode skew safety, and abandon/recovery paths.**
   - **Abandon vs accept semantics:** `EXECUTE 05b <slug> -> NONE` is always the manual accept edge and is gated by `review-exec --edge`. Cancellation is `GENERATE -> NONE` (always unblocked). To abandon a blocked `EXECUTE` hop (e.g. `conflict` or `send_back`), use the two-step recovery path: send back `EXECUTE 05b <slug> -> GENERATE 05b <slug>` (always unblocked, preserving execution review evidence), revert/discard the slice's build, then cancel `GENERATE 05b <slug> -> NONE`.
   - **Missing-reader check without importing `discovery.py` (plugin-mode skew safe):** When `tests/lib/discovery.py` is absent on disk, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`, and `tests/lib/autopilot.py` inspect the `EXECUTE 05b <slug>` opening commit via `git` (`git log --first-parent` + `git show <open>:tests/lib/discovery.py` & `git cat-file -e <open>:tests/discovery.sh`): if the opening commit had T145 (`review-exec` in `discovery.py` and `tests/discovery.sh` present), fail closed (`FAIL discovery missing reader — fix: restore the installed pack`); if the opening commit predates T145, return `n/a` silently.
   - `.githooks/pre-commit`: when the effective hop file changes in the staged index and `HEAD` is `EXECUTE 05b <slug>` moving to an accept edge (not `EXECUTE 05b <slug>` and not send-back `GENERATE 05b <slug>`), run `review-exec --edge` **before** `CASCADE_HUMAN=1`. Keep in-hop iteration commits, cancellation (`GENERATE -> NONE`), pre-T145 hops, and send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`) unblocked.
   - `.claude/hooks/stop_guard.py`: enforce `review-exec` on `EXECUTE 05b` accept edges (`STITCH NEEDED: accept execute`) right after `drift_block_check` and **before** `continue_autopilot` on **every** stop (both `stop_hook_active=False` nudging the agent and `stop_hook_active=True` reporting to `systemMessage` without continuing autopilot, matching `DRIFT_GATE`), and in `unfinished_step` (after `hop_evidence_ok` and `switch_gate_red`).
   - `tests/lib/autopilot.py`: on `EXECUTE 05b <slug> -> GENERATE <next>`, enforce `review-exec` against the pre-edge hop state (`gate_env`) after `loop.sh`, `switch.sh`, and `drift-block`, while keeping t130 autopilot send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`) unblocked.
   - Update current-pack `EXECUTE 05b` fixtures in `tests/enforcement.sh` and `tests/ac/t81_autopilot_edge_envelope.sh` cleanly without weakening any existing assertion. Do not modify `tests/lib/affected.py`, `tests/lib/watchdog.py`, `.claude/hooks/seam.py`, `tests/inv/*`, or `install.sh`. Execution review files remain subject to `DRIFT_GATE` unless explicitly listed in the slice plan's `## In scope this execute`.
6. **Documentation.** Document `impact --diff`, `review-exec`, the separate execution review file schema, plan allowlisting, and the two-step abandon/send-back workflow in `USAGE.md`.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t145_discovery_execution.sh |
|---|---|
| AC1 | In an installed multi-module Gradle repo (`install.sh`), a retry slice with a clean design review adds a second debit inside an already planned file (`retry/src/retry.py`) while `tests/loop.sh` is green: `impact --diff` emits `planned-behavior` plus the four digests; a clean design alone cannot pass `review-exec`, `stop_guard.py` (both `stop_hook_active=False` and `stop_hook_active=True`), `autopilot.py`, or manual/autopilot `pre-commit`; a `planned-behavior` `unchanged` disposition omitting `evidence` or citing an unchanged line fails closed; recording a critical finding blocks acceptance across all gates even with a green loop; `pending` surfaces the execution finding; a matching signed T143 `DECISION:` unblocks only that exact finding while an advisory finding stays visible without blocking; `review-exec` returns `n/a` on `GENERATE 05b` and `EXECUTE 06`. |
| AC2 | Post-review code edit and post-review mode-only edit (`chmod +x`) invalidate `diff_digest` and block `review-exec`, `stop_guard.py`, `autopilot.py`, and `pre-commit` (including staged-only index edits vs unstaged worktree edits); replacing a planned file with a symlink (`T`) emits a required row and fails closed; a review-only edit to `05b-<slug>-execution-review.md` and inserting unrelated lines in `docs/cascade/regress.md` or `docs/cascade/envelope.md` leave `diff_digest` and `impact_digest` unchanged (no digest cycle / no line-shift churn); editing a law or decision invalidates `inputs_digest`; a valid unchanged implementation passes manual (`EXECUTE -> NONE`) and automatic (`EXECUTE -> GENERATE next`) acceptance without a new proposal. |
| AC3 | Unexpected writes (`unexpected-write`), deletions (`path-deleted`), renames (`path-renamed`, tracing both old and new paths), `gradlew` build edits adding a new dependency edge (`:retry -> :billing`) without falsely re-flagging already-planned `:ledger`/`D7`, and newly reached dependencies / laws / accepted specs / content-hashed locked decisions & regressions / pending proposals (`new-*`) are reported by `impact --diff` (without executing extracted commands) and require dispositions; omitting any required disposition, using placeholder reasons, dismissing a critical `new-pending-*` row as `unrelated`, omitting law citations, or supplying unknown keys all block acceptance; answering them passes. |
| AC4 | `verdict: "send_back"` (or a `send_back` disposition) and any post-`plan_base` diff touching the frozen spec or frozen oracle block acceptance while send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`, both manual and t130 autopilot) remains unblocked and preserves `05b-<slug>-execution-review.md` evidence; legitimate send-back `GENERATE` updates to the spec, plan, and pinned oracle pass cleanly after re-entering `EXECUTE` while `diff_base` (`slice_base`) still covers the slice's build and `design_digest` reflects the updated `hop_open` design. |
| AC5 | Scope (`DRIFT_GATE: on` when an unlisted execution review file changes), frozen oracle (`t89`), and `loop.sh` failures each still block independently even when the execution review is valid; omitting the slice plan on a due T145 hop fails closed instead of returning `n/a`; pre-commit enforces `review-exec --edge` before `CASCADE_HUMAN=1`; deleting `tests/lib/discovery.py` or `tests/discovery.sh` on a due `EXECUTE 05b` hop fails closed across `stop_guard.py`, `autopilot.py`, and `pre-commit` while keeping cancellation (`GENERATE -> NONE`) and send-back (`EXECUTE X -> GENERATE X`) unblocked; a pre-T145 hop (including plugin-mode skew with no `discovery.py` at opening) stays `n/a` across all three gates. |
| AC6 | Non-Gradle repo emits `missing-map` (`scope_reviewed`) and completes cleanly; pre-split repo (hop state in `envelope.md`) passes manual acceptance when flipping `CURRENT_HOP` without digest churn while law edits still invalidate `inputs_digest`; shallow clone hiding the opening commit fails closed; `tests/lib/affected.py`, `tests/lib/watchdog.py`, and `.claude/hooks/seam.py` are untouched; `USAGE.md` documents `impact --diff` and `review-exec`. |

## Send-back 1

| Survivor | Killing check in `tests/ac/t145_discovery_execution.sh` |
|---|---|
| `02c25b60` | AC5g opens an `EXECUTE 05b` hop under T144 (`discovery.py` without `review-exec`), upgrades to T145's `discovery.py`, and asserts `review-exec` returns `n/a (opened before execution discovery)`. |
| `04a08f97` | AC3 asserts specifically `rel=new-regression-command` (direct path match) rather than accepting a downgraded `new-regression-dependency`. |
| `07b2f1b1` | AC1 tests an execution review with `version: 2` and asserts `review-exec` fails naming `version`. |
| `09fdc7b5` | AC1 tests a `planned-behavior` disposition with `evidence: []` (empty list) and asserts `review-exec` fails naming `evidence`. |
| `0b35afff` | AC1 invokes `bash tests/discovery.sh bogus-cmd` and asserts exit 1 with `usage:`. |
| `0bde0f14` | AC1 tests an execution finding with invalid line `retry/src/retry.py:0` and asserts `review-exec` fails naming `evidence`. |
| `10d70f0d` | AC3 adds a locked decision referencing `retry/src/rename_me.py` and asserts `impact --diff` emits both `new-locked-decision` rows (proving the old rename source path is traced). |

## Exclusions

No offline historical recurrence report (`history`, T146), no nightly workflow job (T147), no
changes to `tests/lib/affected.py`, `tests/lib/watchdog.py`, `tests/inv/*`, `install.sh`, or
prompt-hook output (`D1` unchanged).
