# 05b — `t133-cross-model-critic`: the spec critic is not the builder's model family

Stage 05b, slice `t133-cross-model-critic`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t133). Release 3.5.26.
Source: an external review of the pack (2026-12-19), claim 4.

## Summary

On GENERATE 05b, a fresh subagent reviews the spec before the human does (t57). That subagent is the same model as
the author. A fresh context removes the author's assumptions. It does not remove the model's blind spots. The t57
spec names this risk itself. This slice lets the human require a critic from a different model family. The critique
file names its critic on one line, and `tests/critique.sh` compares that line with the builders of this GENERATE hop.
The check is on only when the human signs one line in the envelope. An install that does not sign it gets a notice,
never a new refusal.

| Fact | Evidence |
|---|---|
| The t57 spec names the risk | `docs/cascade/05b-t57-spec-critic.md:77` ("the critic shares the model's blind spots") |
| Critique files name no model | `docs/cascade/05b-t132-regress-dup-mutants-critique.md:3` ("fresh read-only subagent") |
| The critique gate checks shape, answers and provenance, never the critic | `tests/lib/critique.py:1-11`, `:60-150` |
| The provenance helper finds the commit that added the critique | `tests/lib/critique.py:131` (`adding_commit`) |
| The builders of this hop are on record, per host/model | `tests/lib/builders.py:96-136` (`hop_lines`, `builders`), `.cascade/builders` |
| A host with no Stop hook records itself with `handover.sh --as` | `tests/handover.sh:3-13` |
| The switch review runs only when the builder changes | `tests/switch.sh:2-5` |
| Signed settings are read inside `<EDIT>`, where HEAD and the working tree agree | `tests/lib/mutants.py:53-70`, `tests/lib/autopilot.py:87-104` |
| A second model family is on this machine | `codex` on PATH (`which codex`, 2026-12-19) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The check is on only with a signed `- CRITIC_CROSS_MODEL: on` inside `<EDIT>` in `docs/cascade/envelope.md`, read the same way as `MUTANTS_MAX`: the last such line, only where HEAD and the working tree agree, never from the environment. | I18: an install gets no new refusal it did not sign. A one-model install does not need a waiver line; it does not sign the setting. The brief asked for a waiver; an opt-in is the same rule with one line fewer and no default refusal. |
| 2 | The critique names its critic on one line before `## Brief`: `critic: <host>/<model>`. The first such line counts. | One fixed place. The author and the human can read it at the top of the file. |
| 3 | When the check is on, the `critic:` line must be in the commit that added the critique, with the same text as now. | The critic's rows are already provenance-checked this way (`critique.py:131-142`). A critic line added after the author saw the rows proves nothing. |
| 4 | The model family is the model id in lower case, up to its first `-`. `claude-opus-5-5` is `claude`; `gpt-5-codex` is `gpt`; `o3` is `o3`. A model of `unknown` or an empty model has no family. | A script can apply it without a table. Two models of one family (Opus and Sonnet) share training and fail together: that is the risk the brief names. The rule can call two families of one vendor different (`gpt`, `o3`); the Evidence limits say so. |
| 5 | When the check is on, it fails when: the `critic:` line is missing or malformed; the critic has no family; this hop has no recorded builder; or the critic's family is the family of any builder of this hop. | Each case is a critic the gate cannot show to be of another family. "No builder" fails because there is nothing to compare: the fix is `bash tests/handover.sh --as <host>/<model>`. |
| 6 | The builders are `tests/lib/builders.py` `builders(root)` for this hop: every distinct `host/model` recorded in `.cascade/builders` since the hop-open commit, `unknown` folded as t90 does. A builder of model `unknown` (no fold) is ignored when another builder is known, and fails the check when it is the only one. | The same list that `handover.sh` prints and the switch gate reads (t90). One source of truth. |
| 7 | When the check is on and passes, it is one counted line: `PASS    critic <host>/<model> (<family>) is not a builder's family (<builders>)`. When the check is off, the gate prints one line that is not counted: `NOTE    critic: <value or "not named">; builders: <list or "none">; CRITIC_CROSS_MODEL is not signed`. | On, it is a check like the others in `CRITIQUE k/n`. Off, `k/n` does not change for any install (t57 AC stays green), and the human still sees the fact at the edge. |
| 8 | Nothing runs a model. USAGE.md shows one portable way to run the critic on another host, with `codex exec`, and the prompt the critic gets. | The pack has no network calls and no model calls (`tests/effort.sh:2`). The human or the agent runs the critic; the gate only checks the record. |

## Before vs after

```mermaid
flowchart LR
  S[spec + plan, author: claude/opus] --> C[critic: fresh subagent, claude/opus]
  C --> G[tests/critique.sh: shape, answers, provenance]
  G --> E[human edge: CRITIQUE n/n, same blind spots]
```

```mermaid
flowchart LR
  S[spec + plan, author: claude/opus] --> C[critic: codex/gpt, line critic: codex/gpt-5-codex]
  C --> G[tests/critique.sh]
  G --> O{CRITIC_CROSS_MODEL: on signed?}
  O -->|yes| F[family gpt is not a builder's family claude: PASS, counted]
  O -->|yes, same family or no line| R[FAIL: CRITIQUE k/n with k < n]
  O -->|no| N[NOTE line, not counted: k/n as before]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| a `critic:` line, compared with the hop's builders | the human sees which model reviewed the spec, and can require a different family | the line is a claim, as `handover.sh --as` is; the gate cannot prove it |
| opt-in by a signed envelope line | no install gets a new refusal; a one-model install needs nothing | the protection is off until the human signs it |
| family = model id up to the first `-` | no table to keep; works for any vendor's id | two families of one vendor count as different; ids with no vendor prefix count as their own family |

## Requirements

### R1. The gate (`tests/lib/critique.py`)

- Add a reader for the signed setting `CRITIC_CROSS_MODEL` (Decision 1). Read it the way `tests/lib/mutants.py`
  `settings` reads `MUTANTS_MAX`: the last `- CRITIC_CROSS_MODEL: <value>` line inside an `<EDIT>` block, not a line
  with `{{`, only where HEAD and the working tree give the same value. The check is on only for the value `on`.
- Add a parser for the `critic:` line (Decision 2): the first line that starts with `critic:`, above the `## Brief`
  heading, in the form `critic: <host>/<model>`. Both parts must not be empty after trimming.
- Add `family(model)` (Decision 4).
- After the existing checks, when the critique exists:
  - On: add one counted check. It passes only when all of these hold: the line parses; the same line is in the
    adding commit's text (`first`, `critique.py:131`); the critic has a family; `builders.builders(root)` gives at
    least one builder with a family (Decision 6); no builder has the critic's family. The FAIL text names the cause,
    and for "no builder" it names `bash tests/handover.sh --as <host>/<model>`.
  - Off: print the `NOTE` line (Decision 7) before the PASS/FAIL lines. Do not add a check.
- Import `builders` from the sibling module the same way `provenance` is imported. If the import or the builders
  read fails, the on-check fails with the reason (it never passes on an error); the off-path prints `builders: none`.
- Update the module docstring with the new check.

### R2. The record (the critique template and the critic prompt)

- In `docs/cascade/product-e2e-gre-pipeline.md`, section "Spec critic (05b GENERATE, t57)" (lines 97-122), in the
  paragraph after the quoted critic brief ("Write its rows **verbatim** …"), add one sentence: write
  `critic: <host>/<model>` above `## Brief` in the same commit as the rows, and see USAGE.md §B33 to run the critic
  on another host. Do not change the quoted critic brief.

### R3. Docs (`USAGE.md`)

- A new section `### B33. A critic from another model family (t133)`: the setting, the `critic:` line, the family
  rule, the fail causes, the `NOTE` line when off, and the honest limit (the line is a claim). Show one run of the
  critic on another host:
  `codex exec --sandbox read-only "<the critic prompt>; read docs/cascade/05b-<slug>.md, its brief and plan"`.
- Add one row to the troubleshooting table near the `CRITIQUE k/n` row (`USAGE.md:191`): a FAIL on the critic line,
  and its fix.

### R4. Release 3.5.26

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.26**"), `CHANGELOG.md` (a 3.5.26 entry that names t133).

## In scope this execute

R1 to R4. EXECUTE changes only these files: `tests/lib/critique.py`, `tests/critique.sh` (header comment only),
`USAGE.md`, `docs/cascade/product-e2e-gre-pipeline.md` (R2), `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
`.claude-plugin/marketplace.json`, `README.md`, `CHANGELOG.md`, `docs/cascade/goal.md` and `docs/cascade/regress.md`
(`tests/goal.sh reset`). GENERATE wrote this spec, its critique, the oracle manifest and
`tests/ac/t133_cross_model_critic.sh`. The envelope is not changed: the human signs `CRITIC_CROSS_MODEL` after the
accept, if they want it.

## Definition of done

- `bash tests/ac/t133_cross_model_critic.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t57_spec_critic.sh` and `bash tests/ac/t90_provenance_switch_audit.sh` pass unchanged.
- `bash tests/critique.sh` on this repo prints the `NOTE` line and the same `k/n` shape as before.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Sign `- CRITIC_CROSS_MODEL: on` and have the spec edge refuse a critic of the author's own model family.
- Read at every spec edge which model reviewed the spec, also with the setting off.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t133_cross_model_critic.sh`)

Each fixture is a scratch repo at GENERATE 05b `fx` with the real `tests/critique.sh` and `tests/lib`, a spec with
the two diagrams and the table, a critique whose rows are committed first and answered in a second commit, a
committed hop-state that opens the hop, and `.cascade/builders` lines for this hop. "On" means the envelope has
`- CRITIC_CROSS_MODEL: on` inside `<EDIT>`, committed.

- **AC1** on; critic `codex/gpt-5-codex` in the rows commit; builder `claude/claude-opus-5-5`: exit 0, `CRITIQUE n/n`,
  and a `PASS` line that names `codex/gpt-5-codex` and the family `gpt`.
- **AC2** on; critic `claude/claude-sonnet-5-5`; builder `claude/claude-opus-5-5`: exit 1, a `FAIL` line that names the
  family `claude`.
- **AC3** on; no `critic:` line: exit 1, a `FAIL` line that names `critic:`.
- **AC4** on; the `critic:` line is not in the rows commit and is added with the answers: exit 1.
- **AC5** on; no builder line for this hop (only a line for another slice): exit 1, a `FAIL` line that names
  `handover.sh`.
- **AC6** on; critic `codex/unknown`: exit 1.
- **AC7** on; two builders `claude/claude-opus-5-5` and `codex/gpt-5-codex`; critic `codex/gpt-5-codex`: exit 1.
- **AC8** the setting only in the working tree, not at HEAD; critic of the same family: exit 0, a `NOTE` line, and
  the same `k/n` as with no setting.
- **AC9** no setting; critic of the same family: exit 0; a `NOTE` line that names the critic and the builders; `n` is
  the same as for the same fixture with no `critic:` line at all.
- **AC10** release 3.5.26 or later in `VERSION`, the three manifests and README; USAGE.md has `CRITIC_CROSS_MODEL`,
  `critic:` and `codex exec`; CHANGELOG.md names t133.

AC8's exit and count and AC9's exit and count pass before the slice (guards). AC1 to AC7, the `NOTE` parts of AC8
and AC9, and AC10 fail before the slice.

## Out of Scope

- Calling a model from a script, network calls, scoring whether the critic was right.
- The switch review (t90) and the stage 10 audit.
- A table of vendors or model families.
- Prompt-hook changes (D1).
- Signing the setting in this repo's envelope (the human's, after the accept).

## Evidence limits

- The `critic:` line is a claim. A dishonest author can write another model's name. The gate makes the claim
  explicit, committed before the answers, and checked against the builders; it cannot prove which model wrote the
  rows. `.cascade/builders` is local and agent-writable (`tests/lib/builders.py:8`).
- The family rule is a heuristic. `gpt` and `o3` count as different families of one vendor. A model id with no
  vendor prefix is its own family.
- This slice does not measure whether a cross-family critic finds more. It only makes one possible and checkable.
