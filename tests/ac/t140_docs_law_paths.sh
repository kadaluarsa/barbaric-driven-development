#!/usr/bin/env bash
# t140 frozen oracle — a law's `path:` names every file it guards, documents included.
#   AC1  selector: a law whose path: lists `<script>, docs/x.md, docs/w.md` is affected by a diff that changes only
#        docs/x.md (the middle entry, C4)
#   AC2  tests/pr_laws.sh runs that law on that diff and fails when it is RED (not `PR LAWS none`)
#   AC3  a docs change that no law names still selects nothing (`PR LAWS none`, exit 0); one entry works as before
#   AC4  each entry may carry `:symbol`; ./ and / are dropped; blank entries are skipped (laws.py --path-entries)
#   AC5  tests/laws_report.sh names a missing second entry (MISSING-PATH), not the first
#   AC6  tests/dsharp_strength.sh warns for a missing second entry and for a missing symbol in it
#   AC7  the verdict cache key of that law changes when docs/x.md changes (a cached GREEN cannot go stale)
#   AC8  USAGE.md §B40 (with a path: line that names a document second); release 3.5.33
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }

# ---------- the fixture: this repository's working tree (mutants reach it), hop NONE, one fixture law ----------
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
sed -i.bak 's/^CURRENT_HOP: .*/CURRENT_HOP: NONE/' "$P/docs/cascade/hop-state.md" && rm -f "$P/docs/cascade/hop-state.md.bak"
mkdir -p "$P/docs" "$P/tests/inv"
printf 'good\n' > "$P/docs/x.md"; printf 'notes\n' > "$P/docs/y.md"; printf 'more\n' > "$P/docs/w.md"
cat > "$P/tests/inv/t140_fx.sh" <<'SH'
#!/usr/bin/env bash
# fixture law: docs/x.md MUST NOT say BAD. T140_BREAK=1 is its red twin.
[[ "${T140_BREAK:-}" == 1 ]] && exit 1
! grep -q BAD "$(cd "$(dirname "$0")/../.." && pwd)/docs/x.md"
SH
law() {  # law <path value> — the fixture shard
  cat > "$P/docs/cascade/laws/t140fx.md" <<MD
# Law shard — t140 fixture

<EDIT>
### D97 — docs/x.md MUST NOT say BAD
check:  bash tests/inv/t140_fx.sh
break:  T140_BREAK=1 bash tests/inv/t140_fx.sh
reason: REMOVED_GUARD — the check is skipped
path:   $1
tier:   all
</EDIT>
MD
}
law "tests/inv/t140_fx.sh, docs/x.md, docs/w.md"   # C4: the document D97 reads is the middle entry
( cd "$P" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm base ) || echo "      could not make the fixture"
BASE="$(git -C "$P" rev-parse HEAD)"
reset() { ( cd "$P" && git checkout -q -- . && git clean -qfd docs ); }
sel() { python3 -B "$P/tests/lib/affected.py" "$P" "$P/docs/cascade/envelope.md" --base "$BASE" --tsv 2>/dev/null; }
affected() { sel | awk -F'\t' -v id="$1" '$1 == "L" && $2 == id {print ($3 == "affected" ? "yes" : "no")}'; }   # L<TAB>id<TAB>affected|…

# ---------- AC1 ----------
ok=1
printf 'still good\n' > "$P/docs/x.md"
s="$(sel)"
[[ "$(affected D97)" == "yes" ]] || { ok=0; echo "      D97 is not affected by a change to docs/x.md, which its path: names: $(printf '%s' "$s" | head -3)"; }
[[ "$(affected D1)" == "no" ]] || { ok=0; echo "      D1 is affected by a change to docs/x.md, which it does not name"; }
reset
t AC1 "$ok" "selector: a law whose path: lists three entries is affected by a diff that changes only the middle one (docs/x.md)"

# ---------- AC2 ----------
ok=1
printf 'BAD\n' > "$P/docs/x.md"
( cd "$P" && bash tests/pr_laws.sh --base "$BASE" ) >"$TMP/pr.out" 2>&1; rc=$?
grep -q '^PR LAWS none' "$TMP/pr.out" && { ok=0; echo "      pr_laws.sh selected no law for a RED change to docs/x.md"; }
grep -qE '^PR LAWS 1 of [0-9]+' "$TMP/pr.out" && grep -q 'D97' "$TMP/pr.out" || { ok=0; echo "      pr_laws.sh did not run D97 alone: $(head -3 "$TMP/pr.out")"; }
[[ $rc -ne 0 ]] || { ok=0; echo "      pr_laws.sh exits 0 while D97 is RED"; }
reset
t AC2 "$ok" "tests/pr_laws.sh runs the law that names docs/x.md, and fails when it is RED"

# ---------- AC3 ----------
ok=1
printf 'more notes\n' > "$P/docs/y.md"
( cd "$P" && bash tests/pr_laws.sh --base "$BASE" ) >"$TMP/pr.out" 2>&1; rc=$?
grep -q '^PR LAWS none' "$TMP/pr.out" && [[ $rc -eq 0 ]] || { ok=0; echo "      a change to docs/y.md, which no law names, selected a law: $(head -2 "$TMP/pr.out")"; }
reset
printf 'good\n# x\n' >> "$P/tests/inv/t140_fx.sh"
[[ "$(affected D97)" == "yes" ]] || { ok=0; echo "      a change to the law's own script (the first entry) no longer selects it"; }
reset
law "docs/x.md"; ( cd "$P" && git add -A && git -c user.name=t -c user.email=t@t commit -qm one ) >/dev/null 2>&1; BASE="$(git -C "$P" rev-parse HEAD)"
printf 'still good\n' > "$P/docs/x.md"
[[ "$(affected D97)" == "yes" ]] || { ok=0; echo "      a law with one path: entry (a document) is not affected by a change to it"; }
reset
t AC3 "$ok" "a docs change no law names selects nothing (PR LAWS none, exit 0); the first entry and a one-entry path: work"

# ---------- AC4 ----------
ok=1
got="$(python3 -B "$P/tests/lib/laws.py" --path-entries " ./tests/inv/t140_fx.sh , /docs/x.md:Intro ,, docs/z.md :Sec " 2>"$TMP/pe.err")"; rc=$?
[[ $rc -eq 0 && ! -s "$TMP/pe.err" ]] || { ok=0; echo "      --path-entries exits $rc or writes to stderr: $(head -1 "$TMP/pe.err")"; }
want="$(printf 'tests/inv/t140_fx.sh\t\ndocs/x.md\tIntro\ndocs/z.md\tSec')"
o="$(python3 -B "$P/tests/lib/laws.py" --path-entries 2>&1)"; rc=$?
[[ $rc -eq 0 && -z "$o" ]] || { ok=0; echo "      --path-entries with no value: exit $rc, output: $o"; }
o="$(python3 -B "$P/tests/lib/laws.py" --path-entries --count 2>&1)"   # the value is only split, never read as a mode
[[ "$o" == "$(printf -- '--count\t')" ]] || { ok=0; echo "      --path-entries --count prints more than one entry: $(tr '\n' '|' <<<"$o")"; }
[[ "$got" == "$want" ]] || { ok=0; echo "      --path-entries gave: $(printf '%s' "$got" | tr '\t\n' '|;')"; }
law "tests/inv/t140_fx.sh:main, docs/x.md:Intro"; ( cd "$P" && git add -A && git -c user.name=t -c user.email=t@t commit -qm sym ) >/dev/null 2>&1; BASE="$(git -C "$P" rev-parse HEAD)"
printf 'still good\n' > "$P/docs/x.md"
[[ "$(affected D97)" == "yes" ]] || { ok=0; echo "      with :symbol on each entry, a change to docs/x.md does not select D97"; }
reset
t AC4 "$ok" "laws.py --path-entries: comma-separated, :symbol per entry, ./ and / dropped, blanks skipped; the selector strips each symbol"

# ---------- AC5 ----------
ok=1
law "tests/inv/t140_fx.sh, ./docs/missing.md, docs/x.md"; ( cd "$P" && git add -A && git -c user.name=t -c user.email=t@t commit -qm miss ) >/dev/null 2>&1
o="$(cd "$P" && bash tests/laws_report.sh 2>&1)"
grep -q 'MISSING-PATH  D97  path: docs/missing.md does not exist' <<<"$o" || { ok=0; echo "      laws_report.sh does not name the missing second entry: $(grep D97 <<<"$o" | head -2)"; }
grep -q 'MISSING-PATH  D97  path: tests/inv/t140_fx.sh' <<<"$o" && { ok=0; echo "      laws_report.sh calls the present first entry missing"; }
grep -q 'UNEXPLAINED   D97' <<<"$o" && { ok=0; echo "      laws_report.sh calls D97 unexplained"; }
o="$(cd "$P" && bash tests/laws_report.sh --years 0 2>&1)"   # C6: every commit is older than 0 years
grep -q 'STALE         D97  no commit touched tests/inv/t140_fx.sh since' <<<"$o" && grep -q 'STALE         D97  no commit touched docs/x.md since' <<<"$o" \
  || { ok=0; echo "      laws_report.sh --years 0 does not report STALE per entry: $(grep 'STALE.*D97' <<<"$o" | head -2)"; }
t AC5 "$ok" "tests/laws_report.sh: MISSING-PATH for the missing entry only (./ dropped), STALE per entry"

# ---------- AC6 ----------
ok=1
law "tests/inv/t140_fx.sh, docs/missing.md"
( cd "$P" && bash tests/dsharp_strength.sh ) >"$TMP/ds.out" 2>&1
grep -q 'WARNING   D97  path: "docs/missing.md" — file not found' "$TMP/ds.out" || { ok=0; echo "      dsharp_strength.sh does not warn for the missing second entry: $(grep D97 "$TMP/ds.out" | head -2)"; }
law "tests/inv/t140_fx.sh, docs/x.md:Nowhere"
( cd "$P" && bash tests/dsharp_strength.sh ) >"$TMP/ds.out" 2>&1
grep -q 'WARNING   D97  path: "docs/x.md:Nowhere" — symbol "Nowhere" not found' "$TMP/ds.out" || { ok=0; echo "      dsharp_strength.sh does not check the second entry's symbol: $(grep D97 "$TMP/ds.out" | head -2)"; }
law "tests/inv/t140_fx.sh, docs/x.md, docs"   # C7: an entry may be a directory (USAGE §B11)
( cd "$P" && bash tests/dsharp_strength.sh ) >"$TMP/ds.out" 2>&1
grep -q 'WARNING   D97  path:' "$TMP/ds.out" && { ok=0; echo "      dsharp_strength.sh warns for present entries (a directory among them): $(grep 'D97  path' "$TMP/ds.out" | head -1)"; }
t AC6 "$ok" "tests/dsharp_strength.sh checks every path: entry of a GREEN law (file and symbol); present entries, a directory among them, give no warning"

# ---------- AC7 ----------
ok=1
row="$(printf 'L\t0\tD97\tbash tests/inv/t140_fx.sh\tT140_BREAK=1 bash tests/inv/t140_fx.sh\ttests/inv/t140_fx.sh, docs/x.md, docs/w.md')"
key() { printf '%s\n' "$row" | ( cd "$P" && python3 -B tests/lib/verdict_cache.py keys "$P" "$P/docs/cascade/envelope.md" "$TMP/vc" ) | awk -F'\t' '$1 == "K" {print $3}'; }
k1="$(key)"; printf 'still good\n' > "$P/docs/x.md"; k2="$(key)"
[[ -n "$k1" && -n "$k2" ]] || { ok=0; echo "      the verdict cache gave D97 no key"; }
[[ "$k1" != "$k2" ]] || { ok=0; echo "      the verdict cache key of D97 did not change when docs/x.md changed"; }
reset
t AC7 "$ok" "the verdict cache key of a law changes when a document its path: names changes"

# ---------- AC8 ----------
ok=1
sec() { awk -v h="$1" 'index($0, "### " h ".") == 1 {on=1; print; next} on && /^### B[0-9]+\./ {exit} on {print}' "$ROOT/USAGE.md"; }
b="$(sec B40)"
[[ "$b" == *'### B40. A law names its documents (t140)'* && "$b" == *'path:'* && "$b" == *'PR LAWS none'* \
   && "$b" == *'comma'* ]] || { ok=0; echo "      USAGE.md §B40 is missing or incomplete"; }
grep -qE '^ +path: +[^ ,]+, +docs/' <<<"$b" || { ok=0; echo "      §B40 shows no path: line with a second, document entry"; }
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,33] else 1)' "$ver" 2>/dev/null \
  || { ok=0; echo "      VERSION $ver"; }
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qE "\"version\": *\"$ver\"" "$ROOT/$m" || { ok=0; echo "      $m"; }
done
grep -qF "Current release: **$ver**" "$ROOT/README.md" || { ok=0; echo "      README release line"; }
grep -qE '^## \[?3\.5\.33' "$ROOT/CHANGELOG.md" || { ok=0; echo "      CHANGELOG has no 3.5.33 entry"; }
grep -q 't140' "$ROOT/README.md" || { ok=0; echo "      README does not list t140"; }
t AC8 "$ok" "USAGE.md §B40 with a two-entry path: example; release 3.5.33 in VERSION, manifests, README, CHANGELOG"

[[ $fail -eq 0 ]] && echo "T140 AC all PASS" || echo "T140 AC FAILED"
exit $fail
