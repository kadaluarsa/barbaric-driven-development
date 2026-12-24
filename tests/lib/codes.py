#!/usr/bin/env python3
"""The code index (t141): what a short code at a hop edge means, and the line that defines it.

A code is a short id that BDD prints in place of a rule: `D1` (a law), `I14` (an invariant), `T80` (an enforcement
test), `L4` (a lesson), `§B40` (a USAGE section), `S-AL3` (a locked decision), `AC4` and `C7` (an acceptance
criterion and a critic finding of the current slice). The index reads each meaning from the file that defines the
code, each time it is asked, so nothing is copied by hand and a changed meaning shows at once.

    codes.py <code>...            one `CODE<TAB>meaning<TAB>path:line` line per code; exit 1 if one is unknown
    codes.py --annotate [--short] stdin to stdout, unchanged, then a `Codes:` footer: one `  CODE  meaning — path:line`
                                  line per known code, in order of first use; with --short one `Codes: CODE = meaning; …`
                                  line (the permission dialog). No known code: no footer.
    codes.py --check [file...]    every code in the files (stdin when none) that does not resolve; exit 1 if any
    codes.py --check-sources      --check over the messages the hooks and tests/loop.sh print (tests/lint.sh)
"""
from __future__ import annotations

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

MAX = 90   # a meaning is cut to this many characters
# Whole-word codes. `§B40`, `B40` after `USAGE.md ` or `USAGE `, `S-AL3`, `I1`..`I18`, `T8`..`T999`, `D1`.., `L1`..,
# `AC1`.., `C1`... A code inside a longer word (`T80x`, `xI14`) does not match.
CODE = re.compile(r"(?<![\w§-])(§B\d+|S-[A-Z]{1,4}\d+|I\d{1,2}|T\d{1,3}|D\d{1,3}|L\d{1,3}|AC\d{1,2}|C\d{1,2})(?![\w-])")

# The pipeline's own codes; D#, L#, AC# and C# belong to a product repo, so in the pack's sources they are examples.
PIPELINE = re.compile(r"^(I\d+|T\d+|§B\d+|S-[A-Z]+\d+)$")
# The files that print messages to the human or the agent at an edge (--check-sources).
SOURCES = (".claude/hooks/stop_guard.py", ".claude/hooks/hop_guard.py", ".claude/hooks/_common.py", "tests/loop.sh")


def _short(text: str) -> str:
    """The first sentence: it ends at `.` or `;` with a space after it and no lowercase letter next (so a file name,
    a version or a decimal never ends it). A first sentence under 24 characters takes the next one too."""
    t = " ".join(text.replace("`", "").replace("\\|", "|").split())
    parts = re.split(r"(?<=[.;])\s(?![a-z])", t)
    t = parts[0]
    if len(t) < 24 and len(parts) > 1:   # a heading-like first sentence ("Control line.") says too little
        t = t + " " + parts[1]
    t = t.rstrip(".;")
    return t if len(t) <= MAX else t[: MAX - 1].rstrip() + "…"


def _lines(root: str, rel: str) -> list[str]:
    try:
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
            return fh.read().splitlines()
    except OSError:
        return []


def _slice(root: str) -> str:
    for line in _lines(root, "docs/cascade/hop-state.md"):
        m = re.match(r"^CURRENT_SLICE:\s*(\S+)", line)
        if m:
            return m.group(1)
    return ""


def index(root: str) -> dict[str, tuple[str, str, int]]:
    """{code: (meaning, path, line)} — read now, from the files that define each code."""
    out: dict[str, tuple[str, str, int]] = {}

    seen: dict[str, list[str]] = {}

    def add(code: str, meaning: str, rel: str, n: int) -> None:   # every source pattern starts its meaning at \S
        seen.setdefault(code, [])
        if rel not in seen[code]:
            seen[code].append(rel)
        if code not in out:
            out[code] = (_short(meaning), rel, n)

    # D#: the law heading in the envelope or a shard; the meaning is the law's text.
    try:
        from laws import load
        laws = load(os.path.join(root, "docs/cascade/envelope.md"))
    except Exception:
        laws = []
    for law in laws:
        rel = law.get("source") or "docs/cascade/envelope.md"
        rel = os.path.relpath(rel, root) if os.path.isabs(rel) else rel
        for n, line in enumerate(_lines(root, rel), 1):
            if re.match(rf"^#+\s*{re.escape(law['id'])}\b", line):
                add(law["id"], law["law"], rel, n)
    # I#: the INVARIANTS block of the conductor.
    rel = "docs/cascade/product-e2e-gre-pipeline.md"
    for n, line in enumerate(_lines(root, rel), 1):
        m = re.match(r"^(I\d+) +(\S.*)", line)
        if m:
            add(m.group(1), m.group(2), rel, n)
    # T#: a row of the enforcement table.
    rel = "CONTROL-LINE.md"
    for n, line in enumerate(_lines(root, rel), 1):
        m = re.match(r"^\| (T\d+) \|[^|]*\| +(\S.*?) \|", line)
        if m:
            add(m.group(1), m.group(2), rel, n)
    # L#: a lesson; the meaning is its `do:` text.
    rel = "docs/cascade/lessons.md"
    for n, line in enumerate(_lines(root, rel), 1):
        m = re.match(r"^LESSON (L\d+):.*\|\s*do:\s*(\S.*?)(\s*\|.*)?$", line)
        if m:
            add(m.group(1), m.group(2), rel, n)
    # §B#: a USAGE section heading.
    rel = "USAGE.md"
    for n, line in enumerate(_lines(root, rel), 1):
        m = re.match(r"^### B(\d+)\. +(\S.*)", line)
        if m:
            add("§B" + m.group(1), m.group(2), rel, n)
    # S-…: a locked decision, `- **S-AL3** — text`, in the cascade docs (first definition wins).
    ddir = os.path.join(root, "docs/cascade")
    for name in sorted(os.listdir(ddir)) if os.path.isdir(ddir) else []:
        if not name.endswith(".md"):
            continue
        rel = "docs/cascade/" + name
        for n, line in enumerate(_lines(root, rel), 1):
            m = re.match(r"^\s*-\s*\*\*(S-[A-Z]{1,4}\d+)\*\*\s*[—:-]\s*(\S.*)", line)
            if m:
                add(m.group(1), m.group(2), rel, n)
    # AC# and C#: the current slice's acceptance table and critique.
    slug = _slice(root)
    if slug:
        rel = f"docs/cascade/05b-{slug}.md"
        for n, line in enumerate(_lines(root, rel), 1):
            m = re.match(r"^\| (AC\d+) \| (.+?) \| +(\S.*?) \|", line)
            if m:
                add(m.group(1), m.group(3), rel, n)
        rel = f"docs/cascade/05b-{slug}-critique.md"
        for n, line in enumerate(_lines(root, rel), 1):
            m = re.match(r"^\| (C\d+) \| (?:high|medium|low) \| +(\S.*?) \|", line)
            if m:
                add(m.group(1), m.group(2), rel, n)
    for code, files in seen.items():   # one id, two files (S-SH1 in two specs): say so, keep the first location
        if len(files) > 1:
            meaning, rel, n = out[code]
            out[code] = (f"{len(files)} definitions; first: {meaning}", rel, n)
    return out


def codes_in(text: str) -> list[str]:
    seen: list[str] = []
    for m in CODE.finditer(text):
        if m.group(1) not in seen:
            seen.append(m.group(1))
    return seen


def annotate(text: str, root: str, short: bool = False, idx: dict | None = None) -> str:
    """The text unchanged, then a footer that explains each known code once, in order of first use: its meaning
    and, unless short, its path:line. The text itself never changes, so a reader that matches it still matches."""
    idx = index(root) if idx is None else idx
    known = [c for c in codes_in(text) if c in idx]
    if not known:
        return text
    if short:
        return text.rstrip() + " Codes: " + "; ".join(f"{c} = {idx[c][0]}" for c in known) + "."
    end = "\n" if text.endswith("\n") else ""
    rows = "\n".join(f"  {c}  {idx[c][0]} — {idx[c][1]}:{idx[c][2]}" for c in known)
    return f"{text.rstrip()}\nCodes:\n{rows}{end}"


# The file that defines each pipeline family. An installed repo has no USAGE.md, and a fixture may have no conductor:
# --check-sources checks a family only where its defining file is present, so an absent file is not an unknown code.
FAMILY_FILE = (("§B", "USAGE.md"), ("S-", "docs/cascade"), ("I", "docs/cascade/product-e2e-gre-pipeline.md"),
               ("T", "CONTROL-LINE.md"))


def _checkable(code: str, root: str) -> bool:
    if not PIPELINE.match(code):
        return False
    return any(code.startswith(pre) and os.path.exists(os.path.join(root, f)) for pre, f in FAMILY_FILE)


def _source_messages(root: str) -> str:
    """The string literals that the edge sources print; comment lines and docstrings are left out."""
    out = []
    for rel in SOURCES:
        in_doc = False
        for line in _lines(root, rel):
            s = line.strip()
            if s.count('"""') == 1:
                in_doc = not in_doc
                continue
            if in_doc or s.startswith("#") or s.startswith('"""'):
                continue
            for a, b in re.findall(r'"([^"\n]*)"|\'([^\'\n]*)\'', line.split(" # ")[0]):
                out.append(a or b)
    return "\n".join(out)


def main(argv: list[str]) -> int:
    root = os.environ.get("CODES_ROOT") or os.getcwd()
    if argv[:1] == ["--annotate"]:
        sys.stdout.write(annotate(sys.stdin.read(), root, short="--short" in argv[1:]))
        return 0
    if argv[:1] in (["--check"], ["--check-sources"]):
        if argv[0] == "--check-sources":
            text = _source_messages(root)
        elif argv[1:]:
            text = "\n".join("\n".join(_lines(root, f) or _lines("", f)) for f in argv[1:])
        else:
            text = sys.stdin.read()
        idx = index(root)
        bad = [c for c in codes_in(text) if c not in idx and (argv[0] == "--check" or _checkable(c, root))]
        for c in bad:
            print(f"UNKNOWN {c}")
        print(f"CODES {'ok' if not bad else 'unknown ' + str(len(bad))}")
        return 1 if bad else 0
    if not argv:
        print(__doc__.strip(), file=sys.stderr)
        return 64
    idx, rc = index(root), 0
    for code in argv:
        code = code if not re.fullmatch(r"B\d+", code) else "§" + code
        if code in idx:
            meaning, rel, n = idx[code]
            print(f"{code}\t{meaning}\t{rel}:{n}")
        else:
            print(f"UNKNOWN {code}")
            rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
