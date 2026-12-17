# 05b — `t131-gate-pre-edge-hop`: the autopilot gate's validators read the pre-edge hop

Stage 05b, slice `t131-gate-pre-edge-hop`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t131). Release 3.5.23.
Found by the t130 spec critic (C2). t130's EXECUTE waits for this slice.

## Summary

On an autopilot edge commit, the pre-commit hook runs `tests/loop.sh` with the pre-edge hop state. The loop then
removes that state for each validator (t81). `tests/mutants.sh` reads the working tree, which already holds the next
hop, prints `MUTANTS n/a` and passes. So an open survivor does not stop the forward edge at the git layer. This slice
gives the validators the pre-edge hop again, but only for this repo's root, so t81's reason for the removal still
holds.

| Fact | Evidence |
|---|---|
| The gate gives the loop the pre-edge hop | `tests/lib/autopilot.py:32-38` (`gate_env`: `CASCADE_HOPSTATE`, or `CASCADE_ENVELOPE` in a pre-split repo); `.githooks/pre-commit:231` |
| The loop removes it for each validator | `tests/loop.sh:321-323` (t81 comment and `unset CASCADE_ENVELOPE CASCADE_HOPSTATE`) |
| t81's reason: a validator that tests another repo must read that repo's files | `tests/ac/t81_autopilot_edge_envelope.sh` AC2 (a validator runs another repo's own loop on another slice) |
| The mutants read the hop through `oracle.hop()` | `tests/lib/mutants.py:350-356`; `tests/lib/oracle.py:96-110` |
| The hop-open commit is found through `affected.hop_now_path()` | `tests/lib/affected.py:62-89` (`hop_base`), used by `tests/lib/mutants.py:366-367` |
| hop_guard is not affected | `.claude/hooks/hop_guard.py:153-195` runs the gate before the edit, so the tree still holds the pre-edge hop |
| Reproduced at t130 GENERATE | an open survivor (`LOOP 1/2`, `FAIL  bash tests/mutants.sh`): with the after-state in the tree, `autopilot.py before after .` prints `autopilot: allowed edge`; with the before-state in the tree, it refuses |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | Two new variables, `CASCADE_GATE_HOP` (the pre-edge hop file) and `CASCADE_GATE_ROOT` (the repo root). The loop sets them for each validator only when it got a pre-edge state. | The two t81 variables also point the law readers at a file. A new pair that only hop readers use cannot change which laws a validator reads. |
| 2 | A reader uses `CASCADE_GATE_HOP` only when `realpath(CASCADE_GATE_ROOT) == realpath(root)`. | A validator that tests another repo (an enforcement fixture, a nested loop) has another root and reads its own hop file. This keeps t81's reason. |
| 3 | One helper, `gate_hop_file(root)` in `tests/lib/laws.py`, beside `hopstate_field`. `oracle.hop()` and `affected.hop_now_path()` call it after the t81 variables. | One rule, two readers. `laws.py` is already imported by both. |
| 4 | The loop keeps the text `unset CASCADE_ENVELOPE CASCADE_HOPSTATE && ` on one line. | t81's AC2 red twin finds that text to remove it. |
| 5 | `tests/lib/builders.py` `hop()` does not change. | No goal line reads it; a change there has no test (a survivor). |
| 6 | The human's own loop does not change: with no pre-edge state, no variable is set. | The gate must give the verdict the human's loop gives on the pre-edge tree (t81). |

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE 05b a, open survivor] --> P[edge commit: pre-commit runs tests/loop.sh with CASCADE_HOPSTATE]
  P --> U[loop unsets it for each validator]
  U --> M[tests/mutants.sh reads the tree: GENERATE, MUTANTS n/a, PASS]
  M --> N[GENERATE 05b b lands: the weak oracle passes]
```

```mermaid
flowchart LR
  E[EXECUTE 05b a, open survivor] --> P[edge commit: pre-commit runs tests/loop.sh with CASCADE_HOPSTATE]
  P --> U[loop unsets it and sets CASCADE_GATE_HOP and CASCADE_GATE_ROOT]
  U --> M[tests/mutants.sh, same root: reads EXECUTE 05b a, survivor, FAIL]
  M --> R[edge refused, names bash tests/mutants.sh]
  U --> O[a validator on another repo: other root, reads its own hop]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| root-bound pre-edge hop for validators | the git layer and hop_guard give one verdict; a weak oracle no longer passes an autopilot edge | two more variable names |
| keep t81's unset | law readers in validators still read the tree; nested repos stay correct | the hop and the laws now come from two sources on the gate (on purpose) |

## Requirements

### R1. The loop (`tests/loop.sh`)

For each validator, the loop saves `${CASCADE_HOPSTATE:-${CASCADE_ENVELOPE:-}}`, unsets both t81 variables as now,
and, when the saved value is not empty, exports `CASCADE_GATE_HOP=<saved value>` and `CASCADE_GATE_ROOT=$ROOT`.
The text `unset CASCADE_ENVELOPE CASCADE_HOPSTATE && ` stays on one line (Decision 4). Nothing else changes.

### R2. The readers (`tests/lib/laws.py`, `tests/lib/oracle.py`, `tests/lib/affected.py`)

- `laws.gate_hop_file(root)` returns `CASCADE_GATE_HOP` when it and `CASCADE_GATE_ROOT` are set and
  `realpath(CASCADE_GATE_ROOT) == realpath(root)`; else `""`.
- `oracle.hop(root)` reads the pre-edge file from `CASCADE_HOPSTATE`, then `CASCADE_ENVELOPE`, then
  `gate_hop_file(root)`, then the hop-state file, in that order.
- `affected.hop_now_path(root, rel)` returns the t81 variable for its `rel` as now; else `gate_hop_file(root)` when it
  is not empty; else the tree file.

### R3. Docs (`USAGE.md` §B5)

The t81 paragraph in §B5 adds one sentence: validators get the pre-edge hop as `CASCADE_GATE_HOP`, bound to the repo
by `CASCADE_GATE_ROOT`, so `tests/mutants.sh` and `tests/oracle.sh` judge the hop that is ending (since 3.5.23, t131).

### R4. Release 3.5.23

`VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `README.md`
(the version line) and a `CHANGELOG.md` entry that names t131. t130 then takes 3.5.24 (its oracle asks for 3.5.23 or
later).

## In scope this execute

R1 to R4. EXECUTE changes only these files:
`tests/loop.sh`, `tests/lib/laws.py`, `tests/lib/oracle.py`, `tests/lib/affected.py`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `README.md`,
`CHANGELOG.md`, `docs/cascade/goal.md` and `docs/cascade/regress.md` (`tests/goal.sh reset`). GENERATE wrote this
spec, its critique, the oracle manifest and `tests/ac/t131_gate_pre_edge_hop.sh`.

## Definition of done

- `bash tests/ac/t131_gate_pre_edge_hop.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t81_autopilot_edge_envelope.sh` passes unchanged (its AC2 red twin included).
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Sign a list and trust it: an open survivor stops the autopilot at the commit, as it does in the edit dialog.
- Build t130 on a gate that judges the hop that is ending.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t131_gate_pre_edge_hop.sh`)

Each fixture is a scratch repo at EXECUTE 05b a under the signed list `05b a, 05b b`, with the real `tests/`, the
real git hooks and the real `.claude/hooks/hop_guard.py`. The build has `if amount >= 100:`. A weak oracle checks
only `fee(5) == 1` (an open survivor); a strong oracle also checks `fee(99) == 1` and `fee(100) == 2`.

- **AC1** weak oracle: the human's `tests/loop.sh` prints `FAIL  bash tests/mutants.sh`; hop_guard denies the Edit
  `EXECUTE a -> GENERATE b` (no human present); the real pre-commit refuses the same commit and names
  `bash tests/mutants.sh`.
- **AC2** strong oracle: the human's loop prints `LOOP 2/2`; hop_guard allows the Edit (no output); the real
  pre-commit lands the commit.
- **AC3** strong oracle plus a goal line `cd <inner> && bash tests/mutants.sh`, where `<inner>` is a weak-oracle repo
  at `NONE`: the edge lands (the inner repo reads its own hop, `MUTANTS n/a`).
- **AC4** a pre-split repo (hop lines in `envelope.md`): weak oracle, the commit is refused; strong oracle, it lands.
- **AC5** `VERSION` is 3.5.23 or later; `USAGE.md` names `CASCADE_GATE_HOP`; `CHANGELOG.md` names t131.

Goal `run:` lines: `bash tests/ac/t131_gate_pre_edge_hop.sh` and `bash tests/mutants.sh`.

On the tree before the slice, AC1, AC4 and AC5 fail (`T131 AC FAILED (3)`). AC2 and AC3 pass there: they guard
against a fix that blocks good edges or leaks the hop to another repo. On a scratch clone with a prototype of R1 and
R2 and stub docs, every AC passes (`T131 AC all PASS`), and `tests/ac/t81_autopilot_edge_envelope.sh` passes. A red
twin of R2 without the root check fails AC3. The prototype is not part of this hop.

## Out of Scope

The t130 send-back edge; a change to what the mutants judge; a change to `gate_env()` or to which file the law
readers use; `tests/lib/builders.py`; the critique and switch gates on `GENERATE -> EXECUTE` (t81 AC6 covers them);
prompt-hook changes (D1).

## Evidence limits

- Root binding compares real paths. A validator that tests a symlink or a copy of this same repo at the same real
  path reads the pre-edge hop too. No goal line in this repo does that.
- A goal line that reads the hop by another route (not `oracle.hop()` or `affected.hop_now_path()`) still reads the
  tree. `tests/lib/builders.py` is the one known case, and no goal line runs it.
- The oracle uses one Python build and one comparison. It proves the route, not every mutant kind.
