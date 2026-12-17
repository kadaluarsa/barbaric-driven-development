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




- t129-ci-network-retry: [bug-fix] requested 2026-12-16. Two CI failures on 2026-12-16 came from a download on a fresh
  GitHub runner, not from the code, and each passed when the job ran again. (1) `pack-self-check` run 49771266783 at
  `f8b842c`: the `gradle-runner` job `CONF_MS=1000 bash tests/stress/gradle_runner.sh` stopped at `curl: (22) The
  requested URL returned error: 504` from services.gradle.org, 11 s into its Gradle download. (2) `control-line` run
  49786044215 at `315bba2`: in `regress (3)`, `bash tests/ac/t101_goal_verdict_cache.sh` ran 9 min and failed 7 ACs
  (`LOOP 0/3`: its fixture's `./gradlew :core:test` failed on each pass). The same line passed in the same shard at
  `f8b842c` in 1.5 min, and in 1.2 min when the job ran again. Its fixture gets
  `org.junit.jupiter:junit-jupiter:5.10.2` and `junit-platform-launcher` from Maven Central, and the `regress` job has
  no Gradle cache and no warm-up (t128 gave them to `gradle-runner` only). The three Gradle downloads
  (`control-line.yml` regress, `pack-self-check.yml` self-check and gradle-runner) use `curl -fsSL` with no retry.
  Fix: (a) each Gradle download tries again after a failed transfer (curl retries on any error, with a delay and a
  connect timeout) and still checks the pinned sha256; (b) the `regress` job keeps `~/.gradle/caches/modules-2` in a
  cache per shard and, before the suite, gets t101's test dependencies with the same Gradle in up to 4 attempts. It
  prints Gradle's last lines after a failed attempt and `WARM FAIL` after the last one, and it does nothing where
  t101's test is absent (a product); (c) when a shard fails, the job uploads the shard's line logs
  (`.cascade/regress/*.log`), so the next fault shows its cause. The pinned copies of these steps change with them:
  `tests/fixtures/t121/gradle_step.txt`, `tests/fixtures/t121/gradle_runner_block.txt` and the `GRADLE` list in
  `tests/ac/t97_self_check_gate.sh` (human decision at GENERATE). Only downloads are tried again, never a check. Done
  when: a fixture proves that the download step tries again (a `curl` stub that fails twice, then serves the file) and
  still refuses a wrong sha256; the warm-up tries again and stops as stated with a stub Gradle; T97, T121 and t128
  pass with the new pins; `bash tests/lint.sh` parses the workflows; D1 stays green; the frozen oracle fails on the
  tree before the slice; CI is green on the push. Out of scope: a change to what t101 or the stress scripts assert, a
  retry of a check, the `eval` job, prompt-hook changes (D1).

- t130-autopilot-sendback: [feature] requested 2026-12-17. Autopilot moves forward only. `tests/lib/autopilot.py`
  `decide()` refuses `EXECUTE X -> GENERATE X`, so a weak oracle found on EXECUTE 05b (`bash tests/mutants.sh` with
  open survivors, which `tests/lib/mutants.py` calls "a send-back to GENERATE") stops the run for a human. Fix: add a
  second kind of send-back, the autopilot send-back, apart from the human send-back. (a) `decide()` allows
  `EXECUTE 05b X -> GENERATE 05b X` under a signed list only when the computed trigger holds: every goal line except
  `bash tests/mutants.sh` passes, and `tests/mutants.sh` names open survivors. No other signal is a trigger: a build
  failure or a red AC stays in EXECUTE under the watchdog, and a spec or scope question stays a human decision.
  (b) At most 2 autopilot send-backs per slice, counted from the hop-state git history; the third trigger is
  `AUTOPILOT HALT` with the survivor ids. (c) The send-back writes `autopilot SENDBACK_AUTO "<stage> <slice> — <survivor
  ids>"` to `decisions.log`, and its commit subject starts `cascade: autopilot send back`. The human send-back keeps
  `human SENDBACK` and `cascade: send back`. `tests/patterns.sh` counts the two kinds apart. (d) The undo is a revert
  commit of the hop's product changes; an unattended run never rewrites history. (e) The re-GENERATE hop gets the
  survivors as input and strengthens the oracle only (`oracle.sh --write`), then the critique gate runs again.
  (f) `accepted()` and `status()` keep working: a send-back of either kind is not an accept. Done when: a fixture
  with a surviving mutant under a signed list takes the autopilot send-back, logs `SENDBACK_AUTO`, and resumes at
  `next EXECUTE`; the third trigger halts; a red AC or a build failure does not trigger it; without a signed list the
  edge stays the human's; a human send-back still logs `human SENDBACK`; `patterns.sh` reports the two kinds apart;
  t87, t109 and t104 acceptance suites stay green; D1 stays green; the frozen oracle fails on the tree before the
  slice. Out of scope: other triggers (critique, switch review, audit rows), a send-back on stage 10, a change to
  the limit without a human-signed envelope value, prompt-hook changes (D1).

- t131-gate-pre-edge-hop: [bug-fix] requested 2026-12-17. Found by the t130 spec critic (C2) and reproduced at t130
  GENERATE. On an autopilot edge commit, the pre-commit hook runs `tests/loop.sh` with the pre-edge hop state
  (`CASCADE_HOPSTATE`, t81), but `tests/loop.sh:322` unsets it for each validator. `tests/mutants.sh` then reads the
  working tree, which already says the next hop (`GENERATE`), prints `MUTANTS n/a` and passes. So with an open
  survivor (`LOOP 1/2`, `FAIL  bash tests/mutants.sh` at EXECUTE), `autopilot.py before after .` with the after-state
  in the tree prints `autopilot: allowed edge`: a weak oracle passes the forward edge at the git layer, while
  hop_guard (before the edit) refuses the same edge. Fix: on the autopilot gate, the validators that judge the hop
  itself (`tests/mutants.sh`, and any other goal line that reads the hop through `tests/lib/oracle.py` `hop()` or
  `affected.hop_base`) read the pre-edge hop, while t81's reason for the unset (an enforcement fixture's own
  envelope) still holds. Done when: a fixture with an open survivor at EXECUTE is refused the forward edge by the real
  pre-commit and by hop_guard alike; the same fixture with every mutant killed is allowed; t81's fixture case stays
  green; D1 stays green; the frozen oracle fails on the tree before the slice. Out of scope: the t130 send-back edge,
  a change to what the mutants judge, prompt-hook changes (D1).
