"""T142/T143/T144/T145. Law discovery review, decisions, planned impact, and execution reconciliation."""
from __future__ import annotations

import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Optional

import affected
import laws

STATE = "docs/cascade/hop-state.md"
ENVELOPE = "docs/cascade/envelope.md"
DECISIONS = "docs/cascade/discovery-decisions.md"
REGRESS = "docs/cascade/regress.md"
WRAPPER = "tests/discovery.sh"
READER = "tests/lib/discovery.py"
HOOK = ".githooks/pre-commit"
EDIT_RE = re.compile(r"<EDIT>(.*?)</EDIT>", re.S)
PLACEHOLDERS = {"TODO", "TBD", "N/A", "UNKNOWN"}
LAW_TIMEOUT = 60
MAX_IMPACT_ROWS = 100
CONF_RANK = {"direct": 0, "dependency": 1, "unknown": 2, "hint": 3}
CONF_PREFIX = {"direct": "IMP", "dependency": "IMP", "unknown": "UNK", "hint": "HNT"}
STOPWORDS = {"docs", "cascade", "tests", "plan", "spec", "init", "main", "index", "test", "json", "file", "path", "true", "false"}
EXEC_EXEMPT = ("docs/cascade/goal.md", "docs/cascade/regress.md", "docs/cascade/hop-state.md",
               "docs/cascade/05b-briefs.md", "docs/cascade/05b-briefs-archive.md")
EXEC_EXEMPT_PREFIX = (".cascade/",)
HOP_LINE_RE = re.compile(r"^CURRENT_(HOP|STAGE|SLICE):.*$", re.M)


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def git(*args):
    return subprocess.check_output(["git", "--literal-pathspecs", *args], timeout=30)


def norm_text(s: str) -> str:
    return " ".join(s.strip().split())


def concrete(val) -> bool:
    return (isinstance(val, str) and bool(val.strip())
            and val.strip().upper() not in PLACEHOLDERS
            and not re.fullmatch(r"\{\{.*\}\}", val.strip(), re.S))


class Snapshot:
    """Read literal Git paths. Index objects are independent of unstaged changes."""

    def __init__(self, rev: Optional[str], *paths):
        # None selects the index, an empty string selects the tracked working copy.
        self.rev = rev
        self.files = {}
        listing = git("ls-tree", "-rz", rev, "--", *paths) if rev else git("ls-files", "-sz", "--", *paths)
        for row in listing.split(b"\0"):
            if row:
                meta, path = row.split(b"\t", 1)
                mode, second, third = meta.decode().split()
                self.files[path.decode(errors="surrogateescape")] = (mode, third if rev else second)

    def read_bytes(self, path):
        mode, oid = self.files.get(path, ("", ""))
        require(mode in ("100644", "100755"), f"missing or non-regular tracked file {path}")
        if self.rev == "":
            target = Path(path)
            require(target.resolve() == Path.cwd() / target and target.is_file(), f"unsafe path {path}")
            return target.read_bytes()
        return git("cat-file", "blob", oid)

    def read(self, path):
        return self.read_bytes(path).decode()

    def state(self):
        path = STATE if STATE in self.files else ENVELOPE
        return fields(self.read(path)) if path in self.files else ("", "", "")

    def active_law_records(self):
        with tempfile.TemporaryDirectory() as tmp:
            envelope = Path(tmp) / ENVELOPE
            folder = envelope.parent / "laws"
            folder.mkdir(parents=True)
            envelope.write_text(self.read(ENVELOPE), encoding="utf-8")
            for path in self.files:
                if re.fullmatch(r"docs/cascade/laws/[^/]+\.md", path) and not path.endswith("/README.md"):
                    (Path(tmp) / path).write_text(self.read(path), encoding="utf-8")
            return [d for d in laws.load(str(envelope))
                    if not laws._blank(d["check"]) and not laws._blank(d["break"])]

    def active_laws(self):
        return {d["id"] for d in self.active_law_records()}

    def evidence(self, key, refs):
        require(isinstance(refs, list) and refs, key)
        for ref in refs:
            require(isinstance(ref, str), key)
            path, _, line = ref.rpartition(":")
            require(re.fullmatch("[1-9][0-9]*", line) and path in self.files
                    and not path.startswith("/") and ".." not in path.split("/"), f"{key} {ref}")
            try:
                require(int(line) <= len(self.read(path).splitlines()), ref)
            except (OSError, ValueError, RuntimeError) as exc:
                raise ValueError(f"{key} {ref}: {exc}") from exc

    def materialize(self, dst: Path):
        for path, (mode, _) in self.files.items():
            if mode not in ("100644", "100755"):
                continue
            target = dst / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(self.read_bytes(path))
            if mode == "100755":
                target.chmod(0o755)


def fields(text):
    result = []
    for key in ("HOP", "STAGE", "SLICE"):
        values = re.findall(rf"^CURRENT_{key}:(.*)$", text, re.M)
        require(len(values) <= 1, f"duplicate CURRENT_{key}")
        result.append(values[0].strip() if values else "")
    return result[0].upper(), result[1], result[2]


def due(state):
    commits = git("log", "--first-parent", "--format=%H", "--", STATE, ENVELOPE).split()
    opening = None
    for sha in commits:
        snap = Snapshot(sha.decode(), STATE, ENVELOPE, WRAPPER, HOOK)
        if snap.state() != state:
            break
        opening = snap
    else:
        require(git("rev-parse", "--is-shallow-repository").strip() == b"false",
                "incomplete history, fetch the opening commit")
    require(opening, "no committed GENERATE opening for this slice")
    hook = opening.read(HOOK) if HOOK in opening.files else ""
    return WRAPPER in opening.files or any(path in hook for path in (WRAPPER, READER))


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "duplicate JSON key")
    return result


def section(text, optional=False, heading="## Law discovery"):
    count = 0
    active = False
    fence = ""
    blocks = []
    for line in text.splitlines():
        if fence:
            if re.fullmatch(r" {0,3}" + fence[0] + "{%d,}" % len(fence) + r"\s*", line):
                fence = ""
                if capture:
                    blocks.append("\n".join(body))
            elif capture:
                body.append(line)
            continue
        match = re.match(r" {0,3}(`{3,}|~{3,})(.*)", line)
        if match:
            fence, info = match.groups()
            capture = active and info.strip() == "json"
            body = []
        elif re.match(r"^#{1,2} ", line):
            active = line.rstrip() == heading
            count += int(active)
    if optional and count == 0:
        return None
    require(count == 1 and len(blocks) == 1, f"missing or duplicate {heading[3:]} section or JSON fence")
    require(len(blocks[0].encode()) <= 16384, "JSON exceeds 16 KiB")
    return json.loads(blocks[0], object_pairs_hook=unique)


def schema(obj, keys, strings, extra_ok=()):
    require(isinstance(obj, dict), "expected JSON object")
    expected = set(keys.split()) | (set(extra_ok) & obj.keys())
    diff = expected ^ obj.keys()
    require(not diff, "missing or unknown fields " + ", ".join(sorted(diff)))
    for key in strings.split():
        require(concrete(obj[key]), key)


def finding_group(item: dict) -> str:
    subj = norm_text(item["subject"]).lower()
    prop = norm_text(item["property"]).lower()
    slug = re.sub(r"[^a-z0-9._-]+", "-", subj).strip("-") or "finding"
    digest = hashlib.sha256(json.dumps([subj, prop], ensure_ascii=True, separators=(",", ":")).encode()).hexdigest()[:12]
    return f"{slug}:{digest}"


def applicable_laws(snap: Snapshot, row: dict, item: dict) -> list[dict]:
    refs = {r.rpartition(":")[0] for r in list(row["examined"]) + list(item["evidence"])}
    cited = set(row["laws"])
    matched = []
    for rec in snap.active_law_records():
        entries = laws.path_entries(rec["path"])
        hit = rec["id"] in cited or not entries or any(
            ep in refs or any(r.startswith(ep.rstrip("/") + "/") for r in refs) for ep, _ in entries
        )
        if hit:
            matched.append({
                "id": rec["id"],
                "law": norm_text(rec["law"]),
                "check": norm_text(rec["check"]),
                "breaks": [norm_text(b) for b in rec["breaks"]],
            })
    matched.sort(key=lambda d: d["id"])
    return matched


def finding_payload(snap: Snapshot, slug: str, row: dict, item: dict, allow_missing=False) -> dict:
    ev_items = []
    for ref in item["evidence"]:
        path, _, line_s = ref.rpartition(":")
        if allow_missing:
            try:
                content = snap.read(path)
                lines = content.splitlines()
                idx = int(line_s) - 1
                if idx < 0 or idx >= len(lines):
                    ev_items.append({"ref": ref, "missing": True})
                    continue
            except (ValueError, OSError):
                ev_items.append({"ref": ref, "missing": True})
                continue
        else:
            content = snap.read(path)
            lines = content.splitlines()
            idx = int(line_s) - 1
        ev_items.append({
            "ref": ref,
            "line": lines[idx],
            "file_sha256": hashlib.sha256(content.encode("utf-8")).hexdigest(),
        })
    return {
        "version": 1,
        "scope": slug,
        "subject": norm_text(item["subject"]),
        "property": norm_text(item["property"]),
        "severity": item["severity"],
        "sequence": norm_text(item["sequence"]),
        "impact": norm_text(item["impact"]),
        "interaction": norm_text(row["interaction"]),
        "check": norm_text(item["check"]),
        "twin": norm_text(item["twin"]),
        "evidence": ev_items,
        "laws": applicable_laws(snap, row, item),
    }


def finding_digest(payload: dict) -> str:
    raw = json.dumps(payload, sort_keys=True, ensure_ascii=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


def decision_raw_lines(text: str) -> list[str]:
    return [ln.strip() for b in EDIT_RE.findall(text) for ln in b.splitlines() if ln.strip().startswith("DECISION:")]


def is_subsequence(before: list[str], after: list[str]) -> bool:
    it = iter(after)
    return all(item in it for item in before)


def parse_decisions(text: str) -> list[dict]:
    outside = EDIT_RE.sub("", text)
    for ln in outside.splitlines():
        require(not ln.lstrip().startswith("DECISION:"), "unsigned DECISION outside <EDIT>")
    records = []
    seen_ids = set()
    superseded_ids = set()
    for block in EDIT_RE.findall(text):
        for raw in block.splitlines():
            s = raw.strip()
            if not s:
                continue
            require(s.startswith("DECISION:"), "unexpected text inside <EDIT>")
            obj = json.loads(s[len("DECISION:"):].strip(), object_pairs_hook=unique)
            require(isinstance(obj, dict), "expected JSON object")
            expected = {"version", "id", "group", "digest", "scope", "action", "law", "reason", "date", "supersedes"}
            diff = expected ^ obj.keys()
            require(not diff, "missing or unknown fields " + ", ".join(sorted(diff)))
            require(type(obj["version"]) is int and obj["version"] == 1, "invalid version")
            for k in ("id", "group", "scope"):
                require(concrete(obj[k]), f"placeholder or blank {k}")
            require(concrete(obj["reason"]), "placeholder or blank reason")
            require(isinstance(obj["digest"], str) and bool(re.fullmatch(r"[0-9a-f]{64}", obj["digest"])), "invalid digest")
            require(obj["action"] in ("link_law", "redesign", "decline"), "invalid action")
            if obj["action"] == "link_law":
                require(isinstance(obj["law"], str) and bool(re.fullmatch(r"D[0-9]+", obj["law"])), "invalid law")
            else:
                require(obj["law"] == "", "law must be empty")
            require(isinstance(obj["date"], str) and bool(re.fullmatch(r"\d{4}-\d{2}-\d{2}", obj["date"])), "invalid date")
            try:
                datetime.date.fromisoformat(obj["date"])
            except ValueError as exc:
                raise ValueError("invalid date") from exc
            sup = obj["supersedes"]
            require(isinstance(sup, str), "invalid supersedes")
            if sup:
                require(sup in seen_ids and sup not in superseded_ids, f"invalid supersedes {sup}")
                superseded_ids.add(sup)
            require(obj["id"] not in seen_ids, f"duplicate decision id {obj['id']}")
            seen_ids.add(obj["id"])
            records.append(obj)
    active = [r for r in records if r["id"] not in superseded_ids]
    seen_key = set()
    seen_digest = {}
    for rec in active:
        key = (rec["scope"], rec["group"], rec["digest"])
        require(key not in seen_key, f"ambiguous decision for {rec['scope']}/{rec['group']}")
        seen_key.add(key)
        prev = seen_digest.get(rec["digest"])
        require(prev is None or prev == (rec["scope"], rec["group"]), f"mismatched decision {rec['id']}")
        seen_digest[rec["digest"]] = (rec["scope"], rec["group"])
    return active


def load_decisions(snap: Snapshot) -> list[dict]:
    if DECISIONS not in snap.files:
        if snap.rev == "" and Path(DECISIONS).exists():
            raise ValueError(f"untracked {DECISIONS}")
        return []
    return parse_decisions(snap.read(DECISIONS))


def _run_law_cmd(cmd: str, cwd: Path) -> int:
    clean = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    proc = subprocess.run(["bash", "-c", cmd], cwd=str(cwd), env=clean, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=LAW_TIMEOUT)
    return proc.returncode


def verify_linked_law(snap: Snapshot, law_id: str) -> tuple[bool, str]:
    rec = next((d for d in snap.active_law_records() if d["id"] == law_id), None)
    if rec is None:
        return False, f"linked law {law_id} is not in force"
    if snap.rev == "":
        return _eval_law(rec, Path.cwd())
    with tempfile.TemporaryDirectory() as tmp:
        dst = Path(tmp)
        snap.materialize(dst)
        return _eval_law(rec, dst)


def _eval_law(rec: dict, cwd: Path) -> tuple[bool, str]:
    if _run_law_cmd(rec["check"], cwd) != 0:
        return False, f"linked law {rec['id']} validator failed"
    for brk in rec["breaks"]:
        if _run_law_cmd(brk, cwd) == 0:
            return False, f"linked law {rec['id']} red twin passed"
    return True, ""


def compute_delta(slug: str, current_payload: dict, old_digest: str) -> list[str]:
    candidates = [
        (f"docs/cascade/05b-{slug}.md", "## Law discovery"),
        (f"docs/cascade/05b-{slug}-execution-review.md", "## Execution law discovery"),
    ]
    commits = git("log", "--first-parent", "-n", "40", "--format=%H", "--",
                  candidates[0][0], candidates[1][0], ENVELOPE, "docs/cascade/laws").split()
    for sha in commits:
        old_snap = Snapshot(sha.decode())
        for spec_path, heading in candidates:
            if spec_path not in old_snap.files:
                continue
            try:
                old_row = section(old_snap.read(spec_path), optional=True, heading=heading)
            except ValueError:
                continue
            if not old_row or not isinstance(old_row.get("findings"), list):
                continue
            for item in old_row["findings"]:
                try:
                    old_payload = finding_payload(old_snap, slug, old_row, item, allow_missing=True)
                except (ValueError, KeyError):
                    continue
                if finding_digest(old_payload) == old_digest:
                    keys = ("severity", "sequence", "impact", "interaction", "evidence", "laws", "check", "twin", "property", "subject")
                    return [k for k in keys if old_payload[k] != current_payload[k]] or ["digest"]
    return ["digest"]


def resolve_occurrence(snap: Snapshot, slug: str, row: dict, item: dict, decisions: list[dict],
                       allow_missing=False, execute_laws=True):
    group = finding_group(item)
    payload = finding_payload(snap, slug, row, item, allow_missing=allow_missing)
    digest = finding_digest(payload)
    for d in decisions:
        if d["digest"] == digest and (d["scope"], d["group"]) != (slug, group):
            raise ValueError(f"mismatched decision {d['id']} for {slug}/{group}")
    exact = next((d for d in decisions if (d["scope"], d["group"], d["digest"]) == (slug, group, digest)), None)
    if exact:
        act = exact["action"]
        if act == "decline":
            return group, digest, "declined", exact["id"], "", []
        if act == "redesign":
            return group, digest, "redesign", exact["id"], f"finding {item['subject']} awaits redesign ({exact['id']})", []
        if not execute_laws:
            if exact["law"] in snap.active_laws():
                return group, digest, f"linked:{exact['law']}", exact["id"], "", []
            return group, digest, "blocked", exact["id"], f"linked law {exact['law']} is not in force", []
        ok, why = verify_linked_law(snap, exact["law"])
        if ok:
            return group, digest, f"linked:{exact['law']}", exact["id"], "", []
        return group, digest, "blocked", exact["id"], why, []
    prior = [d for d in decisions if d["scope"] == slug and d["group"] == group]
    if prior:
        last = prior[-1]
        delta = compute_delta(slug, payload, last["digest"])
        return group, digest, "reopened", last["id"], f"finding {item['subject']} reopened (stale decision {last['id']}; changed: {', '.join(delta)})", delta
    return group, digest, "pending", "", f"critical finding {item['subject']}", []


# ---------- T144: Planned impact mapping ----------

def is_planned_path(tok: str, snap: Snapshot) -> str:
    s = tok.strip()
    if not s or any(c.isspace() or c in "():=*?{}" for c in s) or s.startswith("-"):
        return ""
    p = s[2:] if s.startswith("./") else s
    return p if ("/" in p or p in snap.files or re.search(r"\.[A-Za-z0-9]{1,8}$", p)) else ""


def scope_paths_from_text(text: str, snap: Snapshot) -> tuple[bool, list[tuple[str, int]]]:
    in_sec = False
    found_sec = False
    seen = {}
    for ln, line in enumerate(text.splitlines(), 1):
        if re.match(r"^## In scope this execute[ \t]*$", line):
            in_sec = True
            found_sec = True
        elif in_sec and re.match(r"^#{1,2} ", line):
            break
        elif in_sec:
            for tok in re.findall(r"`([^`]+)`", line):
                p = is_planned_path(tok, snap)
                if p and p not in seen:
                    seen[p] = ln
    return found_sec, sorted(seen.items())


def has_slice_plan(snap: Snapshot, slug: str) -> bool:
    plan_rel = f"docs/cascade/plans/05b-{slug}.md"
    spec_rel = f"docs/cascade/05b-{slug}.md"
    return plan_rel in snap.files or (
        spec_rel in snap.files and bool(re.search(r"^## In scope this execute[ \t]*$", snap.read(spec_rel), re.M))
    )


def extract_planned_paths(snap: Snapshot, slug: str) -> tuple[str, list[tuple[str, int]]]:
    for rel in (f"docs/cascade/plans/05b-{slug}.md", f"docs/cascade/05b-{slug}.md"):
        if rel in snap.files:
            found, items = scope_paths_from_text(snap.read(rel), snap)
            if found:
                require(items, f"no planned paths in {rel}")
                return rel, items
    raise ValueError(f"missing plan section ## In scope this execute for {slug}")


def impact_base(state: tuple[str, str, str]) -> tuple[str, bool]:
    head_sha = git("rev-parse", "HEAD").decode().strip()
    shallow = git("rev-parse", "--is-shallow-repository").strip() == b"true"
    open_sha = ""
    for raw in git("log", "--first-parent", "--format=%H", "--", STATE, ENVELOPE).split():
        s = raw.decode()
        if Snapshot(s, STATE, ENVELOPE).state() != state:
            return open_sha or head_sha, shallow
        open_sha = s
    return (head_sha if shallow else open_sha or head_sha), shallow


def accepted_specs(snap: Snapshot) -> set[str]:
    acc: set[str] = set()
    m = re.search(r"^## Accepted artifacts\b(.*?)(?=^## |\Z)", snap.read(ENVELOPE), re.S | re.M)
    if m:
        acc.update(p for block in EDIT_RE.findall(m.group(1)) for p in re.findall(r"docs/cascade/[^\s,)]+", block))
    raw = git("log", "-p", "--reverse", "--format=tformat:@@COMMIT", "-400", "--", STATE, ENVELOPE).decode(errors="replace")
    states = [("", "", "")]
    cur = {"CURRENT_HOP": "", "CURRENT_STAGE": "", "CURRENT_SLICE": ""}
    for line in raw.splitlines() + ["@@COMMIT"]:
        if line == "@@COMMIT":
            st = (cur["CURRENT_HOP"].upper(), cur["CURRENT_STAGE"], cur["CURRENT_SLICE"])
            if st != states[-1]:
                states.append(st)
        else:
            fm = re.match(r"^\+(CURRENT_HOP|CURRENT_STAGE|CURRENT_SLICE):[ \t]*(.*?)[ \t]*$", line)
            if fm:
                cur[fm.group(1)] = fm.group(2)
    for a, b in zip(states, states[1:]):
        if a[0] == "EXECUTE" and a[1] == "05b" and not (b[1:] == a[1:] and b[0] in ("EXECUTE", "GENERATE")):
            acc.add(f"docs/cascade/05b-{a[2]}.md")
    return acc


def impact_module_map(snap: Snapshot, active_recs: list[dict]) -> tuple[dict | None, str]:
    entries = ({"./gradlew"} if "gradlew" in snap.files else set()) | {
        toks[0] for rec in active_recs for toks in [rec["check"].split()] if toks and toks[0] in ("./gradlew", "gradle")
    }
    if not entries:
        return None, "non-Gradle project (no module dependency map)"
    if snap.rev != "":
        for path in sorted(snap.files):
            if path == "gradlew" or affected.is_build_logic(path):
                disk = Path(path)
                if not disk.is_file() or disk.read_bytes() != snap.read_bytes(path):
                    return None, f"tracked Gradle build file differs from snapshot: {path}"
    return affected.module_map(str(Path.cwd()), entries)


def _path_hit(planned_set: set[str], target: str) -> bool:
    return (target in planned_set
            or any(p.endswith("/") and target.startswith(p) for p in planned_set)
            or any(target.endswith("/") and p.startswith(target) for p in planned_set))


def _in_dir(path: str, d: str) -> bool:
    return bool(d) and (path == d or path.startswith(d + "/"))


def _cmd_paths_and_mods(cmd: str, snap: Snapshot) -> tuple[list[str], list[str]]:
    paths, mods = [], []
    for tok in re.findall(r"[^\s'\";]+", cmd):
        if tok.startswith(":") and tok.count(":") >= 2:
            mods.append(tok[:tok.rfind(":")])
        else:
            p = is_planned_path(tok, snap)
            if p:
                paths.append(p)
    return paths, mods


def _row_id(confidence: str, rel: str, source: str, target: str) -> str:
    h = hashlib.sha256(json.dumps([confidence, rel, source, target], separators=(",", ":")).encode()).hexdigest()[:8]
    return f"{CONF_PREFIX[confidence]}-{h}"


def compute_plan_impact(snap: Snapshot, slug: str) -> dict:
    require(ENVELOPE in snap.files, f"missing required {ENVELOPE}")
    active_recs = snap.active_law_records()
    plan_path, planned = extract_planned_paths(snap, slug)
    planned_set = {p for p, _ in planned}
    base_sha, is_shallow = impact_base(("GENERATE", "05b", slug))
    accepted = accepted_specs(snap)
    decisions = load_decisions(snap)
    projects, map_why = impact_module_map(snap, active_recs)

    rows_by_key: dict[tuple[str, str, str, str], dict] = {}

    def add(conf: str, rel: str, src: str, tgt: str, reason: str, severity: str = ""):
        key = (conf, rel, src, tgt)
        if key not in rows_by_key:
            rows_by_key[key] = {
                "id": _row_id(conf, rel, src, tgt),
                "confidence": conf,
                "rel": rel,
                "source": src,
                "target": tgt,
                "reason": norm_text(reason),
                "severity": severity,
            }

    if is_shallow:
        add("unknown", "ambiguous-status", f"{STATE}:1", "git-history",
            "shallow history hides slice opening and acceptance history")

    owned_mods: set[str] = set()
    reached_mods: set[str] = set()
    reached_dirs: set[str] = set()
    if projects is None:
        add("unknown", "missing-map", f"{plan_path}:1", "module-map", map_why)
    else:
        for p, ln in planned:
            own = affected.owner(p, projects)
            if not own:
                if not affected.is_docs(p):
                    add("unknown", "unmapped-path", f"{plan_path}:{ln}", p, f"planned path {p} maps to no module")
            else:
                owned_mods.add(own)
                fwd, _ = affected.closure(own, projects)
                rev = {m for m in projects if m != own and own in (affected.closure(m, projects)[0] or set())}
                for dep in sorted(((fwd or set()) | rev) - {own}):
                    reached_mods.add(dep)
                    if projects[dep][0]:
                        reached_dirs.add(projects[dep][0])
                    add("dependency", "module-dependency", f"{plan_path}:{ln}", dep, f"{own} reaches {dep} via module dependency")

    # Laws & shards
    root_s = str(Path.cwd())
    for rec in active_recs:
        rel_src = rec["source"][rec["source"].index("docs/cascade/"):] if "docs/cascade/" in rec["source"] else ENVELOPE
        gpaths = [ep for ep, _ in laws.path_entries(rec["path"])]
        lmod, _ = affected.module_of(rec["check"], root_s)
        law_mods = ({lmod} if lmod else set()) | {
            m for gp in gpaths for m, (d, _) in (projects or {}).items() if _in_dir(gp, d)
        }
        if not gpaths and not lmod:
            add("direct", "law-global", rel_src, rec["id"], f"global law {rec['id']} applies to all changes")
        elif any(_path_hit(planned_set, gp) for gp in gpaths):
            add("direct", "law-path", rel_src, rec["id"], f"planned path matches {rec['id']} path")
        elif law_mods & owned_mods:
            add("direct", "law-module", rel_src, rec["id"], f"planned module is guarded by {rec['id']}")
        elif law_mods & reached_mods:
            add("dependency", "law-dependency", rel_src, rec["id"], f"reached dependency touches law {rec['id']}")

    # Prior specs & static pending proposals (execute_laws=False -> zero execution)
    impacted_slices: set[str] = {slug}
    matched_docs: set[str] = set()
    for path in sorted(snap.files):
        m = re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)\.md", path)
        if m and m.group(1) != slug:
            other = m.group(1)
            row = section(snap.read(path), optional=True)
            if row:
                cited = [r.rpartition(":")[0] for r in list(row.get("examined") or [])] + [
                    r.rpartition(":")[0] for item in (row.get("findings") or []) for r in list(item.get("evidence") or [])
                ]
                other_plan = f"docs/cascade/plans/05b-{other}.md"
                if other_plan in snap.files:
                    cited += [p for p, _ in scope_paths_from_text(snap.read(other_plan), snap)[1]]
                direct_hit = any(_path_hit(planned_set, c) for c in cited)
                dep_hit = not direct_hit and any(_in_dir(c, d) for c in cited for d in reached_dirs)
                if direct_hit or dep_hit:
                    matched_docs.add(path)
                    if path in accepted:
                        impacted_slices.add(other)
                        add("direct" if direct_hit else "dependency", "accepted-spec", path, path,
                            f"accepted spec {other} shares {'path' if direct_hit else 'dependency module'}")
                    elif is_shallow:
                        add("unknown", "ambiguous-status", path, path, f"shallow history hides acceptance status of {other}")
                    else:
                        add("hint", "draft-spec", path, path, f"unaccepted draft spec {other} shares path")
                for item in row.get("findings") or []:
                    group, _, status, _, _, _ = resolve_occurrence(snap, other, row, item, decisions, allow_missing=True, execute_laws=False)
                    if status in ("pending", "reopened", "redesign", "blocked"):
                        ev_paths = [r.rpartition(":")[0] for r in item["evidence"]]
                        if any(_path_hit(planned_set, ep) for ep in ev_paths):
                            add("direct", "pending-proposal", path, group,
                                f"{item['severity']} pending proposal from {other} on planned path", severity=item["severity"])
                        elif any(_in_dir(ep, d) for ep in ev_paths for d in reached_dirs):
                            add("dependency", "pending-dependency", path, group,
                                f"{item['severity']} pending proposal from {other} on dependency", severity=item["severity"])

    # Locked decisions in envelope.md
    in_locked = False
    in_edit = False
    for ln, line in enumerate(snap.read(ENVELOPE).splitlines(), 1):
        if re.match(r"^## Locked decisions\b", line):
            in_locked = True
        elif in_locked and re.match(r"^## ", line):
            break
        elif in_locked:
            if "<EDIT>" in line:
                in_edit = True
            if in_edit and "{{" not in line and any(p in line for p in planned_set):
                add("direct", "locked-decision", f"{ENVELOPE}:{ln}", f"{ENVELOPE}:{ln}", "locked decision names planned path")
            if "</EDIT>" in line:
                in_edit = False

    # Signed discovery decisions
    for d in decisions:
        if d["scope"] in impacted_slices:
            add("direct", "discovery-decision", DECISIONS, d["id"],
                f"signed {d['action']} decision for {d['scope']}/{d['group']}")

    # Regression commands (static parse only, NEVER executed)
    if REGRESS in snap.files:
        for ln, line in enumerate(snap.read(REGRESS).splitlines(), 1):
            if line.startswith("REGRESS:"):
                rpaths, rmods = _cmd_paths_and_mods(line[len("REGRESS:"):].strip(), snap)
                if any(_path_hit(planned_set, rp) for rp in rpaths) or any(rm in owned_mods for rm in rmods):
                    add("direct", "regression-command", f"{REGRESS}:{ln}", f"{REGRESS}:{ln}",
                        "regression command references planned path or module")
                elif any(rm in reached_mods for rm in rmods) or any(_in_dir(rp, d) for rp in rpaths for d in reached_dirs):
                    add("dependency", "regression-dependency", f"{REGRESS}:{ln}", f"{REGRESS}:{ln}",
                        "regression command references dependency module")

    # Advisory text hints
    terms = {
        tok for src in list(planned_set) + list(reached_mods)
        for tok in re.findall(r"[A-Za-z0-9]{4,}", Path(src).stem.lower()) if tok not in STOPWORDS
    }
    skip_docs = matched_docs | {ENVELOPE, STATE, DECISIONS, REGRESS, "docs/cascade/05b-briefs.md", "docs/cascade/05b-briefs-archive.md"}
    skip_pref = (f"docs/cascade/05b-{slug}", f"docs/cascade/plans/05b-{slug}", "docs/cascade/laws/")
    for path in sorted(snap.files):
        if path.startswith("docs/") and path.endswith(".md") and path not in skip_docs and not path.startswith(skip_pref):
            low = snap.read(path).lower()
            hit_term = next((t for t in sorted(terms) if re.search(rf"\b{re.escape(t)}\b", low)), "")
            if hit_term:
                add("hint", "text-hint", path, path, f"advisory text match on term {hit_term}")

    rows = sorted(rows_by_key.values(), key=lambda r: (CONF_RANK[r["confidence"]], r["rel"], r["target"], r["source"], r["id"]))
    if len(rows) > MAX_IMPACT_ROWS:
        dropped = rows[MAX_IMPACT_ROWS:]
        rows = rows[:MAX_IMPACT_ROWS]
        rows.append({
            "id": _row_id("unknown", "truncated", f"{plan_path}:1", "impact-rows"),
            "confidence": "unknown",
            "rel": "truncated",
            "source": f"{plan_path}:1",
            "target": "impact-rows",
            "reason": f"truncated {len(dropped)} trailing row(s) above {MAX_IMPACT_ROWS}",
            "severity": "",
        })

    canon_rows = [{k: r[k] for k in ("id", "confidence", "rel", "source", "target", "reason")} for r in rows]
    digest = hashlib.sha256(json.dumps({
        "version": 1,
        "slice": slug,
        "base": base_sha,
        "planned_paths": [p for p, _ in planned],
        "rows": canon_rows,
    }, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()
    return {"slice": slug, "base": base_sha, "digest": digest, "rows": rows}


def validate_impact(snap: Snapshot, slug: str, row: dict) -> None:
    if not has_slice_plan(snap, slug) and "impact" not in row:
        return
    imp = compute_plan_impact(snap, slug)
    block = row.get("impact")
    require(isinstance(block, dict) and set(block.keys()) == {"digest", "dispositions"},
            "impact must contain digest and dispositions")
    require(block["digest"] == imp["digest"], f"stale impact digest (expected {imp['digest']})")
    disps = block["dispositions"]
    require(isinstance(disps, dict), "impact dispositions must be an object")
    by_id = {r["id"]: r for r in imp["rows"]}
    for k in disps:
        require(k in by_id, f"unknown impact disposition {k}")
    for r in imp["rows"]:
        if r["confidence"] != "hint":
            rid = r["id"]
            require(rid in disps, f"missing impact disposition {rid} ({r['rel']} {r['target']})")
            d = disps[rid]
            require(isinstance(d, dict) and concrete(d.get("reason")), f"placeholder or blank impact reason for {rid}")
            st = d.get("status")
            if r["confidence"] == "unknown":
                require(st == "scope_reviewed", f"unknown impact row {rid} requires status scope_reviewed")
            else:
                require(st in ("covered", "finding", "unrelated"), f"invalid impact status for {rid}")
                if st == "finding":
                    require(concrete(d.get("subject")) and d["subject"] in {i["subject"] for i in row["findings"]},
                            f"impact finding disposition {rid} requires matching subject in findings")
                elif st == "covered" and r["rel"].startswith("law-"):
                    require(r["target"] in row["laws"], f"law row {rid} covered requires citing {r['target']} in laws")
                elif st == "unrelated" and r["rel"] in ("pending-proposal", "pending-dependency") and r.get("severity") == "critical":
                    require(False, f"critical pending proposal {rid} cannot be dismissed as unrelated")


def validate(snap, slug):
    require(re.fullmatch(r"[A-Za-z0-9._-]+", slug), "slice")
    path = f"docs/cascade/05b-{slug}.md"
    require(path in snap.files, f"no spec doc for slice {slug}")
    row = section(snap.read(path))
    schema(row, "version slice phase examined laws interaction verdict reason findings",
           "interaction reason", extra_ok=("impact",))
    require(type(row["version"]) is int and row["version"] == 1, "version")
    require(row["slice"] == slug, "slice")
    require(row["phase"] == "design", "phase")
    snap.evidence("examined", row["examined"])
    ids = row["laws"]
    active = snap.active_laws()
    require(isinstance(ids, list) and all(isinstance(i, str) and i in active for i in ids)
            and len(set(ids)) == len(ids), "laws must cite unique in-force IDs")
    verdict = row["verdict"]
    require(verdict in ("clear", "covered", "conflict", "proposed"), "verdict")
    require(verdict not in ("covered", "conflict") or ids, "laws required for " + verdict)
    require(verdict != "conflict", "conflict with " + ", ".join(ids))
    findings = row["findings"]
    require(isinstance(findings, list) and bool(findings) == (verdict == "proposed"), "findings")
    decisions = load_decisions(snap)
    subjects = set()
    for item in findings:
        schema(item, "subject severity property sequence impact evidence check twin",
               "subject property sequence impact check twin")
        require(item["subject"] not in subjects, "duplicate subject")
        subjects.add(item["subject"])
        require(item["severity"] in ("advisory", "critical"), "severity")
        snap.evidence("evidence", item["evidence"])
        _, _, status, _, reason, _ = resolve_occurrence(snap, slug, row, item, decisions)
        if item["severity"] == "critical":
            require(status == "declined" or status.startswith("linked:"), reason)
    validate_impact(snap, slug, row)


def review(args):
    require(args in (["review"], ["review", "--head"], ["review", "--edge"]), "usage: review [--head|--edge]")
    if "--edge" in args:
        snap = Snapshot(None)
        after = snap.state()
        if after[:2] != ("EXECUTE", "05b"):
            return "n/a"
        before = Snapshot("HEAD", STATE, ENVELOPE).state()
        if before == after:
            return "n/a"
        require(before == ("GENERATE", "05b", after[2]), "missing matching GENERATE opening")
    else:
        snap = Snapshot("HEAD" if "--head" in args else "")
        before = snap.state()
        if before[:2] != ("GENERATE", "05b"):
            return "n/a"
    if not due(before):
        return "n/a (opened before discovery)"
    require(Path(WRAPPER).is_file(), "missing tests/discovery.sh, reinstall pack")
    for reader in (WRAPPER, READER):
        require(snap.read(reader).strip(), "missing reader, reinstall pack")
    validate(snap, before[2])
    return "PASS"


def impact(args):
    if len(args) >= 2 and args[1] == "--diff":
        return impact_diff(args)
    require(args in (["impact", "--plan"], ["impact", "--plan", "--head"], ["impact", "--plan", "--edge"]),
            "usage: impact --plan|--diff [--head|--edge]")
    if "--edge" in args:
        snap = Snapshot(None)
        after = snap.state()
        require(after[:2] == ("EXECUTE", "05b"), "usage: impact --plan --edge requires EXECUTE 05b transition")
        slug = after[2]
    else:
        snap = Snapshot("HEAD" if "--head" in args else "")
        cur = snap.state()
        require(cur[:2] == ("GENERATE", "05b"), "usage: impact --plan requires GENERATE 05b hop")
        slug = cur[2]
    imp = compute_plan_impact(snap, slug)
    rows = imp["rows"]
    req_n = sum(1 for r in rows if r["confidence"] in ("direct", "dependency"))
    hint_n = sum(1 for r in rows if r["confidence"] == "hint")
    unk_n = sum(1 for r in rows if r["confidence"] == "unknown")
    lines = [f"IMPACT  slice={imp['slice']}  base={imp['base']}  digest={imp['digest']}  required={req_n}  hints={hint_n}  unknowns={unk_n}"]
    for r in rows:
        lines.append(f"ROW     {r['id']}  confidence={r['confidence']}  rel={r['rel']}  source={r['source']}  target={r['target']}  reason={r['reason']}")
    return "\n".join(lines)


# ---------- T145: Execution diff impact & review-exec ----------

def _exec_review_path(slug: str) -> str:
    return f"docs/cascade/05b-{slug}-execution-review.md"


def _content_hash(prefix: str, text: str) -> str:
    return f"{prefix}:{hashlib.sha256(norm_text(text).encode('utf-8')).hexdigest()[:12]}"


def _strip_hop_fields(text: str) -> str:
    return HOP_LINE_RE.sub("", text)


def _oracle_paths(snap: Snapshot, slug: str) -> set[str]:
    rel = f"docs/cascade/05b-{slug}.oracle"
    if rel not in snap.files:
        return set()
    return {
        m.group(1).strip()
        for line in snap.read(rel).splitlines()
        for m in [re.match(r"^[0-9a-f]{64}\s+(.+)$", line.strip())]
        if m
    }


def _env_hop_state(snap: Snapshot) -> tuple[str, str, str]:
    override = (os.environ.get("CASCADE_HOPSTATE") if STATE in snap.files else os.environ.get("CASCADE_ENVELOPE")) or ""
    if override and Path(override).is_file():
        return fields(Path(override).read_text(encoding="utf-8", errors="replace"))
    return snap.state()


def _exec_bases(state: tuple[str, str, str], hop_text: Optional[str] = None) -> tuple[Optional[str], Optional[str], str]:
    root = str(Path.cwd())
    key = "CASCADE_HOPSTATE" if Path(STATE).is_file() else "CASCADE_ENVELOPE"
    old_vals = {k: os.environ.get(k) for k in ("CASCADE_HOPSTATE", "CASCADE_ENVELOPE")}
    tmp_path = None
    try:
        if hop_text is not None:
            fd, tmp_path = tempfile.mkstemp(prefix="cascade-hop-")
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(hop_text)
            os.environ.pop("CASCADE_HOPSTATE", None)
            os.environ.pop("CASCADE_ENVELOPE", None)
            os.environ[key] = tmp_path
        plan_base, why = affected.hop_open(root)
        if not plan_base:
            return None, None, why
        diff_base, dwhy = affected.slice_base(root)
        if not diff_base:
            return None, None, dwhy
    finally:
        if hop_text is not None:
            for k, v in old_vals.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
            if tmp_path and Path(tmp_path).exists():
                Path(tmp_path).unlink()
    if git("rev-parse", "--is-shallow-repository").strip() == b"true":
        commits = git("log", "--first-parent", "--format=%H", plan_base, "--", STATE, ENVELOPE).split()
        if all(Snapshot(s.decode(), STATE, ENVELOPE).state() == state for s in commits):
            return None, None, "incomplete shallow history, fetch the opening commit"
    return plan_base, diff_base, ""


def _exec_due(open_snap: Snapshot, target_snap: Snapshot, slug: str) -> bool:
    rev_path = _exec_review_path(slug)
    has_rev = Path(rev_path).exists() if target_snap.rev == "" else rev_path in target_snap.files
    return has_rev or (WRAPPER in open_snap.files and READER in open_snap.files and "review-exec" in open_snap.read(READER))


def _target_mode_bytes(snap: Snapshot, path: str) -> tuple[str, bytes]:
    if snap.rev == "":
        p = Path(path)
        if p.is_symlink():
            return "120000", os.readlink(p).encode("utf-8", errors="surrogateescape")
        if not p.exists():
            return "", b""
        mode = "100755" if os.access(p, os.X_OK) else "100644"
        return mode, p.read_bytes()
    if path not in snap.files:
        return "", b""
    mode, oid = snap.files[path]
    return mode, git("cat-file", "blob", oid)


def _baseline_module_map(open_snap: Snapshot, active_recs: list[dict]) -> tuple[dict | None, str]:
    entries = ({"./gradlew"} if "gradlew" in open_snap.files else set()) | {
        toks[0] for rec in active_recs for toks in [rec["check"].split()] if toks and toks[0] in ("./gradlew", "gradle")
    }
    if not entries:
        return None, "non-Gradle project (no module dependency map)"
    same = all(
        Path(p).is_file() and Path(p).read_bytes() == open_snap.read_bytes(p)
        for p in open_snap.files if p == "gradlew" or affected.is_build_logic(p)
    )
    if same:
        return affected.module_map(str(Path.cwd()), entries)
    with tempfile.TemporaryDirectory() as tmp:
        dst = Path(tmp)
        open_snap.materialize(dst)
        lp = Path("local.properties")
        if lp.is_file():
            shutil.copy2(lp, dst / "local.properties")
        return affected.module_map(str(dst), entries)


def _baseline_impact_keys(open_snap: Snapshot, slug: str, planned: list[tuple[str, int]]) -> tuple[set[tuple[str, str]], set[str], set[str]]:
    planned_set = {p for p, _ in planned}
    active_recs = open_snap.active_law_records()
    projects, _ = _baseline_module_map(open_snap, active_recs)
    keys: set[tuple[str, str]] = set()
    owned_mods, reached_mods, owned_dirs, reached_dirs = set(), set(), set(), set()
    if projects is not None:
        for p, _ in planned:
            own = affected.owner(p, projects)
            if own:
                owned_mods.add(own)
                if projects[own][0]:
                    owned_dirs.add(projects[own][0])
                fwd, _ = affected.closure(own, projects)
                rev = {m for m in projects if m != own and own in (affected.closure(m, projects)[0] or set())}
                for dep in ((fwd or set()) | rev) - {own}:
                    reached_mods.add(dep)
                    if projects[dep][0]:
                        reached_dirs.add(projects[dep][0])
                    keys.add(("module-dependency", dep))
    root_s = str(Path.cwd())
    for rec in active_recs:
        gpaths = [ep for ep, _ in laws.path_entries(rec["path"])]
        lmod, _ = affected.module_of(rec["check"], root_s)
        law_mods = ({lmod} if lmod else set()) | {
            m for gp in gpaths for m, (d, _) in (projects or {}).items() if _in_dir(gp, d)
        }
        if not gpaths and not lmod:
            keys.add(("law-global", rec["id"]))
        elif any(_path_hit(planned_set, gp) for gp in gpaths):
            keys.add(("law-path", rec["id"]))
        elif law_mods & owned_mods:
            keys.add(("law-module", rec["id"]))
        elif law_mods & reached_mods:
            keys.add(("law-dependency", rec["id"]))
    accepted = accepted_specs(open_snap)
    decisions = load_decisions(open_snap)
    impacted_slices = {slug}
    for path in sorted(open_snap.files):
        m = re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)\.md", path)
        if m and m.group(1) != slug:
            other = m.group(1)
            row = section(open_snap.read(path), optional=True)
            if row:
                cited = [r.rpartition(":")[0] for r in list(row.get("examined") or [])] + [
                    r.rpartition(":")[0] for item in (row.get("findings") or []) for r in list(item.get("evidence") or [])
                ]
                other_plan = f"docs/cascade/plans/05b-{other}.md"
                if other_plan in open_snap.files:
                    cited += [p for p, _ in scope_paths_from_text(open_snap.read(other_plan), open_snap)[1]]
                if path in accepted and (any(_path_hit(planned_set, c) for c in cited)
                                         or any(_in_dir(c, d) for c in cited for d in reached_dirs)):
                    impacted_slices.add(other)
                    keys.add(("accepted-spec", path))
                for item in row.get("findings") or []:
                    grp, _, st, _, _, _ = resolve_occurrence(open_snap, other, row, item, decisions, allow_missing=True, execute_laws=False)
                    if st in ("pending", "reopened", "redesign", "blocked"):
                        evp = [r.rpartition(":")[0] for r in item["evidence"]]
                        if any(_path_hit(planned_set, ep) for ep in evp):
                            keys.add(("pending-proposal", grp))
                        elif any(_in_dir(ep, d) for ep in evp for d in reached_dirs):
                            keys.add(("pending-dependency", grp))
    in_locked = in_edit = False
    for line in open_snap.read(ENVELOPE).splitlines():
        if re.match(r"^## Locked decisions\b", line):
            in_locked = True
        elif in_locked and re.match(r"^## ", line):
            break
        elif in_locked:
            if "<EDIT>" in line:
                in_edit = True
            if in_edit and "{{" not in line and any(p in line for p in planned_set):
                keys.add(("locked-decision", _content_hash("locked", line)))
            if "</EDIT>" in line:
                in_edit = False
    for d in decisions:
        if d["scope"] in impacted_slices:
            keys.add(("discovery-decision", d["id"]))
    if REGRESS in open_snap.files:
        for line in open_snap.read(REGRESS).splitlines():
            if line.startswith("REGRESS:"):
                cmd = line[len("REGRESS:"):].strip()
                rpaths, rmods = _cmd_paths_and_mods(cmd, open_snap)
                if any(_path_hit(planned_set, rp) for rp in rpaths) or any(rm in owned_mods for rm in rmods):
                    keys.add(("regression-command", _content_hash("regress", cmd)))
                elif any(rm in reached_mods for rm in rmods) or any(_in_dir(rp, d) for rp in rpaths for d in reached_dirs):
                    keys.add(("regression-dependency", _content_hash("regress", cmd)))
    return keys, owned_dirs, reached_dirs


def _changed_entries(diff_base: str, plan_base: str, target_snap: Snapshot, open_snap: Snapshot, slug: str) -> list[tuple[str, str, str]]:
    if target_snap.rev is None:
        raw = git("diff", "--cached", "--name-status", "-M", "-z", diff_base)
    elif target_snap.rev == "HEAD":
        raw = git("diff", "--name-status", "-M", "-z", diff_base, "HEAD")
    else:
        raw = git("diff", "--name-status", "-M", "-z", diff_base)
    toks = [t.decode(errors="surrogateescape") for t in raw.split(b"\0") if t]
    entries: list[tuple[str, str, str]] = []
    i = 0
    while i < len(toks):
        st = toks[i]
        if st.startswith(("R", "C")):
            entries.append((st, toks[i + 2], toks[i + 1]))
            i += 3
        else:
            entries.append((st, toks[i + 1], ""))
            i += 2
    if target_snap.rev == "":
        seen = {p for _, p, _ in entries}
        for u in git("ls-files", "--others", "--exclude-standard", "-z").split(b"\0"):
            if u:
                up = u.decode(errors="surrogateescape")
                if up not in seen:
                    entries.append(("??", up, ""))
    rev_path = _exec_review_path(slug)
    gen_arts = ({f"docs/cascade/05b-{slug}.md", f"docs/cascade/plans/05b-{slug}.md",
                 f"docs/cascade/05b-{slug}.oracle", f"docs/cascade/05b-{slug}-critique.md",
                 f"docs/cascade/05b-{slug}-candidates.md"} | _oracle_paths(open_snap, slug))
    base_snap = Snapshot(diff_base)
    out: list[tuple[str, str, str]] = []
    for st, p, old_p in entries:
        if p == rev_path or p in EXEC_EXEMPT or p.startswith(EXEC_EXEMPT_PREFIX):
            continue
        if STATE not in target_snap.files and p == ENVELOPE and st == "M":
            bm, bb = _target_mode_bytes(base_snap, ENVELOPE)
            tm, tb = _target_mode_bytes(target_snap, ENVELOPE)
            if bm == tm and _strip_hop_fields(bb.decode(errors="replace")) == _strip_hop_fields(tb.decode(errors="replace")):
                continue
        if plan_base != diff_base and p in gen_arts and _target_mode_bytes(open_snap, p) == _target_mode_bytes(target_snap, p):
            continue
        out.append((st, p, old_p))
    out.sort(key=lambda e: (e[1], e[0], e[2]))
    return out


def _diff_changed_lines(diff_base: str, target_snap: Snapshot, path: str) -> set[int]:
    if target_snap.rev is None:
        args = ("diff", "--cached", "-U0", diff_base, "--", path)
    elif target_snap.rev == "HEAD":
        args = ("diff", "-U0", diff_base, "HEAD", "--", path)
    else:
        args = ("diff", "-U0", diff_base, "--", path)
    text = git(*args).decode(errors="replace")
    changed: set[int] = set()
    for m in re.finditer(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", text, re.M):
        start = int(m.group(1))
        count = 1 if m.group(2) is None else int(m.group(2))
        if count > 0:
            changed.update(range(start, start + count))
    return changed


def compute_diff_impact(target_snap: Snapshot, slug: str, plan_base: str, diff_base: str, open_snap: Snapshot) -> dict:
    require(ENVELOPE in target_snap.files, f"missing required {ENVELOPE}")
    spec_path = f"docs/cascade/05b-{slug}.md"
    require(spec_path in open_snap.files, f"no frozen spec doc for slice {slug} at {plan_base[:7]}")
    design_row = section(open_snap.read(spec_path))
    plan_path, planned = extract_planned_paths(open_snap, slug)
    planned_set = {p for p, _ in planned}
    active_recs = target_snap.active_law_records()
    decisions = load_decisions(target_snap)
    base_snap = Snapshot(diff_base)
    entries = _changed_entries(diff_base, plan_base, target_snap, open_snap, slug)

    design_digest = hashlib.sha256(json.dumps({
        "version": 1, "design_review": design_row, "planned_paths": [p for p, _ in planned],
    }, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()
    raw_decs = decision_raw_lines(target_snap.read(DECISIONS)) if DECISIONS in target_snap.files else []
    inputs_digest = hashlib.sha256(json.dumps({
        "version": 1,
        "laws": sorted(({
            "id": d["id"], "law": norm_text(d["law"]), "path": norm_text(d["path"]),
            "check": norm_text(d["check"]), "breaks": [norm_text(b) for b in d["breaks"]],
        } for d in active_recs), key=lambda x: x["id"]),
        "decisions": raw_decs,
    }, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()

    diff_items = []
    for st, p, old_p in entries:
        src_p = old_p or p
        bm, bb = _target_mode_bytes(base_snap, src_p)
        tm, tb = ("", b"") if st == "D" else _target_mode_bytes(target_snap, p)
        diff_items.append({
            "status": st, "path": p, "old_path": old_p,
            "base_mode": bm, "target_mode": tm,
            "base_sha256": hashlib.sha256(bb).hexdigest() if bm else "",
            "target_sha256": hashlib.sha256(tb).hexdigest() if tm else "",
        })
    diff_digest = hashlib.sha256(json.dumps({
        "version": 1, "entries": diff_items,
    }, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()

    base_keys, base_owned_dirs, base_reached_dirs = _baseline_impact_keys(open_snap, slug, planned)
    projects, map_why = impact_module_map(target_snap, active_recs)
    rows_by_key: dict[tuple[str, str, str, str], dict] = {}

    def add(conf: str, rel: str, src: str, tgt: str, reason: str, severity: str = ""):
        key = (conf, rel, src, tgt)
        if key not in rows_by_key:
            rows_by_key[key] = {
                "id": _row_id(conf, rel, src, tgt),
                "confidence": conf, "rel": rel, "source": src, "target": tgt,
                "reason": norm_text(reason), "severity": severity,
            }

    observed_paths: set[str] = set()
    for st, p, old_p in entries:
        observed_paths.add(p)
        if old_p:
            observed_paths.add(old_p)
        if st == "D":
            add("direct", "path-deleted", p, p,
                f"{'planned' if _path_hit(planned_set, p) else 'unplanned'} path deleted during execution")
        elif st.startswith("R"):
            add("direct", "path-renamed", old_p, p, f"path renamed from {old_p} to {p} during execution")
        elif _path_hit(planned_set, p):
            add("direct", "planned-behavior", p, p, f"planned path {p} changed ({st}); verify behavior and cite diff hunk")
        else:
            add("direct", "unexpected-write", p, p, f"observed write outside planned paths ({st})")

    obs_owned_mods, obs_reached_mods, obs_owned_dirs, obs_reached_dirs = set(), set(), set(), set()
    if projects is None:
        add("unknown", "missing-map", f"{plan_path}:1", "module-map", map_why)
    else:
        for p in sorted(observed_paths):
            own = affected.owner(p, projects)
            if not own:
                if not affected.is_docs(p) and not affected.is_build_logic(p) and p != "gradlew":
                    add("unknown", "unmapped-path", p, p, f"changed path {p} maps to no module")
            else:
                obs_owned_mods.add(own)
                if projects[own][0]:
                    obs_owned_dirs.add(projects[own][0])
                fwd, _ = affected.closure(own, projects)
                rev = {m for m in projects if m != own and own in (affected.closure(m, projects)[0] or set())}
                for dep in sorted(((fwd or set()) | rev) - {own}):
                    obs_reached_mods.add(dep)
                    if projects[dep][0]:
                        obs_reached_dirs.add(projects[dep][0])
                    if ("module-dependency", dep) not in base_keys:
                        add("dependency", "new-module-dependency", p, dep, f"{own} newly reaches {dep} via module dependency")

    new_dirs = (obs_owned_dirs - base_owned_dirs) | (obs_reached_dirs - base_reached_dirs)
    root_s = str(Path.cwd())
    for rec in active_recs:
        rel_src = rec["source"][rec["source"].index("docs/cascade/"):] if "docs/cascade/" in rec["source"] else ENVELOPE
        gpaths = [ep for ep, _ in laws.path_entries(rec["path"])]
        lmod, _ = affected.module_of(rec["check"], root_s)
        law_mods = ({lmod} if lmod else set()) | {
            m for gp in gpaths for m, (d, _) in (projects or {}).items() if _in_dir(gp, d)
        }
        if any(_path_hit(observed_paths, gp) for gp in gpaths):
            if ("law-path", rec["id"]) not in base_keys:
                add("direct", "new-law-path", rel_src, rec["id"], f"observed change matches {rec['id']} path")
        elif law_mods & obs_owned_mods:
            if ("law-module", rec["id"]) not in base_keys and ("law-path", rec["id"]) not in base_keys:
                add("direct", "new-law-module", rel_src, rec["id"], f"observed module is guarded by {rec['id']}")
        elif law_mods & obs_reached_mods:
            if ("law-dependency", rec["id"]) not in base_keys and ("law-module", rec["id"]) not in base_keys and ("law-path", rec["id"]) not in base_keys:
                add("dependency", "new-law-dependency", rel_src, rec["id"], f"newly reached dependency touches law {rec['id']}")

    accepted = accepted_specs(target_snap)
    impacted_slices = {slug}
    for path in sorted(target_snap.files):
        m = re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)\.md", path)
        if m and m.group(1) != slug:
            other = m.group(1)
            row = section(target_snap.read(path), optional=True)
            if row:
                cited = [r.rpartition(":")[0] for r in list(row.get("examined") or [])] + [
                    r.rpartition(":")[0] for item in (row.get("findings") or []) for r in list(item.get("evidence") or [])
                ]
                other_plan = f"docs/cascade/plans/05b-{other}.md"
                if other_plan in target_snap.files:
                    cited += [p for p, _ in scope_paths_from_text(target_snap.read(other_plan), target_snap)[1]]
                direct_hit = any(_path_hit(observed_paths, c) for c in cited)
                dir_hit = not direct_hit and any(_in_dir(c, d) for c in cited for d in new_dirs)
                if path in accepted and (direct_hit or dir_hit):
                    impacted_slices.add(other)
                    if ("accepted-spec", path) not in base_keys:
                        add("direct" if direct_hit else "dependency", "new-accepted-spec", path, path,
                            f"observed diff reaches accepted spec {other}")
                for item in row.get("findings") or []:
                    grp, _, st, _, _, _ = resolve_occurrence(target_snap, other, row, item, decisions, allow_missing=True, execute_laws=False)
                    if st in ("pending", "reopened", "redesign", "blocked"):
                        evp = [r.rpartition(":")[0] for r in item["evidence"]]
                        if any(_path_hit(observed_paths, ep) for ep in evp) and ("pending-proposal", grp) not in base_keys:
                            add("direct", "new-pending-proposal", path, grp,
                                f"{item['severity']} pending proposal from {other} on changed path", severity=item["severity"])
                        elif any(_in_dir(ep, d) for ep in evp for d in new_dirs) and ("pending-dependency", grp) not in base_keys and ("pending-proposal", grp) not in base_keys:
                            add("dependency", "new-pending-dependency", path, grp,
                                f"{item['severity']} pending proposal from {other} on newly reached module", severity=item["severity"])

    in_locked = in_edit = False
    for line in target_snap.read(ENVELOPE).splitlines():
        if re.match(r"^## Locked decisions\b", line):
            in_locked = True
        elif in_locked and re.match(r"^## ", line):
            break
        elif in_locked:
            if "<EDIT>" in line:
                in_edit = True
            if in_edit and "{{" not in line and any(p in line for p in observed_paths):
                kh = _content_hash("locked", line)
                if ("locked-decision", kh) not in base_keys:
                    add("direct", "new-locked-decision", ENVELOPE, kh, "locked decision names observed changed path")
            if "</EDIT>" in line:
                in_edit = False

    for d in decisions:
        if d["scope"] in impacted_slices and ("discovery-decision", d["id"]) not in base_keys:
            add("direct", "new-discovery-decision", DECISIONS, d["id"],
                f"signed {d['action']} decision for {d['scope']}/{d['group']}")

    if REGRESS in target_snap.files:
        for line in target_snap.read(REGRESS).splitlines():
            if line.startswith("REGRESS:"):
                cmd = line[len("REGRESS:"):].strip()
                rpaths, rmods = _cmd_paths_and_mods(cmd, target_snap)
                kh = _content_hash("regress", cmd)
                if any(_path_hit(observed_paths, rp) for rp in rpaths) or any(rm in obs_owned_mods for rm in rmods):
                    if ("regression-command", kh) not in base_keys:
                        add("direct", "new-regression-command", REGRESS, kh,
                            "regression command references observed changed path or module")
                elif any(rm in obs_reached_mods for rm in rmods) or any(_in_dir(rp, d) for rp in rpaths for d in new_dirs):
                    if ("regression-dependency", kh) not in base_keys and ("regression-command", kh) not in base_keys:
                        add("dependency", "new-regression-dependency", REGRESS, kh,
                            "regression command references newly reached module")

    rows = sorted(rows_by_key.values(), key=lambda r: (CONF_RANK[r["confidence"]], r["rel"], r["target"], r["source"], r["id"]))
    if len(rows) > MAX_IMPACT_ROWS:
        dropped = rows[MAX_IMPACT_ROWS:]
        rows = rows[:MAX_IMPACT_ROWS]
        rows.append({
            "id": _row_id("unknown", "truncated", f"{plan_path}:1", "impact-rows"),
            "confidence": "unknown", "rel": "truncated", "source": f"{plan_path}:1",
            "target": "impact-rows", "reason": f"truncated {len(dropped)} trailing row(s) above {MAX_IMPACT_ROWS}",
            "severity": "",
        })

    canon_rows = [{k: r[k] for k in ("id", "confidence", "rel", "source", "target", "reason")} for r in rows]
    impact_digest = hashlib.sha256(json.dumps({
        "version": 1, "slice": slug, "base": diff_base, "plan_base": plan_base,
        "design_digest": design_digest, "inputs_digest": inputs_digest,
        "diff_digest": diff_digest, "rows": canon_rows,
    }, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()
    return {
        "slice": slug, "base": diff_base, "plan_base": plan_base,
        "design_digest": design_digest, "inputs_digest": inputs_digest,
        "diff_digest": diff_digest, "impact_digest": impact_digest,
        "rows": rows, "entries": entries,
    }


def _check_evidence_exec(snap: Snapshot, key: str, refs) -> None:
    require(isinstance(refs, list) and refs, key)
    for ref in refs:
        require(isinstance(ref, str), key)
        path, _, line = ref.rpartition(":")
        require(re.fullmatch("[1-9][0-9]*", line) and not path.startswith("/") and ".." not in path.split("/"), f"{key} {ref}")
        if snap.rev == "":
            target = Path(path)
            require(not target.is_symlink() and target.resolve() == Path.cwd() / target and target.is_file(), f"{key} {ref}")
            lines = target.read_text(encoding="utf-8").splitlines()
        else:
            require(path in snap.files, f"{key} {ref}")
            lines = snap.read(path).splitlines()
        require(int(line) <= len(lines), ref)


def validate_exec(target_snap: Snapshot, slug: str, plan_base: str, diff_base: str, open_snap: Snapshot) -> None:
    frozen_paths = {f"docs/cascade/05b-{slug}.md", f"docs/cascade/05b-{slug}.oracle"} | _oracle_paths(open_snap, slug)
    for fp in sorted(frozen_paths):
        if fp in open_snap.files and _target_mode_bytes(open_snap, fp) != _target_mode_bytes(target_snap, fp):
            raise ValueError(f"frozen spec or oracle changed during EXECUTE ({fp}) — send back to GENERATE")
    imp = compute_diff_impact(target_snap, slug, plan_base, diff_base, open_snap)
    rev_path = _exec_review_path(slug)
    if target_snap.rev == "":
        p = Path(rev_path)
        require(not p.is_symlink() and p.resolve() == Path.cwd() / p and p.is_file(),
                f"missing execution-review file {rev_path}")
        rev_text = p.read_text(encoding="utf-8")
    else:
        require(rev_path in target_snap.files, f"missing execution-review file {rev_path}")
        rev_text = target_snap.read(rev_path)
    row = section(rev_text, heading="## Execution law discovery")
    schema(row, "version slice phase base design_digest inputs_digest diff_digest impact_digest examined laws interaction verdict reason findings dispositions",
           "interaction reason")
    require(type(row["version"]) is int and row["version"] == 1, "version")
    require(row["slice"] == slug, "slice")
    require(row["phase"] == "execution", "phase")
    for k in ("base", "design_digest", "inputs_digest", "diff_digest", "impact_digest"):
        require(row[k] == imp[k], f"stale {k} (expected {imp[k]})")
    _check_evidence_exec(target_snap, "examined", row["examined"])
    ids = row["laws"]
    active = target_snap.active_laws()
    require(isinstance(ids, list) and all(isinstance(i, str) and i in active for i in ids)
            and len(set(ids)) == len(ids), "laws must cite unique in-force IDs")
    verdict = row["verdict"]
    require(verdict in ("clear", "covered", "conflict", "proposed", "send_back"), "verdict")
    require(verdict not in ("covered", "conflict") or ids, "laws required for " + verdict)
    require(verdict != "conflict", "conflict with " + ", ".join(ids))
    require(verdict != "send_back", "execution review verdict send_back — preserve evidence and send back to GENERATE")
    findings = row["findings"]
    require(isinstance(findings, list) and bool(findings) == (verdict == "proposed"), "findings")
    decisions = load_decisions(target_snap)
    subjects = set()
    for item in findings:
        schema(item, "subject severity property sequence impact evidence check twin",
               "subject property sequence impact check twin")
        require(item["subject"] not in subjects, "duplicate subject")
        subjects.add(item["subject"])
        require(item["severity"] in ("advisory", "critical"), "severity")
        _check_evidence_exec(target_snap, "evidence", item["evidence"])
        _, _, status, _, reason, _ = resolve_occurrence(target_snap, slug, row, item, decisions)
        if item["severity"] == "critical":
            require(status == "declined" or status.startswith("linked:"), reason)
    disps = row["dispositions"]
    require(isinstance(disps, dict), "dispositions must be an object")
    by_id = {r["id"]: r for r in imp["rows"]}
    for k in disps:
        require(k in by_id, f"unknown disposition {k}")
    for r in imp["rows"]:
        if r["confidence"] == "hint":
            continue
        rid = r["id"]
        require(rid in disps, f"missing disposition {rid} ({r['rel']} {r['target']})")
        d = disps[rid]
        require(isinstance(d, dict) and concrete(d.get("reason")), f"placeholder or blank reason for {rid}")
        st = d.get("status")
        if r["confidence"] == "unknown":
            require(st == "scope_reviewed", f"unknown row {rid} requires status scope_reviewed")
            continue
        if r["rel"] == "planned-behavior":
            require(st in ("unchanged", "covered", "finding", "send_back"), f"invalid status for {rid}")
            ev = d.get("evidence")
            _check_evidence_exec(target_snap, f"disposition {rid} evidence", ev)
            changed_lns = _diff_changed_lines(diff_base, target_snap, r["target"])
            hit = any(
                ref.rpartition(":")[0] == r["target"] and (not changed_lns or int(ref.rpartition(":")[2]) in changed_lns)
                for ref in ev
            )
            require(hit, f"disposition {rid} evidence must cite a changed line in {r['target']}")
        else:
            require(st in ("covered", "finding", "unrelated", "send_back"), f"invalid status for {rid}")
        require(st != "send_back", f"disposition {rid} requests send_back to GENERATE")
        if st == "finding":
            require(concrete(d.get("subject")) and d["subject"] in subjects,
                    f"finding disposition {rid} requires matching subject in findings")
        elif st == "covered" and r["rel"].startswith("new-law-"):
            require(r["target"] in ids, f"law row {rid} covered requires citing {r['target']} in laws")
        elif st == "unrelated" and r["rel"] in ("new-pending-proposal", "new-pending-dependency") and r.get("severity") == "critical":
            require(False, f"critical pending proposal {rid} cannot be dismissed as unrelated")


def _disk_hop_state() -> tuple[str, str, str]:
    path = STATE if Path(STATE).is_file() else ENVELOPE
    override = (os.environ.get("CASCADE_HOPSTATE") if path == STATE else os.environ.get("CASCADE_ENVELOPE")) or ""
    src = Path(override) if override and Path(override).is_file() else Path(path)
    return fields(src.read_text(encoding="utf-8", errors="replace")) if src.is_file() else ("", "", "")


def _select_exec_context(mode: str, need_snap: bool = True):
    if mode == "--edge":
        head_snap = Snapshot("HEAD", STATE, ENVELOPE)
        before = head_snap.state()
        snap = Snapshot(None)
        after = snap.state()
        if before[:2] != ("EXECUTE", "05b") or not before[2] or after == before or after == ("GENERATE", "05b", before[2]):
            return None, None, None
        hop_file = STATE if STATE in head_snap.files else ENVELOPE
        return snap, before, head_snap.read(hop_file)
    if mode == "--head":
        snap = Snapshot("HEAD")
        cur = _env_hop_state(snap)
        if cur[:2] != ("EXECUTE", "05b") or not cur[2]:
            return None, None, None
        hop_file = STATE if STATE in snap.files else ENVELOPE
        return snap, cur, snap.read(hop_file)
    cur = _disk_hop_state()
    if cur[:2] != ("EXECUTE", "05b") or not cur[2]:
        return None, None, None
    return (Snapshot("") if need_snap else None), cur, None


def impact_diff(args):
    require(args in (["impact", "--diff"], ["impact", "--diff", "--head"], ["impact", "--diff", "--edge"]),
            "usage: impact --diff [--head|--edge]")
    mode = "--edge" if "--edge" in args else ("--head" if "--head" in args else "")
    snap, state, hop_text = _select_exec_context(mode)
    require(snap is not None, "usage: impact --diff requires EXECUTE 05b hop")
    plan_base, diff_base, why = _exec_bases(state, hop_text)
    require(plan_base and diff_base, why)
    open_snap = Snapshot(plan_base)
    imp = compute_diff_impact(snap, state[2], plan_base, diff_base, open_snap)
    rows = imp["rows"]
    req_n = sum(1 for r in rows if r["confidence"] in ("direct", "dependency"))
    hint_n = sum(1 for r in rows if r["confidence"] == "hint")
    unk_n = sum(1 for r in rows if r["confidence"] == "unknown")
    lines = [
        f"DIFF_IMPACT  slice={imp['slice']}  base={imp['base']}  design_digest={imp['design_digest']}  "
        f"inputs_digest={imp['inputs_digest']}  diff_digest={imp['diff_digest']}  "
        f"impact_digest={imp['impact_digest']}  required={req_n}  hints={hint_n}  unknowns={unk_n}"
    ]
    for r in rows:
        lines.append(f"ROW     {r['id']}  confidence={r['confidence']}  rel={r['rel']}  source={r['source']}  target={r['target']}  reason={r['reason']}")
    return "\n".join(lines)


def review_exec(args):
    require(args in (["review-exec"], ["review-exec", "--head"], ["review-exec", "--edge"]),
            "usage: review-exec [--head|--edge]")
    mode = "--edge" if "--edge" in args else ("--head" if "--head" in args else "")
    snap, state, hop_text = _select_exec_context(mode, need_snap=False)
    if state is None:
        return "n/a"
    slug = state[2]
    plan_base, diff_base, why = _exec_bases(state, hop_text)
    if not plan_base:
        if "shallow" in why:
            raise ValueError(why)
        rev_path = _exec_review_path(slug)
        spec_path = f"docs/cascade/05b-{slug}.md"
        has_any = (Path(rev_path).exists() or Path(spec_path).exists()) if mode == "" else (rev_path in snap.files or spec_path in snap.files)
        if not has_any:
            return "n/a"
        raise ValueError(why)
    open_snap = Snapshot(plan_base)
    rev_path = _exec_review_path(slug)
    has_rev = Path(rev_path).exists() if mode == "" else rev_path in snap.files
    if not (has_rev or (WRAPPER in open_snap.files and READER in open_snap.files and "review-exec" in open_snap.read(READER))):
        return "n/a (opened before execution discovery)"
    if snap is None:
        snap = Snapshot("")
    require(Path(WRAPPER).is_file(), "missing tests/discovery.sh, reinstall pack")
    for reader in (WRAPPER, READER):
        require(snap.read(reader).strip(), "missing reader, reinstall pack")
    validate_exec(snap, slug, plan_base, diff_base, open_snap)
    return "PASS"


def pending(args):
    require(args == ["pending"], "usage: pending")
    snap = Snapshot("HEAD")
    decisions = load_decisions(snap)
    groups: dict[str, dict] = {}
    for path in sorted(snap.files):
        m_ex = re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)-execution-review\.md", path)
        m_ds = None if m_ex else re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)\.md", path)
        if not m_ex and not m_ds:
            continue
        slug = (m_ex or m_ds).group(1)
        heading = "## Execution law discovery" if m_ex else "## Law discovery"
        row = section(snap.read(path), optional=True, heading=heading)
        if not row or not row.get("findings"):
            continue
        for item in row["findings"]:
            group, digest, status, dec_id, _, delta = resolve_occurrence(snap, slug, row, item, decisions, allow_missing=True)
            entry = groups.setdefault(group, {"property": norm_text(item["property"]), "occurrences": []})
            entry["occurrences"].append({
                "slice": slug,
                "severity": item["severity"],
                "status": status,
                "digest": digest,
                "decision": dec_id,
                "delta": delta,
            })
    lines = []
    count = 0
    for group in sorted(groups):
        occs = sorted(groups[group]["occurrences"], key=lambda o: o["slice"])
        unresolved = [o for o in occs if o["status"] in ("pending", "reopened", "redesign", "blocked")]
        if not unresolved:
            continue
        count += 1
        sev = "critical" if any(o["severity"] == "critical" for o in unresolved) else "advisory"
        st = unresolved[0]["status"]
        sources = ",".join(sorted({o["slice"] for o in occs}))
        lines.append(f"GROUP   {group}  status={st}  severity={sev}  sources={sources}")
        lines.append(f"  property: {groups[group]['property']}")
        for o in occs:
            extra = ""
            if o["delta"]:
                extra += f"  delta={','.join(o['delta'])}"
            if o["decision"]:
                extra += f"  decision={o['decision']}"
            lines.append(f"  occurrence: slice={o['slice']}  severity={o['severity']}  status={o['status']}  digest={o['digest']}{extra}")
    lines.append(f"PENDING {count}")
    return "\n".join(lines)


def verify(args):
    if args == ["verify", "--staged"]:
        target = Snapshot(None, DECISIONS)
        has_head = subprocess.run(["git", "rev-parse", "--verify", "HEAD"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
        base = Snapshot("HEAD", DECISIONS) if has_head else None
    elif args == ["verify"] or (len(args) == 3 and args[1] == "--base"):
        target = Snapshot("HEAD", DECISIONS)
        rev = args[2].strip() if len(args) == 3 else ""
        if rev and not re.fullmatch(r"0+", rev):
            chk = subprocess.run(["git", "rev-parse", "--verify", f"{rev}^{{commit}}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            require(chk.returncode == 0, f"unresolvable base revision {rev}")
            base = Snapshot(rev, DECISIONS)
        else:
            base = None
    else:
        raise ValueError("usage: verify [--staged|--base <rev>]")

    base_has = base is not None and DECISIONS in base.files
    target_has = DECISIONS in target.files
    if not base_has and not target_has:
        return "n/a discovery decisions"
    if base_has:
        require(target_has and target.files[DECISIONS][0] in ("100644", "100755"),
                f"{DECISIONS} must remain a regular file")
        old_lines = decision_raw_lines(base.read(DECISIONS))
        new_lines = decision_raw_lines(target.read(DECISIONS))
        require(is_subsequence(old_lines, new_lines),
                f"append-only violation in {DECISIONS}: prior decisions must stay verbatim and in order")
    if target_has:
        require(target.files[DECISIONS][0] in ("100644", "100755"),
                f"{DECISIONS} must remain a regular file")
        parse_decisions(target.read(DECISIONS))
    return "PASS discovery decisions"


def main(args):
    cmd = args[0] if args else ""
    if cmd == "review":
        return f"{review(args)} discovery"
    if cmd == "review-exec":
        return f"{review_exec(args)} discovery"
    if cmd == "impact":
        return impact(args)
    if cmd == "pending":
        return pending(args)
    if cmd == "verify":
        return verify(args)
    raise ValueError("usage: review|review-exec [--head|--edge] | impact --plan|--diff [--head|--edge] | pending | verify [--staged|--base <rev>]")


if __name__ == "__main__":
    try:
        print(main(sys.argv[1:]))
    except (ValueError, OSError, RuntimeError, subprocess.SubprocessError, laws.LawsError) as exc:
        print("FAIL discovery", " ".join(str(exc).splitlines()),
              "— fix: correct the cited input and rerun bash tests/discovery.sh review")
        sys.exit(1)
