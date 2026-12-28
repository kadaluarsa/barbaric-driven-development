#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t148-discovery-exempt-rename (T145 switch-review finding R2).
# Exercises installed copies (install.sh --no-plugin):
#   AC1: git mv non-exempt source into EXEC_EXEMPT (docs/cascade/goal.md, absent at diff_base so git -M
#        reports R*) emits path-deleted, triggers impact scan (new-law-path for D1), changes diff_digest,
#        blocks review-exec (worktree & --head) until dispositioned, and passes once dispositioned.
#   AC2: git mv non-exempt source into EXEC_EXEMPT_PREFIX (.cascade/moved.py) and rev_path
#        (docs/cascade/05b-exren-execution-review.md) both emit R* -> path-deleted and block review-exec.
#   AC3: send-back (plan_base != diff_base) rename of non-exempt source onto unchanged gen_arts path
#        (docs/cascade/05b-exren-candidates.md, added at plan_base and absent at diff_base) emits R* ->
#        path-deleted instead of being dropped.
#   AC4: normal exempt edits, copies keeping the source intact, and exempt-to-exempt renames emit zero
#        path-deleted rows.
#   AC5: red twin with pre-T148 filter silently drops AC1's rename; install.sh ships discovery.py cleanly.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

source = Path.cwd()
env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_"))}


def run(*args, ok=True, needle="", cwd=None):
    p = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if (p.returncode == 0) != ok or (needle and needle not in p.stdout):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1200:]}")
    return p.stdout


def git_commit(cwd: Path, msg: str):
    run("git", "add", "-A", cwd=cwd)
    run("git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org",
        "-c", "core.hooksPath=/dev/null", "commit", "-qm", msg, cwd=cwd)


def assert_git_rename(cwd: Path, base: str, old_p: str, new_p: str, label: str):
    ns = run("git", "diff", "--name-status", "-M", base, cwd=cwd)
    pat = re.compile(rf"^R\d+\t{re.escape(old_p)}\t{re.escape(new_p)}$", re.M)
    if not pat.search(ns):
        sys.exit(f"FAIL {label} fixture did not produce git -M rename {old_p} -> {new_p}:\n{ns}")


def parse_impact(out: str):
    hdr = {}
    rows = []
    for line in out.splitlines():
        if line.startswith("DIFF_IMPACT  "):
            for tok in line.split()[1:]:
                if "=" in tok:
                    k, v = tok.split("=", 1)
                    hdr[k] = v
        elif line.startswith("ROW     "):
            m = re.match(
                r"^ROW\s+(\S+)\s+confidence=(\S+)\s+rel=(\S+)\s+source=(\S+)\s+target=(\S+)\s+reason=(.*)$",
                line,
            )
            if not m:
                sys.exit(f"FAIL unparseable ROW line: {line}")
            rows.append(dict(id=m.group(1), confidence=m.group(2), rel=m.group(3),
                             source=m.group(4), target=m.group(5), reason=m.group(6)))
    if not hdr:
        sys.exit(f"FAIL missing DIFF_IMPACT header:\n{out}")
    return hdr, rows


def write_exec_review(repo: Path, slug: str, hdr: dict, rows: list[dict], drop_ids: set[str] | None = None):
    drop_ids = drop_ids or set()
    disps = {}
    for r in rows:
        if r["id"] in drop_ids:
            continue
        if r["confidence"] == "unknown":
            disps[r["id"]] = {"status": "scope_reviewed", "reason": "non-Gradle fixture reviewed"}
        elif r["confidence"] in ("direct", "dependency"):
            disps[r["id"]] = {"status": "covered", "reason": f"accounted for {r['rel']} on {r['target']}"}
    doc = {
        "version": 1,
        "slice": slug,
        "phase": "execution",
        "base": hdr["base"],
        "design_digest": hdr["design_digest"],
        "inputs_digest": hdr["inputs_digest"],
        "diff_digest": hdr["diff_digest"],
        "impact_digest": hdr["impact_digest"],
        "examined": ["docs/cascade/envelope.md:1", "src/other.py:1"],
        "laws": ["D1"],
        "interaction": "Execution review fixture for T148.",
        "verdict": "covered",
        "reason": "Dispositioned all observed rows.",
        "findings": [],
        "dispositions": disps,
    }
    rev = repo / f"docs/cascade/05b-{slug}-execution-review.md"
    rev.write_text("# Execution review\n\n## Execution law discovery\n\n```json\n" + json.dumps(doc, indent=2) + "\n```\n", encoding="utf-8")


def make_exec_repo(installed: Path, dest: Path, slug: str = "exren", sendback: bool = False, seed_goal: bool = False):
    run("git", "init", "-q", str(dest), cwd=dest.parent)
    for folder in ("tests", ".githooks"):
        shutil.copytree(installed / folder, dest / folder)
    shutil.copy2(installed / ".gitignore", dest / ".gitignore")
    docs = dest / "docs/cascade"
    (docs / "plans").mkdir(parents=True)
    (docs / "laws").mkdir(parents=True)
    (dest / "src").mkdir(parents=True)
    (docs / "envelope.md").write_text(
        "# Envelope\n\n## Laws\n\n<EDIT>\n"
        "### D1 — billing charges stay positive\n"
        "check:  true\n"
        "break:  false\n"
        "reason: REMOVED_GUARD — removed positive-cents guard\n"
        "path:   src/billing.py\n"
        "</EDIT>\n",
        encoding="utf-8",
    )
    (docs / "hop-state.md").write_text(f"CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n", encoding="utf-8")
    if seed_goal:
        (docs / "goal.md").write_text(
            "# goal with distinct lines so exempt-to-exempt git -M rename is detected cleanly\n"
            "GOAL_STAGE: 05b\nGOAL_SLICE: " + slug + "\nVALIDATOR: true\n",
            encoding="utf-8",
        )
    (dest / "src/billing.py").write_text(
        "# billing module with enough distinct lines for git -M rename detection\n"
        "def charge(account, cents):\n"
        "    if cents <= 0:\n"
        "        raise ValueError('positive cents required')\n"
        "    return account - cents\n",
        encoding="utf-8",
    )
    (dest / "src/other.py").write_text("VALUE = 1\n", encoding="utf-8")
    cand_text = (
        "# Candidates\n\n- C1: billing invariants checked across retries\n"
        "- C2: ledger balance stays non-negative\n- C3: idempotent replay\n"
    )
    (dest / "src/same.py").write_text(cand_text, encoding="utf-8")
    git_commit(dest, "seed repo")

    (docs / f"plans/05b-{slug}.md").write_text(
        f"# Plan\n\n## In scope this execute\n\n- [ ] `src/other.py`\n- [ ] `docs/cascade/05b-{slug}-execution-review.md`\n",
        encoding="utf-8",
    )
    git_commit(dest, "add plan")
    pi_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=dest)
    pi_digest = re.search(r"digest=([0-9a-f]{64})", pi_out).group(1)
    pi_disps = {}
    for line in pi_out.splitlines():
        if line.startswith("ROW     "):
            rid = line.split()[1]
            if "confidence=unknown" in line:
                pi_disps[rid] = {"status": "scope_reviewed", "reason": "fixture"}
            elif "confidence=direct" in line or "confidence=dependency" in line:
                pi_disps[rid] = {"status": "covered", "reason": "fixture"}
    (docs / f"05b-{slug}.md").write_text(
        "# Spec\n\n## Law discovery\n\n```json\n"
        + json.dumps({
            "version": 1, "slice": slug, "phase": "design",
            "examined": ["src/other.py:1"], "laws": ["D1"],
            "interaction": "update other.py", "verdict": "clear", "reason": "ok", "findings": [],
            "impact": {"digest": pi_digest, "dispositions": pi_disps},
        }, indent=2)
        + "\n```\n",
        encoding="utf-8",
    )
    git_commit(dest, "add spec")

    (docs / "hop-state.md").write_text(f"CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n", encoding="utf-8")
    git_commit(dest, "open execute")

    if sendback:
        (docs / "hop-state.md").write_text(f"CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n", encoding="utf-8")
        git_commit(dest, "send-back to generate")
        # Add gen_arts file 05b-exren-candidates.md at plan_base (absent at diff_base!) with same content as src/same.py
        (docs / f"05b-{slug}-candidates.md").write_text(cand_text, encoding="utf-8")
        git_commit(dest, "add candidates on send-back")
        (docs / "hop-state.md").write_text(f"CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n", encoding="utf-8")
        git_commit(dest, "re-open execute after send-back")


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # =========================================================================
    # AC1: git mv non-exempt source into EXEC_EXEMPT (docs/cascade/goal.md, absent at diff_base)
    # =========================================================================
    r1 = Path(tmp) / "r1"
    make_exec_repo(installed, r1, seed_goal=False)
    clean_hdr, clean_rows = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r1))
    if any(r["rel"] == "path-deleted" for r in clean_rows):
        sys.exit(f"FAIL AC1 clean tree had unexpected path-deleted: {clean_rows}")

    run("git", "mv", "src/billing.py", "docs/cascade/goal.md", cwd=r1)
    assert_git_rename(r1, clean_hdr["base"], "src/billing.py", "docs/cascade/goal.md", "AC1")
    hdr1, rows1 = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r1))
    del1 = [r for r in rows1 if r["rel"] == "path-deleted" and r["source"] == "src/billing.py" and r["target"] == "src/billing.py"]
    if len(del1) != 1:
        sys.exit(f"FAIL AC1 rename into EXEC_EXEMPT did not emit path-deleted for src/billing.py: {rows1}")
    law_hit = [r for r in rows1 if r["rel"] == "new-law-path" and r["target"] == "D1"]
    if not law_hit:
        sys.exit(f"FAIL AC1 deleted old_p was not scanned for new-law-path impact (D1): {rows1}")
    if hdr1["diff_digest"] == clean_hdr["diff_digest"]:
        sys.exit("FAIL AC1 diff_digest did not change after rename into EXEC_EXEMPT")

    write_exec_review(r1, "exren", hdr1, rows1, drop_ids={del1[0]["id"]})
    run("bash", "tests/discovery.sh", "review-exec", ok=False, needle="FAIL discovery", cwd=r1)
    write_exec_review(r1, "exren", hdr1, rows1)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r1)

    git_commit(r1, "commit rename into goal.md and review")
    run("bash", "tests/discovery.sh", "review-exec", "--head", ok=True, needle="PASS discovery", cwd=r1)
    write_exec_review(r1, "exren", hdr1, rows1, drop_ids={del1[0]["id"]})
    git_commit(r1, "drop path-deleted disposition")
    run("bash", "tests/discovery.sh", "review-exec", "--head", ok=False, needle="FAIL discovery", cwd=r1)
    print("PASS  AC1  rename into EXEC_EXEMPT emits path-deleted, triggers D1 impact scan, updates diff_digest, gates worktree & --head")

    # =========================================================================
    # AC2: git mv into EXEC_EXEMPT_PREFIX (.cascade/) AND rev_path (execution-review.md)
    # =========================================================================
    r2a = Path(tmp) / "r2a"
    make_exec_repo(installed, r2a)
    base2a = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r2a))[0]["base"]
    (r2a / ".cascade").mkdir(exist_ok=True)
    run("git", "mv", "-f", "src/billing.py", ".cascade/moved.py", cwd=r2a)
    assert_git_rename(r2a, base2a, "src/billing.py", ".cascade/moved.py", "AC2a")
    hdr2a, rows2a = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r2a))
    del2a = [r for r in rows2a if r["rel"] == "path-deleted" and r["source"] == "src/billing.py"]
    if len(del2a) != 1:
        sys.exit(f"FAIL AC2a rename into .cascade/ did not emit path-deleted: {rows2a}")
    write_exec_review(r2a, "exren", hdr2a, rows2a, drop_ids={del2a[0]["id"]})
    run("bash", "tests/discovery.sh", "review-exec", ok=False, needle="FAIL discovery", cwd=r2a)
    write_exec_review(r2a, "exren", hdr2a, rows2a)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r2a)

    r2b = Path(tmp) / "r2b"
    make_exec_repo(installed, r2b)
    base2b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r2b))[0]["base"]
    run("git", "mv", "src/billing.py", "docs/cascade/05b-exren-execution-review.md", cwd=r2b)
    assert_git_rename(r2b, base2b, "src/billing.py", "docs/cascade/05b-exren-execution-review.md", "AC2b")
    hdr2b, rows2b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r2b))
    del2b = [r for r in rows2b if r["rel"] == "path-deleted" and r["source"] == "src/billing.py"]
    if len(del2b) != 1:
        sys.exit(f"FAIL AC2b rename into rev_path did not emit path-deleted: {rows2b}")
    print("PASS  AC2  renames into EXEC_EXEMPT_PREFIX (.cascade/) and rev_path both emit path-deleted and gate review-exec")

    # =========================================================================
    # AC3: Send-back (plan_base != diff_base) rename onto unchanged gen_arts path
    # =========================================================================
    r3 = Path(tmp) / "r3"
    make_exec_repo(installed, r3, sendback=True)
    base3 = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r3))[0]["base"]
    run("git", "mv", "-f", "src/same.py", "docs/cascade/05b-exren-candidates.md", cwd=r3)
    assert_git_rename(r3, base3, "src/same.py", "docs/cascade/05b-exren-candidates.md", "AC3")
    hdr3, rows3 = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r3))
    del3 = [r for r in rows3 if r["rel"] == "path-deleted" and r["source"] == "src/same.py"]
    if len(del3) != 1:
        sys.exit(f"FAIL AC3 rename onto unchanged send-back gen_arts did not emit path-deleted: {rows3}")
    write_exec_review(r3, "exren", hdr3, rows3, drop_ids={del3[0]["id"]})
    run("bash", "tests/discovery.sh", "review-exec", ok=False, needle="FAIL discovery", cwd=r3)
    write_exec_review(r3, "exren", hdr3, rows3)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r3)
    print("PASS  AC3  send-back rename onto unchanged gen_arts path emits path-deleted and gates review-exec")

    # =========================================================================
    # AC4: Normal exempt edits, copies keeping source intact, exempt-to-exempt renames stay skipped
    # =========================================================================
    r4 = Path(tmp) / "r4"
    make_exec_repo(installed, r4, seed_goal=True)
    (r4 / ".cascade").mkdir(exist_ok=True)
    shutil.copy2(r4 / "src/billing.py", r4 / "docs/cascade/goal.md")
    (r4 / ".cascade/note.txt").write_text("ok\n", encoding="utf-8")
    run("git", "add", "-f", ".cascade/note.txt", cwd=r4)
    _, rows4a = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r4))
    if any(r["rel"] in ("path-deleted", "path-renamed", "unexpected-write") for r in rows4a):
        sys.exit(f"FAIL AC4a normal exempt edit/copy emitted unexpected row: {rows4a}")

    r4b = Path(tmp) / "r4b"
    make_exec_repo(installed, r4b, seed_goal=True)
    base4b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r4b))[0]["base"]
    (r4b / ".cascade").mkdir(exist_ok=True)
    run("git", "mv", "-f", "docs/cascade/goal.md", ".cascade/goal-old.md", cwd=r4b)
    assert_git_rename(r4b, base4b, "docs/cascade/goal.md", ".cascade/goal-old.md", "AC4b")
    _, rows4b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r4b))
    if any(r["rel"] in ("path-deleted", "path-renamed", "unexpected-write") for r in rows4b):
        sys.exit(f"FAIL AC4b exempt-to-exempt rename emitted unexpected row: {rows4b}")
    print("PASS  AC4  normal exempt edits, non-deleting copies, and exempt-to-exempt renames stay skipped")

    # =========================================================================
    # AC5: Red twin (pre-T148 filter hides AC1's rename) + install parity
    # =========================================================================
    rt = Path(tmp) / "rt"
    make_exec_repo(installed, rt, seed_goal=False)
    dpy = rt / "tests/lib/discovery.py"
    src_dpy = dpy.read_text(encoding="utf-8")
    old_loop = (
        "    for st, p, old_p in entries:\n"
        "        if p == rev_path or p in EXEC_EXEMPT or p.startswith(EXEC_EXEMPT_PREFIX):\n"
        "            continue\n"
        "        if STATE not in target_snap.files and p == ENVELOPE and st == \"M\":\n"
        "            bm, bb = _target_mode_bytes(base_snap, ENVELOPE)\n"
        "            tm, tb = _target_mode_bytes(target_snap, ENVELOPE)\n"
        "            if bm == tm and _strip_hop_fields(bb.decode(errors=\"replace\")) == _strip_hop_fields(tb.decode(errors=\"replace\")):\n"
        "                continue\n"
        "        if plan_base != diff_base and p in gen_arts and _target_mode_bytes(open_snap, p) == _target_mode_bytes(target_snap, p):\n"
        "            continue\n"
        "        out.append((st, p, old_p))\n"
    )
    patched = re.sub(r"    for st, p, old_p in entries:.*?(?=    out\.sort\()", old_loop, src_dpy, count=1, flags=re.S)
    if patched == src_dpy:
        sys.exit("FAIL AC5 red twin substitution did not change discovery.py")
    dpy.write_text(patched, encoding="utf-8")
    rt_base = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=rt))[0]["base"]
    run("git", "mv", "src/billing.py", "docs/cascade/goal.md", cwd=rt)
    assert_git_rename(rt, rt_base, "src/billing.py", "docs/cascade/goal.md", "AC5-red-twin")
    rt_hdr, rt_rows = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=rt))
    if any(r["rel"] == "path-deleted" for r in rt_rows):
        sys.exit(f"FAIL AC5 red twin unexpectedly caught rename: {rt_rows}")
    write_exec_review(rt, "exren", rt_hdr, rt_rows)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=rt)

    if (installed / "tests/lib/discovery.py").read_bytes() != (source / "tests/lib/discovery.py").read_bytes():
        sys.exit("FAIL AC5 install.sh did not ship current tests/lib/discovery.py")
    print("PASS  AC5  red twin confirms pre-T148 filter silently drops exempt-target renames; install ships discovery.py")
PY
