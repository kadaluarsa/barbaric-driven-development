# 05b Critique — `t133-cross-model-critic`

critic: codex/gpt-6.3-astra

Independent spec critic on another model family (`codex exec --sandbox read-only`, codex-cli 0.178.0, 2026-12-19). The builder is claude/claude-opus-5-5. Rows below are the critic's words, verbatim.

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | Independent review across models addresses a real blind spot and conflicts with no locked decision or D1. However, the brief overstates t90's coverage. The switch gate never reviews GENERATE, even when the builder changes mid-hop. | `docs/cascade/05b-briefs.md:162`, `tests/lib/builders.py:160`, `docs/cascade/envelope.md:87`, `docs/cascade/laws/context.md:6` |
| C2 | medium | The brief assumes a fresh subagent necessarily uses the author's model. Existing critiques omit model identity, so they establish an evidence gap but cannot establish how often same-model review occurred. | `docs/cascade/05b-briefs.md:159`, `docs/cascade/product-e2e-gre-pipeline.md:101`, `docs/cascade/05b-t133-cross-model-critic.md:18` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | high | Decision 1 reverses the brief's default enforcement and removes the signed waiver, its required reason and its distinct output. Every unsigned installation can accept a missing or same-model critic. I18 supplies no requirement for this reversal. The frozen oracle enshrines the changed contract. | `docs/cascade/05b-briefs.md:164`, `docs/cascade/05b-briefs.md:171`, `docs/cascade/05b-t133-cross-model-critic.md:37`, `docs/cascade/product-e2e-gre-pipeline.md:50`, `tests/ac/t133_cross_model_critic.sh:160` |
| C4 | high | The proposed external critic can register itself as a builder. AGENTS requires every host to run handover with its identity, and the Stop hook also records identities. Neither record distinguishes reviewing from building. A legitimate cross-model critic that gets recorded will fail its own independence check. The documented invocation and diagram omit this interaction. | `AGENTS.md:18`, `tests/handover.sh:13`, `.claude/hooks/stop_guard.py:550`, `tests/lib/builders.py:131`, `docs/cascade/05b-t133-cross-model-critic.md:105` |
| C5 | high | A signed `on` setting can be disabled by deleting or changing it only in the working tree. The borrowed settings reader discards disagreements, and the proposed gate interprets absence as off. AC8 exercises only the opposite direction. An unsigned edit can therefore remove an existing human requirement at evaluation time. | `tests/lib/mutants.py:63`, `tests/lib/mutants.py:69`, `docs/cascade/05b-t133-cross-model-critic.md:79`, `tests/ac/t133_cross_model_critic.sh:151` |
| C6 | high | The brief says a different model passes. Decision 4 rejects distinct models sharing a prefix, and AC2 explicitly requires Sonnet to fail against Opus. This changes the acceptance contract without a human decision. The diagram also labels `claude/opus` as family `claude`, although the proposed parser produces `opus`. | `docs/cascade/05b-briefs.md:171`, `docs/cascade/05b-t133-cross-model-critic.md:40`, `docs/cascade/05b-t133-cross-model-critic.md:57`, `docs/cascade/05b-t133-cross-model-critic.md:60`, `tests/ac/t133_cross_model_critic.sh:106` |
| C7 | high | The claimed edge visibility is unsupported. Both the Stop hook and autopilot capture successful gate output and discard it. Neither the new NOTE nor the successful critic identity reaches the human through those paths. The Stop hook also explicitly describes its refusal as a one-time intervention. | `docs/cascade/05b-t133-cross-model-critic.md:133`, `.claude/hooks/stop_guard.py:322`, `.claude/hooks/stop_guard.py:348`, `tests/lib/autopilot.py:295`, `tests/lib/autopilot.py:299` |
| C8 | medium | The oracle cannot establish the promised counted check. AC1 accepts any equal numerator and denominator, and `grep -qw gpt` already matches `codex/gpt-5-codex`. AC2 likewise finds `claude` inside the identity. AC8 and AC9 compare against a baseline produced by the same implementation, so an extra unconditional check can pass both. | `tests/ac/t133_cross_model_critic.sh:100`, `tests/ac/t133_cross_model_critic.sh:108`, `tests/ac/t133_cross_model_critic.sh:149`, `tests/ac/t133_cross_model_critic.sh:163` |
| C9 | medium | AC4, AC6 and AC7 accept any nonzero exit accompanied by any FAIL line. They cannot distinguish the intended rejection from unrelated provenance or fixture failures. AC7 also lacks a positive multiple-builder control, so rejecting every multi-builder hop passes. Malformed identities, changed original identities, unknown-only builders and builder-read errors have no dedicated twins. | `tests/ac/t133_cross_model_critic.sh:122`, `tests/ac/t133_cross_model_critic.sh:136`, `tests/ac/t133_cross_model_critic.sh:143`, `docs/cascade/05b-t133-cross-model-critic.md:81`, `docs/cascade/05b-t133-cross-model-critic.md:89` |
| C10 | medium | R1 requires the same line to exist in the adding commit, while Decision 2 selects the first line. A duplicate or misplaced identity in the original file can become authoritative after an edit if implementation checks simple membership. AC4 covers only an entirely absent original identity. The shared provenance helper also selects the latest addition after deletion and re-addition. | `docs/cascade/05b-t133-cross-model-critic.md:38`, `docs/cascade/05b-t133-cross-model-critic.md:84`, `tests/lib/provenance.py:32`, `tests/ac/t133_cross_model_critic.sh:119` |
## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | fixed spec Facts: the switch review covers EXECUTE of 05b and 06–09 only (`builders.py:27`); a GENERATE switch review is Out of Scope, a separate brief if wanted |
| C2 | fixed spec Summary: stated as an evidence gap (no critique records its model), not a frequency claim |
| C3 | rejected the brief's default-on contradicts its own done-when: the t57 fixture has no critic line and no builder record, so t57 AC1 would go red and every install's next GENERATE edge would refuse unsigned; Decision 1 now says so, and opt-in with on-wins (C5) keeps the human's control |
| C4 | fixed Decision 7 and R2: the critic is read-only and never runs handover.sh; the USAGE command uses `--sandbox read-only`; a critic that records itself fails closed (false refusal, never a false pass) |
| C5 | fixed Decision 1: on at HEAD or in the working tree wins; an unsigned edit can tighten, never turn a committed on off; AC8 flipped and AC8b added |
| C6 | human the brief says "the same model"; spec v2 compares model families (Opus builder + Sonnet critic fails, AC2). Diagram ids fixed to full host/model. Accept the family rule? |
| C7 | fixed Decision 8 and "What the user can do": the NOTE is for whoever runs `bash tests/critique.sh` (the agent's edge report, L3); the Stop hook and autopilot show gate output only when red, and the spec no longer claims otherwise |
| C8 | fixed oracle v2: AC1 requires `(family gpt)`, AC2/AC7 require `critic family <f> is a builder's family`, every red AC requires exactly one FAIL with its cause text; AC9 requires that no PASS/FAIL line names family, builder or the critic's model |
| C9 | fixed oracle v2: cause texts in Decision 5; AC1b positive multi-builder control; twins AC3b (no host), AC3c (two lines), AC4b (changed line), AC5b (unknown-only builder), AC11 (builders module raises) |
| C10 | fixed Decision 2: exactly one critic line, else malformed (AC3c); the latest-addition behaviour of `adding_commit` is named in Evidence limits and shared with the rows check, not changed here |
