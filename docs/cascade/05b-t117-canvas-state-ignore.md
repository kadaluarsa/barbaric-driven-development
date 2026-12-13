# 05b Spec — `t117-canvas-state-ignore` (canvas local state stays out of git)

## Summary

The canvas companion keeps local state in `.cascade/canvas/`. This state includes secrets: `server.json` contains
`bearer_token` and `launch_secret`, and `bridge.db` contains the text of submitted questions. The pack repository
ignores this directory (`.gitignore:19`). A user repository does not, because `install.sh` adds only named
`.cascade/*` paths to the user's `.gitignore` (`install.sh:247`).

The Stage 11 upgrade check on 2026-12-13 showed the defect. The pack at `a6286cd` was installed into a scratch
repository. The pack was then upgraded to `8cfcb68`, `install-global.sh` was run again (the old `bdd` script has no
`canvas` case, see t118), and `bdd canvas serve` started. `git status` showed `.cascade/canvas/bridge.db`,
`server.json`, `server.lock`, `server.log` and `server.pid` as untracked files. `git add -A && git commit`, which
USAGE.md tells the user to run after an upgrade (`USAGE.md:167`), committed all five files. No hook refused the commit.

This slice makes the canvas ignore its own directory. One helper creates `.cascade/canvas/`. The helper also writes
`.cascade/canvas/.gitignore` with the single line `*` when that file does not exist. Every canvas code path that
creates the directory calls the helper first. `install.sh` does not change. The slice also makes release 3.5.13,
which is the first release that names the canvas companion in `CHANGELOG.md`.

Brief: `docs/cascade/05b-briefs.md`, `t117-canvas-state-ignore` (tag `[bug-fix]`).
Critique: `docs/cascade/05b-t117-canvas-state-ignore-critique.md` (C1–C10, answered under `## Dispositions`).

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`,
  `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not change `.claude/hooks/*`, `.githooks/*`, `install.sh`, `tests/inv/*`, a law shard, or a
  human-owned `<EDIT>` block. The law stays in force without change.

## Human decisions

- **2026-12-13 (C1, asked at GENERATE):** the release check in `tests/ac/t110_lesson_escalation.sh:180-182` reads the
  CHANGELOG section of the *current* `VERSION`, so every release after 3.5.12 fails it. The human decided: t117 changes
  that check to read the `## 3.5.12` section (the same pattern as the t107–t109 checks), and t117 updates `README.md`
  to name 3.5.13. This is the only change to an accepted slice's test in this slice.

## Before vs after

Before:

```mermaid
flowchart TD
  C["canvas creators: status, ask, serve, serve --foreground, publish, export, evidence, probe --live, start or connect, capture"] --> M["mkdir .cascade/canvas without an ignore rule"]
  M --> F["server.json, bridge.db, owner.log, probe and evidence records, captures"]
  F --> G["git status shows untracked files"]
  G --> A["git add -A commits bearer_token and questions"]
```

After:

```mermaid
flowchart TD
  C["canvas creators: status, ask, serve, serve --foreground, publish, export, evidence, probe --live, start or connect, capture"] --> H["ensure_state_dir at each creator entry"]
  H --> M["mkdir .cascade/canvas"]
  H --> I["write .cascade/canvas/.gitignore with * if missing"]
  M --> S["generic writers create subdirectories below the ensured directory"]
  S --> F["server.json, bridge.db, owner.log, probe and evidence records, captures"]
  I --> G["git status shows nothing under .cascade/canvas"]
  F --> G
  R["read-only: probe without --live, context"] --> N["no .cascade/canvas created"]
```

The helper runs at the entry of each creator, before any write. Generic writers (`FeedbackQueue.__init__`,
`evidence._atomic_write_json`, `capture._atomic_write_bytes`) keep their own parent `mkdir`. They only create
subdirectories below a directory that the helper already made, because their callers call the helper first.

## Benefits and trade-offs

| Choice | Benefit | Cost or risk |
|---|---|---|
| The canvas writes its own `.gitignore` | It works in every repository, with any installer version, also when the user never runs `install.sh` again | One more file in the state directory; the pattern `*` also hides that file, so the user does not see it in `git status` |
| Do not change `install.sh` | The core installer stays independent of the optional companion (FR-12); no installer drift in user repositories | A user who deletes `.cascade/canvas/.gitignore` by hand loses the protection until the next canvas call writes it again |
| Do not overwrite an existing `.gitignore` in that directory | A user rule stays as the user wrote it | A user rule that does not ignore the secrets stays wrong; the slice does not correct it |
| The helper at each creator entry, checked one creator per new repository | The oracle runs each creator alone, so a creator that skips the helper fails its own check | A creator that a later slice adds needs its own check; no lint finds a missed creator |
| Pin t110's release check to `## 3.5.12` (human decision) | Releases after 3.5.12 stop failing an unrelated regression line | One accepted slice's test changes; the change is named in the spec and the commit |

## Requirements

### R1. State-directory helper (`canvas/owner.py`)

1. Add `ensure_state_dir(repo: Path) -> Path` next to `canvas_dir(repo)`.
2. The helper creates `canvas_dir(repo)` with its parent directories. An existing directory is not an error.
3. When `canvas_dir(repo) / ".gitignore"` does not exist, the helper creates it with the exact bytes `*\n`.
4. The helper creates the file with `O_CREAT | O_EXCL`. When a second process creates the file first, the helper
   accepts the existing file and does not write it again.
5. When the file exists, the helper does not read, change, or replace it.
6. The helper returns `canvas_dir(repo)`.
7. `canvas_dir(repo)` stays a pure path function. A read-only command (`probe` without `--live`, `context`) does
   not create `.cascade/canvas/`.

### R2. Every creator calls the helper

Each creator calls `ensure_state_dir(repo)` at its entry, before its first write, and uses the returned path as its
directory. The creators are:

| Creator | Current code | Reached by |
|---|---|---|
| `owner.launch()` | `directory = canvas_dir(repo)`; `directory.mkdir(...)` (`canvas/owner.py:83-84`) | `start`, `connect` |
| `BridgeOwner.__init__` | `self.dir = canvas_dir(repo)` then `FeedbackQueue(self.dir / "bridge.db")` and `owner.log` (`canvas/owner.py:158-161`) | the owner process |
| `server.launch_server()` | `directory.mkdir(...)` (`canvas/server.py:91-92`) | `serve`, `start --serve`, `connect --serve` |
| `CanvasServer.__init__` | `self.dir.mkdir(...)` (`canvas/server.py:171-172`) | the server process, `serve --foreground` |
| `cli.queue_for()` | `FeedbackQueue(canvas_dir(repo) / "bridge.db")` (`canvas/cli.py:52`) | `status`, `submit`, `ask` |
| `cli.cmd_probe()` live branch | `path.parent.mkdir(...)` before the probe record (`canvas/cli.py:114`) | `probe --live` |
| `CanvasStore.lock()` | `lock_path.parent.mkdir(...)` for `store.lock` (`canvas/store.py:210-211`) | `publish`, `export`, `import`, every capture write (`canvas/capture.py:250`, `:298`, `:312`, `:351`, `:431` run inside `store.lock()`) |
| `evidence.collect_evidence()` | receipt write `_atomic_write_json(evidence_dir(root) / …)` (`canvas/evidence.py:171`) | `evidence --collect` (it does not take `store.lock()`) |

Do not call the helper inside the generic writers `evidence._atomic_write_json` (`canvas/evidence.py:66`) or
`capture._atomic_write_bytes` (`canvas/capture.py:119`). They take a path and no repository, and
`capture._atomic_write_bytes` also writes `export --output` files outside the repository (`canvas/capture.py:617`).

`canvas/store.py:251` creates `docs/cascade/canvas/<stage>-<slice>/`. That directory holds the canonical graph and
feedback documents. They are repository documents and stay visible to git. Do not ignore them.

### R3. Release 3.5.13

1. Set `VERSION`, `.claude-plugin/plugin.json` (`version`), `.claude-plugin/marketplace.json` (the `bdd` plugin
   `version`) and `.codex-plugin/plugin.json` (`version`) to `3.5.13`.
2. Add `## 3.5.13 — <date>` at the top of `CHANGELOG.md`. The entry names the optional canvas companion (t111–t116:
   connected review, evidence, editing, capture and export) and this fix (t117: `.cascade/canvas/.gitignore`). It
   also names the t110 check change (human decision 2026-12-13).
3. In `README.md:61-62`, change `Current release: **3.5.12**` to `Current release: **3.5.13**` and add
   `t111–t117 in 3.5.13` to the release list. Keep `t110 in 3.5.12`.
4. In `tests/ac/t110_lesson_escalation.sh:180`, change `awk -v h="## $v "` to `awk -v h="## 3.5.12 "` and the
   message on line 181 to name `## 3.5.12`. Do not change any other line of that file (human decision, C1).
5. Add one sentence to `USAGE.md` §B30: the canvas writes `.cascade/canvas/.gitignore` (`*`), so its local state and
   secrets stay out of git in every repository.

## In scope this execute

- R1 helper in `canvas/owner.py`.
- R2 creator changes in `canvas/owner.py`, `canvas/server.py`, `canvas/cli.py`, `canvas/store.py`,
  `canvas/evidence.py`.
- R3 version files, `CHANGELOG.md`, `README.md`, `tests/ac/t110_lesson_escalation.sh` (lines 180–181 only),
  `USAGE.md` §B30.

## Definition of done

- `bash tests/ac/t117_canvas_state_ignore.sh` prints `T117 n/n` and exits 0.
- `bash tests/mutants.sh` reports every mutant killed, or each survivor has a signed equivalent row.
- `bash tests/inv/D1_context_budget.sh --grow 400` passes.
- `bash tests/ac/codex_compatibility.sh` passes (the plugin version equals `VERSION`).
- `bash tests/ac/t110_lesson_escalation.sh` passes with `VERSION` 3.5.13.
- The canvas suites `tests/ac/t111_canvas_session_bridge.sh` to `tests/ac/t116_canvas_capture.sh` stay green.

## What the user can do when this slice is done

The user upgrades BDD, starts the canvas, and commits with `git add -A`. The commit contains no canvas secrets and
no canvas local state. The canonical canvas documents under `docs/cascade/canvas/` stay visible and the user can
commit them.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t117_canvas_state_ignore.sh`; the manifest also runs `bash tests/ac/t110_lesson_escalation.sh`)

Each check runs one creator in a new git repository with no ignore rule for `.cascade/canvas/`. Git runs without
global or system config (`GIT_CONFIG_GLOBAL=/dev/null`, `GIT_CONFIG_SYSTEM=/dev/null`, a temporary
`XDG_CONFIG_HOME`). A fake `claude` on `PATH` exits at once, so no check starts a real host. "Clean" means:
`git status --porcelain --untracked-files=all` lists no path under `.cascade/canvas/`, and `git add -A --dry-run`
stages no such path. Each command that must succeed must exit 0.

- **AC1** `canvas status` exits 0, creates `.cascade/canvas/`, and the repository is clean.
  `.cascade/canvas/.gitignore` is exactly the bytes `*\n`.
- **AC2** `canvas serve --port 0 --no-open` exits 0, `server.json` exists, and the repository is clean.
  `canvas serve-stop` exits 0 and the repository is still clean.
- **AC2b** `canvas serve --foreground` (`CanvasServer.__init__` without `launch_server()`) writes `server.json` and
  the repository is clean.
- **AC3** `canvas probe --host claude-code` (not live) creates no `.cascade/canvas/` (R1.7).
- **AC4** `canvas ask --slice s1 --body <text>` exits 0, creates `bridge.db`, and the repository is clean.
- **AC5** `canvas context --stage 05b --slice s1 --output <path outside the repository>` exits 0, writes the output
  file, and creates no `.cascade/canvas/` (R1.7).
- **AC6** `canvas context` + `canvas publish` exit 0 in a new repository. The repository is clean under
  `.cascade/canvas/`, and `docs/cascade/canvas/05b-s1/graph.json` is visible to git (no over-ignore).
- **AC7** `canvas evidence --collect scorecard --stage 05b --slice s1`, as the first canvas command in a new
  repository, exits 0, writes a receipt below `.cascade/canvas/evidence/`, and the repository is clean.
- **AC8** After `context` + `publish`, `.cascade/canvas/` is removed. `canvas export --format json` then exits 0,
  writes its bundle outside the repository, and the repository is clean.
- **AC9** A repository has `.cascade/canvas/server.json` from an older canvas and no `.cascade/canvas/.gitignore`.
  Git shows `server.json` before the call (the fixture is real). After `canvas status` (exit 0), the ignore file is
  exactly `*\n` and the repository is clean.
- **AC10** A repository has `.cascade/canvas/.gitignore` with user content. `canvas status` exits 0, and the content
  is byte-for-byte the same.
- **AC11** A repository set up with `install.sh` (the user path) and committed: `canvas serve` exits 0 and
  `git add -A --dry-run` stages no path under `.cascade/canvas/`. After `canvas serve-stop`,
  `install.sh --check <repo>` prints `no drift`.
- **AC14a** `BridgeOwner(repo, "claude-code")` constructs in a new repository, and the repository is clean.
- **AC14b** `owner.launch(repo, "claude-code", "start", None, timeout=15)` returns a dict (the fake host fails), and
  the repository is clean.
- **AC14c** `cli.main(["probe", "--host", "claude-code", "--live", …])` with a fake host adapter exits 0, writes
  `.cascade/canvas/probe-claude-code.json`, and the repository is clean.
- **AC14d** After `context` + `publish`, `.cascade/canvas/` is removed. `capture.create_capture(…,
  browser_connected=False)` writes its record below `.cascade/canvas/captures/`, and the repository is clean.
- **AC12** `VERSION` is `3.5.13`. The three plugin manifests carry the same version. The first `## ` heading in
  `CHANGELOG.md` starts with `## 3.5.13 `, and that entry contains `canvas` and `.cascade/canvas/.gitignore`.
  `README.md` contains `Current release: **3.5.13**` and `3.5.12`. `tests/ac/t110_lesson_escalation.sh` reads the
  `## 3.5.12 ` section and no longer reads `## $v `.
- **AC13** `USAGE.md` contains `.cascade/canvas/.gitignore`.

On the tree before the fix (measured at GENERATE, `T117 22/39`), every "clean" check of a creator, the AC1 and AC9
ignore-file checks, AC12 and AC13 fail (`fails-before-fix: yes` in the oracle manifest). The exit-code checks, AC3,
AC5, AC10, the AC6 canonical-graph check and the AC11 drift check pass before and after the fix. AC3 and AC5 check
R1.7. AC6 and AC10 check that the fix does not over-ignore. AC11 checks that the fix needs no installer change.

### Round 2 (send-back 2026-12-13, signed in the permission dialog)

EXECUTE round 1 reached `T117 39/39` and `MUTANTS 15/16`. Every mutant of the product lines was killed. The survivor
`10c2e934` flips `||` to `&&` on `tests/ac/t110_lesson_escalation.sh:181`, the message line that R3.4 changes. The
mutant is not equivalent: with `&&`, t110 AC5 fails for every release. The round 1 oracle did not see it, because AC12
reads the text of the t110 file but does not run t110.

- **AC15** The oracle manifest has the run line `bash tests/ac/t110_lesson_escalation.sh`. The mutation run executes it
  for each mutant, so a mutant of the R3.4 lines fails t110. t110 passes before the fix (it reads `## 3.5.12` when
  `VERSION` is 3.5.12) and after the fix. The oracle as a whole still fails before the fix (`T117 22/39`).
- The R1–R3 requirements and the AC1–AC14 checks do not change.

## Out of Scope

- Changes to `install.sh` or to the `.gitignore` that `install.sh` writes.
- Other untracked files in a user repository.
- Removal of canvas files that a user already committed. The user removes them with `git rm --cached`.
- A lint that finds a creator added by a later slice.
- Entry points, `bdd upgrade`, the plugin command and doctor output (t118).
- `bdd canvas open` and browser re-entry (t119); spec-derived graphs (t120).
- Prompt-hook changes (D1).
