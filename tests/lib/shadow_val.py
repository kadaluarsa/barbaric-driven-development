#!/usr/bin/env python3
"""T151/T155. Shadow validation, negative safety evidence, and missed-failure detection."""
from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import edit_tags  # noqa: E402
try:
    import test_select  # noqa: E402
except Exception:  # noqa: BLE001
    test_select = None  # type: ignore[assignment]

CLOSURE_FILES = (
    "tests/lib/affected.py",
    "tests/lib/discovery.py",
    "tests/lib/laws.py",
    "tests/lib/select_deps.json",
    "tests/lib/test_select.py",
)
SHARED_PREFIXES = (".githooks/", ".claude/hooks/", "tests/lib/", ".github/", "docs/cascade/laws/")
SHARED_EXACT = {
    "tests/loop.sh",
    "tests/enforcement.sh",
    "tests/regress.sh",
    "tests/barbar.sh",
    "install.sh",
    "docs/cascade/envelope.md",
}
TEL_REL = Path(".cascade/telemetry.tsv")
SHADOW_DIR = Path(".cascade/shadow")
OBS_REL = SHADOW_DIR / "observations.jsonl"
LOCK_REL = SHADOW_DIR / "shadow.lock"
EVIDENCE_REL = Path("docs/cascade/shadow-evidence.jsonl")
RESOLUTIONS_REL = Path("docs/cascade/shadow-resolutions.md")
MAX_LOCAL_OBS = 5000
RES_RE = re.compile(r"^\s*MISS_RESOLVED:\s*miss=(\S+)\s+cause=(.+?)\s+test=(\S+)\s*$")
PLACEHOLDER_RE = re.compile(r"^(?:todo|tbd|\{\{.*\}\})$", re.I)


def _git(root: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", root, *args], capture_output=True, text=True)


def _now_ms() -> int:
    return int(time.time() * 1000)


def _sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:12]


def _canonical_check_id(val: str) -> str:
    s = re.sub(r"[\t\r\n]+", " ", val).strip()
    return f"{s[:176]}#sha256:{hashlib.sha256(s.encode('utf-8')).hexdigest()[:16]}" if len(s) > 200 else (s or "-")


def _is_nonneg_int(val: object) -> bool:
    return isinstance(val, int) and not isinstance(val, bool) and val >= 0


def _check_entry(entry: object, str_keys: tuple[str, ...]) -> bool:
    if not isinstance(entry, dict):
        return False
    if entry.get("kind") not in ("enforcement", "regress"):
        return False
    if not _is_nonneg_int(entry.get("dur_ms")):
        return False
    return all(isinstance(entry.get(k), str) and entry[k].strip() for k in str_keys)


def _valid_negative_evidence(obj: dict) -> bool:
    misses, qfs = obj.get("misses", []), obj.get("quarantined_failures", [])
    if not isinstance(misses, list) or not isinstance(qfs, list):
        return False
    if not misses and not qfs:
        return False
    return all(_check_entry(m, ("miss_id", "id")) for m in misses) and all(_check_entry(q, ("id", "reason")) for q in qfs)


def _valid_evidence_row(obj: object) -> bool:
    if not isinstance(obj, dict) or not isinstance(obj.get("observation_id"), str) or not obj["observation_id"].strip():
        return False
    return obj.get("valid") is True or (obj.get("valid") is False and _valid_negative_evidence(obj))


def selector_version(root: str) -> str:
    h = hashlib.sha256()
    for rel in CLOSURE_FILES:
        p = Path(root) / rel
        if not p.is_file():
            return "unknown"
        h.update(rel.encode("utf-8") + b"\0" + p.read_bytes() + b"\n")
    return h.hexdigest()[:16]


def classify_category(root: str, changed: set[str], unproven: str) -> str:
    if test_select is None:
        return "unknown"
    return test_select.classify_category(root, changed, unproven)


def _worktree_fp(root: str) -> str:
    p = subprocess.run(
        ["bash", "-c", '. "$1/tests/lib/cascade.sh" && cascade_worktree_sha "$1"', "_", root],
        capture_output=True,
        text=True,
    )
    return p.stdout.strip() or "-"


def _current_slice(root: str) -> str:
    for rel in ("docs/cascade/hop-state.md", "docs/cascade/envelope.md"):
        p = Path(root) / rel
        if p.is_file():
            m = re.search(r"^CURRENT_SLICE:[ \t]*(.*)$", p.read_text(encoding="utf-8", errors="replace"), re.M)
            if m and m.group(1).strip():
                return m.group(1).strip()
    return "-"


def _read_telemetry(root: str) -> list[dict]:
    p = Path(root) / TEL_REL
    if not p.is_file():
        return []
    rows = []
    for ln in p.read_text(encoding="utf-8", errors="replace").splitlines():
        cols = ln.split("\t")
        if len(cols) != 11:
            continue
        rows.append({
            "ts_ms": int(cols[0]),
            "run_id": cols[1],
            "kind": cols[2],
            "commit": cols[3],
            "fp": cols[4],
            "slice": cols[5],
            "check_id": cols[6],
            "result": cols[7],
            "dur_ms": int(cols[8]),
            "mode": cols[9],
            "parent": cols[10],
        })
    return rows


def _fallback_inventory(root: str) -> list[dict]:
    enf_p, reg_p = Path(root) / "tests/enforcement.sh", Path(root) / "docs/cascade/regress.md"
    enf_txt = enf_p.read_text(encoding="utf-8", errors="replace") if enf_p.is_file() else ""
    reg_txt = reg_p.read_text(encoding="utf-8", errors="replace") if reg_p.is_file() else ""
    items: list[dict] = []
    seen_e: set[str] = set()
    for i, ln in enumerate(enf_txt.splitlines(), 1):
        m = re.match(r"^\s*t\s+(T\d+)\s+", ln)
        if m and m.group(1) not in seen_e:
            seen_e.add(m.group(1))
            items.append({"id": m.group(1), "kind": "enforcement", "status": "unknown", "reason_type": "unproven-scope", "source": f"tests/enforcement.sh:{i}"})
    for i, ln in enumerate(reg_txt.splitlines(), 1):
        if ln.startswith("REGRESS:") and ln[8:].strip():
            items.append({"id": ln[8:].strip(), "kind": "regress", "status": "unknown", "reason_type": "unproven-scope", "source": f"docs/cascade/regress.md:{i}"})
    return items


def _reconcile_select_json(root: str, obj: object, base_label: str, changed: set[str], category: str, diff_fp: str) -> tuple[bool, str, list[dict]]:
    if not isinstance(obj, dict) or obj.get("version") != 1:
        return False, "full", []
    mode, unproven = obj.get("mode"), obj.get("unproven")
    if mode not in ("diff", "full") or not isinstance(unproven, str) or (mode == "full") != bool(unproven):
        return False, "full", []
    if not isinstance(obj.get("changed"), list) or not isinstance(obj.get("unmapped"), list):
        return False, "full", []
    if not isinstance(obj.get("items"), list) or not isinstance(obj.get("enforcement_blocks"), list) or not isinstance(obj.get("summary"), dict):
        return False, "full", []
    if obj.get("payload_digest") != test_select.compute_payload_digest(obj):
        return False, "full", []
    if obj.get("category") != category or set(obj["changed"]) != changed or obj.get("diff_fp") != diff_fp:
        return False, "full", []
    if base_label and obj.get("base") != base_label:
        return False, "full", []
    view = test_select._RepoView(root, None)
    _, enf_checks, live_blocks, enf_errs = test_select.parse_enforcement_inventory(view.read_text("tests/enforcement.sh"))
    reg_items = test_select._parse_regress(view.read_text("docs/cascade/regress.md"))
    if enf_errs or obj["enforcement_blocks"] != live_blocks:
        return False, "full", []
    live_keys = {("enforcement", c["id"]) for c in enf_checks} | {("regress", r["id"]) for r in reg_items}
    seen: set[tuple[str, str]] = set()
    items: list[dict] = []
    counts = {"selected": 0, "excluded": 0, "unknown": 0}
    for it in obj["items"]:
        if not isinstance(it, dict) or it.get("kind") not in ("enforcement", "regress") or it.get("status") not in counts:
            return False, "full", []
        iid, kind, st, rt, src = it.get("id"), it["kind"], it["status"], it.get("reason_type"), it.get("source")
        if not all(isinstance(v, str) and v for v in (iid, rt, src)) or (kind, iid) in seen:
            return False, "full", []
        seen.add((kind, iid))
        counts[st] += 1
        items.append({"id": iid, "kind": kind, "status": st, "reason_type": rt, "source": src})
    want_sum = {"total": len(items), "selected": counts["selected"], "excluded": counts["excluded"], "unknown": counts["unknown"], "effective": counts["selected"] + counts["unknown"]}
    if seen != live_keys or obj["summary"] != want_sum:
        return False, "full", []
    return True, ("targeted" if mode == "diff" else mode), items


def _run_select(root: str, base_arg: str) -> tuple[str, str, str, list[dict], str, str]:
    base_label, slice_base, hop_base = "-", "", ""
    try:
        if test_select is None:
            raise RuntimeError("test_select unavailable")
        ctx = test_select.resolve_diff_context(root, base_arg=base_arg, use_slice_base=True)
        base_label, slice_base, hop_base = ctx["base_label"], ctx["slice_base"], ctx["hop_base"]
        category = classify_category(root, ctx["changed"], ctx["unproven"])
        cmd = [sys.executable, "-B", str(Path(root) / "tests/lib/test_select.py"), "--root", root, "--json"] + (
            ["--base", ctx["primary_base"]] if ctx["primary_base"] else []
        ) + (["--extra-base", ctx["extra_base"]] if ctx["extra_base"] else [])
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
        if p.returncode == 0:
            ok, mode, items = _reconcile_select_json(root, json.loads(p.stdout), base_label, ctx["changed"], category, ctx["diff_fp"])
            if ok:
                return base_label, mode, category, items, slice_base, hop_base
    except (Exception, SystemExit):  # noqa: BLE001
        pass
    return base_label, "full", "unknown", _fallback_inventory(root), slice_base, hop_base


def _read_jsonl(path: Path) -> list[dict]:
    if not path.is_file():
        return []
    out = []
    for ln in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if ln.strip():
            out.append(json.loads(ln))
    return out


def _parse_evidence_lines(lines: list[str], seen_ids: set[str], errors: list[str], tag: str) -> list[dict]:
    rows: list[dict] = []
    for ln in lines:
        try:
            obj = json.loads(ln)
        except ValueError:
            errors.append(f"corrupt-{tag}-evidence")
            continue
        if not _valid_evidence_row(obj):
            errors.append(f"invalid-{tag}-evidence")
            continue
        oid = obj["observation_id"]
        if oid in seen_ids:
            errors.append(f"duplicate-observation-id:{oid}")
            continue
        seen_ids.add(oid)
        rows.append(obj)
    return rows


def _read_evidence_checked(root: str) -> tuple[list[dict], list[dict], list[str]]:
    rel = EVIDENCE_REL.as_posix()
    head_p = _git(root, "show", f"HEAD:{rel}")
    head_lines = [ln for ln in head_p.stdout.splitlines() if ln.strip()] if head_p.returncode == 0 else []
    seen_ids: set[str] = set()
    errors: list[str] = []
    head_rows = _parse_evidence_lines(head_lines, seen_ids, errors, "head")

    wt_extra: list[dict] = []
    wt_path = Path(root) / EVIDENCE_REL
    if head_lines and not wt_path.is_file():
        errors.append("missing-working-tree-evidence")
    elif wt_path.is_file():
        wt_lines = [ln for ln in wt_path.read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()]
        if wt_lines[: len(head_lines)] != head_lines:
            errors.append("rewritten-working-tree-evidence")
        else:
            wt_extra = _parse_evidence_lines(wt_lines[len(head_lines):], seen_ids, errors, "working-tree")
    return head_rows, wt_extra, errors


def _trim_observations(rows: list[dict], committed_ids: set[str]) -> list[dict]:
    if len(rows) <= MAX_LOCAL_OBS:
        return rows
    keep_miss = [
        i for i, r in enumerate(rows)
        if (r.get("misses") or r.get("quarantined_failures")) and r.get("observation_id") not in committed_ids
    ]
    keep_set = set(keep_miss)
    rem = MAX_LOCAL_OBS - len(keep_set)
    if rem > 0:
        for i in range(len(rows) - 1, -1, -1):
            if i not in keep_set:
                keep_set.add(i)
                rem -= 1
                if rem == 0:
                    break
    return [rows[i] for i in sorted(keep_set)]


def _append_local_obs(root: str, obs: dict, run_id: str) -> bool:
    sdir = Path(root) / SHADOW_DIR
    sdir.mkdir(parents=True, exist_ok=True)
    obs_path = Path(root) / OBS_REL
    lock_path = Path(root) / LOCK_REL
    head_rows, _, _ = _read_evidence_checked(root)
    committed_ids = {r["observation_id"] for r in head_rows}
    with open(lock_path, "a+", encoding="utf-8") as lf:
        fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
        rows = _read_jsonl(obs_path)
        if any(r.get("run_id") == run_id for r in rows):
            return False
        rows.append(obs)
        rows = _trim_observations(rows, committed_ids)
        tmp = sdir / f".obs.{os.getpid()}.tmp"
        tmp.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in rows), encoding="utf-8")
        os.replace(tmp, obs_path)
    return True


def cmd_selector_version(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/shadow.sh selector-version")
    ap.add_argument("--root", default=".")
    ns = ap.parse_args(argv)
    print(selector_version(os.path.abspath(ns.root)))
    return 0


def cmd_predict(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/shadow.sh predict")
    ap.add_argument("--root", default=".")
    ap.add_argument("--run-id", dest="run_id", default="")
    ap.add_argument("--commit", default="")
    ap.add_argument("--fp", default="")
    ap.add_argument("--slice", dest="slice_", default="")
    ap.add_argument("--base", default="")
    ap.add_argument("--source", choices=("real", "seeded"), default="real")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root)
    rid = ns.run_id or f"shadow-{int(time.time())}-{os.getpid()}"
    sdir = Path(root) / SHADOW_DIR
    pred_path = sdir / f"pred-{rid}.json"
    if pred_path.exists():
        print(f"SHADOW REFUSED: prediction already exists for run {rid}")
        return 2
    tel_rows = _read_telemetry(root)
    if any(r["run_id"] == rid or r["parent"] == rid for r in tel_rows):
        print(f"SHADOW REFUSED: late prediction — results already recorded for run {rid}")
        return 2
    commit = ns.commit or _git(root, "rev-parse", "HEAD").stdout.strip() or "-"
    fp = ns.fp or _worktree_fp(root)
    slice_ = ns.slice_ or _current_slice(root)
    ver = selector_version(root)
    base_label, mode, category, items, slice_base, hop_base = _run_select(root, ns.base)
    pred = {
        "version": 1,
        "run_id": rid,
        "created_ms": _now_ms(),
        "known_runs": sorted({r["run_id"] for r in tel_rows}),
        "commit": commit,
        "worktree_fp": fp,
        "slice": slice_,
        "selector_version": ver,
        "category": category,
        "base": base_label,
        "slice_base": slice_base,
        "hop_base": hop_base,
        "mode": mode,
        "source": ns.source,
        "items": items,
    }
    os.makedirs(sdir, exist_ok=True)
    tmp = sdir / f".pred.{os.getpid()}.tmp"
    tmp.write_text(json.dumps(pred) + "\n", encoding="utf-8")
    os.replace(tmp, pred_path)
    exc = sum(1 for it in items if it["status"] == "excluded")
    print(f"SHADOW_PREDICT  run_id={rid}  slice={slice_}  category={category}  selector_version={ver}  items={len(items)}  excluded={exc}  source={ns.source}")
    return 0


def cmd_compare(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/shadow.sh compare")
    ap.add_argument("--root", default=".")
    ap.add_argument("--run-id", dest="run_id", required=True)
    ap.add_argument("--results-run", dest="results_run", default="")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root)
    rid = ns.run_id
    pred_path = Path(root) / SHADOW_DIR / f"pred-{rid}.json"
    if not pred_path.is_file():
        print(f"SHADOW INVALID  run_id={rid}  reasons=missing-prediction")
        return 2
    pred = json.loads(pred_path.read_text(encoding="utf-8"))
    if any(r.get("run_id") == rid for r in _read_jsonl(Path(root) / OBS_REL)):
        print(f"SHADOW REFUSED: prediction already compared for run {rid}")
        return 2

    tel_rows = _read_telemetry(root)
    target = ns.results_run or rid
    matched = [
        r for r in tel_rows
        if r["kind"] in ("enforcement", "regress") and (r["run_id"] == target or r["parent"] == target)
    ]
    parent_loop_rows = [r for r in tel_rows if r["kind"] == "loop" and r["run_id"] == rid]
    parent_pass_dur = {
        _canonical_check_id(" ".join(r["check_id"].split())): r["dur_ms"]
        for r in parent_loop_rows
        if r["mode"] not in ("run", "setup") and r["result"] == "pass"
    }

    reasons: set[str] = set()
    known_runs = set(pred["known_runs"])
    created_ms = int(pred["created_ms"])
    for r in matched:
        if r["run_id"] in known_runs or r["ts_ms"] < created_ms:
            reasons.add("late-prediction")
        if r["commit"] != pred["commit"] or r["fp"] != pred["worktree_fp"]:
            reasons.add("tree-changed")
    cur_head = _git(root, "rev-parse", "HEAD").stdout.strip() or "-"
    cur_fp = _worktree_fp(root)
    if cur_head != pred["commit"] or cur_fp != pred["worktree_fp"]:
        reasons.add("tree-changed")

    matched_runs = sorted({r["run_id"] for r in matched})
    all_runs = matched + parent_loop_rows
    run_status = {r["run_id"]: r["result"] for r in all_runs if r["mode"] == "run"}
    for mr in sorted({r["run_id"] for r in all_runs}):
        if run_status.get(mr) not in ("pass", "fail"):
            reasons.add("incomplete-run")

    obs_by_kind: dict[str, dict[str, tuple[str, int]]] = {}
    for r in matched:
        if r["mode"] in ("run", "setup"):
            continue
        k = r["kind"]
        cid = r["check_id"]
        if r["mode"] == "in-goal":
            norm = _canonical_check_id(" ".join(cid.split()))
            if norm in parent_pass_dur:
                res, dur = "pass", parent_pass_dur[norm]
            else:
                reasons.add("skipped-check")
                continue
        elif r["result"] == "skip":
            reasons.add("skipped-check")
            continue
        else:
            res, dur = r["result"], r["dur_ms"]
        prev = obs_by_kind.setdefault(k, {}).get(cid)
        obs_by_kind[k][cid] = (
            "fail" if (res == "fail" or (prev is not None and prev[0] == "fail")) else res,
            (prev[1] if prev is not None else 0) + dur,
        )

    covered_kinds = sorted({r["kind"] for r in matched})
    if not covered_kinds:
        reasons.add("missing-result")
    pred_by_kind: dict[str, dict[str, dict]] = {}
    for it in pred["items"]:
        pred_by_kind.setdefault(it["kind"], {})[_canonical_check_id(it["id"])] = it
    for k in covered_kinds:
        if set(pred_by_kind.get(k, {})) != set(obs_by_kind.get(k, {})):
            reasons.add("missing-result")

    oid = "obs-" + _sha(f"{rid}\0{pred['commit']}\0{pred['worktree_fp']}\0{pred['selector_version']}\0{','.join(matched_runs)}")
    invalid_reasons = sorted(reasons)
    valid = not invalid_reasons
    drifted = bool(reasons & {"late-prediction", "tree-changed"})
    total_checks = selected_n = unknown_n = excluded_n = total_ms = excluded_ms = hits = unknown_failures = 0
    failed_checks: list[dict] = []
    misses: list[dict] = []
    quarantined_failures: list[dict] = []
    for k in covered_kinds:
        for cid, (res, dur) in obs_by_kind.get(k, {}).items():
            it = pred_by_kind.get(k, {}).get(cid)
            if valid and it is not None:
                total_checks += 1
                total_ms += dur
                st = it["status"]
                if st == "selected":
                    selected_n += 1
                elif st == "unknown":
                    unknown_n += 1
                else:
                    excluded_n += 1
                    excluded_ms += dur
            if res == "fail":
                if drifted or it is None:
                    quarantined_failures.append({
                        "kind": k,
                        "id": it["id"] if it is not None else cid,
                        "reason": ",".join(invalid_reasons) if invalid_reasons else "unmapped-check",
                        "dur_ms": dur,
                    })
                else:
                    st = it["status"]
                    failed_checks.append({
                        "kind": k,
                        "id": it["id"],
                        "predicted_status": st,
                        "reason_type": it["reason_type"],
                        "dur_ms": dur,
                    })
                    if st == "excluded":
                        mid = "miss-" + _sha(f"{pred['source']}\0{pred['category']}\0{pred['slice']}\0{k}\0{it['id']}\0{pred['selector_version']}")
                        misses.append({
                            "miss_id": mid,
                            "kind": k,
                            "id": it["id"],
                            "reason_type": it["reason_type"],
                            "source": it["source"],
                            "dur_ms": dur,
                            "from_invalid": not valid,
                        })
                    elif valid and st == "selected":
                        hits += 1
                    elif valid and st == "unknown":
                        unknown_failures += 1

    obs = {
        "version": 1,
        "observation_id": oid,
        "run_id": rid,
        "matched_runs": matched_runs,
        "recorded_ms": _now_ms(),
        "commit": pred["commit"],
        "worktree_fp": pred["worktree_fp"],
        "slice": pred["slice"],
        "slice_base": pred.get("slice_base", ""),
        "hop_base": pred.get("hop_base", ""),
        "category": pred["category"],
        "selector_version": pred["selector_version"],
        "source": pred["source"],
        "valid": valid,
        "invalid_reasons": invalid_reasons,
        "kinds": covered_kinds,
        "expected_kinds": sorted(pred_by_kind),
        "total_checks": total_checks,
        "selected_count": selected_n,
        "unknown_count": unknown_n,
        "excluded_count": excluded_n,
        "all_selected": valid and excluded_n == 0,
        "total_ms": total_ms,
        "excluded_ms": excluded_ms,
        "failed_checks": failed_checks,
        "hits": hits,
        "unknown_failures": unknown_failures,
        "misses": misses,
        "quarantined_failures": quarantined_failures,
        "green_run": valid and not failed_checks,
    }
    if not _append_local_obs(root, obs, rid):
        print(f"SHADOW REFUSED: prediction already compared for run {rid}")
        return 2
    for m in misses:
        print(f"SHADOW MISS  miss_id={m['miss_id']}  category={pred['category']}  slice={pred['slice']}  kind={m['kind']}  check={m['id']}  dur_ms={m['dur_ms']}  source={pred['source']}")
    for q in quarantined_failures:
        print(f"SHADOW QUARANTINE  category={pred['category']}  slice={pred['slice']}  kind={q['kind']}  check={q['id']}  reason={q['reason']}  dur_ms={q['dur_ms']}")
    if not valid:
        print(f"SHADOW INVALID  run_id={rid}  reasons={','.join(invalid_reasons)}")
        return 1
    print(
        f"SHADOW OK  obs={oid}  run_id={rid}  category={pred['category']}  slice={pred['slice']}  source={pred['source']}"
        f"  checks={total_checks}  excluded={excluded_n}  hits={hits}  misses={len(misses)}"
        f"  excluded_ms={excluded_ms}  total_ms={total_ms}  all_selected={int(obs['all_selected'])}  green={int(obs['green_run'])}"
    )
    return 0


def _unpromoted_counts(local_rows: list[dict], committed_ids: set[str]) -> tuple[int, int]:
    uv = um = 0
    for r in local_rows:
        if r.get("observation_id") in committed_ids:
            continue
        if r.get("valid"):
            uv += 1
        um += len(r.get("misses", []))
    return uv, um


def cmd_promote(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/shadow.sh promote")
    ap.add_argument("--root", default=".")
    ap.add_argument("--run-id", dest="run_id", default="")
    ap.add_argument("--all", action="store_true")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root)
    local_rows = _read_jsonl(Path(root) / OBS_REL)
    ev_path = Path(root) / EVIDENCE_REL
    head_rows, wt_extra, _ = _read_evidence_checked(root)
    committed_ids = {r["observation_id"] for r in head_rows}
    present_by_id = {r["observation_id"]: r for r in head_rows + wt_extra}
    scoped = [r for r in local_rows if not ns.run_id or r.get("run_id") == ns.run_id]
    promotable = [r for r in scoped if r.get("valid") is True or _valid_negative_evidence(r)]
    skipped_invalid = len(scoped) - len(promotable)
    added = dup = 0
    new_lines: list[str] = []
    for r in promotable:
        oid = r["observation_id"]
        if oid in present_by_id and present_by_id[oid].get("misses") == r.get("misses"):
            dup += 1
            continue
        present_by_id[oid] = r
        new_lines.append(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n")
        added += 1
    if new_lines:
        ev_path.parent.mkdir(parents=True, exist_ok=True)
        with open(ev_path, "a", encoding="utf-8") as fh:
            fh.writelines(new_lines)
    uv, um = _unpromoted_counts(local_rows, set(present_by_id))
    total = len(head_rows) + len(wt_extra) + added
    print(
        f"SHADOW PROMOTE  added={added}  skipped_invalid={skipped_invalid}  already_present={dup}"
        f"  total={total}  unpromoted_valid={uv}  unpromoted_misses={um}  path={EVIDENCE_REL.as_posix()}"
    )
    return 0


def cmd_verify_committed(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/shadow.sh verify-committed")
    ap.add_argument("--root", default=".")
    ap.add_argument("--staged", action="store_true")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root)
    rel = EVIDENCE_REL.as_posix()
    head_p = _git(root, "show", f"HEAD:{rel}")
    head_lines = [l for l in head_p.stdout.splitlines() if l.strip()] if head_p.returncode == 0 else []
    cur_p = _git(root, "show", f":{rel}") if ns.staged else None
    p = Path(root) / EVIDENCE_REL
    cur_text = (
        cur_p.stdout if (cur_p is not None and cur_p.returncode == 0)
        else (p.read_text(encoding="utf-8") if (cur_p is None and p.is_file()) else "")
    )
    cur_lines = [l for l in cur_text.splitlines() if l.strip()]
    if cur_lines[: len(head_lines)] != head_lines:
        print(f"FAIL shadow-evidence append-only: committed rows in {rel} were modified or deleted")
        return 1
    seen_ids: set[str] = set()
    for i, ln in enumerate(cur_lines, 1):
        try:
            obj = json.loads(ln)
        except ValueError:
            print(f"FAIL shadow-evidence invalid JSON at {rel}:{i}")
            return 1
        if not _valid_evidence_row(obj):
            print(f"FAIL shadow-evidence invalid observation at {rel}:{i}")
            return 1
        oid = obj["observation_id"]
        if oid in seen_ids:
            print(f"FAIL shadow-evidence duplicate observation_id {oid} at {rel}:{i}")
            return 1
        seen_ids.add(oid)
    return 0


def _load_resolutions(root: str) -> dict[str, dict]:
    rel = RESOLUTIONS_REL.as_posix()
    p = _git(root, "show", f"HEAD:{rel}")
    if p.returncode != 0:
        return {}
    out: dict[str, dict] = {}
    root_real = os.path.realpath(root)
    for blk in edit_tags.blocks(p.stdout, False):
        for ln in blk.splitlines():
            m = RES_RE.match(ln)
            if not m:
                continue
            mid, cause, test_rel = m.group(1), m.group(2).strip(), m.group(3).strip()
            if not cause or PLACEHOLDER_RE.match(cause):
                continue
            target = os.path.realpath(os.path.join(root_real, test_rel))
            if not target.startswith(root_real + os.sep) or not os.path.isfile(target):
                continue
            c = _git(root, "log", "-1", "--format=%H", "-S", f"miss={mid}", "--", rel).stdout.strip()
            out[mid] = {"miss_id": mid, "cause": cause, "test": test_rel, "commit": c}
    return out


def _is_strict_ancestor(root: str, older: str, newer: str) -> bool:
    if not older or not newer or older == newer:
        return False
    return _git(root, "merge-base", "--is-ancestor", older, newer).returncode == 0


def _median(vals: list[int]) -> int:
    s = sorted(vals)
    m = len(s) // 2
    return s[m] if len(s) % 2 else (s[m - 1] + s[m]) // 2


def cmd_report(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/shadow.sh report")
    ap.add_argument("--root", default=".")
    ap.add_argument("--committed-only", action="store_true")
    ap.add_argument("--source", choices=("all", "real", "seeded"), default="all")
    ap.add_argument("--json", dest="as_json", action="store_true")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root)
    cur_ver = selector_version(root)
    head_rows, wt_extra, ev_errors = _read_evidence_checked(root)
    local_rows = _read_jsonl(Path(root) / OBS_REL)
    committed_ids = {r["observation_id"] for r in head_rows}
    uv, um = _unpromoted_counts(local_rows, committed_ids)

    by_oid: dict[str, dict] = {}
    for r in head_rows:
        by_oid.setdefault(r["observation_id"], r)
    if not ns.committed_only:
        for r in local_rows:
            by_oid.setdefault(r["observation_id"], r)
        for r in wt_extra:
            oid = r["observation_id"]
            if oid in by_oid and (r.get("misses") != by_oid[oid].get("misses") or r.get("quarantined_failures") != by_oid[oid].get("quarantined_failures")):
                ev_errors.append(f"conflicting-working-tree-evidence:{oid}")

    all_rows = list(by_oid.values())
    src_rows = [r for r in all_rows if ns.source == "all" or r.get("source") == ns.source]
    valid_rows = [r for r in src_rows if r.get("valid")]
    invalid_rows = [r for r in all_rows if not r.get("valid")]
    resolutions = _load_resolutions(root)

    # Collect misses from BOTH valid and invalid rows so excluded failures never disappear (F09)
    miss_occ: dict[str, list[tuple[dict, dict]]] = {}
    quarantined_list: list[dict] = []
    for r in src_rows:
        for m in r.get("misses", []):
            miss_occ.setdefault(m["miss_id"], []).append((r, m))
        for q in r.get("quarantined_failures", []):
            quarantined_list.append({
                "observation_id": r["observation_id"],
                "source": r["source"],
                "category": r["category"],
                "slice": r["slice"],
                "kind": q["kind"],
                "id": q["id"],
                "reason": q["reason"],
                "dur_ms": q["dur_ms"],
            })

    open_misses: list[dict] = []
    resolved_misses: list[dict] = []
    open_ids: set[str] = set()
    for mid in sorted(miss_occ):
        occ = miss_occ[mid]
        last_r, last_m = occ[-1]
        res = resolutions.get(mid)
        closed = bool(res) and all(_is_strict_ancestor(root, r["commit"], res["commit"]) for r, _ in occ)
        if closed:
            resolved_misses.append({"miss_id": mid, "cause": res["cause"], "test": res["test"], "commit": res["commit"]})
        else:
            open_ids.add(mid)
            open_misses.append({
                "miss_id": mid,
                "source": last_r["source"],
                "category": last_r["category"],
                "slice": last_r["slice"],
                "kind": last_m["kind"],
                "check": last_m["id"],
                "selector_version": last_r["selector_version"],
                "from_invalid": bool(last_m.get("from_invalid", not last_r.get("valid", True))),
            })

    buckets: dict[tuple[str, str], list[dict]] = {}
    for r in valid_rows:
        buckets.setdefault((r["source"], r["category"]), []).append(r)

    categories: list[dict] = []
    for (src, cat) in sorted(buckets, key=lambda k: (k[0] != "real", k[1])):
        rs = buckets[(src, cat)]
        attempts = len(rs)
        slices = len({r["slice"] for r in rs})
        green_runs = sum(1 for r in rs if r["green_run"])
        failing_runs = attempts - green_runs
        failing_slices = len({r["slice"] for r in rs if not r["green_run"]})
        hits = sum(r["hits"] for r in rs)
        misses = sum(len(r["misses"]) for r in rs)
        cat_mids = {m["miss_id"] for r in rs for m in r["misses"]}
        cat_open = sum(1 for mid in cat_mids if mid in open_ids)
        cat_res = len(cat_mids) - cat_open
        exc_vals = [r["excluded_ms"] for r in rs]
        full_n = sum(1 for r in rs if r["all_selected"])
        cur_n = sum(1 for r in rs if r["selector_version"] == cur_ver)
        acc = "no evidence" if (hits + misses) == 0 else f"{100.0 * hits / (hits + misses):.1f}%"
        categories.append({
            "source": src,
            "category": cat,
            "attempts": attempts,
            "slices": slices,
            "green_runs": green_runs,
            "failing_runs": failing_runs,
            "failing_slices": failing_slices,
            "hits": hits,
            "misses": misses,
            "open_misses": cat_open,
            "resolved_misses": cat_res,
            "excluded_ms_median": _median(exc_vals),
            "excluded_ms_total": sum(exc_vals),
            "full_selected_runs": full_n,
            "full_frac": f"{full_n}/{attempts} ({100.0 * full_n / attempts:.1f}%)",
            "current_ver": cur_n,
            "accuracy": acc,
        })

    inv_reasons = sorted({rsn for r in invalid_rows for rsn in r.get("invalid_reasons", [])})
    real_rows = [r for r in valid_rows if r["source"] == "real"]
    summary = {
        "valid": len(valid_rows),
        "invalid": len(invalid_rows),
        "real_attempts": len(real_rows),
        "real_slices": len({r["slice"] for r in real_rows}),
        "seeded_attempts": len(valid_rows) - len(real_rows),
        "open_misses": len(open_misses),
        "resolved_misses": len(resolved_misses),
        "quarantined_failures": len(quarantined_list),
        "unpromoted_valid": uv,
        "unpromoted_misses": um,
        "selector_version": cur_ver,
    }
    payload = {
        "selector_version": cur_ver,
        "categories": categories,
        "open_misses": open_misses,
        "resolved_misses": resolved_misses,
        "quarantined_failures": quarantined_list,
        "evidence_corrupt": bool(ev_errors),
        "evidence_errors": ev_errors,
        "invalid": {"count": len(invalid_rows), "reasons": inv_reasons},
        "summary": summary,
    }
    if ns.as_json:
        print(json.dumps(payload, indent=2, sort_keys=True))
        return 0
    if not valid_rows and not invalid_rows and not ev_errors:
        print(f"SHADOW empty  selector_version={cur_ver}")
        return 0
    for c in categories:
        print(
            f"CATEGORY  source={c['source']}  category={c['category']}  attempts={c['attempts']}  slices={c['slices']}"
            f"  green_runs={c['green_runs']}  failing_runs={c['failing_runs']}  failing_slices={c['failing_slices']}"
            f"  hits={c['hits']}  misses={c['misses']}  open_misses={c['open_misses']}  resolved_misses={c['resolved_misses']}"
            f"  excluded_ms_median={c['excluded_ms_median']}  full_frac={c['full_frac']}  current_ver={c['current_ver']}"
            f"  accuracy={c['accuracy']}"
        )
    for m in open_misses:
        print(
            f"OPEN_MISS  miss_id={m['miss_id']}  source={m['source']}  category={m['category']}"
            f"  slice={m['slice']}  kind={m['kind']}  check={m['check']}  selector_version={m['selector_version']}"
        )
    for m in resolved_misses:
        print(f"RESOLVED_MISS  miss_id={m['miss_id']}  cause={m['cause']}  test={m['test']}")
    for q in quarantined_list:
        print(f"QUARANTINED_FAILURE  category={q['category']}  slice={q['slice']}  kind={q['kind']}  check={q['id']}  reason={q['reason']}")
    if ev_errors:
        print(f"CORRUPT_EVIDENCE  errors={','.join(ev_errors)}")
    if invalid_rows:
        print(f"INVALID  count={len(invalid_rows)}  reasons={','.join(inv_reasons)}")
    print(
        f"SUMMARY  valid={summary['valid']}  invalid={summary['invalid']}  real_attempts={summary['real_attempts']}"
        f"  real_slices={summary['real_slices']}  seeded_attempts={summary['seeded_attempts']}"
        f"  open_misses={summary['open_misses']}  unpromoted_valid={uv}  unpromoted_misses={um}  selector_version={cur_ver}"
    )
    return 0


COMMANDS = {
    "selector-version": cmd_selector_version,
    "predict": cmd_predict,
    "compare": cmd_compare,
    "promote": cmd_promote,
    "verify-committed": cmd_verify_committed,
    "report": cmd_report,
}


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in COMMANDS:
        print("usage: tests/shadow.sh <predict|compare|promote|report|selector-version|verify-committed> [args...]", file=sys.stderr)
        raise SystemExit(64)
    raise SystemExit(int(COMMANDS[sys.argv[1]](sys.argv[2:])))
