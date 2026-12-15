#!/usr/bin/env bash
# Frozen acceptance oracle for t128-gradle-runner-cold: a gradle-runner job that starts with a cold runner does not
# fail on a dependency download that a retry or a cache can carry, and when a stress script fails it shows why.
# Written at GENERATE; EXECUTE builds against it and does not edit it. No real Gradle and no network: a fake Gradle
# (8.5 and 9.1.0) makes a fake wrapper whose bddWarm build fails twice per fixture and whose other builds always fail.
#   AC1  tests/stress/common.sh: stress_warm <dir> retries <dir>/gradlew bddWarm 3 times, names each failed attempt,
#        and prints WARM FAIL with Gradle's last lines; it waits 20 s and 60 s (STRESS_WARM_WAIT changes that)
#   AC2  each of the 5 gradle-runner scripts warms each fixture through stress_warm before any other build of it
#   AC3  each of the 5 scripts prints one GRADLE LOG block with Gradle's last lines when it fails
#   AC4  pack-self-check.yml: gradle-runner restores and saves the Gradle caches (actions/cache@v4) before its one run
#        step, which stays T121's pinned block
#   AC5  release 3.5.19
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_FAST CASCADE_ENFORCEMENT_NESTED \
  STRESS_WARM_WAIT STRESS_GLOG T128_CALLS T128_STATE T128_FAILS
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
# times in each directory (counted in $T128_STATE, outside the fixture), then passes. Every other build fails with
# $T128_MARK on stderr. The fake gradle-<v> answers --version and writes that wrapper for `wrapper`.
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
for a in "$@"; do
  if [ "$a" = bddWarm ]; then
    k="$(printf '%s' "$PWD" | cksum | cut -d' ' -f1)"; n="$(cat "$T128_STATE/$k" 2>/dev/null || echo 0)"; n=$((n + 1))
    echo "$n" > "$T128_STATE/$k"
    if [ "$n" -le "${T128_FAILS:-2}" ]; then
      echo "> Task :core:bddWarm FAILED"; echo "$T128_MARK" >&2; echo "BUILD FAILED in 1s"; exit 1
    fi
    echo "BUILD SUCCESSFUL in 1s"; exit 0
  fi
done
echo "T128-BUILD-FAILED $*" >&2; echo "$T128_MARK" >&2; echo "BUILD FAILED in 1s"; exit 1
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

# ---------- AC1: stress_warm ----------
ok=1
wfix() {  # wfix <dir> <fails>: a directory with the fake 9.1.0 wrapper; T128_FAILS for it
  mkdir -p "$1"; sed "s/@V@/9.1.0/" "$F/gradlew.tpl" > "$1/gradlew"; chmod +x "$1/gradlew"
}
warm() {  # warm <dir> [env words…]: source common.sh under set -u and run stress_warm <dir>
  local d="$1"; shift
  OUT="$(cd "$TMP" && env "$@" bash -uc 'source "$1"; stress_warm "$2"' _ "$C" "$d" 2>&1)"; RC=$?
}
if [[ ! -f "$C" ]]; then
  ok=0; echo "      tests/stress/common.sh is missing"
else
  rm -f "$TMP/state/"*
  wfix "$TMP/w/fx"; : > "$TMP/calls1"
  warm "$TMP/w/fx" STRESS_WARM_WAIT="0 0" T128_FAILS=2 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls1" STRESS_GLOG="$TMP/glog1"
  want="$(printf 'WARM retry 1/3 fx: %s\nWARM retry 2/3 fx: %s' "$MARK" "$MARK")"
  [[ "$RC" -eq 0 && "$OUT" == "$want" ]] || { ok=0; echo "      two failed attempts, then a pass: rc $RC, output [$OUT]; want 0 and exactly the two 'WARM retry k/3 fx: <first Could not line>' lines"; }
  [[ "$(grep -c 'bddWarm' "$TMP/calls1")" -eq 3 && "$(wc -l < "$TMP/calls1" | tr -d ' ')" -eq 3 ]] \
    || { ok=0; echo "      stress_warm did not run '<dir>/gradlew … bddWarm' exactly 3 times: $(tr '\n' ';' < "$TMP/calls1")"; }
  grep -q -- '--init-script' "$TMP/calls1" || { ok=0; echo "      stress_warm did not pass --init-script"; }
  for w in bddWarm testCompileClasspath testRuntimeClasspath; do
    grep -q "$w" "$TMP/state/init.copy" 2>/dev/null || { ok=0; echo "      the init script does not name $w"; }
  done
  [[ "$(grep -cF "$MARK" "$TMP/glog1" 2>/dev/null)" -ge 2 ]] || { ok=0; echo "      the attempts' Gradle output is not in \$STRESS_GLOG"; }
  # three failures: WARM FAIL and the last lines
  rm -f "$TMP/state/"*; wfix "$TMP/w/fx2"
  warm "$TMP/w/fx2" STRESS_WARM_WAIT="0 0" T128_FAILS=9 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls2"
  first="$(grep -n '^WARM FAIL fx2: 3 attempts$' <<<"$OUT" | head -1 | cut -d: -f1)"
  [[ "$RC" -eq 1 && -n "$first" ]] || { ok=0; echo "      three failed attempts: rc $RC, output [$OUT]; want 1 and a line 'WARM FAIL fx2: 3 attempts'"; }
  if [[ -n "$first" ]]; then
    tail -n +"$((first + 1))" <<<"$OUT" | grep -qF "$MARK" || { ok=0; echo "      WARM FAIL is not followed by Gradle's last lines (the marker)"; }
    tail -n +"$((first + 1))" <<<"$OUT" | grep -q 'BUILD FAILED' || { ok=0; echo "      WARM FAIL is not followed by Gradle's last lines (BUILD FAILED)"; }
    [[ "$(head -n "$((first - 1))" <<<"$OUT" | grep -c '^WARM retry [12]/3 fx2: ')" -eq 2 ]] || { ok=0; echo "      WARM FAIL is not after the two retry lines"; }
  fi
  [[ "$(grep -c bddWarm "$TMP/calls2")" -eq 3 ]] || { ok=0; echo "      three failed attempts did not make exactly 3 calls"; }
  # no 'Could not' line: the retry line names the last output line
  mkdir -p "$TMP/w/fx3"; printf '#!/bin/sh\necho "> Task :web:bddWarm FAILED"\necho "BUILD FAILED in 2s"\nexit 1\n' > "$TMP/w/fx3/gradlew"; chmod +x "$TMP/w/fx3/gradlew"
  warm "$TMP/w/fx3" STRESS_WARM_WAIT="0 0"
  [[ "$RC" -eq 1 && "$(head -1 <<<"$OUT")" == "WARM retry 1/3 fx3: BUILD FAILED in 2s" ]] \
    || { ok=0; echo "      with no 'Could not' line: first line [$(head -1 <<<"$OUT")], want 'WARM retry 1/3 fx3: BUILD FAILED in 2s'"; }
  # default waits: 20 s, then 60 s
  rm -f "$TMP/state/"* "$TMP/slept"; wfix "$TMP/w/fx4"
  warm "$TMP/w/fx4" PATH="$TMP/sleepbin:$PATH" T128_FAILS=9 T128_STATE="$TMP/state"
  [[ "$(tr '\n' ' ' < "$TMP/slept" 2>/dev/null)" == "20 60 " ]] || { ok=0; echo "      default waits were [$(tr '\n' ' ' < "$TMP/slept" 2>/dev/null)], want '20 60 '"; }
  rm -f "$TMP/state/"* "$TMP/slept"; wfix "$TMP/w/fx5"
  warm "$TMP/w/fx5" PATH="$TMP/sleepbin:$PATH" STRESS_WARM_WAIT="5 7" T128_FAILS=9 T128_STATE="$TMP/state"
  [[ "$(tr '\n' ' ' < "$TMP/slept" 2>/dev/null)" == "5 7 " ]] || { ok=0; echo "      STRESS_WARM_WAIT='5 7' waited [$(tr '\n' ' ' < "$TMP/slept" 2>/dev/null)], want '5 7 '"; }
  # a pass at once: nothing printed, one call, no wait
  rm -f "$TMP/state/"* "$TMP/slept"; wfix "$TMP/w/fx6"; : > "$TMP/calls6"
  warm "$TMP/w/fx6" PATH="$TMP/sleepbin:$PATH" T128_FAILS=0 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls6"
  [[ "$RC" -eq 0 && -z "$OUT" && "$(wc -l < "$TMP/calls6" | tr -d ' ')" -eq 1 && ! -s "$TMP/slept" ]] \
    || { ok=0; echo "      a first-attempt pass: rc $RC, output [$OUT], $(wc -l < "$TMP/calls6" | tr -d ' ') call(s); want 0, no output, 1 call, no wait"; }
fi
ac "AC1 stress_warm <dir> runs <dir>/gradlew bddWarm (init script: testCompileClasspath, testRuntimeClasspath) up to 3 times, waits 20 s then 60 s (STRESS_WARM_WAIT), prints 'WARM retry k/3 <dir>: <first Could not line, else the last line>' and, after 3 failures, 'WARM FAIL <dir>: 3 attempts' with Gradle's last lines" "$ok"

# ---------- AC2 + AC3: the five scripts, on the fake Gradle ----------
ok2=1; ok3=1
SCRIPTS=(gradle_runner law_harness affected verdict_cache gradle_tuning)
for s in "${SCRIPTS[@]}"; do
  case "$s" in affected|verdict_cache) args=("$G91") ;; *) args=("$G85" "$G91") ;; esac
  rm -f "$TMP/state/"*; : > "$TMP/calls-$s"
  OUT="$(cd "$ROOT" && env CONF_MS=1000 STRESS_WARM_WAIT="0 0" T128_FAILS=2 T128_STATE="$TMP/state" T128_CALLS="$TMP/calls-$s" \
    bash "tests/stress/$s.sh" "${args[@]}" 2>&1)"; RC=$?
  printf '%s\n' "$OUT" > "$TMP/out-$s"
  # AC2: every fixture directory warms first, through stress_warm (2 retry lines per fixture, then a pass)
  python3 -B - "$TMP/calls-$s" "$s" > "$TMP/a2-$s" <<'PY'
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
short = [d for d in first if warms.get(d, 0) < 3]
for d in short:
    print(f"      {name}: {d.rsplit('/', 1)[-1]} was warmed {warms.get(d, 0)} time(s), want 3 (2 fail, then a pass)")
sys.exit(1 if (bad or short or not first) else 0)
PY
  [[ $? -eq 0 ]] || { ok2=0; cat "$TMP/a2-$s"; }
  grep -q '^WARM retry 1/3 ' <<<"$OUT" || { ok2=0; echo "      $s: no 'WARM retry 1/3' line"; }
  grep -q '^WARM FAIL ' <<<"$OUT" && { ok2=0; echo "      $s: WARM FAIL though the third attempt passed"; }
  # AC3: it fails, and shows Gradle's last lines once
  [[ "$RC" -ne 0 ]] || { ok3=0; echo "      $s: exit 0 on a Gradle whose every build fails"; }
  n="$(grep -c '^GRADLE LOG ' <<<"$OUT")"
  if [[ "$n" -ne 1 ]]; then ok3=0; echo "      $s: $n 'GRADLE LOG' header line(s), want 1"
  else
    blk="$(tail -n +"$(grep -n '^GRADLE LOG ' <<<"$OUT" | cut -d: -f1)" <<<"$OUT")"
    grep -qF "$MARK" <<<"$blk" || { ok3=0; echo "      $s: the GRADLE LOG block does not hold Gradle's error line"; }
    # a build that is not the warm-up: its output reaches the log too, not only stress_warm's
    grep -q 'T128-BUILD-FAILED ' <<<"$blk" || { ok3=0; echo "      $s: the GRADLE LOG block holds no output of a check's build (only the warm-up's)"; }
  fi
done
ac "AC2 gradle_runner, law_harness, affected, verdict_cache and gradle_tuning warm each fixture through stress_warm before any other build of it" "$ok2"
ac "AC3 the five scripts, when they fail, print one 'GRADLE LOG …' block that holds Gradle's last lines" "$ok3"

# ---------- AC4: the gradle-runner job keeps the Gradle caches ----------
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
    if not re.search(r"^\s+key: .*hashFiles\('tests/stress/\*\.sh'\)", step, re.M):
        bad.append("the cache step's key does not use hashFiles('tests/stress/*.sh')")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; ok=$(( rc == 0 )); cat "$TMP/o4"
if [[ -f "$ROOT/tests/lib/workflow_yaml.sh" ]]; then
  y="$(bash "$ROOT/tests/lib/workflow_yaml.sh" "$ROOT" 2>&1)" || { ok=0; echo "      a workflow does not parse: $y"; }
fi
ac "AC4 pack-self-check.yml: the gradle-runner job restores and saves ~/.gradle/caches/modules-2 and ~/.gradle/wrapper/dists (actions/cache@v4, key on tests/stress/*.sh) before its one run step, which is T121's pinned block" "$ok"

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
