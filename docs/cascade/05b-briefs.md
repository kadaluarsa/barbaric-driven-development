- multi-currency: <one paragraph>
- journal-transfers: <one paragraph>
- t70-stop-marker-per-stop: `stop_guard.py` judges each Stop once per `prompt_id` (`already_event`, so the plugin
  copy and the repo copy never both judge one stop). Measured in 05b t63 E0 on Claude Code 2.1.280, headless and
  in this repo's own transcript: a continuation the hook asks for (exit 2, `decision: block` or
  `additionalContext`) keeps the same `prompt_id` and sets `stop_hook_active`. So every stop after the first in a
  prompt is skipped before any check runs. The I10 evidence check never sees an accept edge printed on a
  continuation, and a signed autopilot run advances at most one edge per human prompt — the "keep going across
  repeated stops" in `continue_autopilot` is dead code after the first edge. Key the dedupe on the stop, not the
  prompt (for example `prompt_id` plus a hash of `last_assistant_message`: two installs see identical input, a
  continuation does not). Check every branch that returns early on `stop_hook_active` for the same blind spot.
  Verdicts on a first stop must not change (I18). Done when a fixture with two installs still judges one stop
  once, an accept edge on a continuation without a loop receipt is refused, a signed two-slice list advances two
  edges in one prompt, and `bash tests/enforcement.sh` stays green.
- t71-edit-scan-scope: Merging `main` into a branch locally on 2026-10-20 was refused by `.githooks/pre-commit`
  with "EDIT tag content was changed or deleted" for `CHANGELOG.md`, a file that only *mentions* the tag in
  prose. The 2.6.0 entry added one more mention, which shifted how the tags pair. The hook scans every `*.md`
  that contains the tag (`.githooks/pre-commit`, the `case "$path" in docs/*|*.md` scan). `tests/sign.sh` with no
  arguments signs only files under `docs/` and `tests/inv/`, so the human could not sign the file the hook
  demanded without naming it by path. Make both use one definition of human-owned files, and do not count a
  tag inside an inline code span or fence as a tag. Verdicts on real cascade documents must not change (I18).
  Done when a CHANGELOG-style file that mentions the tag in code spans merges cleanly, a real change inside a
  tag in a cascade doc is still refused, `sign.sh` and pre-commit name the same file set, and
  `bash tests/enforcement.sh` stays green.
- t72-gradle-twin-up-to-date: A Gradle red twin written `INV_MUTANT=<id> ./gradlew :m:test --tests …` without
  `--rerun` is scored THEATER for the wrong reason (measured in 05b t64 on Gradle 9.7.1, 8.5 and 9.1.0): the client's
  environment is not a task input, so right after the passing `check:` the twin's test task is `UP-TO-DATE`, never
  runs, and exits 0. The law looks unable to fail when it never ran. `-Dinv.mutant=…` on the command line has the
  same effect: it sets a property in the build JVM, not the test JVM. Make `dsharp_strength.sh` tell this apart:
  when a THEATER twin's own output shows its test task `UP-TO-DATE` (or `FROM-CACHE`), say so in the line and point
  to the `--rerun` shape in USAGE.md §B10, instead of a bare THEATER. The verdict itself stays THEATER (it is still
  not in force), so no law becomes GREEN by this change (I18). Done when a fixture twin without `--rerun` prints
  THEATER with the up-to-date reason, the same twin with `--rerun` is GREEN, and `bash tests/enforcement.sh` stays
  green.
- t73-t62-ac-portable-sed: `tests/ac/t62_loop_runners.sh` AC5b fails on macOS with `sed: 1: … invalid command code
  f` (seen 2026-10-20): its "plugin older" case edits a file with GNU-style `sed -i`, which BSD sed reads as a
  suffix argument. It passes on Linux CI, so the failure is the test's, not the plugin refresh's. Replace the
  in-place edit with a portable one (a python3 one-liner, or `sed -i.bak`) and keep every assertion. Done when
  `bash tests/ac/t62_loop_runners.sh` is green on macOS and Linux.
- t75-xcode-runner: On an iOS/macOS product every Xcode `VALIDATOR:` line and every law command is its own
  `xcodebuild test` call, and each one pays tool start, build planning and Swift package resolution, an incremental
  build check and the test host's install and launch before one test runs: typically 30–90s for a no-op call, where
  the test itself takes a second. Laws (check plus break) and loop lines multiply that, as Gradle's did before t62 and
  t64. Add an `xcode` runner behind t62's contract, which does not change: it may only report a PASS it can prove, now
  from the `.xcresult` bundle (`xcrun xcresulttool`), never from an exit code; every FAIL and every case it does not
  understand runs alone by today's code; the merge gate never uses it. The default, which keeps each line and each law in
  its own test process: `build-for-testing` once per run, then `test-without-building -only-testing:<target/class>`
  per line or law, against one simulator kept booted for the run, rebuilt whenever a source changed since the build
  (a `break:` that patches code included), so it never tests a stale binary. Not default, and only behind a signed
  decision: several lines' `-only-testing` filters in one call (their tests share one app process, so static state,
  `UserDefaults` or keychain can leak between them — t62's merged-mode risk) and `-parallel-testing-enabled`
  (cloned simulators, ordering and shared-resource races); neither is ever used for a law's `check:`. Document the
  Xcode law shape: `break: TEST_RUNNER_INV_MUTANT=<id> xcodebuild test …`, because Xcode passes only `TEST_RUNNER_`
  variables to tests, so `INV_MUTANT=<id> xcodebuild …` never reaches them and that law scores THEATER; make
  `dsharp_strength.sh` say so in the THEATER line, as t72 does for Gradle's up-to-date twin. Measure first (E0, on the
  Xcode versions it will claim): that `-only-testing` and `test-without-building` select exactly what each line alone
  selects, that `TEST_RUNNER_` mutants reach the test, and the `.xcresult` fields a verdict is read from. Verdicts
  must not change (I18). Done when, on an iOS fixture with a deliberately slow build phase, a goal of N Xcode lines
  and M laws builds once per run instead of once per call with every verdict identical to each line run alone (pass,
  failing test, compile error, a test that needs a fresh process, a source edit mid-run); a runner copy that reads
  only the exit code is a red twin that goes red; an `INV_MUTANT=` twin without the prefix is THEATER with the reason;
  E1's numbers are in the EXECUTE report; a macOS CI job runs the stress script; and `bash tests/enforcement.sh` stays
  green.
- t86-halt-notify: an overnight autopilot run ends at a halt, a budget, the cap, or `list complete` — and the human
  learns it only by opening the terminal. Add an opt-in notify command: when `BDD_NOTIFY_CMD` is set, the Stop hook
  runs it once per ending with a message of at most 100 words on stdin (the first line: `AUTOPILOT HALT` / `BUDGET` /
  `CAP` / `DONE` / `STITCH NEEDED`, then BOTTLENECK and RESUME WITH when present, the repo and slice). It runs in the
  background with a short timeout, its failure is logged to `.cascade/decisions.log` and never changes a verdict or
  blocks a stop, and the message never carries file contents, diffs or environment values. Done when a fixture halt
  calls a recording notify command once with a message under the cap, a repeated stop does not notify twice, a
  failing or hanging command neither blocks the stop nor changes its output, unset means no call, a red twin shows
  an uncapped message caught, and `bash tests/enforcement.sh` stays green.
- t91-delivery-scorecard: after a switch the only way to judge a delivery is to trust the agent's report. Compute one
  scorecard per slice from the tree, identical whichever model built it: the frozen oracle's pass (t89), the loop
  result, unanswered critic and switch-review findings, drift paths (t84), diff size, regression-suite pass, and the
  builders per hop (t90). `bash tests/scorecard.sh` prints it and exits non-zero when a required field fails; the
  accept edge shows it to the human; `/barbar merge` puts every slice's card in the PR body. A field the tree cannot
  prove prints `unknown`, never `pass`. Done when the card is identical for the same tree whatever agent runs it, an
  edited oracle, an open finding or a red regression each make it fail naming the field, a slice without t89/t90 data
  prints `unknown` for those fields, a red twin that reads the agent's report instead of the tree passes a failing
  slice, and `bash tests/enforcement.sh` stays green.
  *Superseded 2026-11-02:* merged with the route classifier into `t91-scorecard-routing` (one hop, by the human's call).
- t98-xcode-batching: [feature] requested 2026-11-07. `tests/loop.sh` runs each `xcodebuild test` line as a
  separate command. Each command builds the scheme again, and can boot a simulator again, so a product with many such
  lines pays that time once for each line. Gradle lines got this feature in t62 (USAGE.md §B9); Xcode lines did not.
  Let the loop prove more than one plain `xcodebuild test` line from one build, when the lines use the same
  project or workspace, scheme, configuration and destination. Prove each line's pass from the result bundle
  (`xcrun xcresulttool`): every test that the line's own `-only-testing:` and `-skip-testing:` options select must pass,
  and at least one test must run (t79). The runner must never print FAIL. A line that the runner does not prove, every
  failure, every line with an option that is not on an allow-list, and every Xcode version that is not verified run
  alone, as they do now. Thus the verdict of each line must be the same as the verdict when the line runs alone. Do
  not change `tests/regress.sh` and `tests/dsharp_strength.sh` in this slice. Evidence: on this machine (Xcode 27.0),
  each line pays the build and simulator boot again. Done when, on real Xcode, the batched verdict of each line is the
  same as its alone verdict in a stress test that includes failing, skipped, empty-filter and mixed-destination lines;
  when the loop needs fewer `xcodebuild` builds for a goal of same-scheme lines; and when a pack-only CI job on a
  macOS runner runs that stress test on each verified Xcode version. Out of scope: Xcode law harness (like B10),
  affected selection for Xcode, `swift test`, and Xcode versions that are not verified.











- t122-route-fix-precedence: [bug-fix] requested 2026-12-15. The prompt router sends a requested fix that also asks for a check to the wrong route. Evidence: `python3 -B tests/lib/route.py "fix the login crash and make sure the tests pass"` prints `verification	make sure`. Cause: `classify()` checks VERIFY before BUG (`tests/lib/route.py:47-54`). `skills/bdd-work/SKILL.md:21` says that a requested fix is bug-fix "including its verification", and the `route.py:8-10` docstring says that it follows that order. The frozen labeled set `tests/ac/data/t91_routes.tsv` (pinned in `docs/cascade/05b-t91-scorecard-routing.oracle:3`) has no row that mixes a fix with a check, so it scores `ROUTE EVAL 70/70`. Second defect: for a question, the seam prints the first word of the prompt as the match (`route.py:51`), for example `matched: you`. Fix: (a) a prompt with a fix request and a check request routes to bug-fix; (b) a check of an existing result with no fix request still routes to verification; (c) a question reports the real trigger (`?` or the question word), not the first word. Add labeled rows for each case and re-pin the t91 labeled set; this changes a frozen oracle, and the human chose it (2026-12-15). Record it in the `## Decisions` section of the spec. Do not change the routes of the 70 present rows (I18). Done when: the new rows route as stated; the 70 present rows keep their routes; the ≥ 85% bar and the all-ambiguous rule hold; the AC4t red twin still fails; `bash tests/ac/t91_scorecard_routing.sh` and `bash tests/inv/D1_context_budget.sh --grow 400` stay green. The frozen oracle fails on the tree before the fix. Out of scope: new routes, a model-based classifier, the EFFORT line (t93), prompt-hook text other than the `matched:` value (D1).

- t123-oracle-kill-map: [feature] requested 2026-12-15. A weak oracle is found only at EXECUTE, by `tests/mutants.sh`,
  and each find costs one full send-back round. Evidence: the last three slices were sent back for oracle survivors,
  not for wrong product code: t119 (`MUTANTS 39/40`, the oracle did not check the launcher session), t120 (`MUTANTS
  39/40`, no case with a non-Mermaid fence), t121 (`MUTANTS 35/40`, the negative `--join` cases did not check the
  printed reason, and four cases were missing); see the send-back text in each brief. The spec critic brief
  (`docs/cascade/product-e2e-gre-pipeline.md:95-120`) asks "can each assertion fail for the right reason", but no
  section of the spec makes the author answer it, and `tests/lib/critique.py:81-86` checks only `## Before vs after`
  and `## Benefits and trade-offs`. Fix: (a) each new 05b spec has `## Kill map`, a table `| AC | wrong implementation
  it rejects | oracle check |`, with at least one row for each AC; the oracle check is a `path:line` or a case name in
  a file that the oracle pins. (b) A negative case (an expected refusal or non-zero exit) checks the reason that the
  product prints, not only the exit code; the kill map row names that reason. (c) `tests/critique.sh` fails when the
  section is missing, when an AC has no row, or when an oracle check names a file that the oracle does not pin. (d)
  The spec critic brief adds one question: for each kill map row, does the named check fail on the named wrong
  implementation? Specs accepted before this slice are not scored again (I18). Done when: a fixture spec with no kill
  map, one with an AC that has no row, and one with an unpinned check file each make `critique.sh` fail with a reason
  that names the problem; a complete fixture passes; the t57 critique acceptance suite stays green; `bash
  tests/inv/D1_context_budget.sh --grow 400` stays green. The frozen oracle fails on the tree before the slice. Out of
  scope: running mutants at GENERATE, scoring whether the critic was right, prompt-hook changes (D1).

- t124-survivor-lessons: [feature] requested 2026-12-15. A mutant survivor is a lesson about oracle writing, but the
  lesson system cannot see it. Evidence: `tests/lib/mutants.py:419-424` prints each open survivor (`id`, `path:line`,
  operator) to stdout only; `tests/patterns.sh` counts `decisions.log` lines with `src=agent` or `src=human` and
  send-back commits (header lines 10-12), and a send-back commit subject names the slice and round, not the cause. So
  the same oracle gap (for example, a negative case that checks the exit code and not the reason) can occur in each
  slice and never become a pattern. Fix: (a) on EXECUTE 05b, `tests/mutants.sh` writes one `decisions.log` event for
  each open survivor, through the existing `log()` helper (`.claude/hooks/_common.py:113`), with a reason that groups
  the same gap across slices (for example, the mutation operator and the kind of check that missed it) and that keeps
  the survivor id and `path:line` as evidence. A survivor that the human answered `equivalent` writes no event. (b)
  `tests/patterns.sh` counts these events, and `--propose` drafts a lesson line for a group with scope `GENERATE`, so
  recall (t107) shows it on the next GENERATE hop. (c) A lesson stays human-signed (B24): the slice drafts, and it
  never writes to `docs/cascade/lessons.md`. (d) A fixture run under `--root` writes to that root only. Done when: a
  fixture with the same survivor kind in two slices prints one group with both events at `--min 2`; `--propose` drafts
  a `scope: GENERATE` line for it; an answered equivalent writes nothing; a signed lesson for the group shows under
  `LESSONS THIS HOP` on a GENERATE hop and not on EXECUTE; the t104, t106, t107 and t110 acceptance suites stay green;
  `bash tests/inv/D1_context_budget.sh --grow 400` stays green. The frozen oracle fails on the tree before the slice.
  Out of scope: automatic signing, an LLM step, a gate that reads patterns, prompt-hook changes beyond the existing
  lesson recall (D1).
- t133-cross-model-critic: [feature] requested 2026-12-19 (external review, claim 4). The spec critic (t57) is a
  fresh subagent of the same model that wrote the spec. A fresh context removes the author's assumptions, not the
  model's: the t57 spec says so itself (`docs/cascade/05b-t57-spec-critic.md:77`), and every critique file so far
  says "fresh read-only subagent" with no model named. `tests/switch.sh` (t90) asks for a second review only when the
  builder changed mid-hop, never by default. Fix: (a) a critique file names its critic on one line,
  `critic: <host>/<model>`; (b) `tests/critique.sh` compares that model with the builders of this GENERATE hop
  (`tests/lib/builders.py`, `.cascade/builders`) and fails when they are the same model, or when the line is missing;
  (c) a human-signed `- CRITIC_SAME_MODEL: ok <reason>` inside `<EDIT>` in `envelope.md` turns the check off for an
  install that has one model only, and the gate then prints `CRITIQUE same model (signed)`; (d) USAGE.md names one
  portable way to run the critic on another host (for example `codex exec` with the brief, spec, plan and the
  critic prompt). Honest limit, said in the spec: the `critic:` line is a claim, as the `claimed` line of
  `handover.sh --as` is; the gate makes the claim explicit and checkable against the builders, it cannot prove it.
  Done when: a fixture critique with `critic:` equal to the hop's builder model fails; a different model passes; a
  missing line fails; the signed waiver passes with its own line; the t57 and t90 acceptance suites stay green; D1
  stays green; the frozen oracle fails on the tree before the slice. Out of scope: calling a model from a script,
  network calls, scoring the critic's findings, the switch review.
- t134-scope-drift-gate: [feature] requested 2026-12-19 (external review, claim 1, part 1). On an EXECUTE accept edge
  `stop_guard.py` `drift_note` (lines 166-179) logs the changed paths the plan does not list and lets the edge pass:
  a notice, never a verdict. `.cascade/decisions.log` holds 31 DRIFT lines. Most name release bookkeeping
  (`VERSION`, `CHANGELOG.md`, `.claude-plugin/*.json`, `.codex-plugin/plugin.json`), and t132 was accepted with
  `VERSION` unlisted. So the signal is too noisy to block on, and a real out-of-scope product edit looks the same as a
  version bump. Fix: (a) a human-signed `- DRIFT_ALLOW: <glob> …` line inside `<EDIT>` in `envelope.md` names the paths
  every slice may change without listing them (the release files above); (b) after that filter, an unlisted path on
  an EXECUTE accept edge is refused by `stop_guard.py` with the path names, the same way a missing loop receipt is
  refused, and under autopilot it is an `AUTOPILOT HALT`; (c) the agent clears it by listing the path in the plan's
  file list (a GENERATE change, so a send-back) or by reverting it. No `DRIFT_ALLOW` line keeps today's notice
  (I18: no install gets a new refusal it did not sign). Done when: a fixture accept edge with an unlisted product path
  is refused and names it; the same edge with only `DRIFT_ALLOW` paths passes; an install without the line still only
  logs; the t84 and t130 acceptance suites stay green; D1 stays green; the frozen oracle fails on the tree before the
  slice. Out of scope: line-level or AST diff checks (magic constants, new branches), stage 10.
  SEND BACK 2026-12-19 (human, EXECUTE 1): LOOP 7/9 — eight mutant survivors (146584d5 16b48f13 3b9f83f8 4960f131
  4cfb0d8e 63785da0 64a04e2e 6905c3b1) on guard and error paths the oracle never exercises. Re-GENERATE: one oracle
  check per survivor (`## Send-back 1` in the spec). The first build is kept on branch t134-build-1 (8f56152): reuse it.
- t135-law-twin-breadth: [feature] requested 2026-12-19 (external review, claim 1, part 2). A law has one `break:`
  line (`docs/cascade/laws/context.md:8`, `tests/lib/laws.py`): one red twin proves the check can fail on one case.
  The named ceiling (AUDIT.md, "the ceiling, named") is a tier a later slice invents: the twin cannot cover it. No
  script in `tests/` asks for a law to be tested over many inputs. Fix: (a) a law may have more than one `break:`
  line; each one must fail for the law to be GREEN, and `tests/dsharp_strength.sh` prints `GREEN (twins k/k)`; (b) a
  law may declare `cases: <n>` with a check that is a property test (USAGE.md shows the shape for pytest-hypothesis,
  jqwik and a bash loop over generated inputs); `dsharp_strength.sh` does not run a generator, it only reports the
  declared case count with the verdict; (c) `tests/lint.sh` names a law that has one `break:` and no `cases:` as a
  note, never a failure. A law with one `break:` stays GREEN as today (I18). Done when: a fixture law with two twins
  where one passes is THEATER and names that twin; two failing twins are GREEN with `twins 2/2`; a one-twin law is
  unchanged; the lint note prints; the t56, t66, t67 and t68 acceptance suites stay green; D1 stays green; the frozen
  oracle fails on the tree before the slice. Out of scope: running fuzzers in the pack, changing an existing law.
  SEND BACK 2026-12-20 (human, EXECUTE 1): LOOP 9/11 — eight mutant survivors (48aed304 6d5e146c 1ff1ca25 40d44762
  696a6025 8c61e361 57fc3ed7 644ae008): the one-line law form, the exit codes of --twins/--cases/--notes, a file only
  the check names, a join from another plan. Re-GENERATE: one oracle check per survivor (`## Send-back 1` in the
  spec). The first build is kept on branch t135-build-1 (1d6072c): reuse it.
- t136-strict-paths: [feature] requested 2026-12-19 (external review, claim 2). Autopilot is signed per slice, so the
  human picks which slices skip edge review, but nothing looks at what a slice touched. A slice listed for autopilot
  can change a hook, a law shard or a CI workflow and advance with no human on the edge. Fix: (a) a human-signed
  `- STRICT_PATHS: <glob> …` line inside `<EDIT>` in `envelope.md` (USAGE.md suggests `.githooks/**`,
  `.claude/hooks/**`, `.github/workflows/**`, `docs/cascade/laws/**`, `tests/inv/**`, and a product's billing, auth
  or migration paths); (b) when the diff of an EXECUTE hop touches a strict path, autopilot does not take the accept
  edge: it prints `AUTOPILOT HALT: strict path <path> — a human takes this edge`; (c) the tier is computed from the
  diff by a script, never chosen by the agent; (d) a manual hop is unchanged. This only adds a human edge, it removes
  none (I18). Done when: a fixture autopilot run whose diff touches a strict path halts and names it; a diff outside
  the list advances; no line means no change; the t81, t87 and t130 acceptance suites stay green; D1 stays green; the
  frozen oracle fails on the tree before the slice. Out of scope: a lighter route for low-risk slices (fewer gates).
  SEND BACK 2026-12-21 (human, EXECUTE 1): MUTANTS 34/40 — six mutant survivors (41f75088 202c7bca 453d670d 32c08145
  64a04e2e 63785da0): an unreadable HEAD, an envelope at HEAD that cannot be read, a hop-state history that cannot be
  read, the `--strict` argument check, a strict path on an edge that is not an accept, a missing watchdog.py.
  Re-GENERATE: one oracle check per survivor, or a proposed equivalent row (`## Send-back 1` in the spec). The first
  build is kept on branch t136-build-1 (5ebf961): reuse it.
- t137-lesson-retire: [feature] requested 2026-12-19 (external review, claim 3). t110 marks a lesson `ESCALATE` and
  `--propose` drafts a brief for a check, but nothing connects the shipped check back to the lesson: the prompt line
  stays in recall (`seam.py` `lessons_line`) after a check already refuses the event, and costs D1 bytes on every hop
  of its scope. Fix: (a) a lesson may carry `| check: <command>`, added by the human when the check ships; (b)
  `tests/patterns.sh` runs nothing but marks such a lesson `COMPILED` when the command exists in the tree (a test file
  or script path), and `--recall` leaves `COMPILED` lessons out; (c) `--propose` prints `RETIRE L<n>` for each
  `COMPILED` lesson with no event after its check's first commit, so the human can delete the line. The script never
  edits `lessons.md` (B24). Done when: a fixture lesson with `check:` pointing at a file is `COMPILED` and absent from
  recall; a missing file keeps it in recall; `RETIRE` prints; the t104, t106, t107 and t110 suites stay green; D1
  stays green (recall output can only shrink); the frozen oracle fails on the tree before the slice. Out of scope:
  writing the check, automatic deletion.
- t138-pr-law-check: [feature] requested 2026-12-19 (external review, claim 5). On a product install, laws run on
  every PR only through the farm and the merge gate the human runs; the shipped `control-line.yml` does not run
  `tests/dsharp_strength.sh`, and `nightly.yml` runs all laws once a day (line 65). A PR that turns a law RED can be
  merged in the GitHub UI before the nightly run sees it, unless branch protection is set by hand. Fix: (a) the
  shipped `control-line.yml` runs `tests/dsharp_strength.sh` for the laws `tests/affected.sh --shards` names for the
  PR's diff (all laws when the envelope or a shard changed); a RED, THEATER or UNPROVEN law fails the job; (b)
  USAGE.md names this job as the required status check for branch protection; (c) the nightly run stays as the full
  sweep. The 10-audit file stays agent-proposed: `audit.sh` already scores it from the tree (I7). Done when: a fixture
  PR diff that breaks a law it touches fails the job; a diff that touches no law runs none; an envelope change runs
  all; `tests/drift.sh` manifest is updated; the t66, t121 and t125 suites stay green; D1 stays green; the frozen
  oracle fails on the tree before the slice. Out of scope: I11 and I12 (part of I12 cannot be decided by a script),
  GitHub settings themselves.
- t139-signed-settings: [fix] requested 2026-12-23 (agy audit of t133–t138, F1, reproduced). The `- KEY: value`
  settings in the `<EDIT>` blocks of `docs/cascade/envelope.md` (`CRITIC_CROSS_MODEL`, `DRIFT_GATE`, `DRIFT_ALLOW`,
  `STRICT_PATHS`, `SENDBACK_AUTO_MAX`, `GOAL_CARRY_MAX` and every other key a reader takes from there) are read last
  line wins, but no layer guards them: `tests/lib/laws.py:37` `PROTECTED` names none of them, and
  `tests/lib/edit_tags.py:29-31` only checks that the old `<EDIT>` blocks stay. Reproduced in a scratch clone with
  the real pre-commit: a commit with no human signature that appends `<EDIT>\n- CRITIC_CROSS_MODEL: off\n- DRIFT_GATE:
  off\n- DRIFT_ALLOW: *\n</EDIT>` lands, and `critique.cross_model_on()` goes from True to False. Fix: (a) a setting
  line (`- KEY:` inside any `<EDIT>` block of the envelope) is human-owned in both the pre-commit hook and
  `.claude/hooks/hop_guard.py` (and the Codex patch path): adding, changing, moving or deleting one needs the human
  signature, by the one definition both layers read; (b) the merge gate re-proves it from git, so `--no-verify`
  does not get around it (as t68 does for laws). Done when: a fixture commit that appends a new `<EDIT>` block with a
  setting line is BLOCKED without a signature and lands with one; the same append through the agent hook asks for the
  signature; a commit that adds prose (no setting line) inside a new `<EDIT>` block is unchanged; the merge gate
  refuses a setting line no signed commit added; t57, t133, t134, t136 and enforcement stay green; D1 stays green; the
  frozen oracle fails on the tree before the slice. Out of scope: the reader semantics (last line wins, `on` wins).
  **Widened by the human, 2026-12-23 (this supersedes the fix and the done-when above).** The root cause is wider than
  settings: text inside an EDIT block is read as the human's signature for every envelope setting, the stage 11 READY
  verdict (`tests/lib/signed.py`, `tests/barbar.sh:34`), a REFINED audit row (`tests/audit.sh:31`) and a `[diverge]`
  pick (`tests/lib/diverge.py`), and no layer guards NEW EDIT-block content (`tests/lib/edit_tags.py:29-31` keeps only
  the old blocks; `.claude/hooks/hop_guard.py` returns early on a file with no EDIT block yet). Also reproduced: a
  commit with no signature that adds `docs/cascade/11-prr.md` with `Verdict: READY` in an EDIT block lands, and
  `signed.py` accepts it. Fix: in the files whose EDIT-block content a reader trusts (the envelope, hop state, law
  shards, `10-audit.md`, `11-prr.md`, `05b-*-candidates.md`), adding, changing, moving or deleting EDIT-block content
  needs the human signature, in the pre-commit hook and in `hop_guard.py` (a new file too; the Codex patch path
  refuses), by one definition both layers read. An unfilled placeholder (an empty block, `CHOSEN:`, `{{…}}`, `…`) stays
  free, so an agent can still write a template. Done when: both reproductions are BLOCKED without a signature and land
  with one; the agent hook asks for the signature on the same edits; a placeholder block and prose in other docs are
  unchanged; t57, t58, t133, t134, t136 and enforcement stay green; D1 stays green; the frozen oracle fails on the
  tree before the slice. Also out of scope: proving a signature at the merge gate (the tokens live in `.git`, not in
  history; agents cannot use `--no-verify`, T96).
- t140-docs-law-paths: [fix] requested 2026-12-23 (agy audit of t133–t138, F5, reproduced). `tests/lib/affected.py`
  skips every `docs/` and `*.md` path (t66 Ask 6), so a law whose `path:` names a document is never selected by a diff
  that changes only that document. The PR `laws` check (t138) then prints `PR LAWS none` and exits 0 while the law is
  RED. Reproduced in a scratch clone: a PR that grows `docs/cascade/skill-binding.md` (read by `.claude/hooks/seam.py`)
  makes `tests/pr_laws.sh` print `PR LAWS none`, exit 0, while `bash tests/inv/D1_context_budget.sh --grow 400`
  fails (BUDGET 20/24). Fix: (a) the selector keeps skipping a document no law names, but a changed path that a law's
  `path:` names exactly is matched like any other path, so that law is affected (t66 S-AL4 already says a law that
  guards a document names it in `path:`); (b) the agent proposes, at the GENERATE edge, a D1 `path:` that also names
  `docs/cascade/skill-binding.md` and `docs/cascade/lessons.md` — a law line, so the human signs it or not; the slice
  does not depend on that signature. Done when: a fixture law with `path: docs/x.md` is affected by a diff that changes
  only `docs/x.md`, and `tests/pr_laws.sh` runs it; a docs change no law names still selects nothing; the t66 and
  t138 suites stay green; D1 stays green; the frozen oracle fails on the tree before the slice. Out of scope: reading
  which files a law's code opens (a law names its files; the selector does not trace code).
- t141-code-index: [feature] requested 2026-12-24 (human). At a hop edge, BDD names a rule or a result by its code
  only (`D1`, `I14`, `T80`, `AC4`, `C7`, `L4`, `§B40`, `S-AL3`), so the human reviewer must open several files to know
  what a line means before signing; the edge becomes slow, or a rubber stamp. Fix: one code index (`tests/codes.sh`,
  one definition in `tests/lib/codes.py`) maps each code family (`D#` laws, `I#` invariants, `T#` enforcement tests,
  `AC#` acceptance criteria of the current slice, `C#` critic findings, `L#` lessons, `§B#` USAGE sections, `S-…`
  locked decisions) to its one-line meaning and its `path:line`, read from the files that define it (nothing is
  copied by hand). `bash tests/codes.sh <code>…` prints `CODE  meaning  path:line`; `--check <text>` lists every code
  in a text that the index cannot resolve. The edge output prints `CODE (meaning) path:line` in place of a bare code:
  the Stop hook's edge and refusal lines, `tests/loop.sh` FAIL lines, `tests/dsharp_strength.sh`, `tests/audit.sh`
  and the AUTOPILOT HALT block; on a terminal that supports it the location is an OSC 8 link, else plain text. The
  permission dialog's reason text gets the meaning only. The prompt hook stays inside D1 (no growth is signed).
  Done when: every code that those outputs print resolves (`--check` over their output in this repo is empty); an
  unknown code fails `tests/lint.sh`; each resolved `path:line` opens the line that defines the code; a code whose
  meaning changes in its source file prints the new meaning with no other edit; D1 stays green; the frozen oracle
  fails on the tree before the slice. Out of scope (a later slice): permalinks with inline previews in the PR body,
  and hover tooltips in the canvas.
