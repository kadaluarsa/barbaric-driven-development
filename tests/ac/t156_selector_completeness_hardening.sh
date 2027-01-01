#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t156-selector-completeness-hardening (AC1-AC6 + external red twins).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

python3 -B - "$ROOT" "$TMP" <<'PY'
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])
BASELINE_MAIN = "cc59ed4"

BASE_ENV = os.environ.copy()
for k in list(BASE_ENV):
    if k.startswith(("GIT_", "CASCADE_", "BDD_FORCE_FULL", "BDD_TARGETED", "BDD_SKIP_ESCALATE",
                     "BDD_SHADOW", "BDD_SELECTIVE_EDGE", "BDD_MUTANT_RUN", "BDD_STUB_SELECT_FILE")):
        BASE_ENV.pop(k, None)
BASE_ENV.update({
    "GIT_AUTHOR_NAME": "t",
    "GIT_AUTHOR_EMAIL": "t@t",
    "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@t",
    "BDD_LOOP_CACHE": "off",
    "BDD_LOG_SRC": "test",
    "HOME": str(TMP / "nohome"),
})
(TMP / "nohome").mkdir(parents=True, exist_ok=True)


def run(cmd, cwd, env=None, ok=True, needle=None):
    e = BASE_ENV.copy()
    if env:
        e.update(env)
    p = subprocess.run(cmd, cwd=str(cwd), env=e, capture_output=True, text=True)
    out = p.stdout + p.stderr
    if ok and p.returncode != 0:
        sys.exit(f"FAIL cmd={cmd} rc={p.returncode}\n{out}")
    if not ok and p.returncode == 0:
        sys.exit(f"FAIL expected non-zero cmd={cmd}\n{out}")
    if needle and needle not in out:
        sys.exit(f"FAIL missing needle={needle!r} in cmd={cmd}\n{out}")
    return p.returncode, p.stdout, p.stderr


def gcommit(repo: Path, msg: str):
    if not (repo / ".git").is_dir():
        sys.exit(f"FAIL safety: refusing to commit in non-independent repo {repo}")
    run(["git", "add", "-A"], repo)
    run(["git", "-c", "core.hooksPath=/dev/null", "commit", "-qm", msg], repo)


def sel_json(repo: Path, extra=None, script: Path | None = None, env=None) -> dict:
    sc = script or (repo / "tests/lib/test_select.py")
    _, out, _ = run([sys.executable, "-B", str(sc), "--root", str(repo), "--json"] + (extra or []), repo, env=env)
    return json.loads(out)


def compute_payload_digest(obj: dict) -> str:
    keys = ("version", "base", "diff_fp", "mode", "unproven", "category", "changed", "unmapped", "enforcement_blocks", "items", "summary")
    body = {k: obj[k] for k in keys}
    return hashlib.sha256(json.dumps(body, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def copy_external_lib(name: str) -> Path:
    dst = TMP / name
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(ROOT / "tests/lib", dst)
    return dst


def mutate_once(path: Path, anchor: str, replacement: str, label: str):
    src = path.read_text(encoding="utf-8")
    cnt = src.count(anchor)
    if cnt != 1:
        sys.exit(f"FAIL {label} expected exactly 1 occurrence of anchor {anchor!r} in {path.name}, found {cnt}")
    path.write_text(src.replace(anchor, replacement, 1), encoding="utf-8")


def make_pack_copy(name: str) -> Path:
    """Isolated copy of pack repo with its own .git directory (safe from linked-worktree metadata hazard, C3)."""
    dst = TMP / name
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(ROOT, dst, ignore=shutil.ignore_patterns(".git", ".cascade", ".worktrees", "__pycache__"))
    run(["git", "init", "-q"], dst)
    run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], dst)
    if not (dst / ".git").is_dir():
        sys.exit(f"FAIL C3 pack copy {dst} does not have isolated .git directory")
    (dst / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: none\n", encoding="utf-8")
    gcommit(dst, "pack snapshot")
    (dst / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-pack\n", encoding="utf-8")
    gcommit(dst, "open s-pack")
    return dst


def make_syn_repo(name: str, with_stub_hook: bool = False) -> Path:
    r = TMP / name
    if r.exists():
        shutil.rmtree(r)
    r.mkdir(parents=True)
    run(["git", "init", "-q"], r)
    run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], r)
    shutil.copytree(ROOT / "tests/lib", r / "tests/lib")
    if with_stub_hook:
        ts = r / "tests/lib/test_select.py"
        orig = ts.read_text(encoding="utf-8")
        marker = 'if __name__ == "__main__":\n'
        hook = (
            'if __name__ == "__main__":\n'
            "    if os.environ.get('BDD_STUB_SELECT_FILE'):\n"
            "        sys.stdout.write(open(os.environ['BDD_STUB_SELECT_FILE'], encoding='utf-8').read())\n"
            "        raise SystemExit(0)\n"
        )
        if marker not in orig:
            sys.exit("FAIL C4 could not locate __main__ guard in test_select.py")
        ts.write_text(orig.replace(marker, hook, 1), encoding="utf-8")
    for s in ("select.sh", "shadow.sh", "val_escalate.sh", "selective.sh"):
        shutil.copy2(ROOT / "tests" / s, r / "tests" / s)
    for d in ("docs/cascade/laws", "docs/notes", "src/billing", "src/auth", "src/common",
              "src/features/billing", "src/features/auth", ".claude/hooks", "tests/ac"):
        (r / d).mkdir(parents=True, exist_ok=True)
    (r / "docs/cascade/envelope.md").write_text("# Envelope\n\n<EDIT>\n</EDIT>\n", encoding="utf-8")
    (r / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: none\n", encoding="utf-8")
    (r / "docs/cascade/goal.md").write_text("# Goal\n", encoding="utf-8")
    (r / "docs/notes/readme.md").write_text("# Inert note\n", encoding="utf-8")
    (r / "LICENSE").write_text("MIT\n", encoding="utf-8")
    (r / "USAGE.md").write_text("# Usage\n", encoding="utf-8")
    (r / ".gitignore").write_text(".cascade/\n", encoding="utf-8")
    (r / "src/billing/ledger.py").write_text("L = 1\n", encoding="utf-8")
    (r / "src/auth/login.py").write_text("A = 1\n", encoding="utf-8")
    (r / "src/common/util.py").write_text("U = 1\n", encoding="utf-8")
    (r / "src/features/billing/a.py").write_text("FB = 1\n", encoding="utf-8")
    (r / "src/features/auth/b.py").write_text("FA = 1\n", encoding="utf-8")
    (r / "tests/test_billing.py").write_text("def test_ok(): pass\n", encoding="utf-8")
    (r / "tests/test_auth.py").write_text("def test_auth(): pass\n", encoding="utf-8")
    (r / ".claude/hooks/helper_h.py").write_text("H = 1\n", encoding="utf-8")
    (r / ".claude/hooks/consumer_h.py").write_text("from . import helper_h\n", encoding="utf-8")
    (r / "tests/lib/leaf_only.py").write_text("LEAF = 1\n", encoding="utf-8")
    (r / "tests/lib/mid_del.py").write_text("import leaf_only\nMID = 1\n", encoding="utf-8")
    (r / "tests/lib/entry_del.py").write_text("import mid_del\nENT = 1\n", encoding="utf-8")
    (r / "tests/lib/rooted_dep.sh").write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
    (r / "tests/lib/sh_consumer.sh").write_text(
        "#!/usr/bin/env bash\n"
        "grep -q Usage USAGE.md\n"
        'bash "$ROOT/tests/lib/rooted_dep.sh"\n'
        "if false; then bash tests/ac/nonexistent_fixture.sh; fi\n",
        encoding="utf-8",
    )
    (r / "tests/ac/reg_a.sh").write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
    (r / "tests/ac/reg_b.sh").write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
    (r / "docs/cascade/regress.md").write_text(
        "# Regress\n\nREGRESS: bash tests/ac/reg_a.sh\nREGRESS: bash tests/ac/reg_b.sh\n",
        encoding="utf-8",
    )
    enf = (
        "#!/usr/bin/env bash\n"
        "set -uo pipefail\n"
        'ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"\n'
        "fail=0\n"
        't() { echo "PASS  $1  $3"; }\n'
        "# ---- T1 / T2  shared pair ----\n"
        "if true; then\n"
        "  echo ran_pair >> \"$ROOT/.sent_pair\"\n"
        '  t T1 1 "pair one"\n'
        "  # ---- T2  indented subheader inside conditional ----\n"
        '  t T2 1 "pair two"\n'
        "fi\n"
        "# ---- T3  isolated check ----\n"
        "echo ran_t3 >> \"$ROOT/.sent_t3\"\n"
        't T3 1 "isolated three"\n'
        'if [[ "$fail" -ne 0 ]]; then exit 1; fi\n'
    )
    (r / "tests/enforcement.sh").write_text(enf, encoding="utf-8")
    (r / "tests/enforcement.sh").chmod(0o755)
    deps = {
        "version": 1,
        "header_deps": [],
        "helpers": {},
        "shared_groups": [["T1", "T2"]],
        "install_payload": ["tests/*", "tests/lib/", "USAGE.md"],
        "enforcement": {
            "T1": {"complete": True, "deps": ["src/billing/ledger.py"], "after": []},
            "T2": {"complete": True, "deps": ["src/auth/login.py"], "after": []},
            "T3": {"complete": True, "deps": [".claude/hooks/consumer_h.py"], "after": []},
        },
        "regress": {
            "bash tests/ac/reg_a.sh": {"complete": True, "entry": "tests/ac/reg_a.sh", "deps": ["tests/ac/reg_a.sh", "src/billing/ledger.py"]},
            "bash tests/ac/reg_b.sh": {"complete": True, "entry": "tests/ac/reg_b.sh", "deps": ["tests/ac/reg_b.sh", "src/auth/login.py"]},
        },
    }
    (r / "tests/lib/select_deps.json").write_text(json.dumps(deps, indent=2) + "\n", encoding="utf-8")
    gcommit(r, "init base")
    (r / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-syn\n", encoding="utf-8")
    gcommit(r, "open s-syn")
    return r


# =============================================================================
# AC1 (F01): Exact inventory equality (isolated missing/extra/incomplete/group/payload),
#            pack-repo lint.sh guard (fails on deleted map, skips product repo) + red twin
# =============================================================================
# 1a. Live pack passes --check-inventory and has complete entries for t146, t147, t150-t153, and t155!
run([sys.executable, "-B", str(ROOT / "tests/lib/test_select.py"), "--root", str(ROOT), "--check-inventory"], ROOT, needle="INVENTORY ok")
pack_deps = json.loads((ROOT / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
for req_cmd in (
    "bash tests/ac/t146_law_discovery_history.sh",
    "bash tests/ac/t147_law_discovery_nightly.sh",
    "bash tests/ac/t150_dependency_aware_test_selection.sh",
    "bash tests/ac/t151_shadow_validation.sh",
    "bash tests/ac/t152_validation_escalation.sh",
    "bash tests/ac/t153_selective_acceptance.sh",
    "bash tests/ac/t155_shadow_escalation_hardening.sh",
):
    rec = pack_deps["regress"].get(req_cmd)
    if not isinstance(rec, dict) or rec.get("complete") is not True:
        sys.exit(f"FAIL AC1a select_deps.json missing complete entry for {req_cmd}: {rec}")

# 1b. Isolated single-defect inventory rejections (C10)
r1 = make_syn_repo("ac1_inv")
run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, needle="INVENTORY ok")
orig_reg = (r1 / "docs/cascade/regress.md").read_text(encoding="utf-8")
orig_deps_txt = (r1 / "tests/lib/select_deps.json").read_text(encoding="utf-8")

# (i) Missing regress entry ONLY
(r1 / "docs/cascade/regress.md").write_text(orig_reg + "REGRESS: bash tests/ac/reg_new.sh\n", encoding="utf-8")
_, o1, e1 = run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False)
if "reg_new.sh" not in (o1 + e1):
    sys.exit(f"FAIL AC1b(i) missing regress entry not reported:\n{o1}\n{e1}")
(r1 / "docs/cascade/regress.md").write_text(orig_reg, encoding="utf-8")

# (ii) Extra stale regress entry ONLY
d = json.loads(orig_deps_txt)
d["regress"]["bash tests/ac/stale_ghost.sh"] = {"complete": True, "entry": "tests/ac/stale_ghost.sh", "deps": ["tests/ac/stale_ghost.sh"]}
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
_, o2, e2 = run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False)
if "stale_ghost.sh" not in (o2 + e2):
    sys.exit(f"FAIL AC1b(ii) extra stale regress entry not reported:\n{o2}\n{e2}")

# (iii) Missing enforcement entry ONLY
d = json.loads(orig_deps_txt)
del d["enforcement"]["T3"]
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
_, o3, e3 = run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False)
if "T3" not in (o3 + e3):
    sys.exit(f"FAIL AC1b(iii) missing enforcement entry T3 not reported:\n{o3}\n{e3}")

# (iv) Extra enforcement entry ONLY
d = json.loads(orig_deps_txt)
d["enforcement"]["T999"] = {"complete": True, "deps": [], "after": []}
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
_, o4, e4 = run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False)
if "T999" not in (o4 + e4):
    sys.exit(f"FAIL AC1b(iv) extra enforcement entry T999 not reported:\n{o4}\n{e4}")

# (v) Incomplete record ONLY
d = json.loads(orig_deps_txt)
d["enforcement"]["T3"]["complete"] = False
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False, needle="T3")

# (vi) Invalid shared_groups member ONLY
d = json.loads(orig_deps_txt)
d["shared_groups"].append(["T1", "T888"])
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False, needle="T888")

# (vii) Non-existent install_payload path ONLY
d = json.loads(orig_deps_txt)
d["install_payload"].append("does/not/exist.md")
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False, needle="does/not/exist.md")
(r1 / "tests/lib/select_deps.json").write_text(orig_deps_txt, encoding="utf-8")

# 1c. End-to-end tests/lint.sh on isolated pack copy (C3, C9):
#     (i) regress drift fails lint.sh, (ii) deleted select_deps.json fails lint.sh, (iii) product repo with own install.sh skips check
r1_pack = make_pack_copy("ac1_pack_lint")
(r1_pack / "docs/cascade/regress.md").write_text(
    (r1_pack / "docs/cascade/regress.md").read_text(encoding="utf-8") + "\nREGRESS: bash tests/ac/fake_drift.sh\n",
    encoding="utf-8",
)
run(["bash", "tests/lint.sh"], r1_pack, ok=False, needle="fake_drift.sh")
run(["git", "checkout", "--", "docs/cascade/regress.md"], r1_pack)

(r1_pack / "tests/lib/select_deps.json").unlink()
run(["bash", "tests/lint.sh"], r1_pack, ok=False)
run(["git", "checkout", "--", "tests/lib/select_deps.json"], r1_pack)

r1_prod = make_syn_repo("ac1_prod_own_install")
shutil.copy2(ROOT / "tests/lint.sh", r1_prod / "tests/lint.sh")
shutil.copy2(ROOT / "tests/lib/workflow_yaml.sh", r1_prod / "tests/lib/workflow_yaml.sh")
shutil.copy2(ROOT / "tests/lib/briefs.py", r1_prod / "tests/lib/briefs.py")
shutil.copy2(ROOT / "tests/lib/laws.py", r1_prod / "tests/lib/laws.py")
(r1_prod / "install.sh").write_text("#!/usr/bin/env bash\necho product installer\n", encoding="utf-8")
(r1_prod / "docs/cascade/regress.md").write_text("REGRESS: echo product-only-test\n", encoding="utf-8")
run(["bash", "tests/lint.sh"], r1_prod, ok=True, needle="LINT clean")

# 1d. External red twin (C24): unmutated external control rejects drift; mutated external copy passes silently
(r1 / "docs/cascade/regress.md").write_text(orig_reg + "REGRESS: bash tests/ac/reg_new.sh\n", encoding="utf-8")
tw1_lib = copy_external_lib("tw1_lib")
ts1 = tw1_lib / "test_select.py"
run([sys.executable, "-B", str(ts1), "--root", str(r1), "--check-inventory"], r1, ok=False, needle="reg_new.sh")
mutate_once(ts1, "return 1 if errs else 0", "return 0", "AC1d")
run([sys.executable, "-B", str(ts1), "--root", str(r1), "--check-inventory"], r1, ok=True)
print("PASS  AC1  F01 exact inventory equality, pack-repo lint.sh guard (incl. missing map & product repo) + external red twin")


# =============================================================================
# AC2 (F02): Complete install_payload (incl. envelope.md), USAGE.md/.gitignore edges,
#            wildcard payload exclusion (C11), fixture-path hygiene (C12), no blanket doc exemption + red twin
# =============================================================================
# 2a. install_payload includes ALL 11 newly required shipped files (C13)
payload = set(pack_deps.get("install_payload", []))
for must_have in (
    "docs/cascade/envelope.md",
    ".github/workflows/nightly.yml",
    "docs/cascade/mutation-types.md",
    "docs/cascade/skill-binding.md",
    ".claude/settings.json",
    "opencode.jsonc",
    "docs/cascade/laws/README.md",
    ".github/copilot-instructions.md",
    ".cursor/rules/cascade.mdc",
    "CLAUDE.md",
    "GEMINI.md",
):
    if must_have not in payload:
        sys.exit(f"FAIL AC2a select_deps.json install_payload missing {must_have}")

# 2b. Isolated pack copy (C3): USAGE.md selects t145 & t149; .gitignore selects t149; nightly.yml selects T34 (install.sh)
r2p = make_pack_copy("ac2_pack")

(r2p / "USAGE.md").write_text((r2p / "USAGE.md").read_text(encoding="utf-8") + "\n<!-- edit -->\n", encoding="utf-8")
j2_u = sel_json(r2p)
by_u = {(it["kind"], it["id"]): it for it in j2_u["items"]}
for cmd in ("bash tests/ac/t145_discovery_execution.sh", "bash tests/ac/t149_validator_runtime_telemetry.sh"):
    if by_u[("regress", cmd)]["status"] != "selected":
        sys.exit(f"FAIL AC2b editing USAGE.md did not select {cmd}: {by_u[('regress', cmd)]}")
if j2_u["category"] == "docs-only":
    sys.exit(f"FAIL AC2b editing USAGE.md falsely classified docs-only: {j2_u['category']}")
run(["git", "checkout", "--", "USAGE.md"], r2p)

(r2p / ".gitignore").write_text((r2p / ".gitignore").read_text(encoding="utf-8") + "\n# edit\n", encoding="utf-8")
j2_g = sel_json(r2p)
by_g = {(it["kind"], it["id"]): it for it in j2_g["items"]}
if by_g[("regress", "bash tests/ac/t149_validator_runtime_telemetry.sh")]["status"] != "selected":
    sys.exit(f"FAIL AC2b editing .gitignore did not select t149: {by_g[('regress', 'bash tests/ac/t149_validator_runtime_telemetry.sh')]}")
if j2_g["category"] == "docs-only":
    sys.exit(f"FAIL AC2b editing .gitignore falsely classified docs-only: {j2_g['category']}")
run(["git", "checkout", "--", ".gitignore"], r2p)

# Payload behavioral check (C13): editing .github/workflows/nightly.yml selects installer-dependent T34!
(r2p / ".github/workflows/nightly.yml").write_text(
    (r2p / ".github/workflows/nightly.yml").read_text(encoding="utf-8") + "\n# edit\n",
    encoding="utf-8",
)
j2_n = sel_json(r2p)
by_n = {(it["kind"], it["id"]): it for it in j2_n["items"]}
if by_n[("enforcement", "T34")]["status"] != "selected":
    sys.exit(f"FAIL AC2b editing .github/workflows/nightly.yml did not select installer check T34: {by_n[('enforcement', 'T34')]}")
run(["git", "checkout", "--", ".github/workflows/nightly.yml"], r2p)

# 2c. Wildcard payload (`tests/*`) + shell consumer referencing real USAGE.md & synthetic fixture path (C11, C12):
r2s = make_syn_repo("ac2_wild_and_doc")
d2 = json.loads((r2s / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
d2["install_payload"] = ["tests/*", "tests/lib/"]
d2["enforcement"]["T3"]["deps"] = ["install.sh", "tests/lib/sh_consumer.sh"]
(r2s / "install.sh").write_text("#!/usr/bin/env bash\necho ok\n", encoding="utf-8")
(r2s / "tests/lib/select_deps.json").write_text(json.dumps(d2, indent=2) + "\n", encoding="utf-8")
gcommit(r2s, "wire T3 to install.sh and sh_consumer.sh")
# Unrelated change to src/billing/ledger.py -> T3 MUST stay excluded (NOT unknown from tests/* or synthetic fixture path!)
(r2s / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j2_rel = sel_json(r2s, extra=["--base", "HEAD"])
by_rel = {(it["kind"], it["id"]): it for it in j2_rel["items"]}
if by_rel[("enforcement", "T3")]["status"] != "excluded":
    sys.exit(f"FAIL AC2c tests/* payload or synthetic fixture path made T3 non-excluded: {by_rel[('enforcement', 'T3')]}")
run(["git", "checkout", "--", "src/billing/ledger.py"], r2s)
# Editing USAGE.md -> T3 MUST be selected via indirect edge from sh_consumer.sh!
(r2s / "USAGE.md").write_text("# Usage changed\n", encoding="utf-8")
j2_sh = sel_json(r2s, extra=["--base", "HEAD"])
by_sh = {(it["kind"], it["id"]): it for it in j2_sh["items"]}
if by_sh[("enforcement", "T3")]["status"] != "selected":
    sys.exit(f"FAIL AC2c sh_consumer.sh did not extract USAGE.md edge for T3: {by_sh[('enforcement', 'T3')]}")
run(["git", "checkout", "--", "USAGE.md"], r2s)
# Editing $ROOT-prefixed tests/lib/rooted_dep.sh -> T3 MUST be selected via indirect-dependency (C3)!
(r2s / "tests/lib/rooted_dep.sh").write_text("#!/usr/bin/env bash\n# changed\nexit 0\n", encoding="utf-8")
j2_rt = sel_json(r2s, extra=["--base", "HEAD"])
by_rt = {(it["kind"], it["id"]): it for it in j2_rt["items"]}
if by_rt[("enforcement", "T3")]["status"] != "selected" or by_rt[("enforcement", "T3")]["reason_type"] != "indirect-dependency":
    sys.exit(f"FAIL AC2c rooted $ROOT/tests/lib/rooted_dep.sh path was not extracted: {by_rt[('enforcement', 'T3')]}")
run(["git", "checkout", "--", "tests/lib/rooted_dep.sh"], r2s)

# 2d. Unmapped USAGE.md in repo without edges MUST emit UNMAPPED; external red twin (C24) with control!
r2u = make_syn_repo("ac2_unmapped_cfg")
(r2u / "USAGE.md").write_text("# Usage changed\n", encoding="utf-8")
tw2_lib = copy_external_lib("tw2_lib")
ts2 = tw2_lib / "test_select.py"
j2_ctrl = sel_json(r2u, script=ts2)
if j2_ctrl["mode"] != "diff" or "USAGE.md" not in j2_ctrl["unmapped"] or j2_ctrl["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC2d unmutated control did not mark unmapped USAGE.md: {j2_ctrl}")
mutate_once(ts2, 'INERT_DOC_FILES = {"LICENSE"}', 'INERT_DOC_FILES = {"LICENSE", "USAGE.md"}', "AC2d")
j2_mut = sel_json(r2u, script=ts2)
if j2_mut["mode"] != "diff" or j2_mut["unmapped"] != [] or j2_mut["category"] != "docs-only":
    sys.exit(f"FAIL AC2d red twin did not falsely classify USAGE.md as inert docs-only: {j2_mut}")
print("PASS  AC2  F02 install_payload/USAGE/.gitignore edges, wildcard & fixture hygiene, no blanket doc skip + external red twin")


# =============================================================================
# AC3 (F03): Hidden .claude/... relative/direct imports, SyntaxError/missing dep -> unknown,
#            true base-snapshot deleted-dep edge traversal (worktree & A..B), external red twins
# =============================================================================
r3 = make_syn_repo("ac3_f03")

# 3a. Editing .claude/hooks/helper_h.py MUST select T3 via relative `from . import helper_h` in .claude/hooks/consumer_h.py! (C14)
(r3 / ".claude/hooks/helper_h.py").write_text("H = 2\n", encoding="utf-8")
j3a = sel_json(r3)
t3_a = next(it for it in j3a["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_a["status"] != "selected" or t3_a["reason_type"] != "indirect-dependency":
    sys.exit(f"FAIL AC3a hidden .claude/hooks/helper_h.py relative import failed: {t3_a}")
run(["git", "checkout", "--", ".claude/hooks/helper_h.py"], r3)

# 3b. SyntaxError in unchanged transitive dep (pinned as --base HEAD, C6) MUST mark T3 unknown!
(r3 / ".claude/hooks/helper_h.py").write_text("def broken(:\n", encoding="utf-8")
gcommit(r3, "commit broken helper_h")
(r3 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j3b = sel_json(r3, extra=["--base", "HEAD"])
t3_b = next(it for it in j3b["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_b["status"] != "unknown" or "syntax" not in t3_b["reason"].lower():
    sys.exit(f"FAIL AC3b SyntaxError in unchanged transitive dep did not mark T3 unknown: {t3_b}")
run(["git", "reset", "--hard", "HEAD~1"], r3)

# 3c. Truly missing declared dep AND broken local relative import MUST mark T3 unknown! (C14)
d3c = json.loads((r3 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
d3c["enforcement"]["T3"]["deps"] = ["tests/lib/nonexistent_dep.py"]
(r3 / "tests/lib/select_deps.json").write_text(json.dumps(d3c, indent=2) + "\n", encoding="utf-8")
gcommit(r3, "point T3 at missing file")
(r3 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j3c = sel_json(r3, extra=["--base", "HEAD"])
t3_c = next(it for it in j3c["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_c["status"] != "unknown" or "missing" not in t3_c["reason"].lower():
    sys.exit(f"FAIL AC3c missing declared dep yielded {t3_c} instead of unknown")
run(["git", "reset", "--hard", "HEAD~1"], r3)

(r3 / ".claude/hooks/consumer_h.py").write_text("from . import nonexistent_local_mod\n", encoding="utf-8")
gcommit(r3, "commit broken relative import")
(r3 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j3c_rel = sel_json(r3, extra=["--base", "HEAD"])
t3_crel = next(it for it in j3c_rel["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_crel["status"] != "unknown" or "missing" not in t3_crel["reason"].lower():
    sys.exit(f"FAIL AC3c broken relative import yielded {t3_crel} instead of unknown")
run(["git", "reset", "--hard", "HEAD~1"], r3)

# 3d. True base-snapshot deleted-dep traversal (C5, C14, C15):
#     T3 depends on surviving tests/lib/entry_del.py -> imports deleted tests/lib/mid_del.py -> imports modified tests/lib/leaf_only.py!
#     Without base-snapshot fallback, leaf_only.py becomes UNMAPPED and flips unrelated T1 to unknown!
d3d = json.loads((r3 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
d3d["enforcement"]["T3"]["deps"] = ["tests/lib/entry_del.py"]
(r3 / "tests/lib/select_deps.json").write_text(json.dumps(d3d, indent=2) + "\n", encoding="utf-8")
gcommit(r3, "wire T3 to entry_del")
base_del = run(["git", "rev-parse", "HEAD"], r3)[1].strip()
run(["git", "rm", "-q", "tests/lib/mid_del.py"], r3)
(r3 / "tests/lib/leaf_only.py").write_text("LEAF = 2\n", encoding="utf-8")
j3d_wt = sel_json(r3, extra=["--base", base_del])
by3d = {(it["kind"], it["id"]): it for it in j3d_wt["items"]}
if "tests/lib/leaf_only.py" in j3d_wt["unmapped"] or by3d[("enforcement", "T3")]["status"] != "selected" or by3d[("enforcement", "T1")]["status"] != "excluded":
    sys.exit(f"FAIL AC3d worktree deleted-dep base fallback failed: unmapped={j3d_wt['unmapped']} T3={by3d[('enforcement','T3')]} T1={by3d[('enforcement','T1')]}")
# Also test historical A..B range AND --extra-base multi-snapshot fallback + failed ls-tree snapshot error (C5)
gcommit(r3, "commit deleted mid_del and modified leaf_only")
tip_del = run(["git", "rev-parse", "HEAD"], r3)[1].strip()
j3d_ab = sel_json(r3, extra=["--diff-range", f"{base_del}..{tip_del}"])
by3d_ab = {(it["kind"], it["id"]): it for it in j3d_ab["items"]}
if "tests/lib/leaf_only.py" in j3d_ab["unmapped"] or by3d_ab[("enforcement", "T3")]["status"] != "selected" or by3d_ab[("enforcement", "T1")]["status"] != "excluded":
    sys.exit(f"FAIL AC3d A..B deleted-dep base fallback failed: {j3d_ab}")
# --extra-base union: primary base = tip_del (mid_del already gone), extra_base = base_del (mid_del existed here!)
(r3 / "tests/lib/leaf_only.py").write_text("LEAF = 3\n", encoding="utf-8")
j3d_eb = sel_json(r3, extra=["--base", tip_del, "--extra-base", base_del])
by3d_eb = {(it["kind"], it["id"]): it for it in j3d_eb["items"]}
if "tests/lib/leaf_only.py" in j3d_eb["unmapped"] or by3d_eb[("enforcement", "T3")]["status"] != "selected" or by3d_eb[("enforcement", "T1")]["status"] != "excluded":
    sys.exit(f"FAIL AC3d --extra-base deleted-dep fallback failed: {j3d_eb}")
# Failed git ls-tree on snapshot must fail closed (never silently empty tree, C5)!
real_git3 = shutil.which("git")
fake_lst = TMP / "fake_git_lstree"
fake_lst.mkdir()
(fake_lst / "git").write_text(
    f'#!/usr/bin/env bash\nfor a in "$@"; do if [[ "$a" == "ls-tree" ]]; then exit 128; fi; done\nexec "{real_git3}" "$@"\n',
    encoding="utf-8",
)
(fake_lst / "git").chmod(0o755)
env_lst = {"PATH": f"{fake_lst}:{os.environ.get('PATH', '')}"}
j3d_lt = sel_json(r3, extra=["--base", tip_del, "--extra-base", base_del], env=env_lst)
if j3d_lt["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC3d failed git ls-tree was treated as empty snapshot instead of failing closed: {j3d_lt}")
run(["git", "reset", "--hard", "HEAD~2"], r3)

# 3e. External red twins (C2, C24):
#     (i) restoring cand.lstrip("./") drops .claude/hooks/ edge into unmapped
(r3 / ".claude/hooks/helper_h.py").write_text("H = 3\n", encoding="utf-8")
tw3_lib = copy_external_lib("tw3_lib")
ts3 = tw3_lib / "test_select.py"
j3_ctrl = sel_json(r3, script=ts3)
t3_ctrl = next(it for it in j3_ctrl["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if j3_ctrl["mode"] != "diff" or t3_ctrl["status"] != "selected" or t3_ctrl["reason_type"] != "indirect-dependency":
    sys.exit(f"FAIL AC3e(i) unmutated control failed: {t3_ctrl}")
mutate_once(ts3, 'cand = cand[2:] if cand.startswith("./") else cand', 'cand = cand.lstrip("./")', "AC3e(i)")
j3_mut = sel_json(r3, script=ts3)
t3_mut = next(it for it in j3_mut["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if j3_mut["mode"] != "diff" or ".claude/hooks/helper_h.py" not in j3_mut["unmapped"] or t3_mut["status"] == "selected":
    sys.exit(f"FAIL AC3e(i) red twin did not drop .claude/hooks/ import under lstrip('./'): {j3_mut}")
run(["git", "checkout", "--", ".claude/hooks/helper_h.py"], r3)

#     (ii) swallowing SyntaxError turns T3 from unknown back to excluded!
(r3 / ".claude/hooks/helper_h.py").write_text("def broken(:\n", encoding="utf-8")
gcommit(r3, "commit syntax err for twin")
(r3 / "src/billing/ledger.py").write_text("L = 7\n", encoding="utf-8")
tw3b_lib = copy_external_lib("tw3b_lib")
ts3b = tw3b_lib / "test_select.py"
j3b_ctrl = sel_json(r3, extra=["--base", "HEAD"], script=ts3b)
t3b_ctrl = next(it for it in j3b_ctrl["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if j3b_ctrl["mode"] != "diff" or t3b_ctrl["status"] != "unknown":
    sys.exit(f"FAIL AC3e(ii) unmutated control did not mark SyntaxError T3 unknown: {t3b_ctrl}")
mutate_once(ts3b, 'unresolved.append(f"syntax-error:{rel}")', "pass", "AC3e(ii)")
j3b_mut = sel_json(r3, extra=["--base", "HEAD"], script=ts3b)
t3b_mut = next(it for it in j3b_mut["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if j3b_mut["mode"] != "diff" or t3b_mut["status"] != "excluded":
    sys.exit(f"FAIL AC3e(ii) red twin did not turn SyntaxError T3 excluded when error swallowed: {t3b_mut}")
run(["git", "reset", "--hard", "HEAD~1"], r3)
print("PASS  AC3  F03 .claude/ relative import, SyntaxError/missing -> unknown, worktree & A..B deleted-dep fallback + red twin")


# =============================================================================
# AC4 (F04 & F05): Independent rename endpoints, git ls-files & _changed_hunks rc guards,
#                  ownership-aware isolated-product (incl. deep nesting, cross-owner tests, Gradle & consumer parity) + red twins
# =============================================================================
r4 = make_syn_repo("ac4_f04_f05")

# 4a. Rename mapped -> unmapped emits UNMAPPED on dest & excluded=0
(r4 / "src/unmapped_dest").mkdir(parents=True)
run(["git", "mv", "src/billing/ledger.py", "src/unmapped_dest/ledger.py"], r4)
j4a = sel_json(r4)
if "src/unmapped_dest/ledger.py" not in j4a["unmapped"] or j4a["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC4a rename into unmapped destination concealed unmapped dest: {j4a}")
run(["git", "mv", "src/unmapped_dest/ledger.py", "src/billing/ledger.py"], r4)

# 4b. Ownership-aware classification + cross-consumer parity (test_select, shadow_val, val_escalate — C16):
def check_cat_parity(repo: Path, label: str, expected: str):
    js = sel_json(repo)
    _, ve_out, _ = run(["bash", "tests/val_escalate.sh", "--root", str(repo), "--json"], repo)
    je = json.loads(ve_out)
    rid = f"cat-{label}"
    run(["bash", "tests/shadow.sh", "predict", "--root", str(repo), "--run-id", rid], repo, needle="SHADOW_PREDICT")
    jp = json.loads((repo / f".cascade/shadow/pred-{rid}.json").read_text(encoding="utf-8"))
    cats = (js["category"], je["category"], jp["category"])
    if cats != (expected, expected, expected):
        sys.exit(f"FAIL AC4b({label}) expected {expected!r} across (select, escalate, shadow), got {cats}")

(r4 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
(r4 / "src/auth/login.py").write_text("A = 2\n", encoding="utf-8")
check_cat_parity(r4, "two_pkgs", "multi-module")
run(["git", "checkout", "--", "src/billing/ledger.py", "src/auth/login.py"], r4)

(r4 / "src/features/billing/a.py").write_text("FB = 2\n", encoding="utf-8")
(r4 / "src/features/auth/b.py").write_text("FA = 2\n", encoding="utf-8")
check_cat_parity(r4, "deep_two_pkgs", "multi-module")
run(["git", "checkout", "--", "src/features/billing/a.py", "src/features/auth/b.py"], r4)

(r4 / "src/common/util.py").write_text("U = 2\n", encoding="utf-8")
check_cat_parity(r4, "shared_seg", "multi-module")
run(["git", "checkout", "--", "src/common/util.py"], r4)

(r4 / "src/billing/ledger.py").write_text("L = 3\n", encoding="utf-8")
(r4 / "tests/test_billing.py").write_text("def test_ok(): assert True\n", encoding="utf-8")
check_cat_parity(r4, "coloc_test", "isolated-product")
run(["git", "checkout", "--", "src/billing/ledger.py", "tests/test_billing.py"], r4)

(r4 / "src/billing/ledger.py").write_text("L = 4\n", encoding="utf-8")
(r4 / "tests/test_auth.py").write_text("def test_auth(): assert True\n", encoding="utf-8")
check_cat_parity(r4, "cross_owner_test", "multi-module")
run(["git", "checkout", "--", "src/billing/ledger.py", "tests/test_auth.py"], r4)

(r4 / "docs/cascade/goal.md").write_text("# Goal changed\n", encoding="utf-8")
check_cat_parity(r4, "op_doc", "multi-module")
run(["git", "checkout", "--", "docs/cascade/goal.md"], r4)

(r4 / "docs/notes/readme.md").write_text("# Inert note v2\n", encoding="utf-8")
check_cat_parity(r4, "inert_doc", "docs-only")
run(["git", "checkout", "--", "docs/notes/readme.md"], r4)

# Gradle parity check (C9, C16): non-shared modules :app & :billing; same-module src+test -> isolated-product,
# two non-shared modules -> multi-module, unowned path -> multi-module!
r4g = make_syn_repo("ac4_gradle")
(r4g / "settings.gradle").write_text("include ':app', ':billing'\n", encoding="utf-8")
(r4g / "app/src/main").mkdir(parents=True)
(r4g / "app/src/test").mkdir(parents=True)
(r4g / "billing/src/main").mkdir(parents=True)
(r4g / "unowned").mkdir(parents=True)
(r4g / "app/src/main/A.kt").write_text("class A\n", encoding="utf-8")
(r4g / "app/src/test/ATest.kt").write_text("class ATest\n", encoding="utf-8")
(r4g / "billing/src/main/B.kt").write_text("class B\n", encoding="utf-8")
(r4g / "unowned/Orphan.kt").write_text("class O\n", encoding="utf-8")
gcommit(r4g, "add gradle layout")
(r4g / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-gr\n", encoding="utf-8")
gcommit(r4g, "open s-gr")
(r4g / "app/src/main/A.kt").write_text("class A2\n", encoding="utf-8")
(r4g / "app/src/test/ATest.kt").write_text("class ATest2\n", encoding="utf-8")
check_cat_parity(r4g, "gradle_one_mod_with_test", "isolated-product")
(r4g / "billing/src/main/B.kt").write_text("class B2\n", encoding="utf-8")
check_cat_parity(r4g, "gradle_two_mod", "multi-module")
run(["git", "checkout", "--", "app/src/main/A.kt", "app/src/test/ATest.kt", "billing/src/main/B.kt"], r4g)
(r4g / "unowned/Orphan.kt").write_text("class O2\n", encoding="utf-8")
check_cat_parity(r4g, "gradle_unowned", "multi-module")

# 4c. Isolated git failure checks: ls-files in test_select, ls-files INDEPENDENTLY in val_escalate._diff_paths (C7),
#     AND _changed_hunks (`git diff -U0`) failure in test_select (C8)!
real_git = shutil.which("git")
fake_ls = TMP / "fake_git_ls"
fake_ls.mkdir()
(fake_ls / "git").write_text(
    f'#!/usr/bin/env bash\nfor a in "$@"; do if [[ "$a" == "ls-files" ]]; then exit 128; fi; done\nexec "{real_git}" "$@"\n',
    encoding="utf-8",
)
(fake_ls / "git").chmod(0o755)
env_ls = {"PATH": f"{fake_ls}:{os.environ.get('PATH', '')}"}

j4c_sel = sel_json(r4, env=env_ls)
if j4c_sel["mode"] != "full" or j4c_sel["summary"]["excluded"] != 0 or "ls-files" not in j4c_sel["unproven"].lower():
    sys.exit(f"FAIL AC4c test_select.py ignored git ls-files exit 128: {j4c_sel}")

# Direct isolated check of val_escalate._diff_paths (C7) — zero dependency on test_select.py!
head4 = run(["git", "rev-parse", "HEAD"], r4)[1].strip()
_, ve_dp_out, _ = run(
    [sys.executable, "-B", "-c",
     "import importlib.util, json, sys, time\n"
     "spec = importlib.util.spec_from_file_location('ve', sys.argv[1])\n"
     "m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)\n"
     "paths, err = m._diff_paths(sys.argv[2], sys.argv[3], time.monotonic() + 5)\n"
     "print(json.dumps({'paths': sorted(paths), 'err': err}))\n",
     str(r4 / "tests/lib/val_escalate.py"), str(r4), head4],
    r4, env=env_ls,
)
dp = json.loads(ve_dp_out)
if not dp["err"] or "ls-files" not in dp["err"].lower():
    sys.exit(f"FAIL AC4c val_escalate._diff_paths ignored git ls-files exit 128: {dp}")

# Isolated _changed_hunks failure (`git diff -U0`) for enforcement.sh & regress.md (C8)
fake_u0 = TMP / "fake_git_u0"
fake_u0.mkdir()
(fake_u0 / "git").write_text(
    f'#!/usr/bin/env bash\nfor a in "$@"; do if [[ "$a" == "-U0" ]]; then exit 128; fi; done\nexec "{real_git}" "$@"\n',
    encoding="utf-8",
)
(fake_u0 / "git").chmod(0o755)
env_u0 = {"PATH": f"{fake_u0}:{os.environ.get('PATH', '')}"}
(r4 / "tests/enforcement.sh").write_text((r4 / "tests/enforcement.sh").read_text(encoding="utf-8") + "# c8\n", encoding="utf-8")
j4c_u0 = sel_json(r4, env=env_u0)
if j4c_u0["mode"] != "full" or j4c_u0["summary"]["excluded"] != 0 or not j4c_u0["unproven"]:
    sys.exit(f"FAIL AC4c _changed_hunks ignored git diff -U0 failure on enforcement.sh: {j4c_u0}")
run(["git", "checkout", "--", "tests/enforcement.sh"], r4)

# 4d. External red twins (C2, C24):
#     (i) F05: mutated _owner_key -> misclassifies src/billing + src/auth as isolated-product
(r4 / "src/billing/ledger.py").write_text("L = 9\n", encoding="utf-8")
(r4 / "src/auth/login.py").write_text("A = 9\n", encoding="utf-8")
tw4_lib = copy_external_lib("tw4_lib")
ts4 = tw4_lib / "test_select.py"
j4_ctrl = sel_json(r4, script=ts4)
if j4_ctrl["mode"] != "diff" or j4_ctrl["category"] != "multi-module":
    sys.exit(f"FAIL AC4d(i) unmutated control did not classify src/billing+src/auth as multi-module: {j4_ctrl}")
mutate_once(ts4, 'return os.path.dirname(path) if path.count("/") >= 2 else (path.split("/", 1)[0] if "/" in path else path)', 'return path.split("/", 1)[0]', "AC4d(i)")
j4_mut = sel_json(r4, script=ts4)
if j4_mut["mode"] != "diff" or j4_mut["category"] != "isolated-product":
    sys.exit(f"FAIL AC4d(i) red twin did not misclassify src/billing+src/auth as isolated-product: {j4_mut}")

#     (ii) F04: disabling git ls-files rc check silently returns mode=diff instead of full under fake_ls!
tw4b_lib = copy_external_lib("tw4b_lib")
ts4b = tw4b_lib / "test_select.py"
j4b_ctrl = sel_json(r4, script=ts4b, env=env_ls)
if j4b_ctrl["mode"] != "full":
    sys.exit(f"FAIL AC4d(ii) unmutated control did not fail closed on ls-files exit 128: {j4b_ctrl}")
mutate_once(ts4b, 'if u.returncode != 0:  # ls-files rc guard', 'if False:  # disabled ls-files rc guard', "AC4d(ii)")
j4b_mut = sel_json(r4, script=ts4b, env=env_ls)
if j4b_mut["mode"] != "diff":
    sys.exit(f"FAIL AC4d(ii) red twin did not ignore ls-files exit 128 when guard disabled: {j4b_mut}")
print("PASS  AC4  F04/F05 rename endpoints, ls-files & _changed_hunks guards, ownership/Gradle/consumer parity + external red twin")


# =============================================================================
# AC5 (F07 & F08): Versioned --json + payload_digest, fixed-point block/after propagation,
#                  column-zero headers + runnable generated enforcement.sh, isolated F07 reconciliation & shadow fail-open + red twins
# =============================================================================
r5 = make_syn_repo("ac5_f07_f08")
# Add T3 `after: ["T1"]` to prove fixed-point propagation: T2 selected -> peer T1 selected -> T3 (`after: T1`) selected! (C23)
d5 = json.loads((r5 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
d5["enforcement"]["T3"]["after"] = ["T1"]
(r5 / "tests/lib/select_deps.json").write_text(json.dumps(d5, indent=2) + "\n", encoding="utf-8")
gcommit(r5, "link T3 after T1")
(r5 / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-r5\n", encoding="utf-8")
gcommit(r5, "reopen s-r5")

# 5a. Schema + payload_digest verification (C19, C20) + backward peer + after fixed-point propagation (C23)!
(r5 / "src/auth/login.py").write_text("A = 2\n", encoding="utf-8")
j5a = sel_json(r5)
for k in ("version", "base", "diff_fp", "changed", "category", "mode", "unproven", "unmapped", "enforcement_blocks", "items", "summary", "payload_digest"):
    if k not in j5a:
        sys.exit(f"FAIL AC5a --json missing required field {k}: {j5a}")
if j5a["version"] != 1 or j5a["mode"] != "diff" or j5a["unproven"] != "":
    sys.exit(f"FAIL AC5a unexpected header fields: {j5a}")
if j5a["payload_digest"] != compute_payload_digest(j5a):
    sys.exit(f"FAIL AC5a payload_digest mismatch: got {j5a['payload_digest']} expected {compute_payload_digest(j5a)}")
if j5a["summary"] != {"total": 5, "selected": 4, "excluded": 1, "unknown": 0, "effective": 4}:
    sys.exit(f"FAIL AC5a summary counts mismatch (expected T2+T1+T3+reg_b selected, reg_a excluded): {j5a['summary']}")
by5a = {(it["kind"], it["id"]): it for it in j5a["items"]}
for tid in ("T1", "T2", "T3"):
    if by5a[("enforcement", tid)]["status"] != "selected":
        sys.exit(f"FAIL AC5a fixed-point block+after propagation missed {tid}: {by5a[('enforcement', tid)]}")
if by5a[("regress", "bash tests/ac/reg_a.sh")]["status"] != "excluded":
    sys.exit(f"FAIL AC5a unrelated reg_a should stay excluded: {by5a[('regress', 'bash tests/ac/reg_a.sh')]}")

# 5b. F08: Column-zero block parsing, runnable selective.build_enforcement_script (full/partial/complete-block),
#          AND orphan rejection in BOTH test_select and selective.build_enforcement_script! (C4, C22)
enf_valid = (r5 / "tests/enforcement.sh").read_text(encoding="utf-8")
_, b_out, _ = run(
    [sys.executable, "-B", "-c",
     "import json, sys\n"
     "sys.path.insert(0, sys.argv[1])\n"
     "import selective\n"
     "txt = open(sys.argv[2], encoding='utf-8').read()\n"
     "s_part, e_part = selective.build_enforcement_script(txt, {'T1'})\n"
     "s_both, e_both = selective.build_enforcement_script(txt, {'T1', 'T2'})\n"
     "bad = txt.replace('# ---- T1 / T2', 't T99 1 \"orphan\"\\n# ---- T1 / T2', 1)\n"
     "_, e_bad = selective.build_enforcement_script(bad, {'T3'})\n"
     "open(sys.argv[3], 'w', encoding='utf-8').write(s_part)\n"
     "open(sys.argv[4], 'w', encoding='utf-8').write(s_both)\n"
     "print(json.dumps({'e_part': e_part, 'e_both': e_both, 'e_bad': e_bad}))\n",
     str(r5 / "tests/lib"), str(r5 / "tests/enforcement.sh"), str(TMP / "enf_part.sh"), str(TMP / "enf_both.sh")],
    r5,
)
br = json.loads(b_out)
if br["e_part"] or br["e_both"] or not br["e_bad"] or not any("orphan" in x.lower() for x in br["e_bad"]):
    sys.exit(f"FAIL AC5b selective.build_enforcement_script errors mismatch: {br}")
# Verify BOTH generated scripts pass bash -n and execute cleanly (partial keeps T1+T2 intact; complete skips both with NOT_RUN)!
enf_run = TMP / "enf_run_root"
enf_run.mkdir(parents=True, exist_ok=True)
for psh in (TMP / "enf_part.sh", TMP / "enf_both.sh"):
    run(["bash", "-n", str(psh)], r5)
_, p_run, _ = run(["bash", str(TMP / "enf_part.sh")], r5, env={"_BDD_SEL_ROOT": str(enf_run)})
if "PASS  T1" not in p_run or "PASS  T2" not in p_run:
    sys.exit(f"FAIL AC5b partial-block exclusion broke conditional T1/T2 execution:\n{p_run}")
_, b_run, _ = run(["bash", str(TMP / "enf_both.sh")], r5, env={"_BDD_SEL_ROOT": str(enf_run)})
if "NOT_RUN  T1" not in b_run or "NOT_RUN  T2" not in b_run or "PASS  T3" not in b_run:
    sys.exit(f"FAIL AC5b complete-block exclusion did not emit NOT_RUN for T1/T2 + PASS T3:\n{b_run}")

# Orphan in test_select.py fails closed to mode=full
r5_bad = make_syn_repo("ac5b_orphan")
(r5_bad / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
(r5_bad / "tests/enforcement.sh").write_text(
    (r5_bad / "tests/enforcement.sh").read_text(encoding="utf-8").replace("# ---- T1 / T2", 't T99 1 "orphan"\n# ---- T1 / T2', 1),
    encoding="utf-8",
)
j5_bad = sel_json(r5_bad)
if j5_bad["mode"] != "full" or j5_bad["summary"]["excluded"] != 0 or "orphan" not in j5_bad["unproven"].lower():
    sys.exit(f"FAIL AC5b orphan t-call did not fail closed in test_select: {j5_bad}")

# 5c. Isolated F07 reconciliation controls + single-property mutations (C17, C18, C19, C20, C21):
#     Repo r5_tr commits the stub hook BEFORE hop open, so ONLY src/billing/ledger.py is modified!
r5_tr = make_syn_repo("ac5c_reconcile", with_stub_hook=True)
(r5_tr / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
good_j = sel_json(r5_tr)
stub_file = TMP / "stub_sel.json"
stub_env = {"BDD_STUB_SELECT_FILE": str(stub_file)}

# Control: valid good_j is ACCEPTED by BOTH shadow_val (mode=targeted) AND val_escalate (no unproven-scope),
#          AND receipt selection_digest matches legacy 5-field item projection exactly (C7)!
stub_file.write_text(json.dumps(good_j), encoding="utf-8")
_, ve_ok_out, _ = run(["bash", "tests/val_escalate.sh", "--root", str(r5_tr), "--json"], r5_tr, env=stub_env)
ve_ok = json.loads(ve_ok_out)
legacy_items = [{"id": it["id"], "kind": it["kind"], "status": it["status"], "reason_type": it["reason_type"], "source": it["source"]} for it in good_j["items"]]
want_receipt_dig = hashlib.sha256(
    json.dumps({"commit": ve_ok["commit"], "items": legacy_items, "selector_version": ve_ok["selector_version"], "worktree_fp": ve_ok["worktree_fp"]}, separators=(",", ":")).encode("utf-8")
).hexdigest()
if "unproven-scope" in ve_ok["reasons"] or ve_ok.get("selection_digest") != want_receipt_dig:
    sys.exit(f"FAIL AC5c control rejected valid JSON or changed legacy 5-field receipt selection_digest: got={ve_ok.get('selection_digest')} want={want_receipt_dig} reasons={ve_ok['reasons']}")
run(["bash", "tests/shadow.sh", "predict", "--root", str(r5_tr), "--run-id", "ctrl-ok"], r5_tr, env=stub_env, needle="SHADOW_PREDICT")
p_ok = json.loads((r5_tr / ".cascade/shadow/pred-ctrl-ok.json").read_text(encoding="utf-8"))
if p_ok["mode"] != "targeted" or p_ok["category"] != "isolated-product":
    sys.exit(f"FAIL AC5c shadow control did not accept valid selector JSON: {p_ok}")

def assert_both_reject(label: str, mut_obj: dict):
    stub_file.write_text(json.dumps(mut_obj), encoding="utf-8")
    _, e_out, _ = run(["bash", "tests/val_escalate.sh", "--root", str(r5_tr), "--json"], r5_tr, env=stub_env)
    ej = json.loads(e_out)
    if ej["decision"] != "full" or "unproven-scope" not in ej["reasons"]:
        sys.exit(f"FAIL AC5c({label}) val_escalate accepted invalid selector JSON: {ej}")
    run(["bash", "tests/shadow.sh", "predict", "--root", str(r5_tr), "--run-id", f"rej-{label}"], r5_tr, env=stub_env, needle="SHADOW_PREDICT")
    pj = json.loads((r5_tr / f".cascade/shadow/pred-rej-{label}.json").read_text(encoding="utf-8"))
    if pj["mode"] != "full" or len(pj["items"]) != 5 or any(it["status"] != "unknown" for it in pj["items"]):
        sys.exit(f"FAIL AC5c({label}) shadow_val accepted invalid selector JSON: {pj}")

# Mutant 1: Missing 1 live inventory item WITH recomputed valid payload_digest
m1 = json.loads(json.dumps(good_j))
m1["items"] = m1["items"][:-1]
m1["summary"] = {
    "total": len(m1["items"]),
    "selected": sum(1 for x in m1["items"] if x["status"] == "selected"),
    "excluded": sum(1 for x in m1["items"] if x["status"] == "excluded"),
    "unknown": sum(1 for x in m1["items"] if x["status"] == "unknown"),
    "effective": sum(1 for x in m1["items"] if x["status"] in ("selected", "unknown")),
}
m1["payload_digest"] = compute_payload_digest(m1)
assert_both_reject("missing_item", m1)

# Mutant 2: Tampered payload_digest ONLY
m2 = json.loads(json.dumps(good_j))
m2["payload_digest"] = "0" * 64
assert_both_reject("bad_digest", m2)

# Mutant 3: Stale diff context (`changed` mismatch) WITH recomputed valid payload_digest (C17)
m3 = json.loads(json.dumps(good_j))
m3["changed"] = ["src/auth/login.py"]
m3["payload_digest"] = compute_payload_digest(m3)
assert_both_reject("stale_changed", m3)

# Mutant 4: Invalid item status ONLY WITH recomputed valid payload_digest (C8)
m4 = json.loads(json.dumps(good_j))
m4["items"][-1]["status"] = "bogus"
m4["payload_digest"] = compute_payload_digest(m4)
assert_both_reject("bad_status", m4)

# Mutant 5: Duplicate (kind, id) keeping len(items)==5 WITH recomputed valid payload_digest (C8)
m5 = json.loads(json.dumps(good_j))
m5["items"][-1] = dict(m5["items"][0])
m5["summary"] = {
    "total": len(m5["items"]),
    "selected": sum(1 for x in m5["items"] if x["status"] == "selected"),
    "excluded": sum(1 for x in m5["items"] if x["status"] == "excluded"),
    "unknown": sum(1 for x in m5["items"] if x["status"] == "unknown"),
    "effective": sum(1 for x in m5["items"] if x["status"] in ("selected", "unknown")),
}
m5["payload_digest"] = compute_payload_digest(m5)
assert_both_reject("dup_id", m5)

# Mutant 6: Inconsistent summary totals ONLY WITH recomputed valid payload_digest (C8)
m6 = json.loads(json.dumps(good_j))
m6["summary"]["selected"] = m6["summary"]["selected"] + 1
m6["payload_digest"] = compute_payload_digest(m6)
assert_both_reject("bad_summary", m6)

# Mutant 7: Altered enforcement_blocks ONLY WITH recomputed valid payload_digest (C8)
m7 = json.loads(json.dumps(good_j))
m7["enforcement_blocks"] = [{"header_line": 6, "start": 6, "end": 12, "checks": ["T1"]}]
m7["payload_digest"] = compute_payload_digest(m7)
assert_both_reject("bad_blocks", m7)

# Mutant 8: Stale category ONLY WITH recomputed valid payload_digest (C8)
m8 = json.loads(json.dumps(good_j))
m8["category"] = "docs-only"
m8["payload_digest"] = compute_payload_digest(m8)
assert_both_reject("stale_category", m8)

# Mutant 9: Contradictory mode="diff" + non-empty unproven WITH recomputed valid payload_digest (C8)
m9 = json.loads(json.dumps(good_j))
m9["unproven"] = "contradictory error"
m9["payload_digest"] = compute_payload_digest(m9)
assert_both_reject("inconsistent_mode", m9)

# Mutant 10: Same-path replay (same changed=["src/billing/ledger.py"] & same base, different diff content -> diff_fp mismatch, C6)!
(r5_tr / "src/billing/ledger.py").write_text("L = 999\n", encoding="utf-8")
assert_both_reject("same_path_replay", good_j)
(r5_tr / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")

# 5f. Send-back 2, survivor 0905e6b6: a rejected selector payload MUST report ok=False itself.
#     assert_both_reject cannot see this flag, because mode="full" alone also yields unproven-scope.
bad_kind, non_dict = json.loads(json.dumps(good_j)), json.loads(json.dumps(good_j))
bad_kind["items"][-1]["kind"] = "bogus"
bad_kind["payload_digest"] = compute_payload_digest(bad_kind)
non_dict["items"][-1] = "not-an-item"
non_dict["payload_digest"] = compute_payload_digest(non_dict)
rec_cases = {
    "control": good_j, "missing_item": m1, "bad_digest": m2, "stale_changed": m3, "bad_status": m4, "dup_id": m5,
    "bad_summary": m6, "bad_blocks": m7, "stale_category": m8, "inconsistent_mode": m9,
    "bad_kind": bad_kind, "non_dict_item": non_dict,
}
rec_file = TMP / "reconcile_cases.json"
rec_file.write_text(json.dumps({"good": good_j, "cases": rec_cases}), encoding="utf-8")


def reconcile_all(lib: Path) -> dict:
    _, out, _ = run(
        [sys.executable, "-B", "-c",
         "import json, sys\n"
         "sys.path.insert(0, sys.argv[1])\n"
         "import val_escalate as ve\n"
         "d = json.load(open(sys.argv[3], encoding='utf-8'))\n"
         "g = d['good']\n"
         "print(json.dumps({k: ve._reconcile_selector_json(sys.argv[2], o, g['base'], set(g['changed']), g['category'], g['diff_fp'])\n"
         "                  for k, o in d['cases'].items()}))\n",
         str(lib), str(r5_tr), str(rec_file)],
        r5_tr,
    )
    return json.loads(out)


rec_got = reconcile_all(ROOT / "tests/lib")
if rec_got["control"] != [True, "diff", [], legacy_items]:
    sys.exit(f"FAIL AC5f control: valid selector JSON was not reconciled as ok=True: {rec_got['control']}")
for label, got in rec_got.items():
    if label != "control" and got != [False, "full", [], []]:
        sys.exit(f"FAIL AC5f({label}) rejected selector JSON must return ok=False, full, no items; got {got}")
# External red twin: the exact 0905e6b6 mutant reports ok=True for the three invalid-item payloads, and only for them
tw5f_lib = copy_external_lib("tw5f_lib")
mutate_once(
    tw5f_lib / "val_escalate.py",
    'it.get("status") not in counts:\n            return False, "full", [], []',
    'it.get("status") not in counts:\n            return True, "full", [], []',
    "AC5f",
)
wrong = {k for k, got in reconcile_all(tw5f_lib).items() if got != rec_got[k]}
if wrong != {"bad_status", "bad_kind", "non_dict_item"}:
    sys.exit(f"FAIL AC5f red twin 0905e6b6 was not detected by the invalid-item payloads: {sorted(wrong)}")

# 5g. Send-back 2, survivor 0704a104: the real `selective.sh build-enforcement` command MUST build a runnable script
#     on a signed, targeted edge (temporary repo only; the pack itself stays OFF, see AC6).
r5_be = make_syn_repo("ac5g_build_enf")
hop_be = r5_be / "docs/cascade/hop-state.md"
hop_be.write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: none\n", encoding="utf-8")
sv_be = run([sys.executable, "-B", "tests/lib/shadow_val.py", "selector-version", "--root", str(r5_be)], r5_be)[1].strip()
head_be = run(["git", "rev-parse", "HEAD"], r5_be)[1].strip()
ev_be = "".join(
    json.dumps({
        "observation_id": f"obs-real-{i:02d}", "run_id": f"loop-seed-{i:02d}",
        "matched_runs": [f"enf-seed-{i:02d}", f"reg-seed-{i:02d}"], "slice": f"prior-slice-{i:02d}",
        "commit": head_be, "worktree_fp": "0" * 64, "selector_version": sv_be, "category": "isolated-product",
        "source": "real", "valid": True, "green_run": False, "kinds": ["enforcement", "regress"],
        "expected_kinds": ["enforcement", "regress"], "excluded_count": 2,
        "failed_checks": [{"kind": "enforcement", "id": "T1", "predicted_status": "selected", "reason_type": "direct", "dur_ms": 10}],
        "hits": 1, "misses": [], "excluded_ms": 1200, "all_selected": False, "recorded_at": "2026-01-01T00:00:00Z",
    }, sort_keys=True) + "\n"
    for i in range(1, 11)
)
(r5_be / "docs/cascade/shadow-evidence.jsonl").write_text(ev_be, encoding="utf-8")
gcommit(r5_be, "close hop and commit evidence")
ev_dig = hashlib.sha256(ev_be.encode("utf-8")).hexdigest()
sig_be = r5_be / "docs/cascade/selective-acceptance.md"
sig_be.write_text(
    f"<EDIT>\nSELECTIVE_ACCEPT: id=SA-1 category=isolated-product evidence_digest={ev_dig} expires=2099-12-31\n</EDIT>\n",
    encoding="utf-8",
)
gcommit(r5_be, "fixture signature")
hop_be.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-be\n", encoding="utf-8")
gcommit(r5_be, "open s-be")
(r5_be / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")

ev_res = json.loads(run(["bash", "tests/selective.sh", "evaluate", "--root", str(r5_be), "--json"], r5_be)[1])
if ev_res["mode"] != "targeted" or ev_res["excluded_ids"]["enforcement"] != ["T3"]:
    sys.exit(f"FAIL AC5g fixture is not a targeted edge that excludes only T3: {ev_res}")
be_out = TMP / "enf_cli.sh"
run(["bash", "tests/selective.sh", "build-enforcement", "--root", str(r5_be), "--out", str(be_out)], r5_be)
if not be_out.is_file() or not os.access(be_out, os.X_OK):
    sys.exit("FAIL AC5g build-enforcement did not write an executable script")
be_run = TMP / "enf_cli_root"
be_run.mkdir()
_, cli_run, _ = run(["bash", str(be_out)], r5_be, env={"_BDD_SEL_ROOT": str(be_run)})
if "PASS  T1" not in cli_run or "PASS  T2" not in cli_run or "NOT_RUN  T3" not in cli_run or "PASS  T3" in cli_run:
    sys.exit(f"FAIL AC5g generated script did not run T1/T2 and skip T3:\n{cli_run}")
if not (be_run / ".sent_pair").is_file() or (be_run / ".sent_t3").exists():
    sys.exit("FAIL AC5g generated script ran the wrong blocks (sentinel mismatch)")

# External red twin: the exact 0704a104 mutant (build call deleted) crashes and writes no script; the unmutated copy works
tw5g_lib = copy_external_lib("tw5g_lib")
tw5g_cmd = [sys.executable, "-B", str(tw5g_lib / "selective.py"), "build-enforcement", "--root", str(r5_be), "--out"]
run(tw5g_cmd + [str(TMP / "enf_tw_ctrl.sh")], r5_be)
if (TMP / "enf_tw_ctrl.sh").read_bytes() != be_out.read_bytes():
    sys.exit("FAIL AC5g unmutated external copy built a different script")
mutate_once(
    tw5g_lib / "selective.py",
    'script, errors = build_enforcement_script(enf_path.read_text(encoding="utf-8"), set(res["excluded_ids"]["enforcement"]))',
    "pass",
    "AC5g",
)
_, _, tw5g_err = run(tw5g_cmd + [str(TMP / "enf_tw_mut.sh")], r5_be, ok=False)
if "NameError" not in tw5g_err or (TMP / "enf_tw_mut.sh").exists():
    sys.exit(f"FAIL AC5g red twin 0704a104 did not break build-enforcement: {tw5g_err[-300:]}")

# Fail closed: an inventory error (orphan t-call) on a targeted edge writes no script and returns 1
orphan_out = TMP / "enf_orphan.sh"
_, orc, _ = run(
    [sys.executable, "-B", "-c",
     "import sys\n"
     "from pathlib import Path\n"
     "sys.path.insert(0, sys.argv[1])\n"
     "import selective\n"
     "p = Path(sys.argv[2]) / 'tests/enforcement.sh'\n"
     "res = selective.evaluate(sys.argv[2])\n"
     "assert res['mode'] == 'targeted', res\n"
     "selective.evaluate = lambda root: res\n"
     "p.write_text(p.read_text(encoding='utf-8').replace('# ---- T1 / T2', 't T99 1 \"orphan\"\\n# ---- T1 / T2', 1), encoding='utf-8')\n"
     "print(selective.cmd_build_enforcement(sys.argv[2], sys.argv[3]))\n",
     str(r5_be / "tests/lib"), str(r5_be), str(orphan_out)],
    r5_be,
)
if orc.strip() != "1" or orphan_out.exists():
    sys.exit(f"FAIL AC5g build-enforcement accepted an orphan inventory: rc={orc.strip()} wrote={orphan_out.exists()}")
run(["git", "checkout", "--", "tests/enforcement.sh"], r5_be)

# Fail closed: without the signature the same edge is full, so the command returns non-zero and writes no script
sig_be.unlink()
gcommit(r5_be, "revoke fixture signature")
full_out = TMP / "enf_full.sh"
run(["bash", "tests/selective.sh", "build-enforcement", "--root", str(r5_be), "--out", str(full_out)], r5_be, ok=False)
if full_out.exists():
    sys.exit("FAIL AC5g build-enforcement wrote a script in full mode")

# 5d. shadow_val.py fail-open when sibling test_select.py fails to import (SyntaxError) (C21)!
r5_fo = make_syn_repo("ac5d_shadow_failopen")
(r5_fo / "tests/lib/test_select.py").write_text("def broken(:\n", encoding="utf-8")
run(["bash", "tests/shadow.sh", "predict", "--root", str(r5_fo), "--run-id", "fo-1"], r5_fo, needle="SHADOW_PREDICT")
p_fo = json.loads((r5_fo / ".cascade/shadow/pred-fo-1.json").read_text(encoding="utf-8"))
if p_fo["mode"] != "full" or p_fo["category"] != "unknown" or len(p_fo["items"]) != 5 or any(it["status"] != "unknown" for it in p_fo["items"]):
    sys.exit(f"FAIL AC5d shadow_val did not fail open on broken test_select import: {p_fo}")

# 5e. External red twin F08 (C24): unmutated control selects T1+T2; disabling block_members promotion leaves T1 excluded in diff mode!
tw5_blk = copy_external_lib("tw5_blk")
ts5 = tw5_blk / "test_select.py"
j5_ctrl = sel_json(r5, script=ts5)
by5_ctrl = {(it["kind"], it["id"]): it for it in j5_ctrl["items"]}
if j5_ctrl["mode"] != "diff" or by5_ctrl[("enforcement", "T1")]["status"] != "selected":
    sys.exit(f"FAIL AC5e unmutated control failed: {by5_ctrl[('enforcement', 'T1')]}")
mutate_once(ts5, "for gid in block_members:  # shared-block peer promotion", "for gid in ():  # disabled peer promotion", "AC5e")
j5_mut = sel_json(r5, script=ts5)
by5_mut = {(it["kind"], it["id"]): it for it in j5_mut["items"]}
if j5_mut["mode"] != "diff" or by5_mut[("enforcement", "T2")]["status"] != "selected" or by5_mut[("enforcement", "T1")]["status"] != "excluded":
    sys.exit(f"FAIL AC5e red twin did not leave T1 excluded when block_members promotion disabled: {by5_mut[('enforcement', 'T1')]}")
print("PASS  AC5  F07/F08 versioned JSON + payload_digest, fixed-point blocks, runnable selective, isolated reconciliation, shadow fail-open + red twin")


# =============================================================================
# AC6: T153 stays OFF, affected.py byte-identical to BASELINE_MAIN (raw bytes, C26), D1 check+twin & lint clean
# =============================================================================
if (ROOT / "docs/cascade/selective-acceptance.md").exists():
    sys.exit("FAIL AC6 docs/cascade/selective-acceptance.md exists — T153 must remain OFF")
cat_p = subprocess.run(["git", "-C", str(ROOT), "cat-file", "-e", f"{BASELINE_MAIN}:tests/lib/affected.py"], capture_output=True)
if cat_p.returncode != 0:
    sys.exit(f"FAIL AC6 baseline commit {BASELINE_MAIN}:tests/lib/affected.py unavailable in git history")
aff_base = subprocess.run(["git", "-C", str(ROOT), "show", f"{BASELINE_MAIN}:tests/lib/affected.py"], capture_output=True, check=True).stdout
aff_now = (ROOT / "tests/lib/affected.py").read_bytes()
if aff_base != aff_now:
    sys.exit(f"FAIL AC6 tests/lib/affected.py raw bytes changed relative to {BASELINE_MAIN}")
run(["bash", "tests/dsharp_strength.sh"], ROOT, needle="D1")
run(["bash", "tests/lint.sh"], ROOT, needle="LINT clean")
print("PASS  AC6  T153 OFF, affected.py byte-identical, D1 check+red twin GREEN & lint clean")
print("T156 AC all PASS")
PY
