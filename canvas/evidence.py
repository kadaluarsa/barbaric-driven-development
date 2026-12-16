"""Allowlisted BDD evidence collector, server-side freshness engine, and loop-history mirror (t114 / C2).

Runs only the allowlisted `tests/scorecard.sh` adapter via explicit CLI invocation (`shell=False`), persists receipts
inside ignored `.cascade/canvas/evidence/`, computes server-side `current`/`stale`/`unknown` freshness, and mirrors
machine-written `.cascade/loop-history` rows without ever scraping agent prose or executing commands on HTTP reads.
"""
from __future__ import annotations

import json
import math
import os
import re
import signal
import subprocess
import time
import uuid
from pathlib import Path

from . import owner as owner_mod
from .bridge import git, hop_state
from .context import SourceRefError, read_evidence, read_source_ref, worktree_fingerprint
from .store import CanvasStore, CorruptDocumentError, ForbiddenPathError, _reject_constant, repo_id

COLLECTOR_VERSION = "1"
ALLOWED_COLLECTORS = ("scorecard",)
DEFAULT_TIMEOUT_S = 60.0
MAX_OUTPUT_BYTES = 131072
MAX_MIRRORED_EVENTS = 50
SAFE_SLICE = re.compile(r"^(?!.*\.\.)[A-Za-z0-9][A-Za-z0-9._-]*\Z")

_SCORECARD_CODES = {1: "fail", 2: "incomplete"}
_SCORECARD_LINES = {"SCORECARD fail": "fail", "SCORECARD incomplete": "incomplete"}


class EvidenceError(Exception):
    """Raised when an evidence collection request fails validation."""


def evidence_dir(repo: Path) -> Path:
    return owner_mod.canvas_dir(repo) / "evidence"


def _validate_slice(slice_name: str | None) -> str | None:
    if slice_name is None:
        return None
    if not SAFE_SLICE.match(slice_name):
        raise EvidenceError(f"invalid slice name: {slice_name!r}")
    return slice_name


def _bounded_text(raw: bytes | None) -> tuple[str, bool]:
    data = raw or b""
    if len(data) <= MAX_OUTPUT_BYTES:
        return data.decode("utf-8", errors="replace"), False
    return data[:MAX_OUTPUT_BYTES].decode("utf-8", errors="ignore"), True


def _parse_scorecard_status(rc: int, full_stdout: str) -> str:
    lines = [ln.strip() for ln in full_stdout.splitlines() if ln.strip()]
    last = lines[-1] if lines else ""
    if (rc, last) == (0, "SCORECARD pass"):
        return "pass"
    return _SCORECARD_LINES.get(last) or _SCORECARD_CODES.get(rc, "error")


def _atomic_write_json(path: Path, obj: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.parent / f".{path.name}.{os.getpid()}.{uuid.uuid4().hex[:8]}.tmp"
    tmp.write_text(json.dumps(obj, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def _live_provenance(repo: Path) -> dict:
    hs = hop_state(repo)
    return {
        "repo_id": repo_id(repo),
        "branch": git(repo, "rev-parse", "--abbrev-ref", "HEAD"),
        "hop": hs["hop"],
        "stage": hs["stage"],
        "slice": hs["slice"],
        "head_sha": git(repo, "rev-parse", "HEAD"),
        "source_tree_fingerprint": worktree_fingerprint(repo),
    }


def evaluate_receipt_freshness(receipt: dict, live: dict) -> str:
    live_fp = live.get("source_tree_fingerprint")
    wb, wa = receipt.get("worktree_before"), receipt.get("worktree_after")
    if not all((
        (type(receipt.get("schema_version")), receipt.get("schema_version")) == (int, 1),
        receipt.get("collector_version") == COLLECTOR_VERSION,
        receipt.get("status") in ("pass", "fail", "incomplete"),
        type(receipt.get("exit_code")) is int,
        isinstance(wb, str) and wb not in ("", "unknown"),
        isinstance(wa, str) and wa not in ("", "unknown"),
        isinstance(live_fp, str) and live_fp not in ("", "unknown"),
    )):
        return "unknown"
    if (
        receipt.get("changed_during_collection")
        or receipt.get("worktree_before") != receipt.get("worktree_after")
        or receipt.get("worktree_after") != live_fp
        or any(receipt.get(k) != live.get(k) for k in ("repo_id", "branch", "hop", "stage", "slice", "head_sha"))
    ):
        return "stale"
    return "current"


def collect_evidence(
    repo: Path, collector: str, *, slice_name: str | None = None, timeout: float = DEFAULT_TIMEOUT_S,
) -> dict:
    root = Path(os.path.abspath(repo))
    if not root.is_dir():
        raise EvidenceError(f"repository directory does not exist: {root}")
    if collector not in ALLOWED_COLLECTORS:
        raise EvidenceError(f"unsupported collector {collector!r} (allowed: {', '.join(ALLOWED_COLLECTORS)})")
    sl = _validate_slice(slice_name)
    if not (math.isfinite(timeout) and timeout > 0):
        raise EvidenceError(f"timeout must be a finite positive number: {timeout!r}")

    live_before = _live_provenance(root)
    script = root / "tests" / "scorecard.sh"
    cmd = ["bash", str(script)] + ([sl] if sl else [])
    exit_code: int | None = None
    if not script.is_file():
        status, raw_out, raw_err = "error", b"", f"missing collector script: {script}".encode("utf-8")
    else:
        proc = subprocess.Popen(
            cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            cwd=str(root), shell=False, start_new_session=True,
        )
        try:
            raw_out, raw_err = proc.communicate(timeout=timeout)
            exit_code = proc.returncode
            status = _parse_scorecard_status(exit_code, raw_out.decode("utf-8", errors="replace"))
        except subprocess.TimeoutExpired:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except OSError:
                pass
            raw_out, raw_err = proc.communicate()
            status = "timeout"

    stdout_text, out_trunc = _bounded_text(raw_out)
    stderr_text, err_trunc = _bounded_text(raw_err)
    live_after = _live_provenance(root)
    now_ns = time.time_ns()
    receipt = {
        "schema_version": 1,
        "id": f"ev_{now_ns}_{uuid.uuid4().hex[:6]}",
        "kind": collector,
        "collector_version": COLLECTOR_VERSION,
        "command": cmd,
        "repo_id": live_before["repo_id"],
        "branch": live_before["branch"],
        "hop": live_before["hop"],
        "stage": live_before["stage"],
        "slice": sl or live_before["slice"],
        "head_sha": live_before["head_sha"],
        "worktree_before": live_before["source_tree_fingerprint"],
        "worktree_after": live_after["source_tree_fingerprint"],
        "changed_during_collection": live_before["source_tree_fingerprint"] != live_after["source_tree_fingerprint"],
        "exit_code": exit_code,
        "status": status,
        "stdout": stdout_text,
        "stderr": stderr_text,
        "truncated": out_trunc or err_trunc,
        "collected_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now_ns / 1e9)),
        "collected_at_ns": now_ns,
    }
    owner_mod.ensure_state_dir(root)  # t117: the receipt directory sits below a state directory git ignores
    _atomic_write_json(evidence_dir(root) / f"{receipt['id']}.json", receipt)
    return {**receipt, "freshness": evaluate_receipt_freshness(receipt, live_after)}


def read_mirrored_events(repo: Path, live: dict) -> list[dict]:
    hist = repo / ".cascade" / "loop-history"
    if not hist.is_file():
        return []
    live_fp = live.get("source_tree_fingerprint") or "unknown"
    rows: list[dict] = []
    for line in reversed(hist.read_text(encoding="utf-8", errors="replace").splitlines()):
        cols = line.split("\t")
        if len(cols) < 8:
            continue
        epoch, hop_base, st, sl, score, fp, fail_hash, first_fail = cols[:8]
        if fp in ("", "-") or live_fp == "unknown":
            fresh = "unknown"
        elif st == live.get("stage") and sl == live.get("slice") and fp == live_fp:
            fresh = "current"
        else:
            fresh = "stale"
        rows.append({
            "source": ".cascade/loop-history", "epoch": epoch, "hop_base": hop_base,
            "stage": st, "slice": sl, "score": score, "fingerprint": fp,
            "fail_hash": fail_hash, "first_fail": first_fail,
            "freshness": fresh, "is_gate_verdict": False,
        })
        if len(rows) >= MAX_MIRRORED_EVENTS:
            break
    return rows


def _stat_sig(path: Path) -> tuple[int, int, int, int] | None:
    try:
        st = os.stat(path)
    except OSError:
        return None
    return (st.st_ino, st.st_mtime_ns, st.st_ctime_ns, st.st_size)


def evidence_watch_token(repo: Path) -> tuple:
    ev_dir = evidence_dir(repo)
    files = tuple((p.name, _stat_sig(p)) for p in sorted(ev_dir.glob("ev_*.json")))
    return (
        _stat_sig(repo / ".cascade" / "loop-receipt"),
        _stat_sig(repo / ".cascade" / "loop-history"),
        files,
    )


def _safe_ns(val) -> int:
    return val if type(val) is int else 0


def _read_collections(repo: Path, live: dict) -> list[dict]:
    items: list[dict] = []
    for p in evidence_dir(repo).glob("ev_*.json"):
        try:
            rec = json.loads(p.read_text(encoding="utf-8"), parse_constant=_reject_constant)
            items.append({**rec, "freshness": evaluate_receipt_freshness(rec, live)})
        except (OSError, ValueError, TypeError, AttributeError):
            items.append({
                "id": p.stem, "kind": "scorecard", "status": "error", "exit_code": None,
                "freshness": "unknown", "stdout": "", "stderr": "corrupt receipt JSON", "collected_at_ns": 0,
            })
    items.sort(key=lambda r: (_safe_ns(r.get("collected_at_ns")), str(r.get("id") or "")), reverse=True)
    return items


def _read_source_snapshot(repo: Path, st: str, sl: str, fp: str) -> dict:
    graph_fp = ""
    refs: list[dict] = []
    if all((st, sl)):
        try:
            g_doc = CanvasStore(repo).read_graph(st, sl)
        except (CorruptDocumentError, ForbiddenPathError):
            g_doc = None
        if g_doc is not None:
            graph_fp = str(g_doc.get("source_tree_fingerprint") or "")
            views = g_doc.get("views")
            if isinstance(views, dict):
                for vname in ("before", "after"):
                    vdata = views.get(vname)
                    nodes = vdata.get("nodes") if isinstance(vdata, dict) else None
                    for node in (nodes if isinstance(nodes, list) else []):
                        srefs = node.get("source_refs") if isinstance(node, dict) else None
                        for ref in (srefs if isinstance(srefs, list) else []):
                            try:
                                refs.append(read_source_ref(repo, ref))
                            except SourceRefError:
                                pass
    return {
        "graph_fingerprint": graph_fp,
        "matches_current_tree": bool(graph_fp) and fp != "unknown" and graph_fp == fp,
        "refs": refs,
    }


def read_evidence_bundle(repo: Path, *, stage: str | None = None, slice_name: str | None = None) -> dict:
    root = Path(os.path.realpath(repo))
    live = _live_provenance(root)
    st = stage or live["stage"]
    sl = slice_name or live["slice"]
    fp = live["source_tree_fingerprint"]
    live_eval = {**live, "stage": st, "slice": sl}
    gate = read_evidence(root, hop=live["hop"], stage=st, fingerprint=fp)
    return {
        "freshness": gate["freshness"],
        "receipt": gate["receipt"],
        "source_tree_fingerprint": fp,
        "gate_evidence": {"freshness": gate["freshness"], "receipt": gate["receipt"]},
        "source_snapshot": _read_source_snapshot(root, st, sl, fp),
        "collections": _read_collections(root, live_eval),
        "mirrored_events": read_mirrored_events(root, live_eval),
    }
