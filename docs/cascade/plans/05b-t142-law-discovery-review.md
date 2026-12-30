# Stage 05b — PLAN

## Goal

Deliver the [T142 contract](../05b-t142-law-discovery-review.md) through a Bash entry point
and one Python standard-library reader. Keep every existing ownership and readiness check.

## In scope this execute

- [ ] On the approved EXECUTE branch run `bash tests/goal.sh reset`. Review automatic carry to
  docs/cascade/regress.md and brief archival in docs/cascade/05b-briefs.md and docs/cascade/05b-briefs-archive.md.
  Write docs/cascade/goal.md with the commands below. Reproduce the failing oracle on the clean
  send-back base. The latest build at `dd21854` is a reference for reapplying scoped changes.
  Keep the newly signed hop commit and revised oracle. Reapply code changes individually so the
  previous build's goal, brief archive and regression edits do not replace the current hop's.
- [ ] Add tests/discovery.sh and tests/lib/discovery.py. Implement review, review --head
  and review --edge (HEAD to index). Read Git objects by literal path and mode, retaining
  GIT_INDEX_FILE for partial commits. Use current tracked files for draft feedback. Never
  check out a different tree. Materialize only registry files in temporary storage for laws.py.
- [ ] Parse the named section with duplicate-key detection and field validation. Exercise
  AC1–3 via `bash tests/ac/t142_discovery.sh` until the first remaining failure is readiness.
- [ ] Locate the opening using the first-parent history of the effective hop file. Test an
  upgrade during GENERATE, fresh opening, shallow history, same-slice send-back and cancellation.
  Ensure the reader remains mandatory if removed after activation.
- [ ] Wire .claude/hooks/stop_guard.py spec_gate_red and tests/lib/autopilot.py decide before
  the optional-script skip logic. Keep timeouts and actionable diagnostics. Use committed
  pre-edge state at automatic readiness. Preserve all unrelated gates.
- [ ] In .githooks/pre-commit run the edge check before the first human shortcut, returning immediately on refusal and respecting the
  actual index. Verify manual and automatic paths independently. Run AC4–8 including a staged
  omission with a clean working copy. Ensure failed checks cannot consume signature tokens.
  Run `git diff --cached --quiet -- docs/cascade/hop-state.md`. Exit 1 invokes discovery
  immediately for creation, edits or removal. On exit 0 inspect only the index for that path.
  Only if absent, check the staged envelope diff and invoke discovery on change. Fail closed
  on Git errors. Exercise all transitions and rerun the mutation gate to verify that removing
  the redundant HEAD lookup resolves survivor `27ce1792`.
- [ ] Keep the partial-install fixture only in the frozen acceptance test. Do not reapply
  its duplicate T9 fixture from `18185a7`. Survivor `17d2fb3e` mutated that duplicate fixture.
- [ ] Update tests/enforcement.sh fixture setup to copy the wrapper alongside the reader in
  current-pack fixtures. Give T27 checkout and other newly subject positive fixtures real
  tracked evidence and a valid review. Preserve the original missing-spec diagnostic alongside
  discovery errors and every previous assertion, including T46 token retention. Exercise
  T57 and other pre-split fixtures. Never add an exemption for tests.
- [ ] Document the review schema, example, remedies and upgrade behavior in USAGE.md and
  docs/cascade/product-e2e-gre-pipeline.md (05b section and critic brief). install.sh already copies tests/*.sh,
  tests/lib and hooks. Check an installed copy. No changes to install.sh expected.
- [ ] Run goal and review diff, including scope and any automatically carried lines. Include
  tests/ac/t69_gradle_tuning.sh in scope for the installation manifest expectation and
  tests/ac/t81_autopilot_edge_envelope.sh for the legacy autopilot fixture setup. Preserve the
  previous assertions. Commit scoped files and report any mutation survivor.

## Out of scope this execute

No edits to tests/ac/t142_discovery.sh, the oracle, law files, tests/inv, signed state,
earlier gates' acceptance thresholds or T143–T147 functionality.

## Definition of done

All ACs above and the following exact validators pass on EXECUTE. Preserve standing tags
for shared gates. A failed unrelated gate needs diagnosis, never a relaxed test.

```sh
bash tests/ac/t142_discovery.sh
bash tests/mutants.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None known at design time. Inspect old-pack fixtures before changing integration. On an
unprovable boundary report the missing history and stop. A structurally valid review can
still be wrong. Review the cited interaction at the human edge.

## Ask of you

1. Approve the T142 scope including prospective rollout and critical findings blocking until
   redesign or signed coverage, or send back.

## Invariants this hop

- PRESERVE not triggered. Read signed state in git and scoped pipeline sections.
- GENERATE only, goal deferred to EXECUTE. Model codex/gpt-6, effort host-managed.
- Plan written here. I1–I18 held. Additional reads cover the series, installation and gate callers.
- D1 in docs/cascade/laws/context.md limits prompt growth to 400 bytes over 3.5.6.
