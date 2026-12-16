#!/usr/bin/env bash
# Frozen acceptance oracle for t127-suite-cost-line: one advisory line shows what the regression suite and the audit
# cost before CI reaches its limit. Written at GENERATE; EXECUTE builds against it and does not edit it.
#   AC1  tests/lib/suite_cost.py <root> on fixtures: `SUITE COST  REGRESS <n> lines, ~<m> min serial, ~<s> min per
#        shard (<N> shards); AUDIT <r> rows, <d> distinct test commands`; minutes from regress-durations.tsv, 60 s
#        for an unlisted line, shards split as tests/regress.sh --shard splits them; `over <workflow>/<job> limit
#        (<L> min): retire or merge lines (human)` only when the job's estimate (per shard when it passes --shard,
#        else serial) is more than its timeout-minutes; a comment or a `--join` step is not a regress job; a wrong
#        command line: usage, exit 64
#   AC2  tests/doctor.sh prints the line once, before `DOCTOR k/n`; without the helper, or with one that fails, the
#        output is the same except that line (the same `DOCTOR k/n`, the same exit code)
#   AC3  tests/barbar.sh merge prints the line before its verdict; without the helper, or with one that fails, the
#        verdict and exit code are the same
#   AC4  this tree: the line counts the suite's lines and the CI job's shards
#   AC5  docs and release 3.5.21
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_FAST CASCADE_ENFORCEMENT_NESTED
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t127-XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
FAILS=0
ac() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1"; else FAILS=$((FAILS + 1)); echo "FAIL  $1"; fi; }
H="$ROOT/tests/lib/suite_cost.py"

# fx <dir> <timeout-minutes> <shard suffix, '' for none> [nodur|dur] [first line's seconds, 300]: 3 REGRESS lines
# (300 s, 120 s, unlisted), seven audit rows (D1 a declared law, D2 a retired one; a row with two cells after its ID is
# not one), a regress job, a nightly regress job
# with no timeout-minutes, and decoys that do not run the suite: a --join step, a comment, a top-level env value.
fx() {
  local d="$1"
  mkdir -p "$d/docs/cascade" "$d/.github/workflows"
  printf '# Regression suite\n\nREGRESS: bash tests/ac/fa.sh\n\nREGRESS: bash tests/ac/fb.sh\nREGRESS: bash tests/ac/fc.sh\n' \
    > "$d/docs/cascade/regress.md"
  local big="${5:-300}"
  [[ "${4:-}" == nodur ]] || printf '# seconds per line\n%s\tbash tests/ac/fa.sh\n120\tbash tests/ac/fb.sh\n' "$big" \
    > "$d/docs/cascade/regress-durations.tsv"
  cat > "$d/.github/workflows/control-line.yml" <<YML
name: control-line
on: [pull_request]
jobs:
  eval:
    runs-on: ubuntu-latest
    timeout-minutes: 1   # a comment is not a step: bash tests/regress.sh --shard 1/9
    steps:
      - run: bash tests/barbar.sh
  regress:
    runs-on: ubuntu-latest
    timeout-minutes: $2
    steps:
      - run: bash tests/regress.sh --gate --ci$3
  regress-join:
    runs-on: ubuntu-latest
    timeout-minutes: 1
    steps:
      - run: bash tests/regress.sh --gate --ci --join .cascade/regress-receipts
env:
  NOT_A_STEP: bash tests/regress.sh --shard 1/9
YML
  # a job with no timeout-minutes has GitHub's limit, 360 min; a comment line right after `jobs:`
  printf 'name: nightly\non: [schedule]\njobs:\n  # nightly\n  regress:\n    runs-on: ubuntu-latest\n    steps:\n      - run: bash tests/regress.sh\n' > "$d/.github/workflows/nightly.yaml"
  cat > "$d/docs/cascade/10-audit.md" <<'MD'
# Stage 10 audit

| ID | claim | evidence | status |
|---|---|---|---|
| FR-1 | a | path: x test: bash tests/a.sh | IMPLEMENTED |
| FR-2 | b | path: x test: bash tests/a.sh && bash tests/b.sh | IMPLEMENTED |
| FR-3 | c | path: x test: bash tests/c.sh | MISSING |
| FR-4 | d | path: x test: cd sub && bash run.sh | IMPLEMENTED |
| D1 | law | path: x test: bash tests/d.sh | IMPLEMENTED |
| D9 | not a declared law | path: x test: bash tests/e.sh | IMPLEMENTED |
| D2 | a retired law | path: x test: bash tests/r.sh | IMPLEMENTED |
| FR-9 | two cells after the ID | are not a row |
MD
  printf '# Envelope\n\n### D1 — a declared law: its row is scored, not run\ncheck:  bash tests/d.sh\nbreak:  false\n\n%s\n%s\n%s\n%s\n' \
    '### D2 — a retired law: its row is not run' 'check:  bash tests/r.sh' 'break:  false' 'retired: 2026-01-01 — removed — a fixture' \
    > "$d/docs/cascade/envelope.md"
}
cost() { OUT="$(python3 -B "$H" "$1" 2>&1)"; RC=$?; }
has() { grep -qF -- "$1" <<<"$OUT"; }

# ---------- AC1 ----------
ok=1
SH=' --shard ${{ matrix.shard }}/2'
fx "$TMP/a" 60 "$SH"; cost "$TMP/a"
[[ "$RC" -eq 0 && "$(grep -c . <<<"$OUT")" -eq 1 ]] && grep -q '^SUITE COST  REGRESS ' <<<"$OUT" \
  || { ok=0; echo "      want one line 'SUITE COST  REGRESS …' and exit 0: rc $RC [$OUT]"; }
for want in "REGRESS 3 lines" "~8.0 min serial" "~5.0 min per shard (2 shards)" "AUDIT 7 rows, 4 distinct test commands"; do
  has "$want" || { ok=0; echo "      3 lines of 300 s, 120 s and unlisted (60 s), 2 shards, 7 audit rows (declared D1 and retired D2 not run): no '$want' in [$OUT]"; }
done
has "over" && { ok=0; echo "      5.0 min per shard is under 60 min, and the decoy jobs do not run the suite, but: [$OUT]"; }
fx "$TMP/b" 60 "$SH" nodur; cost "$TMP/b"
has "~3.0 min serial" && has "~2.0 min per shard (2 shards)" \
  || { ok=0; echo "      no durations file: every line counts 60 s (~3.0 serial, ~2.0 per shard): [$OUT]"; }
fx "$TMP/c" 4 "$SH"; cost "$TMP/c"
has "over control-line/regress limit (4 min): retire or merge lines (human)" && [[ "$(grep -o 'over ' <<<"$OUT" | wc -l | tr -d ' ')" -eq 1 ]] \
  || { ok=0; echo "      ~5.0 min per shard over a 4-minute job: want exactly one 'over control-line/regress limit (4 min): retire or merge lines (human)': [$OUT]"; }
fx "$TMP/d" 5 "$SH"; cost "$TMP/d"
has "over" && { ok=0; echo "      ~5.0 min per shard is not more than a 5-minute limit: [$OUT]"; }
fx "$TMP/e" 7 ""; cost "$TMP/e"
has "(1 shard)" && has "over control-line/regress limit (7 min)" \
  || { ok=0; echo "      no --shard: the job runs the ~8.0 min serial suite, over its 7-minute limit: [$OUT]"; }
fx "$TMP/f" 8 ""; cost "$TMP/f"
has "over" && { ok=0; echo "      ~8.0 min serial is not more than an 8-minute limit: [$OUT]"; }
fx "$TMP/h" 60 "$SH" dur 30000; cost "$TMP/h"
has "~503.0 min serial" && has "~500.0 min per shard (2 shards)" && has "over control-line/regress limit (60 min)" \
  && has "over nightly/regress limit (360 min)" \
  || { ok=0; echo "      a 30000 s line: ~503.0 serial, ~500.0 per shard, over both the 60-minute sharded job and the nightly job (no timeout-minutes: 360): [$OUT]"; }
# each job by its own estimate: a 2-shard job and a 4-shard job (2 min each) on 120 s, 120 s and 60 s; then a
# 2-shard job (60 min) and an unsharded nightly job (7 min) on the 8-minute suite
nightly() { printf 'name: nightly\non: [schedule]\njobs:\n  regress:\n    runs-on: ubuntu-latest\n    timeout-minutes: %s\n'\
'    steps:\n      - run: bash tests/regress.sh%s\n' "$2" "$3" > "$1/.github/workflows/nightly.yaml"; }
fx "$TMP/i" 2 "$SH" dur 120; nightly "$TMP/i" 2 " --shard 1/4"; cost "$TMP/i"
has "~5.0 min serial" && has "~2.0 min per shard (4 shards)" && has "over control-line/regress limit (2 min)" && ! has "over nightly" \
  || { ok=0; echo "      2 shards need ~3.0 min (over 2), 4 shards ~2.0 (not over 2): want over control-line/regress only: [$OUT]"; }
fx "$TMP/j" 60 "$SH"; nightly "$TMP/j" 7 ""; cost "$TMP/j"
has "over nightly/regress limit (7 min)" && ! has "over control-line" \
  || { ok=0; echo "      the unsharded nightly job runs ~8.0 min serial (over 7), the 2-shard job ~5.0 (not over 60): [$OUT]"; }
mkdir -p "$TMP/g"; cost "$TMP/g"
[[ "$RC" -eq 0 ]] && has "REGRESS 0 lines, ~0.0 min serial, ~0.0 min per shard (1 shard); AUDIT 0 rows, 0 distinct test commands" \
  || { ok=0; echo "      an empty root: rc $RC [$OUT]"; }
for args in "" "$TMP/none" "$TMP/a extra"; do
  o="$(python3 -B "$H" $args 2>&1)"; r=$?
  [[ "$r" -eq 64 ]] && grep -q 'usage:' <<<"$o" && ! grep -q 'SUITE COST' <<<"$o" \
    || { ok=0; echo "      suite_cost.py ${args:-(no root)}: rc $r [$o]; want usage and exit 64"; }
done
ac "AC1 tests/lib/suite_cost.py: counts, minutes (60 s unlisted), shards as regress.sh splits them, 'over … limit' only over the job's timeout-minutes, decoy jobs ignored, usage on a wrong command line" "$ok"

# a copy of this tree (tracked and untracked, not ignored) — the build under test, before it is committed
python3 -B - "$ROOT" "$TMP/copy" <<'PY'
import os, shutil, subprocess, sys
root, dst = sys.argv[1], sys.argv[2]
out = subprocess.run(["git", "-C", root, "ls-files", "-co", "--exclude-standard", "-z"], capture_output=True).stdout
for raw in out.split(b"\0"):
    rel = raw.decode("utf-8", "surrogateescape")
    src = os.path.join(root, rel)
    if not rel or not (os.path.isfile(src) or os.path.islink(src)):
        continue
    d = os.path.join(dst, rel)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    shutil.copy2(src, d, follow_symlinks=False)
PY

# ---------- AC2: tests/doctor.sh ----------
ok=1
C="$TMP/copy"
d1="$(cd "$C" && DOCTOR_FAST=1 bash tests/doctor.sh 2>&1)"; r1=$?
want="$(python3 -B "$C/tests/lib/suite_cost.py" "$C" 2>&1)"
[[ "$(grep -c '^SUITE COST  REGRESS ' <<<"$d1")" -eq 1 ]] && grep -qxF -- "$want" <<<"$d1" \
  || { ok=0; echo "      doctor does not print the helper's line once: want [$want]; got [$(grep 'SUITE COST' <<<"$d1")]"; }
a="$(grep -n '^SUITE COST' <<<"$d1" | head -1 | cut -d: -f1)"; b="$(grep -n '^DOCTOR [0-9]' <<<"$d1" | tail -1 | cut -d: -f1)"
[[ -n "$a" && -n "$b" && "$a" -lt "$b" ]] || { ok=0; echo "      the SUITE COST line is not before 'DOCTOR k/n' (lines $a, $b)"; }
mv "$C/tests/lib/suite_cost.py" "$TMP/suite_cost.py.away"
d2="$(cd "$C" && DOCTOR_FAST=1 bash tests/doctor.sh 2>&1)"; r2=$?
mv "$TMP/suite_cost.py.away" "$C/tests/lib/suite_cost.py"
[[ "$r1" -eq "$r2" ]] && [[ "$(grep -v '^SUITE COST' <<<"$d1")" == "$d2" ]] \
  || { ok=0; echo "      doctor with and without the helper differs beyond the SUITE COST line: rc $r1 vs $r2; $(grep '^DOCTOR [0-9]' <<<"$d1") vs $(grep '^DOCTOR [0-9]' <<<"$d2")"; }
grep -q 'SUITE COST' <<<"$d2" && { ok=0; echo "      doctor printed a SUITE COST line with no helper"; }
mv "$C/tests/lib/suite_cost.py" "$TMP/suite_cost.py.away"; printf 'import sys\nsys.stderr.write("boom-t127\\n")\nsys.exit(3)\n' > "$C/tests/lib/suite_cost.py"
d3="$(cd "$C" && DOCTOR_FAST=1 bash tests/doctor.sh 2>&1)"; r3=$?
mv "$TMP/suite_cost.py.away" "$C/tests/lib/suite_cost.py"
[[ "$r3" -eq "$r1" && "$d3" == "$d2" ]] || { ok=0; echo "      a helper that fails (stderr, exit 3) changed doctor: rc $r3 vs $r1 [$(grep -E 'boom|suite_cost' <<<"$d3")]"; }
ac "AC2 tests/doctor.sh prints the SUITE COST line once, before DOCTOR k/n; without the helper, or with one that fails, everything else (DOCTOR k/n, exit code) is the same" "$ok"

# ---------- AC3: tests/barbar.sh merge ----------
ok=1
M="$TMP/m"; fx "$M" 4 "$SH"; mkdir -p "$M/tests"
cp "$C/tests/barbar.sh" "$M/tests/"; cp -R "$C/tests/lib" "$M/tests/lib"
o1="$(bash "$M/tests/barbar.sh" merge 2>&1)"; r1=$?
want="$(python3 -B "$M/tests/lib/suite_cost.py" "$M" 2>&1)"
v1="$(grep '^BARBAR merge ' <<<"$o1" | tail -1)"
a="$(grep -nxF -- "$want" <<<"$o1" | head -1 | cut -d: -f1)"; b="$(grep -n '^BARBAR merge ' <<<"$o1" | tail -1 | cut -d: -f1)"
[[ "$(grep -c '^SUITE COST  REGRESS ' <<<"$o1")" -eq 1 && -n "$a" && -n "$b" && "$a" -lt "$b" ]] \
  || { ok=0; echo "      merge does not print the helper's line once before its verdict (lines '$a', '$b'): [$(grep -E 'SUITE COST|BARBAR merge' <<<"$o1")]"; }
grep -q 'over control-line/regress limit (4 min)' <<<"$o1" || { ok=0; echo "      the merge line lacks the fixture's 'over … limit' text"; }
rm "$M/tests/lib/suite_cost.py"
o2="$(bash "$M/tests/barbar.sh" merge 2>&1)"; r2=$?
v2="$(grep '^BARBAR merge ' <<<"$o2" | tail -1)"
[[ -n "$v1" && "$v1" == "$v2" && "$r1" -eq "$r2" && "$r1" -ne 0 ]] \
  || { ok=0; echo "      the merge verdict changed with the line: [$v1] rc $r1 vs [$v2] rc $r2"; }
grep -q 'SUITE COST' <<<"$o2" && { ok=0; echo "      merge printed a SUITE COST line with no helper"; }
printf 'import sys\nsys.stderr.write("boom-t127\\n")\nsys.exit(3)\n' > "$M/tests/lib/suite_cost.py"
o3="$(bash "$M/tests/barbar.sh" merge 2>&1)"; r3=$?
v3="$(grep '^BARBAR merge ' <<<"$o3" | tail -1)"
[[ "$v3" == "$v1" && "$r3" -eq "$r1" ]] || { ok=0; echo "      a helper that fails (exit 3) changed the merge verdict: [$v3] rc $r3 vs [$v1] rc $r1"; }
grep -qE 'suite_cost|boom-t127' <<<"$o2"$'\n'"$o3" \
  && { ok=0; echo "      merge showed the helper's error text (no helper, or a helper that fails): [$(grep -E 'suite_cost|boom-t127' <<<"$o2"$'\n'"$o3")]"; }
ac "AC3 tests/barbar.sh merge prints the SUITE COST line before its verdict; the verdict and exit code are the same without it or with a helper that fails" "$ok"

# ---------- AC4: this tree ----------
ok=1
o="$(python3 -B "$ROOT/tests/lib/suite_cost.py" "$ROOT" 2>&1)"; r=$?
n="$(python3 -B "$ROOT/tests/lib/regress_lines.py" suite "$ROOT" local 2>/dev/null | grep -c '^L')"
s="$(grep -ohE 'regress\.sh[^#]*--shard[^/]*/[0-9]+' "$ROOT"/.github/workflows/*.yml | grep -oE '[0-9]+$' | sort -n | tail -1)"
[[ "$r" -eq 0 ]] && grep -qF "REGRESS $n lines," <<<"$o" && grep -qF "per shard (${s:-1} shard" <<<"$o" && grep -qE 'AUDIT [1-9][0-9]* rows' <<<"$o" \
  || { ok=0; echo "      on this tree: rc $r [$o]; want REGRESS $n lines, ${s:-1} shards, and the audit rows"; }
ac "AC4 on this tree the line counts the suite's lines, the CI job's shards and the audit rows" "$ok"

# ---------- AC5: docs and release 3.5.21 ----------
python3 -B - "$ROOT" > "$TMP/o5" 2>&1 <<'PY'
import json, re, sys
root = sys.argv[1]; bad = []
usage = open(f"{root}/USAGE.md", encoding="utf-8").read()
para = next((l for l in usage.splitlines() if l.startswith("Run `/doctor`")), "")
for needle in ("SUITE COST", "advisory", "regress-durations.tsv", "60 s", "over <workflow>/<job> limit", "timeout-minutes",
               "tests/barbar.sh merge", "retire or merge"):
    if needle not in para: bad.append(f"USAGE.md's /doctor paragraph does not name {needle!r}")
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
try:
    if tuple(int(x) for x in v.split(".")) < (3, 5, 21): bad.append(f"VERSION {v} is older than 3.5.21")
except ValueError: bad.append(f"VERSION {v!r} is not a version")
if json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] != v: bad.append("claude plugin.json version")
if json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] != v: bad.append("codex plugin.json version")
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
if [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] != [v]: bad.append("marketplace.json version")
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.21 .*?(?=^## |\Z)", log, re.M | re.S)
if not m: bad.append("CHANGELOG.md has no ## 3.5.21 section")
else:
    for needle in ("SUITE COST", "tests/doctor.sh", "tests/barbar.sh merge", "regress-durations.tsv", "timeout-minutes"):
        if needle not in m.group(0): bad.append(f"the 3.5.21 entry does not name {needle!r}")
readme = open(f"{root}/README.md", encoding="utf-8").read()
if f"Current release: **{v}**" not in readme: bad.append("README.md does not name the current release")
if "t127 in 3.5.21" not in readme: bad.append("README.md release list lacks t127 in 3.5.21")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o5"
ac "AC5 USAGE.md documents the advisory SUITE COST line; release 3.5.21: VERSION, the three manifests, CHANGELOG and README agree" $(( rc == 0 ))

echo
if [[ "$FAILS" -eq 0 ]]; then echo "T127 AC all PASS"; else echo "T127 AC FAILED ($FAILS)"; fi
exit $(( FAILS > 0 ))
