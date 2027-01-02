#!/usr/bin/env python3
"""T152/T155. Canonical standalone read-only advisory validation escalation decision function."""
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
INERT_DOC_FILES = {"LICENSE"}
HOP_BOOKKEEPING = {
    "docs/cascade/goal.md",
    "docs/cascade/hop-state.md",
    "docs/cascade/shadow-evidence.jsonl",
    "docs/cascade/shadow-resolutions.md",
}
SHARED_SEGMENTS = {"common", "shared", "core", "base", "util", "utils", "infra", "lib"}
CAT_SHARED_PREFIXES = (".githooks/", ".claude/hooks/", "tests/lib/", ".github/", "docs/cascade/laws/")
CAT_SHARED_EXACT = {"tests/loop.sh", "tests/enforcement.sh", "tests/regress.sh", "tests/barbar.sh", "install.sh", "docs/cascade/envelope.md"}
STRIP_ENV = ("CASCADE_HOPSTATE", "CASCADE_ENVELOPE", "CASCADE_GATE_HOP", "CASCADE_GATE_ROOT")
EV_REL = "docs/cascade/shadow-evidence.jsonl"
EV_KEYS = ("observation_id", "category", "source", "selector_version", "commit", "misses")
PATH_RE = re.compile(r"[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+")
MIN_EVIDENCE_SLICES = 10
PAYLOAD_DIGEST_KEYS = (
    "version", "base", "diff_fp", "mode", "unproven", "category",
    "changed", "unmapped", "enforcement_blocks", "items", "summary",
)


def _canonical_check_id(val: str) -> str:
    s = re.sub(r"[\t\r\n]+", " ", val).strip()
    return f"{s[:176]}#sha256:{hashlib.sha256(s.encode('utf-8')).hexdigest()[:16]}" if len(s) > 200 else (s or "-")


def _run(cmd: list[str], cwd: str, deadline: float, *, text: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(
        cmd,
        cwd=cwd,
        env={k: v for k, v in os.environ.items() if k not in STRIP_ENV},
        capture_output=True,
        text=text,
        timeout=max(0.05, deadline - time.monotonic()),
    )


def _git(root: str, deadline: float, *args: str) -> subprocess.CompletedProcess:
    return _run(["git", "-C", root, *args], root, deadline)


def _is_inert_doc(path: str) -> bool:
    return path in INERT_DOC_FILES or (path.startswith("docs/") and not path.startswith("docs/cascade/"))


def _owner_key(path: str) -> str:
    return os.path.dirname(path) if path.count("/") >= 2 else (path.split("/", 1)[0] if "/" in path else path)


def _gradle_modules(root: str) -> dict[str, str]:
    mods: dict[str, str] = {}
    for name in ("settings.gradle.kts", "settings.gradle"):
        p = Path(root) / name
        if p.is_file():
            txt = p.read_text(encoding="utf-8", errors="replace")
            for m in re.finditer(r'["\'](:[A-Za-z0-9_:-]+)["\']', txt):
                mod = m.group(1)
                mods[mod] = mod.lstrip(":").replace(":", "/")
            break
    return mods


def _gradle_owner(path: str, mods: dict[str, str]) -> str | None:
    best: tuple[int, str] | None = None
    for mod, mdir in mods.items():
        if path == mdir or path.startswith(mdir + "/"):
            if best is None or len(mdir) > best[0]:
                best = (len(mdir), mod)
    return best[1] if best else None


def _classify_category(root: str, changed: set[str], unproven: str) -> str:
    if unproven or not changed:
        return "unknown"
    if any(p.startswith(CAT_SHARED_PREFIXES) or p in CAT_SHARED_EXACT for p in changed):
        return "shared-infra"
    non_doc = [p for p in changed if not _is_inert_doc(p)]
    if not non_doc:
        return "docs-only"
    eff = [p for p in non_doc if p not in HOP_BOOKKEEPING] or non_doc
    if all(p.startswith(("tests/", "evals/")) for p in eff):
        return "tests-only"
    prod = [p for p in eff if not p.startswith(("tests/", "evals/"))]
    tests = [p for p in eff if p.startswith(("tests/", "evals/"))]
    if any(p.startswith(("docs/cascade/", ".cascade/")) or "/" not in p or any(s in SHARED_SEGMENTS for s in p.split("/")[:-1]) for p in prod):
        return "multi-module"
    if (Path(root) / "settings.gradle").is_file() or (Path(root) / "settings.gradle.kts").is_file():
        mods = _gradle_modules(root)
        owners: set[str] = set()
        for p in eff:
            ow = _gradle_owner(p, mods)
            if ow is None:
                return "multi-module"
            owners.add(ow)
        return "isolated-product" if len(owners) == 1 else "multi-module"
    prod_owners = {_owner_key(p) for p in prod}
    if len(prod_owners) != 1:
        return "multi-module"
    if tests:
        leaf = next(iter(prod_owners)).split("/")[-1]
        allowed = {t.lower() for t in ({leaf} | {Path(p).stem for p in prod}) if len(t) >= 2}
        for tp in tests:
            if not (set(re.split(r"[/._-]+", tp.lower())) & allowed):
                return "multi-module"
    return "isolated-product"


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
        if st[:1] in "RC":
            paths.update((toks[i + 1], toks[i + 2]))
            i += 3
        else:
            paths.add(toks[i + 1])
            i += 2
    u = _git(root, deadline, "ls-files", "--others", "--exclude-standard", "-z")
    if u.returncode != 0:
        return set(), "git ls-files failed"
    paths.update(t for t in u.stdout.split("\0") if t)
    return paths, ""


def _compute_diff_fp(root: str, primary_base: str, extra_base: str, deadline: float) -> tuple[str, str]:
    if not primary_base:
        return "", ""
    h = hashlib.sha256()
    for b in [b for b in (primary_base, extra_base) if b]:
        # Fingerprint Git's raw bytes, including CRLF and non-UTF-8 content.
        p = _run(["git", "-C", root, "diff", "--no-ext-diff", b], root, deadline, text=False)
        if p.returncode != 0:
            return "", "git diff failed"
        h.update(b"\0" + p.stdout)
    u = _git(root, deadline, "ls-files", "--others", "--exclude-standard", "-z")
    if u.returncode != 0:
        return "", "git ls-files failed"
    h.update(b"".join(
        b"\0UNT\0" + rel.encode("utf-8", errors="replace") + b"\0" + ((Path(root) / rel).read_bytes() if (Path(root) / rel).is_file() else b"")
        for rel in sorted(t for t in u.stdout.split("\0") if t)
    ))
    return h.hexdigest(), ""


def _live_inventory(root: str) -> tuple[set[tuple[str, str]], list[dict], bool]:
    enf_p, reg_p = Path(root) / "tests/enforcement.sh", Path(root) / "docs/cascade/regress.md"
    enf_txt = enf_p.read_text(encoding="utf-8", errors="replace") if enf_p.is_file() else ""
    reg_txt = reg_p.read_text(encoding="utf-8", errors="replace") if reg_p.is_file() else ""
    lines = enf_txt.splitlines()
    hdrs = [i + 1 for i, l in enumerate(lines) if re.match(r"^# ---- T\d+", l)]
    foot = next((i + 1 for i, l in enumerate(lines) if l.startswith('if [[ "$fail" -ne 0 ]]')), len(lines) + 1)
    t_calls = [(i + 1, m.group(1)) for i, l in enumerate(lines) for m in [re.match(r"^\s*t\s+(T\d+)\s+", l)] if m]
    blocks: list[dict] = []
    owned: set[str] = set()
    for bi, st in enumerate(hdrs):
        en = (hdrs[bi + 1] - 1) if bi + 1 < len(hdrs) else (foot - 1)
        mems = [tid for tln, tid in t_calls if st <= tln <= en and tid not in owned and not owned.add(tid)]
        blocks.append({"header_line": st, "start": st, "end": en, "checks": mems})
    bad = bool(t_calls and not hdrs) or any(hdrs and (tln < hdrs[0] or tln >= foot) for tln, _ in t_calls) or any(not b["checks"] for b in blocks)
    keys = {("enforcement", tid) for tid in owned}
    for ln in reg_txt.splitlines():
        if ln.startswith("REGRESS:") and ln[8:].strip():
            keys.add(("regress", ln[8:].strip()))
    return keys, blocks, bad


def _reconcile_selector_json(
    root: str,
    obj: object,
    base_sha: str,
    changed: set[str],
    category: str,
    diff_fp: str,
) -> tuple[bool, str, list[str], list[dict]]:
    if not isinstance(obj, dict) or obj.get("version") != 1:
        return False, "full", [], []
    mode, unproven = obj.get("mode"), obj.get("unproven")
    if mode not in ("diff", "full") or not isinstance(unproven, str) or (mode == "full") != bool(unproven):
        return False, "full", [], []
    if not all(isinstance(obj.get(k), list) for k in ("changed", "unmapped", "enforcement_blocks", "items")) or not isinstance(obj.get("summary"), dict):
        return False, "full", [], []
    if any(k not in obj for k in PAYLOAD_DIGEST_KEYS):
        return False, "full", [], []
    want_dig = hashlib.sha256(json.dumps({k: obj[k] for k in PAYLOAD_DIGEST_KEYS}, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()
    if obj.get("payload_digest") != want_dig:
        return False, "full", [], []
    if mode == "diff":
        if obj.get("category") != category or set(obj["changed"]) != changed or obj.get("diff_fp") != diff_fp:
            return False, "full", [], []
        if base_sha and obj.get("base") != base_sha[:12]:
            return False, "full", [], []
    live_keys, live_blocks, inv_bad = _live_inventory(root)
    if inv_bad or obj["enforcement_blocks"] != live_blocks:
        return False, "full", [], []
    seen: set[tuple[str, str]] = set()
    items: list[dict] = []
    counts = {"selected": 0, "excluded": 0, "unknown": 0}
    for it in obj["items"]:
        if not isinstance(it, dict) or it.get("kind") not in ("enforcement", "regress") or it.get("status") not in counts:
            return False, "full", [], []
        iid, kind, st, rt, src = it.get("id"), it["kind"], it["status"], it.get("reason_type"), it.get("source")
        if not all(isinstance(v, str) and v for v in (iid, rt, src)) or (kind, iid) in seen:
            return False, "full", [], []
        seen.add((kind, iid))
        counts[st] += 1
        items.append({"id": iid, "kind": kind, "status": st, "reason_type": rt, "source": src})
    want_sum = {"total": len(items), "selected": counts["selected"], "excluded": counts["excluded"], "unknown": counts["unknown"], "effective": counts["selected"] + counts["unknown"]}
    if seen != live_keys or obj["summary"] != want_sum:
        return False, "full", [], []
    return True, mode, [str(u) for u in obj["unmapped"]], items


def _run_selector(
    root: str,
    base_sha: str,
    extra_base: str,
    changed: set[str],
    category: str,
    diff_fp: str,
    deadline: float,
) -> tuple[bool, bool, str, list[str], list[dict]]:
    cmd = [sys.executable, "-B", str(Path(root) / "tests/lib/test_select.py"), "--root", root, "--json"]
    if base_sha:
        cmd.extend(["--base", base_sha])
    if extra_base:
        cmd.extend(["--extra-base", extra_base])
    try:
        p = _run(cmd, root, deadline)
    except subprocess.TimeoutExpired:
        return False, True, "full", [], []
    if p.returncode != 0:
        return False, False, "full", [], []
    try:
        obj = json.loads(p.stdout)
    except ValueError:
        return False, False, "full", [], []
    ok, mode, unmapped, items = _reconcile_selector_json(root, obj, base_sha, changed, category, diff_fp)
    return ok, False, mode, unmapped, items


def _parse_evidence_text(text: str) -> tuple[list[dict], bool]:
    rows: list[dict] = []
    seen_ids: set[str] = set()
    for ln in text.splitlines():
        if not ln.strip():
            continue
        try:
            obj = json.loads(ln)
        except ValueError:
            return [], True
        if not isinstance(obj, dict) or any(k not in obj for k in EV_KEYS):
            return [], True
        if not (obj.get("valid") is True or (obj.get("valid") is False and bool(obj.get("misses") or obj.get("quarantined_failures")))):
            return [], True
        oid = obj.get("observation_id")
        if not isinstance(oid, str) or not oid.strip() or oid in seen_ids:
            return [], True
        seen_ids.add(oid)
        rows.append(obj)
    return rows, False


def _load_evidence(root: str, deadline: float) -> tuple[list[dict], str, bool]:
    hp = _git(root, deadline, "show", f"HEAD:{EV_REL}")
    head_text = hp.stdout if hp.returncode == 0 else ""
    ev_digest = hashlib.sha256(head_text.encode("utf-8")).hexdigest() if head_text else ""
    head_rows, head_corrupt = _parse_evidence_text(head_text)
    head_lines = [ln for ln in head_text.splitlines() if ln.strip()]
    wt_path = Path(root) / EV_REL
    wt_corrupt = False
    if head_lines and not wt_path.is_file():
        wt_corrupt = True
    elif wt_path.is_file():
        wt_text = wt_path.read_text(encoding="utf-8", errors="replace")
        wt_lines = [ln for ln in wt_text.splitlines() if ln.strip()]
        if wt_lines[: len(head_lines)] != head_lines:
            wt_corrupt = True
        if _parse_evidence_text(wt_text)[1]:
            wt_corrupt = True
    return head_rows, ev_digest, (head_corrupt or wt_corrupt)


def _planned_paths(root: str, slice_base: str, deadline: float) -> set[str]:
    if not slice_base:
        return set()
    hop_txt = _git(root, deadline, "show", f"{slice_base}:docs/cascade/hop-state.md").stdout
    if not hop_txt:
        hop_txt = _git(root, deadline, "show", f"{slice_base}:docs/cascade/envelope.md").stdout
    m = re.search(r"^CURRENT_STAGE:[ \t]*(\S+)\nCURRENT_SLICE:[ \t]*(\S+)", hop_txt, re.M)
    plan_txt = _git(root, deadline, "show", f"{slice_base}:docs/cascade/plans/{m.group(1)}-{m.group(2)}.md").stdout if m else ""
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


def _check_category_open_miss(category: str, open_misses: list[dict], quarantined: list[dict] | None = None) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    hits = [m for m in open_misses if m.get("category") == category]
    if hits:
        out.append(("category-open-miss", f"open miss(es) for {category}: {', '.join(m['check'] for m in hits[:5])}"))
    qhits = [q for q in (quarantined or []) if q.get("category") == category or category == "unknown"]
    if qhits:
        out.append(("quarantined-failure", f"quarantined failure(s) for {category}: {', '.join(q['id'] for q in qhits[:5])}"))
    return out


def _obs_selected_hits_consistent(r: dict) -> bool:
    hits = int(r.get("hits", 0))
    if hits <= 0:
        return False
    fcs = r.get("failed_checks")
    if not isinstance(fcs, list):
        return False
    sel_fails = sum(1 for fc in fcs if isinstance(fc, dict) and fc.get("predicted_status") == "selected")
    return sel_fails >= hits


def _check_evidence_current(
    category: str,
    cur_ver: str,
    head_obs: list[dict],
    corrupt_ev: bool,
    expected_kinds: set[str],
) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    if corrupt_ev:
        out.append(("corrupt-evidence", f"corrupt or invalid JSONL in {EV_REL}"))
    if corrupt_ev or cur_ver == "unknown":
        out.append(("evidence-stale-or-absent", "evidence corrupt or selector_version unknown"))
        return out
    distinct_slices: set[str] = set()
    for r in head_obs:
        if (
            r.get("valid") is not True
            or r.get("category") != category
            or r.get("source") != "real"
            or r.get("selector_version") != cur_ver
            or r.get("green_run", False)
            or not _obs_selected_hits_consistent(r)
            or int(r.get("excluded_count", 0)) <= 0
            or r.get("all_selected") is not False
        ):
            continue
        obs_kinds = set(r.get("kinds", []))
        if expected_kinds and not expected_kinds.issubset(obs_kinds):
            continue
        hist_exp = r.get("expected_kinds")
        if isinstance(hist_exp, list) and hist_exp and not set(hist_exp).issubset(obs_kinds):
            continue
        sl = r.get("slice", "")
        if isinstance(sl, str) and sl.strip() and sl != "-":
            distinct_slices.add(sl.strip())
    if len(distinct_slices) < MIN_EVIDENCE_SLICES:
        out.append((
            "evidence-stale-or-absent",
            f"need >= {MIN_EVIDENCE_SLICES} distinct real slices with full coverage, exclusions, and selected hits "
            f"for {category} at selector_version {cur_ver} (have {len(distinct_slices)})",
        ))
    return out


def _live_failures(root: str, commit: str, fp: str, sel_ids: set[str], sel_canon: dict[str, str]) -> list[dict]:
    tel = Path(root) / ".cascade/telemetry.tsv"
    if not tel.is_file():
        return []
    rows = [ln.split("\t") for ln in tel.read_text(encoding="utf-8", errors="replace").splitlines() if len(ln.split("\t")) == 11]
    cur = [r for r in rows if r[2] in ("enforcement", "regress") and r[3] == commit and r[4] == fp]
    if not cur:
        return []
    by_run: dict[str, list[list[str]]] = {}
    for r in cur:
        by_run.setdefault(r[1], []).append(r)
    out: list[dict] = []
    seen_fail: set[tuple[str, str]] = set()
    for run_rows in by_run.values():
        parent_id = run_rows[0][10]
        run_start_s = min(int(r[0]) for r in run_rows) / 1000.0 - 1.0
        loop_logs = sorted((Path(root) / ".cascade/loop").glob("*.log")) if parent_id != "-" else []
        for r in run_rows:
            if r[9] in ("run", "setup") or r[7] != "fail":
                continue
            raw_cid = sel_canon.get(r[6], r[6])
            if raw_cid not in sel_ids and r[6] not in sel_canon:
                continue
            key = (r[2], raw_cid)
            if key in seen_fail:
                continue
            seen_fail.add(key)
            found_paths: list[str] = []
            for lp in loop_logs:
                if lp.stat().st_mtime < run_start_s:
                    continue
                txt = lp.read_text(encoding="utf-8", errors="replace")
                if f"FAIL  {raw_cid}" not in txt and f"FAIL  {r[6]}" not in txt:
                    continue
                for m in PATH_RE.findall(txt):
                    if (Path(root) / m).is_file():
                        found_paths.append(m)
            out.append({"id": raw_cid, "kind": r[2], "failure_paths": sorted(set(found_paths))})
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
    sel_canon = {_canonical_check_id(s): s for s in sel_ids}
    failures: list[dict] = list(failed_checks or [])
    if failures_json:
        try:
            loaded = json.loads(Path(failures_json).read_text(encoding="utf-8"))
            if not isinstance(loaded, list):
                return [("out-of-scope-failure", "failures JSON must be a list"), ("internal-error", "malformed failures JSON")]
            failures.extend(loaded)
        except (OSError, ValueError) as exc:
            return [("out-of-scope-failure", f"unreadable failures JSON: {exc}"), ("internal-error", f"failures JSON error: {exc}")]
    failures.extend(_live_failures(root, commit, fp, sel_ids, sel_canon))
    allowed = planned | changed
    for f in failures:
        if not isinstance(f, dict):
            continue
        fid = f.get("id")
        if fid not in sel_ids and fid not in sel_canon:
            continue
        fpaths = f.get("failure_paths")
        if not isinstance(fpaths, list) or not fpaths:
            return [("out-of-scope-failure", f"selected check {fid} failed with no attributable in-scope path")]
        outside = [p for p in fpaths if isinstance(p, str) and p not in allowed]
        if outside:
            return [("out-of-scope-failure", f"selected check {fid} failed outside planned/diff scope: {', '.join(outside[:5])}")]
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

    st = {
        "commit": "-", "fp": "-", "slice_base": "", "hop_base": "", "unproven": "",
        "changed": set(), "sel_ok": False, "sel_timeout": False, "sel_mode": "full",
        "unmapped": [], "items": [], "category": "unknown", "cur_ver": "unknown",
        "head_obs": [], "ev_digest": "", "corrupt_ev": False, "open_misses": [],
        "planned": set(), "quarantined": [],
    }

    try:
        st["commit"] = _git(root, deadline, "rev-parse", "HEAD").stdout.strip() or "-"
        st["fp"] = _run(["bash", "-c", '. "$1/tests/lib/cascade.sh" && cascade_worktree_sha "$1"', "_", root], root, deadline).stdout.strip() or "-"
        st["slice_base"], st["hop_base"], st["unproven"] = _resolve_bases(root, deadline)
        for b in [b for b in (st["slice_base"], base) if b]:
            ch, err = _diff_paths(root, b, deadline)
            st["changed"], st["unproven"] = (st["changed"] | ch), (st["unproven"] or err)
        st["category"] = _classify_category(root, st["changed"], st["unproven"])
        st["planned"] = _planned_paths(root, st["slice_base"], deadline)
        diff_fp = ""
        if not st["unproven"]:
            diff_fp, st["unproven"] = _compute_diff_fp(root, st["slice_base"], base, deadline)
        st["sel_ok"], st["sel_timeout"], st["sel_mode"], st["unmapped"], st["items"] = _run_selector(
            root, st["slice_base"], base, st["changed"], st["category"], diff_fp, deadline
        )
    except subprocess.TimeoutExpired:
        st["sel_timeout"] = True
        add([("evaluation-timeout", "evaluation exceeded timeout deadline")])
    except (Exception, SystemExit) as exc:  # noqa: BLE001
        add([("internal-error", f"diff/selector step failed: {exc}")])

    try:
        st["head_obs"], st["ev_digest"], st["corrupt_ev"] = _load_evidence(root, deadline)
    except (Exception, SystemExit) as exc:  # noqa: BLE001
        st["corrupt_ev"] = True
        add([("internal-error", f"evidence read failed: {exc}")])

    try:
        sh_py = str(Path(root) / "tests/lib/shadow_val.py")
        vp = _run([sys.executable, "-B", sh_py, "selector-version", "--root", root], root, deadline)
        rp = _run([sys.executable, "-B", sh_py, "report", "--root", root, "--json"], root, deadline)
        if vp.returncode != 0 or rp.returncode != 0:
            add([("internal-error", f"shadow_val.py exited non-zero (ver={vp.returncode}, rep={rp.returncode})")])
        else:
            st["cur_ver"] = vp.stdout.strip() or "unknown"
            rep_obj = json.loads(rp.stdout)
            st["open_misses"] = list(rep_obj.get("open_misses", []))
            st["quarantined"] = list(rep_obj.get("quarantined_failures", []))
            if rep_obj.get("evidence_corrupt"):
                st["corrupt_ev"] = True
    except subprocess.TimeoutExpired:
        add([("evaluation-timeout", "shadow_val.py exceeded evaluation deadline")])
    except (Exception, SystemExit) as exc:  # noqa: BLE001
        add([("internal-error", f"shadow_val.py failed: {exc}")])

    expected_kinds = {it["kind"] for it in st["items"]}

    # Seven independent single-line condition dispatches (C10 red-twin interface; never short-circuit)
    try:
        add(_check_shared_enforcement(st["changed"]))
        add(_check_selector_changed(st["changed"]))
        add(_check_unproven_scope(st["unproven"], st["sel_ok"], st["sel_mode"], st["unmapped"], st["items"], st["sel_timeout"]))
        add(_check_law_ci_install(st["changed"]))
        add(_check_category_open_miss(st["category"], st["open_misses"], st["quarantined"]))
        add(_check_evidence_current(st["category"], st["cur_ver"], st["head_obs"], st["corrupt_ev"], expected_kinds))
        add(_check_out_of_scope_failure(root, st["changed"], st["planned"], st["items"], failed_checks, failures_json, st["commit"], st["fp"]))
    except (Exception, SystemExit) as exc:  # noqa: BLE001
        add([("internal-error", f"condition check failed: {exc}")])

    sel_ids, exc_ids, unk_ids = {"enforcement": [], "regress": []}, {"enforcement": [], "regress": []}, {"enforcement": [], "regress": []}
    for it in st["items"]:
        bucket = sel_ids if it["status"] == "selected" else (exc_ids if it["status"] == "excluded" else unk_ids)
        bucket[it["kind"]].append(it["id"])
    sel_digest = hashlib.sha256(
        json.dumps({"commit": st["commit"], "items": st["items"], "selector_version": st["cur_ver"], "worktree_fp": st["fp"]}, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    return {
        "version": 1,
        "decision": "full" if reasons else "targeted",
        "reasons": reasons,
        "details": details,
        "category": st["category"],
        "selector_version": st["cur_ver"],
        "commit": st["commit"],
        "worktree_fp": st["fp"],
        "base": st["slice_base"][:12] if st["slice_base"] else "-",
        "slice_base": st["slice_base"],
        "hop_base": st["hop_base"],
        "selected_count": sum(len(v) for v in sel_ids.values()),
        "excluded_count": sum(len(v) for v in exc_ids.values()),
        "unknown_count": sum(len(v) for v in unk_ids.values()),
        "selected_ids": sel_ids,
        "excluded_ids": exc_ids,
        "unknown_ids": unk_ids,
        "selection_digest": sel_digest,
        "evidence_digest": st["ev_digest"],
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
        print(json.dumps(res, indent=2))
    else:
        rstr = ",".join(res["reasons"]) if res["reasons"] else "none"
        print(f"ESCALATE  decision={res['decision']}  category={res['category']}  selector_version={res['selector_version']}  base={res['base']}  reasons={rstr}")
        for d in res["details"]:
            print(f"REASON  {d['code']}  {d['detail']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(int(main(sys.argv[1:])))
