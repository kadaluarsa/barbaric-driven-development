"""Spec-derived canvas graph (t120): the current hop spec's `## Before vs after` Mermaid blocks as a `spec_derived` graph."""
from __future__ import annotations

import hashlib
import re
import uuid
from pathlib import Path

from .bridge import hop_state
from .context import live_expected_context, worktree_fingerprint
from .store import CanvasStore, ConflictError, StoreError, validate_graph

HEADING = "## Before vs after"
HEADERS = {"flowchart TD": "TD", "flowchart LR": "LR", "graph TD": "TD", "graph LR": "LR"}
KEYWORDS = {"end", "subgraph", "graph", "flowchart", "direction", "style", "classDef", "class", "click", "linkStyle"}
ID = r"[A-Za-z_][A-Za-z0-9_]*"

UNQ = r'[^\[\](){}"]*'   # unquoted label text: no brackets, parentheses, braces or quotes


def _node(p: str) -> str:
    return (rf'(?P<{p}id>{ID})(?:\[(?P<{p}sq>' + UNQ + r')\]|\["(?P<' + p + r'dq>[^"]*)"\]|\((?P<' + p + 'rd>' + UNQ + r')\)|\{"(?P<' + p + r'bq>[^"]*)"\}|\{(?P<' + p + 'br>' + UNQ + r')\})?')


ALONE = re.compile(rf"^{_node('a')}$")
EDGE = re.compile(rf"^{_node('a')}\s*(?:(?P<asy>-\.->)|-->\|(?P<pl>[^|]*)\||(?P<pln>-->)|--\s+(?P<tl>.+?)\s+-->)\s*{_node('b')}$")


class SpecError(Exception):
    def __init__(self, msg: str, line: int):
        super().__init__(msg)
        self.line = line


class NoSection(Exception):
    pass


class NoHop(Exception):
    pass


def spec_rel(stage: str, slice_name: str) -> str:
    return f"docs/cascade/{stage}-{slice_name}.md"


def section(text: str) -> tuple[int, list[str]] | None:
    """The `## Before vs after` heading's line index and its lines, up to the next `## ` heading; None without it."""
    lines = text.split("\n")
    start = next((i for i, line in enumerate(lines) if line.rstrip() == HEADING), None)
    if start is None:
        return None
    end = next((j for j in range(start + 1, len(lines)) if lines[j].startswith("## ")), len(lines))
    return start, lines[start:end]


def section_sha(text: str) -> str | None:
    """SHA-256 of the section's lines joined with newlines; None without the section."""
    sec = section(text)
    return None if sec is None else hashlib.sha256("\n".join(sec[1]).encode("utf-8")).hexdigest()


def _label(m, p):
    return next((v.strip() for v in (m.group(p + g) for g in ("sq", "dq", "rd", "bq", "br")) if v is not None), None)


def _block(fence: int, lines: list[tuple[int, str]], path: str) -> dict:
    """One Mermaid block; `fence` is the line of its opening fence, named when the block has no line (t120 punch)."""
    body = [(n, l) for n, l in lines if l.strip()]
    if not body or body[0][1].strip() not in HEADERS:
        ln = body[0][0] if body else fence
        raise SpecError(f"unsupported Mermaid at {path}:{ln}", ln)
    direction = HEADERS[body[0][1].strip()]
    order: list[str] = []
    titles: dict[str, str] = {}
    edges: list[dict] = []
    pairs: dict[tuple[str, str], int] = {}

    def see(m, p, ln):
        nid, lab = m.group(p + "id"), _label(m, p)
        if nid in KEYWORDS or lab == "":
            raise SpecError(f"unsupported Mermaid at {path}:{ln}", ln)
        if nid not in titles:
            order.append(nid)
            titles[nid] = nid
        if lab is not None:
            titles[nid] = lab
        return nid

    for ln, raw in body[1:]:
        s = raw.strip()
        m = ALONE.match(s)
        if m:
            see(m, "a", ln)
            continue
        m = EDGE.match(s)
        if not m:
            raise SpecError(f"unsupported Mermaid at {path}:{ln}", ln)
        a, b = see(m, "a", ln), see(m, "b", ln)
        if m.group("asy"):
            label, delivery = "", "async"
        elif m.group("pl") is not None:
            label, delivery = m.group("pl").strip(), "direct"
            if not label:
                raise SpecError(f"unsupported Mermaid at {path}:{ln}", ln)
        elif m.group("pln"):
            label, delivery = "", "direct"
        else:
            label, delivery = m.group("tl").strip(), "direct"
        k = pairs.get((a, b), 0) + 1
        pairs[(a, b)] = k
        edges.append({"id": f"{a}->{b}" + (f"#{k}" if k > 1 else ""), "from": a, "to": b, "label": label, "delivery": delivery})
    nodes = []
    for k, nid in enumerate(order):
        if direction == "TD":
            x, y = 40 + 200 * (k // 4), 40 + 120 * (k % 4)
        else:
            x, y = 40 + 200 * (k % 4), 40 + 120 * (k // 4)
        nodes.append({"id": nid, "title": titles[nid], "kind": "spec", "x": x, "y": y, "description": "",
                      "source_refs": [], "law_ids": [], "ac_ids": []})
    return {"nodes": nodes, "edges": edges}


def convert(repo: Path, text: str, path: str) -> tuple[dict, str]:
    sec = section(text)
    if sec is None:
        raise NoSection(f"no `{HEADING}` section in {path}")
    start, lines = sec
    blocks, cur = [], None
    for off, l in enumerate(lines):
        n = start + off + 1
        if cur is None and l.strip() == "```mermaid":
            cur, fence = [], n
        elif cur is not None and l.strip() == "```":
            blocks.append((fence, cur))
            cur = None
            if len(blocks) == 2:
                break
        elif cur is not None:
            cur.append((n, l))
    if len(blocks) < 2:
        raise SpecError(f"`{HEADING}` needs two Mermaid blocks at {path}:{start + 1}", start + 1)
    views = {"before": _block(*blocks[0], path), "after": _block(*blocks[1], path)}
    title = next((l[2:].strip() for l in text.split("\n") if l.startswith("# ")), path)
    g = {"schema_version": 1, "title": title, "spec_ref": path, "source_tree_fingerprint": worktree_fingerprint(repo),
         "views": views}
    try:
        validate_graph(g)
    except StoreError as exc:
        raise SpecError(f"{exc} at {path}:{start + 1}", start + 1) from None
    return g, hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest()


def outcome(res: dict, rel: str) -> tuple[int, dict]:
    """The HTTP code and the R4.3 object for a `publish_spec` result."""
    if res["result"] == "published":
        return 200, {"published": True, "revision": res["revision"], "status": "spec_derived", "spec_ref": rel}
    if res["result"] == "unchanged":
        return 200, {"published": False, "reason": "unchanged", "revision": res["revision"]}
    return 409, {"error": f"the current graph is {res['status']}; the spec graph does not replace it",
                 "revision": res["revision"]}


def publish_spec(store: CanvasStore, repo: Path) -> dict:
    hs = hop_state(repo)
    if hs["hop"] not in ("GENERATE", "EXECUTE") or not hs["stage"] or not hs["slice"]:
        raise NoHop("no GENERATE or EXECUTE hop with a stage and a slice")
    st, sl = hs["stage"], hs["slice"]
    store.slice_dir(st, sl)
    rel = spec_rel(st, sl)
    try:
        raw = (repo / rel).read_bytes()
    except OSError:
        raise NoSection(f"no `{HEADING}` section: {rel} cannot be read") from None
    cur = store.read_graph(st, sl)
    cur_status = ((cur or {}).get("reconciliation") or {}).get("status")
    if cur is not None and cur_status != "spec_derived":
        return {"result": "kept", "status": cur_status, "revision": int(cur["context"]["revision"])}
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:   # t120 punch: a line, not a crash; after the R2.2 protection check
        ln = raw[:exc.start].count(b"\n") + 1
        raise SpecError(f"the spec is not UTF-8 at {rel}:{ln}", ln) from None
    g, sha = convert(repo, text, rel)
    for _ in range(3):
        try:
            return store.write_spec_graph(st, sl, g, spec_sha256=sha, expected_context=live_expected_context(repo, st, sl),
                                          client_request_id=f"spec-{uuid.uuid4().hex}")
        except ConflictError:
            continue
    raise ConflictError("the graph changed during the spec publish")
