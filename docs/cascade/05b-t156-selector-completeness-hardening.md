# Spec — 05b t156-selector-completeness-hardening

## Before vs after

### Before

```mermaid
flowchart LR
  INV["regress.md grows\n(t146/t147/t150-t153/t155)\n& install.sh payload grows"] -->|"no inventory gate;\nselect_deps.json lags"| STALE["Unmapped regress checks &\nmissing installer edges (F01, F02)"]
  DOC["USAGE.md, .gitignore,\ndocs/cascade/*"] -->|"_is_doc() blanket skip;\nnarrow REPO_PATH_RE"| SKIP["Operational docs/config\nclassified docs-only / skipped (F02)"]
  DOT[".claude/hooks/*.py imports;\nmissing or SyntaxError dep"] -->|"lstrip('./') strips dot;\nmissing/SyntaxError -> []"| MISS["Hidden-dir import dropped;\nbroken dep looks excluded (F03)"]
  REN["git mv mapped -> unmapped;\ngit ls-files failure"] -->|"rename propagates matched;\nls-files rc ignored"| HIDE["Unmapped dest concealed;\nls-files error ignored (F04)"]
  CAT["src/billing/ + src/auth/\nor src/common/util.py"] -->|"split('/', 1)[0] == 'src'"| ISO["Multi-module & shared code\nmisclassified isolated-product (F05)"]
  TXT["test_select.py line-oriented stdout;\nindependent enforcement parsers"] -->|"shadow_val/val_escalate ignore\nmissing/malformed items;\nT8/T9, T12/T13 unlinked"| DRIFT["Partial stdout accepted (F07);\nshared blocks & orphans drift (F08)"]
```

### After

```mermaid
flowchart LR
  INV2["test_select.py --check-inventory\n+ tests/lint.sh pack-repo guard"] -->|"exact set equality for\nregress.md & enforcement.sh"| SYNC["Inventory drift fails lint\nimmediately (F01)"]
  DOC2["Narrow INERT_DOC_FILES = {'LICENSE'}\n+ non-cascade docs/*;\nexpanded REPO_PATH_RE + explicit deps"] -->|"USAGE.md / .gitignore /\ninstall_payload mapped"| EDGE["Operational docs/config trigger\ndependent checks or UNMAPPED (F02)"]
  DOT2["cand[2:] if cand.startswith('./');\nbase-snapshot fallback for deleted deps;\nmissing/SyntaxError -> unresolved"] -->|"fail closed to unknown"| SAFE["Hidden-dir imports resolved;\nmissing/broken deps -> unknown (F03)"]
  REN2["Independent coverage per path\n(no rename suppression);\ncheck ls-files return code"] -->|"unmapped dest -> UNMAPPED;\nls-files rc!=0 -> unproven"| HONEST["Both rename endpoints verified;\nworking-tree scan fails closed (F04)"]
  CAT2["Canonical ownership-aware\nclassify_category (owner key,\nshared segments, Gradle map)"] -->|"src/billing vs src/auth ->\nmulti-module; src/common -> multi-module"| ACCUR["Only true single-owner product\nchanges qualify isolated-product (F05)"]
  JSON2["Versioned --json + selection_digest;\nstrict reconciliation in shadow_val &\nval_escalate; shared parse_enforcement_inventory"] -->|"bad digest / missing live item /\norphan block -> fail closed"| RECON["All consumers agree on blocks,\nstatuses, and full inventory (F07, F08)"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Eliminates dependency-map staleness permanently (`F01`): `tests/lib/test_select.py --check-inventory` is enforced in `tests/lint.sh` (guarded to pack repos with `install.sh` + `regress.md` + `select_deps.json` so installed product repos stay clean). | Every new `REGRESS:` line or `enforcement.sh` check in the pack must be added to `tests/lib/select_deps.json` in the same slice before `lint.sh` passes. |
| Closes `USAGE.md`, `.gitignore`, and missing `install.sh` payload blind spots (`F02`) by replacing the blanket `_is_doc()` exemption with narrow `is_inert_doc()` (`LICENSE` and non-`docs/cascade/` files under `docs/`) and expanding `REPO_PATH_RE`. | Changes to root operational docs/configs without a dependency edge now emit `UNMAPPED` (forcing `unknown`/full) instead of being silently ignored. |
| Fixes `.claude/...` hidden-path import loss (`cand.lstrip("./")` -> prefix strip only) and fails closed to `unknown` on truly missing or `SyntaxError` dependency files while preserving deleted-file edge traversal via base-snapshot fallback (`F03`). | Broken syntax or missing paths in declared dependencies immediately escalate dependent checks to `unknown`. |
| Evaluates both rename endpoints independently (`F04`) and checks `git ls-files --others` return code in both `test_select.py` and `val_escalate.py`, preventing rename-to-unmapped concealment and silent untracked-file drops. | Explicitly supersedes `t150` AC2c (`tests/ac/t150_dependency_aware_test_selection.sh:277-284`) which previously asserted that renaming mapped `tests/isolated.sh` to unmapped `tests/isolated_renamed.sh` left `T1` excluded. |
| Replaces naive top-level directory `isolated-product` classification with ownership-aware `classify_category()` (`F05`): `src/billing/` + `src/auth/` and `src/common/` are `multi-module`, while single-owner `src/billing/` + `tests/test_billing.py` (or single-file `src/app.py`) remain `isolated-product`. | Shared helper segments (`common`, `shared`, `core`, `base`, `util`, `utils`, `infra`, `lib`) can no longer earn `isolated-product` eligibility. |
| Replaces brittle text scraping with versioned `--json` + `selection_digest` reconciliation across `test_select.py`, `shadow_val.py`, and standalone `val_escalate.py` (`F07`), and unifies `enforcement.sh` block parsing across `test_select.py` and `selective.py` (`F08`). | Any truncated, duplicate, bad-digest, or orphan-block output forces fail-closed `full`/`unknown` immediately. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t156-selector-completeness-hardening",
  "phase": "design",
  "examined": [
    "tests/lib/test_select.py:18",
    "tests/lib/test_select.py:62",
    "tests/lib/test_select.py:143",
    "tests/lib/test_select.py:216",
    "tests/lib/test_select.py:482",
    "tests/lib/select_deps.json:1",
    "tests/lint.sh:1",
    "tests/lib/shadow_val.py:98",
    "tests/lib/shadow_val.py:153",
    "tests/lib/val_escalate.py:55",
    "tests/lib/val_escalate.py:113",
    "tests/lib/selective.py:267",
    "tests/ac/t150_dependency_aware_test_selection.sh:277",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "Four cross-slice interactions govern this slice: (1) F04 explicitly supersedes T150 AC2c (tests/ac/t150_dependency_aware_test_selection.sh:277-284), which previously tested the rename-endpoint suppression behavior removed by F04; AC2c is updated to assert T2 is selected AND the unmapped rename destination emits UNMAPPED (making T1 unknown); (2) F01 adds --check-inventory to tests/lint.sh strictly behind a pack-repo guard (install.sh + docs/cascade/regress.md + tests/lib/select_deps.json) so installed product repos (enforcement T16/T23/T35) are unaffected, and registers t146, t147, t150-t153, and t155 (carried into regress.md by goal.sh reset) in select_deps.json; (3) F07/F05 keep val_escalate.py standalone with zero sibling imports (preserving T152's 3s subprocess timeout and external mutants) while reconciling test_select.py --json against both selection_digest and live enforcement/regress inventory; (4) D1 (.claude/hooks/seam.py, docs/cascade/skill-binding.md), tests/lib/affected.py (pinned to cc59ed4), and T153 OFF (docs/cascade/selective-acceptance.md absent) remain untouched.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) covers .claude/hooks/seam.py and docs/cascade/skill-binding.md, both untouched. tests/lib/affected.py stays untouched (verified against cc59ed4). The intentional supersession of T150 AC2c's rename-endpoint suppression assertion (closing Codex F04) is recorded explicitly under Decisions and IMP-4fef6274/IMP-9adfb13f; all other changes strictly strengthen completeness, parsing integrity, and fail-closed reconciliation without weakening any Layer 0-2 gate.",
  "findings": [],
  "impact": {
    "digest": "ee498edcb9f2d53ba526caeec109da772f967aca6564c49de730f08b0990e43b",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t143-law-discovery-decisions.md:1", "tests/lint.sh:1"],
        "reason": "T143 discovery decision checks in tests/lint.sh remain unchanged; lint.sh only adds the pack-repo --check-inventory guard."
      },
      "IMP-a3395866": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t144-law-discovery-impact.md:1", "tests/lint.sh:1"],
        "reason": "T144 impact checks in tests/lint.sh remain unchanged; no discovery.py edits in t156."
      },
      "IMP-5d389650": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t145-law-discovery-execution.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T145 gains explicit USAGE.md dependency coverage in select_deps.json (F02); execution-review logic is untouched."
      },
      "IMP-4814bb63": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t146-law-discovery-history.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T146 is registered as a complete regress record in select_deps.json (F01); history logic is untouched."
      },
      "IMP-305a98db": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t147-law-discovery-nightly.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T147 is registered in select_deps.json (F01) and .github/workflows/nightly.yml is added to install_payload (F02)."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t149-validator-runtime-telemetry.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T149 gains explicit USAGE.md and .gitignore dependencies in select_deps.json (F02); telemetry.py is untouched."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t150-dependency-aware-test-selection.md:1", "tests/ac/t150_dependency_aware_test_selection.sh:277"],
        "reason": "T150 test_select.py keeps its default text output contract and read-only guarantees while adding --json/--check-inventory and closing F01-F05/F07-F08; T150 AC2c is explicitly superseded to assert unmapped rename destinations emit UNMAPPED rather than suppressing them (F04)."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:1", "tests/lib/shadow_val.py:153"],
        "reason": "T151 shadow_val.py switches _run_select to reconcile test_select.py --json (F07) and delegates category classification to test_select.classify_category (F05); t151_shadow_validation.sh runs in the execute goal."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t152-validation-escalation.md:1", "tests/lib/val_escalate.py:113"],
        "reason": "T152 val_escalate.py remains standalone (zero sibling imports, bounded deadline), checks ls-files rc (F04), mirrors ownership-aware classification (F05), and reconciles test_select.py --json (F07); t152_validation_escalation.sh runs in the execute goal."
      },
      "IMP-3837483a": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t153-selective-acceptance.md:1", "tests/lib/selective.py:267"],
        "reason": "T153 stays shipped OFF (docs/cascade/selective-acceptance.md absent); selective.py reuses test_select.parse_enforcement_inventory in cmd_build_enforcement (F08) and t153_selective_acceptance.sh runs in the execute goal."
      },
      "IMP-d98a6cc7": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t155-shadow-escalation-hardening.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T155's slice_base + --extra-base diff union, negative safety evidence, and standalone val_escalate contracts are preserved intact; t155 is registered in select_deps.json and verified in the execute goal."
      },
      "IMP-9adfb13f": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:218", "tests/ac/t150_dependency_aware_test_selection.sh:277"],
        "reason": "Regress command t150_dependency_aware_test_selection.sh AC2c (:277-284) is aligned with F04's removal of rename-endpoint suppression (asserts T2 selected AND UNMAPPED on tests/isolated_renamed.sh turning T1 unknown); all other AC1-AC6 assertions stay intact and pass in the execute goal."
      },
      "UNK-9f35a2ff": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; inspected all callers of test_select.py, select_deps.json, lint.sh, shadow_val.py, val_escalate.py, and selective.py directly."
      },
      "UNK-abfe1e8f": {
        "status": "scope_reviewed",
        "reason": "158 trailing advisory text hints above the 100-row cap were truncated; all 12 required direct rows (T143-T153, T155 specs and regress.md:218) were inspected directly."
      }
    }
  }
}
```

## Decisions

1. **Supersession of `t150` AC2c rename-endpoint suppression (`F04`):** `t150_dependency_aware_test_selection.sh:277-284` previously tested the old behavior where renaming mapped `tests/isolated.sh` -> unmapped `tests/isolated_renamed.sh` propagated `matched_paths` onto the destination and left `T1` `excluded`. Under `F04`, both rename endpoints must be covered independently so a rename into an unmapped destination cannot conceal an unmapped path; AC2c is updated to assert `T2` is `selected` (`direct-dependency`) AND `UNMAPPED tests/isolated_renamed.sh` is emitted (turning `T1` to `unknown`).
2. **Pack-repo guard on `tests/lint.sh` (`F01`):** Installed product repositories receive `tests/lint.sh` and `tests/lib/select_deps.json` while keeping an empty `docs/cascade/regress.md`. Therefore `tests/lint.sh` runs `python3 -B "$ROOT/tests/lib/test_select.py" --root "$ROOT" --check-inventory` only when `install.sh`, `docs/cascade/regress.md`, and `tests/lib/select_deps.json` all exist in `$ROOT`.
3. **Standalone `val_escalate.py` preserved (`F05`/`F07`):** Per `t155` C8, `tests/lib/val_escalate.py` keeps zero sibling imports and calls `test_select.py --json` solely via bounded `_run(..., deadline)` subprocess so T152's 3-second timeout test and standalone external mutants remain green. `val_escalate.py` mirrors the small `is_inert_doc`, `_owner_key`, `_classify_category`, and live inventory check locally.
4. **Nightly advisory lead `lead:shared-file:c21b98c65391` on `tests/lib/test_select.py`:** `bash tests/discovery.sh nightly --min 2 --path tests/lib/test_select.py` surfaced 1 advisory shared-file lead (`2` slices, `0` properties). No new D# law is proposed in this slice because `test_select.py` is currently mid-hardening (`t155`–`t156`, still under Stage 11 Waiver W1, with `T153` OFF); after Option B lands, selector completeness and fail-closed properties will be evaluated for promotion once stabilized.
5. **Keep `T153` shipped OFF and `tests/lib/affected.py` untouched:** `docs/cascade/selective-acceptance.md` stays absent and `tests/lib/affected.py` stays byte-identical to `cc59ed4`.

## Design

### 1. Exact inventory equality & `--check-inventory` (`F01`, `F08`)
- `tests/lib/test_select.py` adds `--check-inventory` (returning `0` with `INVENTORY ok ...` on exact match, `1` with explicit `missing` / `extra` / `incomplete` / `enforcement block` diagnostics on stderr otherwise; anchor `return 1 if errs else 0`).
- Checks:
  1. `parse_enforcement_inventory(enf_text)` succeeds with zero structural errors (no orphan `t T#` calls before first header or outside a `# ---- T#` block, no empty header blocks, no duplicate `T#` IDs).
  2. Exact set equality between live `enforcement.sh` check IDs and `select_deps.json["enforcement"]` keys, every record having `complete is True`.
  3. Exact set equality between live `docs/cascade/regress.md` `REGRESS:` commands and `select_deps.json["regress"]` keys, every record having `complete is True`.
  4. Every `install_payload` entry and `shared_groups` member references valid existing paths / enforcement check IDs.
- `tests/lib/select_deps.json` adds complete records for `t146`, `t147`, `t150`, `t151`, `t152`, `t153`, and `t155` (carried into `docs/cascade/regress.md` at `EXECUTE` start via `goal.sh reset`), adds `["T8", "T9"]` and `["T12", "T13"]` to `shared_groups`, adds missing `install.sh` payload files (`.github/workflows/nightly.yml`, `docs/cascade/mutation-types.md`, `docs/cascade/skill-binding.md`, `.claude/settings.json`, `opencode.jsonc`, `docs/cascade/laws/README.md`, `.github/copilot-instructions.md`, `.cursor/rules/cascade.mdc`, `CLAUDE.md`, `GEMINI.md`), and adds explicit `USAGE.md`/`.gitignore` dependencies (`t145`: `USAGE.md`; `t149`: `USAGE.md`, `.gitignore`; `t150`/`t153`: `USAGE.md` where read/verified).
- `tests/lint.sh` invokes `python3 -B "$ROOT/tests/lib/test_select.py" --root "$ROOT" --check-inventory` inside `if [[ -f "$ROOT/install.sh" && -f "$ROOT/docs/cascade/regress.md" && -f "$ROOT/tests/lib/select_deps.json" ]]; then`.

### 2. Narrow inert docs & expanded path extraction (`F02`)
- Replace blanket `DOC_FILES` / `_is_doc()` in `tests/lib/test_select.py` (and mirrored in `val_escalate.py`) with:
  - `INERT_DOC_FILES = {"LICENSE"}` (red-twin anchor)
  - `is_inert_doc(path: str) -> bool`: returns `True` ONLY for `path in INERT_DOC_FILES` or `(path.startswith("docs/") and not path.startswith("docs/cascade/"))`.
  - Operational files (`USAGE.md`, `.gitignore`, `README.md`, `AGENTS.md`, `CONTROL-LINE.md`, `CLAUDE.md`, `GEMINI.md`, `CHANGELOG.md`, `docs/cascade/*`, `.cascade/*`) are NOT inert docs.
- Expand `REPO_PATH_RE` in `tests/lib/test_select.py` to also capture `docs/cascade/[A-Za-z0-9_./-]+`, `.github/[A-Za-z0-9_./-]+`, `.claude/settings\.json`, `.cursor/rules/[A-Za-z0-9_./-]+`, `opencode\.jsonc`, `USAGE\.md`, `\.gitignore`, `AGENTS\.md`, `CONTROL-LINE\.md`, `CLAUDE\.md`, `GEMINI\.md`.

### 3. Hidden-path imports, base-snapshot fallback & missing/unparseable deps (`F03`)
- In `_script_edges()` of `tests/lib/test_select.py`:
  - Fix `cand = cand.lstrip("./")` -> `cand = cand[2:] if cand.startswith("./") else cand` (red-twin anchor) so `.claude/hooks/*.py` relative imports keep their leading dot.
  - Accept optional `base_view: _RepoView | None` (resolved from the diff base commit when `rev is None`). When `view.read_text(rel)` is `None`:
    - If `base_view is not None` and `base_view.read_text(rel) is not None`, read from `base_view` so deleted files still expose their pre-deletion transitive edges (`t150` AC2b).
    - Otherwise (absent in both worktree and base snapshot), append `f"missing:{rel}"` to `unresolved` so dependent checks fail closed to `unknown` (`reason_type=unproven-scope`).
  - On Python `SyntaxError` in `ast.parse(text)`, append `f"syntax-error:{rel}"` to `unresolved` instead of silently returning `[]`.
  - Note: when resolving a file read from `base_view`, also check `base_view.file_exists(cand)` for candidate imports so deleted-directory/module imports still resolve.

### 4. Independent rename endpoints & `git ls-files` return-code guard (`F04`)
- Remove the rename-propagation loop (`for old_p, new_p in renames: ...`) from `tests/lib/test_select.py` so both `old_p` and `new_p` must be covered independently.
- Check `u.returncode != 0` on `git ls-files --others --exclude-standard -z` in both `tests/lib/test_select.py` (`_collect_diff`) and `tests/lib/val_escalate.py` (`_diff_paths`), returning unproven `"git ls-files failed"`.

### 5. Ownership-aware `isolated-product` classification (`F05`)
- Add `SHARED_SEGMENTS = {"common", "shared", "core", "base", "util", "utils", "infra", "lib"}` and `_owner_key(path: str) -> str` (red-twin anchor) in `tests/lib/test_select.py` (and mirrored in `tests/lib/val_escalate.py`):
  - For paths with `>= 3` slash-separated parts (`src/billing/ledger.py`), `_owner_key` returns `f"{parts[0]}/{parts[1]}"` (`src/billing`); for 2-part paths (`src/app.py`), returns `parts[0]` (`src`); for root files, returns the filename.
- Add `classify_category(root: str, changed: set[str], unproven: str) -> str` in `tests/lib/test_select.py` (called by `shadow_val.py`, mirrored in `val_escalate.py`):
  1. `unproven` or empty `changed` -> `"unknown"`.
  2. Any path matching `SHARED_PREFIXES` or `SHARED_EXACT` -> `"shared-infra"`.
  3. All paths satisfy `is_inert_doc(p)` -> `"docs-only"`.
  4. Non-inert paths all under `("tests/", "evals/")` -> `"tests-only"`.
  5. Separate product paths (`not p.startswith(("tests/", "evals/"))`) from co-located test paths (`p.startswith(("tests/", "evals/"))`):
     - If any product path starts with `("docs/cascade/", ".cascade/")` or is a root operational/config file (no `/`, e.g., `USAGE.md`, `.gitignore`, `README.md`, `AGENTS.md`) or contains any path segment in `SHARED_SEGMENTS` -> `"multi-module"`.
     - If `settings.gradle` or `settings.gradle.kts` exists in `root` (Gradle repo), use `affected.module_map`/`affected.owner` (in `test_select.py`; or Gradle module prefix in `val_escalate.py`) to compute owners; otherwise compute `{_owner_key(p) for p in prod_paths}`.
     - Return `"isolated-product"` iff `len(owners) == 1`, else `"multi-module"`.

### 6. Versioned `--json` output & strict reconciliation (`F07`)
- `tests/lib/test_select.py` adds `--json` emitting a deterministic JSON object:
  - `version`: `1`
  - `base`: `base_label`
  - `changed`: sorted list of changed paths
  - `category`: `classify_category(root, changed, unproven)`
  - `mode`: `"diff"` or `"full"`
  - `unproven`: string reason (empty when `"diff"`)
  - `unmapped`: sorted list of unmapped paths
  - `enforcement_blocks`: list of `{"header_line": int, "start": int, "end": int, "checks": [tid, ...]}`
  - `items`: list of `{"id", "kind", "status", "reason_type", "source", "reason"}`
  - `summary`: `{"total", "selected", "excluded", "unknown", "effective"}`
  - `selection_digest`: SHA-256 hex of canonical JSON (`sort_keys=True, separators=(",", ":")`) over `{version, base, mode, category, changed, unmapped, items}`.
- Both `shadow_val.py` (`_run_select`) and `val_escalate.py` (`_run_selector`) invoke `test_select.py --json` and strictly verify:
  1. `version == 1`, `mode in ("diff", "full")`, valid `summary` counts matching `items`.
  2. Every item has valid `kind in ("enforcement", "regress")`, valid `status in ("selected", "excluded", "unknown")`, non-empty `id`, and unique `(kind, id)`.
  3. Recomputed `selection_digest` matches `obj["selection_digest"]`.
  4. The set of `(kind, id)` in `items` exactly matches the live inventory parsed from `tests/enforcement.sh` and `docs/cascade/regress.md` (no missing/truncated or extra fabricated items).
  - On any mismatch, parse error, non-zero exit, or timeout: `val_escalate.py` emits `unproven-scope` (`decision="full"`); `shadow_val.py` falls back to `mode="full"`, `category="unknown"`, and marks every live inventory item `unknown`.

### 7. Unified enforcement block inventory (`F08`)
- Add `parse_enforcement_inventory(text: str | None) -> tuple[int, list[dict], list[dict], list[str]]` in `tests/lib/test_select.py`:
  - Returns `(header_end, checks, blocks, errors)`.
  - Each `# ---- T#...` header starts a block ending at the next `# ---- T#` header or `if [[ "$fail" -ne 0 ]]` footer.
  - Detects and records errors for: any `t T#` call before the first header or after the footer (`orphan-t-call`), any header block with zero `t T#` calls (`empty-block`), and any duplicate `T#` ID (`duplicate-check`).
  - Automatically links all `T#` IDs inside the same block as shared-block peers (`block_members`): in `test_select.py`, after initial check evaluation, if any member of a block is `selected` or `unknown`, promote all peer `excluded` checks in that block to `selected` (`reason_type=direct-dependency`, `reason=shared enforcement block with <peer>`) via loop anchor `for gid in block_members:` (red-twin anchor).
  - If `errors` is non-empty, `test_select.py` fails closed to `mode="full"` (all checks `unknown`, `unproven=errors[0]`).
- `tests/lib/selective.py` `cmd_build_enforcement` imports `test_select.parse_enforcement_inventory` and fails closed (returns `1`) if `errors` is non-empty or `blocks` is empty, emitting `NOT_RUN` only when every check in a block is in `exc_set`.

## Acceptance criteria

- **AC1 (`F01`)**: Live pack passes `test_select.py --check-inventory`; `select_deps.json` contains complete entries for `t146`, `t147`, `t150`, `t151`, `t152`, `t153` (and `t155` on execute); missing or extra stale entries fail `--check-inventory`; regress drift fails real `bash tests/lint.sh` on a pack clone; external red twin disabling `--check-inventory` failure passes silently on drifted inventory.
- **AC2 (`F02`)**: `select_deps.json` `install_payload` includes `.github/workflows/nightly.yml`, `docs/cascade/mutation-types.md`, `docs/cascade/skill-binding.md`, `.claude/settings.json`, `opencode.jsonc`; editing `USAGE.md` selects `t145` & `t149` (never `docs-only`); editing `.gitignore` selects `t149` (never `docs-only`); unmapped `USAGE.md` emits `UNMAPPED` (`excluded=0`); external red twin adding `USAGE.md` to `INERT_DOC_FILES` suppresses `UNMAPPED`.
- **AC3 (`F03`)**: Editing `.claude/hooks/helper_h.py` selects `T3` via `indirect-dependency` from `.claude/hooks/consumer_h.py`; `SyntaxError` in transitive dep marks `T3` `unknown`; truly missing dep marks `T3` `unknown`; deleted intermediate dep falls back to base snapshot and keeps `T3` `selected`; external red twin restoring `cand.lstrip("./")` breaks `.claude/hooks/` indirect resolution.
- **AC4 (`F04`, `F05`)**: Renaming mapped `src/billing/ledger.py` -> unmapped `src/unmapped_dest/ledger.py` emits `UNMAPPED` on destination (`excluded=0`); `src/billing/` + `src/auth/` -> `multi-module`; `src/common/util.py` -> not `isolated-product`; `src/billing/` + `tests/test_billing.py` -> `isolated-product`; `docs/cascade/goal.md` -> not `docs-only`; `docs/notes/readme.md` -> `docs-only`; `git ls-files` exit 128 fails closed in both `test_select.py` and `val_escalate.py`; external red twin reverting `_owner_key` to `path.split("/", 1)[0]` misclassifies `src/billing/` + `src/auth/` as `isolated-product`.
- **AC5 (`F07`, `F08`)**: `--json` exposes versioned schema (`version=1`, `selection_digest`, `enforcement_blocks`, `items`, `summary`); shared block `# ---- T1 / T2` selects `T2` when `T1`'s dep changes while `T3` stays `excluded`; orphan `t T99` outside header block fails closed in both `test_select.py` and `selective.py build-enforcement`; both valid-digest partial JSON (missing live items) AND tampered-digest full JSON are rejected by both `val_escalate.py` (`unproven-scope`) and `shadow_val.py` (`mode=full`, all 5 `unknown`); external red twin disabling `block_members` promotion leaves `T2` `excluded`.
- **AC6**: `docs/cascade/selective-acceptance.md` remains absent (`T153` OFF), `tests/lib/affected.py` matches `cc59ed4`, `D1` is green, and `bash tests/lint.sh` is clean.

## Kill map

| AC | What it kills | Oracle location |
|---|---|---|
| AC1 | Missing/stale `select_deps.json` inventory records, missing `--check-inventory` exit-code failure (external red twin), missing `lint.sh` inventory gate | `tests/ac/t156_selector_completeness_hardening.sh:148-202` |
| AC2 | Missing `install_payload` shipped files, unmapped `USAGE.md`/`.gitignore`, blanket `docs-only` exemption for operational docs (external red twin on `INERT_DOC_FILES`) | `tests/ac/t156_selector_completeness_hardening.sh:206-266` |
| AC3 | Leading-dot stripping on `.claude/...` imports (external red twin on `cand.lstrip("./")`), silent empty edges on `SyntaxError` or truly missing dep, missing base-snapshot fallback on deleted dep | `tests/ac/t156_selector_completeness_hardening.sh:270-333` |
| AC4 | Rename-to-unmapped destination concealment, ignored `git ls-files` non-zero rc in `test_select.py` and `val_escalate.py`, naive top-level-dir `isolated-product` classification (external red twin on `_owner_key`), shared-segment or operational-doc misclassification | `tests/ac/t156_selector_completeness_hardening.sh:337-423` |
| AC5 | Missing `--json` fields / `selection_digest`, unlinked multi-check enforcement blocks (external red twin on `for gid in block_members:`), accepted orphan `t`-calls in `test_select.py`/`selective.py`, accepted partial-inventory or tampered-digest selector JSON in `val_escalate.py` and `shadow_val.py` | `tests/ac/t156_selector_completeness_hardening.sh:427-527` |
| AC6 | Accidental `T153` activation (`selective-acceptance.md`), unintended `affected.py` edits, `D1` context budget regressions, `lint.sh` failures | `tests/ac/t156_selector_completeness_hardening.sh:531-541` |
