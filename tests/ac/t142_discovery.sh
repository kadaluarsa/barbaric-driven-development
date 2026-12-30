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
    # A draft status edit is insufficient to establish a committed opening.
    run("bash","tests/discovery.sh","review",ok=False,needle="no committed GENERATE opening")
    commit()
    # The current hook at opening makes review mandatory even without the wrapper.
    hs.write_text(before.replace("GENERATE","NONE"))
    commit()
    wrapper.unlink()
    hs.write_text(before)
    commit()
    shutil.copy2(installed/"tests/discovery.sh", wrapper)
    commit()
    run("bash","tests/discovery.sh","review",ok=False,needle="Law discovery section")
    hs.write_text(after)
    run("git","add",str(hs))
    run("bash",".githooks/pre-commit",ok=False,needle="Law discovery section")
    hs.write_text(before)
    run("git","add",str(hs))
    stop(True)
    auto(True)
    check(block())
    run("bash","tests/discovery.sh","review","--unknown",ok=False,needle="usage:")
    check(block(verdict="covered", laws=["D7"],
                examined=["ledger.txt:1", "docs/cascade/laws/ledger.md:1"],
                reason="D7 protects receipt immutability. The retry only reads the saved receipt."))
    for key,val in [("version",2),("version",True),("phase","build"),("slice","other"),("examined",[]),
                    ("examined",["ledger.txt:2"]),("examined",["ledger.txt:+1"]),
                    ("examined",["../ledger.txt:1"]),
                    ("examined",["alias:1"]),("interaction"," "),("reason","TODO"),
                    ("laws",["D8"]),("verdict","maybe"),("findings",["bogus"])]:
        check(block(**{key:val}),key)
    check("", "discovery")
    check(block().replace('{"version"', '{bad "version"'), "discovery")
    check(block().replace('"version": 1, ', ''), "version")
    check(block(approved=True), "approved")
    check(block(reason="x" * 16384), "16 KiB")
    shard.write_text(law + "D8 | Draft constraint | true | TODO\n")
    check(block(verdict="covered", laws=["D8"]), "laws")
    shard.write_text(law)
    discovery_heading, review_json = block().split("\n", 1)
    check("## Example\n"+review_json+discovery_heading+"\n", "JSON fence")
    check(block().replace("```json", "```text"), "JSON fence")
    check(block()*2,"duplicate")
    check(block().replace('{"version"', '{"version": 1, "version"'),"duplicate")
    check(block(verdict="proposed"),"findings")
    check(block(verdict="covered"),"laws")
    conflict = block(verdict="conflict", laws=["D7"],
                     interaction="Step 2 overwrites a stored receipt after a timeout.",
                     reason="The overwrite violates D7 receipt immutability.")
    check(conflict,"conflict")
    finding=dict(subject="retry-debit",severity="advisory",property="Replays produce one notification",
                 sequence="A timeout repeats delivery",impact="Duplicate notice",evidence=["ledger.txt:1"],
                 check="touch EXECUTED",twin="Disable suppression")
    check(block(verdict="proposed",findings=[finding]))
    check(block(verdict="proposed",findings=[finding, finding]), "duplicate subject")
    check(block(verdict="proposed",findings=[dict(finding,evidence=["ledger.txt:2"])]), "evidence")
    check(block(findings=[finding]),"findings")
    check(block(verdict="proposed",findings=[dict(finding,twin="")]),"twin")
    check(block(verdict="proposed",findings=[dict(finding,severity="critical")]),"critical")
    if (repo/"EXECUTED").exists(): sys.exit("FAIL proposal command ran")
    (docs/"envelope.md").write_text(law)
    check(block(),"duplicate")
    (docs/"envelope.md").write_text("")
    spec.write_text(conflict)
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
    # A depth-one checkout hides the opening. Fetching history restores the valid verdict.
    shallow = Path(tmp)/"shallow"
    run("git","clone","--quiet","--no-local","--depth","1",str(repo),str(shallow))
    run("bash","tests/discovery.sh","review",cwd=shallow,ok=False,needle="incomplete history")
    run("git","fetch","--unshallow",cwd=shallow)
    run("bash","tests/discovery.sh","review",cwd=shallow,needle="PASS")
    # Send the same slice back directly. A previous green review cannot cover a missing one.
    hs.write_text(after)
    commit()
    hs.write_text(before)
    spec.write_text("# Sent back for revised review\n")
    commit()
    stop(True)
    auto(True)
    spec.write_text(block())
    commit()
    auto(False)
    # Existing gates no longer installed are optional, discovery still runs.
    optional = [repo/f"tests/{name}.sh" for name in ("critique","diverge","oracle")]
    for script in optional:
        script.unlink()
    auto(False)
    stop(False)
    for script in optional:
        script.write_text("exit 0\n")
    hs.write_text(after)
    run("git","add",str(hs))
    run("bash",".githooks/pre-commit")
    hs.write_text(after.replace("retry","other"))
    run("git","add",str(hs))
    run("bash","tests/discovery.sh","review","--edge",ok=False,needle="missing matching GENERATE")
    hs.write_text(after)
    run("git","add",str(hs))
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
    # A symlink blob also has a first line, but is not indexed file evidence.
    ledger = repo/"ledger.txt"
    ledger.unlink()
    ledger.symlink_to("alias")
    run("git","add","ledger.txt")
    ledger.unlink()
    ledger.write_text("read stored receipt\n")
    run("bash",".githooks/pre-commit",ok=False,needle="examined")
    run("git","add","ledger.txt")
    hs.write_text(before)
    module.unlink()
    stop(True)
    auto(True)
    run("bash",".githooks/pre-commit",ok=False,needle="missing reader")
    shutil.copy2(installed/"tests/lib/discovery.py",module)
    wrapper.unlink()
    stop(True)
    auto(True)
    hs.write_text(before.replace("05b","06"))
    stop(False)
    shutil.copy2(installed/"tests/discovery.sh",wrapper)
    run("bash","tests/discovery.sh","review",needle="n/a")
    # Manual path. Require refusal before either authorization mechanism can run.
    manual=before.replace("05b retry","")
    hs.write_text(manual)
    spec.write_text("no review\n")
    commit()
    hs.write_text(manual.replace("GENERATE","NONE"))
    run("git","add",str(hs))
    run("bash","tests/discovery.sh","review","--edge",needle="n/a")
    # A missing module cannot turn a valid cancellation into a discovery refusal.
    module.unlink()
    cancel = subprocess.run(["bash",".githooks/pre-commit"], cwd=repo, env=env,
                            capture_output=True, text=True, timeout=60)
    if cancel.returncode == 0 or "human-owned" not in cancel.stderr or "FAIL discovery" in cancel.stderr:
        sys.exit(f"FAIL cancellation must reach ownership checks: {cancel.stderr}")
    shutil.copy2(installed/"tests/lib/discovery.py",module)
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
    # The pre-split envelope can carry the hop and must use the same index gate.
    hook.write_text(code)
    hs.unlink()
    envelope = docs/"envelope.md"
    envelope.write_text(manual)
    commit()
    envelope.write_text(manual.replace("GENERATE","EXECUTE"))
    spec.write_text("# Missing staged review\n")
    run("git","add",str(envelope),str(spec))
    run("bash",".githooks/pre-commit",ok=False,needle="discovery")
    print("PASS t142 installed review and edge checks")
PY
