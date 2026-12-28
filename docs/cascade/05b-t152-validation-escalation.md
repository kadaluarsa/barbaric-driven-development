# Stage 05b — T152 automatic escalation to full validation — SPEC

Story T152 ([brief](05b-briefs.md#L226), [series](selective-validation-spec.md#t152)). Add one
canonical, read-only, advisory decision function `decide()` in `tests/lib/val_escalate.py`
(exposed via `bash tests/val_escalate.sh`) that evaluates whether the current hop diff has proven
isolated scope (`targeted`) or must run full validation (`full`), returning **every** applicable
escalation reason across all seven safety conditions without short-circuiting. T153 will invoke
this exact function; in T152 the decision is purely advisory and full runs always continue.
[Plan](plans/05b-t152-validation-escalation.md).

## Before vs after

Today T150 predicts per-check selection (`selected` / `excluded` / `unknown`) and T151 records
shadow validation evidence and open misses, but no single decision function combines diff risk,
selection completeness, evidence freshness, open misses, and out-of-scope failures into a
fail-closed `targeted` vs `full` decision.

```mermaid
flowchart LR
  Sel[T150 select.sh: per-item status] -. no decision gate .-> Loop[Full loop.sh]
  Sh[T151 shadow.sh: evidence + open misses] -. not consulted .-> Loop
```

After T152, `bash tests/val_escalate.sh` (`tests/lib/val_escalate.py:decide()`) evaluates all
seven escalation conditions independently, returns `targeted` only when every safety condition
holds (and `full` with every matching reason code otherwise, plus on any error, timeout, corrupt
evidence, or explicit `--full` / `BDD_FORCE_FULL=1`), and ignores any attempt to narrow `full`
to `targeted`.

```mermaid
flowchart LR
  Diff[Hop diff + plan] --> Dec["val_escalate.py: decide()"]
  Sel[T150 test_select.py] --> Dec
  Sh[T151 committed evidence + HEAD resolutions] --> Dec
  Fail[Optional failure diagnostics / telemetry] --> Dec
  Dec --> Out["ESCALATE decision=targeted|full reasons=... (advisory)"]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Centralizes all seven fail-closed escalation rules in one pure read-only function (`val_escalate.decide()`) reused directly by T153, preventing divergent ad-hoc checks. | Evaluating all seven conditions independently runs `test_select.py` (subprocess with timeout) plus committed T151 evidence parsing (~100–300ms per call). |
| Never short-circuits: a diff hitting multiple risks prints every reason code so humans and logs see the full safety picture at once. | Requires T151 committed evidence (`docs/cascade/shadow-evidence.jsonl`) at the current `selector_version` before any category can return `targeted` (intentional fail-closed rule). |
| Fail-closed on every fault (crash, timeout, corrupt JSONL, missing files) and immune to narrowing flags or env vars; leaves `tests/loop.sh`, `tests/affected.sh`, and `D1` prompt budget untouched. | Purely advisory in T152; no validation time is saved until a human separately signs a category under T153. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t152-validation-escalation",
  "phase": "design",
  "examined": [
    "tests/lib/test_select.py:1",
    "tests/lib/shadow_val.py:1",
    "tests/lib/affected.py:114",
    "tests/ac/t69_gradle_tuning.sh:372",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T152 adds tests/val_escalate.sh and tests/lib/val_escalate.py, updates expected_install in tests/ac/t69_gradle_tuning.sh, and documents val_escalate.sh in USAGE.md; seam.py, loop.sh, enforcement.sh, regress.sh, affected.py, test_select.py, shadow_val.py, hooks, and tests/inv/* stay untouched.",
  "verdict": "clear",
  "reason": "D1 prompt budget is untouched because .claude/hooks/seam.py is not modified. val_escalate.py is purely read-only and advisory, importing/invoking T150 and T151 without changing any existing gate, law selector, or loop behavior.",
  "findings": [],
  "impact": {
    "digest": "f14eeaa34b1778de309bf45932f6e0eca5f499016b98e94022b0ac7585c38761",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T152 only appends USAGE.md docs and does not modify discovery.py; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T152 does not modify discovery.py or affected.py; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "T152 does not modify discovery.py execution-review verification; t145_discovery_execution.sh stays green."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "reason": "T152 reads .cascade/telemetry.tsv read-only without modifying telemetry.py or loop.sh; t149_validator_runtime_telemetry.sh stays green."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "reason": "T152 invokes tests/lib/test_select.py read-only without modifying test_select.py or select_deps.json; t150_dependency_aware_test_selection.sh stays green."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "reason": "T152 reads committed T151 shadow evidence and HEAD resolutions read-only without modifying shadow_val.py; t151_shadow_validation.sh stays green."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "reason": "tests/ac/t69_gradle_tuning.sh expected_install is updated in scope to include ./tests/val_escalate.sh and ./tests/lib/val_escalate.py; T69 AC1-AC9 stay green."
      },
      "UNK-63f0bf45": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repository without a Gradle module map; all four planned files (val_escalate.sh, val_escalate.py, t69_gradle_tuning.sh, USAGE.md) were manually verified against D1, T69, T149, T150, and T151."
      },
      "UNK-654f2bf8": {
        "status": "scope_reviewed",
        "reason": "All 7 direct impact rows and 2 unknown rows were emitted before truncation; the 116 truncated trailing rows are advisory text-hint matches across historical docs."
      }
    }
  }
}
```

## Contract

### 1. Canonical decision function & CLI

`tests/lib/val_escalate.py` exports one canonical decision function:

```python
decide(
    root: str,
    *,
    base: str = "",
    force_full: bool = False,
    failed_checks: list[dict] | None = None,
    select_timeout: float = 20.0,
) -> dict
```

CLI wrapper `tests/val_escalate.sh`:

```
bash tests/val_escalate.sh [--root DIR] [--base SHA] [--full] [--failures-json FILE] [--timeout SEC] [--json]
```

1. **Read-only & advisory**: runs zero checks, writes zero files, and never modifies `.cascade/`
   or git state.
2. **Return shape**:
   - JSON (`--json` / `decide()` return dict):
     `version` (`1`), `decision` (`"targeted"` or `"full"`), `reasons` (ordered list of distinct
     condition codes, empty iff `decision == "targeted"`), `details` (list of
     `{"code": ..., "detail": ...}`), `category`, `selector_version`, `base`, `selected_count`,
     `excluded_count`, `unknown_count`.
   - Text output (default):
     ```
     ESCALATE  decision=targeted|full  category=<cat>  selector_version=<ver>  base=<base>  reasons=<c1,c2|none>
     REASON  <code>  <detail>
     ```
     (one `REASON` line per triggered condition).
3. **Never narrows**:
   - `--full` or `BDD_FORCE_FULL=1` adds `forced-full` and returns `decision="full"`.
   - No flag, option, environment variable, or local file can change `full` to `targeted`.
   - Unknown CLI flags exit 64 with usage on stderr and print no `targeted` decision.
4. **Fail-closed on error**:
   - The entire evaluation inside `decide()` is wrapped in `try ... except Exception`: any
     unexpected exception returns `decision="full"` with reason `internal-error` (exit 0 on CLI,
     never an uncaught traceback and never `targeted`).

### 2. Seven mandatory escalation conditions (evaluated independently, never short-circuited)

`decide()` evaluates all seven helper checks independently so every matching condition is included
in `reasons`:

1. **`shared-enforcement-changed`** (`_check_shared_enforcement`):
   Triggers when any changed path in the hop diff starts with `.githooks/`, `.claude/hooks/`,
   `tests/lib/`, or equals `tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`,
   `tests/barbar.sh`.
2. **`selector-changed`** (`_check_selector_changed`):
   Triggers when any changed path in the hop diff is in the selector/escalation code or data set:
   `tests/lib/test_select.py`, `tests/lib/select_deps.json`, `tests/select.sh`,
   `tests/lib/affected.py`, `tests/lib/discovery.py`, `tests/lib/laws.py`,
   `tests/lib/shadow_val.py`, `tests/shadow.sh`, `tests/lib/val_escalate.py`,
   `tests/val_escalate.sh`.
3. **`unproven-scope`** (`_check_unproven_scope`):
   Triggers when diff collection fails (`unproven` non-empty: no hop base, shallow clone, invalid
   base, git diff error), OR `tests/lib/test_select.py` exits non-zero or times out (also recording
   `selector-timeout`), OR `SELECT` prints `mode=full`, OR any `UNMAPPED` path is emitted, OR any
   item has `status == "unknown"`, OR zero items are returned.
4. **`law-ci-install-changed`** (`_check_law_ci_install`):
   Triggers when any changed path starts with `docs/cascade/laws/`, `tests/inv/`, `.github/`, or
   equals `docs/cascade/envelope.md`, `install.sh`, `tests/dsharp_strength.sh`,
   `tests/retirements.sh`, `tests/pr_laws.sh`.
5. **`category-open-miss`** (`_check_category_open_miss`):
   Reads committed T151 evidence (`docs/cascade/shadow-evidence.jsonl`) and committed human
   resolutions (`HEAD:docs/cascade/shadow-resolutions.md`) strictly — never trusting uncommitted
   local `.cascade/shadow/` files or uncommitted resolutions. Triggers when the diff's `category`
   has >=1 unresolved open miss in committed evidence.
6. **`evidence-stale-or-absent`** (`_check_evidence_current`):
   Triggers when committed `docs/cascade/shadow-evidence.jsonl` is absent, empty, or corrupt/invalid
   JSONL (in which case `corrupt-evidence` is also recorded), OR `selector_version == "unknown"`,
   OR committed evidence has zero valid `real` observations for the diff's `category` matching the
   current `selector_version` (seeded-only observations do not satisfy this condition).
7. **`out-of-scope-failure`** (`_check_out_of_scope_failure`):
   Determines the allowed scope as `planned_paths | changed` (where `planned_paths` are backticked
   repo paths listed under `## In scope this execute` in `docs/cascade/plans/<stage>-<slice>.md`,
   if present). Collects failed selected checks from:
   - explicit `failed_checks` / `--failures-json` (`[{"id": ..., "kind": ..., "failure_paths": [...]}]`), AND
   - automatically from `.cascade/telemetry.tsv` (latest `enforcement`/`regress` run matching the
     current `commit` and `worktree_fp`) paired with repo file paths cited in `.cascade/loop/*.log`
     and `.cascade/regress/*.log` (if present).
   Triggers when any failed selected check cites an existing repo path outside `planned_paths | changed`.

### 3. Committed evidence parsing & fault handling

1. Reading `docs/cascade/shadow-evidence.jsonl` validates every non-empty line is a JSON dict with
   `valid is True` and required keys (`observation_id`, `category`, `source`, `selector_version`,
   `commit`, `misses`). Any malformed JSON or schema violation sets `corrupt_evidence = True`
   (adding `corrupt-evidence` and `evidence-stale-or-absent`) rather than skipping the bad line.
2. `tests/lib/test_select.py` runs in a subprocess with `timeout=select_timeout` (default 20s).
   On `subprocess.TimeoutExpired`, `selector-timeout` and `unproven-scope` are both recorded and
   `decide()` returns `decision="full"`.
3. If `tests/lib/shadow_val.py` or `tests/lib/test_select.py` raises an unexpected exception or is
   unimportable/corrupt, `decide()` catches it and returns `decision="full"` with `internal-error`
   (or `unproven-scope`).

## Acceptance criteria

- **AC1 (`targeted` on isolated change, `--full` / `BDD_FORCE_FULL=1`, no narrowing flag):**
  On an installed copy (`install.sh --no-plugin`) with an isolated product change, complete
  dependency records, and current committed `real` T151 evidence with 0 open misses,
  `bash tests/val_escalate.sh` returns `targeted` (`reasons=[]`, exit 0). `--full` and
  `BDD_FORCE_FULL=1` return `full` (`forced-full`). Narrowing env vars cannot turn `full` into
  `targeted`, and unknown flags exit 64 without printing `targeted`.
- **AC2 (Every one of the 7 conditions returns `full` and names its condition):**
  Individual fixtures for `shared-enforcement-changed`, `selector-changed`, `unproven-scope`
  (missing record, unmapped file, `NONE` hop, shallow clone), `law-ci-install-changed`
  (`install.sh`, `docs/cascade/laws/`, `.github/`), `category-open-miss`,
  `evidence-stale-or-absent` (absent, stale `selector_version`, seeded-only), and
  `out-of-scope-failure` (both `--failures-json` and live telemetry + `.cascade/loop/*.log`, plus
  in-scope failure staying `targeted`) each return `full` naming the condition.
- **AC3 (Multi-condition non-short-circuiting):**
  Fixtures combining multiple simultaneous conditions (`law-ci-install-changed` +
  `category-open-miss` + `out-of-scope-failure`, and `shared-enforcement-changed` +
  `selector-changed`) return `full` and name EVERY active condition in both JSON and text output.
- **AC4 (Crash, timeout, corrupt evidence -> `full`; advisory-only & non-interference):**
  Corrupt `shadow-evidence.jsonl` returns `full` (`corrupt-evidence` + `evidence-stale-or-absent`);
  a slow selector exceeding `--timeout` returns `full` (`selector-timeout` + `unproven-scope`);
  a crashing `shadow_val.py` returns `full` (`internal-error`); `val_escalate.sh` writes zero files;
  `tests/loop.sh` still runs full checks when `val_escalate.sh` says `targeted`; and
  `tests/affected.sh` output is unchanged.
- **AC5 (7/7 red twins):**
  Deleting any single one of the seven condition calls in a temporary copy of `val_escalate.py`
  causes that condition's isolated single-condition fixture to fail (returning `targeted` instead
  of `full`), proving every condition is live and independently verified.
