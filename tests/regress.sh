#!/usr/bin/env bash
# The regression suite (t78): every column-0 `REGRESS: <command>` line in docs/cascade/regress.md, run alone.
# An accepted slice's tests land here (bash tests/goal.sh reset / carry-out) and keep running before every merge,
# without re-running in every later hop's loop. REGRESS k/n is machine output; exit 0 iff k = n.
#
# usage: tests/regress.sh [--root DIR] [--gate] [--ci] [--shard I/N | --join DIR]
#   --gate  the committed suite, plus every line the merge base had that HEAD dropped, minus lines the human retired
#           (REGRESS_RETIRED in the envelope). A working copy that differs from HEAD or a shallow clone is refused.
#           The merge gate (tests/barbar.sh) runs this.
#   --ci    --gate, but a line ending in the shell comment `# gate-only` is skipped and counted as skipped — never
#           as passed; the merge gate still runs it. CI (control-line.yml) runs this.
#   --shard I/N  (t121) only shard I of N, split longest-first by docs/cascade/regress-durations.tsv (60 s for a line
#           it does not list); writes the receipt .cascade/regress/shard-I-of-N.tsv (HEAD, then PASS|FAIL|SKIP<TAB>line).
#   --join DIR   (t121) runs nothing: exit 0 only when DIR's receipts hold every suite line exactly once, all from one
#           N and this commit, none FAIL, a SKIP only on a `# gate-only` line under --ci. Prints REGRESS JOIN k/n.
# Every line it runs sees BDD_REGRESS_LINES: the lines this run executes in all its shards, one per line (t121).
# t132: inside tests/loop.sh (work mode, no --shard, BDD_LOOP_ROOT is this root) a line the loop ran alone and passed
#           earlier in the same pass (BDD_LOOP_PASSED) is not run again: `SKIP  in goal  <line>`. --gate/--ci never skip.
set -uo pipefail
export BDD_LOG_SRC=test   # t103: a regression line's decisions are test events
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
MODE=work; CI=0; SI=""; SN=""; JOIN=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT="$(cd "$2" && pwd)"; shift 2 ;;
    --gate) MODE=gate; shift ;;
    --ci)   MODE=gate; CI=1; shift ;;
    --shard)
      if [[ "${2:-}" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] && (( BASH_REMATCH[1] <= BASH_REMATCH[2] )); then
        SI="${BASH_REMATCH[1]}"; SN="${BASH_REMATCH[2]}"; shift 2
      else
        echo "tests/regress.sh: --shard wants I/N with 1 <= I <= N, not '${2:-}'" >&2; exit 64
      fi ;;
    --join) [[ -n "${2:-}" ]] || { echo "tests/regress.sh: --join wants a directory" >&2; exit 64; }; JOIN="$2"; shift 2 ;;
    -h|--help) sed -n '2,18p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "usage: tests/regress.sh [--root DIR] [--gate] [--ci] [--shard I/N | --join DIR]" >&2; exit 64 ;;
  esac
done

if [[ -n "$JOIN" ]]; then
  [[ -z "$SN" ]] || { echo "tests/regress.sh: --shard and --join do not go together" >&2; exit 64; }
  python3 -B "$HERE/lib/regress_lines.py" join "$ROOT" "$MODE" "$CI" "$JOIN"
  exit $?
fi

lines=(); why=""
while IFS=$'\t' read -r kind rest; do
  case "${kind:-}" in
    L) lines+=("$rest") ;;
    REFUSE) why="$rest" ;;
  esac
done < <(python3 -B "$HERE/lib/regress_lines.py" suite "$ROOT" "$MODE" 2>/dev/null || echo "REFUSE	tests/lib/regress_lines.py failed")
if [[ -n "$why" ]]; then
  echo "REGRESS REFUSED: $why"
  exit 3
fi

LOGDIR="$ROOT/.cascade/regress"
rm -rf "$LOGDIR" 2>/dev/null || true
mkdir -p "$LOGDIR" 2>/dev/null || LOGDIR=""
detail() {  # the same 25-line detail as loop.sh
  [[ -n "$LOGDIR" && -s "$1" ]] || return 0
  { grep -E ' > .* FAILED$' "$1" | head -10; tail -n 14 "$1"; } | cut -c1-200 | sed 's/^/      | /'
  echo "      log: ${1#"$ROOT"/}"
}

# t121: the lines this run executes, in suite order, for each line to see; a shard's own lines; its receipt.
BDD_REGRESS_LINES=""
for l in "${lines[@]:-}"; do
  [[ -z "$l" ]] && continue
  [[ "$CI" -eq 1 && "$l" =~ [[:space:]]#[[:space:]]*gate-only[[:space:]]*$ ]] && continue
  BDD_REGRESS_LINES+="$l"$'\n'
done
export BDD_REGRESS_LINES="${BDD_REGRESS_LINES%$'\n'}"
owner=(); receipt=""
if [[ -n "$SN" ]]; then
  while IFS= read -r o; do owner+=("$o"); done < <(printf '%s\n' "${lines[@]:-}" | python3 -B "$HERE/lib/regress_lines.py" split "$ROOT" "$SN")
  receipt="$LOGDIR/shard-$SI-of-$SN.tsv"
  if [[ -z "$LOGDIR" ]] || ! printf 'HEAD\t%s\n' "$(python3 -B "$HERE/lib/regress_lines.py" head "$ROOT")" > "$receipt"; then
    echo "REGRESS REFUSED: cannot write the receipt .cascade/regress/shard-$SI-of-$SN.tsv"; exit 3
  fi
fi
mark() { [[ -z "$receipt" ]] || printf '%s\t%s\n' "$1" "$2" >> "$receipt"; }

# t79: a recognised test runner that exits 0 having executed no test is a FAIL (tests/lib/test_count.py).
test_re='^(\./gradlew|gradlew|gradle|xcodebuild)[[:space:]]'
has_test_lines=0; uninsp=0
for l in "${lines[@]:-}"; do [[ "$l" =~ $test_re ]] && has_test_lines=1; done
# t132: the goal lines this loop pass already proved on this tree, spaces collapsed like regress_lines.norm.
done_here=""
if [[ "$MODE" == work && -z "$SN" && -n "${BDD_LOOP_ROOT:-}" && "$(cd "$BDD_LOOP_ROOT" 2>/dev/null && pwd -P)" == "$(cd "$ROOT" && pwd -P)" ]]; then
  while IFS= read -r x; do
    [[ -n "$x" ]] && done_here+="$(printf '%s' "$x" | tr -s ' \t' '  ' | sed 's/^ //; s/ $//')"$'\n'
  done <<<"${BDD_LOOP_PASSED:-}"
fi
# t151: best-effort per-line runtime telemetry (never a gate, zero stdout/stderr, fail-open).
_reg_py="$HERE/lib/telemetry.py"
_reg_ms() { local v=""; [[ -f "$_reg_py" ]] && v="$(python3 -B "$_reg_py" now 2>/dev/null || true)"; echo "${v:-0}"; }
_reg_diff() { echo $(( ${2:-0} > ${1:-0} ? ${2:-0} - ${1:-0} : 0 )); }
_reg_tel() { [[ -f "$_reg_py" ]] && python3 -B "$_reg_py" "$@" >/dev/null 2>&1 || true; }
_reg_t0="$(_reg_ms)"
_reg_run="reg-$(date +%s)-$$-$RANDOM"
_reg_head="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo -)"
_reg_fp="$(bash -c '. "$1/lib/cascade.sh" 2>/dev/null && cascade_worktree_sha "$2"' _ "$HERE" "$ROOT" 2>/dev/null || echo -)"; [[ -n "$_reg_fp" ]] || _reg_fp="-"
_reg_slice="$(bash -c 'cd "$2" && . "$1/lib/cascade.sh" 2>/dev/null && cascade_slice' _ "$HERE" "$ROOT" 2>/dev/null || echo -)"; [[ -n "$_reg_slice" ]] || _reg_slice="-"
_reg_parent="${BDD_TELEMETRY_PARENT:--}"
_reg_tel start "$ROOT" "$_reg_run" regress "$_reg_head" "$_reg_fp" "$_reg_slice" "$_reg_parent"

# t153: selective exclusion ONLY in work mode (never --gate, --ci, --shard, --join) when re-verified from committed HEAD.
_sel_exc_reg=""
if [[ "$MODE" == work && -z "$SN" && "${BDD_SELECTIVE_EDGE:-0}" == "1" && -f "$HERE/lib/selective.py" ]]; then
  _sel_exc_reg="$(python3 -B "$HERE/lib/selective.py" selected-regress --root "$ROOT" 2>/dev/null || true)"
fi

k=0; n=0; skipped=0; ingoal=0; sel_excl=0; i=-1; p=-1
for l in "${lines[@]:-}"; do
  p=$((p + 1))
  [[ -z "$l" ]] && continue
  i=$((i + 1))
  [[ -n "$SN" && "${owner[$p]:-}" != "$SI" ]] && continue
  if [[ "$CI" -eq 1 && "$l" =~ [[:space:]]#[[:space:]]*gate-only[[:space:]]*$ ]]; then
    mark SKIP "$l"
    _reg_tel record "$ROOT" "$_reg_run" regress "$_reg_head" "$_reg_fp" "$_reg_slice" "$l" skip 0 regress "$_reg_parent"
    echo "SKIP  gate-only  $l"; skipped=$((skipped + 1)); continue
  fi
  if [[ -n "$done_here" ]] && grep -qxF -- "$l" <<<"$done_here"; then
    _reg_tel record "$ROOT" "$_reg_run" regress "$_reg_head" "$_reg_fp" "$_reg_slice" "$l" pass 0 in-goal "$_reg_parent"
    echo "SKIP  in goal  $l"; ingoal=$((ingoal + 1)); continue
  fi
  if [[ -n "$_sel_exc_reg" ]] && grep -qxF -- "$l" <<<"$_sel_exc_reg"; then
    echo "NOT_RUN  excluded  $l"; sel_excl=$((sel_excl + 1)); continue
  fi
  n=$((n + 1))
  log=/dev/null; [[ -n "$LOGDIR" ]] && log="$LOGDIR/$i.log"
  _rt0="$(_reg_ms)"
  _rres="fail"
  t0="$(python3 -c 'import time; print(time.time())')"
  if ( cd "$ROOT" && eval "$l" ) >"$log" 2>&1; then
    zt="uninspected"
    [[ "$l" =~ $test_re ]] && zt="$(python3 -B "$HERE/lib/test_count.py" "$ROOT" "$t0" "$log" "$l" 2>/dev/null || echo 'uninspected the reader failed')"
    case "$zt" in
      none*) mark FAIL "$l"; echo "FAIL  $l"; echo "      | ran no tests (${zt#none })"; detail "$log" ;;
      *) [[ "$zt" == uninspected* ]] && uninsp=$((uninsp + 1)); k=$((k + 1)); _rres="pass"; mark PASS "$l"; echo "PASS  $l" ;;
    esac
  else
    mark FAIL "$l"; echo "FAIL  $l"; detail "$log"
  fi
  _reg_tel record "$ROOT" "$_reg_run" regress "$_reg_head" "$_reg_fp" "$_reg_slice" "$l" "$_rres" "$(_reg_diff "$_rt0" "$(_reg_ms)")" regress "$_reg_parent"
done

_reg_fin="fail"; [[ "$k" -eq "$n" ]] && _reg_fin="pass"
_reg_tel finish "$ROOT" "$_reg_run" regress "$_reg_head" "$_reg_fp" "$_reg_slice" "$_reg_fin" "$(_reg_diff "$_reg_t0" "$(_reg_ms)")" "$_reg_parent"
note=""; [[ "$has_test_lines" -eq 1 && "$uninsp" -gt 0 ]] && note=" ($uninsp not inspected)"
[[ "$ingoal" -gt 0 ]] && note=" ($ingoal in goal, passed earlier in this loop)$note"
[[ "$sel_excl" -gt 0 ]] && note=" ($sel_excl excluded by selective acceptance)$note"
if [[ "$skipped" -gt 0 ]]; then echo "REGRESS $k/$n ($skipped gate-only, not run here)$note"; else echo "REGRESS $k/$n$note"; fi
[[ "$k" -eq "$n" ]]
