#!/usr/bin/env bash
# AC tests for 05b t130-autopilot-sendback — THE ORACLE for this slice, written at GENERATE before any implementation
# and pinned in docs/cascade/05b-t130-autopilot-sendback.oracle. EXECUTE builds against it and does not edit it.
# Scratch repos with the real pre-commit hook wired. tests/loop.sh is a stub that prints a chosen loop output, so the
# autopilot gate (tests/lib/autopilot.py decide()) is judged on its own; AC5 runs the real tests/mutants.sh.
#   AC1  the trigger: under a signed list, EXECUTE 05b a -> GENERATE 05b a lands through the real pre-commit when the
#        only failing goal line is `bash tests/mutants.sh` and its log names an open survivor; autopilot.py's
#        stderr names the ids and the count (`send-back 1/2`);
#        status is then `next EXECUTE 05b a`. Also on the list's last entry.
#   AC2  not a trigger: another FAIL line, a mutants FAIL with no survivor, LOOP REFUSED, a loop at n/n, no signed
#        list, an off-list hop, a stage-10 entry. Each is refused, and the reason says it is not an autopilot send-back.
#   AC3  the limit: 2 same-slice EXECUTE -> GENERATE moves in the hop-state history (of any kind) refuse a third,
#        naming SENDBACK_AUTO_MAX and the survivor ids; a committed signed `- SENDBACK_AUTO_MAX: 3` allows it;
#        `- SENDBACK_AUTO_MAX: 0` turns it off; a value only in the working tree or outside <EDIT> is ignored.
#   AC4  the forward edges do not change: EXECUTE a -> GENERATE b still needs loop n/n; a send-back is not an accept.
#   AC5  the mutation base: on an EXECUTE that follows an autopilot send-back, tests/mutants.sh mutates the lines that
#        the slice's first EXECUTE added (a weak oracle has a survivor), not "nothing to mutate"; without a send-back
#        the base is the hop's own opening commit, as before.
#   AC6  two kinds in the report: tests/patterns.sh counts `cascade: autopilot send back` commits as git SENDBACK_AUTO
#        and `cascade: send back` commits as git SENDBACK, in separate groups.
#   AC7  docs: the three barbar.md copies and USAGE.md §B32 name the trigger, SENDBACK_AUTO, the commit subject and
#        SENDBACK_AUTO_MAX; I15, AGENTS.md rule 7 and hop-state.md's AUTOPILOT row name the send-back edge (the human
#        signs them); release 3.5.23 or later.
#   AC8  end to end, no stubs: with an open survivor, the real pre-commit refuses EXECUTE a -> GENERATE b and lands
#        EXECUTE a -> GENERATE a. Needs t131 (the gate's validators read the pre-edge hop).
#   v3 (human send-back 1, 2026-12-18): AC7 reads each rule as a block and needs add-only edits (t102 AC4); AC5 adds a
#   hop-state edit inside the hop, which must not move the mutation base.
# v2, after the critic (C1–C9) and the human's answers of 2026-12-17: only open survivors (`FAIL  survivor <id>`)
# trigger and are named (C7); the count restarts when the AUTOPILOT line is re-signed (C8).
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_HUMAN BDD_LOOP_LOCKED PLUGIN_ROOT BDD_HOOK_HOST CLAUDE_PLUGIN_ROOT \
      BDD_MUTANT_RUN MUTANTS_MAX MUTANTS_TIMEOUT SENDBACK_AUTO_MAX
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

hs() {  # hs <dir> <HOP> <STAGE> <SLICE> <list line> — write the hop state
  printf 'CURRENT_HOP: %s\nCURRENT_STAGE: %s\nCURRENT_SLICE: %s\n\n<EDIT>\n%s\n</EDIT>\n' "$2" "$3" "$4" "$5" > "$1/$HS"
}
envelope() {  # envelope <dir> [signed line…]
  local d="$1"; shift
  { printf '# envelope\n\n## Laws\n\nnone\n\n<EDIT>\n'; local l; for l in "$@"; do printf '%s\n' "$l"; done
    printf '</EDIT>\n'; } > "$d/$ENV"
}
# The stub loop: prints .stub/loop.out, exits .stub/loop.rc. Its mutants log is .cascade/loop/mutants.log.
STUB='#!/usr/bin/env bash
cd "$(dirname "$0")/.."
cat .stub/loop.out; exit "$(cat .stub/loop.rc)"'
loop_says() {  # loop_says <dir> <rc> <output> [mutants log]
  mkdir -p "$1/.stub" "$1/.cascade/loop"; printf '%s\n' "$3" > "$1/.stub/loop.out"; echo "$2" > "$1/.stub/loop.rc"
  printf '%s\n' "${4:-}" > "$1/.cascade/loop/mutants.log"
}
SURV='MUTANT  0a1b2c3d  SURVIVED          app.py:3  flip-cmp  `if amount >= 100:`
MUTANT  5555aaaa  SURVIVED          app.py:6  delete  `return 1`
MUTANT  9f8e7d6c  KILLED            app.py:9  not-drop  `if not vip`
FAIL  survivor 0a1b2c3d: app.py:3 flip-cmp passes the oracle — strengthen the oracle (send back to GENERATE)
MUTANTS 1/3 killed'
ANSWERED='MUTANT  5555aaaa  SURVIVED          app.py:6  delete  `return 1`
MUTANT  9f8e7d6c  KILLED            app.py:9  not-drop  `if not vip`
FAIL  the frozen manifest moved
MUTANTS 1/2 killed'
ONLY_MUT='PASS  bash tests/ac/a.sh
FAIL  bash tests/mutants.sh
      | MUTANTS 1/2 killed
      log: .cascade/loop/mutants.log
LOOP 1/2'
mk() {  # mk <dir> <stage> <slice> [list] — repo at NONE, hooks wired; then history GENERATE -> EXECUTE of <slice>
  local d="$1" st="$2" sl="$3" list="${4-$LIST}"; rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests"
  cp -R "$ROOT/.githooks" "$d/.githooks"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '%s\n' "$STUB" > "$d/tests/loop.sh"
  printf '.cascade/\n.stub/\n__pycache__/\n' > "$d/.gitignore"
  envelope "$d" ${SIGNED:+"$SIGNED"}
  printf '# skills\n' > "$d/docs/cascade/skill-binding.md"
  for s in a b; do echo '# spec' > "$d/docs/cascade/05b-$s.md"; done
  echo '| x |' > "$d/docs/cascade/10-audit.md"
  hs "$d" NONE 00 - "$list"
  ( cd "$d" && git init -q && git symbolic-ref HEAD refs/heads/main && git add -A \
      && git -c core.hooksPath=/dev/null commit -qm init && git config core.hooksPath .githooks )
  step "$d" GENERATE "$st" "$sl"; step "$d" EXECUTE "$st" "$sl"
}
step() {  # step <dir> <HOP> <STAGE> <SLICE> — a history commit without hooks (the past, not under test)
  local list; list="$(grep '^AUTOPILOT:' "$1/$HS" || true)"
  hs "$1" "$2" "$3" "$4" "$list"; ( cd "$1" && git add -A && git -c core.hooksPath=/dev/null commit -qm "$2 $3 $4" >/dev/null )
}
edge() {  # edge <dir> <HOP> <STAGE> <SLICE> [subject] — commit the move through the real pre-commit; sets RC, ERR
  local d="$1" list; list="$(grep '^AUTOPILOT:' "$d/$HS" || true)"
  hs "$d" "$2" "$3" "$4" "$list"
  ( cd "$d" && git add -A && git commit -qm "${5:-agent: $2 $3 $4}" </dev/null >/dev/null 2>"$TMP/err" ); RC=$?
  ERR="$(cat "$TMP/err")"; [[ "$RC" -ne 0 ]] && ( cd "$d" && git reset -q --hard HEAD )
  return 0
}
decide() {  # decide <dir> <HOP> <STAGE> <SLICE> — autopilot.py's verdict on the working-tree move; sets RC, ERR
  local d="$1" list; list="$(grep '^AUTOPILOT:' "$d/$HS" || true)"
  cp "$d/$HS" "$TMP/before"; hs "$d" "$2" "$3" "$4" "$list"; cp "$d/$HS" "$TMP/after"; cp "$TMP/before" "$d/$HS"
  python3 -B "$d/tests/lib/autopilot.py" "$TMP/before" "$TMP/after" "$d" 2>"$TMP/err" >/dev/null; RC=$?
  ERR="$(cat "$TMP/err")"; return 0
}
status() { python3 -B "$1/tests/lib/autopilot.py" --status "$1"; }
NOT_AUTO='not an autopilot send-back'

# ---- AC1 the trigger ---------------------------------------------------------------------------------------------
ok=1
D="$TMP/ac1"; mk "$D" 05b a
loop_says "$D" 1 "$ONLY_MUT" "$SURV"
decide "$D" GENERATE 05b a
[[ "$RC" -eq 0 ]] || { ok=0; echo "      autopilot.py refused the send-back: $ERR"; }
grep -q '0a1b2c3d' <<<"$ERR" || { ok=0; echo "      autopilot.py's stderr does not name the survivor: $ERR"; }
grep -q '9f8e7d6c' <<<"$ERR" && { ok=0; echo "      autopilot.py's stderr names a killed mutant as a survivor"; }
grep -q '5555aaaa' <<<"$ERR" && { ok=0; echo "      autopilot.py's stderr names a survivor the human answered (no FAIL survivor line)"; }
grep -q 'send-back 1/2' <<<"$ERR" || { ok=0; echo "      autopilot.py's stderr does not count the send-back (1/2): $ERR"; }
edge "$D" GENERATE 05b a "cascade: autopilot send back 05b a — 0a1b2c3d"
[[ "$RC" -eq 0 ]] || { ok=0; echo "      the real pre-commit refused the send-back: $ERR"; }
[[ "$(status "$D")" == "next EXECUTE 05b a" ]] || { ok=0; echo "      status after the send-back: $(status "$D")"; }
D="$TMP/ac1last"; mk "$D" 05b b
loop_says "$D" 1 "$ONLY_MUT" "$SURV"
edge "$D" GENERATE 05b b
[[ "$RC" -eq 0 ]] || { ok=0; echo "      the send-back on the list's last entry was refused: $ERR"; }
t AC1 "$ok" "under a signed list, only mutants red with a survivor: EXECUTE a -> GENERATE a lands, names the survivor, resumes at next EXECUTE"

# ---- AC2 not a trigger -------------------------------------------------------------------------------------------
ok=1
D="$TMP/ac2"; mk "$D" 05b a
no() {  # no <label> <rc> <out> [log]
  loop_says "$D" "$2" "$3" "${4:-}"; decide "$D" GENERATE 05b a
  [[ "$RC" -ne 0 ]] || { ok=0; echo "      $1: the send-back was allowed"; return; }
  grep -q "$NOT_AUTO" <<<"$ERR" || { ok=0; echo "      $1: the reason does not say '$NOT_AUTO': $ERR"; }
}
no "an AC red too" 1 "FAIL  bash tests/ac/a.sh
FAIL  bash tests/mutants.sh
      log: .cascade/loop/mutants.log
LOOP 0/2" "$SURV"
no "a law omitted" 1 "PASS  bash tests/ac/a.sh
FAIL  bash tests/mutants.sh
      log: .cascade/loop/mutants.log
FAIL  in-force D# omitted from /goal: D1
LOOP 1/3" "$SURV"
no "mutants red, no survivor" 1 "$ONLY_MUT" 'FAIL  the frozen manifest has no run: line to judge mutants with
MUTANTS 0/0 killed'
no "mutants red, only answered survivors" 1 "$ONLY_MUT" "$ANSWERED"
no "mutants red, no log line" 1 'PASS  bash tests/ac/a.sh
FAIL  bash tests/mutants.sh
LOOP 1/2' "$SURV"
no "loop refused" 1 'LOOP REFUSED: the frozen oracle does not hold (t89):' "$SURV"
no "a build failure" 1 'FAIL  bash tests/ac/a.sh
PASS  bash tests/mutants.sh
LOOP 1/2' ""
loop_says "$D" 0 'PASS  bash tests/ac/a.sh
PASS  bash tests/mutants.sh
LOOP 2/2' ""
decide "$D" GENERATE 05b a
[[ "$RC" -ne 0 ]] || { ok=0; echo "      loop n/n: the send-back was allowed (an n/n hop is accepted, not sent back)"; }
D="$TMP/ac2off"; mk "$D" 05b a ""
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; edge "$D" GENERATE 05b a
[[ "$RC" -ne 0 ]] || { ok=0; echo "      no signed list: the send-back landed without a human"; }
D="$TMP/ac2offlist"; mk "$D" 05b z
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b z
[[ "$RC" -ne 0 ]] || { ok=0; echo "      an off-list hop: the send-back was allowed"; }
D="$TMP/ac2audit"; mk "$D" 10 audit 'AUTOPILOT: 05b a, 10 audit'
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 10 audit
[[ "$RC" -ne 0 ]] || { ok=0; echo "      a stage-10 entry: the send-back was allowed"; }
t AC2 "$ok" "another red line, no survivor, LOOP REFUSED, n/n, no list, off-list or stage 10: refused, '$NOT_AUTO'"

# ---- AC3 the limit -----------------------------------------------------------------------------------------------
ok=1
twice() { step "$1" GENERATE 05b a; step "$1" EXECUTE 05b a; step "$1" GENERATE 05b a; step "$1" EXECUTE 05b a; }
D="$TMP/ac3"; mk "$D" 05b a; twice "$D"
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -ne 0 ]] || { ok=0; echo "      a third send-back was allowed at the default limit 2"; }
grep -q 'SENDBACK_AUTO_MAX' <<<"$ERR" && grep -q '0a1b2c3d' <<<"$ERR" \
  || { ok=0; echo "      the limit refusal does not name SENDBACK_AUTO_MAX and the survivor: $ERR"; }
D="$TMP/ac3one"; mk "$D" 05b a; step "$D" GENERATE 05b a; step "$D" EXECUTE 05b a
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -eq 0 ]] || { ok=0; echo "      a second send-back was refused at the default limit 2: $ERR"; }
D="$TMP/ac3max"; SIGNED='- SENDBACK_AUTO_MAX: 3' mk "$D" 05b a; twice "$D"
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -eq 0 ]] || { ok=0; echo "      a signed SENDBACK_AUTO_MAX: 3 did not allow a third: $ERR"; }
D="$TMP/ac3zero"; SIGNED='- SENDBACK_AUTO_MAX: 0' mk "$D" 05b a
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -ne 0 ]] || { ok=0; echo "      a signed SENDBACK_AUTO_MAX: 0 did not turn it off"; }
grep -q 'SENDBACK_AUTO_MAX' <<<"$ERR" || { ok=0; echo "      the off refusal does not name SENDBACK_AUTO_MAX: $ERR"; }
D="$TMP/ac3wt"; mk "$D" 05b a; twice "$D"; envelope "$D" '- SENDBACK_AUTO_MAX: 3'
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -ne 0 ]] || { ok=0; echo "      an uncommitted SENDBACK_AUTO_MAX: 3 raised the limit"; }
D="$TMP/ac3out"; mk "$D" 05b a; twice "$D"
printf '\n- SENDBACK_AUTO_MAX: 3\n' >> "$D/$ENV"; ( cd "$D" && git add -A && git -c core.hooksPath=/dev/null commit -qm out )
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -ne 0 ]] || { ok=0; echo "      a SENDBACK_AUTO_MAX outside <EDIT> raised the limit"; }
D="$TMP/ac3resign"; mk "$D" 05b a; twice "$D"
sed -i.bak 's/^AUTOPILOT:.*/AUTOPILOT: 05b a, 05b b, 05b c/' "$D/$HS"; rm -f "$D/$HS.bak"
( cd "$D" && git add -A && git -c core.hooksPath=/dev/null commit -qm resign )
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b a
[[ "$RC" -eq 0 ]] || { ok=0; echo "      moves before the list was re-signed still counted: $ERR"; }
t AC3 "$ok" "2 per slice per signed list (moves of any kind counted), a signed committed SENDBACK_AUTO_MAX raises it, 0 turns it off"

# ---- AC4 the forward edges do not change -------------------------------------------------------------------------
ok=1
D="$TMP/ac4"; mk "$D" 05b a
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; decide "$D" GENERATE 05b b
[[ "$RC" -ne 0 ]] || { ok=0; echo "      EXECUTE a -> GENERATE b landed with mutants red"; }
loop_says "$D" 0 'LOOP 2/2' ""; decide "$D" GENERATE 05b b
[[ "$RC" -eq 0 ]] || { ok=0; echo "      EXECUTE a -> GENERATE b refused at n/n: $ERR"; }
loop_says "$D" 1 "$ONLY_MUT" "$SURV"; edge "$D" GENERATE 05b a "cascade: autopilot send back 05b a — 0a1b2c3d"
step "$D" NONE 05b a
s="$(status "$D")"
[[ "$s" == "next GENERATE 05b a" ]] || { ok=0; echo "      a send-back then NONE counted as an accept: $s"; }
t AC4 "$ok" "the forward edge still needs n/n; a send-back is not an accept"

# ---- AC5 the mutation base ---------------------------------------------------------------------------------------
ok=1
m5() {  # m5 <dir> <sendback 0|1> — the first EXECUTE builds app.py; with a send-back, a new EXECUTE opens on it
  local d="$1"; rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests/ac"
  cp -R "$ROOT/.githooks" "$d/.githooks"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  for f in loop.sh oracle.sh critique.sh diverge.sh mutants.sh; do cp "$ROOT/tests/$f" "$d/tests/" 2>/dev/null; done
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n__pycache__/\n' > "$d/.gitignore"; envelope "$d"
  printf '# skills\n' > "$d/docs/cascade/skill-binding.md"; echo '# spec' > "$d/docs/cascade/05b-a.md"
  printf 'def fee(amount):\n    return 0\n' > "$d/app.py"
  printf '#!/usr/bin/env bash\nset -e\ncd "$(dirname "$0")/../.."\npython3 -c "import app; assert app.fee(5) == 1"\n' > "$d/tests/ac/a.sh"
  hs "$d" GENERATE 05b a "$LIST"
  ( cd "$d" && git init -q && git symbolic-ref HEAD refs/heads/main && git add -A \
      && git -c core.hooksPath=/dev/null commit -qm init \
      && bash tests/oracle.sh --write --run "bash tests/ac/a.sh" --run "bash tests/mutants.sh" tests/ac/a.sh >/dev/null 2>&1 \
      && git add -A && git -c core.hooksPath=/dev/null commit -qm pin )
  step "$d" EXECUTE 05b a
  printf 'def fee(amount):\n    if amount >= 100:\n        return 2\n    return 1\n' > "$d/app.py"
  ( cd "$d" && git add -A && git -c core.hooksPath=/dev/null commit -qm build )
  if [[ "$2" -eq 1 ]]; then step "$d" GENERATE 05b a; step "$d" EXECUTE 05b a; fi
}
D="$TMP/ac5"; m5 "$D" 1
out="$(cd "$D" && bash tests/mutants.sh 2>&1)"; rc=$?
[[ "$rc" -ne 0 ]] || { ok=0; echo "      after a send-back, mutants exit 0 — the first build's lines were not mutated"; }
grep -q 'SURVIVED.*app.py:' <<<"$out" || { ok=0; echo "      after a send-back, no survivor in app.py: $(tail -3 <<<"$out")"; }
grep -q 'nothing to mutate' <<<"$out" && { ok=0; echo "      after a send-back: nothing to mutate"; }
D="$TMP/ac5no"; m5 "$D" 0
out="$(cd "$D" && bash tests/mutants.sh 2>&1)"
grep -q 'SURVIVED.*app.py:' <<<"$out" || { ok=0; echo "      without a send-back, the hop's own build is not mutated: $(tail -3 <<<"$out")"; }
D="$TMP/ac5row"; m5 "$D" 0   # v3: a signed edit to hop-state.md inside the hop (not a hop field) keeps the base
printf '\n| `AUTOPILOT:` | a rule row the human signed |\n' >> "$D/$HS"; ( cd "$D" && git add -A && git -c core.hooksPath=/dev/null commit -qm row )
out="$(cd "$D" && bash tests/mutants.sh 2>&1)"
grep -q 'SURVIVED.*app.py:' <<<"$out" || { ok=0; echo "      a hop-state edit inside the hop moved the mutation base: $(tail -3 <<<"$out")"; }
step "$D" GENERATE 05b b
cp "$D/tests/ac/a.sh" "$D/tests/ac/b.sh"; echo '# spec' > "$D/docs/cascade/05b-b.md"
( cd "$D" && bash tests/oracle.sh --write --run "bash tests/ac/b.sh" --run "bash tests/mutants.sh" tests/ac/b.sh >/dev/null 2>&1 \
    && git add -A && git -c core.hooksPath=/dev/null commit -qm pin-b )
step "$D" EXECUTE 05b b
out="$(cd "$D" && bash tests/mutants.sh 2>&1)"
grep -q 'nothing to mutate' <<<"$out" || { ok=0; echo "      a new slice's EXECUTE mutated another slice's lines: $(tail -3 <<<"$out")"; }
t AC5 "$ok" "after an autopilot send-back the mutants judge the slice's first build; otherwise the hop's own lines, also after a hop-state edit inside the hop"

# ---- AC6 two kinds in the report ---------------------------------------------------------------------------------
ok=1
D="$TMP/ac6"; rm -rf "$D"; mkdir -p "$D/docs/cascade"
( cd "$D" && git init -q && git symbolic-ref HEAD refs/heads/main \
  && git -c core.hooksPath=/dev/null commit -q --allow-empty -m "cascade: autopilot send back 05b a — 0a1b2c3d" \
  && git -c core.hooksPath=/dev/null commit -q --allow-empty -m "cascade: autopilot send back 05b b — 11112222" \
  && git -c core.hooksPath=/dev/null commit -q --allow-empty -m "cascade: send back 05b a — wrong scope" \
  && git -c core.hooksPath=/dev/null commit -q --allow-empty -m "cascade: send back 05b b — wrong scope" )
out="$(bash "$ROOT/tests/patterns.sh" --root "$D" --min 1 2>&1)"
grep -qE '^PATTERN +git SENDBACK_AUTO\b' <<<"$out" || { ok=0; echo "      no git SENDBACK_AUTO group"; }
grep -qE '^PATTERN +git SENDBACK +' <<<"$out" || { ok=0; echo "      no git SENDBACK group"; }
[[ "$(grep -cE '^PATTERN +git SENDBACK ' <<<"$out")" -ge 1 ]] && grep -A1 -E '^PATTERN +git SENDBACK ' <<<"$out" | grep -q autopilot \
  && { ok=0; echo "      an autopilot send-back counted as a human one"; }
t AC6 "$ok" "patterns.sh: cascade: autopilot send back -> git SENDBACK_AUTO; cascade: send back -> git SENDBACK"

# ---- AC7 docs and release ----------------------------------------------------------------------------------------
ok=1
for f in commands/barbar.md .claude/commands/barbar.md .opencode/commands/barbar.md; do
  for w in 'SENDBACK_AUTO' 'cascade: autopilot send back' 'SENDBACK_AUTO_MAX' 'bash tests/mutants.sh'; do
    grep -qF "$w" "$ROOT/$f" || { ok=0; echo "      $f does not name '$w'"; }
  done
done
grep -q '^### B32\. ' "$ROOT/USAGE.md" || { ok=0; echo "      USAGE.md has no §B32"; }
b32="$(awk '/^### B32\. /{p=1;print;next} /^### B[0-9]+\. /{p=0} p' "$ROOT/USAGE.md")"
for w in 'SENDBACK_AUTO' 'cascade: autopilot send back' 'SENDBACK_AUTO_MAX' 'bash tests/mutants.sh' 'human SENDBACK'; do
  grep -qF "$w" <<<"$b32" || { ok=0; echo "      USAGE.md §B32 does not name '$w'"; }
done
# v3 (send-back 1): the rule texts are add-only — t102 AC4 (a regression line) allows no removed line in the pipeline
# doc and no more removed AGENTS.md lines. A rule is its first line plus the indented lines under it.
block() { awk -v re="$2" '$0 ~ re {p=1; print; next} p && /^[ \t]/ {print; next} {p=0}' "$1"; }
grep -qiE 'send-back|send back' <(block "$ROOT/docs/cascade/product-e2e-gre-pipeline.md" '^I15 ') \
  || { ok=0; echo "      I15 (its line and the indented lines under it) does not name the autopilot send-back edge"; }
grep -qiE 'send-back|send back' <(block "$ROOT/AGENTS.md" '^7\. ') \
  || { ok=0; echo "      AGENTS.md rule 7 (its block) does not name the autopilot send-back edge"; }
gone="$(git -C "$ROOT" diff --numstat 026bc40 -- AGENTS.md docs/cascade/product-e2e-gre-pipeline.md | awk '{s += $2} END {print s + 0}')"
[[ "$gone" -eq 0 ]] || { ok=0; echo "      $gone line(s) removed from AGENTS.md or the pipeline doc since 026bc40 — the rule texts must be add-only (t102 AC4)"; }
grep -E '^\| `AUTOPILOT:`' "$ROOT/docs/cascade/hop-state.md" | grep -qiE 'send-back|send back' \
  || { ok=0; echo "      hop-state.md's AUTOPILOT rule row does not name the autopilot send-back edge"; }
v="$(cat "$ROOT/VERSION")"
python3 -c 'import sys; a=tuple(map(int,sys.argv[1].split("."))); sys.exit(0 if a >= (3,5,23) else 1)' "$v" \
  || { ok=0; echo "      VERSION $v is before 3.5.23"; }
t AC7 "$ok" "barbar.md copies, USAGE.md §B32 and the three rule texts (I15, AGENTS.md rule 7 — add-only — and hop-state.md) name it; release 3.5.23 or later"

# ---- AC8 end to end: the real loop, the real mutants, the real pre-commit (needs t131) ---------------------------
ok=1
m8() {  # m8 <dir> — EXECUTE 05b a with a build that has an open survivor, the real tests/ and git hooks
  local d="$1"; rm -rf "$d"; mkdir -p "$d/docs/cascade" "$d/tests/ac"
  cp -R "$ROOT/.githooks" "$d/.githooks"; cp -R "$ROOT/tests/lib" "$d/tests/lib"
  for f in loop.sh oracle.sh critique.sh diverge.sh mutants.sh switch.sh; do cp "$ROOT/tests/$f" "$d/tests/" 2>/dev/null; done
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
  printf '.cascade/\n__pycache__/\n' > "$d/.gitignore"; envelope "$d"
  printf '# skills\n' > "$d/docs/cascade/skill-binding.md"
  for s in a b; do echo '# spec' > "$d/docs/cascade/05b-$s.md"; done
  printf 'def fee(amount):\n    return 0\n' > "$d/app.py"
  printf '#!/usr/bin/env bash\nset -e\ncd "$(dirname "$0")/../.."\npython3 -c "import app; assert app.fee(5) == 1"\n' > "$d/tests/ac/a.sh"
  hs "$d" GENERATE 05b a "$LIST"
  ( cd "$d" && git init -q && git symbolic-ref HEAD refs/heads/main && git add -A \
      && git -c core.hooksPath=/dev/null commit -qm init \
      && bash tests/oracle.sh --write --run "bash tests/ac/a.sh" --run "bash tests/mutants.sh" tests/ac/a.sh >/dev/null 2>&1 \
      && git add -A && git -c core.hooksPath=/dev/null commit -qm pin )
  step "$d" EXECUTE 05b a
  printf 'def fee(amount):\n    if amount >= 100:\n        return 2\n    return 1\n' > "$d/app.py"
  printf '# goal\n\n```\nGOAL_STAGE: 05b\nGOAL_SLICE: a\nVALIDATOR: bash tests/ac/a.sh\nVALIDATOR: bash tests/mutants.sh\n```\n' > "$d/docs/cascade/goal.md"
  ( cd "$d" && git add -A && git -c core.hooksPath=/dev/null commit -qm build && git config core.hooksPath .githooks )
}
D="$TMP/ac8"; m8 "$D"
out="$(cd "$D" && bash tests/loop.sh 2>&1)"
grep -q '^FAIL  bash tests/mutants.sh' <<<"$out" || { ok=0; echo "      fixture: the real loop does not fail on the mutants line: $(tail -3 <<<"$out")"; }
edge "$D" GENERATE 05b b
[[ "$RC" -ne 0 ]] || { ok=0; echo "      the real pre-commit let EXECUTE a -> GENERATE b land with an open survivor (the gate read the after-edge hop)"; }
edge "$D" GENERATE 05b a "cascade: autopilot send back 05b a"
[[ "$RC" -eq 0 ]] || { ok=0; echo "      the real pre-commit refused the send-back with an open survivor: $(tail -3 <<<"$ERR")"; }
t AC8 "$ok" "end to end: the real loop and mutants through the real pre-commit refuse the forward edge and take the send-back"

[[ "$fail" -eq 0 ]] && echo "T130 AC all PASS" || { echo "T130 AC FAILED ($nfail)"; exit 1; }
