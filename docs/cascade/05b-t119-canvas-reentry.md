# 05b Spec — `t119-canvas-reentry` (a user can get back into the canvas browser view)

## Summary

The Stage 11 upgrade check on 2026-12-13 found five defects in the canvas browser view:

1. `serve` and `start --serve` print a `url` without the launch secret. That URL shows only `unauthorized`. No command
   gives a working URL. The tester had to read `.cascade/canvas/server.json`.
2. `--open` opens the browser only at the first agent publish for each stage, slice and hop in one server process
   (`canvas/server.py:267-287`). After a restart with an existing graph, nothing opens.
3. A page that is not signed in shows `undefined • undefined • undefined undefined undefined • rev undefined` in the
   header (`canvas/public/review.js:44`) and gives no instruction. The other panels then fail with a `TypeError`.
4. An open tab does not react to a new `#launch=` fragment. A fragment change does not reload the page, and
   `review.js` reads the fragment only at `DOMContentLoaded` (`canvas/public/review.js:379-418`).
5. Thread messages show raw Markdown, for example backticks and `**` (`canvas/public/review.js:194,213`).

This slice adds `bdd canvas open`, makes `--open` open at start when the slice already has a graph, makes the page say
what to run when it is not signed in, signs in again on a new `#launch=` fragment, and renders a safe Markdown subset
in thread messages. It makes release 3.5.15.

Brief: `docs/cascade/05b-briefs.md`, `t119-canvas-reentry` (tag `[bug-fix]`).
Design: `docs/cascade/canvas-spec.md`, `## Security and privacy` and `### Browser layout`.

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`,
  `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not change `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, a law shard, or a human-owned `<EDIT>`
  block. The law stays in force without change.

## Changes from the brief

| B# | Brief | Spec | Why |
|---|---|---|---|
| B1 | (d) "runs the bootstrap again and then removes the fragment" | The handler removes the fragment first, then posts the secret, as the first bootstrap does | The t112 oracle checks that order for the first load (`tests/fixtures/t112/check_ui.mjs`). The secret leaves the address bar before any network call. |
| B2 | (a) the new secret expires after 120 s | The server reads `CANVAS_LAUNCH_TTL_S` at start: a number above 0 and not above 120 replaces 120; any other value gives 120 | The oracle must see an expiry in seconds, not minutes. The value can only make the time shorter. |
| B3 | (a) "cancels the unused old secret" | A new secret replaces the old one, used or not. The start-up secret in `server.json` keeps its current rules (one use, no expiry) until a new secret replaces it | t112 and t116 use the start-up secret. Their oracles stay green. |
| B4 | (b) `--open` opens at start when a graph exists | Each automatic open also makes a new secret | After a restart, or after the user signed in with `bdd canvas open`, the start-up secret can be used already. An open with a used secret shows the sign-in page. |
| B5 | (a) the secret never goes to exports | The server passes every launch secret that it made in this run to the export scrubber of `GET /api/export` | `canvas/capture.py:66` removes each `launch=<token>` by pattern, and `canvas/capture.py:380` removes the two secrets in `server.json` by value. A bare secret that the server made has neither form. `bdd canvas export` runs in its own process and cannot know it; see Out of Scope (critique C3). |
| B6 | (c) the unauthorized page text | The text goes in a new `#auth-banner` element (`role="alert"`). The header shows `—` for each field. The other panels are not rendered | A named element makes the check exact. The panels need the context to render. |
| B7 | (e) italic | Italic is `*text*` only. `_text_` stays text | `snake_case` names are common in thread messages about code. |
| B8 | (c) the unauthorized text | The banner adds the sentence `With the plugin only, type /canvas open in Claude Code.` | A plugin-only install has no `bdd` on `PATH` (critique C1). The brief's sentence stays first and unchanged. |
| B9 | — | `bdd canvas open` waits 3 s for the launcher. A launcher that still runs then counts as opened | Some `xdg-open` fallbacks keep the browser in the foreground (critique C8). A launcher that fails fast still gives an error. |

## Decisions

- **2026-12-14, default taken (standing preference: take the recommended option and record it):** `bdd canvas open
  --print` prints JSON `{"url": …, "expires_in": …}`, as every other subcommand prints one JSON object
  (`canvas/cli.py:42`). `bdd canvas open` without `--print` prints `{"opened": true, "expires_in": …}` and no URL.
  The human can reject this at the GENERATE edge; the alternative is a plain URL line for `--print`.
- **2026-12-15, human decision (Stage 10 punch round 3):** the frozen oracle `tests/ac/t119_canvas_reentry.sh` gets one
  line, `export FAKE_CODEX_STATE="$TMP/codex.json"`. Before it, AC7's fake Codex host used the shared default
  `/tmp/fake_codex_c1_state.json`, so two overlapping runs overwrote each other's turns and AC7 failed with
  `live probe failed: no active turn` (2 of 6 concurrent runs; 0 of 11 sequential runs). No check changes. The
  `.oracle` manifest no longer matches the test, as with t117 (05b-t118 C7).

## Before vs after

```mermaid
flowchart TD
  S["bdd canvas serve or start --serve"] --> U["prints url without the secret"]
  U --> X["browser: unauthorized, header shows undefined"]
  R["restart with an existing graph and --open"] --> N["nothing opens until the next publish"]
  T["open tab, new #launch= fragment"] --> Q["no reaction"]
  M["thread message with Markdown"] --> W["raw backticks and stars"]
```

```mermaid
flowchart TD
  S["bdd canvas serve or start --serve"] --> H["prints open: bdd canvas open, no secret"]
  H --> O
  O["bdd canvas open"] --> L["POST /api/launch with the bearer token"]
  L --> K["new one-time secret, 120 s, old secret refused"]
  K --> B["browser opens the URL and signs in"]
  P["bdd canvas open --print"] --> K
  Y["a request with an Origin header"] --> F["403, no secret made"]
  R["restart with an existing graph and --open"] --> A["opens once at start with a new secret"]
  X["page not signed in"] --> I["auth banner: run bdd canvas open; header shows —"]
  T["open tab, new #launch= fragment"] --> G["remove fragment, sign in, reload, reopen stream"]
  M["thread message with Markdown"] --> D["code, bold, italic, fenced code, line breaks as DOM nodes"]
  E["GET /api/export"] --> Z["every secret this server made is removed"]
```

## Benefits and trade-offs

| Item | Benefit | Trade-off |
|---|---|---|
| `bdd canvas open` and `POST /api/launch` | One command gives a working browser view at any time. No user reads `server.json`. | One more route. It accepts only the bearer token and refuses every request that has an `Origin` header. |
| 120 s one-time secrets that replace the old one | A URL in shell history or a screenshot stops working fast. | A user who waits more than 120 s runs the command again. |
| `--print` | Works on a machine with no browser launcher, and over SSH with a port forward. | The URL is on the terminal for up to 120 s. Through `/canvas open --print` it also goes into the agent transcript. |
| Open at start when a graph exists | A restart brings the view back without a new publish. | One more browser tab at each restart with `--open`. |
| Auth banner and `—` header | The page says what to do. The page never shows `undefined`. | One more element in `index.html`. |
| `hashchange` sign-in | A new URL works in an open tab. | The handler must not bind the controls twice. |
| Markdown subset | Code and emphasis in answers are readable. | A small parser in `review.js` that the oracle must check exactly. No links, lists or headings. |

## Requirements

### R1. The launch route (`canvas/server.py`)

1. Add `POST /api/launch`. The route checks Host and Origin as every route does. Then:
   1. A request that has an `Origin` header gets `403` `{"error": "browser origin"}`. This applies also to the
      server's own origin and to a request with the bearer token.
   2. A request without a valid bearer token gets `401`, except a request with a valid session cookie gets `403`.
   3. The body must be empty or the JSON object `{}`. Any other body gets `400`.
2. When the route accepts the request, it makes a new secret (`secrets.token_hex(32)`) under `auth_lock`. The new
   secret replaces the current secret. The old secret stops working, used or not. The new secret is not used yet.
   Its expiry time is now plus the TTL (`time.monotonic`).
3. The TTL is 120 s. At start, the server reads `CANVAS_LAUNCH_TTL_S`. A number above 0 and not above 120 replaces
   120. Any other value gives 120 (B2).
4. The route returns `200` `{"url": "http://127.0.0.1:<port>/#launch=<secret>", "expires_in": <TTL>}`.
5. `POST /api/session` refuses (`401`) a secret that is used, replaced, or after its expiry time. The start-up secret
   has no expiry time (B3).
6. A refused request (`400`, `401`, `403`) does not change the current secret.
7. The server keeps each secret that it made in this run. `GET /api/export` passes them to the scrubber (B5).
8. The server writes no secret that the route made to `server.json`, `server.log`, an event or a response other than
   the route's own response.

### R2. Automatic open (`canvas/server.py`)

1. Each automatic open makes a new secret as in R1.2 and opens the URL with that secret (B4).
2. At start, after `server.json` is written and the listener is ready: when `--open` is set and the store has a graph
   for the current stage and slice (`CanvasStore.read_graph`), the server opens the browser once for the current
   stage, slice and hop. A later agent publish for the same stage, slice and hop does not open it again. When
   `read_graph` raises (`StoreError`: no or unsafe stage or slice, corrupt `graph.json`) or the file cannot be read
   (`OSError`), the server opens nothing at start and starts as usual (critique C4).
3. When there is no graph, the server opens the browser at the first agent publish, as now.

### R3. The CLI (`canvas/cli.py`)

1. Add the subcommand `open` with `--repo` and `--print`. `bdd canvas open` and `/canvas open` reach it through
   the existing entry points.
2. With no running server for the repository, `open` prints an error that contains
   `no canvas server is running` and `bdd canvas serve`, and exits non-zero.
3. `open` sends `POST /api/launch` with the bearer token from `server.json` and no `Origin` header.
4. With `--print`, it prints `{"url": …, "expires_in": …}` and starts nothing.
5. Without `--print`, it starts `CANVAS_OPEN_CMD <url>` when that variable is set, else `open <url>` on macOS
   (`sys.platform == "darwin"`), else `xdg-open <url>`, in a new session. It waits up to 3 s for the launcher to
   exit (B9):
   1. exit status 0, or still running after 3 s: it prints `{"opened": true, "expires_in": …}` and no URL;
   2. the launcher cannot start, or exits non-zero in the 3 s: it prints an error that names
      `bdd canvas open --print`, and exits non-zero.
6. The JSON of `serve` (background and `--foreground`) and of `start --serve` gets the top-level key
   `"open": "bdd canvas open"`. No command output other than `open --print` contains a launch secret.

### R4. The browser view (`canvas/public/index.html`, `canvas/public/review.js`)

1. Add an empty `<div id="auth-banner" class="offline-banner" role="alert" hidden></div>` to `index.html`.
   `review.js` sets its text with `textContent`. Every use of `#auth-banner` in `review.js` first checks that the
   element exists: the t112–t116 fixtures build their DOM from fixed id lists without it (critique C5).
2. When `GET /api/context` returns `401`, the page:
   1. shows `#auth-banner` with exactly the text `Not signed in to this canvas. Run bdd canvas open in the
      repository terminal. With the plugin only, type /canvas open in Claude Code.` (B8);
   2. shows the header with `—` for each field;
   3. does not render the other panels, does not open the event stream, does not schedule a retry, and does not
      throw. This applies to the first load, to a `hashchange` sign-in and to the reconnect after a stream error
      (`scheduleReconnect`): a reconnect that gets `401` opens no stream (critique C6).
3. The header (`#context-meta`) is `<repo_name> • <branch> • <hop> <stage> <slice> • rev <graph_revision>`. A field
   that is missing, `null`, an empty string, or not a string or a number shows `—`. The header never shows
   `undefined` or `null`.
4. After a snapshot with `200` from `GET /api/context`, `#auth-banner` is hidden.
5. When `window.addEventListener` exists, `review.js` listens for `hashchange`. When the new fragment has
   `launch=<secret>`, the handler:
   1. removes the fragment with `history.replaceState`;
   2. posts the secret to `POST /api/session`;
   3. loads the snapshot again;
   4. closes the open event stream, if there is one, and opens a new one when the snapshot was signed in.
   A fragment without `launch=` does nothing. The handler does not bind the controls again. (The t112 fixture has no
   `window.addEventListener`; `review.js` must still load there.)
6. Each thread message in `#inspector-threads` and `#drawer-orphans` renders in one `div` with class
   `thread-message`. In the inspector, the text `[<author_role>] ` comes first. The body renders this subset, with
   `document.createElement`, `document.createTextNode` and `textContent` only:
   1. A line that starts with three backticks opens a fenced block. The rest of that line (a language name) is not
      shown. The next line that starts with three backticks closes the block. An open block runs to the end of the
      message. The lines between show in one `pre` element, joined with a newline, as text.
   2. Outside fenced blocks, one `br` element goes between two lines that follow each other. A fenced block takes
      the place of a `br`.
   3. In a line, read from left to right. At each position, try in this order: `` `text` `` is a `code` element;
      `**text**` is a `strong` element; `*text*` is an `em` element. `text` is the characters up to the next same
      marker; it must not be empty, and for `strong` and `em` it must not start or end with a space. A `**` that
      does not make a `strong` element stays as the two characters `**` and is not read again as `*` markers. The
      inner text is plain text (no nesting) (critique C10).
   4. A marker with no match stays as text. Raw HTML, links, images, headings and lists stay as text (B7).
7. `canvas/public` uses no `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `DOMParser`, `createContextualFragment`
   or `document.write`.

### R5. Docs

1. USAGE.md §B30: describe `bdd canvas open`, `/canvas open` and `--print`, the 120 s one-time URL, and the page
   text `Not signed in to this canvas`.
2. INTEGRATION.md, canvas section: name `bdd canvas open`.

### R6. Release 3.5.15

1. Set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `.codex-plugin/plugin.json` to
   3.5.15.
2. Add `## 3.5.15 — <date>` at the top of `CHANGELOG.md`. The entry names `bdd canvas open`, `/api/launch`, `--open`,
   `hashchange` and the `Markdown` subset.
3. README.md: `Current release: **3.5.15**`, and `t119 in 3.5.15` in the release list.

## In scope this execute

- `canvas/server.py`, `canvas/cli.py`, `canvas/public/index.html`, `canvas/public/review.js`, `canvas/public/style.css`
  (the banner style, if needed).
- USAGE.md §B30, INTEGRATION.md, README.md, CHANGELOG.md, VERSION, the three manifests.

## Definition of done

- `bash tests/ac/t119_canvas_reentry.sh` prints `T119 n/n` and exits 0.
- `bash tests/mutants.sh` exits 0.
- `bash tests/ac/t112_canvas_review.sh`, `t113`, `t114`, `t115`, `t116_canvas_capture.sh` and `t116_stage10_punch.sh`
  exit 0.
- `bash tests/inv/D1_context_budget.sh --grow 400` exits 0.
- `bash tests/loop.sh` prints `LOOP n/n`.

## What the user can do when this slice is done

- Run `bdd canvas open` (or `/canvas open`) at any time to open a signed-in canvas view.
- Run `bdd canvas open --print` to get a URL for a browser that the command cannot start.
- Restart the server with `--open` and get the view back when the slice has a graph.
- Read what to run on a page that is not signed in, and use a new URL in the tab that is already open.
- Read code and emphasis in thread answers.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t119_canvas_reentry.sh` and `tests/fixtures/t119/check_reentry_ui.mjs`)

- **AC1** `open` with no running server exits non-zero and says `no canvas server is running` and
  `bdd canvas serve`. `serve` names `"open": "bdd canvas open"` and prints no secret. `open --print` prints the URL
  and `expires_in` 120, starts no browser, and the URL signs in once (`200` and a cookie that reads
  `/api/context`); a second use gets `401`; the start-up secret gets `401` after a new secret is made.
- **AC2** Two `open --print` calls make two different secrets; the older one gets `401`; the newer one gets `200`.
- **AC3** With `CANVAS_LAUNCH_TTL_S=1`: `expires_in` is 1; a secret used at once signs in; a secret used after
  1.4 s gets `401`.
- **AC4** `POST /api/launch` gets `403` with the server's own `Origin` (also with the bearer token) and with a
  foreign `Origin`; `401` without the bearer token; `400` with an unknown body field; `403` with a session cookie
  alone; `200` and a URL with the bearer token and an empty body. The refused requests leave the current secret
  working.
- **AC5** `open` starts `CANVAS_OPEN_CMD` once with the URL, prints `{"opened": true}` and no URL or secret, and the
  URL signs in. A launcher that fails gives a non-zero exit that names `--print`. With no `CANVAS_OPEN_CMD`, `open`
  starts `open` (macOS) or `xdg-open` (other) from `PATH` with the URL. A launcher that still runs after 3 s counts
  as opened, and `open` returns in less than 10 s. The launcher runs in its own session (R3.5; round 2). With two bare secrets (no `launch=` before them) in a published
  graph, no secret that the run saw is in the event stream, `GET /api/export?format=md`, `status` output or
  `server.log`, and no secret that `/api/launch` made is in `server.json`.
- **AC6** A graph exists; a restart with `--open` starts `CANVAS_OPEN_CMD` once at start with a URL whose secret is
  not the one in `server.json`, and that URL signs in; a later publish does not open again;
  `CANVAS_LAUNCH_TTL_S=999` gives `expires_in` 120. With no graph, `--open` opens nothing at start and opens at
  the first publish. With a corrupt `graph.json`, or with no current slice, `serve --open` starts and opens nothing.
- **AC7** `start --host codex --serve` (fake host) names `"open": "bdd canvas open"` at the top level and prints no
  secret.
- **AC8** The browser fixture: a refused secret and a `401` snapshot do not throw; `#auth-banner` shows exactly the
  R4.2.1 text; the header is `— • — • — — — • rev —`; no text says `undefined` or `null`; no event stream opens. A
  `hashchange` without `launch=` does nothing. A `hashchange` with `#launch=` removes the fragment before it posts
  the secret, shows the context in the header, hides the banner, opens one stream, and binds the controls once; a
  second one closes the old stream and opens a new one. After a stream error, a reconnect that gets `401` shows the
  banner, opens no stream and schedules no retry. A partial context shows `—` for each bad field. In the drawer and
  the inspector, one `.thread-message` holds each message: its text is the message without markers; `code`,
  `strong`, `em` and `pre` hold exactly the expected text; one `br`; no element other than the allowed ones.
  Markers with a space inside stay text, and an unclosed fence runs to the end of the message with no `br`.
  `canvas/public` has none of the HTML-parsing APIs of R4.7.
- **AC9** USAGE.md §B30 names `bdd canvas open`, `/canvas open`, `--print`, `120` and `Not signed in to this canvas`;
  INTEGRATION.md names `bdd canvas open`.
- **AC10** `VERSION` is 3.5.15 or later and the manifests carry it; CHANGELOG has a `## 3.5.15` section that names
  `bdd canvas open`, `/api/launch`, `--open`, `hashchange` and `Markdown`; README names the current release,
  `t118 in 3.5.14` and `t119 in 3.5.15`.

On the tree before the fix (measured at GENERATE round 2, `T119 27/73`), every AC fails. The checks that pass before the
fix are behaviour the fix must keep: a second use and an expired or foreign request are refused, nothing leaks into
the event stream, `status`, `server.log` or `server.json`, `--open` without a graph opens at the first publish only,
a corrupt graph or a missing slice does not stop `serve --open`, and `canvas/public` uses no HTML-parsing API
(`fails-before-fix: yes` in the oracle manifest).

### Round 2 (send-back 2026-12-14, chosen in the permission dialog)

EXECUTE round 1 reached `T119 90/90`, kept the t112–t116 suites green, and reached `MUTANTS 39/40` (the 40 lowest ids
of 91). The survivor `32a4fb22` changes `start_new_session=True` to `False` on the `bdd canvas open` launcher
(`canvas/cli.py:263`). The mutant is not equivalent: without its own session, the launcher stays in the terminal's
session, so a Ctrl-C or a hangup during the 3 s wait also stops it. The round 1 oracle did not see it, because no
check read the launcher's session.

- **AC5 (added check)** The slow test launcher writes its session id (`os.getsid(0)`) to a file before it sleeps. AC5
  checks that this id is a number and is not the session id of the test process, which starts the CLI in its own
  session. A launcher started with `start_new_session=True` has its own session id.
- R1–R6 do not change. R3.5 already says "in a new session". The other AC checks do not change.
- The oracle as a whole still fails before the fix (`T119 27/73`).

## Out of Scope

- Remote access, new auth schemes, prompt-hook changes (D1).
- Spec-derived graphs and `publish --from-spec` (t120).
- `bdd canvas export` runs in its own process. It removes each `launch=<token>` and the two secrets in
  `server.json`, but not a bare secret that the server made (B5). A secret reaches a document only when someone
  pastes it.
- Two canvas servers on `127.0.0.1` share the cookie name `bdd_canvas_session` (`canvas/server.py:713`), and a
  browser does not keep cookies apart by port, so signing in to one canvas signs out the other tab (critique C2).
  The t112 oracle checks that name (`tests/ac/t112_canvas_review.sh:147`). With this slice, `bdd canvas open` signs
  the other tab in again. A cookie per port is a candidate for its own brief.
- An agent that runs `bdd canvas open` through its Bash tool. The command opens a browser on the user's machine and
  gives the agent no secret without `--print`. A separate brief can restrict it.
- Links, lists, headings, tables and nested emphasis in thread messages.
- The canvas package shadowed by a repository's own `canvas` package (t118 critique C10).
