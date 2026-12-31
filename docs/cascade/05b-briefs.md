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
- t143-law-discovery-decisions: [feature] Level 1, after t142. Read [t143](law-discovery-spec.md#t143).
  Project pending proposals from committed reviews and human-owned append-only decisions. Bind each resolution
  to the exact property, risk and evidence. Done when a duplicate retains both sources, a forged or stale
  approval fails, a signed decision resolves only its finding, and a decline cannot override a law. Advisory
  findings remain visible without blocking. Preserve decisions across repeated /barbar init runs.
  Send-back 2026-12-27: fix two test-script bugs in frozen oracle tests/ac/t143_discovery_decisions.sh (duplicate
  digest keyword TypeError at line 266; CI reorder check using 1-decision base_after_d1 instead of save_tip).
- t144-law-discovery-impact: [feature] Level 2, after t143. Read [t144](law-discovery-spec.md#t144).
  Trace planned paths and module dependencies to existing features, law shards, decisions, regressions and
  pending proposals. Require a disposition for direct and dependency matches. Done when a retry plan reaches
  the ledger and cancellation evidence, an omitted match fails, text hints stay advisory and incomplete maps
  require explicit scope review. Preserve the existing full fallback and support non-Gradle projects.
- t145-law-discovery-execution: [feature] Level 2, after t144. Read [t145](law-discovery-spec.md#t145).
  Reconcile planned risks with the final implementation at EXECUTE acceptance. Bind a separate review to the
  actual diff and decision inputs. Done when an undisclosed new interaction, stale review or critical finding
  blocks acceptance even with a passing loop, an unchanged scope can pass with evidence and an oracle change
  requires send-back. Test manual and automatic edges, renames, deletions and same-file behavior changes.
- t146-law-discovery-history: [feature] Level 3, after t145. Read [t146](law-discovery-spec.md#t146).
  Produce a deterministic offline report of recurring product risks across distinct completed slices. Link
  reviews, regression evidence, send-backs and survivor references. Separate explicit properties from hints.
  Done when retries count once, two slices qualify, unrelated properties stay separate, new evidence reopens
  a dismissed lead and shallow history is marked incomplete. No writes, model calls or new gate.
- t147-law-discovery-nightly: [feature] Level 3, after t146. Read [t147](law-discovery-spec.md#t147).
  Deliver a separate read-only nightly summary and artifact, plus a local review path for agents to turn
  supported leads into t143 proposals. Measure review, promotion, decline, age and recurrence. Done when
  failure, missing history and zero findings are distinguishable, repeated runs avoid duplicates, untrusted
  text is safe, offline installs work and the existing nightly law proof and D1 budget remain intact.
  Send-back 1 (EXECUTE -> GENERATE, 1321a09): fixed two fixture bugs in
  `tests/ac/t147_law_discovery_nightly.sh` — `write_decisions` wrote pipe-delimited `DECISION:` lines
  instead of T143 JSON (`discovery.py:290`), and AC2 `R_MAL` packed 81 findings into one `## Law discovery`
  block exceeding T142's 16 KiB parser cap (`discovery.py:182`) instead of splitting across 4 slice pairs.
- opus-5-6-alignment-and-cold-resume: [feature] requested 2026-12-28. Align the BDD plugin with Claude Opus 5.6
  (`claude-opus-5-6`, 1M context, always-on adaptive thinking, `output_config.effort` in `low|medium|high|xhigh|max`)
  and close the cold-resume gap after power/internet interruptions or returning weeks later. (1) Extend `preserve.py`
  and `tests/lib/recall.py` so a fresh `startup` session gets a bounded recall block (<=25 lines, timeout-guarded):
  on an open hop (`GENERATE`/`EXECUTE`), emit the recall index + bounded dirty-worktree summary (`git status --short`)
  + latest commit; on `CURRENT_HOP: NONE`, emit last slice, pending `AUTOPILOT:` entries, dirty files, and last 3
  commits; silent outside a cascade repo. (2) Add an Opus 5.6 capability profile in `tests/lib/effort.py`
  (`low|medium|high|xhigh|max`, always-on adaptive thinking) mapping routine `EXECUTE` to `medium` and complex/long-horizon
  high-risk work to `high`/`xhigh`, preserving all existing T93 invariants and red twins. Update
  `docs/cascade/product-e2e-gre-pipeline.md` (and seam defaults) to recommend staying on Opus 5.6 (`medium` EXECUTE,
  `high`/`xhigh` complex GENERATE/debugging) instead of Opus->Sonnet handoffs, avoiding unnecessary prompt-cache busts
  and `switch.sh` multi-builder triggers. (3) Prefer outcome-oriented 05b specs (Goal + Constraints + D# laws + Frozen
  Oracle), instruct EXECUTE to rely on `bash tests/loop.sh` as the single verification command, and commit small
  crash-safe checkpoints during long runs. Keep all Layer 0/1 hard gates, D# laws + red twins, frozen oracles, `loop.sh`,
  T79, `regress.sh`, `audit.sh`, `<EDIT>` protection, `AUTOPILOT:`, and `watchdog.py` unchanged. Done when cold `startup`
  orientation passes on open hops and `NONE` (silent outside cascade repos), `tests/effort.sh` resolves Opus 5.6
  profiles and rejects red-twin invalid/downgraded mappings, conductor docs reflect Opus 5.6 single-model calibration
  and checkpointing without weakening Layer 0/1 gates or D1 budget, and T85, T90, T93, and `bash tests/barbar.sh` pass.
- t149-validator-runtime-telemetry: [feature] After t145. Read [t149](selective-validation-spec.md#t149).
  Record the time and result of each goal validator and each enforcement check in a bounded local file, with a
  read-only report. Done when a slow check sorts first, an interrupted run is marked incomplete, an unwritable
  directory leaves the verdict the same and the rows agree with the total time. No gate reads telemetry.
  Send-back 1 (EXECUTE -> GENERATE, 925fe45): fixed two frozen-oracle fixture bugs in
  `tests/ac/t149_validator_runtime_telemetry.sh` — AC1 embedded `SECRET_OUT_TOKEN`/`SECRET_FAIL_OUT` inside the
  validator command strings while asserting those tokens do not appear in `.cascade/telemetry.tsv`, and AC2 used a
  hand-rolled `gradlew` stub lacking `<testcase>` XML and `-I` init-script output for `gradle_runner.py`/`test_count.py`.
- t148-discovery-exempt-rename: [bug-fix] After t145 (follow-up to T145 switch review finding R2).
  In `tests/lib/discovery.py:1070-1079`, `_changed_entries` drops any git diff entry whose destination path `p`
  matches `rev_path`, `EXEC_EXEMPT`, `EXEC_EXEMPT_PREFIX`, or an unchanged `gen_arts` path without checking `old_p`,
  so renaming (`R*`) a non-exempt tracked source file into an exempt path (such as `docs/cascade/goal.md`,
  `docs/cascade/05b-<slug>-execution-review.md`, or `.cascade/...`) hides the source file's deletion from
  `diff_digest`, `path-deleted`, and impact scanning. Fix `_changed_entries` so a rename (`st.startswith("R")`) from
  a non-exempt `old_p` into an exempt `p` (or unchanged send-back `gen_arts` when `old_p` existed at `open_snap`)
  emits `("D", old_p, "")` instead of being dropped, while non-rename exempt edits (defensively including `C*`) and
  exempt-to-exempt renames remain skipped. Done when a frozen oracle proves `git mv` of a tracked non-exempt source
  file into `EXEC_EXEMPT`, `EXEC_EXEMPT_PREFIX`, and `rev_path` emits `path-deleted` for `old_p` in `impact --diff`,
  updates `diff_digest`, and makes `review-exec` (worktree, `--head`, and staged `--edge`) block acceptance until
  dispositioned (with a red twin confirming the pre-fix `_changed_entries` silently drops it), while copies keeping
  the source intact and exempt-to-exempt renames across all three exempt kinds stay ignored, and
  `t145_discovery_execution.sh`, `mutants.sh`, `D1`, `lint.sh`, and `enforcement.sh` stay green.
- t150-dependency-aware-test-selection: [feature] After t149. Read [t150](selective-validation-spec.md#t150).
  Print each enforcement check and regression line as selected, excluded or unknown for the hop diff, with a typed
  reason. Reuse the t66 hop base and the t144/t145 rows. Done when the t142 replay selects T68 and T69 for the correct
  cause or reports unknown, indirect helpers are followed and affected-law output is unchanged. Runs no checks.
  Send-back 1 (EXECUTE -> GENERATE, b857f96): fixed one fixture setup line in AC4f of
  `tests/ac/t150_dependency_aware_test_selection.sh` where `git_commit(syn, "commit 2 for shallow clone")` failed with
  `nothing to commit` after restoring `hop-state.md` to its already-committed `EXECUTE` text.
- t151-shadow-validation: [feature] After t150. Read [t151](selective-validation-spec.md#t151).
  Save each prediction before a full run, compare it with the results and record each missed failure. Done when an
  excluded failure records a miss, a late or stale prediction is refused, green runs report no evidence, retries
  count as one slice, and only a committed, human-signed record closes a miss. The full run decides every verdict.
- t152-validation-escalation: [feature] After t151. Read [t152](selective-validation-spec.md#t152).
  Return targeted or full with all reasons. Done when shared enforcement files, selector or dependency-record changes,
  unknown scope, law/envelope/CI/install changes, open misses, stale or absent evidence, selected checks failing
  outside planned scope, and any error or timeout each return full, and no flag, environment variable, or local file
  can make the result narrower. Advisory only.
  Send-back 1 (EXECUTE -> GENERATE, 4f9403f): seeded dummy `install.sh` in `BASE` of
  `tests/ac/t152_validation_escalation.sh` because `install.sh --no-plugin` does not copy `install.sh` into installed
  product repos, causing `FileNotFoundError` in AC2 `f_c4`, AC3 `f_m1`, and AC4 `f_cr`.
- t153-selective-acceptance: [feature] After t146 and t147. Read [t153](selective-validation-spec.md#t153).
  Let a slice edge use selected checks for a category that a human signed. Ship it off: the AUTOPILOT list allows the
  build and does not activate it. Done when no signature means an unchanged loop, a forged or expired signature gives
  a full run, a missed failure suspends the category and merge, CI and nightly runs stay full.
  Send-back 1 (EXECUTE -> GENERATE, 5d79642): fixed 2 fixture lines in AC2 step 2b of
  `tests/ac/t153_selective_acceptance.sh` — unlinked `docs/cascade/selective-acceptance.md` after step 2a's
  `git reset` so `hop_guard.py` sees the new write, and passed `"permission_mode": "default"` so interactive
  `ask` + `HUMAN SIGNATURE NEEDED` is exercised.
  Send-back 2 (EXECUTE -> GENERATE, c1fcff7): popped inherited `BDD_MUTANT_RUN` in `run()` of
  `tests/ac/t153_selective_acceptance.sh` so AC3's inner `bash tests/mutants.sh --list` fixture check runs
  instead of exiting `MUTANTS n/a — inside a mutant run` when `tests/mutants.sh` invokes the oracle.
- t155-shadow-escalation-hardening: [bug-fix] Hardening slice 1 of 4 closing Stage 11 Waiver W1 (`F06`, `F09`,
  `F10`, `F11`, `F15`, Stage 10 `shadow_val.py:541`, plus `t101` AC9 clock-boundary flake). Fix five safety gaps
  in telemetry, shadow validation, and escalation: (a) separate negative safety evidence from positive eligibility
  in `tests/lib/shadow_val.py` so every attributable excluded failure is recorded and surfaces in `open_misses`
  even when the observation is incomplete/invalid (`valid=False`), and quarantine ambiguous incomplete failures
  instead of dropping them (`F09`); (b) read `HEAD:docs/cascade/shadow-evidence.jsonl` as the immutable safety
  minimum in `shadow_val.py:cmd_report`, reject rewritten/divergent/missing/duplicate `observation_id` rows
  instead of overwriting in `by_oid`, and union local `.cascade/shadow/observations.jsonl` additively (`F11`);
  (c) unify diff-context resolution (`slice_base` vs `hop_base`, plus explicit `--base`) across `shadow_val.py`,
  `test_select.py`, and `val_escalate.py` (`F06`); (d) tighten positive eligibility in `shadow_val.py` and
  `val_escalate.py` so `unknown` failures never increment `hits`, observations require complete expected suite
  coverage and demonstrated exclusions to qualify, and category eligibility enforces a minimum distinct-slice bar
  (default 10 representative slices, keeping prior T151–T153 fixtures aligned) (`F10`); (e) hash long telemetry
  check IDs (>200 chars) into canonical IDs in `tests/lib/telemetry.py` and preserve earlier failures across
  attempts/runs for the same execution context (`F15`); (f) fix `ls -la .` -> `ls -lA .` in
  `tests/ac/t101_goal_verdict_cache.sh:257` so `..` (`.cascade/`) mtime rollovers across minute boundaries stop
  flaking CI. Done when frozen oracle proves every gap fails on a red twin and passes after the fix, T153 stays
  OFF, and `t149`–`t153`, `mutants.sh`, `lint.sh`, `D1`, and `enforcement.sh` stay green.
  Send-back 1 (EXECUTE -> GENERATE, 2026-12-31): fixed 1 fixture line in AC5d of
  `tests/ac/t155_shadow_escalation_hardening.sh:696` where `write_evidence` overwrote `BASE`'s 10 committed
  rows instead of appending, tripping T151's pre-commit append-only guard.
- t156-selector-completeness-hardening: [bug-fix] Hardening slice 2 of 4 closing Stage 11 Waiver W1 (`F01`–`F05`,
  `F07`–`F08`, T150 `R2`–`R4`). Close dependency-map, classification, and enforcement-inventory blind spots:
  (a) register `t146`, `t147`, `t150`, `t151`, `t152`, and `t153` (and `t155`/`t156`) in
  `tests/lib/select_deps.json` and enforce exact inventory equality between `docs/cascade/regress.md` and
  `select_deps.json` in `tests/lint.sh` / CI (`F01`); (b) map `USAGE.md`, `.gitignore`, and missing `install.sh`
  payload files (`nightly.yml`, `mutation-types.md`, `skill-binding.md`, `.claude/settings.json`,
  `opencode.jsonc`), and remove blanket documentation exemptions so tests validating docs/config are selected
  (`F02`); (c) fix `cand.lstrip("./")` breaking `.claude/...` hidden paths, resolve deleted-file edges against
  base snapshots, and propagate missing/unparseable dependency files as `unknown` instead of empty edges (`F03`);
  (d) require independent coverage of BOTH rename endpoints and treat non-zero `git ls-files --others` or diff
  errors as full escalation (`F04`); (e) replace the level-1 directory heuristic for `isolated-product` with
  shared ownership-aware classification that never treats operational `docs/cascade/*` or `.gitignore` as inert
  docs (`F05`); (f) emit versioned JSON from `test_select.py` reconciled for exact inventory/totals/digest by
  `val_escalate.py` and `shadow_val.py` (`F07`), and share one parsed enforcement block/group inventory between
  prediction (`test_select.py`) and execution (`selective.py` / `enforcement.sh`) (`F08`). Done when frozen
  oracle proves each false-skip fails on a red twin and escalates/selects accurately after the fix, `affected.py`
  stays untouched, T153 stays OFF, and `t150`–`t153`, `mutants.sh`, `lint.sh`, `D1`, and `enforcement.sh` pass.
- t157-selective-provenance-suspension: [bug-fix] Hardening slice 3 of 4 closing Stage 11 Waiver W1 (`F13`, `F14`,
  `F16`, `F21`, T153 `R1`–`R2`, Stage 10 `hop_guard.py:301`). Harden selective-acceptance provenance, hooks,
  receipts, and suspension durability while keeping T153 shipped OFF: (a) verify the originating activation commit
  for EVERY effective `SELECTIVE_ACCEPT:` entry in `tests/lib/selective.py` (never just `git log -n 1`, so later
  cosmetic edits cannot hide an invalid activation) and bind provenance to exact signature content, category,
  evidence digest, and expiry (`F16`); (b) fail closed in `.githooks/pre-commit` when `selective.py` is missing or
  `git diff --cached` errors (`R1`/`R2`), and add `docs/cascade/shadow-resolutions.md` and
  `docs/cascade/selective-acceptance.md` (plus `shadow-evidence.jsonl`) to `codex_patch_deny` in
  `.claude/hooks/hop_guard.py:301`; (c) re-validate targeted loop receipts at `.claude/hooks/stop_guard.py` and
  acceptance edges for matching signature, category, selection digest, initial+final tree fingerprint, expiry, and
  unsuspended status (`F21`); (d) persist commit-bound selection manifests/history that require write success
  before issuing a targeted receipt, reconcile multi-slice unmerged queues by git ancestry, and preserve
  historical exclusions across signature rotations (`SA-1` -> `SA-2`) (`F13`); (e) tie `selective.sh
  report-ci-miss` to actual failed check IDs and selection manifests instead of flagging every signed category on
  unrelated CI setup failures (`F14`). Done when frozen oracle proves each bypass/loss fails on a red twin and
  is blocked after the fix, `docs/cascade/selective-acceptance.md` remains absent (OFF), and `t151`–`t153`,
  `mutants.sh`, `lint.sh`, `D1`, and `enforcement.sh` stay green.
- t158-discovery-proof-hardening: [bug-fix] Hardening slice 4 of 4 closing Stage 11 Waiver W1 (`F17`–`F20`).
  Close law-discovery proof and historical-reconstruction gaps: (a) extend `tests/discovery.sh verify --base` (and
  `.github/workflows/control-line.yml`) to replay intermediate `GENERATE -> EXECUTE` (`review`) and `EXECUTE ->
  next` (`review-exec`) hop transitions across the PR commit range against each commit's actual parent/child trees
  so hook-skipped transitions fail in CI (`F17`); (b) require `covered` dispositions on critical pending proposals
  in `tests/lib/discovery.py` to cite a verified covering law or exact signed decision (never free-text alone) and
  never silently truncate mandatory critical impact rows above the 100-row cap (`F18`); (c) distinguish real
  red-twin violations from missing executables, shell execution errors (`126`/`127`), or signals in
  `verify_linked_law`, aligning snapshot/runner semantics with `dsharp_strength.sh` (`F19`); (d) reconstruct hop
  transitions in `tests/lib/discovery_history.py` from parent-child commit snapshots, read accepted reviews at
  their acceptance commits instead of `HEAD`, and surface missing or malformed historical reviews as incomplete
  history (`F20`). Done when frozen oracle proves each bypass/corruption fails on a red twin and passes after
  the fix, `t142`–`t148`, `mutants.sh`, `lint.sh`, `D1`, and `enforcement.sh` stay green.
