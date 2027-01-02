# Spec — 05b t156-selector-completeness-hardening

## Before vs after

### Before

```mermaid
flowchart LR
  INV["regress.md grows\n(t146/t147/t150-t153/t155)\n& install.sh payload grows"] -->|"no inventory gate;\nselect_deps.json lags"| STALE["Unmapped regress checks &\nmissing installer edges (F01, F02)"]
  DOC["USAGE.md, .gitignore,\ndocs/cascade/*"] -->|"_is_doc() blanket skip;\nnarrow REPO_PATH_RE"| SKIP["Operational docs/config\nclassified docs-only / skipped (F02)"]
  DOT[".claude/hooks/*.py imports;\nmissing or SyntaxError dep"] -->|"lstrip('./') strips dot;\nmissing/SyntaxError -> []"| MISS["Hidden-dir import dropped;\nbroken dep looks excluded (F03)"]
  REN["git mv mapped -> unmapped;\ngit ls-files / diff -U0 fail"] -->|"rename propagates matched;\ngit rc ignored"| HIDE["Unmapped dest concealed;\ngit scan error ignored (F04)"]
  CAT["src/billing/ + src/auth/,\nsrc/features/a + b, src/common/"] -->|"split('/', 1)[0] == 'src';\nall tests/* discarded"| ISO["Multi-module, shared code &\ncross-owner tests isolated (F05)"]
  TXT["test_select.py line-oriented stdout;\nindependent enforcement parsers"] -->|"shadow_val/val_escalate ignore\nmissing/stale items; eager import;\nindented T23/T24 split"| DRIFT["Partial/stale stdout accepted (F07);\nshared blocks & orphans drift (F08)"]
```

### After

```mermaid
flowchart LR
  INV2["test_select.py --check-inventory\n+ tests/lint.sh pack-repo guard\n(independent of governed inputs)"] -->|"exact set equality for\nregress.md & enforcement.sh;\npattern-aware payload check"| SYNC["Inventory drift or missing map\nfails lint immediately (F01)"]
  DOC2["Narrow INERT_DOC_FILES = {'LICENSE'}\n+ non-cascade docs/*;\nbounded REPO_PATH_RE + explicit deps"] -->|"USAGE.md / .gitignore /\n11 install_payload files mapped"| EDGE["Operational docs/config trigger\ndependent checks or UNMAPPED (F02)"]
  DOT2["cand[2:] if cand.startswith('./');\nrelative/dotted imports + multi-base\nsnapshot fallback; missing/SyntaxError -> unknown"] -->|"fail closed to unknown;\npreserve deleted-dep edges"| SAFE["Hidden-dir & deleted-dep edges\nresolved; broken deps -> unknown (F03)"]
  REN2["Independent coverage per path\n(no rename suppression);\ncheck ls-files & diff -U0 rc"] -->|"unmapped dest -> UNMAPPED;\ngit rc!=0 -> unproven"| HONEST["Both rename endpoints verified;\nall git scans fail closed (F04)"]
  CAT2["Canonical ownership-aware\nclassify_category (dirname owner,\nshared segments, co-located tests,\nGradle owner parity)"] -->|"deep pkgs, shared segments &\ncross-owner tests -> multi-module"| ACCUR["Only true single-owner product\nchanges qualify isolated-product (F05)"]
  JSON2["Versioned --json + payload_digest;\nstrict context+inventory reconciliation;\nshadow fail-open; col-0 fixed-point\nparse_enforcement_inventory"] -->|"bad digest / stale diff / missing\nitem / orphan block -> fail closed"| RECON["All consumers agree on blocks,\nstatuses, context & inventory\n(F07, F08; receipt digest intact)"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Eliminates dependency-map staleness permanently (`F01`, `C1`, `C9`, `C10`): `tests/lib/test_select.py --check-inventory` is enforced in `tests/lint.sh` whenever the repo is identified as the BDD pack (via `install.sh` pack marker + `tests/ac/`, independent of whether `select_deps.json` or `regress.md` exists so deleting either fails lint). | Every `REGRESS:` line currently in `docs/cascade/regress.md` (including `t155` carried in at `t156` EXECUTE reset; `t156` itself enters when carried out in `t157`) and every `enforcement.sh` check must be registered in `tests/lib/select_deps.json` before `lint.sh` passes. |
| Closes `USAGE.md`, `.gitignore`, and all 11 missing `install.sh` payload files (`docs/cascade/envelope.md` included) (`F02`, `C11`–`C13`) using narrow `is_inert_doc()`, bounded `REPO_PATH_RE`, and pattern-aware wildcard (`tests/*`) / directory (`tests/lib/`) handling. | Operational docs/configs without a dependency edge now emit `UNMAPPED` (forcing `unknown`/full) instead of being silently skipped; shell-extracted paths are only followed when present in current view or base snapshots so synthetic test fixture strings do not create false unknowns. |
| Fixes `.claude/...` hidden-path import loss, adds relative (`from . import mod`) and dotted Python import resolution, supports multi-base (`A..B`, `--extra-base`) deleted-dep snapshot fallback, and fails closed to `unknown` on missing declared/relative deps, `SyntaxError`, or git snapshot read errors (`F03`, `C5`, `C6`, `C14`, `C15`). | Broken syntax or missing declared/local-relative dependencies immediately escalate dependent checks to `unknown`. |
| Evaluates both rename endpoints independently and checks return codes on both `git ls-files --others` and `_changed_hunks` `git diff -U0` (`F04`, `C7`, `C8`, `C25`). | Explicitly supersedes `t150` AC2c (`tests/ac/t150_dependency_aware_test_selection.sh:283-290`, specifically `:285,288-289`) which previously asserted that renaming mapped `tests/isolated.sh` to unmapped `tests/isolated_renamed.sh` left `T1` excluded. |
| Replaces naive top-level directory `isolated-product` classification with ownership-aware `classify_category()` across `test_select.py`, `shadow_val.py`, and standalone `val_escalate.py` (`F05`, `C16`), handling deep nesting (`os.path.dirname`), shared segments, co-located vs cross-owner test paths, and Gradle module parity. | Deeply nested multi-directory changes, shared-segment changes, unowned Gradle files, and cross-owner test edits conservatively classify as `multi-module`. |
| Replaces brittle text scraping with versioned `--json` + `payload_digest` reconciliation bound to live inventory and independently resolved diff context (`F07`, `C17`–`C21`), preserves `val_escalate.py`'s existing receipt `selection_digest` and `shadow_val.py`'s fail-open guarantee, and unifies column-zero `parse_enforcement_inventory` with fixed-point peer/`after` propagation across `test_select.py` and `selective.py` (`F08`, `C4`, `C22`, `C23`). | Any truncated, stale-context, duplicate, bad-digest, or orphan-block output forces fail-closed `full`/`unknown` immediately. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t156-selector-completeness-hardening",
  "phase": "design",
  "examined": [
    "tests/lib/test_select.py:18",
    "tests/lib/test_select.py:62",
    "tests/lib/test_select.py:95",
    "tests/lib/test_select.py:143",
    "tests/lib/test_select.py:216",
    "tests/lib/test_select.py:482",
    "tests/lib/select_deps.json:1",
    "tests/lint.sh:1",
    "tests/lib/shadow_val.py:16",
    "tests/lib/shadow_val.py:98",
    "tests/lib/shadow_val.py:153",
    "tests/lib/val_escalate.py:55",
    "tests/lib/val_escalate.py:113",
    "tests/lib/val_escalate.py:469",
    "tests/lib/selective.py:267",
    "tests/ac/t150_dependency_aware_test_selection.sh:283",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "Four cross-slice interactions govern this slice: (1) F04 explicitly supersedes T150 AC2c (tests/ac/t150_dependency_aware_test_selection.sh:283-290, specifically :285,288-289 while preserving AC2b :273-281 and T2 direct-dependency :286-287); AC2c is updated to assert T2 is selected AND UNMAPPED tests/isolated_renamed.sh turns T1 to unknown; (2) F01 enforces --check-inventory in tests/lint.sh whenever the repo is identified as the BDD pack (install.sh pack marker + tests/ac/, independent of governed inputs) so missing map/regress fails lint while installed product repos are unaffected, registering t146, t147, t150-t153, and t155 (carried into regress.md by goal.sh reset; t156 itself registers when carried out in t157); (3) F07/F05 keep val_escalate.py standalone with zero sibling imports and preserve its receipt selection_digest contract (using payload_digest for selector transport), while guarding shadow_val.py imports/context for fail-open fallback; (4) D1 (.claude/hooks/seam.py, docs/cascade/skill-binding.md), tests/lib/affected.py (byte-identical to cc59ed4), and T153 OFF (docs/cascade/selective-acceptance.md absent) remain untouched.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) covers .claude/hooks/seam.py and docs/cascade/skill-binding.md, both untouched. tests/lib/affected.py stays byte-identical to cc59ed4. The intentional supersession of T150 AC2c's rename-endpoint suppression assertion (:288-289, closing Codex F04) is recorded explicitly under Decisions and IMP-4fef6274/IMP-9adfb13f; all other changes strictly strengthen completeness, parsing integrity, fail-open resilience, and fail-closed reconciliation without weakening any Layer 0-2 gate.",
  "findings": [],
  "impact": {
    "digest": "04e9bcbe1766ea1b6cafc03d2847a20a5c45e2d68e25f096a1e115e32593da98",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t143-law-discovery-decisions.md:1", "tests/lint.sh:1"],
        "reason": "T143 discovery decision checks in tests/lint.sh remain unchanged; lint.sh only adds the pack-repo --check-inventory gate."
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
      "IMP-dfd06c9c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t148-discovery-exempt-rename.md:1", "tests/lib/select_deps.json:1145"],
        "reason": "T148 is already registered in select_deps.json and remains green; t156 does not touch discovery.py."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t149-validator-runtime-telemetry.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T149 gains explicit USAGE.md and .gitignore dependencies in select_deps.json (F02); telemetry.py is untouched."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t150-dependency-aware-test-selection.md:1", "tests/ac/t150_dependency_aware_test_selection.sh:283"],
        "reason": "T150 test_select.py keeps its default text output contract and read-only guarantees while adding --json/--check-inventory and closing F01-F05/F07-F08; T150 AC2c (:285,288-289) is explicitly superseded to assert unmapped rename destinations emit UNMAPPED rather than suppressing them (F04)."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:1", "tests/lib/shadow_val.py:153"],
        "reason": "T151 shadow_val.py guards selector imports/context for fail-open fallback (C21), reconciles test_select.py --json (F07), and delegates category classification to test_select.classify_category (F05); t151_shadow_validation.sh runs in the execute goal."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t152-validation-escalation.md:1", "tests/lib/val_escalate.py:113"],
        "reason": "T152 val_escalate.py remains standalone (zero sibling imports, bounded deadline), preserves its receipt selection_digest contract (C20), checks ls-files rc (F04), mirrors ownership-aware classification with Gradle/co-located-test parity (F05), and reconciles test_select.py --json (F07); t152_validation_escalation.sh runs in the execute goal."
      },
      "IMP-3837483a": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t153-selective-acceptance.md:1", "tests/lib/selective.py:267"],
        "reason": "T153 stays shipped OFF (docs/cascade/selective-acceptance.md absent); selective.py adds build_enforcement_script using test_select.parse_enforcement_inventory (F08) and t153_selective_acceptance.sh runs in the execute goal."
      },
      "IMP-d98a6cc7": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t155-shadow-escalation-hardening.md:1", "tests/lib/select_deps.json:1"],
        "reason": "T155's slice_base + --extra-base diff union, negative safety evidence, and standalone val_escalate contracts are preserved intact; t155 (carried into regress.md by goal.sh reset) is registered in select_deps.json and verified in the execute goal."
      },
      "IMP-9adfb13f": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:218", "tests/ac/t150_dependency_aware_test_selection.sh:283"],
        "reason": "Regress command t150_dependency_aware_test_selection.sh AC2c (:283-290, specifically :285,288-289) is aligned with F04's removal of rename-endpoint suppression while preserving AC2b (:273-281) and T2 direct-dependency (:286-287); all AC1-AC6 assertions pass in the execute goal."
      },
      "UNK-9f35a2ff": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; inspected all callers of test_select.py, select_deps.json, lint.sh, shadow_val.py, val_escalate.py, and selective.py directly."
      },
      "UNK-abfe1e8f": {
        "status": "scope_reviewed",
        "reason": "135 trailing advisory text hints above the 100-row cap were truncated; all 13 required direct rows (T143-T153, T155 specs and regress.md:218) were inspected directly."
      }
    }
  }
}
```

## Decisions

1. **Inventory registration boundary for `t155` vs `t156` (`C1`):** At `EXECUTE 05b t156` start, `bash tests/goal.sh reset` carries `bash tests/ac/t155_shadow_escalation_hardening.sh` into `docs/cascade/regress.md`. Under `F01`'s exact set equality, `tests/lib/select_deps.json` registers every command present in `docs/cascade/regress.md` (`t146`, `t147`, `t150`–`t153`, and `t155`). Because `t156` itself is the active slice (in `goal.md`, not yet in `regress.md`), `t156` is NOT registered in `select_deps.json` yet; `tests/lint.sh --check-inventory` will mechanically require `t156` to be added in `t157` the moment `goal.sh reset` carries `t156` into `regress.md`.
2. **Supersession of `t150` AC2c rename-endpoint suppression (`F04`, `C25`):** `tests/ac/t150_dependency_aware_test_selection.sh:283-290` previously tested the old behavior where renaming mapped `tests/isolated.sh` -> unmapped `tests/isolated_renamed.sh` propagated `matched_paths` onto the destination and left `T1` `excluded` (`:288-289`). Under `F04`, both rename endpoints must be covered independently; AC2c preserves AC2b (`:273-281`) and `T2`'s direct-dependency assertion (`:286-287`), captures `unm2c` from `parse_select` (`:285`), and asserts `"tests/isolated_renamed.sh" in unm2c` and `T1["status"] == "unknown"` (`:288-289`).
3. **Pack-repo guard on `tests/lint.sh` (`F01`, `C9`):** Installed product repos copy `tests/lint.sh`, `tests/lib/select_deps.json`, and may own an unrelated root `install.sh`. Therefore `tests/lint.sh` identifies the BDD pack repo independently of governed inputs via `[[ -f "$ROOT/install.sh" && -d "$ROOT/tests/ac" ]] && grep -q 'Wire this pack into a product repo' "$ROOT/install.sh"` and then UNCONDITIONALLY invokes `python3 -B "$ROOT/tests/lib/test_select.py" --root "$ROOT" --check-inventory` — so deleting `select_deps.json` or `regress.md` in the pack repo fails `lint.sh`, while installed product repos skip the pack-inventory check cleanly.
4. **Standalone `val_escalate.py`, receipt `selection_digest` preservation, and `shadow_val.py` fail-open (`F05`/`F07`, `C20`, `C21`):** `val_escalate.py` keeps zero sibling imports and calls `test_select.py --json` strictly via bounded `_run(..., deadline)` subprocess. Selector transport uses `payload_digest` so `val_escalate.py`'s existing provenance receipt `selection_digest` (commit + worktree_fp + selector_version + selected/excluded IDs, consumed by `selective.py`) stays unchanged. `shadow_val.py` guards `import test_select` and context resolution inside try/except with a local fallback inventory parser so broken/missing selector code always fails open to `mode="full"`, `category="unknown"`, and `unknown` items.
5. **Nightly advisory lead `lead:shared-file:c21b98c65391` on `tests/lib/test_select.py`:** `bash tests/discovery.sh nightly --min 2 --path tests/lib/test_select.py` surfaced 1 advisory shared-file lead (`2` slices, `0` properties). No new D# law is proposed in this slice because `test_select.py` is mid-hardening under Stage 11 Waiver W1 (`t155`–`t156`, `T153` OFF).
6. **Keep `T153` shipped OFF and `tests/lib/affected.py` byte-identical to `cc59ed4` (`C26`).**

## Design

### 1. Exact inventory equality & `--check-inventory` (`F01`, `F08`, `C1`, `C9`–`C11`)
- `tests/lib/test_select.py` adds `--check-inventory` (returning `0` with `INVENTORY ok ...` on exact match, `1` with explicit diagnostics on stderr otherwise; anchor `return 1 if errs else 0`).
- Checks:
  1. `docs/cascade/regress.md`, `tests/enforcement.sh`, and `tests/lib/select_deps.json` all exist and parse cleanly.
  2. `parse_enforcement_inventory(enf_text)` succeeds with zero structural errors (`orphan-t-call`, `empty-block`, `duplicate-check`).
  3. Exact set equality between live `enforcement.sh` check IDs and `select_deps.json["enforcement"]` keys, every record having `complete is True`.
  4. Exact set equality between live `docs/cascade/regress.md` `REGRESS:` commands and `select_deps.json["regress"]` keys, every record having `complete is True`.
  5. Pattern-aware validation (`C11`) of `install_payload`: trailing `/` requires an existing directory, trailing `/*` requires an existing parent directory with at least one file, literal path requires an existing file.
  6. Every `shared_groups` member references a valid live enforcement check ID.
- `tests/lib/select_deps.json` registers `t146`, `t147`, `t150`, `t151`, `t152`, `t153`, and `t155` (carried into `regress.md` by `goal.sh reset`), adds `["T8", "T9"]` and `["T12", "T13"]` to `shared_groups`, adds all 11 missing `install.sh` payload files (`docs/cascade/envelope.md`, `.github/workflows/nightly.yml`, `docs/cascade/mutation-types.md`, `docs/cascade/skill-binding.md`, `.claude/settings.json`, `opencode.jsonc`, `docs/cascade/laws/README.md`, `.github/copilot-instructions.md`, `.cursor/rules/cascade.mdc`, `CLAUDE.md`, `GEMINI.md`), and adds explicit `USAGE.md`/`.gitignore` dependencies (`t145`: `USAGE.md`; `t149`: `USAGE.md`, `.gitignore`; `t150`/`t153`: `USAGE.md` where read/verified).
- `tests/lint.sh` runs `--check-inventory` unconditionally whenever `[[ -f "$ROOT/install.sh" && -d "$ROOT/tests/ac" ]] && grep -q 'Wire this pack into a product repo' "$ROOT/install.sh"`.

### 2. Narrow inert docs & bounded path extraction (`F02`, `C11`–`C13`)
- Replace blanket `DOC_FILES` / `_is_doc()` in `tests/lib/test_select.py` (and mirrored in `val_escalate.py`) with:
  - `INERT_DOC_FILES = {"LICENSE"}` (red-twin anchor)
  - `is_inert_doc(path: str) -> bool`: returns `True` ONLY for `path in INERT_DOC_FILES` or `(path.startswith("docs/") and not path.startswith("docs/cascade/"))`.
  - Per-hop runtime bookkeeping files (`HOP_BOOKKEEPING = {"docs/cascade/goal.md", "docs/cascade/hop-state.md", "docs/cascade/shadow-evidence.jsonl", "docs/cascade/shadow-resolutions.md"}`) are NOT inert docs (editing `goal.md` alone stays `multi-module`, never `docs-only`), but when edited alongside real product/test paths on an `EXECUTE` hop they do not emit false `UNMAPPED` or downgrade `isolated-product` to `multi-module` (preserving `t151`–`t155`).
- Expand `REPO_PATH_RE` with clean path boundaries `(?<![A-Za-z0-9_./-])...(?![A-Za-z0-9_./-])` to capture doc/config/workflow paths (`docs/cascade/...`, `.github/...`, `.claude/settings.json`, `.cursor/rules/...`, `opencode.jsonc`, `USAGE.md`, `.gitignore`, `AGENTS.md`, `CONTROL-LINE.md`, `CLAUDE.md`, `GEMINI.md`), AFTER normalizing recognized root-variable prefixes (`re.sub(r'\$(?:\{[A-Za-z_][A-Za-z0-9_]*\}|[A-Za-z_][A-Za-z0-9_]*)/', ' ', ln)`) so `$ROOT/tests/lib/helper_b.sh` and `"${ROOT}/tests/lib/leaf_c.py"` continue to match (`C3`).
- Shell-extracted `REPO_PATH_RE` edges are only added when the extracted path exists in `view` OR any `base_view` (`C12`, `C10`), preventing synthetic fixture strings inside test scripts from generating false `missing:` unknowns while keeping real repo files and deleted repo files tracked.
- `_follow_deps` treats both trailing `/` and trailing `/*` as pattern dependencies (`if cur.endswith(("/", "/*")): continue`) so wildcards like `tests/*` in `install_payload` never trigger false missing-file errors (`C11`).

### 3. Hidden-path imports, relative/dotted imports, multi-base fallback & missing/unparseable deps (`F03`, `C5`, `C6`, `C14`, `C15`)
- In `_RepoView`: check `git ls-tree` return code on initialization (setting `tree_error = True` and `_tree_files = None` on non-zero rc so failed tree enumeration is never confused with an empty snapshot, `C5`), and track `read_error` when a file is in `_tree_files` but `git show` fails (distinguishing real git read failure from genuine deletion, `C15`).
- In `_collect_diff`: return `base_revs: list[str]` (`[a]` for `A..B`, `[base]` or `[base, extra_base]` for worktree diff) so `_follow_deps` and `_script_edges` receive `base_views = [_RepoView(root, r) for r in base_revs]` (`C15`, `C5`).
- In `_script_edges(view, rel, install_payload, base_views, declared=False)`:
  - If `view.tree_error` or any `bv.tree_error` is `True`, append `f"snapshot-error:{rel}"` to `unresolved` immediately (`C5`).
  - Fix `cand = cand.lstrip("./")` -> `cand = cand[2:] if cand.startswith("./") else cand` (red-twin anchor) so `.claude/hooks/*.py` keeps its leading dot.
  - Read `rel` from `view`; if `None`, check each `bv` in `base_views` in order (deleted-file snapshot fallback!). If `read_error` occurred -> append `f"read-error:{rel}"`. If absent in ALL views and `declared` is `True` -> append `f"missing:{rel}"` to `unresolved`.
  - For `.py` files:
    - On `SyntaxError` in `ast.parse(text)`, append `unresolved.append(f"syntax-error:{rel}")` (red-twin anchor, never silently `[]`).
    - Handle `ast.Import`, `ast.ImportFrom` with `node.module` (both dotted `a/b.py` and top-level `a.py`), AND `ast.ImportFrom` with `node.module is None` (`from . import helper_h`, `C14`), resolving `node.level` relative to `os.path.dirname(rel)`.
    - Check candidate existence across `[view, *base_views]` so a surviving consumer importing a deleted local helper STILL traverses the deleted helper's base-snapshot edges (`C5`, `C14`).
    - For explicit local relative imports (`node.level > 0`), if NO candidate exists in any view, append `f"missing:{cand}"` to `unresolved` (`C14`).
- Precedence (`C6`): if a check already matched a changed direct/indirect dependency it is `selected` (runs); if no changed dependency matched AND `unresolved` is non-empty (syntax error, missing declared/relative dep, read error, unresolved dynamic target), the check MUST be `unknown` (`reason_type=unproven-scope`).

### 4. Independent rename endpoints & git return-code guards (`F04`, `C7`, `C8`)
- Remove the rename-propagation loop from `tests/lib/test_select.py` so both `old_p` and `new_p` must be covered independently.
- Check `if u.returncode != 0:  # ls-files rc guard` (red-twin anchor) on `git ls-files --others --exclude-standard -z` in both `tests/lib/test_select.py` (`_collect_diff`) and `tests/lib/val_escalate.py` (`_diff_paths`), returning unproven `"git ls-files failed"`.
- Change `_changed_hunks(root, diff_args, rel) -> tuple[set[int], str]`: on non-zero `git diff -U0`, return `(set(), f"git diff hunks failed for {rel}")` and propagate `unproven` out of `_collect_diff` for both primary and `extra_base` scans (`C8`).

### 5. Ownership-aware `isolated-product` classification with cross-consumer parity (`F05`, `C16`)
- Add `SHARED_SEGMENTS = {"common", "shared", "core", "base", "util", "utils", "infra", "lib"}` and `_owner_key(path: str) -> str` (red-twin anchor: `return os.path.dirname(path) if path.count("/") >= 2 else (path.split("/", 1)[0] if "/" in path else path)`):
  - `src/billing/ledger.py` -> `src/billing`
  - `src/features/billing/a.py` vs `src/features/auth/b.py` -> `src/features/billing` vs `src/features/auth` (`multi-module`!)
  - `src/app.py` -> `src` (preserves single-file fixtures in `t151`–`t155`)
- Add `classify_category(root: str, changed: set[str], unproven: str) -> str` in `tests/lib/test_select.py` (delegated by `shadow_val.py`, mirrored identically in standalone `val_escalate.py`):
  1. `unproven` or empty `changed` -> `"unknown"`.
  2. Any path matching `SHARED_PREFIXES` or `SHARED_EXACT` -> `"shared-infra"`.
  3. All paths satisfy `is_inert_doc(p)` -> `"docs-only"`.
  4. Non-inert paths all under `("tests/", "evals/")` -> `"tests-only"`.
  5. Partition non-inert paths into `prod_paths` and `test_paths` (`p.startswith(("tests/", "evals/"))`):
     - If any `prod_path` starts with `("docs/cascade/", ".cascade/")`, is a root file (`"/" not in p`), or has any directory segment in `SHARED_SEGMENTS` -> `"multi-module"`.
     - **Gradle repos** (`settings.gradle` or `settings.gradle.kts` exists in `root`): map each `prod_path` (and `test_path`) via `affected.module_map`/`affected.owner` (in `test_select.py`; via the same `settings.gradle` module lookup in `val_escalate.py`). If any path has unresolved owner (`None`) -> `"multi-module"`. Return `"isolated-product"` iff `len(owners) == 1`, else `"multi-module"`.
     - **Non-Gradle repos**: compute `prod_owners = {_owner_key(p) for p in prod_paths}`. If `len(prod_owners) != 1` -> `"multi-module"`. For each `tp` in `test_paths`, verify `tp` is co-located with that single owner (its path segments or filename tokens match the owner leaf or product file stems, e.g. `src/billing/ledger.py` allows `tests/test_billing.py` or `tests/billing/...` while rejecting `tests/test_auth.py` -> `"multi-module"`).

### 6. Versioned `--json` + `diff_fp` + `payload_digest` & strict context/inventory reconciliation (`F07`, `C6`–`C8`, `C17`–`C21`)
- `tests/lib/test_select.py --json` emits:
  - `version`: `1`, `base`, `diff_fp` (SHA-256 over raw `git diff <base>` + optional `git diff <extra_base>` + sorted untracked file contents, or `git diff <a> <b>` for `--diff-range`, binding transport to exact diff content to block same-path replay, `C6`), `changed` (sorted list), `category`, `mode` (`"diff"` or `"full"`), `unproven` (`""` when `"diff"`, non-empty when `"full"`), `unmapped` (sorted list), `enforcement_blocks` (list of `{"header_line", "start", "end", "checks"}`), `items` (list of `{"id", "kind", "status", "reason_type", "source", "reason"}`), `summary` (`{"total", "selected", "excluded", "unknown", "effective"}`), and `payload_digest` (SHA-256 hex of canonical JSON over all 11 semantic fields).
- Both `shadow_val.py` and standalone `val_escalate.py` invoke `test_select.py --json` and strictly verify:
  1. `version == 1`, `mode in ("diff", "full")`, `(mode == "full") == bool(unproven)`, valid types for `changed`/`unmapped`/`enforcement_blocks`/`items`/`summary`.
  2. Recomputed `payload_digest == obj["payload_digest"]`.
  3. Every item has valid `kind in ("enforcement", "regress")`, valid `status in ("selected", "excluded", "unknown")`, non-empty `id`/`reason_type`/`source`, unique `(kind, id)`, and `summary` matches exact counts.
  4. `{(it["kind"], it["id"]) for it in items}` equals the live inventory from `tests/enforcement.sh` + `docs/cascade/regress.md`, and `enforcement_blocks` matches live block structure (`C8`, `C19`).
  5. Context binding (`C6`, `C17`): `set(obj["changed"]) == expected_changed`, `obj["category"] == expected_category`, `obj["diff_fp"] == expected_diff_fp`, and `obj["base"]` matches expected base prefix when non-empty.
- `val_escalate.py` projects each reconciled item to the exact legacy 5-field dict `{"id", "kind", "status", "reason_type", "source"}` (omitting `reason`) before computing its provenance receipt `selection_digest` (`val_escalate.py:469-471`), preserving byte-for-byte receipt digest identity (`C7`, `C20`).
- `shadow_val.py` wraps `import test_select` and context resolution in `try/except` with a self-contained fallback inventory parser so broken imports, context errors, malformed JSON, or timeouts always fail open to `mode="full"`, `category="unknown"`, and `unknown` items (`C21`).

### 7. Unified column-zero enforcement block inventory & fixed-point propagation (`F08`, `C4`, `C22`, `C23`)
- `parse_enforcement_inventory(text: str | None) -> tuple[int, list[dict], list[dict], list[str]]` in `tests/lib/test_select.py`:
  - Matches block headers strictly at **column 0** (`re.match(r"^# ---- T\d+", line)`), keeping indented subheaders (like `T23`/`T24` inside `tests/enforcement.sh:400-453`'s conditional) inside their enclosing block (`C22`).
  - Treats `if [[ "$fail" -ne 0 ]]` footer as optional (when absent, last block runs to EOF, preserving `t150`'s synthetic fixture, `C22`).
  - Reports errors for: any `t T#` call before the first column-0 header or on/after footer (`orphan-t-call`) and any column-0 header block with zero newly owned `t T#` calls (`empty-block`). Repeated `t T#` calls inside `if/else` branches or retry hooks (`t155` `MINI_ENF`) stay owned by their first block without merging unrelated blocks.
  - In `test_select.py`, after initial check evaluation, propagates selection/unknown to a **fixed point** across both shared block peers (`for gid in block_members:  # shared-block peer promotion`, red-twin anchor) AND `after` ordering dependencies (`C23`).
  - Any structural error fails closed to `mode="full"` (`unproven=errors[0]`, all checks `unknown`).
- `tests/lib/selective.py` adds `build_enforcement_script(text: str, exc_set: set[str]) -> tuple[str, list[str]]` reusing `test_select.parse_enforcement_inventory` and called by `cmd_build_enforcement` (failing closed with return code `1` if `errors` is non-empty or `blocks` is empty, and emitting `NOT_RUN` for a block only when ALL checks in that column-0 block are in `exc_set`, keeping partial blocks syntactically intact, `C4`, `C22`).

## Acceptance criteria

- **AC1 (`F01`)**: Live pack passes `--check-inventory` with complete entries for `t146`, `t147`, `t150`–`t153`, and `t155`; 7 isolated single-defect inventory mutations (missing/extra regress, missing/extra enforcement, incomplete record, invalid shared group, invalid payload path) each fail `--check-inventory`; isolated pack clone fails `bash tests/lint.sh` on regress drift AND on deleted `select_deps.json`, while a product repo with its own `install.sh` passes `lint.sh`; external red twin (with passing control) fails to reject drifted inventory when exit check removed.
- **AC2 (`F02`)**: `install_payload` contains all 11 newly required shipped files (including `docs/cascade/envelope.md`); isolated pack clone selects `t145`/`t149` on `USAGE.md`, `t149` on `.gitignore`, and `T34` on `.github/workflows/nightly.yml` (never `docs-only`); wildcard `tests/*` payload and synthetic shell fixture paths keep unrelated check `T3` `excluded` while real `USAGE.md` shell reference selects `T3`; unmapped `USAGE.md` emits `UNMAPPED` (`excluded=0`); external red twin (with control) falsely classifies `USAGE.md` as `docs-only`.
- **AC3 (`F03`)**: Relative `from . import helper_h` in `.claude/hooks/consumer_h.py` selects `T3` via `indirect-dependency`; `SyntaxError` in unchanged transitive dep (pinned `--base HEAD`) marks `T3` `unknown`; missing declared dep AND broken relative import mark `T3` `unknown`; surviving `entry_del.py` -> deleted `mid_del.py` -> modified `leaf_only.py` keeps `leaf_only.py` mapped (`T3` selected, `T1` excluded) in BOTH worktree and `A..B` range; external red twin (with control) restoring `cand.lstrip("./")` drops `.claude/hooks/` edge into `unmapped`.
- **AC4 (`F04`, `F05`)**: Rename mapped -> unmapped emits `UNMAPPED` on destination (`excluded=0`); cross-consumer parity across `test_select`, `shadow_val`, and `val_escalate` on `src/billing + src/auth`, `src/features/billing + src/features/auth`, `src/common/util.py`, `src/billing + tests/test_billing.py`, `src/billing + tests/test_auth.py`, `docs/cascade/goal.md`, `docs/notes/readme.md`, and synthetic Gradle repo; `git ls-files` exit 128 fails closed independently in `test_select` AND `val_escalate._diff_paths`; `git diff -U0` exit 128 fails closed in `test_select`; external red twin (with control) reverting `_owner_key` misclassifies `src/billing + src/auth` as `isolated-product`.
- **AC5 (`F07`, `F08`)**: `--json` verifies all 11 fields + recomputed `payload_digest` + backward block-peer & `after` fixed-point propagation (`T2 -> T1 -> T3`); `selective.build_enforcement_script` handles indented conditional subheaders with valid `bash -n` & execution for partial and complete-block exclusions, and rejects orphan `t`-calls in both `selective` and `test_select`; isolated single-property reconciliation harness (verified passing control first + preserved receipt `selection_digest`) rejects missing live item (valid digest), tampered digest, stale `changed` context (valid digest), and invalid item status in BOTH `val_escalate` and `shadow_val`; `shadow_val` fails open when sibling `test_select.py` has a `SyntaxError`; external red twin (with control) disabling `block_members` promotion leaves `T1` excluded in `diff` mode.
  - **AC5f (send-back 2, `0905e6b6`)**: `val_escalate._reconcile_selector_json` returns `ok=True`, mode `diff`, and the 5-field items for the valid control. It returns exactly `(False, "full", [], [])` for each of 11 rejected payloads: the 9 payload mutants of AC5c, an invalid item `kind`, and an item that is not an object.
  - **AC5g (send-back 2, `0704a104`)**: on a signed, targeted edge in a temporary repo, `bash tests/selective.sh build-enforcement` returns `0` and writes an executable script. The script runs `T1` and `T2`, and prints `NOT_RUN` for `T3`. The command returns `1` and writes no file when the inventory has an orphan `t`-call. It returns non-zero and writes no file when there is no signature.
  - AC5f and AC5g each apply the exact surviving mutant to an external copy of `tests/lib` (with a passing unmutated control) and prove that the new assertions detect it.
- **AC6**: `docs/cascade/selective-acceptance.md` absent (`T153` OFF), `tests/lib/affected.py` raw bytes identical to `cc59ed4` (distinguishing missing history), `bash tests/dsharp_strength.sh` (D1 check + red twin) green, and `bash tests/lint.sh` clean.

## Kill map

| AC | What it kills | Oracle location |
|---|---|---|
| AC1 | Missing/stale/incomplete `select_deps.json` inventory records (7 isolated defects), missing `--check-inventory` exit failure (external red twin), missing/fragile `lint.sh` pack-repo gate (drift, deleted map, product-repo false positive) | `tests/ac/t156_selector_completeness_hardening.sh:211-316` |
| AC2 | Missing 11 `install_payload` shipped files (incl. `envelope.md`), unmapped `USAGE.md`/`.gitignore`/`nightly.yml`, broken `$ROOT/` rooted extraction, wildcard `tests/*` or extractable synthetic-path false unknowns, blanket `docs-only` exemption (external red twin) | `tests/ac/t156_selector_completeness_hardening.sh:320-416` |
| AC3 | Leading-dot stripping on `.claude/...` relative imports (external red twin), silent empty edges on `SyntaxError` (external red twin), missing declared or local relative deps, missing multi-base (`worktree`, `A..B`, `--extra-base`) deleted-dep traversal or ignored `git ls-tree` failure | `tests/ac/t156_selector_completeness_hardening.sh:420-538` |
| AC4 | Rename-to-unmapped destination concealment, ignored `git ls-files` (independent in `test_select` + external red twin & `val_escalate._diff_paths`) and `git diff -U0` hunk errors, naive top-level-dir `isolated-product` (external red twin), deep nesting, shared segments, cross-owner tests, non-shared Gradle modules + unowned file & 3-consumer parity | `tests/ac/t156_selector_completeness_hardening.sh:542-694` |
| AC5 | Missing `--json` fields / `diff_fp` / `payload_digest`, missing fixed-point block+`after` propagation (external red twin), indented-subheader shell corruption or accepted orphan `t`-calls in `test_select`/`selective`, all 10 isolated selector-JSON reconciliation defects (incl. same-path replay, dup IDs, bad totals/blocks/status/category/mode), legacy 5-field receipt `selection_digest` regression, `shadow_val` broken-import crash, a rejected payload reported as `ok=True` (external red twin `0905e6b6`, `:881-929`), a broken or missing script build in the `build-enforcement` command (external red twin `0704a104`, `:931-1021`) | `tests/ac/t156_selector_completeness_hardening.sh:698-1043` |
| AC6 | Accidental `T153` activation (`selective-acceptance.md`), raw-byte `affected.py` drift from `cc59ed4`, `D1` check/red-twin regressions, `lint.sh` failures | `tests/ac/t156_selector_completeness_hardening.sh:1047-1060` |
