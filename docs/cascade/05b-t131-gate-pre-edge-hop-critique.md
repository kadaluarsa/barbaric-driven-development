# 05b Critique — `t131-gate-pre-edge-hop`

Independent spec critic (fresh read-only subagent, 2026-12-17, second run after the human restarted the critique).
Rows below are the critic's words, verbatim.

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | low | The brief puts the validators' unset at line 322. It is at line 323. The spec notes this, but the brief line is still wrong. | tests/loop.sh:323 |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C2 | high | AC8 is vacuous, so Decision 7 is untested. A missing or unreadable pre-edge file makes `cascade_hop` return NONE, and the loop prints LOOP REFUSED before it runs any validator. This is why AC8 passes on the tree before the slice. The fail-closed branch in R1 cannot be reached. An implementation without that branch passes every AC. A deletion mutant of the branch in `tests/loop.sh` survives, which conflicts with the Definition of done: "mutants.sh kills every mutant it selects". | tests/lib/cascade.sh:24, tests/loop.sh:37-38, `bash tests/ac/t131_gate_pre_edge_hop.sh` (AC8 PASS before the slice) |
| C3 | medium | The AC3 red twin needs this exact line in laws.py: `if f and r and os.path.realpath(r) == os.path.realpath(root):`. If the line is not there, AC3 fails. R2 and Decision 3 do not state this text. A correct root check written in another form fails the frozen oracle. This is a hidden requirement. Put the exact line in R2. | `tests/ac/t131_gate_pre_edge_hop.sh` (AC3 twin, PY2 block) |
| C4 | medium | The slice opens a new forgery route through the t81 variable, not only through the gate pair. After R1, an inherited `CASCADE_HOPSTATE` reaches the validators. `CASCADE_HOPSTATE=<file: EXECUTE 06 a> bash tests/loop.sh` passes the loop's stage and slice checks, and the mutants print n/a because the stage is not 05b. The result is a false LOOP n/n. Before t131 the mutants read the tree and FAIL. Decision 6 and AC6 close only `CASCADE_GATE_*`. The impact is limited: in gate mode the loop does not write the receipt or the watchdog record, so only the printed verdict is false. | tests/loop.sh:41, tests/loop.sh:52-54, tests/lib/mutants.py:352, tests/loop.sh:379, tests/loop.sh:403 |
| C5 | low | Decision 1 says the new pair "cannot change which laws a validator reads". Decision 9 makes `affected.hop_base()` use the pre-edge hop in validators. `hop_base` gives the hop-open commit, and the affected-law selection (`affected.sh --shards`) uses that commit. So the pair can change which shards a validator selects. The two decisions conflict. Correct the Decision 1 claim. | tests/lib/affected.py:71-89 |
| C6 | low | The root check has weak twins. AC3's inner repo is a sibling of the outer repo, so a prefix compare (`startswith`) survives. AC6 always sets both variables, so a reader that accepts `CASCADE_GATE_HOP` when `CASCADE_GATE_ROOT` is unset also survives. | `tests/ac/t131_gate_pre_edge_hop.sh` (AC3 `$TMP/inner` vs `$TMP/ac3`; AC6) |
| C7 | low | The after diagram does not show Decision 6 (clear the inherited pair) or Decision 7 (an unreadable file fails closed). R1 says only "the validator fails". It does not say which FAIL line the refusal must name. | `docs/cascade/05b-t131-gate-pre-edge-hop.md` (Before vs after, R1) |

## Dispositions

| C# | disposition |
|---|---|
| C1 | fixed — the spec's fact row gives `tests/loop.sh:323`; the brief is a dated request record and keeps its words, and the spec is what EXECUTE builds from |
| C2 | fixed — Decision 7: no readability branch in R1 (the loop's own reads already refuse, `tests/lib/cascade.sh:24`, `tests/loop.sh:37-38`); AC8 is named a guard that passes before the slice |
| C3 | fixed — R2 states the exact condition line and the `f, r` assignment that the AC3 red twin edits |
| C4 | fixed — Decision 10 and AC9: a forged `CASCADE_HOPSTATE` must name another hop or stage; the receipt then names that forged hop (`tests/loop.sh:396`), and the Stop hook refuses it (`.claude/hooks/stop_guard.py:432-433`). The critic's note that gate mode writes no receipt is not true at `tests/loop.sh:383-397`; AC9 tests the receipt's hop instead |
| C5 | fixed — Decision 1 now says the pair can change which law shards a validator selects, through `hop_base()` (Decision 9) |
| C6 | fixed — AC3's inner repos are `<outer>-inner` (a prefix compare fails AC3); AC6 runs the mutants with only `CASCADE_GATE_HOP` set (a missing-root check fails AC6) |
| C7 | fixed — the after diagram shows the clear step; R1 says the refusal names the failing line as the loop prints it (`FAIL  bash tests/mutants.sh`) and Decision 7 replaces the fail-closed branch |
