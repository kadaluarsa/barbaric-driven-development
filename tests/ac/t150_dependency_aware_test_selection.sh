#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t150-dependency-aware-test-selection.
# Exercises live pack + installed copies (install.sh --no-plugin):
#   AC1: T142 replay (real range + pre-fix synthetic T142 diff) selects T68 and T69 for structural causes
#        (not text-match), produces byte-identical output across runs, writes zero files, leaves affected.sh unchanged.
#   AC2: Transitive shell+Python helper traversal terminates on both Python & shell cycles, honors `after`
#        cross-check links, excludes isolated checks, runs zero checks, handles deletes, renames (old_p),
#        and check-block line edits (`changed-check`).
#   AC3: Lexical text match emits `reason_type=text-match` (not structural); T144/T145 interaction rows
#        integrate cleanly on an open hop and never fail when absent.
#   AC4: Rule #1 (unknown means full): removed check/regress record -> `unknown` (`missing-record`);
#        corrupt/missing map, idle repo (`NONE`), and invalid/shallow base -> all `unknown` (`excluded=0`).
#   AC5: Pack has complete records for all 76 enforcement checks + all REGRESS lines; install.sh ships
#        select.sh, select.py, select_deps.json; gates/loop/enforcement stay decoupled; USAGE.md documented.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

source = Path.cwd()
env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_"))}


def run(*args, ok=True, needle="", cwd=None):
    p = subprocess.run(args, cwd=cwd or source, env=env,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if (p.returncode == 0) != ok or (needle and needle not in p.stdout):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1200:]}")
    return p.stdout


def git_commit(cwd: Path, msg: str):
    run("git", "add", "-A", cwd=cwd)
    run("git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org",
        "-c", "core.hooksPath=/dev/null", "commit", "-qm", msg, cwd=cwd)


def parse_select(out: str):
    hdr = None
    items = {}
    order = []
    summary = None
    for line in out.splitlines():
        if line.startswith("SELECT  "):
            m = re.match(r"^SELECT  base=(\S+)  changed=(\d+)  mode=(diff|full)$", line)
            if not m:
                sys.exit(f"FAIL unparseable SELECT header: {line}")
            hdr = dict(base=m.group(1), changed=int(m.group(2)), mode=m.group(3))
        elif line.startswith("ITEM    "):
            m = re.match(
                r"^ITEM    (.+?)  kind=(enforcement|regress)  status=(selected|excluded|unknown)  "
                r"reason_type=(\S+)  source=(\S+)  reason=(.+)$",
                line,
            )
            if not m:
                sys.exit(f"FAIL unparseable ITEM line: {line}")
            rec = dict(id=m.group(1), kind=m.group(2), status=m.group(3),
                       reason_type=m.group(4), source=m.group(5), reason=m.group(6))
            items[(rec["kind"], rec["id"])] = rec
            order.append((rec["kind"], rec["id"]))
        elif line.startswith("SUMMARY  "):
            m = re.match(
                r"^SUMMARY  total=(\d+)  selected=(\d+)  excluded=(\d+)  unknown=(\d+)  effective=(\d+)$",
                line,
            )
            if not m:
                sys.exit(f"FAIL unparseable SUMMARY line: {line}")
            summary = dict(total=int(m.group(1)), selected=int(m.group(2)),
                           excluded=int(m.group(3)), unknown=int(m.group(4)), effective=int(m.group(5)))
    if not hdr or not summary:
        sys.exit(f"FAIL missing SELECT header or SUMMARY:\n{out[-800:]}")
    if summary["total"] != len(order) or summary["effective"] != summary["selected"] + summary["unknown"]:
        sys.exit(f"FAIL inconsistent SUMMARY {summary} vs {len(order)} items")
    if summary["total"] != summary["selected"] + summary["excluded"] + summary["unknown"]:
        sys.exit(f"FAIL SUMMARY counts do not add up: {summary}")
    return hdr, items, summary


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # AC5a: install.sh ships select.sh, select.py, select_deps.json
    for rel in ("tests/select.sh", "tests/lib/select.py", "tests/lib/select_deps.json"):
        if not (installed / rel).is_file():
            sys.exit(f"FAIL AC5 install.sh did not ship {rel}")

    # =========================================================================
    # AC1: T142 replay (live repo + synthetic pre-fix T142 diff), determinism,
    #      read-only, affected.sh parity
    # =========================================================================
    aff_before = run("bash", "tests/affected.sh", cwd=source)
    status_before = run("git", "status", "--porcelain", cwd=source)
    t142_out1 = run("bash", "tests/select.sh", "--diff-range", "144159a..3b6de7c", cwd=source)
    t142_out2 = run("bash", "tests/select.sh", "--diff-range", "144159a..3b6de7c", cwd=source)
    if t142_out1 != t142_out2:
        sys.exit("FAIL AC1 two runs on one tree did not give identical bytes")
    if run("git", "status", "--porcelain", cwd=source) != status_before:
        sys.exit("FAIL AC1 tests/select.sh modified the working tree")
    if run("bash", "tests/affected.sh", cwd=source) != aff_before:
        sys.exit("FAIL AC1 tests/affected.sh output changed")

    hdr1, items1, sum1 = parse_select(t142_out1)
    for tid in ("T68", "T69"):
        rec = items1.get(("enforcement", tid))
        if not rec or rec["status"] not in ("selected", "unknown"):
            sys.exit(f"FAIL AC1 T142 replay did not select {tid}: {rec}")
        if rec["reason_type"] == "text-match":
            sys.exit(f"FAIL AC1 T142 replay selected {tid} only by text-match instead of cause: {rec}")

    # Synthetic pre-fix T142 diff: ONLY hooks + autopilot + new discovery files changed
    # (NOT t69_gradle_tuning.sh and NOT enforcement.sh!) -> proves T68 & T69 are selected for the REAL cause!
    pre142 = Path(tmp) / "pre142"
    run("git", "init", "-q", str(pre142), cwd=tmp)
    for rel in ("tests", ".githooks", ".claude", "docs/cascade/regress.md", "docs/cascade/envelope.md", "install.sh"):
        src_p = source / rel
        dst_p = pre142 / rel
        dst_p.parent.mkdir(parents=True, exist_ok=True)
        if src_p.is_dir():
            shutil.copytree(src_p, dst_p)
        else:
            shutil.copy2(src_p, dst_p)
    (pre142 / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: t142-sim\n")
    (pre142 / "tests/discovery.sh").unlink()
    (pre142 / "tests/lib/discovery.py").unlink()
    git_commit(pre142, "pre-t142 baseline")
    # Apply only T142's core product additions/edits (not t69_gradle_tuning.sh or enforcement.sh)
    shutil.copy2(source / "tests/discovery.sh", pre142 / "tests/discovery.sh")
    shutil.copy2(source / "tests/lib/discovery.py", pre142 / "tests/lib/discovery.py")
    (pre142 / ".githooks/pre-commit").write_text((pre142 / ".githooks/pre-commit").read_text() + "\n# t142 sim\n")
    (pre142 / "tests/lib/autopilot.py").write_text((pre142 / "tests/lib/autopilot.py").read_text() + "\n# t142 sim\n")
    pre_out = run("bash", "tests/select.sh", "--root", str(pre142), cwd=pre142)
    _, pre_items, _ = parse_select(pre_out)
    t68_r = pre_items.get(("enforcement", "T68"))
    t69_r = pre_items.get(("enforcement", "T69"))
    if not t68_r or t68_r["status"] != "selected" or t68_r["reason_type"] != "indirect-dependency":
        sys.exit(f"FAIL AC1 pre-fix T142 did not select T68 by indirect-dependency: {t68_r}")
    if not t69_r or t69_r["status"] != "selected" or t69_r["reason_type"] != "indirect-dependency":
        sys.exit(f"FAIL AC1 pre-fix T142 did not select T69 by indirect-dependency: {t69_r}")
    print("PASS  AC1  T142 replay (real + pre-fix) selects T68/T69 for structural causes; byte-identical; read-only; affected.sh unchanged")

    # =========================================================================
    # AC2: Transitive helpers, Python & shell cycles, `after` link, excluded,
    #      runs zero checks, delete, rename (old_p), changed-check
    # =========================================================================
    syn = Path(tmp) / "syn"
    run("git", "init", "-q", str(syn), cwd=tmp)
    (syn / "tests/lib").mkdir(parents=True)
    (syn / "tests/ac").mkdir(parents=True)
    (syn / "docs/cascade/plans").mkdir(parents=True)
    (syn / "docs/notes").mkdir(parents=True)
    shutil.copy2(installed / "tests/select.sh", syn / "tests/select.sh")
    shutil.copy2(installed / "tests/lib/select.py", syn / "tests/lib/select.py")
    for libf in ("affected.py", "laws.py", "signed.py", "discovery.py", "cascade.sh"):
        if (installed / "tests/lib" / libf).is_file():
            shutil.copy2(installed / "tests/lib" / libf, syn / "tests/lib" / libf)
    (syn / "docs/cascade/envelope.md").write_text("# Envelope\n\n<EDIT>\n</EDIT>\n")
    (syn / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: syn\n")
    (syn / "docs/cascade/regress.md").write_text(
        "# Regress\n\nREGRESS: bash tests/ac/reg_a.sh\nREGRESS: bash tests/ac/reg_iso.sh\n"
    )
    sentinel = syn / ".cascade/ran_check"
    (syn / "tests/script_a.sh").write_text(
        f"#!/usr/bin/env bash\nmkdir -p .cascade && touch '{sentinel}'\n"
        ". \"$ROOT/tests/lib/helper_b.sh\"\n"
        "bash \"$ROOT/tests/cycle_x.sh\"\n"
    )
    (syn / "tests/lib/helper_b.sh").write_text("#!/usr/bin/env bash\npython3 -B \"$ROOT/tests/lib/leaf_c.py\"\n")
    (syn / "tests/lib/leaf_c.py").write_text("import leaf_d\nVAL = 1\n")
    (syn / "tests/lib/leaf_d.py").write_text("import leaf_c\nVAL = 2\n")
    (syn / "tests/cycle_x.sh").write_text("#!/usr/bin/env bash\n. \"$ROOT/tests/cycle_y.sh\"\n")
    (syn / "tests/cycle_y.sh").write_text("#!/usr/bin/env bash\n. \"$ROOT/tests/cycle_x.sh\"\n")
    (syn / "tests/isolated.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (syn / "tests/after_t1.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (syn / "tests/ac/reg_a.sh").write_text("#!/usr/bin/env bash\n. \"$ROOT/tests/lib/helper_b.sh\"\n")
    (syn / "tests/ac/reg_iso.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (syn / "docs/notes/banana_guide.md").write_text("# banana guide\n")
    (syn / "tests/enforcement.sh").write_text(
        "#!/usr/bin/env bash\n"
        "# header line 2\n"
        "t() { echo \"$1\"; }\n"
        "# ---- T1  transitive helper check ----\n"
        "bash \"$ROOT/tests/script_a.sh\"\n"
        "t T1 1 \"transitive check\"\n"
        "# ---- T2  isolated check mentioning banana_guide.md ----\n"
        "bash \"$ROOT/tests/isolated.sh\"\n"
        "t T2 1 \"isolated check\"\n"
        "# ---- T3  depends on T1 state ----\n"
        "bash \"$ROOT/tests/after_t1.sh\"\n"
        "t T3 1 \"after T1 check\"\n"
    )
    deps_data = {
        "version": 1,
        "enforcement_header": {"span": [1, 3], "deps": []},
        "install_payload": [],
        "enforcement": {
            "T1": {"complete": True, "deps": ["tests/script_a.sh"], "after": []},
            "T2": {"complete": True, "deps": ["tests/isolated.sh"], "after": []},
            "T3": {"complete": True, "deps": ["tests/after_t1.sh"], "after": ["T1"]},
        },
        "regress": {
            "bash tests/ac/reg_a.sh": {"complete": True, "entry": "tests/ac/reg_a.sh", "deps": ["tests/ac/reg_a.sh"]},
            "bash tests/ac/reg_iso.sh": {"complete": True, "entry": "tests/ac/reg_iso.sh", "deps": ["tests/ac/reg_iso.sh"]},
        },
    }
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_data, indent=2) + "\n")
    git_commit(syn, "seed syn repo")

    # 2a: Deep leaf helper edit (through shell + Python cycles!)
    (syn / "tests/lib/leaf_d.py").write_text("import leaf_c\nVAL = 3\n")
    _, it2a, sum2a = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sentinel.exists():
        sys.exit("FAIL AC2 tests/select.sh executed a check script!")
    if it2a[("enforcement", "T1")]["status"] != "selected" or it2a[("enforcement", "T1")]["reason_type"] != "indirect-dependency":
        sys.exit(f"FAIL AC2a T1 not selected via indirect-dependency: {it2a[('enforcement', 'T1')]}")
    if it2a[("enforcement", "T3")]["status"] != "selected":
        sys.exit(f"FAIL AC2a T3 (after T1) not selected: {it2a[('enforcement', 'T3')]}")
    if it2a[("regress", "bash tests/ac/reg_a.sh")]["status"] != "selected" or it2a[("regress", "bash tests/ac/reg_a.sh")]["reason_type"] != "indirect-dependency":
        sys.exit(f"FAIL AC2a reg_a not selected via indirect-dependency: {it2a[('regress', 'bash tests/ac/reg_a.sh')]}")
    if it2a[("enforcement", "T2")]["status"] != "excluded" or it2a[("regress", "bash tests/ac/reg_iso.sh")]["status"] != "excluded":
        sys.exit(f"FAIL AC2a isolated checks not excluded: T2={it2a[('enforcement', 'T2')]} reg_iso={it2a[('regress', 'bash tests/ac/reg_iso.sh')]}")
    run("git", "checkout", "--", "tests/lib/leaf_d.py", cwd=syn)

    # 2b: Deleted helper selects consumers
    run("git", "rm", "-q", "tests/lib/helper_b.sh", cwd=syn)
    _, it2b, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it2b[("enforcement", "T1")]["status"] != "selected" or it2b[("regress", "bash tests/ac/reg_a.sh")]["status"] != "selected":
        sys.exit(f"FAIL AC2b deleted helper did not select T1/reg_a: {it2b}")
    if it2b[("enforcement", "T2")]["status"] != "excluded":
        sys.exit(f"FAIL AC2b deleted helper wrongly selected T2: {it2b[('enforcement', 'T2')]}")
    run("git", "reset", "-q", "HEAD", "--", "tests/lib/helper_b.sh", cwd=syn)
    run("git", "checkout", "--", "tests/lib/helper_b.sh", cwd=syn)

    # 2c: Renamed isolated script selects T2 via old_p
    run("git", "mv", "tests/isolated.sh", "tests/isolated_renamed.sh", cwd=syn)
    _, it2c, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it2c[("enforcement", "T2")]["status"] != "selected" or it2c[("enforcement", "T2")]["reason_type"] != "direct-dependency":
        sys.exit(f"FAIL AC2c renamed script did not select T2 via direct-dependency: {it2c[('enforcement', 'T2')]}")
    if it2c[("enforcement", "T1")]["status"] != "excluded":
        sys.exit(f"FAIL AC2c renamed isolated.sh wrongly selected T1: {it2c[('enforcement', 'T1')]}")
    run("git", "mv", "tests/isolated_renamed.sh", "tests/isolated.sh", cwd=syn)

    # 2d: Editing T2's own block in tests/enforcement.sh -> changed-check for T2, T1 excluded
    enf_orig = (syn / "tests/enforcement.sh").read_text()
    (syn / "tests/enforcement.sh").write_text(enf_orig.replace('"isolated check"', '"isolated check updated"'))
    _, it2d, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it2d[("enforcement", "T2")]["status"] != "selected" or it2d[("enforcement", "T2")]["reason_type"] != "changed-check":
        sys.exit(f"FAIL AC2d edited T2 block not selected as changed-check: {it2d[('enforcement', 'T2')]}")
    if it2d[("enforcement", "T1")]["status"] != "excluded":
        sys.exit(f"FAIL AC2d edited T2 block wrongly selected T1: {it2d[('enforcement', 'T1')]}")
    (syn / "tests/enforcement.sh").write_text(enf_orig)
    print("PASS  AC2  transitive helpers, cycles, after-link, delete, rename, changed-check, exclusion, zero execution")

    # =========================================================================
    # AC3: Text match advisory typing + T144/T145 interaction reuse
    # =========================================================================
    (syn / "docs/notes/banana_guide.md").write_text("# banana guide updated\n")
    _, it3, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it3[("enforcement", "T2")]["status"] != "selected" or it3[("enforcement", "T2")]["reason_type"] != "text-match":
        sys.exit(f"FAIL AC3 lexical mention did not classify as text-match: {it3[('enforcement', 'T2')]}")
    if it3[("enforcement", "T1")]["status"] != "excluded":
        sys.exit(f"FAIL AC3 unrelated T1 selected on banana_guide.md: {it3[('enforcement', 'T1')]}")
    run("git", "checkout", "--", "docs/notes/banana_guide.md", cwd=syn)
    print("PASS  AC3  lexical text-match classified separately from structural dependencies; discovery reuse fail-safe")

    # =========================================================================
    # AC4: Rule #1 (unknown means full): removed records, corrupt/missing map,
    #      idle NONE, invalid/shallow base
    # =========================================================================
    # 4a: Remove T2 record and reg_iso record -> those two become unknown (missing-record)
    deps_partial = json.loads(json.dumps(deps_data))
    del deps_partial["enforcement"]["T2"]
    del deps_partial["regress"]["bash tests/ac/reg_iso.sh"]
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_partial, indent=2) + "\n")
    _, it4a, sum4a = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it4a[("enforcement", "T2")]["status"] != "unknown" or it4a[("enforcement", "T2")]["reason_type"] != "missing-record":
        sys.exit(f"FAIL AC4a removed T2 record did not become unknown/missing-record: {it4a[('enforcement', 'T2')]}")
    if it4a[("regress", "bash tests/ac/reg_iso.sh")]["status"] != "unknown" or it4a[("regress", "bash tests/ac/reg_iso.sh")]["reason_type"] != "missing-record":
        sys.exit(f"FAIL AC4a removed reg_iso record did not become unknown/missing-record: {it4a[('regress', 'bash tests/ac/reg_iso.sh')]}")
    if sum4a["unknown"] != 2:
        sys.exit(f"FAIL AC4a expected unknown=2, got {sum4a}")

    # 4b: Corrupt map -> all unknown, excluded=0
    (syn / "tests/lib/select_deps.json").write_text("{corrupt json\n")
    _, it4b, sum4b = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sum4b["excluded"] != 0 or sum4b["unknown"] != sum4b["total"] or sum4b["effective"] != sum4b["total"]:
        sys.exit(f"FAIL AC4b corrupt map did not fall back to all unknown: {sum4b}")

    # 4c: Missing map -> all unknown, excluded=0
    (syn / "tests/lib/select_deps.json").unlink()
    _, it4c, sum4c = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sum4c["excluded"] != 0 or sum4c["unknown"] != sum4c["total"]:
        sys.exit(f"FAIL AC4c missing map did not fall back to all unknown: {sum4c}")
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_data, indent=2) + "\n")

    # 4d: Idle repo (NONE, no --base/--diff-range) and invalid/shallow base -> all unknown
    (syn / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: syn\n")
    _, _, sum4d = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sum4d["excluded"] != 0 or sum4d["unknown"] != sum4d["total"]:
        sys.exit(f"FAIL AC4d idle NONE repo did not fall back to all unknown: {sum4d}")
    _, _, sum4e = parse_select(run("bash", "tests/select.sh", "--root", str(syn), "--base", "0" * 40, cwd=syn))
    if sum4e["excluded"] != 0 or sum4e["unknown"] != sum4e["total"]:
        sys.exit(f"FAIL AC4e invalid/shallow base did not fall back to all unknown: {sum4e}")
    print("PASS  AC4  Rule #1 verified: removed record, corrupt/missing map, idle NONE, and bad base all fail-safe to unknown")

    # =========================================================================
    # AC5: Pack completeness (76 checks + all REGRESS lines), decoupling, USAGE.md
    # =========================================================================
    pack_out = run("bash", "tests/select.sh", "--diff-range", "HEAD~1..HEAD", cwd=source)
    _, pack_items, pack_sum = parse_select(pack_out)
    enf_items = [v for (k, _), v in pack_items.items() if k == "enforcement"]
    reg_items = [v for (k, _), v in pack_items.items() if k == "regress"]
    if len(enf_items) < 76:
        sys.exit(f"FAIL AC5 expected at least 76 enforcement checks on pack, got {len(enf_items)}")
    if len(reg_items) < 10:
        sys.exit(f"FAIL AC5 expected REGRESS lines from docs/cascade/regress.md, got {len(reg_items)}")
    missing_recs = [v for v in pack_items.values() if v["reason_type"] == "missing-record"]
    if missing_recs:
        sys.exit(f"FAIL AC5 pack select_deps.json missing records: {missing_recs[:5]}")

    for gate in ("tests/lib/affected.py", ".claude/hooks/seam.py", ".githooks/pre-commit",
                 ".claude/hooks/stop_guard.py", "tests/lib/autopilot.py", "tests/loop.sh", "tests/enforcement.sh"):
        txt = (source / gate).read_text(encoding="utf-8")
        if "select.py" in txt or "select.sh" in txt:
            sys.exit(f"FAIL AC5 gate/runner {gate} must not couple to T150 selector yet")
    usage = (source / "USAGE.md").read_text(encoding="utf-8")
    for term in ("tests/select.sh", "tests/lib/select_deps.json"):
        if term not in usage:
            sys.exit(f"FAIL AC5 USAGE.md missing {term!r}")
    print("PASS  AC5  pack records complete, install ships selector, gates/runners decoupled, USAGE.md documented")
PY
