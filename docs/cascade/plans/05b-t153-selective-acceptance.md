# Plan — 05b t153-selective-acceptance

## Goal

Deliver T153 (`docs/cascade/selective-validation-spec.md#t153`, `docs/cascade/05b-briefs.md:238`) **shipped switched OFF**:
allow `tests/loop.sh` at a slice edge to run only the T150/T152-selected enforcement checks and regression
lines ONLY when a human has separately signed the category in a dedicated commit to
`HEAD:docs/cascade/selective-acceptance.md` (naming category, matching committed `evidence_digest`, and
non-expired `expires`, outside an open hop), `val_escalate.decide()` returns `targeted`, and the category is
not suspended. Without a valid committed signature, `tests/loop.sh` is byte-for-byte identical to pre-T153.
Merge (`tests/barbar.sh`), CI (`.github/workflows/control-line.yml`), and nightly (`.github/workflows/nightly.yml`)
stay 100% full; an excluded enforcement or regression check failing at merge blocks the merge, records T151
miss evidence, and suspends the category automatically across multi-slice queues until a human resolves the
miss (including durable promotion to git) and signs a new activation with the updated `evidence_digest`.

## In scope this execute

- `tests/lib/selective.py` — new selective-acceptance verifier, evaluator (including activation-commit
  provenance check), targeted enforcement/regress builder, multi-slice JSONL selection recorder, merge-miss
  suspender, and read-only CI/nightly miss reporter (`verify`, `evaluate`, `build-enforcement`,
  `selected-regress`, `record-selection`, `check-merge-miss`, `report-ci-miss`).
- `tests/selective.sh` — new executable CLI wrapper invoking `tests/lib/selective.py`.
- `tests/lib/edit_tags.py` — add `selective-acceptance\.md` to `SIGNATURE` so Layer 1 (`.githooks/pre-commit`)
  and Layer 2 (`.claude/hooks/hop_guard.py`) block agent writes to `docs/cascade/selective-acceptance.md`.
- `.githooks/pre-commit` — run `tests/lib/selective.py verify --staged` when `docs/cascade/selective-acceptance.md`,
  `docs/cascade/envelope.md`, or `docs/cascade/hop-state.md` is staged (rejecting malformed or outside-EDIT
  `SELECTIVE_ACCEPT:` lines before human shortcuts).
- `.github/workflows/control-line.yml` — add `bash tests/selective.sh verify --base "${{ github.event.pull_request.base.sha || github.event.before }}"`
  to `eval`, plus read-only `if: failure()` `report-ci-miss` diagnostics on `eval` and `regress` (keeping
  `eval`, `regress`, `regress-join`, and `laws` 100% full).
- `.github/workflows/nightly.yml` — add read-only `if: failure()` `report-ci-miss` diagnostics on `regress`
  and `pack` (zero write tokens, keeping `plan`, `laws`, `join`, `regress`, `discovery`, and `pack` 100% full).
- `.claude/hooks/stop_guard.py` — parse the first three tokens of `.cascade/loop-receipt` (`len(parts) >= 3`)
  so targeted receipts carrying `mode=targeted category=... selection_digest=... signature=...` validate
  cleanly at slice edges while preserving exact 3-token parity when OFF.
- `tests/loop.sh` — fast-path OFF when `HEAD:docs/cascade/selective-acceptance.md` does not exist (zero extra
  processes, byte-identical output and receipt); when present, call `tests/lib/selective.py evaluate`, run
  selected enforcement/regress checks via `BDD_SELECTIVE_EDGE=1` (always running slice acceptance tests,
  affected laws, `oracle.sh`, `mutants.sh`, and T145 `review-exec` in full), skip T151 shadow `predict`/`compare`
  during targeted passes so targeted runs never write invalid `missing-result` observations, print
  selected/excluded counts and estimated saved time, record `mode=targeted` metadata in `.cascade/loop-receipt`,
  and append the slice's exclusions to `.cascade/selective-history.jsonl`.
- `tests/enforcement.sh` — when `BDD_SELECTIVE_EDGE == 1` and `tests/lib/selective.py build-enforcement`
  independently re-verifies committed `HEAD` signature + provenance + T152 `targeted`, run only the selected
  check blocks and print `NOT_RUN  <id>  excluded (selective acceptance)` for excluded checks; otherwise run
  all checks full.
- `tests/regress.sh` — ONLY in work mode (never `--gate`, `--ci`, `--shard`, `--join`) when
  `BDD_SELECTIVE_EDGE == 1` and `tests/lib/selective.py selected-regress` independently re-verifies committed
  `HEAD` signature + provenance + T152 `targeted`, run only selected lines and print `NOT_RUN  excluded  <line>`
  for excluded lines (never counted as passed; preserving T78's `SKIP  gate-only` line verbatim).
- `tests/barbar.sh` — always `unset BDD_SELECTIVE_EDGE` so `run`, `gate` (`merge_gate`: full `regress.sh --gate`
  + `dsharp_strength.sh`), and `merge` (full `run_farm` [`tests/enforcement.sh`] + `merge_gate`) stay 100%
  full; ignore any `mode=targeted` loop receipt as full evidence; on `run_farm` (`tests/enforcement.sh`) OR
  `regress.sh --gate` failure at merge/gate, invoke `tests/lib/selective.py check-merge-miss` across the union
  of `.cascade/selective-history.jsonl` records to record T151 miss evidence and suspend the category
  automatically while refusing the merge.
- `install.sh` and `.gitignore` — ignore local `.cascade/selective-suspensions.jsonl` and `.cascade/selective-history.jsonl`.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/selective.sh` and `./tests/lib/selective.py` to `expected_install`.
- `USAGE.md` — document T153 selective acceptance, shipped-OFF default, human signature format, revocation,
  durable miss promotion/suspension, and Layer 0/1/2 enforcement.
- `docs/cascade/05b-t153-selective-acceptance-execution-review.md` — T145 execution law discovery review
  committed on EXECUTE.

## Out of scope / must not touch

- **Do NOT commit `docs/cascade/selective-acceptance.md` in this repo** — T153 ships switched OFF!
- `.claude/hooks/seam.py`, `docs/cascade/skill-binding.md` (`D1` prompt budget stays untouched at `+369/+400`).
- `tests/lib/affected.py`, `tests/lib/val_escalate.py`, `tests/lib/test_select.py`, `tests/lib/select_deps.json`,
  `tests/lib/shadow_val.py`, `tests/mutants.sh`, `tests/oracle.sh`, `tests/dsharp_strength.sh`, `tests/inv/*`.

## Implementation steps

1. Implement `tests/lib/selective.py` and `tests/selective.sh`:
   - Signature format inside EDIT blocks of `docs/cascade/selective-acceptance.md`:
     `SELECTIVE_ACCEPT: id=<ID> category=<cat> evidence_digest=<64-hex> expires=<YYYY-MM-DD>`
     where `<cat>` is one of `docs-only|tests-only|isolated-product|multi-module`, `<ID>` matches
     `[A-Za-z0-9_.-]+` (unique), `<64-hex>` matches `[0-9a-f]{64}`, and `<YYYY-MM-DD>` is a valid ISO date.
   - Activation provenance rule (enforced BOTH locally in `evaluate` AND in CI `verify --base`):
     every commit adding or modifying `SELECTIVE_ACCEPT:` lines in `docs/cascade/selective-acceptance.md`
     must touch ONLY `docs/cascade/selective-acceptance.md` (or `docs/cascade/shadow-resolutions.md` during
     human miss resolution + re-activation) and must occur while `CURRENT_HOP` at that commit is `NONE`
     (refusing `--no-verify` mixed commits and open-hop agent activations both locally and in CI!).
   - `evaluate`: read strictly from committed `HEAD:docs/cascade/selective-acceptance.md`, verify provenance,
     call `val_escalate.decide(root)` (T152), verify matching category, `today_utc <= expires`,
     `evidence_digest == decision["evidence_digest"]` (non-empty), not suspended in
     `.cascade/selective-suspensions.jsonl`, `decision["decision"] == "targeted"`, and `excluded_count > 0`.
     Compute `est_saved_ms` from `.cascade/telemetry.tsv` median durations for excluded checks (or `unknown`).
     Any error/timeout/unmet condition returns `full`.
   - `build-enforcement` & `selected-regress`: re-verify `evaluate(root)["mode"] == "targeted"` directly from
     committed `HEAD` so no env var, flag, or local file can ever narrow a real run (Rule #4).
   - `record-selection` & `check-merge-miss`: append each targeted slice's exclusions to
     `.cascade/selective-history.jsonl` (never overwriting earlier slices in a multi-slice autopilot queue);
     on merge/gate failure of any enforcement check or regression line excluded by ANY recorded slice for an
     active signed category, append a real T151 miss to `.cascade/shadow/observations.jsonl`, append a
     suspension record to `.cascade/selective-suspensions.jsonl`, and print `SELECTIVE SUSPENDED ...` plus
     the `bash tests/shadow.sh promote` command for durable git persistence.
   - `report-ci-miss`: read-only CI/nightly diagnostic invoked on `if: failure()` to flag excluded failures
     visibly without write tokens or repo edits.
2. Register `selective-acceptance\.md` in `tests/lib/edit_tags.py` `SIGNATURE`, wire staged verify into
   `.githooks/pre-commit`, wire CI verify + `report-ci-miss` into `.github/workflows/control-line.yml` and
   `report-ci-miss` into `.github/workflows/nightly.yml`, and update `.claude/hooks/stop_guard.py:507` to
   unpack `parts[:3]` of `.cascade/loop-receipt`.
3. Wire fast-path selective execution (and targeted shadow-skip so targeted runs never write invalid
   `missing-result` observations) into `tests/loop.sh`, targeted re-verified execution into
   `tests/enforcement.sh` and `tests/regress.sh`, and full-only enforcement + merge-miss suspension (both
   `run_farm` failure in `merge` and `regress.sh --gate` failure in `merge_gate`) into `tests/barbar.sh`.
4. Add `.cascade/selective-suspensions.jsonl` and `.cascade/selective-history.jsonl` to `.gitignore` and
   `install.sh`; update `expected_install` in `tests/ac/t69_gradle_tuning.sh` and document T153 in `USAGE.md`.
5. Verify `t153_selective_acceptance.sh`, `t62`, `t69`, `t78`, `t101`, `t138`, `t139`, `t149`, `t150`, `t151`,
   `t152`, `tests/lint.sh`, `tests/inv/D1_context_budget.sh --grow 400`, `tests/discovery.sh review-exec --head`,
   `tests/switch.sh`, and full `bash tests/loop.sh` (`LOOP n/n`), then STOP at the final human accept edge.
