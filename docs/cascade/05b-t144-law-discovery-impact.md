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
  Review -->|omitted, invalid or stale| Block[Block with missing row ID]
  Review -->|all required answered| Pass[Pass]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Surfaces dependent modules, shared-path accepted specs, regressions and pending proposals deterministically from git truth. | Authors must add an `impact` object with dispositions for direct, dependency and unknown rows in `## Law discovery`. |
| Separates accepted specs from drafts via signed artifacts and hop-state history, never filenames, and never executes extracted commands or linked laws during impact mapping. | Projects without Gradle (or with failing/diverged build maps) produce an `unknown` row requiring an explicit `scope_reviewed` disposition. |
| Runs Gradle module mapping in the repo root (verifying tracked build files match the snapshot on `--head`/`--edge`) so Stop, autopilot and pre-commit share one digest even when ignored local config files exist, while keeping `tests/affected.sh` unchanged. | Text hints remain advisory and cannot guarantee discovery of purely conceptual interactions with no shared path, module or term. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t144-law-discovery-impact",
  "phase": "design",
  "examined": ["tests/lib/discovery.py:439", "tests/lib/affected.py:266", "tests/lib/watchdog.py:132", "docs/cascade/laws/context.md:6"],
  "laws": ["D1"],
  "interaction": "Stop runs review on the worktree while autopilot runs review --head and pre-commit runs review --edge; a Gradle module map that differs between worktree and snapshot or an unstaged build-file edit could make one impact digest pass Stop and fail autopilot or pre-commit.",
  "verdict": "clear",
  "reason": "D1 prompt budget holds because seam.py is untouched. Contract 2 runs module_map in the repo root (preserving ignored local Gradle files across all three gates) and emits missing-map if tracked Gradle build files differ between the reviewed snapshot and disk; affected.py is not modified.",
  "findings": [],
  "impact": {
    "digest": "563f1b48d02d8c9739f9b5e39e1cdc2d8f52eb66e2b71249335b28188293ece6",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T144 reuses T143 discovery.py helpers with execute_laws=False and preserves tests/ac/t143_discovery_decisions.sh green."
      },
      "UNK-c798d22c": {
        "status": "scope_reviewed",
        "reason": "The pack repo is non-Gradle; all planned paths (discovery.py and USAGE.md) were reviewed manually against tests/lib and docs."
      },
      "UNK-6c4665c2": {
        "status": "scope_reviewed",
        "reason": "Only advisory text-hint rows over historical slice docs were truncated; all direct and unknown rows are preserved and dispositioned."
      }
    }
  }
}
```

## Contract

1. **Command and required inputs.** Add `bash tests/discovery.sh impact --plan [--head | --edge]`.
   Select snapshot worktree (`""`) by default, `HEAD` for `--head`, and the git index (`None`) for
   `--edge` (validating an edge entering `EXECUTE 05b <slug>`, matching `review --edge`).
   Resolve the active `05b` slice slug from the snapshot hop state (reject non-`05b` or invalid
   arguments with `usage:`). Required inputs — missing any of them fails closed with exit `1` and
   never yields a clean empty report:
   - valid `HEAD` commit (`base`: the committed `GENERATE 05b <slug>` opening commit on
     first-parent history so committing the spec with dispositions during `GENERATE` does not
     churn `base` or `digest`; in a shallow repository where the opening commit is truncated off
     history, `impact --plan` uses `HEAD` as `base` and emits an explicit `unknown`
     `rel=ambiguous-status` row while `review` keeps T142's fail-closed `due()` shallow check;
     a repo with no `HEAD` fails closed);
   - readable `docs/cascade/envelope.md` and readable law registry via `tests/lib/laws.py`
     (duplicate law IDs fail closed);
   - slice plan section `## In scope this execute` in `docs/cascade/plans/05b-<slug>.md` (or, if
     absent, in `docs/cascade/05b-<slug>.md`) containing at least one valid planned path token.
   A backticked token under `## In scope this execute` qualifies as a planned path only when it is
   non-empty, contains no whitespace, does not start with `-`, contains none of `():=*?{}`, and
   (after stripping leading `./`) either contains `/`, exists in `snap.files`, or has a file
   extension (`\.[A-Za-z0-9]{1,8}$`). Non-path identifiers such as `D1`, `owner`, or `validate()`
   are ignored; zero qualifying paths fail closed (`no planned paths`).
   Never execute any command extracted from a plan, spec, decision, regression file, or linked law
   during `impact --plan`.
2. **Module dependency tracing and non-Gradle support.** Reuse `tests/lib/affected.py`
   (`module_map`, `owner`, `closure`, `module_of`, `is_build_logic`) without modifying
   `tests/lib/affected.py`. When `./gradlew` is tracked in `snap` or an active law uses `./gradlew`
   or `gradle`, check snapshot/worktree parity of tracked Gradle build files (`is_build_logic(p)`
   or `p == "gradlew"`) when `snap.rev != ""`:
   - If any tracked Gradle build file in `snap` differs from disk (or is missing on disk), emit
     `confidence=unknown`, `rel=missing-map` explaining the build-file mismatch so unstaged build
     edits cannot forge a staged/committed map.
   - Otherwise run `affected.module_map(Path.cwd(), entries)` so ignored local files (such as
     `local.properties`) work consistently across Stop (`review`), autopilot (`--head`), and
     pre-commit (`--edge`).
   - For each planned path owned by module `M`, traverse both forward dependencies (`M -> dep`) and
     reverse dependents (`other -> M`) with cycle-safe visited sets so dependency cycles terminate.
   - Emit `confidence=dependency` rows (`rel=module-dependency`) for reached modules and trace laws,
     accepted specs, regressions and pending proposals anchored in those reached modules/directories.
   - If a non-doc planned path maps to no module when a Gradle map is present, emit
     `confidence=unknown`, `rel=unmapped-path`.
   - If no Gradle map is present (non-Gradle project) or `module_map` fails, emit
     `confidence=unknown`, `rel=missing-map` explaining why and continue tracing all direct path
     matches and hints.
3. **Evidence sources and accepted-vs-draft separation.** Never infer acceptance from a filename.
   Classify prior `docs/cascade/05b-<other>.md` specs strictly from git truth:
   - `accepted` iff listed in `docs/cascade/envelope.md`'s signed `## Accepted artifacts` `<EDIT>`
     block OR accepted in `hop-state.md` / `envelope.md` git history (committed `EXECUTE 05b <other>`
     followed by a move to `NONE` or another slice; a send-back `EXECUTE 05b <other> -> GENERATE 05b <other>`
     is NOT accepted).
   - If git history is shallow and a prior spec is not listed in `Accepted artifacts`, emit
     `confidence=unknown`, `rel=ambiguous-status` rather than guessing acceptance.
   - Otherwise classify it as `draft` (`confidence=hint`, `rel=draft-spec`).
   Trace planned paths and reached modules statically (zero command execution) against:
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
   - **Pending proposals** (static T143 projection on `snap` with `execute_laws=False`, never
     running `link_law` commands): unresolved findings whose `evidence` hits a planned path emit
     `direct` (`rel=pending-proposal`); reached module emits `dependency` (`rel=pending-dependency`).
     Tag critical pending rows with `critical` in `reason` and track their severity for gating.
   - **Text hints**: tracked docs under `docs/` (excluding this slice's own spec/plan/critique/oracle
     and already-matched specs) that share a non-trivial keyword (len >= 4) with planned path stems
     emit `confidence=hint` (`rel=text-hint`) — strictly advisory.
4. **Deterministic output, sorting, truncation and input digest.** Assign each row a stable ID
   `<PREFIX>-<8-hex>` (`IMP` for `direct`/`dependency`, `UNK` for `unknown`, `HNT` for `hint`)
   computed from `sha256(json([confidence, rel, source, target]))[:8]`. Sort rows deterministically
   by `(confidence_rank, rel, target, source, id)` with explicit
   `confidence_rank = {"direct": 0, "dependency": 1, "unknown": 2, "hint": 3}` so required rows
   always precede advisory `hint` rows. Cap at `MAX_IMPACT_ROWS = 100` sorted rows: if rows exceed
   100, keep the first 100 sorted rows (dropping trailing `hint` rows first) and append one
   `confidence=unknown`, `rel=truncated` row reporting the omitted count by confidence class.
   Compute a 64-hex `input_digest` over canonical JSON of `{version: 1, slice, base, planned_paths, rows}`.
   Print:
   - `IMPACT  slice=<slug>  base=<40-hex>  digest=<64-hex>  required=<R>  hints=<H>  unknowns=<U>`
   - `ROW     <id>  confidence=<...>  rel=<...>  source=<...>  target=<...>  reason=<...>`
5. **Review disposition gate.** In `review`, `review --head` and `review --edge`:
   - If the slice has a plan (`docs/cascade/plans/05b-<slug>.md` in `snap` or `## In scope this
     execute` in `docs/cascade/05b-<slug>.md`) OR the `## Law discovery` JSON includes `"impact"`,
     compute `impact` on the same `snap` and require an `"impact"` object with exact keys
     `{"digest", "dispositions"}`:
     - `digest` must equal the computed `impact` digest (stale digest fails closed).
     - Every `direct` and `dependency` row ID must appear in `dispositions` with
       `status in ("covered", "finding", "unrelated")` and concrete non-placeholder `reason`:
       - `status == "finding"` requires a `"subject"` field naming a finding `subject` present in
         this review's `findings`.
       - `status == "covered"` on a law row (`law-path`, `law-module`, `law-global`, `law-dependency`)
         requires that law ID to be listed in this review's `laws`.
       - On a critical `pending-proposal` / `pending-dependency` row, `status == "unrelated"` is
         rejected; it requires `status == "finding"` (linked via `"subject"`) or `status == "covered"`
         citing an active law in `laws`.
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
| AC1 | In a synthetic multi-module Gradle repo (requiring an ignored `local.properties` file across `review`, `--head` and `--edge`), a retry plan reaches a ledger law/module through a dependency edge, accepted prior specs (both via `## Accepted artifacts` and via `hop-state.md` `EXECUTE -> NONE` history), a locked decision, a signed `discovery-decision`, a pending proposal, and regression commands without executing `touch EXECUTED_*` payloads in docs, regressions, findings, or `link_law` checks. |
| AC2 | An unrelated document sharing only `ledger`/`retry` stays an advisory `text-hint`; an unaccepted draft spec AND a sent-back (`EXECUTE -> GENERATE`) spec stay `draft-spec` (`hint`) and are never inferred accepted from their filenames. |
| AC3 | Omitting a `direct`, `dependency`, or `unknown` disposition, supplying a stale `impact.digest`, using a placeholder reason, claiming `status=finding` without a matching `subject` in `findings`, claiming `status=covered` on a law row without citing it in `laws`, dismissing a critical `pending-proposal` as `unrelated`, or supplying an unknown disposition key block review; omitted/stale rejections are verified on `review`, `review --head`, and `review --edge`; answering all required rows passes all three. |
| AC4 | Dependency cycles (`:a -> :b -> :a`) terminate cleanly with byte-identical stable ordering and IDs; >100 rows drop trailing hints first without hiding required rows, emit a `truncated` unknown row, and require `scope_reviewed` for `truncated` in `review`. |
| AC5 | A non-Gradle project emits `missing-map`, requires `scope_reviewed`, and completes cleanly; failing Gradle map, diverged snapshot/worktree Gradle build files on `--head`/`--edge`, unmapped non-doc path, and shallow-clone history emit explicit `unknown` rows; missing required inputs (missing plan, plan containing only non-path tokens like `D1`/`validate()`, missing `envelope.md`, duplicate laws) fail closed and never yield a clean empty report. |
| AC6 | `tests/lib/affected.py` is unchanged from pre-T144 baseline, and on a real non-empty diff (`ledger/debit.py` edited) `tests/affected.sh` selects `D7` (affected) and `D8` (not affected) identically before and after T144 installation while preserving `mode: full` fallback on map failure. |

## Send-back 1

| Survivor | Killing check in `tests/ac/t144_discovery_impact.sh` |
|---|---|
| `254c943f` | AC3 runs `bash tests/discovery.sh impact --plan --edge` on the staged `EXECUTE 05b` edge and asserts matching `digest`. |
| `270a94d6` | AC1 adds accepted `docs/cascade/05b-ledger-dep.md` citing only `ledger/debit.py:1` (dependency hit, not direct path) and asserts `confidence=dependency rel=accepted-spec`. |
| `27df6fa7` | AC5b adds global law `D2` (no `path:` or module) in the non-Gradle repo and asserts `confidence=direct rel=law-global target=D2`. |
| `2913ac30` | AC3 tests non-dict `dispositions: []` in `review` and asserts rejection with `dispositions must be an object`. |
| `2ba3f37d` | AC1 adds prior spec `05b-gone-ev.md` citing `gone.txt:1` which is removed before `retry-job` opens, verifying `allow_missing=True` prevents crashing `impact --plan`. |
| `2e856fc2` | AC1 asserts exact `IMPACT` header `required`, `hints`, and `unknowns` counts against the emitted `ROW` lines. |
| `2eef2c86` | AC1 adds unrelated directory-scoped law `D10` (`path: web/`) and asserts `D10` is not matched as a direct/dependency row. |

## Exclusions

No execution diff impact (`impact --diff`, T145), no offline historical recurrence report
(`history`, T146), no nightly job (T147), no changes to `tests/lib/affected.py`, and no
prompt-hook changes (D1 unchanged).
