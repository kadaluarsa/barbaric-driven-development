#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t148-discovery-exempt-rename (v2, after C1–C10 critique).
# Exercises installed copies (install.sh --no-plugin):
#   AC1: git mv non-exempt source into EXEC_EXEMPT (docs/cascade/goal.md, absent at diff_base so git -M
#        reports R*) emits path-deleted, triggers D1 new-law-path, changes diff_digest, blocks review-exec
#        with `missing disposition` + row ID when either path-deleted or new-law-path is dropped, and passes
#        across worktree, staged --edge (C3), and --head modes once dispositioned.
#   AC2: git mv into EXEC_EXEMPT_PREFIX (.cascade/moved.py) and rev_path (docs/cascade/05b-exren-execution-review.md,
#        verified both before review write and with appended review preserving R* similarity, C1/C5) each emit
#        path-deleted and block review-exec with `missing disposition` + row ID until dispositioned.
#   AC3: send-back (plan_base != diff_base) rename onto unchanged gen_arts: (a) source present at open_snap
#        emits path-deleted & gates review-exec; (b) source renamed during GENERATE (absent from open_snap, C4)
#        is not misattributed to EXECUTE.
#   AC4: normal exempt edits, copies keeping the source intact, and exempt-to-exempt renames across all three
#        exempt kinds (EXEC_EXEMPT, EXEC_EXEMPT_PREFIX, rev_path — C7) emit zero path-deleted rows.
#   AC5: layout-independent AST red twin (C6) confirms pre-T148 filter drops AC1's rename; install ships
#        discovery.py and bash tests/affected.sh succeeds (C9).
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import ast, json, os, re, shutil, subprocess, sys, tempfile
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


def assert_git_rename(cwd: Path, base: str, old_p: str, new_p: str, label: str, cached: bool = False):
    cmd = ["git", "diff"] + (["--cached"] if cached else []) + ["--name-status", "-M", base]
    ns = run(*cmd, cwd=cwd)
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


def build_exec_review_md(slug: str, hdr: dict, rows: list[dict], drop_ids: set[str] | None = None, prefix: str = "") -> str:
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
    return prefix + "# Execution review\n\n## Execution law discovery\n\n```json\n" + json.dumps(doc, indent=2) + "\n```\n"


def write_exec_review(repo: Path, slug: str, hdr: dict, rows: list[dict], drop_ids: set[str] | None = None, prefix: str = ""):
    rev = repo / f"docs/cascade/05b-{slug}-execution-review.md"
    rev.write_text(build_exec_review_md(slug, hdr, rows, drop_ids=drop_ids, prefix=prefix), encoding="utf-8")


def assert_missing_disp(repo: Path, row_id: str, *extra_args: str):
    out = run("bash", "tests/discovery.sh", "review-exec", *extra_args, ok=False, needle="missing disposition", cwd=repo)
    if row_id not in out:
        sys.exit(f"FAIL review-exec {' '.join(extra_args)} missing row id {row_id} in:\n{out}")


def make_exec_repo(installed: Path, dest: Path, slug: str = "exren", sendback: bool = False,
                   gen_rename: bool = False, seed_exempts: bool = False):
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
    if seed_exempts:
        (docs / "goal.md").write_text(
            "# goal with distinct lines for exempt-to-exempt git -M rename detection\n"
            "GOAL_STAGE: 05b\nGOAL_SLICE: " + slug + "\nVALIDATOR: true\n",
            encoding="utf-8",
        )
        (dest / ".cascade").mkdir(exist_ok=True)
        (dest / ".cascade/pre.txt").write_text(
            "# cascade exempt file with enough distinct content for git -M rename detection\n"
            "line-alpha-1\nline-beta-2\nline-gamma-3\nline-delta-4\n",
            encoding="utf-8",
        )
        run("git", "add", "-f", ".cascade/pre.txt", cwd=dest)
        (docs / f"05b-{slug}-execution-review.md").write_text(
            "# prior exempt review file with distinct content for git -M rename detection\n"
            "review-alpha-1\nreview-beta-2\nreview-gamma-3\nreview-delta-4\n",
            encoding="utf-8",
        )
    # Make src/billing.py large enough (>3KB) so even after appending an execution-review JSON block in AC2b,
    # git -M still exceeds 50% similarity and detects R*!
    billing_lines = [
        "# billing module with distinct lines for git -M rename detection across large edits",
        "def charge(account, cents):",
        "    if cents <= 0:",
        "        raise ValueError('positive cents required')",
        "    return account - cents",
    ] + [f"RULE_{i:02d} = 'billing-invariant-detail-line-{i:02d}-keep-positive-ledger'" for i in range(60)]
    (dest / "src/billing.py").write_text("\n".join(billing_lines) + "\n", encoding="utf-8")
    (dest / "src/other.py").write_text("VALUE = 1\n", encoding="utf-8")
    cand_text = (
        "# Candidates\n\n- C1: billing invariants checked across retries\n"
        "- C2: ledger balance stays non-negative\n- C3: idempotent replay\n"
    )
    (dest / "src/same.py").write_text(cand_text, encoding="utf-8")
    if gen_rename:
        (dest / "src/gen_moved.py").write_text(cand_text, encoding="utf-8")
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
        if gen_rename:
            run("git", "mv", "src/gen_moved.py", f"docs/cascade/05b-{slug}-candidates.md", cwd=dest)
        else:
            (docs / f"05b-{slug}-candidates.md").write_text(cand_text, encoding="utf-8")
        git_commit(dest, "add candidates on send-back")
        (docs / "hop-state.md").write_text(f"CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n", encoding="utf-8")
        git_commit(dest, "re-open execute after send-back")


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # =========================================================================
    # AC1: git mv into EXEC_EXEMPT (goal.md) -> path-deleted, D1 new-law-path,
    #      diff_digest, worktree + staged --edge (C3) + --head (C8 strict checks)
    # =========================================================================
    r1 = Path(tmp) / "r1"
    make_exec_repo(installed, r1)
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

    # C8: Dropping EITHER path-deleted OR new-law-path alone must fail naming the exact missing row ID!
    write_exec_review(r1, "exren", hdr1, rows1, drop_ids={del1[0]["id"]})
    assert_missing_disp(r1, del1[0]["id"])
    write_exec_review(r1, "exren", hdr1, rows1, drop_ids={law_hit[0]["id"]})
    assert_missing_disp(r1, law_hit[0]["id"])
    write_exec_review(r1, "exren", hdr1, rows1)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r1)

    # C3: Verify staged pre-commit path (review-exec --edge with git diff --cached)
    (r1 / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: exren\n", encoding="utf-8")
    write_exec_review(r1, "exren", hdr1, rows1, drop_ids={del1[0]["id"]})
    run("git", "add", "-A", cwd=r1)
    assert_git_rename(r1, clean_hdr["base"], "src/billing.py", "docs/cascade/goal.md", "AC1-edge", cached=True)
    assert_missing_disp(r1, del1[0]["id"], "--edge")
    write_exec_review(r1, "exren", hdr1, rows1)
    run("git", "add", "-A", cwd=r1)
    run("bash", "tests/discovery.sh", "review-exec", "--edge", ok=True, needle="PASS discovery", cwd=r1)
    (r1 / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: exren\n", encoding="utf-8")

    # Verify --head mode too
    git_commit(r1, "commit rename into goal.md and review")
    run("bash", "tests/discovery.sh", "review-exec", "--head", ok=True, needle="PASS discovery", cwd=r1)
    write_exec_review(r1, "exren", hdr1, rows1, drop_ids={del1[0]["id"]})
    git_commit(r1, "drop path-deleted disposition")
    assert_missing_disp(r1, del1[0]["id"], "--head")
    print("PASS  AC1  rename into EXEC_EXEMPT emits path-deleted + D1 new-law-path and gates worktree, --edge, and --head")

    # =========================================================================
    # AC2: git mv into EXEC_EXEMPT_PREFIX (.cascade/) AND rev_path (execution-review.md, C1/C5)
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
    assert_missing_disp(r2a, del2a[0]["id"])
    write_exec_review(r2a, "exren", hdr2a, rows2a)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r2a)

    # C1/C5: Rename into rev_path; verify impact --diff before review write AND review-exec while keeping R* similarity!
    r2b = Path(tmp) / "r2b"
    make_exec_repo(installed, r2b)
    base2b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r2b))[0]["base"]
    billing_prefix = (r2b / "src/billing.py").read_text(encoding="utf-8") + "\n"
    run("git", "mv", "src/billing.py", "docs/cascade/05b-exren-execution-review.md", cwd=r2b)
    assert_git_rename(r2b, base2b, "src/billing.py", "docs/cascade/05b-exren-execution-review.md", "AC2b-before-review")
    hdr2b, rows2b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r2b))
    del2b = [r for r in rows2b if r["rel"] == "path-deleted" and r["source"] == "src/billing.py"]
    if len(del2b) != 1:
        sys.exit(f"FAIL AC2b rename into rev_path did not emit path-deleted: {rows2b}")
    write_exec_review(r2b, "exren", hdr2b, rows2b, drop_ids={del2b[0]["id"]}, prefix=billing_prefix)
    assert_git_rename(r2b, base2b, "src/billing.py", "docs/cascade/05b-exren-execution-review.md", "AC2b-with-review")
    assert_missing_disp(r2b, del2b[0]["id"])
    write_exec_review(r2b, "exren", hdr2b, rows2b, prefix=billing_prefix)
    assert_git_rename(r2b, base2b, "src/billing.py", "docs/cascade/05b-exren-execution-review.md", "AC2b-pass")
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r2b)
    print("PASS  AC2  renames into EXEC_EXEMPT_PREFIX (.cascade/) and rev_path both emit path-deleted and gate review-exec")

    # =========================================================================
    # AC3: Send-back (plan_base != diff_base) rename onto unchanged gen_arts (C4)
    # =========================================================================
    r3a = Path(tmp) / "r3a"
    make_exec_repo(installed, r3a, sendback=True, gen_rename=False)
    base3a = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r3a))[0]["base"]
    run("git", "mv", "-f", "src/same.py", "docs/cascade/05b-exren-candidates.md", cwd=r3a)
    assert_git_rename(r3a, base3a, "src/same.py", "docs/cascade/05b-exren-candidates.md", "AC3a")
    hdr3a, rows3a = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r3a))
    del3a = [r for r in rows3a if r["rel"] == "path-deleted" and r["source"] == "src/same.py"]
    if len(del3a) != 1:
        sys.exit(f"FAIL AC3a rename onto unchanged send-back gen_arts did not emit path-deleted: {rows3a}")
    write_exec_review(r3a, "exren", hdr3a, rows3a, drop_ids={del3a[0]["id"]})
    assert_missing_disp(r3a, del3a[0]["id"])
    write_exec_review(r3a, "exren", hdr3a, rows3a)
    run("bash", "tests/discovery.sh", "review-exec", ok=True, needle="PASS discovery", cwd=r3a)

    # C4: File renamed into gen_arts DURING GENERATE (absent from open_snap) must NOT be blamed on EXECUTE!
    r3b = Path(tmp) / "r3b"
    make_exec_repo(installed, r3b, sendback=True, gen_rename=True)
    base3b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r3b))[0]["base"]
    assert_git_rename(r3b, base3b, "src/gen_moved.py", "docs/cascade/05b-exren-candidates.md", "AC3b")
    _, rows3b = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r3b))
    if any(r["rel"] == "path-deleted" and r["source"] == "src/gen_moved.py" for r in rows3b):
        sys.exit(f"FAIL AC3b C4 GENERATE-phase rename into gen_arts was wrongly blamed on EXECUTE: {rows3b}")
    print("PASS  AC3  send-back unchanged gen_arts catches EXECUTE renames while not blaming GENERATE-phase moves")

    # =========================================================================
    # AC4: Normal exempt edits, non-deleting copies, and exempt-to-exempt across all 3 kinds (C7)
    # =========================================================================
    r4 = Path(tmp) / "r4"
    make_exec_repo(installed, r4, seed_exempts=True)
    shutil.copy2(r4 / "src/billing.py", r4 / "docs/cascade/goal.md")
    (r4 / ".cascade/note.txt").write_text("ok\n", encoding="utf-8")
    run("git", "add", "-f", ".cascade/note.txt", cwd=r4)
    _, rows4a = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=r4))
    if any(r["rel"] in ("path-deleted", "path-renamed", "unexpected-write") for r in rows4a):
        sys.exit(f"FAIL AC4a normal exempt edit/copy emitted unexpected row: {rows4a}")

    # C7: Test exempt-to-exempt renames from ALL THREE source exempt classes (EXEC_EXEMPT, .cascade/, rev_path)
    for label, src_p, dst_p in [
        ("AC4b-goal", "docs/cascade/goal.md", ".cascade/goal-old.md"),
        ("AC4c-cascade", ".cascade/pre.txt", "docs/cascade/regress.md"),
        ("AC4d-revpath", "docs/cascade/05b-exren-execution-review.md", ".cascade/rev-old.md"),
    ]:
        rx = Path(tmp) / label
        make_exec_repo(installed, rx, seed_exempts=True)
        bx = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=rx))[0]["base"]
        run("git", "mv", "-f", src_p, dst_p, cwd=rx)
        assert_git_rename(rx, bx, src_p, dst_p, label)
        _, rowsx = parse_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=rx))
        if any(r["rel"] in ("path-deleted", "path-renamed", "unexpected-write") for r in rowsx):
            sys.exit(f"FAIL {label} exempt-to-exempt rename emitted unexpected row: {rowsx}")
    print("PASS  AC4  exempt edits, non-deleting copies, and all 3 exempt-to-exempt rename kinds stay skipped")

    # =========================================================================
    # AC5: Layout-independent AST red twin (C6) + install parity + affected.sh (C9)
    # =========================================================================
    rt = Path(tmp) / "rt"
    make_exec_repo(installed, rt)
    dpy = rt / "tests/lib/discovery.py"
    src_dpy = dpy.read_text(encoding="utf-8")
    tree = ast.parse(src_dpy)
    fn = next((n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "_changed_entries"), None)
    if fn is None:
        sys.exit("FAIL AC5 could not locate def _changed_entries via AST")
    pre_t148_fn = (
        "def _changed_entries(diff_base: str, plan_base: str, target_snap: Snapshot, open_snap: Snapshot, slug: str) -> list[tuple[str, str, str]]:\n"
        "    if target_snap.rev is None:\n"
        "        raw = git('diff', '--cached', '--name-status', '-M', '-z', diff_base)\n"
        "    elif target_snap.rev == 'HEAD':\n"
        "        raw = git('diff', '--name-status', '-M', '-z', diff_base, 'HEAD')\n"
        "    else:\n"
        "        raw = git('diff', '--name-status', '-M', '-z', diff_base)\n"
        "    toks = [t.decode(errors='surrogateescape') for t in raw.split(b'\\0') if t]\n"
        "    entries: list[tuple[str, str, str]] = []\n"
        "    i = 0\n"
        "    while i < len(toks):\n"
        "        st = toks[i]\n"
        "        if st.startswith(('R', 'C')):\n"
        "            entries.append((st, toks[i + 2], toks[i + 1])); i += 3\n"
        "        else:\n"
        "            entries.append((st, toks[i + 1], '')); i += 2\n"
        "    rev_path = _exec_review_path(slug)\n"
        "    out: list[tuple[str, str, str]] = []\n"
        "    for st, p, old_p in entries:\n"
        "        if p == rev_path or p in EXEC_EXEMPT or p.startswith(EXEC_EXEMPT_PREFIX):\n"
        "            continue\n"
        "        out.append((st, p, old_p))\n"
        "    out.sort(key=lambda e: (e[1], e[0], e[2]))\n"
        "    return out\n"
    )
    src_lines = src_dpy.splitlines(keepends=True)
    patched = "".join(src_lines[:fn.lineno - 1]) + pre_t148_fn + "".join(src_lines[fn.end_lineno:])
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
    run("bash", "tests/affected.sh", ok=True, cwd=source)
    print("PASS  AC5  layout-independent AST red twin drops AC1's rename; install ships discovery.py; affected.sh passes")
PY
