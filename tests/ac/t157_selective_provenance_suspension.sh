#!/usr/bin/env bash
# Frozen t157 acceptance oracle. Snapshot the lightweight T153 installed-pack fixture
# here so subsequent edits to T153 cannot silently change the oracle.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_HOPSTATE CASCADE_ENVELOPE
export PYTHONDONTWRITEBYTECODE=1
unset PYTHONOPTIMIZE
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

BASE="$TMP/base"
mkdir -p "$BASE"
( cd "$BASE" && git init -q && git config user.name test && git config user.email test@example.com )
HOME="$TMP/nohome" bash "$ROOT/install.sh" --no-plugin "$BASE" >/dev/null 2>&1 || {
  echo "FAIL  setup  install.sh --no-plugin failed"; exit 1
}

python3 -B - "$ROOT" "$BASE" "$TMP" <<'PY'
import hashlib, json, os, re, shutil, subprocess, sys
from pathlib import Path

ROOT, BASE, TMP = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
fail = 0

def report(ac, ok, msg, detail=""):
    global fail
    if ok:
        print(f"PASS  {ac}  {msg}")
    else:
        print(f"FAIL  {ac}  {msg}")
        if detail:
            for ln in str(detail).splitlines()[:25]:
                print(f"        {ln}")
        fail = 1

def run(cmd, cwd, env=None, stdin=None):
    e = os.environ.copy()
    for k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR", "BDD_SELECTIVE_EDGE", "BDD_FORCE_FULL", "CASCADE_HUMAN", "BDD_MUTANT_RUN"):
        e.pop(k, None)
    if env:
        e.update(env)
    return subprocess.run(cmd, cwd=str(cwd), env=e, input=stdin, text=True, capture_output=True)

def wfile(repo, rel, content, exe=False):
    p = Path(repo) / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(content, encoding="utf-8")
    if exe:
        p.chmod(0o755)
    return p


def checked(cmd, repo, **kwargs):
    p = run(cmd, repo, **kwargs)
    assert p.returncode == 0, (cmd, p.stdout[-800:], p.stderr[-800:])
    return p.stdout.strip()

def gcommit(repo, msg):
    # Synthetic history, including invalid activation states, lives only in new temp repositories.
    assert TMP in repo.parents
    checked(["git", "add", "-A"], repo)
    return run(["git", "commit", "-q", "-m", msg], repo)

def mk_targeted_repo(name):
    """Build a lightweight installed product repo with valid T150/T151/T152 schemas (C1)."""
    dst = TMP / name
    shutil.copytree(BASE, dst, ignore=shutil.ignore_patterns(".git"))
    checked(["git","init","-q"], dst)
    checked(["git","config","user.name","fixture"], dst)
    checked(["git","config","user.email","fixture@example.com"], dst)
    wfile(dst, "src/pay.py", "def debit(x):\n    return x\n")
    wfile(dst, "src/other.py", "def other():\n    return 1\n")
    wfile(dst, "src/third.py", "def third():\n    return 2\n")
    wfile(dst, "tests/ac_pay.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_ac_pay\"\npython3 -c 'import sys; sys.path.insert(0,\"src\"); import pay; assert pay.debit(1) >= 1'\n", exe=True)
    wfile(dst, "tests/reg_pay.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_pay\"\ntest -f src/pay.py\n", exe=True)
    wfile(dst, "tests/reg_other.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_other\"\ntest -f src/other.py\n", exe=True)
    wfile(dst, "tests/law_d1.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_law_d1\"\ntest -f src/pay.py\n", exe=True)

    # Splice 3 lightweight checks into the installed enforcement.sh right at `# ---- T8` so the real T153 preamble runs!
    orig_enf = (dst / "tests/enforcement.sh").read_text(encoding="utf-8")
    m_hdr = re.search(r"(?m)^# ---- T8\b", orig_enf)
    assert m_hdr, "enforcement.sh missing # ---- T8 header"
    preamble = orig_enf[: m_hdr.start()]
    light_blocks = (
        "# ---- T901  pay check --------------------------------------------------------\n"
        "echo ran >> \"$ROOT/.sent_t901\"\n"
        "ok=1; test -f \"$ROOT/src/pay.py\" || ok=0\n"
        "t T901 \"$ok\" \"pay check\"\n\n"
        "# ---- T902  other check ------------------------------------------------------\n"
        "echo ran >> \"$ROOT/.sent_t902\"\n"
        "ok=1; test -f \"$ROOT/src/other.py\" || ok=0\n"
        "t T902 \"$ok\" \"other check\"\n\n"
        "# ---- T903  third check ------------------------------------------------------\n"
        "echo ran >> \"$ROOT/.sent_t903\"\n"
        "ok=1; test -f \"$ROOT/src/third.py\" || ok=0\n"
        "t T903 \"$ok\" \"third check\"\n\n"
        "if [[ \"$fail\" -ne 0 ]]; then _enf_finish; exit 1; fi\n"
        "_enf_finish\n"
        "echo \"PASS: I18 T901-T903 enforced\"\n"
    )
    wfile(dst, "tests/enforcement.sh", preamble + light_blocks, exe=True)

    # Exact T150 select_deps.json schema (C1a): enforcement + regress dicts with complete/deps!
    deps = {
        "version": 1,
        "header_deps": ["tests/lib/cascade.sh", "tests/lib/telemetry.py"],
        "helpers": {},
        "shared_groups": [],
        "install_payload": [],
        "enforcement": {
            "T901": {"complete": True, "deps": ["src/pay.py"], "after": []},
            "T902": {"complete": True, "deps": ["src/other.py"], "after": []},
            "T903": {"complete": True, "deps": ["src/third.py"], "after": []},
        },
        "regress": {
            "bash tests/reg_pay.sh": {"complete": True, "entry": "tests/reg_pay.sh", "deps": ["tests/reg_pay.sh", "src/pay.py"]},
            "bash tests/reg_other.sh": {"complete": True, "entry": "tests/reg_other.sh", "deps": ["tests/reg_other.sh", "src/other.py"]},
        },
    }
    wfile(dst, "tests/lib/select_deps.json", json.dumps(deps, indent=2) + "\n")
    wfile(dst, "docs/cascade/regress.md", "# Regression suite\n\nREGRESS: bash tests/reg_pay.sh\nREGRESS: bash tests/reg_other.sh\n")
    wfile(
        dst,
        "docs/cascade/envelope.md",
        "# Envelope\n\n## Laws\n\n<EDIT>\n"
        "### D1 — pay file must exist\n"
        "check:  bash tests/law_d1.sh\n"
        "break:  test -f src/missing_d1\n"
        "reason: REMOVED_GUARD — guard removed\n"
        "path:   src/pay.py\n"
        "tier:   all\n"
        "</EDIT>\n",
    )
    wfile(dst, "docs/cascade/hop-state.md", "# Hop state\n\n```\nCURRENT_HOP: NONE\nCURRENT_STAGE: 00\nCURRENT_SLICE:\n```\n")
    wfile(dst, "docs/cascade/03-prd.md", "# PRD\n- P0-1: pay works\n")
    wfile(dst, "docs/cascade/10-audit.md", "# 10 Audit\n\n| ID | Spec claim | Evidence | Primary status | Also-violates | Send back to stage | Notes |\n|---|---|---|---|---|---|---|\n| D1 | pay file must exist | path: src/pay.py test: bash tests/law_d1.sh | IMPLEMENTED | - | - | ok |\n| P0-1 | pay works | path: src/pay.py test: bash tests/ac_pay.sh | IMPLEMENTED | - | - | ok |\n")

    gi = (dst / ".gitignore").read_text(encoding="utf-8")
    wfile(dst, ".gitignore", gi.rstrip("\n") + "\n.sent_*\n")

    assert gcommit(dst, "init base product").returncode == 0
    sv = run(["python3", "-B", "tests/lib/shadow_val.py", "selector-version", "--root", str(dst)], dst).stdout.strip()
    head0 = run(["git", "rev-parse", "HEAD"], dst).stdout.strip()
    # Exact T151/T155 shadow-evidence.jsonl schema (10 distinct representative slices with full kinds & selected hits)
    ev_rows = [
        {
            "observation_id": f"obs-real-{i:02d}",
            "run_id": f"loop-seed-{i:02d}",
            "matched_runs": [f"enf-seed-{i:02d}", f"reg-seed-{i:02d}"],
            "slice": f"prior-slice-{i:02d}",
            "commit": head0,
            "worktree_fp": "0" * 64,
            "selector_version": sv,
            "category": "isolated-product",
            "source": "real",
            "valid": True,
            "green_run": False,
            "kinds": ["enforcement", "regress"],
            "expected_kinds": ["enforcement", "regress"],
            "excluded_count": 2,
            "failed_checks": [{"kind": "enforcement", "id": "T901", "predicted_status": "selected", "reason_type": "direct", "dur_ms": 10}],
            "hits": 1,
            "misses": [],
            "excluded_ms": 1200,
            "all_selected": False,
            "recorded_at": "2026-01-01T00:00:00Z",
        }
        for i in range(1, 11)
    ]
    ev_text = "".join(json.dumps(r, sort_keys=True) + "\n" for r in ev_rows)
    wfile(dst, "docs/cascade/shadow-evidence.jsonl", ev_text)
    assert gcommit(dst, "commit shadow evidence").returncode == 0
    ev_digest = hashlib.sha256(ev_text.encode("utf-8")).hexdigest()
    return dst, ev_digest, sv

def open_isolated_hop(repo, slug="pay-fix", edit_file="src/pay.py", edit_val=1):
    wfile(repo, "docs/cascade/hop-state.md", f"# Hop state\n\n```\nCURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n```\n")
    wfile(repo, f"docs/cascade/plans/05b-{slug}.md", f"# Plan — 05b {slug}\n\n## In scope this execute\n\n- `{edit_file}`\n")
    wfile(repo, f"docs/cascade/05b-{slug}.md", f"# Spec — 05b {slug}\n")
    r_or = run(["bash", "tests/oracle.sh", "--write", "--run", "bash tests/ac_pay.sh", "tests/ac_pay.sh"], repo)
    assert r_or.returncode == 0, r_or.stdout + r_or.stderr
    assert gcommit(repo, f"generate {slug}").returncode == 0
    wfile(repo, "docs/cascade/hop-state.md", f"# Hop state\n\n```\nCURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n```\n")
    wfile(
        repo,
        "docs/cascade/goal.md",
        f"GOAL_STAGE: 05b\nGOAL_SLICE: {slug}\n"
        "VALIDATOR: bash tests/ac_pay.sh\n"
        "VALIDATOR: bash tests/law_d1.sh\n"
        "VALIDATOR: bash tests/enforcement.sh\n"
        "VALIDATOR: bash tests/regress.sh\n",
    )
    assert gcommit(repo, f"open execute {slug}").returncode == 0
    # Distinct content per edit_val so repeated hops never create an empty commit (C1c)!
    if edit_file == "src/pay.py":
        wfile(repo, edit_file, f"def debit(x):\n    return x + {edit_val}\n")
    else:
        wfile(repo, edit_file, f"def other():\n    return {edit_val}\n")
    assert gcommit(repo, f"isolated edit {edit_file} ({edit_val})").returncode == 0

def close_hop(repo, slug="pay-fix"):
    wfile(repo, "docs/cascade/hop-state.md", "# Hop state\n\n```\nCURRENT_HOP: NONE\nCURRENT_STAGE: 00\nCURRENT_SLICE:\n```\n")
    assert gcommit(repo, f"close hop {slug}").returncode == 0


SIG = "docs/cascade/selective-acceptance.md"
REC = ".cascade/loop-receipt"
HIST = ".cascade/selective-history.jsonl"
SUSP = ".cascade/selective-suspensions.jsonl"
CLI = ["bash", "tests/selective.sh"]
assert not (ROOT / SIG).exists()
seed, digest, _ = mk_targeted_repo("seed")
line = f"SELECTIVE_ACCEPT: id=SA-1 category=isolated-product evidence_digest={digest} expires=2099-12-31"

def copy(src, name):
    return Path(shutil.copytree(src, TMP / name))

def commit(repo, msg):
    c = gcommit(repo, msg)
    assert not c.returncode, c.stderr
    return checked(["git", "rev-parse", "HEAD"], repo)

def activate(repo, *lines):
    wfile(repo, SIG, "# Activation\n<EDIT>\n" + "\n".join(lines) + "\n</EDIT>\n")
    return commit(repo, "activation")

def evaluate(repo):
    return json.loads(checked(CLI + ["evaluate", "--json"], repo))

def loop(repo):
    return run(["bash", "tests/loop.sh"], repo, {"BDD_LOOP_CACHE":"off"})

def receipt(repo):
    return (repo / REC).read_text() if (repo / REC).is_file() else ""

def rows(repo, rel):
    return [json.loads(s) for s in (repo / rel).read_text().splitlines() if s] if (repo / rel).is_file() else []

def cosmetic(repo):
    p = repo / SIG
    p.write_text("# Note\n" + p.read_text())
    return commit(repo, "cosmetic")

# AC1. Dedicated idle activation is the control. Only the history differs.
good = copy(seed, "good")
origin = activate(good, line)
cosmetic(good)
checked(CLI + ["verify"], good)
open_isolated_hop(good)
dec = evaluate(good)
assert dec["mode"] == "targeted", dec
for case in ("mixed", "open", "second", "category", "digest", "expires", "readd"):
    r = copy(seed, case)
    if case == "open":
        open_isolated_hop(r)
    if case in ("category", "digest", "expires", "readd"):
        old = {"category":line.replace("isolated-product","docs-only"),
               "digest":line.replace(digest,"a"*64), "expires":line.replace("2099","2098")}.get(case,line)
        activate(r, old)
        if case == "readd":
            (r / SIG).unlink()
            commit(r,"revoke")
    if case != "open":
        wfile(r,"src/stray.py","x=1\n")
    extra = line.replace("SA-1","SA-X").replace("isolated-product","docs-only")
    bad = activate(r, extra if case == "second" else line)
    if case == "second":
        activate(r, extra, line)
    cosmetic(r)
    if case != "open":
        open_isolated_hop(r)
    for args in ([], ["--base", bad]):
        p = run(CLI + ["verify"] + args,r)
        report("AC1",p.returncode == 1 and "unverified-activation-commit" in p.stdout+p.stderr,
               f"{case} origin refused {args}",p.stdout+p.stderr)
    e = evaluate(r)
    report("AC1",e["mode"]=="full" and "unverified-activation-commit" in e["reasons"],case+" local fallback",e)

# AC2. Exercise the installed pre-commit, isolating the selective diff from all other Git calls.
guard = copy(seed,"hooks")
hook = ["bash",".githooks/pre-commit"]
wfile(guard,"docs/cascade/envelope.md",(guard/"docs/cascade/envelope.md").read_text()+"\n# cosmetic\n")
checked(["git","add","docs/cascade/envelope.md"],guard)
checked(hook,guard)
git_bin = shutil.which("git")
wrapper = wfile(TMP,"bin/git",f'''#!/bin/sh
case "$*" in
  *"diff --cached"*"docs/cascade/selective-acceptance.md"*) touch "$MARK"; exit 71 ;;
esac
exec "{git_bin}" "$@"
''',True)
mark = TMP/"injected"
err = run(hook,guard,{"PATH":str(wrapper.parent)+os.pathsep+os.environ["PATH"],"MARK":str(mark)})
assert mark.exists(), "diff failure was not injected"
report("AC2",err.returncode!=0 and "selective" in (err.stdout+err.stderr).lower(),"cached diff error refused",err.stderr)
(guard/"tests/lib/selective.py").unlink()
err = run(hook,guard)
report("AC2",err.returncode!=0 and "selective" in (err.stdout+err.stderr).lower(),"missing verifier refused",err.stderr)

def probe(repo, body, *args):
    code = "import sys,os,json; sys.path[:0]=['.claude/hooks','tests/lib']; "+body
    return checked([sys.executable,"-B","-c",code,*args],repo)

for rel in (SIG,"docs/cascade/shadow-resolutions.md","docs/cascade/shadow-evidence.jsonl","docs/notes.md"):
    target = seed/rel
    if target.exists():
        target.unlink()
    denied = probe(seed,"import hop_guard as h; p=sys.argv[1]; print(bool(h.codex_patch_deny(os.getcwd(),os.path.abspath(p),p,'NONE','00')))",rel)
    report("AC2",denied==str(rel!="docs/notes.md"),"patch policy "+rel,denied)

# AC3. A real targeted receipt, checked by the stop consumer and by a successful edge rerun.
ok = loop(good)
raw = receipt(good)
assert ok.returncode == 0 and "mode=targeted" in raw and "signature=SA-1" in raw, (ok.stdout,ok.stderr,raw)
def stop(r):
    return probe(r,"import stop_guard as s; print(s.hop_evidence_ok(os.getcwd(),'EXECUTE','05b','pay-fix')[0])")=="True"

def edge(r):
    # Isolate the post-loop gate. Use the same pre-edge file and the actual installed receipt.
    before = (r/"docs/cascade/hop-state.md").read_text()+"\nAUTOPILOT: 05b pay-fix, 05b next\n"
    path = wfile(TMP,"before",before)
    return probe(r,'''import autopilot as a
b=open(sys.argv[1]).read()
a.run_gate=lambda *args:(0,"")
a.exec_discovery_edge=lambda *args:None
a.strict_edge=lambda *args:None
print(a.decide(b,b.replace("EXECUTE","GENERATE").replace("CURRENT_SLICE: pay-fix","CURRENT_SLICE: next"),os.getcwd()) is None)
''',str(path))=="True"

assert stop(good) and edge(good), "valid receipt rejected"
manual = copy(good,"manual")
state_file = manual/"docs/cascade/hop-state.md"
state_file.write_text(state_file.read_text().replace("EXECUTE","GENERATE").replace("pay-fix","next"))
checked(["git","add","docs/cascade/hop-state.md"],manual)
checked(CLI+["verify","--staged"],manual)
wfile(manual,REC,raw.replace("signature=SA-1","signature=SA-fake"))
invalid=run(CLI+["verify","--staged"],manual)
report("AC3",invalid.returncode!=0 and "receipt" in (invalid.stdout+invalid.stderr).lower(),
       "staged acceptance refuses altered receipt before ownership checks",invalid.stdout+invalid.stderr)
previous = (good/"docs/cascade/hop-state.md").read_text()
for label,after,accept in (
    ("manual NONE", "CURRENT_HOP: NONE\nCURRENT_STAGE: 00\nCURRENT_SLICE:\n", False),
    ("send-back", previous.replace("EXECUTE","GENERATE"), True),
):
    state_file.write_text(after)
    checked(["git","add","docs/cascade/hop-state.md"],manual)
    v=run(CLI+["verify","--staged"],manual)
    report("AC3",v.returncode==0 if accept else v.returncode!=0 and "receipt" in (v.stdout+v.stderr).lower(),
           label+" with invalid receipt",v.stdout+v.stderr)

# Run the actual loop with the next state staged. Mock only unrelated discovery and scope gates.
staged=copy(good,"real-edge")
next_state=previous.replace("EXECUTE","GENERATE").replace("pay-fix","next")
wfile(staged,"docs/cascade/hop-state.md",next_state)
checked(["git","add","docs/cascade/hop-state.md"],staged)
before_file=wfile(TMP,"real-before",previous)
for corrupt in ("no","yes"):
    response=probe(staged,'''import autopilot as a
from pathlib import Path
suffix="\\nAUTOPILOT: 05b pay-fix, 05b next\\n"
real=a.run_gate
def rerun(*args):
    rc, out=real(*args)
    assert rc==0,out
    p=Path(".cascade/loop-receipt")
    assert p.is_file()
    if sys.argv[2]=="yes":
        p.write_text(p.read_text().strip()+" signature=bogus\\n")
    print("REPLAYED")
    return rc,out
a.run_gate=rerun
a.exec_discovery_edge=lambda *args:None
a.strict_edge=lambda *args:None
print(a.decide(Path(sys.argv[1]).read_text()+suffix,Path("docs/cascade/hop-state.md").read_text()+suffix,os.getcwd()) is None)
''',str(before_file),corrupt)
    report("AC3",response.splitlines()==["REPLAYED",str(corrupt=="no")],"staged rerun corrupt="+corrupt,response)
for field,value in (("signature","SA-other"),("category","tests-only"),("selection_digest","0"*64),
                    ("initial_fp","t2:invalid"),("final_fp","t2:invalid"),("expires","2000-01-01"),
                    ("commit","0"*40),("evidence_digest","0"*64),("manifest_digest","0"*64)):
    changed,n = re.subn(r"\b"+field+r"=\S+",field+"="+value,raw)
    if n!=1:
        report("AC3",False,"missing or duplicated "+field)
        continue
    wfile(good,REC,changed)
    report("AC3",(stop(good),edge(good))==(False,False),"refuse changed "+field)
for variant in (raw+" signature=SA-1\n"," ".join(raw.split()[:3])+"\n"):
    wfile(good,REC,variant)
    report("AC3",not stop(good) and not edge(good),"duplicate or stripped fields")
wfile(good,REC,raw)
suspended = copy(good,"susp")
wfile(suspended,SUSP,json.dumps({"category":"isolated-product","signature_id":"SA-1","check":"T902"})+"\n")
report("AC3",(stop(suspended),edge(suspended))==(False,False),"post-run suspension")
full=copy(suspended,"signed-full")
full_run=loop(full)
assert full_run.returncode==0 and len(receipt(full).split())==3,full_run.stdout
marker=full/".cascade/loop/full-selection.json"
report("AC3",stop(full) and edge(full) and marker.is_file(),"legitimate signed full fallback accepted")
marker.unlink(missing_ok=True)
report("AC3",(stop(full),edge(full))==(False,False),"full fallback requires its own marker")
# Move the fixture clock past expiry without editing tracked files or the signed line.
wfile(TMP,"clock/sitecustomize.py","""import datetime
class FixtureClock(datetime.datetime):
    @classmethod
    def now(cls,tz=None):
        return cls(2100,1,1,tzinfo=tz)
datetime.datetime=FixtureClock
""")
old_path = os.environ.get("PYTHONPATH")
os.environ["PYTHONPATH"] = str(TMP/"clock")
try:
    future=evaluate(good)
    assert "signature-expired" in future["reasons"],future
    report("AC3",(stop(good),edge(good))==(False,False),"expiry after issuance")
finally:
    if old_path is None:
        del os.environ["PYTHONPATH"]
    else:
        os.environ["PYTHONPATH"]=old_path
# Force a short write in the isolated history writer without changing the tracked tree.
short = copy(good,"short")
prior = (short/HIST).read_bytes()
open_isolated_hop(short,"short-write",edit_val=8)
assert evaluate(short)["mode"]=="targeted"
wfile(TMP,"short_io/sitecustomize.py","""import os
real_write=os.write
def short_write(fd,data):
    if b'"manifest_digest"' in bytes(data) and b'"excluded_ids"' in bytes(data):
        open(os.environ["SHORT_HIT"],"w").close()
        return real_write(fd,data[:1])
    return real_write(fd,data)
os.write=short_write
""")
hit=TMP/"short_hit"
p=run(["bash","tests/loop.sh"],short,{"BDD_LOOP_CACHE":"off","SHORT_HIT":str(hit),"PYTHONPATH":str(TMP/"short_io")})
report("AC3",hit.exists() and p.returncode!=0 and (short/HIST).read_bytes()==prior and not receipt(short),
       "short manifest write preserves prior rows and blocks receipt",p.stdout+p.stderr)
broken = copy(good,"broken")
(broken/HIST).unlink()
(broken/HIST).mkdir()
err = loop(broken)
report("AC3",err.returncode!=0 and not receipt(broken) and "manifest" in (err.stdout+err.stderr).lower(),
       "failed history write clears stale receipt",err.stdout+err.stderr)
publish=copy(good,"publish")
(publish/REC).unlink()
(publish/REC).mkdir()
rejected=loop(publish)
report("AC3",rejected.returncode!=0 and not (publish/REC).is_file() and
       "receipt" in (rejected.stdout+rejected.stderr).lower(),"receipt publication error fails the run")
drift = copy(good,"drift")
# A fixture-only validator side effect, outside ignored sentinels, after selection.
ac = drift/"tests/law_d1.sh"
ac.write_text(ac.read_text()+'echo drift >> "$PWD/src/pay.py"\n')
commit(drift,"fixture law writes a tracked file")
open_isolated_hop(drift,"drift",edit_val=3)
assert evaluate(drift)["mode"]=="targeted"
res = loop(drift)
report("AC3",res.returncode!=0 and not receipt(drift) and "drift" in (drift/"src/pay.py").read_text(),
       "tracked write during run prevents issuance",res.stdout+res.stderr)


# AC4. The old exclusion is now selected. Only the first manifest can explain the failure.
one = rows(good,HIST)
assert one and "T902" in one[-1]["excluded_ids"]["enforcement"]
tip = checked(["git","rev-parse","HEAD"],good)
tokens = dict(f.split("=",1) for f in raw.split()[3:])
m = one[-1]
canonical = json.dumps({k:v for k,v in m.items() if k!="manifest_digest"},sort_keys=True,separators=(",",":"))
expected = hashlib.sha256(canonical.encode()).hexdigest()
report("AC4",m.get("commit")==tip and m.get("activation_commit")==origin
       and m.get("manifest_digest")==tokens.get("manifest_digest")==expected
       and m.get("initial_fp")==m.get("final_fp")==raw.split()[2]
       and m.get("evidence_digest")==digest and m.get("expires")=="2099-12-31"
       and m.get("selection_digest")==dec["selection_digest"] and m.get("slice")=="pay-fix",
       "manifest bound to exact commit, signature, decision and receipt",m)
tamper = copy(good,"tampered")
bad_row = dict(m,excluded_ids={"enforcement":[],"regress":[]})
wfile(tamper,HIST,json.dumps(bad_row)+"\n")
report("AC4",not stop(tamper) and not edge(tamper),"changed exclusions invalidate receipt")
queue = copy(good,"queue")
close_hop(queue)
activate(queue,line.replace("SA-1","SA-2"))
open_isolated_hop(queue,"other-fix","src/other.py",7)
again = loop(queue)
assert again.returncode==0 and "signature=SA-2" in receipt(queue), (again.stdout,again.stderr)
two = rows(queue,HIST)
assert two[-1]["signature_id"]=="SA-2" and "T902" in two[-1]["selected_ids"]["enforcement"]
report("AC4",any(o["signature_id"]=="SA-1" for o in two),"rotation retains first manifest")

def merge_miss(r, text, kind="enf", base=None):
    log=wfile(TMP,"merge-"+kind,text)
    args = ["check-merge-miss","--"+kind+"-log",str(log)]
    if base:
        args.extend(["--base",base])
    return run(CLI+args,r)

for kind,check in (("enf","T902"),("reg","bash tests/reg_other.sh")):
    r=copy(queue,"miss-"+kind)
    text="FAIL  "+check+("  other check" if kind=="enf" else "")+"\n"
    p=merge_miss(r,text,kind)
    first=rows(r,SUSP)
    retry=merge_miss(r,text,kind)
    obs=[o for o in rows(r,".cascade/shadow/observations.jsonl") if o.get("misses")]
    report("AC4",p.returncode==retry.returncode==0 and len(first)==1 and first==rows(r,SUSP)
           and first[0]["check"]==check and first[0]["signature_id"]=="SA-1"
           and first[0].get("selection_commit")==tip and len(obs)==1
           and any(hit["id"]==check for hit in obs[0]["misses"])
           and "category-suspended" in evaluate(r)["reasons"] and not stop(r),
           "single durable suspension across retry and rotation "+kind,p.stdout+p.stderr)
    if kind=="reg" and first and obs:
        for lost in (SUSP,".cascade/shadow/observations.jsonl"):
            partial=copy(r,"partial-"+Path(lost).name)
            (partial/lost).unlink()
            retried=merge_miss(partial,text,kind)
            restored=[o for o in rows(partial,".cascade/shadow/observations.jsonl") if o.get("misses")]
            report("AC4",retried.returncode==0 and len(restored)==1 and len(rows(partial,SUSP))==1,
                   "recover missing "+lost)
        checked(["bash","tests/shadow.sh","promote","--root",str(r)],r)
        commit(r,"promote excluded regression miss")
        close_hop(r)
        ev=(r/"docs/cascade/shadow-evidence.jsonl").read_bytes()
        mids={m["miss_id"] for row in rows(r,"docs/cascade/shadow-evidence.jsonl") for m in row.get("misses",[])}
        assert mids
        fixes=[f"MISS_RESOLVED: miss={mid} cause=added_dep_record test=tests/reg_other.sh" for mid in sorted(mids)]
        wfile(r,"docs/cascade/shadow-resolutions.md","<EDIT>\n"+"\n".join(fixes)+"\n</EDIT>\n")
        activate(r,line.replace("SA-1","SA-3").replace(digest,hashlib.sha256(ev).hexdigest()))
        open_isolated_hop(r,"resolved",edit_val=9)
        restored=evaluate(r)
        report("AC4",restored["mode"]=="targeted" and restored["signature_id"]=="SA-3" and rows(r,SUSP),
               "resolution and new activation restore local targeting without deleting evidence",restored)
r=copy(good,"merged")
p=merge_miss(r,"FAIL  T902  other\n",base=tip)
report("AC4",p.returncode==0 and not rows(r,SUSP),"exclude history already reachable from base",p.stderr)
# A valid object exists on a sibling branch, but its selection never belonged to this HEAD.
r=copy(good,"sibling")
checked(["git","checkout","-qb","side",origin],r)
open_isolated_hop(r,"side-fix","src/other.py",5)
assert evaluate(r)["mode"]=="targeted"
p=merge_miss(r,"FAIL  T902  unrelated\n")
report("AC4",p.returncode==0 and not rows(r,SUSP),"ignore non-ancestor even with same signature",p.stdout)
rewritten=copy(good,"rewritten")
tree=checked(["git","rev-parse","HEAD^{tree}"],rewritten)
checked(["git","commit","--amend","-qm","same content, replacement commit"],rewritten)
assert checked(["git","rev-parse","HEAD"],rewritten)!=tip
assert checked(["git","rev-parse","HEAD^{tree}"],rewritten)==tree
stale=stop(rewritten)
p=merge_miss(rewritten,"FAIL  T902  unrelated\n")
report("AC4",not stale and not rows(rewritten,SUSP) and "unmatched" in (p.stdout+p.stderr).lower(),
       "replacement commit needs new proof even with identical bytes",p.stdout+p.stderr)
p=merge_miss(tamper,"FAIL  T902  other\n")
report("AC4",p.returncode!=0 and not rows(tamper,SUSP),"corrupt manifest refuses attribution",p.stdout)
farm=copy(tamper,"farm")
wfile(farm,"docs/cascade/11-prr.md","# Fixture\n<EDIT>\nVerdict: READY\n</EDIT>\n")
wfile(farm,"tests/reg_other.sh","#!/usr/bin/env bash\nexit 1\n",True)
commit(farm,"fixture full regression fails")
gate=run(["bash","tests/barbar.sh","gate"],farm)
report("AC4",gate.returncode!=0 and "RG FAIL bash tests/reg_other.sh" in gate.stdout
       and "selective reconciliation failed" in (gate.stdout+gate.stderr).lower(),
       "full gate reports failed reconciliation separately",gate.stdout+gate.stderr)

# AC5. No category-wide guesses. Simulate CI with only a tracked diagnostic export.
ci = copy(queue,"ci")
published="docs/cascade/selective-manifests.jsonl"
wfile(ci,published,(ci/HIST).read_text())
commit(ci,"publish fixture selection manifests")
(ci/HIST).unlink()
checked(["git","update-ref","refs/remotes/origin/main","HEAD"],ci)
def ci_miss(r,kind,content):
    file=wfile(TMP,"ci-"+kind,content)
    return run(CLI+["report-ci-miss","--kind",kind,"--log",str(file)],r)

none=checked(CLI+["report-ci-miss","--kind","enforcement"],ci)
report("AC5","MISS DETECTED" not in none and "active_categories=" not in none,"no input cannot imply a miss",none)
state=checked(["git","status","--porcelain"],ci)
def evidence_snapshot(r):
    return {str(p.relative_to(r)):p.read_bytes() for p in (r/".cascade").rglob("*") if p.is_file()}
baseline=evidence_snapshot(ci)
for kind,content,match in (
    ("enforcement","FAIL  T902  other\n","T902"),
    ("regress","FAIL  bash tests/reg_other.sh\n","bash tests/reg_other.sh"),
    ("enforcement","checkout failed\n",None),
    ("enforcement","FAIL  T9020  unrelated\n",None),
    ("regress","FAIL  bash tests/reg_other.sh extra\n",None),
    ("regress","FAIL  T902  other\n",None),
    ("enforcement","PASS  T902  other\n",None),
):
    p=ci_miss(ci,kind,content)
    hits=[l for l in p.stdout.splitlines() if "MISS DETECTED" in l]
    result=not hits if match is None else len(hits)==1 and all(s in hits[0] for s in
        ("SA-1","isolated-product",match,tip)) and "SA-2" not in hits[0]
    report("AC5",p.returncode==0 and result and "active_categories=" not in p.stdout,
           kind+" "+content.strip(),p.stdout+p.stderr)
report("AC5",checked(["git","status","--porcelain"],ci)==state and evidence_snapshot(ci)==baseline,
       "CI diagnostic is read-only")
log=wfile(TMP,"ci-window","FAIL  T902  other\n")
for boundary,expected_hit in ((origin,True),(tip,False)):
    p=run(CLI+["report-ci-miss","--kind","enforcement","--log",str(log),"--base",boundary],ci)
    report("AC5",p.returncode==0 and ("MISS DETECTED" in p.stdout)==expected_hit,
           "explicit CI window from "+boundary,p.stdout+p.stderr)
p=ci_miss(good,"enforcement","FAIL  T901  selected\n")
report("AC5",p.returncode==0 and "MISS DETECTED" not in p.stdout,"selected failure is not a miss",p.stdout)
for wf in ("control-line.yml","nightly.yml"):
    text=(ROOT/".github/workflows"/wf).read_text()
    for kind in ("enforcement","regress"):
        lines=[ln for ln in text.splitlines() if "report-ci-miss --kind "+kind in ln]
        script="regress" if kind=="regress" else "barbar" if wf=="control-line.yml" else "enforcement"
        cmd="bash tests/"+script+".sh"
        if script=="regress" and wf=="control-line.yml":
            cmd+=" --gate --ci --shard "+chr(36)+"{{ matrix.shard }}/4"
        shell="bash tests/selective.sh capture-ci "+kind+" {0}"
        steps=re.split(r"\n      - ",text)
        producing=[step for step in steps if "run: "+cmd+"\n" in step+"\n"]
        reporting=[step for step in steps if "report-ci-miss --kind "+kind in step]
        log_arg='"$RUNNER_TEMP/selective-'+kind+'.log"'
        report("AC5",len(lines)==len(producing)==len(reporting)==1
               and "shell: "+shell in producing[0] and "if: failure()" in reporting[0]
               and steps.index(producing[0]) < steps.index(reporting[0])
               and "--log "+log_arg in lines[0] and "BDD_SELECTIVE_EDGE" not in text
               and "continue-on-error" not in producing[0]
               and (wf=="nightly.yml" or "--base " in lines[0]),
               wf+" captures full suite output for "+kind)
        work=TMP/("runner-"+wf+kind)
        work.mkdir()
        stub=wfile(work,"step.sh","echo 'FAIL  T902  fixture'\nexit 37\n")
        proc=run(["bash","tests/selective.sh","capture-ci",kind,str(stub)],ROOT,{"RUNNER_TEMP":str(work)})
        report("AC5",proc.returncode==37 and (work/("selective-"+kind+".log")).read_text()=="FAIL  T902  fixture\n",
               "capture keeps failure status "+wf+" "+kind)
assert not (ROOT/SIG).exists()
raise SystemExit(fail)
PY
