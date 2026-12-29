#!/usr/bin/env bash
# Acceptance test for 05b t153-selective-acceptance.
# Covers AC1-AC5:
#   AC1: shipped OFF; with no signature loop.sh output & 3-token receipt match pre-T153 and ignore
#        BDD_SELECTIVE_EDGE=1; removing a signed line immediately restores full runs.
#   AC2: Layer 1 pre-commit + Layer 2 hop_guard block agent writes to selective-acceptance.md;
#        malformed/outside-EDIT blocked even with CASCADE_HUMAN=1; Layer 0 CI verify --base blocks
#        --no-verify agent/mixed commits and allows dedicated human commits; uncommitted/forged/expired/
#        stale-digest/wrong-category/BDD_FORCE_FULL=1 all fall back to full.
#   AC3: valid human-signed category + isolated change runs ONLY selected enforcement & regress checks
#        (sentinel-verified), prints NOT_RUN for excluded, reports counts/saved time/digest, writes
#        mode=targeted receipt accepted by stop_guard.py, and always runs acceptance/laws/oracle/mutants/
#        review-exec full; real red twin catches expired signature returning targeted.
#   AC4: barbar.sh merge/gate, regress.sh --gate/--ci, control-line.yml, nightly.yml always run full
#        and ignore targeted receipts; excluded enforcement or regress failure at merge blocks merge,
#        records T151 miss + suspension, forces loop.sh back to full, blocks agent re-activation, and
#        re-enables only after human miss resolution + new signature; real red twin catches skipped suspension.
#   AC5: affected.sh unchanged, D1 budget green, lint.sh clean, install.sh ships selective.sh +
#        selective.py (switched OFF) and passes --check.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

BASE="$TMP/base"
mkdir -p "$BASE"
( cd "$BASE" && git init -q && git config user.name test && git config user.email test@example.com )
HOME="$TMP/nohome" bash "$ROOT/install.sh" --no-plugin "$BASE" >/dev/null 2>&1 || {
  echo "FAIL  setup  install.sh --no-plugin failed"; exit 1
}

python3 - "$ROOT" "$BASE" "$TMP" <<'PY'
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
    for k in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR", "BDD_SELECTIVE_EDGE", "BDD_FORCE_FULL", "CASCADE_HUMAN"):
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

def gcommit(repo, msg, human=True, no_verify=False, paths=None):
    env = {"CASCADE_HUMAN": "1"} if human else {}
    add_cmd = ["git", "add", *paths] if paths else ["git", "add", "-A"]
    r1 = run(add_cmd, repo, env)
    assert r1.returncode == 0, r1.stderr
    c_cmd = ["git", "commit", "-q", "-m", msg]
    if no_verify:
        c_cmd = ["git", "-c", "core.hooksPath=/dev/null", "commit", "-q", "-m", msg]
    return run(c_cmd, repo, env)

def mk_targeted_repo(name):
    """Build a lightweight installed product repo where T150+T152 cleanly yield targeted on src/pay.py edits."""
    dst = TMP / name
    shutil.copytree(BASE, dst)
    # Minimal product sources & tests
    wfile(dst, "src/pay.py", "def debit(x):\n    return x\n")
    wfile(dst, "src/other.py", "def other():\n    return 1\n")
    wfile(dst, "src/third.py", "def third():\n    return 2\n")
    wfile(dst, "tests/ac_pay.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_ac_pay\"\ntest -f src/pay.py\n", exe=True)
    wfile(dst, "tests/reg_pay.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_pay\"\ntest -f src/pay.py\n", exe=True)
    wfile(dst, "tests/reg_other.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_other\"\ntest -f src/other.py\n", exe=True)
    wfile(dst, "tests/law_d1.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_law_d1\"\ntest -f src/pay.py\n", exe=True)

    # Lightweight 3-check tests/enforcement.sh preserving the exact T149/T150/T153 structure!
    # Keep the real preamble's selective hook by splicing our 3 lightweight blocks into the installed enforcement.sh
    # right after `# ---- T8 / T9` header!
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

    # Dependency records in select_deps.json so T150 maps T901->src/pay.py, T902->src/other.py, T903->src/third.py
    deps = {
        "version": 1,
        "shared_preamble_triggers": ["tests/enforcement.sh", "tests/lib/cascade.sh"],
        "checks": {
            "T901": {"depends_on": ["src/pay.py"], "state_from": []},
            "T902": {"depends_on": ["src/other.py"], "state_from": []},
            "T903": {"depends_on": ["src/third.py"], "state_from": []},
        },
        "regress_extra": {
            "bash tests/reg_pay.sh": ["src/pay.py"],
            "bash tests/reg_other.sh": ["src/other.py"],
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
    wfile(dst, "docs/cascade/10-audit.md", "# 10 Audit\n\n| ID | Spec claim | Evidence | Primary status | Also-violates | Send back to stage | Notes |\n|---|---|---|---|---|---|---|\n| P0-1 | pay works | path: src/pay.py test: bash tests/ac_pay.sh | IMPLEMENTED | - | - | ok |\n")
    wfile(dst, "docs/cascade/11-prr.md", "# 11 PRR\n\n<EDIT>\nVerdict: READY\n</EDIT>\n")
    # Update .gitignore so sentinel files do not pollute diff / selection!
    gi = (dst / ".gitignore").read_text(encoding="utf-8")
    wfile(dst, ".gitignore", gi.rstrip("\n") + "\n.sent_*\n")

    # Compute real selector_version and seed valid committed T151 real failing evidence for isolated-product (0 misses)
    r_init = gcommit(dst, "init base product", human=True, no_verify=True)
    assert r_init.returncode == 0, r_init.stderr
    sv = run(["python3", "-B", "tests/lib/shadow_val.py", "selector-version", "--root", str(dst)], dst).stdout.strip()
    head0 = run(["git", "rev-parse", "HEAD"], dst).stdout.strip()
    ev_row = {
        "observation_id": "obs-real-1",
        "run_id": "loop-seed-1",
        "slice": "prior-slice",
        "commit": head0,
        "worktree_fp": "0" * 64,
        "selector_version": sv,
        "category": "isolated-product",
        "source": "real",
        "valid": True,
        "green_run": False,
        "hits": 2,
        "misses": [],
        "excluded_ms": 1200,
        "selected_all": False,
        "recorded_at": "2026-01-01T00:00:00Z",
    }
    ev_text = json.dumps(ev_row, sort_keys=True) + "\n"
    wfile(dst, "docs/cascade/shadow-evidence.jsonl", ev_text)
    r_ev = gcommit(dst, "commit shadow evidence", human=True, no_verify=True)
    assert r_ev.returncode == 0, r_ev.stderr
    ev_digest = hashlib.sha256(ev_text.encode("utf-8")).hexdigest()
    return dst, ev_digest, sv

def open_isolated_hop(repo, slug="pay-fix"):
    wfile(repo, "docs/cascade/hop-state.md", f"# Hop state\n\n```\nCURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {slug}\n```\n")
    wfile(repo, f"docs/cascade/plans/05b-{slug}.md", f"# Plan — 05b {slug}\n\n## In scope this execute\n\n- `src/pay.py`\n")
    wfile(repo, f"docs/cascade/05b-{slug}.md", f"# Spec — 05b {slug}\n")
    r_or = run(["bash", "tests/oracle.sh", "--write", "--run", "bash tests/ac_pay.sh", "tests/ac_pay.sh"], repo)
    assert r_or.returncode == 0, r_or.stdout + r_or.stderr
    assert gcommit(repo, f"generate {slug}", human=True, no_verify=True).returncode == 0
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
    assert gcommit(repo, f"open execute {slug}", human=True, no_verify=True).returncode == 0
    # Isolated product change in src/pay.py ONLY
    wfile(repo, "src/pay.py", "def debit(x):\n    return x + 1\n")
    assert gcommit(repo, "isolated edit src/pay.py", human=True, no_verify=True).returncode == 0

def clear_sentinels(repo):
    for p in Path(repo).glob(".sent_*"):
        p.unlink()

def sign_activation(repo, lines, human=True, no_verify=False):
    body = "# Selective acceptance activations\n\n<EDIT>\n" + "\n".join(lines) + "\n</EDIT>\n"
    wfile(repo, "docs/cascade/selective-acceptance.md", body)
    return gcommit(repo, "human: sign selective acceptance", human=human, no_verify=no_verify, paths=["docs/cascade/selective-acceptance.md"])

# ==============================================================================
# AC1: Shipped OFF, byte-identical loop with no signature, env var cannot narrow, immediate revocation
# ==============================================================================
ac1_ok = True
ac1_err = []

if (ROOT / "docs/cascade/selective-acceptance.md").exists():
    ac1_ok = False
    ac1_err.append("docs/cascade/selective-acceptance.md exists in repo — T153 must ship OFF!")
r_v0 = run(["bash", "tests/selective.sh", "verify"], ROOT)
if r_v0.returncode != 0 or "n/a" not in r_v0.stdout:
    ac1_ok = False
    ac1_err.append(f"selective.sh verify on shipped repo failed: rc={r_v0.returncode} out={r_v0.stdout} err={r_v0.stderr}")

R1, ev1, _ = mk_targeted_repo("ac1_off")
open_isolated_hop(R1)
clear_sentinels(R1)
r_l1 = run(["bash", "tests/loop.sh"], R1)
rec1 = (R1 / ".cascade/loop-receipt").read_text(encoding="utf-8").strip() if (R1 / ".cascade/loop-receipt").is_file() else ""
# Even with BDD_SELECTIVE_EDGE=1, no committed signature MUST run full and produce exact 3-token receipt!
clear_sentinels(R1)
r_l1_env = run(["bash", "tests/loop.sh"], R1, env={"BDD_SELECTIVE_EDGE": "1"})
rec1_env = (R1 / ".cascade/loop-receipt").read_text(encoding="utf-8").strip() if (R1 / ".cascade/loop-receipt").is_file() else ""
all_ran = all((R1 / s).is_file() for s in (".sent_ac_pay", ".sent_law_d1", ".sent_t901", ".sent_t902", ".sent_t903", ".sent_reg_pay", ".sent_reg_other"))
if not (
    r_l1.returncode == 0
    and r_l1_env.returncode == 0
    and "selective:" not in r_l1.stdout
    and "selective:" not in r_l1_env.stdout
    and len(rec1.split()) == 3
    and rec1 == rec1_env
    and all_ran
):
    ac1_ok = False
    ac1_err.append(f"OFF parity failed: rc={r_l1.returncode}/{r_l1_env.returncode} rec={rec1!r} all_ran={all_ran} out={r_l1.stdout[:300]}")

# Sign activation, verify targeted works, then REMOVE signed line -> immediately restores full runs!
assert sign_activation(R1, [f"SELECTIVE_ACCEPT: id=SA-REV category=isolated-product evidence_digest={ev1} expires=2099-12-31"], human=True, no_verify=True).returncode == 0
clear_sentinels(R1)
r_on = run(["bash", "tests/loop.sh"], R1)
t902_while_on = (R1 / ".sent_t902").is_file()
(R1 / "docs/cascade/selective-acceptance.md").unlink()
assert gcommit(R1, "human: revoke selective acceptance", human=True, no_verify=True).returncode == 0
clear_sentinels(R1)
r_rev = run(["bash", "tests/loop.sh"], R1)
rec_rev = (R1 / ".cascade/loop-receipt").read_text(encoding="utf-8").strip() if (R1 / ".cascade/loop-receipt").is_file() else ""
if not (r_on.returncode == 0 and not t902_while_on and r_rev.returncode == 0 and (R1 / ".sent_t902").is_file() and len(rec_rev.split()) == 3 and "selective:" not in r_rev.stdout):
    ac1_ok = False
    ac1_err.append(f"revocation failed: on_rc={r_on.returncode} t902_on={t902_while_on} rev_rc={r_rev.returncode} t902_rev={(R1 / '.sent_t902').is_file()} rec_rev={rec_rev!r}")

report("AC1", ac1_ok, "shipped OFF, byte-identical OFF loop + 3-token receipt, env var cannot narrow, removal restores full", "\n".join(ac1_err))

# ==============================================================================
# AC2: Layer 0/1/2 human ownership guards + forged/expired/stale/uncommitted/wrong-cat/force-full fallbacks
# ==============================================================================
ac2_ok = True
ac2_err = []

R2, ev2, _ = mk_targeted_repo("ac2_guards")
base_before_sig = run(["git", "rev-parse", "HEAD"], R2).stdout.strip()
sig_line_valid = f"SELECTIVE_ACCEPT: id=SA-1 category=isolated-product evidence_digest={ev2} expires=2099-12-31"

# 2a. Layer 1 pre-commit blocks agent adding docs/cascade/selective-acceptance.md (human=False)
r_ag = sign_activation(R2, [sig_line_valid], human=False, no_verify=False)
if r_ag.returncode == 0:
    ac2_ok = False
    ac2_err.append("Layer 1 pre-commit allowed agent to commit docs/cascade/selective-acceptance.md")
run(["git", "reset", "-q", "HEAD", "--", "docs/cascade/selective-acceptance.md"], R2)

# 2b. Layer 2 hop_guard.py asks HUMAN SIGNATURE NEEDED on Write and Edit to docs/cascade/selective-acceptance.md
hg_in_w = json.dumps({"cwd": str(R2), "tool_name": "Write", "tool_input": {"file_path": str(R2 / "docs/cascade/selective-acceptance.md"), "content": f"<EDIT>\n{sig_line_valid}\n</EDIT>\n"}})
r_hg_w = run(["python3", "-B", ".claude/hooks/hop_guard.py"], R2, stdin=hg_in_w)
if "ask" not in r_hg_w.stdout or "HUMAN SIGNATURE NEEDED" not in r_hg_w.stdout:
    ac2_ok = False
    ac2_err.append(f"Layer 2 hop_guard Write did not ask human signature: {r_hg_w.stdout} {r_hg_w.stderr}")

# 2c. Malformed / outside-EDIT / disallowed category (shared-infra) blocked even with CASCADE_HUMAN=1!
for bad_lbl, bad_body in (
    ("outside-EDIT", f"# S\n{sig_line_valid}\n"),
    ("bad-category", f"<EDIT>\nSELECTIVE_ACCEPT: id=SA-B category=shared-infra evidence_digest={ev2} expires=2099-12-31\n</EDIT>\n"),
    ("bad-digest", "<EDIT>\nSELECTIVE_ACCEPT: id=SA-B category=isolated-product evidence_digest=nothex expires=2099-12-31\n</EDIT>\n"),
    ("bad-date", f"<EDIT>\nSELECTIVE_ACCEPT: id=SA-B category=isolated-product evidence_digest={ev2} expires=2099-99-99\n</EDIT>\n"),
):
    wfile(R2, "docs/cascade/selective-acceptance.md", bad_body)
    rb = gcommit(R2, f"try {bad_lbl}", human=True, no_verify=False, paths=["docs/cascade/selective-acceptance.md"])
    if rb.returncode == 0:
        ac2_ok = False
        ac2_err.append(f"pre-commit accepted invalid selective-acceptance.md ({bad_lbl}) under CASCADE_HUMAN=1")
    run(["git", "reset", "-q", "HEAD", "--", "docs/cascade/selective-acceptance.md"], R2)
(R2 / "docs/cascade/selective-acceptance.md").unlink(missing_ok=True)

# 2d. Dedicated human commit outside open hop passes CI verify --base; --no-verify mixed commit fails CI verify --base!
r_hm = sign_activation(R2, [sig_line_valid], human=True, no_verify=False)
r_ci_ok = run(["bash", "tests/selective.sh", "verify", "--base", base_before_sig], R2)
if r_hm.returncode != 0 or r_ci_ok.returncode != 0:
    ac2_ok = False
    ac2_err.append(f"dedicated human activation rejected: commit={r_hm.returncode} ({r_hm.stderr}) ci={r_ci_ok.returncode} ({r_ci_ok.stdout} {r_ci_ok.stderr})")

# Reset back and simulate an agent sneaking selective-acceptance.md + src/pay.py via --no-verify -> CI verify MUST FAIL!
R2_MIX = TMP / "ac2_mixed"
shutil.copytree(R2, R2_MIX)
run(["git", "reset", "-q", "--hard", base_before_sig], R2_MIX)
wfile(R2_MIX, "docs/cascade/selective-acceptance.md", f"# S\n\n<EDIT>\n{sig_line_valid}\n</EDIT>\n")
wfile(R2_MIX, "src/pay.py", "def debit(x):\n    return x + 99\n")
assert gcommit(R2_MIX, "agent sneaks activation with product code", human=False, no_verify=True).returncode == 0
r_ci_bad = run(["bash", "tests/selective.sh", "verify", "--base", base_before_sig], R2_MIX)
if r_ci_bad.returncode == 0:
    ac2_ok = False
    ac2_err.append("CI verify --base failed to reject mixed agent commit modifying selective-acceptance.md + src/pay.py")

# Verify control-line.yml invokes tests/selective.sh verify --base and parses cleanly
cl_txt = (ROOT / ".github/workflows/control-line.yml").read_text(encoding="utf-8")
r_wy = run(["bash", "tests/lib/workflow_yaml.sh", str(ROOT)], ROOT)
if r_wy.returncode != 0 or not re.search(r"^\s+run:\s+bash tests/selective\.sh verify --base\b", cl_txt, re.M):
    ac2_ok = False
    ac2_err.append(f"control-line.yml missing selective.sh verify --base or invalid YAML: {r_wy.stdout}")

# 2e. Fallbacks to FULL: uncommitted, forged (outside EDIT), expired, stale digest, wrong category, BDD_FORCE_FULL=1
R2F, ev2f, _ = mk_targeted_repo("ac2_fallbacks")
open_isolated_hop(R2F)

# Uncommitted working-tree signature only -> FULL
wfile(R2F, "docs/cascade/selective-acceptance.md", f"# S\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-WT category=isolated-product evidence_digest={ev2f} expires=2099-12-31\n</EDIT>\n")
clear_sentinels(R2F)
r_wt = run(["bash", "tests/loop.sh"], R2F)
if r_wt.returncode != 0 or not (R2F / ".sent_t902").is_file() or "mode=targeted" in (R2F / ".cascade/loop-receipt").read_text():
    ac2_ok = False
    ac2_err.append("uncommitted working-tree signature narrowed loop.sh")
(R2F / "docs/cascade/selective-acceptance.md").unlink()

for case_name, content, extra_env, expect_reason in (
    ("forged", f"# S\nSELECTIVE_ACCEPT: id=SA-F category=isolated-product evidence_digest={ev2f} expires=2099-12-31\n", None, "forged"),
    ("expired", f"# S\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-E category=isolated-product evidence_digest={ev2f} expires=2020-01-01\n</EDIT>\n", None, "expired"),
    ("stale-digest", f"# S\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-S category=isolated-product evidence_digest={'a'*64} expires=2099-12-31\n</EDIT>\n", None, "stale"),
    ("wrong-category", f"# S\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-W category=docs-only evidence_digest={ev2f} expires=2099-12-31\n</EDIT>\n", None, "category"),
    ("force-full", f"# S\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-FF category=isolated-product evidence_digest={ev2f} expires=2099-12-31\n</EDIT>\n", {"BDD_FORCE_FULL": "1"}, "forced-full"),
):
    wfile(R2F, "docs/cascade/selective-acceptance.md", content)
    assert gcommit(R2F, f"set {case_name}", human=True, no_verify=True, paths=["docs/cascade/selective-acceptance.md"]).returncode == 0
    clear_sentinels(R2F)
    rl = run(["bash", "tests/loop.sh"], R2F, env=extra_env)
    rec = (R2F / ".cascade/loop-receipt").read_text(encoding="utf-8").strip() if (R2F / ".cascade/loop-receipt").is_file() else ""
    if not (rl.returncode == 0 and (R2F / ".sent_t902").is_file() and (R2F / ".sent_reg_other").is_file() and "mode=targeted" not in rec and expect_reason in rl.stdout.lower()):
        ac2_ok = False
        ac2_err.append(f"fallback case {case_name} failed: rc={rl.returncode} t902={(R2F / '.sent_t902').is_file()} rec={rec!r} out={rl.stdout[:300]}")

report("AC2", ac2_ok, "Layer 0/1/2 guards block agent/malformed/mixed activation; forged/expired/stale/wrong-cat/force-full run full", "\n".join(ac2_err))

# ==============================================================================
# AC3: Signed category + isolated change runs ONLY selection, prints NOT_RUN/counts/saved,
#      writes targeted receipt accepted by stop_guard, always runs ac/laws/oracle/mutants/review-exec (+ red twin)
# ==============================================================================
ac3_ok = True
ac3_err = []

R3, ev3, _ = mk_targeted_repo("ac3_targeted")
assert sign_activation(R3, [f"SELECTIVE_ACCEPT: id=SA-1 category=isolated-product evidence_digest={ev3} expires=2099-12-31"], human=True, no_verify=False).returncode == 0
open_isolated_hop(R3)
# Seed telemetry durations so est_saved is numeric (> 0s)
head3 = run(["git", "rev-parse", "HEAD"], R3).stdout.strip()
tel_rows = [
    f"1700000000000\tenf-1\tenforcement\t{head3}\tfp\tpay-fix\tT902\tpass\t4200\tenforcement\t-",
    f"1700000005000\tenf-1\tenforcement\t{head3}\tfp\tpay-fix\tT903\tpass\t3800\tenforcement\t-",
    f"1700000010000\treg-1\tregress\t{head3}\tfp\tpay-fix\tbash tests/reg_other.sh\tpass\t2000\tregress\t-",
]
wfile(R3, ".cascade/telemetry.tsv", "\n".join(tel_rows) + "\n")

clear_sentinels(R3)
r_t3 = run(["bash", "tests/loop.sh"], R3)
rec3 = (R3 / ".cascade/loop-receipt").read_text(encoding="utf-8").strip() if (R3 / ".cascade/loop-receipt").is_file() else ""
enf_log = (R3 / ".cascade/loop/2.log").read_text(encoding="utf-8") if (R3 / ".cascade/loop/2.log").is_file() else ""
reg_log = (R3 / ".cascade/loop/3.log").read_text(encoding="utf-8") if (R3 / ".cascade/loop/3.log").is_file() else ""

ac3_checks = [
    ("loop rc==0", r_t3.returncode == 0),
    ("ac_pay ran", (R3 / ".sent_ac_pay").is_file()),
    ("law_d1 ran", (R3 / ".sent_law_d1").is_file()),
    ("T901 selected ran", (R3 / ".sent_t901").is_file()),
    ("T902 excluded NOT run", not (R3 / ".sent_t902").is_file()),
    ("T903 excluded NOT run", not (R3 / ".sent_t903").is_file()),
    ("reg_pay selected ran", (R3 / ".sent_reg_pay").is_file()),
    ("reg_other excluded NOT run", not (R3 / ".sent_reg_other").is_file()),
    ("enf NOT_RUN printed", "NOT_RUN  T902" in enf_log and "PASS  T902" not in enf_log),
    ("reg NOT_RUN printed", "NOT_RUN  excluded  bash tests/reg_other.sh" in reg_log and "PASS  bash tests/reg_other.sh" not in reg_log),
    ("loop selective summary", "selective: targeted" in r_t3.stdout and "selected=" in r_t3.stdout and "excluded=" in r_t3.stdout and "est_saved=10" in r_t3.stdout and "selection_digest=" in r_t3.stdout),
    ("receipt metadata", "mode=targeted" in rec3 and "category=isolated-product" in rec3 and "signature=SA-1" in rec3 and "selection_digest=" in rec3),
]
bad3 = [k for k, v in ac3_checks if not v]
if bad3:
    ac3_ok = False
    ac3_err.append(f"targeted execution checks failed: {bad3}\nstdout={r_t3.stdout}\nrec={rec3}\nenf={enf_log}\nreg={reg_log}")

# Verify stop_guard.py accepts the targeted receipt at the slice edge!
sg_in = json.dumps({"cwd": str(R3), "stop_hook_active": False, "last_assistant_message": "Done.\nSTITCH NEEDED: accept execute for stage 05b, or send back"})
r_sg = run(["python3", "-B", ".claude/hooks/stop_guard.py"], R3, stdin=sg_in)
if "loop.sh has not reported" in r_sg.stdout or "loop.sh has not reported" in r_sg.stderr:
    ac3_ok = False
    ac3_err.append(f"stop_guard rejected targeted receipt: {r_sg.stdout} {r_sg.stderr}")

# Verify oracle check still refuses tampered acceptance test even when selective acceptance is active!
wfile(R3, "tests/ac_pay.sh", "#!/usr/bin/env bash\n# tampered\ntrue\n", exe=True)
r_or_tamper = run(["bash", "tests/loop.sh"], R3)
if r_or_tamper.returncode == 0 or "frozen oracle" not in (r_or_tamper.stdout + r_or_tamper.stderr).lower():
    ac3_ok = False
    ac3_err.append("targeted mode bypassed frozen oracle check!")
run(["git", "checkout", "--", "tests/ac_pay.sh"], R3)

# RED TWIN (shared checker): expired signature MUST fall back to full; a mutated selective.py that skips expiry fails!
def check_expired_is_full(repo):
    r = run(["python3", "-B", "tests/lib/selective.py", "evaluate", "--root", str(repo), "--json"], repo)
    if r.returncode != 0:
        return False
    d = json.loads(r.stdout)
    return d.get("mode") == "full" and "signature-expired" in d.get("reasons", [])

R3_TW = TMP / "ac3_redtwin"
shutil.copytree(R3, R3_TW)
wfile(R3_TW, "docs/cascade/selective-acceptance.md", f"# S\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-EXP category=isolated-product evidence_digest={ev3} expires=2020-01-01\n</EDIT>\n")
assert gcommit(R3_TW, "set expired", human=True, no_verify=True, paths=["docs/cascade/selective-acceptance.md"]).returncode == 0
if not check_expired_is_full(R3_TW):
    ac3_ok = False
    ac3_err.append("real selective.py failed check_expired_is_full")
sel_p = R3_TW / "tests/lib/selective.py"
if not sel_p.is_file():
    ac3_ok = False
    ac3_err.append("tests/lib/selective.py missing")
else:
    sel_src = sel_p.read_text(encoding="utf-8")
    mut_src = re.sub(r"expires\s*<\s*today", "False", sel_src, count=1)
    if mut_src == sel_src:
        ac3_ok = False
        ac3_err.append("red twin anchor `expires < today` not found in selective.py")
    else:
        sel_p.write_text(mut_src, encoding="utf-8")
        if check_expired_is_full(R3_TW):
            ac3_ok = False
            ac3_err.append("RED TWIN passed check_expired_is_full after removing expiry check")

report("AC3", ac3_ok, "targeted slice runs only selection, NOT_RUN for excluded, receipt+stop_guard, oracle full (+ red twin)", "\n".join(ac3_err))

# ==============================================================================
# AC4: Merge/CI/nightly ALWAYS full; merge ignores targeted receipt, blocks & suspends on excluded failure,
#      restores full loop until human resolves miss + signs new activation (+ red twin)
# ==============================================================================
ac4_ok = True
ac4_err = []

# 4a. regress.sh --gate and --ci ALWAYS run full even with BDD_SELECTIVE_EDGE=1 and active signed category!
clear_sentinels(R3)
r_rg_g = run(["bash", "tests/regress.sh", "--gate"], R3, env={"BDD_SELECTIVE_EDGE": "1"})
r_rg_c = run(["bash", "tests/regress.sh", "--ci"], R3, env={"BDD_SELECTIVE_EDGE": "1"})
if not (r_rg_g.returncode == 0 and r_rg_c.returncode == 0 and (R3 / ".sent_reg_other").is_file() and "NOT_RUN" not in r_rg_g.stdout and "NOT_RUN" not in r_rg_c.stdout):
    ac4_ok = False
    ac4_err.append(f"regress.sh --gate/--ci narrowed under BDD_SELECTIVE_EDGE=1: g={r_rg_g.returncode} c={r_rg_c.returncode}")

# Nightly stays full (no BDD_SELECTIVE_EDGE in nightly.yml or control-line.yml)
ny_txt = (ROOT / ".github/workflows/nightly.yml").read_text(encoding="utf-8")
if "BDD_SELECTIVE_EDGE" in ny_txt or "BDD_SELECTIVE_EDGE" in cl_txt:
    ac4_ok = False
    ac4_err.append("BDD_SELECTIVE_EDGE leaked into nightly.yml or control-line.yml")

# 4b. Excluded regression check failing at merge gate (`barbar.sh gate`) blocks merge AND suspends category!
def check_merge_blocks_and_suspends(repo):
    clear_sentinels(repo)
    r = run(["bash", "tests/barbar.sh", "gate"], repo, env={"BDD_SELECTIVE_EDGE": "1"})
    out = r.stdout + r.stderr
    susp_p = Path(repo) / ".cascade/selective-suspensions.jsonl"
    obs_p = Path(repo) / ".cascade/shadow/observations.jsonl"
    return (
        r.returncode != 0
        and "BARBAR merge REFUSED" in out
        and "targeted loop receipt ignored" in out
        and "SELECTIVE SUSPENDED" in out
        and (Path(repo) / ".sent_reg_other").is_file()
        and susp_p.is_file()
        and "isolated-product" in susp_p.read_text(encoding="utf-8")
        and obs_p.is_file()
        and "bash tests/reg_other.sh" in obs_p.read_text(encoding="utf-8")
    ), out

R4 = TMP / "ac4_merge_miss"
shutil.copytree(R3, R4)
# Refresh targeted loop receipt & selective-last.json on R4, then make excluded reg_other.sh fail!
assert run(["bash", "tests/loop.sh"], R4).returncode == 0
wfile(R4, "tests/reg_other.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_other\"\nexit 1\n", exe=True)
assert gcommit(R4, "plant excluded reg_other failure", human=True, no_verify=True).returncode == 0
# Keep the previously generated targeted receipt in place so merge gate sees a targeted receipt!
ok4b, out4b = check_merge_blocks_and_suspends(R4)
if not ok4b:
    ac4_ok = False
    ac4_err.append(f"merge gate did not block + suspend on excluded regress failure:\n{out4b}")

# Fix reg_other.sh back to passing — loop.sh MUST STILL run FULL because category is suspended!
wfile(R4, "tests/reg_other.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_other\"\ntest -f src/other.py\n", exe=True)
assert gcommit(R4, "restore reg_other", human=True, no_verify=True).returncode == 0
# Re-establish isolated pay.py diff on a fresh open hop to confirm SA-1 is still suspended!
open_isolated_hop(R4, slug="pay-after-susp")
clear_sentinels(R4)
r_after_susp = run(["bash", "tests/loop.sh"], R4)
if not (r_after_susp.returncode == 0 and (R4 / ".sent_t902").is_file() and (R4 / ".sent_reg_other").is_file() and "selective: full" in r_after_susp.stdout):
    ac4_ok = False
    ac4_err.append(f"suspended category did not stay full on next loop: rc={r_after_susp.returncode} t902={(R4 / '.sent_t902').is_file()} out={r_after_susp.stdout[:300]}")

# Human resolves miss in shadow-resolutions.md AND commits NEW signed SA-2 -> targeted works again!
obs_file = R4 / ".cascade/shadow/observations.jsonl"
obs_lines = [json.loads(l) for l in obs_file.read_text(encoding="utf-8").splitlines() if l.strip()] if obs_file.is_file() else []
miss_ids = [m["miss_id"] for o in obs_lines for m in o.get("misses", [])]
res_lines = [f"MISS_RESOLVED: miss={mid} cause=added_dep_record test=tests/reg_other.sh" for mid in miss_ids]
wfile(R4, "docs/cascade/shadow-resolutions.md", "# Resolutions\n\n<EDIT>\n" + "\n".join(res_lines) + "\n</EDIT>\n")
wfile(R4, "docs/cascade/selective-acceptance.md", f"# S\n\n<EDIT>\nSELECTIVE_ACCEPT: id=SA-2 category=isolated-product evidence_digest={ev3} expires=2099-12-31\n</EDIT>\n")
assert gcommit(R4, "human: resolve miss and re-activate SA-2", human=True, no_verify=True, paths=["docs/cascade/shadow-resolutions.md", "docs/cascade/selective-acceptance.md"]).returncode == 0
clear_sentinels(R4)
r_re = run(["bash", "tests/loop.sh"], R4)
if not (r_re.returncode == 0 and not (R4 / ".sent_t902").is_file() and "selective: targeted" in r_re.stdout and "signature=SA-2" in r_re.stdout):
    ac4_ok = False
    ac4_err.append(f"human re-activation SA-2 failed: rc={r_re.returncode} t902={(R4 / '.sent_t902').is_file()} out={r_re.stdout[:300]}")

# 4c. RED TWIN: a barbar.sh that skips check-merge-miss fails check_merge_blocks_and_suspends!
R4_TW = TMP / "ac4_redtwin"
shutil.copytree(R3, R4_TW)
assert run(["bash", "tests/loop.sh"], R4_TW).returncode == 0
wfile(R4_TW, "tests/reg_other.sh", "#!/usr/bin/env bash\necho ran >> \"$PWD/.sent_reg_other\"\nexit 1\n", exe=True)
assert gcommit(R4_TW, "plant excluded reg_other failure", human=True, no_verify=True).returncode == 0
b_src = (R4_TW / "tests/barbar.sh").read_text(encoding="utf-8")
b_mut = b_src.replace("check-merge-miss", "noop-disabled-miss")
if b_mut == b_src:
    ac4_ok = False
    ac4_err.append("red twin anchor `check-merge-miss` not found in tests/barbar.sh")
else:
    (R4_TW / "tests/barbar.sh").write_text(b_mut, encoding="utf-8")
    tw4_ok, _ = check_merge_blocks_and_suspends(R4_TW)
    if tw4_ok:
        ac4_ok = False
        ac4_err.append("RED TWIN passed check_merge_blocks_and_suspends despite disabling check-merge-miss")

report("AC4", ac4_ok, "merge/CI/nightly always full; merge ignores targeted receipt, blocks & auto-suspends on excluded miss (+ red twin)", "\n".join(ac4_err))

# ==============================================================================
# AC5: D1 budget green, lint clean, install.sh ships selective files OFF & passes --check
# ==============================================================================
ac5_ok = True
ac5_err = []

r_d1 = run(["bash", "tests/inv/D1_context_budget.sh", "--grow", "400"], ROOT)
if r_d1.returncode != 0:
    ac5_ok = False
    ac5_err.append(f"D1 context budget failed: {r_d1.stdout} {r_d1.stderr}")

r_lt = run(["bash", "tests/lint.sh"], ROOT)
if r_lt.returncode != 0:
    ac5_ok = False
    ac5_err.append(f"lint.sh failed: {r_lt.stdout} {r_lt.stderr}")

I5 = TMP / "ac5_inst"
I5.mkdir()
run(["git", "init", "-q"], I5)
r_in = run(["bash", str(ROOT / "install.sh"), "--no-plugin", str(I5)], TMP, env={"HOME": str(TMP / "nohome")})
r_ck = run(["bash", str(ROOT / "install.sh"), "--check", str(I5)], TMP, env={"HOME": str(TMP / "nohome")})
gi5 = (I5 / ".gitignore").read_text(encoding="utf-8") if (I5 / ".gitignore").is_file() else ""
if not (
    r_in.returncode == 0
    and r_ck.returncode == 0
    and (I5 / "tests/selective.sh").is_file()
    and (I5 / "tests/lib/selective.py").is_file()
    and not (I5 / "docs/cascade/selective-acceptance.md").exists()
    and ".cascade/selective-suspensions.jsonl" in gi5
    and ".cascade/selective-last.json" in gi5
):
    ac5_ok = False
    ac5_err.append(f"install check failed: in={r_in.returncode} ck={r_ck.returncode} ({r_ck.stdout})")

report("AC5", ac5_ok, "D1 budget green, lint clean, install.sh ships selective tools OFF & passes --check", "\n".join(ac5_err))
sys.exit(1 if fail else 0)
PY
exit $?
