# Spec — 05b t155-shadow-escalation-hardening

## Before vs after

### Before

```mermaid
flowchart LR
  INC["Incomplete / skipped run\nwith excluded check failure"] -->|"if valid: skips misses"| DROP["Miss silently dropped\n(F09)"]
  WT["Working-tree\nshadow-evidence.jsonl"] -->|"cmd_report reads WT;\nby_oid overwrites dup IDs"| HIDE["WT delete/rewrite or dup ID\nhides committed HEAD miss\n(F11, Stage 10 :541)"]
  DIFF["Shadow uses hop_base;\nescalate uses slice_base;\n--base not passed to select"] --> DIVERGE["Shadow & escalate evaluate\ndifferent diffs (F06)"]
  ELIG["1 partial/unknown-hit slice\nor fabricated hits"] -->|"passes _check_evidence_current"| PREM["Category qualifies prematurely\nwithout 10 slices or exclusions (F10)"]
  TEL["Commands >200 chars;\nlatest_run only / raw ID match"] --> COLL["Check ID collisions & lost\nearlier/long failures (F15)"]
  T101["t101 AC9 snap() ls -la ."] -->|"hashes parent .. (.cascade/)"| FLAKE["Minute-boundary CI flake"]
```

### After

```mermaid
flowchart LR
  INC2["Incomplete / skipped / drifted run\nwith failing check"] -->|"separate negative safety\nfrom positive eligibility"| SAFE["Attributable excluded fail ->\nschema-validated misses (from_invalid=true);\nunattributable/drifted ->\nquarantined_failures (F09, C4)"]
  HEAD["HEAD:docs/cascade/shadow-evidence.jsonl\n(immutable minimum)"] -->|"HEAD-only committed_ids;\nlocal before WT suffix;\nstrict prefix + dup check"| CORR["WT delete/rewrite/dup/shadowing\npreserves HEAD & local misses +\nflags corrupt-evidence (F11, C6)"]
  CTX["slice_base + --extra-base union\n(shadow: resolve_diff_context;\nescalate: bounded subprocess)"] --> SAME["Shadow, selector & escalate\nevaluate one unioned diff\nwithout losing T152 timeout (F06, C8)"]
  ELIG2["MIN_EVIDENCE_SLICES=10 distinct slices +\ncurrent & historical expected_kinds +\nexcluded_count>0 + failed_checks-backed hits"] --> GATE["Only proven, consistent\ncategories qualify (F10, C7)"]
  TEL2["canonical_check_id (>200 -> 176+#sha256:16)\n+ aggregate all attempts & runs +\nmatch canonical IDs in escalate"] --> PRES["Collision-free IDs &\nearlier/long failures preserved (F15, C5)"]
  T101B["t101 AC9 snap() ls -lA ."] -->|"excludes . and .."| STABLE["Deterministic goal-verdicts hash"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Eliminates the most severe T151 safety blind spot (`F09`): excluded failures in incomplete or skipped runs are always preserved as open misses (and promotable to git), while drifted/unattributable failures are quarantined and block activation. | Supersedes T151's valid-only promotion/verify-committed rule strictly for structurally schema-verified negative-evidence rows (`valid=False` with valid non-empty `misses` or `quarantined_failures`, never earning positive credit); malformed or plain invalid rows remain rejected (`C4`). |
| Enforces `HEAD:docs/cascade/shadow-evidence.jsonl` as the immutable safety minimum in `shadow_val.py` and `val_escalate.py` (`F11`, `C6`), uses `HEAD` alone for `committed_ids` (trimming/promotion), and prevents uncommitted working-tree suffixes from shadowing local misses. | Any local edit that deletes, rewrites, duplicates, or conflicts with `HEAD` or local evidence immediately triggers `corrupt-evidence` until resolved. |
| Unifies diff resolution (`slice_base` + `--extra-base` union) across `test_select.py`, `shadow_val.py`, and `val_escalate.py` (`F06`) while keeping `val_escalate.py` standalone and subprocess-bounded (`C8`). | Shadow predictions after a send-back evaluate the full slice diff (`slice_base`) matching T152; `val_escalate.py` invokes `test_select.py` only via bounded subprocess (preserving T152 timeout & standalone mutant guarantees). |
| Enforces the real 10-distinct-slice eligibility bar (`F10`, `C7`) with current + historical `expected_kinds` coverage, real exclusions, and `failed_checks`-backed selected-only hits (never `unknown` or fabricated `hits`). | Fixture seed helpers in `tests/ac/t152_validation_escalation.sh` and `tests/ac/t153_selective_acceptance.sh` must seed 10 distinct representative slices with coherent `failed_checks`, `matched_runs`, and both `enforcement`/`regress` kinds (zero assertions weakened). |
| Prevents `>200`-char command collisions across telemetry and escalation (`F15`, `C5`), preserves earlier failures across attempts/runs, and fixes the `t101` AC9 `ls -la .` minute-boundary CI flake (`C10`). | Telemetry IDs over 200 chars carry a `#sha256:<16hex>` suffix (still `<=200` chars); commands `<=200` chars are byte-identical. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t155-shadow-escalation-hardening",
  "phase": "design",
  "examined": [
    "tests/lib/telemetry.py:19",
    "tests/lib/test_select.py:106",
    "tests/lib/shadow_val.py:316",
    "tests/lib/shadow_val.py:492",
    "tests/lib/shadow_val.py:541",
    "tests/lib/val_escalate.py:152",
    "tests/lib/val_escalate.py:213",
    "tests/lib/val_escalate.py:271",
    "tests/ac/t101_goal_verdict_cache.sh:257",
    "tests/ac/t152_validation_escalation.sh:183",
    "tests/ac/t153_selective_acceptance.sh:149",
    "docs/cascade/05b-t151-shadow-validation.md:231",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "Five cross-slice interactions govern this hardening slice: (1) tests/lib/telemetry.py canonical_check_id keeps <=200-char IDs byte-identical while hashing >200-char IDs into collision-free 200-char strings, matched in both _live_failures and _check_out_of_scope_failure of val_escalate.py; (2) tests/lib/test_select.py adds --extra-base and resolve_diff_context without altering affected.py, while val_escalate.py stays standalone (zero sibling imports) calling test_select.py only via bounded subprocess to preserve T152's 3s timeout and standalone mutants; (3) tests/lib/shadow_val.py intentionally supersedes T151's valid-only promotion/verify-committed contract (05b-t151-shadow-validation.md:231-244) strictly for structurally schema-verified negative-evidence rows (valid=False with valid non-empty misses or quarantined_failures, never earning positive credit; plain or malformed invalid rows remain rejected at Layer 1 pre-commit); (4) val_escalate.py raises positive eligibility to MIN_EVIDENCE_SLICES=10 with current+historical expected_kinds, excluded_count>0, and failed_checks-backed selected-only hits, updating only fixture seeds in t152 and t153 (zero weakened assertions); (5) D1 (.claude/hooks/seam.py, docs/cascade/skill-binding.md) and T153 OFF state remain untouched.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) covers .claude/hooks/seam.py and docs/cascade/skill-binding.md, both untouched. tests/lib/affected.py stays untouched (verified against cc59ed4). The intentional supersession of T151's valid-only promote/verify-committed rule (strictly for schema-validated negative-evidence rows to close Codex F09) is recorded explicitly under Decisions and IMP-d0d3cd3b; all other changes strictly strengthen safety, immutability, eligibility, and failure preservation without weakening any Layer 0-2 gate.",
  "findings": [],
  "impact": {
    "digest": "8c7a5226ec17930493307b5d51b48f0e2f0800302e3c036a0115a820927a0c42",
    "dispositions": {
      "IMP-76e85f01": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t149-validator-runtime-telemetry.md:1", "tests/lib/telemetry.py:19"],
        "reason": "T149 telemetry keeps <=200-char check IDs and 11-column TSV schema identical while hashing >200-char check IDs to prevent collisions; t149_validator_runtime_telemetry.sh runs in the execute goal."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t150-dependency-aware-test-selection.md:1", "tests/lib/test_select.py:106"],
        "reason": "T150 test_select.py adds optional --extra-base and resolve_diff_context helper without changing default CLI output or touching affected.py; t150_dependency_aware_test_selection.sh runs in the execute goal."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:231", "tests/lib/shadow_val.py:492"],
        "reason": "Supersedes T151's valid-only promotion/verify-committed contract (05b-t151-shadow-validation.md:231-244) strictly for structurally schema-verified negative-evidence rows carrying valid non-empty misses or quarantined_failures (valid stays False, hits stays 0, never earning positive credit) so excluded failures survive incomplete runs and fresh clones (F09); plain or malformed invalid rows remain rejected by promote, verify-committed, and pre-commit, and t151_shadow_validation.sh stays green in the execute goal."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t152-validation-escalation.md:1", "tests/lib/val_escalate.py:213"],
        "reason": "T152 val_escalate.py stays standalone with bounded subprocess timeout (C8), hardens eligibility to >=10 distinct slices with full current+historical expected_kinds, exclusions, and failed_checks-backed selected hits, and matches canonical check IDs across all runs; t152_validation_escalation.sh seeds 10 coherent slices and runs in the execute goal."
      },
      "IMP-3837483a": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t153-selective-acceptance.md:1", "tests/ac/t153_selective_acceptance.sh:149"],
        "reason": "T153 stays shipped OFF (docs/cascade/selective-acceptance.md absent); t153_selective_acceptance.sh fixture seed is updated to 10 coherent slices with both kinds to satisfy F10/C7 while keeping every assertion intact, and runs in the execute goal."
      },
      "IMP-3ce6f8c9": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:224", "tests/ac/t152_validation_escalation.sh:183"],
        "reason": "Regress command t152_validation_escalation.sh is updated only in its fixture evidence seed helpers (10 distinct coherent slices + both kinds) and verified in the execute goal."
      },
      "IMP-e55fb552": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:233", "tests/ac/t153_selective_acceptance.sh:149"],
        "reason": "Regress command t153_selective_acceptance.sh is updated only in mk_targeted_repo evidence seed (10 distinct coherent slices + both kinds) and verified in the execute goal."
      },
      "IMP-56e25435": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:75", "tests/ac/t101_goal_verdict_cache.sh:257"],
        "reason": "Regress command t101_goal_verdict_cache.sh AC9 snap() switches ls -la . to ls -lA . so parent .cascade/ mtime rollovers stop flaking while hashing every file inside .cascade/goal-verdicts/ identically."
      },
      "UNK-142ac00b": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; inspected all callers of telemetry.py, test_select.py, shadow_val.py, and val_escalate.py (loop.sh, enforcement.sh, regress.sh, selective.py, pre-commit) directly."
      },
      "UNK-353deaa7": {
        "status": "scope_reviewed",
        "reason": "146 trailing advisory text hints above the 100-row cap were truncated; all 8 required direct rows (T149-T153 specs and t101/t152/t153 regress entries) were inspected directly."
      }
    }
  }
}
```

## Decisions

1. **Superseding T151's valid-only promotion rule for negative safety evidence (`F09`, `C4`):** `docs/cascade/05b-t151-shadow-validation.md:231-244` prohibited promoting or staging any row with `valid != True`. Under Codex audit `F09`, an excluded check failure inside an otherwise incomplete/skipped run must never vanish across clones. `t155` narrows that restriction strictly: `cmd_promote`, `cmd_verify_committed` (Layer 1 pre-commit), and `val_escalate._parse_evidence_text` accept a `valid is False` row **if and only if** it passes strict structural negative-evidence validation (`_valid_negative_evidence(obj)`): non-empty `misses` or `quarantined_failures` where every entry is a well-typed dict with required fields. Plain invalid rows and malformed truthy lists remain rejected, and invalid rows never earn positive eligibility credit (`hits == 0`, excluded from positive slice counts).
2. **Fixture seed alignment in `tests/ac/t152_validation_escalation.sh` and `tests/ac/t153_selective_acceptance.sh` (`F10`, `C7`):** Both scripts are already-accepted historical tests (not frozen on `t155`); updating ONLY their fixture seed helpers to generate 10 distinct representative slices with both `enforcement` and `regress` kinds, `excluded_count >= 1`, `matched_runs`, and coherent `failed_checks` aligns them with the hardened `F10` bar without weakening any assertion.
3. **Standalone subprocess isolation in `tests/lib/val_escalate.py` (`C8`):** `val_escalate.py` MUST NOT directly import `test_select` or `telemetry`. It invokes `test_select.py` strictly via `_run(..., deadline)` passing `--base <slice_base>` and (`--extra-base <base>` when provided), preserving T152's bounded 3-second timeout guarantee and standalone external mutant execution.
4. **`tests/ac/t101_goal_verdict_cache.sh:257` `ls -la .` -> `ls -lA .` (`C10`):** Eliminates the PR #51 CI minute-boundary flake caused by hashing `..` (`.cascade/`) while keeping every entry inside `.cascade/goal-verdicts/` hashed byte-for-byte.
5. **Nightly recurring-lead check (T147 pointer):** Ran `bash tests/discovery.sh nightly --min 2 --path tests/lib/shadow_val.py` and `--path tests/lib/val_escalate.py`; both returned `ZERO FINDINGS` (`Complete history: true`, `Completed slices: 86`).

## Design

### 1. Canonical telemetry check IDs and failure preservation (`F15`, `C5`)
- `tests/lib/telemetry.py`: add `canonical_check_id(val: str) -> str`:
  - Normalize whitespace `s = re.sub(r"[\t\r\n]+", " ", val).strip()`.
  - If `not s`, return `"-"`.
  - If `len(s) <= 200`, return `s` (100% backward compatible).
  - If `len(s) > 200`, return `f"{s[:176]}#sha256:{hashlib.sha256(s.encode('utf-8')).hexdigest()[:16]}"` (exact 200 chars, collision-free).
  - Use `canonical_check_id(check_id)` inside `_row(...)`.
- `tests/lib/shadow_val.py`: in `cmd_compare`, canonicalize prediction IDs via `telemetry.canonical_check_id(cid)` when matching against telemetry rows, and aggregate multiple telemetry rows for the same `(kind, cid)` in a run so a later `"pass"` NEVER overwrites an earlier `"fail"` (any `"fail"` makes the effective check result `"fail"`, summing durations across attempts).
- `tests/lib/val_escalate.py`: add standalone `_canonical_check_id(val: str) -> str` (exact same formula as `telemetry.canonical_check_id`, zero sibling import). In `_live_failures`, map both raw `sel_ids` and `{_canonical_check_id(s): s for s in sel_ids}`, scan **all** matching `enforcement` and `regress` runs for `(commit, fp)` (never only `latest_run`), match `FAIL  <raw>` or `FAIL  <canon>` in loop logs, and normalize returned failure `id` to the raw selector ID when mapped. In `_check_out_of_scope_failure`, also match `f.get("id")` against `sel_ids | {_canonical_check_id(s) for s in sel_ids}` so hashed >200-char commands are never dropped (`C5`).

### 2. Negative safety evidence on invalid/incomplete runs & quarantine (`F09`, `C4`)
- Define strict structural validator `_valid_negative_evidence(obj: dict) -> bool` (in both `shadow_val.py` and standalone `val_escalate.py`):
  - `misses = obj.get("misses", [])`, `qfs = obj.get("quarantined_failures", [])` — both must be `list`s, and at least one must be non-empty.
  - Every `m` in `misses` must be a `dict` with non-empty `str` `miss_id`, `kind in ("enforcement", "regress")`, non-empty `str` `id`, and non-negative `int` (not `bool`) `dur_ms`.
  - Every `q` in `qfs` must be a `dict` with `kind in ("enforcement", "regress")`, non-empty `str` `id`, non-empty `str` `reason`, and non-negative `int` (not `bool`) `dur_ms`.
- `tests/lib/shadow_val.py` `cmd_compare`:
  - Separate positive eligibility (`valid == True`) from negative safety evidence (`misses`, `quarantined_failures`).
  - Always evaluate all observed failing checks even when `valid == False`:
    - If `"late-prediction"` or `"tree-changed"` is in `reasons`, or the observed failing check is missing from `pred_by_kind.get(k, {})`, record it in `quarantined_failures` (`{"kind": k, "id": cid, "reason": ..., "dur_ms": dur}`) and print `SHADOW QUARANTINE ...`.
    - Otherwise (tree/prediction match, e.g. `incomplete-run`, `skipped-check`, or `missing-result` on another check), if the predicted status is `"excluded"`, record the miss in `misses` with `"from_invalid": (not valid)` and print `SHADOW MISS ...`.
    - When `not valid`, keep `hits = 0` and `green_run = False`.
  - `_trim_observations`: protect unpromoted rows where `r.get("misses") or r.get("quarantined_failures")` against `HEAD`-only `committed_ids` (`C6`).
  - `_unpromoted_counts`: compute against `HEAD`-only `committed_ids`; `uv` counts unpromoted `valid` rows, `um` counts unpromoted `misses` across BOTH valid and negative-evidence invalid rows.
  - `cmd_promote`: promote rows where `r.get("valid") is True or _valid_negative_evidence(r)` against `HEAD`-only `committed_ids` (also skipping IDs already staged in working-tree file only when identical; never silently skipping a local miss shadowed by a clean working-tree suffix), while still skipping plain invalid rows with zero misses and zero quarantined failures.
  - `cmd_verify_committed` and `val_escalate._parse_evidence_text`: accept committed rows where `valid is True` OR (`valid is False` and `_valid_negative_evidence(obj)`); reject plain or malformed invalid rows.
  - `cmd_report`: collect `miss_occ` across BOTH `valid_rows` and `invalid_rows` (filtered by `ns.source`), and collect `quarantined_failures` across all rows (filtered by `ns.source`), exposing `"quarantined_failures"` in JSON and printing `QUARANTINED_FAILURE ...` in text.
- `tests/lib/val_escalate.py`: read `quarantined_failures` from `shadow_val.py report --json` and emit `("quarantined-failure", ...)` whenever any quarantined failure belongs to `category` (or `category == "unknown"`).

### 3. Immutable `HEAD` safety minimum & tamper/duplicate/local-shadowing detection (`F11`, `C6`, Stage 10 `:541`)
- `tests/lib/shadow_val.py`: add `_read_evidence_checked(root: str) -> tuple[list[dict], list[dict], list[str]]`:
  - Parse `HEAD:docs/cascade/shadow-evidence.jsonl` strictly via `git show`; detect malformed JSON or duplicate `observation_id` in `HEAD`.
  - Compare working-tree `docs/cascade/shadow-evidence.jsonl` against `HEAD`: flag `"missing-working-tree-evidence"` if `HEAD` has rows and the working-tree file is absent, `"corrupt-working-tree-evidence"` on parse error, `"rewritten-working-tree-evidence"` if `wt_lines[:len(head_lines)] != head_lines`, and `"duplicate-observation-id:<oid>"` on any duplicate ID within or across `HEAD` and working tree.
  - `cmd_report`:
    1. Start `by_oid` from `HEAD` rows (immutable minimum; first wins).
    2. When not `--committed-only`, union `.cascade/shadow/observations.jsonl` (`local_rows`) via `setdefault` **BEFORE** uncommitted working-tree suffix rows (`wt_extra_rows`), so an uncommitted clean working-tree suffix can NEVER shadow an unpromoted local miss (`C6`)!
    3. For each `wt_extra_rows` entry: if `oid` is already in `by_oid` (conflict with local or `HEAD` observation) and its `misses`/`quarantined_failures` differ (or duplicate), record `"conflicting-working-tree-evidence:<oid>"` in `evidence_errors` (`evidence_corrupt = True`) without overwriting `by_oid[oid]`; otherwise add via `setdefault`.
    4. Compute `committed_ids` strictly from `HEAD` rows (`_unpromoted_counts`, `_append_local_obs`, `cmd_promote`).
    5. Emit `"evidence_corrupt": bool(errors)` and `"evidence_errors": errors` in JSON (plus `CORRUPT_EVIDENCE ...` in text).
  - `cmd_verify_committed`: reject duplicate `observation_id`s across `cur_lines`.
- `tests/lib/val_escalate.py` `_load_evidence`: flag `corrupt_ev = True` on malformed negative evidence, duplicate `observation_id`, missing working-tree file when `HEAD` has rows, or rewritten working-tree prefix (`wt_lines[:len(head_lines)] != head_lines`); also escalate `corrupt-evidence` if `shadow_val.py report --json` reports `evidence_corrupt == True`.

### 4. Unified diff context (`F06`, `C8`, `C9`)
- `tests/lib/test_select.py`:
  - Add `--extra-base <commit>` CLI option and optional `extra_base: str = ""` parameter to `_collect_diff`: when `extra_base` is given, validate it as a commit and union its `git diff --name-status -M -z <extra_base>` paths, renames, and `enforcement.sh` / `regress.md` changed hunks into the diff.
  - Export `resolve_diff_context(root: str, base_arg: str = "", diff_range: str = "", use_slice_base: bool = False) -> dict` resolving `slice_base` and `hop_base` via `affected.slice_base(root)` / `affected.hop_base(root)` (without editing `affected.py`), using `slice_base` as primary base when `use_slice_base=True` and treating any explicit `base_arg` as `extra_base` so explicit `--base` unions with (never narrows!) `slice_base`.
- `tests/lib/shadow_val.py`: `_run_select(root, base_arg)` calls `test_select.resolve_diff_context(root, base_arg=base_arg, use_slice_base=True)` and passes `--base <slice_base>` (plus `--extra-base <base_arg>` when set) to `test_select.py`; store `slice_base` and `hop_base` in predictions and observations.
- `tests/lib/val_escalate.py`: remain standalone (no sibling import); keep bounded `_resolve_bases` + `_diff_paths` inside `deadline`, and pass BOTH `--base <slice_base>` and (`--extra-base <base>` when `base` is non-empty) to `test_select.py` via `_run(..., deadline)`.

### 5. Strict positive eligibility (`F10`, `C7`)
- `tests/lib/shadow_val.py` `cmd_compare`: when `valid` and `res == "fail"`:
  - `st == "excluded"` -> `misses`
  - `st == "selected"` -> `hits += 1`
  - `st == "unknown"` -> `unknown_failures += 1` (NEVER increments `hits`!)
  - Record `"expected_kinds": sorted(pred_by_kind)` and `"unknown_failures": unknown_failures` on each observation.
- `tests/lib/val_escalate.py`:
  - Define `MIN_EVIDENCE_SLICES = 10`.
  - Compute `expected_kinds = {it["kind"] for it in st["items"]}` (from the live selector items).
  - In `_check_evidence_current(category, cur_ver, head_obs, corrupt_ev, expected_kinds)`: require each eligible `HEAD` observation to have:
    - `r.get("valid") is True`, `r.get("category") == category`, `r.get("source") == "real"`, `r.get("selector_version") == cur_ver`, `not r.get("green_run", False)`
    - `int(r.get("hits", 0)) > 0` AND `failed_checks` is a list containing at least `int(r.get("hits", 0))` dicts with `fc.get("predicted_status") == "selected"` (`C7`!)
    - `int(r.get("excluded_count", 0)) > 0` and `r.get("all_selected") is False`
    - `expected_kinds.issubset(set(r.get("kinds", [])))` (when `expected_kinds` non-empty) AND, if `r.get("expected_kinds")` is present, `set(r["expected_kinds"]).issubset(set(r.get("kinds", [])))` (`C7`!)
  - Count distinct non-empty `slice` values (`slice != "-"`), and require `len(distinct_slices) >= MIN_EVIDENCE_SLICES` (10), else emit `evidence-stale-or-absent`.

### 6. `t101` AC9 `ls -lA .` clock-boundary fix (`C10`)
- `tests/ac/t101_goal_verdict_cache.sh:257`: change `ls -la .` to `ls -lA .`.

## Acceptance criteria

| AC | Requirement |
|---|---|
| AC1 | (`F09`, `C3`, `C4`) Excluded check failures in aborted (`incomplete-run` + `missing-result`) or `skipped-check` runs keep `valid=False` and `hits=0`, emit `SHADOW MISS` + `SHADOW INVALID`, record `from_invalid=True`, surface in `open_misses` and `unpromoted_misses`, trigger `category-open-miss`, promote cleanly (while skipping plain invalid rows and rejecting plain or malformed `misses`/`quarantined_failures` rows in `verify-committed` and `val_escalate`), and survive deleting `.cascade/shadow/`. Drifted failures emit `SHADOW QUARANTINE`, surface in `quarantined_failures`, and trigger `quarantined-failure`. External red twin gating miss collection by `if valid:` cleanly records `valid=False, misses=[]` on an excluded `T802` prediction. |
| AC2 | (`F11`, `C6`, Stage 10 `:541`) Deleting a committed miss from working-tree `shadow-evidence.jsonl`, deleting the working-tree file, appending a duplicate `observation_id`, or appending an uncommitted clean working-tree suffix colliding with an unpromoted local miss each preserve the `HEAD`/local miss in `open_misses`, keep `unpromoted_misses` intact, set `evidence_corrupt=True`, fail `verify-committed` on duplicates, and trigger `corrupt-evidence` + `category-open-miss`. External red twin disabling `HEAD` read hides the miss. |
| AC3 | (`F06`, `C8`, `C9`) After a send-back (`hop_base != slice_base`), `shadow.sh predict` and `val_escalate.sh` agree on exact `slice_base`, `category`, and selected enforcement + regress sets (including pre-send-back `T801`). Explicit `--base <older>` widens BOTH `val_escalate.sh` and `shadow.sh predict` identically; `--base HEAD` never narrows `slice_base` in either. External red twin switching `shadow_val.py` to `use_slice_base=False` stays `targeted`, selects `T803`, and excludes `T801`. |
| AC4 | (`F10`, `C2`, `C7`) `unknown`-predicted failures record `hits=0`, `unknown_failures=1`, `green_run=False`. `val_escalate.sh` escalates (`evidence-stale-or-absent`) on 9 distinct slices, 10 retries across 3 slices, partial suite kinds, zero exclusions, unknown-only failures, fabricated `hits=1` with `failed_checks=[]`, and observations missing their own `expected_kinds`, while returning `targeted` for 10 coherent representative slices. External red twin (`val_escalate.py` outside fixture tree with `MIN_EVIDENCE_SLICES = 1`) flips the 9-slice fixture to `targeted`. |
| AC5 | (`F15`, `C5`) Two `>200`-char commands sharing a 200-char prefix receive distinct `<=200`-char `#sha256:` canonical IDs; a later pass does not overwrite an earlier failure in `shadow_val.py`; a later passing `regress.sh` run does not hide an earlier failing `enforcement.sh` run in `val_escalate.py`; a failing `>200`-char regression command is matched in `_check_out_of_scope_failure` and triggers `out-of-scope-failure`. External red twin reverting `canonical_check_id` to `clean()` collides into 1 check. |
| AC6 | (`C10`) `tests/ac/t101_goal_verdict_cache.sh` `snap()` uses `ls -lA .`; behavioral test of extracted `snap()` with recent `HH:MM` timestamps proves invariance under parent `..` minute rollover and sensitivity to child changes, while behavioral red twin (`ls -la .`) flakes on parent minute rollover; `selective-acceptance.md` stays absent; `affected.py` matches `cc59ed4`; `D1` and `lint.sh` pass. |

## Kill map

| AC | Wrong implementation it rejects | Oracle check |
|---|---|---|
| AC1 | `cmd_compare` gates miss collection under `if valid:` (missing `SHADOW MISS` / `open_misses` / `category-open-miss`), accepts plain/malformed invalid rows in `verify-committed` (`"invalid observation"`) / `val_escalate` (`corrupt-evidence`), or drops drifted failures instead of emitting `SHADOW QUARANTINE` / `quarantined-failure`. | `tests/ac/t155_shadow_escalation_hardening.sh:283-389` (AC1a–AC1e + external red twin) |
| AC2 | `shadow_val.py:cmd_report` reads working tree instead of `HEAD`, overwrites earlier rows in `by_oid` on duplicate `observation_id`, lets an uncommitted clean working-tree suffix shadow an unpromoted local miss or mark it committed, or `verify-committed` misses `"duplicate"` / `val_escalate` misses `corrupt-evidence`. | `tests/ac/t155_shadow_escalation_hardening.sh:393-464` (AC2a–AC2e + external red twin) |
| AC3 | `shadow_val.py` uses `hop_base` instead of `slice_base` across a send-back, `val_escalate.py` / `shadow_val.py` fail to union explicit `--base` via `--extra-base`, or `--base HEAD` narrows `slice_base`. | `tests/ac/t155_shadow_escalation_hardening.sh:468-546` (AC3a–AC3c + external red twin) |
| AC4 | `shadow_val.py` counts `unknown` failures as `hits`, or `val_escalate.py` accepts `<10` distinct slices, retries, partial current/historical `expected_kinds`, zero exclusions, `unknown`-only rows, or fabricated `hits=1` with `failed_checks=[]` instead of `evidence-stale-or-absent`. | `tests/ac/t155_shadow_escalation_hardening.sh:550-636` (AC4a–AC4c + external red twin) |
| AC5 | `telemetry.py` truncates `>200`-char IDs without hashing, `shadow_val.py` lets a later pass overwrite an earlier failure, `val_escalate.py` reads only `latest_run` (`out-of-scope-failure`), or `_check_out_of_scope_failure` drops hashed `>200`-char regression IDs. | `tests/ac/t155_shadow_escalation_hardening.sh:640-726` (AC5a–AC5e + external red twin) |
| AC6 | `tests/ac/t101_goal_verdict_cache.sh` `snap()` uses `ls -la .` (flaking on parent `..` minute rollover), `selective-acceptance.md` exists, `affected.py` differs from `cc59ed4`, or `D1`/`lint.sh` regresses. | `tests/ac/t155_shadow_escalation_hardening.sh:730-769` (AC6 + behavioral red twin) |
