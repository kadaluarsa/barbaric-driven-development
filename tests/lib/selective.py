#!/usr/bin/env python3
"""T153. Human-signed selective acceptance for slice edges (ships OFF; merge/CI/nightly stay full)."""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import statistics
import subprocess
import sys
from pathlib import Path

import shadow_val
import test_select
import val_escalate

SIG_REL = "docs/cascade/selective-acceptance.md"
ALLOWED_COMMIT_FILES = {SIG_REL, "docs/cascade/shadow-resolutions.md"}
VALID_CATEGORIES = {"docs-only", "tests-only", "isolated-product", "multi-module"}
SUSP_REL = ".cascade/selective-suspensions.jsonl"
HIST_REL = ".cascade/selective-history.jsonl"
OBS_REL = ".cascade/shadow/observations.jsonl"
TEL_REL = ".cascade/telemetry.tsv"
EDIT_RE = re.compile(r"<EDIT>(.*?)</EDIT>", re.S)
SIG_LINE_RE = re.compile(
    r"^SELECTIVE_ACCEPT:\s+id=([A-Za-z0-9_.-]+)\s+category=([a-z-]+)\s+evidence_digest=([0-9a-f]{64})\s+expires=(\d{4}-\d{2}-\d{2})$"
)
PLACEHOLDER_RE = re.compile(r"^(?:todo|tbd|\{\{.*\}\})$", re.I)
STRIP_ENV = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR")


def _git(root: str, *args: str) -> subprocess.CompletedProcess:
    env = {k: v for k, v in os.environ.items() if k not in STRIP_ENV}
    return subprocess.run(["git", "-C", root, *args], env=env, capture_output=True, text=True, timeout=30)


def _now_iso() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sha12(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:12]


def parse_signatures(text: str) -> list[dict]:
    outside = EDIT_RE.sub("", text)
    for ln in outside.splitlines():
        if "SELECTIVE_ACCEPT:" in ln:
            raise ValueError("forged-signature: SELECTIVE_ACCEPT outside <EDIT>")
    sigs: list[dict] = []
    seen_ids: set[str] = set()
    for blk in EDIT_RE.findall(text):
        for raw in blk.splitlines():
            s = raw.strip()
            if not s:
                continue
            m = SIG_LINE_RE.match(s)
            if not m:
                raise ValueError(f"forged-signature: malformed SELECTIVE_ACCEPT line: {s[:80]}")
            sid, cat, dig, exp = m.groups()
            if PLACEHOLDER_RE.match(sid) or sid in seen_ids or cat not in VALID_CATEGORIES:
                raise ValueError(f"forged-signature: invalid id or category {sid}/{cat}")
            datetime.date.fromisoformat(exp)
            seen_ids.add(sid)
            sigs.append({"id": sid, "category": cat, "evidence_digest": dig, "expires": exp})
    return sigs


def _raw_sig_lines(text: str) -> list[str]:
    return [ln.strip() for blk in EDIT_RE.findall(text) for ln in blk.splitlines() if ln.strip().startswith("SELECTIVE_ACCEPT:")]


def _hop_at(root: str, rev: str) -> str:
    hop = "NONE"
    for rel in ("docs/cascade/hop-state.md", "docs/cascade/envelope.md"):
        p = _git(root, "show", f"{rev}:{rel}")
        if p.returncode == 0:
            m = re.search(r"^CURRENT_HOP:[ \t]*(\S+)", p.stdout, re.M)
            if m:
                hop = m.group(1).upper()
                break
    return hop


def _check_activation_provenance(root: str, base_rev: str = "") -> str:
    rng = f"{base_rev}..HEAD" if (base_rev and not re.fullmatch(r"0+", base_rev)) else "-n1"
    args = ["log", "--format=%H", rng, "--", SIG_REL] if rng != "-n1" else ["log", "-n", "1", "--format=%H", "--", SIG_REL]
    p = _git(root, *args)
    if p.returncode != 0:
        return "unverified-activation-commit: unable to inspect activation git history"
    commits = [c.strip() for c in p.stdout.splitlines() if c.strip()]
    for sha in commits:
        cur_p = _git(root, "show", f"{sha}:{SIG_REL}")
        if cur_p.returncode != 0:
            continue
        par_p = _git(root, "show", f"{sha}^:{SIG_REL}")
        old_lines = set(_raw_sig_lines(par_p.stdout)) if par_p.returncode == 0 else set()
        new_lines = set(_raw_sig_lines(cur_p.stdout))
        if new_lines - old_lines:
            files_p = _git(root, "diff-tree", "--no-commit-id", "--name-only", "-r", "--root", sha)
            touched = {f.strip() for f in files_p.stdout.splitlines() if f.strip()}
            extra = sorted(touched - ALLOWED_COMMIT_FILES)
            if extra:
                return f"unverified-activation-commit: commit {sha[:7]} mixed {SIG_REL} with {', '.join(extra[:3])}"
            if _hop_at(root, sha) != "NONE":
                return f"unverified-activation-commit: commit {sha[:7]} activated during open hop"
    return ""


def _read_head_sig(root: str) -> tuple[bool, str, str]:
    ls = _git(root, "ls-tree", "HEAD", "--", SIG_REL)
    if ls.returncode != 0 or not ls.stdout.strip():
        return False, "", ""
    mode = ls.stdout.split()[0]
    if mode not in ("100644", "100755"):
        return True, "", "forged-signature: selective-acceptance.md must be a regular file"
    sh = _git(root, "show", f"HEAD:{SIG_REL}")
    return True, sh.stdout if sh.returncode == 0 else "", ""


def _load_suspensions(root: str) -> set[tuple[str, str]]:
    p = Path(root) / SUSP_REL
    if not p.is_file():
        return set()
    return {
        (str(obj.get("category", "")), str(obj.get("signature_id", "")))
        for ln in p.read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()
        for obj in (json.loads(ln),)
    }


def _estimate_saved_ms(root: str, excluded_ids: dict) -> int:
    tel = Path(root) / TEL_REL
    if not tel.is_file():
        return 0
    want = set(excluded_ids.get("enforcement", [])) | set(excluded_ids.get("regress", []))
    by_id: dict[str, list[int]] = {}
    for ln in tel.read_text(encoding="utf-8", errors="replace").splitlines():
        cols = ln.split("\t")
        if len(cols) == 11 and cols[6] in want and cols[8].isdigit():
            by_id.setdefault(cols[6], []).append(int(cols[8]))
    return int(sum(statistics.median(vs) for vs in by_id.values() if vs))


def evaluate(root: str) -> dict:
    root = os.path.abspath(root)
    base_res = {
        "version": 1, "mode": "full", "reasons": [], "category": "unknown",
        "signature_id": "", "selection_digest": "", "evidence_digest": "",
        "selected_count": 0, "excluded_count": 0, "est_saved_ms": 0, "est_saved": "unknown",
        "selected_ids": {"enforcement": [], "regress": []},
        "excluded_ids": {"enforcement": [], "regress": []},
        "unknown_ids": {"enforcement": [], "regress": []},
        "commit": "-", "worktree_fp": "-",
    }
    try:
        present, text, mode_err = _read_head_sig(root)
        if not present:
            base_res["reasons"] = ["no-signature"]
            return base_res
        if mode_err:
            base_res["reasons"] = ["forged-signature"]
            return base_res
        try:
            sigs = parse_signatures(text)
        except ValueError:
            base_res["reasons"] = ["forged-signature"]
            return base_res
        prov_err = _check_activation_provenance(root)
        if prov_err:
            base_res["reasons"] = ["unverified-activation-commit"]
            return base_res
        dec = val_escalate.decide(root)
        base_res.update({
            "category": dec["category"],
            "selection_digest": dec["selection_digest"],
            "evidence_digest": dec["evidence_digest"],
            "selected_count": dec["selected_count"],
            "excluded_count": dec["excluded_count"],
            "selected_ids": dec["selected_ids"],
            "excluded_ids": dec["excluded_ids"],
            "unknown_ids": dec["unknown_ids"],
            "commit": dec["commit"],
            "worktree_fp": dec["worktree_fp"],
        })
        reasons: list[str] = []
        matching = [s for s in sigs if s["category"] == dec["category"]]
        if not matching:
            reasons.append("category-not-signed")
        else:
            sig = matching[-1]
            base_res["signature_id"] = sig["id"]
            expires = datetime.date.fromisoformat(sig["expires"])
            today = datetime.datetime.now(datetime.timezone.utc).date()
            if expires < today:
                reasons.append("signature-expired")
            if not dec["evidence_digest"] or sig["evidence_digest"] != dec["evidence_digest"]:
                reasons.append("stale-evidence-digest")
            if (sig["category"], sig["id"]) in _load_suspensions(root):
                reasons.append("category-suspended")
        if dec["decision"] != "targeted":
            for r in dec["reasons"]:
                if r not in reasons:
                    reasons.append(r)
        if dec["excluded_count"] <= 0 and "nothing-excluded" not in reasons:
            reasons.append("nothing-excluded")
        if reasons:
            base_res["reasons"] = reasons
            return base_res
        saved_ms = _estimate_saved_ms(root, dec["excluded_ids"])
        base_res["mode"] = "targeted"
        base_res["est_saved_ms"] = saved_ms
        base_res["est_saved"] = f"{round(saved_ms / 1000)}s" if saved_ms > 0 else "unknown"
        return base_res
    except (Exception, SystemExit):  # noqa: BLE001
        base_res["reasons"] = ["evaluation-error"]
        return base_res


def cmd_verify(root: str, staged: bool, base_rev: str) -> tuple[int, str]:
    for other in ("docs/cascade/envelope.md", "docs/cascade/hop-state.md"):
        p = _git(root, "show", f":{other}" if staged else f"HEAD:{other}")
        if p.returncode == 0 and "SELECTIVE_ACCEPT:" in p.stdout:
            return 1, f"FAIL selective acceptance: SELECTIVE_ACCEPT is forbidden in {other} (use {SIG_REL})"
    if staged:
        ls = _git(root, "ls-files", "-s", "--", SIG_REL)
        if not ls.stdout.strip():
            return 0, "n/a selective acceptance (off)"
        mode = ls.stdout.split()[0]
        if mode not in ("100644", "100755"):
            return 1, f"FAIL selective acceptance: {SIG_REL} must be a regular file"
        text = _git(root, "show", f":{SIG_REL}").stdout
        try:
            parse_signatures(text)
        except ValueError as exc:
            return 1, f"FAIL selective acceptance: {exc}"
        return 0, "PASS selective acceptance"

    has_head, head_text, mode_err = _read_head_sig(root)
    has_base = False
    if base_rev and not re.fullmatch(r"0+", base_rev):
        chk = _git(root, "rev-parse", "--verify", f"{base_rev}^{{commit}}")
        if chk.returncode != 0:
            return 1, f"FAIL selective acceptance: unresolvable base revision {base_rev}"
        has_base = _git(root, "cat-file", "-e", f"{base_rev}:{SIG_REL}").returncode == 0
    if not has_head and not has_base:
        return 0, "n/a selective acceptance (off)"
    if mode_err:
        return 1, f"FAIL selective acceptance: {mode_err}"
    if has_head:
        try:
            parse_signatures(head_text)
        except ValueError as exc:
            return 1, f"FAIL selective acceptance: {exc}"
        prov_err = _check_activation_provenance(root, base_rev)
        if prov_err:
            return 1, f"FAIL selective acceptance: {prov_err}"
    return 0, "PASS selective acceptance"


def build_enforcement_script(text: str, exc_set: set[str]) -> tuple[str, list[str]]:
    header_end, _, blocks, errors = test_select.parse_enforcement_inventory(text)
    if errors or not blocks:
        return "", errors or ["empty-enforcement-inventory"]
    lines = text.splitlines(True)
    pre = "".join(lines[:header_end]).replace(
        'ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"',
        'ROOT="${_BDD_SEL_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"',
        1,
    )
    out_lines: list[str] = [pre]
    for blk in blocks:
        tids = blk["checks"]
        if tids and all(tid in exc_set for tid in tids):
            for tid in tids:
                out_lines.append(f'echo "NOT_RUN  {tid}  excluded (selective acceptance)"\n')
        else:
            out_lines.append("".join(lines[blk["start"] - 1 : blk["end"]]))
    foot_start = blocks[-1]["end"]
    return "".join(out_lines + lines[foot_start:]), []


def cmd_build_enforcement(root: str, out_path: str) -> int:
    res = evaluate(root)
    if res["mode"] != "targeted":
        return 1
    enf_path = Path(root) / "tests/enforcement.sh"
    script, errors = build_enforcement_script(enf_path.read_text(encoding="utf-8"), set(res["excluded_ids"]["enforcement"]))
    if errors:
        return 1
    p = Path(out_path)
    p.write_text(script, encoding="utf-8")
    p.chmod(0o755)
    return 0


def cmd_selected_regress(root: str) -> int:
    res = evaluate(root)
    if res["mode"] != "targeted":
        return 1
    for cmd in res["excluded_ids"]["regress"]:
        print(cmd)
    return 0


def cmd_record_selection(root: str, slice_name: str) -> int:
    res = evaluate(root)
    if res["mode"] != "targeted":
        return 0
    rec = {
        "category": res["category"],
        "signature_id": res["signature_id"],
        "selection_digest": res["selection_digest"],
        "commit": res["commit"],
        "worktree_fp": res["worktree_fp"],
        "slice": slice_name,
        "selected_ids": res["selected_ids"],
        "excluded_ids": res["excluded_ids"],
        "recorded_at": _now_iso(),
    }
    hp = Path(root) / HIST_REL
    hp.parent.mkdir(parents=True, exist_ok=True)
    with hp.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(rec, sort_keys=True) + "\n")
    return 0


def cmd_check_merge_miss(root: str, enf_log: str, reg_log: str) -> int:
    present, text, mode_err = _read_head_sig(root)
    if not present or mode_err:
        return 0
    try:
        sigs = parse_signatures(text)
    except ValueError:
        return 0
    active_by_id = {s["id"]: s for s in sigs}
    hp = Path(root) / HIST_REL
    if not hp.is_file():
        return 0
    exc_union: dict[tuple[str, str], dict[str, set[str]]] = {}
    for ln in (l for l in hp.read_text(encoding="utf-8", errors="replace").splitlines() if l.strip()):
        obj = json.loads(ln)
        sid = str(obj.get("signature_id", ""))
        cat = str(obj.get("category", ""))
        if sid in active_by_id:
            u = exc_union.setdefault((cat, sid), {"enforcement": set(), "regress": set()})
            ex = obj.get("excluded_ids", {})
            u["enforcement"].update(ex.get("enforcement", []))
            u["regress"].update(ex.get("regress", []))

    failed_enf: set[str] = set()
    if os.path.isfile(enf_log):
        for ln in Path(enf_log).read_text(encoding="utf-8", errors="replace").splitlines():
            m = re.match(r"^FAIL\s+(T\d+)\b", ln)
            if m:
                failed_enf.add(m.group(1))
    failed_reg: set[str] = set()
    if os.path.isfile(reg_log):
        for ln in Path(reg_log).read_text(encoding="utf-8", errors="replace").splitlines():
            if ln.startswith("FAIL  "):
                failed_reg.add(ln[6:].strip())

    head_sha = _git(root, "rev-parse", "HEAD").stdout.strip() or "-"
    sv = shadow_val.selector_version(root)
    now = _now_iso()
    for (cat, sid), ex in sorted(exc_union.items()):
        hits: list[tuple[str, str]] = []
        for cid in sorted(failed_enf & ex["enforcement"]):
            hits.append(("enforcement", cid))
        for cmd in sorted(failed_reg & ex["regress"]):
            hits.append(("regress", cmd))
        if hits:
            misses = [
                {"miss_id": f"M-{_sha12(f'{cat}:{kind}:{cid}')}", "id": cid, "check": cid, "kind": kind, "category": cat}
                for kind, cid in hits
            ]
            obs = {
                "observation_id": f"obs-merge-{_sha12(f'{head_sha}:{sid}:{hits[0][1]}')}",
                "run_id": f"merge-{_sha12(head_sha + now)}",
                "slice": "merge-gate",
                "commit": head_sha,
                "worktree_fp": "0" * 64,
                "selector_version": sv,
                "category": cat,
                "source": "real",
                "valid": True,
                "green_run": False,
                "hits": 0,
                "misses": misses,
                "excluded_ms": 0,
                "all_selected": False,
                "recorded_at": now,
            }
            obs_p = Path(root) / OBS_REL
            obs_p.parent.mkdir(parents=True, exist_ok=True)
            with obs_p.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(obs, sort_keys=True) + "\n")
            susp_p = Path(root) / SUSP_REL
            susp_p.parent.mkdir(parents=True, exist_ok=True)
            with susp_p.open("a", encoding="utf-8") as fh:
                for kind, cid in hits:
                    srec = {"id": f"SUSP-{_sha12(f'{cat}:{sid}:{cid}')}", "category": cat, "signature_id": sid, "check": cid, "kind": kind, "commit": head_sha, "recorded_at": now}
                    fh.write(json.dumps(srec, sort_keys=True) + "\n")
                    print(
                        f"SELECTIVE SUSPENDED  category={cat}  check={cid}  signature={sid}  "
                        "(excluded check failed at merge — full runs restored; run 'bash tests/shadow.sh promote && git commit' to persist durably across clones)"
                    )
    return 0


def cmd_report_ci_miss(root: str, kind: str) -> int:
    present, text, mode_err = _read_head_sig(os.path.abspath(root))
    sigs = parse_signatures(text) if (present and not mode_err) else []
    if sigs:
        cats = ",".join(sorted({s["category"] for s in sigs}))
        print(f"SELECTIVE CI/NIGHTLY MISS DETECTED  kind={kind}  active_categories={cats}")
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="tests/selective.sh")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p_ver = sub.add_parser("verify")
    p_ver.add_argument("--root", default=".")
    p_ver.add_argument("--staged", action="store_true")
    p_ver.add_argument("--base", default="")

    p_ev = sub.add_parser("evaluate")
    p_ev.add_argument("--root", default=".")
    p_ev.add_argument("--json", dest="as_json", action="store_true")
    p_ev.add_argument("--tsv", action="store_true")

    p_be = sub.add_parser("build-enforcement")
    p_be.add_argument("--root", default=".")
    p_be.add_argument("--out", required=True)

    p_sr = sub.add_parser("selected-regress")
    p_sr.add_argument("--root", default=".")

    p_rs = sub.add_parser("record-selection")
    p_rs.add_argument("--root", default=".")
    p_rs.add_argument("--slice", default="-")

    p_cm = sub.add_parser("check-merge-miss")
    p_cm.add_argument("--root", default=".")
    p_cm.add_argument("--enf-log", default="")
    p_cm.add_argument("--reg-log", default="")

    p_rc = sub.add_parser("report-ci-miss")
    p_rc.add_argument("--root", default=".")
    p_rc.add_argument("--kind", required=True)

    ns = ap.parse_args(argv)
    if ns.cmd == "verify":
        rc, msg = cmd_verify(ns.root, ns.staged, ns.base)
        print(msg)
        return rc
    if ns.cmd == "evaluate":
        res = evaluate(ns.root)
        if ns.as_json:
            print(json.dumps(res, indent=2))
        elif ns.tsv:
            print(f"MODE\t{res['mode']}")
            print(f"CAT\t{res['category']}")
            print(f"SIG\t{res['signature_id']}")
            print(f"DIG\t{res['selection_digest']}")
            print(f"SEL\t{res['selected_count']}")
            print(f"EXC\t{res['excluded_count']}")
            print(f"SAVED\t{res['est_saved']}")
            print(f"REASONS\t{','.join(res['reasons'])}")
        else:
            print(f"SELECTIVE  mode={res['mode']}  category={res['category']}  signature={res['signature_id'] or 'none'}  reasons={','.join(res['reasons']) or 'none'}")
        return 0
    if ns.cmd == "build-enforcement":
        return cmd_build_enforcement(ns.root, ns.out)
    if ns.cmd == "selected-regress":
        return cmd_selected_regress(ns.root)
    if ns.cmd == "record-selection":
        return cmd_record_selection(ns.root, ns.slice)
    if ns.cmd == "check-merge-miss":
        return cmd_check_merge_miss(ns.root, ns.enf_log, ns.reg_log)
    return cmd_report_ci_miss(ns.root, ns.kind)


if __name__ == "__main__":
    raise SystemExit(int(main(sys.argv[1:])))
