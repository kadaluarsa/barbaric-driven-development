#!/usr/bin/env bash
# Frozen acceptance oracle for t117-canvas-state-ignore: no canvas command leaves `.cascade/canvas/` (local state,
# bearer token, launch secret, question text) visible to git in a repository that does not ignore it.
# Each check uses a new git repository. "clean" = `git status --porcelain --untracked-files=all` lists no path under
# .cascade/canvas/ and `git add -A --dry-run` stages none.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t117-XXXXXX")" && pwd -P)"
export HOME="$TMP/home"
mkdir -p "$HOME"
export GIT_AUTHOR_NAME=t117 GIT_AUTHOR_EMAIL=t117@example.invalid GIT_COMMITTER_NAME=t117 GIT_COMMITTER_EMAIL=t117@example.invalid
export CANVAS_OPEN_CMD=true
STARTED=()

canvas() {   # canvas <repo> <subcommand> [args…]
  local repo="$1"; shift
  local sub="$1"; shift
  PYTHONPATH="$ROOT" python3 -B -m canvas "$sub" --repo "$repo" "$@"
}

cleanup() {
  local r
  for r in "${STARTED[@]:-}"; do
    [[ -n "$r" ]] || continue
    canvas "$r" serve-stop >/dev/null 2>&1 || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

pass=0
fail=0
ok()  { echo "PASS    $1"; pass=$((pass + 1)); }
bad() { echo "FAIL    $1"; fail=$((fail + 1)); }

new_repo() {   # new_repo <name> -> path on stdout; a repo with one commit and no ignore rule for .cascade/canvas/
  local r="$TMP/$1"
  mkdir -p "$r/src" "$r/tests"
  git -C "$r" init -q -b main
  printf 'def add(a, b):\n    return a + b\n' > "$r/src/app.py"
  printf '#!/usr/bin/env bash\necho "SCORECARD pass"\n' > "$r/tests/scorecard.sh"
  git -C "$r" add -A
  git -C "$r" -c core.hooksPath=/dev/null commit -qm init
  printf '%s\n' "$r"
}

visible() {   # visible <repo> -> paths under .cascade/canvas that git shows or would stage
  { git -C "$1" status --porcelain --untracked-files=all; git -C "$1" add -A --dry-run 2>/dev/null; } \
    | grep -F '.cascade/canvas' || true
}

check_clean() {   # check_clean <label> <repo> <must-create: yes|no>
  local v
  v="$(visible "$2")"
  if [[ "$3" == yes && ! -d "$2/.cascade/canvas" ]]; then
    bad "$1 — the command created no .cascade/canvas/ (the check would pass for the wrong reason)"
  elif [[ -n "$v" ]]; then
    bad "$1 — git shows canvas state: $(printf '%s' "$v" | tr '\n' ' ')"
  else
    ok "$1"
  fi
}

write_graph() {   # write_graph <context.json> <graph.json>
  python3 - "$1" "$2" <<'PY'
import json, sys
ctx = json.load(open(sys.argv[1]))
node = {"id": "lib", "title": "add()", "kind": "module", "x": 80, "y": 80, "description": "Pure function",
        "source_refs": [], "law_ids": [], "ac_ids": []}
graph = {"schema_version": 1, "title": "t117", "spec_ref": "docs/cascade/05b-s1.md",
         "source_tree_fingerprint": ctx["source_tree_fingerprint"],
         "views": {"before": {"nodes": [node], "edges": []}, "after": {"nodes": [node], "edges": []}}}
json.dump(graph, open(sys.argv[2], "w"))
PY
}

# AC1 — status creates the state directory, the repository stays clean, and the ignore file holds exactly `*`.
R1="$(new_repo ac1)"
canvas "$R1" status >/dev/null 2>&1
check_clean "AC1 canvas status leaves .cascade/canvas/ invisible to git" "$R1" yes
if [[ -f "$R1/.cascade/canvas/.gitignore" && "$(cat "$R1/.cascade/canvas/.gitignore")" == "*" ]]; then
  ok "AC1 .cascade/canvas/.gitignore contains exactly *"
else
  bad "AC1 .cascade/canvas/.gitignore is missing or does not contain exactly *"
fi

# AC2 — serve (no browser) while running, then after serve-stop.
R2="$(new_repo ac2)"
STARTED+=("$R2")
canvas "$R2" serve --port 0 --no-open >/dev/null 2>&1
if [[ -f "$R2/.cascade/canvas/server.json" ]]; then
  check_clean "AC2 a running canvas server (server.json with bearer_token) is invisible to git" "$R2" yes
else
  bad "AC2 canvas serve did not start (no server.json)"
fi
canvas "$R2" serve-stop >/dev/null 2>&1
check_clean "AC2 after serve-stop the repository is clean" "$R2" yes

# AC3 — probe without --live.
R3="$(new_repo ac3)"
canvas "$R3" probe --host claude-code >/dev/null 2>&1
check_clean "AC3 canvas probe (not live) leaves the repository clean" "$R3" no

# AC4 — ask opens the durable queue.
R4="$(new_repo ac4)"
canvas "$R4" ask --slice s1 --body "t117 question" >/dev/null 2>&1
if [[ -f "$R4/.cascade/canvas/bridge.db" ]]; then
  check_clean "AC4 canvas ask (bridge.db with question text) is invisible to git" "$R4" yes
else
  bad "AC4 canvas ask did not create .cascade/canvas/bridge.db"
fi

# AC5/AC6/AC7/AC8 — context, publish, evidence, export in one repository, checked after each command.
R5="$(new_repo ac5)"
canvas "$R5" context --stage 05b --slice s1 --output "$TMP/ac5-ctx.json" >/dev/null 2>&1
check_clean "AC5 canvas context leaves the repository clean" "$R5" no
if [[ -f "$TMP/ac5-ctx.json" ]]; then
  write_graph "$TMP/ac5-ctx.json" "$TMP/ac5-graph.json"
  canvas "$R5" publish --file "$TMP/ac5-graph.json" --context "$TMP/ac5-ctx.json" >/dev/null 2>&1
  check_clean "AC6 canvas publish leaves .cascade/canvas/ invisible to git" "$R5" yes
  if git -C "$R5" status --porcelain --untracked-files=all | grep -qF 'docs/cascade/canvas/05b-s1/graph.json'; then
    ok "AC6 the canonical graph docs/cascade/canvas/05b-s1/graph.json stays visible to git"
  else
    bad "AC6 the canonical graph is not visible to git (over-ignored or not written)"
  fi
else
  bad "AC5 canvas context wrote no context file"
  bad "AC6 skipped: no context file"
fi
canvas "$R5" evidence --collect scorecard --stage 05b --slice s1 --timeout 60 >/dev/null 2>&1
if compgen -G "$R5/.cascade/canvas/evidence/*" >/dev/null; then
  check_clean "AC7 canvas evidence --collect leaves the receipt invisible to git" "$R5" yes
else
  bad "AC7 canvas evidence --collect wrote no receipt under .cascade/canvas/evidence/"
fi
canvas "$R5" export --format json --stage 05b --slice s1 --output "$TMP/ac8-export.json" >/dev/null 2>&1
if [[ -f "$TMP/ac8-export.json" ]]; then
  check_clean "AC8 canvas export leaves the repository clean" "$R5" yes
else
  bad "AC8 canvas export wrote no bundle"
fi

# AC9 — a state directory from an older canvas, without .gitignore, gets one at the next call.
R9="$(new_repo ac9)"
mkdir -p "$R9/.cascade/canvas"
printf '{"bearer_token": "old"}\n' > "$R9/.cascade/canvas/server.json"
if [[ -n "$(visible "$R9")" ]]; then
  canvas "$R9" status >/dev/null 2>&1
  if [[ "$(cat "$R9/.cascade/canvas/.gitignore" 2>/dev/null)" == "*" ]]; then
    check_clean "AC9 an older state directory becomes invisible to git at the next canvas call" "$R9" yes
  else
    bad "AC9 the next canvas call did not write .cascade/canvas/.gitignore"
  fi
else
  bad "AC9 fixture is not real: git does not show the old server.json"
fi

# AC10 — an existing .gitignore in the state directory is never changed.
R10="$(new_repo ac10)"
mkdir -p "$R10/.cascade/canvas"
printf '# user rule\n*.db\n' > "$R10/.cascade/canvas/.gitignore"
before="$(shasum -a 256 "$R10/.cascade/canvas/.gitignore" | cut -d' ' -f1)"
canvas "$R10" status >/dev/null 2>&1
after="$(shasum -a 256 "$R10/.cascade/canvas/.gitignore" | cut -d' ' -f1)"
if [[ "$before" == "$after" ]]; then
  ok "AC10 an existing .cascade/canvas/.gitignore stays byte-for-byte the same"
else
  bad "AC10 the canvas changed an existing .cascade/canvas/.gitignore"
fi

# AC11 — the user path: a repository set up by install.sh, committed, then the canvas runs.
R11="$(new_repo ac11)"
STARTED+=("$R11")
bash "$ROOT/install.sh" "$R11" >/dev/null 2>&1
git -C "$R11" add -A
git -C "$R11" -c core.hooksPath=/dev/null commit -qm "cascade: install" >/dev/null 2>&1
canvas "$R11" serve --port 0 --no-open >/dev/null 2>&1
if [[ -f "$R11/.cascade/canvas/server.json" ]]; then
  check_clean "AC11 in an install.sh repository, git add -A stages no canvas state" "$R11" yes
else
  bad "AC11 canvas serve did not start in the install.sh repository"
fi
canvas "$R11" serve-stop >/dev/null 2>&1
if bash "$ROOT/install.sh" --check "$R11" 2>&1 | grep -q 'no drift'; then
  ok "AC11 install.sh --check reports no drift after canvas use"
else
  bad "AC11 install.sh --check reports drift after canvas use"
fi

# AC12 — release 3.5.13: version files agree, CHANGELOG names the canvas and the fix.
if python3 - "$ROOT" <<'PY'
import json, re, sys
root = sys.argv[1]
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
assert v == "3.5.13", f"VERSION is {v}, not 3.5.13"
assert json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] == v, "claude plugin.json version"
assert json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] == v, "codex plugin.json version"
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
vs = [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"]
assert vs == [v], f"marketplace.json bdd version {vs}"
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
heads = [m.start() for m in re.finditer(r"^## ", log, re.M)]
assert heads and log[heads[0]:].startswith("## 3.5.13"), "first CHANGELOG heading is not 3.5.13"
entry = log[heads[0]:heads[1]] if len(heads) > 1 else log[heads[0]:]
assert "canvas" in entry.lower() and ".cascade/canvas/.gitignore" in entry, "3.5.13 entry lacks canvas or the fix"
PY
then
  ok "AC12 release 3.5.13: VERSION, three plugin manifests and CHANGELOG agree"
else
  bad "AC12 release 3.5.13 is incomplete"
fi

# AC13 — USAGE.md tells the user that the canvas ignores its own state directory.
if grep -qF '.cascade/canvas/.gitignore' "$ROOT/USAGE.md"; then
  ok "AC13 USAGE.md names .cascade/canvas/.gitignore"
else
  bad "AC13 USAGE.md does not name .cascade/canvas/.gitignore"
fi

echo "T117 $pass/$((pass + fail))"
[[ "$fail" -eq 0 ]]
