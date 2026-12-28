#!/usr/bin/env python3
"""T149. Bounded, lock-protected per-validator and per-enforcement-check runtime telemetry."""
from __future__ import annotations

import fcntl
import os
import re
import sys
import tempfile
import time
from pathlib import Path

MAX_LINES = 5000
COLS = 11
REL_TSV = os.path.join(".cascade", "telemetry.tsv")
REL_LOCK = os.path.join(".cascade", "telemetry.lock")


def clean(val: str) -> str:
    s = re.sub(r"[\t\r\n]+", " ", val).strip()[:200]
    return s or "-"


def now_ms() -> int:
    return int(time.time() * 1000)


def mono_ms() -> int:
    return time.monotonic_ns() // 1_000_000


def _nonneg(val: str) -> int:
    try:
        return max(0, int(val))
    except ValueError:
        return 0


def _trim_whole_runs(lines: list[str]) -> list[str]:
    if len(lines) <= MAX_LINES:
        return lines
    order: list[str] = []
    counts: dict[str, int] = {}
    for ln in lines:
        parts = ln.split("\t")
        rid = parts[1] if len(parts) >= 2 else ""
        if rid not in counts:
            order.append(rid)
            counts[rid] = 0
        counts[rid] += 1
    total = len(lines)
    drop: set[str] = set()
    for rid in order[:-1]:
        if total <= MAX_LINES:
            break
        drop.add(rid)
        total -= counts[rid]
    kept = [ln for ln in lines if (ln.split("\t")[1] if "\t" in ln else "") not in drop]
    return kept[-MAX_LINES:] if len(kept) > MAX_LINES else kept


def _locked_update(root: str, mutate) -> None:
    try:
        cdir = Path(root) / ".cascade"
        cdir.mkdir(parents=True, exist_ok=True)
        tsv = Path(root) / REL_TSV
        lock = Path(root) / REL_LOCK
        with open(lock, "a+", encoding="utf-8") as lf:
            fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
            lines = tsv.read_text(encoding="utf-8", errors="replace").splitlines() if tsv.is_file() else []
            updated = _trim_whole_runs(mutate(lines))
            fd, tmp_name = tempfile.mkstemp(prefix=".telemetry-", dir=str(cdir))
            try:
                with os.fdopen(fd, "w", encoding="utf-8") as fh:
                    if updated:
                        fh.write("\n".join(updated) + "\n")
                os.replace(tmp_name, str(tsv))
            except OSError:
                try:
                    os.unlink(tmp_name)
                except OSError:
                    pass
                raise
    except OSError:
        return


def _row(run_id: str, kind: str, commit: str, fp: str, slice_: str,
         check_id: str, result: str, dur_ms: int, mode: str, parent: str) -> str:
    return "\t".join([
        str(now_ms()), clean(run_id), clean(kind), clean(commit), clean(fp),
        clean(slice_), clean(check_id), clean(result), str(max(0, dur_ms)),
        clean(mode), clean(parent),
    ])


def cmd_start(args: list[str]) -> int:
    root, run_id, kind, commit, fp, slice_ = args[:6]
    parent = args[6] if len(args) > 6 else "-"
    row = _row(run_id, kind, commit, fp, slice_, f"{clean(kind)}:run", "incomplete", 0, "run", parent)
    _locked_update(root, lambda lines: lines + [row])
    return 0


def cmd_record(args: list[str]) -> int:
    root, run_id, kind, commit, fp, slice_, check_id, result, dur, mode = args[:10]
    parent = args[10] if len(args) > 10 else "-"
    row = _row(run_id, kind, commit, fp, slice_, check_id, result, _nonneg(dur), mode, parent)
    _locked_update(root, lambda lines: lines + [row])
    return 0


def cmd_finish(args: list[str]) -> int:
    root, run_id, kind, commit, fp, slice_, result, total_s = args[:8]
    parent = args[8] if len(args) > 8 else "-"
    total_ms = _nonneg(total_s)
    rid = clean(run_id)
    k = clean(kind)

    def mutate(lines: list[str]) -> list[str]:
        checks_sum = 0
        out = []
        updated_run = False
        for ln in lines:
            p = ln.split("\t")
            if len(p) == COLS and p[1] == rid:
                if p[9] == "run":
                    out.append(_row(rid, k, commit, fp, slice_, f"{k}:run", result, total_ms, "run", parent))
                    updated_run = True
                    continue
                checks_sum += _nonneg(p[8])
            out.append(ln)
        if not updated_run:
            out.append(_row(rid, k, commit, fp, slice_, f"{k}:run", result, total_ms, "run", parent))
        setup_ms = max(0, total_ms - checks_sum)
        out.append(_row(rid, k, commit, fp, slice_, f"{k}:setup", "pass", setup_ms, "setup", parent))
        return out

    _locked_update(root, mutate)
    return 0


def _median(vals: list[int]) -> int:
    s = sorted(vals)
    m = len(s) // 2
    return s[m] if len(s) % 2 else (s[m - 1] + s[m]) // 2


def cmd_report(args: list[str]) -> int:
    root = args[0] if args else "."
    kind_f = "all"
    mode_f = ""
    i = 1
    while i < len(args):
        if args[i] == "--root" and i + 1 < len(args):
            root = args[i + 1]; i += 2
        elif args[i] == "--kind" and i + 1 < len(args):
            kind_f = args[i + 1]; i += 2
        elif args[i] == "--mode" and i + 1 < len(args):
            mode_f = args[i + 1]; i += 2
        else:
            print("usage: tests/telemetry.sh [--root DIR] [--kind loop|enforcement|all] [--mode MODE]", file=sys.stderr)
            return 64
    tsv = Path(root) / REL_TSV
    if not tsv.is_file():
        print("TELEMETRY empty")
        return 0
    rows = []
    for ln in tsv.read_text(encoding="utf-8", errors="replace").splitlines():
        p = ln.split("\t")
        if len(p) != COLS:
            continue
        try:
            dur = int(p[8])
        except ValueError:
            continue
        if kind_f != "all" and p[2] != kind_f:
            continue
        rows.append((p[1], p[2], p[3], p[5], p[6], p[7], dur, p[9]))
    if not rows:
        print("TELEMETRY empty")
        return 0
    run_rows: dict[str, tuple] = {}
    check_counts: dict[str, int] = {}
    groups: dict[tuple[str, str, str], list[tuple[str, int]]] = {}
    for rid, kind, commit, slice_, check_id, result, dur, mode in rows:
        if mode == "run":
            run_rows[rid] = (rid, kind, slice_, commit, result)
        else:
            check_counts[rid] = check_counts.get(rid, 0) + 1
            if not mode_f or mode == mode_f:
                groups.setdefault((kind, check_id, mode), []).append((result, dur))
    rendered = []
    for (kind, check_id, mode), items in groups.items():
        med = _median([d for _, d in items])
        p_n = sum(1 for r, _ in items if r == "pass")
        f_n = sum(1 for r, _ in items if r == "fail")
        s_n = sum(1 for r, _ in items if r == "skip")
        rendered.append((med, check_id, kind, mode, len(items), p_n, f_n, s_n))
    rendered.sort(key=lambda x: (-x[0], x[1], x[2], x[3]))
    for med, check_id, kind, mode, n, p_n, f_n, s_n in rendered:
        print(f"CHECK  {check_id}  kind={kind}  mode={mode}  median_ms={med}  samples={n}  pass={p_n}  fail={f_n}  skip={s_n}")
    incompletes = sorted((v for v in run_rows.values() if v[4] == "incomplete"), key=lambda x: x[0])
    for rid, kind, slice_, commit, _ in incompletes:
        print(f"INCOMPLETE  run_id={rid}  kind={kind}  slice={slice_}  commit={commit}  completed_checks={check_counts.get(rid, 0)}")
    comp = sum(1 for v in run_rows.values() if v[4] != "incomplete")
    print(f"SUMMARY  runs={len(run_rows)}  complete={comp}  incomplete={len(incompletes)}  checks={len(rendered)}")
    return 0


def main(argv: list[str]) -> int:
    if not argv:
        return 64
    cmd = argv[0]
    if cmd == "now":
        print(mono_ms()); return 0
    if cmd == "start":
        return cmd_start(argv[1:])
    if cmd == "record":
        return cmd_record(argv[1:])
    if cmd == "finish":
        return cmd_finish(argv[1:])
    if cmd == "report":
        return cmd_report(argv[1:])
    return 64


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
