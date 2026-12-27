# T142 independent review after send-back

critic: agy/gemini-4-neon-medium

## Brief

NO FINDINGS

## Spec

| C1 | high | Plan's proposed `pre-commit` fix for survivor `27ce1792` ("If the file is absent in both snapshots, check the envelope instead") still contains a redundant condition: once `git diff --cached --quiet -- docs/cascade/hop-state.md` is checked, creation and removal of `hop-state.md` already trigger discovery, so checking absence in both `HEAD` and the index is logically equivalent to checking a single snapshot and will leave a mutation survivor in `tests/mutants.sh`. | `docs/cascade/plans/05b-t142-law-discovery-review.md:31-34`, `docs/cascade/05b-t142-law-discovery-review.oracle:4` |
| C2 | medium | Contract 3 requires `covered` to cite law protection in `examined` and `reason` and `conflict` to name the conflicting step in `interaction`, which are untestable semantic claims (conflicting with line 78) and contradict the frozen AC test where `verdict="covered", laws=["D7"]` passes with `examined=["ledger.txt:1"]` and a generic `clear` reason that cites neither `D7` nor its shard. | `docs/cascade/05b-t142-law-discovery-review.md:72-74`, `docs/cascade/05b-t142-law-discovery-review.md:78`, `tests/ac/t142_discovery.sh:28-30`, `tests/ac/t142_discovery.sh:101` |
| C3 | medium | Contract 5, AC6, and the plan require verifying same-slice send-back (`EXECUTE -> GENERATE`) and shallow/unknown history recovery, but the frozen `tests/ac/t142_discovery.sh` never commits an `EXECUTE` hop (lines 91–96 only test `GENERATE -> NONE -> GENERATE` cancellation and reopen) and never tests shallow history. | `docs/cascade/05b-t142-law-discovery-review.md:91-92`, `docs/cascade/05b-t142-law-discovery-review.md:110`, `docs/cascade/plans/05b-t142-law-discovery-review.md:22-24`, `tests/ac/t142_discovery.sh:91-96` |
| C4 | medium | Several explicit Contract 1–3 failure cases—malformed JSON syntax (claimed in AC1), boolean `version`, unknown/missing fields, the 16 KiB JSON cap, inactive law citations, duplicate finding subjects, and invalid finding `evidence`—are not exercised by the frozen `tests/ac/t142_discovery.sh`. | `docs/cascade/05b-t142-law-discovery-review.md:62-77`, `docs/cascade/05b-t142-law-discovery-review.md:105`, `tests/ac/t142_discovery.sh:102-124` |
| C5 | low | The "After" Mermaid diagram merges `Worktree`, `HEAD`, and `Index` into a single `Review -> Existing` path feeding `Stop`, `Autopilot`, and `Git`, obscuring Contract 4's strict snapshot binding (Worktree to Stop/CLI, HEAD to Autopilot, Index to Git pre-commit) and omitting the `n/a` path for non-05b, legacy, and cancellation transitions. | `docs/cascade/05b-t142-law-discovery-review.md:22-32`, `docs/cascade/05b-t142-law-discovery-review.md:79-85` |

## Dispositions

| ID | Decision |
|---|---|
| C1 | fixed — Plan checks only the index after an unchanged hop-state diff. EXECUTE must verify survivor 27ce1792 with the mutation gate. |
| C2 | fixed — Contract 3 separates field checks from semantic review. The covered and conflict fixtures explain D7 and the retry step. |
| C3 | fixed — AC6 now exercises a direct same-slice send-back and a shallow clone before and after fetching history. |
| C4 | fixed — AC1–3 exercise malformed and oversized JSON, boolean version, unknown and missing fields, inactive citations, duplicate subjects and invalid finding evidence. |
| C5 | fixed — The diagram binds each reader to its snapshot and shows exemptions and cancellation. |
