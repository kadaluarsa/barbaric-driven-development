"""T142/T143. Law discovery review, pending proposal projection, and append-only decision checks."""
from __future__ import annotations

import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Optional

import laws

STATE = "docs/cascade/hop-state.md"
ENVELOPE = "docs/cascade/envelope.md"
DECISIONS = "docs/cascade/discovery-decisions.md"
WRAPPER = "tests/discovery.sh"
READER = "tests/lib/discovery.py"
HOOK = ".githooks/pre-commit"
EDIT_RE = re.compile(r"<EDIT>(.*?)</EDIT>", re.S)
PLACEHOLDERS = {"TODO", "TBD", "N/A", "UNKNOWN"}
LAW_TIMEOUT = 60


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


def section(text, optional=False):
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
            active = line.rstrip() == "## Law discovery"
            count += int(active)
    if optional and count == 0:
        return None
    require(count == 1 and len(blocks) == 1, "missing or duplicate Law discovery section or JSON fence")
    require(len(blocks[0].encode()) <= 16384, "JSON exceeds 16 KiB")
    return json.loads(blocks[0], object_pairs_hook=unique)


def schema(obj, keys, strings):
    require(isinstance(obj, dict), "expected JSON object")
    diff = set(keys.split()) ^ obj.keys()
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
    spec_path = f"docs/cascade/05b-{slug}.md"
    commits = git("log", "--first-parent", "-n", "40", "--format=%H", "--", spec_path, ENVELOPE, "docs/cascade/laws").split()
    for sha in commits:
        old_snap = Snapshot(sha.decode())
        if spec_path not in old_snap.files:
            continue
        try:
            old_row = section(old_snap.read(spec_path), optional=True)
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


def resolve_occurrence(snap: Snapshot, slug: str, row: dict, item: dict, decisions: list[dict], allow_missing=False):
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


def validate(snap, slug):
    require(re.fullmatch(r"[A-Za-z0-9._-]+", slug), "slice")
    path = f"docs/cascade/05b-{slug}.md"
    require(path in snap.files, f"no spec doc for slice {slug}")
    row = section(snap.read(path))
    schema(row, "version slice phase examined laws interaction verdict reason findings", "interaction reason")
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


def pending(args):
    require(args == ["pending"], "usage: pending")
    snap = Snapshot("HEAD")
    decisions = load_decisions(snap)
    groups: dict[str, dict] = {}
    for path in sorted(snap.files):
        m = re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)\.md", path)
        if not m:
            continue
        slug = m.group(1)
        row = section(snap.read(path), optional=True)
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
    if cmd == "pending":
        return pending(args)
    if cmd == "verify":
        return verify(args)
    raise ValueError("usage: review [--head|--edge] | pending | verify [--staged|--base <rev>]")


if __name__ == "__main__":
    try:
        print(main(sys.argv[1:]))
    except (ValueError, OSError, RuntimeError, subprocess.SubprocessError, laws.LawsError) as exc:
        print("FAIL discovery", " ".join(str(exc).splitlines()),
              "— fix: correct the cited input and rerun bash tests/discovery.sh review")
        sys.exit(1)
