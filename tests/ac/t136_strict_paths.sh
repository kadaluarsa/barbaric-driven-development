#!/usr/bin/env bash
# AC tests for 05b t136-strict-paths (frozen oracle, t89). A human-signed `- STRICT_PATHS: <glob> …` line in an EDIT
# block of the envelope names paths a human must review. When the diff of an EXECUTE hop (since affected.slice_base)
# touches one, autopilot does not take the accept edge: the edge gate (tests/lib/autopilot.py) refuses with
# `strict path <path> — a human takes this edge`, and the Stop hook does not continue the run: it tells the human
# `AUTOPILOT HALT: strict path <path> — a human takes this edge` and logs STRICT. The paths come from the diff
# (tests/lib/watchdog.py --strict), never from the agent. No line, or a hop with no signed list: no change.
#   AC1  Stop hook, signed list, .githooks/** and .githooks/pre-commit changed: no continue; the human reads the halt
#        naming .githooks/pre-commit (not lib/a.txt); the agent is told to halt; STRICT logged
#   AC2  autopilot.py EXECUTE a -> GENERATE b: refused, `strict path .githooks/pre-commit — a human takes this edge`
#   AC3  the diff is outside the list (only lib/a.txt): the edge is allowed; the Stop hook continues
#   AC4  no STRICT_PATHS line: allowed; continues; no STRICT text
#   AC5  the line only in the working tree: refused (it only adds a human edge); b: at HEAD, removed in the working
#        tree: refused
#   AC6  the glob forms: a prefix `lib/`, an exact path `lib/b.txt`, a `*` glob `docs/cascade/laws/*.md`: each refused
#        and names its path; c: `lib/*.md` (no match) allowed
#   AC7  no signed list (a manual hop): the Stop hook prints no STRICT and no halt on the accept edge
#   AC8  the strict path changed in a commit inside the hop, the working tree clean: refused
#   AC9  watchdog.py --strict cannot read the diff: exit 2 and `error:`; the Stop hook halts with `could not be
#        checked`; b: hop-state.md in no commit (no hop base): `no slice base`
#   AC10 STRICT_PATHS docs/cascade/** and only the edge machinery's files changed (hop-state, goal): allowed
#   AC11 two strict paths changed: the reason names both
#   AC12 release 3.5.29 or later in VERSION, the manifests' "version" and README's "Current release"; b: USAGE.md has
#        `### B36. Strict paths (t136)`, STRICT_PATHS, `.githooks/**` and the halt; CHANGELOG's 3.5.29 entry names t136
# v2, after the critic (C1–C8, codex/gpt-6.3-astra):
#   AC4b a template line ({{) and a line outside the EDIT block do not count (C6)
#   AC5c HEAD and the working tree each name a different changed path: both are named (C6)
#   AC7  also: the hook exits 0 and its output is empty or valid JSON (C7)
#   AC8b an untracked file under a strict glob, with a space and a non-ASCII letter in its name: named (C2, C6)
#   AC8c the strict path changed in EXECUTE 1, then a send-back and EXECUTE 2: still refused (C6)
#   AC9c the edge gate itself: the check cannot run: refused, `strict paths could not be checked` (C4)
#   AC13 a staged change to a strict path that the working tree hides: refused (C1)
#   AC15 EXECUTE 10 with a signed list: the Stop hook halts on a strict path too (C5)
# v3, send-back 1 (EXECUTE 1: six mutant survivors):
#   AC9d a repository with no commit: --strict exits 2 and names `HEAD cannot be read` (41f75088)
#   AC9e `git show HEAD:docs/cascade/envelope.md` fails while the file is at HEAD: exit 2, `at HEAD cannot be read`
#        (202c7bca)
#   AC9f the first-parent history that slice_base walks cannot be read, after a send-back whose EXECUTE 1 changed the
#        strict path: exit 2, `cannot be read` — never the newer base, which hides that change (453d670d)
#   AC9g tests/lib/watchdog.py is missing on the accept edge of a signed run: the Stop hook halts, could not be checked
#        (63785da0)
#   AC16 watchdog.py <root> --strict <extra> and <root> --nosuch: usage, exit 64, nothing on stdout (32c08145)
#   AC17 a reply with no accept edge on EXECUTE, and the accept text on a GENERATE hop: no STRICT (64a04e2e)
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
REASON='strict path .githooks/pre-commit — a human takes this edge'

envelope() {  # envelope <file> <setting lines…>
  local f="$1"; shift
  { printf '# envelope\n\n## Laws\n\nnone\n\n## Settings\n\n<EDIT>\n'
    local l; for l in "$@"; do printf '%s\n' "$l"; done
    printf '</EDIT>\n'; } > "$f"
}
# mk <dir> <list|nolist> <committed setting lines…> — EXECUTE 05b a committed (the hop-open commit); then lib/a.txt and
# .githooks/pre-commit change (uncommitted). NOGH=1: .githooks/pre-commit does not change.
mk() {
  local d="$1" kind="$2"; shift 2
  rm -rf "$d"; mkdir -p "$d/docs/cascade/laws" "$d/tests" "$d/lib" "$d/.githooks"
  cp "$ROOT/tests/loop.sh" "$d/tests/"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n' > "$d/.gitignore"; echo a > "$d/lib/a.txt"; echo b > "$d/lib/b.txt"
  printf '#!/bin/sh\nexit 0\n' > "$d/.githooks/pre-commit"; printf '# shard\n' > "$d/docs/cascade/laws/x.md"
  envelope "$d/docs/cascade/envelope.md" "$@"
  local ap=""; [[ "$kind" == list ]] && ap="AUTOPILOT: 05b a, 05b b"
  printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n\n<EDIT>\n%s\n</EDIT>\n' "$ap" > "$d/docs/cascade/hop-state.md"
  printf '# goal\n\n```\nGOAL_STAGE: 05b\nGOAL_SLICE: a\nVALIDATOR: true\n```\n' > "$d/docs/cascade/goal.md"
  printf '# spec\n\n## In scope this execute\n\n- [ ] `lib/a.txt`\n' > "$d/docs/cascade/05b-a.md"
  printf '# briefs\n' > "$d/docs/cascade/05b-briefs.md"
  git -C "$d" init -q && git -C "$d" add -A && git -C "$d" commit -qm init
  echo changed >> "$d/lib/a.txt"
  [[ -n "${NOGH:-}" ]] || echo '# changed' >> "$d/.githooks/pre-commit"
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
  hrc=${PIPESTATUS[1]}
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
halted() { field human | grep -qF "AUTOPILOT HALT: $1" && field agent | grep -qF 'STRICT PATH' \
             && ! field agent | grep -qF 'AUTOPILOT: signed edges remain'; }
continued() { field agent | grep -qF 'AUTOPILOT: signed edges remain' && ! field all | grep -qF 'STRICT'; }
show() { echo "    $(field all | cut -c1-400)"; }
edge() {  # edge <dir> — run autopilot.py for EXECUTE a -> GENERATE b; sets rc and o
  cp "$1/docs/cascade/hop-state.md" "$TMP/before"
  sed -e 's/^CURRENT_HOP: EXECUTE$/CURRENT_HOP: GENERATE/' -e 's/^CURRENT_SLICE: a$/CURRENT_SLICE: b/' "$TMP/before" > "$TMP/after"
  cp "$TMP/after" "$1/docs/cascade/hop-state.md"
  o="$(cd "$1" && python3 -B tests/lib/autopilot.py "$TMP/before" "$TMP/after" "$1" 2>&1)"; rc=$?
  cp "$TMP/before" "$1/docs/cascade/hop-state.md"
}
refused() { [[ $rc -ne 0 && "$o" == *"$1"* ]]; }
yn() { if "$@"; then echo 1; else echo 0; fi; }

# AC1
D="$TMP/ac1"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"; stop "$D"
ok=0; halted "$REASON" && ! field human | grep -qF 'lib/a.txt' && grep -q ' STRICT ' "$D/.cascade/decisions.log" && ok=1
[[ $ok -eq 1 ]] || show
t AC1 "$ok" "Stop hook: .githooks/pre-commit changed: no continue; the human reads the halt naming it; STRICT logged"

# AC2
edge "$D"; ok=0; refused "$REASON" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC2 "$ok" "autopilot EXECUTE a -> GENERATE b refused: $REASON"

# AC3
D="$TMP/ac3"; NOGH=1 mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"; stop "$D"
ok=0; continued && ok=1; [[ $ok -eq 1 ]] || show
edge "$D"; [[ $rc -eq 0 ]] || { ok=0; echo "    rc=$rc $o"; }
t AC3 "$ok" "the diff is outside the list: the Stop hook continues and the edge is allowed"

# AC4
D="$TMP/ac4"; mk "$D" list; loop "$D"; stop "$D"
ok=0; continued && ok=1; [[ $ok -eq 1 ]] || show
edge "$D"; [[ $rc -eq 0 ]] || { ok=0; echo "    rc=$rc $o"; }
t AC4 "$ok" "no STRICT_PATHS line: continues, allowed, no STRICT text"
D="$TMP/ac4b"; mk "$D" list '- STRICT_PATHS: {{paths}} .githooks/**'
printf '\n- STRICT_PATHS: .githooks/**\n' >> "$D/docs/cascade/envelope.md"; git -C "$D" commit -qam outside
echo '# changed' >> "$D/.githooks/pre-commit"; loop "$D"; edge "$D"
t AC4b "$([[ $rc -eq 0 ]] && echo 1 || { echo "    rc=$rc $o" >&2; echo 0; })" "a {{ template line and a line outside the EDIT block: allowed"

# AC5
D="$TMP/ac5"; mk "$D" list; envelope "$D/docs/cascade/envelope.md" '- STRICT_PATHS: .githooks/**'; loop "$D"; edge "$D"
ok=0; refused "$REASON" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC5 "$ok" "the line only in the working tree: refused"
D="$TMP/ac5b"; mk "$D" list '- STRICT_PATHS: .githooks/**'; envelope "$D/docs/cascade/envelope.md"; loop "$D"; edge "$D"
ok=0; refused "$REASON" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC5b "$ok" "the line at HEAD, removed in the working tree: refused"
D="$TMP/ac5c"; mk "$D" list '- STRICT_PATHS: lib/a.txt'
envelope "$D/docs/cascade/envelope.md" '- STRICT_PATHS: lib/a.txt' '- STRICT_PATHS: .githooks/**'; loop "$D"; edge "$D"
ok=0; refused "lib/a.txt" && [[ "$o" == *".githooks/pre-commit"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
D="$TMP/ac5d"; mk "$D" list '- STRICT_PATHS: .githooks/**'; envelope "$D/docs/cascade/envelope.md" '- STRICT_PATHS: lib/a.txt'
loop "$D"; edge "$D"; refused "lib/a.txt" && [[ "$o" == *".githooks/pre-commit"* ]] || { ok=0; echo "    rc=$rc $o"; }
t AC5c "$ok" "HEAD and the working tree name different changed paths: both are named"

# AC6
D="$TMP/ac6"; NOGH=1 mk "$D" list '- STRICT_PATHS: lib/'; loop "$D"; edge "$D"
ok=0; refused "strict path lib/a.txt — a human takes this edge" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC6 "$ok" "a prefix lib/: refused, names lib/a.txt"
D="$TMP/ac6b"; NOGH=1 mk "$D" list '- STRICT_PATHS: lib/b.txt docs/cascade/laws/*.md'
echo x >> "$D/lib/b.txt"; echo x >> "$D/docs/cascade/laws/x.md"; loop "$D"; edge "$D"
ok=0; refused "lib/b.txt" && refused "docs/cascade/laws/x.md" && [[ "$o" != *"lib/a.txt"* ]] && ok=1
[[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC6b "$ok" "an exact path and a * glob: refused, names lib/b.txt and docs/cascade/laws/x.md, not lib/a.txt"
D="$TMP/ac6c"; NOGH=1 mk "$D" list '- STRICT_PATHS: lib/*.md'; loop "$D"; edge "$D"
t AC6c "$([[ $rc -eq 0 ]] && echo 1 || { echo "    rc=$rc $o" >&2; echo 0; })" "lib/*.md (no match): allowed"

# AC7
D="$TMP/ac7"; mk "$D" nolist '- STRICT_PATHS: .githooks/**'; loop "$D"; stop "$D"
ok=0; [[ $hrc -eq 0 ]] && python3 -c 'import json,sys; r=open(sys.argv[1]).read().strip(); r and json.loads(r)' "$OUT" \
  && ! field all | grep -qE 'STRICT|AUTOPILOT HALT' && ok=1; [[ $ok -eq 1 ]] || { echo "    hook rc=$hrc"; show; }
t AC7 "$ok" "no signed list (a manual hop): no STRICT and no halt on the accept edge"

# AC8
D="$TMP/ac8"; mk "$D" list '- STRICT_PATHS: .githooks/**'; git -C "$D" add -A; git -C "$D" commit -qm build; loop "$D"; edge "$D"
ok=0; refused "$REASON" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC8 "$ok" "the strict path changed in a commit inside the hop: refused"
D="$TMP/ac8b"; NOGH=1 mk "$D" list '- STRICT_PATHS: .githooks/**'; printf 'x\n' > "$D/.githooks/pré commit"; loop "$D"; edge "$D"
ok=0; refused "strict path .githooks/pré commit — a human takes this edge" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC8b "$ok" "an untracked file with a space and a non-ASCII letter under .githooks/**: named as it is"
D="$TMP/ac8c"; mk "$D" list '- STRICT_PATHS: .githooks/**'; git -C "$D" add -A; git -C "$D" commit -qm build1
sed -i.bak 's/^CURRENT_HOP: EXECUTE$/CURRENT_HOP: GENERATE/' "$D/docs/cascade/hop-state.md"; rm -f "$D/docs/cascade/hop-state.md.bak"
git -C "$D" commit -qam sendback
sed -i.bak 's/^CURRENT_HOP: GENERATE$/CURRENT_HOP: EXECUTE/' "$D/docs/cascade/hop-state.md"; rm -f "$D/docs/cascade/hop-state.md.bak"
git -C "$D" commit -qam execute2; echo more >> "$D/lib/a.txt"; loop "$D"; edge "$D"
ok=0; refused "$REASON" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC8c "$ok" "changed in EXECUTE 1, then a send-back and EXECUTE 2: still refused"

# AC9
D="$TMP/ac9"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"; printf 'garbage' > "$D/.git/index"
w="$(cd "$D" && python3 -B tests/lib/watchdog.py "$D" --strict 2>&1)"; wrc=$?
stop "$D"
ok=0; [[ $wrc -eq 2 && "$w" == *"error:"* ]] && field human | grep -qF 'AUTOPILOT HALT: strict paths could not be checked' \
  && ! field agent | grep -qF 'AUTOPILOT: signed edges remain' && ok=1
[[ $ok -eq 1 ]] || { echo "    watchdog rc=$wrc $w"; show; }
t AC9 "$ok" "the diff cannot be read: --strict exits 2; the Stop hook halts, could not be checked"
D="$TMP/ac9b"; rm -rf "$D"; mkdir -p "$D/docs/cascade" "$D/tests"; cp -R "$ROOT/tests/lib" "$D/tests/lib"
envelope "$D/docs/cascade/envelope.md" '- STRICT_PATHS: lib/'
git -C "$D" init -q; git -C "$D" add -A; git -C "$D" commit -qm init   # hop-state.md is in no commit
printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n' > "$D/docs/cascade/hop-state.md"
w="$(cd "$D" && python3 -B tests/lib/watchdog.py "$D" --strict 2>&1)"; wrc=$?
ok=0; [[ $wrc -eq 2 && "$w" == *"no slice base"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$wrc $w"
t AC9b "$ok" "no hop base: --strict exits 2, no slice base"
D="$TMP/ac9c"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"
mv "$D/.git/HEAD" "$D/.git/HEAD.x"
o="$(cd "$D" && python3 -B -c 'import sys; sys.path.insert(0, "tests/lib"); import autopilot
print(autopilot.strict_edge(sys.argv[1], ""))' "$D" 2>&1)"
mv "$D/.git/HEAD.x" "$D/.git/HEAD"
ok=0; [[ "$o" == *"strict paths could not be checked"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    $o"
t AC9c "$ok" "the edge gate's strict check cannot run: strict paths could not be checked"

# AC10
D="$TMP/ac10"; NOGH=1 mk "$D" list '- STRICT_PATHS: docs/cascade/**'; git -C "$D" checkout -q -- lib
echo '<!-- note -->' >> "$D/docs/cascade/hop-state.md"; echo '<!-- note -->' >> "$D/docs/cascade/goal.md"; loop "$D"
w="$(cd "$D" && python3 -B tests/lib/watchdog.py "$D" --strict 2>&1)"; wrc=$?
ok=0; [[ $wrc -eq 0 && -z "$w" ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$wrc $w"
t AC10 "$ok" "docs/cascade/** with only hop-state.md and goal.md changed: no strict path"

# AC11
D="$TMP/ac11"; mk "$D" list '- STRICT_PATHS: .githooks/** lib/a.txt'; loop "$D"; edge "$D"
ok=0; refused "strict path " && [[ "$o" == *".githooks/pre-commit"* && "$o" == *"lib/a.txt"* ]] && ok=1
[[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC11 "$ok" "two strict paths changed: the reason names both"

# AC13 — a staged change the working tree hides
D="$TMP/ac13"; mk "$D" list '- STRICT_PATHS: .githooks/**'; git -C "$D" add .githooks/pre-commit
git -C "$D" show HEAD:.githooks/pre-commit > "$D/.githooks/pre-commit"; loop "$D"; edge "$D"
ok=0; refused "$REASON" && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$rc $o"
t AC13 "$ok" "a staged change to a strict path that the working tree hides: refused"

# AC15 — stage 10 too
D="$TMP/ac15"; mk "$D" list '- STRICT_PATHS: .githooks/**'
printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 10\nCURRENT_SLICE: audit\n\n<EDIT>\nAUTOPILOT: 10 audit, 05b b\n</EDIT>\n' > "$D/docs/cascade/hop-state.md"
git -C "$D" add docs/cascade/hop-state.md; git -C "$D" commit -qm stage10
ACCEPT="STITCH NEEDED: accept execute for stage 10, or send back." stop "$D"
ok=0; field human | grep -qF "AUTOPILOT HALT: $REASON" && ! field agent | grep -qF 'AUTOPILOT: signed edges remain' && ok=1
[[ $ok -eq 1 ]] || show
t AC15 "$ok" "EXECUTE 10 with a signed list: the Stop hook halts on a strict path"

# v3 — send-back 1. A git shim on PATH fails one call — the one whose arguments hold both $SHIM_CMD and $SHIM_FAIL —
# and runs git for the rest.
REALGIT="$(command -v git)"; mkdir -p "$TMP/shim"
cat > "$TMP/shim/git" <<SH
#!/usr/bin/env bash
c=0; f=0
for a in "\$@"; do [[ "\$a" == "\$SHIM_CMD" ]] && c=1; [[ "\$a" == "\$SHIM_FAIL" ]] && f=1; done
[[ \$c -eq 1 && \$f -eq 1 ]] && { echo "shim: refused" >&2; exit 128; }
exec "$REALGIT" "\$@"
SH
chmod +x "$TMP/shim/git"
strictcli() {  # strictcli <dir> [<git subcommand> <argument>] — watchdog.py --strict, that one git call failing
  w="$(cd "$1" && env ${2:+PATH="$TMP/shim:$PATH" SHIM_CMD="$2" SHIM_FAIL="$3"} python3 -B tests/lib/watchdog.py "$1" --strict 2>&1)"
  wrc=$?
}

# AC9d
D="$TMP/ac9d"; rm -rf "$D"; mkdir -p "$D/docs/cascade" "$D/tests"; cp -R "$ROOT/tests/lib" "$D/tests/lib"
envelope "$D/docs/cascade/envelope.md" '- STRICT_PATHS: lib/'; git -C "$D" init -q
printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n' > "$D/docs/cascade/hop-state.md"
strictcli "$D"; ok=0; [[ $wrc -eq 2 && "$w" == *"HEAD cannot be read"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$wrc $w"
t AC9d "$ok" "no commit: --strict exits 2 and names HEAD cannot be read"

# AC9e
D="$TMP/ac9e"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"; strictcli "$D" show "HEAD:docs/cascade/envelope.md"
ok=0; [[ $wrc -eq 2 && "$w" == *"at HEAD cannot be read"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$wrc $w"
t AC9e "$ok" "the envelope at HEAD cannot be read: --strict exits 2, at HEAD cannot be read"

# AC9f
D="$TMP/ac9f"; mk "$D" list '- STRICT_PATHS: .githooks/**'; git -C "$D" add -A; git -C "$D" commit -qm build1
sed -i.bak 's/^CURRENT_HOP: EXECUTE$/CURRENT_HOP: GENERATE/' "$D/docs/cascade/hop-state.md"; rm -f "$D/docs/cascade/hop-state.md.bak"
git -C "$D" commit -qam sendback
sed -i.bak 's/^CURRENT_HOP: GENERATE$/CURRENT_HOP: EXECUTE/' "$D/docs/cascade/hop-state.md"; rm -f "$D/docs/cascade/hop-state.md.bak"
git -C "$D" commit -qam execute2; echo more >> "$D/lib/a.txt"; loop "$D"; strictcli "$D" log "--first-parent"
ok=0; [[ $wrc -eq 2 && "$w" == *"cannot be read"* ]] && ok=1; [[ $ok -eq 1 ]] || echo "    rc=$wrc $w"
t AC9f "$ok" "the first-parent hop-state history cannot be read: --strict exits 2, not the newer base"

# AC9g
D="$TMP/ac9g"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"; rm -f "$D/tests/lib/watchdog.py"; stop "$D"
ok=0; field human | grep -qF 'AUTOPILOT HALT: strict paths could not be checked' \
  && ! field agent | grep -qF 'AUTOPILOT: signed edges remain' && ok=1; [[ $ok -eq 1 ]] || show
t AC9g "$ok" "watchdog.py missing on the accept edge of a signed run: the Stop hook halts, could not be checked"

# AC16
D="$TMP/ac16"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"; ok=1
for args in "--strict extra" "--nosuch"; do
  # shellcheck disable=SC2086
  so="$(cd "$D" && python3 -B tests/lib/watchdog.py "$D" $args 2>/dev/null)"; src=$?
  [[ $src -eq 64 && -z "$so" ]] || { ok=0; echo "    $args: rc=$src $so"; }
done
t AC16 "$ok" "--strict with an extra argument, and an unknown mode: usage, exit 64, nothing on stdout"

# AC17
D="$TMP/ac17"; mk "$D" list '- STRICT_PATHS: .githooks/**'; loop "$D"
ACCEPT="Still building the slice." stop "$D"; ok=1; field all | grep -qF 'STRICT' && { ok=0; show; }
sed -i.bak 's/^CURRENT_HOP: EXECUTE$/CURRENT_HOP: GENERATE/' "$D/docs/cascade/hop-state.md"; rm -f "$D/docs/cascade/hop-state.md.bak"
git -C "$D" commit -qm generate -- docs/cascade/hop-state.md; stop "$D"; field all | grep -qF 'STRICT' && { ok=0; show; }
t AC17 "$ok" "no accept edge on EXECUTE, and the accept text on GENERATE: no STRICT"

# AC12
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,29] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || ok=0
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qE "\"version\": *\"$ver\"" "$ROOT/$m" || ok=0
done
grep -qF "Current release: **$ver**" "$ROOT/README.md" || ok=0
t AC12 "$ok" "release $ver >= 3.5.29 in VERSION, the three manifests and README"
ok=0
sec="$(sed -n '/^### B36\. Strict paths (t136)/,/^### B37/p' "$ROOT/USAGE.md")"
ent="$(sed -n '/^## 3\.5\.29 /,/^## 3\.5\.28 /p' "$ROOT/CHANGELOG.md")"
[[ "$sec" == *STRICT_PATHS* && "$sec" == *'.githooks/**'* && "$sec" == *'a human takes this edge'* && "$ent" == *t136* ]] && ok=1
t AC12b "$ok" "USAGE.md names STRICT_PATHS, .githooks/** and the halt; CHANGELOG.md names t136"

exit "$fail"
