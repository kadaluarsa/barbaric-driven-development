"""T142. Review one 05b design on disk, at HEAD or on the proposed git edge."""
from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Optional

import laws

STATE = "docs/cascade/hop-state.md"
ENVELOPE = "docs/cascade/envelope.md"
WRAPPER = "tests/discovery.sh"
READER = "tests/lib/discovery.py"
HOOK = ".githooks/pre-commit"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def git(*args):
    return subprocess.check_output(["git", "--literal-pathspecs", *args], timeout=30)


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

    def read(self, path):
        mode, oid = self.files.get(path, ("", ""))
        require(mode in ("100644", "100755"), f"missing or non-regular tracked file {path}")
        if self.rev == "":
            target = Path(path)
            require(target.resolve() == Path.cwd() / target and target.is_file(), f"unsafe path {path}")
            return target.read_text(encoding="utf-8")
        return git("cat-file", "blob", oid).decode()

    def state(self):
        path = STATE if STATE in self.files else ENVELOPE
        return fields(self.read(path)) if path in self.files else ("", "", "")

    def active_laws(self):
        with tempfile.TemporaryDirectory() as tmp:
            envelope = Path(tmp) / ENVELOPE
            folder = envelope.parent / "laws"
            folder.mkdir(parents=True)
            envelope.write_text(self.read(ENVELOPE), encoding="utf-8")
            for path in self.files:
                if re.fullmatch(r"docs/cascade/laws/[^/]+\.md", path) and not path.endswith("/README.md"):
                    (Path(tmp) / path).write_text(self.read(path), encoding="utf-8")
            return {d["id"] for d in laws.load(str(envelope))
                    if not laws._blank(d["check"]) and not laws._blank(d["break"])}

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


def fields(text):
    result = []
    for key in ("HOP", "STAGE", "SLICE"):
        values = re.findall(rf"^CURRENT_{key}:(.*)$", text, re.M)
        require(len(values) <= 1, f"duplicate CURRENT_{key}")
        result.append(values[0].strip() if values else "")
    return result[0].upper(), result[1], result[2]


def due(state):
    # Follow the tuple, even across a move from the envelope to a separate file.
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
    # Pre-commit calls the reader directly to preserve the proposed index.
    hook = opening.read(HOOK) if HOOK in opening.files else ""
    return WRAPPER in opening.files or any(path in hook for path in (WRAPPER, READER))


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "duplicate JSON key")
    return result


def section(text):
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
    require(count == 1 and len(blocks) == 1, "missing or duplicate Law discovery section or JSON fence")
    require(len(blocks[0].encode()) <= 16384, "JSON exceeds 16 KiB")
    return json.loads(blocks[0], object_pairs_hook=unique)


def schema(obj, keys, strings):
    require(isinstance(obj, dict), "expected JSON object")
    diff = set(keys.split()) ^ obj.keys()
    require(not diff, "missing or unknown fields " + ", ".join(sorted(diff)))
    for key in strings.split():
        s = obj[key]
        require(isinstance(s, str) and s.strip() and s.strip().upper() not in {"TODO", "TBD", "N/A", "UNKNOWN"}
                and not re.fullmatch(r"\{\{.*\}\}", s.strip(), re.S), key)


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
    subjects = set()
    for item in findings:
        schema(item, "subject severity property sequence impact evidence check twin",
               "subject property sequence impact check twin")
        require(item["subject"] not in subjects, "duplicate subject")
        subjects.add(item["subject"])
        require(item["severity"] in ("advisory", "critical"), "severity")
        require(item["severity"] != "critical", "critical finding " + item["subject"])
        snap.evidence("evidence", item["evidence"])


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


if __name__ == "__main__":
    try:
        print(review(sys.argv[1:]), "discovery")
    except (ValueError, OSError, RuntimeError, subprocess.SubprocessError, laws.LawsError) as exc:
        print("FAIL discovery", " ".join(str(exc).splitlines()), "— fix: correct the cited input and rerun bash tests/discovery.sh review")
        sys.exit(1)
