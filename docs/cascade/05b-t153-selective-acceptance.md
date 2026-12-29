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
  SIG["Human-signed HEAD:\ndocs/cascade/selective-acceptance.md\n(category + evidence_digest + expires;\nLayer 0/1/2 agent-proof)"] --> EVAL["tests/lib/selective.py evaluate\n(calls T152 val_escalate.decide())"]
  EVAL -->|"forged / expired / stale /\nsuspended / escalation=full"| FULL1["tests/loop.sh runs FULL"]
  EVAL -->|"valid + targeted + not suspended"| TARG["tests/loop.sh targeted slice edge\n(selected enforcement & regress;\nexcluded print NOT_RUN;\nacceptance, laws, oracle, mutants,\nreview-exec ALWAYS run full;\nreceipt records mode=targeted)"]
  MERGE["tests/barbar.sh merge / gate\nCI control-line.yml\nNightly nightly.yml"] --> ALWAYS["ALWAYS FULL\n(ignores targeted receipt;\nunsets BDD_SELECTIVE_EDGE)"]
  ALWAYS -->|"excluded check fails"| SUSP["Refuses merge + records T151 miss +\nauto-suspends category until human\nresolves miss & signs new activation"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Cuts slice-edge loop runtime on isolated, well-evidenced changes by running only T150/T152-selected enforcement checks and regression lines while keeping slice acceptance tests, affected laws, frozen oracle, mutation gate, and T145 execution review 100% full. | Adds one shipped CLI (`tests/selective.sh`, `tests/lib/selective.py`) and requires a human to explicitly sign and maintain `docs/cascade/selective-acceptance.md` per category with an expiry date and current `evidence_digest`. |
| Ships **switched OFF** by default (`docs/cascade/selective-acceptance.md` absent), with a zero-overhead fast path so `tests/loop.sh` is byte-for-byte identical until a human separately signs an activation line. | No immediate speedup on this repo until the human reviews T151 shadow evidence and signs an activation commit. |
| Enforces human-only activation at all three layers (`edit_tags.py` `SIGNATURE` in Layer 1 pre-commit + Layer 2 `hop_guard.py`, and Layer 0 CI `selective.sh verify --base`), and refuses any env var, flag, or local file attempt to narrow a real run. | Legitimate human activations must land in a dedicated human-signed commit outside an open agent hop (revocations are always permitted). |
| Merge gate (`tests/barbar.sh`), CI (`control-line.yml`), and nightly (`nightly.yml`) always run full; any excluded check failing at merge blocks the merge, records a T151 miss, and suspends the category automatically until a human resolves the miss and signs a new activation. | A suspended category stays in full mode across subsequent slices until human intervention, prioritizing safety over speed. |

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
    "tests/lib/edit_tags.py:21",
    ".githooks/pre-commit:324",
    ".claude/hooks/stop_guard.py:505",
    ".github/workflows/control-line.yml:22",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": ["D1"],
  "interaction": "Four cross-feature interactions govern selective acceptance: (1) .claude/hooks/stop_guard.py:507 unpacks exactly 3 tokens from .cascade/loop-receipt, so adding mode=targeted metadata without updating stop_guard.py would break slice-edge acceptance while T62/T101 require exact 3-token parity when OFF; (2) tests/regress.sh:115 contains T78 AC10's exact literal SKIP gate-only line which must stay verbatim; (3) tests/barbar.sh, control-line.yml, and nightly.yml must never inherit BDD_SELECTIVE_EDGE or treat a targeted receipt as full evidence; (4) .claude/hooks/seam.py and docs/cascade/skill-binding.md must remain untouched so D1 stays at +369 <= +400.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) covers .claude/hooks/seam.py and docs/cascade/skill-binding.md, both untouched (+369 <= +400). Shipping with docs/cascade/selective-acceptance.md absent keeps loop.sh byte-identical (3-token receipt, zero extra lines, zero extra processes) for all existing suites (T62, T69, T78, T101, T149-T152). Updating stop_guard.py:507 to unpack parts[:3] supports targeted receipts cleanly at slice edges; registering selective-acceptance.md in edit_tags.py SIGNATURE and verifying in pre-commit and control-line.yml prevents agent self-activation; unsetting BDD_SELECTIVE_EDGE in barbar.sh and ignoring it on --gate/--ci/--shard keeps merge, CI, and nightly 100% full.",
  "findings": [],
  "impact": {
    "digest": "d8cc025e5e97adf25bc5132f1049a35981b8b88d4b3d95a37a2fee6c5a9f7393",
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
        "evidence": ["docs/cascade/05b-t147-law-discovery-nightly.md:1", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "Shares only t69 expected_install and USAGE.md; nightly.yml and discovery_nightly.py stay untouched and full."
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
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:1", "tests/lib/shadow_val.py:1"],
        "reason": "T151 shadow_val.py and shadow-evidence.jsonl stay untouched; merge-miss suspension writes T151-compatible real miss observations to .cascade/shadow/observations.jsonl."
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
        "reason": "Non-Gradle pack repo; manually checked all shared enforcement scripts (loop.sh, barbar.sh, enforcement.sh, regress.sh, pre-commit, stop_guard.py, edit_tags.py, control-line.yml) and T62/T69/T78/T101/T138/T139/T149-T152 invariants."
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
  `docs/cascade/selective-acceptance.md`:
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

### 2. Layer 0, Layer 1, and Layer 2 ownership guards

- **Layer 1 & Layer 2 (`tests/lib/edit_tags.py` `SIGNATURE`):** `selective-acceptance\.md` is registered in
  `SIGNATURE`, so `.githooks/pre-commit` AND `.claude/hooks/hop_guard.py` (Write, Edit, Codex patch) block
  any agent attempt to create, edit, move, or delete signed content in `docs/cascade/selective-acceptance.md`
  without a human signature (`CASCADE_HUMAN=1`, `bash tests/sign.sh`, or dialog approval).
- **Layer 1 schema guard (`.githooks/pre-commit`):** runs `python3 -B "$ROOT/tests/lib/selective.py" verify --root "$ROOT" --staged`
  before human shortcuts whenever `docs/cascade/selective-acceptance.md`, `docs/cascade/envelope.md`, or
  `docs/cascade/hop-state.md` is staged, rejecting malformed or outside-EDIT `SELECTIVE_ACCEPT:` lines.
- **Layer 0 CI guard (`.github/workflows/control-line.yml` `eval` job):** runs
  `bash tests/selective.sh verify --base "${{ github.event.pull_request.base.sha || github.event.before }}"`:
  - Returns `n/a selective acceptance (off)` (exit 0) when `docs/cascade/selective-acceptance.md` is absent at
    both base and `HEAD` (and no `SELECTIVE_ACCEPT:` leaked into `envelope.md`/`hop-state.md`).
  - Rejects symlinks, malformed lines, outside-EDIT lines, invalid categories/digests/dates, duplicate IDs,
    or placeholders.
  - When `SELECTIVE_ACCEPT:` lines were added or modified in `<base>..HEAD`, rejects any commit touching
    `docs/cascade/selective-acceptance.md` that ALSO touched non-signature files OR occurred while
    `CURRENT_HOP` was `GENERATE` or `EXECUTE` (catching agent `--no-verify` bypasses in CI). Pure revocations
    (removing lines or deleting the file) are always permitted.

### 3. Evaluation and slice-edge execution (`tests/loop.sh`, `tests/enforcement.sh`, `tests/regress.sh`)

- **Zero-overhead OFF fast path:** when `HEAD:docs/cascade/selective-acceptance.md` does not exist,
  `tests/loop.sh` does not spawn `selective.py`, emits no `selective:` line, writes the exact pre-T153
  3-token `.cascade/loop-receipt` (`$hop $stage $fp\n`), and executes every validator identically to before T153.
- **Verified targeted activation (`tests/lib/selective.py evaluate`):** reads strictly from committed `HEAD`
  (never uncommitted working-tree edits or environment variables to activate/extend), calls T152's
  `val_escalate.decide(root)`, and returns `mode=targeted` ONLY when ALL of the following hold:
  1. `HEAD:docs/cascade/selective-acceptance.md` parses cleanly and contains an active `SELECTIVE_ACCEPT:`
     entry for `decision["category"]`.
  2. `today_utc <= expires` (not expired).
  3. `decision["evidence_digest"]` is non-empty and equals `sig["evidence_digest"]` (evidence is current).
  4. `(category, sig["id"])` is NOT suspended in `.cascade/selective-suspensions.jsonl`.
  5. `decision["decision"] == "targeted"` (all 7 T152 escalation conditions clear, no open miss, not `BDD_FORCE_FULL=1`).
  6. At least one check is excluded (`excluded_count > 0`) — otherwise there is nothing to narrow and full runs.
  Any error, crash, timeout, or unmet condition returns `mode=full` with an explicit reason (`forged-signature`,
  `signature-expired`, `stale-evidence-digest`, `category-not-signed`, `category-suspended`, or T152 reasons).
- **Slice-edge loop output & receipt when `mode=targeted`:**
  - Prints `selective: targeted  category=<cat>  signature=<id>  selected=<S>  excluded=<E>  est_saved=<T>  selection_digest=<dig12>`
    where `est_saved` sums median wall times from `.cascade/telemetry.tsv` for `excluded_ids` (`<Ns>` or `unknown`
    when telemetry has no samples for excluded checks).
  - Passes `BDD_SELECTIVE_EDGE=1` ONLY to `tests/enforcement.sh` and `tests/regress.sh` validators.
  - **ALWAYS runs in full:** slice acceptance tests, affected D# laws (`affected.py`), frozen oracle
    (`oracle.sh --loop`), mutation gate (`mutants.sh`), and T145 execution review (`discovery.sh review-exec`).
  - Writes `.cascade/loop-receipt` as:
    `$hop $stage $fp mode=targeted category=<cat> selection_digest=<dig> signature=<id>\n`
    (accepted by `.claude/hooks/stop_guard.py:507`, which reads `parts[:3]` for slice-edge fingerprint validation).
  - Records `.cascade/selective-last.json` (gitignored) with `{category, signature_id, selection_digest, commit, worktree_fp, selected_ids, excluded_ids}` so the merge gate can detect excluded failures.
- **Unbreakable Rule #4 re-verification in `tests/enforcement.sh` and `tests/regress.sh`:**
  - `tests/enforcement.sh` narrows ONLY when `BDD_SELECTIVE_EDGE == 1` AND `selective.py build-enforcement`
    independently re-verifies `evaluate(root)["mode"] == "targeted"` from committed `HEAD`. Multi-check blocks
    run in full whenever any member is selected; fully excluded blocks do not execute and print
    `NOT_RUN  <id>  excluded (selective acceptance)` (Rule #3: never printed as `PASS`).
  - `tests/regress.sh` narrows ONLY in `work` mode (NEVER `--gate`, `--ci`, `--shard`, or `--join`) when
    `BDD_SELECTIVE_EDGE == 1` AND `selective.py selected-regress` independently re-verifies `evaluate(root)["mode"] == "targeted"`
    from committed `HEAD`. Excluded lines do not execute and print `NOT_RUN  excluded  <line>` (never counted
    in `k`; T78's `SKIP  gate-only` line stays verbatim).
  - No environment variable, flag, or uncommitted local file can narrow a real hop or run.

### 4. Full merge gate, CI, nightly, and automatic suspension on merge-time miss

- `tests/barbar.sh` (`run`, `gate`, `merge`) ALWAYS `unset BDD_SELECTIVE_EDGE`, ALWAYS runs full
  `tests/enforcement.sh`, full `tests/regress.sh --gate`, and full `tests/dsharp_strength.sh` (`DSHARP_CACHE=off`,
  `DSHARP_HARNESS=off`), and NEVER accepts a `mode=targeted` `.cascade/loop-receipt` as full evidence (logging
  `selective: targeted loop receipt ignored at merge gate — full validation required` when present).
- CI (`.github/workflows/control-line.yml`) and nightly (`.github/workflows/nightly.yml`) never set
  `BDD_SELECTIVE_EDGE` and stay 100% full.
- When `tests/enforcement.sh` (in `run_farm`) or `tests/regress.sh --gate` (in `merge_gate`) fails during
  `tests/barbar.sh merge` or `gate`, `barbar.sh` runs `selective.py check-merge-miss --root "$GATE_ROOT"`:
  - Checks whether any failed check (`FAIL  T<N>` or failed `REGRESS:` command) was excluded in
    `.cascade/selective-last.json` (or current `val_escalate` exclusion for an active signed category).
  - For every excluded check that failed:
    1. Appends a real T151 miss observation to `.cascade/shadow/observations.jsonl` (opening a miss visible
       to `tests/shadow.sh report` and `tests/val_escalate.sh`).
    2. Appends a suspension record to `.cascade/selective-suspensions.jsonl` binding `(category, signature_id, check, commit)`.
    3. Prints `SELECTIVE SUSPENDED  category=<cat>  check=<id>  signature=<id>  (excluded check failed at merge — full runs restored until a human re-activates)`.
  - `tests/barbar.sh merge` STILL refuses the merge (`BARBAR merge REFUSED`, exit 2).
  - Only a human resolving the miss (`docs/cascade/shadow-resolutions.md`) AND committing a NEW signed
    `SELECTIVE_ACCEPT:` entry (new `id`, current `evidence_digest`) can re-activate that category.

## Acceptance criteria

| AC | Requirement |
|---|---|
| AC1 | Repo ships switched OFF (`docs/cascade/selective-acceptance.md` absent; `tests/selective.sh verify` returns `n/a`); with no signature, `tests/loop.sh` produces byte-identical output and 3-token `.cascade/loop-receipt` to pre-T153 and ignores `BDD_SELECTIVE_EDGE=1`; removing a previously signed line immediately restores full runs. |
| AC2 | Layer 1 (`.githooks/pre-commit`) and Layer 2 (`.claude/hooks/hop_guard.py` Write/Edit) block agent edits to `docs/cascade/selective-acceptance.md`; pre-commit blocks malformed/outside-EDIT `SELECTIVE_ACCEPT:` lines even with `CASCADE_HUMAN=1`; Layer 0 CI (`control-line.yml` `eval` job running `selective.sh verify --base`) rejects `--no-verify` agent/mixed-commit activations while allowing dedicated human commits outside open hops; uncommitted, forged, expired, stale-digest, wrong-category, and `BDD_FORCE_FULL=1` states each fall back to a full run. |
| AC3 | With a valid human-signed category and an isolated change, `tests/loop.sh` runs ONLY the selected enforcement checks and regression lines (verified via execution sentinels), prints `NOT_RUN` (never `PASS`) for excluded items, prints selected count, excluded count, estimated saved time, and `selection_digest`, writes `mode=targeted` + `selection_digest` + `signature` into `.cascade/loop-receipt` (accepted by `stop_guard.py`), and ALWAYS runs slice acceptance tests, affected laws, `oracle.sh --loop`, `mutants.sh`, and T145 `review-exec` in full; red twin proves an expired signature returning `targeted` fails the shared checker. |
| AC4 | `tests/barbar.sh merge` / `gate`, `tests/regress.sh --gate` / `--ci`, CI (`control-line.yml`), and nightly (`nightly.yml`) ALWAYS run full even with `BDD_SELECTIVE_EDGE=1` and a `mode=targeted` receipt; an excluded enforcement check or regression line failing at merge blocks the merge (`BARBAR merge REFUSED`), prints `SELECTIVE SUSPENDED`, records a T151 miss + `.cascade/selective-suspensions.jsonl`, forces subsequent `loop.sh` runs back to `full`, blocks agent re-activation, and restores targeted mode only after human miss resolution + a new signed activation; red twin proves a merge gate that skips miss suspension fails the shared checker. |
| AC5 | `tests/affected.sh` output is unchanged, `D1` context budget stays green (`<= +400`), `tests/lint.sh` is clean, and `install.sh --no-plugin` ships `tests/selective.sh` and `tests/lib/selective.py` (with no `selective-acceptance.md`, gitignoring `.cascade/selective-suspensions.jsonl` and `.cascade/selective-last.json`) and passes `install.sh --check`. |
