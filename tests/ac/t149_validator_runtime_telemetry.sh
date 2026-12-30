#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t149-validator-runtime-telemetry (v2, after C1–C10 critique).
# Exercises installed copies (install.sh --no-plugin):
#   AC1: real install.sh .gitignore ignores telemetry.tsv & telemetry.lock (C2), slow vs fast median
#        ordering, failed check keeps time & fail result, no stdout/env leakage, read-only report,
#        true wall-time agreement vs external timer (C4).
#   AC2: mode separation (alone vs cached vs batched + failed batch fallback C9), setup row sum
#        agrees with stored total (+-150ms) and external wall time without double-counting (C4).
#   AC3: interrupted run (SIGKILL mid-loop) visibly marked INCOMPLETE with completed check preserved.
#   AC4: enforcement.sh per-check telemetry (pass/fail/t_skip C7, setup excluded from T8 C6,
#        nested parent_run_id linked to parent loop C1), unwritable .cascade/ AND missing telemetry.py
#        leave full normalized stdout+stderr, verdicts, and exit codes identical (C8).
#   AC5: whole-run 5000-line cap preserving newest run lifecycle & SUMMARY semantics (C10), concurrent
#        writers (flock + atomic replace C5) lose 0 rows, --kind/--mode filters, empty repo, malformed
#        rows ignored cleanly.
#   AC6: install.sh ships telemetry.sh & telemetry.py; root .gitignore ignores telemetry files;
#        forward-compatible gate non-coupling check (C3); USAGE.md documents T149.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -B - <<'PY'
import hashlib, os, re, shutil, signal, subprocess, sys, tempfile, time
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
    t0 = time.monotonic()
    p = subprocess.run(args, cwd=cwd or repo, env=e,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    elapsed_ms = int((time.monotonic() - t0) * 1000)
    if (p.returncode == 0) != ok or (needle and needle not in p.stdout):
        sys.exit(f"FAIL {args} expected ok={ok} needle={needle!r}, got rc={p.returncode}:\n{p.stdout[-1200:]}")
    return p.stdout, elapsed_ms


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
        if len(parts) != 11:
            sys.exit(f"FAIL malformed telemetry row ({len(parts)} cols, expected 11): {line!r}")
        rows.append(dict(
            ts_ms=int(parts[0]), run_id=parts[1], kind=parts[2], commit=parts[3],
            fingerprint=parts[4], slice=parts[5], check_id=parts[6],
            result=parts[7], duration_ms=int(parts[8]), mode=parts[9],
            parent_run_id=parts[10],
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


def norm_out(text: str) -> str:
    text = re.sub(r"^.*tests/lib/cascade\.sh: line \d+: printf: write error: Broken pipe\n?", "", text, flags=re.M)
    return re.sub(r"\(\d+s\)", "(Ns)", text)


with tempfile.TemporaryDirectory() as tmp:
    installed = Path(tmp) / "installed"
    run("git", "init", "-q", str(installed), cwd=tmp)
    run("bash", str(source / "install.sh"), "--no-plugin", str(installed), cwd=tmp)

    # AC6a: install.sh ships tests/telemetry.sh and tests/lib/telemetry.py
    if not (installed / "tests/telemetry.sh").is_file() or not (installed / "tests/lib/telemetry.py").is_file():
        sys.exit("FAIL AC6 install.sh did not ship tests/telemetry.sh and tests/lib/telemetry.py")

    # =========================================================================
    # Repo 1: Installed repo using install.sh's REAL .gitignore (C2!)
    # =========================================================================
    repo = Path(tmp) / "repo"
    run("git", "init", "-q", str(repo), cwd=tmp)
    for folder in ("tests", ".githooks", ".claude/hooks"):
        shutil.copytree(installed / folder, repo / folder)
    shutil.copy2(installed / ".gitignore", repo / ".gitignore")
    (repo / "tests/oracle.sh").unlink()
    (repo / "tests/lib/oracle.py").unlink()
    docs = repo / "docs/cascade"
    (docs / "laws").mkdir(parents=True)
    (docs / "envelope.md").write_text(
        "# Envelope\n\n## Laws\n\n<EDIT>\n</EDIT>\n\n## Settings\n\n<EDIT>\n"
        "- LOOP_CACHE_PATHS: app.txt :: bash check_cached.sh\n</EDIT>\n"
    )
    (docs / "hop-state.md").write_text("CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: tele\n")
    (repo / "app.txt").write_text("v1\n")
    (repo / "check_cached.sh").write_text("#!/usr/bin/env bash\nsleep 0.25\n")
    (repo / "check_cached.sh").chmod(0o755)
    git_commit(repo, "seed tele repo")

    # =========================================================================
    # AC1: Slow vs fast ordering, failed check keeps time/result, no leaks,
    #      real install.sh .gitignore (C2), read-only report, external wall time (C4)
    # =========================================================================
    (repo / "slow_check.sh").write_text("#!/usr/bin/env bash\nsleep 0.45\necho SECRET_OUT_TOKEN\necho \"$SECRET_ENV_KEY\"\n")
    (repo / "slow_check.sh").chmod(0o755)
    (repo / "fail_check.sh").write_text("#!/usr/bin/env bash\nsleep 0.25\necho SECRET_FAIL_OUT\necho \"$SECRET_ENV_KEY\"\nexit 1\n")
    (repo / "fail_check.sh").chmod(0o755)
    slow_cmd = "bash slow_check.sh"
    fast_cmd = "true"
    fail_cmd = "bash fail_check.sh"
    write_goal(repo, "tele", [fast_cmd, slow_cmd])
    _, ext1 = run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 2/2", extra_env={"SECRET_ENV_KEY": "super-secret-xyz"})
    _, ext2 = run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 2/2", extra_env={"SECRET_ENV_KEY": "super-secret-xyz"})

    write_goal(repo, "tele", [fast_cmd, fail_cmd])
    _, ext3 = run("bash", "tests/loop.sh", cwd=repo, ok=False, needle="LOOP 1/2", extra_env={"SECRET_ENV_KEY": "super-secret-xyz"})

    tfile = repo / ".cascade/telemetry.tsv"
    if not tfile.is_file():
        sys.exit("FAIL AC1 .cascade/telemetry.tsv was not created")
    # C2: verify install.sh's actual .gitignore ignores BOTH telemetry.tsv and telemetry.lock!
    st_out, _ = run("git", "status", "--short", cwd=repo)
    if ".cascade/telemetry" in st_out:
        sys.exit(f"FAIL AC1 C2 .cascade/telemetry files are not gitignored by install.sh .gitignore:\n{st_out}")
    run("git", "check-ignore", "-q", ".cascade/telemetry.tsv", cwd=repo)
    run("git", "check-ignore", "-q", ".cascade/telemetry.lock", cwd=repo)

    raw_tsv = tfile.read_text(encoding="utf-8")
    for leak in ("SECRET_OUT_TOKEN", "SECRET_FAIL_OUT", "super-secret-xyz"):
        if leak in raw_tsv:
            sys.exit(f"FAIL AC1 telemetry leaked {leak!r}")

    sha_before = hashlib.sha256(tfile.read_bytes()).hexdigest()
    rep1, _ = run("bash", "tests/telemetry.sh", "--root", str(repo), cwd=repo)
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
    # C4: verify run totals agree with external wall-clock measurements!
    ac1_run_rows = [r for r in parse_tsv(tfile) if r["mode"] == "run"]
    for rr, ext_ms in zip(ac1_run_rows, (ext1, ext2, ext3)):
        if abs(rr["duration_ms"] - ext_ms) > 1500:
            sys.exit(f"FAIL AC1 C4 stored run duration={rr['duration_ms']}ms disagrees with external={ext_ms}ms")
    print("PASS  AC1  real .gitignore, slow>fast, fail time+result, no leaks, read-only, wall-time match")

    # =========================================================================
    # AC2: Mode separation (alone vs cached vs batched + failed batch fallback C9)
    #      + non-tautological sum vs stored total AND external wall time (C4)
    # =========================================================================
    write_goal(repo, "tele", ["bash check_cached.sh"])
    _, ext_c1 = run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 1/1", extra_env={"BDD_LOOP_CACHE": "on"})
    _, ext_c2 = run("bash", "tests/loop.sh", cwd=repo, needle="(cached)", extra_env={"BDD_LOOP_CACHE": "on"})

    # 2b: successful batched Gradle build proving 2 consecutive lines in 1 build (~300ms)
    stub62 = source / "tests/ac/fixtures/gradlew-stub.py"
    (repo / "gradle/wrapper").mkdir(parents=True, exist_ok=True)
    (repo / "gradle/wrapper/gradle-wrapper.properties").write_text(
        "distributionUrl=https\\://services.gradle.org/distributions/gradle-8.14.3-bin.zip\n"
    )
    (repo / "gradle-stub.json").write_text(
        '{"tasks": {":a:test": {"test": true, "tests": ["a.ATest#ok"]}, ":b:test": {"test": true, "tests": ["b.BTest#ok"]}}, "select": {}}\n'
    )
    gradlew = repo / "gradlew"
    gradlew.write_text(
        f"#!/usr/bin/env bash\n"
        f"sleep 0.25\n"
        f'if [[ -f fail_batch.flag && "$*" == *"-I"* ]]; then exit 1; fi\n'
        f'exec python3 -B "{stub62}" "$@"\n'
    )
    gradlew.chmod(0o755)
    write_goal(repo, "tele", ["./gradlew :a:test", "./gradlew :b:test"])
    _, ext_b1 = run("bash", "tests/loop.sh", cwd=repo, needle="proven in 1 gradle build",
                    extra_env={"BDD_LOOP_RUNNER": "auto", "BDD_GRADLE_TUNING": "off"})

    # 2c: C9 — failed shared Gradle batch (m == 0) records gradle:batch-fallback#0 (fail, batched) instead of hiding in setup!
    (repo / "fail_batch.flag").write_text("1\n")
    _, ext_b2 = run("bash", "tests/loop.sh", cwd=repo, needle="LOOP 2/2",
                    extra_env={"BDD_LOOP_RUNNER": "auto", "BDD_GRADLE_TUNING": "off"})
    (repo / "fail_batch.flag").unlink()

    rep2, _ = run("bash", "tests/telemetry.sh", "--root", str(repo), cwd=repo)
    checks2, _, _ = parse_report(rep2)
    cached_alone = [c for c in checks2 if c["check_id"] == "bash check_cached.sh" and c["mode"] == "alone"]
    cached_hit = [c for c in checks2 if c["check_id"] == "bash check_cached.sh" and c["mode"] == "cached"]
    batched_ok = [c for c in checks2 if c["mode"] == "batched" and c["check_id"] in ("./gradlew :a:test", "./gradlew :b:test")]
    batched_fb = [c for c in checks2 if c["mode"] == "batched" and c["check_id"].startswith("gradle:batch-fallback#")]
    fallback_alone = [c for c in checks2 if c["mode"] == "alone" and c["check_id"] in ("./gradlew :a:test", "./gradlew :b:test")]
    if len(cached_alone) != 1 or len(cached_hit) != 1:
        sys.exit(f"FAIL AC2 cached mode was not kept separate from alone: {checks2}")
    if len(batched_ok) != 2 or not all(r["passed"] == 1 for r in batched_ok):
        sys.exit(f"FAIL AC2 batched Gradle rows missing or wrong mode: {checks2}")
    batched_sum = sum(r["median_ms"] for r in batched_ok)
    if batched_sum > ext_b1 + 100 or any(r["median_ms"] > ext_b1 * 0.65 for r in batched_ok):
        sys.exit(f"FAIL AC2 S2 batched rows appear double-counted (sum={batched_sum}ms, rows={batched_ok}, ext={ext_b1}ms)")
    if len(batched_fb) != 1 or batched_fb[0]["failed"] != 1 or batched_fb[0]["median_ms"] < 200:
        sys.exit(f"FAIL AC2 C9 failed Gradle batch fallback not recorded as batched fail row: {checks2}")
    if len(fallback_alone) != 2 or not all(r["passed"] == 1 for r in fallback_alone):
        sys.exit(f"FAIL AC2 S4 failed-batch fallback alone rows missing or wrong mode: {checks2}")

    all_rows = parse_tsv(tfile)
    by_run = {}
    for r in all_rows:
        by_run.setdefault(r["run_id"], []).append(r)
    ext_map = [ext1, ext2, ext3, ext_c1, ext_c2, ext_b1, ext_b2]
    for (rid, rlist), ext_ms in zip(by_run.items(), ext_map):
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
        if abs(total_ms - ext_ms) > 1500:
            sys.exit(f"FAIL AC2 C4 run {rid} total={total_ms}ms disagrees with external={ext_ms}ms (possible double-counting)")
    print("PASS  AC2  alone/cached/batched + failed batch fallback separated; sum & external wall-time agree")

    # =========================================================================
    # AC3: Interrupted run (SIGKILL mid-loop) visibly marked INCOMPLETE
    # =========================================================================
    marker = repo / ".cascade/step1.done"
    step1_cmd = f"touch {marker}"
    write_goal(repo, "tele", [step1_cmd, "sleep 20"])
    proc = subprocess.Popen(["bash", "tests/loop.sh"], cwd=repo, env=dict(env),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
    deadline = time.time() + 15
    while time.time() < deadline:
        if tfile.is_file() and step1_cmd in tfile.read_text(encoding="utf-8", errors="replace"):
            break
        time.sleep(0.05)
    os.killpg(proc.pid, signal.SIGKILL)
    proc.wait(timeout=10)
    lock_dir = repo / ".git/cascade-loop.lock"
    if lock_dir.exists():
        shutil.rmtree(lock_dir)

    rep3, _ = run("bash", "tests/telemetry.sh", "--root", str(repo), cwd=repo)
    _, inc3, sum3 = parse_report(rep3)
    if len(inc3) != 1 or inc3[0]["kind"] != "loop" or inc3[0]["completed_checks"] < 1:
        sys.exit(f"FAIL AC3 interrupted run not reported as INCOMPLETE with completed check: {rep3}")
    if not sum3 or sum3["incomplete"] != 1:
        sys.exit(f"FAIL AC3 SUMMARY did not count incomplete=1: {sum3}")
    print("PASS  AC3  interrupted loop run visibly marked INCOMPLETE with completed check preserved")

    # =========================================================================
    # AC4: Enforcement per-check telemetry (C1 parent_run_id, C6 setup split,
    #      C7 public t_skip) + unwritable .cascade/ AND missing telemetry.py (C8)
    # =========================================================================
    enf_src = (installed / "tests/enforcement.sh").read_text(encoding="utf-8").splitlines()
    t8_idx = next(i for i, l in enumerate(enf_src) if l.startswith("# ---- T8 / T9"))
    t11_idx = next(i for i, l in enumerate(enf_src) if l.startswith("# ---- T11 "))
    tail_idx = next(i for i, l in enumerate(enf_src) if l.startswith('if [[ "$fail" -ne 0 ]]'))
    mini_enf = repo / "tests/mini_enforcement.sh"
    # Inject a 0.30s header setup pause before the product's own _enf_mark (S1) to prove C6 charges setup to enforcement:setup, NOT T8!
    mark_idx = next((i for i, l in enumerate(enf_src[:t8_idx]) if l.strip() == "_enf_mark"), None)
    if mark_idx is None:
        sys.exit("FAIL AC4 S1 tests/enforcement.sh missing pre-T8 _enf_mark call")
    mini_body = (
        enf_src[:mark_idx]
        + ["sleep 0.30"]
        + enf_src[mark_idx:t11_idx]
        + ['t T_SYNTH_FAIL 0 "synthetic fail check"']
        + ['t_skip T_SYNTH_SKIP "synthetic skip"']
        + enf_src[tail_idx:]
    )
    mini_enf.write_text("\n".join(mini_body) + "\n", encoding="utf-8")
    mini_enf.chmod(0o755)
    # Run mini_enforcement.sh INSIDE tests/loop.sh so C1 parent_run_id linking is exercised end-to-end!
    write_goal(repo, "tele", ["bash tests/mini_enforcement.sh"])
    _, ext_enf = run("bash", "tests/loop.sh", cwd=repo, ok=False, needle="FAIL  bash tests/mini_enforcement.sh")

    rep_enf, _ = run("bash", "tests/telemetry.sh", "--root", str(repo), "--kind", "enforcement", cwd=repo)
    enf_checks, enf_inc, enf_sum = parse_report(rep_enf)
    enf_by_id = {c["check_id"]: c for c in enf_checks}
    for tid, want in [("T8", (1, 0, 0)), ("T9", (1, 0, 0)), ("T10", (1, 0, 0)),
                      ("T_SYNTH_FAIL", (0, 1, 0)), ("T_SYNTH_SKIP", (0, 0, 1))]:
        if tid not in enf_by_id:
            sys.exit(f"FAIL AC4 missing enforcement telemetry row for {tid}: {rep_enf}")
        c = enf_by_id[tid]
        if (c["passed"], c["failed"], c["skipped"]) != want or c["mode"] != "enforcement":
            sys.exit(f"FAIL AC4 wrong enforcement stats for {tid}: {c}")
    if "enforcement:setup" not in enf_by_id or enf_by_id["enforcement:setup"]["median_ms"] < 200:
        sys.exit(f"FAIL AC4 C6 pre-T8 setup pause was not attributed to enforcement:setup: {enf_by_id}")
    if enf_inc or not enf_sum or enf_sum["complete"] != 1:
        sys.exit(f"FAIL AC4 enforcement run summary wrong: {enf_sum} inc={enf_inc}")

    all_after_enf = parse_tsv(tfile)
    enf_rows = [r for r in all_after_enf if r["kind"] == "enforcement"]
    loop_run_ids = {r["run_id"] for r in all_after_enf if r["kind"] == "loop" and r["mode"] == "run"}
    enf_run_row = next(r for r in enf_rows if r["mode"] == "run")
    if enf_run_row["parent_run_id"] not in loop_run_ids:
        sys.exit(f"FAIL AC4 C1 nested enforcement run did not link parent_run_id to loop run: {enf_run_row}")
    enf_sum_ms = sum(r["duration_ms"] for r in enf_rows if r["mode"] != "run")
    if abs(enf_run_row["duration_ms"] - enf_sum_ms) > 150:
        sys.exit(f"FAIL AC4 enforcement sum={enf_sum_ms}ms disagrees with total={enf_run_row['duration_ms']}ms")

    # C8: Full normalized stdout+stderr parity under (a) unwritable .cascade/ AND (b) missing telemetry.py!
    ro_repo = Path(tmp) / "ro-repo"
    shutil.copytree(repo, ro_repo)
    write_goal(ro_repo, "tele", ["true", "echo ok"])
    base_loop_out, _ = run("bash", "tests/loop.sh", cwd=ro_repo, needle="LOOP 2/2")
    base_enf_out, _ = run("bash", "tests/mini_enforcement.sh", cwd=ro_repo, ok=False, needle="FAIL  T_SYNTH_FAIL")

    ro_tfile = ro_repo / ".cascade/telemetry.tsv"
    ro_lfile = ro_repo / ".cascade/telemetry.lock"
    ro_tfile.chmod(0o444)
    if ro_lfile.exists():
        ro_lfile.chmod(0o444)
    (ro_repo / ".cascade").chmod(0o555)
    try:
        ro_loop_out, _ = run("bash", "tests/loop.sh", cwd=ro_repo, needle="LOOP 2/2")
        ro_enf_out, _ = run("bash", "tests/mini_enforcement.sh", cwd=ro_repo, ok=False, needle="FAIL  T_SYNTH_FAIL")
        if norm_out(base_loop_out) != norm_out(ro_loop_out):
            sys.exit(f"FAIL AC4 C8 unwritable .cascade/ changed loop.sh output:\n{base_loop_out}\n---\n{ro_loop_out}")
        if norm_out(base_enf_out) != norm_out(ro_enf_out):
            sys.exit(f"FAIL AC4 C8 unwritable .cascade/ changed enforcement.sh output:\n{base_enf_out}\n---\n{ro_enf_out}")
    finally:
        (ro_repo / ".cascade").chmod(0o755)
        ro_tfile.chmod(0o644)
        if ro_lfile.exists():
            ro_lfile.chmod(0o644)

    # Missing tests/lib/telemetry.py must also leave full stdout+stderr & exit codes identical!
    (ro_repo / "tests/lib/telemetry.py").unlink()
    miss_loop_out, _ = run("bash", "tests/loop.sh", cwd=ro_repo, needle="LOOP 2/2")
    miss_enf_out, _ = run("bash", "tests/mini_enforcement.sh", cwd=ro_repo, ok=False, needle="FAIL  T_SYNTH_FAIL")
    if norm_out(base_loop_out) != norm_out(miss_loop_out):
        sys.exit(f"FAIL AC4 C8 missing telemetry.py changed loop.sh output:\n{base_loop_out}\n---\n{miss_loop_out}")
    if norm_out(base_enf_out) != norm_out(miss_enf_out):
        sys.exit(f"FAIL AC4 C8 missing telemetry.py changed enforcement.sh output:\n{base_enf_out}\n---\n{miss_enf_out}")
    print("PASS  AC4  nested enforcement telemetry (parent_run_id/setup/t_skip) & full fail-open parity verified")

    # =========================================================================
    # AC5: Whole-run 5000-line cap (C10), concurrent writers (C5), filters, empty, malformed
    # =========================================================================
    cap_repo = Path(tmp) / "cap-repo"
    (cap_repo / ".cascade").mkdir(parents=True)
    # Seed 2520 complete 2-row runs (= 5040 rows) so whole-run trim drops oldest whole runs cleanly
    seed_lines = []
    for i in range(2520):
        rid = f"run-{i:04d}"
        seed_lines.append(f"{1000+i}\t{rid}\tloop\t{'a'*40}\tfp\ts\tloop:run\tpass\t10\trun\t-")
        seed_lines.append(f"{1000+i}\t{rid}\tloop\t{'a'*40}\tfp\ts\tchk-{i}\tpass\t10\talone\t-")
    cap_file = cap_repo / ".cascade/telemetry.tsv"
    cap_file.write_text("\n".join(seed_lines) + "\n", encoding="utf-8")
    run(sys.executable, "-B", str(installed / "tests/lib/telemetry.py"),
        "start", str(cap_repo), "run-newest", "loop", "b" * 40, "fp", "s", "-", cwd=cap_repo)
    run(sys.executable, "-B", str(installed / "tests/lib/telemetry.py"),
        "record", str(cap_repo), "run-newest", "loop", "b" * 40, "fp", "s", "chk-newest", "pass", "999", "alone", "-", cwd=cap_repo)
    run(sys.executable, "-B", str(installed / "tests/lib/telemetry.py"),
        "finish", str(cap_repo), "run-newest", "loop", "b" * 40, "fp", "s", "pass", "1005", "-", cwd=cap_repo)
    kept = cap_file.read_text(encoding="utf-8").splitlines()
    if len(kept) > 5000:
        sys.exit(f"FAIL AC5 telemetry.tsv exceeded 5000-line bound: {len(kept)}")
    if any(l.startswith("1000\t") for l in kept) or not any("run-newest" in l for l in kept):
        sys.exit("FAIL AC5 whole-run trim did not drop oldest run while retaining newest")
    # Every surviving run must still have its run row intact (no half-trimmed runs, C10!)
    kept_rows = parse_tsv(cap_file)
    kept_rids = {r["run_id"] for r in kept_rows}
    kept_run_rids = {r["run_id"] for r in kept_rows if r["mode"] == "run"}
    if kept_rids != kept_run_rids:
        sys.exit(f"FAIL AC5 C10 trimming orphaned check rows from their run row: {len(kept_rids - kept_run_rids)} orphans")

    # Add one malformed line and one externally orphaned check row -> report ignores malformed, includes orphan median, counts SUMMARY by run rows
    cap_file.write_text(
        cap_file.read_text(encoding="utf-8")
        + "corrupt\tline\n"
        + f"999999\torphan-run\tloop\t{'c'*40}\tfp\ts\tchk-orphan\tpass\t500\talone\t-\n",
        encoding="utf-8",
    )
    rep_cap, _ = run("bash", str(installed / "tests/telemetry.sh"), "--root", str(cap_repo), "--mode", "alone", cwd=cap_repo)
    c_cap, inc_cap, sum_cap = parse_report(rep_cap)
    if not c_cap or c_cap[0]["check_id"] != "chk-newest" or not any(c["check_id"] == "chk-orphan" for c in c_cap):
        sys.exit(f"FAIL AC5 newest/orphan check missing from report: {rep_cap[:400]}")
    if inc_cap or not sum_cap or sum_cap["runs"] != len(kept_run_rids) or sum_cap["incomplete"] != 0:
        sys.exit(f"FAIL AC5 C10 SUMMARY miscounted runs/orphans: sum={sum_cap} expected={len(kept_run_rids)}")

    # C5: Concurrent writers (2 parallel processes writing 30 rows each -> 0 lost, 0 corrupted)
    conc_repo = Path(tmp) / "conc-repo"
    (conc_repo / ".cascade").mkdir(parents=True)
    worker = (
        "import subprocess, sys\n"
        "tel, root, tag = sys.argv[1:4]\n"
        "for i in range(30):\n"
        "    subprocess.check_call([sys.executable, '-B', tel, 'record', root, f'r-{tag}', 'loop', 'a'*40, 'fp', 's', f'c-{tag}-{i}', 'pass', '5', 'alone', '-'])\n"
    )
    p1 = subprocess.Popen([sys.executable, "-B", "-c", worker, str(installed / "tests/lib/telemetry.py"), str(conc_repo), "w1"])
    p2 = subprocess.Popen([sys.executable, "-B", "-c", worker, str(installed / "tests/lib/telemetry.py"), str(conc_repo), "w2"])
    if p1.wait(timeout=30) != 0 or p2.wait(timeout=30) != 0:
        sys.exit("FAIL AC5 C5 concurrent writer process failed")
    conc_rows = parse_tsv(conc_repo / ".cascade/telemetry.tsv")
    if len(conc_rows) != 60 or len({r["check_id"] for r in conc_rows}) != 60:
        sys.exit(f"FAIL AC5 C5 concurrent writers lost or corrupted rows: got {len(conc_rows)} rows")

    empty_dir = Path(tmp) / "empty-dir"
    empty_dir.mkdir()
    run("bash", str(installed / "tests/telemetry.sh"), "--root", str(empty_dir), cwd=empty_dir, needle="TELEMETRY empty")
    print("PASS  AC5  whole-run 5000-line cap, concurrent writers, filters, empty, malformed resilience verified")

    # =========================================================================
    # AC6: Root .gitignore, forward-compatible non-coupling (C3), USAGE.md
    # =========================================================================
    root_gi = (source / ".gitignore").read_text(encoding="utf-8")
    for pat in (".cascade/telemetry.tsv", ".cascade/telemetry.lock"):
        if pat not in root_gi.splitlines():
            sys.exit(f"FAIL AC6 C2 root .gitignore missing {pat!r}")
    for gate in ("tests/lib/affected.py", ".claude/hooks/seam.py", ".githooks/pre-commit",
                 ".claude/hooks/stop_guard.py", "tests/lib/autopilot.py"):
        txt = (source / gate).read_text(encoding="utf-8")
        if "telemetry.tsv" in txt or "telemetry.py" in txt:
            sys.exit(f"FAIL AC6 gate {gate} must never read telemetry (Rule #7)")
    usage = (source / "USAGE.md").read_text(encoding="utf-8")
    for term in ("tests/telemetry.sh", ".cascade/telemetry.tsv"):
        if term not in usage:
            sys.exit(f"FAIL AC6 USAGE.md missing {term!r}")
    print("PASS  AC6  install.sh ships telemetry, root .gitignore updated, gates decoupled, USAGE.md documented")
PY
