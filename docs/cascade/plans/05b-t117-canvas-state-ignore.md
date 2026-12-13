# 05b Plan — `t117-canvas-state-ignore`

Spec: [../05b-t117-canvas-state-ignore.md](../05b-t117-canvas-state-ignore.md)

## Goal

EXECUTE makes every canvas creator call one helper that writes `.cascade/canvas/.gitignore` (`*`), so that no canvas
command leaves local state or secrets visible to git in a user repository. EXECUTE also makes release 3.5.13 and pins
the t110 release check to `## 3.5.12` (human decision 2026-12-13). The frozen oracle
`tests/ac/t117_canvas_state_ignore.sh` passes, and every mutant of the added lines is killed.

## Implementation steps (EXECUTE hop only)

1. Run `bash tests/goal.sh reset`. Write `docs/cascade/goal.md` with these validators:
   `bash tests/ac/t117_canvas_state_ignore.sh`, `bash tests/mutants.sh`,
   `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/ac/codex_compatibility.sh`,
   `bash tests/ac/t110_lesson_escalation.sh`.
2. In `canvas/owner.py`, add `ensure_state_dir(repo)` (spec R1). Create the directory with
   `mkdir(parents=True, exist_ok=True)`. Create `.gitignore` with `os.open(..., O_WRONLY | O_CREAT | O_EXCL, 0o644)`,
   write `*\n`, and return on `FileExistsError` without a write.
3. Change each creator in spec R2. Assign the helper result to the variable that the creator then uses, for example
   `directory = ensure_state_dir(repo)` in `launch()` and `self.dir = owner_mod.ensure_state_dir(self.repo)` in
   `CanvasServer.__init__`. A deleted assignment then raises `NameError` or `AttributeError`, and the creator's own
   oracle check fails:
   - `owner.py` `launch()` and `BridgeOwner.__init__`;
   - `server.py` `launch_server()` and `CanvasServer.__init__`;
   - `cli.py` `queue_for()` and the live branch of `cmd_probe()`;
   - `store.py` `CanvasStore.lock()` (the `store.lock` parent only; not `store.py:251`);
   - `evidence.py` `collect_evidence()`, before the receipt write at `evidence.py:171`.
   `store.py` and `evidence.py` may import `owner.py`: `owner.py` imports `bridge`, `queue` and `adapters`, none of
   which import `store` or `evidence`, so there is no cycle. Do not change the generic writers (spec R2).
4. Release 3.5.13 (spec R3): `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`,
   `.codex-plugin/plugin.json`; `CHANGELOG.md` entry `## 3.5.13 — <date>`; `README.md:61-62`;
   `tests/ac/t110_lesson_escalation.sh:180-181` (the `## 3.5.12` pin and its message, nothing else); one sentence in
   `USAGE.md` §B30.
5. Run the oracle and the gates: `bash tests/ac/t117_canvas_state_ignore.sh`, `bash tests/mutants.sh`,
   `bash tests/inv/D1_context_budget.sh --grow 400`, `bash tests/ac/codex_compatibility.sh`,
   `bash tests/ac/t110_lesson_escalation.sh`, and the canvas suites `tests/ac/t111_canvas_session_bridge.sh` to
   `tests/ac/t116_canvas_capture.sh`.
6. Run `bash tests/loop.sh` until `LOOP n/n`. Print `bash tests/scorecard.sh`. Commit. If `bash tests/switch.sh` is
   red, run the switch review before the edge.

## In scope this execute

- [ ] `ensure_state_dir` helper → `canvas/owner.py`
- [ ] Creator changes → `canvas/owner.py`, `canvas/server.py`, `canvas/cli.py`, `canvas/store.py`,
      `canvas/evidence.py`
- [ ] Release 3.5.13 → `VERSION`, three plugin manifests, `CHANGELOG.md`, `README.md`
- [ ] t110 release-check pin → `tests/ac/t110_lesson_escalation.sh:180-181` (human decision 2026-12-13)
- [ ] Docs → `USAGE.md` §B30 sentence

## Out of scope this execute

- `install.sh` and the `.gitignore` it writes.
- `canvas/capture.py` and `canvas/queue.py` (their writes are covered by `CanvasStore.lock()` and by the callers of
  `FeedbackQueue`).
- New canvas commands, entry points or doctor output (t118), `bdd canvas open` (t119), spec-derived graphs (t120).
- A cleanup command for files that a user already committed; a lint for future creators.
- `.claude/hooks/*`, `.githooks/*`, `tests/inv/*`, law shards; any other line of an accepted slice's test.

## Definition of done

- `bash tests/ac/t117_canvas_state_ignore.sh` exits 0 with every check PASS.
- `bash tests/mutants.sh` exits 0.
- `bash tests/inv/D1_context_budget.sh --grow 400` exits 0.
- `bash tests/ac/codex_compatibility.sh` and `bash tests/ac/t110_lesson_escalation.sh` exit 0.
- `bash tests/loop.sh` prints `LOOP n/n`.

## Risks / UNKNOWNs that still block

- None block. Risk: an earlier canvas suite lists the files in `.cascade/canvas/` exactly. The new `.gitignore` can
  then break that suite. Step 5 runs the suites; a failure there is a product compatibility task inside this slice,
  not an oracle change (`tests/ac/t111`–`t116` are frozen).
- Risk: `launch()` and `BridgeOwner.__init__` both run when `start` runs, and so do `launch_server()` and
  `CanvasServer.__init__` for `serve`. A bare helper call (with no assigned result) in one of them can give a
  surviving delete mutant. Step 3 assigns the result; the oracle also runs `BridgeOwner.__init__` (AC14a) and
  `CanvasServer.__init__` (AC2b) alone.

## Ask of you

None open. C1 was answered at GENERATE (human decision 2026-12-13: pin t110 to `## 3.5.12`).

## Round 2 (send-back 2026-12-13)

Round 1 got `T117 39/39` and `MUTANTS 15/16`; the survivor `10c2e934` is on `tests/ac/t110_lesson_escalation.sh:181`
and the oracle did not run t110. Round 2 adds `run: bash tests/ac/t110_lesson_escalation.sh` to the manifest (spec
AC15). The goal in step 1 already runs that command. EXECUTE round 2 builds from a clean tree: it re-applies the
round 1 change (kept in `git stash`, "t117 EXECUTE round 1"), checks it against R1–R3, and runs steps 5–6 again.

## Invariants this hop

- PRESERVE run: no (no compaction in this hop)
- /goal set to: the Definition of done above (written at EXECUTE by `bash tests/goal.sh reset`)
- /model /effort: claude-opus-5-5 / medium (seam recommendation)
- /plan: skipped — the slice is small and the brief locks the design
- INVARIANTS I1–I18: held
- reads: manifest for 05b — loaded as written (brief, envelope, hop state, law shard `context.md`, `canvas-spec.md`
  security sections, the canvas modules named in R2), plus `tests/ac/t110_lesson_escalation.sh` for C1
