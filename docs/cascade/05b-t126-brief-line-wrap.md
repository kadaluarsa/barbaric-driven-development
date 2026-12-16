# 05b — `t126-brief-line-wrap`: no brief line is longer than 1800 characters, and lint proves it

Stage 05b, slice `t126-brief-line-wrap`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t126). Release 3.5.20.

## Summary

A brief is one line `- <slug>: …` at column 0, plus indented continuation lines. Some briefs are one line of more
than 2000 characters. A file-read tool that cuts long lines does not show the end of such a brief: its `Done when`,
its `Out of scope` and its send-back notes. A line gets long in two ways: an agent writes a new brief as one line, and
each send-back adds its note to the same line.

| Fact | Evidence |
|---|---|
| Two live briefs are too long | `awk 'length($0)>1800' docs/cascade/05b-briefs.md` at `dece583`: line 111 t123-oracle-kill-map 2032 characters, line 113 t124-survivor-lessons 1976 |
| They were written long; no send-back grew them | `git log --format='%h %s' -S "t123-oracle-kill-map:" -- docs/cascade/05b-briefs.md` → `7416216 t121 EXECUTE round 2` |
| A send-back grows a line | `05b-briefs-archive.md`: t121 is 6106 characters, three times its first text, with its send-back notes on the same line |
| The instructions that write a new brief ask for no line limit | `.claude/commands/barbar.md:6` "append it to `docs/cascade/05b-briefs.md`"; `USAGE.md:688` "write a one-paragraph brief"; `.claude/hooks/seam.py:265` (the same words) |
| The format already allows continuation lines | `tests/lib/briefs.py:39` `blocks()` and `tests/lib/recall.py:56` read the indented lines that follow the head line; t70-t72 and t126-t128 use them |
| Every brief reader already reads them, or reads only the head line's tag | `briefs.py` `find` and `archive` (`blocks()`); `recall.py` `brief()` joins the block; `oracle.py:166` `bugfix_tagged()` and `diverge.py:34` `tag()` read the tags at the start of the head line; `escalate.py` writes a one-line draft and reads no brief; lesson recall (t107, `tests/patterns.sh --recall`) reads no brief |
| No check stops a long line | `tests/lint.sh` does not read `05b-briefs.md` |

So the fix is a lint check, a wrap of the two live long briefs, and one rule where an agent writes a brief or a
send-back note. The readers need no change; the oracle proves that a wrapped brief and the same brief on one line
give the same result (AC4).

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). It adds two new lines to `product-e2e-gre-pipeline.md`; `tests/doc_parts.sh` finds each
  part by its heading, so the `DOC PARTS` ranges move with the text. On a scratch clone with R1–R5,
  `D1_context_budget.sh --grow 400` gives `BUDGET 24/24`.

## Changes from the brief

- The brief names `05b-briefs.md:108` (t121, 6106 characters), `:112` (t123) and `:116` (t125). At `dece583`,
  `tests/goal.sh reset` (t128's EXECUTE) has moved t121 and t125 to the archive, so the live long briefs are t123
  (2032) and t124 (1976, also over 1800). This slice wraps those two.
- The brief's (d) asks to check `oracle.py:168`, `diverge.py:36` and `escalate.py`, and to fix a reader that reads only
  the first line. None needs a fix (see the Summary table). The oracle keeps that true (AC4).
- The brief's "lesson recall gives the same result" is read as the recall index's brief line (`recall.py` `brief()`),
  which is the reader that shows a brief in the prompt context. Lesson recall (t107) reads no brief.
- The brief's (c) names the pipeline doc. The send-back step that an agent follows is also in `/barbar`
  (`.claude/commands/barbar.md` and its copy `commands/barbar.md`), so both copies get the same rule.
- The brief's (c) names only the send-back note. t123 and t124 got long with no send-back (critic C1), so the
  instructions that write a new brief (`/barbar auto <brief>` and `USAGE.md`) get the rule too. The prompt hook's
  hint (`seam.py:265`) does not change (D1, and prompt-hook changes are out of scope); lint finds a long line that it
  causes.

## Decisions

- **Default taken:** the limit is 1800 characters (Python `len`, not bytes) on any line of
  `docs/cascade/05b-briefs.md`, as the brief says. A continuation line counts too, and so does a line that is not in a
  brief.
- **Default taken:** the check is a new command of the existing helper, `tests/briefs.sh lines`
  (`tests/lib/briefs.py <root> lines`), so it uses `blocks()` to name the brief, and lint calls it. No new file.
- **From the brief:** the check runs in a product too (lint and `tests/lib/` ship). The brief's (a) says lint fails on
  such a line and makes no exception for a product. A product with a longer line gets a red lint after the upgrade;
  the CHANGELOG names the command that shows each line and how to wrap it.
- **Default taken:** the wrap keeps the words and their order; spaces between words become one space. Continuation
  lines have two spaces in front and are at most 120 characters, as the other briefs.
- **Default taken:** the oracle proves "the same words" from git history (the step that wraps each brief), not from
  pinned words, so a later edit of t123 or t124 does not make this slice's regression line red (critic C6).
- The archive does not change (the brief, and I18: an archived brief is kept verbatim).

## Before vs after

```mermaid
flowchart LR
  N[a new brief] --> B[written as one line]
  A[send-back note] --> B2[added to the brief's one line]
  B --> C[line grows past 1800 characters]
  B2 --> C
  C --> D[a file-read tool cuts the line: Done when and Out of scope are not read]
  C --> E[lint: clean]
```

```mermaid
flowchart LR
  N[a new brief] --> B[head line and indented continuation lines]
  A[send-back note] --> B2[its own indented continuation line under the brief]
  B --> C[each line at most 1800 characters]
  B2 --> C
  F[a line over 1800 characters] --> G[tests/briefs.sh lines: BRIEF path:line slug length]
  G --> H[tests/lint.sh red, also in fast mode: the farm and pre-push are red]
  C --> I[find, archive and recall join the continuation lines]
  C --> J[the bug-fix and diverge tag readers read the head line, as before]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| `tests/briefs.sh lines` in lint | an agent reads each brief whole, also its end and its send-back notes | a human who pastes a long brief must wrap it; about 0.1 s more lint |
| Wrap of t123 and t124 | the two live long briefs are readable now | none: the same words |
| The rule where a brief or a send-back note is written | a new brief and a send-back note do not make a long line | none |

## Requirements

### R1. `tests/briefs.sh lines` (`tests/lib/briefs.py`)

1. `tests/lib/briefs.py <root> lines` reads `docs/cascade/05b-briefs.md` under `<root>`. For each line longer than 1800
   characters it prints one line:
   `BRIEF   docs/cascade/05b-briefs.md:<line>: <slug> is <n> characters on one line (max 1800); wrap it into indented continuation lines`.
   `<slug>` is the brief that holds the line (its head line or a continuation line, from `blocks()`), or
   `(not a brief)`.
2. It exits 1 when it printed a line, else 0 with no output. With no briefs file it exits 0 with no output.
   Any other command line (no command, an unknown command, `lines` with an extra argument) prints a usage that
   names `lines` to stderr and exits 64, and does not run the check.
3. `tests/briefs.sh` and the usage text name the new command.

### R2. `tests/lint.sh`

1. Before the last line, add `python3 -B "$ROOT/tests/lib/briefs.py" "$ROOT" lines || fail=1`, with a comment that
   says why. Lint calls the helper in `tests/lib/`, as it calls `tests/lib/workflow_yaml.sh`: a repo with `tests/lib/`
   and no `tests/briefs.sh` (the fixture of `tests/enforcement.sh` T48) must still lint clean. On a scratch clone, a
   call through `tests/briefs.sh` made T48 fail with `tests/briefs.sh: No such file or directory`.
2. It runs in fast mode too: `CASCADE_FAST=1` (pre-push) only makes the shell-dialect file set smaller.

### R3. The live long briefs (`docs/cascade/05b-briefs.md`)

1. Wrap t123-oracle-kill-map and t124-survivor-lessons into a head line and indented continuation lines (two spaces in
   front, at most 120 characters), with the same words in the same order. No other brief changes.

### R4. Where an agent writes a brief or a send-back note

1. `docs/cascade/product-e2e-gre-pipeline.md`: after the line `- Human says send-back …`, add a new bullet: the
   send-back note goes under the slice's brief as its own indented continuation line, never on the brief's first line,
   and lint refuses a line over 1800 characters.
2. The same doc, GENERATE output shape: after the line `Reply with \`approved, execute stage N\` or \`send back:\` plus
   notes.`, add a new line: the agent writes a send-back note under the slice's brief as its own indented continuation
   line.
3. No line of the pipeline doc changes or goes: `tests/ac/t102_doc_disclosure.sh` AC4 (a regression line) refuses a
   changed line (critic C3).
4. `.claude/commands/barbar.md` and `commands/barbar.md`, the send-back step: the reason goes under the slice "as its
   own indented continuation line". The `auto <brief>` step: a new brief is a head line `- <slug>:` and indented
   continuation lines, no line over 1800 characters. The two copies stay identical.
5. `USAGE.md`, "When the human asks for a feature": the same rule for a new brief. `USAGE.md` §B21: document
   `bash tests/briefs.sh lines` and that lint runs it.

### R4b. Readers

1. No change to `briefs.py` `find` / `archive`, `recall.py`, `oracle.py`, `diverge.py` or `escalate.py`.

### R5. Release 3.5.20

1. `VERSION` and the three manifests: 3.5.20.
2. A `## 3.5.20` CHANGELOG entry that names `tests/briefs.sh lines`, `tests/lint.sh`, `1800` and the continuation
   line, and says what a product with a long line must do.
3. `README.md`: the current release and `t126 in 3.5.20`.

### Files this slice changes

`tests/lib/briefs.py`, `tests/briefs.sh`, `tests/lint.sh`, `docs/cascade/05b-briefs.md`,
`docs/cascade/product-e2e-gre-pipeline.md`, `.claude/commands/barbar.md`, `commands/barbar.md`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `CHANGELOG.md`,
`README.md`, `docs/cascade/goal.md`, and this slice's docs in `docs/cascade/`.

## In scope this execute

R1 to R5.

## Definition of done

- `bash tests/ac/t126_brief_line_wrap.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` (with the t102 and t107 suites) and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.
- After `LOOP n/n`, EXECUTE commits and pushes `feature/canvas`; `control-line` and `pack-self-check` pass on GitHub.

## What the user can do when this slice is done

- Read any live brief whole with a tool that cuts long lines.
- Get a red lint, with the slug and the length, when a brief line is too long.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t126_brief_line_wrap.sh`)

- **AC1** `tests/lib/briefs.py <root> lines` on fixtures: an 1801-character brief at line 5 gives exactly one line with
  `docs/cascade/05b-briefs.md:5:`, `fx-long` and `1801`, and exit 1; 1800 characters, the same 1801 text wrapped, and
  no file give no output and exit 0; 1800 two-byte characters pass and 1801 fail (characters, not bytes); an
  1801-character continuation line names its own brief and line; two long briefs and a long non-brief line give three
  lines, and the non-brief line says `(not a brief)`; no command, `bogus` and `lines extra` each print a usage that
  names `lines` and exit 64, with no `BRIEF` line; `bash tests/briefs.sh lines` is a command.
- **AC2** `tests/lint.sh` on a copy of this tree: clean; with an 1801-character brief line added: red, naming `fx-lint`
  and `1801`, and red in fast mode (`CASCADE_FAST=1`) too; with the same brief wrapped: clean.
- **AC3** this tree: no line of `docs/cascade/05b-briefs.md` over 1800 characters; `bash tests/briefs.sh lines` exits
  0; the step that wrapped t123 and t124 (a commit on the ancestry path after `c31ccc1`, or the working tree after
  `HEAD`) kept the words of every brief that is on both sides of it, and the wrapped lines are at most 120 characters.
  A later edit of a brief is not checked. When `c31ccc1` is not in the clone, the word check is skipped (CI clones
  with `fetch-depth: 0`).
- **AC4** a `[bug-fix]` brief and a `[diverge 4]` brief, on one line and wrapped, in two git fixtures: `find` gives the
  same result, the recall index line is the same, `bugfix_tagged` and `tag` give `True` and `4`; `archive` moves the
  closed brief whole (all its continuation lines) and leaves the open ones.
- **AC5** the pipeline doc has a new bullet at the send-back step and a new line in the GENERATE output shape that say
  "continuation line", and no line of it changed since `c31ccc1`; both `barbar.md` copies say it at the send-back step
  and at `auto <brief>` (with `1800`), and are identical; `USAGE.md` says it for a new brief (with `1800`) and
  documents `bash tests/briefs.sh lines`.
- **AC6** release 3.5.20.

Goal `run:` lines: `bash tests/ac/t126_brief_line_wrap.sh` and `bash tests/mutants.sh`.

On the tree before the slice, AC1, AC2, AC3, AC5 and AC6 fail (`T126 AC FAILED (5)`); AC4 passes, because the
readers already read continuation lines — it guards that. On a scratch clone with R1–R5 applied, every AC passes and
`tests/ac/t102_doc_disclosure.sh` passes. AC3's red twins, each on that clone: a word changed in the wrapped t123, a
word changed in another brief, and a wrap at 1000 characters — each makes AC3 fail. After the wrap is committed, AC3
passes, and it still passes after a later in-place edit of t123.

## Send-back 2026-12-16

EXECUTE reached `LOOP 4/6`. `tests/mutants.sh` (and the t109 line in `tests/regress.sh`, which runs it) found three
survivors in `tests/lib/briefs.py`: 797a9868 (`and` to `or` at `:181`: `lines extra` and an unknown command ran the
check and exited 0) and 519fafe3, 10e9d7e6 (the usage lines at `:170` and `:193` deleted). The oracle did not check
the usage paths. The human chose a send-back over signing them equivalent (`.cascade/decisions.log`, SENDBACK). This
round adds R1.2's last sentence and AC1 (j). The build does not change. On a scratch clone with the same build, the
oracle gives `T126 AC all PASS`, and the 797a9868 mutant, made by hand, fails AC1.

## Out of Scope

Wrapping the archive or other docs; a limit on the archive's lines; a change to a brief reader; a limit on other
files; prompt-hook changes (D1), so `seam.py`'s brief hint stays as it is.

## Evidence limits

- The 1800 limit is the brief's number. The cut-off of a given file-read tool may be different; 1800 leaves room
  under the 2000 that cut the briefs named in the evidence.
- AC2 runs lint on a copy of the tree with no `.git`; in fast mode lint then falls back to the full file set, and the
  briefs check does not depend on git in either mode.
- An archived brief can keep a line over 1800 characters (the archive is verbatim). A send-back note under it goes on
  its own new line, so the agent that writes it does not need to read the end of the long line.
