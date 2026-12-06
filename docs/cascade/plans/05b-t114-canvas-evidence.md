# Plan — `05b` `t114-canvas-evidence`

## Files to Create / Modify

1. **Create `canvas/evidence.py`**
   - Define `COLLECTOR_VERSION = "1"`, `ALLOWED_COLLECTORS = ("scorecard",)`, `DEFAULT_TIMEOUT_S = 60.0`, `MAX_OUTPUT_BYTES = 131072`, `EvidenceError`.
   - Implement `evidence_dir(repo)`, `_bounded_text(raw)` (128 KiB UTF-8 cap + `truncated` flag), `_atomic_write_json(path, obj)`.
   - Implement `collect_evidence(repo, collector, *, slice_name=None, timeout=DEFAULT_TIMEOUT_S) -> dict`:
     - Validate `collector in ALLOWED_COLLECTORS` and optional `slice_name` via `SAFE_SEG`.
     - Capture live context + `worktree_before = worktree_fingerprint(repo)`.
     - Execute `["bash", str(repo / "tests/scorecard.sh"), ...]` via `subprocess.run(..., shell=False, timeout=timeout, capture_output=True)` (handling missing script and `TimeoutExpired` explicitly without converting to `pass`).
     - Parse original verdict strictly from `(returncode, stdout)`: `0` + `"SCORECARD pass"` → `"pass"`, `1` or `"SCORECARD fail"` → `"fail"`, `2` or `"SCORECARD incomplete"` → `"incomplete"`, else `"error"`.
     - Capture `worktree_after = worktree_fingerprint(repo)` and `changed_during_collection = (worktree_before != worktree_after)`.
     - Persist receipt to `.cascade/canvas/evidence/ev_<id>.json` and return receipt with server-computed `freshness` and `exit_code`.
   - Implement `evaluate_receipt_freshness(receipt, live) -> str` returning `"unknown"`, `"stale"`, or `"current"`.
   - Implement `extract_check_events(text, *, batch_id, turn_id, fingerprint) -> list[dict]` and `record_mirrored_events(repo, events)` writing bounded `.cascade/canvas/evidence/events.json` (max 50 entries, `is_gate_verdict: False`).
   - Implement read-only `read_evidence_bundle(repo, *, stage=None, slice_name=None) -> dict` preserving `freshness`/`receipt`/`source_tree_fingerprint` and adding `gate_evidence`, `source_snapshot`, `collections` (newest-first, corrupt files surfaced as `status: "error", freshness: "unknown"`), and `mirrored_events`.

2. **Create `canvas/public/evidence.js`**
   - Expose `window.CanvasEvidence = { render(state) }` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero execution triggers).
   - Render three separate blocks inside `#inspector-evidence`:
     - **Claim** (selected node title/description/`ac_ids`/`law_ids`, labeled `Claim — not verified by itself`),
     - **Source Snapshot** (graph fingerprint, `matches_current_tree`, per-ref freshness),
     - **Observed BDD Checks & Freshness** (gate `loop-receipt` freshness, collected `scorecard` receipts with exact `status`, `exit_code`, `freshness`, mid-collection warning, bounded output snippet, and mirrored native check events labeled `projection only`).

3. **Modify `canvas/server.py`**
   - Serve `/evidence.js` in `STATIC_FILES`.
   - Route `GET /api/evidence` to `read_evidence_bundle(server_ref.repo)` (strictly read-only).
   - In `_handle_completed_batch()`: call `extract_check_events(...)` + `record_mirrored_events(...)` and broadcast SSE `"evidence_updated"` when native check lines are present.
   - Advance `self._last_seq` *after* event dispatch inside `_poll_events_once()` (`R1`), and guard cancel mutation with `"error" not in resp and resp.get("status") == "cancelled"` (`R3`).

4. **Modify `canvas/cli.py`**
   - Add `evidence` subcommand (`--collect`, `--stage`, `--slice`, `--timeout`) calling `collect_evidence()` (returning `(payload, exit_code)` with `"warning"` and `"executed": True`) or read-only `read_evidence_bundle()`.
   - Catch `EvidenceError` in `main()` and support `(dict, int)` return tuples so original scorecard exit codes (`0`/`1`/`2`) are preserved alongside single-JSON stdout.

5. **Modify `canvas/public/index.html`, `canvas/public/review.js`, `canvas/public/style.css`**
   - Add `<section class="panel"><h2>BDD Evidence &amp; Freshness</h2><div id="inspector-evidence" class="panel-body"></div></section>` and `<script src="/evidence.js" defer></script>` to `index.html`.
   - Fetch `/api/evidence` in `review.js:loadSnapshot()` (tolerating non-2xx mocks), invoke `window.CanvasEvidence.render(state)` when present, and listen for `evidence_updated` SSE event in `connectEvents()`.
   - Add clean badge/panel styles for `.evidence-section` and `.badge-current`/`.badge-stale`/`.badge-unknown` in `style.css`.

6. **Modify `USAGE.md`**
   - Add `bdd canvas evidence --collect scorecard` and read-only `bdd canvas evidence` / `GET /api/evidence` documentation to `§B30`.
