# Archived briefs (t102) — closed slices, verbatim
- stage-reads-manifest: Every hop currently carries context for stages it is not running. A stage 08
  hop re-reads 01's problem statement and 02's JTBD in full, though it needs only the invariants and
  the stage 05 technical design — so per-hop context grows with the accepted-artifact pile rather than
  with the work. Give each stage in `product-e2e-gre-pipeline.md` an explicit `reads:` line naming the
  prior artifacts that stage actually consumes, and teach the GENERATE and EXECUTE hop shapes to load
  exactly that list and nothing else. The 22-hop floor is the method and stays; what goes is each hop
  paying for stages it is not on. Done when every stage 00–11 carries a `reads:` line, the hop shapes
  cite it, and a test asserts no stage's manifest names an artifact from a stage that has not been
  accepted yet.
- t52-environment-independent: `T52` asserts `DOCTOR n/n` in the pack's own checkout, which is a fact
  about the machine running it rather than about the code. CI checks out a fresh clone, `core.hooksPath`
  is unset there — it is git config and does not travel with a tree — so doctor correctly reports Layer 1
  dead, and T52 fails. It passed locally only because this machine had `core.hooksPath` set from an
  earlier install, and it could never have passed in CI. The failure is real but it is the test's, not
  doctor's: a test that depends on ambient configuration asserts nothing about the thing it names, and
  the fix is not to make doctor lenient about a genuinely dead layer. Replace the ambient-health
  assertion with a constructed positive control — a scratch repo with `core.hooksPath` set, where that
  check must be green — keeping every behavioural assertion T52 already makes (the three red twins, a
  skip never counted as green, branch protection never claimed as checked, a bare repo diagnosed rather
  than crashed on, one command file byte-identical in both trees). Done when `bash tests/enforcement.sh`
  passes both with `core.hooksPath` set and with it unset, proving the test no longer reads the
  environment it runs in.
- bdd-doctor: `bdd check` (`install.sh --check`) answers one question — do the shipped files still match
  the pack: version, per-file SHA, nothing gitignored, hooks wired. That is the pack's *files* being
  intact, which is not the same as the pack *working*. Nothing today asks whether the laws are in force,
  whether the hop state is coherent (a hop open on a slice whose spec doc does not exist, an `AUTOPILOT:`
  entry naming a slice nobody briefed), whether `core.hooksPath` actually points at `.githooks`, whether
  Layer 0 exists at all, or whether the farm still runs end to end. A repo can pass `bdd check` with
  every byte correct and still have a dead pipeline. Add `/bdd doctor` — `tests/doctor.sh`, plus a
  `doctor` case in the `bdd` launcher and a command file — that runs the checks in I18's layer order
  (Layer 0 CI, Layer 1 git hooks + `core.hooksPath`, Layer 2 agent hooks, pack integrity via
  `install.sh --check`, laws via `dsharp_strength.sh`, hop-state coherence, the `reads:`/`stages`
  manifests, then the farm) and prints one line per layer plus `DOCTOR k/n`, exiting non-zero unless
  k=n. It composes existing scripts wherever one exists and never re-implements their verdicts; the new
  checking is the hop-state coherence and the Layer 0/`hooksPath` probes. Done when `bash
  tests/doctor.sh` prints `DOCTOR n/n` in this repo, a red twin proves each new check can fail
  (`DOCTOR_MUTANT=<check>` breaks one and the run must go red), `bdd doctor` and the command file reach
  it, and a fresh `install.sh` into a scratch repo yields a tree where doctor runs and names its own
  gaps rather than crashing.
- stage-template-split: `product-e2e-cascade.md` holds all twelve stages' spec templates in one 31 KB
  file, and a hop uses exactly one of them. Split the templates into `docs/cascade/stages/NN-<name>.md`
  and reduce the parent file to a dispatch index that points at the stage in play. Done when the parent
  is under 4 KB, every stage template lives in its own file, and a test asserts the index names every
  file present and no file is orphaned.
- invariant-card: Invariants I1–I18 are the part of `product-e2e-gre-pipeline.md` actually consulted
  mid-hop, but they sit inside a 32 KB document that must be loaded whole to reach them. Extract them
  to a standalone `docs/cascade/invariants.md` card of roughly 1 KB, leave a pointer behind, and have
  the hop shapes cite the card. Done when the card exists, the pipeline doc references rather than
  restates I1–I18, and `tests/loop.sh` reads the card.
  Absorbed by t102-doc-disclosure (2026-11-12).
- t53-bdd-disable: There is no way to stand the pipeline down. Debugging something unrelated inside a
  BDD repo means hand-unsetting `core.hooksPath` and hand-stripping the `hooks` key out of
  `.claude/settings.json`, then remembering to put both back — and a half-restored repo reports as
  `UNWIRED` drift, which reads like damage rather than like a switch someone left flipped. Add
  `bdd disable [repo]` and `bdd enable [repo]`: disable stands down Layer 1 (git hooks) and Layer 2
  (agent hooks), stashing the exact prior state under `.cascade/disabled/` so enable restores it
  byte-for-byte; it never touches Layer 0, so CI stays red and the merge gate still refuses. Every
  status surface — `bdd status`, `bdd doctor`, `install.sh --check`, the `seam.py` prompt banner —
  leads with `BDD DISABLED` so a forgotten disable cannot masquerade as a green pipeline. Done when
  disable/enable round-trip `core.hooksPath` and `.claude/settings.json` exactly, `.cascade/disabled/`
  is gitignored so a disable can never be committed, `install.sh --check` distinguishes DISABLED from
  DRIFT, and a red twin proves Layer 0 survives: with the repo disabled, the CI workflow is unchanged
  and `bash tests/barbar.sh merge` still REFUSES.
- t57-spec-critic: The human is the only critic of a spec+plan before it is built, and a human who lacks
  the expertise misses exactly the gaps that matter; the first independent reviewer (the stage-10
  auditor) arrives after the code exists, when a gap costs a rebuild instead of an edit. On every
  GENERATE hop of 05 / 05b, after the spec+plan are drafted, dispatch a fresh subagent with no memory of
  writing them. It first challenges the **brief** (is this the right problem; does it conflict with the
  envelope), then the spec+plan, and writes `docs/cascade/<stage>-<slice>-critique.md`: at most 10 rows,
  severity-ranked, `| C# | severity | finding | evidence | DISPOSITION |`, kept verbatim. Evidence is a
  runnable command or a quoted `path:` line; a row with neither is marked `UNEVIDENCED` so the human sees
  which findings rest on the critic's word. The author fills every DISPOSITION: `fixed <where>`,
  `rejected <reason>`, or `human <question>` (raised at the edge). Every spec also carries a
  `## Before vs after` section with a mermaid diagram and a plain-language `## Benefits and trade-offs`
  table, so a non-specialist can judge the change; the critic checks the diagram matches the plan. The
  critic is advisory — it never passes or fails a spec; `tests/critique.sh` checks only that the critique
  exists, its rows keep their shape, every row is dispositioned, and the two spec sections are present.
  The stop hook and the autopilot GENERATE→EXECUTE edge refuse while it is red. Done when `bash
  tests/critique.sh` passes on a critiqued slice, a red twin (`CRITIQUE_MUTANT=missing|undispositioned|rewritten|nodiagram`)
  makes each case go red, the GENERATE edge is refused without a green critique, and stages 01–04 / 11
  are untouched.
- t58-divergence: The design is the agent's first idea — stage 05 asks for one stack and one rejected
  alternative — so the human never sees options they did not know to ask for. Opt-in per slice: a brief
  tagged `[diverge]` makes its GENERATE hop dispatch N subagents (default 3, `DIVERGE_N`) before the
  spec, one always the boring baseline (so "prefer boring technology" survives as the default to beat),
  the others each under a different forbidden pattern or single priority. Each writes one entry in
  `docs/cascade/05b-<slice>-candidates.md` with `approach`, `constraint`, `gives up`, `regret when`,
  `failure modes` and `falsifier` (a cheap command or experiment that would prove it wrong); the t57
  critic ranks them, advisory only. The human signs the pick as a `CHOSEN: <C#> — <reason>` line inside
  `<EDIT>`; autopilot always stops for that choice with a halt naming the candidates and their
  falsifiers. `tests/diverge.sh` checks ≥N candidates, every field filled, distinct `constraint`s, and
  no two `approach` texts near-duplicate (token-overlap threshold) — it guarantees distinct text, not
  real novelty, and the spec says so. Done when `bash tests/diverge.sh` passes on a tagged slice, a red
  twin (`DIVERGE_MUTANT=clone|missing-falsifier|no-baseline`) makes each case go red, an untagged slice
  runs GENERATE exactly as today with `bash tests/enforcement.sh` green, and autopilot stops rather than
  chooses on a `[diverge]` slice.
- t59-scale-hardening: A stress test on a synthetic ten-year repo (60,060 tracked files, 10,000 spec docs,
  150 laws, 3,000 audit rows) showed the per-action layers stay flat (hooks under 100ms, a 10-file commit
  195ms), but three things grow with the repo, and two of them turn a check off without saying so.
  `cascade_worktree_sha` forks one `git hash-object` per file: 235s at 60k files, so `loop.sh` took 217s
  with a single `true` validator. The Stop hook runs that same fingerprint under a 120s timeout and
  treats a timeout as "cannot verify, let it through" (`stop_guard.py:229–234`), so past roughly 30k files
  the I10 "tree changed after the loop passed" check silently stops running; the stage-10 branch does the
  same under 900s around a full `audit.sh` (`stop_guard.py:203–208`). `sign.sh` forks one `grep` per doc
  to find `<EDIT>` blocks: 38s per signature, where one `git grep` takes 61ms. And autopilot accepts a
  slice's spec doc by substring match (`tests/lib/autopilot.py:83`), so after years of slugs an old
  `05b-login-rate-limit.md` satisfies a new slice `login`. Make the fingerprint cost scale with what
  changed, not with the size of the repo (git's own index and stat cache); make a check that cannot
  finish say so and refuse, never pass; find `<EDIT>` files in one process; match the spec doc exactly.
  Verdicts must not change on any tree the current code can check in time (I18). Done when the
  fingerprint stays under 1s on the 60k-file fixture and still changes on a one-byte edit, a timed-out
  Stop-hook check refuses the edge with a message naming the cause and the command to run by hand,
  `sign.sh` finds the same `<EDIT>` files as today, a slug that is only a substring of an older spec
  name no longer counts as its spec, and `bash tests/enforcement.sh` stays green.
- t62-loop-runners: `tests/loop.sh` runs every `VALIDATOR:` line as its own opaque process, one after
  another (`tests/loop.sh:107-115`), and throws the output away. On a Gradle product every line is a
  separate `./gradlew` build, so each one pays client startup plus configuration of the whole build
  (every module, every plugin, AGP on Android) before a single test runs, and every loop pass repeats
  that N times; a failing line prints only `FAIL <cmd>`, so the agent re-runs the build by hand to see
  why. The pack treats a build tool as a process spawner when the build tool already owns a task graph,
  a scheduler and an input-keyed cache. Split *what to verify and the verdict* (the pack) from *how to
  run it* (a runner): a runner takes the hop's whole validator list and returns one verdict per line.
  The `shell` runner is today's behaviour and stays the default for anything it does not recognise. A
  `gradle` runner recognises plain Gradle lines in an **unchanged** `goal.md`, runs them as one
  `--continue` build, and scores each line from Gradle's own task outcomes and test results; any line or
  outcome it cannot attribute with certainty is re-run alone, today's way, so a faster loop can never
  report a verdict the sequential loop would not. Letting tests from different lines share one test JVM
  (faster, but a real verdict risk) is not the default: only a human-signed decision turns it on, and never
  for a law's `check:` line. In plugin mode, the first session after a plugin update refreshes the repo's
  pack-owned files itself when the cascade is idle, the tree is clean and no pack file was edited, and
  otherwise names the one command to run. Every line gets a log under `.cascade/loop/`, its time,
  and on FAIL the failing tests or the log's tail. Upgrading needs no edit to `goal.md`, the envelope or
  any law; `LOOP k/n`, the `PASS`/`FAIL` lines, the receipt and the merge gate keep their contracts.
  Done when, on a Gradle fixture with a deliberately slow configuration phase, N validators cost one
  configuration per wave of non-clashing lines instead of one per line (one in total with signed merging); a verdict matrix (pass, fail, shared task, compile error, no matching
  tests, mixed shell and Gradle lines) is identical to the sequential loop line by line; an old repo's
  `goal.md` runs unchanged after `install.sh`; and `bash tests/enforcement.sh` stays green.
- t63-quiet-stop-guard: Every nudge from `stop_guard.py` reaches Claude by exiting 2 with stderr, which
  Claude Code also renders to the human as a red "Stop hook error". The guard is working, but the label
  reads as a crash, and two messages are wrong besides: the I1 nudge tells the agent to print "the
  invariant block", which AGENTS.md forbids at a hop edge, and the autopilot branch and the final I1 check
  match the edge strings against raw text, so an explanation that quotes them in a code span is mistaken
  for a closed hop and starts a signed autopilot run nobody asked for (`halting()` already strips code
  spans; the other checks do not). Send the agent-facing nudges (I1 edge missing, autopilot continue,
  halt missing its block, I10 no evidence, spec gate red) through the quiet channel the hooks API
  provides for Stop, `hookSpecificOutput.additionalContext` on exit 0, instead of stderr on exit 2, and
  keep the human-facing stops (wall-clock budget, continuation cap, punch cap) visible. The quiet channel
  does not set `stop_hook_active` on the next stop, so the "fires at most once per stop" bound must come
  from the guard's own per-prompt marker, not the event field. Match every edge string with code spans
  and fences stripped, and drop "invariant block" from the I1 text. Verdicts must not change (I18): every
  case that blocks today still sends the agent back, and every case that passes still passes. Done when
  `bash tests/enforcement.sh` asserts the new channel for each nudge, a quoted edge in a code span no
  longer counts as a hop ending, a guard that nudges twice for the same prompt is a red twin, and a live
  session shows no "Stop hook error" for a missing edge line.
- t64-law-harness-jvm: On a Gradle product every D# costs two builds: `tests/dsharp_strength.sh` runs a
  law's `check:` and then its `break:` as separate commands, so N laws are 2N `./gradlew` invocations,
  each paying JVM start, configuration and compilation before one assertion runs. At a thousand laws
  that is hours per farm run, and `DSHARP_JOBS` does not help because concurrent builds in one project
  queue on Gradle's own locks. Ship a JVM law harness: red twins become runtime switches
  (`-Dinv.mutant=D7`, read only in test wiring, the Gradle form of the template's `INV_MUTANT=D1`), and
  a JUnit 5 extension runs each law test twice inside one test task, once plain (must pass) and once
  with its mutant on (must fail), writing both outcomes to JUnit XML. `dsharp_strength.sh` gains a
  `gradle` scoring mode that runs one build per module and reads the XML into the same per-law GREEN /
  RED / THEATER / UNPROVEN verdicts. A law whose `break:` is not a mutant switch keeps the old two-
  command path. Builds on t62's Gradle runner and must not land before it. Verdicts must not change
  (I18). Done when a fixture with many laws in two modules scores in one build per module with a
  `DSHARP k/n` and per-law lines identical to the sequential run, a mutant switch that leaks into the
  plain run is a red twin that goes red, and `bash tests/enforcement.sh` stays green.
- t65-verdict-cache: Every farm run re-proves every law even when nothing it depends on has changed, and
  a red twin's verdict only moves when its test or the code it guards moves. Cache each law's verdict
  under a key made of its `check:` and `break:` text, the content hashes of the inputs it depends on (its
  `path:` file and, on Gradle, the source sets of its module and the modules that module depends on), the
  toolchain version (`gradle --version`, JDK) and the pack version; a hit reuses the verdict and prints it
  marked `cached`, a miss runs the law. On Gradle, also turn on the build cache for law runs
  (`--build-cache`, with an optional remote cache URL signed in the envelope's locked decisions) so an
  unchanged module's test task comes back FROM-CACHE. Only GREEN verdicts are cached; RED, THEATER and
  UNPROVEN always re-run. The merge gate may opt out with `DSHARP_CACHE=off`, and CI's nightly run always
  does. A cache that cannot compute a key misses, never hits (I18). Done when a second run on an
  unchanged tree scores every law from cache with the same `DSHARP k/n`, a one-byte edit to a guarded
  file re-runs exactly the laws that depend on it, a forged cache entry whose key does not match is a red
  twin that is ignored, and `bash tests/enforcement.sh` stays green.
- t66-affected-laws: `tests/loop.sh` requires every in-force D# `check:` in `/goal` on every EXECUTE hop
  (I13, `tests/loop.sh:81-93`), so a hop that edits one module still pays for every law in every module,
  and the cost grows with the age of the repo instead of the size of the change. Add affected-law
  selection: map each law to the files and Gradle modules it guards (from `path:`, plus the module's
  project dependencies read once from Gradle), and on a hop run only the laws whose map intersects the
  diff against the hop's base. Selection fails closed: the full set runs when the diff touches build
  logic (`build.gradle*`, `settings.gradle*`, `gradle/libs.versions.toml`, `buildSrc/`, convention
  plugins), a module marked shared, any file no law maps, or when the map cannot be built. The schedule:
  each hop runs affected checks; the merge gate runs every check plus affected twins; the nightly CI job
  runs everything. Laws not run are printed as `not affected`, never as passing, and an omitted law is
  still a FAIL (I13). Done when a fixture hop that edits one module runs only that module's laws and its
  dependents', every fail-closed trigger runs the full set, a constructed diff whose affected law is not
  selected is a red twin that goes red, and `bash tests/enforcement.sh` stays green.
- t67-envelope-shards: The agent reads all of `docs/cascade/envelope.md` at the start of every hop
  (AGENTS.md, read-list item 2), so per-hop context grows with the number of laws ever written: at a
  couple of thousand D# lines that is a large token cost before any work starts, and a human reviewing
  one law scrolls past all the others. Let laws live in per-module shards, `docs/cascade/laws/<module>.md`,
  in the same D# format, with `envelope.md` keeping locked decisions, accepted artifacts and an index of
  shards. `tests/lib/laws.py` reads the envelope plus every shard (ids must stay unique across all of
  them; a duplicate is FATAL), hooks guard shard D# lines exactly as they guard envelope ones, and the hop
  read-list loads only the shards the slice's spec names, plus any shard t66 marks affected. An envelope
  with no shards behaves exactly as today. Done when a repo split into shards gives the same `DSHARP k/n`,
  per-law verdicts and `laws.py --count` as the unsplit one, a duplicate id across shards and an
  unsigned shard D# edit are both red twins, `install.sh` ships the shard layout as optional, and
  `bash tests/enforcement.sh` stays green.
- t68-law-retirement: Laws only accumulate. Nothing records that a law was superseded or that the
  behaviour it guards was removed, so after years the set carries dead laws whose checks still cost
  builds, near-duplicates that guard the same thing twice, and laws nobody can explain. Add a human-
  signed retirement: a D# line may carry `retired: <date> — superseded by D# | removed — <reason>`, signed
  like any other D# change; a retired law is not scored and not required in `/goal`, is listed by
  `dsharp_strength.sh` as `RETIRED` with its reason, and stays in git history. Add law grouping: several
  D# ids may name one shared test class with distinct mutant switches, so one test task proves a family.
  Add `bash tests/laws_report.sh`, which flags candidates for a human to review (laws whose `path:` no
  longer exists, laws with identical `check:` commands, laws with no change to their guarded files in a
  configurable number of years) and never retires anything itself. Retirement may never be used to drop
  a RED law to make a gate pass: a law that is RED at the time of signing cannot be retired in the same
  hop (I18). Done when a retired law drops out of scoring and `/goal` with a `RETIRED` line, retiring a
  currently RED law is refused, the report finds each seeded candidate in a fixture, and
  `bash tests/enforcement.sh` stays green.
- t69-gradle-tuning: After t62, t64 and t65 cut how many Gradle builds run, each remaining build is still
  slower than it needs to be. Have the Gradle runner pass the settings that make repeat builds cheap,
  and nothing that changes a test result: configuration cache (`--configuration-cache`, falling back
  per build with a logged reason when a project is not compatible), a daemon kept warm across lines
  and laws within one run, `--offline` when the dependency cache is already populated, and
  `maxParallelForks` sized to the machine for law test tasks instead of separate concurrent builds.
  Split the nightly full run across CI runners by module (a job matrix over t66's module map), each
  shard scoring its own laws and a final job joining them into one `DSHARP k/n`. Any flag a product's
  build rejects is dropped for that product with a logged reason, never forced. This is the last slice
  of the scale work: bump the pack to the next minor version above what is on main when it lands, with
  a CHANGELOG entry covering t63–t69 and measured before/after numbers on the t62 fixture. Verdicts must
  not change (I18). Done when the fixture's full farm run is measurably faster with identical verdicts,
  a project that rejects the configuration cache still scores correctly, the split nightly job's joined
  score equals a single-machine run, the version and manifests are bumped, and
  `bash tests/enforcement.sh` stays green.
- t74-inv-new-file-skip: `.githooks/pre-commit` exits 1 with no message when a commit adds any file under
  `tests/inv/` that is not named `test_D<N>…` (reported from a downstream repo on 2026-10-21 for a red-twin mutant,
  `tests/inv/mutants/D49.patch`; reproduced on `6703437`). The id-extraction line in the tests/inv reuse check,
  `id="$(basename "$f" | grep -oE '^test_D[0-9]+' | sed 's/^test_//')"`, runs under `set -euo pipefail`: grep's
  no-match fails the pipeline and the hook dies before the intended `[[ -n "$id" ]] || continue` skip. Make it set -e
  safe (`|| true`, as the `law=` line below it already is), and check `hop_guard.py`'s twin of the same check for the
  same skip. Then say in AGENTS.md rule 5 how an agent adds the red twin for a new D#: as a new file under
  `tests/inv/` — new files are allowed — while editing an existing shared file there (a twins table, say) stays a
  human-signed law edit, which the hook already names when it blocks. The policy on existing files does not change
  (I18). Done when a commit adding `tests/inv/mutants/D99.patch` lands, a new `tests/inv/test_D<N>_x` for a declared
  law that names a different test is still blocked with its message, a change to an existing `tests/inv/` file is
  still blocked, a red twin that restores the unguarded line makes the hook exit 1 silently again, and
  `bash tests/enforcement.sh` stays green. Downstream repos pick it up by re-running `install.sh`.
- t76-gradle-task-copies: t62's exact mode batches only lines that do not clash, and two lines clash when they run the
  same test task with different `--tests` filters — which is how most goals are written. Measured downstream on
  2026-10-23 (dream-camera, worktree recording-audio-integrity, pack 2.7.0): 49 of 59 validators run
  `:composeApp:testDebugUnitTest` with different filters, so every wave held one line, no batched build ran, and the 49
  lines cost one full Gradle configuration each (40–200s per line, ~26 min of a ~27 min loop) — silently, with nothing
  saying why. Batch such lines the way t64 proves laws: in one build, register a copy of the test task per line
  (`bddLoopTest_<i>`, the line's own filter as command-line include patterns, its own report dir), so each line still
  runs in its own test JVM, with no shared JVM as in signed merge. Reuse t64's fidelity checks fail-closed (a copy
  that cannot faithfully reproduce the original makes that line run alone), run copies one after another in goal
  order, and prove a line PASS only when its copy succeeded, ran at least one test its own patterns select, and every
  task its own run would include succeeded; every other line, every FAIL included, runs alone as today. Not on by
  default where t62's waves already batch; never for a line equal to an in-force law's `check:` unless its verdict
  comes from its own copy. And say why lines ran alone: the `loop:` summary names the reason when a Gradle segment
  made no batched build (one task, N different filters; an unverified Gradle; the configuration cache off), so a
  45-minute loop is never silent about its cause. Verdicts must not change (I18). Done when, on a fixture of N lines
  on one test task with different filters, the loop makes one configuration instead of N with every verdict equal to
  the line run alone (pass, failing test, no-match filter, a test that needs a doFirst the copy cannot reproduce, a
  compile error); a copy without the fidelity checks is a red twin that passes a line its own run fails; the summary
  names the reason on a goal that cannot batch; E1 reports a dream-camera-shaped fixture (many filters, one task,
  KMP-scale configuration) before and after; and `bash tests/enforcement.sh` stays green.
- t77-goal-hygiene: `goal.md` is meant to be one hop's definition of done — its header says "Write this file at the start
  of every EXECUTE hop", I9 says "/goal is this hop's DoD only … /goal clear before STOP", and the conductor's step 5
  says "/goal clear any leftover" — but nothing enforces it, so goals grow. Measured downstream on 2026-10-23
  (dream-camera, worktree recording-audio-integrity, pack 2.7.0): `goal.md` carried "Previous slice" sections for
  every earlier slice, 59 validators where this slice needed a handful, and the loop spent ~27 minutes re-proving past
  slices on every pass. Old slices' tests belong in the project's CI suite, and real invariants in laws (which t66
  already requires per hop), not in every hop's goal. Make the rule mechanical without hiding anything: `loop.sh`
  refuses a goal written for another slice (`GOAL_SLICE` set and not the current slice), and prints a notice naming
  how many validators were already in an earlier slice's goal (from git history; an in-force law's `check:` exempt),
  so growth is visible every pass; a `tests/goal.sh reset` helper writes a clean goal for the current hop; AGENTS.md and
  the conductor say to reset at the accept edge and where old tests go instead. Nothing rewrites an existing goal, and
  the notice never refuses a carried-over line. Release it as 2.8.0 (VERSION, both manifests, CHANGELOG). Verdicts
  must not change (I18) beyond the one new refusal. Done when a goal for another slice is refused with the command to
  fix it, a carried-over line is counted and named in the notice (and a law's check is not), `goal.sh reset` writes a
  goal `loop.sh` accepts, an installed repo's goal without `GOAL_SLICE` behaves as today, 2.8.0 is in all three
  version files with a CHANGELOG entry, and `bash tests/enforcement.sh` stays green.
- t78-carry-out: t77 counts validators carried from earlier slices' goals and refuses the loop above a cap of 10, and
  tells the owner to "move them to the project's CI or a law" — but the pack gives them nowhere to go. The easy way
  under the cap is to delete lines, so a slice's tests stop running at hop edges and maybe anywhere: shorter loops
  bought with lost coverage, the opposite of "tests are law". Measured downstream on 2026-10-24 (dream-camera, worktree
  cinematic-natural-blur): 63 validators, 3 merged-slice sections, refused by 2.8.0 on its first loop. Give carried
  lines a destination that keeps them running where it counts: `bash tests/goal.sh carry-out` moves every carried line
  (t77's rule, `tests/lib/goal_history.py`; standing lines and law checks stay) from `goal.md` into
  `docs/cascade/regress.md` as column-0 `REGRESS:` lines with the slice each came from, and prints how many it moved; a
  `tests/regress.sh` runs them and prints `REGRESS k/n`; the merge gate (`bash tests/barbar.sh merge`) and the nightly
  require n/n, the hop loop does not run them. A regression line may be added freely, but removing or changing an
  existing one is the human's to sign, as for `tests/inv/` (pre-commit names the file and the line) — otherwise the
  suite is just a quieter place to delete tests. The loop's notice also names lines that were in the previous slice's
  goal and are now in neither the goal, `regress.md` nor a law ("dropped"), so a deletion is visible on the next pass;
  never a refusal. `install.sh` ships `regress.sh` and seeds an empty `regress.md`. Release with t77 as 3.0.0 (the
  two new refusals are breaking; 2.8.0 is not tagged on its own) unless the human names another version. Verdicts must
  not change (I18): a goal with nothing carried and an empty `regress.md` loops exactly as 2.8.0's. Done when carry-out
  moves exactly the carried lines (a standing line and a law check stay) and the loop is no longer refused for them;
  `regress.sh` runs each line and fails on any failure; the merge gate refuses with a failing regression line and
  passes with all green; removing or editing a committed `REGRESS:` line is BLOCKED unsigned and lands signed; a
  dropped line is named in the notice; E1 reports a dream-camera-shaped goal before and after carry-out (loop
  wall-clock, lines per pass); and `bash tests/enforcement.sh` stays green.
- t79-zero-test-guard: a validator passes when its command exits 0, whether or not it ran a test. A test filter that
  matches nothing — a misspelled class in `--tests` on a task where an empty filter is allowed, `xcodebuild test
  -only-testing:` naming a class that does not exist — can exit 0 having executed zero tests, and the loop, the
  regression suite and a law's check all print PASS. The agent does not lie; the script does. (Found reviewing t77/t78
  for blind spots, 2026-10-25: the one hole the pack can close outright.) For the runners the pack already parses —
  Gradle test tasks (the JUnit XML the run wrote under each module's `build/test-results/`, newer than the run's start)
  and `xcodebuild test` (its `Executed N tests` summary, or the `.xcresult` when one is named) — a validator line that
  executed **zero** tests is a FAIL with the reason `ran no tests` in `loop.sh`, `regress.sh` and the merge gate's
  regression run; a skipped-only run counts as zero. Lines the pack cannot read (plain shell, other runners) are
  unchanged and counted as `not inspected` in the loop's summary line, never as passed-with-tests. A law's check that
  runs zero tests is already THEATER when its red twin also passes; this slice makes a zero-test check RED instead, and
  says so. Verdicts change only from PASS to FAIL, and only for zero executed tests (I18). Done when a misspelled Gradle
  filter on a lenient task and a misspelled `-only-testing:` class each FAIL with `ran no tests`, a line that runs one
  test passes, a skipped-only run fails, a plain shell line is unchanged and counted `not inspected`, the t62 batched
  runner proves a line only when its own tests executed, red twins show a guard that accepts zero goes green, and
  `bash tests/enforcement.sh` stays green.
- t80-carry-matching: t77's carried count and t78's carry-out and dropped notice match validator lines exactly after
  collapsing whitespace, so a reworded line slips through: reorder `--tests` filters, add `-q`, fold one slice's filter
  into another slice's line, and the line is neither carried nor (if it came from an older slice than the previous
  one) named as dropped. Narrow it, knowing it cannot be closed: for Gradle lines compare (wrapper, tasks, the set of
  `--tests` filters, the set of other flags) ignoring order and quiet/log flags; for `xcodebuild` lines the scheme,
  destination and the set of `-only-testing:` targets; a line whose filter set contains a carried line's filters
  carries it (a fold); every other line keeps today's exact rule. The notice says `matched by filters` when a match was
  not exact, so a human can see the rule at work. Never a refusal beyond t77's cap, which simply counts more honestly.
  Done when reordered filters, an added `-q`, and a fold each count as carried (and are carried out and not dropped), a
  genuinely different filter does not, a plain shell line keeps the exact rule, red twins show the exact-only matcher
  missing each case, and `bash tests/enforcement.sh` stays green.
  *Added 2026-10-25 by the human ("elaborate in readme regarding the stage code"):* the README explains the codes on
  every screen — the stage numbers and `05b`, a slice id like `t80`, GENERATE / EXECUTE, `D#`, `LOOP k/n`,
  `REGRESS k/n`, `STITCH NEEDED`, `AUTOPILOT HALT`.
- t81-autopilot-edge-envelope: autopilot's EXECUTE→next edge runs `tests/loop.sh` with `CASCADE_ENVELOPE` set to a
  temporary copy of the pre-edge hop state (`tests/lib/autopilot.py:111-116`), and every validator inherits it. The
  enforcement suite — a `# standing` line in every goal since t77 — does not unset it (`grep -c CASCADE_ENVELOPE
  tests/enforcement.sh` → 0), so its throwaway fixtures read that file instead of their own envelopes and fail. On
  2026-10-25 the edge EXECUTE t79 → GENERATE t80 was refused ("tests/loop.sh is not n/n") while the same tree was
  LOOP 3/3 outside the hook (`ce7c4fe`); the t78 → t79 edge needed a human signature for the same reason (and a
  30-minute timeout against a ~25-minute loop). Make the edge check honest: the loop reads the pre-edge hop state
  without exporting it to validators (or validators run with it unset), and the check reports which validator failed
  instead of a bare "not n/n". Also fix t62's AC5b, which uses `sed -i 's/…/'` without a suffix and fails on macOS.
  Verdicts must not change (I18). Done when an autopilot EXECUTE→GENERATE edge on this repo's own goal (enforcement
  standing) is accepted when the loop is n/n and refused, naming the validator, when it is not; t62's AC5b passes on
  macOS; and `bash tests/enforcement.sh` stays green.
  *Corrected 2026-10-25 at GENERATE (critic C1):* the cause is deeper than validators inheriting the variable —
  `CASCADE_ENVELOPE` points every **law** reader at the hop-state copy, so envelope laws vanish and the edge check
  fails open (measured). Fixing it makes the check stricter: edges the fail-open accepted are refused. "Verdicts must
  not change" holds for every verdict except that one, which changes on purpose.
- t82-task-routing: BDD already makes the hop, laws, and human edge authoritative, but it sends investigations,
  bug fixes, features, refactors, and verification through the same general craft instructions. Add an optional
  `/bdd-work` entry point for Claude Code that selects a small, evidence-oriented workflow for the request inside
  the current BDD hop. It must preserve the signed slice, obey GENERATE/EXECUTE limits, refuse requests to alter
  human-owned state or bypass laws, and handle non-trivial requests at NONE without starting a hop. Keep it a
  router, not a clone of pstack's full playbook set or a second cascade. Done when plugin and standalone installs
  expose it, route cases and negative boundary cases are scored in the existing eval machinery, and a real-agent
  probe covers routing behavior without weakening an existing gate.
- t84-progress-watchdog: autopilot stops a run only on wall-clock (`BDD_AUTOPILOT_MINUTES`), a hop-count cap
  (`4 * entries + 4`, `.claude/hooks/stop_guard.py:164`) and the edge loop's time limit (t81). None of them asks
  whether the work is moving: an EXECUTE hop can re-run `tests/loop.sh` all night at the same `LOOP k/n` with the same
  failing validators, or keep editing files its plan never named, and the run continues until the cap. Add a
  deterministic watchdog, read from the tree and the loop's own output, never a model's judgement: `tests/loop.sh`
  appends one line per pass (slice, `k/n`, the failing validator set, the tree fingerprint) to a local history; under
  a signed autopilot list the Stop hook ends the run for a human, naming the evidence, when the last N passes of this
  slice (default 3, an env var changes it) show no rise in `k` and the same failing set, or the same fingerprint (no
  edit between passes). Scope drift — hop-diff paths outside the plan's "In scope this execute" list — is reported to
  the human at the edge, not a halt. No verdict loosens; a human-driven hop is never stopped by it. Done when an
  autopilot fixture stuck at `LOOP 1/2` is stopped after N passes with the failing validator named, one that rises
  each pass is not, a drift fixture names the out-of-plan path, red twins show a watchdog that ignores the failing
  set (or the fingerprint) letting the stuck run continue, and `bash tests/enforcement.sh` stays green.
- t85-recall-index: after compaction, resume or clear, `.claude/hooks/preserve.py` re-injects the invariants, the
  hop, the laws and the last 12 decisions — but not where this slice's work lives. The agent then rereads broadly or
  reconstructs from chat residue, which the control line forbids. Inject a short recall index instead of more text:
  the slice's brief line (first 200 characters and its `05b-briefs.md` line number), the spec, plan-section, critique
  and candidates paths that exist, the last loop pass (`k/n` and its failing validators, from t84's history when
  present) and the last `AUTOPILOT HALT` / `BUDGET` / `CAP` line with its timestamp — each as a path or id the agent
  follows on demand (inline the pointer, spill the content). Capped at about 25 lines; silent at NONE as today. Done
  when a compact on a GENERATE and on an EXECUTE fixture injects exactly the files that exist (no dead path), the
  cap holds on a long history, a red twin shows a stale path injected when the file is gone, and
  `bash tests/enforcement.sh` stays green.
  *Corrected 2026-11-02 at GENERATE (critic C2):* t84's history keeps the first failing validator and a hash of the
  set, not every one, so the index names the first and points at `.cascade/loop/` for the rest.
- t87-autopilot-list-retire: a signed `AUTOPILOT:` list outlives its run. `tests/lib/autopilot.py` treats a current
  slice that is not on the list like no hop at all (`status()` `:193`, `decide()` `:118`: `idx < 0 or hop in ("",
  "NONE")`), so while an off-list hop is open it answers `next GENERATE <first entry>` and the Stop hook pushes the
  agent toward that edge after every stop — measured 2026-11-02: 12+ `CONTINUE … next GENERATE 05b t78-carry-out`
  lines while t84 and t85 ran by hand, a finished list (t78–t80) still signed. At NONE the same stale list is a valid
  start, so `/barbar auto` would rebuild accepted slices. Fix both: an open hop whose slice is not on the list is
  `off` for status (no continuation, no nudge) and its edges are refused by autopilot (a human takes them, as today
  for any off-list edge); and when the last entry's EXECUTE is accepted, the agent proposes emptying the
  `AUTOPILOT:` line in the same edge (the human approves it — the line stays human-owned, never cleared by a hook).
  Done when a fixture with an off-list open hop and a signed list gets `off` and no continuation, the same list at
  NONE still starts entry 1, the done-edge proposal is made, a red twin with today's `idx < 0` rule continues the
  off-list hop, and `bash tests/enforcement.sh` stays green.
  *Corrected 2026-11-02 at GENERATE (critic C1):* "the same list at NONE still starts entry 1" holds for a fresh list;
  a list whose entry 1 was already accepted (per the hop state's git history) is `stale` and refused, naming the
  accepted and remaining entries — that is the brief's own cost ("would rebuild accepted slices"); status says `off-list`.
- t88-briefs-archive: `docs/cascade/05b-briefs.md` holds every brief since the first slice (455 lines, 35 entries on
  2026-11-02), and GENERATE, the spec critic, `/barbar auto` and the prompt hook read it. Move each accepted slice's
  brief, verbatim and with its dated notes, to `docs/cascade/05b-briefs-archive.md`, so the live file holds only
  briefs not yet built. A slice counts as accepted when its `### <slug>` section exists in `docs/cascade/regress.md`
  (written by `goal.sh reset` after its accept) — a rule a script can check, not a judgement. Every reader that finds a
  brief by slug (`.claude/hooks/seam.py`, `tests/lib/diverge.py`, `tests/lib/recall.py`, `tests/doctor.sh`,
  `commands/barbar.md` and its `.claude` copy, the critic brief in `product-e2e-gre-pipeline.md`, USAGE.md) looks in the
  live file first, then the archive, so a send-back or a re-critique of an archived slice still finds its brief. The
  move is done by a command (`bash tests/briefs.sh archive`), run at the start of a GENERATE hop like `goal.sh
  reset`, never by hand-editing; it refuses a dirty briefs file and moves nothing it cannot match exactly. Done when
  the command moves exactly the accepted briefs (byte-identical text in the archive), every reader finds an archived
  brief, a `[diverge]` tag still resolves from the archive, a red twin that reads only the live file fails to find
  an archived slice's brief, and `bash tests/enforcement.sh` stays green.
  Absorbed by t102-doc-disclosure (2026-11-12).
- t89-frozen-oracle: the agent that builds a slice also writes the tests that judge it. t84, t85 and t87's acceptance
  files were all written during EXECUTE by the builder, red twins included — and models are switched mid-work
  because of usage limits, so the grader changes with the builder and a weaker model can pass an easier exam it wrote
  itself. Make the oracle fixed before the build: on a GENERATE 05b hop the spec writer also writes the slice's
  acceptance tests (`tests/` is GENERATE-writable; a product that keeps tests elsewhere lists the path in
  `docs/cascade/generate-writable.txt`) and names them in a committed manifest `docs/cascade/05b-<slug>.oracle` —
  one path and content hash per line — which the critic reviews with the spec. The human's GENERATE→EXECUTE
  signature freezes it: during EXECUTE the oracle files are read-only (`hop_guard` asks, pre-commit blocks without the
  key, as for `tests/inv/`), `tests/loop.sh` refuses the hop when an oracle file's hash differs from the manifest or
  an oracle file is not a goal validator, and changing the oracle means sending the slice back to GENERATE. The
  builder may add further tests; they never replace the oracle. Done when an EXECUTE fixture cannot edit or delete an
  oracle file in session or at commit, a changed hash or a missing oracle validator is `LOOP REFUSED` naming the
  file, a send-back to GENERATE can change it again, red twins show a loop without the hash check passing an edited
  oracle and a hook without the guard allowing the edit, and `bash tests/enforcement.sh` stays green.
- t90-provenance-switch-audit: when a model or agent is switched mid-slice nothing records it — commit trailers name a
  model only if the agent writes one, and hops and edges record no builder — so nobody can tell which part of a
  delivery a weaker model built. Record, at every hop edge and every `tests/loop.sh` pass, the host (`claude` /
  `codex` / other, from `BDD_HOOK_HOST`), the model when the host reports it, and the session, in
  `.cascade/provenance` and in a trailer on the edge commit. When the builder of an EXECUTE hop changes between its
  first and last loop pass, the accept edge requires a fresh full loop on the final tree plus an independent
  fresh-context review of the diff since the switch (t57's critique format, rows answered) before it can be asked
  for. Add `bash tests/handover.sh`, which any agent runs first (AGENTS.md says so): it prints t85's recall index and
  the hop state, so handover does not depend on Claude Code's SessionStart hook. Done when edges and passes record
  host, model and session, a fixture that switches model mid-EXECUTE is refused accept until the switch review is
  committed and answered, a no-switch hop is unchanged, `handover.sh` prints the same index as preserve, a red twin
  without switch detection accepts the switched hop, and `bash tests/enforcement.sh` stays green.
- t91-scorecard-routing: two halves in one slice, by the human's call to save a hop. (1) **Scorecard.** After a model
  switch the only way to judge a delivery is to trust the agent's report. `bash tests/scorecard.sh [slug]` computes one
  card per slice from the tree, identical whichever model runs it — oracle (t89, frozen and unchanged), loop (last pass
  for the slice, t84), review (open critic or switch-review rows, t90), drift (t84), diff (files and lines since the
  hop opened), regression (`tests/regress.sh`), builders (t90) — each `pass`, `fail <why>` or `unknown`; a field the
  tree cannot prove is `unknown`, never `pass`; it exits non-zero when a required field (oracle, loop, review,
  regression) fails; the accept edge shows it to the human. (2) **Routing.** `bdd-work` (t82) is used only when the model
  chooses to load it — never across t84–t90 in this repo. `tests/lib/route.py` classifies a prompt deterministically
  (investigation, bug-fix, feature, refactor, verification, or `ambiguous`) and the UserPromptSubmit seam injects one
  `ROUTE …` line with the route's evidence chain and first steps (to copy into the todo list verbatim, pstack's trick),
  hop-aware; on a 05b slice whose brief routes bug-fix, the GENERATE oracle gate also requires an oracle command that
  fails on the unfixed tree. Done when the card is identical for the same tree whoever runs it and fails naming the
  field on an edited oracle, an open review row or a red regression; a labeled prompt set passes an accuracy bar with
  ambiguity reported; the ROUTE line appears on hop prompts and not on plain questions at NONE; a bug-fix oracle that
  passes on the unfixed tree is refused at the spec edge; red twins cover a card that trusts the agent's report, an
  always-`feature` classifier, and a gate that skips the failing-test rule; and `bash tests/enforcement.sh` stays green.
- t93-adaptive-effort-routing: draft requested 2026-11-04. Extend workflow advice with deterministic effort
  recommendations from phase, complexity, uncertainty, risk and explicit task/failure evidence. Keep plan at
  medium by default, allow low only for bounded known work, and preserve high floors for risky work. Resolve
  provider/model/platform capabilities and cache-transition guidance from explicit profiles; unsupported and
  unknown remain visible. Preserve user overrides and report recommendation separately from application.
  This slice is offline advice plus a portable JSON CLI, not a host/API settings controller. Spec and plan:
  `docs/cascade/05b-t93-adaptive-effort-routing.md` and `docs/cascade/plans/05b-t93-adaptive-effort-routing.md`.
  Not accepted or active; t91 remains the human-owned current hop until signed otherwise.
- t96-install-repairs: [bug-fix] requested 2026-11-05. A stress test of tag 3.5.0 found that a clean install cannot reach
  a merge. Fix these faults and release 3.5.1. (1) In an installed repo, `tests/enforcement.sh` fails T52 and T74 in both
  install modes, and T53 and T54 in plugin mode, because each check needs a pack-only file or fixture. The farm then
  stays at `BARBAR 40/41`, `doctor` stays red, CI fails and `barbar merge` refuses. Make these checks SKIP in a product
  repo, as T93 does, and do not weaken them in the pack. (2) `install.sh` copies the pack's open hop into a new repo. Seed
  `NONE / 00 / empty`, and keep the existing hop state of a repo that has one. (3) `bash_guard.py` denies `--no-verify` but
  allows `git commit -n` and `git -c core.hooksPath=/dev/null commit`. Deny both. (4) CI does not detect softened shipped
  files. Make CI run the drift check. (5) A no-plugin upgrade from 3.0.2 stops at `CONFLICT` on an untouched
  `.agents/skills/bdd-work/SKILL.md`. Replace the file when it matches an earlier pack copy, and keep the conflict for a
  real user edit. (6) The workflow takes about 614 s against `timeout-minutes: 10`; give it enough time. (7) The farm leaves
  untracked `evals/fixtures/*/.cascade/` files; stop this. (8) `.codex-plugin/plugin.json` says 3.4.0; correct it. `tests/ac/codex_compatibility.sh`
  detects this, and `docs/cascade/regress.md:37` runs it, so `main` is at `REGRESS 13/14`; also run it through T96. (9) `hop_guard.py` lets the agent write its own hook files and
  `settings.json`; require a human signature. Evidence is the 3.5.0 stress run of 2026-11-05. Done when the replayed CI
  steps exit 0 in a fresh clone of each install mode, `bash tests/barbar.sh` scores n/n there, and each fault has a test
  that fails on tag 3.5.0. Out of scope: the unreleased 3.6.0 work on `feat/specplan-refinement`.
- t97-self-check-gate: [bug-fix] requested 2026-11-07. The `self-check` job in `.github/workflows/pack-self-check.yml` has
  not given a verdict since 2026-10-23, and CI cancels it after 5 minutes on `main` and on PRs. Fix these faults. (1) The job
  runs `bash tests/barbar.sh merge`, which runs the full farm first, against `timeout-minutes: 5`. The `eval` job, which
  also runs the farm, takes 23 minutes on CI. Run `bash tests/barbar.sh gate` instead, because `eval` already runs the farm.
  (2) `gate` alone takes 440 s on this machine, and most of the gate's work is the regression suite, which takes 5 minutes
  on CI. So 5 minutes is too low for `gate` also; give the job enough time. (3) The job accepts any non-zero exit, so a crash
  or a failing farm counts as a refusal. Make the job pass only when the gate prints its refusal for the pack's real reason:
  stage 10 is not CLEAN and stage 11 is not READY. Evidence is CI run 42314826062 at a39735c and the run at 970744e, both
  cancelled after about 5 minutes. Done when the job finishes inside its limit on CI, passes on the pack, and fails when
  the gate crashes or allows. The test must fail on the unfixed workflow. The workflow is pack-only (`install.sh` does not
  copy it), so a product gets no change. Out of scope: the farm's run time, and the gate's rules.
- t99-gate-timeout: [bug-fix] requested 2026-11-09. The autopilot gate has three time limits that do not agree.
  `tests/lib/autopilot.py:29` sets `LOOP_MINUTES = 60` (`BDD_AUTOPILOT_LOOP_MINUTES` changes it), but
  `.claude/hooks/hop_guard.py:129` stops `autopilot.py` after 1300 s, and `hooks/hooks.json` sets no `timeout` for the
  `hop_guard` hook, so the Claude Code default applies. When the 1300 s limit stops the gate, `autopilot_ok` catches the
  exception and returns `(False, "")`: the human sees a refusal with no reason. Thus a loop that takes more than about
  22 minutes always sends the EXECUTE→next edge back to a human, with no reason given. Fix these faults. (1) Make one limit
  control the gate: `hop_guard.py` and the hook `timeout` must come from `loop_minutes()` plus a margin, so the gate's own
  limit is always the first to stop. (2) When a limit stops the gate, the refusal must name the limit and the variable
  that changes it. Evidence is a product user's report of 2026-11-09: loops of 17 to 66 minutes, and every EXECUTE→next edge
  went back to a human. Done when a test with a slow stub loop shows that the gate's own message
  (`did not finish in N minutes`) reaches the refusal, and when the same test shows that a loop shorter than
  `BDD_AUTOPILOT_LOOP_MINUTES` but longer than 1300 s is allowed. The test must fail on the unfixed code. Out of scope:
  whether the gate may accept an existing `.cascade/loop-receipt` instead of running the loop again (that is a human
  decision), and the loop's run time.
- t100-isolated-gradle-merge: [feature] requested 2026-11-09. In exact mode (USAGE.md §B9), Gradle lines that use one test
  task with different `--tests` filters each get their own wave. A goal of 25 such lines therefore needs 25 builds, and
  batching saves nothing. A product user measured about 40 s per build, almost all of it Gradle start and configuration,
  so about 17 minutes for each loop pass. Merged mode unions the filters into one build, but it needs a signed
  `LOOP_GRADLE_MERGE: on`, because test classes from different lines then share one test JVM, and it never merges a D#
  `check:` line. Add an isolated merge: union the filters of one test task into one build, and use
  `gradle_runner.init.gradle` to give that merged test task `forkEvery = 1`, so each test class runs in its own JVM. Prove
  each line's pass from the JUnit XML, as merged mode does now: the line's own patterns surely selected at least one test
  (t79), and they could not have selected any failing test. The runner must never print FAIL. Every line that it does
  not prove, every failure, and every case it does not understand run alone, as they do now. Thus a line's verdict is
  the same as when it runs alone, and isolated merge can be the default. It can also take a D# `check:` line. Lines that
  set their own fork options, and builds where the init script cannot set `forkEvery`, run alone. `tests/barbar.sh merge`
  and `tests/dsharp_strength.sh` do not change. Evidence: on the user's goal of 29 validators, 28 lines ran alone. Done when,
  on real Gradle (8.5 and the newest verified version), a stress test that includes order-dependent, static-state,
  failing, empty-filter and D# lines gives each line the same verdict in isolated merge as alone; when a goal of
  same-task filtered lines needs one build in place of one per line; and when `BDD_LOOP_RUNNER=shell` still turns
  batching off. Out of scope: `LOOP_GRADLE_MERGE` (it stays as it is), the law harness (B10), and Xcode lines (t98).
  Decision 2026-11-09 (human, at GENERATE): build per-line copies, not `forkEvery = 1`. `forkEvery = 1` gives each
  test class its own JVM, so a line whose own classes fail together alone would pass. One Gradle build registers a
  faithful Test-task copy per line with the line's own filter (t64's law-harness way), run in sequence. A copy that
  is not faithful, and every line not proven, runs alone.
  Dropped 2026-11-09 (human, at GENERATE, after spec critique C1): t76's E0b gate already failed this design on AGP
  (`AndroidUnitTest` copies need AGP-private state), so the reporting user's `testDebugUnitTest` gains nothing. No
  product code. The spec, oracle and critique stay as the record. For that user today: a signed `LOOP_GRADLE_MERGE: on`.
- t101-goal-verdict-cache: [feature] requested 2026-11-09. `tests/loop.sh` runs every goal line again on each pass,
  also after an edit that only changes `docs/`. The t65 verdict cache (USAGE.md §B12) reuses a law's GREEN when no input
  that the law declares changed, but goal validator lines do not get that cache. A product user lost about 83 minutes in
  one day to two loop passes that followed a docs-only commit. Reuse a goal line's PASS when its key did not change. Build
  the key with t65's code: the line's own command; for a plain Gradle line, every file of its module and of the modules it
  depends on (t66's map), every build-logic file and the toolchain; for an `xcodebuild` line, the paths that a signed
  `- LOOP_CACHE_PATHS:` line in the envelope names for it; every non-doc file that no module declares; the pack version and
  the relevant environment. Every other line has no key and always runs. Cache only PASS; never cache FAIL. Print a cached
  line as `PASS (cached)`, and count it in `k`. The accept receipt keeps the fingerprint of the whole tree, and
  `tests/barbar.sh merge`, `tests/audit.sh` and `tests/regress.sh` never read this cache. `BDD_LOOP_CACHE=off` turns it off.
  Done when a test shows that a docs-only commit runs no Gradle line again, that an edit in a module runs again the lines
  of that module and of the modules that depend on it, that a build-logic edit runs every Gradle line again, that a
  changed toolchain or pack version runs every line again, and that a FAIL is never reused. Out of scope: affected
  selection for goal lines, and running lines at the same time.
  Decision 2026-11-09 (human, at GENERATE, spec critique C1): the autopilot gate (`hop_guard`, `pre-commit`) never
  reads or writes this cache; each EXECUTE→next edge stays a full run. `LOOP_CACHE_PATHS` may key any non-Gradle line.
  Decision 2026-11-10 (human, at EXECUTE): the cache's key builds add Gradle calls that t62, t69 and enforcement T62
  count exactly. Those fixtures set `BDD_LOOP_CACHE=off` (they test the runner), and t69 AC9's allowlist gets
  `goal_cache.py`, as t91/t93/t96 did.
- t102-doc-disclosure: [feature] requested 2026-11-12. Source: the talk "Learning While You Sleep" (AI Native DevCon
  London 2026): long instruction files lose effect ("context blurred"), and progressive disclosure keeps them short.
  t67 applies this to laws, but not to the pack's own docs. Before an agent starts work, `AGENTS.md` tells it to read
  `docs/cascade/product-e2e-gre-pipeline.md` (40 KB) and `CONTROL-LINE.md` (38 KB), about 22k tokens. The file
  `docs/cascade/05b-briefs.md` (68 KB) holds every brief and only grows. Give each of the two docs an index: one line
  for each invariant or rule, with a pointer to its full text. Make the agent read the index and the parts for its
  stage only. Move each brief of an accepted or dropped slice to an archive file, and keep the open slices in
  `05b-briefs.md`. `tests/doctor.sh`, `tests/lib/recall.py` and the prompt hook must find a brief in either file.
  Keep every rule text exact; this slice moves text, it does not change a rule. Done when a test shows that the
  required reads before work drop by at least half (bytes, measured by a script), that each I1–I18 and each rule in
  the index points to text that exists, that `tests/doctor.sh` and the recall index find an archived brief, and
  that preserve after a compact still injects what it injects today. Out of scope: rewriting rule text, the law
  shards (t67), and `USAGE.md`.
  Decision 2026-11-12 (human, at EXECUTE): t69 AC9's install allowlist gets `doc_parts` and `briefs` (`.py` and `.sh`),
  as t91/t93/t96/t101 did; the spec had listed `tests/ac/*` as unchanged.
- t103-log-source: [feature] requested 2026-11-12. Source: the same talk: analyse tool calls and metadata, and select
  which transcripts an analysis sees. `.cascade/decisions.log` has 3,426 lines; 2,766 are `bash_guard`, and most of
  them are acceptance-test fixtures that fire in bursts in the same second, not real agent actions. A report over
  this log learns from fixtures. Give each new line a source field `src=test|agent|human`, set by the writer
  (`tests/lib/decisions.py`), and make the test suites write `src=test` (or write to a separate log that the hooks
  do not read). Existing lines with no field stay valid and read as `src=unknown`. Readers (`tests/lib/recall.py`,
  `.claude/hooks/preserve.py`, the watchdog) keep their current results. Done when a test shows that a guard denial
  from an acceptance test is recorded as `src=test`, that a denial from a real hook call is `src=agent`, that a
  signature is `src=human`, that an old line with no field parses, and that recall and preserve output does not
  change for a log with no test lines. Out of scope: deleting or rewriting old lines, and any pattern report (t104).
- t104-pattern-report: [feature] requested 2026-11-12. Source: the same talk: in-band memory sees one session only,
  so repeated mistakes across sessions stay hidden; a proposal must carry example evidence and a prevalence count.
  Depends on t103. Add `bash tests/patterns.sh [--since DATE] [--min N]`, a read-only report in the style of
  `tests/laws_report.sh`. It groups `src=agent` and `src=human` events from `decisions.log` and the cascade commits
  (guard denials, `NOEDGE` stops, halts, watchdog stops, send-backs) by kind and reason. For each group it prints
  `seen N times in M hops`, up to three evidence lines (log line or commit hash that a script can check), and no
  group below `--min` (default 3). It uses no LLM, never edits a file, never signs, and no gate reads it. Done when a
  test shows that a fixture log with known repeats prints the expected groups and counts, that `src=test` lines
  never count, that a group below `--min` is not printed, that each evidence line resolves to a real log line or
  commit, and that the script exits 0 and writes nothing. Out of scope: LLM analysis ("dreaming"), proposals that
  edit laws or docs, and a signed focus or ignore list.
- t106-lessons: [feature] requested 2026-11-13. Source: the human asked for focus and learning over time without token
  overhead ("smarter but still efficient … not just nonsense token overhead"). t104 shows patterns; nothing turns one
  into a change, and nothing measures whether a change worked. Add `docs/cascade/lessons.md`: each lesson is one line
  inside `<EDIT>` (human-signed by the existing pre-commit `<EDIT>` scan), keyed to a t104 group (actor, verdict,
  reason prefix), with a scope (hop class) and one imperative sentence of at most 160 characters. Add to
  `tests/patterns.sh`: `--propose` prints a draft lesson line for each group at or above `--min` that no lesson
  covers (stdout only; the human signs it in through the dialog), and a `LESSONS` block that gives, for each lesson,
  its group's rate per hop before and after the lesson's `since:` date, and marks it `SETTLED` when no event occurred
  in the last 5 hops after it, or `NOT WORKING` when the after rate is not lower. Read-only as t104. Done when a test
  shows the format is parsed, that `--propose` skips covered groups, that the before/after rates and the two marks are
  right on a fixture, that a malformed lesson line is reported and not used, and that `<EDIT>` protection refuses an
  unsigned lesson commit. Out of scope: injecting lessons into prompts (t107), an LLM, editing lessons automatically.
- t107-lesson-recall: [feature] requested 2026-11-13. Depends on t106. The prompt hook (`.claude/hooks/seam.py`)
  prints a `LESSONS THIS HOP:` line with the signed lessons whose scope matches the current hop class, most frequent
  group first, at most 3 lessons and 400 characters, and never a `SETTLED` lesson: a lesson leaves the prompt when it
  has done its work, so the memory cost falls as the agent improves. No line when none matches. A context budget test
  measures the seam's output on each hop class in a scratch repository and fails above a signed budget (default: the
  3.5.6 size plus 400 bytes), so no later slice can grow per-prompt context without a human signing it. Done when a
  test shows the matching, the order, the two caps, that a settled lesson is not printed, that no lesson prints
  nothing, and that the budget test goes red when a fixture adds 1 KB to the seam. Out of scope: lesson content in
  the recall index, embeddings or semantic matching.
  Human decisions (2026-11-14, asked in session at GENERATE): (1) t106's AC8 release check is relaxed from exactly
  3.5.7 to 3.5.7 or later, as for t104, and t107 ships as 3.5.8; (2) the per-prompt budget is law D1 in a
  pack-only shard `docs/cascade/laws/context.md`, its check `tests/inv/D1_context_budget.sh` (critique C1).
  Human decision (2026-11-16, asked in session at EXECUTE): t67 AC4's pack-repo dsharp comparison runs on a copy of
  the pack with its law shards removed, so the pack's own D1 shard stays outside AC4's "with no shards".
  Same decision (2026-11-16) for t65 AC7 and AC11: their "DSHARP 0/0" pack repo is a copy with the law shards
  removed; any other accepted test that uses the pack as a no-law repo gets the same change, listed in the report.
- t105-question-not-a-hop: [fix] requested 2026-11-12. `AGENTS.md` says that a question, an explanation, a status
  check or a refusal is not a hop and ends with no edge line. `.claude/hooks/stop_guard.py` does not apply this rule:
  while `CURRENT_HOP` is `GENERATE` or `EXECUTE`, each reply with no edge line gets the `NOEDGE` nudge (`Hop not
  closed (I1)`). Seen 2026-11-12 on GENERATE 05b t103-log-source (`.cascade/decisions.log` lines 3513 and 3514): the
  human asked a question that was not about the slice, and the agent answered and wrote no file. The hook demanded
  the edge line. The agent printed it, and the next stop refused that same line with `NOSPECGATE`, because no spec,
  critique or oracle existed. The two nudges contradict each other, the first one makes the agent ask for a review
  of work that does not exist, and each such `NOEDGE` line is a false entry for the pattern report (t104). Make the
  Stop hook tell an answer from an unfinished hop with evidence that a script can check, not with the words of the
  reply: for example, no tool call in this prompt wrote to the tree, the index or `docs/cascade/`. For such a reply
  the hook must not demand an edge line and must not write `NOEDGE`. No verdict becomes weaker (I18): a reply that
  changed the tree still needs its edge line, an edge line with a red spec gate is still `NOSPECGATE`, and an accept
  edge with no loop behind it is still `NOEVID`. Done when a test shows that a reply with no write during an open
  GENERATE hop and during an open EXECUTE hop passes with no nudge and no `NOEDGE` line, that a reply after a write
  with no edge line still gets the nudge, that an edge line printed on an answer with a red gate is still refused,
  that a red twin which reads the reply text instead of the write evidence lets an unfinished hop pass, and that
  `bash tests/enforcement.sh` stays green. Out of scope: the prompt hook's route classifier, and any change to
  when an edge is legal.
  Decision (human, 2026-11-16, asked in GENERATE): accepted t63 AC4's "a human prompt starts over" probe stops with
  a reply that wrote nothing, which t105 calls an answer. Change only that probe: the fixture writes a file after the
  seam.py prompt, before the stop, so it still proves the reset. Listed in the hop report.
- t108-work-in-flight: [fix] requested 2026-11-16. Source: the human, after t105. The Stop hook's `NOEDGE` nudge can
  demand an edge that the next check refuses. Seen 4 times on 2026-11-16 (t105 GENERATE and EXECUTE): a reply that
  wrote files and started `bash tests/loop.sh` or an edge commit in the background (as lesson L2 says) got `Hop not
  closed (I1)`; printing `STITCH NEEDED: accept execute` then is refused with `NOEVID` (no receipt yet), and printing
  `STITCH NEEDED: review spec+plan` while the spec critic still runs is refused with `NOSPECGATE`. The agent learns to
  ignore the nudge, and each such stop is a false `NOEDGE` event in L1's counts (since 2026-11-17). Make the Stop hook
  never demand an edge that its own later check would refuse, using evidence a script can check, not the reply's
  words: (1) while a live process holds `<git dir>/cascade-loop.lock` (`tests/loop.sh:207-219`; a lock whose holder
  is gone is broken, as there), the work is in flight: no nudge and no `NOEDGE`, a log line that `tests/patterns.sh`
  does not count; (2) with no work in flight, on GENERATE 05b with a red spec gate, or on EXECUTE with no loop
  receipt for this tree, the nudge names the unfinished step (finish the gate, or run the loop) instead of asking for
  the edge, and its log verdict is not `NOEDGE`. No verdict becomes weaker (I18): a hop with a green gate or a fresh
  receipt that ends with no edge line still gets the `NOEDGE` nudge, and `NOSPECGATE`, `NOEVID` and `NOHALTBLOCK` do
  not change. Done when a test shows that a stop while a live process holds the lock gets no nudge and no `NOEDGE`,
  that a stale lock (dead pid) gives the old verdict, that a red spec gate and a missing receipt each get the
  step-naming nudge and no `NOEDGE`, that a green gate or fresh receipt with no edge line still gets `NOEDGE`, that a
  red twin which trusts the reply's words ("waiting for the loop") lets an unfinished hop pass, and that `bash
  tests/enforcement.sh` stays green. Out of scope: background subagents (no lock a script can check), any change to
  when an edge is legal, and the cost of the gates themselves.
  Decision (human, 2026-11-16, asked in GENERATE): accepted t105 AC3, AC4 and AC6 assert "Hop not closed (I1)" and
  `NOEDGE` on fixtures with a red gate, which t108 reclassifies. Widen only those assertions to accept either nudge
  ("Hop not closed" + `NOEDGE`, or "Hop not finished" + `UNFINISHED`); a reply that wrote still never passes. Listed
  in the hop report.
- t109-oracle-strength: [feature] requested 2026-11-18. Source: the human, who wants every result to be more
  predictable whatever the model. The frozen oracle is the exam every build must pass, but the agent that writes the
  spec also writes the oracle, and nothing measures how strong that exam is: a weak oracle lets a weak build pass.
  On t108 GENERATE the agent ran 14 mutants by hand (all caught); that was its choice, not a gate. Make the oracle's
  strength a computed number, as a red twin is for a law: for a 05b slice, mutants (small wrong versions of the
  slice's change: a flipped condition, a dropped branch, a skipped check) are applied to a copy of the built tree, the
  oracle runs on each, and a mutant that passes is a survivor. Prefer mutants a script makes from the slice's diff
  (deterministic, the same for every model) over mutants an agent writes; where an agent must write them, it is not
  the builder. Done when a script prints `MUTANTS k/n killed`, survivors block the accept edge unless each one is
  answered in the hop (a test added, or `equivalent <reason>`), a red twin shows that an oracle with a removed
  assertion lets a mutant survive and the gate catches it, the run on this repository's own last slice is reported,
  and `bash tests/enforcement.sh` stays green. Out of scope: mutation of code outside the slice's diff, non-05b
  stages, and any change to who signs an edge.
  Decisions (human, 2026-11-18, asked in GENERATE, critique C1, C2, C6): (1) an `equivalent` row answers a
  survivor only when the human signed it: the rows are human-owned like LESSON lines (pre-commit, hop_guard, the
  permission dialog); on autopilot a survivor halts the run. (2) "a test added" means a send-back to GENERATE to
  strengthen the oracle; the oracle stays frozen on EXECUTE. (3) mutants run in place in the real working tree, one
  line at a time, with a backup restored on exit or signal and a lock, so ignored build inputs and caches stay; a
  signed `- MUTANTS: off`, separate from `- ORACLE: off`, lets a repository opt out.
  SENDBACK (human, 2026-11-20, EXECUTE 1): the slice's own mutants gave MUTANTS 27/40 (the 40 lowest ids of 284).
  About 8 survivors are real oracle gaps: the hop_guard guard on equivalent rows is never run, `recover()` that keeps
  its backups (a stale restore later), the lock's pid write, the wrapper's `unset GIT_DIR`, an extensionless shebang
  file, the deletion rule's `or`, the mtime bump. The build also left an empty `<git dir>/cascade-mutants-backup` when a
  mutated file is in a subdirectory (fixed in the prototype: prune deepest first). GENERATE again: strengthen the
  oracle for these, re-pin. Decision (human, 2026-11-20): T69 AC9's shipped-path allowlist may add
  `tests/lib/mutants.py` and `tests/mutants.sh`.
- t110-lesson-escalation: [feature] requested 2026-11-18. Source: the human, same goal. A signed lesson (t106, t107)
  is prompt text: the agent can still ignore it, and nothing happens when it does. A lesson whose event keeps
  happening after its `since:` date is evidence that a prompt is not enough. Make `tests/patterns.sh` mark such a
  lesson `ESCALATE` (at least 2 events in its after-window, or an after-rate not below its before-rate once the
  after-window holds 10 hops) and, with `--propose`, draft a brief for a check (a hook rule or a test) that refuses
  that event, for the human to sign or drop. Nothing is signed or built by the script; the lesson stays until the
  human removes it. Done when a test shows that a lesson with repeated after-window events is marked `ESCALATE` and
  one with none is not, that a lesson with too few after-window hops is never marked, that `--propose` writes a draft
  brief and never edits `docs/cascade/05b-briefs.md` or `docs/cascade/lessons.md`, that the prompt hook's recall
  line stays inside law D1's budget, and that `bash tests/enforcement.sh` stays green. Out of scope: building the
  proposed check, and any change to how lessons are signed or measured.
  Decision (human, 2026-11-24, GENERATE): the rule and the draft text go in a new module `tests/lib/escalate.py`,
  so `bash tests/mutants.sh` can mutate them (it skips heredoc lines, and `tests/patterns.sh` is one heredoc).
  T69 AC9's shipped-path allowlist adds `escalate` to its `tests/lib/*.py` alternation, nothing else in T69.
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
  ACCEPT (2026-12-01, EXECUTE): C1 55a75d6 LOOP 6/6
- t113-canvas-hardening: [feature] Harden C1 connected canvas review by closing every deferred switch-review finding (R2–R9 from docs/cascade/05b-t112-canvas-review-switch-review.md) and documenting the optional canvas operator workflow in USAGE.md, README.md, and INTEGRATION.md. Scope: (1) bridge/server resilience — reset `_last_seq` on BridgeOwner restart, catch transient StoreError/OSError in `_dispatch_loop`/`_event_pump_loop`, add `reconcile_needed` to `_current_blocker()`, record `dispatched_at` only on actual dispatch (not `batch_wait`/blocked ticks); (2) browser UI empty-state & live UX — handle pre-graph `404`/`500` in `review.js` without aborting SSE bootstrap, wrap reconnect timer in `try/catch` and clear `#offline-banner` on recovery, populate `#context-meta`, toggle `.active`/`aria-selected` on Before/After tabs, listen for `checkpoint_error` SSE events, and clear `#stream-preview` on turn end; (3) feedback & source/HTTP validation — serialize 100-item capacity check, return `409` on corrupt `feedback.json` write, reconcile human follow-ups on `answered` threads, persist terminal `cancelled`/`interrupted` states on non-completed turns, block sensitive directory segments (`secrets/`, `credentials/`) in `source_refs`, report `freshness: "missing"` for absent files, match truncated (>200-line) refs in inspector, reject missing `Host` header (`403`), require JSON-object root and safe int coercion (`400`), enforce 8 MiB `MAX_GRAPH_BYTES` directly in `CanvasStore.write_graph()`/`publish.py`, and reject negative `feedback_revision` on acknowledgments; (4) CLI & orphan hygiene — honor `--stage`/`--slice` on running-server `canvas feedback`, return single-JSON errors across CLI commands, add `SIGTERM` cleanup to `serve --foreground`, increment `feedback.json` revision on `_sync_orphans_locked()`, and add operator docs without altering core BDD behavior or `D1`. Out of scope: C2 evidence collector, C3 graph editor, C4 capture/export, prompt-hook changes. Design: docs/cascade/05b-t112-canvas-review-switch-review.md and docs/cascade/canvas-spec.md.
- t114-canvas-evidence: [feature] Build C2 BDD evidence collection and freshness inspection on the hardened canvas review stack (`canvas/evidence.py`, `canvas/public/evidence.js`, `canvas evidence --collect scorecard`). Allowlisted fixed CLI adapter runs `tests/scorecard.sh` via argument arrays with timeout and bounded output, records exact stdout/stderr, exit code, collector version, repo/hop/slice, HEAD, and before/after `cascade_worktree_sha` in ignored `.cascade/canvas/evidence/`, marks results immediately `stale` if the worktree edits during collection, and preserves nonzero `fail`/`incomplete` verdicts verbatim without converting them to `pass`. Automatically mirrors already-emitted native check/status events over SSE without executing commands from HTTP/browser requests (`GET /api/evidence` stays strictly read-only). Browser evidence panel separates claim, observed check result, and server-computed `current`/`stale`/`unknown` freshness (distinct from source-snapshot freshness), keeping canonical canvas writes inside `cascade_worktree_sha`. Out of scope: C3 graph editing, C4 PNG capture/export, arbitrary command execution, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C2 and AC-07/AC-08/AC-17.
- t115-canvas-editor: [feature] Build C3 interactive human graph editing and spec reconciliation (`canvas/public/editor.js` + `PUT /api/graph` editing flow). Enable pointer and keyboard add/move/rename/delete of nodes and labeled directed edges (`direct`|`async`|`unspecified`) in Before/After views, undo/redo persisted as new canonical revisions, optimistic concurrency (`409` on stale revision/hash), duplicate-ID/dangling-edge rejection, and orphan-thread preservation on anchor deletion. Mark human edits as proposed intent requiring explicit agent reconciliation against the spec's Mermaid diagrams and source code; editing a claim never auto-promotes to BDD acceptance, never rewrites spec Mermaid automatically, and never transfers prior BDD evidence as verified (`stale`/`unknown` preserved). Out of scope: C4 PNG capture/export, multiuser sync, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C3 and AC-09/FR-09.
- t116-canvas-capture: [feature] Build C4 version-bound rendered PNG capture and safe review export/import (`canvas/capture.py`, `canvas/public/export.js`, `POST /api/captures`, `GET /api/captures/<id>`, `POST /api/captures/<id>/upload`, `canvas capture`, `canvas export`, `canvas import`). Capture requests target exact graph revision and `document_hash` (`202 pending`, 15-second timeout, <=4,096 px long edge, valid PNG header/dimension checks, `409` if graph mutates mid-render, explicit unavailable/failed state when no browser is connected with zero unapproved fallback browser/agent launch) and record host image-tool inspection metadata without claiming visual inspection on text-only hosts. Export/import supports schema-validated JSON round-trip preserving node/edge IDs and thread anchors/history, plus Markdown/SVG/PNG export scrubbing bearer tokens, cookies, launch secrets, local absolute paths, and unsafe HTML/scripts. Out of scope: remote hosting, telemetry, and prompt-hook changes. Design: docs/cascade/canvas-spec.md, C4 and AC-10/AC-11/FR-10/FR-11.
- t117-canvas-state-ignore: [bug-fix] The canvas writes secrets into a user repository that git does not ignore. Evidence (2026-12-13, Stage 11 upgrade check): the pack at `a6286cd` was installed into a scratch repository, the pack was upgraded to `8cfcb68`, `install-global.sh` was run again (see t118: the old `bdd` script has no `canvas` case), and `bdd canvas serve` started. `git status` then showed `.cascade/canvas/server.json` (it contains `bearer_token` and `launch_secret`), `server.pid`, `server.lock`, `server.log` and `bridge.db` (it contains question text) as untracked. `git add -A && git commit`, the command that USAGE.md tells the user to run after an upgrade, committed all five files, and no hook refused. Cause: `install.sh` ignores only named `.cascade/*` paths (`install.sh:247`), and no canvas code ignores its own directory. Fix: every canvas code path that creates `.cascade/canvas/` uses one helper. The helper writes `.cascade/canvas/.gitignore` with the single line `*` when that file does not exist. Do not change `install.sh`. Release: set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `.codex-plugin/plugin.json` to 3.5.13, and add a 3.5.13 CHANGELOG entry. That entry is the first one to name the canvas companion (t111–t117). Done when: in a new git repository with no ignore rule for `.cascade/canvas/`, each of `python3 -m canvas status`, `serve` then `serve-stop`, `probe --host claude-code` (not live), `ask`, `context`, `publish`, `evidence` and `export` leaves no path under `.cascade/canvas/` in `git status --porcelain --untracked-files=all`; `git add -A` stages no such path; a `.cascade/canvas/` directory without `.gitignore` gets the file at the next canvas call; `install.sh --check .` reports no drift; the four version files agree. The frozen oracle fails on the tree before the fix. Out of scope: `install.sh`, other untracked files, prompt-hook changes (D1). Design: docs/cascade/canvas-spec.md, Local derived state and Security and privacy. Send-back 2026-12-13 (EXECUTE round 1, signed in the dialog): `MUTANTS 15/16`; survivor `10c2e934` on `tests/ac/t110_lesson_escalation.sh:181` because the oracle did not run t110. GENERATE round 2 adds that run line to the oracle.
- t118-canvas-entry-points: [bug-fix] A user who upgrades BDD cannot start the canvas. Evidence (2026-12-13, same scratch setup as t117): (1) `bdd upgrade` pulls the pack only, so `~/.local/bin/bdd` stays the script from the old `install-global.sh`. That script has no `canvas` case, and `bdd canvas status` prints the help text and exits 0. (2) USAGE.md §B30 names `python3 -m canvas <subcommand>` as an entry point. In a user repository it fails with `No module named canvas`, because `install.sh` does not ship `canvas/`. (3) A user with only the plugin has no entry point: no `bdd` command and no slash command. (4) In a user repository, `tests/doctor.sh` prints `optional companion absent` while `bdd canvas` works, because it looks for `canvas/__main__.py` in the repository (`tests/doctor.sh:220`). Fix: (a) after a successful `bdd upgrade` pull, the `bdd` script runs `install-global.sh` from the updated pack, so new subcommands arrive with the pack. (b) An unknown `bdd` subcommand exits 2 and prints `bdd: unknown subcommand <name> — if the pack is newer than this script, run: bash <pack>/install-global.sh`. (c) `bdd` finds the pack in this order: `$BDD_PACK`; the directory in `~/.config/bdd/pack` if it exists; the `installPath` of `bdd@bdd` in `~/.claude/plugins/installed_plugins.json`. After `claude plugin update bdd@bdd`, `bdd canvas` then runs the current plugin version. (d) Add the plugin command `commands/canvas.md` (`/canvas <subcommand>`). It runs the canvas from the plugin root with the user's arguments, prints the JSON output verbatim, and never signs, approves or changes hop state. (e) `tests/doctor.sh` looks for the companion in `$BDD_PLUGIN_ROOT`, then in the pack that `bdd pack` prints, then in the repository. When it finds it, it prints `available at <pack> (not probed — run bdd canvas probe --host <host> --live)`. The line stays non-counting. (f) USAGE.md §B30, README.md and INTEGRATION.md give the entry point for each install type (standalone, plugin). They also give the one-time step for a user who upgrades from 3.5.12 or earlier: run `install-global.sh` once, because the old `bdd` script cannot update itself. Release 3.5.14. Done when: in a fixture `HOME`, with the `bdd` script that this slice writes, `bdd upgrade` to a newer local pack commit makes `bdd canvas status` print JSON; with no `~/.config/bdd/pack` and a fixture `installed_plugins.json`, `bdd canvas status` runs from that `installPath`; an unknown subcommand exits 2 with the hint; `commands/canvas.md` exists and names no permission-bypass flag; `tests/doctor.sh` in a user repository with an available pack prints the `available at` line and the `DOCTOR k/n` total does not change; `bash tests/enforcement.sh` stays green. The frozen oracle fails on the tree before the fix. Out of scope: a Codex-specific entry point, prompt-hook changes (D1). Design: docs/cascade/canvas-spec.md, FR-12 and CLI and API contract.
- t119-canvas-reentry: [bug-fix] A user cannot get back into the canvas browser view. Evidence (2026-12-13, same scratch setup): (1) `serve` and `start --serve` print `url` without the launch secret. That URL shows only `unauthorized`, and no command gives a working URL; the tester had to read `.cascade/canvas/server.json`. (2) `--open` opens the browser only at the first agent publish for each stage, slice and hop in one server process (`canvas/server.py:269-289`). After a restart with an existing graph, nothing opens. (3) The unauthorized page shows `undefined • undefined • undefined undefined undefined • rev undefined` in the header and gives no instruction. (4) An open tab does not react to a new `#launch=` fragment, because a fragment change does not reload the page. (5) Thread messages show raw Markdown (backticks and `**`). Fix: (a) add `bdd canvas open [--print]`. The CLI sends its bearer token to a new route on the running server (for example `POST /api/launch`). The route makes a new one-time launch secret, cancels the unused old secret, and the new secret expires after 120 s. A browser origin gets `403` on this route. `open` starts `CANVAS_OPEN_CMD`, `open` or `xdg-open` with the URL. `--print` writes the URL to stdout only. The secret never goes to `server.log`, to other command output, to exports or to events. The JSON output of `serve` and `start` adds `"open": "bdd canvas open"`. (b) With `--open`, the server opens the browser at start when the current stage and slice already have a graph. Otherwise it opens at the first publish, as now. (c) The unauthorized page says `Not signed in to this canvas. Run bdd canvas open in the repository terminal.` The header shows `—` for an unknown field and never shows `undefined`. (d) A `hashchange` that has `#launch=` runs the bootstrap again and then removes the fragment. (e) Thread messages show a safe Markdown subset: inline code, bold, italic, fenced code and line breaks. Build these only with DOM nodes and `textContent`; do not use `innerHTML`; raw HTML stays text. Release 3.5.15. Done when: `bdd canvas open --print` returns a URL that authenticates once; a second use, an expired secret and the replaced old secret get refused; a browser-origin request to the mint route gets `403`; `server.log` does not contain the secret; a restart with an existing graph and `--open` calls `CANVAS_OPEN_CMD` once; the UI fixture shows the unauthorized text with no `undefined`, re-bootstraps on `hashchange`, and renders the Markdown subset with no HTML injection; `grep -rn innerHTML canvas/public` finds nothing; the t112–t116 acceptance suites stay green. The frozen oracle fails on the tree before the fix. Out of scope: remote access, new auth schemes, prompt-hook changes (D1). Design: docs/cascade/canvas-spec.md, Security and privacy and Browser layout. Send-back 2026-12-14 (EXECUTE round 1, chosen in the dialog): `T119 90/90`, t112–t116 green, `MUTANTS 39/40`; survivor `32a4fb22` (`start_new_session=True` to `False` on the `bdd canvas open` launcher, `canvas/cli.py:263`) is not equivalent: without its own session, Ctrl-C or a terminal hangup in the 3 s wait also kills the browser launcher, and the oracle never checks the launcher's session. GENERATE round 2 makes the slow test launcher record its session id and AC5 check that it differs from the CLI's.
- t120-canvas-spec-publish: [feature] No step of a normal hop publishes a canvas graph, so the canvas never opens during a hop. Evidence (2026-12-13): `AGENTS.md`, the stage files, `hooks/` and `.claude/hooks/` do not name the canvas. A graph appears only after a manual `bdd canvas publish`, or when the bridge session puts a `GRAPH_JSON_BASE64` line in a feedback reply (`canvas/bridge.py:101-108`). Each 05b spec already has `## Before vs after` with a before and an after Mermaid block (`tests/lib/critique.py:82`). Fix: (a) while the canvas server runs, it watches the spec of the current hop, `docs/cascade/<CURRENT_STAGE>-<CURRENT_SLICE>.md`, with `os.stat` polling at 2 s or less. The watch makes no model call and runs no command. (b) When the `## Before vs after` section of that spec changes, the server converts its two Mermaid blocks to one schema-v1 graph (first block `before`, second block `after`) and publishes it through `CanvasStore` with `reconciliation.status: "spec_derived"` and `bdd_acceptance: false`. (c) The converter accepts this `flowchart`/`graph` subset only: direction `TD` or `LR`; nodes `ID`, `ID[label]`, `ID["label"]` and `ID(label)`; edges `-->`, `-->|label|` and `-- label -->` (`delivery: direct`) and `-.->` (`delivery: async`). It puts nodes on a fixed grid. (d) For any other syntax, the server publishes nothing, keeps the last graph, and sends a `checkpoint_error` event that names the spec line. (e) The server never replaces a graph whose status is `agent_published`, `human_proposed`, `reconciled` or `unresolved_disagreement`. In that case the review drawer shows `spec changed after this graph`. (f) The first spec-derived publish for a stage and slice opens the browser when `--open` is set. (g) Add `bdd canvas publish --from-spec`, which does the same conversion from the terminal under the same rules. (h) USAGE.md §B30 describes the journey: start the canvas once, run the hop, the canvas opens on the spec diagram, ask questions in the browser, sign edges in the terminal. The derived graph is a canonical canvas file and follows canvas-spec Evidence rule 5. Release 3.5.16. Done when: in a fixture repository with `CURRENT_HOP: GENERATE`, stage `05b`, slice `s1` and a spec with `## Before vs after`, the server publishes revision 1 with status `spec_derived` and the expected node IDs, labels and edges within 5 s, and calls `CANVAS_OPEN_CMD` once; an edit to that section makes revision 2; no edit makes no new revision; after an agent publish, a spec edit leaves the graph unchanged and the drawer notice appears; unsupported Mermaid gives `checkpoint_error` with the line number and leaves the graph unchanged; the server writes nothing to hop state, the envelope, law shards or oracle files; `bash tests/inv/D1_context_budget.sh --grow 400` stays green. Out of scope: other Mermaid syntax, sequence and state diagrams, hook changes, prompt-hook changes (D1), automatic agent publishing. Design: docs/cascade/canvas-spec.md, Main flow: GENERATE review and FR-14. Send-back 2026-12-14 (EXECUTE round 1, chosen in the dialog): `T120 90/90`, t112–t116 and t119 green, D1 24/24, `MUTANTS 39/40`; survivor `10193244` (`cur is None and …` to `or` at the block start, `canvas/specgraph.py:131`) is not equivalent: when the section has a non-Mermaid fence (for example ```` ```text ````) before the two diagrams, the mutant reads the prose and that fence as block 1 and fails with `unsupported Mermaid`, but spec R1.3 ignores the fence. The oracle never has such a fence. GENERATE round 2 adds an AC1 case: a ```` ```text ```` fence before the two diagrams is ignored and the graph is the same.
- t121-ci-speed: [feature] requested 2026-12-15. The pack's CI on a pull request takes about 60 minutes, and the `eval` job is at its 60-minute limit. Make the PR wall-clock time about 12 to 15 minutes with no weaker check: every test that runs on a PR today still runs on each PR with the same verdict power. Evidence (PR #46, run of `f571a09`, Ubuntu `ubuntu-latest`, public repository, so standard runners and matrix jobs cost nothing; `main` has no required status checks): `eval` runs `tests/enforcement.sh` as a step (`control-line.yml:20-21`) and again in the `/barbar` farm (`tests/barbar.sh:84-88`); the enforcement step took 29.5 min. In each run, T32 (`tests/enforcement.sh:601-605`) runs the full `tests/audit.sh` on the pack and discards the output: 34 s on 2026-11-26, about 1151 s now that `docs/cascade/10-audit.md` has 16 rows. `audit.sh` runs 33 leaf test commands (about 1209 s), but only 12 are distinct (about 361 s): t112 runs 6 times, t111 (215 s) 3 times. `regress` took 21.5 min, with all 42 lines in series. `self-check` took 37.5 min: the gate runs the audit and the whole regression suite again. `gradle-runner` took 24 min, with the stress scripts in series. In the suite, t108 runs t105, t105 runs t107, and t107 runs again inside t105, so one regress run executes t107 three times. Bug: the `self-check` gate log has `RG FAIL bash tests/ac/t101_goal_verdict_cache.sh`, because that job has no Gradle. When stage 11 is READY and signed, the gate needs `REGRESS n/n`, so `self-check` cannot pass. Fix: (a) remove the `control-line.sh`, `lint.sh` and `enforcement.sh` steps from the `eval` job, because the farm runs the same scripts. Keep the `drift.sh` step (t96 pin) and the strings that `tests/i17_dune.sh:57` requires. (b) T32 runs `audit.sh` with `--root` on a fixture that has one row, and checks that the git shim log is not empty. T32 still fails when `audit.sh` lets `GIT_DIR` through. (c) `tests/audit.sh` runs each distinct leaf test command one time in each audit run, and uses its exit code for every row that names it. It splits a `test:` value on ` && ` only when each part is a plain command. Any other shell syntax runs as one command, as now. The 600 s limit of a row is the sum of its leaf times. Known loss: a flaky test gets one run, not up to six. (d) Fix the `self-check` t101 bug. The gate must run t101 with real Gradle, or the job must get Gradle. A change to the T97 stub tests is a human decision. Do not skip t101. (e) Split the `regress` job across parallel runners: `tests/regress.sh --shard i/N` takes a longest-first split of the gate's own list, from recorded durations. A join job fails unless each gate line ran exactly once in all the shards, and a failing line in any shard fails the PR. Keep the job name `regress`, the string `bash tests/regress.sh --gate --ci`, `fetch-depth: 0` (t78 AC10) and `tests/regress.sh:58` word for word (t78 red-twin anchor). (f) Make `gradle-runner` a matrix of stress script × Gradle version. Remove t101 from that job only, because the `regress` job runs it with the same real Gradle. (g) The gate skips its regression run while stage 11 is not READY and signed, and prints that it skipped. The verdict is REFUSED in both cases, and the `regress` job still runs the suite on each PR. The READY path does not change. (h) `tests/regress.sh` exports the list of lines that it runs. The nested runs in t105, t106, t107 and t108 skip a script only when its exact line is on that list; t63 still runs. (i) t111 waits for its two background 120 s probes after AC6, not after AC1. t99 runs its AC2 real-timeout block in the background while AC3 runs. Items (h) and (i) change frozen oracles (t99, t105, t106, t107, t108, t111): the human chose this (2026-12-15). Record it in the `## Decisions` section of each slice's spec. No assertion is removed, and no wait that a test proves becomes shorter (t81 `sleep 35`, t99 `H=120`, the Codex 120 s probe). Release 3.5.17. Done when: one PR run on GitHub has a wall-clock time of 15 min or less, for the slowest job; a script lists each test command that the PR's jobs ran before and after the slice, and the after set includes the before set; red twins show that a failing line in any shard fails the PR, a failing leaf makes each audit row that names it not IMPLEMENTED, T32 still detects a `GIT_DIR` leak, and a READY-signed fixture pack makes `self-check` pass with t101 executed; `bash tests/enforcement.sh` and `bash tests/inv/D1_context_budget.sh --grow 400` stay green. The frozen oracle fails on the tree before the slice. Out of scope: larger runners (paid, organization plans only), caching (it saves less than 1 min), parallel tests on one runner (`tests/mutants.sh` changes files in the repository in place, Gradle lines must run in series, and short sleeps become flaky), `concurrency:` groups, and the D1 validator (`tests/inv/` is human-owned and a law). Research: three read-only agents, 2026-12-15 (test hot spots, CI topology, GitHub Actions practice). Send-back 2026-12-15 (EXECUTE round 1, chosen in the dialog): `T121 AC all PASS` (9/9), lint clean, t78 green, `MUTANTS 35/40`; the five survivors are all in the new `--join`/`--shard` code and none is equivalent: `1b16376d` (the mixed shard-count check, `tests/lib/regress_lines.py:184`: the oracle's mixed case also repeats a line, so the duplicate check catches it), `40ef0ad1` ("in no receipt", `:213`: `k < n` fails the join, but under `--ci` a `# gate-only` line missing from every receipt is not in n), `1459e5ff` (a malformed receipt line, `:201`), `3f7a5ce9` (`--shard` with `--join`, `tests/regress.sh:41`) and `2d302b29` (`head()`'s own-repository branch, `:160`). The build is kept in `git stash` (`t121-ci-speed EXECUTE build`). GENERATE round 2 makes each negative join case check the reason that `--join` prints, and adds four cases: receipts of two shard counts with every line exactly once, a `# gate-only` line in no receipt under `--ci`, a malformed receipt line, and `--shard` with `--join` (exit 64); `head()` drops the own-repository branch (`-` only when git finds no HEAD).
- t125-workflow-yaml: [bug-fix] requested 2026-12-15. The `control-line` workflow that 3.5.17 ships is not valid YAML, so GitHub runs none of its jobs. Evidence: PR #46, push of `0b25d5b`: run 49553025044 failed at once with "This run likely failed because of a workflow file issue"; `ruby -ryaml -e 'YAML.load_file(ARGV[0])' .github/workflows/control-line.yml` gives `mapping values are not allowed in this context at line 26 column 55`. Line 26 is the `eval` step that t121 added: `- name: The farm's pack checks are present (t121: the farm skips a missing lint.sh or enforcement.sh)`. In a YAML plain scalar, `: ` starts a mapping value. The same file at `f571a09` parses, and `.github/workflows/pack-self-check.yml` parses. `install.sh` ships `control-line.yml` to products (`install.sh:81`), so each product that installs 3.5.17 gets a workflow that GitHub refuses. No check found it: the t121 oracle reads the workflows as text, `tests/lint.sh` does not parse YAML, and the farm reads no workflow. Fix: (a) change that step name so that it has no `: ` (for example `(t121, the farm skips …)`); the `run:` line does not change. (b) `tests/lint.sh` parses each `.github/workflows/*.yml` and `*.yaml` under its root with a YAML parser and fails with the file, the line and the parser's message on an error. Parser: `ruby -ryaml` or Python `yaml`, the first that is present (this machine has Ruby and no PyYAML; check `ubuntu-latest` at GENERATE). When neither is present, lint prints one notice line and does not fail. Release 3.5.18. Done when: both workflows parse; lint fails on a workflow that has a plain scalar with `: ` and names the file and line (red twin); lint still passes with no parser and says so; the `control-line` run on PR #46 starts its jobs; `bash tests/enforcement.sh` and `bash tests/inv/D1_context_budget.sh --grow 400` stay green. The frozen oracle fails on the tree before the fix. Out of scope: actionlint or other workflow schema checks; a change to t121's oracle; prompt-hook changes (D1).
- t126-brief-line-wrap: [feature] requested 2026-12-15. Some briefs are one line of more than 2000 characters, and an
  agent that reads a brief with a file-read tool that cuts long lines does not see the end of the brief: `Done when`,
  `Out of scope` and the send-back notes. Evidence (`awk 'length($0)>2000'`): `05b-briefs.md:108` t121-ci-speed is
  6106 characters, `:112` t123 is 2032, `:116` t125 is 2023, and `05b-briefs-archive.md:765,769-772` (t113, t117-t120)
  are 2095 to 3652. Each send-back adds its note to the same line, so the line grows each round (t121 tripled). The
  format already has indented continuation lines (t70-t72 use them), and `tests/lib/briefs.py:38` and
  `tests/lib/recall.py:56` read them. Fix: (a) `tests/lint.sh` fails on a line longer than 1800 characters in
  `docs/cascade/05b-briefs.md`, and names the slug and the length. (b) Wrap the live long briefs into indented
  continuation lines, with no change to their text; the archive stays as it is (I18). (c) The GENERATE output shape
  and the send-back step in `docs/cascade/product-e2e-gre-pipeline.md` say that a send-back note goes on its own
  continuation line. (d) Every reader that takes a brief body reads its continuation lines: check
  `tests/lib/oracle.py:168`, `tests/lib/diverge.py:36` and `tests/lib/escalate.py`, and fix any that reads only the
  first line. Done when: a fixture brief of 1801 characters on one line makes `lint.sh` fail with its slug; the same
  text wrapped passes; `bash tests/briefs.sh find`, `archive` and lesson recall give the same result for a wrapped
  brief and for the same brief on one line; a `[diverge 4]` tag and a `[bug-fix]` tag on a wrapped brief still work;
  the t102 and t107 acceptance suites stay green. The frozen oracle fails on the tree before the slice. Out of scope:
  wrapping the archive, other docs, prompt-hook changes (D1).
  Send-back 2026-12-16 (EXECUTE LOOP 4/6): `tests/mutants.sh` found three survivors in `tests/lib/briefs.py`
  (797a9868 `and`-`or` at :181, 519fafe3 and 10e9d7e6 usage deletes at :170 and :193); the oracle does not check
  usage. AC1 must check that no command, an unknown command and `lines` with an extra argument print a usage that
  names `lines` and exit 64.
- t127-suite-cost-line: [feature] requested 2026-12-15. Two lists grow with each accepted slice and set the CI time,
  and no command shows their cost before CI reaches its limit. Evidence: `docs/cascade/regress.md` has 43 `REGRESS:`
  lines and the `regress` job took 21.5 min in series before t121 split it into shards; `docs/cascade/10-audit.md` has
  18 rows, and at 16 rows one audit run took about 1151 s (t121 brief). Only the human can remove a `REGRESS:` line
  (AGENTS.md), so the list never gets shorter by itself. `docs/cascade/regress-durations.tsv` (t121) already records
  seconds per line. Fix: (a) `tests/doctor.sh` prints one advisory line `SUITE COST  REGRESS <n> lines, ~<m> min
  serial, ~<s> min per shard; AUDIT <r> rows, <d> distinct test commands`. The minutes come from
  `regress-durations.tsv`, with 60 s for a line that it does not list, as `tests/regress.sh --shard` counts. The line
  does not change the `DOCTOR k/n` total. (b) `tests/barbar.sh merge` prints the same line before its verdict, and the
  verdict does not change. (c) When the serial estimate is more than the slowest CI job limit (`timeout-minutes` in
  `.github/workflows/`), the line adds `over <job> limit: retire or merge lines (human)`. Nothing removes, merges or
  retires a line, and no gate reads this line. Done when: a fixture with 3 `REGRESS:` lines, 2 of them in the
  durations file, prints the expected counts and minutes; a line missing from the file counts as 60 s; the `DOCTOR
  k/n` total and the merge verdict are the same with and without the line; the `over … limit` text shows only when the
  estimate is over the limit; `bash tests/inv/D1_context_budget.sh --grow 400` stays green. The frozen oracle fails on
  the tree before the slice. Out of scope: removing or merging tests, a gate on cost, refreshing the durations file,
  prompt-hook changes (D1).
- t128-gradle-runner-cold: [bug-fix] requested 2026-12-15. Since t121 split the `gradle-runner` job of
  `pack-self-check` into 5 matrix jobs, one of them fails on each push, and a different one each time. So
  `pack-self-check` on PR #46 stays red. Evidence: at `f571a09` (one serial job, 23.8 min) run 49489529134 passed. At
  `0b25d5b` (run 49553035537) `tests/stress/verdict_cache.sh` failed in 5.4 min with "the fixture is not 4 GREEN of 6
  with the cache off: DSHARP 0/6", and `affected.sh` passed. At `5c17c07` (run 49576430477) `tests/stress/affected.sh`
  failed in 0.6 min with "the full run failed" and "the affected run failed", and `verdict_cache.sh` passed in 2.1 min.
  Each fixture is a small Gradle build that gets `junit-jupiter:5.10.2` from `mavenCentral()`
  (`tests/stress/affected.sh:40-43`, `tests/stress/verdict_cache.sh:41-44`). Both scripts send Gradle's output to
  /dev/null (`affected.sh:82`, `verdict_cache.sh:81`), so the job log does not show why Gradle failed. Before t121 the
  scripts ran one after another in one job, so each later script had a warm `~/.gradle`; now each job starts cold. The
  cause is not known yet. Fix: (a) when a fixture's Gradle run fails, the stress script prints the last 40 lines of
  that Gradle output into the job log; (b) find the cause: reproduce with an empty `GRADLE_USER_HOME` locally and read
  the failing job's new log lines; (c) fix the cause in `.github/workflows/pack-self-check.yml` or in the stress
  scripts (for example a dependency warm-up step, a retry for a network error, or a shared Gradle cache). No check is
  removed and no assertion is weakened. Done when: a red twin shows that a failing fixture run prints Gradle's last
  lines; locally each of the 5 `gradle-runner` scripts passes with an empty `GRADLE_USER_HOME`; on PR #46 two pushes
  in a row give a green `pack-self-check` with every `gradle-runner` job green; `bash tests/inv/D1_context_budget.sh
  --grow 400` stays green. The frozen oracle fails on the tree before the slice. Out of scope: the `control-line`
  workflow, a change to what the stress scripts assert, prompt-hook changes (D1).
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
  SEND BACK 2026-12-18 (human, EXECUTE 1): oracle AC7 needs the AGENTS.md `7. ` line and the I15 line edited in place; the t102 regression (AC4) allows no removed line in the pipeline doc and no more removed AGENTS.md lines. Re-GENERATE: AC7 accepts add-only rule texts (a new line in rule 7's block, a new I15 line). The first build is kept on branch t130-build-1 (2e9f2e0): reuse it; it also fixes slice_base (hop-open commit), the T81 twin anchor and the mutant survivors.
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
- t132-regress-dup-mutants: [bug-fix] requested 2026-12-18. Found on EXECUTE 05b t130: one `tests/loop.sh` run
  took 4870 s. The goal runs `bash tests/mutants.sh`, and `docs/cascade/regress.md` (t109) also has
  `REGRESS: bash tests/mutants.sh`, so the standing `bash tests/regress.sh # standing` line runs the same mutants a
  second time on the same tree. Each mutant re-runs the slice's AC, which can be a full end-to-end loop. Fix: when
  `tests/regress.sh` runs inside `tests/loop.sh` and the goal has a line with the same command, skip that REGRESS line
  and print `SKIP  in goal  <line>`, counted apart like `gate-only`. Run it as usual outside a loop (merge gate, CI)
  and when the goal has no such line. Do not change or remove any `REGRESS:` line (human-owned). Done when: a fixture
  goal with `bash tests/mutants.sh` and a regress file with the same line runs mutants once per loop and prints the
  SKIP line; `tests/regress.sh` alone and `--ci` still run it; a goal without the line still runs it in regress;
  t109 and t110 acceptance suites stay green; D1 stays green; the frozen oracle fails on the tree before the slice.
  Out of scope: a cache of mutant verdicts, a change to `MUTANTS_MAX`, prompt-hook changes (D1).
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
- t142-law-discovery-review: [feature] Level 1, first of six. Read [t142](law-discovery-spec.md#t142).
  Require a structured risk review on new 05b designs through one reader shared by git, Stop and autopilot.
  Verify the slice, scenario, cited files and laws, reasoning and findings against the reviewed snapshot.
  Halt on conflicts and unresolved critical risks. Done when a justified zero-proposal review passes, missing,
  stale, malformed or unstaged-only evidence fails, and upgrades preserve historical slices and recovery paths.
  Cover installed packs and keep D1 green. No automatic law edits or proposal quota.
  Send-back 2026-12-27: the first build's oracle detected 30 of 40 sampled mutations. Cover invalid line
  syntax, indexed symlinks, fences outside the review, unsupported commands, missing or mismatched
  openings, and missing reader files during both advancement and cancellation.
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
