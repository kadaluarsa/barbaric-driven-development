"""Version-bound rendered PNG capture and safe review export/import (t116 / C4).

Stores capture state and PNG artifacts strictly inside ignored `.cascade/canvas/captures/`, validates PNG
chunks/CRC32/dimensions/IEND while forbidding text metadata chunks, scrubs tokens/cookies/launch secrets/local
absolute paths/hostile markup from exports, and performs context-bound schema-validated JSON import with
queue-status neutralization so imported feedback can never trigger unsolicited native agent turns.
"""
from __future__ import annotations

import base64
import hashlib
import json
import math
import os
import re
import struct
import time
import uuid
import zlib
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape

from . import owner as owner_mod
from .bridge import git, hop_state
from .context import SourceRefError, _check_sensitive_parts, worktree_fingerprint
from .evidence import read_evidence_bundle
from .store import (
    ANCHOR_KINDS,
    AUTHOR_ROLES,
    GRAPH_KEYS,
    MAX_FEEDBACK_MUTATION_BYTES,
    MAX_GRAPH_BYTES,
    MAX_MESSAGE_BYTES,
    VIEWS,
    CanvasStore,
    CorruptDocumentError,
    StoreError,
    parse_strict_json,
    validate_graph,
)

CAPTURE_SCHEMA_VERSION = 1
EXPORT_SCHEMA_VERSION = 1
CAPTURE_TIMEOUT_S = 15.0
MAX_PNG_EDGE = 4096
MAX_PNG_BYTES = 16 * 1024 * 1024
MAX_CAPTURE_UPLOAD_BYTES = 22 * 1024 * 1024
MAX_IMPORT_BYTES = 10 * 1024 * 1024
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
CAPTURE_VIEWS = ("before", "after")
EXPORT_FORMATS = ("json", "md", "svg", "png")
SAFE_CAPTURE_ID = re.compile(r"^cap_[0-9a-f]{16}\Z")
FORBIDDEN_PNG_CHUNKS = {b"tEXt", b"iTXt", b"zTXt"}
IMPORT_ROOT_KEYS = {"export_schema_version", "exported_at", "provenance", "graph", "feedback", "evidence"}
IMPORT_REQ_KEYS = {"export_schema_version", "provenance", "graph", "feedback"}
THREAD_STATES = {"open", "answered", "resolved"}
ACTIVE_DELIVERY_STATUSES = {"queued", "received", "investigating"}
ALLOWED_IMPORT_DELIVERY = ACTIVE_DELIVERY_STATUSES | {
    "answered", "cancelled", "failed", "saved_disconnected", "imported",
    "unacknowledged", "interrupted", "budget_exhausted",
}

_SCRUB_PATTERNS = (
    (re.compile(r"(?i)Bearer\s+[A-Za-z0-9._~+/=-]{8,}"), "Bearer [REDACTED]"),
    (re.compile(r"bdd_canvas_session=[A-Za-z0-9._~+/=-]+"), "bdd_canvas_session=[REDACTED]"),
    (re.compile(r"(?i)launch_secret[\"']?\s*[:=]\s*[\"']?[A-Za-z0-9._~+/=-]+"), "launch_secret=[REDACTED]"),
    (re.compile(r"\blaunch=[A-Za-z0-9._~+/=-]+"), "launch=[REDACTED]"),
    (re.compile(r"/(?:Users|home|private/var|private/tmp|var/folders|tmp|etc|opt|var|root|Volumes)/[^\s\"'<>|]+"),
     "<redacted-path>"),
    (re.compile(r"(?is)<script\b[^>]*>.*?</script>"), "[scrubbed]"),
    (re.compile(r"(?is)<iframe\b[^>]*>.*?</iframe>"), "[scrubbed]"),
    (re.compile(r"(?is)<object\b[^>]*>.*?</object>"), "[scrubbed]"),
    (re.compile(r"(?is)<svg\b[^>]*>.*?</svg>"), "[scrubbed]"),
    (re.compile(r"(?is)<(?:embed|img|meta|script|iframe|object|svg)\b[^>]*>"), "[scrubbed]"),
    (re.compile(r"(?i)\bon(?:error|load|click|focus|blur|mouseover|mouseenter|submit|input|change|keydown|keyup)\s*="),
     "data-scrubbed="),
    (re.compile(r"(?i)\b(?:javascript|vbscript|file):[^\s\"'<>)]*"), "[scrubbed-uri]"),
    (re.compile(r"(?i)data:(?:text/html|image/svg\+xml)[^\s\"'<>)]*"), "[scrubbed-uri]"),
    (re.compile(r"(?i)!\[[^\]]*\]\(\s*https?://[^)]+\)"), "[scrubbed-image]"),
)

_HOSTILE_IMPORT_RE = re.compile(
    r"(?i)(?:<(?:script|iframe|svg|object|embed|img|meta)\b"
    r"|\b(?:javascript|vbscript|file):"
    r"|data:(?:text/html|image/svg\+xml)"
    r"|\bon[a-z]+\s*="
    r"|!\[[^\]]*\]\(\s*https?://)",
)


class CaptureError(StoreError):
    status_code = 400


class CaptureNotFoundError(CaptureError):
    status_code = 404


class CaptureConflictError(CaptureError):
    status_code = 409


class CaptureTooLargeError(CaptureError):
    status_code = 413


class CaptureUnavailableError(CaptureError):
    status_code = 503


def _utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def captures_dir(repo: Path) -> Path:
    return owner_mod.canvas_dir(repo) / "captures"


def _atomic_write_bytes(path: Path, raw: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.parent / f".{path.name}.{os.getpid()}.{uuid.uuid4().hex[:8]}.tmp"
    with open(tmp, "wb") as fh:
        fh.write(raw)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, path)


def _atomic_write_json(path: Path, obj: dict) -> None:
    _atomic_write_bytes(path, (json.dumps(obj, indent=2, allow_nan=False) + "\n").encode("utf-8"))


def _require_capture_id(capture_id: str) -> str:
    if not isinstance(capture_id, str) or not SAFE_CAPTURE_ID.match(capture_id):
        raise CaptureError(f"invalid capture_id: {capture_id!r}")
    return capture_id


def _load_capture_meta(repo: Path, capture_id: str) -> tuple[Path, dict]:
    cid = _require_capture_id(capture_id)
    meta_path = captures_dir(repo) / f"{cid}.json"
    if not meta_path.is_file():
        raise CaptureNotFoundError(f"unknown capture_id: {cid}")
    try:
        rec = json.loads(meta_path.read_text(encoding="utf-8"))
    except ValueError as exc:
        raise CorruptDocumentError(f"corrupt capture metadata {cid}: {exc}") from None
    if not isinstance(rec, dict):
        raise CorruptDocumentError(f"corrupt capture metadata {cid}: root must be an object")
    return meta_path, rec


def validate_png_bytes(data: bytes) -> tuple[int, int]:
    if len(data) > MAX_PNG_BYTES:
        raise CaptureTooLargeError(f"PNG exceeds {MAX_PNG_BYTES} bytes")
    if len(data) < 33 or data[:8] != PNG_MAGIC:
        raise CaptureError("invalid PNG signature")
    off, idx, w, h = 8, 0, 0, 0
    saw_idat, saw_iend = False, False
    total = len(data)
    while off < total:
        if off + 12 > total:
            raise CaptureError("truncated PNG chunk")
        length, ctype = struct.unpack(">I4s", data[off:off + 8])
        end = off + 8 + length
        if end + 4 > total:
            raise CaptureError("truncated PNG chunk payload")
        crc_got = struct.unpack(">I", data[end:end + 4])[0]
        if crc_got != (zlib.crc32(data[off + 4:end]) & 0xFFFFFFFF):
            raise CaptureError("corrupt PNG chunk CRC")
        chunk_data = data[off + 8:end]
        if idx == 0:
            if ctype != b"IHDR" or length != 13:
                raise CaptureError("missing PNG IHDR chunk")
            w, h, bit_depth, color_type, comp, filt, interlace = struct.unpack(">IIBBBBB", chunk_data)
            if not all((
                1 <= w <= MAX_PNG_EDGE, 1 <= h <= MAX_PNG_EDGE,
                bit_depth in (1, 2, 4, 8, 16), color_type in (0, 2, 3, 4, 6),
                comp == 0, filt == 0, interlace in (0, 1),
            )):
                raise CaptureError(f"invalid PNG IHDR parameters ({w}x{h})")
        elif ctype in FORBIDDEN_PNG_CHUNKS:
            raise CaptureError("PNG text metadata chunks are forbidden")
        elif ctype == b"IDAT":
            saw_idat = True
        elif ctype == b"IEND":
            if length != 0 or end + 4 != total:
                raise CaptureError("invalid PNG IEND trailer")
            saw_iend = True
        off = end + 4
        idx += 1
    if not (saw_idat and saw_iend):
        raise CaptureError("incomplete PNG stream")
    return w, h


CAPTURE_CREATE_KEYS = {"view", "revision", "document_hash", "timeout_seconds"}
CAPTURE_UPLOAD_KEYS = {"rendered_revision", "rendered_hash", "png_base64", "failed_reason"}


def parse_capture_create(data: dict) -> dict:
    if not (set(data.keys()) <= CAPTURE_CREATE_KEYS):
        raise CaptureError("unknown keys in capture request")
    return {
        "view": data.get("view", "after"),
        "target_revision": data.get("revision"),
        "target_hash": data.get("document_hash"),
        "timeout_s": data.get("timeout_seconds", CAPTURE_TIMEOUT_S),
    }


def parse_capture_upload(data: dict) -> dict:
    if not (set(data.keys()) <= CAPTURE_UPLOAD_KEYS):
        raise CaptureError("unknown keys in capture upload")
    if "failed_reason" in data and data["failed_reason"] is not None:
        return {"failed_reason": str(data["failed_reason"])}
    b64 = data.get("png_base64")
    if not isinstance(b64, str) or not b64:
        raise CaptureError("png_base64 is required")
    try:
        png_bytes = base64.b64decode(b64, validate=True)
    except ValueError:
        raise CaptureError("invalid base64 in png_base64") from None
    return {
        "png_bytes": png_bytes,
        "rendered_revision": data.get("rendered_revision"),
        "rendered_hash": data.get("rendered_hash"),
    }


def create_capture(
    repo: Path, *, stage: str, slice_name: str, view: str = "after",
    target_revision: int | None = None, target_hash: str | None = None,
    browser_connected: bool, timeout_s: float = CAPTURE_TIMEOUT_S,
) -> dict:
    root = Path(os.path.realpath(repo))
    if view not in CAPTURE_VIEWS:
        raise CaptureError(f"invalid view: {view!r}")
    if isinstance(timeout_s, bool) or not isinstance(timeout_s, (int, float)) or not (
        math.isfinite(timeout_s) and 0 < float(timeout_s) <= CAPTURE_TIMEOUT_S
    ):
        raise CaptureError(f"timeout_seconds must be in (0, {CAPTURE_TIMEOUT_S}]")
    if target_revision is not None and (isinstance(target_revision, bool) or not isinstance(target_revision, int)):
        raise CaptureError("revision must be an integer")
    if target_hash is not None and not isinstance(target_hash, str):
        raise CaptureError("document_hash must be a string")

    ev = read_evidence_bundle(root, stage=stage, slice_name=slice_name)
    store = CanvasStore(root)
    with store.lock():
        g_doc = store.read_graph(stage, slice_name)
        if g_doc is None:
            raise CaptureNotFoundError("no graph published for active slice")
        rev = int(g_doc["context"]["revision"])
        doc_hash = str(g_doc["document_hash"])
        if target_revision is not None and target_revision != rev:
            raise CaptureConflictError(f"graph revision mismatch: expected {target_revision}, live {rev}")
        if target_hash is not None and target_hash != doc_hash:
            raise CaptureConflictError("graph document_hash mismatch")
        cid = f"cap_{uuid.uuid4().hex[:16]}"
        now = time.time()
        rec = {
            "schema_version": CAPTURE_SCHEMA_VERSION,
            "capture_id": cid,
            "stage": stage,
            "slice": slice_name,
            "view": view,
            "revision": rev,
            "document_hash": doc_hash,
            "evidence_fingerprint": ev["source_tree_fingerprint"],
            "evidence_freshness": ev["freshness"],
            "status": "pending" if browser_connected else "unavailable",
            "error": None if browser_connected else "no connected browser client for capture",
            "width": None,
            "height": None,
            "output_path": None,
            "created_at": _utc_now(),
            "created_at_epoch": now,
            "timeout_seconds": float(timeout_s),
            "expires_at_epoch": now + float(timeout_s),
            "visual_inspection": {
                "status": "not_inspected", "host_image_tool": None, "notes": "", "bdd_acceptance": False,
            },
        }
        _atomic_write_json(captures_dir(root) / f"{cid}.json", rec)
        return rec


def _expire_if_needed(meta_path: Path, rec: dict, now: float) -> None:
    if rec["status"] == "pending" and now >= float(rec["expires_at_epoch"]):
        rec["status"] = "failed"
        rec["error"] = "capture timed out after waiting for browser render"
        _atomic_write_json(meta_path, rec)


def get_capture(repo: Path, capture_id: str) -> dict:
    root = Path(os.path.realpath(repo))
    with CanvasStore(root).lock():
        meta_path, rec = _load_capture_meta(root, capture_id)
        _expire_if_needed(meta_path, rec, time.time())
    ev = read_evidence_bundle(root, stage=rec["stage"], slice_name=rec["slice"])
    return {**rec, "evidence_fingerprint": ev["source_tree_fingerprint"], "evidence_freshness": ev["freshness"]}


def upload_capture(
    repo: Path, capture_id: str, *, png_bytes: bytes | None = None,
    rendered_revision: int | None = None, rendered_hash: str | None = None,
    failed_reason: str | None = None,
) -> dict:
    root = Path(os.path.realpath(repo))
    store = CanvasStore(root)
    with store.lock():
        meta_path, rec = _load_capture_meta(root, capture_id)
        _expire_if_needed(meta_path, rec, time.time())
        if rec["status"] != "pending":
            raise CaptureConflictError(f"capture {capture_id} is not pending (status: {rec['status']})")
        if failed_reason is not None:
            rec["status"] = "failed"
            rec["error"] = str(failed_reason)[:500]
            _atomic_write_json(meta_path, rec)
            return rec
        if isinstance(rendered_revision, bool) or not isinstance(rendered_revision, int) or not isinstance(rendered_hash, str):
            raise CaptureError("rendered_revision (int) and rendered_hash (str) are required")
        if rendered_revision != rec["revision"] or rendered_hash != rec["document_hash"]:
            rec["status"] = "failed"
            rec["error"] = "rendered revision or document_hash mismatch"
            _atomic_write_json(meta_path, rec)
            raise CaptureConflictError(rec["error"])
        live_g = store.read_graph(rec["stage"], rec["slice"])
        if live_g is None or int(live_g["context"]["revision"]) != rec["revision"] or live_g["document_hash"] != rec["document_hash"]:
            rec["status"] = "failed"
            rec["error"] = "graph mutated during capture"
            _atomic_write_json(meta_path, rec)
            raise CaptureConflictError(rec["error"])
        w, h = validate_png_bytes(png_bytes or b"")
        png_path = captures_dir(root) / f"{rec['capture_id']}.png"
        _atomic_write_bytes(png_path, png_bytes or b"")
        rec["status"] = "ready"
        rec["error"] = None
        rec["width"] = w
        rec["height"] = h
        rec["output_path"] = str(png_path)
        rec["completed_at"] = _utc_now()
        _atomic_write_json(meta_path, rec)
        return rec


def record_visual_inspection(repo: Path, capture_id: str, *, host_image_tool: str | None, notes: str = "") -> dict:
    root = Path(os.path.realpath(repo))
    store = CanvasStore(root)
    with store.lock():
        meta_path, rec = _load_capture_meta(root, capture_id)
        _expire_if_needed(meta_path, rec, time.time())
        tool = (host_image_tool or "").strip()
        if not tool or tool.lower() == "none":
            rec["visual_inspection"] = {
                "status": "unavailable", "host_image_tool": None,
                "notes": (notes or "host lacks image input; visual inspection not claimed")[:2000],
                "bdd_acceptance": False,
            }
            _atomic_write_json(meta_path, rec)
            return rec
        if not str(notes or "").strip():
            raise CaptureError("visual inspection requires non-empty --notes describing findings")
        if rec["status"] != "ready" or not rec.get("output_path") or not Path(rec["output_path"]).is_file():
            raise CaptureConflictError("cannot record visual inspection before capture is ready")
        live_g = store.read_graph(rec["stage"], rec["slice"])
        if live_g is None or int(live_g["context"]["revision"]) != rec["revision"] or live_g["document_hash"] != rec["document_hash"]:
            raise CaptureConflictError("capture no longer matches live graph revision/hash")
        rec["visual_inspection"] = {
            "status": "inspected", "host_image_tool": tool, "inspected_at": _utc_now(),
            "notes": str(notes).strip()[:2000], "bdd_acceptance": False,
        }
        _atomic_write_json(meta_path, rec)
        return rec


# ---------- Scrubbing & Safe Export ----------

def _server_secrets(repo: Path, extra_secrets: list[str] | None) -> list[str]:
    vals: list[str] = []
    srv_file = owner_mod.canvas_dir(repo) / "server.json"
    if srv_file.is_file():
        try:
            info = json.loads(srv_file.read_text(encoding="utf-8"))
            for key in ("bearer_token", "launch_secret"):
                v = info.get(key)
                if isinstance(v, str) and v:
                    vals.append(v)
        except (OSError, ValueError):
            pass
    for item in (extra_secrets or []):
        if isinstance(item, str) and item:
            vals.append(item)
    return vals


def scrub_text(text: str, repo: Path, extra_secrets: list[str] | None = None) -> str:
    out = str(text)
    for sec in _server_secrets(repo, extra_secrets):
        out = out.replace(sec, "[REDACTED]")
    for p in {os.path.realpath(repo), os.path.abspath(repo)}:
        out = out.replace(p, "<repo>")
    for rx, repl in _SCRUB_PATTERNS:
        out = rx.sub(repl, out)
    return out


def _scrub_obj(obj, repo: Path, extra_secrets: list[str] | None):
    if isinstance(obj, str):
        return scrub_text(obj, repo, extra_secrets)
    if isinstance(obj, list):
        return [_scrub_obj(v, repo, extra_secrets) for v in obj]
    if isinstance(obj, dict):
        return {scrub_text(k, repo, extra_secrets): _scrub_obj(v, repo, extra_secrets) for k, v in obj.items()}
    return obj


def _resolve_slice(repo: Path, stage: str | None, slice_name: str | None) -> tuple[str, str]:
    hs = hop_state(repo)
    return stage or hs["stage"], slice_name or hs["slice"]


def build_export_bundle(
    repo: Path, *, stage: str | None = None, slice_name: str | None = None,
    include_stderr: bool, extra_secrets: list[str] | None = None,
) -> dict:
    root = Path(os.path.realpath(repo))
    st, sl = _resolve_slice(root, stage, slice_name)
    store = CanvasStore(root)
    with store.lock():
        g_doc = store.read_graph(st, sl)
        if g_doc is None:
            raise CaptureNotFoundError("no graph published for active slice")
        fb_doc = store.read_feedback(st, sl)
    ev = read_evidence_bundle(root, stage=st, slice_name=sl)
    hs = hop_state(root)

    clean_graph = {k: g_doc[k] for k in GRAPH_KEYS if k in g_doc}
    clean_fb = {
        "schema_version": int(fb_doc.get("schema_version", 1)),
        "threads": fb_doc.get("threads") or [],
        "acknowledgments": fb_doc.get("acknowledgments") or [],
    }
    cols = []
    for c in ev.get("collections") or []:
        entry = {
            "id": c.get("id"), "kind": c.get("kind"), "status": c.get("status"),
            "exit_code": c.get("exit_code"), "freshness": c.get("freshness"),
            "stdout": c.get("stdout") or "", "collected_at": c.get("collected_at"),
        }
        if include_stderr:
            entry["stderr"] = c.get("stderr") or ""
        cols.append(entry)

    bundle = {
        "export_schema_version": EXPORT_SCHEMA_VERSION,
        "exported_at": _utc_now(),
        "provenance": {
            "repo_name": root.name,
            "branch": git(root, "rev-parse", "--abbrev-ref", "HEAD"),
            "hop": hs["hop"],
            "stage": st,
            "slice": sl,
            "graph_revision": int(g_doc["context"]["revision"]),
            "graph_document_hash": g_doc["document_hash"],
            "feedback_revision": int(fb_doc["revision"]),
            "feedback_document_hash": fb_doc["document_hash"],
            "evidence_fingerprint": ev["source_tree_fingerprint"],
            "evidence_freshness": ev["freshness"],
            "reconciliation_status": (g_doc.get("reconciliation") or {}).get("status", "agent_published"),
            "bdd_acceptance": False,
        },
        "graph": clean_graph,
        "feedback": clean_fb,
        "evidence": {
            "freshness": ev["freshness"],
            "source_tree_fingerprint": ev["source_tree_fingerprint"],
            "collections": cols,
        },
    }
    return _scrub_obj(bundle, root, extra_secrets)


def render_graph_svg(bundle: dict, *, view: str) -> str:
    if view not in CAPTURE_VIEWS:
        raise CaptureError(f"invalid view: {view!r}")
    prov = bundle["provenance"]
    vdata = bundle["graph"]["views"][view]
    nodes = vdata["nodes"]
    edges = vdata["edges"]
    by_id = {n["id"]: n for n in nodes}

    xs = [float(n["x"]) for n in nodes] + [float(n["x"]) + 160.0 for n in nodes]
    ys = [float(n["y"]) for n in nodes] + [float(n["y"]) + 48.0 for n in nodes]
    min_x = min(xs) - 40.0 if xs else 0.0
    min_y = min(ys) - 80.0 if ys else 0.0
    vb_w = max(1440.0, (max(xs) + 40.0 - min_x) if xs else 1440.0)
    vb_h = max(900.0, (max(ys) + 40.0 - min_y) if ys else 900.0)
    scale = min(1.0, MAX_PNG_EDGE / max(vb_w, vb_h))
    out_w = max(1, min(MAX_PNG_EDGE, int(round(vb_w * scale))))
    out_h = max(1, min(MAX_PNG_EDGE, int(round(vb_h * scale))))

    banner = (
        f"{prov['stage']}/{prov['slice']} • {view} • rev {prov['graph_revision']} • "
        f"{prov['graph_document_hash'][:12]} • evidence: {prov['evidence_freshness']} • "
        f"{bundle['graph']['title']}"
    )
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{out_w}" height="{out_h}" '
        f'viewBox="{min_x:.0f} {min_y:.0f} {vb_w:.0f} {vb_h:.0f}">',
        f'<rect x="{min_x:.0f}" y="{min_y:.0f}" width="{vb_w:.0f}" height="{vb_h:.0f}" fill="#f6f7f9"/>',
        f'<text x="{min_x + 20:.0f}" y="{min_y + 28:.0f}" font-family="sans-serif" font-size="14" '
        f'font-weight="bold" fill="#17202a">{xml_escape(banner)}</text>',
    ]
    for e in edges:
        a, b = by_id[e["from"]], by_id[e["to"]]
        x1, y1 = float(a["x"]) + 80.0, float(a["y"]) + 24.0
        x2, y2 = float(b["x"]) + 80.0, float(b["y"]) + 24.0
        parts.append(f'<line x1="{x1:.0f}" y1="{y1:.0f}" x2="{x2:.0f}" y2="{y2:.0f}" stroke="#526071" stroke-width="1.5"/>')
        parts.append(
            f'<text x="{(x1 + x2) / 2:.0f}" y="{(y1 + y2) / 2 - 6:.0f}" font-family="sans-serif" '
            f'font-size="11" fill="#526071">{xml_escape(e["label"])}</text>',
        )
    for n in nodes:
        nx, ny = float(n["x"]), float(n["y"])
        parts.append(f'<rect x="{nx:.0f}" y="{ny:.0f}" width="160" height="48" rx="8" fill="#ffffff" stroke="#17202a" stroke-width="1.5"/>')
        parts.append(
            f'<text x="{nx + 12:.0f}" y="{ny + 28:.0f}" font-family="sans-serif" font-size="13" '
            f'font-weight="600" fill="#17202a">{xml_escape(n["title"])}</text>',
        )
    parts.append("</svg>")
    return "\n".join(parts) + "\n"


def render_review_markdown(bundle: dict) -> str:
    prov = bundle["provenance"]
    lines = [
        f"# Canvas Review — {bundle['graph']['title']}",
        "",
        f"- **Repository:** {prov['repo_name']} (`{prov['branch']}`)",
        f"- **Context:** `{prov['hop']} {prov['stage']} {prov['slice']}`",
        f"- **Graph revision:** `{prov['graph_revision']}` (`{prov['graph_document_hash']}`)",
        f"- **Evidence freshness:** `{prov['evidence_freshness']}` (`{prov['evidence_fingerprint']}`)",
        f"- **Reconciliation:** `{prov['reconciliation_status']}` (`bdd_acceptance: false`)",
        "",
    ]
    for vname in CAPTURE_VIEWS:
        v = bundle["graph"]["views"][vname]
        lines += [f"## View: {vname}", "", "### Components", ""]
        for n in v["nodes"]:
            lines.append(f"- **{n['title']}** (`{n['id']}`, {n['kind']}): {n['description']}")
        lines += ["", "### Edges", ""]
        for e in v["edges"]:
            lines.append(f"- `{e['from']}` -> `{e['to']}` [{e['delivery']}]: {e['label']}")
        lines.append("")
    lines += ["## Feedback Threads", ""]
    for th in bundle["feedback"]["threads"]:
        flag = " (orphaned)" if th.get("orphaned") else ""
        lines.append(f"### {th['id']} — {th['view']}/{th['anchor_kind']}/{th['anchor_id']} [{th['state']}]{flag}")
        for m in th["messages"]:
            lines.append(f"- **{m['author_role']}** ({m.get('author_label', '')}): {m['body']}")
        lines.append("")
    return "\n".join(lines)


def _find_matching_capture(repo: Path, stage: str, slice_name: str, view: str, rev: int, doc_hash: str,
                           capture_id: str | None) -> dict:
    if capture_id:
        _, rec = _load_capture_meta(repo, capture_id)
        if (rec.get("status") != "ready" or rec.get("stage") != stage or rec.get("slice") != slice_name
                or rec.get("view") != view or rec.get("revision") != rev or rec.get("document_hash") != doc_hash):
            raise CaptureConflictError("requested capture is not ready or does not match live graph")
        return rec
    cdir = captures_dir(repo)
    candidates = []
    if cdir.is_dir():
        for p in cdir.glob("cap_*.json"):
            try:
                rec = json.loads(p.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            if (rec.get("status") == "ready" and rec.get("stage") == stage and rec.get("slice") == slice_name
                    and rec.get("view") == view and rec.get("revision") == rev and rec.get("document_hash") == doc_hash):
                candidates.append(rec)
    if not candidates:
        raise CaptureConflictError("no ready capture matches live graph revision/hash")
    return max(candidates, key=lambda r: float(r.get("created_at_epoch") or 0.0))


def export_review(
    repo: Path, *, fmt: str, stage: str | None = None, slice_name: str | None = None,
    view: str = "after", output: Path | None = None, capture_id: str | None = None,
    include_stderr: bool, extra_secrets: list[str] | None = None,
) -> tuple[bytes, str, dict]:
    root = Path(os.path.realpath(repo))
    if fmt not in EXPORT_FORMATS:
        raise CaptureError(f"unsupported export format: {fmt!r}")
    if fmt == "png":
        if view not in CAPTURE_VIEWS:
            raise CaptureError(f"invalid view: {view!r}")
        st, sl = _resolve_slice(root, stage, slice_name)
        g_doc = CanvasStore(root).read_graph(st, sl)
        if g_doc is None:
            raise CaptureNotFoundError("no graph published for active slice")
        rev, doc_hash = int(g_doc["context"]["revision"]), g_doc["document_hash"]
        rec = _find_matching_capture(root, st, sl, view, rev, doc_hash, capture_id)
        png_path = Path(rec["output_path"])
        cdir_real = os.path.realpath(captures_dir(root))
        if not os.path.realpath(png_path).startswith(cdir_real + os.sep):
            raise CaptureConflictError("captured PNG path escapes captures directory")
        if not png_path.is_file():
            raise CaptureNotFoundError("captured PNG file is missing")
        raw = png_path.read_bytes()
        w, h = validate_png_bytes(raw)
        if output is not None:
            _atomic_write_bytes(output, raw)
        meta = {
            "format": "png", "capture_id": rec["capture_id"], "revision": rev, "document_hash": doc_hash,
            "width": w, "height": h, "output": str(output) if output else None, "bdd_acceptance": False,
        }
        return raw, "image/png", meta

    bundle = build_export_bundle(root, stage=stage, slice_name=slice_name,
                                 include_stderr=include_stderr, extra_secrets=extra_secrets)
    if fmt == "json":
        raw = (json.dumps(bundle, indent=2, allow_nan=False) + "\n").encode("utf-8")
        ctype = "application/json; charset=utf-8"
    elif fmt == "md":
        raw = render_review_markdown(bundle).encode("utf-8")
        ctype = "text/markdown; charset=utf-8"
    else:
        raw = render_graph_svg(bundle, view=view).encode("utf-8")
        ctype = "image/svg+xml; charset=utf-8"
    if output is not None:
        _atomic_write_bytes(output, raw)
    meta = {
        "format": fmt, "revision": bundle["provenance"]["graph_revision"],
        "document_hash": bundle["provenance"]["graph_document_hash"],
        "evidence_freshness": bundle["provenance"]["evidence_freshness"],
        "output": str(output) if output else None, "bdd_acceptance": False,
    }
    return raw, ctype, meta


# ---------- Schema-Validated Import ----------

def _reject_hostile_strings(obj) -> None:
    if isinstance(obj, str):
        if _HOSTILE_IMPORT_RE.search(obj):
            raise CaptureError("imported bundle contains unsafe HTML, script, or active URI content")
    elif isinstance(obj, list):
        for v in obj:
            _reject_hostile_strings(v)
    elif isinstance(obj, dict):
        for k, v in obj.items():
            _reject_hostile_strings(k)
            _reject_hostile_strings(v)


def _validate_source_refs(graph: dict) -> None:
    for vname in VIEWS:
        for node in graph["views"][vname]["nodes"]:
            for ref in node["source_refs"]:
                if not isinstance(ref, dict) or not isinstance(ref.get("path"), str) or not ref["path"]:
                    raise CaptureError("invalid source_ref in imported graph")
                rel = ref["path"]
                if any((os.path.isabs(rel), ".." in Path(rel).parts, "\x00" in rel, "%2e" in rel.lower(), "\\" in rel)):
                    raise CaptureError(f"forbidden source_ref path: {rel!r}")
                try:
                    _check_sensitive_parts(Path(rel).parts)
                except SourceRefError as exc:
                    raise CaptureError(str(exc)) from None
                for lk in ("start_line", "end_line"):
                    if lk in ref and ref[lk] is not None and (type(ref[lk]) is not int or ref[lk] < 1):
                        raise CaptureError(f"invalid source_ref {lk}")
                sl, el = ref.get("start_line"), ref.get("end_line")
                if sl is not None and el is not None and el < sl:
                    raise CaptureError("source_ref end_line must be >= start_line")


def _validate_and_normalize_feedback(fb: dict) -> tuple[list[dict], list[dict]]:
    ver = fb.get("schema_version") if isinstance(fb, dict) else None
    if (type(ver), ver) != (int, 1):
        raise CaptureError("imported feedback must have schema_version 1")
    raw_fb = (json.dumps(fb, indent=2, allow_nan=False) + "\n").encode("utf-8")
    if len(raw_fb) > MAX_FEEDBACK_MUTATION_BYTES:
        raise CaptureTooLargeError(f"imported feedback exceeds {MAX_FEEDBACK_MUTATION_BYTES} bytes")
    threads_in = fb.get("threads")
    acks_in = fb.get("acknowledgments", [])
    if not isinstance(threads_in, list) or not isinstance(acks_in, list):
        raise CaptureError("imported feedback threads and acknowledgments must be lists")

    seen_tids: set[str] = set()
    seen_mids: set[str] = set()
    norm_threads: list[dict] = []
    for th in threads_in:
        if not isinstance(th, dict):
            raise CaptureError("invalid thread entry")
        tid = th.get("id")
        if not isinstance(tid, str) or not tid or tid in seen_tids:
            raise CaptureError(f"duplicate or invalid thread id: {tid!r}")
        seen_tids.add(tid)
        if th.get("view") not in VIEWS or th.get("anchor_kind") not in ANCHOR_KINDS or not isinstance(th.get("anchor_id"), str):
            raise CaptureError(f"invalid thread anchor on {tid}")
        if th.get("state") not in THREAD_STATES:
            raise CaptureError(f"invalid thread state on {tid}: {th.get('state')!r}")
        msgs_in = th.get("messages")
        if not isinstance(msgs_in, list) or not msgs_in:
            raise CaptureError(f"thread {tid} must contain at least one message")
        norm_msgs: list[dict] = []
        for m in msgs_in:
            if not isinstance(m, dict):
                raise CaptureError(f"invalid message in thread {tid}")
            mid = m.get("id")
            if not isinstance(mid, str) or not mid or mid in seen_mids:
                raise CaptureError(f"duplicate or invalid message id: {mid!r}")
            seen_mids.add(mid)
            if m.get("author_role") not in AUTHOR_ROLES:
                raise CaptureError(f"invalid author_role on message {mid}")
            body = m.get("body")
            if not isinstance(body, str) or not body.strip() or len(body.encode("utf-8")) > MAX_MESSAGE_BYTES:
                raise CaptureError(f"invalid message body on {mid}")
            obs_rev = m.get("observed_graph_revision", 0)
            if type(obs_rev) is not int or obs_rev < 0:
                raise CaptureError(f"invalid observed_graph_revision on {mid}")
            dstat = str(m.get("delivery_status") or "imported")
            if dstat not in ALLOWED_IMPORT_DELIVERY:
                raise CaptureError(f"invalid delivery_status on {mid}: {dstat!r}")
            if dstat in ACTIVE_DELIVERY_STATUSES:
                dstat = "imported"
            norm_m = {
                "id": mid,
                "client_request_id": str(m.get("client_request_id") or f"imp:{mid}"),
                "author_role": m["author_role"],
                "author_label": str(m.get("author_label") or m["author_role"]),
                "body": body,
                "created_at": str(m.get("created_at") or _utc_now()),
                "observed_graph_revision": obs_rev,
                "delivery_status": dstat,
            }
            for opt in ("turn_id", "reply_to"):
                if isinstance(m.get(opt), str):
                    norm_m[opt] = m[opt]
            norm_msgs.append(norm_m)
        norm_threads.append({
            "id": tid, "view": th["view"], "anchor_kind": th["anchor_kind"],
            "anchor_id": th["anchor_id"], "orphaned": bool(th.get("orphaned", False)),
            "state": th["state"],
            "created_context": th["created_context"] if isinstance(th.get("created_context"), dict) else {},
            "messages": norm_msgs,
        })

    norm_acks: list[dict] = []
    for ack in acks_in:
        if not isinstance(ack, dict):
            raise CaptureError("invalid acknowledgment entry")
        frev = ack.get("feedback_revision")
        if (not isinstance(ack.get("id"), str) or not ack["id"]
                or not isinstance(ack.get("agent_label"), str)
                or type(frev) is not int or frev < 0
                or not isinstance(ack.get("feedback_hash"), str)
                or not isinstance(ack.get("message_ids"), list)
                or not all(isinstance(x, str) for x in ack["message_ids"])):
            raise CaptureError("invalid acknowledgment fields")
        norm_acks.append({
            "id": ack["id"], "agent_label": ack["agent_label"],
            "feedback_revision": frev, "feedback_hash": ack["feedback_hash"],
            "message_ids": list(ack["message_ids"]),
            "acknowledged_at": str(ack.get("acknowledged_at") or _utc_now()),
        })
    return norm_threads, norm_acks


def import_review(
    repo: Path, raw_bytes: bytes, *,
    expected_context: dict, base_graph_revision: int, base_graph_hash: str,
    base_feedback_revision: int, base_feedback_hash: str,
    stage: str | None = None, slice_name: str | None = None,
) -> dict:
    if len(raw_bytes) > MAX_IMPORT_BYTES:
        raise CaptureTooLargeError(f"import bundle exceeds {MAX_IMPORT_BYTES} bytes")
    bundle = parse_strict_json(raw_bytes)
    keys = set(bundle.keys())
    if not (keys <= IMPORT_ROOT_KEYS) or not (IMPORT_REQ_KEYS <= keys):
        raise CaptureError("import bundle keys do not match export schema v1")
    if (type(bundle["export_schema_version"]), bundle["export_schema_version"]) != (int, EXPORT_SCHEMA_VERSION):
        raise CaptureError("unsupported export_schema_version (expected 1)")
    if not isinstance(bundle["provenance"], dict):
        raise CaptureError("import bundle provenance must be an object")

    graph_in = bundle["graph"]
    validate_graph(graph_in)
    if len((json.dumps(graph_in, allow_nan=False) + "\n").encode("utf-8")) > MAX_GRAPH_BYTES:
        raise CaptureTooLargeError(f"imported graph exceeds {MAX_GRAPH_BYTES} bytes")
    _validate_source_refs(graph_in)
    threads, acks = _validate_and_normalize_feedback(bundle["feedback"])
    _reject_hostile_strings(graph_in)
    _reject_hostile_strings(threads)
    _reject_hostile_strings(acks)

    root = Path(os.path.realpath(repo))
    st, sl = _resolve_slice(root, stage, slice_name)
    return CanvasStore(root).import_review_docs(
        st, sl, graph=graph_in, threads=threads, acknowledgments=acks,
        expected_context=expected_context,
        base_graph_revision=base_graph_revision, base_graph_hash=base_graph_hash,
        base_feedback_revision=base_feedback_revision, base_feedback_hash=base_feedback_hash,
    )
