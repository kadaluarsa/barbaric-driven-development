#!/usr/bin/env bash
# T152 frozen oracle — automatic escalation to full validation (AC1-AC5).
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
import time
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])

BASE_ENV = os.environ.copy()
for k in list(BASE_ENV):
    if k.startswith(("GIT_", "CASCADE_", "BDD_FORCE_FULL", "BDD_TARGETED", "BDD_SKIP_ESCALATE", "BDD_SHADOW")):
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


def esc_json(repo: Path, extra_args=None, env=None) -> dict:
    cmd = ["bash", "tests/val_escalate.sh", "--root", str(repo), "--json"] + (extra_args or [])
    _, out, _ = run(cmd, repo, env=env)
    try:
        return json.loads(out)
    except ValueError as exc:
        sys.exit(f"FAIL invalid JSON from val_escalate.sh: {exc}\n{out}")


def esc_text(repo: Path, extra_args=None, env=None) -> str:
    cmd = ["bash", "tests/val_escalate.sh", "--root", str(repo)] + (extra_args or [])
    _, out, _ = run(cmd, repo, env=env)
    return out


def tree_digest(repo: Path) -> str:
    """Hash every non-.git file including gitignored .cascade/ files (C10 zero-write proof)."""
    h = hashlib.sha256()
    for p in sorted(repo.rglob("*")):
        if ".git" in p.parts or "__pycache__" in p.parts:
            continue
        if p.is_file():
            rel = p.relative_to(repo).as_posix()
            h.update(rel.encode("utf-8") + b"\0" + p.read_bytes() + b"\n")
    return h.hexdigest()


MINI_ENF = r'''#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib/cascade.sh"
fail=0
_enf_py="$ROOT/tests/lib/telemetry.py"
_enf_ms() { local v=""; [[ -f "$_enf_py" ]] && v="$(python3 -B "$_enf_py" now 2>/dev/null || true)"; echo "${v:-0}"; }
_enf_diff() { echo $(( ${2:-0} > ${1:-0} ? ${2:-0} - ${1:-0} : 0 )); }
_enf_tel() { [[ -f "$_enf_py" ]] && python3 -B "$_enf_py" "$@" >/dev/null 2>&1; }
_enf_t0="$(_enf_ms)"; _enf_prev="$_enf_t0"
_enf_run="enf-$(date +%s)-$$-$RANDOM"
_enf_head="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo -)"
_enf_fp="$(cascade_worktree_sha "$ROOT" 2>/dev/null || echo -)"; [[ -n "$_enf_fp" ]] || _enf_fp="-"
_enf_slice="$(cascade_slice 2>/dev/null || echo -)"; [[ -n "$_enf_slice" ]] || _enf_slice="-"
_enf_parent="${BDD_TELEMETRY_PARENT:--}"
_enf_tel start "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$_enf_parent"
t() {
  local _now _dur _res
  _now="$(_enf_ms)"; _dur="$(_enf_diff "$_enf_prev" "$_now")"
  if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; _res="pass"; else echo "FAIL  $1  $3"; fail=1; _res="fail"; fi
  _enf_tel record "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$1" "$_res" "$_dur" enforcement "$_enf_parent"
  _enf_prev="$(_enf_ms)"
}
_enf_finish() {
  local _res="pass"; [[ "$fail" -ne 0 ]] && _res="fail"
  _enf_tel finish "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$_res" "$(_enf_diff "$_enf_t0" "$(_enf_ms)")" "$_enf_parent"
}
# ---- T801: excluded check
t T801 "${T801_OK:-1}" "excluded check"
# ---- T802: infra/selector check
t T802 "${T802_OK:-1}" "infra check"
# ---- T803: selected app check
if [[ "${T803_OOS_LOG:-0}" -eq 1 ]]; then echo "AssertionError in src/billing/ledger.py:12"; fi
t T803 "${T803_OK:-1}" "selected app check"
if [[ "$fail" -ne 0 ]]; then _enf_finish; exit 1; fi
_enf_finish
'''


def make_obs(oid: str, category: str, sel_ver: str, commit: str, source: str = "real", misses=None, green: bool = False) -> dict:
    ms = misses or []
    hits = 0 if (green or ms) else 1
    return {
        "version": 1,
        "observation_id": oid,
        "run_id": f"run-{oid}",
        "matched_runs": [f"enf-{oid}"],
        "recorded_ms": 1700000000000,
        "commit": commit,
        "worktree_fp": "t2:" + "0" * 40,
        "slice": "s-prev",
        "category": category,
        "selector_version": sel_ver,
        "source": source,
        "valid": True,
        "invalid_reasons": [],
        "kinds": ["enforcement"],
        "total_checks": 3,
        "selected_count": 1,
        "unknown_count": 0,
        "excluded_count": 2,
        "all_selected": False,
        "total_ms": 50,
        "excluded_ms": 30,
        "failed_checks": [],
        "hits": hits,
        "misses": ms,
        "green_run": green,
    }


def write_evidence(repo: Path, rows: list[dict], commit_msg: str = "") -> None:
    p = repo / "docs/cascade/shadow-evidence.jsonl"
    p.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in rows), encoding="utf-8")
    if commit_msg:
        run(["git", "add", "docs/cascade/shadow-evidence.jsonl"], repo)
        run(["git", "commit", "-qm", commit_msg], repo, env={"CASCADE_HUMAN": "1"})


# Capture affected.sh baseline on ROOT BEFORE any val_escalate.sh calls (C10)
AFF_BASELINE = run(["bash", "tests/affected.sh"], ROOT)[1]

# Build ONE installed baseline template repo and copy it cleanly for each fixture
BASE = TMP / "base"
BASE.mkdir(parents=True)
run(["git", "init", "-q"], BASE)
run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], BASE)
run(["bash", str(ROOT / "install.sh"), "--no-plugin", str(BASE)], BASE)

(BASE / "src/billing").mkdir(parents=True, exist_ok=True)
(BASE / "install.sh").write_text("#!/usr/bin/env bash\n", encoding="utf-8")
(BASE / "src/app.py").write_text("APP = 1\n", encoding="utf-8")
(BASE / "src/other.py").write_text("OTHER = 1\n", encoding="utf-8")
(BASE / "src/billing/ledger.py").write_text("LEDGER = 1\n", encoding="utf-8")
(BASE / ".github/workflows").mkdir(parents=True, exist_ok=True)
(BASE / ".github/workflows/ci.yml").write_text("name: ci\n", encoding="utf-8")
(BASE / "docs/cascade/laws").mkdir(parents=True, exist_ok=True)
(BASE / "docs/cascade/laws/d1.md").write_text("# D1\n", encoding="utf-8")
(BASE / "docs/cascade/plans").mkdir(parents=True, exist_ok=True)
(BASE / "docs/cascade/plans/06-s-iso.md").write_text(
    "# Plan\n\n## In scope this execute\n\n- `src/app.py` — isolated product change\n",
    encoding="utf-8",
)
enf = BASE / "tests/enforcement.sh"
enf.write_text(MINI_ENF, encoding="utf-8")
enf.chmod(0o755)
for rname in ("tests/reg_sel.sh", "tests/reg_exc.sh", "tests/repro_miss.sh"):
    p = BASE / rname
    p.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
    p.chmod(0o755)
(BASE / "docs/cascade/regress.md").write_text(
    "# Regress\n\nREGRESS: bash tests/reg_sel.sh\nREGRESS: bash tests/reg_exc.sh\n",
    encoding="utf-8",
)
BASE_DEPS = {
    "version": 1,
    "header_deps": [],
    "helpers": {},
    "install_payload": ["install.sh"],
    "shared_groups": [],
    "enforcement": {
        "T801": {"complete": True, "deps": ["src/other.py"]},
        "T802": {"complete": True, "deps": ["tests/loop.sh", "tests/select.sh", "tests/mutants.sh", "install.sh", ".github/workflows/ci.yml"]},
        "T803": {"complete": True, "deps": ["src/app.py"]},
    },
    "regress": {
        "bash tests/reg_sel.sh": {"complete": True, "entry": "tests/reg_sel.sh", "deps": ["src/app.py"]},
        "bash tests/reg_exc.sh": {"complete": True, "entry": "tests/reg_exc.sh", "deps": ["src/other.py"]},
    },
}
(BASE / "tests/lib/select_deps.json").write_text(json.dumps(BASE_DEPS, indent=2) + "\n", encoding="utf-8")
(BASE / "docs/cascade/hop-state.md").write_text(
    "# Hop state\n\nCURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n",
    encoding="utf-8",
)
run(["git", "add", "-A"], BASE)
run(["git", "commit", "-qm", "init"], BASE, env={"CASCADE_HUMAN": "1"})
INIT_SHA = run(["git", "rev-parse", "HEAD"], BASE)[1].strip()
CUR_VER = run(["bash", "tests/shadow.sh", "selector-version", "--root", str(BASE)], BASE)[1].strip()

# Seed committed real failing evidence for isolated-product, shared-infra, and tests-only at CUR_VER
write_evidence(BASE, [
    make_obs("obs-iso1", "isolated-product", CUR_VER, INIT_SHA),
    make_obs("obs-shr1", "shared-infra", CUR_VER, INIT_SHA),
    make_obs("obs-tst1", "tests-only", CUR_VER, INIT_SHA),
])
(BASE / "docs/cascade/hop-state.md").write_text(
    "# Hop state\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n",
    encoding="utf-8",
)
run(["git", "add", "docs/cascade/shadow-evidence.jsonl", "docs/cascade/hop-state.md"], BASE)
run(["git", "commit", "-qm", "open s-iso"], BASE, env={"CASCADE_HUMAN": "1"})


def clone_base(name: str) -> Path:
    dst = TMP / name
    shutil.copytree(BASE, dst)
    return dst


# =============================================================================
# AC1: Isolated change -> targeted + T153 payload; --full / BDD_FORCE_FULL=1;
#      no narrowing via --base, CASCADE_HOPSTATE, env vars, or unknown flags
# =============================================================================
r1 = clone_base("ac1_iso")
(r1 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
d1 = esc_json(r1)
if d1["decision"] != "targeted" or d1["reasons"] != [] or d1["category"] != "isolated-product":
    sys.exit(f"FAIL AC1 expected targeted with empty reasons, got {d1}")
# C8: T153-ready payload fields from the same evaluation
for req_k in ("version", "commit", "worktree_fp", "slice_base", "hop_base", "selected_ids",
              "excluded_ids", "unknown_ids", "selection_digest", "evidence_digest"):
    if req_k not in d1 or d1[req_k] in (None, ""):
        sys.exit(f"FAIL AC1 C8 missing T153 payload field {req_k}: {d1}")
if "T803" not in d1["selected_ids"]["enforcement"] or "T801" not in d1["excluded_ids"]["enforcement"]:
    sys.exit(f"FAIL AC1 C8 wrong selected/excluded IDs: {d1}")
t1 = esc_text(r1)
if "ESCALATE  decision=targeted" not in t1 or "reasons=none" not in t1:
    sys.exit(f"FAIL AC1 unexpected text output:\n{t1}")

# Explicit --full and BDD_FORCE_FULL=1 always force full
d1_flag = esc_json(r1, ["--full"])
if d1_flag["decision"] != "full" or "forced-full" not in d1_flag["reasons"]:
    sys.exit(f"FAIL AC1 --full did not force full: {d1_flag}")
d1_env = esc_json(r1, env={"BDD_FORCE_FULL": "1"})
if d1_env["decision"] != "full" or "forced-full" not in d1_env["reasons"]:
    sys.exit(f"FAIL AC1 BDD_FORCE_FULL=1 did not force full: {d1_env}")

# C2: --base HEAD MUST NOT hide an earlier committed tests/lib/ edit in the slice!
r1_base = clone_base("ac1_base_narrow")
(r1_base / "tests/lib/cascade.sh").write_text((r1_base / "tests/lib/cascade.sh").read_text(encoding="utf-8") + "\n# shared\n", encoding="utf-8")
run(["git", "add", "tests/lib/cascade.sh"], r1_base)
run(["git", "commit", "-qm", "shared edit inside slice"], r1_base)
(r1_base / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
d1_b = esc_json(r1_base, ["--base", "HEAD"])
if d1_b["decision"] != "full" or "shared-enforcement-changed" not in d1_b["reasons"]:
    sys.exit(f"FAIL AC1 C2 --base HEAD hid earlier shared edit: {d1_b}")

# C2: CASCADE_HOPSTATE cannot narrow a full decision to targeted!
fake_hop = TMP / "fake-hop.md"
fake_hop.write_text("# Fake\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
d1_hop = esc_json(r1_base, env={"CASCADE_HOPSTATE": str(fake_hop), "CASCADE_ENVELOPE": str(fake_hop)})
if d1_hop["decision"] != "full" or "shared-enforcement-changed" not in d1_hop["reasons"]:
    sys.exit(f"FAIL AC1 C2 CASCADE_HOPSTATE narrowed decision: {d1_hop}")

# Narrowing env vars cannot turn full into targeted; unknown flag exits exactly 64 without printing targeted (C10)
r1_full = clone_base("ac1_no_narrow")
(r1_full / "tests/loop.sh").write_text((r1_full / "tests/loop.sh").read_text(encoding="utf-8") + "\n# edit\n", encoding="utf-8")
d1_narrow = esc_json(r1_full, env={"BDD_TARGETED": "1", "BDD_SKIP_ESCALATE": "1", "BDD_FORCE_TARGETED": "1", "BDD_SHADOW": "off"})
if d1_narrow["decision"] != "full" or "shared-enforcement-changed" not in d1_narrow["reasons"]:
    sys.exit(f"FAIL AC1 narrowing env vars weakened decision: {d1_narrow}")
rc_unk, out_unk, err_unk = run(["bash", "tests/val_escalate.sh", "--root", str(r1_full), "--targeted"], r1_full, ok=False)
if rc_unk != 64 or "targeted" in out_unk:
    sys.exit(f"FAIL AC1 C10 unknown flag must exit 64 without printing targeted (rc={rc_unk}):\n{out_unk}\n{err_unk}")
print("PASS  AC1  targeted + T153 payload, --full/BDD_FORCE_FULL=1, C2 --base/CASCADE_HOPSTATE & exit-64 flag guard")

# =============================================================================
# AC2: All 7 mandatory conditions + send-back slice_base, C3/C4/C6/C7 hardening
# =============================================================================
# Cond 1: shared-enforcement-changed (tests/loop.sh -> ONLY cond 1; plus C7 tests/mutants.sh & C5 send-back)
f_c1 = clone_base("c1_shared")
(f_c1 / "tests/loop.sh").write_text((f_c1 / "tests/loop.sh").read_text(encoding="utf-8") + "\n# c1\n", encoding="utf-8")
dc1 = esc_json(f_c1)
if dc1["decision"] != "full" or dc1["reasons"] != ["shared-enforcement-changed"]:
    sys.exit(f"FAIL AC2 cond1 expected only shared-enforcement-changed, got {dc1}")

f_c1_mut = clone_base("c1_mutants")
(f_c1_mut / "tests/mutants.sh").write_text((f_c1_mut / "tests/mutants.sh").read_text(encoding="utf-8") + "\n# mut\n", encoding="utf-8")
dc1_mut = esc_json(f_c1_mut)
if dc1_mut["decision"] != "full" or "shared-enforcement-changed" not in dc1_mut["reasons"]:
    sys.exit(f"FAIL AC2 C7 tests/mutants.sh edit did not trigger shared-enforcement-changed: {dc1_mut}")

# C5: Autopilot send-back (EXECUTE -> GENERATE -> EXECUTE) must still see earlier shared edit via slice_base!
f_sb = clone_base("c1_sendback")
(f_sb / "tests/loop.sh").write_text((f_sb / "tests/loop.sh").read_text(encoding="utf-8") + "\n# pre-sb\n", encoding="utf-8")
run(["git", "add", "tests/loop.sh"], f_sb)
run(["git", "commit", "-qm", "shared edit before send-back"], f_sb)
(f_sb / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: GENERATE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], f_sb)
run(["git", "commit", "-qm", "send-back to GENERATE"], f_sb, env={"CASCADE_HUMAN": "1"})
(f_sb / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], f_sb)
run(["git", "commit", "-qm", "reopen EXECUTE after send-back"], f_sb, env={"CASCADE_HUMAN": "1"})
(f_sb / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
d_sb = esc_json(f_sb)
if d_sb["decision"] != "full" or "shared-enforcement-changed" not in d_sb["reasons"]:
    sys.exit(f"FAIL AC2 C5 send-back hid earlier tests/loop.sh edit: {d_sb}")

# Cond 2: selector-changed (tests/select.sh -> ONLY cond 2)
f_c2 = clone_base("c2_selector")
(f_c2 / "tests/select.sh").write_text((f_c2 / "tests/select.sh").read_text(encoding="utf-8") + "\n# c2\n", encoding="utf-8")
dc2 = esc_json(f_c2)
if dc2["decision"] != "full" or dc2["reasons"] != ["selector-changed"]:
    sys.exit(f"FAIL AC2 cond2 expected only selector-changed, got {dc2}")

# Cond 3: unproven-scope (a: incomplete record -> ONLY cond 3, b: unmapped, c: NONE hop, d: shallow clone)
f_c3 = clone_base("c3_incomplete")
deps_inc = json.loads((f_c3 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
deps_inc["enforcement"]["T802"]["complete"] = False
(f_c3 / "tests/lib/select_deps.json").write_text(json.dumps(deps_inc) + "\n", encoding="utf-8")
c3_ver = run(["bash", "tests/shadow.sh", "selector-version", "--root", str(f_c3)], f_c3)[1].strip()
write_evidence(f_c3, [
    make_obs("obs-iso1", "isolated-product", CUR_VER, INIT_SHA),
    make_obs("obs-shr1", "shared-infra", CUR_VER, INIT_SHA),
    make_obs("obs-tst1", "tests-only", CUR_VER, INIT_SHA),
    make_obs("obs-c3", "isolated-product", c3_ver, INIT_SHA),
])
run(["git", "add", "tests/lib/select_deps.json", "docs/cascade/shadow-evidence.jsonl"], f_c3)
run(["git", "commit", "-qm", "incomplete rec"], f_c3, env={"CASCADE_HUMAN": "1"})
(f_c3 / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-c3\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], f_c3)
run(["git", "commit", "-qm", "open s-c3"], f_c3, env={"CASCADE_HUMAN": "1"})
(f_c3 / "src/app.py").write_text("APP = 3\n", encoding="utf-8")
dc3 = esc_json(f_c3)
if dc3["decision"] != "full" or dc3["reasons"] != ["unproven-scope"]:
    sys.exit(f"FAIL AC2 cond3a expected only unproven-scope, got {dc3}")

f_c3b = clone_base("c3_unmapped")
(f_c3b / "src/unmapped.py").write_text("U = 1\n", encoding="utf-8")
if "unproven-scope" not in esc_json(f_c3b)["reasons"]:
    sys.exit("FAIL AC2 cond3b unmapped file did not trigger unproven-scope")

f_c3c = clone_base("c3_none")
(f_c3c / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], f_c3c)
run(["git", "commit", "-qm", "close hop"], f_c3c, env={"CASCADE_HUMAN": "1"})
if "unproven-scope" not in esc_json(f_c3c)["reasons"]:
    sys.exit("FAIL AC2 cond3c NONE hop did not trigger unproven-scope")

f_c3d = TMP / "c3_shallow"
run(["git", "clone", "--depth", "1", f"file://{BASE}", str(f_c3d)], TMP)
if "unproven-scope" not in esc_json(f_c3d)["reasons"]:
    sys.exit("FAIL AC2 cond3d shallow clone did not trigger unproven-scope")

# Cond 4: law-ci-install-changed (install.sh -> ONLY cond 4; plus .github/, laws/, C7 regress.md)
f_c4 = clone_base("c4_install")
(f_c4 / "install.sh").write_text((f_c4 / "install.sh").read_text(encoding="utf-8") + "\n# c4\n", encoding="utf-8")
dc4 = esc_json(f_c4)
if dc4["decision"] != "full" or dc4["reasons"] != ["law-ci-install-changed"]:
    sys.exit(f"FAIL AC2 cond4 expected only law-ci-install-changed, got {dc4}")

f_c4b = clone_base("c4_ci")
(f_c4b / ".github/workflows/ci.yml").write_text("name: ci-changed\n", encoding="utf-8")
if "law-ci-install-changed" not in esc_json(f_c4b)["reasons"]:
    sys.exit("FAIL AC2 cond4b .github edit did not trigger law-ci-install-changed")

f_c4c = clone_base("c4_law")
(f_c4c / "docs/cascade/laws/d1.md").write_text("# D1 edited\n", encoding="utf-8")
if "law-ci-install-changed" not in esc_json(f_c4c)["reasons"]:
    sys.exit("FAIL AC2 cond4c laws/ edit did not trigger law-ci-install-changed")

f_c4d = clone_base("c4_regress")
(f_c4d / "docs/cascade/regress.md").write_text("# Regress\n\nREGRESS: bash tests/reg_sel.sh\n", encoding="utf-8")
if "law-ci-install-changed" not in esc_json(f_c4d)["reasons"]:
    sys.exit("FAIL AC2 C7 regress.md edit/deletion did not trigger law-ci-install-changed")

# Cond 5: category-open-miss (committed -> ONLY cond 5; C4 unpromoted local miss; C4 resolution lifecycle)
MISS_ID = "miss-deadbeef0001"
MISS_OBJ = {"miss_id": MISS_ID, "kind": "enforcement", "id": "T801", "reason_type": "none", "source": "tests/enforcement.sh:1", "dur_ms": 10}
f_c5 = clone_base("c5_open_miss")
miss_obs = make_obs("obs-miss1", "isolated-product", CUR_VER, INIT_SHA, misses=[MISS_OBJ])
write_evidence(f_c5, [
    make_obs("obs-iso1", "isolated-product", CUR_VER, INIT_SHA),
    make_obs("obs-shr1", "shared-infra", CUR_VER, INIT_SHA),
    make_obs("obs-tst1", "tests-only", CUR_VER, INIT_SHA),
    miss_obs,
], commit_msg="commit open miss")
(f_c5 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
dc5 = esc_json(f_c5)
if dc5["decision"] != "full" or dc5["reasons"] != ["category-open-miss"]:
    sys.exit(f"FAIL AC2 cond5 expected only category-open-miss, got {dc5}")

# C4: Uncommitted resolution must NOT clear category-open-miss; committed human resolution DOES clear it; recurrence reopens!
f_c5_res = clone_base("c5_res_lifecycle")
shutil.rmtree(f_c5_res)
shutil.copytree(f_c5, f_c5_res)
res_p = f_c5_res / "docs/cascade/shadow-resolutions.md"
res_p.write_text(f"# Resolutions\n\n<EDIT>\nMISS_RESOLVED: miss={MISS_ID} cause=added dep test=tests/repro_miss.sh\n</EDIT>\n", encoding="utf-8")
if "category-open-miss" not in esc_json(f_c5_res)["reasons"]:
    sys.exit("FAIL AC2 C4 uncommitted resolution cleared category-open-miss!")
run(["git", "add", "docs/cascade/shadow-resolutions.md"], f_c5_res)
run(["git", "commit", "-qm", "human resolve miss"], f_c5_res, env={"CASCADE_HUMAN": "1"})
res_sha = run(["git", "rev-parse", "HEAD"], f_c5_res)[1].strip()
d_res_ok = esc_json(f_c5_res)
if d_res_ok["decision"] != "targeted":
    sys.exit(f"FAIL AC2 C4 committed human resolution did not clear category-open-miss: {d_res_ok}")
# Recurrence at res_sha (in unpromoted local observations.jsonl!) reopens category-open-miss!
(f_c5_res / ".cascade/shadow").mkdir(parents=True, exist_ok=True)
reopen_obs = make_obs("obs-miss-reopen", "isolated-product", CUR_VER, res_sha, misses=[MISS_OBJ])
(f_c5_res / ".cascade/shadow/observations.jsonl").write_text(json.dumps(reopen_obs, sort_keys=True) + "\n", encoding="utf-8")
if "category-open-miss" not in esc_json(f_c5_res)["reasons"]:
    sys.exit("FAIL AC2 C4 post-resolution recurrence / unpromoted miss did not reopen category-open-miss!")

# C4: Unpromoted local miss alone (clean committed evidence) must also trigger category-open-miss
f_c5_unp = clone_base("c5_unpromoted")
(f_c5_unp / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_c5_unp / ".cascade/shadow").mkdir(parents=True, exist_ok=True)
(f_c5_unp / ".cascade/shadow/observations.jsonl").write_text(json.dumps(miss_obs, sort_keys=True) + "\n", encoding="utf-8")
if "category-open-miss" not in esc_json(f_c5_unp)["reasons"]:
    sys.exit("FAIL AC2 C4 unpromoted local miss did not trigger category-open-miss!")

# Cond 6: evidence-stale-or-absent (C3: committed HEAD-only, stale, absent, seeded-only, green-only, forged uncommitted)
f_c6 = clone_base("c6_stale")
# Rewrite committed evidence on a fresh clean commit (with CASCADE_HUMAN=1? Note pre-commit checks append-only before CASCADE_HUMAN, so replace via clean branch or commit without prior file)
# Build a fresh commit where shadow-evidence.jsonl only has a stale selector_version:
run(["git", "rm", "-q", "docs/cascade/shadow-evidence.jsonl"], f_c6)
# Use a repo without prior committed evidence for clean stale/absent/green/seeded/forged checks!
def make_clean_ev_repo(name: str, rows: list[dict] | None, commit_ev: bool = True) -> Path:
    r = TMP / name
    shutil.copytree(BASE, r)
    # Rewind to INIT_SHA (before BASE committed shadow-evidence.jsonl) and open s-iso cleanly
    run(["git", "reset", "--hard", INIT_SHA], r)
    if rows is not None:
        write_evidence(r, rows)
    (r / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
    to_add = ["docs/cascade/hop-state.md"] + (["docs/cascade/shadow-evidence.jsonl"] if (rows is not None and commit_ev) else [])
    run(["git", "add"] + to_add, r)
    run(["git", "commit", "-qm", f"open {name}"], r, env={"CASCADE_HUMAN": "1"})
    (r / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
    return r

shutil.rmtree(f_c6)
f_c6 = make_clean_ev_repo("c6_stale", [make_obs("obs-old", "isolated-product", "0000000000000000", INIT_SHA)])
dc6 = esc_json(f_c6)
if dc6["decision"] != "full" or dc6["reasons"] != ["evidence-stale-or-absent"]:
    sys.exit(f"FAIL AC2 cond6a expected only evidence-stale-or-absent, got {dc6}")

f_c6b = make_clean_ev_repo("c6_absent", None)
if "evidence-stale-or-absent" not in esc_json(f_c6b)["reasons"]:
    sys.exit("FAIL AC2 cond6b absent evidence did not trigger evidence-stale-or-absent")

f_c6c = make_clean_ev_repo("c6_seeded", [make_obs("obs-seed", "isolated-product", CUR_VER, INIT_SHA, source="seeded")])
if "evidence-stale-or-absent" not in esc_json(f_c6c)["reasons"]:
    sys.exit("FAIL AC2 cond6c seeded-only evidence did not trigger evidence-stale-or-absent")

f_c6d = make_clean_ev_repo("c6_green", [make_obs("obs-grn", "isolated-product", CUR_VER, INIT_SHA, green=True)])
if "evidence-stale-or-absent" not in esc_json(f_c6d)["reasons"]:
    sys.exit("FAIL AC2 C3 green-only evidence falsely satisfied evidence-stale-or-absent!")

# C3: Forged uncommitted real failing row in working tree MUST NOT clear evidence-stale-or-absent!
f_c6e = make_clean_ev_repo("c6_uncommitted_forge", [make_obs("obs-forged", "isolated-product", CUR_VER, INIT_SHA)], commit_ev=False)
if "evidence-stale-or-absent" not in esc_json(f_c6e)["reasons"]:
    sys.exit("FAIL AC2 C3 forged uncommitted evidence row cleared evidence-stale-or-absent!")

# Cond 7: out-of-scope-failure (C6: --failures-json, empty failure_paths, uncommitted plan edit ignored, standalone run, live log)
f_c7 = clone_base("c7_oos")
(f_c7 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
oos_json = TMP / "oos.json"
oos_json.write_text(json.dumps([{"id": "T803", "kind": "enforcement", "failure_paths": ["src/billing/ledger.py"]}]), encoding="utf-8")
dc7 = esc_json(f_c7, ["--failures-json", str(oos_json)])
if dc7["decision"] != "full" or dc7["reasons"] != ["out-of-scope-failure"]:
    sys.exit(f"FAIL AC2 cond7a expected only out-of-scope-failure, got {dc7}")

# C6: Empty failure_paths (unattributable failure) MUST fail closed!
empty_fp_json = TMP / "empty_fp.json"
empty_fp_json.write_text(json.dumps([{"id": "T803", "kind": "enforcement", "failure_paths": []}]), encoding="utf-8")
if "out-of-scope-failure" not in esc_json(f_c7, ["--failures-json", str(empty_fp_json)])["reasons"]:
    sys.exit("FAIL AC2 C6 unattributed failure (empty failure_paths) failed open!")

# C6: Editing the working-tree plan during EXECUTE to add src/billing/ledger.py MUST NOT suppress out-of-scope-failure!
(f_c7 / "docs/cascade/plans/06-s-iso.md").write_text(
    "# Plan\n\n## In scope this execute\n\n- `src/app.py`\n- `src/billing/ledger.py`\n",
    encoding="utf-8",
)
if "out-of-scope-failure" not in esc_json(f_c7, ["--failures-json", str(oos_json)])["reasons"]:
    sys.exit("FAIL AC2 C6 uncommitted plan edit suppressed out-of-scope-failure!")
# Restore plan on f_c7 for AC5 red twin
run(["git", "checkout", "--", "docs/cascade/plans/06-s-iso.md"], f_c7)

in_scope_json = TMP / "inscope.json"
in_scope_json.write_text(json.dumps([{"id": "T803", "kind": "enforcement", "failure_paths": ["src/app.py"]}]), encoding="utf-8")
if esc_json(f_c7, ["--failures-json", str(in_scope_json)])["decision"] != "targeted":
    sys.exit("FAIL AC2 cond7 in-scope failure falsely escalated")

# C6: Standalone failing enforcement.sh (no loop log) -> fail closed as out-of-scope-failure!
f_c7_sa = clone_base("c7_standalone")
(f_c7_sa / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/enforcement.sh"], f_c7_sa, env={"T803_OK": "0"}, ok=False)
if "out-of-scope-failure" not in esc_json(f_c7_sa)["reasons"]:
    sys.exit("FAIL AC2 C6 standalone failing enforcement.sh without loop log failed open!")

# Live loop failure citing src/billing/ledger.py:12 -> out-of-scope-failure
f_c7b = clone_base("c7_live")
(f_c7b / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_c7b / "docs/cascade/goal.md").write_text("# Goal\n\nGOAL_STAGE: 06\nGOAL_SLICE: s-iso\n\nVALIDATOR: bash tests/enforcement.sh\n", encoding="utf-8")
run(["bash", "tests/loop.sh"], f_c7b, env={"T803_OK": "0", "T803_OOS_LOG": "1", "BDD_SHADOW": "off"}, ok=False, needle="LOOP 0/1")
if "out-of-scope-failure" not in esc_json(f_c7b)["reasons"]:
    sys.exit("FAIL AC2 cond7b live telemetry+log failure did not trigger out-of-scope-failure")
print("PASS  AC2  all 7 conditions + C3 HEAD-only/green, C4 unpromoted/lifecycle, C5 send-back, C6 fail-closed, C7 gate/regress")

# =============================================================================
# AC3: Multiple simultaneous conditions all named (zero short-circuiting)
# =============================================================================
f_m1 = clone_base("ac3_multi1")
write_evidence(f_m1, [
    make_obs("obs-iso1", "isolated-product", CUR_VER, INIT_SHA),
    make_obs("obs-shr1", "shared-infra", CUR_VER, INIT_SHA),
    make_obs("obs-tst1", "tests-only", CUR_VER, INIT_SHA),
    make_obs("obs-mm", "shared-infra", CUR_VER, INIT_SHA, misses=[{
        "miss_id": "miss-deadbeef0002", "kind": "enforcement", "id": "T801",
        "reason_type": "none", "source": "tests/enforcement.sh:1", "dur_ms": 10,
    }]),
], commit_msg="commit shared-infra miss")
(f_m1 / "install.sh").write_text((f_m1 / "install.sh").read_text(encoding="utf-8") + "\n# m1\n", encoding="utf-8")
oos_m1 = TMP / "oos_m1.json"
oos_m1.write_text(json.dumps([{"id": "T802", "kind": "enforcement", "failure_paths": ["src/billing/ledger.py"]}]), encoding="utf-8")
dm1 = esc_json(f_m1, ["--failures-json", str(oos_m1)])
tm1 = esc_text(f_m1, ["--failures-json", str(oos_m1)])
for want in ("law-ci-install-changed", "category-open-miss", "out-of-scope-failure"):
    if want not in dm1["reasons"] or f"REASON  {want}" not in tm1:
        sys.exit(f"FAIL AC3 missing simultaneous condition {want}: json={dm1}\ntext={tm1}")

f_m2 = clone_base("ac3_multi2")
(f_m2 / "tests/lib/test_select.py").write_text((f_m2 / "tests/lib/test_select.py").read_text(encoding="utf-8") + "\n# m2\n", encoding="utf-8")
dm2 = esc_json(f_m2)
for want in ("shared-enforcement-changed", "selector-changed"):
    if want not in dm2["reasons"]:
        sys.exit(f"FAIL AC3 test_select.py edit missing {want}: {dm2}")
print("PASS  AC3  multi-condition fixtures report all simultaneous reasons without short-circuiting")

# =============================================================================
# AC4: Corrupt evidence (HEAD + worktree), timeout (select + shadow), crash
#      (RuntimeError + SystemExit + combined condition), bad failures-json,
#      C10 full-tree zero-write & affected.sh baseline parity
# =============================================================================
# (a) Corrupt working-tree shadow-evidence.jsonl (even when HEAD is valid!) -> corrupt-evidence
f_cor = clone_base("ac4_corrupt_wt")
(f_cor / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_cor / "docs/cascade/shadow-evidence.jsonl").write_text("{corrupt json line\n", encoding="utf-8")
d_cor = esc_json(f_cor)
if d_cor["decision"] != "full" or "corrupt-evidence" not in d_cor["reasons"] or "evidence-stale-or-absent" not in d_cor["reasons"]:
    sys.exit(f"FAIL AC4a corrupt evidence did not return full with corrupt-evidence: {d_cor}")

# (b1) Selector timeout within deadline
f_to = clone_base("ac4_timeout_sel")
(f_to / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_to / "tests/lib/test_select.py").write_text("import time; time.sleep(5)\n", encoding="utf-8")
t0 = time.monotonic()
d_to = esc_json(f_to, ["--timeout", "0.25"])
dt_sel = time.monotonic() - t0
if d_to["decision"] != "full" or "selector-timeout" not in d_to["reasons"] or "unproven-scope" not in d_to["reasons"] or dt_sel > 3.0:
    sys.exit(f"FAIL AC4b1 selector timeout failed (dt={dt_sel:.2f}s): {d_to}")

# (b2) C9: Slow shadow_val.py exceeding whole-evaluation deadline -> returns full within deadline!
f_to2 = clone_base("ac4_timeout_sh")
(f_to2 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_to2 / "tests/lib/shadow_val.py").write_text("import time; time.sleep(5)\n", encoding="utf-8")
t0 = time.monotonic()
d_to2 = esc_json(f_to2, ["--timeout", "0.35"])
dt_sh = time.monotonic() - t0
if d_to2["decision"] != "full" or dt_sh > 3.0:
    sys.exit(f"FAIL AC4b2 shadow_val.py hang not bounded by deadline (dt={dt_sh:.2f}s): {d_to2}")

# (c1) Crash (RuntimeError) combined with law-ci-install-changed -> BOTH internal-error AND law-ci-install-changed! (C9)
f_cr = clone_base("ac4_crash_combined")
(f_cr / "install.sh").write_text((f_cr / "install.sh").read_text(encoding="utf-8") + "\n# cr\n", encoding="utf-8")
(f_cr / "tests/lib/shadow_val.py").write_text("raise RuntimeError('shadow crashed')\n", encoding="utf-8")
d_cr = esc_json(f_cr)
if d_cr["decision"] != "full" or "internal-error" not in d_cr["reasons"] or "law-ci-install-changed" not in d_cr["reasons"]:
    sys.exit(f"FAIL AC4c1 crash discarded earlier condition or missed internal-error: {d_cr}")

# (c2) C9: SystemExit inside shadow_val.py -> full + internal-error
f_se = clone_base("ac4_sysexit")
(f_se / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_se / "tests/lib/shadow_val.py").write_text("import sys; sys.exit(1)\n", encoding="utf-8")
d_se = esc_json(f_se)
if d_se["decision"] != "full" or "internal-error" not in d_se["reasons"]:
    sys.exit(f"FAIL AC4c2 SystemExit inside shadow_val.py did not return full + internal-error: {d_se}")

# (c3) C9: Malformed --failures-json -> full + out-of-scope-failure + internal-error
bad_fj = TMP / "bad_failures.json"
bad_fj.write_text("{not json", encoding="utf-8")
d_bf = esc_json(r1, ["--failures-json", str(bad_fj)])
if d_bf["decision"] != "full" or "out-of-scope-failure" not in d_bf["reasons"] or "internal-error" not in d_bf["reasons"]:
    sys.exit(f"FAIL AC4c3 malformed --failures-json failed: {d_bf}")

# (d) C10: True zero-write proof across ALL files including .cascade/; advisory loop; affected.sh vs pre-run baseline
h_before = tree_digest(r1)
esc_json(r1)
if tree_digest(r1) != h_before:
    sys.exit("FAIL AC4d C10 val_escalate.sh wrote/changed files (including .cascade/)")
(r1 / "docs/cascade/goal.md").write_text("# Goal\n\nGOAL_STAGE: 06\nGOAL_SLICE: s-iso\n\nVALIDATOR: bash tests/enforcement.sh\n", encoding="utf-8")
run(["bash", "tests/loop.sh"], r1, env={"T801_OK": "0", "BDD_SHADOW": "off"}, ok=False, needle="FAIL  T801")
# Run val_escalate.sh on ROOT then compare tests/affected.sh against AFF_BASELINE captured before any call!
esc_text(ROOT)
aff_after = run(["bash", "tests/affected.sh"], ROOT)[1]
if aff_after != AFF_BASELINE:
    sys.exit("FAIL AC4d C10 tests/affected.sh changed after running val_escalate.sh")
print("PASS  AC4  corrupt evidence, deadlines, crash+SystemExit+combined, bad failures-json, zero-write & affected.sh parity")

# =============================================================================
# AC5: 7/7 Red twins — deleting any single condition flips its fixture from full to targeted
# =============================================================================
TWINS = [
    ("shared-enforcement-changed", "_check_shared_enforcement", f_c1, []),
    ("selector-changed", "_check_selector_changed", f_c2, []),
    ("unproven-scope", "_check_unproven_scope", f_c3, []),
    ("law-ci-install-changed", "_check_law_ci_install", f_c4, []),
    ("category-open-miss", "_check_category_open_miss", f_c5, []),
    ("evidence-stale-or-absent", "_check_evidence_current", f_c6, []),
    ("out-of-scope-failure", "_check_out_of_scope_failure", f_c7, ["--failures-json", str(oos_json)]),
]
orig_src = (ROOT / "tests/lib/val_escalate.py").read_text(encoding="utf-8")
twins_dir = TMP / "twins"
twins_dir.mkdir(parents=True, exist_ok=True)
for cond, fn_name, fix_repo, extra in TWINS:
    pat = re.compile(rf"^([ \t]*)add\({re.escape(fn_name)}\(.*\)\)[ \t]*$", re.M)
    if not pat.search(orig_src):
        sys.exit(f"FAIL AC5 red twin could not locate add({fn_name}(...)) in tests/lib/val_escalate.py")
    mutated = pat.sub(r"\1pass", orig_src, count=1)
    twin_py = twins_dir / f"twin_{cond}.py"
    twin_py.write_text(mutated, encoding="utf-8")
    _, out_t, _ = run([sys.executable, "-B", str(twin_py), "--root", str(fix_repo), "--json"] + extra, fix_repo)
    dt = json.loads(out_t)
    if dt["decision"] != "targeted":
        sys.exit(f"FAIL AC5 red twin deleting {cond} ({fn_name}) still returned {dt} (expected targeted)")
print("PASS  AC5  all 7/7 red twins verified: deleting any single condition flips its fixture from full to targeted")
PY
