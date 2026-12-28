# Stage 05b — PLAN

## Goal

Deliver the [T150 contract](../05b-t150-dependency-aware-test-selection.md) by adding a read-only,
deterministic dependency-aware test selector (`bash tests/select.sh`, `tests/lib/select.py`, and
`tests/lib/select_deps.json`) that classifies every enforcement check (`T8`–`T96`) and every
`REGRESS:` line as `selected`, `excluded`, or `unknown` with a typed reason and source location,
reusing `affected.py`'s hop base and T144/T145 discovery interaction rows while keeping
`tests/affected.sh` output, `tests/enforcement.sh`, and `D1` prompt budget completely unchanged.

## In scope this execute

- [ ] Run `bash tests/goal.sh reset` at EXECUTE start (carrying `t148_discovery_exempt_rename.sh`
  to `docs/cascade/regress.md`), write `docs/cascade/goal.md` with the validators below, and confirm
  `bash tests/ac/t150_dependency_aware_test_selection.sh` fails on the tree before implementation.
- [ ] Add `tests/lib/select_deps.json` holding complete, explicit dependency records for:
  - the shared `tests/enforcement.sh` header (lines 1–149),
  - every enforcement check (`T8`–`T96`, 76 checks) including direct file/directory/script
    dependencies and cross-check shared-block/ordering links (`after`, e.g. `T22` for `T23`/`T24`),
  - every `REGRESS:` command in `docs/cascade/regress.md` (with entry script and `complete: true`),
  - `install.sh` payload directories so checks invoking `install.sh` (such as `T69`) trace to
    added/removed/modified files in shipped directories.
- [ ] Add `tests/lib/select.py` implementing:
  - hop-diff extraction reusing `affected.hop_base(root)` (plus `--base SHA` and `--diff-range A..B`
    for deterministic replays such as T142), including modified, added, untracked, deleted, and
    both old/new paths of renamed files (`git diff --name-status -M`), plus hunk line ranges in
    `tests/enforcement.sh` and `docs/cascade/regress.md`;
  - cycle-safe transitive dependency traversal (`follow_deps`) across shell scripts (`source`/`.`,
    `bash`/`sh`/`python3` invocations, `cp`/`cp -R`, `for f in ...` copy loops, `install.sh`
    payload) and Python modules (AST `import`/`from ... import` resolving sibling/package modules
    and referenced repo scripts);
  - read-only integration of T144/T145 interaction rows from `tests/lib/discovery.py` when an open
    hop has valid plan/diff impact rows;
  - classification of every enforcement check and `REGRESS:` line as `selected`, `excluded`, or
    `unknown` with typed reason (`changed-check`, `direct-dependency`, `indirect-dependency`,
    `text-match`, `missing-record`, `unproven-scope`, `none`) and `path:line` source location,
    enforcing Rule #1 ("unknown means full" on missing/corrupt map, missing record, unresolved hop
    base, shallow clone, or runtime error) and deterministic byte-identical output;
  - strictly read-only execution (runs zero checks, writes zero files).
- [ ] Add `tests/select.sh` thin read-only wrapper invoking `python3 -B "$ROOT/tests/lib/select.py" "$ROOT" "$@"`.
- [ ] Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to require `./tests/select.sh`,
  `./tests/lib/select.py`, and `./tests/lib/select_deps.json`.
- [ ] Document `bash tests/select.sh` and `tests/lib/select_deps.json` in `USAGE.md`.
- [ ] Author and commit `docs/cascade/05b-t150-dependency-aware-test-selection-execution-review.md`
  reconciling this slice's execution diff before acceptance.

## Out of scope this execute

No edits to `tests/ac/t150_dependency_aware_test_selection.sh`,
`docs/cascade/05b-t150-dependency-aware-test-selection.oracle`,
`docs/cascade/05b-t150-dependency-aware-test-selection.md`, `tests/lib/affected.py`,
`tests/enforcement.sh`, `tests/loop.sh`, `.claude/hooks/seam.py` (D1), `tests/inv/*`,
`.githooks/pre-commit`, `.claude/hooks/stop_guard.py`, `tests/lib/autopilot.py`, or T151–T153
features.

## Definition of done

All ACs in `tests/ac/t150_dependency_aware_test_selection.sh` and all validators below pass under
`bash tests/loop.sh`, and `tests/ac/t69_gradle_tuning.sh` stays green:

```sh
bash tests/ac/t150_dependency_aware_test_selection.sh
bash tests/mutants.sh
bash tests/inv/D1_context_budget.sh --grow 400
bash tests/lint.sh
bash tests/enforcement.sh
```

## Risks / UNKNOWNs that still block

None. Keep `tests/lib/select.py` concise and cohesive so `tests/mutants.sh` kills 100% of sampled
mutations cleanly and `tests/ac/t150_dependency_aware_test_selection.sh` runs fast (<15s per run).

## Ask of you

1. Approve the T150 spec, plan, and frozen oracle (or send back). On the signed `AUTOPILOT` list,
   advancement proceeds once all GENERATE 05b gates (`critique.sh`, `diverge.sh`, `oracle.sh`,
   `discovery.sh review --head`) are green.

## Invariants this hop

- GENERATE 05b only; goal deferred to EXECUTE. Builder: `antigravity/gemini`.
- Plan written here. I1–I18 held. D1 in `docs/cascade/laws/context.md` limits prompt growth to 400
  bytes over release 3.5.6.
