#!/usr/bin/env bash
# AC tests for 05b t134-scope-drift-gate (frozen oracle, t89). With `- DRIFT_GATE: on` in an EDIT block of the
# envelope (HEAD or working tree: on wins), an EXECUTE accept edge with a changed path the plan's
# `## In scope this execute` does not list is refused: by the Stop hook (`DRIFT REFUSED`, DRIFTBLOCK logged, before the
# autopilot branch) and by the autopilot edge gate (`scope gate`). A committed, signed `- DRIFT_ALLOW: <glob> …`
# (HEAD and working tree agree) exempts paths. hop-state.md and the two briefs files are never drift.
#   AC1  on, no list: DRIFT REFUSED names lib/b.txt; decisions.log has DRIFTBLOCK
#   AC2  on + signed DRIFT_ALLOW: lib/b.txt (AC2b lib/): no refusal
#   AC3  no setting: no refusal; the t84 notice still names lib/b.txt
#   AC4  on only in the working tree (AC4b on at HEAD, removed in the working tree): refused
#   AC5  on + DRIFT_ALLOW only in the working tree: refused
#   AC6  on + a signed list: refused, not continued
#   AC7  on + a signed list: autopilot.py refuses EXECUTE a -> GENERATE b naming `scope gate` and lib/b.txt; allows it
#        once lib/b.txt is reverted
#   AC8  only hop-state.md and the briefs files changed: no refusal, the notice names none of them
#   AC9  on, a plan with no In scope section: no refusal
#   AC10 release 3.5.27 or later; USAGE.md has DRIFT_GATE, DRIFT_ALLOW, DRIFT REFUSED; CHANGELOG names t134
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_HUMAN BDD_LOOP_LOCKED BDD_WATCHDOG_PASSES BDD_AUTOPILOT_MINUTES \
      CASCADE_GATE_HOP CASCADE_GATE_ROOT PLUGIN_ROOT BDD_HOOK_HOST CLAUDE_PLUGIN_ROOT BDD_LOOP_PASSED BDD_LOOP_ROOT
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export DSHARP_CACHE=off BDD_LOOP_RUNNER=shell BDD_LOOP_CACHE=off
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
HOOKS="$ROOT/.claude/hooks"
ACCEPT="STITCH NEEDED: accept execute for stage 05b, or send back."

envelope() {  # envelope <file> <setting lines…> — the t84 envelope plus one EDIT block
  local f="$1"; shift
  { printf '# envelope\n\n## Laws\n\nnone\n\n## Settings\n\n<EDIT>\n'
    local l; for l in "$@"; do printf '%s\n' "$l"; done
    printf '</EDIT>\n'; } > "$f"
}
# mk <dir> <list|nolist> <committed setting lines…> — EXECUTE 05b a, committed; then lib/a.txt and lib/b.txt change
mk() {
  local d="$1" kind="$2"; shift 2
  rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests" "$d/lib"
  cp "$ROOT/tests/loop.sh" "$d/tests/"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n' > "$d/.gitignore"; echo a > "$d/lib/a.txt"; echo b > "$d/lib/b.txt"
  envelope "$d/docs/cascade/envelope.md" "$@"
  local ap=""; [[ "$kind" == list ]] && ap="AUTOPILOT: 05b a, 05b b"
  printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n\n<EDIT>\n%s\n</EDIT>\n' "$ap" > "$d/docs/cascade/hop-state.md"
  printf '# goal\n\n```\nGOAL_STAGE: 05b\nGOAL_SLICE: a\nVALIDATOR: true\n```\n' > "$d/docs/cascade/goal.md"
  printf '# spec\n\n## In scope this execute\n\n- [ ] `lib/a.txt`\n\n## Out of scope\n\n- `lib/b.txt`\n' > "$d/docs/cascade/05b-a.md"
  printf '# briefs\n' > "$d/docs/cascade/05b-briefs.md"; printf '# archive\n' > "$d/docs/cascade/05b-briefs-archive.md"
  git -C "$d" init -q && git -C "$d" add -A && git -C "$d" commit -qm init
  echo changed >> "$d/lib/a.txt"; echo changed >> "$d/lib/b.txt"
}
loop() { (cd "$1" && bash tests/loop.sh >/dev/null 2>&1); }
stop() {  # stop <dir> <message> — the Stop hook's JSON output
  python3 - "$1" "$2" <<'PY' | (cd "$1" && python3 -B "$HOOKS/stop_guard.py")
import json, sys, uuid
u = uuid.uuid4().hex
print(json.dumps({"cwd": sys.argv[1], "session_id": "s" + u, "prompt_id": "p" + u,
                  "last_assistant_message": sys.argv[2], "stop_hook_active": False}))
PY
}
refused() { [[ "$1" == *"DRIFT REFUSED"* ]]; }
yes() { "$@" && echo 1 || echo 0; }

# AC1
D="$TMP/ac1"; mk "$D" nolist '- DRIFT_GATE: on'; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC1 "$( refused "$s" && [[ "$s" == *"lib/b.txt"* ]] && grep -q 'DRIFTBLOCK' "$D/.cascade/decisions.log" 2>/dev/null && echo 1 || echo 0)" \
  "on: DRIFT REFUSED names lib/b.txt; decisions.log has DRIFTBLOCK"
[[ "$s" == *"lib/a.txt"* ]] && t AC1b 0 "the refusal must not name the in-scope lib/a.txt" || t AC1b 1 "the refusal does not name the in-scope lib/a.txt"

# AC2 / AC2b
D="$TMP/ac2"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/b.txt VERSION'; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC2 "$( ! refused "$s" && echo 1 || echo 0)" "on + signed DRIFT_ALLOW: lib/b.txt: no refusal"
D="$TMP/ac2b"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/'; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC2b "$( ! refused "$s" && echo 1 || echo 0)" "on + signed DRIFT_ALLOW: lib/ (a prefix): no refusal"

# AC3
D="$TMP/ac3"; mk "$D" nolist; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC3 "$( ! refused "$s" && [[ "$s" == *"scope: 1 changed path(s) the plan does not list: lib/b.txt"* ]] && echo 1 || echo 0)" \
  "no setting: no refusal; the t84 notice still names lib/b.txt"

# AC4 / AC4b
D="$TMP/ac4"; mk "$D" nolist; envelope "$D/docs/cascade/envelope.md" '- DRIFT_GATE: on'; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC4 "$( refused "$s" && echo 1 || echo 0)" "on only in the working tree: refused (on wins)"
D="$TMP/ac4b"; mk "$D" nolist '- DRIFT_GATE: on'; envelope "$D/docs/cascade/envelope.md"; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC4b "$( refused "$s" && echo 1 || echo 0)" "on at HEAD, removed in the working tree: refused"

# AC5
D="$TMP/ac5"; mk "$D" nolist '- DRIFT_GATE: on'
envelope "$D/docs/cascade/envelope.md" '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/b.txt'; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC5 "$( refused "$s" && echo 1 || echo 0)" "an unsigned (working tree only) DRIFT_ALLOW is ignored: refused"

# AC6
D="$TMP/ac6"; mk "$D" list '- DRIFT_GATE: on'; loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC6 "$( refused "$s" && [[ "$s" != *"signed edges remain"* ]] && echo 1 || echo 0)" \
  "on + a signed list: refused, autopilot does not continue"

# AC7 — the autopilot edge gate
D="$TMP/ac7"; mk "$D" list '- DRIFT_GATE: on'; loop "$D"
cp "$D/docs/cascade/hop-state.md" "$TMP/before7"
sed -e 's/^CURRENT_HOP: EXECUTE$/CURRENT_HOP: GENERATE/' -e 's/^CURRENT_SLICE: a$/CURRENT_SLICE: b/' "$TMP/before7" > "$TMP/after7"
cp "$TMP/after7" "$D/docs/cascade/hop-state.md"
o="$(cd "$D" && python3 -B tests/lib/autopilot.py "$TMP/before7" "$TMP/after7" "$D" 2>&1)"; rc=$?
t AC7 "$([[ $rc -eq 1 && "$o" == *"scope gate"* && "$o" == *"lib/b.txt"* ]] && echo 1 || echo 0)" \
  "autopilot EXECUTE a -> GENERATE b refuses: scope gate, lib/b.txt"
[[ $rc -eq 1 && "$o" == *"scope gate"* ]] || echo "    $o"
cp "$TMP/before7" "$D/docs/cascade/hop-state.md"; git -C "$D" checkout -q -- lib/b.txt; loop "$D"
cp "$TMP/after7" "$D/docs/cascade/hop-state.md"
o="$(cd "$D" && python3 -B tests/lib/autopilot.py "$TMP/before7" "$TMP/after7" "$D" 2>&1)"; rc=$?
t AC7b "$([[ $rc -eq 0 ]] && echo 1 || echo 0)" "with lib/b.txt reverted the autopilot edge is allowed"
[[ $rc -eq 0 ]] || echo "    $o"

# AC8 — files the edge machinery writes are never drift
D="$TMP/ac8"; mk "$D" nolist '- DRIFT_GATE: on'; git -C "$D" checkout -q -- lib/b.txt
echo '<!-- note -->' >> "$D/docs/cascade/hop-state.md"
echo '- x' >> "$D/docs/cascade/05b-briefs.md"; echo '- x' >> "$D/docs/cascade/05b-briefs-archive.md"
loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC8 "$( ! refused "$s" && [[ "$s" != *"hop-state.md"* && "$s" != *"05b-briefs"* ]] && echo 1 || echo 0)" \
  "hop-state.md and the briefs files: no refusal, the notice names none of them"

# AC9
D="$TMP/ac9"; mk "$D" nolist '- DRIFT_GATE: on'; printf '# spec\n\nno plan list\n' > "$D/docs/cascade/05b-a.md"
loop "$D"; s="$(stop "$D" "$ACCEPT")"
t AC9 "$( ! refused "$s" && echo 1 || echo 0)" "on, no In scope section: no refusal"

# AC10
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,27] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || ok=0
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qF "\"$ver\"" "$ROOT/$m" || ok=0
done
grep -qF "**$ver**" "$ROOT/README.md" || ok=0
t AC10 "$ok" "release $ver >= 3.5.27 in VERSION, the three manifests and README"
ok=0
grep -qF 'DRIFT_GATE' "$ROOT/USAGE.md" && grep -qF 'DRIFT_ALLOW' "$ROOT/USAGE.md" && grep -qF 'DRIFT REFUSED' "$ROOT/USAGE.md" \
  && grep -q 't134' "$ROOT/CHANGELOG.md" && ok=1
t AC10b "$ok" "USAGE.md names DRIFT_GATE, DRIFT_ALLOW and DRIFT REFUSED; CHANGELOG.md names t134"

exit "$fail"
