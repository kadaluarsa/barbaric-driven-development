# 05b — `t126-brief-line-wrap`: no brief line is longer than 1800 characters, and lint proves it

Stage 05b, slice `t126-brief-line-wrap`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t126). Release 3.5.20.

## Summary

A brief is one line `- <slug>: …` at column 0, plus indented continuation lines. Some briefs are one line of more
than 2000 characters. A file-read tool that cuts long lines does not show the end of such a brief: its `Done when`,
its `Out of scope` and its send-back notes. Each send-back adds its note to the same line, so the line grows.

| Fact | Evidence |
|---|---|
| Two live briefs are too long | `awk 'length($0)>1800' docs/cascade/05b-briefs.md` at `dece583`: line 111 t123-oracle-kill-map 2032 characters, line 113 t124-survivor-lessons 1976 |
| The archive has longer ones | `05b-briefs-archive.md:765,769-774`: t113, t117-t121, t125, 2023 to 6106 characters (t121 tripled with its send-backs) |
| The format already allows continuation lines | `tests/lib/briefs.py:39` `blocks()` and `tests/lib/recall.py:56` read the indented lines that follow the head line; t70-t72 and t126-t128 use them |
| Every brief reader already reads them, or reads only the head line's tag | `briefs.py` `find` and `archive` (`blocks()`); `recall.py` `brief()` joins the block; `oracle.py:166` `bugfix_tagged()` and `diverge.py:34` `tag()` read the tags at the start of the head line; `escalate.py` writes a one-line draft and reads no brief; lesson recall (t107, `tests/patterns.sh --recall`) reads no brief |
| No check stops a long line | `tests/lint.sh` does not read `05b-briefs.md` |

So the fix is a lint check, a wrap of the two live long briefs, and one rule in the send-back step. The readers need no
change; the oracle proves that a wrapped brief and the same brief on one line give the same result (AC4).

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook. The text
  added to `product-e2e-gre-pipeline.md` goes on existing lines, so the `DOC PARTS` line ranges do not move.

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

## Decisions

- **Default taken:** the limit is 1800 characters (Python `len`, not bytes) on any line of
  `docs/cascade/05b-briefs.md`, as the brief says. A continuation line counts too, and so does a line that is not in a
  brief.
- **Default taken:** the check is a new command of the existing helper, `tests/briefs.sh lines`
  (`tests/lib/briefs.py <root> lines`), so it uses `blocks()` to name the brief, and lint calls it. No new file.
- **Default taken:** the check runs in a product too (lint and `tests/lib/` ship). A product with a longer line gets a
  red lint after the upgrade; the CHANGELOG says how to wrap it.
- **Default taken:** the wrap keeps the words and their order; spaces between words become one space. Continuation
  lines have two spaces in front and are at most 120 characters, as the other briefs.
- The archive does not change (the brief, and I18: an archived brief is kept verbatim).

## Before vs after

```mermaid
flowchart LR
  A[send-back note] --> B[appended to the brief's one line]
  B --> C[line grows past 2000 characters]
  C --> D[a file-read tool cuts the line: Done when and Out of scope are not read]
  C --> E[lint: clean]
```

```mermaid
flowchart LR
  A[send-back note] --> B[its own indented continuation line under the brief]
  B --> C[each line at most 1800 characters]
  F[a line over 1800 characters] --> G[tests/briefs.sh lines: BRIEF path:line slug length]
  G --> H[tests/lint.sh red, so the farm and pre-push are red]
  C --> I[every reader joins the continuation lines: find, archive, recall, tags]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| `tests/briefs.sh lines` in lint | an agent reads each brief whole, also its end and its send-back notes | a human who pastes a long brief must wrap it; about 0.1 s more lint |
| Wrap of t123 and t124 | the two live long briefs are readable now | none: the same words |
| Send-back note on its own continuation line | a brief no longer grows on one line with each send-back | none |

## Requirements

### R1. `tests/briefs.sh lines` (`tests/lib/briefs.py`)

1. `tests/lib/briefs.py <root> lines` reads `docs/cascade/05b-briefs.md` under `<root>`. For each line longer than 1800
   characters it prints one line:
   `BRIEF   docs/cascade/05b-briefs.md:<line>: <slug> is <n> characters on one line (max 1800); wrap it into indented continuation lines`.
   `<slug>` is the brief that holds the line (its head line or a continuation line, from `blocks()`), or
   `(not a brief)`.
2. It exits 1 when it printed a line, else 0 with no output. With no briefs file it exits 0 with no output.
3. `tests/briefs.sh` and the usage text name the new command.

### R2. `tests/lint.sh`

1. Before the last line, add `bash "$ROOT/tests/briefs.sh" lines || fail=1`, with a comment that says why.

### R3. The live long briefs (`docs/cascade/05b-briefs.md`)

1. Wrap t123-oracle-kill-map and t124-survivor-lessons into a head line and indented continuation lines (two spaces in
   front, at most 120 characters), with the same words in the same order. No other brief changes.

### R4. The send-back rule

1. `docs/cascade/product-e2e-gre-pipeline.md`, the line `- Human says send-back …`: add that the send-back note goes
   under the slice's brief as its own indented continuation line, never on the brief's first line, and that lint
   refuses a line over 1800 characters.
2. The same doc, the line `Your stitch on generate: … send back: plus notes.` (GENERATE output shape): add that the
   agent writes a send-back note under the slice's brief as its own indented continuation line.
3. `.claude/commands/barbar.md` and `commands/barbar.md`, the send-back step: the reason goes under the slice "as its
   own indented continuation line". The two copies stay identical.
4. Add the text to existing lines, so no line number in the pipeline doc moves.

### R4b. Readers

1. No change to `briefs.py` `find` / `archive`, `recall.py`, `oracle.py`, `diverge.py` or `escalate.py`.

### R5. Release 3.5.20

1. `VERSION` and the three manifests: 3.5.20.
2. A `## 3.5.20` CHANGELOG entry that names `tests/briefs.sh lines`, `tests/lint.sh`, `1800` and the continuation
   line, and says what a product with a long line must do.
3. `README.md`: the current release and `t126 in 3.5.20`.

### Files this slice changes

`tests/lib/briefs.py`, `tests/briefs.sh`, `tests/lint.sh`, `docs/cascade/05b-briefs.md`,
`docs/cascade/product-e2e-gre-pipeline.md`, `.claude/commands/barbar.md`, `commands/barbar.md`, `VERSION`,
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
  lines; `bash tests/briefs.sh lines` is a command.
- **AC2** `tests/lint.sh` on a copy of this tree: clean; with an 1801-character brief line added: red, naming `fx-lint`
  and `1801`; with the same brief wrapped: clean.
- **AC3** this tree: no line of `docs/cascade/05b-briefs.md` over 1800 characters; `bash tests/briefs.sh lines` exits
  0; the t123 and t124 briefs (live, or in the archive later) start with their words from before the wrap (word count
  and sha256 pinned from `dece583`).
- **AC4** a `[bug-fix]` brief and a `[diverge 4]` brief, on one line and wrapped, in two git fixtures: `find` gives the
  same result, the recall index line is the same, `bugfix_tagged` and `tag` give `True` and `4`; `archive` moves the
  closed brief whole (all its continuation lines) and leaves the open ones.
- **AC5** the pipeline's send-back step and GENERATE output shape, and both `barbar.md` copies, say "continuation
  line"; the two copies are identical.
- **AC6** release 3.5.20.

Goal `run:` lines: `bash tests/ac/t126_brief_line_wrap.sh` and `bash tests/mutants.sh`.

On the tree before the slice, AC1, AC2, AC3, AC5 and AC6 fail (`T126 AC FAILED (5)`); AC4 passes, because the
readers already read continuation lines — it guards that. On a scratch clone with R1–R5 applied, every AC passes, in
about 30 s.

## Out of Scope

Wrapping the archive or other docs; a change to a brief reader; a limit on other files; prompt-hook changes (D1).

## Evidence limits

- The 1800 limit is the brief's number. The cut-off of a given file-read tool may be different; 1800 leaves room
  under the 2000 that cut the briefs named in the evidence.
- AC2 runs lint on a copy of the tree with no `.git`; lint's fast mode (`CASCADE_FAST`, pre-push) also runs the
  check, because the check does not depend on git.
