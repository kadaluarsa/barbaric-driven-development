# Stage 05b — T151 shadow validation and missed-failure detection — SPEC

Story T151 ([brief](05b-briefs.md#L222), [series](selective-validation-spec.md#t151)). Measure
the real-world accuracy and time-saving potential of T150 dependency-aware test selection before
any hop edge is ever allowed to skip a check: save T150's prediction before a full run (bound to
commit, worktree fingerprint, and full-closure selector version), compare it against T149 runtime
telemetry results after the run, record hits, misses, excluded wall time, and full-selection
fraction per change category, promote accepted evidence into append-only committed git storage,
and keep every miss open until a committed, human-signed `EDIT` block gives its cause and a
reproducing test (reopening automatically if the miss recurs after that resolution).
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

After T151, `bash tests/shadow.sh` (`tests/lib/shadow_val.py`) saves the prediction before a full
run that invokes `enforcement.sh` or `regress.sh`, validates and compares it against T149
telemetry after the run (rejecting backdated, tree-drifted, incomplete, missing-result, skipped,
or repeat-compared runs while reconciling `regress.sh` `in-goal` rows with the parent loop),
records category metrics separating green runs (`no evidence`), distinct slices vs attempts, and
seeded vs real faults, promotes accepted observations into append-only committed
`docs/cascade/shadow-evidence.jsonl`, and verifies `HEAD`-committed human-signed `EDIT` miss
resolutions in `docs/cascade/shadow-resolutions.md` — while full runs always decide every verdict
identically with shadow mode on, off, or broken.

```mermaid
flowchart LR
  Pre["shadow.sh predict (before run)"] --> Run["Full loop.sh + enforcement.sh + regress.sh"]
  Run --> Tel["T149 .cascade/telemetry.tsv"]
  Pre --> Cmp["shadow.sh compare (validates fp/ts/complete/no-skip)"]
  Tel --> Cmp
  Cmp --> Local[".cascade/shadow/observations.jsonl (local, miss-preserving cap)"]
  Local -->|promote| Git["docs/cascade/shadow-evidence.jsonl (append-only in git)"]
  Git --> Rep["shadow.sh report [--committed-only] [--json]"]
  Res["HEAD:docs/cascade/shadow-resolutions.md (SIGNATURE EDIT block)"] --> Rep
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Quantifies T150 selection accuracy (`hits`, `misses`, `open_misses`), excluded wall time from T149 (`excluded_ms`), and `full_frac` per change category across real slices before T152/T153. | Adds a best-effort pre/post Python call in `tests/loop.sh` only when the goal actually runs `enforcement.sh` or `regress.sh` (0ms overhead on unit-test-only goals and T149 AC1–AC3; target <500ms overhead when active). |
| Prevents inflated or forged evidence: green runs report `no evidence` (never `100%`), retries count as one distinct slice, seeded faults stay isolated from real failures (including `miss_id`), committed `shadow-evidence.jsonl` is append-only in `.githooks/pre-commit`, and unpromoted misses are never evicted and always reported. | Requires explicit `bash tests/shadow.sh promote` to copy local `.cascade/shadow/` evidence into committed `docs/cascade/shadow-evidence.jsonl` so `tests/loop.sh` never dirties the worktree or invalidates `.cascade/loop-receipt`. |
| Registers `docs/cascade/shadow-resolutions.md` in `tests/lib/edit_tags.py` `SIGNATURE` and reads resolutions strictly from `HEAD`, ensuring only committed, human-signed `EDIT` entries with a real reproducing test close a miss (and any post-resolution recurrence reopens it). | Adds `shadow-resolutions.md` to `edit_tags.py` and an append-only check to `.githooks/pre-commit`; closing a miss requires a human commit (intentional gate). |

## Law discovery

```json
{
  "version": 1,
  "slice": "t151-shadow-validation",
  "phase": "design",
  "examined": [
    "tests/loop.sh:215",
    "tests/loop.sh:420",
    "tests/regress.sh:100",
    "tests/lib/telemetry.py:39",
    "tests/lib/test_select.py:1",
    "tests/lib/edit_tags.py:21",
    ".githooks/pre-commit:90",
    ".githooks/pre-commit:313",
    "tests/ac/t69_gradle_tuning.sh:374",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T151 adds tests/shadow.sh and tests/lib/shadow_val.py, registers shadow-resolutions.md in tests/lib/edit_tags.py SIGNATURE, adds an append-only staged check for docs/cascade/shadow-evidence.jsonl in .githooks/pre-commit, wires goal-gated silent fail-open shadow hooks into tests/loop.sh and T149 telemetry hooks into tests/regress.sh, ignores .cascade/shadow/ in .gitignore and install.sh, updates expected_install in tests/ac/t69_gradle_tuning.sh, and documents shadow validation in USAGE.md; seam.py, affected.py, enforcement.sh, test_select.py, select_deps.json, and discovery.py stay untouched.",
  "verdict": "clear",
  "reason": "D1 prompt budget is untouched because .claude/hooks/seam.py is not modified. Adding shadow-resolutions.md to edit_tags.py SIGNATURE and checking docs/cascade/shadow-evidence.jsonl in .githooks/pre-commit only activate on those new paths and do not alter T139 or T142-T145 gates. Goal-gated shadow hooks in tests/loop.sh have 0ms overhead on goals without enforcement.sh/regress.sh and are silent/fail-open, preserving T69 and T149 parity.",
  "findings": [],
  "impact": {
    "digest": "d5583028f1c2e7fdd15d76eed969b144b2455748b8512708aa1174367cc2caa1",
    "dispositions": {
      "IMP-10c13947": {
        "status": "covered",
        "reason": "The new .githooks/pre-commit check triggers only when docs/cascade/shadow-evidence.jsonl is staged, leaving T142 review --edge checks untouched; t142_law_discovery_review.sh stays green."
      },
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "The new .githooks/pre-commit check is separate from docs/cascade/discovery-decisions.md verification and does not modify discovery.py; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T151 does not modify discovery.py or affected.py; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "The new .githooks/pre-commit check runs only when docs/cascade/shadow-evidence.jsonl is staged, leaving T145 review-exec --edge untouched; t145_discovery_execution.sh stays green."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "reason": "tests/loop.sh invokes shadow hooks only when a goal validator invokes enforcement.sh or regress.sh (0ms overhead on T149 AC1-AC3 and mini_enforcement.sh in AC4), preserving T149's 1500ms external timer tolerance and stdout/stderr parity; t149_validator_runtime_telemetry.sh stays green."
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
        "reason": "Non-Gradle pack repository without a Gradle module map; all planned paths (shadow.sh, shadow_val.py, edit_tags.py, .githooks/pre-commit, loop.sh, regress.sh, install.sh, .gitignore, t69_gradle_tuning.sh, USAGE.md) were manually inspected against D1, T69, T139, T142-T145, T149, and T150."
      },
      "UNK-1661ee99": {
        "status": "scope_reviewed",
        "reason": "All 7 direct impact rows and 2 unknown rows were emitted before truncation; the 138 truncated trailing rows are advisory text-hint matches across historical docs."
      }
    }
  }
}
```

## Contract

### 1. Full-closure selector version and change category

1. `selector_version` (`bash tests/shadow.sh selector-version [--root DIR]`) is the first 16
   lowercase hex characters of SHA-256 over the sorted full selector code closure:
   `["tests/lib/affected.py", "tests/lib/discovery.py", "tests/lib/laws.py", "tests/lib/select_deps.json", "tests/lib/test_select.py"]`
   (`"<rel>\0<bytes>\n"` for each file), or `"unknown"` if any file in the closure is missing or
   unreadable. Editing any file in that closure changes `selector_version`.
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

1. **Late-prediction and overwrite refusal (fail-closed)**:
   - Refuse (exit 2, print `SHADOW REFUSED: ...`, write nothing) if `.cascade/shadow/pred-<run_id>.json`
     already exists.
   - Refuse (exit 2, print `SHADOW REFUSED: late prediction ...`, write nothing) if
     `.cascade/telemetry.tsv` already contains any row whose `run_id == <run_id>` or
     `parent_run_id == <run_id>`.
2. Runs `tests/lib/test_select.py` read-only with a bounded timeout (20s). If the selector fails,
   crashes, or times out, Rule #1 applies: every discovered `enforcement` / `regress` item is
   recorded as `status="unknown"` (`mode="full"`), never `excluded`.
3. Captures `created_ms` (epoch ms), `known_runs` (sorted list of distinct `run_id` values already
   present in `.cascade/telemetry.tsv`, trim-safe under the 5000-line cap), `commit` (`HEAD`),
   `worktree_fp` (from `cascade_worktree_sha`), `slice`, `selector_version`, `category`, `base`,
   `mode`, `source` (`real` default or `seeded`), and `items`
   (`[{kind, id, status, reason_type, source}, ...]`).
4. Writes `.cascade/shadow/pred-<run_id>.json` atomically (`tmp` + `os.replace`) and prints:
   `SHADOW_PREDICT  run_id=<id>  slice=<slice>  category=<cat>  selector_version=<ver>  items=<n>  excluded=<e>  source=<src>`.

### 3. Post-run comparison (`bash tests/shadow.sh compare`) and observation schema

```
bash tests/shadow.sh compare [--root DIR] --run-id ID [--results-run RID]
```

1. **Single-use prediction binding**:
   - Loads `.cascade/shadow/pred-<run_id>.json`. If missing, prints
     `SHADOW INVALID  run_id=<id>  reasons=missing-prediction` and exits 2.
   - If `.cascade/shadow/observations.jsonl` already contains an observation with `run_id == <run_id>`
     (valid or invalid), refuses re-comparison (exit 2, prints
     `SHADOW REFUSED: prediction already compared for run <id>`, writes nothing) so one prediction
     cannot be compared twice or re-bound to another result set.
2. Reads `.cascade/telemetry.tsv` and selects matching child/direct result runs of
   `kind in ("enforcement", "regress")` (matching `run_id == RID` / `parent == RID` when
   `--results-run` is given, else `run_id == <run_id>` or `parent == <run_id>`), plus any matching
   parent `loop` run rows (`kind == "loop"` and `run_id == <run_id>`).
   - **In-goal reconciliation**: when `tests/regress.sh` runs inside `tests/loop.sh` and skips a
     `REGRESS:` line already passed in the parent loop (`SKIP in goal`), `tests/regress.sh` records
     `result=pass`, `mode=in-goal`. `compare` reconciles an `in-goal` row by verifying that the
     parent `loop` run (`run_id == parent`) has a `result == "pass"` row for that exact command
     (whitespace-normalized) and adopting that loop row's `dur_ms`; if no matching passing parent
     `loop` row exists, it is treated as `skipped-check`.
3. Validates all integrity conditions (collecting every violation into `invalid_reasons`, sorted):
   - `late-prediction`: any matched telemetry row has `run_id in pred.known_runs` OR
     `ts_ms < pred.created_ms` (trim-safe when `.cascade/telemetry.tsv` rotates at 5000 lines).
   - `tree-changed`: current `HEAD != pred.commit`, current `worktree_fp != pred.worktree_fp`, or
     any matched telemetry row has `commit != pred.commit` or `fp != pred.worktree_fp`.
   - `incomplete-run`: any matched `enforcement`, `regress`, or parent `loop` run has `result == "incomplete"`
     or lacks a completed `mode == "run"` row (`pass`/`fail`).
   - `skipped-check`: any matched check row (`mode not in ("run", "setup", "in-goal")`) in a covered
     kind has `result == "skip"`, or an `in-goal` row has no matching passing parent `loop` row.
   - `missing-result`: zero covered kinds (`enforcement` / `regress`) have telemetry rows, OR for
     any covered kind that ran, the set of predicted check IDs differs from the set of observed
     `pass`/`fail` check IDs (missing result or unexpected check).
4. **Observation schema & deterministic IDs**:
   - `observation_id = "obs-" + sha256(f"{run_id}\0{commit}\0{worktree_fp}\0{selector_version}\0{','.join(sorted(matched_runs))}".encode()).hexdigest()[:12]`.
   - `miss_id = "miss-" + sha256(f"{source}\0{category}\0{slice}\0{kind}\0{id}\0{selector_version}".encode()).hexdigest()[:12]`
     (includes `source` so `seeded` and `real` misses never collide).
   - Observation JSON fields: `version` (`1`), `observation_id`, `run_id`, `matched_runs` (sorted
     list of matched telemetry run IDs), `recorded_ms`, `commit`, `worktree_fp`, `slice`, `category`,
     `selector_version`, `source`, `valid` (`bool`), `invalid_reasons` (list of strings), `kinds`
     (sorted list of covered kinds, e.g. `["enforcement"]`), `total_checks`, `selected_count`,
     `unknown_count`, `excluded_count`, `all_selected`, `total_ms`, `excluded_ms`, `failed_checks`,
     `hits`, `misses`, `green_run`.
5. **Miss-preserving local storage**:
   - Appends the observation to `.cascade/shadow/observations.jsonl` under `fcntl.flock` with a
     5000-line cap. When trimming above 5000 lines, unpromoted valid observations containing misses
     (`valid and misses and observation_id not in committed_ids`) are NEVER evicted; oldest
     non-miss or already-promoted rows are trimmed first.
6. **Exit codes and output**:
   - Invalid: prints `SHADOW INVALID  run_id=<id>  reasons=<r1,r2,...>` and exits **1**.
   - Valid: prints one `SHADOW MISS  miss_id=...  category=...  slice=...  kind=...  check=...  dur_ms=...  source=...`
     line per miss, then `SHADOW OK  obs=...  run_id=...  category=...  slice=...  source=...  checks=...  excluded=...  hits=...  misses=...  excluded_ms=...  total_ms=...  all_selected=...  green=...`,
     and exits 0.

### 4. Append-only committed evidence (`promote` & `verify-committed`)

```
bash tests/shadow.sh promote [--root DIR] [--run-id ID | --all]
bash tests/shadow.sh verify-committed [--root DIR] [--staged]
```

1. `promote` reads `.cascade/shadow/observations.jsonl`, keeps only `valid == true` observations
   (filtered by `--run-id` if provided), and appends any observation whose `observation_id` is not
   already in `docs/cascade/shadow-evidence.jsonl` (compact JSON with `sort_keys=True`, one record
   per line). Invalid observations are never promoted; re-running `promote` adds 0 lines and leaves
   the file byte-identical.
2. `promote` also counts remaining valid local observations and local miss observations not yet in
   `docs/cascade/shadow-evidence.jsonl`, printing:
   `SHADOW PROMOTE  added=<n>  skipped_invalid=<inv>  already_present=<dup>  total=<tot>  unpromoted_valid=<uv>  unpromoted_misses=<um>  path=docs/cascade/shadow-evidence.jsonl`.
3. `verify-committed [--staged]` verifies that `docs/cascade/shadow-evidence.jsonl` (staged blob
   when `--staged`, else working tree) is valid JSONL where every line has `valid == true` and
   every line present in `HEAD:docs/cascade/shadow-evidence.jsonl` is still present verbatim in the
   same prefix order (strictly append-only). `.githooks/pre-commit` invokes
   `tests/lib/shadow_val.py verify-committed --staged` whenever `docs/cascade/shadow-evidence.jsonl`
   is staged (matching T143's `discovery-decisions.md` check).

### 5. Committed, human-signed miss resolutions (`docs/cascade/shadow-resolutions.md`)

1. `docs/cascade/shadow-resolutions.md` is added to `SIGNATURE` in `tests/lib/edit_tags.py`, so
   adding, editing, moving, or deleting `EDIT`-tag content requires a human signature in both
   `.githooks/pre-commit` and `.claude/hooks/hop_guard.py`.
2. `shadow_val.py report` reads miss resolutions **strictly from `git show HEAD:docs/cascade/shadow-resolutions.md`**
   (never uncommitted working-tree edits) and parses human `EDIT` blocks only:
   ```
   MISS_RESOLVED: miss=<miss_id> cause=<non-empty cause> test=<repo-relative test path>
   ```
3. A resolution is valid only when `cause` is non-empty and not a placeholder (`TODO`, `TBD`,
   `{{...}}`) AND `test` resolves to an existing regular file strictly inside `root` (verified at
   `HEAD` or tracked working file inside `root`).
4. **Recurrence reopening**: `shadow_val.py` looks up the git commit `res_commit` that last added
   or updated that `miss=<miss_id>` resolution line in `HEAD:docs/cascade/shadow-resolutions.md`.
   A valid miss observation is closed by `res_commit` ONLY if `obs.commit != res_commit` AND
   `git merge-base --is-ancestor obs.commit res_commit` holds. Any valid observation recording that
   `miss_id` at `res_commit` or a descendant commit (or when ancestry cannot be proven) reopens the
   miss as `OPEN_MISS`.

### 6. Category report (`bash tests/shadow.sh report`)

```
bash tests/shadow.sh report [--root DIR] [--committed-only] [--source all|real|seeded] [--json]
```

1. Loads committed `docs/cascade/shadow-evidence.jsonl` plus (unless `--committed-only`) local
   `.cascade/shadow/observations.jsonl`, deduplicating by `observation_id` (committed wins).
2. Aggregates valid observations per `(source, category)`, keeping `real` and `seeded` completely
   separate:
   - `attempts`, `slices` (distinct `slice`), `green_runs`, `failing_runs`, `failing_slices`
     (distinct failing `slice`), `hits`, `misses`, `open_misses`, `resolved_misses`,
     `excluded_ms_median`, `excluded_ms_total`, `full_selected_runs`, `full_frac`, `current_ver`,
     and `accuracy` (**`no evidence`** whenever `hits + misses == 0`, never `100%` or `100.0%`!).
3. Reports `unpromoted_valid` and `unpromoted_misses` in `SUMMARY` (and JSON `summary`) so
   unpromoted local misses cannot disappear silently.
4. Prints `SHADOW empty  selector_version=<ver>` when no valid or invalid observations exist;
   otherwise prints `CATEGORY`, `OPEN_MISS`, `RESOLVED_MISS`, optional `INVALID`, and `SUMMARY`
   lines (or structured JSON with `--json`).

### 7. Wiring in `tests/loop.sh` and `tests/regress.sh`

1. `tests/loop.sh`:
   - Calls `shadow_val.py predict` **before** `_tel_t0` / `_tel start`, and `shadow_val.py compare`
     **after** `_tel finish` (on both pass and fail exits), ONLY when `BDD_SHADOW != off`,
     `CASCADE_HOPSTATE`/`CASCADE_ENVELOPE` are unset, `tests/lib/shadow_val.py` exists, AND at
     least one validator in `goal.md` invokes `enforcement.sh` or `regress.sh`
     (regex `(^|[[:space:]/])(enforcement|regress)\.sh([[:space:]]|$)`).
   - Goals that do not run `enforcement.sh` or `regress.sh` incur 0ms shadow overhead and emit no
     spurious `missing-result` observations.
   - Both calls redirect stdout+stderr to `/dev/null` and end in `|| true`. Full loop verdict,
     output, exit code, and `.cascade/loop-receipt` are identical with shadow on, off, and broken.
2. `tests/regress.sh`:
   - Records best-effort silent fail-open T149 telemetry (`kind=regress`, `parent=${BDD_TELEMETRY_PARENT:--}`)
     for each `pass`/`fail`/`skip` line (and `result=pass`, `mode=in-goal` for `SKIP in goal` lines
     already proven by the parent `loop.sh`) plus `regress:run` and `regress:setup` in
     `.cascade/telemetry.tsv`, without changing stdout, stderr, exit codes, shard receipts, or
     `--gate`/`--ci` behavior.
3. `.gitignore` and `install.sh` ignore `.cascade/shadow/`; `tests/ac/t69_gradle_tuning.sh`
   includes `./tests/shadow.sh` and `./tests/lib/shadow_val.py` in `expected_install`.

## Acceptance criteria

- **AC1 (Miss detection, hit/miss accounting, T149 excluded time, `in-goal` reconciliation, installed repo):**
  On an installed copy (`install.sh --no-plugin`) with an isolated product change, an excluded
  failing enforcement check records 1 miss naming the check, a selected failing check records 1 hit,
  excluded wall time reflects T149 durations, `tests/regress.sh` telemetry + shadow comparison
  records excluded failing `REGRESS:` lines identically, and a goal running both an individual
  regression command and `bash tests/regress.sh` (`SKIP in goal`) reconciles cleanly as `SHADOW OK`
  instead of false `skipped-check`, while a unit-test-only goal (`true`) writes no spurious
  `missing-result` observation.
- **AC2 (Invalid comparisons, late/repeat predictions refused, 5000-line trim safety):**
  An edit between `predict` and `compare` is rejected (`tree-changed`), a prediction requested after
  telemetry results already exist is refused (`SHADOW REFUSED`), comparing a newer prediction against
  earlier telemetry is rejected (`late-prediction`), a repeat `compare` for an already-compared
  `run_id` is refused (`already-compared`), skipped checks (`skipped-check`) or incomplete/missing
  results (`incomplete-run`, `missing-result`) are rejected, AND a fresh run that triggers
  `.cascade/telemetry.tsv` 5000-line whole-run trimming still compares cleanly as `SHADOW OK`.
- **AC3 (`no evidence` on green runs, distinct slices vs attempts, full fraction, seeded separation & distinct `miss_id`):**
  Repeated green runs in one slice report `attempts=3`, `slices=1`, `green_runs=3`, and `no evidence`
  (never `100%`); repeated failing attempts in one slice count as 1 distinct failing slice;
  shared-infra changes record `full_frac=1/1 (100.0%)`; and `--source seeded` failures appear in a
  separate `source=seeded` bucket with a distinct `miss_id` from a `real` miss on the same check in
  the same slice (resolving the seeded miss never closes the real miss).
- **AC4 (Append-only committed git evidence, unpromoted miss preservation, committed human `EDIT` resolution & recurrence reopening):**
  `tests/shadow.sh promote` writes valid observations idempotently to
  `docs/cascade/shadow-evidence.jsonl` (skipping invalid rows, reporting `unpromoted_valid` and
  `unpromoted_misses`), survives complete deletion of `.cascade/shadow/` under `--committed-only`,
  and `.githooks/pre-commit` blocks deleting or editing committed lines in `shadow-evidence.jsonl`.
  Local 5000-line trimming preserves unpromoted miss rows. Misses stay open for resolutions outside
  `EDIT` tags, with nonexistent `test`, with placeholder `cause`, or uncommitted in the working tree;
  agent commits adding an `EDIT` block to `docs/cascade/shadow-resolutions.md` are blocked by
  `.githooks/pre-commit` (`SIGNATURE`); a human-signed commit closes the miss; and a subsequent
  miss on a new commit reopens it automatically.
- **AC5 (Loop parity with shadow on/off/broken, full-closure `selector_version`, non-interference):**
  On both passing and failing goals, `tests/loop.sh` produces identical normalized stdout+stderr,
  exit codes, and `.cascade/loop-receipt` with `BDD_SHADOW=on`, `BDD_SHADOW=off`, broken
  `shadow_val.py`, and unwritable `.cascade/shadow`; editing `affected.py` or `discovery.py`
  changes `tests/shadow.sh selector-version`; `tests/affected.sh` output is unchanged; and
  `report --json` emits valid structured JSON with `selector_version`, `categories`, `open_misses`,
  `resolved_misses`, `invalid`, and `summary`.
