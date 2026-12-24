# 05b t140-docs-law-paths — a law names every file it guards, documents included

Brief: `docs/cascade/05b-briefs.md:266` (agy audit F5, reproduced). Stage 05b, one slice. Spec v2 (answers critique C1–C10).

## Problem

- The PR check (t138) runs only the laws that the selector (t66, `tests/lib/affected.py`) names for a diff.
- The selector matches each changed path against each law's `path:` and against the files that its commands name. It
  skips a changed document that no law names (`is_docs`, `affected.py:183`).
- Brief part (a) asks that a document which a law's `path:` names is matched like any other path. **That is already
  true:** the selector matches every path against `path:` before it skips a document (`affected.py:401-404`). A fixture
  law with `path: docs/x.md` is selected by a change to `docs/x.md` on the tree before this slice (oracle AC3).
- **The real gap is that `path:` holds one file.** D1 guards the prompt hook. Its `path:` names
  `.claude/hooks/seam.py`. The hook also reads `docs/cascade/skill-binding.md` (`seam.py:206-217`), but D1 cannot name
  it too. (`lessons.md` does not count: the hook reaches it only through `tests/patterns.sh`, and D1's check writes the
  same lessons fixture into both trees it measures, so a change to `lessons.md` cannot turn D1 RED — C2.) Every reader takes the whole value as one file name:
  - the selector (`affected.py:209-214`), and through it the verdict cache (`tests/lib/verdict_cache.py:264`);
  - `tests/dsharp_strength.sh:435-446` (the missing-file and symbol warnings);
  - `tests/laws_report.sh:38-48` (`MISSING-PATH`, `STALE`).
- Reproduced on 2026-12-23: a PR that grows `docs/cascade/skill-binding.md` makes `tests/pr_laws.sh` print
  `PR LAWS none` and exit 0, while `bash tests/inv/D1_context_budget.sh --grow 400` fails (BUDGET 20/24).
- A second effect: with the cache scope `declared`, D1's cached GREEN does not go stale when `skill-binding.md`
  changes, because the cache key does not cover that file.

## Before vs after

Before:

```mermaid
flowchart LR
  L["D1 path: seam.py (one file)"] --> S{selector: does the diff touch a named file?}
  D[PR changes skill-binding.md only] --> S
  S -- no --> N[PR LAWS none, exit 0]
  N --> R[D1 is RED and nobody sees it until the merge gate]
```

After:

```mermaid
flowchart LR
  L["a law's path: script.sh, docs/a.md, docs/b.md"] --> E[laws.py path_entries: one splitter]
  E --> S{selector: does the diff touch any entry?}
  D[PR changes docs/a.md only] --> S
  S -- yes --> P[PR LAWS 1 of n: the law runs, the PR fails while it is RED]
  H[human signs D1 path: seam.py, skill-binding.md] -.optional, Decision 5.-> L
  E --> C[verdict cache hashes every entry]
  E --> W[dsharp_strength and laws_report check every entry]
  Y[PR changes a document no law names] --> S2{any entry?} -- no --> N[PR LAWS none, as before]
```

## Benefits and trade-offs

| | Benefit | Trade-off |
|---|---|---|
| Laws that read documents | A PR that changes such a document runs the law | The law author must name the document in `path:`; the selector does not trace code |
| Verdict cache | A cached GREEN goes stale when any named file changes | A law with more entries gets a cache miss more often |
| One splitter | Every reader of `path:` splits it the same way (`tests/lib/laws.py`) | `dsharp_strength.sh` calls Python once per law with metadata |
| Compatibility | A one-entry `path:` reads as before; no law has to change | A file name that contains a comma cannot be named (none does) |
| D1 | The human can sign a D1 `path:` that also names `skill-binding.md` | Until the human signs it, D1 is still selected only by `seam.py` and its own script; the gap in the brief's example stays open |

## Decisions

1. **The format.** `path:` is a comma-separated list. Each entry is `file` or `file:symbol`, or a directory (it guards
   everything under it, USAGE §B11; C7). A leading `./` or `/` is dropped, spaces around an entry and around its
   symbol are dropped, and a blank entry is skipped. A one-entry `path:` is unchanged.
2. **One splitter.** `tests/lib/laws.py` gets `path_entries(value) -> [(file, symbol)]` and a command
   `laws.py --path-entries <value>` that prints one `file<TAB>symbol` line per entry. `main()` handles
   `--path-entries` first, before it reads the first argument as the envelope (C9). With no value it prints nothing
   and exits 0.
3. **The readers.**
   - `affected.file_parts` adds each entry (with `is_dir`) instead of the whole value. The selector, the PR check and
     the verdict cache use `file_parts`, so all three read every entry.
   - `tests/dsharp_strength.sh` checks each entry of a GREEN law with metadata (as before, C8): the entry exists (a
     file or a directory), and the symbol (if any) is in the file. Each failure is one `WARNING` line that names the
     entry.
   - `tests/laws_report.sh` reports `MISSING-PATH` and `STALE` per entry. `UNEXPLAINED` stays one line per law.
   - `goal_cache.py` and `verdict_cache.py` pass the value on to `file_parts`; they need no change.
4. **No change to the docs skip.** A changed document that no entry names still selects nothing (brief part (a) holds
   already; see Problem).
5. **D1 (brief part (b)) — departure in timing.** The agent proposes this D1 line for the human to sign:
   `path:   .claude/hooks/seam.py, docs/cascade/skill-binding.md` (not `lessons.md`, C2).
   The brief says "at the GENERATE edge". Before this slice ships, every reader would take that line as one file that
   does not exist (`dsharp_strength.sh` warns, `laws_report.sh` reports `MISSING-PATH`). So the agent proposes it in
   EXECUTE, after the build commit and before the loop. The slice does not depend on the signature: the oracle uses
   its own fixture law.
6. **Docs.** USAGE.md §B40 "A law names its documents (t140)", with a two-entry `path:` example. The law template in
   `envelope.md` and `docs/cascade/laws/README.md` are not changed: a prose tag mention pairs that template with an
   EDIT block, so a change there needs the human's signature (t139, t71).
7. **Release 3.5.33.** `VERSION`, the three plugin manifests, the README release line and its slice list, CHANGELOG.

## Out of scope

- Reading which files a law's code opens (the brief says so).
- Several `path:` lines in one law (the parser keeps the last; the list goes on one line).
- The mutation target: `dsharp_strength.sh` does not mutate `path:` files, so nothing chooses "the first entry".
- The token match in `.githooks/pre-commit` and `.claude/hooks/hop_guard.py` for a new law's test file (C10). A
  `tests/inv` file named as a non-last entry carries a trailing comma there, so the hook asks the human: it fails
  closed. A law's test is usually named in `check:`, which those hooks also read.

## In scope this execute

`tests/lib/laws.py`, `tests/lib/affected.py`, `tests/dsharp_strength.sh`, `tests/laws_report.sh`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `.codex-plugin/plugin.json`, `README.md`,
`CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`. The D1 line in `docs/cascade/laws/context.md` only
with the human's signature (Decision 5).

## Acceptance (frozen oracle `tests/ac/t140_docs_law_paths.sh`)

The fixture is a scratch copy of the working tree (so each mutant reaches it), hop NONE, with one fixture law D97 in a
new shard: `check: bash tests/inv/t140_fx.sh` (it fails when `docs/x.md` says BAD), a red twin, and
`path: tests/inv/t140_fx.sh, docs/x.md, docs/w.md` (three entries; the document the check reads is the middle one, C4).

| AC | Scenario | Expect |
|---|---|---|
| AC1 | the diff changes only `docs/x.md` (the middle entry, C4) | the selector marks D97 affected, and D1 not |
| AC2 | `docs/x.md` says BAD; `tests/pr_laws.sh --base` | `PR LAWS 1 of n` with D97, not `PR LAWS none`; exit not 0 |
| AC3 | the diff changes only `docs/y.md` (no law names it); a change to the first entry; a one-entry `path: docs/x.md` | `PR LAWS none`, exit 0; D97 affected; D97 affected |
| AC4 | `laws.py --path-entries` with `./`, `/`, a blank, and a space before a symbol; with no value; with `--count` (a value, not a mode); `path:` with a symbol on each entry | one line per entry, prefixes and spaces dropped, exit 0 with no error output; nothing, exit 0; D97 affected by `docs/x.md` |
| AC5 | `path:` with `./docs/missing.md` between two present entries; `tests/laws_report.sh`; then `--years 0` | `MISSING-PATH  D97  path: docs/missing.md` and not for the others; a `STALE` line for each present entry (C6) |
| AC6 | `tests/dsharp_strength.sh` with a missing second entry; with a missing symbol in it; with three present entries, a directory among them | a warning that names the entry; a symbol warning; no warning (C7) |
| AC7 | the verdict cache key of D97, before and after `docs/x.md` changes | the keys differ |
| AC8 | docs and release | USAGE §B40 with a two-entry `path:` example, `comma`, `PR LAWS none`; 3.5.33 in VERSION, manifests, README, CHANGELOG; README lists t140 |

The oracle fails on the tree before this slice (AC1, AC2, AC4–AC8). AC3 passes before and after: it pins what must not
change (brief part (a) holds today). A scratch prototype of Decisions 1–4 and 6–7 passes AC1–AC8.

## Goal (EXECUTE)

`tests/ac/t140_docs_law_paths.sh`, `tests/mutants.sh`, `tests/ac/t66_affected_laws.sh`, `tests/ac/t138_pr_law_check.sh`,
`tests/ac/t65_verdict_cache.sh`, `tests/inv/D1_context_budget.sh --grow 400`, and the standing lint, enforcement and
regress lines.

## Plan

1. `tests/lib/laws.py`: `path_entries` and `--path-entries` (Decisions 1–2).
2. `tests/lib/affected.py`: `file_parts` reads every entry (Decision 3).
3. `tests/dsharp_strength.sh` and `tests/laws_report.sh`: every entry, directories included (Decisions 1 and 3).
4. USAGE §B40; release 3.5.33 (Decisions 6–7). Commit.
5. Propose the D1 line in `docs/cascade/laws/context.md` for the human to sign (Decision 5).
6. Run the oracle, then `bash tests/loop.sh`.
