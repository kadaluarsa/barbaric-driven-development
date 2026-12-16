"""Checkpoint graph extraction and publication for C1 canvas (t112).

Extracts complete schema-v1 graphs from `GRAPH_JSON_BASE64: <b64>` lines in completed agent replies and publishes
them through `CanvasStore.write_graph()`, preserving the previous valid graph on any malformed payload.
"""
from __future__ import annotations

import base64
import json
import re
from pathlib import Path

from .context import live_expected_context
from .store import MAX_GRAPH_BYTES, CanvasStore

GRAPH_LINE = re.compile(r"^GRAPH_JSON_BASE64:\s*(\S+)\s*$", re.M)


class CheckpointError(Exception):
    pass


def _reject_constant(token: str):
    raise ValueError(f"invalid JSON constant: {token}")


def extract_graph_payload(text: str) -> dict | None:
    matches = GRAPH_LINE.findall(text or "")
    if not matches:
        return None
    b64 = matches[-1]
    try:
        raw = base64.b64decode(b64.encode("ascii"), validate=True)
    except Exception as exc:
        raise CheckpointError(f"malformed GRAPH_JSON_BASE64 payload: {exc}") from None
    if len(raw) > MAX_GRAPH_BYTES:
        raise CheckpointError(f"GRAPH_JSON_BASE64 payload exceeds {MAX_GRAPH_BYTES} bytes")
    try:
        obj = json.loads(raw.decode("utf-8"), parse_constant=_reject_constant)
    except Exception as exc:
        raise CheckpointError(f"malformed GRAPH_JSON_BASE64 payload: {exc}") from None
    if not isinstance(obj, dict):
        raise CheckpointError("GRAPH_JSON_BASE64 payload must decode to a JSON object")
    return obj


def publish_checkpoint(
    store: CanvasStore, repo: Path, stage: str, slice_name: str, graph_obj: dict, *,
    client_request_id: str, base_revision: int | None = None, base_document_hash: str | None = None,
    expected_context: dict | None = None,
) -> dict:
    exp = expected_context if expected_context is not None else live_expected_context(repo, stage, slice_name)
    if base_revision is None or base_document_hash is None:
        cur = store.read_graph(stage, slice_name)
        base_revision = int(cur["context"]["revision"]) if cur else 0
        base_document_hash = cur["document_hash"] if cur else ""
    return store.write_graph(
        stage, slice_name, graph_obj,
        base_revision=base_revision, base_document_hash=base_document_hash,
        expected_context=exp, client_request_id=client_request_id,
    )
