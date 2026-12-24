# 05b t141-code-index — every code at a hop edge shows what it means and the line that defines it

Brief: `docs/cascade/05b-briefs.md:279` (human request, 2026-12-24). Stage 05b, one slice. Spec v2 (answers critique C1–C10).

## Problem

- At a hop edge, BDD names a rule by its code only. Examples: "CASCADE SEAM (I14)", "BLOCKED by cascade hop guard
  (I4/I15)", "LOOP REFUSED: /loop is illegal on a GENERATE hop (I15)".
- The human reviewer must open the file that defines each code before they can sign. The codes come from eight
  places:

  | Code | Defined in |
  |---|---|
  | `D#` law | `docs/cascade/envelope.md`, `docs/cascade/laws/*.md` |
  | `I#` invariant | `docs/cascade/product-e2e-gre-pipeline.md` (INVARIANTS) |
  | `T#` enforcement test | `CONTROL-LINE.md` (one table row each) |
  | `L#` lesson | `docs/cascade/lessons.md` |
  | `§B#` manual section | `USAGE.md` (`### B<n>.` headings) |
  | `S-…` locked decision | `docs/cascade/*.md` (`- **S-AL3** — …`) |
  | `AC#`, `C#` | the current slice's spec and critique |

- Result: the edge becomes slow, or the human signs without reading.
- Also found: `CONTROL-LINE.md` row T80 says the README explains why `05b` has a "b". The README cut in 2704770
  removed that sentence.

## Before vs after

Before:

```mermaid
flowchart LR
  H[hook or loop.sh] --> M["BLOCKED (I4/I15)"]
  M --> R{human}
  R --> F1[open product-e2e-gre-pipeline.md]
  F1 --> F2[find I4, then I15]
  F2 --> S[sign or deny]
```

After:

```mermaid
flowchart LR
  H[hook or loop.sh] --> X[explain: tests/lib/codes.py]
  X --> I[(index: read now from the defining files)]
  X --> M["BLOCKED (I4/I15) … unchanged, then Codes: I4 meaning — path:line"]
  X --> G["permission dialog: … Codes: I4 = meaning (no path)"]
  M --> R{human}
  G --> R
  R -->|click path:line in the chat if needed| S[sign or deny]
  X -.index cannot load.-> P[the plain message, no footer]
```

## Benefits and trade-offs

| | Benefit | Trade-off |
|---|---|---|
| Review speed | Each code shows its meaning where the human reads it | Messages are longer: a footer with one line per code |
| Compatibility | The message text does not change, so each reader that matches it still matches (t105, t63) | The meaning is below the message, not next to the code |
| Trace | Each footer line names the defining `path:line`; Claude Code opens it on a click | A path is not clickable in the permission dialog, so the dialog gets the meanings only |
| No drift | The index reads each meaning from its source each time; nothing is copied | Each message reads eight sources; the `S-…` scan reads each `docs/cascade/*.md` (milliseconds; no cache) |
| Safety | A failure to load the index prints the plain message; no verdict changes | A broken index is silent at the edge (lint finds unknown codes) |
| Checked | `tests/lint.sh` fails on an unknown pipeline code in a printed message | Per-repo codes (`D#`, `L#`, `AC#`, `C#`) in the pack's sources are examples, so lint does not check them |

## Decisions

1. **One index.** `tests/lib/codes.py` has `index(root) -> {code: (meaning, path, line)}`. It reads the eight sources in
   the table above, each time it is called.
   - `D#` comes from `tests/lib/laws.load`, so a template example, a placeholder and a retired law are left out (C4).
     The line is the law's `### D<n>` heading in its source file.
   - `AC#` and `C#` come from `docs/cascade/05b-<CURRENT_SLICE>.md` and its critique only.
   - The first definition wins, in this order: laws, invariants, enforcement rows, lessons, USAGE, `S-…` (files by
     name), the slice. An id that two files define (six `S-…` ids do today) gets the meaning
     `2 definitions; first: <meaning>` and the first file's line (C5).
2. **The meaning.** One line of the source, with backticks removed and `\|` read as `|`.
   - The column: `T#` the third table column; `AC#` the Expect column; `C#` the finding column; `L#` the `do:` text;
     `D#` the law text; `§B#` the heading; `I#` and `S-…` the text after the id.
   - The first sentence: it ends at `.` or `;` with a space after it and no lowercase letter next, so a file name or
     a version does not end it. If it has fewer than 24 characters (for example "Control line."), the next sentence
     is added (C6).
   - A meaning longer than 90 characters is cut and ends with "…".
3. **A code.** A whole word: `§B<n>`, `S-<A-Z…><n>`, `I<n>`, `T<n>`, `D<n>`, `L<n>`, `AC<n>`, `C<n>`. A code inside
   a longer word (`xI1`, `T80x`) is not a code. `D#` (the family name) is not a code.
4. **The command.** `bash tests/codes.sh <code>…` prints `CODE<TAB>meaning<TAB>path:line` per code. `B34` reads as
   `§B34`. An unknown code prints `UNKNOWN <code>`, and the exit is 1. With no code, it prints the usage and exits 64.
   `--annotate [--short]` reads stdin and writes stdout (Decision 5). `--check [file…]` reads the files, or stdin when
   none, prints `UNKNOWN <code>` for each code that does not resolve and then `CODES ok` or `CODES unknown <n>`, and
   exits 1 when one is unknown (C10).
5. **At the edge: a footer, not an edit (C3).** The message text does not change, because other tests and readers
   match it (`Hop not closed (I1)` in t105). After it, `annotate` adds `Codes:` and one line per known code, in order
   of first use: `  I4  No product code before 05 spec is accepted — docs/cascade/product-e2e-gre-pipeline.md:35`.
   With `short` it adds one sentence: ` Codes: I4 = …; I15 = ….` A text with no known code is returned unchanged.
   - `.claude/hooks/_common.py` gets `explain(text, short=False)`. The index always reads the repo of this hook run
     (the last `repo_root`). The code of `codes.py` loads from that repo first, then from the hook's own pack (C7).
     Any failure returns the text unchanged.
   - `stop_guard.emit` explains the text to the agent and the text to the human.
   - `hop_guard.deny`, `hop_guard.sign_or_deny` and `_common.ask` explain with short (the permission dialog).
   - `tests/loop.sh` prints each `LOOP REFUSED` line that names a code through `codes.py --annotate`. If that fails or
     prints nothing, it prints the plain line (C10).
6. **Lint.** `codes.py --check-sources` reads the string literals of `stop_guard.py`, `hop_guard.py`, `_common.py` and
   `tests/loop.sh` (comments and docstrings are left out). `tests/lint.sh` fails when one of them names a pipeline
   code (`I#`, `T#`, `§B#`, `S-…`) that does not resolve. A repo without `tests/lib/codes.py` skips the check.
7. **Departures from the brief — the human decides at this edge (C1, C2).** Approve the narrowed scope, or send the
   spec back to widen it.
   - Lint checks only the pipeline codes (`I#`, `T#`, `§B#`, `S-…`) in the string literals of four files. The brief
     says "every code". The pack's messages name per-repo codes only as examples (`tests/inv/mutants/D49.patch`), so
     an unqualified check would always be red.
   - The prompt hook (`.claude/hooks/seam.py`) is not changed, so "CASCADE SEAM (I14)" stays plain (Decision 8).
   - No OSC 8 links. Hook output is JSON that the host shows; it is not a terminal. Claude Code already makes a
     `path:line` clickable.
   - `tests/dsharp_strength.sh` and `tests/audit.sh` are not changed: dsharp already prints each law's text next to
     its id, and audit prints one code (`I8`) inside a note.
   - The AUTOPILOT HALT block is written by the agent, not by a script. The Stop hook's halt reminders go through
     `emit`, so they are explained.
8. **The prompt hook is not changed** (`.claude/hooks/seam.py`), so D1 (at most 400 bytes over 3.5.6) holds.
9. **Docs.** USAGE.md §B41 "Reading a code at the edge (t141)". README "Reading the codes" names `bash tests/codes.sh`
   and says again why `05b` has a "b" (row T80).
10. **Release 3.5.34.** `VERSION`, the three plugin manifests, the README release line and its slice list, CHANGELOG.

## Out of scope

- Permalinks with inline previews in the PR body, and hover tooltips in the canvas (a later slice).
- A cache of the index.
- Codes that a human writes in a spec or a reply.

## In scope this execute

`tests/lib/codes.py`, `tests/codes.sh`, `.claude/hooks/_common.py`, `.claude/hooks/stop_guard.py`,
`.claude/hooks/hop_guard.py`, `tests/loop.sh`, `tests/lint.sh`, `USAGE.md`, `README.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `.codex-plugin/plugin.json`, `CHANGELOG.md`,
`docs/cascade/goal.md`, `docs/cascade/regress.md`.

## Acceptance (frozen oracle `tests/ac/t141_code_index.sh`)

The fixture is a scratch copy of the working tree (so each mutant reaches it), hop GENERATE 05b t141-code-index, with
a fixture spec and critique that hold `AC1`, `AC2` and `C1`.

| AC | Scenario | Expect |
|---|---|---|
| AC1 | `codes.sh D1 I1 T80 L4 §B40 B34 S-AL3 S-SH1` | eight lines, each meaning from its source (exact for D1, I1, T80, L4, §B40, S-AL3), each path:line on the defining line; S-SH1 says `2 definitions` |
| AC2 | `codes.sh I99 D1`; `codes.sh` with no code | `UNKNOWN I99`, D1 still printed, exit 1; a usage error |
| AC3 | the D1 text and its heading line, the I1 text and the T80 row change | the new texts and the new line, with no other edit |
| AC4 | `--annotate` and `--annotate --short` on a text with a repeated, an unknown and an embedded code | the text unchanged; a `Codes:` footer of I4, I15, T80 in that order; a long meaning cut with …; no footer for no code; short: one sentence, no path |
| AC5 | `codes.sh AC1 AC2 C1`; then CURRENT_SLICE is another slice | the fixture spec and critique lines; then `UNKNOWN AC1` |
| AC6 | the Stop hook on an open GENERATE hop; then with no `tests/lib/codes.py` | "Hop not closed (I1)" unchanged, then a footer line for I1 with the I1 line; then no footer |
| AC7 | the hop guard on a product write during GENERATE; on an edit of `CURRENT_HOP` | deny and ask; each text unchanged, then `Codes: I4 = …` / `Codes: I15 = …`; no path:line |
| AC8 | `tests/loop.sh` on GENERATE; on EXECUTE stage 02; then with no `tests/lib/codes.py` | each `LOOP REFUSED` line unchanged, then a footer with the I15 line; then the plain line |
| AC9 | `tests/lint.sh` clean; with `I99` in a Stop hook message; with `D49` and `L77` there; `--check` | clean; red with `CODES   unknown code … I99`; clean; `UNKNOWN I98` only |
| AC10 | docs and release | USAGE §B41 names `tests/codes.sh`, `--check`, `path:line`, `tests/lint.sh`; 3.5.34 in VERSION, manifests, README, CHANGELOG; README names codes.sh and the 05b "b" |

The oracle fails on the tree before this slice (AC1–AC10). A scratch prototype of Decisions 1–6 and 8–10 passes
AC1–AC10.

## Goal (EXECUTE)

`tests/ac/t141_code_index.sh`, `tests/mutants.sh`, `tests/ac/t105_question_not_a_hop.sh`,
`tests/ac/t139_signed_settings.sh`, `tests/ac/t80_carry_matching.sh`, `tests/inv/D1_context_budget.sh --grow 400`,
and the standing lint, enforcement and regress lines.

## Plan

1. `tests/lib/codes.py` and `tests/codes.sh` (Decisions 1–4).
2. `_common.explain`; `stop_guard.emit`; `hop_guard.deny`, `sign_or_deny`; `_common.ask` (Decision 5).
3. `tests/loop.sh` refusals (Decision 5) and the lint check (Decision 6).
4. USAGE §B41, README, release 3.5.34 (Decisions 9–10). Commit.
5. Run the oracle, then `bash tests/loop.sh`.
