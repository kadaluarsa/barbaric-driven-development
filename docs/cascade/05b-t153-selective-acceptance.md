# Spec — 05b t153-selective-acceptance

## Before vs after

### Before

```mermaid
flowchart LR
  D["T152 val_escalate.decide()\n(advisory only)"] -. "advisory" .-> F["tests/loop.sh\n(always runs all 76 enforcement\nchecks + all REGRESS lines)"]
  M["tests/barbar.sh merge\nCI control-line.yml\nNightly nightly.yml"] --> FULL["Always full"]
```

### After

```mermaid
flowchart LR
  OFF["No committed human signature\n(DEFAULT — SHIPPED OFF)"] --> IDENT["tests/loop.sh byte-identical\nto pre-T153 (0ms fast-path)"]
  SIG["Dedicated human commit to HEAD:\ndocs/cascade/selective-acceptance.md\n(category + evidence_digest + expires;\nCURRENT_HOP: NONE; Layer 0/1/2 agent-proof)"] --> EVAL["tests/lib/selective.py evaluate\n(checks provenance + calls T152 decide())"]
  EVAL -->|"forged / unverified commit / expired /\nstale / suspended / escalation=full"| FULL1["tests/loop.sh runs FULL"]
  EVAL -->|"valid + targeted + not suspended"| TARG["tests/loop.sh targeted slice edge\n(selected enforcement & regress;\nexcluded print NOT_RUN; shadow compare\nskipped on targeted; acceptance, laws,\noracle, mutants, review-exec ALWAYS full;\nreceipt mode=targeted; appends\n.cascade/selective-history.jsonl)"]
  MERGE["tests/barbar.sh merge / gate\n(ALWAYS FULL; ignores targeted receipt;\nunsets BDD_SELECTIVE_EDGE)"] -->|"excluded check fails\n(union across selective-history.jsonl)"| SUSP["Refuses merge + writes T151 miss &\n.cascade/selective-suspensions.jsonl +\nprints shadow.sh promote for git durability"]
  CIN["CI control-line.yml &\nNightly nightly.yml\n(ALWAYS FULL, read-only)"] -->|"failure on signed category"| CFLAG["Blocks PR/job + prints\nSELECTIVE MISS DETECTED\n(read-only; no write tokens)"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Cuts slice-edge loop runtime on isolated, well-evidenced changes by running only T150/T152-selected enforcement checks and regression lines while keeping slice acceptance tests, affected laws, frozen oracle, mutation gate, and T145 execution review 100% full. | Adds one shipped CLI (`tests/selective.sh`, `tests/lib/selective.py`) and requires a human to separately sign and maintain `docs/cascade/selective-acceptance.md` per category with an expiry date and current `evidence_digest`. |
| Ships **switched OFF** by default (`docs/cascade/selective-acceptance.md` absent), with a zero-overhead fast path so `tests/loop.sh` is byte-for-byte identical to pre-T153 until a human separately signs an activation line. | Decision 3 (`selective-validation-spec.md:180-183`) recommends 10 slices of T151 shadow data before activation; this checkout currently has **0 slices** of committed or local shadow data (`docs/cascade/shadow-evidence.jsonl` and `.cascade/shadow/` are absent). Shipping OFF ensures zero narrowing until the human reviews accumulated evidence and signs an activation commit. |
| Enforces human-only activation at all three layers (`edit_tags.py` `SIGNATURE` in Layer 1 pre-commit + Layer 2 `hop_guard.py`, Layer 0 CI `selective.sh verify --base`, AND local provenance verification inside `selective.py evaluate`) so even an agent `--no-verify` mixed or open-hop commit cannot narrow the local loop. | Legitimate human activations must land in a dedicated human-signed commit outside an open hop (`CURRENT_HOP: NONE`, touching only `selective-acceptance.md` and optionally `shadow-resolutions.md`); revocations are always permitted. |
| Merge gate (`tests/barbar.sh`), CI (`control-line.yml`), and nightly (`nightly.yml`) always run full. Merge tracks the union of excluded checks across `.cascade/selective-history.jsonl` (handling multi-slice queues before one merge), refuses merge on excluded enforcement or regression failures, records a T151 miss + local suspension, and directs durable git promotion (`shadow.sh promote`, which invalidates the old `evidence_digest` across all clones/worktrees). | Durable cross-clone suspension requires committing the promoted miss (`shadow.sh promote`) to `docs/cascade/shadow-evidence.jsonl` because `.cascade/` is local and read-only CI/nightly runners hold no write tokens. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t153-selective-acceptance",
  "phase": "design",
  "examined": [
    "tests/loop.sh:445",
    "tests/barbar.sh:21",
    "tests/enforcement.sh:1",
    "tests/regress.sh:108",
    "tests/lib/val_escalate.py:259",
    "tests/lib/shadow_val.py:346",
    "tests/lib/edit_tags.py:21",
    ".githooks/pre-commit:324",
    ".claude/hooks/stop_guard.py:505",
    ".github/workflows/control-line.yml:22",
    ".github/workflows/nightly.yml:90",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "Five cross-feature interactions govern selective acceptance: (1) .claude/hooks/stop_guard.py:507 unpacks exactly 3 tokens from .cascade/loop-receipt, so targeted metadata requires updating stop_guard.py while OFF keeps exact 3-token parity; (2) tests/loop.sh:454 calls T151 shadow predict/compare which marks observations invalid (missing-result) whenever checks do not run, so targeted passes must skip shadow predict/compare while full runs and merge/CI continue recording misses; (3) tests/regress.sh:115 contains T78 AC10's exact literal SKIP gate-only line; (4) Series Rule 5 (selective-validation-spec.md:54) says merge/CI/nightly stay full and are not changed, while T153 (selective-validation-spec.md:163,165-166) requires CI signature refusal and merge/CI/nightly miss detection/suspension — we add only strict read-only refusal/miss-reporting hooks without narrowing any check (raised as human confirmation C5); (5) .claude/hooks/seam.py and skill-binding.md stay untouched for D1.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) covers .claude/hooks/seam.py and docs/cascade/skill-binding.md, both untouched (+369 <= +400). Shipping with docs/cascade/selective-acceptance.md absent keeps loop.sh byte-identical (0ms overhead, exact 3-token receipt) for T62, T69, T78, T101, and T149-T152. Skipping T151 shadow predict/compare on targeted passes avoids spurious missing-result invalid observations while preserving shadow validation on full runs and merge-time miss recording. Updating stop_guard.py:507 to unpack parts[:3] supports targeted receipts at slice edges. Enforcing activation provenance in pre-commit, CI, and local evaluate prevents agent --no-verify narrowing.",
  "findings": [],
  "impact": {
    "digest": "f8ac3660f24475f57cb4eb7343fdee7e93118e6c58f7c5c51d57d2051662e983",
    "dispositions": {
      "IMP-10c13947": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t142-law-discovery-review.md:1", ".githooks/pre-commit:45"],
        "reason": "T142 design review pre-commit hook and discovery.py reader remain untouched; selective verify adds an independent check for selective-acceptance.md."
      },
      "IMP-070c72cf": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t143-law-discovery-decisions.md:1", ".github/workflows/control-line.yml:22"],
        "reason": "T143 discovery.sh verify --base step in control-line.yml and pre-commit stay untouched; selective.sh verify follows the same Layer 0/1/2 pattern."
      },
      "IMP-a3395866": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t144-law-discovery-impact.md:1", "tests/lib/edit_tags.py:21"],
        "reason": "T144 planned impact scanning stays untouched."
      },
      "IMP-5d389650": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t145-law-discovery-execution.md:1", ".githooks/pre-commit:78"],
        "reason": "T145 review-exec ALWAYS runs in full and is never skipped by selective acceptance."
      },
      "IMP-4814bb63": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t146-law-discovery-history.md:1", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "Shares only t69 expected_install and USAGE.md; discovery_history.py is untouched."
      },
      "IMP-305a98db": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t147-law-discovery-nightly.md:1", ".github/workflows/nightly.yml:90"],
        "reason": "Nightly.yml keeps plan/laws/join/regress/discovery/pack 100% full and read-only, adding only a read-only if: failure() report-ci-miss step on regress and pack."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t149-validator-runtime-telemetry.md:1", "tests/loop.sh:215"],
        "reason": "T149 telemetry hooks in loop.sh and enforcement.sh stay untouched; selective.py reads .cascade/telemetry.tsv read-only to estimate saved time and never gates on telemetry."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t150-dependency-aware-test-selection.md:1", "tests/lib/test_select.py:1"],
        "reason": "T150 test_select.py, select_deps.json, and affected.py stay untouched; selective.py consumes T152's selected_ids/excluded_ids derived from T150."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:1", "tests/lib/shadow_val.py:346"],
        "reason": "T151 shadow_val.py is untouched; loop.sh skips shadow predict/compare during mode=targeted passes (avoiding spurious missing-result invalid observations) while keeping shadow validation active on full runs and recording T151-compatible real miss observations when merge catches an excluded failure."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t152-validation-escalation.md:1", "tests/lib/val_escalate.py:259"],
        "reason": "T152 val_escalate.py stays untouched; selective.py calls val_escalate.decide(root) directly and never narrows a full decision."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:178", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "t69_gradle_tuning.sh is in regress.md; adding ./tests/selective.sh and ./tests/lib/selective.py to expected_install keeps T69 green."
      },
      "UNK-84b24ede": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; manually checked all shared enforcement scripts (loop.sh, barbar.sh, enforcement.sh, regress.sh, pre-commit, stop_guard.py, edit_tags.py, control-line.yml, nightly.yml) and T62/T69/T78/T101/T138/T139/T149-T152 invariants."
      },
      "UNK-ed1f0594": {
        "status": "scope_reviewed",
        "reason": "160 trailing advisory text hints above the 100-row cap were truncated; all 11 required direct rows and every shared gate file were inspected directly."
      }
    }
  }
}
```

## Contract

### 1. Shipped-OFF default and human-owned signature format

- T153 **ships switched OFF**: `docs/cascade/selective-acceptance.md` does NOT exist in this repository and
  is NOT created by `install.sh`. The `AUTOPILOT:` list permits building T153, never activating it.
- To activate a category, a human commits a dedicated signed entry inside an EDIT block in
  `docs/cascade/selective-acceptance.md` while `CURRENT_HOP` is `NONE`:
  ```
  SELECTIVE_ACCEPT: id=<ID> category=<cat> evidence_digest=<64-hex> expires=<YYYY-MM-DD>
  ```
  where:
  - `id`: unique token matching `[A-Za-z0-9_.-]+` (not a placeholder like `TODO`/`TBD`).
  - `category`: one of `docs-only`, `tests-only`, `isolated-product`, `multi-module` (`shared-infra` and
    `unknown` are never valid activation categories).
  - `evidence_digest`: 64-character lowercase hex SHA-256 matching committed `HEAD:docs/cascade/shadow-evidence.jsonl`
    as returned by `val_escalate.decide(root)["evidence_digest"]`.
  - `expires`: valid ISO date `YYYY-MM-DD`.
- No `SELECTIVE_ACCEPT:` line may appear outside an EDIT block in `docs/cascade/selective-acceptance.md`,
  nor anywhere in `docs/cascade/envelope.md` or `docs/cascade/hop-state.md`.
- `docs/cascade/selective-acceptance.md` MUST be a regular file (`100644`/`100755`, never a symlink).
- Removing the signed line (or deleting the file) and committing restores full runs immediately.

### 2. Layer 0, Layer 1, Layer 2, and local-provenance ownership guards

- **Layer 1 & Layer 2 (`tests/lib/edit_tags.py` `SIGNATURE`):** `selective-acceptance\.md` is registered in
  `SIGNATURE`, so `.githooks/pre-commit` AND `.claude/hooks/hop_guard.py` (Write, Edit, Codex patch) block
  any agent attempt to create, edit, move, or delete signed content in `docs/cascade/selective-acceptance.md`
  without a human signature (`CASCADE_HUMAN=1`, `bash tests/sign.sh`, or dialog approval).
- **Layer 1 schema guard (`.githooks/pre-commit`):** runs `python3 -B "$ROOT/tests/lib/selective.py" verify --root "$ROOT" --staged`
  before human shortcuts whenever `docs/cascade/selective-acceptance.md`, `docs/cascade/envelope.md`, or
  `docs/cascade/hop-state.md` is staged, rejecting malformed or outside-EDIT `SELECTIVE_ACCEPT:` lines.
- **Activation commit provenance rule (enforced BOTH in Layer 0 CI `verify --base` AND locally in `evaluate`):**
  Every commit that adds or modifies `SELECTIVE_ACCEPT:` lines in `docs/cascade/selective-acceptance.md`
  MUST touch ONLY `docs/cascade/selective-acceptance.md` (and optionally `docs/cascade/shadow-resolutions.md`
  when resolving a miss and re-activating together) AND MUST occur while `CURRENT_HOP` at that commit is
  `NONE` (not `GENERATE` or `EXECUTE`). A commit made with `--no-verify` alongside product/code/spec files
  or during an open hop is rejected by BOTH CI (`selective.sh verify --base`) AND local `selective.py evaluate`
  (`unverified-activation-commit`), so it can never narrow even a local loop! Pure revocations (removing
  lines or deleting the file) are always permitted.
- **Layer 0 CI guard (`.github/workflows/control-line.yml` `eval` job):** runs
  `bash tests/selective.sh verify --base "${{ github.event.pull_request.base.sha || github.event.before }}"`:
  returns `n/a selective acceptance (off)` (exit 0) when absent at base and `HEAD`, and fails on schema,
  symlink, outside-EDIT, or activation-provenance violations.

### 3. Evaluation and slice-edge execution (`tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`)

- **Zero-overhead OFF fast path:** when `HEAD:docs/cascade/selective-acceptance.md` does not exist,
  `tests/loop.sh` does not spawn `selective.py`, emits no `selective:` line, writes the exact pre-T153
  3-token `.cascade/loop-receipt` (`$hop $stage $fp\n`), and produces output byte-identical to pre-T153.
- **Verified targeted activation (`tests/lib/selective.py evaluate`):** reads strictly from committed `HEAD`
  (never uncommitted working-tree edits or environment variables), verifies activation-commit provenance,
  calls T152's `val_escalate.decide(root)`, and returns `mode=targeted` ONLY when ALL hold:
  1. `HEAD:docs/cascade/selective-acceptance.md` parses cleanly and passes activation-commit provenance.
  2. An active `SELECTIVE_ACCEPT:` entry matches `decision["category"]`.
  3. `today_utc <= expires` (not expired).
  4. `decision["evidence_digest"]` is non-empty and equals `sig["evidence_digest"]` (current evidence).
  5. `(category, sig["id"])` is NOT suspended in `.cascade/selective-suspensions.jsonl`.
  6. `decision["decision"] == "targeted"` (all 7 T152 conditions clear, no open miss, not `BDD_FORCE_FULL=1`).
  7. At least one check is excluded (`excluded_count > 0`).
  Any error, crash, timeout, or unmet condition returns `mode=full` with explicit reason(s) (`forged-signature`,
  `unverified-activation-commit`, `signature-expired`, `stale-evidence-digest`, `category-not-signed`,
  `category-suspended`, or T152 reasons).
- **Slice-edge loop output, shadow interaction, history, and receipt when `mode=targeted`:**
  - Prints `selective: targeted  category=<cat>  signature=<id>  selected=<S>  excluded=<E>  est_saved=<T>  selection_digest=<dig12>`
    where `est_saved` sums median wall times from `.cascade/telemetry.tsv` for `excluded_ids` (`<Ns>` or `unknown`).
  - Skips T151 shadow `_sh predict` / `_sh compare` during the targeted pass (avoiding spurious `missing-result`
    invalid shadow observations while keeping shadow validation active on all full runs).
  - Passes `BDD_SELECTIVE_EDGE=1` ONLY to `tests/enforcement.sh` and `tests/regress.sh` validators.
  - **ALWAYS runs in full:** slice acceptance tests, affected D# laws (`affected.py`), frozen oracle
    (`oracle.sh --loop`), mutation gate (`mutants.sh`), and T145 execution review (`discovery.sh review-exec`).
  - Writes `.cascade/loop-receipt` as:
    `$hop $stage $fp mode=targeted category=<cat> selection_digest=<dig> signature=<id>\n`
    (accepted by `.claude/hooks/stop_guard.py:507`, which reads `parts[:3]`).
  - Appends one JSONL record to `.cascade/selective-history.jsonl` (gitignored; never overwrites earlier
    slices!) holding `{category, signature_id, selection_digest, commit, slice, selected_ids, excluded_ids}`.
- **Unbreakable Rule #4 re-verification in `tests/enforcement.sh` and `tests/regress.sh`:**
  - `tests/enforcement.sh` narrows ONLY when `BDD_SELECTIVE_EDGE == 1` AND `selective.py build-enforcement`
    independently re-verifies `evaluate(root)["mode"] == "targeted"` from committed `HEAD`. Multi-check blocks
    run in full whenever any member is selected; fully excluded blocks do not execute and print
    `NOT_RUN  <id>  excluded (selective acceptance)` (Rule #3: never `PASS`).
  - `tests/regress.sh` narrows ONLY in `work` mode (NEVER `--gate`, `--ci`, `--shard`, or `--join`) when
    `BDD_SELECTIVE_EDGE == 1` AND `selective.py selected-regress` independently re-verifies `evaluate(root)["mode"] == "targeted"`
    from committed `HEAD`. Excluded lines do not execute and print `NOT_RUN  excluded  <line>` (never counted
    in `k`; T78's `SKIP  gate-only` line stays verbatim).

### 4. Full merge gate, CI, nightly, multi-slice miss detection, and durable suspension

- `tests/barbar.sh` ALWAYS `unset BDD_SELECTIVE_EDGE`:
  - `run` runs full `run_farm` (including full `tests/enforcement.sh`).
  - `gate` runs `merge_gate` (full `tests/regress.sh --gate` + full `tests/dsharp_strength.sh` with
    `DSHARP_CACHE=off`, `DSHARP_HARNESS=off` + `audit.sh` + `retirements.sh`).
  - `merge` runs BOTH full `run_farm` (full `tests/enforcement.sh`) AND `merge_gate` (full `tests/regress.sh --gate` + full laws).
  - `merge_gate` NEVER accepts a `mode=targeted` `.cascade/loop-receipt` as full evidence (printing
    `selective: targeted loop receipt ignored at merge gate — full validation required` when present).
- When `run_farm` (`tests/enforcement.sh`) fails in `barbar.sh merge` OR `regress.sh --gate` fails in
  `barbar.sh gate`/`merge`, `barbar.sh` runs `selective.py check-merge-miss --root "$GATE_ROOT"`:
  - Computes the **union** of `excluded_ids` per active `(category, signature_id)` across ALL records in
    `.cascade/selective-history.jsonl` (so multi-slice autopilot queues before one merge never lose an earlier
    slice's exclusions!).
  - For every failed enforcement check (`FAIL  T<N>`) or regression line (`FAIL  <cmd>`) in that union:
    1. Appends a real T151 miss observation to `.cascade/shadow/observations.jsonl` (opening an immediate
       miss visible to `shadow.sh report` and `val_escalate.sh`).
    2. Appends a suspension record to `.cascade/selective-suspensions.jsonl` binding `(category, signature_id, check, commit)`.
    3. Prints `SELECTIVE SUSPENDED  category=<cat>  check=<id>  signature=<id>  (excluded check failed at merge — full runs restored; run 'bash tests/shadow.sh promote && git commit' to persist durably across clones)`.
  - `tests/barbar.sh` STILL refuses the merge (`BARBAR merge REFUSED`, exit 2).
  - **Durability across clones/worktrees:** promoting the recorded miss (`bash tests/shadow.sh promote`) and
    committing `docs/cascade/shadow-evidence.jsonl` BOTH records a committed open miss (`category-open-miss`)
    AND changes `HEAD:docs/cascade/shadow-evidence.jsonl`'s SHA-256 so the pre-miss signature's
    `evidence_digest` is permanently stale on every fresh clone or worktree! Only a human resolving the miss
    (`docs/cascade/shadow-resolutions.md`) AND committing a NEW signed `SELECTIVE_ACCEPT:` entry carrying the
    **new** `evidence_digest` can re-activate that category.
- **CI (`.github/workflows/control-line.yml`) and nightly (`.github/workflows/nightly.yml`)** remain 100%
  full and read-only (never setting `BDD_SELECTIVE_EDGE`), and run read-only `if: failure()`
  `bash tests/selective.sh report-ci-miss --kind <enforcement|regress>` to flag excluded failures visibly
  without write tokens.

## Acceptance criteria

| AC | Requirement |
|---|---|
| AC1 | Repo ships switched OFF (`docs/cascade/selective-acceptance.md` absent; `tests/selective.sh verify` returns `n/a`); with no signature, `tests/loop.sh` produces byte-identical output (modulo `(Ns)` timing) and exact 3-token `.cascade/loop-receipt` compared to pre-T153 `d5c2495:tests/loop.sh` and ignores `BDD_SELECTIVE_EDGE=1`; removing a previously signed line immediately restores full runs. |
| AC2 | Layer 1 (`.githooks/pre-commit`) and Layer 2 (`.claude/hooks/hop_guard.py` Write/Edit) block agent edits to `docs/cascade/selective-acceptance.md`; pre-commit blocks malformed/outside-EDIT `SELECTIVE_ACCEPT:` lines even with `CASCADE_HUMAN=1`; Layer 0 CI (`control-line.yml` `eval` running `selective.sh verify --base`) AND local `selective.py evaluate` BOTH reject `--no-verify` mixed/open-hop agent activations while allowing dedicated human commits at `CURRENT_HOP: NONE`; uncommitted, forged, expired, stale-digest, wrong-category, and `BDD_FORCE_FULL=1` states each fall back to a full run. |
| AC3 | With a valid human-signed category and an isolated change (`val_escalate.sh --json` returning `targeted`), `tests/loop.sh` runs ONLY the selected enforcement checks and regression lines (sentinel-verified), prints `NOT_RUN` (never `PASS`) for excluded items, skips T151 shadow compare (zero invalid `missing-result` rows written), prints selected/excluded counts, estimated saved time, and `selection_digest`, writes `mode=targeted` + `selection_digest` + `signature` into `.cascade/loop-receipt` (accepted by `stop_guard.py`), and ALWAYS runs slice acceptance tests, affected laws, `oracle.sh --loop`, `mutants.sh`, and T145 `review-exec` in full; red twin proves an expired signature returning `targeted` fails the shared checker. |
| AC4 | `tests/barbar.sh merge` / `gate`, `tests/regress.sh --gate` / `--ci`, CI (`control-line.yml`), and nightly (`nightly.yml`) ALWAYS run full even with `BDD_SELECTIVE_EDGE=1` and a `mode=targeted` receipt (with read-only `report-ci-miss` steps wired on CI/nightly); across TWO sequential targeted slices before one merge, an excluded regression line failing in `barbar.sh gate` AND an excluded enforcement check (`T902`) failing in `barbar.sh merge` (`farm is not n/n`) each block merge (`BARBAR merge REFUSED`), print `SELECTIVE SUSPENDED`, record T151 miss + suspension, keep subsequent `loop.sh` runs full, stay full on a fresh clone after `shadow.sh promote` (pre-miss digest permanently stale), block agent re-activation, and restore targeted mode only after human miss resolution + a new signed activation with the new `evidence_digest`; red twin proves a merge gate that skips `check-merge-miss` fails the shared checker. |
| AC5 | `tests/affected.sh` output matches pre-T153 `d5c2495`, `D1` context budget stays green (`<= +400`), `tests/lint.sh` is clean, and `install.sh --no-plugin` ships `tests/selective.sh` and `tests/lib/selective.py` (switched OFF, gitignoring `.cascade/selective-suspensions.jsonl` and `.cascade/selective-history.jsonl`) and passes `install.sh --check`. |
