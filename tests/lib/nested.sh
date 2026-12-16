# shellcheck shell=bash
# t121: bdd_nested_skip <name> — 0 when this regression run (tests/regress.sh) also runs `bash tests/ac/<name>.sh` as
# one of its own lines, so a test that re-runs an earlier slice's test inside itself can skip that nested run. The run
# lists its lines in BDD_REGRESS_LINES (one per line). Outside a regression run it is unset: nothing is skipped.
bdd_nested_skip() {
  local want="bash tests/ac/$1.sh" line
  [[ -n "${BDD_REGRESS_LINES:-}" ]] || return 1
  while IFS= read -r line; do
    [[ "$line" == "$want" ]] && return 0
  done <<<"$BDD_REGRESS_LINES"
  return 1
}
