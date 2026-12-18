#!/usr/bin/env bash
# AC tests for 05b t131-gate-pre-edge-hop — THE ORACLE for this slice, written at GENERATE before any implementation
# and pinned in docs/cascade/05b-t131-gate-pre-edge-hop.oracle. EXECUTE builds against it and does not edit it.
# Scratch repos with the real tests/, the real git hooks and the real hop_guard. Nothing is stubbed.
# Each fixture is EXECUTE 05b a under the signed list `05b a, 05b b`; the build app.py has a `>=` that a weak oracle
# does not pin (an open survivor) and a strong oracle does.
#   AC1  an open survivor: the human's own loop fails `bash tests/mutants.sh`; the autopilot edge EXECUTE a -> GENERATE b
#        is refused by the real pre-commit (naming `bash tests/mutants.sh`) and by hop_guard alike.
#   AC2  every mutant killed: the human's loop is n/n; hop_guard allows the same edge and the real pre-commit lands it.
#   AC3  t81 holds: on the edge, a validator that runs another repo's mutants (that repo at NONE) still reads that
#        repo's own hop (MUTANTS n/a), so the edge lands.
#   AC4  a pre-split repo (hop state inside the envelope): an open survivor refuses the edge; every mutant killed lands it.
#        RED TWIN: a tests/lib whose gate_hop_file has no root check refuses the same edge.
#   AC4  (also) the pre-split refusal names `bash tests/mutants.sh`.
#   AC5  release 3.5.23 or later in VERSION, the three manifests and README; USAGE.md §B5 names CASCADE_GATE_HOP and
#        still says validators run with both t81 variables unset; CHANGELOG.md names t131.
#   AC6  the human's loop clears inherited gate variables: CASCADE_GATE_HOP=<a NONE file> CASCADE_GATE_ROOT=<repo>
#        does not turn the mutants line green.
#   AC7  the root check uses real paths: the gate loop run through a symlink to the repo, with a goal line that runs
#        the mutants from the real path, still reads the pre-edge hop (FAIL on that line).
#   AC8  a pre-edge file the loop cannot read: the loop refuses (not n/n). A guard; it passes before the slice.
#   AC9  a caller-set CASCADE_HOPSTATE naming another stage (EXECUTE 06) leaves no receipt for the real hop
#        (EXECUTE 05b), so the Stop hook's accept check stays shut. A guard; it passes before the slice.
# v2, after the first critic (C1–C9): AC3 red twin, AC4 names the line, AC5 stronger, AC6, AC7, AC8.
# v3, after the second critic (C1–C7): AC3 inner repos share the outer path's prefix; AC6 also runs the reader with
# only CASCADE_GATE_HOP set; AC8 is named a guard; AC9.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_GATE_HOP CASCADE_GATE_ROOT CASCADE_HUMAN BDD_LOOP_LOCKED \
      PLUGIN_ROOT BDD_HOOK_HOST CLAUDE_PLUGIN_ROOT BDD_MUTANT_RUN MUTANTS_MAX MUTANTS_TIMEOUT
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_AUTO_REFRESH=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export DSHARP_CACHE=off BDD_LOOP_RUNNER=shell BDD_LOOP_CACHE=off
fail=0; nfail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; nfail=$((nfail + 1)); fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
HS=docs/cascade/hop-state.md
ENV=docs/cascade/envelope.md
LIST='AUTOPILOT: 05b a, 05b b'
WEAK='python3 -c "import app; assert app.fee(5) == 1"'
STRONG='python3 -c "import app; assert app.fee(5) == 1 and app.fee(99) == 1 and app.fee(100) == 2"'

hopf() {  # hopf <dir> — the file that holds the hop lines (split: hop-state.md; pre-split: envelope.md)
  [[ -f "$1/$HS" ]] && echo "$HS" || echo "$ENV"
}
move() {  # move <dir> <HOP> <SLICE> — rewrite the hop lines in place
  local f; f="$(hopf "$1")"
  sed -i.bak "s/^CURRENT_HOP:.*/CURRENT_HOP: $2/; s/^CURRENT_SLICE:.*/CURRENT_SLICE: $3/" "$1/$f" && rm -f "$1/$f.bak"
}
g() {  # g <dir> <WEAK|STRONG> [split|presplit] [extra validator] — EXECUTE 05b a, built, goal committed, hooks wired
  local d="$1" check="$2" kind="${3:-split}" extra="${4:-}"; rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests/ac" "$d/.claude"
  cp -R "$ROOT/.githooks" "$d/.githooks"; cp -R "$ROOT/tests/lib" "$d/tests/lib"; cp -R "$ROOT/.claude/hooks" "$d/.claude/hooks"
  for f in loop.sh oracle.sh critique.sh diverge.sh mutants.sh switch.sh; do cp "$ROOT/tests/$f" "$d/tests/" 2>/dev/null; done
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n__pycache__/\n' > "$d/.gitignore"
  printf '# skills\n' > "$d/docs/cascade/skill-binding.md"
  for s in a b; do echo '# spec' > "$d/docs/cascade/05b-$s.md"; done
  local hop; hop="$(printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n\n<EDIT>\n%s\n</EDIT>\n' "$LIST")"
  if [[ "$kind" == split ]]; then
    printf '%s\n' "$hop" > "$d/$HS"; printf '# envelope\n\n## Laws\n\nnone\n\n<EDIT>\n</EDIT>\n' > "$d/$ENV"
  else
    printf '%s\n\n## Laws\n\nnone\n' "$hop" > "$d/$ENV"
  fi
  printf 'def fee(amount):\n    return 0\n' > "$d/app.py"
  printf '#!/usr/bin/env bash\nset -e\ncd "$(dirname "$0")/../.."\n%s\n' "$check" > "$d/tests/ac/a.sh"
  ( cd "$d" && git init -q && git symbolic-ref HEAD refs/heads/main && git add -A \
      && git -c core.hooksPath=/dev/null commit -qm init \
      && bash tests/oracle.sh --write --run "bash tests/ac/a.sh" --run "bash tests/mutants.sh" tests/ac/a.sh >/dev/null 2>&1 \
      && git add -A && git -c core.hooksPath=/dev/null commit -qm pin )
  move "$d" EXECUTE a; ( cd "$d" && git add -A && git -c core.hooksPath=/dev/null commit -qm "EXECUTE 05b a" )
  printf 'def fee(amount):\n    if amount >= 100:\n        return 2\n    return 1\n' > "$d/app.py"
  { printf '# goal\n\n```\nGOAL_STAGE: 05b\nGOAL_SLICE: a\nVALIDATOR: bash tests/ac/a.sh\nVALIDATOR: bash tests/mutants.sh\n'
    [[ -n "$extra" ]] && printf 'VALIDATOR: %s\n' "$extra"; printf '```\n'; } > "$d/docs/cascade/goal.md"
  ( cd "$d" && git add -A && git -c core.hooksPath=/dev/null commit -qm build && git config core.hooksPath .githooks )
}
edge() {  # edge <dir> <HOP> <SLICE> — commit the hop move through the real pre-commit; sets RC, ERR; resets when refused
  move "$1" "$2" "$3"
  ( cd "$1" && git add -A && git commit -qm "agent: $2 05b $3" </dev/null >/dev/null 2>"$TMP/err" ); RC=$?
  ERR="$(cat "$TMP/err")"; [[ "$RC" -ne 0 ]] && ( cd "$1" && git reset -q --hard HEAD )
  return 0
}
guard() {  # guard <dir> <HOP> <SLICE> — hop_guard's verdict on an Edit of the hop lines (no human present: deny)
  local d="$1" f; f="$(hopf "$d")"
  python3 - "$d" "$f" "$2" "$3" <<'PY' | ( cd "$d" && python3 -B .claude/hooks/hop_guard.py ) 2>/dev/null
import json, os, sys
d, rel, hop, sl = sys.argv[1:5]
print(json.dumps({"hook_event_name": "PreToolUse", "tool_name": "Edit", "cwd": d, "permission_mode": "bypassPermissions",
                  "tool_input": {"file_path": os.path.join(d, rel),
                                 "old_string": "CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a",
                                 "new_string": f"CURRENT_HOP: {hop}\nCURRENT_STAGE: 05b\nCURRENT_SLICE: {sl}"}}))
PY
}
denied() { grep -q '"permissionDecision": *"deny"' <<<"$1"; }

# ---- AC1 an open survivor refuses the forward edge, at both layers ------------------------------------------------
ok=1
D="$TMP/ac1"; g "$D" "$WEAK"
out="$(cd "$D" && bash tests/loop.sh 2>&1)"
grep -q '^FAIL  bash tests/mutants.sh' <<<"$out" || { ok=0; echo "      fixture: the human's loop does not fail the mutants line: $(tail -3 <<<"$out")"; }
o="$(guard "$D" GENERATE b)"
denied "$o" || { ok=0; echo "      hop_guard allowed EXECUTE a -> GENERATE b with an open survivor: ${o:-<no output>}"; }
edge "$D" GENERATE b
[[ "$RC" -ne 0 ]] || { ok=0; echo "      the real pre-commit let EXECUTE a -> GENERATE b land with an open survivor"; }
[[ "$RC" -eq 0 ]] || grep -q 'bash tests/mutants.sh' <<<"$ERR" || { ok=0; echo "      the refusal does not name the mutants line: $(tail -4 <<<"$ERR")"; }
t AC1 "$ok" "an open survivor: hop_guard and the real pre-commit both refuse EXECUTE a -> GENERATE b, naming bash tests/mutants.sh"

# ---- AC2 every mutant killed: the edge lands -----------------------------------------------------------------------
ok=1
D="$TMP/ac2"; g "$D" "$STRONG"
out="$(cd "$D" && bash tests/loop.sh 2>&1)"
grep -q '^LOOP 2/2' <<<"$out" || { ok=0; echo "      fixture: the human's loop is not 2/2: $(tail -4 <<<"$out")"; }
o="$(guard "$D" GENERATE b)"
[[ -z "$o" ]] || { ok=0; echo "      hop_guard did not allow the n/n edge: $o"; }
edge "$D" GENERATE b
[[ "$RC" -eq 0 ]] || { ok=0; echo "      the real pre-commit refused the n/n edge: $(tail -4 <<<"$ERR")"; }
t AC2 "$ok" "every mutant killed: hop_guard allows and the real pre-commit lands EXECUTE a -> GENERATE b"

# ---- AC3 t81: another repo's validator reads that repo's hop -------------------------------------------------------
ok=1
IN="$TMP/ac3-inner"; g "$IN" "$WEAK"; move "$IN" NONE a; ( cd "$IN" && git add -A && git -c core.hooksPath=/dev/null commit -qm none )
o="$(cd "$IN" && bash tests/mutants.sh 2>&1)"
grep -q 'MUTANTS n/a' <<<"$o" || { ok=0; echo "      fixture: the inner repo at NONE is not n/a: $o"; }
D="$TMP/ac3"; g "$D" "$STRONG" split "cd $IN && bash tests/mutants.sh"
edge "$D" GENERATE b
[[ "$RC" -eq 0 ]] || { ok=0; echo "      a validator on another repo read this repo's pre-edge hop: $(tail -4 <<<"$ERR")"; }
TW="$TMP/twin3"; rm -rf "$TW"; cp -R "$ROOT/tests/lib" "$TW"
if python3 - "$TW/laws.py" <<'PY2'
import sys
p = sys.argv[1]; s = open(p).read(); old = "if f and r and os.path.realpath(r) == os.path.realpath(root):"
if old not in s: sys.exit(1)
open(p, "w").write(s.replace(old, "if f:", 1))
PY2
then
  INT="$TMP/ac3t-inner"; g "$INT" "$WEAK"; move "$INT" NONE a; rm -rf "$INT/tests/lib"; cp -R "$TW" "$INT/tests/lib"
  ( cd "$INT" && git add -A && git -c core.hooksPath=/dev/null commit -qm twin )
  D="$TMP/ac3t"; g "$D" "$STRONG" split "cd $INT && bash tests/mutants.sh"; rm -rf "$D/tests/lib"; cp -R "$TW" "$D/tests/lib"
  ( cd "$D" && git add -A && git -c core.hooksPath=/dev/null commit -qm twin )
  edge "$D" GENERATE b
  [[ "$RC" -ne 0 ]] || { ok=0; echo "      red twin did not go red: with no root check the other repo's mutants still read their own hop"; }
else
  ok=0; echo "      red twin: tests/lib/laws.py has no root check line 'if f and r and os.path.realpath(r) == os.path.realpath(root):'"
fi
t AC3 "$ok" "the pre-edge hop reaches only this repo's readers: another repo's mutants (at NONE) stay n/a and the edge lands"

# ---- AC4 a pre-split repo ------------------------------------------------------------------------------------------
ok=1
D="$TMP/ac4w"; g "$D" "$WEAK" presplit; edge "$D" GENERATE b
[[ "$RC" -ne 0 ]] || { ok=0; echo "      pre-split: the real pre-commit let the edge land with an open survivor"; }
[[ "$RC" -eq 0 ]] || grep -q 'bash tests/mutants.sh' <<<"$ERR" || { ok=0; echo "      pre-split: the refusal does not name the mutants line: $(tail -4 <<<"$ERR")"; }
D="$TMP/ac4s"; g "$D" "$STRONG" presplit; edge "$D" GENERATE b
[[ "$RC" -eq 0 ]] || { ok=0; echo "      pre-split: the real pre-commit refused the n/n edge: $(tail -4 <<<"$ERR")"; }
t AC4 "$ok" "a pre-split repo: an open survivor refuses the edge; every mutant killed lands it"

# ---- AC5 release and docs ------------------------------------------------------------------------------------------
ok=1
v="$(cat "$ROOT/VERSION")"
python3 -c 'import sys; a=tuple(map(int,sys.argv[1].split("."))); sys.exit(0 if a >= (3,5,23) else 1)' "$v" \
  || { ok=0; echo "      VERSION $v is before 3.5.23"; }
for f in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -q "\"version\": \"$v\"" "$ROOT/$f" || { ok=0; echo "      $f does not carry version $v"; }
done
grep -q "Current release: \*\*$v\*\*" "$ROOT/README.md" || { ok=0; echo "      README.md does not name release $v"; }
b5="$(awk '/^### B5\. /{p=1;print;next} /^### B[0-9]+\. /{p=0} p' "$ROOT/USAGE.md")"
grep -q 'CASCADE_GATE_HOP' <<<"$b5" || { ok=0; echo "      USAGE.md §B5 does not name CASCADE_GATE_HOP"; }
grep -q 'CASCADE_GATE_ROOT' <<<"$b5" || { ok=0; echo "      USAGE.md §B5 does not name CASCADE_GATE_ROOT"; }
grep -q 'both variables unset' <<<"$b5" || { ok=0; echo "      USAGE.md §B5 no longer says validators run with both variables unset"; }
grep -q 't131' "$ROOT/CHANGELOG.md" || { ok=0; echo "      CHANGELOG.md has no t131 entry"; }
t AC5 "$ok" "release 3.5.23 or later everywhere; USAGE.md §B5 names both gate variables and keeps the t81 unset; CHANGELOG.md has t131"

# ---- AC6 inherited gate variables do not reach the human's loop -----------------------------------------------------
ok=1
D="$TMP/ac6"; g "$D" "$WEAK"
printf 'CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: a\n' > "$TMP/none.md"
out="$(cd "$D" && CASCADE_GATE_HOP="$TMP/none.md" CASCADE_GATE_ROOT="$D" bash tests/loop.sh 2>&1)"
grep -q '^FAIL  bash tests/mutants.sh' <<<"$out" || { ok=0; echo "      inherited gate variables turned the mutants line green: $(tail -3 <<<"$out")"; }
out="$(cd "$D" && CASCADE_GATE_HOP="$TMP/none.md" bash tests/mutants.sh 2>&1)"; rc=$?
[[ "$rc" -ne 0 ]] && ! grep -q 'MUTANTS n/a' <<<"$out" || { ok=0; echo "      the mutants read CASCADE_GATE_HOP with no CASCADE_GATE_ROOT: $(tail -1 <<<"$out")"; }
t AC6 "$ok" "the loop clears inherited CASCADE_GATE_HOP/CASCADE_GATE_ROOT: a NONE file does not turn the mutants line green"

# ---- AC7 real paths ------------------------------------------------------------------------------------------------
ok=1
D="$TMP/ac7"; g "$D" "$WEAK" split "cd $(cd -P "$TMP" && pwd -P)/ac7 && bash tests/mutants.sh"
cp "$D/$HS" "$TMP/before7"; move "$D" GENERATE b; ln -s "$D" "$TMP/link7"
out="$(cd "$TMP/link7" && CASCADE_HOPSTATE="$TMP/before7" bash tests/loop.sh 2>&1)"
grep -q "^FAIL  cd .*/ac7 && bash tests/mutants.sh" <<<"$out" \
  || { ok=0; echo "      through a symlinked root, the real-path mutants line read the after-edge hop: $(grep -E '^(PASS|FAIL)' <<<"$out" | tail -4)"; }
t AC7 "$ok" "the root check compares real paths: a gate loop run through a symlink still gives the real-path mutants the pre-edge hop"

# ---- AC8 an unreadable pre-edge file fails closed ------------------------------------------------------------------
ok=1
D="$TMP/ac8"; g "$D" "$WEAK"; move "$D" GENERATE b
out="$(cd "$D" && CASCADE_HOPSTATE="$TMP/missing.md" bash tests/loop.sh 2>&1)"; rc=$?
[[ "$rc" -ne 0 ]] && ! grep -qE '^LOOP ([0-9]+)/\1$' <<<"$out" || { ok=0; echo "      a missing pre-edge file gave a green loop: $(tail -2 <<<"$out")"; }
t AC8 "$ok" "a pre-edge file the loop cannot read: the loop refuses (not n/n)"

# ---- AC9 a forged pre-edge state unlocks nothing ------------------------------------------------------------------
ok=1
D="$TMP/ac9"; g "$D" "$WEAK"
printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 06\nCURRENT_SLICE: a\n' > "$TMP/forged9.md"
rm -f "$D/.cascade/loop-receipt"
( cd "$D" && CASCADE_HOPSTATE="$TMP/forged9.md" bash tests/loop.sh >/dev/null 2>&1 )
r="$(cat "$D/.cascade/loop-receipt" 2>/dev/null || true)"
[[ "$r" != "EXECUTE 05b "* ]] || { ok=0; echo "      a forged EXECUTE 06 state wrote a receipt for the real hop: $r"; }
t AC9 "$ok" "a caller-set CASCADE_HOPSTATE (EXECUTE 06) leaves no receipt for the real hop EXECUTE 05b"

[[ "$fail" -eq 0 ]] && echo "T131 AC all PASS" || { echo "T131 AC FAILED ($nfail)"; exit 1; }
