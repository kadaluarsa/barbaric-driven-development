# 05b — `t130-autopilot-sendback`: autopilot sends a slice back to GENERATE when its oracle is too weak

Stage 05b, slice `t130-autopilot-sendback`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t130). Release 3.5.23.

## Summary

Autopilot moves forward only. When a mutant survives on EXECUTE 05b, the frozen oracle is too weak, and
`tests/lib/mutants.py` says the answer is "a send-back to GENERATE". Today autopilot cannot take that edge, so the run
stops for a human. This slice adds a second kind of send-back: the **autopilot send-back**. A computed trigger starts
it, a signed limit stops it, and it has its own name in the log and in the report. The **human send-back** does not
change.

| Fact | Evidence |
|---|---|
| `decide()` allows only forward edges | `tests/lib/autopilot.py:146-239`: on EXECUTE it allows only `GENERATE plan[idx+1]`, and refuses on the last entry |
| A send-back is already not an accept | `tests/lib/autopilot.py:83-113` (`accepted()`): `EXECUTE X -> GENERATE X` is not added to `done` |
| A survivor means the oracle is weak | `tests/lib/mutants.py:1-15`: "a survivor is answered by a human-signed row … or by a stronger oracle (a send-back to GENERATE)"; `:423` prints the same advice |
| The mutants are a goal line | `docs/cascade/goal.md:32`: `VALIDATOR: bash tests/mutants.sh`; every 05b oracle since t109 has `run: bash tests/mutants.sh` |
| The loop names the failing line and its log | `tests/loop.sh:333` (`FAIL  $v`), `:232-236` (`loop_detail`: `      log: .cascade/loop/…`) |
| The mutants log names each survivor | `tests/lib/mutants.py:402-407`: `MUTANT  <8 hex>  SURVIVED  <path:line> …` |
| The mutation base is the hop's opening commit | `tests/lib/mutants.py:366-367` (`affected.hop_base`); `tests/lib/affected.py:72-89` |
| The pre-commit hook and the dialog use one verdict | `.githooks/pre-commit:231` and `.claude/hooks/hop_guard.py:153-195` both call `tests/lib/autopilot.py` |
| The report counts human send-backs from commit subjects | `tests/patterns.sh:73` (`SEND_BACK`), `:189-194` (`git SENDBACK`) |
| The human send-back is a dialog and a log line | `.claude/commands/barbar.md` ("At an accept edge, offer the verdict"): `decisions.py . human SENDBACK "…"`, then a rewind (I11) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`) or the doc parts that it reads.

## The two kinds of send-back

| | Human send-back | Autopilot send-back |
|---|---|---|
| Trigger | A human verdict at an accept edge, for any reason | Only this: `tests/loop.sh` fails, its only `FAIL` line is `FAIL  bash tests/mutants.sh`, and the log of that line names at least one `SURVIVED` mutant |
| Who signs | The human, in the permission dialog | The signed `AUTOPILOT:` list, through `decide()` |
| Limit | None | `SENDBACK_AUTO_MAX` per slice (default 2), then `AUTOPILOT HALT` |
| Log line | `human SENDBACK "<stage> <slice> — <reason>"` | `autopilot SENDBACK_AUTO "<stage> <slice> — <survivor ids>"` |
| Commit subject | `cascade: send back …` | `cascade: autopilot send back <stage> <slice> — <survivor ids>` |
| The build | Rewound (I11) | Kept; the next EXECUTE judges it with the stronger oracle |
| Report (`tests/patterns.sh`) | `git SENDBACK` | `git SENDBACK_AUTO` |

These are **not** triggers. They stay as they are:
- A red AC, a build failure, a law omitted from the goal, `LOOP REFUSED`: these stay in EXECUTE, under the watchdog.
- A spec or scope question: a human decision (`AUTOPILOT HALT: decision needed`).
- Stage 10 rows, the critique, the switch review: out of scope.

## Changes from the brief

- **The build is kept, not reverted (brief part d).** The brief says "a revert commit of the hop's product changes".
  That cannot work. The trigger must be read from the built tree, so the revert would come after the send-back edge,
  on a GENERATE hop. On a GENERATE hop the git hooks refuse every product write. Also, a survivor shows that the
  *oracle* is weak, not that the product is wrong. So the build stays, and the next EXECUTE judges it again with the
  stronger oracle. I11 ("do not stack fixes on a dirty tree") is not broken: the tree is committed and clean.
- **The mutation base moves (new).** With the build kept, the next EXECUTE adds no line, and `tests/mutants.sh` would
  print `nothing to mutate` and pass. That would let a weak oracle pass. So on an EXECUTE that follows a send-back,
  the mutation base is the commit that opened the slice's first EXECUTE (R2).
- **The limit counts every same-slice move (brief part b).** `decide()` runs in the pre-commit hook, before the commit
  message exists, so it cannot tell the two kinds apart in history by subject. It counts every
  `EXECUTE X -> GENERATE X` move in the hop-state history. A human send-back therefore also uses one of the slots.
  This errs toward a halt, and a halt is the human's.
- **The limit is a signed value (human question, answered with the recommended option).** `- SENDBACK_AUTO_MAX: <n>`
  inside `<EDIT>` in `docs/cascade/envelope.md`, read as `MUTANTS_MAX` is (t109): the last such line, only where HEAD
  and the working tree agree. Default 2. `0` turns the autopilot send-back off.
- **No new edge line.** The send-back is an advance, like the other autopilot advances: the agent takes the edge
  and then does the GENERATE hop in the same reply, and ends with `STITCH NEEDED: review spec+plan for stage 05b`.
  `tests/lib/autopilot.py --status` then says `next EXECUTE 05b X`, so the Stop hook continues as it does today.

## Decisions

- **Default taken:** the trigger reads the loop's own output and the log path that `loop_detail` prints after the
  mutants `FAIL` line. It does not run `tests/mutants.sh` a second time (it can take minutes, and the loop just ran
  it). With no `log:` line, or a log with no `SURVIVED` line, it is not a trigger.
- **Default taken:** every refusal on the `EXECUTE X -> GENERATE X` path contains `not an autopilot send-back`, or
  names `SENDBACK_AUTO_MAX` when the limit stops it. The limit refusal also names the survivor ids, so the halt can
  name them.
- **Default taken:** on an allowed send-back, `tests/lib/autopilot.py` prints
  `autopilot: send-back <n>/<max> for 05b <slice> — survivors <ids>` to stderr. The agent copies the ids into the
  log line and the commit subject.
- **Default taken:** the re-GENERATE hop changes only the oracle side: the AC test, the spec's Acceptance Criteria,
  and the manifest (`bash tests/oracle.sh --write`). It answers each survivor in the spec (killed by which new
  check). The critic and `tests/critique.sh` run again as on every 05b GENERATE.
- **Default taken:** `slice_base()` follows the hop-state history by first parent, newest first, from the hop's
  opening commit. It steps back over `GENERATE X`, `EXECUTE X` pairs of the same stage and slice. It stops at any
  other state, and reads at most 64 state changes. A human send-back done by a rewind leaves no such pair, so its
  base does not change.

## Before vs after

```mermaid
flowchart LR
  E[EXECUTE 05b X] --> L{tests/loop.sh}
  L -- n/n --> N[GENERATE next entry]
  L -- mutants red, survivor --> H[AUTOPILOT HALT: a human sends back]
  L -- other red --> F[fix in EXECUTE / watchdog]
```

```mermaid
flowchart LR
  E[EXECUTE 05b X] --> L{tests/loop.sh}
  L -- n/n --> N[GENERATE next entry]
  L -- only mutants red, SURVIVED in its log --> C{same-slice moves < SENDBACK_AUTO_MAX}
  C -- yes --> G[GENERATE 05b X: stronger oracle, critique, re-pin]
  G --> E2[EXECUTE 05b X: build kept; mutants from the first EXECUTE's base]
  C -- no --> H[AUTOPILOT HALT: names SENDBACK_AUTO_MAX and the survivors]
  L -- other red --> F[fix in EXECUTE / watchdog]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| autopilot send-back | a weak oracle no longer stops an overnight run; the oracle gets stronger with no human step | the agent writes the stronger oracle while it knows the build; the mutants, not the agent, judge it |
| the limit | a slice that cannot get a strong oracle stops after 2 tries | a human send-back uses a slot too |
| the build is kept | no product write on GENERATE; no work is lost | the re-EXECUTE starts from the first build, not from a clean tree |
| the mutation base | a kept build is still judged | the mutants of a re-EXECUTE cover the first build's lines too, so a run can take longer |
| `SENDBACK_AUTO` in the report | the two kinds are counted apart | one more group name |

## Requirements

### R1. The send-back edge (`tests/lib/autopilot.py`)

1. In `decide()`, on an EXECUTE hop, when the next state is `GENERATE` of the same stage and slice, the send-back
   check runs first (also on the list's last entry). It allows the edge only when all of these are true:
   the list is signed and the slice is on it (as today); the stage is `05b`; `SENDBACK_AUTO_MAX` is not 0;
   `tests/loop.sh` (run as the forward gate runs it, against the pre-edge hop state, with the same time limit) exits
   non-zero; there is no `LOOP REFUSED` line; the `FAIL` lines are exactly one, `FAIL  bash tests/mutants.sh`; the
   indented lines after it hold a `log: <path>` line; that file holds at least one `MUTANT  <8 hex>  SURVIVED` line;
   and the number of `EXECUTE X -> GENERATE X` moves in the hop-state history is less than `SENDBACK_AUTO_MAX`.
2. The refusal texts and the stderr line are as in Decisions.
3. The module docstring lists the new edge.
4. Nothing else in `decide()`, `status()` and `accepted()` changes.

### R2. The mutation base (`tests/lib/affected.py`, `tests/lib/mutants.py`)

1. `affected.slice_base(root)` returns `(sha, "")` or `(None, why)`, as `hop_base`. It is `hop_base` unless the hop is
   EXECUTE and the history has `EXECUTE X`, `GENERATE X`, `EXECUTE X` (same stage and slice) up to now; then it is
   the commit that opened the first `EXECUTE X` of that chain.
2. `tests/lib/mutants.py` uses `slice_base` for the mutation base. The manifest is still read from the commit that
   opened this hop. Nothing else changes.

### R3. The report (`tests/patterns.sh`)

1. A commit whose subject starts `cascade: autopilot send back` is an event `git SENDBACK_AUTO`. A commit whose
   subject starts `send back` or `cascade: send back` is still `git SENDBACK`. The header comment says so.

### R4. The run (`commands/barbar.md`, `.claude/commands/barbar.md`, `.opencode/commands/barbar.md`)

1. A new paragraph under `/barbar auto`, the same text in the three copies: the trigger (`bash tests/mutants.sh` the
   only failing goal line, with a survivor), the edge, the log line
   (`python3 tests/lib/decisions.py . autopilot SENDBACK_AUTO "<stage> <slice> — <ids>"`), the commit subject
   (`cascade: autopilot send back …`), the re-GENERATE (oracle side only, every survivor answered), the limit
   (`SENDBACK_AUTO_MAX`, then `AUTOPILOT HALT` with the survivor ids), and that every other red line stays in EXECUTE.
   The human send-back paragraph names `human SENDBACK` as the human kind.

### R5. Docs

1. `USAGE.md` §B32 "Autopilot send-back (t130)": the table of the two kinds, the trigger, `SENDBACK_AUTO_MAX`,
   the kept build and the mutation base, and the report names.

### R6. Release 3.5.23

1. `VERSION` and the three manifests: 3.5.23. A `## 3.5.23` CHANGELOG entry that names `SENDBACK_AUTO`,
   `SENDBACK_AUTO_MAX`, `slice_base` and `cascade: autopilot send back`. `README.md`: the current release and
   `t130 in 3.5.23`.

## In scope this execute

R1 to R6. EXECUTE changes only these files:
`tests/lib/autopilot.py`, `tests/lib/affected.py`, `tests/lib/mutants.py`, `tests/patterns.sh`,
`commands/barbar.md`, `.claude/commands/barbar.md`, `.opencode/commands/barbar.md`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `CHANGELOG.md`,
`README.md`, `docs/cascade/goal.md` and `docs/cascade/regress.md` (`tests/goal.sh reset` carries t129's line).
GENERATE wrote this spec, its critique, the oracle manifest and `tests/ac/t130_autopilot_sendback.sh`.

## Definition of done

- `bash tests/ac/t130_autopilot_sendback.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass. In the suite, t87, t104 and t109 pass unchanged.

## What the user can do when this slice is done

- Sign a list and sleep: a slice whose oracle lets a mutant survive is sent back, gets a stronger oracle and is built
  again, at most `SENDBACK_AUTO_MAX` times, with no human step.
- Read `tests/patterns.sh` and see autopilot send-backs (`git SENDBACK_AUTO`) apart from their own (`git SENDBACK`).

## Acceptance Criteria (Frozen Oracle: `tests/ac/t130_autopilot_sendback.sh`)

- **AC1** under a signed list `05b a, 05b b`, with a stub loop whose only `FAIL` line is the mutants line and whose
  log names `0a1b2c3d SURVIVED` (and `9f8e7d6c KILLED`): `autopilot.py` allows `EXECUTE a -> GENERATE a`, its stderr
  names `0a1b2c3d`, not `9f8e7d6c`, and `send-back 1/2`; the real pre-commit lands the move; status is then
  `next EXECUTE 05b a`; the same move on the last entry (`b`) is allowed.
- **AC2** refused, with `not an autopilot send-back` in the reason: an AC red too; a law omitted; mutants red with no
  survivor; mutants red with no `log:` line; `LOOP REFUSED`; a build failure (mutants green). Also refused: loop
  n/n; no signed list (the real pre-commit refuses it); an off-list hop; a stage-10 entry.
- **AC3** after 2 same-slice moves, a third is refused, naming `SENDBACK_AUTO_MAX` and `0a1b2c3d`; after 1, a second
  is allowed; a committed signed `- SENDBACK_AUTO_MAX: 3` allows a third; `- SENDBACK_AUTO_MAX: 0` refuses the first
  and names `SENDBACK_AUTO_MAX`; a value only in the working tree, or outside `<EDIT>`, does not raise the limit.
- **AC4** `EXECUTE a -> GENERATE b` is refused while the mutants are red and allowed at n/n; after a send-back and a
  close to NONE, status is `next GENERATE 05b a` (not `stale accepted`).
- **AC5** the real `tests/mutants.sh`, with a weak oracle: on an EXECUTE after `EXECUTE a, GENERATE a`, it mutates the
  first EXECUTE's `app.py` lines and names a survivor (exit 1, never `nothing to mutate`); with no send-back it
  mutates the hop's own build; on the next slice's EXECUTE it mutates nothing of slice `a`.
- **AC6** `tests/patterns.sh --root <fixture> --min 1` on two `cascade: autopilot send back …` and two
  `cascade: send back …` commits prints a `git SENDBACK_AUTO` group and a `git SENDBACK` group, and no autopilot
  subject under `git SENDBACK`.
- **AC7** the three `barbar.md` copies name `SENDBACK_AUTO`, `cascade: autopilot send back`, `SENDBACK_AUTO_MAX` and
  `bash tests/mutants.sh`; `USAGE.md` §B32 names those and `human SENDBACK`; `VERSION` is 3.5.23 or later.

Goal `run:` lines: `bash tests/ac/t130_autopilot_sendback.sh` and `bash tests/mutants.sh`.

On the tree before the slice every AC fails (`T130 AC FAILED (7)`). On a scratch clone with a prototype of R1–R3 and
stub docs, every AC passes (`T130 AC all PASS`, about 12 s). The prototype is not part of this hop.

## Out of Scope

Other triggers (the critique, the switch review, stage-10 rows, a red AC); a send-back on stage 10; a change to the
human send-back; a revert or rewind by autopilot; a change to `accepted()`, `status()` or the Stop hook; a
`commit-msg` hook that checks the subject; prompt-hook changes (D1).

## Evidence limits

- The commit subject and the log line are written by the agent. Nothing checks them (no `commit-msg` hook; the log
  is "a record, never a gate"). So `git SENDBACK_AUTO` counts are as true as the agent's subjects. The limit does
  not depend on them: it counts hop-state moves.
- The agent that writes the stronger oracle has seen the build. The oracle may then test what the build does, not
  what the spec asks. The mutants judge only whether the oracle can tell a changed build apart; the human still
  reviews the spec at the end of the list.
- The trigger trusts the loop's `log:` path. A loop run with no log folder (`LOGDIR` empty) prints no `log:` line,
  so it is not a trigger, and the run halts as today.
