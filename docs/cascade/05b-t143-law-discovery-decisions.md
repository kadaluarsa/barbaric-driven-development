# Stage 05b — T143 law discovery decisions — SPEC

Story T143 ([brief](05b-briefs.md#L157), no separate PRD ID). After T142 blocks critical design
findings, the human needs a durable, human-signed decision record that resolves exact proposals
without auto-assigning D-numbers, waiving laws, or losing history when `/barbar init` reruns.
[Series](law-discovery-spec.md#t143) · [Plan](plans/05b-t143-law-discovery-decisions.md).

## Before vs after

Today T142 blocks every critical finding unconditionally and offers no durable proposal projection
or human decision log; `proposals.md` is overwritten whenever `/barbar init` runs.

```mermaid
flowchart LR
  Specs[Committed 05b reviews] --> Review[discovery.sh review]
  Review -->|critical finding| Block[Always blocked until removed]
  Review -->|advisory finding| Pass[Passes, no projection]
  Init[/barbar init] -->|overwrites| Props[proposals.md]
```

After T143, committed reviews and a separate human-owned append-only decision file project pending
proposals by subject and property, binding each decision to a canonical finding digest across git,
Claude, Codex and CI.

```mermaid
flowchart LR
  Specs[Committed 05b reviews] --> Pending[discovery.sh pending]
  Decisions[discovery-decisions.md EDIT log] --> Pending
  Decisions --> Review[discovery.sh review / --head / --edge]
  Specs --> Review
  Decisions --> Verify[discovery.sh verify --staged / --base]
  Verify --> Git[pre-commit and CI]
  Decisions --> Hooks[hop_guard and sign.sh]
  Init[/barbar init] -->|overwrites only| Props[proposals.md]
  Review -->|matching link_law GREEN or scoped decline| Pass[Unblocks only matched candidate]
  Review -->|conflict, redesign, stale, mismatched or failed law| Block[Blocks with delta and fix]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Human decisions survive repeated `/barbar init` runs and stay append-only across git, hooks, merges and CI. | Each material change to a finding or applicable law requires a new signed decision record. |
| Duplicate proposals across slices collapse into one pending group while preserving every source slice. | Scoped decisions bind one slice digest at a time, so a second slice must be resolved explicitly. |
| Linked laws run against the reviewed snapshot (worktree, HEAD or index) so unstaged fixes cannot pass a staged RED law. | Materializing a snapshot and running a linked law's commands adds bounded test time (60s cap per command) when `link_law` is used. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t143-law-discovery-decisions",
  "phase": "design",
  "examined": [".githooks/pre-commit:244", ".claude/hooks/hop_guard.py:512", "tests/lib/edit_tags.py:21", "docs/cascade/laws/context.md:6"],
  "laws": ["D1"],
  "interaction": "An agent appends a forged decision line or rewrites an earlier decision in discovery-decisions.md, or reruns /barbar init expecting to clear prior decisions.",
  "verdict": "clear",
  "reason": "D1 prompt budget holds because seam.py is untouched. Protecting discovery-decisions.md is this slice's own acceptance contract extending the existing shard/signature guards in pre-commit, hop_guard, edit_tags, sign.sh and CI verify, separate from proposals.md.",
  "findings": []
}
```

## Contract

1. **Decision store and human ownership.** Store durable decisions in `docs/cascade/discovery-decisions.md`,
   separate from `docs/cascade/proposals.md`. Every decision is a single line
   `DECISION: <json>` inside an `<EDIT>...</EDIT>` block. Reject any `DECISION:` line outside
   `<EDIT>` (`unsigned DECISION outside <EDIT>`), any non-blank non-decision line inside `<EDIT>`
   (`unexpected text inside <EDIT>`), malformed JSON, duplicate JSON keys (`duplicate JSON key`),
   duplicate decision `id`, unknown or missing fields (`missing or unknown fields`), placeholder
   strings (`TODO`, `TBD`, `N/A`, `UNKNOWN`, `{{...}}`), non-integer or boolean `version`
   (`invalid version`, must be `1`), non-64-hex `digest` (`invalid digest`), invalid ISO
   `YYYY-MM-DD` `date` (`invalid date`), unknown `action` (`invalid action`), or invalid `supersedes`
   reference. Required keys:
   `version`, `id`, `group`, `digest`, `scope`, `action`, `law`, `reason`, `date`, `supersedes`.
   `supersedes` is `""` for a normal record, or the `id` of an earlier record in the same file
   (never itself, a missing/later `id`, or an `id` already superseded by another record) so a human
   can append a signed correction without rewriting prior records.
   Reuse human ownership in `tests/lib/laws.py` (`PROTECTED` matches `DECISION:`),
   `tests/lib/edit_tags.py` (`SIGNATURE` includes `docs/cascade/discovery-decisions.md`),
   `tests/sign.sh`, `.githooks/pre-commit`, and `.claude/hooks/hop_guard.py` (Claude `Write`/`Edit`
   asks to sign pure appends and denies any rewrite, deletion or reorder of prior `DECISION:` lines;
   Codex `apply_patch` denies).
2. **Append-only verification across git, merges and CI.** Add
   `bash tests/discovery.sh verify [--staged | --base <rev>]`.
   Preserve prior decisions as an order-preserving subsequence: every `DECISION:` line in the base
   snapshot must still appear verbatim in the same relative order in the target snapshot. That
   blocks rewrites, deletions and reorders while allowing two branches that each appended decisions
   to merge cleanly without deadlock.
   With `--staged`, compare `HEAD` to the git index: if `docs/cascade/discovery-decisions.md` existed
   at `HEAD`, it must remain a regular file in the index (rejecting deletion, rename or symlink
   replacement) and `HEAD`'s `DECISION:` lines must be a subsequence of the staged `DECISION:` lines;
   also validate all staged decisions. Call `verify --staged` in `.githooks/pre-commit` whenever
   `docs/cascade/discovery-decisions.md` changes in the index (using `--no-renames`), before
   `CASCADE_HUMAN=1`, failing closed if the reader is missing.
   With `--base <rev>` (ignoring empty or all-zero initial push SHA), prove the same regular-file
   and subsequence preservation from `<rev>` to `HEAD` plus `HEAD` schema validity; fail closed if
   a non-empty non-zero `<rev>` cannot be resolved. Run `verify --base` as an uncommented step in
   the `eval` job of `.github/workflows/control-line.yml`.
3. **Grouping and canonical finding digest.** Group findings by normalized `(subject, property)` into
   a deterministic group key `<subject-slug>:<12-hex>`. Compute each finding occurrence's canonical
   64-hex SHA-256 `digest` from canonical JSON containing: `version` (`1`), `scope` (slice slug),
   normalized `subject`, `property`, `severity`, `sequence`, `impact`, `interaction`, `check`,
   `twin`, each `evidence` item's `{ref, line, file_sha256}` from the reviewed snapshot, and
   `laws` — the sorted list of applicable in-force laws (`{id, law, check, breaks}`): every active
   law cited in `review.laws`, every active law with an empty `path:`, and every active law whose
   `path:` matches any file in `review.examined` or `finding.evidence`. Never assign a `D#` number
   automatically.
4. **Decision actions and resolution rules.** Only active (un-superseded) decisions resolve findings.
   Allowed `action` values:
   - `link_law`: requires `law` matching `^D[0-9]+$`. Resolves the exact matched occurrence only if
     the law is active in the snapshot, its `check:` exits `0`, and every `break:` red twin exits
     non-zero (GREEN; RED, THEATER or UNPROVEN fails). Run `check:` and `break:` with a 60s
     per-command timeout (clean env without `GIT_*`, stdin `/dev/null`): in the working tree for
     `review`, and in a temporary checkout materialized from `snap` (regular tracked files with
     executable bits) for `review --head`, `review --edge`, and `pending` so unstaged working-tree
     fixes cannot pass a staged or committed RED law. Promotion of a law stays a separate human
     signing action through `envelope.md` or `docs/cascade/laws/*.md`.
   - `redesign`: requires `law == ""` (`law must be empty`). Keeps the edge blocked for critical
     findings and keeps the occurrence pending (`status=redesign`) until a revised review removes
     or changes the finding (or a later signed decision explicitly supersedes the `redesign` record).
   - `decline`: requires `law == ""` (`law must be empty`) and concrete `reason` and `scope`.
     Resolves only the exact matched `(scope, group, digest)` candidate. It cannot waive a
     `conflict` verdict, a signed law (introducing an applicable law changes the digest), or a
     failed test.
   Reject ambiguous active decisions (more than one un-superseded decision with the same
   `(scope, group, digest)`) and mismatched active decisions (an un-superseded decision whose
   `digest` matches a finding or another active decision with a different `(scope, group)`).
5. **Projection and reopening (`pending` and `review`).** Add `bash tests/discovery.sh pending` reading
   committed `HEAD` reviews (`docs/cascade/05b-*.md` containing `## Law discovery` outside fences)
   and committed `HEAD` decisions. If an old committed review's cited evidence file was later
   deleted or shortened at `HEAD`, `pending` records `{"ref": ref, "missing": true}` in the
   evidence payload instead of crashing other groups, so stale historical references surface as
   pending/reopened without breaking projection. Group findings by `group`, preserving every
   originating slice in `sources=<csv>` and emitting each occurrence's `slice`, `severity`,
   `status`, `digest` (and `delta=<csv>` / `decision=<id>` when applicable), followed by
   `PENDING <count>`. Advisory findings remain pending until answered, while `review` allows
   advisory-only reviews to pass.
   When a finding has no matching active decision for its current `digest` but a prior active
   decision exists for `(scope, group)`, mark it `reopened` and compute the changed field names
   (`delta`) by comparing against the historical snapshot matching that decision's digest (or
   `digest` if none exists in history). Extend `review`, `review --head` and `review --edge` to
   read decisions from the same snapshot (failing if an untracked `docs/cascade/discovery-decisions.md`
   exists on disk in worktree mode) and enforce all resolution, ambiguity, mismatch, reopen and
   conflict rules.
   Document `/barbar init` leaving `docs/cascade/discovery-decisions.md` untouched in both
   `commands/barbar.md` and `.claude/commands/barbar.md` (byte-identical) and document T143 in
   `USAGE.md`.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t143_discovery_decisions.sh |
|---|---|
| AC1 | Replaying the debit scenario in two committed slices shows one pending group with both originating slices and no auto-assigned D-number; advisory-only reviews pass `review` while staying visible in `pending`; a legacy `05b-*.md` without `## Law discovery` and a deleted/shortened historical evidence file degrade cleanly in `pending` without crashing other groups. |
| AC2 | Unsigned appends, decisions outside `<EDIT>`, stray text inside `<EDIT>`, duplicate JSON keys, missing/unknown fields, non-hex digest, invalid date/version/action/law/reason, invalid `supersedes`, ambiguous/mismatched active decisions, and Codex/Claude bypass attempts are blocked by `hop_guard.py`, `.githooks/pre-commit`, and `discovery.sh`; `tests/sign.sh` signs valid appends and `supersedes` enables a signed correction. |
| AC3 | Deletion, rewrite, reorder, rename (`git mv`) and symlink replacement of `docs/cascade/discovery-decisions.md` are blocked by `hop_guard.py` (both `Write` and `Edit`), `.githooks/pre-commit` (`verify --staged`) and CI `verify --base`; parallel branches appending decisions merge cleanly without deadlock; `.github/workflows/control-line.yml` has an active uncommented `eval` step running `verify --base`. |
| AC4 | A signed scoped `decline` unblocks only its matching slice candidate (leaving a duplicate slice blocked and pending); `redesign` keeps the edge blocked and pending until a revised review removes the finding (or a signed `supersedes` replaces it). |
| AC5 | A signed `link_law` resolves its matching critical finding when the law is active and GREEN, fails when missing, RED or THEATER, and executes against the reviewed snapshot on `--edge`/`--head` so an unstaged fix cannot pass a staged RED law. |
| AC6 | Altering the failure path (`sequence`, including across a malformed intermediate draft commit), altering cited evidence file content, raising severity (`advisory` to `critical`), or introducing an applicable/contradictory signed law invalidates the old decision, reopens the finding with a delta, and blocks the edge; an unrelated `path:` law leaves the decision valid; a `conflict` verdict still blocks even when a signed `decline` matches the finding. |
| AC7 | `commands/barbar.md` and `.claude/commands/barbar.md` are byte-identical and document that `/barbar init` writes only `proposals.md` and preserves `discovery-decisions.md`; overwriting `proposals.md` preserves decision history and `pending`/`review`/`verify` verdicts; T142 (`tests/ac/t142_discovery.sh`) stays green. |

## Send-back 1

| Survivor | Killing check in `tests/ac/t143_discovery_decisions.sh` |
|---|---|
| `00bed8eb` | AC6 commits an intermediate malformed `## Law discovery` draft on `retry-a` before altering `sequence`, so skipping `ValueError` in `compute_delta` is required to report `sequence` without `UnboundLocalError`. |
| `046c7612` | AC1 commits a pre-T142 `docs/cascade/05b-legacy-plain.md` with no `## Law discovery` section, so `pending` must skip `row is None` rather than indexing `row["findings"]`. |
| `0a9dfcaf` | AC6 adds a signed law `D8` scoped to `path: unrelated.txt` and asserts `retry-a`'s signed decline remains valid, killing `drop-not` on `not entries` in `applicable_laws`. |

## Exclusions

No planned impact mapping (`--plan`), execution diff reconciliation (`--diff`), historical
recurrence report (`history`), nightly job, automatic law signing, or prompt-hook payload changes
(D1 unchanged).
