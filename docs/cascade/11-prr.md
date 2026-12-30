# 11 Production Readiness Review — Law Discovery & Selective Validation Series (T142–T153)

## Verdict

> 🧑 **HUMAN-OWNED DECISION.** Replace the placeholder inside the EDIT block below with `Verdict: READY` or `Verdict: READY WITH WAIVERS` (or `Verdict: NOT READY`) and sign to unlock `bash tests/barbar.sh merge`.

<EDIT>
Verdict: READY WITH WAIVERS
</EDIT>

*Reviewer recommendation (advisory only):* **`READY WITH WAIVERS`** for merging `docs/law-discovery-series` into `main` with `T153` shipped **switched OFF**, subject to Waiver W1 (pre-activation hardening branch Option B before any human signs `docs/cascade/selective-acceptance.md`) and W2 (T144 historical oracle hash delta).

## Audit gate

- **Stage 10 verdict:** `CLEAN` (confirmed live by `bash tests/audit.sh` at `2ada42b`, exit 0).
- **Scoreboard:** `AUDIT 13/13` — `D1` (`D# GREEN`), `T142`–`T153` (12/12 `IMPLEMENTED`), 0 `DRIFTED`, 0 `VIOLATED`, 0 unpromoted `REFINED`, 0 `MISSING`.
- **Blocking items:** None.
- **Carry-out completed:** `tests/ac/t153_selective_acceptance.sh` carried out from `docs/cascade/goal.md` to `docs/cascade/regress.md` via `bash tests/goal.sh carry-out` so all 12 series AC suites (`T142`–`T153`) run in `tests/regress.sh --gate` and CI shards.

## Scorecard

| Artifact / Area | Status | Notes |
|---|---|---|
| Domain laws (`envelope.md`, `docs/cascade/laws/context.md` D1) | Pass | `D1` scored `GREEN` (`DSHARP_CACHE=off`); zero diff in `tests/inv/*`, `docs/cascade/laws/*`, `.claude/hooks/seam.py`, `docs/cascade/skill-binding.md`, and `tests/lib/affected.py`. |
| Series briefs & architecture (`05b-briefs.md`, `selective-validation-spec.md`) | Pass | All 12 slices (`T142`–`T153`) specified, reviewed by cross-model critic (`CRITIC_CROSS_MODEL: on`), built, and accepted. |
| Law Discovery (`T142`–`T148`) | Pass | Design review, append-only human decisions, plan impact, 4-digest execution review, exempt-rename fix, offline history, and read-only nightly job all green (`AUDIT 13/13`). |
| Telemetry, Selector, Shadow & Escalation (`T149`–`T152`) | Pass | Fail-open telemetry (`.cascade/telemetry.tsv`), read-only selector (`select_deps.json`), shadow validation (`shadow.sh`), and 7-condition advisory escalation (`val_escalate.py`) all green. |
| Selective Acceptance (`T153`) | Pass (Shipped OFF) | `docs/cascade/selective-acceptance.md` absent in tree and `HEAD`; `tests/selective.sh verify` returns `n/a selective acceptance (off)`; 0ms OFF fast-path byte-identical to pre-T153; merge/CI/nightly 100% full; F12 miss `"id"` schema fixed in `3f0ac29`. |
| Stage 10 Feature Audit (`docs/cascade/10-audit.md`) | Pass | Independent audit committed (`2ada42b`), `bash tests/audit.sh` -> `AUDIT 13/13`, `CLEAN`. |
| Pre-activation hardening (`Codex F01–F11, F13–F21`, `T153 R1–R2`) | Waiver (W1) | Owner: repo maintainer; Expiry: before any activation commit to `docs/cascade/selective-acceptance.md` (target 2027-01-15); Risk: low while T153 stays OFF. |
| T144 frozen oracle historical hash (`ddc37f2`) | Waiver (W2) | Owner: repo maintainer; Expiry: 2027-01-31; Risk: negligible (planned T145 fixture seed adjustment only; all T144 assertions intact and passing). |
| Hosted-service items (PII deletion, backup restore, 24/7 on-call) | Waiver (W3) | Owner: repo maintainer; Expiry: 2027-06-30; Risk: N/A — BDD is a local developer/CI CLI & hook pack storing no user PII or hosted database. |

## Production bar

- [x] Accepted Stage 10 audit is `CLEAN` (`AUDIT 13/13`, 0 unpromoted refinements).
- [x] All 12 series slices (`T142`–`T153`) and `D1` match accepted specs and pass live tests (`bash tests/audit.sh` + `docs/cascade/regress.md`).
- [x] Performance/budget guard (`D1` context budget `<= +400` bytes, `T149` telemetry bounds, `T152` shared deadline, `T153` 0ms OFF fast-path) verified by automated tests.
- [x] Threat model / ownership guards (`Layer 0` CI, `Layer 1` pre-commit, `Layer 2` hop_guard/stop_guard) intact; pre-activation gaps have explicit owner and waiver W1 while T153 ships OFF.
- [x] PII deletion path: waived (W3 — local CLI/CI pack, zero PII stored).
- [x] Runbooks & abort path documented (`USAGE.md`, `CONTROL-LINE.md`, abort paragraph below).
- [x] Maintainer watch owner named for first 14 days (W3 / First 14 days below).
- [x] Backup restore: waived (W3 — git history is the durable store; no external DB).
- [x] Secrets are not in git; runtime state (`.cascade/telemetry.tsv`, `.cascade/shadow/`, `.cascade/selective-*.jsonl`) is gitignored and `T149` AC1 verifies secret-leak redaction.
- [x] Feature flag turns selective execution off by default (`docs/cascade/selective-acceptance.md` absent -> 0ms OFF fast-path).
- [x] Single source of truth for health: `bash tests/barbar.sh merge` + GitHub Actions `control-line.yml` + `nightly.yml`.

## Drift log

1. **T144 oracle manifest hash delta (Waiver W2):** `docs/cascade/05b-t144-law-discovery-impact.oracle` pins `0a9e5c96...` while `tests/ac/t144_discovery_impact.sh` on disk is `2c800c81...` because T145 commit `ddc37f2` updated lines 239–242 of the fixture seed (`05b-t145-law-discovery-execution.md:72,77`; T145 switch review R7). All T144 assertions are intact and passing.
2. **Pre-activation hardening items (Waiver W1):** Codex read-only adversarial audit (`gpt-6.3-astra`, `F01–F11, F13–F21`), independent Stage 10 audit (`shadow_val.py:541`, `hop_guard.py:301`), and T153 switch review (`R1–R2`) identified concrete false-skip, negative-evidence, provenance, and discovery-replay gaps that MUST be closed in the follow-up hardening branch (Option B) before any human activates a category in `docs/cascade/selective-acceptance.md`. (`F12` is already fixed in `3f0ac29`.)
3. **Carry-out resolved:** `tests/ac/t153_selective_acceptance.sh` was carried out to `docs/cascade/regress.md` in this PRR preparation commit.

## Waivers

| ID | Item | Risk | Owner | Expiry | Trigger to pull the waiver |
|---|---|---|---|---|---|
| W1 | Pre-activation hardening (`F01–F11`, `F13–F21`, `T153 R1–R2`, `shadow_val.py:541`, `hop_guard.py:301`) | Medium if T153 were enabled; **None** while T153 stays shipped OFF (`selective-acceptance.md` absent) | Repo maintainer | 2027-01-15 (or before first activation commit) | Any attempt to create or sign `docs/cascade/selective-acceptance.md` before the Option B hardening branch lands and >=10 shadow slices show 0 misses |
| W2 | T144 oracle hash mismatch (`ddc37f2` T145 fixture seed adjustment) | Negligible — all T144 assertions pass; only manifest hash lags pre-T145 seed | Repo maintainer | 2027-01-31 | Any unexplained failure in `tests/ac/t144_discovery_impact.sh` or drift in T144 coverage |
| W3 | Hosted-service production bar items (PII deletion, DB backup restore, 24/7 pager on-call) | N/A — local developer/CI git pack with no hosted service or user PII | Repo maintainer | 2027-06-30 | Introduction of any hosted service, remote telemetry backend, or persisted PII |

## First 14 days

- **Watch list:**
  - Verify GitHub Actions `control-line.yml` (`eval`, `regress` shards including `t153`) and `nightly.yml` (`discovery` job + `law-discovery-report` artifact) stay green after merge to `main`.
  - Observe `.cascade/telemetry.tsv` (`bash tests/telemetry.sh`) and `.cascade/shadow/` (`bash tests/shadow.sh report`) on real slices during the Option B hardening branch to confirm zero regressions in full-loop runtime or stability.
- **Freeze rules:** Do **not** create or commit `docs/cascade/selective-acceptance.md` until Waiver W1 (Option B hardening slices) is complete and merged.
- **Review date:** 2027-01-13 (14 days post-merge).
- **Abort / rollback path:** Selective acceptance (`T153`) ships switched **OFF** (`docs/cascade/selective-acceptance.md` absent), so zero loop narrowing occurs on merge; if any category is ever activated later, deleting `docs/cascade/selective-acceptance.md` (or removing its `SELECTIVE_ACCEPT:` line) and committing immediately restores 100% full `tests/loop.sh` execution with zero overhead. If any defect in `T142`–`T153` impacts developer workflows or CI after merge to `main`, revert the merge commit on `main` (`git revert -m 1 <merge-sha>`) and re-run `bash install.sh --check` — no database schema or irreversible state migration is introduced, and `.cascade/` runtime telemetry/shadow files are local and gitignored.

## Exit gate

- [ ] Verdict is explicit and human-signed inside the EDIT block above (`READY` or `READY WITH WAIVERS`).
- [x] Every Fail / open item has a concrete follow-up stage or hardening slice (Option B, Punch list in `docs/cascade/10-audit.md`).
- [x] Every Waiver (W1–W3) has an explicit owner, expiry, and pull trigger.
- [x] Abort / rollback path is restated in one paragraph above.
