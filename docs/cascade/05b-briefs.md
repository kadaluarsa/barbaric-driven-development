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
- t111-canvas-session-bridge: [feature] requested 2026-11-26. Prove a supported control transport to one explicit
  native Codex CLI 0.171.0 session via `codex app-server` while retaining BDD guards, native permissions, the existing
  signing path, exclusive ownership, and feedback execution limits (other host adapters remain visibly unavailable).
  Done when one submitted message is acknowledged and answered in the same session, idle/busy/paused/HALT states behave
  as specified, and crash recovery never blindly duplicates a turn. Capability discovery alone is insufficient. Out of
  scope: canvas UI, a second agent runtime, arbitrary terminal attachment, hook context growth, and unsigned BDD
  transitions. Design: docs/cascade/canvas-spec.md, C0 and AC-13–AC-16; docs/cascade/plans/canvas-plan.md.
  SENDBACK (human, 2026-11-27, EXECUTE 1): the live probe (docs/cascade/canvas-c0-codex-probe.md) gave LOOP 5/6 with
  no product code. Codex 0.171.0 keeps one writer for each thread across processes, but a pending native approval
  lives only as long as the app-server that issued it: when a stdio client exits, the turn is interrupted. The spec's
  stdio adapter, one process for each CLI call, cannot keep an approval for a human, and the stdio-only fixture hides
  the loss. `hooks/list` showed no BDD guard on this machine (the `bdd` plugin is not installed in Codex). GENERATE
  again: a long-lived bridge-owned host process on a private socket, an `approve` path, foreign-turn detection, and a
  fixture that fails a per-call stdio design; re-pin. Decision (human, 2026-11-27): make C0 compatible with Claude
  Code too. Add a `ClaudeCodeAdapter` probed on the same gates (one writer, approval kept until a human answers,
  safe stop, hooks, restart recovery). Each host gets connected mode only with its own live evidence; a host whose
  gate fails stays visibly unavailable.
  Decisions (human, 2026-11-27, GENERATE round 2, critique C1, C2, C5): (1) for Claude Code, detection of a foreign
  transcript write (`foreign_driver`, dispatch stops) passes the "one writer" gate; (2) the slice is done when the
  fixture oracle passes and the probe record shows each live gate result, even if no host reaches connected mode;
  (3) the self-approval check by process ancestry is accepted for C0 with its same-uid detach limit; a stronger human
  confirmation belongs to the C1 browser UI.
  SENDBACK (human, 2026-11-27, EXECUTE 2): LOOP 4/6. The build (`canvas/`, f44de15 and cf3c8af) passes the frozen
  oracle (AC1–AC6), D1, lint and enforcement. `tests/mutants.sh` gave `MUTANTS 28/40 killed`, in the goal and in
  `REGRESS:`. Of the 12 survivors, 5 look equivalent (02884988, 038354da, 03b29cfa, 03f72bea, 052aa1b6) and 7 are
  oracle gaps: 00390744 (`native_approval` blocker with no active turn), 025cf25d (`stale_probe` executable binding),
  032721a0 (approval `input` on `accept`), 04113b04 (a batch left open by a dead owner must block dispatch before
  `reconcile`), 0411603b (live-probe stop gate with an unconfirmed stop), 0457f508 (budget `stop_unconfirmed`),
  05ebbcfa (Linux `SO_PEERCRED`). The live probe (docs/cascade/canvas-c0-codex-probe.md, "EXECUTE round 2") kept
  both hosts unavailable: Codex fails the hooks gate (no `bdd` plugin); Claude Code in `plan` mode sends no
  `can_use_tool` (the model refuses writes itself, and the host runs `python3` and `curl` without asking), and the
  ownership rule flags host-written records (root `attachment` records from `SessionStart`, `[Request interrupted
  by user]`). GENERATE again: oracle tests and fixture modes for the 7 gaps (an ignored or refused interrupt, a tick
  between `connect` and `reconcile` after an owner crash, an `accept` decision, a moved executable, a Linux or
  simulated `SO_PEERCRED` peer check); decide the Claude Code approval gate under `plan` mode and the ownership-rule
  shapes; carry the equivalent rows for the human to sign; re-pin. Keep the built `canvas/` code as the starting
  point for the next EXECUTE.
  ACCEPT (human, 2026-11-27, GENERATE 3): spec, plan and oracle (4575856) approved with the recommended answers:
  (1) the Claude Code probe's approval turn runs in `default` mode and the owner always denies it; (2) Claude Code
  `plan` mode is accepted for `GENERATE`/`NONE` in C0 as the host's native rule, with the BDD hooks in the managed
  session under it (critique C2); (3) root non-prompt records before the owner's first prompt and the
  `[Request interrupted by user]` record are the host's; (5) C0 may close with fixture proof plus the live probe record
  when no host passes every gate (critique C1). The 5 equivalent-mutant rows were signed during GENERATE 3.
  SENDBACK (human, 2026-11-27, EXECUTE 3): LOOP 4/6. The build (`canvas/` at d3e40e8) passes the frozen oracle
  (AC1–AC6), D1, lint and enforcement. `tests/mutants.sh` gave `MUTANTS 30/40 killed (the 40 lowest ids of 83)`, in
  the goal and in `REGRESS:`. Survivors: 02bb4768 (Codex `one_writer` gate deleted), 423ca8b4 (Codex round-trip check
  `and`->`or`), 158ea3aa (Codex approval turn-end match), 5e28e756 (Codex `probe_live` returns no details), 33138429,
  668e5a1c, 09a6bdf7 (Claude Code scope turn and `phase_scope` outside `plan` mode, never run in an EXECUTE repository),
  258edb17 (second-writer wait deleted), 3cfb9bf6 (adopted ids not persisted across an owner restart): oracle gaps;
  07e9e866 (preamble `and`->`or`): equivalent candidate. Live (canvas-c0-codex-probe.md, "EXECUTE round 3"): Claude Code
  2.1.318 passes every gate and a connected round trip (`PONG`); Codex stays at the hooks gate (no `bdd` plugin). The
  hop also fixed the owner launch for a target repository outside this one (`PYTHONPATH`), with no oracle test yet.
  GENERATE round 4: oracle tests and fixture modes for the 9 gaps and the owner launch; show each survivor killed
  against the current `canvas/` (the next EXECUTE mutates only lines it changes); draft the equivalent row for the
  human. Keep the built `canvas/` code (d3e40e8) as the starting point; product code changes only for a bug a new
  test finds.
  ACCEPT (human, 2026-11-27, GENERATE 4): spec (changes 10-11), plan, critique dispositions C1-C10, 83-mutant kill check (80/83 + 3 signed equivalents), and oracle (938e807) approved.

- t112-canvas-review: [feature] Build connected canvas review on the accepted session bridge: auto-open at review, publish a complete graph at workflow checkpoints, and deliver a single anchored question with a streamed answer on its
    original thread. Done when the supported journey needs zero manual terminal relay/read/publish/refresh actions after initial connection, while approvals remain in the existing BDD flow. Out of scope: advanced evidence collection, human graph
    editing, image export, remote access, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C1 and AC-01–AC-06/AC-12/AC-14–AC-17.
  ACCEPT (human, 2026-11-29, GENERATE 1): spec, plan, critique dispositions C1-C10, and oracle (7dc2e84) approved with recommended answers: (C1) C1 may close on deterministic fixture + loopback HTTP/SQLite/UI proof while live host
    auth/plugin gaps persist; (C2) native approvals stay terminal-only in C1 with read-only UI display; (3) optional bdd canvas dispatch in install-global.sh and non-counting skip line in tests/doctor.sh approved.
  SENDBACK (2026-11-29): fix check_ui.mjs ESM imports
  ACCEPT (2026-11-29, GENERATE 2): oracle 220bc64
  SENDBACK (2026-11-29): fix AC8 cp -R and AC7 hermetic doctor
  ACCEPT (2026-11-30, GENERATE 3): oracle 6c10e4f
  SENDBACK (2026-11-30): strengthen oracle for 6 mutant survivors
  ACCEPT (2026-11-30, GENERATE 4): oracle 20dc7cd
