#!/usr/bin/env bash
# AC tests for 05b t135-law-twin-breadth (frozen oracle, t89). A law may have more than one `break:` line; every one
# must fail for the law to be GREEN, and the first one that passes makes it THEATER and is named. A law may declare
# `cases: <n>` (its check is a property test); dsharp_strength.sh reports the number, it never runs a generator.
# tests/lint.sh prints a NOTE, never a failure, for a law with one `break:` and no `cases:`. A one-twin law prints
# exactly what it prints today.
#   AC1  two twins, twin 2 passes: THEATER, names twin 2 ("red twin 2 of 2"), not twin 1; DSHARP 0/1, exit 1
#   AC1b two twins, twin 1 passes: THEATER, names twin 1 ("red twin 1 of 2")
#   AC2  two twins, both fail: `GREEN     D1  <law>  (twins 2/2)`; DSHARP 1/1, exit 0
#   AC3  one twin: `GREEN     D1  <law>` exactly, no "twins", no "cases"
#   AC4  cases: 500 and two twins: `(twins 2/2, cases 500)`; b: one twin: `(cases 500)`;
#        c: `cases: lots`: a WARNING names it and the exit is 1
#   AC5  a failing check: RED as today, no twin runs
#   AC6  cache on: a GREEN two-twin law is cached; twin 1 changed to a passing command: THEATER, not `(cached)`
#   AC7  laws.py: --declared keeps one line per law with twin 1 in the break field; --twins prints `id|k|twin` per
#        twin; --protected prints the `cases:` line
#   AC8  laws.py --notes names a one-twin law with no cases: only; tests/lint.sh prints a NOTE for each and stays clean
#   AC9  --part/--join of a two-twin THEATER law prints the same THEATER line as a full run
#   AC10 a Gradle-harness stub that proves every law it gets GREEN: a two-twin law with a passing twin is still THEATER
#   AC11 affected.file_parts names a file that only twin 2 of 3 names
#   AC12 release 3.5.28 or later; USAGE.md has `cases:`, `twins`, hypothesis and jqwik; CHANGELOG names t135
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_HUMAN DSHARP_JOBS DSHARP_SERIAL DSHARP_MUTANT DSHARP_HARNESS
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
T1='bash tests/inv/b1.sh'; T2='bash tests/inv/b2.sh'; P1='B1=0 bash tests/inv/b1.sh'; P2='B2=0 bash tests/inv/b2.sh'

# mk <dir> <law body lines…> — a repo with the real dsharp_strength.sh and tests/lib, and one law D1 "the law".
mk() {
  local d="$1"; shift
  rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests/inv" "$d/src"
  cp "$ROOT/tests/dsharp_strength.sh" "$d/tests/"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf 'exit 0\n' > "$d/tests/inv/chk.sh"; printf 'exit 1\n' > "$d/tests/inv/bad.sh"
  printf 'exit "${B1:-1}"\n' > "$d/tests/inv/b1.sh"; printf 'exit "${B2:-1}"\n' > "$d/tests/inv/b2.sh"
  printf 'x = 1\n' > "$d/src/two.py"
  { printf '# envelope\n\n## Laws\n\n<EDIT>\n### D1 — the law\n'
    local l; for l in "$@"; do printf '%s\n' "$l"; done
    printf '</EDIT>\n'; } > "$d/docs/cascade/envelope.md"
  printf '.cascade/\n' > "$d/.gitignore"
  git -C "$d" init -q && git -C "$d" add -A && git -C "$d" commit -qm init
}
OUT="$TMP/out"
ds() { (cd "$1" && DSHARP_CACHE="${CACHE:-off}" bash tests/dsharp_strength.sh "${@:2}") > "$OUT" 2>&1; rc=$?; }
has() { grep -qF -- "$1" "$OUT"; }
line() { grep -qxF -- "$1" "$OUT"; }
show() { sed 's/^/    /' "$OUT" | head -8; }
yn() { if "$@"; then echo 1; else echo 0; fi; }

# AC1 / AC1b
D="$TMP/ac1"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $P2"; ds "$D"
ok=0; has "THEATER   D1  the law" && has "red twin 2 of 2" && has "$P2" && ! has "$T1" && has "DSHARP 0/1" && [[ $rc -ne 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC1 "$ok" "two twins, twin 2 passes: THEATER naming twin 2 only; DSHARP 0/1, exit 1"
D="$TMP/ac1b"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $P1" "break:  $T2"; ds "$D"
ok=0; has "THEATER   D1  the law" && has "red twin 1 of 2" && has "$P1" && [[ $rc -ne 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC1b "$ok" "two twins, twin 1 passes: THEATER naming twin 1"

# AC2
D="$TMP/ac2"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $T2"; ds "$D"
ok=0; line "GREEN     D1  the law  (twins 2/2)" && has "DSHARP 1/1" && [[ $rc -eq 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC2 "$ok" "two failing twins: GREEN (twins 2/2), DSHARP 1/1, exit 0"

# AC3
D="$TMP/ac3"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1"; ds "$D"
ok=0; line "GREEN     D1  the law" && line "DSHARP 1/1" && ! has "twins" && ! has "cases" && [[ $rc -eq 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC3 "$ok" "one twin: the GREEN line is unchanged"

# AC4 family
D="$TMP/ac4"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $T2" "cases:  500"; ds "$D"
ok=0; line "GREEN     D1  the law  (twins 2/2, cases 500)" && [[ $rc -eq 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC4 "$ok" "cases: 500, two twins: (twins 2/2, cases 500)"
D="$TMP/ac4b"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "cases:  500"; ds "$D"
ok=0; line "GREEN     D1  the law  (cases 500)" && [[ $rc -eq 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC4b "$ok" "cases: 500, one twin: (cases 500)"
D="$TMP/ac4c"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "cases:  lots"; ds "$D"
ok=0; grep -q '^WARNING   D1  cases: "lots"' "$OUT" && [[ $rc -ne 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC4c "$ok" "cases: lots: a WARNING names it, exit 1"

# AC5
D="$TMP/ac5"; mk "$D" "check:  bash tests/inv/bad.sh" "break:  $T1" "break:  $T2"; ds "$D"
ok=0; line "RED       D1  the law  — validator failed: bash tests/inv/bad.sh" && [[ $rc -ne 0 ]] && ok=1
[[ $ok -eq 1 ]] || show; t AC5 "$ok" "a failing check: RED as today"

# AC6 — the cache key holds every twin
D="$TMP/ac6"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $T2"
CACHE=on ds "$D"; CACHE=on ds "$D"
ok=0; line "GREEN     D1  the law  (cached)" && ok=1
sed "s|^break:  $T1\$|break:  $P1|" "$D/docs/cascade/envelope.md" > "$TMP/env" && cp "$TMP/env" "$D/docs/cascade/envelope.md"
CACHE=on ds "$D"; has "THEATER   D1  the law" && ! has "(cached)" || ok=0
[[ $ok -eq 1 ]] || show; t AC6 "$ok" "cache on: GREEN cached; twin 1 made to pass: THEATER, not cached"

# AC7 — laws.py
D="$TMP/ac7"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $T2" "cases:  500"
lp() { (cd "$D" && python3 -B tests/lib/laws.py docs/cascade/envelope.md "$@") 2>/dev/null; }
ok=0
[[ "$(lp --declared)" == "D1|the law|bash tests/inv/chk.sh|$T1|||" ]] \
  && [[ "$(lp --twins)" == "D1|1|$T1"$'\n'"D1|2|$T2" ]] && lp --protected | grep -qx 'cases:  500' && ok=1
[[ $ok -eq 1 ]] || { echo "    declared: $(lp --declared)"; echo "    twins: $(lp --twins | tr '\n' ' ')"; echo "    protected: $(lp --protected | tr '\n' ' ')"; }
t AC7 "$ok" "laws.py: --declared keeps twin 1; --twins lists both; --protected has cases:"

# AC8 — the lint note
D="$TMP/ac8"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "" "### D2 — two twins" "check:  bash tests/inv/chk.sh" \
  "break:  $T1" "break:  $T2" "" "### D3 — one twin with cases" "check:  bash tests/inv/chk.sh" "break:  $T1" "cases:  50"
n8="$(cd "$D" && python3 -B tests/lib/laws.py docs/cascade/envelope.md --notes 2>/dev/null)"
ok=0; [[ "$(printf '%s\n' "$n8" | cut -d'|' -f1 | tr '\n' ' ')" == "D1 " ]] && ok=1
lint="$(bash "$ROOT/tests/lint.sh" 2>&1)"; lrc=$?
[[ $lrc -eq 0 && "$lint" == *"LINT clean"* ]] || ok=0
while IFS='|' read -r nid _rest; do
  [[ -n "$nid" ]] || continue
  printf '%s\n' "$lint" | grep -qE "^NOTE +$nid " || ok=0
done < <(cd "$ROOT" && python3 -B tests/lib/laws.py docs/cascade/envelope.md --notes 2>/dev/null)
[[ $ok -eq 1 ]] || { echo "    notes: $n8"; printf '%s\n' "$lint" | grep -E '^NOTE|LINT' | sed 's/^/    /'; }
t AC8 "$ok" "--notes names D1 only; tests/lint.sh prints a NOTE per noted law and stays clean"

# AC9 — a nightly part and its join
D="$TMP/ac9"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $P2"
ds "$D"; full="$(grep '^THEATER' "$OUT")"
printf '0\tD1\t0\n' > "$TMP/plan"
ds "$D" --part "$TMP/plan" 0 --out "$TMP/p0"; ds "$D" --join "$TMP/plan" "$TMP/p0"
ok=0; [[ -n "$full" ]] && line "$full" && has "red twin 2 of 2" && ok=1
[[ $ok -eq 1 ]] || { echo "    full: $full"; show; }; t AC9 "$ok" "--part/--join print the full run's THEATER line"

# AC10 — the one-twin Gradle harness never proves a two-twin law
D="$TMP/ac10"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  $P2" "" "### D2 — one twin" \
  "check:  bash tests/inv/chk.sh" "break:  $P1"
printf 'import sys\nfor l in sys.stdin:\n    p = l.rstrip("\\n").split("\\t")\n    print(p[1] + "\\tGREEN")\n' > "$D/tests/lib/law_harness.py"
ds "$D"
ok=0; has "THEATER   D1  the law" && line "GREEN     D2  one twin" && ok=1
[[ $ok -eq 1 ]] || show; t AC10 "$ok" "harness stub: the two-twin law is still THEATER; the one-twin law takes the stub's GREEN"

# AC11 — the law-to-file map reads every twin
D="$TMP/ac11"; mk "$D" "check:  bash tests/inv/chk.sh" "break:  $T1" "break:  python3 src/two.py" "break:  $T2"
o="$(cd "$D" && python3 -B -c 'import sys; sys.path.insert(0, "tests/lib"); import laws, affected
d = laws.load("docs/cascade/envelope.md")[0]; print(" ".join(p for p, _ in affected.file_parts(".", d)))' 2>&1)"
ok=0; [[ " $o " == *" src/two.py "* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    $o"
t AC11 "$ok" "affected.file_parts names src/two.py, named only by twin 2 of 3"

# AC12
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,28] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || ok=0
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qF "\"$ver\"" "$ROOT/$m" || ok=0
done
grep -qF "**$ver**" "$ROOT/README.md" || ok=0
t AC12 "$ok" "release $ver >= 3.5.28 in VERSION, the three manifests and README"
ok=0
grep -qF 'cases:' "$ROOT/USAGE.md" && grep -qF 'twins' "$ROOT/USAGE.md" && grep -qi 'hypothesis' "$ROOT/USAGE.md" \
  && grep -qi 'jqwik' "$ROOT/USAGE.md" && grep -q 't135' "$ROOT/CHANGELOG.md" && ok=1
t AC12b "$ok" "USAGE.md names cases:, twins, hypothesis and jqwik; CHANGELOG.md names t135"

exit "$fail"
