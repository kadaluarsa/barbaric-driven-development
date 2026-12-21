#!/usr/bin/env bash
# AC tests for 05b t137-lesson-retire (frozen oracle, t89). A human-signed lesson may end with `| check: <command>`.
# tests/patterns.sh marks it COMPILED when the command's path is a file at HEAD; --recall leaves a COMPILED lesson out;
# a COMPILED lesson never escalates; --propose prints `RETIRE L<n>` for a COMPILED lesson with no event after its
# check's first commit, then `RETIRES: k`. The script runs no check and edits nothing.
#   AC1  check: committed: the report line ends COMPILED, with the numbers of the same lesson without check:
#   AC2  --recall GENERATE: the COMPILED lesson is absent; a lesson of the same scope without check: is there
#   AC3  check: a missing file, a working-tree-only file, a directory: in recall (the sentence only), the mark kept,
#        the report line adds `check: <path> not in the tree`
#   AC4  --propose: RETIRE for the COMPILED lesson with no event after its check's first commit (path, day, short
#        hash); none for the one with an event after; RETIRES: 1; no RETIRE without --propose
#   AC5  an escalating lesson with a committed check: no ESCALATE, no BRIEF; the same lesson without check: escalates
#   AC6  malformed: `check:` empty, `check: bash`, an absolute path, a `..` part; a 150-character do: with a check: is
#        not malformed
#   AC7  check: python3 -B tests/lib/x.py --flag takes tests/lib/x.py: COMPILED
#   AC8  read only: no file or git state changes after every mode; a check that would write a marker is not run
#   AC9  git calls other than `log` fail (HEAD cannot be read): the lesson with check: stays in recall; exit 0
#   AC10 release 3.5.30 or later in VERSION, the manifests, README; USAGE.md B37; CHANGELOG's 3.5.30 entry names t137
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_HUMAN BDD_LOG_SRC BDD_HOOK_HOST PLUGIN_ROOT CLAUDE_PLUGIN_ROOT
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
S="$ROOT/tests/patterns.sh"
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
MARK="$TMP/marker"

# ---------- fixture: 12 GENERATE hops, one a day from 2026-02-01; checks committed on known days ----------
R="$TMP/r"; mkdir -p "$R/docs/cascade" "$R/.cascade" "$R/tests/ac" "$R/tests/lib"
git -C "$R" init -q
at() { GIT_AUTHOR_DATE="$1" GIT_COMMITTER_DATE="$1" git -C "$R" commit -qm "$2"; }
for d in $(seq 1 12); do
  dd="$(printf '%02d' "$d")"
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s%s\n' "$d" > "$R/docs/cascade/hop-state.md"
  git -C "$R" add docs/cascade/hop-state.md; at "2026-02-${dd}T00:00:00Z" "hop $d"
  case "$d" in
    2) printf 'print(1)\n' > "$R/tests/lib/x.py"; git -C "$R" add tests/lib/x.py; at "2026-02-02T05:00:00Z" "x.py" ;;
    3) printf '#!/bin/sh\ntouch "%s"\n' "$MARK" > "$R/tests/ac/chk1.sh"; git -C "$R" add tests/ac/chk1.sh
       at "2026-02-03T05:00:00Z" "chk1" ;;
    11) printf '#!/bin/sh\nexit 0\n' > "$R/tests/ac/chk2.sh"; git -C "$R" add tests/ac/chk2.sh
        at "2026-02-11T12:00:00Z" "chk2" ;;
  esac
done
printf '#!/bin/sh\nexit 0\n' > "$R/tests/ac/wt.sh"   # in the working tree only
python3 - "$R/.cascade/decisions.log" <<'PY'
import sys
E = {"c1": [1, 2, 10], "c2": [1, 2, 11], "c3": [1, 2, 10], "c4": [1, 2, 10], "c5": [1, 2, 10], "c6": [1, 2, 10],
     "c7": [1, 9, 10], "c8": [1, 9, 10], "c9": [1, 2, 10]}
rows = []
for a, days in E.items():
    for i, d in enumerate(days):
        rows.append((f"2026-02-{d:02d}T10:{i:02d}:{len(rows) % 60:02d}Z", a))
rows.sort()
with open(sys.argv[1], "w") as f:
    for ts, a in rows:
        f.write(f"{ts}  {a:<11} V       the event  src=agent\n")
PY
LES="$R/docs/cascade/lessons.md"
les() { { printf '# Lessons\n\n'; printf '%s\n' "$@"; } > "$LES"; }
L() { printf 'LESSON L%s: c%s V "the event" | scope: GENERATE | since: 2026-02-05 | do: %s' "$1" "$2" "$3"; }
run() { bash "$S" --root "$R" "$@" 2>&1; }
line_of() { printf '%s\n' "$1" | grep "^LESSON L$2 "; }
nums() { sed -E 's/^LESSON L[0-9]+  c[0-9]+ V  //; s/  (COMPILED|WORKING|NOT WORKING|SETTLED|NEW|NO MATCH)(  .*)?$//'; }

# AC1
les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 3 3 'Three.')"; out="$(run)"
l1="$(line_of "$out" 1)"; l3="$(line_of "$out" 3)"; mark3="$(sed -E 's/.*  //' <<<"$l3")"
ok=0; [[ "$l1" == *"  COMPILED" && -n "$l3" && "$(nums <<<"$l1")" == "$(nums <<<"$l3")" ]] && ok=1
[[ $ok -eq 1 ]] || printf '    %s\n    %s\n' "$l1" "$l3"
t AC1 "$ok" "check: committed: COMPILED, the same numbers as without check:"

# AC2
rec="$(run --recall GENERATE)"
ok=0; [[ "$rec" == "LESSONS THIS HOP: "* && "$rec" == *"L3 Three."* && "$rec" != *"L1 "* ]] && ok=1
[[ $ok -eq 1 ]] || echo "    $rec"
t AC2 "$ok" "--recall: the COMPILED lesson is absent, the one without check: is there"

# AC3
les "$(L 4 4 'Four. | check: bash tests/ac/missing.sh')" "$(L 5 5 'Five. | check: sh tests/ac/wt.sh')" \
    "$(L 6 6 'Six. | check: bash tests/ac')"
out="$(run)"; rec="$(run --recall GENERATE)"; ok=1
for x in "4 tests/ac/missing.sh" "5 tests/ac/wt.sh" "6 tests/ac"; do
  set -- $x
  l="$(line_of "$out" "$1")"
  [[ "$l" == *"  $mark3  check: $2 not in the tree" ]] || { ok=0; echo "    $l"; }
done
for x in "L4 Four." "L5 Five." "L6 Six."; do [[ "$rec" == *"$x"* ]] || { ok=0; echo "    recall: $rec"; }; done
[[ "$rec" != *"check:"* ]] || { ok=0; echo "    recall holds check: $rec"; }
t AC3 "$ok" "a missing, a working-tree-only and a directory check: in recall (the sentence only), the mark kept, not in the tree"

# AC4
les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 2 2 'Two. | check: bash tests/ac/chk2.sh')"
prop="$(run --propose)"; plain="$(run)"
h2="$(git -C "$R" log --diff-filter=A --format=%h -- tests/ac/chk2.sh | tail -1)"
ok=0
printf '%s\n' "$prop" | grep -qxF "RETIRE L2  check: tests/ac/chk2.sh since 2026-02-11 ($h2)  no event after it — a human may delete the line from docs/cascade/lessons.md" \
  && ! printf '%s\n' "$prop" | grep -q '^RETIRE L1 ' && printf '%s\n' "$prop" | grep -qxF 'RETIRES: 1' \
  && ! printf '%s\n' "$plain" | grep -q '^RETIRE' && [[ "$(printf '%s\n' "$prop" | tail -1)" == "PATTERNS: "* ]] && ok=1
[[ $ok -eq 1 ]] || printf '%s\n' "$prop" | grep -E '^(RETIRE|BRIEFS|LESSON)' | sed 's/^/    /'
t AC4 "$ok" "--propose: RETIRE L2 (path, day, hash), none for L1 (an event after), RETIRES: 1; none without --propose"

# AC5
les "$(L 7 7 'Seven. | check: bash tests/ac/chk1.sh')" "$(L 8 8 'Eight.')"
out="$(run)"; prop="$(run --propose)"
ok=0; printf '%s\n' "$out" | grep -q '^ESCALATE L8 ' && ! printf '%s\n' "$out" | grep -q '^ESCALATE L7 ' \
  && printf '%s\n' "$prop" | grep -qxF 'BRIEFS: 1' && ok=1
[[ $ok -eq 1 ]] || printf '%s\n' "$prop" | grep -E '^(ESCALATE|BRIEF)' | sed 's/^/    /'
t AC5 "$ok" "a COMPILED lesson does not escalate and gets no BRIEF; the same lesson without check: does"

# AC6
long="$(printf 'A%.0s' $(seq 1 149))."
les "$(L 1 1 'One. | check:')" "$(L 2 1 'Two. | check: bash')" "$(L 3 1 'Three. | check: /abs/x.sh')" \
    "$(L 4 1 'Four. | check: bash ../x.sh')" "$(L 5 1 "$long | check: bash tests/ac/chk1.sh")"
out="$(run)"; ok=1
for n in 3 4 5 6; do
  printf '%s\n' "$out" | grep -qxF "LESSON ?  malformed: docs/cascade/lessons.md:$n — check: names no path in the repository" \
    || { ok=0; echo "    line $n not malformed as expected"; }
done
printf '%s\n' "$out" | grep -q '^LESSON L5  c1 V .*  COMPILED$' || { ok=0; echo "    the 150-character do: with a check: is not COMPILED"; }
printf '%s\n' "$out" | grep -qxF 'LESSONS: 1 signed, 4 malformed' || { ok=0; printf '%s\n' "$out" | grep '^LESSON' | sed 's/^/    /'; }
t AC6 "$ok" "malformed: empty, interpreter only, absolute, ..; a 150-character do: with a check: is fine"

# AC7
les "$(L 9 9 'Nine. | check: python3 -B tests/lib/x.py --flag')"; out="$(run)"
ok=0; line_of "$out" 9 | grep -q '  COMPILED$' && ok=1; [[ $ok -eq 1 ]] || echo "    $(line_of "$out" 9)"
t AC7 "$ok" "check: python3 -B tests/lib/x.py --flag: COMPILED"

# AC8
les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 2 2 'Two. | check: bash tests/ac/chk2.sh')" "$(L 3 3 'Three.')"
snap() { (cd "$R" && find . -path ./.git -prune -o -type f -print | sort | xargs shasum; git -C "$R" rev-parse HEAD
          git -C "$R" status --porcelain; git -C "$R" for-each-ref) 2>/dev/null; }
before="$(snap)"; run >/dev/null; run --propose >/dev/null; run --recall GENERATE >/dev/null; run --min 1 >/dev/null
ok=0; [[ "$(snap)" == "$before" && ! -e "$MARK" ]] && ok=1
t AC8 "$ok" "read only: nothing in the fixture changes; the check command is not run"

# AC9
REALGIT="$(command -v git)"; mkdir -p "$TMP/shim"
cat > "$TMP/shim/git" <<SH
#!/usr/bin/env bash
for a in "\$@"; do [[ "\$a" == log ]] && exec "$REALGIT" "\$@"; done
echo "shim: refused" >&2; exit 128
SH
chmod +x "$TMP/shim/git"
les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')"
rec="$(PATH="$TMP/shim:$PATH" bash "$S" --root "$R" --recall GENERATE 2>/dev/null)"; rrc=$?
ok=0; [[ $rrc -eq 0 && "$rec" == *"L1 One."* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rrc $rec"
t AC9 "$ok" "HEAD cannot be read: the lesson with check: stays in recall, exit 0"

# AC10
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,30] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || ok=0
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qE "\"version\": *\"$ver\"" "$ROOT/$m" || ok=0
done
grep -qF "Current release: **$ver**" "$ROOT/README.md" || ok=0
sec="$(sed -n '/^### B37\. Retiring a lesson (t137)/,/^### B38/p' "$ROOT/USAGE.md")"
ent="$(sed -n '/^## 3\.5\.30 /,/^## 3\.5\.29 /p' "$ROOT/CHANGELOG.md")"
[[ "$sec" == *'check:'* && "$sec" == *COMPILED* && "$sec" == *RETIRE* && "$ent" == *t137* ]] || ok=0
t AC10 "$ok" "release $ver >= 3.5.30; USAGE.md B37 names check:, COMPILED, RETIRE; CHANGELOG names t137"

exit "$fail"
