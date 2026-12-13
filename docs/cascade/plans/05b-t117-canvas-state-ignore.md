# 05b Plan — `t117-canvas-state-ignore`

Spec: [../05b-t117-canvas-state-ignore.md](../05b-t117-canvas-state-ignore.md)

## Goal

EXECUTE makes the canvas write `.cascade/canvas/.gitignore` (`*`) through one helper, so that no canvas command
leaves local state or secrets visible to git in a user repository. EXECUTE also makes release 3.5.13. The frozen
oracle `tests/ac/t117_canvas_state_ignore.sh` passes, and every mutant of the added lines is killed.

## Implementation steps (EXECUTE hop only)

1. Run `bash tests/goal.sh reset`. Write `docs/cascade/goal.md` with these validators:
   `bash tests/ac/t117_canvas_state_ignore.sh`, `bash tests/mutants.sh`,
   `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/ac/codex_compatibility.sh`.
2. In `canvas/owner.py`, add `ensure_state_dir(repo)` (spec R1). Create the directory with
   `mkdir(parents=True, exist_ok=True)`. Create `.gitignore` with `os.open(..., O_WRONLY | O_CREAT | O_EXCL, 0o644)`,
   write `*\n`, and return on `FileExistsError` without a write.
3. Replace each creator in spec R2 with the helper. Use the return value of the helper as the directory variable,
   so that a deleted call makes the command fail (this keeps mutants killable):
   - `owner.py` `launch()` and `BridgeOwner.__init__`;
   - `server.py` `launch_server()` and `CanvasServer.__init__`;
   - `cli.py` `cmd_probe()` (before the probe file write) and `queue_for()`;
   - `store.py` `CanvasStore.lock()` (the `store.lock` parent only; not `store.py:251`);
   - `evidence.py` receipt directory; `capture.py` capture directory.
   Check for an import cycle: `store.py` and `queue.py` must not import `owner.py` if `owner.py` imports them. If a
   cycle occurs, move the helper and `canvas_dir` into a new module `canvas/state.py` that imports no canvas module,
   and keep `owner.canvas_dir` as an alias.
4. Release 3.5.13: `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
   `.codex-plugin/plugin.json`; `CHANGELOG.md` entry `## 3.5.13 — <date>` (canvas t111–t116 summary and the t117
   fix); one sentence in `USAGE.md` §B30.
5. Run the oracle and the gates: `bash tests/ac/t117_canvas_state_ignore.sh`, `bash tests/mutants.sh`,
   `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/ac/codex_compatibility.sh`, and the canvas suites
   `tests/ac/t111_canvas_session_bridge.sh` to `tests/ac/t116_canvas_capture.sh`.
6. Run `bash tests/loop.sh` until `LOOP n/n`. Print `bash tests/scorecard.sh`. Commit. If `bash tests/switch.sh` is
   red, run the switch review before the edge.

## In scope this execute

- [ ] `ensure_state_dir` helper → `canvas/owner.py` (or `canvas/state.py` on an import cycle)
- [ ] Call-site changes → `canvas/owner.py`, `canvas/server.py`, `canvas/cli.py`, `canvas/store.py`,
      `canvas/evidence.py`, `canvas/capture.py`
- [ ] Release 3.5.13 → `VERSION`, three plugin manifests, `CHANGELOG.md`
- [ ] Docs → `USAGE.md` §B30 sentence

## Out of scope this execute

- `install.sh` and the `.gitignore` it writes.
- New canvas commands, entry points or doctor output (t118), `bdd canvas open` (t119), spec-derived graphs (t120).
- A cleanup command for files that a user already committed.
- `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, law shards.

## Definition of done

- `bash tests/ac/t117_canvas_state_ignore.sh` exits 0 with every check PASS.
- `bash tests/mutants.sh` exits 0.
- `bash tests/inv/D1_context_budget.sh --grow 400` exits 0.
- `bash tests/ac/codex_compatibility.sh` exits 0.
- `bash tests/loop.sh` prints `LOOP n/n`.

## Risks / UNKNOWNs that still block

- None block. Risk: an earlier canvas suite lists the files in `.cascade/canvas/` exactly. The new `.gitignore` can
  then break that suite. Step 5 runs the suites; a failure there is a product compatibility task inside this slice,
  not an oracle change (`tests/ac/t111`–`t116` are frozen).
- Risk: two call sites create the same directory in one command (`launch_server()` and `CanvasServer.__init__`).
  A mutant that deletes one of them can survive. Step 3 uses the helper result as the directory variable, so the
  deleted line raises an error.

## Ask of you

None. The brief locks the design (no `install.sh` change, no overwrite of an existing `.gitignore`).

## Invariants this hop

- PRESERVE run: no (no compaction in this hop)
- /goal set to: the Definition of done above (written at EXECUTE by `bash tests/goal.sh reset`)
- /model /effort: claude-opus-5-5 / medium (seam recommendation)
- /plan: skipped — the slice is small and the brief locks the design
- INVARIANTS I1–I18: held
- reads: manifest for 05b — loaded as written (brief, envelope, hop state, law shard `context.md`, `canvas-spec.md`
  security sections, the canvas modules named in R2)
