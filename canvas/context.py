"""Read-only BDD context, evidence freshness, and safe source-ref reader for C1 canvas (t112).

Delegates law parsing to `tests/lib/laws.py`, critique parsing to `tests/lib/critique.py` + `tests/lib/provenance.py`,
and worktree fingerprinting to `tests/lib/cascade.sh` (`cascade_worktree_sha`). Never executes collectors or writes
any BDD file.
"""
from __future__ import annotations

import hashlib
import importlib.util
import os
import subprocess
import sys
import threading
from pathlib import Path

from .bridge import git, hop_state
from .store import CanvasStore, CorruptDocumentError, repo_id

_MOD_LOCK = threading.Lock()

MAX_SOURCE_LINES = 200
MAX_SOURCE_BYTES = 32768
PACK_ROOT = Path(__file__).resolve().parent.parent
FORBIDDEN_DIRS = {".git", ".ssh"}
FORBIDDEN_SUFFIXES = (".pem", ".key")
FORBIDDEN_TOKENS = ("id_rsa", "id_ed25519", "secret", "credentials")


class SourceRefError(Exception):
    status_code = 403


def _lib_file(repo: Path, name: str) -> Path:
    local = repo / "tests" / "lib" / name
    return local if local.is_file() else PACK_ROOT / "tests" / "lib" / name


def _load_module(path: Path, name: str):
    with _MOD_LOCK:
        spec = importlib.util.spec_from_file_location(name, str(path))
        mod = importlib.util.module_from_spec(spec)
        lib_dir = str(path.parent)
        added = lib_dir not in sys.path
        if added:
            sys.path.insert(0, lib_dir)
        try:
            spec.loader.exec_module(mod)
        finally:
            if added and lib_dir in sys.path:
                sys.path.remove(lib_dir)
        return mod


def worktree_fingerprint(repo: Path) -> str:
    cascade_sh = repo / "tests" / "lib" / "cascade.sh"
    if cascade_sh.is_file():
        res = subprocess.run(
            ["bash", "-c", '. "$1/tests/lib/cascade.sh" && cascade_worktree_sha "$1"', "_", str(repo)],
            capture_output=True, text=True, timeout=20,
        )
        if res.returncode == 0 and res.stdout.strip():
            return res.stdout.strip()
    head = git(repo, "rev-parse", "HEAD")
    return f"git:{head}" if head else "unknown"


def read_laws(repo: Path) -> list[dict]:
    env_file = repo / "docs" / "cascade" / "envelope.md"
    if not env_file.is_file():
        return []
    laws_py = _lib_file(repo, "laws.py")
    res = subprocess.run(
        [sys.executable, "-B", str(laws_py), str(env_file), "--declared", "--shards", str(repo / "docs/cascade/laws")],
        capture_output=True, text=True, timeout=15,
    )
    if res.returncode != 0:
        return []
    out = []
    for line in res.stdout.splitlines():
        if not line.strip():
            continue
        parts = line.split("|")
        out.append({
            "id": parts[0],
            "law": parts[1] if len(parts) > 1 else "",
            "check": parts[2] if len(parts) > 2 else "",
            "break": parts[3] if len(parts) > 3 else "",
        })
    return out


def read_critique(repo: Path, stage: str, slice_name: str) -> list[dict]:
    if not stage or not slice_name:
        return []
    cfile = repo / "docs" / "cascade" / f"{stage}-{slice_name}-critique.md"
    if not cfile.is_file():
        return []
    text = cfile.read_text(encoding="utf-8", errors="replace")
    crit_mod = _load_module(_lib_file(repo, "critique.py"), "_bdd_critique")
    prov_mod = _load_module(_lib_file(repo, "provenance.py"), "_bdd_provenance")
    rows, _ = crit_mod.findings(text)
    dispos: dict[str, str] = {}
    for line in (prov_mod.section(text, "Dispositions") or "").splitlines():
        if crit_mod.FINDING.match(line):
            cols = crit_mod.cells(line)
            if len(cols) >= 2:
                dispos[cols[0]] = cols[1]
    return [
        {"id": cid, "severity": cols[1], "finding": cols[2], "evidence": cols[3], "disposition": dispos.get(cid, "")}
        for cid, cols in rows.items()
    ]


def read_evidence(repo: Path, hop: str | None = None, stage: str | None = None, fingerprint: str | None = None) -> dict:
    hs = hop_state(repo)
    cur_hop = hop if hop is not None else hs["hop"]
    cur_stage = stage if stage is not None else hs["stage"]
    fp = fingerprint if fingerprint is not None else worktree_fingerprint(repo)
    receipt_path = repo / ".cascade" / "loop-receipt"
    if not receipt_path.is_file():
        return {"freshness": "unknown", "receipt": None, "source_tree_fingerprint": fp}
    line = receipt_path.read_text(encoding="utf-8", errors="replace").strip()
    parts = line.split()
    if len(parts) < 3:
        return {"freshness": "unknown", "receipt": None, "source_tree_fingerprint": fp}
    r_hop, r_stage, r_fp = parts[0], parts[1], parts[2]
    fresh = r_hop.upper() == cur_hop.upper() and r_stage == cur_stage and r_fp == fp
    return {
        "freshness": "current" if fresh else "stale",
        "receipt": {"hop": r_hop, "stage": r_stage, "fingerprint": r_fp},
        "source_tree_fingerprint": fp,
    }


def _check_sensitive_parts(parts: tuple[str, ...]) -> None:
    lower = tuple(p.lower() for p in parts)
    if any(p in FORBIDDEN_DIRS for p in lower) or lower[:2] == (".cascade", "canvas"):
        raise SourceRefError("forbidden sensitive directory")
    base = lower[-1] if lower else ""
    if base == ".env" or base.startswith(".env.") or base.endswith(FORBIDDEN_SUFFIXES):
        raise SourceRefError(f"forbidden sensitive file: {base}")
    if any(tok in part for part in lower for tok in FORBIDDEN_TOKENS):
        raise SourceRefError(f"forbidden credential path: {'/'.join(parts)}")


def _parse_line_bound(val, default: int) -> int:
    if val is None:
        return default
    if isinstance(val, bool):
        raise SourceRefError(f"invalid line bound: {val!r}")
    try:
        return max(1, int(val))
    except (TypeError, ValueError):
        raise SourceRefError(f"invalid line bound: {val!r}") from None


def read_source_ref(repo: Path, ref: dict) -> dict:
    if not isinstance(ref, dict) or not isinstance(ref.get("path"), str) or not ref["path"]:
        raise SourceRefError("missing source ref path")
    raw_path = ref["path"]
    if "\x00" in raw_path or raw_path.startswith("/") or "\\" in raw_path or "%2e" in raw_path.lower():
        raise SourceRefError(f"forbidden path syntax: {raw_path!r}")
    rel = Path(raw_path)
    if ".." in rel.parts:
        raise SourceRefError(f"path traversal refused: {raw_path!r}")
    _check_sensitive_parts(rel.parts)
    root_real = os.path.realpath(repo)
    target = Path(root_real) / rel
    target_real = os.path.realpath(target)
    if not target_real.startswith(root_real + os.sep):
        raise SourceRefError(f"path outside repository: {raw_path!r}")
    _check_sensitive_parts(Path(os.path.relpath(target_real, root_real)).parts)
    if not os.path.exists(target_real):
        start = _parse_line_bound(ref.get("start_line"), 1)
        end = max(start, _parse_line_bound(ref.get("end_line"), start))
        return {
            "path": raw_path, "start_line": start, "end_line": end,
            "excerpt": "", "sha256": "", "freshness": "missing", "truncated": False,
        }
    if not os.path.isfile(target_real):
        raise SourceRefError(f"not a regular file: {raw_path!r}")
    raw = Path(target_real).read_bytes()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        text = "\x00"
    if "\x00" in text:
        raise SourceRefError(f"binary file refused: {raw_path!r}")
    digest = hashlib.sha256(raw).hexdigest()
    all_lines = text.splitlines()
    start = _parse_line_bound(ref.get("start_line"), 1)
    req_end = _parse_line_bound(ref.get("end_line"), len(all_lines) or 1)
    end = max(start, min(req_end, len(all_lines))) if all_lines else start
    selected = all_lines[start - 1 : end]
    truncated = False
    if len(selected) > MAX_SOURCE_LINES:
        selected = selected[:MAX_SOURCE_LINES]
        end = start + MAX_SOURCE_LINES - 1
        truncated = True
    excerpt = "\n".join(selected)
    encoded = excerpt.encode("utf-8")
    if len(encoded) > MAX_SOURCE_BYTES:
        excerpt = encoded[:MAX_SOURCE_BYTES].decode("utf-8", errors="ignore")
        truncated = True
    captured = ref.get("sha256")
    freshness = "unverified" if not captured else ("current" if captured == digest else "stale")
    return {
        "path": raw_path, "start_line": start, "end_line": end,
        "excerpt": excerpt, "sha256": digest, "freshness": freshness, "truncated": truncated,
    }


def live_expected_context(repo: Path, stage: str | None = None, slice_name: str | None = None) -> dict:
    hs = hop_state(repo)
    return {
        "repo_id": repo_id(repo),
        "branch": git(repo, "rev-parse", "--abbrev-ref", "HEAD"),
        "hop": hs["hop"],
        "stage": stage or hs["stage"],
        "slice": slice_name or hs["slice"],
    }


def read_context(
    repo: Path, stage: str | None = None, slice_name: str | None = None, *, capabilities: dict | None = None,
) -> dict:
    repo = Path(os.path.realpath(repo))
    hs = hop_state(repo)
    st = stage or hs["stage"]
    sl = slice_name or hs["slice"]
    fp = worktree_fingerprint(repo)
    store = CanvasStore(repo)
    graph_rev, graph_hash, fb_rev, fb_hash = 0, "", 0, ""
    disk_status = "clean"
    source_refs: list[dict] = []
    orphan_temps: list[str] = []
    if st and sl:
        orphan_temps = store.scan_orphan_temps(st, sl)
        try:
            g_doc = store.read_graph(st, sl)
        except CorruptDocumentError:
            g_doc = None
            disk_status = "corrupt"
        if g_doc is not None:
            graph_rev = int(g_doc["context"]["revision"])
            graph_hash = g_doc["document_hash"]
            for vname in ("before", "after"):
                for node in (g_doc.get("views", {}).get(vname, {}).get("nodes") or []):
                    for ref in node.get("source_refs") or []:
                        try:
                            source_refs.append(read_source_ref(repo, ref))
                        except SourceRefError:
                            pass
        try:
            fb_doc = store.read_feedback(st, sl)
            fb_rev = int(fb_doc["revision"])
            fb_hash = fb_doc["document_hash"]
        except CorruptDocumentError:
            disk_status = "corrupt"
    ev = read_evidence(repo, hop=hs["hop"], stage=st, fingerprint=fp)
    return {
        "schema_version": 1,
        "repo_id": repo_id(repo),
        "repo_name": repo.name,
        "branch": git(repo, "rev-parse", "--abbrev-ref", "HEAD"),
        "hop": hs["hop"],
        "stage": st,
        "slice": sl,
        "head_sha": git(repo, "rev-parse", "HEAD"),
        "source_tree_fingerprint": fp,
        "graph_revision": graph_rev,
        "graph_hash": graph_hash,
        "feedback_revision": fb_rev,
        "feedback_hash": fb_hash,
        "orphan_temp_files": orphan_temps,
        "disk_status": disk_status,
        "evidence_freshness": ev["freshness"],
        "capabilities": capabilities or {"mode": "disconnected", "connected": False, "auto_delivery": False},
        "laws": read_laws(repo),
        "critique": read_critique(repo, st, sl),
        "source_refs": source_refs,
    }
