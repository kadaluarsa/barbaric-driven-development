# Barbaric Driven Development

[![control-line](https://github.com/kadaluarsa/barbaric-driven-development/actions/workflows/control-line.yml/badge.svg?branch=main)](https://github.com/kadaluarsa/barbaric-driven-development/actions/workflows/control-line.yml)
[![nightly](https://github.com/kadaluarsa/barbaric-driven-development/actions/workflows/nightly.yml/badge.svg?branch=main)](https://github.com/kadaluarsa/barbaric-driven-development/actions/workflows/nightly.yml)
[![release](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fkadaluarsa%2Fbarbaric-driven-development%2Fmain%2F.claude-plugin%2Fplugin.json&query=%24.version&label=release&color=blue)](CHANGELOG.md)
[![Claude Code plugin](https://img.shields.io/badge/Claude%20Code-plugin-D97757)](#barbaric-driven-development)
[![Codex CLI](https://img.shields.io/badge/Codex%20CLI-0.165.0-412991)](#barbaric-driven-development)
[![any agent](https://img.shields.io/badge/any%20agent-git%20hooks-F05032?logo=git&logoColor=white)](#what-you-get)
[![laws](https://img.shields.io/badge/laws-validator%20%2B%20red%20twin-success)](#what-you-get)
[![human signed](https://img.shields.io/badge/edges-human%20signed-orange)](#what-you-get)
[![license: MIT](https://img.shields.io/badge/license-MIT-yellow)](LICENSE)

**Your coding agent tells you that the work is done. BDD makes the agent prove it.**

BDD is a plugin for Claude Code and Codex. It also gives a plain git layer for all other agents.
It replaces "trust me, the tests pass" with tests that can fail, gates that a script calculates, and steps that a human signs.
A product that agents build stays correct when the model, the prompt or the team changes.

| Without BDD | With BDD |
|---|---|
| The agent says "done". You must trust the report. | A script calculates the score from the tree. The agent cannot type the score. |
| The agent can change the tests until they pass. | The acceptance tests are frozen before the build starts. The build must pass them. |
| A rule is text in a prompt. The agent can ignore it. | A rule is a law: a test that must pass and a twin that must fail. A weak law shows as `THEATER`. |
| The agent can change files that the plan does not list. | A signed scope gate refuses that change. Autopilot stops. |
| The agent can write its own approval. | Only the human can add or change a signature. Each layer checks this. |
| A pull request can break a rule, and you find it at the merge. | Each law that the change can break runs on the pull request. |
| Autopilot runs until something goes wrong. | Autopilot runs only while every law is green. Each halt tells you the cause and the fix. |
| If you turn off the agent hooks, nothing stops the agent. | CI, git hooks and agent hooks each enforce the rules. If one layer is off, the others stop the agent. |

```bash
claude plugin marketplace add kadaluarsa/barbaric-driven-development
claude plugin install bdd@bdd
```

For Codex CLI 0.165.0 (the tested compatibility target):

```bash
codex plugin marketplace add kadaluarsa/barbaric-driven-development
codex plugin add bdd@bdd
```

Then run `/hooks` in Codex, review and trust the BDD hook definitions, and open a trusted repository. Codex cannot display the BDD human-signature prompt from `PreToolUse`; edits to human-owned cascade state are blocked there. A human makes those edits outside agent tools and signs them with `bash tests/sign.sh` before committing.

Then open any repo and type what you want built. That's the install.

## What you get

- **Laws that can fail.** Declare a product law — *balance MUST NOT go negative* — with a validator *and* a red twin (a command that must fail). A law with no teeth is flagged `THEATER`; an unproven one blocks the loop. `DSHARP k/n` tells you the truth every time.
- **Gates that compute, not read.** Stage 10 is scored from the tree (`path:` exists, `test:` green); READY counts only when a human signed it; merge is `ALLOWED` or `REFUSED` by a script. The agent never types a score — and it cannot ask you to accept a hop it never ran the loop on: the accept edge needs a receipt naming that hop and fingerprinting that code, so a passing loop followed by more edits stops counting.
- **A second reviewer before the build.** Every feature spec reaches you with a critique from a fresh agent that did not write it — first "is this the right problem?", then up to 10 findings, each with evidence you can check yourself (a command to run, a line to read). The author answers every one; you also get a before/after diagram and a plain benefits-and-trade-offs table. The critic advises; `CRITIQUE k/n` only proves every finding was answered.
- **The exam stays fixed during the build.** Stage 05b GENERATE pins the acceptance tests and their commands. EXECUTE must pass that frozen oracle; changing the builder does not let it rewrite the exam.
- **A delivery card you can inspect.** `bash tests/scorecard.sh` checks oracle, loop receipt, review and drift against the tree. Builder provenance is recorded; a switched build needs a fresh independent review before acceptance.
- **Explainable effort advice.** The portable `tests/effort.sh` recommends effort from explicit phase, risk and task evidence, with capability and cache-transition guidance. The prompt hook adds conservative advice. It never applies host settings or claims measured savings.
- **Options before the design, when it matters.** Tag a brief `[diverge]` and you see several designs first — the boring one always among them — each with what it gives up and a test that would prove it wrong. You pick; your signature makes it final. The agent never chooses for you.
- **One click to sign in Claude Code.** Hop edges, laws, list changes: the agent proposes the exact edit, the permission dialog is your signature — Claude Code Remote and the web included. Codex and plain git clients use human edits signed with `bash tests/sign.sh`.
- **Autopilot with a bar.** Sign a slice list once, run `/barbar auto`, sleep. It advances only while every law is green, halts on stalled progress, and refuses stale or off-list starts. Every halt names the bottleneck and the command that clears it. `BDD_AUTOPILOT_MINUTES=90` bounds the night.
- **A record of the night.** Git records what succeeded. `.cascade/decisions.log` records denials, signatures and halts, and tags each line with where it came from, so test runs never pass for real events. After a context break, a bounded recall index points back to this slice's artifacts and evidence. The log and recall pointers never replace gates or committed truth.
- **Mistakes that become lessons, measured.** `bash tests/patterns.sh` finds the mistakes that repeat across sessions, with counts and evidence. You sign the ones worth a lesson (`LESSON L#` in `docs/cascade/lessons.md`); each one is measured per hop before and after its signature, so you see whether it worked instead of being told. The prompt hook recalls up to 3 lessons for the current hop class.
- **A context budget that is a law.** Each prompt gets the document line ranges this hop needs (`DOC PARTS THIS HOP`), not whole files, and closed briefs move to an archive. Law D1 caps what the prompt hook adds; growing past the cap is a red test, not a judgment call.
- **A question is not a hop.** The Stop hook tells an answer from hop work by the tree: a reply that changed nothing ends normally, with no edge line demanded over it.
- **Layers, not prompts.** CI › git hooks › agent hooks › rules. Turn the model off and the bar still holds.

## Feature reference

| Capability | Operator reference | Evidence |
|---|---|---|
| Workflow routing and portable shared skills | [`bdd-work`](skills/bdd-work/SKILL.md), [host integration](INTEGRATION.md#portable-bdd-work-skill) | T82, T83 |
| Progress watchdog and stale-list refusal | [Halts](USAGE.md#b5-when-the-agent-halts) | T84, T87 |
| Recall index after a context break | [Law shards and context](USAGE.md#b13-law-shards-laws-in-more-than-one-file) | T85 |
| Frozen acceptance oracle | [Oracle operation](USAGE.md#b5-when-the-agent-halts) | T89 |
| Builder provenance and independent switch audit | [Delivery tools](INTEGRATION.md#portable-delivery-tools) | T90 |
| Delivery scorecard and deterministic prompt routing | [Delivery tools](INTEGRATION.md#portable-delivery-tools) | T91 |
| Effort policy, profiles and cache-transition advice | [CLI and schema](USAGE.md#b19-effort-recommendations-t93) | T93 |
| Goal verdict cache | [Goal cache](USAGE.md#b20-the-goal-cache-a-goal-lines-pass-is-reused-while-its-key-holds-t101) | `tests/ac/t101_goal_verdict_cache.sh` |
| Doc parts and the briefs archive | [Doc parts](USAGE.md#b21-doc-parts-and-the-briefs-archive-t102) | `tests/ac/t102_doc_disclosure.sh` |
| Log line source tags | [Log source](USAGE.md#b22-where-a-log-line-came-from-t103) | `tests/ac/t103_log_source.sh` |
| Repeated-mistake report | [Patterns](USAGE.md#b23-repeated-mistakes-across-sessions-t104) | `tests/ac/t104_pattern_report.sh` |
| Signed, measured lessons | [Lessons](USAGE.md#b24-lessons-sign-one-then-see-whether-it-worked-t106) | `tests/ac/t106_lessons.sh` |
| Lesson recall and the context budget (law D1) | [Recall](USAGE.md#b25-lesson-recall-and-the-context-budget-t107) | `tests/ac/t107_lesson_recall.sh` |
| A question is not a hop | [Stop hook](USAGE.md#b26-a-question-is-not-a-hop-t105) | `tests/ac/t105_question_not_a_hop.sh` |
| Optional connected canvas review, evidence, editing & capture | [Canvas review](USAGE.md#b30-optional-connected-canvas-review-evidence-editing--capture-t111t116), [canvas spec](docs/cascade/canvas-spec.md) | `tests/ac/t111_canvas_session_bridge.sh`, `tests/ac/t112_canvas_review.sh`, `tests/ac/t113_canvas_hardening.sh`, `tests/ac/t114_canvas_evidence.sh`, `tests/ac/t115_canvas_editor.sh`, `tests/ac/t116_canvas_capture.sh`, `tests/ac/t117_canvas_state_ignore.sh`, `tests/ac/t118_canvas_entry_points.sh`, `tests/ac/t119_canvas_reentry.sh`, `tests/ac/t120_canvas_spec_publish.sh`, `tests/ac/t120_stage10_punch.sh` |

**Canvas entry points.** Standalone: `bdd canvas <subcommand>`. Plugin: `/canvas <subcommand>` in Claude Code. Pack
checkout: `python3 -m canvas <subcommand>`. Upgrading from 3.5.13 or earlier? Run `bash <pack>/install-global.sh` once —
the old `bdd` script cannot update itself; after that, `bdd upgrade` keeps it current
([Canvas review](USAGE.md#b30-optional-connected-canvas-review-evidence-editing--capture-t111t116)).

Each T# is mapped to its implementation and acceptance test in [`CONTROL-LINE.md`](CONTROL-LINE.md); later slices name
their acceptance test directly. Current release: **3.5.33**. Releases: t96 in 3.5.1, t99 in 3.5.2, t101 in 3.5.3, t102 in 3.5.4,
t103 in 3.5.5, t104 in 3.5.6, t106 in 3.5.7, t107 in 3.5.8, t105 in 3.5.9, t108 in 3.5.10, t109 in 3.5.11, t110 in 3.5.12, t111–t117 in 3.5.13, t118 in 3.5.14, t119 in 3.5.15, t120 in 3.5.16, t121 in 3.5.17, t125 in 3.5.18, t128 in 3.5.19, t126 in 3.5.20, t127 in 3.5.21, t129 in 3.5.22, t131 in 3.5.23, t130 in 3.5.24 and t132 in 3.5.25, t133 in 3.5.26, t134 in 3.5.27, t135 in 3.5.28, t136 in 3.5.29, t137 in 3.5.30, t138 in 3.5.31, t139 in 3.5.32, t140 in 3.5.33, all in [`CHANGELOG.md`](CHANGELOG.md).

## Measured, not asserted

| | |
|---|---|
| Fresh container, install from zero, every layer exercised | **22/22** |
| Real agent, headless, safeguards off except these, 7 conformance probes | **7/7** |
| Two features of rising difficulty + a trap that contradicts a law + audit + gate | **7/7** strict |
| Same, on autopilot with one `/barbar auto` | **4/4** |

The pack's own 18 invariants are mapped to the tests that hold them in [`CONTROL-LINE.md`](CONTROL-LINE.md) — including the two that nothing enforces yet, said out loud rather than papered over.

Eight earlier runs each found one thing — an installer that nested on upgrade, a law test rewritten to fit an API change, a "VIP exception" carved into *balance never negative* — and each became a test. Transcripts are in [`evals/`](evals/). The one failure the layers can't fully close is named in [`AUDIT.md`](AUDIT.md): a human still reads the diff at the edge.

## 30 seconds of use

The approval-dialog flow below is the Claude Code plugin experience. Codex CLI 0.165.0 loads the plugin hooks and skills after trust review, but Codex cannot show the BDD signature dialog; a human signs protected cascade edits outside agent tools. Codex does not provide BDD's `/barbar`, `/loop`, `/audit`, or `/doctor` commands.

For non-trivial work, invoke the optional `bdd-work` skill to choose a craft route—investigation,
bug fix, feature, refactor, or verification—and name its evidence. In Claude Code, `/bdd-work` is
the slash entry point. In Codex, ask the agent to use `$bdd-work`; in Cursor, select `/bdd-work`
from its Agent skill menu; in OpenCode, ask the agent to load `bdd-work` with its skill tool.
These host paths describe invocation, not verified runtime behavior. The skill selects craft steps only;
the signed BDD hop, accepted slice, laws, and human review edges still govern what may happen.

Native Agent Skills probe status (exact installed versions; [sanitized metadata](evals/probes/t83-native-skills.json)):

| Client | Version | Status |
|---|---|---|
| Codex CLI | 0.165.0 | supported |
| Cursor Agent CLI | 2026.10.22-27dcf5f | unverified |
| Gemini CLI | unavailable | unverified |
| OpenCode | 1.4.3 | unverified |
| Zed | unavailable | unverified |

Codex discovered the skill, returned an investigation with a relative source path, and its complete
tool stream showed only read commands with relative paths in a clean disposable repository. Cursor stopped at authentication;
OpenCode timed out and left its disposable tree dirty. Gemini CLI and Zed were unavailable.
Support is scoped to the exact probed client version; skill format availability alone does not
establish a read-only behavior guarantee.

In Claude Code, you describe the work and approve the hop and READY dialogs. Everything between them runs
unattended, and stops the moment a law it cannot satisfy gets in the way.

```
you:    add multi-currency balances; credit/debit take a currency code
agent:  drafts the brief, proposes the edge   → dialog: "HUMAN SIGNATURE NEEDED"
you:    approve
agent:  spec → build → LOOP n/n → next slice → … → AUTOPILOT HALT: list complete
you:    /audit, sign READY, /barbar merge → ALLOWED → open the PR

After a clone or an upgrade: `/doctor` (or `bdd doctor`) → `DOCTOR k/n`. It checks the layers, not just the files — `core.hooksPath` is git config and does not travel with a clone, so a repo can pass `bdd check` with a dead Layer 1.
```

Who does what:

```mermaid
flowchart TD
    A["<b>You</b><br/>describe the work<br/><i>“add multi-currency balances”</i>"] --> B["<b>BDD</b> writes a brief<br/>and proposes the hop edge"]
    B --> C{{"<b>You</b> approve the dialog<br/><i>this is your signature</i>"}}
    C --> D["<b>BDD</b> writes spec + plan<br/><i>no product code yet</i>"]
    D --> E["<b>BDD</b> builds one slice<br/>runs every law: check must pass,<br/>break must still fail"]
    E --> F{"LOOP n/n<br/>and every law green?"}
    F -- no --> G["<b>BDD</b> fixes it<br/>and runs again"]
    G --> E
    F -- yes --> H{"more slices<br/>on the signed list?"}
    H -- yes --> D
    H -- no --> I["<b>BDD</b> audits stage 10<br/>with a reviewer that did not<br/>write the code"]
    I --> J{"AUDIT n/n CLEAN?"}
    J -- no --> K["<b>BDD</b> punches the dirty rows<br/><i>max 3 rounds, then halts</i>"]
    K --> I
    J -- yes --> L{{"<b>You</b> sign READY<br/>and open the PR"}}

    E -.->|"a law is UNPROVEN, RED,<br/>or a decision is yours"| M["<b>AUTOPILOT HALT</b><br/>names the bottleneck, the exact<br/>command to clear it, and what is<br/>already safe to merge"]
    M -.-> N{{"<b>You</b> read the halt<br/>(and <code>.cascade/decisions.log</code>),<br/>clear it, then <code>/barbar auto</code>"}}
    N -.-> E

    style C fill:#fde68a,stroke:#b45309,color:#111
    style L fill:#fde68a,stroke:#b45309,color:#111
    style N fill:#fde68a,stroke:#b45309,color:#111
    style M fill:#fecaca,stroke:#b91c1c,color:#111
```

**Amber is you** — three touch points: approve the edge, clear a halt if one comes, sign READY.
Everything else is the pack, and none of it can sign on your behalf.

Don't know your laws yet? `/barbar init` scans the repo and proposes them — proposals in their own
file, never written into the envelope. You sign what you accept. Safe to re-run on another machine
or months later; it skips laws already in force.

**Cloned onto a second machine?** The laws, tests and hooks all come with the repo — but
`core.hooksPath` is git config, not a file, so a fresh clone has the hooks on disk and git not
calling them. Re-run the pack's `install.sh` (or `git config core.hooksPath .githooks`) to wire
Layer 1 back up. A session that starts in an unwired clone says so.

## Reading the codes

The agent, the hooks and the scripts all speak in short codes. A line like
`STITCH NEEDED: review spec+plan for stage 05b` decodes like this.

**Stages: the fixed steps every product goes through** ([`docs/cascade/product-e2e-cascade.md`](docs/cascade/product-e2e-cascade.md)):

| Stage | What happens |
|---|---|
| `00`–`04` | Intake, problem, users, PRD, UX: documents, no code |
| `05` | Technical design and spikes |
| **`05b`** | **Build: one slice of the real product per hop.** The "b" is there because it was added after 05 without renumbering. Most of a product's life is spent here. |
| `06`–`09` | Security, quality plan, observability, launch |
| `10` | Audit: what was actually built, proven from the repo, never from prose |
| `11` | Production readiness review: a human signs READY, then merge |

**A slice id** names one unit of 05b work: `t80-carry-matching` is slice 80. In this repo the number ties the slice
to its proof: enforcement check `T80` in [`CONTROL-LINE.md`](CONTROL-LINE.md) and `tests/ac/t80_carry_matching.sh`.
The words after the number say what the slice does.

**A hop is half a slice**, and [`docs/cascade/hop-state.md`](docs/cascade/hop-state.md) says which half you are on:

- `GENERATE`: write the spec and plan. No product code.
- `EXECUTE`: build exactly that plan.
- `NONE`: nothing is running.

So **`GENERATE 05b t80-carry-matching` means** "writing the spec for slice 80 of the build stage".

**What the scripts print:**

| You see | It means |
|---|---|
| `D1`, `D2`, … (a `D#`) | A law: something the product must never do, proven by a check that passes **and** a red twin that must fail. |
| `LOOP k/n` | This hop's tests: k of n passed. Only `n/n` unlocks the accept edge. |
| `REGRESS k/n` | Accepted slices' tests (`docs/cascade/regress.md`), run at the merge gate and in CI. |
| `STITCH NEEDED: …` | A hop edge. The agent stops; you approve or send it back. |
| `AUTOPILOT HALT: …` | The signed overnight list stopped. The halt names why and the one command that clears it. |
| `DSHARP k/n`, `AUDIT k/n`, `BARBAR k/n` | Law strength, the stage 10 audit, the eval farm. All are script output; the agent never types them. |
| `ORACLE k/n` | k of n oracle pin checks passed; this does not execute acceptance tests. |
| `SWITCH ok` / `SWITCH red` | A switched build has a current, committed, answered review, or the named review requirement is missing. |
| `SCORECARD pass` / `fail` / `incomplete` | Delivery evidence is proven, failed, or unavailable. `--full` also runs regressions. |
| `ROUTE …` / `STEPS …` | Deterministic workflow advice; it grants no hop authority. |
| `EFFORT recommend=… applied=unknown …` | An effort recommendation; the hook has not applied a host setting. |
| `DOC PARTS THIS HOP` / `LESSONS THIS HOP` | The prompt hook's pointers: the doc line ranges to read, and up to 3 signed lessons for this hop class. |
| `LESSON L#` | A human-signed lesson in `docs/cascade/lessons.md`, measured per hop before and after its `since:` date. |
| `WATCHDOG: …` / `scope: …` | Stalled progress under autopilot, or changed paths outside the plan. Scope drift is logged as DRIFT; it is a notice, not a verdict. |

## Who it's for

Teams shipping with coding agents who've been burned by a "done" that wasn't. Anything money, tenancy, safety or data loss makes unforgiving. Products meant to outlive the model that builds them.

Not for a weekend prototype — the hop edge is a cost you pay on purpose.

## Works with

Claude Code gets the full plugin surface. Codex CLI 0.165.0 gets the lifecycle hooks and skills after its hook definitions are reviewed and trusted; human-owned edits are denied for manual human signing. Cursor, Copilot, Gemini, Aider, Windsurf, Zed and humans get the git hooks, CI and rules — the parts that don't need an agent's cooperation. Pairs with [Superpowers](https://github.com/obra/superpowers) for craft; BDD is the constitution, Superpowers is the toolkit.

## Read next

- [`USAGE.md`](USAGE.md) — the operator's manual: what you type, what you check, what `BLOCKED` means
- [`INTEGRATION.md`](INTEGRATION.md) — layers, per-agent matrix, conformance probes
- [`CONTROL-LINE.md`](CONTROL-LINE.md) — I1–I18 and their evidence: T1–T7 plus enforcement T8–T96
- [`AUDIT.md`](AUDIT.md) — the honest audit, including where the ceiling is

MIT. Built by running it on itself until it stopped lying.
