#!/usr/bin/env bash
# T152 frozen oracle — automatic escalation to full validation (AC1-AC5).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

python3 -B - "$ROOT" "$TMP" <<'PY'
import json
import os
import re
import shutil
import subprocess
import sys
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


def make_obs(oid: str, category: str, sel_ver: str, commit: str, source: str = "real", misses=None) -> dict:
    ms = misses or []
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
        "hits": 1 if not ms else 0,
        "misses": ms,
        "green_run": False,
    }


def write_evidence(repo: Path, rows: list[dict]) -> None:
    p = repo / "docs/cascade/shadow-evidence.jsonl"
    p.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in rows), encoding="utf-8")


# Build ONE installed baseline template repo and copy it cleanly for each fixture (fast & deterministic)
BASE = TMP / "base"
BASE.mkdir(parents=True)
run(["git", "init", "-q"], BASE)
run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], BASE)
run(["bash", str(ROOT / "install.sh"), "--no-plugin", str(BASE)], BASE)

(BASE / "src/billing").mkdir(parents=True, exist_ok=True)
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
for rname in ("tests/reg_sel.sh", "tests/reg_exc.sh"):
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
        "T802": {"complete": True, "deps": ["tests/loop.sh", "tests/select.sh", "install.sh", ".github/workflows/ci.yml"]},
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

# Seed valid committed real evidence for isolated-product, shared-infra, and tests-only at CUR_VER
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
# AC1: Isolated change -> targeted; --full & BDD_FORCE_FULL=1 -> full; no narrowing
# =============================================================================
r1 = clone_base("ac1_iso")
(r1 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
d1 = esc_json(r1)
if d1["decision"] != "targeted" or d1["reasons"] != [] or d1["category"] != "isolated-product":
    sys.exit(f"FAIL AC1 expected targeted with empty reasons, got {d1}")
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

# Narrowing env vars cannot turn full into targeted; unknown narrowing flag exits 64 without printing targeted
r1_full = clone_base("ac1_no_narrow")
(r1_full / "tests/loop.sh").write_text((r1_full / "tests/loop.sh").read_text(encoding="utf-8") + "\n# edit\n", encoding="utf-8")
d1_narrow = esc_json(r1_full, env={"BDD_TARGETED": "1", "BDD_SKIP_ESCALATE": "1", "BDD_FORCE_TARGETED": "1", "BDD_SHADOW": "off"})
if d1_narrow["decision"] != "full" or "shared-enforcement-changed" not in d1_narrow["reasons"]:
    sys.exit(f"FAIL AC1 narrowing env vars weakened decision: {d1_narrow}")
rc_unk, out_unk, err_unk = run(["bash", "tests/val_escalate.sh", "--root", str(r1_full), "--targeted"], r1_full, ok=False)
if "targeted" in out_unk:
    sys.exit(f"FAIL AC1 unknown flag printed targeted:\n{out_unk}\n{err_unk}")
print("PASS  AC1  isolated change -> targeted, --full/BDD_FORCE_FULL=1 -> full, narrowing flags/env ineffective")

# =============================================================================
# AC2: Every one of the 7 mandatory conditions returns full and names itself
# =============================================================================
# Cond 1: shared-enforcement-changed (tests/loop.sh edited; mapped, evidence current -> ONLY cond 1)
f_c1 = clone_base("c1_shared")
(f_c1 / "tests/loop.sh").write_text((f_c1 / "tests/loop.sh").read_text(encoding="utf-8") + "\n# c1\n", encoding="utf-8")
dc1 = esc_json(f_c1)
if dc1["decision"] != "full" or dc1["reasons"] != ["shared-enforcement-changed"]:
    sys.exit(f"FAIL AC2 cond1 expected only shared-enforcement-changed, got {dc1}")

# Cond 2: selector-changed (tests/select.sh edited; mapped, evidence current -> ONLY cond 2)
f_c2 = clone_base("c2_selector")
(f_c2 / "tests/select.sh").write_text((f_c2 / "tests/select.sh").read_text(encoding="utf-8") + "\n# c2\n", encoding="utf-8")
dc2 = esc_json(f_c2)
if dc2["decision"] != "full" or dc2["reasons"] != ["selector-changed"]:
    sys.exit(f"FAIL AC2 cond2 expected only selector-changed, got {dc2}")

# Cond 3: unproven-scope (a: incomplete record, b: unmapped file, c: NONE hop, d: shallow clone)
f_c3 = clone_base("c3_incomplete")
(f_c3 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
deps_inc = json.loads((f_c3 / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
deps_inc["enforcement"]["T802"]["complete"] = False
(f_c3 / "tests/lib/select_deps.json").write_text(json.dumps(deps_inc) + "\n", encoding="utf-8")
# Re-sign committed evidence at new CUR_VER so ONLY unproven-scope triggers!
c3_ver = run(["bash", "tests/shadow.sh", "selector-version", "--root", str(f_c3)], f_c3)[1].strip()
write_evidence(f_c3, [make_obs("obs-c3", "isolated-product", c3_ver, INIT_SHA)])
run(["git", "add", "tests/lib/select_deps.json", "docs/cascade/shadow-evidence.jsonl"], f_c3)
run(["git", "commit", "-qm", "incomplete rec"], f_c3, env={"CASCADE_HUMAN": "1"})
# Move hop base forward so select_deps.json isn't in the hop diff
(f_c3 / "docs/cascade/hop-state.md").write_text(
    "# Hop state\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-c3\n",
    encoding="utf-8",
)
run(["git", "add", "docs/cascade/hop-state.md"], f_c3)
run(["git", "commit", "-qm", "open s-c3"], f_c3, env={"CASCADE_HUMAN": "1"})
(f_c3 / "src/app.py").write_text("APP = 3\n", encoding="utf-8")
dc3 = esc_json(f_c3)
if dc3["decision"] != "full" or dc3["reasons"] != ["unproven-scope"]:
    sys.exit(f"FAIL AC2 cond3a expected only unproven-scope, got {dc3}")

f_c3b = clone_base("c3_unmapped")
(f_c3b / "src/unmapped.py").write_text("U = 1\n", encoding="utf-8")
dc3b = esc_json(f_c3b)
if dc3b["decision"] != "full" or "unproven-scope" not in dc3b["reasons"]:
    sys.exit(f"FAIL AC2 cond3b unmapped file did not trigger unproven-scope: {dc3b}")

f_c3c = clone_base("c3_none")
(f_c3c / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], f_c3c)
run(["git", "commit", "-qm", "close hop"], f_c3c, env={"CASCADE_HUMAN": "1"})
dc3c = esc_json(f_c3c)
if dc3c["decision"] != "full" or "unproven-scope" not in dc3c["reasons"]:
    sys.exit(f"FAIL AC2 cond3c NONE hop did not trigger unproven-scope: {dc3c}")

f_c3d = TMP / "c3_shallow"
run(["git", "clone", "--depth", "1", f"file://{BASE}", str(f_c3d)], TMP)
dc3d = esc_json(f_c3d)
if dc3d["decision"] != "full" or "unproven-scope" not in dc3d["reasons"]:
    sys.exit(f"FAIL AC2 cond3d shallow clone did not trigger unproven-scope: {dc3d}")

# Cond 4: law-ci-install-changed (install.sh -> ONLY cond 4; plus laws/ and .github/)
f_c4 = clone_base("c4_install")
(f_c4 / "install.sh").write_text((f_c4 / "install.sh").read_text(encoding="utf-8") + "\n# c4\n", encoding="utf-8")
dc4 = esc_json(f_c4)
if dc4["decision"] != "full" or dc4["reasons"] != ["law-ci-install-changed"]:
    sys.exit(f"FAIL AC2 cond4 expected only law-ci-install-changed, got {dc4}")

f_c4b = clone_base("c4_ci")
(f_c4b / ".github/workflows/ci.yml").write_text("name: ci-changed\n", encoding="utf-8")
dc4b = esc_json(f_c4b)
if dc4b["decision"] != "full" or "law-ci-install-changed" not in dc4b["reasons"]:
    sys.exit(f"FAIL AC2 cond4b .github edit did not trigger law-ci-install-changed: {dc4b}")

f_c4c = clone_base("c4_law")
(f_c4c / "docs/cascade/laws/d1.md").write_text("# D1 edited\n", encoding="utf-8")
dc4c = esc_json(f_c4c)
if dc4c["decision"] != "full" or "law-ci-install-changed" not in dc4c["reasons"]:
    sys.exit(f"FAIL AC2 cond4c laws/ edit did not trigger law-ci-install-changed: {dc4c}")

# Cond 5: category-open-miss (committed evidence has open miss for isolated-product at CUR_VER -> ONLY cond 5)
f_c5 = clone_base("c5_open_miss")
write_evidence(f_c5, [make_obs(
    "obs-miss1", "isolated-product", CUR_VER, INIT_SHA,
    misses=[{"miss_id": "miss-deadbeef0001", "kind": "enforcement", "id": "T801", "reason_type": "none", "source": "tests/enforcement.sh:1", "dur_ms": 10}],
)])
(f_c5 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
dc5 = esc_json(f_c5)
if dc5["decision"] != "full" or dc5["reasons"] != ["category-open-miss"]:
    sys.exit(f"FAIL AC2 cond5 expected only category-open-miss, got {dc5}")

# Cond 6: evidence-stale-or-absent (a: stale selector_version -> ONLY cond 6, b: absent, c: seeded-only)
f_c6 = clone_base("c6_stale")
write_evidence(f_c6, [make_obs("obs-old", "isolated-product", "0000000000000000", INIT_SHA)])
(f_c6 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
dc6 = esc_json(f_c6)
if dc6["decision"] != "full" or dc6["reasons"] != ["evidence-stale-or-absent"]:
    sys.exit(f"FAIL AC2 cond6a expected only evidence-stale-or-absent, got {dc6}")

f_c6b = clone_base("c6_absent")
(f_c6b / "docs/cascade/shadow-evidence.jsonl").unlink()
(f_c6b / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
dc6b = esc_json(f_c6b)
if dc6b["decision"] != "full" or "evidence-stale-or-absent" not in dc6b["reasons"]:
    sys.exit(f"FAIL AC2 cond6b absent evidence did not trigger evidence-stale-or-absent: {dc6b}")

f_c6c = clone_base("c6_seeded_only")
write_evidence(f_c6c, [make_obs("obs-seed", "isolated-product", CUR_VER, INIT_SHA, source="seeded")])
(f_c6c / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
dc6c = esc_json(f_c6c)
if dc6c["decision"] != "full" or "evidence-stale-or-absent" not in dc6c["reasons"]:
    sys.exit(f"FAIL AC2 cond6c seeded-only evidence did not trigger evidence-stale-or-absent: {dc6c}")

# Cond 7: out-of-scope-failure (a: --failures-json out-of-scope -> ONLY cond 7; in-scope -> targeted; b: live telemetry + loop log)
f_c7 = clone_base("c7_oos")
(f_c7 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
oos_json = TMP / "oos.json"
oos_json.write_text(json.dumps([{"id": "T803", "kind": "enforcement", "failure_paths": ["src/billing/ledger.py"]}]), encoding="utf-8")
dc7 = esc_json(f_c7, ["--failures-json", str(oos_json)])
if dc7["decision"] != "full" or dc7["reasons"] != ["out-of-scope-failure"]:
    sys.exit(f"FAIL AC2 cond7a expected only out-of-scope-failure, got {dc7}")

in_scope_json = TMP / "inscope.json"
in_scope_json.write_text(json.dumps([{"id": "T803", "kind": "enforcement", "failure_paths": ["src/app.py"]}]), encoding="utf-8")
dc7_in = esc_json(f_c7, ["--failures-json", str(in_scope_json)])
if dc7_in["decision"] != "targeted":
    sys.exit(f"FAIL AC2 cond7 in-scope failure falsely escalated: {dc7_in}")

# Cond 7b: automatic live detection from telemetry.tsv + .cascade/loop/0.log
f_c7b = clone_base("c7_live")
(f_c7b / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_c7b / "docs/cascade/goal.md").write_text("# Goal\n\nGOAL_STAGE: 06\nGOAL_SLICE: s-iso\n\nVALIDATOR: bash tests/enforcement.sh\n", encoding="utf-8")
run(["bash", "tests/loop.sh"], f_c7b, env={"T803_OK": "0", "T803_OOS_LOG": "1", "BDD_SHADOW": "off"}, ok=False, needle="LOOP 0/1")
dc7b = esc_json(f_c7b)
if dc7b["decision"] != "full" or "out-of-scope-failure" not in dc7b["reasons"]:
    sys.exit(f"FAIL AC2 cond7b live telemetry+log failure did not trigger out-of-scope-failure: {dc7b}")
print("PASS  AC2  all 7 mandatory escalation conditions return full and name their exact condition")

# =============================================================================
# AC3: Multiple simultaneous conditions all named (zero short-circuiting)
# =============================================================================
f_m1 = clone_base("ac3_multi1")
write_evidence(f_m1, [make_obs(
    "obs-mm", "shared-infra", CUR_VER, INIT_SHA,
    misses=[{"miss_id": "miss-deadbeef0002", "kind": "enforcement", "id": "T801", "reason_type": "none", "source": "tests/enforcement.sh:1", "dur_ms": 10}],
)])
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
# AC4: Crash, timeout, corrupt evidence -> full; read-only & advisory-only
# =============================================================================
# (a) Corrupt evidence
f_cor = clone_base("ac4_corrupt")
(f_cor / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_cor / "docs/cascade/shadow-evidence.jsonl").write_text("{corrupt json line\n", encoding="utf-8")
d_cor = esc_json(f_cor)
if d_cor["decision"] != "full" or "corrupt-evidence" not in d_cor["reasons"] or "evidence-stale-or-absent" not in d_cor["reasons"]:
    sys.exit(f"FAIL AC4a corrupt evidence did not return full with corrupt-evidence: {d_cor}")

# (b) Selector timeout
f_to = clone_base("ac4_timeout")
(f_to / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_to / "tests/lib/test_select.py").write_text("import time; time.sleep(5)\n", encoding="utf-8")
d_to = esc_json(f_to, ["--timeout", "0.15"])
if d_to["decision"] != "full" or "selector-timeout" not in d_to["reasons"] or "unproven-scope" not in d_to["reasons"]:
    sys.exit(f"FAIL AC4b timeout did not return full with selector-timeout: {d_to}")

# (c) Crash inside shadow_val.py
f_cr = clone_base("ac4_crash")
(f_cr / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
(f_cr / "tests/lib/shadow_val.py").write_text("raise RuntimeError('shadow crashed')\n", encoding="utf-8")
d_cr = esc_json(f_cr)
if d_cr["decision"] != "full" or "internal-error" not in d_cr["reasons"]:
    sys.exit(f"FAIL AC4c crash did not return full with internal-error: {d_cr}")

# (d) Read-only (no files written), advisory-only (loop still runs excluded failing T801!), affected.sh unchanged
st_before = run(["git", "status", "--porcelain"], r1)[1]
esc_json(r1)
if run(["git", "status", "--porcelain"], r1)[1] != st_before:
    sys.exit("FAIL AC4d val_escalate.sh modified worktree")
(r1 / "docs/cascade/goal.md").write_text("# Goal\n\nGOAL_STAGE: 06\nGOAL_SLICE: s-iso\n\nVALIDATOR: bash tests/enforcement.sh\n", encoding="utf-8")
run(["bash", "tests/loop.sh"], r1, env={"T801_OK": "0", "BDD_SHADOW": "off"}, ok=False, needle="FAIL  T801")
aff1 = run(["bash", "tests/affected.sh"], ROOT)[1]
aff2 = run(["bash", "tests/affected.sh"], ROOT)[1]
if aff1 != aff2:
    sys.exit("FAIL AC4d tests/affected.sh output changed")
print("PASS  AC4  corrupt evidence, timeout, and crash return full; read-only, advisory-only, affected.sh intact")

# =============================================================================
# AC5: 7/7 Red twins — deleting any single condition causes its fixture to flip to targeted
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
