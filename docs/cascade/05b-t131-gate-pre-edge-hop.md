# 05b — `t131-gate-pre-edge-hop`: the autopilot gate's validators read the pre-edge hop

Stage 05b, slice `t131-gate-pre-edge-hop`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t131). Release 3.5.23.
Found by the t130 spec critic (C2). t130's EXECUTE waits for this slice.
v3: v2 answered a first critic run; the human restarted the critique (a row's evidence cell failed the format
check); v3 answers the second run (C1–C7) in `docs/cascade/05b-t131-gate-pre-edge-hop-critique.md`.

## Summary

On an autopilot edge commit, the pre-commit hook runs `tests/loop.sh` with the pre-edge hop state. The loop then
removes that state for each validator (t81). `tests/mutants.sh` reads the working tree, which already holds the next
hop, prints `MUTANTS n/a` and passes. So an open survivor does not stop the forward edge at the git layer. This slice
gives the validators the pre-edge hop again, but only for this repo's root, so t81's reason for the removal still
holds.

| Fact | Evidence |
|---|---|
| The gate gives the loop the pre-edge hop | `tests/lib/autopilot.py:32-38` (`gate_env`: `CASCADE_HOPSTATE`, or `CASCADE_ENVELOPE` in a pre-split repo); `.githooks/pre-commit:231` |
| The loop removes it for each validator | `tests/loop.sh:321-323` (the unset is on `:323`; the brief says `:322`, C1) (t81 comment and `unset CASCADE_ENVELOPE CASCADE_HOPSTATE`) |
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
| 1 | Two new variables, `CASCADE_GATE_HOP` (the pre-edge hop file) and `CASCADE_GATE_ROOT` (the repo root). The loop sets them for each validator only when it got a pre-edge state. | The two t81 variables also point the law readers at a file. The new pair never changes which law file a validator reads. It can change which law shards a validator selects, because `affected.hop_base()` then finds the pre-edge hop-open commit (Decision 9, C5). |
| 2 | A reader uses `CASCADE_GATE_HOP` only when `realpath(CASCADE_GATE_ROOT) == realpath(root)`. | A validator that tests another repo (an enforcement fixture, a nested loop) has another root and reads its own hop file. This keeps t81's reason. |
| 3 | One helper, `gate_hop_file(root)` in `tests/lib/laws.py`, beside `hopstate_field`. `oracle.hop()` and `affected.hop_now_path()` call it after the t81 variables. | One rule, two readers. `laws.py` is already imported by both. |
| 4 | The loop keeps the text `unset CASCADE_ENVELOPE CASCADE_HOPSTATE && ` on one line. | t81's AC2 red twin finds that text to remove it. |
| 5 | `tests/lib/builders.py` `hop()` does not change. | No goal line reads it; a change there has no test (a survivor). |
| 6 | The loop always clears inherited `CASCADE_GATE_HOP` and `CASCADE_GATE_ROOT` before each validator, and sets them again only from its own pre-edge state. | Without this, a caller can set them and make the mutants read a `NONE` file: a false `LOOP n/n` (C2, I18). |
| 7 | The loop adds no check for an unreadable pre-edge file. | The loop's own reads already fail closed: `cascade_hop` gives `NONE` (`tests/lib/cascade.sh:24`) and the loop prints `LOOP REFUSED` before any validator (`tests/loop.sh:37-38`). A branch in R1 could not be reached and its mutant would survive (C2). AC8 keeps this as a guard. |
| 10 | A caller-set `CASCADE_HOPSTATE` now also reaches this repo's validators. The slice accepts this. | To make the mutants print `n/a`, the forged file must name another stage or hop. The loop then writes its receipt for that forged hop (`tests/loop.sh:396`), and the Stop hook refuses a receipt whose hop and stage differ from the real ones (`.claude/hooks/stop_guard.py:432-433`). So the forge prints a false `LOOP n/n` but unlocks no edge. AC9 proves this (C4). |
| 8 | The shell reader (`tests/lib/cascade.sh` `cascade_hop`) and the `hopstate_field` readers (`scorecard.py`, `recall.py`, `watchdog.py`) do not change. | They are not on the EXECUTE gate's path: `critique.sh` and `diverge.sh` judge GENERATE and get `CASCADE_HOPSTATE` directly from the gate (t81 AC6); no goal line runs the others (C4). |
| 9 | Every reader of `affected.hop_base()` now sees the pre-edge hop on the gate: `affected.sh --shards`, `oracle.py`, `scorecard.py`, `watchdog.py`, in the standing validators and in the mutants' oracle runs too. | This is the hop the human's own loop sees on the pre-edge tree; on the gate the verdict is now the same, which is t81's aim (C5). |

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
  P --> X[loop unsets the t81 pair and any inherited CASCADE_GATE_HOP and CASCADE_GATE_ROOT]
  X --> U[loop sets CASCADE_GATE_HOP and CASCADE_GATE_ROOT from its own pre-edge state]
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
and unsets `CASCADE_GATE_HOP` and `CASCADE_GATE_ROOT` (Decision 6). When the saved value is not empty, the loop
exports `CASCADE_GATE_HOP=<saved value>` and `CASCADE_GATE_ROOT=$ROOT`. It adds no readability check (Decision 7).
A refused edge names the failing line as the loop prints it today, e.g. `FAIL  bash tests/mutants.sh` (C7). The text `unset CASCADE_ENVELOPE CASCADE_HOPSTATE && ` stays on one line
(Decision 4). Nothing else changes.

### R2. The readers (`tests/lib/laws.py`, `tests/lib/oracle.py`, `tests/lib/affected.py`)

- `laws.gate_hop_file(root)` returns `CASCADE_GATE_HOP` when it and `CASCADE_GATE_ROOT` are set and
  `realpath(CASCADE_GATE_ROOT) == realpath(root)`; else `""`. Its condition is this exact line, which the AC3 red
  twin edits (C3): `    if f and r and os.path.realpath(r) == os.path.realpath(root):`, with
  `f, r = os.environ.get("CASCADE_GATE_HOP", ""), os.environ.get("CASCADE_GATE_ROOT", "")`.
- `oracle.hop(root)` reads the pre-edge file from `CASCADE_HOPSTATE`, then `CASCADE_ENVELOPE`, then
  `gate_hop_file(root)`, then the hop-state file, in that order.
- `affected.hop_now_path(root, rel)` returns the t81 variable for its `rel` as now; else `gate_hop_file(root)` when it
  is not empty; else the tree file.

### R3. Docs (`USAGE.md` §B5)

The t81 paragraph in §B5 keeps "runs validators with both variables unset" and adds one sentence: validators get the
pre-edge hop as `CASCADE_GATE_HOP`, read only by a reader whose repo root is `CASCADE_GATE_ROOT`, so
`tests/mutants.sh` and `tests/oracle.sh` judge the hop that is ending (since 3.5.23, t131).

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
  at `NONE`: the edge lands (the inner repo reads its own hop, `MUTANTS n/a`). The inner path starts with the outer
  path (`<outer>-inner`), so a prefix compare fails. Red twin: a `tests/lib` whose `gate_hop_file` has no root check,
  in both repos, refuses the same edge. Before the slice the twin's anchor line does not exist, so AC3 fails there.
- **AC4** a pre-split repo (hop lines in `envelope.md`): weak oracle, the commit is refused and the refusal names
  `bash tests/mutants.sh`; strong oracle, it lands.
- **AC5** `VERSION` is 3.5.23 or later; the three manifests carry that version and `README.md` names it as the
  current release; `USAGE.md` §B5 names `CASCADE_GATE_HOP` and `CASCADE_GATE_ROOT` and still says "both variables
  unset"; `CHANGELOG.md` names t131 (C8).
- **AC6** the human's loop on the weak fixture with `CASCADE_GATE_HOP=<a NONE file>` and `CASCADE_GATE_ROOT=<repo>`
  inherited still prints `FAIL  bash tests/mutants.sh`; and `tests/mutants.sh` run with only `CASCADE_GATE_HOP` set
  (no `CASCADE_GATE_ROOT`) exits non-zero and does not print `MUTANTS n/a` (second critic C6).
- **AC7** a gate loop (`CASCADE_HOPSTATE=<pre-edge copy>`, tree at `GENERATE b`) run through a symlink to the weak
  fixture, with a goal line `cd <real path> && bash tests/mutants.sh`: that line is a `FAIL` (real-path compare, C6).
- **AC8** a gate loop with `CASCADE_HOPSTATE=<a missing file>` exits non-zero and is not n/n. A guard (Decision 7).
- **AC9** the weak fixture with a caller-set `CASCADE_HOPSTATE=<EXECUTE 06 a>`: the loop leaves no receipt that
  starts `EXECUTE 05b ` (Decision 10).

Goal `run:` lines: `bash tests/ac/t131_gate_pre_edge_hop.sh` and `bash tests/mutants.sh`.

On the tree before the slice, AC1, AC3, AC4, AC5 and AC7 fail (`T131 AC FAILED (5)`). AC2, AC6, AC8 and AC9 pass
there: they guard against a fix that blocks good edges, trusts inherited variables, fails open or lets a forged state
unlock an edge. The AC3 red twin is in the
oracle, so the root check is proven from the tree (C9). A scratch prototype of R1–R4 (not part of this hop, not
committed) gave `T131 AC all PASS` and `T81 AC all PASS`; two more twins of the root check (a prefix compare, and a
check that accepts a missing `CASCADE_GATE_ROOT`) fail AC3 and AC6. EXECUTE repeats the oracle and t81 through the
goal.

## Out of Scope

The t130 send-back edge; a change to what the mutants judge; a change to `gate_env()` or to which file the law
readers use; `tests/lib/builders.py`; the critique and switch gates on `GENERATE -> EXECUTE` (t81 AC6 covers them);
prompt-hook changes (D1).

## Evidence limits

- Root binding compares real paths. A validator that tests a symlink or a copy of this same repo at the same real
  path reads the pre-edge hop too. No goal line in this repo does that.
- A goal line that reads the hop by another route (not `oracle.hop()` or `affected.hop_now_path()`) still reads the
  tree: `tests/lib/builders.py`, the shell reader in `tests/lib/cascade.sh` (`critique.sh`, `diverge.sh`, `goal.sh`)
  and the `hopstate_field` readers (`scorecard.py`, `recall.py`, `watchdog.py`). None of them is an EXECUTE goal line
  here (Decision 8, C4).
- A caller can still set `CASCADE_GATE_*` (or the t81 variables) when it runs `tests/mutants.sh` directly. The loop,
  which is the gate, clears them (Decision 6).
- The oracle uses one Python build and one comparison. It proves the route, not every mutant kind.
