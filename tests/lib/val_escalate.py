#!/usr/bin/env python3
"""T152. Canonical read-only advisory validation escalation decision function."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

SHARED_PREFIXES = (".githooks/", ".claude/hooks/", "tests/lib/")
SHARED_EXACT = {
    "tests/loop.sh", "tests/enforcement.sh", "tests/regress.sh", "tests/barbar.sh",
    "tests/mutants.sh", "tests/oracle.sh", "tests/switch.sh", "tests/critique.sh",
    "tests/diverge.sh", "tests/discovery.sh", "tests/audit.sh", "tests/lint.sh", "tests/goal.sh",
}
SELECTOR_PATHS = {
    "tests/lib/test_select.py", "tests/lib/select_deps.json", "tests/select.sh",
    "tests/lib/affected.py", "tests/lib/discovery.py", "tests/lib/laws.py",
    "tests/lib/shadow_val.py", "tests/shadow.sh", "tests/lib/val_escalate.py", "tests/val_escalate.sh",
}
LAW_CI_PREFIXES = ("docs/cascade/laws/", "tests/inv/", ".github/")
LAW_CI_EXACT = {
    "docs/cascade/envelope.md", "docs/cascade/regress.md", "AGENTS.md",
    "install.sh", "tests/dsharp_strength.sh", "tests/retirements.sh", "tests/pr_laws.sh",
}
DOC_FILES = {".gitignore", "README.md", "CHANGELOG.md", "USAGE.md", "AGENTS.md", "CLAUDE.md", "CONTROL-LINE.md", "LICENSE"}
CAT_SHARED_PREFIXES = (".githooks/", ".claude/hooks/", "tests/lib/", ".github/", "docs/cascade/laws/")
CAT_SHARED_EXACT = {"tests/loop.sh", "tests/enforcement.sh", "tests/regress.sh", "tests/barbar.sh", "install.sh", "docs/cascade/envelope.md"}
STRIP_ENV = ("CASCADE_HOPSTATE", "CASCADE_ENVELOPE", "CASCADE_GATE_HOP", "CASCADE_GATE_ROOT")
EV_REL = "docs/cascade/shadow-evidence.jsonl"
EV_KEYS = ("observation_id", "category", "source", "selector_version", "commit", "misses")
PATH_RE = re.compile(r"[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+")


def _clean_env() -> dict[str, str]:
    e = os.environ.copy()
    for k in STRIP_ENV:
        e.pop(k, None)
    return e


def _rem(deadline: float) -> float:
    return max(0.05, deadline - time.monotonic())


def _run(cmd: list[str], cwd: str, deadline: float) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=cwd, env=_clean_env(), capture_output=True, text=True, timeout=_rem(deadline))


def _git(root: str, deadline: float, *args: str) -> subprocess.CompletedProcess:
    return _run(["git", "-C", root, *args], root, deadline)


def _classify_category(changed: set[str], unproven: str) -> str:
    if unproven or not changed:
        return "unknown"
    if any(p.startswith(CAT_SHARED_PREFIXES) or p in CAT_SHARED_EXACT for p in changed):
        return "shared-infra"
    non_doc = [p for p in changed if not (p.startswith(("docs/", ".cascade/")) or p in DOC_FILES)]
    if not non_doc:
        return "docs-only"
    if all(p.startswith(("tests/", "evals/")) for p in non_doc):
        return "tests-only"
    return "isolated-product" if len({p.split("/", 1)[0] for p in non_doc}) == 1 else "multi-module"


def _resolve_bases(root: str, deadline: float) -> tuple[str, str, str]:
    if _git(root, deadline, "rev-parse", "--is-shallow-repository").stdout.strip() == "true":
        return "", "", "shallow repository"
    hop_file = next((Path(root) / rel for rel in ("docs/cascade/hop-state.md", "docs/cascade/envelope.md") if (Path(root) / rel).is_file()), None)
    hop_m = re.search(r"^CURRENT_HOP:[ \t]*(\S+)", hop_file.read_text(encoding="utf-8", errors="replace"), re.M) if hop_file else None
    if not hop_m or hop_m.group(1).upper() not in ("GENERATE", "EXECUTE"):
        return "", "", "no open hop"
    code = (
        "import json, sys\n"
        "sys.path.insert(0, sys.argv[1])\n"
        "import affected\n"
        "sb, swhy = affected.slice_base(sys.argv[2])\n"
        "hb, hwhy = affected.hop_base(sys.argv[2])\n"
        "print(json.dumps([sb or '', hb or '', swhy or hwhy or '']))\n"
    )
    p = _run([sys.executable, "-B", "-c", code, str(Path(root) / "tests/lib"), root], root, deadline)
    if p.returncode != 0:
        return "", "", "unable to resolve slice base"
    sb, hb, why = json.loads(p.stdout)
    return sb, hb, why


def _diff_paths(root: str, base_sha: str, deadline: float) -> tuple[set[str], str]:
    p = _git(root, deadline, "diff", "--name-status", "-M", "-z", base_sha)
    if p.returncode != 0:
        return set(), "git diff failed"
    toks = [t for t in p.stdout.split("\0") if t]
    paths: set[str] = set()
    i = 0
    while i < len(toks):
        st = toks[i]
        if st.startswith(("R", "C")) and i + 2 < len(toks):
            paths.update((toks[i + 1], toks[i + 2]))
            i += 3
        elif i + 1 < len(toks):
            paths.add(toks[i + 1])
            i += 2
        else:
            break
    u = _git(root, deadline, "ls-files", "--others", "--exclude-standard", "-z")
    paths.update(t for t in u.stdout.split("\0") if t)
    return paths, ""


def _run_selector(root: str, base_sha: str, deadline: float) -> tuple[bool, bool, str, list[str], list[dict]]:
    cmd = [sys.executable, "-B", str(Path(root) / "tests/lib/test_select.py"), "--root", root] + (["--base", base_sha] if base_sha else [])
    try:
        p = _run(cmd, root, deadline)
    except subprocess.TimeoutExpired:
        return False, True, "full", [], []
    if p.returncode != 0:
        return False, False, "full", [], []
    mode = "full"
    unmapped: list[str] = []
    items: list[dict] = []
    for ln in p.stdout.splitlines():
        if ln.startswith("SELECT "):
            m = re.search(r"mode=(\S+)", ln)
            if m:
                mode = m.group(1)
        elif ln.startswith("UNMAPPED "):
            unmapped.append(ln.split(None, 1)[1].strip())
        elif ln.startswith("ITEM "):
            m = re.match(
                r"^ITEM\s+(.+?)\s+kind=(enforcement|regress)\s+status=(selected|excluded|unknown)\s+reason_type=(\S+)\s+source=(\S+)\s+reason=",
                ln,
            )
            if m:
                items.append({"id": m.group(1), "kind": m.group(2), "status": m.group(3), "reason_type": m.group(4), "source": m.group(5)})
    return True, False, mode, unmapped, items


def _parse_evidence_text(text: str) -> tuple[list[dict], bool]:
    rows: list[dict] = []
    for ln in text.splitlines():
        if not ln.strip():
            continue
        try:
            obj = json.loads(ln)
        except ValueError:
            return [], True
        if not isinstance(obj, dict) or obj.get("valid") is not True or any(k not in obj for k in EV_KEYS):
            return [], True
        rows.append(obj)
    return rows, False


def _load_evidence(root: str, deadline: float) -> tuple[list[dict], str, bool]:
    hp = _git(root, deadline, "show", f"HEAD:{EV_REL}")
    head_text = hp.stdout if hp.returncode == 0 else ""
    ev_digest = hashlib.sha256(head_text.encode("utf-8")).hexdigest() if head_text else ""
    head_rows, head_corrupt = _parse_evidence_text(head_text)
    wt_path = Path(root) / EV_REL
    wt_corrupt = _parse_evidence_text(wt_path.read_text(encoding="utf-8", errors="replace"))[1] if wt_path.is_file() else False
    return head_rows, ev_digest, (head_corrupt or wt_corrupt)


def _planned_paths(root: str, slice_base: str, deadline: float) -> set[str]:
    if not slice_base:
        return set()
    hop_txt = _git(root, deadline, "show", f"{slice_base}:docs/cascade/hop-state.md").stdout
    if not hop_txt:
        hop_txt = _git(root, deadline, "show", f"{slice_base}:docs/cascade/envelope.md").stdout
    st_m = re.search(r"^CURRENT_STAGE:[ \t]*(\S+)", hop_txt, re.M)
    sl_m = re.search(r"^CURRENT_SLICE:[ \t]*(\S+)", hop_txt, re.M)
    if not st_m or not sl_m:
        return set()
    plan_txt = _git(root, deadline, "show", f"{slice_base}:docs/cascade/plans/{st_m.group(1)}-{sl_m.group(1)}.md").stdout
    if not plan_txt:
        return set()
    m = re.search(r"^## In scope this execute\b(.*?)(?=^## |\Z)", plan_txt, re.M | re.S)
    sec = m.group(1) if m else plan_txt
    return set(re.findall(r"`([A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)`", sec))


def _check_shared_enforcement(changed: set[str]) -> list[tuple[str, str]]:
    hits = sorted(p for p in changed if p.startswith(SHARED_PREFIXES) or p in SHARED_EXACT)
    return [("shared-enforcement-changed", f"shared enforcement/gate files changed: {', '.join(hits[:5])}")] if hits else []


def _check_selector_changed(changed: set[str]) -> list[tuple[str, str]]:
    hits = sorted(p for p in changed if p in SELECTOR_PATHS)
    return [("selector-changed", f"selector or dependency records changed: {', '.join(hits[:5])}")] if hits else []


def _check_unproven_scope(unproven: str, sel_ok: bool, sel_mode: str, unmapped: list[str], items: list[dict], sel_timeout: bool) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    if sel_timeout:
        out.append(("selector-timeout", "test_select.py exceeded evaluation deadline"))
    if unproven:
        out.append(("unproven-scope", f"diff scope unproven: {unproven}"))
    elif not sel_ok or sel_mode == "full" or not items:
        out.append(("unproven-scope", "selector failed, returned full mode, or found no items"))
    elif unmapped:
        out.append(("unproven-scope", f"unmapped changed file(s): {', '.join(unmapped[:5])}"))
    elif any(it["status"] == "unknown" for it in items):
        unk = [it["id"] for it in items if it["status"] == "unknown"]
        out.append(("unproven-scope", f"unknown selection status on {', '.join(unk[:5])}"))
    return out


def _check_law_ci_install(changed: set[str]) -> list[tuple[str, str]]:
    hits = sorted(p for p in changed if p.startswith(LAW_CI_PREFIXES) or p in LAW_CI_EXACT)
    return [("law-ci-install-changed", f"law, envelope, regress, CI, or install files changed: {', '.join(hits[:5])}")] if hits else []


def _check_category_open_miss(category: str, open_misses: list[dict]) -> list[tuple[str, str]]:
    hits = [m for m in open_misses if m.get("category") == category]
    return [("category-open-miss", f"open miss(es) for {category}: {', '.join(m['check'] for m in hits[:5])}")] if hits else []


def _check_evidence_current(category: str, cur_ver: str, head_obs: list[dict], corrupt_ev: bool) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    if corrupt_ev:
        out.append(("corrupt-evidence", f"corrupt or invalid JSONL in {EV_REL}"))
    if corrupt_ev or cur_ver == "unknown":
        out.append(("evidence-stale-or-absent", "evidence corrupt or selector_version unknown"))
        return out
    matching = [
        r for r in head_obs
        if r.get("category") == category and r.get("source") == "real" and r.get("selector_version") == cur_ver
        and not r.get("green_run", False) and (int(r.get("hits", 0)) + len(r.get("misses", []))) > 0
    ]
    if not matching:
        out.append(("evidence-stale-or-absent", f"no committed real failing evidence for {category} at selector_version {cur_ver}"))
    return out


def _live_failures(root: str, commit: str, fp: str, sel_ids: set[str]) -> list[dict]:
    tel = Path(root) / ".cascade/telemetry.tsv"
    if not tel.is_file():
        return []
    rows = [ln.split("\t") for ln in tel.read_text(encoding="utf-8", errors="replace").splitlines() if len(ln.split("\t")) == 11]
    cur = [r for r in rows if r[2] in ("enforcement", "regress") and r[3] == commit and r[4] == fp]
    if not cur:
        return []
    latest_run = cur[-1][1]
    run_rows = [r for r in cur if r[1] == latest_run]
    failed = [r for r in run_rows if r[9] not in ("run", "setup") and r[7] == "fail" and r[6] in sel_ids]
    if not failed:
        return []
    parent_id = run_rows[0][10]
    run_start_s = min(int(r[0]) for r in run_rows) / 1000.0 - 1.0
    loop_logs = sorted((Path(root) / ".cascade/loop").glob("*.log")) if parent_id != "-" else []
    out: list[dict] = []
    for r in failed:
        cid = r[6]
        found_paths: list[str] = []
        for lp in loop_logs:
            if lp.stat().st_mtime < run_start_s:
                continue
            txt = lp.read_text(encoding="utf-8", errors="replace")
            if f"FAIL  {cid}" not in txt:
                continue
            for m in PATH_RE.findall(txt):
                if (Path(root) / m).is_file():
                    found_paths.append(m)
        out.append({"id": cid, "kind": r[2], "failure_paths": sorted(set(found_paths))})
    return out


def _check_out_of_scope_failure(
    root: str,
    changed: set[str],
    planned: set[str],
    items: list[dict],
    failed_checks: list[dict] | None,
    failures_json: str,
    commit: str,
    fp: str,
) -> list[tuple[str, str]]:
    sel_ids = {it["id"] for it in items if it["status"] in ("selected", "unknown")}
    failures: list[dict] = list(failed_checks or [])
    if failures_json:
        try:
            loaded = json.loads(Path(failures_json).read_text(encoding="utf-8"))
            if not isinstance(loaded, list):
                return [("out-of-scope-failure", "failures JSON must be a list"), ("internal-error", "malformed failures JSON")]
            failures.extend(loaded)
        except (OSError, ValueError) as exc:
            return [("out-of-scope-failure", f"unreadable failures JSON: {exc}"), ("internal-error", f"failures JSON error: {exc}")]
    failures.extend(_live_failures(root, commit, fp, sel_ids))
    allowed = planned | changed
    for f in failures:
        if not isinstance(f, dict) or f.get("id") not in sel_ids:
            continue
        fpaths = f.get("failure_paths")
        if not isinstance(fpaths, list) or not fpaths:
            return [("out-of-scope-failure", f"selected check {f.get('id')} failed with no attributable in-scope path")]
        outside = [p for p in fpaths if isinstance(p, str) and p not in allowed]
        if outside:
            return [("out-of-scope-failure", f"selected check {f.get('id')} failed outside planned/diff scope: {', '.join(outside[:5])}")]
    return []


def decide(
    root: str,
    *,
    base: str = "",
    force_full: bool = False,
    failed_checks: list[dict] | None = None,
    failures_json: str = "",
    select_timeout: float = 20.0,
) -> dict:
    root = os.path.abspath(root)
    deadline = time.monotonic() + max(0.05, float(select_timeout))
    reasons: list[str] = []
    details: list[dict[str, str]] = []

    def add(pairs: list[tuple[str, str]]) -> None:
        for code, detail in pairs:
            if code not in reasons:
                reasons.append(code)
            details.append({"code": code, "detail": detail})

    if force_full or os.environ.get("BDD_FORCE_FULL") == "1":
        add([("forced-full", "explicit full validation requested via --full or BDD_FORCE_FULL=1")])

    commit = "-"
    fp = "-"
    slice_base = ""
    hop_base = ""
    unproven = ""
    changed: set[str] = set()
    sel_ok = False
    sel_timeout = False
    sel_mode = "full"
    unmapped: list[str] = []
    items: list[dict] = []
    category = "unknown"
    cur_ver = "unknown"
    head_obs: list[dict] = []
    ev_digest = ""
    corrupt_ev = False
    open_misses: list[dict] = []
    planned: set[str] = set()

    try:
        commit = _git(root, deadline, "rev-parse", "HEAD").stdout.strip() or "-"
        fp = _run(["bash", "-c", '. "$1/tests/lib/cascade.sh" && cascade_worktree_sha "$1"', "_", root], root, deadline).stdout.strip() or "-"
        slice_base, hop_base, unproven = _resolve_bases(root, deadline)
        if slice_base and not unproven:
            changed, unproven = _diff_paths(root, slice_base, deadline)
        if base:
            if _git(root, deadline, "rev-parse", "--verify", f"{base}^{{commit}}").returncode != 0:
                unproven = unproven or "invalid explicit base"
            else:
                extra_ch, extra_err = _diff_paths(root, base, deadline)
                changed |= extra_ch
                if extra_err and not unproven:
                    unproven = extra_err
        category = _classify_category(changed, unproven)
        planned = _planned_paths(root, slice_base, deadline)
        sel_ok, sel_timeout, sel_mode, unmapped, items = _run_selector(root, slice_base, deadline)
    except KeyboardInterrupt:
        raise
    except subprocess.TimeoutExpired:
        sel_timeout = True
        add([("evaluation-timeout", "evaluation exceeded timeout deadline")])
    except BaseException as exc:  # noqa: BLE001
        add([("internal-error", f"diff/selector step failed: {exc}")])

    try:
        head_obs, ev_digest, corrupt_ev = _load_evidence(root, deadline)
    except KeyboardInterrupt:
        raise
    except BaseException as exc:  # noqa: BLE001
        corrupt_ev = True
        add([("internal-error", f"evidence read failed: {exc}")])

    try:
        sh_py = str(Path(root) / "tests/lib/shadow_val.py")
        vp = _run([sys.executable, "-B", sh_py, "selector-version", "--root", root], root, deadline)
        rp = _run([sys.executable, "-B", sh_py, "report", "--root", root, "--json"], root, deadline)
        if vp.returncode != 0 or rp.returncode != 0:
            add([("internal-error", f"shadow_val.py exited non-zero (ver={vp.returncode}, rep={rp.returncode})")])
        else:
            cur_ver = vp.stdout.strip() or "unknown"
            rep = json.loads(rp.stdout)
            open_misses = list(rep.get("open_misses", []))
    except KeyboardInterrupt:
        raise
    except subprocess.TimeoutExpired:
        add([("evaluation-timeout", "shadow_val.py exceeded evaluation deadline")])
    except BaseException as exc:  # noqa: BLE001
        add([("internal-error", f"shadow_val.py failed: {exc}")])

    # Seven independent single-line condition dispatches (C10 red-twin interface; never short-circuit)
    try:
        add(_check_shared_enforcement(changed))
        add(_check_selector_changed(changed))
        add(_check_unproven_scope(unproven, sel_ok, sel_mode, unmapped, items, sel_timeout))
        add(_check_law_ci_install(changed))
        add(_check_category_open_miss(category, open_misses))
        add(_check_evidence_current(category, cur_ver, head_obs, corrupt_ev))
        add(_check_out_of_scope_failure(root, changed, planned, items, failed_checks, failures_json, commit, fp))
    except KeyboardInterrupt:
        raise
    except BaseException as exc:  # noqa: BLE001
        add([("internal-error", f"condition check failed: {exc}")])

    sel_ids = {"enforcement": [], "regress": []}
    exc_ids = {"enforcement": [], "regress": []}
    unk_ids = {"enforcement": [], "regress": []}
    for it in items:
        bucket = sel_ids if it["status"] == "selected" else (exc_ids if it["status"] == "excluded" else unk_ids)
        bucket[it["kind"]].append(it["id"])
    sel_digest = hashlib.sha256(
        json.dumps({"commit": commit, "worktree_fp": fp, "selector_version": cur_ver, "items": items}, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    return {
        "version": 1,
        "decision": "full" if reasons else "targeted",
        "reasons": reasons,
        "details": details,
        "category": category,
        "selector_version": cur_ver,
        "commit": commit,
        "worktree_fp": fp,
        "base": slice_base[:12] if slice_base else "-",
        "slice_base": slice_base,
        "hop_base": hop_base,
        "selected_count": sum(len(v) for v in sel_ids.values()),
        "excluded_count": sum(len(v) for v in exc_ids.values()),
        "unknown_count": sum(len(v) for v in unk_ids.values()),
        "selected_ids": sel_ids,
        "excluded_ids": exc_ids,
        "unknown_ids": unk_ids,
        "selection_digest": sel_digest,
        "evidence_digest": ev_digest,
    }


class _Parser(argparse.ArgumentParser):
    def error(self, message: str) -> None:
        self.print_usage(sys.stderr)
        print(f"{self.prog}: error: {message}", file=sys.stderr)
        raise SystemExit(64)


def main(argv: list[str]) -> int:
    ap = _Parser(prog="tests/val_escalate.sh")
    ap.add_argument("--root", default=".")
    ap.add_argument("--base", default="")
    ap.add_argument("--full", action="store_true")
    ap.add_argument("--failures-json", dest="failures_json", default="")
    ap.add_argument("--timeout", type=float, default=20.0)
    ap.add_argument("--json", dest="as_json", action="store_true")
    ns = ap.parse_args(argv)
    res = decide(ns.root, base=ns.base, force_full=ns.full, failures_json=ns.failures_json, select_timeout=ns.timeout)
    if ns.as_json:
        print(json.dumps(res, indent=2, sort_keys=True))
    else:
        rstr = ",".join(res["reasons"]) if res["reasons"] else "none"
        print(f"ESCALATE  decision={res['decision']}  category={res['category']}  selector_version={res['selector_version']}  base={res['base']}  reasons={rstr}")
        for d in res["details"]:
            print(f"REASON  {d['code']}  {d['detail']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(int(main(sys.argv[1:])))
