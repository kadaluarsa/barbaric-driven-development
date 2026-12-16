# 05b Plan — `t119-canvas-reentry`

Spec: [../05b-t119-canvas-reentry.md](../05b-t119-canvas-reentry.md)

## Goal

EXECUTE makes the canvas browser view reachable again: `bdd canvas open` mints a one-time launch URL through
`POST /api/launch`, `--open` opens at start when the slice has a graph, the page that is not signed in says what to run,
a new `#launch=` fragment signs in an open tab, and thread messages render a safe Markdown subset. It makes release
3.5.15. The frozen oracle `tests/ac/t119_canvas_reentry.sh` (with `tests/fixtures/t119/check_reentry_ui.mjs`) passes,
and the t112–t116 canvas suites stay green.

## Steps

1. `bash tests/goal.sh reset`, then the goal validators:
   `bash tests/ac/t119_canvas_reentry.sh`, `bash tests/mutants.sh`, `bash tests/inv/D1_context_budget.sh --grow 400`,
   `bash tests/ac/t112_canvas_review.sh`, `bash tests/ac/t113_canvas_hardening.sh`,
   `bash tests/ac/t114_canvas_evidence.sh`, `bash tests/ac/t115_canvas_editor.sh`,
   `bash tests/ac/t116_canvas_capture.sh`, `bash tests/ac/t116_stage10_punch.sh`, `bash tests/enforcement.sh # standing`.
2. `canvas/server.py` (spec R1, R2):
   - `__init__`: `self.launch_expires = None` (the start-up secret has none), `self.issued_secrets = set()`,
     `self.launch_ttl` from `CANVAS_LAUNCH_TTL_S` (0 < value <= 120, else 120).
   - `mint_launch()`: under `auth_lock`, a new `token_hex(32)` replaces `launch_secret`, `launch_consumed = False`,
     `launch_expires = monotonic() + ttl`; add it to `issued_secrets`; return the URL.
   - `POST /api/session`: also refuse when `launch_expires` is set and passed.
   - `POST /api/launch` before `_require_api`: Origin present → 403; bearer → body check → `mint_launch()`; a valid
     cookie → 403; else 401.
   - `maybe_auto_open`: use `mint_launch()` for the URL.
   - `start()`: after the threads start, when `auto_open` and `store.read_graph(stage, slice)` is not `None`, call
     `maybe_auto_open(stage, slice, hop)`. Catch `StoreError` and `OSError` around `read_graph` (as
     `_reconcile_canonical_to_outbox` does) and open nothing then.
   - `/api/export`: `extra_secrets = sessions + issued_secrets`.
   - The start report gets `"open": "bdd canvas open"`.
3. `canvas/cli.py` (spec R3): `cmd_open` with `--print`; the no-server error; the launcher (`CANVAS_OPEN_CMD`, else
   `open` on darwin, else `xdg-open`) in a new session with a 3 s wait — exit 0 or still running is success, a start
   error or a non-zero exit is the error that names `--print`; the `"open"` key in `cmd_serve` (both modes, through
   the start report) and `_maybe_start_server`.
4. `canvas/public/index.html` and `review.js` (spec R4):
   - an empty `#auth-banner` in `index.html`; `review.js` sets its text; every use checks the element exists.
   - `field(v)` → `—` for a bad value; `renderContextMeta` uses it.
   - `loadSnapshot`: on `401` from `/api/context`, show the banner, render the header with `—`, return `false`;
     else hide the banner and return `true`.
   - `authenticate(secret)`: the `POST /api/session`; used by `bootstrap` and by the `hashchange` handler.
   - `hashchange` (guarded by `typeof window.addEventListener === 'function'`): read `launch=`, `replaceState`,
     `authenticate`, `loadSnapshot`, close `state.es`, `connectEvents` when signed in.
   - `bootstrap` and `scheduleReconnect`: `connectEvents` only when the snapshot was signed in; a reconnect that gets
     `401` shows the banner and schedules no retry.
   - `renderMarkdown(body)` → a `div.thread-message` built with `createElement`/`createTextNode`; used in the inspector
     threads and the orphan drawer. Inline order: code, then `**`, then `*`; empty or space-bounded inner text stays
     text; an unmatched `**` stays as `**`.
5. Docs (spec R5) and release 3.5.15 (spec R6).
6. Run the goal validators. Run `bash tests/loop.sh` until `LOOP n/n`. Print `bash tests/scorecard.sh`. Commit. If
   `bash tests/switch.sh` is red, run the switch review before the edge.

## In scope this execute

- [ ] Launch route, automatic open, export scrubbing → `canvas/server.py`
- [ ] `open` subcommand and the `"open"` key → `canvas/cli.py`
- [ ] Banner, header, `hashchange`, Markdown subset → `canvas/public/index.html`, `canvas/public/review.js`,
      `canvas/public/style.css`
- [ ] Docs → `USAGE.md` §B30, `INTEGRATION.md`
- [ ] Release 3.5.15 → `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
      `.codex-plugin/plugin.json`, `CHANGELOG.md`, `README.md`

## Out of scope this execute

- `tests/ac/t119_canvas_reentry.sh` and `tests/fixtures/t119/check_reentry_ui.mjs` (frozen).
- The t112–t116 tests and fixtures. When one of them fails, fix the product, or stop and propose the test change in
  the hop report.
- `publish --from-spec` and the spec watcher (t120), `bdd canvas export` scrubbing, prompt hook (D1).
- `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, law shards, `install.sh`, `install-global.sh`.

## Risks

- The t112, t113 and t115 fixtures load `review.js` in a sandbox with no `window.addEventListener`. The `hashchange`
  listener must be guarded, or those fixtures fail. Their DOM has no `#auth-banner`: guard each use of it.
- The t112 fixture checks that `#launch=` is removed before `POST /api/session` on the first load. `authenticate`
  must keep that order.
- Mutants: up to 40 of the added Python and JavaScript lines (picked by id) are mutated and judged by the t119
  oracle. A survivor comes from a line that the oracle never runs, or from behaviour that the spec does not fix. Add
  no line outside the spec; a survivor that is truly equivalent needs a signed row, else a send-back to GENERATE.
- The t116 capture test reads `srv.launch_secret` after start. `mint_launch` must keep that attribute name.

## Round 2 (send-back 2026-12-14)

Round 1 got `T119 90/90`, green t112–t116 suites and `MUTANTS 39/40`; the survivor `32a4fb22` is
`start_new_session=True` → `False` on the `bdd canvas open` launcher, and the oracle did not read the launcher's
session. Round 2 adds one AC5 check: the slow test launcher writes its session id, and it must not be the test
process's session. The goal in step 1 does not change. EXECUTE round 2 builds from a clean tree: it re-applies the
round 1 change (kept as a patch outside the repository), checks it against R1–R6, and runs step 6 again.

## Ask of you

- The default in spec `## Decisions` (`--print` prints JSON). Reject it at this edge if you want a plain URL line.
