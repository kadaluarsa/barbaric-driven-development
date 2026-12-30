#!/usr/bin/env bash
# /loop — GRE execute loop, as a script.
#
# LOOP k/n is machine output, not something an agent types. Fails closed:
#   * illegal on a GENERATE hop (I15)
#   * an in-force D# missing from /goal is FAIL, not skip (I13)
#   * exit non-zero unless k = n
#
# usage: tests/loop.sh [--goal docs/cascade/goal.md] [--list]
set -uo pipefail
# Git exports GIT_DIR/GIT_WORK_TREE to hooks. Inherited by a script that runs `git init` in a temp dir, they
# redirect it at the real repo (this once flipped a product to core.bare=true and re-pointed a worktree's HEAD).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
refused() {   # t141: a refusal names each code with its meaning and its line; any failure prints the plain text
  local m="LOOP REFUSED: $*" out
  out="$(CODES_ROOT="$ROOT" python3 -B "$ROOT/tests/lib/codes.py" --annotate <<<"$m" 2>/dev/null)" || out="$m"
  [[ -n "$out" ]] || out="$m"
  echo "$out" >&2
}
# shellcheck source=tests/lib/cascade.sh
. "$ROOT/tests/lib/cascade.sh"

GOAL="$ROOT/docs/cascade/goal.md"
LIST_ONLY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --goal) GOAL="$2"; shift 2 ;;
    --list) LIST_ONLY=1; shift ;;
    -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "usage: tests/loop.sh [--goal FILE] [--list]" >&2; exit 64 ;;
  esac
done

hop="$(cascade_hop)"
stage="$(cascade_stage)"

if [[ "$hop" == "GENERATE" ]]; then
  refused "/loop is illegal on a GENERATE hop (I15)."
  echo "  GENERATE stops at spec + plan. Get 'approved, execute stage $stage' first." >&2
  exit 3
fi
if [[ "$hop" == "NONE" ]]; then
  echo "LOOP REFUSED: no CURRENT_HOP in $(cascade_envelope)." >&2
  exit 3
fi
case "$stage" in
  01|02|03|04|11)
    refused "/loop is illegal on stage $stage (I15). Build hops are 05b / 06-09 / 10 punch."
    exit 3 ;;
esac
if [[ ! -f "$GOAL" ]]; then
  refused "no /goal file at $GOAL. Set this hop's DoD first (I9)."
  exit 3
fi

# t77: a goal is one hop's definition of done. One written for another slice proves the wrong slice: refuse it. The
# last GOAL_SLICE line at column 0 decides; absent or a <placeholder>, the goal is not refused for its slice.
goal_slice="$(tr -d '\r' < "$GOAL" | grep -E '^GOAL_SLICE:' | tail -n 1 | sed -E 's/^GOAL_SLICE:[[:space:]]*//; s/[[:space:]]+$//')"
cur_slice="$(cascade_slice)"
if [[ "$LIST_ONLY" -eq 0 && -n "$goal_slice" && -n "$cur_slice" && "$goal_slice" != "$cur_slice" \
      && "$goal_slice" != "<"*">" && "$goal_slice" != *"{{"* ]]; then
  echo "LOOP REFUSED: ${GOAL#"$ROOT"/} is for slice $goal_slice, this hop is $cur_slice" >&2
  echo "  BOTTLENECK:  a goal is one hop's definition of done" >&2
  echo "  WHAT TO DO:  bash tests/goal.sh reset, then write this hop's validators" >&2
  exit 3
fi

# t67: laws read from the envelope and every shard as one set. A duplicate id makes them unreadable, and then no
# requirement can be computed — refuse rather than read "no rows" as "no law in force" (I13).
laws_err="$(cascade_laws_error)"
if [[ -n "$laws_err" ]]; then
  echo "LOOP REFUSED: the laws cannot be read — ${laws_err#FATAL }" >&2
  echo "  BOTTLENECK:  two laws share an id across docs/cascade/envelope.md and docs/cascade/laws/*.md." >&2
  echo "  WHAT TO DO:  give one of them a new id (a human-signed D# change), then: bash tests/sign.sh && git commit" >&2
  exit 3
fi

validators=(); waivers=()
while IFS= read -r line; do [[ -n "$line" ]] && validators+=("$line"); done \
  < <(tr -d '\r' < "$GOAL" | grep -E '^VALIDATOR:' | sed -E 's/^VALIDATOR:[[:space:]]*//; s/[[:space:]]+$//')
while IFS= read -r line; do [[ -n "$line" ]] && waivers+=("$line"); done \
  < <(tr -d '\r' < "$GOAL" | grep -E '^WAIVE_DSHARP:' | sed -E 's/^WAIVE_DSHARP:[[:space:]]*//; s/[[:space:]]+$//')

k=0; n=0
declare -a omitted=() not_affected=()

# A declared D# that cannot be proven (no validator, or no red twin) blocks the hop (I13). STOP and ask; never code around it.
unproven=()
while IFS='|' read -r id law why; do
  [[ -z "${id:-}" ]] && continue
  waived=0; for w in "${waivers[@]:-}"; do [[ "$w" == "$id "* || "$w" == "$id" ]] && waived=1 && break; done
  [[ "$waived" -eq 1 ]] && { echo "WAIVED  $id  $law  ($why; waiver recorded in $(basename "$GOAL"))"; continue; }
  unproven+=("$id  $law  ($why)")
done < <(cascade_dsharp_unproven)
if [[ ${#unproven[@]} -gt 0 && "$LIST_ONLY" -eq 0 ]]; then
  refused "a declared D# is not in force — its validator/twin are undecided (TODO or placeholder), which is a human decision, not work (I13):"
  printf '  %s\n' "${unproven[@]}" >&2
  echo "" >&2
  echo "  BOTTLENECK:  that D# line (in docs/cascade/envelope.md or its shard in docs/cascade/laws/) has no runnable validator and red twin." >&2
  echo "  WHAT TO DO:  name both commands on the line (docs/cascade/proposals.md has candidates), then:" >&2
  echo "                 bash tests/sign.sh && git commit -am 'law: complete the D# line'" >&2
  echo "               Once named, writing the test files is ordinary hop work — the loop will run them." >&2
  echo "  OR DEFER:    add  WAIVE_DSHARP: <D#> <reason>  to $(basename "$GOAL"), then sign and commit." >&2
  echo "  RESUME WITH: /barbar auto      (or: bdd auto)" >&2
  exit 3
fi

# t66: which in-force laws this hop's diff can break. A narrow answer removes a *requirement* only; an affected
# law omitted from /goal is still a FAIL, and a validator listed anyway still runs. Any doubt is the full set,
# which is exactly the pre-t66 behavior. The selector reads the same envelope the law rows come from and the
# commit that opened this hop; it reads no base from the environment.
affected_mode="full"; affected_reason="selector unavailable"; affected_ids=""; not_affected_ids=""
if [[ -f "$ROOT/tests/lib/affected.py" ]]; then
  affected_tsv="$(python3 -B "$ROOT/tests/lib/affected.py" "$ROOT" "$(cascade_envelope)" --tsv 2>/dev/null || true)"
  if [[ -n "$affected_tsv" ]]; then
    affected_mode="narrow"; affected_reason=""
    while IFS=$'\t' read -r kind a b c; do
      case "${kind:-}" in
        M) affected_mode="${a:-full}"; affected_reason="${c:-}" ;;
        L) [[ -z "${a:-}" ]] && continue
           if [[ "${b:-}" == "affected" ]]; then affected_ids="$affected_ids|$a|"
           else not_affected_ids="$not_affected_ids|$a|"; fi ;;
      esac
    done <<< "$affected_tsv"
  fi
fi

# A law absent from the selector's rows is required (fail closed): only an explicit `not` hides a requirement.
law_not_affected() {
  [[ "$affected_mode" == "narrow" ]] || return 1
  [[ "$not_affected_ids" == *"|$1|"* ]] || return 1
  [[ "$affected_ids" != *"|$1|"* ]]
}

# I13: every in-force D# must appear in /goal, or carry a written waiver. An omitted one is a FAIL entry, never a skip.
while IFS='|' read -r id law val _twin _reason _path _tier; do
  [[ -z "${id:-}" ]] && continue
  found=0
  for v in "${validators[@]:-}"; do [[ "$v" == "$val" ]] && found=1 && break; done
  if [[ "$found" -eq 0 ]]; then
    for w in "${waivers[@]:-}"; do [[ "$w" == "$id "* || "$w" == "$id" ]] && found=2 && break; done
  fi
  case "$found" in
    0) if law_not_affected "$id"; then not_affected+=("$id  $law"); else omitted+=("$id  $law"); fi ;;
    2) echo "WAIVED  $id  $law  (waiver recorded in $(basename "$GOAL"))" ;;
  esac
done < <(cascade_dsharp_in_force)

if [[ "$LIST_ONLY" -eq 1 ]]; then
  printf 'stage %s, hop %s\n' "$stage" "$hop"
  printf 'validator: %s\n' "${validators[@]:-<none>}"
  if [[ "$affected_mode" == "narrow" ]]; then
    ids=""; for a in ${affected_ids//|/ }; do ids="$ids $a"; done
    printf 'affected:%s\n' "${ids:- <none>}"
    [[ ${#not_affected[@]} -gt 0 ]] && printf 'not affected: %s\n' "$(printf '%s\n' "${not_affected[@]}" | cut -d' ' -f1 | tr '\n' ' ')"
  else
    printf 'affected: full — %s\n' "$affected_reason"
  fi
  [[ ${#omitted[@]} -gt 0 ]] && printf 'OMITTED D#: %s\n' "${omitted[@]}"
  exit 0
fi

if [[ ${#validators[@]} -eq 0 && ${#omitted[@]} -eq 0 ]]; then
  refused "/goal has no VALIDATOR lines. A hop with no bar is not a hop (I9)."
  exit 3
fi

# t89: on EXECUTE 05b the slice's acceptance tests are a frozen oracle — pinned at GENERATE, checked here against the
# manifest committed when the hop opened, before anything runs. Due when this pack ships tests/oracle.sh (or the commit
# that opened the hop did): a repo on an older pack, or a test fixture without it, behaves as before.
oracle_refused() {
  echo "LOOP REFUSED: the frozen oracle does not hold (t89):" >&2
  printf '%s\n' "$1" | sed 's/^/  /' >&2
  echo "  BOTTLENECK:  the slice's acceptance tests are pinned in docs/cascade/05b-${cur_slice}.oracle" >&2
  echo "  WHAT TO DO:  restore the oracle file, or send the slice back to GENERATE to change it" >&2
  exit 3
}
if python3 -B "$ROOT/tests/lib/oracle.py" "$ROOT" --due 2>/dev/null; then
  oracle_out="$(bash "$ROOT/tests/oracle.sh" --loop 2>&1)" || oracle_refused "$oracle_out"
fi

# t77: validators carried over from earlier slices' goals. Counted and named on every pass (never a verdict), and
# refused above a cap — 10, or a GOAL_CARRY_MAX the human signed and committed. Standing gates (`# standing`) and
# law checks never count. History that cannot be read checks no cap and says so.
goal_note=""; dropped_note=""
if [[ -f "$ROOT/tests/lib/goal_history.py" ]]; then
  carry_tsv="$(cascade_dsharp_in_force | while IFS='|' read -r _id _law val _rest; do [[ -n "$val" ]] && printf '%s\n' "$val"; done \
    | python3 -B "$ROOT/tests/lib/goal_history.py" "$ROOT" "$GOAL" "$cur_slice" "$(cascade_envelope)" 2>/dev/null || true)"
  carried=0; total=0; standing=0; origins=""; carry_cap=""
  while IFS=$'\t' read -r kind a b c d; do
    case "${kind:-}" in
      U) goal_note="goal: history unreadable, carry cap not checked" ;;
      N) carried="${a:-0}"; total="${b:-0}"; standing="${c:-0}"; origins="${d:-}" ;;
      C) carry_cap="${a:-}" ;;
      D) [[ "${a:-}" =~ ^[0-9]+$ ]] && dropped_note="goal: $a validators of $b's goal are in neither this goal, regress.md nor a law — bash tests/goal.sh carry-out moves them to regress.md (USAGE.md §B17)" ;;
    esac
  done <<< "$carry_tsv"
  if [[ "$carried" =~ ^[0-9]+$ && "$carried" -gt 0 ]]; then
    goal_note="goal: $carried of $total validators were in earlier slices' goals ($origins), $standing standing — bash tests/goal.sh carry-out moves the $carried to regress.md (USAGE.md §B17)"
    if [[ "$carry_cap" =~ ^[0-9]+$ && "$carried" -gt "$carry_cap" ]]; then
      echo "LOOP REFUSED: $carried validators were in earlier slices' goals ($origins), the cap is $carry_cap" >&2
      echo "  BOTTLENECK:  a goal is one hop's definition of done; past slices' tests belong to the project's CI or a law" >&2
      echo "  WHAT TO DO:  bash tests/goal.sh carry-out — moves them to docs/cascade/regress.md, run at the merge gate and in" >&2
      echo "               CI (USAGE.md §B17); or the human signs a higher GOAL_CARRY_MAX in docs/cascade/envelope.md" >&2
      exit 3
    fi
  fi
fi

# Two loops in one repo (autopilot's re-run from a commit, a human in another terminal) would share .cascade/loop
# and Gradle's outcome file. They take turns. A loop that a validator starts itself inherits BDD_LOOP_LOCKED and
# does not wait on its parent; a lock whose holder is gone is broken.
gitdir="$(git -C "$ROOT" rev-parse --absolute-git-dir 2>/dev/null || true)"
if [[ -z "${BDD_LOOP_LOCKED:-}" && "$gitdir" == /* && -d "$gitdir" ]]; then
  LOCK="$gitdir/cascade-loop.lock"
  until mkdir "$LOCK" 2>/dev/null; do
    holder="$(cat "$LOCK/pid" 2>/dev/null || true)"
    if { [[ -n "$holder" ]] && ! kill -0 "$holder" 2>/dev/null; } \
       || { [[ -z "$holder" ]] && [[ -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ]]; }; then
      rm -rf "$LOCK"; continue
    fi
    sleep 1
  done
  echo $$ > "$LOCK/pid"
  trap 'rm -rf "$LOCK"' EXIT
  export BDD_LOOP_LOCKED=1
fi

# Each line's output goes to its own log, reset every pass. .cascade/ is outside the receipt's fingerprint and
# install.sh gitignores the log directories. If the directory cannot be made, output is discarded as before t62.
LOGDIR="$ROOT/.cascade/loop"
rm -rf "$LOGDIR" 2>/dev/null || true
mkdir -p "$LOGDIR" 2>/dev/null || LOGDIR=""

# t149: best-effort runtime telemetry (never a gate, zero stdout/stderr, fail-open).
_tel_py="$ROOT/tests/lib/telemetry.py"
_tel_ms() { local v=""; [[ -f "$_tel_py" ]] && v="$(python3 -B "$_tel_py" now 2>/dev/null || true)"; echo "${v:-0}"; }
_tel_diff() { echo $(( ${2:-0} > ${1:-0} ? ${2:-0} - ${1:-0} : 0 )); }
_tel() { [[ -f "$_tel_py" ]] && python3 -B "$_tel_py" "$@" >/dev/null 2>&1; }
_tel_run="loop-$(date +%s)-$$-$RANDOM"
_tel_head="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo -)"
_tel_fp0="$(cascade_worktree_sha "$ROOT" 2>/dev/null || echo -)"; [[ -n "$_tel_fp0" ]] || _tel_fp0="-"
_tel_slice="${cur_slice:--}"
_tel_parent="${BDD_TELEMETRY_PARENT:--}"
# t153: selective acceptance (ships OFF). Fast-path skips selective.py completely unless HEAD has docs/cascade/selective-acceptance.md.
_sel_mode="off"; _sel_cat=""; _sel_sig=""; _sel_dig=""; _sel_cnt=0; _sel_exc=0; _sel_saved="unknown"; _sel_reasons=""
if [[ -f "$ROOT/tests/lib/selective.py" ]] && git -C "$ROOT" cat-file -e HEAD:docs/cascade/selective-acceptance.md 2>/dev/null; then
  _sel_mode="full"
  while IFS=$'\t' read -r _sk _sv; do
    case "${_sk:-}" in
      MODE) _sel_mode="${_sv:-full}" ;;
      CAT) _sel_cat="${_sv:-}" ;;
      SIG) _sel_sig="${_sv:-}" ;;
      DIG) _sel_dig="${_sv:-}" ;;
      SEL) _sel_cnt="${_sv:-0}" ;;
      EXC) _sel_exc="${_sv:-0}" ;;
      SAVED) _sel_saved="${_sv:-unknown}" ;;
      REASONS) _sel_reasons="${_sv:-}" ;;
    esac
  done < <(python3 -B "$ROOT/tests/lib/selective.py" evaluate --root "$ROOT" --tsv 2>/dev/null || echo "MODE	full")
fi
# t151: goal-gated best-effort shadow prediction before the full run (never a gate, zero stdout/stderr, fail-open).
# t153 C9: skip shadow predict/compare on targeted runs so excluded checks never write invalid missing-result observations.
_sh_py="$ROOT/tests/lib/shadow_val.py"; _sh_active=0
if [[ "$_sel_mode" != targeted && "${BDD_SHADOW:-on}" != off && -z "${CASCADE_HOPSTATE:-}" && -z "${CASCADE_ENVELOPE:-}" && -f "$_sh_py" ]]; then
  for _sv in "${validators[@]:-}"; do
    if [[ "$_sv" =~ (^|[[:space:]/])(enforcement|regress)\.sh([[:space:]]|$) ]]; then _sh_active=1; break; fi
  done
fi
_sh() { [[ "$_sh_active" -eq 1 ]] && python3 -B "$_sh_py" "$@" >/dev/null 2>&1; }
_sh predict --root "$ROOT" --run-id "$_tel_run" --commit "$_tel_head" --fp "$_tel_fp0" --slice "$_tel_slice"
_tel_t0="$(_tel_ms)"
_tel start "$ROOT" "$_tel_run" loop "$_tel_head" "$_tel_fp0" "$_tel_slice" "$_tel_parent"

# loop_detail <log> — what a FAIL needs to be fixed without re-running it: Gradle's failed-test lines, then
# the log's tail. At most 25 lines of 200 characters, so a huge log cannot flood the agent's context.
loop_detail() {
  [[ -n "$LOGDIR" && -s "$1" ]] || return 0
  { grep -E ' > .* FAILED$' "$1" | head -10; tail -n 14 "$1"; } | cut -c1-200 | sed 's/^/      | /'
  echo "      log: ${1#"$ROOT"/}"
}

# t101: a goal line's PASS is reused while nothing its key holds has changed (tests/lib/goal_cache.py, USAGE.md §B20).
# Never for the autopilot gate (it hands the loop a pre-edge hop state) and never with BDD_LOOP_CACHE=off; only PASS
# is stored, and only when the tree did not change during the pass. The receipt below keeps the whole-tree fingerprint.
declare -a cache_key=() cache_hit=()
cache_fp=""; cache_note=""; n_cached=0; cache_store=""
if [[ "${BDD_LOOP_CACHE:-on}" != off && -z "${CASCADE_HOPSTATE:-}" && -z "${CASCADE_ENVELOPE:-}" && -n "$LOGDIR" \
      && -f "$ROOT/tests/lib/goal_cache.py" && ${#validators[@]} -gt 0 ]]; then
  while IFS=$'\t' read -r kind a b c; do
    case "$kind" in
      F) cache_fp="$a" ;;
      K) [[ "$a" =~ ^(0|[1-9][0-9]*)$ && "$b" =~ ^[0-9a-f]{64}$ ]] || continue
         cache_key[$a]="$b"; [[ "$c" == hit ]] && cache_hit[$a]=1 ;;
      OFF) [[ "$a" != "no goal line has a key" ]] && cache_note="cache: off ($a)" ;;
    esac
  done < <( for i in "${!validators[@]}"; do printf 'V\t%s\t%s\n' "$i" "${validators[$i]}"; done \
            | env -u CASCADE_ENVELOPE -u CASCADE_HOPSTATE python3 -B "$ROOT/tests/lib/goal_cache.py" keys "$ROOT" "$(cascade_envelope)" "$ROOT/.cascade/goal-verdicts" 2>>"$LOGDIR/cache.err" )
fi

# t62: consecutive plain Gradle lines can be proven to pass from a shared build (tests/lib/gradle_runner.py), run
# at their place in the goal so every line still sees what the lines before it did. The runner only ever reports
# PASS; any line it does not prove — every failure included — runs alone below, exactly as before.
# BDD_LOOP_RUNNER=shell turns it off. Nothing an environment variable says can loosen a verdict: merging test
# filters across lines takes a human-signed, committed envelope line, which the runner reads itself.
proven=(); runner_builds=0; runner_secs=0; seg_end=-1; use_runner=0; laws_in=""
tuning_seen=""; daemon_note=""   # t69: what the runner's builds were tuned with, and any daemon it had to start
gradle_re='^(\./gradlew|gradle) '
if [[ "${BDD_LOOP_RUNNER:-auto}" != shell && -n "$LOGDIR" && ${#validators[@]} -gt 1 ]] \
   && [[ "$(printf '%s\n' "${validators[@]}" | grep -cE "$gradle_re")" -gt 1 ]]; then
  use_runner=1
  laws_in="$(cascade_dsharp_in_force | while IFS='|' read -r _id _law val _rest; do [[ -n "$val" ]] && printf 'D\t%s\n' "$val"; done)"
fi
canon='^(0|[1-9][0-9]*)$'   # an index as the runner must print it: "010" is not 10, and bash would read it as 8
declare -a _batched_ms=()
run_segment() {  # run_segment <index> — prove what can be proven in the batchable segment that starts there
  local from="$1" got="" i verdict summary _st0 _st1 _sms _m _q _rem _j
  local -a _sidxs=()
  seg_end="$from"
  _st0="$(_tel_ms)"
  while IFS=$'\t' read -r i verdict summary; do
    case "$i" in
      S) [[ "$verdict" =~ $canon ]] && runner_builds=$((runner_builds + verdict))
         [[ "$summary" =~ $canon ]] && runner_secs=$((runner_secs + summary)) ;;
      E) [[ "$verdict" =~ $canon ]] && [[ "$verdict" -ge "$from" && "$verdict" -lt ${#validators[@]} ]] && seg_end="$verdict" ;;
      T) [[ -n "$verdict" && "$tuning_seen" != *"$verdict"* ]] && tuning_seen="${tuning_seen:+$tuning_seen, }$verdict" ;;
      M) if [[ "$verdict" == unknown ]]; then daemon_note="${daemon_note:+$daemon_note; }unknown (${summary:-quiet log})"
         elif [[ "$verdict" =~ $canon ]]; then daemon_note="${daemon_note:+$daemon_note; }$verdict started (${summary:-?})"; fi ;;
      *) [[ "$i" =~ $canon && "$verdict" == PASS ]] && got="$got$i	${summary:-gradle build}
" ;;
    esac
  done < <( { for i in "${!validators[@]}"; do
                if [[ -n "${cache_hit[$i]:-}" ]]; then printf 'V\t%s\t%s\n' "$i" "true"; else printf 'V\t%s\t%s\n' "$i" "${validators[$i]}"; fi
              done
              printf '%s\n' "$laws_in"
            } | env -u CASCADE_ENVELOPE -u CASCADE_HOPSTATE python3 -B "$ROOT/tests/lib/gradle_runner.py" "$ROOT" "$(cascade_envelope)" "$LOGDIR" "$from" 2>>"$LOGDIR/runner.err" )
  _st1="$(_tel_ms)"; _sms="$(_tel_diff "$_st0" "$_st1")"
  while IFS=$'\t' read -r i summary; do   # only indexes inside the segment the runner declared
    if [[ -n "$i" && "$i" -ge "$from" && "$i" -le "$seg_end" ]]; then
      proven[$i]="$summary"
      _sidxs+=("$i")
    fi
  done <<< "$got"
  _m=${#_sidxs[@]}
  if [[ "$_m" -gt 0 ]]; then
    _q=$((_sms / _m)); _rem=$((_sms % _m))
    for _j in "${!_sidxs[@]}"; do
      _batched_ms[${_sidxs[$_j]}]=$(( _j == 0 ? _q + _rem : _q ))
    done
  else
    _tel record "$ROOT" "$_tel_run" loop "$_tel_head" "$_tel_fp0" "$_tel_slice" "gradle:batch-fallback#$from" fail "$_sms" batched "$_tel_parent"
  fi
}

# t79: a recognised test runner (Gradle, xcodebuild test) that exits 0 having executed no test is a FAIL; a line the
# pack cannot read a count from is counted `not inspected` (printed only when the goal has a recognised test line).
test_re='^(\./gradlew|gradlew|gradle|xcodebuild)[[:space:]]'
has_test_lines=0; n_uninsp=0
for v in "${validators[@]:-}"; do [[ "$v" =~ $test_re ]] && has_test_lines=1; done
idx=-1; n_proven=0; n_alone=0; alone_secs=0
declare -a fails=()   # t84: this pass's FAIL lines, for the watchdog's history
passed=""   # t132: the lines that ran alone and passed in this pass, for tests/regress.sh (BDD_LOOP_PASSED)
for v in "${validators[@]:-}"; do
  idx=$((idx + 1))
  [[ -z "$v" ]] && continue
  n=$((n + 1))
  if [[ -n "${cache_hit[$idx]:-}" ]]; then
    _c0="$(_tel_ms)"
    k=$((k + 1)); n_cached=$((n_cached + 1)); echo "PASS  $v  (cached)"
    _tel record "$ROOT" "$_tel_run" loop "$_tel_head" "$_tel_fp0" "$_tel_slice" "$v" pass "$(_tel_diff "$_c0" "$(_tel_ms)")" cached "$_tel_parent"
    continue
  fi
  if [[ "$use_runner" -eq 1 && "$idx" -gt "$seg_end" && "$v" =~ $gradle_re ]]; then
    run_segment "$idx"
  fi
  if [[ -n "${proven[$idx]:-}" ]]; then
    k=$((k + 1)); n_proven=$((n_proven + 1)); echo "PASS  $v"
    _tel record "$ROOT" "$_tel_run" loop "$_tel_head" "$_tel_fp0" "$_tel_slice" "$v" pass "${_batched_ms[$idx]:-0}" batched "$_tel_parent"
    [[ -n "${cache_key[$idx]:-}" ]] && cache_store="${cache_store}S	$v	${cache_key[$idx]}
"
    continue
  fi
  log=/dev/null; [[ -n "$LOGDIR" ]] && log="$LOGDIR/$idx.log"
  started=$SECONDS
  _a0="$(_tel_ms)"
  t0="$(python3 -c 'import time; print(time.time())')"
  _vres="fail"
  # t81: a validator tests the tree. The pre-edge hop state an autopilot check hands the loop is for the loop's own
  # reads; a validator that inherits it reads that file instead of its own (an enforcement fixture's envelope).
  # t131: the hop itself stays the pre-edge one for this repo's readers (oracle.hop, affected.hop_base), bound to $ROOT.
  _sel_edge=0
  if [[ "$_sel_mode" == targeted && "$v" =~ (^|[[:space:]/])(enforcement|regress)\.sh([[:space:]]|$) ]]; then _sel_edge=1; fi
  if ( cd "$ROOT" && gate_hop="${CASCADE_HOPSTATE:-${CASCADE_ENVELOPE:-}}" && unset CASCADE_ENVELOPE CASCADE_HOPSTATE && export BDD_LOG_SRC=test \
       && unset CASCADE_GATE_HOP CASCADE_GATE_ROOT BDD_SELECTIVE_EDGE \
       && export BDD_LOOP_PASSED="$passed" BDD_LOOP_ROOT="$ROOT" BDD_TELEMETRY_PARENT="$_tel_run" \
       && { [[ "$_sel_edge" -eq 1 ]] && export BDD_SELECTIVE_EDGE=1 || true; } \
       && { [[ -z "$gate_hop" ]] || export CASCADE_GATE_HOP="$gate_hop" CASCADE_GATE_ROOT="$ROOT"; } && eval "$v" ) >"$log" 2>&1; then   # t103: a goal line is a test
    zt="uninspected"
    [[ "$v" =~ $test_re ]] && zt="$(python3 -B "$ROOT/tests/lib/test_count.py" "$ROOT" "$t0" "$log" "$v" 2>/dev/null || echo 'uninspected the reader failed')"
    case "$zt" in
      none*) echo "FAIL  $v"; fails+=("FAIL  $v"); echo "      | ran no tests (${zt#none })"; loop_detail "$log" ;;
      *) [[ "$zt" == uninspected* ]] && n_uninsp=$((n_uninsp + 1)); k=$((k + 1)); _vres="pass"; echo "PASS  $v"
         passed+="$v"$'\n'
         [[ -n "${cache_key[$idx]:-}" ]] && cache_store="${cache_store}S	$v	${cache_key[$idx]}
" ;;
    esac
  else
    echo "FAIL  $v"; fails+=("FAIL  $v")
    loop_detail "$log"
  fi
  _tel record "$ROOT" "$_tel_run" loop "$_tel_head" "$_tel_fp0" "$_tel_slice" "$v" "$_vres" "$(_tel_diff "$_a0" "$(_tel_ms)")" alone "$_tel_parent"
  n_alone=$((n_alone + 1)); alone_secs=$((alone_secs + SECONDS - started))
done
uninsp_note=""; [[ "$has_test_lines" -eq 1 && "$n_uninsp" -gt 0 ]] && uninsp_note="; $n_uninsp not inspected"
if [[ -n "$cache_store" && -n "$cache_fp" ]]; then
  stored="$(printf '%s' "$cache_store" | env -u CASCADE_ENVELOPE -u CASCADE_HOPSTATE python3 -B "$ROOT/tests/lib/goal_cache.py" store "$ROOT" "$ROOT/.cascade/goal-verdicts" "$cache_fp" 2>>"${LOGDIR:-/dev/null}/cache.err" || true)"
  [[ "$stored" == NOSTORE* ]] && cache_note="cache: nothing stored (${stored#NOSTORE	})"
fi
cached_note=""; [[ "$n_cached" -gt 0 ]] && cached_note=", $n_cached cached"
if [[ -n "$LOGDIR" && "$n" -gt 0 ]]; then
  if [[ "$runner_builds" -gt 0 ]]; then
    # t69: the suffixes appear only when the runner reported tuning; with BDD_GRADLE_TUNING=off this line is t62's.
    echo "loop: $n lines — $n_proven proven in $runner_builds gradle build(s) (${runner_secs}s), $n_alone ran alone (${alone_secs}s)$cached_note; logs in .cascade/loop/${tuning_seen:+; tuning: $tuning_seen}${daemon_note:+; daemon: $daemon_note}$uninsp_note"
  else
    if [[ "$n_cached" -gt 0 ]]; then
      echo "loop: $n lines — $n_alone ran alone (${alone_secs}s)$cached_note; logs in .cascade/loop/$uninsp_note"
    else
      echo "loop: $n lines ran alone (${alone_secs}s); logs in .cascade/loop/$uninsp_note"
    fi
  fi
  [[ -n "$cache_note" ]] && echo "$cache_note"
fi

# A law the diff cannot reach is printed as its own state and is not counted: `not affected` is never a pass.
for o in "${not_affected[@]:-}"; do
  [[ -z "$o" ]] && continue
  echo "not affected  $o"
done

# An omitted in-force D# is a FAIL entry, never a skipped one.
for o in "${omitted[@]:-}"; do
  [[ -z "$o" ]] && continue
  n=$((n + 1))
  echo "FAIL  in-force D# omitted from /goal: $o"; fails+=("FAIL  in-force D# omitted from /goal: $o")
done

[[ -n "$goal_note" ]] && echo "$goal_note"
[[ -n "$dropped_note" ]] && echo "$dropped_note"
if [[ "$_sel_mode" == targeted ]]; then
  echo "selective: targeted  category=$_sel_cat  signature=$_sel_sig  selected=$_sel_cnt  excluded=$_sel_exc  est_saved=$_sel_saved  selection_digest=${_sel_dig:0:12}"
elif [[ "$_sel_mode" == full ]]; then
  echo "selective: full (${_sel_reasons:-unverified})"
fi
echo
echo "LOOP $k/$n"
# The fingerprint names this tree: the receipt needs it on n/n, the watchdog on every pass (t84).
fp="$(cascade_worktree_sha "$ROOT")"
# t84: one history line per pass. Not for an autopilot gate run (it hands the loop a pre-edge hop state): those
# re-run an unchanged tree and would fake "no edit". Best-effort — the history never changes this verdict.
if [[ -z "${CASCADE_HOPSTATE:-}" && -z "${CASCADE_ENVELOPE:-}" ]]; then
  { [[ ${#fails[@]} -gt 0 ]] && printf '%s\n' "${fails[@]}"; } \
    | python3 -B "$ROOT/tests/lib/watchdog.py" "$ROOT" --record "$stage" "$cur_slice" "$k" "$n" "$fp" 2>/dev/null || true
fi
if [[ "$k" -eq "$n" && "$n" -gt 0 ]]; then
  # A receipt for I10: the accept edge may only be asked for after the loop actually passed on THIS tree.
  # It names the hop and fingerprints every tracked+untracked file, so any edit after the loop invalidates it.
  if [[ -z "$fp" ]]; then
    # A receipt with no fingerprint cannot describe this tree; the Stop hook would refuse it anyway, and
    # misreport why (t59). Say so here, where the cause can still be seen.
    rm -f "$ROOT/.cascade/loop-receipt" 2>/dev/null || true
    echo "LOOP $k/$n, but the tree could not be fingerprinted — no receipt written, so the accept edge would be refused."
    echo "  see why: git status   (the fingerprint needs a readable git work tree; it prints nothing when git fails)"
    exit 1
  fi
  mkdir -p "$ROOT/.cascade" 2>/dev/null || true
  if [[ "$_sel_mode" == targeted ]]; then
    printf '%s %s %s mode=targeted category=%s selection_digest=%s signature=%s\n' "$hop" "$stage" "$fp" "$_sel_cat" "$_sel_dig" "$_sel_sig" > "$ROOT/.cascade/loop-receipt" 2>/dev/null || true
    python3 -B "$ROOT/tests/lib/selective.py" record-selection --root "$ROOT" --slice "${cur_slice:--}" >/dev/null 2>&1 || true
  else
    printf '%s %s %s\n' "$hop" "$stage" "$fp" > "$ROOT/.cascade/loop-receipt" 2>/dev/null || true
  fi
  python3 -B "$ROOT/tests/lib/decisions.py" "$ROOT" loop "PASS" "LOOP $k/$n on $hop $stage — accept edge unlocked" 2>/dev/null || true
  _tel finish "$ROOT" "$_tel_run" loop "$_tel_head" "${fp:-$_tel_fp0}" "$_tel_slice" pass "$(_tel_diff "$_tel_t0" "$(_tel_ms)")" "$_tel_parent"
  _sh compare --root "$ROOT" --run-id "$_tel_run"
  echo "Hop edge. STITCH NEEDED: accept execute for stage $stage, or send back."
  exit 0
fi
rm -f "$ROOT/.cascade/loop-receipt" 2>/dev/null || true
echo "not n/n — do not ask for accept."
# t84: under a signed list with edges left — the Stop hook's own condition — say when the hop has stopped moving.
if [[ -z "${CASCADE_HOPSTATE:-}" && -z "${CASCADE_ENVELOPE:-}" ]] \
   && [[ "$(python3 -B "$ROOT/tests/lib/autopilot.py" --status "$ROOT" 2>/dev/null)" == next* ]]; then
  wd="$(python3 -B "$ROOT/tests/lib/watchdog.py" "$ROOT" --check 2>/dev/null || true)"
  [[ "$wd" == STALLED* ]] && echo "WATCHDOG: ${wd#STALLED }. End the hop: AUTOPILOT HALT with BOTTLENECK naming the failing validator (USAGE.md §B3)."
fi
_tel finish "$ROOT" "$_tel_run" loop "$_tel_head" "${fp:-$_tel_fp0}" "$_tel_slice" fail "$(_tel_diff "$_tel_t0" "$(_tel_ms)")" "$_tel_parent"
_sh compare --root "$ROOT" --run-id "$_tel_run"
exit 1
