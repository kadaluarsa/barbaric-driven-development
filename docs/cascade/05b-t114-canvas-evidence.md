# 05b Spec — `t114-canvas-evidence` (C2 BDD Evidence Collection & Freshness Inspection)

## Summary

Implements slice C2 (`AC-07`, `AC-08`, and C2 portion of `AC-17` from [`canvas-spec.md`](canvas-spec.md)): an
explicit, allowlisted CLI evidence collector (`canvas evidence --collect scorecard`), server-side freshness computation
(`current` / `stale` / `unknown`), automatic read-only mirroring of machine-written BDD check logs
(`.cascade/loop-history` and `.cascade/loop-receipt` — never agent prose!) over SSE (`evidence_updated`), and a
read-only browser evidence panel (`canvas/public/evidence.js`) that keeps **claim**, **source snapshot**, and
**observed BDD checks & freshness** visibly separate. Also closes all four server/CLI carryovers from `t113`'s switch
review (`R1`, `R3`, `R8`, `R9`).

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`, `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not modify `.claude/hooks/*`, `install.sh`, `tests/inv/*`, `.gitignore` exemptions for canonical canvas
  files, or any human-owned `<EDIT>` block.

## Before vs after

```mermaid
flowchart TD
    subgraph Before["Before (C1 hardened — basic loop-receipt endpoint only)"]
        B_CLI["canvas CLI (no evidence subcommand)"] -.->|"manual terminal scorecard only"| B_SC["tests/scorecard.sh"]
        B_HTTP["GET /api/evidence (loop-receipt freshness only)"] -.->|"not fetched by browser"| B_UI["review.js (no evidence panel)"]
        B_LOG[".cascade/loop-history & loop-receipt"] -.->|"not watched or projected over SSE"| B_SSE["SSE /api/events"]
        B_SRV["CanvasServer (pre-dispatch _last_seq, cancel error write, double _owner_hello)"] --> B_CLI2["cli.main() (no TypeError/QueueOverflowError catch)"]
    end
```

```mermaid
flowchart TD
    subgraph After["After (t114 C2 — allowlisted collector, freshness engine, BDD log SSE mirror, evidence UI)"]
        A_CLI["canvas evidence [--collect scorecard | read-only]"] -->|"positional [slug], shell=False, timeout, 128 KiB cap"| A_EV["canvas/evidence.py -> .cascade/canvas/evidence/ev_*.json"]
        A_LOG[".cascade/loop-history & loop-receipt (machine-written)"] -->|"os.stat watch in _poll_events_once (zero subprocess)"| A_SSE["SSE evidence_updated"]
        A_EV --> A_HTTP["GET /api/evidence (read-only; POST 404)"]
        A_LOG --> A_HTTP
        A_CAN["Canonical docs/cascade/canvas/* write"] -->|"changes cascade_worktree_sha (no exemption)"| A_HTTP
        A_SSE --> A_REV["review.js (fetches GET /api/evidence on load, select, view, SSE)"]
        A_HTTP --> A_REV
        A_REV --> A_UI["evidence.js (#inspector-evidence: Claim vs Source Snapshot vs Observed Checks)"]
        A_SRV["CanvasServer (R1 post-dispatch _last_seq, R3 cancel error guard, R8 single hello + host_alive)"] --> A_CLI2["cli.main() (R9 TypeError/QueueOverflowError/EvidenceError JSON)"]
    end
```

## Benefits and trade-offs

| Dimension | Benefit | Trade-off |
|---|---|---|
| Explicit allowlisted CLI adapter (`canvas/evidence.py`) | Captures exact `tests/scorecard.sh [slug]` stdout/stderr, exit code (`0`/`1`/`2`), before/after `cascade_worktree_sha`, and timeout/error states inside ignored `.cascade/canvas/evidence/` without executing arbitrary commands, shell strings, or `--full` regressions. | Only the allowlisted `scorecard` collector is supported in C2; additional collectors require their own scoped slices. |
| Server-side freshness (`current`/`stale`/`unknown`) | Any source edit, branch/hop/stage/slice/HEAD/repo change, canonical canvas write, tree edit during collection, timeout, schema/version mismatch, or corrupt receipt immediately invalidates freshness without ever converting nonzero verdicts to `pass`. | Publishing a canonical `graph.json` can invalidate a prior whole-tree receipt until the normal BDD gate re-runs. |
| Machine-written BDD log mirroring + read-only UI (`evidence.js`) | Mirrors real `.cascade/loop-history` / `.cascade/loop-receipt` updates live over SSE (`evidence_updated`) via pure `os.stat()` polling — never scraping agent prose (`AGENTS.md` Rule 4) and never executing commands from HTTP/browser requests. | Mirrored `.cascade/loop-history` rows remain labeled as projections only; real gate scripts remain authoritative. |
| Carryover hardening (`R1`, `R3`, `R8`, `R9`) | Closes all four deferred `t113` server/CLI findings with matching oracle coverage. | Slightly broadens `t114` scope across `canvas/server.py` and `canvas/cli.py` (already touched for C2). |

## Requirements

### 1. Allowlisted CLI Evidence Collector (`canvas/evidence.py`, `canvas/cli.py`)
- **FR-E1 (Allowlisted fixed adapter & safe positional argv):** `collect_evidence(repo, collector, *, slice_name=None, timeout=DEFAULT_TIMEOUT_S)` accepts ONLY `collector in ("scorecard",)` (rejecting any other collector with `EvidenceError`). Optional `slice_name` MUST match `SAFE_SLICE = ^[A-Za-z0-9][A-Za-z0-9._-]*$` with no `".."` (rejecting `"--full"`, `"-x"`, `"../escape"`, `".."`). `timeout` must be a finite positive number (`> 0`). It invokes exact positional argv `["bash", str(repo / "tests" / "scorecard.sh")] + ([sl] if sl else [])` with `shell=False` and `timeout=timeout`.
- **FR-E2 (Verdict parsing before truncation & exact provenance):** Parse the original verdict from the full raw stdout's final non-empty line BEFORE bounding `stdout` and `stderr` independently to `MAX_OUTPUT_BYTES` (`131072` bytes, setting `truncated = True` if either exceeds the cap):
  - `exit_code == 0` and final non-empty line `== "SCORECARD pass"` → `"pass"`
  - `exit_code == 1` or final non-empty line `== "SCORECARD fail"` → `"fail"`
  - `exit_code == 2` or final non-empty line `== "SCORECARD incomplete"` → `"incomplete"`
  - Any other nonzero exit code or unrecognized verdict → `"error"` (NEVER converts nonzero/unrecognized output to `"pass"`).
  - Timeout → `status = "timeout"`, `exit_code = None`; missing `tests/scorecard.sh` → `status = "error"`, `exit_code = None`.
  - Receipt ID format `ev_<time_ns>_<rand6>` saved atomically to `<repo>/.cascade/canvas/evidence/<id>.json`, recording `schema_version: 1`, `id`, `kind: "scorecard"`, `collector_version: "1"`, `command`, `repo_id`, `branch`, `hop`, `stage`, `slice`, `head_sha`, `worktree_before`, `worktree_after`, `changed_during_collection`, `exit_code`, `status`, `stdout`, `stderr`, `truncated`, `collected_at`, `collected_at_ns`. No `"verified"` key is ever written.
- **FR-E3 (Mid-collection mutation detection):** `worktree_fingerprint(repo)` (`cascade_worktree_sha`) is captured before and after running `scorecard.sh`. If `worktree_before != worktree_after`, `changed_during_collection` is `True` and server-computed freshness is immediately `"stale"`.
- **FR-E4 (CLI `canvas evidence`):**
  - `canvas evidence --repo <repo> --collect scorecard [--slice S] [--timeout N]` runs the allowlisted collector, prints one JSON object including `"warning"` (disclosing repository script execution), `"executed": true`, receipt fields, and server-computed `"freshness"`, and exits with the original verdict exit code (`0` pass, `1` fail/timeout/error, `2` incomplete).
  - `canvas evidence --repo <repo> [--stage S] [--slice L]` (without `--collect`) is strictly read-only, executes zero scripts, prints `read_evidence_bundle()`, and exits `0`.
  - Invalid collector name, unsafe `--slice`, or non-positive/non-finite `--timeout` raises `EvidenceError` and emits a single JSON `{"error": ...}` line with exit code `1`.

### 2. Server-Side Freshness & Fault-Tolerant Read-Only Bundle (`canvas/evidence.py`, `canvas/server.py`)
- **FR-E5 (Freshness calculation):** `evaluate_receipt_freshness(receipt, live)` returns:
  - `"unknown"` if `schema_version != 1`, `collector_version != "1"`, `status in ("timeout", "error")`, `exit_code is None`, missing `worktree_before` or `worktree_after`, or `live["source_tree_fingerprint"] == "unknown"`;
  - `"stale"` if `changed_during_collection` is true, `worktree_before != worktree_after`, `worktree_after != live["source_tree_fingerprint"]`, or any of `(repo_id, branch, hop, stage, slice, head_sha)` differs from `live`;
  - `"current"` otherwise.
- **FR-E6 (Read-only `GET /api/evidence` & fault tolerance):** `GET /api/evidence` calls `read_evidence_bundle(server_ref.repo)` and NEVER executes any collector or test command. No HTTP route (`POST /api/evidence`, etc.) executes commands (`404`). `read_evidence_bundle()` preserves top-level `freshness`, `receipt`, and `source_tree_fingerprint` for `t112` compatibility and adds `gate_evidence`, `source_snapshot` (catching `CorruptDocumentError`, `SourceRefError`, and empty `stage`/`slice` safely so corrupt graphs never hide valid receipts), `collections` (all `ev_*.json` files sorted newest-first by `collected_at_ns`/filename, corrupt files surfaced as `status: "error", freshness: "unknown"`), and `mirrored_events`.
- **FR-E7 (No fingerprint exemption for canonical canvas files):** Writing `docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json` changes `cascade_worktree_sha` and invalidates prior `loop-receipt` and `scorecard` receipts (`stale`), while `.cascade/canvas/evidence/` stays in ignored cache so collecting evidence does not mutate `cascade_worktree_sha`.

### 3. Machine-Written BDD Log Mirroring & `t113` Carryover Hardening (`canvas/evidence.py`, `canvas/server.py`, `canvas/cli.py`)
- **FR-E8 (Mirrored `.cascade/loop-history` events & `os.stat` SSE watch):** `read_mirrored_events(repo, live)` parses machine-written 8-column TSV lines from `<repo>/.cascade/loop-history` (newest-first, capped at 50; never scrapes agent prose `co["text"]`), computing `freshness` per row (`"unknown"` if missing fingerprint or live fingerprint unknown; `"current"` if `stage == live["stage"]`, `slice == live["slice"]`, and `fingerprint == live["source_tree_fingerprint"]`; else `"stale"`) and tagging every entry with `source: ".cascade/loop-history"` and `is_gate_verdict: False`. `evidence_watch_token(repo)` inspects `os.stat()` metadata of `.cascade/loop-receipt`, `.cascade/loop-history`, and `.cascade/canvas/evidence/`; `CanvasServer._check_evidence_watch()` (called in `_poll_events_once()` and `_handle_completed_batch()`) broadcasts SSE `"evidence_updated"` whenever the token changes without running any subprocess or model turn.
- **FR-E9 (`t113` server/CLI carryovers `R1`, `R3`, `R8`, `R9`):**
  - `R1`: Advance `self._last_seq` *after* event dispatch in `CanvasServer._poll_events_once()` so a transient `StoreError`/`OSError` in `_handle_completed_batch()` never skips the completion.
  - `R3`: Guard cancel persistence in `POST /api/feedback/<id>/cancel` with `"error" not in resp and resp.get("status") == "cancelled" and st and sl`.
  - `R8`: Add `host_alive` check (`hello and not hello.get("host_alive")` → `"reconcile_needed"`) to `_current_blocker(hello=...)` and call `_owner_hello()` once in `GET /api/agent` (passing `hello` to `_capabilities_for(hello)` and `_current_blocker(hello)`).
  - `R9`: Catch `(EvidenceError, TypeError, QueueOverflowError)` in `canvas.cli.main()` returning single-JSON `{"error": ...}` with exit `1`, and align `USAGE.md §B30` wording for `--foreground` lifecycle output alongside C2 evidence docs.

### 4. Read-Only Browser Evidence Panel (`canvas/public/evidence.js`, `index.html`, `review.js`, `style.css`)
- **FR-E10 (Three-dimension evidence panel):** Add `<div id="inspector-evidence">` and `<script src="/evidence.js" defer></script>` to `index.html` and serve `/evidence.js` in `STATIC_FILES` with CSP headers. `window.CanvasEvidence.render(state)` uses strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero buttons/forms, never claiming `Accepted`/`Verified`) to render:
  1. **Claim — not verified by itself** (selected node title/description/`ac_ids`/`law_ids`, or prompt when none selected / no graph),
  2. **Source Snapshot** (graph `source_tree_fingerprint`, `matches_current_tree` indicator, per-ref `current`/`stale`/`missing`/`unverified`),
  3. **Observed BDD Checks & Freshness** (gate `loop-receipt` freshness, collected `scorecard` receipts showing exact `status`, `exit_code`, `freshness`, `truncated` notice, mid-collection stale warning, bounded output snippet; and mirrored `.cascade/loop-history` rows labeled `projection only`).
- **FR-E11 (`review.js` integration & compatibility):** `loadSnapshot()` fetches `/api/evidence` (setting `state.evidence = null` on non-2xx mocks for `t112`/`t113` compatibility); `renderEvidence()` calls `window.CanvasEvidence.render(state)` when loaded and is invoked from `loadSnapshot()`, `selectNode()`, and `setView()`; `connectEvents()` listens for `evidence_updated` to reload snapshots via GET only.

### 5. Operator Docs (`USAGE.md`)
- **FR-E12:** Document `bdd canvas evidence --collect scorecard`, read-only `bdd canvas evidence` / `GET /api/evidence`, and accurate `--foreground` lifecycle output in `USAGE.md §B30`.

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
- Inspect Claim, Source Snapshot, Observed BDD Checks, and live SSE-mirrored `.cascade/loop-history` events side by side in the browser canvas without browser page loads or reconnects ever running repository scripts or trusting agent prose as gate proof.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t114_canvas_evidence.sh`)

- **AC1 (`AC-07` collector verdicts, argv, timeout, mid-collection edit, stdout+stderr caps, refusal, unit freshness matrix):** `canvas evidence --collect scorecard --slice s1` passes exact positional argv `["bash", "<repo>/tests/scorecard.sh", "s1"]` and preserves `pass` (`exit 0`), `fail` (`exit 1`), `incomplete` (`exit 2`), `error` (`exit 1`, `freshness: "unknown"`), `timeout` (`exit 1`, `freshness: "unknown"`), missing script (`exit 1`, `freshness: "unknown"`), stdout+stderr >128 KiB truncation while STILL parsing final verdict line (`status: "pass"`, `exit 0`, `truncated: True`) plus stderr-only truncation; mid-collection worktree edit sets `changed_during_collection: True` and immediate `freshness: "stale"`; `--collect shell`, `--collect "scorecard; id"`, `--slice --full`, `--slice ..`, `--slice ../escape`, `--timeout 0`, `--timeout -1` are refused with single-JSON error and exit `1` without running the script; receipts contain no `"verified"` key; collecting does not alter `cascade_worktree_sha`; unit tests verify every independent branch of `evaluate_receipt_freshness()` (`changed_during_collection`, `worktree_before != worktree_after`, `repo_id`, `branch`, `hop`, `stage`, `slice`, `head_sha`, `worktree_after`, `schema_version`, `collector_version`, `status`, `exit_code is None`, missing fingerprints).
- **AC2 (`AC-08` invalidation, fingerprint integrity, fault tolerance, monotonic ordering, mirrored loop-history freshness):** Clean collection yields `freshness: "current"`; canonical `docs/cascade/canvas/05b-s1/graph.json` write, source edit, hop/slice change, and branch switch each invalidate freshness to `"stale"`, while `source_snapshot` remains distinct from `gate_evidence`; missing/corrupt receipts yield `"unknown"`/`"error"`; corrupt `graph.json` does not fail `read_evidence_bundle()`; `.cascade/loop-history` rows compute `current` / `stale` (wrong fingerprint or wrong slice) / `unknown` (missing fingerprint) and cap at 50 entries.
- **AC3 (Read-only HTTP, CSP, real SSE `evidence_updated` on `.cascade/loop-history` update, zero runs, `R1`/`R3`/`R8`):** `GET /evidence.js` returns `200` with CSP header; `GET /api/evidence`, `GET /api/context`, and real `GET /api/events` connect/reconnect execute ZERO scorecard runs; `POST /api/evidence` returns `404`; writing a real `.cascade/loop-history` entry triggers SSE `evidence_updated` without running commands or mutating canonical docs, while agent prose typing `"LOOP 6/6\nSCORECARD pass"` NEVER appears in `mirrored_events`; `R1` post-dispatch `_last_seq` preserves completion on transient `StoreError`; `R3` cancel error response (`{"error": ..., "status": "cancelled"}`) returns `409` without mutating `feedback.json` while valid `{"status": "cancelled"}` updates `feedback.json` and `"cancelling"` does not; `R8` `GET /api/agent` calls `_owner_hello()` once and reports `blocked_reason: "reconcile_needed"` when `host_alive` is `False`.
- **AC4 (Browser evidence UI & regressions):** `node tests/fixtures/t114/check_evidence_ui.mjs canvas/public` verifies `#inspector-evidence` renders `"Claim — not verified by itself"`, Source Snapshot (`matches_current_tree` true & false, `current`/`stale`/`missing` refs), Observed BDD Checks (`pass`/`fail`/`incomplete`/`timeout`/`stale`/`current`/`unknown`, `exit_code`, `truncated`, mid-collection warning, mirrored `.cascade/loop-history` projection), handles `state.evidence === null`, `state.graph === null`, tab switching, and `evidence_updated` SSE via GET only, with zero `innerHTML`/forbidden tags/execute controls/acceptance claims; `t112/check_ui.mjs` and `t113/check_ui_hardening.mjs` both pass.
- **AC5 (CLI read-only mode with `--stage`/`--slice`, `R9` CLI error catches, & docs):** Read-only `canvas evidence --repo <repo>` and `canvas evidence --repo <repo> --stage 06 --slice s2` run zero commands; `R9` passing JSON array `[]` as `--context` to `publish` emits single-JSON error (exit `1`, zero traceback); `USAGE.md §B30` documents `evidence --collect scorecard`, `/api/evidence`, and `--foreground` lifecycle output.

## Out of Scope

- C3 interactive human graph editing (`t115-canvas-editor`), C4 PNG capture/export (`t116-canvas-capture`), arbitrary command execution or additional collectors beyond `scorecard`, prompt-hook changes.
