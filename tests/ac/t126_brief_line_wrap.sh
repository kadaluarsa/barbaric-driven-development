#!/usr/bin/env bash
# Frozen acceptance oracle for t126-brief-line-wrap: no line of docs/cascade/05b-briefs.md is longer than 1800
# characters, lint proves it, the live long briefs are wrapped with no change to their words, every brief reader gives
# the same result for a wrapped brief, and a send-back note goes on its own continuation line. Written at GENERATE;
# EXECUTE builds against it and does not edit it.
#   AC1  tests/briefs.sh lines (tests/lib/briefs.py <root> lines): each line of docs/cascade/05b-briefs.md longer than
#        1800 characters gives one line with <path>:<line>, the brief's slug and the length, and exit 1; a line of 1800
#        or less, the same text wrapped, or no file: no output and exit 0; characters are counted, not bytes; no
#        command, an unknown command or `lines` with an extra argument: a usage that names `lines`, exit 64
#   AC2  tests/lint.sh runs it, also in fast mode (CASCADE_FAST=1, as pre-push): a copy of this tree is clean; with an
#        1801-character brief line it is red and names the slug and the length; with the same brief wrapped it is clean
#   AC3  this tree: every line of docs/cascade/05b-briefs.md is 1800 characters or less, `tests/briefs.sh lines` exits
#        0; the step that wrapped t123 and t124 (a commit after c31ccc1, or the working tree) kept the words of every
#        brief and made lines of at most 120 characters (git history; skipped when c31ccc1 is not in the clone)
#   AC4  a wrapped brief and the same brief on one line give the same result: briefs.sh find, briefs.sh archive, the
#        recall index line (recall.py), the [bug-fix] tag (oracle.py) and the [diverge 4] tag (diverge.py)
#   AC5  the docs: the pipeline's send-back step and GENERATE output shape (new lines; no line of that doc changes, as
#        t102 AC4 needs) and both barbar.md copies say a send-back note goes on its own indented continuation line;
#        the `/barbar auto <brief>` step and USAGE.md say a new brief is a head line and continuation lines, no line
#        over 1800 characters; USAGE.md documents `bash tests/briefs.sh lines`; the two barbar.md copies are identical
#   AC6  release 3.5.20
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_FAST CASCADE_ENFORCEMENT_NESTED
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t126-XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
export GIT_AUTHOR_NAME=t126 GIT_AUTHOR_EMAIL=t126@example.invalid GIT_COMMITTER_NAME=t126 GIT_COMMITTER_EMAIL=t126@example.invalid
FAILS=0
ac() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1"; else FAILS=$((FAILS + 1)); echo "FAIL  $1"; fi; }
B="$ROOT/tests/lib/briefs.py"
LIVE=docs/cascade/05b-briefs.md

# mk <slug> <characters> [tag] [word]: one brief line of exactly that many characters (a word list, no trailing space)
mk() {
  python3 -B - "$@" <<'PY'
import sys
slug, n = sys.argv[1], int(sys.argv[2])
tag = sys.argv[3] if len(sys.argv) > 3 else "[feature]"
word = sys.argv[4] if len(sys.argv) > 4 else "lorem"
s = f"- {slug}: {tag} requested 2026-12-15."
i = 0
while len(s) < n + 20:
    s += f" {word}{i}"
    i += 1
s = s[:n]
if s.endswith(" "):
    s = s[:-1] + "z"
sys.stdout.write(s)
PY
}
# wrap: stdin brief line(s) -> the same words as a brief with indented continuation lines of at most 118 characters
wrap() {
  python3 -B -c '
import sys, textwrap
words = sys.stdin.read().split()
print("\n".join(textwrap.wrap(" ".join(words), width=118, subsequent_indent="  ", break_long_words=False, break_on_hyphens=False)))'
}
mkroot() { mkdir -p "$1/docs/cascade"; }
lines() { OUT="$(python3 -B "$B" "$1" lines 2>&1)"; RC=$?; }

# ---------- AC1: tests/briefs.sh lines ----------
ok=1
L1801="$(mk fx-long 1801)"; L1800="$(mk fx-edge 1800)"
[[ "${#L1801}" -eq 1801 && "${#L1800}" -eq 1800 ]] || { ok=0; echo "      the oracle's own fixture lines are not 1801 and 1800 characters"; }
# (a) one long brief at line 5
F="$TMP/a1"; mkroot "$F"
printf '# Briefs\n\nIntro.\n\n%s\n\n- fx-ok: [feature] short.\n' "$L1801" > "$F/$LIVE"
lines "$F"
[[ "$RC" -eq 1 && "$(grep -c . <<<"$OUT")" -eq 1 ]] || { ok=0; echo "      an 1801-character brief: rc $RC, output [$OUT]; want exit 1 and one line"; }
grep -qF "$LIVE:5:" <<<"$OUT" && grep -qF "fx-long" <<<"$OUT" && grep -qw "1801" <<<"$OUT" \
  || { ok=0; echo "      the line does not name $LIVE:5:, the slug fx-long and the length 1801: [$OUT]"; }
# (b) 1800 characters
printf '# Briefs\n\n%s\n' "$L1800" > "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      an 1800-character line: rc $RC, output [$OUT]; want exit 0 and no output"; }
# (c) the 1801 text wrapped
{ printf '# Briefs\n\n'; wrap <<<"$L1801"; } > "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 0 && -z "$OUT" && "$(grep -c '^  ' "$F/$LIVE")" -ge 15 ]] || { ok=0; echo "      the 1801 text wrapped: rc $RC, output [$OUT]; want exit 0 and no output"; }
# (d) characters, not bytes
M1800="$(mk fx-utf 1800 '[feature]' 'été')"; M1801="$(mk fx-utf 1801 '[feature]' 'été')"
printf '%s\n' "$M1800" > "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      1800 characters of 2-byte text: rc $RC [$OUT]; want exit 0 (characters, not bytes)"; }
printf '%s\n' "$M1801" > "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 1 ]] && grep -qw 1801 <<<"$OUT" || { ok=0; echo "      1801 characters of 2-byte text: rc $RC [$OUT]; want exit 1 and the length 1801"; }
# (e) a long continuation line belongs to its brief
C1801="  $(mk x 1801 | cut -c3-)"
[[ "${#C1801}" -eq 1801 ]] || { ok=0; echo "      the oracle's own continuation line is ${#C1801} characters, not 1801"; }
printf -- '- fx-short: [feature] head.\n- fx-cont: [feature] head.\n%s\n' "$C1801" > "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 1 ]] && grep -qF "$LIVE:3:" <<<"$OUT" && grep -qF "fx-cont" <<<"$OUT" && ! grep -qF "fx-short" <<<"$OUT" \
  || { ok=0; echo "      an 1801-character continuation line: rc $RC [$OUT]; want exit 1, $LIVE:3: and the slug fx-cont"; }
# (f) two long briefs, two lines; (g) a long line outside any brief
printf '%s\n%s\n%s\n' "$(mk fx-one 1900)" "$(mk fx-two 2500)" "$(printf 'p%.0s' $(seq 1 1801))" > "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 1 && "$(grep -c . <<<"$OUT")" -eq 3 ]] && grep -q "fx-one.*1900\|1900.*fx-one" <<<"$OUT" \
  && grep -q "fx-two.*2500\|2500.*fx-two" <<<"$OUT" && grep -qF "$LIVE:3:" <<<"$OUT" \
  || { ok=0; echo "      two long briefs and a long non-brief line: rc $RC, output [$OUT]; want exit 1 and three lines"; }
l3="$(grep -F "$LIVE:3:" <<<"$OUT")"
grep -qF "(not a brief)" <<<"$l3" && ! grep -qE "fx-one|fx-two" <<<"$l3" \
  || { ok=0; echo "      a long line at column 0 that is not a brief head: [$l3]; want '(not a brief)' and no brief's slug"; }
# (h) no file
rm -f "$F/$LIVE"; lines "$F"
[[ "$RC" -eq 0 && -z "$OUT" ]] || { ok=0; echo "      no briefs file: rc $RC [$OUT]; want exit 0 and no output"; }
# (j) usage (send-back 2026-12-16): no command, an unknown command, and `lines` with an extra argument print a usage
#     that names `lines` and exit 64; none of them runs the check
for args in "" "bogus" "lines extra"; do
  o="$(python3 -B "$B" "$F" $args 2>&1)"; r=$?
  [[ "$r" -eq 64 ]] && grep -q 'usage:.*lines' <<<"$o" && ! grep -q 'BRIEF' <<<"$o" \
    || { ok=0; echo "      briefs.py <root> ${args:-(no command)}: rc $r [$o]; want exit 64 and a usage that names lines"; }
done
# (i) the shell entry point
o="$(bash "$ROOT/tests/briefs.sh" lines 2>&1)"; r=$?
[[ "$r" -eq 0 || "$r" -eq 1 ]] && ! grep -qi usage <<<"$o" || { ok=0; echo "      'bash tests/briefs.sh lines' is not a command: rc $r [$o]"; }
ac "AC1 tests/briefs.sh lines names each line of 05b-briefs.md longer than 1800 characters (path:line, slug, length) and exits 1; 1800 or less, wrapped, or no file: silent, exit 0; characters, not bytes; a wrong command line prints usage, exit 64" "$ok"

# ---------- AC2: tests/lint.sh runs the check ----------
ok=1
python3 -B - "$ROOT" "$TMP/copy" <<'PY'
import os, shutil, subprocess, sys
root, dst = sys.argv[1], sys.argv[2]
out = subprocess.run(["git", "-C", root, "ls-files", "-co", "--exclude-standard", "-z"], capture_output=True).stdout
for raw in out.split(b"\0"):
    rel = raw.decode("utf-8", "surrogateescape")
    src = os.path.join(root, rel)
    if not rel or not (os.path.isfile(src) or os.path.islink(src)):
        continue
    d = os.path.join(dst, rel)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    shutil.copy2(src, d, follow_symlinks=False)
PY
cp "$TMP/copy/$LIVE" "$TMP/live.orig"
o="$(bash "$TMP/copy/tests/lint.sh" 2>&1)"; r=$?
[[ "$r" -eq 0 ]] && grep -q 'LINT clean' <<<"$o" || { ok=0; echo "      lint on a copy of this tree: rc $r: $(grep -vE '^ *(PASS|[A-Z]+ +clean)' <<<"$o" | tail -3 | tr '\n' ' ')"; }
{ cat "$TMP/live.orig"; printf '\n%s\n' "$(mk fx-lint 1801)"; } > "$TMP/copy/$LIVE"
o="$(bash "$TMP/copy/tests/lint.sh" 2>&1)"; r=$?
[[ "$r" -ne 0 ]] && grep -q 'LINT red' <<<"$o" && grep -q 'fx-lint' <<<"$o" && grep -qw '1801' <<<"$o" \
  || { ok=0; echo "      lint with an 1801-character brief line: rc $r; want red, naming fx-lint and 1801"; }
o="$(CASCADE_FAST=1 bash "$TMP/copy/tests/lint.sh" 2>&1)"; r=$?
[[ "$r" -ne 0 ]] && grep -q 'LINT red' <<<"$o" && grep -q 'fx-lint' <<<"$o" \
  || { ok=0; echo "      lint in fast mode (CASCADE_FAST=1, as pre-push runs it) with an 1801-character brief line: rc $r; want red, naming fx-lint"; }
{ cat "$TMP/live.orig"; printf '\n'; mk fx-lint 1801 | wrap; } > "$TMP/copy/$LIVE"
o="$(bash "$TMP/copy/tests/lint.sh" 2>&1)"; r=$?
[[ "$r" -eq 0 ]] && grep -q 'LINT clean' <<<"$o" || { ok=0; echo "      lint with the same brief wrapped: rc $r; want clean"; }
ac "AC2 tests/lint.sh, also in fast mode, is red on an 1801-character brief line (naming the slug and the length) and clean on the same brief wrapped and on this tree" "$ok"

# ---------- AC3: the live briefs are wrapped, with the same words ----------
python3 -B - "$ROOT" > "$TMP/o3" 2>&1 <<'PY'
import os, re, subprocess, sys
root = sys.argv[1]; bad = []
LIVE, ARCH = "docs/cascade/05b-briefs.md", "docs/cascade/05b-briefs-archive.md"
SLUGS = ("t123-oracle-kill-map", "t124-survivor-lessons")
BASE = "c31ccc1"   # t126 GENERATE: both briefs are still one line here
for n, l in enumerate(open(os.path.join(root, LIVE), encoding="utf-8").read().splitlines(), 1):
    if len(l) > 1800:
        bad.append(f"{LIVE}:{n} is {len(l)} characters")

def git(*a):
    r = subprocess.run(["git", "-C", root, *a], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None

def text(rev, rel):
    if rev is None:
        try:
            return open(os.path.join(root, rel), encoding="utf-8").read()
        except OSError:
            return ""
    return git("show", f"{rev}:{rel}") or ""

def state(rev):   # slug -> the brief's lines; the live file wins over the archive
    out = {}
    for rel in (ARCH, LIVE):
        lines = text(rev, rel).splitlines(); i = 0
        while i < len(lines):
            m = re.match(r"- ([A-Za-z0-9][A-Za-z0-9._-]*):", lines[i]); i += 1
            if not m:
                continue
            body = [lines[i - 1]]
            while i < len(lines) and lines[i].strip() and lines[i][0].isspace():
                body.append(lines[i]); i += 1
            out[m.group(1)] = body
    return out

def words(b):
    return " ".join(b).split()

# The wrap: the step (a commit after BASE, or the working tree after HEAD) where a slug goes from one line to more.
# That step keeps the words of every brief, and the wrapped brief's lines are at most 120 characters. A later edit
# of a brief (a send-back note, a human's rewrite) is not this slice's and is not checked.
cur = state(None)
for s in SLUGS:
    if s not in cur:
        bad.append(f"no brief for {s} (live or archive)")
pairs = []
if git("rev-parse", "--verify", "-q", f"{BASE}^{{commit}}") is not None:
    revs = (git("rev-list", "--reverse", "--ancestry-path", f"{BASE}..HEAD", "--", LIVE, ARCH) or "").split()
    for c in revs:
        pairs.append((f"{c}^", c))
    pairs.append(("HEAD", None))
    seen = set()
    for old_rev, new_rev in pairs:
        old, new = state(old_rev), state(new_rev)
        hit = [s for s in SLUGS if s not in seen and len(old.get(s, [])) == 1 and len(new.get(s, [])) > 1]
        if not hit:
            continue
        where = new_rev[:7] if new_rev else "the working tree"
        for s in hit:
            seen.add(s)
            long = [l for l in new[s] if len(l) > 120]
            if long:
                bad.append(f"the wrapped {s} ({where}) has {len(long)} line(s) over 120 characters")
        for s in sorted(set(old) & set(new)):
            if words(old[s]) != words(new[s]):
                bad.append(f"the wrap ({where}) changed the words of the {s} brief")
    for s in SLUGS:
        if s not in seen and s in cur:
            bad.append(f"no commit after {BASE}, and not the working tree, wraps the {s} brief")
else:
    print(f"      note: commit {BASE} is not in this clone; the words of the wrap are not checked")
for b in bad:
    print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; ok=$(( rc == 0 )); cat "$TMP/o3"
o="$(bash "$ROOT/tests/briefs.sh" lines 2>&1)" || { ok=0; echo "      'bash tests/briefs.sh lines' is not clean on this tree: $o"; }
ac "AC3 every line of docs/cascade/05b-briefs.md is 1800 characters or less; the step that wrapped t123 and t124 kept every brief's words and made lines of at most 120 characters" "$ok"

# ---------- AC4: a wrapped brief reads the same as the same brief on one line ----------
ok=1
BUG="$(mk fx-a 900 '[bug-fix]') Done when: the fixture passes. Out of scope: everything else."
DIV="$(mk fx-d 700 '[diverge 4]') Done when: four options are ranked."
for v in one wrapped; do
  R="$TMP/r-$v"; mkroot "$R"
  printf 'CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: none\n\n<EDIT>\nAUTOPILOT:\n</EDIT>\n' > "$R/docs/cascade/hop-state.md"
  if [[ "$v" == one ]]; then
    printf '# Briefs\n\n%s\n\n%s\n\n- fx-open: [feature] still open.\n' "$BUG" "$DIV" > "$R/$LIVE"
  else
    { printf '# Briefs\n\n'; wrap <<<"$BUG"; printf '\n'; wrap <<<"$DIV"; printf '\n- fx-open: [feature] still open.\n'; } > "$R/$LIVE"
  fi
  ( cd "$R" && git init -q && git add -A && git commit -qm briefs ) >/dev/null 2>&1
  python3 -B "$B" "$R" find fx-a > "$TMP/find-a-$v" 2>&1
  python3 -B "$B" "$R" find fx-d > "$TMP/find-d-$v" 2>&1
  n="$(grep -oE "$LIVE:[0-9]+" "$TMP/find-d-$v" | cut -d: -f2)"
  [[ -n "$n" ]] && sed -n "${n}p" "$R/$LIVE" | grep -q '^- fx-d:' \
    || { ok=0; echo "      briefs.sh find fx-d ($v) does not point at the brief: [$(cat "$TMP/find-d-$v")]"; }
  python3 -B - "$ROOT/tests/lib" "$R" > "$TMP/read-$v" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import diverge, oracle, recall
root = sys.argv[2]
print(recall.brief(root, "fx-a"))
print("bugfix", oracle.bugfix_tagged(root, "fx-a"), oracle.bugfix_tagged(root, "fx-d"))
print("diverge", diverge.tag(root, "fx-d"), diverge.tag(root, "fx-a"))
PY
  # close fx-a (its spec exists) and archive it
  printf '# spec\n' > "$R/docs/cascade/05b-fx-a.md"
  ( cd "$R" && git add -A && git commit -qm spec ) >/dev/null 2>&1
  python3 -B "$B" "$R" archive > "$TMP/arch-$v" 2>&1; echo "rc=$?" >> "$TMP/arch-$v"
done
cmp -s "$TMP/find-a-one" "$TMP/find-a-wrapped" && grep -qF "$LIVE:3" "$TMP/find-a-one" \
  || { ok=0; echo "      briefs.sh find fx-a: [$(cat "$TMP/find-a-one")] one line vs [$(cat "$TMP/find-a-wrapped")] wrapped"; }
cmp -s "$TMP/read-one" "$TMP/read-wrapped" || { ok=0; echo "      recall / tags differ: one line [$(tr '\n' '|' < "$TMP/read-one")] wrapped [$(tr '\n' '|' < "$TMP/read-wrapped")]"; }
grep -qx 'bugfix True False' "$TMP/read-one" && grep -qx 'diverge 4 None' "$TMP/read-one" && grep -q "^brief .*$LIVE:3 " "$TMP/read-one" \
  || { ok=0; echo "      the readers on the one-line brief: [$(tr '\n' '|' < "$TMP/read-one")]; want the recall line, 'bugfix True False', 'diverge 4 None'"; }
python3 -B - "$TMP/r-one" "$TMP/r-wrapped" > "$TMP/o4" 2>&1 <<'PY'
import os, sys
bad = []
def block(path, slug):
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except OSError:
        return None
    for i, l in enumerate(lines):
        if l.startswith(f"- {slug}:"):
            out = [l]
            for nxt in lines[i + 1:]:
                if not nxt.strip() or not nxt[0].isspace():
                    break
                out.append(nxt)
            return out
    return None
got = {}
for r in sys.argv[1:]:
    live, arch = (os.path.join(r, "docs", "cascade", n) for n in ("05b-briefs.md", "05b-briefs-archive.md"))
    a = block(arch, "fx-a")
    if a is None:
        bad.append(f"{os.path.basename(r)}: fx-a was not archived")
        continue
    if block(live, "fx-a") is not None:
        bad.append(f"{os.path.basename(r)}: fx-a is still in the live file")
    text = open(live, encoding="utf-8").read()
    if any(l.startswith("  ") for l in text.split("- fx-d:")[0].splitlines()):
        bad.append(f"{os.path.basename(r)}: a continuation line of fx-a stayed in the live file")
    if block(live, "fx-d") is None or block(live, "fx-open") is None:
        bad.append(f"{os.path.basename(r)}: an open brief left the live file")
    got[r] = " ".join(" ".join(a).split())
if len(got) == 2 and len(set(got.values())) != 1:
    bad.append("the archived fx-a differs between the one-line and the wrapped brief")
w = block(os.path.join(sys.argv[2], "docs", "cascade", "05b-briefs-archive.md"), "fx-a")
if w is not None and len(w) < 5:
    bad.append(f"the wrapped fx-a was archived as {len(w)} line(s), not whole")
for b in bad:
    print("      " + b)
sys.exit(1 if bad else 0)
PY
[[ $? -eq 0 ]] || { ok=0; cat "$TMP/o4"; }
grep -q '^rc=0$' "$TMP/arch-one" && grep -q '^rc=0$' "$TMP/arch-wrapped" || { ok=0; echo "      briefs.sh archive failed: [$(tr '\n' '|' < "$TMP/arch-one")] [$(tr '\n' '|' < "$TMP/arch-wrapped")]"; }
ac "AC4 a wrapped brief and the same brief on one line give the same result: briefs.sh find and archive, the recall index line, the [bug-fix] and [diverge 4] tags" "$ok"

# ---------- AC5: a send-back note goes on its own continuation line ----------
python3 -B - "$ROOT" > "$TMP/o5" 2>&1 <<'PY'
import os, re, sys
root = sys.argv[1]; bad = []
doc = open(os.path.join(root, "docs", "cascade", "product-e2e-gre-pipeline.md"), encoding="utf-8").read()
ls = doc.splitlines()
step = [i for i, l in enumerate(ls) if l.startswith("- Human says send-back")]
near = ls[step[0]:step[0] + 3] if len(step) == 1 else []
if not any(l.startswith("- ") and re.search(r"send[- ]back", l, re.I) and "continuation line" in l for l in near):
    bad.append("no bullet at the pipeline's send-back step ('- Human says send-back …' and the next 2 lines) says a "
               "send-back note goes on its own 'continuation line'")
m = re.search(r"^## Generate hop — required output shape\n(.*?)^---$", doc, re.S | re.M)
if not m or not any(re.search(r"send[- ]back", l, re.I) and "continuation line" in l for l in m.group(1).splitlines()):
    bad.append("the GENERATE output shape has no line about a send-back note on its own continuation line")
# t102 AC4: the pipeline doc only grows; the rule is added on new lines, no line is changed or removed
import subprocess
old = subprocess.run(["git", "-C", root, "show", "c31ccc1:docs/cascade/product-e2e-gre-pipeline.md"],
                     capture_output=True, text=True)
if old.returncode == 0:
    have = set(ls)
    gone = [l for l in old.stdout.splitlines() if l not in have]
    if gone:
        bad.append(f"{len(gone)} line(s) of the pipeline doc were changed or removed (t102 AC4 allows none): {gone[0][:80]}")
copies = []
for rel in (os.path.join(".claude", "commands", "barbar.md"), os.path.join("commands", "barbar.md")):
    text = open(os.path.join(root, rel), encoding="utf-8").read()
    copies.append(text)
    i = text.find("On **send back**")
    j = text.find("SENDBACK", i)
    if i < 0 or j < 0 or "continuation line" not in " ".join(text[i:j].split()):
        bad.append(f"{rel}: the send-back step does not say the reason goes on its own continuation line")
    auto = [l for l in text.splitlines() if "Any text after `auto` is a brief" in l]
    if len(auto) != 1 or "continuation line" not in auto[0] or "1800" not in auto[0]:
        bad.append(f"{rel}: the `/barbar auto <brief>` step does not say a new brief is a head line and indented "
                   "continuation lines, no line over 1800 characters")
if len(copies) == 2 and copies[0] != copies[1]:
    bad.append("the two barbar.md copies differ")
usage = open(os.path.join(root, "USAGE.md"), encoding="utf-8").read()
new = [l for l in usage.splitlines() if l.startswith("**When the human asks for a feature")]
if len(new) != 1 or "continuation line" not in new[0] or "1800" not in new[0]:
    bad.append("USAGE.md: 'When the human asks for a feature' does not say a brief is a head line and indented "
               "continuation lines, no line over 1800 characters")
if "`bash tests/briefs.sh lines`" not in usage:
    bad.append("USAGE.md does not document `bash tests/briefs.sh lines`")
for b in bad:
    print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o5"
ac "AC5 a send-back note and a new brief go on indented continuation lines: the pipeline doc (new lines only), both identical barbar.md copies and USAGE.md say so; USAGE.md documents briefs.sh lines" $(( rc == 0 ))

# ---------- AC6: release 3.5.20 ----------
python3 -B - "$ROOT" > "$TMP/o6" 2>&1 <<'PY'
import json, re, sys
root = sys.argv[1]; bad = []
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
try:
    if tuple(int(x) for x in v.split(".")) < (3, 5, 20): bad.append(f"VERSION {v} is older than 3.5.20")
except ValueError: bad.append(f"VERSION {v!r} is not a version")
if json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] != v: bad.append("claude plugin.json version")
if json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] != v: bad.append("codex plugin.json version")
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
if [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] != [v]: bad.append("marketplace.json version")
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.20 .*?(?=^## |\Z)", log, re.M | re.S)
if not m: bad.append("CHANGELOG.md has no ## 3.5.20 section")
else:
    for needle in ("tests/briefs.sh lines", "1800", "continuation line", "tests/lint.sh"):
        if needle not in m.group(0): bad.append(f"the 3.5.20 entry does not name {needle!r}")
readme = open(f"{root}/README.md", encoding="utf-8").read()
if f"Current release: **{v}**" not in readme: bad.append("README.md does not name the current release")
if "t126 in 3.5.20" not in readme: bad.append("README.md release list lacks t126 in 3.5.20")
for b in bad: print("      " + b)
sys.exit(1 if bad else 0)
PY
rc=$?; cat "$TMP/o6"
ac "AC6 release 3.5.20: VERSION, the three manifests, CHANGELOG and README agree" $(( rc == 0 ))

echo
if [[ "$FAILS" -eq 0 ]]; then echo "T126 AC all PASS"; else echo "T126 AC FAILED ($FAILS)"; fi
exit $(( FAILS > 0 ))
