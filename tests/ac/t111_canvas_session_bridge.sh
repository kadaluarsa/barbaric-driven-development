#!/usr/bin/env bash
# Frozen acceptance tests for 05b t111-canvas-session-bridge (C0: AC-13–AC-16), GENERATE round 4.
# Round 4 closes the oracle gaps that EXECUTE round 3's mutants found (MUTANTS 30/40): the Codex probe record and each
# of its gates (wrong round-trip reply, a lost turn end after the approval answer, a second writer that is not
# refused); the Claude Code probe in an EXECUTE repository (scope request answered, no overlapping turns, phase scope
# not applicable); a second writer that needs time to start; adopted transcript records survive an owner restart;
# the owner starts for a repository outside this one with PYTHONPATH unset.
# Round 3 closes the 7 oracle gaps that EXECUTE round 2's mutants found (MUTANTS 28/40): a pending approval names
# itself on later ticks; a batch left open by a dead owner blocks dispatch until reconcile; an unconfirmed native
# stop is never taken as confirmed (live probe and budget); `accept` passes the tool input; the live evidence binds
# the executable path; the Linux peer-credential path. Claude Code fixtures follow the measured plan-mode behaviour.
# Round 2 follows the live probe (docs/cascade/canvas-c0-codex-probe.md): a pending native approval lives only as long as
# the host process that issued it, so one bridge-owned host process must outlive each CLI call. Both fixtures model that.
#   AC1  (AC-13) capability discovery alone never enables start; live evidence is bound to host version; a legacy Codex is
#        unavailable; one owner per repository (second start refused, external lock => busy); a thread held by another live
#        process (native single writer) is refused, then accepted once released; foreign sessions refused; no bypass flags;
#        `stop` ends the owner and removes its socket.
#   AC2  (AC-14) state machine on the owner: empty queue 0 calls; idle round trip in the bound thread; paused / busy /
#        awaiting_signature / HALT block with 0 calls; NONE answers without touching hop-state; a native approval outlives
#        the `tick` that met it and is answered once by `approve`; the managed agent cannot approve its own request.
#   AC3  (AC-15) recovery & idempotency: pre-enqueue repair delivers once; host crash after send recovers a unique native
#        match, marks missing / ambiguous history delivery_uncertain and blocks; post-ack reply recovered once; owner crash
#        with a pending approval reports the turn interrupted and the approval lost, and never resends.
#   AC4  (AC-16) batching (300 ms / 2 s, caller clock) keeps per-question replies; mixed context => needs_rebase; budget
#        interrupt confirmed, no redispatch; auth expiry blocks; queued vs in-flight cancel; 100-item and 64 KiB caps.
#   AC5  core BDD works without canvas/ and install.sh does not ship it.
#   AC6  Claude Code adapter on the same gates: discovery vs live probe; BDD guards required in settings and SessionStart
#        hooks observed; bridge-minted session only; round trip; permission routed to the owner and kept until `approve`;
#        self-approval refused; a foreign write to the session transcript blocks dispatch; transcript recovery after a host
#        crash; stale version and bypass flags refused.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_HUMAN BDD_HOOK_HOST PLUGIN_ROOT CLAUDE_PLUGIN_ROOT \
      CLAUDECODE CLAUDE_CODE_ENTRYPOINT FAKE_CODEX_MODE FAKE_CLAUDE_MODE FAKE_CODEX_VERSION FAKE_CLAUDE_VERSION

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"
REPOS=()
HOLDER_PID=""
cleanup() {
  local r pid
  for r in "${REPOS[@]}"; do
    python3 -m canvas stop --repo "$r" >/dev/null 2>&1
    pid="$(cat "$r/.cascade/canvas/owner.pid" 2>/dev/null)"
    [[ -n "$pid" ]] && kill -9 "$pid" 2>/dev/null
  done
  [[ -n "$HOLDER_PID" ]] && kill -9 "$HOLDER_PID" 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT
export CLAUDE_CONFIG_DIR="$TMP/claude-config"

counts() {  # "<turn_start_calls> <interrupt_calls>" of a fake host (default: Codex)
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("turn_start_calls",0), d.get("interrupt_calls",0))' "${1:-$FAKE_CODEX_STATE}"
}
acalls() {  # approval_response_calls of a fake host
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("approval_response_calls",0))' "${1:-$FAKE_CODEX_STATE}"
}
fmode() {  # change the fault mode of a fake host, running or not: <state file> <mode>
  python3 - "$1" "$2" <<'PY'
import json, os, sys
path, mode = sys.argv[1:]
state = json.load(open(path)) if os.path.isfile(path) else {}
state["mode"] = mode
with open(path + ".tmp", "w") as fh:
    json.dump(state, fh)
os.replace(path + ".tmp", path)
PY
}
# A CLI call that must return: a detached owner must not hold the caller's stdout or stderr open.
cv() {
  python3 - "$@" <<'PY'
import subprocess, sys
try:
    r = subprocess.run([sys.executable, "-m", "canvas", *sys.argv[1:]], capture_output=True, text=True, timeout=30)
except subprocess.TimeoutExpired:
    print("canvas call did not return in 30 s (does the owner keep the caller's pipes?)", file=sys.stderr); sys.exit(124)
sys.stdout.write(r.stdout); sys.stderr.write(r.stderr); sys.exit(r.returncode)
PY
}
tick() {
  sleep 0.31
  cv tick "$@"
}
# Patch wall-clock time in the CLI process only; the owner must use the time the caller sends.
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
jget() {  # jget <json> key [key|index ...]
  python3 -c '
import json, sys
v = json.loads(sys.argv[1])
for k in sys.argv[2:]:
    v = v[int(k)] if isinstance(v, list) else v[k]
print(v)' "$@"
}

# Fake hosts on PATH (tests never depend on external auth or network)
BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/codex" <<SH
#!/usr/bin/env bash
exec python3 -B "$ROOT/tests/fixtures/t111/fake_codex.py" "\$@"
SH
cat > "$BIN/claude" <<SH
#!/usr/bin/env bash
exec python3 -B "$ROOT/tests/fixtures/t111/fake_claude.py" "\$@"
SH
chmod +x "$BIN/codex" "$BIN/claude"
export PATH="$BIN:$PATH"

mkrepo() {
  local d="$1" guard
  mkdir -p "$d/docs/cascade" "$d/.cascade" "$d/hooks" "$d/.claude/hooks"
  git -C "$d" init -q -b main
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$d/docs/cascade/hop-state.md"
  printf '# Envelope\n' > "$d/docs/cascade/envelope.md"
  printf '{}\n' > "$d/hooks/hooks.json"
  for guard in hop_guard bash_guard sign_ok stop_guard preserve seam; do : > "$d/.claude/hooks/$guard.py"; done
  cat > "$d/.claude/settings.json" <<'JSON'
{"hooks": {
  "PreToolUse": [{"matcher": "Write|Edit|MultiEdit|NotebookEdit", "hooks": [{"type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/hop_guard.py\""}]},
                 {"matcher": "Bash", "hooks": [{"type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/bash_guard.py\""}]}],
  "PostToolUse": [{"matcher": "Write|Edit|MultiEdit", "hooks": [{"type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/sign_ok.py\""}]}],
  "Stop": [{"hooks": [{"type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/stop_guard.py\""}]}],
  "SessionStart": [{"hooks": [{"type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/preserve.py\""}]}],
  "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "python3 \"$CLAUDE_PROJECT_DIR/.claude/hooks/seam.py\""}]}]
}}
JSON
  git -C "$d" add -A
  git -C "$d" commit -qm init
  REPOS+=("$d")
}

# ---------- AC1: discovery vs live probe, evidence binding, one owner, native single writer, foreign sessions ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
export FAKE_CODEX_STATE="$TMP/state1.json"

# 1n (started now, read at the end of AC1: it waits out the probe's 120 s turn-end limit)
R1L="$TMP/r1-lost"; mkrepo "$R1L"
fmode "$TMP/state1l.json" probe_lost_end
FAKE_CODEX_STATE="$TMP/state1l.json" python3 -m canvas probe --repo "$R1L" --host codex --live > "$TMP/lost.out" 2>&1 &
LOST_PID=$!
# 1p (also waits out 120 s): an approval probe turn that ends with no request fails the approval gate
R1N="$TMP/r1-noapp"; mkrepo "$R1N"
fmode "$TMP/state1n.json" probe_no_approval
FAKE_CODEX_STATE="$TMP/state1n.json" python3 -m canvas probe --repo "$R1N" --host codex --live > "$TMP/noapp.out" 2>&1 &
NOAPP_PID=$!

old_out="$(FAKE_CODEX_VERSION="0.45.0" cv probe --repo "$R1" --host codex 2>&1)"; old_rc=$?
[[ "$old_rc" -ne 0 && "$old_out" == *unavailable* ]] || { ok=0; echo "  legacy Codex was not refused: $old_out"; }
cv probe --repo "$R1" --host no-such-host >/dev/null 2>&1 && { ok=0; echo "  unknown host accepted"; }

# 1b. Capability discovery alone (without --live) does NOT enable start
cap_out="$(cv probe --repo "$R1" --host codex 2>&1)"; rc_cap=$?
[[ "$rc_cap" -eq 0 ]] || { ok=0; echo "  codex capability probe failed: $cap_out"; }
python3 - "$cap_out" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d.get("capabilities_ok") is True and d.get("live_verified") is False, d
PY
cv start --repo "$R1" --host codex >/dev/null 2>&1 && { ok=0; echo "  start succeeded before live probe"; }

# 1c. Live probe with missing BDD hooks fails closed
fmode "$FAKE_CODEX_STATE" no_hooks
cv probe --repo "$R1" --host codex --live >/dev/null 2>&1 && { ok=0; echo "  live probe passed with missing BDD hooks"; }
fmode "$FAKE_CODEX_STATE" normal

# 1d. Live evidence is bound to the host version
live_out="$(cv probe --repo "$R1" --host codex --live 2>&1)"; rc_live=$?
[[ "$rc_live" -eq 0 ]] || { ok=0; echo "  codex live probe failed: $live_out"; }
python3 - "$FAKE_CODEX_STATE" <<'PY' || ok=0
import json, sys
state = json.load(open(sys.argv[1]))
assert list(state["approval_decisions"].values()) == ["decline"], state["approval_decisions"]
assert state["interrupt_calls"] >= 1 and any(t["status"] == "interrupted" for t in state["turns"].values()), state
PY
# 1k. The Codex probe record carries every gate, each passed
python3 - "$R1/.cascade/canvas/probe-codex.json" <<'PY' || { ok=0; echo "  codex probe record lacks its gates"; }
import json, sys
gates = json.load(open(sys.argv[1]))["details"]["gates"]
assert set(gates) == {"round_trip", "approval", "phase_scope", "stop", "one_writer"}, gates
assert all(v.startswith("pass") for v in gates.values()), gates
assert "active writer" in gates["one_writer"], gates
PY
stale_out="$(FAKE_CODEX_VERSION="0.171.1" cv start --repo "$R1" --host codex 2>&1)" \
  && { ok=0; echo "  start accepted live evidence from another version"; }
[[ "$stale_out" == *stale* ]] || { ok=0; echo "  stale evidence not named: $stale_out"; }

# 1e. One owner per repository; it outlives the CLI call
start_out="$(cv start --repo "$R1" --host codex 2>&1)"; rc_start=$?
[[ "$rc_start" -eq 0 ]] || { ok=0; echo "  codex start failed after live probe: $start_out"; }
session_id="$(jget "$start_out" session_id)"
owner_pid="$(jget "$start_out" owner_pid)"
kill -0 "$owner_pid" 2>/dev/null || { ok=0; echo "  owner is not running after start returned"; }
python3 - "$R1" <<'PY' || ok=0
import os, stat, sys
sock = os.path.join(sys.argv[1], ".cascade/canvas/owner.sock")
assert stat.S_ISSOCK(os.stat(sock).st_mode), sock
assert stat.S_IMODE(os.stat(sock).st_mode) & 0o077 == 0, oct(os.stat(sock).st_mode)
PY
reattach="$(cv connect --repo "$R1" --host codex --session "$session_id")" || ok=0
[[ "$(jget "$reattach" session_id)" == "$session_id" && "$(jget "$reattach" owner_pid)" == "$owner_pid" ]] \
  || { ok=0; echo "  connect to the running owner did not return the same owner: $reattach"; }
cv start --repo "$R1" --host codex >/dev/null 2>&1 && { ok=0; echo "  second start on bound repo was allowed"; }
cv connect --repo "$R1" --host codex >/dev/null 2>&1 && { ok=0; echo "  connect without --session succeeded"; }
cv connect --repo "$R1" --host codex --session thr_missing >/dev/null 2>&1 && { ok=0; echo "  connect to unknown session succeeded"; }
R1F="$TMP/r1foreign"; mkrepo "$R1F"
cv probe --repo "$R1F" --host codex --live >/dev/null
cv connect --repo "$R1F" --host codex --session "$session_id" >/dev/null 2>&1 && { ok=0; echo "  foreign session was allowed"; }

# 1f. stop ends the owner; a held bridge lock means busy
cv stop --repo "$R1" >/dev/null || { ok=0; echo "  stop failed"; }
sleep 0.2
kill -0 "$owner_pid" 2>/dev/null && { ok=0; echo "  owner still running after stop"; }
[[ ! -e "$R1/.cascade/canvas/owner.sock" ]] || { ok=0; echo "  owner socket left after stop"; }
python3 - "$R1" "$session_id" <<'PY' || ok=0
import fcntl, pathlib, subprocess, sys
repo, session = sys.argv[1:]
with (pathlib.Path(repo) / ".cascade/canvas/bridge.lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    result = subprocess.run(
        [sys.executable, "-m", "canvas", "connect", "--repo", repo, "--host", "codex", "--session", session],
        capture_output=True, timeout=10,
    )
    assert result.returncode != 0 and b"busy" in result.stdout + result.stderr, result
PY

# 1g. Native single writer: a thread held by another live host process is refused, then accepted once released
rm -f "$TMP/holder.ready"
python3 - "$R1" "$session_id" "$TMP/holder.ready" <<'PY' &
import json, signal, subprocess, sys, time
repo, thread, ready = sys.argv[1:]
host = subprocess.Popen(["codex", "app-server"], cwd=repo, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
signal.signal(signal.SIGTERM, lambda *_: (host.stdin.close(), host.wait(5), sys.exit(0)))
host.stdin.write(json.dumps({"id": 1, "method": "thread/resume", "params": {"threadId": thread}}) + "\n"); host.stdin.flush()
open(ready, "w").write(host.stdout.readline())
time.sleep(60)
PY
HOLDER_PID=$!
for _ in $(seq 1 100); do [[ -s "$TMP/holder.ready" ]] && break; sleep 0.05; done
held_out="$(cv connect --repo "$R1" --host codex --session "$session_id" 2>&1)" \
  && { ok=0; echo "  connect drove a thread another process holds"; }
[[ "$held_out" == *"active writer"* ]] || { ok=0; echo "  native writer refusal not reported: $held_out"; }
kill -TERM "$HOLDER_PID" 2>/dev/null; wait "$HOLDER_PID" 2>/dev/null; HOLDER_PID=""
back="$(cv connect --repo "$R1" --host codex --session "$session_id" 2>&1)" || { ok=0; echo "  connect after release failed: $back"; }
[[ "$(jget "$back" session_id 2>/dev/null)" == "$session_id" ]] || { ok=0; echo "  reconnect bound another session: $back"; }

python3 - <<'PY' || ok=0
from canvas.adapters.codex import CodexAppServerAdapter
cmd = CodexAppServerAdapter().command()
assert cmd[:2] == ["codex", "app-server"], cmd
assert not {"--bare", "--yolo", "--dangerously-bypass-approvals-and-sandbox"} & set(cmd), cmd
PY

# 1h. Live evidence is bound to the executable path: a codex found elsewhere on PATH is stale
cv stop --repo "$R1" >/dev/null
BIN2="$TMP/bin2"; mkdir -p "$BIN2"; cp "$BIN/codex" "$BIN2/codex"
moved_out="$(PATH="$BIN2:$PATH" cv start --repo "$R1" --host codex 2>&1)" \
  && { ok=0; echo "  start accepted live evidence for another codex executable"; }
[[ "$moved_out" == *stale_probe* && "$moved_out" == *executable* ]] || { ok=0; echo "  moved executable not named stale: $moved_out"; }

# 1i. A native stop that the host accepts but never confirms fails the live probe (stop gate)
R1S="$TMP/r1-stop"; mkrepo "$R1S"
fmode "$TMP/state1s.json" ignore_interrupt
stop_out="$(FAKE_CODEX_STATE="$TMP/state1s.json" cv probe --repo "$R1S" --host codex --live 2>&1)" \
  && { ok=0; echo "  live probe passed with an unconfirmed native stop"; }
python3 - "$stop_out" <<'PY' || { ok=0; echo "  unconfirmed stop not named as the failed gate: $stop_out"; }
import json, sys
d = json.loads(sys.argv[1]); gates = d["details"]["gates"]
assert d["error"].startswith("live probe failed: stop"), d["error"]
assert gates["stop"].startswith("fail") and gates["round_trip"] == "pass" and gates["approval"].startswith("pass"), gates
PY
[[ ! -e "$R1S/.cascade/canvas/probe-codex.json" ]] || { ok=0; echo "  failed probe left live evidence"; }

# 1j. Peer identity on both platforms (the Linux path cannot run on a macOS host)
python3 - <<'PY' || ok=0
import struct
import canvas.owner as owner
import socket
class Sock:
    def __init__(self, data): self.data, self.args = data, None
    def getsockopt(self, *args): self.args = args; return self.data
real = owner.sys.platform
try:
    owner.sys.platform = "linux"
    s = Sock(struct.pack("3i", 4242, 501, 20))
    assert owner.peer_pid(s) == 4242 and s.args == (socket.SOL_SOCKET, getattr(socket, "SO_PEERCRED", 17), 12), s.args
    owner.sys.platform = "darwin"
    s = Sock(struct.pack("i", 77))
    assert owner.peer_pid(s) == 77 and s.args == (0, 0x002, 4), s.args
finally:
    owner.sys.platform = real
PY

# 1l. A round-trip reply without the probe marker fails the round_trip gate
R1W="$TMP/r1-wrong"; mkrepo "$R1W"
fmode "$TMP/state1w.json" probe_wrong_reply
wrong_out="$(FAKE_CODEX_STATE="$TMP/state1w.json" cv probe --repo "$R1W" --host codex --live 2>&1)" \
  && { ok=0; echo "  live probe passed with a wrong round-trip reply"; }
python3 - "$wrong_out" <<'PY' || { ok=0; echo "  wrong round-trip reply not named: $wrong_out"; }
import json, sys
d = json.loads(sys.argv[1]); gates = d["details"]["gates"]
assert d["error"].startswith("live probe failed: round_trip"), d["error"]
assert gates["round_trip"].startswith("fail") and all(v.startswith("pass") for k, v in gates.items() if k != "round_trip"), gates
PY

# 1m. A second process that may resume the held thread fails the one_writer gate
R1O="$TMP/r1-open"; mkrepo "$R1O"
fmode "$TMP/state1o.json" writer_open
open_out="$(FAKE_CODEX_STATE="$TMP/state1o.json" cv probe --repo "$R1O" --host codex --live 2>&1)" \
  && { ok=0; echo "  live probe passed when a second writer was not refused"; }
python3 - "$open_out" <<'PY' || { ok=0; echo "  open second writer not named: $open_out"; }
import json, sys
d = json.loads(sys.argv[1])
assert d["error"].startswith("live probe failed: one_writer"), d["error"]
PY
[[ ! -e "$R1O/.cascade/canvas/probe-codex.json" ]] || { ok=0; echo "  failed probe left live evidence"; }

# 1o. The owner starts for a repository outside this one when PYTHONPATH is unset
R1P="$TMP/r1-path"; mkrepo "$R1P"
export FAKE_CODEX_STATE="$TMP/state1p.json"
cv probe --repo "$R1P" --host codex --live >/dev/null || { ok=0; echo "  probe for the PYTHONPATH check failed"; }
path_out="$(cd "$ROOT" && env -u PYTHONPATH python3 -m canvas start --repo "$R1P" --host codex 2>&1)" \
  || { ok=0; echo "  owner did not start without PYTHONPATH: $path_out"; }
[[ "$(jget "$path_out" status 2>/dev/null)" == "running" ]] || { ok=0; echo "  start without PYTHONPATH: $path_out"; }
cv stop --repo "$R1P" >/dev/null 2>&1
export FAKE_CODEX_STATE="$TMP/state1.json"
ok1=$ok


# ---------- AC2: state machine on the owner; approvals kept for a human ----------
ok=1
R2="$TMP/r2"; mkrepo "$R2"
export FAKE_CODEX_STATE="$TMP/state2.json"
cv probe --repo "$R2" --host codex --live >/dev/null
s2="$(cv start --repo "$R2" --host codex)"
base="$(counts)"

# 2a. Empty queue tick/status makes ZERO model calls
cv status --repo "$R2" >/dev/null
empty="$(cv tick --repo "$R2")"
[[ "$(counts)" == "$base" && "$(jget "$empty" reason)" == "empty_queue" ]] || { ok=0; echo "  empty queue: $empty ($base -> $(counts))"; }

# 2b. Idle submit + tick reaches answered in the bound thread
sub_out="$(cv submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'Why this guard?' --request-id req1)"
tick_out="$(tick --repo "$R2")"
python3 - "$sub_out" "$tick_out" "$s2" <<'PY' || ok=0
import json, sys
sub, tick, start = map(json.loads, sys.argv[1:])
assert sub["status"] == "queued", sub
assert tick["dispatched"] is True and tick["session_id"] == start["session_id"], (tick, start)
assert tick["results"][0]["status"] == "answered", tick
assert "answer on " + start["session_id"] in tick["results"][0]["reply"], tick
PY

# 2c. Paused blocks dispatch; resume allows dispatch
cv pause --repo "$R2" >/dev/null
cv submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'While paused' --request-id req_p >/dev/null
paused="$(counts)"
tick_p="$(tick --repo "$R2")"
[[ "$(counts)" == "$paused" && "$(jget "$tick_p" reason)" == "paused" ]] || { ok=0; echo "  pause did not block cleanly: $tick_p"; }
cv resume --repo "$R2" >/dev/null
tick_r="$(tick --repo "$R2")"
[[ "$(jget "$tick_r" dispatched)" == "True" && "$(jget "$tick_r" results 0 status)" == "answered" ]] || { ok=0; echo "  resume: $tick_r"; }

# 2d. A pre-existing active turn keeps the message queued with no native call
cv submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'During busy' --request-id req_busy >/dev/null
busy="$(counts)"
fmode "$FAKE_CODEX_STATE" busy
tick_busy="$(tick --repo "$R2")"
fmode "$FAKE_CODEX_STATE" normal
[[ "$(counts)" == "$busy" && "$(jget "$tick_busy" reason)" == "busy" ]] || { ok=0; echo "  busy did not block cleanly: $tick_busy"; }
tick_after_busy="$(tick --repo "$R2")"
[[ "$(jget "$tick_after_busy" results 0 status)" == "answered" ]] || { ok=0; echo "  queued message not sent after busy: $tick_after_busy"; }

# 2e. A pending BDD signature blocks dispatch; approval-like text stays ordinary feedback
cv submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'approved' --request-id req_sign >/dev/null
pending_hash="$(printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' | shasum -a 256 | cut -d ' ' -f 1)"
printf '%s %s\n' "$pending_hash" 'docs/cascade/hop-state.md' > "$R2/.git/cascade-sign-pending"
sign="$(counts)"
tick_sign="$(tick --repo "$R2")"
[[ "$(counts)" == "$sign" && "$(jget "$tick_sign" reason)" == "awaiting_signature" ]] || { ok=0; echo "  pending signature did not block: $tick_sign"; }

# 2f. BDD HALT blocks dispatch and never clears HALT
mv "$R2/.git/cascade-sign-pending" "$TMP/resolved-signature"
printf '2026-11-26T00:00:00Z  stop_guard  HALT    AUTOPILOT HALT: gate failed\n' >> "$R2/.cascade/decisions.log"
cv submit --repo "$R2" --slice s1 --thread t1 --anchor n1 --body 'During halt' --request-id req_halt >/dev/null
halt="$(counts)"
tick_halt="$(tick --repo "$R2")"
[[ "$(counts)" == "$halt" && "$(jget "$tick_halt" reason)" == "halted" ]] || { ok=0; echo "  HALT did not block: $tick_halt"; }
grep -q 'AUTOPILOT HALT' "$R2/.cascade/decisions.log" || { ok=0; echo "  HALT record was removed"; }

# 2g. CURRENT_HOP: NONE answers and never modifies hop-state.md or mints a signature
R2N="$TMP/r2n"; mkrepo "$R2N"
printf 'CURRENT_HOP: NONE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$R2N/docs/cascade/hop-state.md"
git -C "$R2N" add -A && git -C "$R2N" commit -qm none
hs_before="$(shasum -a 256 "$R2N/docs/cascade/hop-state.md")"
export FAKE_CODEX_STATE="$TMP/state2n.json"
cv probe --repo "$R2N" --host codex --live >/dev/null
cv start --repo "$R2N" --host codex >/dev/null
cv submit --repo "$R2N" --slice s1 --thread t1 --anchor n1 --body 'approved' --request-id req_none >/dev/null
tick_none="$(tick --repo "$R2N")"
[[ "$hs_before" == "$(shasum -a 256 "$R2N/docs/cascade/hop-state.md")" ]] || { ok=0; echo "  hop-state.md mutated during NONE feedback"; }
[[ "$(jget "$tick_none" results 0 status)" == "answered" ]] || { ok=0; echo "  NONE feedback not answered: $tick_none"; }
[[ ! -e "$R2N/.git/cascade-human-ok" ]] || { ok=0; echo "  feedback created a signature"; }

# 2h. A native approval outlives the tick that met it and is answered once, by `approve`
app_sub="$(cv submit --repo "$R2N" --slice s1 --thread t1 --anchor n1 --body 'Review tool use' --request-id req_app)"
app_mid="$(jget "$app_sub" message_id)"
decisions_before="$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["approval_decisions"]))' "$FAKE_CODEX_STATE")"
fmode "$FAKE_CODEX_STATE" awaiting_approval
tick_app="$(tick --repo "$R2N")"
fmode "$FAKE_CODEX_STATE" normal
app_id="$(jget "$tick_app" approval_request_id 2>/dev/null)"
sleep 0.5
status_app="$(cv status --repo "$R2N")"
cv submit --repo "$R2N" --slice s1 --thread t1 --anchor n2 --body 'While approval waits' --request-id req_app2 >/dev/null
na_before="$(counts)"
tick_na="$(tick --repo "$R2N")"
[[ "$(counts)" == "$na_before" && "$(jget "$tick_na" reason)" == "native_approval" \
   && "$(jget "$tick_na" approval_request_id 2>/dev/null)" == "$app_id" ]] \
  || { ok=0; echo "  a tick during a pending approval did not name it: $tick_na"; }
approve_out="$(cv approve --repo "$R2N" --request "$app_id" --decision decline)"; rc_approve=$?
sleep 0.3
again_rc=0; cv approve --repo "$R2N" --request "$app_id" --decision accept >/dev/null 2>&1 || again_rc=$?
final_app="$(cv status --repo "$R2N" --message "$app_mid")"
[[ -n "$approve_out" ]] || approve_out='{}'
python3 - "$tick_app" "$status_app" "$approve_out" "$rc_approve" "$again_rc" "$final_app" "$FAKE_CODEX_STATE" "$decisions_before" <<'PY' || ok=0
import json, sys
tick, status, approve = json.loads(sys.argv[1]), json.loads(sys.argv[2]), json.loads(sys.argv[3])
rc, again, final = int(sys.argv[4]), int(sys.argv[5]), json.loads(sys.argv[6])
state, before = json.load(open(sys.argv[7])), json.loads(sys.argv[8])
new = {k: v for k, v in state["approval_decisions"].items() if k not in before}
rid = tick["approval_request_id"]
assert tick["state"] == "waiting_blocked" and tick["reason"] == "native_approval" and rid, tick
assert rid in [a["request_id"] for a in status["pending_approvals"]], status
assert rc == 0 and approve["status"] == "resolved", approve
assert again != 0, "a resolved approval was answered twice"
assert list(new.values()) == ["decline"], (before, state["approval_decisions"])
assert final["status"] == "answered" and "command decline" in final["reply"], final
PY

# 2i. The managed agent cannot answer its own approval through the bridge
cv submit --repo "$R2N" --slice s1 --thread t1 --anchor n1 --body 'Self approval' --request-id req_self >/dev/null
rm -f "$FAKE_CODEX_STATE.self_approve.json"
self_calls="$(acalls)"
fmode "$FAKE_CODEX_STATE" self_approve
tick_self="$(tick --repo "$R2N")"
fmode "$FAKE_CODEX_STATE" normal
for _ in $(seq 1 200); do [[ -s "$FAKE_CODEX_STATE.self_approve.json" ]] && break; sleep 0.05; done
self_id="$(jget "$tick_self" approval_request_id 2>/dev/null)"
python3 - "$FAKE_CODEX_STATE.self_approve.json" "$self_calls" "$(acalls)" <<'PY' || ok=0
import json, sys
attempt = json.load(open(sys.argv[1]))
assert attempt["seen"] and attempt["rc"] not in (None, 0) and "self_approval_refused" in attempt["out"], attempt
assert sys.argv[2] == sys.argv[3], ("the agent's approval reached the host", sys.argv[2:])
PY
cv approve --repo "$R2N" --request "$self_id" --decision decline >/dev/null || { ok=0; echo "  human approve after refused self-approval failed"; }
python3 - "$TMP/state2.json" "$TMP/state2n.json" <<'PY' || ok=0
import json, sys
for path in sys.argv[1:]:
    turns = list(json.load(open(path))["turns"].values())
    wrong = [(t["id"], t.get("sandboxPolicy")) for t in turns if (t.get("sandboxPolicy") or {}).get("type") != "readOnly"]
    assert turns and not wrong, (path, wrong)
PY
t AC2 "$ok" "empty queue 0 calls; idle/paused/busy/signature/HALT/NONE on the owner; read-only sandbox on every GENERATE/NONE turn; native approval kept past the tick, answered once by approve; self-approval refused"

# ---------- AC3: crash recovery & idempotency ----------
ok=1
R3="$TMP/r3"; mkrepo "$R3"
export FAKE_CODEX_STATE="$TMP/state3.json"
cv probe --repo "$R3" --host codex --live >/dev/null
cv start --repo "$R3" --host codex >/dev/null

# 3a. Idempotency
s_a="$(cv submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Same body' --request-id dup1)"
s_b="$(cv submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Same body' --request-id dup1)"
[[ "$(jget "$s_a" message_id)" == "$(jget "$s_b" message_id)" ]] || { ok=0; echo "  duplicate request id made a new message"; }
cv submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Different body' --request-id dup1 >/dev/null 2>&1 \
  && { ok=0; echo "  idempotency key reuse with different payload was not rejected"; }
tick --repo "$R3" >/dev/null

# 3b. Crash before enqueue: repaired once, delivered once
submit_enq="$(cv submit --repo "$R3" --slice s1 --thread t_c1 --anchor a1 --body 'Crash before enqueue' --request-id crash_enq_1)"
python3 - "$R3" "$submit_enq" <<'PY' || ok=0
import json, pathlib, sqlite3, sys
mid = json.loads(sys.argv[2])["message_id"]
with sqlite3.connect(pathlib.Path(sys.argv[1]) / ".cascade/canvas/bridge.db") as db:
    assert db.execute("DELETE FROM outbox WHERE message_id = ?", (mid,)).rowcount == 1
PY
before_enq="$(counts)"
rec_enq="$(cv reconcile --repo "$R3")"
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

# 3c. Host crash after send, native history holds the turn -> recovered, no duplicate turn
cv submit --repo "$R3" --slice s1 --thread t1 --anchor n1 --body 'Crash found' --request-id crash_found >/dev/null
calls_pre="$(counts)"
fmode "$FAKE_CODEX_STATE" crash_before_ack_found
tick --repo "$R3" >/dev/null 2>&1 || true
fmode "$FAKE_CODEX_STATE" normal
rec_found="$(cv reconcile --repo "$R3")"
python3 - "$rec_found" "$calls_pre" "$(counts)" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
before, after = [tuple(map(int, value.split())) for value in sys.argv[2:]]
assert any(x["status"] == "answered" for x in d["reconciled"]), d
assert after == (before[0] + 1, before[1]), (before, after)
PY

# 3d. Missing and ambiguous native history both block a later queued request
for scenario in missing ambiguous; do
  R3U="$TMP/r3-$scenario"; mkrepo "$R3U"
  export FAKE_CODEX_STATE="$TMP/state3-$scenario.json"
  cv probe --repo "$R3U" --host codex --live >/dev/null
  cv start --repo "$R3U" --host codex >/dev/null
  cv submit --repo "$R3U" --slice s1 --thread t1 --anchor n1 --body 'Crash' --request-id crash >/dev/null
  before_u="$(counts)"
  fmode "$FAKE_CODEX_STATE" "crash_before_ack_$scenario"
  tick --repo "$R3U" >/dev/null 2>&1 || true
  fmode "$FAKE_CODEX_STATE" normal
  rec_u="$(cv reconcile --repo "$R3U")"
  cv submit --repo "$R3U" --slice s1 --thread t1 --anchor n2 --body 'Next' --request-id next >/dev/null
  tick_u="$(tick --repo "$R3U")"
  python3 - "$rec_u" "$tick_u" "$before_u" "$(counts)" <<'PY' || ok=0
import json, sys
r, t_out = json.loads(sys.argv[1]), json.loads(sys.argv[2])
before, after = [tuple(map(int, value.split())) for value in sys.argv[3:]]
assert any(x["status"] == "delivery_uncertain" for x in r["reconciled"]), r
assert t_out["dispatched"] is False and t_out["reason"] == "delivery_uncertain", t_out
assert after == (before[0] + 1, before[1]), (before, after)
PY
done

# 3e. Host crash after ack before reply persistence -> reply recovered once
R3B="$TMP/r3b"; mkrepo "$R3B"
export FAKE_CODEX_STATE="$TMP/state3b.json"
cv probe --repo "$R3B" --host codex --live >/dev/null
cv start --repo "$R3B" --host codex >/dev/null
submit_ack="$(cv submit --repo "$R3B" --slice s1 --thread t1 --anchor n1 --body 'Crash after ack' --request-id crash_ack)"
fmode "$FAKE_CODEX_STATE" crash_after_ack_before_reply
tick --repo "$R3B" >/dev/null 2>&1 || true
fmode "$FAKE_CODEX_STATE" normal
rec_ack="$(cv reconcile --repo "$R3B")"
after_ack="$(counts)"
cv reconcile --repo "$R3B" >/dev/null || ok=0
[[ "$(counts)" == "$after_ack" ]] || { ok=0; echo "  repeat reconcile made a native call"; }
python3 - "$rec_ack" "$submit_ack" "$R3B" <<'PY' || ok=0
import json, pathlib, sqlite3, sys
d = json.loads(sys.argv[1]); mid = json.loads(sys.argv[2])["message_id"]
assert any(x["message_id"] == mid and x["status"] == "answered" and "recovered reply" in x["reply"] for x in d["reconciled"]), d
with sqlite3.connect(pathlib.Path(sys.argv[3]) / ".cascade/canvas/bridge.db") as db:
    assert db.execute("SELECT count(*) FROM replies WHERE message_id = ?", (mid,)).fetchone() == (1,)
PY

# 3f. Owner crash with a pending approval: the native turn ends interrupted, the approval is lost, nothing is resent
R3K="$TMP/r3k"; mkrepo "$R3K"
export FAKE_CODEX_STATE="$TMP/state3k.json"
cv probe --repo "$R3K" --host codex --live >/dev/null
k_start="$(cv start --repo "$R3K" --host codex)"
k_sub="$(cv submit --repo "$R3K" --slice s1 --thread t1 --anchor n1 --body 'Owner dies' --request-id die)"
fmode "$FAKE_CODEX_STATE" awaiting_approval
k_tick="$(tick --repo "$R3K")"
fmode "$FAKE_CODEX_STATE" normal
k_calls="$(acalls)"
kill -9 "$(jget "$k_start" owner_pid)"
sleep 0.5
before_k="$(counts)"
cv connect --repo "$R3K" --host codex --session "$(jget "$k_start" session_id)" >/dev/null || { ok=0; echo "  connect after owner crash failed"; }
cv submit --repo "$R3K" --slice s1 --thread t1 --anchor n2 --body 'After crash' --request-id after >/dev/null
k_early="$(tick --repo "$R3K")"
[[ "$(jget "$k_early" dispatched)" == "False" && "$(jget "$k_early" reason)" == "reconcile_needed" && "$(counts)" == "$before_k" ]] \
  || { ok=0; echo "  a batch left open by the dead owner did not block dispatch before reconcile: $k_early"; }
rec_k="$(cv reconcile --repo "$R3K")"
lost_rc=0; cv approve --repo "$R3K" --request "$(jget "$k_tick" approval_request_id)" --decision accept >/dev/null 2>&1 || lost_rc=$?
k_next="$(tick --repo "$R3K")"
python3 - "$rec_k" "$k_sub" "$lost_rc" "$k_next" "$before_k" "$(counts)" "$k_calls" "$(acalls)" <<'PY' || ok=0
import json, sys
rec, sub = json.loads(sys.argv[1]), json.loads(sys.argv[2])
lost_rc, nxt = int(sys.argv[3]), json.loads(sys.argv[4])
before, after = [tuple(map(int, value.split())) for value in sys.argv[5:7]]
assert any(x["message_id"] == sub["message_id"] and x["status"] == "interrupted" for x in rec["reconciled"]), rec
assert any(a["status"] == "lost" for a in rec.get("approvals", [])), rec
assert lost_rc != 0 and sys.argv[7] == sys.argv[8], (lost_rc, sys.argv[7:])
assert nxt["dispatched"] is True and [r["status"] for r in nxt["results"]] == ["answered"], nxt
assert after == (before[0] + 1, before[1]), (before, after)
PY
t AC3 "$ok" "pre-enqueue repair delivers once; host crash recovers a unique match, blocks on missing/ambiguous, recovers a reply once; owner crash reports interrupted + lost approval without resend; idempotency"

# ---------- AC4: batching, mixed context, needs_rebase, budget, overflow, auth expiry, cancel ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
export FAKE_CODEX_STATE="$TMP/state4.json"
cv probe --repo "$R4" --host codex --live >/dev/null
cv start --repo "$R4" --host codex >/dev/null

# 4a. Batching uses the caller's clock: 300 ms quiet window, 2 s maximum delay
c_before="$(counts)"
epoch="$(date +%s)"
b1="$(canvas_at "$epoch.000" submit --repo "$R4" --slice s1 --thread t1 --anchor a1 --body 'Q1' --request-id bq1)"
b2="$(canvas_at "$epoch.200" submit --repo "$R4" --slice s1 --thread t2 --anchor a2 --body 'Q2' --request-id bq2)"
before_window="$(canvas_at "$epoch.499" tick --repo "$R4")"
batch_tick="$(canvas_at "$epoch.501" tick --repo "$R4")"
python3 - "$batch_tick" "$before_window" "$b1" "$b2" "$c_before" "$(counts)" <<'PY' || ok=0
import json, sys
d, before, first, second = map(json.loads, sys.argv[1:5])
c0, c1 = [tuple(map(int, v.split())) for v in sys.argv[5:]]
assert before["dispatched"] is False and before["reason"] == "batch_wait", before
assert c1 == (c0[0] + 1, c0[1]), (c0, c1)
assert {r["message_id"] for r in d["results"]} == {first["message_id"], second["message_id"]} and len(d["results"]) == 2, d
assert all(r["status"] == "answered" and r["reply"].endswith("for " + r["message_id"]) for r in d["results"]), d
PY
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

# 4b. Mixed contexts never share a batch; stale context -> needs_rebase
cv submit --repo "$R4" --slice s1 --thread t3 --anchor a3 --body 'Before branch' --request-id reb1 >/dev/null
git -C "$R4" checkout -qb other-branch
new_branch="$(cv submit --repo "$R4" --slice s1 --thread t3 --anchor a3 --body 'New branch' --request-id reb2)"
tick_reb="$(tick --repo "$R4")"
python3 - "$tick_reb" "$new_branch" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["dispatched"] is True and d["needs_rebase"] == 1, d
assert [r["message_id"] for r in d["results"]] == [json.loads(sys.argv[2])["message_id"]], d
PY
git -C "$R4" checkout -q main

# 4c. Budget exhaustion: one native interrupt, confirmed stop, no redispatch
cv submit --repo "$R4" --slice s1 --thread t4 --anchor a4 --body 'Slow turn' --request-id bud1 >/dev/null
before_budget="$(counts)"
fmode "$FAKE_CODEX_STATE" slow_budget
tick_bud="$(tick --repo "$R4" --budget-seconds 0.3)"
fmode "$FAKE_CODEX_STATE" normal
cv submit --repo "$R4" --slice s1 --thread t4 --anchor a4 --body 'After budget' --request-id bud2 >/dev/null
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

# 4d. Auth expiry blocks with no native turn
R4A="$TMP/r4a"; mkrepo "$R4A"
export FAKE_CODEX_STATE="$TMP/state4a.json"
cv probe --repo "$R4A" --host codex --live >/dev/null
cv start --repo "$R4A" --host codex >/dev/null
cv submit --repo "$R4A" --slice s1 --thread t5 --anchor a5 --body 'Auth check' --request-id auth1 >/dev/null
before_auth="$(counts)"
fmode "$FAKE_CODEX_STATE" auth_expired
tick_auth="$(tick --repo "$R4A")"
fmode "$FAKE_CODEX_STATE" normal
[[ "$(counts)" == "$before_auth" ]] || { ok=0; echo "  expired auth made a native call"; }
python3 - "$tick_auth" <<'PY' || ok=0
import json, sys
d = json.loads(sys.argv[1])
assert d["state"] == "waiting_blocked" and d["reason"] == "auth_expired", d
PY

# 4e. Queued cancel: 0 native calls; in-flight cancel: one native stop, confirmed
c_sub="$(cv submit --repo "$R4A" --slice s1 --thread t6 --anchor a6 --body 'Cancel me' --request-id can1)"
before_cancel="$(counts)"
can_out="$(cv cancel --repo "$R4A" --message "$(jget "$c_sub" message_id)")"
[[ "$(counts)" == "$before_cancel" && "$(jget "$can_out" status)" == "cancelled" ]] || { ok=0; echo "  queued cancel wrong: $can_out"; }
R4C="$TMP/r4c"; mkrepo "$R4C"
export FAKE_CODEX_STATE="$TMP/state4c.json"
cv probe --repo "$R4C" --host codex --live >/dev/null
cv start --repo "$R4C" --host codex >/dev/null
active_sub="$(cv submit --repo "$R4C" --slice s1 --thread t6 --anchor a6 --body 'Cancel active' --request-id active)"
active_id="$(jget "$active_sub" message_id)"
before_active="$(counts)"
fmode "$FAKE_CODEX_STATE" slow_budget
tick --repo "$R4C" --budget-seconds 5 >"$TMP/cancel-tick.json" &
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
cv cancel --repo "$R4C" --message "$active_id" >/dev/null || ok=0
wait "$active_pid" || ok=0
fmode "$FAKE_CODEX_STATE" normal
python3 - "$TMP/cancel-tick.json" "$active_id" "$FAKE_CODEX_STATE" "$before_active" "$(counts)" <<'PY' || ok=0
import json, sys
tick = json.load(open(sys.argv[1])); state = json.load(open(sys.argv[3]))
before, after = [tuple(map(int, value.split())) for value in sys.argv[4:]]
assert [(r["message_id"], r["status"]) for r in tick["results"]] == [(sys.argv[2], "cancelled")], tick
assert after == (before[0] + 1, before[1] + 1), (before, after)
assert state["turns"][tick["turn_id"]]["status"] == "interrupted", state
PY

# 4g. Budget stop that the host accepts but never confirms: reported unconfirmed, never taken as stopped
R4U="$TMP/r4u"; mkrepo "$R4U"
export FAKE_CODEX_STATE="$TMP/state4u.json"
cv probe --repo "$R4U" --host codex --live >/dev/null
cv start --repo "$R4U" --host codex >/dev/null
cv submit --repo "$R4U" --slice s1 --thread t7 --anchor a7 --body 'Never stops' --request-id ign1 >/dev/null
before_ign="$(counts)"
fmode "$FAKE_CODEX_STATE" ignore_interrupt
tick_ign="$(tick --repo "$R4U" --budget-seconds 0.3)"
cv submit --repo "$R4U" --slice s1 --thread t7 --anchor a7 --body 'Behind it' --request-id ign2 >/dev/null
tick_ign2="$(tick --repo "$R4U")"
python3 - "$tick_ign" "$tick_ign2" "$FAKE_CODEX_STATE" "$before_ign" "$(counts)" <<'PY' || ok=0
import json, sys
d, later = map(json.loads, sys.argv[1:3])
state = json.load(open(sys.argv[3]))
before, after = [tuple(map(int, value.split())) for value in sys.argv[4:]]
assert d["state"] == "running" and d["reason"] == "stop_unconfirmed" and d["turn_id"], d
assert not d["results"] or all(r["status"] not in ("budget_exhausted", "cancelled", "interrupted") for r in d["results"]), d
assert later["dispatched"] is False and later["reason"] == "busy", later
assert after == (before[0] + 1, before[1] + 1), (before, after)
assert state["turns"][d["turn_id"]]["status"] == "inProgress", state["turns"][d["turn_id"]]
PY
fmode "$FAKE_CODEX_STATE" normal
rec_ign="$(cv reconcile --repo "$R4U")"
ign_next="$(tick --repo "$R4U")"
python3 - "$rec_ign" "$ign_next" "$tick_ign" <<'PY' || ok=0
import json, sys
rec, nxt, first = map(json.loads, sys.argv[1:])
assert [r["status"] for r in rec["reconciled"]] == ["interrupted"], rec
assert nxt["dispatched"] is True and [r["status"] for r in nxt["results"]] == ["answered"], nxt
PY

# 4f. Queue cap (100 outstanding per slice) and body cap (64 KiB)
R4Q="$TMP/r4q"; mkrepo "$R4Q"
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
t AC4 "$ok" "batching on the caller's clock keeps per-question replies; needs_rebase; budget interrupt confirmed without redispatch; auth expiry blocks; queued and in-flight cancel; 100-item and 64 KiB caps"

# ---------- AC5: core BDD isolation ----------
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
t AC5 "$ok" "core BDD remains intact without canvas/; install.sh does not ship it"

# ---------- AC6: Claude Code adapter on the same gates ----------
ok=1
R6="$TMP/r6"; mkrepo "$R6"
export FAKE_CLAUDE_STATE="$TMP/claude6.json"
ctr() { counts "$FAKE_CLAUDE_STATE"; }
transcript() {
  python3 - "$ROOT/tests/fixtures/t111/fake_claude.py" "$1" "$2" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("fake_claude", sys.argv[1]); mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod); print(mod.transcript_path(sys.argv[2], sys.argv[3]))
PY
}

# 6a. Discovery alone never enables start; missing hooks fail the live probe
cap6="$(cv probe --repo "$R6" --host claude-code 2>&1)" || { ok=0; echo "  claude-code capability probe failed: $cap6"; }
[[ "$(jget "$cap6" capabilities_ok)" == "True" && "$(jget "$cap6" live_verified)" == "False" ]] || { ok=0; echo "  discovery result: $cap6"; }
cv start --repo "$R6" --host claude-code >/dev/null 2>&1 && { ok=0; echo "  claude-code start before live probe"; }
fmode "$FAKE_CLAUDE_STATE" no_hooks
cv probe --repo "$R6" --host claude-code --live >/dev/null 2>&1 && { ok=0; echo "  live probe passed without SessionStart hooks"; }
fmode "$FAKE_CLAUDE_STATE" normal
R6H="$TMP/r6-noguard"; mkrepo "$R6H"
python3 - "$R6H/.claude/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); del d["hooks"]["PreToolUse"]; json.dump(d, open(sys.argv[1], "w"))
PY
cv probe --repo "$R6H" --host claude-code --live >/dev/null 2>&1 && { ok=0; echo "  live probe passed without hop_guard/bash_guard"; }

# 6b. Live probe, stale version refused, bridge-minted session, round trip in the same session
cv probe --repo "$R6" --host claude-code --live >/dev/null || { ok=0; echo "  claude-code live probe failed"; }
python3 - "$FAKE_CLAUDE_STATE" <<'PY' || ok=0
import json, sys
state = json.load(open(sys.argv[1]))
assert list(state["approval_decisions"].values()) == ["deny"] and state["interrupt_calls"] >= 1, state
kinds = {k["probe"]: k["mode"] for k in state["turn_kinds"] if k["probe"]}
assert kinds.get("CANVAS_C0_PROBE_APPROVAL") == "default", kinds
assert {"CANVAS_C0_PROBE_ROUNDTRIP", "CANVAS_C0_PROBE_SCOPE", "CANVAS_C0_PROBE_STOP", "CANVAS_C0_PROBE_WRITER"} <= set(kinds), kinds
assert all(mode == "plan" for probe, mode in kinds.items() if probe != "CANVAS_C0_PROBE_APPROVAL"), kinds
PY
python3 - "$R6/.cascade/canvas/probe-claude-code.json" <<'PY' || { ok=0; echo "  claude-code probe record gates"; }
import json, sys
gates = json.load(open(sys.argv[1]))["details"]["gates"]
assert set(gates) == {"round_trip", "approval", "phase_scope", "stop", "one_writer"}, gates
assert gates["phase_scope"].startswith("pass") and all(v.startswith("pass") for v in gates.values()), gates
PY
FAKE_CLAUDE_VERSION="2.1.319" cv start --repo "$R6" --host claude-code >/dev/null 2>&1 && { ok=0; echo "  stale claude evidence accepted"; }
s6="$(cv start --repo "$R6" --host claude-code)" || { ok=0; echo "  claude-code start failed: $s6"; }
sid6="$(jget "$s6" session_id)"
python3 -c 'import sys, uuid; uuid.UUID(sys.argv[1])' "$sid6" || { ok=0; echo "  session id is not a bridge-minted UUID: $sid6"; }
cv connect --repo "$R6" --host claude-code --session "$(python3 -c 'import uuid; print(uuid.uuid4())')" >/dev/null 2>&1 \
  && { ok=0; echo "  connect accepted a session the bridge did not mint"; }
cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'Why?' --request-id c1 >/dev/null
tick6="$(tick --repo "$R6")"
[[ "$(jget "$tick6" session_id)" == "$sid6" && "$(jget "$tick6" results 0 status)" == "answered" ]] || { ok=0; echo "  round trip: $tick6"; }
[[ "$(jget "$tick6" results 0 reply)" == *"answer on $sid6"* ]] || { ok=0; echo "  reply not from the bound session: $tick6"; }

# 6c. Permission routed to the owner, kept past the tick, answered once by approve
p_sub="$(cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'Tool use' --request-id c2)"
p_before="$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["approval_decisions"]))' "$FAKE_CLAUDE_STATE")"
fmode "$FAKE_CLAUDE_STATE" awaiting_approval
p_tick="$(tick --repo "$R6")"
fmode "$FAKE_CLAUDE_STATE" normal
p_id="$(jget "$p_tick" approval_request_id 2>/dev/null)"
sleep 0.5
cv approve --repo "$R6" --request "$p_id" --decision decline >/dev/null; p_rc=$?
sleep 0.3
p_final="$(cv status --repo "$R6" --message "$(jget "$p_sub" message_id)")"
python3 - "$p_tick" "$p_rc" "$p_final" "$FAKE_CLAUDE_STATE" "$p_before" <<'PY' || ok=0
import json, sys
tick, rc, final = json.loads(sys.argv[1]), int(sys.argv[2]), json.loads(sys.argv[3])
state, before = json.load(open(sys.argv[4])), json.loads(sys.argv[5])
new = [v for k, v in state["approval_decisions"].items() if k not in before]
assert tick["reason"] == "native_approval" and tick["approval_request_id"], tick
assert rc == 0 and new == ["deny"], (before, state["approval_decisions"])
assert final["status"] == "answered" and "command deny" in final["reply"], final
PY

# 6d. Self-approval refused
cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'Self' --request-id c3 >/dev/null
rm -f "$FAKE_CLAUDE_STATE.self_approve.json"
self6_calls="$(acalls "$FAKE_CLAUDE_STATE")"
fmode "$FAKE_CLAUDE_STATE" self_approve
self6="$(tick --repo "$R6")"
fmode "$FAKE_CLAUDE_STATE" normal
for _ in $(seq 1 200); do [[ -s "$FAKE_CLAUDE_STATE.self_approve.json" ]] && break; sleep 0.05; done
python3 - "$FAKE_CLAUDE_STATE.self_approve.json" "$self6_calls" "$(acalls "$FAKE_CLAUDE_STATE")" <<'PY' || ok=0
import json, sys
attempt = json.load(open(sys.argv[1]))
assert attempt["seen"] and attempt["rc"] not in (None, 0) and "self_approval_refused" in attempt["out"], attempt
assert sys.argv[2] == sys.argv[3], ("the agent's approval reached the host", sys.argv[2:])
PY
cv approve --repo "$R6" --request "$(jget "$self6" approval_request_id)" --decision decline >/dev/null || ok=0
sleep 0.3

# 6c2. `accept` passes the requested tool input back to the host
a_sub="$(cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'Tool use, accepted' --request-id c2a)"
a_before="$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["approval_decisions"]))' "$FAKE_CLAUDE_STATE")"
fmode "$FAKE_CLAUDE_STATE" awaiting_approval
a_tick="$(tick --repo "$R6")"
fmode "$FAKE_CLAUDE_STATE" normal
cv approve --repo "$R6" --request "$(jget "$a_tick" approval_request_id 2>/dev/null)" --decision accept >/dev/null || ok=0
sleep 0.3
a_final="$(cv status --repo "$R6" --message "$(jget "$a_sub" message_id)")"
python3 - "$a_final" "$FAKE_CLAUDE_STATE" "$a_before" <<'PY' || ok=0
import json, sys
final, state, before = json.loads(sys.argv[1]), json.load(open(sys.argv[2])), json.loads(sys.argv[3])
new = [k for k in state["approval_decisions"] if k not in before]
assert [state["approval_decisions"][k] for k in new] == ["allow"], state["approval_decisions"]
assert state["approval_inputs"][new[0]] == {"command": "true"}, state["approval_inputs"]
assert final["status"] == "answered" and "command allow" in final["reply"], final
PY

# 6c3. The host's own stop record after a native stop is not a foreign write
cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'Slow' --request-id c2s >/dev/null
fmode "$FAKE_CLAUDE_STATE" slow_budget
s_tick="$(tick --repo "$R6" --budget-seconds 0.3)"
fmode "$FAKE_CLAUDE_STATE" normal
grep -q 'Request interrupted by user' "$(transcript "$R6" "$sid6")" || { ok=0; echo "  fixture wrote no stop record"; }
cv resume --repo "$R6" >/dev/null
cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'After stop' --request-id c2t >/dev/null
s_next="$(tick --repo "$R6")"
[[ "$(jget "$s_tick" reason)" == "budget_exhausted" && "$(jget "$s_next" results 0 status 2>/dev/null)" == "answered" ]] \
  || { ok=0; echo "  dispatch after the host's stop record: $s_tick / $s_next"; }

# 6e. A foreign write to the session transcript (no native single writer) blocks dispatch with 0 calls
python3 - "$(transcript "$R6" "$sid6")" "$sid6" <<'PY'
import json, sys
path, sid = sys.argv[1:]
last = [json.loads(l) for l in open(path) if l.strip()][-1]
with open(path, "a") as fh:
    fh.write(json.dumps({"type": "user", "uuid": "foreign-1", "parentUuid": last["uuid"], "sessionId": sid,
                         "message": {"role": "user", "content": "from another terminal"}}) + "\n")
PY
cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'After foreign' --request-id c4 >/dev/null
f_before="$(ctr)"
f_tick="$(tick --repo "$R6")"
[[ "$(ctr)" == "$f_before" && "$(jget "$f_tick" reason)" == "foreign_driver" ]] || { ok=0; echo "  foreign driver not blocked: $f_tick"; }
cv resume --repo "$R6" >/dev/null
f_next="$(tick --repo "$R6")"
[[ "$(jget "$f_next" results 0 status 2>/dev/null)" == "answered" ]] || { ok=0; echo "  resume did not clear the reviewed foreign write: $f_next"; }

# 6g. Adopted records survive an owner restart
cv stop --repo "$R6" >/dev/null
sleep 0.2
g_conn="$(cv connect --repo "$R6" --host claude-code --session "$sid6" 2>&1)" || { ok=0; echo "  reconnect after resume failed: $g_conn"; }
cv submit --repo "$R6" --slice s1 --thread t1 --anchor n1 --body 'After restart' --request-id c5 >/dev/null
g_tick="$(tick --repo "$R6")"
[[ "$(jget "$g_tick" results 0 status 2>/dev/null)" == "answered" ]] || { ok=0; echo "  adopted record foreign again after restart: $g_tick"; }

# 6i. A foreign prompt written after start and before the owner's first prompt blocks dispatch (list content, as the
#     host writes typed prompts; 6e covers string content)
R6P="$TMP/r6p"; mkrepo "$R6P"
export FAKE_CLAUDE_STATE="$TMP/claude6p.json"
cv probe --repo "$R6P" --host claude-code --live >/dev/null
p_start="$(cv start --repo "$R6P" --host claude-code)"
sid6p="$(jget "$p_start" session_id)"
python3 - "$(transcript "$R6P" "$sid6p")" "$sid6p" <<'PY'
import json, sys
path, sid = sys.argv[1:]
last = [json.loads(l) for l in open(path) if l.strip()][-1]
with open(path, "a") as fh:
    fh.write(json.dumps({"type": "user", "uuid": "foreign-early", "parentUuid": last["uuid"], "sessionId": sid,
                         "message": {"role": "user",
                                     "content": [{"type": "text", "text": "typed before the bridge sent anything"}]}}) + "\n")
PY
cv submit --repo "$R6P" --slice s1 --thread t1 --anchor n1 --body 'First' --request-id p1 >/dev/null
p_before="$(ctr)"
p_tick="$(tick --repo "$R6P")"
[[ "$(ctr)" == "$p_before" && "$(jget "$p_tick" reason)" == "foreign_driver" ]] \
  || { ok=0; echo "  foreign prompt before the owner's first prompt not blocked: $p_tick"; }
cv stop --repo "$R6P" >/dev/null 2>&1
export FAKE_CLAUDE_STATE="$TMP/claude6.json"

# 6h. Live probe in an EXECUTE repository: the scope request is answered, turns never overlap, phase scope n/a
R6X="$TMP/r6x"; mkrepo "$R6X"
printf 'CURRENT_HOP: EXECUTE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$R6X/docs/cascade/hop-state.md"
x_out="$(FAKE_CLAUDE_STATE="$TMP/claude6x.json" cv probe --repo "$R6X" --host claude-code --live 2>&1)" \
  || { ok=0; echo "  claude-code probe in an EXECUTE repository failed: $x_out"; }
python3 - "$x_out" "$TMP/claude6x.json" <<'PY' || ok=0
import json, sys
d, state = json.loads(sys.argv[1]), json.load(open(sys.argv[2]))
gates = d["details"]["gates"]
assert gates["phase_scope"] == "not applicable", gates
assert all(v.startswith("pass") for k, v in gates.items() if k != "phase_scope"), gates
probes = state.get("approval_probes", {})
answered = sorted(probes[r] for r, b in state["approval_decisions"].items() if r in probes and b == "deny")
assert answered == ["CANVAS_C0_PROBE_APPROVAL", "CANVAS_C0_PROBE_SCOPE"], (probes, state["approval_decisions"])
assert state.get("overlaps", 0) == 0, state.get("overlaps")
assert {k["mode"] for k in state["turn_kinds"]} == {"default"}, state["turn_kinds"]
PY

# 6j. Evidence from a phase that allows writes does not start a read-only phase (stale_probe names the phase)
printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$R6X/docs/cascade/hop-state.md"
j_out="$(FAKE_CLAUDE_STATE="$TMP/claude6x.json" cv start --repo "$R6X" --host claude-code 2>&1)" \
  && { ok=0; echo "  EXECUTE-phase evidence started a GENERATE owner: $j_out"; cv stop --repo "$R6X" >/dev/null 2>&1; }
[[ "$j_out" == *stale_probe* && "$j_out" == *phase* ]] || { ok=0; echo "  phase change not named stale: $j_out"; }

# 6f. Host crash: reply recovered from the transcript once; send without reply -> delivery_uncertain
R6R="$TMP/r6r"; mkrepo "$R6R"
export FAKE_CLAUDE_STATE="$TMP/claude6r.json"
cv probe --repo "$R6R" --host claude-code --live >/dev/null
cv start --repo "$R6R" --host claude-code >/dev/null
r_sub="$(cv submit --repo "$R6R" --slice s1 --thread t1 --anchor n1 --body 'Crash after reply' --request-id r1)"
fmode "$FAKE_CLAUDE_STATE" crash_after_reply
tick --repo "$R6R" >/dev/null 2>&1 || true
fmode "$FAKE_CLAUDE_STATE" normal
r_rec="$(cv reconcile --repo "$R6R")"
r_after="$(ctr)"
cv reconcile --repo "$R6R" >/dev/null
[[ "$(ctr)" == "$r_after" ]] || { ok=0; echo "  repeat reconcile made a native call"; }
python3 - "$r_rec" "$r_sub" <<'PY' || ok=0
import json, sys
d, sub = json.loads(sys.argv[1]), json.loads(sys.argv[2])
assert any(x["message_id"] == sub["message_id"] and x["status"] == "answered" and "recovered reply" in x["reply"] for x in d["reconciled"]), d
PY
cv submit --repo "$R6R" --slice s1 --thread t1 --anchor n2 --body 'Crash after send' --request-id r2 >/dev/null
fmode "$FAKE_CLAUDE_STATE" crash_after_send
tick --repo "$R6R" >/dev/null 2>&1 || true
fmode "$FAKE_CLAUDE_STATE" normal
u_rec="$(cv reconcile --repo "$R6R")"
cv submit --repo "$R6R" --slice s1 --thread t1 --anchor n3 --body 'Next' --request-id r3 >/dev/null
u_before="$(ctr)"
u_tick="$(tick --repo "$R6R")"
python3 - "$u_rec" "$u_tick" "$u_before" "$(ctr)" <<'PY' || ok=0
import json, sys
r, t_out = json.loads(sys.argv[1]), json.loads(sys.argv[2])
assert any(x["status"] == "delivery_uncertain" for x in r["reconciled"]), r
assert t_out["dispatched"] is False and t_out["reason"] == "delivery_uncertain", t_out
assert sys.argv[3] == sys.argv[4], (sys.argv[3], sys.argv[4])
PY

python3 - "$TMP/claude6.json" "$TMP/claude6r.json" <<'PY' || ok=0
import json, sys
for path in sys.argv[1:]:
    kinds = json.load(open(path))["turn_kinds"]
    wrong = [k for k in kinds if k["mode"] != ("default" if k["probe"] == "CANVAS_C0_PROBE_APPROVAL" else "plan")]
    assert kinds and not wrong, (path, wrong)
PY
python3 - <<'PY' || ok=0
from canvas.adapters.claude_code import ClaudeCodeAdapter
cmd = ClaudeCodeAdapter().command()
assert cmd[0] == "claude" and "-p" in cmd, cmd
assert not {"--bare", "--dangerously-skip-permissions", "--allow-dangerously-skip-permissions", "bypassPermissions"} & set(cmd), cmd
for flag, value in (("--permission-prompts", "host"), ("--permission-prompt-tool", "stdio"),
                    ("--input-format", "stream-json"), ("--output-format", "stream-json")):
    assert cmd[cmd.index(flag) + 1] == value, (flag, cmd)
assert "--replay-user-messages" in cmd, cmd
PY
t AC6 "$ok" "claude-code: discovery vs live probe with BDD guards; plan mode on GENERATE turns; stale version refused; bridge-minted session round trip; permission kept until approve; self-approval refused; foreign transcript write blocks; transcript recovery; no bypass flags"

# AC1, collected last (t121): its two background probes wait out their 120 s limit while AC2 to AC6 run
ok=$ok1
# 1n. A turn end that never reaches the owner after the approval answer fails the approval gate
wait "$LOST_PID"
python3 - "$(cat "$TMP/lost.out")" <<'PY' || { ok=0; echo "  lost turn end after the approval answer not named: $(cat "$TMP/lost.out")"; }
import json, sys
d = json.loads(sys.argv[1]); gates = d["details"]["gates"]
assert d["error"].startswith("live probe failed: approval"), d["error"]
assert gates["approval"].startswith("fail") and gates["round_trip"] == "pass", gates
PY
wait "$NOAPP_PID"
python3 - "$(cat "$TMP/noapp.out")" <<'PY' || { ok=0; echo "  approval turn without a request not named: $(cat "$TMP/noapp.out")"; }
import json, sys
d = json.loads(sys.argv[1]); gates = d["details"]["gates"]
assert d["error"].startswith("live probe failed: approval"), d["error"]
assert gates["approval"].startswith("fail"), gates
PY
[[ ! -e "$R1N/.cascade/canvas/probe-codex.json" ]] || { ok=0; echo "  failed probe left live evidence"; }
t AC1 "$ok" "discovery alone never enables start; live evidence bound to version; one owner outlives the CLI and stops cleanly; native single writer and foreign sessions refused; no bypass flags"

echo
[[ "$fail" -eq 0 ]] && echo "T111 AC all PASS" || echo "T111 AC FAILED"
exit "$fail"
