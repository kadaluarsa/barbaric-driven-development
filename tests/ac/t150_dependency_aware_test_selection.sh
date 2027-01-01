#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t150-dependency-aware-test-selection (v2, after C1–C10 critique).
# Exercises live pack + installed copies (install.sh --no-plugin):
#   AC1: T142 replay (real range reading B's tree via git show C10 + pre-fix synthetic T142 diff) selects
#        T68 and T69 with status=selected & structural causes (never unknown/text-match, C1) plus T8 via
#        mkrepo helper deps (C4); byte-identical across runs; read-only; affected.sh unchanged.
#   AC2: Full tests/lib copy (C3), transitive shell+Python helpers with both Python & shell cycles, `after`
#        link, shared_groups T22-T24 else-branch edit (C9), isolated exclusion, zero check execution,
#        delete, rename (old_p), changed-check.
#   AC3: Lexical text-match typing + real T144/T145 discovery.py interaction-row reuse selecting a REGRESS
#        line (citing docs/cascade/regress.md:<line>) + red twin proving removal drops that selection (C7).
#   AC4: Rule #1 (unknown means full): removed check/regress record, corrupt/missing map, idle NONE,
#        invalid base, real `git clone --depth 1` shallow clone (C8), unmapped non-doc file emitting
#        `UNMAPPED` (C8), and unresolved dynamic shell target in follow_deps (C8).
#   AC5: Frozen T150 baseline completeness (forward-compatible as regress.md grows, C5), install.sh ships
#        select.sh + test_select.py (no stdlib select shadowing, C2) + select_deps.json, affected.py/seam.py
#        decoupled & loop.sh behavioral parity with selector absent (C6), USAGE.md documented.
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
    unmapped = []
    summary = None
    for line in out.splitlines():
        if line.startswith("SELECT  "):
            m = re.match(r"^SELECT  base=(\S+)  changed=(\d+)  mode=(diff|full)$", line)
            if not m:
                sys.exit(f"FAIL unparseable SELECT header: {line}")
            hdr = dict(base=m.group(1), changed=int(m.group(2)), mode=m.group(3))
        elif line.startswith("UNMAPPED  "):
            unmapped.append(line.split("  ", 1)[1].strip())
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
    return hdr, items, unmapped, summary


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # C2: Verify install.sh ships test_select.py (NEVER select.py) and importing subprocess from tests/lib works!
    if (source / "tests/lib/select.py").exists() or (installed / "tests/lib/select.py").exists():
        sys.exit("FAIL AC5 C2 tests/lib/select.py shadows Python stdlib select; must use test_select.py")
    for rel in ("tests/select.sh", "tests/lib/test_select.py", "tests/lib/select_deps.json"):
        if not (installed / rel).is_file():
            sys.exit(f"FAIL AC5 install.sh did not ship {rel}")
    run(sys.executable, "-B", "-c", "import subprocess, select; assert hasattr(select, 'select')",
        cwd=installed / "tests/lib")

    # =========================================================================
    # AC1: T142 replay (live repo + synthetic pre-fix T142 diff), C1/C4/C10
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

    hdr1, items1, _, sum1 = parse_select(t142_out1)
    if hdr1["mode"] != "diff" or sum1["selected"] < 2:
        sys.exit(f"FAIL AC1 C1 T142 replay did not produce structural selections: hdr={hdr1} sum={sum1}")
    for tid, expected_src_tokens in [
        ("T68", ("t68_law_retirement.sh", ".githooks", "tests/lib", "autopilot.py", "enforcement.sh")),
        ("T69", ("t69_gradle_tuning.sh", "install.sh", "tests/lib", "discovery", "enforcement.sh")),
    ]:
        rec = items1.get(("enforcement", tid))
        if not rec or rec["status"] != "selected":
            sys.exit(f"FAIL AC1 C1 T142 replay must select {tid} (not unknown/excluded): {rec}")
        if rec["reason_type"] not in ("changed-check", "direct-dependency", "indirect-dependency"):
            sys.exit(f"FAIL AC1 C1 T142 replay selected {tid} without structural cause: {rec}")
        if not any(tok in rec["source"] or tok in rec["reason"] for tok in expected_src_tokens):
            sys.exit(f"FAIL AC1 C10 T142 replay cited wrong cause for {tid}: {rec}")

    # Synthetic pre-fix T142 diff: ONLY hooks + autopilot + new discovery files changed
    # (NOT t69_gradle_tuning.sh and NOT enforcement.sh!) -> proves T68, T69, AND T8 (C4)!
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
    shutil.copy2(source / "tests/discovery.sh", pre142 / "tests/discovery.sh")
    shutil.copy2(source / "tests/lib/discovery.py", pre142 / "tests/lib/discovery.py")
    (pre142 / ".githooks/pre-commit").write_text((pre142 / ".githooks/pre-commit").read_text() + "\n# t142 sim\n")
    (pre142 / "tests/lib/autopilot.py").write_text((pre142 / "tests/lib/autopilot.py").read_text() + "\n# t142 sim\n")
    pre_out = run("bash", "tests/select.sh", "--root", str(pre142), cwd=pre142)
    _, pre_items, _, _ = parse_select(pre_out)
    t68_r = pre_items.get(("enforcement", "T68"))
    t69_r = pre_items.get(("enforcement", "T69"))
    t8_r = pre_items.get(("enforcement", "T8"))
    if not t68_r or t68_r["status"] != "selected" or t68_r["reason_type"] != "indirect-dependency":
        sys.exit(f"FAIL AC1 pre-fix T142 did not select T68 by indirect-dependency: {t68_r}")
    if not t69_r or t69_r["status"] != "selected" or t69_r["reason_type"] != "indirect-dependency":
        sys.exit(f"FAIL AC1 pre-fix T142 did not select T69 by indirect-dependency: {t69_r}")
    if not t8_r or t8_r["status"] != "selected" or t8_r["reason_type"] != "direct-dependency":
        sys.exit(f"FAIL AC1 C4 .githooks/pre-commit edit did not select T8 via mkrepo direct-dependency: {t8_r}")
    print("PASS  AC1  T142 replay (real + pre-fix) selects T68/T69/T8 for structural causes; deterministic; read-only; affected.sh unchanged")

    # =========================================================================
    # AC2: Full tests/lib copy (C3), transitive helpers, cycles, after-link,
    #      shared_groups T22-T24 else edit (C9), delete, rename, changed-check
    # =========================================================================
    syn = Path(tmp) / "syn"
    run("git", "init", "-q", str(syn), cwd=tmp)
    shutil.copytree(installed / "tests/lib", syn / "tests/lib")
    shutil.copy2(installed / "tests/select.sh", syn / "tests/select.sh")
    (syn / "tests/ac").mkdir(parents=True)
    (syn / "docs/cascade/plans").mkdir(parents=True)
    (syn / "docs/notes").mkdir(parents=True)
    (syn / "src").mkdir(parents=True)
    (syn / "docs/cascade/envelope.md").write_text("# Envelope\n\n<EDIT>\n</EDIT>\n")
    (syn / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: syn\n")
    (syn / "docs/cascade/regress.md").write_text(
        "# Regress\n\n"
        "REGRESS: bash tests/ac/reg_a.sh\n"
        "REGRESS: bash tests/ac/reg_iso.sh\n"
        "REGRESS: bash tests/ac/reg_disc.sh src/widget.py\n"
    )
    (syn / "src/widget.py").write_text("W = 1\n")
    (syn / "docs/cascade/plans/05b-syn.md").write_text(
        "# Plan\n\n## In scope this execute\n\n- [ ] `src/widget.py`\n"
    )
    (syn / "docs/cascade/05b-syn.md").write_text(
        "# Spec\n\n## Law discovery\n\n```json\n"
        + json.dumps({"version": 1, "slice": "syn", "phase": "design",
                      "examined": ["src/widget.py:1"], "laws": [],
                      "interaction": "widget", "verdict": "clear", "reason": "ok", "findings": []})
        + "\n```\n"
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
    (syn / "tests/dyn_script.sh").write_text("#!/usr/bin/env bash\nbash \"$UNKNOWN_DIR/mystery.sh\"\n")
    (syn / "tests/ac/reg_a.sh").write_text("#!/usr/bin/env bash\n. \"$ROOT/tests/lib/helper_b.sh\"\n")
    (syn / "tests/ac/reg_iso.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (syn / "tests/ac/reg_disc.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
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
        "# ---- T22  shared install guard ----\n"
        "if [[ -f \"$ROOT/install.sh\" ]]; then\n"
        "  t T22 1 \"shared 22\"\n"
        "  # ---- T23  shared 23 ----\n"
        "  t T23 1 \"shared 23\"\n"
        "  # ---- T24  shared 24 ----\n"
        "  t T24 1 \"shared 24\"\n"
        "else\n"
        "  echo \"SKIP T22-T24\"\n"
        "fi\n"
    )
    deps_data = {
        "version": 1,
        "header_deps": [],
        "helpers": {},
        "shared_groups": [["T22", "T23", "T24"]],
        "install_payload": [],
        "enforcement": {
            "T1": {"complete": True, "deps": ["tests/script_a.sh"], "after": []},
            "T2": {"complete": True, "deps": ["tests/isolated.sh"], "after": []},
            "T3": {"complete": True, "deps": ["tests/after_t1.sh"], "after": ["T1"]},
            "T22": {"complete": True, "deps": ["tests/isolated.sh"], "after": []},
            "T23": {"complete": True, "deps": ["tests/isolated.sh"], "after": []},
            "T24": {"complete": True, "deps": ["tests/isolated.sh"], "after": []},
        },
        "regress": {
            "bash tests/ac/reg_a.sh": {"complete": True, "entry": "tests/ac/reg_a.sh", "deps": ["tests/ac/reg_a.sh"]},
            "bash tests/ac/reg_iso.sh": {"complete": True, "entry": "tests/ac/reg_iso.sh", "deps": ["tests/ac/reg_iso.sh"]},
            "bash tests/ac/reg_disc.sh src/widget.py": {"complete": True, "entry": "tests/ac/reg_disc.sh", "deps": ["tests/ac/reg_disc.sh"]},
        },
    }
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_data, indent=2) + "\n")
    git_commit(syn, "seed syn repo")

    # 2a: Deep leaf helper edit (through shell + Python cycles!)
    (syn / "tests/lib/leaf_d.py").write_text("import leaf_c\nVAL = 3\n")
    _, it2a, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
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
    _, it2b, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it2b[("enforcement", "T1")]["status"] != "selected" or it2b[("regress", "bash tests/ac/reg_a.sh")]["status"] != "selected":
        sys.exit(f"FAIL AC2b deleted helper did not select T1/reg_a: {it2b}")
    if it2b[("enforcement", "T2")]["status"] != "excluded":
        sys.exit(f"FAIL AC2b deleted helper wrongly selected T2: {it2b[('enforcement', 'T2')]}")
    run("git", "reset", "-q", "HEAD", "--", "tests/lib/helper_b.sh", cwd=syn)
    run("git", "checkout", "--", "tests/lib/helper_b.sh", cwd=syn)

    # 2c: Renamed isolated script selects T2 via old_p AND emits UNMAPPED on unmapped dest (T156 F04)
    run("git", "mv", "tests/isolated.sh", "tests/isolated_renamed.sh", cwd=syn)
    _, it2c, unm2c, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it2c[("enforcement", "T2")]["status"] != "selected" or it2c[("enforcement", "T2")]["reason_type"] != "direct-dependency":
        sys.exit(f"FAIL AC2c renamed script did not select T2 via direct-dependency: {it2c[('enforcement', 'T2')]}")
    if "tests/isolated_renamed.sh" not in unm2c or it2c[("enforcement", "T1")]["status"] != "unknown":
        sys.exit(f"FAIL AC2c unmapped rename destination did not emit UNMAPPED / turn T1 unknown: unmapped={unm2c} T1={it2c[('enforcement', 'T1')]}")
    run("git", "mv", "tests/isolated_renamed.sh", "tests/isolated.sh", cwd=syn)

    # 2d: Editing T2's own block -> changed-check for T2, T1 excluded
    enf_orig = (syn / "tests/enforcement.sh").read_text()
    (syn / "tests/enforcement.sh").write_text(enf_orig.replace('"isolated check"', '"isolated check updated"'))
    _, it2d, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it2d[("enforcement", "T2")]["status"] != "selected" or it2d[("enforcement", "T2")]["reason_type"] != "changed-check":
        sys.exit(f"FAIL AC2d edited T2 block not selected as changed-check: {it2d[('enforcement', 'T2')]}")
    if it2d[("enforcement", "T1")]["status"] != "excluded":
        sys.exit(f"FAIL AC2d edited T2 block wrongly selected T1: {it2d[('enforcement', 'T1')]}")

    # 2e: C9 — editing shared `else` branch after T24 selects ALL THREE (T22, T23, T24)!
    (syn / "tests/enforcement.sh").write_text(enf_orig.replace('SKIP T22-T24', 'SKIP T22-T24 updated'))
    _, it2e, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    for tid in ("T22", "T23", "T24"):
        if it2e[("enforcement", tid)]["status"] != "selected":
            sys.exit(f"FAIL AC2e C9 shared else-branch edit did not select {tid}: {it2e[('enforcement', tid)]}")
    if it2e[("enforcement", "T1")]["status"] != "excluded":
        sys.exit(f"FAIL AC2e C9 shared else-branch edit wrongly selected T1: {it2e[('enforcement', 'T1')]}")
    (syn / "tests/enforcement.sh").write_text(enf_orig)
    print("PASS  AC2  transitive helpers, cycles, after-link, shared T22-T24 guard, delete, rename, changed-check, zero execution")

    # =========================================================================
    # AC3: Text match advisory typing + real T144/T145 discovery reuse + red twin (C7)
    # =========================================================================
    (syn / "docs/notes/banana_guide.md").write_text("# banana guide updated\n")
    _, it3a, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it3a[("enforcement", "T2")]["status"] != "selected" or it3a[("enforcement", "T2")]["reason_type"] != "text-match":
        sys.exit(f"FAIL AC3a lexical mention did not classify as text-match: {it3a[('enforcement', 'T2')]}")
    if it3a[("enforcement", "T1")]["status"] != "excluded":
        sys.exit(f"FAIL AC3a unrelated T1 selected on banana_guide.md: {it3a[('enforcement', 'T1')]}")
    run("git", "checkout", "--", "docs/notes/banana_guide.md", cwd=syn)

    # C7: Edit src/widget.py (only linked to reg_disc.sh via T144/T145 discovery regression-command row!)
    (syn / "src/widget.py").write_text("W = 2\n")
    _, it3b, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    rd = it3b[("regress", "bash tests/ac/reg_disc.sh src/widget.py")]
    if rd["status"] != "selected" or rd["reason_type"] != "indirect-dependency" or not rd["source"].startswith("docs/cascade/regress.md:"):
        sys.exit(f"FAIL AC3b C7 T144/T145 discovery row did not select reg_disc.sh with regress.md:<line>: {rd}")
    # Red twin: without tests/lib/discovery.py, reg_disc.sh is NOT selected by indirect-dependency!
    syn_nodisc = Path(tmp) / "syn_nodisc"
    shutil.copytree(syn, syn_nodisc)
    (syn_nodisc / "tests/lib/discovery.py").unlink()
    _, it3_rt, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn_nodisc), cwd=syn_nodisc))
    rd_rt = it3_rt[("regress", "bash tests/ac/reg_disc.sh src/widget.py")]
    if rd_rt["status"] == "selected" and rd_rt["reason_type"] == "indirect-dependency":
        sys.exit(f"FAIL AC3b C7 red twin still selected reg_disc.sh as indirect-dependency without discovery.py: {rd_rt}")
    run("git", "checkout", "--", "src/widget.py", cwd=syn)
    print("PASS  AC3  text-match typed separately; T144/T145 discovery interaction reuse + red twin verified")

    # =========================================================================
    # AC4: Rule #1 (unknown means full): removed records, corrupt/missing map,
    #      idle NONE, invalid base, shallow --depth 1 clone, unmapped file, unresolved dynamic ref (C8)
    # =========================================================================
    deps_partial = json.loads(json.dumps(deps_data))
    del deps_partial["enforcement"]["T2"]
    del deps_partial["regress"]["bash tests/ac/reg_iso.sh"]
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_partial, indent=2) + "\n")
    _, it4a, _, sum4a = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it4a[("enforcement", "T2")]["status"] != "unknown" or it4a[("enforcement", "T2")]["reason_type"] != "missing-record":
        sys.exit(f"FAIL AC4a removed T2 record did not become unknown/missing-record: {it4a[('enforcement', 'T2')]}")
    if it4a[("regress", "bash tests/ac/reg_iso.sh")]["status"] != "unknown" or it4a[("regress", "bash tests/ac/reg_iso.sh")]["reason_type"] != "missing-record":
        sys.exit(f"FAIL AC4a removed reg_iso record did not become unknown/missing-record: {it4a[('regress', 'bash tests/ac/reg_iso.sh')]}")

    # 4b: Corrupt & missing map -> all unknown, excluded=0
    (syn / "tests/lib/select_deps.json").write_text("{corrupt json\n")
    _, _, _, sum4b = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sum4b["excluded"] != 0 or sum4b["unknown"] != sum4b["total"]:
        sys.exit(f"FAIL AC4b corrupt map did not fall back to all unknown: {sum4b}")
    (syn / "tests/lib/select_deps.json").unlink()
    _, _, _, sum4c = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sum4c["excluded"] != 0 or sum4c["unknown"] != sum4c["total"]:
        sys.exit(f"FAIL AC4c missing map did not fall back to all unknown: {sum4c}")

    # 4d: C8 — unresolved dynamic path in follow_deps marks that check unknown
    deps_dyn = json.loads(json.dumps(deps_data))
    deps_dyn["enforcement"]["T2"]["deps"] = ["tests/dyn_script.sh"]
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_dyn, indent=2) + "\n")
    _, it4_dyn, _, _ = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if it4_dyn[("enforcement", "T2")]["status"] != "unknown" or it4_dyn[("enforcement", "T2")]["reason_type"] != "unproven-scope":
        sys.exit(f"FAIL AC4d C8 unresolved dynamic path did not mark T2 unknown/unproven-scope: {it4_dyn[('enforcement', 'T2')]}")
    (syn / "tests/lib/select_deps.json").write_text(json.dumps(deps_data, indent=2) + "\n")

    # 4e: C8 — unmapped non-doc changed file emits UNMAPPED and leaves excluded=0!
    (syn / "src/unmapped_engine.py").write_text("X = 1\n")
    _, _, unm4e, sum4e = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if "src/unmapped_engine.py" not in unm4e or sum4e["excluded"] != 0:
        sys.exit(f"FAIL AC4e C8 unmapped file did not emit UNMAPPED and prevent exclusions: unm={unm4e} sum={sum4e}")
    (syn / "src/unmapped_engine.py").unlink()

    # 4f: Idle NONE, invalid base, and real `git clone --depth 1` shallow clone (C8)!
    (syn / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: syn\n")
    _, _, _, sum4f = parse_select(run("bash", "tests/select.sh", "--root", str(syn), cwd=syn))
    if sum4f["excluded"] != 0 or sum4f["unknown"] != sum4f["total"]:
        sys.exit(f"FAIL AC4f idle NONE did not fall back to all unknown: {sum4f}")
    _, _, _, sum4g = parse_select(run("bash", "tests/select.sh", "--root", str(syn), "--base", "0" * 40, cwd=syn))
    if sum4g["excluded"] != 0 or sum4g["unknown"] != sum4g["total"]:
        sys.exit(f"FAIL AC4g invalid base did not fall back to all unknown: {sum4g}")
    (syn / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: syn\n")
    (syn / "src/widget.py").write_text("W = 2\n")
    git_commit(syn, "commit 2 for shallow clone")
    (syn / "src/widget.py").write_text("W = 3\n")
    git_commit(syn, "commit 3 for shallow clone")
    shallow = Path(tmp) / "shallow"
    run("git", "clone", "--depth", "1", f"file://{syn}", str(shallow), cwd=tmp)
    _, _, _, sum4h = parse_select(run("bash", "tests/select.sh", "--root", str(shallow), cwd=shallow))
    if sum4h["excluded"] != 0 or sum4h["unknown"] != sum4h["total"]:
        sys.exit(f"FAIL AC4h C8 real --depth 1 shallow clone did not fall back to all unknown: {sum4h}")
    print("PASS  AC4  Rule #1 verified: removed record, corrupt/missing map, unresolved ref, UNMAPPED, NONE, bad base, and shallow clone")

    # =========================================================================
    # AC5: Frozen T150 baseline completeness (C5), decoupling & loop parity (C6), USAGE.md
    # =========================================================================
    pack_out = run("bash", "tests/select.sh", "--diff-range", "HEAD~1..HEAD", cwd=source)
    _, pack_items, _, _ = parse_select(pack_out)
    baseline_enf = [
        "T8", "T9", "T10", "T11", "T12", "T13", "T14", "T15", "T17", "T18", "T19", "T20", "T21",
        "T22", "T23", "T24", "T25", "T26", "T27", "T28", "T29", "T30", "T31", "T32", "T34", "T35",
        "T36", "T49", "T48", "T47", "T46", "T45", "T44", "T43", "T42", "T41", "T40", "T39", "T33",
        "T38", "T37", "T16", "T50", "T51", "T52", "T53", "T54", "T57", "T58", "T59", "T60", "T61",
        "T62", "T63", "T64", "T66", "T65", "T67", "T68", "T69", "T74", "T77", "T78", "T79", "T80",
        "T81", "T82", "T83", "T84", "T85", "T87", "T89", "T90", "T91", "T93", "T96",
    ]
    baseline_reg = [
        "bash tests/ac/t68_law_retirement.sh",
        "bash tests/ac/t69_gradle_tuning.sh",
        "bash tests/ac/t142_discovery.sh",
        "bash tests/ac/t143_discovery_decisions.sh",
        "bash tests/ac/t144_discovery_impact.sh",
        "bash tests/ac/t145_discovery_execution.sh",
        "bash tests/ac/t149_validator_runtime_telemetry.sh",
    ]
    for tid in baseline_enf:
        rec = pack_items.get(("enforcement", tid))
        if not rec or rec["reason_type"] == "missing-record":
            sys.exit(f"FAIL AC5 C5 baseline enforcement check {tid} missing record: {rec}")
    for cmd in baseline_reg:
        rec = pack_items.get(("regress", cmd))
        if not rec or rec["reason_type"] == "missing-record":
            sys.exit(f"FAIL AC5 C5 baseline REGRESS line {cmd!r} missing record: {rec}")

    # C6: Permanent non-coupling on affected.py and seam.py (Rule #6), plus behavioral loop.sh parity
    for gate in ("tests/lib/affected.py", ".claude/hooks/seam.py"):
        txt = (source / gate).read_text(encoding="utf-8")
        if "test_select.py" in txt or "select.sh" in txt:
            sys.exit(f"FAIL AC5 C6 {gate} must never couple to test selection (Rule #6)")
    lp_repo = Path(tmp) / "lp_repo"
    run("git", "init", "-q", str(lp_repo), cwd=tmp)
    for folder in ("tests", ".githooks"):
        shutil.copytree(installed / folder, lp_repo / folder)
    (lp_repo / "tests/oracle.sh").unlink()
    (lp_repo / "tests/lib/oracle.py").unlink()
    (lp_repo / "docs/cascade/laws").mkdir(parents=True)
    (lp_repo / "docs/cascade/envelope.md").write_text("# Envelope\n\n<EDIT>\n</EDIT>\n")
    (lp_repo / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: lp\n")
    (lp_repo / "docs/cascade/goal.md").write_text("```\nGOAL_STAGE: 05b\nGOAL_SLICE: lp\nVALIDATOR: true\n```\n")
    git_commit(lp_repo, "seed loop parity repo")
    norm = lambda s: re.sub(r"\(\d+s\)", "(Ns)", s)
    lp1 = norm(run("bash", "tests/loop.sh", cwd=lp_repo, needle="LOOP 1/1"))
    (lp_repo / "tests/select.sh").unlink()
    (lp_repo / "tests/lib/test_select.py").unlink()
    lp2 = norm(run("bash", "tests/loop.sh", cwd=lp_repo, needle="LOOP 1/1"))
    if lp1 != lp2:
        sys.exit(f"FAIL AC5 C6 removing selector changed loop.sh output:\n{lp1}\n---\n{lp2}")

    usage = (source / "USAGE.md").read_text(encoding="utf-8")
    for term in ("tests/select.sh", "tests/lib/select_deps.json"):
        if term not in usage:
            sys.exit(f"FAIL AC5 USAGE.md missing {term!r}")
    print("PASS  AC5  frozen baseline complete, no stdlib shadowing, affected/seam decoupled, loop parity, USAGE.md documented")
PY
