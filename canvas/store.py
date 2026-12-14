"""Canonical atomic JSON store for C1 canvas graphs and feedback threads (t112).

Writes only inside `<repo>/docs/cascade/canvas/<stage>-<slice>/{graph,feedback}.json` under an exclusive
`.cascade/canvas/store.lock`. `document_hash` is always the live SHA-256 of on-disk bytes and is never stored
inside the JSON documents themselves.
"""
from __future__ import annotations

import fcntl
import hashlib
import json
import math
import os
import re
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

from . import owner as owner_mod
from .bridge import git, hop_state

MAX_NODES = 1000
MAX_EDGES = 4000
MAX_GRAPH_BYTES = 8 * 1024 * 1024
MAX_FEEDBACK_MUTATION_BYTES = 2 * 1024 * 1024
MAX_MESSAGE_BYTES = 65536
MAX_MUTATION_IDS = 1000
MAX_EDIT_SUMMARY = 500

SAFE_SEG = re.compile(r"^[A-Za-z0-9._-]+$")
GRAPH_KEYS = {"schema_version", "title", "spec_ref", "source_tree_fingerprint", "views"}
VIEW_KEYS = {"nodes", "edges", "groups"}
NODE_KEYS = {"id", "title", "kind", "x", "y", "description", "source_refs", "law_ids", "ac_ids"}
EDGE_KEYS = {"id", "from", "to", "label", "delivery"}
DELIVERIES = {"direct", "async", "unspecified"}
AUTHOR_ROLES = {"human", "agent"}
ANCHOR_KINDS = {"node", "edge"}
VIEWS = ("before", "after")


class StoreError(Exception):
    status_code = 400


class ForbiddenPathError(StoreError):
    status_code = 403


class ForbiddenActionError(StoreError):
    status_code = 403


class ValidationError(StoreError):
    status_code = 400


class PayloadTooLargeError(StoreError):
    status_code = 413


class ConflictError(StoreError):
    status_code = 409


class TooManyRequestsError(StoreError):
    status_code = 429


class CorruptDocumentError(StoreError):
    status_code = 500


def _reject_constant(token: str):
    raise ValueError(f"invalid JSON number constant: {token}")


def parse_strict_json(raw: bytes) -> dict:
    try:
        obj = json.loads(raw.decode("utf-8"), parse_constant=_reject_constant)
    except (UnicodeDecodeError, ValueError) as exc:
        raise ValidationError(f"invalid JSON: {exc}") from None
    if not isinstance(obj, dict):
        raise ValidationError("JSON body must be an object")
    return obj


def repo_id(repo: Path) -> str:
    return hashlib.sha256(os.path.realpath(repo).encode("utf-8")).hexdigest()


def _utc_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def _hash_payload(payload: dict) -> str:
    return hashlib.sha256(json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def _finite_number(val) -> bool:
    return isinstance(val, (int, float)) and not isinstance(val, bool) and math.isfinite(val)


def validate_graph(graph: dict) -> None:
    if not isinstance(graph, dict) or set(graph.keys()) != GRAPH_KEYS:
        raise ValidationError("graph keys must match schema v1 allowlist")
    if type(graph["schema_version"]) is not int or graph["schema_version"] != 1:
        raise ValidationError("unsupported schema_version (expected 1)")
    for k in ("title", "spec_ref", "source_tree_fingerprint"):
        if not isinstance(graph[k], str):
            raise ValidationError(f"graph.{k} must be a string")
    views = graph["views"]
    if not isinstance(views, dict) or set(views.keys()) != set(VIEWS):
        raise ValidationError("graph.views must contain exactly 'before' and 'after'")
    total_nodes, total_edges = 0, 0
    for vname in VIEWS:
        view = views[vname]
        if not isinstance(view, dict) or not (set(view.keys()) <= VIEW_KEYS):
            raise ValidationError(f"invalid keys in view {vname}")
        nodes, edges = view.get("nodes"), view.get("edges")
        if not isinstance(nodes, list) or not isinstance(edges, list):
            raise ValidationError(f"view {vname} nodes and edges must be lists")
        total_nodes += len(nodes)
        total_edges += len(edges)
        if total_nodes > MAX_NODES:
            raise PayloadTooLargeError(f"node count exceeds {MAX_NODES}")
        if total_edges > MAX_EDGES:
            raise PayloadTooLargeError(f"edge count exceeds {MAX_EDGES}")
        node_ids: set[str] = set()
        for n in nodes:
            if not isinstance(n, dict) or set(n.keys()) != NODE_KEYS:
                raise ValidationError(f"invalid node shape in {vname}")
            nid = n["id"]
            if not isinstance(nid, str) or not nid or nid in node_ids:
                raise ValidationError(f"duplicate or invalid node id in {vname}: {nid!r}")
            node_ids.add(nid)
            if not (_finite_number(n["x"]) and _finite_number(n["y"])):
                raise ValidationError(f"non-finite coordinates on node {nid}")
            if not all(isinstance(n[sk], str) for sk in ("title", "kind", "description")):
                raise ValidationError(f"node text fields must be strings on {nid}")
            if not all(isinstance(n[lk], list) for lk in ("source_refs", "law_ids", "ac_ids")):
                raise ValidationError(f"node list fields must be lists on {nid}")
        edge_ids: set[str] = set()
        for e in edges:
            if not isinstance(e, dict) or set(e.keys()) != EDGE_KEYS:
                raise ValidationError(f"invalid edge shape in {vname}")
            eid = e["id"]
            if not isinstance(eid, str) or not eid or eid in edge_ids:
                raise ValidationError(f"duplicate or invalid edge id in {vname}: {eid!r}")
            edge_ids.add(eid)
            if e["from"] not in node_ids or e["to"] not in node_ids:
                raise ValidationError(f"dangling edge {eid} in {vname}")
            if not isinstance(e["label"], str) or e["delivery"] not in DELIVERIES:
                raise ValidationError(f"invalid edge label or delivery on {eid}")


def _build_reconciliation(
    cur_doc: dict | None, graph: dict, new_rev: int, *,
    author_role: str, edit_summary: str, reconcile: bool,
) -> dict:
    prev = (
        cur_doc.get("reconciliation")
        if isinstance(cur_doc, dict) and isinstance(cur_doc.get("reconciliation"), dict)
        else {}
    )
    base = {
        "spec_ref": graph["spec_ref"],
        "bdd_acceptance": False,
        "reconciled_at": None,
        "reconciled_by": None,
        "reconciled_revision": None,
    }
    if author_role == "human":
        return {**base, "status": "human_proposed", "proposed_by": "human", "proposed_revision": new_rev, "summary": edit_summary}
    if prev.get("status") in ("human_proposed", "unresolved_disagreement"):
        if reconcile:
            return {
                **base, "status": "reconciled",
                "proposed_by": prev.get("proposed_by"), "proposed_revision": prev.get("proposed_revision"),
                "summary": edit_summary or str(prev.get("summary") or ""),
                "reconciled_at": _utc_now(), "reconciled_by": "agent", "reconciled_revision": new_rev,
            }
        return {
            **base, "status": "unresolved_disagreement",
            "proposed_by": prev.get("proposed_by"), "proposed_revision": prev.get("proposed_revision"),
            "summary": str(prev.get("summary") or ""),
        }
    return {**base, "status": "agent_published", "proposed_by": None, "proposed_revision": None, "summary": edit_summary}


class CanvasStore:
    def __init__(self, repo: Path):
        self.repo = Path(os.path.realpath(repo))
        self._canvas_root = os.path.join(str(self.repo), "docs", "cascade", "canvas")

    def _safe_segment(self, name: str, label: str) -> str:
        if not isinstance(name, str) or not name or not SAFE_SEG.match(name) or ".." in name or "%2e" in name.lower():
            raise ForbiddenPathError(f"invalid {label}: {name!r}")
        return name

    def slice_dir(self, stage: str, slice_name: str) -> Path:
        st = self._safe_segment(stage, "stage")
        sl = self._safe_segment(slice_name, "slice")
        target = Path(self._canvas_root) / f"{st}-{sl}"
        if not os.path.realpath(target).startswith(os.path.realpath(self._canvas_root) + os.sep):
            raise ForbiddenPathError(f"canvas path escapes allowlist: {target}")
        return target

    @contextmanager
    def lock(self):
        lock_path = owner_mod.ensure_state_dir(self.repo) / "store.lock"
        fh = open(lock_path, "a", encoding="utf-8")
        try:
            fcntl.flock(fh, fcntl.LOCK_EX)
            yield
        finally:
            fcntl.flock(fh, fcntl.LOCK_UN)
            fh.close()

    def _live_context(self, stage: str, slice_name: str, revision: int) -> dict:
        hs = hop_state(self.repo)
        return {
            "repo_id": repo_id(self.repo),
            "branch": git(self.repo, "rev-parse", "--abbrev-ref", "HEAD"),
            "stage": stage, "slice": slice_name, "hop": hs["hop"],
            "head_sha": git(self.repo, "rev-parse", "HEAD"), "revision": revision,
        }

    def _check_expected_context(self, expected: dict, stage: str, slice_name: str) -> None:
        if not isinstance(expected, dict):
            raise ConflictError("expected_context is required")
        live = self._live_context(stage, slice_name, 0)
        for key in ("repo_id", "branch", "hop", "stage", "slice"):
            if expected.get(key) != live[key]:
                raise ConflictError(f"context mismatch on {key}")

    def _read_raw(self, path: Path) -> tuple[dict | None, str]:
        if not path.exists():
            return None, ""
        raw = path.read_bytes()
        digest = hashlib.sha256(raw).hexdigest()
        try:
            doc = json.loads(raw.decode("utf-8"), parse_constant=_reject_constant)
        except (UnicodeDecodeError, ValueError) as exc:
            raise CorruptDocumentError(f"corrupt JSON in {path.name}: {exc}") from None
        if not isinstance(doc, dict):
            raise CorruptDocumentError(f"corrupt JSON root in {path.name}")
        return doc, digest

    def _atomic_write(self, path: Path, doc: dict, *, max_bytes: int | None = None) -> str:
        path.parent.mkdir(parents=True, exist_ok=True)
        raw = (json.dumps(doc, indent=2, allow_nan=False) + "\n").encode("utf-8")
        if max_bytes is not None and len(raw) > max_bytes:
            raise PayloadTooLargeError(f"{path.name} exceeds {max_bytes} bytes")
        tmp = path.parent / f".{path.name}.tmp.{os.getpid()}.{uuid.uuid4().hex[:8]}"
        try:
            with open(tmp, "wb") as fh:
                fh.write(raw)
                fh.flush()
                os.fsync(fh.fileno())
            os.replace(tmp, path)
        except BaseException:
            try:
                tmp.unlink()
            except OSError:
                pass
            raise
        return hashlib.sha256(raw).hexdigest()

    def _mutate_doc(
        self, path: Path, stage: str, slice_name: str, *,
        expected_context: dict, client_request_id: str, payload_hash: str,
        base_revision: int, base_document_hash: str, require_existing: bool, mutator,
        max_bytes: int | None = None,
    ) -> dict:
        self._check_expected_context(expected_context, stage, slice_name)
        if not client_request_id or not isinstance(client_request_id, str):
            raise ValidationError("client_request_id is required")
        with self.lock():
            try:
                cur_doc, cur_hash = self._read_raw(path)
            except CorruptDocumentError as exc:
                raise ConflictError(str(exc)) from None
            for entry in (cur_doc or {}).get("mutation_ids") or []:
                if entry.get("id") == client_request_id:
                    if entry.get("payload_hash") != payload_hash:
                        raise ConflictError(f"client_request_id {client_request_id} reused with different payload")
                    return {**entry["result"], "document_hash": cur_hash, "duplicate": True}
            cur_rev = int(cur_doc["context"]["revision"]) if cur_doc else 0
            if (require_existing and cur_doc is None) or base_revision != cur_rev or base_document_hash != cur_hash:
                raise ConflictError(f"stale base revision {base_revision} vs {cur_rev}")
            new_rev = cur_rev + 1
            new_doc, stored_res, after_write = mutator(cur_doc, cur_rev, cur_hash, new_rev)
            mutations = list((cur_doc or {}).get("mutation_ids") or [])
            mutations.append({"id": client_request_id, "payload_hash": payload_hash, "result": stored_res})
            new_doc["mutation_ids"] = mutations[-MAX_MUTATION_IDS:]
            new_doc["context"] = self._live_context(stage, slice_name, new_rev)
            new_hash = self._atomic_write(path, new_doc, max_bytes=max_bytes)
            if after_write:
                after_write()
            return {**stored_res, "document_hash": new_hash, "duplicate": False}

    # ---- reads ----
    def read_graph(self, stage: str, slice_name: str) -> dict | None:
        doc, digest = self._read_raw(self.slice_dir(stage, slice_name) / "graph.json")
        return None if doc is None else {**doc, "document_hash": digest}

    def read_feedback(self, stage: str, slice_name: str) -> dict:
        doc, digest = self._read_raw(self.slice_dir(stage, slice_name) / "feedback.json")
        if doc is None:
            return {
                "schema_version": 1, "context": self._live_context(stage, slice_name, 0),
                "revision": 0, "document_hash": "", "threads": [], "acknowledgments": [],
            }
        return {**doc, "revision": int(doc.get("context", {}).get("revision", 0)), "document_hash": digest}

    def scan_orphan_temps(self, stage: str, slice_name: str) -> list[str]:
        sdir = self.slice_dir(stage, slice_name)
        if not sdir.is_dir():
            return []
        return sorted(p.name for p in sdir.iterdir() if p.is_file() and p.name.startswith(".") and ".tmp." in p.name)

    # ---- graph writes ----
    def _sync_orphans_locked(self, sdir: Path, stage: str, slice_name: str, graph: dict) -> bool:
        fb_path = sdir / "feedback.json"
        try:
            fb_doc, _ = self._read_raw(fb_path)
        except CorruptDocumentError:
            return
        if fb_doc is None:
            return
        anchors = {
            vname: ({n["id"] for n in graph["views"][vname]["nodes"]},
                    {e["id"] for e in graph["views"][vname]["edges"]})
            for vname in VIEWS
        }
        changed = False
        for th in fb_doc.get("threads") or []:
            nodes_v, edges_v = anchors.get(th.get("view", ""), (set(), set()))
            orph = th.get("anchor_id") not in (nodes_v if th.get("anchor_kind") == "node" else edges_v)
            if th.get("orphaned") != orph:
                th["orphaned"] = orph
                changed = True
        if changed:
            new_rev = int(fb_doc.get("context", {}).get("revision", 0)) + 1
            fb_doc["context"] = self._live_context(stage, slice_name, new_rev)
            self._atomic_write(fb_path, fb_doc)
        return changed

    def write_graph(
        self, stage: str, slice_name: str, graph: dict, *,
        base_revision: int, base_document_hash: str, expected_context: dict, client_request_id: str,
        author_role: str = "agent", edit_summary: str = "", reconcile: bool = False,
    ) -> dict:
        validate_graph(graph)
        if not isinstance(author_role, str) or author_role not in AUTHOR_ROLES:   # a list is a 400, not a TypeError
            raise ValidationError(f"invalid author_role: {author_role!r}")
        if not isinstance(edit_summary, str) or len(edit_summary) > MAX_EDIT_SUMMARY:
            raise ValidationError(f"edit_summary must be a string up to {MAX_EDIT_SUMMARY} chars")
        if not isinstance(reconcile, bool):
            raise ValidationError("reconcile must be a boolean")
        if author_role == "human" and reconcile:
            raise ForbiddenActionError("only agent may reconcile human graph proposals")
        sdir = self.slice_dir(stage, slice_name)
        payload_hash = _hash_payload({
            "op": "graph", "graph": graph, "author_role": author_role,
            "edit_summary": edit_summary, "reconcile": reconcile,
        })
        orphans_changed = [False]

        def mutator(cur_doc, _cur_rev, _cur_hash, new_rev):
            rec = _build_reconciliation(
                cur_doc, graph, new_rev, author_role=author_role, edit_summary=edit_summary, reconcile=reconcile,
            )
            doc = {**graph, "reconciliation": rec}
            stored = {"revision": new_rev, "reconciliation": rec, "bdd_acceptance": False}

            def after():
                orphans_changed[0] = bool(self._sync_orphans_locked(sdir, stage, slice_name, graph))

            return doc, stored, after

        res = self._mutate_doc(
            sdir / "graph.json", stage, slice_name,
            expected_context=expected_context, client_request_id=client_request_id, payload_hash=payload_hash,
            base_revision=base_revision, base_document_hash=base_document_hash,
            require_existing=False, mutator=mutator, max_bytes=MAX_GRAPH_BYTES,
        )
        return {**res, "orphans_changed": orphans_changed[0]}

    def write_spec_graph(self, stage, slice_name, graph, *, spec_sha256, expected_context, client_request_id):
        """Write a graph that `specgraph.convert` made (and validated) as `spec_derived` (t120, spec R2)."""
        sdir = self.slice_dir(stage, slice_name)
        cur = self.read_graph(stage, slice_name)
        base_rev = int(cur["context"]["revision"]) if cur else 0
        base_hash = cur["document_hash"] if cur else ""

        class _Skip(Exception):
            pass

        def mutator(cur_doc, cur_rev, _cur_hash, new_rev):
            rec_cur = (cur_doc or {}).get("reconciliation") or {}
            if cur_doc is not None and rec_cur.get("status") != "spec_derived":
                raise _Skip({"result": "kept", "status": rec_cur.get("status"), "revision": cur_rev})
            if cur_doc is not None and rec_cur.get("spec_sha256") == spec_sha256:
                raise _Skip({"result": "unchanged", "revision": cur_rev})
            rec = {"spec_ref": graph["spec_ref"], "bdd_acceptance": False, "reconciled_at": None, "reconciled_by": None,
                   "reconciled_revision": None, "status": "spec_derived", "proposed_by": None, "proposed_revision": None,
                   "summary": f"derived from {graph['spec_ref']} ## Before vs after", "spec_sha256": spec_sha256}
            def after():
                self._sync_orphans_locked(sdir, stage, slice_name, graph)
            return {**graph, "reconciliation": rec}, {"result": "published", "revision": new_rev, "reconciliation": rec, "bdd_acceptance": False}, after

        try:
            return self._mutate_doc(sdir / "graph.json", stage, slice_name, expected_context=expected_context,
                                    client_request_id=client_request_id, payload_hash=spec_sha256,
                                    base_revision=base_rev, base_document_hash=base_hash, require_existing=False,
                                    mutator=mutator, max_bytes=MAX_GRAPH_BYTES)
        except _Skip as sk:
            return sk.args[0]

    # ---- feedback writes ----
    def _anchor_exists(self, g_doc: dict | None, view: str, anchor_kind: str, anchor_id: str) -> bool:
        if g_doc is None or view not in VIEWS or anchor_kind not in ANCHOR_KINDS:
            return False
        v = (g_doc.get("views") or {}).get(view) or {}
        items = v.get("nodes" if anchor_kind == "node" else "edges") or []
        return any(item.get("id") == anchor_id for item in items)

    def add_comment(
        self, stage: str, slice_name: str, *,
        view: str, anchor_kind: str, anchor_id: str, author_role: str, author_label: str,
        body: str, observed_graph_revision: int, base_revision: int, base_document_hash: str,
        expected_context: dict, client_request_id: str, thread_id: str | None = None,
        delivery_status: str = "saved_disconnected", message_id: str | None = None,
        precheck=None,
    ) -> dict:
        if not isinstance(body, str) or not body.strip():
            raise ValidationError("message body is required")
        if len(body.encode("utf-8")) > MAX_MESSAGE_BYTES:
            raise PayloadTooLargeError(f"message body exceeds {MAX_MESSAGE_BYTES} bytes")
        if author_role not in AUTHOR_ROLES:
            raise ValidationError(f"invalid author_role: {author_role!r}")
        sdir = self.slice_dir(stage, slice_name)
        payload_hash = _hash_payload({
            "op": "comment", "thread_id": thread_id, "view": view, "anchor_kind": anchor_kind,
            "anchor_id": anchor_id, "author_role": author_role, "body": body,
        })

        def mutator(cur_doc, _cur_rev, _cur_hash, new_rev):
            if precheck is not None:
                precheck()
            doc = cur_doc if cur_doc is not None else {
                "schema_version": 1, "threads": [], "acknowledgments": [], "mutation_ids": [],
            }
            threads = doc.setdefault("threads", [])
            if thread_id:
                thread = next((t for t in threads if t["id"] == thread_id), None)
                if thread is None:
                    raise ConflictError(f"unknown thread_id: {thread_id}")
            else:
                g_doc, _ = self._read_raw(sdir / "graph.json")
                if not self._anchor_exists(g_doc, view, anchor_kind, anchor_id):
                    raise ConflictError(f"stale anchor: {view}/{anchor_kind}/{anchor_id}")
                thread = {
                    "id": f"th_{uuid.uuid4().hex[:12]}", "view": view, "anchor_kind": anchor_kind,
                    "anchor_id": anchor_id, "orphaned": False, "state": "open",
                    "created_context": self._live_context(stage, slice_name, new_rev), "messages": [],
                }
                threads.append(thread)
            mid = message_id or f"m_{uuid.uuid4().hex[:16]}"
            thread["messages"].append({
                "id": mid, "client_request_id": client_request_id, "author_role": author_role,
                "author_label": str(author_label or author_role), "body": body, "created_at": _utc_now(),
                "observed_graph_revision": int(observed_graph_revision), "delivery_status": delivery_status,
            })
            thread["state"] = "answered" if author_role == "agent" else "open"
            res = {
                "thread_id": thread["id"], "message_id": mid, "revision": new_rev,
                "delivery_status": delivery_status, "state": thread["state"], "bdd_acceptance": False,
            }
            return doc, res, None

        return self._mutate_doc(
            sdir / "feedback.json", stage, slice_name,
            expected_context=expected_context, client_request_id=client_request_id, payload_hash=payload_hash,
            base_revision=base_revision, base_document_hash=base_document_hash,
            require_existing=False, mutator=mutator,
        )

    def set_thread_state(
        self, stage: str, slice_name: str, *,
        action: str, thread_id: str, author_role: str, author_label: str,
        base_revision: int, base_document_hash: str, expected_context: dict, client_request_id: str,
    ) -> dict:
        if action == "resolve" and author_role != "human":
            raise ForbiddenActionError("only human may resolve threads")
        target_state = "resolved" if action == "resolve" else "open"
        payload_hash = _hash_payload({"op": action, "thread_id": thread_id, "author_role": author_role})

        def mutator(cur_doc, _cur_rev, _cur_hash, new_rev):
            thread = next((t for t in cur_doc.get("threads") or [] if t["id"] == thread_id), None)
            if thread is None:
                raise ConflictError(f"unknown thread_id: {thread_id}")
            thread["state"] = target_state
            return cur_doc, {"thread_id": thread_id, "state": target_state, "revision": new_rev, "bdd_acceptance": False}, None

        return self._mutate_doc(
            self.slice_dir(stage, slice_name) / "feedback.json", stage, slice_name,
            expected_context=expected_context, client_request_id=client_request_id, payload_hash=payload_hash,
            base_revision=base_revision, base_document_hash=base_document_hash,
            require_existing=True, mutator=mutator,
        )

    def add_acknowledgment(
        self, stage: str, slice_name: str, *,
        agent_label: str, feedback_revision: int, feedback_hash: str, message_ids: list[str],
        base_revision: int, base_document_hash: str, expected_context: dict, client_request_id: str,
    ) -> dict:
        if type(feedback_revision) is not int or feedback_revision < 0:
            raise ValidationError("feedback_revision must be a non-negative integer")
        if not isinstance(message_ids, list) or not message_ids:
            raise ValidationError("message_ids must be a non-empty list")
        payload_hash = _hash_payload({
            "op": "ack", "agent_label": agent_label, "feedback_revision": feedback_revision,
            "feedback_hash": feedback_hash, "message_ids": message_ids,
        })

        def mutator(cur_doc, cur_rev, cur_hash, new_rev):
            if feedback_revision > cur_rev or feedback_hash != cur_hash:
                raise ConflictError("acknowledgment references future or mismatched feedback revision")
            known_ids = {m["id"] for t in cur_doc.get("threads") or [] for m in t.get("messages") or []}
            if any(mid not in known_ids for mid in message_ids):
                raise ConflictError("acknowledgment references unknown message_id")
            cur_doc.setdefault("acknowledgments", []).append({
                "id": f"ack_{uuid.uuid4().hex[:12]}", "agent_label": str(agent_label or "agent"),
                "feedback_revision": int(feedback_revision), "feedback_hash": feedback_hash,
                "message_ids": list(message_ids), "acknowledged_at": _utc_now(),
            })
            return cur_doc, {"acknowledged": True, "revision": new_rev}, None

        return self._mutate_doc(
            self.slice_dir(stage, slice_name) / "feedback.json", stage, slice_name,
            expected_context=expected_context, client_request_id=client_request_id, payload_hash=payload_hash,
            base_revision=base_revision, base_document_hash=base_document_hash,
            require_existing=True, mutator=mutator,
        )

    # ---- bridge completion persistence ----
    def record_agent_reply(
        self, stage: str, slice_name: str, *, message_id: str, turn_id: str, body: str, author_label: str = "agent",
    ) -> dict | None:
        fb_path = self.slice_dir(stage, slice_name) / "feedback.json"
        with self.lock():
            cur_doc, _ = self._read_raw(fb_path)
            if cur_doc is None:
                return None
            target_th, human_msg = next(
                ((th, m) for th in cur_doc.get("threads") or [] for m in th.get("messages") or []
                 if m.get("id") == message_id),
                (None, None),
            )
            dedup_id = f"reply:{message_id}:{turn_id}"
            if target_th is None or any(m.get("client_request_id") == dedup_id or m.get("reply_to") == message_id
                                        for m in target_th["messages"]):
                return None
            human_msg["delivery_status"] = "answered"
            target_th["messages"].append({
                "id": f"m_{uuid.uuid4().hex[:16]}", "client_request_id": dedup_id,
                "author_role": "agent", "author_label": author_label, "body": body,
                "created_at": _utc_now(), "observed_graph_revision": int(human_msg.get("observed_graph_revision", 0)),
                "delivery_status": "answered", "turn_id": turn_id, "reply_to": message_id,
            })
            target_th["state"] = "answered"
            new_rev = int(cur_doc["context"]["revision"]) + 1
            cur_doc["context"] = self._live_context(stage, slice_name, new_rev)
            new_hash = self._atomic_write(fb_path, cur_doc)
            return {"thread_id": target_th["id"], "revision": new_rev, "document_hash": new_hash}

    def update_message_status(self, stage: str, slice_name: str, message_id: str, status: str) -> bool:
        fb_path = self.slice_dir(stage, slice_name) / "feedback.json"
        with self.lock():
            cur_doc, _ = self._read_raw(fb_path)
            if cur_doc is None:
                return False
            msg = next((m for th in cur_doc.get("threads") or [] for m in th.get("messages") or []
                        if m.get("id") == message_id), None)
            if msg is None:
                return False
            msg["delivery_status"] = status
            new_rev = int(cur_doc["context"]["revision"]) + 1
            cur_doc["context"] = self._live_context(stage, slice_name, new_rev)
            self._atomic_write(fb_path, cur_doc)
            return True

    def import_review_docs(
        self, stage: str, slice_name: str, *, graph: dict, threads: list[dict], acknowledgments: list[dict],
        expected_context: dict, base_graph_revision: int, base_graph_hash: str,
        base_feedback_revision: int, base_feedback_hash: str,
    ) -> dict:
        self._check_expected_context(expected_context, stage, slice_name)
        sdir = self.slice_dir(stage, slice_name)
        g_path, fb_path = sdir / "graph.json", sdir / "feedback.json"
        with self.lock():
            cur_g, cur_g_hash = self._read_raw(g_path)
            cur_fb, cur_fb_hash = self._read_raw(fb_path)
            cur_g_rev = int(cur_g["context"]["revision"]) if cur_g else 0
            cur_fb_rev = int(cur_fb["context"]["revision"]) if cur_fb else 0
            if (base_graph_revision, base_graph_hash, base_feedback_revision, base_feedback_hash) != (
                cur_g_rev, cur_g_hash, cur_fb_rev, cur_fb_hash
            ):
                raise ConflictError("stale graph or feedback base revision/hash")

            new_g_rev = cur_g_rev + 1
            rec = _build_reconciliation(
                cur_g, graph, new_g_rev, author_role="human", edit_summary="imported review bundle", reconcile=False,
            )
            g_doc = {
                **graph, "reconciliation": rec,
                "mutation_ids": list((cur_g or {}).get("mutation_ids") or [])[-MAX_MUTATION_IDS:],
                "context": self._live_context(stage, slice_name, new_g_rev),
            }
            anchors = {
                vname: ({n["id"] for n in graph["views"][vname]["nodes"]},
                        {e["id"] for e in graph["views"][vname]["edges"]})
                for vname in VIEWS
            }
            synced_threads = []
            for th in threads:
                nodes_v, edges_v = anchors.get(th["view"], (set(), set()))
                orph = th["anchor_id"] not in (nodes_v if th["anchor_kind"] == "node" else edges_v)
                synced_threads.append({**th, "orphaned": orph})
            new_fb_rev = cur_fb_rev + 1
            fb_doc = {
                "schema_version": 1,
                "context": self._live_context(stage, slice_name, new_fb_rev),
                "threads": synced_threads,
                "acknowledgments": list(acknowledgments),
                "mutation_ids": list((cur_fb or {}).get("mutation_ids") or [])[-MAX_MUTATION_IDS:],
            }
            if len((json.dumps(g_doc, indent=2, allow_nan=False) + "\n").encode("utf-8")) > MAX_GRAPH_BYTES:
                raise PayloadTooLargeError(f"graph.json exceeds {MAX_GRAPH_BYTES} bytes")
            if len((json.dumps(fb_doc, indent=2, allow_nan=False) + "\n").encode("utf-8")) > MAX_FEEDBACK_MUTATION_BYTES:
                raise PayloadTooLargeError(f"feedback.json exceeds {MAX_FEEDBACK_MUTATION_BYTES} bytes")
            new_g_hash = self._atomic_write(g_path, g_doc, max_bytes=MAX_GRAPH_BYTES)
            new_fb_hash = self._atomic_write(fb_path, fb_doc, max_bytes=MAX_FEEDBACK_MUTATION_BYTES)
            return {
                "imported": True, "graph_revision": new_g_rev, "graph_document_hash": new_g_hash,
                "feedback_revision": new_fb_rev, "feedback_document_hash": new_fb_hash,
                "thread_count": len(synced_threads), "reconciliation": rec, "bdd_acceptance": False,
            }
