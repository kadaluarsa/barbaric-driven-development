#!/usr/bin/env python3
"""t127: one advisory line on what the two growing lists cost, before CI reaches its limit.

  SUITE COST  REGRESS <n> lines, ~<m> min serial, ~<s> min per shard (<N> shards); AUDIT <r> rows, <d> distinct test commands
              [; over <workflow>/<job> limit (<L> min): retire or merge lines (human)]

REGRESS: the `REGRESS:` lines of docs/cascade/regress.md. Minutes come from docs/cascade/regress-durations.tsv, 60 s for
a line it does not list, and the shards are split longest-first — the same numbers `tests/regress.sh --shard` uses
(tests/lib/regress_lines.py). <N> is the shard count of the CI job that runs `tests/regress.sh` (`--shard <i>/<N>`),
else 1. AUDIT: the rows of docs/cascade/10-audit.md that tests/audit.sh reads, and the distinct test commands its
IMPLEMENTED rows run once each (not a declared law's row: dsharp_strength.sh scores it).

`over …` shows for each CI job that runs `tests/regress.sh` whose estimate (per shard when the job passes --shard,
else serial) is more than its `timeout-minutes` (GitHub's default, 360, when unset). Advisory: it prints, and
nothing reads it; nothing removes, merges or retires a line (only the human does). Exit 0 unless the root is missing.

usage: suite_cost.py <root>
"""
from __future__ import annotations

import glob
import os
import re
import sys

import laws            # tests/lib, beside this file (a script's own folder is first on sys.path)
import regress_lines

AUDIT = "docs/cascade/10-audit.md"
ENVELOPE = "docs/cascade/envelope.md"
REGRESS = "docs/cascade/regress.md"
GITHUB_DEFAULT_TIMEOUT = 360
ROW = re.compile(r"^\s*\|\s*([A-Z]{1,4}-?\d+)\s*\|(.*)$")       # the same row as tests/audit.sh
TEST = re.compile(r"test:\s*(.+?)(?=\s+path:|\s*$)")              # the same test: value as tests/audit.sh
SCRIPT_CALL = re.compile(r"^(?:[A-Za-z_][A-Za-z0-9_]*=[A-Za-z0-9_./:+,@%-]* )*(?:bash|sh|python3) "
                         r"[A-Za-z0-9_./-]+(?: [A-Za-z0-9_./=:+,@%-]+)*$")   # tests/audit.sh's t121 dedupe
RUNS = re.compile(r"(?:^|[\s;&|(])(?:bash|sh)\s+tests/regress\.sh\b")   # a step that runs the suite
SHARD = re.compile(r"--shard\s+.*?/(\d+)")
COMMENT = re.compile(r"(?:^|\s)#(?:\s.*)?$")
JOB = re.compile(r"^  ([A-Za-z0-9_-]+):\s*(?:#.*)?$")
TIMEOUT = re.compile(r"^    timeout-minutes:\s*(\d+)")


def read(root: str, rel: str) -> str:
    try:
        return open(os.path.join(root, rel), encoding="utf-8", errors="replace").read()
    except OSError:
        return ""


def regress_jobs(root: str) -> list[tuple[str, int, int]]:
    """(workflow/job, shard count, timeout minutes) for each CI job whose steps run tests/regress.sh."""
    out = []
    files = sorted(glob.glob(os.path.join(root, ".github", "workflows", "*.yml")) +
                   glob.glob(os.path.join(root, ".github", "workflows", "*.yaml")))
    for path in files:
        wf = os.path.splitext(os.path.basename(path))[0]
        jobs, cur = {}, None
        for line in open(path, encoding="utf-8", errors="replace").read().splitlines():
            line = COMMENT.sub("", line)
            m = JOB.match(line)   # a two-space key: a job under `jobs:` (a key under `on:` runs no suite)
            if m:
                cur = m.group(1)
                jobs[cur] = {"text": [], "timeout": None}
            elif line[:1].strip():
                cur = None        # a top-level key ends the job
            elif cur is not None:
                t = TIMEOUT.match(line)
                if t:
                    jobs[cur]["timeout"] = int(t.group(1))
                jobs[cur]["text"].append(line)
        for name, job in jobs.items():
            runs = [l for l in job["text"] if RUNS.search(l) and "--join" not in l]   # --join only checks receipts
            if not runs:
                continue
            shards = [int(m.group(1)) for m in (SHARD.search(l) for l in runs) if m]
            out.append((f"{wf}/{name}", max(shards or [1]),
                        job["timeout"] if job["timeout"] is not None else GITHUB_DEFAULT_TIMEOUT))
    return out


def audit(root: str) -> tuple[int, int]:
    # a declared law's row is scored by dsharp_strength.sh, not run (tests/audit.sh); a retired law's row is not run.
    # A law file that laws.load refuses (one id twice) stops the helper: doctor and merge then print no line.
    declared = {d["id"] for d in laws.load(os.path.join(root, ENVELOPE), retired=True)}
    rows, calls = {}, set()
    for line in read(root, AUDIT).splitlines():
        m = ROW.match(line)
        if not m:
            continue
        cols = [c.strip() for c in m.group(2).strip().strip("|").split("|")]
        if len(cols) < 3:
            continue
        rows[m.group(1)] = (cols[1], cols[2].upper())
    for rid, (evidence, status) in rows.items():
        if status != "IMPLEMENTED" or rid in declared:
            continue
        for value in TEST.findall(evidence):
            parts = value.split(" && ")
            calls.update(parts if all(SCRIPT_CALL.match(p) for p in parts) else [value])
    return len(rows), len(calls)


def minutes(seconds: float) -> str:
    return f"~{seconds / 60:.1f} min"


def line(root: str) -> str:
    lines = regress_lines.parse(read(root, REGRESS))
    weight = regress_lines.weights(root)
    serial = sum(weight.get(l, regress_lines.DEFAULT_WEIGHT) for l in lines)
    jobs = regress_jobs(root)
    n = max([s for _, s, _ in jobs] or [1])

    def per_shard(k: int) -> float:
        owner = regress_lines.split(lines, weight, k)
        load = [0.0] * k
        for i, o in enumerate(owner):
            load[o - 1] += weight.get(lines[i], regress_lines.DEFAULT_WEIGHT)
        return max(load)

    rows, calls = audit(root)
    out = (f"SUITE COST  REGRESS {len(lines)} lines, {minutes(serial)} serial, {minutes(per_shard(n))} per shard "
           f"({n} shard{'s' if n != 1 else ''}); AUDIT {rows} rows, {calls} distinct test commands")
    for name, shards, limit in jobs:
        estimate = per_shard(shards) if shards > 1 else serial
        if estimate > limit * 60:
            out += f"; over {name} limit ({limit} min): retire or merge lines (human)"
    return out


def main(argv: list[str]) -> int:
    if len(argv) == 1 and os.path.isdir(argv[0]):
        print(line(argv[0]))
        return 0
    print("usage: suite_cost.py <root>", file=sys.stderr)
    return 64


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
