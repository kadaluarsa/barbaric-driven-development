#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t144-law-discovery-impact.
# Exercises installed copies: synthetic multi-module Gradle repo (requiring ignored local.properties),
# cycles, truncation prioritizing required rows, accepted-artifact + hop-state history vs draft/send-back,
# zero command execution (including link_law), non-Gradle project, build-file snapshot divergence,
# fail-closed missing inputs, disposition gating across review/--head/--edge, and unchanged affected.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

source = Path.cwd()
env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_", "STUB_"))}


def run(*args, ok=True, needle="", cwd=None, extra_env=None):
    e = dict(env)
    if extra_env:
        e.update(extra_env)
    p = subprocess.run(args, cwd=cwd or repo, env=e, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True, timeout=60)
    if (p.returncode == 0) != ok or (needle and needle.lower() not in p.stdout.lower()):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1200:]}")
    return p.stdout


def git_commit(cwd, msg="fixture", human=False):
    run("git", "add", "-A", cwd=cwd)
    extra = {"CASCADE_HUMAN": "1"} if human else None
    run("git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org",
        "commit", "-qm", msg, cwd=cwd, extra_env=extra)


def parse_impact(out):
    header = None
    rows = []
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


def review_doc(slug, impact=None, **updates):
    obj = dict(
        version=1,
        slice=slug,
        phase="design",
        examined=["retry/retry.py:1"],
        laws=["D7"],
        interaction="Retry invokes ledger debit after a lost response while cancellation runs.",
        verdict="clear",
        reason="Existing D7 guards ledger debit and every impacted surface is dispositioned.",
        findings=[],
    )
    if impact is not None:
        obj["impact"] = impact
    obj.update(updates)
    return f"# Stage 05b — {slug}\n\n## Law discovery\n```json\n{json.dumps(obj)}\n```\n"


def make_dispositions(rows, skip_id=None):
    disps = {}
    for r in rows:
        if r["id"] == skip_id:
            continue
        if r["confidence"] in ("direct", "dependency"):
            disps[r["id"]] = dict(status="covered", reason=f"Checked {r['rel']} on {r['target']} under D7.")
        elif r["confidence"] == "unknown":
            disps[r["id"]] = dict(status="scope_reviewed", reason=f"Manually reviewed unknown {r['rel']} for {r['target']}.")
    return disps


def write_gradlew(dst: Path, mapping: list[tuple[str, str, str]]):
    # Require an ignored local.properties file so C1 proves worktree, --head and --edge agree in real Gradle repos.
    lines = ["#!/usr/bin/env bash",
             'if [[ "$*" == *bddAffectedProjects* && -n "${BDD_AFFECTED_OUT:-}" ]]; then',
             '  if [[ -n "${STUB_AFFECTED_FAIL:-}" ]]; then echo "map boom" >&2; exit 1; fi',
             '  if [[ ! -f local.properties ]]; then echo "missing local.properties" >&2; exit 1; fi',
             '  cat > "$BDD_AFFECTED_OUT" <<\'TSV\'']
    for mod, d, deps in mapping:
        lines.append(f"{mod}\t{d}\t{deps}")
    lines += ["TSV", "  exit 0", "fi", "exit 0"]
    gw = dst / "gradlew"
    gw.write_text("\n".join(lines) + "\n")
    gw.chmod(0o755)


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # ---------- AC1, AC2, AC3, AC4, AC5a, AC6: Synthetic multi-module Gradle repo ----------
    repo = Path(tmp) / "gradle-repo"
    run("git", "init", "-q", str(repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, repo / folder)
    for name in ("critique", "diverge", "oracle"):
        (repo / f"tests/{name}.sh").write_text("exit 0\n")
    run("git", "config", "core.hooksPath", ".githooks", cwd=repo)

    docs = repo / "docs/cascade"
    (docs / "laws").mkdir(parents=True)
    (docs / "plans").mkdir(parents=True)
    for mod in ("retry", "ledger", "web"):
        (repo / mod).mkdir(parents=True)
    (repo / ".gitignore").write_text("local.properties\n")
    (repo / "local.properties").write_text("sdk.dir=/fake/sdk\n")
    (repo / "retry/retry.py").write_text("def retry_job(): pass\n")
    (repo / "retry/shared.py").write_text("def shared_state(): pass\n")
    (repo / "ledger/debit.py").write_text("def post_debit(): pass\n")
    (repo / "web/home.py").write_text("def index(): pass\n")
    (repo / "gone.txt").write_text("deleted before retry-job opens\n")
    (repo / "docs/notes.md").write_text("# Notes\nThe word retry and ledger appear here in unrelated prose.\n")

    write_gradlew(repo, [
        (":retry", "retry", ":ledger"),
        (":ledger", "ledger", ""),
        (":web", "web", ""),
    ])

    env_md = docs / "envelope.md"
    env_md.write_text(
        "# Envelope\n\n## Locked decisions\n<EDIT>\n"
        "- Retry module `retry/retry.py` MUST preserve idempotency keys.\n"
        "</EDIT>\n\n## Accepted artifacts\n<EDIT>\n"
        "- docs/cascade/05b-cancel.md — stage 05b — 2026-12-20\n"
        "- docs/cascade/05b-ledger-dep.md — stage 05b — 2026-12-21\n"
        "</EDIT>\n"
    )
    (docs / "laws/ledger.md").write_text(
        "<EDIT>\n### D7 — At most one debit per logical job\n"
        "check:  ./gradlew :ledger:test --tests p.D7\n"
        "break:  INV_MUTANT=D7 ./gradlew :ledger:test --tests p.D7 --rerun\n"
        "path:   ledger/debit.py\n</EDIT>\n"
    )
    (docs / "laws/web.md").write_text(
        "<EDIT>\n### D8 — Web health endpoint stays 200\n"
        "check:  ./gradlew :web:test --tests p.D8\n"
        "break:  INV_MUTANT=D8 ./gradlew :web:test --tests p.D8 --rerun\n"
        "path:   web/home.py\n</EDIT>\n"
    )
    # Directory-scoped unrelated law D10 (path: web/) kills _path_hit and-or mutation on target.endswith("/")
    (docs / "laws/webdir.md").write_text(
        "<EDIT>\n### D10 — Web directory stays clean\n"
        "check:  ./gradlew :web:test --tests p.D10\n"
        "break:  INV_MUTANT=D10 ./gradlew :web:test --tests p.D10 --rerun\n"
        "path:   web/\n</EDIT>\n"
    )
    # D9 has a shell side-effect check to prove impact --plan NEVER executes link_law commands!
    (docs / "laws/trap.md").write_text(
        "<EDIT>\n### D9 — Side-effect trap law\n"
        "check:  touch EXECUTED_LINKED_LAW\n"
        "break:  false\n"
        "path:   web/home.py\n</EDIT>\n"
    )
    (docs / "regress.md").write_text(
        "# Regression suite\n\n### cancel\n"
        "REGRESS: bash tests/run_cancel.sh retry/shared.py && touch EXECUTED_REGRESS\n"
        "REGRESS: ./gradlew :ledger:test --tests p.LedgerRegress\n"
    )
    # Accepted via envelope Accepted artifacts (with critical pending finding on retry/shared.py)
    (docs / "05b-cancel.md").write_text(
        review_doc("cancel", examined=["retry/shared.py:1"], laws=["D7"],
                   verdict="proposed", reason="Cancel races retry on shared state.",
                   findings=[dict(subject="cancel-race", severity="critical",
                                  property="Cancel stops pending retries.",
                                  sequence="Cancel commits while retry reads open job.",
                                  impact="Stale retry double-debits after cancel.",
                                  evidence=["retry/shared.py:1"],
                                  check="touch EXECUTED_FINDING",
                                  twin="Disable cancel lock")])
    )
    # Accepted via hop-state EXECUTE -> NONE history (NOT in Accepted artifacts!)
    (docs / "05b-hist-acc.md").write_text(
        review_doc("hist-acc", examined=["retry/shared.py:1"], laws=["D7"], verdict="proposed",
                   reason="Historical slice accepted via hop-state history.",
                   findings=[dict(subject="linked-item", severity="advisory",
                                  property="Linked law test stays static.",
                                  sequence="Replay hits retry/shared.py.",
                                  impact="Minor delay.",
                                  evidence=["retry/shared.py:1"],
                                  check="true", twin="false")])
    )
    # Sent-back spec (EXECUTE -> GENERATE of same slice) -> MUST remain draft, NOT accepted!
    (docs / "05b-sentback.md").write_text(
        review_doc("sentback", examined=["retry/shared.py:1"], laws=[], verdict="clear",
                   reason="Sent-back spec sharing retry/shared.py.", findings=[])
    )
    # Accepted spec touching ONLY ledger/debit.py (reached via dependency, not direct path!)
    (docs / "05b-ledger-dep.md").write_text(
        review_doc("ledger-dep", examined=["ledger/debit.py:1"], laws=["D7"], verdict="clear",
                   reason="Ledger debit spec reached via :retry -> :ledger dependency.", findings=[])
    )
    # Prior spec citing a file deleted later -> tests allow_missing=True resilience in impact pending scan
    (docs / "05b-gone-ev.md").write_text(
        review_doc("gone-ev", examined=["gone.txt:1"], laws=[], verdict="proposed",
                   reason="Historical finding referencing a file removed later.",
                   findings=[dict(subject="gone-ev-item", severity="advisory",
                                  property="Removed file check stays safe.",
                                  sequence="Old file was removed.",
                                  impact="Low.",
                                  evidence=["gone.txt:1"],
                                  check="true", twin="false")])
    )
    # Plain unaccepted draft spec -> MUST remain draft!
    (docs / "05b-draft-x.md").write_text(
        review_doc("draft-x", examined=["retry/shared.py:1"], laws=[], verdict="clear",
                   reason="Unaccepted draft touching retry/shared.py.", findings=[])
    )

    hs = docs / "hop-state.md"
    # Build hop-state history: hist-acc EXECUTE -> NONE (accepted); sentback EXECUTE -> GENERATE (NOT accepted)
    hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: hist-acc\n")
    git_commit(repo, "execute hist-acc", human=True)
    # Sign a discovery decision (link_law -> D9 trap!) on hist-acc's finding + prove discovery-decision row & zero exec
    pend_hist = run("bash", "tests/discovery.sh", "pending", cwd=repo)
    gm = re.search(r"GROUP\s+(linked-item:[0-9a-f]+).*?slice=hist-acc\s+severity=advisory\s+status=pending\s+digest=([0-9a-f]{64})", pend_hist, re.S)
    if not gm:
        sys.exit(f"FAIL could not read hist-acc pending digest:\n{pend_hist}")
    dec_rec = dict(version=1, id="dec-hist-1", group=gm.group(1), digest=gm.group(2),
                   scope="hist-acc", action="link_law", law="D9",
                   reason="Linked to D9 for static check test.", date="2026-12-27", supersedes="")
    (docs / "discovery-decisions.md").write_text(f"<EDIT>\nDECISION: {json.dumps(dec_rec, separators=(',', ':'))}\n</EDIT>\n")
    hs.write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: hist-acc\n")
    run("git", "add", "-A", cwd=repo)
    run("git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org",
        "-c", "core.hooksPath=/dev/null", "commit", "-qm", "accept hist-acc to NONE and record decision",
        cwd=repo, extra_env={"CASCADE_HUMAN": "1"})

    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: sentback\n")
    git_commit(repo, "generate sentback", human=True)
    hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: sentback\n")
    git_commit(repo, "execute sentback", human=True)
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: sentback\n")
    git_commit(repo, "send back sentback", human=True)
    hs.write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: sentback\n")
    git_commit(repo, "cancel sentback", human=True)
    run("git", "rm", "-q", "gone.txt", cwd=repo)
    git_commit(repo, "remove gone.txt", human=True)

    base_for_affected = run("git", "rev-parse", "HEAD", cwd=repo).strip()

    # Open GENERATE retry-job
    hs.write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-job\nAUTOPILOT: 05b retry-job\n")
    plan = docs / "plans/05b-retry-job.md"
    plan.write_text(
        "# Stage 05b — PLAN\n\n## In scope this execute\n"
        "- [ ] Update `retry/retry.py` and `retry/shared.py` (`D1`, `validate()`, `owner`, `touch EXECUTED_PLAN`)\n"
    )
    spec = docs / "05b-retry-job.md"
    spec.write_text(review_doc("retry-job"))
    git_commit(repo, "open GENERATE retry-job", human=True)

    # Usage validation
    run("bash", "tests/discovery.sh", "impact", ok=False, needle="usage:", cwd=repo)
    run("bash", "tests/discovery.sh", "impact", "--plan", "--bogus", ok=False, needle="usage:", cwd=repo)

    # AC1: Run impact --plan twice -> byte-identical stable ordering and IDs; zero execution
    imp_out_1 = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo)
    imp_out_2 = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo)
    if imp_out_1 != imp_out_2:
        sys.exit(f"FAIL impact --plan output not deterministic:\n{imp_out_1}\n---\n{imp_out_2}")
    if any((repo / f).exists() for f in ("EXECUTED_REGRESS", "EXECUTED_FINDING", "EXECUTED_PLAN", "EXECUTED_LINKED_LAW")):
        sys.exit("FAIL impact --plan executed a command extracted from a document or linked law")

    hdr, rows = parse_impact(imp_out_1)
    if hdr["required"] != sum(1 for r in rows if r["confidence"] in ("direct", "dependency")):
        sys.exit(f"FAIL IMPACT header required count mismatch: {hdr}")
    if hdr["hints"] != sum(1 for r in rows if r["confidence"] == "hint"):
        sys.exit(f"FAIL IMPACT header hints count mismatch: {hdr}")
    if hdr["unknowns"] != sum(1 for r in rows if r["confidence"] == "unknown"):
        sys.exit(f"FAIL IMPACT header unknowns count mismatch: {hdr}")
    # Non-path tokens like D1, validate(), owner MUST NOT become unmapped-path unknowns!
    if any(r["rel"] == "unmapped-path" for r in rows):
        sys.exit(f"FAIL non-path tokens (D1, validate(), owner) were misparsed as planned paths:\n{imp_out_1}")

    for want_conf, want_rel, want_sub in [
        ("dependency", "module-dependency", ":ledger"),
        ("dependency", "law-dependency", "D7"),
        ("dependency", "accepted-spec", "docs/cascade/05b-ledger-dep.md"),
        ("direct", "accepted-spec", "docs/cascade/05b-cancel.md"),
        ("direct", "accepted-spec", "docs/cascade/05b-hist-acc.md"),
        ("direct", "locked-decision", "docs/cascade/envelope.md"),
        ("direct", "discovery-decision", "dec-hist-1"),
        ("direct", "regression-command", "docs/cascade/regress.md"),
        ("dependency", "regression-dependency", "docs/cascade/regress.md"),
        ("direct", "pending-proposal", "cancel-race:"),
    ]:
        if not any(r["confidence"] == want_conf and r["rel"] == want_rel and want_sub in r["target"] for r in rows):
            sys.exit(f"FAIL missing expected impact row ({want_conf}, {want_rel}, *{want_sub}*):\n{imp_out_1}")
    if any(r["target"] in ("D8", "D10") and r["confidence"] in ("direct", "dependency") for r in rows):
        sys.exit(f"FAIL unrelated law D8/D10 matched:\n{imp_out_1}")
    print("PASS AC1 multi-module plan reaches ledger dep, D7, artifact+history accepted specs, locked+discovery decisions, regress, pending; zero exec")

    # AC2: Unrelated same-word doc, unaccepted draft spec AND sent-back spec stay advisory hints only
    if not any(r["confidence"] == "hint" and r["rel"] == "text-hint" and r["target"] == "docs/notes.md" for r in rows):
        sys.exit(f"FAIL expected advisory text-hint for docs/notes.md:\n{imp_out_1}")
    if any(r["target"] == "docs/notes.md" and r["confidence"] != "hint" for r in rows):
        sys.exit(f"FAIL unrelated docs/notes.md promoted above hint:\n{imp_out_1}")
    for draft_path in ("docs/cascade/05b-draft-x.md", "docs/cascade/05b-sentback.md"):
        if not any(r["confidence"] == "hint" and r["rel"] == "draft-spec" and r["target"] == draft_path for r in rows):
            sys.exit(f"FAIL expected draft-spec hint for {draft_path}:\n{imp_out_1}")
        if any(r["target"] == draft_path and r["confidence"] != "hint" for r in rows):
            sys.exit(f"FAIL {draft_path} was inferred accepted:\n{imp_out_1}")
    print("PASS AC2 unrelated same-word doc, draft spec, and sent-back spec stay advisory hints")

    # AC3: Review disposition gating across review, --head, and --edge
    run("bash", "tests/discovery.sh", "review", ok=False, needle="impact", cwd=repo)

    direct_row = next(r for r in rows if r["confidence"] == "direct" and r["rel"] == "accepted-spec")
    dep_law_row = next(r for r in rows if r["confidence"] == "dependency" and r["rel"] == "law-dependency" and r["target"] == "D7")
    crit_pend_row = next(r for r in rows if r["confidence"] == "direct" and r["rel"] == "pending-proposal")
    full_disps = make_dispositions(rows)

    # Omit direct row -> blocked on worktree review, committed --head, and staged --edge!
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=make_dispositions(rows, skip_id=direct_row["id"]))))
    run("bash", "tests/discovery.sh", "review", ok=False, needle=direct_row["id"], cwd=repo)
    save_before_bad = run("git", "rev-parse", "HEAD", cwd=repo).strip()
    git_commit(repo, "commit omitted disposition")
    run("bash", "tests/discovery.sh", "review", "--head", ok=False, needle=direct_row["id"], cwd=repo)
    hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-job\nAUTOPILOT: 05b retry-job\n")
    run("git", "add", str(hs), cwd=repo)
    run("bash", "tests/discovery.sh", "review", "--edge", ok=False, needle=direct_row["id"], cwd=repo)
    run("git", "reset", "-q", "--hard", save_before_bad, cwd=repo)

    # Omit dependency row -> blocked
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=make_dispositions(rows, skip_id=dep_law_row["id"]))))
    run("bash", "tests/discovery.sh", "review", ok=False, needle=dep_law_row["id"], cwd=repo)

    # Stale digest -> blocked on review, --head, and --edge
    spec.write_text(review_doc("retry-job", impact=dict(digest="0" * 64, dispositions=full_disps)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="digest", cwd=repo)
    git_commit(repo, "commit stale digest")
    run("bash", "tests/discovery.sh", "review", "--head", ok=False, needle="digest", cwd=repo)
    hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-job\nAUTOPILOT: 05b retry-job\n")
    run("git", "add", str(hs), cwd=repo)
    run("bash", "tests/discovery.sh", "review", "--edge", ok=False, needle="digest", cwd=repo)
    run("git", "reset", "-q", "--hard", save_before_bad, cwd=repo)

    # Placeholder reason -> blocked
    bad_disps = dict(full_disps)
    bad_disps[direct_row["id"]] = dict(status="unrelated", reason="TODO")
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=bad_disps)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="reason", cwd=repo)

    # status=finding without matching subject in findings -> blocked
    bad_disps = dict(full_disps)
    bad_disps[direct_row["id"]] = dict(status="finding", subject="nonexistent", reason="Claims a finding exists.")
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=bad_disps)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="subject", cwd=repo)

    # status=covered on law row D7 without D7 in review.laws -> blocked
    spec.write_text(review_doc("retry-job", laws=[], impact=dict(digest=hdr["digest"], dispositions=full_disps)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="D7", cwd=repo)

    # Dismissing a critical pending-proposal as unrelated -> blocked
    bad_disps = dict(full_disps)
    bad_disps[crit_pend_row["id"]] = dict(status="unrelated", reason="Ignoring critical open proposal.")
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=bad_disps)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="critical", cwd=repo)

    # Non-dict dispositions -> blocked
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=[])))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="dispositions must be an object", cwd=repo)

    # Extra unknown row ID -> blocked
    bad_disps = dict(full_disps)
    bad_disps["IMP-deadbeef"] = dict(status="unrelated", reason="Not in report.")
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=bad_disps)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="IMP-deadbeef", cwd=repo)

    # Complete dispositions (omitting advisory hints!) -> PASS across review, --head, --edge (even with ignored local.properties!)
    spec.write_text(review_doc("retry-job", impact=dict(digest=hdr["digest"], dispositions=full_disps)))
    run("bash", "tests/discovery.sh", "review", needle="PASS", cwd=repo)
    git_commit(repo, "commit valid impact review")
    hdr2, _ = parse_impact(run("bash", "tests/discovery.sh", "impact", "--plan", "--head", cwd=repo))
    if hdr2["base"] != hdr["base"] or hdr2["digest"] != hdr["digest"]:
        sys.exit(f"FAIL impact base/digest drifted across GENERATE commit: {hdr} vs {hdr2}")
    run("bash", "tests/discovery.sh", "review", "--head", needle="PASS", cwd=repo)
    hs.write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: retry-job\nAUTOPILOT: 05b retry-job\n")
    run("git", "add", str(hs), cwd=repo)
    run("bash", "tests/discovery.sh", "impact", "--plan", "--edge", needle=f"digest={hdr['digest']}", cwd=repo)
    run("bash", "tests/discovery.sh", "review", "--edge", needle="PASS", cwd=repo)
    run("git", "reset", "-q", "--hard", "HEAD", cwd=repo)
    print("PASS AC3 disposition gating across review, --head and --edge; critical/law/subject checks; stable base+digest")

    # AC4: Dependency cycles terminate cleanly + >100 rows drop hints first and require scope_reviewed for truncated
    save_gradle = run("git", "rev-parse", "HEAD", cwd=repo).strip()
    write_gradlew(repo, [
        (":retry", "retry", ":ledger"),
        (":ledger", "ledger", ":retry"),  # cycle!
        (":web", "web", ""),
    ])
    cyc_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo)
    _, cyc_rows = parse_impact(cyc_out)
    if not any(r["rel"] == "module-dependency" and r["target"] == ":ledger" for r in cyc_rows):
        sys.exit(f"FAIL cycle run lost :ledger dependency:\n{cyc_out}")

    many_dir = repo / "docs/many"
    many_dir.mkdir(parents=True)
    for i in range(105):
        (many_dir / f"note_{i:03d}.md").write_text(f"# Note {i}\nretry reference {i}\n")
    run("git", "add", "docs/many", cwd=repo)
    trunc_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo)
    trunc_hdr, trunc_rows = parse_impact(trunc_out)
    trunc_row = next((r for r in trunc_rows if r["confidence"] == "unknown" and r["rel"] == "truncated"), None)
    if not trunc_row or len(trunc_rows) > 101:
        sys.exit(f"FAIL >100 rows did not cap and emit truncated unknown:\n{trunc_out}")
    # Direct/dependency rows must still be preserved ahead of dropped hints!
    if not any(r["rel"] == "module-dependency" and r["target"] == ":ledger" for r in trunc_rows):
        sys.exit("FAIL truncation hid required dependency row behind hints")
    # Omitting scope_reviewed for truncated blocks review; providing it passes!
    spec.write_text(review_doc("retry-job", impact=dict(digest=trunc_hdr["digest"], dispositions=make_dispositions(trunc_rows, skip_id=trunc_row["id"]))))
    run("bash", "tests/discovery.sh", "review", ok=False, needle=trunc_row["id"], cwd=repo)
    spec.write_text(review_doc("retry-job", impact=dict(digest=trunc_hdr["digest"], dispositions=make_dispositions(trunc_rows))))
    run("bash", "tests/discovery.sh", "review", needle="PASS", cwd=repo)
    run("git", "reset", "-q", "--hard", save_gradle, cwd=repo)
    shutil.rmtree(many_dir, ignore_errors=True)
    print("PASS AC4 cycle termination; >100 rows drops hints first and gates truncated scope_reviewed")

    # AC5a: Failing Gradle map, diverged snapshot/worktree gradlew on --head, unmapped non-doc path, shallow clone, missing required inputs
    fail_map_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo, extra_env={"STUB_AFFECTED_FAIL": "1"})
    _, fm_rows = parse_impact(fail_map_out)
    if not any(r["confidence"] == "unknown" and r["rel"] == "missing-map" for r in fm_rows):
        sys.exit(f"FAIL failing Gradle map did not emit missing-map unknown:\n{fail_map_out}")

    # Unstaged edit to tracked gradlew makes --head emit missing-map unknown
    (repo / "gradlew").write_text((repo / "gradlew").read_text() + "# unstaged change\n")
    div_out = run("bash", "tests/discovery.sh", "impact", "--plan", "--head", cwd=repo)
    _, div_rows = parse_impact(div_out)
    if not any(r["confidence"] == "unknown" and r["rel"] == "missing-map" for r in div_rows):
        sys.exit(f"FAIL diverged worktree gradlew did not emit missing-map on --head:\n{div_out}")
    run("git", "checkout", "HEAD", "--", "gradlew", cwd=repo)

    plan.write_text("# Plan\n\n## In scope this execute\n- [ ] Update `retry/retry.py` and `stray/extra.py`\n")
    unmap_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=repo)
    _, um_rows = parse_impact(unmap_out)
    if not any(r["confidence"] == "unknown" and r["rel"] == "unmapped-path" and "stray/extra.py" in r["target"] for r in um_rows):
        sys.exit(f"FAIL unmapped non-doc planned path did not emit unmapped-path unknown:\n{unmap_out}")
    run("git", "reset", "-q", "--hard", save_gradle, cwd=repo)

    # Shallow clone hides hop history -> impact --plan emits ambiguous-status unknown (while review still fails due())
    shallow = Path(tmp) / "shallow"
    run("git", "clone", "--quiet", "--no-local", "--depth", "1", str(repo), str(shallow), cwd=tmp)
    (shallow / "local.properties").write_text("sdk.dir=/fake/sdk\n")
    sh_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=shallow)
    _, sh_rows = parse_impact(sh_out)
    if not any(r["confidence"] == "unknown" and r["rel"] == "ambiguous-status" for r in sh_rows):
        sys.exit(f"FAIL shallow repo did not emit ambiguous-status unknown:\n{sh_out}")

    # Missing required inputs fail closed (never empty clean report)
    plan.write_text("# Plan with only non-path tokens\n\n## In scope this execute\n- [ ] Check `D1` and `validate()`\n")
    run("bash", "tests/discovery.sh", "impact", "--plan", ok=False, needle="planned", cwd=repo)
    plan.unlink()
    run("bash", "tests/discovery.sh", "impact", "--plan", ok=False, needle="plan", cwd=repo)
    run("git", "checkout", "HEAD", "--", str(plan), cwd=repo)
    # Missing envelope fails closed
    env_md.unlink()
    run("bash", "tests/discovery.sh", "impact", "--plan", ok=False, needle="envelope", cwd=repo)
    run("git", "checkout", "HEAD", "--", str(env_md), cwd=repo)
    # Duplicate law IDs fail closed
    (docs / "laws/dup.md").write_text((docs / "laws/ledger.md").read_text())
    run("git", "add", str(docs / "laws/dup.md"), cwd=repo)
    run("bash", "tests/discovery.sh", "impact", "--plan", ok=False, needle="duplicate", cwd=repo)
    run("git", "reset", "-q", "--hard", save_gradle, cwd=repo)
    (docs / "laws/dup.md").unlink(missing_ok=True)

    # AC5b: Non-Gradle project emits missing-map unknown, requires scope_reviewed, and completes cleanly
    nongradle = Path(tmp) / "nongradle"
    run("git", "init", "-q", str(nongradle), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, nongradle / folder)
    ng_docs = nongradle / "docs/cascade"
    (ng_docs / "laws").mkdir(parents=True)
    (ng_docs / "plans").mkdir(parents=True)
    (nongradle / "src").mkdir()
    (nongradle / "src/app.py").write_text("def run(): pass\n")
    (ng_docs / "envelope.md").write_text("# Envelope\n")
    (ng_docs / "laws/app.md").write_text("<EDIT>\n### D1 — App stays safe\ncheck: true\nbreak: false\npath: src/app.py\n</EDIT>\n")
    (ng_docs / "laws/global.md").write_text("<EDIT>\n### D2 — Global invariant without path\ncheck: true\nbreak: false\n</EDIT>\n")
    (ng_docs / "hop-state.md").write_text("CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: init\n")
    git_commit(nongradle, "non-gradle base", human=True)
    (ng_docs / "hop-state.md").write_text("CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: ng-slice\n")
    (ng_docs / "plans/05b-ng-slice.md").write_text("# Plan\n\n## In scope this execute\n- [ ] Edit `src/app.py`\n")
    ng_spec = ng_docs / "05b-ng-slice.md"
    ng_spec.write_text(review_doc("ng-slice", examined=["src/app.py:1"], laws=["D1", "D2"]))
    git_commit(nongradle, "non-gradle open ng-slice", human=True)

    ng_out = run("bash", "tests/discovery.sh", "impact", "--plan", cwd=nongradle)
    ng_hdr, ng_rows = parse_impact(ng_out)
    unk = next((r for r in ng_rows if r["confidence"] == "unknown" and r["rel"] == "missing-map"), None)
    law_r = next((r for r in ng_rows if r["confidence"] == "direct" and r["target"] == "D1"), None)
    glob_r = next((r for r in ng_rows if r["confidence"] == "direct" and r["rel"] == "law-global" and r["target"] == "D2"), None)
    if not unk or not law_r or not glob_r:
        sys.exit(f"FAIL non-gradle missing expected missing-map unknown, D1 direct, or D2 global row:\n{ng_out}")
    ng_spec.write_text(review_doc("ng-slice", examined=["src/app.py:1"], laws=["D1", "D2"],
                                  impact=dict(digest=ng_hdr["digest"], dispositions=make_dispositions(ng_rows, skip_id=unk["id"]))))
    run("bash", "tests/discovery.sh", "review", ok=False, needle=unk["id"], cwd=nongradle)
    wrong_unk = make_dispositions(ng_rows)
    wrong_unk[unk["id"]] = dict(status="unrelated", reason="Not scope_reviewed.")
    ng_spec.write_text(review_doc("ng-slice", examined=["src/app.py:1"], laws=["D1", "D2"],
                                  impact=dict(digest=ng_hdr["digest"], dispositions=wrong_unk)))
    run("bash", "tests/discovery.sh", "review", ok=False, needle="scope_reviewed", cwd=nongradle)
    ng_spec.write_text(review_doc("ng-slice", examined=["src/app.py:1"], laws=["D1", "D2"],
                                  impact=dict(digest=ng_hdr["digest"], dispositions=make_dispositions(ng_rows))))
    run("bash", "tests/discovery.sh", "review", needle="PASS", cwd=nongradle)
    print("PASS AC5 non-Gradle explicit scope review, diverged/failing/unmapped/shallow unknowns, fail-closed missing inputs")

    # AC6: affected.py untouched and affected.sh produces identical narrow + full selection on a real non-empty diff
    if (source / "tests/lib/affected.py").read_bytes() != (installed / "tests/lib/affected.py").read_bytes():
        sys.exit("FAIL installed tests/lib/affected.py differs from pack source")
    # Edit ledger/debit.py so D7 is selected and D8/D9 are not affected!
    (repo / "ledger/debit.py").write_text("def post_debit(): return 1\n")
    aff_installed = run("bash", "tests/affected.sh", "--base", base_for_affected, "--why", cwd=repo)
    aff_source = run("bash", str(source / "tests/affected.sh"), "--root", str(repo), "--base", base_for_affected, "--why", cwd=source)
    if aff_installed != aff_source:
        sys.exit(f"FAIL affected.sh output diverged between pack and installed copy:\n{aff_installed}\nvs\n{aff_source}")
    if "mode: narrow" not in aff_installed or "D7: affected" not in aff_installed or "D8: not affected" not in aff_installed:
        sys.exit(f"FAIL affected.sh did not narrow to D7 on ledger/debit.py edit:\n{aff_installed}")
    aff_full = run("bash", "tests/affected.sh", "--base", base_for_affected, "--why", cwd=repo, extra_env={"STUB_AFFECTED_FAIL": "1"})
    if "mode: full" not in aff_full:
        sys.exit(f"FAIL affected.sh lost full fallback on map error:\n{aff_full}")
    print("PASS AC6 affected.sh narrows identically on real diff and preserves full fallback")

print("PASS t144 discovery planned impact acceptance suite")
PY
