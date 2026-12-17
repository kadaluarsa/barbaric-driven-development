# 05b Critique — `t131-gate-pre-edge-hop`

Independent spec critic (fresh read-only subagent, 2026-12-17). Rows below are the critic's words, verbatim.

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | low | The brief cites the wrong line for the unset. Also, it names only `oracle.hop()` and `affected.hop_base` as hop readers, so the shell reader is outside the fix from the start (see C4). | `tests/loop.sh:323` holds `unset CASCADE_ENVELOPE CASCADE_HOPSTATE` (the brief says `:322`). `docs/cascade/05b-briefs.md:197-210` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C2 | high | R1 sets `CASCADE_GATE_*` only when a pre-edge state exists. It does not clear values that the loop inherits, and `gate_hop_file` uses them outside a gate too. So `CASCADE_GATE_HOP=<file at NONE> CASCADE_GATE_ROOT=$PWD bash tests/loop.sh` makes `tests/mutants.sh` print `MUTANTS n/a` and pass, which gives a false `LOOP n/n`. Today the loop unsets the hop variables for each validator, so this route does not exist. Decision 6 says "no variable is set" but does not make the loop clear them. No AC tests this. This weakens a layer (I18). | `tests/loop.sh:321-323`; spec R1 "Nothing else changes", Decision 6; `.claude/hooks/bash_guard.py:205` guards only `CASCADE_HUMAN`; `tests/lib/autopilot.py:41-45` `clean_env` strips only the two t81 names |
| C3 | medium | The spec does not say how an unreadable gate file is handled. If `CASCADE_GATE_HOP` names a missing or unreadable file, `oracle.hop()` returns an empty hop and mutants print `n/a` and pass (fail-open). R2 copies the t81 path, which has the same behavior. No AC covers a missing file. | `tests/lib/oracle.py:98-107` (`except OSError: pass`, then returns `""` fields); `tests/lib/mutants.py:353-354` |
| C4 | medium | Evidence limits says `builders.py` is "the one known case" of a reader that uses another route. This is wrong. The shell reader `cascade_hop`/`cascade_stage`/`cascade_slice` reads the t81 variables and the tree, but not `CASCADE_GATE_HOP`. It is used by `critique.sh`, `diverge.sh` and `goal.sh`. `scorecard.py`, `recall.py` and `watchdog.py` read the tree through `hopstate_field`. Under the gate, a goal line that runs one of these still reads the post-edge hop. | `tests/lib/cascade.sh:14-46`; `tests/critique.sh:12`; `tests/diverge.sh:13`; `tests/goal.sh:40,67`; `tests/lib/scorecard.py:31`; `tests/lib/recall.py:172`; `tests/lib/watchdog.py:98` |
| C5 | medium | The new variables reach more readers than the spec says. `hop_now_path` feeds `hop_base`, and `hop_base` is used by `affected.py` (`affected.sh --shards`), `oracle.py:217,262`, `scorecard.py` and `watchdog.py`. All of these change verdict on the gate, and each standing validator (`regress.sh`, `enforcement.sh`) and each mutant oracle run inherits the variables (`run_lines` copies the environment). The spec lists only mutants and `oracle.sh`. Nothing proves that the regress lines that run on `$ROOT` still pass with the pre-edge hop. | `tests/lib/affected.py:315`; `tests/lib/oracle.py:217,262`; `tests/lib/mutants.py:241`; `docs/cascade/goal.md` standing lines |
| C6 | low | No test checks Decision 2's `realpath`. In every fixture, the root the loop sets (`$ROOT`, from `cd … && pwd` in hook cwd = git toplevel) and the root the reader gets have the same spelling. So a plain string compare passes every AC. The symlinked-root case is not tested. | `tests/loop.sh:14`; `tests/mutants.sh:9`; `tests/ac/t131_gate_pre_edge_hop.sh` (no symlinked root in `g()`) |
| C7 | low | In AC4, the weak case checks only `RC -ne 0`. It does not check that the refusal names `bash tests/mutants.sh`, as AC1 does. A pre-split refusal for any other reason passes AC4w. | `tests/ac/t131_gate_pre_edge_hop.sh` AC4 block (`[[ "$RC" -ne 0 ]]` only) vs the AC1 `grep -q 'bash tests/mutants.sh' <<<"$ERR"` |
| C8 | low | AC5 is weak. It greps `CASCADE_GATE_HOP` anywhere in `USAGE.md` (not in §B5) and `t131` anywhere in `CHANGELOG.md`. It does not check the three manifests or the README for 3.5.23. Only the t129 regress AC enforces that they agree. Also, the §B5 text "runs validators with both variables unset" must stay true next to the new sentence, and no test checks this. | `tests/ac/t131_gate_pre_edge_hop.sh` AC5; `tests/ac/t129_ci_network_retry.sh:362-375`; `USAGE.md:118-122` |
| C9 | low | The Acceptance Criteria section says a prototype passed every AC and a red twin without the root check failed AC3. There is no command or file to repeat either check. The claim cannot be verified from the tree. | spec "Acceptance Criteria" final paragraph ("The prototype is not part of this hop") — UNEVIDENCED |

## Dispositions

| C# | disposition |
|---|---|
| C1 | fixed — the spec's fact row names `tests/loop.sh:323` and says the brief's `:322` is off by one; the shell reader is answered in C4 |
| C2 | fixed — Decision 6 and R1: the loop always unsets inherited `CASCADE_GATE_HOP`/`CASCADE_GATE_ROOT` before each validator; AC6 proves a `NONE` file does not turn the mutants line green |
| C3 | fixed — Decision 7 and R1: an unreadable pre-edge file makes the validator fail (fail closed); AC8 |
| C4 | fixed — Decision 8 and Evidence limits list the shell reader and the `hopstate_field` readers and say why they are not on the EXECUTE gate's path |
| C5 | fixed — Decision 9 lists every `hop_base()` reader that now sees the pre-edge hop; this is the human's own loop verdict on the pre-edge tree (t81's aim); the Definition of done keeps `tests/enforcement.sh` and `tests/regress.sh` |
| C6 | fixed — AC7 runs the gate loop through a symlinked root with a real-path goal line; a plain string compare fails it |
| C7 | fixed — AC4's weak case now also checks that the refusal names `bash tests/mutants.sh` |
| C8 | fixed — AC5 checks the three manifests and README against `VERSION`, and §B5 for both variable names and the kept "both variables unset" |
| C9 | fixed — the root-check red twin is now inside AC3 (runs from the tree); the prototype claim is narrowed to what EXECUTE repeats |
