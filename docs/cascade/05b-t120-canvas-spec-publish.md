# 05b Spec — `t120-canvas-spec-publish` (the canvas shows the spec diagram during a hop)

## Summary

No step of a normal hop publishes a canvas graph. `AGENTS.md`, the stage files, `hooks/` and `.claude/hooks/` do not
name the canvas. A graph appears only after a manual `bdd canvas publish --file … --context …`, or when the bridge
session puts a `GRAPH_JSON_BASE64` line in a feedback reply (`canvas/bridge.py:101-108`, `canvas/publish.py:17`). Thus
a user who starts the canvas and runs a hop sees `No graph published yet.` and the browser does not open.

Each 05b spec already has `## Before vs after` with a before and an after Mermaid block. The spec critic gate requires
it (`tests/lib/critique.py:82-84`). This slice makes the canvas server watch the spec of the current hop. When that
section changes, the server converts its two Mermaid blocks to one schema-v1 graph and publishes it with the new
status `spec_derived`. The server never replaces a graph that an agent or a human made. The slice adds
`bdd canvas publish --from-spec`, which does the same conversion from the terminal. It makes release 3.5.16.

Brief: `docs/cascade/05b-briefs.md`, `t120-canvas-spec-publish` (tag `[feature]`).
Design: `docs/cascade/canvas-spec.md`, `### Main flow: GENERATE review`, FR-14, `## Evidence and freshness` rules 5
and 6, `### Automatic publication and acknowledgment`.

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`,
  `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not change `.claude/hooks/*`, `hooks/*`, `.githooks/*`, `tests/inv/*`, a law shard, or a
  human-owned `<EDIT>` block. The law stays in force without change.

## Changes from the brief

| B# | Brief | Spec | Why |
|---|---|---|---|
| B1 | (a) "watches the spec of the current hop" | The server watches only when `CURRENT_HOP` is `GENERATE` or `EXECUTE` and `CURRENT_STAGE` and `CURRENT_SLICE` are set. It reads the hop state again at each poll | With `CURRENT_HOP: NONE`, the stage and slice often name an accepted slice. A publish then writes a new canonical file that no hop asked for. |
| B2 | (b) "When the `## Before vs after` section … changes" | "Changes" means: the SHA-256 of the section text is not the `spec_sha256` in the current `spec_derived` graph. A change of the file time only, or an edit outside the section, makes no revision. After a restart, an unchanged section makes no revision | The brief's done-when says "no edit makes no new revision". A hash in the graph also holds across a restart. |
| B3 | (b) "its two Mermaid blocks" | The first two Mermaid blocks of the section are used. Fewer than two gives a `checkpoint_error` that names the section heading line. A missing spec file or a missing section gives no publish and no error | `critique.py` accepts two or more blocks. A spec in progress often has no section yet; an error at each poll is noise. |
| B4 | (c) the grammar | The node ID is `[A-Za-z_][A-Za-z0-9_]*` and not a Mermaid keyword. An unquoted label has no brackets, parentheses, braces or quotes, so other Mermaid shapes are not read as labels. A label has no spaces at its start or end and is not empty. The arrow may have spaces around it. A node without a label has its ID as its title. When a node has two different labels, the last label is used (as in Mermaid). An empty line is ignored | The brief names the forms, not these details. The oracle must check exact values. |
| B5 | (c) "a fixed grid" | Node `k` (0-based, in order of first appearance in its block): `TD` → `x = 40 + 200·(k div 4)`, `y = 40 + 120·(k mod 4)` (columns of four, top to bottom); `LR` → `x = 40 + 200·(k mod 4)`, `y = 40 + 120·(k div 4)` (rows of four, left to right) | One exact formula whose main axis follows the Mermaid direction, so a chain reads the same way as in the spec (critique C4). A user can then move nodes in the editor. |
| B6 | (c) node and edge fields | Node: `kind` `"spec"`, `description` `""`, empty `source_refs`, `law_ids` and `ac_ids`. Edge: `id` `<from>-><to>`; the second and later edges with the same `from` and `to` get `#2`, `#3`, …; `label` is the edge text or `""` | Schema v1 needs every field (`canvas/store.py:34-35`). The IDs are stable when the block does not change. |
| B7 | (d) "sends a `checkpoint_error` event that names the spec line" | The event and the `GET /api/delivery` entry have `source: "spec"`, `path`, `line` (1-based, in the spec file) and an `error` text that contains `<path>:<line>`. The server sends one error for each section text that fails, not one at each poll | The review drawer already shows `checkpoint_errors` from `/api/delivery` (`canvas/public/review.js:290`). |
| B8 | (e) "the review drawer shows `spec changed after this graph`" | The server keeps the section hash that it saw last. When the hash changes and the current graph has a protected status, `GET /api/delivery` returns `spec_changed_after_graph: true` until the graph gets a new revision. The drawer (`#drawer-alerts`) then shows the line `spec changed after this graph`. The server sends a `spec_changed` event | The server does not know the spec text that an agent read. A change that the server saw is the evidence it has. |
| B9 | (e) protected graphs | The editor banner (`#reconciliation-banner`) gets a text for `spec_derived` | Without it, the banner shows `Agent-published proposal` for a graph that no agent made (`canvas/public/editor.js:10-15,77`). |
| B10 | (g) `bdd canvas publish --from-spec` | With a running server, the CLI sends `POST /api/spec-publish` with the bearer token and no `Origin` header, and the server does the conversion. With no server, the CLI does it in its own process through `CanvasStore`. `--from-spec` cannot go with `--file` or `--context` | The pattern of `cmd_publish` (`canvas/cli.py:326-337`): the running server is the one writer (`canvas-spec.md`, `### Ownership, concurrency, and crash behavior`). |
| B11 | the brief as a whole | The brief differs from two lines of `docs/cascade/canvas-spec.md`, and this spec keeps the brief: (1) "the agent must publish the intended graph" (`canvas-spec.md:159`) — a derived graph is labelled `spec_derived`, never replaces a graph that an agent or a human made, and an agent publish replaces it; (2) "No publication on every token/tool call" (`canvas-spec.md:305`) — the server publishes once for each distinct section text that converts, not at each save or each tool call, and an unchanged section makes no revision | Critique C2. The human signed the brief after the design. A derived graph is a starting view for the GENERATE review, not the agent's intended graph. |
| B12 | (c) the node forms; Out of scope "other Mermaid syntax" | Two more node forms: `ID{text}` and `ID{"text"}` (the Mermaid decision node), with the same label rules. Their `kind` is `"spec"`, as for the other forms | Human decision 2026-12-14 (critique C1, chosen in the dialog). Without them, 11 of the 51 05b specs with the section convert; with them, 35. |

## Decisions

- **2026-12-14, human decision (critique C1, chosen in the dialog: "Add decision nodes"):** the subset also accepts
  `ID{text}` and `ID{"text"}` (B12). This widens the brief's "Out of scope: other Mermaid syntax" by these two forms
  only.
- **2026-12-14, default taken (standing preference: take the recommended option and record it):** the exit status of
  `bdd canvas publish --from-spec`. A publish, and an unchanged section, exit 0. A protected graph, an unsupported
  line, fewer than two blocks, a missing section and a hop without a slice exit non-zero with an error. The human can
  reject this at the GENERATE edge; the alternative is exit 0 with `"published": false` for a protected graph.

## Before vs after

```mermaid
flowchart TD
  S["bdd canvas serve --open"] --> H["hop runs, agent writes the spec"]
  H --> N["canvas: No graph published yet, no browser"]
  P["bdd canvas publish --file --context"] --> G["graph only when someone hand-writes JSON"]
```

```mermaid
flowchart TD
  S["bdd canvas serve --open"] --> W["server polls the current hop spec each second"]
  W -->|GENERATE or EXECUTE, section hash changed| K["current graph status"]
  K -->|agent or human graph| X["keep it; drawer: spec changed after this graph"]
  K -->|no graph or spec_derived| V["convert two Mermaid blocks, subset only"]
  V -->|converted| D["publish spec_derived, open the browser once"]
  V -.-> E["unsupported line: keep graph, checkpoint_error names path:line"]
  F["bdd canvas publish --from-spec"] -->|server running| R["POST /api/spec-publish"]
  F -->|no server| C["convert and write in the CLI process"]
  R --> Z["same checks; kept or unsupported: non-zero exit, no drawer notice"]
  C --> Z
```

## Benefits and trade-offs

| Item | Benefit | Trade-off |
|---|---|---|
| Spec watcher in the server | The canvas opens on the spec diagram during a normal hop. No user or agent step is needed. | A poll each second reads the hop state and stats one file. It reads the file only when its size or time changes. |
| `spec_derived` status | The UI and the next writer can see that no agent or human reviewed the graph. | One more status in the store and the editor banner. |
| Protected graphs are kept | An agent's or a human's graph is never lost to a spec edit. | The derived graph can be old. The drawer notice says so; the agent publishes again or the user runs nothing. |
| A small Mermaid subset | A converter that the oracle can check line by line, with no Mermaid library. | Specs that use `subgraph`, decisions `{}`, chains or styles get a `checkpoint_error` and no graph. Measured at GENERATE on 2026-12-14 with a scratch converter: of the 51 05b specs in this repository that have the section, 35 convert with this subset (11 without the decision nodes of B12). The rest fail on `subgraph`, `-. text .->`, `<-->`, `{{…}}`, `&` or parentheses in an unquoted label. A wider subset is a candidate for its own brief. The two diagrams of this spec use the subset only. |
| `publish --from-spec` | A manual path when the server is not running, and a way to see the error in the terminal. | One more route, `POST /api/spec-publish`, with the same bearer and `Origin` rules as `/api/launch`. |
| The graph is a canonical canvas file | It follows Evidence rule 5: a publish can make the loop receipt stale, and the normal gate refreshes it. | During EXECUTE, the first publish changes the worktree fingerprint once. A spec that does not change makes no second change. |

## Requirements

### R1. The converter (`canvas/` — a new module or a function in an existing one)

1. Input: the spec text and its repository-relative path. Output: a schema-v1 graph, or an error with a 1-based line
   number in the spec file.
2. The section is the text under the first line `## Before vs after` up to the next line that starts with `## ` or
   the end of the file. With no such line, the result is "no section" (no error, B3).
3. The blocks are the first two fenced blocks in the section that open with a line ```` ```mermaid ```` and close with
   a line ```` ``` ````. Block 1 is `views.before`, block 2 is `views.after`. With fewer than two, the error names the
   heading line (B3).
4. In each block, the lines are read in order. A line that is empty after its spaces are removed is ignored. The first
   other line must be `flowchart TD`, `flowchart LR`, `graph TD` or `graph LR`. Each later line must be one of:
   1. `NODE`;
   2. `NODE ARROW NODE`, with zero or more spaces before and after `ARROW`.
5. `NODE` is `ID`, `ID[text]`, `ID["text"]`, `ID(text)`, `ID{text}` or `ID{"text"}` (B12). `ID` is `[A-Za-z_][A-Za-z0-9_]*` and is not one of the
   Mermaid keywords `end`, `subgraph`, `graph`, `flowchart`, `direction`, `style`, `classDef`, `class`, `click` and
   `linkStyle`. In `ID[text]`, `ID(text)` and `ID{text}` the text has none of the characters `[`, `]`, `(`, `)`, `{`,
   `}` and `"` (so the Mermaid shapes `([…])`, `[(…)]`, `[[…]]` and `{{…}}` are not accepted). In `ID["text"]` and
   `ID{"text"}` the text has no `"`. The
   label is the text without spaces at its start and end, and must not be empty. A node with no label has its ID as
   its title. When the same ID has two different labels, the last label is the title (B4).
6. `ARROW` is one of:
   1. `-->` — `delivery: "direct"`, label `""`;
   2. `-->|text|` — `delivery: "direct"`, label is the text (no `|`, not empty after the spaces are removed);
   3. `-- text -->` — `delivery: "direct"`, label is the text; there is at least one space after `--` and before
      `-->`;
   4. `-.->` — `delivery: "async"`, label `""`.
7. Any other line is an error with the line number of that line in the spec file. Examples: `flowchart TB`,
   `flowchart`, `sequenceDiagram`, `A{{text}}`, `A{}`, `A([text])`, `A[(text)]`, `A --> B --> C`, `A & B --> C`,
   `A ==> B`, `A -.->|text| B`, `subgraph`, `end`, `classDef`, `style`, `click`, `%%` comments, `1A`, `A[]`,
   `A -->|| B`.
8. Nodes: `id` = the ID, `title` = the label (R1.5), `kind` = `"spec"`, `description` = `""`, `source_refs`,
   `law_ids`, `ac_ids` = `[]`, and `x`, `y` from the grid of B5. Edges: `id` from B6, `from`, `to`, `label`,
   `delivery` from R1.6. The node order and the edge order are the order of first appearance in the block.
9. Graph: `schema_version` 1; `title` = the text of the first line of the spec that starts with `# `, without the
   `# `, or the spec path when there is no such line; `spec_ref` = the spec path; `source_tree_fingerprint` = the
   worktree fingerprint at the time of the conversion (`canvas/context.py`, the same function `read_context` uses;
   Evidence rule 6). The graph must pass `validate_graph`. A graph that the store refuses gives an error that names
   the heading line.
10. The converter makes no model call, runs no command, and reads no file other than the spec.

### R2. The `spec_derived` write (`canvas/store.py`)

1. A spec-derived write stores `reconciliation` with `status: "spec_derived"`, `bdd_acceptance: false`, `spec_ref`,
   `spec_sha256` (the SHA-256 hex of the section text, from the `## Before vs after` line to the end of the section),
   `proposed_by`, `proposed_revision`, `reconciled_at`, `reconciled_by` and `reconciled_revision` all `null`,
   and a `summary` that names the spec path. The write result has `bdd_acceptance: false`.
2. The protection check comes first. When the current graph has the status `agent_published`, `human_proposed`,
   `reconciled` or `unresolved_disagreement`, the result is "kept" with that status, and R1 does not run: a spec
   that does not convert gives "kept", not a converter error (critique C3).
3. Otherwise R1 runs, and under one store lock the write reads the current graph again and then:
   1. no graph, or a graph with status `spec_derived` and another `spec_sha256`: writes the next revision;
   2. a graph with status `spec_derived` and the same `spec_sha256`: writes nothing (result "unchanged");
   3. a graph with a protected status (it changed after the check of R2.2): writes nothing (result "kept").
   When another writer changed the graph between the read of the base revision and the lock (`ConflictError`), the
   write reads the base again and tries again, at most three times (critique C7).
4. A later agent write over a `spec_derived` graph gives `agent_published`. A later human write gives
   `human_proposed`. The existing statuses do not change in any other way.
5. The write uses the existing revision, mutation-id, context and atomic-write rules of `CanvasStore`. Feedback
   threads whose anchor is gone become orphaned, as for any graph write.

### R3. The spec watcher (`canvas/server.py`)

1. While the server runs, a thread polls at most every 1 s. At each poll it reads the hop state. With `CURRENT_HOP`
   `GENERATE` or `EXECUTE` and a stage and a slice that `CanvasStore` accepts, it stats
   `docs/cascade/<CURRENT_STAGE>-<CURRENT_SLICE>.md` with `os.stat`. It reads the file only when the size, the
   modification time or the path is not the same as at the last poll. With any other hop, it does nothing (B1).
2. When the section hash differs from the hash that the thread saw last, the thread runs R2 (and R1 through it). The
   first poll after start counts as a change. The thread records the stat values and the section hash as seen only
   after R2 gives a result (published, unchanged, kept) or R1 gives a converter error. After any other error (for
   example a `ConflictError` after the retries of R2.3, or an `OSError`) it records nothing, so the next poll tries
   again (critique C7).
3. A publish (R2.3.1) sends `graph_updated` with the revision and the document hash, as the other graph writes do,
   and then calls the existing automatic open for the stage, slice and hop. With `--open`, the browser opens at the
   first publish for that stage, slice and hop, and not again (brief (f)).
4. A converter error sends `checkpoint_error` and adds the same entry to the list that `GET /api/delivery` returns
   (B7). The graph does not change. A later result of R2 (published, unchanged or kept) for the same server run removes
   every entry with `source: "spec"` from that list (critique C9). Entries from other sources stay.
5. A "kept" result sets the notice of B8 and sends `spec_changed`, except at the first poll for a stage and slice
   in this server run: that poll only records the section hash. `GET /api/delivery` returns
   `spec_changed_after_graph: true` while the graph revision is the one that was current when the notice was set.
   In all other cases it returns `false`. Thus a restart with no edit sets no notice.
6. The watcher writes only `docs/cascade/canvas/<stage>-<slice>/graph.json`, `feedback.json` (orphan sync) and files
   under `.cascade/canvas/`. It never writes `docs/cascade/hop-state.md`, `docs/cascade/envelope.md`,
   `docs/cascade/laws/*`, a `.oracle` file, a spec or a test.
7. An exception in a poll does not stop the thread or the server.

### R4. The route and the CLI

1. `POST /api/spec-publish` in `canvas/server.py`: the same rules as `POST /api/launch` — `Origin` present → `403`;
   no valid bearer → `401` (`403` with a valid session cookie); a body other than empty or `{}` → `400`. Otherwise it
   runs R2 (with R1) once, now, with the events and the error list of R3.3 and R3.4 (not R3.5), and returns: `200` with the R4.3.1 or
   R4.3.2 object; `409` with an `error` that names the status for "kept"; `400` with an `error` (and `line` for a
   converter error) for R4.3.4 to R4.3.6.
2. `bdd canvas publish --from-spec [--repo R]` in `canvas/cli.py`. `--file` and `--context` are required only
   without `--from-spec`; with it, either one is an error. With a running server, the CLI sends R4.1. With no server,
   it runs R1 and R2 in its own process.
3. Output (one JSON object, as the other subcommands):
   1. publish: `{"published": true, "revision": N, "status": "spec_derived", "spec_ref": P}`, exit 0;
   2. unchanged: `{"published": false, "reason": "unchanged", "revision": N}`, exit 0;
   3. kept: an error that names the current status, exit non-zero;
   4. converter error: an error that contains `<path>:<line>`, exit non-zero;
   5. no section, or no spec file: an error that names `Before vs after` and the path, exit non-zero;
   6. a hop other than `GENERATE` or `EXECUTE`, or no stage or slice: an error, exit non-zero.

### R5. The browser view

1. `canvas/public/review.js`: when `state.delivery.spec_changed_after_graph` is `true`, `#drawer-alerts` gets one
   element with exactly the text `spec changed after this graph`, built with `textContent`. The page reloads its
   snapshot on a `spec_changed` event.
2. `canvas/public/editor.js`: `BANNER_TEXT.spec_derived` is exactly `Spec-derived diagram from the Before vs after
   section — not reviewed; human BDD signing still required`. The other banner texts do not change.

### R6. Docs

1. USAGE.md §B30: the journey — start the canvas once (`bdd canvas serve --open`), run the hop, the canvas opens on
   the spec diagram, ask questions in the browser, sign edges in the terminal. It names `spec_derived`,
   `publish --from-spec`, `Before vs after`, the Mermaid subset, and `spec changed after this graph`.

### R7. Release 3.5.16

1. Set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `.codex-plugin/plugin.json` to
   3.5.16.
2. Add `## 3.5.16 — <date>` at the top of `CHANGELOG.md`. The entry names `--from-spec`, `spec_derived`,
   `Before vs after` and `/api/spec-publish`.
3. README.md: `Current release: **3.5.16**`, and `t120 in 3.5.16` in the release list.

## In scope this execute

- `canvas/server.py`, `canvas/store.py`, `canvas/cli.py`, a converter module under `canvas/` if needed,
  `canvas/public/review.js`, `canvas/public/editor.js`.
- USAGE.md §B30, README.md, CHANGELOG.md, VERSION, the three manifests.

## Definition of done

- `bash tests/ac/t120_canvas_spec_publish.sh` prints `T120 n/n` and exits 0.
- `bash tests/mutants.sh` exits 0.
- `bash tests/ac/t112_canvas_review.sh`, `t113`, `t114`, `t115`, `t116_canvas_capture.sh`, `t116_stage10_punch.sh`
  and `t119_canvas_reentry.sh` exit 0.
- `bash tests/inv/D1_context_budget.sh --grow 400` exits 0.
- `bash tests/loop.sh` prints `LOOP n/n`.

## What the user can do when this slice is done

- Start the canvas once with `bdd canvas serve --open`, run a hop, and see the spec's Before vs after diagram in the
  browser as soon as the spec has that section.
- Edit the section and see the diagram change within a few seconds.
- See in the drawer when the spec changed after an agent or a human made the graph.
- Run `bdd canvas publish --from-spec` to publish the diagram, or to see the line that the converter does not accept.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t120_canvas_spec_publish.sh` and `tests/fixtures/t120/check_spec_ui.mjs`)

- **AC1** In a fixture repository (`GENERATE`, `05b`, `s1`) with no server, `publish --from-spec` publishes revision 1:
  status `spec_derived`, `bdd_acceptance` false, `spec_ref`, `spec_sha256`, the title; the exact node IDs, titles,
  kinds, coordinates (both grids, B5) and empty fields; the exact edge IDs (with `#2`), ends, labels and deliveries for
  every arrow form; both decision forms (B12); a node with two labels has the last one; a node with no label has its
  ID. When the section has prose and a ```` ```text ```` fence before the two diagrams, `--from-spec` publishes the
  same graph (R1.3; round 2).
- **AC2** A second `--from-spec` with no edit, a change of the file time only, and an edit outside the section each
  give `unchanged` and keep the revision. An edit in the section gives revision 2.
- **AC3** Each unsupported line of R1.7 (and a bad header) gives a non-zero exit with `docs/cascade/05b-s1.md:<line>`
  for its exact line, and the graph keeps its revision and hash. One block gives an error that names the heading line.
  No section gives an error that names `Before vs after`. `CURRENT_HOP: NONE` gives an error.
- **AC4** Over each protected status (`agent_published`, `human_proposed`, `unresolved_disagreement`, `reconciled`),
  `--from-spec` exits non-zero, names that status, and keeps the graph. Over an `agent_published` graph, a spec that
  does not convert also names the status and no line (R2.2). An agent publish over a `spec_derived` graph
  gives `agent_published`.
- **AC5** The server with `--open` and no graph publishes revision 1 with the expected graph within 5 s and starts
  `CANVAS_OPEN_CMD` once. A file-time change and an edit outside the section make no revision. A section edit makes
  revision 2 within 5 s, sends `graph_updated` on the event stream, and opens nothing more. An unsupported line keeps
  revision 2 and gives a `checkpoint_error` event and a `/api/delivery` entry with `source` `spec` and the exact
  `line`, once and not at each poll. A fix makes revision 3 and removes the spec errors (R3.4). A same-size edit with
  the same file time (the watcher does not read it, R3.1) is published by `--from-spec` through the server as revision
  4, with `graph_updated` on the event stream; `POST /api/spec-publish` with the bearer token then gets `200`
  `unchanged`. No publish opens the browser a second time.
- **AC6** With the server running, an agent publish makes `agent_published`; a later section edit keeps the graph,
  sets `spec_changed_after_graph` to true and sends `spec_changed`; `--from-spec` names `agent_published` and exits
  non-zero. A section edit that does not convert also sends `spec_changed`, adds no spec error and keeps the notice.
  A new graph revision clears the notice. `POST /api/spec-publish` gets `403` with an `Origin` header and `401` with no bearer token. After a
  restart with no edit, the server makes no revision and the flag is false.
- **AC7** With `CURRENT_HOP: NONE`, the server makes no graph. In every run, `hop-state.md`, `envelope.md`, the law
  shard and the `.oracle` file keep their bytes, and `git status` shows changes only in the spec that the test
  edited and under `docs/cascade/canvas/`.
- **AC8** The browser fixture: `#drawer-alerts` shows `spec changed after this graph` when the flag is true (over an
  `agent_published` graph) and not when it is false (over a `spec_derived` graph), so the flag and not the status
  decides (critique C5); `#reconciliation-banner` shows the R5.2 text for `spec_derived` and the old text for
  `agent_published`; a `spec_changed` event reloads the snapshot.
- **AC9** USAGE.md §B30 names `publish --from-spec`, `spec_derived`, `Before vs after` and
  `spec changed after this graph`; `VERSION` is 3.5.16 or later and the manifests carry it; CHANGELOG has a
  `## 3.5.16` section that names `--from-spec`, `spec_derived`, `Before vs after` and `/api/spec-publish`; README
  names the current release and `t120 in 3.5.16`.

On the tree before the fix (measured at GENERATE round 2, `T120 18/94`; the two more passes are the AC7 checks of
the round 2 fixture repository), every AC fails. The checks that
pass before the fix are behaviour the fix must keep: nothing writes hop state, the envelope, a law shard or an oracle
file; `CURRENT_HOP: NONE` makes no graph; `--from-spec` with `--file` and a hop without a slice are errors;
`POST /api/spec-publish` without the bearer token gets `401`; no spec error is left after a good conversion; the
drawer and the banner do not change for an `agent_published` graph with no notice. The brief is tagged `[feature]`, so
the oracle manifest has no `fails-before-fix` line.

### Round 2 (send-back 2026-12-14, chosen in the dialog)

EXECUTE round 1 reached `T120 90/90`, kept the t112–t116 and t119 suites green, kept D1 green, and reached
`MUTANTS 39/40` (the 40 lowest ids of 222). The survivor `10193244` changes `cur is None and …` to `cur is None or …`
on the line that starts a Mermaid block (`canvas/specgraph.py:131`). The mutant is not equivalent. With it, each line
outside a block starts a block. When the section has a fence that is not Mermaid before the two diagrams, the mutant
reads the prose and that fence as block 1 and stops with `unsupported Mermaid`. R1.3 says that only a
```` ```mermaid ```` fence starts a block. The round 1 oracle did not see it, because no fixture spec had another fence.

- **AC1 (added check)** A fixture spec has a prose line and a ```` ```text ```` fence between `## Before vs after` and
  the first diagram. `--from-spec` publishes revision 1 with the same exact nodes and edges as the AC1 spec.
- **AC5 (wait, not a new check)** The check "the first spec-derived publish starts `CANVAS_OPEN_CMD` once" waited a
  fixed 0.5 s after revision 1. The fake opener is a subprocess, so under load it can log after that time (seen once
  at GENERATE round 2: `T120 92/93` on the round 1 build). The check now reads the open log until it has one line or
  5 s pass (the AC5 time limit), waits 0.5 s more, and then requires exactly one line, as before.
- R1–R6 do not change. The other AC checks do not change. The AC1 spec text does not change, so the line numbers of
  AC3 do not change.

## Out of Scope

- Other Mermaid syntax (B12 adds only the two decision-node forms), `sequenceDiagram` and `stateDiagram`, styles and
  subgraphs.
- Hook changes, prompt-hook changes (D1), and a stage-file or `AGENTS.md` step that publishes.
- Automatic agent publishing. A derived graph is not a reviewed graph.
- A notice for a spec that changed while the server was not running (B8).
- `source_refs` on derived nodes.
