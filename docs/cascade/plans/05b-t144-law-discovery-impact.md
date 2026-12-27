# Stage 05b — PLAN

## Goal

Deliver the [T144 contract](../05b-t144-law-discovery-impact.md) by adding
`bash tests/discovery.sh impact --plan [--head | --edge]` and plan-impact disposition validation in
`tests/lib/discovery.py`, reusing `tests/lib/laws.py`, `tests/lib/affected.py`, and
`tests/lib/watchdog.py` without modifying existing `affected.py` selection verdicts or prompt-hook
output (D1).

## In scope this execute

- [ ] Run `bash tests/goal.sh reset` at EXECUTE start, verify carry-out of T143 to
  `docs/cascade/regress.md` and brief archival, write `docs/cascade/goal.md` with the validators
  below, and confirm `bash tests/ac/t144_discovery_impact.sh` fails before implementation.
- [ ] Extend `tests/lib/discovery.py` with:
  - plan path extraction (`## In scope this execute` from `docs/cascade/plans/05b-<slug>.md` or
    `docs/cascade/05b-<slug>.md`) failing closed when missing or empty;
  - Gradle module dependency tracing via `affected.module_map`, `owner`, `closure`, `module_of`
    (with materialized snapshot temp dir for `--head`/`--edge`, cycle-safe forward + reverse
    traversal, `missing-map` unknown for non-Gradle or map errors, and `unmapped-path` unknown);
  - strict accepted-vs-draft classification via `envelope.md` `## Accepted artifacts` `<EDIT>` and
    hop-state git history (emitting `ambiguous-status` unknown on shallow repos);
  - static (zero-execution) matching across active laws/shards, accepted/draft prior specs, locked
    decisions, signed discovery decisions, `docs/cascade/regress.md` commands, T143 pending
    proposals, and advisory text hints;
  - deterministic row IDs, sorting, 100-row cap with `truncated` unknown, `input_digest`, and
    `impact --plan [--head | --edge]` CLI output;
  - `validate()` integration checking `impact.digest` and required dispositions for `direct`,
    `dependency` and `unknown` rows when a plan or `impact` block is present, keeping T142/T143
    plan-less fixtures unchanged.
- [ ] Document `impact --plan` and `impact.dispositions` in `USAGE.md`.
- [ ] Run `bash tests/loop.sh` until `LOOP 5/5` (with `t144_discovery_impact.sh`, `mutants.sh`,
  `D1`, `lint.sh`, `enforcement.sh`), also verify `t142_discovery.sh`, `t143_discovery_decisions.sh`,
  and `t66_affected_laws.sh`, check `bash tests/scorecard.sh` and `git diff`, and commit.

## Out of scope this execute

No edits to `tests/ac/t144_discovery_impact.sh`, `docs/cascade/05b-t144-law-discovery-impact.oracle`,
`tests/lib/affected.py`, `tests/inv/*`, signed laws, `.claude/hooks/seam.py` (D1), `install.sh`,
or T145–T147 features.

## Definition of done

All ACs in `tests/ac/t144_discovery_impact.sh` and all validators below pass under `bash tests/loop.sh`:

```sh
bash tests/ac/t144_discovery_impact.sh
bash tests/mutants.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None. Keep `tests/lib/discovery.py` impact helpers concise with every branch exercised by
`tests/ac/t144_discovery_impact.sh` so `tests/mutants.sh` kills 100% of sampled mutations.

## Ask of you

1. Approve the T144 spec, plan and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- PRESERVE not triggered. Read `hop-state.md`, `envelope.md`, `docs/cascade/laws/context.md`, and
  scoped doc parts via `tests/doc_parts.sh`.
- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. I1–I18 held. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400
  bytes over release 3.5.6.
