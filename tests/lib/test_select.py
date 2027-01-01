#!/usr/bin/env python3
"""T150/T156. Read-only, deterministic dependency-aware test selection for enforcement checks and REGRESS: lines."""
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

INERT_DOC_FILES = {"LICENSE"}
HOP_BOOKKEEPING = {
    "docs/cascade/goal.md",
    "docs/cascade/hop-state.md",
    "docs/cascade/shadow-evidence.jsonl",
    "docs/cascade/shadow-resolutions.md",
}
SHARED_PREFIXES = (".githooks/", ".claude/hooks/", "tests/lib/", ".github/", "docs/cascade/laws/")
SHARED_EXACT = {
    "tests/loop.sh",
    "tests/enforcement.sh",
    "tests/regress.sh",
    "tests/barbar.sh",
    "install.sh",
    "docs/cascade/envelope.md",
}
SHARED_SEGMENTS = {"common", "shared", "core", "base", "util", "utils", "infra", "lib"}
ROOT_VAR_PREFIX_RE = re.compile(r"\$(?:\{[A-Za-z_][A-Za-z0-9_]*\}|[A-Za-z_][A-Za-z0-9_]*)/")
REPO_PATH_RE = re.compile(
    r"(?<![A-Za-z0-9_./-])("
    r"tests/[A-Za-z0-9_./-]+\.(?:sh|py)|\.githooks/[A-Za-z0-9_.-]+|"
    r"\.claude/hooks/[A-Za-z0-9_.-]+\.py|\.claude/commands/[A-Za-z0-9_.-]+|"
    r"\.claude/settings\.json|commands/[A-Za-z0-9_.-]+|\.claude-plugin/[A-Za-z0-9_.-]+|"
    r"\.github/[A-Za-z0-9_./-]+\.(?:yml|yaml|md)|\.cursor/rules/[A-Za-z0-9_.-]+|"
    r"docs/cascade/[A-Za-z0-9_./-]+\.(?:md|json|jsonl)|opencode\.jsonc|"
    r"install\.sh|USAGE\.md|\.gitignore|AGENTS\.md|CONTROL-LINE\.md|CLAUDE\.md|GEMINI\.md"
    r")(?![A-Za-z0-9_./-])"
)
CP_DIR_RE = re.compile(r"cp\s+-[Rr][a-zA-Z]*\s+[\"']?(?:\$[A-Za-z_][A-Za-z0-9_]*|\$\{[A-Za-z_][A-Za-z0-9_]*\})/([^\"'\s]+)")
FOR_COPY_RE = re.compile(r"for\s+(\w+)\s+in\s+([^;]+);[^\n]*?\$ROOT/tests/\$\1\.sh")
DYN_EXEC_RE = re.compile(r"(?:^|[;&|]\s*)(?:bash|sh|source|\.)\s+[\"']?\$([A-Z][A-Z0-9_]{2,})/")
KNOWN_ROOT_VARS = {"ROOT", "TMP", "HOME", "L2", "STUB", "STUB62", "INSTALL", "OLDPACK", "OLD"}
PAYLOAD_DIGEST_KEYS = (
    "version", "base", "diff_fp", "mode", "unproven", "category",
    "changed", "unmapped", "enforcement_blocks", "items", "summary",
)


def _git(root: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", root, *args], capture_output=True, text=False)


def is_inert_doc(path: str) -> bool:
    return path in INERT_DOC_FILES or (path.startswith("docs/") and not path.startswith("docs/cascade/"))


_is_doc = is_inert_doc


def _owner_key(path: str) -> str:
    return os.path.dirname(path) if path.count("/") >= 2 else (path.split("/", 1)[0] if "/" in path else path)


def _gradle_modules(root: str) -> dict[str, tuple[str, list[str]]]:
    mods: dict[str, tuple[str, list[str]]] = {}
    for name in ("settings.gradle.kts", "settings.gradle"):
        p = Path(root) / name
        if p.is_file():
            txt = p.read_text(encoding="utf-8", errors="replace")
            for m in re.finditer(r'["\'](:[A-Za-z0-9_:-]+)["\']', txt):
                mod = m.group(1)
                mods[mod] = (mod.lstrip(":").replace(":", "/"), [])
            break
    return mods


def classify_category(root: str, changed: set[str], unproven: str) -> str:
    if unproven or not changed:
        return "unknown"
    if any(p.startswith(SHARED_PREFIXES) or p in SHARED_EXACT for p in changed):
        return "shared-infra"
    non_doc = [p for p in changed if not is_inert_doc(p)]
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
            ow = affected.owner(p, mods)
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
            toks = set(re.split(r"[/._-]+", tp.lower()))
            if not (toks & allowed):
                return "multi-module"
    return "isolated-product"


class _RepoView:
    def __init__(self, root: str, rev: str | None):
        self.root, self.rev = root, rev
        self._texts: dict[str, str | None] = {}
        self._edges: dict[tuple[str, bool], tuple[list[tuple[str, str]], list[str]]] = {}
        self.tree_error = False
        self.read_errors: set[str] = set()
        if rev:
            p = _git(root, "ls-tree", "-r", "--name-only", "-z", rev)
            if p.returncode != 0:
                self.tree_error = True
                self._tree_files: set[str] | None = None
            else:
                self._tree_files = {t.decode("utf-8", errors="surrogateescape") for t in p.stdout.split(b"\0") if t}
        else:
            self._tree_files = None

    def read_text(self, rel: str) -> str | None:
        if rel not in self._texts:
            if self.rev:
                if self.tree_error:
                    self.read_errors.add(rel)
                    self._texts[rel] = None
                elif self._tree_files is not None and rel not in self._tree_files:
                    self._texts[rel] = None
                else:
                    p = _git(self.root, "show", f"{self.rev}:{rel}")
                    if p.returncode != 0:
                        self.read_errors.add(rel)
                        self._texts[rel] = None
                    else:
                        self._texts[rel] = p.stdout.decode("utf-8", errors="replace")
            else:
                path = Path(self.root) / rel
                self._texts[rel] = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else None
        return self._texts[rel]

    def file_exists(self, rel: str) -> bool:
        if self.rev:
            return (not self.tree_error) and self._tree_files is not None and rel in self._tree_files
        return (Path(self.root) / rel).is_file()


def parse_enforcement_inventory(text: str | None) -> tuple[int, list[dict], list[dict], list[str]]:
    """Parse column-zero `# ---- T#` blocks and `t T#` calls; report orphan/empty/duplicate errors."""
    if not text:
        return 0, [], [], []
    lines = text.splitlines()
    hdr_lines = [i + 1 for i, l in enumerate(lines) if re.match(r"^# ---- T\d+", l)]
    foot_line = next((i + 1 for i, l in enumerate(lines) if l.startswith('if [[ "$fail" -ne 0 ]]')), len(lines) + 1)
    t_calls = [(i + 1, m.group(1)) for i, l in enumerate(lines) for m in [re.match(r"^\s*t\s+(T\d+)\s+", l)] if m]
    errors: list[str] = []
    if not hdr_lines:
        if t_calls:
            errors.append(f"orphan-t-call:{t_calls[0][1]}:{t_calls[0][0]}")
        return len(lines), [], [], errors
    first_hdr = hdr_lines[0]
    for tln, tid in t_calls:
        if tln < first_hdr or tln >= foot_line:
            errors.append(f"orphan-t-call:{tid}:{tln}")
    blocks: list[dict] = []
    checks: list[dict] = []
    owned: set[str] = set()
    for bi, start in enumerate(hdr_lines):
        end = (hdr_lines[bi + 1] - 1) if bi + 1 < len(hdr_lines) else (foot_line - 1)
        in_blk: list[tuple[int, str]] = []
        for tln, tid in t_calls:
            if start <= tln <= end and tid not in owned:
                owned.add(tid)
                in_blk.append((tln, tid))
        if not in_blk:
            errors.append(f"empty-block:{start}")
        blocks.append({"header_line": start, "start": start, "end": end, "checks": [tid for _, tid in in_blk]})
        body = "\n".join(lines[start - 1 : end])
        for tln, tid in in_blk:
            checks.append({"id": tid, "start": start, "end": end, "line": tln, "body": body})
    return first_hdr - 1, checks, blocks, errors


def _parse_enforcement(text: str | None) -> tuple[int, list[dict]]:
    h_end, checks, _, _ = parse_enforcement_inventory(text)
    return h_end, checks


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


def _changed_hunks(root: str, diff_args: list[str], rel: str) -> tuple[set[int], str]:
    p = _git(root, "diff", "-U0", *diff_args, "--", rel)
    if p.returncode != 0:
        return set(), f"git diff hunks failed for {rel}"
    changed: set[int] = set()
    for m in re.finditer(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", p.stdout.decode("utf-8", errors="replace"), re.M):
        st, cnt = int(m.group(1)), 1 if m.group(2) is None else int(m.group(2))
        changed.update(range(max(1, st), max(1, st) + max(1, cnt)))
    return changed, ""


def compute_diff_fp(root: str, diff_args: list[str], extra_base: str = "", rev: str | None = None, untracked: list[str] | None = None) -> tuple[str, str]:
    h = hashlib.sha256()
    for args in [diff_args] + ([[extra_base]] if extra_base and rev is None else []):
        p = _git(root, "diff", "--no-ext-diff", *args)
        if p.returncode != 0:
            return "", "git diff failed"
        h.update(b"\0" + p.stdout.decode("utf-8", errors="replace").encode("utf-8"))
    h.update(b"".join(
        b"\0UNT\0" + rel.encode("utf-8", errors="replace") + b"\0" + ((Path(root) / rel).read_bytes() if (Path(root) / rel).is_file() else b"")
        for rel in (sorted(untracked) if (rev is None and untracked) else ())
    ))
    return h.hexdigest(), ""


def compute_payload_digest(obj: dict) -> str:
    body = {k: obj[k] for k in PAYLOAD_DIGEST_KEYS}
    return hashlib.sha256(json.dumps(body, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def _collect_diff(root: str, base_arg: str, diff_range: str, extra_base: str = "") -> tuple[str, str | None, list[str], set[str], set[int], set[int], str, str]:
    if diff_range:
        if ".." not in diff_range:
            return "-", None, [], set(), set(), set(), "", "invalid diff range"
        a, b = diff_range.split("..", 1)
        if _git(root, "rev-parse", "--verify", f"{a}^{{commit}}").returncode != 0 or _git(root, "rev-parse", "--verify", f"{b}^{{commit}}").returncode != 0:
            return diff_range, None, [], set(), set(), set(), "", "unresolvable diff range"
        diff_args, rev, base_revs, base_label = [a, b], b, [a], diff_range
    else:
        if _git(root, "rev-parse", "--is-shallow-repository").stdout.decode().strip() == "true":
            return "-", None, [], set(), set(), set(), "", "shallow repository"
        if base_arg:
            if _git(root, "rev-parse", "--verify", f"{base_arg}^{{commit}}").returncode != 0:
                return base_arg, None, [], set(), set(), set(), "", "invalid base commit"
            base = base_arg
        else:
            base, why = affected.hop_base(root)
            if not base:
                return "-", None, [], set(), set(), set(), "", why
        diff_args, rev, base_revs, base_label = [base], None, [base], base[:12]

    p = _git(root, "diff", "--name-status", "-M", "-z", *diff_args)
    if p.returncode != 0:
        return base_label, rev, base_revs, set(), set(), set(), "", "git diff failed"
    toks = [t.decode("utf-8", errors="surrogateescape") for t in p.stdout.split(b"\0") if t]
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
    untracked: list[str] = []
    if rev is None:
        u = _git(root, "ls-files", "--others", "--exclude-standard", "-z")
        if u.returncode != 0:  # ls-files rc guard
            return base_label, rev, base_revs, set(), set(), set(), "", "git ls-files failed"
        for raw in u.stdout.split(b"\0"):
            if raw:
                rel = raw.decode("utf-8", errors="surrogateescape")
                paths.add(rel)
                untracked.append(rel)
    enf_lines, reg_lines = set(), set()
    if "tests/enforcement.sh" in paths:
        enf_lines, herr = _changed_hunks(root, diff_args, "tests/enforcement.sh")
        if herr:
            return base_label, rev, base_revs, set(), set(), set(), "", herr
    if "docs/cascade/regress.md" in paths:
        reg_lines, rerr = _changed_hunks(root, diff_args, "docs/cascade/regress.md")
        if rerr:
            return base_label, rev, base_revs, set(), set(), set(), "", rerr
    if extra_base and rev is None:
        _, _, ebr, ep, ee, erg, _, eerr = _collect_diff(root, extra_base, "")
        if eerr:
            return base_label, rev, base_revs, set(), set(), set(), "", eerr
        paths, enf_lines, reg_lines = paths | ep, enf_lines | ee, reg_lines | erg
        base_revs = base_revs + [r for r in ebr if r not in base_revs]
    diff_fp, fperr = compute_diff_fp(root, diff_args, extra_base, rev, untracked)
    if fperr:
        return base_label, rev, base_revs, set(), set(), set(), "", fperr
    return base_label, rev, base_revs, paths, enf_lines, reg_lines, diff_fp, ""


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
            "diff_fp": "",
            "unproven": swhy or hwhy or "no open slice base",
        }
    base_label, _, _, changed, _, _, diff_fp, unproven = _collect_diff(root, primary, diff_range, extra)
    return {
        "slice_base": sb or "",
        "hop_base": hb or "",
        "primary_base": primary,
        "extra_base": extra,
        "base_label": base_label,
        "changed": changed,
        "diff_fp": diff_fp,
        "unproven": unproven,
    }


def _script_edges(
    view: _RepoView,
    rel: str,
    install_payload: list[str],
    base_views: list[_RepoView],
    declared: bool = False,
) -> tuple[list[tuple[str, str]], list[str]]:
    key = (rel, declared)
    if key in view._edges:
        return view._edges[key]
    all_views = [view, *base_views]
    if any(v.tree_error for v in all_views):
        return view._edges.setdefault(key, ([], [f"snapshot-error:{rel}"]))
    if rel == "install.sh":
        return view._edges.setdefault(key, ([(p, "install.sh:1") for p in install_payload], []))
    text = view.read_text(rel)
    if text is None:
        for bv in base_views:
            text = bv.read_text(rel)
            if text is not None:
                break
    if any(rel in v.read_errors for v in all_views):
        return view._edges.setdefault(key, ([], [f"read-error:{rel}"]))
    if text is None:
        return view._edges.setdefault(key, ([], [f"missing:{rel}"] if declared else []))
    edges: list[tuple[str, str]] = []
    unresolved: list[str] = []
    if rel.endswith(".py"):
        try:
            tree = ast.parse(text)
            parent = os.path.dirname(rel)
            for node in ast.walk(tree):
                names: list[tuple[str, int, int]] = []
                if isinstance(node, ast.Import):
                    names = [(a.name, 0, node.lineno) for a in node.names]
                elif isinstance(node, ast.ImportFrom):
                    if node.module:
                        names = [(node.module, node.level, node.lineno)]
                    else:
                        names = [(a.name, node.level, node.lineno) for a in node.names if a.name != "*"]
                for mod, lvl, lno in names:
                    bdir = parent
                    for _ in range(max(0, lvl - 1)):
                        bdir = os.path.dirname(bdir)
                    parts = list(dict.fromkeys((mod.replace(".", "/") + ".py", mod.split(".")[0] + ".py")))
                    cands: list[str] = []
                    for pt in parts:
                        cands.append(os.path.join(bdir, pt))
                        if lvl == 0:
                            cands.extend((f"tests/lib/{pt}", f".claude/hooks/{pt}"))
                    matched = False
                    for cand in cands:
                        cand = cand[2:] if cand.startswith("./") else cand
                        if cand != rel and any(v.file_exists(cand) for v in all_views):
                            edges.append((cand, f"{rel}:{lno}"))
                            matched = True
                            break
                    if not matched and lvl > 0:
                        unresolved.append(f"missing:{cands[0]}")
        except SyntaxError:
            unresolved.append(f"syntax-error:{rel}")
    else:
        assigned = set(re.findall(r"(?:^|\s)([A-Z][A-Z0-9_]{2,})=", text, re.M))
        for lno, ln in enumerate(text.splitlines(), 1):
            s = ln.strip()
            if s.startswith("#") or s.startswith(("echo ", "printf ")):
                continue
            norm_ln = ROOT_VAR_PREFIX_RE.sub(" ", ln)
            for hit in REPO_PATH_RE.findall(norm_ln):
                if hit != rel and any(v.file_exists(hit) for v in all_views):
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
    return view._edges.setdefault(key, (edges, unresolved))


def _follow_deps(view: _RepoView, direct: list[str], install_payload: list[str], base_views: list[_RepoView]) -> tuple[dict[str, str], list[str]]:
    visited: set[str] = set()
    indirect: dict[str, str] = {}
    unresolved: list[str] = []
    queue: list[tuple[str, bool]] = [(d, True) for d in direct]
    while queue:
        cur, is_decl = queue.pop(0)
        if cur in visited:
            continue
        visited.add(cur)
        if cur.endswith(("/", "/*")):
            continue
        edges, unres = _script_edges(view, cur, install_payload, base_views, declared=is_decl)
        unresolved.extend(unres)
        for nxt, src in edges:
            if nxt not in direct:
                indirect.setdefault(nxt, src)
            if nxt not in visited:
                queue.append((nxt, False))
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


def _text_match(body: str, changed: set[str]) -> str | None:
    for c in sorted(changed):
        base = os.path.basename(c)
        if c in body or (len(base) >= 5 and re.search(rf"(?<![A-Za-z0-9_.-]){re.escape(base)}(?![A-Za-z0-9_.-])", body)):
            return c
    return None


def _check_inventory(root: str) -> int:
    errs: list[str] = []
    enf_path = Path(root) / "tests/enforcement.sh"
    reg_path = Path(root) / "docs/cascade/regress.md"
    deps_path = Path(root) / "tests/lib/select_deps.json"
    for p in (enf_path, reg_path, deps_path):
        if not p.is_file():
            errs.append(f"missing required file: {p.relative_to(root)}")
    if not errs:
        _, enf_checks, _, enf_errs = parse_enforcement_inventory(enf_path.read_text(encoding="utf-8", errors="replace"))
        errs.extend(f"enforcement block error: {e}" for e in enf_errs)
        reg_items = _parse_regress(reg_path.read_text(encoding="utf-8", errors="replace"))
        try:
            cfg = json.loads(deps_path.read_text(encoding="utf-8"))
        except ValueError as exc:
            errs.append(f"corrupt select_deps.json: {exc}")
            cfg = None
        if isinstance(cfg, dict) and isinstance(cfg.get("enforcement"), dict) and isinstance(cfg.get("regress"), dict):
            live_enf = {c["id"] for c in enf_checks}
            map_enf = set(cfg["enforcement"])
            for tid in sorted(live_enf - map_enf):
                errs.append(f"missing enforcement record in select_deps.json: {tid}")
            for tid in sorted(map_enf - live_enf):
                errs.append(f"extra enforcement record in select_deps.json: {tid}")
            for tid, rec in sorted(cfg["enforcement"].items()):
                if not isinstance(rec, dict) or rec.get("complete") is not True:
                    errs.append(f"incomplete enforcement record in select_deps.json: {tid}")
            live_reg = {r["id"] for r in reg_items}
            map_reg = set(cfg["regress"])
            for cmd in sorted(live_reg - map_reg):
                errs.append(f"missing regress record in select_deps.json: {cmd}")
            for cmd in sorted(map_reg - live_reg):
                errs.append(f"extra regress record in select_deps.json: {cmd}")
            for cmd, rec in sorted(cfg["regress"].items()):
                if not isinstance(rec, dict) or rec.get("complete") is not True:
                    errs.append(f"incomplete regress record in select_deps.json: {cmd}")
            for grp in cfg.get("shared_groups", []):
                for tid in grp:
                    if tid not in live_enf:
                        errs.append(f"invalid shared_groups member: {tid}")
            for item in cfg.get("install_payload", []):
                if item.endswith("/*"):
                    d = Path(root) / item[:-2]
                    if not d.is_dir() or not any(x.is_file() for x in d.iterdir()):
                        errs.append(f"invalid install_payload glob: {item}")
                elif item.endswith("/"):
                    if not (Path(root) / item.rstrip("/")).is_dir():
                        errs.append(f"missing install_payload dir: {item}")
                elif not (Path(root) / item).is_file():
                    errs.append(f"missing install_payload file: {item}")
        elif cfg is not None:
            errs.append("malformed select_deps.json schema")
    if errs:
        for e in errs:
            print(f"INVENTORY FAIL  {e}", file=sys.stderr)
    else:
        print(f"INVENTORY ok  enforcement={len(enf_checks)}  regress={len(reg_items)}")
    return 1 if errs else 0


def _emit_json(base_label: str, diff_fp: str, changed: set[str], category: str, mode: str, unproven: str, unmapped: list[str], blocks: list[dict], results: list[dict]) -> None:
    sel = sum(1 for r in results if r["status"] == "selected")
    exc = sum(1 for r in results if r["status"] == "excluded")
    unk = sum(1 for r in results if r["status"] == "unknown")
    payload = {
        "version": 1,
        "base": base_label,
        "diff_fp": diff_fp,
        "changed": sorted(changed),
        "category": category,
        "mode": mode,
        "unproven": unproven,
        "unmapped": unmapped,
        "enforcement_blocks": blocks,
        "items": results,
        "summary": {"total": len(results), "selected": sel, "excluded": exc, "unknown": unk, "effective": sel + unk},
    }
    payload["payload_digest"] = compute_payload_digest(payload)
    print(json.dumps(payload, indent=2))


def main(argv: list[str]) -> None:
    ap = argparse.ArgumentParser(prog="tests/select.sh")
    ap.add_argument("default_root", nargs="?", default=".")
    ap.add_argument("--root", dest="root", default="")
    ap.add_argument("--base", default="")
    ap.add_argument("--extra-base", dest="extra_base", default="")
    ap.add_argument("--diff-range", dest="diff_range", default="")
    ap.add_argument("--json", dest="as_json", action="store_true")
    ap.add_argument("--check-inventory", dest="check_inv", action="store_true")
    ns = ap.parse_args(argv)
    root = os.path.abspath(ns.root if ns.root else ns.default_root)
    if ns.check_inv:
        raise SystemExit(_check_inventory(root))

    base_label, rev, base_revs, changed, enf_lines, reg_lines, diff_fp, unproven = _collect_diff(root, ns.base, ns.diff_range, ns.extra_base)
    view = _RepoView(root, rev)
    base_views = [_RepoView(root, r) for r in base_revs]
    header_end, enf_checks, enf_blocks, enf_errs = parse_enforcement_inventory(view.read_text("tests/enforcement.sh"))
    reg_items = _parse_regress(view.read_text("docs/cascade/regress.md"))
    if enf_errs and not unproven:
        unproven = f"enforcement inventory error: {enf_errs[0]}"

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

    category = classify_category(root, changed, unproven)
    if unproven or deps_cfg is None:
        if ns.as_json:
            full_items = [
                {"id": c["id"], "kind": "enforcement", "status": "unknown", "reason_type": "unproven-scope",
                 "source": f"tests/enforcement.sh:{c['line']}", "reason": unproven}
                for c in enf_checks
            ] + [
                {"id": r["id"], "kind": "regress", "status": "unknown", "reason_type": "unproven-scope",
                 "source": f"docs/cascade/regress.md:{r['line']}", "reason": unproven}
                for r in reg_items
            ]
            _emit_json(base_label, diff_fp, changed, category, "full", unproven, [], enf_blocks, full_items)
            return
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
            else:
                indirect, unresolved = _follow_deps(view, direct, install_payload, base_views)
                for d in indirect:
                    matched_paths.update(_match_all(d, changed))
                if (hit_ind := next(((d, src, m) for d, src in indirect.items() for m in [_match_dep(d, changed)] if m), None)):
                    row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "indirect-dependency",
                           "source": hit_ind[1], "reason": f"indirect dependency {hit_ind[0]} matched {hit_ind[2]}"}
                elif unresolved:
                    row = {"id": tid, "kind": "enforcement", "status": "unknown", "reason_type": "unproven-scope",
                           "source": f"tests/enforcement.sh:{c['line']}", "reason": f"unresolved dependency {unresolved[0]}"}
                elif (tm := _text_match(c["body"], changed)):
                    matched_paths.add(tm)
                    row = {"id": tid, "kind": "enforcement", "status": "selected", "reason_type": "text-match",
                           "source": f"tests/enforcement.sh:{c['line']}", "reason": f"advisory text match on {tm}"}
                else:
                    row = {"id": tid, "kind": "enforcement", "status": "excluded", "reason_type": "none",
                           "source": f"tests/enforcement.sh:{c['line']}", "reason": "no matching dependency"}
        results.append(row)

    # Fixed-point propagation across shared column-zero enforcement blocks and `after` ordering dependencies (F08, C23)
    row_by_enf = {r["id"]: r for r in results}
    prop = True
    while prop:
        prop = False
        for blk in enf_blocks:
            block_members = blk["checks"]
            trig = next((m for m in block_members if row_by_enf[m]["status"] in ("selected", "unknown")), None)
            if trig:
                for gid in block_members:  # shared-block peer promotion
                    if row_by_enf[gid]["status"] == "excluded":
                        row_by_enf[gid].update(status="selected", reason_type="direct-dependency", reason=f"shared enforcement block with {trig}")
                        prop = True
        for c in enf_checks:
            tid = c["id"]
            if row_by_enf[tid]["status"] == "excluded":
                rec = enf_recs.get(tid) or {}
                ah = next((a for a in rec.get("after", []) if a in row_by_enf and row_by_enf[a]["status"] in ("selected", "unknown")), None)
                if ah:
                    row_by_enf[tid].update(status="selected", reason_type="direct-dependency", reason=f"ordered after selected check {ah}")
                    prop = True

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
        indirect, unresolved = _follow_deps(view, direct, install_payload, base_views)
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
                            "source": f"docs/cascade/regress.md:{lno}", "reason": f"unresolved dependency {unresolved[0]}"})
            continue
        results.append({"id": cmd, "kind": "regress", "status": "excluded", "reason_type": "none",
                        "source": f"docs/cascade/regress.md:{lno}", "reason": "no matching dependency"})

    unmapped = sorted(p for p in changed if p not in matched_paths and not is_inert_doc(p) and p not in HOP_BOOKKEEPING)
    if unmapped:
        for r in results:
            if r["status"] == "excluded":
                r["status"] = "unknown"
                r["reason_type"] = "unproven-scope"
                r["reason"] = f"unmapped changed file {unmapped[0]}"

    if ns.as_json:
        _emit_json(base_label, diff_fp, changed, category, "diff", "", unmapped, enf_blocks, results)
        return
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
