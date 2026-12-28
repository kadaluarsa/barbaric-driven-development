#!/usr/bin/env bash
# T151 frozen oracle — shadow validation and missed-failure detection (AC1-AC5).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

python3 -B - "$ROOT" "$TMP" <<'PY'
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])

BASE_ENV = os.environ.copy()
for k in list(BASE_ENV):
    if k.startswith(("GIT_", "CASCADE_", "BDD_SHADOW", "BDD_TELEMETRY")):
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


def norm_loop(text: str) -> str:
    lines = []
    for ln in text.splitlines():
        if "cascade.sh:" in ln and "Broken pipe" in ln:
            continue
        ln = re.sub(r"\(\d+s\)", "(Ns)", ln)
        lines.append(ln)
    return "\n".join(lines)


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
  local _now _dur
  _now="$(_enf_ms)"; _dur="$(_enf_diff "$_enf_prev" "$_now")"
  echo "SKIP  $1  $2"
  _enf_tel record "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$1" skip "$_dur" enforcement "$_enf_parent"
  _enf_prev="$(_enf_ms)"
}
_enf_finish() {
  local _res="pass"; [[ "$fail" -ne 0 ]] && _res="fail"
  _enf_tel finish "$ROOT" "$_enf_run" enforcement "$_enf_head" "$_enf_fp" "$_enf_slice" "$_res" "$(_enf_diff "$_enf_t0" "$(_enf_ms)")" "$_enf_parent"
}
# ---- T801: excluded slow check
sleep "${T801_SLEEP:-0.25}"
t T801 "${T801_OK:-1}" "excluded slow check"
if [[ "${T802_ABORT:-0}" -eq 1 ]]; then exit 1; fi
# ---- T802: excluded miss check
if [[ "${T802_SKIP:-0}" -eq 1 ]]; then
  t_skip T802 "skipped excluded check"
else
  t T802 "${T802_OK:-1}" "excluded miss check"
fi
# ---- T803: selected check
t T803 "${T803_OK:-1}" "selected check"
if [[ "$fail" -ne 0 ]]; then _enf_finish; exit 1; fi
_enf_finish
'''


def make_installed_repo(name: str, slice_name: str = "s-alpha") -> Path:
    repo = TMP / name
    repo.mkdir(parents=True)
    run(["git", "init", "-q"], repo)
    run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], repo)
    run(["bash", str(ROOT / "install.sh"), "--no-plugin", str(repo)], repo)
    (repo / "src").mkdir(exist_ok=True)
    (repo / "src/app.py").write_text("VAL = 1\n", encoding="utf-8")
    (repo / "src/other.py").write_text("OTHER = 1\n", encoding="utf-8")
    enf = repo / "tests/enforcement.sh"
    enf.write_text(MINI_ENF, encoding="utf-8")
    enf.chmod(0o755)
    for rname, body in [
        ("tests/reg_sel.sh", '#!/usr/bin/env bash\nexit "${REG_SEL_RC:-0}"\n'),
        ("tests/reg_exc.sh", '#!/usr/bin/env bash\nsleep "${REG_EXC_SLEEP:-0.15}"\nexit "${REG_EXC_RC:-0}"\n'),
    ]:
        p = repo / rname
        p.write_text(body, encoding="utf-8")
        p.chmod(0o755)
    (repo / "docs/cascade/regress.md").write_text(
        "# Regress\n\nREGRESS: bash tests/reg_sel.sh\nREGRESS: bash tests/reg_exc.sh\n",
        encoding="utf-8",
    )
    deps = {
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
    (repo / "tests/lib/select_deps.json").write_text(json.dumps(deps, indent=2) + "\n", encoding="utf-8")
    (repo / "docs/cascade/hop-state.md").write_text(
        "# Hop state\n\nCURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n",
        encoding="utf-8",
    )
    run(["git", "add", "-A"], repo)
    run(["git", "commit", "-qm", "init"], repo, env={"CASCADE_HUMAN": "1"})
    open_slice(repo, slice_name)
    return repo


def open_slice(repo: Path, slice_name: str) -> None:
    (repo / "docs/cascade/hop-state.md").write_text(
        f"# Hop state\n\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: {slice_name}\n",
        encoding="utf-8",
    )
    run(["git", "add", "docs/cascade/hop-state.md"], repo)
    run(["git", "commit", "-qm", f"open {slice_name}"], repo, env={"CASCADE_HUMAN": "1"})


def set_goal(repo: Path, slice_name: str, validators: list[str]) -> None:
    lines = ["# Goal", "", f"GOAL_STAGE: 06", f"GOAL_SLICE: {slice_name}", ""]
    lines.extend(f"VALIDATOR: {v}" for v in validators)
    (repo / "docs/cascade/goal.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


# =============================================================================
# AC1: Excluded failing check records a miss, names check, T149 excluded_ms,
#      hits vs misses, installed copy, both enforcement & regress kinds
# =============================================================================
repo1 = make_installed_repo("repo1", "s-alpha")
(repo1 / "src/app.py").write_text("VAL = 2\n", encoding="utf-8")
set_goal(repo1, "s-alpha", ["bash tests/enforcement.sh"])

# Verify .cascade/shadow/ is gitignored by install.sh
run(["git", "check-ignore", "-q", ".cascade/shadow/observations.jsonl"], repo1)

# Run full loop: T801 passes (~250ms, excluded), T802 fails (excluded -> MISS), T803 fails (selected -> HIT)
run(
    ["bash", "tests/loop.sh"],
    repo1,
    env={"T801_SLEEP": "0.25", "T802_OK": "0", "T803_OK": "0"},
    ok=False,
    needle="LOOP 0/1",
)

obs_path = repo1 / ".cascade/shadow/observations.jsonl"
if not obs_path.is_file():
    sys.exit("FAIL AC1 loop.sh did not record .cascade/shadow/observations.jsonl")
obs_list = [json.loads(l) for l in obs_path.read_text(encoding="utf-8").splitlines() if l.strip()]
if len(obs_list) != 1 or not obs_list[0].get("valid"):
    sys.exit(f"FAIL AC1 expected 1 valid observation, got {obs_list}")
o1 = obs_list[0]
if o1["category"] != "isolated-product" or o1["slice"] != "s-alpha" or o1["source"] != "real":
    sys.exit(f"FAIL AC1 wrong metadata: {o1}")
if o1["hits"] != 1 or len(o1["misses"]) != 1 or o1["misses"][0]["id"] != "T802":
    sys.exit(f"FAIL AC1 expected 1 hit (T803) and 1 miss (T802), got {o1}")
if o1["excluded_ms"] < 200 or o1["all_selected"] is not False or o1["green_run"] is not False:
    sys.exit(f"FAIL AC1 wrong timings/flags: {o1}")
if not o1.get("commit") or not o1.get("worktree_fp") or not o1.get("selector_version"):
    sys.exit(f"FAIL AC1 missing commit/worktree_fp/selector_version: {o1}")

_, rep1, _ = run(["bash", "tests/shadow.sh", "report", "--root", str(repo1)], repo1)
if "CATEGORY" not in rep1 or "isolated-product" not in rep1 or "hits=1" not in rep1 or "misses=1" not in rep1:
    sys.exit(f"FAIL AC1 report missing expected category/counts:\n{rep1}")
if "OPEN_MISS" not in rep1 or "T802" not in rep1 or "accuracy=50.0%" not in rep1:
    sys.exit(f"FAIL AC1 report missing OPEN_MISS T802 or 50.0% accuracy:\n{rep1}")

# Also test regress.sh telemetry + shadow comparison on an excluded failing REGRESS: line
set_goal(repo1, "s-alpha", ["bash tests/regress.sh"])
run(
    ["bash", "tests/loop.sh"],
    repo1,
    env={"REG_EXC_SLEEP": "0.15", "REG_EXC_RC": "1", "REG_SEL_RC": "0"},
    ok=False,
    needle="LOOP 0/1",
)
obs_list = [json.loads(l) for l in obs_path.read_text(encoding="utf-8").splitlines() if l.strip()]
if len(obs_list) != 2 or not obs_list[1].get("valid"):
    sys.exit(f"FAIL AC1 regress shadow observation missing/invalid: {obs_list}")
o2 = obs_list[1]
if "regress" not in o2.get("kinds", []) or len(o2["misses"]) != 1 or o2["misses"][0]["id"] != "bash tests/reg_exc.sh":
    sys.exit(f"FAIL AC1 regress miss not recorded: {o2}")
if o2["excluded_ms"] < 100:
    sys.exit(f"FAIL AC1 regress excluded_ms too low: {o2}")
print("PASS  AC1  installed-repo shadow miss detection, hit/miss accounting, T149 excluded_ms, enforcement+regress")

# =============================================================================
# AC2: Invalid comparisons & late predictions refused
# =============================================================================
# (a) Edit between predict and compare -> tree-changed
run(["bash", "tests/shadow.sh", "predict", "--root", str(repo1), "--run-id", "drift-1"], repo1, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], repo1, env={"BDD_TELEMETRY_PARENT": "drift-1", "T801_SLEEP": "0.01"})
(repo1 / "src/app.py").write_text("VAL = 3\n", encoding="utf-8")
_, out_d, err_d = run(["bash", "tests/shadow.sh", "compare", "--root", str(repo1), "--run-id", "drift-1"], repo1, ok=False)
if "SHADOW INVALID" not in (out_d + err_d) or "tree-changed" not in (out_d + err_d):
    sys.exit(f"FAIL AC2a expected tree-changed invalidation:\n{out_d}\n{err_d}")
(repo1 / "src/app.py").write_text("VAL = 2\n", encoding="utf-8")

# (b1) Late prediction refused at predict time when telemetry already exists for run_id
run(["bash", "tests/enforcement.sh"], repo1, env={"BDD_TELEMETRY_PARENT": "late-1", "T801_SLEEP": "0.01"})
_, out_l1, err_l1 = run(["bash", "tests/shadow.sh", "predict", "--root", str(repo1), "--run-id", "late-1"], repo1, ok=False)
if "SHADOW REFUSED" not in (out_l1 + err_l1) or "late" not in (out_l1 + err_l1).lower():
    sys.exit(f"FAIL AC2b1 late predict not refused:\n{out_l1}\n{err_l1}")
if (repo1 / ".cascade/shadow/pred-late-1.json").exists():
    sys.exit("FAIL AC2b1 refused late predict still wrote prediction file")

# (b2) Late prediction refused at compare time against earlier results run
tel_lines = (repo1 / ".cascade/telemetry.tsv").read_text(encoding="utf-8").splitlines()
earlier_enf = [l.split("\t")[1] for l in tel_lines if "\tenforcement\t" in l and "\tlate-1" in l][-1]
time.sleep(0.05)
run(["bash", "tests/shadow.sh", "predict", "--root", str(repo1), "--run-id", "late-2"], repo1, needle="SHADOW_PREDICT")
_, out_l2, err_l2 = run(
    ["bash", "tests/shadow.sh", "compare", "--root", str(repo1), "--run-id", "late-2", "--results-run", earlier_enf],
    repo1,
    ok=False,
)
if "SHADOW INVALID" not in (out_l2 + err_l2) or "late-prediction" not in (out_l2 + err_l2):
    sys.exit(f"FAIL AC2b2 late compare not rejected:\n{out_l2}\n{err_l2}")

# (c) Skipped check rejected
run(["bash", "tests/shadow.sh", "predict", "--root", str(repo1), "--run-id", "skip-1"], repo1, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], repo1, env={"BDD_TELEMETRY_PARENT": "skip-1", "T801_SLEEP": "0.01", "T802_SKIP": "1"})
_, out_s, err_s = run(["bash", "tests/shadow.sh", "compare", "--root", str(repo1), "--run-id", "skip-1"], repo1, ok=False)
if "SHADOW INVALID" not in (out_s + err_s) or "skipped-check" not in (out_s + err_s):
    sys.exit(f"FAIL AC2c skipped check not rejected:\n{out_s}\n{err_s}")

# (d) Incomplete run + missing result rejected
run(["bash", "tests/shadow.sh", "predict", "--root", str(repo1), "--run-id", "inc-1"], repo1, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], repo1, env={"BDD_TELEMETRY_PARENT": "inc-1", "T801_SLEEP": "0.01", "T802_ABORT": "1"}, ok=False)
_, out_i, err_i = run(["bash", "tests/shadow.sh", "compare", "--root", str(repo1), "--run-id", "inc-1"], repo1, ok=False)
if "SHADOW INVALID" not in (out_i + err_i) or "incomplete-run" not in (out_i + err_i) or "missing-result" not in (out_i + err_i):
    sys.exit(f"FAIL AC2d incomplete/missing result not rejected:\n{out_i}\n{err_i}")

# Verify none of the 4 invalid comparisons polluted valid counts (still exactly 2 valid observations in repo1)
_, rep1_j, _ = run(["bash", "tests/shadow.sh", "report", "--root", str(repo1), "--json"], repo1)
j1 = json.loads(rep1_j)
if j1["summary"]["valid"] != 2 or j1["summary"]["invalid"] < 4:
    sys.exit(f"FAIL AC2 invalid comparisons polluted summary: {j1['summary']}")
print("PASS  AC2  tree-changed, late prediction (predict+compare), skipped-check, incomplete/missing-result rejected")

# =============================================================================
# AC3: Green runs report "no evidence" (never 100%), distinct slices vs attempts,
#      full-selection fraction, and seeded vs real separation
# =============================================================================
repo3 = make_installed_repo("repo3", "s-green")
(repo3 / "src/app.py").write_text("VAL = 10\n", encoding="utf-8")
set_goal(repo3, "s-green", ["bash tests/enforcement.sh"])

# 3 green attempts in 1 slice -> must report "no evidence", NEVER 100%
for _ in range(3):
    run(["bash", "tests/loop.sh"], repo3, env={"T801_SLEEP": "0.01"}, needle="LOOP 1/1")
_, rep_g, _ = run(["bash", "tests/shadow.sh", "report", "--root", str(repo3)], repo3)
cat_line = next((l for l in rep_g.splitlines() if l.startswith("CATEGORY") and "isolated-product" in l), "")
if "no evidence" not in cat_line or "100%" in cat_line or "100.0%" in cat_line:
    sys.exit(f"FAIL AC3 green runs must report 'no evidence' and never 100%:\n{rep_g}")
if "attempts=3" not in cat_line or "slices=1" not in cat_line or "green_runs=3" not in cat_line:
    sys.exit(f"FAIL AC3 wrong green attempt/slice counts:\n{cat_line}")

# 2 failing attempts (hits) in 1 new slice s-retry -> repeated attempts count as 1 slice!
run(["git", "add", "src/app.py"], repo3)
run(["git", "commit", "-qm", "finish s-green"], repo3)
open_slice(repo3, "s-retry")
(repo3 / "src/app.py").write_text("VAL = 11\n", encoding="utf-8")
set_goal(repo3, "s-retry", ["bash tests/enforcement.sh"])
for _ in range(2):
    run(["bash", "tests/loop.sh"], repo3, env={"T801_SLEEP": "0.01", "T803_OK": "0"}, ok=False, needle="LOOP 0/1")

# Seeded fault miss on same slice -> must NOT blend into real metrics
run(["bash", "tests/shadow.sh", "predict", "--root", str(repo3), "--run-id", "seed-1", "--source", "seeded"], repo3, needle="SHADOW_PREDICT")
run(["bash", "tests/enforcement.sh"], repo3, env={"BDD_TELEMETRY_PARENT": "seed-1", "T801_SLEEP": "0.01", "T802_OK": "0"}, ok=False)
run(["bash", "tests/shadow.sh", "compare", "--root", str(repo3), "--run-id", "seed-1"], repo3, needle="SHADOW MISS")

# Shared-infra change -> full_frac=1/1 (100.0%)
run(["git", "add", "src/app.py"], repo3)
run(["git", "commit", "-qm", "finish s-retry"], repo3)
open_slice(repo3, "s-shared")
with open(repo3 / "tests/lib/cascade.sh", "a", encoding="utf-8") as fh:
    fh.write("\n# harmless comment\n")
set_goal(repo3, "s-shared", ["bash tests/enforcement.sh"])
run(["bash", "tests/loop.sh"], repo3, env={"T801_SLEEP": "0.01"}, needle="LOOP 1/1")

_, rep3_j, _ = run(["bash", "tests/shadow.sh", "report", "--root", str(repo3), "--json"], repo3)
j3 = json.loads(rep3_j)
cats = {(c["source"], c["category"]): c for c in j3["categories"]}
real_iso = cats.get(("real", "isolated-product"))
seed_iso = cats.get(("seeded", "isolated-product"))
real_shr = cats.get(("real", "shared-infra"))
if not real_iso or real_iso["attempts"] != 5 or real_iso["slices"] != 2 or real_iso["green_runs"] != 3 or real_iso["failing_runs"] != 2 or real_iso["failing_slices"] != 1:
    sys.exit(f"FAIL AC3 wrong real isolated-product counts: {real_iso}")
if real_iso["hits"] != 2 or real_iso["misses"] != 0 or real_iso["open_misses"] != 0:
    sys.exit(f"FAIL AC3 seeded fault leaked into real metrics: {real_iso}")
if not seed_iso or seed_iso["misses"] != 1 or seed_iso["open_misses"] != 1 or seed_iso["attempts"] != 1:
    sys.exit(f"FAIL AC3 seeded bucket wrong: {seed_iso}")
if not real_shr or real_shr["full_selected_runs"] != 1 or real_shr["attempts"] != 1 or real_shr["accuracy"] != "no evidence":
    sys.exit(f"FAIL AC3 shared-infra full_frac/accuracy wrong: {real_shr}")
print("PASS  AC3  green runs -> no evidence, distinct slices vs attempts, full_frac, seeded vs real separation")

# =============================================================================
# AC4: Committed git evidence (promote) & human <EDIT> miss resolutions
# =============================================================================
_, prom1, _ = run(["bash", "tests/shadow.sh", "promote", "--root", str(repo1)], repo1, needle="SHADOW PROMOTE")
ev_file = repo1 / "docs/cascade/shadow-evidence.jsonl"
if not ev_file.is_file():
    sys.exit("FAIL AC4 promote did not write docs/cascade/shadow-evidence.jsonl")
ev_bytes = ev_file.read_bytes()
ev_rows = [json.loads(l) for l in ev_file.read_text(encoding="utf-8").splitlines() if l.strip()]
if len(ev_rows) != 2 or any(not r.get("valid") for r in ev_rows):
    sys.exit(f"FAIL AC4 promote wrote wrong/invalid rows: {ev_rows}")

# Idempotent second promote
_, prom2, _ = run(["bash", "tests/shadow.sh", "promote", "--root", str(repo1)], repo1, needle="added=0")
if ev_file.read_bytes() != ev_bytes:
    sys.exit("FAIL AC4 second promote changed shadow-evidence.jsonl bytes")

# Delete .cascade/shadow/ completely; --committed-only report still shows exact misses
shutil.rmtree(repo1 / ".cascade/shadow")
_, rep_c_json, _ = run(["bash", "tests/shadow.sh", "report", "--root", str(repo1), "--committed-only", "--json"], repo1)
jc = json.loads(rep_c_json)
if jc["summary"]["valid"] != 2 or jc["summary"]["open_misses"] != 2:
    sys.exit(f"FAIL AC4 committed-only report lost evidence after deleting .cascade/shadow: {jc}")
t802_miss = next(m for m in jc["open_misses"] if m["check"] == "T802")
mid = t802_miss["miss_id"]

# Create reproducing test file
repro = repo1 / "tests/repro_t802.sh"
repro.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
repro.chmod(0o755)
res_file = repo1 / "docs/cascade/shadow-resolutions.md"

# 1. Outside <EDIT> -> ignored, miss stays open
res_file.write_text(f"# Resolutions\n\nMISS_RESOLVED: miss={mid} cause=missing dep test=tests/repro_t802.sh\n", encoding="utf-8")
j_out = json.loads(run(["bash", "tests/shadow.sh", "report", "--root", str(repo1), "--committed-only", "--json"], repo1)[1])
if not any(m["miss_id"] == mid for m in j_out["open_misses"]):
    sys.exit("FAIL AC4 resolution outside <EDIT> closed a miss")

# 2. Inside <EDIT> with nonexistent test -> ignored, miss stays open
res_file.write_text(f"# Resolutions\n\n<EDIT>\nMISS_RESOLVED: miss={mid} cause=missing dep test=tests/nope.sh\n</EDIT>\n", encoding="utf-8")
j_notest = json.loads(run(["bash", "tests/shadow.sh", "report", "--root", str(repo1), "--committed-only", "--json"], repo1)[1])
if not any(m["miss_id"] == mid for m in j_notest["open_misses"]):
    sys.exit("FAIL AC4 resolution with missing test file closed a miss")

# 3. Inside <EDIT> with placeholder cause -> ignored, miss stays open
res_file.write_text(f"# Resolutions\n\n<EDIT>\nMISS_RESOLVED: miss={mid} cause=TODO test=tests/repro_t802.sh\n</EDIT>\n", encoding="utf-8")
j_todo = json.loads(run(["bash", "tests/shadow.sh", "report", "--root", str(repo1), "--committed-only", "--json"], repo1)[1])
if not any(m["miss_id"] == mid for m in j_todo["open_misses"]):
    sys.exit("FAIL AC4 resolution with placeholder cause closed a miss")

# 4. Agent commit trying to add valid <EDIT> resolution -> BLOCKED by pre-commit hook!
res_file.write_text(f"# Resolutions\n\n<EDIT>\nMISS_RESOLVED: miss={mid} cause=added missing helper edge test=tests/repro_t802.sh\n</EDIT>\n", encoding="utf-8")
run(["git", "add", "docs/cascade/shadow-resolutions.md", "docs/cascade/shadow-evidence.jsonl", "tests/repro_t802.sh"], repo1)
_, c_out, c_err = run(["git", "commit", "-qm", "agent forged resolution"], repo1, ok=False)
if "<EDIT>" not in (c_out + c_err):
    sys.exit(f"FAIL AC4 pre-commit did not block agent <EDIT> resolution:\n{c_out}\n{c_err}")

# 5. Human commit (CASCADE_HUMAN=1) succeeds and closes the miss
run(["git", "commit", "-qm", "human resolve miss"], repo1, env={"CASCADE_HUMAN": "1"})
j_res = json.loads(run(["bash", "tests/shadow.sh", "report", "--root", str(repo1), "--committed-only", "--json"], repo1)[1])
if any(m["miss_id"] == mid for m in j_res["open_misses"]):
    sys.exit(f"FAIL AC4 valid human resolution did not close miss {mid}: {j_res}")
if not any(m["miss_id"] == mid for m in j_res["resolved_misses"]):
    sys.exit(f"FAIL AC4 resolved_misses missing {mid}: {j_res}")
print("PASS  AC4  committed git evidence promotion, survival across .cascade delete, human <EDIT> miss resolution")

# =============================================================================
# AC5: Loop verdict parity with shadow on, off, and broken + affected.sh intact
# =============================================================================
repo5 = make_installed_repo("repo5", "s-parity")
(repo5 / "src/app.py").write_text("VAL = 99\n", encoding="utf-8")
set_goal(repo5, "s-parity", ["bash tests/enforcement.sh"])

def run_parity_case(label: str, extra_env: dict, expect_ok: bool):
    rc, out, err = run(["bash", "tests/loop.sh"], repo5, env=extra_env, ok=expect_ok)
    rec = (repo5 / ".cascade/loop-receipt")
    rec_text = rec.read_text(encoding="utf-8") if rec.is_file() else None
    return rc, norm_loop(out + err), rec_text

for case_name, base_env, exp_ok in [
    ("pass", {"T801_SLEEP": "0.01", "T802_OK": "1", "T803_OK": "1"}, True),
    ("fail", {"T801_SLEEP": "0.01", "T802_OK": "0", "T803_OK": "1"}, False),
]:
    on_res = run_parity_case(f"{case_name}/on", {**base_env, "BDD_SHADOW": "on"}, exp_ok)
    off_res = run_parity_case(f"{case_name}/off", {**base_env, "BDD_SHADOW": "off"}, exp_ok)
    if on_res != off_res:
        sys.exit(f"FAIL AC5 {case_name} on vs off differed:\nON={on_res}\nOFF={off_res}")

    # Broken shadow_val.py (syntax/runtime error): compare against BDD_SHADOW=off on the exact same tree
    sv = repo5 / "tests/lib/shadow_val.py"
    orig_sv = sv.read_text(encoding="utf-8")
    try:
        sv.write_text("raise RuntimeError('broken shadow')\n", encoding="utf-8")
        brk_on = run_parity_case(f"{case_name}/broken-py-on", {**base_env, "BDD_SHADOW": "on"}, exp_ok)
        brk_off = run_parity_case(f"{case_name}/broken-py-off", {**base_env, "BDD_SHADOW": "off"}, exp_ok)
        if brk_on != brk_off or brk_on[:2] != off_res[:2]:
            sys.exit(f"FAIL AC5 {case_name} broken shadow_val.py differed from off:\nBRK_ON={brk_on}\nBRK_OFF={brk_off}\nOFF={off_res}")
    finally:
        sv.write_text(orig_sv, encoding="utf-8")

    # Unwritable .cascade/shadow (regular file blocking directory creation)
    sh_path = repo5 / ".cascade/shadow"
    if sh_path.is_dir():
        shutil.rmtree(sh_path)
    elif sh_path.exists():
        sh_path.unlink()
    sh_path.write_text("blocker\n", encoding="utf-8")
    sh_path.chmod(0o444)
    try:
        ro_res = run_parity_case(f"{case_name}/unwritable", {**base_env, "BDD_SHADOW": "on"}, exp_ok)
        if ro_res != off_res:
            sys.exit(f"FAIL AC5 {case_name} unwritable .cascade/shadow differed from off:\nRO={ro_res}\nOFF={off_res}")
    finally:
        sh_path.chmod(0o644)
        sh_path.unlink()

# Verify tests/affected.sh is unaffected and --json schema has all required fields
_, aff_before, _ = run(["bash", "tests/affected.sh"], ROOT)
_, aff_after, _ = run(["bash", "tests/affected.sh"], ROOT)
if aff_before != aff_after:
    sys.exit("FAIL AC5 tests/affected.sh output unstable")
for k in ("selector_version", "categories", "open_misses", "resolved_misses", "invalid", "summary"):
    if k not in j_res:
        sys.exit(f"FAIL AC5 --json report missing key {k}")
print("PASS  AC5  loop verdict/output/receipt identical across shadow on/off/broken-py/unwritable + affected.sh & JSON intact")
PY
