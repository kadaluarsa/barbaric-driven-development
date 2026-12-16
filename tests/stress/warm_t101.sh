#!/usr/bin/env bash
# t129: before the regression suite, the regress job (control-line.yml) gets the test dependencies of t101's fixture
# (tests/ac/t101_goal_verdict_cache.sh: junit-jupiter 5.10.2 and junit-platform-launcher from Maven Central) into the
# Gradle cache. A fault on a fresh runner is then tried again here (stress_warm, tests/stress/common.sh: up to 4
# attempts, `WARM retry k/4`, then `WARM FAIL` with Gradle's last lines), not inside t101's checks. Then an offline
# Gradle run must list both jars, so `WARM OK` means they are in the cache. Pack-only, like the rest of tests/stress/:
# install.sh does not ship it, and the job's step runs only where this file is.
#
#   usage: tests/stress/warm_t101.sh <gradle-executable>     exit 0 after `WARM OK` or `WARM SKIP` (no t101 in the
#                                                              suite), 1 after `WARM FAIL`, 64 on a wrong command line
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
if [[ $# -ne 1 || ! -x "${1:-}" ]]; then
  echo "usage: tests/stress/warm_t101.sh <gradle-executable>" >&2; exit 64
fi
if [[ ! -f "$ROOT/tests/ac/t101_goal_verdict_cache.sh" ]] \
   || ! grep -qE '^REGRESS: bash tests/ac/t101_goal_verdict_cache\.sh([[:space:]]|$)' "$ROOT/docs/cascade/regress.md" 2>/dev/null; then
  echo "WARM SKIP t101-deps: tests/ac/t101_goal_verdict_cache.sh is not a REGRESS line of docs/cascade/regress.md"
  exit 0
fi
. "$HERE/common.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/t101warm-XXXXXX")" || exit 1
trap 'rm -rf "$TMP"' EXIT
D="$TMP/t101-deps"; mkdir -p "$D"
printf "rootProject.name = 't101-deps'\n" > "$D/settings.gradle"
# The same plugin, repository and dependency lines as t101's fixture (tests/ac/t129_ci_network_retry.sh AC3 compares).
cat > "$D/build.gradle" <<'EOF'
apply plugin: 'java'
repositories { mavenCentral() }
dependencies {
  testImplementation 'org.junit.jupiter:junit-jupiter:5.10.2'
  testRuntimeOnly 'org.junit.platform:junit-platform-launcher'
}
def t101Classpath = configurations.testRuntimeClasspath
tasks.register('t101Files') { doLast { t101Classpath.files.each { println "T101FILE ${it.name}" } } }
EOF
printf '#!/bin/sh\nexec "%s" "$@"\n' "$1" > "$D/gradlew"; chmod +x "$D/gradlew"
stress_warm "$D" || exit 1
out="$( cd "$D" && ./gradlew -q --offline --no-configuration-cache t101Files 2>&1 )"
if ! grep -qx 'T101FILE junit-jupiter-5.10.2.jar' <<<"$out" \
   || ! grep -qE '^T101FILE junit-platform-launcher-[0-9][0-9.]*\.jar$' <<<"$out"; then
  echo "WARM FAIL t101-deps: an offline Gradle run does not list junit-jupiter-5.10.2.jar and junit-platform-launcher" >&2
  tail -n 40 <<<"$out" | sed 's/^/  /' >&2
  exit 1
fi
echo "WARM OK t101-deps: junit-jupiter 5.10.2 and junit-platform-launcher are in the Gradle cache"
