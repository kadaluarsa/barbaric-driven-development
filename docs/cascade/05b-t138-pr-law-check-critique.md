# 05b Critique — `t138-pr-law-check`

critic: claude/claude-opus-5-5

Independent spec critic: a fresh read-only subagent with no memory of writing the spec (t57), 2026-12-22. The
cross-model critic (codex, §B33) was not available: codex-cli returned "You've hit your usage limit … try again at
10:34 AM". `CRITIC_CROSS_MODEL` is not signed, so this critic shares the builder's model family. Rows below are the
critic's words, verbatim.

## Brief

Yes, this is the right problem. The shipped `control-line.yml` runs no product law on a PR, and only `barbar.sh:68` (the merge gate) runs `dsharp_strength.sh`. The pipeline's own CI contract already promises that "CI is red if any in-force D# fails" (`product-e2e-gre-pipeline.md:46,633`). But the brief makes a *narrowed* law run the required merge status check. That runs into t66's locked decisions, which are that selection never reaches a merge decision and that `--base` is for reports and fixtures only. Neither the brief nor the spec raises this conflict or asks the human to sign it. The brief also names `affected.sh --shards` as the selector. That flag outputs files, not laws, and the spec quietly swaps it for `affected.py --tsv`.

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | high | The narrowed `laws` job becomes the required branch-protection check, and its selection depends on `--base`. That breaks t66's locked S-AL3 ("Selection never reaches a merge decision") and Ask 5 ("`--base` is report/fixture only"). It also falls short of I15 and the CI contract ("CI red if any in-force D# fails"), because the narrow run lets a PR through while an untouched in-force law is RED. The spec has no Ask or CONFLICT section. Decision 10 never requires USAGE §B38 to say that a green `laws` check is not the merge bar and that `/barbar merge` stays the full set. | `docs/cascade/05b-t66-affected-laws.md:14-15`, `:365-371`; `docs/cascade/product-e2e-gre-pipeline.md:46`, `:633`; `grep -n "Ask\|CONFLICT\|S-AL3" docs/cascade/05b-t138-pr-law-check.md` (no output) |
| C2 | low | The brief's step (a) selects laws through `tests/affected.sh --shards`, which prints law *files*, not law ids. The spec replaces this with `affected.py --tsv` (finer grained) and does not record the change as a departure from the signed brief. | `tests/lib/affected.py:474-487`; `docs/cascade/05b-briefs.md:228-229`; spec Decision 2 |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | high | Decision 4 reads `k` and `m` out of `dsharp_strength.sh --part` but never says what happens when that run prints no `DSHARP PART` line. Part mode exits 1 with only a `FATAL` line on a bad plan, a law-parser mismatch or unreadable laws. A plan mismatch is reachable, for example when `CASCADE_ENVELOPE` is set, because the plan is built from `ROOT/docs/cascade/envelope.md` while dsharp reads `$CASCADE_ENVELOPE`. Decision 4 says to print "each law line" and to "exit 0 only when k equals m". An empty k equal to an empty m reads as a pass, so a required check can fail open, and FATAL output would be dropped. No AC covers this path. | `tests/dsharp_strength.sh:49`, `:73-75`, `:104-106`, `:194`, `:363-364`; `grep -n "FATAL" tests/ac/t138_pr_law_check.sh` (no match) |
| C4 | medium | The benefits table claims "a law has the same verdict in both", but the new job's environment differs from the nightly it is meant to match. The nightly `laws` job runs `setup-java@v4` (21) and `setup-gradle@v4` and splits the laws across parts. Decision 7 gives one bare `ubuntu-latest` runner with a 60-minute limit for the full set. The full set fires on every envelope or shard edit and on any unmapped file (`no law maps X`). `affected.py` also runs Gradle configures to build its module map, with a 600 s timeout per entry. t69 split the nightly precisely because one runner does not scale. | `.github/workflows/nightly.yml:50`, `:54`, `:41-46`; `tests/lib/affected.py:46`, `:279-281`, `:425`; `docs/cascade/05b-t69-gradle-tuning.md:33`; spec Decision 7 |
| C5 | medium | The oracle never tests several fail-closed paths the spec relies on: the selector exiting non-zero, giving no `M` line, or giving `M full` with a non-zero exit (Decision 2's "same lock as affected.sh:52"); the Decision 5 claim that deleting a `path:` file makes its law run; and the push-to-main `github.event.before` base. A build that skips any of these locks still passes AC1–AC10. | `grep -n "selector failed\|no verdict\|git rm" tests/ac/t138_pr_law_check.sh` (only unrelated AC7 lines match); spec Decisions 2 and 5 |
| C6 | low | The law-file rule uses `git diff --name-only REV`, which leaves out untracked files. The selector does count untracked files (`ls-files --others`) but skips anything under `docs/`. So locally, a new untracked shard gives `PR LAWS none` instead of the full set. CI is unaffected because everything there is committed. | `tests/lib/affected.py:167-170`, `:183-184`, `:423-424`; spec Decision 2 |
| C7 | low | The brief's "UNPROVEN fails the job" only ever holds in full mode. `in_force` drops laws with no check or no break, so the narrow path can never select an UNPROVEN law. Also, `n` in `PR LAWS <m> of <n>` is never defined: it could mean declared laws (the plan rows) or in-force laws (selector rows), and the two differ when a TODO law exists. | `tests/lib/affected.py:192-203`, `:356-357`; spec Decisions 4 and 5 |
| C8 | low | The before/after diagram leaves out the "base is not a commit or not an ancestor → full" branch, and the fact that the job also runs on push to `main` (base = `github.event.before`). Both are central to Decisions 2 and 7. | `docs/cascade/05b-t138-pr-law-check.md` "After" mermaid block vs Decisions 2 and 7 |

## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | human Spec §"Conflict with a locked decision (C1)": the brief makes a selected run a required merge check, which t66's locked S-AL3 and Ask 5 forbid. Option A (recommended): keep the brief and sign the amendment "S-AL3 amended by t138: a selected run may refuse a merge (the PR `laws` check); it never allows one" — `/barbar merge` and the nightly stay the full set, and USAGE §B38 says a green `laws` is not the merge bar (AC10). Option B: run every law on every PR, no selection. Which one? |
| C2 | fixed spec Decision 2: "Departure from the brief (C2)" — `--shards` prints law files, not ids; the same t66 selector's `--tsv` names each law |
| C3 | fixed spec Decision 2 (the script unsets `CASCADE_ENVELOPE`) and Decision 4 "Fail closed (C3)": no `DSHARP PART` line or a `FATAL` line prints the run's output, then `PR LAWS FATAL — the law run gave no verdict`, exit 1; oracle AC11 |
| C4 | fixed spec Decision 7: the `laws` job gets the nightly toolchain (setup-java 21, setup-gradle), oracle AC8 checks it; the benefits row now says "the same code", not "the same verdict"; the one-runner full set is named as a trade-off, and splitting it is out of scope (a timeout fails the check, it never passes it) |
| C5 | fixed oracle AC12 (selector exits 3; selector prints no `M` line) and AC13 (`git rm` of D1's `path:` file runs D1, RED). The push-to-main base is the literal expression AC8 checks; GitHub's event payload cannot run in a local oracle, and a `0000…` base is AC6's full set |
| C6 | fixed spec Decision 2: untracked law files count (`git ls-files --others --exclude-standard`); oracle AC14 |
| C7 | fixed spec Decision 4 (`n` is the declared laws, the plan rows) and Decision 5 (an UNPROVEN law is reachable only through a law-file change, which is the full set; AC3b) |
| C8 | fixed spec "After" diagram: the base branch, the push-to-main trigger, the fail-closed edge, and `/barbar merge` running every law |
