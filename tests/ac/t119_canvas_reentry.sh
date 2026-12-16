#!/usr/bin/env bash
# Frozen acceptance oracle for t119-canvas-reentry: a user can get back into the canvas browser view.
# `bdd canvas open` mints a one-time launch URL through POST /api/launch; --open opens at start when the slice already
# has a graph; the unauthorized page tells the user what to run; a new #launch= fragment signs in an open tab; thread
# messages render a safe Markdown subset. Written at GENERATE; EXECUTE builds against it and does not edit it.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CANVAS_LAUNCH_TTL_S
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}" PYTHONDONTWRITEBYTECODE=1
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t119-XXXXXX")" && pwd -P)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t119 GIT_AUTHOR_EMAIL=t119@example.invalid GIT_COMMITTER_NAME=t119 GIT_COMMITTER_EMAIL=t119@example.invalid

BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/codex" <<SH
#!/usr/bin/env bash
exec python3 -B "$ROOT/tests/fixtures/t112/fake_codex_c1.py" "\$@"
SH
cat > "$BIN/fake-open" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$T119_OPEN_LOG"
SH
cat > "$BIN/slow-open" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$T119_OPEN_LOG"
python3 -c 'import os; print(os.getsid(0))' > "$T119_SID_FILE"   # round 2: the launcher's session id
exec sleep 15
SH
# Stand-ins for the platform launchers, found first on PATH when CANVAS_OPEN_CMD is unset.
for name in open xdg-open; do
  printf '#!/usr/bin/env bash\nprintf "%%s|%%s\\n" "%s" "$1" >> "$T119_FALLBACK_LOG"\n' "$name" > "$BIN/$name"
done
chmod +x "$BIN/codex" "$BIN/fake-open" "$BIN/slow-open" "$BIN/open" "$BIN/xdg-open"
export PATH="$BIN:$PATH" CANVAS_OPEN_CMD="$BIN/fake-open" T119_OPEN_LOG="$TMP/open.log" T119_FALLBACK_LOG="$TMP/fallback.log"
export T119_SID_FILE="$TMP/launcher.sid"
export FAKE_CODEX_STATE="$TMP/codex.json"   # Stage 10 punch 3 (human decision): AC7's fake host state is per run, not /tmp
: > "$T119_OPEN_LOG"
: > "$T119_FALLBACK_LOG"

REPOS=()
cleanup() {
  for r in "${REPOS[@]:-}"; do
    [[ -n "$r" ]] || continue
    (cd "$TMP" && python3 -B -m canvas serve-stop --repo "$r" >/dev/null 2>&1) || true
    (cd "$TMP" && python3 -B -m canvas stop --repo "$r" >/dev/null 2>&1) || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

mkrepo() {   # mkrepo <dir> — GENERATE 05b s1, one law, one source file, one commit
  local d="$1"
  mkdir -p "$d/docs/cascade" "$d/src"
  git -C "$d" init -q -b main
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n' > "$d/docs/cascade/hop-state.md"
  printf '# Envelope\n\n<EDIT>\n### D1 — sample law MUST hold\ncheck:  true\nbreak:  false\n</EDIT>\n' > "$d/docs/cascade/envelope.md"
  printf 'def hello():\n    return "ok"\n' > "$d/src/app.py"
  git -C "$d" add -A
  git -C "$d" commit -qm init
  REPOS+=("$d")
}
for r in r0 r1 r2 r3 r4 r5 r6 r7; do mkrepo "$TMP/$r"; done
printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE:\n' > "$TMP/r7/docs/cascade/hop-state.md"   # no slice

OUT="$TMP/out.txt"
: > "$OUT"

# ---- AC1–AC7 — the server and the CLI ------------------------------------------------------------------------------
python3 - "$TMP" <<'PY' >> "$OUT" 2>&1
import http.client, json, os, re, socket, subprocess, sys, threading, time, uuid
TMP = sys.argv[1]
OPEN_LOG = os.environ["T119_OPEN_LOG"]
HEX = re.compile(r"#launch=([0-9a-f]{64})\b")

def check(label, cond, detail=""):
    print(("PASS    " if cond else "FAIL    ") + label + ("" if cond or not detail else f" — {str(detail)[:300]}"))
    return bool(cond)

def cli(repo, *args, env=None):
    e = dict(os.environ)
    for k, v in (env or {}).items():
        if v is None:
            e.pop(k, None)
        else:
            e[k] = v
    p = subprocess.run([sys.executable, "-B", "-m", "canvas", *args, "--repo", repo], capture_output=True, text=True,
                       env=e, cwd=TMP, timeout=90)
    try:
        data = json.loads(p.stdout.strip().splitlines()[-1]) if p.stdout.strip() else {}
    except (ValueError, IndexError):
        data = {"raw": p.stdout}
    return p.returncode, data, p.stdout + p.stderr

def req(port, method, path, headers=None, body=None, raw=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    h = dict(headers or {})
    data = raw
    if body is not None:
        data = json.dumps(body).encode()
    if data is not None:
        h["Content-Type"] = "application/json"
    c.request(method, path, body=data, headers=h)
    r = c.getresponse()
    b = r.read()
    hdrs = {k.lower(): v for k, v in r.getheaders()}
    c.close()
    try:
        j = json.loads(b) if b else {}
    except ValueError:
        j = {"raw": b.decode("utf-8", "replace")}
    return r.status, hdrs, j, b

def server_info(repo):
    return json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))

def session(port, secret):
    """POST /api/session as the browser does; returns (status, cookie or None)."""
    st, h, _, _ = req(port, "POST", "/api/session", {"Origin": f"http://127.0.0.1:{port}"}, {"launch_secret": secret})
    cookie = None
    m = re.search(r"bdd_canvas_session=([0-9a-f]+)", h.get("set-cookie", ""))
    if m:
        cookie = f"bdd_canvas_session={m.group(1)}"
    return st, cookie

def secret_of(url):
    m = HEX.search(url or "")
    return m.group(1) if m else None

def opens():
    return [l for l in open(OPEN_LOG).read().splitlines() if l.strip()]

def wait_opens(n, timeout=4.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if len(opens()) >= n:
            break
        time.sleep(0.05)
    return opens()

def node(nid, desc=""):
    return {"id": nid, "title": nid.upper(), "kind": "service", "x": 40, "y": 40, "description": desc,
            "source_refs": [], "law_ids": [], "ac_ids": []}

def publish(repo, title, desc=""):
    ctxf = os.path.join(TMP, f"ctx-{uuid.uuid4().hex}.json")
    rc, _, txt = cli(repo, "context", "--output", ctxf)
    ctx = json.load(open(ctxf))
    g = {"schema_version": 1, "title": title, "spec_ref": "docs/cascade/05b-s1.md",
         "source_tree_fingerprint": ctx["source_tree_fingerprint"],
         "views": {"before": {"nodes": [node("b1")], "edges": []}, "after": {"nodes": [node("a1", desc)], "edges": []}}}
    gf = os.path.join(TMP, f"graph-{uuid.uuid4().hex}.json")
    json.dump(g, open(gf, "w"))
    return cli(repo, "publish", "--file", gf, "--context", ctxf)

def ac(fn):
    try:
        fn()
    except Exception as exc:   # a crash before the fix is a FAIL, never a silent pass
        check(f"{fn.__name__} ran to the end", False, f"{type(exc).__name__}: {exc}")

R0, R1, R2, R3, R4, R5, R6, R7 = (os.path.join(TMP, r) for r in ("r0", "r1", "r2", "r3", "r4", "r5", "r6", "r7"))
SEEN = set()   # every launch secret this run saw, for the log, event and output checks

def AC1():
    rc, data, txt = cli(R0, "open", "--print")
    check("AC1 open with no running server exits non-zero and says no canvas server is running",
          rc != 0 and "no canvas server is running" in txt and "bdd canvas serve" in txt, txt)
    rc, srv, txt = cli(R1, "serve", "--no-open")
    check("AC1 serve starts and its JSON names \"open\": \"bdd canvas open\"", rc == 0 and srv.get("open") == "bdd canvas open", txt)
    check("AC1 the serve output holds no launch secret", "launch" not in txt and not re.search(r"[0-9a-f]{64}", txt), txt)
    info = server_info(R1)
    port, initial = info["port"], info["launch_secret"]
    SEEN.add(initial)
    rc, a, txt = cli(R1, "open", "--print")
    url = a.get("url", "")
    sa = secret_of(url)
    check("AC1 open --print exits 0 and prints the URL and expires_in 120",
          rc == 0 and url.startswith(f"http://127.0.0.1:{port}/#launch=") and sa and a.get("expires_in") == 120, txt)
    if sa:
        SEEN.add(sa)
    check("AC1 open --print does not start the browser", opens() == [], opens())
    st, cookie = session(port, sa or "x")
    check("AC1 the printed URL signs in once (200 and a session cookie)", st == 200 and cookie, st)
    if cookie:
        st2, _, _, _ = req(port, "GET", "/api/context", {"Cookie": cookie})
        check("AC1 the session cookie reads /api/context", st2 == 200, st2)
    st, _ = session(port, sa or "x")
    check("AC1 a second use of the same URL is refused (401)", st == 401, st)
    st, _ = session(port, initial)
    check("AC1 the start-up secret in server.json is refused after a new secret is made", st == 401, st)

def AC2():
    port = server_info(R1)["port"]
    _, a, _ = cli(R1, "open", "--print")
    _, b, _ = cli(R1, "open", "--print")
    sa, sb = secret_of(a.get("url")), secret_of(b.get("url"))
    SEEN.update(s for s in (sa, sb) if s)
    check("AC2 each open --print makes a different secret", sa and sb and sa != sb, (sa, sb))
    st, _ = session(port, sa or "x")
    check("AC2 an unused secret that a newer one replaced is refused (401)", st == 401, st)
    st, _ = session(port, sb or "x")
    check("AC2 the newest secret signs in (200)", st == 200, st)

def AC3():
    rc, srv, txt = cli(R2, "serve", "--no-open", env={"CANVAS_LAUNCH_TTL_S": "1"})
    port = server_info(R2)["port"]
    _, a, _ = cli(R2, "open", "--print")
    sa = secret_of(a.get("url"))
    if sa:
        SEEN.add(sa)
    check("AC3 with CANVAS_LAUNCH_TTL_S=1 the secret expires in 1 s", a.get("expires_in") == 1, a)
    _, b, _ = cli(R2, "open", "--print")
    sb = secret_of(b.get("url"))
    if sb:
        SEEN.add(sb)
    st, _ = session(port, sb or "x")
    check("AC3 a secret used at once signs in", st == 200, st)
    _, c, _ = cli(R2, "open", "--print")
    sc = secret_of(c.get("url"))
    if sc:
        SEEN.add(sc)
    time.sleep(1.4)
    st, _ = session(port, sc or "x")
    check("AC3 an expired secret is refused (401)", st == 401, st)

def AC4():
    info = server_info(R1)
    port, token = info["port"], info["bearer_token"]
    bearer = {"Authorization": f"Bearer {token}"}
    _, a, _ = cli(R1, "open", "--print")
    sa = secret_of(a.get("url"))
    if sa:
        SEEN.add(sa)
    st, _, _, _ = req(port, "POST", "/api/launch", {**bearer, "Origin": f"http://127.0.0.1:{port}"}, {})
    check("AC4 a same-origin browser request to /api/launch gets 403, even with the bearer token", st == 403, st)
    st, _, _, _ = req(port, "POST", "/api/launch", {**bearer, "Origin": "https://evil.example"}, {})
    check("AC4 a foreign-origin request to /api/launch gets 403", st == 403, st)
    st, _, _, _ = req(port, "POST", "/api/launch", {}, {})
    check("AC4 /api/launch without the bearer token gets 401", st == 401, st)
    st, _, _, _ = req(port, "POST", "/api/launch", {**bearer}, {"stage": "05b"})
    check("AC4 /api/launch with an unknown body field gets 400", st == 400, st)
    stc, cookie = session(port, sa or "x")
    check("AC4 refused /api/launch requests did not replace the current secret", stc == 200 and cookie, stc)
    if cookie:
        st, _, _, _ = req(port, "POST", "/api/launch", {"Cookie": cookie}, {})
        check("AC4 a session cookie alone cannot make a launch secret (403)", st == 403, st)
    st, _, j, _ = req(port, "POST", "/api/launch", bearer, raw=b"")
    s_empty = secret_of(j.get("url"))
    if s_empty:
        SEEN.add(s_empty)
    check("AC4 the bearer token with an empty body gets 200 and a URL", st == 200 and s_empty, (st, j))

def AC5():
    info = server_info(R1)
    port, token = info["port"], info["bearer_token"]
    bearer = {"Authorization": f"Bearer {token}"}
    events = []
    stop = threading.Event()
    def reader():
        s = socket.create_connection(("127.0.0.1", port), timeout=0.5)
        s.sendall((f"GET /api/events HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nAuthorization: Bearer {token}\r\n"
                   "Accept: text/event-stream\r\n\r\n").encode())
        while not stop.is_set():
            try:
                chunk = s.recv(65536)
            except socket.timeout:
                continue
            except OSError:
                break
            if not chunk:
                break
            events.append(chunk)
        s.close()
    th = threading.Thread(target=reader, daemon=True)
    th.start()
    time.sleep(0.3)
    before = len(opens())
    rc, data, txt = cli(R1, "open")
    logged = wait_opens(before + 1)[before:]
    so = secret_of(logged[0]) if logged else None
    if so:
        SEEN.add(so)
    check("AC5 open runs CANVAS_OPEN_CMD once with the launch URL", rc == 0 and len(logged) == 1
          and logged[0].startswith(f"http://127.0.0.1:{port}/#launch=") and so, (rc, logged, txt))
    check("AC5 open prints {\"opened\": true} and no URL or secret",
          data.get("opened") is True and "launch" not in txt and not re.search(r"[0-9a-f]{64}", txt), txt)
    st, _ = session(port, so or "x")
    check("AC5 the opened URL signs in", st == 200, st)
    rc, data, txt = cli(R1, "open", env={"CANVAS_OPEN_CMD": "false"})
    check("AC5 a launcher that fails gives a non-zero exit that names open --print", rc != 0 and "--print" in txt, txt)
    rc, data, txt = cli(R1, "open", env={"CANVAS_OPEN_CMD": None})
    fb = [l for l in open(os.environ["T119_FALLBACK_LOG"]).read().splitlines() if l.strip()]
    want = "open" if sys.platform == "darwin" else "xdg-open"
    sf = secret_of(fb[0]) if fb else None
    if sf:
        SEEN.add(sf)
    check(f"AC5 with no CANVAS_OPEN_CMD, open starts {want} with the launch URL", rc == 0 and data.get("opened") is True
          and len(fb) == 1 and fb[0].startswith(f"{want}|http://127.0.0.1:{port}/#launch=") and sf, (rc, fb, txt))
    before = len(opens())
    t0 = time.monotonic()
    rc, data, txt = cli(R1, "open", env={"CANVAS_OPEN_CMD": os.path.join(TMP, "bin", "slow-open")})
    took = time.monotonic() - t0
    logged = opens()[before:]
    ss = secret_of(logged[0]) if logged else None
    if ss:
        SEEN.add(ss)
    check("AC5 a launcher that is still running after 3 s counts as opened, and open returns within 10 s",
          rc == 0 and data.get("opened") is True and len(logged) == 1 and 2.5 <= took < 10, (rc, round(took, 1), txt))
    sid_file = os.environ["T119_SID_FILE"]
    sid = open(sid_file).read().strip() if os.path.isfile(sid_file) else ""
    # cli() starts the CLI in this process's session; a launcher in the same session dies with a Ctrl-C or a hangup.
    check("AC5 open starts the launcher in its own session, apart from the terminal that ran open",
          sid.isdigit() and int(sid) != os.getsid(0), (sid, os.getsid(0)))
    _, a, _ = cli(R1, "open", "--print")
    _, b, _ = cli(R1, "open", "--print")
    sa, sb = secret_of(a.get("url")), secret_of(b.get("url"))
    SEEN.update(s for s in (sa, sb) if s)
    rc, pub, txt = publish(R1, f"t119 probe {sa}", f"node text {sb}")
    check("AC5 fixture: a graph that holds two bare launch secrets (no launch= before them) is published",
          rc == 0 and pub.get("revision") and sa and sb, txt)
    time.sleep(0.4)
    stop.set()
    th.join(timeout=2)
    stream = b"".join(events).decode("utf-8", "replace")
    check("AC5 fixture: the event stream was read", "graph_updated" in stream, stream[:200])
    check("AC5 no launch secret is in the event stream", not any(s in stream for s in SEEN), "secret in events")
    st, _, _, body = req(port, "GET", "/api/export?format=md", bearer)
    text = body.decode("utf-8", "replace")
    check("AC5 fixture: the Markdown export holds the graph", st == 200 and "t119 probe" in text, (st, text[:200]))
    check("AC5 /api/export holds no launch secret, replaced or current", sa and sb and sa not in text and sb not in text,
          "secret in export")
    rc, data, txt = cli(R1, "status")
    check("AC5 status output holds no launch secret", not any(s in txt for s in SEEN), "secret in status")
    log = open(os.path.join(R1, ".cascade", "canvas", "server.log"), encoding="utf-8", errors="replace").read()
    check("AC5 server.log holds no launch secret", not any(s in log for s in SEEN), "secret in server.log")
    disk = json.dumps(server_info(R1))
    minted = SEEN - {info["launch_secret"]}
    check("AC5 server.json holds no secret that /api/launch made", not any(s in disk for s in minted), "minted secret in server.json")

def AC6():
    open(OPEN_LOG, "w").close()
    rc, srv, txt = cli(R3, "serve", "--no-open")
    rc, pub, txt = publish(R3, "existing graph")
    check("AC6 fixture: a graph exists for 05b s1 before the restart", rc == 0 and pub.get("revision") == 1, txt)
    cli(R3, "serve-stop")
    rc, srv, txt = cli(R3, "serve", "--open", env={"CANVAS_LAUNCH_TTL_S": "999"})
    logged = wait_opens(1)
    time.sleep(0.5)
    logged = opens()
    port = server_info(R3)["port"]
    check("AC6 a restart with --open and an existing graph runs CANVAS_OPEN_CMD once at start", rc == 0 and len(logged) == 1
          and logged[0].startswith(f"http://127.0.0.1:{port}/#launch="), (rc, logged))
    so = secret_of(logged[0]) if logged else None
    check("AC6 the opened URL carries a new secret, not the one in server.json",
          so and so != server_info(R3)["launch_secret"], so)
    st, _ = session(port, so or "x")
    check("AC6 the opened URL signs in", st == 200, st)
    rc, pub, txt = publish(R3, "second revision")
    time.sleep(0.6)
    check("AC6 a later publish for the same stage and slice does not open again", len(opens()) == 1, opens())
    _, a, _ = cli(R3, "open", "--print")
    check("AC6 a CANVAS_LAUNCH_TTL_S above 120 gives 120", a.get("expires_in") == 120, a)
    open(OPEN_LOG, "w").close()
    rc, srv, txt = cli(R4, "serve", "--open")
    time.sleep(1.0)
    check("AC6 --open with no graph opens nothing at start", rc == 0 and opens() == [], opens())
    rc, pub, txt = publish(R4, "first graph")
    check("AC6 --open with no graph opens at the first publish", len(wait_opens(1)) == 1, opens())
    cli(R6, "serve", "--no-open")
    rc, pub, txt = publish(R6, "soon corrupt")
    cli(R6, "serve-stop")
    gpath = os.path.join(R6, "docs", "cascade", "canvas", "05b-s1", "graph.json")
    check("AC6 fixture: the graph file exists", os.path.isfile(gpath), gpath)
    open(gpath, "w").write("{")
    open(OPEN_LOG, "w").close()
    rc, srv, txt = cli(R6, "serve", "--open")
    time.sleep(0.6)
    check("AC6 --open with a corrupt graph still starts the server and opens nothing at start",
          rc == 0 and srv.get("status") == "running" and opens() == [], (rc, txt, opens()))
    rc, srv, txt = cli(R7, "serve", "--open")
    time.sleep(0.6)
    check("AC6 --open with no current slice still starts the server and opens nothing at start",
          rc == 0 and srv.get("status") == "running" and opens() == [], (rc, txt, opens()))

def AC7():
    rc, _, txt = cli(R5, "probe", "--host", "codex", "--live")
    check("AC7 fixture: the fake codex host passes the live probe", rc == 0, txt)
    rc, data, txt = cli(R5, "start", "--host", "codex", "--serve")
    check("AC7 start --serve names \"open\": \"bdd canvas open\" at the top level",
          rc == 0 and data.get("open") == "bdd canvas open", txt)
    check("AC7 the start output holds no launch secret", "launch" not in txt and not re.search(r"[0-9a-f]{64}", txt), txt)

for fn in (AC1, AC2, AC3, AC4, AC5, AC6, AC7):
    ac(fn)
PY

# ---- AC8 — the browser view (unauthorized page, hashchange, Markdown subset) ----------------------------------------
if command -v node >/dev/null 2>&1; then
  node "$ROOT/tests/fixtures/t119/check_reentry_ui.mjs" "$ROOT/canvas/public" >> "$OUT" 2>&1 \
    || echo "FAIL    AC8 the browser fixture exited non-zero" >> "$OUT"
else
  echo "FAIL    AC8 node is required for the browser fixture" >> "$OUT"
fi
if grep -rnE 'innerHTML|outerHTML|insertAdjacentHTML|DOMParser|createContextualFragment|document\.write' "$ROOT/canvas/public" >/dev/null; then
  echo "FAIL    AC8 canvas/public uses an HTML-parsing DOM API" >> "$OUT"
else
  echo "PASS    AC8 canvas/public uses no innerHTML, outerHTML, insertAdjacentHTML, DOMParser or document.write" >> "$OUT"
fi

# ---- AC9 — docs -------------------------------------------------------------------------------------------------------
if python3 - "$ROOT" <<'PY'
import re, sys
root = sys.argv[1]
usage = open(f"{root}/USAGE.md", encoding="utf-8").read()
m = re.search(r"^### B30\..*?(?=^### |\Z)", usage, re.M | re.S)
assert m, "USAGE.md has no ### B30 section"
b30 = m.group(0)
for needle in ("bdd canvas open", "/canvas open", "--print", "120", "Not signed in to this canvas"):
    assert needle in b30, f"USAGE.md B30 does not name {needle!r}"
integ = open(f"{root}/INTEGRATION.md", encoding="utf-8").read()
assert "bdd canvas open" in integ, "INTEGRATION.md does not name bdd canvas open"
PY
then
  echo "PASS    AC9 USAGE.md B30 and INTEGRATION.md describe bdd canvas open, /canvas open, --print, the 120 s limit and the sign-in text" >> "$OUT"
else
  echo "FAIL    AC9 the docs do not describe bdd canvas open" >> "$OUT"
fi

# ---- AC10 — release 3.5.15 --------------------------------------------------------------------------------------------
if python3 - "$ROOT" <<'PY'
import json, re, sys
root = sys.argv[1]
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
assert tuple(int(x) for x in v.split(".")) >= (3, 5, 15), f"VERSION {v} is older than 3.5.15"
assert json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] == v, "claude plugin.json version"
assert json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] == v, "codex plugin.json version"
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
assert [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] == [v], "marketplace.json version"
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.15 .*?(?=^## |\Z)", log, re.M | re.S)
assert m, "CHANGELOG.md has no ## 3.5.15 section"
for needle in ("bdd canvas open", "/api/launch", "--open", "hashchange", "Markdown"):
    assert needle in m.group(0), f"the 3.5.15 entry does not name {needle!r}"
readme = open(f"{root}/README.md", encoding="utf-8").read()
assert f"Current release: **{v}**" in readme, "README.md does not name the current release"
assert "t118 in 3.5.14" in readme and "t119 in 3.5.15" in readme, "README.md release list lacks 3.5.14 or 3.5.15"
PY
then
  echo "PASS    AC10 release 3.5.15: VERSION, manifests, CHANGELOG and README agree" >> "$OUT"
else
  echo "FAIL    AC10 release 3.5.15 is incomplete" >> "$OUT"
fi

cat "$OUT"
pass="$(grep -c '^PASS' "$OUT")"
fail="$(grep -c '^FAIL' "$OUT")"
echo "T119 $pass/$((pass + fail))"
[[ "$fail" -eq 0 && "$pass" -gt 0 ]]
