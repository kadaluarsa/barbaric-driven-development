# 05b Critique — `t141-code-index`

critic: opencode/muse-ember-1.1-free

Independent spec critic from another model family (§B33): opencode with its read-only `plan` agent
(`opencode run --agent plan -m opencode/muse-ember-1.1-free`), on a fresh clone at ae8ca10, 2026-12-24. Rows below
are the critic's words, verbatim.

## Brief

The problem is real and no law or locked decision blocks it: D1 only budgets the prompt hook, which the spec leaves unchanged, and the envelope has no locked decisions. The conflict is scope: the brief and its Done-when name more surfaces and a stronger lint than the spec and frozen oracle actually deliver, so approving the spec would silently amend the human's request.

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | high | Brief surfaces are dropped without an Ask: OSC 8 links, `loop.sh` FAIL lines, `dsharp_strength.sh`, `audit.sh`, and the AUTOPILOT HALT block are all in the brief, but Decisions 7–8 exclude the last four and drop OSC 8, and the headline `CASCADE SEAM (I14)` example is seam output the spec also excludes. The oracle freezes the narrowed scope, so EXECUTE cannot meet the brief as written. | `docs/cascade/05b-briefs.md:286-291` vs `docs/cascade/05b-t141-code-index.md:84-91`; `.claude/hooks/seam.py:296` |
| C2 | medium | Brief Done-when says every printed code resolves and an unknown code fails lint, unqualified; shipped messages legitimately print example codes such as `D49.patch`, so the spec narrows lint to pipeline codes in static literals of four files and the oracle pins `D49`/`L77` passing. That narrowing may be right, but it contradicts the brief's Done-when and needs the human's explicit amendment. | `docs/cascade/05b-briefs.md:290-291`; `docs/cascade/05b-t141-code-index.md:59,81-83`; `tests/ac/t141_code_index.sh:170`; `.claude/hooks/hop_guard.py:449` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | high | Frozen oracle and Goal are mutually inconsistent: Decision 5 formats `(I1)` as `(I1 (meaning; path:line))`, but Goal validator t105 detects a send-back by the exact substring `Hop not closed (I1)` and its fixture copies the whole tree, so `codes.py` is present and I1 resolves. EXECUTE cannot pass both AC6/AC8's pinned format and t105 without a send-back the spec never anticipates. | `tests/ac/t105_question_not_a_hop.sh:84`; `tests/ac/t105_question_not_a_hop.sh:30-33`; `docs/cascade/05b-t141-code-index.md:76-77,132-134` |
| C4 | high | The D# parser is under-specified where it matters: "first definition wins" over envelope then shards picks the template example `### D1 — {{...}}` in the envelope unless placeholder laws are excluded, and legacy/retired forms need the same treatment. The spec never says to reuse `tests/lib/laws.py`, whose exclusions make AC1 pass, so a reader implementing Decision 1 literally fails AC1 for the wrong reason. | `docs/cascade/envelope.md:55`; `tests/lib/laws.py:35,95`; `docs/cascade/05b-t141-code-index.md:63-65` |
| C5 | high | S- resolution is ambiguous and lossy: the same S- ids are defined with different meanings in different specs, first-wins file order is unspecified, definitions wrap across lines, and S-AL3's operative amendment sits after the first sentence the 90-character cut keeps. Scanning `docs/cascade/*.md` also contradicts the Benefits claim of "up to eight files". | `docs/cascade/05b-t59-scale-hardening.md:7`; `docs/cascade/05b-t67-envelope-shards.md:7`; `docs/cascade/05b-t66-affected-laws.md:14-16`; `docs/cascade/05b-t141-code-index.md:57,63-68`; `ls docs/cascade/*.md \| wc -l` |
| C6 | medium | Meaning extraction is hand-waved: sentence splitting is undefined for wrapped lines, file names and decimals containing periods, table rows, and escaped pipes, and the C# meaning column is never named. AC4 checks T80 only for length and an ellipsis, and AC1 never asserts T80 or §B40 meanings, so a garbled T80 meaning passes. | `docs/cascade/05b-t141-code-index.md:66-69`; `CONTROL-LINE.md:163`; `tests/ac/t141_code_index.sh:53-57,93-96` |
| C7 | medium | `_common.explain(text, short=False)` has no root, yet `emit`, `deny`, and `ask` receive none either, and the spec conflates loading `codes.py` from the hook's pack with indexing the product repo. In plugin mode that choice decides whether D#/L#/AC#/C# meanings come from the pack or the product; AC6's no-index case runs in a same-directory fixture and cannot tell the two apart. | `docs/cascade/05b-t141-code-index.md:75-79`; `.claude/hooks/_common.py:4-8,153`; `.claude/hooks/stop_guard.py:52`; `.claude/hooks/hop_guard.py:54-62,66`; `tests/ac/t141_code_index.sh:127-130` |
| C8 | medium | Decision 5 surfaces the oracle never exercises will survive as mutants: the `sign_or_deny` ask path bypasses `deny()`, the Stop hook's human channel is discarded by the oracle's extractor, and only one of many `LOOP REFUSED` lines is checked. `tests/mutants.sh` is in the Goal and signed lesson L4 requires killing survivors in the oracle at GENERATE, but the spec claims only that a prototype passes AC1–AC10. | `.claude/hooks/hop_guard.py:54-62`; `tests/ac/t141_code_index.sh:118-121,139-140`; `tests/lib/mutants.py:422-424`; `docs/cascade/lessons.md:10`; `docs/cascade/05b-t141-code-index.md:127-128` |
| C9 | medium | "Read now, nothing copied" is proven only for D1: AC3 mutates just the D1 shard text and heading, while other families could be hard-coded copies and still pass AC1's five exact-prefix checks, since its location check only requires the named line to contain the code string, not to define it. | `tests/ac/t141_code_index.sh:50-57,70-84`; `docs/cascade/05b-briefs.md:291-292` |
| C10 | low | The before/after diagram overclaims the plan: it shows a clickable `path:line` for every surface, but the permission dialog gets meaning only, and its index-failure fallback to the plain message is specified for hooks but not for `loop.sh`, which runs under `pipefail`. Decision 4 also never defines `--check` stdin input or its exit code, which AC9 pins. | `docs/cascade/05b-t141-code-index.md:41-48,74,76-80`; `tests/loop.sh:10`; `tests/ac/t141_code_index.sh:172-173` |

## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | human — spec Decision 7 lists each departure (no OSC 8, `loop.sh` FAIL lines carry no code, dsharp and audit unchanged, the HALT block is the agent's text, the prompt hook unchanged for D1); the human approves the narrowed scope at this edge or sends the spec back |
| C2 | human — spec Decision 7: lint checks pipeline codes only, because the pack's messages name per-repo codes as examples (`D49.patch`); the human approves this narrowing of the brief's Done when |
| C3 | fixed spec Decision 5 and oracle AC4, AC6–AC8: the message text stays byte-identical and a `Codes:` footer follows it; on the prototype t105, t63 and t139 pass |
| C4 | fixed spec Decision 1: `D#` comes from `tests/lib/laws.load`, which leaves out the template example, placeholders and retired laws |
| C5 | fixed spec Decisions 1 and Benefits, oracle AC1: an id that two files define says `2 definitions; first: …` (S-SH1); the S- scan reads each `docs/cascade/*.md`, named in Benefits |
| C6 | fixed spec Decision 2 (the column per family, the sentence rule, `\|`) and oracle AC1 (exact T80 and §B40 meanings) |
| C7 | fixed spec Decision 5: the index always reads the repo of the hook run; only the code of `codes.py` can come from the pack. The no-index case in AC6 removes the only copy in the fixture, which is also the hook's pack |
| C8 | fixed oracle AC7 (the signature request through `sign_or_deny`) and AC8 (the plain line with no index); the human channel goes through the same `explain` call in `emit`, and `tests/mutants.sh` runs on the prototype before review (L4) |
| C9 | fixed oracle AC3: the D1 text and heading, the I1 text and the T80 row change in the fixture, and each new meaning shows |
| C10 | fixed spec After diagram (the dialog gets meanings only), Decision 4 (`--check` stdin, output and exit) and Decision 5 (`loop.sh` prints the plain line when the index fails; oracle AC8) |
