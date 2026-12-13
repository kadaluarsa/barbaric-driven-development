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






- t117-canvas-state-ignore: [bug-fix] The canvas writes secrets into a user repository that git does not ignore. Evidence (2026-12-13, Stage 11 upgrade check): the pack at `a6286cd` was installed into a scratch repository, the pack was upgraded to `8cfcb68`, `install-global.sh` was run again (see t118: the old `bdd` script has no `canvas` case), and `bdd canvas serve` started. `git status` then showed `.cascade/canvas/server.json` (it contains `bearer_token` and `launch_secret`), `server.pid`, `server.lock`, `server.log` and `bridge.db` (it contains question text) as untracked. `git add -A && git commit`, the command that USAGE.md tells the user to run after an upgrade, committed all five files, and no hook refused. Cause: `install.sh` ignores only named `.cascade/*` paths (`install.sh:247`), and no canvas code ignores its own directory. Fix: every canvas code path that creates `.cascade/canvas/` uses one helper. The helper writes `.cascade/canvas/.gitignore` with the single line `*` when that file does not exist. Do not change `install.sh`. Release: set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `.codex-plugin/plugin.json` to 3.5.13, and add a 3.5.13 CHANGELOG entry. That entry is the first one to name the canvas companion (t111–t117). Done when: in a new git repository with no ignore rule for `.cascade/canvas/`, each of `python3 -m canvas status`, `serve` then `serve-stop`, `probe --host claude-code` (not live), `ask`, `context`, `publish`, `evidence` and `export` leaves no path under `.cascade/canvas/` in `git status --porcelain --untracked-files=all`; `git add -A` stages no such path; a `.cascade/canvas/` directory without `.gitignore` gets the file at the next canvas call; `install.sh --check .` reports no drift; the four version files agree. The frozen oracle fails on the tree before the fix. Out of scope: `install.sh`, other untracked files, prompt-hook changes (D1). Design: docs/cascade/canvas-spec.md, Local derived state and Security and privacy. Send-back 2026-12-13 (EXECUTE round 1, signed in the dialog): `MUTANTS 15/16`; survivor `10c2e934` on `tests/ac/t110_lesson_escalation.sh:181` because the oracle did not run t110. GENERATE round 2 adds that run line to the oracle.

- t118-canvas-entry-points: [bug-fix] A user who upgrades BDD cannot start the canvas. Evidence (2026-12-13, same scratch setup as t117): (1) `bdd upgrade` pulls the pack only, so `~/.local/bin/bdd` stays the script from the old `install-global.sh`. That script has no `canvas` case, and `bdd canvas status` prints the help text and exits 0. (2) USAGE.md §B30 names `python3 -m canvas <subcommand>` as an entry point. In a user repository it fails with `No module named canvas`, because `install.sh` does not ship `canvas/`. (3) A user with only the plugin has no entry point: no `bdd` command and no slash command. (4) In a user repository, `tests/doctor.sh` prints `optional companion absent` while `bdd canvas` works, because it looks for `canvas/__main__.py` in the repository (`tests/doctor.sh:220`). Fix: (a) after a successful `bdd upgrade` pull, the `bdd` script runs `install-global.sh` from the updated pack, so new subcommands arrive with the pack. (b) An unknown `bdd` subcommand exits 2 and prints `bdd: unknown subcommand <name> — if the pack is newer than this script, run: bash <pack>/install-global.sh`. (c) `bdd` finds the pack in this order: `$BDD_PACK`; the directory in `~/.config/bdd/pack` if it exists; the `installPath` of `bdd@bdd` in `~/.claude/plugins/installed_plugins.json`. After `claude plugin update bdd@bdd`, `bdd canvas` then runs the current plugin version. (d) Add the plugin command `commands/canvas.md` (`/canvas <subcommand>`). It runs the canvas from the plugin root with the user's arguments, prints the JSON output verbatim, and never signs, approves or changes hop state. (e) `tests/doctor.sh` looks for the companion in `$BDD_PLUGIN_ROOT`, then in the pack that `bdd pack` prints, then in the repository. When it finds it, it prints `available at <pack> (not probed — run bdd canvas probe --host <host> --live)`. The line stays non-counting. (f) USAGE.md §B30, README.md and INTEGRATION.md give the entry point for each install type (standalone, plugin). They also give the one-time step for a user who upgrades from 3.5.12 or earlier: run `install-global.sh` once, because the old `bdd` script cannot update itself. Release 3.5.14. Done when: in a fixture `HOME`, with the `bdd` script that this slice writes, `bdd upgrade` to a newer local pack commit makes `bdd canvas status` print JSON; with no `~/.config/bdd/pack` and a fixture `installed_plugins.json`, `bdd canvas status` runs from that `installPath`; an unknown subcommand exits 2 with the hint; `commands/canvas.md` exists and names no permission-bypass flag; `tests/doctor.sh` in a user repository with an available pack prints the `available at` line and the `DOCTOR k/n` total does not change; `bash tests/enforcement.sh` stays green. The frozen oracle fails on the tree before the fix. Out of scope: a Codex-specific entry point, prompt-hook changes (D1). Design: docs/cascade/canvas-spec.md, FR-12 and CLI and API contract.

- t119-canvas-reentry: [bug-fix] A user cannot get back into the canvas browser view. Evidence (2026-12-13, same scratch setup): (1) `serve` and `start --serve` print `url` without the launch secret. That URL shows only `unauthorized`, and no command gives a working URL; the tester had to read `.cascade/canvas/server.json`. (2) `--open` opens the browser only at the first agent publish for each stage, slice and hop in one server process (`canvas/server.py:269-289`). After a restart with an existing graph, nothing opens. (3) The unauthorized page shows `undefined • undefined • undefined undefined undefined • rev undefined` in the header and gives no instruction. (4) An open tab does not react to a new `#launch=` fragment, because a fragment change does not reload the page. (5) Thread messages show raw Markdown (backticks and `**`). Fix: (a) add `bdd canvas open [--print]`. The CLI sends its bearer token to a new route on the running server (for example `POST /api/launch`). The route makes a new one-time launch secret, cancels the unused old secret, and the new secret expires after 120 s. A browser origin gets `403` on this route. `open` starts `CANVAS_OPEN_CMD`, `open` or `xdg-open` with the URL. `--print` writes the URL to stdout only. The secret never goes to `server.log`, to other command output, to exports or to events. The JSON output of `serve` and `start` adds `"open": "bdd canvas open"`. (b) With `--open`, the server opens the browser at start when the current stage and slice already have a graph. Otherwise it opens at the first publish, as now. (c) The unauthorized page says `Not signed in to this canvas. Run bdd canvas open in the repository terminal.` The header shows `—` for an unknown field and never shows `undefined`. (d) A `hashchange` that has `#launch=` runs the bootstrap again and then removes the fragment. (e) Thread messages show a safe Markdown subset: inline code, bold, italic, fenced code and line breaks. Build these only with DOM nodes and `textContent`; do not use `innerHTML`; raw HTML stays text. Release 3.5.15. Done when: `bdd canvas open --print` returns a URL that authenticates once; a second use, an expired secret and the replaced old secret get refused; a browser-origin request to the mint route gets `403`; `server.log` does not contain the secret; a restart with an existing graph and `--open` calls `CANVAS_OPEN_CMD` once; the UI fixture shows the unauthorized text with no `undefined`, re-bootstraps on `hashchange`, and renders the Markdown subset with no HTML injection; `grep -rn innerHTML canvas/public` finds nothing; the t112–t116 acceptance suites stay green. The frozen oracle fails on the tree before the fix. Out of scope: remote access, new auth schemes, prompt-hook changes (D1). Design: docs/cascade/canvas-spec.md, Security and privacy and Browser layout. Send-back 2026-12-14 (EXECUTE round 1, chosen in the dialog): `T119 90/90`, t112–t116 green, `MUTANTS 39/40`; survivor `32a4fb22` (`start_new_session=True` to `False` on the `bdd canvas open` launcher, `canvas/cli.py:263`) is not equivalent: without its own session, Ctrl-C or a terminal hangup in the 3 s wait also kills the browser launcher, and the oracle never checks the launcher's session. GENERATE round 2 makes the slow test launcher record its session id and AC5 check that it differs from the CLI's.

- t120-canvas-spec-publish: [feature] No step of a normal hop publishes a canvas graph, so the canvas never opens during a hop. Evidence (2026-12-13): `AGENTS.md`, the stage files, `hooks/` and `.claude/hooks/` do not name the canvas. A graph appears only after a manual `bdd canvas publish`, or when the bridge session puts a `GRAPH_JSON_BASE64` line in a feedback reply (`canvas/bridge.py:101-108`). Each 05b spec already has `## Before vs after` with a before and an after Mermaid block (`tests/lib/critique.py:82`). Fix: (a) while the canvas server runs, it watches the spec of the current hop, `docs/cascade/<CURRENT_STAGE>-<CURRENT_SLICE>.md`, with `os.stat` polling at 2 s or less. The watch makes no model call and runs no command. (b) When the `## Before vs after` section of that spec changes, the server converts its two Mermaid blocks to one schema-v1 graph (first block `before`, second block `after`) and publishes it through `CanvasStore` with `reconciliation.status: "spec_derived"` and `bdd_acceptance: false`. (c) The converter accepts this `flowchart`/`graph` subset only: direction `TD` or `LR`; nodes `ID`, `ID[label]`, `ID["label"]` and `ID(label)`; edges `-->`, `-->|label|` and `-- label -->` (`delivery: direct`) and `-.->` (`delivery: async`). It puts nodes on a fixed grid. (d) For any other syntax, the server publishes nothing, keeps the last graph, and sends a `checkpoint_error` event that names the spec line. (e) The server never replaces a graph whose status is `agent_published`, `human_proposed`, `reconciled` or `unresolved_disagreement`. In that case the review drawer shows `spec changed after this graph`. (f) The first spec-derived publish for a stage and slice opens the browser when `--open` is set. (g) Add `bdd canvas publish --from-spec`, which does the same conversion from the terminal under the same rules. (h) USAGE.md §B30 describes the journey: start the canvas once, run the hop, the canvas opens on the spec diagram, ask questions in the browser, sign edges in the terminal. The derived graph is a canonical canvas file and follows canvas-spec Evidence rule 5. Release 3.5.16. Done when: in a fixture repository with `CURRENT_HOP: GENERATE`, stage `05b`, slice `s1` and a spec with `## Before vs after`, the server publishes revision 1 with status `spec_derived` and the expected node IDs, labels and edges within 5 s, and calls `CANVAS_OPEN_CMD` once; an edit to that section makes revision 2; no edit makes no new revision; after an agent publish, a spec edit leaves the graph unchanged and the drawer notice appears; unsupported Mermaid gives `checkpoint_error` with the line number and leaves the graph unchanged; the server writes nothing to hop state, the envelope, law shards or oracle files; `bash tests/inv/D1_context_budget.sh --grow 400` stays green. Out of scope: other Mermaid syntax, sequence and state diagrams, hook changes, prompt-hook changes (D1), automatic agent publishing. Design: docs/cascade/canvas-spec.md, Main flow: GENERATE review and FR-14.
