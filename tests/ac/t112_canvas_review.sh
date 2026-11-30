#!/usr/bin/env bash
# Acceptance tests for 05b slice t112-canvas-review (C1 — connected canvas review).
# Frozen oracle written at GENERATE; EXECUTE builds against it and does not edit it.
# Covers AC-01–AC-06, AC-12, AC-14–AC-17 from docs/cascade/canvas-spec.md.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}"

TMP="$(mktemp -d)"
REPOS=()
cleanup() {
  for r in "${REPOS[@]:-}"; do
    python3 -m canvas serve-stop --repo "$r" >/dev/null 2>&1 || true
    python3 -m canvas stop --repo "$r" >/dev/null 2>&1 || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

fail=0
t() {
  local id="$1" ok="$2" label="$3"
  if [[ "$ok" -eq 1 ]]; then echo "PASS  $id  $label"
  else echo "FAIL  $id  $label"; fail=1; fi
}

# Fake Codex C1 host on PATH (streaming deltas + checkpoint replies, zero network/auth)
BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/codex" <<SH
#!/usr/bin/env bash
exec python3 -B "$ROOT/tests/fixtures/t112/fake_codex_c1.py" "\$@"
SH
chmod +x "$BIN/codex"
export PATH="$BIN:$PATH"

# Fake browser launcher for deterministic rate-limited auto-open checks
OPEN_LOG="$TMP/open.log"
cat > "$BIN/fake-open" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$1" >> "$OPEN_LOG"
SH
chmod +x "$BIN/fake-open"
export CANVAS_OPEN_CMD="$BIN/fake-open"

mkrepo() {
  local d="$1"
  mkdir -p "$d/docs/cascade/laws" "$d/.cascade" "$d/src" "$d/.claude/hooks" "$d/.ssh" "$d/tests/inv"
  git -C "$d" init -q -b main
  git -C "$d" config user.email "test@example.com"
  git -C "$d" config user.name "test"
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$d/docs/cascade/hop-state.md"
  printf '# Envelope\n\n<EDIT>\n### D1 — sample law MUST hold\ncheck:  true\nbreak:  false\n</EDIT>\n' > "$d/docs/cascade/envelope.md"
  printf '<EDIT>\n### D2 — shard law MUST hold\ncheck:  true\nbreak:  false\n</EDIT>\n' > "$d/docs/cascade/laws/sample.md"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$d/tests/inv/test_D1.sh"
  cat > "$d/docs/cascade/05b-s1-critique.md" <<'MD'
## Brief
| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | Check boundary | `src/app.py:1` |
## Spec
| C# | severity | finding | evidence |
|---|---|---|---|
## Dispositions
| C# | DISPOSITION |
|---|---|
| C1 | fixed in spec |
MD
  printf 'def hello():\n    return "ok"\n' > "$d/src/app.py"
  printf 'SECRET=supersecret\n' > "$d/.env"
  printf 'PRIVATE KEY DATA\n' > "$d/.ssh/id_ed25519"
  printf '\x00\x01\x02binary\xff' > "$d/src/bin.dat"
  python3 -c 'print("\n".join(f"line {i}" for i in range(1, 260)))' > "$d/src/long.txt"
  python3 -c 'print("x" * 40000)' > "$d/src/wide.txt"
  ln -s /etc/hosts "$d/src/escape.txt"
  git -C "$d" add docs/ tests/ src/app.py src/long.txt src/wide.txt
  git -C "$d" commit -qm init
  printf 'deadbeef docs/cascade/hop-state.md\n' > "$d/.git/cascade-human-ok"
  REPOS+=("$d")
}

# ---------- AC1: launch, 127.0.0.1 binding, static CSP, auth, Origin/Host checks, single writer ----------
ok=1
R1="$TMP/r1"; mkrepo "$R1"
srv_out="$(python3 -m canvas serve --repo "$R1" --no-open 2>&1)"; srv_rc=$?
[[ "$srv_rc" -eq 0 ]] || { ok=0; echo "  serve failed: $srv_out"; }
srv2_out="$(python3 -m canvas serve --repo "$R1" --no-open 2>&1)" && { ok=0; echo "  second server allowed: $srv2_out"; }
[[ "$srv2_out" == *busy* ]] || { ok=0; echo "  second server did not report busy: $srv2_out"; }

python3 - "$R1" "$srv_out" <<'PY' || ok=0
import http.client, json, os, stat, sys
repo, raw = sys.argv[1], sys.argv[2]
info = json.loads(raw)
assert info["url"].startswith("http://127.0.0.1:"), info
conn_file = os.path.join(repo, ".cascade", "canvas", "server.json")
assert os.path.isfile(conn_file), "missing server.json"
mode = stat.S_IMODE(os.stat(conn_file).st_mode)
assert mode == 0o600, f"server.json mode {oct(mode)} != 0o600"
cfg = json.load(open(conn_file))
token, secret = cfg["bearer_token"], cfg["launch_secret"]
assert token and secret and token not in raw and secret not in raw, "secrets missing or leaked"
port = info["port"]
origin = f"http://127.0.0.1:{port}"

def req(method, path, headers=None, body=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    h = dict(headers or {})
    data = json.dumps(body).encode() if body is not None else None
    if data is not None:
        h.setdefault("Content-Type", "application/json")
    c.request(method, path, body=data, headers=h)
    r = c.getresponse(); raw_b = r.read()
    hdrs = {k.lower(): v for k, v in r.getheaders()}
    c.close()
    return r.status, hdrs, raw_b

# Static HTML, CSS, JS served with restrictive CSP and security headers
for spath, ctype in (("/", "text/html"), ("/style.css", "text/css"), ("/review.js", "javascript")):
    st, hdrs, b = req("GET", spath)
    assert st == 200 and ctype in hdrs.get("content-type", "") and len(b) > 20, (spath, st, hdrs)
    assert "default-src 'self'" in hdrs.get("content-security-policy", ""), (spath, hdrs)
    assert hdrs.get("x-content-type-options") == "nosniff", hdrs

# Unauthenticated API read -> 401
st, hdrs, _ = req("GET", "/api/context")
assert st == 401 and "access-control-allow-origin" not in hdrs, (st, hdrs)

# Foreign Origin, null Origin, wrong Host -> 403
for hdr in (
    {"Authorization": f"Bearer {token}", "Origin": "https://evil.example"},
    {"Authorization": f"Bearer {token}", "Origin": "null"},
    {"Host": "evil.example:80", "Authorization": f"Bearer {token}"},
):
    st, _, _ = req("GET", "/api/context", hdr)
    assert st == 403, (hdr, st)

# Bootstrap: missing Origin -> 403, foreign Origin -> 403
st, _, _ = req("POST", "/api/session", {}, {"launch_secret": secret})
assert st == 403, f"missing Origin on /api/session gave {st}"
st, _, _ = req("POST", "/api/session", {"Origin": "https://evil.example"}, {"launch_secret": secret})
assert st == 403, f"foreign Origin on /api/session gave {st}"

# Valid bootstrap sets HttpOnly SameSite=Strict cookie; replay returns 401
st, hdrs, b = req("POST", "/api/session", {"Origin": origin}, {"launch_secret": secret})
assert st == 200 and json.loads(b).get("authenticated") is True, (st, b)
cookie = hdrs.get("set-cookie", "")
assert "HttpOnly" in cookie and "SameSite=Strict" in cookie and "bdd_canvas_session=" in cookie, cookie
st2, _, _ = req("POST", "/api/session", {"Origin": origin}, {"launch_secret": secret})
assert st2 == 401, f"replayed launch_secret gave {st2}"

# Cookie-authenticated mutation without Origin -> 403
sess_cookie = cookie.split(";", 1)[0]
st, _, _ = req("POST", "/api/feedback", {"Cookie": sess_cookie}, {"action": "comment"})
assert st == 403, f"cookie mutation without Origin gave {st}"

# Cookie-authenticated GET /api/agent leaks no secrets and labels disconnected mode
st, _, b = req("GET", "/api/agent", {"Cookie": sess_cookie, "Origin": origin})
assert st == 200, (st, b)
agent = json.loads(b)
assert agent["mode"] == "disconnected" and agent["connected"] is False and agent["auto_delivery"] is False, agent
assert token not in b.decode() and secret not in b.decode(), "secret leaked in /api/agent"
PY
python3 -m canvas serve-stop --repo "$R1" >/dev/null 2>&1 || ok=0
[[ ! -e "$R1/.cascade/canvas/server.json" ]] || { ok=0; echo "  server.json left after serve-stop"; }
python3 - "$R1" <<'PY' || ok=0
import json, subprocess, sys
from pathlib import Path
from canvas.server import read_server_info
repo = Path(sys.argv[1])
p = subprocess.Popen([sys.executable, "-c", "pass"])
p.wait()
stale = repo / ".cascade/canvas/server.json"
stale.write_text(json.dumps({"pid": p.pid, "port": 1, "bearer_token": "x"}) + "\n", encoding="utf-8")
assert read_server_info(repo) is None, "stale dead-PID server.json treated as live"
stale.unlink()
PY
t AC1 "$ok" "127.0.0.1 bind, static CSP, 0600 server.json, Host/Origin/auth checks, one-time cookie bootstrap, single writer"

# ---------- AC2: Graph publish (stopped & running), live document_hash, strict schema/limits, query traversal ----------
ok=1
R2="$TMP/r2"; mkrepo "$R2"
ctx2="$TMP/ctx2.json"
python3 -m canvas context --repo "$R2" --output "$ctx2" >/dev/null || ok=0
python3 - "$ctx2" "$TMP/valid_graph.json" <<'PY' || ok=0
import json, sys
ctx = json.load(open(sys.argv[1]))
valid_graph = {
    "schema_version": 1, "title": "Slice s1 Design", "spec_ref": "docs/cascade/05b-s1.md",
    "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {
        "before": {
            "nodes": [{"id": "n0", "title": "Old", "kind": "service", "x": 10, "y": 20,
                       "description": "Before", "source_refs": [], "law_ids": [], "ac_ids": []}],
            "edges": [],
        },
        "after": {
            "nodes": [
                {"id": "n1", "title": "Server", "kind": "service", "x": 100, "y": 100,
                 "description": "Main server", "source_refs": [{"path": "src/app.py", "start_line": 1, "end_line": 2}],
                 "law_ids": ["D1"], "ac_ids": ["AC-01"]},
                {"id": "n2", "title": "Store", "kind": "storage", "x": 300, "y": 100,
                 "description": "Store", "source_refs": [], "law_ids": [], "ac_ids": ["AC-02"]},
            ],
            "edges": [{"id": "e1", "from": "n1", "to": "n2", "label": "writes", "delivery": "direct"}],
        },
    },
}
json.dump(valid_graph, open(sys.argv[2], "w"))
PY

# Stopped-server CLI publish (direct CanvasStore path) -> rev 1
pub_stop="$(python3 -m canvas publish --repo "$R2" --file "$TMP/valid_graph.json" --context "$ctx2" 2>&1)" \
  || { ok=0; echo "  stopped-server publish failed: $pub_stop"; }

# Now start server and verify validation limits, live document_hash, and query-param traversal on an EXISTING graph
python3 -m canvas serve --repo "$R2" --no-open >/dev/null || ok=0
ctx2b="$TMP/ctx2b.json"
python3 -m canvas context --repo "$R2" --output "$ctx2b" >/dev/null || ok=0
python3 - "$R2" "$ctx2b" "$TMP/valid_graph.json" "$pub_stop" <<'PY' || ok=0
import hashlib, http.client, json, os, sys
repo, ctx_path, g_path, pub_raw = sys.argv[1:5]
ctx = json.load(open(ctx_path))
valid_graph = json.load(open(g_path))
pub = json.loads(pub_raw)
gfile = os.path.join(repo, "docs/cascade/canvas/05b-s1/graph.json")
disk_bytes = open(gfile, "rb").read()
disk_sha = hashlib.sha256(disk_bytes).hexdigest()
assert pub["revision"] == 1 and pub["document_hash"] == disk_sha, (pub, disk_sha)
assert "document_hash" not in json.loads(disk_bytes).get("context", {}), "document_hash must not be embedded inside graph.json"
assert ctx["graph_revision"] == 1 and ctx["graph_hash"] == disk_sha, ctx

cfg = json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))
port, token = cfg["port"], cfg["bearer_token"]
exp_ctx = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}

def raw_req(method, path, raw_bytes):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
    c.request(method, path, body=raw_bytes, headers={
        "Authorization": f"Bearer {token}", "Content-Type": "application/json",
    })
    r = c.getresponse(); b = r.read(); c.close()
    return r.status, b

# GET /api/graph returns rev 1 + matching live document_hash; traversal query params MUST fail 400/403 (NOT 404!)
st, b = raw_req("GET", "/api/graph", None)
g_got = json.loads(b)
assert st == 200 and g_got["context"]["revision"] == 1 and g_got["document_hash"] == disk_sha, g_got
st, _ = raw_req("GET", "/api/graph?repo=/etc&slice=../outside", None)
assert st in (400, 403), f"traversal query param on existing graph gave {st} (must be 400/403)"

def put_graph(graph, rid):
    return raw_req("PUT", "/api/graph", json.dumps({
        "base_revision": 1, "base_document_hash": disk_sha, "expected_context": exp_ctx,
        "client_request_id": rid, "graph": graph,
    }).encode())

# Invalid cases must fail 400/413 without modifying rev 1
bad_cases = [
    ("schema_version", {**valid_graph, "schema_version": 2}, (400,)),
    ("unknown_field", {**valid_graph, "bogus": 1}, (400,)),
    ("dup_node", {**valid_graph, "views": {**valid_graph["views"], "before": {
        "nodes": [valid_graph["views"]["before"]["nodes"][0], valid_graph["views"]["before"]["nodes"][0]], "edges": []}}}, (400,)),
    ("dup_edge", {**valid_graph, "views": {**valid_graph["views"], "after": {
        "nodes": valid_graph["views"]["after"]["nodes"],
        "edges": [valid_graph["views"]["after"]["edges"][0], valid_graph["views"]["after"]["edges"][0]]}}}, (400,)),
    ("dangling_edge", {**valid_graph, "views": {**valid_graph["views"], "after": {
        "nodes": valid_graph["views"]["after"]["nodes"],
        "edges": [{"id": "e_bad", "from": "n1", "to": "missing", "label": "x", "delivery": "direct"}]}}}, (400,)),
    ("bool_coord", {**valid_graph, "views": {**valid_graph["views"], "before": {
        "nodes": [{**valid_graph["views"]["before"]["nodes"][0], "x": True}], "edges": []}}}, (400,)),
    ("too_many_nodes", {**valid_graph, "views": {**valid_graph["views"], "before": {
        "nodes": [{**valid_graph["views"]["before"]["nodes"][0], "id": f"nx_{i}"} for i in range(1001)], "edges": []}}}, (400, 413)),
    ("too_many_edges", {**valid_graph, "views": {**valid_graph["views"], "after": {
        "nodes": valid_graph["views"]["after"]["nodes"],
        "edges": [{"id": f"ex_{i}", "from": "n1", "to": "n2", "label": "x", "delivery": "direct"} for i in range(4001)]}}}, (400, 413)),
]
for name, bg, allowed in bad_cases:
    st, b = put_graph(bg, f"bad-{name}")
    assert st in allowed, f"{name} returned {st}: {b}"

# NaN coordinate -> 400; malformed JSON -> 400
nan_body = json.dumps({
    "base_revision": 1, "base_document_hash": disk_sha, "expected_context": exp_ctx, "client_request_id": "bad-nan",
    "graph": {**valid_graph, "views": {**valid_graph["views"], "before": {
        "nodes": [{**valid_graph["views"]["before"]["nodes"][0], "x": 123456}], "edges": []}}},
}).replace("123456", "NaN").encode()
assert raw_req("PUT", "/api/graph", nan_body)[0] == 400
assert raw_req("PUT", "/api/graph", b"{not json")[0] == 400
# Oversize >8 MiB graph -> 413; >2 MiB feedback -> 413; >64 KiB message -> 413
assert raw_req("PUT", "/api/graph", b" " * (8 * 1024 * 1024 + 64))[0] == 413
assert raw_req("POST", "/api/feedback", b" " * (2 * 1024 * 1024 + 64))[0] == 413
big_msg = json.dumps({
    "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
    "client_request_id": "big-msg", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
    "author_role": "human", "author_label": "h", "body": "a" * 66000, "observed_graph_revision": 1,
}).encode()
assert raw_req("POST", "/api/feedback", big_msg)[0] == 413
assert hashlib.sha256(open(gfile, "rb").read()).hexdigest() == disk_sha, "invalid request mutated graph.json"
PY
python3 -m canvas serve-stop --repo "$R2" >/dev/null 2>&1
t AC2 "$ok" "stopped/running publish, live document_hash, strict schema/dup-edge/NaN/4000-edge/8MiB/2MiB/64KiB limits, query traversal"

# ---------- AC3: Connected seamless journey (ask -> agent checkpoint -> auto-open -> live SSE stream -> blockers -> approve -> cancel -> 429 -> crash reconcile) ----------
ok=1
R3="$TMP/r3"; mkrepo "$R3"
export FAKE_CODEX_STATE="$TMP/codex_c1_3.json"
: > "$OPEN_LOG"

# Verify build_prompt carries GRAPH_JSON_BASE64 contract AND ClaudeCodeAdapter carries --include-partial-messages + text_delta
python3 - <<'PY' || ok=0
from canvas.bridge import build_prompt
from canvas.adapters.claude_code import ClaudeCodeAdapter

prompt = build_prompt("b_test", [{"message_id": "m_1", "anchor_id": "a1", "thread_id": "th1", "body": "check"}])
assert "GRAPH_JSON_BASE64" in prompt and "[BATCH:b_test]" in prompt, prompt

cc = ClaudeCodeAdapter()
cmd = cc.command()
assert "--include-partial-messages" in cmd and "--replay-user-messages" in cmd, cmd
assert not any(f in cmd for f in ("--bare", "--dangerously-skip-permissions", "--allow-dangerously-skip-permissions")), cmd
deltas = []
cc.on_event = lambda kind, **kw: deltas.append((kind, kw)) if kind == "text_delta" else None
cc._on_message({"type": "user", "uuid": "u1", "message": {"role": "user", "content": "hi"}})
cc._on_message({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "part1 "}}})
cc._on_message({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "part2"}}})
assert [d[1]["delta"] for d in deltas] == ["part1 ", "part2"], deltas
# Also verify assistant fallback delta when no stream_event was emitted
deltas.clear()
cc._on_message({"type": "user", "uuid": "u2", "message": {"role": "user", "content": "hi2"}})
cc._on_message({"type": "assistant", "uuid": "a2", "message": {"role": "assistant", "content": [{"type": "text", "text": "fallback chunk"}]}})
assert [d[1]["delta"] for d in deltas] == ["fallback chunk"], deltas
PY

python3 -m canvas probe --repo "$R3" --host codex --live >/dev/null || { ok=0; echo "  probe failed"; }
s3="$(python3 -m canvas start --repo "$R3" --host codex --serve --open 2>&1)" || { ok=0; echo "  start --serve failed: $s3"; }
sid3="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["session_id"])' "$s3")"

# Seed initial graph checkpoint in fake_codex_c1 and trigger it via terminal `canvas ask` (no manual PUT /api/graph or tick!)
python3 - "$R3" "$FAKE_CODEX_STATE" <<'PY' || ok=0
import base64, json, sys
from pathlib import Path
from canvas.context import read_context
repo, cs_path = Path(sys.argv[1]), sys.argv[2]
ctx = read_context(repo)
g1 = {
    "schema_version": 1, "title": "Agent Initial Review Graph", "spec_ref": "docs/cascade/05b-s1.md",
    "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {
        "before": {"nodes": [{"id": "b1", "title": "Before", "kind": "service", "x": 10, "y": 10, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []},
        "after": {"nodes": [{"id": "a1", "title": "Bridge", "kind": "service", "x": 100, "y": 80, "description": "v1",
                             "source_refs": [{"path": "src/app.py", "start_line": 1, "end_line": 2}], "law_ids": ["D1"], "ac_ids": ["AC-03"]}], "edges": []},
    },
}
cs = json.load(open(cs_path))
cs["stream_delay_s"] = 0.08
cs["checkpoint_graph_b64"] = base64.b64encode(json.dumps(g1).encode()).decode()
cs["checkpoint_consumed"] = False
json.dump(cs, open(cs_path, "w"))
PY
ask_out="$(python3 -m canvas ask --repo "$R3" --body "Publish the initial review graph" 2>&1)" || { ok=0; echo "  canvas ask failed: $ask_out"; }

python3 - "$R3" "$OPEN_LOG" "$FAKE_CODEX_STATE" <<'PY' || ok=0
import base64, hashlib, http.client, json, os, subprocess, sys, threading, time
repo, open_log, cs_path = sys.argv[1:4]
cfg = json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))
port, token = cfg["port"], cfg["bearer_token"]

def api(method, path, body=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
    h = {"Authorization": f"Bearer {token}"}
    data = json.dumps(body).encode() if body is not None else None
    if data is not None:
        h["Content-Type"] = "application/json"
    c.request(method, path, body=data, headers=h)
    r = c.getresponse(); b = r.read(); c.close()
    return r.status, json.loads(b) if b else {}

# Wait for agent-emitted rev 1 graph AND rate-limited auto-open (zero manual PUT/tick!)
deadline = time.monotonic() + 15.0
gr1 = None
while time.monotonic() < deadline:
    st, g = api("GET", "/api/graph")
    if st == 200 and g["context"]["revision"] == 1 and g["title"] == "Agent Initial Review Graph":
        gr1 = g
        break
    time.sleep(0.1)
assert gr1 is not None, "agent checkpoint graph rev 1 was not published automatically from canvas ask"
time.sleep(0.2)
opens = [l for l in open(open_log).read().splitlines() if l.strip()]
assert len(opens) == 1 and "#launch=" in opens[0], f"expected 1 auto-open, got {opens}"

# Verify GET /api/context exposes laws (D1, D2), critique (C1), source_refs list, and idle makes 0 calls
st, ctx = api("GET", "/api/context")
assert st == 200 and any(l["id"] == "D1" for l in ctx["laws"]) and any(c["id"] == "C1" for c in ctx["critique"]), ctx
assert isinstance(ctx["source_refs"], list) and any(s["path"] == "src/app.py" for s in ctx["source_refs"]), ctx
exp_ctx = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
calls_idle = json.load(open(cs_path))["turn_start_calls"]
time.sleep(0.4)
assert json.load(open(cs_path))["turn_start_calls"] == calls_idle, "idle server made model calls"

# Prepare rev 2 checkpoint graph + slower stream delay so we observe live SSE delivery_delta BEFORE completion
g2 = {
    "schema_version": 1, "title": "Updated After Browser Question", "spec_ref": "docs/cascade/05b-s1.md",
    "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": gr1["views"],
}
cs = json.load(open(cs_path))
cs["stream_delay_s"] = 0.08
cs["checkpoint_graph_b64"] = base64.b64encode(json.dumps(g2).encode()).decode()
cs["checkpoint_consumed"] = False
json.dump(cs, open(cs_path, "w"))

# Listen to SSE with timestamps to prove delivery_delta arrives BEFORE feedback_updated (streaming while in flight!)
sse_events = []
sse_stop = threading.Event()
def listen_sse():
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    c.request("GET", "/api/events", headers={"Authorization": f"Bearer {token}"})
    r = c.getresponse(); ev_name = "message"
    while not sse_stop.is_set():
        line = r.fp.readline()
        if not line:
            break
        s = line.decode("utf-8", "replace").strip()
        if s.startswith("event:"):
            ev_name = s.split(":", 1)[1].strip()
        elif s.startswith("data:"):
            try:
                sse_events.append((ev_name, time.monotonic(), json.loads(s.split(":", 1)[1].strip())))
            except ValueError:
                pass
    c.close()

threading.Thread(target=listen_sse, daemon=True).start()
time.sleep(0.15)

# Hash ALL protected BDD paths before posting comment containing "approved"
protected = [
    os.path.join(repo, "docs/cascade/hop-state.md"),
    os.path.join(repo, "docs/cascade/envelope.md"),
    os.path.join(repo, "docs/cascade/laws/sample.md"),
    os.path.join(repo, "tests/inv/test_D1.sh"),
    os.path.join(repo, ".git/cascade-human-ok"),
]
before_hashes = {p: hashlib.sha256(open(p, "rb").read()).hexdigest() for p in protected}

st, sub = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
    "client_request_id": "q-seamless-1", "view": "after", "anchor_kind": "node", "anchor_id": "a1",
    "author_role": "human", "author_label": "reviewer",
    "body": "approved — explain Bridge and update diagram", "observed_graph_revision": 1,
})
assert st == 201 and sub["delivery_status"] == "queued" and sub["bdd_acceptance"] is False, (st, sub)

deadline = time.monotonic() + 15.0
done_ok = False
while time.monotonic() < deadline:
    _, fb = api("GET", "/api/feedback")
    _, gr = api("GET", "/api/graph")
    if (fb["threads"] and fb["threads"][0]["state"] == "answered"
            and len([m for m in fb["threads"][0]["messages"] if m["author_role"] == "agent"]) == 1
            and gr["context"]["revision"] == 2 and gr["title"] == "Updated After Browser Question"):
        done_ok = True
        break
    time.sleep(0.1)
sse_stop.set()
assert done_ok, f"seamless browser question did not complete; fb={fb} gr={gr}"

# Rate-limited auto-open: rev 2 in same checkpoint must NOT trigger a second browser open
assert len([l for l in open(open_log).read().splitlines() if l.strip()]) == 1, "auto-open fired twice in same checkpoint"

# Verify live SSE delta arrived BEFORE completion and numeric latency metrics were recorded
deltas = [e for e in sse_events if e[0] == "delivery_delta" and e[2].get("delta")]
fb_ups = [e for e in sse_events if e[0] == "feedback_updated"]
assert deltas and fb_ups and deltas[0][1] <= fb_ups[-1][1], (deltas[:2], fb_ups[:2])
_, dlv = api("GET", "/api/delivery")
lat = next((x for x in dlv["latencies"] if x.get("message_id") == sub["message_id"]), None)
assert lat and all(isinstance(lat.get(k), (int, float)) and lat[k] >= 0 for k in ("receipt_ms", "dispatch_ms", "first_delta_ms", "answered_ms")), dlv
assert {p: hashlib.sha256(open(p, "rb").read()).hexdigest() for p in protected} == before_hashes, "protected BDD files mutated"

# Malformed checkpoint preserves rev 2 and surfaces checkpoint_error
cs = json.load(open(cs_path))
cs["stream_delay_s"] = 0.01
cs["checkpoint_malformed"] = True
cs["checkpoint_consumed"] = False
json.dump(cs, open(cs_path, "w"))
_, fb_now = api("GET", "/api/feedback")
st, _ = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": fb_now["revision"], "base_document_hash": fb_now["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "q-malformed-cp", "view": "after", "anchor_kind": "node",
    "anchor_id": "a1", "author_role": "human", "author_label": "reviewer",
    "body": "bad checkpoint", "observed_graph_revision": 2,
})
assert st == 201
deadline = time.monotonic() + 15.0
while time.monotonic() < deadline:
    _, dlv2 = api("GET", "/api/delivery")
    if dlv2.get("checkpoint_errors"):
        break
    time.sleep(0.1)
assert dlv2.get("checkpoint_errors"), f"malformed checkpoint not reported: {dlv2}"
assert api("GET", "/api/graph")[1]["context"]["revision"] == 2, "malformed checkpoint overwrote rev 2"

# Blockers: HALT, awaiting_signature, pause, native_approval (+ async completion after canvas approve!), in-flight cancel
cs = json.load(open(cs_path)); cs["checkpoint_malformed"] = False; cs["checkpoint_graph_b64"] = ""; json.dump(cs, open(cs_path, "w"))

# 3a. HALT blocks automatic dispatch with 0 turns
open(os.path.join(repo, ".cascade/decisions.log"), "a").write("2026-11-28T00:00:00Z stop_guard HALT blocker\n")
calls_h = json.load(open(cs_path))["turn_start_calls"]
_, fb_h = api("GET", "/api/feedback")
st, sub_h = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": fb_h["revision"], "base_document_hash": fb_h["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "q-halted", "view": "after", "anchor_kind": "node",
    "anchor_id": "a1", "author_role": "human", "author_label": "r", "body": "during halt", "observed_graph_revision": 2,
})
assert st == 201
time.sleep(0.5)
assert json.load(open(cs_path))["turn_start_calls"] == calls_h, "dispatched during HALT"
assert api("POST", f"/api/feedback/{sub_h['message_id']}/cancel")[1]["status"] == "cancelled"
_, fb_hc = api("GET", "/api/feedback")
assert any(m["id"] == sub_h["message_id"] and m["delivery_status"] == "cancelled"
           for t in fb_hc["threads"] for m in t["messages"]), "cancelled status not persisted in feedback.json"
open(os.path.join(repo, ".cascade/decisions.log"), "a").write("2026-11-28T00:01:00Z human CLEAR cleared src=human\n")

# 3b. awaiting_signature blocks automatic dispatch with 0 turns
pending_sig = os.path.join(repo, ".git/cascade-sign-pending")
open(pending_sig, "w").write("0" * 64 + " docs/cascade/hop-state.md\n")
calls_s = json.load(open(cs_path))["turn_start_calls"]
_, fb_s = api("GET", "/api/feedback")
st, sub_s = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": fb_s["revision"], "base_document_hash": fb_s["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "q-sig", "view": "after", "anchor_kind": "node",
    "anchor_id": "a1", "author_role": "human", "author_label": "r", "body": "during sig", "observed_graph_revision": 2,
})
assert st == 201
time.sleep(0.5)
assert json.load(open(cs_path))["turn_start_calls"] == calls_s, "dispatched while awaiting signature"
assert api("POST", f"/api/feedback/{sub_s['message_id']}/cancel")[1]["status"] == "cancelled"
os.unlink(pending_sig)

# 3c. native_approval surfaces in /api/agent and completes asynchronously after terminal `canvas approve`
cs = json.load(open(cs_path)); cs["mode"] = "awaiting_approval"; json.dump(cs, open(cs_path, "w"))
_, fb_a = api("GET", "/api/feedback")
st, sub_a = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": fb_a["revision"], "base_document_hash": fb_a["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "q-approval", "view": "after", "anchor_kind": "node",
    "anchor_id": "a1", "author_role": "human", "author_label": "r", "body": "needs approval", "observed_graph_revision": 2,
})
assert st == 201
deadline = time.monotonic() + 10.0
apr_id = None
while time.monotonic() < deadline:
    _, ag = api("GET", "/api/agent")
    if ag.get("pending_approvals"):
        apr_id = ag["pending_approvals"][0]["request_id"]
        break
    time.sleep(0.1)
assert apr_id, f"native approval not surfaced in /api/agent: {ag}"
cs = json.load(open(cs_path)); cs["mode"] = "normal"; json.dump(cs, open(cs_path, "w"))
subprocess.run(["python3", "-m", "canvas", "approve", "--repo", repo, "--request", apr_id, "--decision", "decline"], check=True, capture_output=True)
deadline = time.monotonic() + 10.0
apr_done = False
while time.monotonic() < deadline:
    _, fb_a2 = api("GET", "/api/feedback")
    th = next((t for t in fb_a2["threads"] if t["id"] == sub_a["thread_id"]), None)
    if th and th["state"] == "answered" and any("approval decline" in m["body"] for m in th["messages"]):
        apr_done = True
        break
    time.sleep(0.1)
assert apr_done, "post-approval async completion did not persist reply to feedback.json"

# 3d. In-flight cancel sends native interrupt
cs = json.load(open(cs_path)); cs["mode"] = "slow_budget"; json.dump(cs, open(cs_path, "w"))
int_before = cs["interrupt_calls"]
calls_before_3d = cs["turn_start_calls"]
_, fb_c = api("GET", "/api/feedback")
st, sub_c = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": fb_c["revision"], "base_document_hash": fb_c["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "q-inflight-cancel", "view": "after", "anchor_kind": "node",
    "anchor_id": "a1", "author_role": "human", "author_label": "r", "body": "cancel me in flight", "observed_graph_revision": 2,
})
assert st == 201
deadline = time.monotonic() + 10.0
while time.monotonic() < deadline:
    if json.load(open(cs_path))["turn_start_calls"] > calls_before_3d:
        break
    time.sleep(0.05)
st_c, res_c = api("POST", f"/api/feedback/{sub_c['message_id']}/cancel")
assert st_c == 200 and res_c["status"] in ("cancelling", "cancelled"), (st_c, res_c)
cs = json.load(open(cs_path)); cs["mode"] = "normal"; json.dump(cs, open(cs_path, "w"))
assert cs["interrupt_calls"] > int_before, "in-flight cancel did not send native interrupt"

# 3e. Pause blocks with 0 calls + 429 queue overflow at 100 outstanding messages
assert api("POST", "/api/agent/pause")[0] == 200
calls_p = json.load(open(cs_path))["turn_start_calls"]
import sqlite3
db = sqlite3.connect(os.path.join(repo, ".cascade/canvas/bridge.db"))
for i in range(100):
    mid = f"m_fill_{i}"
    db.execute("INSERT OR IGNORE INTO messages VALUES (?,?,?,?,?,?,?,?,?)", (mid, f"req-fill-{i}", f"h{i}", "s1", "t", "a1", "x", "{}", time.time()))
    db.execute("INSERT OR IGNORE INTO outbox (message_id, state, created, context_json, updated) VALUES (?,?,?,?,?)", (mid, "queued", time.time(), "{}", time.time()))
db.commit(); db.close()
_, fb_q = api("GET", "/api/feedback")
rev_before_429 = fb_q["revision"]
st_429, _ = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": fb_q["revision"], "base_document_hash": fb_q["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "q-overflow-101", "view": "after", "anchor_kind": "node",
    "anchor_id": "a1", "author_role": "human", "author_label": "r", "body": "overflow", "observed_graph_revision": 2,
})
assert st_429 == 429, f"101st outstanding message gave {st_429} instead of 429"
assert api("GET", "/api/feedback")[1]["revision"] == rev_before_429, "429 overflow still wrote feedback.json"
# Clean synthetic fill rows before resume
db = sqlite3.connect(os.path.join(repo, ".cascade/canvas/bridge.db"))
db.execute("DELETE FROM outbox WHERE message_id LIKE 'm_fill_%'")
db.execute("DELETE FROM messages WHERE message_id LIKE 'm_fill_%'")
db.commit(); db.close()
assert json.load(open(cs_path))["turn_start_calls"] == calls_p, "dispatched while paused"
assert api("POST", "/api/agent/resume")[0] == 200
PY

# Crash between feedback.json persist and SQLite enqueue -> restart reconciles & answers ONCE; test connect --serve & CLI feedback/acknowledge/reply
python3 -m canvas serve-stop --repo "$R3" >/dev/null 2>&1
python3 -m canvas stop --repo "$R3" >/dev/null 2>&1
python3 - "$R3" <<'PY' || ok=0
import json, os, sys
repo = sys.argv[1]
fb_path = os.path.join(repo, "docs/cascade/canvas/05b-s1/feedback.json")
fb = json.load(open(fb_path))
fb["threads"].append({
    "id": "th_crash_rec", "view": "after", "anchor_kind": "node", "anchor_id": "a1",
    "orphaned": False, "state": "open", "created_context": fb["context"],
    "messages": [{
        "id": "m_crash_unqueued", "client_request_id": "req-crash-unqueued",
        "author_role": "human", "author_label": "reviewer",
        "body": "survived crash before enqueue", "created_at": "2026-11-28T10:00:00Z",
        "observed_graph_revision": 2, "delivery_status": "queued",
    }],
})
fb["context"]["revision"] += 1
open(fb_path, "wb").write((json.dumps(fb, indent=2) + "\n").encode())
PY
c3="$(python3 -m canvas connect --repo "$R3" --host codex --session "$sid3" --serve 2>&1)" || { ok=0; echo "  connect --serve failed: $c3"; }
python3 - "$R3" <<'PY' || ok=0
import http.client, json, os, sys, time
repo = sys.argv[1]
cfg = json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))
deadline = time.monotonic() + 15.0
recovered = False
while time.monotonic() < deadline:
    c = http.client.HTTPConnection("127.0.0.1", cfg["port"], timeout=10)
    c.request("GET", "/api/feedback", headers={"Authorization": f"Bearer {cfg['bearer_token']}"})
    fb = json.loads(c.getresponse().read()); c.close()
    th = next((t for t in fb["threads"] if t["id"] == "th_crash_rec"), None)
    if th and th["state"] == "answered":
        agent_replies = [m for m in th["messages"] if m["author_role"] == "agent"]
        assert len(agent_replies) == 1, f"expected exactly 1 reply, got {agent_replies}"
        recovered = True
        break
    time.sleep(0.1)
assert recovered, "un-enqueued persisted feedback was not reconciled and answered once after connect --serve"
PY
# Exercise CLI feedback, context, acknowledge, reply end-to-end
ctx3_cli="$TMP/ctx3_cli.json"
python3 -m canvas feedback --repo "$R3" --stage 05b --slice s1 --state answered >/dev/null || ok=0
python3 -m canvas context --repo "$R3" --output "$ctx3_cli" >/dev/null || ok=0
python3 -m canvas acknowledge --repo "$R3" --context "$ctx3_cli" --agent "cli-agent" >/dev/null || ok=0
python3 -m canvas context --repo "$R3" --output "$ctx3_cli" >/dev/null || ok=0
printf 'Follow-up CLI agent reply\n' > "$TMP/reply.md"
python3 -m canvas reply --repo "$R3" --thread "th_crash_rec" --file "$TMP/reply.md" --context "$ctx3_cli" --agent "cli-agent" >/dev/null || ok=0

python3 -m canvas serve-stop --repo "$R3" >/dev/null 2>&1
python3 -m canvas stop --repo "$R3" >/dev/null 2>&1
t AC3 "$ok" "seamless connected journey: prompt contract, claude streaming, ask->checkpoint->auto-open, live SSE delta, blockers/approve/cancel/429, crash reconcile, CLI feedback/ack/reply/connect --serve"

# ---------- AC4: Optimistic concurrency, restart idempotency, genuine external edit, acknowledgments, resolve/reopen ----------
ok=1
R4="$TMP/r4"; mkrepo "$R4"
python3 -m canvas serve --repo "$R4" --no-open >/dev/null || ok=0
ctx4="$TMP/ctx4.json"
python3 -m canvas context --repo "$R4" --output "$ctx4" >/dev/null || ok=0
python3 - "$R4" "$ctx4" <<'PY' || ok=0
import concurrent.futures, http.client, json, os, sys
repo, ctx_path = sys.argv[1:3]
ctx = json.load(open(ctx_path))
cfg = json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))
port, token = cfg["port"], cfg["bearer_token"]
exp_ctx = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}

def api(method, path, body=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    h = {"Authorization": f"Bearer {token}"}
    data = json.dumps(body).encode() if body is not None else None
    if data is not None:
        h["Content-Type"] = "application/json"
    c.request(method, path, body=data, headers=h)
    r = c.getresponse(); b = r.read(); c.close()
    return r.status, json.loads(b) if b else {}

g = {
    "schema_version": 1, "title": "G", "spec_ref": "s", "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [{"id": "n1", "title": "N1", "kind": "service", "x": 1, "y": 2, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []}], "edges": []}},
}
st, p1 = api("PUT", "/api/graph", {"base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx, "client_request_id": "g0", "graph": g})
assert st == 200, (st, p1)

# Two concurrent writers against rev 1 -> [200, 409]
def race(i):
    return api("PUT", "/api/graph", {
        "base_revision": 1, "base_document_hash": p1["document_hash"], "expected_context": exp_ctx,
        "client_request_id": f"race-{i}", "graph": {**g, "title": f"Race {i}"},
    })
with concurrent.futures.ThreadPoolExecutor(2) as ex:
    res = list(ex.map(race, (1, 2)))
assert sorted(r[0] for r in res) == [200, 409], res

# Stale anchor -> 409; valid comment -> 201; reused client_request_id different payload -> 409; wrong branch -> 409
st, _ = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
    "client_request_id": "bad-anchor", "view": "after", "anchor_kind": "node", "anchor_id": "no_such_node",
    "author_role": "human", "author_label": "h", "body": "hi", "observed_graph_revision": 2,
})
assert st == 409
c_body = {
    "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
    "client_request_id": "idem-1", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
    "author_role": "human", "author_label": "h", "body": "first comment", "observed_graph_revision": 2,
}
st, c1 = api("POST", "/api/feedback", c_body)
assert st == 201 and c1["delivery_status"] == "saved_disconnected", (st, c1)
assert api("POST", "/api/feedback", {**c_body, "body": "mutated payload"})[0] == 409
assert api("POST", "/api/feedback", {**c_body, "base_revision": c1["revision"], "base_document_hash": c1["document_hash"],
                                     "client_request_id": "wrong-ctx", "expected_context": {**exp_ctx, "branch": "other"}})[0] == 409

# Acknowledgment: future revision and empty message_ids refused, valid ack keeps thread open
assert api("POST", "/api/feedback/acknowledgments", {
    "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp_ctx,
    "client_request_id": "ack-future", "agent_label": "agent", "feedback_revision": 99,
    "feedback_hash": c1["document_hash"], "message_ids": [c1["message_id"]],
})[0] in (400, 409)
assert api("POST", "/api/feedback/acknowledgments", {
    "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp_ctx,
    "client_request_id": "ack-empty", "agent_label": "agent", "feedback_revision": c1["revision"],
    "feedback_hash": c1["document_hash"], "message_ids": [],
})[0] == 400
st, ack = api("POST", "/api/feedback/acknowledgments", {
    "base_revision": c1["revision"], "base_document_hash": c1["document_hash"], "expected_context": exp_ctx,
    "client_request_id": "ack-1", "agent_label": "agent", "feedback_revision": c1["revision"],
    "feedback_hash": c1["document_hash"], "message_ids": [c1["message_id"]],
})
assert st == 200 and ack["acknowledged"] is True
_, fb = api("GET", "/api/feedback")
assert fb["threads"][0]["state"] == "open"

# Agent cannot resolve (403); human resolves (bdd_acceptance: false) and reopens preserving full history
assert api("POST", "/api/feedback", {
    "action": "resolve", "base_revision": fb["revision"], "base_document_hash": fb["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "res-agent", "thread_id": c1["thread_id"],
    "author_role": "agent", "author_label": "agent",
})[0] == 403
st, r1 = api("POST", "/api/feedback", {
    "action": "resolve", "base_revision": fb["revision"], "base_document_hash": fb["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "res-human", "thread_id": c1["thread_id"],
    "author_role": "human", "author_label": "human",
})
assert st == 200 and r1["state"] == "resolved" and r1["bdd_acceptance"] is False
st, r2 = api("POST", "/api/feedback", {
    "action": "reopen", "base_revision": r1["revision"], "base_document_hash": r1["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "reopen-1", "thread_id": c1["thread_id"],
    "author_role": "human", "author_label": "human",
})
assert st == 200 and r2["state"] == "open"
PY

python3 -m canvas serve-stop --repo "$R4" >/dev/null 2>&1
python3 -m canvas serve --repo "$R4" --no-open >/dev/null || ok=0
python3 - "$R4" "$ctx4" <<'PY' || ok=0
import http.client, json, os, sys
repo, ctx_path = sys.argv[1:3]
ctx = json.load(open(ctx_path))
cfg = json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))
port, token = cfg["port"], cfg["bearer_token"]
exp_ctx = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}

def api(method, path, body=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    h = {"Authorization": f"Bearer {token}"}
    data = json.dumps(body).encode() if body is not None else None
    if data is not None:
        h["Content-Type"] = "application/json"
    c.request(method, path, body=data, headers=h)
    r = c.getresponse(); b = r.read(); c.close()
    return r.status, json.loads(b) if b else {}

# Restart idempotency: idem-1 returns 200 duplicate without adding a second comment
st, dup = api("POST", "/api/feedback", {
    "action": "comment", "base_revision": 0, "base_document_hash": "", "expected_context": exp_ctx,
    "client_request_id": "idem-1", "view": "after", "anchor_kind": "node", "anchor_id": "n1",
    "author_role": "human", "author_label": "h", "body": "first comment", "observed_graph_revision": 2,
})
assert st == 200 and dup.get("duplicate") is True, (st, dup)
_, fb = api("GET", "/api/feedback")
assert len(fb["threads"]) == 1 and len(fb["threads"][0]["messages"]) == 1, fb

# Non-vacuous external edit check: capture real GET /api/graph document_hash, prove clean graph payload works,
# then edit disk externally and verify same clean payload with stale hash gets 409 without clobbering!
_, g_cur = api("GET", "/api/graph")
clean_graph = {k: g_cur[k] for k in ("schema_version", "title", "spec_ref", "source_tree_fingerprint", "views")}
st_ok, p_ok = api("PUT", "/api/graph", {
    "base_revision": g_cur["context"]["revision"], "base_document_hash": g_cur["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "before-ext-edit", "graph": {**clean_graph, "title": "Clean Rev 3"},
})
assert st_ok == 200 and p_ok["revision"] == 3, (st_ok, p_ok)
gpath = os.path.join(repo, "docs/cascade/canvas/05b-s1/graph.json")
g_disk = json.load(open(gpath))
g_disk["title"] = "Externally Edited Title"
open(gpath, "w").write(json.dumps(g_disk, indent=2) + "\n")
st_409, _ = api("PUT", "/api/graph", {
    "base_revision": p_ok["revision"], "base_document_hash": p_ok["document_hash"],
    "expected_context": exp_ctx, "client_request_id": "clobber-attempt", "graph": {**clean_graph, "title": "Should Fail"},
})
assert st_409 == 409, f"stale write after external edit gave {st_409}"
assert json.load(open(gpath))["title"] == "Externally Edited Title", "external disk edit was clobbered"
PY
python3 -m canvas serve-stop --repo "$R4" >/dev/null 2>&1
t AC4 "$ok" "optimistic concurrency 409, restart idempotency, non-vacuous external edit 409, acknowledgments, human-only resolve/reopen"

# ---------- AC5: Atomic write failure, corrupt JSON preservation, orphan temps, orphaned threads ----------
ok=1
R5="$TMP/r5"; mkrepo "$R5"
python3 - "$R5" <<'PY' || ok=0
import json, os, sys
from pathlib import Path
from canvas.store import CanvasStore, CorruptDocumentError
from canvas.context import read_context

repo = Path(sys.argv[1])
store = CanvasStore(repo)
ctx = read_context(repo)
exp = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
g1 = {
    "schema_version": 1, "title": "V1", "spec_ref": "s", "source_tree_fingerprint": ctx["source_tree_fingerprint"],
    "views": {"before": {"nodes": [], "edges": []},
              "after": {"nodes": [
                  {"id": "keep", "title": "Keep", "kind": "service", "x": 1, "y": 1, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []},
                  {"id": "drop", "title": "Drop", "kind": "service", "x": 2, "y": 2, "description": "", "source_refs": [], "law_ids": [], "ac_ids": []},
              ], "edges": []}},
}
r1 = store.write_graph("05b", "s1", g1, base_revision=0, base_document_hash="", expected_context=exp, client_request_id="g1")
store.add_comment("05b", "s1", view="after", anchor_kind="node", anchor_id="drop", author_role="human",
                  author_label="h", body="keep this history", observed_graph_revision=1,
                  base_revision=0, base_document_hash="", expected_context=exp, client_request_id="c1")

orig_replace = os.replace
def boom(a, b):
    raise OSError("simulated disk error before replace")
os.replace = boom
try:
    try:
        store.write_graph("05b", "s1", {**g1, "title": "Broken"}, base_revision=1,
                          base_document_hash=r1["document_hash"], expected_context=exp, client_request_id="g2-fail")
        raise AssertionError("write succeeded despite os.replace failure")
    except OSError:
        pass
finally:
    os.replace = orig_replace
assert store.read_graph("05b", "s1")["title"] == "V1"

g2 = {**g1, "title": "V2", "views": {"before": {"nodes": [], "edges": []}, "after": {"nodes": [g1["views"]["after"]["nodes"][0]], "edges": []}}}
store.write_graph("05b", "s1", g2, base_revision=1, base_document_hash=r1["document_hash"],
                  expected_context=exp, client_request_id="g2-drop")
fb = store.read_feedback("05b", "s1")
assert len(fb["threads"]) == 1 and fb["threads"][0]["orphaned"] is True and fb["threads"][0]["messages"][0]["body"] == "keep this history", fb

orphan_tmp = repo / "docs/cascade/canvas/05b-s1/.graph.json.tmp.99999.leftover"
orphan_tmp.write_text("partial", encoding="utf-8")
assert orphan_tmp.name in store.scan_orphan_temps("05b", "s1")
assert store.read_graph("05b", "s1")["title"] == "V2"

gpath = repo / "docs/cascade/canvas/05b-s1/graph.json"
gpath.write_bytes(b"[1, 2]\n")
try:
    store.read_graph("05b", "s1")
    raise AssertionError("non-object JSON root did not fail")
except CorruptDocumentError:
    pass
corrupt = b"{corrupt json bytes!!!"
gpath.write_bytes(corrupt)
try:
    store.read_graph("05b", "s1")
    raise AssertionError("corrupt graph read did not fail")
except CorruptDocumentError:
    pass
assert gpath.read_bytes() == corrupt
PY
# Also verify GET /api/context exposes orphan_temp_files via HTTP
python3 -m canvas serve --repo "$R5" --no-open >/dev/null || ok=0
python3 - "$R5" <<'PY' || ok=0
import http.client, json, os, sys
repo = sys.argv[1]
cfg = json.load(open(os.path.join(repo, ".cascade/canvas/server.json")))
c = http.client.HTTPConnection("127.0.0.1", cfg["port"], timeout=10)
c.request("GET", "/api/context", headers={"Authorization": f"Bearer {cfg['bearer_token']}"})
ctx = json.loads(c.getresponse().read()); c.close()
assert ".graph.json.tmp.99999.leftover" in ctx.get("orphan_temp_files", []), ctx
c = http.client.HTTPConnection("127.0.0.1", cfg["port"], timeout=10)
c.request("GET", "/api/graph", headers={"Authorization": f"Bearer {cfg['bearer_token']}"})
assert c.getresponse().status == 500
c.close()
PY
python3 -m canvas serve-stop --repo "$R5" >/dev/null 2>&1
t AC5 "$ok" "atomic write failure preserves prior doc, corrupt JSON preserved & HTTP 500, orphan temps surfaced in /api/context, deleted node orphans thread"

# ---------- AC6: Source security (200-line & 32-KiB caps, traversal/symlink/binary/secrets), CSP, safe browser UI ----------
ok=1
R6="$TMP/r6"; mkrepo "$R6"
python3 - "$R6" <<'PY' || ok=0
from pathlib import Path
import sys
from canvas.context import read_source_ref, SourceRefError

repo = Path(sys.argv[1])
good = read_source_ref(repo, {"path": "src/app.py", "start_line": 1, "end_line": 2})
assert 'def hello():' in good["excerpt"] and len(good["sha256"]) == 64 and good["truncated"] is False, good

long_ref = read_source_ref(repo, {"path": "src/long.txt", "start_line": 1, "end_line": 250})
assert len(long_ref["excerpt"].splitlines()) <= 200 and long_ref["truncated"] is True, long_ref

wide_ref = read_source_ref(repo, {"path": "src/wide.txt", "start_line": 1, "end_line": 5})
assert len(wide_ref["excerpt"].encode("utf-8")) <= 32768 and wide_ref["truncated"] is True, len(wide_ref["excerpt"].encode("utf-8"))

for bad in ("../etc/passwd", "/etc/hosts", "src/%2e%2e/secret", "src/escape.txt",
            ".env", ".git/HEAD", ".ssh/id_ed25519", "src/bin.dat", "src/a\x00b.py"):
    try:
        read_source_ref(repo, {"path": bad})
        raise AssertionError(f"forbidden source ref allowed: {bad}")
    except SourceRefError:
        pass
PY
command -v node >/dev/null 2>&1 || { ok=0; echo "  node required for check_ui.mjs"; }
ui_out="$(node "$ROOT/tests/fixtures/t112/check_ui.mjs" "$ROOT/canvas/public" 2>&1)" \
  || { ok=0; echo "  check_ui.mjs failed: $ui_out"; }
t AC6 "$ok" "safe source excerpts (200-line & 32-KiB caps), traversal/symlink/binary/secret refusal, CSP, post-selection XSS-inert UI check"

# ---------- AC7: Core BDD isolation without canvas/, optional installer & doctor ----------
ok=1
ISO="$TMP/isolated"
mkdir -p "$ISO"
for item in AGENTS.md CONTROL-LINE.md VERSION install.sh docs tests .githooks .claude .github; do
  [[ -e "$ROOT/$item" ]] && cp -R "$ROOT/$item" "$ISO/$item"
done
rm -rf "$ISO/canvas"
git -C "$ISO" init -q -b main
git -C "$ISO" config user.email "t@e.com"
git -C "$ISO" config user.name "t"
git -C "$ISO" add -A && git -C "$ISO" commit -qm init
( cd "$ISO" && bash tests/lint.sh >/dev/null 2>&1 ) || { ok=0; echo "  core lint failed without canvas/"; }

# install.sh must never ship canvas/; doctor.sh exits 0 on healthy repo and distinguishes absent vs present canvas
INST="$TMP/inst-target"; mkdir -p "$INST"
git -C "$INST" init -q -b main
git -C "$INST" config user.email "t@e.com"
git -C "$INST" config user.name "t"
echo hi > "$INST/README.md" && git -C "$INST" add -A && git -C "$INST" commit -qm init
bash "$ROOT/install.sh" --no-plugin "$INST" >/dev/null 2>&1 || { ok=0; echo "  install.sh failed"; }
[[ ! -e "$INST/canvas" ]] || { ok=0; echo "  install.sh shipped canvas/"; }
doc_abs="$(cd "$INST" && DOCTOR_FAST=1 bash tests/doctor.sh 2>&1)"; doc_abs_rc=$?
[[ "$doc_abs_rc" -eq 0 ]] || { ok=0; echo "  doctor.sh failed on installed repo ($doc_abs_rc): $doc_abs"; }
[[ "$doc_abs" == *"optional companion absent"* && "$doc_abs" == *"skipped"* ]] || { ok=0; echo "  doctor absent message wrong: $doc_abs"; }
cp -R "$ROOT/canvas" "$INST/canvas"
doc_pres="$(cd "$INST" && DOCTOR_FAST=1 bash tests/doctor.sh 2>&1)"; doc_pres_rc=$?
[[ "$doc_pres_rc" -eq 0 ]] || { ok=0; echo "  doctor.sh failed with canvas present ($doc_pres_rc): $doc_pres"; }
[[ "$doc_pres" == *"optional companion present"* && "$doc_pres" != *"live verified"* ]] || { ok=0; echo "  doctor present message wrong: $doc_pres"; }

# Execute install-global.sh in an isolated temp HOME and verify `bdd canvas --help` runs cleanly
FAKEHOME="$TMP/fakehome"; mkdir -p "$FAKEHOME"
HOME="$FAKEHOME" BDD_PACK="$ROOT" bash "$ROOT/install-global.sh" >/dev/null 2>&1 || { ok=0; echo "  install-global.sh failed"; }
HOME="$FAKEHOME" "$FAKEHOME/.local/bin/bdd" canvas --help >/dev/null 2>&1 || { ok=0; echo "  bdd canvas --help failed"; }
t AC7 "$ok" "core BDD intact without canvas/, install.sh never ships canvas/, doctor exits 0 distinguishing absent/present, bdd canvas runs"

# ---------- AC8: Read-only /api/evidence freshness & canonical canvas files stay in cascade_worktree_sha ----------
ok=1
R8="$TMP/r8"; mkrepo "$R8"
cp -R "$ROOT/tests/lib" "$R8/tests/lib"
git -C "$R8" add tests && git -C "$R8" commit -qm "add tests lib"
python3 -m canvas serve --repo "$R8" --no-open >/dev/null || ok=0
python3 - "$R8" <<'PY' || ok=0
import http.client, json, os, subprocess, sys
repo = sys.argv[1]
cfg = json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))
port, token = cfg["port"], cfg["bearer_token"]

def api(method, path, body=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    h = {"Authorization": f"Bearer {token}"}
    data = json.dumps(body).encode() if body is not None else None
    if data is not None:
        h["Content-Type"] = "application/json"
    c.request(method, path, body=data, headers=h)
    r = c.getresponse(); b = r.read(); c.close()
    return r.status, json.loads(b) if b else {}

def fp():
    r = subprocess.run(["bash", "-c", '. "$1/tests/lib/cascade.sh" && cascade_worktree_sha "$1"', "_", repo],
                       capture_output=True, text=True, check=True)
    return r.stdout.strip()

assert api("GET", "/api/evidence")[1]["freshness"] == "unknown"
fp1 = fp()
open(os.path.join(repo, ".cascade/loop-receipt"), "w").write(f"GENERATE 05b {fp1}\n")
assert api("GET", "/api/evidence")[1]["freshness"] == "current"

_, ctx = api("GET", "/api/context")
exp = {k: ctx[k] for k in ("repo_id", "branch", "hop", "stage", "slice")}
g = {"schema_version": 1, "title": "FP test", "spec_ref": "s", "source_tree_fingerprint": fp1,
     "views": {"before": {"nodes": [], "edges": []}, "after": {"nodes": [], "edges": []}}}
assert api("PUT", "/api/graph", {"base_revision": 0, "base_document_hash": "", "expected_context": exp, "client_request_id": "fp1", "graph": g})[0] == 200
assert fp() != fp1, "canonical canvas graph.json was exempted from cascade_worktree_sha"
assert api("GET", "/api/evidence")[1]["freshness"] == "stale"
PY
python3 -m canvas serve-stop --repo "$R8" >/dev/null 2>&1
t AC8 "$ok" "read-only /api/evidence freshness (unknown/current/stale) and canonical canvas writes remain in cascade_worktree_sha"

echo
if [[ "$fail" -eq 0 ]]; then echo "T112 AC all PASS"; exit 0
else echo "T112 AC FAILED"; exit 1; fi
