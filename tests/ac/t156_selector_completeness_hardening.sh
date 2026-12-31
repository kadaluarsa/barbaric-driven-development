#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t156-selector-completeness-hardening (AC1-AC6 + external red twins).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

python3 -B - "$ROOT" "$TMP" <<'PY'
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])
BASELINE_MAIN = "cc59ed4"

BASE_ENV = os.environ.copy()
for k in list(BASE_ENV):
    if k.startswith(("GIT_", "CASCADE_", "BDD_FORCE_FULL", "BDD_TARGETED", "BDD_SKIP_ESCALATE",
                     "BDD_SHADOW", "BDD_SELECTIVE_EDGE", "BDD_MUTANT_RUN")):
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
    run(["git", "add", "-A"], repo)
    run(["git", "-c", "core.hooksPath=/dev/null", "commit", "-qm", msg], repo)


def sel_json(repo: Path, extra=None) -> dict:
    _, out, _ = run([sys.executable, "-B", str(repo / "tests/lib/test_select.py"), "--root", str(repo), "--json"] + (extra or []), repo)
    return json.loads(out)


def copy_external_lib(name: str) -> Path:
    dst = TMP / name
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(ROOT / "tests/lib", dst)
    return dst


def make_syn_repo(name: str) -> Path:
    r = TMP / name
    if r.exists():
        shutil.rmtree(r)
    r.mkdir(parents=True)
    run(["git", "init", "-q"], r)
    run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], r)
    shutil.copytree(ROOT / "tests/lib", r / "tests/lib")
    for s in ("select.sh", "shadow.sh", "val_escalate.sh", "selective.sh"):
        shutil.copy2(ROOT / "tests" / s, r / "tests" / s)
    (r / "docs/cascade/laws").mkdir(parents=True)
    (r / "docs/notes").mkdir(parents=True)
    (r / "src/billing").mkdir(parents=True)
    (r / "src/auth").mkdir(parents=True)
    (r / "src/common").mkdir(parents=True)
    (r / ".claude/hooks").mkdir(parents=True)
    (r / "tests/ac").mkdir(parents=True)
    (r / "docs/cascade/envelope.md").write_text("# Envelope\n\n<EDIT>\n</EDIT>\n", encoding="utf-8")
    (r / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-syn\n", encoding="utf-8")
    (r / "docs/cascade/goal.md").write_text("# Goal\n", encoding="utf-8")
    (r / "docs/notes/readme.md").write_text("# Inert note\n", encoding="utf-8")
    (r / "LICENSE").write_text("MIT\n", encoding="utf-8")
    (r / "USAGE.md").write_text("# Usage\n", encoding="utf-8")
    (r / ".gitignore").write_text(".cascade/\n", encoding="utf-8")
    (r / "src/billing/ledger.py").write_text("L = 1\n", encoding="utf-8")
    (r / "src/auth/login.py").write_text("A = 1\n", encoding="utf-8")
    (r / "src/common/util.py").write_text("U = 1\n", encoding="utf-8")
    (r / "tests/test_billing.py").write_text("def test_ok(): pass\n", encoding="utf-8")
    (r / ".claude/hooks/helper_h.py").write_text("H = 1\n", encoding="utf-8")
    (r / ".claude/hooks/consumer_h.py").write_text("import helper_h\n", encoding="utf-8")
    (r / "tests/lib/good_mod.py").write_text("import helper_h\nX = 1\n", encoding="utf-8")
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
        "echo ran_pair >> \"$ROOT/.sent_pair\"\n"
        't T1 1 "pair one"\n'
        't T2 1 "pair two"\n'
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
        "shared_groups": [],
        "install_payload": [],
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
    gcommit(r, "init syn")
    return r


# =============================================================================
# AC1 (F01): Exact inventory equality between regress.md / enforcement.sh and
#            select_deps.json in pack + lint.sh / --check-inventory guard (+ red twin)
# =============================================================================
# 1a. Live pack passes --check-inventory and has all T146/T147/T150/T151/T152/T153 entries
run([sys.executable, "-B", str(ROOT / "tests/lib/test_select.py"), "--root", str(ROOT), "--check-inventory"], ROOT, needle="INVENTORY ok")
pack_deps = json.loads((ROOT / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
for req_cmd in (
    "bash tests/ac/t146_law_discovery_history.sh",
    "bash tests/ac/t147_law_discovery_nightly.sh",
    "bash tests/ac/t150_dependency_aware_test_selection.sh",
    "bash tests/ac/t151_shadow_validation.sh",
    "bash tests/ac/t152_validation_escalation.sh",
    "bash tests/ac/t153_selective_acceptance.sh",
):
    rec = pack_deps["regress"].get(req_cmd)
    if not isinstance(rec, dict) or rec.get("complete") is not True:
        sys.exit(f"FAIL AC1a select_deps.json missing complete entry for {req_cmd}: {rec}")

# 1b. Drift in regress.md (missing record in select_deps.json) fails --check-inventory AND real tests/lint.sh!
r1 = make_syn_repo("ac1_inv")
(r1 / "docs/cascade/regress.md").write_text(
    (r1 / "docs/cascade/regress.md").read_text(encoding="utf-8") + "REGRESS: bash tests/ac/reg_new.sh\n",
    encoding="utf-8",
)
_, inv_out, inv_err = run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False)
if "reg_new.sh" not in (inv_out + inv_err) or "missing" not in (inv_out + inv_err).lower():
    sys.exit(f"FAIL AC1b --check-inventory did not report missing regress entry reg_new.sh:\n{inv_out}\n{inv_err}")
# Also verify extra stale record fails --check-inventory
deps1_extra = json.loads((r1 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
deps1_extra["regress"]["bash tests/ac/stale_ghost.sh"] = {"complete": True, "entry": "tests/ac/stale_ghost.sh", "deps": ["tests/ac/stale_ghost.sh"]}
(r1 / "tests/lib/select_deps.json").write_text(json.dumps(deps1_extra, indent=2) + "\n", encoding="utf-8")
_, inv_e_out, inv_e_err = run([sys.executable, "-B", str(r1 / "tests/lib/test_select.py"), "--root", str(r1), "--check-inventory"], r1, ok=False)
if "stale_ghost.sh" not in (inv_e_out + inv_e_err):
    sys.exit(f"FAIL AC1b --check-inventory did not report extra stale regress entry:\n{inv_e_out}\n{inv_e_err}")
# End-to-end tests/lint.sh check on full pack clone with regress.md drift
r1_pack = TMP / "ac1_pack_lint"
shutil.copytree(ROOT, r1_pack, ignore=shutil.ignore_patterns(".cascade", ".worktrees", "__pycache__"))
(r1_pack / "docs/cascade/regress.md").write_text(
    (r1_pack / "docs/cascade/regress.md").read_text(encoding="utf-8") + "\nREGRESS: bash tests/ac/fake_drift.sh\n",
    encoding="utf-8",
)
_, l_out, l_err = run(["bash", "tests/lint.sh"], r1_pack, ok=False)
if "fake_drift.sh" not in (l_out + l_err):
    sys.exit(f"FAIL AC1b tests/lint.sh did not fail on regress.md drift fake_drift.sh:\n{l_out}\n{l_err}")

# 1c. External red twin: removing a regress record from select_deps.json without --check-inventory check would pass silently
tw1_lib = copy_external_lib("tw1_lib")
ts1 = tw1_lib / "test_select.py"
ts1_src = ts1.read_text(encoding="utf-8")
ts1_mut = ts1_src.replace("return 1 if errs else 0", "return 0")
if ts1_mut == ts1_src:
    sys.exit("FAIL AC1c red-twin anchor `return 1 if errs else 0` not found in test_select.py")
ts1.write_text(ts1_mut, encoding="utf-8")
run([sys.executable, "-B", str(ts1), "--root", str(r1), "--check-inventory"], r1, ok=True)
print("PASS  AC1  F01 exact inventory equality in pack, --check-inventory & lint.sh guard + external red twin")


# =============================================================================
# AC2 (F02): USAGE.md, .gitignore, and missing install.sh payload files mapped;
#            no blanket doc exemption for operational docs/config (+ red twin)
# =============================================================================
# 2a. install_payload includes all 5 previously missing shipped files
payload = set(pack_deps.get("install_payload", []))
for must_have in (
    ".github/workflows/nightly.yml",
    "docs/cascade/mutation-types.md",
    "docs/cascade/skill-binding.md",
    ".claude/settings.json",
    "opencode.jsonc",
):
    if must_have not in payload:
        sys.exit(f"FAIL AC2a select_deps.json install_payload missing {must_have}")

# 2b. Editing USAGE.md selects t145 and t149; editing .gitignore selects t149 (pack repo via temp clone)
r2p = TMP / "ac2_pack"
shutil.copytree(ROOT, r2p, ignore=shutil.ignore_patterns(".cascade", ".worktrees", "__pycache__"))
(r2p / "docs/cascade/hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s-doc\n", encoding="utf-8")
gcommit(r2p, "open s-doc")

(r2p / "USAGE.md").write_text((r2p / "USAGE.md").read_text(encoding="utf-8") + "\n<!-- edit -->\n", encoding="utf-8")
j2_u = sel_json(r2p)
by_u = {(it["kind"], it["id"]): it for it in j2_u["items"]}
for cmd in ("bash tests/ac/t145_discovery_execution.sh", "bash tests/ac/t149_validator_runtime_telemetry.sh"):
    if by_u[("regress", cmd)]["status"] != "selected":
        sys.exit(f"FAIL AC2b editing USAGE.md did not select {cmd}: {by_u[('regress', cmd)]}")
if j2_u["category"] == "docs-only":
    sys.exit(f"FAIL AC2b editing USAGE.md was falsely classified as docs-only: {j2_u['category']}")
run(["git", "checkout", "--", "USAGE.md"], r2p)

(r2p / ".gitignore").write_text((r2p / ".gitignore").read_text(encoding="utf-8") + "\n# edit\n", encoding="utf-8")
j2_g = sel_json(r2p)
by_g = {(it["kind"], it["id"]): it for it in j2_g["items"]}
if by_g[("regress", "bash tests/ac/t149_validator_runtime_telemetry.sh")]["status"] != "selected":
    sys.exit(f"FAIL AC2b editing .gitignore did not select t149: {by_g[('regress', 'bash tests/ac/t149_validator_runtime_telemetry.sh')]}")
if j2_g["category"] == "docs-only":
    sys.exit(f"FAIL AC2b editing .gitignore was falsely classified as docs-only: {j2_g['category']}")
run(["git", "checkout", "--", ".gitignore"], r2p)

# 2c. Unmapped USAGE.md or .gitignore in a repo without edges MUST emit UNMAPPED (no blanket exemption!)
r2s = make_syn_repo("ac2_unmapped_cfg")
(r2s / "USAGE.md").write_text("# Usage changed\n", encoding="utf-8")
j2s = sel_json(r2s)
if "USAGE.md" not in j2s["unmapped"] or j2s["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC2c unmapped USAGE.md was blanket-exempted instead of UNMAPPED: {j2s}")
run(["git", "checkout", "--", "USAGE.md"], r2s)

# 2d. External red twin: restoring USAGE.md to inert docs suppresses UNMAPPED
tw2_lib = copy_external_lib("tw2_lib")
ts2 = tw2_lib / "test_select.py"
ts2_src = ts2.read_text(encoding="utf-8")
ts2_mut = ts2_src.replace('INERT_DOC_FILES = {"LICENSE"}', 'INERT_DOC_FILES = {"LICENSE", "USAGE.md"}')
if ts2_mut == ts2_src:
    sys.exit("FAIL AC2d red-twin anchor `INERT_DOC_FILES = {\"LICENSE\"}` not found in test_select.py")
ts2.write_text(ts2_mut, encoding="utf-8")
(r2s / "USAGE.md").write_text("# Usage changed\n", encoding="utf-8")
_, out_tw2, _ = run([sys.executable, "-B", str(ts2), "--root", str(r2s), "--json"], r2s)
if "USAGE.md" in json.loads(out_tw2)["unmapped"]:
    sys.exit("FAIL AC2d red twin still emitted UNMAPPED USAGE.md when USAGE.md added to INERT_DOC_FILES")
print("PASS  AC2  F02 USAGE.md/.gitignore/install_payload edges, no blanket doc exemption & external red twin")


# =============================================================================
# AC3 (F03): Preserve leading dot on .claude/... imports, base-snapshot deleted-dep
#            resolution, missing & syntax-error deps propagate as unknown (+ red twin)
# =============================================================================
r3 = make_syn_repo("ac3_f03")

# 3a. Editing .claude/hooks/helper_h.py MUST select T3 via indirect Python import from .claude/hooks/consumer_h.py!
(r3 / ".claude/hooks/helper_h.py").write_text("H = 2\n", encoding="utf-8")
j3a = sel_json(r3)
t3_a = next(it for it in j3a["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_a["status"] != "selected" or t3_a["reason_type"] != "indirect-dependency":
    sys.exit(f"FAIL AC3a hidden .claude/hooks/helper_h.py import was broken by lstrip('./'): {t3_a}")
run(["git", "checkout", "--", ".claude/hooks/helper_h.py"], r3)

# 3b. SyntaxError in a dependency file MUST mark dependent check `unknown` (never silently empty!)
(r3 / ".claude/hooks/consumer_h.py").write_text("def broken(:\n", encoding="utf-8")
j3b = sel_json(r3)
# Check via another dep pointing to broken file while unrelated file changed
run(["git", "checkout", "--", ".claude/hooks/consumer_h.py"], r3)
(r3 / ".claude/hooks/helper_h.py").write_text("def broken(:\n", encoding="utf-8")
gcommit(r3, "commit broken helper_h")
(r3 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j3b2 = sel_json(r3)
t3_b = next(it for it in j3b2["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_b["status"] != "unknown" or "syntax" not in t3_b["reason"].lower():
    sys.exit(f"FAIL AC3b Python SyntaxError in transitive dep did not mark T3 unknown: {t3_b}")
run(["git", "reset", "--hard", "HEAD~1"], r3)

# 3c. Truly missing dependency file (absent in both base and worktree) MUST mark check `unknown`;
#     deleted dependency file (present in base, removed in worktree) MUST fall back to base snapshot!
deps3c = json.loads((r3 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
deps3c["enforcement"]["T3"]["deps"] = ["tests/lib/nonexistent_dep.py"]
(r3 / "tests/lib/select_deps.json").write_text(json.dumps(deps3c, indent=2) + "\n", encoding="utf-8")
gcommit(r3, "point T3 at missing file")
(r3 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j3c = sel_json(r3)
t3_c = next(it for it in j3c["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_c["status"] != "unknown" or "missing" not in t3_c["reason"].lower():
    sys.exit(f"FAIL AC3c missing dependency file silently yielded excluded instead of unknown: {t3_c}")
run(["git", "reset", "--hard", "HEAD~1"], r3)

# Deleted intermediate dependency (.claude/hooks/consumer_h.py deleted, .claude/hooks/helper_h.py modified):
# base-snapshot fallback preserves outgoing edge consumer_h.py -> helper_h.py so T3 is selected (not missing/unknown)!
run(["git", "rm", "-q", ".claude/hooks/consumer_h.py"], r3)
(r3 / ".claude/hooks/helper_h.py").write_text("H = 99\n", encoding="utf-8")
j3c2 = sel_json(r3)
t3_c2 = next(it for it in j3c2["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_c2["status"] != "selected":
    sys.exit(f"FAIL AC3c deleted dep base-snapshot fallback did not keep T3 selected: {t3_c2}")
run(["git", "reset", "--hard", "HEAD"], r3)

# 3d. External red twin: restoring cand.lstrip("./") breaks .claude/hooks/helper_h.py indirect resolution!
tw3_lib = copy_external_lib("tw3_lib")
ts3 = tw3_lib / "test_select.py"
ts3_src = ts3.read_text(encoding="utf-8")
ts3_mut = ts3_src.replace('cand = cand[2:] if cand.startswith("./") else cand', 'cand = cand.lstrip("./")')
if ts3_mut == ts3_src:
    sys.exit('FAIL AC3d red-twin anchor `cand = cand[2:] if cand.startswith("./") else cand` not found in test_select.py')
ts3.write_text(ts3_mut, encoding="utf-8")
(r3 / ".claude/hooks/helper_h.py").write_text("H = 3\n", encoding="utf-8")
_, out_tw3, _ = run([sys.executable, "-B", str(ts3), "--root", str(r3), "--json"], r3)
t3_tw = next(it for it in json.loads(out_tw3)["items"] if it["kind"] == "enforcement" and it["id"] == "T3")
if t3_tw["status"] == "selected" and t3_tw["reason_type"] == "indirect-dependency":
    sys.exit(f"FAIL AC3d red twin still resolved .claude/hooks/ import with lstrip('./'): {t3_tw}")
print("PASS  AC3  F03 .claude/ hidden-path import, SyntaxError/missing dep -> unknown & external red twin")


# =============================================================================
# AC4 (F04 & F05): Independent coverage of BOTH rename endpoints, git ls-files rc check,
#                  and ownership-aware isolated-product classification (+ red twin)
# =============================================================================
r4 = make_syn_repo("ac4_f04_f05")

# 4a. Renaming mapped src/billing/ledger.py -> unmapped src/unmapped_dest/ledger.py MUST emit UNMAPPED on dest & excluded=0!
(r4 / "src/unmapped_dest").mkdir(parents=True)
run(["git", "mv", "src/billing/ledger.py", "src/unmapped_dest/ledger.py"], r4)
j4a = sel_json(r4)
if "src/unmapped_dest/ledger.py" not in j4a["unmapped"] or j4a["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC4a rename into unmapped destination concealed unmapped dest: {j4a}")
run(["git", "mv", "src/unmapped_dest/ledger.py", "src/billing/ledger.py"], r4)

# 4b. Ownership-aware classification (F05):
#   - src/billing/ledger.py + src/auth/login.py -> multi-module (NOT isolated-product!)
(r4 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
(r4 / "src/auth/login.py").write_text("A = 2\n", encoding="utf-8")
j4_mm = sel_json(r4)
if j4_mm["category"] != "multi-module":
    sys.exit(f"FAIL AC4b src/billing/ + src/auth/ misclassified as {j4_mm['category']} (expected multi-module)")
run(["git", "checkout", "--", "src/billing/ledger.py", "src/auth/login.py"], r4)

#   - src/common/util.py -> NOT isolated-product (shared/common package -> multi-module!)
(r4 / "src/common/util.py").write_text("U = 2\n", encoding="utf-8")
j4_cm = sel_json(r4)
if j4_cm["category"] == "isolated-product":
    sys.exit(f"FAIL AC4b src/common/util.py misclassified as isolated-product: {j4_cm['category']}")
run(["git", "checkout", "--", "src/common/util.py"], r4)

#   - src/billing/ledger.py + tests/test_billing.py -> isolated-product (co-located test allowed!)
(r4 / "src/billing/ledger.py").write_text("L = 3\n", encoding="utf-8")
(r4 / "tests/test_billing.py").write_text("def test_ok(): assert True\n", encoding="utf-8")
j4_co = sel_json(r4)
if j4_co["category"] != "isolated-product":
    sys.exit(f"FAIL AC4b src/billing/ + tests/test_billing.py should be isolated-product, got {j4_co['category']}")
run(["git", "checkout", "--", "src/billing/ledger.py", "tests/test_billing.py"], r4)

#   - docs/cascade/goal.md or .gitignore -> NOT docs-only!
(r4 / "docs/cascade/goal.md").write_text("# Goal changed\n", encoding="utf-8")
j4_op = sel_json(r4)
if j4_op["category"] == "docs-only":
    sys.exit(f"FAIL AC4b operational docs/cascade/goal.md classified as docs-only: {j4_op['category']}")
run(["git", "checkout", "--", "docs/cascade/goal.md"], r4)

#   - Truly inert doc (docs/notes/readme.md) -> docs-only!
(r4 / "docs/notes/readme.md").write_text("# Inert note v2\n", encoding="utf-8")
j4_in = sel_json(r4)
if j4_in["category"] != "docs-only":
    sys.exit(f"FAIL AC4b inert docs/notes/readme.md should be docs-only, got {j4_in['category']}")
run(["git", "checkout", "--", "docs/notes/readme.md"], r4)

# 4c. Non-zero `git ls-files --others` MUST fail closed in BOTH test_select.py and val_escalate.py!
fake_bin = TMP / "fake_git_bin"
fake_bin.mkdir()
real_git = shutil.which("git")
fake_git = fake_bin / "git"
fake_git.write_text(
    f"#!/usr/bin/env bash\n"
    f'for a in "$@"; do if [[ "$a" == "ls-files" ]]; then exit 128; fi; done\n'
    f'exec "{real_git}" "$@"\n',
    encoding="utf-8",
)
fake_git.chmod(0o755)
fail_path_env = {"PATH": f"{fake_bin}:{os.environ.get('PATH', '')}"}
_, out4c_sel, _ = run([sys.executable, "-B", str(r4 / "tests/lib/test_select.py"), "--root", str(r4), "--json"], r4, env=fail_path_env)
j4c_sel = json.loads(out4c_sel)
if j4c_sel["mode"] != "full" or j4c_sel["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC4c test_select.py ignored git ls-files exit 128: {j4c_sel}")
_, out4c_esc, _ = run(["bash", "tests/val_escalate.sh", "--root", str(r4), "--json"], r4, env=fail_path_env)
j4c_esc = json.loads(out4c_esc)
if j4c_esc["decision"] != "full" or "unproven-scope" not in j4c_esc["reasons"]:
    sys.exit(f"FAIL AC4c val_escalate.py ignored git ls-files exit 128: {j4c_esc}")

# 4d. External red twin: classifying by bare top-level dir (`p.split("/", 1)[0]`) falsely marks src/billing + src/auth isolated-product!
tw4_lib = copy_external_lib("tw4_lib")
ts4 = tw4_lib / "test_select.py"
ts4_src = ts4.read_text(encoding="utf-8")
ts4_mut = re.sub(r"def _owner_key\(path: str\) -> str:.*?\n\n", 'def _owner_key(path: str) -> str:\n    return path.split("/", 1)[0]\n\n\n', ts4_src, flags=re.S)
if ts4_mut == ts4_src:
    sys.exit("FAIL AC4d red-twin anchor `def _owner_key(path: str) -> str:` not found in test_select.py")
ts4.write_text(ts4_mut, encoding="utf-8")
(r4 / "src/billing/ledger.py").write_text("L = 9\n", encoding="utf-8")
(r4 / "src/auth/login.py").write_text("A = 9\n", encoding="utf-8")
_, out_tw4, _ = run([sys.executable, "-B", str(ts4), "--root", str(r4), "--json"], r4)
if json.loads(out_tw4)["category"] != "isolated-product":
    sys.exit(f"FAIL AC4d red twin did not misclassify src/billing+src/auth as isolated-product: {out_tw4}")
print("PASS  AC4  F04/F05 independent rename endpoints, ls-files rc guard, ownership-aware isolated-product & red twin")


# =============================================================================
# AC5 (F07 & F08): Versioned JSON reconciliation in val_escalate & shadow_val
#                  AND unified enforcement block inventory across test_select & selective (+ red twins)
# =============================================================================
r5 = make_syn_repo("ac5_f07_f08")

# 5a. F08: Editing src/billing/ledger.py (T1's dep) MUST ALSO select T2 because T1 & T2 share block `# ---- T1 / T2`!
(r5 / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
j5a = sel_json(r5)
for k in ("version", "base", "changed", "category", "mode", "unmapped", "enforcement_blocks", "items", "summary", "selection_digest"):
    if k not in j5a:
        sys.exit(f"FAIL AC5a --json missing required field {k}: {j5a}")
if j5a["version"] != 1 or j5a["summary"]["total"] != len(j5a["items"]):
    sys.exit(f"FAIL AC5a --json version/summary mismatch: {j5a}")
by5a = {(it["kind"], it["id"]): it for it in j5a["items"]}
if by5a[("enforcement", "T1")]["status"] != "selected" or by5a[("enforcement", "T2")]["status"] != "selected":
    sys.exit(f"FAIL AC5a F08 shared block T1/T2 did not select T2 when T1 was selected: T1={by5a[('enforcement','T1')]} T2={by5a[('enforcement','T2')]}")
if by5a[("enforcement", "T3")]["status"] != "excluded":
    sys.exit(f"FAIL AC5a isolated T3 should stay excluded: {by5a[('enforcement','T3')]}")

# 5b. F08: Malformed enforcement.sh (orphan `t T99` outside header block) MUST fail closed in test_select AND selective!
r5_bad = make_syn_repo("ac5b_orphan")
(r5_bad / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
enf_bad = (r5_bad / "tests/enforcement.sh").read_text(encoding="utf-8").replace(
    "# ---- T1 / T2  shared pair ----\n",
    't T99 1 "orphan before header"\n# ---- T1 / T2  shared pair ----\n',
)
(r5_bad / "tests/enforcement.sh").write_text(enf_bad, encoding="utf-8")
j5_bad = sel_json(r5_bad)
if j5_bad["mode"] != "full" or j5_bad["summary"]["excluded"] != 0:
    sys.exit(f"FAIL AC5b orphan t-call outside header block did not fail closed to full: {j5_bad}")
run([sys.executable, "-B", str(r5_bad / "tests/lib/selective.py"), "build-enforcement", "--root", str(r5_bad), "--out", str(TMP / "bad_enf.sh")], r5_bad, ok=False)

# 5c. F07: Truncated/partial JSON (even with valid selection_digest!) AND bad-digest full JSON from test_select.py
#     MUST be rejected by BOTH val_escalate.py (unproven-scope) AND shadow_val.py (mode=full, all 5 unknown)!
def _canon_digest(obj: dict) -> str:
    body = {k: obj[k] for k in ("version", "base", "mode", "category", "changed", "unmapped", "items")}
    return hashlib.sha256(json.dumps(body, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()

r5_tr = make_syn_repo("ac5c_trunc_json")
(r5_tr / "src/billing/ledger.py").write_text("L = 2\n", encoding="utf-8")
partial_payload = {
    "version": 1,
    "base": "deadbeef",
    "changed": ["src/billing/ledger.py"],
    "category": "isolated-product",
    "mode": "diff",
    "unproven": "",
    "unmapped": [],
    "enforcement_blocks": [],
    "items": [{"id": "T1", "kind": "enforcement", "status": "selected", "reason_type": "direct-dependency", "source": "tests/enforcement.sh:7", "reason": "x"}],
    "summary": {"total": 1, "selected": 1, "excluded": 0, "unknown": 0, "effective": 1},
}
partial_payload["selection_digest"] = _canon_digest(partial_payload)
(r5_tr / "tests/lib/test_select.py").write_text(
    "import json\n"
    f"print(json.dumps({partial_payload!r}))\n",
    encoding="utf-8",
)
# Run external val_escalate & shadow_val pointing at r5_tr (keep r5_tr's tampered test_select.py as subprocess target)
tw5_lib = copy_external_lib("tw5_lib")
_, out5_esc, _ = run([sys.executable, "-B", str(tw5_lib / "val_escalate.py"), "--root", str(r5_tr), "--json"], r5_tr)
d5_esc = json.loads(out5_esc)
if d5_esc["decision"] != "full" or "unproven-scope" not in d5_esc["reasons"]:
    sys.exit(f"FAIL AC5c val_escalate accepted partial selector JSON (valid digest, missing live items): {d5_esc}")

run([sys.executable, "-B", str(tw5_lib / "shadow_val.py"), "predict", "--root", str(r5_tr), "--run-id", "trunc-1"], r5_tr, needle="SHADOW_PREDICT")
pred5_tr = json.loads((r5_tr / ".cascade/shadow/pred-trunc-1.json").read_text(encoding="utf-8"))
if pred5_tr["mode"] != "full" or any(it["status"] != "unknown" for it in pred5_tr["items"]) or len(pred5_tr["items"]) != 5:
    sys.exit(f"FAIL AC5c shadow_val accepted partial selector JSON instead of failing closed to full/5 unknown: {pred5_tr}")

# Also test full-item JSON with tampered selection_digest -> rejected by BOTH val_escalate & shadow_val!
bad_dig_payload = dict(j5a)
bad_dig_payload["selection_digest"] = "0" * 64
(r5_tr / "tests/lib/test_select.py").write_text(
    "import json\n"
    f"print(json.dumps({bad_dig_payload!r}))\n",
    encoding="utf-8",
)
_, out5_esc2, _ = run([sys.executable, "-B", str(tw5_lib / "val_escalate.py"), "--root", str(r5_tr), "--json"], r5_tr)
d5_esc2 = json.loads(out5_esc2)
if d5_esc2["decision"] != "full" or "unproven-scope" not in d5_esc2["reasons"]:
    sys.exit(f"FAIL AC5c val_escalate accepted tampered selection_digest: {d5_esc2}")

run([sys.executable, "-B", str(tw5_lib / "shadow_val.py"), "predict", "--root", str(r5_tr), "--run-id", "baddig-1"], r5_tr, needle="SHADOW_PREDICT")
pred5_bd = json.loads((r5_tr / ".cascade/shadow/pred-baddig-1.json").read_text(encoding="utf-8"))
if pred5_bd["mode"] != "full" or any(it["status"] != "unknown" for it in pred5_bd["items"]) or len(pred5_bd["items"]) != 5:
    sys.exit(f"FAIL AC5c shadow_val accepted tampered selection_digest: {pred5_bd}")

# 5d. External red twin F08: disabling shared-block promotion in test_select.py leaves T2 excluded when T1 is selected!
tw5_blk = copy_external_lib("tw5_blk")
ts5 = tw5_blk / "test_select.py"
ts5_src = ts5.read_text(encoding="utf-8")
ts5_mut = ts5_src.replace("for gid in block_members:", "for gid in [tid]:")
if ts5_mut == ts5_src:
    sys.exit("FAIL AC5d red-twin anchor `for gid in block_members:` not found in test_select.py")
ts5.write_text(ts5_mut, encoding="utf-8")
_, out_tw5, _ = run([sys.executable, "-B", str(ts5), "--root", str(r5), "--json"], r5)
by_tw5 = {(it["kind"], it["id"]): it for it in json.loads(out_tw5)["items"]}
if by_tw5[("enforcement", "T2")]["status"] != "excluded":
    sys.exit(f"FAIL AC5d red twin did not leave T2 excluded when block_members promotion disabled: {by_tw5[('enforcement','T2')]}")
print("PASS  AC5  F07/F08 versioned JSON reconciliation, unified enforcement blocks, orphan rejection & external red twin")


# =============================================================================
# AC6: T153 stays OFF, affected.py unchanged since BASELINE_MAIN, D1 & lint clean
# =============================================================================
if (ROOT / "docs/cascade/selective-acceptance.md").exists():
    sys.exit("FAIL AC6 docs/cascade/selective-acceptance.md exists — T153 must remain OFF")
aff_base = run(["git", "show", f"{BASELINE_MAIN}:tests/lib/affected.py"], ROOT)[1]
aff_now = (ROOT / "tests/lib/affected.py").read_text(encoding="utf-8")
if aff_base != aff_now:
    sys.exit(f"FAIL AC6 tests/lib/affected.py changed relative to {BASELINE_MAIN}")
run(["bash", "tests/inv/D1_context_budget.sh", "--grow", "400"], ROOT)
run(["bash", "tests/lint.sh"], ROOT)
print("PASS  AC6  T153 OFF, affected.py unchanged, D1 & lint clean")
print("T156 AC all PASS")
PY
