#!/usr/bin/env python3
"""t111 GENERATE round 4 kill check (critique C1, C5): judge every round 3 mutant against the round 4 oracle.

    python3 docs/cascade/evidence/t111-r4/kill_check.py <scratch dir> [--jobs N] [--only ID,ID]

Mutants come from the tool's own generator (`tests/lib/mutants.py` `mutants()`), with the round 3 hop-open commit
as the base and the round 3 build as the tree, so the ids are the ones `tests/mutants.sh` printed in EXECUTE round 3
(it judged the 40 lowest of 83). Each mutant is judged in its own `git clone --shared` of this repository at TREE,
with this repository's current oracle files copied in and `prototype.patch` (the round 4 product change, C3) applied.
The unmutated clone must pass first. Output: one line per mutant, then a summary. Nothing in this repository changes.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

BASE = "114994f"   # cascade: accept GENERATE round 3 -> EXECUTE (opened EXECUTE round 3)
TREE = "d3e40e8"   # the round 3 build
SLUG = "t111-canvas-session-bridge"
ORACLE = ("tests/ac/t111_canvas_session_bridge.sh", "tests/fixtures/t111/fake_codex.py",
          "tests/fixtures/t111/fake_claude.py")
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "../../../.."))


def clone(dest: str) -> None:
    shutil.rmtree(dest, ignore_errors=True)
    subprocess.run(["git", "clone", "-q", "--shared", "--no-checkout", ROOT, dest], check=True)
    subprocess.run(["git", "-C", dest, "checkout", "-q", TREE], check=True)
    for rel in ORACLE:
        shutil.copy(os.path.join(ROOT, rel), os.path.join(dest, rel))
    subprocess.run(["git", "-C", dest, "apply", os.path.join(HERE, "prototype.patch")], check=True)


def oracle(dest: str) -> tuple[bool, list[str]]:
    r = subprocess.run(["bash", ORACLE[0]], cwd=dest, capture_output=True, text=True)
    fails = [l.split()[1] for l in r.stdout.splitlines() if l.startswith("FAIL")]
    return r.returncode == 0, fails


def enumerate_mutants(scratch: str) -> list[dict]:
    dest = os.path.join(scratch, "enum")
    shutil.rmtree(dest, ignore_errors=True)
    subprocess.run(["git", "clone", "-q", "--shared", "--no-checkout", ROOT, dest], check=True)
    subprocess.run(["git", "-C", dest, "checkout", "-q", TREE], check=True)
    sys.path.insert(0, os.path.join(dest, "tests", "lib"))
    import mutants as gen  # noqa: PLC0415  (the generator as of the round 3 build)
    frozen = set(ORACLE) | {f"docs/cascade/05b-{SLUG}.oracle"}
    return gen.mutants(dest, BASE, frozen, SLUG)


def judge(scratch: str, m: dict) -> str:
    dest = os.path.join(scratch, m["id"])
    clone(dest)
    path = os.path.join(dest, m["rel"])
    lines = open(path, encoding="utf-8").read().split("\n")
    if lines[m["line"] - 1] != m["old"]:
        return f"{m['id']}  MOVED     {m['rel']}:{m['line']}  {m['op']}"
    lines[m["line"] - 1] = m["new"]
    open(path, "w", encoding="utf-8").write("\n".join(lines))
    passed, fails = oracle(dest)
    shutil.rmtree(dest, ignore_errors=True)
    verdict = "SURVIVED" if passed else "KILLED   " + ",".join(fails)
    return f"{m['id']}  {verdict:<24}  {m['rel']}:{m['line']}  {m['op']}  `{m['old'].strip()[:70]}`"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("scratch")
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--only", default="")
    args = ap.parse_args()
    os.makedirs(args.scratch, exist_ok=True)
    found = enumerate_mutants(args.scratch)
    if args.only:
        found = [m for m in found if m["id"] in set(args.only.split(","))]
    print(f"base {BASE}  tree {TREE}  mutants {len(found)}", flush=True)
    clean = os.path.join(args.scratch, "clean")
    clone(clean)
    passed, fails = oracle(clean)
    print(f"unmutated  {'PASS' if passed else 'FAIL ' + ','.join(fails)}", flush=True)
    if not passed:
        return 1
    with ThreadPoolExecutor(args.jobs) as ex:
        results = list(ex.map(lambda m: judge(args.scratch, m), found))
    for line in results:
        print(line, flush=True)
    killed = sum(" KILLED" in f" {r.split(None, 1)[1]}" for r in results)
    print(f"KILL CHECK {killed}/{len(results)} killed", flush=True)
    return 0 if killed == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
