#!/usr/bin/env bash
# t141 frozen oracle — every code at a hop edge shows what it means and the line that defines it.
#   AC1  bash tests/codes.sh <code>…: one `CODE<TAB>meaning<TAB>path:line` line per code; the line it names defines it;
#        an id defined in two files says so (C5)
#   AC2  an unknown code prints `UNKNOWN <code>`, the known ones still print, and the exit is 1
#   AC3  meanings and lines are read now: a changed D#, I# and T# text and a moved heading show with no other edit (C9)
#   AC4  --annotate leaves the text unchanged and adds a `Codes:` footer, one line per known code in order of first
#        use; unknown codes and codes inside a word get none; --short gives the meanings without paths (C3)
#   AC5  AC# and C# resolve to the current slice's acceptance table and critique
#   AC6  the Stop hook's message is unchanged and ends with its codes' footer; with no index, no footer
#   AC7  the hop guard's refusal and its signature request add the meanings only (the permission dialog, C8)
#   AC8  a `LOOP REFUSED` line is unchanged and has the footer; with no index, the plain line (C10)
#   AC9  tests/lint.sh fails on a pipeline code that a hook prints and the index cannot resolve; an example D# passes
#   AC10 USAGE.md §B41; release 3.5.34; README lists t141 and says why 05b has a "b" (CONTROL-LINE.md T80)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }

# ---------- the fixture: this repository's working tree (mutants reach it), hop GENERATE 05b t141-code-index ----------
P="$TMP/repo"; mkdir -p "$P"
python3 - "$ROOT" "$P" <<'PY'
import os, shutil, subprocess, sys
root, dst = sys.argv[1:]
out = subprocess.run(["git", "-C", root, "ls-files", "-z", "-co", "--exclude-standard"], capture_output=True).stdout
for rel in filter(None, out.decode().split("\0")):
    src = os.path.join(root, rel)
    if os.path.lexists(src) and not os.path.isdir(src):
        os.makedirs(os.path.dirname(os.path.join(dst, rel)) or dst, exist_ok=True)
        shutil.copy2(src, os.path.join(dst, rel), follow_symlinks=False)
PY
HS="$P/docs/cascade/hop-state.md"
sed -i.bak -e 's/^CURRENT_HOP: .*/CURRENT_HOP: GENERATE/' -e 's/^CURRENT_STAGE: .*/CURRENT_STAGE: 05b/' \
  -e 's/^CURRENT_SLICE: .*/CURRENT_SLICE: t141-code-index/' "$HS" && rm -f "$HS.bak"
SPEC="$P/docs/cascade/05b-t141-code-index.md"; CRIT="$P/docs/cascade/05b-t141-code-index-critique.md"
printf '# fixture spec\n\n| AC | Scenario | Expect |\n|---|---|---|\n| AC1 | a scenario | the expected one |\n| AC2 | b | the expected two |\n' > "$SPEC"
printf '# fixture critique\n\n| C# | severity | finding | evidence |\n|---|---|---|---|\n| C1 | high | the first finding | x |\n' > "$CRIT"
( cd "$P" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm base ) || echo "      could not make the fixture"
codes() { ( cd "$P" && bash tests/codes.sh "$@" ); }
at() { sed -n "${1##*:}p" "$P/${1%:*}"; }   # at <path:line> — the line it names

# ---------- AC1 ----------
ok=1
o="$(codes D1 I1 T80 L4 §B40 B34 S-AL3 S-SH1 2>&1)"; rc=$?
[[ $rc -eq 0 ]] || { ok=0; echo "      exit $rc"; }
[[ "$(grep -c $'\t' <<<"$o")" -eq 8 ]] || { ok=0; echo "      not 8 lines: $o"; }
while IFS=$'\t' read -r code meaning loc; do
  [[ -n "$code" ]] || continue
  [[ -n "$meaning" && "$loc" =~ ^[^:]+:[0-9]+$ ]] || { ok=0; echo "      $code: no meaning or no path:line ($meaning | $loc)"; continue; }
  want="${code#§}"; [[ "$code" == §B* ]] && want="### ${want}."
  at "$loc" | grep -qF -- "$want" || { ok=0; echo "      $code: $loc does not define it: $(at "$loc" | cut -c1-80)"; }
done <<<"$o"
grep -q $'^D1\tthe prompt hook MUST NOT add more than 400 bytes' <<<"$o" || { ok=0; echo "      D1 meaning: $(grep ^D1 <<<"$o")"; }
grep -q $'^I1\tOne hop per reply' <<<"$o" || { ok=0; echo "      I1 meaning: $(grep ^I1 <<<"$o")"; }
grep -q $'^§B34\tThe scope gate (t134)\tUSAGE.md:' <<<"$o" || { ok=0; echo "      B34 is not read as §B34"; }
grep -q $'^L4\tBefore asking for spec review' <<<"$o" || { ok=0; echo "      L4 meaning is not its do: text"; }
grep -q $'^S-AL3\tAs the operator' <<<"$o" || { ok=0; echo "      S-AL3 meaning: $(grep ^S-AL3 <<<"$o")"; }
grep -q $'^S-SH1\t2 definitions; first: ' <<<"$o" || { ok=0; echo "      S-SH1 (two files) does not say so: $(grep ^S-SH1 <<<"$o")"; }
grep -q $'^T80\tREADME.md\'s "Reading the codes" explains what every screen shows' <<<"$o" || { ok=0; echo "      T80 meaning: $(grep ^T80 <<<"$o")"; }
grep -qx $'§B40\tA law names its documents (t140)\tUSAGE.md:'"$(grep -n '^### B40\. ' "$P/USAGE.md" | cut -d: -f1)" <<<"$o" || { ok=0; echo "      §B40: $(grep '^§B40' <<<"$o")"; }
t AC1 "$ok" "tests/codes.sh prints each code's meaning and the path:line that defines it (D#, I#, T#, L#, §B#, S-…)"

# ---------- AC2 ----------
ok=1
o="$(codes I99 D1 2>&1)"; rc=$?
[[ $rc -eq 1 ]] || { ok=0; echo "      exit $rc, not 1"; }
grep -qx 'UNKNOWN I99' <<<"$o" || { ok=0; echo "      no UNKNOWN I99: $o"; }
grep -q $'^D1\t' <<<"$o" || { ok=0; echo "      D1 not printed next to an unknown code"; }
o="$(codes 2>&1)"; rc=$?
[[ $rc -eq 64 ]] && grep -qF -- '--annotate' <<<"$o" || { ok=0; echo "      no code: exit $rc, no usage text: $o"; }
t AC2 "$ok" "an unknown code prints UNKNOWN and exit 1; known codes still print; no code is a usage error"

# ---------- AC3 ----------
ok=1
SH="$P/docs/cascade/laws/context.md"; CP="$P/docs/cascade/product-e2e-gre-pipeline.md"; CL="$P/CONTROL-LINE.md"
python3 - "$SH" "$CP" "$CL" <<'PY'
import sys
sh, cp, cl = sys.argv[1:]
s = open(sh).read(); open(sh, "w").write(s.replace("### D1 —", "\n\n### D1 —", 1).replace("NOT add more than 400 bytes", "NOT add more than 500 bytes", 1))
s = open(cp).read(); open(cp, "w").write(s.replace("\nI1 One hop per reply.", "\nI1 One hop per answer.", 1))
s = open(cl).read(); open(cl, "w").write(s.replace("| T80 | script | `README.md`'s", "| T80 | script | The README's", 1))
PY
want="$(grep -n '^### D1 ' "$SH" | cut -d: -f1)"
o="$(codes D1 I1 T80 2>&1)"
grep -qx $'D1\tthe prompt hook MUST NOT add more than 500 bytes per prompt over release 3.5.6\tdocs/cascade/laws/context.md:'"$want" <<<"$o" \
  || { ok=0; echo "      D1 after the edit: $(grep ^D1 <<<"$o") (want line $want)"; }
grep -q $'^I1\tOne hop per answer' <<<"$o" || { ok=0; echo "      I1 after the edit: $(grep ^I1 <<<"$o")"; }
grep -q $'^T80\tThe README\'s "Reading the codes"' <<<"$o" || { ok=0; echo "      T80 after the edit: $(grep ^T80 <<<"$o")"; }
( cd "$P" && git checkout -q -- docs/cascade/laws/context.md docs/cascade/product-e2e-gre-pipeline.md CONTROL-LINE.md )
t AC3 "$ok" "a changed D#, I# and T# text and a moved heading show at once (nothing is copied by hand)"

# ---------- AC4 ----------
ok=1
in='BLOCKED (I4/I15): see T80, I4 again, I99 and xI1 or T80x.'
o="$(cd "$P" && printf '%s\n' "$in" | bash tests/codes.sh --annotate 2>&1)"
[[ "$(head -1 <<<"$o")" == "$in" ]] || { ok=0; echo "      the text changed: $(head -1 <<<"$o")"; }
[[ "$(sed -n 2p <<<"$o")" == "Codes:" ]] || { ok=0; echo "      no Codes: footer line: $o"; }
foot="$(sed -n '3,$p' <<<"$o")"
[[ "$(awk '{print $1}' <<<"$foot" | tr '\n' ' ')" == "I4 I15 T80 " ]] || { ok=0; echo "      the footer is not I4 I15 T80 in order of first use: $foot"; }
grep -qE "^  I4  No product code before 05 spec is accepted — docs/cascade/product-e2e-gre-pipeline\.md:$(grep -n '^I4 ' "$P/docs/cascade/product-e2e-gre-pipeline.md" | cut -d: -f1)$" <<<"$foot" \
  || { ok=0; echo "      I4 footer line: $(grep 'I4 ' <<<"$foot")"; }
grep -qF '  I15  Control line. GENERATE stops at spec+plan' <<<"$foot" || { ok=0; echo "      I15 (a short first sentence takes the next one): $foot"; }
m="$(grep '^  T80  ' <<<"$foot" | sed 's/ — CONTROL-LINE\.md:[0-9]*$//; s/^  T80  //')"
(( ${#m} <= 90 )) && [[ "$m" == *… ]] || { ok=0; echo "      a long meaning is not cut to 90 characters with …: $m"; }
[[ "$(tail -c 1 <<<"$o" | od -An -c | tr -d ' ')" == '\n' ]] || { ok=0; echo "      the trailing newline is lost"; }
o="$(cd "$P" && printf 'no code here\n' | bash tests/codes.sh --annotate 2>&1)"
[[ "$o" == 'no code here' ]] || { ok=0; echo "      a text with no known code changed: $o"; }
o="$(cd "$P" && printf '%s' "$in" | bash tests/codes.sh --annotate --short 2>&1)"
[[ "$o" == "$in Codes: I4 = No product code before 05 spec is accepted; I15 = Control line. GENERATE stops"*"; T80 = "*"." ]] \
  || { ok=0; echo "      --short: $o"; }
grep -q '\.md:[0-9]' <<<"$o" && { ok=0; echo "      --short prints a path: $o"; }
t AC4 "$ok" "--annotate keeps the text and adds a Codes: footer (meaning — path:line) in order of first use; --short the meanings only"

# ---------- AC5 ----------
ok=1
o="$(codes AC1 AC2 C1 2>&1)"
grep -qx $'AC1\tthe expected one\tdocs/cascade/05b-t141-code-index.md:5' <<<"$o" || { ok=0; echo "      AC1: $(grep ^AC1 <<<"$o")"; }
grep -qx $'AC2\tthe expected two\tdocs/cascade/05b-t141-code-index.md:6' <<<"$o" || { ok=0; echo "      AC2: $(grep ^AC2 <<<"$o")"; }
grep -qx $'C1\tthe first finding\tdocs/cascade/05b-t141-code-index-critique.md:5' <<<"$o" || { ok=0; echo "      C1: $(grep ^C1 <<<"$o")"; }
sed -i.bak 's/^CURRENT_SLICE: .*/CURRENT_SLICE: t000-other/' "$HS" && rm -f "$HS.bak"
o="$(codes AC1 2>&1)"; grep -qx 'UNKNOWN AC1' <<<"$o" || { ok=0; echo "      AC1 of another slice resolves: $o"; }
( cd "$P" && git checkout -q -- docs/cascade/hop-state.md )
t AC5 "$ok" "AC# and C# resolve to the current slice's acceptance table and critique, and to nothing for another slice"

# ---------- AC6 ----------
ok=1
stop() {
  python3 -c 'import json, sys; print(json.dumps({"cwd": sys.argv[1], "session_id": "t141", "prompt_id": sys.argv[2], "hook_event_name": "Stop", "last_assistant_message": "I wrote part of the spec."}))' "$P" "$RANDOM$RANDOM" \
    | ( cd "$P" && env -u BDD_HOOK_HOST -u PLUGIN_ROOT python3 -B .claude/hooks/stop_guard.py 2>/dev/null ) \
    | python3 -c '
import json, sys
s = sys.stdin.read().strip(); d = json.loads(s) if s else {}
print((d.get("hookSpecificOutput") or {}).get("additionalContext") or d.get("reason") or "")'
}
o="$(stop)"
grep -qF 'Hop not closed (I1), and not finished.' <<<"$o" || { ok=0; echo "      the Stop hook's message changed: $(head -c 200 <<<"$o")"; }
n1="$(grep -n '^I1 ' "$P/docs/cascade/product-e2e-gre-pipeline.md" | cut -d: -f1)"
grep -qx "  I1  One hop per reply. GENERATE or EXECUTE of one stage — docs/cascade/product-e2e-gre-pipeline.md:$n1" <<<"$o" \
  || { ok=0; echo "      no I1 footer line with line $n1: $(grep -A3 '^Codes:' <<<"$o" | head -4)"; }
[[ "$(grep -n '^Codes:$' <<<"$o" | cut -d: -f1)" -gt "$(grep -n 'Hop not closed' <<<"$o" | cut -d: -f1)" ]] 2>/dev/null || { ok=0; echo "      the footer is not after the message"; }
o="$(cd "$P" && python3 -B -c 'import sys; sys.path.insert(0, ".claude/hooks"); import _common; print(_common.explain("see I1"))' 2>&1)"
[[ "$o" == 'see I1' ]] || { ok=0; echo "      explain() before any repo root: $o"; }
o="$(cd "$P" && python3 -B -c 'import sys; sys.path.insert(0, ".claude/hooks"); import _common; _common.repo_root("."); print(_common.explain("see I1"))' 2>&1)"
[[ "$o" == $'see I1\nCodes:\n  I1  One hop per reply'* ]] || { ok=0; echo "      explain() after repo_root: $o"; }
mv "$P/tests/lib/codes.py" "$TMP/codes.py"
o="$(stop)"
grep -qF 'Hop not closed (I1), and not finished.' <<<"$o" && ! grep -q '^Codes:' <<<"$o" || { ok=0; echo "      with no index: $(head -c 200 <<<"$o")"; }
mv "$TMP/codes.py" "$P/tests/lib/codes.py"
t AC6 "$ok" "the Stop hook's message is unchanged and ends with an I1 footer line (its path:line); with no index, no footer"

# ---------- AC7 ----------
ok=1
hg() { printf '{"tool_name":"%s","tool_use_id":"t141-%s","cwd":"%s","permission_mode":"default","tool_input":%s}' "$1" "$RANDOM$RANDOM" "$P" "$2" \
  | ( cd "$P" && env -u BDD_HOOK_HOST -u PLUGIN_ROOT python3 -B .claude/hooks/hop_guard.py 2>/dev/null ) \
  | python3 -c 'import json, sys; d = json.load(sys.stdin)["hookSpecificOutput"]; print(d["permissionDecision"], d["permissionDecisionReason"])' 2>&1; }
o="$(hg Write "{\"file_path\":\"$P/src/app.py\",\"content\":\"x\"}")"
[[ "$o" == deny* ]] || { ok=0; echo "      not a deny: $(head -c 200 <<<"$o")"; }
grep -qF 'BLOCKED by cascade hop guard (I4/I15): GENERATE stage 05b may not write product code.' <<<"$o" || { ok=0; echo "      the refusal changed: $(head -c 200 <<<"$o")"; }
grep -qF 'Codes: I4 = No product code before 05 spec is accepted; I15 = ' <<<"$o" || { ok=0; echo "      I4 and I15 are not explained: $(tail -c 300 <<<"$o")"; }
grep -qE '\.md:[0-9]+' <<<"$o" && { ok=0; echo "      the dialog text names a path:line"; }
o="$(hg Edit "{\"file_path\":\"$HS\",\"old_string\":\"CURRENT_HOP: GENERATE\",\"new_string\":\"CURRENT_HOP: EXECUTE\"}")"
[[ "$o" == ask*'HUMAN SIGNATURE NEEDED'*'human-owned (I15)'*'Codes: I15 = Control line.'* ]] || { ok=0; echo "      the signature request: $(head -c 300 <<<"$o")"; }
grep -qE '\.md:[0-9]+' <<<"$o" && { ok=0; echo "      the signature dialog names a path:line"; }
t AC7 "$ok" "the hop guard's refusal and its signature request keep their text and add the meanings only"

# ---------- AC8 ----------
ok=1
o="$(cd "$P" && bash tests/loop.sh 2>&1)"; rc=$?
[[ $rc -ne 0 ]] || { ok=0; echo "      the loop passed on GENERATE"; }
n15="$(grep -n '^I15 ' "$P/docs/cascade/product-e2e-gre-pipeline.md" | cut -d: -f1)"
[[ "$(sed -n 1p <<<"$o")" == 'LOOP REFUSED: /loop is illegal on a GENERATE hop (I15).' && "$(sed -n 2p <<<"$o")" == 'Codes:' ]] \
  || { ok=0; echo "      the refusal or its footer: $(head -2 <<<"$o")"; }
grep -qE "^  I15  Control line\. GENERATE stops at spec\+plan.* — docs/cascade/product-e2e-gre-pipeline\.md:$n15$" <<<"$o" || { ok=0; echo "      no I15 footer line (line $n15): $(sed -n 3p <<<"$o")"; }
sed -i.bak -e 's/^CURRENT_HOP: .*/CURRENT_HOP: EXECUTE/' -e 's/^CURRENT_STAGE: .*/CURRENT_STAGE: 02/' "$HS" && rm -f "$HS.bak"
o="$(cd "$P" && bash tests/loop.sh 2>&1)"; rc=$?
[[ $rc -eq 3 && "$(sed -n 1p <<<"$o")" == 'LOOP REFUSED: /loop is illegal on stage 02 (I15). Build hops are 05b / 06-09 / 10 punch.' && "$(sed -n 2p <<<"$o")" == 'Codes:' ]] \
  || { ok=0; echo "      EXECUTE on stage 02: exit $rc, $(head -2 <<<"$o")"; }
( cd "$P" && git checkout -q -- docs/cascade/hop-state.md )
mv "$P/tests/lib/codes.py" "$TMP/codes.py"
o="$(cd "$P" && bash tests/loop.sh 2>&1)"
[[ "$(sed -n 1p <<<"$o")" == 'LOOP REFUSED: /loop is illegal on a GENERATE hop (I15).' ]] && ! grep -q '^Codes:' <<<"$o" || { ok=0; echo "      with no index: $(head -2 <<<"$o")"; }
mv "$TMP/codes.py" "$P/tests/lib/codes.py"
t AC8 "$ok" "a LOOP REFUSED line is unchanged and has its footer with the I15 line; with no index, the plain line"

# ---------- AC9 ----------
ok=1
SG="$P/.claude/hooks/stop_guard.py"
o="$(cd "$P" && bash tests/lint.sh 2>&1)" || { ok=0; echo "      lint is red on the fixture: $(grep -vE '^NOTE' <<<"$o" | tail -3)"; }
python3 - "$SG" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read(); o = 'f"Hop not closed (I1). This is'
assert o in s, "the Stop hook message moved"
open(p, "w").write(s.replace(o, 'f"Hop not closed (I1, I99). This is', 1))
PY
o="$(cd "$P" && bash tests/lint.sh 2>&1)"; rc=$?
[[ $rc -ne 0 ]] && grep -qF 'CODES   unknown code in a printed message: I99' <<<"$o" || { ok=0; echo "      lint does not fail on I99 (exit $rc)"; }
( cd "$P" && git checkout -q -- "$SG" )
python3 - "$SG" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read(); o = 'f"Hop not closed (I1). This is'
open(p, "w").write(s.replace(o, 'f"Hop not closed (I1, see D49 and L77). This is', 1))
PY
o="$(cd "$P" && bash tests/lint.sh 2>&1)" || { ok=0; echo "      an example D# or L# in a message fails lint: $(grep CODES <<<"$o")"; }
( cd "$P" && git checkout -q -- "$SG" )
o="$(cd "$P" && printf 'see I14 and I98\n' | bash tests/codes.sh --check 2>&1)"; rc=$?
[[ $rc -eq 1 && "$o" == $'UNKNOWN I98\nCODES unknown 1' ]] || { ok=0; echo "      --check: exit $rc, $o"; }
o="$(cd "$P" && printf 'see I14\n' | bash tests/codes.sh --check 2>&1)"; rc=$?
[[ $rc -eq 0 && "$o" == 'CODES ok' ]] || { ok=0; echo "      --check on known codes: exit $rc, $o"; }
t AC9 "$ok" "tests/lint.sh fails on an unknown pipeline code in a printed message; example D#/L# pass; --check lists unknowns"

# ---------- AC10 ----------
ok=1
u="$(awk '/^### B41\. Reading a code at the edge \(t141\)/{on=1} on && /^### B4[2-9]/{on=0} on' "$ROOT/USAGE.md")"
[[ -n "$u" ]] || { ok=0; echo "      USAGE.md has no ### B41. Reading a code at the edge (t141)"; }
for w in 'tests/codes.sh' '--check' 'path:line' 'tests/lint.sh'; do grep -qF -- "$w" <<<"$u" || { ok=0; echo "      §B41 does not name $w"; }; done
v="$(tr -d '[:space:]' < "$ROOT/VERSION")"
[[ "$v" == 3.5.34 ]] || { ok=0; echo "      VERSION is $v"; }
for m in .claude-plugin/plugin.json .claude-plugin/marketplace.json .codex-plugin/plugin.json; do
  grep -q '"version": "3.5.34"' "$ROOT/$m" || { ok=0; echo "      $m is not 3.5.34"; }
done
grep -qF 'Current release: **3.5.34**' "$ROOT/README.md" && grep -qF 't141 in 3.5.34' "$ROOT/README.md" || { ok=0; echo "      README release line"; }
grep -q '^## 3.5.34 ' "$ROOT/CHANGELOG.md" || { ok=0; echo "      CHANGELOG has no 3.5.34"; }
sec="$(awk '/^## Reading the codes/{on=1; next} /^## /{on=0} on' "$ROOT/README.md")"
grep -qF 'The "b" shows' <<<"$sec" || { ok=0; echo "      README Reading the codes does not say why 05b has a b (T80)"; }
grep -qF 'bash tests/codes.sh' <<<"$sec" || { ok=0; echo "      README Reading the codes does not name tests/codes.sh"; }
t AC10 "$ok" "USAGE.md §B41; release 3.5.34 in VERSION, manifests, README, CHANGELOG; README names codes.sh and the 05b b"

[[ "$fail" -eq 0 ]] && echo "T141 AC all PASS" || { echo "T141 AC FAIL"; exit 1; }
