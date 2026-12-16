#!/usr/bin/env bash
# Frozen acceptance oracle for t121-ci-speed: the pack's PR CI in about 15 minutes, and every check it ran before
# still runs. Written at GENERATE; EXECUTE builds against it and does not edit it. The exact texts that EXECUTE must
# write into test files and workflows are in tests/fixtures/t121/ (pinned with this file).
#   AC1  eval: no step runs control-line.sh, lint.sh or enforcement.sh; the farm runs them; a step requires all four
#   AC2  T32: tests/audit.sh on a one-row fixture; an empty shim log fails T32 (red twins: a leak, a silent audit.sh)
#   AC3  tests/audit.sh runs each plain script part once per run and reuses only a PASS, with the same verdicts
#   AC4  tests/regress.sh --shard / --join, the receipts and BDD_REGRESS_LINES
#   AC5  the merge gate skips the regression suite until stage 11 is READY and human-signed
#   AC6  workflows: the regress matrix and its join, the gradle-runner matrix, the self-check Gradle step; T97 accepts
#        only that one extra step (red twins)
#   AC7  bdd_nested_skip (tests/lib/nested.sh) and its use in t105, t106, t107 and t108
#   AC8  t111 and t99 collect their long waits after their last AC
#   AC9  docs and release 3.5.17
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR BARBAR_ROOT BDD_REGRESS_LINES \
  CASCADE_FAST CASCADE_ENFORCEMENT_NESTED
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FX="$ROOT/tests/fixtures/t121"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t121-XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test T121_TMP="$TMP"
export GIT_AUTHOR_NAME=t121 GIT_AUTHOR_EMAIL=t121@example.invalid GIT_COMMITTER_NAME=t121 GIT_COMMITTER_EMAIL=t121@example.invalid
FAILS=0
ac() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1"; else FAILS=$((FAILS + 1)); echo "FAIL  $1"; fi; }

# Shared readers for the workflow checks: a job's block, and each run block of a job as a list of dedented lines.
cat > "$TMP/wf.py" <<'PY'
import re
def read(p):
    return open(p, encoding="utf-8").read()
def lines(p):
    return read(p).split("\n")
def code(ls):
    return [l for l in ls if l.strip() and not l.lstrip().startswith("#")]
def job(text, name):
    ls = text.split("\n")
    if f"  {name}:" not in ls:
        return None
    s = ls.index(f"  {name}:")
    e = next((i for i in range(s + 1, len(ls)) if re.match(r"  \S", ls[i])), len(ls))
    return "\n".join(ls[s + 1:e])
def runs(block):
    out, ls, i = [], block.split("\n"), 0
    while i < len(ls):
        m = re.match(r"\s*(- )?run:\s*(.*)$", ls[i])
        if m and m.group(2).strip() in ("|", "|-", ">"):
            i += 1; body, ind = [], None
            while i < len(ls) and (not ls[i].strip() or ind is None or ls[i].startswith(ind)):
                if ind is None and ls[i].strip():
                    ind = re.match(r"\s*", ls[i]).group(0)
                body.append(ls[i][len(ind or ""):]); i += 1
            while body and not body[-1].strip():
                body.pop()
            out.append(body); continue
        if m:
            out.append([m.group(2).split(" #")[0].strip()])
        i += 1
    return out
PY
pyc() { python3 -B - "$@" 2>&1; }   # a check written in Python: prints what is wrong, exits non-zero when anything is
ginit() { mkdir -p "$1"; ( cd "$1" && git init -q && git symbolic-ref HEAD refs/heads/main ) >/dev/null 2>&1; printf '.cascade/\n' > "$1/.gitignore"; }
gcommit() { ( cd "$1" && git add -A && git commit -qm "${2:-c}" ) >/dev/null 2>&1; }
regmd() { local d="$1"; shift; mkdir -p "$d/docs/cascade"; { echo '# Regression suite'; echo; echo '### fixture'; for l in "$@"; do echo "REGRESS: $l"; done; } > "$d/docs/cascade/regress.md"; }
subst() {  # subst <file> <old> <new>: replace the first exact occurrence; non-zero when <old> is not there
  python3 -B -c 'import os, sys; p, o, n = sys.argv[1:4]; s = open(p).read() if os.path.isfile(p) else ""; sys.exit(1) if o not in s else open(p, "w").write(s.replace(o, n, 1))' "$1" "$2" "$3" && grep -qF -- "$3" "$1"
}
linkroot() {  # linkroot <dir> [skip…]: a pack root whose entries are links to the real ones, except the named ones
  local d="$1" f b; shift; mkdir -p "$d"
  for f in "$ROOT"/* "$ROOT"/.[!.]*; do
    [[ -e "$f" ]] || continue
    b="$(basename "$f")"; [[ "$b" == .git ]] && continue
    case " $* " in *" $b "*) continue ;; esac
    ln -s "$f" "$d/$b"
  done
}

# ---------- AC1: the eval job runs each pack check once; the farm still runs the three removed steps ----------
pyc "$ROOT" > "$TMP/o1" <<'PY'
import os, re, sys
sys.path.insert(0, os.environ["T121_TMP"]); from wf import job, read, runs
root = sys.argv[1]; bad = []
wf = read(f"{root}/.github/workflows/control-line.yml")
ev = job(wf, "eval") or ""
one = [b[0] for b in runs(ev) if len(b) == 1]
for need in ("bash tests/drift.sh", "bash tests/critique.sh", "bash tests/diverge.sh", "bash tests/i17_dune.sh", "bash tests/barbar.sh"):
    if need not in one:
        bad.append(f"the eval job has no step `run: {need}`")
ran = [l for b in runs(ev) for l in b]
present = "ls tests/control-line.sh tests/lint.sh tests/i17_dune.sh tests/enforcement.sh"
if present not in one:
    bad.append(f"the eval job has no step `run: {present}`: the farm skips a missing lint.sh or enforcement.sh")
elif "bash tests/barbar.sh" in one and one.index(present) > one.index("bash tests/barbar.sh"):
    bad.append("the presence step runs after the farm")
for gone in ("bash tests/control-line.sh", "bash tests/lint.sh", "bash tests/enforcement.sh"):
    if any(gone in l for l in ran):
        bad.append(f"the eval job still runs {gone}; the farm (tests/barbar.sh) runs it")
if not re.search(r"^\s+timeout-minutes: 60\s*$", ev, re.M): bad.append("the eval job lost timeout-minutes: 60 (t96)")
if not re.search(r"^\s+fetch-depth: 0\b", ev, re.M): bad.append("the eval job lost fetch-depth: 0")
for word in ("CASCADE_FAST", "continue-on-error"):
    if word in wf: bad.append(f"control-line.yml names {word} (T48 / T3)")
farm = read(f"{root}/tests/barbar.sh")
for s in ("control-line.sh", "lint.sh", "i17_dune.sh", "enforcement.sh"):
    if f'bash "$ROOT/tests/{s}"' not in farm: bad.append(f"the farm no longer runs tests/{s}")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; out="$(cat "$TMP/o1")"
[[ -n "$out" ]] && echo "$out"
ac "AC1 the eval job runs drift, critique, diverge, i17, a presence check of the four farm scripts and the farm, and no separate control-line, lint or enforcement step; the farm runs those" $(( rc == 0 ))

# ---------- AC2: T32 audits a one-row fixture, never the pack; an empty log fails it ----------
ok=1
pyc "$ROOT/tests/enforcement.sh" "$TMP/t32.sh" <<'PY' || ok=0
import sys
src = open(sys.argv[1], encoding="utf-8").read().split("\n")
s = next((i for i, l in enumerate(src) if l.startswith("# ---- T32 ")), None)
e = next((i for i, l in enumerate(src) if l.startswith("# ---- T34 ")), None)
loop = "for script in barbar.sh loop.sh dsharp_strength.sh audit.sh; do"
if s is None or e is None or e <= s:
    print("      tests/enforcement.sh has no T32 block between '# ---- T32 ' and '# ---- T34 '"); sys.exit(1)
block = src[s:e]
if block.count(loop) != 1:
    print(f"      T32 lost its loop line: {loop}"); sys.exit(1)
# T32 alone, for tests/audit.sh only: the other three scripts take minutes and are not changed by this slice.
block = ["for script in audit.sh; do" if l == loop else l for l in block]
head = ["#!/usr/bin/env bash", "set -uo pipefail", 'ROOT="$1"; TMP="$2"; fail=0',
        't() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }']
open(sys.argv[2], "w", encoding="utf-8").write("\n".join(head + block + ['exit "$fail"']) + "\n")
PY
mkpk() {  # mkpk <dir> [audit.sh source]: tests/ links to the real files; a sentinel audit row at the pack root
  local d="$1" f; mkdir -p "$d/tests" "$d/docs/cascade" "$d/t32tmp"
  for f in "$ROOT"/tests/*; do ln -s "$f" "$d/tests/$(basename "$f")"; done
  if [[ -n "${2:-}" ]]; then rm -f "$d/tests/audit.sh"; cp "$2" "$d/tests/audit.sh"; fi
  echo hi > "$d/README.md"
  printf '#!/usr/bin/env bash\necho ran >> "%s/sentinel"\n' "$d" > "$d/sentinel.sh"
  printf '| ID | Claim | Evidence | Status |\n|---|---|---|---|\n| FR-1 | pack row | path: README.md test: bash sentinel.sh | IMPLEMENTED |\n' > "$d/docs/cascade/10-audit.md"
}
t32() { OUT="$(bash "$TMP/t32.sh" "$1" "$1/t32tmp" 2>&1)"; }
if [[ "$ok" -eq 1 ]]; then
  mkpk "$TMP/pk1"; t32 "$TMP/pk1"
  [[ "$OUT" == *"PASS  T32"* ]] || { ok=0; echo "      T32 does not pass with the real tests/audit.sh:"; echo "$OUT" | tail -3 | sed 's/^/        /'; }
  [[ ! -e "$TMP/pk1/sentinel" ]] || { ok=0; echo "      T32 ran tests/audit.sh on the pack itself (its row ran): it must use --root on a one-row fixture"; }
  # red twin 1: an audit.sh that keeps a hook's GIT_DIR must turn T32 red
  grep -vxF 'unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR' "$ROOT/tests/audit.sh" > "$TMP/audit-leak.sh"
  if cmp -s "$TMP/audit-leak.sh" "$ROOT/tests/audit.sh"; then
    ok=0; echo "      red twin not applied: tests/audit.sh has no 'unset GIT_DIR …' line to remove"
  else
    mkpk "$TMP/pk2" "$TMP/audit-leak.sh"; t32 "$TMP/pk2"
    [[ "$OUT" == *"FAIL  T32"* ]] || { ok=0; echo "      red twin: T32 stays green when tests/audit.sh passes a hook's GIT_DIR to git"; }
  fi
  # red twin 2: an audit.sh that calls no git must turn T32 red (an empty log proves nothing)
  printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/audit-silent.sh"
  mkpk "$TMP/pk3" "$TMP/audit-silent.sh"; t32 "$TMP/pk3"
  [[ "$OUT" == *"FAIL  T32"* && "$OUT" == *"called no git"* ]] \
    || { ok=0; echo "      red twin: T32 stays green (or does not say 'called no git') when tests/audit.sh runs no git"; }
fi
ac "AC2 T32 runs tests/audit.sh with --root on a one-row fixture whose test runs git; T32 fails on a leak and on an empty shim log" "$ok"

# ---------- AC3: each plain test part runs once per audit run; verdicts unchanged ----------
ok=1
A3="$TMP/a3"; mkdir -p "$A3/docs/cascade" "$A3/sub"; echo hi > "$A3/README.md"
cat > "$A3/count.sh" <<'SH'
#!/usr/bin/env bash
echo "$1" >> "$T121_TMP/count.log"
case "$1" in
  bad*)   exit 1 ;;
  need*)  [[ -n "${NEED:-}" ]] ;;
  mkflag) touch "$T121_TMP/a3.flag" ;;
  flag)   [[ -e "$T121_TMP/a3.flag" ]] ;;
esac
SH
cat > "$A3/docs/cascade/10-audit.md" <<'MD'
| ID | Claim | Evidence | Status |
|---|---|---|---|
| FR-1 | one | path: README.md test: bash count.sh a && bash count.sh b | IMPLEMENTED |
| FR-2 | two | path: README.md test: bash count.sh a | IMPLEMENTED |
| FR-3 | three | path: README.md test: bash count.sh bad1 && bash count.sh c1 | IMPLEMENTED |
| FR-4 | four | path: README.md test: bash count.sh bad1 | IMPLEMENTED |
| FR-5 | five | path: README.md test: bash count.sh d; true | IMPLEMENTED |
| FR-6 | six | path: README.md test: bash count.sh d; true | IMPLEMENTED |
| FR-7 | seven | path: README.md test: E=1 bash count.sh e && bash count.sh a | IMPLEMENTED |
| FR-8 | eight | path: README.md test: cd sub && bash ../count.sh f | IMPLEMENTED |
| FR-9 | nine | path: README.md test: export NEED=1 && bash count.sh needx | IMPLEMENTED |
| FR-10 | ten | path: README.md test: bash count.sh flag | IMPLEMENTED |
| FR-11 | eleven | path: README.md test: bash count.sh mkflag && bash count.sh flag | IMPLEMENTED |
MD
for round in 1 2; do
  rm -f "$TMP/a3.flag"
  out="$(bash "$ROOT/tests/audit.sh" --root "$A3" 2>&1)"; rc=$?
  pyc "$round" "$rc" "$out" "$TMP/count.log" <<'PY' || ok=0
import collections, re, sys
rnd, rc, out, log = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
bad = []
got = collections.Counter(open(log).read().split())
want = {k: v * rnd for k, v in {"a": 1, "b": 1, "bad1": 2, "d": 2, "e": 1, "f": 1, "needx": 1, "flag": 2, "mkflag": 1}.items()}
if dict(got) != want:
    bad.append(f"after audit run {rnd} the test parts ran {dict(sorted(got.items()))}, want {dict(sorted(want.items()))}")
if got["c1"]: bad.append("c1 ran: a part after a failing part ran")
if got["bad1"] < 2 * rnd or got["flag"] < 2 * rnd: bad.append("a failed part was reused; only a PASS may be reused")
verdicts = [m.groups() for m in (re.match(r"^(\w+)\s+(FR-\d+)\b", l) for l in out.splitlines()) if m]
exp = [("IMPLEMENTED", "FR-1"), ("IMPLEMENTED", "FR-2"), ("VIOLATED", "FR-3"), ("VIOLATED", "FR-4"),
       ("IMPLEMENTED", "FR-5"), ("IMPLEMENTED", "FR-6"), ("IMPLEMENTED", "FR-7"), ("IMPLEMENTED", "FR-8"),
       ("IMPLEMENTED", "FR-9"), ("VIOLATED", "FR-10"), ("IMPLEMENTED", "FR-11")]
if verdicts != exp: bad.append(f"verdicts {verdicts}, want {exp}")
if "AUDIT 8/11" not in out or "Audit verdict: DIRTY" not in out or rc != 1: bad.append(f"score/verdict/rc changed (rc {rc})")
if "test red: bash count.sh bad1 && bash count.sh c1" not in out: bad.append("FR-3's note does not name its test as written")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
done
ac "AC3 tests/audit.sh runs each plain script part once per run and reuses only its PASS; a part after a failure does not run; a failed part runs again; cd, export and other values run whole for each row; a second run runs them again; verdicts, score and exit code unchanged" "$ok"

# ---------- AC4: regress.sh --shard / --join, receipts, BDD_REGRESS_LINES ----------
ok=1
A4="$TMP/a4"; mkdir -p "$A4/env"; export T121_A4="$A4"
cat > "$A4/t.sh" <<'SH'
#!/usr/bin/env bash
echo "$1" >> "$T121_A4/ran.log"
printf '%s' "${BDD_REGRESS_LINES-<unset>}" > "$T121_A4/env/$1"
[[ "$1" != x* ]]
SH
rs() { : > "$A4/ran.log"; rm -f "$A4"/env/*; OUT="$(bash "$ROOT/tests/regress.sh" --root "$@" 2>&1)"; RC=$?; RAN="$(tr '\n' ' ' < "$A4/ran.log" | sed 's/ $//')"; }
receipt_is() {  # receipt_is <file> <line…>: the receipt holds exactly these lines
  python3 -B -c '
import sys
try: got = open(sys.argv[1], encoding="utf-8").read().split("\n")
except OSError: sys.exit(1)
while got and got[-1] == "": got.pop()
sys.exit(0 if got == sys.argv[2:] else 1)' "$@"
}
env_all() {  # env_all <name…>: each named line saw BDD_REGRESS_LINES equal to $ENVWANT
  local n; for n in "$@"; do [[ -f "$A4/env/$n" && "$(cat "$A4/env/$n")" == "$ENVWANT" ]] || return 1; done
}
P4="$A4/p"; ginit "$P4"; cp "$A4/t.sh" "$P4/t.sh"
regmd "$P4" "bash t.sh a" "bash t.sh b" "bash t.sh c" "bash t.sh d" "bash t.sh e" "bash t.sh f"
printf '# seconds\tcommand\n100\tbash t.sh a\n10\tbash t.sh b\n50\tbash t.sh d\n40\tbash t.sh e\n10\tbash t.sh f\noops\tbash t.sh c\n' \
  > "$P4/docs/cascade/regress-durations.tsv"
gcommit "$P4"; SHA="$(git -C "$P4" rev-parse HEAD)"
ENVWANT="$(printf '%s\n' 'bash t.sh a' 'bash t.sh b' 'bash t.sh c' 'bash t.sh d' 'bash t.sh e' 'bash t.sh f')"
J="$A4/j"; mkdir -p "$J"
shard() {  # shard <i/n> <ran, space-separated> <receipt line…>
  local s="$1" want="$2"; shift 2
  local f="$P4/.cascade/regress/shard-${s%/*}-of-${s#*/}.tsv"
  rs "$P4" --shard "$s"
  [[ "$RC" -eq 0 && "$RAN" == "$want" ]] || { ok=0; echo "      --shard $s ran [$RAN] (rc $RC), want [$want] (rc 0)"; }
  receipt_is "$f" "HEAD	$SHA" "$@" || { ok=0; echo "      --shard $s receipt: [$(tr '\t\n' '> ' 2>/dev/null < "$f")]"; }
  # shellcheck disable=SC2086   # $want is a list of names
  env_all $want || { ok=0; echo "      --shard $s: a line did not see BDD_REGRESS_LINES = all six lines of the run"; }
  cp "$f" "$J/" 2>/dev/null
}
shard 1/3 "a"     "PASS	bash t.sh a"
shard 2/3 "b c f" "PASS	bash t.sh b" "PASS	bash t.sh c" "PASS	bash t.sh f"
shard 3/3 "d e"   "PASS	bash t.sh d" "PASS	bash t.sh e"
rs "$P4"
[[ "$RC" -eq 0 && "$RAN" == "a b c d e f" ]] || { ok=0; echo "      no --shard ran [$RAN] (rc $RC), want every line"; }
env_all a b c d e f || { ok=0; echo "      no --shard: a line did not see BDD_REGRESS_LINES = all six lines"; }
for v in 0/3 4/3 1/0 x/3 3 2/x; do
  rs "$P4" --shard "$v"
  [[ "$RC" -eq 64 && -z "$RAN" ]] || { ok=0; echo "      --shard $v: rc $RC, ran [$RAN]; want 64 and nothing run"; }
done
jn() { OUT="$(bash "$ROOT/tests/regress.sh" --root "$P4" --join "$1" 2>&1)"; RC=$?; }
jcase() { rm -rf "$A4/$1"; cp -R "$J" "$A4/$1"; }
jwhy() {  # jwhy <what> <reason>: the join failed and printed `JOIN  <reason>` (round 2: each check names itself)
  [[ "$RC" -ne 0 ]] || { ok=0; echo "      --join passed $1"; return; }
  grep -qF -- "JOIN  $2" <<<"$OUT" || { ok=0; echo "      --join with $1 did not print 'JOIN  $2': $(echo "$OUT" | head -3 | tr '\n' '|')"; }
}
jn "$J"
[[ "$RC" -eq 0 && "$OUT" == *"REGRESS JOIN 6/6"* ]] || { ok=0; echo "      --join of the three receipts: rc $RC, want 0 and REGRESS JOIN 6/6: $(echo "$OUT" | tail -1)"; }
jcase jm; rm -f "$A4/jm/shard-2-of-3.tsv"; jn "$A4/jm"; jwhy "a receipt missing" "no receipt for shard 2 of 3"
jcase jl; subst "$A4/jl/shard-2-of-3.tsv" "PASS	bash t.sh c
" "" || ok=0; jn "$A4/jl"; jwhy "one suite line in no receipt" "in no receipt: bash t.sh c"
jcase jd; printf 'PASS\tbash t.sh a\n' >> "$A4/jd/shard-3-of-3.tsv"; jn "$A4/jd"; jwhy "a line in two receipts" "in more than one receipt: bash t.sh a"
jcase jf; subst "$A4/jf/shard-1-of-3.tsv" "PASS	bash t.sh a" "FAIL	bash t.sh a" || ok=0; jn "$A4/jf"
[[ "$RC" -ne 0 && "$OUT" == *"REGRESS JOIN 5/6"* ]] || { ok=0; echo "      --join with a FAIL line: rc $RC, want non-zero and REGRESS JOIN 5/6"; }
jwhy "a FAIL line" "FAIL  bash t.sh a"
jcase js; printf 'PASS\tbash t.sh zz\n' >> "$A4/js/shard-1-of-3.tsv"; jn "$A4/js"; jwhy "a line that is not in the suite" "not a suite line: bash t.sh zz"
jcase jg; printf 'garbage\n' >> "$A4/jg/shard-1-of-3.tsv"; jn "$A4/jg"; jwhy "a line that is not PASS|FAIL|SKIP<TAB>command" "shard-1-of-3.tsv: not a receipt line"
jcase jk; subst "$A4/jk/shard-1-of-3.tsv" "PASS	bash t.sh a" "SKIP	bash t.sh a" || ok=0; jn "$A4/jk"
jwhy "a SKIP for a line that is not '# gate-only'" "shard-1-of-3.tsv: SKIP for a line that is not '# gate-only'"
jcase jx; cp "$J/shard-1-of-3.tsv" "$A4/jx/shard-1-of-2.tsv" 2>/dev/null; jn "$A4/jx"; jwhy "receipts of two shard counts" "receipts of more than one shard count"
# two complete sets of receipts, of 1 and of 2 shards, that hold every suite line exactly once between them
mkdir -p "$A4/jy"; printf 'HEAD\t%s\nPASS\tbash t.sh a\nPASS\tbash t.sh b\nPASS\tbash t.sh c\n' "$SHA" > "$A4/jy/shard-1-of-1.tsv"
printf 'HEAD\t%s\nPASS\tbash t.sh d\nPASS\tbash t.sh e\n' "$SHA" > "$A4/jy/shard-1-of-2.tsv"
printf 'HEAD\t%s\nPASS\tbash t.sh f\n' "$SHA" > "$A4/jy/shard-2-of-2.tsv"
jn "$A4/jy"; jwhy "two complete receipt sets of 1 and 2 shards with each line once" "receipts of more than one shard count"
mkdir -p "$A4/je"; jn "$A4/je"; jwhy "no receipt" "no shard-<I>-of-<N>.tsv receipt"
: > "$A4/ran.log"; OUT="$(bash "$ROOT/tests/regress.sh" --root "$P4" --shard 1/3 --join "$J" 2>&1)"; RC=$?
[[ "$RC" -eq 64 && ! -s "$A4/ran.log" ]] || { ok=0; echo "      --shard with --join: rc $RC, want 64 and nothing run"; }
# --gate --ci: a gate-only line is a SKIP in its shard's receipt and not in BDD_REGRESS_LINES; a red line is a FAIL
P5="$A4/q"; ginit "$P5"; cp "$A4/t.sh" "$P5/t.sh"
regmd "$P5" "bash t.sh g1" "bash t.sh xfail" "bash t.sh g2 # gate-only"; gcommit "$P5"; SHA5="$(git -C "$P5" rev-parse HEAD)"
ENVWANT="$(printf '%s\n' 'bash t.sh g1' 'bash t.sh xfail')"; J5="$A4/j5"; mkdir -p "$J5"
rs "$P5" --gate --ci --shard 1/2
[[ "$RC" -eq 0 && "$RAN" == "g1" && "$OUT" == *"SKIP  gate-only  bash t.sh g2 # gate-only"* ]] \
  || { ok=0; echo "      --gate --ci --shard 1/2: rc $RC ran [$RAN]; want rc 0, g1 run and g2 skipped as gate-only"; }
receipt_is "$P5/.cascade/regress/shard-1-of-2.tsv" "HEAD	$SHA5" "PASS	bash t.sh g1" "SKIP	bash t.sh g2 # gate-only" \
  || { ok=0; echo "      --gate --ci shard 1/2 receipt: [$(tr '\t\n' '> ' 2>/dev/null < "$P5/.cascade/regress/shard-1-of-2.tsv")]"; }
env_all g1 || { ok=0; echo "      --ci: BDD_REGRESS_LINES is not the two lines this run executes (gate-only excluded)"; }
cp "$P5/.cascade/regress/shard-1-of-2.tsv" "$J5/" 2>/dev/null
rs "$P5" --gate --ci --shard 2/2
[[ "$RC" -ne 0 && "$RAN" == "xfail" ]] || { ok=0; echo "      --gate --ci --shard 2/2: rc $RC ran [$RAN]; want non-zero, xfail run"; }
receipt_is "$P5/.cascade/regress/shard-2-of-2.tsv" "HEAD	$SHA5" "FAIL	bash t.sh xfail" || { ok=0; echo "      a red line is not FAIL in its receipt"; }
cp "$P5/.cascade/regress/shard-2-of-2.tsv" "$J5/" 2>/dev/null
OUT="$(bash "$ROOT/tests/regress.sh" --root "$P5" --gate --ci --join "$J5" 2>&1)"; RC=$?
[[ "$RC" -ne 0 && "$OUT" == *"REGRESS JOIN 1/2"* ]] || { ok=0; echo "      --gate --ci --join with a FAIL: rc $RC, want non-zero and REGRESS JOIN 1/2"; }
# with xfail's line made a PASS the --ci join passes; without the gate-only line's SKIP it fails (round 2)
J6="$A4/j6"; rm -rf "$J6"; cp -R "$J5" "$J6"; subst "$J6/shard-2-of-2.tsv" "FAIL	bash t.sh xfail" "PASS	bash t.sh xfail" || ok=0
OUT="$(bash "$ROOT/tests/regress.sh" --root "$P5" --gate --ci --join "$J6" 2>&1)"; RC=$?
[[ "$RC" -eq 0 && "$OUT" == *"REGRESS JOIN 2/2"* ]] || { ok=0; echo "      --gate --ci --join of two PASS lines and a gate-only SKIP: rc $RC, want 0 and REGRESS JOIN 2/2"; }
subst "$J6/shard-1-of-2.tsv" "SKIP	bash t.sh g2 # gate-only
" "" || ok=0
OUT="$(bash "$ROOT/tests/regress.sh" --root "$P5" --gate --ci --join "$J6" 2>&1)"; RC=$?
jwhy "a '# gate-only' line in no receipt under --ci" "in no receipt: bash t.sh g2 # gate-only"
# a receipt from another commit is refused
echo changed > "$P4/README.md"; gcommit "$P4"; jn "$J"; jwhy "receipts written at another commit" "shard-1-of-3.tsv was not written at this commit"
# the committed weights
pyc "$ROOT" <<'PY' || ok=0
import re, sys
root = sys.argv[1]
try: rows = open(f"{root}/docs/cascade/regress-durations.tsv", encoding="utf-8").read().splitlines()
except OSError: print("      docs/cascade/regress-durations.tsv is missing"); sys.exit(1)
w = {}
for r in rows:
    m = re.match(r"^(\d+(?:\.\d+)?)\t(.+)$", r)
    if m: w[m.group(2)] = float(m.group(1))
bad = []
if len(w) < 40: bad.append(f"regress-durations.tsv has {len(w)} weights, want one for each line of the PR #46 run (42)")
for t in ("t111_canvas_session_bridge", "t99_gate_timeout", "t108_work_in_flight", "t105_question_not_a_hop"):
    if w.get(f"bash tests/ac/{t}.sh", 0) < 60: bad.append(f"no measured weight (>= 60 s) for bash tests/ac/{t}.sh")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
ac "AC4 --shard I/N splits longest-first and writes a receipt; --join needs every line exactly once, no FAIL, one shard count and this commit, and names each failed check; bad --shard and --shard with --join exit 64; every line sees BDD_REGRESS_LINES; weights committed" "$ok"

# ---------- AC5: the gate runs the regression suite only for a READY, human-signed stage 11 ----------
ok=1
A5="$TMP/a5"; mkdir -p "$A5"; export T121_A5="$A5"
SKIPLINE="  RG SKIPPED  stage 11 is not READY and human-signed — the merge gate runs the regression suite once it is"
mkg() {  # mkg <name> <fixture> <regress line…>
  local d="$A5/$1" fx="$2"; shift 2
  mkdir -p "$d"; cp -R "$ROOT/evals/fixtures/$fx/." "$d/"
  printf '#!/usr/bin/env bash\necho "$1" >> "$T121_A5/ran.log"\n[[ "$1" != red ]]\n' > "$d/mark.sh"
  ginit "$d"; regmd "$d" "$@"; gcommit "$d"
}
gate() { : > "$A5/ran.log"; OUT="$(BARBAR_ROOT="$A5/$1" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; RC=$?; RAN="$(tr '\n' ' ' < "$A5/ran.log" | sed 's/ $//')"; }
mkg ready ready-product "bash mark.sh ready"; gate ready
[[ "$RC" -eq 0 && "$RAN" == "ready" && "$OUT" == *"BARBAR merge ALLOWED"*"+ REGRESS 1/1."* && "$OUT" != *"RG SKIPPED"* ]] \
  || { ok=0; echo "      a signed READY product: rc $RC ran [$RAN]; want ALLOWED with the suite run (+ REGRESS 1/1.)"; }
for n in unsigned:unsigned-ready-product none:no-prr-product; do
  mkg "${n%%:*}" "${n#*:}" "bash mark.sh ${n%%:*}"; gate "${n%%:*}"
  [[ "$RC" -ne 0 && -z "$RAN" ]] || { ok=0; echo "      ${n#*:}: the gate ran the regression suite (ran [$RAN]) before stage 11 is READY and signed"; }
  grep -qxF -- "$SKIPLINE" <<<"$OUT" || { ok=0; echo "      ${n#*:}: the gate did not print the RG SKIPPED line"; }
  grep -E '^BARBAR merge REFUSED' <<<"$OUT" | grep -qF '(REGRESS skipped)' || { ok=0; echo "      ${n#*:}: the refusal does not show (REGRESS skipped)"; }
done
mkg red ready-product "bash mark.sh red"; gate red
[[ "$RC" -ne 0 && "$RAN" == "red" && "$OUT" == *"  RG FAIL bash mark.sh red"* ]] \
  || { ok=0; echo "      a signed READY product with a red line: rc $RC ran [$RAN]; want REFUSED with RG FAIL"; }
ac "AC5 the gate skips the regression suite and says so while stage 11 is not READY and human-signed, and runs it (and refuses on a red line) once it is" "$ok"

# ---------- AC6: the workflows, and T97 with its one Gradle step ----------
ok=1
pyc "$ROOT" "$FX" > "$TMP/o2" <<'PY'
import os, re, sys
sys.path.insert(0, os.environ["T121_TMP"]); from wf import code, job, read, runs
root, fx = sys.argv[1], sys.argv[2]; bad = []
G = read(f"{fx}/gradle_step.txt").rstrip("\n").split("\n")
GR = read(f"{fx}/gradle_runner_block.txt").rstrip("\n").split("\n")
cl = read(f"{root}/.github/workflows/control-line.yml")
reg = job(cl, "regress")
if reg is None:
    bad.append("control-line.yml has no regress job")
else:
    R = runs(reg); want = ["bash tests/regress.sh --gate --ci --shard ${{ matrix.shard }}/4"]
    if G not in R: bad.append("the regress job lost the pinned Gradle 9.1.0 step (tests/fixtures/t121/gradle_step.txt)")
    if want not in R: bad.append(f"the regress job does not run `{want[0]}`")
    elif G in R and R.index(G) > R.index(want): bad.append("the regress job fetches Gradle after it runs the suite")
    for pat, what in ((r"^\s+fail-fast: false\s*$", "fail-fast: false"), (r"^\s+shard: \[1, 2, 3, 4\]\s*$", "shard: [1, 2, 3, 4]"),
                      (r"^\s+fetch-depth: 0\b", "fetch-depth: 0"), (r"^\s+(- )?uses: actions/upload-artifact@v4\s*$", "an upload-artifact@v4 step"),
                      (r"^\s+(- )?if: \$\{\{ !cancelled\(\) \}\}\s*$", "if: ${{ !cancelled() }} on the receipt upload"),
                      (r"^\s+name: regress-shard-\$\{\{ matrix\.shard \}\}\s*$", "the artifact name regress-shard-${{ matrix.shard }}"),
                      (r"^\s+path: \.cascade/regress/shard-\*\.tsv\s*$", "the receipt path .cascade/regress/shard-*.tsv"),
                      (r"^\s+include-hidden-files: true\s*$", "include-hidden-files: true (.cascade/ is hidden)")):
        if not re.search(pat, reg, re.M): bad.append(f"the regress job lacks {what}")
m = re.search(r"\n  regress:\n((?:    .*\n|\s*\n)*)", cl)   # t78 AC10's own check
if not (m and "bash tests/regress.sh --gate --ci" in m.group(1) and "fetch-depth: 0" in m.group(1)):
    bad.append("t78 AC10's check on the regress job no longer holds")
jn = job(cl, "regress-join")
if jn is None:
    bad.append("control-line.yml has no regress-join job")
else:
    if ["bash tests/regress.sh --gate --ci --join .cascade/regress-receipts"] not in runs(jn):
        bad.append("regress-join does not run `bash tests/regress.sh --gate --ci --join .cascade/regress-receipts`")
    for pat, what in ((r"^    name: regress\s*$", "name: regress (the check name the regress job had before)"),
                      (r"^    needs: regress\s*$", "needs: regress"), (r"^    if: \$\{\{ !cancelled\(\) \}\}\s*$", "if: ${{ !cancelled() }}"),
                      (r"^\s+fetch-depth: 0\b", "fetch-depth: 0"), (r"^\s+(- )?uses: actions/download-artifact@v4\s*$", "a download-artifact@v4 step"),
                      (r"^\s+pattern: regress-shard-\*\s*$", "pattern: regress-shard-*"), (r"^\s+merge-multiple: true\s*$", "merge-multiple: true"),
                      (r"^\s+path: \.cascade/regress-receipts\s*$", "path: .cascade/regress-receipts")):
        if not re.search(pat, jn, re.M): bad.append(f"regress-join lacks {what}")
if not re.search(r"^REGRESS: bash tests/ac/t101_goal_verdict_cache\.sh\s*$", read(f"{root}/docs/cascade/regress.md"), re.M):
    bad.append("regress.md lost t101's line: t101 runs with real Gradle only there now")
ps = read(f"{root}/.github/workflows/pack-self-check.yml")
sc = job(ps, "self-check") or ""
R = runs(sc)
gates = [b for b in R if any("tests/barbar.sh gate" in l for l in b)]
if len(gates) != 1: bad.append(f"the self-check job has {len(gates)} steps that call the gate, want 1")
elif [b for b in R if b is not gates[0]] != [G]:
    bad.append("the self-check job's only other run step must be the pinned Gradle 9.1.0 step (tests/fixtures/t121/gradle_step.txt)")
elif R.index(G) > R.index(gates[0]): bad.append("the self-check job fetches Gradle after the gate")
if "      - name: real Gradle 9.1.0 for t101\n        run: |\n" not in sc:
    bad.append("the self-check job has no step `- name: real Gradle 9.1.0 for t101` with `run: |`")
gr = job(ps, "gradle-runner") or ""
cmds = ['CONF_MS=1000 bash tests/stress/gradle_runner.sh "$G85" "$G91"', 'bash tests/stress/law_harness.sh "$G85" "$G91"',
        'bash tests/stress/affected.sh "$G91"', 'bash tests/stress/verdict_cache.sh "$G91"',
        'bash tests/stress/gradle_tuning.sh "$G85" "$G91"']
ent = []
for v in re.findall(r"^\s+- cmd: (.+?)\s*$", gr, re.M):
    ent.append(v[1:-1] if len(v) > 1 and v[0] == v[-1] and v[0] in "'\"" and v.count(v[0]) == 2 else v)
if sorted(ent) != sorted(cmds): bad.append(f"the gradle-runner matrix entries are {ent}, want {cmds}")
if not re.search(r"^\s+fail-fast: false\s*$", gr, re.M): bad.append("the gradle-runner matrix lacks fail-fast: false")
if [code(b) for b in runs(gr)] != [code(GR)]:
    bad.append("the gradle-runner job's run step is not tests/fixtures/t121/gradle_runner_block.txt")
if "t101_goal_verdict_cache" in gr: bad.append("gradle-runner still runs t101 (the regress job runs it)")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; out="$(cat "$TMP/o2")"
[[ -n "$out" ]] && echo "$out"
[[ "$rc" -eq 0 ]] || ok=0
t97out="$(bash "$ROOT/tests/ac/t97_self_check_gate.sh" 2>&1)" \
  || { ok=0; echo "      tests/ac/t97_self_check_gate.sh fails on the tree:"; grep -E 'FAIL' <<<"$t97out" | head -5 | sed 's/^/        /'; }
t97twin() {  # t97twin <name> <python edit of pack-self-check.yml>: T97 must fail on the edited workflow
  local d="$TMP/t97-$1"; linkroot "$d" .github; mkdir -p "$d/.github/workflows"; cp "$ROOT"/.github/workflows/*.yml "$d/.github/workflows/"
  if ! python3 -B -c "$2" "$d/.github/workflows/pack-self-check.yml"; then ok=0; echo "      red twin $1 not applied: its text is not in pack-self-check.yml"; return; fi
  bash "$d/tests/ac/t97_self_check_gate.sh" >/dev/null 2>&1 && { ok=0; echo "      red twin $1: T97 passes it"; }
}
t97twin extra-step 'import sys; p = sys.argv[1]; s = open(p).read(); k = "\n  gradle-runner:\n"
sys.exit(1) if k not in s else open(p, "w").write(s.replace(k, "\n      - name: extra\n        run: echo extra" + k, 1))'
t97twin other-sha 'import sys; p = sys.argv[1]; s = open(p).read(); k = "echo \"a17ddd85"
sys.exit(1) if k not in s else open(p, "w").write(s.replace(k, "echo \"b17ddd85", 1))'
t97twin env-line 'import re, sys; p = sys.argv[1]; s = open(p).read(); k = r"(?m)^(\s*)(echo \"JAVA_HOME=\$JAVA_HOME_21_X64\" >> \"\$GITHUB_ENV\")$"
sys.exit(1) if not re.search(k, s) else open(p, "w").write(re.sub(k, lambda m: m.group(0) + "\n" + m.group(1) + "echo \"BARBAR_ROOT=evals/fixtures/ready-product\" >> \"$GITHUB_ENV\"", s, count=1))'
t97twin gradle-after-gate 'import re, sys; p = sys.argv[1]; s = open(p).read(); k = "\n  gradle-runner:\n"
m = re.search(r"(?m)^      - name: real Gradle 9\.1\.0 for t101\n        run: \|\n(?:          .*\n)*?          echo \"JAVA_HOME=\$JAVA_HOME_21_X64\" >> \"\$GITHUB_ENV\"\n", s)
sys.exit(1) if not m or k not in s else open(p, "w").write(s.replace(m.group(0), "", 1).replace(k, "\n" + m.group(0) + k[1:], 1))'
t97twin two-gates 'import sys; p = sys.argv[1]; s = open(p).read(); k = "\n  gradle-runner:\n"
sys.exit(1) if k not in s else open(p, "w").write(s.replace(k, "\n      - name: gate again\n        run: bash tests/barbar.sh gate" + k, 1))'
ac "AC6 regress is a 4-shard matrix with receipts and a regress-join job that reports as regress; gradle-runner is a 5-job matrix without t101; self-check fetches the pinned Gradle before the gate; T97 passes it and fails an extra step, another checksum, an extra line, Gradle after the gate and two gate steps" "$ok"

# ---------- AC7: bdd_nested_skip, and the four tests that use it ----------
ok=1
nst() {  # nst <want rc> <BDD_REGRESS_LINES or the word UNSET> <name>
  local rc
  if [[ "$2" == UNSET ]]; then
    bash -uc '. "$1/tests/lib/nested.sh" 2>/dev/null && x=keep && ok=1 && { bdd_nested_skip "$2"; r=$?; [[ "$x" == keep && "$ok" == 1 ]] || exit 9; exit "$r"; }' _ "$ROOT" "$3"
  else
    BDD_REGRESS_LINES="$2" bash -uc '. "$1/tests/lib/nested.sh" 2>/dev/null && x=keep && ok=1 && { bdd_nested_skip "$2"; r=$?; [[ "$x" == keep && "$ok" == 1 ]] || exit 9; exit "$r"; }' _ "$ROOT" "$3"
  fi
  rc=$?
  [[ "$rc" -eq "$1" ]] || { ok=0; echo "      bdd_nested_skip $3 with BDD_REGRESS_LINES=[${2//$'\n'/\\n}] returned $rc, want $1"; }
}
L104="bash tests/ac/t104_pattern_report.sh"; L106="bash tests/ac/t106_lessons.sh"
nst 1 UNSET t104_pattern_report
nst 1 "" t104_pattern_report
nst 0 "$L104" t104_pattern_report
nst 0 "$L104"$'\n'"$L106" t106_lessons
nst 1 "$L104"$'\n'"$L106" t107_lesson_recall
nst 1 "T96_FAST=1 bash tests/ac/t96_install_repairs.sh" t96_install_repairs
nst 1 "$L104 # gate-only" t104_pattern_report
nst 1 "$L104; true" t104_pattern_report
nst 1 " $L104" t104_pattern_report
nst 1 "$L104" t104
nst 1 "bash tests/ac/t104.sh" t1.4
pyc "$ROOT" "$FX" > "$TMP/o3" <<'PY'
import sys
root, fx = sys.argv[1], sys.argv[2]; bad = []
call = open(f"{fx}/nested_call.txt").read().rstrip("\n")
old106, new106 = open(f"{fx}/t106_call.txt").read().rstrip("\n").split("\n")
src = '. "$ROOT/tests/lib/nested.sh"'; skip = '  bdd_nested_skip "$x" && continue'
loops = {"t105_question_not_a_hop": "for x in t107_lesson_recall t106_lessons t63_quiet_stop_guard; do",
         "t107_lesson_recall": "for x in t104_pattern_report t106_lessons; do",
         "t108_work_in_flight": "for x in t105_question_not_a_hop t63_quiet_stop_guard; do"}
for name in ("t105_question_not_a_hop", "t106_lessons", "t107_lesson_recall", "t108_work_in_flight"):
    L = open(f"{root}/tests/ac/{name}.sh", encoding="utf-8").read().split("\n")
    if L.count(src) != 1: bad.append(f"{name}: no single line `{src}`"); continue
    i = L.index(src)
    if name == "t106_lessons":
        if L.count(new106) != 1 or old106 in L: bad.append(f"{name}: its t104 call is not tests/fixtures/t121/t106_call.txt line 2")
        elif L.index(new106) < i: bad.append(f"{name}: nested.sh is sourced after its first use")
        if sum("bdd_nested_skip" in l for l in L) != 1: bad.append(f"{name}: bdd_nested_skip is used more than once")
        continue
    lp = loops[name]
    if L.count(lp) != 1: bad.append(f"{name}: the loop line `{lp}` changed"); continue
    j = L.index(lp)
    if L[j + 1:j + 3] != [skip, call]: bad.append(f"{name}: the loop body is not `{skip.strip()}` then the old call")
    if j < i: bad.append(f"{name}: nested.sh is sourced after the loop")
    if sum("bdd_nested_skip" in l for l in L) != 1: bad.append(f"{name}: bdd_nested_skip is used more than once")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; out="$(cat "$TMP/o3")"
[[ -n "$out" ]] && echo "$out"
[[ "$rc" -eq 0 ]] || ok=0
ac "AC7 bdd_nested_skip <name> is 0 only for an exact 'bash tests/ac/<name>.sh' line of BDD_REGRESS_LINES and changes no caller variable; t105, t106, t107 and t108 skip their nested runs of regress lines with it" "$ok"

# ---------- AC8: t111 and t99 collect their long waits after their last AC ----------
pyc "$ROOT" "$FX" > "$TMP/o4" <<'PY'
import os, sys
sys.path.insert(0, os.environ["T121_TMP"]); from wf import code, lines
root, fx = sys.argv[1], sys.argv[2]; bad = []
def idx(L, pred, what):
    i = [n for n, l in enumerate(L) if pred(l)]
    if len(i) != 1: bad.append(f"{what}: found {len(i)} times, want 1"); return None
    return i[0]
L = lines(f"{root}/tests/ac/t111_canvas_session_bridge.sh")
h2 = idx(L, lambda l: l.startswith("# ---------- AC2:"), "t111 AC2 header")
a6 = idx(L, lambda l: l.startswith('t AC6 "$ok"'), "t111 `t AC6` line")
if h2 is not None:
    if code(L[:h2])[-3:] != ['cv stop --repo "$R1P" >/dev/null 2>&1', 'export FAKE_CODEX_STATE="$TMP/state1.json"', "ok1=$ok"]:
        bad.append("t111: AC1's body does not end with `ok1=$ok` right after its last export")
if a6 is not None:
    e = next((n for n in range(a6 + 1, len(L)) if L[n] == "echo"), None)
    if e is None or code(L[a6 + 1:e]) != code(lines(f"{fx}/t111_collect.txt")):
        bad.append("t111: the code between `t AC6` and the final `echo` is not tests/fixtures/t121/t111_collect.txt")
for w in ('wait "$LOST_PID"', 'wait "$NOAPP_PID"'):
    if L.count(w) != 1: bad.append(f"t111: `{w}` appears {L.count(w)} times, want 1")
L = lines(f"{root}/tests/ac/t99_gate_timeout.sh")
f = idx(L, lambda l: l == 'fixroot "$TMP/r2k" 120', "t99 `fixroot \"$TMP/r2k\" 120`")
h3 = idx(L, lambda l: l.startswith("# ---- AC3 "), "t99 AC3 header")
a6 = idx(L, lambda l: l.startswith('ac AC6 "$ok"'), "t99 `ac AC6` line")
if f is not None and h3 is not None:
    p = next((n for n in range(f + 1, len(L)) if L[n] == "PY2"), None)
    if p is None or p > h3 or code(L[p + 1:h3]) != code(lines(f"{fx}/t99_launch.txt")):
        bad.append("t99: the code between the r2k stub's PY2 and AC3 is not tests/fixtures/t121/t99_launch.txt")
if a6 is not None:
    e = next((n for n in range(a6 + 1, len(L)) if L[n] == "echo"), None)
    if e is None or code(L[a6 + 1:e]) != code(lines(f"{fx}/t99_collect.txt")):
        bad.append("t99: the code between `ac AC6` and the final `echo` is not tests/fixtures/t121/t99_collect.txt")
if sum(l.startswith("ac AC2 ") for l in L) != 1: bad.append("t99: `ac AC2` is not printed exactly once")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; out="$(cat "$TMP/o4")"
[[ -n "$out" ]] && echo "$out"
ac "AC8 t111 collects AC1's two 120 s probes after AC6, and t99 runs AC2's real timeout in the background and collects it after AC6, with every assertion unchanged" $(( rc == 0 ))

# ---------- AC9: docs and release 3.5.17 ----------
pyc "$ROOT" > "$TMP/o5" <<'PY'
import json, re, sys
root = sys.argv[1]; bad = []
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
try:
    if tuple(int(x) for x in v.split(".")) < (3, 5, 17): bad.append(f"VERSION {v} is older than 3.5.17")
except ValueError: bad.append(f"VERSION {v!r} is not a version")
if json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] != v: bad.append("claude plugin.json version")
if json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] != v: bad.append("codex plugin.json version")
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
if [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] != [v]: bad.append("marketplace.json version")
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.17 .*?(?=^## |\Z)", log, re.M | re.S)
if not m: bad.append("CHANGELOG.md has no ## 3.5.17 section")
else:
    for needle in ("--shard", "--join", "regress-join", "RG SKIPPED", "bdd_nested_skip"):
        if needle not in m.group(0): bad.append(f"the 3.5.17 entry does not name {needle!r}")
usage = open(f"{root}/USAGE.md", encoding="utf-8").read()
u = re.search(r"^### B31\. .*?(?=^### |\Z)", usage, re.M | re.S)
if not u: bad.append("USAGE.md has no ### B31. section")
else:
    for needle in ("--shard", "--join", "regress-durations.tsv", "RG SKIPPED", "BDD_REGRESS_LINES", "regress-join", "regress (1)"):
        if needle not in u.group(0): bad.append(f"USAGE.md B31 does not name {needle!r}")
readme = open(f"{root}/README.md", encoding="utf-8").read()
if f"Current release: **{v}**" not in readme: bad.append("README.md does not name the current release")
if "t121 in 3.5.17" not in readme: bad.append("README.md release list lacks t121 in 3.5.17")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; out="$(cat "$TMP/o5")"
[[ -n "$out" ]] && echo "$out"
ac "AC9 release 3.5.17: VERSION, the three manifests, CHANGELOG, README and USAGE.md B31 agree" $(( rc == 0 ))

echo
if [[ "$FAILS" -eq 0 ]]; then echo "T121 AC all PASS"; else echo "T121 AC FAILED ($FAILS)"; fi
exit $(( FAILS > 0 ))
