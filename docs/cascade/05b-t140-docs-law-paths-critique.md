# 05b Critique — `t140-docs-law-paths`

critic: opencode/muse-ember-1.1-free

Independent spec critic from another model family (§B33): opencode with its read-only `plan` agent
(`opencode run --agent plan -m opencode/muse-ember-1.1-free`), on a fresh clone at cd7abe7, 2026-12-23, as the human
asked. agy was over its quota, codex over its usage limit until 2026-12-27, and the other non-Claude keys in opencode had
no balance. Rows below are the critic's words, verbatim.

## Brief

Right problem in substance — a law guarding a script plus a document cannot name both today, and nothing locked forbids widening `path:`: locked decisions are `None` (`docs/cascade/envelope.md:87-89`), D1's check/break need not change (`docs/cascade/laws/context.md:7-8`), and signing stays the human's (`AGENTS.md:62-64`). But the brief's stated mechanism, its done-when fixture, and half of part (b) are wrong, as below.

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | high | Part (a) misstates the mechanism and its done-when already passes pre-slice: the selector matches guarded paths before the docs skip, so a one-entry `path: docs/x.md` law is already affected and run by pr_laws. Implementing (a) literally is a no-op, and an oracle written to that fixture would not fail before the slice, contradicting the brief's own last done-when clause. The real gap is multi-file naming, as the spec's Problem section correctly says. | `docs/cascade/05b-briefs.md:266-277`; `tests/lib/affected.py:403-406`; `tests/lib/affected.py:423`; `tests/pr_laws.sh:46-64`; `docs/cascade/05b-t140-docs-law-paths.md:10-15` |
| C2 | medium | Part (b)'s lessons.md half does not guard D1: seam reaches lessons only through `patterns.sh --recall`, and D1's check overwrites lessons.md with the same fixture in both measured trees, so no real lessons.md growth can turn D1 RED. Naming it only forces extra D1 runs and cache misses on lessons edits. The skill-binding half is real: seam reads its allow/deny lines directly. | `docs/cascade/05b-briefs.md:273-275`; `.claude/hooks/seam.py:206-217`; `.claude/hooks/seam.py:282-286`; `tests/patterns.sh:218`; `tests/inv/D1_context_budget.sh:116-119`; `tests/inv/D1_context_budget.sh:156-157` |
| C3 | medium | Part (b) timing is unsafe as written: signing the multi-entry D1 line at the GENERATE edge, before EXECUTE lands the readers, leaves every current reader taking the whole comma string as one missing file — the selector never matches seam.py or the documents by path, dsharp metadata warns and fails the run, laws_report reports MISSING-PATH. The spec's deferral to EXECUTE in Decision 5 is a necessary departure from the brief, not a detail. | `docs/cascade/05b-briefs.md:273-274`; `docs/cascade/05b-t140-docs-law-paths.md:74-79`; `tests/lib/affected.py:209-214`; `tests/dsharp_strength.sh:437-442`; `tests/dsharp_strength.sh:459-460`; `tests/laws_report.sh:38-40` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C4 | medium | No AC exercises a three-entry path: every fixture law and the splitter test use one or two entries, so nothing selects, runs or keys a law by a middle entry. The motivating D1 line has three entries with skill-binding.md in the middle; a `file_parts` that splits only on the first comma passes AC1–AC7 as written and silently loses that middle entry. | `docs/cascade/05b-t140-docs-law-paths.md:75`; `tests/ac/t140_docs_law_paths.sh:52`; `tests/ac/t140_docs_law_paths.sh:95`; `tests/ac/t140_docs_law_paths.sh:98` |
| C5 | medium | The after diagram does not match the plan: it draws D1 already naming seam.py, skill-binding.md and lessons.md, with a skill-binding-only PR running D1. But the plan makes that signature an optional EXECUTE step the slice does not depend on; if the human declines, D1 is still selected only by seam.py and its own script, and the diagram's central after-arrow never happens for the motivating case. | `docs/cascade/05b-t140-docs-law-paths.md:38-47`; `docs/cascade/05b-t140-docs-law-paths.md:57`; `docs/cascade/05b-t140-docs-law-paths.md:74-79`; `docs/cascade/05b-t140-docs-law-paths.md:130` |
| C6 | low | Decision 3 promises STALE per entry, but AC5 asserts only MISSING-PATH and UNEXPLAINED, and the fixture's fresh base commit cannot trigger STALE (over 3 years) at all; an implementation that splits only the missing check and leaves STALE on the whole value passes the oracle. | `docs/cascade/05b-t140-docs-law-paths.md:70`; `tests/laws_report.sh:38-49`; `tests/ac/t140_docs_law_paths.sh:53`; `tests/ac/t140_docs_law_paths.sh:104-111` |
| C7 | low | Directory entries are left undefined: Decision 1 defines an entry as a file, Decision 3 retains `is_dir` in the selector, and USAGE B11 documents that a directory guards everything under it, while dsharp's check is `-f`, so a directory entry warns as file-not-found today and no AC uses one. The spec should either declare entries may be directories (existence check, symbol only for files) or explicitly retire the directory form; as written the three readers keep disagreeing, now per entry. | `docs/cascade/05b-t140-docs-law-paths.md:61`; `docs/cascade/05b-t140-docs-law-paths.md:66-68`; `USAGE.md:269-270`; `tests/dsharp_strength.sh:440-442` |
| C8 | low | Decision 3 says dsharp_strength checks each entry with no qualifier, but metadata validation runs only for GREEN laws, and the AC6 fixture law is GREEN, so a RED, THEATER or UNPROVEN law with a missing second entry gets no warning and the oracle passes either way. Diagnostic only, since such a law already fails the gate. | `docs/cascade/05b-t140-docs-law-paths.md:68-69`; `tests/dsharp_strength.sh:392-396`; `tests/ac/t140_docs_law_paths.sh:115-124` |
| C9 | low | One-splitter integration is hand-waved at the call sites: laws.py today treats the first argument as the envelope and later tokens as modes, so the no-envelope `--path-entries` form needs an explicit pre-parse special case (plus missing-value behavior), neither specified; and the downstream reader ACs use only clean entries, so `./` or leading-`/` handling inside laws_report and dsharp themselves is unpinned. | `docs/cascade/05b-t140-docs-law-paths.md:63-64`; `tests/lib/laws.py:167-180`; `tests/ac/t140_docs_law_paths.sh:95`; `tests/ac/t140_docs_law_paths.sh:106` |
| C10 | low | The Benefits claim that every reader splits `path:` the same way is overbroad: the pre-commit hook and hop_guard tokenize the whole `--declared` line and exact-match tokens, so a new tests/inv file named only as a non-last path entry carries a trailing comma and fails the match (fail-closed: it asks the human). The plan's in-scope list excludes both hooks. | `docs/cascade/05b-t140-docs-law-paths.md:55`; `docs/cascade/05b-t140-docs-law-paths.md:93-96`; `.githooks/pre-commit:126-129`; `.claude/hooks/hop_guard.py:462-468` |

## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | fixed spec Problem and Decision 4 (already in v1): part (a) holds today, so it is recorded as a departure from the brief's mechanism; the real gap is a one-file `path:`; oracle AC3 pins part (a) and passes before and after, and AC1, AC2, AC4–AC8 fail before the slice |
| C2 | fixed spec Problem and Decision 5: the proposed D1 `path:` names `seam.py` and `skill-binding.md` only, not `lessons.md` (D1's check fixes `lessons.md` in both measured trees); USAGE §B40's example matches |
| C3 | fixed spec Decision 5 (already in v1): the D1 line is proposed in EXECUTE, after the readers land, as a recorded departure in timing |
| C4 | fixed oracle: the fixture law has three entries and the document it reads is the middle one (AC1, AC2, AC7) |
| C5 | fixed spec After diagram: it draws a generic law with a script and two documents; the D1 signature is drawn as an optional, dotted input (Decision 5), and the Benefits row says the D1 gap stays open until the human signs |
| C6 | fixed oracle AC5: `tests/laws_report.sh --years 0` must print a STALE line for each present entry |
| C7 | fixed spec Decision 1 and 3: an entry may be a directory; `dsharp_strength.sh` checks that it exists and looks a symbol up only in a file; oracle AC6 has a directory entry and expects no warning |
| C8 | fixed spec Decision 3 wording: entries are checked for a GREEN law with metadata, as the single path was before; a non-GREEN law already fails the gate, so no new check |
| C9 | fixed spec Decision 2 (the `--path-entries` pre-parse and its empty form) and oracle AC4 (no value: nothing, exit 0) and AC5 (a `./` entry inside `laws_report.sh`) |
| C10 | rejected out of scope, recorded in the spec: the hooks' token match fails closed (it asks the human) for a test file named as a non-last entry, and a law's test is usually named in `check:` |
