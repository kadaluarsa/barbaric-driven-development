# Stage 05b — T150 dependency-aware test selection — SPEC

Story T150 ([brief](05b-briefs.md#L215), [series](selective-validation-spec.md#t150)). Add a
read-only, deterministic command (`bash tests/select.sh`) that reads the hop diff (reusing
`tests/lib/affected.py`'s hop base and T144/T145 `discovery.py` interaction rows), traces
enforcement checks (`T8`–`T96`) and `REGRESS:` lines through the scripts, helpers, and directories
they call or copy, and prints each target as `selected`, `excluded`, or `unknown` with a typed
reason and source location — while running zero checks and leaving `tests/affected.sh`,
`tests/enforcement.sh`, `tests/loop.sh`, and `D1` prompt budget completely unchanged.
[Plan](plans/05b-t150-dependency-aware-test-selection.md).

## Before vs after

Today `tests/affected.sh` selects D# laws only; no command maps a hop diff to the 76 enforcement
checks in `tests/enforcement.sh` or the `REGRESS:` lines in `docs/cascade/regress.md`.

```mermaid
flowchart LR
  Diff[Hop diff] --> Aff[tests/affected.sh: laws only]
  Diff -. no selector .-> Enf[tests/enforcement.sh: 76 checks + regress.md]
```

After T150, `bash tests/select.sh` reads the hop diff, follows direct and transitive script/module
dependencies from explicit dependency records (`tests/lib/select_deps.json`) plus T144/T145
interaction rows, and emits a deterministic, read-only classification (`selected`, `excluded`, or
`unknown` — where `unknown` counts as selected) without running any check or altering any gate.

```mermaid
flowchart LR
  Diff[Hop diff via affected.hop_base + git -M] --> Sel[bash tests/select.sh / select.py]
  Map[tests/lib/select_deps.json + static graph + T144/T145] --> Sel
  Sel --> Out["ITEM status=selected|excluded|unknown reason_type=... source=path:line"]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Maps every enforcement check (`T8`–`T96`) and `REGRESS:` line to a concrete typed reason (`changed-check`, `direct-dependency`, `indirect-dependency`, `text-match`, `missing-record`, `unproven-scope`, `none`) and `path:line` source location, enabling T151 shadow measurement and T152 escalation. | Requires maintaining `tests/lib/select_deps.json` when new enforcement checks or `REGRESS:` lines are added (new entries without a record safely default to `unknown`, which counts as selected). |
| Strictly obeys Rule #1 ("unknown means full"): missing/corrupt maps, removed records, unresolved hop base, shallow clones, or errors classify targets as `unknown` instead of silently excluding checks. | Static tracing of `install.sh` and `tests/lib/` is intentionally conservative on shared pack files, matching the pilot's observation that shared-file slices select broadly. |
| Purely read-only and advisory in T150: runs zero checks, writes zero files, preserves byte-identical `tests/affected.sh` output, and leaves `D1` prompt budget untouched. | Does not save loop time by itself until T151/T152 gather evidence and a human separately signs T153. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t150-dependency-aware-test-selection",
  "phase": "design",
  "examined": [
    "tests/lib/affected.py:114",
    "tests/lib/discovery.py:960",
    "tests/enforcement.sh:1",
    "tests/enforcement.sh:1824",
    "docs/cascade/regress.md:178",
    "tests/ac/t69_gradle_tuning.sh:374",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T150 adds tests/select.sh, tests/lib/select.py, and tests/lib/select_deps.json, updates expected_install in tests/ac/t69_gradle_tuning.sh, and documents tests/select.sh in USAGE.md; affected.py, enforcement.sh, loop.sh, seam.py, and all hooks stay untouched.",
  "verdict": "clear",
  "reason": "D1 prompt budget is unchanged because .claude/hooks/seam.py is untouched. tests/lib/affected.py is only imported read-only for hop_base and is never modified, tests/enforcement.sh is not split or modified, no gate reads select.py in T150, and t69_gradle_tuning.sh expected_install is updated in scope.",
  "findings": [],
  "impact": {
    "digest": "ed5637135086fd59b6270e787d2a584cd6716fa677530fde2e9c60e0cd05b0a4",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T150 appends documentation to USAGE.md without modifying discovery.py decision logic; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T150 reads discovery.py/affected.py read-only without modifying either; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "T150 appends documentation to USAGE.md without modifying discovery.py execution-review enforcement; t145_discovery_execution.sh stays green."
      },
      "IMP-dfd06c9c": {
        "status": "covered",
        "reason": "T150 does not modify tests/lib/discovery.py; t148_discovery_exempt_rename.sh stays green."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "reason": "T150 appends documentation to USAGE.md and adds new files to t69_gradle_tuning.sh expected_install without modifying telemetry.py, loop.sh, or enforcement.sh; t149_validator_runtime_telemetry.sh stays green."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "reason": "docs/cascade/regress.md:178 runs tests/ac/t69_gradle_tuning.sh; T150 adds ./tests/select.sh, ./tests/lib/select.py, and ./tests/lib/select_deps.json to expected_install and leaves loop.sh and dsharp_strength.sh untouched."
      },
      "UNK-39d4ddf3": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; all planned paths (select.py, select_deps.json, select.sh, t69_gradle_tuning.sh, USAGE.md, and T150's execution review) were reviewed manually."
      },
      "UNK-e63461e3": {
        "status": "scope_reviewed",
        "reason": "Only trailing advisory text-hint rows over historical docs were truncated; all direct accepted-spec, regression, and unknown rows are preserved and dispositioned."
      }
    }
  }
}
```

## Contract

1. **Read-only CLI (`bash tests/select.sh` / `tests/lib/select.py`).**
   - `bash tests/select.sh [--root DIR] [--base SHA] [--diff-range A..B]` invokes
     `python3 -B "$ROOT/tests/lib/select.py" "$ROOT" "$@"`.
   - Strictly read-only: runs zero checks, creates/modifies zero files in the repo or `.cascade/`,
     and emits deterministic byte-identical output across repeated runs on the same tree.
   - Reuses `tests/lib/affected.py`'s `hop_base(root)` by default to determine the hop diff base;
     `--base SHA` compares `SHA` against the working tree (tracked + staged + untracked non-ignored
     files), and `--diff-range A..B` compares two commits (`git diff --name-status -M A B`) for
     deterministic historical replays (such as T142).
   - Diff extraction uses `git diff --name-status -M -z` so modified, added, **deleted**, and both
     old and new paths of **renamed** files are all included, plus `git diff -U0` changed line
     numbers in `tests/enforcement.sh` and `docs/cascade/regress.md`.
2. **Explicit dependency records (`tests/lib/select_deps.json`) and enforcement state audit.**
   - `tests/lib/select_deps.json` stores complete records for:
     - `enforcement_header`: `{"span": [1, 149], "deps": ["tests/lib/cascade.sh", "tests/lib/telemetry.py"]}`
       (shared helper setup in `tests/enforcement.sh` used by all checks; changing any line in the
       header selects every enforcement check via `direct-dependency`).
     - `enforcement`: a map of check ID (`T8`–`T96`) → `{"complete": true, "deps": [...], "after": [...]}`.
       GENERATE's audit of `tests/enforcement.sh` confirmed each check uses an isolated `$TMP/t<N>`
       working directory, while `T22`/`T23`/`T24` share the outer `install.sh` block guard
       (recorded via `"after": ["T22"]` on `T23` and `T24`); no other cross-check mutable state
       dependencies exist, and `tests/enforcement.sh` is not split in this slice.
     - `regress`: a map of exact `REGRESS:` command string → `{"complete": true, "entry": "<script>", "deps": [...]}`.
     - `install_payload`: directory/file prefixes shipped by `install.sh` (`tests/`, `.githooks/`,
       `.claude/hooks/`, `.claude/commands/`, `commands/`, `docs/cascade/` templates) so any check
       invoking `install.sh` (including `T69`) depends on additions/deletions/edits in those paths.
   - Any check parsed from `tests/enforcement.sh` or `REGRESS:` line parsed from
     `docs/cascade/regress.md` whose entry is missing from `select_deps.json` or has
     `"complete": false` is classified as `unknown` (`reason_type=missing-record`), never
     `excluded`.
3. **Cycle-safe transitive dependency graph (`follow_deps`) and T144/T145 reuse.**
   - Starting from each check's direct `deps` (depth 1), recursively traverse referenced scripts
     and files (depth >= 2) using a `visited` set so arbitrary shell and Python dependency cycles
     always terminate deterministically:
     - Shell scripts (`.sh`, `.githooks/*`): follow `source`/`.` includes, `bash`/`sh`/`python3`
       script invocations, `cp`/`cp -R` copied files and directories (`tests/lib/`, `.githooks/`,
       `.claude/hooks/`, etc.), `for f in ...; do cp "$ROOT/tests/$f.sh"` copy loops, and
       `install.sh` (expanding to `install_payload` prefixes).
     - Python files (`.py`): parse AST `import` and `from ... import` statements resolving sibling
       and repo-local modules (e.g. `tests/lib/*.py`, `.claude/hooks/*.py`), plus literal repo
       script paths referenced in the module.
   - Directory dependencies (entries ending in `/`) match any changed, added, deleted, or renamed
     path inside that directory.
   - When an open hop exists and `tests/lib/discovery.py` can compute read-only plan/diff impact
     rows without error, any `regression-command` / `regression-dependency` row referencing a
     `REGRESS:` line adds a structural dependency edge (`indirect-dependency`, citing
     `docs/cascade/regress.md:<line>`). Failures or absent reviews never crash or narrow selection.
4. **Classification, typed reasons, and Rule #1 (unknown means full).**
   - Every target (each enforcement check from `tests/enforcement.sh` in file order, followed by
     each `REGRESS:` line from `docs/cascade/regress.md` in file order) is emitted as one line:
     `ITEM    <id>  kind=<enforcement|regress>  status=<selected|excluded|unknown>  reason_type=<type>  source=<path:line>  reason=<text>`
   - Status and `reason_type` precedence:
     1. **Unproven global scope** (unresolved hop base, shallow clone / bad commit range, missing
        or corrupt `select_deps.json`, or unexpected error): every target gets `status=unknown`,
        `reason_type=unproven-scope`.
     2. **Incomplete record** (target absent from `select_deps.json` or `complete != true`):
        `status=unknown`, `reason_type=missing-record`.
     3. **`changed-check`**: a changed line in `tests/enforcement.sh` falls inside the check's own
        block, OR a `REGRESS:` line's entry script (or its line in `docs/cascade/regress.md`)
        changed. `status=selected`.
     4. **`direct-dependency`**: a file/directory directly listed in the target's `deps` (or in
        `enforcement_header`, or a changed line in `enforcement_header` lines 1–149, or a direct
        `after` check that was selected) matched the diff. `status=selected`.
     5. **`indirect-dependency`**: a file/directory reached at depth >= 2 by `follow_deps` (or a
        T144/T145 `discovery.py` interaction row) matched the diff. `status=selected`.
     6. **`text-match`**: no structural dependency matched, but a changed file's path or distinctive
        basename appears lexically inside the check's block text (`status=selected`, explicitly
        typed `text-match` — never presented as a proven dependency).
     7. **`excluded`**: complete record, proven scope, and zero matches (`status=excluded`,
        `reason_type=none`).
   - Header and summary lines:
     - `SELECT  base=<sha|range|->  changed=<n>  mode=<diff|full>`
     - `SUMMARY  total=<t>  selected=<s>  excluded=<e>  unknown=<u>  effective=<s+u>`
     where `unknown` always counts toward `effective` (`effective = selected + unknown`).
5. **Packaging, non-coupling, and documentation.**
   - `install.sh` automatically ships `tests/select.sh`, `tests/lib/select.py`, and
     `tests/lib/select_deps.json`; update `expected_install` in `tests/ac/t69_gradle_tuning.sh` to
     require all three paths.
   - `tests/lib/affected.py`, `tests/enforcement.sh`, `tests/loop.sh`, `.githooks/pre-commit`,
     `.claude/hooks/stop_guard.py`, `tests/lib/autopilot.py`, and `.claude/hooks/seam.py` (D1)
     stay untouched and decoupled from `select.py`/`select.sh`.
   - Document `bash tests/select.sh` and `tests/lib/select_deps.json` in `USAGE.md`.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t150_dependency_aware_test_selection.sh |
|---|---|
| AC1 | Replaying T142 (`--diff-range 144159a..3b6de7c`) on the pack repo produces byte-identical output across two runs, creates/modifies zero files, selects `T68` and `T69` with structural (`changed-check`/`direct-dependency`/`indirect-dependency`) causes (never `text-match`), and on a synthetic pre-fix T142 diff (only hooks/autopilot/discovery changed, not `t69_gradle_tuning.sh` or `enforcement.sh`) selects both `T68` (`indirect-dependency` via `t68_law_retirement.sh`) and `T69` (`indirect-dependency` via `t69_gradle_tuning.sh` / `install.sh` / `tests/lib/`); `bash tests/affected.sh` output is unchanged. |
| AC2 | In a synthetic installed fixture with multi-hop shell + Python helpers, BOTH a Python import cycle and a shell source cycle, an `after` cross-check link, and isolated checks: changing a deep leaf helper terminates cleanly, selects transitive checks + `after`-linked checks + matching `REGRESS:` line (`indirect-dependency`), excludes isolated checks (`excluded`), and executes zero checks; deleting a helper selects its consumers, renaming an isolated script selects its check via `old_p`, and editing a check's own lines in `tests/enforcement.sh` selects it as `changed-check` while keeping unrelated checks `excluded`. |
| AC3 | A changed file mentioned only lexically in a check block (with no structural dependency edge) selects that check with `reason_type=text-match` (not `direct-dependency`/`indirect-dependency`); a T144/T145 `discovery.py` interaction row on an open hop cleanly contributes to `REGRESS:` selection without failing when no hop or review is present. |
| AC4 | Removing one enforcement check's record or one `REGRESS:` record from `tests/lib/select_deps.json` marks that item `unknown` (`reason_type=missing-record`, counted in `effective`); corrupting or deleting `tests/lib/select_deps.json`, running at `CURRENT_HOP: NONE` without `--base`/`--diff-range`, or passing an invalid/shallow `--base` marks every item `unknown` (`excluded=0`, `effective=total`, exit `0`). |
| AC5 | On the live pack repo, all 76 checks (`T8`–`T96`) and all `REGRESS:` lines in `docs/cascade/regress.md` have complete records in `tests/lib/select_deps.json` (zero `missing-record` items); `install.sh --no-plugin` ships `tests/select.sh`, `tests/lib/select.py`, and `tests/lib/select_deps.json`; no gate or runner (`affected.py`, `seam.py`, `pre-commit`, `stop_guard.py`, `autopilot.py`, `loop.sh`, `enforcement.sh`) references `select.py`/`select.sh`; `USAGE.md` documents `tests/select.sh` and `tests/lib/select_deps.json`. |

## Exclusions

No shadow recording or miss tracking (T151), no escalation policy (T152), no selective acceptance
or loop narrowing (T153), no splitting of `tests/enforcement.sh`, no changes to `tests/lib/affected.py`,
and no prompt-hook changes (`D1` unchanged).
