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
