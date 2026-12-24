#!/usr/bin/env bash
# The laws a pull request can break, on that pull request (t138). CI's `laws` job runs it.
#
# usage: tests/pr_laws.sh [--root DIR] --base REV
#
# Full set (every law, tests/dsharp_strength.sh): REV is not a commit or not an ancestor of HEAD; the diff from REV
# changes docs/cascade/envelope.md or a file under docs/cascade/laws/; or the selector (tests/lib/affected.py --base REV --tsv) is full.
# None: the selector names no law — prints `PR LAWS none`, runs nothing, exit 0. Some: only the named laws, scored
# by dsharp_strength.sh --part (t69) — `PR LAWS <m> of <n>`, their lines, `PR LAWS k/m`. Exit 0 only when every
# law it ran is GREEN. Reads only: the verdict cache is off. docs/cascade/05b-t138-pr-law-check.md is the contract.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_ENVELOPE
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BASE=""; HAVE_BASE=0
usage() { echo "usage: tests/pr_laws.sh [--root DIR] --base REV" >&2; exit 64; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) [[ $# -ge 2 ]] || usage; ROOT="$(cd "$2" && pwd)" || usage; shift 2 ;;
    --base) [[ $# -ge 2 && -n "$2" ]] || usage; BASE="$2"; HAVE_BASE=1; shift 2 ;;
    *) usage ;;
  esac
done
[[ "$HAVE_BASE" -eq 1 ]] || usage
export DSHARP_CACHE=off
DS="$HERE/dsharp_strength.sh"

full() {  # full <reason>: every law
  echo "PR LAWS full — $1"
  bash "$DS" --root "$ROOT"
  exit
}

if ! git -C "$ROOT" rev-parse --verify -q "$BASE^{commit}" >/dev/null; then full "base $BASE is not a commit"; fi
if ! git -C "$ROOT" merge-base --is-ancestor "$BASE" HEAD; then full "base ${BASE:0:12} is not an ancestor of HEAD"; fi
law_file="$( { git -C "$ROOT" diff --name-only "$BASE" -- docs/cascade/envelope.md docs/cascade/laws
               git -C "$ROOT" ls-files --others --exclude-standard -- docs/cascade/envelope.md docs/cascade/laws; } | head -1)"
[[ -z "$law_file" ]] || full "law file changed: $law_file"

sel="$(python3 -B "$HERE/lib/affected.py" "$ROOT" "$ROOT/docs/cascade/envelope.md" --base "$BASE" --tsv)" \
  || full "the selector failed to run (exit $?)"
mode="$(printf '%s\n' "$sel" | awk -F'\t' '$1 == "M" {print $2; exit}')"
reason="$(printf '%s\n' "$sel" | awk -F'\t' '$1 == "M" {print $4; exit}')"
[[ -n "$mode" ]] || full "the selector gave no verdict"
[[ "$mode" == narrow ]] || full "$reason"
ids="$(printf '%s\n' "$sel" | awk -F'\t' '$1 == "L" && $3 == "affected" {print $2}')"
if [[ -z "$ids" ]]; then
  echo "PR LAWS none — no law guards a file this diff changes (base ${BASE:0:12})"
  exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
python3 -B "$HERE/lib/laws.py" "$ROOT/docs/cascade/envelope.md" --declared --shards "$ROOT/docs/cascade/laws" \
  | python3 -B -c '
import sys
want = set(sys.argv[1].split())
for i, line in enumerate(l for l in sys.stdin.read().split("\n") if l.split("|")[0].strip()):
    lid = line.split("|")[0].strip()
    print(f"{i}\t{lid}\t{1 if lid in want else 0}")
' "$ids" > "$TMP/plan.tsv" || full "the laws cannot be read"
n="$(wc -l < "$TMP/plan.tsv" | tr -d ' ')"
m="$(printf '%s\n' "$ids" | wc -l | tr -d ' ')"
echo "PR LAWS $m of $n — $(printf '%s\n' "$ids" | paste -sd' ' -) (base ${BASE:0:12})"
out="$(bash "$DS" --root "$ROOT" --part "$TMP/plan.tsv" 1 --out "$TMP/part")"; rc=$?
if ! printf '%s\n' "$out" | grep -q '^DSHARP PART ' || printf '%s\n' "$out" | grep -q '^FATAL'; then
  [[ -z "$out" ]] || printf '%s\n' "$out"
  echo "PR LAWS FATAL — the law run gave no verdict"
  exit 1
fi
printf '%s\n' "$out" | grep -v '^DSHARP PART '
k="$(printf '%s\n' "$out" | grep -cE '^GREEN ')"
echo "PR LAWS $k/$m"
exit "$rc"   # the part run exits non-zero exactly when k is not m (t69); any other failure fails too
