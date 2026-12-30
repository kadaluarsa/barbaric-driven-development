#!/usr/bin/env python3
"""Exit 1 if the <EDIT>...</EDIT> block contents differ between two versions.

<EDIT> tags are human-authored (I15). In any document an agent may not change or delete the contents of a tag that
already exists. In a signature file (t139: a file whose <EDIT> content a reader trusts as the human's signature) it may
not add, change, move or delete any content either: only an unfilled placeholder (an empty block, or exactly `CHOSEN:`)
is free, so an agent can still write a template. This module is the one definition: the pre-commit hook runs it, and
.claude/hooks/hop_guard.py imports it.

usage: edit_tags.py <before> <after> [--path <repo-relative path>] [--hop-edge]     (- reads stdin)
       edit_tags.py --signature-files       prints the stdin paths (one per line) that are signature files
--hop-edge: an accepted autopilot edge; its CURRENT_HOP/STAGE/SLICE lines are left out of the comparison, nothing else.
"""
from __future__ import annotations

import re
import sys

BLOCK = re.compile(r"<EDIT>(.*?)</EDIT>", re.S)
# t139: the files whose <EDIT> content a reader trusts (settings, laws, hop state, REFINED rows, READY, a [diverge] pick).
SIGNATURE = re.compile(r"^docs/cascade/(envelope\.md|hop-state\.md|10-audit\.md|11-prr\.md|discovery-decisions\.md|shadow-resolutions\.md|selective-acceptance\.md|laws/(?!README\.md$)[^/]+\.md"
                       r"|05b-[^/]+-candidates\.md)$")
PLACEHOLDER = re.compile(r"\s*(?:CHOSEN:)?\s*")   # C1: only an empty block or a bare CHOSEN: is unfilled
HOP_LINE = re.compile(r"^[ \t]*CURRENT_(?:HOP|STAGE|SLICE):[^\n]*\n?", re.M)


def signature_file(rel: str) -> bool:
    return bool(SIGNATURE.match(rel.replace("\\", "/").removeprefix("./")))


def blocks(text: str, hop_edge: bool) -> list[str]:
    found = BLOCK.findall(text)
    return [HOP_LINE.sub("", b) for b in found] if hop_edge else found


def signed(text: str, hop_edge: bool = False) -> list[str]:
    """The content of every <EDIT> block that is not an unfilled placeholder, in file order."""
    return [b for b in blocks(text, hop_edge) if not PLACEHOLDER.fullmatch(b)]


def problems(before: str, after: str, rel: str = "", hop_edge: bool = False) -> list[str]:
    """Why `after` changes human-authored <EDIT> content of `before` (empty when it does not)."""
    old, new = blocks(before, hop_edge), blocks(after, hop_edge)
    out = [f"changed or deleted: <EDIT>{b.strip()[:70]}</EDIT>" for b in old if b not in new][:5]
    if not out and signature_file(rel) and signed(before, hop_edge) != signed(after, hop_edge):
        added = [b for b in signed(after, hop_edge) if b not in signed(before, hop_edge)]
        out = ([f"added: <EDIT>{b.strip()[:70]}</EDIT>" for b in added][:5]
               or [f"moved or deleted: the signed <EDIT> blocks of {rel} are not in the same order"])
    return out


def patch_problems(rel: str, added: str, removed: str) -> list[str]:
    """t139 C8: a Codex patch hunk for `rel` (its + lines and its - lines, markers stripped). In a signature file a
    removed tag line, or added tags that are not whole placeholder blocks, need the human."""
    if not signature_file(rel):
        return []
    if "<EDIT>" in removed or "</EDIT>" in removed:
        return [f"the patch removes an <EDIT> tag line from {rel}"]
    rest = BLOCK.sub(lambda m: "" if PLACEHOLDER.fullmatch(m.group(1)) else m.group(0), added)
    return [f"the patch writes <EDIT> content into {rel}"] if "<EDIT>" in rest or "</EDIT>" in rest else []


def read(path: str) -> str:
    if path == "-":
        return sys.stdin.read()
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except (FileNotFoundError, IsADirectoryError):
        return ""


def main() -> int:
    args = sys.argv[1:]
    if args == ["--signature-files"]:
        for line in sys.stdin.read().splitlines():
            if signature_file(line):
                print(line)
        return 0
    hop_edge = "--hop-edge" in args
    args = [a for a in args if a != "--hop-edge"]
    rel = ""
    if len(args) == 4 and args[2] == "--path":
        rel, args = args[3], args[:2]
    if len(args) != 2:
        print("usage: edit_tags.py <before> <after> [--path <repo-relative path>] [--hop-edge]", file=sys.stderr)
        return 64
    bad = problems(read(args[0]), read(args[1]), rel, hop_edge)
    if bad:
        print("EDIT tag content was changed, deleted or added:", file=sys.stderr)
        for m in bad:
            print(f"  - {m}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
