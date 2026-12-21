# 05b Critique — `t137-lesson-retire`

critic: codex/gpt-6.3-astra

Independent spec critic on another model family (`codex exec --sandbox read-only`, codex-cli 0.178.0, 2026-12-21). The builder is claude/claude-opus-5-5. Rows below are the critic's words, verbatim.

## Brief

The problem is real. Recall and escalation currently have no way to recognize a shipped check. The brief conflicts with no locked decision or domain law. D1 remains applicable, and human ownership of lesson lines is preserved.

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | The brief assumes a check's first file commit represents when enforcement shipped. Existing hooks acquire new checks over time. For example, `hop_guard.py` existed before its lesson protection was added. Earlier events could permanently prevent a legitimate retirement. | `git log --diff-filter=A --format='%h %as' -- .claude/hooks/hop_guard.py` and `git show 7c6db62 -- .claude/hooks/hop_guard.py` |
| C2 | medium | The claim that recall can only shrink is false. Removing a short, highly ranked lesson allows a longer fourth lesson into the three available slots. The existing byte cap still applies, but monotonic shrinkage cannot establish D1 compliance. | `docs/cascade/05b-briefs.md:221–222`, `tests/patterns.sh:282–290`, `docs/cascade/laws/context.md:6–8` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | high | AC9 tests a different failure from the specification. Its shim permits every `git log` call. Actually removing HEAD also loses hop history, leaving `measure()` with `NO MATCH`, which recall suppresses. The oracle can pass while the specified fallback fails. | `docs/cascade/05b-t137-lesson-retire.md:133–134`, `tests/ac/t137_lesson_retire.sh:140–150`, `tests/patterns.sh:82–87,112,252–260,280` |
| C4 | high | Retirement can mistake unavailable evidence for a quiet period. A missing decisions log becomes an empty event set. Failed hop-history reads also produce no measured events. If the check's first commit remains readable, Decision 7 permits recommending deletion without usable observation history. The diagram has no unknown-evidence branch. | `docs/cascade/05b-t137-lesson-retire.md:40,54–56,150`, `tests/patterns.sh:82–87,164–169,252–260` |
| C5 | high | The mutation gate skips the planned implementation. `patterns.sh` embeds its Python in a shell heredoc, and the mutation engine explicitly excludes heredoc bodies. A green mutation result provides no evidence that mutations of the new parser, classification or retirement logic are caught. | `tests/patterns.sh:68–357`, `tests/lib/mutants.py:123–133,212–215`, `docs/cascade/05b-t137-lesson-retire.oracle:4` |
| C6 | medium | AC4 cannot distinguish the first commit from the latest commit because each fixture check is committed exactly once. It also cannot detect retirement based on events outside the lesson's scope, since every fixture hop is GENERATE. | `tests/ac/t137_lesson_retire.sh:35–46,63,95–101`, `docs/cascade/05b-t137-lesson-retire.md:40` |
| C7 | medium | AC5 checks the brief count without checking which lesson received the brief. An implementation that prints one brief for compiled L7 and none for L8 passes. The existing t110 suite demonstrates how to assert the actual brief identities. | `tests/ac/t137_lesson_retire.sh:106–109`, `tests/ac/t110_lesson_escalation.sh:104–110` |
| C8 | medium | Decision 3 equates a Git blob with a check file. Git also stores symbolic links as blobs. A committed dangling symlink can therefore suppress recall and escalation despite having no usable check target. AC3 covers directories and untracked files but omits symlinks. | `docs/cascade/05b-t137-lesson-retire.md:36`, `tests/ac/t137_lesson_retire.sh:81–92`, `git ls-files -s` |
| C9 | medium | AC8's execution detector depends on the working directory. The marker-writing script exists only inside the fixture, while `run()` invokes the report from the caller's directory. Accidentally executing the relative command from that directory can fail without creating the marker, and AC8 ignores those exit codes. | `tests/ac/t137_lesson_retire.sh:41–42,64,133–136` |
| C10 | low | The documentation plan leaves B29's unconditional escalation rule intact even though Decision 6 introduces a COMPILED exception. AC10 also omits the required B24/B25 references, lessons header and README release-list entry. Those omissions can ship with a green oracle. | `USAGE.md:916–924`, `docs/cascade/05b-t137-lesson-retire.md:39,79–87`, `tests/ac/t137_lesson_retire.sh:153–163` |

**Verdict — send back to GENERATE.** The diagram matches the normal classification flow, but retirement evidence and oracle coverage need correction before freezing.

The pinned SHA-256 matches the test file. Runtime verification of the baseline oracle and D1 red twin remains unconfirmed because the read-only sandbox blocked temporary files and escalation approval failed. No files were changed.
