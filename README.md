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


## Install

```bash
claude plugin marketplace add kadaluarsa/barbaric-driven-development
claude plugin install bdd@bdd
```

Codex CLI 0.165.0: `codex plugin marketplace add kadaluarsa/barbaric-driven-development`, then `codex plugin add bdd@bdd`.
Trust the hooks with `/hooks`. Codex cannot show the signature dialog, so a human signs with `bash tests/sign.sh`.

## How you use it

```
you:    add multi-currency balances; credit/debit take a currency code
agent:  drafts the brief, proposes the edge   → dialog: "HUMAN SIGNATURE NEEDED"
you:    approve
agent:  spec → build → LOOP n/n → next slice → … → AUTOPILOT HALT: list complete
you:    /audit, sign READY, /barbar merge → ALLOWED → open the PR
```

You approve the edges and sign READY. The agent does the work between them and stops when a law blocks it.
No laws yet? `/barbar init` proposes laws for you to sign.

## What you get

- **Laws that can fail.** Each law has a check that must pass and a red twin that must fail.
- **Frozen acceptance tests.** The builder cannot change the tests that judge it.
- **A second reviewer.** An agent that did not write the spec reviews it before the build.
- **Scores from scripts.** The agent cannot type `LOOP`, `AUDIT` or `DSHARP` results.
- **Signatures only from you.** One click in the Claude Code dialog. The agent cannot sign.
- **Autopilot with limits.** It runs a signed list only while every law is green.
- **Laws on each pull request.** CI runs each law that the change can break.
- **Measured lessons.** Repeated mistakes become signed lessons, measured before and after.

## Reading the codes

- **Stages** `00`–`11` are the fixed steps of a product ([stage index](docs/cascade/product-e2e-cascade.md)).
  **`05b`** is the build stage: one slice of the product per hop. The "b" shows that it was added after `05`.
- **A slice id** names one unit of work: `t80-carry-matching` is slice 80, with check `T80` in
  [`CONTROL-LINE.md`](CONTROL-LINE.md).
- **A hop** is half of a slice ([`hop-state.md`](docs/cascade/hop-state.md)): `GENERATE` writes the spec,
  `EXECUTE` builds it. Thus `GENERATE 05b t80-carry-matching` means "write the spec for slice 80".
- `D#` is a law. `LOOP k/n` is this hop's tests. `REGRESS k/n` is the accepted slices' tests.
  `STITCH NEEDED` is a hop edge for you. `AUTOPILOT HALT` names why the list stopped and the fix.

All other codes: [`USAGE.md` §B7](USAGE.md#b7-messages-and-scores). Look up any code with `bash tests/codes.sh <code>` (§B41).

## Who it is for

Teams that ship with coding agents, for products where money, safety or data loss make errors expensive.
It is not for a weekend prototype.

## Works with

Claude Code (full plugin), Codex CLI 0.165.0 (hooks and skills), and any agent or human through git hooks and CI.
Native Agent Skills probe results ([metadata](evals/probes/t83-native-skills.json)):

| Client | Version | Status |
|---|---|---|
| Codex CLI | 0.165.0 | supported |
| Cursor Agent CLI | 2026.10.22-27dcf5f | unverified |
| Gemini CLI | unavailable | unverified |
| OpenCode | 1.4.3 | unverified |
| Zed | unavailable | unverified |

## Read next

[`USAGE.md`](USAGE.md) (operator manual; codes in §B7) · [`INTEGRATION.md`](INTEGRATION.md) ·
[`CONTROL-LINE.md`](CONTROL-LINE.md) (I1–I18, T1–T7 and enforcement T8–T96) · [`AUDIT.md`](AUDIT.md) · [MIT license](LICENSE)

## Reference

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

**Canvas entry points.** `bdd canvas <subcommand>`, `/canvas <subcommand>` in Claude Code, or
`python3 -m canvas <subcommand>`. From 3.5.13 or earlier, run `bash <pack>/install-global.sh` one time.

Each T# is mapped to its implementation and acceptance test in [`CONTROL-LINE.md`](CONTROL-LINE.md); later slices name
their acceptance test directly. Current release: **3.5.34**. Releases: t96 in 3.5.1, t99 in 3.5.2, t101 in 3.5.3, t102 in 3.5.4,
t103 in 3.5.5, t104 in 3.5.6, t106 in 3.5.7, t107 in 3.5.8, t105 in 3.5.9, t108 in 3.5.10, t109 in 3.5.11, t110 in 3.5.12, t111–t117 in 3.5.13, t118 in 3.5.14, t119 in 3.5.15, t120 in 3.5.16, t121 in 3.5.17, t125 in 3.5.18, t128 in 3.5.19, t126 in 3.5.20, t127 in 3.5.21, t129 in 3.5.22, t131 in 3.5.23, t130 in 3.5.24 and t132 in 3.5.25, t133 in 3.5.26, t134 in 3.5.27, t135 in 3.5.28, t136 in 3.5.29, t137 in 3.5.30, t138 in 3.5.31, t139 in 3.5.32, t140 in 3.5.33, t141 in 3.5.34, all in [`CHANGELOG.md`](CHANGELOG.md).
