#!/usr/bin/env python3
"""Lesson escalation (t110): a signed lesson whose event keeps happening after its day is evidence that a prompt
line is not enough. tests/patterns.sh measures each lesson; this module decides ESCALATE and drafts a brief for a
check (a hook rule or a test) that refuses the event. It reads numbers and returns text: it never writes a file,
never signs and never builds. The human signs the draft into docs/cascade/05b-briefs.md, or drops it.

    escalate(b, a, hb, ha)        True when the lesson is marked ESCALATE
    line(...)                     the ESCALATE report line
    brief(...)                    the --propose draft brief line

t137: a lesson may end with `| check: <command>`. tests/patterns.sh makes the git calls; these decide.

    check_path(cmd)               the command's path in the repository, or None (malformed)
    compiled(ls_tree_rows)        the path is a regular file at HEAD: the lesson is COMPILED
    signed(log_rows)              the commit that signed the check: field (short hash, author time)
    retire(log_ok, hops, events)  True when --propose prints RETIRE
    retire_line(...)              the RETIRE line
"""
from __future__ import annotations

MIN_HOPS = 3      # after-window hops before a lesson can be marked: fewer is too little evidence
MIN_EVENTS = 2    # events in the after-window that mark a lesson
RATE_HOPS = 10    # after-window hops before one event, at a rate not below the before-rate, marks it


def escalate(b: int, a: int, hb: int, ha: int) -> bool:
    """b, a: events before and after the lesson's day; hb, ha: hops before and after. The rate branch needs a
    before hop: with none there is no before-rate to compare."""
    if ha < MIN_HOPS:
        return False
    if a >= MIN_EVENTS:
        return True
    return ha >= RATE_HOPS and hb > 0 and a > 0 and a * hb >= b * ha


def line(lid: int, actor: str, verdict: str, a: int, ha: int) -> str:
    return (f"ESCALATE L{lid}  {actor} {verdict}  after: {a} in {ha} hops"
            "  a prompt line is not enough: tests/patterns.sh --propose drafts a check")


def brief(lid: int, actor: str, verdict: str, prefix: str, on: str, do: str,
          b: int, a: int, hb: int, ha: int, today: str) -> str:
    return (f"BRIEF  - lesson-l{lid}-check: [feature] drafted {today} by tests/patterns.sh --propose from lesson L{lid}."
            f' The event {actor} {verdict} "{prefix}" happened {a} times in {ha} hops after {on}'
            f' ({b} in {hb} hops before), so the prompt line "{do}" is not enough.'
            " Build a check (a hook rule or a test) that refuses this event."
            " Done when a test shows the event is refused."
            f" Out of scope: changing or removing lesson L{lid}.")


# ---- t137: a lesson whose check shipped (pure: tests/patterns.sh makes the git calls) ----
RUNNERS = ("bash", "sh", "python3", "python", "env")
RETIRE_HOPS = 3


def check_path(cmd: str) -> str | None:
    """The first word of a check: command that is not a runner or a flag; None for none, an absolute path or `..`."""
    words = [w for w in cmd.split() if w not in RUNNERS and not w.startswith("-")]
    w = words[0] if words else "/"
    return None if w.startswith("/") or ".." in w.split("/") else w


def compiled(ls_tree_rows: list[str]) -> bool:
    """`git ls-tree HEAD -- <path>` names one regular file (not a link, not a tree)."""
    if len(ls_tree_rows) != 1:
        return False
    return ls_tree_rows[0].split()[:2] in (["100644", "blob"], ["100755", "blob"])


def signed(log_rows: list[str]) -> tuple[str, int] | None:
    """The oldest (short hash, author time) of `git log --reverse --format='%h %at' -G …`, or None."""
    try:
        sha, at = log_rows[0].split()
        return sha, int(at)
    except (IndexError, ValueError):   # no row, or not `<hash> <time>`
        return None


def retire(log_ok: bool, hops_after: int, events_after: int) -> bool:
    """RETIRE needs evidence: a readable log, 3+ scope hops since the signing commit, and no event since."""
    return log_ok and hops_after >= RETIRE_HOPS and events_after == 0


def retire_line(lid: int, path: str, day: str, sha: str) -> str:
    return (f"RETIRE L{lid}  check: {path} since {day} ({sha})  no event after it — a human may delete the line from "
            "docs/cascade/lessons.md")
