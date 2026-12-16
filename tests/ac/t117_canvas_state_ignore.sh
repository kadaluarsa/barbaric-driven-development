#!/usr/bin/env bash
# Frozen acceptance oracle for t117-canvas-state-ignore: no canvas command leaves `.cascade/canvas/` (local state,
# bearer token, launch secret, question text) visible to git in a repository that does not ignore it.
# Each check runs ONE creator in a NEW git repository, so a creator that skips the helper cannot hide behind another
# creator that ran first. "clean" = `git status --porcelain --untracked-files=all` lists no path under
# .cascade/canvas/ and `git add -A --dry-run` stages none.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t117-XXXXXX")" && pwd -P)"
# Hermetic git: no global or system config, no user excludes file — a developer's own ignore rule for .cascade/
# must not make a check pass for the wrong reason.
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME"
export GIT_AUTHOR_NAME=t117 GIT_AUTHOR_EMAIL=t117@example.invalid GIT_COMMITTER_NAME=t117 GIT_COMMITTER_EMAIL=t117@example.invalid
export CANVAS_OPEN_CMD=true
# A fake `claude` that exits at once: no check may start a real host session.
mkdir -p "$TMP/fakebin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/fakebin/claude"
chmod +x "$TMP/fakebin/claude"
export PATH="$TMP/fakebin:$PATH"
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
  pkill -f "$TMP" >/dev/null 2>&1 || true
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

check_clean() {   # check_clean <label> <repo> <created|any> — created: the creator must have made the directory
  local v
  v="$(visible "$2")"
  if [[ "$3" == created && ! -d "$2/.cascade/canvas" ]]; then
    bad "$1 — the command created no .cascade/canvas/ (the check would pass for the wrong reason)"
  elif [[ -n "$v" ]]; then
    bad "$1 — git shows canvas state: $(printf '%s' "$v" | tr '\n' ' ')"
  else
    ok "$1"
  fi
}

check_absent() {   # check_absent <label> <repo> — a read-only command must not create the state directory (R1.7)
  if [[ -e "$2/.cascade/canvas" ]]; then
    bad "$1 — .cascade/canvas/ exists after a read-only command"
  else
    ok "$1"
  fi
}

check_rc() {   # check_rc <label> <rc>
  if [[ "$2" -eq 0 ]]; then ok "$1 (exit 0)"; else bad "$1 — exit $2"; fi
}

gitignore_exact() {   # gitignore_exact <repo> -> 0 when .cascade/canvas/.gitignore is exactly "*\n"
  [[ -f "$1/.cascade/canvas/.gitignore" ]] && printf '*\n' | cmp -s - "$1/.cascade/canvas/.gitignore"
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

publish_graph() {   # publish_graph <repo> <tag> -> 0 when context + publish both succeed
  canvas "$1" context --stage 05b --slice s1 --output "$TMP/$2-ctx.json" >/dev/null 2>&1 || return 1
  write_graph "$TMP/$2-ctx.json" "$TMP/$2-graph.json" || return 1
  canvas "$1" publish --file "$TMP/$2-graph.json" --context "$TMP/$2-ctx.json" >/dev/null 2>&1
}

# AC1 — status (cli.queue_for) creates the state directory; the repository stays clean; the file is exactly "*\n".
R="$(new_repo ac1)"
canvas "$R" status >/dev/null 2>&1; check_rc "AC1 canvas status" $?
check_clean "AC1 canvas status leaves .cascade/canvas/ invisible to git" "$R" created
if gitignore_exact "$R"; then ok "AC1 .cascade/canvas/.gitignore is exactly '*' and a newline"
else bad "AC1 .cascade/canvas/.gitignore is missing or is not exactly '*' and a newline"; fi

# AC2 — serve (server.launch_server + CanvasServer.__init__) while running, then after serve-stop.
R="$(new_repo ac2)"; STARTED+=("$R")
canvas "$R" serve --port 0 --no-open >/dev/null 2>&1; check_rc "AC2 canvas serve" $?
if [[ -f "$R/.cascade/canvas/server.json" ]]; then
  check_clean "AC2 a running server (server.json with bearer_token) is invisible to git" "$R" created
else
  bad "AC2 canvas serve did not start (no server.json)"
fi
canvas "$R" serve-stop >/dev/null 2>&1; check_rc "AC2 canvas serve-stop" $?
check_clean "AC2 after serve-stop the repository is clean" "$R" created

# AC2b — serve --foreground runs CanvasServer.__init__ without launch_server.
R="$(new_repo ac2b)"
PYTHONPATH="$ROOT" python3 -B -m canvas serve --foreground --port 0 --no-open --repo "$R" >/dev/null 2>&1 &
fg_pid=$!
for _ in $(seq 1 100); do [[ -f "$R/.cascade/canvas/server.json" ]] && break; sleep 0.1; done
if [[ -f "$R/.cascade/canvas/server.json" ]]; then
  check_clean "AC2b a foreground server is invisible to git" "$R" created
else
  bad "AC2b canvas serve --foreground did not start (no server.json)"
fi
kill -TERM "$fg_pid" >/dev/null 2>&1 || true
wait "$fg_pid" 2>/dev/null || true

# AC3 — probe without --live is read-only: no state directory at all (R1.7).
R="$(new_repo ac3)"
canvas "$R" probe --host claude-code >/dev/null 2>&1 || true
check_absent "AC3 canvas probe (not live) creates no .cascade/canvas/" "$R"

# AC4 — ask opens the durable queue (bridge.db holds the question text).
R="$(new_repo ac4)"
canvas "$R" ask --slice s1 --body "t117 question" >/dev/null 2>&1; check_rc "AC4 canvas ask" $?
if [[ -f "$R/.cascade/canvas/bridge.db" ]]; then
  check_clean "AC4 canvas ask (bridge.db with question text) is invisible to git" "$R" created
else
  bad "AC4 canvas ask did not create .cascade/canvas/bridge.db"
fi

# AC5 — context is read-only: it writes its output file outside the repository and no state directory (R1.7).
R="$(new_repo ac5)"
canvas "$R" context --stage 05b --slice s1 --output "$TMP/ac5-ctx.json" >/dev/null 2>&1; check_rc "AC5 canvas context" $?
[[ -f "$TMP/ac5-ctx.json" ]] && ok "AC5 canvas context wrote its output file" || bad "AC5 canvas context wrote no output file"
check_absent "AC5 canvas context creates no .cascade/canvas/" "$R"

# AC6 — publish (CanvasStore.lock) in a new repository: state hidden, canonical graph visible.
R="$(new_repo ac6)"
publish_graph "$R" ac6; check_rc "AC6 canvas context + publish" $?
check_clean "AC6 canvas publish leaves .cascade/canvas/ invisible to git" "$R" created
if git -C "$R" status --porcelain --untracked-files=all | grep -qF 'docs/cascade/canvas/05b-s1/graph.json'; then
  ok "AC6 the canonical graph docs/cascade/canvas/05b-s1/graph.json stays visible to git"
else
  bad "AC6 the canonical graph is not visible to git (over-ignored or not written)"
fi

# AC7 — evidence --collect (evidence.collect_evidence) in a new repository, as the first canvas command.
R="$(new_repo ac7)"
canvas "$R" evidence --collect scorecard --stage 05b --slice s1 --timeout 60 >/dev/null 2>&1; check_rc "AC7 canvas evidence --collect" $?
if compgen -G "$R/.cascade/canvas/evidence/*" >/dev/null; then
  check_clean "AC7 the evidence receipt is invisible to git" "$R" created
else
  bad "AC7 canvas evidence --collect wrote no receipt under .cascade/canvas/evidence/"
fi

# AC8 — export after the state directory is removed: whatever export creates stays invisible.
R="$(new_repo ac8)"
if publish_graph "$R" ac8; then
  rm -rf "$R/.cascade/canvas"
  canvas "$R" export --format json --stage 05b --slice s1 --output "$TMP/ac8-export.json" >/dev/null 2>&1; check_rc "AC8 canvas export" $?
  [[ -f "$TMP/ac8-export.json" ]] && ok "AC8 canvas export wrote its bundle" || bad "AC8 canvas export wrote no bundle"
  check_clean "AC8 canvas export leaves the repository clean" "$R" any
else
  bad "AC8 setup failed: context + publish"
fi

# AC9 — a state directory from an older canvas, without .gitignore, gets one at the next call.
R="$(new_repo ac9)"
mkdir -p "$R/.cascade/canvas"
printf '{"bearer_token": "old"}\n' > "$R/.cascade/canvas/server.json"
if [[ -n "$(visible "$R")" ]]; then
  canvas "$R" status >/dev/null 2>&1; check_rc "AC9 canvas status over an older state directory" $?
  if gitignore_exact "$R"; then
    check_clean "AC9 an older state directory becomes invisible to git at the next canvas call" "$R" created
  else
    bad "AC9 the next canvas call did not write .cascade/canvas/.gitignore exactly"
  fi
else
  bad "AC9 fixture is not real: git does not show the old server.json"
fi

# AC10 — an existing .gitignore in the state directory is never changed, and the command still succeeds.
R="$(new_repo ac10)"
mkdir -p "$R/.cascade/canvas"
printf '# user rule\n*.db\n' > "$R/.cascade/canvas/.gitignore"
cp "$R/.cascade/canvas/.gitignore" "$TMP/ac10-before"
canvas "$R" status >/dev/null 2>&1; check_rc "AC10 canvas status with a user .gitignore" $?
if cmp -s "$TMP/ac10-before" "$R/.cascade/canvas/.gitignore"; then
  ok "AC10 an existing .cascade/canvas/.gitignore stays byte-for-byte the same"
else
  bad "AC10 the canvas changed an existing .cascade/canvas/.gitignore"
fi

# AC11 — the user path: a repository set up by install.sh, committed, then the canvas runs.
R="$(new_repo ac11)"; STARTED+=("$R")
bash "$ROOT/install.sh" "$R" >/dev/null 2>&1
git -C "$R" add -A
git -C "$R" -c core.hooksPath=/dev/null commit -qm "cascade: install" >/dev/null 2>&1
canvas "$R" serve --port 0 --no-open >/dev/null 2>&1; check_rc "AC11 canvas serve in an install.sh repository" $?
if [[ -f "$R/.cascade/canvas/server.json" ]]; then
  check_clean "AC11 in an install.sh repository, git add -A stages no canvas state" "$R" created
else
  bad "AC11 canvas serve did not start in the install.sh repository"
fi
canvas "$R" serve-stop >/dev/null 2>&1
if bash "$ROOT/install.sh" --check "$R" 2>&1 | grep -q 'no drift'; then
  ok "AC11 install.sh --check reports no drift after canvas use"
else
  bad "AC11 install.sh --check reports drift after canvas use"
fi

# AC14 — creators that no CLI command reaches without a live host, each alone in a new repository.
R="$(new_repo ac14a)"
PYTHONPATH="$ROOT" python3 -B - "$R" <<'PY' >/dev/null 2>&1; check_rc "AC14a BridgeOwner(repo, host) constructs" $?
import sys
from pathlib import Path
from canvas import owner
b = owner.BridgeOwner(Path(sys.argv[1]), "claude-code")
b.log.close()
PY
check_clean "AC14a BridgeOwner.__init__ leaves .cascade/canvas/ invisible to git" "$R" created

R="$(new_repo ac14b)"
PYTHONPATH="$ROOT" python3 -B - "$R" <<'PY' >/dev/null 2>&1; check_rc "AC14b owner.launch() returns a result (the fake host fails)" $?
import sys
from pathlib import Path
from canvas import owner
res = owner.launch(Path(sys.argv[1]), "claude-code", "start", None, timeout=15)
assert isinstance(res, dict), res
PY
check_clean "AC14b owner.launch() leaves .cascade/canvas/ invisible to git" "$R" created

R="$(new_repo ac14c)"
PYTHONPATH="$ROOT" python3 -B - "$R" <<'PY' >/dev/null 2>&1; check_rc "AC14c probe --live with a fake host writes its record" $?
import sys
from pathlib import Path
import canvas.cli as cli

class Caps:
    supported = True
    version = "0.0-fake"
    reason = ""

class FakeHost:
    def capabilities(self):
        return Caps()
    def probe_live(self, repo, read_only):
        return {"gates": {"round_trip": "pass"}}
    def executable_path(self):
        return "/usr/bin/true"

cli.require_host = lambda host: FakeHost()
rc = cli.main(["probe", "--host", "claude-code", "--live", "--repo", sys.argv[1]])
assert rc == 0, rc
assert (Path(sys.argv[1]) / ".cascade/canvas/probe-claude-code.json").is_file()
PY
check_clean "AC14c cmd_probe --live leaves .cascade/canvas/ invisible to git" "$R" created

R="$(new_repo ac14d)"
if publish_graph "$R" ac14d; then
  rm -rf "$R/.cascade/canvas"
  PYTHONPATH="$ROOT" python3 -B - "$R" <<'PY' >/dev/null 2>&1; check_rc "AC14d capture.create_capture() records a capture" $?
import sys
from pathlib import Path
from canvas import capture
rec = capture.create_capture(Path(sys.argv[1]), stage="05b", slice_name="s1", browser_connected=False)
assert (Path(sys.argv[1]) / ".cascade/canvas/captures" / f"{rec['capture_id']}.json").is_file()
PY
  check_clean "AC14d a capture record is invisible to git" "$R" created
else
  bad "AC14d setup failed: context + publish"
fi

# AC12 — release 3.5.13 or later: version files agree; the ## 3.5.13 section and README name the fix; t110 reads its
# own 3.5.12 section. (Version-robust since t118: a later release must not fail this check.)
if python3 - "$ROOT" <<'PY'
import json, re, sys
root = sys.argv[1]
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
assert tuple(int(x) for x in v.split(".")) >= (3, 5, 13), f"VERSION {v} is older than 3.5.13"
assert json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] == v, "claude plugin.json version"
assert json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] == v, "codex plugin.json version"
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
vs = [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"]
assert vs == [v], f"marketplace.json bdd version {vs}"
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.13 .*?(?=^## |\Z)", log, re.M | re.S)
assert m, "CHANGELOG has no ## 3.5.13 section"
entry = m.group(0)
assert "canvas" in entry.lower() and ".cascade/canvas/.gitignore" in entry, "3.5.13 entry lacks canvas or the fix"
readme = open(f"{root}/README.md", encoding="utf-8").read()
assert f"Current release: **{v}**" in readme, "README does not name the current release"
assert "t111–t117 in 3.5.13" in readme and "t110 in 3.5.12" in readme, "README release list lacks 3.5.13 or 3.5.12"
t110 = open(f"{root}/tests/ac/t110_lesson_escalation.sh", encoding="utf-8").read()
assert 'h="## 3.5.12 "' in t110 and 'h="## $v "' not in t110, "t110 AC5 still reads the current version's section"
PY
then
  ok "AC12 release 3.5.13 or later: VERSION, manifests, CHANGELOG, README agree; t110 reads the ## 3.5.12 section"
else
  bad "AC12 release 3.5.13 or later is incomplete"
fi

# AC13 — USAGE.md tells the user that the canvas ignores its own state directory.
if grep -qF '.cascade/canvas/.gitignore' "$ROOT/USAGE.md"; then
  ok "AC13 USAGE.md names .cascade/canvas/.gitignore"
else
  bad "AC13 USAGE.md does not name .cascade/canvas/.gitignore"
fi

echo "T117 $pass/$((pass + fail))"
[[ "$fail" -eq 0 ]]
