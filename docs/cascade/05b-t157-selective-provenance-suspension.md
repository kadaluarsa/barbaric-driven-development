# Stage 05b — t157 selective provenance and suspension — SPEC

## Goal

As the maintainer accepting a slice, I need to know which checks were skipped and why the approval still applies. If a skipped check later fails, I need its original selection even after another slice or a new signature. This implements the T153 human-signature story in `docs/cascade/selective-validation-spec.md:161-172` and Stage 11 W1 slice 3. The pack ships OFF.

## Before vs after

### Before

```mermaid
flowchart LR
  Last[Last signature file edit] --> Select[Select checks]
  Select --> Receipt[Receipt before history]
  Receipt --> Stop[Compare tree only]
  Receipt -.-> History[Best effort history]
  History --> Merge[Look up active IDs only]
  CI[CI job failed] --> Guess[Report all signed categories]
```

### After

```mermaid
flowchart TD
  Check{All origins valid and T152 targeted?} -->|No| Full[Full validation]
  Full -->|Failed| Block
  Full -->|Passed| Legacy[Three-token receipt]
  Legacy -->|OFF| Edge
  Legacy -->|Signed fallback| Marker{Valid full-run marker?}
  Marker -->|No| Block
  Marker -->|Yes| Edge
  Check -->|Yes| Run[Run selected checks and mandatory gates]
  Run --> Stable{Passed with same tree and authority?}
  Stable -->|No| Block[No receipt or acceptance]
  Stable -->|Yes| Save[Persist selection manifest]
  Save -->|Write fails| Block
  Save -->|Durable| Issue[Publish receipt]
  Issue --> Verify{Revalidate at stop and acceptance}
  Verify -->|Stale| Block
  Verify -->|Current| Edge[Continue existing gates]
  Save -->|Durable| Match[Join failed IDs to pending ancestor exclusions]
  Merge[Full merge failure] --> Match
  Match -->|Confirmed| Suspend[Suspend category and record miss]
  Export[Published diagnostic manifests] --> CI[Full CI and nightly report exact matches only]
```

## Benefits and trade-offs

| Maintainer outcome | Cost or limitation |
|---|---|
| A later note cannot conceal an invalid activation. | Tracing history costs Git reads. An incomplete history means full validation. |
| Accepting a result requires the same decision that allowed checks to be skipped. | Drift or a write failure requires a rerun. Full runs keep their legacy format. |
| A failure can be traced across signature rotation. | Local history needs storage. Clean CI clones need published evidence for attribution. |
| A setup error cannot accuse every signed category. | A failure without a usable log or manifest stays unattributed. The job still fails. |

## Design

### AC1 — activation lineage (F16)

Use one provenance check in local evaluation and committed verification. For each parsed line, follow its exact trimmed text in the allowed file and EDIT region through each parent that carries it. Retain its id, category, evidence digest, expiry and origin SHA. Stop at the most recent introduction on that lineage. A removal and re-addition, or a change to any field, starts a new activation. A cosmetic edit outside the line does not. Check every effective entry, even those for other categories. Reject ambiguous origins, shallow boundaries, unreadable objects, malformed state and unsupported file modes. A merge cannot introduce an activation itself. Require an ordinary dedicated commit touching only the signature and optionally resolutions, with a verified idle hop before and after. Preserve the existing CI range checks as well as looking behind the supplied base. Verification fails with `unverified-activation-commit` and local selection falls back to full. This checks commit history and preserves human ownership checks. It cannot prove signer identity by itself.

### AC2 — ownership (R1/R2 and Stage 10)

Keep the staged signature, envelope and hop-state check before any human shortcut. Git status 0 means unchanged, 1 requires successful staged verification, any other status refuses with a selective diagnostic. A missing reader or failed index read must refuse when verification is due. Deny Codex patch targets and rename endpoints for shadow resolutions, shadow evidence and selective acceptance even when absent or empty. Leave unrelated docs writable.

### AC3 — receipt lifetime (F21)

When OFF, keep the exact three-token full receipt and avoid selective subprocesses. When signed, invalidate stale evidence before starting. Snapshot the actual HEAD, hop, slice, tree fingerprint and T152 decision before running validators. Keep all mandatory checks. Re-evaluate at completion and require identical tree, commit, authority, selector decision and exclusions. A mismatch, expiry, suspension or persistence error must return nonzero and leave no usable targeted receipt. Write history first, then publish the receipt via same-directory atomic replace. Reject any failed write, including a short write, with a specific diagnostic.

Keep the three-token prefix. For targeted results require exactly one of each field below and no unknown fields.

```
mode=targeted category selection_digest signature initial_fp final_fp commit expires evidence_digest manifest_digest
```

Use key=value tokens, unabridged digests, full commit id and UTC date (inclusive). Both fingerprints must equal the prefix fingerprint and the current tree. Recompute the live decision, verify the exact manifest and match the signature at stop and after the autopilot rerun. Use the staged verifier (verify --staged) to check targeted evidence on manual acceptance before signatures can authorize the transition. Name the receipt in rejection diagnostics. Compare against the prior hop, allowing only the proposed hop-state transition, never ignoring other edits. Do not block cancellation or send-back. A stale result cannot silently downgrade to full by stripping the suffix. With a signature present keep a separate successful full-run marker for that tree and invocation when issuing a three-token full receipt. A new full validation may supersede stale targeted evidence. If the verifier is unavailable, reject targeted evidence.

**Full fallback.** On every signed run invalidate the old receipt and marker before starting. For a successful stable full run publish `.cascade/loop/full-selection.json` before the three-token receipt. Store version 1, run_id, full HEAD, hop, stage, slice, initial_fp, final_fp, mode=full and SHA-256 of exact receipt bytes. Require a nonempty run_id matching the latest successful full invocation for this tree, recorded in the loop directory as `.cascade/loop/selection-run` at start, with atomic writes and removal on failure. Compare every field. Never reuse a marker after a targeted run or failed validation. Only the OFF path requires no marker.

**Transitions.** Treat EXECUTE 05b to NONE and a move to another slice as acceptance. Same-slice EXECUTE to GENERATE is send-back. GENERATE to NONE is cancellation. For manual acceptance verify the prior receipt against the pre-transition tree (only the exact staged hop transition may differ). For autopilot, validate the new receipt against the actual staged tree after the rerun, using the existing pre-edge state handoff for hop identity. A full rerun with its marker is valid. Do not carry an earlier targeted result across a changed tree.

### AC4 — selection history and suspension (F13)

Store each successful targeted decision in `.cascade/selective-history.jsonl` under the loop lock. Use a versioned object with full commit, slice, stage, category, signature_id, activation_commit, expires, evidence_digest, selection_digest, initial_fp, final_fp, selected_ids, excluded_ids, recorded_at and manifest_digest. Include unknowns as executed, never excluded. Hash the UTF-8 bytes of Python `json.dumps` with sorted keys, compact separators and default ASCII escaping, omitting only manifest_digest. Validate shape, digest, full Git object IDs and activation as of that commit. This checksum detects corruption and is never authority to skip a check. Refuse malformed history. Preserve existing rows on failed writes. Write the encoded JSONL snapshot to a temporary file with os.write, require the full byte count, flush and sync before atomic replacement. Fail on a short count and discard the temporary file.

At merge, join exact failed enforcement IDs and complete regression commands with exclusions of ancestor selections reachable from HEAD but not from the verified integration base. Support `check-merge-miss --base REV`. For local merge use an explicit base first, otherwise resolve the configured upstream integration ref (default refs/remotes/origin/main) and use its merge base with HEAD. Without it, conservatively retain all reachable rows and disclose the wider window. An invalid explicit base or Git error refuses reconciliation. Never filter on the current signature ID. Keep revoked and rotated records for attribution. Missing or corrupt evidence cannot turn a failed full gate green.

For each match, retain original signature_id and selection_commit, record one T151-compatible observation and suspend the category across rotations. Deduplicate retries by selection, category, kind and check. Recover from partial writes by completing whichever record is missing. Report persistence failures and require full validation. Preserve T153 promotion, human resolution and explicit new activation against updated evidence. A replacement signature alone cannot clear a miss.

**Recovery.** Keep suspension rows as audit history. Ignore a local suspension only after its exact miss ID has been promoted into committed shadow evidence, every outstanding category miss has a committed human resolution, and a subsequent or simultaneous dedicated activation uses a fresh ID and the updated evidence digest. Recheck T152 eligibility in the original checkout. Losing either the observation or suspension during publication must be recoverable by retrying the same failed check. In both farm paths print `selective reconciliation failed` on nonzero reconciliation status and retain a failed gate.

**Rewrites.** Git ancestry cannot distinguish a discarded branch from a cherry-pick, rebase, amend or squash with new IDs. Never transfer exclusions by patch similarity. An old receipt cannot certify the rewritten HEAD. Preserve the old manifest, surface an unmatched-history diagnostic and require fresh validation at the replacement commit before relying on selective evidence. An already squashed change without an ancestor manifest remains unattributed and still runs the full gate.

### AC5 — CI attribution (F14)

Capture the original full enforcement and regression logs separately for each workflow job. Use the same explicit log path in the capture shell and --log argument. Preserve the job exit code, pipe failures, existing shard arguments, receipts and full coverage. Use the farm's enforcement output, never a generic setup log. Invoke `report-ci-miss --kind enforcement|regress --log PATH` only with that job's log. Parse anchored FAIL records and match both kind and entire ID. Ignore setup failures, PASS lines, prefixes and nonmatches. Produce one `MISS DETECTED` line per match naming original signature, category, full selection commit and check. Never list all active categories.

Read-only reporting may consume validated local rows or a previously published `HEAD:docs/cascade/selective-manifests.jsonl` in clean clones. Publication is an explicit operator action after inspecting metadata and commands for sensitive values. Do not publish automatically, execute log text or trust exports to narrow validation. Use ancestor matching with a diagnostic window independent of the local merge default. For PRs and pushes pass `--base` from the PR base or before SHA through a quoted environment variable. Exclude ancestors of that base. Use all reachable published entries for a first push (all-zero base) and nightly without a previous success watermark. Label these as historical matches, never as proof of a new regression. Do not infer a CI base from origin/main, which may equal HEAD. An invalid nonzero explicit base yields no attribution and a diagnostic. Missing inputs yield a neutral unavailable diagnostic and no attribution. Malformed inputs cannot produce a match. A reporter never writes suspension or evidence on hosted runners. The full merge gate performs local suspension. Keep the existing failure status independent of reporting.

**Workflow recipe.** Preserve the exact run lines required by T65, T121 and T138, including all four regression shards. Attach `shell: bash tests/selective.sh capture-ci enforcement {0}` or its regress equivalent to each producing step. In the existing wrapper, validate kind and arguments and run the runner-provided step file with Bash errexit and pipefail. Use `set -euo pipefail` around the pipeline to tee combined output into `"$RUNNER_TEMP/selective-<kind>.log"`. Preserve nonzero suite and capture failures. Report with the same quoted --log path after failure. Missing logs on setup errors produce no hit. AC5 executes the capture shell with an isolated failing producer to confirm status 37 propagates.

## Acceptance criteria and red twins

Run `bash tests/ac/t157_selective_provenance_suspension.sh` against an installed pack in temporary repositories. Each paired fixture changes one condition of a working control. A failing assertion must identify its AC. The current tree must fail before implementation.

| AC | Control | Regression the oracle must catch |
|---|---|---|
| AC1 | Idle activation followed by a note still targets. | Mixed or open activation, hidden second entry, edited category/digest/expiry or reactivation hidden behind a cosmetic commit, including a base after introduction. |
| AC2 | Ordinary envelope comment and unrelated patch allowed. | Missing reader, failed selective diff or creation of any protected evidence file. |
| AC3 | Real targeted loop accepted by stop and simulated successful edge rerun. | Altered or stripped metadata, expired clock, later suspension, failure writing history or a validator changing the tree. |
| AC4 | SA-1 and SA-2 select different checks across two slices. | Corruption, lost old exclusions, duplicate retries, already merged selections and sibling histories. |
| AC5 | A published manifest identifies exactly the failed exclusion in each kind. | Setup failures, wrong kind, prefix-only matches, selected checks, reporting side effects or missing workflow wiring. |

## Boundaries

See the [execution plan](plans/05b-t157-selective-provenance-suspension.md) for exact files, commands and exclusions. No activation or change to the T153 authority model. D1 remains in force. Run `bash tests/inv/D1_context_budget.sh --grow 400` and its red twin with `BUDGET_PAD=1024`. The next slice owns discovery proof changes.

## Law discovery

```json
{
  "version": 1,
  "slice": "t157-selective-provenance-suspension",
  "phase": "design",
  "examined": [
    "tests/lib/selective.py:88",
    "tests/lib/selective.py:309",
    "tests/lib/selective.py:331",
    "tests/lib/selective.py:414",
    ".githooks/pre-commit:126",
    ".claude/hooks/hop_guard.py:301",
    ".claude/hooks/stop_guard.py:507",
    "tests/lib/autopilot.py:330",
    "tests/loop.sh:478",
    "tests/barbar.sh:67",
    ".github/workflows/control-line.yml:36",
    ".github/workflows/nightly.yml:101",
    "docs/cascade/laws/context.md:6"
  ],
  "laws": [
    "D1"
  ],
  "interaction": "SA-1 excludes T902. The next slice signs SA-2 and selects T902. A full merge failure of T902 must suspend the category based on the first ancestor selection. A retry cannot duplicate the observation. The suspended category invalidates an already issued SA-2 receipt. Human resolution and a fresh activation are required.",
  "verdict": "clear",
  "reason": "The defect concerns T153 acceptance and T151 observation durability. D1 bounds the prompt context added by seam.py and skill-binding.md. Neither changes. The staged, stop and merge checks gain rejection cases without changing activation authority or prompt contents.",
  "findings": [],
  "impact": {
    "digest": "1432464740f89bff2f7e40ce07416cce1dc862e110354a13abbed4a1fae53730",
    "dispositions": {
      "IMP-10c13947": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t142-law-discovery-review.md:1"
        ],
        "reason": "The activation check runs alongside the existing design review. Preserve discovery review on automatic opening and the pre-commit edge."
      },
      "IMP-070c72cf": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t143-law-discovery-decisions.md:1"
        ],
        "reason": "Append-only decisions remain validated before any human shortcut. Selective diagnostics must not replace their staged diff checks."
      },
      "IMP-a3395866": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t144-law-discovery-impact.md:1"
        ],
        "reason": "The impact index and planned path scanner remain unchanged. Receipt metadata cannot bypass a required impact disposition."
      },
      "IMP-5d389650": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t145-law-discovery-execution.md:1"
        ],
        "reason": "The new post-loop check is additive. Keep execution discovery checks on both manual and automatic acceptance."
      },
      "IMP-4814bb63": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t146-law-discovery-history.md:1"
        ],
        "reason": "Keep the evidence history reader and decision lineage separate from selection manifests and their Git ancestry walk."
      },
      "IMP-305a98db": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t147-law-discovery-nightly.md:1"
        ],
        "reason": "Nightly changes are confined to the regression and enforcement jobs. Preserve the separate read-only discovery report and artifacts."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t149-validator-runtime-telemetry.md:1"
        ],
        "reason": "Keep full-loop telemetry and failure accounting for publication errors. Do not record a successful run before evidence is durable."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t150-dependency-aware-test-selection.md:1"
        ],
        "reason": "Reuse exact enforcement IDs and normalized regression commands. The selector inventory and its classification are unchanged."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t151-shadow-validation.md:1"
        ],
        "reason": "Use the existing observation schema and promotion path for local misses. Preserve human resolution and append-only evidence ownership."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t152-validation-escalation.md:1"
        ],
        "reason": "Re-evaluate the existing decision and compare the full selection digest. Never promote a full or uncertain decision to targeted."
      },
      "IMP-3837483a": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t153-selective-acceptance.md:1"
        ],
        "reason": "Preserve the shipped OFF path, three-token full receipts, human activation and mandatory full gates. Extend provenance and rotation coverage."
      },
      "IMP-921841ec": {
        "status": "covered",
        "evidence": [
          "docs/cascade/05b-t156-selector-completeness-hardening.md:1"
        ],
        "reason": "Use reconciled IDs and selector digest without changing transport or classification. Re-run the frozen t156 oracle during execution."
      },
      "UNK-98b7732c": {
        "status": "scope_reviewed",
        "reason": "This shell and Python pack has no Gradle module map. Reviewed the local loop, staged hook, stop guard, automatic acceptance, farm and both workflow callers directly."
      },
      "UNK-c0ecd182": {
        "status": "scope_reviewed",
        "reason": "The cap truncates advisory text matches. Reviewed all twelve direct accepted specifications, both workflow files and both receipt consumers separately."
      }
    }
  }
}
```
