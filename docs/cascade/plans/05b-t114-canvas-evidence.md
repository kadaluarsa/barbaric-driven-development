# Plan — `05b` `t114-canvas-evidence`

## Files to Create / Modify

1. **Create `canvas/evidence.py`**
   - Constants: `COLLECTOR_VERSION = "1"`, `ALLOWED_COLLECTORS = ("scorecard",)`, `DEFAULT_TIMEOUT_S = 60.0`, `MAX_OUTPUT_BYTES = 131072`, `MAX_COLLECTIONS = 20`, `MAX_MIRRORED_EVENTS = 50`, `SAFE_SLICE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")`.
   - `EvidenceError(Exception)`.
   - Helpers: `evidence_dir(repo)`, `_validate_slice(slice_name)`, `_bounded_text(raw)` (independent 128 KiB UTF-8 cap returning `(text, truncated)`), `_parse_scorecard_status(rc, full_stdout)` (inspecting final non-empty line BEFORE truncation), `_atomic_write_json(path, obj)`.
   - `collect_evidence(repo, collector, *, slice_name=None, timeout=DEFAULT_TIMEOUT_S) -> dict`:
     - Validate `collector in ALLOWED_COLLECTORS`, optional `slice_name`, and finite positive `timeout`.
     - Capture live context + `worktree_before = worktree_fingerprint(repo)`.
     - Build exact positional argv `["bash", str(repo / "tests" / "scorecard.sh")] + ([sl] if sl else [])`.
     - Handle missing script (`status="error", exit_code=None`) and `subprocess.TimeoutExpired` (`status="timeout", exit_code=None`) explicitly.
     - Parse status from `(rc, full_stdout)` BEFORE bounding `stdout` and `stderr`.
     - Capture `worktree_after = worktree_fingerprint(repo)` and `changed_during_collection = (worktree_before != worktree_after)`.
     - Assign monotonic ID `ev_<time_ns>_<rand6>` and persist atomically to `<evidence_dir>/<id>.json`.
     - Return receipt enriched with `freshness = evaluate_receipt_freshness(receipt, live_after)`.
   - `evaluate_receipt_freshness(receipt, live) -> str` returning `"unknown"`, `"stale"`, or `"current"` checking every provenance field independently.
   - `read_mirrored_events(repo, live) -> list[dict]` parsing machine-written 8-column TSV `.cascade/loop-history` newest-first (capped at 50), computing server-side `freshness` (`"current"`/`"stale"`/`"unknown"`), tagging `source: ".cascade/loop-history"`, `is_gate_verdict: False`.
   - `evidence_watch_token(repo) -> tuple` returning pure `os.stat()` metadata of `.cascade/loop-receipt`, `.cascade/loop-history`, and `.cascade/canvas/evidence/` (zero subprocesses).
   - Fault-tolerant read-only `read_evidence_bundle(repo, *, stage=None, slice_name=None) -> dict` preserving `freshness`/`receipt`/`source_tree_fingerprint`, adding `gate_evidence`, `source_snapshot` (catching `CorruptDocumentError`/`SourceRefError`/empty stage-slice cleanly), `collections` (all `ev_*.json` sorted newest-first by `collected_at_ns`/filename; corrupt JSON surfaced as `status: "error", freshness: "unknown"`), and `mirrored_events`.

2. **Create `canvas/public/evidence.js`**
   - Expose `window.CanvasEvidence = { render(state) }` using strictly safe DOM APIs (zero `innerHTML`, zero remote URLs, zero execution buttons/forms, never claiming `Accepted`/`Verified`).
   - Render three separate sections in `#inspector-evidence`:
     - **Claim — not verified by itself** (selected node title/description/`ac_ids`/`law_ids`, or guidance when unselected / no graph),
     - **Source Snapshot** (graph `source_tree_fingerprint`, `matches_current_tree`, per-ref freshness),
     - **Observed BDD Checks & Freshness** (gate `loop-receipt` freshness, collected `scorecard` receipts with `status`, `exit_code`, `freshness`, `truncated` notice, `changed_during_collection` warning, bounded output snippet, and mirrored `.cascade/loop-history` rows labeled `projection only`).

3. **Modify `canvas/server.py`**
   - Add `"/evidence.js": ("evidence.js", "application/javascript; charset=utf-8")` to `STATIC_FILES`.
   - Route `GET /api/evidence` to `read_evidence_bundle(server_ref.repo)` (strictly read-only).
   - Add `self._evidence_token = evidence_watch_token(self.repo)` and `_check_evidence_watch()` broadcasting SSE `"evidence_updated"` whenever the watch token changes (called in `_poll_events_once()` and `_handle_completed_batch()`, with ZERO agent-prose scraping and ZERO subprocess execution).
   - `R1`: Move `self._last_seq = int(ev.get("seq") or self._last_seq)` to *after* event dispatch inside `_poll_events_once()`.
   - `R3`: Guard cancel mutation with `if "error" not in resp and resp.get("status") == "cancelled" and st and sl:`.
   - `R8`: Add optional `hello` parameter to `_capabilities_for(hello)` and `_current_blocker(hello=None)` checking `hello is not None and not hello.get("host_alive")` → `"reconcile_needed"`; call `_owner_hello()` once in `GET /api/agent`.

4. **Modify `canvas/cli.py`**
   - Add `evidence` subcommand (`--collect`, `--stage`, `--slice`, `--timeout`) calling `collect_evidence()` (returning `(payload, exit_code)` with `"warning"` and `"executed": True`) or read-only `read_evidence_bundle(repo, stage=args.stage, slice_name=args.slice)`.
   - `R9`: Catch `EvidenceError`, `TypeError`, and `QueueOverflowError` in `main()` returning single-JSON error + exit `1`; support `(dict, int)` return tuples so original scorecard exit codes (`0`/`1`/`2`) are preserved.

5. **Modify `canvas/public/index.html`, `canvas/public/review.js`, `canvas/public/style.css`**
   - Add `<section class="panel"><h2>BDD Evidence &amp; Freshness</h2><div id="inspector-evidence" class="panel-body"></div></section>` and `<script src="/evidence.js" defer></script>` to `index.html`.
   - In `review.js`: add `state.evidence = null`, fetch `/api/evidence` in `loadSnapshot()` (tolerating non-2xx mocks), add `renderEvidence()` calling `if (window.CanvasEvidence) window.CanvasEvidence.render(state);` invoked from `loadSnapshot()`, `selectNode()`, and `setView()`, and add `es.addEventListener('evidence_updated', () => loadSnapshot());`.
   - Add badge/section styles in `style.css`.

6. **Modify `USAGE.md`**
   - Document `bdd canvas evidence --collect scorecard`, read-only `bdd canvas evidence` / `GET /api/evidence`, and accurate `--foreground` lifecycle output in `§B30`.
