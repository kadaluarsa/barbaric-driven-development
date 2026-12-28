# Stage 05b — T152 automatic escalation to full validation — SPEC

Story T152 ([brief](05b-briefs.md#L226), [series](selective-validation-spec.md#t152)). Add one
canonical, read-only, advisory decision function `decide()` in `tests/lib/val_escalate.py`
(exposed via `bash tests/val_escalate.sh`) that evaluates the full slice from `affected.slice_base`,
determines whether the diff has proven isolated scope (`targeted`) or must run full validation
(`full`), returns **every** applicable escalation reason across all seven safety conditions without
short-circuiting, and emits T153-ready selection IDs and digests from the same evaluation. In T152
the decision is purely advisory and full runs always continue.
[Plan](plans/05b-t152-validation-escalation.md).

## Before vs after

Today T150 predicts per-check selection (`selected` / `excluded` / `unknown`) and T151 records
shadow validation evidence and open misses, but no single decision function combines full-slice
diff risk, selection completeness, committed failing-run evidence freshness, open/unpromoted
misses, and out-of-scope failures into a fail-closed `targeted` vs `full` decision.

```mermaid
flowchart LR
  Sel[T150 select.sh: per-item status] -. no decision gate .-> Loop[Full loop.sh]
  Sh[T151 shadow.sh: evidence + open misses] -. not consulted .-> Loop
```

After T152, `bash tests/val_escalate.sh` (`tests/lib/val_escalate.py:decide()`) evaluates all
seven escalation conditions independently across the whole slice (`slice_base`), returns `targeted`
only when every safety condition holds (and `full` with every matching reason code otherwise, plus
on any error, `SystemExit`, timeout, corrupt evidence, or explicit `--full` / `BDD_FORCE_FULL=1`),
and prevents any flag, environment variable, or uncommitted local file from narrowing `full` to
`targeted`.

```mermaid
flowchart LR
  Diff["Slice diff (slice_base) + frozen hop-open plan"] --> Dec["val_escalate.py: decide()"]
  Sel["T150 test_select.py (deadline-bounded)"] --> Dec
  Sh["T151 HEAD evidence + HEAD resolutions + local unpromoted misses"] --> Dec
  Fail["Optional failure diagnostics / run-bound telemetry"] --> Dec
  Dec --> Out["ESCALATE decision=targeted|full reasons=... + T153 IDs & digests"]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Centralizes all seven fail-closed escalation rules in one pure read-only function (`val_escalate.decide()`) returning exact selection IDs, commit, worktree fingerprint, and digests so T153 never re-runs selection on a changed tree. | Evaluating all seven conditions independently via deadline-bounded `test_select.py` and `shadow_val.py` subprocesses takes ~150–400ms per call. |
| Evaluates the entire slice from `affected.slice_base`, requires committed `HEAD` failing-run evidence (`green_run == False`), widens on working-tree corruption or unpromoted local misses, and fails closed on unattributed failures. | A category with only green runs (`no evidence`) or only uncommitted evidence stays `full` until real failing evidence is promoted and committed (intentional fail-closed rule). |
| Per-condition error isolation keeps earlier reasons even when a later helper crashes or calls `SystemExit`; immune to `--base`, `CASCADE_HOPSTATE`, or narrowing env vars; leaves `tests/loop.sh`, `tests/affected.sh`, and `D1` prompt budget untouched. | Purely advisory in T152; no validation time is saved until a human separately signs a category under T153. |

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
  "reason": "D1 prompt budget is untouched because .claude/hooks/seam.py is not modified. val_escalate.py is purely read-only and advisory, invoking T150 and T151 in deadline-bounded subprocesses without changing any existing gate, law selector, or loop behavior.",
  "findings": [],
  "impact": {
    "digest": "f3ccbfd1f44764657d03017e6d65b9b1f7d62409730ac0c1f23f9ec14510bfec",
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
        "reason": "T152 invokes tests/lib/shadow_val.py and reads committed HEAD evidence read-only without modifying shadow_val.py; t151_shadow_validation.sh stays green."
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

### 1. Canonical decision function, CLI & T153-ready return payload

`tests/lib/val_escalate.py` exports one canonical decision function:

```python
decide(
    root: str,
    *,
    base: str = "",
    force_full: bool = False,
    failed_checks: list[dict] | None = None,
    failures_json: str = "",
    select_timeout: float = 20.0,
) -> dict
```

CLI wrapper `tests/val_escalate.sh`:

```
bash tests/val_escalate.sh [--root DIR] [--base SHA] [--full] [--failures-json FILE] [--timeout SEC] [--json]
```

1. **Read-only & advisory**: runs zero checks and writes zero files (including gitignored `.cascade/`).
2. **T153-ready return shape** (all computed from the same evaluation so T153 never re-runs
   selection on a drifted tree):
   - JSON (`--json` / `decide()` return dict):
     - `version` (`1`), `decision` (`"targeted"` or `"full"`), `reasons` (ordered list of distinct
       condition codes, empty iff `decision == "targeted"`), `details` (list of
       `{"code": ..., "detail": ...}`),
     - `category`, `selector_version`, `commit` (`HEAD` SHA), `worktree_fp` (`cascade_worktree_sha`),
       `base` (effective slice base label), `slice_base`, `hop_base`,
     - `selected_count`, `excluded_count`, `unknown_count`,
     - `selected_ids`: `{"enforcement": [...], "regress": [...]}`,
     - `excluded_ids`: `{"enforcement": [...], "regress": [...]}`,
     - `unknown_ids`: `{"enforcement": [...], "regress": [...]}`,
     - `selection_digest`: SHA-256 hex digest of canonical JSON of
       `{"commit", "worktree_fp", "selector_version", "items"}`,
     - `evidence_digest`: SHA-256 hex digest of `HEAD:docs/cascade/shadow-evidence.jsonl` (or `""`
       when absent).
   - Text output (default):
     ```
     ESCALATE  decision=targeted|full  category=<cat>  selector_version=<ver>  base=<base>  reasons=<c1,c2|none>
     REASON  <code>  <detail>
     ```
3. **Never narrows (`--base`, env vars, local files)**:
   - `--full` or `BDD_FORCE_FULL=1` adds `forced-full` and returns `decision="full"`.
   - `CASCADE_HOPSTATE`, `CASCADE_ENVELOPE`, `CASCADE_GATE_HOP`, `CASCADE_GATE_ROOT` are ignored
     (stripped in subprocesses and never used to resolve `slice_base`/`hop_base`) so environment
     overrides cannot narrow the diff.
   - An explicit `--base SHA` is strictly **additive**: `decide()` always resolves canonical
     `slice_base` from `affected.slice_base` and unions `changed(slice_base) | changed(base)` (and
     runs `test_select.py --base <slice_base>` plus `--base <explicit_base>`, combining any
     `unknown`/`unmapped` statuses conservatively). Passing `--base HEAD` can never hide earlier
     risky commits in the slice.
   - No flag, environment variable, or uncommitted local file can change `full` to `targeted`.
   - Unknown CLI flags exit **64** with usage on stderr and print no `targeted` decision.
4. **Per-step error isolation & shared deadline**:
   - All subprocesses (`test_select.py`, `shadow_val.py`, `git`, `cascade_worktree_sha`) share a
     single monotonic deadline (`deadline = monotonic() + select_timeout`, default 20s) so a hang
     in `test_select.py` OR `shadow_val.py` triggers `selector-timeout` / `evaluation-timeout` +
     `unproven-scope` (or `internal-error`) within `select_timeout`.
   - Each independent evaluation step and each condition check catches `BaseException` (re-raising
     only `KeyboardInterrupt`), recording `internal-error` WITHOUT discarding any earlier or later
     reasons (including when a helper raises `SystemExit`).
   - Malformed or unreadable `--failures-json` is handled inside `decide()`, adding both
     `out-of-scope-failure` and `internal-error` and returning `decision="full"` (exit 0).

### 2. Seven mandatory escalation conditions (independent single-line dispatch)

`decide()` runs each of the seven named condition helpers on its own single line
`add(_check_<name>(...))` (never short-circuiting) and supports running `val_escalate.py` from any
directory with `--root <repo>` (loading sibling helpers from `<root>/tests/lib` via subprocesses /
`root` paths) so red twins can delete any single `add(_check_...(...))` call without modifying the
target repository's git tree:

1. **`shared-enforcement-changed`** (`_check_shared_enforcement`):
   Triggers when any path in `changed` (from `slice_base`, unioned with any explicit `--base`)
   starts with `.githooks/`, `.claude/hooks/`, `tests/lib/`, or equals any core enforcement/gate
   script: `tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`, `tests/barbar.sh`,
   `tests/mutants.sh`, `tests/oracle.sh`, `tests/switch.sh`, `tests/critique.sh`,
   `tests/diverge.sh`, `tests/discovery.sh`, `tests/audit.sh`, `tests/lint.sh`, `tests/goal.sh`.
2. **`selector-changed`** (`_check_selector_changed`):
   Triggers when any path in `changed` is in the selector/shadow/escalation code or data set:
   `tests/lib/test_select.py`, `tests/lib/select_deps.json`, `tests/select.sh`,
   `tests/lib/affected.py`, `tests/lib/discovery.py`, `tests/lib/laws.py`,
   `tests/lib/shadow_val.py`, `tests/shadow.sh`, `tests/lib/val_escalate.py`,
   `tests/val_escalate.sh`.
3. **`unproven-scope`** (`_check_unproven_scope`):
   Triggers when `slice_base` or diff collection fails (`unproven` non-empty: no hop base, shallow
   clone, invalid base, git diff error), OR `test_select.py` exits non-zero or times out (also
   recording `selector-timeout`), OR `SELECT` prints `mode=full`, OR any `UNMAPPED` path is
   emitted, OR any item has `status == "unknown"`, OR zero items are returned.
4. **`law-ci-install-changed`** (`_check_law_ci_install`):
   Triggers when any path in `changed` starts with `docs/cascade/laws/`, `tests/inv/`, `.github/`,
   or equals `docs/cascade/envelope.md`, `docs/cascade/regress.md`, `AGENTS.md`, `install.sh`,
   `tests/dsharp_strength.sh`, `tests/retirements.sh`, `tests/pr_laws.sh`.
5. **`category-open-miss`** (`_check_category_open_miss`):
   Reuses `tests/lib/shadow_val.py report --root <root> --json` (full view: committed + unpromoted
   local observations) and `report --root <root> --committed-only --json` (both honoring strictly
   `HEAD:docs/cascade/shadow-resolutions.md` and git-ancestry recurrence reopening). Triggers when
   the diff's `category` has >=1 unresolved open miss in EITHER committed evidence OR unpromoted
   local `.cascade/shadow/observations.jsonl` (so an agent cannot hide a miss by not promoting it).
6. **`evidence-stale-or-absent`** (`_check_evidence_current`):
   Reads committed evidence **strictly from `git show HEAD:docs/cascade/shadow-evidence.jsonl`**
   (never letting an uncommitted working-tree row satisfy freshness!) and also inspects the
   working-tree `docs/cascade/shadow-evidence.jsonl` (if present) for corruption.
   - Any malformed JSON or invalid schema line in EITHER `HEAD` OR the working-tree evidence file
     records `corrupt-evidence` and triggers `evidence-stale-or-absent`.
   - Triggers when `HEAD:docs/cascade/shadow-evidence.jsonl` is absent/empty, `selector_version == "unknown"`,
     or `HEAD` contains zero valid committed `real` **failing** observations (`source == "real"`,
     `valid == True`, `green_run == False`, `hits + len(misses) > 0`) for the diff's `category` at
     the current `selector_version` (green-only runs and seeded-only runs do NOT satisfy this check).
7. **`out-of-scope-failure`** (`_check_out_of_scope_failure`):
   - Reads `planned_paths` strictly from the slice-opening commit
     `git show <slice_base>:docs/cascade/plans/<stage>-<slice>.md` (never uncommitted EXECUTE plan
     edits); allowed scope is `planned_paths | changed`.
   - Collects failed selected checks from:
     (a) explicit `failed_checks` / `--failures-json` (`[{"id", "kind", "failure_paths"}]`), AND
     (b) latest `.cascade/telemetry.tsv` run matching current `commit` and `worktree_fp` (only
         binding `.cascade/loop/*.log` / `.cascade/regress/*.log` whose `mtime >= run_start_ms`
         when the failure ran inside that loop and the log explicitly matches that check ID).
   - **Fail-closed attribution**: triggers if ANY failed selected check cites an existing repo path
     outside `planned_paths | changed`, OR has empty/unattributable failure paths (no matching
     run-bound log, missing `failure_paths`, or no in-scope path found).

## Acceptance criteria

- **AC1 (`targeted` on isolated change, T153 payload, `--full`/`BDD_FORCE_FULL=1`, no narrowing via `--base`/`CASCADE_HOPSTATE`/env/flags):**
  On an installed copy (`install.sh --no-plugin`) with an isolated product change, complete
  dependency records, and committed `HEAD` failing `real` T151 evidence with 0 open misses,
  `bash tests/val_escalate.sh` returns `targeted` (`reasons=[]`, exit 0) and populates `commit`,
  `worktree_fp`, `slice_base`, `hop_base`, `selected_ids`, `excluded_ids`, `unknown_ids`,
  `selection_digest`, and `evidence_digest`. `--full` and `BDD_FORCE_FULL=1` return `full`
  (`forced-full`). `--base HEAD` cannot hide an earlier committed `tests/lib/` edit in the slice,
  `CASCADE_HOPSTATE` cannot narrow, narrowing env vars have no effect, and unknown `--targeted`
  exits exactly **64** without printing `targeted`.
- **AC2 (All 7 conditions, send-back `slice_base`, `HEAD`-only evidence, unpromoted miss, resolution lifecycle, fail-closed attribution, gate scripts & `regress.md`):**
  Individual fixtures for all 7 conditions return `full` naming their condition, including:
  - `shared-enforcement-changed`: `tests/loop.sh`, `tests/mutants.sh`, and an autopilot send-back
    (`EXECUTE -> GENERATE -> EXECUTE`) hiding an earlier `tests/lib/` edit before `hop_base`;
  - `selector-changed`: `tests/select.sh`;
  - `unproven-scope`: incomplete record, unmapped file, `NONE` hop, shallow clone;
  - `law-ci-install-changed`: `install.sh`, `.github/`, `docs/cascade/laws/`, and `docs/cascade/regress.md`;
  - `category-open-miss`: committed open miss, unpromoted local miss in `.cascade/shadow/observations.jsonl`,
    uncommitted resolution leaves miss open, committed human-signed resolution clears miss -> `targeted`,
    post-resolution recurrence reopens miss -> `full`;
  - `evidence-stale-or-absent`: stale `selector_version`, absent evidence, seeded-only evidence,
    green-only evidence, and forged uncommitted `real` row in working tree;
  - `out-of-scope-failure`: `--failures-json` out-of-scope path, empty `failure_paths: []`,
    uncommitted plan edit trying to whitelist out-of-scope path (ignored because plan is read from
    `slice_base`), standalone failing `enforcement.sh` with no loop log, live failing loop log citing
    out-of-scope path, while an in-scope `--failures-json` stays `targeted`.
- **AC3 (Multi-condition non-short-circuiting):**
  Fixtures combining multiple simultaneous conditions (`law-ci-install-changed` +
  `category-open-miss` + `out-of-scope-failure`, and `shared-enforcement-changed` +
  `selector-changed`) return `full` and name EVERY active condition in both JSON and text output.
- **AC4 (Corrupt evidence, timeout, crash, `SystemExit`, malformed `--failures-json`, combined crash + condition, true zero-write & `affected.sh` parity):**
  Corrupt `HEAD` or working-tree `shadow-evidence.jsonl` returns `full` (`corrupt-evidence` +
  `evidence-stale-or-absent`); a slow selector OR slow `shadow_val.py` exceeding `--timeout` returns
  `full` within the deadline; crashing `shadow_val.py` (both `RuntimeError` and `sys.exit(1)`)
  returns `full` (`internal-error`) while preserving simultaneous `law-ci-install-changed`;
  malformed `--failures-json` returns `full` (`out-of-scope-failure` + `internal-error`);
  full-tree file hashing (including `.cascade/`) proves zero writes; `tests/loop.sh` still runs
  full checks when `val_escalate.sh` says `targeted`; and `tests/affected.sh` matches a pre-run
  baseline after running `val_escalate.sh`.
- **AC5 (7/7 red twins):**
  Running external copies of `val_escalate.py` with each single `add(_check_...(...))` line replaced
  by `pass` flips each of the 7 isolated single-condition fixtures from `full` to `targeted`.
