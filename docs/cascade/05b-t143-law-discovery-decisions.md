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
| Human decisions survive repeated `/barbar init` runs and stay append-only across git, hooks and CI. | Each material change to a finding or applicable law requires a new signed decision record. |
| Duplicate proposals across slices collapse into one pending group while preserving every source slice. | Scoped decisions bind one slice digest at a time, so a second slice must be resolved explicitly. |
| Linked laws are verified live (validator passes, red twins fail) so broken or theater laws never clear an edge. | Running a linked law's commands adds its test time to `review` and `pending` when `link_law` is used. |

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
  "reason": "Decisions live in a dedicated human-owned signature file guarded by pre-commit, hop_guard, sign.sh and CI verify, separate from proposals.md. D1 prompt budget is unaffected because no decision text enters seam.py.",
  "findings": []
}
```

## Contract

1. **Decision store and human ownership.** Store durable decisions in `docs/cascade/discovery-decisions.md`,
   separate from `docs/cascade/proposals.md`. Every decision is a single line
   `DECISION: <json>` inside an `<EDIT>...</EDIT>` block. Reject any `DECISION:` line outside
   `<EDIT>`, any non-blank non-decision line inside `<EDIT>`, malformed JSON, duplicate JSON keys,
   duplicate decision `id`, unknown or missing fields, placeholder strings (`TODO`, `TBD`, `N/A`,
   `UNKNOWN`, `{{...}}`), non-integer or boolean `version` (must be `1`), non-64-hex `digest`,
   invalid ISO `YYYY-MM-DD` `date`, or unknown `action`. Required keys:
   `version`, `id`, `group`, `digest`, `scope`, `action`, `law`, `reason`, `date`.
   Reuse human ownership in `tests/lib/laws.py` (`PROTECTED` matches `DECISION:`),
   `tests/lib/edit_tags.py` (`SIGNATURE` includes `docs/cascade/discovery-decisions.md`),
   `tests/sign.sh`, `.githooks/pre-commit`, and `.claude/hooks/hop_guard.py` (Claude `Write`/`Edit`
   asks to sign appends and denies rewrites/deletions; Codex `apply_patch` denies).
2. **Append-only verification across git and CI.** Add `bash tests/discovery.sh verify [--staged | --base <rev>]`.
   With `--staged`, compare `HEAD` to the git index: if `docs/cascade/discovery-decisions.md` existed
   at `HEAD`, it must remain a regular file in the index (rejecting deletion, rename or symlink
   replacement) and `HEAD`'s `DECISION:` lines must appear verbatim in order as a prefix of the
   staged `DECISION:` lines; also validate all staged decisions. Call `verify --staged` in
   `.githooks/pre-commit` whenever `docs/cascade/discovery-decisions.md` changes in the index (using
   `--no-renames`), before `CASCADE_HUMAN=1`, failing closed if the reader is missing.
   With `--base <rev>` (ignoring empty or all-zero initial push SHA), prove the same regular-file
   and prefix preservation from `<rev>` to `HEAD` plus `HEAD` schema validity; fail closed if a
   non-empty non-zero `<rev>` cannot be resolved. Run `verify --base` in `.github/workflows/control-line.yml`.
3. **Grouping and canonical finding digest.** Group findings by normalized `(subject, property)` into
   a deterministic group key `<subject-slug>:<12-hex>`. Compute each finding occurrence's canonical
   64-hex SHA-256 `digest` from canonical JSON containing: `version` (`1`), `scope` (slice slug),
   normalized `subject`, `property`, `severity`, `sequence`, `impact`, `interaction`, `check`,
   `twin`, each `evidence` item's `{ref, line, file_sha256}` from the reviewed snapshot, and
   `laws` — the sorted list of applicable in-force laws (`{id, law, check, breaks}`): every active
   law cited in `review.laws`, every active law with an empty `path:`, and every active law whose
   `path:` matches any file in `review.examined` or `finding.evidence`. Never assign a `D#` number
   automatically.
4. **Decision actions and resolution rules.** Allowed `action` values:
   - `link_law`: requires `law` matching `^D[0-9]+$`. Resolves the exact matched occurrence only if
     the law is active in the snapshot, its `check:` exits `0`, and every `break:` red twin exits
     non-zero (GREEN; RED, THEATER or UNPROVEN fails). Promotion of a law stays a separate human
     signing action through `envelope.md` or `docs/cascade/laws/*.md`.
   - `redesign`: requires `law == ""`. Keeps the edge blocked for critical findings and keeps the
     occurrence pending (`status=redesign`) until a revised review removes or changes the finding.
   - `decline`: requires `law == ""` and concrete `reason` and `scope`. Resolves only the exact
     matched `(scope, group, digest)` candidate. It cannot waive a `conflict` verdict, a signed law
     (introducing an applicable law changes the digest), or a failed test.
   Reject ambiguous decisions (more than one decision with the same `(scope, group, digest)`) and
   mismatched decisions (a decision whose `digest` matches a finding but whose `scope` or `group`
   differs, or two decisions sharing a `digest` with different `(scope, group)`).
5. **Projection and reopening (`pending` and `review`).** Add `bash tests/discovery.sh pending` reading
   committed `HEAD` reviews (`docs/cascade/05b-*.md` containing `## Law discovery` outside fences)
   and committed `HEAD` decisions. Group findings by `group`, preserving every originating slice in
   `sources=<csv>` and emitting each occurrence's `slice`, `severity`, `status`, `digest` (and
   `delta=<csv>` / `decision=<id>` when applicable), followed by `PENDING <count>`. Advisory
   findings remain pending until answered, while `review` allows advisory-only reviews to pass.
   When a finding has no matching decision for its current `digest` but a prior decision exists for
   `(scope, group)`, mark it `reopened` and compute the changed field names (`delta`) by comparing
   against the historical snapshot matching that decision's digest (or `digest` if none exists in
   history). Extend `review`, `review --head` and `review --edge` to read decisions from the same
   snapshot (failing if an untracked `docs/cascade/discovery-decisions.md` exists on disk in
   worktree mode) and enforce all resolution, ambiguity, mismatch, reopen and conflict rules.
   Document `/barbar init` leaving `docs/cascade/discovery-decisions.md` untouched in both
   `commands/barbar.md` and `.claude/commands/barbar.md` (byte-identical) and document T143 in
   `USAGE.md`.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t143_discovery_decisions.sh |
|---|---|
| AC1 | Replaying the debit scenario in two committed slices shows one pending group with both originating slices and no auto-assigned D-number; advisory-only reviews pass `review` while staying visible in `pending`. |
| AC2 | Unsigned appends, decisions outside `<EDIT>`, malformed/ambiguous/mismatched decisions, and Codex/Claude bypass attempts are blocked by `hop_guard.py`, `.githooks/pre-commit`, and `discovery.sh`; `tests/sign.sh` signs valid appends. |
| AC3 | Deletion, rewrite, reorder, rename (`git mv`) and symlink replacement of `docs/cascade/discovery-decisions.md` are blocked by `hop_guard.py`, `.githooks/pre-commit` (`verify --staged`) and CI `verify --base`; `.github/workflows/control-line.yml` runs `verify --base`. |
| AC4 | A signed scoped `decline` unblocks only its matching slice candidate (leaving a duplicate slice blocked and pending); `redesign` keeps the edge blocked and pending until a revised review removes the finding. |
| AC5 | A signed `link_law` resolves its matching critical finding when the law is active and GREEN, and fails when the law is missing, RED (validator fails) or THEATER (red twin passes). |
| AC6 | Altering the failure path (`sequence`), altering cited evidence file content, raising severity (`advisory` to `critical`), or introducing an applicable/contradictory signed law invalidates the old decision, reopens the finding with a delta, and blocks the edge; a `decline` cannot waive a `conflict` verdict. |
| AC7 | Rewriting `docs/cascade/proposals.md` (simulating repeated `/barbar init`) preserves `docs/cascade/discovery-decisions.md` and `pending`/`review` verdicts; `commands/barbar.md` and `.claude/commands/barbar.md` stay byte-identical and document the separation; T142 regression checks stay green. |

## Exclusions

No planned impact mapping (`--plan`), execution diff reconciliation (`--diff`), historical
recurrence report (`history`), nightly job, automatic law signing, or prompt-hook payload changes
(D1 unchanged).
