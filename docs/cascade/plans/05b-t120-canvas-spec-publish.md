# 05b Plan — `t120-canvas-spec-publish`

Spec: [../05b-t120-canvas-spec-publish.md](../05b-t120-canvas-spec-publish.md)

## Goal

EXECUTE makes the canvas show the spec diagram during a hop. The server polls the current hop's spec and publishes
its `## Before vs after` Mermaid blocks as a `spec_derived` graph. It never replaces an agent or human graph, and it
reports unsupported Mermaid with the spec line. `bdd canvas publish --from-spec` does the same from the terminal. It
makes release 3.5.16. The frozen oracle `tests/ac/t120_canvas_spec_publish.sh` (with
`tests/fixtures/t120/check_spec_ui.mjs`) passes, and the t112–t116 and t119 canvas suites stay green.

## Steps

1. `bash tests/goal.sh reset`, then the goal validators:
   `bash tests/ac/t120_canvas_spec_publish.sh`, `bash tests/mutants.sh`, `bash tests/inv/D1_context_budget.sh --grow 400`,
   `bash tests/ac/t119_canvas_reentry.sh`, `bash tests/ac/t112_canvas_review.sh`, `bash tests/ac/t113_canvas_hardening.sh`,
   `bash tests/ac/t114_canvas_evidence.sh`, `bash tests/ac/t115_canvas_editor.sh`, `bash tests/ac/t116_canvas_capture.sh`,
   `bash tests/ac/t116_stage10_punch.sh`, `bash tests/enforcement.sh # standing` (7 carried validators, under the cap
   of 10).
2. The converter (spec R1), in a new module `canvas/specgraph.py`:
   - `spec_rel(stage, slice)`, `section(text)` (heading index and lines), `section_sha(text)`.
   - Two compiled patterns: one `NODE` line, one `NODE ARROW NODE` line, built from one `NODE` pattern with the
     R1.5 label classes and the six node forms (B12 adds `ID{text}` and `ID{"text"}`). Keywords from R1.5 are refused
     after the match.
   - `convert(repo, text, path)` → `(graph, spec_sha256)` or `SpecError(line)` / `NoSection`. Grid from B5; edge IDs
     from B6; title from the first `# ` line; `source_tree_fingerprint` from `canvas.context.worktree_fingerprint`;
     `validate_graph` before return.
   - `publish_spec(store, repo)` → reads the hop state (R4.3.6) and the spec (R4.3.5); reads the current graph and
     returns "kept" for a protected status before it converts (R2.2); then converts and writes (R2.3).
3. `canvas/store.py` (spec R2): `write_spec_graph(stage, slice, graph, *, spec_sha256, expected_context,
   client_request_id)` through `_mutate_doc`. It reads the base revision and hash with `read_graph` (outside the
   lock: `_mutate_doc` checks the base before it calls the mutator), and tries again on `ConflictError`, at most three
   times (R2.3). The mutator gets the current document under the store lock, checks the status and `spec_sha256`
   again, and stops the write for "kept" and "unchanged" (an internal exception that `write_spec_graph` turns into the
   result). The `flock` is not re-entrant: do not take `self.lock()` around `_mutate_doc`. `_build_reconciliation` does not
   change: a `spec_derived` predecessor already gives `agent_published` or `human_proposed`.
4. `canvas/server.py` (spec R3, R4.1):
   - `__init__`: the last stat signature, the last section hash per `(stage, slice)`, the notice revision.
   - `spec_publish(notice)`: under `_checkpoint_lock`, `publish_spec`; then `graph_updated` and `maybe_auto_open` on
     a publish, `checkpoint_error` (and the `/api/delivery` list) on `SpecError`, the notice and `spec_changed` on
     "kept" when `notice` is true. Any R2 result removes the `source: "spec"` entries from the error list (R3.4).
   - `_spec_poll()` and `_spec_watch_loop()` (1 s, first poll at once, `stopping.wait`), started with the other
     threads in `start()`. The first poll for a `(stage, slice)` passes `notice=False`. The poll records the stat
     values and the section hash only after a result or a converter error; after a `StoreError` or `OSError` it
     records nothing, so the next poll tries again (R3.2).
   - `/api/delivery`: `spec_changed_after_graph`.
   - `POST /api/spec-publish` next to `/api/launch`, with its rules; `spec_publish(notice=False)`; `200`, `409`,
     `400`.
5. `canvas/cli.py` (spec R4.2, R4.3): `--file` and `--context` not required by the parser; `cmd_publish` checks them
   when `--from-spec` is not set, with the same error text the parser gave. `--from-spec`: `_server_request` to
   `/api/spec-publish`, else `publish_spec` in process; map the results to R4.3.
6. `canvas/public/review.js` and `canvas/public/editor.js` (spec R5): the drawer line and the `spec_changed` listener;
   `BANNER_TEXT.spec_derived`.
7. Docs (spec R6) and release 3.5.16 (spec R7).
8. Run the goal validators. Run `bash tests/loop.sh` until `LOOP n/n`. Print `bash tests/scorecard.sh`. Commit. If
   `bash tests/switch.sh` is red, run the switch review before the edge.

## In scope this execute

- [ ] Converter and spec publish → `canvas/specgraph.py`
- [ ] `spec_derived` write → `canvas/store.py`
- [ ] Watcher, route, delivery flag → `canvas/server.py`
- [ ] `--from-spec` → `canvas/cli.py`
- [ ] Drawer notice, `spec_changed`, banner → `canvas/public/review.js`, `canvas/public/editor.js`
- [ ] Docs → `USAGE.md` §B30
- [ ] Release 3.5.16 → `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
      `.codex-plugin/plugin.json`, `CHANGELOG.md`, `README.md`

## Out of scope this execute

- `tests/ac/t120_canvas_spec_publish.sh` and `tests/fixtures/t120/check_spec_ui.mjs` (frozen).
- The t112–t119 tests and fixtures. When one of them fails, fix the product, or stop and propose the test change in
  the hop report.
- Other Mermaid syntax, hooks, the prompt hook (D1), `AGENTS.md` and the stage files.
- `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, law shards, `install.sh`, `install-global.sh`.

## Risks

- Mutants: up to 40 of the added Python and JavaScript lines are mutated and judged by the t120 oracle (about 60 s a
  run, so the gate takes about 40 min). The oracle checks each grammar rule, each protected status, the notice
  timing and the error-once rule; a line that no check reaches will survive. Add no line outside the spec.
- The watcher thread and the HTTP handlers write through the same store. Take `_checkpoint_lock` around
  `publish_spec`, as the bridge checkpoint path does. `PUT /api/graph` does not take that lock, so a stale base is
  possible: the retry of R2.3 and the record-after-result rule of R3.2 handle it.
- A `--file`/`--context` parser change must keep the t112–t116 `publish` calls working, and the error text for a
  missing `--file` must stay readable.
- The t119 AC6 checks count browser opens at start and at the first publish. The spec publish uses the same
  `maybe_auto_open` key, so the browser opens once per stage, slice and hop.
- An unsupported line in the before block would publish nothing during a hop. The two diagrams of the t120 spec
  itself use the subset only.

## Round 2 (send-back 2026-12-14)

Round 1 got `T120 90/90`, green t112–t116 and t119 suites, D1 green and `MUTANTS 39/40`. The survivor `10193244` is
`cur is None and …` → `or` at the start of a Mermaid block (`canvas/specgraph.py:131`). The oracle had no fixture spec
with a fence that is not Mermaid. Round 2 adds one AC1 check: prose and a ```` ```text ```` fence before the two
diagrams give the same graph. The AC5 first-open check now waits for the open log (up to 5 s) instead of a fixed
0.5 s, because the fake opener is a subprocess. The goal does not change. EXECUTE round 2 starts from a clean tree. It applies the
round 1 change again (kept as a patch outside the repository), checks it against R1–R6, and runs the loop again.
