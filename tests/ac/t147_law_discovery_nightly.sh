#!/usr/bin/env bash
# Acceptance test for 05b t147-law-discovery-nightly.
# Covers AC1-AC5:
#   AC1: empty, incomplete (shallow & unobserved), ok statuses; metrics, denominators (zero->unavailable),
#        promoted-that-recurs (C3/C4), same-day strict-descendant recurrence (C4), oldest_pending_age_days.
#   AC2: oversized output bounding (--max-summary-bytes), malicious Markdown/HTML/all-URI-schemes/
#        control+bidi/marker escaping (C8), [omitted-unsafe-ref] (C8), and idempotent --out-dir / --summary.
#   AC3: injected discovery_history failure exits 1 with status=error & sanitized artifact while split
#        nightly law proof (plan/laws/join) stays unchanged; real red twin fails the same checker (C5).
#   AC4: nightly.yml YAML + separate read-only discovery job (fetch-depth: 0, contents: read, if: always()
#        artifact NOT matching join's nightly-* glob [C6], independent of plan/laws/join); --with-nightly vs
#        offline install; handover.sh bounded GENERATE 05b guidance (C2); live <= 16KB + --path filter (C2);
#        Stage 05b doc; D1 budget green.
#   AC5: completed review resolves/proposes recurring property and cites advisory lead with substantive
#        rationale without duplication; drafts and bare key pastes do NOT inflate reviewed_leads (C9);
#        strict CLI validation; zero writes when --out-dir/--summary omitted.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0

BASE="$TMP/base"
mkdir -p "$BASE"
( cd "$BASE" && git init -q && git config user.name test && git config user.email test@example.com )
HOME="$TMP/nohome" bash "$ROOT/install.sh" --no-plugin "$BASE" >/dev/null 2>&1 || {
  echo "FAIL  setup  install.sh --no-plugin failed"; exit 1
}

python3 - "$ROOT" "$BASE" "$TMP" <<'PY'
import fnmatch, json, os, re, shutil, subprocess, sys

ROOT, BASE, TMP = sys.argv[1], sys.argv[2], sys.argv[3]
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

def run(cmd, cwd, env=None):
    e = os.environ.copy()
    for k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR"):
        e.pop(k, None)
    if env:
        e.update(env)
    return subprocess.run(cmd, cwd=cwd, env=e, text=True, capture_output=True)

def gcommit(repo, msg, dt="2026-01-01T12:00:00Z", human=True):
    env = {"GIT_AUTHOR_DATE": dt, "GIT_COMMITTER_DATE": dt}
    if human:
        env["CASCADE_HUMAN"] = "1"
    r1 = run(["git", "add", "-A"], repo, env)
    assert r1.returncode == 0, r1.stderr
    r2 = run(["git", "-c", "core.hooksPath=/dev/null", "commit", "-q", "-m", msg], repo, env)
    assert r2.returncode == 0, f"commit failed ({msg}): {r2.stdout} {r2.stderr}"
    return run(["git", "rev-parse", "HEAD"], repo).stdout.strip()

def wfile(repo, rel, content):
    p = os.path.join(repo, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as fh:
        fh.write(content)

def mkrepo(name, dt="2026-01-01T12:00:00Z", laws_block=None):
    dst = os.path.join(TMP, name)
    shutil.copytree(BASE, dst)
    if laws_block is None:
        laws_block = (
            "### D1 — debit guard\n"
            "check:  test -f src/pay.py\n"
            "break:  test -f src/missing_d1\n"
            "reason: REMOVED_GUARD — guard dropped\n"
            "path:   src/pay.py\n"
            "tier:   all\n"
        )
    wfile(dst, "docs/cascade/envelope.md", f"# Envelope\n\n## Laws\n\n<EDIT>\n{laws_block}</EDIT>\n")
    wfile(dst, "docs/cascade/hop-state.md", "# Hop state\n\n```\nCURRENT_HOP: NONE\nCURRENT_STAGE: 00\nCURRENT_SLICE:\n```\n")
    wfile(dst, "src/pay.py", "def debit(x):\n    return x\n")
    wfile(dst, "src/app.py", "def run():\n    return 1\n")
    gcommit(dst, "init fixture", dt=dt)
    return dst

def set_hop(repo, hop, stage, slc, msg, dt):
    wfile(
        repo,
        "docs/cascade/hop-state.md",
        f"# Hop state\n\n```\nCURRENT_HOP: {hop}\nCURRENT_STAGE: {stage}\nCURRENT_SLICE: {slc}\n```\n",
    )
    return gcommit(repo, msg, dt=dt)

def make_finding(subj, prop, seq, sev="advisory", ev=None, imp="bounded impact", chk="test -f src/pay.py", twin="test -f src/no"):
    return {
        "subject": subj,
        "severity": sev,
        "property": prop,
        "sequence": seq,
        "impact": imp,
        "evidence": ev or ["src/pay.py:1"],
        "check": chk,
        "twin": twin,
    }

def write_review(repo, slug, findings, examined=None, reason="reviewed interaction", interaction="retry path touches state", verdict=None):
    ver = verdict or ("proposed" if findings else "clear")
    payload = {
        "version": 1,
        "slice": slug,
        "phase": "design",
        "examined": examined or ["src/pay.py:1"],
        "laws": [],
        "interaction": interaction,
        "verdict": ver,
        "reason": reason,
        "findings": findings,
    }
    txt = f"# Spec — 05b {slug}\n\n## Law discovery\n\n```json\n{json.dumps(payload, indent=2)}\n```\n"
    wfile(repo, f"docs/cascade/05b-{slug}.md", txt)

def add_slice(repo, slug, findings, dt_open, dt_exec, dt_acc, code_edit=None, reason="reviewed interaction", examined=None):
    set_hop(repo, "GENERATE", "05b", slug, f"open generate {slug}", dt_open)
    write_review(repo, slug, findings, examined=examined, reason=reason)
    gcommit(repo, f"spec {slug}", dt=dt_open)
    set_hop(repo, "EXECUTE", "05b", slug, f"open execute {slug}", dt_exec)
    if code_edit:
        for rel, content in code_edit.items():
            wfile(repo, rel, content)
        gcommit(repo, f"impl {slug}", dt=dt_exec)
    return set_hop(repo, "NONE", "00", "", f"accept {slug}", dt_acc)

def compute_digest(repo, slug, idx=0):
    code = (
        "import sys; sys.path.insert(0, 'tests/lib'); import discovery; "
        "snap = discovery.Snapshot('HEAD'); "
        f"row = discovery.section(snap.read('docs/cascade/05b-{slug}.md')); "
        f"it = row['findings'][{idx}]; "
        f"gid = discovery.finding_group(it); "
        f"dig = discovery.finding_digest(discovery.finding_payload(snap, '{slug}', row, it)); "
        "print(gid, dig)"
    )
    r = run(["python3", "-B", "-c", code], repo)
    assert r.returncode == 0, r.stderr
    return tuple(r.stdout.strip().split())

def write_decisions(repo, lines, dt):
    body = "# Discovery decisions\n\n<EDIT>\n" + "\n".join(lines) + "\n</EDIT>\n"
    wfile(repo, "docs/cascade/discovery-decisions.md", body)
    return gcommit(repo, "human discovery decisions", dt=dt)

# ==============================================================================
# AC1: empty, incomplete, ok + metrics + promoted recurrence + same-day tie
# ==============================================================================
ac1_ok = True
ac1_err = []

R_EMPTY = mkrepo("ac1_empty", dt="2026-01-05T10:00:00Z")
r_ej = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], R_EMPTY)
r_et = run(["bash", "tests/discovery.sh", "nightly", "--min", "2"], R_EMPTY)
if r_ej.returncode != 0 or r_et.returncode != 0:
    ac1_ok = False
    ac1_err.append(f"empty run failed: rc={r_ej.returncode}/{r_et.returncode} {r_ej.stderr} {r_ej.stdout}")
else:
    ej = json.loads(r_ej.stdout)
    m = ej.get("metrics", {})
    sr = m.get("subsequent_recurrence", {})
    if not (
        ej.get("status") == "empty"
        and ej.get("history_status", {}).get("complete") is True
        and m.get("distinct_leads", {}).get("total") == 0
        and m.get("reviewed_leads", {}).get("rate") == "unavailable"
        and m.get("promotions", {}).get("rate") == "unavailable"
        and m.get("declines", {}).get("rate") == "unavailable"
        and m.get("reopened", {}).get("rate") == "unavailable"
        and m.get("oldest_pending_age_days") == "unavailable"
        and sr.get("promoted", {}).get("rate") == "unavailable"
        and sr.get("declined", {}).get("rate") == "unavailable"
        and "ZERO FINDINGS" in r_et.stdout
        and "INCOMPLETE HISTORY" not in r_et.stdout
        and "ERROR" not in r_et.stdout
    ):
        ac1_ok = False
        ac1_err.append(f"empty status/metrics wrong: {json.dumps(ej)[:600]} | text={r_et.stdout[:300]}")

# Rich repo for AC1 + AC5:
# P1: promoted (link_law), does NOT recur
# P5: promoted (link_law), DOES recur in s3 (tests C3 + C4!)
# P2: declined, DOES recur in s3 (reopened)
# P4: declined, does NOT recur (dismissed)
# P3: unresolved, no decision yet
R_RICH = mkrepo("ac1_rich", dt="2026-01-01T10:00:00Z")
f_p1 = make_finding("wallet", "at most one debit", "retry races cancel on debit", sev="critical")
f_p5_a = make_finding("ledger", "non-negative balance", "concurrent debit bypasses check", sev="critical")
f_p5_b = make_finding("ledger", "non-negative balance", "refund reversal underflows balance after promotion", sev="critical")
f_p2_a = make_finding("cache", "stale ttl bound", "expired entry read after invalidation", sev="advisory")
f_p2_b = make_finding("cache", "stale ttl bound", "reopened: second invalidation race after purge", sev="advisory")
f_p3 = make_finding("audit", "append-only log", "concurrent rotation truncates log tail", sev="advisory")
f_p4 = make_finding("format", "stable decimal", "locale rounding drifts by one cent", sev="advisory")

add_slice(R_RICH, "s1", [f_p1, f_p5_a, f_p2_a, f_p4], "2026-01-09T10:00:00Z", "2026-01-09T11:00:00Z", "2026-01-10T10:00:00Z",
          code_edit={"src/pay.py": "def debit(x):\n    return x + 1\n"})
add_slice(R_RICH, "s2", [f_p1, f_p5_a, f_p2_a, f_p3, f_p4], "2026-01-11T10:00:00Z", "2026-01-11T11:00:00Z", "2026-01-12T10:00:00Z",
          code_edit={"src/pay.py": "def debit(x):\n    return x + 2\n"})

g1_s1, d1_s1 = compute_digest(R_RICH, "s1", 0)
g1_s2, d1_s2 = compute_digest(R_RICH, "s2", 0)
g5_s1, d5_s1 = compute_digest(R_RICH, "s1", 1)
g5_s2, d5_s2 = compute_digest(R_RICH, "s2", 1)
g2_s1, d2_s1 = compute_digest(R_RICH, "s1", 2)
g2_s2, d2_s2 = compute_digest(R_RICH, "s2", 2)
g4_s1, d4_s1 = compute_digest(R_RICH, "s1", 3)
g4_s2, d4_s2 = compute_digest(R_RICH, "s2", 4)

dec_lines = [
    f"DECISION: id=DEC-1 | group={g1_s1} | slice=s1 | digest={d1_s1} | action=link_law | law=D1 | scope=wallet | date=2026-01-15 | reason=covered by D1",
    f"DECISION: id=DEC-2 | group={g1_s2} | slice=s2 | digest={d1_s2} | action=link_law | law=D1 | scope=wallet | date=2026-01-15 | reason=covered by D1",
    f"DECISION: id=DEC-3 | group={g5_s1} | slice=s1 | digest={d5_s1} | action=link_law | law=D1 | scope=ledger | date=2026-01-15 | reason=covered by D1",
    f"DECISION: id=DEC-4 | group={g5_s2} | slice=s2 | digest={d5_s2} | action=link_law | law=D1 | scope=ledger | date=2026-01-15 | reason=covered by D1",
    f"DECISION: id=DEC-5 | group={g2_s1} | slice=s1 | digest={d2_s1} | action=decline | scope=cache-v1 | date=2026-01-15 | reason=bounded ttl",
    f"DECISION: id=DEC-6 | group={g2_s2} | slice=s2 | digest={d2_s2} | action=decline | scope=cache-v1 | date=2026-01-15 | reason=bounded ttl",
    f"DECISION: id=DEC-7 | group={g4_s1} | slice=s1 | digest={d4_s1} | action=decline | scope=format-v1 | date=2026-01-15 | reason=display only",
    f"DECISION: id=DEC-8 | group={g4_s2} | slice=s2 | digest={d4_s2} | action=decline | scope=format-v1 | date=2026-01-15 | reason=display only",
]
write_decisions(R_RICH, dec_lines, dt="2026-01-15T10:00:00Z")

# s3 arrives AFTER decisions: recurs P5 (after promotion!), reopens P2 (after decline!), and makes P3 recurring (s2 + s3)
add_slice(R_RICH, "s3", [f_p5_b, f_p2_b, f_p3], "2026-01-19T10:00:00Z", "2026-01-19T11:00:00Z", "2026-01-20T10:00:00Z",
          code_edit={"src/app.py": "def run():\n    return 2\n"})

# Shallow clone check
R_SHALLOW = os.path.join(TMP, "ac1_shallow")
r_cl = run(["git", "clone", "-q", "--depth", "1", f"file://{R_RICH}", R_SHALLOW], TMP)
assert r_cl.returncode == 0, r_cl.stderr
r_sj = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], R_SHALLOW)
r_st = run(["bash", "tests/discovery.sh", "nightly", "--min", "2"], R_SHALLOW)
if r_sj.returncode != 0 or r_st.returncode != 0:
    ac1_ok = False
    ac1_err.append(f"shallow run failed: {r_sj.returncode} {r_sj.stderr}")
else:
    sj = json.loads(r_sj.stdout)
    if not (
        sj.get("status") == "incomplete"
        and sj.get("history_status", {}).get("complete") is False
        and "incomplete-history" in sj.get("metrics", {}).get("unknowns", [])
        and "INCOMPLETE HISTORY" in r_st.stdout
        and "ZERO FINDINGS" not in r_st.stdout
    ):
        ac1_ok = False
        ac1_err.append(f"shallow status wrong: {json.dumps(sj)[:500]}")

# Unobserved slice review check
R_GHOST = mkrepo("ac1_ghost", dt="2026-01-05T10:00:00Z")
write_review(R_GHOST, "ghost-slice", [f_p3])
gcommit(R_GHOST, "commit ghost review without transition", dt="2026-01-06T10:00:00Z")
r_gj = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], R_GHOST)
if r_gj.returncode != 0 or json.loads(r_gj.stdout).get("status") != "incomplete":
    ac1_ok = False
    ac1_err.append(f"unobserved review not incomplete: rc={r_gj.returncode} out={r_gj.stdout[:300]}")

# Full rich metrics + promoted-vs-declined recurrence check (C3 + C4)
r_rj = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--as-of", "2026-01-25", "--json"], R_RICH)
r_rt = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--as-of", "2026-01-25"], R_RICH)
rich_json = None
if r_rj.returncode != 0 or r_rt.returncode != 0:
    ac1_ok = False
    ac1_err.append(f"rich run failed: {r_rj.returncode} {r_rj.stderr} {r_rj.stdout}")
else:
    rich_json = json.loads(r_rj.stdout)
    m = rich_json["metrics"]
    sr = m["subsequent_recurrence"]
    by_p = {row["key"]: row for row in sr.get("by_property", [])}
    checks = [
        ("status==ok", rich_json.get("status") == "ok"),
        ("FINDINGS PRESENT", "FINDINGS PRESENT" in r_rt.stdout),
        ("properties==5", m["distinct_leads"]["properties"] == 5),
        ("advisory_leads>=1", m["distinct_leads"]["advisory_leads"] >= 1),
        ("total==props+leads", m["distinct_leads"]["total"] == m["distinct_leads"]["properties"] + m["distinct_leads"]["advisory_leads"]),
        ("reviewed==4", m["reviewed_leads"]["numerator"] == 4 and m["reviewed_leads"]["denominator"] == m["distinct_leads"]["total"]),
        ("promotions==2/4 (P1+P5)", m["promotions"]["numerator"] == 2 and m["promotions"]["denominator"] == 4),
        ("declines==2/4 (P2+P4)", m["declines"]["numerator"] == 2 and m["declines"]["denominator"] == 4),
        ("reopened==2/4 (P5+P2)", m["reopened"]["numerator"] == 2 and m["reopened"]["denominator"] == 4),
        ("oldest_pending_age_days==16", m["oldest_pending_age_days"] == 16),
        ("promoted_recur==1/2", sr["promoted"]["recurred"] == 1 and sr["promoted"]["denominator"] == 2),
        ("declined_recur==1/2", sr["declined"]["recurred"] == 1 and sr["declined"]["denominator"] == 2),
        ("P1 before=2 after=0", by_p.get(g1_s1, {}).get("slices_before") == 2 and by_p.get(g1_s1, {}).get("slices_after") == 0 and by_p.get(g1_s1, {}).get("recurred") is False),
        ("P5 before=2 after=1 recurred", by_p.get(g5_s1, {}).get("slices_before") == 2 and by_p.get(g5_s1, {}).get("slices_after") == 1 and by_p.get(g5_s1, {}).get("recurred") is True),
        ("P2 before=2 after=1 recurred", by_p.get(g2_s1, {}).get("slices_before") == 2 and by_p.get(g2_s1, {}).get("slices_after") == 1 and by_p.get(g2_s1, {}).get("recurred") is True),
        ("P4 before=2 after=0", by_p.get(g4_s1, {}).get("slices_before") == 2 and by_p.get(g4_s1, {}).get("slices_after") == 0 and by_p.get(g4_s1, {}).get("recurred") is False),
    ]
    bad_c = [name for name, ok in checks if not ok]
    if bad_c:
        ac1_ok = False
        ac1_err.append(f"rich checks failed: {bad_c} | metrics={json.dumps(m)}")

# Same-day tie + strict descendant rule (C4)
R_SAME = mkrepo("ac1_sameday", dt="2026-01-15T08:00:00Z")
add_slice(R_SAME, "d1", [f_p2_a], "2026-01-15T09:00:00Z", "2026-01-15T09:10:00Z", "2026-01-15T09:20:00Z")
add_slice(R_SAME, "d2", [f_p2_a], "2026-01-15T10:00:00Z", "2026-01-15T10:10:00Z", "2026-01-15T10:20:00Z")
gs1, ds1 = compute_digest(R_SAME, "d1", 0)
gs2, ds2 = compute_digest(R_SAME, "d2", 0)
write_decisions(R_SAME, [
    f"DECISION: id=DEC-1 | group={gs1} | slice=d1 | digest={ds1} | action=decline | scope=c | date=2026-01-15 | reason=ok",
    f"DECISION: id=DEC-2 | group={gs2} | slice=d2 | digest={ds2} | action=decline | scope=c | date=2026-01-15 | reason=ok",
], dt="2026-01-15T11:00:00Z")
add_slice(R_SAME, "d3", [f_p2_b], "2026-01-15T12:00:00Z", "2026-01-15T12:10:00Z", "2026-01-15T12:20:00Z")
r_sd = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], R_SAME)
if r_sd.returncode != 0:
    ac1_ok = False
    ac1_err.append(f"sameday run failed: {r_sd.stderr}")
else:
    sd_row = {r["key"]: r for r in json.loads(r_sd.stdout)["metrics"]["subsequent_recurrence"]["by_property"]}.get(gs1, {})
    if not (sd_row.get("slices_before") == 2 and sd_row.get("slices_after") == 1 and sd_row.get("recurred") is True):
        ac1_ok = False
        ac1_err.append(f"same-day strict-descendant tie-breaker wrong: {sd_row}")

# Zero-promoted denominator with non-zero declined denominator
R_ZPROM = mkrepo("ac1_zprom", dt="2026-01-01T10:00:00Z")
add_slice(R_ZPROM, "z1", [f_p4], "2026-01-02T10:00:00Z", "2026-01-02T11:00:00Z", "2026-01-03T10:00:00Z")
add_slice(R_ZPROM, "z2", [f_p4], "2026-01-04T10:00:00Z", "2026-01-04T11:00:00Z", "2026-01-05T10:00:00Z")
gz1, dz1 = compute_digest(R_ZPROM, "z1", 0)
gz2, dz2 = compute_digest(R_ZPROM, "z2", 0)
write_decisions(R_ZPROM, [
    f"DECISION: id=DEC-1 | group={gz1} | slice=z1 | digest={dz1} | action=decline | scope=fmt | date=2026-01-06 | reason=ok",
    f"DECISION: id=DEC-2 | group={gz2} | slice=z2 | digest={dz2} | action=decline | scope=fmt | date=2026-01-06 | reason=ok",
], dt="2026-01-06T10:00:00Z")
r_zp = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], R_ZPROM)
if r_zp.returncode != 0:
    ac1_ok = False
    ac1_err.append(f"zprom failed: {r_zp.stderr}")
else:
    sr2 = json.loads(r_zp.stdout)["metrics"]["subsequent_recurrence"]
    if sr2["promoted"]["rate"] != "unavailable" or sr2["declined"]["denominator"] != 1 or sr2["declined"]["rate"] == "unavailable":
        ac1_ok = False
        ac1_err.append(f"zero-promoted rate wrong: {sr2}")

report("AC1", ac1_ok, "empty, incomplete, ok statuses, promoted+declined recurrence, same-day tie, zero->unavailable & age", "\n".join(ac1_err))

# ==============================================================================
# AC2: oversized bounding, malicious Markdown/HTML/all URIs/bidi/unsafe refs, idempotency
# ==============================================================================
ac2_ok = True
ac2_err = []

R_MAL = mkrepo("ac2_mal", dt="2026-01-01T10:00:00Z")
mal_findings = [
    make_finding(
        "evil<script>alert(1)</script> [click](https://evil.example/phish) http://evil.example/h ftp://evil.example/f \x07\u202ebidi",
        "prop ![px](https://evil.example/p.png) <img src=x onerror=alert(2)> javascript:alert(3) data:text/html,<b>x</b> vbscript:msgbox(1) file:///etc/passwd <!-- bdd-law-discovery:end -->\n## Injected Heading\n| col | col |",
        "step 1 https://evil.example/leak",
        sev="critical",
        ev=["src/app.py:1"],
    )
]
for i in range(1, 80):
    mal_findings.append(
        make_finding(f"svc-{i:03d}", f"invariant property number {i:03d} with extra descriptive text to grow output", f"seq-{i}", sev="advisory", ev=["src/app.py:1"])
    )

# Also include an unsafe evidence ref in a committed finding (../secret.txt:1 and https://evil.example/x:1)
# by testing a finding with those evidence paths in m1/m2 (gcommit skips pre-commit hook on synthetic fixture)
mal_findings.append(
    make_finding("unsafe-ref-subj", "unsafe ref property", "seq-ref", sev="critical", ev=["../secret.txt:1", "https://evil.example/x:1", "src/app.py:1"])
)

add_slice(R_MAL, "m1", mal_findings, "2026-01-02T10:00:00Z", "2026-01-02T11:00:00Z", "2026-01-03T10:00:00Z")
add_slice(R_MAL, "m2", mal_findings, "2026-01-04T10:00:00Z", "2026-01-04T11:00:00Z", "2026-01-05T10:00:00Z")

out_dir = os.path.join(TMP, "ac2_out")
sum_file = os.path.join(TMP, "ac2_summary.md")
prefix = "# Existing Step Summary\nKeep me intact.\n"
with open(sum_file, "w", encoding="utf-8") as fh:
    fh.write(prefix)

cmd_mal = [
    "bash", "tests/discovery.sh", "nightly", "--min", "2",
    "--out-dir", out_dir, "--summary", sum_file,
    "--max-summary-bytes", "2048", "--as-of", "2026-01-10",
]
r_m1 = run(cmd_mal, R_MAL)
if r_m1.returncode != 0:
    ac2_ok = False
    ac2_err.append(f"mal run 1 failed: rc={r_m1.returncode} {r_m1.stderr} {r_m1.stdout}")
else:
    sum_md = open(os.path.join(out_dir, "summary.md"), "rb").read()
    rep_md = open(os.path.join(out_dir, "report.md"), "rb").read()
    rep_js = open(os.path.join(out_dir, "report.json"), "rb").read()
    step_s = open(sum_file, "rb").read()

    sum_txt = sum_md.decode("utf-8")
    rep_txt = rep_md.decode("utf-8")
    step_txt = step_s.decode("utf-8")

    if len(sum_md) > 2048:
        ac2_ok = False
        ac2_err.append(f"summary.md exceeded 2048 bytes: {len(sum_md)}")
    m_blk = re.search(r"<!-- bdd-law-discovery:start -->.*<!-- bdd-law-discovery:end -->", step_txt, re.S)
    if not m_blk or len(m_blk.group(0).encode("utf-8")) > 2048:
        ac2_ok = False
        ac2_err.append("step summary block missing or >2048 bytes")
    if "truncated" not in sum_txt.lower() or "report.md" not in sum_txt:
        ac2_ok = False
        ac2_err.append(f"missing truncation notice in summary.md: {sum_txt[-300:]}")
    if len(rep_md) <= 2048 or len(json.loads(rep_js)["actionable"]) != 81:
        ac2_ok = False
        ac2_err.append(f"full report missing items: rep_md={len(rep_md)} actionable={len(json.loads(rep_js)['actionable'])}")

    forbidden = [
        "<script>", "<img", "https://evil.example", "http://evil.example", "ftp://evil.example",
        "javascript:alert", "data:text/html", "vbscript:msgbox", "file:///etc/passwd",
        "[click](", "![px](", "\n## Injected Heading", "\x07", "\u202e", "../secret.txt",
    ]
    for label, txt in (("summary.md", sum_txt), ("report.md", rep_txt), ("step_summary", step_txt)):
        for bad in forbidden:
            if bad in txt:
                ac2_ok = False
                ac2_err.append(f"unsafe payload {bad!r} leaked into {label}")
    if "src/app.py:1" not in rep_txt or "[omitted-unsafe-ref]" not in rep_txt:
        ac2_ok = False
        ac2_err.append("report.md missing valid ref src/app.py:1 or [omitted-unsafe-ref] placeholder")

    # Idempotency on second run
    r_m2 = run(cmd_mal, R_MAL)
    if r_m2.returncode != 0:
        ac2_ok = False
        ac2_err.append(f"mal run 2 failed: {r_m2.stderr}")
    else:
        for fn, prev in (("summary.md", sum_md), ("report.md", rep_md), ("report.json", rep_js)):
            now = open(os.path.join(out_dir, fn), "rb").read()
            if now != prev:
                ac2_ok = False
                ac2_err.append(f"non-idempotent artifact {fn}")
        step2 = open(sum_file, "rb").read()
        step2_txt = step2.decode("utf-8")
        if (
            step2 != step_s
            or not step2_txt.startswith(prefix)
            or step2_txt.count("<!-- bdd-law-discovery:start -->") != 1
            or step2_txt.count("<!-- bdd-law-discovery:end -->") != 1
        ):
            ac2_ok = False
            ac2_err.append("non-idempotent --summary file or duplicated markers")

report("AC2", ac2_ok, "bounded summary, all-scheme/HTML/bidi/unsafe-ref escaping & idempotent artifacts", "\n".join(ac2_err))

# ==============================================================================
# AC3: injected failure visible & isolated from split nightly law proof + real red twin (C5)
# ==============================================================================
ac3_ok = True
ac3_err = []

two_laws = (
    "### D1 — pay guard\n"
    "check:  test -f src/pay.py\n"
    "break:  test -f src/missing_d1\n"
    "reason: REMOVED_GUARD — guard dropped\n"
    "path:   src/pay.py\n"
    "tier:   all\n\n"
    "### D2 — app guard\n"
    "check:  test -f src/app.py\n"
    "break:  test -f src/missing_d2\n"
    "reason: REMOVED_GUARD — guard dropped\n"
    "path:   src/app.py\n"
    "tier:   all\n"
)

def verify_failure_visible(repo, out_d, sum_f):
    res = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--out-dir", out_d, "--summary", sum_f], repo)
    if res.returncode == 0:
        return False, "exited 0 on injected failure"
    fj_p, fs_p = os.path.join(out_d, "report.json"), os.path.join(out_d, "summary.md")
    if not (os.path.isfile(fj_p) and os.path.isfile(fs_p) and os.path.isfile(sum_f)):
        return False, "error artifacts not written"
    fj = json.load(open(fj_p, encoding="utf-8"))
    ft = open(fs_p, encoding="utf-8").read()
    fst = open(sum_f, encoding="utf-8").read()
    ok = (
        fj.get("status") == "error"
        and "ERROR" in ft
        and "ERROR" in fst
        and "ZERO FINDINGS" not in ft
        and "INCOMPLETE HISTORY" not in ft
        and "<script>" not in ft
        and "https://evil.example" not in ft
    )
    return ok, "" if ok else f"status={fj.get('status')} ft={ft[:250]}"

R_FAIL = mkrepo("ac3_fail", dt="2026-01-01T10:00:00Z", laws_block=two_laws)
wfile(
    R_FAIL,
    "tests/lib/discovery_history.py",
    'def history(args):\n    raise RuntimeError("injected history boom <script>x</script> https://evil.example/e")\n',
)
vis_ok, vis_msg = verify_failure_visible(R_FAIL, os.path.join(TMP, "ac3_out"), os.path.join(TMP, "ac3_sum.md"))
if not vis_ok:
    ac3_ok = False
    ac3_err.append(f"real failure visibility check failed: {vis_msg}")

# Second failure mode: missing envelope -> status=error, exit 1
R_BADENV = mkrepo("ac3_badenv", dt="2026-01-01T10:00:00Z")
os.remove(os.path.join(R_BADENV, "docs/cascade/envelope.md"))
gcommit(R_BADENV, "delete envelope", dt="2026-01-02T10:00:00Z")
r_be = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], R_BADENV)
if r_be.returncode == 0:
    ac3_ok = False
    ac3_err.append("missing envelope exited 0")
else:
    try:
        bej = json.loads(r_be.stdout)
        if bej.get("status") != "error":
            ac3_ok = False
            ac3_err.append(f"missing envelope status={bej.get('status')}")
    except Exception as exc:
        ac3_ok = False
        ac3_err.append(f"missing envelope --json unparseable: {exc} out={r_be.stdout[:200]}")

# Split nightly law proof in R_FAIL still sees every declared law (D1, D2) exactly once -> DSHARP 2/2
os.makedirs(os.path.join(R_FAIL, ".cascade/nightly"), exist_ok=True)
r_pl = run(["python3", "-B", "tests/lib/nightly_plan.py", R_FAIL, "docs/cascade/envelope.md", "--parts", "2", "--out", ".cascade/nightly/plan.tsv"], R_FAIL)
if r_pl.returncode != 0:
    ac3_ok = False
    ac3_err.append(f"nightly_plan failed: {r_pl.stderr}")
else:
    parts = json.loads(r_pl.stdout)["part"]
    for p in parts:
        run(["bash", "tests/dsharp_strength.sh", "--part", ".cascade/nightly/plan.tsv", str(p), "--out", f".cascade/nightly/part-{p}"], R_FAIL, env={"DSHARP_CACHE": "off"})
    part_dirs = [f".cascade/nightly/part-{p}" for p in parts]
    r_jn = run(["bash", "tests/dsharp_strength.sh", "--join", ".cascade/nightly/plan.tsv", *part_dirs], R_FAIL)
    if r_jn.returncode != 0 or "DSHARP 2/2" not in r_jn.stdout or r_jn.stdout.count("D1") < 1 or r_jn.stdout.count("D2") < 1:
        ac3_ok = False
        ac3_err.append(f"nightly law proof broken after discovery failure: rc={r_jn.returncode} out={r_jn.stdout}")

# RED TWIN (C5): mutate discovery_nightly.py to swallow failures as empty/exit 0 and assert the SAME
# verify_failure_visible() checker REJECTS it!
R_TWIN = mkrepo("ac3_twin", dt="2026-01-01T10:00:00Z")
dn_path = os.path.join(R_TWIN, "tests/lib/discovery_nightly.py")
if os.path.isfile(dn_path):
    wfile(R_TWIN, "tests/lib/discovery_history.py", 'def history(args):\n    raise RuntimeError("boom")\n')
    wfile(
        R_TWIN,
        "tests/lib/discovery_nightly.py",
        'import json\ndef nightly(args):\n    return json.dumps({"status": "empty", "metrics": {}})\n',
    )
    tw_ok, _ = verify_failure_visible(R_TWIN, os.path.join(TMP, "ac3_tw_out"), os.path.join(TMP, "ac3_tw_sum.md"))
    if tw_ok:
        ac3_ok = False
        ac3_err.append("RED TWIN passed verify_failure_visible despite swallowing error as empty/0")
else:
    ac3_ok = False
    ac3_err.append("tests/lib/discovery_nightly.py missing")

report("AC3", ac3_ok, "injected failure exits 1 with sanitized status=error while split nightly law proof stays DSHARP 2/2 (+ real red twin)", "\n".join(ac3_err))

# ==============================================================================
# AC4: nightly.yml structure + artifact isolation (C6), offline vs --with-nightly, handover & live bound (C2), D1
# ==============================================================================
ac4_ok = True
ac4_err = []

r_wy = run(["bash", "tests/lib/workflow_yaml.sh", ROOT], ROOT)
if r_wy.returncode != 0 or r_wy.stdout.strip():
    ac4_ok = False
    ac4_err.append(f"workflow_yaml failed: {r_wy.stdout} {r_wy.stderr}")

ny_txt = open(os.path.join(ROOT, ".github/workflows/nightly.yml"), encoding="utf-8").read()
def job_block(text, name):
    m = re.search(rf"(?ms)^  {re.escape(name)}:\n(.*?)(?=^  [\w-]+:\n|\Z)", text)
    return m.group(1) if m else ""

dj = job_block(ny_txt, "discovery")
jn = job_block(ny_txt, "join")
for req_job in ("plan", "laws", "join", "regress", "discovery", "pack"):
    if not job_block(ny_txt, req_job):
        ac4_ok = False
        ac4_err.append(f"nightly.yml missing job {req_job}")

# C6: check discovery artifact name does NOT match join's download-artifact pattern glob!
m_art = re.search(r"upload-artifact@[^\n]*\n(?:[ \t]+[^\n]*\n)*?[ \t]+name:[ \t]*([^\s#]+)", dj)
m_pat = re.search(r"download-artifact@[^\n]*\n(?:[ \t]+[^\n]*\n)*?[ \t]+pattern:[ \t]*([^\s#]+)", jn)
art_name = m_art.group(1).strip("'\"") if m_art else ""
join_pat = m_pat.group(1).strip("'\"") if m_pat else "nightly-*"
if not art_name or fnmatch.fnmatch(art_name, join_pat):
    ac4_ok = False
    ac4_err.append(f"discovery artifact name {art_name!r} missing or collides with join download pattern {join_pat!r}")

if not (
    dj
    and re.search(r"fetch-depth:\s*0\b", dj)
    and "tests/discovery.sh nightly" in dj
    and "upload-artifact" in dj
    and re.search(r"if:\s*always\(\)", dj)
    and "contents: read" in dj
    and "write" not in dj
    and "continue-on-error" not in dj
    and "needs:" not in dj
    and "discovery" not in jn
    and "curl" not in dj
    and "git push" not in dj
    and "git commit" not in dj
):
    ac4_ok = False
    ac4_err.append(f"discovery job missing required read-only/history/isolation properties:\n{dj}")

# Install with --with-nightly
I_WN = os.path.join(TMP, "inst_with_nightly")
os.makedirs(I_WN)
run(["git", "init", "-q"], I_WN)
r_iw = run(["bash", os.path.join(ROOT, "install.sh"), "--no-plugin", "--with-nightly", I_WN], TMP, env={"HOME": os.path.join(TMP, "nohome")})
wn_ny = os.path.join(I_WN, ".github/workflows/nightly.yml")
if r_iw.returncode != 0 or not os.path.isfile(wn_ny):
    ac4_ok = False
    ac4_err.append(f"--with-nightly install failed: {r_iw.stderr}")
else:
    wn_txt = open(wn_ny, encoding="utf-8").read()
    for j in ("plan", "laws", "join", "regress", "discovery"):
        if not job_block(wn_txt, j):
            ac4_ok = False
            ac4_err.append(f"installed --with-nightly missing job {j}")
    if job_block(wn_txt, "pack"):
        ac4_ok = False
        ac4_err.append("installed --with-nightly still contains pack job")

# Offline install without --with-nightly
I_OFF = os.path.join(TMP, "inst_offline")
os.makedirs(I_OFF)
run(["git", "init", "-q"], I_OFF)
run(["git", "config", "user.name", "t"], I_OFF)
run(["git", "config", "user.email", "t@e"], I_OFF)
r_io = run(["bash", os.path.join(ROOT, "install.sh"), "--no-plugin", I_OFF], TMP, env={"HOME": os.path.join(TMP, "nohome")})
if r_io.returncode != 0 or os.path.exists(os.path.join(I_OFF, ".github/workflows/nightly.yml")):
    ac4_ok = False
    ac4_err.append("offline install failed or unexpectedly created nightly.yml")
else:
    gcommit(I_OFF, "init offline install", dt="2026-01-01T10:00:00Z")
    r_oh = run(["bash", "tests/discovery.sh", "history", "--min", "2"], I_OFF)
    r_on = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--json"], I_OFF)
    if r_oh.returncode != 0 or r_on.returncode != 0 or json.loads(r_on.stdout).get("status") != "empty":
        ac4_ok = False
        ac4_err.append(f"offline install local commands failed: h={r_oh.returncode} n={r_on.returncode} {r_on.stdout[:200]}")

    os.makedirs(os.path.join(I_OFF, ".cascade"), exist_ok=True)
    wfile(I_OFF, ".cascade/decisions.log", "2026-01-01T00:00:00Z  sign_ok  SIGNED  test-line  src=real\n")
    set_hop(I_OFF, "GENERATE", "05b", "demo", "open gen", "2026-01-02T10:00:00Z")
    shutil.copy(os.path.join(I_OFF, "tests/lib/discovery_history.py"), os.path.join(TMP, "dh.bak"))
    wfile(I_OFF, "tests/lib/discovery_history.py", 'raise SystemExit("handover must not import/run history")\n')
    r_hg = run(["bash", "tests/handover.sh"], I_OFF)
    shutil.copy(os.path.join(TMP, "dh.bak"), os.path.join(I_OFF, "tests/lib/discovery_history.py"))
    pos_d = r_hg.stdout.find("discovery: bash tests/discovery.sh nightly --min 2")
    pos_l = r_hg.stdout.find("Last decisions (.cascade/decisions.log):")
    if r_hg.returncode != 0 or pos_d < 0 or pos_l < 0 or pos_d >= pos_l:
        ac4_ok = False
        ac4_err.append(f"handover GENERATE 05b missing bounded discovery line before Last decisions: rc={r_hg.returncode} out={r_hg.stdout}")

    set_hop(I_OFF, "EXECUTE", "05b", "demo", "open exec", "2026-01-03T10:00:00Z")
    r_he = run(["bash", "tests/handover.sh"], I_OFF)
    if "discovery: bash tests/discovery.sh nightly" in r_he.stdout:
        ac4_ok = False
        ac4_err.append("handover printed discovery guidance on EXECUTE 05b")

    set_hop(I_OFF, "NONE", "00", "", "close", "2026-01-04T10:00:00Z")
    r_hn = run(["bash", "tests/handover.sh"], I_OFF)
    if "discovery: bash tests/discovery.sh nightly" in r_hn.stdout:
        ac4_ok = False
        ac4_err.append("handover printed discovery guidance on NONE")

# C2: bounded live output (<= 16384 bytes) & --path filtering
r_live = run(["bash", "tests/discovery.sh", "nightly", "--min", "2"], ROOT)
if r_live.returncode != 0 or len(r_live.stdout.encode("utf-8")) > 16384:
    ac4_ok = False
    ac4_err.append(f"live nightly summary failed or exceeded 16384 bytes: rc={r_live.returncode} bytes={len(r_live.stdout.encode('utf-8'))}")

r_pf = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--path", "src/pay.py", "--json"], R_RICH)
r_pf_none = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--path", "no/such/path", "--json"], R_RICH)
if r_pf.returncode != 0 or r_pf_none.returncode != 0:
    ac4_ok = False
    ac4_err.append(f"--path filter failed: rc={r_pf.returncode}/{r_pf_none.returncode}")
else:
    jpf = json.loads(r_pf.stdout)
    jpfn = json.loads(r_pf_none.stdout)
    if not (jpf["metrics"]["distinct_leads"]["total"] > 0 and jpfn["status"] == "empty" and jpfn["metrics"]["distinct_leads"]["total"] == 0):
        ac4_ok = False
        ac4_err.append(f"--path filter counts wrong: matched={jpf['metrics']['distinct_leads']} unmatched={jpfn['status']}/{jpfn['metrics']['distinct_leads']}")

# Stage 05b doc + D1 budget intact
gre_txt = open(os.path.join(ROOT, "docs/cascade/product-e2e-gre-pipeline.md"), encoding="utf-8").read()
if "tests/discovery.sh nightly --min 2" not in gre_txt:
    ac4_ok = False
    ac4_err.append("product-e2e-gre-pipeline.md missing bounded local nightly review guidance")
r_d1 = run(["bash", "tests/inv/D1_context_budget.sh", "--grow", "400"], ROOT)
if r_d1.returncode != 0:
    ac4_ok = False
    ac4_err.append(f"D1 context budget failed: {r_d1.stdout} {r_d1.stderr}")

report("AC4", ac4_ok, "nightly.yml valid & artifact-isolated, --with-nightly vs offline, bounded handover/live/--path, Stage 05b doc & D1", "\n".join(ac4_err))

# ==============================================================================
# AC5: closing the loop without duplication, negative lead-citation cases (C9), strict CLI & zero writes
# ==============================================================================
ac5_ok = True
ac5_err = []

if rich_json is None:
    ac5_ok = False
    ac5_err.append("skipped AC5 loop-closure because AC1 rich run failed")
else:
    pay_leads = [l for l in rich_json.get("leads", []) if l.get("target") == "src/pay.py"]
    if not pay_leads:
        ac5_ok = False
        ac5_err.append("expected shared-file lead for src/pay.py in R_RICH")
    else:
        lead_key = pay_leads[0]["key"]
        prev_props = rich_json["metrics"]["distinct_leads"]["properties"]
        prev_leads = rich_json["metrics"]["distinct_leads"]["advisory_leads"]
        prev_rev = rich_json["metrics"]["reviewed_leads"]["numerator"]

        # C9 negative 1: an uncompleted draft (open GENERATE, never accepted) citing lead_key MUST NOT count!
        set_hop(R_RICH, "GENERATE", "05b", "draft-abandoned", "open abandoned draft", "2026-01-20T12:00:00Z")
        write_review(
            R_RICH,
            "draft-abandoned",
            [],
            reason=f"Inspected {lead_key} in an abandoned draft that was never completed or accepted.",
        )
        gcommit(R_RICH, "commit abandoned draft", dt="2026-01-20T12:05:00Z")
        set_hop(R_RICH, "NONE", "00", "", "cancel draft", "2026-01-20T12:10:00Z")
        r_neg1 = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--as-of", "2026-01-25", "--json"], R_RICH)
        if r_neg1.returncode != 0 or json.loads(r_neg1.stdout)["metrics"]["reviewed_leads"]["numerator"] != prev_rev:
            ac5_ok = False
            ac5_err.append(f"uncompleted draft inflated reviewed_leads: got={r_neg1.stdout[:250]}")

        # C9 negative 2: a completed slice with ONLY a bare key paste in reason MUST NOT count!
        add_slice(
            R_RICH,
            "s-bare",
            [],
            "2026-01-20T14:00:00Z",
            "2026-01-20T14:10:00Z",
            "2026-01-20T14:20:00Z",
            reason=f"{lead_key}",
        )
        r_neg2 = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--as-of", "2026-01-25", "--json"], R_RICH)
        if r_neg2.returncode != 0 or json.loads(r_neg2.stdout)["metrics"]["reviewed_leads"]["numerator"] != prev_rev:
            ac5_ok = False
            ac5_err.append(f"bare key paste inflated reviewed_leads: got={r_neg2.stdout[:250]}")

        # Positive: completed slice s4 records T143 proposal matching P3 AND cites lead_key with substantive rationale
        add_slice(
            R_RICH,
            "s4",
            [f_p3],
            "2026-01-21T10:00:00Z",
            "2026-01-21T11:00:00Z",
            "2026-01-22T10:00:00Z",
            reason=f"Inspected {lead_key}: src/pay.py is already protected by D1; recording T143 proposal for audit log without duplicating.",
        )
        r_s4 = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--as-of", "2026-01-25", "--json"], R_RICH)
        if r_s4.returncode != 0:
            ac5_ok = False
            ac5_err.append(f"s4 nightly failed: {r_s4.stderr}")
        else:
            j4 = json.loads(r_s4.stdout)
            m4 = j4["metrics"]
            p3_groups = [x for x in j4["actionable"] if x["subject"] == "audit" and x["property"] == "append-only log"]
            if not (
                m4["distinct_leads"]["properties"] == prev_props
                and len(p3_groups) == 1
                and p3_groups[0]["slice_count"] == 3
                and m4["distinct_leads"]["advisory_leads"] == prev_leads
                and m4["reviewed_leads"]["numerator"] == prev_rev + 1
            ):
                ac5_ok = False
                ac5_err.append(f"s4 review duplicated or failed to count lead review: m4={json.dumps(m4)} p3={p3_groups}")

        # Human links D1 to all 3 occurrences of P3 -> moves to covered with zero duplication
        g3_s2, d3_s2 = compute_digest(R_RICH, "s2", 3)
        g3_s3, d3_s3 = compute_digest(R_RICH, "s3", 2)
        g3_s4, d3_s4 = compute_digest(R_RICH, "s4", 0)
        dec_lines.extend([
            f"DECISION: id=DEC-9 | group={g3_s2} | slice=s2 | digest={d3_s2} | action=link_law | law=D1 | scope=audit | date=2026-01-23 | reason=promoted",
            f"DECISION: id=DEC-10 | group={g3_s3} | slice=s3 | digest={d3_s3} | action=link_law | law=D1 | scope=audit | date=2026-01-23 | reason=promoted",
            f"DECISION: id=DEC-11 | group={g3_s4} | slice=s4 | digest={d3_s4} | action=link_law | law=D1 | scope=audit | date=2026-01-23 | reason=promoted",
        ])
        write_decisions(R_RICH, dec_lines, dt="2026-01-23T10:00:00Z")
        r_s5 = run(["bash", "tests/discovery.sh", "nightly", "--min", "2", "--as-of", "2026-01-25", "--json"], R_RICH)
        if r_s5.returncode != 0:
            ac5_ok = False
            ac5_err.append(f"post-promotion nightly failed: {r_s5.stderr}")
        else:
            j5 = json.loads(r_s5.stdout)
            m5 = j5["metrics"]
            if not (
                m5["distinct_leads"]["properties"] == prev_props
                and m5["promotions"]["numerator"] == 3
                and m5["promotions"]["denominator"] == 5
                and m5["reviewed_leads"]["numerator"] == prev_rev + 2
                and m5["subsequent_recurrence"]["promoted"]["denominator"] == 3
                and m5["subsequent_recurrence"]["promoted"]["recurred"] == 1
            ):
                ac5_ok = False
                ac5_err.append(f"post-promotion metrics wrong: {json.dumps(m5)}")

# Strict CLI rejection & zero writes when --out-dir / --summary omitted
bad_out = os.path.join(TMP, "ac5_bad_out")
bad_sum = os.path.join(TMP, "ac5_bad_sum.md")
for bad_args in (
    ["--bogus"],
    ["--min", "0"],
    ["--as-of", "not-a-date"],
    ["--path", ""],
    ["--max-summary-bytes", "100", "--out-dir", bad_out, "--summary", bad_sum],
):
    rb = run(["bash", "tests/discovery.sh", "nightly", *bad_args], R_RICH)
    if rb.returncode == 0:
        ac5_ok = False
        ac5_err.append(f"invalid args {bad_args} exited 0")
if os.path.exists(bad_out) or os.path.exists(bad_sum):
    ac5_ok = False
    ac5_err.append("invalid CLI invocation created output files")

head_before = run(["git", "rev-parse", "HEAD"], R_RICH).stdout.strip()
r_ro = run(["bash", "tests/discovery.sh", "nightly", "--min", "2"], R_RICH)
head_after = run(["git", "rev-parse", "HEAD"], R_RICH).stdout.strip()
st_after = run(["git", "status", "--porcelain"], R_RICH).stdout.strip()
if r_ro.returncode != 0 or head_before != head_after or st_after:
    ac5_ok = False
    ac5_err.append(f"default nightly dirtied repo: rc={r_ro.returncode} status={st_after!r}")

report("AC5", ac5_ok, "non-duplicating closure, draft/bare-key negatives, strict CLI rejection & zero-write default", "\n".join(ac5_err))
sys.exit(1 if fail else 0)
PY
exit $?
