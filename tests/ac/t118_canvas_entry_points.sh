#!/usr/bin/env bash
# Frozen acceptance oracle for t118-canvas-entry-points: a user who upgrades BDD reaches the canvas — `bdd canvas`
# (standalone) or `/canvas` (plugin) — and doctor says where the companion is.
# Every check runs in a fixture HOME and a PATH with no real `bdd` on it: no real ~/.local/bin/bdd, ~/.config/bdd or
# ~/.claude is read or written. Stand-in canvas packages print {"from": <name>} so a check can see which pack ran.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
unset BDD_PACK BDD_PLUGIN_ROOT CLAUDE_PLUGIN_ROOT PLUGIN_ROOT PYTHONPATH CASCADE_HUMAN DOCTOR_MUTANT DOCTOR_FAST

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t118-XXXXXX")" && pwd -P)"
export XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t118 GIT_AUTHOR_EMAIL=t118@example.invalid GIT_COMMITTER_NAME=t118 GIT_COMMITTER_EMAIL=t118@example.invalid
export CANVAS_OPEN_CMD=true
mkdir -p "$XDG_CONFIG_HOME"
# A PATH with no real `bdd`: drop every directory that holds one. Each user below adds only its own ~/.local/bin.
BASE_PATH=""
IFS=: read -ra _parts <<<"$PATH"
for _p in "${_parts[@]}"; do
  if [[ -n "$_p" && ! -e "$_p/bdd" ]]; then BASE_PATH="${BASE_PATH:+$BASE_PATH:}$_p"; fi
done
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok()  { echo "PASS    $1"; pass=$((pass + 1)); }
bad() { echo "FAIL    $1"; fail=$((fail + 1)); }
check() { if [[ "$2" -eq 1 ]]; then ok "$1"; else bad "$1${3:+ — $3}"; fi; }

new_home() { mkdir -p "$TMP/home-$1"; printf '%s\n' "$TMP/home-$1"; }
as_user() {   # as_user <home> <command…> — run as a user whose HOME is <home>, with only that home's bin on PATH
  local h="$1"; shift
  HOME="$h" PATH="$h/.local/bin:$BASE_PATH" "$@"
}
copy_canvas() {   # copy_canvas <dir> — the pack's canvas/ package, without caches
  mkdir -p "$1"
  (cd "$ROOT" && tar cf - --exclude '__pycache__' canvas) | (cd "$1" && tar xf -)
}
fake_pack() {   # fake_pack <dir> <name> — a stand-in canvas package that prints {"from": <name>, "argv": [...]}
  mkdir -p "$1/canvas"
  : > "$1/canvas/__init__.py"
  printf 'import json, sys\nprint(json.dumps({"from": "%s", "argv": sys.argv[1:]}))\n' "$2" > "$1/canvas/__main__.py"
}
from_of() {   # stdin JSON -> "<from>|<argv joined by spaces>"
  python3 -c 'import json, sys; d = json.loads(sys.stdin.read()); print(d.get("from", "") + "|" + " ".join(d.get("argv", [])))' 2>/dev/null
}
mkpack() {   # mkpack <dir> <yes|no> — a pack: install-global.sh, the commands it copies, VERSION, canvas/ if yes
  mkdir -p "$1/.claude/commands"
  cp "$ROOT/install-global.sh" "$ROOT/VERSION" "$1/"
  cp "$ROOT/.claude/commands/barbar.md" "$ROOT/.claude/commands/loop.md" "$ROOT/.claude/commands/audit.md" "$1/.claude/commands/"
  if [[ "$2" == yes ]]; then copy_canvas "$1"; fi
}
new_repo() {   # new_repo <name> -> path; a git repository with one commit
  local r="$TMP/$1"
  mkdir -p "$r"
  git -C "$r" init -q -b main
  printf 'hello\n' > "$r/README.md"
  git -C "$r" add -A
  git -C "$r" commit -qm init
  printf '%s\n' "$r"
}
plugin_json() {   # plugin_json <home> <installPath…> — installed_plugins.json with these bdd@bdd entries, in order
  local h="$1"; shift
  mkdir -p "$h/.claude/plugins"
  python3 - "$h/.claude/plugins/installed_plugins.json" "$@" <<'PY'
import json, sys
entries = [{"scope": "user", "installPath": p, "version": "0.0.0-t118"} for p in sys.argv[2:]]
doc = {"version": 2, "plugins": {"other@elsewhere": [{"scope": "user", "installPath": "/nonexistent-t118"}],
                                 "bdd@bdd": entries}}
json.dump(doc, open(sys.argv[1], "w"))
PY
}
insert_arm() {   # insert_arm <install-global.sh> <subcommand> <output> — a new case arm before the `  pack)` arm
  python3 - "$1" "$2" "$3" <<'PY'
import re, sys
path, name, text = sys.argv[1:4]
lines = open(path, encoding="utf-8").read().split("\n")
i = next(i for i, line in enumerate(lines) if re.match(r"^\s+pack\)", line))
lines.insert(i, f"  {name}) echo {text} ;;")
open(path, "w", encoding="utf-8").write("\n".join(lines))
PY
}
is_json() { python3 -c 'import json, sys; json.loads(sys.stdin.read())' >/dev/null 2>&1; }

R="$(new_repo user-repo)"

# ---- Fixture packs -----------------------------------------------------------------------------------------------
O="$TMP/origin"                      # the pack's upstream; commit A has no canvas/
mkpack "$O" no
git -C "$O" init -q -b main
git -C "$O" add -A
git -C "$O" commit -qm "pack A"
P="$TMP/pack"                        # the user's pack checkout (git clone of O)
git clone -q "$O" "$P"
PD="$TMP/pack-nocanvas"              # a pack that is not a git checkout and has no canvas/
mkpack "$PD" no
PL="$TMP/plugin-cache/bdd/9.9.9"     # a plugin installPath: the real canvas/ and VERSION, not a git checkout
copy_canvas "$PL"
cp "$ROOT/VERSION" "$PL/VERSION"
FA="$TMP/fake-a"; fake_pack "$FA" A
FB="$TMP/fake-b"; fake_pack "$FB" B
FC="$TMP/fake-c"; fake_pack "$FC" C
FD="$TMP/fake-d"; fake_pack "$FD" D

# ---- AC1 — usage, an unknown subcommand, bdd sign ----------------------------------------------------------------
HA="$(new_home a)"
as_user "$HA" bash "$P/install-global.sh" >/dev/null 2>&1
check "AC1 install-global.sh writes an executable ~/.local/bin/bdd" "$([[ -x "$HA/.local/bin/bdd" ]] && echo 1 || echo 0)"
for args in "help" "" "-h" "--help"; do
  # shellcheck disable=SC2086
  out="$(as_user "$HA" bdd $args 2>&1)"; rc=$?
  check "AC1 bdd ${args:-(no subcommand)} exits 0 and prints the usage with bdd canvas" \
    "$([[ $rc -eq 0 && "$out" == *"bdd canvas"* ]] && echo 1 || echo 0)" "rc=$rc"
done
err="$(as_user "$HA" bdd t118-nope 2>&1 >/dev/null)"; rc=$?
std="$(as_user "$HA" bdd t118-nope 2>/dev/null)"
check "AC1 an unknown subcommand exits 2" "$([[ $rc -eq 2 ]] && echo 1 || echo 0)" "rc=$rc"
check "AC1 the unknown-subcommand message names the subcommand and the install-global.sh hint, on stderr only" \
  "$([[ "$err" == *"bdd: unknown subcommand t118-nope"* && "$err" == *"bash $P/install-global.sh"* && -z "$std" ]] && echo 1 || echo 0)" "stderr: $err"
if grep -E '^[[:space:]]+sign\)' "$HA/.local/bin/bdd" 2>/dev/null | grep -q 'tests/sign.sh'; then
  ok "AC1 the bdd script has a sign arm that runs tests/sign.sh"
else
  bad "AC1 the bdd script has no sign arm that runs tests/sign.sh"
fi
err="$(cd "$R" && as_user "$HA" bdd sign 2>&1)"; rc=$?
check "AC1 bdd sign outside a BDD repository says there is no BDD (not unknown subcommand)" \
  "$([[ $rc -ne 0 && "$err" == *"no BDD in"* && "$err" != *"unknown subcommand"* ]] && echo 1 || echo 0)" "rc=$rc: $err"

# ---- AC2 — bdd upgrade re-runs install-global.sh from the updated pack; a failed pull does not ----------------------
if as_user "$HA" bdd canvas status --repo "$R" >/dev/null 2>&1; then
  bad "AC2 fixture: canvas status ran before the pack had canvas/"
fi
copy_canvas "$O"
if insert_arm "$O/install-global.sh" t118probe T118-NEW-SUBCOMMAND; then
  git -C "$O" add -A
  git -C "$O" commit -qm "pack B: canvas and a new subcommand"
  before="$(cksum < "$HA/.local/bin/bdd")"
  out="$(as_user "$HA" bdd upgrade 2>&1)"; rc=$?
  check "AC2 bdd upgrade exits 0 and prints the new pack commit" \
    "$([[ $rc -eq 0 && "$out" == *"pack at "*"pack B"* ]] && echo 1 || echo 0)" "rc=$rc: ${out:0:200}"
  check "AC2 the pack checkout is at the new commit" \
    "$([[ "$(git -C "$P" log -1 --format=%s)" == "pack B: canvas and a new subcommand" ]] && echo 1 || echo 0)"
  check "AC2 bdd upgrade rewrote ~/.local/bin/bdd from the updated install-global.sh" \
    "$([[ "$before" != "$(cksum < "$HA/.local/bin/bdd")" ]] && grep -q T118-NEW-SUBCOMMAND "$HA/.local/bin/bdd" && echo 1 || echo 0)"
  out="$(as_user "$HA" bdd t118probe 2>&1)"; rc=$?
  check "AC2 a subcommand that only the new pack has now runs" "$([[ $rc -eq 0 && "$out" == "T118-NEW-SUBCOMMAND" ]] && echo 1 || echo 0)" "rc=$rc: $out"
  out="$(as_user "$HA" bdd canvas status --repo "$R" 2>/dev/null)"; rc=$?
  check "AC2 after the upgrade, bdd canvas status prints JSON" "$([[ $rc -eq 0 ]] && printf '%s' "$out" | is_json && echo 1 || echo 0)" "rc=$rc"
  check "AC2 ~/.config/bdd/pack still names the same pack checkout" \
    "$([[ "$(cat "$HA/.config/bdd/pack" 2>/dev/null)" == "$P" ]] && echo 1 || echo 0)"
  # The checkout diverges from upstream: `git pull --ff-only` fails, and nothing is reinstalled.
  git -C "$P" commit -q --allow-empty -m "local change"
  insert_arm "$O/install-global.sh" t118probe2 T118-SECOND
  git -C "$O" add -A
  git -C "$O" commit -qm "pack C"
  before="$(cksum < "$HA/.local/bin/bdd")"
  out="$(as_user "$HA" bdd upgrade 2>&1)"; rc=$?
  check "AC2 a failed pull exits non-zero" "$([[ $rc -ne 0 ]] && echo 1 || echo 0)" "rc=$rc"
  check "AC2 a failed pull does not reinstall ~/.local/bin/bdd" \
    "$([[ "$before" == "$(cksum < "$HA/.local/bin/bdd")" ]] && ! grep -q T118-SECOND "$HA/.local/bin/bdd" && echo 1 || echo 0)"
else
  bad "AC2 fixture: no '  pack)' arm in install-global.sh to insert a new subcommand before"
fi

# ---- AC3 — bdd upgrade on a pack that is not a git checkout ------------------------------------------------------
HC="$(new_home c)"
as_user "$HC" bash "$PD/install-global.sh" >/dev/null 2>&1
before="$(cksum < "$HC/.local/bin/bdd" 2>/dev/null)"
out="$(as_user "$HC" bdd upgrade 2>&1)"; rc=$?
check "AC3 bdd upgrade on a pack that is not a git checkout exits non-zero" "$([[ $rc -ne 0 ]] && echo 1 || echo 0)" "rc=$rc"
check "AC3 the message says the pack is not a git checkout and names claude plugin update bdd@bdd" \
  "$([[ "$out" == *"not a git checkout"* && "$out" == *"claude plugin update bdd@bdd"* ]] && echo 1 || echo 0)" "$out"
check "AC3 ~/.local/bin/bdd is not rewritten" "$([[ "$before" == "$(cksum < "$HC/.local/bin/bdd")" ]] && echo 1 || echo 0)"

# ---- AC4 — the pack search order ---------------------------------------------------------------------------------
HD="$(new_home d)"
as_user "$HD" bash "$PD/install-global.sh" >/dev/null 2>&1
plugin_json "$HD" "$TMP/plugin-cache/bdd/missing" "$PL"
out="$(as_user "$HD" bdd pack 2>/dev/null)"
check "AC4 ~/.config/bdd/pack wins over the plugin installPath" "$([[ "$out" == "$PD" ]] && echo 1 || echo 0)" "got: $out"
out="$(as_user "$HD" bdd canvas status --repo "$R" 2>&1)"; rc=$?
check "AC4 with a valid ~/.config/bdd/pack, canvas runs from that pack only (no silent switch to the plugin)" \
  "$([[ $rc -ne 0 && "$out" == *"$PD"* ]] && echo 1 || echo 0)" "rc=$rc"
out="$(BDD_PACK="$P" as_user "$HD" bdd pack 2>/dev/null)"
check "AC4 \$BDD_PACK wins over ~/.config/bdd/pack" "$([[ "$out" == "$P" ]] && echo 1 || echo 0)" "got: $out"
err="$(BDD_PACK="$TMP/no-such-pack" as_user "$HD" bdd pack 2>&1 >/dev/null)"; rc=$?
check "AC4 a \$BDD_PACK that is not a directory is an error that names it" \
  "$([[ $rc -ne 0 && "$err" == *"BDD_PACK is not a directory: $TMP/no-such-pack"* ]] && echo 1 || echo 0)" "rc=$rc: $err"
printf '%s\n' "$TMP/gone" > "$HD/.config/bdd/pack"
out="$(as_user "$HD" bdd pack 2>/dev/null)"
check "AC4 ~/.config/bdd/pack that names a missing directory falls through to the plugin installPath" \
  "$([[ "$out" == "$PL" ]] && echo 1 || echo 0)" "got: $out"
rm -f "$HD/.config/bdd/pack"
out="$(as_user "$HD" bdd pack 2>/dev/null)"
check "AC4 with no ~/.config/bdd/pack, bdd uses the first bdd@bdd installPath that is a directory" \
  "$([[ "$out" == "$PL" ]] && echo 1 || echo 0)" "got: $out"
out="$(as_user "$HD" bdd canvas status --repo "$R" 2>/dev/null)"; rc=$?
check "AC4 bdd canvas status runs from the plugin installPath and prints JSON" \
  "$([[ $rc -eq 0 ]] && printf '%s' "$out" | is_json && echo 1 || echo 0)" "rc=$rc"
rm -f "$HD/.claude/plugins/installed_plugins.json"
err="$(as_user "$HD" bdd pack 2>&1 >/dev/null)"; rc=$?
check "AC4 with no pack anywhere, bdd exits non-zero and says the pack path is missing" \
  "$([[ $rc -ne 0 && "$err" == *"pack path missing"* ]] && echo 1 || echo 0)" "rc=$rc: $err"
# A config that points into the plugin cache (install-global.sh run from the plugin) follows plugin updates.
HP="$(new_home p)"
as_user "$HP" bash "$PD/install-global.sh" >/dev/null 2>&1
OLDV="$HP/.claude/plugins/cache/bdd/bdd/1.0.0"; fake_pack "$OLDV" OLD
NEWV="$HP/.claude/plugins/cache/bdd/bdd/2.0.0"; fake_pack "$NEWV" NEW
printf '%s\n' "$OLDV" > "$HP/.config/bdd/pack"
out="$(as_user "$HP" bdd pack 2>/dev/null)"
check "AC4 a plugin-cache config with no plugin record is used" "$([[ "$out" == "$OLDV" ]] && echo 1 || echo 0)" "got: $out"
plugin_json "$HP" "$NEWV"
out="$(as_user "$HP" bdd pack 2>/dev/null)"
check "AC4 a config inside ~/.claude/plugins/cache/ yields to the current bdd@bdd record" \
  "$([[ "$out" == "$NEWV" ]] && echo 1 || echo 0)" "got: $out"
out="$(as_user "$HP" bdd canvas status x 2>/dev/null | from_of)"
check "AC4 bdd canvas then runs the updated plugin's canvas and passes the arguments" \
  "$([[ "$out" == "NEW|status x" ]] && echo 1 || echo 0)" "got: $out"

# ---- AC5 — the /canvas command ------------------------------------------------------------------------------------
CMD="$ROOT/commands/canvas.md"
if [[ -f "$CMD" && -f "$ROOT/.claude/commands/canvas.md" ]] && cmp -s "$CMD" "$ROOT/.claude/commands/canvas.md"; then
  ok "AC5 commands/canvas.md exists and is byte-identical to .claude/commands/canvas.md"
else
  bad "AC5 commands/canvas.md and .claude/commands/canvas.md are missing or differ"
fi
front="$( [[ -f "$CMD" && "$(head -1 "$CMD")" == "---" ]] && sed -n '2,/^---$/p' "$CMD" )"
check "AC5 the front matter has a description and disable-model-invocation: true" \
  "$([[ "$front" == *$'\n'"disable-model-invocation: true"* || "$front" == "disable-model-invocation: true"* ]] && printf '%s\n' "$front" | grep -q '^description: ' && echo 1 || echo 0)"
if [[ -f "$CMD" ]] && ! grep -qiE 'dangerously|bypassPermissions|skip-permissions|CASCADE_HUMAN|--no-verify|--yolo' "$CMD"; then
  ok "AC5 the command names no permission-bypass flag and no signature key"
else
  bad "AC5 the command is missing or names a permission-bypass flag or signature key"
fi
if [[ -f "$CMD" ]] && grep -qi 'never signs, approves or changes hop state' "$CMD" && grep -qF '$ARGUMENTS' "$CMD"; then
  ok "AC5 the command passes \$ARGUMENTS and says it never signs, approves or changes hop state"
else
  bad "AC5 the command does not pass \$ARGUMENTS or does not say it never signs, approves or changes hop state"
fi
block() {   # block <plugin root or ''> <arguments> — the first ```bash block, as the host substitutes it
  python3 - "$CMD" "$1" "$2" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
try:
    start = next(i for i, l in enumerate(lines) if l.strip() == "```bash")
    end = next(i for i in range(start + 1, len(lines)) if lines[i].strip() == "```")
except StopIteration:
    sys.exit(1)
body = "\n".join(lines[start + 1:end])
if "-m canvas" not in body:
    sys.exit(1)
if sys.argv[2]:
    body = body.replace("${CLAUDE_PLUGIN_ROOT}", sys.argv[2])
print(body.replace("$ARGUMENTS", sys.argv[3]))
PY
}
run_block() {   # run_block <cwd> <home> <code> — prints the output; returns the code's exit status
  (cd "$1" && HOME="$2" PATH="$2/.local/bin:$BASE_PATH" bash -c "$3" 2>&1)
}
HE="$(new_home e)"        # no bdd, no plugin record
HJ="$(new_home j)"        # only a plugin record (the real canvas)
plugin_json "$HJ" "$PL"
HB="$(new_home b)"        # only a plugin record (stand-in B)
plugin_json "$HB" "$FB"
HO="$(new_home o)"        # bdd with ~/.config/bdd/pack -> stand-in A, and a plugin record -> stand-in B
as_user "$HO" bash "$PD/install-global.sh" >/dev/null 2>&1
printf '%s\n' "$FA" > "$HO/.config/bdd/pack"
plugin_json "$HO" "$FB"
if code="$(block "$PL" "status --repo $R")"; then
  out="$(run_block "$R" "$HE" "$code")"; rc=$?
  check "AC5 /canvas with \${CLAUDE_PLUGIN_ROOT} substituted runs the plugin's real canvas and prints JSON" \
    "$([[ $rc -eq 0 ]] && printf '%s' "$out" | is_json && echo 1 || echo 0)" "rc=$rc: ${out:0:200}"
  code="$(block "" "status --repo $R")"
  out="$(run_block "$R" "$HJ" "$code")"; rc=$?
  check "AC5 /canvas without substitution finds the bdd@bdd installPath and prints JSON" \
    "$([[ $rc -eq 0 ]] && printf '%s' "$out" | is_json && echo 1 || echo 0)" "rc=$rc: ${out:0:200}"
  out="$(run_block "$R" "$HA" "$code")"; rc=$?
  check "AC5 /canvas without substitution and without a plugin record uses bdd pack and prints JSON" \
    "$([[ $rc -eq 0 ]] && printf '%s' "$out" | is_json && echo 1 || echo 0)" "rc=$rc: ${out:0:200}"
  got="$(run_block "$R" "$HO" "$(block "$FC" "status --repo r1")" | from_of)"
  check "AC5 the substituted plugin root comes first and the arguments pass through" "$([[ "$got" == "C|status --repo r1" ]] && echo 1 || echo 0)" "got: $got"
  got="$(run_block "$R" "$HO" "$(block "" "status")" | from_of)"
  check "AC5 bdd pack comes before the plugin record" "$([[ "$got" == "A|status" ]] && echo 1 || echo 0)" "got: $got"
  got="$(run_block "$R" "$HB" "$(block "" "status")" | from_of)"
  check "AC5 the plugin record comes before the current directory" "$([[ "$got" == "B|status" ]] && echo 1 || echo 0)" "got: $got"
  got="$(run_block "$FD" "$HE" "$(block "" "status")" | from_of)"
  check "AC5 a pack checkout as the current directory is the last source" "$([[ "$got" == "D|status" ]] && echo 1 || echo 0)" "got: $got"
  out="$(run_block "$R" "$HE" "$code")"; rc=$?
  check "AC5 /canvas with no companion anywhere exits non-zero and names both installs" \
    "$([[ $rc -ne 0 && "$out" == *"install-global.sh"* && "$out" == *"claude plugin install bdd@bdd"* ]] && echo 1 || echo 0)" "rc=$rc: ${out:0:200}"
  RA="$(new_repo approve-repo)"
  out="$(run_block "$RA" "$HE" "$(block "$PL" "approve --request r1 --decision accept")")"; rc=$?
  check "AC5 /canvas refuses approve and does not run the canvas" \
    "$([[ $rc -ne 0 && "$out" == *"not available through /canvas"* && ! -e "$RA/.cascade/canvas" ]] && echo 1 || echo 0)" "rc=$rc: ${out:0:200}"
else
  bad "AC5 commands/canvas.md has no \`\`\`bash block that runs -m canvas"
fi

# ---- AC6 — doctor reports where the companion is; the DOCTOR total does not change --------------------------------
HI="$(new_home install)"
U="$(new_repo doctor-repo)"
HOME="$HI" bash "$ROOT/install.sh" --no-plugin "$U" >/dev/null 2>&1
doctor_run() {   # doctor_run <repo> <home> [VAR=value…] — doctor's output
  local repo="$1" h="$2"; shift 2
  (cd "$repo" && env HOME="$h" PATH="$h/.local/bin:$BASE_PATH" DOCTOR_FAST=1 "$@" bash tests/doctor.sh 2>&1)
}
canvas_line() { printf '%s\n' "$1" | grep -E '^ +-- +canvas ' | head -1; }
score() { printf '%s\n' "$1" | grep -oE 'DOCTOR [0-9]+/[0-9]+' | tail -1; }
ABSENT="optional companion absent (terminal-only BDD unaffected)"
avail() { printf 'optional companion absent from this repository — available at %s (not probed — run bdd canvas probe --host <host> --live or /canvas probe --host <host> --live)' "$1"; }
if [[ -f "$U/tests/doctor.sh" ]]; then
  base="$(doctor_run "$U" "$HE")"
  s0="$(score "$base")"
  [[ -n "$s0" ]] || bad "AC6 fixture: doctor printed no DOCTOR k/n"
  line="$(canvas_line "$base")"
  check "AC6 with no companion anywhere, doctor says absent" "$([[ "$line" == *"skipped — $ABSENT"* ]] && echo 1 || echo 0)" "$line"
  run_case() {   # run_case <label> <expected text> <repo> <home> [VAR=value…]
    local label="$1" want="$2" repo="$3" h="$4"; shift 4
    local o l
    o="$(doctor_run "$repo" "$h" "$@")"
    l="$(canvas_line "$o")"
    check "AC6 $label" "$([[ "$l" == *"skipped — $want"* ]] && echo 1 || echo 0)" "$l"
    check "AC6 $label — the DOCTOR total does not change" "$([[ "$(score "$o")" == "$s0" ]] && echo 1 || echo 0)" "$(score "$o") vs $s0"
  }
  run_case "BDD_PLUGIN_ROOT with canvas/ gives the available-at line" "$(avail "$PL")" "$U" "$HE" BDD_PLUGIN_ROOT="$PL"
  run_case "BDD_PLUGIN_ROOT without canvas/ is passed over" "$ABSENT" "$U" "$HE" BDD_PLUGIN_ROOT="$PD"
  run_case "the pack that bdd pack prints gives the available-at line" "$(avail "$P")" "$U" "$HA"
  run_case "a plugin record alone gives the available-at line" "$(avail "$PL")" "$U" "$HJ"
  run_case "BDD_PLUGIN_ROOT comes before bdd pack" "$(avail "$PL")" "$U" "$HA" BDD_PLUGIN_ROOT="$PL"
  HK="$(new_home k)"
  as_user "$HK" bash "$PD/install-global.sh" >/dev/null 2>&1
  plugin_json "$HK" "$PL"
  run_case "a bdd pack without canvas/ falls through to the plugin record" "$(avail "$PL")" "$U" "$HK"
  U2="$(new_repo doctor-repo-with-canvas)"
  HOME="$HI" bash "$ROOT/install.sh" --no-plugin "$U2" >/dev/null 2>&1
  copy_canvas "$U2"
  run_case "the repository's own canvas/ comes first (present)" "optional companion present" "$U2" "$HA" BDD_PLUGIN_ROOT="$PL"
else
  bad "AC6 fixture: install.sh did not install tests/doctor.sh"
fi

# ---- AC7 — docs give the entry point for each install type and the one-time upgrade step -------------------------
if python3 - "$ROOT" <<'PY'
import re, sys
root = sys.argv[1]
usage = open(f"{root}/USAGE.md", encoding="utf-8").read()
m = re.search(r"^### B30\..*?(?=^### |\Z)", usage, re.M | re.S)
assert m, "USAGE.md has no ### B30 section"
b30 = m.group(0)
for needle in ("bdd canvas", "`/canvas", "install-global.sh", "3.5.13 or earlier", "available at"):
    assert needle in b30, f"USAGE.md B30 does not name {needle!r}"
for line in b30.split("\n"):
    if "python3 -m canvas" in line:
        assert "pack checkout" in line, f"B30 gives python3 -m canvas without 'pack checkout': {line[:120]}"
readme = open(f"{root}/README.md", encoding="utf-8").read()
assert "`/canvas" in readme and "install-global.sh" in readme, "README.md lacks `/canvas or install-global.sh"
integ = open(f"{root}/INTEGRATION.md", encoding="utf-8").read()
assert "`/canvas" in integ and "bdd canvas" in integ, "INTEGRATION.md lacks `/canvas or bdd canvas"
PY
then
  ok "AC7 USAGE.md B30, README.md and INTEGRATION.md give the entry points and the one-time install-global.sh step"
else
  bad "AC7 the docs do not give every entry point or the one-time install-global.sh step"
fi

# ---- AC8 — release 3.5.14 ----------------------------------------------------------------------------------------
if python3 - "$ROOT" <<'PY'
import json, re, sys
root = sys.argv[1]
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
assert tuple(int(x) for x in v.split(".")) >= (3, 5, 14), f"VERSION {v} is older than 3.5.14"
assert json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] == v, "claude plugin.json version"
assert json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] == v, "codex plugin.json version"
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
assert [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] == [v], "marketplace.json version"
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.14 .*?(?=^## |\Z)", log, re.M | re.S)
assert m, "CHANGELOG.md has no ## 3.5.14 section"
for needle in ("bdd upgrade", "`/canvas", "doctor", "exit 2", "installed_plugins.json", "t117"):
    assert needle in m.group(0), f"the 3.5.14 entry does not name {needle!r}"
readme = open(f"{root}/README.md", encoding="utf-8").read()
assert f"Current release: **{v}**" in readme, "README.md does not name the current release"
assert "t111–t117 in 3.5.13" in readme and "t118 in 3.5.14" in readme, "README.md release list lacks 3.5.13 or 3.5.14"
PY
then
  ok "AC8 release 3.5.14: VERSION, manifests, CHANGELOG and README agree"
else
  bad "AC8 release 3.5.14 is incomplete"
fi

echo "T118 $pass/$((pass + fail))"
[[ "$fail" -eq 0 ]]
