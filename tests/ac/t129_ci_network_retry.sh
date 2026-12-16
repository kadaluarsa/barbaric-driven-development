#!/usr/bin/env bash
# Frozen acceptance oracle for t129-ci-network-retry: a download fault on a fresh GitHub runner is tried again, and
# t101's test dependencies are in the Gradle cache before the regression suite runs. Written at GENERATE; EXECUTE
# builds against it and does not edit it.
#   AC1  every curl in .github/workflows/ has --retry N and --retry-all-errors; each of the 3 Gradle downloads has
#        `--retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 --max-time 120` and is followed by its
#        sha256 check; the three pinned copies (tests/fixtures/t121/gradle_step.txt,
#        tests/fixtures/t121/gradle_runner_block.txt, the GRADLE list of tests/ac/t97_self_check_gate.sh) hold the
#        new line and match the workflows' steps
#   AC2  control-line.yml's own download line (real curl) gets the file after two 504s (3 requests) and after a cut
#        connection (2 requests: only --retry-all-errors tries that again); with its sha256 line, a wrong file fails
#   AC3  tests/stress/warm_t101.sh <gradle>, in a scratch copy of the tree: its own settings.gradle and t101's plugin
#        and dependency lines; WARM retry k/4; then an offline Gradle run must list both jars: WARM OK, exit 0; four
#        failures or a missing jar: WARM FAIL with Gradle's last lines, exit 1; t101 not a REGRESS line (or no t101
#        file): WARM SKIP, exit 0, no Gradle call; a wrong command line: usage, exit 64; no temp files left; with a
#        real Gradle (8.5 to <9.2) WARM OK and junit-jupiter 5.10.2 in the Gradle cache
#   AC4  control-line.yml's regress job: the cache, the pinned Gradle step, the warm step, the suite, the receipt, and
#        the line logs (and Gradle's daemon logs) on a failure or a timeout, in that order; a WARM FAIL fails the step
#        (no continue-on-error in the file, as tests/i17_dune.sh T3 wants); the new steps run only where the warm
#        script is (install.sh does not ship tests/stress/, so a product skips them); the workflows parse
#   AC5  docs (USAGE.md §B31, the t97 and t121 specs' Decisions) and release 3.5.22
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_FAST CASCADE_ENFORCEMENT_NESTED
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t129-XXXXXX")" && pwd -P)"
SRV=""
trap '[[ -n "$SRV" ]] && kill "$SRV" 2>/dev/null; rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
FAILS=0
ac() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1"; else FAILS=$((FAILS + 1)); echo "FAIL  $1"; fi; }
FLAGS='--retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 --max-time 120'
W="$ROOT/tests/stress/warm_t101.sh"

# ---------- AC1: every download retries; the pins hold the new line and match the workflows ----------
python3 -B - "$ROOT" "$FLAGS" > "$TMP/o1" 2>&1 <<'PY'
import glob, os, re, sys
root, flags = sys.argv[1], sys.argv[2]; bad = []
def read(p):
    try: return open(p, encoding="utf-8").read()
    except OSError: return ""
G91 = f'curl -fsSL {flags} -o "$RUNNER_TEMP/gradle-9.1.0.zip" "https://services.gradle.org/distributions/gradle-9.1.0-bin.zip"'
GV = f'curl -fsSL {flags} -o "$RUNNER_TEMP/gradle-$1.zip" "https://services.gradle.org/distributions/gradle-$1-bin.zip"'
downloads = 0
for wf in sorted(glob.glob(f"{root}/.github/workflows/*.yml") + glob.glob(f"{root}/.github/workflows/*.yaml")):
    lines = read(wf).split("\n"); name = os.path.basename(wf)
    for i, l in enumerate(lines):
        code = l.split(" #")[0] if not l.lstrip().startswith("#") else ""
        if not re.search(r"(^|[\s;&|(])curl\s", code): continue
        if not re.search(r"\s--retry \d", code) or "--retry-all-errors" not in code:
            bad.append(f"{name}:{i + 1}: a curl without --retry N and --retry-all-errors: {code.strip()[:100]}")
        if "services.gradle.org/distributions/" in code:
            downloads += 1
            if f"curl -fsSL {flags} " not in code:
                bad.append(f"{name}:{i + 1}: the Gradle download lacks `{flags}`: {code.strip()[:100]}")
            nxt = next((x for x in lines[i + 1:] if x.strip()), "")
            if "sha256sum -c -" not in nxt: bad.append(f"{name}:{i + 1}: the Gradle download is not followed by its sha256 check")
if downloads != 3: bad.append(f"{downloads} Gradle downloads in .github/workflows/, want 3 (regress, self-check, gradle-runner)")
fx = f"{root}/tests/fixtures/t121"
step = read(f"{fx}/gradle_step.txt").rstrip("\n").split("\n")
block = read(f"{fx}/gradle_runner_block.txt").rstrip("\n").split("\n")
if G91 not in step: bad.append("tests/fixtures/t121/gradle_step.txt does not pin the retrying Gradle 9.1.0 download")
if "  " + GV not in block: bad.append("tests/fixtures/t121/gradle_runner_block.txt does not pin the retrying fetch() download")
t97 = read(f"{root}/tests/ac/t97_self_check_gate.sh")
if "    '" + G91 + "',\n" not in t97: bad.append("the GRADLE list of tests/ac/t97_self_check_gate.sh does not pin the retrying download")
for rel, text in (("gradle_step.txt", "\n".join(step)), ("gradle_runner_block.txt", "\n".join(block)), ("t97_self_check_gate.sh", t97)):
    if re.search(r"curl -fsSL -o ", text): bad.append(f"{rel} still pins a curl line without retries")
def job(text, name):
    m = re.search(rf"(?m)^  {re.escape(name)}:\s*$", text)
    if not m: return None
    rest = text[m.end():]; e = re.search(r"(?m)^  [A-Za-z0-9_-]+:\s*$|^\S", rest)
    return rest[:e.start()] if e else rest
def runs(jt):
    out, ls, i = [], jt.split("\n"), 0
    while i < len(ls):
        m = re.match(r"\s*(- )?run:\s*(.*)$", ls[i])
        if m and m.group(2).strip() in ("|", "|-"):
            i += 1; body, ind = [], None
            while i < len(ls) and (not ls[i].strip() or ind is None or ls[i].startswith(ind)):
                if ind is None and ls[i].strip(): ind = re.match(r"\s*", ls[i]).group(0)
                body.append(ls[i][len(ind or ""):]); i += 1
            while body and not body[-1].strip(): body.pop()
            out.append(body); continue
        i += 1
    return out
cl, ps = read(f"{root}/.github/workflows/control-line.yml"), read(f"{root}/.github/workflows/pack-self-check.yml")
for wf, text, name, want in (("control-line.yml", cl, "regress", step), ("pack-self-check.yml", ps, "self-check", step),
                             ("pack-self-check.yml", ps, "gradle-runner", block)):
    jt = job(text, name)
    if jt is None: bad.append(f"{wf} has no {name} job"); continue
    if want not in runs(jt): bad.append(f"{wf} {name}: no run step equals its pinned copy")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o1"
ac "AC1 every curl in the workflows retries, each Gradle download keeps its sha256 check, and the three pins hold the retrying line and match the workflows" $(( rc == 0 ))

# ---------- AC2: the workflow's own lines with the real curl: retries after 504s and a cut connection; a wrong file fails ----------
ok=1
mkdir -p "$TMP/srv" "$TMP/bin"
printf 'not a real zip\n' > "$TMP/srv/body"
command -v sha256sum >/dev/null || { printf '#!/bin/sh\nexec shasum -a 256 "$@"\n' > "$TMP/bin/sha256sum"; chmod +x "$TMP/bin/sha256sum"; }
python3 -B - "$TMP/srv" > /dev/null 2>&1 <<'PY' &
import http.server, os, sys
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        n = len(os.listdir(f"{d}/hits")) if os.path.isdir(f"{d}/hits") else 0
        os.makedirs(f"{d}/hits", exist_ok=True); open(f"{d}/hits/{n}", "w").write(self.path)
        fails, mode = open(f"{d}/fails").read().split()
        if n < int(fails):
            if mode == "drop":
                self.close_connection = True; return      # no answer: curl (52) "Empty reply from server"
            self.send_response(504); self.end_headers(); self.wfile.write(b"gateway timeout"); return
        body = open(f"{d}/body", "rb").read()
        self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(f"{d}/port.tmp", "w").write(str(s.server_address[1])); os.rename(f"{d}/port.tmp", f"{d}/port")
s.serve_forever()
PY
SRV=$!
for _ in $(seq 1 50); do [[ -s "$TMP/srv/port" ]] && break; sleep 0.1; done
PORT="$(cat "$TMP/srv/port" 2>/dev/null)"
# the Gradle 9.1.0 download line of control-line.yml and the line after it (its sha256 check)
two="$(awk '/^[[:space:]]+curl .*gradle-9\.1\.0-bin\.zip/ { print; getline; print; exit }' "$ROOT/.github/workflows/control-line.yml" | sed -E 's/^[[:space:]]+//')"
url='https://services.gradle.org/distributions/gradle-9.1.0-bin.zip'
step() {   # step <faults before the file> <504|drop> <lines>: run the lines as the workflow does, against the local server
  rm -rf "$TMP/srv/hits" "$TMP/rt"; mkdir -p "$TMP/rt"; echo "$1 $2" > "$TMP/srv/fails"
  out="$(env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u all_proxy NO_PROXY=127.0.0.1 \
    no_proxy=127.0.0.1 PATH="$TMP/bin:$PATH" RUNNER_TEMP="$TMP/rt" bash -c "set -euo pipefail; ${3//"$url"/http://127.0.0.1:$PORT/gradle-9.1.0-bin.zip}" 2>&1)"
  r=$?; hits="$(ls "$TMP/srv/hits" 2>/dev/null | wc -l | tr -d ' ')"
}
if [[ -z "$PORT" || "$(head -1 <<<"$two")" != *"$url"* || "$(sed -n 2p <<<"$two")" != *"sha256sum -c -"* ]]; then
  ok=0; echo "      no local server (port '$PORT'), or no Gradle 9.1.0 download line with its sha256 line in control-line.yml"
else
  step 2 504 "$(head -1 <<<"$two")"
  [[ "$r" -eq 0 && "$hits" -eq 3 ]] && cmp -s "$TMP/srv/body" "$TMP/rt/gradle-9.1.0.zip" \
    || { ok=0; echo "      the download line: rc $r, $hits request(s); want the file after two 504s, in 3 requests [$out]"; }
  # a cut connection is not one of curl's transient errors: only --retry-all-errors tries it again
  step 1 drop "$(head -1 <<<"$two")"
  [[ "$r" -eq 0 && "$hits" -eq 2 ]] && cmp -s "$TMP/srv/body" "$TMP/rt/gradle-9.1.0.zip" \
    || { ok=0; echo "      the download line: rc $r, $hits request(s); want the file after a cut connection, in 2 requests [$out]"; }
  step 0 504 "$two"
  [[ "$r" -ne 0 && "$hits" -eq 1 ]] && grep -q 'FAILED' <<<"$out" \
    || { ok=0; echo "      the download and sha256 lines with a wrong file: rc $r, $hits request(s); want the sha256 check to fail [$out]"; }
fi
kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; SRV=""
ac "AC2 control-line.yml's own download line (real curl) gets the file after two 504s (3 requests) and after a cut connection (2 requests); with its sha256 line, a wrong file fails the step" "$ok"

# ---------- AC3: tests/stress/warm_t101.sh, run in a copy of the tree ----------
ok=1
# tree <dir> <regress.md text> [no-t101]: the warm script, common.sh and t101's test in a scratch tree
tree() {
  mkdir -p "$1/tests/stress" "$1/tests/ac" "$1/docs/cascade"
  cp "$W" "$ROOT/tests/stress/common.sh" "$1/tests/stress/" 2>/dev/null
  [[ "${3:-}" == no-t101 ]] || cp "$ROOT/tests/ac/t101_goal_verdict_cache.sh" "$1/tests/ac/"
  printf '%s\n' "$2" > "$1/docs/cascade/regress.md"
}
LINE='REGRESS: bash tests/ac/t101_goal_verdict_cache.sh'
# stub <dir> <bddWarm failures before success, or 'always'> [nolist]: a gradle that fails with Gradle's resolve error,
# then passes; its t101Files call lists both jars (with nolist: only the launcher)
stub() {
  mkdir -p "$1"; : > "$1/calls"
  cat > "$1/gradle" <<SH
#!/usr/bin/env bash
echo "\$*" >> "$1/calls"; cp build.gradle "$1/seen.gradle" 2>/dev/null; cp settings.gradle "$1/seen.settings" 2>/dev/null
if [[ " \$* " == *" t101Files "* ]]; then
  [[ "${3:-}" == nolist ]] || echo "T101FILE junit-jupiter-5.10.2.jar"
  echo "T101FILE junit-platform-launcher-1.10.2.jar"; exit 0
fi
n=\$(grep -c bddWarm "$1/calls")
if [[ "$2" == always || "\$n" -le "$2" ]]; then
  echo "FAILURE: Build failed with an exception."
  echo "> Could not resolve all files for configuration ':testCompileClasspath'."
  echo "   > Could not resolve org.junit.jupiter:junit-jupiter:5.10.2."
  echo "      > Received status code 502 from server: Bad Gateway (attempt \$n)"
  exit 1
fi
exit 0
SH
  chmod +x "$1/gradle"
}
if [[ ! -f "$W" ]]; then
  ok=0; echo "      no tests/stress/warm_t101.sh"
else
  T="$TMP/tree"; tree "$T" "$LINE"; TW="$T/tests/stress/warm_t101.sh"
  mkdir -p "$TMP/wt"
  stub "$TMP/s2" 2
  o="$(TMPDIR="$TMP/wt" STRESS_WARM_WAIT="0 0 0" bash "$TW" "$TMP/s2/gradle" 2>&1)"; r=$?
  w="$(grep -c bddWarm "$TMP/s2/calls")"; f="$(grep -c t101Files "$TMP/s2/calls")"
  [[ "$r" -eq 0 && "$w" -eq 3 && "$f" -eq 1 ]] && grep -q 'WARM retry 1/4' <<<"$o" && grep -q 'WARM retry 2/4' <<<"$o" \
    && ! grep -q 'WARM retry 3/4' <<<"$o" && grep -q '^WARM OK' <<<"$o" && ! grep -qE 'WARM (FAIL|SKIP)' <<<"$o" \
    || { ok=0; echo "      a Gradle that fails twice, then passes: rc $r, $w bddWarm and $f t101Files call(s); want WARM retry 1/4 and 2/4, WARM OK, rc 0, 3 and 1 [$o]"; }
  grep -q 'Could not resolve org.junit.jupiter:junit-jupiter:5.10.2' <<<"$o" \
    || { ok=0; echo "      a retry line does not name Gradle's 'Could not' line"; }
  grep -vE 'bddWarm|t101Files' "$TMP/s2/calls" | grep -q . && { ok=0; echo "      a Gradle call that is neither bddWarm nor t101Files: $(cat "$TMP/s2/calls")"; }
  grep bddWarm "$TMP/s2/calls" | grep -vq -- '--init-script' && { ok=0; echo "      a bddWarm call has no --init-script (stress_warm)"; }
  grep t101Files "$TMP/s2/calls" | grep -vq -- '--offline' && { ok=0; echo "      the t101Files call is not --offline (it must prove the cache, not download)"; }
  grep -n . "$TMP/s2/calls" | grep t101Files | grep -vq "^4:" && { ok=0; echo "      the t101Files call is not the one after the last bddWarm"; }
  # its own settings.gradle: else Gradle looks for one in a parent folder and can build another project
  grep -qE "^rootProject\.name *= *'[^']+'" "$TMP/s2/seen.settings" 2>/dev/null \
    || { ok=0; echo "      the warm project has no settings.gradle with its rootProject.name"; }
  # t101's plugin, repository and dependency lines, the same in the warm project
  python3 -B - "$ROOT/tests/ac/t101_goal_verdict_cache.sh" "$TMP/s2/seen.gradle" > "$TMP/o3" 2>&1 <<'PY' || ok=0
import re, sys
def deps(text):
    return sorted({re.sub(r"\s+", " ", l.strip()) for l in text.split("\n")
                   if re.search(r"mavenCentral\(\)|^\s*apply plugin: |^\s*testImplementation |^\s*testRuntimeOnly ", l)})
t101 = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"cat > \"\$D/build\.gradle\" <<'EOF'\n(.*?)\nEOF\n", t101, re.S)
try: seen = open(sys.argv[2], encoding="utf-8").read()
except OSError: seen = ""
want, got = deps(m.group(1)) if m else [], deps(seen)
if not want or want != got:
    print(f"      the warm project's plugin and dependency lines {got} are not t101's {want}"); sys.exit(1)
PY
  cat "$TMP/o3"
  stub "$TMP/sa" always
  o="$(TMPDIR="$TMP/wt" STRESS_WARM_WAIT="0 0 0" bash "$TW" "$TMP/sa/gradle" 2>&1)"; r=$?
  w="$(grep -c bddWarm "$TMP/sa/calls")"; f="$(grep -c t101Files "$TMP/sa/calls")"
  [[ "$r" -eq 1 && "$w" -eq 4 && "$f" -eq 0 ]] && grep -q 'WARM FAIL' <<<"$o" && grep -q 'WARM retry 3/4' <<<"$o" \
    && grep -q '^  .*Received status code 502' <<<"$o" && ! grep -q '^WARM OK' <<<"$o" \
    || { ok=0; echo "      a Gradle that always fails: rc $r, $w bddWarm and $f t101Files call(s); want WARM FAIL with Gradle's last lines, rc 1, 4 and 0 [$o]"; }
  stub "$TMP/sn" 0 nolist
  o="$(TMPDIR="$TMP/wt" STRESS_WARM_WAIT="0 0 0" bash "$TW" "$TMP/sn/gradle" 2>&1)"; r=$?
  [[ "$r" -eq 1 ]] && grep -q 'WARM FAIL' <<<"$o" && grep -q 'junit-jupiter-5.10.2.jar' <<<"$o" && ! grep -q '^WARM OK' <<<"$o" \
    || { ok=0; echo "      an offline run that does not list junit-jupiter-5.10.2.jar: rc $r; want WARM FAIL naming it, rc 1 [$o]"; }
  for args in "" "$TMP/none/gradle" "$TMP/s2/gradle extra"; do
    o="$(bash "$TW" $args 2>&1)"; r=$?
    [[ "$r" -eq 64 ]] && grep -q 'usage:' <<<"$o" || { ok=0; echo "      warm_t101.sh ${args:-(no gradle)}: rc $r [$o]; want usage, exit 64"; }
  done
  # t101 not in the suite: WARM SKIP, no Gradle call
  n=0
  for case in "no-line|# REGRESS: bash tests/ac/t101_goal_verdict_cache.sh" "indented| $LINE" "other-file|${LINE}x" \
              "no-t101-file|$LINE"; do
    n=$((n + 1)); K="$TMP/skip$n"; tree "$K" "REGRESS: bash tests/lint.sh"$'\n'"${case#*|}" "$([[ "${case%%|*}" == no-t101-file ]] && echo no-t101)"
    stub "$TMP/k$n" 0
    o="$(TMPDIR="$TMP/wt" bash "$K/tests/stress/warm_t101.sh" "$TMP/k$n/gradle" 2>&1)"; r=$?
    [[ "$r" -eq 0 && ! -s "$TMP/k$n/calls" ]] && grep -q '^WARM SKIP' <<<"$o" \
      || { ok=0; echo "      ${case%%|*}: rc $r, $(grep -c . "$TMP/k$n/calls") Gradle call(s); want WARM SKIP, rc 0, no call [$o]"; }
  done
  tree "$TMP/withargs" "$LINE --fast"; stub "$TMP/ka" 0
  o="$(TMPDIR="$TMP/wt" STRESS_WARM_WAIT="0 0 0" bash "$TMP/withargs/tests/stress/warm_t101.sh" "$TMP/ka/gradle" 2>&1)"; r=$?
  [[ "$r" -eq 0 ]] && grep -q '^WARM OK' <<<"$o" || { ok=0; echo "      a REGRESS line with arguments after t101's test: rc $r; want WARM OK [$o]"; }
  left="$(find "$TMP/wt" -mindepth 1 -maxdepth 1 2>/dev/null)"
  [[ -z "$left" ]] || { ok=0; echo "      warm_t101.sh left temp files: $left"; }
  # a real Gradle, as t101 finds one: WARM OK after the offline run lists both jars
  G="${BDD_T101_GRADLE:-}"
  if [[ -z "$G" ]]; then
    for g in "$HOME"/.gradle/wrapper/dists/gradle-*-bin/*/gradle-*/bin/gradle; do
      [[ -x "$g" ]] || continue
      v="$(basename "$(dirname "$(dirname "$g")")")"; v="${v#gradle-}"
      python3 -B -c 'import sys; k=lambda v: tuple(int(x) for x in (v.split(".")+["0","0"])[:3]); sys.exit(0 if (8,5,0) <= k(sys.argv[1]) < (9,2,0) else 1)' "$v" && G="$g"
    done
  fi
  if [[ -n "$G" && -x "$G" ]] && command -v java >/dev/null; then
    o="$(STRESS_WARM_WAIT="0 0 0" bash "$TW" "$G" 2>&1)"; r=$?
    gh="${GRADLE_USER_HOME:-$HOME/.gradle}"
    [[ "$r" -eq 0 ]] && grep -q '^WARM OK' <<<"$o" && [[ -d "$gh/caches/modules-2/files-2.1/org.junit.jupiter/junit-jupiter/5.10.2" ]] \
      || { ok=0; echo "      warm_t101.sh with $G: rc $r; want WARM OK and junit-jupiter 5.10.2 in $gh/caches/modules-2 [$(tail -5 <<<"$o")]"; }
  else
    echo "      (no Gradle 8.5 to <9.2 or no JDK here: the real-Gradle part is not run)"
  fi
fi
ac "AC3 tests/stress/warm_t101.sh: its own settings.gradle and t101's plugin and dependency lines; WARM retry k/4, then an offline run lists both jars: WARM OK; WARM FAIL after 4 failures or a missing jar; WARM SKIP when t101 is not a REGRESS line; usage on a wrong command line; no temp files left; a real Gradle gives WARM OK" "$ok"

# ---------- AC4: the regress job's steps; a product skips the new ones ----------
python3 -B - "$ROOT" > "$TMP/o4" 2>&1 <<'PY'
import re, sys
root = sys.argv[1]; bad = []
text = open(f"{root}/.github/workflows/control-line.yml", encoding="utf-8").read()
m = re.search(r"(?m)^  regress:\s*$", text)
rest = text[m.end():] if m else ""
e = re.search(r"(?m)^  [A-Za-z0-9_-]+:\s*$|^\S", rest)
jt = rest[:e.start()] if e else rest
steps, cur = [], None
for l in jt.split("\n"):
    if re.match(r"      - ", l):
        cur = [l]; steps.append(cur)
    elif cur is not None and (l.startswith("        ") or not l.strip()):
        cur.append(l)
    elif cur is not None and re.match(r"      #", l):
        continue
    elif cur is not None:
        cur = None
S = ["\n".join(s) for s in steps]
GUARD = "${{ hashFiles('tests/stress/warm_t101.sh') != '' }}"
def find(pred, what):
    i = [n for n, s in enumerate(S) if pred(s)]
    if len(i) != 1: bad.append(f"the regress job has {len(i)} {what} step(s), want 1"); return None
    return i[0]
def has(s, pat): return re.search(pat, s, re.M) is not None
co = find(lambda s: "actions/checkout@v4" in s, "checkout")
ca = find(lambda s: "actions/cache@v4" in s, "actions/cache@v4")
gr = find(lambda s: "- name: real Gradle 9.1.0 for t101" in s, "pinned Gradle")
wa = find(lambda s: "tests/stress/warm_t101.sh" in s and "run:" in s, "warm")
su = find(lambda s: "bash tests/regress.sh --gate --ci --shard ${{ matrix.shard }}/4" in s, "suite")
rc = find(lambda s: "name: regress-shard-${{ matrix.shard }}" in s, "receipt")
lg = find(lambda s: "name: regress-logs-${{ matrix.shard }}" in s, "line-log")
order = [co, ca, gr, wa, su, rc, lg]
if None not in order and order != sorted(order):
    bad.append(f"the regress job's steps are not in the order checkout, cache, Gradle, warm, suite, receipt, line logs: {order}")
if ca is not None:
    s = S[ca]
    if not has(s, r"^\s+if: " + re.escape(GUARD) + r"\s*$"): bad.append(f"the cache step has no `if: {GUARD}`")
    if not has(s, r"^\s+path: ~/\.gradle/caches/modules-2\s*$"): bad.append("the cache step's path is not ~/.gradle/caches/modules-2")
    k = re.search(r"^\s+key: (.*)$", s, re.M); r = re.search(r"^\s+restore-keys: (.*)$", s, re.M)
    if not k or "${{ matrix.shard }}" not in k.group(1) or "hashFiles('tests/stress/warm_t101.sh')" not in k.group(1):
        bad.append("the cache key does not hold ${{ matrix.shard }} and hashFiles('tests/stress/warm_t101.sh') (one cache per shard)")
    if not r or "${{ matrix.shard }}" not in r.group(1) or "hashFiles" in r.group(1):
        bad.append("restore-keys is not the per-shard prefix (${{ matrix.shard }}, no hashFiles)")
if wa is not None:
    s = S[wa]
    if not has(s, r"^\s+if: " + re.escape(GUARD) + r"\s*$"): bad.append(f"the warm step has no `if: {GUARD}`")
    if not has(s, r"^\s+run: bash tests/stress/warm_t101\.sh \"\$BDD_T101_GRADLE\"\s*$"):
        bad.append('the warm step\'s run line is not exactly `bash tests/stress/warm_t101.sh "$BDD_T101_GRADLE"` (a WARM FAIL must fail the step)')
if "continue-on-error" in text:
    bad.append("control-line.yml has continue-on-error (tests/i17_dune.sh T3: no step may soft-fail)")
if lg is not None:
    s = S[lg]
    for pat, what in ((r"^\s+if: \$\{\{ failure\(\) \|\| cancelled\(\) \}\}\s*$", "if: ${{ failure() || cancelled() }}"),
                      (r"^\s+uses: actions/upload-artifact@v4\s*$", "upload-artifact@v4"),
                      (r"^\s+path: \|\n\s+\.cascade/regress/\*\.log\n\s+~/\.gradle/daemon/\*/daemon-\*\.out\.log\s*$",
                       "path: | with .cascade/regress/*.log and ~/.gradle/daemon/*/daemon-*.out.log"),
                      (r"^\s+include-hidden-files: true\s*$", "include-hidden-files: true"), (r"^\s+if-no-files-found: ignore\s*$", "if-no-files-found: ignore")):
        if not has(s, pat): bad.append(f"the line-log step lacks {what}")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; ok=$(( rc == 0 )); cat "$TMP/o4"
if [[ -f "$ROOT/tests/lib/workflow_yaml.sh" ]]; then
  y="$(bash "$ROOT/tests/lib/workflow_yaml.sh" "$ROOT" 2>&1)" || { ok=0; echo "      a workflow does not parse: $y"; }
fi
P="$TMP/prod"; mkdir -p "$P" && ( cd "$P" && git init -q )
( HOME="$TMP/nohome" bash "$ROOT/install.sh" --no-plugin "$P" > "$TMP/inst.log" 2>&1 ) || { ok=0; echo "      install.sh failed: $(tail -3 "$TMP/inst.log")"; }
[[ -e "$P/tests/stress" ]] && { ok=0; echo "      install.sh ships tests/stress/ to a product (its regress job must skip the warm step)"; }
cmp -s "$ROOT/.github/workflows/control-line.yml" "$P/.github/workflows/control-line.yml" \
  || { ok=0; echo "      the product's control-line.yml is not the pack's (the guarded steps are the ones a product skips)"; }
ac "AC4 the regress job: cache, pinned Gradle, warm (a WARM FAIL fails the step), suite, receipt, line and daemon logs on a failure or timeout; the new steps run only where tests/stress/warm_t101.sh is, and a product does not get it" "$ok"

# ---------- AC5: docs and release 3.5.22 ----------
python3 -B - "$ROOT" > "$TMP/o5" 2>&1 <<'PY'
import json, re, sys
root = sys.argv[1]; bad = []
def read(p):
    try: return open(f"{root}/{p}", encoding="utf-8").read()
    except OSError: return ""
usage = read("USAGE.md")
m = re.search(r"(?ms)^### B31\..*?(?=^### |\Z)", usage)
b31 = " ".join(m.group(0).split()) if m else ""
for needle in ("--retry-all-errors", "tests/stress/warm_t101.sh", "WARM FAIL", "WARM SKIP", "regress-logs-", "actions/cache",
               "~/.gradle/daemon/*/daemon-*.out.log", "--max-time 120"):
    if needle not in b31: bad.append(f"USAGE.md §B31 does not name {needle!r}")
for rel in ("docs/cascade/05b-t97-self-check-gate.md", "docs/cascade/05b-t121-ci-speed.md"):
    d = re.search(r"(?ms)^## Decisions\n(.*?)(?=^## |\Z)", read(rel))
    if not d or not re.search(r"2026-12-16.*t129", " ".join(d.group(1).split())):
        bad.append(f"{rel} ## Decisions does not record the 2026-12-16 t129 re-pin (human decision)")
v = read("VERSION").strip()
try:
    if tuple(int(x) for x in v.split(".")) < (3, 5, 22): bad.append(f"VERSION {v} is older than 3.5.22")
except ValueError: bad.append(f"VERSION {v!r} is not a version")
if json.loads(read(".claude-plugin/plugin.json") or "{}").get("version") != v: bad.append("claude plugin.json version")
if json.loads(read(".codex-plugin/plugin.json") or "{}").get("version") != v: bad.append("codex plugin.json version")
mk = json.loads(read(".claude-plugin/marketplace.json") or "{}")
if [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] != [v]: bad.append("marketplace.json version")
c = re.search(r"(?ms)^## 3\.5\.22 .*?(?=^## |\Z)", read("CHANGELOG.md"))
if not c: bad.append("CHANGELOG.md has no ## 3.5.22 section")
else:
    for needle in ("--retry-all-errors", "tests/stress/warm_t101.sh", "actions/cache", "regress-logs-", "gradle_step.txt",
                   "~/.gradle/daemon/*/daemon-*.out.log", "WARM SKIP",
                   "gradle_runner_block.txt", "t97_self_check_gate.sh"):
        if needle not in c.group(0): bad.append(f"the 3.5.22 entry does not name {needle!r}")
readme = read("README.md")
if f"Current release: **{v}**" not in readme: bad.append("README.md does not name the current release")
if "t129 in 3.5.22" not in readme: bad.append("README.md release list lacks t129 in 3.5.22")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o5"
ac "AC5 USAGE.md §B31, the t97 and t121 specs' Decisions (human re-pin) and release 3.5.22: VERSION, the three manifests, CHANGELOG and README agree" $(( rc == 0 ))

echo
if [[ "$FAILS" -eq 0 ]]; then echo "T129 AC all PASS"; else echo "T129 AC FAILED ($FAILS)"; fi
exit $(( FAILS > 0 ))
