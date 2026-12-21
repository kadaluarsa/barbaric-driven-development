# 05b — `t137-lesson-retire`: a lesson whose check shipped leaves recall

Stage 05b, slice `t137-lesson-retire`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t137). Release 3.5.30.
Source: an external review of the pack (2026-12-19), claim 3.

## Summary

t110 marks a lesson `ESCALATE` when a prompt line does not stop its event, and `--propose` drafts a brief for a check
that refuses the event. Nothing connects the shipped check back to the lesson. The lesson stays in recall
(`seam.py` `lessons_line`) after a check already refuses the event, and it costs D1 bytes on every hop of its scope.
This slice lets the human add `| check: <command>` to a lesson when the check ships. `tests/patterns.sh` marks that
lesson `COMPILED` when the command's file is in the tree at HEAD. `--recall` leaves a `COMPILED` lesson out.
`--propose` prints `RETIRE L<n>` for a `COMPILED` lesson with no event after the first commit of its check, so the
human can delete the line. The script runs no check and never edits `lessons.md` (B24).

| Fact | Evidence |
|---|---|
| A lesson is one line; the parser takes everything after `do: ` as the sentence | `tests/patterns.sh` `LINE` (`… \| do: (.+)$`) |
| Recall skips `SETTLED` and `NO MATCH` lessons, keeps at most 3, at most 400 bytes | `tests/patterns.sh` (`# ---- recall (t107)`) |
| The prompt hook shows the recall line on every prompt of the hop | `.claude/hooks/seam.py` `lessons_line` |
| `ESCALATE` and `BRIEF` come from `tests/lib/escalate.py`, per measured lesson | `tests/patterns.sh` (`escalate(b, a, hb, ha)`) |
| Every `LESSON` line is human-owned: the pre-commit hook and `hop_guard` ask for a signature | `.githooks/pre-commit:214`, `.claude/hooks/hop_guard.py:471` |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change `.claude/hooks/seam.py`.
  Recall output can only lose lessons. D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The form: `LESSON L<n>: <actor> <verdict> "<prefix>" \| scope: <s> \| since: <day> \| do: <sentence> \| check: <command>`. `check:` is optional and is always the last field. The parser splits at the last ` \| check:` (the command after it is stripped; it may be empty, which is malformed). The `do:` sentence keeps its 160-character limit without the `check:` part. | Brief (a). The human adds the field when the check ships. A line with no `check:` parses as before. |
| 2 | The check's path is the first word of the command that is not `bash`, `sh`, `python3`, `python` or `env`, and does not start with `-`. An empty command, no such word, an absolute path, or a path with a `..` part: the line is malformed (`check: names no path in the repository`). | Brief (b): "the command exists in the tree (a test file or script path)". A path outside the repository proves nothing about the repository. |
| 3 | `COMPILED`: the path is a file (a blob) at HEAD (`git cat-file -t HEAD:<path>` is `blob`). A working-tree file that is not committed, a directory, or a HEAD that cannot be read: not `COMPILED`. | A check that is not committed has not shipped. When the script cannot tell, the lesson stays in recall (the safe side: more advice, never less). |
| 4 | The report line of a `COMPILED` lesson keeps its numbers and shows `COMPILED` in place of the mark: `LESSON L<n>  <actor> <verdict>  before: …  after: …  COMPILED`. A lesson whose check is not in the tree keeps its mark and adds `  check: <path> not in the tree`. A lesson with no `check:` prints as before. | The human sees which lessons a check replaced, and which `check:` names a file that is not there. |
| 5 | `--recall` leaves a `COMPILED` lesson out, before the 3-lesson and 400-byte limits. A lesson whose check is not in the tree stays in recall as before. | Brief (b). Recall can only get shorter: D1 holds. |
| 6 | A `COMPILED` lesson never prints `ESCALATE`, and `--propose` drafts no `BRIEF` for it. | Its check already shipped; a brief for a second check is noise. |
| 7 | `--propose` prints, after `BRIEFS: k`, one line per `COMPILED` lesson with no event after its check's first commit, in id order: `RETIRE L<n>  check: <path> since <day> (<short hash>)  no event after it — a human may delete the line from docs/cascade/lessons.md`, then `RETIRES: k`. The first commit is the oldest commit that adds the path (`git log --diff-filter=A --format=%h %at -- <path>`, the last row). The events are the ones the lesson's measure counts (its scope's hops), with a time at or after the author time of that commit. A path whose first commit cannot be read: no `RETIRE`. | Brief (c). The script proposes; the human deletes (B24). |
| 8 | The script reads only. It runs no check command, and writes no file. | Brief: "runs nothing". B24. |

## Before vs after

```mermaid
flowchart LR
  subgraph before
    L1[LESSON L2 ... do: X] --> R1[recall: L2 X on every hop of its scope]
    C1[a check ships] -.no link.-> R1
  end
  subgraph after
    L2[LESSON L2 ... do: X / check: bash tests/ac/tN.sh] --> P{tests/ac/tN.sh a blob at HEAD?}
    P -->|yes| K[COMPILED: out of recall, no ESCALATE]
    K --> Q{an event after the check's first commit?}
    Q -->|no| RT[--propose: RETIRE L2 — the human may delete the line]
    Q -->|yes| S[stays COMPILED, no RETIRE]
    P -->|no| N[as before, report adds: check: path not in the tree]
  end
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| `check:` field | the lesson names what replaced it | one more field for the human to sign |
| `COMPILED` out of recall | fewer bytes on every hop of the scope (D1) | a check that is in the tree but broken also removes the line; the script does not run it (brief) |
| `RETIRE` proposal | the human sees which lines are safe to delete | the human still deletes by hand |

## Requirements

### R1. `tests/patterns.sh`

- The parser: the optional `check:` field (Decisions 1 and 2), malformed reasons.
- `COMPILED` (Decision 3), the report line (Decision 4), recall (Decision 5), no `ESCALATE` or `BRIEF` (Decision 6),
  `RETIRE` and `RETIRES:` under `--propose` (Decision 7). Update the header comment.

### R2. Docs

- `USAGE.md`: a new section `### B37. Retiring a lesson (t137)`: the field, `COMPILED`, recall, `RETIRE`, what the
  script does not do. B24 and B25 point to it in one line each.
- `docs/cascade/lessons.md`'s header text (not a `LESSON` line) names the optional `check:` field.

### R3. Release 3.5.30

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.30**" and `t137 in 3.5.30` in the release list), `CHANGELOG.md` (a 3.5.30
  entry that names t137).

## In scope this execute

R1 to R3. EXECUTE changes only these files: `tests/patterns.sh`, `USAGE.md`, `docs/cascade/lessons.md` (header text
only), `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
`README.md`, `CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md` (`tests/goal.sh reset`). GENERATE wrote
this spec, its critique, the oracle manifest and `tests/ac/t137_lesson_retire.sh`. No `LESSON` line, law, law shard or
`tests/inv/` file changes. `tests/lib/escalate.py` and `.claude/hooks/seam.py` do not change.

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

A fixture repository: GENERATE hops, a decisions log, lessons, and check files committed on known days.

- **AC1** a lesson with `check: bash tests/ac/chk.sh` and the file committed: the report line ends `COMPILED`, with
  the same numbers as the line without `check:`.
- **AC2** `--recall GENERATE`: the `COMPILED` lesson is absent; a lesson of the same scope with no `check:` is there.
- **AC3** `check:` names a file not in the tree, a file only in the working tree, and a directory: each stays in
  recall, keeps its mark, and its report line adds `check: <path> not in the tree`.
- **AC4** `--propose`: `RETIRE L<n>` for the `COMPILED` lesson with no event after its check's first commit, with the
  path, the day and the short hash; no `RETIRE` for a `COMPILED` lesson with an event after that commit; then
  `RETIRES: k`. Without `--propose`: no `RETIRE` line.
- **AC5** an `ESCALATE`-worthy lesson with a committed `check:`: no `ESCALATE` line and no `BRIEF`; the same lesson
  without `check:` escalates.
- **AC6** malformed: `check:` empty, `check: bash`, `check: /abs/x.sh`, `check: bash ../x.sh`: each is
  `LESSON ?  malformed: … check: names no path in the repository`. A `do:` of 150 characters with a `check:` is not
  malformed (the limit is on the sentence).
- **AC7** the parse: `check: python3 -B tests/lib/x.py --flag` takes `tests/lib/x.py`; the `do:` sentence in recall
  never holds ` | check:`.
- **AC8** read only: the fixture's files and git state do not change after every mode; a `check:` command that would
  write a marker file is not run.
- **AC9** a HEAD that cannot be read (`.git/HEAD` moved away) with `--recall`: the lesson with `check:` stays in recall;
  exit 0.
- **AC10** release 3.5.30 or later in `VERSION`, the three manifests and README; USAGE.md has
  `### B37. Retiring a lesson (t137)` with `check:`, `COMPILED` and `RETIRE`; CHANGELOG's 3.5.30 entry names t137.

AC8 and AC9 pass before the slice (guards). Every other AC fails before the slice. A scratch prototype of R1 (not
committed) passed AC1 to AC9 and kept t104, t106 and t110 green; t107 needs release 3.5.6 in the history, which the
scratch copy has not, and runs in the loop.

## Out of Scope

- Writing the check; running the check; deleting the line (brief).
- Changing `tests/lib/escalate.py`, `.claude/hooks/seam.py`, or any `LESSON` line in this repo.

## Evidence limits

- `COMPILED` proves that a file is committed, not that it refuses the event. The human signs `check:`; that signature is
  the claim.
- `RETIRE` uses the events the pack logged. An event the log does not see does not stop a `RETIRE`.
