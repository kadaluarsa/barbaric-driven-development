# 05b Spec — `t117-canvas-state-ignore` (canvas local state stays out of git)

## Summary

The canvas companion keeps local state in `.cascade/canvas/`. This state includes secrets: `server.json` contains
`bearer_token` and `launch_secret`, and `bridge.db` contains the text of submitted questions. The pack repository
ignores this directory (`.gitignore:19`). A user repository does not, because `install.sh` adds only named
`.cascade/*` paths to the user's `.gitignore` (`install.sh:247`).

The Stage 11 upgrade check on 2026-12-13 showed the defect. The pack at `a6286cd` was installed into a scratch
repository. The pack was then upgraded to `8cfcb68`, and `bdd canvas serve` started. `git status` showed
`.cascade/canvas/bridge.db`, `server.json`, `server.lock`, `server.log` and `server.pid` as untracked files.
`git add -A && git commit`, which USAGE.md tells the user to run after an upgrade (`USAGE.md:167`), committed all
five files. No hook refused the commit.

This slice makes the canvas ignore its own directory. One helper creates `.cascade/canvas/`. The helper also writes
`.cascade/canvas/.gitignore` with the single line `*` when that file does not exist. Every canvas code path that
creates the directory uses the helper. `install.sh` does not change. The slice also makes release 3.5.13, which is
the first release that names the canvas companion in `CHANGELOG.md`.

Brief: `docs/cascade/05b-briefs.md`, `t117-canvas-state-ignore` (tag `[bug-fix]`).

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`,
  `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not change `.claude/hooks/*`, `.githooks/*`, `install.sh`, `tests/inv/*`, a law shard, or a
  human-owned `<EDIT>` block. The law stays in force without change.

## Before vs after

Before:

```mermaid
flowchart TD
  C["canvas command: status, serve, ask, publish, evidence"] --> M["mkdir .cascade/canvas"]
  M --> F["server.json, bridge.db, server.log"]
  F --> G["git status shows untracked files"]
  G --> A["git add -A commits bearer_token and questions"]
```

After:

```mermaid
flowchart TD
  C["canvas command: status, serve, ask, publish, evidence"] --> H["ensure_state_dir helper"]
  H --> M["mkdir .cascade/canvas"]
  H --> I["write .cascade/canvas/.gitignore with * if missing"]
  M --> F["server.json, bridge.db, server.log"]
  I --> G["git status shows nothing under .cascade/canvas"]
  F --> G
```

## Benefits and trade-offs

| Choice | Benefit | Cost or risk |
|---|---|---|
| The canvas writes its own `.gitignore` | It works in every repository, with any installer version, also when the user never runs `install.sh` again | One more file in the state directory; the pattern `*` also hides that file, so the user does not see it in `git status` |
| Do not change `install.sh` | The core installer stays independent of the optional companion (FR-12); no installer drift in user repositories | A user who deletes `.cascade/canvas/.gitignore` by hand loses the protection until the next canvas call writes it again |
| Do not overwrite an existing `.gitignore` in that directory | A user rule stays as the user wrote it | A user rule that does not ignore the secrets stays wrong; the slice does not correct it |
| One helper for all call sites | One place to read and test; a deleted call site breaks the command, so tests find it | The call sites change in seven modules |

## Requirements

### R1. State-directory helper (`canvas/owner.py`)

1. Add `ensure_state_dir(repo: Path) -> Path` next to `canvas_dir(repo)`.
2. The helper creates `canvas_dir(repo)` with its parent directories. An existing directory is not an error.
3. When `canvas_dir(repo) / ".gitignore"` does not exist, the helper creates it with the content `*\n`.
4. The helper creates the file with `O_CREAT | O_EXCL`. When a second process creates the file first, the helper
   accepts the existing file and does not write it again.
5. When the file exists, the helper does not read, change, or replace it.
6. The helper returns `canvas_dir(repo)`.
7. `canvas_dir(repo)` stays a pure path function. A read-only caller that only builds a path does not create the
   directory.

### R2. Every creator uses the helper

Each code path that creates `.cascade/canvas/` or a directory below it calls `ensure_state_dir(repo)` before it
writes a file. The known call sites are:

| Module | Current code | Change |
|---|---|---|
| `canvas/owner.py` | `launch()` creates `directory` (`owner.py:83-84`); `BridgeOwner.__init__` uses `self.dir` (`owner.py:158`) | Use the helper result as the directory |
| `canvas/server.py` | `launch_server()` (`server.py:91-92`); `CanvasServer.__init__` (`server.py:171-172`) | Use the helper result as the directory |
| `canvas/cli.py` | `cmd_probe()` writes `probe-<host>.json` (`cli.py:114`); `queue_for()` (`cli.py:52`) | Call the helper before the write and before the queue opens |
| `canvas/store.py` | `CanvasStore.lock()` creates `store.lock` (`store.py:210-211`) | Call the helper for the lock directory |
| `canvas/evidence.py` | receipt write (`evidence.py:40`, `evidence.py:67`) | Call the helper before the subdirectory is created |
| `canvas/capture.py` | capture write (`capture.py:116-120`) | Call the helper before the subdirectory is created |
| `canvas/queue.py` | `FeedbackQueue.__init__` creates the database parent (`queue.py:65`) | Callers that open a queue in `.cascade/canvas/` call the helper first; `queue.py` keeps a generic parent `mkdir` |

`store.py:251` creates `docs/cascade/canvas/<stage>-<slice>/`. That directory holds the canonical graph and
feedback documents. They are repository documents and stay visible to git. Do not ignore them.

### R3. Release 3.5.13

1. Set `VERSION`, `.claude-plugin/plugin.json` (`version`), `.claude-plugin/marketplace.json` (the `bdd` plugin
   `version`) and `.codex-plugin/plugin.json` (`version`) to `3.5.13`.
2. Add `## 3.5.13 — <date>` at the top of `CHANGELOG.md`. The entry names the optional canvas companion (t111–t116:
   connected review, evidence, editing, capture and export) and this fix (t117: `.cascade/canvas/.gitignore`).
3. Add one sentence to `USAGE.md` §B30: the canvas writes `.cascade/canvas/.gitignore` (`*`), so its local state and
   secrets stay out of git in every repository.

## In scope this execute

- R1 helper in `canvas/owner.py`.
- R2 call-site changes in `canvas/owner.py`, `canvas/server.py`, `canvas/cli.py`, `canvas/store.py`,
  `canvas/evidence.py`, `canvas/capture.py`.
- R3 version files, `CHANGELOG.md`, `USAGE.md` §B30.

## Definition of done

- `bash tests/ac/t117_canvas_state_ignore.sh` prints `T117` with every check PASS and exits 0.
- `bash tests/mutants.sh` reports every mutant killed, or each survivor has a signed equivalent row.
- `bash tests/inv/D1_context_budget.sh --grow 400` passes.
- `bash tests/ac/codex_compatibility.sh` passes (the plugin version equals `VERSION`).
- The canvas suites `tests/ac/t111_canvas_session_bridge.sh` to `tests/ac/t116_canvas_capture.sh` stay green.

## What the user can do when this slice is done

The user upgrades BDD, starts the canvas, and commits with `git add -A`. The commit contains no canvas secrets and
no canvas local state. The canonical canvas documents under `docs/cascade/canvas/` stay visible and the user can
commit them.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t117_canvas_state_ignore.sh`)

Each check uses a new git repository with no ignore rule for `.cascade/canvas/`. "Clean" means:
`git status --porcelain --untracked-files=all` lists no path under `.cascade/canvas/`, and `git add -A --dry-run`
stages no such path.

- **AC1** `canvas status` creates `.cascade/canvas/` and the repository is clean. `.cascade/canvas/.gitignore`
  contains exactly `*`.
- **AC2** `canvas serve --port 0` (no browser) runs, `server.json` exists, and the repository is clean.
  After `canvas serve-stop` the repository is still clean.
- **AC3** `canvas probe --host claude-code` (not live) leaves the repository clean.
- **AC4** `canvas ask --slice s1 --body <text>` creates the queue and the repository is clean.
- **AC5** `canvas context --stage 05b --slice s1 --output <path outside the repository>` leaves the repository clean.
- **AC6** `canvas publish` with that context writes `docs/cascade/canvas/05b-s1/graph.json`. That file is visible to
  `git status` as untracked. The repository is clean under `.cascade/canvas/`.
- **AC7** `canvas evidence --collect scorecard --stage 05b --slice s1` writes a receipt below
  `.cascade/canvas/evidence/` and the repository is clean.
- **AC8** `canvas export --format json --stage 05b --slice s1 --output <path outside the repository>` leaves the
  repository clean.
- **AC9** A repository has `.cascade/canvas/server.json` from an older canvas and no `.cascade/canvas/.gitignore`.
  Before the next canvas call, `git status` shows `server.json` (the fixture is real). After `canvas status`, the
  file `.cascade/canvas/.gitignore` exists with `*`, and the repository is clean.
- **AC10** A repository has `.cascade/canvas/.gitignore` with user content. After `canvas status` the content is
  byte-for-byte the same.
- **AC11** A repository set up with `install.sh` (the user path) and committed: after `canvas serve`,
  `git add -A --dry-run` stages no path under `.cascade/canvas/`. After `canvas serve-stop`,
  `install.sh --check <repo>` prints `no drift`.
- **AC12** `VERSION` is `3.5.13`. The three plugin manifests carry the same version. The first `## ` heading in
  `CHANGELOG.md` starts with `## 3.5.13`, and that entry contains `canvas` and `.cascade/canvas/.gitignore`.
- **AC13** `USAGE.md` contains `.cascade/canvas/.gitignore`.

On the tree before the fix (measured at GENERATE, `T117 5/17`), AC1, AC2, AC4, the first AC6 check, AC7, AC8, AC9,
the first AC11 check, AC12 and AC13 fail (`fails-before-fix: yes` in the oracle manifest). AC3, AC5, AC10, the
second AC6 check and the AC11 drift check pass before and after the fix. They guard against over-ignoring and
against installer drift.

## Out of Scope

- Changes to `install.sh` or to the `.gitignore` that `install.sh` writes.
- Other untracked files in a user repository.
- Removal of canvas files that a user already committed. The user removes them with `git rm --cached`.
- Entry points, `bdd upgrade`, the plugin command and doctor output (t118).
- `bdd canvas open` and browser re-entry (t119); spec-derived graphs (t120).
- Prompt-hook changes (D1).
