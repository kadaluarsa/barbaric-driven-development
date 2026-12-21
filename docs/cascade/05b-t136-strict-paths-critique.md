# 05b Critique — `t136-strict-paths`

critic: codex/gpt-6.3-astra

Independent spec critic on another model family (`codex exec --sandbox read-only`, codex-cli 0.178.0, 2026-12-21). The builder is claude/claude-opus-5-5. Rows below are the critic's words, verbatim.

## Brief

This is the right problem. Signing an autopilot list approves a sequence of slices. The existing scope gate checks whether changed paths were planned, so it can allow a planned change that the human still wants to review. The envelope lists no locked decisions, and the brief is compatible with D1, the prompt-context budget law. `docs/cascade/05b-briefs.md:197`, `docs/cascade/envelope.md:82`, `docs/cascade/laws/context.md:6`, `tests/lib/watchdog.py:223`

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | high | The edge gate can judge a different tree from the one Git is about to commit. The plan uses `affected.changed`, which compares the slice base with the working tree. Pre-commit decides the hop transition from the staged snapshot. If staged and working-tree contents differ, the commit can contain a strict-path change absent from the gate’s path list. No fixture invokes pre-commit with divergent snapshots. | `docs/cascade/05b-t136-strict-paths.md:37`, `tests/lib/affected.py:152`, `.githooks/pre-commit:225`, `tests/ac/t136_strict_paths.sh:89` |
| C2 | high | The proposed matcher receives Git’s display names. `affected.changed` uses line-oriented Git output without `-z` and preserves Git’s quoting. Paths containing characters Git quotes can therefore miss an exact match or a directory prefix, including under a documented `.githooks/**` rule. The fixtures use only plain ASCII names. | `tests/lib/affected.py:152`, `tests/lib/watchdog.py:144`, `tests/ac/t136_strict_paths.sh:129` |
| C3 | medium | The fail-closed contract leaves policy and history read failures undefined. The cited t134 reader treats any failed `git show HEAD:…` as an absent policy, and `slice_base` can fall back to the current hop base after a failed history read. Reusing those behaviors can produce a clean verdict from incomplete inputs. AC9 and AC9b cover a corrupt index and a missing base only. | `docs/cascade/05b-t136-strict-paths.md:35`, `tests/lib/watchdog.py:191`, `tests/lib/affected.py:95`, `tests/lib/affected.py:126`, `tests/ac/t136_strict_paths.sh:151` |
| C4 | medium | R2 promises a mechanical refusal when the strict check cannot run, but AC9 tests only the watchdog CLI and the Stop hook. The edge gate could treat a failed checker as an empty result and still pass the frozen oracle. | `docs/cascade/05b-t136-strict-paths.md:39`, `tests/ac/t136_strict_paths.sh:151` |
| C5 | medium | Both diagrams collapse two different call paths. The mechanical edge gate runs the loop, switch review and scope gate first. The planned Stop check runs before `continue_autopilot`, and the Stop hook’s own evidence and switch checks sit later. Stage 10 also runs the audit and skips the mechanical switch and scope checks. All frozen edge fixtures use stage 05b. | `docs/cascade/05b-t136-strict-paths.md:44`, `docs/cascade/05b-t136-strict-paths.md:82`, `tests/lib/autopilot.py:311`, `.claude/hooks/stop_guard.py:623`, `.claude/hooks/stop_guard.py:679`, `tests/ac/t136_strict_paths.sh:56` |
| C6 | medium | The oracle leaves several parts of the policy contract open. It tests a policy at HEAD and one in the working tree separately. It never requires both sides to contribute different matches, verifies no exclusion of template or outside-block lines, and exercises neither untracked paths nor a send-back chain. Losing any of those behaviors could leave the oracle green. | `docs/cascade/05b-t136-strict-paths.md:34`, `tests/ac/t136_strict_paths.sh:121`, `tests/ac/t136_strict_paths.sh:146`, `tests/ac/t136_strict_paths.sh:174` |
| C7 | medium | AC7 can pass when the Stop hook crashes or emits invalid JSON. `stop` is called without checking its status, and the negated `field` pipeline succeeds whenever `grep` sees no matching output, including when `field` fails to parse the response. The assertion needs to distinguish a valid manual stop from a broken hook. | `tests/ac/t136_strict_paths.sh:67`, `tests/ac/t136_strict_paths.sh:75`, `tests/ac/t136_strict_paths.sh:141` |
| C8 | low | The release assertions check for loose text matches. AC12 accepts the version anywhere in each manifest and anywhere in bold in the README. AC12b accepts its terms anywhere in USAGE and `t136` anywhere in the changelog. Both can pass with stale release metadata or incomplete instructions. | `docs/cascade/05b-t136-strict-paths.md:87`, `tests/ac/t136_strict_paths.sh:180` |

`bash tests/oracle.sh` passed **5/5**, and the acceptance script passed `bash -n`. The baseline acceptance run failed during temporary-directory setup, and the approval service rejected the retry. The behavioral baseline and D1 red twin remain unverified. `bash tests/mutants.sh` reported `n/a` on GENERATE.
## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | fixed — Decision 4: the strict check reads the index diff (`git diff --cached`) as well as the working tree and the untracked files. AC13: a staged change the working tree hides is refused. With `--cached` removed from the prototype, AC13 fails. |
| C2 | fixed — Decision 4: its own `-z`, `--no-renames` reads; `affected.changed` is not used. AC8b: an untracked `.githooks/pré commit` is named as it is. With line-split reads, AC8b fails. |
| C3 | fixed — Decision 5: the strict check first checks that HEAD resolves, that an envelope present at HEAD can be read, and that `git log` of the hop state succeeds, and exits 2 when not. AC9b (no base) and AC9c (no HEAD) cover the raise path; no fixture can fail `git log` alone while `git diff` works, so that branch has no own AC. |
| C4 | fixed — AC9c calls `autopilot.strict_edge` with `.git/HEAD` moved away: `strict paths could not be checked`. AC2 shows `decide` returns `strict_edge`'s reason. |
| C5 | fixed — the after diagram now shows the two call paths: the Stop hook's (before `continue_autopilot`) and the edge gate's (after loop, switch and scope gate on 05b, after a CLEAN audit on stage 10). AC15: an `EXECUTE 10` accept edge with a signed list halts in the Stop hook. The edge gate on stage 10 runs the same `strict_edge` call after the audit; a CLEAN-audit fixture is not built (it needs a full stage-10 tree), so that branch is covered by AC2's call, not by a stage-10 fixture. |
| C6 | fixed — AC5c (HEAD and the working tree each contribute a different path, both ways), AC4b (`{{` line and a line outside the EDIT block do not count), AC8b (an untracked path), AC8c (changed in EXECUTE 1, still refused after a send-back and EXECUTE 2). |
| C7 | fixed — AC7 records the hook's exit code and needs exit 0 and empty-or-valid JSON output. |
| C8 | fixed — AC12 reads each manifest's `"version"` and README's `Current release: **<ver>**`; AC12b reads only USAGE.md's `### B36. Strict paths (t136)` section and CHANGELOG.md's `## 3.5.29` entry. |
