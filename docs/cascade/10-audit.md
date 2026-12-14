# 10 Feature Audit — BDD Canvas (t111–t120)

## Method

This is a re-audit of `056123f` (the previous independent audit, `AUDIT 14/16` DIRTY) after the Stage 10 punch commit `707c15d`. I re-derived every row (D1, FR-01 … FR-15) from the tree at HEAD `707c15d`. I used the previous audit only as a list of things to re-check. I did not take any claim in the `707c15d` commit message as evidence.

- **Range reviewed.**
  - Branch `feature/canvas`, baseline `a6286cd` (BDD 3.5.12) to HEAD `707c15d`: 154 commits, 117 files.
  - `056123f..707c15d` (2 commits) in full:
    - `15c0160` changes only `hop-state.md` (EXECUTE 10 audit).
    - `707c15d` changes `canvas/server.py`, `canvas/specgraph.py`, `canvas/cli.py`, `canvas/public/review.js`, `docs/cascade/canvas-spec.md`, `README.md`, `CHANGELOG.md` and the new `tests/ac/t120_stage10_punch.sh`.
- **Documents opened.**
  - The PRD `docs/cascade/canvas-spec.md`:
    - the requirements table (lines 133-151);
    - architecture (153-165);
    - storage, the CLI/API contract and evidence (167-253);
    - the bridge (255-321) and security (323-335);
    - acceptance and exit (356-393).
    - It declares no NFR-n, and `docs/cascade/03-prd.md` does not exist.
  - `05b-t120-canvas-spec-publish.md`: R1–R7, B11, the In scope list and the Definition of done.
  - `05b-t112-canvas-review.md`: lines 220-360, which hold the API, the SSE event list and the AC mapping.
  - `05b-t120` critique C7.
  - `05b-t112` switch review R8.
  - `05b-t118`: searched for the t69 decision.
  - Laws and state:
    - `envelope.md` (D1 template at lines 55-60; Accepted artifacts at lines 93-99);
    - `laws/context.md`;
    - `hop-state.md` (EXECUTE 10 audit);
    - `goal.md`;
    - `regress.md`.
  - `canvas-c0-codex-probe.md` lines 243-279.
  - `tests/audit.sh`, to see how the scorer works.
- **Product files opened.**
  - The complete current `canvas/server.py`.
  - `canvas/specgraph.py`: lines 60-191.
  - `canvas/cli.py`:
    - lines 49-87 and 98-131;
    - lines 174-245;
    - lines 300-351;
    - lines 630-674.
  - `canvas/store.py`:
    - lines 31-42;
    - lines 104-110;
    - lines 157-302;
    - lines 350-421.
  - `canvas/queue.py`: lines 16-25 and 60-123.
  - `canvas/owner.py`: lines 37-100 and 221-290.
  - `canvas/bridge.py`: lines 36-90, 272-299 and 443-499.
  - `canvas/context.py`: lines 22-25, 55-65, 141 and 155.
  - `canvas/evidence.py`: lines 40, 171 and 212-219.
  - `canvas/capture.py`: lines 44-45, 100, 231-242, 348 and 380-415.
  - `canvas/adapters/codex.py`: lines 124-155 and 220-223.
  - `canvas/adapters/claude_code.py`: line 225.
  - `canvas/public/review.js`: lines 56, 93-113 and 225-460.
  - `canvas/public/editor.js`: lines 10-15.
  - `canvas/public/index.html`: lines 28-29 and 149-150.
  - `canvas/public/evidence.js`: line 23.
  - Install and entry points:
    - `install-global.sh` lines 113-118;
    - `commands/canvas.md` (`cmp` with `.claude/commands/canvas.md`: identical);
    - `tests/doctor.sh` lines 219-246;
    - `.claude/hooks/bash_guard.py` lines 55-57 and 209-211.
  - Release files:
    - `VERSION`;
    - the three plugin manifests;
    - `CHANGELOG.md` lines 1-25;
    - `README.md` lines 58 and 66-67;
    - `USAGE.md` line 915.
- **Tests opened.**
  - All of `tests/ac/t120_stage10_punch.sh`.
  - The headers and AC lists of `t111`, `t113`, `t116_stage10_punch`, `t117`, `t118` and `t119`.
  - `t112` lines 1-110 and 370-440.
  - `t120` AC list.
  - `tests/inv/D1_context_budget.sh` lines 1-80 and 135-174.
- **Run.** Each command ran from the repo root. The suites work in temp directories.

  | Command | Result |
  |---|---|
  | `bash tests/ac/t120_stage10_punch.sh` | `T120 PUNCH 24/24`, exit 0 |
  | `bash tests/ac/t120_canvas_spec_publish.sh` | `T120 93/93`, exit 0 |
  | `bash tests/ac/t112_canvas_review.sh` | `T112 AC all PASS`, exit 0, in each of 5 runs (about 50 s each) |
  | `t111_canvas_session_bridge`, `t113`, `t114`, `t115`, `t116_canvas_capture` | each `AC all PASS`, exit 0 |
  | `bash tests/ac/t116_stage10_punch.sh` | `STAGE10 PUNCH ALL PASS`, exit 0 |
  | `t117`, `t118`, `t119` | `T117 39/39`, `T118 61/61`, `T119 91/91`, each exit 0 |
  | `bash tests/inv/D1_context_budget.sh --grow 400` | `BUDGET 24/24`, exit 0 |
  | Red twin `BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400` | `BUDGET 0/24`, exit 1 |

- **Integrity checks.**
  - Oracle hashes (`shasum -a 256`) match every file pinned by the t111–t116 and t118–t120 manifests. `707c15d` edits no frozen test or fixture.
  - The t117 manifest still does not match. This was deliberate; see Drift map.
  - The protected-path diff is empty: `git diff a6286cd..HEAD -- .claude/hooks .githooks hooks tests/inv docs/cascade/envelope.md docs/cascade/laws install.sh`.
  - `canvas/public/*.js` uses no `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `DOMParser`, `createContextualFragment` or `document.write` (0 hits).
  - `git status --porcelain` was empty before and after all runs.
- **Scratch reproductions.** These ran under the session scratch directory, outside the repository, with this tree or a `git archive 15c0160 canvas` copy on `sys.path`.
  1. **A transient write error stops the spec watcher's retry.** This is a regression in the punch. See FR-14.
     - HEAD: the error is recorded once and the section is marked seen. The graph is still not published 3.5 s after the error clears.
     - `15c0160`: the error is silent and the watcher retries. The graph is published.
  2. **A wrongly typed field drops the connection.** `PUT /api/graph` with `"author_role": []` gets no response (`RemoteDisconnected`). The handler hits a `TypeError` at `server.py:850`. See Drift map.
  3. **Converter coverage.** The converter ran in memory over all 05b specs, with `worktree_fingerprint` stubbed. Of 51 specs with `## Before vs after`, 35 convert and 16 are rejected. Every rejection is a `SpecError` with a line; none is a crash.
- **Not run:** `tests/audit.sh`, `tests/mutants.sh`, `tests/loop.sh`, `tests/dsharp_strength.sh`, `tests/barbar.sh`, `tests/enforcement.sh`. The authoritative score and the D# status come from `tests/audit.sh`.

## Inventory

| ID | Spec claim (quote, short) | Evidence (paths, tests, commands) | Primary status | Also-violates | Send back to stage | Notes |
|---|---|---|---|---|---|---|
| D1 | the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6 | path: .claude/hooks/seam.py path: docs/cascade/laws/context.md path: tests/inv/D1_context_budget.sh test: bash tests/inv/D1_context_budget.sh --grow 400 | IMPLEMENTED | None | None | **Validator:** run here, `BUDGET 24/24`, exit 0.<br>**Red twin:** `BUDGET_PAD=1024 … --grow 400` gives `BUDGET 0/24`, exit 1.<br>**Law in force:** `laws/context.md:6-11`. The envelope D1 block (`envelope.md:55-60`) is the `{{…}}` template.<br>**Hooks:** the protected-path diff is empty and `707c15d` changes no hook.<br>**Scoring:** the scorer takes this status from `tests/dsharp_strength.sh`. |
| FR-01 | Launch locally in an explicitly selected trusted BDD repository and bind one server instance to its canonical root. | path: canvas/server.py path: canvas/cli.py path: canvas/owner.py path: install-global.sh test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t119_canvas_reentry.sh | IMPLEMENTED | None | None | **Root and bind:** the root is pinned with `realpath` (`server.py:183`). The server binds `127.0.0.1` (`server.py:1047`).<br>**One writer:** non-blocking `flock` on `server.lock` (`server.py:225-233`).<br>**Host and Origin:** checked first in `do_GET`, `do_PUT` and `do_POST` (`server.py:639-648`, `739`, `838`, `871`).<br>**`POST /api/launch`:** an `Origin` gives 403, the bearer token is required, and the body must be empty or `{}` (`server.py:659-671`).<br>**Secrets:** `mint_launch` replaces the current secret, used or not, with a TTL of at most 120 s (`server.py:67-75`, `289-297`). `/api/session` refuses a used, replaced or expired secret (`server.py:880-897`).<br>**Output:** start-up prints the open hint and no secret (`cli.py:131`, `server.py:1055-1059`).<br>**Entry point:** `bdd canvas` loads the pack first (`install-global.sh:113-117`).<br>**Tests:** T112 AC1 and T119 pass.<br>**Non-blocking:** the cookie is not short-lived; the human deferred this (see Drift map). |
| FR-02 | Agent publishes and reads a structured before/after graph through CLI/API; browser renders the exact returned revision. | path: canvas/store.py path: canvas/server.py path: canvas/cli.py path: canvas/specgraph.py path: canvas/public/review.js test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t120_stage10_punch.sh | IMPLEMENTED | None | None | **Validation:** `validate_graph` runs before any write (`store.py:104-155`).<br>**Write:** `write_graph` is a full replacement (`store.py:350-389`). It runs through `PUT /api/graph` (`server.py:837-868`) or the CLI when no server runs (`cli.py:338-351`).<br>**Read:** `GET /api/graph` returns the bound slice only (`server.py:753-757`). The page renders what `loadSnapshot` fetched (`review.js:319-358`).<br>**Punch:** `publish --from-spec` now gives one JSON object with `<path>:<line>` for:<br>- an empty or blank block (`specgraph.py:67-72`, `131-143`);<br>- a spec that is not UTF-8 (`specgraph.py:179-183`).<br>A final catch-all is at `cli.py:669-670`.<br>**t112 flake:** the FR-02 failure seen in the `056123f` scoring run did not reproduce in 5 runs of T112 here (all `AC all PASS`).<br>**Residual:** `PUT /api/graph` has no catch-all (see Drift map). No write occurs. |
| FR-03 | A single canvas Send durably queues an anchored question, delivers it to the bound host session automatically, and streams its answer back to the same thread. | path: canvas/server.py path: canvas/bridge.py path: canvas/queue.py path: canvas/store.py path: canvas/public/review.js test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Persist and enqueue:** the comment is persisted first (`add_comment`, `server.py:935-946`), then enqueued with its `message_id` (`server.py:950-956`).<br>**Overflow:** more than 100 outstanding messages per slice gives `429` before the write (`queue.py:16`, `122-123`; `server.py:929-931`).<br>**Reply and graph:** the answer is stored on the original thread (`server.py:499-512`). A checkpoint graph is published (`server.py:513-524`). Deltas stream as `delivery_delta` (`server.py:564-578`, `review.js:383-387`).<br>**Markdown:** a DOM-only subset (`review.js:93-113`).<br>**Tests:** T112 AC3 passes against the fake Codex fixture.<br>**Caveat:** no live probe is valid on this machine. Both hosts failed closed in round 4 (`canvas-c0-codex-probe.md:243-279`). Automatic delivery is proven on fixtures only. |
| FR-04 | Inspector exposes source references and existing BDD artifact references without silently upgrading them to verified facts. | path: canvas/context.py path: canvas/public/review.js path: canvas/public/evidence.js test: bash tests/ac/t113_canvas_hardening.sh && bash tests/ac/t114_canvas_evidence.sh | IMPLEMENTED | None | None | **Source refs:** `read_source_ref` (`context.py:155`) caps excerpts at 200 lines (`context.py:22`). It refuses `.git` and `.ssh` (`context.py:25`) and `.env*` (`context.py:141`).<br>**Claim label:** the evidence panel labels the claim "Claim — not verified by itself" (`evidence.js:23`).<br>**Changes:** the punch does not touch `context.py` or `evidence.js`.<br>**Tests:** T113 AC3 and T114 AC4 pass. |
| FR-05 | Evidence has observable provenance, exact original status, and current/stale/unknown freshness tied to the appropriate tree/hop/slice. | path: canvas/evidence.py path: canvas/context.py path: canvas/public/evidence.js path: tests/ac/t116_stage10_punch.sh test: bash tests/ac/t114_canvas_evidence.sh && bash tests/ac/t116_stage10_punch.sh | IMPLEMENTED | None | None | **Receipts:** under the ignored `.cascade/canvas/evidence/` (`evidence.py:40`). `ensure_state_dir` runs before the write (`evidence.py:171`).<br>**Watch token:** covers `ev_*.json`, `loop-receipt` and `loop-history` (`evidence.py:212-219`). It drives `evidence_updated` (`server.py:281-287`).<br>**Spec graphs:** a spec-derived graph records `source_tree_fingerprint` at conversion time (`specgraph.py:145`).<br>**Tests:** T114 AC1–AC5 and the t116 Stage 10 punch pass. |
| FR-06 | Concurrent mutations use optimistic concurrency; a stale or wrong-context request is refused without a partial write. | path: canvas/store.py path: canvas/server.py path: canvas/specgraph.py test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Write path:** `_mutate_doc` checks, in order:<br>- context (`store.py:276`, `229-235`);<br>- request-ID replay (`store.py:284-288`);<br>- base revision and hash under `store.lock()` (`store.py:279-291`).<br>It writes a temp file, fsyncs it and runs `os.replace` (`store.py:250-268`).<br>**Spec graphs:** `write_spec_graph` uses the same path (`store.py:391-421`). `publish_spec` retries a `ConflictError` at most three times (`specgraph.py:185-191`).<br>**Tests:** T112 AC4 and AC5 pass. |
| FR-07 | Every canvas mutation remains inside the allowlisted canvas document paths and respects BDD phase restrictions. | path: canvas/store.py path: canvas/owner.py path: canvas/bridge.py path: canvas/adapters/codex.py path: canvas/adapters/claude_code.py path: canvas/specgraph.py test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t117_canvas_state_ignore.sh && bash tests/ac/t120_canvas_spec_publish.sh | IMPLEMENTED | None | None | **Canonical writes:** only below `docs/cascade/canvas/<stage>-<slice>/` (`SAFE_SEG` plus a `realpath` prefix check, `store.py:196-207`).<br>**Local state:** only through `ensure_state_dir`, which writes `.cascade/canvas/.gitignore` containing `*` (`owner.py:37-48`). Its callers are `cli.py:59`, `cli.py:120`, `store.py:211`, `server.py:105`, `server.py:184`, `owner.py:97`, `owner.py:171` and `evidence.py:171`.<br>**Phase:** turns are read-only unless the hop is EXECUTE (`bridge.py:49-51`). Codex gets a `readOnly` sandbox (`codex.py:154-155`); Claude Code gets `plan` mode (`claude_code.py:225`).<br>**Watcher:** acts only on GENERATE or EXECUTE (`specgraph.py:166-167`, `server.py:345-346`). T120 AC7 shows the protected files keep their bytes.<br>**Punch:** adds no write path. |
| FR-08 | Canvas interactions cannot sign/edit protected state or directly run arbitrary commands/tests. Submitted feedback can invoke only the explicitly connected native-session bridge under existing BDD authority. | path: canvas/server.py path: canvas/owner.py path: commands/canvas.md path: .claude/commands/canvas.md path: install-global.sh test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t118_canvas_entry_points.sh && bash tests/ac/t119_canvas_reentry.sh && bash tests/ac/t120_canvas_spec_publish.sh | IMPLEMENTED | None | None | **Routes:** no HTTP route writes hop-state, the envelope, laws or oracles, or runs a collector (`server.py:870-1041`). `/api/launch` and `/api/spec-publish` take the bearer token only and refuse any `Origin` (`server.py:659-683`).<br>**Punch:** adds only events and a `do_POST` catch-all. The catch-all returns `500` with the exception type name (`server.py:1040-1041`).<br>**`/canvas`:** human-only (`commands/canvas.md:4`). It refuses `approve` (`commands/canvas.md:12`).<br>**Sign arm:** the `sign` arm (`install-global.sh:118`) is denied to agents by the guard regex (`.claude/hooks/bash_guard.py:57`, `210-211`). This session's own Bash call was blocked by it.<br>**Tests:** T112 AC3 ("approved" leaves protected bytes unchanged), T118, T119 and T120 AC7 pass.<br>**Residual** (05b-t118 Out of Scope): an unmanaged agent Bash can run `bdd canvas approve`. |
| FR-09 | Human graph editing supports add/move/rename/delete nodes, labeled links, and undo through new revisions; edits are proposals. | path: canvas/public/editor.js path: canvas/store.py path: canvas/server.py test: bash tests/ac/t115_canvas_editor.sh | IMPLEMENTED | None | None | **Status rules** (`store.py:157-188`): a human write gives `human_proposed` (`store.py:174`). An agent write gives `agent_published`, `reconciled` or `unresolved_disagreement`.<br>**Banner:** the `spec_derived` text is at `editor.js:15`.<br>**Tests:** T115 AC1–AC4 pass.<br>**Gap:** no oracle exercises a human write over a `spec_derived` graph. T120 AC4 covers the agent case only. |
| FR-10 | Agent can request a versioned full-diagram PNG and then inspect it with its host image tool. | path: canvas/capture.py path: canvas/public/export.js path: canvas/server.py path: canvas/cli.py path: tests/ac/t116_stage10_punch.sh test: bash tests/ac/t116_canvas_capture.sh && bash tests/ac/t116_stage10_punch.sh | IMPLEMENTED | None | None | **Capture:** targets revision and hash, with a 15 s timeout and a long edge of at most 4,096 px (`capture.py:44-45`, `231-242`). A change gives `409` (`capture.py:100`). No browser gives `503` (`server.py:999-1004`).<br>**Visual review:** `capture --inspect` records the host image tool (`cli.py:446-448`, `capture.py:348`).<br>**Changes:** the punch does not touch `capture.py` or `export.js`.<br>**Tests:** T116 and the t116 Stage 10 punch pass. |
| FR-11 | JSON/Markdown/SVG/PNG exports identify graph revision, repository context, and evidence freshness. | path: canvas/capture.py path: canvas/server.py path: canvas/cli.py test: bash tests/ac/t116_canvas_capture.sh && bash tests/ac/t116_stage10_punch.sh && bash tests/ac/t119_canvas_reentry.sh | IMPLEMENTED | None | None | **Scrubbing:** `GET /api/export` passes the session cookies and every secret minted in the run to the scrubber (`server.py:786-798`, `capture.py:380-415`). T119 AC5 shows no minted secret in `?format=md`.<br>**Residual** (05b-t119 B5, Out of Scope): CLI export runs in its own process and cannot scrub a bare minted secret. |
| FR-12 | BDD core installation and terminal-only workflows remain functional without the optional canvas package. | path: install.sh path: install-global.sh path: tests/doctor.sh path: commands/canvas.md path: USAGE.md path: README.md test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t117_canvas_state_ignore.sh && bash tests/ac/t118_canvas_entry_points.sh | IMPLEMENTED | None | None | **`install.sh`:** unchanged since `a6286cd` (empty protected diff) and ships no `canvas/`.<br>**`/canvas` without the companion:** it exits 1 with both install hints (`commands/canvas.md:19`; T118 AC5).<br>**Doctor:** canvas lines are `skip` and are never counted (`tests/doctor.sh:219-246`; T118 AC6).<br>**Changes:** the punch changes no install, doctor or core script.<br>**Tests:** T112 AC7 shows core BDD intact without `canvas/`. T117 39/39 and T118 61/61 pass. |
| FR-13 | The bridge exposes actual host capabilities, exact session binding, acknowledged delivery, busy/idle/paused state, and bounded feedback execution; unsupported sessions never claim seamless support. | path: canvas/adapters/base.py path: canvas/adapters/codex.py path: canvas/adapters/claude_code.py path: canvas/owner.py path: canvas/bridge.py path: canvas/cli.py path: canvas/server.py test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t120_stage10_punch.sh | IMPLEMENTED | None | None | **Probe binding:** live evidence is bound to version, platform, repo, executable and phase (`cli.py:68-87`).<br>**State endpoint:** `GET /api/agent` returns `agent_snapshot()`: mode, host, session, paused, busy, `blocked_reason` and pending approvals (`server.py:386-401`, `768-769`).<br>**Punch:** each change of that snapshot is pushed as the 05b-t112 `agent_state` SSE event (`server.py:379-384`, polled at `403-413`). This closes the previous gap; T120 punch P3 covers connect and pause.<br>**Budget:** 600 s per batch (`server.py:61`, `478`).<br>**CLI:** `status` exposes paused, budget and foreign-driver flags (`cli.py:174-187`).<br>**Live hosts:** both fail closed here (`canvas-c0-codex-probe.md:243-279`).<br>**Non-blocking:** the page footer shows only connected/host/session, not busy, idle or paused (see Drift map). |
| FR-14 | Publish diagrams and relevant BDD status at completed checkpoints automatically; no user-issued read/publish/refresh step in the supported flow. | path: canvas/specgraph.py path: canvas/server.py path: canvas/store.py path: canvas/publish.py path: canvas/evidence.py path: canvas/public/review.js path: tests/ac/t120_stage10_punch.sh test: bash tests/ac/t120_canvas_spec_publish.sh && bash tests/ac/t120_stage10_punch.sh && bash tests/ac/t114_canvas_evidence.sh | DRIFTED | 05b-t120 R3.2 (lines 157-161) | 10 (EXECUTE punch), or the human amends 05b-t120 R3.2 | **Previous deltas, re-checked on the tree:**<br>(1) **Crash — fixed.**<br>- An empty or blank block is a `SpecError` that names its opening fence line (`specgraph.py:67-72`, `131-143`).<br>- A non-UTF-8 spec is a `SpecError` with its line, after the R2.2 check (`specgraph.py:179-183`).<br>- The watcher reads bytes (`server.py:356`) and records each converter error once (`server.py:316-321`, `361-369`).<br>- `/api/spec-publish` answers `400` with `line`, and `do_POST` has a JSON 500 catch-all (`server.py:1040-1041`). The CLI has a catch-all (`cli.py:669-670`).<br>- T120 punch P1 passes, 13 checks.<br>(2) **`agent_state` — emitted**, and the page reloads on it (`server.py:379-401`; `review.js:396`).<br>(3) **Hop edges — pushed** as `context_updated` on a change of hop, stage or slice (`server.py:371-377`; `review.js:395`). P2 passes.<br>(4) **B11 — promoted** into `canvas-spec.md:159` and `:305`.<br>(5) **Coverage:** 35 of 51 specs convert; documented trade-off (Drift map).<br>**New delta from the punch (R3.2 regression).** The new `except Exception` in `spec_publish` (`server.py:326-331`) returns code 500 with no `retry` flag. `_spec_poll` then marks the stat values and section hash as seen (`server.py:362-369`). So any non-converter error is never retried until the section text changes:<br>- an `OSError` from the atomic write (`store.py:256-267`);<br>- a `subprocess.TimeoutExpired` from `worktree_fingerprint` (`context.py:58-61`).<br>05b-t120 R3.2 says: "After any other error (for example … an `OSError`) it records nothing, so the next poll tries again."<br>**Scratch repro:** make `docs/cascade/canvas/` read-only, then restore it with no spec edit.<br>- HEAD: one `checkpoint_error` with `line: null`. No graph appears 3.5 s after the restore, and the stale error stays in the drawer.<br>- `15c0160`: the graph is published on the next poll.<br>Recovery needs a user-issued `publish --from-spec`, a spec edit or a restart. No test covers this path or the 500 paths at `server.py:326-331`, `1040-1041` and `cli.py:669-670`. |
| FR-15 | Retry, crash recovery, cancellation, branch changes, and uncertain delivery preserve feedback and prevent blind duplicate turns or unintended continuation. | path: canvas/queue.py path: canvas/bridge.py path: canvas/server.py path: canvas/public/review.js test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t113_canvas_hardening.sh | IMPLEMENTED | None | None | **Start-up recovery:** the outbox is reconciled at start (`server.py:445-470`).<br>**Owner recovery:** `reconcile` and `_resolve` set `delivery_uncertain` or `interrupted` and mark approvals `lost` without resending (`bridge.py:443-499`).<br>**Branch or context change:** a stale `expected_context` (which includes the branch) is refused with `409` before any effect (`store.py:229-235`). The page keeps the draft (`review.js:443-445`).<br>**Reconnect:** reloads the snapshot (`review.js:364-379`).<br>**Tests:** T111 AC3/AC4 and T113 AC1 pass. |

## Scoreboard

- **Domain laws (D#):** 1 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (1 total: D1).
- **P0 (FR-01–FR-08, FR-12–FR-15):** 11 IMPLEMENTED / 1 DRIFTED (FR-14) / 0 VIOLATED / 0 REFINED / 0 MISSING (12 total).
- **P1 (FR-09–FR-11):** 3 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (3 total).
- **NFR:** none declared (`canvas-spec.md` has no NFR-n; `03-prd.md` does not exist).
- **Overall:** 15 IMPLEMENTED / 1 DRIFTED (16 total). The expected script result is `AUDIT 15/16`, DIRTY.
  - This assumes every cited suite is green when the scorer runs.
  - T112 is cited in six rows (FR-01, FR-02, FR-03, FR-06, FR-08, FR-12). It was green in all 5 runs here.

## Blocking (must be empty for PRR READY)

- **FR-14 — DRIFTED — 05b-t120 R3.2 regression introduced by `707c15d`.** Send back to 10 (EXECUTE punch), or the human amends R3.2.
  - **Fix:** in `canvas/server.py:326-331`, keep reporting the unexpected error but return `"retry": True`. Then `_spec_poll` (`server.py:363-364`) records neither `_spec_seen` nor `_spec_sig`, and the next poll tries again.
    - Deduplicate the report, so a persisting error is not appended every second.
    - Alternatively, catch only converter errors there and let other exceptions propagate, as at `15c0160`.
  - **Test:** pin it with a punch check:
    - make `docs/cascade/canvas/` unwritable while the server runs;
    - expect one spec `checkpoint_error`;
    - restore the permission without a spec edit;
    - expect `graph.json` within a few seconds.
  - **Alternative:** the human amends 05b-t120 R3.2 to accept "report once, retry only on a spec change", and records the decision. FR-14 then becomes IMPLEMENTED with no code change.

## Refinements awaiting you

None.

- The t120 B11 refinement is no longer pending. `707c15d` wrote it into `canvas-spec.md:159` and `:305`, citing a human decision on 2026-12-14.
- That decision is recorded only in the spec text and the commit message, not in the envelope (see Drift map).

## Drift map

- **The PRD is still marked as a proposal.**
  - `canvas-spec.md:3` says "PROPOSED — design review only; no implementation or hop approval."
  - `envelope.md:97-99` "Accepted artifacts" lists only `06-t82-task-routing.md`.
  - The B11 promotion (`canvas-spec.md:159`, `:305`) therefore sits in a document that still calls itself a proposal.
- **Session cookie is not short-lived** (human-deferred follow-up).
  - `canvas-spec.md:327` requires a short-lived HttpOnly SameSite=Strict cookie.
  - `server.py:896` sets `bdd_canvas_session` with no `Max-Age` or `Expires`. `sessions` (`server.py:197`, `894`) never expire while the server runs.
  - The deferral is recorded only in the `707c15d` commit message. `canvas-spec.md:327` is unchanged.
- **The footer does not render the agent state.**
  - `canvas-spec.md:96` (Footer) requires "connected/busy/idle/paused state". `05b-t112:293` says the UI "Implements all required layout regions".
  - `renderAgentStatus` (`review.js:299-306`) prints only `Connected (<host> <session>)` or `Disconnected`. `canvas/public/` has 0 hits for `paused`, `busy` or `blocked_reason`.
  - The new `agent_state` event reloads the snapshot (`review.js:396`). After the reload, only the connection line and the pending-approval alerts (`review.js:294-296`) change on screen.
- **Branch changes are not pushed.**
  - `_context_poll` keys only on (hop, stage, slice) (`server.py:373-377`). No other watcher includes HEAD or the branch:
    - the evidence token (`evidence.py:212-219`);
    - the spec signature (`server.py:352`).
  - The page's `expected_context` includes `branch` (`review.js:421-427`), and the store checks it (`store.py:229-235`).
  - After a `git switch` that leaves hop-state unchanged, the next Send gets "Save failed (409) — draft preserved" (`review.js:444`) until another event reloads the page.
  - `canvas-spec.md:129` asks for a refresh on branch changes. No feedback is lost, so this is not blocking.
- **No catch-all on GET or PUT.**
  - The punch added a JSON 500 catch-all to `do_POST` only (`server.py:1040-1041`).
  - `do_PUT` (`server.py:846-868`) catches only `StoreError`. Scratch repro: `PUT /api/graph` with `"author_role": []` raises `TypeError` (`store.py:356`; `AUTHOR_ROLES` is a set, `store.py:37`), and the client gets `RemoteDisconnected`.
  - `do_GET` (`server.py:750-809`) has the same shape.
  - This contradicts `canvas-spec.md:240` (a malformed field must get `400`). Nothing is written, and authentication is required.
- **The new catch-all error text carries an absolute local path.**
  - The `checkpoint_error` from `server.py:327` puts `str(exc)` in `error`. In the repro this is `PermissionError: … '/private/tmp/…/docs/cascade/canvas/05b-s1'`.
  - That text reaches `/api/delivery`, the SSE stream and the drawer. These are not exports (`canvas-spec.md:335`), so this is informational.
- **The punch test does not cover the catch-all paths.**
  - `tests/ac/t120_stage10_punch.sh` reaches only the `SpecError` paths.
  - The 500 paths (`server.py:326-331`, `1040-1041`) and the CLI catch-all (`cli.py:669-670`) are never exercised.
  - A busy/idle flip of `agent_state` is not exercised; P3 checks connect and pause only.
- **The punch ran without a goal for its slice.**
  - `goal.md:17` names `GOAL_SLICE: t120-canvas-spec-publish`, while `hop-state.md` is `EXECUTE 10 audit`.
  - `goal.md` last changed in `4b6c05d` (t120 EXECUTE). No `goal.sh reset` is on record for the punch hop.
  - `.cascade/loop-receipt` (modified 2026-12-14 15:40) predates `707c15d` (20:28), so no LOOP receipt covers the punch.
  - Neither `tests/ac/t120_canvas_spec_publish.sh` nor `tests/ac/t120_stage10_punch.sh` is a `REGRESS:` line (`regress.md:105-133`). The t116 punch test is one, under `### audit`.
  - Nothing in the merge gate reruns the t120 punch test until a goal reset carries it.
- **The t117 oracle manifest is stale by design.**
  - `05b-t117-canvas-state-ignore.oracle` does not match `tests/ac/t117_canvas_state_ignore.sh`.
  - The t118 manifest pins the current hash. This is the human decision C7, recorded at `05b-t118:47` (`## Decisions`, B7).
- **Out-of-scope test edit in t118.**
  - `09150d7` edited `tests/ac/t69_gradle_tuning.sh` (the install allowlist adds `.claude/commands/canvas.md`).
  - `05b-t118-canvas-entry-points.md` has 0 hits for `t69` or `allowlist`. The decision is recorded only in the commit message and the CHANGELOG.
- **Mermaid subset coverage:** 35 of 51 05b specs with `## Before vs after` convert; 16 are rejected with a line.
  - The rejected ones include `05b-t110:50`, `t111:107`, `t112:63`, `t113:20`, `t114:24`, `t115:23` and `t116:27`.
  - None crashes. The trade-off is documented in 05b-t120.
- **Docs.**
  - `README.md:58` now names t111–t120 and the t120 punch test.
  - The `USAGE.md:915` heading still says "(t111–t116)". The t116 punch test pins that anchor.
  - USAGE §B30 does not name the `context_updated` or `agent_state` events; only `CHANGELOG.md:18-20` does.
- **Releases are consistent.**
  - `VERSION`, `.claude-plugin/plugin.json:4`, `.codex-plugin/plugin.json:3` and `.claude-plugin/marketplace.json:11` are all 3.5.16.
  - `README.md:66-67` agrees. The punch adds a note under CHANGELOG 3.5.16 and makes no version bump.
- **Documented residual risks** (accepted Out of Scope):
  - Two servers share the cookie name (05b-t119).
  - CLI export does not scrub bare minted secrets (05b-t119 B5).
  - `bdd canvas approve` can be run from an unmanaged agent's Bash tool (05b-t118).
  - A repository's own top-level `canvas` package shadows the companion (`commands/canvas.md:20`; `server.py:108-118`).
  - No live host probe is valid on this machine (`canvas-c0-codex-probe.md:243-279`).
- **Scope creep:** none.
  - The punch changes only files in the 10-audit punch list.
  - The new `context_updated` event was named in punch item 6 of `056123f`.

## Punch list

1. **Blocking — `canvas/server.py:326-331` and `:362-369`.** Restore R3.2 retry semantics for non-converter errors. Keep a single visible report and do not mark the section seen. Add the read-only-directory check described under Blocking to a Stage 10 punch test. Or the human amends 05b-t120 R3.2.
2. **`canvas/public/review.js:299-306`.** Render busy, idle and paused, plus `blocked_reason`, from `state.agent` in `#agent-status`. This meets `canvas-spec.md:96`.
3. **`canvas/server.py:373-377`.** Include the branch, or HEAD, in the `context_updated` key, so a branch switch reloads the page (`canvas-spec.md:129`).
4. **`canvas/server.py:846-868` and `:750-809`.** Give `do_PUT` and `do_GET` the same JSON catch-all as `do_POST`. Make `write_graph` reject a non-string `author_role` with `400` before the set lookup (`store.py:356`).
5. **Tests.** Cover the 500 paths (`server.py:326-331`, `1040-1041`), the CLI catch-all (`cli.py:669-670`) and an `agent_state` busy/idle flip.
6. **Process (agent, next EXECUTE):**
   - run `bash tests/goal.sh reset` with a goal for slice `audit` that names `tests/ac/t120_stage10_punch.sh`;
   - make sure t120 and its punch test reach `regress.md` through `goal.sh reset` or `carry-out`;
   - run `bash tests/loop.sh` for the punch.
7. **Human: cookie lifetime.** Patch `canvas-spec.md:327` to record the deferral, or add `Max-Age` plus a server-side session expiry at `server.py:896`.
8. **Human: record-keeping.**
   - Record the B11 promotion and the t69 allowlist decision (05b-t118 `## Decisions`).
   - Record `canvas-spec.md` and the accepted `05b-t111`…`t120` under the envelope's "Accepted artifacts".
   - Update `canvas-spec.md:3` if the PRD is accepted.

## Audit verdict

**DIRTY.** FR-14 is a P0 and is DRIFTED.

- FR-14 deltas (1)–(4) of `056123f` are fixed or promoted on the tree:
  - (1) the converter crash, including the non-UTF-8 spec, the dropped `/api/spec-publish` connection and the CLI traceback;
  - (2) the missing `agent_state` event;
  - (3) the unpushed hop edges;
  - (4) the B11 promotion.
  - `tests/ac/t120_stage10_punch.sh` 24/24 confirms (1)–(3).
  - Delta (5), Mermaid coverage, remains a documented trade-off.
- The punch also changed `spec_publish` so that any non-converter error is recorded and never retried. This contradicts 05b-t120 R3.2. It is reproduced above against both HEAD and the pre-punch tree.
- The FR-02 T112 failure did not reproduce in 5 runs.
- Each of the other 15 rows has opened tree evidence and a suite that I ran green.
- The authoritative score is `bash tests/audit.sh`. Expected: `AUDIT 15/16`.

## Exit gate

- [x] Every P0 and P1 FR in `canvas-spec.md` and every declared D# (D1) has a row. No NFR-n is declared.
- [x] Every status other than MISSING has `path:` entries that exist and a runnable `test:`.
- [x] No IMPLEMENTED row lacks tree evidence.
  - Every cited file was opened.
  - Every cited suite was run green here: T111–T120, both Stage 10 punch suites, D1 and its red twin.
- [ ] The Blocking list is empty. It is not: FR-14 (R3.2 regression).
- [x] The punch list maps to send-back stages:
  - item 1 goes to 10 EXECUTE punch, or to a human amendment;
  - items 2–6 go to 10 EXECUTE punch (non-blocking);
  - items 7–8 are human decisions.
- [x] The verdict is explicit: DIRTY.
