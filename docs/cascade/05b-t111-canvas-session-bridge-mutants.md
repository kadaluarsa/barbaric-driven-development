# 05b t111-canvas-session-bridge — equivalent mutants

Human-owned (t109). A row answers one `tests/mutants.sh` survivor whose change keeps the program's behaviour. Rows
come from EXECUTE round 2 (`MUTANTS 28/40 killed`); the seven survivors that are not equivalent are oracle gaps that
GENERATE round 3 closes with new tests (spec, "Round 3 changes").

| id | answer |
|---|---|
| 02884988 | equivalent `host = ""` is a base-class default; every adapter sets `host`, and no code makes a bare `HostAdapter` |
| 038354da | equivalent deleting `time.sleep(0.02)` makes the cancel wait for the turn id a busy wait; same result and the same 5 s limit, more CPU only |
| 03b29cfa | equivalent `uid or uid not in self.seen` re-adds a known uuid (set add, `INSERT OR IGNORE`) or adds `None`; no transcript record has a `None` uuid, so ownership is the same |
| 03f72bea | equivalent assistant records are not added to `seen`, but each one's `parentUuid` chain reaches the owner's user record, so the ownership rule still marks it the owner's |
| 052aa1b6 | equivalent `HostAdapter.thread_busy` returns `None` (falsy) in place of `False`; both adapters override it |
| 6cc58665 | equivalent deleting `stuck.done.wait(10)` after `self.adapter.close()` in `reconcile`: `close()` waits for the host to exit, and the `host_exit` event sets `done` (`bridge.py:204-210`), so the wait returns at once |
| bd2f0b65 | equivalent `first` found with `or` stops at the earliest seen record or prompt; the owner's earliest seen record is its first prompt, and a foreign prompt before it is foreign in both forms (6i), so ownership is the same |
| fa70e2ed | equivalent `isinstance(c, dict) or c.get("type") == "text"` adds an empty text for a non-text block; a user record of only such blocks is a host `tool_result` that the owner sees on its stream (`seen`), so ownership is the same |
| d35296f9 | equivalent deleting `other.close()` in the Claude Code probe's second writer: the probe runs in the short-lived `canvas probe` process; when it exits, the writer's stdin closes and the host exits, as `close()` would |
