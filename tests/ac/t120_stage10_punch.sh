#!/usr/bin/env bash
# Stage 10 punch for the t111–t120 audit (docs/cascade/10-audit.md, FR-14, 2026-12-14). Written at EXECUTE 10; it
# fails on the tree before the punch. It checks that:
#   P1  an empty Mermaid block and a spec that is not UTF-8 give one JSON error with the spec line, never a traceback
#       (`publish --from-spec`, `POST /api/spec-publish`), and the watcher reports each one once (05b-t120 R1.4, R3.4, R4.3);
#   P2  a hop-state change reaches the browser as a `context_updated` event, and the page reloads on it;
#   P3  a change of the agent state reaches the browser as an `agent_state` event (05b-t112 GET /api/events), and the
#       page reloads on it; `GET /api/agent` keeps its fields; the footer shows busy/idle/paused (canvas-spec Footer).
#   P4  round 2 (re-audit of 707c15d): an error that is not a converter error records nothing and the next poll
#       tries again (05b-t120 R3.2); a branch switch sends `context_updated`; a wrongly typed field is a 400, not a
#       dropped connection; the CLI prints one JSON object for an unexpected error.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CANVAS_LAUNCH_TTL_S
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}" PYTHONDONTWRITEBYTECODE=1
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t120p-XXXXXX")" && pwd -P)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t120p GIT_AUTHOR_EMAIL=t120p@example.invalid GIT_COMMITTER_NAME=t120p GIT_COMMITTER_EMAIL=t120p@example.invalid

BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/fake-open" <<'SH'
#!/usr/bin/env bash
exit 0
SH
cat > "$BIN/codex" <<SH
#!/usr/bin/env bash
exec python3 -B "$ROOT/tests/fixtures/t112/fake_codex_c1.py" "\$@"
SH
chmod +x "$BIN/fake-open" "$BIN/codex"
export PATH="$BIN:$PATH" CANVAS_OPEN_CMD="$BIN/fake-open" FAKE_CODEX_STATE="$TMP/codex.json"

REPOS_FILE="$TMP/repos.txt"; : > "$REPOS_FILE"
cleanup() {
  while IFS= read -r r; do
    [[ -n "$r" ]] || continue
    (cd "$TMP" && python3 -B -m canvas stop --repo "$r" >/dev/null 2>&1) || true
    (cd "$TMP" && python3 -B -m canvas serve-stop --repo "$r" >/dev/null 2>&1) || true
  done < "$REPOS_FILE"
  rm -rf "$TMP"
}
trap cleanup EXIT

OUT="$TMP/out.txt"; : > "$OUT"

python3 - "$TMP" "$REPOS_FILE" "$ROOT" <<'PY' >> "$OUT" 2>&1
import http.client, json, os, re, socket, subprocess, sys, threading, time
TMP, REPOS_FILE, ROOT = sys.argv[1:4]
SPEC_REL = "docs/cascade/05b-s1.md"

def check(label, cond, detail=""):
    print(("PASS    " if cond else "FAIL    ") + label + ("" if cond or not detail else f" — {str(detail)[:400]}"))
    return bool(cond)

def mkrepo(name, spec):
    d = os.path.join(TMP, name)
    os.makedirs(os.path.join(d, "docs", "cascade"))
    subprocess.run(["git", "init", "-q", "-b", "main", d], check=True)
    set_hop(d, "GENERATE")
    write_spec(d, spec)
    subprocess.run(["git", "-C", d, "add", "-A"], check=True)
    subprocess.run(["git", "-C", d, "commit", "-qm", "init"], check=True)
    with open(REPOS_FILE, "a") as fh:
        fh.write(d + "\n")
    return d

def set_hop(repo, hop):
    with open(os.path.join(repo, "docs/cascade/hop-state.md"), "w", encoding="utf-8") as fh:
        fh.write(f"CURRENT_HOP: {hop}\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n")

def write_spec(repo, spec):
    with open(os.path.join(repo, SPEC_REL), "wb") as fh:
        fh.write(spec if isinstance(spec, bytes) else spec.encode("utf-8"))

def cli(repo, *args):
    p = subprocess.run([sys.executable, "-B", "-m", "canvas", *args, "--repo", repo], capture_output=True, text=True,
                       cwd=TMP, timeout=90)
    lines = [l for l in p.stdout.splitlines() if l.strip()]
    try:
        data = json.loads(lines[-1]) if lines else {}
    except ValueError:
        data = {}
    return p.returncode, data, lines, p.stdout + p.stderr

GOOD = "```mermaid\nflowchart LR\n  A --> B\n```\n"
EMPTY_SPEC = "# s1\n\n## Before vs after\n\n```mermaid\n```\n\n" + GOOD          # the empty block opens on line 5
BLANK_SPEC = "# s1\n\n## Before vs after\n\n" + GOOD + "\n```mermaid\n\n   \n```\n"   # the blank block opens on line 10
BAD_UTF8 = b"# s1\n\n## Before vs after\n\n" + GOOD.encode() + b"\n```mermaid\nflowchart LR\n  A[caf\xe9]\n```\n"   # line 12
GOOD_SPEC = "# s1\n\n## Before vs after\n\n" + GOOD + "\n" + GOOD

# ---- P1 — the CLI, no server -------------------------------------------------------------------------------------------
C1 = mkrepo("c1", EMPTY_SPEC)
for name, spec, line in (("an empty first block", EMPTY_SPEC, 5), ("a blank second block", BLANK_SPEC, 10),
                         ("a spec that is not UTF-8", BAD_UTF8, 12)):
    write_spec(C1, spec)
    rc, data, lines, txt = cli(C1, "publish", "--from-spec")
    check(f"P1 --from-spec with {name}: exit 1, one JSON object, the error names {SPEC_REL}:{line}, no traceback",
          rc == 1 and len(lines) == 1 and f"{SPEC_REL}:{line}" in str(data.get("error", "")) and "Traceback" not in txt, txt)
check("P1 no graph was written by a spec that does not convert",
      not os.path.exists(os.path.join(C1, "docs/cascade/canvas/05b-s1/graph.json")))
# R2.2 order: the protection check comes before the conversion, so over an agent graph the status is named, not a line
ctxf, gf = os.path.join(TMP, "ctx.json"), os.path.join(TMP, "graph.json")
cli(C1, "context", "--output", ctxf)
ctx = json.load(open(ctxf))
node = {"id": "agent1", "title": "agent", "kind": "service", "x": 10, "y": 10, "description": "", "source_refs": [],
        "law_ids": [], "ac_ids": []}
json.dump({"schema_version": 1, "title": "agent", "spec_ref": SPEC_REL, "source_tree_fingerprint": ctx["source_tree_fingerprint"],
           "views": {"before": {"nodes": [node], "edges": []}, "after": {"nodes": [node], "edges": []}}}, open(gf, "w"))
rc, data, lines, txt = cli(C1, "publish", "--file", gf, "--context", ctxf)
check("P1 fixture: an agent publish makes revision 1", rc == 0 and data.get("revision") == 1, txt)
rc, data, lines, txt = cli(C1, "publish", "--from-spec")
check("P1 over an agent_published graph a spec that is not UTF-8 names agent_published and no line (R2.2 order)",
      rc == 1 and "agent_published" in txt and f"{SPEC_REL}:" not in txt and "Traceback" not in txt, txt)

# ---- P2/P3 — the server -----------------------------------------------------------------------------------------------
W1 = mkrepo("w1", EMPTY_SPEC)
rc, data, lines, txt = cli(W1, "serve")
check("P2 fixture: serve starts", rc == 0, txt)
info = json.load(open(os.path.join(W1, ".cascade", "canvas", "server.json")))
PORT, TOKEN = info["port"], info["bearer_token"]
AUTH = {"Authorization": f"Bearer {TOKEN}"}
EVENTS, STOP = [], threading.Event()

def req(method, path, raw=None):
    c = http.client.HTTPConnection("127.0.0.1", PORT, timeout=10)
    h = dict(AUTH)
    if raw is not None:
        h["Content-Type"] = "application/json"
    try:
        c.request(method, path, body=raw, headers=h)
        r = c.getresponse()
        b = r.read()
    except (OSError, http.client.HTTPException) as exc:
        return None, {"dropped": type(exc).__name__}
    finally:
        c.close()
    try:
        return r.status, (json.loads(b) if b else {})
    except ValueError:
        return r.status, {"raw": b.decode("utf-8", "replace")}

def sse_reader():
    s = socket.create_connection(("127.0.0.1", PORT), timeout=0.5)
    s.sendall((f"GET /api/events HTTP/1.1\r\nHost: 127.0.0.1:{PORT}\r\nAuthorization: Bearer {TOKEN}\r\n"
               "Accept: text/event-stream\r\n\r\n").encode())
    while not STOP.is_set():
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            continue
        except OSError:
            break
        if not chunk:
            break
        EVENTS.append(chunk.decode("utf-8", "replace"))
    s.close()

def events_after(start, name):
    """The data objects of each `name` event after offset `start` of the stream text."""
    text = "".join(EVENTS)[start:]
    out = []
    for m in re.finditer(r"event: (\S+)\ndata: (.*)\n", text):
        if m.group(1) == name:
            try:
                out.append(json.loads(m.group(2)))
            except ValueError:
                out.append({})
    return out

def wait_for(fn, timeout=5.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        v = fn()
        if v:
            return v
        time.sleep(0.1)
    return fn()

def spec_errors():
    return [e for e in (req("GET", "/api/delivery")[1].get("checkpoint_errors") or []) if e.get("source") == "spec"]

threading.Thread(target=sse_reader, daemon=True).start()
time.sleep(0.4)

got = wait_for(lambda: [e for e in spec_errors() if e.get("line") == 5])
check("P1 the watcher reports the empty block once as a spec checkpoint_error with line 5", len(got) == 1, spec_errors())
time.sleep(3.0)
check("P1 three seconds later the empty block is still reported once, not at each poll",
      len([e for e in spec_errors() if e.get("line") == 5]) == 1, spec_errors())
st, body = req("POST", "/api/spec-publish")
check("P1 POST /api/spec-publish over the empty block gets 400 JSON with line 5", st == 400 and body.get("line") == 5,
      (st, body))
write_spec(W1, BAD_UTF8)
got = wait_for(lambda: [e for e in spec_errors() if e.get("line") == 12 and "UTF-8" in str(e.get("error"))])
check("P1 the watcher reports a spec that is not UTF-8 as a spec checkpoint_error with line 12", len(got) == 1,
      spec_errors())
time.sleep(3.0)
check("P1 three seconds later the UTF-8 error is still reported once",
      len([e for e in spec_errors() if e.get("line") == 12]) == 1, spec_errors())
st, body = req("POST", "/api/spec-publish")
check("P1 POST /api/spec-publish over a spec that is not UTF-8 gets 400 JSON with line 12",
      st == 400 and body.get("line") == 12, (st, body))
write_spec(W1, GOOD_SPEC)
check("P1 the watcher is still alive: a good spec then publishes revision 1",
      wait_for(lambda: os.path.exists(os.path.join(W1, "docs/cascade/canvas/05b-s1/graph.json"))), "no graph")

# P2 — hop-state changes
mark = len("".join(EVENTS))
set_hop(W1, "EXECUTE")
got = wait_for(lambda: events_after(mark, "context_updated"), 4.0)
check("P2 a hop-state change sends context_updated with the new hop within 4 s",
      bool(got) and got[-1].get("hop") == "EXECUTE" and got[-1].get("stage") == "05b" and got[-1].get("slice") == "s1",
      got or "".join(EVENTS)[mark:][:300])
mark = len("".join(EVENTS))
time.sleep(2.5)
check("P2 no context_updated without a hop-state change", events_after(mark, "context_updated") == [],
      events_after(mark, "context_updated"))
mark = len("".join(EVENTS))
subprocess.run(["git", "-C", W1, "switch", "-q", "-c", "feature-x"], check=True)
got = wait_for(lambda: [e for e in events_after(mark, "context_updated") if e.get("branch") == "feature-x"], 4.0)
check("P4 a branch switch sends context_updated with the new branch within 4 s", bool(got),
      events_after(mark, "context_updated") or "".join(EVENTS)[mark:][:300])

# P3 — agent state
st, agent = req("GET", "/api/agent")
check("P3 GET /api/agent keeps its fields and is disconnected before a connect",
      st == 200 and agent.get("mode") == "disconnected" and agent.get("connected") is False
      and {"host", "session_id", "paused", "busy", "blocked_reason", "pending_approvals", "auto_delivery"} <= set(agent),
      (st, agent))
rc, data, lines, txt = cli(W1, "probe", "--host", "codex", "--live")
check("P3 fixture: the fake Codex host passes the live probe", rc == 0, txt)
mark = len("".join(EVENTS))
rc, data, lines, txt = cli(W1, "start", "--host", "codex")
check("P3 fixture: start connects the fake Codex host", rc == 0 and data.get("session_id"), txt)
got = wait_for(lambda: [e for e in events_after(mark, "agent_state") if e.get("mode") == "connected"], 5.0)
check("P3 the connect sends agent_state with mode connected and the host within 5 s",
      bool(got) and got[-1].get("host") == "codex" and got[-1].get("connected") is True,
      got or "".join(EVENTS)[mark:][:300])
mark = len("".join(EVENTS))
st, body = req("POST", "/api/agent/pause")
got = wait_for(lambda: [e for e in events_after(mark, "agent_state") if e.get("paused") is True], 4.0)
check("P3 a pause sends agent_state with paused true within 4 s", st == 200 and bool(got), (st, body, got))
check("P3 the agent_state event carries no secret", TOKEN not in "".join(EVENTS), "bearer token in the stream")
st, body = req("PUT", "/api/graph", json.dumps({"graph": json.load(open(gf)), "author_role": [], "base_revision": 0,
                                                "base_document_hash": "", "client_request_id": "p4-role"}))
check("P4 PUT /api/graph with a list as author_role gets 400 JSON, not a dropped connection",
      st == 400 and "author_role" in str(body.get("error")), (st, body))
STOP.set()

# P4 — R3.2: an error that is not a converter error (here a read-only slice directory) records nothing, and the next
# poll tries again, so the graph appears once the directory is writable, with no spec edit
W2 = mkrepo("w2", GOOD_SPEC)
SLICE2 = os.path.join(W2, "docs/cascade/canvas/05b-s1")
os.makedirs(SLICE2)
os.chmod(SLICE2, 0o555)
rc, data, lines, txt = cli(W2, "serve")
check("P4 fixture: serve starts with a read-only slice directory", rc == 0, txt)
info = json.load(open(os.path.join(W2, ".cascade", "canvas", "server.json")))
PORT, TOKEN = info["port"], info["bearer_token"]
AUTH = {"Authorization": f"Bearer {TOKEN}"}
time.sleep(2.5)
check("P4 while the directory is read-only there is no graph and no spec checkpoint_error (R3.2 records nothing)",
      not os.path.exists(os.path.join(SLICE2, "graph.json")) and spec_errors() == [], spec_errors())
st, body = req("POST", "/api/spec-publish")
check("P4 POST /api/spec-publish over a write error gets one JSON 500 that names no local path",
      st == 500 and "error" in body and TMP not in str(body), (st, body))
os.chmod(SLICE2, 0o755)
check("P4 with no spec edit, the next polls publish the graph once the directory is writable",
      wait_for(lambda: os.path.exists(os.path.join(SLICE2, "graph.json")), 4.0), "no graph after the restore")
check("P4 still no spec checkpoint_error after the recovery", spec_errors() == [], spec_errors())

# P4 — the CLI prints one JSON object for an unexpected error (patched command, in process)
import contextlib, io
sys.path.insert(0, ROOT)
from canvas import cli as cli_mod
def _boom(args, repo):
    return [][0]
cli_mod.cmd_status = _boom
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    code = cli_mod.main(["status", "--repo", W2])
lines = [l for l in buf.getvalue().splitlines() if l.strip()]
check("P4 an unexpected error in a CLI command is one JSON object with an error and exit 1",
      code == 1 and len(lines) == 1 and "IndexError" in json.loads(lines[0]).get("error", ""), (code, buf.getvalue()))

js = open(os.path.join(ROOT, "canvas/public/review.js"), encoding="utf-8").read()
m = re.search(r"function renderAgentStatus\(\) \{(.*?)\n  \}", js, re.S)
body = m.group(1) if m else ""
check("P3 the footer shows paused, busy or idle and the blocked reason from the agent state (textContent only)",
      all(w in body for w in ("paused", "busy", "idle", "blocked_reason", "textContent")) and "innerHTML" not in body, body[:300])
for ev in ("context_updated", "agent_state"):
    check(f"P2/P3 the page reloads its snapshot on {ev}",
          re.search(r"addEventListener\('" + ev + r"',\s*\(\)\s*=>\s*safeReload\(\)\)", js) is not None)
PY
rc=$?
[[ $rc -eq 0 ]] || echo "FAIL    the punch checks ran to the end (python exit $rc)" >> "$OUT"
cat "$OUT"
pass="$(grep -c '^PASS' "$OUT")"
fail="$(grep -c '^FAIL' "$OUT")"
echo "T120 PUNCH $pass/$((pass + fail))"
[[ "$fail" -eq 0 && "$pass" -gt 0 ]]
