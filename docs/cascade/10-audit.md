# 10 Feature Audit — Law Discovery & Selective Validation Series (T142–T153)

## Method

Independent read-only feature audit of branch `docs/law-discovery-series` at `HEAD` `9cd953c` (merge-base with `main`: `a05b9e1cfa47ac905c1eae6edf04fae8252b23d9`, 121 files changed across 12 accepted `05b` slices `T142`–`T153`), combined with a read-only cross-model adversarial review (`codex` / `gpt-6.3-astra`, static inspection at `8d61195`, findings `F01–F21`) and live authoritative scoring via `bash tests/audit.sh` (which runs `DSHARP_CACHE=off bash tests/dsharp_strength.sh` and every cited `test:` command against the real tree).

- **Documents opened.**
  - `docs/cascade/envelope.md`, `docs/cascade/laws/context.md`, `docs/cascade/hop-state.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`.
  - `docs/cascade/selective-validation-spec.md`, `docs/cascade/05b-briefs.md`.
  - All 12 accepted slice specs (`docs/cascade/05b-t142-law-discovery-review.md` through `docs/cascade/05b-t153-selective-acceptance.md`), frozen `.oracle` manifests, execution reviews (`T145`–`T153`), and switch reviews (`T143`, `T144`, `T145`, `T148`, `T149`, `T150`, `T153`).
- **Protected-path diff (`a05b9e1..HEAD`).**
  - `tests/inv/*`: 0 changes.
  - `docs/cascade/laws/*`: 0 changes.
  - `.claude/hooks/seam.py`: 0 changes.
  - `docs/cascade/skill-binding.md`: 0 changes.
  - `tests/lib/affected.py`: 0 changes.
  - `docs/cascade/selective-acceptance.md`: absent in tree and `HEAD` (`T153` shipped **OFF**).
  - `docs/cascade/envelope.md`: +4/-1 inside `## Locked decisions` `<EDIT>` (human-signed `CRITIC_CROSS_MODEL: on`, commit `b8c6270`).
- **Oracle manifest integrity (`shasum -a 256`).**
  - 11/12 match (`T142`, `T143`, `T145`–`T153`).
  - 1 expected historical mismatch (`T144`): `05b-t144-law-discovery-impact.oracle` (`0a9e5c96...`) vs disk `tests/ac/t144_discovery_impact.sh` (`2c800c81...`) from T145's planned fixture seed adjustment in `ddc37f2` (`05b-t145-law-discovery-execution.md:72,77`; T145 switch review R7) — documented in Drift map.

## Inventory

| ID | Spec claim (quote, short) | Evidence (paths, tests, commands) | Primary status | Also-violates | Send back to stage | Notes |
|---|---|---|---|---|---|---|
| D1 | the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6 | path: .claude/hooks/seam.py path: docs/cascade/skill-binding.md path: docs/cascade/laws/context.md path: tests/inv/D1_context_budget.sh test: bash tests/inv/D1_context_budget.sh --grow 400 | IMPLEMENTED | None | None | `docs/cascade/laws/context.md:6-11`; zero diff in `seam.py`, `skill-binding.md`, `tests/inv/*`, and `docs/cascade/laws/*` across `a05b9e1..HEAD`. Scored live by `DSHARP_CACHE=off bash tests/dsharp_strength.sh`. |
| T142 | Require bounded JSON Law discovery review with tracked path:line evidence and active law checks at GENERATE 05b edges. | path: tests/discovery.sh path: tests/lib/discovery.py path: .githooks/pre-commit path: .claude/hooks/stop_guard.py path: tests/lib/autopilot.py test: bash tests/ac/t142_discovery.sh | IMPLEMENTED | None | None | `discovery.py:58-194,762-822`, `.githooks/pre-commit:45-87`, `stop_guard.py:384`, `autopilot.py:244`. Oracle `a19f3d839844` matches. In `regress.md:194`. |
| T143 | Project pending proposals from committed reviews and human-owned append-only discovery-decisions.md bound to finding digests across git, hooks, and CI. | path: tests/lib/discovery.py path: tests/lib/laws.py path: tests/lib/edit_tags.py path: .githooks/pre-commit path: .claude/hooks/hop_guard.py path: .github/workflows/control-line.yml path: commands/barbar.md path: .claude/commands/barbar.md test: bash tests/ac/t143_discovery_decisions.sh | IMPLEMENTED | None | None | `discovery.py:195-427,1399-1482`, `laws.py:39`, `edit_tags.py:21`, `.githooks/pre-commit:90-103`, `hop_guard.py:301,510-524`, `control-line.yml:22-23`, `barbar.md:110` (both copies identical). Oracle `43d881e2cd82` matches. In `regress.md:197`. |
| T144 | Deterministically map planned paths and module dependencies to laws, specs, decisions, regressions, and pending proposals without touching affected.py. | path: tests/lib/discovery.py test: bash tests/ac/t144_discovery_impact.sh | IMPLEMENTED | None | None | `discovery.py:429-760,823-849`; `tests/lib/affected.py` untouched. In `regress.md:200`. Oracle hash mismatch from T145 planned fixture edit `ddc37f2` noted in Drift map. |
| T145 | Reconcile observed EXECUTE 05b diffs against the frozen plan via impact --diff and gate acceptance on a 4-digest execution review. | path: tests/lib/discovery.py path: .githooks/pre-commit path: .claude/hooks/stop_guard.py path: tests/lib/autopilot.py test: bash tests/ac/t145_discovery_execution.sh | IMPLEMENTED | None | None | `discovery.py:851-1398`, `.githooks/pre-commit:69-87`, `stop_guard.py:230-257`, `autopilot.py:370-414`. Oracle `f128b7154932` matches. In `regress.md:203`. |
| T146 | Produce deterministic offline read-only recurring-risk reports (discovery.sh history --min N) from committed git history alone. | path: tests/lib/discovery_history.py path: tests/lib/discovery.py test: bash tests/ac/t146_law_discovery_history.sh | IMPLEMENTED | None | None | `discovery_history.py:30-540`, dispatched from `discovery.py:1484`. Does not read `.cascade/decisions.log`. Oracle `82cd052de4e3` matches. In `regress.md:221`. |
| T147 | Deliver separate read-only nightly discovery job with bounded escaped summaries/metrics (law-discovery-report artifact) and bounded GENERATE 05b handover pointer. | path: tests/lib/discovery_nightly.py path: tests/lib/discovery.py path: .github/workflows/nightly.yml path: tests/handover.sh path: docs/cascade/product-e2e-gre-pipeline.md test: bash tests/ac/t147_law_discovery_nightly.sh | IMPLEMENTED | None | None | `discovery_nightly.py:32-380`, `nightly.yml:103-119` (`law-discovery-report` outside `nightly-*`), `handover.sh:40-42`; `seam.py` untouched. Oracle `343b60b4942b` matches. In `regress.md:224`. |
| T148 | Emit deletion on renames of non-exempt tracked source files into exempt or unchanged send-back gen_arts paths in _changed_entries. | path: tests/lib/discovery.py test: bash tests/ac/t148_discovery_exempt_rename.sh | IMPLEMENTED | None | None | `discovery.py:1070-1086` (`_is_exempt` emits `("D", old_p, "")` on `R*` into exempt or unchanged `gen_arts`). Closes T145 switch review R2. Oracle `e53ab3d0f587` matches. In `regress.md:209`. |
| T149 | Record lock-protected fail-open per-validator and per-enforcement-check timings to bounded gitignored .cascade/telemetry.tsv with median report. | path: tests/telemetry.sh path: tests/lib/telemetry.py path: tests/loop.sh path: tests/enforcement.sh path: .gitignore path: install.sh test: bash tests/ac/t149_validator_runtime_telemetry.sh | IMPLEMENTED | None | None | `telemetry.py:19-191`, `loop.sh:235-244,321-399,482-496`, `enforcement.sh:21-51`, `.gitignore:20-21`, `install.sh:247`. Oracle `86b65d1c5e12` matches. In `regress.md:206`. |
| T150 | Provide read-only dependency-aware selector classifying enforcement checks and REGRESS lines as selected/excluded/unknown without touching affected.py. | path: tests/select.sh path: tests/lib/test_select.py path: tests/lib/select_deps.json test: bash tests/ac/t150_dependency_aware_test_selection.sh | IMPLEMENTED | None | None | `test_select.py:30-468`, `select_deps.json:1-1152`; `affected.py` untouched. Fails closed to `unknown` on unmapped checks. Oracle `74bf6f486d57` matches. In `regress.md:212`. |
| T151 | Save pre-run T150 predictions, compare post-run against T149 telemetry, promote valid observations append-only to git, and gate miss closure on committed HEAD resolutions. | path: tests/shadow.sh path: tests/lib/shadow_val.py path: tests/loop.sh path: tests/regress.sh path: tests/lib/edit_tags.py path: .githooks/pre-commit path: .gitignore path: install.sh test: bash tests/ac/t151_shadow_validation.sh | IMPLEMENTED | None | None | `shadow_val.py:59-695`, `edit_tags.py:21`, `.githooks/pre-commit:106-120`, `loop.sh:264-273,483,497`, `regress.sh:98-154`. Oracle `394052cd7d52` matches. In `regress.md:215`. |
| T152 | Export read-only advisory val_escalate.decide() evaluating all 7 escalation conditions across slice_base without short-circuiting. | path: tests/val_escalate.sh path: tests/lib/val_escalate.py test: bash tests/ac/t152_validation_escalation.sh | IMPLEMENTED | None | None | `val_escalate.py:177-400` (7 independent conditions at `:360-366`, shared monotonic deadline `:299`, per-step exception isolation). Oracle `b09dfd38dc2e` matches. In `regress.md:218`. |
| T153 | Ship selective slice-edge acceptance switched OFF with 0ms OFF fast-path, Layer 0/1/2 + provenance guards, NOT_RUN targeted runs, and 100% full merge/CI/nightly with miss suspension. | path: tests/selective.sh path: tests/lib/selective.py path: tests/loop.sh path: tests/enforcement.sh path: tests/regress.sh path: tests/barbar.sh path: tests/lib/edit_tags.py path: .githooks/pre-commit path: .claude/hooks/stop_guard.py path: .github/workflows/control-line.yml path: .github/workflows/nightly.yml path: .gitignore path: install.sh test: bash tests/ac/t153_selective_acceptance.sh | IMPLEMENTED | None | None | `docs/cascade/selective-acceptance.md` absent in tree & `HEAD` (shipped OFF); F12 `"id"` + `"check"` miss schema fixed in `3f0ac29` (`selective.py:373`); `loop.sh` 0ms OFF fast-path + exact 3-token receipt; merge/CI/nightly 100% full. Oracle `5841c773754f` matches. Carry-out to `regress.md` noted in Punch list. |

## Scoreboard

- **Domain laws (D#):** 1 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (1 total: D1).
- **Slices (T142–T153):** 12 IMPLEMENTED / 0 DRIFTED / 0 VIOLATED / 0 REFINED / 0 MISSING (12 total).
- **Overall:** 13 IMPLEMENTED (13 total). Confirmed live by `bash tests/audit.sh` (`AUDIT 13/13`, `Audit verdict: CLEAN`, exit 0).

## Blocking (must be empty for PRR READY)

None.

- All 12 slices (`T142`–`T153`) and `D1` match their accepted specs, pass their acceptance tests on the live tree, and preserve all Layer 0/1/2 guards.
- `T153` ships **switched OFF** (`docs/cascade/selective-acceptance.md` absent; zero selective narrowing active; `docs/cascade/shadow-evidence.jsonl` absent).

## Refinements awaiting you

None.

## Drift map

- **Housekeeping items on this branch (non-blocking for shipped-OFF merge, track before/at merge):**
  1. **T153 regression carry-out:** `tests/ac/t153_selective_acceptance.sh` is in `docs/cascade/goal.md:19` and not yet in `docs/cascade/regress.md` (11/12 slices `T142`–`T152` are already in `regress.md:194-224`). Run `bash tests/goal.sh carry-out` (or carry on next slice reset) so merge/CI regression shards include `t153`.
  2. **T144 oracle hash mismatch:** `docs/cascade/05b-t144-law-discovery-impact.oracle` (`0a9e5c96...`) differs from `tests/ac/t144_discovery_impact.sh` (`2c800c81...`) due to T145's planned fixture seed adjustment in `ddc37f2` (`05b-t145-law-discovery-execution.md:72,77`; T145 switch review R7). All T144 assertions pass untouched.
- **Pre-activation hardening required BEFORE a human signs `docs/cascade/selective-acceptance.md` (follow-up branch after merge — Codex adversarial audit `F01–F11, F13–F21` + independent Stage 10 audit + T153 switch review `R1–R2`):**
  - **Negative-evidence safety (`F09`, `F11`):** `shadow_val.py:316-356` computes misses only inside `if valid:` (an excluded failure in an otherwise incomplete run can be lost); `shadow_val.py:541` reads `docs/cascade/shadow-evidence.jsonl` from the working tree instead of `HEAD` (`val_escalate.py:153` reads `HEAD`). Note `F12` (`"id"` vs `"check"` in merge misses) is already fixed in `3f0ac29` (`selective.py:373`).
  - **Dependency map & classification completeness (`F01–F05`, `F07`, `F08`, T150 R2–R4):** 5 recent regression tests (`t146`, `t147`, `t150`, `t151`, `t152`) are not yet in `select_deps.json` (currently fail-closed to `unknown`/full); `t145`/`t149` assert on `USAGE.md` and `.gitignore` (not mapped); `test_select.py` `cand.lstrip("./")` strips leading dots on `.claude/...`, silently ignores missing/unparseable files, and marks both rename endpoints mapped when either matches; `isolated-product` infers isolation from level-1 directory names; `select.sh` text parsing should move to versioned JSON; `enforcement.sh` block boundaries vs `t T...` IDs should share one inventory; `install_payload` omits `nightly.yml`, `mutation-types.md`, `skill-binding.md`, `.claude/settings.json`, and `opencode.jsonc`.
  - **Diff/evidence alignment & eligibility (`F06`, `F10`, `F15`):** `shadow_val.py` defaults to `hop_base` while `val_escalate.py` uses `slice_base`; `val_escalate.py` should enforce >=10 distinct representative slices, complete suite coverage, and selected-only hits (not `unknown` hits); telemetry truncates IDs at 200 chars and drops earlier failures within a run.
  - **Provenance, receipt, suspension & ownership (`F13`, `F14`, `F16`, `F21`, T153 R1–R2, `hop_guard.py:301`):** `selective.py:87-109` local provenance only checks `git log -n 1` (verify originating commit for every effective signature); `.githooks/pre-commit:124-132` should fail closed if `selective.py` is missing; `stop_guard.py:507` should re-validate targeted receipt expiry/suspension/fingerprint; multi-slice history should survive signature rotation and be commit-bound; `report-ci-miss` should join actual failed check IDs; `hop_guard.py:301` `codex_patch_deny` should explicitly list `shadow-resolutions.md` and `selective-acceptance.md`.
  - **Discovery hardening (`F17–F20`, T143–T145/T149 switch-review carryovers):** CI `discovery.sh verify` should replay intermediate `review-exec` transitions; critical pending proposals marked `covered` should require a law or signed decision; linked-law verification should distinguish real violations from missing tools; `discovery_history.py` should read reviews at acceptance commits.
  - **Shadow evidence gate (Series Decision 3):** Accumulate >=10 slices of real T151 shadow data (0 committed today) before signing any category activation.
- **Scope creep:** none (`docs/cascade/05b-briefs.md` records an unstarted future brief `opus-5-6-alignment-and-cold-resume` from `41098ce`, prose only).

## Punch list (for follow-up hardening branch — non-blocking for shipped-OFF merge)

1. **Pre-merge housekeeping:** carry `tests/ac/t153_selective_acceptance.sh` into `docs/cascade/regress.md` (`bash tests/goal.sh carry-out` or on next reset) and record acceptance of T144's T145-induced fixture hash delta (`ddc37f2`).
2. **Hardening slice 1 (Shadow & Escalation safety — `F06`, `F09–F11`, `F15`):** preserve excluded failures even on invalid/incomplete runs, read `HEAD` evidence in `shadow_val.py:cmd_report`, unify `hop_base`/`slice_base` diff context, enforce >=10 distinct slice threshold and selected-only hits, and hash long telemetry check IDs.
3. **Hardening slice 2 (Selector completeness & Selective ownership — `F01–F05`, `F07–F08`, `F13–F14`, `F16`, `F21`, T153 R1–R2):** add exact `regress.md` inventory CI guard (`t146/t147/t150/t151/t152/t153`), map `USAGE.md`/`.gitignore`/installer payload edges, fix `.lstrip("./")` and rename coverage, emit versioned JSON + unified enforcement block inventory, harden local provenance/pre-commit/`hop_guard.py:301`/`stop_guard.py` receipt re-validation, and bind multi-slice history across signature rotations.
4. **Hardening slice 3 (Discovery proof & history — `F17–F20`):** CI edge replay for `review-exec`, strict `covered` proof on critical pending proposals, authoritative linked-law verification, and acceptance-commit historical review reads.

## Audit verdict

**CLEAN** — confirmed live by `bash tests/audit.sh` (`AUDIT 13/13`, `Audit verdict: CLEAN`, exit 0; `D1` `D# GREEN`, `T142`–`T153` all `IMPLEMENTED`).

- All 13 items (`D1` and `T142`–`T153`) are `IMPLEMENTED` with verified tree paths and passing acceptance suites.
- `T153` ships **switched OFF**; all hardening items in the Drift map and Punch list are non-blocking for merge and scheduled as the follow-up hardening branch **before** any human signs `docs/cascade/selective-acceptance.md`.

## Exit gate

- [x] Every in-force law (`D1`) and every accepted slice on this branch (`T142`–`T153`) has a row.
- [x] Every status other than `MISSING` has existing `path:` entries and a runnable `test:` command.
- [x] No `IMPLEMENTED` row lacks tree evidence (`tests/audit.sh` verifies every `path:` and `test:` live).
- [x] Blocking list is empty.
- [x] Punch list maps cleanly to pre-merge housekeeping and post-merge pre-activation hardening slices.
- [x] Verdict is explicit (`CLEAN`, confirmed by `bash tests/audit.sh`).
