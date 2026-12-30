# Spec — 05b t155-shadow-escalation-hardening

## Before vs after

### Before

```mermaid
flowchart LR
  INC["Incomplete / skipped run\nwith excluded check failure"] -->|"if valid: skips misses"| DROP["Miss silently dropped\n(F09)"]
  WT["Working-tree\nshadow-evidence.jsonl"] -->|"cmd_report reads WT;\nby_oid overwrites dup IDs"| HIDE["WT delete/rewrite or dup ID\nhides committed HEAD miss\n(F11, Stage 10 :541)"]
  DIFF["Shadow uses hop_base;\nescalate uses slice_base;\n--base not passed to select"] --> DIVERGE["Shadow & escalate evaluate\ndifferent diffs (F06)"]
  ELIG["1 partial/unknown-hit slice"] -->|"passes _check_evidence_current"| PREM["Category qualifies prematurely\nwithout 10 slices or exclusions (F10)"]
  TEL["Commands >200 chars;\nlatest_run only / dict overwrite"] --> COLL["Check ID collisions & lost\nearlier failures (F15)"]
  T101["t101 AC9 snap() ls -la ."] -->|"hashes parent .. (.cascade/)"| FLAKE["Minute-boundary CI flake"]
```

### After

```mermaid
flowchart LR
  INC2["Incomplete / skipped / drifted run\nwith failing check"] -->|"separate negative safety\nfrom positive eligibility"| SAFE["Attributable excluded fail ->\nmisses (from_invalid=true);\nunattributable/drifted ->\nquarantined_failures (F09)"]
  HEAD["HEAD:docs/cascade/shadow-evidence.jsonl\n(immutable minimum)"] -->|"strict prefix + dup check;\nadditive union via setdefault"| CORR["WT delete/rewrite/dup ID\npreserves HEAD misses +\nflags corrupt-evidence (F11)"]
  CTX["test_select.resolve_diff_context\n(slice_base + --extra-base)"] --> SAME["Shadow, selector & escalate\nevaluate one diff context (F06)"]
  ELIG2["MIN_EVIDENCE_SLICES=10 distinct slices +\nfull expected kinds + excluded_count>0 +\nselected-only hits (never unknown)"] --> GATE["Only proven categories\nqualify as targeted (F10)"]
  TEL2["canonical_check_id (>200 -> 176+#sha256:16)\n+ aggregate all attempts & runs"] --> PRES["Collision-free IDs &\nearlier failures preserved (F15)"]
  T101B["t101 AC9 snap() ls -lA ."] -->|"excludes . and .."| STABLE["Deterministic goal-verdicts hash"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Eliminates the most severe T151 safety blind spot (`F09`): excluded failures in incomplete or skipped runs are always preserved as open misses (and promotable to git), while drifted/unattributable failures are quarantined and block activation. | Invalid observations with misses/quarantined failures are now promotable to `docs/cascade/shadow-evidence.jsonl` (never earning positive credit), adding `from_invalid` and `quarantined_failures` fields. |
| Enforces `HEAD:docs/cascade/shadow-evidence.jsonl` as the immutable safety minimum in both `shadow_val.py` and `val_escalate.py` (`F11`), rejecting deleted, rewritten, or duplicate-ID working-tree evidence instead of silently dropping committed misses. | Any local manual edit that deletes or rewrites committed evidence lines immediately triggers `corrupt-evidence` until restored to match `HEAD`. |
| Unifies diff resolution (`slice_base` + `--extra-base`) across `test_select.py`, `shadow_val.py`, and `val_escalate.py` (`F06`) so shadow predictions match escalation/execution semantics even across send-backs. | Shadow predictions after a send-back now evaluate the full slice diff (`slice_base`) rather than only the post-send-back `hop_base`, matching T152. |
| Enforces the real 10-distinct-slice eligibility bar (`F10`) with complete expected suite coverage, real exclusions, and selected-only hits (never `unknown` failures), closing premature qualification. | Existing fixture seed helpers in `tests/ac/t152_validation_escalation.sh` and `tests/ac/t153_selective_acceptance.sh` must seed 10 distinct slices with both `enforcement` and `regress` kinds (zero assertions weakened). |
| Prevents >200-char command truncation collisions and preserves earlier failures across attempts and runs (`F15`), plus fixes the `t101` AC9 `ls -la .` minute-boundary CI flake. | Telemetry IDs over 200 chars carry a `#sha256:<16hex>` suffix (still <=200 chars); commands <=200 chars are byte-identical. |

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
    "tests/lib/shadow_val.py:541",
    "tests/lib/val_escalate.py:152",
    "tests/lib/val_escalate.py:213",
    "tests/ac/t101_goal_verdict_cache.sh:257",
    "tests/ac/t152_validation_escalation.sh:183",
    "tests/ac/t153_selective_acceptance.sh:149",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "Five cross-slice interactions govern this hardening slice: (1) tests/lib/telemetry.py canonical_check_id keeps <=200-char IDs byte-identical so T149/T151/T152/T153 remain unchanged while hashing >200-char IDs into collision-free 200-char strings; (2) tests/lib/test_select.py adds --extra-base and resolve_diff_context without altering tests/lib/affected.py or T150 default CLI output; (3) tests/lib/shadow_val.py preserves misses on invalid/incomplete runs (valid stays False, hits stays 0) and reads HEAD:docs/cascade/shadow-evidence.jsonl as immutable minimum while keeping T151 AC1-AC5 green; (4) tests/lib/val_escalate.py raises positive eligibility to MIN_EVIDENCE_SLICES=10 with full expected kinds, excluded_count>0, and selected-only hits, requiring fixture seed updates only (zero weakened assertions) in tests/ac/t152_validation_escalation.sh and tests/ac/t153_selective_acceptance.sh; (5) D1 (.claude/hooks/seam.py, docs/cascade/skill-binding.md) and T153 OFF state (docs/cascade/selective-acceptance.md absent) remain untouched.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) covers .claude/hooks/seam.py and docs/cascade/skill-binding.md, both untouched. tests/lib/affected.py stays untouched. All changes strictly strengthen negative safety evidence, HEAD immutability, diff-context alignment, eligibility bars, and failure preservation without weakening any Layer 0-2 gate or accepted AC.",
  "findings": [],
  "impact": {
    "digest": "bcc205b59b101dec925df3d83143710a2487f575ed0f70cbb58af4c394c294ed",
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
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:1", "tests/lib/shadow_val.py:316"],
        "reason": "T151 shadow_val.py preserves valid=False and hits=0 on invalid runs while retaining excluded misses, quarantine, and HEAD-first immutability; t151_shadow_validation.sh runs in the execute goal."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t152-validation-escalation.md:1", "tests/lib/val_escalate.py:213"],
        "reason": "T152 val_escalate.py hardens eligibility to >=10 distinct slices, full expected kinds, exclusions, and selected-only hits while preserving all 7 escalation conditions; t152_validation_escalation.sh seeds 10 representative slices and runs in the execute goal."
      },
      "IMP-3837483a": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t153-selective-acceptance.md:1", "tests/ac/t153_selective_acceptance.sh:149"],
        "reason": "T153 stays shipped OFF (docs/cascade/selective-acceptance.md absent); t153_selective_acceptance.sh fixture seed is updated to 10 representative slices with both kinds to satisfy F10 while keeping every assertion intact, and runs in the execute goal."
      },
      "IMP-3ce6f8c9": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:224", "tests/ac/t152_validation_escalation.sh:183"],
        "reason": "Regress command t152_validation_escalation.sh is updated only in its fixture evidence seed helpers (10 distinct slices + both kinds) and verified in the execute goal."
      },
      "IMP-e55fb552": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:233", "tests/ac/t153_selective_acceptance.sh:149"],
        "reason": "Regress command t153_selective_acceptance.sh is updated only in mk_targeted_repo evidence seed (10 distinct slices + both kinds) and verified in the execute goal."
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

1. **Fixture seed alignment in `tests/ac/t152_validation_escalation.sh` and `tests/ac/t153_selective_acceptance.sh`:** Raising `val_escalate.py` positive eligibility to `MIN_EVIDENCE_SLICES = 10` distinct slices with complete expected suite coverage (`kinds: ["enforcement", "regress"]`), `excluded_count > 0`, and selected-only `hits > 0` (`F10`) strengthens the real bar beyond T152/T153's original 1-slice fixture seeds. Both scripts are already-accepted historical tests (not frozen on `t155`); updating ONLY their fixture seed helpers to generate 10 distinct representative slices keeps every single assertion intact and strengthens those suites.
2. **`tests/ac/t101_goal_verdict_cache.sh:257` `ls -la .` -> `ls -lA .`:** Diagnosed on PR #51 CI (`regress (3)` failure at `14:29:02Z`), where `ls -la .` inside `.cascade/goal-verdicts/` printed `..` (`.cascade/`) whose mtime ticked across a minute boundary when `loop.sh` recreated `.cascade/loop/`. Switching to `ls -lA .` excludes `.` and `..` while preserving byte-for-byte hashing of every entry inside `.cascade/goal-verdicts/`.
3. **Nightly recurring-lead check (T147 pointer):** Ran `bash tests/discovery.sh nightly --min 2 --path tests/lib/shadow_val.py` and `--path tests/lib/val_escalate.py`; both returned `ZERO FINDINGS` (`Complete history: true`, `Completed slices: 86`), so no recurring historical leads require promotion here.

## Design

### 1. Canonical telemetry check IDs and failure preservation (`F15`)
- `tests/lib/telemetry.py`: add `canonical_check_id(val: str) -> str`:
  - Normalize whitespace `s = re.sub(r"[\t\r\n]+", " ", val).strip()`.
  - If `not s`, return `"-"`.
  - If `len(s) <= 200`, return `s` (100% backward compatible).
  - If `len(s) > 200`, return `f"{s[:176]}#sha256:{hashlib.sha256(s.encode('utf-8')).hexdigest()[:16]}"` (exact 200 chars, collision-free).
  - Use `canonical_check_id(check_id)` inside `_row(...)`.
- `tests/lib/shadow_val.py`: in `cmd_compare`, canonicalize prediction IDs via `telemetry.canonical_check_id(cid)` when matching against telemetry rows, and aggregate multiple telemetry rows for the same `(kind, cid)` in a run so a later `"pass"` NEVER overwrites an earlier `"fail"` (any `"fail"` makes the effective check result `"fail"`, summing durations across attempts).
- `tests/lib/val_escalate.py`: in `_live_failures`, canonicalize `sel_ids` via `telemetry.canonical_check_id`, and scan **all** matching `enforcement` and `regress` runs for `(commit, fp)` instead of only `latest_run = cur[-1][1]`, so an earlier failing `enforcement` run is never hidden by a subsequent passing `regress` run.

### 2. Negative safety evidence on invalid/incomplete runs & quarantine (`F09`)
- `tests/lib/shadow_val.py` `cmd_compare`:
  - Separate positive eligibility (`valid == True`, contributing to `hits`, `slices`, `green_run`, `excluded_ms`) from negative safety evidence (`misses`, `quarantined_failures`).
  - Always evaluate all observed failing checks even when `valid == False`:
    - If `"late-prediction"` or `"tree-changed"` is in `reasons`, or the observed failing check is missing from `pred_by_kind.get(k, {})`, record it in `quarantined_failures` (`{"kind": k, "id": cid, "reason": ..., "dur_ms": dur}`) and print `SHADOW QUARANTINE ...`.
    - Otherwise (tree/prediction match, e.g. `incomplete-run`, `skipped-check`, or `missing-result` on another check), if the predicted status is `"excluded"`, record the miss in `misses` with `"from_invalid": (not valid)` and print `SHADOW MISS ...`.
    - When `not valid`, keep `hits = 0` and `green_run = False`.
  - `_trim_observations`: protect unpromoted rows that have non-empty `misses` OR `quarantined_failures` regardless of `valid`.
  - `_unpromoted_counts`: `uv` counts unpromoted `valid` rows; `um` counts unpromoted `misses` across BOTH valid and negative-evidence invalid rows.
  - `cmd_promote`: promote rows where `r.get("valid") or bool(r.get("misses")) or bool(r.get("quarantined_failures"))`, while still skipping plain invalid rows with zero misses and zero quarantined failures.
  - `cmd_verify_committed` and `val_escalate._parse_evidence_text`: accept committed rows where `valid is True` OR (`valid is False` and `(bool(obj.get("misses")) or bool(obj.get("quarantined_failures")))`); reject plain invalid rows without negative evidence.
  - `cmd_report`: collect `miss_occ` across BOTH `valid_rows` and `invalid_rows` (filtered by `ns.source`), and collect `quarantined_failures` across all rows (filtered by `ns.source`), exposing `"quarantined_failures"` in JSON and printing `QUARANTINED_FAILURE ...` in text.
- `tests/lib/val_escalate.py`: read `quarantined_failures` from `shadow_val.py report --json` and emit `("quarantined-failure", ...)` whenever any quarantined failure belongs to `category` (or `category == "unknown"`).

### 3. Immutable `HEAD` safety minimum & tamper/duplicate detection (`F11`, Stage 10 `shadow_val.py:541`)
- `tests/lib/shadow_val.py`: add `_read_evidence_checked(root: str) -> tuple[list[dict], list[dict], list[str]]`:
  - Parse `HEAD:docs/cascade/shadow-evidence.jsonl` strictly via `git show`; detect malformed JSON or duplicate `observation_id` in `HEAD`.
  - Compare working-tree `docs/cascade/shadow-evidence.jsonl` against `HEAD`: flag `"missing-working-tree-evidence"` if `HEAD` has rows and the working-tree file is absent, `"corrupt-working-tree-evidence"` on parse error, `"rewritten-working-tree-evidence"` if `wt_lines[:len(head_lines)] != head_lines`, and `"duplicate-observation-id:<oid>"` on any duplicate ID within or across `HEAD` and working tree.
  - `cmd_report` uses `HEAD` rows as the immutable baseline (first occurrence wins via `setdefault`, NEVER overwritten by working-tree edits or local observations), unions valid extra working-tree rows and `.cascade/shadow/observations.jsonl` additively when not `--committed-only`, and emits `"evidence_corrupt": bool(errors)` and `"evidence_errors": errors` in JSON (plus `CORRUPT_EVIDENCE ...` in text).
  - `cmd_verify_committed` also rejects duplicate `observation_id`s across `cur_lines`.
- `tests/lib/val_escalate.py` `_load_evidence`: flag `corrupt_ev = True` on duplicate `observation_id`, missing working-tree file when `HEAD` has rows, or rewritten working-tree prefix (`wt_lines[:len(head_lines)] != head_lines`); also escalate `corrupt-evidence` if `shadow_val.py report --json` reports `evidence_corrupt == True`.

### 4. Unified diff context (`F06`)
- `tests/lib/test_select.py`:
  - Add `--extra-base <commit>` CLI option and optional `extra_base: str = ""` parameter to `_collect_diff`: when `extra_base` is given, validate it as a commit and union its `git diff --name-status -M -z <extra_base>` paths, renames, and `enforcement.sh` / `regress.md` changed hunks into the diff.
  - Export `resolve_diff_context(root: str, base_arg: str = "", diff_range: str = "", use_slice_base: bool = False) -> dict` resolving `slice_base` and `hop_base` via `affected.slice_base(root)` / `affected.hop_base(root)` (without editing `affected.py`), using `slice_base` as primary base when `use_slice_base=True` and treating any explicit `base_arg` as `extra_base` so explicit `--base` can widen (never narrow!) `slice_base`.
- `tests/lib/shadow_val.py`: `_run_select(root, base_arg)` calls `test_select.resolve_diff_context(root, base_arg=base_arg, use_slice_base=True)` and passes `--base <slice_base>` (plus `--extra-base <base_arg>` when set) to `test_select.py`; store `slice_base` and `hop_base` in predictions and observations.
- `tests/lib/val_escalate.py`: call `test_select.resolve_diff_context(root, base_arg=base, use_slice_base=True)` and pass BOTH `--base <slice_base>` and (`--extra-base <base>` when set) to `test_select.py`.

### 5. Strict positive eligibility (`F10`)
- `tests/lib/shadow_val.py` `cmd_compare`: when `valid` and `res == "fail"`:
  - `st == "excluded"` -> `misses`
  - `st == "selected"` -> `hits += 1`
  - `st == "unknown"` -> `unknown_failures += 1` (NEVER increments `hits`!)
  - Record `"expected_kinds": sorted(pred_by_kind)` and `"unknown_failures": unknown_failures` on each observation.
- `tests/lib/val_escalate.py`:
  - Define `MIN_EVIDENCE_SLICES = 10`.
  - Compute `expected_kinds = {it["kind"] for it in st["items"]}` (from the live selector items).
  - In `_check_evidence_current(category, cur_ver, head_obs, corrupt_ev, expected_kinds)`: require eligible `HEAD` observations to have `valid is True`, `category == category`, `source == "real"`, `selector_version == cur_ver`, `not green_run`, `int(hits) > 0`, `int(excluded_count) > 0`, `all_selected is False`, and `expected_kinds.issubset(set(kinds))` (when `expected_kinds` non-empty). Count distinct non-empty `slice` values (`slice != "-"`), and require `len(distinct_slices) >= MIN_EVIDENCE_SLICES` (10), else emit `evidence-stale-or-absent`.

### 6. `t101` AC9 `ls -lA .` clock-boundary fix
- `tests/ac/t101_goal_verdict_cache.sh:257`: change `ls -la .` to `ls -lA .`.

## Acceptance criteria

| AC | Requirement |
|---|---|
| AC1 | (`F09`) An excluded check failure inside an aborted (`incomplete-run` + `missing-result`) or `skipped-check` run keeps `valid=False` and `hits=0`, emits `SHADOW MISS` + `SHADOW INVALID`, records the miss with `from_invalid=True`, surfaces in `shadow.sh report` `open_misses` and `unpromoted_misses`, triggers `category-open-miss` in `val_escalate.sh`, is promoted by `shadow.sh promote` (while plain invalid rows without misses/quarantine are skipped and still rejected by `verify-committed`), and survives deleting `.cascade/shadow/`. Drifted (`tree-changed`) failures emit `SHADOW QUARANTINE`, surface in `quarantined_failures`, and trigger `quarantined-failure` in `val_escalate.sh`. Red twin gating miss collection by `if valid:` fails. |
| AC2 | (`F11`, Stage 10 `:541`) Deleting a committed miss row from working-tree `docs/cascade/shadow-evidence.jsonl`, deleting the working-tree file entirely, or appending a duplicate `observation_id` with empty misses each preserve the `HEAD` miss in `shadow.sh report` `open_misses`, set `evidence_corrupt=True`, fail `verify-committed` on duplicate IDs, and trigger `corrupt-evidence` (and `category-open-miss` where applicable) in `val_escalate.sh`. Red twin disabling `HEAD` read hides the miss. |
| AC3 | (`F06`) After a send-back (`hop_base != slice_base`), `shadow.sh predict` uses `slice_base` matching `val_escalate.sh` and selects the same pre-send-back checks (`T801` + `T803`). An explicit `--base` older than `slice_base` widens `val_escalate.sh` selector items (`--extra-base`) to include `T801`. Red twin switching `shadow_val.py` back to `use_slice_base=False` misses `T801`. |
| AC4 | (`F10`) An `unknown`-predicted failure records `hits=0`, `unknown_failures=1`, `green_run=False`. `val_escalate.sh` escalates (`evidence-stale-or-absent`) on 9 distinct slices, 10 retries across 3 slices, partial suite coverage (`enforcement` only when `regress` exists), zero-exclusion rows (`excluded_count=0` / `all_selected=True`), and unknown-only failures (`hits=0`), while returning `targeted` for 10 distinct representative slices. Red twin setting `MIN_EVIDENCE_SLICES = 1` lets 9 slices return `targeted`. |
| AC5 | (`F15`) Two distinct `>200`-char validator commands sharing the same 200-char prefix receive distinct `<=200`-char `#sha256:` canonical IDs without colliding in `telemetry.tsv` or `telemetry.sh`. In `shadow_val.py`, a later pass on `T802` does not overwrite an earlier `T802` failure in the same run. In `val_escalate.py`, a later passing `regress.sh` run on the same `(commit, fp)` does not hide an earlier failing `enforcement.sh` run. Red twin reverting `canonical_check_id` to `clean()` collides into 1 check. |
| AC6 | `tests/ac/t101_goal_verdict_cache.sh` `snap()` uses `ls -lA .` (unaffected by parent `..` minute rollover while detecting child changes); `docs/cascade/selective-acceptance.md` remains absent (`T153` OFF); `tests/lib/affected.py` is unchanged; `D1` context budget and `tests/lint.sh` pass. |

## Kill map

| AC | Wrong implementation it rejects | Oracle check |
|---|---|---|
| AC1 | `cmd_compare` gates miss collection inside `if valid:`, silently dropping excluded failures when the run aborts or skips another check (missing `SHADOW MISS` / `open_misses` / `category-open-miss`); or `promote`/`verify-committed` drops negative evidence or accepts plain invalid rows (missing `"invalid observation"`); or drifted failures are dropped instead of emitting `SHADOW QUARANTINE` / `quarantined-failure`. | `tests/ac/t155_shadow_escalation_hardening.sh:216-310` (AC1a–AC1e + red twin) |
| AC2 | `shadow_val.py:cmd_report` reads working-tree `shadow-evidence.jsonl` instead of `HEAD`, or overwrites earlier rows in `by_oid` on duplicate `observation_id`, or `val_escalate.py` misses missing/rewritten/duplicate working-tree evidence (`corrupt-evidence`, `verify-committed` `"duplicate"`). | `tests/ac/t155_shadow_escalation_hardening.sh:313-368` (AC2a–AC2d + red twin) |
| AC3 | `shadow_val.py` uses `hop_base` instead of `slice_base` across a send-back, or `val_escalate.py` fails to pass explicit `--base` as `--extra-base` to `test_select.py` so pre-slice checks remain excluded. | `tests/ac/t155_shadow_escalation_hardening.sh:371-425` (AC3a–AC3c + red twin) |
| AC4 | `shadow_val.py` counts `unknown`-predicted failures as `hits`, or `val_escalate.py` accepts `<10` distinct slices, retries, partial suite kinds, zero exclusions, or `unknown`-only rows instead of emitting `evidence-stale-or-absent`. | `tests/ac/t155_shadow_escalation_hardening.sh:428-501` (AC4a–AC4c + red twin) |
| AC5 | `telemetry.py` silently truncates check IDs at 200 chars without hashing, `shadow_val.py` lets a later pass overwrite an earlier failure in the same run, or `val_escalate.py` reads only `latest_run` and drops an earlier failing `enforcement` run (`out-of-scope-failure`). | `tests/ac/t155_shadow_escalation_hardening.sh:504-557` (AC5a–AC5d + red twin) |
| AC6 | `tests/ac/t101_goal_verdict_cache.sh` `snap()` still uses `ls -la .` (hashing `..`), `selective-acceptance.md` is created, `affected.py` is edited, or `D1`/`lint.sh` regresses. | `tests/ac/t155_shadow_escalation_hardening.sh:560-592` (AC6) |
