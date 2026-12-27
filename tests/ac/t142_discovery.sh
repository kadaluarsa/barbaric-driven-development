#!/usr/bin/env bash
# Isolated installed pack. Exercise the real discovery entry points with unrelated readiness gates stubbed.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import json, os, shutil, subprocess, sys, tempfile
from pathlib import Path

source = Path.cwd()
env = {k:v for k,v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_"))}
def run(*args, ok=True, needle="", cwd=None):
    p = subprocess.run(args, cwd=cwd or repo, env=env, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True, timeout=60)
    if (p.returncode == 0) != ok or needle.lower() not in p.stdout.lower():
        sys.exit(f"FAIL {args} expected success={ok} containing {needle!r}, got {p.returncode}: {p.stdout[-900:]}")
    if not ok and needle != "REACHED_AUTH":
        if "REACHED_AUTH" in p.stdout: sys.exit("FAIL reached authorization before discovery refusal")
        lines=[line.lower() for line in p.stdout.splitlines() if "FAIL" in line and "discovery" in line.lower()]
        if not any(needle.lower() in line and "fix:" in line for line in lines):
            sys.exit(f"FAIL missing discovery diagnostic and fix: {p.stdout[-900:]}")
    print("PASS", args[0], needle or args[1], p.returncode)

def commit():
    run("git","add","-A")
    run("git","-c","user.name=Fixture","-c","user.email=fixture@example.org","commit","-qm","fixture")

def block(**updates):
    obj = dict(version=1, slice="retry", phase="design", examined=["ledger.txt:1"], laws=[],
               interaction="A retry reads the stored receipt twice.", verdict="clear",
               reason="The formatter reads immutable data without writing.", findings=[])
    obj.update(updates)
    return "## Law discovery\n```json\n"+json.dumps(obj)+"\n```\n"

def check(text, field=""):
    spec.write_text(text)
    run("bash","tests/discovery.sh","review",ok=not field,needle=field or "PASS")

def stop(red):
    run(sys.executable,"-B","-c",
        "import sys;sys.path.insert(0,'.claude/hooks');import stop_guard as s;"
        "r=s.spec_gate_red('.', 'STITCH NEEDED: review spec+plan for stage 05b');"
        "print(r or 'READY');sys.exit(bool(r))",ok=not red,needle="discovery" if red else "READY")

def auto(red, cause="discovery"):
    run(sys.executable,"-B","tests/lib/autopilot.py","before","after",str(repo),
        ok=not red,needle=cause if red else "allowed edge")

with tempfile.TemporaryDirectory() as tmp:
    repo=Path(tmp)/"installed"
    run("git","init","-q",str(repo),cwd=tmp)
    run("bash",str(source/"install.sh"),"--no-plugin",str(repo))
    # Copy shipped files into a separate fixture repo. Invoke its hook directly on synthetic index states.
    installed=repo
    repo=Path(tmp)/"case"
    run("git","init","-q",str(repo),cwd=tmp)
    for folder in ("tests",".githooks",".claude/hooks"):
        shutil.copytree(installed/folder,repo/folder)
    for name in ("critique","diverge","oracle"):
        (repo/f"tests/{name}.sh").write_text("exit 0\n")
    docs=repo/"docs/cascade"
    (docs/"laws").mkdir(parents=True)
    hs=docs/"hop-state.md"
    spec=docs/"05b-retry.md"
    before="CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry\nAUTOPILOT: 05b retry\n"
    after=before.replace("GENERATE","EXECUTE")
    (repo/"before").write_text(before)
    (repo/"after").write_text(after)
    hs.write_text(before.replace("GENERATE","NONE"))
    law="D7 | Receipts are immutable | true | false\n"
    (docs/"envelope.md").write_text("")
    shard=docs/"laws/ledger.md"
    shard.write_text(law)
    (repo/"ledger.txt").write_text("read stored receipt\n")
    (repo/"alias").symlink_to("ledger.txt")
    # Old pack at opening. Install the new gate without reopening this hop.
    wrapper=repo/"tests/discovery.sh"
    module=repo/"tests/lib/discovery.py"
    hook=repo/".githooks/pre-commit"
    for f in (wrapper,module,hook):
        if f.exists(): f.unlink()
    spec.write_text("# Legacy design\n")
    commit()
    hs.write_text(before)
    commit()
    for f in (wrapper,module,hook):
        original=installed/f.relative_to(repo)
        if original.exists(): shutil.copy2(original,f)
    commit()
    stop(False)
    auto(False)
    hs.write_text(before.replace("GENERATE","NONE"))
    commit()
    hs.write_text(before)
    commit()
    stop(True)
    auto(True)
    check(block())
    check(block(verdict="covered",laws=["D7"]))
    for key,val in [("version",2),("phase","build"),("slice","other"),("examined",[]),
                    ("examined",["ledger.txt:2"]),("examined",["../ledger.txt:1"]),
                    ("examined",["alias:1"]),("interaction"," "),("reason","TODO"),
                    ("laws",["D8"]),("verdict","maybe"),("findings",["bogus"])]:
        check(block(**{key:val}),key)
    check("", "discovery")
    check(block()*2,"duplicate")
    check(block().replace('{"version"', '{"version": 1, "version"'),"duplicate")
    check(block(verdict="proposed"),"findings")
    check(block(verdict="covered"),"laws")
    check(block(verdict="conflict",laws=["D7"]),"conflict")
    finding=dict(subject="retry-debit",severity="advisory",property="Replays produce one notification",
                 sequence="A timeout repeats delivery",impact="Duplicate notice",evidence=["ledger.txt:1"],
                 check="touch EXECUTED",twin="Disable suppression")
    check(block(verdict="proposed",findings=[finding]))
    check(block(findings=[finding]),"findings")
    check(block(verdict="proposed",findings=[dict(finding,twin="")]),"twin")
    check(block(verdict="proposed",findings=[dict(finding,severity="critical")]),"critical")
    if (repo/"EXECUTED").exists(): sys.exit("FAIL proposal command ran")
    (docs/"envelope.md").write_text(law)
    check(block(),"duplicate")
    (docs/"envelope.md").write_text("")
    spec.write_text(block(verdict="conflict",laws=["D7"]))
    commit()
    spec.write_text(block())
    auto(True,"conflict")
    spec.write_text("# Retry\n")
    commit()
    stop(True)
    auto(True)
    check(block())
    auto(True)  # valid working copy cannot repair HEAD
    hs.write_text(after)
    run("git","add",str(hs))
    run("bash",".githooks/pre-commit",ok=False,needle="discovery")
    hs.write_text(before)
    commit()
    stop(False)
    auto(False)
    hs.write_text(after)
    run("git","add",str(hs))
    run("bash",".githooks/pre-commit")
    spec.write_text("missing\n")
    run("git","add",str(spec))
    spec.write_text(block())
    run("bash",".githooks/pre-commit",ok=False,needle="discovery")
    hs.write_text(before)
    run("git","add",str(spec))
    hs.write_text(after)
    (repo/"ledger.txt").write_text("")
    run("git","add","ledger.txt")
    (repo/"ledger.txt").write_text("read stored receipt\n")
    run("bash",".githooks/pre-commit",ok=False,needle="examined")
    run("git","add","ledger.txt")
    hs.write_text(before)
    module.unlink()
    stop(True)
    auto(True)
    shutil.copy2(installed/"tests/lib/discovery.py",module)
    wrapper.unlink()
    stop(True)
    auto(True)
    hs.write_text(before.replace("05b","06"))
    stop(False)
    shutil.copy2(installed/"tests/discovery.sh",wrapper)
    # Manual path. Require refusal before either authorization mechanism can run.
    manual=before.replace("05b retry","")
    hs.write_text(manual)
    spec.write_text("no review\n")
    commit()
    hs.write_text(manual.replace("GENERATE","NONE"))
    run("git","add",str(hs))
    run("bash","tests/discovery.sh","review","--edge",needle="n/a")
    hs.write_text(manual.replace("GENERATE","EXECUTE"))
    run("git","add",str(hs))
    run("bash","tests/discovery.sh","review","--edge",ok=False,needle="discovery")
    run("bash",".githooks/pre-commit",ok=False,needle="discovery")
    # A tripwire before the existing human shortcut proves early exit without any real credential.
    code=hook.read_text()
    marker='if [[ "${CASCADE_HUMAN:-}" == "1" ]]'
    if code.count(marker)!=1: sys.exit("FAIL authorization boundary moved")
    hook.write_text(code.replace(marker,'echo REACHED_AUTH\n'+marker))
    run("bash",".githooks/pre-commit",ok=False,needle="discovery")
    spec.write_text(block())
    run("git","add",str(spec))
    run("bash",".githooks/pre-commit",ok=False,needle="REACHED_AUTH")
    print("PASS t142 installed review and edge checks")
PY
