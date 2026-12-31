#!/usr/bin/env python3
"""T150. Read-only, deterministic dependency-aware test selection for enforcement checks and REGRESS: lines."""
from __future__ import annotations

import argparse
import ast
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import affected  # noqa: E402

DOC_FILES = {".gitignore", "README.md", "CHANGELOG.md", "USAGE.md", "AGENTS.md", "CLAUDE.md", "CONTROL-LINE.md", "LICENSE"}
REPO_PATH_RE = re.compile(
    r"(?:tests/[A-Za-z0-9_./-]+\.(?:sh|py)|\.githooks/[A-Za-z0-9_.-]+|"
    r"\.claude/hooks/[A-Za-z0-9_.-]+\.py|\.claude/commands/[A-Za-z0-9_.-]+|"
    r"commands/[A-Za-z0-9_.-]+|\.claude-plugin/[A-Za-z0-9_.-]+|install\.sh)"
)
CP_DIR_RE = re.compile(r"cp\s+-[Rr][a-zA-Z]*\s+[\"']?(?:\$[A-Za-z_][A-Za-z0-9_]*|\$\{[A-Za-z_][A-Za-z0-9_]*\})/([^\"'\s]+)")
FOR_COPY_RE = re.compile(r"for\s+(\w+)\s+in\s+([^;]+);[^\n]*?\$ROOT/tests/\$\1\.sh")
DYN_EXEC_RE = re.compile(r"(?:^|[;&|]\s*)(?:bash|sh|source|\.)\s+[\"']?\$([A-Z][A-Z0-9_]{2,})/")
KNOWN_ROOT_VARS = {"ROOT", "TMP", "HOME", "L2", "STUB", "STUB62", "INSTALL", "OLDPACK", "OLD"}


def _git(root: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", root, *args], capture_output=True, text=False)


class _RepoView:
    def __init__(self, root: str, rev: str | None):
        self.root, self.rev = root, rev
        self._texts: dict[str, str | None] = {}
        self._edges: dict[str, tuple[list[tuple[str, str]], list[str]]] = {}
        self._tree_files: set[str] | None = (
            {t.decode("utf-8", errors="surrogateescape") for t in _git(root, "ls-tree", "-r", "--name-only", "-z", rev).stdout.split(b"\0") if t}
            if rev else None
        )

    def read_text(self, rel: str) -> str | None:
        if rel not in self._texts:
            if self.rev:
                if self._tree_files is not None and rel not in self._tree_files:
                    self._texts[rel] = None
                else:
                    p = _git(self.root, "show", f"{self.rev}:{rel}")
                    self._texts[rel] = p.stdout.decode("utf-8", errors="replace") if p.returncode == 0 else None
            else:
                path = Path(self.root) / rel
                self._texts[rel] = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else None
        return self._texts[rel]

    def file_exists(self, rel: str) -> bool:
        if self._tree_files is not None:
            return rel in self._tree_files
        return (Path(self.root) / rel).is_file()


def _parse_enforcement(text: str | None) -> tuple[int, list[dict]]:
    if not text:
        return 0, []
    lines = text.splitlines()
    hdr_lines = [i + 1 for i, l in enumerate(lines) if re.match(r"^# ---- T\d+", l)]
    first_hdr = hdr_lines[0] if hdr_lines else len(lines) + 1
    t_calls = [(i + 1, m.group(1)) for i, l in enumerate(lines) for m in [re.match(r"^\s*t\s+(T\d+)\s+", l)] if m]
    tail_line = next((i + 1 for i, l in enumerate(lines) if l.startswith('if [[ "$fail" -ne 0 ]]')), len(lines) + 1)
    checks = []
    prev_end = first_hdr - 1
    for idx, (tln, tid) in enumerate(t_calls):
        start = prev_end + 1
        next_t_hdr = next((h for h in hdr_lines if h > tln), tail_line)
        end = next_t_hdr - 1 if idx + 1 == len(t_calls) or (t_calls[idx + 1][0] >= next_t_hdr) else tln
        prev_end = end
        body = "\n".join(lines[start - 1 : end])
        checks.append({"id": tid, "start": start, "end": end, "line": tln, "body": body})
    return first_hdr - 1, checks


def _parse_regress(text: str | None) -> list[dict]:
    if not text:
        return []
    out = []
    for i, ln in enumerate(text.splitlines(), 1):
        if ln.startswith("REGRESS:"):
            cmd = ln[len("REGRESS:") :].strip()
            if cmd:
                out.append({"id": cmd, "line": i})
    return out


def _changed_hunks(root: str, diff_args: list[str], rel: str) -> set[int]:
    p = _git(root, "diff", "-U0", *diff_args, "--", rel)
    if p.returncode != 0:
        return set()
    changed: set[int] = set()
    for m in re.finditer(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", p.stdout.decode("utf-8", errors="replace"), re.M):
        st, cnt = int(m.group(1)), 1 if m.group(2) is None else int(m.group(2))
        changed.update(range(max(1, st), max(1, st) + max(1, cnt)))
    return changed


def _collect_diff(root: str, base_arg: str, diff_range: str, extra_base: str = "") -> tuple[str, str | None, set[str], list[tuple[str, str]], set[int], set[int], str]:
    if diff_range:
        if ".." not in diff_range:
            return "-", None, set(), [], set(), set(), "invalid diff range"
        a, b = diff_range.split("..", 1)
        if _git(root, "rev-parse", "--verify", f"{a}^{{commit}}").returncode != 0 or _git(root, "rev-parse", "--verify", f"{b}^{{commit}}").returncode != 0:
            return diff_range, None, set(), [], set(), set(), "unresolvable diff range"
        diff_args = [a, b]
        rev = b
        base_label = diff_range
    else:
        if _git(root, "rev-parse", "--is-shallow-repository").stdout.decode().strip() == "true":
            return "-", None, set(), [], set(), set(), "shallow repository"
        if base_arg:
            if _git(root, "rev-parse", "--verify", f"{base_arg}^{{commit}}").returncode != 0:
                return base_arg, None, set(), [], set(), set(), "invalid base commit"
            base = base_arg
        else:
            base, why = affected.hop_base(root)
            if not base:
                return "-", None, set(), [], set(), set(), why or "no open hop base"
        diff_args = [base]
        rev = None
        base_label = base[:12]

    p = _git(root, "diff", "--name-status", "-M", "-z", *diff_args)
    if p.returncode != 0:
        return base_label, rev, set(), [], set(), set(), "git diff failed"
    toks = [t.decode("utf-8", errors="surrogateescape") for t in p.stdout.split(b"\0") if t]
    paths: set[str] = set()
    renames: list[tuple[str, str]] = []
    i = 0
    while i < len(toks):
        st = toks[i]
        if st.startswith(("R", "C")) and i + 2 < len(toks):
            paths.add(toks[i + 1])
            paths.add(toks[i + 2])
            renames.append((toks[i + 1], toks[i + 2]))
            i += 3
        elif i + 1 < len(toks):
            paths.add(toks[i + 1])
            i += 2
        else:
            break
    if rev is None:
        u = _git(root, "ls-files", "--others", "--exclude-standard", "-z")
        for raw in u.stdout.split(b"\0"):
            if raw:
                paths.add(raw.decode("utf-8", errors="surrogateescape"))
    enf_lines = _changed_hunks(root, diff_args, "tests/enforcement.sh") if "tests/enforcement.sh" in paths else set()
    reg_lines = _changed_hunks(root, diff_args, "docs/cascade/regress.md") if "docs/cascade/regress.md" in paths else set()
    if extra_base and rev is None:
        if _git(root, "rev-parse", "--verify", f"{extra_base}^{{commit}}").returncode != 0:
            return base_label, rev, set(), [], set(), set(), "invalid extra base commit"
        ep = _git(root, "diff", "--name-status", "-M", "-z", extra_base)
        if ep.returncode != 0:
            return base_label, rev, set(), [], set(), set(), "git diff failed"
        etoks = [t.decode("utf-8", errors="surrogateescape") for t in ep.stdout.split(b"\0") if t]
        j = 0
        while j < len(etoks):
            if etoks[j].startswith(("R", "C")) and j + 2 < len(etoks):
                paths.update((etoks[j + 1], etoks[j + 2]))
                renames.append((etoks[j + 1], etoks[j + 2]))
                j += 3
            else:
                paths.add(etoks[j + 1])
                j += 2
        if "tests/enforcement.sh" in paths:
            enf_lines |= _changed_hunks(root, [extra_base], "tests/enforcement.sh")
        if "docs/cascade/regress.md" in paths:
            reg_lines |= _changed_hunks(root, [extra_base], "docs/cascade/regress.md")
    return base_label, rev, paths, renames, enf_lines, reg_lines, ""


def resolve_diff_context(root: str, base_arg: str = "", diff_range: str = "", use_slice_base: bool = False) -> dict:
    """Resolve one canonical diff context (slice_base + optional extra_base union) for shadow/selection."""
    sb, swhy = affected.slice_base(root)
    hb, hwhy = affected.hop_base(root)
    primary = sb if use_slice_base else (base_arg or hb)
    extra = base_arg if (use_slice_base and base_arg) else ""
    if use_slice_base and not primary:
        return {
            "slice_base": "",
            "hop_base": hb or "",
            "primary_base": "",
            "extra_base": extra,
            "base_label": "-",
            "changed": set(),
            "renames": [],
            "unproven": swhy or hwhy or "no open slice base",
        }
    base_label, _, changed, renames, _, _, unproven = _collect_diff(root, primary, diff_range, extra)
    return {
        "slice_base": sb or "",
        "hop_base": hb or "",
        "primary_base": primary,
        "extra_base": extra,
        "base_label": base_label,
        "changed": changed,
        "renames": renames,
        "unproven": unproven,
    }


def _script_edges(view: _RepoView, rel: str, install_payload: list[str]) -> tuple[list[tuple[str, str]], list[str]]:
    if rel in view._edges:
        return view._edges[rel]
    if rel == "install.sh":
        return view._edges.setdefault(rel, ([(p, "install.sh:1") for p in install_payload], []))
    text = view.read_text(rel)
    if text is None:
        return view._edges.setdefault(rel, ([], []))
    edges: list[tuple[str, str]] = []
    unresolved: list[str] = []
    if rel.endswith(".py"):
        try:
            tree = ast.parse(text)
            parent = os.path.dirname(rel)
            for node in ast.walk(tree):
                names: list[tuple[str, int]] = []
                if isinstance(node, ast.Import):
                    names = [(a.name.split(".")[0], node.lineno) for a in node.names]
                elif isinstance(node, ast.ImportFrom) and node.module:
                    names = [(node.module.split(".")[0], node.lineno)]
                for mod, lno in names:
                    for cand in (os.path.join(parent, f"{mod}.py"), f"tests/lib/{mod}.py", f".claude/hooks/{mod}.py"):
                        cand = cand.lstrip("./")
                        if cand != rel and view.file_exists(cand):
                            edges.append((cand, f"{rel}:{lno}"))
                            break
        except SyntaxError:
            pass
    else:
        assigned = set(re.findall(r"(?:^|\s)([A-Z][A-Z0-9_]{2,})=", text, re.M))
        for lno, ln in enumerate(text.splitlines(), 1):
            s = ln.strip()
            if s.startswith("#") or s.startswith(("echo ", "printf ")):
                continue
            for hit in REPO_PATH_RE.findall(ln):
                if hit != rel:
                    edges.append((hit, f"{rel}:{lno}"))
            for m in CP_DIR_RE.finditer(ln):
                raw_d = m.group(1).rstrip("/")
                d = "tests/lib" if raw_d == "lib" else raw_d
                if d in ("tests/lib", ".githooks", ".claude/hooks", ".claude/commands", "commands", "tests"):
                    edges.append((d + "/", f"{rel}:{lno}"))
            for m in FOR_COPY_RE.finditer(ln):
                for tok in m.group(2).split():
                    if re.fullmatch(r"[A-Za-z0-9_.-]+", tok):
                        edges.append((f"tests/{tok}.sh", f"{rel}:{lno}"))
            for m in DYN_EXEC_RE.finditer(ln):
                var = m.group(1)
                if var not in KNOWN_ROOT_VARS and var not in assigned:
                    unresolved.append(f"{rel}:{lno} (${var})")
    return view._edges.setdefault(rel, (edges, unresolved))


def _follow_deps(view: _RepoView, direct: list[str], install_payload: list[str]) -> tuple[dict[str, str], list[str]]:
    visited: set[str] = set()
    indirect: dict[str, str] = {}
    unresolved: list[str] = []
    queue: list[tuple[str, int]] = [(d, 1) for d in direct]
    while queue:
        cur, depth = queue.pop(0)
        if cur in visited:
            continue
        visited.add(cur)
        if cur.endswith("/"):
            continue
        edges, unres = _script_edges(view, cur, install_payload)
        unresolved.extend(unres)
        for nxt, src in edges:
            if nxt not in direct:
                indirect.setdefault(nxt, src)
            if nxt not in visited:
                queue.append((nxt, depth + 1))
    return indirect, unresolved


def _match_all(dep: str, changed: set[str]) -> list[str]:
    if dep.endswith("/*"):
        pref = dep[:-1]
        return [c for c in sorted(changed) if c.startswith(pref) and "/" not in c[len(pref):]]
    if dep.endswith("/"):
        return [c for c in sorted(changed) if c.startswith(dep)]
    return [dep] if dep in changed else []


def _match_dep(dep: str, changed: set[str]) -> str | None:
    hits = _match_all(dep, changed)
    return hits[0] if hits else None


def _discovery_regress_hits(root: str, changed: set[str], reg_items: list[dict]) -> dict[str, str]:
    dpy = Path(root) / "tests/lib/discovery.py"
    by_hash = {
        "regress:" + hashlib.sha256(" ".join(r["id"].split()).encode("utf-8")).hexdigest()[:12]: (r["id"], r["line"])
        for r in reg_items
    }
    tgts: list[str] = []
    if dpy.is_file() and reg_items and changed:
        code = (
            "import importlib.util, json, os, sys\n"
            "root, dpy = sys.argv[1], sys.argv[2]\n"
            "changed = set(json.loads(sys.argv[3]))\n"
            "os.chdir(root)\n"
            "sys.path.insert(0, os.path.dirname(dpy))\n"
            "spec = importlib.util.spec_from_file_location('_bdd_disc', dpy)\n"
            "mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)\n"
            "snap = mod.Snapshot('')\n"
            "st = snap.state()\n"
            "if st[0] not in ('GENERATE', 'EXECUTE'): raise SystemExit(0)\n"
            "recs = snap.active_law_records()\n"
            "proj, _ = mod.impact_module_map(snap, recs)\n"
            "hits, _ = mod._scan_impact(snap, st[2] or 'hop', changed, proj, recs, mod.load_decisions(snap))\n"
            "out = [tgt for _, rel, _, tgt, _, _ in hits if rel in ('regression-command', 'regression-dependency')]\n"
            "print(json.dumps(out))\n"
        )
        p = subprocess.run([sys.executable, "-B", "-c", code, root, str(dpy), json.dumps(sorted(changed))],
                           capture_output=True, text=True, timeout=20)
        if p.returncode == 0 and p.stdout.strip().startswith("["):
            tgts = json.loads(p.stdout)
    return {by_hash[t][0]: f"docs/cascade/regress.md:{by_hash[t][1]}" for t in tgts if t in by_hash}


def _is_doc(path: str) -> bool:
    return path.startswith(("docs/", ".cascade/")) or path in DOC_FILES


def _text_match(body: str, changed: set[str]) -> str | None:
    for c in sorted(changed):
        base = os.path.basename(c)
        if c in body or (len(base) >= 5 and re.search(rf"(?<![A-Za-z0-9_.-]){re.escape(base)}(?![A-Za-z0-9_.-])", body)):
            return c
    return None


def main(argv: list[str]) -> None:
    ap = argparse.ArgumentParser(prog="tests/select.sh")
    ap.add_argument("default_root", nargs="?", default=".")
    ap.add_argument("--root", dest="root", default="")
    ap.add_argument("--base", default="")
    ap.add_argument("--extra-base", dest="extra_base", default="")
    ap.add_argument("--diff-range", dest="diff_range", default="")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root if ns.root else ns.default_root)

    base_label, rev, changed, renames, enf_lines, reg_lines, unproven = _collect_diff(root, ns.base, ns.diff_range, ns.extra_base)
    view = _RepoView(root, rev)
    header_end, enf_checks = _parse_enforcement(view.read_text("tests/enforcement.sh"))
    reg_items = _parse_regress(view.read_text("docs/cascade/regress.md"))

    deps_cfg = None
    if not unproven:
        deps_path = Path(root) / "tests/lib/select_deps.json"
        try:
            raw = json.loads(deps_path.read_text(encoding="utf-8"))
            if isinstance(raw, dict) and isinstance(raw.get("enforcement"), dict) and isinstance(raw.get("regress"), dict):
                deps_cfg = raw
            else:
                unproven = "malformed select_deps.json"
        except (OSError, ValueError):
            unproven = "missing or corrupt select_deps.json"

    if unproven or deps_cfg is None:
        print(f"SELECT  base={base_label}  changed={len(changed)}  mode=full")
        total = len(enf_checks) + len(reg_items)
        for c in enf_checks:
            print(f"ITEM    {c['id']}  kind=enforcement  status=unknown  reason_type=unproven-scope  source=tests/enforcement.sh:{c['line']}  reason={unproven}")
        for r in reg_items:
            print(f"ITEM    {r['id']}  kind=regress  status=unknown  reason_type=unproven-scope  source=docs/cascade/regress.md:{r['line']}  reason={unproven}")
        print(f"SUMMARY  total={total}  selected=0  excluded=0  unknown={total}  effective={total}")
        return

    header_deps: list[str] = list(deps_cfg.get("header_deps", []))
    helpers_map: dict[str, list[str]] = deps_cfg.get("helpers", {})
    install_payload: list[str] = list(deps_cfg.get("install_payload", []))
    enf_recs: dict[str, dict] = deps_cfg["enforcement"]
    reg_recs: dict[str, dict] = deps_cfg["regress"]

    group_of: dict[str, list[str]] = {}
    for grp in deps_cfg.get("shared_groups", []):
        for tid in grp:
            group_of[tid] = list(grp)
    block_by_id = {c["id"]: c for c in enf_checks}
    header_changed = any(1 <= ln <= header_end for ln in enf_lines)
    disc_hits = _discovery_regress_hits(root, changed, reg_items) if rev is None else {}

    matched_paths: set[str] = set()
    if enf_lines:
        matched_paths.add("tests/enforcement.sh")
    if reg_lines:
        matched_paths.add("docs/cascade/regress.md")

    results: list[dict] = []
    selected_enf: set[str] = set()

    for c in enf_checks:
        tid = c["id"]
        rec = enf_recs.get(tid)
        if not isinstance(rec, dict) or rec.get("complete") is not True:
            row = {"id": tid, "kind": "enforcement", "status": "unknown", "reason_type": "missing-record",
                   "source": f"tests/enforcement.sh:{c['line']}", "reason": "missing or incomplete dependency record"}
        else:
            grp_ids = group_of.get(tid, [tid])
            changed_own = next((ln for gid in grp_ids if gid in block_by_id for ln in sorted(enf_lines)
                                if block_by_id[gid]["start"] <= ln <= block_by_id[gid]["end"]), None)
            direct = list(rec.get("deps", [])) + header_deps
            for hname, hdeps in helpers_map.items():
                if re.search(rf"\b{re.escape(hname)}\b", c["body"]):
                    direct.extend(hdeps)
            for d in direct:
                matched_paths.update(_match_all(d, changed))
            if changed_own is not None:
                row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "changed-check",
                       "source": f"tests/enforcement.sh:{changed_own}", "reason": f"changed line {changed_own} in {tid} block"}
            elif header_changed:
                row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "direct-dependency",
                       "source": "tests/enforcement.sh:1", "reason": "shared enforcement header changed"}
            elif (hit_direct := next(((d, m) for d in direct for m in [_match_dep(d, changed)] if m), None)):
                row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "direct-dependency",
                       "source": f"tests/enforcement.sh:{c['line']}", "reason": f"direct dependency {hit_direct[0]} matched {hit_direct[1]}"}
            elif (after_hit := next((a for a in rec.get("after", []) if a in selected_enf), None)):
                row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "direct-dependency",
                       "source": f"tests/enforcement.sh:{c['line']}", "reason": f"ordered after selected check {after_hit}"}
            else:
                indirect, unresolved = _follow_deps(view, direct, install_payload)
                for d in indirect:
                    matched_paths.update(_match_all(d, changed))
                if (hit_ind := next(((d, src, m) for d, src in indirect.items() for m in [_match_dep(d, changed)] if m), None)):
                    row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "indirect-dependency",
                           "source": hit_ind[1], "reason": f"indirect dependency {hit_ind[0]} matched {hit_ind[2]}"}
                elif unresolved:
                    row = {"id": tid, "kind": "enforcement", "status": "unknown", "reason_type": "unproven-scope",
                           "source": f"tests/enforcement.sh:{c['line']}", "reason": f"unresolved dynamic target {unresolved[0]}"}
                elif (tm := _text_match(c["body"], changed)):
                    matched_paths.add(tm)
                    row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "text-match",
                           "source": f"tests/enforcement.sh:{c['line']}", "reason": f"advisory text match on {tm}"}
                else:
                    row = {"id": tid, "kind": "enforcement", "status": "excluded", "reason_type": "none",
                           "source": f"tests/enforcement.sh:{c['line']}", "reason": "no matching dependency"}
        if row["status"] in ("selected", "unknown"):
            selected_enf.add(tid)
        results.append(row)

    for r in reg_items:
        cmd, lno = r["id"], r["line"]
        rec = reg_recs.get(cmd)
        if not isinstance(rec, dict) or rec.get("complete") is not True:
            results.append({"id": cmd, "kind": "regress", "status": "unknown", "reason_type": "missing-record",
                            "source": f"docs/cascade/regress.md:{lno}", "reason": "missing or incomplete dependency record"})
            continue
        entry = rec.get("entry", "")
        if lno in reg_lines or (entry and entry in changed):
            if entry in changed:
                matched_paths.add(entry)
            results.append({"id": cmd, "kind": "regress", "status": "selected", "reason_type": "changed-check",
                            "source": f"docs/cascade/regress.md:{lno}", "reason": f"entry or regress line changed ({entry or lno})"})
            continue
        direct = list(rec.get("deps", []))
        for d in direct:
            matched_paths.update(_match_all(d, changed))
        hit_direct = next(((d, m) for d in direct for m in [_match_dep(d, changed)] if m), None)
        if hit_direct:
            results.append({"id": cmd, "kind": "regress", "status": "selected", "reason_type": "direct-dependency",
                            "source": f"docs/cascade/regress.md:{lno}", "reason": f"direct dependency {hit_direct[0]} matched {hit_direct[1]}"})
            continue
        indirect, unresolved = _follow_deps(view, direct, install_payload)
        for d in indirect:
            matched_paths.update(_match_all(d, changed))
        hit_ind = next(((d, src, m) for d, src in indirect.items() for m in [_match_dep(d, changed)] if m), None)
        if hit_ind:
            results.append({"id": cmd, "kind": "regress", "status": "selected", "reason_type": "indirect-dependency",
                            "source": hit_ind[1], "reason": f"indirect dependency {hit_ind[0]} matched {hit_ind[2]}"})
            continue
        if cmd in disc_hits:
            for cpath in changed:
                if cpath in cmd:
                    matched_paths.add(cpath)
            results.append({"id": cmd, "kind": "regress", "status": "selected", "reason_type": "indirect-dependency",
                            "source": disc_hits[cmd], "reason": "discovery interaction row matched regress command"})
            continue
        if unresolved:
            results.append({"id": cmd, "kind": "regress", "status": "unknown", "reason_type": "unproven-scope",
                            "source": f"docs/cascade/regress.md:{lno}", "reason": f"unresolved dynamic target {unresolved[0]}"})
            continue
        results.append({"id": cmd, "kind": "regress", "status": "excluded", "reason_type": "none",
                        "source": f"docs/cascade/regress.md:{lno}", "reason": "no matching dependency"})

    for old_p, new_p in renames:
        if old_p in matched_paths or new_p in matched_paths:
            matched_paths.update((old_p, new_p))
    unmapped = sorted(p for p in changed if p not in matched_paths and not _is_doc(p))
    if unmapped:
        for r in results:
            if r["status"] == "excluded":
                r["status"] = "unknown"
                r["reason_type"] = "unproven-scope"
                r["reason"] = f"unmapped changed file {unmapped[0]}"

    print(f"SELECT  base={base_label}  changed={len(changed)}  mode=diff")
    for u in unmapped:
        print(f"UNMAPPED  {u}")
    for r in results:
        print(f"ITEM    {r['id']}  kind={r['kind']}  status={r['status']}  reason_type={r['reason_type']}  source={r['source']}  reason={r['reason']}")
    sel = sum(1 for r in results if r["status"] == "selected")
    exc = sum(1 for r in results if r["status"] == "excluded")
    unk = sum(1 for r in results if r["status"] == "unknown")
    print(f"SUMMARY  total={len(results)}  selected={sel}  excluded={exc}  unknown={unk}  effective={sel + unk}")


if __name__ == "__main__":
    main(sys.argv[1:])
