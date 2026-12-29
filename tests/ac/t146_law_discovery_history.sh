#!/usr/bin/env bash
# T146 frozen oracle — offline recurring-risk discovery across distinct completed slices (AC1-AC5).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

python3 -B - "$ROOT" "$TMP" <<'PY'
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(sys.argv[1])
TMP = Path(sys.argv[2])

BASE_ENV = os.environ.copy()
for k in list(BASE_ENV):
    if k.startswith(("GIT_", "CASCADE_")):
        BASE_ENV.pop(k, None)
BASE_ENV.update({
    "GIT_AUTHOR_NAME": "t",
    "GIT_AUTHOR_EMAIL": "t@t",
    "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@t",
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


def tree_and_index_digest(repo: Path) -> str:
    h = hashlib.sha256()
    idx = run(["git", "ls-files", "-s"], repo)[1]
    h.update(b"IDX\0" + idx.encode("utf-8") + b"\n")
    for p in sorted(repo.rglob("*")):
        if ".git" in p.parts or "__pycache__" in p.parts:
            continue
        if p.is_file():
            h.update(p.relative_to(repo).as_posix().encode("utf-8") + b"\0" + p.read_bytes() + b"\n")
    return h.hexdigest()


def set_hop(repo: Path, hop: str, stage: str, slug: str, msg: str) -> str:
    (repo / "docs/cascade/hop-state.md").write_text(
        f"# Hop state\n\nCURRENT_HOP: {hop}\nCURRENT_STAGE: {stage}\nCURRENT_SLICE: {slug}\n",
        encoding="utf-8",
    )
    run(["git", "add", "docs/cascade/hop-state.md"], repo)
    run(["git", "commit", "--no-verify", "-qm", msg], repo, env={"CASCADE_HUMAN": "1"})
    return run(["git", "rev-parse", "HEAD"], repo)[1].strip()


def write_review(repo: Path, slug: str, findings: list[dict], laws_list=None, interaction="Interaction analyzed.", verdict=None, examined=None):
    v = verdict or ("proposed" if findings else "clear")
    obj = {
        "version": 1,
        "slice": slug,
        "phase": "design",
        "examined": examined or ["src/ledger.py:1"],
        "laws": laws_list or [],
        "interaction": interaction,
        "verdict": v,
        "reason": "Design review recorded.",
        "findings": findings,
    }
    p = repo / f"docs/cascade/05b-{slug}.md"
    p.write_text(f"# Spec {slug}\n\n## Law discovery\n```json\n{json.dumps(obj, indent=2)}\n```\n", encoding="utf-8")


def finding(subject: str, prop: str, severity: str, ev: list[str], seq: str = "step1 -> step2", imp: str = "double charge"):
    return {
        "subject": subject,
        "severity": severity,
        "property": prop,
        "sequence": seq,
        "impact": imp,
        "evidence": ev,
        "check": "true",
        "twin": "false",
    }


def compute_group_and_digest(repo: Path, slug: str, f_item: dict) -> tuple[str, str]:
    code = (
        "import json, os, sys\n"
        "os.chdir(sys.argv[1])\n"
        "sys.path.insert(0, 'tests/lib')\n"
        "import discovery\n"
        "snap = discovery.Snapshot('HEAD')\n"
        "slug, item = sys.argv[2], json.loads(sys.argv[3])\n"
        "row = discovery.section(snap.read(f'docs/cascade/05b-{slug}.md'))\n"
        "g = discovery.finding_group(item)\n"
        "d = discovery.finding_digest(discovery.finding_payload(snap, slug, row, item))\n"
        "print(json.dumps([g, d]))\n"
    )
    _, out, _ = run([sys.executable, "-B", "-c", code, str(repo), slug, json.dumps(f_item)], repo)
    g, d = json.loads(out)
    return g, d


# Build an installed repository with rich, deterministic multi-slice history
REPO = TMP / "repo"
REPO.mkdir(parents=True)
run(["git", "init", "-q"], REPO)
run(["git", "symbolic-ref", "HEAD", "refs/heads/main"], REPO)
run(["bash", str(ROOT / "install.sh"), "--no-plugin", str(REPO)], REPO)

TRAP_FILE = TMP / "trap_should_never_exist"
(REPO / "src").mkdir(exist_ok=True)
(REPO / "src/ledger.py").write_text("# state:pending event:debit\nDEBIT = 1\n", encoding="utf-8")
(REPO / "src/busy.py").write_text("RATE = 1\nAUTH = 1\n", encoding="utf-8")
(REPO / "src/wallet.py").write_text("BAL = 0\n", encoding="utf-8")
(REPO / "src/cache.py").write_text("TTL = 60\n", encoding="utf-8")
(REPO / "src/lock.py").write_text("# transition: acquire without explicit labels\nLOCK = 0\n", encoding="utf-8")
(REPO / "tests/test_shared.sh").write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
(REPO / "tests/test_shared.sh").chmod(0o755)

# Envelope with in-force D1 whose commands touch TRAP_FILE if ever executed (AC4 offline no-exec proof!)
(REPO / "docs/cascade/envelope.md").write_text(
    "# Envelope\n\n## Laws\n\n<EDIT>\n"
    "### D1 — balance MUST stay non-negative\n"
    f"check:  touch {TRAP_FILE}\n"
    f"break:  touch {TRAP_FILE} && false\n"
    "reason: REMOVED_GUARD — dropped check\n"
    "path:   src/wallet.py\n"
    "tier:   all\n"
    "</EDIT>\n",
    encoding="utf-8",
)
(REPO / "docs/cascade/lessons.md").write_text(
    '# Lessons\n\n<EDIT>\nLESSON L1: stop_guard NOEDGE "GENERATE" | scope: GENERATE | since: 2026-01-01 | do: end with edge line\n</EDIT>\n',
    encoding="utf-8",
)
(REPO / "docs/cascade/regress.md").write_text(
    "# Regress\n\n"
    "### s-dup-1\n"
    "REGRESS: bash tests/test_shared.sh\n"
    f"REGRESS: touch {TRAP_FILE}\n\n"
    "### s-dup-2\n"
    "REGRESS: bash tests/test_shared.sh\n",
    encoding="utf-8",
)
(REPO / "docs/cascade/hop-state.md").write_text("# Hop\n\nCURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n", encoding="utf-8")
run(["git", "add", "-A"], REPO)
run(["git", "commit", "--no-verify", "-qm", "init"], REPO, env={"CASCADE_HUMAN": "1"})


def complete_slice(slug: str, edits: dict[str, str], findings: list[dict], *, sendbacks: int = 0, mutants: str = "", interaction: str = "Interaction analyzed."):
    set_hop(REPO, "GENERATE", "05b", slug, f"open GENERATE {slug}")
    write_review(REPO, slug, findings, interaction=interaction, examined=[next(iter(edits)) + ":1"] if edits else ["src/ledger.py:1"])
    run(["git", "add", f"docs/cascade/05b-{slug}.md"], REPO)
    run(["git", "commit", "--no-verify", "-qm", f"gen {slug}"], REPO)
    set_hop(REPO, "EXECUTE", "05b", slug, f"open EXECUTE {slug}")
    for attempt in range(sendbacks + 1):
        for rel, content in edits.items():
            (REPO / rel).write_text(content + f"# attempt {attempt}\n", encoding="utf-8")
        if mutants and attempt == sendbacks:
            (REPO / f"docs/cascade/05b-{slug}-mutants.md").write_text(mutants, encoding="utf-8")
        run(["git", "add", "-A"], REPO)
        run(["git", "commit", "--no-verify", "-qm", f"work {slug} attempt {attempt}"], REPO)
        if attempt < sendbacks:
            set_hop(REPO, "GENERATE", "05b", slug, f"cascade: send back {slug} attempt {attempt}")
            set_hop(REPO, "EXECUTE", "05b", slug, f"reopen EXECUTE {slug} attempt {attempt + 1}")
    set_hop(REPO, "NONE", "", "", f"accept {slug}")


# 1. Three attempts (2 send-backs) in ONE slice -> must count as 1 distinct slice!
f_retry = finding("billing:refund", "refund must not exceed debit", "critical", ["src/ledger.py:1"])
complete_slice("s-retry-only", {"src/ledger.py": "# state:pending event:debit\nDEBIT = 2\n"}, [f_retry], sendbacks=2)

# 2. Two completed slices sharing critical property + unrelated properties in busy.py + survivor ref + state:pending event:debit
f_dup = finding("ledger:debit", "debit must be idempotent", "critical", ["src/ledger.py:1"], seq="state:pending event:debit -> retry")
f_busy1 = finding("busy:rate", "rate limit must cap burst", "advisory", ["src/busy.py:1"])
f_busy2 = finding("busy:auth", "token must be signed", "advisory", ["src/busy.py:2"])
complete_slice(
    "s-dup-1",
    {"src/ledger.py": "# state:pending event:debit\nDEBIT = 3\n", "src/busy.py": "RATE = 2\nAUTH = 1\n"},
    [f_dup, f_busy1],
    mutants="# Mutants\n\n| deadbeef | equivalent harmless log order |\n",
)
complete_slice(
    "s-dup-2",
    {"src/ledger.py": "# state:pending event:debit\nDEBIT = 4\n", "src/busy.py": "RATE = 2\nAUTH = 2\n"},
    [f_dup, f_busy2],
)

# 3. Covered group (2 slices, linked to active D1) -> OUT of ACTION
f_cov = finding("wallet:balance", "balance must stay non-negative", "critical", ["src/wallet.py:1"])
complete_slice("s-cov-1", {"src/wallet.py": "BAL = 1\n"}, [f_cov])
complete_slice("s-cov-2", {"src/wallet.py": "BAL = 2\n"}, [f_cov])

# 4. Unchanged dismissed group (2 slices, both declined) -> OUT of ACTION
f_dec = finding("cache:ttl", "cache entry expires cleanly", "advisory", ["src/cache.py:1"])
complete_slice("s-dec-1", {"src/cache.py": "TTL = 30\n"}, [f_dec])
complete_slice("s-dec-2", {"src/cache.py": "TTL = 45\n"}, [f_dec])

# 5. Reopened group (s-reop-1 declined, s-reop-2 adds new unresolved evidence!) + unlabeled transition in src/lock.py
f_reop1 = finding("retry:lock", "lock must release on error", "advisory", ["src/lock.py:1"], seq="transition: acquire without labels")
f_reop2 = finding("retry:lock", "lock must release on error", "advisory", ["src/lock.py:2"], seq="transition: retry path leaks lock")
complete_slice("s-reop-1", {"src/lock.py": "# transition: acquire\nLOCK = 1\n"}, [f_reop1])
complete_slice("s-reop-2", {"src/lock.py": "# transition: retry\nLOCK = 2\n"}, [f_reop2])

# 6. Incompatible historical decisions group (s-inc-1 declined, s-inc-2 link_law D1)
f_inc1 = finding("audit:mode", "audit log must stay immutable", "advisory", ["src/wallet.py:1"])
f_inc2 = finding("audit:mode", "audit log must stay immutable", "advisory", ["src/wallet.py:1"], imp="audit tamper")
complete_slice("s-inc-1", {"src/wallet.py": "BAL = 3\n"}, [f_inc1])
complete_slice("s-inc-2", {"src/wallet.py": "BAL = 4\n"}, [f_inc2])

# 7. Open in-progress slice (NEVER accepted -> must NOT count as completed slice!)
set_hop(REPO, "GENERATE", "05b", "s-in-progress", "open s-in-progress")
write_review(REPO, "s-in-progress", [f_retry], examined=["src/ledger.py:1"])
run(["git", "add", "docs/cascade/05b-s-in-progress.md"], REPO)
run(["git", "commit", "--no-verify", "-qm", "gen s-in-progress"], REPO)
set_hop(REPO, "EXECUTE", "05b", "s-in-progress", "exec s-in-progress")

# Write committed human decisions for covered, dismissed, reopened (only s-reop-1!), and incompatible-decisions
g_cov, d_cov1 = compute_group_and_digest(REPO, "s-cov-1", f_cov)
_, d_cov2 = compute_group_and_digest(REPO, "s-cov-2", f_cov)
g_dec, d_dec1 = compute_group_and_digest(REPO, "s-dec-1", f_dec)
_, d_dec2 = compute_group_and_digest(REPO, "s-dec-2", f_dec)
g_reop, d_reop1 = compute_group_and_digest(REPO, "s-reop-1", f_reop1)
g_inc, d_inc1 = compute_group_and_digest(REPO, "s-inc-1", f_inc1)
_, d_inc2 = compute_group_and_digest(REPO, "s-inc-2", f_inc2)

decs = [
    {"version": 1, "id": "DEC-1", "group": g_cov, "digest": d_cov1, "scope": "s-cov-1", "action": "link_law", "law": "D1", "reason": "Covered by D1.", "date": "2026-12-28", "supersedes": ""},
    {"version": 1, "id": "DEC-2", "group": g_cov, "digest": d_cov2, "scope": "s-cov-2", "action": "link_law", "law": "D1", "reason": "Covered by D1.", "date": "2026-12-28", "supersedes": ""},
    {"version": 1, "id": "DEC-3", "group": g_dec, "digest": d_dec1, "scope": "s-dec-1", "action": "decline", "law": "", "reason": "Accepted cache behavior.", "date": "2026-12-28", "supersedes": ""},
    {"version": 1, "id": "DEC-4", "group": g_dec, "digest": d_dec2, "scope": "s-dec-2", "action": "decline", "law": "", "reason": "Accepted cache behavior.", "date": "2026-12-28", "supersedes": ""},
    {"version": 1, "id": "DEC-5", "group": g_reop, "digest": d_reop1, "scope": "s-reop-1", "action": "decline", "law": "", "reason": "Initially deferred.", "date": "2026-12-28", "supersedes": ""},
    {"version": 1, "id": "DEC-6", "group": g_inc, "digest": d_inc1, "scope": "s-inc-1", "action": "decline", "law": "", "reason": "Declined in s-inc-1.", "date": "2026-12-28", "supersedes": ""},
    {"version": 1, "id": "DEC-7", "group": g_inc, "digest": d_inc2, "scope": "s-inc-2", "action": "link_law", "law": "D1", "reason": "Linked in s-inc-2.", "date": "2026-12-28", "supersedes": ""},
]
dec_lines = "\n".join("DECISION: " + json.dumps(d, sort_keys=True) for d in decs)
(REPO / "docs/cascade/discovery-decisions.md").write_text(f"# Decisions\n\n<EDIT>\n{dec_lines}\n</EDIT>\n", encoding="utf-8")
run(["git", "add", "docs/cascade/discovery-decisions.md"], REPO)
run(["git", "commit", "--no-verify", "-qm", "human commit decisions"], REPO, env={"CASCADE_HUMAN": "1"})

# =============================================================================
# AC1: Retries count once, 2 slices qualify, busy-file properties stay separate,
#      open slice excluded, process lessons separated
# =============================================================================
_, txt2, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2"], REPO)
_, js2_raw, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2", "--json"], REPO)
j2 = json.loads(js2_raw)

# s-retry-only (3 attempts in 1 slice + open s-in-progress) MUST NOT qualify at --min 2!
all_prop_subjects = [g["subject"] for g in j2["actionable"] + j2["covered"] + j2["dismissed"]]
if "billing:refund" in all_prop_subjects:
    sys.exit(f"FAIL AC1 3 attempts in 1 slice (or open slice) falsely qualified at --min 2: {j2}")

# At --min 1, billing:refund appears with slice_count==1 (ONLY s-retry-only, NOT s-in-progress) and links send-backs!
j1 = json.loads(run(["bash", "tests/discovery.sh", "history", "--min", "1", "--json"], REPO)[1])
br = next((g for g in j1["actionable"] if g["subject"] == "billing:refund"), None)
if not br or br["slice_count"] != 1 or br["distinct_slices"] != ["s-retry-only"] or len(br["sendback_refs"]) < 2:
    sys.exit(f"FAIL AC1 billing:refund at --min 1 wrong slices/sendbacks: {br}")

# Unrelated properties in src/busy.py stay strictly separate (each slice_count==1, neither in --min 2 properties!)
if "busy:rate" in all_prop_subjects or "busy:auth" in all_prop_subjects:
    sys.exit(f"FAIL AC1 unrelated properties in busy.py were wrongly merged: {all_prop_subjects}")
busy_props = [g for g in j1["actionable"] if g["subject"] in ("busy:rate", "busy:auth")]
if len(busy_props) != 2 or any(g["slice_count"] != 1 for g in busy_props):
    sys.exit(f"FAIL AC1 busy.py properties not separate at --min 1: {busy_props}")

# ledger:debit qualifies at --min 2 with 2 distinct slices, regress refs, survivor ref, revisions, locations
ld = next((g for g in j2["actionable"] if g["subject"] == "ledger:debit"), None)
if not ld or ld["slice_count"] != 2 or ld["distinct_slices"] != ["s-dup-1", "s-dup-2"] or ld["status"] != "unresolved":
    sys.exit(f"FAIL AC1 ledger:debit missing or wrong: {ld}")
if not ld["revisions"] or not ld["locations"] or not ld["regression_refs"] or "deadbeef" not in " ".join(ld["survivor_refs"]):
    sys.exit(f"FAIL AC1 ledger:debit missing joined evidence (revisions/locations/regress/survivors): {ld}")
if j2["summary"]["process_lessons_excluded"] < 1:
    sys.exit(f"FAIL AC1 process lessons not tracked separately: {j2['summary']}")
print("PASS  AC1  3 attempts count once, 2 slices qualify with joined evidence, busy.py properties separate, open slice & lessons excluded")

# =============================================================================
# AC2: Covered & dismissed out of ACTION, reopened in ACTION, ranking & concrete question
# =============================================================================
act_subjs = [g["subject"] for g in j2["actionable"]]
cov_subjs = [g["subject"] for g in j2["covered"]]
dis_subjs = [g["subject"] for g in j2["dismissed"]]
if "wallet:balance" in act_subjs or "wallet:balance" not in cov_subjs:
    sys.exit(f"FAIL AC2 covered wallet:balance wrong bucket: act={act_subjs} cov={cov_subjs}")
if "cache:ttl" in act_subjs or "cache:ttl" not in dis_subjs:
    sys.exit(f"FAIL AC2 dismissed cache:ttl wrong bucket: act={act_subjs} dis={dis_subjs}")
reop = next((g for g in j2["actionable"] if g["subject"] == "retry:lock"), None)
if not reop or reop["status"] != "reopened":
    sys.exit(f"FAIL AC2 retry:lock with new evidence did not reopen into ACTION: {j2['actionable']}")

# Critical (ledger:debit) must rank before advisory (retry:lock)
if act_subjs.index("ledger:debit") > act_subjs.index("retry:lock"):
    sys.exit(f"FAIL AC2 ranking wrong (expected critical before advisory): {act_subjs}")

# Every printed actionable group has revisions, locations, features, coverage, and concrete question
for g in j2["actionable"]:
    if not g.get("question") or not g.get("revisions") or not g.get("locations") or not g.get("affected_features") or "coverage" not in g:
        sys.exit(f"FAIL AC2 group missing required metadata: {g}")
if "ACTION  " not in txt2 or "COVERED  " not in txt2 or "DISMISSED  " not in txt2 or "question:" not in txt2:
    sys.exit(f"FAIL AC2 text output missing required sections:\n{txt2}")
print("PASS  AC2  covered/dismissed separated from ACTION, new evidence reopens, deterministic ranking & metadata verified")

# =============================================================================
# AC3: Advisory leads (shared-file, repeated-test-target, state-pair explicit vs unknown, incompatible-decisions)
# =============================================================================
leads = j2["leads"]
lead_types = {l["lead_type"] for l in leads}
for want_lt in ("shared-file", "repeated-test-target", "unpaired-state-transition", "incompatible-decisions"):
    if want_lt not in lead_types:
        sys.exit(f"FAIL AC3 missing lead type {want_lt} in {leads}")
if not any(l["lead_type"] == "shared-file" and "src/busy.py" in l["target"] for l in leads):
    sys.exit(f"FAIL AC3 shared-file lead missing src/busy.py: {leads}")
state_leads = [l for l in leads if l["lead_type"] == "unpaired-state-transition"]
if not any(l.get("state_label") == "pending" and l.get("event_label") == "debit" for l in state_leads):
    sys.exit(f"FAIL AC3 explicit state/event labels not preserved: {state_leads}")
if not any(l.get("state_label") == "unknown" or l.get("event_label") == "unknown" for l in state_leads):
    sys.exit(f"FAIL AC3 absent state/event labels not reported as unknown: {state_leads}")
if "LEAD  " not in txt2 or "lead only (not proof)" not in txt2:
    sys.exit(f"FAIL AC3 text output missing LEAD section or lead-only disclaimer:\n{txt2}")
print("PASS  AC3  shared-file, repeated-test-target, explicit vs unknown state/event leads & incompatible decisions verified")

# =============================================================================
# AC4: Shallow history visibly incomplete, byte-identical with/without local logs,
#      zero index/worktree writes, offline (trap command never executed!)
# =============================================================================
if TRAP_FILE.exists():
    sys.exit("FAIL AC4 offline invariant violated: law/regress command was executed!")

# With vs without .cascade/decisions.log -> byte-identical output!
(REPO / ".cascade").mkdir(exist_ok=True)
(REPO / ".cascade/decisions.log").write_text("2026-12-28T00:00:00Z  stop_guard  NOEDGE  noisy local log  src=agent\n", encoding="utf-8")
_, out_with_log, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2"], REPO)
(REPO / ".cascade/decisions.log").unlink()
_, out_no_log, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2"], REPO)
if out_with_log != out_no_log:
    sys.exit("FAIL AC4 output differed with vs without local .cascade/decisions.log!")

# Zero writes to index or working tree
h_before = tree_and_index_digest(REPO)
run(["bash", "tests/discovery.sh", "history", "--min", "2"], REPO)
if tree_and_index_digest(REPO) != h_before:
    sys.exit("FAIL AC4 history modified index or working tree!")

# Shallow clone -> visibly incomplete
SHALLOW = TMP / "shallow"
run(["git", "clone", "--depth", "1", f"file://{REPO}", str(SHALLOW)], TMP)
_, sh_txt, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2"], SHALLOW)
sh_j = json.loads(run(["bash", "tests/discovery.sh", "history", "--min", "2", "--json"], SHALLOW)[1])
if "complete=false" not in sh_txt or sh_j["history_status"]["complete"] is not False or "shallow-repository" not in sh_j["history_status"]["reasons"]:
    sys.exit(f"FAIL AC4 shallow clone not visibly marked incomplete:\n{sh_txt}\n{sh_j}")
if TRAP_FILE.exists():
    sys.exit("FAIL AC4 trap command executed during shallow run!")
print("PASS  AC4  shallow history visibly incomplete, byte-identical with/without local logs, zero writes, strictly offline")

# =============================================================================
# AC5: --json schema, --min validation, live pack repo determinism
# =============================================================================
for k in ("version", "history_status", "actionable", "covered", "dismissed", "leads", "summary"):
    if k not in j2:
        sys.exit(f"FAIL AC5 --json missing key {k}")
run(["bash", "tests/discovery.sh", "history", "--min", "0"], REPO, ok=False)
run(["bash", "tests/discovery.sh", "history", "--bogus"], REPO, ok=False)

_, live1, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2"], ROOT)
_, live2, _ = run(["bash", "tests/discovery.sh", "history", "--min", "2"], ROOT)
if live1 != live2 or "HISTORY_SUMMARY" not in live1:
    sys.exit("FAIL AC5 live pack repo history output unstable or missing HISTORY_SUMMARY")
print("PASS  AC5  --json schema, invalid flag rejection, and live pack repo determinism verified")
PY
