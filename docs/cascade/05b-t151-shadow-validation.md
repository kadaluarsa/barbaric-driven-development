# Stage 05b — T151 shadow validation and missed-failure detection — SPEC

Story T151 ([brief](05b-briefs.md#L222), [series](selective-validation-spec.md#t151)). Measure
the real-world accuracy and time-saving potential of T150 dependency-aware test selection before
any hop edge is ever allowed to skip a check: save T150's prediction before a full run (bound to
commit, worktree fingerprint, and selector version), compare it against T149 runtime telemetry
results after the run, record hits, misses, excluded wall time, and full-selection fraction per
change category, promote accepted evidence into committed git storage, and keep every miss open
until a human records its cause and a reproducing test inside a human-owned `<EDIT>` block.
[Plan](plans/05b-t151-shadow-validation.md).

## Before vs after

Today T150 predicts `selected` / `excluded` / `unknown` on demand, and T149 records per-validator
and per-enforcement-check timings in `.cascade/telemetry.tsv`, but nothing binds a pre-run
prediction to a completed full run or tracks missed failures across slices.

```mermaid
flowchart LR
  Sel[T150 select.sh: ad-hoc prediction] -. not compared .-> Loop[Full loop.sh / enforcement.sh / regress.sh]
  Loop --> Tel[T149 telemetry.tsv: timings only]
```

After T151, `bash tests/shadow.sh` (`tests/lib/shadow_val.py`) saves the prediction before the
full run, validates and compares it against T149 telemetry after the run (rejecting backdated,
tree-drifted, incomplete, missing-result, or skipped-check runs), records category metrics
separating green runs (`no evidence`), distinct slices vs attempts, and seeded vs real faults,
promotes accepted observations into committed `docs/cascade/shadow-evidence.jsonl`, and checks
human-signed `<EDIT>` miss resolutions in `docs/cascade/shadow-resolutions.md` — while full runs
always decide every verdict identically with shadow mode on, off, or broken.

```mermaid
flowchart LR
  Pre["shadow.sh predict (before run)"] --> Run["Full loop.sh + enforcement.sh + regress.sh"]
  Run --> Tel["T149 .cascade/telemetry.tsv"]
  Pre --> Cmp["shadow.sh compare (validates fp/ts/complete/no-skip)"]
  Tel --> Cmp
  Cmp --> Local[".cascade/shadow/observations.jsonl (local)"]
  Local -->|promote| Git["docs/cascade/shadow-evidence.jsonl (git)"]
  Git --> Rep["shadow.sh report [--committed-only] [--json]"]
  Res["docs/cascade/shadow-resolutions.md (<EDIT>)"] --> Rep
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Quantifies T150 selection accuracy (`hits`, `misses`, `open_misses`), excluded wall time from T149 (`excluded_ms`), and `full_frac` per change category across real slices before T152/T153. | Adds a lightweight best-effort pre/post Python call in `tests/loop.sh` only when `tests/enforcement.sh` or `REGRESS:` lines are present (0ms overhead in repos with neither). |
| Prevents inflated confidence: green runs report `no evidence` (never `100%`), retries count as one distinct slice, seeded faults stay isolated from real failures, and backdated/drifted/incomplete/skipped runs are rejected. | Requires explicit `bash tests/shadow.sh promote` to copy local `.cascade/shadow/` evidence into committed `docs/cascade/shadow-evidence.jsonl` so `tests/loop.sh` never dirties the worktree or invalidates `.cascade/loop-receipt`. |
| Reuses `.githooks/pre-commit`'s existing `<EDIT>` guard (I15) on `docs/cascade/shadow-resolutions.md` so closing a miss requires human approval, a non-empty cause, and an existing reproducing test file without altering hook files. | Closing a miss requires committing a human-signed `<EDIT>` entry in `docs/cascade/shadow-resolutions.md` (intentional human gate). |

## Law discovery

```json
{
  "version": 1,
  "slice": "t151-shadow-validation",
  "phase": "design",
  "examined": [
    "tests/loop.sh:215",
    "tests/loop.sh:420",
    "tests/regress.sh:1",
    "tests/lib/telemetry.py:1",
    "tests/lib/test_select.py:1",
    ".githooks/pre-commit:313",
    "tests/ac/t69_gradle_tuning.sh:374",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T151 adds tests/shadow.sh and tests/lib/shadow_val.py, wires best-effort zero-output shadow hooks into tests/loop.sh and T149 telemetry hooks into tests/regress.sh, ignores .cascade/shadow/ in .gitignore and install.sh, updates expected_install in tests/ac/t69_gradle_tuning.sh, and documents shadow validation in USAGE.md; seam.py, affected.py, enforcement.sh, test_select.py, select_deps.json, and all hooks stay untouched.",
  "verdict": "clear",
  "reason": "D1 prompt budget is untouched because .claude/hooks/seam.py is not modified. Shadow hooks in tests/loop.sh and telemetry hooks in tests/regress.sh are silent and fail-open, preserving exact stdout/stderr, exit codes, and receipts. Human-owned miss resolutions reuse the existing pre-commit <EDIT> guard on docs/cascade/shadow-resolutions.md.",
  "findings": [],
  "impact": {
    "digest": "8c0fc48a47dac1593e1adc38c7c16d8d70be790f721d087f9cbc43f1447ea627",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T151 only appends USAGE.md docs and does not modify discovery.py decision logic; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T151 does not modify discovery.py or affected.py; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "T151 does not modify discovery.py execution-review verification; t145_discovery_execution.sh stays green."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "reason": "T151 reads T149 .cascade/telemetry.tsv and invokes tests/loop.sh shadow hooks only when enforcement.sh or REGRESS: lines exist (and before _tel_t0), preserving T149 timing tolerances and stdout/stderr parity; t149_validator_runtime_telemetry.sh stays green."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "reason": "T151 calls tests/lib/test_select.py read-only without modifying test_select.py or select_deps.json; t150_dependency_aware_test_selection.sh stays green."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "reason": "tests/ac/t69_gradle_tuning.sh expected_install is updated in scope to include ./tests/shadow.sh and ./tests/lib/shadow_val.py; T69 AC1-AC9 stay green."
      },
      "UNK-392971ad": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repository without a Gradle module map; all planned paths (shadow.sh, shadow_val.py, loop.sh, regress.sh, install.sh, .gitignore, t69_gradle_tuning.sh, USAGE.md) were manually inspected against D1, T69, T149, and T150."
      },
      "UNK-1661ee99": {
        "status": "scope_reviewed",
        "reason": "All 6 direct impact rows and 2 unknown rows were emitted before truncation; the 137 truncated trailing rows are advisory text-hint matches across historical docs."
      }
    }
  }
}
```

## Contract

### 1. Selector version and change category

1. `selector_version` is the first 16 lowercase hex characters of SHA-256 over the sorted paths
   `tests/lib/select_deps.json` and `tests/lib/test_select.py` (`"<rel>\0<bytes>\n"`), or
   `"unknown"` if either file is missing or unreadable. Any edit to the selector or its dependency
   records changes `selector_version`.
2. `category` is classified deterministically from the hop diff's changed paths (empty or unproven
   diff -> `unknown`):
   - `shared-infra`: any path under `.githooks/`, `.claude/hooks/`, `tests/lib/`, `.github/`,
     `docs/cascade/laws/`, or equal to `tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`,
     `tests/barbar.sh`, `install.sh`, `docs/cascade/envelope.md`.
   - `docs-only`: all changed paths are docs/cascade/top-level markdown (`docs/`, `.cascade/`,
     `.gitignore`, `README.md`, `CHANGELOG.md`, `USAGE.md`, `AGENTS.md`, `CLAUDE.md`,
     `CONTROL-LINE.md`, `LICENSE`).
   - `tests-only`: all non-doc changed paths start with `tests/` or `evals/`.
   - `isolated-product`: all non-doc changed paths share a single top-level directory outside
     shared-infra/tests.
   - `multi-module`: non-doc changed paths span two or more top-level directories.

### 2. Pre-run prediction (`bash tests/shadow.sh predict`)

```
bash tests/shadow.sh predict [--root DIR] [--run-id ID] [--commit SHA] [--fp SHA] [--slice SLUG] [--base SHA] [--source real|seeded]
```

1. **Late-prediction refusal (fail-closed)**:
   - Refuse (exit 2, print `SHADOW REFUSED: ...`, write nothing) if `.cascade/shadow/pred-<run_id>.json`
     already exists.
   - Refuse (exit 2, print `SHADOW REFUSED: late prediction ...`, write nothing) if
     `.cascade/telemetry.tsv` already contains any row whose `run_id == <run_id>` or
     `parent_run_id == <run_id>`.
2. Runs `tests/lib/test_select.py` read-only with a bounded timeout (20s). If the selector fails,
   crashes, or times out, Rule #1 applies: every discovered `enforcement` / `regress` item is
   recorded as `status="unknown"` (`mode="full"`), never `excluded`.
3. Captures `created_ms` (epoch ms), `telemetry_lines` (existing line count of
   `.cascade/telemetry.tsv`), `commit` (`HEAD`), `worktree_fp` (from `cascade_worktree_sha`),
   `slice`, `selector_version`, `category`, `base`, `mode`, `source` (`real` default or `seeded`),
   and `items` (`[{kind, id, status, reason_type, source}, ...]`).
4. Writes `.cascade/shadow/pred-<run_id>.json` atomically (`tmp` + `os.replace`) and prints:
   `SHADOW_PREDICT  run_id=<id>  slice=<slice>  category=<cat>  selector_version=<ver>  items=<n>  excluded=<e>  source=<src>`.

### 3. Post-run comparison (`bash tests/shadow.sh compare`)

```
bash tests/shadow.sh compare [--root DIR] --run-id ID [--results-run RID]
```

1. Loads `.cascade/shadow/pred-<run_id>.json`. If missing, prints
   `SHADOW INVALID  run_id=<id>  reasons=missing-prediction` and exits 2.
2. Reads `.cascade/telemetry.tsv` with 0-based line indices and selects matching result runs of
   `kind in ("enforcement", "regress")` (matching `run_id == RID` / `parent == RID` when
   `--results-run` is given, else `run_id == <run_id>` or `parent == <run_id>`), plus any matching
   parent `loop` run row.
3. Validates all integrity conditions (collecting every violation into `invalid_reasons`):
   - `late-prediction`: any matched telemetry row has `line_idx < pred.telemetry_lines` or
     `ts_ms < pred.created_ms`.
   - `tree-changed`: current `HEAD != pred.commit`, current `worktree_fp != pred.worktree_fp`, or
     any matched telemetry row has `commit != pred.commit` or `fp != pred.worktree_fp`.
   - `incomplete-run`: any matched `enforcement`, `regress`, or parent `loop` run has `result == "incomplete"`
     or lacks a completed `mode == "run"` row (`pass`/`fail`).
   - `skipped-check`: any matched check row (`mode not in ("run", "setup")`) in a covered kind has
     `result == "skip"`.
   - `missing-result`: zero covered kinds (`enforcement` / `regress`) have telemetry rows, OR for
     any covered kind that ran, the set of predicted check IDs differs from the set of observed
     `pass`/`fail` check IDs (missing result or unexpected check).
4. **If any invalidity condition holds**:
   - Appends a record with `valid: false` and `invalid_reasons` to `.cascade/shadow/observations.jsonl`
     (lock-protected via `fcntl.flock`, capped at 5000 lines).
   - Prints `SHADOW INVALID  run_id=<id>  reasons=<r1,r2,...>` and exits **1**.
5. **If valid**:
   - For all items in `covered_kinds`:
     - Counts `total_checks`, `selected_count`, `unknown_count`, `excluded_count`,
       `all_selected = (excluded_count == 0)`.
     - Sums `total_ms` across all compared checks and `excluded_ms` across `status == "excluded"`
       checks using T149 telemetry `dur_ms`.
     - For every check with `result == "fail"`:
       - `status in ("selected", "unknown")` -> increments `hits`.
       - `status == "excluded"` -> appends a miss object `{miss_id, kind, id, reason_type, source, dur_ms}`
         where `miss_id = "miss-" + sha256(f"{category}\0{slice}\0{kind}\0{id}\0{selector_version}").hexdigest()[:12]`.
     - `green_run = (len(failed_checks) == 0)`.
   - Appends the valid observation (deduplicated by `observation_id`) to
     `.cascade/shadow/observations.jsonl` under `fcntl.flock` (5000-line cap).
   - Prints one `SHADOW MISS  miss_id=...  category=...  slice=...  kind=...  check=...  dur_ms=...  source=...`
     line per miss, then `SHADOW OK  obs=...  run_id=...  category=...  slice=...  source=...  checks=...  excluded=...  hits=...  misses=...  excluded_ms=...  total_ms=...  all_selected=...  green=...`,
     and exits 0.

### 4. Committed evidence promotion (`bash tests/shadow.sh promote`)

```
bash tests/shadow.sh promote [--root DIR] [--run-id ID | --all]
```

1. Reads `.cascade/shadow/observations.jsonl`, keeps only `valid == true` observations (filtered by
   `--run-id` if provided), and appends any observation whose `observation_id` is not already in
   `docs/cascade/shadow-evidence.jsonl` (compact JSON with `sort_keys=True`, one record per line).
2. Invalid observations are never promoted; re-running `promote` on already-promoted observations
   adds 0 lines and leaves `docs/cascade/shadow-evidence.jsonl` byte-identical.
3. Prints `SHADOW PROMOTE  added=<n>  skipped_invalid=<inv>  already_present=<dup>  total=<tot>  path=docs/cascade/shadow-evidence.jsonl`.

### 5. Human-owned miss resolutions (`docs/cascade/shadow-resolutions.md`)

1. A miss stays `open` until a human records a resolution inside an `<EDIT>...</EDIT>` block in
   `docs/cascade/shadow-resolutions.md` matching:
   ```
   MISS_RESOLVED: miss=<miss_id> cause=<non-empty cause> test=<repo-relative test path>
   ```
2. `shadow_val.py` parses `<EDIT>...</EDIT>` blocks only; lines outside `<EDIT>` are ignored.
3. A resolution is valid only when `cause` is non-empty and not a placeholder (`TODO`, `TBD`,
   `{{...}}`) AND `test` resolves to an existing regular file strictly inside `root`.
4. Because `.githooks/pre-commit` enforces human ownership on every `<EDIT>` block under `docs/*.md`,
   agent commits attempting to add or edit a miss resolution are blocked automatically without
   modifying hook code.

### 6. Category report (`bash tests/shadow.sh report`)

```
bash tests/shadow.sh report [--root DIR] [--committed-only] [--source all|real|seeded] [--json]
```

1. Loads committed `docs/cascade/shadow-evidence.jsonl` plus (unless `--committed-only`) local
   `.cascade/shadow/observations.jsonl`, deduplicating by `observation_id` (committed wins).
2. Aggregates valid observations per `(source, category)`, keeping `real` and `seeded` completely
   separate:
   - `attempts`: valid observation count.
   - `slices`: distinct `slice` count across valid observations (retries in one slice count once).
   - `green_runs`: valid observations with 0 failures.
   - `failing_runs`: valid observations with >=1 failure.
   - `failing_slices`: distinct `slice` count with >=1 failure.
   - `hits`, `misses`, `open_misses`, `resolved_misses`.
   - `excluded_ms_median`, `excluded_ms_total`, `full_selected_runs`, `full_frac` (`k/n (pct%)`).
   - `current_ver`: count of valid observations matching current `selector_version`.
   - `accuracy`: **`no evidence`** whenever `hits + misses == 0` (never `100%` or `100.0%`!),
     otherwise `f"{100.0 * hits / (hits + misses):.1f}%"`.
3. Prints `SHADOW empty  selector_version=<ver>` when no valid or invalid observations exist;
   otherwise prints `CATEGORY`, `OPEN_MISS`, `RESOLVED_MISS`, optional `INVALID`, and `SUMMARY`
   lines (or structured JSON with `--json`).

### 7. Wiring in `tests/loop.sh` and `tests/regress.sh`

1. `tests/loop.sh`:
   - Calls `shadow_val.py predict` **before** `_tel_t0` / `_tel start`, and `shadow_val.py compare`
     **after** `_tel finish` (on both pass and fail exits), ONLY when `BDD_SHADOW != off`,
     `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE` are unset, `tests/lib/shadow_val.py` exists, and either
     `tests/enforcement.sh` exists or `docs/cascade/regress.md` contains a `REGRESS:` line.
   - Both calls redirect stdout+stderr to `/dev/null` and end in `|| true`. Full loop verdict,
     output, exit code, and `.cascade/loop-receipt` are identical with shadow on, off, and broken.
2. `tests/regress.sh`:
   - Records best-effort silent fail-open T149 telemetry (`kind=regress`, `parent=${BDD_TELEMETRY_PARENT:--}`,
     `mode=regress`) for each `pass`/`fail`/`skip` line plus `regress:run` and `regress:setup` in
     `.cascade/telemetry.tsv`, without changing stdout, stderr, exit codes, shard receipts, or
     `--gate`/`--ci` behavior.
3. `.gitignore` and `install.sh` ignore `.cascade/shadow/`; `tests/ac/t69_gradle_tuning.sh`
   includes `./tests/shadow.sh` and `./tests/lib/shadow_val.py` in `expected_install`.

## Acceptance criteria

- **AC1 (Miss detection, hit/miss accounting, T149 excluded time, installed repo):** On an
  installed copy (`install.sh --no-plugin`) with an isolated product change, an excluded failing
  enforcement check records 1 miss naming the check, a selected failing check records 1 hit,
  excluded wall time reflects T149 durations, and `tests/regress.sh` telemetry + shadow comparison
  records excluded failing `REGRESS:` lines identically.
- **AC2 (Invalid comparisons & late predictions refused):** An edit between `predict` and
  `compare` is rejected (`tree-changed`), a prediction requested after telemetry results already
  exist is refused (`SHADOW REFUSED`), comparing a newer prediction against earlier telemetry is
  rejected (`late-prediction`), and skipped checks (`skipped-check`) or incomplete/missing results
  (`incomplete-run`, `missing-result`) are rejected and excluded from valid category metrics.
- **AC3 (`no evidence` on green runs, distinct slices vs attempts, full fraction, seeded separation):**
  Repeated green runs in one slice report `attempts=3`, `slices=1`, `green_runs=3`, and `no evidence`
  (never `100%`); repeated failing attempts in one slice count as 1 distinct failing slice; shared-infra
  changes record `full_frac=1/1 (100.0%)`; and `--source seeded` failures appear in a separate
  `source=seeded` bucket without altering `source=real` metrics.
- **AC4 (Committed git evidence & human `<EDIT>` miss resolution):** `tests/shadow.sh promote`
  writes valid observations idempotently to `docs/cascade/shadow-evidence.jsonl` (skipping invalid
  rows), surviving complete deletion of `.cascade/shadow/` under `report --committed-only`. Misses
  stay open for resolutions outside `<EDIT>`, with placeholder `cause`, or with nonexistent `test`;
  agent commits editing `<EDIT>` in `docs/cascade/shadow-resolutions.md` are blocked by
  `.githooks/pre-commit`; a human-signed valid `<EDIT>` resolution closes the miss.
- **AC5 (Loop parity with shadow on/off/broken & non-interference):** On both passing and failing
  goals, `tests/loop.sh` produces identical normalized stdout+stderr, exit codes, and
  `.cascade/loop-receipt` with `BDD_SHADOW=on`, `BDD_SHADOW=off`, syntax-broken `shadow_val.py`,
  and unwritable `.cascade/shadow`; `tests/affected.sh` output is unchanged; `report --json` emits
  valid structured JSON with `selector_version`, `categories`, `open_misses`, `resolved_misses`,
  `invalid`, and `summary`.
