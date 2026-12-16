# 10 Feature Audit — BDD Canvas (t111–t120)

## Method

This is a re-audit of `80c8b5f` (the previous independent re-audit, expected `AUDIT 15/16`, DIRTY on FR-14) after the Stage 10 punch round 2 commit `94066e7`. I re-derived every row (D1, FR-01 … FR-15) from the tree at HEAD `94066e7`. I used `80c8b5f` only as a list of things to re-check. I did not count any claim in the `94066e7` commit message as evidence.

- **Range reviewed.**
  - Branch `feature/canvas`, from baseline `a6286cd` (BDD 3.5.12) to HEAD `94066e7`: 156 commits, 117 files.
  - I read `80c8b5f..94066e7` in full. It is one commit, `94066e7`, and it changes:
    - `canvas/server.py`, `canvas/store.py` and `canvas/public/review.js` (19 insertions, 13 deletions in `canvas/`);
    - `tests/ac/t120_stage10_punch.sh` (53 lines added, 1 header line changed, no existing check changed);
    - `docs/cascade/goal.md`, `docs/cascade/regress.md` and `CHANGELOG.md`.
- **Documents opened.**
  - The PRD `docs/cascade/canvas-spec.md`:
    - status line 3;
    - browser layout 89-99;
    - idle and error states 117-131;
    - requirements table 133-151;
    - architecture 153-165, including the B11 promotion at 159;
    - storage and the CLI/API contract 167-240;
    - the bridge, scheduling and publication 255-321, including the B11 promotion at 305;
    - security 323-335;
    - acceptance and exit 349-392.
    - It declares no NFR-n, and `docs/cascade/03-prd.md` does not exist.
  - `05b-t120-canvas-spec-publish.md` in full: B1–B12, Decisions, R1–R7, the AC list and round 2.
  - `05b-t120` critique C7 (lines 20 and 35).
  - `05b-t112-canvas-review.md` lines 112-122 (schema and 400 rules) and 260-310 (API, SSE events, UI regions).
  - `05b-t118` `## Decisions` (line 45 on).
  - Laws and state:
    - `envelope.md` in full (the D1 template at lines 54-61; Accepted artifacts at lines 98-100);
    - `laws/context.md`;
    - `hop-state.md` (`EXECUTE 10 audit`);
    - `goal.md`;
    - `regress.md`.
  - `canvas-c0-codex-probe.md` lines 243-279.
- **Product files opened.**
  - `canvas/server.py`: all 1,139 lines.
  - `canvas/specgraph.py`: all 191 lines.
  - `canvas/store.py`: lines 1-430.
  - `canvas/context.py`: all 283 lines.
  - `canvas/cli.py`: lines 40-135, 205-351 and 640-674.
  - `canvas/bridge.py`: lines 28-58; I grepped 272-299 and 443-499.
  - `canvas/queue.py`: lines 16, 93-123 and 145-158.
  - `canvas/owner.py`: lines 37-49.
  - `canvas/public/review.js`: lines 285-460.
  - `canvas/public/editor.js`: lines 8-16.
  - `canvas/public/index.html`: lines 149-152.
  - `canvas/public/evidence.js`: line 23.
  - `canvas/evidence.py`: lines 1-40, 171 and 210-220.
  - `canvas/capture.py`: lines 44-45, 100, 234-242 and 380-409.
  - `canvas/adapters/codex.py`: lines 134-155 and 220.
  - `canvas/adapters/claude_code.py`: lines 225-231.
  - Install and entry points:
    - `install-global.sh` lines 110-120;
    - `commands/canvas.md` lines 1-25 (`cmp` with `.claude/commands/canvas.md`: identical);
    - `tests/doctor.sh` lines 215-248;
    - `.claude/hooks/bash_guard.py` lines 57 and 211;
    - `install.sh` (0 hits for `canvas`).
  - Release files: `VERSION`, the three plugin manifests, `CHANGELOG.md` lines 1-30, `README.md` lines 58 and 66-67, and `USAGE.md` line 915.
- **Tests opened.**
  - All of `tests/ac/t120_stage10_punch.sh` and its round-2 diff.
  - The headers and AC lists of `t111`…`t119`, `t116_stage10_punch`, and the AC4 and AC5 checks in `t120`.
  - `tests/fixtures/t11*/check_*.mjs` (grep for `agent-status`).
  - `tests/loop.sh` lines 375-405.
- **Runs.** Each command ran from the repo root, one after another. The suites work in temp directories.

  | Command | Result |
  |---|---|
  | `bash tests/ac/t120_stage10_punch.sh` | `T120 PUNCH 33/33`, exit 0, in each of 3 runs |
  | `bash tests/ac/t120_canvas_spec_publish.sh` | `T120 93/93`, exit 0 |
  | `bash tests/ac/t112_canvas_review.sh` | `T112 AC all PASS`, exit 0, in each of 5 runs (about 40 s each) |
  | `t111_canvas_session_bridge`, `t113`, `t114`, `t115`, `t116_canvas_capture` | each `AC all PASS`, exit 0 |
  | `bash tests/ac/t116_stage10_punch.sh` | `STAGE10 PUNCH ALL PASS`, exit 0 |
  | `t117`, `t118`, `t119` | `T117 39/39`, `T118 61/61`, `T119 91/91`, each exit 0 |
  | `bash tests/inv/D1_context_budget.sh --grow 400` | `BUDGET 24/24`, exit 0 |
  | Red twin `BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400` | `BUDGET 0/24`, exit 1 |

- **Discrimination run.** I ran the HEAD punch test against a `git archive 707c15d canvas tests/fixtures/t112 tests/lib` copy in the session scratch directory.
  - Result: `T120 PUNCH 26/33`.
  - The 7 failures are exactly the round-2 checks:
    - branch `context_updated`;
    - `author_role` 400 (`RemoteDisconnected`);
    - the 4 R3.2 checks (a recorded `PermissionError` with an absolute path, and no graph after the restore);
    - the footer.
  - So the new checks fail before the fix and pass after it.
- **Scratch reproductions** (session scratch directory; in-process `CanvasServer`; `REPRO 25/25`).
  1. **R3.2.** `spec_mod.publish_spec` was patched to raise 3 times, then run normally. I did this once for each of `OSError`, `ConflictError`, `subprocess.TimeoutExpired` and `RuntimeError`. In each case:
     - the graph is published with no spec edit (4 calls);
     - no spec `checkpoint_error` is recorded, and none is in `/api/delivery`;
     - no further publish is tried once the result is in.
  2. **R3.4.** A converter error (line 12) is kept once while two later `OSError`s occur, and nothing is added. The retry then publishes and clears every spec error.
  3. **Catch-alls.**
     - A patched `agent_snapshot` raising gives `GET /api/agent` → `500 {"error": "internal error: RuntimeError"}`, and the server keeps answering.
     - A patched `write_graph` raising gives `PUT /api/graph` → `500` JSON.
     - `author_role` `[]` and `{}` each give `400`.
  4. **Branch.** `_context_poll` broadcasts one `context_updated` with `branch: "other"` after a `git switch`.
  5. **Informational results:**
     - `PUT /api/graph` with a list as edge `from` or `delivery` gives `500` (`TypeError`), not `400` (Drift map).
     - An unknown envelope field is accepted with `200`.
- **Integrity checks.**
  - Oracle hashes (`shasum -a 256`) match every file pinned by the t111–t116 and t118–t120 manifests.
  - The t117 manifest still does not match its test; this was a human decision (Drift map).
  - `94066e7` edits no frozen test or fixture. Under `tests/`, `80c8b5f..HEAD` changes only `tests/ac/t120_stage10_punch.sh`.
  - The protected-path diff is empty: `git diff a6286cd..HEAD -- .claude/hooks .githooks hooks tests/inv docs/cascade/envelope.md docs/cascade/laws install.sh`.
  - `canvas/public/*.js` has 0 hits for `innerHTML|outerHTML|insertAdjacentHTML|DOMParser|createContextualFragment|document.write`.
  - `git status --porcelain` was empty before and after all runs.
- **Not run:** `tests/audit.sh`, `tests/mutants.sh`, `tests/loop.sh`, `tests/dsharp_strength.sh`, `tests/barbar.sh`, `tests/enforcement.sh`. The authoritative score and the D# status come from `tests/audit.sh`.

## Inventory

| ID | Spec claim (quote, short) | Evidence (paths, tests, commands) | Primary status | Also-violates | Send back to stage | Notes |
|---|---|---|---|---|---|---|
| D1 | the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6 | path: .claude/hooks/seam.py path: docs/cascade/laws/context.md path: tests/inv/D1_context_budget.sh test: bash tests/inv/D1_context_budget.sh --grow 400 | IMPLEMENTED | None | None | **Validator:** run here, `BUDGET 24/24`, exit 0.<br>**Red twin:** `BUDGET_PAD=1024 … --grow 400` gives `BUDGET 0/24`, exit 1.<br>**Law in force:** `laws/context.md:6-11`. The envelope D1 block (`envelope.md:55-60`) is the `{{…}}` template; the shard table is at `envelope.md:75-77`.<br>**Hooks:** the protected-path diff is empty; `94066e7` changes no hook.<br>**Scoring:** the scorer takes this status from `tests/dsharp_strength.sh`. |
| FR-01 | Launch locally in an explicitly selected trusted BDD repository and bind one server instance to its canonical root. | path: canvas/server.py path: canvas/cli.py path: canvas/owner.py path: install-global.sh test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t119_canvas_reentry.sh | IMPLEMENTED | None | None | **Root and bind:** the root is pinned with `realpath` (`server.py:183`). The server binds `127.0.0.1` (`server.py:1050`).<br>**One writer:** non-blocking `flock` on `server.lock` (`server.py:225-233`).<br>**Host and Origin:** `_check_host_and_origin` (`server.py:638-647`) is the first call in `do_GET`, `do_PUT` and `do_POST` (`:738`, `:839`, `:874`).<br>**`/api/launch` and `/api/spec-publish`:** refuse any `Origin` and need the bearer token (`server.py:658-682`).<br>**Secrets:** `mint_launch` replaces the current secret (`server.py:289-297`); the TTL is at most 120 s (`server.py:67-75`). `/api/session` refuses a used or expired secret (`server.py:883-900`).<br>**Output:** start-up returns the open hint and no secret (`cli.py:131`).<br>**Entry point:** `bdd canvas` loads the pack first (`install-global.sh:113-117`).<br>**Tests:** T112 (5/5 runs) and T119 pass.<br>**Non-blocking:** the cookie is not short-lived, which the human deferred (Drift map). |
| FR-02 | Agent publishes and reads a structured before/after graph through CLI/API; browser renders the exact returned revision. | path: canvas/store.py path: canvas/server.py path: canvas/cli.py path: canvas/specgraph.py path: canvas/public/review.js test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t120_stage10_punch.sh | IMPLEMENTED | None | None | **Validation:** `validate_graph` runs before any write (`store.py:104-155`). Since round 2, `write_graph` rejects a non-string `author_role` with `400` (`store.py:356`).<br>**Write:** full replacement through `_mutate_doc` (`store.py:350-389`). It runs through `PUT /api/graph` (`server.py:838-871`) or the CLI with no server (`cli.py:314-351`).<br>**Read:** `GET /api/graph` returns the bound slice only (`server.py:752-756`). The page renders what `loadSnapshot` fetched (`review.js:323-362`).<br>**Round 2:** `do_PUT` and `do_GET` now answer an unexpected error with JSON `500` (`server.py:870-871`, `809-810`), as scratch repro 3 confirmed.<br>**t112 flake:** the earlier FR-02 failure did not reproduce in 5 T112 runs here.<br>**Non-blocking:** a list as edge `from`, `to` or `delivery` raises `TypeError` at `store.py:151` or `:153`. It now gives a JSON `500`, not the `400` of `05b-t112:117-120`. No write occurs (Drift map). |
| FR-03 | A single canvas Send durably queues an anchored question, delivers it to the bound host session automatically, and streams its answer back to the same thread. | path: canvas/server.py path: canvas/bridge.py path: canvas/queue.py path: canvas/store.py path: canvas/public/review.js test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Persist and enqueue:** the comment is persisted first (`add_comment`, `server.py:938`), then enqueued with its `message_id` (`server.py:954-958`).<br>**Overflow:** the cap of 100 is checked before the write (`queue.py:16`, `:123`; `server.py:933-934`).<br>**Reply:** stored on the original thread (`server.py:503`). A checkpoint graph is published (`server.py:516`). Deltas stream as `delivery_delta` (`server.py:577`; `review.js:384-388`).<br>**Round 2:** changes none of these paths.<br>**Tests:** T112 AC3 passes against the fake Codex fixture.<br>**Caveat:** no live probe is valid on this machine; both hosts failed closed in round 4 (`canvas-c0-codex-probe.md:243-279`). Automatic delivery is proven on fixtures only. |
| FR-04 | Inspector exposes source references and existing BDD artifact references without silently upgrading them to verified facts. | path: canvas/context.py path: canvas/public/review.js path: canvas/public/evidence.js test: bash tests/ac/t113_canvas_hardening.sh && bash tests/ac/t114_canvas_evidence.sh | IMPLEMENTED | None | None | **Source refs:** `read_source_ref` (`context.py:155-208`) caps excerpts at 200 lines and 32 KiB (`context.py:22-23`, `194-202`). It refuses `.git`, `.ssh`, `.env*`, key names and binary files (`context.py:25-27`, `136-144`, `185-186`).<br>**Claim label:** "Claim — not verified by itself" (`evidence.js:23`).<br>**Round 2:** does not touch these files.<br>**Tests:** T113 and T114 pass. |
| FR-05 | Evidence has observable provenance, exact original status, and current/stale/unknown freshness tied to the appropriate tree/hop/slice. | path: canvas/evidence.py path: canvas/context.py path: canvas/public/evidence.js path: tests/ac/t116_stage10_punch.sh test: bash tests/ac/t114_canvas_evidence.sh && bash tests/ac/t116_stage10_punch.sh | IMPLEMENTED | None | None | **Freshness:** compares the receipt's hop, stage and fingerprint with the live tree (`context.py:115-133`).<br>**Receipts:** under the ignored `.cascade/canvas/evidence/` (`evidence.py:40`, `171`).<br>**Watch token:** covers `ev_*.json`, `loop-receipt` and `loop-history` (`evidence.py:212-219`). It drives `evidence_updated` (`server.py:281-287`).<br>**Spec graphs:** a spec graph records `source_tree_fingerprint` at conversion time (`specgraph.py:145`).<br>**Tests:** T114 and the t116 punch pass. |
| FR-06 | Concurrent mutations use optimistic concurrency; a stale or wrong-context request is refused without a partial write. | path: canvas/store.py path: canvas/server.py path: canvas/specgraph.py test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Write path:** `_mutate_doc` checks, in order:<br>- context (`store.py:276`; repo, branch, hop, stage and slice at `229-235`);<br>- request-ID replay (`store.py:284-288`);<br>- base revision and hash under `store.lock()` (`store.py:279-291`).<br>It writes a temp file, fsyncs it and runs `os.replace` (`store.py:250-268`).<br>**Spec graphs:** `write_spec_graph` uses the same path (`store.py:391-421`). `publish_spec` retries a `ConflictError` at most three times (`specgraph.py:185-191`).<br>**Tests:** T112 AC4 and AC5 pass. |
| FR-07 | Every canvas mutation remains inside the allowlisted canvas document paths and respects BDD phase restrictions. | path: canvas/store.py path: canvas/owner.py path: canvas/bridge.py path: canvas/adapters/codex.py path: canvas/adapters/claude_code.py path: canvas/specgraph.py test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t117_canvas_state_ignore.sh && bash tests/ac/t120_canvas_spec_publish.sh | IMPLEMENTED | None | None | **Canonical writes:** only below `docs/cascade/canvas/<stage>-<slice>/` (`SAFE_SEG` plus a `realpath` prefix check, `store.py:195-207`).<br>**Local state:** only through `ensure_state_dir`, which writes `.cascade/canvas/.gitignore` containing `*` (`owner.py:37-49`).<br>**Phase:** turns are read-only unless the hop is EXECUTE (`bridge.py:49-51`). Codex gets a `readOnly` sandbox (`codex.py:134`, `155`); Claude Code gets `plan` mode (`claude_code.py:225`).<br>**Watcher:** acts only on GENERATE or EXECUTE (`server.py:342-343`; `specgraph.py:166-167`).<br>**Round 2:** adds no write path.<br>**Tests:** T111, T117 and T120 pass; T120 AC7 shows the protected files keep their bytes. |
| FR-08 | Canvas interactions cannot sign/edit protected state or directly run arbitrary commands/tests. Submitted feedback can invoke only the explicitly connected native-session bridge under existing BDD authority. | path: canvas/server.py path: canvas/owner.py path: commands/canvas.md path: .claude/commands/canvas.md path: install-global.sh test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t118_canvas_entry_points.sh && bash tests/ac/t119_canvas_reentry.sh && bash tests/ac/t120_canvas_spec_publish.sh | IMPLEMENTED | None | None | **Routes:** no HTTP route writes hop-state, the envelope, laws or oracles, or runs a collector (`server.py:873-1044`).<br>**Round 2:** adds only two catch-alls that reply `500` with the exception type name (`server.py:809-810`, `870-871`).<br>**`/canvas`:** human-only (`commands/canvas.md:4`). It refuses `approve` (`commands/canvas.md:12`).<br>**Sign arm:** the `bdd sign` arm is denied to agents by the guard regex (`.claude/hooks/bash_guard.py:57`, `211`).<br>**Tests:** T112, T118, T119 and T120 AC7 pass.<br>**Residual** (05b-t118 Out of Scope): an unmanaged agent Bash can run `bdd canvas approve`. |
| FR-09 | Human graph editing supports add/move/rename/delete nodes, labeled links, and undo through new revisions; edits are proposals. | path: canvas/public/editor.js path: canvas/store.py path: canvas/server.py test: bash tests/ac/t115_canvas_editor.sh | IMPLEMENTED | None | None | **Status rules** (`store.py:155-188`): a human write gives `human_proposed` (`store.py:174`). An agent write gives `agent_published`, `reconciled` or `unresolved_disagreement`.<br>**Banner:** the `spec_derived` text is at `editor.js:15`.<br>**Tests:** T115 passes.<br>**Gap:** no oracle exercises a human write over a `spec_derived` graph. T120 AC4 covers the agent case only. |
| FR-10 | Agent can request a versioned full-diagram PNG and then inspect it with its host image tool. | path: canvas/capture.py path: canvas/public/export.js path: canvas/server.py path: canvas/cli.py path: tests/ac/t116_stage10_punch.sh test: bash tests/ac/t116_canvas_capture.sh && bash tests/ac/t116_stage10_punch.sh | IMPLEMENTED | None | None | **Capture:** 15 s timeout and a long edge of at most 4,096 px (`capture.py:44-45`, `234-242`). A change gives `409` (`capture.py:100`). No browser gives `503` (`server.py:998-1007`).<br>**Round 2:** does not touch `capture.py` or `export.js`.<br>**Tests:** T116 and the t116 punch pass. |
| FR-11 | JSON/Markdown/SVG/PNG exports identify graph revision, repository context, and evidence freshness. | path: canvas/capture.py path: canvas/server.py path: canvas/cli.py test: bash tests/ac/t116_canvas_capture.sh && bash tests/ac/t116_stage10_punch.sh && bash tests/ac/t119_canvas_reentry.sh | IMPLEMENTED | None | None | **Scrubbing:** `GET /api/export` passes the session cookies and every secret minted in the run to the scrubber (`server.py:785-797`; `capture.py:380-409`).<br>**Tests:** T116, the t116 punch and T119 pass.<br>**Residual** (05b-t119 B5, Out of Scope): CLI export cannot scrub a bare minted secret. |
| FR-12 | BDD core installation and terminal-only workflows remain functional without the optional canvas package. | path: install.sh path: install-global.sh path: tests/doctor.sh path: commands/canvas.md path: USAGE.md path: README.md test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t117_canvas_state_ignore.sh && bash tests/ac/t118_canvas_entry_points.sh | IMPLEMENTED | None | None | **`install.sh`:** 0 hits for `canvas`, and unchanged since `a6286cd`.<br>**`/canvas` without the companion:** exits 1 with both install hints (`commands/canvas.md:19`).<br>**Doctor:** canvas lines are `skip` and are never counted (`tests/doctor.sh:219-246`).<br>**Round 2:** changes no install, doctor or core script.<br>**Tests:** T112 AC7 (`t112_canvas_review.sh:945-979`), T117 39/39 and T118 61/61 pass. |
| FR-13 | The bridge exposes actual host capabilities, exact session binding, acknowledged delivery, busy/idle/paused state, and bounded feedback execution; unsupported sessions never claim seamless support. | path: canvas/adapters/base.py path: canvas/adapters/codex.py path: canvas/adapters/claude_code.py path: canvas/owner.py path: canvas/bridge.py path: canvas/cli.py path: canvas/server.py path: canvas/public/review.js test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t120_stage10_punch.sh | IMPLEMENTED | None | None | **Probe binding:** live evidence is bound to version, platform, repo, executable and phase (`cli.py:68-87`).<br>**State endpoint:** `GET /api/agent` returns `agent_snapshot()`: mode, host, session, paused, busy, `blocked_reason` and approvals (`server.py:385-400`, `767-768`).<br>**Events:** each change is pushed as `agent_state` (`server.py:378-383`, `402-412`).<br>**Budget:** 600 s per batch (`server.py:61`).<br>**Round 2 — footer:** shows `Connected (<host> <session>) • paused\|busy\|idle`, plus ` • blocked: <reason>`, with `textContent` only (`review.js:299-309`). This closes the `80c8b5f` drift.<br>**Coverage:** P3 checks the footer only as a source regex (`t120_stage10_punch.sh:285-289`).<br>**Live hosts:** fail closed here (`canvas-c0-codex-probe.md:243-279`). |
| FR-14 | Publish diagrams and relevant BDD status at completed checkpoints automatically; no user-issued read/publish/refresh step in the supported flow. | path: canvas/specgraph.py path: canvas/server.py path: canvas/store.py path: canvas/publish.py path: canvas/evidence.py path: canvas/public/review.js path: tests/ac/t120_stage10_punch.sh test: bash tests/ac/t120_canvas_spec_publish.sh && bash tests/ac/t120_stage10_punch.sh && bash tests/ac/t114_canvas_evidence.sh | IMPLEMENTED | None | None | **R3.2 regression — fixed.**<br>- The `spec_publish` catch-all (`server.py:326-328`) records nothing: no `checkpoint_errors` append and no broadcast. It returns `retry: True`.<br>- `_spec_poll` then returns before `_spec_seen` and `_spec_sig` are set (`server.py:360-361` against `365-366`), so the next poll tries again.<br>- `StoreError`, including `ConflictError` after the retries, also returns `retry` (`server.py:324-325`).<br>- Proven by:<br>&nbsp;&nbsp;- P4, with a read-only slice directory restored with no spec edit (`t120_stage10_punch.sh:249-269`);<br>&nbsp;&nbsp;- scratch repro 1 (`OSError`, `ConflictError`, `TimeoutExpired`, `RuntimeError`);<br>&nbsp;&nbsp;- the discrimination run, where `707c15d` fails these checks.<br>**R2.2 holds.** The protection check (`specgraph.py:175-178`) runs before the UTF-8 decode and `convert` (`:179-184`). Shown by P1 (`t120_stage10_punch.sh:110-112`) and T120 AC4 (`t120_canvas_spec_publish.sh:381`).<br>**R3.4 holds.** Any R2 result clears the spec errors (`server.py:329-331`); a non-converter error neither clears nor adds. Shown by T120 AC5 (`:478`) and scratch repro 2.<br>**Earlier deltas still fixed:**<br>- the converter `SpecError`s with a line (`specgraph.py:67-72`, `141-143`, `179-183`);<br>- `context_updated`, now including the branch (`server.py:368-376`);<br>- `agent_state` (`server.py:378-383`);<br>- the page reloads on both (`review.js:398-399`);<br>- B11 promoted (`canvas-spec.md:159`, `:305`).<br>**Other checkpoint paths:** the bridge checkpoint publishes (`server.py:513-519`; T112 AC3).<br>**Non-blocking:** see the Drift map — a persisting non-converter error is never shown in the drawer, and the punch has no LOOP receipt. |
| FR-15 | Retry, crash recovery, cancellation, branch changes, and uncertain delivery preserve feedback and prevent blind duplicate turns or unintended continuation. | path: canvas/queue.py path: canvas/bridge.py path: canvas/server.py path: canvas/public/review.js test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t113_canvas_hardening.sh && bash tests/ac/t120_stage10_punch.sh | IMPLEMENTED | None | None | **Start-up recovery:** the outbox is reconciled at start (`server.py:444-470`).<br>**Owner recovery:** sets `interrupted` or `delivery_uncertain` and marks approvals `lost` without resending (`bridge.py:272-275`, `449-474`).<br>**Queue:** an item from another context becomes `needs_rebase` (`queue.py:145-158`; T111 AC4).<br>**Stale context:** a stale `expected_context`, which includes the branch, gets `409` before any effect (`store.py:229-235`). The page keeps the draft (`review.js:439-442`).<br>**Round 2:** a branch switch now pushes `context_updated` with `branch` (`server.py:372-376`). The page reloads, so its `expected_context` follows the new branch (`review.js:398`, `421-427`). P4 checks this (`t120_stage10_punch.sh:217-221`).<br>**Tests:** T111, T113 and the punch pass. |

## Scoreboard

- **Domain laws (D#):** 1 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (1 total: D1).
- **P0 (FR-01–FR-08, FR-12–FR-15):** 12 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (12 total).
- **P1 (FR-09–FR-11):** 3 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (3 total).
- **NFR:** none declared (`canvas-spec.md` has no NFR-n; `03-prd.md` does not exist).
- **Overall:** 16 IMPLEMENTED (16 total). The expected script result is `AUDIT 16/16`, CLEAN.
  - This assumes every cited suite is green when the scorer runs.
  - T112 is cited in six rows. It was green in all 5 runs here.
  - The punch test is cited in four rows. It was green in all 3 runs here.

## Blocking (must be empty for PRR READY)

None.

- The `80c8b5f` blocker (FR-14, 05b-t120 R3.2 regression) is fixed on the tree. Evidence: `server.py:326-328` and `360-361`, punch P4, scratch repro 1, and the discrimination run against `707c15d` (`T120 PUNCH 26/33`).

## Refinements awaiting you

None.

- t120 B11 is promoted into `canvas-spec.md:159` and `:305`, citing a human decision on 2026-12-14.
- The envelope does not record that decision (Drift map).

## Drift map

- **Resolved since `80c8b5f`** (verified on the tree):
  - **R3.2 retry:** `server.py:326-328`, `360-361`.
  - **Branch push:** `context_updated` is keyed on and carries the branch (`server.py:372-376`).
  - **GET and PUT drop the connection:** both now reply with a JSON 500 (`server.py:809-810`, `870-871`).
  - **Non-string `author_role`:** now `400` (`store.py:356`).
  - **Footer without busy, idle or paused:** fixed (`review.js:299-309`).
  - **Absolute local path in the catch-all error text:** the 500 body now names only the type (`server.py:327`); P4 asserts no temp path.
- **The PRD is still marked as a proposal.**
  - `canvas-spec.md:3` says "PROPOSED — design review only; no implementation or hop approval."
  - The envelope's "Accepted artifacts" (`envelope.md:98-100`) lists only `06-t82-task-routing.md`.
  - The B11 promotion therefore sits in a document that still calls itself a proposal.
- **Session cookie is not short-lived** (human-deferred follow-up).
  - `canvas-spec.md:327` asks for a "short-lived HttpOnly SameSite=Strict cookie".
  - `server.py:899` sets `bdd_canvas_session` with no `Max-Age` or `Expires`. `sessions` (`server.py:197`) never expire while the server runs.
  - The deferral is recorded only in commit messages. `canvas-spec.md:327` is unchanged.
- **A wrongly typed graph field is a 500, not a 400.**
  - A list as edge `from`, `to` or `delivery` raises `TypeError` in a set lookup (`store.py:151`, `:153`). The new catch-all then answers `500 internal error: TypeError` (scratch repro 3). Before round 2 the connection was dropped.
  - `05b-t112:117-120` and `canvas-spec.md:240` require `400` for an invalid `delivery` or a dangling or malformed reference. Nothing is written.
  - An unknown top-level field in the `PUT /api/graph` body is accepted (`200`). The graph keys themselves have an exact allowlist (`store.py:32`, `105`).
- **A persisting non-converter spec-publish error is not visible in the drawer.**
  - By R3.2 ("records nothing"), an unwritable `docs/cascade/canvas/` or a full disk leaves no `checkpoint_error`.
  - The watcher retries each second. Each retry runs `convert`, including the `worktree_fingerprint` subprocess (`specgraph.py:184`, `145`; `context.py:55-65`), before the write fails.
  - The failure shows only through `publish --from-spec` or `POST /api/spec-publish`. That `500` body also carries the internal `"retry": true` flag (`server.py:327-328`; `_handle_spec_publish` pops only `code`, `server.py:681-682`).
  - This matches R3.2 as written. A visible report would need a human amendment of R3.2.
- **The punch test does not exercise several new paths.**
  - Round 2 moved `author_role` to a `ValidationError` (`store.py:356`), so the P4 `PUT` check (`t120_stage10_punch.sh:243-246`) no longer reaches the `do_PUT` catch-all.
  - No committed test reaches the catch-alls at `server.py:809-810`, `870-871` or `1043-1044`. My only evidence for them is scratch repro 3.
  - The footer check is a regex over `review.js` source (`t120_stage10_punch.sh:285-289`). No rendered connected footer is checked, and no `busy` flip of `agent_state` is exercised.
- **Footer region is still partial.**
  - `canvas-spec.md:96` also lists "last acknowledged event, retry/error details, keyboard help".
  - `index.html:149-152` holds only `#agent-status` and a static note.
  - `05b-t112:297` refines the footer to `#canvas-footer`, `#agent-status` and `#offline-banner` only, so this is not counted against FR-13.
- **Branch switch and the unsent draft.**
  - After the `context_updated` reload, an unsent composer draft is sent under the new branch's context with no confirmation step. `canvas-spec.md:129` says "refresh and require explicit confirmation of the new target".
  - Queued outbox items of the old context still become `needs_rebase` (`queue.py:145-158`). No queued feedback is retargeted.
- **Stale comment.** `server.py:222` says `_ctx_seen` holds `(hop, stage, slice)`; the key now includes the branch (`server.py:372`).
- **The punch ran without a LOOP receipt.**
  - `goal.md` is now `GOAL_STAGE: 10`, `GOAL_SLICE: audit` (`goal.md:16-17`). Its validators are the punch test, D1, lint, enforcement and regress (`goal.md:32-36`).
  - `regress.md:135-136` adds t120. The t120 punch test is not yet a `REGRESS:` line; it is the current goal validator.
  - `.cascade/loop-receipt` reads `EXECUTE 05b t2:f4fe…` and is dated 2026-12-14 15:40 +07.
  - The last `loop PASS` in `.cascade/decisions.log` is `2026-12-14T08:40:23Z`, "LOOP 11/11 on EXECUTE 05b". The last `loop-history` line is `fdc07af`.
  - `94066e7` was committed at 22:21 +07. No `tests/loop.sh` pass covers either punch round.
- **The t117 oracle manifest is stale by design.**
  - `05b-t117-canvas-state-ignore.oracle` does not match `tests/ac/t117_canvas_state_ignore.sh`.
  - The t118 manifest pins the current hash. This was the human decision C7 (`05b-t118` `## Decisions`, line 45; B7 at line 39).
- **Out-of-scope test edit in t118.**
  - `09150d7` edited `tests/ac/t69_gradle_tuning.sh` (the AC9 allowlist adds `/canvas`).
  - `05b-t118-canvas-entry-points.md` has 0 hits for `t69` or `allowlist`. The decision is recorded only in the commit message.
- **Mermaid subset coverage.**
  - 35 of the 51 05b specs that have the section convert (`05b-t120:43`, `:85`). The others get a `SpecError` with a line.
  - I did not re-measure; this is a documented trade-off.
- **Docs.**
  - `USAGE.md:915` still says "(t111–t116)".
  - `USAGE.md` has 0 hits for `context_updated` or `agent_state`. Only `CHANGELOG.md:18-23` names them.
  - `README.md:58` names the t120 punch test.
- **Releases are consistent.**
  - `VERSION`, `.claude-plugin/plugin.json:4`, `.codex-plugin/plugin.json:3` and `.claude-plugin/marketplace.json:11` are all 3.5.16. `README.md:66-67` agrees.
  - Round 2 amends the 3.5.16 CHANGELOG entry and makes no version bump.
- **Documented residual risks** (accepted Out of Scope):
  - Two servers share the cookie name (05b-t119).
  - CLI export does not scrub bare minted secrets (05b-t119 B5).
  - An unmanaged agent Bash can run `bdd canvas approve` (05b-t118).
  - A repository's own top-level `canvas` package shadows the companion (`commands/canvas.md:20`).
  - No live host probe is valid on this machine (`canvas-c0-codex-probe.md:243-279`).
- **Scope creep:** none.
  - `94066e7` changes only files named in the `80c8b5f` punch list, plus `goal.md`, `regress.md` and `CHANGELOG.md`.

## Punch list

None of these items block. They map to a later 10 EXECUTE punch, a later slice, or a human decision.

1. **`canvas/store.py:151`, `:153`.** Type-check edge `from`, `to` and `delivery` before the set lookups, so a wrong type gets `400` (`05b-t112:117-120`).
2. **Tests** (`tests/ac/t120_stage10_punch.sh`). Add checks that reach:
   - the `do_GET`, `do_PUT` and `do_POST` catch-alls (`server.py:809-810`, `870-871`, `1043-1044`);
   - a rendered connected footer, as in the `tests/fixtures/t1NN/*.mjs` checks;
   - an `agent_state` busy flip.
3. **Process** (agent, next EXECUTE). Run `bash tests/loop.sh` on the 10 audit goal so that a receipt covers the punch tree before the accept edge. The t120 punch test reaches `regress.md` at the next `goal.sh reset`.
4. **`canvas/server.py:222`.** Update the comment to say the key includes the branch.
5. **Docs.** Fix the `USAGE.md:915` heading and name `context_updated` and `agent_state` in §B30. The t116 punch pins that anchor; change it only with that test in mind.
6. **Human: R3.2 visibility.** Optionally amend 05b-t120 R3.2 so a persisting non-converter error gets one visible report. The code follows R3.2 as written today.
7. **Human: cookie lifetime.** Record the deferral at `canvas-spec.md:327`, or add `Max-Age` and a server-side session expiry at `server.py:899`.
8. **Human: record-keeping.**
   - Record the B11 promotion and the t69 allowlist decision (05b-t118 `## Decisions`).
   - Record `canvas-spec.md` and the accepted `05b-t111`…`t120` under the envelope's "Accepted artifacts".
   - Update `canvas-spec.md:3` if the PRD is accepted.

## Audit verdict

**CLEAN.** Every row is IMPLEMENTED: D1 and FR-01 … FR-15 (16/16).

- The only `80c8b5f` blocker, FR-14 (the R3.2 regression from `707c15d`), is fixed on the tree:
  - a non-converter error records nothing and returns `retry` (`server.py:326-328`);
  - `_spec_poll` does not mark the section seen (`server.py:360-361`).
- Confirmed by P4, by scratch repro 1 across four error types, and by the HEAD punch test failing on `707c15d` (`26/33`).
- R2.2 (protection before conversion, `specgraph.py:175-184`) and R3.4 (clear only on an R2 result, `server.py:329-331`) still hold.
- Round 2 broke none of T111–T120, either Stage 10 punch suite, or D1. All ran green here, and the D1 red twin fails as required.
- The FR-02 T112 failure did not reproduce in 5 runs.
- All remaining items are non-blocking. They are in the Drift map and Punch list. The heaviest are:
  - the type-error `500`s;
  - the catch-alls no committed test reaches;
  - the missing LOOP receipt for the punch;
  - the human-deferred cookie lifetime.
- The authoritative score is `bash tests/audit.sh`. Expected: `AUDIT 16/16`.

## Exit gate

- [x] Every P0 and P1 FR in `canvas-spec.md` and every declared D# (D1) has a row. No NFR-n is declared.
- [x] Every status other than MISSING has `path:` entries that exist (all checked with `test -e`) and a runnable `test:`.
- [x] No IMPLEMENTED row lacks tree evidence.
  - Every cited file was opened.
  - Every cited suite was run green here: T111–T120, both Stage 10 punch suites, and D1 with its red twin.
- [x] The Blocking list is empty.
- [x] The punch list maps to send-back stages:
  - items 1-5 go to a later 10 EXECUTE punch or slice (non-blocking);
  - items 6-8 are human decisions.
- [x] The verdict is explicit: CLEAN (expected `AUDIT 16/16`, to be confirmed by `bash tests/audit.sh`).
