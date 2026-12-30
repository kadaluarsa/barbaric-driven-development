# Stage 05b — T142 law discovery review — SPEC

Story T142 ([brief](05b-briefs.md#L164), no separate PRD ID). Before I approve a build I want
the agent to show one interaction that might break, where it looked and why existing protections
suffice or a new property matters. [Series](law-discovery-spec.md#t142) · [Plan](plans/05b-t142-law-discovery-review.md).

## Before vs after

Today the human-owned git transition can pass without any domain review. The two readiness
callers skip absent scripts. Neither verifies a risk scenario.

```mermaid
flowchart LR
  Spec --> Readiness[Critique, divergence, oracle] --> Stop
  Readiness --> Autopilot
  Signed[Human signature] --> Git
  Autopilot --> Git
```

After T142 all paths call one reader. Authorization and existing checks remain independent.

```mermaid
flowchart LR
  Worktree --> W[CLI and Stop review]
  HEAD --> H[Autopilot review]
  Index --> I[Pre-commit review against HEAD opening]
  W -->|valid or n/a| Stop[Return to CLI or Stop gates]
  H -->|valid or n/a| Auto[Continue autopilot gates]
  I -->|valid or n/a| Git[Continue ownership checks]
  W & H & I -->|invalid, critical or conflict| Block[Explain and stop]
  NA[Non-05b or legacy opening] -. n/a .-> W & H & I
  Cancel[Cancellation or send-back] -. n/a .-> Git
```

## Benefits and trade-offs

| Benefit | Cost or limitation |
|---|---|
| A justified zero is allowed. | Reviewers must still judge meaning and completeness. |
| Unstaged corrections cannot approve staged mistakes. | Automatic edges require the design committed first. |
| One local check works without a model service. | Evidence lines may need updates when files move. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t142-law-discovery-review",
  "phase": "design",
  "examined": [".githooks/pre-commit:230", "tests/lib/autopilot.py:289", ".claude/hooks/stop_guard.py:378", "docs/cascade/laws/context.md:6"],
  "laws": ["D1"],
  "interaction": "An agent repairs a missing review only in its working copy while git accepts an older staged design.",
  "verdict": "clear",
  "reason": "Independent index validation rejects the stale review. This is a slice acceptance case. The existing prompt budget remains sufficient because no review content enters the prompt hook.",
  "findings": []
}
```

## Contract

1. On every new 05b GENERATE, instruct the author to inspect cross-feature interactions, consider
   retries and state changes, compare against signed laws and cite protection or a counterexample.
   Use the exact section above once in the named spec, outside other fences. One JSON fence,
   UTF-8, at most 16 KiB of JSON. Reject duplicate keys, unknown fields, wrong types (including
   boolean version), missing values, blank strings and whole-value placeholders TODO, TBD, N/A,
   UNKNOWN or template braces. Require version 1, exact slug, design phase, nonempty interaction
   and reason, nonempty examined array and unique law IDs. No proposal quota.
2. Resolve every examined or finding reference as a repository-relative tracked regular UTF-8
   file and positive existing line. Reject absolute paths, parent segments, symlink components,
   submodules, deleted or untracked targets. Read only the selected snapshot. Parse the envelope
   and shards together via tests/lib/laws.py. Missing envelope, duplicate IDs, unreadable
   registry or unknown/inactive citations fail. Empty registry is legitimate.
3. Clear and covered require empty findings. Covered and conflict require at least one
   in-force law ID. Conflict always blocks. The author and critic judge whether clear leaves
   no uncovered risk, whether examined and reason show how the cited protection covers the
   interaction, and whether a conflict identifies the offending step in interaction.
   The reader validates fields and references. Proposed requires nonempty findings.
   Each has unique subject, severity (advisory or critical), property, sequence, impact,
   evidence (same rules as examined), check and twin strings. Treat these as inert text.
   Advisory passes. Any critical finding blocks until redesign or a revised review citing a
   signed covering law. Never infer approval from text. T142 cannot decide semantic truth.
4. Run `bash tests/discovery.sh review` against the working tree for author feedback and Stop.
   Return zero with PASS, otherwise nonzero with FAIL, discovery, the field or cause and a
   repair action on one line, e.g. `FAIL discovery examined — fix: cite a tracked line`.
   Preserve this format through callers, including absent scripts. Outside applicable hops print an explicit n/a. At automatic readiness read
   HEAD. At pre-commit compare HEAD hop to staged state before any signature shortcut and
   validate the index for entry to 05b EXECUTE from its matching GENERATE. Reject mismatched or
   skipped openings for new installs. No gate on ordinary commits, cancellation or send-back.
   Never trust the post-transition hop to decide whether review is due.
5. Determine rollout at the committed GENERATE opening on first-parent history, using the
   actual state tuple across edits, including pre-split envelopes. A pack shipping discovery
   at opening (tracked wrapper or discovery marker in the tracked pre-commit hook) requires
   it even if a reader disappears later. A demonstrably older opening stays exempt on upgrade.
   A new opening after send-back is checked. Unknown history in a current install fails with
   recovery instructions. No environment opt-out. Missing wrapper, module or failed subprocess
   must block due edges including Stop and autopilot. No retroactive rewrite of accepted specs.

The author and independent critic must check for omitted or misclassified conflicts and cite
the affected law and scenario. A recognized conflict requires a halt, including unattended runs.
Record it as conflict until resolved. The human judges disputed interpretations. A pre-signed
list delegates that review to the agents until a halt. Detection of undeclared conflicts remains
fallible. Include the discovery section explicitly in the 05b critic instructions.

## Acceptance criteria

| ID | Observable evidence in tests/ac/t142_discovery.sh |
|---|---|
| AC1 | Installed review passes clear and covered. Missing or unknown fields, duplicate keys, malformed or oversized JSON, boolean version and wrong-slice evidence fails by field. |
| AC2 | Shard lookup succeeds. Unknown or inactive IDs, duplicate declarations, out-of-range or signed line numbers, traversal and symlinks fail. |
| AC3 | Advisory succeeds without running its text. Duplicate subjects, invalid evidence, missing twin, contradiction, conflict and critical fail. |
| AC4 | Stop and autopilot reject missing evidence. A working-only repair cannot clear HEAD. A committed repair passes even when unrelated gate scripts are absent. |
| AC5 | The hook refuses invalid staged contents or indexed symlinks even with a valid HEAD and working copy. A clean edge passes. A different slice requires its own committed GENERATE opening. |
| AC6 | Missing reader blocks readiness. Non-05b returns n/a. An older opening survives an upgrade. A current hook at opening requires review even if the wrapper is restored later. A fresh opening and a direct same-slice EXECUTE to GENERATE send-back require review. A shallow clone hiding the opening fails until history is fetched. Cancellation stays available through ownership checks if the module is unavailable. |
| AC7 | On a manual edge, rejection precedes the authorization boundary. A valid review still reaches ownership checks. |
| AC8 | An unsupported CLI option, a JSON fence outside the section and a non-JSON fence inside it each fail with a diagnostic. |

## Exclusions

No law, signing, decision history, dependency inference, EXECUTE acceptance review, prompt
payload or historical scan changes. No paid model, new dependency or claim of semantic proof.
