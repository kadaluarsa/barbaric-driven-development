#!/usr/bin/env python3
"""The regression suite's lines (t78): docs/cascade/regress.md, column-0 `REGRESS: <command>` lines.

usage:
  regress_lines.py dropped BEFORE AFTER     lines of BEFORE missing from AFTER (multiset, whitespace collapsed);
                                            prints each, exit 1 if any — the pre-commit guard
  regress_lines.py suite ROOT work|gate     the lines to run, one `L\\t<line>` each, or `REFUSE\\t<reason>`
  regress_lines.py split ROOT N             (t121) the suite lines on stdin; prints each line's shard, 1..N
  regress_lines.py head ROOT                (t121) the commit a shard receipt names: HEAD, or `-` with no repository
  regress_lines.py join ROOT work|gate 0|1 DIR
                                            (t121) checks the shard receipts in DIR against the suite; exit 0 only
                                            when every line ran exactly once, at this commit, and passed

`gate` is what the merge gate and CI run: HEAD's lines, plus every line the merge base had that HEAD dropped (a removal
made with --no-verify gains nothing), minus lines the human retired with `- REGRESS_RETIRED: <line> — <reason>` inside
an envelope EDIT block at HEAD. A working copy that differs from HEAD, a shallow clone, or a suite with no base to
compare against is a refusal, never "clean". A tree that is not its own git repository has no history: its working
copy is the suite, as tests/retirements.sh treats it.
"""
import os
import re
import subprocess
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from signed import BLOCK   # noqa: E402  (sibling: tests/lib ships as one directory)

REL = "docs/cascade/regress.md"
DURATIONS = "docs/cascade/regress-durations.tsv"
WEIGHT = re.compile(r"^(\d+(?:\.\d+)?)\t(.+)$")
RECEIPT = re.compile(r"^shard-([1-9][0-9]*)-of-([1-9][0-9]*)\.tsv$")
GATE_ONLY = re.compile(r"\s#\s*gate-only\s*$")   # the same test as regress.sh's `# gate-only` skip
DEFAULT_WEIGHT = 60.0
RETIRED = re.compile(r"^\s*-\s*REGRESS_RETIRED:\s*(.+?)\s+—\s+\S")


def norm(line: str) -> str:
    return " ".join(line.split())


def parse(text: str) -> list[str]:
    out = []
    for raw in text.replace("\r", "").split("\n"):
        if raw.startswith("REGRESS:"):
            v = raw[len("REGRESS:"):].strip()
            if v:
                out.append(v)
    return out


def dropped(before: str, after: str) -> list[str]:
    """Lines of `before` that `after` no longer holds, counting duplicates."""
    b, a = parse(before), parse(after)
    missing = list((Counter(map(norm, b)) - Counter(map(norm, a))).elements())
    out, left = [], Counter(missing)
    for line in b:
        if left[norm(line)] > 0:
            out.append(line)
            left[norm(line)] -= 1
    return out or missing


def git(root: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", root, *args], capture_output=True, text=True, errors="replace")


def show(root: str, rev: str, rel: str) -> str | None:
    r = git(root, "show", f"{rev}:{rel}")
    return r.stdout if r.returncode == 0 else None


def base_of(root: str) -> str:
    """The merge base with the default branch — the same search as tests/retirements.sh."""
    head = git(root, "symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD").stdout.strip()
    for b in (head, "main", "master", "trunk", "origin/main", "origin/master"):
        if not b:
            continue
        r = git(root, "merge-base", "HEAD", b)
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.strip()
    return ""


def removed_since_base(root: str, base: str, head_lines: list[str]) -> list[str]:
    return dropped("\n".join("REGRESS: " + l for l in parse(show(root, base, REL) or "")),
                   "\n".join("REGRESS: " + l for l in head_lines))


def retired(root: str) -> set[str]:
    text = show(root, "HEAD", "docs/cascade/envelope.md") or ""
    out = set()
    for block in BLOCK.findall(text):
        for line in block.splitlines():
            m = RETIRED.match(line)
            if m and "{{" not in line:
                out.add(norm(m.group(1)))
    return out


def own_repo(root: str) -> bool:
    top = git(root, "rev-parse", "--show-toplevel").stdout.strip()
    return bool(top) and os.path.realpath(top) == os.path.realpath(root)


def suite(root: str, mode: str) -> tuple[list[str], str]:
    """(lines to run, refusal reason or "")."""
    path = os.path.join(root, REL)
    try:
        work = open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        work = None
    if mode != "gate" or not own_repo(root):
        return parse(work or ""), ""
    if git(root, "rev-parse", "--is-shallow-repository").stdout.strip() == "true":
        return [], "a shallow clone cannot show which regression lines were removed — fetch full history (fetch-depth: 0)"
    head = show(root, "HEAD", REL)
    if (work or "") != (head or ""):
        return [], f"{REL} differs from HEAD — commit it first (the gate runs the committed suite)"
    head_lines = parse(head or "")
    base = base_of(root)
    if not base:
        if head is None:
            return [], ""   # no suite and no base: nothing was ever carried here
        return [], "no base to compare against (no main/master/trunk or origin/HEAD)"
    lines = list(head_lines)
    lines += [l for l in removed_since_base(root, base, head_lines)]
    gone = retired(root)
    return [l for l in lines if norm(l) not in gone], ""


def weights(root: str) -> dict[str, float]:
    """`<seconds>\\t<command>` rows of docs/cascade/regress-durations.tsv; any other row is ignored."""
    try:
        text = open(os.path.join(root, DURATIONS), encoding="utf-8", errors="replace").read()
    except OSError:
        return {}
    got = {}
    for row in text.splitlines():
        m = WEIGHT.match(row)
        if m:
            got[m.group(2)] = float(m.group(1))
    return got


def split(lines: list[str], weight: dict[str, float], n: int) -> list[int]:
    """Longest first (a tie keeps suite order); each line to the shard with the lowest total, a tie to the lowest
    number. Returns each line's shard, 1..n, in suite order."""
    load = [0.0] * n
    owner = [0] * len(lines)
    for i in sorted(range(len(lines)), key=lambda i: -weight.get(lines[i], DEFAULT_WEIGHT)):
        s = min(range(n), key=lambda s: load[s])
        owner[i] = s + 1
        load[s] += weight.get(lines[i], DEFAULT_WEIGHT)
    return owner


def head(root: str) -> str:
    """The commit a shard receipt names: git's HEAD for the root, `-` when git finds none (R5.4)."""
    return git(root, "rev-parse", "--verify", "-q", "HEAD").stdout.strip() or "-"


def join(root: str, mode: str, ci: bool, folder: str) -> tuple[list[str], int, int]:
    """(problems, k, n) for the receipts in folder. n counts the suite lines a run executes (in --ci not the
    `# gate-only` lines), k the PASS lines among them."""
    lines, why = suite(root, mode)
    if why:
        return [why], 0, 0
    try:
        names = sorted(os.listdir(folder))
    except OSError:
        names = []
    found = {}
    for name in names:
        m = RECEIPT.match(name)
        if m:
            found[(int(m.group(1)), int(m.group(2)))] = name
    problems = []
    counts = sorted({n for _, n in found})
    if not found:
        problems.append(f"no shard-<I>-of-<N>.tsv receipt in {folder}")
    elif len(counts) != 1:
        problems.append("receipts of more than one shard count: " + ", ".join(str(c) for c in counts))
    else:
        missing = [str(i) for i in range(1, counts[0] + 1) if (i, counts[0]) not in found]
        if missing:
            problems.append(f"no receipt for shard {', '.join(missing)} of {counts[0]}")
    sha = head(root)
    ran, passed = Counter(), Counter()
    for key in sorted(found):
        name = found[key]
        rows = open(os.path.join(folder, name), encoding="utf-8", errors="replace").read().split("\n")
        while rows and rows[-1] == "":
            rows.pop()
        if not rows or rows[0] != f"HEAD\t{sha}":
            problems.append(f"{name} was not written at this commit ({sha})")
        for row in rows[1:]:
            verdict, _, cmd = row.partition("\t")
            if verdict not in ("PASS", "FAIL", "SKIP") or not cmd:
                problems.append(f"{name}: not a receipt line: {row!r}")
                continue
            ran[cmd] += 1
            if verdict == "FAIL":
                problems.append(f"FAIL  {cmd}")
            elif verdict == "SKIP" and not (ci and GATE_ONLY.search(cmd)):
                problems.append(f"{name}: SKIP for a line that is not '# gate-only' under --ci: {cmd}")
            elif verdict == "PASS":
                passed[cmd] += 1
    want = Counter(lines)
    for cmd in sorted(set(want) | set(ran)):
        if ran[cmd] < want[cmd]:
            problems.append(f"in no receipt: {cmd}")
        elif ran[cmd] > want[cmd]:
            problems.append(("in more than one receipt: " if want[cmd] else "not a suite line: ") + cmd)
    run = Counter({c: v for c, v in want.items() if not (ci and GATE_ONLY.search(c))})
    k = sum(min(passed[c], v) for c, v in run.items())
    return problems, k, sum(run.values())


def main() -> int:
    if len(sys.argv) == 4 and sys.argv[1] == "dropped":
        def read(p):
            try:
                return open(p, encoding="utf-8", errors="replace").read()
            except OSError:
                return ""
        missing = dropped(read(sys.argv[2]), read(sys.argv[3]))
        for m in missing:
            print(m)
        return 1 if missing else 0
    if len(sys.argv) == 4 and sys.argv[1] == "suite":
        lines, why = suite(sys.argv[2], sys.argv[3])
        if why:
            print(f"REFUSE\t{why}")
            return 0
        for l in lines:
            print(f"L\t{l}")
        return 0
    if len(sys.argv) == 4 and sys.argv[1] == "split":
        lines = sys.stdin.read().split("\n")
        if lines and lines[-1] == "":
            lines.pop()
        for o in split(lines, weights(sys.argv[2]), int(sys.argv[3])):
            print(o)
        return 0
    if len(sys.argv) == 3 and sys.argv[1] == "head":
        print(head(sys.argv[2]))
        return 0
    if len(sys.argv) == 6 and sys.argv[1] == "join":
        problems, k, n = join(sys.argv[2], sys.argv[3], sys.argv[4] == "1", sys.argv[5])
        for p in problems:
            print(f"JOIN  {p}")
        print(f"REGRESS JOIN {k}/{n}")
        return 0 if not problems and k == n else 1
    print(__doc__, file=sys.stderr)
    return 64


if __name__ == "__main__":
    raise SystemExit(main())
