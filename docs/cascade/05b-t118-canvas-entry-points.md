# 05b Spec — `t118-canvas-entry-points` (a user who upgrades BDD can start the canvas)

## Summary

The Stage 11 upgrade check on 2026-12-13 found four defects in the canvas entry points:

1. `bdd upgrade` pulls the pack only. `~/.local/bin/bdd` stays the script that an older `install-global.sh` wrote.
   That script has no `canvas` case. `bdd canvas status` prints the help text and exits 0.
2. USAGE.md §B30 gives `python3 -m canvas <subcommand>` as an entry point. In a user repository it fails with
   `No module named canvas`, because `install.sh` does not ship `canvas/`.
3. A user with only the plugin has no entry point: no `bdd` command and no slash command.
4. In a user repository, `tests/doctor.sh` prints `optional companion absent` while `bdd canvas` works, because it
   looks for `canvas/__main__.py` in the repository only (`tests/doctor.sh:220`).

This slice makes `bdd upgrade` install the new `bdd` script, makes `bdd` find the pack also through the plugin
record, adds the `/canvas` command, and makes doctor say where the companion is. It also makes release 3.5.14.

Brief: `docs/cascade/05b-briefs.md`, `t118-canvas-entry-points` (tag `[bug-fix]`).
Design: `docs/cascade/canvas-spec.md` FR-12 (core BDD works without the canvas) and the CLI contract.

## Domain Laws in Force

- **D1** (`docs/cascade/laws/context.md`): the prompt hook MUST NOT add more than 400 bytes per prompt over release
  3.5.6 (`check: bash tests/inv/D1_context_budget.sh --grow 400`,
  `break: BUDGET_PAD=1024 bash tests/inv/D1_context_budget.sh --grow 400`).
- This slice does not change `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, a law shard, or a human-owned `<EDIT>`
  block. The law stays in force without change.

## Changes from the brief

| # | Brief says | This spec says | Reason |
|---|---|---|---|
| B1 | Doctor looks in `$BDD_PLUGIN_ROOT`, then `bdd pack`, then the repository | Doctor looks in the repository first, then `$BDD_PLUGIN_ROOT`, then `bdd pack`, then the plugin record | `tests/ac/t112_canvas_review.sh:969-973` (a REGRESS line) needs `optional companion present` when the repository has `canvas/`, and `optional companion absent` when it does not. With the brief's order, a machine with a standalone `bdd` gets `available at …` in both t112 fixtures, and t112 fails there. |
| B2 | Line text `available at <pack> (not probed — …)` | `optional companion absent from this repository — available at <pack> (not probed — run bdd canvas probe --host <host> --live)` | The brief's text stays, word for word, as the end of the line. The start keeps t112's absent check true on every machine, and it is correct: the repository has no `canvas/`. |
| B3 | Doctor sources: plugin root, `bdd pack`, repository | Also the `bdd@bdd` `installPath` in `~/.claude/plugins/installed_plugins.json` | A plugin-only user has no `bdd`, and `$BDD_PLUGIN_ROOT` is set only for hook processes (`hooks/run.sh:5`). Without this source, doctor says `absent` to exactly the users of defect 3. |
| B4 | One-time step for upgrades from 3.5.12 or earlier | From 3.5.13 or earlier | t117 released 3.5.13 with the old `bdd` script. That script cannot update itself either. |
| B5 | — | `bdd upgrade` on a pack that is not a git checkout stops with a hint | With B3, `bdd` can use a plugin `installPath`, which is not a git checkout. `git pull` there fails with a git error that does not tell the user what to do. |
| B6 | `/canvas` runs the canvas from the plugin root | `/canvas` finds the pack itself: substituted plugin root, `bdd pack`, plugin record, current directory | The Claude Code plugin reference documents `${CLAUDE_PLUGIN_ROOT}` for hooks, MCP servers and scripts, not for command text. Also, enforcement T38 (`tests/enforcement.sh:1073-1086`) requires a byte-identical `.claude/commands/canvas.md`, and `install.sh:111,125` ships that copy to user repositories, where nothing substitutes the variable. |
| B7 | — | `tests/ac/t117_canvas_state_ignore.sh` AC12 becomes version-robust | AC12 requires `VERSION` 3.5.13 exactly, the first CHANGELOG heading `## 3.5.13`, and README `Current release: **3.5.13**`. Release 3.5.14 fails it. See `## Decisions`. |

## Decisions

- **2026-12-13, default taken (standing preference: take the recommended option and record it):** this GENERATE
  hop changes t117 AC12 to the release check form of t107–t110: `VERSION` is 3.5.13 or later, a `## 3.5.13`
  section names the fix, and README names the current release and `t111–t117 in 3.5.13`. The change is in the
  heredoc of AC12 only. The t118 oracle pins the changed file and runs it. The human can reject this at the
  GENERATE edge; the alternative is to defer release 3.5.14.

## Before vs after

Before:

```mermaid
flowchart TD
  U["user upgrades BDD"] --> G["bdd upgrade: git pull only"]
  G --> O["old bdd script, no canvas case"]
  O --> H["bdd canvas status prints help, exit 0"]
  P["plugin-only user"] --> N["no bdd, no slash command"]
  D["tests/doctor.sh in a user repository"] --> A["looks for canvas/ in the repository only: absent"]
```

After:

```mermaid
flowchart TD
  U["user upgrades BDD"] --> G["bdd upgrade: git pull"]
  G --> I["exec install-global.sh from the updated pack"]
  I --> B["new bdd script: canvas case, pack search order"]
  B --> J["bdd canvas status prints JSON"]
  X["bdd with an unknown subcommand"] --> E["exit 2 with the install-global.sh hint"]
  P["plugin-only user"] --> C["/canvas finds the pack: plugin root, bdd pack, plugin record, current directory"]
  C --> J
  D["tests/doctor.sh in a user repository"] --> L["repository, plugin root, bdd pack, plugin record"]
  L --> V["absent from this repository: available at the pack, not counted"]
```

## Benefits and trade-offs

| Choice | Benefit | Cost or risk |
|---|---|---|
| `bdd upgrade` runs `install-global.sh` from the updated pack | New subcommands arrive with the pack; the user does not have to know about the script | `install-global.sh` also rewrites the user-level `/barbar` `/loop` `/audit` delegators at each upgrade (they are generated, so this is the same result) |
| The plugin record as the last pack source | A plugin-only user and doctor find the canvas with no extra setup | `bdd` reads a Claude Code file whose format can change; the reader accepts a missing or malformed file and goes on |
| `/canvas` resolves the pack in its own block | It works with or without `${CLAUDE_PLUGIN_ROOT}` substitution, in plugin mode and in a standalone repository | The command text is longer than a one-line call |
| Doctor checks the repository first | t112 stays green on every machine; the pack checkout reports its own `canvas/` | Differs from the brief's order (B1) |
| t117 AC12 version-robust | Each later release stops breaking an accepted slice's test | An accepted slice's test changes (B7, `## Decisions`) |

## Requirements

### R1. The `bdd` script (the heredoc in `install-global.sh`)

1. Find the pack in this order:
   1. `$BDD_PACK` when it is set. When it is not a directory, print `bdd: BDD_PACK is not a directory: <path>` on
      stderr and exit 1.
   2. The path in `~/.config/bdd/pack`, when that file exists and the path is a directory.
   3. The `installPath` of the first `bdd@bdd` entry in `~/.claude/plugins/installed_plugins.json` that is a
      directory. A missing file, a malformed file, or no such entry is not an error.
   4. Else print `bdd: pack path missing — re-run install-global.sh or install the bdd plugin` on stderr and exit 1.
2. `bdd`, `bdd help`, `bdd -h` and `bdd --help` print the whole usage block and exit 0. The usage block names
   `bdd canvas`.
3. An unknown subcommand prints exactly
   `bdd: unknown subcommand <name> — if the pack is newer than this script, run: bash <pack>/install-global.sh`
   on stderr, prints nothing on stdout, and exits 2.
4. `bdd upgrade`:
   1. When `<pack>/.git` does not exist, print
      `bdd: the pack at <pack> is not a git checkout — for the plugin, run: claude plugin update bdd@bdd` on stderr
      and exit 1. Do not change any file.
   2. Else run `git -C <pack> pull --ff-only`. When it fails, exit with its status. Do not reinstall.
   3. Else print `pack at <one-line log>`, then `exec env BDD_PACK=<pack> bash <pack>/install-global.sh`. The
      updated script rewrites `~/.local/bin/bdd`. `exec` replaces the running script before the file changes.
5. Keep the case arm `  pack)` (two spaces, then `pack)`) and its output, the resolved pack path. Keep the
   `canvas)` arm: it runs `python3 -m canvas` with the pack on `PYTHONPATH`, and it fails with the pack path in the
   message when the pack has no `canvas/`.
6. Do not change the lines of `install-global.sh` outside the `bdd` heredoc, except where R1 needs it.

### R2. The `/canvas` command

1. Add `commands/canvas.md` and a byte-identical `.claude/commands/canvas.md` (enforcement T38).
2. The front matter has a `description:` line.
3. The body tells the agent to run one fenced `bash` block, with the user's arguments in place of `$ARGUMENTS`,
   once, and to print its output verbatim. The body contains the sentence part
   `never signs, approves or changes hop state`. It names no permission-bypass flag and no signature key
   (`--dangerously-skip-permissions`, `bypassPermissions`, `CASCADE_HUMAN`, `--no-verify`).
4. The block finds the first directory that contains `canvas/__main__.py`, in this order: `${CLAUDE_PLUGIN_ROOT}`
   (when the host substitutes it, or when it is set in the environment), the output of `bdd pack`, the `bdd@bdd`
   `installPath` from `~/.claude/plugins/installed_plugins.json`, the current directory (a pack checkout).
5. It then runs `python3 -B -m canvas $ARGUMENTS` with that directory first on `PYTHONPATH`.
6. When no directory has `canvas/__main__.py`, it prints a message that names `install-global.sh` and
   `claude plugin install bdd@bdd`, and exits non-zero.
7. The block works when `${CLAUDE_PLUGIN_ROOT}` stays as text and the variable is unset (it must not use `set -u`).

### R3. Doctor (`tests/doctor.sh`, the optional canvas section)

1. When the repository has `canvas/__main__.py`: keep the current line
   `optional companion present (not probed — run bdd canvas probe --live)`.
2. Else take the first directory that contains `canvas/__main__.py`, in this order: `$BDD_PLUGIN_ROOT`; the output of
   `bdd pack` when `bdd` is on `PATH`; the first `bdd@bdd` `installPath` in
   `$HOME/.claude/plugins/installed_plugins.json`. Print
   `optional companion absent from this repository — available at <dir> (not probed — run bdd canvas probe --host <host> --live)`.
   `<host>` is literal text.
3. Else keep the current line `optional companion absent (terminal-only BDD unaffected)`.
4. Every canvas line stays a `skipped` line. The `DOCTOR k/n` total and the exit status do not change.

### R4. Docs

1. USAGE.md §B30, the entry point bullet: give the entry point for each install type — standalone
   (`bdd canvas <subcommand>` after `bash <pack>/install-global.sh`), plugin (`/canvas <subcommand>`), and a pack
   checkout (`python3 -m canvas <subcommand>` from the root of the pack checkout). Each line of B30 that names
   `python3 -m canvas` also says `pack checkout`.
2. USAGE.md §B30: the one-time step. A user who upgrades from 3.5.13 or earlier runs
   `bash <pack>/install-global.sh` once, because the old `bdd` script cannot update itself. Also name the new doctor
   line.
3. README.md: name `/canvas` and the one-time `install-global.sh` step.
4. INTEGRATION.md, canvas section: name `bdd canvas` and `/canvas`.

### R5. Release 3.5.14

1. Set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` (the `bdd` plugin) and
   `.codex-plugin/plugin.json` to `3.5.14`.
2. Add `## 3.5.14 — <date>` at the top of `CHANGELOG.md`. The entry names `bdd upgrade`, `/canvas`, the pack search
   order, the unknown-subcommand exit 2, the doctor line, and the t117 AC12 change (B7).
3. README.md: `Current release: **3.5.14**`. In the release list, keep `t110 in 3.5.12` and `t111–t117 in 3.5.13`
   word for word, and add `t118 in 3.5.14`.

## In scope this execute

- R1 in `install-global.sh` (the `bdd` heredoc).
- R2 `commands/canvas.md`, `.claude/commands/canvas.md`.
- R3 `tests/doctor.sh`, the canvas section only.
- R4 `USAGE.md` §B30, `README.md`, `INTEGRATION.md`.
- R5 `VERSION`, the three plugin manifests, `CHANGELOG.md`, `README.md`.

## Definition of done

- `bash tests/ac/t118_canvas_entry_points.sh` prints `T118 n/n` and exits 0.
- `bash tests/ac/t117_canvas_state_ignore.sh` exits 0 with `VERSION` 3.5.14.
- `bash tests/mutants.sh` reports every mutant killed, or each survivor has a signed equivalent row.
- `bash tests/inv/D1_context_budget.sh --grow 400` and `bash tests/ac/codex_compatibility.sh` pass.
- `bash tests/ac/t112_canvas_review.sh` passes (doctor messages, `bdd canvas --help`).
- `bash tests/enforcement.sh` stays green (T38 and the doctor mutants).

## What the user can do when this slice is done

- A standalone user who upgrades from 3.5.13 or earlier runs `bash <pack>/install-global.sh` once. After that,
  `bdd upgrade` keeps the `bdd` script current, and `bdd canvas <subcommand>` works.
- A plugin-only user types `/canvas status` (or `/bdd:canvas status`) in Claude Code.
- Doctor in a user repository says where the canvas is available.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t118_canvas_entry_points.sh`; the manifest also pins and runs `tests/ac/t117_canvas_state_ignore.sh`)

Every check runs in a fixture `HOME`, with a `PATH` from which each directory that holds a real `bdd` is removed.
Git runs without global or system config. The fixture packs are copies of the pack files; the user's own `bdd`,
`~/.config/bdd` and `~/.claude` are not read or written.

- **AC1** `install-global.sh` writes an executable `bdd`. `bdd help`, `bdd` and `bdd --help` exit 0, and the first
  two print a usage that names `bdd canvas`. `bdd t118-nope` exits 2, prints nothing on stdout, and prints the R1.3
  message with the real pack path on stderr.
- **AC2** A user's pack is a git clone of a fixture upstream (commit A: no `canvas/`). The upstream gets commit B:
  `canvas/` and one new subcommand (`t118probe`, inserted before the `  pack)` arm of `install-global.sh`).
  `bdd upgrade` exits 0, the clone is at B, `~/.local/bin/bdd` changed and contains the new subcommand,
  `bdd t118probe` prints `T118-NEW-SUBCOMMAND`, `bdd canvas status` prints JSON, and `~/.config/bdd/pack` still
  names the clone.
- **AC3** `bdd upgrade` with a pack that is not a git checkout exits non-zero, prints `not a git checkout` and
  `claude plugin update bdd@bdd`, and does not rewrite `~/.local/bin/bdd`.
- **AC4** Pack search order: a valid `~/.config/bdd/pack` wins over the plugin record, and `bdd canvas status` then
  fails with that pack's path (no silent switch); `$BDD_PACK` wins over the config; a `$BDD_PACK` that is not a
  directory is an error; a config path that is not a directory falls through to the plugin record; with no config,
  the first `bdd@bdd` `installPath` that is a directory is used and `bdd canvas status` prints JSON; with no source,
  `bdd` exits non-zero with `pack path missing`.
- **AC5** `commands/canvas.md` and `.claude/commands/canvas.md` are byte-identical, have a `description:`, name no
  bypass flag or signature key, pass `$ARGUMENTS`, and say `never signs, approves or changes hop state`. The first
  `bash` block, as the host substitutes it, prints JSON for `status --repo <repo>` in four cases: plugin root
  substituted; not substituted with a plugin record; not substituted with `bdd` and a config; run from a pack
  checkout with nothing else. With no companion anywhere, it exits non-zero and names `install-global.sh`.
- **AC6** Doctor in a repository set up with `install.sh --no-plugin`, with `DOCTOR_FAST=1`: with nothing, the
  absent line; `$BDD_PLUGIN_ROOT` with `canvas/` gives the R3.2 line with that path; `$BDD_PLUGIN_ROOT` without
  `canvas/` is passed over; the pack from `bdd pack` gives the R3.2 line; a plugin record alone gives it; the plugin
  root comes before `bdd pack`; a `bdd pack` without `canvas/` falls through to the plugin record; a repository with
  its own `canvas/` gives `optional companion present`. In every case the `DOCTOR k/n` total is the same as with
  nothing.
- **AC7** USAGE.md §B30 names `bdd canvas`, `/canvas`, `install-global.sh` and `3.5.13 or earlier`, and each B30
  line that names `python3 -m canvas` says `pack checkout`. README.md names `/canvas` and `install-global.sh`.
  INTEGRATION.md names `/canvas` and `bdd canvas`.
- **AC8** `VERSION` is 3.5.14 or later and the three manifests carry it. CHANGELOG has a `## 3.5.14` section that
  names `bdd upgrade`, `/canvas` and `doctor`. README names `Current release: **<VERSION>**`, `t111–t117 in 3.5.13`
  and `t118 in 3.5.14`.
- **AC9** (manifest run line) `bash tests/ac/t117_canvas_state_ignore.sh` passes with release 3.5.14 (B7).

On the tree before the fix (measured at GENERATE, `T118 21/45`), the R1.2 usage, R1.3, R1.4, the new R1.1 sources,
R2, the R3.2 lines, AC7 and AC8 fail (`fails-before-fix: yes` in the oracle manifest). The checks that pass before
the fix are behaviour that the fix must keep: `--help` exits 0, a valid config wins, no source gives
`pack path missing`, the absent and present doctor lines, and the unchanged `DOCTOR` total.

## Out of Scope

- A Codex-specific entry point.
- Prompt-hook changes (D1).
- `bdd canvas open` and browser re-entry (t119); spec-derived graphs (t120).
- Opencode commands (`install.sh:237-240`).
- Lines of `install-global.sh` outside the `bdd` heredoc, and the user-level delegator commands.
