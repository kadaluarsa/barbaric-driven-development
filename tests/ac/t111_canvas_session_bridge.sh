#!/usr/bin/env bash
# Frozen acceptance tests for 05b t111-canvas-session-bridge (C0: AC-13–AC-16).
#   AC1  (AC-13) capability discovery alone never enables automatic dispatch; Claude Code adapter is visibly
#        unavailable; CodexAppServerAdapter binds exclusively to canonical repo + explicit session, verifies
#        hooks & auth, and refuses --bare / approval-bypass flags or implicit most-recent session selection.
#   AC2  (AC-14) state machine: zero model calls when queue is empty; idle round-trip queued->received->
#        investigating->answered in same thread_id; busy queues without mid-turn interrupt; paused / HALT /
#        awaiting_signature block dispatch; CURRENT_HOP NONE allows read-only feedback without changing hop.
#   AC3  (AC-15) crash recovery & idempotency: pre-enqueue reconcile; crash after send before ack recovers when
#        native thread/turns/list holds batch/turn, else marks delivery_uncertain and stops auto-dispatch; crash
#        after ack before reply deduplicates reply; duplicate client_request_id returns same id, mismatch conflicts.
#   AC4  (AC-16) batching within 300ms / 2s preserves per-question replies; mixed context never batches and marks
#        stale branch/hop/slice as needs_rebase; queue cap 100 & 64 KiB body cap; budget exhaustion interrupts
#        and blocks without auto-retry; auth expiry blocks cleanly; cancel undispatched vs in-flight.
#   AC5  core BDD isolation & D1: core BDD scripts work without canvas/; D1 prompt hook budget stays green.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_HUMAN BDD_HOOK_HOST PLUGIN_ROOT CLAUDE_PLUGIN_ROOT

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
counts() {
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["turn_start_calls"], d["interrupt_calls"])' "$FAKE_CODEX_STATE"
}
tick() {
  sleep 0.31
  python3 -m canvas tick "$@"
}
# Patch wall-clock time in the CLI process only. Transport deadlines still use real monotonic time.
canvas_at() {
  local timestamp="$1"; shift
  python3 - "$timestamp" "$@" <<'PY'
import runpy, sys, time
now = float(sys.argv.pop(1))
time.time = lambda: now
time.time_ns = lambda: round(now * 1_000_000_000)
runpy.run_module("canvas", run_name="__main__", alter_sys=True)
PY
}

# Put fake codex on PATH (tests never depend on external auth or network)
BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/codex" <<SH
#!/usr/bin/env bash
exec python3 -B "$ROOT/tests/fixtures/t111/fake_codex.py" "\$@"
SH
chmod +x "$BIN/codex"
export PATH="$BIN:$PATH"

mkrepo() {
  local d="$1"
  mkdir -p "$d/docs/cascade" "$d/.cascade" "$d/hooks"
  git -C "$d" init -q -b main
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$d/docs/cascade/hop-state.md"
  printf '# Envelope\n' > "$d/docs/cascade/envelope.md"
  printf '{}\n' > "$d/hooks/hooks.json"
  git -C "$d" add -A
  git -C "$d" commit -qm init
}

# ---------- AC1: capability discovery vs live probe, exclusive binding, unsupported host, hooks/auth ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
export FAKE_CODEX_STATE="$TMP/state1.json"
export FAKE_CODEX_MODE="normal"

# 1a. Unsupported host (claude-code) is visibly unavailable and start/connect fail nonzero
out_cc="$(python3 -m canvas probe --repo "$R1" --host claude-code 2>&1)"; rc_cc=$?
[[ "$rc_cc" -ne 0 ]] || { ok=0; echo "  claude-code probe unexpectedly exited 0"; }
grep -qi 'unavailable' <<<"$out_cc" || { ok=0; echo "  claude-code probe missing unavailable status: $out_cc"; }
python3 -m canvas start --repo "$R1" --host claude-code >/dev/null 2>&1 && { ok=0; echo "  claude-code start succeeded"; }
old_out="$(FAKE_CODEX_VERSION="0.45.0" python3 -m canvas probe --repo "$R1" --host codex 2>&1)"; old_rc=$?
[[ "$old_rc" -ne 0 && "$old_out" == *unavailable* ]] || { ok=0; echo "  legacy Codex was not refused: $old_out"; }

# 1b. Capability discovery alone (without --live) does NOT enable automatic connected start
cap_out="$(python3 -m canvas probe --repo "$R1" --host codex 2>&1)"; rc_cap=$?
[[ "$rc_cap" -eq 0 ]] || { ok=0; echo "  codex capability probe failed: $cap_out"; }
python3 - "$cap_out" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d.get("capabilities_ok") is True, d
assert d.get("live_verified") is False, d
PY
python3 -m canvas start --repo "$R1" --host codex >/dev/null 2>&1 && { ok=0; echo "  start succeeded before live probe"; }

# 1c. Live probe with missing BDD hooks fails closed
FAKE_CODEX_MODE="no_hooks" python3 -m canvas probe --repo "$R1" --host codex --live >/dev/null 2>&1 \
  && { ok=0; echo "  live probe passed with missing BDD hooks"; }

# 1d. Real live probe succeeds and enables start; connect refuses implicit/missing session ID and second writer
live_out="$(FAKE_CODEX_MODE="normal" python3 -m canvas probe --repo "$R1" --host codex --live 2>&1)"; rc_live=$?
[[ "$rc_live" -eq 0 ]] || { ok=0; echo "  codex live probe failed: $live_out"; }
start_out="$(python3 -m canvas start --repo "$R1" --host codex 2>&1)"; rc_start=$?
[[ "$rc_start" -eq 0 ]] || { ok=0; echo "  codex start failed after live probe: $start_out"; }
session_id="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["session_id"])' "$start_out")"
reattach="$(python3 -m canvas connect --repo "$R1" --host codex --session "$session_id")"
python3 - "$reattach" "$session_id" <<'PY' || ok=0
import json, sys
assert json.loads(sys.argv[1])["session_id"] == sys.argv[2]
PY
# Second start on same repo while bound must refuse (exclusive ownership)
python3 -m canvas start --repo "$R1" --host codex >/dev/null 2>&1 && { ok=0; echo "  second start on bound repo was allowed"; }
# Connect without explicit --session or unknown session must fail
python3 -m canvas connect --repo "$R1" --host codex >/dev/null 2>&1 && { ok=0; echo "  connect without --session succeeded"; }
python3 -m canvas connect --repo "$R1" --host codex --session thr_missing >/dev/null 2>&1 && { ok=0; echo "  connect to unknown session succeeded"; }
python3 - "$R1" "$session_id" <<'PY' || ok=0
import fcntl, pathlib, subprocess, sys
repo, session = sys.argv[1:]
with (pathlib.Path(repo) / ".cascade/canvas/bridge.lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    result = subprocess.run(
        [sys.executable, "-m", "canvas", "connect", "--repo", repo, "--host", "codex", "--session", session],
        capture_output=True, timeout=3,
    )
    assert result.returncode != 0 and b"busy" in result.stdout + result.stderr, result
PY
R1F="$TMP/r1foreign"; mkrepo "$R1F"
python3 -m canvas probe --repo "$R1F" --host codex --live >/dev/null
if python3 -m canvas connect --repo "$R1F" --host codex --session "$session_id" >/dev/null 2>&1; then
  ok=0; echo "  foreign session was allowed"
fi
# Adapter never sends --bare or bypass flags (asserted directly on argv).
python3 - "$ROOT" <<'PY' || ok=0
import sys
from canvas.adapters.codex import CodexAppServerAdapter
cmd = CodexAppServerAdapter().command()
assert "--bare" not in cmd and "--yolo" not in cmd and "--dangerously-bypass-approvals-and-sandbox" not in cmd, cmd
PY
t AC1 "$ok" "capability discovery alone never enables start; claude-code visibly unavailable; missing hooks fail probe; live probe enables exclusive binding; implicit session and bypass flags refused"

# ---------- AC2: state machine (empty->0 calls, idle round-trip, busy, paused, HALT, awaiting_signature, NONE) ----------
ok=1
R2="$TMP/r2"; mkrepo "$R2"
export FAKE_CODEX_STATE="$TMP/state2.json"
export FAKE_CODEX_MODE="normal"
python3 -m canvas probe --repo "$R2" --host codex --live >/dev/null
s2="$(python3 -m canvas start --repo "$R2" --host codex)"
# Live probe ran 1 turn; record turn_start_calls baseline
base_calls="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"

# 2a. Empty queue tick/status makes ZERO model calls
python3 -m canvas status --repo "$R2" >/dev/null
python3 -m canvas tick --repo "$R2" >/dev/null
after_empty="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
[[ "$after_empty" -eq "$base_calls" ]] || { ok=0; echo "  empty queue made model calls ($base_calls -> $after_empty)"; }

# 2b. Idle submit + tick reaches answered in the bound thread
sub_out="$(python3 -m canvas submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'Why this guard?' --request-id req1)"
tick_out="$(tick --repo "$R2")"
python3 - "$sub_out" "$tick_out" "$s2" <<'PY' || ok=0
import json, sys
sub = json.loads(sys.argv[1])
tick = json.loads(sys.argv[2])
start = json.loads(sys.argv[3])
assert sub["status"] == "queued", sub
assert tick["dispatched"] is True, tick
assert tick["session_id"] == start["session_id"], (tick, start)
assert tick["results"][0]["status"] == "answered", tick
assert "answer on " + start["session_id"] in tick["results"][0]["reply"], tick
PY

# 2c. Paused blocks dispatch; resume allows dispatch
python3 -m canvas pause --repo "$R2" >/dev/null
sub_p="$(python3 -m canvas submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'While paused' --request-id req_p)"
paused_counts="$(counts)"
tick_p="$(tick --repo "$R2")"
[[ "$(counts)" == "$paused_counts" ]] || { ok=0; echo "  pause made native turn or interrupt call"; }
calls_before_resume="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
python3 - "$tick_p" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is False and d["reason"] == "paused", d
PY
python3 -m canvas resume --repo "$R2" >/dev/null
tick_r="$(tick --repo "$R2")"
calls_after_resume="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
[[ "$calls_after_resume" -gt "$calls_before_resume" ]] || { ok=0; echo "  resume did not dispatch queued message"; }
python3 - "$tick_r" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is True and d["results"][0]["status"] == "answered", d
PY

# 2d. Busy keeps message queued without steering/interrupting
python3 -m canvas submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'During busy' --request-id req_busy >/dev/null
busy_counts="$(counts)"
tick_busy="$(FAKE_CODEX_MODE="busy" tick --repo "$R2")"
[[ "$(counts)" == "$busy_counts" ]] || { ok=0; echo "  busy made native turn or interrupt call"; }
python3 - "$tick_busy" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is False and d["reason"] == "busy", d
PY
# Once host is idle again, queued message dispatches
tick_after_busy="$(tick --repo "$R2")"
python3 - "$tick_after_busy" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is True and d["results"][0]["status"] == "answered", d
PY

# 2e. BDD signature blocker exists before dispatch.
python3 -m canvas submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'approved' --request-id req_sign >/dev/null
pending_hash="$(printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' | shasum -a 256 | cut -d ' ' -f 1)"
printf '%s %s\n' "$pending_hash" 'docs/cascade/hop-state.md' > "$R2/.git/cascade-sign-pending"
sign_counts="$(counts)"
tick_sign="$(tick --repo "$R2")"
[[ "$(counts)" == "$sign_counts" ]] || { ok=0; echo "  pending BDD signature made a native call"; }
python3 - "$tick_sign" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is False and d["reason"] == "awaiting_signature", d
PY

# 2f. BDD HALT blocks dispatch and never clears HALT
mv "$R2/.git/cascade-sign-pending" "$TMP/resolved-signature"
printf '2026-11-26T00:00:00Z  stop_guard  HALT    AUTOPILOT HALT: gate failed\n' >> "$R2/.cascade/decisions.log"
python3 -m canvas submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'During halt' --request-id req_halt >/dev/null
halt_counts="$(counts)"
tick_halt="$(tick --repo "$R2")"
[[ "$(counts)" == "$halt_counts" ]] || { ok=0; echo "  HALT made a native call"; }
python3 - "$tick_halt" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is False and d["reason"] == "halted", d
PY

# 2g. CURRENT_HOP: NONE allows read-only answer and never modifies hop-state.md
R2N="$TMP/r2n"; mkrepo "$R2N"
printf 'CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$R2N/docs/cascade/hop-state.md"
git -C "$R2N" add -A && git -C "$R2N" commit -qm none
hs_before="$(shasum -a 256 "$R2N/docs/cascade/hop-state.md")"
export FAKE_CODEX_STATE="$TMP/state2n.json"
python3 -m canvas probe --repo "$R2N" --host codex --live >/dev/null
python3 -m canvas start --repo "$R2N" --host codex >/dev/null
python3 -m canvas submit --repo "$R2N" --slice s1 --thread t1 --anchor n1 --body 'approved' --request-id req_none >/dev/null
tick_none="$(tick --repo "$R2N")"
hs_after="$(shasum -a 256 "$R2N/docs/cascade/hop-state.md")"
[[ "$hs_before" == "$hs_after" ]] || { ok=0; echo "  hop-state.md mutated during NONE feedback"; }
python3 - "$tick_none" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is True and d["results"][0]["status"] == "answered", d
PY
[[ ! -e "$R2N/.git/cascade-human-ok" ]] || { ok=0; echo "  feedback created a signature"; }

# 2h. A native server request on a feedback turn is identified and left to a human.
python3 -m canvas submit --repo "$R2N" --slice s1 --thread t1 --anchor n1 --body 'Review tool use' --request-id req_app >/dev/null
tick_app="$(FAKE_CODEX_MODE="awaiting_approval" tick --repo "$R2N")"
python3 - "$tick_app" "$FAKE_CODEX_STATE" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
state = json.load(open(sys.argv[2]))
assert d["state"] == "waiting_blocked" and d["reason"] == "native_approval", d
assert d["approval_request_id"], d
assert state.get("approval_response_calls", 0) == 0, state
PY
t AC2 "$ok" "empty queue makes 0 calls; idle/busy/paused/awaiting_approval/HALT/NONE state machine enforces guards without mutating hop-state"

# ---------- AC3: crash recovery & idempotency ----------
ok=1
R3="$TMP/r3"; mkrepo "$R3"
export FAKE_CODEX_STATE="$TMP/state3.json"
export FAKE_CODEX_MODE="normal"
python3 -m canvas probe --repo "$R3" --host codex --live >/dev/null
python3 -m canvas start --repo "$R3" --host codex >/dev/null

# 3a. Idempotency: duplicate client_request_id returns same message_id; different body fails conflict
s_a="$(python3 -m canvas submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Same body' --request-id dup1)"
s_b="$(python3 -m canvas submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Same body' --request-id dup1)"
python3 - "$s_a" "$s_b" <<'PY' || ok=0
import json, sys
a, b = json.loads(sys.argv[1]), json.loads(sys.argv[2])
assert a["message_id"] == b["message_id"], (a, b)
PY
python3 -m canvas submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Different body' --request-id dup1 >/dev/null 2>&1 \
  && { ok=0; echo "  idempotency key reuse with different payload was not rejected"; }
# Clear dup1 first
tick --repo "$R3" >/dev/null

# 3b. Crash before enqueue: persisted message without outbox row reconciles to queued and dispatches once
submit_enq="$(python3 -m canvas submit --repo "$R3" --slice s1 --thread t_c1 --anchor a1 --body 'Crash before enqueue' --request-id crash_enq_1)"
python3 - "$R3" "$submit_enq" <<'PY' || ok=0
import json, pathlib, sqlite3, sys
mid = json.loads(sys.argv[2])["message_id"]
with sqlite3.connect(pathlib.Path(sys.argv[1]) / ".cascade/canvas/bridge.db") as db:
    assert db.execute("DELETE FROM outbox WHERE message_id = ?", (mid,)).rowcount == 1
PY
before_enq="$(counts)"
rec_enq="$(python3 -m canvas reconcile --repo "$R3")"
tick_enq="$(tick --repo "$R3")"
repeat_enq="$(tick --repo "$R3")"
python3 - "$rec_enq" "$tick_enq" "$repeat_enq" "$submit_enq" "$before_enq" "$(counts)" <<'PY' || ok=0
import json, sys
rec, tick, repeat, submit = map(json.loads, sys.argv[1:5])
before, after = [tuple(map(int, value.split())) for value in sys.argv[5:]]
assert rec["reconciled_unenqueued"] == 1, rec
assert [(r["message_id"], r["status"]) for r in tick["results"]] == [(submit["message_id"], "answered")], tick
assert repeat["dispatched"] is False, repeat
assert after == (before[0] + 1, before[1]), (before, after)
PY

# 3c. Crash after send before ack when native host DID record the turn -> reconciles with NO duplicate turn
python3 -m canvas submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Crash found' --request-id crash_found >/dev/null
calls_pre="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
FAKE_CODEX_MODE="crash_before_ack_found" tick --repo "$R3" >/dev/null 2>&1 || true
rec_found="$(FAKE_CODEX_MODE="normal" python3 -m canvas reconcile --repo "$R3")"
calls_post="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
[[ "$calls_post" -eq $((calls_pre + 1)) ]] || { ok=0; echo "  reconcile duplicated turn ($calls_pre -> $calls_post)"; }
python3 - "$rec_found" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert any(x["status"] == "answered" for x in d["reconciled"]), d
PY

# 3d. Missing and ambiguous native history both block a subsequent queued request.
for scenario in missing ambiguous; do
  R3U="$TMP/r3-$scenario"; mkrepo "$R3U"
  export FAKE_CODEX_STATE="$TMP/state3-$scenario.json"
  python3 -m canvas probe --repo "$R3U" --host codex --live >/dev/null
  python3 -m canvas start --repo "$R3U" --host codex >/dev/null
  python3 -m canvas submit --repo "$R3U" --slice s1 --thread t1 --anchor n1 --body 'Crash' --request-id crash >/dev/null
  before_uncertain="$(counts)"
  FAKE_CODEX_MODE="crash_before_ack_$scenario" tick --repo "$R3U" >/dev/null 2>&1 || true
  rec_uncertain="$(python3 -m canvas reconcile --repo "$R3U")"
  python3 -m canvas submit --repo "$R3U" --slice s1 --thread t1 --anchor n2 --body 'Next' --request-id next >/dev/null
  tick_after_uncertain="$(tick --repo "$R3U")"
  python3 - "$rec_uncertain" "$tick_after_uncertain" "$before_uncertain" "$(counts)" <<'PY' || ok=0
import json, sys
r = json.loads(sys.argv[1])
t_out = json.loads(sys.argv[2])
before, after = [tuple(map(int, value.split())) for value in sys.argv[3:]]
assert any(x["status"] == "delivery_uncertain" for x in r["reconciled"]), r
assert t_out["dispatched"] is False and t_out["reason"] == "delivery_uncertain", t_out
assert after == (before[0] + 1, before[1]), (before, after)
PY
done

# 3e. Crash after ack before final reply persistence -> recovers reply once
R3B="$TMP/r3b"; mkrepo "$R3B"
export FAKE_CODEX_STATE="$TMP/state3b.json"
python3 -m canvas probe --repo "$R3B" --host codex --live >/dev/null
python3 -m canvas start --repo "$R3B" --host codex >/dev/null
submit_ack="$(python3 -m canvas submit --repo "$R3B" --slice s1 --thread t1 --anchor n1 --body 'Crash after ack' --request-id crash_ack)"
FAKE_CODEX_MODE="crash_after_ack_before_reply" tick --repo "$R3B" >/dev/null 2>&1 || true
rec_ack="$(FAKE_CODEX_MODE="normal" python3 -m canvas reconcile --repo "$R3B")"
after_ack="$(counts)"
python3 -m canvas reconcile --repo "$R3B" >/dev/null || ok=0
[[ "$(counts)" == "$after_ack" ]] || { ok=0; echo "  repeat reconcile made a native call"; }
python3 - "$rec_ack" "$submit_ack" "$R3B" <<'PY' || ok=0
import json, pathlib, sqlite3, sys
d = json.loads(sys.argv[1])
mid = json.loads(sys.argv[2])["message_id"]
assert any(x["message_id"] == mid and x["status"] == "answered" and "recovered reply" in x["reply"] for x in d["reconciled"]), d
with sqlite3.connect(pathlib.Path(sys.argv[3]) / ".cascade/canvas/bridge.db") as db:
    assert db.execute("SELECT count(*) FROM replies WHERE message_id = ?", (mid,)).fetchone() == (1,)
PY
t AC3 "$ok" "crash recovery reconciles pre-enqueue, post-send found, post-send missing (delivery_uncertain without blind resend), post-ack reply, and idempotency conflicts"

# ---------- AC4: batching, mixed context, needs_rebase, budget, overflow, auth expiry, cancel ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
export FAKE_CODEX_STATE="$TMP/state4.json"
export FAKE_CODEX_MODE="normal"
python3 -m canvas probe --repo "$R4" --host codex --live >/dev/null
python3 -m canvas start --repo "$R4" --host codex >/dev/null

# 4a. Batching compatible questions preserves per-question replies in 1 turn
c_before="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
epoch="$(date +%s)"
b1="$(canvas_at "$epoch.000" submit --repo "$R4" --slice s1 --thread t1 --anchor a1 --body 'Q1' --request-id bq1)"
b2="$(canvas_at "$epoch.200" submit --repo "$R4" --slice s1 --thread t2 --anchor a2 --body 'Q2' --request-id bq2)"
before_window="$(canvas_at "$epoch.499" tick --repo "$R4")"
batch_tick="$(canvas_at "$epoch.501" tick --repo "$R4")"
c_after="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["turn_start_calls"])' "$FAKE_CODEX_STATE")"
[[ "$c_after" -eq $((c_before + 1)) ]] || { ok=0; echo "  compatible questions did not share 1 batch turn ($c_before -> $c_after)"; }
python3 - "$batch_tick" "$before_window" "$b1" "$b2" <<'PY' || ok=0
import json, sys
d, before, first, second = map(json.loads, sys.argv[1:])
assert before["dispatched"] is False and before["reason"] == "batch_wait", before
assert {r["message_id"] for r in d["results"]} == {first["message_id"], second["message_id"]}, d
assert len(d["results"]) == 2, d
assert all(r["status"] == "answered" and r["reply"].endswith("for " + r["message_id"]) for r in d["results"]), d
PY

# Continuous arrivals keep the 300 ms window open, but the first item gets served by 2 s.
epoch=$((epoch + 10))
canvas_at "$epoch.000" submit --repo "$R4" --slice s1 --thread t1 --anchor a1 --body 'First' --request-id max0 >/dev/null
for offset in 250 500 750; do
  canvas_at "$epoch.$offset" submit --repo "$R4" --slice s1 --thread t1 --anchor a1 --body 'Next' --request-id "max0-$offset" >/dev/null
done
epoch=$((epoch + 1))
for offset in 000 250 500 750; do
  canvas_at "$epoch.$offset" submit --repo "$R4" --slice s1 --thread t1 --anchor a1 --body 'Next' --request-id "max1-$offset" >/dev/null
done
max_wait="$(canvas_at "$epoch.999" tick --repo "$R4")"
max_tick="$(canvas_at "$((epoch + 1)).001" tick --repo "$R4")"
python3 - "$max_wait" "$max_tick" <<'PY' || ok=0
import json, sys
wait, tick = map(json.loads, sys.argv[1:])
assert wait["dispatched"] is False and wait["reason"] == "batch_wait", wait
assert tick["dispatched"] is True and len(tick["results"]) == 8, tick
PY

# 4b. Simultaneous mixed contexts cannot share a batch.
python3 -m canvas submit --repo "$R4" --slice s1 --thread t3 --anchor a3 --body 'Before branch' --request-id reb1 >/dev/null
git -C "$R4" checkout -qb other-branch
new_branch="$(python3 -m canvas submit --repo "$R4" --slice s1 --thread t3 --anchor a3 --body 'New branch' --request-id reb2)"
tick_reb="$(tick --repo "$R4")"
python3 - "$tick_reb" "$new_branch" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is True and d["needs_rebase"] == 1, d
assert [r["message_id"] for r in d["results"]] == [json.loads(sys.argv[2])["message_id"]], d
PY
git -C "$R4" checkout -q main

# 4c. Budget exhaustion calls turn/interrupt and marks budget_exhausted without auto-retry
python3 -m canvas submit --repo "$R4" --slice s1 --thread t4 --anchor a4 --body 'Slow turn' --request-id bud1 >/dev/null
before_budget="$(counts)"
tick_bud="$(FAKE_CODEX_MODE="slow_budget" tick --repo "$R4" --budget-seconds 0.3)"
python3 -m canvas submit --repo "$R4" --slice s1 --thread t4 --anchor a4 --body 'After budget' --request-id bud2 >/dev/null
after_budget="$(tick --repo "$R4")"
python3 - "$tick_bud" "$after_budget" "$FAKE_CODEX_STATE" "$before_budget" "$(counts)" <<'PY' || ok=0
import json, sys
d, later = map(json.loads, sys.argv[1:3])
state = json.load(open(sys.argv[3]))
before, after = [tuple(map(int, value.split())) for value in sys.argv[4:]]
assert d["state"] == "waiting_blocked" and d["reason"] == "budget_exhausted", d
assert later["dispatched"] is False and later["reason"] == "budget_exhausted", later
assert after == (before[0] + 1, before[1] + 1), (before, after)
assert state["turns"][d["turn_id"]]["status"] == "interrupted", state
PY

# 4d. Auth expiry blocks cleanly without permission weakening
R4A="$TMP/r4a"; mkrepo "$R4A"
export FAKE_CODEX_STATE="$TMP/state4a.json"
python3 -m canvas probe --repo "$R4A" --host codex --live >/dev/null
python3 -m canvas start --repo "$R4A" --host codex >/dev/null
python3 -m canvas submit --repo "$R4A" --slice s1 --thread t5 --anchor a5 --body 'Auth check' --request-id auth1 >/dev/null
before_auth="$(counts)"
tick_auth="$(FAKE_CODEX_MODE="auth_expired" tick --repo "$R4A")"
[[ "$(counts)" == "$before_auth" ]] || { ok=0; echo "  expired auth made a native call"; }
python3 - "$tick_auth" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["state"] == "waiting_blocked" and d["reason"] == "auth_expired", d
PY

# 4e. Cancellation of undispatched message cancels immediately (0 turn calls)
c_sub="$(python3 -m canvas submit --repo "$R4A" --slice s1 --thread t6 --anchor a6 --body 'Cancel me' --request-id can1)"
cid="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["message_id"])' "$c_sub")"
before_cancel="$(counts)"
can_out="$(python3 -m canvas cancel --repo "$R4A" --message "$cid")"
[[ "$(counts)" == "$before_cancel" ]] || { ok=0; echo "  queued cancel made native calls"; }
python3 - "$can_out" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "cancelled", d
PY

# Active owner makes a single native stop and confirms the terminal event.
R4C="$TMP/r4c"; mkrepo "$R4C"
export FAKE_CODEX_STATE="$TMP/state4c.json"
python3 -m canvas probe --repo "$R4C" --host codex --live >/dev/null
python3 -m canvas start --repo "$R4C" --host codex >/dev/null
active_sub="$(python3 -m canvas submit --repo "$R4C" --slice s1 --thread t6 --anchor a6 --body 'Cancel active' --request-id active)"
active_id="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["message_id"])' "$active_sub")"
before_active="$(counts)"
FAKE_CODEX_MODE="slow_budget" tick --repo "$R4C" --budget-seconds 5 >"$TMP/cancel-tick.json" &
active_pid=$!
python3 - "$FAKE_CODEX_STATE" <<'PY' || ok=0
import json, sys, time
deadline = time.monotonic() + 3
while time.monotonic() < deadline:
    with open(sys.argv[1]) as file:
        if any(turn["status"] == "inProgress" for turn in json.load(file)["turns"].values()):
            break
    time.sleep(0.025)
else:
    raise AssertionError("no native active turn")
PY
python3 -m canvas cancel --repo "$R4C" --message "$active_id" >/dev/null || ok=0
wait "$active_pid" || ok=0
python3 - "$TMP/cancel-tick.json" "$active_id" "$FAKE_CODEX_STATE" "$before_active" "$(counts)" <<'PY' || ok=0
import json, sys
with open(sys.argv[1]) as file:
    tick = json.load(file)
state = json.load(open(sys.argv[3]))
before, after = [tuple(map(int, value.split())) for value in sys.argv[4:]]
assert [(r["message_id"], r["status"]) for r in tick["results"]] == [(sys.argv[2], "cancelled")], tick
assert after == (before[0] + 1, before[1] + 1), (before, after)
assert state["turns"][tick["turn_id"]]["status"] == "interrupted", state
PY

# 4f. Queue cap (100 outstanding per slice) and body cap (64 KiB)
R4Q="$TMP/r4q"; mkrepo "$R4Q"
export FAKE_CODEX_STATE="$TMP/state4q.json"
python3 -m canvas probe --repo "$R4Q" --host codex --live >/dev/null
python3 -m canvas start --repo "$R4Q" --host codex >/dev/null
python3 - "$R4Q" <<'PY' || ok=0
import sys
from pathlib import Path
from canvas.queue import FeedbackQueue, QueueOverflowError, PayloadTooLargeError
q = FeedbackQueue(Path(sys.argv[1]) / ".cascade" / "canvas" / "bridge.db")
ctx = {"repo_id": "r", "branch": "main", "hop": "GENERATE", "stage": "05b", "slice": "s1"}
try:
    q.submit(slice_name="s1", thread_id="t", anchor_id="a", body="x" * 70000, client_request_id="big", context=ctx)
    raise AssertionError("oversize body allowed")
except PayloadTooLargeError:
    pass
for i in range(100):
    q.submit(slice_name="s1", thread_id="t", anchor_id="a", body=f"m{i}", client_request_id=f"q_{i}", context=ctx)
try:
    q.submit(slice_name="s1", thread_id="t", anchor_id="a", body="overflow", client_request_id="q_100", context=ctx)
    raise AssertionError("101st outstanding message allowed")
except QueueOverflowError:
    pass
PY
t AC4 "$ok" "batching preserves per-question replies; branch change marks needs_rebase; budget exhaustion interrupts; auth expiry blocks; cancel, 100-item cap, and 64 KiB cap enforced"

# ---------- AC5: core BDD isolation & D1 budget ----------
ok=1
R5="$TMP/r5-core"
git clone -q --shared "$ROOT" "$R5" || ok=0
git -C "$R5" sparse-checkout set --no-cone '/*' '!/canvas/' || ok=0
(
  unset PYTHONPATH
  cd "$R5" || exit 1
  [[ ! -d canvas ]] || exit 1
  python3 -B -c 'import importlib.util; assert importlib.util.find_spec("canvas") is None' || exit 1
  bash tests/handover.sh || exit 1
  bash tests/dsharp_strength.sh
) >"$TMP/core.log" 2>&1 || { ok=0; cat "$TMP/core.log"; }
tgt5="$TMP/r5-install"; mkrepo "$tgt5"
bash "$R5/install.sh" --no-plugin "$tgt5" >/dev/null 2>&1 || { ok=0; echo "  install.sh failed"; }
[[ ! -d "$tgt5/canvas" ]] || { ok=0; echo "  install.sh unexpectedly shipped canvas/ into core repo"; }
t AC5 "$ok" "core BDD and D1 prompt budget remain intact without requiring canvas/"

echo
[[ "$fail" -eq 0 ]] && echo "T111 AC all PASS" || echo "T111 AC FAILED"
exit "$fail"
