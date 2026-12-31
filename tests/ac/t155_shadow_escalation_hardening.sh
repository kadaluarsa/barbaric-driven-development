#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t155-shadow-escalation-hardening (AC1-AC6 + external red twins).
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


def esc_json(repo: Path, extra_args=None, env=None) -> dict:
    cmd = ["bash", "tests/val_escalate.sh", "--root", str(repo), "--json"] + (extra_args or [])
    _, out, _ = run(cmd, repo, env=env)
    return json.loads(out)


def shadow_report_json(repo: Path, extra_args=None) -> dict:
    cmd = ["bash", "tests/shadow.sh", "report", "--root", str(repo), "--json"] + (extra_args or [])
    _, out, _ = run(cmd, repo)
    return json.loads(out)


def copy_external_lib(name: str) -> Path:
    dst = TMP / name
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(ROOT / "tests/lib", dst)
    return dst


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
t_skip() {
  echo "SKIP  $1  $2"
  _enf_tel record "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$1" "skip" 0 enforcement "$_enf_parent"
  _enf_prev="$(_enf_ms)"
}
_enf_finish() {
  local _res="pass"; [[ "$fail" -ne 0 ]] && _res="fail"
  _enf_tel finish "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$_res" "$(_enf_diff "$_enf_t0" "$(_enf_ms)")" "$_enf_parent"
}
# ---- T801: excluded check
t T801 "${T801_OK:-1}" "excluded check"
# ---- T802: excluded check 2
if [[ "${T802_OK:-1}" -eq 0 ]]; then
  t T802 0 "excluded check 2"
else
  t T802 1 "excluded check 2"
fi
if [[ "${T802_ABORT_AFTER:-0}" -eq 1 ]]; then exit 1; fi
# ---- T803: selected app check
if [[ "${T803_SKIP:-0}" -eq 1 ]]; then
  t_skip T803 "skipped selected check"
else
  if [[ "${T803_OOS_LOG:-0}" -eq 1 ]]; then echo "AssertionError in src/billing/ledger.py:12"; fi
  t T803 "${T803_OK:-1}" "selected app check"
fi
if [[ "${T803_RETRY_PASS:-0}" -eq 1 ]]; then
  t T802 1 "later pass attempt on T802"
fi
if [[ "$fail" -ne 0 ]]; then _enf_finish; exit 1; fi
_enf_finish
'''


def make_obs(
    oid: str,
    category: str,
    sel_ver: str,
    commit: str,
    slice_name: str = "s-prev-01",
    source: str = "real",
    misses=None,
    green: bool = False,
    kinds=None,
    expected_kinds=None,
    excluded_count: int = 2,
    all_selected: bool = False,
    hits: int | None = None,
    unknown_failures: int = 0,
    failed_checks=None,
    valid: bool = True,
    quarantined=None,
) -> dict:
    ms = list(misses or [])
    qf = list(quarantined or [])
    ks = list(kinds) if kinds is not None else ["enforcement", "regress"]
    eks = list(expected_kinds) if expected_kinds is not None else ["enforcement", "regress"]
    h = hits if hits is not None else (0 if (green or ms or not valid) else 1)
    if failed_checks is None:
        fc = []
        if h > 0:
            fc.append({"kind": "enforcement", "id": "T803", "predicted_status": "selected", "reason_type": "direct", "dur_ms": 10})
        if unknown_failures > 0:
            fc.append({"kind": "enforcement", "id": "T803", "predicted_status": "unknown", "reason_type": "incomplete", "dur_ms": 10})
        for m in ms:
            fc.append({"kind": m["kind"], "id": m["id"], "predicted_status": "excluded", "reason_type": m.get("reason_type", "none"), "dur_ms": m.get("dur_ms", 10)})
    else:
        fc = list(failed_checks)
    mruns = ([f"enf-{oid}"] if "enforcement" in ks else []) + ([f"reg-{oid}"] if "regress" in ks else [])
    return {
        "version": 1,
        "observation_id": oid,
        "run_id": f"run-{oid}",
        "matched_runs": mruns,
        "recorded_ms": 1700000000000,
        "commit": commit,
        "worktree_fp": "t2:" + "0" * 40,
        "slice": slice_name,
        "category": category,
        "selector_version": sel_ver,
        "source": source,
        "valid": valid,
        "invalid_reasons": [] if valid else ["incomplete-run"],
        "kinds": ks,
        "expected_kinds": eks,
        "total_checks": 5,
        "selected_count": 2,
        "unknown_count": 0,
        "excluded_count": excluded_count,
        "all_selected": all_selected,
        "total_ms": 50,
        "excluded_ms": 30 if excluded_count > 0 else 0,
        "failed_checks": fc,
        "hits": h,
        "unknown_failures": unknown_failures,
        "misses": ms,
        "quarantined_failures": qf,
        "green_run": green,
    }


def make_10_slices(prefix: str, category: str, sel_ver: str, commit: str, **kw) -> list[dict]:
    return [
        make_obs(f"{prefix}-{i:02d}", category, sel_ver, commit, slice_name=f"{prefix}-slice-{i:02d}", **kw)
        for i in range(1, 11)
    ]


def write_evidence(repo: Path, rows: list[dict], commit_msg: str = "") -> None:
    p = repo / "docs/cascade/shadow-evidence.jsonl"
    p.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in rows), encoding="utf-8")
    if commit_msg:
        run(["git", "add", "docs/cascade/shadow-evidence.jsonl"], repo)
        run(["git", "commit", "-qm", commit_msg], repo, env={"CASCADE_HUMAN": "1"})


# Build ONE installed baseline template repo and clone per AC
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
(BASE / "docs/cascade/plans").mkdir(parents=True, exist_ok=True)
(BASE / "docs/cascade/plans/06-s-iso.md").write_text(
    "# Plan\n\n## In scope this execute\n\n- `src/app.py`\n",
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
        "T802": {"complete": True, "deps": ["src/other.py"]},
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

write_evidence(BASE, make_10_slices("iso", "isolated-product", CUR_VER, INIT_SHA))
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
# AC1 (F09): Negative safety evidence preserved on invalid/incomplete runs,
#            structural validation on promote/verify-committed, quarantine & external red twin
# =============================================================================
r1 = clone_base("ac1_f09")
(r1 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")

# 1a. Excluded T802 FAILS, then runner aborts before T803 (incomplete-run + missing-result)
run(["bash", "tests/shadow.sh", "predict", "--root", str(r1), "--run-id", "inc-miss-1"], r1, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], r1, env={"BDD_TELEMETRY_PARENT": "inc-miss-1", "T802_OK": "0", "T802_ABORT_AFTER": "1"}, ok=False)
rc1a, out1a, err1a = run(["bash", "tests/shadow.sh", "compare", "--root", str(r1), "--run-id", "inc-miss-1"], r1, ok=False)
comb1a = out1a + err1a
if rc1a != 1 or "SHADOW MISS" not in comb1a or "T802" not in comb1a or "SHADOW INVALID" not in comb1a:
    sys.exit(f"FAIL AC1a excluded failure in aborted run lost SHADOW MISS or SHADOW INVALID (rc={rc1a}):\n{comb1a}")

obs_lines = [json.loads(l) for l in (r1 / ".cascade/shadow/observations.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
o_inc = obs_lines[-1]
if o_inc["valid"] is not False or o_inc["hits"] != 0 or not any(m["id"] == "T802" and m.get("from_invalid") is True for m in o_inc["misses"]):
    sys.exit(f"FAIL AC1a invalid observation did not preserve T802 miss cleanly: {o_inc}")

rep1a = shadow_report_json(r1)
if not any(m["check"] == "T802" for m in rep1a["open_misses"]):
    sys.exit(f"FAIL AC1a shadow report dropped T802 miss from invalid run: {rep1a}")
if rep1a["summary"]["unpromoted_misses"] < 1:
    sys.exit(f"FAIL AC1a unpromoted_misses did not count invalid-run miss: {rep1a['summary']}")
esc1a = esc_json(r1)
if esc1a["decision"] != "full" or "category-open-miss" not in esc1a["reasons"]:
    sys.exit(f"FAIL AC1a val_escalate failed open despite excluded failure in incomplete run: {esc1a}")

# 1b. Excluded T802 FAILS, then T803 is SKIPPED (skipped-check) -> also preserves T802 miss
r1b = clone_base("ac1b_skip_miss")
(r1b / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/shadow.sh", "predict", "--root", str(r1b), "--run-id", "skip-miss-1"], r1b, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], r1b, env={"BDD_TELEMETRY_PARENT": "skip-miss-1", "T802_OK": "0", "T803_SKIP": "1"}, ok=False)
_, out1b, err1b = run(["bash", "tests/shadow.sh", "compare", "--root", str(r1b), "--run-id", "skip-miss-1"], r1b, ok=False)
if "SHADOW MISS" not in (out1b + err1b) or "T802" not in (out1b + err1b):
    sys.exit(f"FAIL AC1b excluded failure in skipped-check run lost SHADOW MISS:\n{out1b}\n{err1b}")
if "category-open-miss" not in esc_json(r1b)["reasons"]:
    sys.exit("FAIL AC1b skipped-check run excluded failure did not trigger category-open-miss")

# 1c. Promote persists structurally valid negative-evidence invalid row, skips plain invalid row,
#     verify-committed accepts valid negative-evidence row & REJECTS plain or malformed invalid rows (C4)!
run(["bash", "tests/shadow.sh", "predict", "--root", str(r1), "--run-id", "plain-inv"], r1, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], r1, env={"BDD_TELEMETRY_PARENT": "plain-inv", "T803_SKIP": "1"})
run(["bash", "tests/shadow.sh", "compare", "--root", str(r1), "--run-id", "plain-inv"], r1, ok=False, needle="SHADOW INVALID")
_, prom1, _ = run(["bash", "tests/shadow.sh", "promote", "--root", str(r1)], r1)
if "added=1" not in prom1 or "skipped_invalid=1" not in prom1:
    sys.exit(f"FAIL AC1c promote did not promote negative-evidence invalid row while skipping plain invalid row:\n{prom1}")
run(["bash", "tests/shadow.sh", "verify-committed", "--root", str(r1)], r1)
run(["git", "add", "docs/cascade/shadow-evidence.jsonl"], r1)
run(["git", "commit", "-qm", "promote invalid miss durably"], r1)
shutil.rmtree(r1 / ".cascade/shadow")
rep1c = shadow_report_json(r1, ["--committed-only"])
if not any(m["check"] == "T802" for m in rep1c["open_misses"]):
    sys.exit(f"FAIL AC1c promoted invalid-run miss disappeared after deleting .cascade/shadow: {rep1c}")

for bad_tag, bad_row in (
    ("plain-invalid", make_obs("obs-plain-inv", "isolated-product", CUR_VER, INIT_SHA, valid=False)),
    ("malformed-miss", {**make_obs("obs-bad-m", "isolated-product", CUR_VER, INIT_SHA, valid=False), "misses": ["not-a-dict"]}),
    ("malformed-quar", {**make_obs("obs-bad-q", "isolated-product", CUR_VER, INIT_SHA, valid=False), "quarantined_failures": [{}]}),
):
    rb = clone_base(f"ac1c_{bad_tag}")
    with open(rb / "docs/cascade/shadow-evidence.jsonl", "a", encoding="utf-8") as fh:
        fh.write(json.dumps(bad_row) + "\n")
    _, bv_out, bv_err = run(["bash", "tests/shadow.sh", "verify-committed", "--root", str(rb)], rb, ok=False)
    if "invalid observation" not in (bv_out + bv_err).lower():
        sys.exit(f"FAIL AC1c verify-committed accepted {bad_tag} row:\n{bv_out}\n{bv_err}")
    if "corrupt-evidence" not in esc_json(rb)["reasons"]:
        sys.exit(f"FAIL AC1c val_escalate accepted {bad_tag} row without corrupt-evidence")

# 1d. Drifted tree failure -> quarantined_failures surfaced in report AND triggers quarantined-failure in val_escalate!
r1q = clone_base("ac1d_quarantine")
(r1q / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/shadow.sh", "predict", "--root", str(r1q), "--run-id", "drift-fail-1"], r1q, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], r1q, env={"BDD_TELEMETRY_PARENT": "drift-fail-1", "T802_OK": "0"}, ok=False)
(r1q / "src/app.py").write_text("APP = 3\n", encoding="utf-8")
_, out1q, err1q = run(["bash", "tests/shadow.sh", "compare", "--root", str(r1q), "--run-id", "drift-fail-1"], r1q, ok=False)
if "SHADOW QUARANTINE" not in (out1q + err1q) or "T802" not in (out1q + err1q):
    sys.exit(f"FAIL AC1d tree-changed failure did not emit SHADOW QUARANTINE:\n{out1q}\n{err1q}")
rep1q = shadow_report_json(r1q)
if not any(q["id"] == "T802" for q in rep1q.get("quarantined_failures", [])):
    sys.exit(f"FAIL AC1d report missing quarantined_failures for T802: {rep1q}")
esc1q = esc_json(r1q)
if esc1q["decision"] != "full" or "quarantined-failure" not in esc1q["reasons"]:
    sys.exit(f"FAIL AC1d val_escalate did not escalate on quarantined-failure: {esc1q}")

# 1e. EXTERNAL RED TWIN AC1 (C3): mutate shadow_val.py OUTSIDE r1_tw so git diff stays clean & T802 stays predicted excluded!
r1_tw = clone_base("ac1_redtwin")
(r1_tw / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
tw1_lib = copy_external_lib("tw1_lib")
sv_p = tw1_lib / "shadow_val.py"
sv_src = sv_p.read_text(encoding="utf-8")
sv_mut = sv_src.replace('if res == "fail":', 'if valid and res == "fail":')
if sv_mut == sv_src:
    sys.exit("FAIL AC1 red-twin anchor `if res == \"fail\":` not found in shadow_val.py")
sv_p.write_text(sv_mut, encoding="utf-8")
run(["python3", "-B", str(sv_p), "predict", "--root", str(r1_tw), "--run-id", "tw-inc-1"], r1_tw, needle="SHADOW_PREDICT")
pred_tw1 = json.loads((r1_tw / ".cascade/shadow/pred-tw-inc-1.json").read_text(encoding="utf-8"))
if next((it["status"] for it in pred_tw1["items"] if it["id"] == "T802"), None) != "excluded":
    sys.exit(f"FAIL AC1 red-twin setup: T802 was not predicted excluded: {pred_tw1['items']}")
run(["bash", "tests/enforcement.sh"], r1_tw, env={"BDD_TELEMETRY_PARENT": "tw-inc-1", "T802_OK": "0", "T802_ABORT_AFTER": "1"}, ok=False)
rc_tw1, out_tw1, err_tw1 = run(["python3", "-B", str(sv_p), "compare", "--root", str(r1_tw), "--run-id", "tw-inc-1"], r1_tw, ok=False)
if rc_tw1 != 1 or "SHADOW INVALID" not in (out_tw1 + err_tw1) or "Traceback" in (out_tw1 + err_tw1):
    sys.exit(f"FAIL AC1 red twin crashed instead of cleanly recording invalid observation (rc={rc_tw1}):\n{out_tw1}\n{err_tw1}")
o_tw1 = json.loads((r1_tw / ".cascade/shadow/observations.jsonl").read_text(encoding="utf-8").splitlines()[-1])
if o_tw1["valid"] is not False or o_tw1["misses"] != []:
    sys.exit(f"FAIL AC1 red twin did not drop T802 miss when gated by `if valid:`: {o_tw1}")
print("PASS  AC1  F09 negative safety evidence on incomplete/skipped runs, strict schema, quarantine & external red twin")


# =============================================================================
# AC2 (F11 + Stage 10 shadow_val.py:541): Immutable HEAD safety minimum,
#      working-tree tamper/delete/duplicate & local-miss shadowing guard (+ external red twin)
# =============================================================================
MISS_OBJ = {"miss_id": "miss-f11deadbeef", "kind": "enforcement", "id": "T802", "reason_type": "none", "source": "tests/enforcement.sh:1", "dur_ms": 10}
r2 = clone_base("ac2_f11")
base_10 = make_10_slices("iso", "isolated-product", CUR_VER, INIT_SHA)
miss_row = make_obs("obs-f11-miss", "isolated-product", CUR_VER, INIT_SHA, slice_name="s-miss", misses=[MISS_OBJ])
write_evidence(r2, base_10 + [miss_row], commit_msg="commit f11 miss")
(r2 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")

# 2a. Delete miss row from working tree while HEAD still has it
write_evidence(r2, base_10)
rep2a = shadow_report_json(r2)
if not any(m["check"] == "T802" for m in rep2a["open_misses"]) or not rep2a.get("evidence_corrupt"):
    sys.exit(f"FAIL AC2a deleting miss from working tree hid HEAD miss or missed evidence_corrupt: {rep2a}")
esc2a = esc_json(r2)
if "corrupt-evidence" not in esc2a["reasons"] or "category-open-miss" not in esc2a["reasons"]:
    sys.exit(f"FAIL AC2a val_escalate missed corrupt-evidence or category-open-miss on working-tree rewrite: {esc2a}")

# 2b. Delete shadow-evidence.jsonl from disk completely while HEAD has it
(r2 / "docs/cascade/shadow-evidence.jsonl").unlink()
rep2b = shadow_report_json(r2)
if not any(m["check"] == "T802" for m in rep2b["open_misses"]) or not rep2b.get("evidence_corrupt"):
    sys.exit(f"FAIL AC2b unlinking working-tree evidence hid HEAD miss or missed evidence_corrupt: {rep2b}")
esc2b = esc_json(r2)
if "corrupt-evidence" not in esc2b["reasons"] or "category-open-miss" not in esc2b["reasons"]:
    sys.exit(f"FAIL AC2b val_escalate missed corrupt-evidence on missing working-tree file: {esc2b}")

# 2c. Append duplicate observation_id with misses=[] trying to overwrite earlier HEAD miss row
clean_dup = make_obs("obs-f11-miss", "isolated-product", CUR_VER, INIT_SHA, slice_name="s-miss", misses=[], hits=1)
write_evidence(r2, base_10 + [miss_row, clean_dup])
rep2c = shadow_report_json(r2)
if not any(m["check"] == "T802" for m in rep2c["open_misses"]) or not rep2c.get("evidence_corrupt"):
    sys.exit(f"FAIL AC2c duplicate observation_id overwrote HEAD miss or missed evidence_corrupt: {rep2c}")
_, dup_v_out, dup_v_err = run(["bash", "tests/shadow.sh", "verify-committed", "--root", str(r2)], r2, ok=False)
if "duplicate" not in (dup_v_out + dup_v_err).lower():
    sys.exit(f"FAIL AC2c verify-committed did not reject duplicate observation_id:\n{dup_v_out}\n{dup_v_err}")
esc2c = esc_json(r2)
if "corrupt-evidence" not in esc2c["reasons"]:
    sys.exit(f"FAIL AC2c val_escalate did not flag duplicate observation_id as corrupt-evidence: {esc2c}")

# 2d. C6: Uncommitted clean working-tree suffix sharing an unpromoted local miss observation_id MUST NOT
#     shadow the local miss in report/val_escalate or count it as already committed in unpromoted_misses!
r2_loc = clone_base("ac2d_local_shadow")
(r2_loc / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
local_miss = make_obs("obs-loc-miss-1", "isolated-product", CUR_VER, INIT_SHA, slice_name="s-loc", misses=[MISS_OBJ])
(r2_loc / ".cascade/shadow").mkdir(parents=True, exist_ok=True)
(r2_loc / ".cascade/shadow/observations.jsonl").write_text(json.dumps(local_miss, sort_keys=True) + "\n", encoding="utf-8")
clean_wt_suffix = make_obs("obs-loc-miss-1", "isolated-product", CUR_VER, INIT_SHA, slice_name="s-loc", misses=[], hits=1)
write_evidence(r2_loc, base_10 + [clean_wt_suffix])
rep2d = shadow_report_json(r2_loc)
if not any(m["check"] == "T802" for m in rep2d["open_misses"]) or rep2d["summary"]["unpromoted_misses"] != 1 or not rep2d.get("evidence_corrupt"):
    sys.exit(f"FAIL AC2d uncommitted clean WT suffix shadowed unpromoted local miss or hid unpromoted_misses: {rep2d}")
esc2d = esc_json(r2_loc)
if "category-open-miss" not in esc2d["reasons"] or "corrupt-evidence" not in esc2d["reasons"]:
    sys.exit(f"FAIL AC2d val_escalate missed category-open-miss or corrupt-evidence on WT/local conflict: {esc2d}")

# 2e. EXTERNAL RED TWIN AC2: disabling HEAD read in external shadow_val.py lets working-tree deletion hide T802
r2_tw = clone_base("ac2_redtwin")
write_evidence(r2_tw, base_10 + [miss_row], commit_msg="commit f11 miss")
write_evidence(r2_tw, base_10)
tw2_lib = copy_external_lib("tw2_lib")
sv2_p = tw2_lib / "shadow_val.py"
sv2_src = sv2_p.read_text(encoding="utf-8")
sv2_mut = sv2_src.replace('head_p = _git(root, "show", f"HEAD:{rel}")', 'head_p = subprocess.CompletedProcess([], 1, "", "")')
if sv2_mut == sv2_src:
    sys.exit("FAIL AC2 red-twin anchor `HEAD:{rel}` not found in shadow_val.py")
sv2_p.write_text(sv2_mut, encoding="utf-8")
_, rep2_tw_out, _ = run(["python3", "-B", str(sv2_p), "report", "--root", str(r2_tw), "--json"], r2_tw)
if any(m["check"] == "T802" for m in json.loads(rep2_tw_out)["open_misses"]):
    sys.exit("FAIL AC2 red twin still saw HEAD miss after disabling HEAD read")
print("PASS  AC2  F11 HEAD immutable safety minimum, tamper/delete/duplicate/local-shadowing & external red twin")


# =============================================================================
# AC3 (F06): Unified diff context (slice_base + explicit --base union) across
#            test_select.py, shadow_val.py, and val_escalate.py (+ external red twin)
# =============================================================================
r3 = clone_base("ac3_f06")
(r3 / "src/other.py").write_text("OTHER = 2\n", encoding="utf-8")
run(["git", "add", "src/other.py"], r3)
run(["git", "commit", "-qm", "edit other before sendback"], r3)
(r3 / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: GENERATE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], r3)
run(["git", "commit", "-qm", "sendback generate"], r3, env={"CASCADE_HUMAN": "1"})
(r3 / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], r3)
run(["git", "commit", "-qm", "reopen execute"], r3, env={"CASCADE_HUMAN": "1"})
(r3 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")

# 3a. C9: Send-back -> shadow prediction and val_escalate MUST agree on slice_base, category, and exact selected sets!
esc3 = esc_json(r3)
run(["bash", "tests/shadow.sh", "predict", "--root", str(r3), "--run-id", "f06-sb"], r3, needle="SHADOW_PREDICT")
pred3 = json.loads((r3 / ".cascade/shadow/pred-f06-sb.json").read_text(encoding="utf-8"))
pred3_enf = sorted(it["id"] for it in pred3["items"] if it["kind"] == "enforcement" and it["status"] == "selected")
pred3_reg = sorted(it["id"] for it in pred3["items"] if it["kind"] == "regress" and it["status"] == "selected")
if (
    pred3.get("slice_base") != esc3["slice_base"]
    or pred3.get("category") != esc3["category"]
    or pred3_enf != sorted(esc3["selected_ids"]["enforcement"])
    or pred3_reg != sorted(esc3["selected_ids"]["regress"])
    or "T801" not in pred3_enf
    or "T803" not in pred3_enf
):
    sys.exit(f"FAIL AC3a shadow vs escalate diverged after send-back: pred=({pred3.get('slice_base')},{pred3.get('category')},{pred3_enf},{pred3_reg}) esc=({esc3['slice_base']},{esc3['category']},{esc3['selected_ids']})")

# 3b. C9: Explicit --base older than slice_base widens BOTH val_escalate AND shadow predict;
#         explicit --base HEAD NEVER narrows slice_base in EITHER val_escalate OR shadow predict!
r3b = clone_base("ac3b_extra_base")
run(["git", "reset", "--hard", INIT_SHA], r3b)
write_evidence(r3b, make_10_slices("iso", "isolated-product", CUR_VER, INIT_SHA), commit_msg="ev")
(r3b / "src/other.py").write_text("OTHER = 99\n", encoding="utf-8")
run(["git", "add", "src/other.py"], r3b)
run(["git", "commit", "-qm", "pre-slice edit to other"], r3b)
(r3b / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md"], r3b)
run(["git", "commit", "-qm", "open s-iso"], r3b, env={"CASCADE_HUMAN": "1"})
(r3b / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
esc3b_no = esc_json(r3b)
esc3b_old = esc_json(r3b, ["--base", INIT_SHA])
run(["bash", "tests/shadow.sh", "predict", "--root", str(r3b), "--run-id", "f06-old", "--base", INIT_SHA], r3b, needle="SHADOW_PREDICT")
pred3b_old = json.loads((r3b / ".cascade/shadow/pred-f06-old.json").read_text(encoding="utf-8"))
pred3b_old_enf = sorted(it["id"] for it in pred3b_old["items"] if it["kind"] == "enforcement" and it["status"] == "selected")
if "T801" in esc3b_no["selected_ids"]["enforcement"]:
    sys.exit(f"FAIL AC3b setup: T801 should not be selected from slice_base alone: {esc3b_no}")
if (
    "T801" not in esc3b_old["selected_ids"]["enforcement"]
    or "T803" not in esc3b_old["selected_ids"]["enforcement"]
    or pred3b_old_enf != sorted(esc3b_old["selected_ids"]["enforcement"])
):
    sys.exit(f"FAIL AC3b explicit --base did not widen BOTH escalate and shadow predict identically: esc={esc3b_old['selected_ids']} pred={pred3b_old_enf}")

# Narrowing attempt: --base HEAD on r3 (where src/other.py was committed earlier in the slice) MUST still select T801 in BOTH!
esc3_head = esc_json(r3, ["--base", "HEAD"])
run(["bash", "tests/shadow.sh", "predict", "--root", str(r3), "--run-id", "f06-head", "--base", "HEAD"], r3, needle="SHADOW_PREDICT")
pred3_head = json.loads((r3 / ".cascade/shadow/pred-f06-head.json").read_text(encoding="utf-8"))
pred3_head_enf = sorted(it["id"] for it in pred3_head["items"] if it["kind"] == "enforcement" and it["status"] == "selected")
if "T801" not in esc3_head["selected_ids"]["enforcement"] or "T801" not in pred3_head_enf:
    sys.exit(f"FAIL AC3b --base HEAD narrowed slice_base (dropped pre-HEAD T801): esc={esc3_head['selected_ids']} pred={pred3_head_enf}")

# 3c. EXTERNAL RED TWIN AC3 (C9): switching shadow_val.py to use_slice_base=False keeps targeted mode, selects T803, and EXCLUDES T801!
tw3_lib = copy_external_lib("tw3_lib")
sv3_p = tw3_lib / "shadow_val.py"
sv3_src = sv3_p.read_text(encoding="utf-8")
sv3_mut = sv3_src.replace("use_slice_base=True", "use_slice_base=False")
if sv3_mut == sv3_src:
    sys.exit("FAIL AC3 red-twin anchor `use_slice_base=True` not found in shadow_val.py")
sv3_p.write_text(sv3_mut, encoding="utf-8")
run(["python3", "-B", str(sv3_p), "predict", "--root", str(r3), "--run-id", "f06-tw"], r3, needle="SHADOW_PREDICT")
pred3_tw = json.loads((r3 / ".cascade/shadow/pred-f06-tw.json").read_text(encoding="utf-8"))
tw3_status = {it["id"]: it["status"] for it in pred3_tw["items"] if it["kind"] == "enforcement"}
if pred3_tw.get("mode") != "targeted" or tw3_status.get("T803") != "selected" or tw3_status.get("T801") != "excluded":
    sys.exit(f"FAIL AC3 red twin did not cleanly miss pre-send-back T801 under hop_base: mode={pred3_tw.get('mode')} status={tw3_status}")
print("PASS  AC3  F06 unified slice_base + --extra-base union across selector/shadow/escalate & external red twin")


# =============================================================================
# AC4 (F10): Strict positive eligibility — >=10 distinct slices, complete expected
#            suite coverage, real exclusions, consistent selected-only hits (+ external red twin)
# =============================================================================
# 4a. Unknown-predicted failure in shadow compare MUST NOT increment hits!
r4u = clone_base("ac4a_unknown_hit")
deps_u = json.loads((r4u / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
deps_u["enforcement"]["T803"]["complete"] = False
(r4u / "tests/lib/select_deps.json").write_text(json.dumps(deps_u, indent=2) + "\n", encoding="utf-8")
run(["git", "add", "tests/lib/select_deps.json"], r4u)
run(["git", "commit", "-qm", "mark T803 unknown"], r4u)
(r4u / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/shadow.sh", "predict", "--root", str(r4u), "--run-id", "unk-1"], r4u, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], r4u, env={"BDD_TELEMETRY_PARENT": "unk-1", "T803_OK": "0"}, ok=False)
run(["bash", "tests/shadow.sh", "compare", "--root", str(r4u), "--run-id", "unk-1"], r4u, needle="SHADOW OK")
o_unk = json.loads((r4u / ".cascade/shadow/observations.jsonl").read_text(encoding="utf-8").splitlines()[-1])
if o_unk["hits"] != 0 or o_unk.get("unknown_failures") != 1 or o_unk["green_run"] is not False:
    sys.exit(f"FAIL AC4a unknown failure incremented hits or missed unknown_failures=1: {o_unk}")


def make_ev_repo(name: str, rows: list[dict]) -> Path:
    r = TMP / name
    shutil.copytree(BASE, r)
    run(["git", "reset", "--hard", INIT_SHA], r)
    write_evidence(r, rows)
    (r / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-iso\n", encoding="utf-8")
    run(["git", "add", "docs/cascade/shadow-evidence.jsonl", "docs/cascade/hop-state.md"], r)
    run(["git", "commit", "-qm", f"open {name}"], r, env={"CASCADE_HUMAN": "1"})
    (r / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
    return r


# 4b. Negative eligibility checks on val_escalate.sh
r4_9 = make_ev_repo("ac4_9slices", make_10_slices("s9", "isolated-product", CUR_VER, INIT_SHA)[:9])
d4_9 = esc_json(r4_9)
if d4_9["decision"] != "full" or d4_9["reasons"] != ["evidence-stale-or-absent"]:
    sys.exit(f"FAIL AC4b 9 distinct slices should fail only evidence-stale-or-absent, got: {d4_9}")

retry_rows = [
    make_obs(f"ret-{i:02d}", "isolated-product", CUR_VER, INIT_SHA, slice_name=f"s-ret-{(i % 3) + 1}")
    for i in range(10)
]
r4_ret = make_ev_repo("ac4_retries", retry_rows)
if "evidence-stale-or-absent" not in esc_json(r4_ret)["reasons"]:
    sys.exit("FAIL AC4b 10 retries across 3 slices falsely satisfied 10-distinct-slice bar")

r4_part = make_ev_repo("ac4_partial_kinds", make_10_slices("pk", "isolated-product", CUR_VER, INIT_SHA, kinds=["enforcement"]))
if "evidence-stale-or-absent" not in esc_json(r4_part)["reasons"]:
    sys.exit("FAIL AC4b enforcement-only evidence falsely satisfied full suite coverage")

r4_noexc = make_ev_repo("ac4_no_exclusions", make_10_slices("ne", "isolated-product", CUR_VER, INIT_SHA, excluded_count=0, all_selected=True))
if "evidence-stale-or-absent" not in esc_json(r4_noexc)["reasons"]:
    sys.exit("FAIL AC4b zero-exclusion evidence falsely qualified for exclusions")

r4_unk_ev = make_ev_repo("ac4_unk_only", make_10_slices("uk", "isolated-product", CUR_VER, INIT_SHA, hits=0, unknown_failures=1))
if "evidence-stale-or-absent" not in esc_json(r4_unk_ev)["reasons"]:
    sys.exit("FAIL AC4b unknown-only failures falsely satisfied selected-hit bar")

# C7: Contradictory fabricated hits=1 with failed_checks=[] MUST NOT qualify!
r4_fab = make_ev_repo("ac4_fabricated_hits", make_10_slices("fb", "isolated-product", CUR_VER, INIT_SHA, hits=1, failed_checks=[]))
if "evidence-stale-or-absent" not in esc_json(r4_fab)["reasons"]:
    sys.exit("FAIL AC4b C7 fabricated hits=1 with empty failed_checks falsely qualified")

# C7: Historical expected_kinds missing from observed kinds MUST NOT qualify!
r4_exp = make_ev_repo("ac4_hist_exp", make_10_slices("hx", "isolated-product", CUR_VER, INIT_SHA, kinds=["enforcement", "regress"], expected_kinds=["enforcement", "regress", "extra"]))
if "evidence-stale-or-absent" not in esc_json(r4_exp)["reasons"]:
    sys.exit("FAIL AC4b C7 observation missing its own expected_kinds falsely qualified")

# 10 distinct representative slices -> targeted!
r4_10 = make_ev_repo("ac4_10slices", make_10_slices("ok", "isolated-product", CUR_VER, INIT_SHA))
d4_10 = esc_json(r4_10)
if d4_10["decision"] != "targeted" or d4_10["reasons"] != []:
    sys.exit(f"FAIL AC4b 10 representative slices did not qualify as targeted: {d4_10}")

# 4c. EXTERNAL RED TWIN AC4 (C2): run mutated val_escalate.py OUTSIDE r4_9 so r4_9 git diff stays clean!
tw4_dir = TMP / "tw4_ve"
tw4_dir.mkdir()
ve_p = tw4_dir / "val_escalate.py"
ve_src = (ROOT / "tests/lib/val_escalate.py").read_text(encoding="utf-8")
ve_mut = ve_src.replace("MIN_EVIDENCE_SLICES = 10", "MIN_EVIDENCE_SLICES = 1")
if ve_mut == ve_src:
    sys.exit("FAIL AC4 red-twin anchor `MIN_EVIDENCE_SLICES = 10` not found in val_escalate.py")
ve_p.write_text(ve_mut, encoding="utf-8")
_, tw4_out, _ = run(["python3", "-B", str(ve_p), "--root", str(r4_9), "--json"], TMP)
d4_tw = json.loads(tw4_out)
if d4_tw["decision"] != "targeted" or d4_tw["reasons"] != []:
    sys.exit(f"FAIL AC4 red twin did not flip 9-slice repo to targeted when MIN_EVIDENCE_SLICES=1: {d4_tw}")
print("PASS  AC4  F10 >=10 distinct slices, complete coverage, exclusions, consistent hits & external red twin")


# =============================================================================
# AC5 (F15): Canonical telemetry check IDs >200 chars (end-to-end telemetry +
#            val_escalate C5), retry/multi-run failure preservation & external red twin
# =============================================================================
r5 = clone_base("ac5_f15")
(r5 / "src/app.py").write_text("APP = 2\n", encoding="utf-8")

# 5a. Two >200-char commands sharing the exact same 200-char prefix produce distinct <=200-char canonical IDs
prefix200 = "./gradlew :app:test --tests com.example.very.long.package.name." + ("Segment." * 18)
assert len(prefix200) > 200
cmd_a = prefix200 + "TestAlpha"
cmd_b = prefix200 + "TestBeta"
run(["python3", "-B", "tests/lib/telemetry.py", "start", str(r5), "long-1", "loop", INIT_SHA, "fp1", "s-iso"], r5)
run(["python3", "-B", "tests/lib/telemetry.py", "record", str(r5), "long-1", "loop", INIT_SHA, "fp1", "s-iso", cmd_a, "pass", "12", "alone"], r5)
run(["python3", "-B", "tests/lib/telemetry.py", "record", str(r5), "long-1", "loop", INIT_SHA, "fp1", "s-iso", cmd_b, "fail", "34", "alone"], r5)
run(["python3", "-B", "tests/lib/telemetry.py", "finish", str(r5), "long-1", "loop", INIT_SHA, "fp1", "s-iso", "fail", "50"], r5)
_, trep, _ = run(["bash", "tests/telemetry.sh", "--root", str(r5), "--kind", "loop", "--mode", "alone"], r5)
chk_lines = [l for l in trep.splitlines() if l.startswith("CHECK  ")]
if len(chk_lines) != 2 or not all("#sha256:" in l for l in chk_lines):
    sys.exit(f"FAIL AC5a two >200-char commands collided or lacked #sha256: suffix:\n{trep}")
tsv_cids = [l.split("\t")[6] for l in (r5 / ".cascade/telemetry.tsv").read_text(encoding="utf-8").splitlines() if "\talone\t" in l]
if len(set(tsv_cids)) != 2 or any(len(c) > 200 for c in tsv_cids):
    sys.exit(f"FAIL AC5a canonical check IDs collided or exceeded 200 chars: {tsv_cids}")

# 5b. Earlier failure followed by later pass for same check in shadow_val compare MUST keep fail!
r5b = clone_base("ac5b_retry_fail")
(r5b / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/shadow.sh", "predict", "--root", str(r5b), "--run-id", "retry-f-1"], r5b, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], r5b, env={"BDD_TELEMETRY_PARENT": "retry-f-1", "T802_OK": "0", "T803_RETRY_PASS": "1"}, ok=False)
_, out5b, err5b = run(["bash", "tests/shadow.sh", "compare", "--root", str(r5b), "--run-id", "retry-f-1"], r5b)
if "SHADOW MISS" not in (out5b + err5b) or "T802" not in (out5b + err5b):
    sys.exit(f"FAIL AC5b later pass overwrote earlier excluded T802 failure:\n{out5b}\n{err5b}")

# 5c. Earlier failing enforcement run followed by later passing regress run on same (commit, fp) MUST keep failure in val_escalate!
r5c = clone_base("ac5c_multi_run")
(r5c / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/enforcement.sh"], r5c, env={"T803_OK": "0"}, ok=False)
run(["bash", "tests/regress.sh"], r5c)
esc5c = esc_json(r5c)
if esc5c["decision"] != "full" or "out-of-scope-failure" not in esc5c["reasons"]:
    sys.exit(f"FAIL AC5c later passing regress run hid earlier failing enforcement run: {esc5c}")

# 5d. C5: Failing >200-char regression command MUST be matched in val_escalate _check_out_of_scope_failure (not dropped at second comparison)!
r5d = clone_base("ac5d_long_reg")
long_reg_script = "tests/reg_" + ("long_name_" * 19) + "sel.sh"
long_reg_cmd = f"bash {long_reg_script}"
assert len(long_reg_cmd) > 200
lp = r5d / long_reg_script
lp.write_text("#!/usr/bin/env bash\nexit 1\n", encoding="utf-8")
lp.chmod(0o755)
(r5d / "docs/cascade/regress.md").write_text(
    f"# Regress\n\nREGRESS: {long_reg_cmd}\nREGRESS: bash tests/reg_exc.sh\n",
    encoding="utf-8",
)
deps5d = json.loads((r5d / "tests/lib/select_deps.json").read_text(encoding="utf-8"))
deps5d["regress"][long_reg_cmd] = {"complete": True, "entry": long_reg_script, "deps": ["src/app.py"]}
del deps5d["regress"]["bash tests/reg_sel.sh"]
(r5d / "tests/lib/select_deps.json").write_text(json.dumps(deps5d, indent=2) + "\n", encoding="utf-8")
run(["git", "add", long_reg_script, "docs/cascade/regress.md", "tests/lib/select_deps.json"], r5d)
run(["git", "commit", "-qm", "add >200-char regress cmd"], r5d, env={"CASCADE_HUMAN": "1"})
ver5d = run(["bash", "tests/shadow.sh", "selector-version", "--root", str(r5d)], r5d)[1].strip()
head5d = run(["git", "rev-parse", "HEAD"], r5d)[1].strip()
write_evidence(r5d, make_10_slices("iso", "isolated-product", CUR_VER, INIT_SHA) + make_10_slices("l5d", "isolated-product", ver5d, head5d), commit_msg="ev 5d")
(r5d / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: s-long\n", encoding="utf-8")
(r5d / "docs/cascade/plans/06-s-long.md").write_text("# Plan\n\n## In scope this execute\n\n- `src/app.py`\n", encoding="utf-8")
run(["git", "add", "docs/cascade/hop-state.md", "docs/cascade/plans/06-s-long.md"], r5d)
run(["git", "commit", "-qm", "open s-long"], r5d, env={"CASCADE_HUMAN": "1"})
(r5d / "src/app.py").write_text("APP = 2\n", encoding="utf-8")
run(["bash", "tests/regress.sh"], r5d, ok=False)
esc5d = esc_json(r5d)
if esc5d["decision"] != "full" or "out-of-scope-failure" not in esc5d["reasons"]:
    sys.exit(f"FAIL AC5d C5 failing >200-char regress command was dropped by val_escalate: {esc5d}")

# 5e. EXTERNAL RED TWIN AC5: reverting canonical_check_id to clean() in external telemetry.py causes cmd_a & cmd_b to collide
r5_tw = clone_base("ac5_redtwin")
tw5_lib = copy_external_lib("tw5_lib")
tp = tw5_lib / "telemetry.py"
t_src = tp.read_text(encoding="utf-8")
t_mut = re.sub(r"def canonical_check_id\(.*?\n(?=def )", "def canonical_check_id(val: str) -> str:\n    return clean(val)\n\n\n", t_src, flags=re.S)
if t_mut == t_src:
    sys.exit("FAIL AC5 red-twin anchor `def canonical_check_id` not found in telemetry.py")
tp.write_text(t_mut, encoding="utf-8")
run(["python3", "-B", str(tp), "record", str(r5_tw), "tw-1", "loop", INIT_SHA, "fp1", "s-iso", cmd_a, "pass", "12", "alone"], r5_tw)
run(["python3", "-B", str(tp), "record", str(r5_tw), "tw-1", "loop", INIT_SHA, "fp1", "s-iso", cmd_b, "fail", "34", "alone"], r5_tw)
_, trep_tw, _ = run(["python3", "-B", str(tp), "report", "--root", str(r5_tw), "--kind", "loop", "--mode", "alone"], r5_tw)
if len([l for l in trep_tw.splitlines() if l.startswith("CHECK  ")]) != 1:
    sys.exit("FAIL AC5 red twin did not collide when canonical_check_id reverted to [:200]")
print("PASS  AC5  F15 canonical >200-char check IDs (telemetry + val_escalate C5), retry/multi-run failures & red twin")


# =============================================================================
# AC6 (C10): Behavioral test + red twin of extracted t101 snap(), T153 OFF,
#            affected.py unchanged since BASELINE_MAIN, D1 & lint clean
# =============================================================================
t101_txt = (ROOT / "tests/ac/t101_goal_verdict_cache.sh").read_text(encoding="utf-8")
m_snap = re.search(r"^snap\(\)\s*\{.*\}$", t101_txt, re.M)
if not m_snap or "ls -lA ." not in m_snap.group(0) or "ls -la ." in m_snap.group(0):
    sys.exit(f"FAIL AC6 t101_goal_verdict_cache.sh snap() does not use `ls -lA .`: {m_snap.group(0) if m_snap else None}")
snap_def = m_snap.group(0)
snap_red_def = snap_def.replace("ls -lA .", "ls -la .")

# Use recent timestamps (now-120s -> now-60s) so ls -l ALWAYS renders HH:MM (never a year!)
t_now = int(time.time())
t_min0 = (t_now // 60 - 2) * 60
t_min1 = t_min0 + 60
snap_root = TMP / "snap_fx"
gv_dir = snap_root / ".cascade/goal-verdicts"
gv_dir.mkdir(parents=True)
(gv_dir / "entry1").write_text("pass\n", encoding="utf-8")
os.utime(snap_root / ".cascade", (t_min0, t_min0))
s_before = run(["bash", "-c", f'D="{snap_root}"; {snap_def}; snap'], TMP)[1].strip()
s_red_before = run(["bash", "-c", f'D="{snap_root}"; {snap_red_def}; snap'], TMP)[1].strip()
os.utime(snap_root / ".cascade", (t_min1, t_min1))
s_after_parent = run(["bash", "-c", f'D="{snap_root}"; {snap_def}; snap'], TMP)[1].strip()
s_red_after_parent = run(["bash", "-c", f'D="{snap_root}"; {snap_red_def}; snap'], TMP)[1].strip()
(gv_dir / "entry1").write_text("changed\n", encoding="utf-8")
s_after_child = run(["bash", "-c", f'D="{snap_root}"; {snap_def}; snap'], TMP)[1].strip()
if s_before != s_after_parent or s_before == s_after_child:
    sys.exit(f"FAIL AC6 real t101 snap() failed parent/child check: before={s_before} parent={s_after_parent} child={s_after_child}")
if s_red_before == s_red_after_parent:
    sys.exit(f"FAIL AC6 behavioral red twin (ls -la .) did not flake across parent minute rollover: {s_red_before}")

if (ROOT / "docs/cascade/selective-acceptance.md").exists():
    sys.exit("FAIL AC6 docs/cascade/selective-acceptance.md exists — T153 must remain OFF")
aff_base = run(["git", "show", f"{BASELINE_MAIN}:tests/lib/affected.py"], ROOT)[1]
aff_now = (ROOT / "tests/lib/affected.py").read_text(encoding="utf-8")
if aff_base != aff_now:
    sys.exit(f"FAIL AC6 tests/lib/affected.py changed relative to {BASELINE_MAIN}")
run(["bash", "tests/inv/D1_context_budget.sh", "--grow", "400"], ROOT)
run(["bash", "tests/lint.sh"], ROOT)
print("PASS  AC6  t101 snap() ls -lA + behavioral red twin, T153 OFF, affected.py unchanged, D1 & lint clean")
print("T155 AC all PASS")
PY
