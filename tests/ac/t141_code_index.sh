#!/usr/bin/env bash
# t141 frozen oracle — every code at a hop edge shows what it means and the line that defines it.
#   AC1  bash tests/codes.sh <code>…: one `CODE<TAB>meaning<TAB>path:line` line per code; the line it names defines it
#   AC2  an unknown code prints `UNKNOWN <code>`, the known ones still print, and the exit is 1
#   AC3  the meaning and the line are read now: a changed law text and a moved heading show with no other edit
#   AC4  --annotate explains the first use of each known code only; unknown codes and codes inside a word stay
#        as they are; --short gives the meaning without the path
#   AC5  AC# and C# resolve to the current slice's acceptance table and critique
#   AC6  the Stop hook's message explains its codes with their lines; with no index it prints the plain text
#   AC7  the hop guard's refusal explains its codes with the meaning only (the permission dialog)
#   AC8  a `LOOP REFUSED` line explains its code with its line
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
o="$(codes D1 I1 T80 L4 §B40 B34 S-AL3 2>&1)"; rc=$?
[[ $rc -eq 0 ]] || { ok=0; echo "      exit $rc"; }
[[ "$(grep -c $'\t' <<<"$o")" -eq 7 ]] || { ok=0; echo "      not 7 lines: $o"; }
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
t AC1 "$ok" "tests/codes.sh prints each code's meaning and the path:line that defines it (D#, I#, T#, L#, §B#, S-…)"

# ---------- AC2 ----------
ok=1
o="$(codes I99 D1 2>&1)"; rc=$?
[[ $rc -eq 1 ]] || { ok=0; echo "      exit $rc, not 1"; }
grep -qx 'UNKNOWN I99' <<<"$o" || { ok=0; echo "      no UNKNOWN I99: $o"; }
grep -q $'^D1\t' <<<"$o" || { ok=0; echo "      D1 not printed next to an unknown code"; }
o="$(codes 2>&1)"; rc=$?
[[ $rc -ne 0 ]] || { ok=0; echo "      no code: exit 0"; }
t AC2 "$ok" "an unknown code prints UNKNOWN and exit 1; known codes still print; no code is a usage error"

# ---------- AC3 ----------
ok=1
SH="$P/docs/cascade/laws/context.md"
python3 - "$SH" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("### D1 —", "\n\n### D1 —", 1).replace("NOT add more than 400 bytes", "NOT add more than 500 bytes", 1)
open(p, "w").write(s)
PY
want="$(grep -n '^### D1 ' "$SH" | cut -d: -f1)"
o="$(codes D1 2>&1)"
[[ "$o" == $'D1\tthe prompt hook MUST NOT add more than 500 bytes per prompt over release 3.5.6\tdocs/cascade/laws/context.md:'"$want" ]] \
  || { ok=0; echo "      after the edit: $o (want line $want)"; }
( cd "$P" && git checkout -q -- docs/cascade/laws/context.md )
t AC3 "$ok" "a changed law text and a moved heading show at once (nothing is copied by hand)"

# ---------- AC4 ----------
ok=1
in='BLOCKED (I4/I15): see T80, I4 again, I99 and xI1 or T80x.'
o="$(cd "$P" && printf '%s' "$in" | bash tests/codes.sh --annotate 2>&1)"
[[ "$(grep -o 'I4 (' <<<"$o" | wc -l | tr -d ' ')" -eq 1 ]] || { ok=0; echo "      I4 is not explained exactly once: $o"; }
grep -qF 'I4 (No product code before 05 spec is accepted; docs/cascade/product-e2e-gre-pipeline.md:' <<<"$o" || { ok=0; echo "      I4: $o"; }
grep -qF 'I15 (Control line. GENERATE stops at spec+plan' <<<"$o" || { ok=0; echo "      I15 (a short first sentence takes the next one): $o"; }
grep -qE 'T80 \([^)]*CONTROL-LINE\.md:[0-9]+\)' <<<"$o" || { ok=0; echo "      T80: $o"; }
grep -qF ', I4 again, I99 and xI1 or T80x.' <<<"$o" || { ok=0; echo "      a second use, an unknown code or a code inside a word changed: $o"; }
m="$(grep -oE 'T80 \([^;]*;' <<<"$o")"; (( ${#m} <= 100 )) || { ok=0; echo "      a meaning longer than 90 characters: $m"; }
grep -q '…;' <<<"$m" || { ok=0; echo "      a long meaning is not cut with …: $m"; }
o="$(cd "$P" && printf '%s' "$in" | bash tests/codes.sh --annotate --short 2>&1)"
grep -qF 'BLOCKED (I4 (No product code before 05 spec is accepted)/I15 (' <<<"$o" || { ok=0; echo "      --short: $o"; }
grep -q '\.md:[0-9]' <<<"$o" && { ok=0; echo "      --short prints a path: $o"; }
t AC4 "$ok" "--annotate explains the first use of each known code (meaning; path:line), --short the meaning only"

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
loc="$(grep -oE 'I1 \(One hop per reply[^;]*; docs/cascade/product-e2e-gre-pipeline\.md:[0-9]+\)' <<<"$o" | grep -oE '[^ ]+:[0-9]+' | tail -1)"
[[ -n "$loc" ]] || { ok=0; echo "      the Stop hook does not explain I1 with its line: $(head -c 300 <<<"$o")"; }
[[ -n "$loc" ]] && { at "$loc" | grep -q '^I1 ' || { ok=0; echo "      $loc is not the I1 line"; }; }
mv "$P/tests/lib/codes.py" "$TMP/codes.py"
o="$(stop)"
grep -qF 'Hop not closed (I1)' <<<"$o" || { ok=0; echo "      with no index the Stop hook does not print its plain message: $(head -c 200 <<<"$o")"; }
mv "$TMP/codes.py" "$P/tests/lib/codes.py"
t AC6 "$ok" "the Stop hook explains I1 with its path:line; with no index it prints the plain message"

# ---------- AC7 ----------
ok=1
o="$(printf '{"tool_name":"Write","tool_use_id":"t141-%s","cwd":"%s","permission_mode":"default","tool_input":{"file_path":"%s/src/app.py","content":"x"}}' "$RANDOM" "$P" "$P" \
  | ( cd "$P" && env -u BDD_HOOK_HOST -u PLUGIN_ROOT python3 -B .claude/hooks/hop_guard.py 2>/dev/null ) \
  | python3 -c 'import json, sys; d = json.load(sys.stdin)["hookSpecificOutput"]; print(d["permissionDecision"], d["permissionDecisionReason"])' 2>&1)"
[[ "$o" == deny* ]] || { ok=0; echo "      not a deny: $(head -c 200 <<<"$o")"; }
grep -qF 'I4 (No product code before 05 spec is accepted)' <<<"$o" || { ok=0; echo "      I4 is not explained: $(head -c 300 <<<"$o")"; }
grep -qE '\.md:[0-9]+' <<<"$o" && { ok=0; echo "      the dialog text names a path:line"; }
t AC7 "$ok" "the hop guard's refusal explains I4 with the meaning only"

# ---------- AC8 ----------
ok=1
o="$(cd "$P" && bash tests/loop.sh 2>&1)"; rc=$?
[[ $rc -ne 0 ]] || { ok=0; echo "      the loop passed on GENERATE"; }
loc="$(grep -oE '^LOOP REFUSED: /loop is illegal on a GENERATE hop \(I15 \(Control line[^;]*; docs/cascade/product-e2e-gre-pipeline\.md:[0-9]+\)\)' <<<"$o" | grep -oE '[^ ]+:[0-9]+' | tail -1)"
[[ -n "$loc" ]] || { ok=0; echo "      LOOP REFUSED does not explain I15: $(head -2 <<<"$o")"; }
[[ -n "$loc" ]] && { at "$loc" | grep -q '^I15 ' || { ok=0; echo "      $loc is not the I15 line"; }; }
t AC8 "$ok" "a LOOP REFUSED line explains its code with its path:line"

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
( cd "$P" && git checkout -q -- .claude/hooks/stop_guard.py )
python3 - "$SG" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read(); o = 'f"Hop not closed (I1). This is'
open(p, "w").write(s.replace(o, 'f"Hop not closed (I1, see D49 and L77). This is', 1))
PY
o="$(cd "$P" && bash tests/lint.sh 2>&1)" || { ok=0; echo "      an example D# or L# in a message fails lint: $(grep CODES <<<"$o")"; }
( cd "$P" && git checkout -q -- .claude/hooks/stop_guard.py )
o="$(cd "$P" && printf 'see I14 and I98\n' | bash tests/codes.sh --check 2>&1)"; rc=$?
[[ $rc -eq 1 && "$o" == *'UNKNOWN I98'* && "$o" != *'UNKNOWN I14'* ]] || { ok=0; echo "      --check: exit $rc, $o"; }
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
