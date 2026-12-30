# Stage 05b — T148 discovery exempt-path rename fix — SPEC

Story T148 ([brief](05b-briefs.md#L201), follow-up to T145 switch-review finding R2). Fix
`_changed_entries` in `tests/lib/discovery.py` so renaming (`R*`) a non-exempt tracked source file
into an exempt path (`rev_path`, `EXEC_EXEMPT`, `EXEC_EXEMPT_PREFIX`, or an unchanged `gen_arts`
path after a send-back) no longer hides the source file's deletion from `diff_digest`,
`path-deleted`, impact scanning, or `review-exec` acceptance checks.
[Plan](plans/05b-t148-discovery-exempt-rename.md).

## Before vs after

Today `_changed_entries` (`tests/lib/discovery.py:1070-1079`) skips any diff entry whose destination
path `p` is exempt without inspecting `old_p`, so `git mv src/billing.py docs/cascade/goal.md`
disappears completely from execution law discovery.

```mermaid
flowchart LR
  Rename["git mv src/billing.py -> docs/cascade/goal.md (R100)"] --> Filter["p in EXEC_EXEMPT?"]
  Filter -->|yes| Drop["continue (source deletion hidden!)"]
```

After T148, when an exempt destination `p` came from a rename (`st.startswith("R")`) of a
non-exempt `old_p`, `_changed_entries` rewrites the entry to `("D", old_p, "")` so `diff_digest`,
`path-deleted`, impact scanning, and `review-exec` still enforce accountability for the removed
source file, while non-rename exempt edits and exempt-to-exempt renames stay ignored.

```mermaid
flowchart LR
  Rename["git mv src/billing.py -> exempt p (R*)"] --> Check["st starts with R and old_p non-exempt?"]
  Check -->|yes| Emit["emit (D, old_p, '') -> diff_digest + path-deleted + impact scan"]
  Check -->|no| Skip["skip (exempt edit / exempt-to-exempt / copy)"]
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| Closes T145 switch-review finding R2: renaming a tracked source file into `docs/cascade/goal.md`, `.cascade/...`, `05b-<slug>-execution-review.md`, or an unchanged send-back `gen_arts` path can no longer hide its deletion from `impact --diff` or `review-exec`. | Emits a `path-deleted` row for `old_p` rather than exposing the exempt destination `p`, keeping exempt paths out of `diff_digest`. |
| Preserves all existing T142–T145 and T149 behavior, `tests/lib/affected.py` outputs, and D1 prompt budget with a localized ~10-line change in `tests/lib/discovery.py`. | Relies on git rename detection (`git diff --name-status -M`), matching the rest of `_changed_entries`. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t148-discovery-exempt-rename",
  "phase": "design",
  "examined": [
    "tests/lib/discovery.py:33",
    "tests/lib/discovery.py:1040",
    "tests/lib/discovery.py:1070",
    "docs/cascade/05b-t145-law-discovery-execution-switch-review.md:10",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "T148 modifies only _changed_entries in tests/lib/discovery.py so renames from non-exempt tracked paths into exempt paths emit a deletion of old_p instead of being silently dropped; all other discovery paths, affected.py, hooks, and seam.py remain untouched.",
  "verdict": "clear",
  "reason": "D1 prompt budget is unaffected because .claude/hooks/seam.py is untouched. No existing law, hook, or accepted discovery invariant is weakened; exempt-path filtering becomes strictly tighter against hidden source deletions while preserving normal exempt writes and exempt-to-exempt moves.",
  "findings": [],
  "impact": {
    "digest": "e5406c4ddd78388cdcf38c972ef73cb02c541c7bb69caf46860b1e9782811d69",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "reason": "T148 modifies only _changed_entries in tests/lib/discovery.py without changing T143 decision schemas, digests, or resolution logic; t143_discovery_decisions.sh stays green."
      },
      "IMP-a3395866": {
        "status": "covered",
        "reason": "T148 does not modify T144 planned-impact scanning or affected.py; t144_discovery_impact.sh stays green."
      },
      "IMP-5d389650": {
        "status": "covered",
        "reason": "T148 tightens _changed_entries in tests/lib/discovery.py to close T145 switch-review finding R2 while preserving all existing T145 execution-review behaviors; t145_discovery_execution.sh runs in the EXECUTE goal."
      },
      "UNK-127c9ba4": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; the single planned code path (tests/lib/discovery.py) and its callers were reviewed manually."
      },
      "UNK-34e0b1d9": {
        "status": "scope_reviewed",
        "reason": "Only trailing advisory text-hint rows over historical docs were truncated; all direct accepted-spec and unknown rows are preserved and dispositioned."
      }
    }
  }
}
```

## Contract

1. **Exempt-path classification in `_changed_entries` (`tests/lib/discovery.py`).**
   Define exempt paths consistently as:
   - `path == rev_path` (`docs/cascade/05b-<slug>-execution-review.md`),
   - `path in EXEC_EXEMPT` (`goal.md`, `regress.md`, `hop-state.md`, `05b-briefs.md`,
     `05b-briefs-archive.md`), or
   - `path.startswith(EXEC_EXEMPT_PREFIX)` (`.cascade/`).
2. **Preserve source deletion on rename into exempt or unchanged send-back `gen_arts` path.**
   In `_changed_entries(diff_base, plan_base, target_snap, open_snap, slug)`:
   - Whenever a diff entry `(st, p, old_p)` would be skipped because:
     (a) `p` is exempt (`_is_exempt(p)`), emit `("D", old_p, "")` if `st.startswith("R")` and
         `not _is_exempt(old_p)`; otherwise skip.
     (b) `plan_base != diff_base and p in gen_arts and _target_mode_bytes(open_snap, p) == _target_mode_bytes(target_snap, p)`,
         emit `("D", old_p, "")` if `st.startswith("R")`, `not _is_exempt(old_p)`, and
         `old_p in open_snap.files` (so a rename that already happened during the re-opened
         GENERATE before `plan_base` is not misattributed to EXECUTE); otherwise skip.
   - Keep the legacy envelope-only hop-field skip (`STATE not in target_snap.files and p == ENVELOPE and st == "M"`)
     completely unchanged (it matches only `M`, never a rename).
   - Non-rename exempt writes (`M`/`A`/`D`/`??`, and defensively `C*`) and renames where `old_p` is
     itself exempt remain skipped.
3. **Downstream execution-discovery enforcement.**
   Because `("D", old_p, "")` flows into `compute_diff_impact`:
   - `diff_digest` hashes the deleted `old_p` entry (`status: "D"`, `base_mode`/`base_sha256` from
     `diff_base`, empty target);
   - `old_p` is included in `observed_paths` so `_scan_impact` reports any `new-*` interactions
     (accepted specs, regressions, law shards, decisions) referencing `old_p`;
   - a direct required `path-deleted` row is emitted for `old_p`;
   - `bash tests/discovery.sh review-exec` in all three modes — worktree (default), committed
     (`--head`), and staged pre-commit (`--edge`, `git diff --cached`) — refuses acceptance with
     `missing disposition` naming the omitted row ID until the `path-deleted` row and any
     triggered impact rows are dispositioned.
4. **No collateral behavior changes.**
   - Non-exempt renames (`old_p` → non-exempt `p`) continue emitting `(st, p, old_p)` (`path-renamed`).
   - Normal edits to exempt files (`M docs/cascade/goal.md`, untracked/added `.cascade/*`), copies
     into exempt files where the source remains intact, and exempt-to-exempt renames emit no
     `path-deleted` rows.
   - `tests/lib/affected.py` and `.claude/hooks/seam.py` (D1) remain untouched.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t148_discovery_exempt_rename.sh |
|---|---|
| AC1 | In an installed copy (`install.sh --no-plugin`) where `docs/cascade/goal.md` did not exist at `diff_base` (asserting `git diff --name-status -M` reports `R*`), `git mv src/billing.py docs/cascade/goal.md` (`EXEC_EXEMPT`) causes `impact --diff` to emit a direct `path-deleted` row for `src/billing.py`, emit `new-law-path` for `D1` guarding `src/billing.py`, and change `diff_digest`; `review-exec` fails with `missing disposition` naming the omitted row ID when either `path-deleted` OR `new-law-path` is dropped, and passes once dispositioned across worktree, staged `--edge`, and `--head` modes. |
| AC2 | `git mv -f src/billing.py .cascade/moved.py` (`EXEC_EXEMPT_PREFIX`) and `git mv src/billing.py docs/cascade/05b-<slug>-execution-review.md` (`rev_path`, verified both before writing the review and with a review appended while preserving `R*` similarity) each emit `path-deleted` for `src/billing.py` in `impact --diff` and block `review-exec` (`missing disposition` + row ID) until dispositioned. |
| AC3 | After a send-back (`plan_base != diff_base`): (a) renaming a non-exempt tracked file (`src/same.py`) that still existed at `open_snap` onto an unchanged `gen_arts` path (`docs/cascade/05b-<slug>-candidates.md`) emits `path-deleted` and gates `review-exec`; (b) a file (`src/gen_moved.py`) already renamed into `gen_arts` during GENERATE (`old_p not in open_snap.files`) is NOT misattributed as deleted during EXECUTE. |
| AC4 | Normal exempt edits (`M docs/cascade/goal.md`, `A .cascade/note.txt`), copying a source file into an exempt path while keeping the source intact, and exempt-to-exempt renames across all three exempt kinds (`goal.md` → `.cascade/`, `.cascade/` → `regress.md`, and `rev_path` → `.cascade/`) emit zero `path-deleted` rows. |
| AC5 | Red twin (layout-independent via AST replacement of `_changed_entries`): reverting `_changed_entries` in a temp installed copy to the pre-T148 `continue`-only filter silently drops AC1's `git mv` into `docs/cascade/goal.md` (zero `path-deleted` rows, `review-exec` falsely passes); `install.sh --no-plugin` ships the updated `tests/lib/discovery.py` and `bash tests/affected.sh` succeeds. |

## Exclusions

No changes to T143 decision files, T144 `impact --plan`, T146/T147 history/nightly, T150–T153
selective validation, `.githooks/pre-commit`, `.claude/hooks/stop_guard.py`, or
`.claude/hooks/seam.py` (D1).
