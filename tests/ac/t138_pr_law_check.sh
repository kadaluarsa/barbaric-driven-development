#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t138-pr-law-check: the shipped control-line.yml runs, on every PR, the laws the PR's
# diff can break (tests/pr_laws.sh), all of them when a law file changed, and none when the diff reaches no law.
# Written at GENERATE; EXECUTE builds against it and does not edit it.
#   AC1   a PR that breaks D1: exit 1, RED D1, only D1 runs, PR LAWS 0/1
#   AC2   a docs-only PR: PR LAWS none, no law runs, exit 0
#   AC3   an envelope edit: full set, both laws run, DSHARP 2/2, exit 0; b: a new shard with an UNPROVEN law: exit 1
#   AC4   a PR whose change lets D2's red twin pass: THEATER D2, exit 1, D1 not run
#   AC5   a PR that keeps D1 green: PR LAWS 1/1, exit 0, D2 not run; b: an unmapped file: the selector's full set
#   AC6   a base that is not a commit or not an ancestor: full set with the reason; no --base or an unknown flag: 64
#   AC7   read only: HEAD and git status do not change; no verdict cache is written
#   AC8   control-line.yml: parses; job `laws` as the spec says (Java 21, setup-gradle); eval still runs the farm; nightly still splits
#   AC9   install.sh ships tests/pr_laws.sh and the workflow in .cascade/manifest; drift.sh names an edited laws job
#   AC10  USAGE.md §B38 (not the merge bar; /barbar merge runs every law), release 3.5.31
#   AC11  a part run with no verdict (FATAL, or silent) fails closed; CASCADE_ENVELOPE cannot split plan and scorer
#   AC12  a selector that exits non-zero or prints no M line: the full set with that reason
#   AC13  a PR that deletes D1's path: file runs D1 (RED)
#   AC14  an untracked file under docs/cascade/laws/ is a law file change: the full set
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_ENVELOPE DSHARP_JOBS \
      DSHARP_SERIAL DSHARP_HARNESS DSHARP_CACHE CASCADE_FAST
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t138-XXXXXX")" && pwd -P)"; trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
show() { printf '%s\n' "$1" | sed 's/^/    /' | head -30; }

LAWS="$(cat <<'EOF'
### D1 — a stays ok
path: src/a.txt
reason: REMOVED_GUARD — a loses its ok
check:  touch .cascade/ran-D1 && grep -q ok src/a.txt
break:  grep -q nope src/a.txt

### D2 — b stays ok
path: src/b.txt
reason: REMOVED_GUARD — b loses its ok
check:  touch .cascade/ran-D2 && grep -q ok src/b.txt
break:  grep -q nope src/b.txt
EOF
)"

# mkprod <dir>: a product at its base commit; prints nothing. BASE_<dir> is that commit.
mkprod() {
  local d="$1"
  mkdir -p "$d/tests" "$d/docs/cascade/laws" "$d/src" "$d/.cascade"
  cp -R "$ROOT/tests/lib" "$d/tests/lib"
  for s in affected.sh dsharp_strength.sh pr_laws.sh; do [[ -f "$ROOT/tests/$s" ]] && cp "$ROOT/tests/$s" "$d/tests/"; done
  printf '.cascade/\ntests/\n' > "$d/.gitignore"   # the pack's scripts are not the PR's diff (AC11, AC12 stub them)
  printf '# envelope\n\n<EDIT>\n%s\n</EDIT>\n' "$LAWS" > "$d/docs/cascade/envelope.md"
  printf 'ok\n' > "$d/src/a.txt"; printf 'ok\n' > "$d/src/b.txt"; printf '# product\n' > "$d/README.md"
  ( cd "$d" && git init -q -b main && git add -A && git commit -qm base )
}
base() { git -C "$1" rev-parse HEAD; }
pr() {  # pr <dir> <message>: commit the working tree as the PR's head
  ( cd "$1" && git add -A && git commit -qm "$2" )
}
run() {  # run <dir> <args…>: sets out, rc; clears the markers first
  local d="$1"; shift
  rm -f "$d/.cascade/ran-D1" "$d/.cascade/ran-D2"
  out="$(bash "$d/tests/pr_laws.sh" --root "$d" "$@" 2>&1)"; rc=$?
}
ran() { [[ -f "$1/.cascade/ran-$2" ]]; }
state() { ( cd "$1" && git rev-parse HEAD && git status --porcelain ); }
RO=1; ro() { [[ "$(state "$1")" == "$2" ]] || { RO=0; echo "    $3 changed the tree"; }; [[ ! -e "$1/.cascade/verdicts" ]] || { RO=0; echo "    $3 wrote .cascade/verdicts"; }; }

# ---------- AC1: a PR that breaks D1 ----------
P="$TMP/p1"; mkprod "$P"; B="$(base "$P")"
printf 'bad\n' > "$P/src/a.txt"; pr "$P" "break a"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 1 ]] && printf '%s\n' "$out" | grep -qE '^RED +D1 ' && printf '%s\n' "$out" | grep -qxF 'PR LAWS 1 of 2 — D1 (base '"${B:0:12}"')' \
  && printf '%s\n' "$out" | grep -qxF 'PR LAWS 0/1' && ! printf '%s\n' "$out" | grep -qE '(^|  )D2( |$)' \
  && ran "$P" D1 && ! ran "$P" D2 && ! printf '%s\n' "$out" | grep -q '^DSHARP PART' && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC1
t AC1 "$ok" "a PR that breaks D1: RED D1, only D1 runs, PR LAWS 0/1, exit 1"

# ---------- AC2: docs only ----------
P="$TMP/p2"; mkprod "$P"; B="$(base "$P")"
printf '# product\n\nmore\n' > "$P/README.md"; pr "$P" "docs"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 0 && "$out" == "PR LAWS none — no law guards a file this diff changes (base ${B:0:12})" ]] && ! ran "$P" D1 && ! ran "$P" D2 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC2
t AC2 "$ok" "a docs-only PR: PR LAWS none, no law runs, exit 0"

# ---------- AC3: an envelope edit runs every law ----------
P="$TMP/p3"; mkprod "$P"; B="$(base "$P")"
printf '\nA note outside the laws.\n' >> "$P/docs/cascade/envelope.md"; pr "$P" "envelope"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 0 ]] && [[ "$(printf '%s\n' "$out" | head -1)" == 'PR LAWS full — law file changed: docs/cascade/envelope.md' ]] \
  && printf '%s\n' "$out" | grep -qE '^GREEN +D1 ' && printf '%s\n' "$out" | grep -qE '^GREEN +D2 ' \
  && printf '%s\n' "$out" | grep -qxF 'DSHARP 2/2' && ran "$P" D1 && ran "$P" D2 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC3
t AC3 "$ok" "an envelope edit: the full set, both laws GREEN, DSHARP 2/2, exit 0"

P="$TMP/p3b"; mkprod "$P"; B="$(base "$P")"
printf '# x\n\n<EDIT>\n### D3 — c is declared\npath: src/a.txt\ncheck:  grep -q ok src/a.txt\n</EDIT>\n' > "$P/docs/cascade/laws/x.md"
pr "$P" "shard"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -ne 0 && $rc -ne 64 ]] && [[ "$(printf '%s\n' "$out" | head -1)" == 'PR LAWS full — law file changed: docs/cascade/laws/x.md' ]] \
  && printf '%s\n' "$out" | grep -qE '^UNPROVEN +D3 ' && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC3b
t AC3b "$ok" "a new shard with a law that has no red twin: the full set, UNPROVEN D3, exit non-zero"

# ---------- AC4: THEATER ----------
P="$TMP/p4"; mkprod "$P"; B="$(base "$P")"
printf 'ok nope\n' > "$P/src/b.txt"; pr "$P" "b twin passes"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 1 ]] && printf '%s\n' "$out" | grep -qE '^THEATER +D2 ' && printf '%s\n' "$out" | grep -qxF 'PR LAWS 0/1' \
  && ran "$P" D2 && ! ran "$P" D1 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC4
t AC4 "$ok" "a PR that lets D2's red twin pass: THEATER D2, exit 1, D1 not run"

# ---------- AC5: green, and the selector's own full set ----------
P="$TMP/p5"; mkprod "$P"; B="$(base "$P")"
printf 'ok 2\n' > "$P/src/a.txt"; pr "$P" "a stays ok"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 0 ]] && printf '%s\n' "$out" | grep -qE '^GREEN +D1 ' && printf '%s\n' "$out" | grep -qxF 'PR LAWS 1/1' \
  && [[ "$(printf '%s\n' "$out" | tail -1)" == 'PR LAWS 1/1' ]] && ran "$P" D1 && ! ran "$P" D2 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC5
t AC5 "$ok" "a PR that keeps D1 green: PR LAWS 1/1 last, exit 0, D2 not run"

P="$TMP/p5b"; mkprod "$P"; B="$(base "$P")"
printf 'new\n' > "$P/src/c.txt"; pr "$P" "unmapped"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 0 ]] && [[ "$(printf '%s\n' "$out" | head -1)" == 'PR LAWS full — no law maps src/c.txt' ]] \
  && printf '%s\n' "$out" | grep -qxF 'DSHARP 2/2' && ran "$P" D1 && ran "$P" D2 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC5b
t AC5b "$ok" "an unmapped file: the selector's full set with its reason, DSHARP 2/2"

# ---------- AC6: bases and arguments ----------
P="$TMP/p6"; mkprod "$P"; B="$(base "$P")"
printf 'ok 2\n' > "$P/src/a.txt"; pr "$P" "pr"
( cd "$P" && git checkout -q -b side "$B" && printf 'x\n' > side.md && git add -A && git commit -qm side && git checkout -q main )
SIDE="$(git -C "$P" rev-parse side)"; s0="$(state "$P")"
Z=0000000000000000000000000000000000000000
ok=1
run "$P" --base "$Z"
{ [[ $rc -eq 0 && "$(printf '%s\n' "$out" | head -1)" == "PR LAWS full — base $Z is not a commit" ]] && ran "$P" D1 && ran "$P" D2; } \
  || { ok=0; echo "    zero base: rc=$rc"; show "$out"; }
run "$P" --base "$SIDE"
{ [[ $rc -eq 0 && "$(printf '%s\n' "$out" | head -1)" == "PR LAWS full — base ${SIDE:0:12} is not an ancestor of HEAD" ]] && ran "$P" D2; } \
  || { ok=0; echo "    side base: rc=$rc"; show "$out"; }
run "$P"; [[ $rc -eq 64 ]] && ! ran "$P" D1 || { ok=0; echo "    no --base: rc=$rc"; }
run "$P" --base; [[ $rc -eq 64 ]] || { ok=0; echo "    --base with no value: rc=$rc"; }
run "$P" --base "$B" --nosuch; [[ $rc -eq 64 ]] && ! ran "$P" D1 || { ok=0; echo "    --nosuch: rc=$rc"; }
ro "$P" "$s0" AC6
t AC6 "$ok" "a base that is not a commit or not an ancestor: the full set with the reason; a usage error: 64"

# ---------- AC11: fail closed when the part run gives no verdict; CASCADE_ENVELOPE cannot split plan and scorer ----------
P="$TMP/p11"; mkprod "$P"; B="$(base "$P")"
printf 'ok 2\n' > "$P/src/a.txt"; pr "$P" "a stays ok"; s0="$(state "$P")"
ok=1
CASCADE_ENVELOPE=/nonexistent run "$P" --base "$B"
{ [[ $rc -eq 0 ]] && [[ "$(printf '%s\n' "$out" | tail -1)" == 'PR LAWS 1/1' ]]; } || { ok=0; echo "    CASCADE_ENVELOPE set: rc=$rc"; show "$out"; }
cp "$P/tests/dsharp_strength.sh" "$TMP/ds.real"
printf '#!/usr/bin/env bash\necho "FATAL     plan: stubbed"\nexit 1\n' > "$P/tests/dsharp_strength.sh"
run "$P" --base "$B"
{ [[ $rc -eq 1 ]] && printf '%s\n' "$out" | grep -qxF 'FATAL     plan: stubbed' \
  && [[ "$(printf '%s\n' "$out" | tail -1)" == 'PR LAWS FATAL — the law run gave no verdict' ]]; } \
  || { ok=0; echo "    a part run with no verdict: rc=$rc"; show "$out"; }
printf '#!/usr/bin/env bash\nexit 0\n' > "$P/tests/dsharp_strength.sh"
run "$P" --base "$B"
{ [[ $rc -eq 1 ]] && [[ "$(printf '%s\n' "$out" | tail -1)" == 'PR LAWS FATAL — the law run gave no verdict' ]]; } \
  || { ok=0; echo "    a silent part run: rc=$rc"; show "$out"; }
cp "$TMP/ds.real" "$P/tests/dsharp_strength.sh"
t AC11 "$ok" "a part run with no DSHARP PART line or a FATAL line fails closed; CASCADE_ENVELOPE does not split plan and scorer"

# ---------- AC12: the selector fails ----------
P="$TMP/p12"; mkprod "$P"; B="$(base "$P")"
printf 'ok 2\n' > "$P/src/a.txt"; pr "$P" "a stays ok"
cp "$P/tests/lib/affected.py" "$TMP/aff.real"
ok=1
printf 'import sys\nsys.exit(3)\n' > "$P/tests/lib/affected.py"
run "$P" --base "$B"
{ [[ $rc -eq 0 && "$(printf '%s\n' "$out" | head -1)" == 'PR LAWS full — the selector failed to run (exit 3)' ]] && ran "$P" D1 && ran "$P" D2; } \
  || { ok=0; echo "    selector exit 3: rc=$rc"; show "$out"; }
printf 'import sys\nsys.exit(0)\n' > "$P/tests/lib/affected.py"
run "$P" --base "$B"
{ [[ $rc -eq 0 && "$(printf '%s\n' "$out" | head -1)" == 'PR LAWS full — the selector gave no verdict' ]] && ran "$P" D2; } \
  || { ok=0; echo "    a silent selector: rc=$rc"; show "$out"; }
cp "$TMP/aff.real" "$P/tests/lib/affected.py"
t AC12 "$ok" "a selector that fails or gives no verdict: the full set with that reason"

# ---------- AC13: a PR that deletes a law's path: file ----------
P="$TMP/p13"; mkprod "$P"; B="$(base "$P")"
( cd "$P" && git rm -q src/a.txt && git commit -qm "drop a" ); s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ $rc -eq 1 ]] && printf '%s\n' "$out" | grep -qE '^RED +D1 ' && ran "$P" D1 && ! ran "$P" D2 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC13
t AC13 "$ok" "a PR that deletes D1's path: file: D1 runs, RED, exit 1; D2 not run"

# ---------- AC14: an untracked shard is a law file change ----------
P="$TMP/p14"; mkprod "$P"; B="$(base "$P")"
printf 'ok 2\n' > "$P/src/a.txt"; pr "$P" "a stays ok"
printf '# y\n\nNo law yet.\n' > "$P/docs/cascade/laws/y.md"; s0="$(state "$P")"
run "$P" --base "$B"
ok=0
[[ "$(printf '%s\n' "$out" | head -1)" == 'PR LAWS full — law file changed: docs/cascade/laws/y.md' ]] && ran "$P" D2 && ok=1
[[ $ok -eq 1 ]] || { echo "    rc=$rc"; show "$out"; }
ro "$P" "$s0" AC14
t AC14 "$ok" "an untracked file under docs/cascade/laws/: the full set"

# ---------- AC7: read only ----------
t AC7 "$RO" "read only: HEAD and git status do not change after any run, and no verdict cache is written"

# ---------- AC8: the workflow ----------
CL="$ROOT/.github/workflows/control-line.yml"; NL="$ROOT/.github/workflows/nightly.yml"
wfo="$(python3 -B - "$CL" "$NL" <<'PY'
import re, sys
cl, nl = open(sys.argv[1]).read(), open(sys.argv[2]).read()
bad = []
def job(text, name):
    m = re.search(rf"^  {name}:\n((?:(?:    .*)?\n)*)", text, re.M)
    return m.group(1) if m else None
laws = job(cl, "laws")
if laws is None:
    bad.append("control-line.yml has no top-level job `laws`")
else:
    need = [r"^    name: laws\s*$", r"^    runs-on: ubuntu-latest\s*$", r"^    timeout-minutes: 60\s*$",
            r"uses: actions/checkout@v4", r"fetch-depth: 0\b", r"DSHARP_CACHE: 'off'",
            r"uses: actions/setup-java@v4", r"distribution: temurin", r"java-version: '21'",
            r"uses: gradle/actions/setup-gradle@v4",
            r'run: bash tests/pr_laws\.sh --base "\$\{\{ github\.event\.pull_request\.base\.sha \|\| github\.event\.before \}\}"\s*$']
    for pat in need:
        if not re.search(pat, laws, re.M):
            bad.append(f"the laws job lacks /{pat}/")
    if re.search(r"^    if:", laws, re.M):
        bad.append("the laws job has an if:")
if "continue-on-error" in cl:
    bad.append("control-line.yml names continue-on-error")
ev = job(cl, "eval") or ""
if not re.search(r"^\s+run: bash tests/barbar\.sh\s*$", ev, re.M):
    bad.append("the eval job no longer runs the farm")
for j in ("regress", "regress-join"):
    if job(cl, j) is None:
        bad.append(f"control-line.yml lost the {j} job")
if not re.search(r"^  pull_request:", cl, re.M):
    bad.append("control-line.yml no longer runs on pull_request")
for s in ("tests/dsharp_strength.sh --part", "tests/dsharp_strength.sh --join"):
    if s not in nl:
        bad.append(f"nightly.yml no longer runs {s}")
if "pr_laws" in nl:
    bad.append("nightly.yml runs pr_laws.sh; it stays the full sweep")
for b in bad:
    print("    " + b)
PY
)"
yo="$(bash "$ROOT/tests/lib/workflow_yaml.sh" "$ROOT" 2>&1)"; yrc=$?
ok=0; [[ -z "$wfo" && $yrc -eq 0 ]] && ok=1
[[ $ok -eq 1 ]] || { printf '%s\n' "$wfo"; [[ $yrc -eq 0 ]] || show "$yo"; }
t AC8 "$ok" "control-line.yml parses and has the laws job; eval, regress and nightly stay as they are"

# ---------- AC9: shipping ----------
D="$TMP/prod"; mkdir -p "$D"; ( cd "$D" && git init -q -b main && git commit -q --allow-empty -m init )
io="$(bash "$ROOT/install.sh" "$D" </dev/null 2>&1)"; irc=$?
ok=1; M="$D/.cascade/manifest"
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
for rel in tests/pr_laws.sh .github/workflows/control-line.yml; do
  grep -qxF "$(sha "$ROOT/$rel") $rel" "$M" 2>/dev/null || { ok=0; echo "    the manifest does not name $rel with the pack's hash"; }
done
do1="$(cd "$D" && bash tests/drift.sh 2>&1)"; drc=$?
[[ $drc -eq 0 ]] || { ok=0; echo "    drift.sh on a fresh install: rc=$drc"; show "$do1"; }
python3 -B - "$D/.github/workflows/control-line.yml" <<'PY'
import re, sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(re.sub(r"^  laws:\n(?:(?:    .*)?\n)*", "", t, flags=re.M))
PY
do2="$(cd "$D" && bash tests/drift.sh 2>&1)"; drc2=$?
[[ $drc2 -eq 1 ]] && printf '%s\n' "$do2" | grep -qxF 'DRIFTED  .github/workflows/control-line.yml' \
  || { ok=0; echo "    drift.sh with the laws job removed: rc=$drc2"; show "$do2"; }
[[ $ok -eq 1 ]] || { echo "    install rc=$irc"; }
t AC9 "$ok" "install.sh ships tests/pr_laws.sh and the workflow in the manifest; drift.sh names a removed laws job"

# ---------- AC10: docs and release ----------
sec() { awk -v h="$1" 'index($0, "### " h ".") == 1 {on=1; print; next} on && /^### B[0-9]+\./ {exit} on {print}' "$ROOT/USAGE.md"; }
ok=1
b38="$(sec B38)"
[[ "$b38" == *'### B38. Laws on every PR (t138)'* && "$b38" == *'`laws`'* && "$b38" == *'branch protection'* \
   && "$b38" == *nightly* && "$b38" == *'tests/pr_laws.sh'* && "$b38" == *'not the merge bar'* \
   && "$b38" == *'/barbar merge'* ]] || { ok=0; echo "    USAGE.md §B38 is missing or incomplete"; }
grep -q 'B38' <(grep -v '^### B38' "$ROOT/USAGE.md") || { ok=0; echo "    no other USAGE.md section points to B38"; }
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,31] else 1)' "$ver" 2>/dev/null \
  || { ok=0; echo "    VERSION $ver"; }
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qE "\"version\": *\"$ver\"" "$ROOT/$m" || { ok=0; echo "    $m"; }
done
grep -qF "Current release: **$ver**" "$ROOT/README.md" || { ok=0; echo "    README release line"; }
grep -qE '^## \[?3\.5\.31' "$ROOT/CHANGELOG.md" || { ok=0; echo "    CHANGELOG has no 3.5.31 entry"; }
grep -q 't138' "$ROOT/README.md" || { ok=0; echo "    README does not list t138"; }
t AC10 "$ok" "USAGE.md §B38 and a pointer to it; release 3.5.31 in VERSION, manifests, README, CHANGELOG"

exit "$fail"
