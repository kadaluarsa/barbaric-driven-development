#!/usr/bin/env bash
# AC tests for 05b t132-regress-dup-mutants — THE ORACLE for this slice, written at GENERATE before any implementation
# and pinned in docs/cascade/05b-t132-regress-dup-mutants.oracle. EXECUTE builds against it and does not edit it.
# Scratch repos with the real tests/loop.sh, tests/regress.sh and tests/lib. Nothing is stubbed.
# Each fixture is EXECUTE 05b x with no law. `bash c.sh <word>` appends <word> to a count file outside the repo and
# fails only for the word `bad`, so a count is how often a line really ran.
#   AC1  a goal line that passed alone earlier in this loop is not run again by `tests/regress.sh # standing`: the
#        count is 1, the regress log prints `SKIP  in goal  bash c.sh a` and `REGRESS 1/1 (1 in goal`, LOOP 3/3.
#   AC2  regress alone (no loop) runs every line: no SKIP, the count goes up for each line.
#   AC3  --gate and --ci never skip, even when the caller sets BDD_LOOP_PASSED and BDD_LOOP_ROOT to this repo.
#   AC4  the loop does not pass on an inherited BDD_LOOP_PASSED: a goal without `bash c.sh a` still runs it in regress.
#   AC5  only a PASS counts: a goal line that failed is run again by regress (count 2), and the loop is not n/n.
#   AC6  order: a regress line before the goal line runs everything (count 2); nothing passed yet.
#   AC7  root binding: a goal line that runs another repo's regress.sh (--root) runs that repo's line, not a SKIP.
#   AC8  exact command: a goal line `bash c.sh a # standing` does not skip the regress line `bash c.sh a`.
#   AC10 spaces: a goal line `bash c.sh  a` (two spaces) skips the regress line `bash c.sh a`; this repo's regress.md
#        has the line `REGRESS: bash tests/mutants.sh` that the 05b goal line `bash tests/mutants.sh` matches.
#   AC9  release 3.5.25 or later in VERSION, the three manifests and README; USAGE.md §B17 names `SKIP  in goal`
#        and says --gate and --ci never skip; CHANGELOG.md names t132.
# v2, after the critic (C1–C10): AC3 work-mode --shard never skips (C8); AC4 also with the regress line first in the
# goal, where the loop's list is empty (C4); AC10 (C2).
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_GATE_HOP CASCADE_GATE_ROOT CASCADE_HUMAN BDD_LOOP_LOCKED \
      BDD_LOOP_PASSED BDD_LOOP_ROOT BDD_REGRESS_LINES PLUGIN_ROOT BDD_HOOK_HOST CLAUDE_PLUGIN_ROOT BDD_MUTANT_RUN
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_AUTO_REFRESH=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export DSHARP_CACHE=off BDD_LOOP_RUNNER=shell BDD_LOOP_CACHE=off
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# f <dir> <regress lines, \n-separated> <goal validators, \n-separated> — EXECUTE 05b x, committed, no hooks
f() {
  local d="$1" reg="$2" goal="$3"; rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests"
  cp -R "$ROOT/tests/lib" "$d/tests/lib"; cp "$ROOT/tests/loop.sh" "$ROOT/tests/regress.sh" "$d/tests/"
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n__pycache__/\n' > "$d/.gitignore"
  printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: x\n\n<EDIT>\nAUTOPILOT:\n</EDIT>\n' > "$d/docs/cascade/hop-state.md"
  printf '# envelope\n\n## Laws\n\nnone\n\n<EDIT>\n</EDIT>\n' > "$d/docs/cascade/envelope.md"
  printf '#!/usr/bin/env bash\necho "$1" >> "%s/count"\n[[ "$1" != bad ]]\n' "$d.out" > "$d/c.sh"
  { printf '# regress\n\n'; printf '%s\n' "$reg" | sed 's/^/REGRESS: /'; } > "$d/docs/cascade/regress.md"
  { printf '# goal\n\nGOAL_STAGE: 05b\nGOAL_SLICE: x\n'; printf '%s\n' "$goal" | sed 's/^/VALIDATOR: /'; } > "$d/docs/cascade/goal.md"
  rm -rf "$d.out"; mkdir -p "$d.out"
  ( cd "$d" && git init -q && git symbolic-ref HEAD refs/heads/main && git add -A && git -c core.hooksPath=/dev/null commit -qm init )
}
cnt() { local c; c="$(grep -cx "$2" "$1.out/count" 2>/dev/null)"; echo "${c:-0}"; }   # cnt <dir> <word>
rlog() { cat "$1"/.cascade/loop/*.log 2>/dev/null; }             # every goal line's log of the last loop

# AC1 — the duplicate is skipped, and only it
d="$TMP/ac1"; f "$d" $'bash c.sh a\nbash c.sh b' $'bash c.sh a\nbash c.sh g\nbash tests/regress.sh # standing'
out="$(cd "$d" && bash tests/loop.sh 2>&1)"
t AC1 "$([[ "$(cnt "$d" a)" == 1 && "$(cnt "$d" b)" == 1 && "$(cnt "$d" g)" == 1 ]] && echo 1 || echo 0)" \
  "a ran $(cnt "$d" a)x (want 1), b $(cnt "$d" b)x (want 1)"
t AC1 "$(grep -q 'LOOP 3/3' <<<"$out" && echo 1 || echo 0)" "the loop is 3/3"
t AC1 "$(rlog "$d" | grep -qxF 'SKIP  in goal  bash c.sh a' && echo 1 || echo 0)" "regress prints SKIP  in goal  bash c.sh a"
t AC1 "$(rlog "$d" | grep -qF 'REGRESS 1/1 (1 in goal' && echo 1 || echo 0)" "regress prints REGRESS 1/1 (1 in goal …"
t AC1 "$(rlog "$d" | grep -qxF 'PASS  bash c.sh b' && echo 1 || echo 0)" "regress still runs bash c.sh b"

# AC2 — regress alone runs every line
d="$TMP/ac2"; f "$d" $'bash c.sh a\nbash c.sh b' 'bash c.sh a'
out="$(cd "$d" && bash tests/regress.sh 2>&1)"
t AC2 "$([[ "$(cnt "$d" a)" == 1 && "$(cnt "$d" b)" == 1 ]] && ! grep -q SKIP <<<"$out" && grep -q 'REGRESS 2/2$' <<<"$out" && echo 1 || echo 0)" \
  "no SKIP, REGRESS 2/2, each line ran once"

# AC3 — the merge gate and CI never skip, whatever the caller sets
d="$TMP/ac3"; f "$d" $'bash c.sh a\nbash c.sh b' 'bash c.sh a'
for m in --gate --ci; do
  rm -f "$d.out/count"
  out="$(cd "$d" && BDD_LOOP_PASSED='bash c.sh a' BDD_LOOP_ROOT="$d" bash tests/regress.sh "$m" 2>&1)"
  t AC3 "$([[ "$(cnt "$d" a)" == 1 ]] && ! grep -q 'in goal' <<<"$out" && grep -q 'REGRESS 2/2' <<<"$out" && echo 1 || echo 0)" \
    "$m runs bash c.sh a (ran $(cnt "$d" a)x) and prints no SKIP"
done
rm -f "$d.out/count"
out="$(cd "$d" && BDD_LOOP_PASSED='bash c.sh a' BDD_LOOP_ROOT="$d" bash tests/regress.sh 2>&1)"
t AC3 "$(grep -qxF 'SKIP  in goal  bash c.sh a' <<<"$out" && echo 1 || echo 0)" \
  "the same variables in work mode do skip (so the --gate/--ci check is what stops it)"
out="$(cd "$d" && BDD_LOOP_PASSED='bash c.sh a' bash tests/regress.sh 2>&1)"
t AC3 "$(! grep -q 'in goal' <<<"$out" && grep -q 'REGRESS 2/2' <<<"$out" && echo 1 || echo 0)" \
  "BDD_LOOP_PASSED without BDD_LOOP_ROOT skips nothing"
rm -f "$d.out/count"
out="$(cd "$d" && BDD_LOOP_PASSED='bash c.sh a' BDD_LOOP_ROOT="$d" bash tests/regress.sh --shard 1/1 2>&1)"
t AC3 "$([[ "$(cnt "$d" a)" == 1 ]] && ! grep -q 'in goal' <<<"$out" && echo 1 || echo 0)" \
  "a work-mode --shard run skips nothing (ran $(cnt "$d" a)x)"

# AC4 — the loop sets the list itself; an inherited one is not used
d="$TMP/ac4"; f "$d" 'bash c.sh a' $'bash c.sh g\nbash tests/regress.sh # standing'
out="$(cd "$d" && BDD_LOOP_PASSED='bash c.sh a' BDD_LOOP_ROOT="$d" bash tests/loop.sh 2>&1)"
t AC4 "$([[ "$(cnt "$d" a)" == 1 ]] && ! rlog "$d" | grep -q 'in goal' && echo 1 || echo 0)" \
  "an inherited BDD_LOOP_PASSED does not skip bash c.sh a (ran $(cnt "$d" a)x)"

d="$TMP/ac4b"; f "$d" 'bash c.sh a' $'bash tests/regress.sh # standing\nbash c.sh g'
out="$(cd "$d" && BDD_LOOP_PASSED='bash c.sh a' BDD_LOOP_ROOT="$d" bash tests/loop.sh 2>&1)"
t AC4 "$([[ "$(cnt "$d" a)" == 1 ]] && ! rlog "$d" | grep -q 'in goal' && echo 1 || echo 0)" \
  "with regress first (an empty list) an inherited BDD_LOOP_PASSED still skips nothing (ran $(cnt "$d" a)x)"

# AC5 — only a PASS counts
d="$TMP/ac5"; f "$d" 'bash c.sh bad' $'bash c.sh bad\nbash tests/regress.sh # standing'
out="$(cd "$d" && bash tests/loop.sh 2>&1)"
t AC5 "$([[ "$(cnt "$d" bad)" == 2 ]] && ! grep -q 'LOOP 2/2' <<<"$out" && echo 1 || echo 0)" \
  "a failed goal line runs again in regress (ran $(cnt "$d" bad)x, want 2) and the loop is not 2/2"

# AC6 — only lines that passed before the regress line count
d="$TMP/ac6"; f "$d" 'bash c.sh a' $'bash tests/regress.sh # standing\nbash c.sh a'
out="$(cd "$d" && bash tests/loop.sh 2>&1)"
t AC6 "$([[ "$(cnt "$d" a)" == 2 ]] && grep -q 'LOOP 2/2' <<<"$out" && echo 1 || echo 0)" \
  "regress before the goal line runs it (ran $(cnt "$d" a)x, want 2)"

# AC7 — the list is bound to this repo's root
o="$TMP/ac7other"; f "$o" 'bash c.sh a' 'bash c.sh a'
d="$TMP/ac7"; f "$d" 'bash c.sh z' $'bash c.sh a\nbash tests/regress.sh --root '"$o"
out="$(cd "$d" && bash tests/loop.sh 2>&1)"
t AC7 "$([[ "$(cnt "$o" a)" == 1 ]] && ! rlog "$d" | grep -q 'in goal' && grep -q 'LOOP 2/2' <<<"$out" && echo 1 || echo 0)" \
  "another repo's regress runs its bash c.sh a (ran $(cnt "$o" a)x, want 1)"

# AC8 — the command must be the same text
d="$TMP/ac8"; f "$d" 'bash c.sh a' $'bash c.sh a # standing\nbash tests/regress.sh # standing'
out="$(cd "$d" && bash tests/loop.sh 2>&1)"
t AC8 "$([[ "$(cnt "$d" a)" == 2 ]] && ! rlog "$d" | grep -q 'in goal' && echo 1 || echo 0)" \
  "'bash c.sh a # standing' does not skip 'bash c.sh a' (ran $(cnt "$d" a)x, want 2)"

# AC10 — spaces do not matter, and the real mutants lines match
d="$TMP/ac10"; f "$d" 'bash c.sh a' $'bash c.sh  a\nbash tests/regress.sh # standing'
out="$(cd "$d" && bash tests/loop.sh 2>&1)"
t AC10 "$([[ "$(cnt "$d" a)" == 1 ]] && rlog "$d" | grep -qxF 'SKIP  in goal  bash c.sh a' && echo 1 || echo 0)" \
  "goal 'bash c.sh  a' skips regress 'bash c.sh a' (ran $(cnt "$d" a)x, want 1)"
t AC10 "$(grep -qx 'REGRESS: bash tests/mutants.sh' "$ROOT/docs/cascade/regress.md" && echo 1 || echo 0)" \
  "regress.md has REGRESS: bash tests/mutants.sh, the text of the 05b goal line"

# AC9 — release and docs
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,25] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || ok=0
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qF "\"$ver\"" "$ROOT/$m" || ok=0
done
grep -qF "**$ver**" "$ROOT/README.md" || ok=0
t AC9 "$ok" "release $ver >= 3.5.25 in VERSION, the three manifests and README"
b17="$(awk '/^### B17\./{p=1; print; next} /^### /{p=0} p' "$ROOT/USAGE.md")"
t AC9 "$(grep -qF 'SKIP  in goal' <<<"$b17" && grep -q -- '--gate' <<<"$b17" && grep -q -- '--ci' <<<"$b17" && grep -qi 'never skip' <<<"$b17" && echo 1 || echo 0)" \
  "USAGE.md §B17 names SKIP  in goal and says --gate and --ci never skip"
t AC9 "$(grep -q 't132' "$ROOT/CHANGELOG.md" && echo 1 || echo 0)" "CHANGELOG.md names t132"

[[ "$fail" -eq 0 ]] && echo "T132 AC PASSED" || { echo "T132 AC FAILED"; exit 1; }
