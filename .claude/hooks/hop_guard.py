#!/usr/bin/env python3
"""PreToolUse(Write|Edit) — deny product writes on a GENERATE hop, and any edit
that would change human-authored <EDIT> tag contents.

Enforces I4 and I15 at the tool call, before the write happens.
"""
from __future__ import annotations

NAME = "hop_guard.py"

import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    from _common import already_handled, ask, explain, git_dir, guarded, hopstate, log, repo_root
except Exception as _exc:   # a guard that cannot load must not let the call through
    decision = "deny" if os.environ.get("BDD_HOOK_HOST") == "codex" or os.environ.get("PLUGIN_ROOT") else "ask"
    json.dump({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": decision,
               "permissionDecisionReason": f"cascade guard {NAME} could not load _common.py ({_exc!r}); "
                                           "refusing to fail open — a human must decide."}}, sys.stdout)
    raise SystemExit(0)

ACTOR = NAME[:-3]

EDIT_BLOCK = re.compile(r"<EDIT>(.*?)</EDIT>", re.S)
DEFAULT_WRITABLE = ("docs/", "evals/", "tests/", ".githooks/", ".claude/", ".github/", ".cursor/", ".windsurf/", ".continue/", ".cascade/")


def sign_or_deny(reason: str, ev: dict, root: str, rel: str, after: str | None) -> None:
    """A human-signable change (hop edge, AUTOPILOT/D# line, <EDIT> content, a law's test).

    Interactive session: answer `ask` — the human's approval of the dialog IS the signature (the agent cannot
    click it) — and record the intended content hash so sign_ok.py can turn the approved write into a
    one-shot token that pre-commit honors. Permissions bypassed / headless: no human is present, so deny.
    """
    log(root, ACTOR, "SIGN?", f"{rel} — {reason[:160]}")
    if os.environ.get("BDD_HOOK_HOST") == "codex" or os.environ.get("PLUGIN_ROOT"):
        deny(reason + " Codex cannot open a human approval prompt from PreToolUse; this edit is blocked without "
             "recording a signature. A human must make the edit outside agent tools, then run `bash tests/sign.sh`.")
    if ev.get("permission_mode") == "bypassPermissions" or after is None:
        deny(reason + " (no human present to sign: permissions are bypassed — a human signs with CASCADE_HUMAN=1)")
    import hashlib
    try:
        gitdir = subprocess.run(["git", "rev-parse", "--git-dir"], cwd=root, capture_output=True, text=True, check=True).stdout.strip()
        gitdir = gitdir if os.path.isabs(gitdir) else os.path.join(root, gitdir)
        with open(os.path.join(gitdir, "cascade-sign-pending"), "a") as fh:
            fh.write(f"{hashlib.sha256(after.encode()).hexdigest()} {rel}\n")
    except Exception:
        deny(reason + " (could not record the signature request)")
    json.dump(
        {"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "ask",
            "permissionDecisionReason": explain("HUMAN SIGNATURE NEEDED — approving this edit signs it as the human "
                                                "(the agent cannot). Deny to send it back. " + reason, short=True),
        }},
        sys.stdout,
    )
    sys.exit(0)


def deny(reason: str) -> None:
    json.dump(
        {"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": explain(reason, short=True),
        }},
        sys.stdout,
    )
    sys.exit(0)


def envelope_field(root: str, key: str) -> str:
    path = hopstate(root)
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if line.startswith(key + ":"):
                    return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return ""


def writable_globs(root: str) -> tuple[str, ...]:
    override = os.path.join(root, "docs", "cascade", "generate-writable.txt")
    try:
        with open(override, encoding="utf-8") as fh:
            pats = [ln.strip() for ln in fh if ln.strip() and not ln.startswith("#")]
        if pats:
            return tuple(pats)
    except OSError:
        pass
    return DEFAULT_WRITABLE


def _protected_re(root: str) -> re.Pattern:
    """One definition of "human-owned line" — tests/lib/laws.py. Falls back only if it is missing."""
    try:
        sys.path.insert(0, os.path.join(root, "tests", "lib"))
        from laws import PROTECTED as P   # noqa: PLC0415
        return P
    except Exception:
        return re.compile(r"^(###\s*D\d+\b|\s*(check|break)\s*:|D\d+\s*\||CURRENT_(HOP|STAGE|SLICE):|AUTOPILOT:|LESSON\s)", re.I)


PROTECTED = re.compile(r"^(###\s*D\d+\b|\s*(check|break)\s*:|D\d+\s*\||CURRENT_(HOP|STAGE|SLICE):|AUTOPILOT:|LESSON\s)", re.I)


def edit_tags_lib(root: str):
    """t139: the one definition of a signature file and of a change to its <EDIT> content — tests/lib/edit_tags.py.
    The repo's copy first; when it is missing or older than t139 (a plugin newer than the repo, C7), this hook's own
    pack's copy. None (falling off the end) when neither loads: the caller then fails closed."""
    import importlib.util   # noqa: PLC0415
    here = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    for i, base in enumerate((root, here)):
        path = os.path.join(base, "tests", "lib", "edit_tags.py")
        try:
            spec = importlib.util.spec_from_file_location(f"bdd_edit_tags_{i}", path)
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
        except Exception:  # noqa: BLE001
            continue
        if all(hasattr(mod, n) for n in ("signature_file", "problems", "patch_problems")):
            return mod


def protected_lines(text: str, root: str = "") -> list[str]:
    pat = _protected_re(root) if root else PROTECTED
    return sorted(ln.rstrip() for ln in text.splitlines() if pat.match(ln))


# t99: the autopilot gate's time budget. hop_guard waits only as long as its own hook `timeout` (H) allows, and hands
# autopilot.py a loop limit that ends first, so autopilot.py's own message — not the host's kill — reaches the human.
SWITCH_SECONDS = 300   # autopilot.py's limit for tests/switch.sh, which runs after the loop
MARGIN = 30
HOST_DEFAULT = 600     # assumed when no hook `timeout` is found for hop_guard: stay under the host's own default


def hook_seconds(root: str) -> tuple[int, str]:
    """(H, where it came from): the `timeout` of the PreToolUse hook that runs hop_guard. Plugin mode reads the
    plugin's hooks/hooks.json; a copy-mode install reads <root>/.claude/settings.json."""
    plug = os.environ.get("BDD_PLUGIN_ROOT", "")
    path = os.path.join(plug, "hooks", "hooks.json") if plug else os.path.join(root, ".claude", "settings.json")
    try:
        with open(path, encoding="utf-8") as fh:
            d = json.load(fh)
        got = [h.get("timeout") for e in d.get("hooks", {}).get("PreToolUse", []) for h in e.get("hooks", [])
               if "hop_guard" in str(h.get("command", ""))]
        if got and isinstance(got[0], int) and not isinstance(got[0], bool) and got[0] > 0:
            return got[0], path
    except Exception:  # noqa: BLE001 — unreadable config: assume the host default
        pass
    return HOST_DEFAULT, f"no hop_guard timeout in {path}, {HOST_DEFAULT} s assumed (run install.sh to set it)"


def _loop_minutes(script: str) -> int:
    """The asked loop limit, read by the same autopilot.py hop_guard runs — never a value of hop_guard's own."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("_bdd_autopilot_for_hop_guard", script)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return int(mod.loop_minutes())


def autopilot_ok(root: str, before: str, after: str) -> tuple[bool, str]:
    """A protected change is fine if tests/lib/autopilot.py says it is a pre-signed edge (one source of truth).
    Returns (ok, autopilot's reason) — the reason reaches the refusal the human sees (t87, C9). Every refusal has a
    reason (t99): a wait that ends, or a gate that cannot start, says so and names BDD_AUTOPILOT_LOOP_MINUTES."""
    import signal
    import tempfile
    script = os.path.join(root, "tests", "lib", "autopilot.py")
    names: list[str] = []
    try:
        try:
            asked = _loop_minutes(script)
            h, src = hook_seconds(root)
            m = max(1, min(asked, (h - SWITCH_SECONDS - 2 * MARGIN) // 60))
            wait = min(m * 60 + SWITCH_SECONDS + MARGIN, h - MARGIN)
            with tempfile.NamedTemporaryFile("w", delete=False, suffix=".before") as b, \
                 tempfile.NamedTemporaryFile("w", delete=False, suffix=".after") as a:
                b.write(before); a.write(after)
            names = [b.name, a.name]
            env = dict(os.environ, BDD_AUTOPILOT_LOOP_MINUTES=str(m))
            p = subprocess.Popen([sys.executable, "-B", script, b.name, a.name, root], env=env,
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
        except Exception as exc:  # noqa: BLE001
            return False, (f"could not run tests/lib/autopilot.py ({exc!r}) — the autopilot gate gave no verdict; "
                           "a human takes this edge (BDD_AUTOPILOT_LOOP_MINUTES sets the gate's loop limit)")
        try:
            _, err = p.communicate(timeout=wait)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except OSError:
                pass
            try:
                p.communicate(timeout=10)
            except Exception:  # noqa: BLE001
                pass
            lowered = (f"; BDD_AUTOPILOT_LOOP_MINUTES={asked} was lowered to {m} to fit hop_guard's hook timeout "
                       f"of {h} s ({src})") if m < asked else f" (hook timeout {h} s, {src})"
            return False, (f"the autopilot gate did not finish in {wait} s — loop limit {m} minutes"
                           f"{lowered}. Raise BDD_AUTOPILOT_LOOP_MINUTES or hop_guard's hook timeout, or take "
                           "this edge yourself")
        why = ((err or "").strip().splitlines() or [""])[-1].replace("autopilot: not allowed — ", "")
        return p.returncode == 0, why
    finally:
        for n in names:
            try:
                os.unlink(n)
            except OSError:
                pass


def regress_dropped(root: str, before: str, after: str) -> bool:
    """t78: does `after` lose a REGRESS line `before` had? One definition: tests/lib/regress_lines.py."""
    try:
        sys.path.insert(0, os.path.join(root, "tests", "lib"))
        from regress_lines import dropped   # noqa: PLC0415
        return bool(dropped(before, after))
    except Exception:
        from collections import Counter   # noqa: PLC0415
        def lines(t: str) -> Counter:
            return Counter(" ".join(r[8:].split()) for r in t.splitlines() if r.startswith("REGRESS:") and r[8:].strip())
        return bool(lines(before) - lines(after))


def projected(tool: str, ti: dict, current: str) -> str | None:
    """Text the file would have after this tool call, or None if unknowable."""
    if tool == "Write":
        return ti.get("content", "")
    edits = ti.get("edits") or [ti]
    text = current
    for e in edits:
        old, new = e.get("old_string"), e.get("new_string", "")
        if old is None:
            return None
        if e.get("replace_all"):
            text = text.replace(old, new)
        elif old in text:
            text = text.replace(old, new, 1)
    return text


def apply_patch_paths(command: str) -> list[str] | None:
    """Return paths in Codex's apply_patch envelope, or None for an unknown patch form."""
    lines = command.splitlines()
    if not lines or lines[0].strip() != "*** Begin Patch" or lines[-1].strip() != "*** End Patch":
        return None
    paths: list[str] = []
    for line in lines[1:-1]:
        if line.startswith("*** Move to:"):
            return None  # move semantics need both paths reviewed; fail closed until supported explicitly
        for prefix in ("*** Update File: ", "*** Add File: ", "*** Delete File: "):
            if line.startswith(prefix):
                path = line[len(prefix):].strip()
                if not path:
                    return None
                paths.append(path)
                break
    return paths or None


def own_guard_file(root: str, rel: str) -> bool:
    """t96: in an installed repo the enforcement files are the human's. The pack has no manifest: its hooks are its source."""
    if not os.path.isfile(os.path.join(root, ".cascade", "manifest")):
        return False
    return (rel.startswith((".claude/hooks/", ".githooks/"))
            or rel in (".claude/settings.json", ".claude/settings.local.json", ".cascade/manifest"))


OWN_GUARD_REASON = "'{}' is part of the enforcement this repo runs under (I18). A change to it needs the human."


def patch_hunk(patch: str, rel: str) -> tuple[str, str]:
    """t139: the + lines and the - lines (markers stripped) of `rel`'s section of a Codex patch."""
    added, removed, mine = [], [], False
    for line in patch.splitlines():
        if line.startswith("*** ") and ": " in line:   # a file header; Begin/End Patch have no ": "
            mine = os.path.normpath(line.split(": ", 1)[1].strip()) == os.path.normpath(rel)
            continue
        if mine and line.startswith("+"):
            added.append(line[1:])
        elif mine and line.startswith("-"):
            removed.append(line[1:])
    return "\n".join(added), "\n".join(removed)


def codex_patch_deny(root: str, target: str, rel: str, hop: str, stage: str, patch: str = "") -> str | None:
    """Conservative path-level protection for Codex's patch tool, which lacks Claude's structured edit fields."""
    if rel == ".git" or rel.startswith(".git/"):
        return "the patch targets .git, which holds cascade signatures, refs, and hook state."
    if own_guard_file(root, rel):
        return OWN_GUARD_REASON.format(rel)
    if rel in ("docs/cascade/envelope.md", "docs/cascade/hop-state.md", "docs/cascade/regress.md", "docs/cascade/discovery-decisions.md") \
            or rel.startswith("docs/cascade/laws/") or rel.startswith("tests/inv/"):
        return f"'{rel}' is human-owned; Codex cannot request the human signature prompt."
    gitdir = git_dir(root)
    try:
        if gitdir and os.path.commonpath([gitdir, target]) == gitdir:
            return "the patch targets the git dir, which contains the human signature ledger and refs."
    except ValueError:
        pass
    current_path = os.path.join(root, rel)
    try:
        current = open(current_path, encoding="utf-8", errors="replace").read()
    except OSError:
        current = ""
    if (rel.startswith("docs/") or rel.endswith(".md")) and "<EDIT>" in current:
        return f"'{rel}' contains human-authored <EDIT> content; Codex cannot request its signature prompt."
    lib = edit_tags_lib(root)   # t139: <EDIT> content this patch writes into a signature file is a signature
    added, removed = patch_hunk(patch, rel)
    if lib is None:
        if rel.startswith("docs/cascade/") and rel.endswith(".md") and "EDIT>" in added + removed:
            return f"'{rel}': tests/lib/edit_tags.py cannot be loaded, so the <EDIT> tags this patch writes cannot be checked (t139)."
    else:
        bad = lib.patch_problems(rel, added, removed)
        if bad:
            return f"{bad[0]} — a signature file (t139); Codex cannot request its signature prompt."
    if hop == "GENERATE" and is_product(rel, root):
        return (f"GENERATE stage {stage} may not write product code. '{rel}' is a product path; "
                "GENERATE produces spec + plan only.")
    if hop == "EXECUTE" and oracle_frozen(root, rel):
        return f"'{rel}' is part of the frozen oracle (t89); send the slice back to GENERATE to change it."
    return None


def oracle_frozen(root: str, rel: str) -> bool:
    """t89: on EXECUTE 05b, the slice's oracle files and its manifest — as frozen at the hop-opening commit."""
    try:
        r = subprocess.run([sys.executable, "-B", os.path.join(root, "tests", "lib", "oracle.py"), root, "--paths"],
                           capture_output=True, text=True, timeout=30)
    except Exception:  # noqa: BLE001
        return False
    return rel in {l.strip() for l in r.stdout.splitlines() if l.strip()}


def oracle_deny(root: str, rel: str) -> None:
    deny(f"'{rel}' is part of the frozen oracle for {envelope_field(root, 'CURRENT_SLICE')} (t89): the acceptance tests "
         "were pinned at GENERATE and judge this build unchanged. Make the product pass them; if the oracle itself is "
         "wrong, send the slice back to GENERATE to change it.")


def is_product(rel: str, root: str) -> bool:
    if rel.endswith(".md") and "/" not in rel:
        return False
    for pat in writable_globs(root):
        if pat.endswith("/") and rel.startswith(pat):
            return False
        if pat == rel or (pat.startswith("*") and rel.endswith(pat[1:])):
            return False
    return True


def main() -> int:
    try:
        ev = json.load(sys.stdin)
    except Exception:
        return 0
    tool = ev.get("tool_name")
    if tool == "apply_patch":
        if os.environ.get("BDD_HOOK_HOST") != "codex" and not os.environ.get("PLUGIN_ROOT"):
            return 0
        root = repo_root(ev.get("cwd") or os.getcwd())
        if not root:
            deny("BLOCKED: Codex apply_patch could not identify a repository; refusing to fail open.")
        if already_handled(ev, root, NAME):
            return 0
        paths = apply_patch_paths((ev.get("tool_input") or {}).get("command", ""))
        if paths is None:
            deny("BLOCKED: Codex apply_patch input is not a recognized patch; refusing to fail open.")
        hop = envelope_field(root, "CURRENT_HOP").upper()
        stage = envelope_field(root, "CURRENT_STAGE")
        for patch_path in paths:
            target = os.path.realpath(patch_path if os.path.isabs(patch_path) else os.path.join(root, patch_path))
            rel = os.path.relpath(target, os.path.realpath(root))
            reason = codex_patch_deny(root, target, rel, hop, stage, (ev.get("tool_input") or {}).get("command", ""))
            if reason:
                log(root, ACTOR, "DENY", f"{rel} — {reason[:160]}")
                deny(f"BLOCKED by cascade Codex patch guard (I4/I15): {reason}")
        return 0
    if tool not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return 0

    ti = ev.get("tool_input") or {}
    path = ti.get("file_path") or ti.get("notebook_path") or ""
    root = repo_root(ev.get("cwd") or os.getcwd())
    if not path or not root:
        return 0

    rel = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    if already_handled(ev, root, NAME):
        return 0

    # The git dir is never writable by the agent, on any hop. It holds the signature ledger
    # ($GIT_DIR/cascade-human-ok), the pending-approval list, the hooks themselves and the refs. Every other
    # defence around signing guards the *shell* — bash_guard denies CASCADE_HUMAN= and running tests/sign.sh —
    # but a Write needs no shell, so an agent could once mint its own signature by writing the token file
    # directly on an EXECUTE hop, and pre-commit would honour it. Approve-to-sign only means anything if the
    # ledger is out of reach.
    try:
        gitdir = git_dir(root)
        target = os.path.realpath(path)
        common = os.path.commonpath([gitdir, target]) if target and gitdir else ""
        if common == gitdir:
            log(root, ACTOR, "DENY", f"{os.path.basename(target)} — write inside the git dir")
            deny(
                f"BLOCKED: '{os.path.relpath(target, gitdir)}' is inside the git dir, which the agent never "
                "writes (I15/I18). It holds the human's signature ledger, the refs and the hooks. "
                "A signature comes from the human approving a dialog, or from them running `bash tests/sign.sh` "
                "— never from writing the token file."
            )
    except Exception:
        pass

    # Anything else outside the repo is not this hop's business. This return sits *below* the seal on
    # purpose: in a linked worktree $GIT_DIR is <main>/.git/worktrees/<name>, which is outside the
    # worktree root, so checking it first let the agent write its own signature token from a worktree
    # while every plain-repo test still passed (T50 — the T45 blind spot, one layer up).
    if rel.startswith(".."):
        return 0

    hop = envelope_field(root, "CURRENT_HOP").upper()
    stage = envelope_field(root, "CURRENT_STAGE")
    try:
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
            current = fh.read()
    except OSError:
        current = ""

    if own_guard_file(root, rel):
        sign_or_deny(OWN_GUARD_REASON.format(rel), ev, root, rel, projected(ev["tool_name"], ti, current))

    # A law's test is the law (I13): an existing tests/inv/* file is human-owned; a new one only for a new law (t74).
    if rel.startswith("tests/inv/") and not os.path.exists(os.path.join(root, rel)):
        # A new file (t74): it must carry the law's id; an undeclared id is a new law; a declared id is allowed only
        # on the exact path that law's own commands name. The same rule as .githooks/pre-commit.
        ids = re.findall(r"(?:^|[^A-Za-z0-9])(D[0-9]+)", os.path.basename(rel))   # every id; ASCII digits, as git's hook
        content = ti.get("content", "") if ev["tool_name"] == "Write" else None
        if not ids:
            sign_or_deny(
                f"'{rel}' is a new file under tests/inv/ with no D# id in its name (AGENTS.md rule 5). A new law's "
                "test or red twin is named after its id (tests/inv/mutants/D49.patch); anything else here — a "
                "conftest.py, a shared helper — can change existing laws' verdicts and is the human's to sign.",
                ev, root, rel, content,
            )
        else:
            # Every declared law in either form, envelope and shards (t67), through the one reader. Laws that cannot
            # be read (a duplicate id) count every id as declared, so the file asks rather than passes.
            env_path = os.path.join(root, "docs", "cascade", "envelope.md")
            r = subprocess.run([sys.executable, "-B", os.path.join(root, "tests", "lib", "laws.py"), env_path,
                                "--declared", "--shards", os.path.join(root, "docs", "cascade", "laws")],
                               capture_output=True, text=True)
            rows = r.stdout.splitlines() if r.returncode == 0 else [f"{i}|(laws unreadable)|||" for i in ids]

            def named(row: str) -> bool:   # a whole token of the law's commands, not a substring of one
                for tok in row.replace("|", " ").split():
                    tok = tok.replace('"', "").replace("'", "").rstrip(";")
                    tok = (tok[2:] if tok.startswith("./") else tok).split("::", 1)[0]
                    if tok == rel:
                        return True
                return False
            under = next((i for i in ids for row in rows if row.startswith(i + "|") and not named(row)), None)
            # The exact path the law's own commands name is the expected work for an UNPROVEN D# (I13).
            if under:
                sign_or_deny(
                    f"'{rel}' adds a test under an existing law {under} (I13). "
                    "A law's test surface is human-owned — a slice cannot carve an exception or a tier into a law. "
                    "If the slice needs the law to change, STOP and put it in the hop report. A new D# id is fine.",
                    ev, root, rel, content,
                )
    # t89: the frozen oracle is not the builder's to edit — not even with a dialog; a send-back changes it.
    if hop == "EXECUTE" and oracle_frozen(root, rel):
        oracle_deny(root, rel)
    if rel.startswith("tests/inv/") and os.path.exists(os.path.join(root, rel)):
        sign_or_deny(
            f"'{rel}' is an existing D# test — human-owned (I13). "
            "Do not change or weaken a law's test; keep the product compatible with it, or STOP and "
            "propose the test change in the hop report. A new law's own test or twin may be added as a new file named "
            "after its id (tests/inv/mutants/D49.patch).",
            ev, root, rel, projected(ev["tool_name"], ti, current),
        )

    # t78: an accepted slice's regression line is the human's to remove or change; adding one is free.
    if rel == "docs/cascade/regress.md" and os.path.exists(os.path.join(root, rel)):
        after = projected(ev["tool_name"], ti, current)
        if after is None or regress_dropped(root, current, after):
            sign_or_deny(
                f"'{rel}' loses or changes a regression line (t78). A regression line is an accepted slice's test: "
                "removing or changing it is the human's, adding one is free. If the slice changes behaviour an old "
                "test pins, STOP and put it in the hop report.",
                ev, root, rel, after,
            )

    if hop == "GENERATE" and is_product(rel, root):
        log(root, ACTOR, "DENY", f"{rel} — product path on a GENERATE hop (stage {stage or '?'})")
        deny(
            f"BLOCKED by cascade hop guard (I4/I15): GENERATE stage {stage} may not write "
            f"product code. '{rel}' is product path.\n"
            "GENERATE produces spec + plan only, then stops at STITCH NEEDED. "
            "Ask the human for 'approved, execute stage {}' first.".format(stage or "N")
        )

    # T143: docs/cascade/discovery-decisions.md is append-only; rewriting, deleting or reordering prior DECISION lines is denied.
    if rel == "docs/cascade/discovery-decisions.md" and current:
        after_dec = projected(ev["tool_name"], ti, current)
        old_decs = [ln.strip() for b in EDIT_BLOCK.findall(current) for ln in b.splitlines() if ln.strip().startswith("DECISION:")]
        new_decs = [ln.strip() for b in EDIT_BLOCK.findall(after_dec or "") for ln in b.splitlines() if ln.strip().startswith("DECISION:")]
        it = iter(new_decs)
        if after_dec is None or not all(item in it for item in old_decs):
            log(root, ACTOR, "DENY", f"{rel} — append-only rewrite or deletion of prior DECISION lines")
            deny(f"BLOCKED: '{rel}' is append-only — prior DECISION lines cannot be rewritten, deleted, or reordered (t143).")

    # Hop state and D# laws are human-owned, tags or not. Compute the post-edit text and compare.
    # Law shards (t67) are guarded like the envelope, a Write that creates one included (current is empty then).
    # Lessons (t106) are guarded the same way: every LESSON line in docs/cascade/lessons.md is the human's.
    is_shard = (rel.startswith("docs/cascade/laws/") and rel.endswith(".md") and os.path.basename(rel) != "README.md") \
        or rel in ("docs/cascade/lessons.md", "docs/cascade/discovery-decisions.md") \
        or (rel.startswith("docs/cascade/05b-") and rel.endswith("-mutants.md"))   # t109: equivalent rows
    if (rel in ("docs/cascade/envelope.md", "docs/cascade/hop-state.md") and current) or is_shard:
        after = projected(ev["tool_name"], ti, current)
        if after is not None and protected_lines(current, root) != protected_lines(after, root):
            ok, ap_why = autopilot_ok(root, current, after) if not is_shard else (False, "")
            if ok:
                # an accepted signed edge — the hop lines may live inside <EDIT>; t139 C3: nothing else in a block may ride on it
                lib = edit_tags_lib(root)
                bad = ["tests/lib/edit_tags.py cannot be loaded"] if lib is None else lib.problems(current, after, rel, True)
                if bad:
                    sign_or_deny(f"'{rel}': an autopilot edge may change only its hop lines; <EDIT> content is the human's "
                                 f"signature (t139) — {bad[0]}.", ev, root, rel, after)
                return 0
            changed = [l for l in protected_lines(after, root) if l not in protected_lines(current, root)]
            sign_or_deny(
                f"Hop state, AUTOPILOT and D# lines in {rel} are human-owned (I15). "
                "This edit proposes: " + "; ".join(changed)[:300]
                + (f" — autopilot: {ap_why}" if ap_why and "off (no AUTOPILOT line" not in ap_why else ""),
                ev, root, rel, after,
            )
    # t139: in a signature file (its <EDIT> content is read as the human's signature: a setting, READY, a REFINED row, a
    # [diverge] pick), adding, changing, moving or deleting that content is the human's — a new file included. One
    # definition with the pre-commit hook: tests/lib/edit_tags.py. A missing library fails closed for docs/cascade/.
    lib = edit_tags_lib(root)
    if lib is None and rel.startswith("docs/cascade/") and rel.endswith(".md"):
        sign_or_deny(f"'{rel}': tests/lib/edit_tags.py cannot be loaded, so its <EDIT> content cannot be checked (t139).",
                     ev, root, rel, projected(ev["tool_name"], ti, current))
    if lib is not None and lib.signature_file(rel):
        after = projected(ev["tool_name"], ti, current)
        bad = ["the edit cannot be projected"] if after is None else lib.problems(current or "", after, rel)
        if bad:
            sign_or_deny(f"'{rel}' is a signature file: its <EDIT> content is the human's signature (t139) — {bad[0]}.",
                         ev, root, rel, after)
    # <EDIT> tags are a cascade-document convention (docs/ and *.md). Source files that merely mention the
    # literal — hooks, tests — are not human-authored documents (this guard once blocked edits to itself).
    if not (rel.startswith("docs/") or rel.endswith(".md")):
        return 0
    if not current or "<EDIT>" not in current:
        return 0

    spans = [m.span(1) for m in EDIT_BLOCK.finditer(current)]
    msg = (f"'{rel}' has human-authored <EDIT> tags (I15). "
           "The agent must not fill, guess, or delete them on its own; a human may accept this edit as theirs.")

    if ev["tool_name"] == "Write":
        before = EDIT_BLOCK.findall(current)
        after_blocks = EDIT_BLOCK.findall(ti.get("content", ""))
        if any(b not in after_blocks for b in before):
            sign_or_deny(msg, ev, root, rel, ti.get("content", ""))
        return 0

    edits = ti.get("edits") or [ti]
    for e in edits:
        old = e.get("old_string") or ""
        if not old:
            continue
        idx = current.find(old)
        lo, hi = (idx, idx + len(old)) if idx >= 0 else (-1, -1)
        touches = "<EDIT>" in old or "</EDIT>" in old or (idx >= 0 and any(lo < s_hi and s_lo < hi for s_lo, s_hi in spans))
        if touches:
            sign_or_deny(msg, ev, root, rel, projected(ev["tool_name"], ti, current))
    return 0


if __name__ == "__main__":
    raise SystemExit(guarded(main, NAME))
