# 05b Plan — `t118-canvas-entry-points`

Spec: [../05b-t118-canvas-entry-points.md](../05b-t118-canvas-entry-points.md)

## Goal

EXECUTE makes the canvas reachable after an upgrade: `bdd upgrade` installs the new `bdd` script, `bdd` finds the pack
also through the plugin record, `/canvas` works for plugin users, and doctor says where the companion is. It makes
release 3.5.14. The frozen oracle `tests/ac/t118_canvas_entry_points.sh` and the pinned t117 test pass, and every
mutant of the added lines is killed.

## Implementation steps (EXECUTE hop only)

1. Run `bash tests/goal.sh reset`. Write `docs/cascade/goal.md` with these validators:
   `bash tests/ac/t118_canvas_entry_points.sh`, `bash tests/ac/t117_canvas_state_ignore.sh`, `bash tests/mutants.sh`,
   `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/ac/codex_compatibility.sh`,
   `bash tests/ac/t112_canvas_review.sh`, `bash tests/enforcement.sh # standing`.
2. `install-global.sh`, the `bdd` heredoc (spec R1):
   - a `pack_dir` step before the `case`: `$BDD_PACK` (error when not a directory), then `~/.config/bdd/pack` when it
     names a directory (a path inside `$HOME/.claude/plugins/cache/` yields to the record), then the first `bdd@bdd`
     `installPath` that is a directory (a `python3` reader that prints nothing on any error), else the
     `pack path missing` error;
   - `help|-h|--help)` prints the whole usage block (`sed` from line 2 to the last `#` line); add a `bdd canvas` line
     to the usage;
   - `*)` prints the R1.3 message on stderr and exits 2;
   - `upgrade)`: the `.git` check, `git pull --ff-only`, then `exec env -u BDD_PACK bash "$PACK/install-global.sh"`;
   - `sign)    here; bash tests/sign.sh "${@:2}" ;;` and its usage line.
   Keep the `  pack)` and `canvas)` arms.
3. `commands/canvas.md` and `cp` to `.claude/commands/canvas.md` (spec R2). Front matter: `description:` and
   `disable-model-invocation: true`. The block:
   ```bash
   case "$ARGUMENTS" in approve|approve\ *) echo "canvas: approve is not available through /canvas — answer the request in the canvas browser view, or run bdd canvas approve in your own terminal" >&2; exit 2 ;; esac
   P=""
   for c in "${CLAUDE_PLUGIN_ROOT}" "$(bdd pack 2>/dev/null)" "$(python3 -c '<bdd@bdd installPath reader>' 2>/dev/null)" "$PWD"; do
     if [ -n "$c" ] && [ -f "$c/canvas/__main__.py" ]; then P="$c"; break; fi
   done
   if [ -z "$P" ]; then echo "canvas: companion not found — standalone: bash <pack>/install-global.sh; plugin: claude plugin install bdd@bdd" >&2; exit 1; fi
   PYTHONPATH="$P${PYTHONPATH:+:$PYTHONPATH}" python3 -B -m canvas $ARGUMENTS
   ```
4. `tests/doctor.sh`, the canvas section (spec R3): repository first; then a loop over `${BDD_PLUGIN_ROOT:-}`,
   `bdd pack` (only when `command -v bdd`), and the plugin-record reader; the R3.2 line (with the `/canvas probe`
   alternative) for the first hit. Each
   condition is its own line, so the oracle's isolated cases (AC6) kill a deleted or flipped condition.
5. Docs (spec R4) and release 3.5.14 (spec R5).
6. Run the goal validators. Run `bash tests/loop.sh` until `LOOP n/n`. Print `bash tests/scorecard.sh`. Commit. If
   `bash tests/switch.sh` is red, run the switch review before the edge.

## In scope this execute

- [ ] `bdd` script → `install-global.sh` (heredoc only)
- [ ] `/canvas` → `commands/canvas.md`, `.claude/commands/canvas.md`
- [ ] Doctor canvas section → `tests/doctor.sh`
- [ ] Docs → `USAGE.md` §B30, `README.md`, `INTEGRATION.md`
- [ ] Release 3.5.14 → `VERSION`, three plugin manifests, `CHANGELOG.md`, `README.md`

## Out of scope this execute

- `tests/ac/t117_canvas_state_ignore.sh` and `tests/ac/t118_canvas_entry_points.sh` (frozen; GENERATE changed t117
  AC12, spec B7).
- Codex entry point, opencode commands, prompt hook (D1), `bdd canvas open` (t119), spec-derived graphs (t120).
- `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, law shards.

## Definition of done

- `bash tests/ac/t118_canvas_entry_points.sh` and `bash tests/ac/t117_canvas_state_ignore.sh` exit 0.
- `bash tests/mutants.sh` exits 0.
- `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/ac/codex_compatibility.sh` and
  `bash tests/ac/t112_canvas_review.sh` exit 0.
- `bash tests/enforcement.sh` exits 0.
- `bash tests/loop.sh` prints `LOOP n/n`.

## Risks / UNKNOWNs that still block

- None block. Risk: the `bdd` heredoc and the `/canvas` block are prose to `tests/mutants.sh` (heredoc body, `.md`),
  so they get no mutants. The oracle tests their behaviour directly (AC1–AC5); mutants judge `tests/doctor.sh`.
- Risk: `tests/enforcement.sh` has doctor mutant runs (`DOCTOR_MUTANT`) and T38. Step 6 runs it; a failure is a
  product compatibility task in this slice.
- Risk: `${CLAUDE_PLUGIN_ROOT}` substitution in command text is not documented. R2.4 does not depend on it.

## Ask of you

None open. B7 was asked at GENERATE (critique C7): human decision 2026-12-13, "Make it version-robust".

## Invariants this hop

- PRESERVE run: no (no compaction in this hop)
- /goal set to: the Definition of done above (written at EXECUTE by `bash tests/goal.sh reset`)
- /model /effort: claude-opus-5-5 / medium (seam recommendation)
- /plan: skipped — the brief locks the design; the spec records each change from it
- INVARIANTS I1–I18: held
- reads: manifest for 05b — brief, envelope, hop state, law shard `context.md`, `install-global.sh`, `tests/doctor.sh`,
  `hooks/run.sh`, `install.sh` (commands shipping), enforcement T38, t112 AC7, plugin reference
  (`CLAUDE_PLUGIN_ROOT` scope)
