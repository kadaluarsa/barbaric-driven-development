"""Read a maintainer-granted scope from the protected base, never the PR."""
import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import tempfile

import laws as law_catalog

POLICY = ".bdd/autonomy.json"
ENVELOPE = "docs/cascade/envelope.md"
LAW_DIR = "docs/cascade/laws"
HEX = re.compile(r"[0-9a-f]{40}")
IMAGE = re.compile(r"[a-z0-9][a-z0-9./:_-]*@sha256:[0-9a-f]{64}")
ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}")
PROTECTED = {".bdd", ".github", ".git", ".githooks", ".agents", ".claude", ".codex",
             ".claude-plugin", ".codex-plugin", ".cursor", ".opencode", ".cascade",
             "hooks", "skills", "commands", "evals", "tests", "install.sh",
             "install-global.sh", "AGENTS.md", "CLAUDE.md", "GEMINI.md", "CONTROL-LINE.md"}
MAX_FILES, MAX_BYTES = 5000, 100 * 1024 * 1024


class Refused(Exception):
    pass


def require(ok, reason):
    if not ok:
        raise Refused(reason)


def git(repo, *args):
    result = subprocess.run(
        ["git", "--no-replace-objects", "-C", repo, *args],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60,
        env={**{k: v for k, v in os.environ.items() if not k.startswith("GIT_")},
             "GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0"},
    )
    require(result.returncode == 0, f"git {args[0]} failed; fetch full base and candidate history")
    return result.stdout


def valid_path(path):
    return (isinstance(path, str) and not path.startswith(("/", "-"))
            and bool(re.fullmatch(r"[A-Za-z0-9_./@+-]+", path))
            and all(x not in {"", ".", ".."} for x in path.split("/")))


def protected(path):
    parts = path.lower().split("/")
    return (any(part in {".git", ".github", ".bdd", ".githooks", "codeowners",
                         ".gitattributes", ".gitmodules", "agents.md", "claude.md"} for part in parts)
            or parts[0] in {p.lower() for p in PROTECTED}
            or parts[:2] == ["docs", "cascade"])


def read_laws(repo, base):
    require(HEX.fullmatch(base) and git(repo, "cat-file", "-t", base).strip() == b"commit",
            "use a full trusted base commit SHA")
    # Reuse the classic reader, including shards, duplicates and retirements.
    with tempfile.TemporaryDirectory(prefix="bdd-laws-") as tmp:
        root = Path(tmp)
        paths = [ENVELOPE]
        listing = git(repo, "ls-tree", "--name-only", "-rz", base, "--", LAW_DIR)
        for name in listing.decode().split("\0")[:-1]:
            if name != LAW_DIR + "/README.md" and name.endswith(".md"):
                require(valid_path(name) and name.count("/") == LAW_DIR.count("/") + 1,
                        "unsupported law shard path")
                paths.append(name)
        for name in paths:
            require(git(repo, "ls-tree", base, "--", name).startswith((b"100644 blob ", b"100755 blob ")),
                    f"cannot read regular law file: {name}")
            out = root / name
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(git(repo, "show", f"{base}:{name}"))
        try:
            rows = law_catalog.load(str(root / ENVELOPE), retired=True)
        except law_catalog.LawsError as err:
            raise Refused(str(err)) from None
        for row in rows:
            require(not row["retired"] or row["retired_ok"],
                    f'{row["id"]} has an invalid retirement; ask the maintainer')
        return [{"id": row["id"], "statement": row["law"], "check": row["check"],
                 "source": str(Path(row["source"]).relative_to(root)),
                 "defined": not law_catalog._blank(row["check"]) and not law_catalog._blank(row["break"])}
                for row in rows if not row["retired_ok"]]


def load_plan(repo, base, head, pr, now):
    require(HEX.fullmatch(base) and HEX.fullmatch(head) and base != head, "use distinct full commit SHAs")
    for ref in (base, head):
        require(git(repo, "cat-file", "-t", ref).strip() == b"commit", "expected a commit")
    require(git(repo, "merge-base", base, head).strip().decode() == base,
            "candidate must include current trusted base; rebase and rerun")
    raw = git(repo, "show", f"{base}:{POLICY}")
    policy = json.loads(raw)
    require(isinstance(policy, dict) and set(policy) == {"version", "grants"} and
            type(policy["version"]) is int and policy["version"] == 1 and
            isinstance(policy["grants"], dict), "unsupported policy")
    grant = policy["grants"].get(str(pr))
    require(isinstance(grant, dict) and set(grant) ==
            {"goal", "expires", "paths", "max_files", "image", "checks"}, "no valid grant for this PR")
    goal = grant["goal"]
    require(isinstance(goal, str) and 0 < len(goal.strip()) <= 1000, "goal must be non-empty")
    expires = dt.datetime.fromisoformat(grant["expires"])
    require(expires.tzinfo is not None and now < expires, "grant expired or missing timezone")
    paths = grant["paths"]
    require(isinstance(paths, list) and 0 < len(paths) <= 100 and all(
        isinstance(p, str) and valid_path(p.removesuffix("/")) and not protected(p.removesuffix("/"))
        for p in paths), "scope must use exact paths or directory prefixes, not protected files")
    cap, image, checks = grant["max_files"], grant["image"], grant["checks"]
    require(type(cap) is int and 1 <= cap <= 250, "invalid max_files")
    require(isinstance(image, str) and IMAGE.fullmatch(image), "verifier image must be pinned by digest")
    laws = read_laws(repo, base)
    for law in laws:
        require(law["defined"], f'{law["id"]} is incomplete; ask the maintainer')
    require(isinstance(checks, list) and 0 < len(checks) + len(laws) <= 20,
            "one to twenty checks needed across existing laws and task checks")
    ids = {law["id"].lower() for law in laws}
    for check in checks:
        require(isinstance(check, dict) and set(check) == {"id", "script", "timeout_seconds"},
                "invalid check configuration")
        name, script, timeout = check["id"], check["script"], check["timeout_seconds"]
        require(isinstance(name, str) and ID.fullmatch(name) and name.lower() not in ids, "duplicate or invalid check id")
        ids.add(name.lower())
        require(valid_path(script) and script.startswith(".bdd/checks/"), "check must live under .bdd/checks/")
        require(type(timeout) is int and 1 <= timeout <= 300, "invalid check timeout")
        require(git(repo, "ls-tree", base, "--", script).startswith((b"100644 blob ", b"100755 blob ")),
                f"check {name} is missing or not a regular file")
    changed = git(repo, "diff", "--no-renames", "--no-ext-diff", "--ignore-submodules=none", "--name-only", "-z", base, head).decode().split("\0")[:-1]
    require(0 < len(changed) <= cap, "empty change or file budget exceeded")
    for path in changed:
        require(valid_path(path) and not protected(path), f"cannot change protected or nonportable path: {path!r}")
        require(any(path.startswith(p) if p.endswith("/") else path == p for p in paths),
                f"outside granted scope: {path!r}")
    return {"base": base, "head": head, "pr": pr, "goal": goal, "expires": grant["expires"],
            "policy_sha256": hashlib.sha256(raw).hexdigest(), "changed_paths": changed,
            "checks": checks, "laws": laws, "image": image}


def snapshot(repo, commit, dest):
    """Copy Git blobs, not working-tree files or archive attributes."""
    entries = git(repo, "ls-tree", "-rlz", commit).split(b"\0")[:-1]
    require(len(entries) <= MAX_FILES, "candidate exceeds snapshot file limit")
    total = 0
    for entry in entries:
        meta, raw = entry.split(b"\t", 1)
        mode, kind, oid, size = meta.decode().split()
        path = raw.decode()
        require(valid_path(path) and ".git" not in path.lower().split("/"), "nonportable snapshot path")
        require(mode in {"100644", "100755"} and kind == "blob", "symlinks and submodules are not supported")
        total += int(size)
        require(total <= MAX_BYTES, "candidate exceeds snapshot byte limit")
        out = dest.joinpath(*PurePosixPath(path).parts)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(git(repo, "cat-file", "blob", oid))
        out.chmod(0o755 if mode == "100755" else 0o644)


def verify(repo, plan):
    # Docker is mandatory: no default local shell fallback or network/secrets in tests.
    with tempfile.TemporaryDirectory(prefix="bdd-autonomy-") as tmp:
        root = Path(tmp)
        candidate, verifier = root / "candidate", root / "verifier"
        candidate.mkdir()
        verifier.mkdir()
        snapshot(repo, plan["head"], candidate)
        inherited = [{"id": l["id"], "command": l["check"], "timeout_seconds": 60}
                     for l in plan["laws"]]
        for check in inherited + plan["checks"]:
            script = verifier / (check["id"] + ".sh")
            if "command" in check:
                script.write_text("set -e\n" + check["command"] + "\n", encoding="utf-8")
            else:
                script.write_bytes(git(repo, "show", f'{plan["base"]}:{check["script"]}'))
            cid = root / "container-id"
            cid.unlink(missing_ok=True)
            cmd = [
                "docker", "run", "--rm", "--pull=never", "--cidfile", str(cid),
                "--network=none", "--read-only", "--cap-drop=ALL",
                "--security-opt=no-new-privileges", "--pids-limit=128", "--memory=512m", "--cpus=1",
                "--user=65534:65534", "--tmpfs=/tmp:rw,nosuid,nodev,size=128m,mode=1777",
                "--mount", f"type=bind,source={candidate},target=/candidate,readonly",
                "--mount", f"type=bind,source={verifier},target=/verifier,readonly",
                "--workdir=/candidate", "--env=HOME=/tmp", "--entrypoint=/bin/sh",
                plan["image"], "/verifier/" + script.name,
            ]
            try:
                result = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                        timeout=check["timeout_seconds"])
                require(result.returncode == 0, f'invariant {check["id"]} failed or Docker/image unavailable'
                        f' (exit {result.returncode})')
            except subprocess.TimeoutExpired:
                if cid.is_file():
                    container = cid.read_text().strip()
                    if re.fullmatch(r"[0-9a-f]{64}", container):
                        subprocess.run(["docker", "rm", "-f", container], timeout=10,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                raise Refused(f'invariant {check["id"]} timed out') from None
            print(f'PASS invariant {check["id"]}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["inventory", "plan", "gate"])
    parser.add_argument("--repo", default=".")
    parser.add_argument("--base", required=True)
    parser.add_argument("--head")
    parser.add_argument("--pr", type=int)
    args = parser.parse_args()
    try:
        if args.mode == "inventory":
            print(json.dumps({"verdict": "INVENTORY_ONLY", "base": args.base,
                              "laws": read_laws(args.repo, args.base)}, sort_keys=True))
            return 0
        require(args.head and args.pr and args.pr > 0, "plan and gate need --head and a valid --pr")
        plan = load_plan(args.repo, args.base, args.head, args.pr, dt.datetime.now(dt.timezone.utc))
        if args.mode == "plan":
            print(json.dumps({"verdict": "PLAN_ONLY", **plan}, sort_keys=True))
        else:
            verify(args.repo, plan)
            print(json.dumps({"verdict": "PASS", **plan}, sort_keys=True))
        return 0
    except (Refused, OSError, ValueError, TypeError, subprocess.SubprocessError) as err:
        print(f"BDD AUTONOMY REFUSED: {err}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
