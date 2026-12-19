# 05b Critique — `t134-scope-drift-gate`

critic: codex/gpt-6.3-astra

Independent spec critic on another model family (`codex exec --sandbox read-only`, codex-cli 0.178.0, 2026-12-19). The builder is claude/claude-opus-5-5. Rows below are the critic's words, verbatim.

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | high | Scope enforcement is worthwhile and conflicts with neither D1 nor a locked decision. However, the brief misdiagnoses a parser defect as scope drift. Both t132 and t133 explicitly list `VERSION`. The watchdog silently discards extensionless filenames, including `VERSION` in t134 itself. A global allow list would conceal this defect. | `docs/cascade/05b-briefs.md:166-169`, `docs/cascade/05b-t132-regress-dup-mutants.md:108`, `docs/cascade/05b-t133-cross-model-critic.md:118`, `tests/lib/watchdog.py:34,129`, `docs/cascade/envelope.md:82-89`, `docs/cascade/laws/context.md:6-11` |
| C2 | high | The brief makes signed `DRIFT_ALLOW` the opt-in and explicitly preserves notice-only behavior without it. The spec introduces a separate `DRIFT_GATE` switch and freezes the opposite behavior in AC1. An installation following the brief gets no enforcement. | `docs/cascade/05b-briefs.md:169-175`, `docs/cascade/05b-t134-scope-drift-gate.md:37-38,146`, `tests/ac/t134_scope_drift_gate.sh:67-69` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | high | The gate trusts the mutable working-tree spec. Removing its scope heading during EXECUTE suppresses all drift, including the spec modification itself. AC9 actually performs this change and requires acceptance. This defeats the claimed GENERATE-only recovery path. | `tests/lib/watchdog.py:117-125,145-148`, `tests/ac/t134_scope_drift_gate.sh:122-125`, `docs/cascade/05b-t134-scope-drift-gate.md:43-44` |
| C4 | high | R3 promises refusal on errors, but the underlying watchdog converts unreadable specs, missing bases, exceptions and failed Git queries into an empty drift list with exit zero. The Stop wrapper also discards subprocess failures. Neither caller can distinguish a clean tree from an unsuccessful check. | `tests/lib/watchdog.py:42-49,119-122,145-158,181`, `tests/lib/affected.py:134-151`, `.claude/hooks/stop_guard.py:154-163`, `docs/cascade/05b-t134-scope-drift-gate.md:95-98` |
| C5 | high | The proposed comparison base can erase earlier out-of-scope changes. `hop_base` selects the latest hop-state commit, even when a signed edit leaves the hop unchanged. The repository already documents this failure and implements an older base for mutation checks. AC7 exercises only a single initial commit. | `tests/lib/affected.py:72-88,95-121`, `tests/lib/watchdog.py:149-154`, `tests/ac/t134_scope_drift_gate.sh:51-52,99-111` |
| C6 | high | The promised manual refusal and autopilot HALT are stronger than the planned behavior. R2 skips repeated active stops, which can still reach autopilot continuation. A human-signed Git edge bypasses `decide` entirely. AC6 checks one fresh stop and never verifies a HALT or its recovery instructions. | `docs/cascade/05b-t134-scope-drift-gate.md:41-42,135-136`, `.claude/hooks/stop_guard.py:589-616`, `.githooks/pre-commit:229-233`, `tests/ac/t134_scope_drift_gate.sh:58-60,94-97` |
| C7 | high | AC5 can pass with a broken signature check. Adding the unsigned allow line also changes the unlisted `envelope.md`. An implementation that improperly allows `lib/b.txt` but refuses only `envelope.md` passes. The assertion must identify the product path that remains blocked. | `tests/ac/t134_scope_drift_gate.sh:45-49,89-92`, `tests/lib/watchdog.py:30-31` |
| C8 | medium | The oracle cannot distinguish an actual Stop refusal from a human-only notice containing the same text. Conversely, AC2, AC2b, AC8 and AC9 accept empty output or unrelated refusals. The fixture ignores loop failures, and no assertion validates the hook's JSON action or successful acceptance. | `.claude/hooks/stop_guard.py:52-65`, `tests/ac/t134_scope_drift_gate.sh:18,54-63,67-76,114-125` |
| C9 | medium | The allow-list tests cover exact and prefix matches but never a wildcard or a mixture of allowed and forbidden paths. A mutant that clears all drift whenever a committed allow list is nonempty survives these assertions. AC7 never exercises autopilot with an allow list either. | `docs/cascade/05b-t134-scope-drift-gate.md:38-40`, `tests/ac/t134_scope_drift_gate.sh:72-76,99-111`, `tests/lib/watchdog.py:134-142` |
| C10 | medium | The diagram, Decision 5 and R2 disagree about notice emission. Decision 5 preserves the DRIFT log, but R2 returns before `drift_note` on refusal. The diagram shows notices only when the gate is off, although allowed drift still reaches the existing notice when the gate is on. R4 also leaves the unconditional notice-only explanation intact. | `docs/cascade/05b-t134-scope-drift-gate.md:41,55-61,89-91,102-106`, `.claude/hooks/stop_guard.py:166-179,589-591`, `USAGE.md:157-158` |
## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | fixed Decision 3 and R2: a backticked bare name that exists at the root (`VERSION`) is a plan path; this fixes the notice too; AC11 |
| C2 | rejected a `DRIFT_ALLOW` line as the switch would let an unsigned removal of it turn the gate off; Decision 1 keeps a separate on-wins `DRIFT_GATE` (the t133 rule) and Decision 2 reads `DRIFT_ALLOW` only when signed |
| C3 | fixed Decision 5: the plan is read from the spec as committed at the EXECUTE open commit (`affected.hop_open`), never the working tree; AC9b (working tree) and AC9c (a commit inside the hop) are refused |
| C4 | fixed Decision 6: `--drift-block` exits 2 with the reason when it cannot judge; the Stop hook runs it with its own subprocess and refuses `could not run`; autopilot refuses on a non-zero exit; AC13 |
| C5 | fixed Decision 5: the diff base is `affected.slice_base` (t130), not `hop_base`; AC12 has a signed hop-state commit inside the hop |
| C6 | fixed Decision 7 and Decision 9: with `stop_hook_active` the hook does not continue autopilot and tells the human (AC6b); a human's own signed edge is not gated by design (I15), stated in Evidence limits |
| C7 | fixed oracle v2: AC5 requires the refusal to name `lib/b.txt` |
| C8 | fixed oracle v2: refusals are read from the agent field (`additionalContext`) of the hook's JSON and passes from every field; the fixture loop must pass |
| C9 | fixed oracle v2: AC2c (`lib/*.txt`), AC2d (`lib/*.md` refused), AC2e (mixed: `lib/c.txt` refused, `lib/b.txt` not named), AC7c (autopilot with a signed allow) |
| C10 | fixed Decision 7, the after diagram and R5: `drift_note` runs first and still logs DRIFT on a refusal (AC1); the USAGE notice row is changed |
