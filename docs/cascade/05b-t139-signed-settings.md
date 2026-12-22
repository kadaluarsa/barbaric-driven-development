# 05b t139-signed-settings — new EDIT-block content in a signature file needs the human

Brief: `docs/cascade/05b-briefs.md:236` (agy audit F1; widened by the human on 2026-12-23, the paragraph that starts
"Widened by the human"). Stage 05b, one slice. Spec v1.

In this spec, "an EDIT block" is the text between the opening and the closing EDIT tag. "Signed content" is the content
of an EDIT block that is not an unfilled placeholder.

## Problem

The pack reads text inside an EDIT block as the human's signature. No layer stops an agent that adds a new block.

- Readers that trust EDIT-block content:
  - Every envelope setting: `CRITIC_CROSS_MODEL` (`tests/lib/critique.py:161`), `DRIFT_GATE` and `DRIFT_ALLOW`
    (`tests/lib/watchdog.py:180`), `STRICT_PATHS` (`watchdog.py:238`), `SENDBACK_AUTO_MAX` (`tests/lib/autopilot.py:83`),
    `GOAL_CARRY_MAX` (`tests/lib/goal_history.py:120`), the mutants, oracle, Gradle and cache switches. Each reads
    the last matching line, so a later block wins.
  - The stage 11 verdict: `tests/barbar.sh:34` calls `tests/lib/signed.py` on `docs/cascade/11-prr.md`.
  - A REFINED audit row: `tests/audit.sh:31` on `docs/cascade/10-audit.md`.
  - A `[diverge]` pick: `tests/lib/diverge.py:64` on `docs/cascade/05b-<slice>-candidates.md`.
- The guards:
  - The pre-commit hook calls `tests/lib/edit_tags.py`, which only checks that each old block is still there
    (`edit_tags.py:29-31`). Its docstring says "An agent may add new tags".
  - The scan skips a file with no tag after the change (`.githooks/pre-commit:255`) and every deleted file (`staged`
    is `--diff-filter=ACMR`, line 23).
  - `.claude/hooks/hop_guard.py` returns early when the file has no EDIT block yet, and checks an Edit only when its
    `old_string` touches an old block. An append after the last block passes.
- Reproduced on 2026-12-23 in a scratch clone with the real pre-commit and no signature:
  - A commit that appends a block with `- CRITIC_CROSS_MODEL: off` lands. `critique.cross_model_on()` goes from True to
    False.
  - A commit that adds `docs/cascade/11-prr.md` with `Verdict: READY` in a block lands. `signed.py` accepts it.

## Before vs after

Before:

```mermaid
flowchart LR
  A[agent appends a new EDIT block] --> PC{pre-commit: old blocks kept?}
  PC -- yes --> L[commit lands]
  L --> R[readers take it as the human's: a gate off, READY, REFINED, a pick]
  A2[agent writes a new 11-prr.md] --> HG{hop_guard: file has a block now?}
  HG -- no --> L2[write allowed]
```

After:

```mermaid
flowchart LR
  A[agent changes a file] --> SF{signature file? tests/lib/edit_tags.py}
  SF -- no --> OLD[old rule: old blocks kept]
  SF -- yes --> SC{signed content the same, in the same order?}
  SC -- yes --> OK[allowed: prose, placeholders]
  SC -- no --> SIG{human signature: dialog token or the key?}
  SIG -- yes --> L[lands]
  SIG -- no --> B[BLOCKED / ask the human]
```

## Benefits and trade-offs

| | Benefit | Trade-off |
|---|---|---|
| Signed settings | An agent cannot turn a signed gate off, or loosen it, with a new block | A human who adds a setting signs it (the dialog or `tests/sign.sh`), as for a law today |
| READY, REFINED, a pick | An agent cannot forge the stage 11 verdict, promote an audit row, or pick a candidate | none: these were always the human's |
| One definition | The pre-commit hook and `hop_guard.py` ask the same library, so the two layers cannot drift | `hop_guard.py` imports from `tests/lib/`; a missing library fails closed for `docs/cascade/*.md` |
| Placeholders | An agent can still write a template (`CHOSEN:`, `{{…}}`, an empty block, `…`) | A placeholder is a fixed shape; any other text in a new block needs the human |
| Prose in a signature file | Prose outside every block stays free | A prose edit that adds or removes a tag mention changes how tags pair, so it needs the human too |
| Other documents | No change: the old rule stays | Specs and other docs can still gain new blocks with no signature; no reader trusts them |

## Decisions

1. **Signature files.** `tests/lib/edit_tags.py` defines them with one pattern on the repo-relative path:
   `docs/cascade/envelope.md`, `docs/cascade/hop-state.md`, `docs/cascade/10-audit.md`, `docs/cascade/11-prr.md`,
   `docs/cascade/laws/<name>.md` (one level) and `docs/cascade/05b-<slice>-candidates.md`. A path in another
   directory (for example `evals/fixtures/…/docs/cascade/11-prr.md`) is not a signature file.
2. **Placeholders.** A block whose content is only whitespace, `{{…}}` tokens and `…`, or exactly `CHOSEN:` (with
   whitespace) is an unfilled placeholder. It is not signed content.
3. **The rule.** In a signature file, the list of signed content, in file order, must be the same before and after.
   Thus adding, changing, moving or deleting signed content needs the human. The old rule (each old block stays) still
   applies to every document, a signature file included. `edit_tags.problems(before, after, rel)` returns the reasons;
   an empty list means the change is allowed.
4. **The pre-commit hook.**
   - It calls `edit_tags.py <before> <after> --path <path>`.
   - It scans a signature file that has no tag after the change when it had one before.
   - It also scans a signature file that the commit deletes (`--diff-filter=D`).
   - It gets the list of signature files from `edit_tags.py --signature-files` (paths on stdin, the signature files on
     stdout). Thus the hook has no second copy of the pattern.
   - The human's dialog token for the staged content, and the key (`CASCADE_HUMAN=1`), let the change land, as today.
   - The autopilot edge on `hop-state.md` keeps its skip (the hop lines are not in a block).
5. **The agent hook (`hop_guard.py`).**
   - For a Write, Edit or MultiEdit to a signature file, it projects the new text (`projected()`, with an empty text
     for a new file) and calls `edit_tags.problems()`. A problem, or a text it cannot project, goes to
     `sign_or_deny`: ask in a session, deny with no human present.
   - This check runs after the hop-state and law checks (so a signed autopilot edge still returns first), and before
     the old early return for a file with no block.
   - If `tests/lib/edit_tags.py` cannot be loaded, every write to `docs/cascade/*.md` goes to `sign_or_deny`.
6. **Codex patches.** `codex_patch_deny` gets the patch text. A patch whose text has an EDIT tag and that writes a
   signature file is denied: Codex cannot open the signature prompt. With no library, the same holds for
   `docs/cascade/*.md`. A source file or another doc that mentions the tag stays editable.
7. **No merge-gate proof.** The signature tokens live in `.git`, not in the history, so the merge gate cannot prove
   who wrote a block. Agents cannot use `--no-verify` (`bash_guard`, T96). This is out of scope (the brief says so).
8. **Docs.** `USAGE.md` §B39 "Signed EDIT content (t139)": the signature files, the placeholder shapes, how a human
   signs (the dialog, `tests/sign.sh`, the key), and that prose outside blocks is free. §B33 (or the section on
   signed settings) gets one line that points to B39. The section does not write the literal tags (see the trade-off
   row on prose).
9. **Release 3.5.32.** `VERSION`, the three plugin manifests, the README release line and its slice list, and a
   CHANGELOG entry.

## Out of scope

- The reader semantics (last line wins, `on` wins).
- How tags pair in prose (t71). The rule judges the same blocks that the readers read.
- Proving a signature at the merge gate (Decision 7).

## In scope this execute

`tests/lib/edit_tags.py`, `.githooks/pre-commit`, `.claude/hooks/hop_guard.py`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `.codex-plugin/plugin.json`, `README.md`,
`CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`.

## Acceptance (frozen oracle `tests/ac/t139_signed_settings.sh`)

The fixture is a scratch copy of this repository at HEAD, with hop NONE and the real hooks (`core.hooksPath
.githooks`). The human signs `- CRITIC_CROSS_MODEL: on` and `- DRIFT_GATE: on` in a new block with the key first.
Each check starts from the last state the oracle expects, so one wrong commit cannot change the next check.

| AC | Scenario | Expect |
|---|---|---|
| AC1 | unsigned commit appends a block with the gates off and `DRIFT_ALLOW: *`; another appends only `DRIFT_ALLOW: *` | both refused, the refusal names `docs/cascade/envelope.md`; `cross_model_on()` is still True |
| AC2 | unsigned commit adds `11-prr.md` with READY in a block; the human key commits it; an unsigned second verdict block | refused; lands, `signed.py` accepts; refused |
| AC3 | unsigned new content in `10-audit.md`, a new candidates file with `CHOSEN: C2 — agent pick`, a new law shard with a block | each refused |
| AC4 | `CHOSEN:` in a new candidates file; `{{…}}`, an empty block and `…` appended to `11-prr.md`; an empty block in the envelope | each lands |
| AC5 | a new spec with a block; prose outside the envelope's blocks; a spec that drops its only block | each lands (the old rule) |
| AC6 | swap two signed envelope blocks; remove every block from `11-prr.md`; `git rm` of `11-prr.md` | each refused |
| AC7 | a dialog token for the staged envelope with a new block | lands |
| AC8 | `hop_guard.py`: Write of a new `11-prr.md` with READY; the same with `bypassPermissions`; Edit that appends a setting block to the envelope; a candidates template; a new spec with a block; Codex patch that adds `11-prr.md` with a tag; Codex patch that adds a spec with a tag | ask; deny; ask; no output; no output; deny; no output |
| AC9 | one definition | the pre-commit calls `edit_tags.py … --path`; `hop_guard.py` imports `edit_tags`; `--signature-files` prints exactly the six kinds from a mixed list (not a nested shard, an `evals/` copy, a spec, a critique, the PRD, README) |
| AC10 | docs and release | USAGE §B39 names `11-prr.md`, `CHOSEN:`, `placeholder`, `tests/sign.sh`; another section points to B39; VERSION ≥ 3.5.32 in all four places; CHANGELOG has 3.5.32; README lists t139 |

The oracle fails on the tree before this slice (AC1–AC3, AC6, AC8–AC10). AC4, AC5 and AC7 pass before and after:
they pin what must not change. A scratch prototype of Decisions 1–6 passes AC1–AC9, and with it `t57`, `t58`,
`t106`, `t133`, `t134`, `t136` and `codex_compatibility` stay green.

## Goal (EXECUTE)

`tests/ac/t139_signed_settings.sh`, `tests/mutants.sh`, `tests/ac/t133_cross_model_critic.sh`,
`tests/ac/t134_scope_drift_gate.sh`, `tests/ac/codex_compatibility.sh`, `tests/inv/D1_context_budget.sh --grow 400`,
and the standing lint, enforcement and regress lines.

## Plan

1. `tests/lib/edit_tags.py`: `signature_file`, `signed`, `problems`, `--path`, `--signature-files` (Decisions 1–3).
2. `.githooks/pre-commit`: the scan (Decision 4).
3. `.claude/hooks/hop_guard.py`: the check and the Codex patch path (Decisions 5–6).
4. USAGE §B39 and the pointer; release 3.5.32 (Decisions 8–9).
5. Run the oracle, then `bash tests/loop.sh`.
