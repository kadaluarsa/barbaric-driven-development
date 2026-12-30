# Continuous law discovery

**Proposed series for review · 2026-12-27 · baseline a05b9e1**

The six [05b briefs](05b-briefs.md) below are ordered inputs to GENERATE. Each needs its own
reviewed spec, plan and frozen oracle. This document grants no approval, creates no law and starts no hop.

## Outcome

When a feature changes an assumption another feature relies on, show the human a concrete failure
sequence while the design is still cheap to change. Repeat the check when the implementation reveals
new behavior. Preserve evidence across slices so recurring failures can become permanent protections.

| Level | Slice | What becomes possible |
|---|---|---|
| 1 | [t142](#t142) | Require evidence of risk review before building |
| 1 | [t143](#t143) | Resolve critical proposals through a human decision and retain advisory proposals |
| 2 | [t144](#t144) | Trace the planned change to other features and their assumptions |
| 2 | [t145](#t145) | Reconcile that analysis with what actually shipped in the diff before acceptance |
| 3 | [t146](#t146) | Identify recurring risks across completed slices |
| 3 | [t147](#t147) | Surface those risks on a schedule and measure which ones were useful |

Build in table order. The first two slices are useful without a dependency graph or scheduled job.
All paths and commands introduced below are proposed interfaces. Keep installed packs and this repo in sync.

## Running example and decision rules

A debit succeeds, its response is lost, and a retry races a cancellation from another device.
Both workers observe an open job. Show the human the two writes, the existing coverage and the missing
assertion. A proposed property is “A logical job incurs at most one debit across retries.” A validator
would replay concurrent attempts and inspect ledger entries. Its red twin would disable deduplication
in an isolated fixture and must fail specifically on a duplicate debit. Neither command runs from a proposal.
Refund ordering is a separate question. An at-most-once debit does not prove at-most-once refund.

| Evidence | Required response |
|---|---|
| A signed law forbids the requested behavior | Name the law and conflicting step. Halt even if someone dismissed a similar risk. |
| An existing law covers the property but its test misses the interleaving | Cite the test gap and request human review of the existing law test. Do not duplicate the law. |
| A durable property is missing and a reachable failure risks money, access, irreversible loss or comparable harm | Critical proposal. Stop before crossing the edge. |
| A durable property is missing with bounded, recoverable impact | Advisory proposal. Keep it visible without blocking the edge. |
| The requirement applies only to this feature | Add a slice acceptance case or send back to GENERATE if the oracle is frozen. |
| No uncovered property found | Cite the interaction examined and explain the protection or why the interaction is unreachable. |

An agent reasons about meaning. Scripts check provenance, coverage of known inputs, decisions and freshness.
A green check cannot certify that the agent imagined every possible interleaving. Never reward proposal count.

## t142

### Level 1 · Review every new 05b design

Add a single discovery reader under `tests/lib/` exposed by `bash tests/discovery.sh review`.
Require a bounded, machine-readable section in the slice spec. Document it in the 05b authoring instructions.
Use one JSON object in a fenced block under the exact heading `## Law discovery`. Reject duplicate sections,
duplicate keys, unknown verdicts, empty fields, placeholders and references outside the repository.

Example for a synthetic fixture with no signed law and a single local formatting change

```json
{
  "version": 1,
  "slice": "format-receipt",
  "phase": "design",
  "examined": ["src/receipt.py:12", "tests/test_receipt.py:8"],
  "laws": [],
  "interaction": "Printing a receipt after a retry reads the stored total twice.",
  "verdict": "clear",
  "reason": "Both reads use the same immutable receipt. The formatter has no write path.",
  "findings": []
}
```

Resolve each reference to a tracked file and a real line in the reviewed snapshot. Require a specific
scenario, reason and at least one source, test or contract reference. A new product may cite its brief.
Validate cited law IDs against the envelope and all shards. An unreadable registry is an error.
Use verdicts `clear`, `covered`, `proposed`, `conflict`. Covered requires cited laws and protection evidence.
Clear and covered have no findings. Proposed requires findings. Conflict requires a law and conflicting step.
A conflict always wins, including in a mixed review. Each finding carries a stable subject key, severity,
property, failure sequence, impact, evidence, suggested check and red-twin strategy. Until t143, critical
findings require a signed covering law and revised review or a redesign. Never accept a typed approval.

Run the same check at GENERATE readiness and the actual transition, including manual git, Claude Stop
and autopilot. Validate the staged snapshot for git and the committed snapshot for automatic advancement.
A missing reader must not silently disable an installed gate. Keep send-back and cancellation available.
Activate prospectively for new 05b slices. Pin applicability at hop opening so old completed artifacts and
already open hops need no edits. Include clean install, upgrade and fixture migrations in the plan.

**Acceptance** — A valid zero-proposal review passes. Missing, copied from another slice, empty, dangling,
contradictory or unstaged-only evidence fails with the field and repair action. A real conflict blocks
even on a signed autopilot list. A prior accepted slice and a non-05b transition remain unchanged.

## t143

### Level 1 · Human decisions and proposal history

Add `bash tests/discovery.sh pending` to project findings from committed reviews and human decisions.
Use a separate append-only decision file under `docs/cascade/`. Reuse human ownership checks in git,
Claude and CI, including deletion, rewrite and rename protection. Do not store durable decisions in
`proposals.md` because rerunning `/barbar init` replaces it. No proposal receives a D-number automatically.

Group by subject and property. Bind a decision to a digest of the canonical finding including scope,
severity and evidence content. Keep every originating slice. Reject mismatched, stale or ambiguous decisions.
A human may link a signed law, request redesign, or explicitly decline a proposal with rationale and scope.
A law link must resolve and pass existing validator and twin requirements. Redesign keeps the edge blocked
until a revised review addresses the cause. A scoped decline resolves only that exact candidate. It cannot
waive a signed law, a failed test or a conflict. Advisory items remain pending until answered. Reopen on
material changes and show the delta. Make promotion a separate human signing action using the existing flow.

**Acceptance** — Replay the debit scenario twice. Show one pending property and both sources. A forged
approval fails. A signed matching decision unblocks only the matching candidate. Alter the failure path,
raise severity or introduce a contradictory law and the old decision no longer clears the edge. An advisory
alone allows progress. Re-running init preserves the decision history.

## t144

### Level 2 · Map planned interactions

Add `bash tests/discovery.sh impact --plan`. Read planned paths from the existing slice plan and use
the existing law parser, affected module mapping where available, accepted artifacts, prior specs,
locked decisions, regression commands and pending findings. Separate accepted evidence from drafts.
Do not infer acceptance from a filename. Never execute a command extracted from a document.

Emit stable, sorted rows with source location, relationship, target, confidence and reason. Distinguish
direct path matches, dependency edges and text hints. Include the base revision and input digest.
For each direct or dependency match require a disposition in the review keyed by row ID, explaining
coverage, a new finding or why it is unrelated. Hints are advisory. Missing maps, ambiguous status and
truncation must appear as unknowns with explicit manual scope review. Preserve full law selection when
mapping fails. A missing required input cannot yield a clean empty report.

**Acceptance** — In a synthetic multi-module repo, a retry plan reaches a ledger through a dependency,
a prior cancellation spec through a shared path and a regression test through its command. A same-word
unrelated document cannot force a proposal. An omitted direct match blocks. Cycles terminate, ordering is
stable, and a project without Gradle can complete with explicit scope evidence. Existing affected-law
selection gives identical results before and after installation.

## t145

### Level 2 · Review the final implementation

Add `bash tests/discovery.sh impact --diff` using the existing hop base and actual change set. Compare
planned and observed interactions, including deleted and renamed paths. Bind a separate execution review
to the design review digest, law and decision inputs, and the final diff content. Exclude only the review
itself and generated receipts from self-hashing. Never edit the frozen spec, oracle or existing law tests
to make the execution review pass. Allow the review path explicitly in the plan.

Show newly reached dependencies, changed assumptions and unexpected writes. Require a disposition for
each new interaction and an explicit check for new behavior inside planned files. Reuse t143 decisions.
If a new risk requires an acceptance change, preserve the evidence and send back. Gate EXECUTE acceptance
on current review evidence alongside the existing loop receipt. Keep iteration and recovery commands usable.
Manual, staged and automatic paths must agree on the tree being accepted.

**Acceptance** — A retry implementation adds a second debit inside an already planned file. A clean design
alone cannot pass. A new critical finding blocks acceptance even with a green loop. A post-review edit
invalidates evidence. A review-only edit avoids a digest cycle. A valid unchanged implementation passes
without a new proposal. Scope, frozen-oracle and loop failures still block independently.

## t146

### Level 3 · Find recurring risks offline

Add `bash tests/discovery.sh history --min 2` as a read-only report. Count distinct completed slices,
never attempts. Join committed review subjects, regression evidence, send-backs and available survivor
or incident references. Reuse the grouping conventions in `tests/patterns.sh` while keeping process lessons
separate from product properties. Do not require a developer's local decisions log for reproducible results.

Group by explicit subject and property first. Treat shared files, repeated test targets, high change frequency,
unpaired state transitions and incompatible historical decisions as leads with evidence, never proof.
For state pairs require explicit state and event labels from source evidence. Report absent labels as unknown.
Rank by impact then distinct slices then stable key. Print source revisions and locations, affected features,
a concrete question and existing coverage. Separate covered, dismissed, reopened and unresolved groups.
Show incomplete history explicitly. No network, model invocation, automatic signatures or gate changes.

**Acceptance** — Three attempts in one slice count once. Two slices sharing a property qualify. Two unrelated
properties in one busy file stay separate. Covered and unchanged declined items stay out of the action list.
New evidence reopens a candidate. Shallow history is visibly incomplete. Identical snapshots yield byte-identical
output with and without local logs. Neither the index nor the working tree changes.

## t147

### Level 3 · Deliver recurring findings and close the loop

Run t146 as a separate read-only job in the optional nightly workflow with sufficient git history.
Preserve the full law proof, matrix, join, exit status and permissions. Publish a bounded summary with
links to evidence and a full report artifact. Keep failures visible and distinct from an empty report.
No external messaging, paid inference, write tokens or automatic repository edits.

Expose the same local report at review time through an explicit command in the handover guidance.
During GENERATE, the agent inspects relevant leads, reconstructs the failure sequence, and either links
an existing protection, records a t143 proposal or explains insufficient evidence. Do not make nightly
availability a hop dependency. Keep bulky history out of the prompt and full loop. Report distinct leads,
reviewed leads, promotions, declines, reopened findings and oldest pending age with denominators and
unknowns. Compare subsequent recurrence by property and preserve zero denominators as unavailable.

**Acceptance** — Simulate a fresh checkout, missing history, empty results, oversized output, malicious
Markdown and a failed report. Escape untrusted text and publish only repository references and safe summaries.
An injected report failure remains visible without changing the law verdict. A later review can resolve a
lead without duplicating it. An installation without nightly retains the local command. The existing
nightly proof still sees every declared law exactly once.

## Verification and rollout

For each slice, freeze a failing fixture first in its own GENERATE hop. Prove both the intended success
and a counterexample on EXECUTE. Exercise installed copies as well as the source tree. Include
`bash tests/enforcement.sh` for gate changes, `bash tests/lint.sh` for pack consistency and
`bash tests/inv/D1_context_budget.sh --grow 400` for prompt changes. Preserve existing human ownership,
oracle, critique, divergence, affected-law and regression checks. No paid service or new runtime is required.

Review false positives after the first ten completed slices. Compare extra review time, duplicate proposals,
missed interactions caught during execution and repeated failures after promotion. Tune advisory grouping
separately from approval rules. Roll back a faulty slice through a reviewed revert, retaining all signed
laws, decisions and historical evidence.
