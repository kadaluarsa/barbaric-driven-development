# Stage 05b — T144 law discovery planned impact — SPEC

Story T144 ([brief](05b-briefs.md#L155), no separate PRD ID). Before building a slice, map its
planned paths and module dependencies to existing features, law shards, locked/discovery decisions,
regression commands and pending proposals so omitted cross-feature interactions fail review while
advisory text hints never force noise. [Series](law-discovery-spec.md#t144) ·
[Plan](plans/05b-t144-law-discovery-impact.md).

## Before vs after

Today T142/T143 validate only the references the author chose to list in `## Law discovery`, with
no automated tracing from the slice plan to dependent modules, prior accepted specs, regressions or
pending proposals.

```mermaid
flowchart LR
  Plan[Slice plan paths] -. manual only .-> Author
  Author --> Review[discovery.sh review]
  Review --> Gate[Stop, Autopilot, Pre-commit]
```

After T144, `bash tests/discovery.sh impact --plan` deterministically maps planned paths and module
dependencies across laws, accepted vs draft specs, decisions, regressions and pending proposals,
binding required dispositions into `review` while preserving `affected.sh` unchanged.

```mermaid
flowchart LR
  Plan[Planned paths] --> Impact[discovery.sh impact --plan]
  Map[affected.py module_map] --> Impact
  Sources[Laws, specs, decisions, regress, pending] --> Impact
  Impact -->|direct, dependency, unknown rows + digest| Dispo[Review impact.dispositions]
  Impact -->|advisory text hints| Hints[Advisory only]
  Dispo --> Review[discovery.sh review / --head / --edge]
  Review -->|omitted or stale| Block[Block with missing row ID]
  Review -->|all required answered| Pass[Pass]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Surfaces dependent modules, shared-path accepted specs, regressions and pending proposals deterministically from git truth. | Authors must add an `impact` object with dispositions for direct, dependency and unknown rows in `## Law discovery`. |
| Separates accepted specs from drafts via signed artifacts and hop-state history, never filenames, and never executes extracted commands. | Projects without Gradle (or with failing maps) produce an `unknown` row requiring an explicit `scope_reviewed` disposition. |
| Preserves `tests/affected.sh` and `tests/lib/affected.py` selection behavior identically before and after installation. | Text hints remain advisory and cannot guarantee discovery of purely conceptual interactions with no shared path, module or term. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t144-law-discovery-impact",
  "phase": "design",
  "examined": ["tests/lib/discovery.py:420", "tests/lib/affected.py:258", "tests/lib/watchdog.py:130", "docs/cascade/laws/context.md:6"],
  "laws": ["D1"],
  "interaction": "A retry plan modifies a retry module that depends on a ledger module guarded by a law shard, shares a path with an accepted cancellation spec, or references a regression command containing shell text.",
  "verdict": "clear",
  "reason": "D1 prompt budget is unaffected because seam.py is not modified. Tracing planned paths, module edges, static command tokens and required dispositions is this slice's own acceptance contract while keeping affected.py law selection unchanged.",
  "findings": []
}
```

## Contract

1. **Command and required inputs.** Add `bash tests/discovery.sh impact --plan [--head | --edge]`.
   Select snapshot worktree (`""`) by default, `HEAD` for `--head`, and the git index (`None`) for
   `--edge` (validating an edge entering `EXECUTE 05b <slug>`, matching `review --edge`).
   Resolve the active `05b` slice slug from the snapshot hop state (reject non-`05b` or invalid
   arguments with `usage:`). Required inputs — missing any of them fails closed with exit `1` and
   never yields a clean empty report:
   - valid hop-opening commit SHA (`base`, 40-hex from the committed `GENERATE 05b <slug>` opening
     on first-parent history, so committing the spec with dispositions during `GENERATE` does not
     churn `base` or `digest`; fail closed if no committed `HEAD` / opening exists);
   - readable `docs/cascade/envelope.md` and readable law registry via `tests/lib/laws.py`
     (duplicate law IDs fail closed);
   - slice plan section `## In scope this execute` in `docs/cascade/plans/05b-<slug>.md` (or, if
     absent, in `docs/cascade/05b-<slug>.md`) containing at least one backticked path-like token
     (non-empty, no whitespace, not starting with `-`, normalized with leading `./` stripped).
   Never execute any command extracted from a plan, spec, decision or regression file.
2. **Module dependency tracing and non-Gradle support.** Reuse `tests/lib/affected.py`
   (`module_map`, `owner`, `closure`, `module_of`) without changing `affected.py`'s existing
   selection output. When `./gradlew` is tracked in the snapshot or an active law uses `./gradlew`
   or `gradle`, compute the module map (materializing `snap` into a temporary directory for
   `--head`/`--edge` so unstaged edits never affect committed/staged checks).
   - For each planned path owned by module `M`, traverse both forward dependencies (`M -> dep`) and
     reverse dependents (`other -> M`) with cycle-safe visited sets so dependency cycles terminate.
   - Emit `confidence=dependency` rows (`rel=module-dependency`) for reached modules and trace laws,
     accepted specs, regressions and pending proposals anchored in those reached modules/directories.
   - If a non-doc planned path maps to no module when a Gradle map is present, emit an
     `confidence=unknown` row (`rel=unmapped-path`).
   - If no Gradle map is present (non-Gradle project) or `module_map` fails, emit a
     `confidence=unknown` row (`rel=missing-map`) explaining why and continue tracing all direct
     path matches and hints.
3. **Evidence sources and accepted-vs-draft separation.** Never infer acceptance from a filename.
   Classify prior `docs/cascade/05b-<other>.md` specs strictly from git truth:
   - `accepted` iff listed in `docs/cascade/envelope.md`'s signed `## Accepted artifacts` `<EDIT>`
     block OR accepted in `hop-state.md` / `envelope.md` git history (committed `EXECUTE 05b <other>`
     followed by a move to `NONE` or another slice, not a send-back to `GENERATE 05b <other>`).
   - If git history is shallow (`--is-shallow-repository == true`) and a prior spec is not listed in
     `Accepted artifacts`, emit a `confidence=unknown` row (`rel=ambiguous-status`) rather than
     guessing acceptance.
   - Otherwise classify it as `draft` (`confidence=hint`, `rel=draft-spec`).
   Trace planned paths and reached modules against:
   - **Laws & shards** (`tests/lib/laws.py`): direct path/module matches (`rel=law-path` /
     `rel=law-module`), global laws with no `path:` and no module (`rel=law-global`, `direct`),
     and reached-module laws (`rel=law-dependency`, `dependency`).
   - **Prior specs**: shared planned paths or reached module directories (extracting paths from the
     prior spec's `## Law discovery` `examined`/`evidence` and its plan's `## In scope this execute`).
     Accepted specs emit `direct` / `dependency` (`rel=accepted-spec`); drafts emit `hint` (`rel=draft-spec`).
   - **Locked decisions** (`envelope.md` `## Locked decisions` `<EDIT>` blocks) and **signed
     discovery decisions** (`docs/cascade/discovery-decisions.md`): direct path/scope matches emit
     `direct` (`rel=locked-decision` / `rel=discovery-decision`); keyword-only matches emit `hint`.
   - **Regression commands** (`docs/cascade/regress.md` `REGRESS:` lines, statically tokenized with
     `shlex`, never executed): direct path/module match emits `direct` (`rel=regression-command`);
     reached-module match emits `dependency` (`rel=regression-dependency`).
   - **Pending proposals** (reusing T143 `pending` projection on `snap`): unresolved findings whose
     `evidence` hits a planned path emit `direct` (`rel=pending-proposal`); reached module emits
     `dependency` (`rel=pending-dependency`).
   - **Text hints**: tracked docs under `docs/` (excluding this slice's own spec/plan/critique/oracle
     and already-matched specs) that share a non-trivial keyword (len >= 4) with planned path stems
     emit `confidence=hint` (`rel=text-hint`) — strictly advisory.
4. **Deterministic output, sorting, truncation and input digest.** Assign each row a stable ID
   `<PREFIX>-<8-hex>` (`IMP` for `direct`/`dependency`, `UNK` for `unknown`, `HNT` for `hint`)
   computed from `sha256(json([confidence, rel, source, target]))[:8]`. Sort rows deterministically
   by `(confidence_rank, rel, target, source, id)`. Cap rows at `MAX_IMPACT_ROWS` (100; configurable
   for testing only? No env bypass — keep fixed cap 100 and trigger truncation with >100 rows in
   tests!): if rows exceed 100, keep the first 100 sorted rows and append a `confidence=unknown`
   `rel=truncated` row. Compute a 64-hex `input_digest` over canonical JSON of
   `{version: 1, slice, base, planned_paths, rows}`. Print:
   - `IMPACT  slice=<slug>  base=<40-hex>  digest=<64-hex>  required=<R>  hints=<H>  unknowns=<U>`
   - `ROW     <id>  confidence=<...>  rel=<...>  source=<...>  target=<...>  reason=<...>`
5. **Review disposition gate.** In `review`, `review --head` and `review --edge`:
   - If the slice has a plan (`docs/cascade/plans/05b-<slug>.md` in `snap` or `## In scope this
     execute` in `docs/cascade/05b-<slug>.md`) OR the `## Law discovery` JSON includes `"impact"`,
     compute `impact` on the same `snap` and require an `"impact"` object with exact keys
     `{"digest", "dispositions"}`:
     - `digest` must equal the computed `impact` digest (stale digest fails closed).
     - Every `direct` and `dependency` row ID must appear in `dispositions` with
       `status in ("covered", "finding", "unrelated")` and concrete non-placeholder `reason`
       (`status == "finding"` requires non-empty `findings`; `status == "covered"` requires non-empty
       `laws` or concrete coverage explanation).
     - Every `unknown` row ID must appear in `dispositions` with `status == "scope_reviewed"` and
       concrete non-placeholder `reason`.
     - `hint` rows are advisory and optional; any disposition key not in the current impact report
       fails closed.
   - Slices without a plan and without `"impact"` (legacy/minimal T142/T143/T81 fixtures) keep
     existing T142/T143 review behavior unchanged.
   - Document `impact --plan` and review `impact` dispositions in `USAGE.md`.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t144_discovery_impact.sh |
|---|---|
| AC1 | In a synthetic multi-module Gradle repo (`gradlew-stub.py`), a retry plan reaches a ledger law/module through a dependency edge, an accepted prior cancellation spec through a shared path, a locked/discovery decision, a pending proposal, and a regression test through its `REGRESS:` command without executing a `touch EXECUTED` payload embedded in docs/regress.md. |
| AC2 | An unrelated document sharing only the word `ledger`/`retry` produces only an advisory `hint` row and cannot block review or force a proposal; a draft spec (not in `Accepted artifacts` or hop-state history) is separated from accepted specs as `draft-spec` (`hint`) and is not inferred accepted from its filename. |
| AC3 | Omitting a `direct`, `dependency`, or `unknown` row disposition, supplying a stale `impact.digest`, using a placeholder reason, claiming `status=finding` with empty `findings`, or supplying an unknown disposition key each block `review`, `review --head`, and `review --edge`; answering all required rows passes. |
| AC4 | Dependency cycles (`:a -> :b -> :a`) terminate cleanly with stable deterministic row IDs and ordering across repeated runs; >100 rows emit an explicit `truncated` unknown row requiring `scope_reviewed`. |
| AC5 | A non-Gradle project emits an explicit `missing-map` unknown row, completes cleanly once `scope_reviewed` is provided, and still enforces direct matches; a failing Gradle map or unmapped non-doc planned path or shallow-clone ambiguous spec status emits `unknown` rows; missing required inputs (missing plan, empty planned paths, missing envelope, duplicate laws) fail closed and never yield a clean empty report. |
| AC6 | Existing `tests/affected.sh` produces byte-identical output before and after installing the T144 pack, preserving full fallback when mapping fails; `D1` prompt budget and `tests/ac/t142_discovery.sh` / `tests/ac/t143_discovery_decisions.sh` stay green. |

## Exclusions

No execution diff impact (`impact --diff`, T145), no offline historical recurrence report
(`history`, T146), no nightly job (T147), no changes to `tests/lib/affected.py`'s existing
selection behavior, and no prompt-hook changes (D1 unchanged).
