# 05b — `t137-lesson-retire`: a lesson whose check shipped leaves recall

Stage 05b, slice `t137-lesson-retire`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t137). Release 3.5.30.
Source: an external review of the pack (2026-12-19), claim 3.
Spec v2: answers the critique C1–C10 (`docs/cascade/05b-t137-lesson-retire-critique.md`).

## Summary

t110 marks a lesson `ESCALATE` when a prompt line does not stop its event, and `--propose` drafts a brief for a check
that refuses the event. Nothing connects the shipped check back to the lesson. The lesson stays in recall
(`seam.py` `lessons_line`) after a check already refuses the event, and it costs D1 bytes on every hop of its scope.
This slice lets the human add `| check: <command>` to a lesson when the check ships. `tests/patterns.sh` marks that
lesson `COMPILED` when the command's file is a regular file at HEAD. `--recall` leaves a `COMPILED` lesson out.
`--propose` prints `RETIRE L<n>` for a `COMPILED` lesson with no event after the human signed its `check:` field, so
the human can delete the line. The script runs no check and never edits `lessons.md` (B24).

| Fact | Evidence |
|---|---|
| A lesson is one line; the parser takes everything after `do: ` as the sentence | `tests/patterns.sh` `LINE` (`… \| do: (.+)$`) |
| Recall skips `SETTLED` and `NO MATCH` lessons, keeps at most 3, at most 400 bytes | `tests/patterns.sh` (`# ---- recall (t107)`) |
| The prompt hook shows the recall line on every prompt of the hop, and drops a line over 400 bytes | `.claude/hooks/seam.py` `lessons_line` |
| `ESCALATE` and `BRIEF` come from `tests/lib/escalate.py`; it imports only `__future__` and makes no write, process or network call (t110 AC4) | `tests/lib/escalate.py`, `tests/ac/t110_lesson_escalation.sh` |
| `tests/mutants.sh` does not mutate the body of a shell heredoc, so the Python in `tests/patterns.sh` is not mutated | `tests/lib/mutants.py` `prose_rows` (the `sh` family) |
| Every `LESSON` line is human-owned: the pre-commit hook and `hop_guard` ask for a signature | `.githooks/pre-commit:214`, `.claude/hooks/hop_guard.py:471` |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change `.claude/hooks/seam.py`. A
  `COMPILED` lesson leaves recall, so a longer lesson can take its place (C2); the recall line keeps its 400-byte cap
  and seam's own cap, and D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The form: `LESSON L<n>: <actor> <verdict> "<prefix>" \| scope: <s> \| since: <day> \| do: <sentence> \| check: <command>`. `check:` is optional and is always the last field. The parser splits at the last ` \| check:` (the command after it is stripped; it may be empty, which is malformed). The `do:` sentence keeps its 160-character limit without the `check:` part. The split stays in `tests/patterns.sh`, so `--recall` never shows ` \| check:`. | Brief (a). The human adds the field when the check ships. A line with no `check:` parses as before. |
| 2 | The check's path is the first word of the command that is not `bash`, `sh`, `python3`, `python` or `env`, and does not start with `-`. An empty command, no such word, an absolute path, or a path with a `..` part: the line is malformed (`check: names no path in the repository`). | Brief (b): "the command exists in the tree (a test file or script path)". A path outside the repository proves nothing about the repository. |
| 3 | `COMPILED`: `git ls-tree HEAD -- <path>` gives one entry, type `blob`, mode `100644` or `100755`. A symbolic link (`120000`, C8), a directory, a file that is only in the working tree, or a git call that fails: not `COMPILED`. | A check that is not committed has not shipped. When the script cannot tell, the lesson stays in recall (the safe side: more advice, never less). |
| 4 | The report line of a `COMPILED` lesson keeps its numbers and shows `COMPILED` in place of the mark: `LESSON L<n>  <actor> <verdict>  before: …  after: …  COMPILED`. A lesson whose check is not `COMPILED` keeps its mark and adds `  check: <path> not in the tree`. A lesson with no `check:` prints as before. | The human sees which lessons a check replaced, and which `check:` names no committed file. |
| 5 | `--recall` leaves a `COMPILED` lesson out, before the 3-lesson and 400-byte limits. A lesson whose check is not `COMPILED` stays in recall as before. With no `tests/lib/escalate.py`, no lesson is `COMPILED` and recall works (t110 AC3). | Brief (b). |
| 6 | A `COMPILED` lesson never prints `ESCALATE`, and `--propose` drafts no `BRIEF` for it. USAGE.md B29 says so. | Its check already shipped; a brief for a second check is noise. |
| 7 | `--propose` prints, after `BRIEFS: k`, one `RETIRE` line per `COMPILED` lesson, in id order, then `RETIRES: k`: `RETIRE L<n>  check: <path> since <day> (<short hash>)  no event after it — a human may delete the line from docs/cascade/lessons.md`. The start is the signing commit: the oldest commit of `docs/cascade/lessons.md` whose diff adds a line `LESSON L<n>: … \| check: …` (`git log --reverse --format='%h %at' -G '^LESSON L<n>: .*[\|] check:' -- docs/cascade/lessons.md`, the first row); a later edit of the same line does not move it (C6). A `RETIRE` needs all of: `.cascade/decisions.log` readable; at least 3 hops of the lesson's scope that start at or after the signing commit's author time; no event that the lesson's measure counts (its scope's hops) at or after that time. A lesson with no signing commit (the field is not committed), or any of these false: no `RETIRE`. | Brief (c). C1: a check's file can be older than the check that refuses the event; the human's `check:` signature is the claim "this check now refuses it". C4: no log, or too few hops, is no evidence of a quiet period. 3 hops: the escalate rule's window (t110). The script proposes; the human deletes (B24). |
| 8 | The script reads only. It runs no check command, and writes no file. | Brief: "runs nothing". B24. |
| 9 | The rules are pure functions in `tests/lib/escalate.py`: `check_path(cmd)`, `compiled(ls_tree_rows)`, `signed(log_rows)` (the oldest `(hash, time)`), `retire(log_ok, hops_after, events_after)`, `retire_line(lid, path, day, hash)`. `tests/patterns.sh` makes the git calls and passes their output. The module keeps its t110 limits: it imports only `__future__`; no write, process or network call. | C5: `tests/mutants.sh` mutates a module, not a heredoc. `escalate.py` is already a shipped, allow-listed, lesson module (T69). |

## Before vs after

```mermaid
flowchart LR
  subgraph before
    L1[LESSON L2 ... do: X] --> R1[recall: L2 X on every hop of its scope]
    C1[a check ships] -.no link.-> R1
  end
  subgraph after
    L2[LESSON L2 ... do: X / check: bash tests/ac/tN.sh] --> P{tests/ac/tN.sh a regular file at HEAD?}
    P -->|yes| K[COMPILED: out of recall, no ESCALATE, no BRIEF]
    P -->|no, or git cannot tell| N[as before; the report adds: check: path not in the tree]
    K --> E{log readable, 3+ scope hops since the check: field was signed?}
    E -->|no| S0[no RETIRE: no evidence]
    E -->|yes| Q{an event in scope since then?}
    Q -->|no| RT[--propose: RETIRE L2 — the human may delete the line]
    Q -->|yes| S[stays COMPILED, no RETIRE]
  end
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| `check:` field | the lesson names what replaced it | one more field for the human to sign |
| `COMPILED` out of recall | the lesson stops costing bytes on every hop of its scope | a check that is committed but broken also removes the line; the script does not run it (brief) |
| `RETIRE` from the signing commit | the human sees which lines are safe to delete, from the day they said the check works | a field signed late delays `RETIRE`; the human still deletes by hand |

## Requirements

### R1. `tests/lib/escalate.py`

- The five functions of Decision 9. Update the module docstring. No new import.

### R2. `tests/patterns.sh`

- The parser: the optional `check:` field (Decisions 1 and 2), malformed reasons.
- `COMPILED` (Decision 3), the report line (Decision 4), recall (Decision 5), no `ESCALATE` or `BRIEF` (Decision 6),
  `RETIRE` and `RETIRES:` under `--propose` (Decision 7). The git calls stay here. Update the header comment.

### R3. Docs

- `USAGE.md`: a new section `### B37. Retiring a lesson (t137)`: the field, `COMPILED`, recall, `RETIRE` and its
  evidence rule, what the script does not do. B24 and B25 name B37 in one line each; B29 says a `COMPILED` lesson
  does not escalate (C10).
- `docs/cascade/lessons.md`'s header text (not a `LESSON` line) names the optional `check:` field.

### R4. Release 3.5.30

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.30**" and `t137 in 3.5.30` in the release list), `CHANGELOG.md` (a 3.5.30
  entry that names t137).

## In scope this execute

R1 to R4. EXECUTE changes only these files: `tests/lib/escalate.py`, `tests/patterns.sh`, `USAGE.md`,
`docs/cascade/lessons.md` (header text only), `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `README.md`, `CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`
(`tests/goal.sh reset`). GENERATE wrote this spec, its critique, the oracle manifest and
`tests/ac/t137_lesson_retire.sh`. No `LESSON` line, law, law shard or `tests/inv/` file changes.
`.claude/hooks/seam.py` does not change.

## Definition of done

- `bash tests/ac/t137_lesson_retire.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t104_pattern_report.sh`, `bash tests/ac/t106_lessons.sh`, `bash tests/ac/t107_lesson_recall.sh` and
  `bash tests/ac/t110_lesson_escalation.sh` pass unchanged.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Ship a check for an escalated lesson, add `| check: bash tests/ac/<file>.sh` to the lesson, and see it leave the
  prompt on the next hop.
- Run `bash tests/patterns.sh --propose` and delete the lines it marks `RETIRE`.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t137_lesson_retire.sh`)

A fixture repository: 12 GENERATE hops (2026-02-01 to 12) and one EXECUTE hop (2026-02-13), a decisions log, check
files and `lessons.md` commits on known days. Every run starts in the fixture directory (C9).

- **AC1** a lesson with `check: bash tests/ac/chk1.sh` and the file committed: the report line ends `COMPILED`, with
  the same numbers as a lesson of the same events without `check:`.
- **AC2** `--recall GENERATE`: the `COMPILED` lesson is absent; a lesson of the same scope with no `check:` is there.
- **AC3** `check:` names a file not in the tree, a file only in the working tree, and a directory: each stays in
  recall (the sentence only, no `check:` text), keeps its mark, and its report line adds `check: <path> not in the
  tree`. **AC3b** a committed dangling symbolic link: the same (C8).
- **AC4** `--propose` on the committed `lessons.md`:
  - `RETIRE L2  check: tests/ac/chk2.sh since 2026-02-08 (<h>)  no event after it — …` with `<h>` the commit that
    signed L2's field on 2026-02-08 — not the file's older first commit (2026-02-02, an event after it, C1) and not
    a later edit of the line (2026-02-09, C6). An EXECUTE-hop event on 2026-02-13 is outside L2's scope (C6).
  - No `RETIRE L1` (an event after its signing), no `RETIRE L10` (1 hop of its scope after its signing, C4).
  - `RETIRES: 1`, then the last line is `PATTERNS:`; without `--propose` no `RETIRE` line.
  - **AC4b** `.cascade/decisions.log` moved away: `RETIRES: 0` (C4).
- **AC5** an escalating lesson L7 with a committed `check:` and the same lesson L8 without: `ESCALATE L8`, no
  `ESCALATE L7`; `--propose` prints a `BRIEF  - lesson-l8-check:` line and no `lesson-l7` brief (C7); `BRIEFS: 1`.
- **AC6** malformed: `check:` empty, `check: bash`, `check: /abs/x.sh`, `check: bash ../x.sh`: each is
  `LESSON ?  malformed: … check: names no path in the repository`. A `do:` of 150 characters with a `check:` is not
  malformed (the limit is on the sentence).
- **AC7** the parse: `check: python3 -B tests/lib/x.py --flag` takes `tests/lib/x.py`: `COMPILED`.
- **AC8** read only: the fixture's files and git state do not change after every mode, run from the fixture
  directory; a `check:` command that would write a marker file is not run (C9).
- **AC9** every git call except `git log` fails (a shim on `PATH`): the check's path cannot be read at HEAD, so the
  lesson with `check:` stays in recall; exit 0 (C3: this is the case Decision 3 names; a HEAD that is gone also loses
  the hop history, and then recall shows no lesson at all, as before).
- **AC10** release 3.5.30 or later in `VERSION`, the three manifests and README, and `t137 in 3.5.30` in README's
  release list; USAGE.md has `### B37. Retiring a lesson (t137)` with `check:`, `COMPILED` and `RETIRE`; B24 and B25
  name B37; B29 names `COMPILED`; `lessons.md`'s header names `check:`; CHANGELOG's 3.5.30 entry names t137 (C10).

AC8 and AC9 pass before the slice (guards). Every other AC fails before the slice. A scratch prototype of R1 and
R2 (not committed) passed AC1 to AC9 and kept t104, t106 and t110 green (`escalate.py` still imports only
`__future__`); t107 needs release 3.5.6 in the history, which the scratch copy has not, and runs in the loop.

## Out of Scope

- Writing the check; running the check; deleting the line (brief).
- Changing `.claude/hooks/seam.py`, or any `LESSON` line in this repo.

## Evidence limits

- `COMPILED` proves that a regular file is committed, not that it refuses the event. The human signs `check:`; that
  signature is the claim.
- `RETIRE` uses the events the pack logged. An event the log does not see does not stop a `RETIRE`.
