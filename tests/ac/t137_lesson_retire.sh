#!/usr/bin/env bash
# AC tests for 05b t137-lesson-retire (frozen oracle, t89). A human-signed lesson may end with `| check: <command>`.
# tests/patterns.sh marks it COMPILED when the command's path is a regular file at HEAD; --recall leaves a COMPILED
# lesson out; a COMPILED lesson never escalates; --propose prints `RETIRE L<n>` for a COMPILED lesson with no event in
# its scope since the commit that signed its check: field (with a readable log and 3+ scope hops since), then
# `RETIRES: k`. The script runs no check and edits nothing. The rules live in tests/lib/escalate.py.
#   AC1  check: committed: the report line ends COMPILED, with the numbers of the same events without check:
#   AC2  --recall GENERATE: the COMPILED lesson is absent; a lesson of the same scope without check: is there
#   AC3  check: a missing file, a working-tree-only file, a directory: in recall (the sentence only), the mark kept,
#        the report line adds `check: <path> not in the tree`; b: a committed dangling symbolic link: the same
#   AC4  --propose: RETIRE L2 since the commit that signed its field (not the file's first commit, not a later edit;
#        an EXECUTE-hop event is out of scope); none for L1 (an event after) or L10 (1 scope hop after); RETIRES: 1;
#        no RETIRE without --propose; b: no decisions log: RETIRES: 0
#   AC5  an escalating lesson with a committed check: no ESCALATE, no BRIEF; the same lesson without check: has both
#   AC6  malformed: `check:` empty, `check: bash`, an absolute path, a `..` part; a 150-character do: with a check: is
#        not malformed
#   AC7  check: python3 -B tests/lib/x.py --flag takes tests/lib/x.py: COMPILED
#   AC8  read only, run from the fixture: no file or git state changes after every mode; a check that writes a marker
#        is not run
#   AC9  git calls other than `log` fail: the lesson with check: stays in recall; exit 0
#   AC10 release 3.5.30 or later in VERSION, the manifests, README (and its release list); USAGE.md B37, B24/B25 name
#        B37, B29 names COMPILED; the lessons.md header names check:; CHANGELOG's 3.5.30 entry names t137
# v2, after the critic (C1–C10, codex/gpt-6.3-astra): the signing commit (C1, C6), the evidence rule (C4), AC3b (C8),
# AC4b (C4), brief identities (C7), runs from the fixture (C9), AC9 named for what it is (C3), AC10 widened (C10).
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
R="$TMP/r"; mkdir -p "$R/docs/cascade" "$R/.cascade" "$R/tests/ac" "$R/tests/lib"
LES="$R/docs/cascade/lessons.md"
L() { printf 'LESSON L%s: c%s V "the event" | scope: GENERATE | since: 2026-02-05 | do: %s' "$1" "$2" "$3"; }
les() { { printf '# Lessons\n\n'; printf '%s\n' "$@"; } > "$LES"; }

# ---------- fixture: GENERATE hops 2026-02-01..12, an EXECUTE hop 2026-02-13; checks and lessons on known days ------
git -C "$R" init -q
at() { git -C "$R" add -A; GIT_AUTHOR_DATE="$1" GIT_COMMITTER_DATE="$1" git -C "$R" commit -qm "$2"; }
for d in $(seq 1 13); do
  dd="$(printf '%02d' "$d")"; hop=GENERATE; [[ $d -eq 13 ]] && hop=EXECUTE
  printf 'CURRENT_HOP: %s\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s%s\n' "$hop" "$d" > "$R/docs/cascade/hop-state.md"
  at "2026-02-${dd}T00:00:00Z" "hop $d"
  case "$d" in
    2) printf 'print(1)\n' > "$R/tests/lib/x.py"; printf '#!/bin/sh\nexit 0\n' > "$R/tests/ac/chk2.sh"
       ln -s nowhere.sh "$R/tests/ac/link.sh"; at "2026-02-02T05:00:00Z" "x.py, chk2, link" ;;
    3) printf '#!/bin/sh\ntouch "%s"\n' "$MARK" > "$R/tests/ac/chk1.sh"; at "2026-02-03T05:00:00Z" "chk1"
       les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 2 2 'Two.')" "$(L 10 10 'Ten.')"
       at "2026-02-03T06:00:00Z" "lessons" ;;
    8) les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 2 2 'Two. | check: bash tests/ac/chk2.sh')" "$(L 10 10 'Ten.')"
       at "2026-02-08T12:00:00Z" "L2 check"; H8="$(git -C "$R" rev-parse --short HEAD)" ;;
    9) les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 2 2 'Two, edited. | check: bash tests/ac/chk2.sh')" "$(L 10 10 'Ten.')"
       at "2026-02-09T12:00:00Z" "L2 edited" ;;
    11) les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')" "$(L 2 2 'Two, edited. | check: bash tests/ac/chk2.sh')" \
            "$(L 10 10 'Ten. | check: bash tests/ac/chk2.sh')"
        at "2026-02-11T12:00:00Z" "L10 check" ;;
  esac
done
printf '#!/bin/sh\nexit 0\n' > "$R/tests/ac/wt.sh"   # in the working tree only
python3 - "$R/.cascade/decisions.log" <<'PY'
import sys
E = {"c1": [1, 2, 10], "c2": [1, 2, 8, 13], "c3": [1, 2, 10], "c4": [1, 2, 10], "c5": [1, 2, 10], "c6": [1, 2, 10],
     "c7": [1, 9, 10], "c8": [1, 9, 10], "c9": [1, 2, 10], "c10": [1, 2], "c11": [1, 2, 10]}
rows = []
for a, days in E.items():
    for i, d in enumerate(days):
        rows.append((f"2026-02-{d:02d}T10:{i:02d}:{len(rows) % 60:02d}Z", a))
rows.sort()
with open(sys.argv[1], "w") as f:
    for ts, a in rows:
        f.write(f"{ts}  {a:<11} V       the event  src=agent\n")
PY
run() { (cd "$R" && bash "$S" --root "$R" "$@" 2>&1); }
line_of() { printf '%s\n' "$1" | grep "^LESSON L$2 "; }
nums() { sed -E 's/^LESSON L[0-9]+  c[0-9]+ V  //; s/  (COMPILED|WORKING|NOT WORKING|SETTLED|NEW|NO MATCH)(  .*)?$//'; }

# AC4 first, on the committed lessons.md
prop="$(run --propose)"; plain="$(run)"
ok=0
printf '%s\n' "$prop" | grep -qxF "RETIRE L2  check: tests/ac/chk2.sh since 2026-02-08 ($H8)  no event after it — a human may delete the line from docs/cascade/lessons.md" \
  && ! printf '%s\n' "$prop" | grep -qE '^RETIRE L(1|10) ' && printf '%s\n' "$prop" | grep -qxF 'RETIRES: 1' \
  && ! printf '%s\n' "$plain" | grep -q '^RETIRE' && [[ "$(printf '%s\n' "$prop" | tail -1)" == "PATTERNS: "* ]] && ok=1
[[ $ok -eq 1 ]] || { echo "    want since 2026-02-08 ($H8)"; printf '%s\n' "$prop" | grep -E '^(RETIRE|LESSON)' | sed 's/^/    /'; }
t AC4 "$ok" "--propose: RETIRE L2 since the signing commit; none for L1 (an event after) or L10 (too few hops); RETIRES: 1"
mv "$R/.cascade/decisions.log" "$TMP/log"; p0="$(run --propose)"; mv "$TMP/log" "$R/.cascade/decisions.log"
ok=0; printf '%s\n' "$p0" | grep -qxF 'RETIRES: 0' && ! printf '%s\n' "$p0" | grep -q '^RETIRE L' && ok=1
[[ $ok -eq 1 ]] || printf '%s\n' "$p0" | grep -E '^RETIRE' | sed 's/^/    /'
t AC4b "$ok" "no decisions log: RETIRES: 0"

# AC8 — read only, from the fixture directory
snap() { (cd "$R" && find . -path ./.git -prune -o -print | sort | while read -r f; do
            if [[ -L "$f" ]]; then echo "$f -> $(readlink "$f")"; elif [[ -f "$f" ]]; then shasum "$f"; else echo "$f/"; fi
          done; git -C "$R" rev-parse HEAD; git -C "$R" status --porcelain; git -C "$R" for-each-ref) 2>/dev/null; }
before="$(snap)"; run >/dev/null; run --propose >/dev/null; run --recall GENERATE >/dev/null; run --min 1 >/dev/null
ok=0; [[ "$(snap)" == "$before" && ! -e "$MARK" ]] && ok=1
t AC8 "$ok" "read only, run from the fixture: nothing changes; the check command is not run"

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
notcompiled() {  # notcompiled <ac> <label>, SPEC=("<id> <path> <sentence>"…): in recall, mark kept, not in the tree
  local ac="$1" label="$2" ok=1 x lines=()
  for x in "${SPEC[@]}"; do set -- $x; lines+=("$(L "$1" "$1" "${*:3} | check: bash $2")"); done
  les "${lines[@]}"; local out rec; out="$(run)"; rec="$(run --recall GENERATE)"
  for x in "${SPEC[@]}"; do
    set -- $x
    local l; l="$(line_of "$out" "$1")"
    [[ "$l" == *"  $mark3  check: $2 not in the tree" ]] || { ok=0; echo "    $l"; }
    [[ "$rec" == *"L$1 ${*:3}"* ]] || { ok=0; echo "    recall: $rec"; }
  done
  [[ "$rec" != *"check:"* ]] || { ok=0; echo "    recall holds check: $rec"; }
  t "$ac" "$ok" "$label"
}
SPEC=("4 tests/ac/missing.sh Four." "5 tests/ac/wt.sh Five." "6 tests/ac Six.")
notcompiled AC3 "a missing, a working-tree-only and a directory check: in recall (the sentence only), the mark kept, not in the tree"
SPEC=("11 tests/ac/link.sh Eleven.")
notcompiled AC3b "a committed dangling symbolic link: in recall, the mark kept, not in the tree"

# AC5
les "$(L 7 7 'Seven. | check: bash tests/ac/chk1.sh')" "$(L 8 8 'Eight.')"
out="$(run)"; prop="$(run --propose)"
ok=0; printf '%s\n' "$out" | grep -q '^ESCALATE L8 ' && ! printf '%s\n' "$out" | grep -q '^ESCALATE L7 ' \
  && printf '%s\n' "$prop" | grep -q '^BRIEF  - lesson-l8-check: ' && ! printf '%s\n' "$prop" | grep -q 'lesson-l7-check' \
  && printf '%s\n' "$prop" | grep -qxF 'BRIEFS: 1' && ok=1
[[ $ok -eq 1 ]] || printf '%s\n' "$prop" | grep -E '^(ESCALATE|BRIEF)' | cut -c1-120 | sed 's/^/    /'
t AC5 "$ok" "a COMPILED lesson does not escalate and gets no BRIEF; the same lesson without check: gets both"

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
printf '%s\n' "$out" | grep -qxF 'LESSONS: 1 signed, 4 malformed' || { ok=0; printf '%s\n' "$out" | grep '^LESSON' | cut -c1-120 | sed 's/^/    /'; }
t AC6 "$ok" "malformed: empty, interpreter only, absolute, ..; a 150-character do: with a check: is fine"

# AC7
les "$(L 9 9 'Nine. | check: python3 -B tests/lib/x.py --flag')"; out="$(run)"
ok=0; line_of "$out" 9 | grep -q '  COMPILED$' && ok=1; [[ $ok -eq 1 ]] || echo "    $(line_of "$out" 9)"
t AC7 "$ok" "check: python3 -B tests/lib/x.py --flag: COMPILED"

# AC9
REALGIT="$(command -v git)"; mkdir -p "$TMP/shim"
cat > "$TMP/shim/git" <<SH
#!/usr/bin/env bash
for a in "\$@"; do [[ "\$a" == log ]] && exec "$REALGIT" "\$@"; done
echo "shim: refused" >&2; exit 128
SH
chmod +x "$TMP/shim/git"
les "$(L 1 1 'One. | check: bash tests/ac/chk1.sh')"
rec="$(cd "$R" && PATH="$TMP/shim:$PATH" bash "$S" --root "$R" --recall GENERATE 2>/dev/null)"; rrc=$?
ok=0; [[ $rrc -eq 0 && "$rec" == *"L1 One."* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rrc $rec"
t AC9 "$ok" "git calls other than log fail: the lesson with check: stays in recall, exit 0"

# AC10
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,30] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || { ok=0; echo "    VERSION $ver"; }
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qE "\"version\": *\"$ver\"" "$ROOT/$m" || { ok=0; echo "    $m"; }
done
grep -qF "Current release: **$ver**" "$ROOT/README.md" && grep -qF 't137 in 3.5.30' "$ROOT/README.md" || { ok=0; echo "    README"; }
sec() { sed -n "/^### $1\\. /,/^### /p" "$ROOT/USAGE.md" | sed '$d'; }
b37="$(sec B37)"; [[ "$b37" == *'### B37. Retiring a lesson (t137)'* && "$b37" == *'check:'* && "$b37" == *COMPILED* && "$b37" == *RETIRE* ]] \
  || { ok=0; echo "    USAGE B37"; }
[[ "$(sec B24)" == *B37* && "$(sec B25)" == *B37* && "$(sec B29)" == *COMPILED* ]] || { ok=0; echo "    USAGE B24/B25/B29"; }
sed -n '1,/^LESSON /p' "$ROOT/docs/cascade/lessons.md" | grep -v '^LESSON ' | grep -qF 'check:' || { ok=0; echo "    lessons.md header"; }
ent="$(sed -n '/^## 3\.5\.30 /,/^## 3\.5\.29 /p' "$ROOT/CHANGELOG.md")"; [[ "$ent" == *t137* ]] || { ok=0; echo "    CHANGELOG"; }
t AC10 "$ok" "release $ver >= 3.5.30 (README list too); USAGE.md B37, B24/B25 -> B37, B29 COMPILED; lessons.md header; CHANGELOG"

exit "$fail"
