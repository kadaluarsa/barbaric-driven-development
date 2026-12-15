# 05b Critique — `t126-brief-line-wrap`

Independent spec critic (fresh read-only subagent, 2026-12-16). Rows below are the critic's words, verbatim.

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | The problem is real, and the brief does not conflict with D1 or with a locked decision: seam.py does not change, and the envelope has `None` locked. But the stated cause is incomplete. The two lines this slice wraps (t123, t124) got no send-back. An agent wrote them long in a t121 EXECUTE commit. Fix (c) covers only send-back notes. The paths that write a new brief still ask for one line: "append it", and "one-paragraph brief". Lint finds the line only later, at the farm or at push. | `git log --format='%h %s' -S "t123-oracle-kill-map:" -- docs/cascade/05b-briefs.md` → `7416216 t121 EXECUTE round 2`; `.claude/commands/barbar.md:6` "append it to `docs/cascade/05b-briefs.md`"; `USAGE.md:688` "write a one-paragraph brief" |
| C2 | low | The archive is out of scope. But `/barbar` says to write a send-back note under an archived brief, and the archive has the longest lines (t121 is 6106 characters). Nothing checks a line there, and an agent that writes the note cannot read the end of the line. | `.claude/commands/barbar.md:64-65` "if the slice's brief is in `05b-briefs-archive.md`, write the reason under it there"; `awk 'length($0)>1800' docs/cascade/05b-briefs-archive.md \| wc -l` → 7 |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | high | R4.1, R4.2 and R4.4 add text to two existing lines of the pipeline doc. t102 AC4 is a REGRESS line, and it fails on any changed or removed line since 5b26e2c. I built the spec as written in a scratch clone. The committed oracle printed `T126 AC all PASS`, but t102 printed `FAIL AC4 … 2 deleted line(s)`. The oracle file on disk was edited after c31ccc1 and is not committed. AC5 now asks for a new bullet and no changed line. That contradicts R4.4 and the D1 paragraph ("goes on existing lines"). Its sha no longer matches the manifest. | `tests/ac/t102_doc_disclosure.sh:167-168`; `docs/cascade/regress.md:78`; spec `:26` and `:110`; `shasum -a 256 tests/ac/t126_brief_line_wrap.sh` → `1da8426…` vs `docs/cascade/05b-t126-brief-line-wrap.oracle:2` `ebdf637…` |
| C4 | medium | The after diagram and Evidence limits say pre-push goes red. Pre-push runs lint with `CASCADE_FAST=1`, and the oracle unsets CASCADE_FAST, so fast mode is never run. I tested a lint that skips the check in fast mode (`[[ -n "${CASCADE_FAST:-}" ]] \|\| bash …/briefs.sh lines \|\| fail=1`). It passed the whole oracle. | `tests/ac/t126_brief_line_wrap.sh:20`; `.githooks/pre-push:22`; spec `:68`, `:179` |
| C5 | medium | Lint goes red in every product that has a brief line over 1800 characters, after the upgrade and with no product change. That blocks pre-push and CI. The spec takes this as "Default taken" and does not ask the human. | spec `:47-48`; `install.sh:98` (ships every `tests/*.sh`); `tests/barbar.sh:82-83`; `.githooks/pre-push:24-26` |
| C6 | medium | AC3 pins the exact words of two other slices' briefs (t123 and t124). After acceptance the oracle becomes a REGRESS line, and only the human can remove one. If a human later edits either brief before its own GENERATE, t126 fails for a reason that has nothing to do with t126. | `tests/ac/t126_brief_line_wrap.sh:137-157`; `AGENTS.md:76`; `tail -3 docs/cascade/regress.md` |
| C7 | low | R1.1 says a long line outside any brief prints `(not a brief)`. No check covers this: AC1 (g) checks only `:3:` and the line count. I tested a build that charges such a line to the brief above it. It passed the whole oracle. | `tests/ac/t126_brief_line_wrap.sh:89-92`; spec `:88` |
| C8 | low | R3 asks for continuation lines of at most 120 characters and no change to other briefs. AC3 checks only that each line is at most 1800 characters and that t123 and t124 keep their words. A wrap into two lines of about 1000 characters passes. So does an edit to another brief. | spec `:99`; `tests/ac/t126_brief_line_wrap.sh:133-135` |
| C9 | low | The diagrams do not match the facts. The before diagram shows a send-back as the only way a line grows, but t123 and t124 never had one (see C1). The after diagram says the tag readers join continuation lines, but `bugfix_tagged` and `tag` read only the first line. | spec `:57`, `:69`; `tests/lib/oracle.py:173`; `tests/lib/diverge.py:43` |
| C10 | low | USAGE.md §B21 documents `briefs.sh archive` and `find`. The plan does not add `lines` there, and USAGE.md is not in "Files this slice changes". | `USAGE.md:738-743`; spec `:90` |

## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | fixed `docs/cascade/05b-t126-brief-line-wrap.md` Summary (the two causes, with `7416216`) and R4.4/R4.5: the `/barbar auto <brief>` step in both `barbar.md` copies and `USAGE.md` "When the human asks for a feature" say a new brief is a head line and continuation lines, no line over 1800 characters; oracle AC5 checks both. `seam.py:265` stays (D1; prompt-hook changes are out of scope) and lint finds a long line that it causes |
| C2 | rejected the brief keeps the archive verbatim (I18) and asks for no check on it; the send-back rule (R4.4) also covers a note under an archived brief, which goes on its own new line, so the agent that writes it does not need to read the end of the long line; spec Evidence limits and Out of Scope say so |
| C3 | fixed `docs/cascade/05b-t126-brief-line-wrap.md` R4.1-R4.3 and the D1 paragraph: the rule goes on two new lines and no line of the pipeline doc changes; oracle AC5 fails on a changed or removed line since `c31ccc1`; on a scratch clone with R1-R5, `bash tests/ac/t102_doc_disclosure.sh` gives `t102: all AC PASS` and the oracle gives `T126 AC all PASS`; the oracle is re-pinned in this commit |
| C4 | fixed `tests/ac/t126_brief_line_wrap.sh` AC2 also runs `CASCADE_FAST=1 bash tests/lint.sh` on the long-brief copy and wants red naming `fx-lint`; spec R2.2 and Evidence limits say fast mode only narrows the shell-dialect file set |
| C5 | rejected the brief's (a) says lint fails on a line over 1800 characters and makes no exception for a product; the human signed that brief onto the AUTOPILOT list; the spec Decisions now say "From the brief", and the CHANGELOG entry (R5.2) names `bash tests/briefs.sh lines` and how to wrap a line |
| C6 | fixed `tests/ac/t126_brief_line_wrap.sh` AC3: no pinned words; it finds the step that wrapped each brief in git history (a commit on the ancestry path after `c31ccc1`, or the working tree) and checks that step only; on a scratch clone, AC3 still passes after a later in-place edit of t123 |
| C7 | fixed `tests/ac/t126_brief_line_wrap.sh` AC1 (g): the line for the non-brief line must say `(not a brief)` and name neither `fx-one` nor `fx-two` |
| C8 | fixed `tests/ac/t126_brief_line_wrap.sh` AC3: the wrapped t123 and t124 lines must be at most 120 characters, and the wrap step must keep the words of every brief on both sides of it; red twins on a scratch clone (a word changed in t123, a word changed in t127, a wrap at 1000 characters) each make AC3 fail |
| C9 | fixed `docs/cascade/05b-t126-brief-line-wrap.md` Before vs after: the before diagram has both causes (a new brief written as one line, a send-back added to it); the after diagram says find, archive and recall join the continuation lines and the tag readers read the head line |
| C10 | fixed `docs/cascade/05b-t126-brief-line-wrap.md` R4.5 and Files: `USAGE.md` §B21 documents `bash tests/briefs.sh lines`; oracle AC5 checks it |
