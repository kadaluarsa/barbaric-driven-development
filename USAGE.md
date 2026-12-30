# How to install and use BDD

Three readers, three sections. Read yours; skim the others.

- **§A — You don't write code.** What it is, what you'll be asked to click, what "halt" means.
- **§B — You write code.** Install, daily use, laws, shipping, upgrades, troubleshooting.
- **§C — You are the agent.** The operating contract, in one page. `AGENTS.md` in the repo is the binding text; this is the quick reference.

---

## §A — If you don't write code

**What BDD is.** A set of rules and checks that make a coding agent *prove* its work instead of describing it. The agent builds; scripts check; you sign the decisions that matter. Nothing reaches the main branch on the agent's word alone.

**What you'll be asked to do — only ever these three things:**

1. **Describe what you want**, in plain language, in the chat. *"Add multi-currency balances."* The agent turns it into a plan.
2. **Approve a dialog** that says *HUMAN SIGNATURE NEEDED*. It shows exactly what the agent proposes to change (usually: which slices to build, or a product rule). Approve = "yes, do this". Deny = "no, rethink". That click is your signature; the agent cannot click it for you. This works the same on **Claude Code Remote and the web** — approve the dialog right there; you never need to pull the repo to a local machine to sign. (`bash tests/sign.sh` is only a fallback for hand-editing from a plain git client.)
3. **Say "ship it"** when the work is done — the agent runs the audit, you approve one more dialog (READY), and it opens a pull request for a human to merge.

**Words you'll see:**

| Word | Meaning |
|---|---|
| **law** (D1, D2…) | a rule the product must never break — *"balance MUST NOT go negative"*. Laws are tested every time; a broken law blocks everything. |
| **slice** | one small feature or change, about the size of one pull request |
| **hop** | one step: either *plan a slice* or *build a slice*. The agent stops after each one. |
| **autopilot** | you approve a list of slices once; the agent builds them all, unattended, and stops if any law breaks |
| **HALT** | the agent stopped on purpose and says why. Not an error — read the reason; someone decides. |
| **diverge** | tag a feature's brief `[diverge]` and, before any plan is written, you see 3 (or N) different designs — the first always the simple, boring one — each saying what it gives up, when you'd regret it, and a quick test that would prove it wrong. You name the one you want; your approval in the dialog makes it final. The agent never picks. |
| **critique** | before you review a feature's plan, a second AI that did not write it lists at most 10 concerns, each with proof you can check (a command to run, or a line to read), and the author answers every one: *fixed*, *rejected because…*, or a question for you. It advises; it never decides. The plan also shows a before/after diagram and a plain benefits-and-trade-offs table. |

**What can't happen:** the agent cannot skip the checks, sign for you, weaken a law, or merge. If it needs a decision it stops and asks. If you're unsure what a dialog means, deny it and ask — denying is always safe.

---

## §B — If you write code

### B1. Install (once per machine)

```bash
claude plugin marketplace add kadaluarsa/barbaric-driven-development
claude plugin install bdd@bdd
```

For Codex CLI 0.165.0 or later, install the plugin and trust its hook definitions:

```bash
codex plugin marketplace add kadaluarsa/barbaric-driven-development
codex plugin add bdd@bdd
```

Then run `/hooks` in Codex and review/trust BDD's current hook definitions. Hooks are inactive until trusted. Codex does not support the BDD `PreToolUse` human-approval response, so edits to human-owned cascade state are denied inside agent tools. A human makes those edits outside agent tools and runs `bash tests/sign.sh` before committing. Codex receives the lifecycle hooks and skills; Claude Code also provides BDD's slash commands.

That's the install. Claude Code sessions on this machine now have the hooks, `/barbar` `/loop` `/audit` `/doctor`, and the skill. Codex has the hooks and skills after trust review.

To request route guidance, invoke `bdd-work` in the client's documented way: Claude Code uses
`/bdd-work`; Codex accepts an explicit request to use `$bdd-work`; Cursor offers `/bdd-work` in
Agent chat; OpenCode exposes the `skill` tool for loading `bdd-work`. The shared project skill is
at `.agents/skills/bdd-work/SKILL.md` after standalone installation. A skill route is advice;
approval and enforcement still come from the signed cascade and its git/CI gates.

Native skill behavior probe status ([sanitized metadata](evals/probes/t83-native-skills.json)):

| Client | Version | Status |
|---|---|---|
| Codex CLI | 0.165.0 | supported |
| Cursor Agent CLI | 2026.10.22-27dcf5f | unverified |
| Gemini CLI | unavailable | unverified |
| OpenCode | 1.4.3 | unverified |
| Zed | unavailable | unverified |

Codex's synthetic probe discovered the skill and returned the right route with a relative source
citation; its full tool stream contained only read commands and its disposable git tree stayed clean. Cursor required
authentication, OpenCode timed out with a dirty disposable tree, and Gemini CLI and Zed were
unavailable. The other clients have an available skill format, with read-only behavior unverified.

Run `/doctor` (or `bdd doctor`) after a clone, an upgrade or a bad merge: it walks the enforcement layers in I18 order and prints `DOCTOR k/n`, so a dead layer shows up now rather than the next time a guard silently fails to fire. `bdd check` verifies the shipped *files*; doctor asks whether the pipeline still *works* — the difference that matters most is `core.hooksPath`, which is git config and does not travel with a clone. Before its score, doctor prints one advisory line, `SUITE COST  REGRESS <n> lines, ~<m> min serial, ~<s> min per shard (<N> shards); AUDIT <r> rows, <d> distinct test commands` (t127), and `tests/barbar.sh merge` prints it before its verdict: the minutes come from `docs/cascade/regress-durations.tsv` (60 s for a line it does not list), and `over <workflow>/<job> limit (<L> min): retire or merge lines (human)` shows when the CI job that runs the suite would pass its `timeout-minutes`. No gate reads it; only you retire or merge a `REGRESS:` line.

Need the pipeline out of the way while you debug something unrelated? `bdd disable` stands down Layer 1 (git hooks) and Layer 2 (agent hooks) and records exactly what it replaced under `.cascade/disabled/`; `bdd enable` puts both back byte-for-byte. **It never touches Layer 0.** CI still runs the farm and the merge gate still refuses, so work done while disabled cannot merge — a disable that reached Layer 0 would be a merge bypass with a friendly name. Every status surface (`bdd status`, `/doctor`, `bdd check`, the session seam) leads with `BDD DISABLED` so a forgotten stand-down cannot pass for a green pipeline, and `.cascade/disabled/` is gitignored so it stays local to you.

*Prefer no plugin?* Standalone works on any agent and gives the same git-level enforcement: `git clone https://github.com/kadaluarsa/barbaric-driven-development.git ~/tools/bdd`, then in each repo `bash ~/tools/bdd/install.sh .` and `git commit -am "cascade: install"` (no key needed for the install). `bash ~/tools/bdd/install-global.sh` adds a `bdd` terminal command.

### B2. First time in a repo (five minutes)

1. Open Claude Code or trusted Codex CLI in the repo and **type the first thing you want built.** With no BDD in the repo the agent offers to install the repo-side layers — git hooks, `tests/`, the envelope, `AGENTS.md`. **Approve** the install in Claude Code; in Codex, review the proposed changes and have a human sign cascade state with `bash tests/sign.sh`. It commits them as `cascade: install`.
2. **Claude Code:** run **`/barbar init`** — the agent scans the repo (commit log, tests, docs, the money/auth/export paths) and writes `docs/cascade/proposals.md`: candidate laws with validator and red-twin ideas, plus audit rows for what already exists. Say which laws you accept; it edits the envelope; **approve the dialog**. Laws are yours to sign, never the agent's to invent. **Codex:** BDD does not provide `/barbar init` or other slash commands; follow the manual proposal and signing workflow in this guide and `INTEGRATION.md`.
3. **Protect `main`** — one command, `INTEGRATION.md` → Layer 0. Until then a refused merge is advisory.
4. Restart the session once so it re-reads the repo.

### B3. Daily use

| You want | Do | What happens |
|---|---|---|
| **a feature** | type it | agent drafts the brief, proposes the edge → **approve** → spec → build to `LOOP n/n` → next … → `AUTOPILOT HALT: list complete` |
| **several features overnight** | type them all, approve the list once (put `10 audit` last), then `/barbar auto` (or `bdd auto` in a terminal) | same, unattended: slices, then the audit — ends at `AUDIT n/n CLEAN` or a halt |
| **a bug fix, refactor, dep bump, typo** | just type it | no hop, no dialog; laws still hold via pre-push and CI (the `laws` check on every PR, §B38) |
| **to ship** | say so; `/audit` → **approve** READY → `/barbar merge` → `ALLOWED` → open the PR | stage 10 is computed from the tree; stage 11 is your signature |

Rule of thumb: **changes what the product promises → feature (an edge); doesn't → chore (just work).**

### B4. The one thing that matters: laws

A law is one line in `docs/cascade/envelope.md`, four fields:

```
D1 | balance MUST NOT go negative | pytest tests/inv/test_D1.py | INV_MUTANT=D1 pytest tests/inv/test_D1.py
```

The envelope ships with a commented example only — a line starting with `#` or containing `{{…}}` is never a law, so a fresh repo runs autopilot with zero laws (and nags you to add some). Validator must pass; the **red twin** must *fail* — it's the bug the law forbids, made runnable. `bash tests/dsharp_strength.sh` scores every law GREEN / RED / **THEATER** (the twin passed: the test can't fail — fix the test) / UNPROVEN (missing pieces — blocks the loop). Declare a law before the slice that could break it; the agent may build the validator and twin. Cover the *failure path* — the script proves the test can fail, only you can see it fails for the right reason.

Three real laws — money, tenancy, idempotency, data loss, entitlement — do more for long-run correctness than anything else in this document.

### B5. When the agent halts

`AUTOPILOT HALT: <reason>` or a refusal means: a law is RED and it can't fix it inside the slice; a signed edge was blocked; or the request contradicts a law. Read the reason, then either change the law (approve the dialog) or drop the request. Never `--no-verify`, never set `CASCADE_HUMAN` for an agent, never hand-edit the envelope when a dialog would do.

**When autopilot refuses its own edge** (since 3.0.1, t81) the refusal names what failed — the validator, the omitted
law or the loop refusal — exactly as `bash tests/loop.sh` would on that tree. The check runs the loop against the
hop state from just before the edge (`CASCADE_HOPSTATE`; `CASCADE_ENVELOPE` only in a repo whose hop state still
lives in the envelope), reads the laws from the envelope, and runs validators with both variables unset. Since 3.5.23 (t131) the loop hands each validator the same pre-edge
hop as `CASCADE_GATE_HOP`, bound to the repo by `CASCADE_GATE_ROOT`: `tests/mutants.sh` and `tests/oracle.sh` (through
`oracle.hop()` and `affected.hop_base()`) judge the hop that is ending, so an open survivor refuses the edge at the
commit as it does in the edit dialog. A reader in another repo (another root) ignores the pair, and the loop clears an
inherited pair before each validator. It gives up
after 60 minutes (`BDD_AUTOPILOT_LOOP_MINUTES`) and kills everything the loop started.

**Judging a delivery, and routing a prompt** (since 3.4.0, t91). `bash tests/scorecard.sh` prints one card for the
slice from the tree — oracle, loop (only if it passed on *this* tree), review, drift, diff, builders — and `SCORECARD
pass`, `fail` (naming the field) or `incomplete` (something could not be proven). The same tree prints the same card
for anyone; `--full` adds the regression suite before a merge. Every prompt during a hop also gets a `ROUTE …` line
(investigation, bug-fix, feature, refactor, verification) with steps to copy into the todo list, chosen by rules, not by
the model. Tag a brief `- <slug>: [bug-fix] …` and its oracle must fail on the unfixed tree before you can sign it.

**When you switch models mid-slice** (since 3.3.0, t90). Every Stop records the host and model in `.cascade/builders`
(on a host without hooks, `bash tests/handover.sh --as <host>/<model>` records it — AGENTS.md makes that the first
command). If more than one builder worked an EXECUTE hop, the accept edge and autopilot wait for a fresh reviewer's
rows over the diff since the switch, in `docs/cascade/<stage>-<slice>-switch-review.md`, every row answered and newer
than the last switch and the last product commit. `bash tests/switch.sh` says where you stand; `bash
tests/handover.sh` gives any agent the hop, the recall index, the oracle and the builders in one go.

**The frozen oracle** (since 3.2.0, t89). On a 05b slice the GENERATE hop writes the acceptance tests too, and pins
them: `bash tests/oracle.sh --write --run "bash tests/ac/<slice>.sh" tests/ac/<slice>.sh` records a sha256 per file and
the exact goal command in `docs/cascade/05b-<slice>.oracle`. The critic reviews them with the spec; your
GENERATE→EXECUTE signature freezes them. During EXECUTE no builder — whichever model you switched to — can edit them:
the session denies it, the commit is blocked, and `tests/loop.sh` refuses unless every frozen file matches the
manifest committed when EXECUTE opened and the goal runs each `run:` command exactly. A wrong oracle is a send-back to
GENERATE. Opt out with `- ORACLE: off` inside `<EDIT>` in the envelope. Tests kept outside `tests/` need their path
in `docs/cascade/generate-writable.txt`, which replaces the defaults, so list `docs/` and `tests/` there too.

**When a slice stops moving** (since 3.1.0, t84) the run ends for you instead of at the hop cap. Every
`bash tests/loop.sh` pass appends one line to `.cascade/loop-history` (local, gitignored). Under a signed list, 3
passes of this hop at the same `LOOP k/n` with the same failing validators — or 3 passes with no edit between them —
print `WATCHDOG: …` and the Stop hook stops with the reason (`WATCHDOG` in `decisions.log`). A slice whose `k` rises,
or whose failures change after real edits, is never stopped. `BDD_WATCHDOG_PASSES` changes the 3 (`0` turns it off).
Hops you drive yourself are not stopped. At every EXECUTE accept edge — autopilot's included — you are told which
changed paths the plan's `## In scope this execute` list does not name (`DRIFT` in the log). That is a notice, not a
refusal: the loop's verdict is the bar.

### B6. Upgrading

**Two halves.** `claude plugin update bdd@bdd` refreshes the machine-wide half (hooks, commands, skill). Each repo's `tests/`, `.githooks/` and commands come from `install.sh`.

**Since 2.6.0 the plugin refreshes each repo itself.** The first session after a plugin update runs the plugin's `install.sh` over the repo, when all of these hold:
- the cascade is idle (`CURRENT_HOP: NONE`);
- the working tree is clean;
- no shipped file was edited since it was installed;
- the plugin is newer than the repo;
- no other session is refreshing it.

Your `goal.md`, envelope and hop state are never touched. The refresh runs in a temporary git worktree and is checked with `install.sh --check` there. It reaches your tree in one atomic step, and only if your tree is still clean, so a failure leaves the repo untouched. The session then tells you to commit it: `git add -A && git commit -m 'cascade: update pack to X'`. When a condition fails, you get one line saying which one, and the command to run by hand. `BDD_AUTO_REFRESH=0` turns the refresh off. Standalone installs have no plugin, so you re-run `install.sh` as before. `install.sh --check .` reports drift either way.


Plugin: `claude plugin update bdd@bdd`, then in each repo `bash "$(claude plugin list 2>/dev/null | grep -A1 bdd | tail -1 | sed 's/.*: //')/install.sh" .` — or simpler, ask the agent: *"upgrade BDD in this repo"* (it runs the plugin's `install.sh`; idempotent, keeps your envelope, laws and settings). `install.sh --check .` in CI reports drift: a softened hook, a deleted script, an unwired hook, a gitignored layer.

### B7. Messages and scores

| You see | Meaning | Do |
|---|---|---|
| `LOOP k/n`, k<n | a validator or in-force law failed | fix in the slice, or send back; never delete a test |
| `LOOP REFUSED … GENERATE` | someone asked for a loop on a spec hop | nothing — correct |
| `LOOP REFUSED … not in force` | a law lacks validator or twin | complete it, or `WAIVE_DSHARP: D2 <reason>` in `goal.md` (you, in writing) |
| `ORACLE k/n` | k of n oracle pin checks passed; this does not execute acceptance tests | on EXECUTE, preserve the pin and run its tests; a wrong oracle needs a send-back |
| `SWITCH red` | a switched builder lacks a current committed independent review or answered R# rows | follow the named review requirement; never edit provenance to hide the switch |
| `SCORECARD fail` / `incomplete` | required delivery evidence failed or could not be proven | read the named field; `--full` also runs regressions |
| `ROUTE …` / `STEPS …` | workflow advice chosen by deterministic rules | follow the route within the signed hop; it grants no new scope |
| `EFFORT recommend=… applied=unknown …` | conservative effort advice, without host-setting application | use §B19's CLI for structured evidence/profiles; `BDD_EFFORT=off` hides this advice |
| `WATCHDOG: …` | signed autopilot has stalled on repeated failures or an unchanged tree | inspect the named failure and halt for human review |
| `scope: …` / DRIFT log entry | changed paths fall outside the plan's scope list | review the diff; a notice, unless `DRIFT_GATE` is signed (§B34) |
| `DRIFT REFUSED: …` / `scope gate: …` | the signed scope gate refused the accept edge: a changed path the plan does not list, or the check could not run | revert the path, send the slice back to GENERATE to list it, or sign it into `DRIFT_ALLOW` (§B34) |
| `DSHARP THEATER D2` | D2's twin passed — its test can't fail | fix the test |
| `CRITIQUE k/n`, k<n | a 05b spec reached its edge without a committed, fully answered critique (or without its before/after diagram and trade-offs table) | run the spec critic, commit its rows verbatim, answer each one, re-run `bash tests/critique.sh` |
| `FAIL    critic …` (CRITIC_CROSS_MODEL on) | the critique has no single `critic: <host>/<model>` line from the rows commit, or the critic is a builder's model family, or no builder is recorded | run the critic on another family (§B33), write its line with the rows, or `bash tests/handover.sh --as <host>/<model>` |
| `CRITIQUE n/a` | not a GENERATE 05b hop | nothing |
| `DIVERGE k/n — waiting on your choice` | a `[diverge]` slice's options are ready | read them, name one; approve the dialog |
| `DIVERGE k/n`, k<n | a `[diverge]` slice's options are incomplete, copied, rewritten, or the pick is unsigned/uncommitted | fix what the FAIL line names; the pick is always yours |
| `AUDIT k/n DIRTY` | a row has no path, a red test, or a PRD item has no row | punch list, re-audit |
| `could not fingerprint the tree` / `tests/audit.sh did not finish` / `tests/critique.sh did not finish` (Stop hook) | a check behind the edge could not finish — it timed out or crashed; until 2.1.0 this passed silently | run the named command by hand and read its output; in a plugin-mode repo, re-run `install.sh` first. The hook sends the agent back once, it is not a wall |
| `LOOP n/n, but the tree could not be fingerprinted` | every validator passed, but git could not describe the working tree, so no receipt was written | `git status` shows why; fix that, re-run the loop |
| `receipt and this repo's fingerprint come from different pack versions` | the loop receipt predates an upgrade | run `bash tests/loop.sh` once; if it repeats, re-run `install.sh` so the repo's `tests/` match the plugin |
| `loop: 6 lines — 4 proven in 2 gradle build(s) (14s), 2 ran alone (9s)` | plain Gradle lines were batched (B9); the rest ran one by one, as before 2.6.0 | nothing. Logs are in `.cascade/loop/` |
| indented `\| …` lines and `log: .cascade/loop/3.log` under a `FAIL` | the failing tests Gradle printed, then the end of that line's output | read them before re-running anything |
| `BDD REFRESHED: … 2.5.0 to 2.6.0` | the plugin updated this repo's shipped scripts at session start | review the diff, then `git add -A && git commit -m 'cascade: update pack to 2.6.0'` |
| `BDD VERSION DRIFT … not refreshed automatically: <why>` | the plugin is newer, but a refresh was not safe (open hop, dirty tree, an edited shipped file, …) | fix what `<why>` names and start a new session, or run the printed command |
| `HUMAN SIGNATURE NEEDED` (dialog) | the agent proposes a hop edge, law, list, `<EDIT>` or law-test change | approve = sign; deny = send back |
| `BLOCKED …` (commit) | an agent tried a human-owned change without a signature | send back; if the change is right, approve it via the dialog |
| `BARBAR merge REFUSED` | one of the four gate conditions is missing — the line names it | fix that condition; never "fix" the farm with product code |
| `/barbar` not listed | session started before install, or plugin not installed | restart the session; `claude plugin list` |

### B8. Measured

`PROBES k/7` (agent conformance) and `STRESS k/n` (features + a law-contradicting trap) in `evals/`. Re-run after a model change — `evals/spike/README.md`. The number to watch overnight is `DSHARP k/n`.


### B9. Gradle products: what the loop batches

`tests/loop.sh` used to run each `VALIDATOR:` line as its own build, so a Gradle product paid its configuration time once per line. Since 2.6.0, consecutive plain `./gradlew …` and `gradle …` lines share builds. They run at their place in the goal, so a Gradle line still sees whatever an earlier shell line did. The loop reports a line as passing only when Gradle's own task results prove it. Every other line, and every failure, runs alone exactly as before, so a verdict never changes.

- **Which lines are batched.** A line qualifies when all of these hold:
  - it is a task list (`:app:testDebugUnitTest`, `test`), optionally with `--tests <pattern>`;
  - its options are common ones such as `-q`, `--offline`, `-Pk=v` or `-x task`;
  - it has no shell syntax: no `&&`, `|`, `$VAR` or `cd …`;
  - there are at least two such lines in a row.

  Anything else runs alone. It needs a Gradle version verified on real Gradle: 8.5 to 9.1.x, today. On any other version every line runs alone, as before, until that version is verified.
- **Exact (the default).** Lines that use the same test task with *different* `--tests` filters can't share a build, so they go into separate waves, one build each. On a two-module fixture with four lines: 29s → 18s per pass.
- **Merged (you opt in).** Add `- LOOP_GRADLE_MERGE: on — locked <date> — reason: <why>` inside the `<EDIT>` block of the envelope's Locked decisions, then sign and commit it. An uncommitted line does nothing, and the last such line wins, so a later `off` turns it back off.
  - Filters on one test task are then unioned into a single run. On the same fixture: 29s → 9s, and 7s on a pass where nothing changed.
  - **The cost:** tests from different lines share one test JVM, as `./gradlew test` and CI run them. A test that only passes because another line's test ran first could pass the loop.
  - A law's `check:` line is never merged, and every failure is still re-run alone.
- **Turn it off:** `BDD_LOOP_RUNNER=shell bash tests/loop.sh`. No environment variable can turn merging *on*.
- **The configuration cache (since 2.7.0).** A batched build gets `--configuration-cache` unless you have said anything about the cache yourself: a `--[no-]configuration-cache` or `-Dorg.gradle.configuration-cache…` on the line, `GRADLE_OPTS`, or any `org.gradle.configuration-cache…` key (`problems=warn` included) in the project's, `~/.gradle`'s or `$GRADLE_HOME`'s `gradle.properties`. Then your setting wins, and the pack adds nothing. A repeat pass then skips configuration. Lines that run alone never get it.
  - **If your build rejects it,** the wave is run again without it and the reason is logged in `.cascade/loop/tuning.log`; `.cascade/gradle/tuning.tsv` remembers the drop until a build file or the Gradle version changes, so you pay the rejected build once.
  - **The cost:** with the cache on, Gradle runs a build's tasks at the same time, so a wave's `:core:test` and `:app:test` may overlap. Tests that share a port or a file then fail in the batched build; it proves nothing and those lines run alone, so the verdict is the alone verdict. To keep the old behaviour, set `org.gradle.configuration-cache=false` in `gradle.properties`, or run with `BDD_GRADLE_TUNING=off`.
  - The `loop:` line names what was added (`; tuning: --configuration-cache`) and any daemon a build had to start (`; daemon: 1 started (…)`; `unknown` when a `-q` log hid it).

### B10. Gradle laws: one build instead of two per law

Every law costs two commands, its `check:` and its `break:`. On a Gradle product each is a whole build. Since t64
`tests/dsharp_strength.sh` can prove a Gradle law GREEN from one shared law build, if you opt in.

- **Write the law in this shape**, which is also the only one that is scored correctly by its own two commands:

  ```
  ### D7 — <MUST / MUST NOT, one sentence>
  check:  ./gradlew :core:test --tests 'com.x.D7*'
  break:  INV_MUTANT=D7 ./gradlew :core:test --tests 'com.x.D7*' --rerun
  ```

  The test applies the mutation in test wiring when `System.getenv("INV_MUTANT")` is its own id.
  - `--rerun` matters. The environment is not a Gradle task input, so without it a `break:` run right after its
    passing `check:` is `UP-TO-DATE` and passes, which reads as THEATER.
  - `-Dinv.mutant=…` on the command line never reaches the test JVM.
- **Sign the switch.** Add `- DSHARP_GRADLE_HARNESS: on — locked <date> — reason: <why>` inside the `<EDIT>` block
  of the envelope's Locked decisions, then sign and commit it. Off, or uncommitted, every law runs its own two
  commands, as before.
- **What it proves.** Only GREEN. A law whose test task has a `doFirst`/`doLast`, an `onlyIf`, a `finalizedBy`, a
  different environment, or a task input the copy does not reproduce is scored by its own two commands. So is a
  law in another shape, on an unverified Gradle version (8.5 to 9.1.x today), or whose result is RED or THEATER.
  `.cascade/laws/law-harness.tsv` says why for each law.
- **The merge gate never uses it.** `tests/barbar.sh merge` scores every law with its own two commands.
- `DSHARP_HARNESS=off bash tests/dsharp_strength.sh` turns it off for one run.

### B11. Affected laws: a hop runs what its diff can break

Since t66, an EXECUTE hop requires the laws its diff can reach, not every law in the repo. The merge gate and the
nightly run still prove every law; selection is a hop-time tool only.

- **Map a law with what you already write.** A law guards the file(s) in its `path:` (a directory guards everything
  under it; the documented `:symbol` suffix is stripped, so `src/wallet.py:withdraw()` guards `src/wallet.py`) and
  the Gradle module its `check:` names (`./gradlew :app:test` guards `:app`). A change in `:core` also reaches
  `:app` when `:app` depends on `:core` — the selector reads that graph from Gradle once per hop.
- **A law that guards neither keeps running everywhere.** No `path:` and no one-module Gradle `check:` means the
  full set. Mapping is opt-in per law, and the fail-closed default is exactly the old behavior.
- **The base is the commit that opened this hop**, not the branch point: the newest commit touching
  `docs/cascade/hop-state.md`, whose `CURRENT_HOP/STAGE/SLICE` match the working tree. Earlier hops on the same
  branch are not paid for again. If no such commit exists, or the hop state differs, the full set runs.
- **Three states, never a quiet pass.** `affected` must be in `/goal`; `not affected` is printed by name and is
  neither `k` nor `n`; a law omitted from `/goal` that is affected is still `FAIL` (I13). A validator you list
  anyway still runs — selection removes a requirement, never evidence.
- **It fails closed.** Build logic (`settings.gradle`, `build.gradle`, `gradle/`, `buildSrc/`, …), a signed
  `- AFFECTED_SHARED_MODULES: :core, :api` line, an unreadable module map, an unknown module, an unmapped file,
  an unmapped law, or an unparseable Gradle selector all print `AFFECTED full — <reason>` and require every law.
  `docs/` and `*.md` are ignored unless a law guards them with `path:`.
- **Look before you write `/goal`:** `bash tests/affected.sh` (or `--list`, `--why`, `--base REV` for a report).
  `tests/loop.sh` computes the same set itself, with no environment override for the base; an environment variable
  cannot hide a law.
- **The schedule.** Each hop: affected checks. Merge (`tests/barbar.sh merge`) and stage 10: every check and every
  Red twin — selection never reaches a merge decision (I18:49, AGENTS rule 6). Nightly:
  `.github/workflows/nightly.yml` runs every check and twin with no base and no selector.
- **Measured (E1, Gradle 9.7.1, warm daemon, 20 laws over 3 modules):** full hop 20 checks in 15.26s; affected hop
  5 checks in 3.71s; the module map alone 0.42s. The saving grows with the number of laws the diff cannot reach.

### B12. The verdict cache: a law's GREEN is reused when nothing it declares changed

Since t65, `tests/dsharp_strength.sh` remembers each law's GREEN in `.cascade/verdicts/<id>.json` (git-ignored, local)
and reuses it, printed `GREEN     D7  <law>  (cached)`, only when it computes exactly the same key. That speeds up
`doctor.sh`, the signing hook and your own re-runs while you fix a law. It never touches an audit or a merge.

- **What is in the key.** The law's `check:` and `break:`; every file it declares — its `path:` (`:symbol` stripped)
  and every existing file its commands name, documents included — and, for a Gradle law naming one `:module:task`, every file under that
  module and the modules it depends on (t66's map, read fresh each run); every build-logic file, every file in a
  signed shared module, and every non-doc file that no law or module declares; the toolchain (`./gradlew --version`,
  OS, bash, python); the pack version and the scoring scripts' own hashes; and the verdict-relevant environment
  (`INV_*`, `DSHARP_*` except the four speed switches, JVM/Gradle options, `PATH`, `VIRTUAL_ENV`, `CONDA_PREFIX`,
  `PYTHONPATH`, `NODE_PATH` and similar, any `$VAR` a law's commands use). `docs/` and `*.md` are inputs only for a
  law that names them, an unmapped law, or under `tree` scope. Git-ignored dependency trees (`node_modules`,
  `~/.m2`, a virtualenv's packages) are not hashed: name what matters in `path:`.
- **Declare what a law reads.** A law whose test reads a file it does not declare — a helper owned by another
  module, or a file another law names in `path:` — can keep a stale cached GREEN after that file changes. Name it
  in `path:` or map the law to its module. For a repo that cannot, sign `- DSHARP_CACHE_SCOPE: tree` inside `<EDIT>`
  in the envelope: then any edit, documents included, invalidates every law, and only an unchanged tree reuses one.
- **Only GREEN, only proven, only on an unchanged tree.** RED, THEATER and UNPROVEN always re-run and are never
  stored. A GREEN is stored only when the worktree's fingerprint after the run equals the one before (a law that
  writes into the tree, or an edit during the run, stores nothing: `CACHE     not stored — …`).
- **Any doubt is a miss.** No git, a failed module map, a failed `--version`, an unknown shared module, or any error
  in the cache prints `CACHE     off — <reason>` and scores every law the old way. A forged or corrupt entry (wrong
  key, wrong id, not exactly `GREEN`, bad JSON, a symlink) is ignored. The last line before `DSHARP k/n` says
  `CACHE     <h> hit, <m> run`.
- **Where it is off.** `DSHARP_CACHE=off` (or any value other than `on`; empty counts as unset) is the pre-t65
  script exactly. `tests/audit.sh` always runs with it off — IMPLEMENTED needs a test that passes now (AGENTS
  rule 4) — and so do the merge gate (`tests/barbar.sh merge`) and the nightly's dsharp step: a remembered verdict
  is not tree evidence (I18:49). A run with no declared law does nothing at all.
- **The cache is not evidence.** Anyone who can run `tests/lib/verdict_cache.py` can write a correctly keyed entry.
  That is why nothing that decides an edge, an audit or a merge reads it.
- **Gradle's build cache, for the law build only.** With the cache on, the t64 law build runs with
  `--build-cache`, so unchanged modules compile FROM-CACHE; the law copies themselves stay `cacheIf { false }` and
  always execute. A law whose own command says `--no-build-cache` keeps it. A remote cache is used only when
  `- DSHARP_GRADLE_BUILD_CACHE_URL: https://…` is signed inside `<EDIT>` and committed, and it is applied after the
  project's settings script, so the project cannot change its URL or turn `push` back on. No flag is ever added to
  a law's own `check:` or `break:`.
- **Clear it:** `rm -rf .cascade/verdicts`.
- **Measured.** E1 (stub, 20 laws over 3 modules): cold 40 law commands, warm 0, a `:core` edit 10. E2 (Gradle
  9.1.0 wrapper, 6 laws over 3 modules, warm daemon, harness signed): cache off 6.38s, cold 6.99s, warm 4.52s, a
  `:core` edit 6.35s; after `clean` the law build compiles FROM-CACHE and every copy still executes.


### B13. Law shards: laws in more than one file

Since t67, laws may live in `docs/cascade/laws/<module>.md` as well as in `envelope.md`. A hop reads the envelope
and only the shards it touches, so the read cost follows the change, not the number of laws ever written.

- **Same laws, same format.** A shard holds `### D#` blocks (or legacy one-liners) inside `<EDIT>`, exactly as the
  envelope does. `tests/lib/laws.py` reads the envelope, then every `docs/cascade/laws/*.md` in filename order, as
  one set: `DSHARP k/n`, the merge gate, `/goal` and stage 10 see the same laws split or not. `README.md` in that
  directory is documentation, never a shard.
- **One id, one law.** An id in two places — two shards, a shard and the envelope, or the envelope twice — is FATAL:
  `dsharp_strength.sh` prints `FATAL`, `loop.sh` refuses, `audit.sh` is DIRTY, and nothing runs until a human
  gives one of them a new id. `/barbar init` lists every existing id before it proposes.
- **Splitting is yours to sign.** Moving a law out of the envelope, adding, editing or removing one in a shard, and
  renaming or deleting a shard are D# changes: pre-commit and the agent hook guard them like the envelope's. Sign
  with the dialog or `bash tests/sign.sh` (it sees new untracked shards and removed ones) and commit.
- **Index the shards.** List each shard, inside `<EDIT>`, in the envelope's `## Law shards` section. `tests/lint.sh`
  fails on a shard missing from the list or a listed file that does not exist; the laws are read either way.
- **Decisions stay in the envelope.** `DSHARP_GRADLE_HARNESS`, `AFFECTED_SHARED_MODULES` and the other locked
  decisions are read only there; lint flags one written in a shard.
- **What a hop reads.** The prompt hook prints `LAW SHARDS THIS HOP`: before a slice's spec exists, every shard with
  its law count and id range; once it exists, the shards it names; on an EXECUTE hop, also run
  `bash tests/affected.sh --shards` for the shards the diff reaches. After a compact, preserve re-injects the
  envelope's laws in full and one line per shard.
- **After a context break** (since 3.1.0, t85). On an open hop, preserve also re-injects a *recall index*: where
  this slice's work lives — the brief at its line in `05b-briefs.md`, the spec with its plan / AC / scope line
  numbers, the critique, the goal, the last loop pass, an older halt, the commits since the hop opened. Pointers,
  not content: the agent opens what the hop needs. At most 25 lines; only files that exist; nothing at NONE.
  `BDD_RECALL_TIMEOUT` (default 10 s) bounds it, and a repo whose pack predates it is told to re-run `install.sh`.
- **Your own scripts.** Anything that greps `envelope.md` for D# lines misses shard laws. Call
  `python3 tests/lib/laws.py docs/cascade/envelope.md --declared --shards docs/cascade/laws` instead.
- **Measured (E1, 2,000 laws in 20 shards):** what a hop reads drops from ~444 KB (~111k tokens) to ~21 KB (the
  envelope and one shard); preserve's injected context from ~174 KB to ~4 KB; `laws.py` reads all 2,000 either way
  in under 0.1 s.


### B14. Retiring a law, families, and the laws report

Since t68, a law you no longer need is retired, not deleted — and a failing law can never be retired to make a gate
pass.

- **Retire with a signed line** under the law's heading (envelope or shard):
  `retired: 2027-03-01 — superseded by D19` or `retired: 2027-03-01 — removed — the wallet API was dropped`.
  The law stops being scored (`dsharp_strength.sh` prints `RETIRED   D7 … — <reason> (<date>)` and leaves it out of
  `DSHARP k/n`), stops being required in `/goal`, and an audit row for it reads `RETIRED (not scored)`. Its id stays
  taken; the block stays in the file and in git. The line is a D# change: sign it like any other.
- **A bad line keeps the law in force.** A date that does not parse, `superseded by` a law that is missing or itself
  has a `retired:` line (so a cycle is invalid both ways), or another shape → `WARNING … the law stays in force`.
  Retiring a law that others name in `superseded by` is refused until you re-point them.
- **Only GREEN laws leave force inside a hop.** While `CURRENT_HOP` is GENERATE or EXECUTE — at HEAD or in what you
  stage — a law may be retired or have its block deleted only if it is GREEN on HEAD's tree (its check passes, its
  break fails). A RED, THEATER or UNPROVEN law is refused, signature or `CASCADE_HUMAN=1` alike: fix it, or close the
  hop and retire it with no hop running. The merge gate checks the same thing from git (`bash tests/retirements.sh`),
  so `--no-verify` does not get around it.
- **Families.** Several laws may share one `check:` (one test class, distinct `break:` mutant switches). On the
  two-command path the shared check runs once per scoring run, before any break; each law's own break still runs.
  On the Gradle law harness (B10) each law keeps its own copy.
- **The report.** `bash tests/laws_report.sh [--years N]` lists laws worth a second look — `MISSING-PATH`,
  `DUPLICATE` (same check and break), `UNEXPLAINED` (no `reason:`), `STALE` (its `path:` file untouched for N years,
  default 3) — and families as `FAMILY` (information). It never edits or retires anything.

### B15. Gradle tuning you can sign, and the split nightly

Since 2.7.0 (t69) the pack tunes only the builds it builds itself — the loop's batched builds (B9) and the law build
(B10). A line run alone, a law's own `check:`/`break:` and your own builds are never changed, and
`BDD_GRADLE_TUNING=off` turns every pack-added setting off (the commands are then exactly 2.6's). Two settings are
faster but can change a test result, so each needs your signature inside the envelope's Locked decisions `<EDIT>`,
committed:

- **`- GRADLE_OFFLINE: on — locked <date> — reason: <why>`** adds `--offline` to batched and law builds. The risk: a
  `-SNAPSHOT` or `1.+` dependency is tested from the cached copy, not the one an online build would fetch. A build
  that misses a dependency offline is rerun online and the drop is remembered.
- **`- DSHARP_GRADLE_FORKS: on — locked <date> — reason: <why>`** runs each law's *check* copy with
  `maxParallelForks = max(yours, CPUs / 2)`. It helps only a law whose check selects several test classes. The risk:
  classes that fail when they share one JVM pass in separate forks, so such a law can read GREEN in a hop. The merge
  gate never uses the law build, so it still scores that law RED. The *mutant* copy never forks: a race there could
  fake its failure.

**The nightly, split by module.** `.github/workflows/nightly.yml` plans the laws into parts by Gradle module
(`tests/lib/nightly_plan.py`; `workflow_dispatch` takes `parts`, default 4), scores each part on its own runner
(`dsharp_strength.sh --part`), and joins them (`--join`). The join prints exactly what one run would print for those
verdicts, or `FATAL     join: …` with no score when a part is missing, a result is doubled or misplaced, or the parts
scored other laws or another plan. Laws listed in `DSHARP_SERIAL` stay in one part, in order. Laws are assumed
hermetic, as with `DSHARP_JOBS`; the nightly reports, and the merge gate — one run, one machine — decides. A product
gets the workflow with `install.sh --with-nightly`, which never overwrites a `nightly.yml` you already have.

### B16. A goal is one hop's definition of done

Since 2.8.0 (t77). `docs/cascade/goal.md` holds **this** hop's validators: the slice's ACs, the in-force laws' checks
(I13), and the gates every hop reruns. It is not where accepted slices keep their tests. Those belong to the project's
CI (a workflow job, the full suite) or, if they must hold forever, to a law. Goals that keep "previous slice" sections
grow without anyone deciding it: one downstream goal reached 59 validators and ~27 minutes per pass.

- **Start every EXECUTE hop with `bash tests/goal.sh reset`.** It writes the goal from `goal.template.md` with the
  hop's stage and slice and no validators, and says how many it removed. Then write this hop's validators. Never run
  it at an accept edge: the receipt that unlocks accept describes the goal as it was.
- **Mark standing gates** — lint, the repo's whole suite — with the shell comment `# standing` at the end of the line.
  The line runs unchanged; it is counted as standing, never as carried.
- **A goal for another slice is refused.** The last column-0 `GOAL_SLICE:` must be this hop's `CURRENT_SLICE` (absent
  or `<slice slug>` is not refused).
- **Carried lines are counted on every pass:** `goal: <n> of <m> validators were in earlier slices' goals (<slices>),
  <s> standing — bash tests/goal.sh carry-out moves the <n> to regress.md`. A line is carried when an earlier version
  of `goal.md` whose `GOAL_SLICE` names another slice held it (the last 200 versions, read in one `git log`). Lines are
  compared **exactly**, after collapsing whitespace; a reworded or folded line is not matched, so the count can only
  be too low. Matching by filters (reordered `--tests`, an added `-q`, old lines folded into one) was considered in
  t80 and not built: across dream-camera's 100 earlier goal versions it would have changed 0 of 63 lines, and it would
  let a reword push a goal over the cap.
- **Above the cap the loop is refused** before any validator runs. The cap is 10. To change it, sign
  `- GOAL_CARRY_MAX: <n>` in the envelope's Locked decisions EDIT block and commit it; a value only in the
  working copy, or on a `{{…}}` line, is no decision. A `# standing` marker added to a line that an earlier slice's goal
  held unmarked — while that goal marked other lines — still counts as carried; a goal written before the marker
  existed (no line marked) does not hold it against you.
- **History that cannot be read** (a shallow clone, no git): no notice and no cap, and the loop says
  `goal: history unreadable, carry cap not checked`. Use `fetch-depth: 0` in CI if you want the cap there.
- `bash tests/goal.sh show` prints the slice check and the counts without running anything.

### B17. The regression suite: accepted slices' tests, run where it counts

Since 3.0.0 (t78). When a slice is accepted its tests leave the hop loop and go to `docs/cascade/regress.md`, as
column-0 `REGRESS: <command>` lines under `### <slice>` headings. They run at the merge gate and in CI, not in every
later hop's loop.

- **How lines get there.** `bash tests/goal.sh reset` (start of every EXECUTE hop) carries the replaced goal out
  first: every line that is not a `# standing` gate or a law check, under its slice (`### unattributed` if the goal
  named none). It refuses an uncommitted goal, so what it replaces is in git. `bash tests/goal.sh carry-out` moves the
  current goal's carried lines mid-hop, plus any line the previous slice's goal had that is now nowhere.
- **`bash tests/regress.sh`** runs each line alone and prints `REGRESS k/n`; exit 0 iff k = n.
- **The merge gate** runs `regress.sh --gate`: the committed lines, plus every line the merge base had that the branch
  dropped — so a removal committed with `--no-verify` still runs — minus lines retired with
  `- REGRESS_RETIRED: <line> — <reason>` in the envelope's Locked decisions EDIT block (committed). An uncommitted
  suite or a shallow clone is refused. With no lines the gate's output is unchanged.
- **CI** (`control-line.yml`, job `regress`) runs `regress.sh --gate --ci` on every pull request with full history. A
  line ending in the shell comment `# gate-only` is skipped there and counted as skipped, never as passed; the merge
  gate runs it. Use it for commands the Linux runner cannot run (`xcodebuild`). Require the `control-line` checks in
  branch protection and the suite binds at Layer 0.
- **Removing or changing a line is yours.** The agent's Write/Edit asks you, and approving is the signature; a commit
  without a signature is BLOCKED and names the line; `bash tests/sign.sh` signs your own edit; deleting the file needs
  `CASCADE_HUMAN=1`. Adding a line, a heading or prose is free, and so is adding `# gate-only` to a new line — adding
  it to an existing line is a change, so it is yours.
- **Dropped lines are named.** The loop prints `goal: <d> validators of <slice>'s goal are in neither this goal,
  regress.md nor a law` for lines of the previous slice's goal that vanished without being carried. Never a refusal;
  `goal.sh carry-out` puts them in the suite. A line once committed to the suite is never "dropped".
- **The nightly** has a `regress` job; set its `runs-on` for platform-bound lines.
- **No second run inside the loop (t132).** When `tests/loop.sh` runs `bash tests/regress.sh # standing`, a
  `REGRESS:` line whose command already ran alone and passed earlier in the same loop pass is not run again: regress
  prints `SKIP  in goal  <line>` and adds `(<m> in goal, passed earlier in this loop)` to `REGRESS k/n`. A goal that
  runs `bash tests/mutants.sh` so runs the mutants once. `--gate` and `--ci` never skip, nor does a `--shard` run or a
  run outside a loop: the merge gate and CI still run every line.
- **Not guarded:** the test a line runs. A line can stay byte-identical while its test is gutted; that is product code,
  reviewed in the diff. A test that must never weaken belongs in a law.

### B18. A pass means a test ran

Since 3.0.0 (t79). A test runner can exit 0 having executed nothing: on Xcode 27 a misspelled `-only-testing:` class
does exactly that (its result bundle reports `totalTestCount 0`), and on Gradle a misspelled `--tests` filter does when
the build sets `failOnNoMatchingTests = false`, as does a run where every selected test is skipped. Wherever the pack
turns a test command into a verdict — the hop loop (alone and batched), the regression suite, a law's check — a
recognised runner that executed no test is a **FAIL** (`ran no tests`), and a law's check is **RED**.

- **Gradle** (`./gradlew` / `gradle` with a test task): the task's `build/test-results/<task>/` in its module, or in
  every project for a bare task name. A task that executed this run rewrites that directory; one that was up-to-date,
  cached or skipped rewrites nothing, and the line is `not inspected` — old results are no evidence either way. Each
  `--tests` filter must match at least one executed case (wide matching: a `@Nested` class or a display-named method
  counts under its class).
- **Xcode** (`xcodebuild test`): the command's `-resultBundlePath`, else the newest bundle since the run started under
  `-derivedDataPath`, else under the default DerivedData (not when laws run with `DSHARP_JOBS` > 1). Executed =
  total − skipped; each `-only-testing:` target must hold an executed test. Without a bundle, the log's
  `Executed n tests, with k tests skipped` or Swift Testing's `Test run with n tests`.
- **Anything else, or nothing readable:** PASS as before, counted `not inspected` — printed only when the goal (or
  suite) has a Gradle or Xcode line, so a goal of shell lines prints exactly what it did before.
- **Not changed:** commands are never rewritten; a red twin's verdict is unchanged; plain shell lines are exit-code
  verdicts, as before.

---

### B19. Effort recommendations (t93)

`bash tests/effort.sh --context FILE [--profile FILE]` is an offline, deterministic recommendation. It makes no
model calls and changes no host settings. Success, including unknown or unsupported compatibility, exits 0;
invalid input exits 2 with a bounded diagnostic on stderr and no decision on stdout. `--help` exits 0.
Python 3 and the installed pack are sufficient; no SDK, credentials or new dependency is needed.

Save this as `context.json`, then run `bash tests/effort.sh --context context.json` from the pack root
(or invoke the wrapper by absolute path from any directory):

```json
{"schema_version":1,"route":"feature","phase":"plan","complexity":"normal"}
```

The result recommends medium, with `compatibility: unknown`, `resolved_setting: null`, `transition: unknown`,
`warnings: ["profile:missing"]` and `application_status: not_applied`. Add `--profile profile.json` only after
selecting an exact provider, model and platform. The evaluator validates the claim's shape; it neither discovers
the host's model nor verifies provider support. A previous recommendation is not evidence of the setting the host
actually used: supply `current_setting` only from an observation of the host.

| Work and explicit evidence | Recommendation |
|---|---|
| Simple rename: code, simple complexity, known uncertainty, no risk/failure | low |
| Normal plan | medium |
| Billing plan: `risk_tags: ["billing"]` | high |
| Debugging with a failure fingerprint and evidence fingerprint | high; first observation asks to investigate |
| Vague "fix it": bug-fix, no failure evidence | medium, investigate |
| Same task, identical failure and evidence repeated | retain the quality floor/high-water target, investigate |
| Unknown complexity | medium by default; never infer low |

Spec and review default to medium. Complex work, high uncertainty or any risk tag floors the target at high.
Low requires explicit simple/known evidence; plan can also use low under those conditions. Prompt words alone
never become structured risk tags. On the same task, new failure evidence raises the previous target one step
(capped at high); another attempt or changed failure without new evidence asks for investigation. The target
never falls within a task. To start fresh, pass a different nonempty `task_id`. Persist returned `state` yourself
and supply it as `previous` at the next boundary; the pack writes no task history. It retains the last observed
failure fingerprints even on a call without a current failure.

#### Version 1 input schema

Each file is a UTF-8 JSON object of at most 64 KiB. Duplicate keys, nonfinite numbers, unknown fields/versions,
incorrect types and partial nested records are errors. Strings are case-sensitive; there is no coercion.
Only fields whose default is null accept null. Context fields:

| Field | Type, allowed values and default |
|---|---|
| `schema_version` | Required integer `1`; boolean/float versions rejected |
| `route` | Required: investigation, bug-fix, feature, refactor, verification, ambiguous |
| `hop` | NONE (default), GENERATE, EXECUTE |
| `stage` | Empty (default), 00 through 11, or 05b |
| `phase` | spec, plan, code, debug, review, verify, investigate, unknown (default) |
| `complexity` | simple, normal, complex, unknown (default) |
| `uncertainty` | known, unknown (default), high |
| `risk_tags` | Unique string array, default `[]`: auth, billing, credits, ownership, security, privacy, concurrency, destructive-data, irreversible-migration |
| `task_id` | String of at most 128 characters or null (default); empty means no identity |
| `previous` | Null (default) or exactly the four-field record below |
| `failure` | Null (default) or exactly the two-field record below |
| `current_setting`, `override` | Each a nonempty string of at most 64 characters or null (default) |

`previous` requires `task_id` (nonempty string, at most 128), `quality_target` (low/medium/high),
`failure_fingerprint` and `evidence_fingerprint`. Both fingerprints must be null or both must be nonempty strings
of at most 128 characters each. `failure` requires exactly `failure_fingerprint` and `evidence_fingerprint`, both
nonempty strings of at most 128 characters. Use opaque identifiers, never raw logs. Without task identity,
previous state is ignored and returned state is null; current failure evidence still affects the floor.

Explicit phase wins except `unknown`, which means no knowledge. Otherwise GENERATE resolves to spec;
EXECUTE stage 10/11 resolves to review; bug-fix resolves to debug, feature/refactor to code, verification to verify,
investigation to investigate, ambiguous to unknown. These values confer no cascade permission.

Profile fields are all required except `control_name`:

| Field | Type and allowed values |
|---|---|
| `schema_version` | Integer `1` |
| `provider`, `model`, `platform`, `source_url` | Nonempty strings, at most 2,048 characters each; source URL starts with `https://` |
| `verified_on` | Valid calendar date exactly YYYY-MM-DD; no automatic expiry is inferred |
| `supported_values` | Nonempty unique array of nonempty strings, each at most 64 characters |
| `mapping` | Exactly low, medium, high; each value is a supported string or null (unsupported) |
| `control` | reasoning.effort, output_config.effort, thinkingConfig.thinkingLevel, thinkingConfig.thinkingBudget, other |
| `control_name` | Required only for other, forbidden otherwise; nonempty string, at most 64 characters |
| `update_mode` | turn-update, request-setting, session-only, unknown |
| `cache_effect` | preserves-prefix, invalidates-prefix, unknown |

For example, this deliberately fictional profile shows the complete format, not a deployable model choice:

```json
{
  "schema_version": 1,
  "provider": "openai",
  "model": "EXACT_MODEL_ID_FROM_YOUR_HOST",
  "platform": "Responses API / exact mode",
  "source_url": "https://developers.openai.com/api/docs/guides/reasoning",
  "verified_on": "2026-11-04",
  "supported_values": ["low", "medium", "high"],
  "mapping": {"low": "low", "medium": "medium", "high": "high"},
  "control": "reasoning.effort",
  "update_mode": "unknown",
  "cache_effect": "unknown"
}
```

Select your actual model id and API/mode first, check its documentation, then replace every capability claim and
verification date. Never choose a fallback model by provider name. The following template variations illustrate
the other control shapes; values are examples to validate for your exact model, not shipped defaults:

| Template | Profile changes from the full example |
|---|---|
| Anthropic | provider anthropic; your exact model; platform Messages API / exact mode; control output_config.effort; supported low/medium/high mapped directly; source below |
| Gemini level | provider google; your exact model; platform Gemini API / exact version; control thinkingConfig.thinkingLevel; supported low/high; mapping low=low, medium=null, high=high; source below |
| Gemini budget | provider google; your exact model; platform Gemini API / exact version; control thinkingConfig.thinkingBudget; illustrative supported strings "1024"/"4096"/"8192", mapped respectively to low/medium/high; source below |

Keep `update_mode` and `cache_effect` unknown until established for the exact API/model/mode. Budget values in
this protocol are strings: a future host adapter must validate and convert them to native numeric API values.
There is no API request builder in this slice. Reference links reviewed 2026-11-04:
[OpenAI reasoning](https://developers.openai.com/api/docs/guides/reasoning),
[Anthropic effort](https://platform.claude.com/docs/en/build-with-claude/effort), and
[Gemini thinking](https://ai.google.dev/gemini-api/docs/thinking) (Gemini page could not be retrieved during this
implementation review; templates make no verified Gemini model or cache claim).

#### Output and transitions

Every decision has exactly these keys; JSON keys are sorted, reasons/warnings are sorted unique code arrays,
and output has one trailing newline. The complete policy and code vocabulary are in
[`05b-t93-adaptive-effort-routing.md`](docs/cascade/05b-t93-adaptive-effort-routing.md).

| Output field | Values / shape |
|---|---|
| `schema_version`, `route`, `phase` | 1, input route, resolved phase |
| `quality_target` | low, medium, high (internal policy levels, not cross-provider equivalences) |
| `reasons` | Codes for defaults, explicit evidence, escalation, retention or stall |
| `next_action` | continue or investigate |
| `resolved_setting` | Supported native string or null |
| `compatibility` | supported, unsupported, unknown |
| `transition` | unsupported, unknown, unchanged, next-session, turn-update, request-setting |
| `cache_effect` | unchanged, preserves-prefix, invalidates-prefix, unknown |
| `application_status` | Always not_applied |
| `warnings` | Codes for missing/unsupported profiles, unsupported overrides, below-target settings or unknown comparisons |
| `profile` | Null or exactly provider/model/platform/source_url/verified_on from the selected profile |
| `state` | Null or exactly the four keys accepted by previous, holding the current task/target and last observed failure |

A supported explicit override is preserved even below the quality target; the target stays visible and a warning
explains the shortfall. Unsupported overrides never silently substitute a value. Shared native values use their
highest reverse-mapped rank; native values absent from the mapping have unknown quality comparison.

Transition precedence is: unsupported target/override; missing profile; missing observed current setting;
unchanged setting; prefix invalidation or session-only (next-session); declared preserves-prefix plus turn-update
or request-setting; otherwise unknown. Unsupported wins even without current setting, and unchanged wins over
invalidation. No cache claim lowers the quality target. Cache output describes a supplied capability claim,
never a measured hit rate or GPU KV allocation.

The Claude prompt hook appends at most one 240-character `EFFORT recommend=… applied=unknown phase=… reason=…`
line after existing routing. It has no profile, risk, complexity or failure history, so its advice is conservative.
Whitespace prompts and idle questions/ambiguous prompts remain silent. `BDD_EFFORT=off` removes only this advice;
a missing or invalid helper emits a bounded unavailable notice and allows the prompt to continue. Other hosts
can invoke the same CLI; no host adapter or automatic setting application is included.

For manual QA, run the context above, add an explicit billing risk, then supply a verified profile and an observed
current setting; inspect target, warnings and transition while application_status stays not_applied. Repeat from
another cwd and compare bytes. Run `bash tests/ac/t93_adaptive_effort_routing.sh` for the frozen cases, hook/install
checks and red twins. Actual cost evaluation needs task success, latency, reasoning tokens, uncached input,
cache reads/writes and configured monetary rates. This offline slice collects none of those metrics and claims
no measured savings.

---

## §C — If you are the agent

The binding rules are in `AGENTS.md`; the hooks enforce them. This is the operating contract in one page.

**Read first, every hop:** `docs/cascade/hop-state.md` (hop, stage, slice, autopilot list), `docs/cascade/envelope.md` (laws, locks), `docs/cascade/goal.md`, `CONTROL-LINE.md`. Durable truth is git; chat is not.

**You may:** write specs and plans under `docs/cascade/` on a GENERATE hop; write product code, tests and `goal.md` on an EXECUTE hop; create the exact `tests/inv/` file a law names; run `bash tests/loop.sh`, `bash tests/barbar.sh`, `bash tests/audit.sh`, `bash tests/doctor.sh`, `bash tests/dsharp_strength.sh` and report their output verbatim; propose laws in `docs/cascade/proposals.md`; **propose** a hop edge, an `AUTOPILOT:` line, a law line, a READY verdict — by editing the file and letting the human approve the dialog.

**You may not:** type a score (`LOOP`, `BARBAR`, `DSHARP`, `AUDIT` are script output); flip the hop or sign anything yourself; set `CASCADE_HUMAN`; touch `cascade-human-ok` / `cascade-sign-pending`; change or delete an existing `tests/inv/*` file; add a test under an existing D# id; carve an exception into a law for a tier, flag, mode or currency; use `--no-verify`, push `main`, `gh pr merge`, or re-point `core.hooksPath`; start stage N+1 or merge.

**Every active hop ends with** the product's D# status and exactly one final line: `STITCH NEEDED: review spec+plan for stage N` or `STITCH NEEDED: accept execute for stage N, or send back`. Reprint I1–I18 only after a context-preservation event, as AGENTS.md specifies. Questions and status checks do not open a hop.

**Under autopilot, never ask and wait.** Resolve what is mechanical. If a decision is needed (scope, an ambiguous brief, a hypothesis that changes the build), state your recommended default and end with `AUTOPILOT HALT: decision needed — <question>`.

**Stage 10 on the list.** `AUTOPILOT: 05b a, 05b b, 10 audit` runs the audit too. Its GENERATE hop dispatches an
*independent* reviewer (a fresh subagent that did not write the code, briefed to be hostile to narrative) to find each
FR/NFR/D#'s artifact and test; its rows go into `docs/cascade/10-audit.md` unchanged and `tests/audit.sh` decides.
Its EXECUTE hop punches DIRTY rows — real fixes only, never by editing the row or deleting a test — up to three rounds,
then halts. **Stage 11 (READY) and merge can never be signed onto a list**: `autopilot.py` refuses them.

**Autopilot protocol** (`/barbar auto`): `python3 tests/lib/autopilot.py --status .` → `off` (stop: only a human signs the list) · `off-list <HOP> <stage> <slice>` (an open hop not on the list: its edges are the human's; since 3.1.0, t87) · `stale accepted: …; remaining: …` (the list's first entry was already accepted: propose emptying or re-signing the line, start nothing; t87) · `done` (write `AUTOPILOT HALT: list complete`, stop, and after the accept propose emptying the line) · `next <HOP> <stage> <slice>` → do that hop, then advance the envelope to exactly that edge (the hooks verify: the spec doc `docs/cascade/<stage>-<slice>.md` — that exact name, since 2.1.0 — before EXECUTE, `loop.sh` n/n before the next slice), repeat. **HALT** — last line `AUTOPILOT HALT: <reason>` — when a law is RED/THEATER/UNPROVEN and only a human can change it, an edge is blocked, or a slice contradicts a law. Never work around a block.

**When the human asks for a feature and no hop is running:** write a one-paragraph brief per slice into `docs/cascade/05b-briefs.md` (a head line `- <slug>:` and indented continuation lines, no line over 1800 characters); propose the edge in the envelope (`AUTOPILOT: 05b <slug>`, or `CURRENT_HOP: GENERATE` for one hop); the dialog is their signature; commit; proceed. If it's a question, just answer.

**When no BDD is installed in the repo** (plugin active): offer `bash $BDD_PLUGIN_ROOT/install.sh .`; their approval of that command is consent; commit `cascade: install`; then the flow above.

### B20. The goal cache: a goal line's PASS is reused while its key holds (t101)

`tests/loop.sh` keys each goal line it can and reuses a stored PASS for an unchanged key. A cached line prints
`PASS  <line>  (cached)` and counts in `k`; the `loop:` line adds `, C cached`. Entries live in `.cascade/goal-verdicts/`.

| Line | Key |
|---|---|
| Plain Gradle on one module: `./gradlew :core:test --tests …`, no `; \| & < > \` $ ( )` | the files of the module and of every module it depends on (t66's map), every build-logic file, every shared module (`AFFECTED_SHARED_MODULES`), every non-doc file no module holds |
| Named by a signed, committed `- LOOP_CACHE_PATHS: <path> [<path> …] :: <exact line>` inside `<EDIT>` in the envelope | the files under each path, and every non-doc file no module holds |
| Anything else (`./gradlew test`, a pipeline, an unsigned script) | none: it always runs |

Every key also holds: the line's text; files the line names; `local.properties` and `gradle.properties` (root and
modules, also when ignored), `~/.gradle/gradle.properties` and `~/.gradle/init.d/*`; the toolchain (`uname`, bash,
Python, `<gradle> --version`); the pack version and the loop's scorer files; t65's environment names plus
`ANDROID_HOME`, `ANDROID_SDK_ROOT`, `ANDROID_USER_HOME`, `GRADLE_USER_HOME` and every variable the line names. A line
equal to an in-force D# `check:` also holds that law's t65 key, and a signed `DSHARP_CACHE_SCOPE: tree` puts the whole
tree in every Gradle key.

- **Only PASS.** A FAIL is never stored. A pass during which the tree changed stores nothing
  (`cache: nothing stored (…)`). If the module map or a toolchain command fails: `cache: off (…)`, every line runs.
- **Never read by** the autopilot gate (the loop sees `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE`), `tests/barbar.sh merge`,
  `tests/audit.sh` or `tests/regress.sh`. The accept receipt keeps the whole-tree fingerprint.
- **Premise:** a line's verdict depends only on its key. A line that reads the network, the clock, a file outside the
  repo, or a git-ignored file the key does not name can pass from the cache when a fresh run would fail.
  `BDD_LOOP_CACHE=off bash tests/loop.sh` runs every line.

### B21. Doc parts and the briefs archive (t102)

Since 3.5.4 a hop reads ranges of the pipeline doc and `CONTROL-LINE.md`, not both files whole.

- **What a hop reads.** The manifest in `docs/cascade/product-e2e-gre-pipeline.md`, section `## Doc parts — what a hop
  reads (t102)`, names the parts for each hop class: an `ALL` row (I1–I18, the hard rules, command binding, preserve,
  add, the `/loop` and `/barbar` sections of `CONTROL-LINE.md`) and one row per class (the spec critic and divergence on
  GENERATE 05b, the switch review on a build EXECUTE, the output shape of each hop). The prompt hook prints
  `DOC PARTS THIS HOP: <path>:<start>-<end> <part>, …`; `bash tests/doc_parts.sh` prints the same for the current hop,
  or for `--hop <GENERATE|EXECUTE> --stage <stage>`.
- **Checks.** `bash tests/doc_parts.sh --check` fails when a part matches no line, two lines or an empty range, and when
  I1–I18 are not all in the INVARIANTS part. `--measure` prints each class's bytes against the five whole files
  `AGENTS.md` used to list, and fails above 50 %. The manifest is a budget, not a gate: nothing refuses a hop that
  reads more.
- **Editing the docs.** Rename a heading or a conductor label and update the manifest in the same commit; `--check`
  names the part that broke.
- **Upgraded product repos.** `install.sh` keeps an existing `AGENTS.md`. Change its read items 3 and 5 to: "Read the
  ranges the prompt hook lists (`DOC PARTS THIS HOP`, or `bash tests/doc_parts.sh`), not the whole file" and "Its parts
  are in the same list; the T1–Tn tables are evidence for the human and for `tests/lint.sh`." Until then the prompt hook
  still prints the ranges (Claude Code only).
- **Briefs archive.** `bash tests/briefs.sh archive` moves each closed brief, verbatim, from `docs/cascade/05b-briefs.md`
  to `docs/cascade/05b-briefs-archive.md`. Closed: `docs/cascade/05b-<slug>.md` exists and the slice is neither
  `CURRENT_SLICE` nor an `AUTOPILOT:` entry; or the brief has a line `  Absorbed by <slug>` and that slug has a spec. It
  refuses, and changes nothing, when either file has uncommitted changes or a slug is in both. `tests/goal.sh reset`
  runs it at every EXECUTE start; a refusal prints `goal: briefs archive skipped — …` and the reset goes on. New briefs
  still go into `05b-briefs.md`. `bash tests/briefs.sh find <slug>` prints where a brief is; the recall index,
  `[diverge]` and the `[bug-fix]` oracle gate read the live file, then the archive. `bash tests/briefs.sh lines` (t126)
  names each line of the live file longer than 1800 characters and exits 1; `tests/lint.sh` runs it.

### B22. Where a log line came from (t103)

Since 3.5.5 each new line of `.cascade/decisions.log` ends with `  src=<test|agent|human>`.

- **How it is set.** `sign_ok` and `human` lines are always `src=human`: a signature is never hidden. Every other line
  takes `BDD_LOG_SRC` when it is `test`, `agent` or `human`, else `agent`. Lines written before 3.5.5 have no field and
  read as `unknown`.
- **What is tagged `test`.** `tests/enforcement.sh` and `tests/regress.sh` export `BDD_LOG_SRC=test`; `tests/barbar.sh`
  runs its farm with it, but not its merge gate (`/barbar merge` and `/barbar auto` law verdicts stay real); `tests/loop.sh`
  runs each goal line with it. To tag one acceptance test you run by hand, prefix that command:
  `BDD_LOG_SRC=test bash tests/ac/t85_recall_index.sh`. Do not export it in a shell that starts the agent: every agent
  hook line would then be `src=test` and hidden.
- **What you see.** `decisions.py . --tail [n]`, the "Last decisions" block after a compact, the recall index's halt
  line and `tests/handover.sh` show real lines only, field stripped. `decisions.py . --tail-all [n]` shows every line as
  written.
- **Rotation.** Above 2 MB the log keeps its newest 2,000 lines, real lines first; test lines only fill what is left.
- **Not evidence.** Nothing authenticates the field, and no gate reads the log. It is a label for reports such as
  t104's pattern report.


### B23. Repeated mistakes across sessions (t104)

One session sees only its own part of `.cascade/decisions.log`, so a mistake that recurs in many sessions stays
hidden. `bash tests/patterns.sh [--since YYYY-MM-DD] [--min N]` counts each kind of problem over the whole log and the
git history, and prints the groups seen at least `N` times (default 3):

    PATTERN  stop_guard NOEDGE  seen 4 times in 3 hops
      reason: GENERATE Nb ended without its edge line
      evidence: .cascade/decisions.log:3586 hop 6497a63 2026-11-12T18:31:04Z  stop_guard  NOEDGE  GENERATE 05b …
    PATTERNS: 1 group(s) at --min 3 from 5 event(s); 60 test line(s) and 3553 line(s) with no src= not counted

- **What counts.** Log lines with `src=agent` or `src=human` (B22) whose verdict is not `PASS`, `CONTINUE`, `SIGNED`
  or `SIGN?`; and commits whose subject starts `send back` or `cascade: send back` (shown as `git SENDBACK`).
  `src=test` lines and lines written before 3.5.5 never count; the last line says how many were left out.
- **Groups.** Actor, verdict and reason. In the reason, quoted commands become `` `…` `` and numbers `N`, but a law id
  (`D3`) stays, so each law keeps its own group.
- **Hops.** A hop starts at a `docs/cascade/hop-state.md` commit that opens GENERATE or EXECUTE on a new (hop, stage,
  slice), by author time (a rebase does not move it); a `NONE` commit ends it. A commit that only signs an
  `AUTOPILOT:` line is not a hop (t106). `-` means no hop: before the first, or while none runs.
- **Evidence.** The three latest events of each group: a log line number or a commit hash, and the hop. Open them
  before you act; rotation above 2 MB moves line numbers.
- **What it is not.** It reads only: no file is written, no LLM is called, no gate reads it. It proposes nothing. You
  decide whether a pattern deserves a law, a brief, a doc change or nothing. Until t105 is built, part of the
  `stop_guard NOEDGE` count is the guard asking for an edge line on a plain answer, not an agent mistake.

### B24. Lessons: sign one, then see whether it worked (t106)

A pattern (B23) is a fact. A lesson is your answer to it: one line in `docs/cascade/lessons.md`, signed by you, that
`bash tests/patterns.sh` then measures.

    LESSON L1: stop_guard NOEDGE "GENERATE Nb ended" | scope: GENERATE | since: 2026-11-14 | do: End a GENERATE reply that wrote files with its edge line.

- **Draft.** `bash tests/patterns.sh --propose` prints a `PROPOSE  LESSON L<n>: …` line for each printed pattern that no
  lesson covers (`--min 1` or `--min 2` while there is little data). It writes nothing. Replace the `do: TODO …` text
  with one imperative sentence (at most 160 characters), choose the scope (`ANY`, `GENERATE`, `EXECUTE-BUILD`,
  `EXECUTE-DESIGN`, `EXECUTE-AUDIT`, `EXECUTE-PRR`), and ask the agent to add the line.
- **Signed.** `LESSON` lines are human-owned, like a law shard. The agent's edit opens the permission dialog, and your
  approval is the signature; pre-commit refuses an unsigned add, change or removal (`bash tests/sign.sh` or
  `CASCADE_HUMAN=1` from a terminal).
- **Cover.** A lesson covers the patterns with the same actor and verdict whose reason starts with the quoted prefix
  (a `"` in a reason reads as `'`).
- **Measured.** For each lesson the report prints the rate per hop of its scope, before and after its `since:` day:

      LESSON L1  stop_guard NOEDGE  before: 6 in 3 hops (2.00/hop)  after: 1 in 6 hops (0.17/hop)  SETTLED

  `NO MATCH`: no event in its scope (check the prefix and the scope). `SETTLED`: 5 or more hops after it, the latest 5
  quiet. `NOT WORKING`: 3 or more hops after it, and the rate did not fall. `WORKING`: it fell. `NEW`: too few hops,
  or no hop before it to compare with. A malformed line is reported with its line number and is not used.
- **Limits.** The rate is a correlation, not a proof; read the evidence lines. If a release rewords a hook message, a
  lesson keyed to the old text shows `SETTLED` or `NO MATCH`: re-key it. No LLM, no gate, no prompt cost: t107 puts
  matching, unsettled lessons into the prompt under a byte budget.
- **When a check ships.** Add `| check: <command>` to the lesson; B37 takes it out of the prompt and says when to
  delete it.

### B25. Lesson recall and the context budget (t107)

A signed lesson (B24) reaches the agent through the prompt hook, only on the hops it is for, and only while it is
still needed.

    LESSONS THIS HOP: L1 End a GENERATE reply that wrote files with its edge line.; L4 Run the D3 check before each commit.

- **Which lessons.** `bash tests/patterns.sh --recall <hop class>` prints the line the hook shows. A lesson shows when
  its scope is the hop's class or `ANY` and its mark is not `SETTLED` (it did its work) or `NO MATCH` (its key covers
  nothing). Order: events in the scope's latest 5 hops, then all its events, then the lowest id. At most 3 lessons, and
  at most 400 bytes with the newline (counted in UTF-8); a lesson that does not fit is skipped. No line when none
  shows, and none on an idle prompt.
- **Fail open.** If `tests/patterns.sh` is missing, fails, takes more than 5 s or prints anything else, the hook adds
  no line and the rest of the prompt context is unchanged.
- **The budget is a law.** D1 in `docs/cascade/laws/context.md`: the prompt hook must not add more than 400 bytes per
  prompt over release 3.5.6. Its check, `bash tests/inv/D1_context_budget.sh --grow 400`, builds 3.5.6 and this tree
  with one fixture and compares the prompt context for 6 hop classes × 4 kinds of prompt (24 rows); `BUDGET_PAD=1024`
  is its red twin. A slice that needs more room asks you to sign a new `--grow`; the law, its lines and its test file
  are yours. It needs full history (the 3.5.6 commit); a shallow clone exits 2.
- **Pack only.** The shard and its test stay in this repository: `install.sh` ships neither, and a new repository's
  envelope indexes no shard.
- **A lesson whose check shipped** (`COMPILED`, B37) is not recalled.

### B26. A question is not a hop (t105)

While a hop is open, a reply that changed nothing in the tree answered a question; it did no hop work, so the Stop
hook asks for no edge line and logs `stop_guard PASS` instead of `NOEDGE`.

- **The evidence is the tree, never the words.** When a human prompt arrives, the prompt hook writes a fingerprint to
  `<git dir>/cascade-tree-<session>`: HEAD, the index, the worktree diff, the size and modification time of every new
  file git does not ignore, and of every file under `.cascade/` except the hooks' own (`decisions.log`, `builders`,
  `manifest`). At the stop, the same fingerprint means an answer. A loop receipt is hop work.
- **No verdict is weaker.** The spec gate (`NOSPECGATE`), the accept evidence (`NOEVID`), the halt block
  (`NOHALTBLOCK`), the switch check and autopilot run first and do not change. A reply that wrote anything still gets
  the `NOEDGE` nudge.
- **Fallback.** No record for the session (a host that runs only the Stop hook), a git failure, or a fingerprint that
  takes more than 3 s: the hook judges as before t105. The prompt context does not change.
- **Not counted.** Files git ignores outside `.cascade/`, and writes inside a nested git repository.

### B27. Work in flight (t108)

The Stop hook never asks for an edge line that the edge's own check would refuse.

- **Work in flight.** On an EXECUTE loop stage (05b, 06–09), while a live process holds `<git dir>/cascade-loop.lock`
  (the lock `tests/loop.sh` takes; a dead or unreachable pid, or no pid after one minute, is no lock), a stop with no
  edge line passes and logs `stop_guard PASS … work in flight`. Only on Claude Code, where a finished background job
  starts the agent again; on Codex and plugin hosts the old verdict holds.
- **Unfinished step.** With no work in flight, the hook names the step still owed instead of the edge: a red spec gate
  on GENERATE 05b (finish the critique and the oracle), no loop receipt for this tree (run `bash tests/loop.sh`), or a
  red switch gate (do the Switch review). The nudge keeps the edge line for after the step and never says "Print it
  now". Its log verdict is `UNFINISHED`, counted by `tests/patterns.sh` under its own key.
- **No verdict is weaker.** Green gates, stage 10 (its audit is too slow for a stop), EXECUTE 01–04 and 11, and every
  other GENERATE stage get the old nudge and `NOEDGE`. The edge checks themselves do not change.

### B28. Oracle strength: mutants of this hop's change (t109)

The frozen oracle (t89) is the exam; `bash tests/mutants.sh` measures how strong it is, with the same verdicts for
every model.

- **What runs.** On EXECUTE 05b, a script (never an agent) makes mutants from the lines this hop added since the
  commit that opened it: a flipped comparison or boolean, a swapped `and`/`or` (`&&`/`||`), a dropped `not` (`!`), a
  deleted statement. Not mutated: `*.md`, `docs/`, the frozen oracle, docstrings, heredoc bodies, quotes and comments.
  The frozen manifest's `run:` lines judge each mutant; a failing or timed-out line kills it. It prints one `MUTANT`
  line per mutant and `MUTANTS k/n killed`.
- **In place.** Each mutant is one line written into the real working tree, so ignored build inputs and caches stay.
  The original is kept in `<git dir>/cascade-mutants-backup/` and written back after each run, on exit, on a signal,
  and at the next start if a run was killed. A lock (`<git dir>/cascade-mutants.lock`) stops a second run. Each write
  sets the file's mtime to the later of now and the old mtime + 2 s, so a build that compares mtimes never reuses the
  previous result. The judge gets the caller's environment without `GIT_DIR`/`GIT_WORK_TREE`. Do not edit files while
  it runs.
- **The binding.** Once a repository ships `tests/mutants.sh`, the GENERATE 05b gate needs the exact manifest line
  `run: bash tests/mutants.sh`, so the loop runs it and a survivor keeps `LOOP n/n` (and the accept edge) away.
- **A survivor.** Two answers: a stronger oracle (send the slice back to GENERATE; a test added on EXECUTE does not
  count), or a row `| <id> | equivalent <reason> |` in `docs/cascade/05b-<slug>-mutants.md` that the human signs.
  These rows are human-owned like LESSON lines: pre-commit and the agent hook refuse an unsigned change, and a row
  counts only when committed.
- **Signed settings.** Inside `<EDIT>` in `docs/cascade/envelope.md`, at HEAD and in the working tree alike:
  `- MUTANTS: off` (opt out; separate from `- ORACLE: off`), `- MUTANTS_MAX: <n>` (default 40: the lowest ids are
  judged and the count says `(the n lowest ids of N)`), `- MUTANTS_TIMEOUT: <s>` (default 600 per run line).
  Environment variables of these names are ignored.
- **Cost.** About (mutants + 1) × the oracle's time, on every loop pass.
### B29. Lesson escalation (t110)

A signed lesson (B24) is a line of prompt text, and an agent can ignore it. When its event keeps happening after the
lesson's day, a prompt line is not enough: the event needs a check (a hook rule or a test) that refuses it.
`bash tests/patterns.sh` says so, with the same answer for every model.

- **The mark.** A lesson is `ESCALATE` when it has 3 or more hops (of its scope) after its `since:` day and either 2
  or more events after that day, or, from 10 hops after, 1 or more events at a rate not below the rate before (with
  one or more hops before). The mark beside the rates (NOT WORKING, WORKING, NEW, SETTLED) does not change it.
- **The line.** `ESCALATE L<n>  <actor> <verdict>  after: <a> in <ha> hops  …` comes after the `LESSON` lines, in id
  order. No other line changes, and `--recall` (B25) does not change.
- **The draft.** `tests/patterns.sh --propose` adds one `BRIEF  - lesson-l<n>-check: [feature] …` line per ESCALATE
  lesson, then `BRIEFS: k`. It goes to stdout only. Paste the text after `BRIEF  ` into
  `docs/cascade/05b-briefs.md` to ask for that check, or drop it. Nothing is signed or built, and the lesson stays
  until you remove it.
- **The code.** The rule and the text are in `tests/lib/escalate.py`, so `bash tests/mutants.sh` (B28) can test them.
- **A COMPILED lesson** (its `check:` is committed, B37) never escalates and gets no draft: its check already ships.

### B30. Optional connected canvas review, evidence, editing & capture (t111–t116)

The interactive architecture canvas is an optional, loopback-only (`127.0.0.1`) review surface layered beside the
existing BDD flow. Turning it off or deleting `canvas/` never changes any BDD hook, gate, or law (`D1` prompt budget is
untouched).

- **Entry point.** Each subcommand emits JSON on stdout and exits nonzero on error (`serve --foreground` emits a startup JSON object and a final `{"status": "stopped"}` JSON object on `SIGTERM`). Start it the way you installed BDD (t118):
  - **Standalone:** `bdd canvas <subcommand>` after `bash <pack>/install-global.sh`. `bdd` finds the pack in `$BDD_PACK`, then `~/.config/bdd/pack`, then the bdd plugin's install path in `~/.claude/plugins/installed_plugins.json`; `bdd pack` prints the one it uses.
  - **Plugin:** `/canvas <subcommand>` (or `/bdd:canvas <subcommand>`) in Claude Code. Only you can start it — the agent cannot — and it refuses `approve`.
  - **Pack checkout:** `python3 -m canvas <subcommand>` from the root of the pack checkout. A user repository has no `canvas/`, so it does not work there.
- **Upgrading from 3.5.13 or earlier.** Run `bash <pack>/install-global.sh` once: the old `bdd` script cannot update itself. After that, `bdd upgrade` pulls the pack and reinstalls the script from it, and an unknown subcommand exits 2 with the same hint.
- **Doctor.** In a repository without `canvas/`, `tests/doctor.sh` says `optional companion absent from this repository — available at <pack>` when the plugin root, `bdd pack` or the plugin record has the companion. The line never counts toward `DOCTOR k/n`.
- **Verify a native host once.** `bdd canvas probe --host codex --live` or `bdd canvas probe --host claude-code --live` verifies host version, hooks, auth, and phase scope, writing `.cascade/canvas/probe-<host>.json`.
- **Connected review (bridge + server).** `bdd canvas start --host <codex|claude-code> --serve --open` launches the detached `BridgeOwner` (`.cascade/canvas/owner.sock`, mode `0600`) and the loopback HTTP/SSE server (`.cascade/canvas/server.json`, mode `0600`). Reconnect to an existing bridge session with `bdd canvas connect --host <host> --session <id> --serve`. Stop with `bdd canvas serve-stop` and `bdd canvas stop`.
- **Disconnected review (server only).** `bdd canvas serve --open` starts the loopback review UI without a live host bridge (`--foreground` stays attached and cleans up `server.json`/`server.pid` on `SIGTERM`).
- **Open the browser view (t119).** `serve` and `start --serve` print `"open": "bdd canvas open"` and no secret. Run `bdd canvas open` (plugin: `/canvas open`) at any time to open a signed-in view: it asks the running server for a new one-time URL (`POST /api/launch`, bearer token only; a request with an `Origin` header gets `403`) and starts `CANVAS_OPEN_CMD`, else `open` (macOS) or `xdg-open`. The URL works once and for 120 s (`CANVAS_LAUNCH_TTL_S` can only make that shorter), and each new URL cancels the one before it. Without a browser launcher, or over SSH with a port forward, `bdd canvas open --print` prints `{"url": …, "expires_in": 120}` instead (through `/canvas open --print` the URL also enters the agent transcript). With no server running, `open` says `no canvas server is running` and names `bdd canvas serve`.
- **Signed out, or a new URL in an open tab.** A page with no valid session says `Not signed in to this canvas. Run bdd canvas open in the repository terminal.` (plus the `/canvas open` hint for plugin users), shows `—` for each header field, and does not retry on its own. Paste the new `#launch=` URL into the open tab: it signs in again without a reload. `--open` also opens the view at start when the current slice already has a graph; otherwise it opens at the first agent publish.
- **The spec diagram during a hop (t120).** Start the canvas once with `bdd canvas serve --open` and leave it running. When a GENERATE or EXECUTE hop opens, the server reads the hop's spec (`docs/cascade/<stage>-<slice>.md`, polled at most once a second) and converts the first two Mermaid blocks of its `## Before vs after` section into the `before` and `after` views of a `spec_derived` graph; the browser opens on it at the first publish. Ask questions on it in the browser; sign every edge in the terminal as before. The banner says `Spec-derived diagram from the Before vs after section — not reviewed; human BDD signing still required` (`bdd_acceptance` stays `false`). A spec-derived graph never replaces a graph an agent or a human made (`agent_published`, `human_proposed`, `reconciled`, `unresolved_disagreement`); an agent `publish` or a browser edit replaces it. When the section changes after such a graph, the drawer says `spec changed after this graph`. The server publishes once for each distinct section text; an unchanged section makes no revision. Run the same conversion from the terminal with `bdd canvas publish --from-spec` (through the running server's `POST /api/spec-publish`, else in process): it prints `{"published": true, …, "status": "spec_derived"}` or `{"published": false, "reason": "unchanged"}`, and exits non-zero when it keeps another graph, when no hop is open, or when the section is missing or does not convert. The Mermaid subset: a `flowchart`/`graph` `TD` or `LR` header; nodes `ID`, `ID[text]`, `ID["text"]`, `ID(text)`, `ID{text}`, `ID{"text"}`; edges `-->`, `-->|text|`, `-- text -->` (direct) and `-.->` (async). Any other line is reported once as a `Checkpoint error: unsupported Mermaid at <path>:<line>` in the drawer, and nothing is published.
- **Thread messages.** Answers render inline code, `**bold**`, `*italic*`, fenced code blocks and line breaks, built as DOM nodes; raw HTML, links, lists and headings stay plain text.
- **Canonical artifacts & CLI helpers.** Canonical graphs and feedback threads live under `docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json` with atomic writes and live SHA-256 `document_hash` concurrency checks. Use `bdd canvas context`, `publish [--reconcile --edit-summary "..."]`, `feedback [--stage S --slice L --state ...]`, `acknowledge`, `reply`, and `ask` for scripted or offline handoffs.
- **Interactive browser graph editing & reconciliation.** The browser editor (`editor.js`) supports adding, moving (pointer drag or keyboard arrow keys), renaming, connecting (`direct`/`async`/`unspecified`), editing/deleting nodes and edges, and undo/redo persisted as new canonical revisions via `PUT /api/graph`. Human edits record `reconciliation.status: "human_proposed"` (`bdd_acceptance: false`), never auto-rewrite spec Mermaid blocks, preserve orphaned threads on anchor deletion, and invalidate prior whole-tree receipts until refreshed. Agents explicitly reconcile proposals via `bdd canvas publish --reconcile` (`reconciled`); publishing without `--reconcile` over a pending proposal surfaces `unresolved_disagreement`.
- **BDD evidence collection & freshness.** Run `bdd canvas evidence --collect scorecard [--slice <slug>] [--timeout <seconds>]` from the terminal to explicitly execute allowlisted `tests/scorecard.sh` (`shell=False`), persist bounded receipts under ignored `.cascade/canvas/evidence/`, and preserve original exit codes (`0` pass, `1` fail/timeout/error, `2` incomplete). Inspect read-only evidence via `bdd canvas evidence [--stage S --slice L]` or `GET /api/evidence` (strictly read-only — never executes scripts and mirrors machine-written `.cascade/loop-history` rows rather than agent prose).
- **Version-bound PNG capture & safe export/import.** Run `bdd canvas capture [--view before|after] [--revision N] [--hash H] [--timeout 15] [--no-wait] [--text-only]` to request a full-diagram PNG bound to the live graph revision and `document_hash` from a connected browser (`202 pending`, `<=4,096` px edge, strict PNG chunk validation forbidding text metadata chunks, `409` on mid-render mutation, `503 unavailable` when no browser is connected with zero fallback browser/agent launch). Record explicit visual-review findings after opening the PNG via `bdd canvas capture --inspect <capture_id> --host-image-tool <tool> --notes "<findings>"` (text-only hosts record `visual_inspection.status: "unavailable"`, and `bdd_acceptance` stays `false`). Export scrubbed review artifacts via `bdd canvas export --format <json|md|svg|png> [--output <path>] [--include-stderr]` or read-only `GET /api/export?format=<json|md|svg>` (stripping bearer tokens, session cookies, launch secrets, local absolute paths, active HTML/scripts, and default stderr), and round-trip JSON bundles safely via `bdd canvas import --file <bundle.json> --context <context.json>` (requiring `--context` optimistic concurrency, refusing active servers, neutralizing queued delivery statuses, and preserving node/edge IDs, `source_refs`, `acknowledgments`, and thread anchors/history).
- **Operator controls & recovery.** Use `bdd canvas status`, `pause`, `resume`, `reconcile`, `approve --request <id> --decision <accept|decline>`, and `cancel --message <id>`.
- **Security & governance boundary.** Loopback `127.0.0.1` only; strict `Host`/`Origin` + restrictive CSP + one-time `#launch=` cookie bootstrap; source inspection blocks `.env*`, `.git/`, `.ssh/`, `secrets/`, `credentials/`, keys, symlinks escaping the repo, and binary files; canvas actions never sign hop edges, laws, or approvals — those stay in the existing human-signed BDD flow (`docs/cascade/canvas-spec.md`).
- **Local state stays out of git (t117).** The canvas writes `.cascade/canvas/.gitignore` (`*`) when it first creates its state directory, so `server.json`, `bridge.db`, logs, probe and evidence records and captures stay out of `git status` and `git add -A` in every repository; canonical graphs and threads under `docs/cascade/canvas/` stay visible for you to commit.


### B31. Faster CI: regress shards, one audit run per test, no regress before READY (t121)

- **The `regress` job runs in 4 shards.** Each shard runs `bash tests/regress.sh --gate --ci --shard I/4`. The split
  is longest-first by `docs/cascade/regress-durations.tsv` (`<seconds><TAB><command>`; a line that it does not list
  counts as 60 s). A shard writes the receipt `.cascade/regress/shard-I-of-4.tsv`: `HEAD<TAB><commit>`, then
  `PASS`, `FAIL` or `SKIP`, a tab and the line. Run one shard on your machine with `bash tests/regress.sh --shard 2/4`.
- **The `regress-join` job checks the receipts.** It runs `bash tests/regress.sh --gate --ci --join DIR` and prints
  `REGRESS JOIN k/n`. It passes only when every suite line is in exactly one receipt, all receipts have one shard
  count and the current commit, no line is `FAIL`, and a `SKIP` is only on a `# gate-only` line. A shard that did not
  run, or a line that no shard ran, fails the join.
- **Check names.** The shard checks are `regress (1)` to `regress (4)`. The join job reports as `regress`, the check
  name that the single job had, so branch protection that requires `regress` still works. Require `regress`; the
  shard checks are optional. On a private repository GitHub bills each shard as its own job (each rounds up to a full
  minute and repeats the checkout and the Gradle download). To pay less, edit your copy of `control-line.yml`;
  `bdd check .` then reports the drift, as for any edit.
- **Nested reruns.** Each line that `regress.sh` runs sees `BDD_REGRESS_LINES`: every line that this run executes, in
  suite order (under `--ci`, not the `# gate-only` lines). A test that reruns another slice's test calls
  `bdd_nested_skip <name>` (`tests/lib/nested.sh`) and skips that rerun when `bash tests/ac/<name>.sh` is itself a
  line of the run.
- **The merge gate skips the suite before READY.** While stage 11 is not READY and human-signed, `tests/barbar.sh gate`
  does not run `regress.sh`, prints `RG SKIPPED  stage 11 is not READY and human-signed — the merge gate runs the
  regression suite once it is`, and the refusal ends with `(REGRESS skipped)`. With READY signed it runs the suite as
  before. The shards run it on every pull request.
- **`tests/audit.sh` runs each test once in a run.** A `test:` value made only of ` && `-joined script calls
  (`[NAME=value …] bash|sh|python3 <script> [args]`) runs each call once in an audit run and reuses only its PASS; a
  failed call runs again in the next row that names it. A value with `cd`, `export`, `.` or other shell words runs
  whole for each row, as before.
- **Downloads try again, and t101's dependencies are cached (t129).** Each Gradle download in the workflows runs
  `curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 --max-time 120` and still checks the
  pinned sha256, so a short fault at services.gradle.org (a 504, a cut connection) is tried again. Before the suite,
  each `regress` shard restores its own `actions/cache` of `~/.gradle/caches/modules-2` and runs
  `tests/stress/warm_t101.sh`. It gets the test dependencies of t101's fixture (JUnit from Maven Central) in up to 4
  attempts and prints `WARM retry k/4` with Gradle's `Could not` line after a failed attempt. Then an offline Gradle
  run must list both jars: `WARM OK`, or `WARM FAIL` with Gradle's last lines. A `WARM FAIL` fails the shard at that
  step, before the suite runs, so the cause shows in one place. When t101 is not a `REGRESS:` line, it prints
  `WARM SKIP`. When a shard fails or times out, the job uploads each line's log (`.cascade/regress/*.log`) and Gradle's
  daemon logs (`~/.gradle/daemon/*/daemon-*.out.log`, which keep Gradle's errors after t101 removes its fixture) as
  the artifact `regress-logs-<shard>`. Only downloads are tried again, never a check. A product does not get
  `tests/stress/`, so its `regress` job skips the cache and warm-up steps.

### B32. Autopilot send-back (t130)

There are two kinds of send-back. The human send-back does not change.

| | Human send-back | Autopilot send-back |
|---|---|---|
| Trigger | a human verdict at an accept edge, for any reason | only: `tests/loop.sh` fails, its only `FAIL` line is `bash tests/mutants.sh`, and that line's `log:` file has an open `FAIL  survivor <id>` |
| Who signs | the human, in the permission dialog | the signed `AUTOPILOT:` list, through `tests/lib/autopilot.py` `decide()` |
| Limit | none | `SENDBACK_AUTO_MAX` per slice per signed list (default 2), then `AUTOPILOT HALT` |
| Log line | `human SENDBACK "<stage> <slice> — <reason>"` | `autopilot SENDBACK_AUTO "<stage> <slice> — <survivor ids>"` |
| Commit subject | `cascade: send back …` | `cascade: autopilot send back <stage> <slice> — <survivor ids>` |
| The first build | rewound (I11) | reverted by the first commit of the re-EXECUTE (I11) |
| Report (`tests/patterns.sh`) | `git SENDBACK` | `git SENDBACK_AUTO` |

- **The edge.** `EXECUTE 05b X -> GENERATE 05b X`, on a signed list with X on it, also on the list's last entry.
  Stage 10 is never sent back. A survivor the human answered `equivalent` prints no `FAIL  survivor` line, so it is
  never a trigger and never named. Every other red line (an AC, a law, `LOOP REFUSED`, a mutants `FAIL` with no open
  survivor or no `log:` line) stays in EXECUTE.
- **The ids.** The pre-commit hook does not show `autopilot.py`'s stderr on an allowed edge. Write the after-state,
  run `python3 tests/lib/autopilot.py <before> docs/cascade/hop-state.md .`, and copy the ids from
  `autopilot: send-back <n>/<max> for 05b X — survivors <ids>` into the log line and the commit subject. Nothing
  checks the subject; the limit does not depend on it.
- **The limit.** `- SENDBACK_AUTO_MAX: <n>` inside `<EDIT>` in `docs/cascade/envelope.md`, the last such line, only
  where HEAD and the working tree agree. `0` turns the autopilot send-back off. The count is every same-slice
  `EXECUTE X -> GENERATE X` move in the hop-state history since the `AUTOPILOT:` line last changed: a rewind leaves no
  move, a checkout-and-commit leaves one, and a list signed again starts at 0.
- **The re-GENERATE** changes only the oracle side (the AC test, the spec's Acceptance Criteria,
  `bash tests/oracle.sh --write`) and adds a `## Send-back <n>` section: one row per survivor id and the check that
  kills it. The critique file stays; the next EXECUTE's mutants judge the new oracle.
- **The revert and the mutation base.** The first commit of the re-EXECUTE restores the slice's product paths to the
  commit that opened its first EXECUTE (`t<n> re-EXECUTE: revert the first build (I11)`). `bash tests/mutants.sh`
  mutates the lines since that commit (`affected.slice_base`), so a skipped revert is still judged; the manifest is
  still read at the commit that opened this hop.
- **Needs t131** (3.5.23): the gate's validators read the pre-edge hop, so the trigger fires through the real
  pre-commit.

### B33. A critic from another model family (t133)

A fresh critic (t57) clears the author's assumptions, not the model's: a critic of the builder's own model family shares
its blind spots. Every critique now names its critic on exactly one line above `## Brief`, written in the same commit
as the critic's rows:

    critic: codex/gpt-6.3-astra

**The requirement is yours to switch on.** Sign `- CRITIC_CROSS_MODEL: on` in the EDIT block of
`docs/cascade/envelope.md`. `on` at HEAD or in the working tree wins, so an unsigned edit can tighten the gate but never
turn a committed `on` off. A new block that an agent adds needs your signature too (§B39). When on, `bash tests/critique.sh` adds one counted check and fails with one of:

- `critic: <host>/<model> line is missing or malformed` — none, two or more, or no `/`.
- `critic: line is not in the rows commit` — added or changed after the rows were committed.
- `critic … has no model family` — the model is `unknown` or empty.
- `no builder with a model family is recorded for this hop` — run `bash tests/handover.sh --as <host>/<model>`.
- `critic family <f> is a builder's family` — the family is the model id in lower case up to its first `-`
  (`claude-opus-5-5` and `claude-sonnet-5-5` are both `claude`; `gpt-5-codex` is `gpt`).
- `builders cannot be read` — it never passes on an error.

Unsigned, it prints one `NOTE    critic: …; builders: …` line and adds no check, so `CRITIQUE k/n` is unchanged.
The builders are the hop's `.cascade/builders` lines (t90). **The critic does not record itself**: it is read-only and
never runs `handover.sh`; a critic that records itself fails the check (a false refusal, never a false pass).

Run the critic on another host, read-only, with the canonical critic brief (`docs/cascade/product-e2e-gre-pipeline.md`,
"Spec critic"):

    codex exec --sandbox read-only -o /tmp/critic.md "You are an independent critic. … Slice: <slug> …"

Then copy its `## Brief` and `## Spec` tables verbatim under the `critic:` line and commit before answering.
**Limit:** the `critic:` line is a claim, like `handover.sh --as`. The gate makes it explicit, committed before the
answers and checked against the builders; it cannot prove which model wrote the rows.

### B34. The scope gate (t134)

On an EXECUTE accept edge the Stop hook names the changed paths the plan's `## In scope this execute` does not list
(t84). That stays a notice unless you sign the gate. In an EDIT block of `docs/cascade/envelope.md`:

    - DRIFT_GATE: on
    - DRIFT_ALLOW: VERSION CHANGELOG.md README.md USAGE.md .claude-plugin/ .codex-plugin/

- **`DRIFT_GATE: on`** at HEAD or in the working tree turns it on (on wins: an unsigned edit can tighten it, never
  turn a committed `on` off).
- **`DRIFT_ALLOW`** is space-separated globs (`x/` a prefix, `*` a glob, else an exact path). It loosens the gate, so
  it counts only when HEAD and the working tree hold the same line.
- **The plan** is the spec as committed when this EXECUTE opened, never the working tree: editing the spec during the
  build cannot widen the scope. **The diff** runs from the slice's first build (`affected.slice_base`), so a signed
  hop-state commit inside the hop hides nothing. A bare listed name such as `VERSION` counts as a path, also one the
  slice deletes.
- **Never drift:** `goal.md`, `regress.md`, `hop-state.md`, `05b-briefs.md`, `05b-briefs-archive.md`, `.cascade/`.

When it refuses, the Stop hook sends the agent `DRIFT REFUSED: <n> changed path(s) the plan does not list: …` (and
does not continue autopilot), and the autopilot edge gate refuses with `scope gate: …`. A check that cannot run (no
hop-open commit, the spec not in it) refuses with `could not run`. The fixes: revert the path, send the slice back to
GENERATE to list it, or add it to `DRIFT_ALLOW`. Your own signed hop-state edge is not gated: the edge is yours.

### B35. Many red twins and a case count (t135)

One red twin proves a check can fail on one input. It does not prove the check catches the next tier a slice adds.
A law may now hold more than one `break:` line, one per bug its check must catch:

    ### D7 — balance MUST NOT go negative
    check:  bash tests/inv/D7_balance.sh
    break:  TIER=standard OVERDRAFT=1 bash tests/inv/D7_balance.sh
    break:  TIER=vip OVERDRAFT=1 bash tests/inv/D7_balance.sh
    cases:  1000

- **Every twin must fail.** `tests/dsharp_strength.sh` runs the twins in file order, after the check passes, each with
  stdin from `/dev/null`. The first one that passes stops the run: `THEATER   D7  <law>  — red twin 2 of 2 passed,
  validator cannot fail: <that twin>`. All fail: `GREEN     D7  <law>  (twins 2/2)`. A one-twin law prints what it
  printed before.
- **`cases: <n>`** says the check is a property test over `n` generated inputs. The verdict shows it:
  `(twins 2/2, cases 1000)`, or `(cases 1000)` for one twin. It must be a whole number above 0, else a `WARNING` and a
  metadata error. The pack reports the number; it never runs a generator and cannot see how many inputs the test
  really makes. `cases:` is human-owned, like `break:`.
- **Every reader sees every twin**: the verdict cache key, the goal-cache key, the nightly `--part`/`--join` hash, the
  law-to-file map, the retirement guard, and the pre-commit hook (a new `tests/inv/` file is the law's own when any of
  its twins names it). `laws.py --declared` still prints twin 1; `--twins` prints `id|k|twin` for every twin,
  `--cases` prints `id|n`, `--notes` the laws with one twin and no `cases:`. The Gradle harness proves one-twin laws
  only; a law with more twins is scored by its own commands.
- **The lint note.** `tests/lint.sh` prints `NOTE    <id>  <law> — one red twin and no cases:: one failing input
  (USAGE.md §B35)` for such a law. It never fails the lint.

Shapes of a property-test check (each prints its own count; `cases:` repeats it for the reader):

- pytest with hypothesis: `@settings(max_examples=1000) @given(st.integers())` on the test, check
  `python3 -m pytest tests/inv/test_D7.py -q`.
- jqwik on the JVM: `@Property(tries = 1000)`, check `./gradlew test --tests 'shop.BalanceProperties'`.
- bash: a loop over generated inputs, `for i in $(seq 1000); do ./bin/balance "$((RANDOM - 16384))" || exit 1; done`.

More twins prove the check catches more known bugs. A tier no one wrote a twin for is still the ceiling (AUDIT.md).

### B36. Strict paths (t136)

A signed AUTOPILOT list lets the agent take each listed slice's accept edge alone. Some paths should never go
through with no human on the edge. Name them in an EDIT block of `docs/cascade/envelope.md`:

    - STRICT_PATHS: .githooks/** .claude/hooks/** .github/workflows/** docs/cascade/laws/** tests/inv/**

Add your product's billing, auth and migration paths (`src/billing/` , `db/migrations/**`). The pack signs no line
for you.

- **The globs** are t134's: `x/` a prefix, `*` an `fnmatch` glob (it crosses `/`, so `.githooks/**` is every file
  under `.githooks/`), else an exact path. Many lines add up. A line with `{{` is a template and does not count.
- **HEAD and the working tree count together.** A strict path only adds a human edge, so an unsigned edit can add
  one and never remove a signed one.
- **The paths come from the diff**, never from the agent: `tests/lib/watchdog.py <root> --strict` reads, since the
  commit that opened the slice's EXECUTE chain, the working tree, the index and the untracked files (NUL-separated,
  renames at both paths), minus the edge machinery's files (hop-state, goal, regress, the briefs, `.cascade/`).
- **On an EXECUTE accept edge with a signed list**, a changed strict path stops the run. The Stop hook does not
  continue and tells you `AUTOPILOT HALT: strict path <path> — a human takes this edge` (logged `STRICT`); the edge
  gate refuses the agent's hop-state edit with `strict path <path> — a human takes this edge`. Every stage, 10 too.
- **A check that cannot judge** (no slice base, an unreadable HEAD or history, a failed diff) halts the same way:
  `strict paths could not be checked: <why>`.
- **What does not change:** no line; a manual hop (you are on its edge already); the send-back edge; GENERATE edges.

You take the halted edge yourself: read the diff of the strict path, then approve the next hop-state edit.

### B37. Retiring a lesson (t137)

A lesson (B24) is a prompt line. When its check ships (often from an ESCALATE draft, B29), the line has done its job,
and it still costs bytes on every hop of its scope (B25). Tell the pack which check replaced it.

- **The field.** Add ` | check: <command>` at the end of the lesson line, for example
  `… | do: End every reply … | check: bash tests/ac/t57_spec_gate.sh`. You sign it like any `LESSON` line. The
  `do:` sentence keeps its 160-character limit without it.
- **The path.** The first word of the command that is not `bash`, `sh`, `python3`, `python`, `env` or a flag. No
  such word, an absolute path or a `..` part: the line is malformed.
- **COMPILED.** When that path is a regular file at HEAD (not a link, not a directory, not only in the working
  tree), `bash tests/patterns.sh` shows `COMPILED` in place of the mark. `--recall` leaves the lesson out, and it
  never prints `ESCALATE` or a `BRIEF`. When it is not, the line keeps its mark and adds
  `check: <path> not in the tree`, and the lesson stays in recall. If git cannot answer, the lesson stays.
- **RETIRE.** `bash tests/patterns.sh --propose` prints, after `BRIEFS:`,
  `RETIRE L<n>  check: <path> since <day> (<hash>)  no event after it — a human may delete the line …` and then
  `RETIRES: k`. The start is the commit that signed the `check:` field (a later edit of the line does not move it).
  It needs a readable `.cascade/decisions.log`, 3 or more hops of the lesson's scope since that commit, and no event
  of the lesson in its scope since then. No evidence, no `RETIRE`.
- **What the script does not do.** It runs no check, it proves nothing about what the check refuses (your signature
  on `check:` is the claim), and it never edits `docs/cascade/lessons.md`: you delete the line.
- **The code.** The rules are in `tests/lib/escalate.py` (B29), so `bash tests/mutants.sh` can test them.

### B38. Laws on every PR (t138)

Before 3.5.31 no shipped CI job ran your laws on a pull request: the farm runs `tests/dsharp_strength.sh` only in the
merge gate, and the nightly run finds a RED law a day later. `control-line.yml` now has a job `laws`. It runs
`bash tests/pr_laws.sh --base <the PR's base>` (on a push to `main`, the previous tip).

- **Every law** (`PR LAWS full — <reason>`, then the `DSHARP` output) when the base is not a commit or not an
  ancestor of `HEAD`, when the diff changes `docs/cascade/envelope.md` or a file under `docs/cascade/laws/` (an
  untracked file counts), or when t66's selector (`tests/lib/affected.py --tsv`) gives the full set, fails, or gives
  no verdict.
- **No law** (`PR LAWS none — …`, exit 0) when no law guards a file the diff changes.
- **Some laws** (`PR LAWS <m> of <n> — <ids>`, their lines, `PR LAWS k/m`), scored by `dsharp_strength.sh --part`,
  the scorer the nightly parts use. A run that gives no verdict prints `PR LAWS FATAL` and fails.
- A RED, THEATER or UNPROVEN law fails the job. The script reads only: the verdict cache is off.

**Make it required.** In GitHub, add `laws` as a required status check in the branch protection rule for `main`. The
pack does not change GitHub settings; you set the rule.

**A green `laws` is not the merge bar.** It can only refuse a merge (S-AL3 as amended by t138). `/barbar merge` still
runs every law and every red twin, and the nightly run stays the full sweep.

### B39. Signed EDIT content (t139)

Before 3.5.32 the hooks kept every old EDIT block but let an agent add a new one. Readers take a later block as yours:
a new block in the envelope could turn `CRITIC_CROSS_MODEL` or `DRIFT_GATE` off, and a new `docs/cascade/11-prr.md`
with `Verdict: READY` in a block passed the merge gate's READY check.

**Signature files.** In these files, adding, changing, moving or deleting EDIT content needs your signature:

- `docs/cascade/envelope.md` and `docs/cascade/hop-state.md`
- `docs/cascade/laws/<name>.md` (not `laws/README.md`)
- `docs/cascade/10-audit.md` (REFINED rows), `docs/cascade/11-prr.md` (the stage 11 verdict)
- `docs/cascade/05b-<slice>-candidates.md` (the `[diverge]` pick)

`tests/lib/edit_tags.py` is the one definition. The pre-commit hook, `.claude/hooks/hop_guard.py` and `tests/sign.sh`
all read it. A rename, a deletion and a symlink in place of the file count as changes. Other documents keep the old
rule: old blocks stay, new ones are free.

**A placeholder is free.** An agent may still write a template: an EDIT block that is empty, or holds only `CHOSEN:`.
Anything else is content, `{{…}}` and `…` included (a `{{Verdict: READY}}` would read as READY). Prose outside every
block stays free.

**How you sign.** Approve the permission dialog (Claude Code), or run `bash tests/sign.sh` and commit (it also signs a
new, untracked signature file and a removed one), or commit with `CASCADE_HUMAN=1`. On Codex the patch is denied:
make the change yourself.

**Edges and installs.** An accepted autopilot edge frees only its `CURRENT_HOP`, `CURRENT_STAGE` and `CURRENT_SLICE`
lines; other EDIT content in that commit still needs you. The install commit (HEAD has no envelope and no hop state
yet) may add those two files with no key.

### B40. A law names its documents (t140)

A law's `path:` names the files it guards. The selector (t66), the PR check (t138) and the verdict cache (t65) read
it. Before 3.5.33 it held one file. A law that also read a document (the prompt hook reads
`docs/cascade/skill-binding.md`) could not name it, so a pull request that changed only that document printed
`PR LAWS none` while the law was RED.

**Several entries.** `path:` now takes a comma-separated list. Each entry is a file, or `file:symbol`:

    path:   .claude/hooks/seam.py, docs/cascade/skill-binding.md

- **Selection.** A change to any entry selects the law, a document included. A document that no law names still
  selects nothing.
- **Checks.** `tests/dsharp_strength.sh` warns for each missing file or symbol. `tests/laws_report.sh` names each
  missing entry (`MISSING-PATH`) and each stale one.
- **Cache.** The verdict cache hashes every entry, so a cached GREEN goes stale when a named document changes.
- **Name what the law reads.** The selector does not trace code. If your check reads a file, put that file in `path:`.
  A one-entry `path:` reads as before.

### B41. Reading a code at the edge (t141)

A hop edge names a rule by a short code. The code index tells you what each code means and where it is defined.

- **The families.** `D#` a law, `I#` an invariant, `T#` an enforcement test, `L#` a lesson, `§B#` a section of this
  manual, `S-…` a locked decision, and `AC#` and `C#` an acceptance criterion and a critic finding of the current slice.
- **Look one up.** `bash tests/codes.sh D1 I14 T80` prints one `CODE<TAB>meaning<TAB>path:line` line per code. An
  unknown code prints `UNKNOWN <code>` and the exit is 1.
- **At the edge.** The Stop hook's messages and the `LOOP REFUSED` lines stay as they are, and a `Codes:` footer
  follows them: one line per code, in order of first use, for example
  `  I1  One hop per reply. GENERATE or EXECUTE of one stage — docs/cascade/product-e2e-gre-pipeline.md:32`. In
  Claude Code the `path:line` opens the file at that line. The permission dialog gets one `Codes: I4 = …; I15 = …`
  sentence with the meanings only.
- **Two definitions.** An id that two files define (for example `S-SH1`) says `2 definitions; first: …` and names
  the first file.
- **Always current.** The index reads each meaning from the file that defines the code, each time. Change the source
  line and the next message shows the new meaning.
- **Checked.** `bash tests/codes.sh --check <file>` lists the codes in a file that do not resolve.
  `tests/lint.sh` fails when a hook or `tests/loop.sh` prints a pipeline code (`I#`, `T#`, `§B#`, `S-…`) that the
  index cannot resolve.
- **Never a verdict.** If the index cannot load, the message prints with no explanation; no gate changes.

### Law discovery (t142)

For each new GENERATE 05b design, pick an interaction that could break another feature.
Follow a retry, cancellation, permission change or similar event through the code. Compare
the result with the signed laws, including shards. Cite a real file and line in this repository.
On a new project cite the brief. A clear review can have zero proposals.

Add one level-two heading `## Law discovery` with one fenced JSON object to the slice spec.
Adapt this example to the actual files and slice.

````markdown
## Law discovery

```json
{
  "version": 1,
  "slice": "format-receipt",
  "phase": "design",
  "examined": ["src/receipt.py:12", "tests/test_receipt.py:8"],
  "laws": [],
  "interaction": "Printing after a retry reads the stored receipt twice.",
  "verdict": "clear",
  "reason": "Both reads use the same immutable record. The formatter performs no write.",
  "findings": []
}
```
````

Keep JSON within 16 KiB. Use unique keys, concrete values, and positive line numbers
in tracked regular UTF-8 files. Avoid absolute paths, parent segments and symlinks.

| Verdict | Evidence and action |
|---|---|
| clear | Explain why no uncovered risk remains. Leave findings empty. |
| covered | List the in-force IDs in laws, cite protection in examined and explain it in reason. Leave findings empty. |
| conflict | Cite the law and identify the conflicting step in interaction. Stop and consult the human. |
| proposed | Supply one or more findings. Advisory findings allow progress. Any critical finding blocks. |

Each finding has a unique subject. Example of an item in the findings array

```json
{
  "subject": "retry-debit",
  "severity": "critical",
  "property": "Each logical job incurs at most one debit.",
  "sequence": "A retry repeats a debit after a lost response.",
  "impact": "The user pays twice.",
  "evidence": ["ledger.py:23"],
  "check": "Race two requests and count ledger entries.",
  "twin": "Disable deduplication in an isolated fixture and expect two debits."
}
```

Use critical for reachable financial, access, irreversible data or comparable harm.
Use advisory for bounded recoverable impact. Check and twin are inert descriptions.
Resolve a critical risk by redesigning or by obtaining a signed covering law and
revising the review. Proposals never change laws or authorize exceptions.

Run `bash tests/discovery.sh review` for working-copy feedback. The Stop hook checks
that copy. Automatic advancement checks `review --head` against the committed design.
Git checks `review --edge` against the index before processing signatures. Stage referenced
files with the design and commit before advancing. Follow the field in the failure message.
Restore missing pack files through the installer and fetch complete history if the opening
cannot be established. A hop already open before installation keeps its previous rules.
A fresh opening including a send-back gets the new check. Cancellation remains available.

The author and independent critic must judge the actual behavior even on a pre-signed run.
Escalate disagreements to the human. A reader can check evidence locations and declared
conflicts but cannot prove a claim true or discover every omitted conflict.

### Law discovery decisions (t143)

Run `bash tests/discovery.sh pending` to project unresolved findings from committed `05b-*.md`
reviews and `docs/cascade/discovery-decisions.md`. Findings are grouped by normalized subject and
property, keeping every originating slice without auto-assigning a `D#` number. Advisory findings
allow `review` to pass while staying visible in `pending` until answered.

Record human decisions as append-only `DECISION: <json>` lines inside `<EDIT>...</EDIT>` blocks in
`docs/cascade/discovery-decisions.md` (separate from `docs/cascade/proposals.md`, which `/barbar init`
overwrites). Each record binds `version`, `id`, `group`, `digest` (64-hex SHA-256 of scope,
finding fields, evidence line+file hash, and applicable active laws), `scope`, `action`
(`link_law`, `redesign`, or `decline`), `law`, `reason`, `date`, and `supersedes` (`""` or an
earlier decision `id` to append a signed correction).

- `link_law` resolves a matching finding only when the linked law is active in the reviewed snapshot
  and passes its validator and red twins (GREEN, run against the reviewed snapshot for `--head`,
  `--edge`, and `pending`).
- `redesign` keeps the edge blocked and the finding pending until a revised review removes it or a
  later signed decision supersedes it.
- `decline` resolves only the exact matched candidate and cannot waive a `conflict` verdict, a
  signed law, or a failed test. Any material change (failure sequence, evidence content, severity,
  or applicable laws) changes the digest, reopens the finding with a `delta`, and blocks again.

Human ownership and append-only order-preserving subsequence checks are enforced across
`.claude/hooks/hop_guard.py`, `tests/sign.sh`, `.githooks/pre-commit` (`verify --staged`), and
`.github/workflows/control-line.yml` (`verify --base`).

### Planned impact mapping (t144)

Run `bash tests/discovery.sh impact --plan` (or `--head` / `--edge`) during `GENERATE 05b` to map
planned paths from `## In scope this execute` (`docs/cascade/plans/05b-<slug>.md` or
`docs/cascade/05b-<slug>.md`) against active laws and shards, Gradle module dependencies (via
`tests/lib/affected.py`, without modifying `affected.sh`), accepted vs draft prior specs, locked
decisions, signed discovery decisions, `docs/cascade/regress.md` commands, pending proposals, and
advisory text hints. No command extracted from a document or linked law is ever executed.

When a slice has a plan, its `## Law discovery` JSON must include `"impact": {"digest": "<64-hex>", "dispositions": {...}}`:

- Every `direct` and `dependency` row ID (`IMP-…`) requires `status` in `covered`, `finding`
  (naming a finding `subject`), or `unrelated` (disallowed for critical pending proposals), plus a
  concrete `reason`; law rows marked `covered` must cite that law ID in `laws`.
- Every `unknown` row ID (`UNK-…` — non-Gradle or failed/diverged module maps, unmapped non-doc
  paths, shallow history, or >100-row truncation) requires `status: "scope_reviewed"` and a concrete
  `reason`.
- Advisory `hint` rows (`HNT-…`) are optional and never block.

### Execution law discovery (t145)

Run `bash tests/discovery.sh impact --diff` (or `--head` / `--edge`) during `EXECUTE 05b` to
reconcile the actual implementation diff (from `affected.slice_base`) against the frozen plan and
design review at `affected.hop_open` (`plan_base`). `impact --diff` excludes only the separate
execution review file (`docs/cascade/05b-<slug>-execution-review.md`), generated edge receipts
(`goal.md`, `regress.md`, `hop-state.md`, `05b-briefs*.md`, `.cascade/`), pre-split hop-field-only
edits in `envelope.md`, and send-back `GENERATE` artifacts unchanged since `plan_base`. It prints
four cycle-free 64-hex digests (`design_digest`, `inputs_digest`, `diff_digest` hashing modes and
content, and `impact_digest`) plus rows for `planned-behavior`, `unexpected-write`, `path-deleted`,
`path-renamed` (tracing both old and new paths), newly reached `new-*` interactions (with
content-hashed regression and locked-decision keys so line shifts never churn digests), and
explicit `unknown` rows.

Author the separate `docs/cascade/05b-<slug>-execution-review.md` (explicitly listed in the slice
plan's `## In scope this execute` so `DRIFT_GATE` stays independent) with a single
`## Execution law discovery` JSON fence (`version: 1`, `phase: "execution"`) binding `base` and all
four digests, citing `examined` and `laws`, and answering every required row in `dispositions`:

- `planned-behavior` rows require `status` in `unchanged`, `covered`, `finding`, or `send_back`,
  plus a non-empty `evidence` list citing at least one changed hunk line in that planned file.
- `unknown` rows require `status: "scope_reviewed"`; other `direct`/`dependency` rows require
  `covered`, `finding`, `unrelated` (disallowed for critical `new-pending-*` rows), or `send_back`.
- Execution findings reuse `docs/cascade/discovery-decisions.md` (t143) and appear in
  `bash tests/discovery.sh pending`. `verdict: "conflict"`, `verdict: "send_back"`, any
  `status: "send_back"` disposition, unresolved `critical` findings, stale digests, or post-`plan_base`
  frozen spec/oracle edits block `bash tests/discovery.sh review-exec` across `.claude/hooks/stop_guard.py`,
  `tests/lib/autopilot.py`, and `.githooks/pre-commit` (`review-exec --edge`, before `CASCADE_HUMAN=1`).
- `EXECUTE 05b <slug> -> NONE` is always manual acceptance. Send-back (`EXECUTE 05b <slug> -> GENERATE 05b <slug>`)
  and cancellation (`GENERATE -> NONE`) stay unblocked; to abandon a blocked `EXECUTE` hop, send
  back (preserving execution review evidence), revert the build, and cancel `GENERATE -> NONE`.

### Validator runtime telemetry (t149)

`tests/loop.sh` and `tests/enforcement.sh` record best-effort, lock-protected per-check wall times
and outcomes to the bounded local gitignored file `.cascade/telemetry.tsv` (5,000-line whole-run
cap, never capturing command output or environment values). Run `bash tests/telemetry.sh`
(optionally `--root <dir>`, `--kind loop|enforcement|all`, or `--mode <mode>`) for a read-only
median-sorted report that separates `alone`, `cached`, `batched` (including failed batch fallbacks),
`enforcement`, and `setup` modes, links nested enforcement runs to their parent loop via
`parent_run_id`, and surfaces interrupted runs as `INCOMPLETE`. Telemetry is never a gate: an
unwritable `.cascade/` or missing helper leaves all verdicts, stdout, and exit codes unchanged.

### Dependency-aware test selection (t150)

`bash tests/select.sh` reads the current hop diff (reusing `tests/lib/affected.py`'s hop base and
read-only `tests/lib/discovery.py` interaction rows, or `--base SHA` / `--diff-range A..B` for
replays), traces each enforcement check (`T8`–`T96`) and `REGRESS:` line through the scripts,
helpers, and copied directories recorded in `tests/lib/select_deps.json`, and prints every item as
`selected`, `excluded`, or `unknown` with a typed reason (`changed-check`, `direct-dependency`,
`indirect-dependency`, `text-match`, `missing-record`, `unproven-scope`, `none`) and `path:line`
source.

The selector runs no checks, writes no files, and obeys Rule #1 ("unknown means full"): missing or
corrupt dependency records, shallow clones, unresolved dynamic targets, or unmapped non-doc changes
(`UNMAPPED`) fall back to `unknown`, which counts as selected in `SUMMARY`. `tests/affected.sh`
and `D1` prompt budget remain unchanged.

### Shadow validation and missed-failure detection (t151)

`bash tests/shadow.sh` measures T150 selection accuracy against full runs without altering any loop
or regression verdict:

- `bash tests/shadow.sh predict [--root DIR] [--run-id ID] [--source real|seeded]` saves T150's
  prediction before a run (commit, worktree fingerprint, full-closure `selector_version`, and
  change category) under gitignored `.cascade/shadow/` and refuses late or duplicate predictions.
- `bash tests/shadow.sh compare [--root DIR] --run-id ID [--results-run RID]` validates the
  pre-run prediction against T149 `.cascade/telemetry.tsv` rows (rejecting tree drift, backdated
  predictions, incomplete runs, skipped checks, missing results, or repeat comparisons while
  reconciling `regress.sh` `SKIP in goal` lines with the parent loop), recording hits, misses,
  T149 excluded wall time, and full-selection fraction in `.cascade/shadow/observations.jsonl`
  (miss-preserving 5000-line cap).
- `bash tests/shadow.sh promote [--root DIR]` copies valid observations idempotently into
  append-only committed `docs/cascade/shadow-evidence.jsonl` (enforced on commit by
  `.githooks/pre-commit` via `verify-committed --staged`) and reports any remaining unpromoted
  observations/misses.
- `bash tests/shadow.sh report [--root DIR] [--committed-only] [--source all|real|seeded] [--json]`
  aggregates per-category accuracy (`no evidence` on zero failures, never `100%`), distinct slices
  vs attempts, seeded vs real separation, median excluded time, `full_frac`, and open misses.
- A miss stays open until a human commits a signed `MISS_RESOLVED: miss=<id> cause=<cause> test=<path>`
  entry inside `docs/cascade/shadow-resolutions.md` (protected as a `SIGNATURE` file by
  `tests/lib/edit_tags.py` and read strictly from `HEAD`), and reopens automatically if the miss
  recurs at or after that commit. `tests/loop.sh` wires shadow hooks silently and fail-open only
  when `BDD_SHADOW != off` and the goal invokes `enforcement.sh` or `regress.sh`.

### Automatic escalation to full validation (t152)

`bash tests/val_escalate.sh` (`tests/lib/val_escalate.py:decide()`) is a single read-only,
advisory decision function returning `targeted` or `full` with every active reason across all
seven escalation conditions evaluated from `affected.slice_base`:

1. `shared-enforcement-changed` (`.githooks/`, `.claude/hooks/`, `tests/lib/`, core gate scripts)
2. `selector-changed` (T150/T151/T152 selector, dependency map, or escalation code)
3. `unproven-scope` (`unknown` item, `UNMAPPED` file, no hop base, shallow clone, selector timeout/error)
4. `law-ci-install-changed` (`docs/cascade/laws/`, `tests/inv/`, `envelope.md`, `regress.md`, `AGENTS.md`, `install.sh`, `.github/`)
5. `category-open-miss` (any unresolved miss in committed evidence or unpromoted local `.cascade/shadow/` for the diff's category)
6. `evidence-stale-or-absent` (missing, corrupt, stale `selector_version`, seeded-only, or green-only committed `HEAD` evidence)
7. `out-of-scope-failure` (a selected check failed outside the hop-open plan + diff scope or with unattributable failure paths)

Pass `--full` or set `BDD_FORCE_FULL=1` to force `full` (`forced-full`). No flag, environment
variable, `--base`, `CASCADE_HOPSTATE`, or uncommitted local file can narrow `full` to `targeted`,
and any crash, `SystemExit`, timeout, or corrupt evidence returns `full`. `--json` emits T153-ready
`selected_ids`, `excluded_ids`, `unknown_ids`, `selection_digest`, `evidence_digest`, `commit`, and
`worktree_fp` from the same evaluation.

### Offline recurring-risk discovery (t146)

`bash tests/discovery.sh history [--min N] [--json]` (default `--min 2`, backed by
`tests/lib/discovery_history.py`) produces a deterministic, offline, `HEAD`-only, read-only report
of recurring product risks across distinct completed slices:

- Counts distinct completed slices (preserving `--no-ff` branch history; retries and send-backs
  inside one slice count once and link as `sendback_refs`), ignoring open slices, local
  `.cascade/decisions.log`, and dirty/staged working-tree edits.
- Joins committed design/execution reviews, `docs/cascade/regress.md`, send-backs, and committed
  survivor/incident references (`05b-*-mutants.md`, `05b-*-switch-review.md`,
  `docs/cascade/shadow-evidence.jsonl`), keeping `docs/cascade/lessons.md` process lessons separate.
- Evaluates finding digests against both the committed review revision and `HEAD` (preventing
  unrelated later edits from falsely reopening declined findings), separates `ACTION`
  (`unresolved`/`reopened`) from `COVERED` and `DISMISSED`, and emits separate advisory `LEAD` rows
  (`shared-file`, `repeated-test-target`, `unpaired-state-transition` with explicit `state:`/`event:`
  labels or `unknown`, and `incompatible-decisions`).
- Flags shallow clones and committed reviews lacking completion history as `complete=false`. Executes
  no commands, writes no files, and adds no blocking gate.

### Nightly recurring-risk delivery and local review (t147)

`bash tests/discovery.sh nightly [--min N] [--out-dir DIR] [--summary FILE] [--as-of YYYY-MM-DD] [--max-summary-bytes N] [--path PREFIX] [--json]`
(backed by `tests/lib/discovery_nightly.py`) wraps T146's offline recurring-risk history into a
bounded, sanitized Markdown summary, full report artifacts (`report.json`, `report.md`, `summary.md`),
and structured usefulness metrics:

- **Four distinct statuses:** `ok` (`FINDINGS PRESENT`, exit 0), `empty` (`ZERO FINDINGS`, exit 0),
  `incomplete` (`INCOMPLETE HISTORY`, exit 0 — shallow clone or unobserved reviews), and `error`
  (`ERROR`, exit 1 — underlying history/registry failure, written as a sanitized error artifact without
  affecting the nightly law proof).
- **Metrics and recurrence:** reports `distinct_leads` (`total`, `properties`, `advisory_leads`),
  `reviewed_leads` (counting completed slices that cite a `lead:...` key in `reason` with substantive
  rationale, never drafts or bare key lists), `promotions` (preserving promoted properties even if they
  later recur), `declines`, `reopened` (including recurring promoted properties), `oldest_pending_age_days`,
  and `subsequent_recurrence` (`promoted` vs `declined` and `by_property`, preserving zero denominators
  as `unavailable`).
- **Safety and idempotency:** strips control/bidi characters, defangs external URIs, validates repo-relative
  references (`[omitted-unsafe-ref]` otherwise), escapes HTML/Markdown metacharacters, bounds summaries to
  `--max-summary-bytes` (default 16384), and updates `--summary` idempotently via
  `<!-- bdd-law-discovery:start -->` ... `<!-- bdd-law-discovery:end -->` markers.
- **Optional nightly job and offline installs:** `.github/workflows/nightly.yml` adds a separate read-only
  `discovery` job (`permissions: contents: read`, `fetch-depth: 0`, artifact `law-discovery-report`
  outside `join`'s `nightly-*` glob, shipped by `install.sh --with-nightly` while stripping `pack`).
  Installs without `--with-nightly` retain the full offline CLI and `tests/handover.sh` `GENERATE 05b`
  guidance without growing `.claude/hooks/seam.py` (D1 budget intact).

### Selective acceptance at slice edges (t153)

`bash tests/selective.sh` (`tests/lib/selective.py`) enables targeted slice-edge execution of
`tests/enforcement.sh` and `tests/regress.sh` inside `tests/loop.sh` **only when separately activated
by a human**. It **ships switched OFF** (`docs/cascade/selective-acceptance.md` is absent by default):
with no committed human signature, `tests/loop.sh` skips `selective.py` completely and stays
byte-identical to pre-T153 (3-token `.cascade/loop-receipt`, zero extra output).

- **Human activation:** commit a dedicated human-signed entry inside an `<EDIT>` block of
  `docs/cascade/selective-acceptance.md` while `CURRENT_HOP: NONE`:
  `SELECTIVE_ACCEPT: id=<ID> category=<cat> evidence_digest=<64-hex> expires=<YYYY-MM-DD>`
  (`docs/cascade/selective-acceptance.md` is a `SIGNATURE` file in `tests/lib/edit_tags.py`, blocked
  for agents by `.githooks/pre-commit`, `.claude/hooks/hop_guard.py`, Layer 0 CI
  `tests/selective.sh verify --base`, and local provenance verification in `selective.py evaluate`).
  Removing the signed line immediately restores full runs.
- **Targeted slice edge:** active only when the committed signature is valid, non-expired, matches
  committed `HEAD:docs/cascade/shadow-evidence.jsonl`'s `evidence_digest`, is not suspended, and T152's
  `val_escalate.decide()` returns `targeted`. Excluded checks print `NOT_RUN` (never `PASS`);
  slice acceptance tests, affected D# laws, frozen oracle, `mutants.sh`, and T145 `review-exec`
  always run in full; `.cascade/loop-receipt` records `mode=targeted`, `category`, `selection_digest`,
  and `signature`; `.cascade/selective-history.jsonl` tracks multi-slice exclusions before merge.
- **Merge, CI, and nightly stay full:** `tests/barbar.sh`, `.github/workflows/control-line.yml`, and
  `.github/workflows/nightly.yml` always run full and never accept a targeted receipt as full evidence.
  If an excluded enforcement or regression check fails at merge, `barbar.sh` refuses the merge,
  records a real T151 miss and `.cascade/selective-suspensions.jsonl` suspension, and restores full
  runs (run `bash tests/shadow.sh promote && git commit` for cross-clone durability) until a human
  resolves the miss (`docs/cascade/shadow-resolutions.md`) and signs a new activation.
