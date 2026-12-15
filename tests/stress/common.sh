#!/usr/bin/env bash
# t128: shared by the gradle-runner stress scripts (pack-only: install.sh does not ship tests/stress/).
#   stress_glog_init          after TMP is set: STRESS_GLOG="$TMP/gradle.log"; on a non-zero exit the script prints
#                             `GRADLE LOG (last 60 of <n> lines)` and those lines, then removes TMP
#   stress_log_gradlew <dir>  <dir>/gradlew.real (else <dir>/gradlew) copies the stdout and stderr of each run to
#                             $STRESS_GLOG; the caller gets the same streams and exit status
#   stress_warm <dir>         resolve <dir>'s test dependencies (<dir>/gradlew bddWarm) before any check: up to 4
#                             attempts, STRESS_WARM_WAIT (default "30 90 180") seconds between them; after a WARM FAIL
#                             the script's later warm-ups are skipped
stress_glog_init() {
  STRESS_GLOG="$TMP/gradle.log"; : > "$STRESS_GLOG"
  trap 'rc=$?; stress_glog_tail "$rc"; rm -rf "$TMP"; exit "$rc"' EXIT
}
stress_glog_tail() {
  [[ "$1" -ne 0 ]] || return 0
  local n; n="$(wc -l < "$STRESS_GLOG" 2>/dev/null | tr -d ' ')"
  echo "GRADLE LOG (last 60 of ${n:-0} lines)"
  tail -n 60 "$STRESS_GLOG" 2>/dev/null | sed 's/^/  /'
}
stress_log_gradlew() {
  local w="$1/gradlew"
  [[ -f "$1/gradlew.real" ]] && w="$1/gradlew.real"
  mv "$w" "$1/.gradlew.t128" || return 1
  { echo '#!/usr/bin/env bash'; printf 'log=%q\n' "${STRESS_GLOG:-}"; cat <<'W'
# t128: runs the real wrapper beside this file and copies its stdout and stderr to the stress log ($log). The caller
# gets the same streams and exit status; this script ends only after both copies are written.
set -o pipefail
copy() { tee -a "$log" 2>/dev/null; :; }
{ "$(dirname "$0")/.gradlew.t128" "$@" 2>&1 1>&3 3>&- | copy >&2 3>&-; } 3>&1 | copy
W
  } > "$w"
  chmod +x "$w"
}
stress_warm() {
  local d="$1" name k out rc line init waits
  name="$(basename "$d")"
  if [[ -n "${STRESS_WARM_DEAD:-}" || ( -n "${STRESS_GLOG:-}" && -e "${STRESS_GLOG:-}.warmdead" ) ]]; then
    echo "WARM FAIL $name: skipped after an earlier WARM FAIL" >&2; return 1
  fi
  read -r -a waits <<< "${STRESS_WARM_WAIT:-30 90 180}"
  init="$(mktemp -d "${TMPDIR:-/tmp}/bddwarm-XXXXXX")" || return 1
  cat > "$init/warm.gradle" <<'GRADLE'
allprojects { p ->
  p.tasks.register('bddWarm') { t ->
    def cfgs = p.configurations.matching { it.name in ['testCompileClasspath', 'testRuntimeClasspath'] }
    t.doLast { cfgs.each { it.resolve() } }
  }
}
GRADLE
  for k in 1 2 3 4; do
    out="$( cd "$d" && ./gradlew -q --no-configuration-cache --init-script "$init/warm.gradle" bddWarm 2>&1 )"; rc=$?
    [[ -n "${STRESS_GLOG:-}" ]] && printf '%s\n' "$out" >> "$STRESS_GLOG"
    if [[ "$rc" -eq 0 ]]; then rm -rf "$init"; return 0; fi
    [[ "$k" -lt 4 ]] || break
    line="$(grep 'Could not' <<<"$out" | tail -n 1 | sed 's/^[[:space:]>]*//')"
    [[ -n "$line" ]] || line="$(tail -n 1 <<<"$out")"
    echo "WARM retry $k/4 $name: $line" >&2
    sleep "${waits[$((k - 1))]:-0}"
  done
  rm -rf "$init"
  STRESS_WARM_DEAD=1
  [[ -n "${STRESS_GLOG:-}" ]] && : > "$STRESS_GLOG.warmdead"
  echo "WARM FAIL $name: 4 attempts" >&2
  tail -n 40 <<<"$out" | sed 's/^/  /' >&2
  return 1
}
