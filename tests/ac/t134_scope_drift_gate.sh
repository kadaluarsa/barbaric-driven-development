#!/usr/bin/env bash
# AC tests for 05b t134-scope-drift-gate (frozen oracle, t89). With `- DRIFT_GATE: on` in an EDIT block of the
# envelope (HEAD or working tree: on wins), an EXECUTE accept edge with a changed path that the plan's
# `## In scope this execute` (as committed when the EXECUTE opened) does not list is refused: by the Stop hook
# (`DRIFT REFUSED` to the agent, DRIFTBLOCK logged, no autopilot continue) and by the autopilot edge gate
# (`scope gate`). A committed, signed `- DRIFT_ALLOW: <glob> …` exempts paths. hop-state.md and the two briefs files are
# never drift; a listed `VERSION` is in scope.
#   AC1  on: refused, names lib/b.txt only; DRIFTBLOCK and DRIFT logged
#   AC2  signed DRIFT_ALLOW lib/b.txt (b: lib/, c: lib/*.txt) passes; d: lib/*.md refused; e: lib/c.txt still refused
#   AC3  no setting: passes; the notice names lib/b.txt
#   AC4  on only in the working tree (b: on at HEAD, removed in the working tree): refused
#   AC5  DRIFT_ALLOW only in the working tree: refused, names lib/b.txt
#   AC6  a signed list: refused, not continued (b: with stop_hook_active too)
#   AC7  autopilot.py refuses EXECUTE a -> GENERATE b (`scope gate`, lib/b.txt); b: reverted, allowed; c: allowed by a
#        signed DRIFT_ALLOW
#   AC8  only hop-state.md and the briefs files changed: passes, none named
#   AC9  a plan committed with no In scope section: passes; b: removed in the working tree only, c: removed in a
#        commit inside the hop: refused
#   AC11 a listed VERSION is not drift
#   AC12 a signed hop-state commit inside the hop does not hide an earlier commit
#   AC13 the spec is not in the hop-open commit: refused, `could not run`
#   AC10 release 3.5.27 or later; USAGE.md has DRIFT_GATE, DRIFT_ALLOW, DRIFT REFUSED; CHANGELOG names t134
# Send-back 1 (LOOP 7/9, eight mutant survivors on guard and error paths):
#   AC7d  autopilot: the scope gate cannot run: refused, names why (6905c3b1)
#   AC13b the spec is not in the hop-open commit: --drift-block exits 2; the CLI and the agent name why (4960f131)
#   AC14  no hop base: slice_base and hop_open return None with a reason (146584d5)
#   AC15  the changed-paths query fails: --drift-block exits 2, the error names it (16b48f13, 4960f131)
#   AC16  EXECUTE 10 (b: no slice) with an unlisted path: not refused (3b9f83f8, 63785da0)
#   AC17  a reply that is not the accept edge: not refused (64a04e2e)
#   AC18  a listed bare root file the slice deletes is in scope (4cfb0d8e; Decision 3 amended)
# v2, after the critic (C1–C10, codex/gpt-6.3-astra): agent vs human text from the hook's JSON and a loop that must
# pass (C8); AC2c–AC2e, AC7c (C9); AC5 names the product path (C7); AC6b (C6); AC9b, AC9c (C3); AC11 (C1); AC12 (C5);
# AC13 (C4); AC1 also needs the DRIFT notice (C10).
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
PLAN='# spec\n\n## In scope this execute\n\n- [ ] `lib/a.txt`\n- [ ] `VERSION`\n\n## Out of scope\n\n- `lib/b.txt`\n'

envelope() {  # envelope <file> <setting lines…>
  local f="$1"; shift
  { printf '# envelope\n\n## Laws\n\nnone\n\n## Settings\n\n<EDIT>\n'
    local l; for l in "$@"; do printf '%s\n' "$l"; done
    printf '</EDIT>\n'; } > "$f"
}
# mk <dir> <list|nolist|nospec|oldspec> <committed setting lines…> — EXECUTE 05b a committed; then lib/a.txt, VERSION and
# lib/b.txt change (uncommitted). nospec: the spec is written after the hop-open commit; oldspec: no In scope list.
mk() {
  local d="$1" kind="$2"; shift 2
  rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests" "$d/lib"
  cp "$ROOT/tests/loop.sh" "$d/tests/"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n' > "$d/.gitignore"; echo a > "$d/lib/a.txt"; echo b > "$d/lib/b.txt"; echo 1.0.0 > "$d/VERSION"
  envelope "$d/docs/cascade/envelope.md" "$@"
  local ap=""; [[ "$kind" == list ]] && ap="AUTOPILOT: 05b a, 05b b"
  printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n\n<EDIT>\n%s\n</EDIT>\n' "$ap" > "$d/docs/cascade/hop-state.md"
  printf '# goal\n\n```\nGOAL_STAGE: 05b\nGOAL_SLICE: a\nVALIDATOR: true\n```\n' > "$d/docs/cascade/goal.md"
  case "$kind" in
    nospec) ;;
    oldspec) printf '# spec\n\nno plan list\n' > "$d/docs/cascade/05b-a.md" ;;
    *) printf "$PLAN" > "$d/docs/cascade/05b-a.md" ;;
  esac
  [[ -n "${SEED:-}" ]] && echo seed > "$d/$SEED"   # SEED=<name>: a root file in the hop-open commit
  printf '# briefs\n' > "$d/docs/cascade/05b-briefs.md"; printf '# archive\n' > "$d/docs/cascade/05b-briefs-archive.md"
  git -C "$d" init -q && git -C "$d" add -A && git -C "$d" commit -qm init
  [[ "$kind" == nospec ]] && printf "$PLAN" > "$d/docs/cascade/05b-a.md"
  echo changed >> "$d/lib/a.txt"; echo changed >> "$d/lib/b.txt"; echo 1.0.1 > "$d/VERSION"
}
loop() { (cd "$1" && bash tests/loop.sh >"$TMP/loop.out" 2>&1) || { echo "    loop failed in $1:"; tail -5 "$TMP/loop.out"; fail=1; }; }
OUT="$TMP/stop.json"
stop() {  # stop <dir> [active] — the Stop hook's JSON on the accept edge, saved to $OUT
  python3 - "$1" "$ACCEPT" "${2:-}" <<'PY' | (cd "$1" && python3 -B "$HOOKS/stop_guard.py") > "$OUT"
import json, sys, uuid
u = uuid.uuid4().hex
print(json.dumps({"cwd": sys.argv[1], "session_id": "s" + u, "prompt_id": "p" + u,
                  "last_assistant_message": sys.argv[2], "stop_hook_active": sys.argv[3] == "active"}))
PY
}
field() {  # field agent|human|all
  python3 - "$OUT" "$1" <<'PY'
import json, sys
raw = open(sys.argv[1]).read().strip()
d = json.loads(raw) if raw else {}
agent = (d.get("hookSpecificOutput") or {}).get("additionalContext", "") or d.get("reason", "")
human = d.get("systemMessage", "")
print({"agent": agent, "human": human, "all": raw}[sys.argv[2]])
PY
}
refused() { field agent | grep -qF 'DRIFT REFUSED'; }
passes() { ! field all | grep -qF 'DRIFT REFUSED'; }
names() { field agent | grep -qF -- "$1"; }
yn() { if "$@"; then echo 1; else echo 0; fi; }
show() { echo "    $(field all | cut -c1-400)"; }

# AC1
D="$TMP/ac1"; mk "$D" nolist '- DRIFT_GATE: on'; loop "$D"; stop "$D"
ok=0; refused && names lib/b.txt && ! names lib/a.txt && ! names VERSION \
  && grep -q 'DRIFTBLOCK' "$D/.cascade/decisions.log" && grep -q ' DRIFT ' "$D/.cascade/decisions.log" && ok=1
[[ $ok -eq 1 ]] || show
t AC1 "$ok" "on: refused naming lib/b.txt only; DRIFTBLOCK and DRIFT logged"

# AC2 family
D="$TMP/ac2"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/b.txt'; loop "$D"; stop "$D"
t AC2 "$(yn passes)" "signed DRIFT_ALLOW lib/b.txt: passes"
D="$TMP/ac2b"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/'; loop "$D"; stop "$D"
t AC2b "$(yn passes)" "signed DRIFT_ALLOW lib/ (prefix): passes"
D="$TMP/ac2c"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/*.txt'; loop "$D"; stop "$D"
t AC2c "$(yn passes)" "signed DRIFT_ALLOW lib/*.txt (glob): passes"
D="$TMP/ac2d"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/*.md'; loop "$D"; stop "$D"
ok=0; refused && names lib/b.txt && ok=1; [[ $ok -eq 1 ]] || show
t AC2d "$ok" "signed DRIFT_ALLOW lib/*.md (no match): refused naming lib/b.txt"
D="$TMP/ac2e"; mk "$D" nolist '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/b.txt'; echo c > "$D/lib/c.txt"; loop "$D"; stop "$D"
ok=0; refused && names lib/c.txt && ! names lib/b.txt && ok=1; [[ $ok -eq 1 ]] || show
t AC2e "$ok" "DRIFT_ALLOW lib/b.txt with lib/c.txt also changed: refused naming lib/c.txt, not lib/b.txt"

# AC3
D="$TMP/ac3"; mk "$D" nolist; loop "$D"; stop "$D"
ok=0; passes && field human | grep -qF 'lib/b.txt' && ok=1; [[ $ok -eq 1 ]] || show
t AC3 "$ok" "no setting: passes; the human's notice names lib/b.txt"

# AC4 / AC4b
D="$TMP/ac4"; mk "$D" nolist; envelope "$D/docs/cascade/envelope.md" '- DRIFT_GATE: on'; loop "$D"; stop "$D"
t AC4 "$(yn refused)" "on only in the working tree: refused"
D="$TMP/ac4b"; mk "$D" nolist '- DRIFT_GATE: on'; envelope "$D/docs/cascade/envelope.md"; loop "$D"; stop "$D"
t AC4b "$(yn refused)" "on at HEAD, removed in the working tree: refused"

# AC5
D="$TMP/ac5"; mk "$D" nolist '- DRIFT_GATE: on'
envelope "$D/docs/cascade/envelope.md" '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/b.txt'; loop "$D"; stop "$D"
ok=0; refused && names lib/b.txt && ok=1; [[ $ok -eq 1 ]] || show
t AC5 "$ok" "DRIFT_ALLOW only in the working tree: refused naming lib/b.txt"

# AC6 / AC6b
D="$TMP/ac6"; mk "$D" list '- DRIFT_GATE: on'; loop "$D"; stop "$D"
ok=0; refused && ! field all | grep -qF 'signed edges remain' && ok=1; [[ $ok -eq 1 ]] || show
t AC6 "$ok" "a signed list: refused, not continued"
stop "$D" active
ok=0; ! field all | grep -qF 'signed edges remain' && field human | grep -qF 'DRIFT REFUSED' && ok=1; [[ $ok -eq 1 ]] || show
t AC6b "$ok" "stop_hook_active with a signed list: not continued; the human is told DRIFT REFUSED"

# AC7 — the autopilot edge gate
edge() {  # edge <dir> — run autopilot.py for EXECUTE a -> GENERATE b; sets rc and o
  cp "$1/docs/cascade/hop-state.md" "$TMP/before"
  sed -e 's/^CURRENT_HOP: EXECUTE$/CURRENT_HOP: GENERATE/' -e 's/^CURRENT_SLICE: a$/CURRENT_SLICE: b/' "$TMP/before" > "$TMP/after"
  cp "$TMP/after" "$1/docs/cascade/hop-state.md"
  o="$(cd "$1" && python3 -B tests/lib/autopilot.py "$TMP/before" "$TMP/after" "$1" 2>&1)"; rc=$?
  cp "$TMP/before" "$1/docs/cascade/hop-state.md"
}
D="$TMP/ac7"; mk "$D" list '- DRIFT_GATE: on'; loop "$D"; edge "$D"
ok=0; [[ $rc -eq 1 && "$o" == *"scope gate"* && "$o" == *"lib/b.txt"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    $o"
t AC7 "$ok" "autopilot EXECUTE a -> GENERATE b refused: scope gate, lib/b.txt"
git -C "$D" checkout -q -- lib/b.txt; loop "$D"; edge "$D"
t AC7b "$([[ $rc -eq 0 ]] && echo 1 || { echo "    $o" >&2; echo 0; })" "lib/b.txt reverted: the autopilot edge is allowed"
D="$TMP/ac7c"; mk "$D" list '- DRIFT_GATE: on' '- DRIFT_ALLOW: lib/b.txt'; loop "$D"; edge "$D"
t AC7c "$([[ $rc -eq 0 ]] && echo 1 || { echo "    $o" >&2; echo 0; })" "a signed DRIFT_ALLOW lib/b.txt: the autopilot edge is allowed"

# AC8
D="$TMP/ac8"; mk "$D" nolist '- DRIFT_GATE: on'; git -C "$D" checkout -q -- lib VERSION
echo '<!-- note -->' >> "$D/docs/cascade/hop-state.md"
echo '- x' >> "$D/docs/cascade/05b-briefs.md"; echo '- x' >> "$D/docs/cascade/05b-briefs-archive.md"
loop "$D"; stop "$D"
ok=0; passes && ! field all | grep -qE 'hop-state\.md|05b-briefs' && ok=1; [[ $ok -eq 1 ]] || show
t AC8 "$ok" "only hop-state.md and the briefs files changed: passes, none named"

# AC9 family
D="$TMP/ac9"; mk "$D" oldspec '- DRIFT_GATE: on'
loop "$D"; stop "$D"
t AC9 "$(yn passes)" "a plan committed with no In scope section: passes"
D="$TMP/ac9b"; mk "$D" nolist '- DRIFT_GATE: on'; printf '# spec\n\nno plan list\n' > "$D/docs/cascade/05b-a.md"; loop "$D"; stop "$D"
t AC9b "$(yn refused)" "the section removed in the working tree only: refused"
D="$TMP/ac9c"; mk "$D" nolist '- DRIFT_GATE: on'; printf '# spec\n\nno plan list\n' > "$D/docs/cascade/05b-a.md"
git -C "$D" add docs/cascade/05b-a.md && git -C "$D" commit -qm "drop the list"; loop "$D"; stop "$D"
t AC9c "$(yn refused)" "the section removed in a commit inside the hop: refused"

# AC11 — a listed VERSION is in scope
D="$TMP/ac11"; mk "$D" nolist; git -C "$D" checkout -q -- lib; loop "$D"; stop "$D"
ok=0; ! field all | grep -qF 'VERSION' && ok=1; [[ $ok -eq 1 ]] || show
t AC11 "$ok" "a listed VERSION is not named in the notice"

# AC12 — a signed hop-state commit inside the hop
D="$TMP/ac12"; mk "$D" nolist '- DRIFT_GATE: on'
git -C "$D" add lib VERSION && git -C "$D" commit -qm build
echo '<!-- signed -->' >> "$D/docs/cascade/hop-state.md"; git -C "$D" commit -qam "hop-state note"
loop "$D"; stop "$D"
ok=0; refused && names lib/b.txt && ok=1; [[ $ok -eq 1 ]] || show
t AC12 "$ok" "a signed hop-state commit inside the hop does not hide lib/b.txt"

# AC13 — the spec is not in the hop-open commit
D="$TMP/ac13"; mk "$D" nospec '- DRIFT_GATE: on'; loop "$D"; stop "$D"
ok=0; refused && field agent | grep -qF 'could not run' && ok=1; [[ $ok -eq 1 ]] || show
t AC13 "$ok" "the spec is not in the hop-open commit: refused, could not run"

# Send-back 1
sedit() { sed "$1" "$2" > "$2.tmp" && mv "$2.tmp" "$2"; }   # portable in-place edit (GNU and BSD sed)
gate() {  # gate <dir> — the CLI on the slice's spec; sets rc and err
  err="$(cd "$1" && python3 -B tests/lib/watchdog.py "$1" --drift-block docs/cascade/05b-a.md 2>&1 >/dev/null)"; rc=$?
}
# AC14 — slice_base says why it has no base
D="$TMP/ac14"; mk "$D" nolist '- DRIFT_GATE: on'; git -C "$D" rm -q --cached docs/cascade/hop-state.md; git -C "$D" commit -qm "untrack hop-state"
o="$(cd "$D" && python3 -B -c 'import sys; sys.path.insert(0, "tests/lib"); from affected import slice_base, hop_open; b, w = slice_base("."); h, v = hop_open("."); print(b is None and bool(w) and h is None and bool(v), w)')"
ok=0; [[ "$o" == True* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    $o"
t AC14 "$ok" "no hop base: slice_base and hop_open return None and say why"
# AC15 — the changed-paths query fails
D="$TMP/ac15"; mk "$D" nolist '- DRIFT_GATE: on'; echo junk > "$D/.git/index"; gate "$D"
ok=0; [[ $rc -eq 2 && "$err" == "error: changed paths cannot be read (git diff failed"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $err"
t AC15 "$ok" "the changed-paths query fails: --drift-block exits 2, error names it"
# AC13b — the reason reaches the CLI and the agent
D="$TMP/ac13b"; mk "$D" nospec '- DRIFT_GATE: on'; gate "$D"
ok=0; [[ $rc -eq 2 && "$err" == "error: docs/cascade/05b-a.md is not in the hop-open commit"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $err"
loop "$D"; stop "$D"; field agent | grep -qF 'docs/cascade/05b-a.md is not in the hop-open commit' || { ok=0; show; }
t AC13b "$ok" "the spec is not in the hop-open commit: exit 2; the CLI and the agent name why"
# AC16 — stage 10 is never gated
D="$TMP/ac16"; mk "$D" nolist '- DRIFT_GATE: on'
sedit 's/^CURRENT_STAGE: 05b$/CURRENT_STAGE: 10/' "$D/docs/cascade/hop-state.md"; git -C "$D" commit -qm "stage 10" -- docs/cascade/hop-state.md
stop "$D"; t AC16 "$(yn passes)" "EXECUTE 10 with a changed unlisted path: not refused"
# AC16b — no slice is never gated
D="$TMP/ac16b"; mk "$D" nolist '- DRIFT_GATE: on'
sedit 's/^CURRENT_SLICE: a$/CURRENT_SLICE: /' "$D/docs/cascade/hop-state.md"; git -C "$D" commit -qm "no slice" -- docs/cascade/hop-state.md
stop "$D"; t AC16b "$(yn passes)" "EXECUTE 05b with no slice: not refused"
# AC17 — only the accept edge is gated
D="$TMP/ac17"; mk "$D" nolist '- DRIFT_GATE: on'; loop "$D"; ACCEPT="Done. STITCH NEEDED: review spec+plan for stage 05b." stop "$D"
t AC17 "$(yn passes)" "a reply that is not the accept edge: not refused"
# AC7d — the autopilot gate refuses when the scope gate cannot run
D="$TMP/ac7d"; mk "$D" list '- DRIFT_GATE: on'; git -C "$D" checkout -q -- lib/b.txt
git -C "$D" rm -q --cached docs/cascade/05b-a.md; git -C "$D" commit -q --amend -m init; loop "$D"; edge "$D"
ok=0; [[ $rc -eq 1 && "$o" == *"scope gate could not run"* && "$o" == *"not in the hop-open commit"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    $o"
t AC7d "$ok" "autopilot: the scope gate cannot run: refused, names why"
# AC18 — a listed bare root file the slice deletes is in scope
D="$TMP/ac18"; SEED=NOTES PLAN='# spec\n\n## In scope this execute\n\n- [ ] `lib/a.txt`\n- [ ] `VERSION`\n- [ ] `NOTES` (deleted)\n' mk "$D" nolist '- DRIFT_GATE: on'
git -C "$D" checkout -q -- lib/b.txt; rm "$D/NOTES"; loop "$D"; stop "$D"
t AC18 "$(yn passes)" "a listed bare root file the slice deletes: not refused"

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
