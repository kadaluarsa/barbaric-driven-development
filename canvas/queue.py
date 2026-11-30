"""Durable feedback queue for the C0 session bridge: SQLite (WAL) under <repo>/.cascade/canvas/bridge.db.

A message is persisted in `messages` first and enqueued in `outbox` in a second transaction, so a crash between
the two leaves a row that `reconcile_unenqueued()` repairs. Batching uses the caller's wall-clock time.
"""
from __future__ import annotations

import hashlib
import json
import sqlite3
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

MAX_OUTSTANDING_PER_SLICE = 100
MAX_BODY_BYTES = 65536
BATCH_WINDOW_MS = 300
MAX_DELAY_MS = 2000
OUTSTANDING = ("queued", "received", "investigating")
CONTEXT_KEYS = ("repo_id", "branch", "hop", "stage", "slice", "graph_hash", "source_hash")


class QueueOverflowError(Exception):
    """More than MAX_OUTSTANDING_PER_SLICE messages are outstanding for the slice."""


class PayloadTooLargeError(Exception):
    """The body is larger than MAX_BODY_BYTES."""


class ConflictError(Exception):
    """A client_request_id was reused with a different payload."""


SCHEMA = """
CREATE TABLE IF NOT EXISTS messages (
  message_id TEXT PRIMARY KEY, client_request_id TEXT UNIQUE NOT NULL, payload_hash TEXT NOT NULL,
  slice TEXT, thread_id TEXT, anchor_id TEXT, body TEXT, context_json TEXT, created REAL);
CREATE TABLE IF NOT EXISTS outbox (
  message_id TEXT PRIMARY KEY, state TEXT NOT NULL, batch_id TEXT, created REAL, context_json TEXT,
  reply TEXT, uncertain_reason TEXT, attempt INTEGER DEFAULT 0, updated REAL);
CREATE TABLE IF NOT EXISTS batches (
  batch_id TEXT PRIMARY KEY, state TEXT NOT NULL, message_ids TEXT, native_turn_id TEXT, native_input_id TEXT,
  host TEXT, host_pid INTEGER, owner_epoch TEXT, created REAL, updated REAL);
CREATE TABLE IF NOT EXISTS replies (
  message_id TEXT, turn_id TEXT, text TEXT, created REAL, PRIMARY KEY (message_id, turn_id));
CREATE TABLE IF NOT EXISTS session_binding (
  session_id TEXT PRIMARY KEY, host TEXT, repo TEXT, created REAL);
CREATE TABLE IF NOT EXISTS approvals (
  request_id TEXT PRIMARY KEY, host_pid INTEGER, native_id TEXT, batch_id TEXT, turn_id TEXT, host TEXT,
  status TEXT, decision TEXT, info TEXT, created REAL, updated REAL);
CREATE TABLE IF NOT EXISTS flags (name TEXT PRIMARY KEY, value TEXT);
CREATE TABLE IF NOT EXISTS seen (uuid TEXT PRIMARY KEY);
"""


def canonical_context(context: dict) -> str:
    return json.dumps({k: str(context.get(k) or "") for k in CONTEXT_KEYS}, sort_keys=True)


class FeedbackQueue:
    def __init__(self, db_path: Path):
        self.path = Path(db_path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        db = sqlite3.connect(self.path, timeout=30)
        try:
            db.execute("PRAGMA journal_mode=WAL")
            db.executescript(SCHEMA)
            db.commit()
        finally:
            db.close()

    @contextmanager
    def tx(self):
        db = sqlite3.connect(self.path, timeout=30, isolation_level=None)
        db.row_factory = sqlite3.Row
        try:
            db.execute("PRAGMA journal_mode=WAL")
            db.execute("BEGIN IMMEDIATE")
            yield db
            db.execute("COMMIT")
        except BaseException:
            try:
                db.execute("ROLLBACK")
            except sqlite3.Error:
                pass
            raise
        finally:
            db.close()

    # ---- submit / idempotency ----
    def outstanding_count(self, slice_name: str) -> int:
        with self.tx() as db:
            return db.execute(
                "SELECT count(*) FROM messages m LEFT JOIN outbox o USING (message_id) "
                f"WHERE m.slice = ? AND (o.state IS NULL OR o.state IN ({','.join('?' * len(OUTSTANDING))}))",
                (slice_name, *OUTSTANDING)).fetchone()[0]

    def submit(self, *, slice_name: str, thread_id: str, anchor_id: str, body: str, client_request_id: str,
               context: dict, now: float | None = None, message_id: str | None = None) -> dict:
        if len(body.encode("utf-8")) > MAX_BODY_BYTES:
            raise PayloadTooLargeError(f"body is larger than {MAX_BODY_BYTES} bytes")
        now = time.time() if now is None else now
        payload = json.dumps({"slice": slice_name, "thread": thread_id, "anchor": anchor_id, "body": body},
                             sort_keys=True)
        digest = hashlib.sha256(payload.encode()).hexdigest()
        ctx = canonical_context(context)
        with self.tx() as db:
            row = db.execute("SELECT message_id, payload_hash FROM messages WHERE client_request_id = ?",
                             (client_request_id,)).fetchone()
            if row:
                if row["payload_hash"] != digest:
                    raise ConflictError(f"client_request_id {client_request_id} was used with another payload")
                state = db.execute("SELECT state FROM outbox WHERE message_id = ?", (row["message_id"],)).fetchone()
                return {"message_id": row["message_id"], "status": state["state"] if state else "queued",
                        "duplicate": True}
            outstanding = db.execute(
                "SELECT count(*) FROM messages m LEFT JOIN outbox o USING (message_id) "
                f"WHERE m.slice = ? AND (o.state IS NULL OR o.state IN ({','.join('?' * len(OUTSTANDING))}))",
                (slice_name, *OUTSTANDING)).fetchone()[0]
            if outstanding >= MAX_OUTSTANDING_PER_SLICE:
                raise QueueOverflowError(f"queue_full: {outstanding} outstanding messages for slice {slice_name}")
            mid = message_id or f"m_{uuid.uuid4().hex[:16]}"
            db.execute("INSERT INTO messages VALUES (?,?,?,?,?,?,?,?,?)",
                       (mid, client_request_id, digest, slice_name, thread_id, anchor_id, body, ctx, now))
        with self.tx() as db:
            db.execute("INSERT INTO outbox (message_id, state, created, context_json, updated) VALUES (?,?,?,?,?)",
                       (mid, "queued", now, ctx, now))
        return {"message_id": mid, "status": "queued"}

    def reconcile_unenqueued(self) -> int:
        with self.tx() as db:
            rows = db.execute("SELECT m.message_id, m.created, m.context_json FROM messages m "
                              "LEFT JOIN outbox o USING (message_id) WHERE o.message_id IS NULL").fetchall()
            for r in rows:
                db.execute("INSERT INTO outbox (message_id, state, created, context_json, updated) VALUES (?,?,?,?,?)",
                           (r["message_id"], "queued", r["created"], r["context_json"], time.time()))
        return len(rows)

    # ---- batching ----
    def queued_count(self) -> int:
        with self.tx() as db:
            return db.execute("SELECT count(*) FROM outbox WHERE state = 'queued'").fetchone()[0]

    def dequeue_compatible_batch(self, context: dict, now: float, batch_window_ms: int = BATCH_WINDOW_MS,
                                 max_delay_ms: int = MAX_DELAY_MS) -> tuple[str, list[dict], int]:
        """('empty'|'wait'|'ready', items, needs_rebase_marked). Items of another context become needs_rebase."""
        ctx = canonical_context(context)
        with self.tx() as db:
            rows = db.execute("SELECT o.message_id, o.created, o.context_json, m.body, m.anchor_id, m.thread_id "
                              "FROM outbox o JOIN messages m USING (message_id) WHERE o.state = 'queued' "
                              "ORDER BY o.created, o.message_id").fetchall()
            stale = [r["message_id"] for r in rows if r["context_json"] != ctx]
            for mid in stale:
                db.execute("UPDATE outbox SET state = 'needs_rebase', updated = ? WHERE message_id = ?",
                           (time.time(), mid))
        items = [dict(r) for r in rows if r["context_json"] == ctx]
        if not items:
            return "empty", [], len(stale)
        first, last = items[0]["created"], max(i["created"] for i in items)
        ready = now >= last + batch_window_ms / 1000 or now >= first + max_delay_ms / 1000
        return ("ready" if ready else "wait"), items, len(stale)

    # ---- state ----
    def set_state(self, message_ids, state: str, batch_id: str | None = None, reply: str | None = None,
                  reason: str | None = None) -> None:
        with self.tx() as db:
            for mid in message_ids:
                db.execute("UPDATE outbox SET state = ?, batch_id = COALESCE(?, batch_id), reply = COALESCE(?, reply), "
                           "uncertain_reason = COALESCE(?, uncertain_reason), updated = ? WHERE message_id = ?",
                           (state, batch_id, reply, reason, time.time(), mid))

    def message(self, message_id: str) -> dict | None:
        with self.tx() as db:
            row = db.execute("SELECT o.*, m.body, m.slice FROM outbox o JOIN messages m USING (message_id) "
                             "WHERE message_id = ?", (message_id,)).fetchone()
        return dict(row) if row else None

    def count_state(self, state: str) -> int:
        with self.tx() as db:
            return db.execute("SELECT count(*) FROM outbox WHERE state = ?", (state,)).fetchone()[0]

    def add_reply(self, message_id: str, turn_id: str, text: str) -> bool:
        with self.tx() as db:
            cur = db.execute("INSERT OR IGNORE INTO replies VALUES (?,?,?,?)", (message_id, turn_id, text, time.time()))
            return cur.rowcount == 1

    def new_batch(self, message_ids: list[str], host: str, host_pid: int, epoch: str) -> str:
        bid = f"b_{uuid.uuid4().hex[:16]}"
        with self.tx() as db:
            db.execute("INSERT INTO batches (batch_id, state, message_ids, host, host_pid, owner_epoch, created, updated) "
                       "VALUES (?,?,?,?,?,?,?,?)", (bid, "sending", json.dumps(message_ids), host, host_pid, epoch,
                                                    time.time(), time.time()))
        return bid

    def update_batch(self, batch_id: str, **fields) -> None:
        if not fields:
            return
        cols = ", ".join(f"{k} = ?" for k in fields)
        with self.tx() as db:
            db.execute(f"UPDATE batches SET {cols}, updated = ? WHERE batch_id = ?",
                       (*fields.values(), time.time(), batch_id))

    def batch(self, batch_id: str) -> dict | None:
        with self.tx() as db:
            row = db.execute("SELECT * FROM batches WHERE batch_id = ?", (batch_id,)).fetchone()
        return dict(row) if row else None

    def open_batches(self) -> list[dict]:
        with self.tx() as db:
            rows = db.execute("SELECT * FROM batches WHERE state IN ('sending','sent','awaiting_approval','sent_unacked') "
                              "ORDER BY created").fetchall()
        return [dict(r) for r in rows]

    # ---- binding / flags / approvals / seen ----
    def bind(self, session_id: str, host: str, repo: str) -> None:
        with self.tx() as db:
            db.execute("INSERT OR REPLACE INTO session_binding VALUES (?,?,?,?)", (session_id, host, repo, time.time()))

    def binding(self, session_id: str) -> dict | None:
        with self.tx() as db:
            row = db.execute("SELECT * FROM session_binding WHERE session_id = ?", (session_id,)).fetchone()
        return dict(row) if row else None

    def flag(self, name: str) -> str | None:
        with self.tx() as db:
            row = db.execute("SELECT value FROM flags WHERE name = ?", (name,)).fetchone()
        return row["value"] if row else None

    def set_flag(self, name: str, value: str | None) -> None:
        with self.tx() as db:
            if value is None:
                db.execute("DELETE FROM flags WHERE name = ?", (name,))
            else:
                db.execute("INSERT OR REPLACE INTO flags VALUES (?,?)", (name, value))

    def add_approval(self, host_pid: int, native_id, batch_id: str | None, turn_id: str | None, host: str,
                     info: dict) -> str:
        rid = f"apr_{uuid.uuid4().hex}"
        with self.tx() as db:
            db.execute("INSERT INTO approvals VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                       (rid, host_pid, json.dumps(native_id), batch_id, turn_id, host, "pending", None,
                        json.dumps(info), time.time(), time.time()))
        return rid

    def approval(self, request_id: str) -> dict | None:
        with self.tx() as db:
            row = db.execute("SELECT * FROM approvals WHERE request_id = ?", (request_id,)).fetchone()
        return dict(row) if row else None

    def approval_by_native(self, host_pid: int, native_id) -> dict | None:
        with self.tx() as db:
            row = db.execute("SELECT * FROM approvals WHERE host_pid = ? AND native_id = ? AND status = 'pending'",
                             (host_pid, json.dumps(native_id))).fetchone()
        return dict(row) if row else None

    def pending_approvals(self) -> list[dict]:
        with self.tx() as db:
            rows = db.execute("SELECT * FROM approvals WHERE status = 'pending' ORDER BY created").fetchall()
        return [dict(r) for r in rows]

    def set_approval(self, request_id: str, status: str, decision: str | None = None) -> None:
        with self.tx() as db:
            db.execute("UPDATE approvals SET status = ?, decision = COALESCE(?, decision), updated = ? "
                       "WHERE request_id = ?", (status, decision, time.time(), request_id))

    def add_seen(self, uid: str) -> None:
        with self.tx() as db:
            db.execute("INSERT OR IGNORE INTO seen VALUES (?)", (uid,))

    def seen(self) -> set[str]:
        with self.tx() as db:
            return {r["uuid"] for r in db.execute("SELECT uuid FROM seen").fetchall()}
