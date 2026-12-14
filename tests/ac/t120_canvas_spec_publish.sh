#!/usr/bin/env bash
# Frozen acceptance oracle for t120-canvas-spec-publish: the canvas shows the spec diagram during a hop.
# The server watches docs/cascade/<stage>-<slice>.md and publishes its `## Before vs after` Mermaid blocks as a
# `spec_derived` graph; it never replaces an agent or human graph; `bdd canvas publish --from-spec` does the same from
# the terminal. Written at GENERATE; EXECUTE builds against it and does not edit it.
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CANVAS_LAUNCH_TTL_S
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PYTHONPATH="$ROOT${PYTHONPATH:+:$PYTHONPATH}" PYTHONDONTWRITEBYTECODE=1
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t120-XXXXXX")" && pwd -P)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t120 GIT_AUTHOR_EMAIL=t120@example.invalid GIT_COMMITTER_NAME=t120 GIT_COMMITTER_EMAIL=t120@example.invalid

BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/fake-open" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$T120_OPEN_LOG"
SH
chmod +x "$BIN/fake-open"
export CANVAS_OPEN_CMD="$BIN/fake-open" T120_OPEN_LOG="$TMP/open.log"
: > "$T120_OPEN_LOG"

REPOS=()
cleanup() {
  for r in "${REPOS[@]:-}"; do
    [[ -n "$r" ]] || continue
    (cd "$TMP" && python3 -B -m canvas serve-stop --repo "$r" >/dev/null 2>&1) || true
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

OUT="$TMP/out.txt"
: > "$OUT"

python3 - "$TMP" <<'PY' >> "$OUT" 2>&1
import hashlib, http.client, json, os, re, socket, subprocess, sys, threading, time, uuid
TMP = sys.argv[1]
OPEN_LOG = os.environ["T120_OPEN_LOG"]
SPEC_REL = "docs/cascade/05b-s1.md"
REPOS = []

def check(label, cond, detail=""):
    print(("PASS    " if cond else "FAIL    ") + label + ("" if cond or not detail else f" — {str(detail)[:400]}"))
    return bool(cond)

# ---- the fixture spec ---------------------------------------------------------------------------------------------
BEFORE = [
    "flowchart TD",
    "  A",
    "  B[Plain label] --> C[\"Quoted [label]\"]",
    "  A -->| calls | B",
    "  C -- reads data --> D(Round label)",
    "  D -.-> A",
    "",
    "  A --> B",
    "  B[Second label]",
    "  E",
]
AFTER = [
    "graph LR",
    "  X1[\"Only\"] --> Y_2",
    "  Y_2-->X1",
    "  P[\"p\"]",
    "  Q[ q ]",
    "  R(r)",
    "  S{\"s ok?\"} --> T{ t }",
]

def spec_text(before=None, after=None, summary="The first text.", blocks=2, section=True, preface=()):
    b = BEFORE if before is None else before
    a = AFTER if after is None else after
    lines = ["# s1 demo spec", "", "## Summary", "", summary, ""]
    if section:
        lines += ["## Before vs after", "", *preface]
        lines += ["```mermaid", *b, "```", ""]
        if blocks >= 2:
            lines += ["```mermaid", *a, "```", ""]
    lines += ["## Benefits and trade-offs", "", "| Item | Benefit |", "|---|---|", "| a | b |", ""]
    return "\n".join(lines)

def line_of(text, needle, nth=1):
    """1-based line number of the nth line equal to `needle` in `text`."""
    hits = [i + 1 for i, l in enumerate(text.split("\n")) if l == needle]
    return hits[nth - 1]

def n(nid, title, x, y):
    return {"id": nid, "title": title, "kind": "spec", "x": x, "y": y, "description": "",
            "source_refs": [], "law_ids": [], "ac_ids": []}

def e(eid, a, b, label, delivery):
    return {"id": eid, "from": a, "to": b, "label": label, "delivery": delivery}

EXP_BEFORE_NODES = [n("A", "A", 40, 40), n("B", "Second label", 40, 160), n("C", "Quoted [label]", 40, 280),
                    n("D", "Round label", 40, 400), n("E", "E", 240, 40)]
EXP_BEFORE_EDGES = [e("B->C", "B", "C", "", "direct"), e("A->B", "A", "B", "calls", "direct"),
                    e("C->D", "C", "D", "reads data", "direct"), e("D->A", "D", "A", "", "async"),
                    e("A->B#2", "A", "B", "", "direct")]
EXP_AFTER_NODES = [n("X1", "Only", 40, 40), n("Y_2", "Y_2", 240, 40), n("P", "p", 440, 40), n("Q", "q", 640, 40),
                   n("R", "r", 40, 160), n("S", "s ok?", 240, 160), n("T", "t", 440, 160)]
EXP_AFTER_EDGES = [e("X1->Y_2", "X1", "Y_2", "", "direct"), e("Y_2->X1", "Y_2", "X1", "", "direct"),
                   e("S->T", "S", "T", "", "direct")]

# ---- fixture repositories ---------------------------------------------------------------------------------------------
GUARDED = ("docs/cascade/hop-state.md", "docs/cascade/envelope.md", "docs/cascade/laws/context.md",
           "docs/cascade/05b-s1.oracle")
GUARD_HASH = {}

def git(repo, *args):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True).stdout

def mkrepo(name, hop="GENERATE", spec=None):
    d = os.path.join(TMP, name)
    os.makedirs(os.path.join(d, "docs", "cascade", "laws"))
    os.makedirs(os.path.join(d, "src"))
    subprocess.run(["git", "init", "-q", "-b", "main", d], check=True)
    files = {
        "docs/cascade/hop-state.md": f"CURRENT_HOP: {hop}\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n",
        "docs/cascade/envelope.md": "# Envelope\n\n<EDIT>\n### D1 — sample law MUST hold\ncheck:  true\nbreak:  false\n</EDIT>\n",
        "docs/cascade/laws/context.md": "# Laws\n\n### D2 — another law MUST hold\ncheck:  true\nbreak:  false\n",
        "docs/cascade/05b-s1.oracle": "# s1 oracle\nrun: true\n",
        "src/app.py": "def hello():\n    return 'ok'\n",
    }
    if spec is not None:
        files[SPEC_REL] = spec
    for rel, body in files.items():
        with open(os.path.join(d, rel), "w", encoding="utf-8") as fh:
            fh.write(body)
    subprocess.run(["git", "-C", d, "add", "-A"], check=True)
    subprocess.run(["git", "-C", d, "commit", "-qm", "init"], check=True)
    GUARD_HASH[d] = {rel: hashlib.sha256(open(os.path.join(d, rel), "rb").read()).hexdigest() for rel in GUARDED}
    REPOS.append(d)
    return d

def write_spec(repo, text):
    with open(os.path.join(repo, SPEC_REL), "w", encoding="utf-8") as fh:
        fh.write(text)

def set_hop(repo, hop):
    with open(os.path.join(repo, "docs/cascade/hop-state.md"), "w", encoding="utf-8") as fh:
        fh.write(f"CURRENT_HOP: {hop}\nCURRENT_STAGE: 05b\nCURRENT_SLICE: s1\n")

def cli(repo, *args, env=None):
    en = dict(os.environ)
    en.update(env or {})
    p = subprocess.run([sys.executable, "-B", "-m", "canvas", *args, "--repo", repo], capture_output=True, text=True,
                       env=en, cwd=TMP, timeout=90)
    try:
        data = json.loads(p.stdout.strip().splitlines()[-1]) if p.stdout.strip() else {}
    except (ValueError, IndexError):
        data = {"raw": p.stdout}
    return p.returncode, data, p.stdout + p.stderr

def graph_path(repo):
    return os.path.join(repo, "docs", "cascade", "canvas", "05b-s1", "graph.json")

def graph(repo):
    try:
        raw = open(graph_path(repo), "rb").read()
    except OSError:
        return None, None
    return json.loads(raw), hashlib.sha256(raw).hexdigest()

def rev(repo):
    g, _ = graph(repo)
    return None if g is None else g["context"]["revision"]

def status(repo):
    g, _ = graph(repo)
    return None if g is None else (g.get("reconciliation") or {}).get("status")

def wait_rev(repo, want, timeout=5.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if rev(repo) == want:
            return True
        time.sleep(0.1)
    return rev(repo) == want

def views_match(g):
    if g is None:
        return False, "no graph"
    v = g.get("views") or {}
    got = (v.get("before", {}).get("nodes"), v.get("before", {}).get("edges"),
           v.get("after", {}).get("nodes"), v.get("after", {}).get("edges"))
    want = (EXP_BEFORE_NODES, EXP_BEFORE_EDGES, EXP_AFTER_NODES, EXP_AFTER_EDGES)
    return got == want, json.dumps(got)[:400]

def server_info(repo):
    return json.load(open(os.path.join(repo, ".cascade", "canvas", "server.json")))

def req(port, method, path, headers=None, raw=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    h = dict(headers or {})
    if raw is not None:
        h["Content-Type"] = "application/json"
    c.request(method, path, body=raw, headers=h)
    r = c.getresponse()
    b = r.read()
    c.close()
    try:
        j = json.loads(b) if b else {}
    except ValueError:
        j = {"raw": b.decode("utf-8", "replace")}
    return r.status, j

def delivery(repo):
    info = server_info(repo)
    return req(info["port"], "GET", "/api/delivery", {"Authorization": f"Bearer {info['bearer_token']}"})[1]

def opens():
    return [l for l in open(OPEN_LOG).read().splitlines() if l.strip()]

def wait_opens(want, timeout=5.0):
    """The open log once it has `want` lines or at the deadline, then 0.5 s more so that one more open would show
    (round 2: the fake opener is a subprocess, so a fixed 0.5 s after the publish can race it)."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline and len(opens()) < want:
        time.sleep(0.1)
    time.sleep(0.5)
    return opens()

def agent_publish(repo, title, reconcile=False):
    ctxf = os.path.join(TMP, f"ctx-{uuid.uuid4().hex}.json")
    cli(repo, "context", "--output", ctxf)
    ctx = json.load(open(ctxf))
    node = {"id": "agent1", "title": title, "kind": "service", "x": 10, "y": 10, "description": "",
            "source_refs": [], "law_ids": [], "ac_ids": []}
    g = {"schema_version": 1, "title": title, "spec_ref": SPEC_REL, "source_tree_fingerprint": ctx["source_tree_fingerprint"],
         "views": {"before": {"nodes": [node], "edges": []}, "after": {"nodes": [node], "edges": []}}}
    gf = os.path.join(TMP, f"graph-{uuid.uuid4().hex}.json")
    json.dump(g, open(gf, "w"))
    args = ["publish", "--file", gf, "--context", ctxf] + (["--reconcile"] if reconcile else [])
    return cli(repo, *args)

def human_publish(repo, title):
    """A human edit as the browser editor makes it, through the store API that the editor route calls."""
    from pathlib import Path
    from canvas.store import CanvasStore
    from canvas.context import live_expected_context
    repo = Path(repo)
    st = CanvasStore(repo)
    cur = st.read_graph("05b", "s1")
    node = {"id": "human1", "title": title, "kind": "service", "x": 10, "y": 10, "description": "",
            "source_refs": [], "law_ids": [], "ac_ids": []}
    g = {"schema_version": 1, "title": title, "spec_ref": SPEC_REL, "source_tree_fingerprint": "",
         "views": {"before": {"nodes": [node], "edges": []}, "after": {"nodes": [node], "edges": []}}}
    return st.write_graph("05b", "s1", g, base_revision=int(cur["context"]["revision"]) if cur else 0,
                          base_document_hash=cur["document_hash"] if cur else "",
                          expected_context=live_expected_context(repo, "05b", "s1"),
                          client_request_id=f"human-{uuid.uuid4().hex}", author_role="human", edit_summary="moved")

def ac(fn):
    try:
        fn()
    except Exception as exc:   # a crash before the fix is a FAIL, never a silent pass
        check(f"{fn.__name__} ran to the end", False, f"{type(exc).__name__}: {exc}")

SPEC1 = spec_text()
SPEC2 = spec_text(before=BEFORE[:-1] + ["  E[Echo]"])
C1 = mkrepo("c1", spec=SPEC1)
# round 2 (kills 10193244): prose and a non-Mermaid fence before the two diagrams are not a block (R1.3)
FENCED = ("Today, and after this slice:", "", "```text", "not a diagram", "```", "")
C1F = mkrepo("c1f", spec=spec_text(preface=FENCED))

def AC1():
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC1 publish --from-spec with no server publishes revision 1",
          rc == 0 and data.get("published") is True and data.get("revision") == 1
          and data.get("status") == "spec_derived" and data.get("spec_ref") == SPEC_REL, txt)
    g, _ = graph(C1)
    rec = (g or {}).get("reconciliation") or {}
    check("AC1 the graph has status spec_derived, bdd_acceptance false, the spec_ref and a spec_sha256",
          rec.get("status") == "spec_derived" and rec.get("bdd_acceptance") is False and rec.get("spec_ref") == SPEC_REL
          and re.fullmatch(r"[0-9a-f]{64}", str(rec.get("spec_sha256", ""))) is not None, rec)
    check("AC1 the graph title is the spec's first # heading and spec_ref is the spec path",
          g is not None and g.get("title") == "s1 demo spec" and g.get("spec_ref") == SPEC_REL and g.get("schema_version") == 1,
          (g or {}).get("title"))
    check("AC1 the graph records the worktree fingerprint as source_tree_fingerprint",
          g is not None and isinstance(g.get("source_tree_fingerprint"), str) and len(g["source_tree_fingerprint"]) > 8,
          (g or {}).get("source_tree_fingerprint"))
    ok, got = views_match(g)
    check("AC1 the nodes and edges are exact: IDs, titles (last label wins, ID when no label, decision nodes), kind spec, "
          "both grids (TD fills columns, LR fills rows), every arrow form, #2 for a repeated pair", ok, got)
    rc, data, txt = cli(C1F, "publish", "--from-spec")
    ok, got = views_match(graph(C1F)[0])
    check("AC1 a non-Mermaid fence before the two diagrams is not a block (R1.3): the same exact graph, revision 1",
          rc == 0 and data.get("published") is True and data.get("revision") == 1 and ok, (txt, got))

def AC2():
    r1 = graph(C1)[1]
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC2 a second --from-spec with no edit is unchanged and keeps revision 1",
          rc == 0 and data.get("published") is False and data.get("reason") == "unchanged" and data.get("revision") == 1
          and graph(C1)[1] == r1, txt)
    t = time.time() + 5
    os.utime(os.path.join(C1, SPEC_REL), (t, t))
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC2 a change of the file time only is unchanged", rc == 0 and data.get("reason") == "unchanged" and rev(C1) == 1, txt)
    write_spec(C1, spec_text(summary="An edit outside the section."))
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC2 an edit outside the section is unchanged", rc == 0 and data.get("reason") == "unchanged" and rev(C1) == 1, txt)
    write_spec(C1, SPEC2)
    rc, data, txt = cli(C1, "publish", "--from-spec")
    g, _ = graph(C1)
    titles = [x["title"] for x in (g or {}).get("views", {}).get("before", {}).get("nodes", [])]
    check("AC2 an edit in the section publishes revision 2 with the new label",
          rc == 0 and data.get("published") is True and data.get("revision") == 2 and rev(C1) == 2 and titles[-1:] == ["Echo"],
          (txt, titles))

BAD_BEFORE = [
    "  A{{text}}", "  A{}", "  A{a (b)}", "  A([text])", "  A[(db)]", "  A(a [b])", "  A --> B --> C", "  A & B --> C", "  A ==> B", "  A -.->|text| B",
    "  subgraph S1", "  end", "  classDef x fill:#f00", "  style A fill:#f00", "  click A cb", "  %% a comment",
    "  1A --> B", "  A[] --> B", "  A -->|| B", "  A --> ",
]

def AC3():
    base_rev, base_hash = rev(C1), graph(C1)[1]
    for bad in BAD_BEFORE:
        text = spec_text(before=BEFORE[:6] + [bad] + BEFORE[6:])
        write_spec(C1, text)
        ln = line_of(text, bad)
        rc, data, txt = cli(C1, "publish", "--from-spec")
        check(f"AC3 unsupported line {bad.strip()!r} exits non-zero, names {SPEC_REL}:{ln}, keeps the graph",
              rc != 0 and f"{SPEC_REL}:{ln}" in txt and rev(C1) == base_rev and graph(C1)[1] == base_hash, txt)
    for header in ("flowchart TB", "sequenceDiagram", "flowchart"):
        text = spec_text(before=[header] + BEFORE[1:])
        write_spec(C1, text)
        ln = line_of(text, header)
        rc, data, txt = cli(C1, "publish", "--from-spec")
        check(f"AC3 header {header!r} exits non-zero and names {SPEC_REL}:{ln}",
              rc != 0 and f"{SPEC_REL}:{ln}" in txt and graph(C1)[1] == base_hash, txt)
    bad = "  X1 ==> Y_2"
    text = spec_text(after=AFTER + [bad])
    write_spec(C1, text)
    ln = line_of(text, bad)
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check(f"AC3 an unsupported line in the after block names its own line {SPEC_REL}:{ln}",
          rc != 0 and f"{SPEC_REL}:{ln}" in txt and graph(C1)[1] == base_hash, txt)
    text = spec_text(blocks=1)
    write_spec(C1, text)
    ln = line_of(text, "## Before vs after")
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check(f"AC3 one Mermaid block exits non-zero and names the heading line {SPEC_REL}:{ln}",
          rc != 0 and f"{SPEC_REL}:{ln}" in txt and graph(C1)[1] == base_hash, txt)
    write_spec(C1, spec_text(section=False))
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC3 a spec with no section exits non-zero and names Before vs after and the path",
          rc != 0 and "Before vs after" in txt and SPEC_REL in txt and graph(C1)[1] == base_hash, txt)
    os.remove(os.path.join(C1, SPEC_REL))
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC3 a missing spec file exits non-zero and names Before vs after and the path",
          rc != 0 and "Before vs after" in txt and SPEC_REL in txt and graph(C1)[1] == base_hash, txt)
    write_spec(C1, SPEC2)
    set_hop(C1, "NONE")
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC3 CURRENT_HOP: NONE exits non-zero and publishes nothing", rc != 0 and graph(C1)[1] == base_hash, txt)
    set_hop(C1, "GENERATE")
    rc, data, txt = cli(C1, "publish", "--from-spec", "--file", os.path.join(TMP, "x.json"))
    check("AC3 --from-spec with --file is an error", rc != 0 and graph(C1)[1] == base_hash, txt)
    rc, data, txt = cli(C1, "publish", "--from-spec")
    check("AC3 the fixed spec is unchanged against revision 2", rc == 0 and data.get("reason") == "unchanged" and rev(C1) == 2, txt)

P1 = mkrepo("p1", spec=SPEC1)

def AC4():
    rc, data, txt = cli(P1, "publish", "--from-spec")
    check("AC4 fixture: --from-spec publishes revision 1", rc == 0 and rev(P1) == 1 and status(P1) == "spec_derived", txt)
    rc, data, txt = agent_publish(P1, "agent graph")
    check("AC4 an agent publish over a spec_derived graph gives agent_published",
          rc == 0 and rev(P1) == 2 and status(P1) == "agent_published", txt)
    steps = [
        ("agent_published", None),
        ("human_proposed", lambda: human_publish(P1, "human edit")),
        ("unresolved_disagreement", lambda: agent_publish(P1, "agent again")),
        ("reconciled", lambda: agent_publish(P1, "agent reconciles", reconcile=True)),
    ]
    write_spec(P1, spec_text(before=BEFORE + ["  A ==> B"]))
    h = graph(P1)[1]
    rc, data, txt = cli(P1, "publish", "--from-spec")
    check("AC4 over an agent_published graph a spec that does not convert still names agent_published, not a line",
          rc != 0 and "agent_published" in txt and f"{SPEC_REL}:" not in txt and graph(P1)[1] == h, txt)
    for want, make in steps:
        if make is not None:
            make()
        write_spec(P1, SPEC2 if want in ("agent_published", "unresolved_disagreement") else SPEC1)
        h = graph(P1)[1]
        rc, data, txt = cli(P1, "publish", "--from-spec")
        check(f"AC4 over a {want} graph --from-spec exits non-zero, names {want} and keeps the graph",
              status(P1) == want and rc != 0 and want in txt and graph(P1)[1] == h, (status(P1), txt))

for fn in (AC1, AC2, AC3, AC4):
    ac(fn)

# ---- AC5–AC7 — the server ---------------------------------------------------------------------------------------------
W1 = mkrepo("w1", spec=SPEC1)
N1 = mkrepo("n1", hop="NONE", spec=SPEC1)
EVENTS = []
STOP = threading.Event()

def sse_reader(port, token):
    s = socket.create_connection(("127.0.0.1", port), timeout=0.5)
    s.sendall((f"GET /api/events HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nAuthorization: Bearer {token}\r\n"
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

def events_text():
    return "".join(EVENTS)

def event_lines(start):
    return [l for l in events_text()[start:].splitlines() if l.startswith("event:")]

def wait_event(name, start, timeout=5.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if f"event: {name}" in events_text()[start:]:
            return True
        time.sleep(0.1)
    return f"event: {name}" in events_text()[start:]

def spec_errors(repo):
    return [x for x in (delivery(repo).get("checkpoint_errors") or []) if x.get("source") == "spec"]

def AC5():
    rc, srv, txt = cli(W1, "serve", "--open")
    check("AC5 fixture: serve --open starts", rc == 0, txt)
    got = wait_rev(W1, 1)
    g, _ = graph(W1)
    ok, detail = views_match(g)
    check("AC5 the server publishes revision 1 with status spec_derived and the expected graph within 5 s",
          got and status(W1) == "spec_derived" and ok, detail)
    got_opens = wait_opens(1)
    check("AC5 the first spec-derived publish starts CANVAS_OPEN_CMD once", len(got_opens) == 1, got_opens)
    info = server_info(W1)
    threading.Thread(target=sse_reader, args=(info["port"], info["bearer_token"]), daemon=True).start()
    time.sleep(0.4)
    t = time.time() + 5
    os.utime(os.path.join(W1, SPEC_REL), (t, t))
    write_spec(W1, spec_text(summary="An edit outside the section."))
    time.sleep(3.0)
    check("AC5 a file-time change and an edit outside the section make no revision", rev(W1) == 1, rev(W1))
    mark = len(events_text())
    write_spec(W1, SPEC2)
    check("AC5 a section edit makes revision 2 within 5 s", wait_rev(W1, 2), rev(W1))
    check("AC5 the section edit sends graph_updated on the event stream", wait_event("graph_updated", mark),
          event_lines(mark))
    check("AC5 the second publish opens nothing more", len(opens()) == 1, opens())
    bad = "  A ==> B"
    text = spec_text(before=BEFORE[:-1] + ["  E[Echo]", bad])
    mark = len(events_text())
    write_spec(W1, text)
    ln = line_of(text, bad)
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline and not spec_errors(W1):
        time.sleep(0.1)
    errs = spec_errors(W1)
    check(f"AC5 an unsupported line gives a /api/delivery entry with source spec, line {ln} and {SPEC_REL}:{ln}",
          len(errs) == 1 and errs[0].get("line") == ln and errs[0].get("path") == SPEC_REL
          and f"{SPEC_REL}:{ln}" in str(errs[0].get("error")), errs)
    check("AC5 the unsupported line sends checkpoint_error on the event stream", wait_event("checkpoint_error", mark),
          event_lines(mark))
    time.sleep(2.5)
    check("AC5 the unsupported line keeps revision 2 and is reported once, not at each poll",
          rev(W1) == 2 and len(spec_errors(W1)) == 1, (rev(W1), spec_errors(W1)))
    write_spec(W1, spec_text(before=BEFORE[:-1] + ["  E[Echo two]"]))
    check("AC5 a fix makes revision 3", wait_rev(W1, 3) and status(W1) == "spec_derived", rev(W1))
    time.sleep(0.5)
    check("AC5 a later good conversion removes the spec errors from /api/delivery", spec_errors(W1) == [], spec_errors(W1))
    # Same size and same modification time: the watcher does not read the file (R3.1), so only the server route sees it.
    path = os.path.join(W1, SPEC_REL)
    st0 = os.stat(path)
    tmp = path + ".t120tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(spec_text(before=BEFORE[:-1] + ["  E[Echo tw2]"]))
    os.utime(tmp, ns=(st0.st_atime_ns, st0.st_mtime_ns))
    os.replace(tmp, path)
    mark = len(events_text())
    rc, data, txt = cli(W1, "publish", "--from-spec")
    check("AC5 --from-spec with the server running publishes revision 4 through the server (graph_updated is sent)",
          rc == 0 and data.get("published") is True and data.get("revision") == 4 and data.get("status") == "spec_derived"
          and rev(W1) == 4 and wait_event("graph_updated", mark, 3.0), (txt, event_lines(mark)))
    info = server_info(W1)
    st, j = req(info["port"], "POST", "/api/spec-publish", {"Authorization": f"Bearer {info['bearer_token']}"})
    check("AC5 POST /api/spec-publish with the bearer token and no body gets 200 unchanged",
          st == 200 and j.get("published") is False and j.get("reason") == "unchanged" and j.get("revision") == 4, (st, j))
    check("AC5 no publish opened the browser a second time", len(opens()) == 1, opens())

def AC6():
    rc, data, txt = agent_publish(W1, "agent graph")
    check("AC6 an agent publish through the server makes revision 5, agent_published",
          rc == 0 and rev(W1) == 5 and status(W1) == "agent_published", txt)
    time.sleep(1.5)
    check("AC6 spec_changed_after_graph is false before a spec edit", delivery(W1).get("spec_changed_after_graph") is False,
          delivery(W1).get("spec_changed_after_graph"))
    mark = len(events_text())
    h = graph(W1)[1]
    write_spec(W1, SPEC1)
    check("AC6 a section edit after the agent publish sends spec_changed", wait_event("spec_changed", mark),
          event_lines(mark))
    time.sleep(1.5)
    check("AC6 the agent graph is kept: revision 5, agent_published, same bytes",
          rev(W1) == 5 and status(W1) == "agent_published" and graph(W1)[1] == h, (rev(W1), status(W1)))
    check("AC6 /api/delivery says spec_changed_after_graph: true", delivery(W1).get("spec_changed_after_graph") is True,
          delivery(W1))
    rc, data, txt = cli(W1, "publish", "--from-spec")
    check("AC6 --from-spec with the server running exits non-zero and names agent_published",
          rc != 0 and "agent_published" in txt and graph(W1)[1] == h, txt)
    info = server_info(W1)
    port, token = info["port"], info["bearer_token"]
    st, j = req(port, "POST", "/api/spec-publish", {"Authorization": f"Bearer {token}", "Origin": f"http://127.0.0.1:{port}"}, b"{}")
    check("AC6 POST /api/spec-publish with an Origin header gets 403", st == 403, (st, j))
    st, j = req(port, "POST", "/api/spec-publish", {}, b"{}")
    check("AC6 POST /api/spec-publish with no bearer token gets 401", st == 401, (st, j))
    st, j = req(port, "POST", "/api/spec-publish", {"Authorization": f"Bearer {token}"}, b'{"x": 1}')
    check("AC6 POST /api/spec-publish with an unknown body field gets 400", st == 400, (st, j))
    mark = len(events_text())
    write_spec(W1, spec_text(before=BEFORE + ["  A ==> B"]))
    check("AC6 over the agent graph, a section edit that does not convert still sends spec_changed",
          wait_event("spec_changed", mark), event_lines(mark))
    time.sleep(1.5)
    check("AC6 ... and adds no spec checkpoint_error, keeps the graph and keeps the notice",
          spec_errors(W1) == [] and rev(W1) == 5 and graph(W1)[1] == h
          and delivery(W1).get("spec_changed_after_graph") is True, (spec_errors(W1), rev(W1)))
    rc, data, txt = agent_publish(W1, "agent graph two")
    time.sleep(0.5)
    check("AC6 a new graph revision clears the notice", rc == 0 and rev(W1) == 6
          and delivery(W1).get("spec_changed_after_graph") is False, (txt, delivery(W1).get("spec_changed_after_graph")))
    cli(W1, "serve-stop")
    rc, srv, txt = cli(W1, "serve", "--no-open")
    time.sleep(3.0)
    check("AC6 a restart with no edit makes no revision and sets no notice",
          rc == 0 and rev(W1) == 6 and delivery(W1).get("spec_changed_after_graph") is False, (rc, rev(W1), txt))
    cli(W1, "serve-stop")

def AC7():
    rc, srv, txt = cli(N1, "serve", "--no-open")
    time.sleep(3.0)
    check("AC7 with CURRENT_HOP: NONE the server makes no graph", rc == 0 and graph(N1)[0] is None, txt)
    cli(N1, "serve-stop")
    for repo in REPOS:
        same = all(hashlib.sha256(open(os.path.join(repo, rel), "rb").read()).hexdigest() == GUARD_HASH[repo][rel]
                   for rel in GUARDED)
        check(f"AC7 {os.path.basename(repo)}: the envelope, the law shard, the oracle file and the hop state keep their bytes",
              same)
        lines = [l for l in git(repo, "status", "--porcelain", "--untracked-files=all").splitlines() if l.strip()]
        bad = [l for l in lines if not (l[3:] == SPEC_REL or l[3:].startswith("docs/cascade/canvas/")
                                       or l[3:].startswith(".cascade/"))]
        check(f"AC7 {os.path.basename(repo)}: git status shows changes only in the spec and under docs/cascade/canvas/",
              not bad, bad)

for fn in (AC5, AC6, AC7):
    ac(fn)
STOP.set()
PY

# ---- AC8 — the browser view ---------------------------------------------------------------------------------------------
if command -v node >/dev/null 2>&1; then
  node "$ROOT/tests/fixtures/t120/check_spec_ui.mjs" "$ROOT/canvas/public" >> "$OUT" 2>&1 \
    || echo "FAIL    AC8 the browser fixture exited non-zero" >> "$OUT"
else
  echo "FAIL    AC8 node is required for the browser fixture" >> "$OUT"
fi

# ---- AC9 — docs and release 3.5.16 -------------------------------------------------------------------------------------
if python3 - "$ROOT" <<'PY'
import json, re, sys
root = sys.argv[1]
usage = open(f"{root}/USAGE.md", encoding="utf-8").read()
m = re.search(r"^### B30\..*?(?=^### |\Z)", usage, re.M | re.S)
assert m, "USAGE.md has no ### B30 section"
for needle in ("publish --from-spec", "spec_derived", "Before vs after", "spec changed after this graph"):
    assert needle in m.group(0), f"USAGE.md B30 does not name {needle!r}"
PY
then
  echo "PASS    AC9 USAGE.md B30 names publish --from-spec, spec_derived, Before vs after and the drawer notice" >> "$OUT"
else
  echo "FAIL    AC9 USAGE.md B30 does not describe the spec-derived graph" >> "$OUT"
fi
if python3 - "$ROOT" <<'PY'
import json, re, sys
root = sys.argv[1]
v = open(f"{root}/VERSION", encoding="utf-8").read().strip()
assert tuple(int(x) for x in v.split(".")) >= (3, 5, 16), f"VERSION {v} is older than 3.5.16"
assert json.load(open(f"{root}/.claude-plugin/plugin.json"))["version"] == v, "claude plugin.json version"
assert json.load(open(f"{root}/.codex-plugin/plugin.json"))["version"] == v, "codex plugin.json version"
mk = json.load(open(f"{root}/.claude-plugin/marketplace.json"))
assert [p.get("version") for p in mk.get("plugins", []) if p.get("name") == "bdd"] == [v], "marketplace.json version"
log = open(f"{root}/CHANGELOG.md", encoding="utf-8").read()
m = re.search(r"^## 3\.5\.16 .*?(?=^## |\Z)", log, re.M | re.S)
assert m, "CHANGELOG.md has no ## 3.5.16 section"
for needle in ("--from-spec", "spec_derived", "Before vs after", "/api/spec-publish"):
    assert needle in m.group(0), f"the 3.5.16 entry does not name {needle!r}"
readme = open(f"{root}/README.md", encoding="utf-8").read()
assert f"Current release: **{v}**" in readme, "README.md does not name the current release"
assert "t120 in 3.5.16" in readme, "README.md release list lacks t120 in 3.5.16"
PY
then
  echo "PASS    AC9 release 3.5.16: VERSION, manifests, CHANGELOG and README agree" >> "$OUT"
else
  echo "FAIL    AC9 release 3.5.16 is incomplete" >> "$OUT"
fi

cat "$OUT"
pass="$(grep -c '^PASS' "$OUT")"
fail="$(grep -c '^FAIL' "$OUT")"
echo "T120 $pass/$((pass + fail))"
[[ "$fail" -eq 0 && "$pass" -gt 0 ]]
