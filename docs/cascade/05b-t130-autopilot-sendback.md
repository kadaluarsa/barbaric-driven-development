# 05b — `t130-autopilot-sendback`: autopilot sends a slice back to GENERATE when its oracle is too weak

Stage 05b, slice `t130-autopilot-sendback`, kind feature. Brief: `docs/cascade/05b-briefs-archive.md` (t130). Release 3.5.24.
v3, after the human send-back of 2026-12-18 (see Send-back 1). v2 was after the critic (C1–C9) and the human's answers
of 2026-12-17. **Depends on t131** (accepted, release 3.5.23).

## Summary

When a mutant survives on EXECUTE 05b, the frozen oracle is too weak. `tests/lib/mutants.py` says that the answer
is "a send-back to GENERATE". Autopilot cannot take that edge. This slice adds a second kind of send-back: the
**autopilot send-back**. A computed trigger starts it, a signed limit stops it, and it has its own name in the log
and in the report. The **human send-back** does not change.

| Fact | Evidence |
|---|---|
| `decide()` allows only forward edges | `tests/lib/autopilot.py:146-239`: on EXECUTE it allows only `GENERATE plan[idx+1]`, and refuses on the last entry |
| The rule texts allow only forward edges | I15 (`docs/cascade/product-e2e-gre-pipeline.md:46`), `AGENTS.md:65` (rule 7), `docs/cascade/hop-state.md:55` (critique C1) |
| A send-back is already not an accept | `tests/lib/autopilot.py:83-113` (`accepted()`): `EXECUTE X -> GENERATE X` is not added to `done` |
| A survivor means the oracle is weak | `tests/lib/mutants.py:1-15`; `:423` prints "strengthen the oracle (send back to GENERATE)" |
| An open survivor has its own line | `tests/lib/mutants.py:402-421`: every survivor prints `MUTANT <id> SURVIVED …`; only one the human has not answered also prints `FAIL  survivor <id>: …` (critique C7) |
| The loop names the failing line and its log | `tests/loop.sh:333` (`FAIL  $v`), `:232-236` (`loop_detail`: `      log: .cascade/loop/…`) |
| **Today a survivor does not stop the run at the git layer** | critique C2, reproduced at GENERATE: with `LOOP 1/2` (`FAIL  bash tests/mutants.sh`), `autopilot.py before after .` with the after-state in the working tree (the pre-commit case) prints `autopilot: allowed edge`. `tests/loop.sh:322` unsets `CASCADE_HOPSTATE` for each validator, so `tests/mutants.sh` reads `GENERATE` and prints `MUTANTS n/a`. With the before-state in the tree (the hop_guard case) the same edge is refused |
| The pre-commit hook and the dialog use one verdict | `.githooks/pre-commit:231` and `.claude/hooks/hop_guard.py:153-195` both call `tests/lib/autopilot.py` |
| The pre-commit hook hides autopilot's stderr on an accept | `.githooks/pre-commit:231-242` (critique C5) |
| The report counts human send-backs from commit subjects | `tests/patterns.sh:73` (`SEND_BACK`), `:189-194` (`git SENDBACK`) |

## Dependency: t131 first (human decision, critique C2/C3)

The gate bug in the last-but-two fact row is its own bug-fix slice, **t131** (brief in `docs/cascade/05b-briefs.md`):
the validators that the autopilot gate runs must read the pre-edge hop. Until t131 is accepted, the trigger of R1
can never fire through the real pre-commit (C3), and a survivor passes the forward edge. EXECUTE of t130 starts only
after t131 is accepted. AC8 of this oracle runs the real loop, the real mutants and the real pre-commit, so it stays
red until t131 is in the tree.

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). It adds one line under I15 and one line to AGENTS.md rule 7; the hook prints the line ranges
  of these docs, not their text, and D1 is in the Definition of done.

## The two kinds of send-back

| | Human send-back | Autopilot send-back |
|---|---|---|
| Trigger | A human verdict at an accept edge, for any reason | Only this: `tests/loop.sh` fails, its only `FAIL` line is `FAIL  bash tests/mutants.sh`, and the log of that line has at least one `FAIL  survivor <id>` line (an open survivor) |
| Who signs | The human, in the permission dialog | The signed `AUTOPILOT:` list, through `decide()`; the rule texts allow it (R7, human-signed) |
| Limit | None | `SENDBACK_AUTO_MAX` per slice per signed list (default 2), then `AUTOPILOT HALT` |
| Log line | `human SENDBACK "<stage> <slice> — <reason>"` | `autopilot SENDBACK_AUTO "<stage> <slice> — <survivor ids>"` |
| Commit subject | `cascade: send back …` | `cascade: autopilot send back <stage> <slice> — <survivor ids>` |
| The first build | Rewound (I11) | Reverted by the first commit of the re-EXECUTE hop (I11; human decision C4) |
| Report (`tests/patterns.sh`) | `git SENDBACK` | `git SENDBACK_AUTO` |

These are **not** triggers. They stay as they are:
- A red AC, a build failure, a law omitted from the goal, `LOOP REFUSED`, a mutants `FAIL` with no open survivor
  (a moved manifest, a held lock) or with no `log:` line: these stay in EXECUTE, under the watchdog.
- A spec or scope question: a human decision (`AUTOPILOT HALT: decision needed`).
- Stage 10 rows, the critique, the switch review: out of scope.

## Changes from the brief

- **The revert is the first commit of the re-EXECUTE (brief part d; human decision, C4).** The brief puts the revert
  with the send-back. That cannot work: the trigger is read from the built tree, so the revert would land on the
  GENERATE hop, where the git hooks refuse every product write. On the re-EXECUTE hop, product writes are legal. The
  agent's first commit there restores every product path the slice changed to its state at the commit that opened
  the slice's first EXECUTE (`git checkout <that commit> -- <paths>`), with the subject
  `t<n> re-EXECUTE: revert the first build (I11)`. History is not rewritten.
- **The mutation base still moves (R2).** The critic (C4) says the revert makes R2 needless. It does not make it
  safe: nothing checks that the agent reverted, and with no revert the re-EXECUTE adds no line and
  `tests/mutants.sh` prints `nothing to mutate` and passes. With R2 the mutants judge the slice's whole build from
  the first EXECUTE's base, whether the agent reverted or not. After a revert and a rebuild, that diff is the new
  build, so R2 costs nothing.
- **The limit counts every same-slice move under the current signed list (brief part b; C8).** `decide()` runs in the
  pre-commit hook, before the commit message exists, so it cannot tell the two kinds apart by subject. It counts
  every `EXECUTE X -> GENERATE X` move in the hop-state history *since the `AUTOPILOT:` line last changed*. A human
  send-back done by a rewind leaves no such move and uses no slot; one done by a checkout and a new commit uses one.
  A list signed again starts at 0, so a slice name used in an older run does not inherit old moves.
- **The limit is a signed value.** `- SENDBACK_AUTO_MAX: <n>` inside `<EDIT>` in `docs/cascade/envelope.md`, read as
  `MUTANTS_MAX` is (t109): the last such line, only where HEAD and the working tree agree. Default 2. `0` turns the
  autopilot send-back off.
- **The rule texts change (human decision, C1).** I15, AGENTS.md rule 7 and the `AUTOPILOT:` row of hop-state.md
  allow only "the next entry on the list". R7 adds the send-back edge to each, and the human signs each edit in the
  dialog at EXECUTE. In the pipeline doc and AGENTS.md the edit adds a line and removes none (Send-back 1).
- **No new edge line.** The send-back is an advance, like the other autopilot advances: the agent takes the edge,
  does the GENERATE hop in the same reply, and ends with `STITCH NEEDED: review spec+plan for stage 05b`.
  `tests/lib/autopilot.py --status` then says `next EXECUTE 05b X`, and the Stop hook continues as it does today.

## Decisions

- **Default taken:** the trigger reads the loop's own output and the log path that `loop_detail` prints after the
  mutants `FAIL` line. It does not run `tests/mutants.sh` a second time. The ids are the `FAIL  survivor <id>` lines
  of that log only, so a survivor the human answered `equivalent` is never named or counted (C7).
- **Default taken:** every refusal on the `EXECUTE X -> GENERATE X` path contains `not an autopilot send-back`, or
  names `SENDBACK_AUTO_MAX` when the limit or `0` stops it. The limit refusal also names the survivor ids. `0` is the
  limit with no slot: one check, one text. Two refusals keep their older text: no signed list (`autopilot is off`)
  and an open hop off the list (t87's `not on the signed list`).
- **Default taken (C5):** on an allowed send-back, `tests/lib/autopilot.py` prints
  `autopilot: send-back <n>/<max> for 05b <slice> — survivors <ids>` to stderr. The pre-commit hook does not show
  it, and the subject is written before the hook runs. So the agent runs the same verdict itself before it commits:
  it writes the after-state, runs `python3 tests/lib/autopilot.py <before> docs/cascade/hop-state.md .`, reads the
  ids from that line, and puts them in the log line and the commit subject. The pre-commit then gives the same
  verdict. Nothing checks the subject (see Evidence limits).
- **Default taken (C6):** the re-GENERATE changes only the oracle side: the AC test, the spec's Acceptance Criteria,
  and the manifest (`bash tests/oracle.sh --write`). It adds a `## Send-back <n>` section to the spec with one row
  per survivor id: the new check that kills it. The critique file is not replaced: `tests/critique.sh` keeps the
  first critic's rows (a new critic run would fail its verbatim check), so the critique gate adds nothing on a
  re-GENERATE. The mutants on the next EXECUTE are the real judge of the new oracle.
- **Default taken:** `slice_base()` follows the hop-state history by first parent, newest first, from the hop's
  opening commit. It steps back over `GENERATE X`, `EXECUTE X` pairs of the same stage and slice, stops at any other
  state, and reads at most 64 state changes.

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE 05b X, open survivor] --> P{edge commit: pre-commit runs tests/loop.sh}
  P -- mutants read the after-edge hop: n/a, PASS --> N[GENERATE next entry: the weak oracle is accepted]
  E --> D{edit dialog: hop_guard runs tests/loop.sh}
  D -- mutants red --> H[refused: AUTOPILOT HALT, a human sends back]
```

```mermaid
flowchart LR
  E[EXECUTE 05b X] --> L{tests/loop.sh, pre-edge hop - t131}
  L -- n/n --> N[GENERATE next entry]
  L -- other red, or mutants red with no open survivor or no log line, or LOOP REFUSED --> F[stay in EXECUTE / watchdog]
  L -- only mutants red, FAIL survivor in its log --> K{signed list, slice on it, stage 05b, SENDBACK_AUTO_MAX > 0}
  K -- no --> F2[refused: not an autopilot send-back / off]
  K -- yes --> C{same-slice moves under this list < SENDBACK_AUTO_MAX}
  C -- no --> H[AUTOPILOT HALT: names SENDBACK_AUTO_MAX and the survivors]
  C -- yes --> G[GENERATE 05b X: stronger oracle, Send-back n section, re-pin]
  G --> R[EXECUTE 05b X: first commit reverts the first build - I11]
  R --> B[rebuild; mutants from the slice's first EXECUTE base]
  B --> L
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| autopilot send-back | a weak oracle no longer stops an overnight run; the oracle gets stronger with no human step | the agent writes the stronger oracle; the mutants, not the agent, judge it |
| the limit | a slice that cannot get a strong oracle stops after 2 tries per signed list | a human send-back by checkout-and-commit uses a slot too |
| revert at re-EXECUTE | I11 holds; the rebuild starts from the slice's base | the first build is rebuilt, which costs time |
| the mutation base | the judge covers the slice's whole build even if the revert was skipped | a re-EXECUTE without a revert is not refused, only judged |
| `SENDBACK_AUTO` in the report | the two kinds are counted apart | one more group name |
| rule texts | code and rules agree | three human-owned lines change (signed) |

## Requirements

### R1. The send-back edge (`tests/lib/autopilot.py`)

1. In `decide()`, on an EXECUTE hop, when the next state is `GENERATE` of the same stage and slice, the send-back
   check runs first (also on the list's last entry). It allows the edge only when all of these are true:
   the list is signed and the slice is on it (as today); the stage is `05b`; `SENDBACK_AUTO_MAX` is not 0;
   `tests/loop.sh` (run as the forward gate runs it, against the pre-edge hop state, with the same time limit) exits
   non-zero; there is no `LOOP REFUSED` line; the `FAIL` lines are exactly one, `FAIL  bash tests/mutants.sh`; the
   indented lines after it hold a `log: <path>` line; that file holds at least one `FAIL  survivor <8 hex>` line;
   and the number of `EXECUTE X -> GENERATE X` moves in the hop-state history since the `AUTOPILOT:` line last
   changed is less than `SENDBACK_AUTO_MAX`.
2. The refusal texts and the stderr line are as in Decisions.
3. The module docstring lists the new edge.
4. Nothing else in `decide()`, `status()` and `accepted()` changes.

### R2. The mutation base (`tests/lib/affected.py`, `tests/lib/mutants.py`)

1. `affected.slice_base(root)` returns `(sha, "")` or `(None, why)`, as `hop_base`; it is `(None, why)` when
   `hop_base` is. Else it is the commit that opened this hop: the oldest commit of the newest run of commits with the
   same hop fields (first parent). `hop_base` takes the newest hop-state commit, so a signed hop-state edit inside the
   hop (R7's `AUTOPILOT:` row) would make the diff empty (`nothing to mutate`; Send-back 1). When the history has
   `EXECUTE X`, `GENERATE X`, `EXECUTE X` (same stage and slice) up to now, it is the commit that opened the first
   `EXECUTE X` of that chain.
2. `tests/lib/mutants.py` uses `slice_base` for the mutation base. The manifest is still read from the commit that
   opened this hop. Nothing else changes.

### R3. The report (`tests/patterns.sh`)

1. A commit whose subject starts `cascade: autopilot send back` is an event `git SENDBACK_AUTO`. A commit whose
   subject starts `send back` or `cascade: send back` is still `git SENDBACK`. The header comment says so.

### R4. The run (`commands/barbar.md`, `.claude/commands/barbar.md`, `.opencode/commands/barbar.md`)

1. A new paragraph under `/barbar auto`, the same text in the three copies: the trigger (`bash tests/mutants.sh` the
   only failing goal line, with an open survivor); how to read the ids first (Decisions, C5); the edge; the log line
   (`python3 tests/lib/decisions.py . autopilot SENDBACK_AUTO "<stage> <slice> — <ids>"`); the commit subject
   (`cascade: autopilot send back …`); the re-GENERATE (oracle side only, a `## Send-back <n>` section); the
   re-EXECUTE's first commit (the revert, I11); the limit (`SENDBACK_AUTO_MAX`, then `AUTOPILOT HALT` with the ids);
   and that every other red line stays in EXECUTE. The human send-back paragraph names `human SENDBACK` as the human
   kind.

### R5. Docs

1. `USAGE.md` §B32 "Autopilot send-back (t130)": the table of the two kinds, the trigger, `SENDBACK_AUTO_MAX`, the
   revert and the mutation base, the dependency on t131, and the report names.

### R6. Release 3.5.24

1. `VERSION` and the three manifests: 3.5.24 (t131 took 3.5.23). A `## 3.5.24` CHANGELOG entry that names
   `SENDBACK_AUTO`, `SENDBACK_AUTO_MAX`, `slice_base` and `cascade: autopilot send back`, and writes no `<EDIT>` tag
   text (the pre-commit reads it as a tag). `README.md`: the current release and `t130 in 3.5.24`.

### R7. The rule texts (human-signed, C1)

1. Each text says: autopilot may also take the send-back edge `EXECUTE X -> GENERATE X` when the computed trigger
   holds, up to `SENDBACK_AUTO_MAX`.
   - `docs/cascade/product-e2e-gre-pipeline.md`: a new indented line directly under the `I15 ` line. No line changes.
   - `AGENTS.md`: a new indented line directly under rule 7's `Exception:` line. No line changes.
   - `docs/cascade/hop-state.md`: the `AUTOPILOT:` row of the agent table, on the same line.
2. Reason for add-only: `tests/ac/t102_doc_disclosure.sh` AC4 (a `REGRESS:` line) allows no removed line in the
   pipeline doc and at most 2 removed AGENTS.md lines since t102, and earlier slices used both.
3. The agent proposes each edit; the human signs it in the dialog. Nothing else in these files changes.

## In scope this execute

R1 to R7. EXECUTE changes only these files:
`tests/lib/autopilot.py`, `tests/lib/affected.py`, `tests/lib/mutants.py`, `tests/patterns.sh`,
`commands/barbar.md`, `.claude/commands/barbar.md`, `.opencode/commands/barbar.md`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `CHANGELOG.md`,
`README.md`, `docs/cascade/product-e2e-gre-pipeline.md` (I15, signed), `AGENTS.md` (rule 7, signed),
`docs/cascade/hop-state.md` (the `AUTOPILOT:` row, signed), `docs/cascade/goal.md` and `docs/cascade/regress.md`
(`tests/goal.sh reset`). GENERATE wrote this spec, its critique, the oracle manifest and
`tests/ac/t130_autopilot_sendback.sh`.

## Definition of done

- t131 is accepted.
- `bash tests/ac/t130_autopilot_sendback.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass. In the suite, t87, t104 and t109 pass unchanged.

## What the user can do when this slice is done

- Sign a list and sleep: a slice whose oracle lets a mutant survive is sent back, gets a stronger oracle and is built
  again, at most `SENDBACK_AUTO_MAX` times per signed list, with no human step.
- Read `tests/patterns.sh` and see autopilot send-backs (`git SENDBACK_AUTO`) apart from their own (`git SENDBACK`).

## Acceptance Criteria (Frozen Oracle: `tests/ac/t130_autopilot_sendback.sh`)

- **AC1** under a signed list `05b a, 05b b`, with a stub loop whose only `FAIL` line is the mutants line and whose
  log has `FAIL  survivor 0a1b2c3d` (and an answered `5555aaaa SURVIVED`, a `9f8e7d6c KILLED`): `autopilot.py`
  allows `EXECUTE a -> GENERATE a`; its stderr names `0a1b2c3d` and `send-back 1/2`, and not `5555aaaa` or
  `9f8e7d6c`; the real pre-commit lands the move; status is then `next EXECUTE 05b a`; the same move on the last
  entry (`b`) is allowed.
- **AC2** refused, with `not an autopilot send-back` in the reason: an AC red too; a law omitted; mutants red with no
  survivor; mutants red with only answered survivors; mutants red with no `log:` line; `LOOP REFUSED`; a build
  failure (mutants green). Also refused: loop n/n; no signed list (the real pre-commit refuses it); an off-list hop;
  a stage-10 entry.
- **AC3** after 2 same-slice moves, a third is refused, naming `SENDBACK_AUTO_MAX` and `0a1b2c3d`; after 1, a second
  is allowed; after 2 and a re-signed `AUTOPILOT:` line, one is allowed; a committed signed
  `- SENDBACK_AUTO_MAX: 3` allows a third; `- SENDBACK_AUTO_MAX: 0` refuses the first and names
  `SENDBACK_AUTO_MAX`; a value only in the working tree, or outside `<EDIT>`, does not raise the limit.
- **AC4** `EXECUTE a -> GENERATE b` is refused while the mutants are red and allowed at n/n (stub loop); after a
  send-back and a close to NONE, status is `next GENERATE 05b a` (not `stale accepted`).
- **AC5** the real `tests/mutants.sh`, with a weak oracle: on an EXECUTE after `EXECUTE a, GENERATE a`, it mutates the
  first EXECUTE's `app.py` lines and names a survivor (exit 1, never `nothing to mutate`); with no send-back it
  mutates the hop's own build, also after a later commit that changes only a non-field line of hop-state.md; on the
  next slice's EXECUTE it mutates nothing of slice `a`.
- **AC6** `tests/patterns.sh --root <fixture> --min 1` on two `cascade: autopilot send back …` and two
  `cascade: send back …` commits prints a `git SENDBACK_AUTO` group and a `git SENDBACK` group, and no autopilot
  subject under `git SENDBACK`.
- **AC7** the three `barbar.md` copies name `SENDBACK_AUTO`, `cascade: autopilot send back`, `SENDBACK_AUTO_MAX` and
  `bash tests/mutants.sh`; `USAGE.md` §B32 names those and `human SENDBACK`; the I15 block (its line and the
  indented lines under it), AGENTS.md rule 7's block and hop-state.md's `AUTOPILOT:` row name the send-back; no line
  of AGENTS.md or the pipeline doc is removed since `026bc40`; `VERSION` is 3.5.23 or later.
- **AC8** end to end, no stubs (needs t131): a scratch repo at EXECUTE 05b a with a build that has an open survivor,
  the real `tests/`, the real goal and the real pre-commit. `tests/loop.sh` fails on the mutants line; the commit of
  `EXECUTE a -> GENERATE b` is refused; the commit of `EXECUTE a -> GENERATE a` lands.

Goal `run:` lines: `bash tests/ac/t130_autopilot_sendback.sh` and `bash tests/mutants.sh`.

v2 evidence: on the tree before the slice every AC fails (`T130 AC FAILED (8)`); a prototype passed. v3 evidence
(GENERATE, scratch clones, not part of this hop): the first build (branch `t130-build-1`) with the rule texts
redone add-only passes the oracle, `tests/ac/t102_doc_disclosure.sh`, `tests/ac/t81_autopilot_edge_envelope.sh`
and `bash tests/doc_parts.sh --check`. The same build with its in-place rule edits and the first build's
`affected.py` (`d81453b`) fails AC5 and AC7.

## Send-back 1 (human, 2026-12-18)

The first EXECUTE (kept on branch `t130-build-1`, `2e9f2e0`) found these. No survivor id is the cause.

| Finding | Change in v3 |
|---|---|
| AC7 needed the AGENTS.md `7. ` line and the `I15` line edited in place; `tests/ac/t102_doc_disclosure.sh` AC4 (regress) forbids removed lines there. The two frozen tests cannot both pass. | R7 is add-only for those two files; AC7 reads each rule as a block and checks no removed line since `026bc40` |
| The signed `AUTOPILOT:` row edit (R7) became the newest hop-state commit; `hop_base` moved to it and `tests/mutants.sh` printed `nothing to mutate` | R2.1: `slice_base` starts at the commit that opened the hop; AC5 adds that case |
| T81's red twin patches the first `clean_env(gate_env(root, before_path))` in `autopilot.py`; a new copy above it moved the twin | the build keeps that text unique (EXECUTE note, no spec change) |
| Seven mutants survived on refusal branches with the same verdict as the path after them | the build removes those branches; Decisions names the two refusals that keep their older text |
| t131 took 3.5.23 | R6: 3.5.24 |

The re-EXECUTE starts from the commit that opens it (the send-back rewound main, I11) and may restore the first
build's files from `t130-build-1`; the mutants judge the slice from that commit.

## Out of Scope

The gate fix itself (t131); other triggers (the critique, the switch review, stage-10 rows, a red AC); a send-back on
stage 10; a change to the human send-back; a check that the re-EXECUTE reverted; a new critic run on the
re-GENERATE; a change to `accepted()`, `status()` or the Stop hook; a `commit-msg` hook that checks the subject;
prompt-hook changes (D1).

## Evidence limits

- The commit subject and the log line are written by the agent. Nothing checks them (no `commit-msg` hook; the log
  is "a record, never a gate"). So `git SENDBACK_AUTO` counts are as true as the agent's subjects. The limit does
  not depend on them: it counts hop-state moves.
- The revert at re-EXECUTE is an instruction, not a gate. R2 makes the mutants judge the whole build either way.
- The agent that writes the stronger oracle has seen the build. The oracle may then test what the build does, not
  what the spec asks. The mutants judge only whether the oracle can tell a changed build apart; the human still
  reviews the spec at the end of the list.
- The trigger trusts the loop's `log:` path. A loop run with no log folder prints no `log:` line, so it is not a
  trigger, and the run halts as today.
- AC8 proves the path end to end only once t131 is in the tree; before that it is red by design.
