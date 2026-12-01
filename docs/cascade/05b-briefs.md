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
  ACCEPT (2026-12-01, EXECUTE): C1 55a75d6 LOOP 6/6

- t113-canvas-hardening: [feature] Harden C1 connected canvas review by closing every deferred switch-review finding (R2–R9 from docs/cascade/05b-t112-canvas-review-switch-review.md) and documenting the optional canvas operator workflow in USAGE.md, README.md, and INTEGRATION.md. Scope: (1) bridge/server resilience — reset `_last_seq` on BridgeOwner restart, catch transient StoreError/OSError in `_dispatch_loop`/`_event_pump_loop`, add `reconcile_needed` to `_current_blocker()`, record `dispatched_at` only on actual dispatch (not `batch_wait`/blocked ticks); (2) browser UI empty-state & live UX — handle pre-graph `404`/`500` in `review.js` without aborting SSE bootstrap, wrap reconnect timer in `try/catch` and clear `#offline-banner` on recovery, populate `#context-meta`, toggle `.active`/`aria-selected` on Before/After tabs, listen for `checkpoint_error` SSE events, and clear `#stream-preview` on turn end; (3) feedback & source/HTTP validation — serialize 100-item capacity check, return `409` on corrupt `feedback.json` write, reconcile human follow-ups on `answered` threads, persist terminal `cancelled`/`interrupted` states on non-completed turns, block sensitive directory segments (`secrets/`, `credentials/`) in `source_refs`, report `freshness: "missing"` for absent files, match truncated (>200-line) refs in inspector, reject missing `Host` header (`403`), require JSON-object root and safe int coercion (`400`), enforce 8 MiB `MAX_GRAPH_BYTES` directly in `CanvasStore.write_graph()`/`publish.py`, and reject negative `feedback_revision` on acknowledgments; (4) CLI & orphan hygiene — honor `--stage`/`--slice` on running-server `canvas feedback`, return single-JSON errors across CLI commands, add `SIGTERM` cleanup to `serve --foreground`, increment `feedback.json` revision on `_sync_orphans_locked()`, and add operator docs without altering core BDD behavior or `D1`. Out of scope: C2 evidence collector, C3 graph editor, C4 capture/export, prompt-hook changes. Design: docs/cascade/05b-t112-canvas-review-switch-review.md and docs/cascade/canvas-spec.md.

- t114-canvas-evidence: [feature] Build C2 BDD evidence collection and freshness inspection on the hardened canvas review stack (`canvas/evidence.py`, `canvas/public/evidence.js`, `canvas evidence --collect scorecard`). Allowlisted fixed CLI adapter runs `tests/scorecard.sh` via argument arrays with timeout and bounded output, records exact stdout/stderr, exit code, collector version, repo/hop/slice, HEAD, and before/after `cascade_worktree_sha` in ignored `.cascade/canvas/evidence/`, marks results immediately `stale` if the worktree edits during collection, and preserves nonzero `fail`/`incomplete` verdicts verbatim without converting them to `pass`. Automatically mirrors already-emitted native check/status events over SSE without executing commands from HTTP/browser requests (`GET /api/evidence` stays strictly read-only). Browser evidence panel separates claim, observed check result, and server-computed `current`/`stale`/`unknown` freshness (distinct from source-snapshot freshness), keeping canonical canvas writes inside `cascade_worktree_sha`. Out of scope: C3 graph editing, C4 PNG capture/export, arbitrary command execution, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C2 and AC-07/AC-08/AC-17.

- t115-canvas-editor: [feature] Build C3 interactive human graph editing and spec reconciliation (`canvas/public/editor.js` + `PUT /api/graph` editing flow). Enable pointer and keyboard add/move/rename/delete of nodes and labeled directed edges (`direct`|`async`|`unspecified`) in Before/After views, undo/redo persisted as new canonical revisions, optimistic concurrency (`409` on stale revision/hash), duplicate-ID/dangling-edge rejection, and orphan-thread preservation on anchor deletion. Mark human edits as proposed intent requiring explicit agent reconciliation against the spec's Mermaid diagrams and source code; editing a claim never auto-promotes to BDD acceptance, never rewrites spec Mermaid automatically, and never transfers prior BDD evidence as verified (`stale`/`unknown` preserved). Out of scope: C4 PNG capture/export, multiuser sync, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C3 and AC-09/FR-09.

- t116-canvas-capture: [feature] Build C4 version-bound rendered PNG capture and safe review export/import (`canvas/capture.py`, `canvas/public/export.js`, `POST /api/captures`, `GET /api/captures/<id>`, `POST /api/captures/<id>/upload`, `canvas capture`, `canvas export`, `canvas import`). Capture requests target exact graph revision and `document_hash` (`202 pending`, 15-second timeout, <=4,096 px long edge, valid PNG header/dimension checks, `409` if graph mutates mid-render, explicit unavailable/failed state when no browser is connected with zero unapproved fallback browser/agent launch) and record host image-tool inspection metadata without claiming visual inspection on text-only hosts. Export/import supports schema-validated JSON round-trip preserving node/edge IDs and thread anchors/history, plus Markdown/SVG/PNG export scrubbing bearer tokens, cookies, launch secrets, local absolute paths, and unsafe HTML/scripts. Out of scope: remote hosting, telemetry, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C4 and AC-10/AC-11/FR-10/FR-11.
