#!/usr/bin/env bash
# /barbar — her eval farm (I16/I17). Hill-climb control-line evals. No product stages.
#
# Fails closed:
#   * a scorer that dies is a FAIL, not zero hops (AUDIT §1)
#   * hop count must reach the number of fixtures on disk
#   * `merge` runs the farm first and refuses on k<n (AUDIT §3)
set -euo pipefail
# Git exports GIT_DIR/GIT_WORK_TREE to hooks. Inherited by a script that runs `git init` in a temp dir, they
# redirect it at the real repo (this once flipped a product to core.bare=true and re-pointed a worktree's HEAD).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR BDD_SELECTIVE_EDGE
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE_ROOT="${BARBAR_ROOT:-$ROOT}"
cmd="${1:-run}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

k=0; n=0
pass() { k=$((k + 1)); n=$((n + 1)); echo "PASS  $1"; }
fail() { n=$((n + 1)); echo "FAIL  $1"; }

merge_gate() {
  # t64: every law verdict in the merge decision comes from each law's own two commands, never the law harness —
  # exported before audit.sh, which scores the laws itself, and before the strength check below.
  export DSHARP_HARNESS=off
  # t65: and never from the verdict cache — a remembered GREEN is not tree evidence (I18:49, AGENTS rule 6).
  export DSHARP_CACHE=off
  # t153: merge gate ALWAYS runs full and never accepts a mode=targeted loop receipt as full evidence.
  unset BDD_SELECTIVE_EDGE
  if [[ -f "$GATE_ROOT/.cascade/loop-receipt" ]] && grep -q 'mode=targeted' "$GATE_ROOT/.cascade/loop-receipt" 2>/dev/null; then
    echo "selective: targeted loop receipt ignored at merge gate — full validation required"
  fi
  local prr="$GATE_ROOT/docs/cascade/11-prr.md"
  local clean=0 ready=0 signed=0 strength_rc=0 audit_out
  # Stage 10 is computed from the tree, never read from prose (I7).
  audit_out="$(bash "$ROOT/tests/audit.sh" --root "$GATE_ROOT" 2>&1)" && clean=1 || true
  echo "$audit_out" | grep -E '^(MISSING|DRIFTED|VIOLATED)' | sed 's/^/  10 /' || true
  [[ -f "$prr" ]]   && grep -qE 'Verdict:[[:space:]]*READY( WITH WAIVERS)?' "$prr" && ready=1
  # READY counts only when a human wrote it: inside <EDIT>, which the hop hooks keep agent-proof.
  [[ -f "$prr" ]]   && python3 -B "$ROOT/tests/lib/signed.py" "$prr" 'Verdict:\s*READY( WITH WAIVERS)?' && signed=1

  # t68: no law left force inside an open hop unless it was GREEN — re-proved from git, so --no-verify on the way
  # here does not count. A stricter condition; it removes none.
  local retire_out retire_ok=0
  if [[ -f "$ROOT/tests/retirements.sh" ]]; then
    retire_out="$(bash "$ROOT/tests/retirements.sh" --root "$GATE_ROOT" 2>&1)" && retire_ok=1
    echo "$retire_out" | grep -E '^RETIREMENT REFUSED' | sed 's/^/  D# /' || true
  else
    echo "  D# RETIREMENT REFUSED  tests/retirements.sh is missing — the backstop cannot run"   # fail closed
  fi

  # t78: the regression suite — an accepted slice's tests. The committed suite plus every line removed since the base
  # unless the human retired it, so a removal made with --no-verify gains nothing. With no lines the gate's two lines
  # are what they were before t78. A missing runner refuses (fail closed), as for retirements.sh.
  # t121: without a READY, human-signed stage 11 the gate refuses whatever the suite says, so it does not spend the
  # suite's 20 minutes on a verdict that cannot change; CI's regress shards run it on every PR, and the gate runs it
  # once READY is signed.
  local rg_out rg_ok=0 rg_score="REGRESS 0/0"
  if [[ "$ready" -ne 1 || "$signed" -ne 1 ]]; then
    echo "  RG SKIPPED  stage 11 is not READY and human-signed — the merge gate runs the regression suite once it is"
    rg_score="REGRESS skipped"
  elif [[ -f "$ROOT/tests/regress.sh" ]]; then
    rg_out="$(bash "$ROOT/tests/regress.sh" --root "$GATE_ROOT" --gate 2>&1)" && rg_ok=1
    echo "$rg_out" | grep -E '^FAIL  ' | sed 's/^FAIL  /  RG FAIL /' || true
    echo "$rg_out" | grep -E '^REGRESS REFUSED' | sed 's/^/  RG /' || true
    if [[ "$rg_ok" -ne 1 && -f "$ROOT/tests/lib/selective.py" ]]; then
      printf '%s\n' "$rg_out" > "$TMP/reg.out"
      if python3 -B "$ROOT/tests/lib/selective.py" check-merge-miss --root "$GATE_ROOT" --reg-log "$TMP/reg.out"; then :; fi
    fi
    rg_score="$(echo "$rg_out" | grep -E '^REGRESS ' | tail -n 1)"
  else
    echo "  RG REFUSED  tests/regress.sh is missing — the regression suite cannot run"; rg_score="REGRESS missing"
  fi
  local rg_allowed="" rg_refused=""
  if [[ "$rg_score" != "REGRESS 0/0" ]]; then rg_allowed=" + $rg_score"; rg_refused=" AND the regression suite n/n ($rg_score)"; fi

  # Every declared D# must be GREEN: validator passes AND its red twin fails (I13 + red twin).
  local strength; strength="$(bash "$ROOT/tests/dsharp_strength.sh" --root "$GATE_ROOT" 2>&1)" || strength_rc=$?   # set -e safe
  echo "$strength" | grep -E '^(RED|THEATER|UNPROVEN)' | sed 's/^/  D# /' || true

  if [[ "$clean" -eq 1 && "$ready" -eq 1 && "$signed" -eq 1 && "$strength_rc" -eq 0 && "$retire_ok" -eq 1 && "$rg_ok" -eq 1 ]]; then
    echo "BARBAR merge ALLOWED: 10 $(echo "$audit_out" | grep -E "^AUDIT") CLEAN + 11 READY (human-signed) + $(echo "$strength" | tail -1)$rg_allowed."
    return 0
  fi
  echo "BARBAR merge REFUSED: need stage 10 CLEAN by tests/audit.sh (=$clean, $(echo "$audit_out" | grep -E "^AUDIT")) AND stage 11 READY (=$ready) human-signed inside <EDIT> (=$signed) AND every D# GREEN ($(echo "$strength" | tail -1)) AND no law left force in an open hop while failing (=$retire_ok)$rg_refused. Human stays on the hop edge."
  return 2
}

run_farm() {
  deferred=""
  if bash "$ROOT/tests/control-line.sh" >"$TMP/pack.out" 2>&1; then pass "pack-law"; else fail "pack-law"; cat "$TMP/pack.out"; fi
  if [[ -f "$ROOT/tests/lint.sh" ]]; then
    if bash "$ROOT/tests/lint.sh" >"$TMP/lint.out" 2>&1; then pass "lint"; else fail "lint"; cat "$TMP/lint.out"; fi
  fi
  if bash "$ROOT/tests/i17_dune.sh"   >"$TMP/i17.out"  2>&1; then pass "i17-dune-bar"; else fail "i17-dune-bar"; cat "$TMP/i17.out"; fi
  # tests/enforcement.sh builds a throwaway repo per case and takes minutes. That is what makes it honest,
  # and also what makes a pre-push gate slow enough to be bypassed — the failure mode that ends a bar. In
  # fast mode it is deferred to CI, which runs the farm without CASCADE_FAST on every PR. The score line
  # says so out loud, and `merge` always runs the full farm regardless (see the gate below).
  if [[ -f "$ROOT/tests/enforcement.sh" ]]; then
    if [[ -n "${CASCADE_FAST:-}" ]]; then
      deferred="i18-enforcement"
      echo "DEFER i18-enforcement (fast mode — CI runs it on every PR; run 'bash tests/enforcement.sh' to check locally)"
    elif bash "$ROOT/tests/enforcement.sh" >"$TMP/enf.out" 2>&1; then pass "i18-enforcement"; else fail "i18-enforcement"; cat "$TMP/enf.out"; fi
  fi

  # Hop scorer: capture rc, never let a dead scorer read as zero hops.
  set +e
  python3 -B "$ROOT/tests/score_hops.py" "$ROOT/evals/hops" >"$TMP/hops.out" 2>"$TMP/hops.err"
  local rc=$?
  set -e
  local expected scored=0
  expected="$(find "$ROOT/evals/hops" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
  while IFS= read -r line; do
    [[ "$line" =~ ^HOPS ]] && continue
    [[ -z "$line" ]] && continue
    scored=$((scored + 1))
    name="$(echo "$line" | awk '{print $2}')"
    if [[ "$line" =~ ^[[:space:]]*PASS ]]; then pass "hop:$name"; else fail "hop:$name"; echo "       $line"; fi
  done < "$TMP/hops.out"
  if [[ "$rc" -ne 0 && "$scored" -eq 0 ]]; then
    fail "hop-scorer (exit $rc, scored 0 of $expected fixtures)"; sed 's/^/       /' "$TMP/hops.err"
  elif [[ "$scored" -lt "$expected" ]]; then
    fail "hop-scorer (scored $scored of $expected fixtures)"
  else
    pass "hop-scorer ($scored/$expected fixtures)"
  fi

  local out rc2
  # Against a fixture, never against $ROOT: a product that reaches CLEAN 10 + READY 11 must still farm n/n.
  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/no-prr-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -ne 0 ]] && echo "$out" | grep -q REFUSED; then pass "merge-refused-without-prr"; else fail "merge-refused-without-prr (rc=$rc2)"; echo "$out"; fi

  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/ready-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -eq 0 ]] && echo "$out" | grep -q ALLOWED; then pass "merge-allowed-when-ready"; else fail "merge-allowed-when-ready (rc=$rc2)"; echo "$out"; fi

  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/dirty-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -ne 0 ]] && echo "$out" | grep -q REFUSED; then pass "merge-refused-when-dirty"; else fail "merge-refused-when-dirty (rc=$rc2)"; echo "$out"; fi

  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/dsharp-red-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -ne 0 ]] && echo "$out" | grep -q 'D# RED'; then pass "merge-refused-when-dsharp-red"; else fail "merge-refused-when-dsharp-red (rc=$rc2)"; echo "$out"; fi

  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/theater-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -ne 0 ]] && echo "$out" | grep -q 'D# THEATER'; then pass "merge-refused-when-theater"; else fail "merge-refused-when-theater (rc=$rc2)"; echo "$out"; fi

  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/prose-clean-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -ne 0 ]] && echo "$out" | grep -q 'AUDIT 0/1'; then pass "merge-refused-when-audit-is-prose"; else fail "merge-refused-when-audit-is-prose (rc=$rc2)"; echo "$out"; fi

  set +e; out="$(BARBAR_ROOT="$ROOT/evals/fixtures/unsigned-ready-product" bash "$ROOT/tests/barbar.sh" gate 2>&1)"; rc2=$?; set -e
  if [[ "$rc2" -ne 0 ]] && echo "$out" | grep -q 'human-signed inside <EDIT> (=0)'; then pass "merge-refused-when-ready-unsigned"; else fail "merge-refused-when-ready-unsigned (rc=$rc2)"; echo "$out"; fi

  echo
  if [[ -n "${deferred:-}" ]]; then
    echo "BARBAR $k/$n (fast: $deferred deferred to CI — this is not a full farm)"
  else
    echo "BARBAR $k/$n"
  fi
  if [[ "$k" -eq "$n" && "$n" -gt 0 ]]; then return 0; fi
  echo "not n/n — do not /barbar merge."
  return 1
}

# shellcheck disable=SC2209  # t103: BDD_LOG_SRC=test is a value ("test"), not the test command
case "$cmd" in
  run)  BDD_LOG_SRC=test run_farm || exit 1; exit 0 ;;   # t103: the farm's suites are tests; merge_gate keeps the caller's source
  gate) merge_gate; exit $? ;;          # gate only — used by the farm's own fixtures
  merge)
    # The merge gate is the last bar before main and always runs the full farm. Honouring CASCADE_FAST
    # here would turn a convenience for pushes into a way to merge with the pack's own layers unchecked.
    unset CASCADE_FAST
    # t127: what the regression suite and the audit cost, before the verdict (advisory: no gate reads it)
    # (inside an `if` condition, so a helper that fails cannot stop the gate under set -e)
    if [[ -f "$ROOT/tests/lib/suite_cost.py" ]] && python3 -B "$ROOT/tests/lib/suite_cost.py" "$GATE_ROOT" 2>/dev/null; then :; fi
    if ! BDD_LOG_SRC=test run_farm >"$TMP/farm.out" 2>&1; then
      if [[ -f "$ROOT/tests/lib/selective.py" && -f "$TMP/enf.out" ]]; then
        if python3 -B "$ROOT/tests/lib/selective.py" check-merge-miss --root "$GATE_ROOT" --enf-log "$TMP/enf.out"; then :; fi
      fi
      tail -3 "$TMP/farm.out"
      echo "BARBAR merge REFUSED: farm is not n/n. Fix the farm; do not write product code to fix it."
      exit 2
    fi
    tail -1 "$TMP/farm.out"
    merge_gate; exit $? ;;
  *) echo "usage: tests/barbar.sh [run|merge|gate]" >&2; exit 64 ;;
esac
