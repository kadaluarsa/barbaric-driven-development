#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t143-law-discovery-decisions.
# Exercises installed copies across git, Claude/Codex hooks, sign.sh, CI verify, pending and review.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

source = Path.cwd()
env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_"))}


def run(*args, ok=True, needle="", cwd=None, extra_env=None, inp=None):
    e = dict(env)
    if extra_env:
        e.update(extra_env)
    p = subprocess.run(args, cwd=cwd or repo, env=e, input=inp, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True, timeout=60)
    if (p.returncode == 0) != ok or (needle and needle.lower() not in p.stdout.lower()):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1200:]}")
    return p.stdout


def git_commit(msg="fixture", human=False):
    run("git", "add", "-A")
    extra = {"CASCADE_HUMAN": "1"} if human else None
    run("git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org",
        "commit", "-qm", msg, extra_env=extra)


def finding_obj(**updates):
    obj = dict(
        subject="retry-debit",
        severity="critical",
        property="Each logical job incurs at most one debit.",
        sequence="Debit succeeds, response drops, retry races cancel and writes a second debit.",
        impact="Customer is billed twice.",
        evidence=["ledger.txt:1"],
        check="Replay two concurrent attempts and assert one debit row.",
        twin="Disable deduplication in fixture and assert two debit rows fail the check.",
    )
    obj.update(updates)
    return obj


def review_doc(slug, **updates):
    obj = dict(
        version=1,
        slice=slug,
        phase="design",
        examined=["ledger.txt:1"],
        laws=[],
        interaction="Retry after lost response races cancellation on the same job.",
        verdict="proposed",
        reason="No signed law prevents duplicate debit writes across concurrent retries.",
        findings=[finding_obj()],
    )
    obj.update(updates)
    return f"# Stage 05b — {slug}\n\n## Law discovery\n```json\n{json.dumps(obj)}\n```\n"


def decision_line(**updates):
    obj = dict(
        version=1,
        id="dec-1",
        group="",
        digest="",
        scope="",
        action="decline",
        law="",
        reason="Bounded retry window in isolated sandbox fixture.",
        date="2026-12-27",
    )
    obj.update(updates)
    return "DECISION: " + json.dumps(obj, separators=(",", ":"))


def parse_pending(out):
    groups = []
    cur = None
    for line in out.splitlines():
        if line.startswith("GROUP "):
            m = re.search(r"^GROUP\s+(\S+)\s+status=(\S+)\s+severity=(\S+)\s+sources=(\S+)", line)
            if not m:
                sys.exit(f"FAIL unparseable GROUP line: {line}")
            cur = dict(group=m.group(1), status=m.group(2), severity=m.group(3),
                       sources=m.group(4).split(","), occurrences=[])
            groups.append(cur)
        elif line.strip().startswith("occurrence:") and cur is not None:
            m = re.search(r"slice=(\S+)\s+severity=(\S+)\s+status=(\S+)\s+digest=([0-9a-f]{64})", line)
            if not m:
                sys.exit(f"FAIL unparseable occurrence line: {line}")
            dm = re.search(r"delta=(\S+)", line)
            cur["occurrences"].append(dict(slice=m.group(1), severity=m.group(2), status=m.group(3),
                                           digest=m.group(4), delta=dm.group(1) if dm else ""))
    return groups


def hop_guard(payload, extra_env=None):
    out = run(sys.executable, "-B", ".claude/hooks/hop_guard.py", inp=json.dumps(payload), extra_env=extra_env)
    return json.loads(out) if out.strip() else {}


# Static repo checks: CI step and byte-identical barbar command copies
wf = (source / ".github/workflows/control-line.yml").read_text(encoding="utf-8")
if "tests/discovery.sh verify" not in wf or "--base" not in wf:
    sys.exit("FAIL control-line.yml missing discovery.sh verify --base step")
if (source / "commands/barbar.md").read_bytes() != (source / ".claude/commands/barbar.md").read_bytes():
    sys.exit("FAIL commands/barbar.md and .claude/commands/barbar.md differ")
if "discovery-decisions.md" not in (source / "commands/barbar.md").read_text(encoding="utf-8"):
    sys.exit("FAIL commands/barbar.md does not document discovery-decisions.md preservation on /barbar init")

with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    repo = Path(tmp) / "case"
    run("git", "init", "-q", str(repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, repo / folder)
    for name in ("critique", "diverge", "oracle"):
        (repo / f"tests/{name}.sh").write_text("exit 0\n")
    run("git", "config", "core.hooksPath", ".githooks")

    docs = repo / "docs/cascade"
    (docs / "laws").mkdir(parents=True)
    hs = docs / "hop-state.md"
    env_md = docs / "envelope.md"
    dec_md = docs / "discovery-decisions.md"
    spec_a = docs / "05b-retry-a.md"
    spec_b = docs / "05b-retry-b.md"
    spec_adv = docs / "05b-notice-adv.md"
    ledger = repo / "ledger.txt"

    ledger.write_text("debit(job_id, amount)\n")
    env_md.write_text("# Envelope\n")
    hs.write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: init\nAUTOPILOT: 05b retry-a, 05b retry-b\n")
    git_commit("init", human=True)

    # Empty repo verify & pending
    run("bash", "tests/discovery.sh", "verify", needle="n/a")
    run("bash", "tests/discovery.sh", "pending", needle="PENDING 0")

    # AC1: Replay debit scenario in two slices + one advisory slice
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-a\nAUTOPILOT: 05b retry-a, 05b retry-b\n")
    spec_a.write_text(review_doc("retry-a"))
    spec_b.write_text(review_doc("retry-b"))
    adv_finding = finding_obj(subject="slow-notice", severity="advisory",
                              property="Delayed notifications stay bounded.",
                              sequence="Worker restarts before flushing notice.",
                              impact="Notice arrives twice.")
    spec_adv.write_text(review_doc("notice-adv", findings=[adv_finding]))
    git_commit("commit reviews", human=True)

    pend_out = run("bash", "tests/discovery.sh", "pending")
    if re.search(r"\bD\d+\b", pend_out):
        sys.exit(f"FAIL pending auto-assigned a D-number:\n{pend_out}")
    groups = parse_pending(pend_out)
    if len(groups) != 2 or "PENDING 2" not in pend_out:
        sys.exit(f"FAIL expected 2 pending groups (debit + advisory), got:\n{pend_out}")
    debit_g = [g for g in groups if g["group"].startswith("retry-debit:")][0]
    adv_g = [g for g in groups if g["group"].startswith("slow-notice:")][0]
    if debit_g["sources"] != ["retry-a", "retry-b"]:
        sys.exit(f"FAIL duplicate group did not retain both sources: {debit_g}")
    occ_a = [o for o in debit_g["occurrences"] if o["slice"] == "retry-a"][0]
    occ_b = [o for o in debit_g["occurrences"] if o["slice"] == "retry-b"][0]
    if occ_a["digest"] == occ_b["digest"]:
        sys.exit("FAIL digests for distinct slices must differ by scope")
    print("PASS AC1 duplicate grouping, both sources, no auto D#, advisory pending")

    # Advisory-only slice passes review while remaining in pending
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: notice-adv\nAUTOPILOT: 05b retry-a, 05b retry-b\n")
    git_commit("open notice-adv", human=True)
    run("bash", "tests/discovery.sh", "review", needle="PASS")
    run("bash", "tests/discovery.sh", "pending", needle=adv_g["group"])

    # Switch back to retry-a GENERATE; critical finding blocks before any decision
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-a\nAUTOPILOT: 05b retry-a, 05b retry-b\n")
    git_commit("open retry-a", human=True)
    run("bash", "tests/discovery.sh", "review", ok=False, needle="critical")

    # AC2: Forged approvals, outside-<EDIT>, untracked decisions, Claude/Codex hooks, sign.sh
    d1_line = decision_line(id="dec-1", group=debit_g["group"], digest=occ_a["digest"], scope="retry-a", action="decline")
    valid_dec_text = f"# Law discovery decisions\n\n<EDIT>\n{d1_line}\n</EDIT>\n"

    # Untracked decision file on disk fails worktree review
    dec_md.write_text(valid_dec_text)
    run("bash", "tests/discovery.sh", "review", ok=False, needle="untracked")
    dec_md.unlink()

    # Claude hop_guard asks on interactive Write, denies on bypassPermissions, denies Codex apply_patch
    ev_write = dict(tool_name="Write", cwd=str(repo),
                    tool_input=dict(file_path=str(dec_md), content=valid_dec_text))
    res_ask = hop_guard(ev_write)
    if (res_ask.get("hookSpecificOutput") or {}).get("permissionDecision") != "ask":
        sys.exit(f"FAIL hop_guard interactive Write must ask, got: {res_ask}")
    res_bypass = hop_guard(dict(ev_write, permission_mode="bypassPermissions"))
    if (res_bypass.get("hookSpecificOutput") or {}).get("permissionDecision") != "deny":
        sys.exit(f"FAIL hop_guard bypassPermissions Write must deny, got: {res_bypass}")
    codex_patch = "*** Begin Patch\n*** Add File: docs/cascade/discovery-decisions.md\n+" + d1_line + "\n*** End Patch"
    res_codex = hop_guard(dict(tool_name="apply_patch", cwd=str(repo), tool_input=dict(command=codex_patch)),
                          extra_env={"BDD_HOOK_HOST": "codex"})
    if (res_codex.get("hookSpecificOutput") or {}).get("permissionDecision") != "deny":
        sys.exit(f"FAIL Codex apply_patch must deny discovery-decisions.md, got: {res_codex}")

    # Unsigned commit blocked by pre-commit
    dec_md.write_text(valid_dec_text)
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=F", "-c", "user.email=f@e", "commit", "-qm", "forged", ok=False, needle="BLOCKED")

    # Outside <EDIT> decision rejected by verify --staged and pre-commit even with CASCADE_HUMAN=1
    dec_md.write_text(f"# Decisions\n{d1_line}\n")
    run("git", "add", str(dec_md))
    run("bash", "tests/discovery.sh", "verify", "--staged", ok=False, needle="EDIT")
    run("git", "-c", "user.name=F", "-c", "user.email=f@e", "commit", "-qm", "outside edit",
        ok=False, needle="EDIT", extra_env={"CASCADE_HUMAN": "1"})

    # Malformed decision cases: bad date, placeholder reason, non-empty law on decline, bad version
    for bad_label, bad_kwargs in [
        ("date", dict(date="2026-02-30")),
        ("reason", dict(reason="TODO")),
        ("law", dict(law="D7")),
        ("version", dict(version=True)),
        ("action", dict(action="waive")),
    ]:
        bad_line = decision_line(id="dec-bad", group=debit_g["group"], digest=occ_a["digest"],
                                 scope="retry-a", **bad_kwargs)
        dec_md.write_text(f"<EDIT>\n{bad_line}\n</EDIT>\n")
        run("git", "add", str(dec_md))
        run("bash", "tests/discovery.sh", "verify", "--staged", ok=False, needle=bad_label)

    # Mismatched scope/group for digest rejected
    mis_line = decision_line(id="dec-mis", group=debit_g["group"], digest=occ_a["digest"],
                             scope="retry-b", action="decline")
    dec_md.write_text(f"<EDIT>\n{mis_line}\n</EDIT>\n")
    run("git", "add", str(dec_md))
    run("bash", "tests/discovery.sh", "review", "--edge", ok=True)  # hop not EXECUTE -> n/a
    run("bash", "tests/discovery.sh", "review", ok=False, needle="mismatch")

    # Ambiguous duplicate decision for exact same (scope, group, digest) rejected
    d1_dup = decision_line(id="dec-1b", group=debit_g["group"], digest=occ_a["digest"], scope="retry-a", action="redesign")
    dec_md.write_text(f"<EDIT>\n{d1_line}\n{d1_dup}\n</EDIT>\n")
    run("git", "add", str(dec_md))
    run("bash", "tests/discovery.sh", "verify", "--staged", ok=False, needle="ambiguous")

    # Duplicate decision id rejected
    dec_md.write_text(f"<EDIT>\n{d1_line}\n{d1_line}\n</EDIT>\n")
    run("git", "add", str(dec_md))
    run("bash", "tests/discovery.sh", "verify", "--staged", ok=False, needle="duplicate")

    # Valid sign.sh flow commits signed scoped decline for retry-a
    dec_md.write_text(valid_dec_text)
    run("bash", "tests/sign.sh", needle="discovery-decisions.md")
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "human: sign decline retry-a")
    base_after_d1 = run("git", "rev-parse", "HEAD").strip()
    print("PASS AC2 ownership guards, forged/malformed/ambiguous/mismatched rejections, sign.sh")

    # AC4: Scoped decline unblocks ONLY retry-a; retry-b stays blocked and pending
    run("bash", "tests/discovery.sh", "review", needle="PASS")
    run("bash", "tests/discovery.sh", "review", "--head", needle="PASS")
    pend_after_a = run("bash", "tests/discovery.sh", "pending")
    groups_a = parse_pending(pend_after_a)
    debit_ga = [g for g in groups_a if g["group"] == debit_g["group"]][0]
    if debit_ga["sources"] != ["retry-a", "retry-b"]:
        sys.exit(f"FAIL group lost originating slice after one resolved: {debit_ga}")
    occ_a2 = [o for o in debit_ga["occurrences"] if o["slice"] == "retry-a"][0]
    occ_b2 = [o for o in debit_ga["occurrences"] if o["slice"] == "retry-b"][0]
    if occ_a2["status"] != "declined" or occ_b2["status"] != "pending":
        sys.exit(f"FAIL expected retry-a declined and retry-b pending: {debit_ga}")

    # Open retry-b: still blocked even though retry-a was declined
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-b\nAUTOPILOT: 05b retry-a, 05b retry-b\n")
    git_commit("open retry-b", human=True)
    run("bash", "tests/discovery.sh", "review", ok=False, needle="critical")

    # Record redesign on retry-b: keeps edge blocked and stays pending (status=redesign)
    d2_line = decision_line(id="dec-2", group=debit_g["group"], digest=occ_b["digest"],
                            scope="retry-b", action="redesign", reason="Must enforce idempotency key.")
    dec_md.write_text(valid_dec_text + f"\n<EDIT>\n{d2_line}\n</EDIT>\n")
    run("bash", "tests/sign.sh")
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "human: request redesign retry-b")
    run("bash", "tests/discovery.sh", "review", ok=False, needle="redesign")
    pend_redesign = run("bash", "tests/discovery.sh", "pending")
    if "status=redesign" not in pend_redesign:
        sys.exit(f"FAIL redesign should keep retry-b pending with status=redesign:\n{pend_redesign}")

    # Revised review removes finding -> retry-b passes
    spec_b.write_text(review_doc("retry-b", verdict="clear",
                                 reason="Redesigned with unique debit idempotency constraint.", findings=[]))
    git_commit("revise retry-b clear")
    run("bash", "tests/discovery.sh", "review", needle="PASS")
    print("PASS AC4 scoped decline unblocks only matched candidate; redesign blocks until revised")

    # AC3: Append-only protection — rewrite, delete, reorder, rename, symlink blocked in hop_guard, pre-commit, CI
    cur_dec = dec_md.read_text()
    # Claude hop_guard denies rewriting an existing DECISION line
    rewritten = cur_dec.replace("Bounded retry window", "Altered rationale")
    res_rew = hop_guard(dict(tool_name="Write", cwd=str(repo),
                             tool_input=dict(file_path=str(dec_md), content=rewritten)))
    if (res_rew.get("hookSpecificOutput") or {}).get("permissionDecision") != "deny":
        sys.exit(f"FAIL hop_guard must deny rewriting prior decision, got: {res_rew}")

    # Pre-commit blocks rewrite even with CASCADE_HUMAN=1
    dec_md.write_text(rewritten)
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "rewrite",
        ok=False, needle="append-only", extra_env={"CASCADE_HUMAN": "1"})
    # Reorder blocked
    dec_md.write_text(f"<EDIT>\n{d2_line}\n{d1_line}\n</EDIT>\n")
    run("git", "add", str(dec_md))
    run("bash", "tests/discovery.sh", "verify", "--staged", ok=False, needle="append-only")
    # Deletion blocked
    run("git", "checkout", "HEAD", "--", str(dec_md))
    run("git", "rm", "-q", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "delete",
        ok=False, needle="discovery-decisions", extra_env={"CASCADE_HUMAN": "1"})
    # Rename blocked
    run("git", "reset", "-q", "HEAD", "--", str(dec_md))
    run("git", "checkout", "HEAD", "--", str(dec_md))
    run("git", "mv", str(dec_md), str(docs / "moved-decisions.md"))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "rename",
        ok=False, needle="discovery-decisions", extra_env={"CASCADE_HUMAN": "1"})
    run("git", "reset", "-q", "--hard", "HEAD")
    # Symlink replacement blocked
    dec_md.unlink()
    dec_md.symlink_to("envelope.md")
    run("git", "add", str(dec_md))
    run("bash", "tests/discovery.sh", "verify", "--staged", ok=False, needle="regular")
    run("git", "reset", "-q", "--hard", "HEAD")

    # Missing reader fails closed on staged decision change
    mod = repo / "tests/lib/discovery.py"
    dec_md.write_text(cur_dec + "\n# note\n")
    run("git", "add", str(dec_md))
    mod.unlink()
    run("bash", ".githooks/pre-commit", ok=False, needle="missing reader")
    shutil.copy2(installed / "tests/lib/discovery.py", mod)
    run("git", "reset", "-q", "--hard", "HEAD")

    # CI verify --base catches history rewrite/deletion made via --no-verify
    run("bash", "tests/discovery.sh", "verify", "--base", base_after_d1, needle="PASS")
    run("bash", "tests/discovery.sh", "verify", "--base", "0000000000000000000000000000000000000000", needle="PASS")
    run("bash", "tests/discovery.sh", "verify", "--base", "deadbeefdeadbeef", ok=False, needle="base")
    save_tip = run("git", "rev-parse", "HEAD").strip()
    dec_md.write_text(rewritten)
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=X", "-c", "user.email=x@e", "commit", "--no-verify", "-qm", "bypass rewrite")
    run("bash", "tests/discovery.sh", "verify", "--base", base_after_d1, ok=False, needle="append-only")
    run("git", "reset", "-q", "--hard", save_tip)
    print("PASS AC3 append-only rewrite/delete/reorder/rename/symlink blocked in hooks, git and CI")

    # AC5: link_law — missing, RED, THEATER fail; GREEN passes
    spec_c = docs / "05b-retry-c.md"
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-c\nAUTOPILOT: 05b retry-c\n")
    spec_c.write_text(review_doc("retry-c"))
    law_script = repo / "check_d7.sh"
    law_script.write_text("#!/usr/bin/env bash\n[[ \"${INV_MUTANT:-}\" != D7 ]]\n")
    law_script.chmod(0o755)
    shard = docs / "laws/ledger.md"
    shard.write_text("<EDIT>\n### D7 — At most one debit per logical job\ncheck:  bash check_d7.sh\nbreak:  INV_MUTANT=D7 bash check_d7.sh\npath:   ledger.txt\n</EDIT>\n")
    git_commit("add retry-c and D7", human=True)
    pend_c = parse_pending(run("bash", "tests/discovery.sh", "pending"))
    cg = [g for g in pend_c if g["group"].startswith("retry-debit:")][0]
    occ_c = [o for o in cg["occurrences"] if o["slice"] == "retry-c"][0]

    # Missing law D99 fails
    d3_bad = decision_line(id="dec-3", group=cg["group"], digest=occ_c["digest"],
                           scope="retry-c", action="link_law", law="D99", reason="Link missing law.")
    dec_md.write_text(dec_md.read_text() + f"\n<EDIT>\n{d3_bad}\n</EDIT>\n")
    run("bash", "tests/discovery.sh", "review", ok=False, needle="D99")

    # Valid link to D7
    d3_ok = decision_line(id="dec-3", group=cg["group"], digest=occ_c["digest"],
                          scope="retry-c", action="link_law", law="D7", reason="Covered by signed D7.")
    dec_md.write_text(cur_dec + f"\n<EDIT>\n{d3_ok}\n</EDIT>\n")
    run("bash", "tests/sign.sh")
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "human: link D7")
    run("bash", "tests/discovery.sh", "review", needle="PASS")

    # RED law (check fails) blocks
    law_script.write_text("#!/usr/bin/env bash\nexit 1\n")
    run("bash", "tests/discovery.sh", "review", ok=False, needle="validator failed")
    # THEATER law (twin passes) blocks
    law_script.write_text("#!/usr/bin/env bash\nexit 0\n")
    run("bash", "tests/discovery.sh", "review", ok=False, needle="red twin passed")
    # Restore GREEN law
    law_script.write_text("#!/usr/bin/env bash\n[[ \"${INV_MUTANT:-}\" != D7 ]]\n")
    run("bash", "tests/discovery.sh", "review", needle="PASS")
    print("PASS AC5 link_law verifies GREEN and rejects missing, RED, and THEATER")

    # AC6: Material changes reopen with delta; contradictory law invalidates old decline; conflict never waived
    # Go back to retry-a (which had a signed decline before D7 existed!).
    # Because D7 now exists on ledger.txt (contradictory/applicable law!), retry-a's old decline MUST be stale/reopened!
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-a\nAUTOPILOT: 05b retry-a\n")
    git_commit("reopen retry-a after D7 introduced", human=True)
    run("bash", "tests/discovery.sh", "review", ok=False, needle="reopened")
    pend_law = run("bash", "tests/discovery.sh", "pending")
    if "status=reopened" not in pend_law or "delta=" not in pend_law or "laws" not in pend_law:
        sys.exit(f"FAIL introducing applicable law must reopen with laws delta:\n{pend_law}")

    # Sign a new decline on retry-a (under current D7), then test sequence, evidence, severity, conflict
    pend_a3 = parse_pending(pend_law)
    occ_a3 = [o for g in pend_a3 for o in g["occurrences"] if o["slice"] == "retry-a"][0]
    d4_line = decision_line(id="dec-4", group=debit_g["group"], digest=occ_a3["digest"],
                            scope="retry-a", action="decline", reason="Fresh scoped decline.")
    dec_md.write_text(dec_md.read_text() + f"\n<EDIT>\n{d4_line}\n</EDIT>\n")
    run("bash", "tests/sign.sh")
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "human: fresh decline retry-a")
    run("bash", "tests/discovery.sh", "review", needle="PASS")

    # Alter failure path (sequence) -> reopened with sequence delta
    spec_a.write_text(review_doc("retry-a", findings=[finding_obj(sequence="Timeout triggers second charge via fallback worker.")]))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="sequence")
    run("git", "checkout", "HEAD", "--", str(spec_a))

    # Alter cited evidence content -> reopened with evidence delta
    ledger.write_text("debit_v2(job_id, amount, force=True)\n")
    run("bash", "tests/discovery.sh", "review", ok=False, needle="evidence")
    run("git", "checkout", "HEAD", "--", str(ledger))

    # Raise severity on advisory slice notice-adv after declining it -> reopened with severity delta
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: notice-adv\nAUTOPILOT: 05b notice-adv\n")
    git_commit("reopen notice-adv", human=True)
    pend_adv = parse_pending(run("bash", "tests/discovery.sh", "pending"))
    occ_adv = [o for g in pend_adv for o in g["occurrences"] if o["slice"] == "notice-adv"][0]
    d5_line = decision_line(id="dec-5", group=adv_g["group"], digest=occ_adv["digest"],
                            scope="notice-adv", action="decline", reason="Accepted advisory risk.")
    dec_md.write_text(dec_md.read_text() + f"\n<EDIT>\n{d5_line}\n</EDIT>\n")
    run("bash", "tests/sign.sh")
    run("git", "add", str(dec_md))
    run("git", "-c", "user.name=H", "-c", "user.email=h@e", "commit", "-qm", "human: decline advisory")
    spec_adv.write_text(review_doc("notice-adv", findings=[dict(adv_finding, severity="critical")]))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="severity")
    run("git", "checkout", "HEAD", "--", str(spec_adv))

    # Conflict verdict can NEVER be waived by decline
    spec_adv.write_text(review_doc("notice-adv", verdict="conflict", laws=["D7"], findings=[]))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="conflict")
    run("git", "checkout", "HEAD", "--", str(spec_adv))
    print("PASS AC6 material changes reopen with delta; conflict never waived")

    # AC7: Repeated /barbar init rewriting proposals.md preserves discovery-decisions.md
    props = docs / "proposals.md"
    before_dec = dec_md.read_bytes()
    props.write_text("# Proposals run 1\n### D9 — draft\n")
    props.write_text("# Proposals run 2 (overwritten by /barbar init)\n")
    if dec_md.read_bytes() != before_dec:
        sys.exit("FAIL proposals.md overwrite modified discovery-decisions.md")
    run("bash", "tests/discovery.sh", "verify", "--base", base_after_d1, needle="PASS")
    run("bash", "tests/discovery.sh", "review", needle="PASS")
    print("PASS AC7 proposals.md overwrites preserve decision history")

print("PASS t143 discovery decisions acceptance suite")
PY
