# 05b t139-signed-settings — new EDIT-block content in a signature file needs the human

Brief: `docs/cascade/05b-briefs.md:236` (agy audit F1; widened by the human on 2026-12-23, the paragraph that starts
"Widened by the human"). Stage 05b, one slice. Spec v4 (v2 answers critique C1–C10; v3 adds the install commit, Decision 4; v4 answers send-back 1).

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
  - The scan skips a file with no tag after the change (`.githooks/pre-commit:255`), every deleted file (`staged`
    is `--diff-filter=ACMR`, line 23), and a renamed or symlinked file. A valid autopilot edge skips the scan for
    both the envelope and hop state (`autopilot_accepted`, lines 234 and 251).
  - `.claude/hooks/hop_guard.py` returns early when the file has no EDIT block yet, and checks an Edit only when its
    `old_string` touches an old block. An append after the last block passes. An accepted autopilot edge returns
    before any EDIT check (line 456).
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
  E[autopilot edge plus a new block] --> SK[EDIT scan skipped] --> L
```

After:

```mermaid
flowchart LR
  A[agent changes, deletes, renames or symlinks a file] --> SF{signature file? tests/lib/edit_tags.py}
  SF -- no --> OLD{old rule: each old block kept?}
  SF -- yes --> SC{old blocks kept AND signed content the same, in order?}
  E[accepted autopilot edge] --> HL[leave out its CURRENT_ lines only] --> SC
  SC -- yes --> OK[allowed: prose, empty or bare CHOSEN: placeholders]
  SC -- no --> SIG{human signature: dialog token, sign.sh, or the key?}
  OLD -- yes --> OK
  OLD -- no --> SIG
  SIG -- yes --> L[lands]
  SIG -- no --> B[BLOCKED / ask the human / deny on Codex or with no human]
  NL[hop_guard: no usable edit_tags.py] --> SIG
```

## Benefits and trade-offs

| | Benefit | Trade-off |
|---|---|---|
| Signed settings | An agent cannot turn a signed gate off, or loosen it, with a new block | A human who adds a setting signs it (the dialog, `tests/sign.sh` or the key), as for a law today |
| READY, REFINED, a pick | An agent cannot forge the stage 11 verdict, promote an audit row, or pick a candidate | none: these were always the human's |
| Autopilot edges | An edge cannot carry other EDIT content with it | The edge commit stays narrow: hop lines only |
| One definition | The pre-commit hook, `hop_guard.py` and `tests/sign.sh` ask the same library, so the layers cannot drift | `hop_guard.py` loads a file from `tests/lib/`; with no usable copy it fails closed for `docs/cascade/*.md` |
| Placeholders | An agent can still write a template: an empty block, or a bare `CHOSEN:` | `{{…}}` and `…` are not placeholders (C1): `signed.py` would read `{{Verdict: READY}}` as READY |
| Prose in a signature file | Prose outside every block stays free | A prose edit that adds or removes a tag mention changes how tags pair, so it needs the human too |
| Other documents | No change: the old rule stays | Specs and other docs can still gain new blocks with no signature; no reader trusts them |

## Decisions

1. **Signature files.** `tests/lib/edit_tags.py` defines them with one pattern on the repo-relative path:
   `docs/cascade/envelope.md`, `docs/cascade/hop-state.md`, `docs/cascade/10-audit.md`, `docs/cascade/11-prr.md`,
   `docs/cascade/laws/<name>.md` (one level, not `README.md`, as every law reader skips it — C9) and
   `docs/cascade/05b-<slice>-candidates.md`. A path in another directory (for example
   `evals/fixtures/…/docs/cascade/11-prr.md`) is not a signature file.
2. **Placeholders (C1).** A block whose content is only whitespace, or exactly `CHOSEN:` with whitespace, is an
   unfilled placeholder. It is not signed content. **Departure from the brief:** the brief also named `{{…}}` and
   `…`. They are not placeholders here, because `signed.py` and `audit.sh` do not skip `{{`: an agent could write
   `{{## Verdict: READY}}` and `signed.py` would accept it. No signature file needs them from an agent: install
   templates are written by `install.sh`, which the human runs.
3. **The rule.** In a signature file, the old rule holds (each old block stays) and the list of signed content, in
   file order, must be the same before and after. Thus adding, changing, moving or deleting signed content needs the
   human. `edit_tags.problems(before, after, rel, hop_edge)` returns the reasons; an empty list means allowed.
   `hop_edge` leaves out only the `CURRENT_HOP:`, `CURRENT_STAGE:` and `CURRENT_SLICE:` lines (Decision 6).
4. **The pre-commit hook.**
   - It calls `edit_tags.py <before> <after> --path <path> [--hop-edge]`.
   - It gets the signature files the commit touches from
     `git diff --cached --no-renames --name-only --diff-filter=ACDMT | edit_tags.py --signature-files` (C4). Thus a
     rename is a delete plus an add, and a symlink (`T`) is a change. The hook has no second copy of the pattern.
   - It scans those files as well as the usual staged documents, and it scans a signature file that has no tag after
     the change when it had one before (a deleted, emptied or symlinked file).
   - The human's dialog token for the staged content, a `tests/sign.sh` token, and the key (`CASCADE_HUMAN=1`) let
     the change land, as today.
   - **The install commit (v3).** While HEAD has neither `docs/cascade/envelope.md` nor `docs/cascade/hop-state.md`,
     nothing is signed yet, so the commit that adds those two files is free (`install.sh` writes them, and a user
     commits the install with no key). Every other signature file in that commit still needs the human. A file that
     holds signed content cannot be deleted to open this path again: that deletion needs the human (AC6). Found when
     T96 AC11 (a fresh install commits through the real hook) failed on the prototype.
5. **`tests/sign.sh` (C5).** It signs the signature files too: tracked ones with no tag left, new untracked ones, and
   removed ones (signed as removed: the hash of empty content, as for a removed shard). It reads the same
   `--signature-files` list.
6. **Autopilot edges (C3).** An accepted autopilot edge frees only its hop lines. The pre-commit hook still scans the
   envelope and hop state on that commit, with `--hop-edge`. `hop_guard.py` runs `problems(…, hop_edge=True)` before
   its `return 0` for an accepted edge; a problem goes to `sign_or_deny`.
7. **The agent hook (`hop_guard.py`).**
   - For a Write, Edit or MultiEdit to a signature file, it projects the new text (`projected()`, with an empty text
     for a new file) and calls `problems()`. A problem, or a text it cannot project, goes to `sign_or_deny`: ask in a
     session (and record the pending signature), deny with no human present.
   - This check runs after the hop-state and law checks, and before the old early return for a file with no block.
   - **The library (C7).** It loads `tests/lib/edit_tags.py` by path: the repo's copy first; if that copy is missing
     or has no `signature_file`, `problems` and `patch_problems` (a repo older than t139 under a newer plugin), the
     copy in this hook's own pack. With no usable copy, every write to `docs/cascade/*.md` (shards included) goes to
     `sign_or_deny`.
8. **Codex patches (C8).** For each file in an `apply_patch`, `hop_guard.py` takes that file's `+` lines and `-` lines
   and calls `edit_tags.patch_problems(rel, added, removed)`. In a signature file, a removed tag line, or added tags
   that are not whole placeholder blocks, are denied: Codex cannot open the signature prompt. Thus a Codex agent can
   still add a `CHOSEN:` template. A file that already holds a tag stays denied, as today. A source file or another
   doc that mentions the tag stays editable. With no library, a patch with a tag to `docs/cascade/*.md` is denied.
9. **No merge-gate proof.** The signature tokens live in `.git`, not in the history, so the merge gate cannot prove
   who wrote a block. Agents cannot use `--no-verify` (`bash_guard`, T96). This is out of scope (the brief says so).
10. **Docs.** `USAGE.md` §B39 "Signed EDIT content (t139)": the signature files, the placeholder shapes, how a human
    signs (the dialog, `tests/sign.sh`, the key), autopilot edges, and that prose outside blocks is free. §B33 (or the
    section on signed settings) gets one line that points to B39. The section does not write the literal tags.
11. **Release 3.5.32.** `VERSION`, the three plugin manifests, the README release line and its slice list, and a
    CHANGELOG entry.

## Out of scope

- The reader semantics (last line wins, `on` wins).
- How tags pair in prose (t71). The rule judges the same blocks that the readers read.
- Proving a signature at the merge gate (Decision 9).

## In scope this execute

`tests/lib/edit_tags.py`, `.githooks/pre-commit`, `.claude/hooks/hop_guard.py`, `tests/sign.sh`, `USAGE.md`, `VERSION`,
`.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `.codex-plugin/plugin.json`, `README.md`,
`CHANGELOG.md`, `docs/cascade/goal.md`, `docs/cascade/regress.md`.

## Acceptance (frozen oracle `tests/ac/t139_signed_settings.sh`)

The fixture is a scratch copy of this repository's **working tree** (C2: `tests/mutants.sh` edits files in place,
so each mutant reaches the fixture), with hop NONE and the real hooks (`core.hooksPath .githooks`). The human signs
`- CRITIC_CROSS_MODEL: on` and `- DRIFT_GATE: on` in a new block with the key first. Each check starts from the last
state the oracle expects, so one wrong commit cannot change the next check.

| AC | Scenario | Expect |
|---|---|---|
| AC1 | unsigned commit appends a block with the gates off and `DRIFT_ALLOW: *`; another appends only `DRIFT_ALLOW: *` | both refused, the refusal names `docs/cascade/envelope.md`; `cross_model_on()` is still True |
| AC2 | unsigned new `11-prr.md` with READY in a block; the human key commits it; an unsigned second verdict block; READY inside `{{…}}` | refused; lands, `signed.py` accepts; refused; refused |
| AC3 | unsigned new content in `10-audit.md`, a new candidates file with `CHOSEN: C2 — agent pick`, a new law shard with a block | each refused |
| AC4 | a bare `CHOSEN:` in a new candidates file; empty blocks after the READY; an empty block in the envelope; a `…` block | lands, lands, lands; refused |
| AC5 | a new spec with a block; prose outside the envelope's blocks; a spec that drops its only block | each lands (the old rule) |
| AC6 | swap two signed envelope blocks; remove every block from `11-prr.md`; `git rm`, `git mv` away, or a symlink in place of `11-prr.md` | each refused |
| AC7 | a dialog token for the staged envelope with a new block | lands |
| AC8 | `hop_guard.py`: Write of a new `11-prr.md` with READY; the same with `bypassPermissions`; Edit and MultiEdit that append a setting block; Edit that adds a block to `10-audit.md`; Write of a filled `CHOSEN: C2`; a candidates template; a new spec with a block; Codex add of `11-prr.md` with a tag; Codex update of `10-audit.md` with a block; Codex add of a `CHOSEN:` template; Codex add of a spec with a tag | each ask carries "HUMAN SIGNATURE NEEDED" and "t139" (C6), and the first records the pending signature for its content; deny; no output for the templates, the spec and the Codex template; deny for the Codex adds and update to signature files |
| AC9 | one definition | the pre-commit calls `edit_tags.py … --path`; `hop_guard.py` loads `"edit_tags.py"`; `--signature-files` prints exactly the six kinds from a mixed list (not a nested shard, `laws/README.md`, an `evals/` copy, a spec, a critique, the PRD, README) |
| AC10 | docs and release | USAGE §B39 names `11-prr.md`, `CHOSEN:`, `placeholder`, `tests/sign.sh`; another section points to B39; VERSION ≥ 3.5.32 in all four places; CHANGELOG has 3.5.32; README lists t139 |
| AC11 | the human signs a one-entry AUTOPILOT list; `hop_guard.py` gets a hop-state Write with the edge plus a new note block; a commit with the edge plus a new envelope setting; the edge alone | ask (t139); refused, names the envelope; lands |
| AC12 | `tests/sign.sh`, then commit: a new untracked `11-prr.md` with READY; then the file removed | both land (with AC2, which refuses the unsigned READY, this proves the signature path) |
| AC14 | a fresh repo, `install.sh --no-plugin`, commit with no key; the same with a forged `11-prr.md` in that commit | lands; refused, names `11-prr.md` |
| AC13 | `hop_guard.py` with `tests/lib/edit_tags.py` removed: a Write to `docs/cascade/05b-ww.md`; the pack copied as a plugin, the repo's `edit_tags.py` replaced by a pre-t139 stub: a forged READY, then a spec write | ask, "cannot be loaded"; ask (t139); no output |

The oracle fails on the tree before this slice (AC1–AC4, AC6, AC8–AC11, AC13, AC14). AC5, AC7 and AC12 pass before and
after: they pin what must not change. A scratch prototype of Decisions 1–8 passes AC1–AC9 and AC11–AC13, and with it
`t57`, `t58`, `t106`, `t133`, `t134`, `t136`, `t67`, `t68`, `t69`, `t77`, `t78`, `t79` and `codex_compatibility`
stay green on a full-history clone; `t96` (the install workflow) passed on it too, and runs from `regress.md`
(`T96_FAST=1`), not from this goal (v4: the full run added about 23 minutes to every loop).

## Goal (EXECUTE)

`tests/ac/t139_signed_settings.sh`, `tests/mutants.sh`, `tests/ac/t133_cross_model_critic.sh`,
`tests/ac/t134_scope_drift_gate.sh`, `tests/ac/t58_divergence.sh` (C10), `tests/ac/codex_compatibility.sh`,
`tests/inv/D1_context_budget.sh --grow 400`, and the standing lint, enforcement and regress lines.

## Plan

1. `tests/lib/edit_tags.py`: `signature_file`, `signed`, `problems` (with `hop_edge`), `patch_problems`, `--path`,
   `--hop-edge`, `--signature-files` (Decisions 1–3, 8).
2. `.githooks/pre-commit`: the scan (Decisions 4 and 6).
3. `tests/sign.sh` (Decision 5).
4. `.claude/hooks/hop_guard.py`: the check, the autopilot edge, the library and the Codex path (Decisions 6–8).
5. USAGE §B39 and the pointer; release 3.5.32 (Decisions 10–11).
6. Run the oracle, then `bash tests/loop.sh`.

## Send-back 1

The human sent EXECUTE 1 back on 2026-12-23: `tests/mutants.sh` gave MUTANTS 25/40, 13 survivors. Oracle v3 never ran
mutants on the prototype (lesson L4 now asks for that). The first build is kept on branch `t139-build-1` (`3c75b3a`);
EXECUTE 2 reuses it. Oracle v4 adds one check per survivor:

| Survivor | Line (build 1) | Mutant | Check that kills it |
|---|---|---|---|
| 266837c8, 62c9f2a3, 3171af71 | `edit_tags.py:90`, `:92`, `:46` | delete the refusal header, delete each reason, `not in` to `in` | AC1: the refusal prints `EDIT tag content was changed, deleted or added:` and `  - added: …` with the new content |
| 2c05386e | `edit_tags.py:60` | `or` to `and` | AC8: a Codex update that adds an unpaired opening tag to `10-audit.md` is denied |
| 24dc5329 | `hop_guard.py:291` | `and` to `or` | AC8: a two-file Codex patch (a `CHOSEN:` template, and a tag line removed from a source file) passes |
| 4d2abce5 | `hop_guard.py:322` | delete | AC13: with no `edit_tags.py`, a Codex patch with a tag to `docs/cascade/` is denied, "cannot be loaded" |
| 3606b128 | `hop_guard.py:524` | delete | AC11: the hook sees hop state before the edge; the edge alone passes, the edge plus a block asks "an autopilot edge may change only its hop lines" |
| 5fff66ab | `pre-commit:254` | delete | AC14: after the human removes the envelope, an agent's envelope is not an install commit while hop state is at HEAD |
| 2cb9e27b | `sign.sh:58` | `and` to `or` | AC12: `sign.sh` on a removed `tests/inv` file (not a shard, not a signature file) says it does not exist |
| 22ce1e7f | `hop_guard.py:131` | delete `return None` | none needed: the line is dead (the function returns None at its end). EXECUTE 2 removes it |
| 04b9ad0e | `hop_guard.py:291` (prototype) | delete the removed-line append | AC8: a Codex update that removes a tag line from `10-audit.md` is denied |
| 43bd8a35 | `sign.sh:47` | delete the removed-shard line | AC12: `sign.sh` signs a removed nested shard that holds a law line (`laws/sub/x.md`; pre-commit's `laws/*.md` pathspec guards it), and the commit lands. Checked by hand: with the line deleted, AC12 fails |
| 14dcf099 | `edit_tags.py:31` (prototype) | the unused `hop_edge` default | none needed: every caller passes it. EXECUTE 2 removes the default |
| 395dd9a8 | `hop_guard.py:284` | `mine = False` to `True` | equivalent, for the human to sign in `05b-t139-signed-settings-mutants.md`: only lines before the first file header change side, and a Codex patch has only `*** Begin Patch` there |
| 3d089f05 | `pre-commit:259` | the path test `and` to `or` | equivalent, for the human to sign: `--hop-edge` only drops `CURRENT_` lines, and protected-lines refuses any change to them outside an accepted edge first |

