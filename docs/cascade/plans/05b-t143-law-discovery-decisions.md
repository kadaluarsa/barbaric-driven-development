# Stage 05b — PLAN

## Goal

Deliver the [T143 contract](../05b-t143-law-discovery-decisions.md) by extending `tests/lib/discovery.py`
with `pending`, `verify` and decision-aware `review`, wiring human-owned append-only protection for
`docs/cascade/discovery-decisions.md` across git, Claude, Codex, `sign.sh` and CI, and updating
pack docs without touching prompt-hook payload (D1) or existing T142/T139/enforcement guarantees.

## In scope this execute

- [ ] Run `bash tests/goal.sh reset` at EXECUTE start, verify automatic carry-out to `docs/cascade/regress.md`
  and brief archival in `docs/cascade/05b-briefs.md` / `docs/cascade/05b-briefs-archive.md`, write
  `docs/cascade/goal.md` with the exact validators below, and confirm `bash tests/ac/t143_discovery_decisions.sh`
  fails before implementation.
- [ ] Extend `tests/lib/laws.py` (`PROTECTED` matches `DECISION:`) and `tests/lib/edit_tags.py`
  (`SIGNATURE` includes `docs/cascade/discovery-decisions.md`), keeping existing `t139` and `t68`
  behaviors intact.
- [ ] Extend `tests/lib/discovery.py` with:
  - canonical finding grouping (`subject`, `property`) and digest (`scope`, finding fields,
    `interaction`, evidence line + file sha256 or missing marker in `pending`, applicable active laws);
  - strict decision parser (`<EDIT>` containment, schema including `supersedes`, unique IDs,
    distinct field-specific error messages, no ambiguous or mismatched active decisions);
  - snapshot-isolated `link_law` validator + red-twin execution (60s per-command timeout; worktree
    for `review`, materialized snapshot temp dir for `--head`, `--edge` and `pending`);
  - historical delta lookup for reopened findings;
  - `pending` projection over committed `HEAD` reviews and decisions;
  - `verify [--staged | --base <rev>]` order-preserving subsequence and regular-file check
    supporting clean two-branch merges;
  - decision-aware `review` / `review --head` / `review --edge` enforcing conflict immunity,
    scoped decline, redesign blocking, GREEN `link_law`, and reopen diagnostics.
- [ ] Wire append-only and human-ownership guards in `.githooks/pre-commit` (invoke `verify --staged`
  before `CASCADE_HUMAN=1` when `docs/cascade/discovery-decisions.md` changes in the index with
  `--no-renames`, failing closed if the reader is missing; include it in `guarded_files` as a shard)
  and `.claude/hooks/hop_guard.py` (include in `is_shard`, `codex_patch_deny`, and deny `Write`/`Edit`
  that fails subsequence preservation of prior `DECISION:` lines). Verify `tests/sign.sh` signs appends
  automatically through `edit_tags.py --signature-files`.
- [ ] Add an uncommented `eval` job step in `.github/workflows/control-line.yml` running
  `bash tests/discovery.sh verify --base "${{ github.event.pull_request.base.sha || github.event.before }}"`
  without altering existing steps or adding `continue-on-error`.
- [ ] Document T143 in `USAGE.md`, and note in both `commands/barbar.md` and
  `.claude/commands/barbar.md` (byte-identical) that `/barbar init` overwrites `proposals.md` only
  and never modifies `docs/cascade/discovery-decisions.md`.
- [ ] Run `bash tests/loop.sh` until `LOOP n/n` with the validators below, also run
  `bash tests/ac/t142_discovery.sh` and `bash tests/ac/t139_signed_settings.sh` as regression
  checks, verify `bash tests/scorecard.sh` and `git diff`, and commit.

## Out of scope this execute

No edits to `tests/ac/t143_discovery_decisions.sh`, `docs/cascade/05b-t143-law-discovery-decisions.oracle`,
`tests/inv/*`, signed laws, `.claude/hooks/seam.py` (D1), `install.sh` (existing rules already copy
`tests/lib/discovery.py`, hooks and `control-line.yml`), or T144–T147 features.

## Definition of done

All ACs in `tests/ac/t143_discovery_decisions.sh` and all validators below pass under `bash tests/loop.sh`
(with `tests/ac/t142_discovery.sh` and `tests/ac/t139_signed_settings.sh` also verified green via
`regress.md` / direct run):

```sh
bash tests/ac/t143_discovery_decisions.sh
bash tests/mutants.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None. Keep helper branches minimal and directly exercised by `tests/ac/t143_discovery_decisions.sh`
so `tests/mutants.sh` leaves no unexplained survivors.

## Ask of you

1. Approve the T143 spec, plan and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- PRESERVE not triggered. Read `hop-state.md`, `envelope.md`, `docs/cascade/laws/context.md`, and
  scoped doc parts via `tests/doc_parts.sh`.
- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. I1–I18 held. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400
  bytes over release 3.5.6.
