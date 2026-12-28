#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t149-validator-runtime-telemetry.
# Exercises installed copies (install.sh --no-plugin):
#   AC1: slow vs fast median ordering, sample/pass/fail counts, failed check keeps time & fail result,
#        no stdout/env leakage, gitignored .cascade/telemetry.tsv, strictly read-only report.
#   AC2: mode separation (alone vs cached vs batched with exact segment time split), setup row sum
#        agrees with total run wall time within tolerance.
#   AC3: interrupted run (SIGKILL mid-loop) visibly marked INCOMPLETE with completed check preserved.
#   AC4: enforcement.sh per-check telemetry (pass/fail/skip + setup sum), unwritable .cascade/ leaves
#        loop.sh and enforcement.sh stdout, verdicts, and exit codes identical (fail-open).
#   AC5: 5000-line size bound trims oldest rows keeping newest, --kind/--mode filters, empty repo,
#        malformed rows ignored cleanly.
#   AC6: install.sh ships telemetry.sh & telemetry.py; affected.py, seam.py, pre-commit, stop_guard.py,
#        autopilot.py untouched; USAGE.md documents T149.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import hashlib, os, re, shutil, signal, stat, subprocess, sys, tempfile, time
from pathlib import Path

source = Path.cwd()
env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "CASCADE_", "BDD_", "STUB_"))}
env["DSHARP_CACHE"] = "off"
env["BDD_LOOP_RUNNER"] = "shell"
env["BDD_LOOP_CACHE"] = "off"


def run(*args, ok=True, needle="", cwd=None, extra_env=None):
    e = dict(env)
    if extra_env:
        e.update(extra_env)
    p = subprocess.run(args, cwd=cwd or repo, env=e,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if (p.returncode == 0) != ok or (needle and needle not in p.stdout):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1200:]}")
    return p.stdout


def git_commit(cwd, msg="fixture"):
    run("git", "add", "-A", cwd=cwd)
    run("git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.org",
        "-c", "core.hooksPath=/dev/null", "commit", "-qm", msg, cwd=cwd)


def parse_tsv(path: Path):
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) != 10:
            sys.exit(f"FAIL malformed telemetry row ({len(parts)} cols): {line!r}")
        rows.append(dict(
            ts_ms=int(parts[0]), run_id=parts[1], kind=parts[2], commit=parts[3],
            fingerprint=parts[4], slice=parts[5], check_id=parts[6],
            result=parts[7], duration_ms=int(parts[8]), mode=parts[9],
        ))
    return rows


def parse_report(out: str):
    checks, incompletes, summary = [], [], None
    for line in out.splitlines():
        if line.startswith("CHECK  "):
            m = re.match(
                r"^CHECK  (.+?)  kind=(\S+)  mode=(\S+)  median_ms=(\d+)  samples=(\d+)  pass=(\d+)  fail=(\d+)  skip=(\d+)$",
                line,
            )
            if not m:
                sys.exit(f"FAIL unparseable CHECK line: {line}")
            checks.append(dict(
                check_id=m.group(1), kind=m.group(2), mode=m.group(3),
                median_ms=int(m.group(4)), samples=int(m.group(5)),
                passed=int(m.group(6)), failed=int(m.group(7)), skipped=int(m.group(8)),
            ))
        elif line.startswith("INCOMPLETE  "):
            m = re.match(
                r"^INCOMPLETE  run_id=(\S+)  kind=(\S+)  slice=(\S+)  commit=(\S+)  completed_checks=(\d+)$",
                line,
            )
            if not m:
                sys.exit(f"FAIL unparseable INCOMPLETE line: {line}")
            incompletes.append(dict(
                run_id=m.group(1), kind=m.group(2), slice=m.group(3),
                commit=m.group(4), completed_checks=int(m.group(5)),
            ))
        elif line.startswith("SUMMARY  "):
            m = re.match(r"^SUMMARY  runs=(\d+)  complete=(\d+)  incomplete=(\d+)  checks=(\d+)$", line)
            if not m:
                sys.exit(f"FAIL unparseable SUMMARY line: {line}")
            summary = dict(runs=int(m.group(1)), complete=int(m.group(2)),
                           incomplete=int(m.group(3)), checks=int(m.group(4)))
    return checks, incompletes, summary


def write_goal(cwd: Path, slug: str, validators: list[str]):
    lines = ["# goal", "", "```", "GOAL_STAGE: 05b", f"GOAL_SLICE: {slug}"]
    lines += [f"VALIDATOR: {v}" for v in validators]
    lines += ["```", ""]
    (cwd / "docs/cascade/goal.md").write_text("\n".join(lines))


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # AC6a: install.sh ships tests/telemetry.sh and tests/lib/telemetry.py
    if not (installed / "tests/telemetry.sh").is_file() or not (installed / "tests/lib/telemetry.py").is_file():
        sys.exit("FAIL AC6 install.sh did not ship tests/telemetry.sh and tests/lib/telemetry.py")

    # =========================================================================
    # Repo 1: Installed repo for AC1, AC2, AC3, AC4, AC5
    # =========================================================================
    repo = Path(tmp) / "repo"
    run("git", "init", "-q", str(repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, repo / folder)
    # Remove oracle so lightweight loop tests run directly
    (repo / "tests/oracle.sh").unlink()
    (repo / "tests/lib/oracle.py").unlink()
    (repo / ".gitignore").write_text(".cascade/\n")
    docs = repo / "docs/cascade"
    (docs / "laws").mkdir(parents=True)
    (docs / "envelope.md").write_text("# Envelope\n\n## Laws\n\n<EDIT>\n</EDIT>\n\n## Settings\n\n<EDIT>\n- LOOP_CACHE_PATHS: app.txt :: bash check_cached.sh\n</EDIT>\n")
    (docs / "hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: tele\n")
    (repo / "app.txt").write_text("v1\n")
    (repo / "check_cached.sh").write_text("#!/usr/bin/env bash\nsleep 0.25\n")
    (repo / "check_cached.sh").chmod(0o755)
    git_commit(repo, "seed tele repo")

    # =========================================================================
    # AC1: Slow vs fast ordering, failed check keeps time/result, no leaks, read-only report
    # =========================================================================
    slow_cmd = "sleep 0.45 && echo SECRET_OUT_TOKEN"
    fast_cmd = "true"
    fail_cmd = "sleep 0.25 && echo SECRET_FAIL_OUT && exit 1"
    write_goal(repo, "tele", [fast_cmd, slow_cmd])
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 2/2", extra_env={"SECRET_ENV_KEY": "super-secret-xyz"})
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 2/2", extra_env={"SECRET_ENV_KEY": "super-secret-xyz"})

    write_goal(repo, "tele", [fast_cmd, fail_cmd])
    run("bash", "tests/loop.sh", cwd=repo, ok=False, needle="LOOP 1/2", extra_env={"SECRET_ENV_KEY": "super-secret-xyz"})

    tfile = repo / ".cascade/telemetry.tsv"
    if not tfile.is_file():
        sys.exit("FAIL AC1 .cascade/telemetry.tsv was not created")
    if ".cascade/telemetry.tsv" in run("git", "status", "--short", cwd=repo):
        sys.exit("FAIL AC1 .cascade/telemetry.tsv is not gitignored")
    raw_tsv = tfile.read_text(encoding="utf-8")
    for leak in ("SECRET_OUT_TOKEN", "SECRET_FAIL_OUT", "super-secret-xyz"):
        if leak in raw_tsv:
            sys.exit(f"FAIL AC1 telemetry leaked {leak!r}")

    sha_before = hashlib.sha256(tfile.read_bytes()).hexdigest()
    rep1 = run("bash", "tests/telemetry.sh", "--root", str(repo), cwd=repo)
    sha_after = hashlib.sha256(tfile.read_bytes()).hexdigest()
    if sha_before != sha_after:
        sys.exit("FAIL AC1 tests/telemetry.sh modified .cascade/telemetry.tsv")

    checks1, inc1, sum1 = parse_report(rep1)
    alone_checks = [c for c in checks1 if c["kind"] == "loop" and c["mode"] == "alone"]
    ids_order = [c["check_id"] for c in alone_checks]
    if ids_order.index(slow_cmd) >= ids_order.index(fast_cmd):
        sys.exit(f"FAIL AC1 slow check did not sort before fast check: {alone_checks}")
    slow_c = next(c for c in alone_checks if c["check_id"] == slow_cmd)
    fast_c = next(c for c in alone_checks if c["check_id"] == fast_cmd)
    fail_c = next(c for c in alone_checks if c["check_id"] == fail_cmd)
    if (slow_c["samples"], slow_c["passed"], slow_c["failed"]) != (2, 2, 0) or slow_c["median_ms"] < 350:
        sys.exit(f"FAIL AC1 unexpected slow check stats: {slow_c}")
    if (fast_c["samples"], fast_c["passed"], fast_c["failed"]) != (3, 3, 0):
        sys.exit(f"FAIL AC1 unexpected fast check stats: {fast_c}")
    if (fail_c["samples"], fail_c["passed"], fail_c["failed"]) != (1, 0, 1) or fail_c["median_ms"] < 180:
        sys.exit(f"FAIL AC1 failed check did not preserve time/result: {fail_c}")
    if inc1 or not sum1 or (sum1["runs"], sum1["complete"], sum1["incomplete"]) != (3, 3, 0):
        sys.exit(f"FAIL AC1 unexpected summary/incompletes: sum={sum1} inc={inc1}")
    print("PASS  AC1  slow>fast ordering, failed check time+result, no stdout/env leak, read-only report")

    # =========================================================================
    # AC2: Mode separation (alone vs cached vs batched) + setup row sum agreement
    # =========================================================================
    # 2a: cached mode (run twice with BDD_LOOP_CACHE=on; 1st = alone, 2nd = cached)
    write_goal(repo, "tele", ["bash check_cached.sh"])
    run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 1/1", extra_env={"BDD_LOOP_CACHE": "on"})
    run("bash", "tests/loop.sh", cwd=repo, needle="(cached)", extra_env={"BDD_LOOP_CACHE": "on"})

    # 2b: batched Gradle mode (synthetic ./gradlew proving 2 consecutive lines in 1 build)
    gradlew = repo / "gradlew"
    gradlew.write_text(
        "#!/usr/bin/env bash\n"
        'if [[ "$*" == *bddAffectedProjects* && -n "${BDD_AFFECTED_OUT:-}" ]]; then\n'
        '  printf ":a\\ta\\t\\n:b\\tb\\t\\n" > "$BDD_AFFECTED_OUT"; exit 0\n'
        "fi\n"
        "sleep 0.30\n"
        "mkdir -p a/build/test-results/test b/build/test-results/test\n"
        'printf \'<testsuite tests="1" failures="0" errors="0" skipped="0"/>\\n\' > a/build/test-results/test/TEST-a.xml\n'
        'printf \'<testsuite tests="1" failures="0" errors="0" skipped="0"/>\\n\' > b/build/test-results/test/TEST-b.xml\n'
        "exit 0\n"
    )
    gradlew.chmod(0o755)
    (repo / "a").mkdir(); (repo / "b").mkdir()
    write_goal(repo, "tele", ["./gradlew :a:test", "./gradlew :b:test"])
    run("bash", "tests/loop.sh", cwd=repo, needle="proven in 1 gradle build",
        extra_env={"BDD_LOOP_RUNNER": "auto", "BDD_GRADLE_TUNING": "off"})

    rep2 = run("bash", "tests/telemetry.sh", "--root", str(repo), cwd=repo)
    checks2, _, _ = parse_report(rep2)
    cached_alone = [c for c in checks2 if c["check_id"] == "bash check_cached.sh" and c["mode"] == "alone"]
    cached_hit = [c for c in checks2 if c["check_id"] == "bash check_cached.sh" and c["mode"] == "cached"]
    batched_rows = [c for c in checks2 if c["mode"] == "batched" and c["check_id"] in ("./gradlew :a:test", "./gradlew :b:test")]
    if len(cached_alone) != 1 or len(cached_hit) != 1:
        sys.exit(f"FAIL AC2 cached mode was not kept separate from alone: {checks2}")
    if len(batched_rows) != 2 or not all(r["passed"] == 1 for r in batched_rows):
        sys.exit(f"FAIL AC2 batched Gradle rows missing or wrong mode: {checks2}")

    # Verify sum(check rows + setup row) agrees with run wall time within +-150ms for EVERY completed run
    all_rows = parse_tsv(tfile)
    by_run = {}
    for r in all_rows:
        by_run.setdefault(r["run_id"], []).append(r)
    for rid, rlist in by_run.items():
        run_rows = [r for r in rlist if r["mode"] == "run"]
        setup_rows = [r for r in rlist if r["mode"] == "setup"]
        other_rows = [r for r in rlist if r["mode"] != "run"]
        if len(run_rows) != 1 or run_rows[0]["result"] not in ("pass", "fail"):
            sys.exit(f"FAIL AC2 completed run {rid} missing valid run row: {run_rows}")
        if len(setup_rows) != 1:
            sys.exit(f"FAIL AC2 completed run {rid} missing setup row: {setup_rows}")
        total_ms = run_rows[0]["duration_ms"]
        sum_ms = sum(r["duration_ms"] for r in other_rows)
        if abs(total_ms - sum_ms) > 150:
            sys.exit(f"FAIL AC2 run {rid} sum={sum_ms}ms disagrees with total={total_ms}ms")
    print("PASS  AC2  alone/cached/batched modes separated; setup row sum agrees with run wall time")

    # =========================================================================
    # AC3: Interrupted run (SIGKILL mid-loop) visibly marked INCOMPLETE
    # =========================================================================
    marker = repo / ".cascade/step1.done"
    write_goal(repo, "tele", [f"touch {marker}", "sleep 20"])
    e3 = dict(env)
    proc = subprocess.Popen(["bash", "tests/loop.sh"], cwd=repo, env=e3,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
    deadline = time.time() + 15
    while time.time() < deadline and not marker.exists():
        time.sleep(0.05)
    time.sleep(0.35)  # allow check 1 telemetry row to flush
    os.killpg(proc.pid, signal.SIGKILL)
    proc.wait(timeout=10)
    # Clean stale lock if any before next tests
    lock_dir = repo / ".git/cascade-loop.lock"
    if lock_dir.exists():
        shutil.rmtree(lock_dir)

    rep3 = run("bash", "tests/telemetry.sh", "--root", str(repo), cwd=repo)
    _, inc3, sum3 = parse_report(rep3)
    if len(inc3) != 1 or inc3[0]["kind"] != "loop" or inc3[0]["completed_checks"] < 1:
        sys.exit(f"FAIL AC3 interrupted run not reported as INCOMPLETE with completed check: {rep3}")
    if not sum3 or sum3["incomplete"] != 1:
        sys.exit(f"FAIL AC3 SUMMARY did not count incomplete=1: {sum3}")
    print("PASS  AC3  interrupted loop run visibly marked INCOMPLETE with completed check preserved")

    # =========================================================================
    # AC4: Enforcement per-check telemetry + unwritable .cascade/ fail-open
    # =========================================================================
    enf_src = (installed / "tests/enforcement.sh").read_text(encoding="utf-8").splitlines()
    t8_idx = next(i for i, l in enumerate(enf_src) if l.startswith("# ---- T8 / T9"))
    t11_idx = next(i for i, l in enumerate(enf_src) if l.startswith("# ---- T11 "))
    tail_idx = next(i for i, l in enumerate(enf_src) if l.startswith('if [[ "$fail" -ne 0 ]]'))
    mini_enf = repo / "tests/mini_enforcement.sh"
    mini_body = (
        enf_src[:t8_idx]
        + enf_src[t8_idx:t11_idx]
        + ['t T_SYNTH_FAIL 0 "synthetic fail check"']
        + ['echo "SKIP  T_SYNTH_SKIP  synthetic skip"']
        + ['_enf_skip T_SYNTH_SKIP']
        + enf_src[tail_idx:]
    )
    mini_enf.write_text("\n".join(mini_body) + "\n", encoding="utf-8")
    mini_enf.chmod(0o755)
    out_enf = run("bash", "tests/mini_enforcement.sh", cwd=repo, ok=False, needle="FAIL  T_SYNTH_FAIL")
    if "PASS  T8 " not in out_enf or "PASS  T9 " not in out_enf or "PASS  T10 " not in out_enf:
        sys.exit(f"FAIL AC4 mini_enforcement did not preserve T8-T10 PASS lines:\n{out_enf}")

    rep_enf = run("bash", "tests/telemetry.sh", "--root", str(repo), "--kind", "enforcement", cwd=repo)
    enf_checks, enf_inc, enf_sum = parse_report(rep_enf)
    enf_by_id = {c["check_id"]: c for c in enf_checks}
    for tid, want in [("T8", (1, 0, 0)), ("T9", (1, 0, 0)), ("T10", (1, 0, 0)),
                      ("T_SYNTH_FAIL", (0, 1, 0)), ("T_SYNTH_SKIP", (0, 0, 1))]:
        if tid not in enf_by_id:
            sys.exit(f"FAIL AC4 missing enforcement telemetry row for {tid}: {rep_enf}")
        c = enf_by_id[tid]
        if (c["passed"], c["failed"], c["skipped"]) != want or c["mode"] != "enforcement":
            sys.exit(f"FAIL AC4 wrong enforcement stats for {tid}: {c}")
    if enf_inc or not enf_sum or enf_sum["complete"] != 1:
        sys.exit(f"FAIL AC4 enforcement run summary wrong: {enf_sum} inc={enf_inc}")
    # Verify enforcement setup + checks sum agrees with enforcement:run total
    enf_rows = [r for r in parse_tsv(tfile) if r["kind"] == "enforcement"]
    enf_run_row = next(r for r in enf_rows if r["mode"] == "run")
    enf_sum_ms = sum(r["duration_ms"] for r in enf_rows if r["mode"] != "run")
    if abs(enf_run_row["duration_ms"] - enf_sum_ms) > 150:
        sys.exit(f"FAIL AC4 enforcement sum={enf_sum_ms}ms disagrees with total={enf_run_row['duration_ms']}ms")

    # Unwritable .cascade/ leaves loop.sh and enforcement.sh verdicts + stdout identical
    ro_repo = Path(tmp) / "ro-repo"
    shutil.copytree(repo, ro_repo)
    write_goal(ro_repo, "tele", ["true", "echo ok"])
    # Capture baseline stdout with writable .cascade/
    base_loop_out = run("bash", "tests/loop.sh", cwd=ro_repo, needle="LOOP 2/2")
    # Now make .cascade/ and telemetry.tsv read-only
    ro_tfile = ro_repo / ".cascade/telemetry.tsv"
    ro_tfile.chmod(0o444)
    (ro_repo / ".cascade").chmod(0o555)
    try:
        ro_loop_out = run("bash", "tests/loop.sh", cwd=ro_repo, needle="LOOP 2/2")
        if "Traceback" in ro_loop_out or "PermissionError" in ro_loop_out or "telemetry" in ro_loop_out.lower():
            sys.exit(f"FAIL AC4 unwritable .cascade/ leaked telemetry error:\n{ro_loop_out}")
        # Verdict lines must match
        norm = lambda s: [l for l in s.splitlines() if l.startswith(("PASS ", "FAIL ", "LOOP ", "Hop edge."))]
        if norm(base_loop_out) != norm(ro_loop_out):
            sys.exit(f"FAIL AC4 unwritable .cascade/ changed loop verdict:\n{base_loop_out}\n---\n{ro_loop_out}")
        ro_enf_out = run("bash", "tests/mini_enforcement.sh", cwd=ro_repo, ok=False, needle="FAIL  T_SYNTH_FAIL")
        if "Traceback" in ro_enf_out or "PermissionError" in ro_enf_out:
            sys.exit(f"FAIL AC4 unwritable .cascade/ leaked error in enforcement.sh:\n{ro_enf_out}")
    finally:
        (ro_repo / ".cascade").chmod(0o755)
        ro_tfile.chmod(0o644)
    print("PASS  AC4  enforcement.sh per-check telemetry & unwritable .cascade/ fail-open verified")

    # =========================================================================
    # AC5: 5000-line cap, --mode filter, empty repo, malformed lines ignored
    # =========================================================================
    cap_repo = Path(tmp) / "cap-repo"
    (cap_repo / ".cascade").mkdir(parents=True)
    # Seed 5050 lines + 2 malformed lines
    seed_lines = [
        f"{1000 + i}\trun-{i}\tloop\t{'a'*40}\tfp\ts\tchk-{i}\tpass\t10\talone"
        for i in range(5050)
    ] + ["bad-malformed-line", "1\t2\t3"]
    cap_file = cap_repo / ".cascade/telemetry.tsv"
    cap_file.write_text("\n".join(seed_lines) + "\n", encoding="utf-8")
    run(sys.executable, "-B", str(installed / "tests/lib/telemetry.py"),
        "record", str(cap_repo), "run-newest", "loop", "b" * 40, "fp", "s", "chk-newest", "pass", "999", "alone",
        cwd=cap_repo)
    kept = cap_file.read_text(encoding="utf-8").splitlines()
    if len(kept) > 5000:
        sys.exit(f"FAIL AC5 telemetry.tsv exceeded 5000-line bound: {len(kept)}")
    if "chk-newest" not in kept[-1] or any(l.startswith("1000\t") for l in kept):
        sys.exit("FAIL AC5 trimming did not drop oldest rows while retaining newest")
    # Report ignores malformed lines cleanly and filters by --mode
    cap_file.write_text(cap_file.read_text(encoding="utf-8") + "corrupt\tline\n", encoding="utf-8")
    rep_cap = run("bash", str(installed / "tests/telemetry.sh"), "--root", str(cap_repo), "--mode", "alone", cwd=cap_repo)
    c_cap, _, _ = parse_report(rep_cap)
    if not c_cap or c_cap[0]["check_id"] != "chk-newest":
        sys.exit(f"FAIL AC5 newest slowest check not first or malformed row crashed report: {rep_cap[:400]}")

    empty_dir = Path(tmp) / "empty-dir"
    empty_dir.mkdir()
    run("bash", str(installed / "tests/telemetry.sh"), "--root", str(empty_dir), cwd=empty_dir, needle="TELEMETRY empty")
    print("PASS  AC5  5000-line cap, --mode filter, empty repo, malformed-row resilience verified")

    # =========================================================================
    # AC6: Protected files untouched & USAGE.md documents T149
    # =========================================================================
    expected_sha = {
        "tests/lib/affected.py": "1c1c4480ad2a88fe15ae397538775395636ed18c78f3ae771a304bd67fd90eb5",
        ".claude/hooks/seam.py": "b024c9a1c67d0210ccb394ae860dd7dfdb7a055c44b17ada895b37e6e906024d",
        ".githooks/pre-commit": "9fb904b7216bd3daf15a27efa7a41935513dc0c50e6df9737c8a818bad9189d2",
        ".claude/hooks/stop_guard.py": "74d22cf57f8a31523c0adbe6710c5421d494fefcadff92922195cf88634254c1",
        "tests/lib/autopilot.py": "70ae17b951fe1ff026d1d2940237c74161930f1a9ec0e5aa6e3d8fb340ac8136",
    }
    for rel, want in expected_sha.items():
        got = hashlib.sha256((source / rel).read_bytes()).hexdigest()
        if got != want:
            sys.exit(f"FAIL AC6 {rel} was modified: expected {want}, got {got}")
    usage = (source / "USAGE.md").read_text(encoding="utf-8")
    for term in ("tests/telemetry.sh", ".cascade/telemetry.tsv"):
        if term not in usage:
            sys.exit(f"FAIL AC6 USAGE.md missing {term!r}")
    print("PASS  AC6  install.sh ships telemetry, protected files untouched, USAGE.md documented")
PY
