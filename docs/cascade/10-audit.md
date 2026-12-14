# 10 Feature Audit — BDD Canvas (t111–t120)

## Method

I rebuilt every row from the current tree. I did not reuse any row or conclusion from the previous t111–t116 audit.

- **Range reviewed.** Branch `feature/canvas`, from baseline `a6286cd` (BDD 3.5.12) to HEAD `7877f5e`: 151 commits, 116 files. I re-read `6fda116..7877f5e` closely (38 commits, 52 files). That range is the t117–t120 work plus the Stage 10 punch commit.
- **Baseline documents opened.**
  - `docs/cascade/canvas-spec.md`, which serves as the PRD with FR-01…FR-15.
    - It declares no NFR-n: `grep -n NFR` gives 0 hits.
    - `docs/cascade/03-prd.md` does not exist.
  - The 05b slice specs `05b-t111` through `05b-t120`, with their critiques, and the t111–t116 switch reviews.
  - All ten `.oracle` manifests.
  - Laws and state: `docs/cascade/envelope.md`, `docs/cascade/laws/context.md`, `docs/cascade/laws/README.md`, `hop-state.md` (GENERATE 10 audit), `goal.md`, `regress.md`.
  - Process and scoring: `canvas-c0-codex-probe.md`, the stage 10 section of `product-e2e-cascade.md`, and `tests/audit.sh`.
- **Product files opened.**
  - `canvas/cli.py`, `canvas/server.py`, `canvas/specgraph.py`.
  - `canvas/store.py`: validation, reconciliation, `_mutate_doc`, `write_graph`, `write_spec_graph`.
  - `canvas/owner.py`: `ensure_state_dir`, `launch`, `request`.
  - `canvas/bridge.py`: lines 49 and 443-499. `canvas/publish.py`.
  - `canvas/evidence.py`: lines 39-67, 171 and 212-219. `canvas/context.py`: lines 22-25, 141 and 155.
  - Adapters: `canvas/adapters/codex.py` lines 155 and 223; `canvas/adapters/claude_code.py` lines 225-231.
  - Browser: `canvas/public/review.js`, `editor.js:10-15`, `index.html:28`, `evidence.js:23`.
  - Install and entry points: `install-global.sh` (the `bdd` heredoc), `install.sh:100-130`, `tests/doctor.sh:219-251`, `commands/canvas.md` and `.claude/commands/canvas.md` (`cmp`: identical), `.gitignore`.
  - Hook: `.claude/hooks/bash_guard.py` lines 57 and 211.
  - Release files: `VERSION`, the three plugin manifests, CHANGELOG 3.5.13–3.5.16, `README.md:50-67`, USAGE.md §B30 (lines 915-946), `INTEGRATION.md:267-274`.
- **Tests opened.**
  - The headers and AC sections of `tests/ac/t111`…`t120` and `tests/ac/t116_stage10_punch.sh`.
  - The diffs to `tests/ac/t110_lesson_escalation.sh` and `tests/ac/t69_gradle_tuning.sh`.
  - `tests/inv/D1_context_budget.sh` and `tests/ac/codex_compatibility.sh`.
- **Run.** These were run from the repo root; the suites work in temp directories.

  | Command | Result |
  |---|---|
  | `tests/ac/t117_canvas_state_ignore.sh` | `T117 39/39` |
  | `tests/ac/t118_canvas_entry_points.sh` | `T118 61/61` |
  | `tests/ac/t119_canvas_reentry.sh` | `T119 91/91` |
  | `tests/ac/t120_canvas_spec_publish.sh` | `T120 93/93` |
  | `t111`, `t112`, `t113`, `t114`, `t115`, `t116_canvas_capture` | each `AC all PASS` |
  | `t116_stage10_punch.sh` | `STAGE10 PUNCH ALL PASS` |
  | `bash tests/inv/D1_context_budget.sh --grow 400` | `BUDGET 24/24`, exit 0 |
  | Red twin `BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400` | exit 1 |

- **Integrity checks.**
  - Oracle hashes (`shasum -a 256`): every file pinned by the t111–t116 and t118–t120 manifests matches.
    - The t117 manifest does not match. This was deliberate: `05b-t118` `## Decisions` records it (see Drift map).
  - Protected files: `git diff a6286cd..HEAD -- .claude/hooks .githooks hooks tests/inv docs/cascade/envelope.md docs/cascade/laws install.sh` is empty.
  - `canvas/public` uses none of `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `DOMParser`, `createContextualFragment` or `document.write`.
  - `git status --porcelain` was empty before and after.
- **Scratch reproductions.** These ran in a session scratch directory outside the repository, with `PYTHONPATH` pointing at this tree.
  - An empty Mermaid block crashes the converter (FR-14 below).
  - A hop change sends no event on the stream (FR-14 below).
  - I ran the converter in memory over every 05b spec. Of the 51 that have `## Before vs after`, 35 convert.
- **Not run.** `tests/audit.sh`, `tests/dsharp_strength.sh`, `tests/mutants.sh`, `tests/loop.sh`, `tests/enforcement.sh`, `tests/barbar.sh`. The scorer sets the D# status.

## Inventory

| ID | Spec claim (quote, short) | Evidence (paths, tests, commands) | Primary status | Also-violates | Send back to stage | Notes |
|---|---|---|---|---|---|---|
| D1 | the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6 | path: .claude/hooks/seam.py path: docs/cascade/laws/context.md path: tests/inv/D1_context_budget.sh test: bash tests/inv/D1_context_budget.sh --grow 400 | IMPLEMENTED | None | None | **Validator:** run here, `BUDGET 24/24`, exit 0. **Red twin:** `BUDGET_PAD=1024 … --grow 400` exits 1. **No hook changes:** the protected-path diff on `a6286cd..HEAD` is empty, and t117–t120 each state that they change no hook. **Scoring:** the status comes from `tests/dsharp_strength.sh`. |
| FR-01 | Launch locally in an explicitly selected trusted BDD repository and bind one server instance to its canonical root. | path: canvas/server.py path: canvas/cli.py path: canvas/owner.py path: install-global.sh test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t119_canvas_reentry.sh | IMPLEMENTED | None | None | **Root and bind:** the root is pinned with `realpath` (`server.py:183`) and the server binds `127.0.0.1` (`server.py:1018`). **One writer:** non-blocking `flock` on `server.lock` (`server.py:223-231`). **Host and Origin:** checked before every route (`server.py:597-606`). **t119 `POST /api/launch`** (`server.py:617-629`): an Origin header gives 403, a cookie alone gives 403, the bearer token is required, and the body must be empty or `{}`. **Secrets:** `mint_launch` replaces the current secret, used or not, with a TTL of at most 120 s (`server.py:67-76`, `287-295`). `/api/session` refuses a used, replaced or expired secret (`server.py:853-871`). **Output:** `serve` and `start --serve` print the open hint and no secret (`cli.py:131`, `server.py:1029`). **Entry point:** since t118, `bdd canvas` loads the pack ahead of the current directory (`install-global.sh:113-117`). **Non-blocking:** the session cookie is not short-lived (see Drift map). |
| FR-02 | Agent publishes and reads a structured before/after graph through CLI/API; browser renders the exact returned revision. | path: canvas/store.py path: canvas/server.py path: canvas/cli.py path: canvas/public/review.js test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Validation:** `validate_graph` runs before any write (`store.py:104-155`). **Write:** `write_graph` is a full replacement checked against base revision, hash and context (`store.py:350-389`). It runs through `PUT /api/graph` (`server.py:810-841`) or the CLI when no server runs (`cli.py:328-351`). **Read:** `GET /api/graph` returns the bound slice only (`server.py:711-715`). **Tests:** T112 AC2 passes. **t120:** the new `publish --from-spec` path (`cli.py:314-327`) has a crash on empty Mermaid blocks; it is recorded under FR-14. |
| FR-03 | A single canvas Send durably queues an anchored question, delivers it to the bound host session automatically, and streams its answer back to the same thread. | path: canvas/server.py path: canvas/bridge.py path: canvas/queue.py path: canvas/store.py path: canvas/public/review.js test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Persist and enqueue:** the message is persisted with `add_comment`, then enqueued (`server.py:899-935`). **Overflow:** more than 100 outstanding messages per slice is refused (`queue.py:16`, `122`). **Reply:** the completed reply is stored on the original thread (`server.py:445-484`). **t119 Markdown:** thread messages render a DOM-only Markdown subset (`review.js:64-113`); no HTML-parsing API is used in `canvas/public`. **Tests:** T112 AC3 passes against the fake Codex fixture `tests/fixtures/t112/fake_codex_c1.py`. **Caveat:** there is no valid live probe on this machine.<br>- In round 4 both hosts failed closed (`canvas-c0-codex-probe.md:243-279`).<br>- The only live round trip is Claude Code 2.1.318 in round 3. Its record has no `read_only` field, so `require_evidence` rejects it (`cli.py:85-87`).<br>- Automatic delivery is therefore proven on fixtures only. |
| FR-04 | Inspector exposes source references and existing BDD artifact references without silently upgrading them to verified facts. | path: canvas/context.py path: canvas/public/review.js path: canvas/public/evidence.js test: bash tests/ac/t113_canvas_hardening.sh && bash tests/ac/t114_canvas_evidence.sh | IMPLEMENTED | None | None | **Source refs:** `read_source_ref` (`context.py:155`) caps excerpts at 200 lines (`context.py:22`). It refuses `.git`, `.ssh` and `.env*` (`context.py:25`, `141`). **Claim label:** the evidence panel labels the claim "Claim — not verified by itself" (`evidence.js:23`). **Changes:** t117–t120 do not touch `context.py` or `evidence.js`. **Tests:** T113 AC3 and T114 AC4 pass. |
| FR-05 | Evidence has observable provenance, exact original status, and current/stale/unknown freshness tied to the appropriate tree/hop/slice. | path: canvas/evidence.py path: canvas/context.py path: canvas/public/evidence.js path: tests/ac/t116_stage10_punch.sh test: bash tests/ac/t114_canvas_evidence.sh && bash tests/ac/t116_stage10_punch.sh | IMPLEMENTED | None | None | **t117 change:** only `ensure_state_dir` is added before the receipt write (`evidence.py:171`). **Receipts:** they live under the ignored `.cascade/canvas/evidence/` (`evidence.py:39-40`). **Watch token:** it covers `loop-receipt`, `loop-history` and `ev_*.json` (`evidence.py:212-219`). **t120 graphs:** a spec-derived graph records `source_tree_fingerprint` at conversion time (`specgraph.py:140-145`). **Tests:** T114 AC1–AC5 and the Stage 10 punch suite pass. |
| FR-06 | Concurrent mutations use optimistic concurrency; a stale or wrong-context request is refused without a partial write. | path: canvas/store.py path: canvas/server.py path: canvas/specgraph.py test: bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **Write path:** `_mutate_doc` checks context, request-ID replay, base revision and hash under `store.lock()`. It writes a temp file with fsync, then `os.replace` (`store.py:237-302`). **t120:** `write_spec_graph` uses the same path and returns `kept` or `unchanged` inside the lock (`store.py:391-421`). `publish_spec` retries a `ConflictError` at most three times (`specgraph.py:179-184`). **Tests:** T112 AC4 and AC5 pass. T120 AC4 shows a protected graph keeps the same bytes. |
| FR-07 | Every canvas mutation remains inside the allowlisted canvas document paths and respects BDD phase restrictions. | path: canvas/store.py path: canvas/owner.py path: canvas/bridge.py path: canvas/adapters/codex.py path: canvas/adapters/claude_code.py path: canvas/specgraph.py test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t117_canvas_state_ignore.sh && bash tests/ac/t120_canvas_spec_publish.sh | IMPLEMENTED | None | None | **Canonical writes:** only below `docs/cascade/canvas/<stage>-<slice>/` (`SAFE_SEG` plus a `realpath` prefix check, `store.py:196-208`). **Local state:** only through `ensure_state_dir`, which writes `.cascade/canvas/.gitignore` containing `*` (`owner.py:37-48`). Its callers are `cli.py:59`, `cli.py:120`, `store.py:211`, `server.py:105`, `server.py:184`, `owner.py:97`, `owner.py:171` and `evidence.py:171`. **Phase:** turns are read-only on GENERATE and NONE (`bridge.py:49`). Codex gets a `readOnly` sandbox (`codex.py:155`, `223`); Claude Code gets `plan` mode (`claude_code.py:225-231`). **t120 watcher:** it acts only on GENERATE or EXECUTE (`specgraph.py:164-166`, `server.py:336-338`). T120 AC7 shows hop-state, envelope, law shard and `.oracle` bytes unchanged. **Residual:** Claude `plan` mode is a model-level limit for Bash (`05b-t111`). |
| FR-08 | Canvas interactions cannot sign/edit protected state or directly run arbitrary commands/tests. Submitted feedback can invoke only the explicitly connected native-session bridge under existing BDD authority. | path: canvas/server.py path: canvas/owner.py path: commands/canvas.md path: .claude/commands/canvas.md path: install-global.sh test: bash tests/ac/t112_canvas_review.sh && bash tests/ac/t118_canvas_entry_points.sh && bash tests/ac/t119_canvas_reentry.sh && bash tests/ac/t120_canvas_spec_publish.sh | IMPLEMENTED | None | None | **Routes:** no HTTP route writes hop-state, envelope, laws or oracles, or runs a collector. The two new routes (`/api/launch`, `/api/spec-publish`) take the bearer token only and refuse any Origin (`server.py:617-641`). **`/canvas` command:** only the human can start it (`disable-model-invocation: true`, `commands/canvas.md:4`). It refuses `approve` before the canvas runs (`commands/canvas.md:12`). **`bdd sign`:** the t118 arm (`install-global.sh:118`) is denied to agents by `bash_guard` (`.claude/hooks/bash_guard.py:57`, `211`). **Residual** (05b-t118 Out of Scope): an agent's Bash tool in a session the owner does not manage can run `bdd canvas approve`. The owner refuses only descendants of the managed host. |
| FR-09 | Human graph editing supports add/move/rename/delete nodes, labeled links, and undo through new revisions; edits are proposals. | path: canvas/public/editor.js path: canvas/store.py path: canvas/server.py test: bash tests/ac/t115_canvas_editor.sh | IMPLEMENTED | None | None | **Status rules** (`store.py:157-188`): a human write gives `human_proposed`. An agent write gives `agent_published`, `reconciled` or `unresolved_disagreement`. **t120:** adds the `spec_derived` banner text (`editor.js:15`). A human write over a `spec_derived` graph becomes `human_proposed` (`store.py:173-174`), but no oracle exercises it: T120 AC4 covers only the agent case. **Tests:** T115 passes. |
| FR-10 | Agent can request a versioned full-diagram PNG and then inspect it with its host image tool. | path: canvas/capture.py path: canvas/public/export.js path: canvas/server.py path: canvas/cli.py path: tests/ac/t116_stage10_punch.sh test: bash tests/ac/t116_canvas_capture.sh && bash tests/ac/t116_stage10_punch.sh | IMPLEMENTED | None | None | **Changes:** `capture.py` and `export.js` are unchanged since `6fda116`. Capture writes reach the t117 state-directory helper through `store.lock()` (`store.py:210-218`). **Visual review:** `capture --inspect` records the host image tool (`cli.py:378-382`). **Tests:** T116 and the Stage 10 punch suite pass. T117 AC14d shows the capture record stays out of git. |
| FR-11 | JSON/Markdown/SVG/PNG exports identify graph revision, repository context, and evidence freshness. | path: canvas/capture.py path: canvas/server.py path: canvas/cli.py test: bash tests/ac/t116_canvas_capture.sh && bash tests/ac/t116_stage10_punch.sh && bash tests/ac/t119_canvas_reentry.sh | IMPLEMENTED | None | None | **Scrubbing:** `GET /api/export` passes the session cookies and every secret minted in the run to the scrubber (`server.py:759-771`). T119 AC5 shows no secret seen in the run appears in `GET /api/export?format=md`. **Residual** (05b-t119 B5, Out of Scope): `bdd canvas export` runs in its own process and cannot remove a bare minted secret pasted into a document. |
| FR-12 | BDD core installation and terminal-only workflows remain functional without the optional canvas package. | path: install.sh path: install-global.sh path: tests/doctor.sh path: commands/canvas.md path: USAGE.md path: README.md test: bash tests/ac/t117_canvas_state_ignore.sh && bash tests/ac/t118_canvas_entry_points.sh && bash tests/ac/t112_canvas_review.sh | IMPLEMENTED | None | None | **`install.sh`:** unchanged since `a6286cd`, and it ships no `canvas/`. Its existing copy of `.claude/commands/` now also delivers `canvas.md` to every user repository (`install.sh:111`, `125`; `CHANGELOG.md:60`). **`/canvas` without the companion:** it exits non-zero with both install hints (T118 AC5). **Doctor:** canvas lines are `skip` and never change `DOCTOR k/n` (`tests/doctor.sh:219-251`; T118 AC6). **Core `bdd` script changes in t118:** all are specified in 05b-t118 R1.<br>- An unknown subcommand now exits 2 instead of printing help (`install-global.sh:119-120`).<br>- `bdd upgrade` runs `install-global.sh` after `git pull --ff-only` (`install-global.sh:105-111`).<br>- A `sign` arm was added. **Tests:** T112 AC7 shows core BDD intact without `canvas/`. T117 AC11 shows `install.sh --check` reports no drift. T118 61/61. |
| FR-13 | The bridge exposes actual host capabilities, exact session binding, acknowledged delivery, busy/idle/paused state, and bounded feedback execution; unsupported sessions never claim seamless support. | path: canvas/adapters/base.py path: canvas/adapters/codex.py path: canvas/adapters/claude_code.py path: canvas/owner.py path: canvas/bridge.py path: canvas/cli.py test: bash tests/ac/t111_canvas_session_bridge.sh | IMPLEMENTED | None | None | **Probe binding:** live evidence is bound to version, platform, repo, executable and phase (`cli.py:68-87`). **State endpoint:** `GET /api/agent` returns mode, host, session, paused, busy and blocked_reason (`server.py:726-742`). **Budget:** 600 s per batch (`server.py:61`). **Gap:** the browser is never sent agent state (no `agent_state` event); see FR-14. **Live hosts:** probes fail closed on this machine (`canvas-c0-codex-probe.md:243-279`). **Tests:** T111 AC1–AC6 pass. |
| FR-14 | Publish diagrams and relevant BDD status at completed checkpoints automatically; no user-issued read/publish/refresh step in the supported flow. | path: canvas/specgraph.py path: canvas/server.py path: canvas/store.py path: canvas/publish.py path: canvas/evidence.py path: canvas/public/review.js test: bash tests/ac/t120_canvas_spec_publish.sh && bash tests/ac/t114_canvas_evidence.sh | DRIFTED | 05b-t120 R1.4, R1.7, R3.4, R4.1, R4.3 (one JSON object per CLI call, the FR-02 CLI contract); 05b-t112:267-268 (`agent_state` event) | 10 (EXECUTE punch); 05b if the human wants these pinned by an oracle | **Built:**<br>- the t120 spec watcher (`server.py:333-371`, `specgraph.py:163-185`);<br>- the bridge's `GRAPH_JSON_BASE64` checkpoint publish (`server.py:470-483`, `publish.py`);<br>- the `evidence_updated` mirror (`server.py:279-285`).<br>**Delta (1), crash.** An empty Mermaid block (opening fence immediately closed) raises `IndexError` at `specgraph.py:70` (`lines[0][0]` on an empty list). Reproduced in a scratch repo:<br>- `canvas publish --from-spec` prints a Python traceback, not JSON. `cli.py:664-668` does not catch `IndexError`.<br>- With the server running, `/api/delivery` still shows `checkpoint_errors: []` after 3 s. The watcher retries silently every second, because `server.py:363-371` swallows the error before `_spec_sig` is set.<br>- `POST /api/spec-publish` closes the connection with no response, because `do_POST` catches only `StoreError` and `QueueOverflowError` (`server.py:1009-1012`). The traceback goes to `server.log`.<br>- A non-UTF-8 spec takes the same path: `UnicodeDecodeError` is not an `OSError` (`server.py:347-350`).<br>**Delta (2), missing event.** 05b-t112:267-268 lists an `agent_state` SSE event. `grep -rn agent_state canvas/` gives 0 hits. The t112 switch review raised this (R8) and it was never closed.<br>**Delta (3), hop edges not pushed.** A scratch repo changed CURRENT_HOP from GENERATE to EXECUTE; the stream sent only `connected` in 5 s. `review.js` does not poll. The header and `expected_context` stay stale, and the next Send gets "Save failed (409) — draft preserved" (`review.js:442`).<br>**Delta (4), unpromoted refinement:** t120 B11 versus `canvas-spec.md:159` and `:305` (see Refinements).<br>**Delta (5), coverage:** 35 of 51 05b specs convert. The 16 that do not include all six canvas specs; first rejected lines are `05b-t111:107`, `t112:63`, `t113:20`, `t114:24`, `t115:23`, `t116:27`.<br>**Tests:** T120 93/93 and T114 pass, but no oracle covers deltas (1)–(3). |
| FR-15 | Retry, crash recovery, cancellation, branch changes, and uncertain delivery preserve feedback and prevent blind duplicate turns or unintended continuation. | path: canvas/queue.py path: canvas/bridge.py path: canvas/server.py path: canvas/public/review.js test: bash tests/ac/t111_canvas_session_bridge.sh && bash tests/ac/t113_canvas_hardening.sh | IMPLEMENTED | None | None | **Start-up recovery:** the outbox is reconciled at start (`server.py:403-428`). **Owner recovery:** `reconcile` and `_resolve` set `delivery_uncertain` or `interrupted` and mark approvals `lost` without resending (`bridge.py:443-499`). **t119 reconnect:** if the reconnect gets 401, the page shows the banner, opens no stream and schedules no retry (`review.js:320-333`, `365-378`; T119 AC8). **Tests:** T111 AC3/AC4 and T113 AC1 pass. |

## Scoreboard

- **Domain laws (D#):** 1 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (1 total: D1)
- **P0 (FR-01–FR-08, FR-12–FR-15):** 11 IMPLEMENTED / 1 DRIFTED (FR-14) / 0 VIOLATED / 0 REFINED / 0 MISSING (12 total)
- **P1 (FR-09–FR-11):** 3 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (3 total)
- **NFR:** none declared (`canvas-spec.md` has no NFR-n, and `03-prd.md` does not exist). Protected layers are unchanged and every in-force oracle pin matches.
- **Overall:** 15 IMPLEMENTED / 1 DRIFTED (16 total). The expected script result is `AUDIT 15/16`, DIRTY.

## Blocking (must be empty for PRR READY)

- **FR-14 — DRIFTED — send back to 10 (EXECUTE punch).** Fixes:
  - `canvas/specgraph.py:70`: raise `SpecError` for an empty Mermaid block.
  - `spec_publish` and the `/api/spec-publish` handler (`canvas/server.py:307-331`, `631-641`): catch every converter or read exception and return a JSON 4xx with `line`. The watcher should record each failing section once as a `checkpoint_error`.
  - Send `agent_state` (05b-t112:267-268) or a hop/context event on hop-state changes, and reload the snapshot in `review.js`. The alternative is for the human to amend 05b-t112:267-268 and accept the gap.
  - Pin these with a Stage 10 punch test.
  - After that, the human must promote or reject the t120 B11 refinement before FR-14 can be counted IMPLEMENTED.

## Refinements awaiting you

| Item | Current spec | What code does | Why it might be better | Promote vs reject |
|---|---|---|---|---|
| `FR-14` — t120 B11 | `canvas-spec.md:159`: "the agent must publish the intended graph"; `:305`: publish once per GENERATE proposal, revision and execution review; "No publication on every token/tool call" | While a GENERATE or EXECUTE hop runs, the server polls `docs/cascade/<stage>-<slice>.md` each second. It publishes the first two Mermaid blocks of `## Before vs after` as a `spec_derived` graph once for each distinct section text, so every edit to the section during drafting makes a new revision. It never replaces an `agent_published`, `human_proposed`, `reconciled` or `unresolved_disagreement` graph (`server.py:333-361`, `store.py:391-421`). | A normal hop shows a diagram with no user or agent publish step. The graph is labelled `spec_derived` with `bdd_acceptance: false`, and agent and human graphs are never overwritten. | Proposed patch for `canvas-spec.md:305`: "While a GENERATE/EXECUTE hop runs, the server may publish the hop spec's `## Before vs after` Mermaid (documented subset) as a `spec_derived` graph once per distinct section text; it never replaces an agent or human graph." **Recommendation: promote** after the FR-14 punch fixes land. |

## Drift map

- **The PRD is still marked as a proposal.**
  - `canvas-spec.md:3` says "PROPOSED — design review only; no implementation or hop approval."
  - `envelope.md` "Accepted artifacts" (lines 97-99) lists only `06-t82-task-routing.md`, and none of `canvas-spec.md` or `05b-t111`…`t120`.
  - Acceptance of the slices exists only in commit messages (for example `e0aff18`, `397078a`, `7877f5e`).
- **The previous FR-14 row was overstated.** The earlier t111–t116 audit scored FR-14 IMPLEMENTED. But `05b-t120:5-9` records that no step of a normal hop published a graph before t120.
- **Session cookie is not short-lived.**
  - `canvas-spec.md:327` requires a short-lived HttpOnly SameSite=Strict cookie.
  - `server.py:869` sets `bdd_canvas_session` with no Max-Age or Expires, and server-side `sessions` never expire while the server runs.
  - 05b-t112 dropped "short-lived" without recording a decision. The gap predates t117–t120.
- **The t117 oracle manifest is stale by design.**
  - `05b-t117-canvas-state-ignore.oracle` pins `be7b57d…`, but `tests/ac/t117_canvas_state_ignore.sh` now hashes to `62bf497…`.
  - The file changed in `941691b` (t118 GENERATE, human decision C7, recorded in `05b-t118` `## Decisions`). The t118 manifest pins the new hash.
  - Nothing re-checks older manifests.
- **Out-of-scope test edit in t118.**
  - The t118 EXECUTE commit `09150d7` edited `tests/ac/t69_gradle_tuning.sh:365-368`: the install allowlist now adds `.claude/commands/canvas.md`.
  - This file is not in 05b-t118 "In scope this execute", and the decision is not in its `## Decisions`.
  - The "human decision 2026-12-13" is recorded only in the commit message and `CHANGELOG.md:60`.
- **Missing `agent_state` event.** 05b-t112:267-268 promises it. No code emits it (0 grep hits). The t112 switch review raised it (R8) and t113 never closed it.
- **Hop edges are not pushed.** No SSE event fires on a `hop-state.md` change, and the browser does not poll. The header and `expected_context` stay stale until another event arrives (scratch repro).
- **Mermaid subset coverage.** 16 of 51 specs with the section do not convert: they use `subgraph`, `-. text .->`, `<-->`, `{{…}}`, `&`, or parentheses in unquoted labels. This includes every t111–t116 spec. The trade-off is documented in 05b-t120.
- **Converter error handling.** `spec_publish` catches only `SpecError`, `NoSection`, `NoHop` and `StoreError` (`server.py:307-331`). `do_POST` catches only `StoreError` and `QueueOverflowError` (`server.py:1009-1012`). The CLI `main` does not catch `IndexError` (`cli.py:664-668`). This contradicts 05b-t120 R4.3 and the one-JSON-per-call rule of 05b-t113 FR-H14.
- **Docs lag the code.**
  - The heading at `USAGE.md:915` still says "(t111–t116)", although B30 now covers t117–t120. `tests/ac/t116_stage10_punch.sh` pins that anchor, so renaming it means changing a REGRESS test.
  - The canvas row at `README.md:58` names only the t111–t116 acceptance tests.
- **Releases and versions are consistent.**
  - `VERSION` is 3.5.16, as are `.claude-plugin/plugin.json:4`, `.codex-plugin/plugin.json:3` and `.claude-plugin/marketplace.json:11`.
  - `CHANGELOG.md` has headings 3.5.16 (line 3), 3.5.15 (19), 3.5.14 (40) and 3.5.13 (64).
  - `README.md:66-67` says "Current release: **3.5.16**" and "t111–t117 in 3.5.13, t118 in 3.5.14, t119 in 3.5.15 and t120 in 3.5.16".
  - CHANGELOG 3.5.13 ("install.sh does not ship it", meaning the package) and 3.5.14 (install.sh ships the `/canvas` command) do not contradict each other.
- **Regression suite.** `regress.md` has no t120 line. `goal.md` still names `t120-canvas-spec-publish`; the line moves at the next `goal.sh reset`.
- **Documented residual risks** (accepted Out of Scope):
  - Two canvas servers share the cookie name (05b-t119:287-290).
  - CLI export does not scrub bare minted secrets (05b-t119 B5).
  - `bdd canvas approve` can be run from an agent's Bash tool (05b-t118).
  - A repository's own top-level `canvas` package shadows the companion. `/canvas` runs `python3 -B -m canvas` (`commands/canvas.md:20`). The children start `-m canvas.server` and `-m canvas.owner` with `cwd=<repo>` (`server.py:105-120`, `owner.py:97-110`).
  - No live host probe is valid on this machine (`canvas-c0-codex-probe.md:243-279`).
- **Scope creep:** none. `canvas/specgraph.py`, `/api/launch`, `/api/spec-publish`, `bdd sign` and `/canvas` are each specified by an accepted slice spec.

## Punch list

1. **`canvas/specgraph.py:70`.** Raise `SpecError` naming the opening fence line for an empty Mermaid block. Add checks that:
   - the CLI prints one JSON error with `<path>:<line>`;
   - `POST /api/spec-publish` returns 400 with `line`;
   - the watcher reports one `checkpoint_error`.
2. **`canvas/server.py:307-331` and `:347-350`.** Treat `UnicodeDecodeError` and any other converter exception as a recorded spec error instead of silently retrying every second.
3. **`canvas/server.py:631-641` and `:1009-1012`.** Make `/api/spec-publish` (and `do_POST` generally) return a JSON 4xx/5xx for an unexpected exception instead of closing the connection.
4. **`canvas/cli.py:664-668`.** Include `IndexError` (or a final catch-all) in the single-JSON error envelope.
5. **`agent_state` event.**
   - Either emit `agent_state` on owner busy, idle, paused and blocked changes, and reload `/api/agent` in `canvas/public/review.js`.
   - Or the human amends 05b-t112:267-268 and accepts the gap.
6. **Hop-change push.** Add `docs/cascade/hop-state.md` to the server's watch (a `context_updated` event) and reload the snapshot on it.
7. **Human: refinement.** Promote or reject the t120 B11 refinement into `canvas-spec.md:305` (and `:159`).
8. **Human: cookie lifetime.** Patch `canvas-spec.md:327` to the session-cookie behaviour, or add Max-Age plus a server-side session expiry at `server.py:869`.
9. **Docs.** Add the t117–t120 acceptance tests to the canvas row at `README.md:58`. Keep the `USAGE.md:915` heading unless the human approves the matching change to `tests/ac/t116_stage10_punch.sh`.
10. **Human: record-keeping.**
    - Record the t69 allowlist decision in `05b-t118` `## Decisions`.
    - Record `canvas-spec.md` and the accepted `05b-t111`…`t120` in the envelope's "Accepted artifacts".
    - Mark `canvas-spec.md:3` as accepted, if that is the decision.

## Audit verdict

**DIRTY.** FR-14 is a P0 and is DRIFTED.

- Deltas (1)–(3) are concrete, reproducible mismatches with accepted slice specs: the converter crash, the missing `agent_state` event, and the unpushed hop edges.
- Each of the other 15 inventory items has opened tree evidence and a green test that I ran in this audit.
- After the FR-14 punch fixes, FR-14 still needs the human to promote or reject the t120 B11 refinement before the audit can be CLEAN.
- The authoritative score is `bash tests/audit.sh`; it is expected to print `AUDIT 15/16`.

## Exit gate

- [x] Every P0 and P1 FR in `canvas-spec.md` and every declared D# (D1) has a row. No NFR-n is declared.
- [x] Every status other than MISSING has `path:` entries that exist and a runnable `test:`.
- [x] No IMPLEMENTED row lacks tree evidence: every cited file was opened, and every cited suite was run green here (T111–T120, Stage 10 punch, D1 and its red twin).
- [ ] The Blocking list is empty. It is not: FR-14.
- [x] The punch list maps to send-back stages: items 1–6 and 9 go to 10 EXECUTE punch; items 7, 8 and 10 are human decisions.
- [x] The verdict is explicit: DIRTY.
