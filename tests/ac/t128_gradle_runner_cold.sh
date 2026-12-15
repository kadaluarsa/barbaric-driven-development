#!/usr/bin/env bash
# Frozen acceptance oracle for t128-gradle-runner-cold: a gradle-runner job that starts on a fresh runner keeps its
# Gradle downloads in a per-job cache, retries a download fault before any check runs, and when a stress script
# fails it shows Gradle's output of the last build, wherever that build ran (also inside tests/dsharp_strength.sh).
# Written at GENERATE; EXECUTE builds against it and does not edit it. No real Gradle and no network: a fake Gradle
# (8.5 and 9.1.0) makes a fake wrapper whose bddWarm build fails $T128_FAILS times per fixture, then passes, and whose
# other builds always fail.
#   AC1  tests/stress/common.sh: stress_warm (4 attempts, waits 30/90/180 s, the last 'Could not' line, WARM FAIL,
#        skip after a WARM FAIL), stress_glog_init (GRADLE LOG on a non-zero exit only), stress_log_gradlew (a copy
#        of each gradlew run's stdout and stderr to $STRESS_GLOG, streams and exit status unchanged)
#   AC2  each of the 5 gradle-runner scripts warms each fixture through stress_warm before any other build of it;
#        when the warm-up fails it records a FAIL and runs no check build
#   AC3  each of the 5 scripts, when it fails, prints one GRADLE LOG block that holds the output of its last build
#   AC4  pack-self-check.yml: gradle-runner restores and saves the Gradle caches per matrix job (actions/cache@v4)
#        before its one run step, which stays T121's pinned block
#   AC5  release 3.5.19
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_FAST CASCADE_ENFORCEMENT_NESTED \
  STRESS_WARM_WAIT STRESS_GLOG STRESS_WARM_DEAD T128_CALLS T128_STATE T128_FAILS
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t128-XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
export GIT_AUTHOR_NAME=t128 GIT_AUTHOR_EMAIL=t128@example.invalid GIT_COMMITTER_NAME=t128 GIT_COMMITTER_EMAIL=t128@example.invalid
FAILS=0
ac() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1"; else FAILS=$((FAILS + 1)); echo "FAIL  $1"; fi; }
C="$ROOT/tests/stress/common.sh"
MARK="Could not GET 'https://repo.maven.apache.org/maven2/org/junit/junit-bom/5.10.2/junit-bom-5.10.2.pom'. Received status code 429 from server: Too Many Requests"
export T128_MARK="$MARK"

# ---------- the fake Gradle ----------
# The fake wrapper logs "<dir>|<args>" to $T128_CALLS. --version works. A bddWarm build fails the first $T128_FAILS
# times in each directory (counted in $T128_STATE, outside the fixture), then passes. Every other build fails. A
# failure prints Gradle's real shape on stderr: the generic 'Could not resolve all files' first, the cause ($T128_MARK)
# last. Other builds also print 'T128-BUILD-FAILED <args>'.
F="$TMP/fake"; mkdir -p "$F/gradle-8.5/bin" "$F/gradle-9.1.0/bin" "$TMP/state"
cat > "$F/gradlew.tpl" <<'GW'
#!/bin/sh
echo "$PWD|$*" >> "${T128_CALLS:-/dev/null}"
for a in "$@"; do
  case "$a" in
    --version) printf '\n------------------------------------------------------------\nGradle %s\n' "@V@"; exit 0 ;;
  esac
done
prev=""
for a in "$@"; do
  case "$prev" in --init-script) cp "$a" "$T128_STATE/init.copy" 2>/dev/null ;; esac
  case "$a" in --init-script=*) cp "${a#--init-script=}" "$T128_STATE/init.copy" 2>/dev/null ;; esac
  prev="$a"
done
fail() {
  { echo; echo "FAILURE: Build failed with an exception."; echo; echo "* What went wrong:"
    echo "Execution failed for task ':core:$1'."
    echo "> Could not resolve all files for configuration ':core:testCompileClasspath'."
    echo "   > Could not resolve org.junit.jupiter:junit-jupiter:5.10.2."
    echo "      > $T128_MARK"; } >&2
  echo "BUILD FAILED in 1s"; exit 1
}
for a in "$@"; do
  if [ "$a" = bddWarm ]; then
    k="$(printf '%s' "$PWD" | cksum | cut -d' ' -f1)"; n="$(cat "$T128_STATE/$k" 2>/dev/null || echo 0)"; n=$((n + 1))
    echo "$n" > "$T128_STATE/$k"
    [ "$n" -le "${T128_FAILS:-2}" ] && fail bddWarm
    echo "BUILD SUCCESSFUL in 1s"; exit 0
  fi
done
echo "T128-BUILD-FAILED $*" >&2
fail test
GW
# The fake gradle-<v>: `wrapper` writes the fake wrapper of that version; every other call is that wrapper's (some
# scripts' gradlew runs the given Gradle directly).
cat > "$F/gradle.tpl" <<'GR'
#!/bin/sh
for a in "$@"; do
  if [ "$a" = wrapper ]; then
    echo "$PWD|$*" >> "${T128_CALLS:-/dev/null}"
    cp "@GWF@" gradlew; chmod +x gradlew; mkdir -p gradle/wrapper
    printf 'distributionUrl=https\\://services.gradle.org/distributions/gradle-@V@-bin.zip\n' > gradle/wrapper/gradle-wrapper.properties
    exit 0
  fi
done
exec "@GWF@" "$@"
GR
for v in 8.5 9.1.0; do
  sed "s/@V@/$v/g" "$F/gradlew.tpl" > "$F/gradle-$v/bin/gradlew-fake"; chmod +x "$F/gradle-$v/bin/gradlew-fake"
  sed -e "s/@V@/$v/g" -e "s|@GWF@|$F/gradle-$v/bin/gradlew-fake|g" "$F/gradle.tpl" > "$F/gradle-$v/bin/gradle"
  chmod +x "$F/gradle-$v/bin/gradle"
done
G85="$F/gradle-8.5/bin/gradle"; G91="$F/gradle-9.1.0/bin/gradle"
# A sleep on PATH that records how long it was asked to wait, and does not wait.
mkdir -p "$TMP/sleepbin"; printf '#!/bin/sh\necho "$*" >> "%s/slept"\n' "$TMP" > "$TMP/sleepbin/sleep"; chmod +x "$TMP/sleepbin/sleep"

# ---------- AC1: tests/stress/common.sh ----------
ok=1
wfix() { mkdir -p "$1"; sed "s/@V@/9.1.0/" "$F/gradlew.tpl" > "$1/gradlew"; chmod +x "$1/gradlew"; }
warm() {  # warm <script text after sourcing common.sh> [env words…]: run it under set -u in $TMP
  local body="$1"; shift
  OUT="$(cd "$TMP" && env "$@" bash -uc "source \"\$1\"; $body" _ "$C" 2>&1)"; RC=$?
}
lines() { tr '\n' ' ' < "$1" 2>/dev/null; }
if [[ ! -f "$C" ]]; then
  ok=0; echo "      tests/stress/common.sh is missing"
else
  # (a) two failures, then a pass
  rm -f "$TMP/state/"*; wfix "$TMP/w/fx"; : > "$TMP/calls1"; mkdir -p "$TMP/td1" "$TMP/td2"
  warm 'stress_warm "'"$TMP"'/w/fx"' STRESS_WARM_WAIT="0 0 0" T128_FAILS=2 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls1" STRESS_GLOG="$TMP/glog1" TMPDIR="$TMP/td1"
  [[ -z "$(ls -A "$TMP/td1")" ]] || { ok=0; echo "      stress_warm left files in TMPDIR after a pass: $(ls -A "$TMP/td1" | tr '\n' ' ')"; }
  want="$(printf 'WARM retry 1/4 fx: %s\nWARM retry 2/4 fx: %s' "$MARK" "$MARK")"
  [[ "$RC" -eq 0 && "$OUT" == "$want" ]] || { ok=0; echo "      two failed attempts, then a pass: rc $RC, output [$OUT]; want 0 and exactly two 'WARM retry k/4 fx: <the last Could not line, marks removed>' lines"; }
  [[ "$(grep -c 'bddWarm' "$TMP/calls1")" -eq 3 && "$(wc -l < "$TMP/calls1" | tr -d ' ')" -eq 3 ]] \
    || { ok=0; echo "      stress_warm did not run '<dir>/gradlew … bddWarm' exactly 3 times: $(tr '\n' ';' < "$TMP/calls1")"; }
  grep -q -- '--init-script' "$TMP/calls1" || { ok=0; echo "      stress_warm did not pass --init-script"; }
  for w in bddWarm testCompileClasspath testRuntimeClasspath; do
    grep -q "$w" "$TMP/state/init.copy" 2>/dev/null || { ok=0; echo "      the init script does not name $w"; }
  done
  [[ "$(grep -cF "$MARK" "$TMP/glog1" 2>/dev/null)" -ge 2 ]] || { ok=0; echo "      the attempts' Gradle output is not in \$STRESS_GLOG"; }
  # (b) four failures: WARM FAIL and the last lines; then a second warm-up in the same script is skipped
  rm -f "$TMP/state/"*; wfix "$TMP/w/fx2"; wfix "$TMP/w/fx2b"; : > "$TMP/calls2"
  warm 'stress_warm "'"$TMP"'/w/fx2"; echo "rc1=$?"; stress_warm "'"$TMP"'/w/fx2b"; echo "rc2=$?"' \
    STRESS_WARM_WAIT="0 0 0" T128_FAILS=99 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls2" TMPDIR="$TMP/td2"
  [[ -z "$(ls -A "$TMP/td2")" ]] || { ok=0; echo "      stress_warm left files in TMPDIR after a WARM FAIL: $(ls -A "$TMP/td2" | tr '\n' ' ')"; }
  first="$(grep -n '^WARM FAIL fx2: 4 attempts$' <<<"$OUT" | head -1 | cut -d: -f1)"
  if [[ -z "$first" ]]; then ok=0; echo "      four failed attempts: no line 'WARM FAIL fx2: 4 attempts' in [$OUT]"
  else
    [[ "$(head -n "$((first - 1))" <<<"$OUT" | grep -c '^WARM retry [123]/4 fx2: ')" -eq 3 ]] || { ok=0; echo "      WARM FAIL is not after the three retry lines"; }
    after="$(tail -n +"$((first + 1))" <<<"$OUT" | sed '/^rc1=/,$d')"
    grep -qF "$MARK" <<<"$after" && grep -q 'BUILD FAILED' <<<"$after" || { ok=0; echo "      WARM FAIL is not followed by the last attempt's last lines (its error and BUILD FAILED)"; }
  fi
  grep -qx 'rc1=1' <<<"$OUT" || { ok=0; echo "      four failed attempts did not return 1"; }
  [[ "$(grep -c "/fx2|" "$TMP/calls2")" -eq 4 ]] || { ok=0; echo "      four failed attempts did not make exactly 4 calls"; }
  grep -qx 'WARM FAIL fx2b: skipped after an earlier WARM FAIL' <<<"$OUT" && grep -qx 'rc2=1' <<<"$OUT" \
    || { ok=0; echo "      after a WARM FAIL, the next stress_warm in the same script is not skipped with 'WARM FAIL fx2b: skipped after an earlier WARM FAIL' and status 1"; }
  grep -q "/fx2b|" "$TMP/calls2" && { ok=0; echo "      the skipped warm-up still ran gradlew"; }
  # (c) no 'Could not' line: the retry line names the last output line
  mkdir -p "$TMP/w/fx3"; printf '#!/bin/sh\necho "> Task :web:bddWarm FAILED"\necho "BUILD FAILED in 2s"\nexit 1\n' > "$TMP/w/fx3/gradlew"; chmod +x "$TMP/w/fx3/gradlew"
  warm 'stress_warm "'"$TMP"'/w/fx3"' STRESS_WARM_WAIT="0 0 0"
  [[ "$RC" -eq 1 && "$(head -1 <<<"$OUT")" == "WARM retry 1/4 fx3: BUILD FAILED in 2s" ]] \
    || { ok=0; echo "      with no 'Could not' line: first line [$(head -1 <<<"$OUT")], want 'WARM retry 1/4 fx3: BUILD FAILED in 2s'"; }
  # (d) default waits 30, 90, 180; (e) STRESS_WARM_WAIT
  rm -f "$TMP/state/"* "$TMP/slept"; wfix "$TMP/w/fx4"
  warm 'stress_warm "'"$TMP"'/w/fx4"' PATH="$TMP/sleepbin:$PATH" T128_FAILS=99 T128_STATE="$TMP/state"
  [[ "$(lines "$TMP/slept")" == "30 90 180 " ]] || { ok=0; echo "      default waits were [$(lines "$TMP/slept")], want '30 90 180 '"; }
  rm -f "$TMP/state/"* "$TMP/slept"; wfix "$TMP/w/fx5"
  warm 'stress_warm "'"$TMP"'/w/fx5"' PATH="$TMP/sleepbin:$PATH" STRESS_WARM_WAIT="5 7 9" T128_FAILS=99 T128_STATE="$TMP/state"
  [[ "$(lines "$TMP/slept")" == "5 7 9 " ]] || { ok=0; echo "      STRESS_WARM_WAIT='5 7 9' waited [$(lines "$TMP/slept")], want '5 7 9 '"; }
  # (f) a pass at once: nothing printed, one call, no wait
  rm -f "$TMP/state/"* "$TMP/slept"; wfix "$TMP/w/fx6"; : > "$TMP/calls6"
  warm 'stress_warm "'"$TMP"'/w/fx6"' PATH="$TMP/sleepbin:$PATH" T128_FAILS=0 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls6"
  [[ "$RC" -eq 0 && -z "$OUT" && "$(wc -l < "$TMP/calls6" | tr -d ' ')" -eq 1 && ! -s "$TMP/slept" ]] \
    || { ok=0; echo "      a first-attempt pass: rc $RC, output [$OUT]; want 0, no output, 1 call, no wait"; }
  # (g) stress_glog_init: GRADLE LOG on a non-zero exit only, status kept, TMP removed
  for code in 0 3; do
    mkdir -p "$TMP/g$code"
    OUT="$(cd "$TMP" && bash -uc 'TMP="$2"; source "$1"; stress_glog_init; echo "hello-log" >> "$STRESS_GLOG"; exit "$3"' _ "$C" "$TMP/g$code" "$code" 2>&1)"; RC=$?
    if [[ "$code" -eq 0 ]]; then
      [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      stress_glog_init, exit 0: rc $RC, output [$OUT]; want 0 and no output"; }
    else
      [[ "$RC" -eq 3 && "$OUT" == "$(printf 'GRADLE LOG (last 60 of 1 lines)\n  hello-log')" ]] \
        || { ok=0; echo "      stress_glog_init, exit 3: rc $RC, output [$OUT]; want 3, 'GRADLE LOG (last 60 of 1 lines)' and '  hello-log'"; }
    fi
    [[ -e "$TMP/g$code" ]] && { ok=0; echo "      stress_glog_init, exit $code: \$TMP was not removed"; }
  done
  # (h) stress_log_gradlew: the caller sees the same stdout, stderr and status; $STRESS_GLOG gets a copy of both
  mkdir -p "$TMP/w/fx7"; printf '#!/bin/sh\necho "out-line $*"\necho "err-line $*" >&2\nexit 5\n' > "$TMP/w/fx7/gradlew"; chmod +x "$TMP/w/fx7/gradlew"
  : > "$TMP/glog7"
  warm 'stress_log_gradlew "'"$TMP"'/w/fx7"' STRESS_GLOG="$TMP/glog7"
  [[ "$RC" -eq 0 ]] || { ok=0; echo "      stress_log_gradlew: rc $RC [$OUT]"; }
  ( cd "$TMP/w/fx7" && ./gradlew a b ) > "$TMP/o7" 2> "$TMP/e7"; RC=$?
  for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q 'err-line a b' "$TMP/glog7" && break; command sleep 0.2; done
  [[ "$RC" -eq 5 && "$(cat "$TMP/o7")" == "out-line a b" && "$(cat "$TMP/e7")" == "err-line a b" ]] \
    || { ok=0; echo "      a wrapped gradlew: rc $RC, stdout [$(cat "$TMP/o7")], stderr [$(cat "$TMP/e7")]; want 5, 'out-line a b', 'err-line a b'"; }
  grep -q 'out-line a b' "$TMP/glog7" && grep -q 'err-line a b' "$TMP/glog7" \
    || { ok=0; echo "      a wrapped gradlew's stdout and stderr are not both in \$STRESS_GLOG: [$(tr '\n' '|' < "$TMP/glog7")]"; }
fi
ac "AC1 tests/stress/common.sh: stress_warm runs <dir>/gradlew bddWarm up to 4 times (waits 30/90/180 s, STRESS_WARM_WAIT), names the last 'Could not' line, prints WARM FAIL with the last lines and skips later warm-ups; stress_glog_init prints GRADLE LOG only on a non-zero exit; stress_log_gradlew copies each gradlew run to \$STRESS_GLOG" "$ok"

# ---------- AC2 + AC3: the five scripts, on the fake Gradle ----------
ok2=1; ok3=1
SCRIPTS=(gradle_runner law_harness affected verdict_cache gradle_tuning)
run_script() {  # run_script <name> <fails> -> $OUT, $RC; calls in $TMP/calls-<name>-<fails>
  local s="$1" n="$2" args
  case "$s" in affected|verdict_cache) args=("$G91") ;; *) args=("$G85" "$G91") ;; esac
  rm -f "$TMP/state/"*; : > "$TMP/calls-$s-$n"
  OUT="$(cd "$ROOT" && env CONF_MS=1000 STRESS_WARM_WAIT="0 0 0" T128_FAILS="$n" T128_STATE="$TMP/state" T128_CALLS="$TMP/calls-$s-$n" \
    bash "tests/stress/$s.sh" "${args[@]}" 2>&1)"; RC=$?
}
for s in "${SCRIPTS[@]}"; do
  # (1) the warm-up fails twice per fixture, then passes; every check build fails
  run_script "$s" 2
  python3 -B - "$TMP/calls-$s-2" "$s" > "$TMP/a2-$s" <<'PY'
import sys
calls, name = sys.argv[1], sys.argv[2]
first, warms = {}, {}
for line in open(calls, encoding="utf-8", errors="replace"):
    d, _, args = line.rstrip("\n").partition("|")
    words = args.split()
    if "--version" in words or "wrapper" in words:
        continue
    first.setdefault(d, args)
    if "bddWarm" in words:
        warms[d] = warms.get(d, 0) + 1
bad = [d for d, a in first.items() if "bddWarm" not in a.split()]
if not first:
    print(f"      {name}: no build of any fixture ran")
for d in bad:
    print(f"      {name}: the first build in {d.rsplit('/', 1)[-1]} is not bddWarm: {first[d][:100]}")
for d in first:
    if warms.get(d, 0) != 3:
        print(f"      {name}: {d.rsplit('/', 1)[-1]} was warmed {warms.get(d, 0)} time(s), want 3 (2 fail, then a pass)")
sys.exit(1 if (bad or not first or any(warms.get(d, 0) != 3 for d in first)) else 0)
PY
  [[ $? -eq 0 ]] || { ok2=0; cat "$TMP/a2-$s"; }
  grep -q '^WARM retry 1/4 ' <<<"$OUT" || { ok2=0; echo "      $s: no 'WARM retry 1/4' line"; }
  grep -q '^WARM FAIL ' <<<"$OUT" && { ok2=0; echo "      $s: WARM FAIL though the third attempt passed"; }
  # AC3: it fails, and its GRADLE LOG block holds the output of the last build it ran (wherever that build ran)
  [[ "$RC" -ne 0 ]] || { ok3=0; echo "      $s: exit 0 on a Gradle whose every build fails"; }
  n="$(grep -c '^GRADLE LOG ' <<<"$OUT")"
  if [[ "$n" -ne 1 ]]; then ok3=0; echo "      $s: $n 'GRADLE LOG' header line(s), want 1"
  else
    blk="$(tail -n +"$(grep -n '^GRADLE LOG ' <<<"$OUT" | cut -d: -f1)" <<<"$OUT")"
    last="$(grep -vE '\|(.* )?(--version|wrapper|bddWarm)( |$)' "$TMP/calls-$s-2" | tail -1 | cut -d'|' -f2-)"
    if [[ -z "$last" ]]; then ok3=0; echo "      $s: no check build ran"
    else
      grep -qF "T128-BUILD-FAILED $last" <<<"$blk" || { ok3=0; echo "      $s: the GRADLE LOG block does not hold the output of the last build ($last)"; }
    fi
    grep -qF "$MARK" <<<"$blk" || { ok3=0; echo "      $s: the GRADLE LOG block does not hold Gradle's error line"; }
  fi
  # (2) the warm-up always fails: a FAIL is recorded and no check build runs
  run_script "$s" 99
  grep -q '^WARM FAIL ' <<<"$OUT" || { ok2=0; echo "      $s: a warm-up that always fails gives no WARM FAIL line"; }
  nw="$(grep -c 'bddWarm' "$TMP/calls-$s-99")"
  [[ "$nw" -eq 4 ]] || { ok2=0; echo "      $s: $nw warm-up builds when every warm-up fails, want 4 (the first fixture's 4 attempts; later warm-ups skipped)"; }
  grep -q '^FAIL ' <<<"$OUT" && [[ "$RC" -ne 0 ]] || { ok2=0; echo "      $s: a warm-up that always fails records no FAIL (rc $RC)"; }
  extra="$(grep -vE '\|(.* )?(--version|wrapper|bddWarm)( |$)' "$TMP/calls-$s-99" | head -2 | cut -d'|' -f2- | tr '\n' ';')"
  [[ -z "$extra" ]] || { ok2=0; echo "      $s: after a WARM FAIL a check build still ran: $extra"; }
done
ac "AC2 gradle_runner, law_harness, affected, verdict_cache and gradle_tuning warm each fixture through stress_warm before any other build of it; when the warm-up fails they record a FAIL and run no check build" "$ok2"
ac "AC3 the five scripts, when they fail, print one 'GRADLE LOG …' block that holds the output of their last build, also one run inside tests/dsharp_strength.sh or tests/loop.sh" "$ok3"

# ---------- AC4: the gradle-runner job keeps the Gradle caches, one cache per matrix job ----------
python3 -B - "$ROOT" > "$TMP/o4" 2>&1 <<'PY'
import re, sys
root = sys.argv[1]; bad = []
text = open(f"{root}/.github/workflows/pack-self-check.yml", encoding="utf-8").read()
ls = text.split("\n")
if "  gradle-runner:" not in ls:
    print("      pack-self-check.yml has no gradle-runner job"); sys.exit(1)
s = ls.index("  gradle-runner:")
e = next((i for i in range(s + 1, len(ls)) if re.match(r"  \S", ls[i])), len(ls))
job = ls[s + 1:e]
def code(b): return [l for l in b if l.strip() and not l.lstrip().startswith("#")]
def runs(block):
    out, i = [], 0
    while i < len(block):
        m = re.match(r"\s*(- )?run:\s*(.*)$", block[i])
        if m and m.group(2).strip() in ("|", "|-", ">"):
            i += 1; body, ind = [], None
            while i < len(block) and (not block[i].strip() or ind is None or block[i].startswith(ind)):
                if ind is None and block[i].strip():
                    ind = re.match(r"\s*", block[i]).group(0)
                body.append(block[i][len(ind or ""):]); i += 1
            while body and not body[-1].strip(): body.pop()
            out.append(body); continue
        if m: out.append([m.group(2).split(" #")[0].strip()])
        i += 1
    return out
pinned = open(f"{root}/tests/fixtures/t121/gradle_runner_block.txt", encoding="utf-8").read().rstrip("\n").split("\n")
if [code(b) for b in runs(job)] != [code(pinned)]:
    bad.append("the gradle-runner job's run steps are not exactly T121's pinned block (tests/fixtures/t121/gradle_runner_block.txt)")
cache = [i for i, l in enumerate(job) if re.match(r"\s+- uses: actions/cache@v4\s*$", l)]
runi = [i for i, l in enumerate(job) if re.match(r"\s+(- )?run:", l)]
if len(cache) != 1:
    bad.append(f"the gradle-runner job has {len(cache)} 'uses: actions/cache@v4' steps, want 1")
else:
    c = cache[0]
    if runi and c > runi[0]: bad.append("the cache step comes after the run step")
    nxt = next((i for i in range(c + 1, len(job)) if re.match(r"      - ", job[i])), len(job))
    step = "\n".join(job[c:nxt])
    for p in ("~/.gradle/caches/modules-2", "~/.gradle/wrapper/dists"):
        if not re.search(r"^\s+" + re.escape(p) + r"\s*$", step, re.M): bad.append(f"the cache step's path does not list {p}")
    key = re.search(r"^\s+key: (.*)$", step, re.M)
    if not key or "hashFiles('tests/stress/*.sh')" not in key.group(1) or "${{ strategy.job-index }}" not in key.group(1):
        bad.append("the cache key does not hold both ${{ strategy.job-index }} and hashFiles('tests/stress/*.sh') (one cache per matrix job)")
    rk = re.search(r"^\s+restore-keys: (.*)$", step, re.M)
    if not rk or "${{ strategy.job-index }}" not in rk.group(1) or "hashFiles" in rk.group(1):
        bad.append("restore-keys is not the per-job prefix (${{ strategy.job-index }}, no hashFiles)")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; ok=$(( rc == 0 )); cat "$TMP/o4"
if [[ -f "$ROOT/tests/lib/workflow_yaml.sh" ]]; then
  y="$(bash "$ROOT/tests/lib/workflow_yaml.sh" "$ROOT" 2>&1)" || { ok=0; echo "      a workflow does not parse: $y"; }
fi
ac "AC4 pack-self-check.yml: the gradle-runner job restores and saves ~/.gradle/caches/modules-2 and ~/.gradle/wrapper/dists in one cache per matrix job (actions/cache@v4; key on strategy.job-index and tests/stress/*.sh) before its one run step, which is T121's pinned block" "$ok"

# ---------- AC5: release 3.5.19 ----------
python3 -B - "$ROOT" > "$TMP/o5" 2>&1 <<'PY'
import json, re, sys
root = sys.argv[1]; bad = []
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
try:
    if tuple(int(x) for x in v.split(".")) < (3, 5, 19): bad.append(f"VERSION {v} is older than 3.5.19")
except ValueError: bad.append(f"VERSION {v!r} is not a version")
if json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] != v: bad.append("claude plugin.json version")
if json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] != v: bad.append("codex plugin.json version")
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
if [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] != [v]: bad.append("marketplace.json version")
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.19 .*?(?=^## |\Z)", log, re.M | re.S)
if not m: bad.append("CHANGELOG.md has no ## 3.5.19 section")
else:
    for needle in ("tests/stress/common.sh", "stress_warm", "GRADLE LOG", "actions/cache", "pack-self-check"):
        if needle not in m.group(0): bad.append(f"the 3.5.19 entry does not name {needle!r}")
readme = open(f"{root}/README.md", encoding="utf-8").read()
if f"Current release: **{v}**" not in readme: bad.append("README.md does not name the current release")
if "t128 in 3.5.19" not in readme: bad.append("README.md release list lacks t128 in 3.5.19")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o5"
ac "AC5 release 3.5.19: VERSION, the three manifests, CHANGELOG and README agree" $(( rc == 0 ))

echo
if [[ "$FAILS" -eq 0 ]]; then echo "T128 AC all PASS"; else echo "T128 AC FAILED ($FAILS)"; fi
exit $(( FAILS > 0 ))
