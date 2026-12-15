#!/usr/bin/env bash
# Frozen acceptance oracle for t125-workflow-yaml: every GitHub workflow the pack ships parses as YAML, and
# tests/lint.sh parses them, so a workflow that GitHub refuses cannot pass lint again. Written at GENERATE; EXECUTE
# builds against it and does not edit it.
#   AC1  both pack workflows parse; the eval presence step has a name with no ': ' and the same run line
#   AC2  tests/lib/workflow_yaml.sh ROOT with Ruby: names each file and line that does not parse; exit 0/1; an anchor
#        and an alias parse (parse, do not load); an unreadable file is named with line '?'
#   AC3  the Python yaml fallback (a stub module), also when a ruby is on PATH that cannot load yaml; an error with no
#        mark gives line '?'; no parser gives one notice line and exit 0
#   AC4  tests/lint.sh calls the helper: a bad workflow is LINT red and named; with no parser lint is clean and prints
#        the notice
#   AC5  release 3.5.18
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_FAST CASCADE_ENFORCEMENT_NESTED \
  PYTHONPATH PYTHONHOME
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t125-XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
FAILS=0
ac() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1"; else FAILS=$((FAILS + 1)); echo "FAIL  $1"; fi; }
H="$ROOT/tests/lib/workflow_yaml.sh"
NOTICE="YAML    no parser (ruby, or python3 with yaml) — .github/workflows/*.yml not parsed"
BADLINE='      - name: a step (t1: the colon starts a mapping value)'

# A workflow root: wfroot <dir> <file> <text> [<file> <text>…]
wfroot() {
  local d="$1"; shift; mkdir -p "$d/.github/workflows"
  while [[ $# -ge 2 ]]; do printf '%s\n' "$2" > "$d/.github/workflows/$1"; shift 2; done
}
GOOD="$(printf 'name: good\non: [push]\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - name: a step (t1, no colon)\n        run: echo ok\n')"
BAD="$(printf 'name: bad\non: [push]\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n%s\n        run: echo ok\n' "$BADLINE")"
# The line of $BADLINE in $BAD: 7.
# Valid YAML that only a loader refuses (Psych 4 YAML.load: AliasesNotEnabled); GitHub accepts it.
ALIAS="$(printf 'name: alias\non: [push]\nx-env: &env\n  A: 1\njobs:\n  a:\n    runs-on: ubuntu-latest\n    env: *env\n    steps:\n      - run: echo ok\n')"
ROOTUSER=0; [[ "$(id -u)" -eq 0 ]] && ROOTUSER=1   # root reads a mode-000 file, so the unreadable cases need a user

# ---------- AC1: the pack's workflows parse ----------
ok=1
parse() {  # parse <file>: exit 0 when a YAML parser reads it; prints the parser's message otherwise
  if command -v ruby >/dev/null 2>&1; then
    ruby -ryaml -e 'begin; Psych.parse_stream(File.read(ARGV[0]), filename: ARGV[0]); rescue Psych::SyntaxError => e; puts e.message; exit 1; end' "$1"
  elif python3 -c 'import yaml' 2>/dev/null; then
    python3 -c 'import sys, yaml; list(yaml.compose_all(open(sys.argv[1])))' "$1" 2>&1 | tail -1; return "${PIPESTATUS[0]}"
  else
    echo "no YAML parser (ruby, or python3 with yaml) to check with"; return 2
  fi
}
for w in control-line.yml pack-self-check.yml; do
  msg="$(parse "$ROOT/.github/workflows/$w")" || { ok=0; echo "      .github/workflows/$w does not parse: $msg"; }
done
python3 -B - "$ROOT/.github/workflows/control-line.yml" > "$TMP/o1" 2>&1 <<'PY' || ok=0
import sys
ls = open(sys.argv[1], encoding="utf-8").read().split("\n")
run = "        run: ls tests/control-line.sh tests/lint.sh tests/i17_dune.sh tests/enforcement.sh"
bad = []
if ls.count(run) != 1:
    bad.append("the eval presence step's run line is not there exactly once")
else:
    name = ls[ls.index(run) - 1]
    if not name.startswith("      - name: "):
        bad.append(f"the line above the presence step's run line is not its name: {name!r}")
    elif ": " in name[len("      - name: "):]:
        bad.append(f"the presence step's name still has ': ': {name.strip()!r}")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
cat "$TMP/o1"
ac "AC1 control-line.yml and pack-self-check.yml parse as YAML; the eval presence step's name has no ': ' and its run line is unchanged" "$ok"

# ---------- AC2: the helper with Ruby ----------
ok=1
hl() { OUT="$(cd "$TMP" && "$@" 2>&1)"; RC=$?; }
if ! command -v ruby >/dev/null 2>&1; then
  ok=0; echo "      no ruby on PATH: AC2 needs it (macOS and ubuntu-latest have it)"
elif [[ ! -f "$H" ]]; then
  ok=0; echo "      tests/lib/workflow_yaml.sh is missing"
else
  wfroot "$TMP/g" a.yml "$GOOD" b.yaml "$GOOD"; hl bash "$H" "$TMP/g"
  [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      two good workflows: rc $RC, output [$OUT]; want 0 and no output"; }
  wfroot "$TMP/b" a.yml "$GOOD" bad.yml "$BAD"; hl bash "$H" "$TMP/b"
  [[ "$RC" -eq 1 ]] || { ok=0; echo "      a bad .yml: rc $RC, want 1"; }
  grep -qE '^YAML    \.github/workflows/bad\.yml:7: mapping values are not allowed' <<<"$OUT" \
    || { ok=0; echo "      a bad .yml: no 'YAML    .github/workflows/bad.yml:7: mapping values are not allowed…' line: [$OUT]"; }
  grep -q 'a\.yml' <<<"$OUT" && { ok=0; echo "      a good file was named: [$OUT]"; }
  wfroot "$TMP/y" bad.yaml "$BAD"; hl bash "$H" "$TMP/y"
  [[ "$RC" -eq 1 && "$OUT" == *"YAML    .github/workflows/bad.yaml:7: "* ]] || { ok=0; echo "      a bad .yaml: rc $RC [$OUT]; want 1 and the file named"; }
  wfroot "$TMP/two" x.yml "$BAD" z.yaml "$BAD"; hl bash "$H" "$TMP/two"
  [[ "$RC" -eq 1 && "$(grep -c '^YAML    ' <<<"$OUT")" -eq 2 ]] || { ok=0; echo "      two bad files: rc $RC, want 1 and both named: [$OUT]"; }
  mkdir -p "$TMP/none"; hl bash "$H" "$TMP/none"
  [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      no .github/workflows: rc $RC [$OUT]; want 0 and no output"; }
  # the pack itself, and a relative root
  hl bash "$H" "$ROOT"
  [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      the pack's own workflows: rc $RC [$OUT]; want 0 and no output"; }
  OUT="$(cd "$TMP" && bash "$H" b 2>&1)"; RC=$?
  [[ "$RC" -eq 1 && "$OUT" == *"YAML    .github/workflows/bad.yml:7: "* ]] || { ok=0; echo "      a relative root: rc $RC [$OUT]; want 1 and the path relative to the root"; }
  wfroot "$TMP/al" alias.yml "$ALIAS"; hl bash "$H" "$TMP/al"
  [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      a valid workflow with an anchor and an alias: rc $RC [$OUT]; want 0 and no output (parse, do not load)"; }
  if [[ "$ROOTUSER" -eq 0 ]]; then
    wfroot "$TMP/u" u.yml "$GOOD"; chmod 000 "$TMP/u/.github/workflows/u.yml"; hl bash "$H" "$TMP/u"
    [[ "$RC" -eq 1 && "$OUT" == "YAML    .github/workflows/u.yml:?: "?* ]] || { ok=0; echo "      an unreadable workflow: rc $RC [$OUT]; want 1 and 'YAML    .github/workflows/u.yml:?: <message>'"; }
  fi
fi
ac "AC2 tests/lib/workflow_yaml.sh ROOT parses each .github/workflows/*.yml and *.yaml with Ruby, prints 'YAML    <file>:<line>: <message>' for each one that does not parse and exits 1; else no output and exit 0; anchors and aliases parse" "$ok"

# ---------- AC3: the Python yaml fallback, and no parser ----------
ok=1
# Two PATHs, each with only a python3 that has no site-packages: SH has no ruby; SR has a ruby that cannot load yaml.
SH="$TMP/shim"; SR="$TMP/shimr"; mkdir -p "$SH" "$SR" "$TMP/stub"
REALPY="$(command -v python3)"
printf '#!/bin/sh\nexec "%s" -S "$@"\n' "$REALPY" > "$SH/python3"; chmod +x "$SH/python3"; cp "$SH/python3" "$SR/python3"
printf '#!/bin/sh\nexit 1\n' > "$SR/ruby"; chmod +x "$SR/ruby"
# A stub yaml module: compose_all raises a marked error on the first line that has BROKEN (0-based mark line), and an
# error with no mark (as PyYAML's ReaderError) on a line that has NOMARK.
cat > "$TMP/stub/yaml.py" <<'PY'
class YAMLError(Exception):
    pass
class _Mark:
    def __init__(self, line):
        self.line, self.column = line, 0
class MarkedYAMLError(YAMLError):
    def __init__(self, problem, line):
        super().__init__(problem)
        self.problem, self.problem_mark = problem, _Mark(line)
def compose_all(stream):
    text = stream.read() if hasattr(stream, "read") else stream
    for i, line in enumerate(text.split("\n")):
        if "NOMARK" in line:
            raise YAMLError("stub reader error")
        if "BROKEN" in line:
            raise MarkedYAMLError("stub parse error", i)
    return iter([])
PY
wfroot "$TMP/p" ok.yml "$GOOD" bad.yml "$(printf 'name: p\non: [push]\njobs:\n  a:\n    BROKEN\n')"
wfroot "$TMP/r" r.yml "$(printf 'name: r\nNOMARK\n')"
mkdir -p "$TMP/none3"; wfroot "$TMP/g3" a.yml "$GOOD"
if [[ "$ROOTUSER" -eq 0 ]]; then wfroot "$TMP/u3" u.yml "$GOOD"; chmod 000 "$TMP/u3/.github/workflows/u.yml"; fi
py() {  # py <shim dir> <PYTHONPATH or ''> <root>: the helper with only that PATH
  local s="$1" pp="$2" r="$3"
  if [[ -n "$pp" ]]; then OUT="$(cd "$TMP" && env PATH="$s" PYTHONPATH="$pp" /bin/bash "$H" "$r" 2>&1)"; RC=$?
  else OUT="$(cd "$TMP" && env PATH="$s" /bin/bash "$H" "$r" 2>&1)"; RC=$?; fi
}
if [[ -f "$H" ]]; then
  for S in "$SH" "$SR"; do
    w="no ruby"; [[ "$S" == "$SR" ]] && w="a ruby that cannot load yaml"
    py "$S" "$TMP/stub" "$TMP/p"
    [[ "$RC" -eq 1 && "$OUT" == "YAML    .github/workflows/bad.yml:5: stub parse error" ]] \
      || { ok=0; echo "      $w, python3 with yaml: rc $RC [$OUT]; want 1 and 'YAML    .github/workflows/bad.yml:5: stub parse error'"; }
    py "$S" "$TMP/stub" "$TMP/g3"
    [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      $w, python3 with yaml, a good file: rc $RC [$OUT]; want 0 and no output"; }
    py "$S" "$TMP/stub" "$TMP/r"
    [[ "$RC" -eq 1 && "$OUT" == "YAML    .github/workflows/r.yml:?: stub reader error" ]] \
      || { ok=0; echo "      $w, python3 with yaml, an error with no mark: rc $RC [$OUT]; want 1 and 'YAML    .github/workflows/r.yml:?: stub reader error'"; }
    if [[ "$ROOTUSER" -eq 0 ]]; then
      py "$S" "$TMP/stub" "$TMP/u3"
      [[ "$RC" -eq 1 && "$OUT" == "YAML    .github/workflows/u.yml:?: "?* ]] \
        || { ok=0; echo "      $w, python3 with yaml, an unreadable file: rc $RC [$OUT]; want 1 and 'YAML    .github/workflows/u.yml:?: <message>'"; }
    fi
    py "$S" "" "$TMP/p"
    [[ "$RC" -eq 0 && "$OUT" == "$NOTICE" ]] || { ok=0; echo "      $w, no yaml module: rc $RC [$OUT]; want 0 and exactly: $NOTICE"; }
    py "$S" "" "$TMP/none3"
    [[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      $w, no parser and no workflows: rc $RC [$OUT]; want 0 and no output"; }
  done
else
  ok=0; echo "      tests/lib/workflow_yaml.sh is missing"
fi
ac "AC3 with no usable Ruby (none, or one that cannot load yaml) the helper uses python3's yaml (compose_all; mark line + 1, else '?'); with neither it prints one notice line and exits 0; with no workflows it prints nothing" "$ok"

# ---------- AC4: tests/lint.sh runs the helper on its root ----------
ok=1
copy() {  # copy <dir>: the pack's top level as links, and its own .github/workflows as files
  local d="$1" f b; mkdir -p "$d/.github/workflows"
  for f in "$ROOT"/* "$ROOT"/.[!.]*; do
    [[ -e "$f" ]] || continue
    b="$(basename "$f")"; [[ "$b" == .git || "$b" == .github || "$b" == .cascade ]] && continue
    ln -s "$f" "$d/$b"
  done
  cp "$ROOT"/.github/workflows/*.yml "$d/.github/workflows/"
}
L="$TMP/lintroot"; copy "$L"; printf '%s\n' "$BAD" > "$L/.github/workflows/bad.yml"
OUT="$(cd "$TMP" && bash "$L/tests/lint.sh" 2>&1)"; RC=$?
[[ "$RC" -ne 0 && "$OUT" == *"LINT red"* ]] || { ok=0; echo "      lint on a root with a bad workflow: rc $RC, want non-zero and LINT red"; }
grep -qE '^ *YAML    \.github/workflows/bad\.yml:7: ' <<<"$OUT" || { ok=0; echo "      lint did not name .github/workflows/bad.yml:7"; }
grep -E '^ *YAML ' <<<"$OUT" | grep -qE 'control-line|pack-self-check' && { ok=0; echo "      lint named a good workflow: $(grep -E '^ *YAML ' <<<"$OUT" | head -2 | tr '\n' '|')"; }
grep -q 'lib/workflow_yaml.sh' "$ROOT/tests/lint.sh" || { ok=0; echo "      tests/lint.sh does not call tests/lib/workflow_yaml.sh"; }
# No parser: a PATH of links to every command on this PATH except ruby, and a python3 with no site-packages.
NP="$TMP/noparser"; mkdir -p "$NP"
IFS=: read -ra PDIRS <<<"$PATH"
for d in "${PDIRS[@]}"; do
  [[ -d "$d" ]] || continue
  for x in "$d"/*; do
    b="${x##*/}"
    [[ -x "$x" && ! -d "$x" && "$b" != ruby && "$b" != python3 && ! -e "$NP/$b" && ! -L "$NP/$b" ]] && ln -s "$x" "$NP/$b"
  done
done
cp "$SH/python3" "$NP/python3"
L2="$TMP/lintroot2"; copy "$L2"
OUT="$(cd "$TMP" && env PATH="$NP" bash "$L2/tests/lint.sh" 2>&1)"; RC=$?
[[ "$RC" -eq 0 && "$OUT" == *"LINT clean"* ]] || { ok=0; echo "      lint with no parser on the pack's workflows: rc $RC, want 0 and LINT clean: $(tail -3 <<<"$OUT" | tr '\n' '|')"; }
sed -E 's/^ +//' <<<"$OUT" | grep -qxF "$NOTICE" || { ok=0; echo "      lint with no parser did not print: $NOTICE"; }
ac "AC4 tests/lint.sh parses its root's workflows through tests/lib/workflow_yaml.sh: a bad workflow makes it LINT red and names the file and line; with no parser it stays clean and prints the notice" "$ok"

# ---------- AC5: release 3.5.18 ----------
python3 -B - "$ROOT" > "$TMP/o5" 2>&1 <<'PY'
import json, re, sys
root = sys.argv[1]; bad = []
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
try:
    if tuple(int(x) for x in v.split(".")) < (3, 5, 18): bad.append(f"VERSION {v} is older than 3.5.18")
except ValueError: bad.append(f"VERSION {v!r} is not a version")
if json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] != v: bad.append("claude plugin.json version")
if json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] != v: bad.append("codex plugin.json version")
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
if [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] != [v]: bad.append("marketplace.json version")
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.18 .*?(?=^## |\Z)", log, re.M | re.S)
if not m: bad.append("CHANGELOG.md has no ## 3.5.18 section")
else:
    for needle in ("control-line.yml", "workflow_yaml.sh", "tests/lint.sh", "a product's own workflows"):
        if needle not in m.group(0): bad.append(f"the 3.5.18 entry does not name {needle!r}")
readme = open(f"{root}/README.md", encoding="utf-8").read()
if f"Current release: **{v}**" not in readme: bad.append("README.md does not name the current release")
if "t125 in 3.5.18" not in readme: bad.append("README.md release list lacks t125 in 3.5.18")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o5"
ac "AC5 release 3.5.18: VERSION, the three manifests, CHANGELOG and README agree" $(( rc == 0 ))

echo
if [[ "$FAILS" -eq 0 ]]; then echo "T125 AC all PASS"; else echo "T125 AC FAILED ($FAILS)"; fi
exit $(( FAILS > 0 ))
