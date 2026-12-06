# 05b Spec — `t114-canvas-evidence` (C2 BDD Evidence Collection & Freshness Inspection)

## Summary

Implements slice C2 (`AC-07`, `AC-08`, and C2 portion of `AC-17` from [`canvas-spec.md`](canvas-spec.md)): an
explicit, allowlisted CLI evidence collector (`canvas evidence --collect scorecard`), server-side freshness computation
(`current` / `stale` / `unknown`), automatic read-only mirroring of already-emitted native BDD check/status events over
SSE (`evidence_updated`), and a read-only browser evidence panel (`canvas/public/evidence.js`) that keeps **claim**,
**observed check result**, **source snapshot**, and **gate evidence freshness** visibly separate. Also closes two
deferred `t113` server/CLI hygiene findings (`R1` post-dispatch `_last_seq` advance and `R3` cancel error-guard).

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`, `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not modify `.claude/hooks/*`, `install.sh`, `tests/inv/*`, `.gitignore` exemptions for canonical canvas
  files, or any human-owned `<EDIT>` block.

## Before vs after

```mermaid
flowchart TD
    subgraph Before["Before (C1 hardened — basic loop-receipt freshness only)"]
        B_CLI["canvas CLI (no evidence collector)"] -.->|"manual terminal scorecard only"| B_SC["tests/scorecard.sh"]
        B_HTTP["GET /api/evidence"] -->|"returns only loop-receipt freshness"| B_UI["review.js (no evidence panel; no source vs gate separation)"]
        B_TURN["Completed native turn with LOOP/SCORECARD output"] -->|"ignored for evidence projection"| B_SSE["SSE (no evidence_updated event)"]
    end
```

```mermaid
flowchart TD
    subgraph After["After (t114 C2 — allowlisted collector, freshness engine, SSE mirror, evidence UI)"]
        A_CLI["canvas evidence --collect scorecard (trusted terminal only)"] -->|"argv array, shell=False, timeout, 128 KiB cap, before/after cascade_worktree_sha"| A_EV["canvas/evidence.py -> .cascade/canvas/evidence/ev_*.json"]
        A_TURN["Completed native turn with LOOP/SCORECARD/DSHARP/MUTANTS/AUDIT lines"] -->|"extract_check_events (no subprocess)"| A_MIR["events.json + SSE evidence_updated"]
        A_HTTP["GET /api/evidence (strictly read-only; POST rejected)"] -->|"server-side freshness: current / stale / unknown"| A_UI["evidence.js (#inspector-evidence: Claim vs Source Snapshot vs Observed Checks)"]
        A_CAN["Canonical docs/cascade/canvas/* write"] -->|"changes cascade_worktree_sha (no exemption)"| A_STALE["Marks loop-receipt & collected scorecard stale"]
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Explicit allowlisted CLI adapter (`canvas/evidence.py`) | Captures exact `tests/scorecard.sh` stdout/stderr, exit code (`0`/`1`/`2`), before/after `cascade_worktree_sha`, and timeout/error states inside ignored `.cascade/canvas/evidence/` without executing arbitrary commands or creating fingerprint loops. | Only the allowlisted `scorecard` collector is supported in C2; additional collectors require their own scoped slices. |
| Server-side freshness (`current`/`stale`/`unknown`) | Any source edit, branch/hop/slice change, canonical canvas write, tree edit during collection, timeout, or corrupt receipt immediately invalidates freshness without ever masking stale state or converting nonzero verdicts to `pass`. | Publishing a canonical `graph.json` can invalidate a prior whole-tree receipt until the normal BDD gate re-runs. |
| Native check event mirroring + read-only UI (`evidence.js`) | Mirrors already-emitted `LOOP`/`SCORECARD`/`DSHARP`/`MUTANTS`/`AUDIT` lines live over SSE (`evidence_updated`) with zero extra model calls or command executions, separating Claim, Source Snapshot, and Observed Check Results. | Mirrored events are explicitly labeled as projections only and never substitute for computed BDD gate verdicts. |

## Requirements

### 1. Allowlisted CLI Evidence Collector (`canvas/evidence.py`, `canvas/cli.py`)
- **FR-E1 (Allowlisted fixed adapter):** `collect_evidence(repo, collector, *, slice_name=None, timeout=DEFAULT_TIMEOUT_S)` accepts ONLY `collector in ("scorecard",)` (rejecting any other name or shell syntax with `EvidenceError`). It invokes `["bash", "<repo>/tests/scorecard.sh", ...]` via argument array (`shell=False`), never executes shell strings, bounds stdout and stderr independently at `131072` bytes (`truncated: True` when exceeded), and enforces `timeout`.
- **FR-E2 (Exact provenance & original verdict preservation):** Each receipt saved atomically under ignored `<repo>/.cascade/canvas/evidence/ev_<id>.json` records `schema_version: 1`, `id`, `kind: "scorecard"`, `collector_version: "1"`, `command`, `repo_id`, `branch`, `hop`, `stage`, `slice`, `head_sha`, `worktree_before`, `worktree_after`, `changed_during_collection`, `exit_code`, `status` (`pass` / `fail` / `incomplete` / `timeout` / `error`), `stdout`, `stderr`, `truncated`, and `collected_at`. No receipt contains a `"verified"` field. Nonzero exit codes (`1` fail, `2` incomplete, or unrecognized output/error) and timeouts are preserved verbatim and NEVER converted to `"pass"`.
- **FR-E3 (Mid-collection mutation detection):** `worktree_fingerprint(repo)` (`cascade_worktree_sha`) is recorded before and after execution. If `worktree_before != worktree_after`, `changed_during_collection` is `True` and server-side freshness is immediately `"stale"`.
- **FR-E4 (CLI `canvas evidence`):**
  - `canvas evidence --repo <repo> --collect scorecard [--slice S] [--timeout N]` executes the allowlisted collector, prints one JSON object including `"warning"` (disclosing repository script execution), `"executed": true`, receipt fields, and server-computed `"freshness"`, and exits with the original verdict exit code (`0` pass, `1` fail/timeout/error, `2` incomplete).
  - `canvas evidence --repo <repo> [--stage S] [--slice L]` (without `--collect`) is strictly read-only, runs zero commands, prints the `read_evidence_bundle()` JSON, and exits `0`.
  - Unsupported collectors or invalid flags emit a single JSON `{"error": ...}` line and exit `1`.

### 2. Server-Side Freshness & Read-Only Evidence Bundle (`canvas/evidence.py`, `canvas/server.py`)
- **FR-E5 (Freshness calculation):** `evaluate_receipt_freshness(receipt, live)` returns:
  - `"unknown"` if `schema_version != 1`, `collector_version != "1"`, `status in ("timeout", "error")`, `exit_code is None`, missing before/after fingerprints, or `live["source_tree_fingerprint"] == "unknown"`;
  - `"stale"` if `changed_during_collection` is true, `worktree_before != worktree_after`, `worktree_after != live["source_tree_fingerprint"]`, or any of `(repo_id, branch, hop, stage, slice, head_sha)` differs from live context;
  - `"current"` only when all provenance fields and fingerprints match.
- **FR-E6 (Read-only `GET /api/evidence` & no browser execution):** `GET /api/evidence` delegates to `read_evidence_bundle(repo)` and NEVER runs any collector or test command. No HTTP route (`POST /api/evidence`, etc.) executes evidence collection (`404`). `read_evidence_bundle()` retains the existing top-level keys (`freshness`, `receipt`, `source_tree_fingerprint`) for backward compatibility with `t112`, and adds `gate_evidence`, `source_snapshot` (distinct from gate freshness, showing `graph_fingerprint`, `matches_current_tree`, and resolved `refs`), `collections` (all saved receipts newest-first with server-computed freshness; corrupt JSON files appear as `status: "error", freshness: "unknown"` without crashing), and `mirrored_events`.
- **FR-E7 (No fingerprint exemption for canonical canvas files):** Canonical writes to `docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json` remain ordinary repository files included in `cascade_worktree_sha`; writing a canonical canvas file invalidates prior `loop-receipt` and `scorecard` receipts (`stale`) while keeping `.cascade/canvas/evidence/` in ignored cache so collecting evidence does not invalidate the worktree fingerprint.

### 3. Native Check Event Mirroring & Deferred Server Hygiene (`canvas/evidence.py`, `canvas/server.py`)
- **FR-E8 (Mirrored native check events over SSE):** `extract_check_events(text, batch_id=..., turn_id=..., fingerprint=...)` extracts already-emitted BDD verdict lines (`LOOP k/n`, `SCORECARD pass|fail|incomplete`, `DSHARP k/n`, `MUTANTS k/n killed`, `AUDIT k/n CLEAN|DIRTY`) from completed agent turns without running commands or model turns, persists them to `.cascade/canvas/evidence/events.json` (bounded to 50, tagged `is_gate_verdict: False`), and `CanvasServer._handle_completed_batch()` broadcasts SSE `"evidence_updated"`.
- **FR-E9 (Server hardening carryover from `t113` `R1`/`R3`):** In `CanvasServer._poll_events_once()`, advance `self._last_seq` after dispatching each event (so a transient `StoreError`/`OSError` in `_handle_completed_batch()` does not permanently skip the turn); in `POST /api/feedback/<id>/cancel`, require `"error" not in resp and resp.get("status") == "cancelled"` before mutating `feedback.json`.

### 4. Read-Only Browser Evidence Panel (`canvas/public/evidence.js`, `index.html`, `review.js`, `style.css`)
- **FR-E10 (Three-dimension evidence panel):** Add `<div id="inspector-evidence">` to `index.html` and serve `/evidence.js` from `STATIC_FILES`. `window.CanvasEvidence.render(state)` renders three clearly labeled sections using safe DOM APIs (never `innerHTML`, no remote URLs, no execute/run buttons, never claiming `Accepted` or `Verified`):
  1. **Claim** (selected node summary, `ac_ids`, `law_ids`, labeled `Claim — not verified by itself`),
  2. **Source Snapshot** (graph fingerprint, tree-match indicator, per-ref freshness),
  3. **Observed BDD Checks & Freshness** (gate `loop-receipt` freshness, collected `scorecard` receipts with original `status`, `exit_code`, server-computed `freshness`, mid-collection stale warning, bounded output preview; and mirrored native check events labeled `projection only`).
- **FR-E11 (`review.js` integration & compatibility):** `loadSnapshot()` fetches `/api/evidence` (tolerating non-2xx mocks for `t112`/`t113` harness compatibility), invokes `window.CanvasEvidence.render(state)` when loaded, and `connectEvents()` listens for `evidence_updated` to refresh the snapshot without triggering any command execution.

### 5. Operator Docs (`USAGE.md`)
- **FR-E12:** Document `bdd canvas evidence --collect scorecard` and read-only `bdd canvas evidence` / `GET /api/evidence` in `USAGE.md §B30`.

## In scope this execute

- `canvas/evidence.py`
- `canvas/public/evidence.js`
- `canvas/server.py`
- `canvas/cli.py`
- `canvas/public/index.html`
- `canvas/public/review.js`
- `canvas/public/style.css`
- `USAGE.md`
- `docs/cascade/goal.md`
- `docs/cascade/regress.md`
- `docs/cascade/05b-briefs.md`
- `docs/cascade/05b-briefs-archive.md`

## Definition of done

- `bash tests/ac/t114_canvas_evidence.sh` exits `0` (`T114 AC all PASS`).
- `bash tests/mutants.sh` kills 100% of sampled mutants (`40/40`, 0 waivers).
- `bash tests/inv/D1_context_budget.sh --grow 400` exits `0` (`D1 GREEN`).
- `bash tests/loop.sh` exits `0` (`LOOP 6/6`: AC, mutants, D1, lint, enforcement, regress including `t111`, `t112`, `t113`).
- `bash tests/scorecard.sh` reports `SCORECARD pass` with `drift pass`.

## What the user can do when this slice is done

- Collect verified `scorecard` evidence explicitly from the terminal (`bdd canvas evidence --collect scorecard`) with exact stdout/stderr, exit code, and server-computed `current`/`stale`/`unknown` freshness stored in ignored `.cascade/canvas/evidence/`.
- Inspect Claim, Source Snapshot, Observed BDD Checks, and live SSE-mirrored check events side by side in the browser canvas without browser page loads or reconnects ever running repository scripts.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t114_canvas_evidence.sh`)

- **AC1 (`AC-07` collector verdicts, timeout, mid-collection edit, output cap, allowlist):** `canvas evidence --collect scorecard` records and preserves `pass` (`exit 0`), `fail` (`exit 1`), `incomplete` (`exit 2`), `timeout` (`exit 1`, `freshness: "unknown"`), missing script (`status: "error"`, `freshness: "unknown"`), and >128 KiB output truncation (`truncated: True`); editing a repo file during collection yields `changed_during_collection: True` and immediate `freshness: "stale"`; unsupported collectors (`--collect shell`, `--collect "scorecard; id"`) and bad slice names are refused with JSON error and exit `1`; receipts contain no `"verified"` key; collecting does not alter `cascade_worktree_sha`.
- **AC2 (`AC-08` invalidation & fingerprint integrity):** Collecting on a clean tree yields `freshness: "current"`; each of (a) editing a source file, (b) switching git branch, (c) changing hop/stage/slice in `hop-state.md`, (d) missing/corrupt receipt JSON, and (e) writing a canonical `docs/cascade/canvas/05b-s1/graph.json` invalidates gate/collected freshness to `"stale"` (or `"unknown"` for missing/corrupt), while `source_snapshot` stays distinct from `gate_evidence` freshness.
- **AC3 (Read-only HTTP, zero browser execution, SSE check mirroring, `R1`/`R3` hygiene):** `GET /api/evidence` and `GET /api/context` and SSE reconnect execute zero scripts (proven via execution counter inside fake `tests/scorecard.sh`); `POST /api/evidence` returns `404`; completing a native turn emitting `LOOP 6/6`, `SCORECARD pass`, `DSHARP 1/1`, `MUTANTS 40/40 killed`, and `AUDIT 5/5 CLEAN` automatically persists mirrored events (`is_gate_verdict: False`) and broadcasts SSE `evidence_updated` without running commands or mutating canonical docs; `_poll_events_once()` preserves `_last_seq` on transient `StoreError` during `_handle_completed_batch()` so retry succeeds; `POST /api/feedback/<id>/cancel` on an error response (`{"error": ..., "status": "cancelled"}`) returns `409` without bumping `feedback.json` revision.
- **AC4 (Browser evidence UI & regressions):** `node tests/fixtures/t114/check_evidence_ui.mjs canvas/public` verifies `/evidence.js` renders Claim, Source Snapshot, and Observed BDD Checks (`pass`/`fail`/`incomplete`/`stale`/`unknown`, mid-collection stale note, mirrored projection events) safely (zero `innerHTML`, zero forbidden tags, zero execute controls, zero `Accepted`/`Verified` claims), updates on `evidence_updated` SSE without posting/executing anything, and preserves `t112/check_ui.mjs` and `t113/check_ui_hardening.mjs` passing 100%.
- **AC5 (CLI read-only mode & docs):** Read-only `canvas evidence --repo <repo>` runs zero commands and outputs `gate_evidence`, `source_snapshot`, `collections`, and `mirrored_events`; `USAGE.md §B30` documents `evidence --collect scorecard`.

## Out of Scope

- C3 interactive human graph editing (`t115-canvas-editor`), C4 PNG capture/export (`t116-canvas-capture`), arbitrary command execution or additional collectors beyond `scorecard`, prompt-hook changes.
