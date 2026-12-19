# 05b — `t133-cross-model-critic`: the spec critic is not the builder's model family

Stage 05b, slice `t133-cross-model-critic`, kind feature. Brief: `docs/cascade/05b-briefs.md` (t133). Release 3.5.26.
Source: an external review of the pack (2026-12-19), claim 4.
v2 answers the spec critic (C1–C10, `codex/gpt-6.3-astra`) in `docs/cascade/05b-t133-cross-model-critic-critique.md`.

## Summary

On GENERATE 05b, a fresh subagent reviews the spec before the human does (t57). The canonical brief does not say
which model the critic is, and no critique file records it. So the pack cannot show that a critic was of another model
family than the author (C2: this is an evidence gap; the pack cannot say how often the critic was the same model). A
fresh context removes the author's assumptions. It does not remove the model's blind spots; the t57 spec names this
risk itself. This slice records the critic on one line in the critique and lets the human require a critic of another
model family. `tests/critique.sh` compares the critic with the builders of this GENERATE hop. The requirement is on
when the human signs one envelope line. Without it the gate prints a notice and adds no check.

| Fact | Evidence |
|---|---|
| The t57 spec names the risk | `docs/cascade/05b-t57-spec-critic.md:77` ("the critic shares the model's blind spots") |
| Critique files name no model | `docs/cascade/05b-t132-regress-dup-mutants-critique.md:3` ("fresh read-only subagent") |
| The critique gate checks shape, answers and provenance, never the critic | `tests/lib/critique.py:1-11`, `:60-150` |
| The provenance helper finds the commit that added the critique | `tests/lib/critique.py:131` (`adding_commit`), `tests/lib/provenance.py:32` |
| The builders of a hop are on record, per host/model | `tests/lib/builders.py:96-136` (`hop_lines`, `builders`), `.cascade/builders` |
| The Stop hook and `handover.sh --as` write builder lines | `.claude/hooks/stop_guard.py:550` (`record_builder`), `tests/handover.sh:13` |
| The switch review covers EXECUTE of 05b and 06–09 only, never GENERATE (C1) | `tests/lib/builders.py:27` (`STAGES`), `:158-198` (`gate`) |
| Signed settings are read inside `<EDIT>` | `tests/lib/mutants.py:53-70`, `tests/lib/autopilot.py:87-104` |
| The Stop hook and autopilot show a gate's output only when the gate is red (C7) | `.claude/hooks/stop_guard.py:322`, `:348`; `tests/lib/autopilot.py:295-299` |
| A second model family is on this machine | `codex` on PATH; this slice's own critic ran on it (`codex/gpt-6.3-astra`) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook
  (`.claude/hooks/seam.py`). D1 is in the Definition of done.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | The requirement is on when `- CRITIC_CROSS_MODEL: on` is the last such line inside `<EDIT>` in `docs/cascade/envelope.md` at HEAD **or** in the working tree (not a line with `{{`, never from the environment). It is off only when neither says `on`. | C3: the brief's default-on breaks its own done-when: the t57 fixture has no `critic:` line and no builder record (`tests/ac/t57_spec_critic.sh:40-64`), so `t57` AC1 would go red, and every install's next GENERATE edge would refuse with no signed reason. Opt-in gives the human the same control with no unsigned refusal. C5: "on" wins in either place, so an unsigned working-tree edit can make the gate stricter, never turn a committed `on` off. Removing a committed `on` needs a committed, signed envelope change (the pre-commit hook guards `<EDIT>`). |
| 2 | The critique names its critic on exactly one line above `## Brief`: `critic: <host>/<model>`, both parts not empty and with no space. Zero lines or two or more lines above `## Brief` is "missing or malformed". | One fixed place. C10: two lines cannot make one of them win. |
| 3 | When on, the text of that one line must be the same in the commit that added the critique (`first`, `critique.py:131`) as now. | The critic's rows are provenance-checked this way. A line added or changed after the author saw the rows proves nothing (AC4, AC4b). |
| 4 | The model family is the model id in lower case, up to its first `-`. `claude-opus-5-5` is `claude`; `gpt-5-codex` is `gpt`; `o3` is `o3`. `unknown` or empty has no family. | C6: the brief says "the same model"; the spec compares families because two models of one family share training and fail together, which is the risk the external review names. So Sonnet against an Opus builder fails (AC2). This is a change to the brief's rule. Human decision 2026-12-19 (C6): keep the family rule, Opus builder. The rule can call two families of one vendor different (`gpt`, `o3`); the Evidence limits say so. |
| 5 | When on, the check fails with one of these texts (each is a substring of the FAIL line): `critic: <host>/<model> line is missing or malformed`; `critic: line is not in the rows commit`; `critic has no model family`; `no builder with a model family is recorded for this hop — run bash tests/handover.sh --as <host>/<model>`; `critic family <f> is a builder's family: <list>`; `builders cannot be read: <reason>`. | C9: a test can tell each cause from any other failure. Each case is a critic that the gate cannot show to be of another family. It never passes on an error. |
| 6 | The builders are `tests/lib/builders.py` `builders(root)` for this hop (every distinct `host/model` since the hop-open commit, `unknown` folded as t90 does). Builders with no family are ignored; when none is left, the "no builder" failure applies. | One source of truth with `handover.sh` and t90. |
| 7 | The critic does not record itself. The critic is read-only (the canonical brief says so, `product-e2e-gre-pipeline.md:101`), so it does not run `handover.sh --as`. The USAGE.md command runs Codex with `--sandbox read-only`, which cannot write `.cascade/builders`. If a critic records itself anyway, its family is a builder's family and the check fails. | C4: this fails closed (a false refusal), never open (a false pass). The fix for a false refusal is to remove the critic's line from `.cascade/builders` (local, not committed) or to run the critic read-only. |
| 8 | When on and the check passes, it is one counted line: `PASS    critic <host>/<model> (family <f>) is not a builder's family (<builders>)`. When off, one line that is not counted: `NOTE    critic: <host/model or "not named">; builders: <list or "none">; CRITIC_CROSS_MODEL is not signed`. When off, no PASS or FAIL line names the critic or the builders. | Off, `k/n` does not change for any install (t57 stays green). C7: the Stop hook and autopilot show gate output only when red, so the NOTE is for a person or agent who runs `bash tests/critique.sh`, and for the agent's edge report (L3 already runs it before the edge). The committed `critic:` line is at the top of the critique file the human reviews. |
| 9 | Nothing runs a model. USAGE.md shows one portable way to run the critic on another host (`codex exec --sandbox read-only -o <file> "<canonical critic brief>"`). | The pack has no network calls and no model calls (`tests/effort.sh:2`). |

## Before vs after

```mermaid
flowchart LR
  S[spec + plan, builder claude/claude-opus-5-5] --> C[critic: fresh subagent, model not recorded]
  C --> G[tests/critique.sh: shape, answers, provenance]
  G --> E[human edge: CRITIQUE n/n, the critic's family is unknown]
```

```mermaid
flowchart LR
  S[spec + plan, builder claude/claude-opus-5-5] --> C[critic, read-only: line critic: codex/gpt-6.3-astra in the rows commit]
  C --> G[tests/critique.sh]
  G --> O{CRITIC_CROSS_MODEL: on at HEAD or in the working tree?}
  O -->|yes, family gpt, builders family claude| P[PASS, counted]
  O -->|yes, same family, no line, two lines, line changed, no builder| R[FAIL with its cause: CRITIQUE k/n, k < n]
  O -->|no| N[NOTE line, not counted: k/n as before]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| a `critic:` line, compared with the hop's builders | the critique records which model reviewed the spec; the human can require another family | the line is a claim, as `handover.sh --as` is; the gate cannot prove it |
| opt-in by a signed envelope line; `on` wins in either place | no install gets an unsigned refusal; an unsigned edit cannot turn it off | the requirement is off until the human signs it |
| family = model id up to the first `-` | no table to keep; works for any vendor's id | two families of one vendor count as different; Opus and Sonnet count as the same (by design) |
| the critic must not record itself | a read-only critic needs nothing new | a critic that records itself gets a false refusal (fails closed) |

## Requirements

### R1. The gate (`tests/lib/critique.py`)

- Add a reader for `CRITIC_CROSS_MODEL` (Decision 1): the last `- CRITIC_CROSS_MODEL: <value>` line inside an
  `<EDIT>` block, not a line with `{{`, read from the working tree and from `git show HEAD:docs/cascade/envelope.md`.
  On iff either value is `on`.
- Add a parser for the `critic:` line (Decision 2) over the text above the first `## Brief` heading.
- Add `family(model)` (Decision 4).
- After the existing checks, when the critique exists:
  - On: add one counted check (Decisions 3, 5, 6, 8). The adding commit's text is `first` (`critique.py:131`); when
    there is no adding commit, the check fails with the "not in the rows commit" text.
  - Off: print the `NOTE` line (Decision 8) before the PASS/FAIL lines. Do not add a check.
- Import `builders` from the sibling module the same way `provenance` is imported, inside a `try`. Any exception in
  the import or in `builders(root)` gives the "builders cannot be read" failure when on, and `builders: none` when off.
- Update the module docstring with the new check.

### R2. The canonical critic brief's paragraph (`docs/cascade/product-e2e-gre-pipeline.md`)

- In section "Spec critic (05b GENERATE, t57)" (lines 97-122), in the paragraph after the quoted critic brief ("Write
  its rows **verbatim** …"), add: write `critic: <host>/<model>` above `## Brief` in the same commit as the rows; the
  critic does not run `handover.sh`; see USAGE.md §B33 to run the critic on another host. Do not change the quoted
  critic brief.

### R3. Docs (`USAGE.md`)

- A new section `### B33. A critic from another model family (t133)`: the setting and the `on`-wins rule, the
  `critic:` line, the family rule, the fail texts, the `NOTE` line when off, the critic must not record itself, and
  the honest limit (the line is a claim). Show the `codex exec --sandbox read-only -o <file> "…"` run.
- Add one row to the troubleshooting table near the `CRITIQUE k/n` row (`USAGE.md:191`): a FAIL on the critic line,
  and its fix.

### R4. Release 3.5.26

- `VERSION`, `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
  `README.md` ("Current release: **3.5.26**"), `CHANGELOG.md` (a 3.5.26 entry that names t133).

## In scope this execute

R1 to R4. EXECUTE changes only these files: `tests/lib/critique.py`, `tests/critique.sh` (header comment only),
`USAGE.md`, `docs/cascade/product-e2e-gre-pipeline.md` (R2), `VERSION`, `.claude-plugin/plugin.json`,
`.codex-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `README.md`, `CHANGELOG.md`, `docs/cascade/goal.md` and
`docs/cascade/regress.md` (`tests/goal.sh reset`). GENERATE wrote this spec, its critique, the oracle manifest and
`tests/ac/t133_cross_model_critic.sh`. The envelope is not changed: the human signs `CRITIC_CROSS_MODEL` after the
accept, if they want it.

## Definition of done

- `bash tests/ac/t133_cross_model_critic.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/ac/t57_spec_critic.sh` and `bash tests/ac/t90_provenance_switch_audit.sh` pass unchanged.
- `bash tests/critique.sh` on this repo prints the `NOTE` line (the setting is not signed here).
- `bash tests/lint.sh` (it checks the doc-part index that R2's file is in), `bash tests/enforcement.sh`,
  `bash tests/regress.sh` and `bash tests/inv/D1_context_budget.sh --grow 400` pass.

## What the user can do when this slice is done

- Sign `- CRITIC_CROSS_MODEL: on` and have the spec edge refuse a critic of the builder's own model family.
- Read the critic's model at the top of every new critique, and in `bash tests/critique.sh` output.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t133_cross_model_critic.sh`)

Each fixture is a scratch repo at GENERATE 05b `fx` with the real `tests/critique.sh` and `tests/lib`, a spec with
the two diagrams and the table, a critique whose rows are committed first and answered in a second commit, a
committed hop-state that opens the hop, and `.cascade/builders` lines for this hop. "On" means
`- CRITIC_CROSS_MODEL: on` inside `<EDIT>` in the committed envelope. A failing fixture must have exactly one `FAIL`
line, which carries the cause's text (Decision 5).

- **AC1** on; critic `codex/gpt-5-codex`; builder `claude/claude-opus-5-5`: exit 0, `CRITIQUE n/n`, a `PASS` line with
  `codex/gpt-5-codex` and `(family gpt)`.
- **AC1b** on; builders `claude/claude-opus-5-5` and `gemini/gemini-3-pro`; critic `codex/gpt-5-codex`: exit 0.
- **AC2** on; critic `claude/claude-sonnet-5-5`; builder `claude/claude-opus-5-5`: exit 1, one FAIL with
  `critic family claude is a builder's family`.
- **AC3** on; no `critic:` line: exit 1, one FAIL with `line is missing or malformed`. **AC3b** `critic: gpt-5`
  (no host): the same. **AC3c** two `critic:` lines: the same.
- **AC4** on; the `critic:` line is added with the answers: exit 1, one FAIL with `not in the rows commit`.
  **AC4b** the line is changed from `codex/gpt-5-codex` to `gemini/gemini-3-pro` with the answers: the same.
- **AC5** on; only a builder line for another slice: exit 1, one FAIL with `handover.sh`. **AC5b** only
  `claude/unknown`: the same.
- **AC6** on; critic `codex/unknown`: exit 1, one FAIL with `has no model family`.
- **AC7** on; builders `claude/claude-opus-5-5` and `codex/gpt-5-codex`; critic `codex/gpt-5-codex`: exit 1, one FAIL
  with `critic family gpt is a builder's family`.
- **AC8** `on` only in the working tree; critic of the builder's family: exit 1 (on wins). **AC8b** `on` at HEAD,
  the line removed in the working tree only; critic of the builder's family: exit 1.
- **AC9** no setting; critic of the builder's family: exit 0; a `NOTE` line with the critic and the builders; no
  PASS or FAIL line names `family`, `builder` or the critic's model id; `n` is the same as for the fixture with no `critic:` line.
- **AC11** on; `tests/lib/builders.py` replaced by a module that raises on import: exit 1, one FAIL with
  `builders cannot be read`.
- **AC10** release 3.5.26 or later in `VERSION`, the three manifests and README; USAGE.md has `CRITIC_CROSS_MODEL`,
  `critic:` and `codex exec`; CHANGELOG.md names t133.

The exit code and `n` of AC9 pass before the slice (guards). Every other AC fails before the slice. A scratch
prototype of R1 (not committed) passed every AC except AC10.

## Out of Scope

- Calling a model from a script, network calls, scoring whether the critic was right.
- The switch review (t90) and the stage 10 audit. A GENERATE switch review (C1) is a separate brief if wanted.
- A table of vendors or model families.
- Prompt-hook and Stop-hook changes (D1; the Stop hook shows gate output only when red).
- Signing the setting in this repo's envelope (the human's, after the accept).

## Evidence limits

- The `critic:` line is a claim. A dishonest author can write another model's name. The gate makes the claim
  explicit, committed before the answers, and checked against the builders; it cannot prove which model wrote the
  rows. `.cascade/builders` is local and agent-writable (`tests/lib/builders.py:8`).
- The family rule is a heuristic. `gpt` and `o3` count as different families of one vendor. A model id with no
  vendor prefix is its own family.
- `adding_commit` takes the latest addition of the critique file (`tests/lib/provenance.py:32`). A critique deleted
  and added again is judged from its new adding commit; this is the same for the rows (C10, not changed here).
- This slice does not measure whether a cross-family critic finds more. This slice's own critique is one example:
  the Codex critic found five high findings in v1.
