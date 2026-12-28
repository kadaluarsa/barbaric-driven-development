#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t145-law-discovery-execution (v2, after C1–C10 critique).
# Exercises installed copies (install.sh --no-plugin):
#   AC1: same-file debit addition in planned file with green loop, hunk-line evidence enforced on
#        planned-behavior, clean design alone blocked (incl. stop_hook_active=True), critical finding
#        blocks across all gates, pending surfaces execution finding, T143 decision reuse, advisory stays
#        visible without blocking, GENERATE 05b & EXECUTE 06 return n/a.
#   AC2: post-review code edit & mode-only chmod +x invalidate diff_digest (unstaged + staged-only index
#        parity), planned file symlink (T) emits row and fails closed, review-only edit and unrelated
#        regress.md/envelope.md line shifts leave digests unchanged (no cycle / no line-shift churn),
#        law/decision edit invalidates inputs_digest, valid unchanged passes manual & automatic accept.
#   AC3: unexpected writes, deletions, renames (tracing both paths), gradlew edit adding new dep without
#        re-flagging planned dep, newly reached deps/laws/specs/content-hashed regressions & locked
#        decisions/pending proposals with zero command execution, disposition enforcement.
#   AC4: verdict/disposition send_back and post-plan_base frozen spec/oracle edits block accept while
#        manual + t130 autopilot send-back stay unblocked preserving evidence; legitimate send-back
#        spec/plan/oracle updates pass after re-EXECUTE with slice_base preserved and design_digest updated.
#   AC5: DRIFT_GATE (unlisted review path), frozen oracle (t89), and loop.sh block independently; missing
#        plan on due T145 hop fails closed; pre-commit runs before CASCADE_HUMAN=1; missing reader fails
#        closed on due hop while keeping GENERATE->NONE cancellation and send-back unblocked; pre-T145
#        hop (incl. plugin-mode repo without discovery.py at opening) stays n/a across all three gates.
#   AC6: non-Gradle repo, pre-split repo (envelope hop flip without digest churn), shallow clone fails
#        closed, affected.py/watchdog.py/seam.py unchanged, USAGE.md docs.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import hashlib, json, os, re, shutil, subprocess, sys, tempfile, uuid
from pathlib import Path

source = Path.cwd()
env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_", "STUB_"))}
env["DSHARP_CACHE"] = "on"
env["BDD_LOOP_RUNNER"] = "shell"
env["BDD_LOOP_CACHE"] = "off"


def run(*args, ok=True, needle="", cwd=None, extra_env=None, input_text=None):
    e = dict(env)
    if extra_env:
        e.update(extra_env)
    p = subprocess.run(args, cwd=cwd or repo, env=e, input=input_text,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=90)
    if (p.returncode == 0) != ok or (needle and needle.lower() not in p.stdout.lower()):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1500:]}")
    return p.stdout


def git_commit(cwd, msg="fixture", human=False, no_hooks=False):
    run("git", "add", "-A", cwd=cwd)
    extra = {"CASCADE_HUMAN": "1"} if human else None
    args = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org"]
    if no_hooks:
        args += ["-c", "core.hooksPath=/dev/null"]
    args += ["commit", "-qm", msg]
    run(*args, cwd=cwd, extra_env=extra)


def parse_plan_impact(out):
    header, rows = None, []
    for line in out.splitlines():
        if line.startswith("IMPACT "):
            m = re.search(r"^IMPACT\s+slice=(\S+)\s+base=([0-9a-f]{40})\s+digest=([0-9a-f]{64})\s+required=(\d+)\s+hints=(\d+)\s+unknowns=(\d+)", line)
            if not m:
                sys.exit(f"FAIL unparseable IMPACT header: {line}")
            header = dict(slice=m.group(1), base=m.group(2), digest=m.group(3),
                          required=int(m.group(4)), hints=int(m.group(5)), unknowns=int(m.group(6)))
        elif line.startswith("ROW "):
            m = re.search(r"^ROW\s+(\S+)\s+confidence=(\S+)\s+rel=(\S+)\s+source=(\S+)\s+target=(\S+)\s+reason=(.+)$", line)
            if not m:
                sys.exit(f"FAIL unparseable ROW line: {line}")
            rows.append(dict(id=m.group(1), confidence=m.group(2), rel=m.group(3),
                             source=m.group(4), target=m.group(5), reason=m.group(6)))
    if header is None:
        sys.exit(f"FAIL missing IMPACT header:\n{out}")
    return header, rows


def parse_diff_impact(out):
    header, rows = None, []
    for line in out.splitlines():
        if line.startswith("DIFF_IMPACT "):
            m = re.search(
                r"^DIFF_IMPACT\s+slice=(\S+)\s+base=([0-9a-f]{40})\s+"
                r"design_digest=([0-9a-f]{64})\s+inputs_digest=([0-9a-f]{64})\s+"
                r"diff_digest=([0-9a-f]{64})\s+impact_digest=([0-9a-f]{64})\s+"
                r"required=(\d+)\s+hints=(\d+)\s+unknowns=(\d+)$",
                line.strip(),
            )
            if not m:
                sys.exit(f"FAIL unparseable DIFF_IMPACT header: {line}")
            header = dict(
                slice=m.group(1), base=m.group(2),
                design_digest=m.group(3), inputs_digest=m.group(4),
                diff_digest=m.group(5), impact_digest=m.group(6),
                required=int(m.group(7)), hints=int(m.group(8)), unknowns=int(m.group(9)),
            )
        elif line.startswith("ROW "):
            m = re.search(r"^ROW\s+(\S+)\s+confidence=(\S+)\s+rel=(\S+)\s+source=(\S+)\s+target=(\S+)\s+reason=(.+)$", line)
            if not m:
                sys.exit(f"FAIL unparseable ROW line: {line}")
            rows.append(dict(id=m.group(1), confidence=m.group(2), rel=m.group(3),
                             source=m.group(4), target=m.group(5), reason=m.group(6)))
    if header is None:
        sys.exit(f"FAIL missing DIFF_IMPACT header:\n{out}")
    req_c = sum(1 for r in rows if r["confidence"] in ("direct", "dependency"))
    hnt_c = sum(1 for r in rows if r["confidence"] == "hint")
    unk_c = sum(1 for r in rows if r["confidence"] == "unknown")
    if (header["required"], header["hints"], header["unknowns"]) != (req_c, hnt_c, unk_c):
        sys.exit(f"FAIL DIFF_IMPACT counts mismatch: header={header} actual={(req_c, hnt_c, unk_c)}")
    return header, rows


def plan_dispositions(rows):
    disps = {}
    for r in rows:
        if r["confidence"] in ("direct", "dependency"):
            disps[r["id"]] = dict(status="covered", reason=f"Planned check for {r['rel']} on {r['target']}.")
        elif r["confidence"] == "unknown":
            disps[r["id"]] = dict(status="scope_reviewed", reason=f"Reviewed unknown {r['rel']} on {r['target']}.")
    return disps


def design_doc(slug, examined, laws, impact_hdr, impact_rows, **updates):
    obj = dict(
        version=1, slice=slug, phase="design",
        examined=examined, laws=laws,
        interaction="Retry executes inside planned module boundary guarded by existing laws.",
        verdict="clear",
        reason="Planned paths and dependencies reviewed with all required dispositions.",
        findings=[],
        impact=dict(digest=impact_hdr["digest"], dispositions=plan_dispositions(impact_rows)),
    )
    obj.update(updates)
    return f"# Stage 05b — {slug}\n\n## Law discovery\n```json\n{json.dumps(obj, indent=2)}\n```\n"


def exec_dispositions(rows, pb_status="unchanged", pb_line=2, overrides=None):
    disps = {}
    overrides = overrides or {}
    for r in rows:
        if r["id"] in overrides:
            if overrides[r["id"]] is not None:
                disps[r["id"]] = overrides[r["id"]]
            continue
        if r["confidence"] == "unknown":
            disps[r["id"]] = dict(status="scope_reviewed", reason=f"Manually reviewed {r['rel']} for {r['target']}.")
        elif r["rel"] == "planned-behavior":
            ln = pb_line.get(r["target"], 2) if isinstance(pb_line, dict) else pb_line
            disps[r["id"]] = dict(
                status=pb_status,
                evidence=[f"{r['target']}:{ln}"],
                reason=f"Checked diff hunk inside planned path {r['target']}.",
            )
        elif r["confidence"] in ("direct", "dependency"):
            disps[r["id"]] = dict(status="covered", reason=f"Reconciled {r['rel']} on {r['target']}.")
    return disps


def exec_doc(slug, hdr, rows, examined, laws, verdict="clear", reason="Observed diff matches planned constraints.",
             findings=None, dispositions=None, **updates):
    obj = dict(
        version=1, slice=slug, phase="execution",
        base=hdr["base"],
        design_digest=hdr["design_digest"],
        inputs_digest=hdr["inputs_digest"],
        diff_digest=hdr["diff_digest"],
        impact_digest=hdr["impact_digest"],
        examined=examined,
        laws=laws,
        interaction="Reconciled final execution diff against frozen design review and active laws.",
        verdict=verdict,
        reason=reason,
        findings=findings if findings is not None else [],
        dispositions=dispositions if dispositions is not None else exec_dispositions(rows),
    )
    obj.update(updates)
    return f"# Execution review — {slug}\n\n## Execution law discovery\n```json\n{json.dumps(obj, indent=2)}\n```\n"


def write_gradlew(dst: Path, mapping: list[tuple[str, str, str]]):
    lines = [
        "#!/usr/bin/env bash",
        'if [[ "$*" == *bddAffectedProjects* && -n "${BDD_AFFECTED_OUT:-}" ]]; then',
        '  if [[ ! -f local.properties ]]; then echo "missing local.properties" >&2; exit 1; fi',
        '  cat > "$BDD_AFFECTED_OUT" <<\'TSV\'',
    ]
    for mod, d, deps in mapping:
        lines.append(f"{mod}\t{d}\t{deps}")
    lines += ["TSV", "  exit 0", "fi", "exit 0"]
    gw = dst / "gradlew"
    gw.write_text("\n".join(lines) + "\n")
    gw.chmod(0o755)


def stop_hook(cwd: Path, msg="STITCH NEEDED: accept execute for stage 05b, or send back.", active=False):
    payload = json.dumps({
        "cwd": str(cwd),
        "session_id": "s" + uuid.uuid4().hex,
        "prompt_id": "p" + uuid.uuid4().hex,
        "last_assistant_message": msg,
        "stop_hook_active": active,
    })
    out = run(sys.executable, "-B", str(cwd / ".claude/hooks/stop_guard.py"), cwd=cwd, input_text=payload).strip()
    data = json.loads(out) if out else {}
    agent = (data.get("hookSpecificOutput") or {}).get("additionalContext", "") or data.get("reason", "")
    human = data.get("systemMessage", "")
    return agent, human, out


def autopilot_check(cwd: Path, after_hop: str, after_stage: str, after_slice: str, ok=True, needle=""):
    hs = cwd / "docs/cascade/hop-state.md"
    if not hs.exists():
        hs = cwd / "docs/cascade/envelope.md"
    before_txt = hs.read_text()
    after_txt = re.sub(r"^CURRENT_HOP:.*$", f"CURRENT_HOP: {after_hop}", before_txt, flags=re.M)
    after_txt = re.sub(r"^CURRENT_STAGE:.*$", f"CURRENT_STAGE: {after_stage}", after_txt, flags=re.M)
    after_txt = re.sub(r"^CURRENT_SLICE:.*$", f"CURRENT_SLICE: {after_slice}", after_txt, flags=re.M)
    bf = Path(tmp) / f"before-{uuid.uuid4().hex}"
    af = Path(tmp) / f"after-{uuid.uuid4().hex}"
    bf.write_text(before_txt)
    af.write_text(after_txt)
    hs.write_text(after_txt)
    try:
        return run(sys.executable, "-B", str(cwd / "tests/lib/autopilot.py"), str(bf), str(af), str(cwd),
                   cwd=cwd, ok=ok, needle=needle)
    finally:
        hs.write_text(before_txt)


def write_goal(cwd: Path, slug: str, validators: list[str]):
    lines = ["# goal", "", "```", "GOAL_STAGE: 05b", f"GOAL_SLICE: {slug}"]
    lines += [f"VALIDATOR: {v}" for v in validators]
    lines += ["```", ""]
    (cwd / "docs/cascade/goal.md").write_text("\n".join(lines))


def decision_line(dec_id, group, digest, scope, action="decline", law="", reason="Reviewed and accepted risk.", date="2026-12-28", supersedes=""):
    rec = dict(version=1, id=dec_id, group=group, digest=digest, scope=scope,
               action=action, law=law, reason=reason, date=date, supersedes=supersedes)
    return "DECISION: " + json.dumps(rec, separators=(",", ":"))


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # =========================================================================
    # Repo 1: Installed multi-module Gradle repo for AC1, AC2, AC3, AC4, AC5
    # =========================================================================
    repo = Path(tmp) / "gradle-repo"
    run("git", "init", "-q", str(repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, repo / folder)
    for name in ("critique", "diverge"):
        (repo / f"tests/{name}.sh").write_text("exit 0\n")
    (repo / "tests/mutants.sh").unlink()
    run("git", "config", "core.hooksPath", ".githooks", cwd=repo)

    docs = repo / "docs/cascade"
    (docs / "laws").mkdir(parents=True)
    (docs / "plans").mkdir(parents=True)
    for d in ("retry/src", "ledger/src", "audit/src", "billing/src", "tests/ac"):
        (repo / d).mkdir(parents=True)

    (repo / ".gitignore").write_text(".cascade/\nlocal.properties\n")
    (repo / "local.properties").write_text("sdk.dir=/tmp/sdk\n")
    write_gradlew(repo, [
        (":retry", "retry", ":ledger"),
        (":ledger", "ledger", ""),
        (":audit", "audit", ":billing"),
        (":billing", "billing", ""),
    ])
    (repo / "retry/src/retry.py").write_text("def run_retry():\n    return 'ok'\n")
    (repo / "retry/src/old_helper.py").write_text("def legacy():\n    return 1\n")
    (repo / "retry/src/rename_me.py").write_text("def move_me():\n    return 2\n")
    (repo / "ledger/src/debit.py").write_text("def debit(amount):\n    return amount\n")
    (repo / "audit/src/base.py").write_text("def log_audit():\n    return True\n")
    (repo / "billing/src/bill.py").write_text("def charge():\n    return True\n")

    (docs / "envelope.md").write_text(
        "# Envelope\n\n## Laws\n\n<EDIT>\n"
        "### D7 — no double debit\ncheck:  echo law-d7\nbreak:  false\npath: ledger/src/debit.py\n\n"
        "### D8 — audit entries immutable\ncheck:  echo law-d8\nbreak:  false\npath: audit/\n\n"
        "### D9 — billing idempotent\ncheck:  echo law-d9\nbreak:  false\npath: billing/\n"
        "</EDIT>\n\n## Accepted artifacts\n\n<EDIT>\n"
        "- docs/cascade/05b-audit-spec.md\n"
        "</EDIT>\n\n## Locked decisions\n\n<EDIT>\n"
        "- audit/src/hook.py requires explicit review\n"
        "- retry/src/rename_me.py rename requires explicit review\n"
        "</EDIT>\n\n## Settings\n\n<EDIT>\n"
        "- DRIFT_GATE: off\n"
        "</EDIT>\n"
    )
    (docs / "05b-audit-spec.md").write_text(
        "# Audit spec\n\n## Law discovery\n```json\n" + json.dumps({
            "version": 1, "slice": "audit-spec", "phase": "design",
            "examined": ["audit/src/base.py:1"], "laws": ["D8"],
            "interaction": "Audit writes must remain append-only.",
            "verdict": "proposed", "reason": "Pending critical audit-hook invariant.",
            "findings": [{
                "subject": "audit-hook-bypass",
                "severity": "critical",
                "property": "Audit hook must never drop failed writes.",
                "sequence": "Retry triggers audit hook on timeout and drops row.",
                "impact": "Audit trail misses failed debit.",
                "evidence": ["audit/src/base.py:1"],
                "check": "touch EXECUTED_PENDING_CHECK",
                "twin": "touch EXECUTED_PENDING_TWIN",
            }],
        }) + "\n```\n"
    )
    (docs / "regress.md").write_text(
        "# Regress\n\n"
        "REGRESS: bash -c 'touch EXECUTED_REGRESS_AUDIT' audit/src/hook.py\n"
        "REGRESS: ./gradlew :billing:test && touch EXECUTED_REGRESS_BILLING\n"
    )
    (docs / "05b-briefs.md").write_text("# Briefs\n")
    (docs / "05b-briefs-archive.md").write_text("# Archive\n")
    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "seed repo", human=True, no_hooks=True)

    # Open GENERATE 05b retry-exec
    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-exec\n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "open GENERATE retry-exec", human=True)

    # Verify review-exec is n/a on GENERATE 05b and on non-05b stage (EXECUTE 06); invalid subcommand prints usage (0b35afff)
    run("bash", "tests/discovery.sh", "bogus-cmd", cwd=repo, ok=False, needle="usage:")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="n/a")
    hs_gen = (docs / "hop-state.md").read_text()
    (docs / "hop-state.md").write_text(hs_gen.replace("GENERATE", "EXECUTE").replace("05b", "06", 1))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="n/a")
    (docs / "hop-state.md").write_text(hs_gen)

    # Write plan + oracle + design review for retry-exec
    (docs / "plans/05b-retry-exec.md").write_text(
        "# Plan\n\n## In scope this execute\n\n"
        "- `retry/src/retry.py`\n"
        "- `docs/cascade/05b-retry-exec-execution-review.md`\n"
    )
    (repo / "tests/ac/retry_ac.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (repo / "tests/ac/retry_ac.sh").chmod(0o755)
    run("git", "add", "docs/cascade/plans/05b-retry-exec.md", "tests/ac/retry_ac.sh", cwd=repo)
    plan_hdr, plan_rows = parse_plan_impact(run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo))
    (docs / "05b-retry-exec.md").write_text(design_doc("retry-exec", ["retry/src/retry.py:1"], ["D7"], plan_hdr, plan_rows))
    run("bash", "tests/oracle.sh", "--write", "--run", "bash tests/ac/retry_ac.sh", "tests/ac/retry_ac.sh", cwd=repo)
    git_commit(repo, "commit GENERATE retry-exec artifacts")

    # Advance GENERATE -> EXECUTE 05b retry-exec through real pre-commit + autopilot
    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-exec\n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "autopilot open EXECUTE retry-exec")

    # =========================================================================
    # AC1: Second debit inside planned file + hunk evidence + green loop +
    #      stop_hook_active=True (C10) + T143 decision reuse + advisory
    # =========================================================================
    (repo / "retry/src/retry.py").write_text("def run_retry():\n    debit_again()\n    return 'ok'\n")
    write_goal(repo, "retry-exec", ["bash tests/ac/retry_ac.sh", "echo law-d7", "echo law-d8", "echo law-d9"])
    git_commit(repo, "add second debit inside planned file")
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 4/4")

    hdr1, rows1 = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    pb_rows = [r for r in rows1 if r["rel"] == "planned-behavior" and r["target"] == "retry/src/retry.py"]
    if not pb_rows:
        sys.exit(f"FAIL AC1 missing planned-behavior row for retry/src/retry.py: {rows1}")
    pb_id = pb_rows[0]["id"]

    # Clean design alone cannot pass ANY gate (including repeated stop_hook_active=True, C10)
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="execution-review")
    run("bash", "tests/discovery.sh", "review-exec", "--head", cwd=repo, ok=False, needle="execution-review")
    ag, _, raw = stop_hook(repo, active=False)
    if "signed edges remain" in raw or "discovery" not in ag.lower():
        sys.exit(f"FAIL AC1 stop_guard should block missing execution review without continuing autopilot: {raw}")
    ag2, hum2, raw2 = stop_hook(repo, active=True)
    if "signed edges remain" in raw2 or "discovery" not in hum2.lower():
        sys.exit(f"FAIL AC1 stop_guard (stop_hook_active=True) must report to human and never continue autopilot: {raw2}")
    autopilot_check(repo, "GENERATE", "05b", "expand-exec", ok=False, needle="review-exec")

    # Manual accept edge (EXECUTE -> NONE) blocked by pre-commit even with CASCADE_HUMAN=1
    hs_exec = (docs / "hop-state.md").read_text()
    (docs / "hop-state.md").write_text(hs_exec.replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    run("git", "add", "docs/cascade/hop-state.md", cwd=repo)
    run("bash", "tests/discovery.sh", "review-exec", "--edge", cwd=repo, ok=False, needle="execution-review")
    run("bash", ".githooks/pre-commit", cwd=repo, ok=False, needle="discovery", extra_env={"CASCADE_HUMAN": "1"})
    run("git", "reset", "-q", "HEAD", "--", "docs/cascade/hop-state.md", cwd=repo)
    run("git", "checkout", "--", "docs/cascade/hop-state.md", cwd=repo)

    # C1: planned-behavior attestation omitting evidence, empty evidence (09fdc7b5), invalid version (07b2f1b1),
    # invalid finding evidence line 0 (0bde0f14), or citing an unchanged line fails closed!
    exec_rev = docs / "05b-retry-exec-execution-review.md"
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="clear", reason="Wrong schema version.",
        version=2,
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="version")
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="clear", reason="Trying to claim unchanged without evidence.",
        dispositions=exec_dispositions(rows1, overrides={
            pb_id: dict(status="unchanged", reason="No evidence provided.")
        }),
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="evidence")
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="clear", reason="Empty evidence list must fail.",
        dispositions=exec_dispositions(rows1, overrides={
            pb_id: dict(status="unchanged", evidence=[], reason="Empty evidence list.")
        }),
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="evidence")
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="clear", reason="Trying to cite unchanged line 1 instead of changed line 2.",
        dispositions=exec_dispositions(rows1, overrides={
            pb_id: dict(status="unchanged", evidence=["retry/src/retry.py:1"], reason="Cited unchanged header line.")
        }),
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="changed")
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="proposed", reason="Invalid line 0 in finding evidence must fail.",
        findings=[{
            "subject": "bad-line-zero", "severity": "advisory",
            "property": "Must cite positive line.", "sequence": "Line 0 is invalid.",
            "impact": "Misleading evidence.", "evidence": ["retry/src/retry.py:0"],
            "check": "true", "twin": "false",
        }],
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="evidence")

    # New critical finding blocks acceptance even with green loop
    crit_finding = {
        "subject": "double-debit",
        "severity": "critical",
        "property": "Retry must not issue a second debit before checking prior outcome.",
        "sequence": "Timeout on first debit triggers run_retry() -> debit_again().",
        "impact": "Customer charged twice.",
        "evidence": ["retry/src/retry.py:2"],
        "check": "echo check-double-debit",
        "twin": "false",
    }
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="proposed", reason="New debit call inside planned file creates double-debit risk.",
        findings=[crit_finding],
        dispositions=exec_dispositions(rows1, overrides={
            pb_id: dict(status="finding", subject="double-debit", evidence=["retry/src/retry.py:2"],
                        reason="Added second debit in retry.py:2.")
        }),
    ))
    git_commit(repo, "commit execution review with critical finding")
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 4/4")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="double-debit")
    ag, _, raw = stop_hook(repo)
    if "signed edges remain" in raw or "double-debit" not in ag.lower():
        sys.exit(f"FAIL AC1 stop_guard must block critical finding: {raw}")
    autopilot_check(repo, "GENERATE", "05b", "expand-exec", ok=False, needle="double-debit")

    # pending surfaces the committed execution-review finding + digest
    pend_out = run("bash", "tests/discovery.sh", "pending", cwd=repo, needle="double-debit")
    m_grp = re.search(r"^GROUP\s+(double-debit:[0-9a-f]{12})\s+", pend_out, re.M)
    m_dig = re.search(r"occurrence:\s+slice=retry-exec\s+severity=critical\s+status=pending\s+digest=([0-9a-f]{64})", pend_out)
    if not m_grp or not m_dig:
        sys.exit(f"FAIL AC1 pending did not surface execution finding group/digest:\n{pend_out}")
    f_group, f_digest = m_grp.group(1), m_dig.group(1)

    # conflict verdict also blocks
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="conflict", reason="Second debit directly conflicts with D7.",
        findings=[],
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="conflict")

    # Sign T143 DECISION matching exact finding -> inputs_digest changes -> stale inputs_digest fails first!
    (docs / "discovery-decisions.md").write_text(
        "# Discovery decisions\n\n<EDIT>\n"
        + decision_line("DEC-1", f_group, f_digest, "retry-exec", action="decline",
                        reason="Scoped temporary decline for retry-exec.")
        + "\n</EDIT>\n"
    )
    git_commit(repo, "human signs DEC-1 for execution finding", human=True)
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1, rows1,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="proposed", reason="Resolved by DEC-1.",
        findings=[crit_finding],
        dispositions=exec_dispositions(rows1, overrides={
            pb_id: dict(status="finding", subject="double-debit", evidence=["retry/src/retry.py:2"],
                        reason="Added second debit in retry.py:2.")
        }),
    ))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="inputs_digest")

    # Refresh digests AND add an advisory finding -> passes review-exec while pending shows advisory!
    hdr1b, rows1b = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    if hdr1b["inputs_digest"] == hdr1["inputs_digest"]:
        sys.exit("FAIL AC1 signing a decision did not change inputs_digest")
    adv_finding = {
        "subject": "retry-backoff-jitter",
        "severity": "advisory",
        "property": "Retry should add jitter to avoid thundering herd.",
        "sequence": "Concurrent retries wake at the same millisecond.",
        "impact": "Increased backend load.",
        "evidence": ["retry/src/retry.py:1"],
        "check": "echo check-jitter",
        "twin": "false",
    }
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr1b, rows1b,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="proposed", reason="Critical finding declined via DEC-1; advisory jitter noted.",
        findings=[crit_finding, adv_finding],
        dispositions=exec_dispositions(rows1b, overrides={
            pb_id: dict(status="finding", subject="double-debit", evidence=["retry/src/retry.py:2"],
                        reason="Tracked under DEC-1.")
        }),
    ))
    git_commit(repo, "refresh execution review with DEC-1 + advisory")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="PASS")
    run("bash", "tests/discovery.sh", "pending", cwd=repo, needle="retry-backoff-jitter")
    print("PASS  AC1  same-file debit & hunk evidence enforced; stop_hook_active=True & T143 reuse + advisory work")

    # =========================================================================
    # AC2: Post-review code & mode edits invalidate diff_digest, symlink T fails,
    #      review-only edit & regress/envelope line shifts avoid digest churn,
    #      staged/worktree parity, valid unchanged passes manual & automatic
    # =========================================================================
    (repo / "retry/src/retry.py").write_text("def run_retry():\n    return 'ok-unchanged'\n")
    git_commit(repo, "valid unchanged behavior implementation")
    hdr2, rows2 = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr2, rows2,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="clear", reason="Behavior unchanged; no new interactions or proposals required.",
        findings=[],
    ))
    git_commit(repo, "commit clean execution review")
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 4/4")

    # Parity across worktree, --head, and --edge
    hdr2_wt, _ = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    hdr2_hd, _ = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", "--head", cwd=repo))
    (docs / "hop-state.md").write_text(hs_exec.replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    run("git", "add", "docs/cascade/hop-state.md", cwd=repo)
    hdr2_ed, _ = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", "--edge", cwd=repo))
    run("git", "reset", "-q", "HEAD", "--", "docs/cascade/hop-state.md", cwd=repo)
    run("git", "checkout", "--", "docs/cascade/hop-state.md", cwd=repo)
    for k in ("design_digest", "inputs_digest", "diff_digest", "impact_digest"):
        if not (hdr2_wt[k] == hdr2_hd[k] == hdr2_ed[k]):
            sys.exit(f"FAIL AC2 digest {k} mismatch across worktree/head/edge: {hdr2_wt[k]} / {hdr2_hd[k]} / {hdr2_ed[k]}")

    # Review-only edit avoids digest cycle; C8: inserting lines in regress.md does not churn digests
    exec_rev.write_text(exec_doc(
        "retry-exec", hdr2, rows2,
        examined=["retry/src/retry.py:2"], laws=["D7"],
        verdict="clear", reason="Edited review wording only; digests must stay identical.",
        findings=[],
    ))
    reg_orig = (docs / "regress.md").read_text()
    (docs / "regress.md").write_text("# Regress\n\nREGRESS: true\n\n" + reg_orig.split("\n\n", 1)[1])
    hdr2_rev, _ = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    if hdr2_rev["diff_digest"] != hdr2["diff_digest"] or hdr2_rev["impact_digest"] != hdr2["impact_digest"]:
        sys.exit("FAIL AC2 review-only edit or regress.md line shift changed diff_digest or impact_digest!")
    (docs / "regress.md").write_text(reg_orig)
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="PASS")
    git_commit(repo, "review-only wording polish")
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 4/4")

    # C9: Mode-only post-review edit (chmod +x) invalidates diff_digest
    (repo / "retry/src/retry.py").chmod(0o755)
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="diff_digest")
    (repo / "retry/src/retry.py").chmod(0o644)
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="PASS")

    # C9: Replacing planned file with a symlink (T) emits planned-behavior row and fails closed
    retry_bytes = (repo / "retry/src/retry.py").read_bytes()
    (repo / "retry/src/retry.py").unlink()
    (repo / "retry/src/retry.py").symlink_to("old_helper.py")
    hdr_sym, rows_sym = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    if not any(r["rel"] == "planned-behavior" and r["target"] == "retry/src/retry.py" for r in rows_sym):
        sys.exit(f"FAIL AC2 symlink type-change on planned file missing planned-behavior row: {rows_sym}")
    exec_rev.write_text(exec_doc("retry-exec", hdr_sym, rows_sym, ["retry/src/retry.py:1"], ["D7"],
                                 dispositions=exec_dispositions(rows_sym, pb_line=1)))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False)
    (repo / "retry/src/retry.py").unlink()
    (repo / "retry/src/retry.py").write_bytes(retry_bytes)
    run("git", "checkout", "HEAD", "--", "docs/cascade/05b-retry-exec-execution-review.md", cwd=repo)

    # Post-review unstaged edit invalidates diff_digest across CLI, Stop, autopilot
    (repo / "retry/src/retry.py").write_text("def run_retry():\n    return 'sneaky-post-review'\n")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="diff_digest")
    ag, _, raw = stop_hook(repo)
    if "signed edges remain" in raw or "diff_digest" not in ag.lower():
        sys.exit(f"FAIL AC2 stop_guard missed post-review unstaged edit: {raw}")
    autopilot_check(repo, "GENERATE", "05b", "expand-exec", ok=False, needle="diff_digest")

    # Staged-only index edit (worktree restored!) caught by --edge and pre-commit
    run("git", "add", "retry/src/retry.py", cwd=repo)
    (repo / "retry/src/retry.py").write_text("def run_retry():\n    return 'ok-unchanged'\n")
    (docs / "hop-state.md").write_text(hs_exec.replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    run("git", "add", "docs/cascade/hop-state.md", cwd=repo)
    run("bash", "tests/discovery.sh", "review-exec", "--edge", cwd=repo, ok=False, needle="diff_digest")
    run("bash", ".githooks/pre-commit", cwd=repo, ok=False, needle="diff_digest", extra_env={"CASCADE_HUMAN": "1"})
    run("git", "reset", "-q", "HEAD", "--", "retry/src/retry.py", "docs/cascade/hop-state.md", cwd=repo)
    run("git", "checkout", "--", "docs/cascade/hop-state.md", cwd=repo)

    # Manual accept (EXECUTE -> NONE) in a clone passes without a new proposal
    manual_clone = Path(tmp) / "manual-accept"
    shutil.copytree(repo, manual_clone)
    m_hs = manual_clone / "docs/cascade/hop-state.md"
    m_hs.write_text(m_hs.read_text().replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    git_commit(manual_clone, "human accepts retry-exec manually", human=True)

    # Automatic accept (EXECUTE retry-exec -> GENERATE expand-exec) passes without CASCADE_HUMAN=1
    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: expand-exec\n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "autopilot accept retry-exec -> GENERATE expand-exec")
    print("PASS  AC2  code+mode invalidation, symlink T, no cycle/line-shift churn, manual & autopilot accept pass")

    # =========================================================================
    # AC3: Unexpected writes, deletions, renames, gradlew dep edit (C6),
    #      newly reached deps/laws/specs/content-hashed regress & locked/pending
    # =========================================================================
    (docs / "plans/05b-expand-exec.md").write_text(
        "# Plan\n\n## In scope this execute\n\n"
        "- `retry/src/retry.py`\n"
        "- `gradlew`\n"
        "- `docs/cascade/05b-expand-exec-execution-review.md`\n"
    )
    (repo / "tests/ac/expand_ac.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (repo / "tests/ac/expand_ac.sh").chmod(0o755)
    run("git", "add", "docs/cascade/plans/05b-expand-exec.md", "tests/ac/expand_ac.sh", cwd=repo)
    p3_hdr, p3_rows = parse_plan_impact(run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo))
    (docs / "05b-expand-exec.md").write_text(design_doc("expand-exec", ["retry/src/retry.py:1"], ["D7"], p3_hdr, p3_rows))
    run("bash", "tests/oracle.sh", "--write", "--run", "bash tests/ac/expand_ac.sh", "tests/ac/expand_ac.sh", cwd=repo)
    git_commit(repo, "commit GENERATE expand-exec artifacts")

    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: expand-exec\n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "autopilot open EXECUTE expand-exec")

    # C6: Legitimately edit gradlew during EXECUTE to add :retry -> :billing (preserving planned :retry -> :ledger!),
    # PLUS unexpected write (audit/src/hook.py), deletion (old_helper.py), rename (rename_me.py -> billing/src/renamed.py)
    write_gradlew(repo, [
        (":retry", "retry", ":ledger,:billing"),
        (":ledger", "ledger", ""),
        (":audit", "audit", ":billing"),
        (":billing", "billing", ""),
    ])
    (repo / "retry/src/retry.py").write_text("def run_retry():\n    return 'expanded'\n")
    (repo / "audit/src/hook.py").write_text("def audit_hook():\n    return True\n")
    (repo / "retry/src/old_helper.py").unlink()
    run("git", "mv", "retry/src/rename_me.py", "billing/src/renamed.py", cwd=repo)
    write_goal(repo, "expand-exec", ["bash tests/ac/expand_ac.sh", "echo law-d7", "echo law-d8", "echo law-d9"])
    git_commit(repo, "apply gradlew dep edit, unexpected write, delete, and rename")
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 4/4")

    hdr3, rows3 = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    for marker in ("EXECUTED_PENDING_CHECK", "EXECUTED_PENDING_TWIN", "EXECUTED_REGRESS_AUDIT", "EXECUTED_REGRESS_BILLING"):
        if (repo / marker).exists():
            sys.exit(f"FAIL AC3 impact --diff executed extracted command: {marker}")

    rels = {(r["rel"], r["target"]) for r in rows3}
    # C6: already-planned :ledger and D7 must NOT be re-flagged as new-* after gradlew edit!
    if ("new-module-dependency", ":ledger") in rels or ("new-law-dependency", "D7") in rels:
        sys.exit(f"FAIL AC3 C6 already-planned :ledger/D7 falsely flagged as new-* after gradlew edit: {rows3}")
    need_pairs = [
        ("planned-behavior", "retry/src/retry.py"),
        ("planned-behavior", "gradlew"),
        ("unexpected-write", "audit/src/hook.py"),
        ("path-deleted", "retry/src/old_helper.py"),
        ("path-renamed", "billing/src/renamed.py"),
        ("new-module-dependency", ":billing"),
        ("new-law-path", "D8"),
        ("new-law-path", "D9"),
        ("new-accepted-spec", "docs/cascade/05b-audit-spec.md"),
    ]
    for pair in need_pairs:
        if pair not in rels:
            sys.exit(f"FAIL AC3 missing expected diff impact row {pair}; got:\n{rows3}")
    if not any(r["rel"] == "path-renamed" and r["source"] == "retry/src/rename_me.py" and r["target"] == "billing/src/renamed.py" for r in rows3):
        sys.exit(f"FAIL AC3 path-renamed row missing old->new pair: {rows3}")
    # Both audit/src/hook.py AND the rename source retry/src/rename_me.py must match locked decisions (10d70f0d)!
    locked_rows = [r for r in rows3 if r["rel"] == "new-locked-decision" and r["target"].startswith("locked:")]
    if len(locked_rows) < 2:
        sys.exit(f"FAIL AC3 expected >=2 content-hashed new-locked-decision rows (incl. rename old_p): {rows3}")
    # Path-matched regression must specifically emit direct new-regression-command (04a08f97)!
    if not any(r["rel"] == "new-regression-command" and r["target"].startswith("regress:") for r in rows3):
        sys.exit(f"FAIL AC3 missing content-hashed new-regression-command row: {rows3}")
    pend_rows = [r for r in rows3 if r["rel"].startswith("new-pending-")]
    if not pend_rows:
        sys.exit(f"FAIL AC3 missing new-pending-* row: {rows3}")
    d8_row = next(r for r in rows3 if r["rel"] == "new-law-path" and r["target"] == "D8")
    unexp_row = next(r for r in rows3 if r["rel"] == "unexpected-write" and r["target"] == "audit/src/hook.py")
    pb_lines3 = {"retry/src/retry.py": 2, "gradlew": 5}

    rev3 = docs / "05b-expand-exec-execution-review.md"
    # Omitted required row blocks
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3, overrides={unexp_row["id"]: None})))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle=unexp_row["id"])
    # Placeholder reason blocks
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3, overrides={unexp_row["id"]: dict(status="covered", reason="TBD")})))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="reason")
    # Critical new-pending-* dismissed as unrelated blocks
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3, overrides={pend_rows[0]["id"]: dict(status="unrelated", reason="Trying to ignore.")})))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="unrelated")
    # Covered new-law-* without citing law in laws blocks
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D9"],
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3)))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle=d8_row["id"])
    # Unknown disposition key blocks
    bad_disps = exec_dispositions(rows3, pb_line=pb_lines3)
    bad_disps["IMP-deadbeef"] = dict(status="covered", reason="Bogus row.")
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"], dispositions=bad_disps))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="unknown")
    # Valid full dispositions pass
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3)))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="PASS")
    git_commit(repo, "commit valid expand-exec execution review")
    print("PASS  AC3  gradlew dep edit, unexpected writes, deletes, renames, new interactions enforced")

    # =========================================================================
    # AC4: send_back verdict/disposition, frozen spec/oracle tamper rejection,
    #      manual + t130 send-back unblocked preserving evidence, C7 send-back
    #      spec/plan/oracle update passes re-EXECUTE with slice_base preserved
    # =========================================================================
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             verdict="send_back", reason="Needs new acceptance test in oracle.",
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3)))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="send_back")
    ag, _, raw = stop_hook(repo)
    if "signed edges remain" in raw or "send_back" not in ag.lower():
        sys.exit(f"FAIL AC4 stop_guard must block verdict send_back: {raw}")
    autopilot_check(repo, "GENERATE", "05b", "next-slice", ok=False, needle="send_back")
    rev3.write_text(exec_doc("expand-exec", hdr3, rows3, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             dispositions=exec_dispositions(rows3, pb_line=pb_lines3, overrides={
                                 unexp_row["id"]: dict(status="send_back", reason="Needs oracle update.")
                             })))
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="send_back")
    git_commit(repo, "record send_back evidence in execution review")

    # Post-plan_base frozen spec edit during EXECUTE is rejected by review-exec
    spec3_orig = (docs / "05b-expand-exec.md").read_text()
    (docs / "05b-expand-exec.md").write_text(spec3_orig + "\n<!-- illicit edit -->\n")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="frozen")
    (docs / "05b-expand-exec.md").write_text(spec3_orig)

    # Post-plan_base frozen oracle edit during EXECUTE is rejected by BOTH pre-commit (t89) and review-exec
    oracle3_orig = (repo / "tests/ac/expand_ac.sh").read_text()
    (repo / "tests/ac/expand_ac.sh").write_text("#!/usr/bin/env bash\n# tampered\nexit 0\n")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="frozen")
    run("git", "add", "tests/ac/expand_ac.sh", cwd=repo)
    run("bash", ".githooks/pre-commit", cwd=repo, ok=False, needle="frozen oracle")
    run("git", "reset", "-q", "HEAD", "--", "tests/ac/expand_ac.sh", cwd=repo)
    (repo / "tests/ac/expand_ac.sh").write_text(oracle3_orig)

    # t130 autopilot send-back (EXECUTE expand-exec -> GENERATE expand-exec) stays unblocked
    t130_clone = Path(tmp) / "t130-clone"
    shutil.copytree(repo, t130_clone)
    (t130_clone / "tests/mutants.sh").write_text(
        "#!/usr/bin/env bash\necho 'FAIL  survivor deadbeef  dummy'\nexit 1\n"
    )
    (t130_clone / "tests/mutants.sh").chmod(0o755)
    write_goal(t130_clone, "expand-exec", ["bash tests/ac/expand_ac.sh", "bash tests/mutants.sh", "echo law-d7", "echo law-d8", "echo law-d9"])
    git_commit(t130_clone, "add failing mutant for t130 send-back", no_hooks=True)
    autopilot_check(t130_clone, "GENERATE", "05b", "expand-exec", ok=True, needle="allowed edge")
    t130_hs = t130_clone / "docs/cascade/hop-state.md"
    t130_hs.write_text(t130_hs.read_text().replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: GENERATE"))
    git_commit(t130_clone, "autopilot t130 send-back preserves execution review")
    if not (t130_clone / "docs/cascade/05b-expand-exec-execution-review.md").is_file():
        sys.exit("FAIL AC4 send-back lost execution review evidence")

    # Manual send-back EXECUTE -> GENERATE preserves evidence, allows legitimate spec+plan+oracle edits (C7!)
    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: expand-exec\n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "human send-back expand-exec to GENERATE", human=True)
    if not rev3.is_file():
        sys.exit("FAIL AC4 manual send-back did not preserve execution review")
    (docs / "plans/05b-expand-exec.md").write_text(
        "# Plan\n\n## In scope this execute\n\n"
        "- `retry/src/retry.py`\n"
        "- `gradlew`\n"
        "- `audit/src/hook.py`\n"
        "- `billing/src/renamed.py`\n"
        "- `docs/cascade/05b-expand-exec-execution-review.md`\n"
    )
    # C7: update the frozen oracle during send-back GENERATE and re-pin it!
    (repo / "tests/ac/expand_ac.sh").write_text("#!/usr/bin/env bash\n# updated during send-back GENERATE\nexit 0\n")
    (repo / "tests/ac/expand_ac.sh").chmod(0o755)
    run("bash", "tests/oracle.sh", "--write", "--run", "bash tests/ac/expand_ac.sh", "tests/ac/expand_ac.sh", cwd=repo)
    run("git", "add", "docs/cascade/plans/05b-expand-exec.md", "tests/ac/expand_ac.sh", "docs/cascade/05b-expand-exec.oracle", cwd=repo)
    p3b_hdr, p3b_rows = parse_plan_impact(run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo))
    (docs / "05b-expand-exec.md").write_text(design_doc("expand-exec", ["retry/src/retry.py:1", "audit/src/hook.py:1"],
                                                        ["D7", "D8", "D9"], p3b_hdr, p3b_rows))
    git_commit(repo, "update plan, oracle, and design review after send-back")
    (docs / "hop-state.md").write_text(
        "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: expand-exec\n\n<EDIT>\n"
        "AUTOPILOT: 05b retry-exec, 05b expand-exec, 05b next-slice\n</EDIT>\n"
    )
    git_commit(repo, "re-open EXECUTE expand-exec")
    hdr3b, rows3b = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=repo))
    if hdr3b["base"] != hdr3["base"]:
        sys.exit(f"FAIL AC4 slice_base moved after send-back: before={hdr3['base']} after={hdr3b['base']}")
    if hdr3b["design_digest"] == hdr3["design_digest"]:
        sys.exit("FAIL AC4 design_digest did not update to new hop_open design after send-back")
    # C7: send-back GENERATE artifacts unchanged since plan_base must NOT appear as unexpected-write!
    for gen_art in ("docs/cascade/05b-expand-exec.md", "docs/cascade/plans/05b-expand-exec.md",
                    "docs/cascade/05b-expand-exec.oracle", "tests/ac/expand_ac.sh"):
        if any(r["rel"] == "unexpected-write" and r["target"] == gen_art for r in rows3b):
            sys.exit(f"FAIL AC4 C7 send-back GENERATE artifact {gen_art} falsely flagged as unexpected-write: {rows3b}")
    # Old review with old design_digest must fail
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, ok=False, needle="design_digest")
    # Refresh valid execution review for AC5
    pb_lines3b = {"retry/src/retry.py": 2, "gradlew": 5, "audit/src/hook.py": 1}
    rev3.write_text(exec_doc("expand-exec", hdr3b, rows3b, ["audit/src/hook.py:1"], ["D7", "D8", "D9"],
                             dispositions=exec_dispositions(rows3b, pb_line=pb_lines3b)))
    git_commit(repo, "commit refreshed execution review after send-back")
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 4/4")
    run("bash", "tests/discovery.sh", "review-exec", cwd=repo, needle="PASS")
    print("PASS  AC4  send_back & post-plan_base tamper blocked; send-back spec/oracle update & slice_base preserved")

    # =========================================================================
    # AC5: DRIFT_GATE, loop, oracle block independently; C3 missing plan fails
    #      closed; pre-commit before CASCADE_HUMAN=1; C4/C5 cancellation,
    #      missing reader fail-closed vs pre-T145 plugin-mode n/a
    # =========================================================================
    # 5a: DRIFT_GATE: on blocks unlisted execution review file EVEN WITH valid review-exec & loop
    drift_clone = Path(tmp) / "drift-clone"
    shutil.copytree(repo, drift_clone)
    env_d = drift_clone / "docs/cascade/envelope.md"
    env_d.write_text(env_d.read_text().replace("- DRIFT_GATE: off", "- DRIFT_GATE: on"))
    git_commit(drift_clone, "enable DRIFT_GATE", human=True, no_hooks=True)
    d_hs = drift_clone / "docs/cascade/hop-state.md"
    d_hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: drift-slice\n\n<EDIT>\nAUTOPILOT: 05b drift-slice, 05b next-slice\n</EDIT>\n")
    git_commit(drift_clone, "open GENERATE drift-slice", human=True, no_hooks=True)
    (drift_clone / "docs/cascade/05b-drift-slice.md").write_text(
        "# Drift slice\n\n## In scope this execute\n\n- `retry/src/retry.py`\n"
    )
    run("git", "add", "docs/cascade/05b-drift-slice.md", cwd=drift_clone)
    dp_hdr, dp_rows = parse_plan_impact(run("bash", "tests/discovery.sh", "impact", "--plan", cwd=drift_clone))
    (drift_clone / "docs/cascade/05b-drift-slice.md").write_text(
        design_doc("drift-slice", ["retry/src/retry.py:1"], ["D7"], dp_hdr, dp_rows)
        + "\n## In scope this execute\n\n- `retry/src/retry.py`\n"
    )
    (drift_clone / "tests/ac/drift_ac.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
    (drift_clone / "tests/ac/drift_ac.sh").chmod(0o755)
    run("bash", "tests/oracle.sh", "--write", "--run", "bash tests/ac/drift_ac.sh", "tests/ac/drift_ac.sh", cwd=drift_clone)
    git_commit(drift_clone, "commit drift-slice design", no_hooks=True)
    d_hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: drift-slice\n\n<EDIT>\nAUTOPILOT: 05b drift-slice, 05b next-slice\n</EDIT>\n")
    git_commit(drift_clone, "open EXECUTE drift-slice", human=True, no_hooks=True)
    (drift_clone / "retry/src/retry.py").write_text("def run_retry():\n    return 'drift-test'\n")
    write_goal(drift_clone, "drift-slice", ["bash tests/ac/drift_ac.sh", "echo law-d7", "echo law-d8", "echo law-d9"])
    git_commit(drift_clone, "edit retry.py in drift-slice")
    dhdr, drows = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=drift_clone))
    (drift_clone / "docs/cascade/05b-drift-slice-execution-review.md").write_text(
        exec_doc("drift-slice", dhdr, drows, ["retry/src/retry.py:2"], ["D7"])
    )
    git_commit(drift_clone, "commit valid execution review not listed in plan")
    run("bash", "tests/loop.sh", cwd=drift_clone, needle="LOOP 4/4")
    run("bash", "tests/discovery.sh", "review-exec", cwd=drift_clone, needle="PASS")
    ag, _, _ = stop_hook(drift_clone)
    if "DRIFT REFUSED" not in ag or "05b-drift-slice-execution-review.md" not in ag:
        sys.exit(f"FAIL AC5 DRIFT_GATE must block unlisted execution review independently: {ag}")
    autopilot_check(drift_clone, "GENERATE", "05b", "next-slice", ok=False, needle="scope gate")

    # 5b: C3 — Omitting the slice plan on a due T145 hop fails closed instead of returning n/a!
    noplan_clone = Path(tmp) / "noplan-clone"
    shutil.copytree(repo, noplan_clone)
    np_hs = noplan_clone / "docs/cascade/hop-state.md"
    np_hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: noplan-slice\n\n<EDIT>\nAUTOPILOT: 05b noplan-slice, 05b next-slice\n</EDIT>\n")
    (noplan_clone / "docs/cascade/05b-noplan-slice.md").write_text(
        "# Noplan\n\n## Law discovery\n```json\n" + json.dumps({
            "version": 1, "slice": "noplan-slice", "phase": "design",
            "examined": ["retry/src/retry.py:1"], "laws": ["D7"],
            "interaction": "No plan section written.", "verdict": "clear",
            "reason": "Omitted plan.", "findings": [],
        }) + "\n```\n"
    )
    git_commit(noplan_clone, "open EXECUTE noplan-slice without plan", human=True, no_hooks=True)
    run("bash", "tests/discovery.sh", "review-exec", cwd=noplan_clone, ok=False, needle="missing plan")

    # 5c: Loop failure blocks independently even when execution review is valid
    loop_clone = Path(tmp) / "loop-clone"
    shutil.copytree(repo, loop_clone)
    write_goal(loop_clone, "expand-exec", ["bash tests/ac/expand_ac.sh", "false", "echo law-d7", "echo law-d8", "echo law-d9"])
    run("bash", "tests/loop.sh", cwd=loop_clone, ok=False, needle="FAIL  false")
    run("bash", "tests/discovery.sh", "review-exec", cwd=loop_clone, needle="PASS")
    autopilot_check(loop_clone, "GENERATE", "05b", "next-slice", ok=False, needle="loop.sh is not n/n")
    lc_hs = loop_clone / "docs/cascade/hop-state.md"
    lc_hs.write_text(re.sub(r"^AUTOPILOT:.*$", "AUTOPILOT:", lc_hs.read_text(), flags=re.M))
    ag, _, _ = stop_hook(loop_clone)
    if "without evidence" not in ag.lower() and "loop.sh" not in ag.lower():
        sys.exit(f"FAIL AC5 failing loop must still block stop_guard independently: {ag}")

    # 5d: pre-commit tripwire proves review-exec --edge runs BEFORE CASCADE_HUMAN=1
    trip_clone = Path(tmp) / "trip-clone"
    shutil.copytree(repo, trip_clone)
    hook = trip_clone / ".githooks/pre-commit"
    code = hook.read_text()
    marker = 'if [[ "${CASCADE_HUMAN:-}" == "1" ]]'
    if code.count(marker) != 1:
        sys.exit("FAIL AC5 pre-commit authorization boundary moved")
    hook.write_text(code.replace(marker, 'echo REACHED_AUTH\n' + marker))
    (trip_clone / "docs/cascade/05b-expand-exec-execution-review.md").unlink()
    t_hs = trip_clone / "docs/cascade/hop-state.md"
    t_hs.write_text(t_hs.read_text().replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    run("git", "add", "docs/cascade/hop-state.md", "docs/cascade/05b-expand-exec-execution-review.md", cwd=trip_clone)
    out_bad = run("bash", ".githooks/pre-commit", cwd=trip_clone, ok=False, needle="discovery")
    if "REACHED_AUTH" in out_bad:
        sys.exit("FAIL AC5 pre-commit reached CASCADE_HUMAN=1 before review-exec --edge refused")
    run("git", "checkout", "HEAD", "--", "docs/cascade/05b-expand-exec-execution-review.md", cwd=trip_clone)
    run("git", "add", "docs/cascade/05b-expand-exec-execution-review.md", cwd=trip_clone)
    run("bash", ".githooks/pre-commit", cwd=trip_clone, ok=False, needle="REACHED_AUTH")

    # 5e: Missing reader fails closed on due hop; send-back & GENERATE->NONE cancellation stay unblocked (C4/C5)
    miss_clone = Path(tmp) / "miss-clone"
    shutil.copytree(repo, miss_clone)
    (miss_clone / "tests/lib/discovery.py").unlink()
    ag, _, raw = stop_hook(miss_clone)
    if "signed edges remain" in raw or "missing reader" not in ag.lower():
        sys.exit(f"FAIL AC5 stop_guard must fail closed on missing discovery.py: {raw}")
    autopilot_check(miss_clone, "GENERATE", "05b", "next-slice", ok=False, needle="missing reader")
    m_hs2 = miss_clone / "docs/cascade/hop-state.md"
    orig_mhs = m_hs2.read_text()
    m_hs2.write_text(orig_mhs.replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    run("git", "add", "docs/cascade/hop-state.md", cwd=miss_clone)
    run("bash", ".githooks/pre-commit", cwd=miss_clone, ok=False, needle="missing reader")
    # Send-back (EXECUTE expand-exec -> GENERATE expand-exec) stays unblocked
    m_hs2.write_text(orig_mhs.replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: GENERATE"))
    run("git", "add", "docs/cascade/hop-state.md", cwd=miss_clone)
    sb_out = run("bash", ".githooks/pre-commit", cwd=miss_clone, ok=False)
    if "FAIL discovery" in sb_out:
        sys.exit(f"FAIL AC5 send-back must not be blocked by discovery missing reader:\n{sb_out}")
    # Commit send-back as human, then verify GENERATE -> NONE cancellation stays unblocked even with missing reader (C4)
    git_commit(miss_clone, "human send-back with missing reader", human=True)
    m_hs2.write_text(orig_mhs.replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    git_commit(miss_clone, "human cancels GENERATE -> NONE with missing reader", human=True)

    # Restore discovery.py on fresh clone and delete only discovery.sh -> still fails closed on due hop
    miss_sh = Path(tmp) / "miss-sh"
    shutil.copytree(repo, miss_sh)
    (miss_sh / "tests/discovery.sh").unlink()
    ag, _, raw = stop_hook(miss_sh)
    if "signed edges remain" in raw or "discovery.sh" not in ag.lower():
        sys.exit(f"FAIL AC5 stop_guard must fail closed on missing discovery.sh: {raw}")
    autopilot_check(miss_sh, "GENERATE", "05b", "next-slice", ok=False, needle="discovery.sh")

    # 5f: C2/C5 — Pre-T145 repo (plugin-mode skew: NO discovery.py at opening commit!) stays n/a across all 3 gates
    old_repo = Path(tmp) / "pre-t145-repo"
    run("git", "init", "-q", str(old_repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, old_repo / folder)
    (old_repo / "tests/discovery.sh").unlink()
    (old_repo / "tests/lib/discovery.py").unlink()
    (old_repo / "tests/oracle.sh").unlink()
    (old_repo / "tests/lib/oracle.py").unlink()
    run("git", "config", "core.hooksPath", ".githooks", cwd=old_repo)
    (old_repo / "docs/cascade").mkdir(parents=True)
    (old_repo / ".gitignore").write_text(".cascade/\n")
    (old_repo / "docs/cascade/envelope.md").write_text("# Envelope\n\n## Laws\n\n<EDIT>\n</EDIT>\n")
    (old_repo / "docs/cascade/hop-state.md").write_text(
        "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: legacy\n\n<EDIT>\nAUTOPILOT: 05b legacy, 05b next\n</EDIT>\n"
    )
    write_goal(old_repo, "legacy", ["true"])
    git_commit(old_repo, "init pre-t145 repo without discovery", human=True, no_hooks=True)
    run("bash", "tests/loop.sh", cwd=old_repo, needle="LOOP 1/1")
    ag_old, hum_old, raw_old = stop_hook(old_repo)
    if "missing reader" in raw_old.lower() or "FAIL discovery" in raw_old:
        sys.exit(f"FAIL AC5 C5 pre-T145 plugin-mode repo falsely blocked by stop_guard: {raw_old}")
    autopilot_check(old_repo, "GENERATE", "05b", "next", ok=True, needle="allowed edge")
    old_hs = old_repo / "docs/cascade/hop-state.md"
    old_hs.write_text(old_hs.read_text().replace("CURRENT_HOP: EXECUTE", "CURRENT_HOP: NONE"))
    git_commit(old_repo, "pre-t145 manual accept succeeds", human=True)

    # 5g: Opened under T144 (discovery.py without review-exec) then upgraded to T145 -> n/a (02c25b60)
    t144_repo = Path(tmp) / "t144-upgrade-repo"
    run("git", "init", "-q", str(t144_repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, t144_repo / folder)
    (t144_repo / "tests/lib/discovery.py").write_text("# T144 discovery reader placeholder\n")
    (t144_repo / "docs/cascade").mkdir(parents=True)
    (t144_repo / ".gitignore").write_text(".cascade/\n")
    (t144_repo / "docs/cascade/envelope.md").write_text("# Envelope\n\n## Laws\n\n<EDIT>\n</EDIT>\n")
    (t144_repo / "docs/cascade/hop-state.md").write_text(
        "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: pre-t145\n\n<EDIT>\nAUTOPILOT:\n</EDIT>\n"
    )
    git_commit(t144_repo, "open EXECUTE under T144 before T145", human=True, no_hooks=True)
    shutil.copy2(installed / "tests/lib/discovery.py", t144_repo / "tests/lib/discovery.py")
    run("bash", "tests/discovery.sh", "review-exec", cwd=t144_repo, needle="n/a (opened before execution discovery)")
    print("PASS  AC5  DRIFT_GATE/loop/oracle/missing-plan/pre-commit/missing-reader/cancel/pre-T145 n/a verified")

    # =========================================================================
    # AC6: Non-Gradle repo, pre-split repo, shallow clone, untouched files, USAGE
    # =========================================================================
    ng = Path(tmp) / "nongradle-repo"
    run("git", "init", "-q", str(ng), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, ng / folder)
    for name in ("critique", "diverge", "oracle"):
        (ng / f"tests/{name}.sh").write_text("exit 0\n")
    run("git", "config", "core.hooksPath", ".githooks", cwd=ng)
    ng_docs = ng / "docs/cascade"
    (ng_docs / "laws").mkdir(parents=True)
    (ng_docs / "plans").mkdir(parents=True)
    (ng / "app").mkdir()
    (ng / ".gitignore").write_text(".cascade/\n")
    (ng / "app/main.py").write_text("def main():\n    return 1\n")
    (ng_docs / "envelope.md").write_text(
        "# Envelope\n\n## Laws\n\n<EDIT>\n"
        "### D2 — global\ncheck:  echo law-d2\nbreak:  false\n"
        "</EDIT>\n"
    )
    (ng_docs / "hop-state.md").write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: ng-slice\n\n<EDIT>\nAUTOPILOT: \n</EDIT>\n")
    git_commit(ng, "init non-gradle", human=True, no_hooks=True)
    (ng_docs / "plans/05b-ng-slice.md").write_text("# Plan\n\n## In scope this execute\n\n- `app/main.py`\n- `docs/cascade/05b-ng-slice-execution-review.md`\n")
    run("git", "add", "docs/cascade/plans/05b-ng-slice.md", cwd=ng)
    ng_ph, ng_pr = parse_plan_impact(run("bash", "tests/discovery.sh", "impact", "--plan", cwd=ng))
    (ng_docs / "05b-ng-slice.md").write_text(design_doc("ng-slice", ["app/main.py:1"], ["D2"], ng_ph, ng_pr))
    git_commit(ng, "commit ng design")
    (ng_docs / "hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: ng-slice\n\n<EDIT>\nAUTOPILOT: \n</EDIT>\n")
    git_commit(ng, "open EXECUTE ng-slice", human=True)
    (ng / "app/main.py").write_text("def main():\n    return 2\n")
    git_commit(ng, "edit app/main.py")
    ng_dh, ng_dr = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=ng))
    if not any(r["confidence"] == "unknown" and r["rel"] == "missing-map" for r in ng_dr):
        sys.exit(f"FAIL AC6 non-Gradle repo missing missing-map unknown row: {ng_dr}")
    (ng_docs / "05b-ng-slice-execution-review.md").write_text(
        exec_doc("ng-slice", ng_dh, ng_dr, ["app/main.py:2"], ["D2"])
    )
    git_commit(ng, "commit ng execution review")
    run("bash", "tests/discovery.sh", "review-exec", cwd=ng, needle="PASS")

    # Shallow clone hiding opening commit fails closed
    sh_repo = Path(tmp) / "shallow-repo"
    run("git", "clone", "--depth", "1", f"file://{ng}", str(sh_repo), cwd=tmp)
    run("bash", "tests/discovery.sh", "impact", "--diff", cwd=sh_repo, ok=False, needle="shallow")
    run("bash", "tests/discovery.sh", "review-exec", cwd=sh_repo, ok=False, needle="history")

    # Manual accept on non-Gradle repo passes
    (ng_docs / "hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: \nCURRENT_SLICE: \n\n<EDIT>\nAUTOPILOT: \n</EDIT>\n")
    git_commit(ng, "accept ng-slice manually", human=True)

    # Pre-split repo (hop state in envelope.md) accepts hop flip without digest churn, law edit invalidates inputs_digest
    ps = Path(tmp) / "presplit-repo"
    run("git", "init", "-q", str(ps), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, ps / folder)
    for name in ("critique", "diverge", "oracle"):
        (ps / f"tests/{name}.sh").write_text("exit 0\n")
    run("git", "config", "core.hooksPath", ".githooks", cwd=ps)
    ps_docs = ps / "docs/cascade"
    (ps_docs / "laws").mkdir(parents=True)
    (ps_docs / "plans").mkdir(parents=True)
    (ps / "app").mkdir()
    (ps / ".gitignore").write_text(".cascade/\n")
    (ps / "app/main.py").write_text("def main():\n    return 1\n")
    ps_env_tpl = (
        "CURRENT_HOP: {hop}\nCURRENT_STAGE: {stage}\nCURRENT_SLICE: {sl}\n\n"
        "## Laws\n\n<EDIT>\n### D2 — global\ncheck:  {chk}\nbreak:  false\n</EDIT>\n"
    )
    (ps_docs / "envelope.md").write_text(ps_env_tpl.format(hop="GENERATE", stage="05b", sl="ps-slice", chk="echo law-d2"))
    git_commit(ps, "init presplit", human=True, no_hooks=True)
    (ps_docs / "plans/05b-ps-slice.md").write_text("# Plan\n\n## In scope this execute\n\n- `app/main.py`\n- `docs/cascade/05b-ps-slice-execution-review.md`\n")
    run("git", "add", "docs/cascade/plans/05b-ps-slice.md", cwd=ps)
    ps_ph, ps_pr = parse_plan_impact(run("bash", "tests/discovery.sh", "impact", "--plan", cwd=ps))
    (ps_docs / "05b-ps-slice.md").write_text(design_doc("ps-slice", ["app/main.py:1"], ["D2"], ps_ph, ps_pr))
    git_commit(ps, "commit presplit design")
    (ps_docs / "envelope.md").write_text(ps_env_tpl.format(hop="EXECUTE", stage="05b", sl="ps-slice", chk="echo law-d2"))
    git_commit(ps, "open EXECUTE presplit", human=True)
    (ps / "app/main.py").write_text("def main():\n    return 3\n")
    git_commit(ps, "edit presplit code")
    ps_dh, ps_dr = parse_diff_impact(run("bash", "tests/discovery.sh", "impact", "--diff", cwd=ps))
    (ps_docs / "05b-ps-slice-execution-review.md").write_text(
        exec_doc("ps-slice", ps_dh, ps_dr, ["app/main.py:2"], ["D2"])
    )
    git_commit(ps, "commit presplit execution review")
    (ps_docs / "envelope.md").write_text(ps_env_tpl.format(hop="EXECUTE", stage="05b", sl="ps-slice", chk="echo law-d2-v2"))
    run("bash", "tests/discovery.sh", "review-exec", cwd=ps, ok=False, needle="inputs_digest")
    (ps_docs / "envelope.md").write_text(ps_env_tpl.format(hop="NONE", stage="", sl="", chk="echo law-d2"))
    git_commit(ps, "accept presplit slice manually", human=True)

    # Baseline files untouched & USAGE.md documents T145
    expected_sha = {
        "tests/lib/affected.py": "1c1c4480ad2a88fe15ae397538775395636ed18c78f3ae771a304bd67fd90eb5",
        "tests/lib/watchdog.py": "49b6ec5d7e7fda28e4fe9dd017f0f9572827121aedb14079b6d5ae05416f231e",
        ".claude/hooks/seam.py": "b024c9a1c67d0210ccb394ae860dd7dfdb7a055c44b17ada895b37e6e906024d",
    }
    for rel, want in expected_sha.items():
        got = hashlib.sha256((source / rel).read_bytes()).hexdigest()
        if got != want:
            sys.exit(f"FAIL AC6 {rel} was modified: expected {want}, got {got}")
    usage = (source / "USAGE.md").read_text()
    for term in ("impact --diff", "review-exec", "execution-review.md"):
        if term not in usage:
            sys.exit(f"FAIL AC6 USAGE.md missing {term!r}")
    print("PASS  AC6  non-Gradle, pre-split, shallow fail-closed, protected files untouched, USAGE.md documented")
PY
