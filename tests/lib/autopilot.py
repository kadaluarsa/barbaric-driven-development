#!/usr/bin/env python3
"""Autopilot — pre-signed hop edges (opt-in).

The human signs, inside <EDIT> in envelope.md:
    AUTOPILOT: 05b checkout, 05b refunds, 06 controls
Then an agent may change CURRENT_HOP/STAGE/SLICE itself — but only along that list:
    NONE                    -> GENERATE <first entry>   unless that entry was already accepted (t87: `stale`)
    an open off-list hop    -> nothing: its edges are the human's (t87: `off-list`)
    GENERATE entry[i]       -> EXECUTE  entry[i]        if docs/cascade/<stage>-<slice>.md exists (exactly — t59)
                                                        (and, for 05b, `tests/critique.sh` and `tests/diverge.sh` are green — t57/t58)
    EXECUTE  entry[i]       -> GENERATE entry[i+1]      if `tests/loop.sh` exits 0 right now
    EXECUTE  05b entry[i]   -> GENERATE 05b entry[i]    the autopilot send-back (t130): `tests/loop.sh` fails, its only
                                                        FAIL line is `bash tests/mutants.sh`, that line's log has an
                                                        open `FAIL  survivor <id>`, and fewer than SENDBACK_AUTO_MAX
                                                        (signed in the envelope, default 2; 0 = off) same-slice
                                                        EXECUTE -> GENERATE moves since the AUTOPILOT line last changed
Nothing else. Stages 10 and 11 can never be on the list. D# lines and the AUTOPILOT line stay human-owned.

usage: autopilot.py <before-envelope> <after-envelope> <repo-root>   -> exit 0 = allowed transition
"""
from __future__ import annotations

import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from laws import hopstate_path   # sibling: install.sh ships tests/lib as one directory  # noqa: E402
from signed import BLOCK         # noqa: E402

# 10 is a computed gate (tests/audit.sh is the judge), so it may be pre-signed. 11 is the human's
# signature and merge is the human's act — neither can ever be on the list.
ALLOWED_STAGES = {"05b", "06", "07", "08", "09", "10"}
LOOP_MINUTES = 60   # t81: the default limit for the EXECUTE→next loop; BDD_AUTOPILOT_LOOP_MINUTES changes it


def gate_env(root: str, before: str) -> dict:
    """t81: the variable that hands a gate the pre-edge hop state. Since hop state moved to hop-state.md, that file is
    hop state, not the envelope: handing it over as CASCADE_ENVELOPE pointed every law reader at a file with no laws
    (the edge check failed open). A repo installed before the split keeps its hop state in the envelope, as before."""
    if os.path.isfile(os.path.join(root, "docs", "cascade", "hop-state.md")):
        return {"CASCADE_HOPSTATE": before}
    return {"CASCADE_ENVELOPE": before}


def clean_env(extra: dict) -> dict:
    """This process's environment without either variable, plus the one the gate needs."""
    env = {k: v for k, v in os.environ.items() if k not in ("CASCADE_ENVELOPE", "CASCADE_HOPSTATE")}
    env.update(extra)
    return env


def loop_minutes() -> int:
    v = os.environ.get("BDD_AUTOPILOT_LOOP_MINUTES", "")
    return int(v) if v.isdigit() and int(v) > 0 else LOOP_MINUTES


def run_gate(cmd: list, root: str, env: dict, minutes: int):
    """(returncode or None on timeout, stdout + stderr). Its own session, so a timeout kills every validator too."""
    import signal
    p = subprocess.Popen(cmd, cwd=root, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                         start_new_session=True)
    try:
        out, _ = p.communicate(timeout=minutes * 60)
        return p.returncode, out
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except OSError:
            pass
        p.communicate()
        return None, ""


def failing_lines(out: str, limit: int = 5) -> str:
    """The loop's FAIL and LOOP REFUSED / BOTTLENECK lines — what to fix, without reading the log."""
    keep = [l.strip() for l in out.splitlines()
            if l.startswith("FAIL") or l.startswith("LOOP REFUSED") or l.strip().startswith("BOTTLENECK")]
    return "; ".join(keep[:limit])
SENDBACK_DEFAULT = 2   # t130: autopilot send-backs per slice per signed list
NOT_SENDBACK = "not an autopilot send-back"
SENDBACK_SETTING = re.compile(r"^\s*-\s*SENDBACK_AUTO_MAX:\s*(\S+)\s*$")
SURVIVOR = re.compile(r"^FAIL  survivor ([0-9a-f]{8})\b", re.M)


def sendback_max(root: str) -> int:
    """t130: the last `- SENDBACK_AUTO_MAX: <n>` inside <EDIT> in the envelope, only where HEAD and the working tree
    agree (read as MUTANTS_MAX is, t109); else the default."""
    rel = os.path.join("docs", "cascade", "envelope.md")

    def last(text: str) -> str:
        got = ""
        for block in BLOCK.findall(text):
            for line in block.splitlines():
                m = SENDBACK_SETTING.match(line)
                if m and "{{" not in line:
                    got = m.group(1)
        return got
    try:
        now = last(open(os.path.join(root, rel), encoding="utf-8", errors="replace").read())
    except OSError:
        return SENDBACK_DEFAULT
    head = subprocess.run(["git", "-C", root, "show", f"HEAD:{rel}"], capture_output=True, text=True)
    then = last(head.stdout) if head.returncode == 0 else ""
    return int(now) if now and now == then and now.isdigit() else SENDBACK_DEFAULT


def sendback_moves(root: str, stage: str, slug: str) -> int:
    """t130: the committed EXECUTE X -> GENERATE X moves of this slice since the AUTOPILOT line last changed."""
    rel = os.path.relpath(hopstate_path(root), root)
    try:
        r = subprocess.run(["git", "-C", root, "log", "-p", "--reverse", "--format=tformat:@@COMMIT", f"-{HISTORY_VERSIONS}",
                            "--", rel], capture_output=True, text=True, timeout=60)
    except Exception:  # noqa: BLE001
        return 0
    states: list[tuple[str, str, str]] = []
    cur = {"CURRENT_HOP": "", "CURRENT_STAGE": "", "CURRENT_SLICE": ""}
    plan = None
    for line in r.stdout.splitlines() + ["@@COMMIT"]:
        if line == "@@COMMIT":
            states.append((cur["CURRENT_HOP"].upper(), cur["CURRENT_STAGE"], cur["CURRENT_SLICE"]))   # a repeat makes no E->G pair
            continue
        m = re.match(r"^\+(CURRENT_HOP|CURRENT_STAGE|CURRENT_SLICE|AUTOPILOT):[ \t]*(.*?)[ \t]*$", line)
        if m and m.group(1) == "AUTOPILOT":
            if m.group(2) != plan:
                plan, states = m.group(2), []   # a list signed again starts at 0
        elif m:
            cur[m.group(1)] = m.group(2)
    me = ("EXECUTE", stage, slug)
    return sum(1 for a, b in zip(states, states[1:]) if a == me and b == ("GENERATE", stage, slug))


def sendback(root: str, cur: tuple[str, str], before_path: str) -> str | None:
    """t130: None when EXECUTE cur -> GENERATE cur (cur on the signed list) is an autopilot send-back, else the reason
    it is not. SENDBACK_AUTO_MAX 0 is the limit check with no slot."""
    if cur[0] != "05b":
        return f"{NOT_SENDBACK}: only a 05b slice is sent back (this is stage {cur[0]})"
    cap = sendback_max(root)
    minutes = loop_minutes()
    try:
        pre_edge = gate_env(root, before_path)   # the same hand-over as the forward gate (t81)
        rc, out = run_gate(["bash", os.path.join(root, "tests", "loop.sh")], root, clean_env(pre_edge), minutes)
    except Exception as exc:  # noqa: BLE001
        return f"{NOT_SENDBACK}: could not run tests/loop.sh ({exc!r})"
    if rc is None:
        return f"{NOT_SENDBACK}: tests/loop.sh did not finish in {minutes} minutes (BDD_AUTOPILOT_LOOP_MINUTES)"
    if rc == 0:
        return f"{NOT_SENDBACK}: tests/loop.sh is n/n — the hop is accepted, not sent back"
    lines = out.splitlines()
    fails = [i for i, l in enumerate(lines) if l.startswith(("FAIL", "LOOP REFUSED"))]
    if len(fails) != 1 or lines[fails[0]].split() != ["FAIL", "bash", "tests/mutants.sh"]:
        return f"{NOT_SENDBACK}: the only failing goal line must be bash tests/mutants.sh — {failing_lines(out)}"
    log = ""
    for l in lines[fails[0] + 1:]:
        if not l[:1].isspace():
            break
        if l.strip().startswith("log: "):
            log = l.strip()[5:].strip()
    path = os.path.join(root, log)
    text = open(path, encoding="utf-8", errors="replace").read() if os.path.isfile(path) else ""   # no log: line -> the root, not a file
    ids = list(dict.fromkeys(SURVIVOR.findall(text)))
    if not ids:
        return f"{NOT_SENDBACK}: the mutants FAIL has no open survivor (no log: line, or no FAIL  survivor line in its log)"
    moves = sendback_moves(root, cur[0], cur[1])
    if moves >= cap:   # 0 = off
        return (f"autopilot send-back limit reached: {moves} of SENDBACK_AUTO_MAX {cap} for {cur[0]} {cur[1]} — "
                f"survivors {', '.join(ids)}; a human decides")
    print(f"autopilot: send-back {moves + 1}/{cap} for {cur[0]} {cur[1]} — survivors {', '.join(ids)}", file=sys.stderr)
    return None


NEVER_STAGES = {"11"}
FIELD = re.compile(r"^(CURRENT_HOP|CURRENT_STAGE|CURRENT_SLICE|AUTOPILOT):[ \t]*(.*?)[ \t]*$", re.M)   # never \s: it eats newlines
DLINE = re.compile(r"^(?:###\s*D\d+\b|D\d+\s*\||\s*(?:check|break|retired)\s*:)(?!.*\{\{).*$", re.M | re.I)   # retired: t68


HISTORY_VERSIONS = 400   # t87: how far back the hop state's git history is read for accepted entries


def accepted(root: str, plan: list[tuple[str, str]]) -> set | None:
    """t87: the list entries whose EXECUTE hop was accepted, from the hop-state file's own git history — or None when
    the history cannot be read (a shallow clone, no git), and the caller behaves as before t87.

    An entry is accepted when a committed version reads `EXECUTE <stage> <slug>` and the next committed version reads
    anything but EXECUTE or GENERATE of that slice. A send-back (EXECUTE -> GENERATE of the same slice) is not an
    accept; a rewind removes the commit. regress.md headings are not used: goal.sh writes them one hop later (C4)."""
    rel = os.path.relpath(hopstate_path(root), root)
    try:
        r = subprocess.run(["git", "-C", root, "log", "-p", "--reverse", "--format=tformat:@@COMMIT", f"-{HISTORY_VERSIONS}",
                            "--", rel], capture_output=True, text=True, timeout=60)
    except Exception:  # noqa: BLE001
        return None
    if r.returncode != 0 or "@@COMMIT" not in r.stdout:
        return None
    states: list[tuple[str, str, str]] = []
    cur = {"CURRENT_HOP": "", "CURRENT_STAGE": "", "CURRENT_SLICE": ""}
    for line in r.stdout.splitlines() + ["@@COMMIT"]:
        if line == "@@COMMIT":
            st = (cur["CURRENT_HOP"].upper(), cur["CURRENT_STAGE"], cur["CURRENT_SLICE"])
            if any(st) and (not states or states[-1] != st):
                states.append(st)
            continue
        m = re.match(r"^\+(CURRENT_HOP|CURRENT_STAGE|CURRENT_SLICE):[ \t]*(.*?)[ \t]*$", line)
        if m:
            cur[m.group(1)] = m.group(2)
    done = set()
    for a, b in zip(states, states[1:]):
        if a[0] == "EXECUTE" and not (b[1:] == a[1:] and b[0] in ("EXECUTE", "GENERATE")):
            done.add(a[1:])
    return {e for e in plan if e in done}


def stale(root: str, plan: list[tuple[str, str]]) -> str:
    """'' unless entry 1 is already accepted; else the status text naming accepted and remaining entries (t87)."""
    acc = accepted(root, plan)
    if not acc or plan[0] not in acc:
        return ""
    name = lambda es: ", ".join(f"{s} {sl}" for s, sl in es) or "none"   # noqa: E731
    return f"stale accepted: {name([e for e in plan if e in acc])}; remaining: {name([e for e in plan if e not in acc])}"


def fields(text: str) -> dict:
    d = {"CURRENT_HOP": "", "CURRENT_STAGE": "", "CURRENT_SLICE": "", "AUTOPILOT": ""}
    for m in FIELD.finditer(text):
        d[m.group(1)] = m.group(2).strip()
    return d


def entries(spec: str) -> list[tuple[str, str]]:
    out = []
    for part in [p.strip() for p in spec.split(",") if p.strip()]:
        bits = part.split()
        if len(bits) < 2:
            raise ValueError(f"bad AUTOPILOT entry {part!r}: want 'STAGE SLICE'")
        stage, slice_ = bits[0], " ".join(bits[1:])
        if stage in NEVER_STAGES or stage not in ALLOWED_STAGES:
            raise ValueError(f"AUTOPILOT entry {part!r}: stage {stage} may not be pre-signed — 11 (READY) and merge "
                             f"are the human's; allowed: {sorted(ALLOWED_STAGES)}")
        out.append((stage, slice_))
    return out


def decide(before: str, after: str, root: str) -> str | None:
    """Return None if the change is an allowed autopilot transition, else the reason it is not."""
    b, a = fields(before), fields(after)
    if a["AUTOPILOT"] != b["AUTOPILOT"]:
        return "the AUTOPILOT line is human-owned"
    if sorted(DLINE.findall(before)) != sorted(DLINE.findall(after)):
        return "D# lines are human-owned"
    if not b["AUTOPILOT"]:
        return "autopilot is off (no AUTOPILOT line signed by a human)"
    try:
        plan = entries(b["AUTOPILOT"])
    except ValueError as exc:
        return str(exc)
    cur = (b["CURRENT_STAGE"], b["CURRENT_SLICE"])
    nxt = (a["CURRENT_HOP"].upper(), a["CURRENT_STAGE"], a["CURRENT_SLICE"])
    idx = plan.index(cur) if cur in plan else -1
    hop = b["CURRENT_HOP"].upper()

    if idx < 0 and hop in ("GENERATE", "EXECUTE"):   # t87: an open hop off the list is not "no hop"
        return (f"the open hop ({hop} {cur[0]} {cur[1]}) is not on the signed list — a human takes its edges; "
                f"close it to NONE to start the list")
    if idx < 0 or hop in ("", "NONE"):
        if hop in ("", "NONE"):
            why = stale(root, plan)
            if why:
                return f"the signed list is stale ({why}) — retire or re-sign the AUTOPILOT: line"
        want = ("GENERATE",) + plan[0]
        return None if nxt == want else f"next allowed edge is GENERATE {plan[0][0]} {plan[0][1]}"
    if hop == "GENERATE":
        want = ("EXECUTE",) + plan[idx]
        if nxt != want:
            return f"next allowed edge is EXECUTE {plan[idx][0]} {plan[idx][1]}"
        if plan[idx][0] == "10":
            return None if os.path.exists(os.path.join(root, "docs", "cascade", "10-audit.md")) \
                else "no docs/cascade/10-audit.md — GENERATE the audit rows first"
        red = []   # name every red gate at once, so a halt tells the human everything that is missing
        # Exactly <stage>-<slug>.md, never a substring (t59): after years of slugs an old `06-audit-logging.md`
        # would stand in for a new `06 logging`, as the candidates or critique file would for its own slice.
        # 05b already needed this exact name through critique.sh. A missing spec is one red item, not an early
        # return: before a [diverge] pick the spec cannot exist yet, and the halt must still say a pick is due.
        spec_rel = f"docs/cascade/{plan[idx][0]}-{plan[idx][1]}.md"
        if not os.path.isfile(os.path.join(root, spec_rel)):
            red.append(f"no spec doc for slice {plan[idx][1]!r}: {spec_rel} does not exist — GENERATE first")
        # t57/t58: a 05b spec is not ready for the build until its critique is committed and answered and,
        # on a [diverge] brief, the human's pick is signed.
        for gate in ("critique.sh", "diverge.sh", "oracle.sh", "discovery.sh") if plan[idx][0] == "05b" else ():   # t89: oracle
            if gate == "discovery.sh":
                if not all(os.path.isfile(os.path.join(root, f)) for f in ("tests/discovery.sh", "tests/lib/discovery.py")):
                    red.append("FAIL discovery missing reader — fix: restore the installed pack")
                    continue
            elif not os.path.exists(os.path.join(root, "tests", gate)):
                continue
            before_path = sys.argv[1] if len(sys.argv) > 1 else ""
            env = clean_env(gate_env(root, before_path))
            try:
                args = ["bash", os.path.abspath(os.path.join(root, "tests", gate))]
                if gate == "discovery.sh":
                    args.extend(["review", "--head"])
                r = subprocess.run(args, cwd=root, env=env,
                                   capture_output=True, text=True, timeout=300)
            except Exception as exc:  # noqa: BLE001
                return f"FAIL could not run tests/{gate} ({exc!r}) — fix: check the script and retry"
            if r.returncode != 0:
                fails = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
                detail = "; ".join(fails[:3]) or f"FAIL tests/{gate} exited {r.returncode} — fix: check the installed script {r.stdout.strip()[-300:]}"
                red.append(f"tests/{gate} is red — {detail}")
        return " | ".join(red) or None
    if hop == "EXECUTE" and nxt == ("GENERATE",) + cur:   # t130: the autopilot send-back, checked first
        return sendback(root, cur, sys.argv[1] if len(sys.argv) > 1 else "")
    if hop == "EXECUTE":
        if idx + 1 >= len(plan):
            return "end of the signed list — a human takes the next edge"
        want = ("GENERATE",) + plan[idx + 1]
        if nxt != want:
            return f"next allowed edge is GENERATE {plan[idx + 1][0]} {plan[idx + 1][1]}"
        gate, name = ("audit.sh", "tests/audit.sh") if cur[0] == "10" else ("loop.sh", "tests/loop.sh")
        # Evaluate against the pre-edge hop state: the working tree already says GENERATE. The laws, the selector and
        # the validators read the repo itself (t81): only the hop fields come from the pre-edge copy.
        before_path = sys.argv[1] if len(sys.argv) > 1 else ""
        minutes = loop_minutes()
        try:
            rc, out = run_gate(["bash", os.path.join(root, "tests", gate)], root, clean_env(gate_env(root, before_path)), minutes)
        except Exception as exc:  # noqa: BLE001
            return f"could not run {name} ({exc!r})"
        if rc is None:
            return f"{name} did not finish in {minutes} minutes (BDD_AUTOPILOT_LOOP_MINUTES)"
        if rc == 0:
            # t90: a hop two builders worked waits for its switch review — read against the same pre-edge hop.
            sw = os.path.join(root, "tests", "switch.sh")
            if cur[0] != "10" and os.path.isfile(sw):
                try:
                    r = subprocess.run(["bash", sw], cwd=root, env=clean_env(gate_env(root, before_path)),
                                       capture_output=True, text=True, timeout=300)
                except Exception as exc:  # noqa: BLE001
                    return f"could not run tests/switch.sh ({exc!r})"
                if r.returncode != 0:
                    fails = [l.strip() for l in r.stdout.splitlines() if l.startswith("FAIL")]
                    return "tests/switch.sh is red — the builder changed during this hop: " + ("; ".join(fails[:3]) or r.stdout.strip()[-300:])
            if cur[0] != "10":   # t134: the signed scope gate, read against the same pre-edge hop
                try:
                    r = subprocess.run([sys.executable, "-B", os.path.join(root, "tests", "lib", "watchdog.py"), root,
                                        "--drift-block", f"docs/cascade/{cur[0]}-{cur[1]}.md"], cwd=root,
                                       env=clean_env(gate_env(root, before_path)), capture_output=True, text=True,
                                       timeout=120)
                except Exception as exc:  # noqa: BLE001
                    return f"scope gate could not run ({exc!r})"
                if r.returncode != 0:
                    return f"scope gate could not run: {r.stderr.strip()[-300:]}"
                paths = [p for p in r.stdout.splitlines() if p.strip()]
                if paths:
                    return "scope gate: changed path(s) the plan does not list: " + ", ".join(paths)
            if cur[0] == "05b":   # t145: execution law discovery on EXECUTE 05b accept edge
                why = exec_discovery_edge(root, cur[1], before_path)
                if why:
                    return why
            why = strict_edge(root, before_path)   # t136: a signed strict path is a human's edge, on every stage
            if why:
                return why
            return None
        if cur[0] == "10":
            return "tests/audit.sh is DIRTY — punch the rows it names, then re-audit"
        why = failing_lines(out)
        return "tests/loop.sh is not n/n — the hop is not done" + (f": {why} (logs in .cascade/loop/)" if why else "")
    return f"unknown hop {hop!r}"


def _exec_opening_due(root: str, slice_: str) -> bool:
    """t145 C5: inspect the EXECUTE 05b opening commit via git without importing discovery.py."""
    r = subprocess.run(["git", "-C", root, "log", "--first-parent", "--format=%H", "--",
                        "docs/cascade/hop-state.md", "docs/cascade/envelope.md"],
                       capture_output=True, text=True, timeout=30)
    open_sha = ""
    want = ("EXECUTE", "05b", slice_)
    for sha in (r.stdout.split() if r.returncode == 0 else ()):
        s = subprocess.run(["git", "-C", root, "show", f"{sha}:docs/cascade/hop-state.md"],
                           capture_output=True, text=True, timeout=30)
        if s.returncode != 0:
            s = subprocess.run(["git", "-C", root, "show", f"{sha}:docs/cascade/envelope.md"],
                               capture_output=True, text=True, timeout=30)
        if s.returncode != 0:
            break
        f = fields(s.stdout)
        if (f["CURRENT_HOP"].upper(), f["CURRENT_STAGE"], f["CURRENT_SLICE"]) != want:
            break
        open_sha = sha
    return (bool(open_sha)
            and subprocess.run(["git", "-C", root, "cat-file", "-e", f"{open_sha}:tests/discovery.sh"],
                               capture_output=True, timeout=30).returncode == 0
            and "review-exec" in subprocess.run(["git", "-C", root, "show", f"{open_sha}:tests/lib/discovery.py"],
                                                capture_output=True, text=True, timeout=30).stdout)


def exec_discovery_edge(root: str, slice_: str, before_path: str) -> str | None:
    """t145: None when execution law discovery passes (or n/a), else the refusal reason."""
    reader = os.path.join(root, "tests", "lib", "discovery.py")
    if not os.path.isfile(reader):
        return "FAIL discovery missing reader — fix: restore the installed pack" if _exec_opening_due(root, slice_) else None
    script = os.path.join(root, "tests", "discovery.sh")
    args = ["bash", os.path.abspath(script), "review-exec"] if os.path.isfile(script) else [sys.executable, "-B", reader, "review-exec"]
    try:
        r = subprocess.run(args, cwd=root, env=clean_env(gate_env(root, before_path)),
                           capture_output=True, text=True, timeout=300)
    except Exception as exc:  # noqa: BLE001
        return f"FAIL could not run tests/discovery.sh review-exec ({exc!r})"
    if r.returncode != 0:
        fails = [l.strip() for l in r.stdout.splitlines() if l.startswith("FAIL")]
        detail = "; ".join(fails[:3]) or r.stdout.strip()[-300:] or f"exited {r.returncode}"
        return f"tests/discovery.sh review-exec is red — {detail}"
    return None


def strict_edge(root: str, before_path: str) -> str | None:
    """t136: None when no changed path is a signed STRICT_PATHS path, else the halt reason. Computed by
    watchdog.py --strict from the diff, never chosen by the agent; a check that cannot run refuses."""
    try:
        r = subprocess.run([sys.executable, "-B", os.path.join(root, "tests", "lib", "watchdog.py"), root, "--strict"],
                           cwd=root, env=clean_env(gate_env(root, before_path)), capture_output=True, text=True,
                           timeout=120)
    except Exception as exc:  # noqa: BLE001
        return f"strict paths could not be checked ({exc!r})"
    if r.returncode != 0:
        return f"strict paths could not be checked: {r.stderr.strip()[-300:]}"
    paths = [p for p in r.stdout.splitlines() if p.strip()]
    return f"strict path {', '.join(paths)} — a human takes this edge" if paths else None


def status(root: str) -> str:
    """'off' | 'off-list HOP stage slice' | 'stale …' | 'done' | 'next GENERATE 05b x' | 'next EXECUTE 05b x' | 'error: …'."""
    env_path = hopstate_path(root)
    try:
        f = fields(open(env_path, encoding="utf-8", errors="replace").read())
    except OSError:
        return "off"
    if not f["AUTOPILOT"]:
        return "off"
    try:
        plan = entries(f["AUTOPILOT"])
    except ValueError as exc:
        return f"error: {exc}"
    cur = (f["CURRENT_STAGE"], f["CURRENT_SLICE"]); hop = f["CURRENT_HOP"].upper()
    idx = plan.index(cur) if cur in plan else -1
    if idx < 0 and hop in ("GENERATE", "EXECUTE"):
        return f"off-list {hop} {cur[0]} {cur[1]}"
    if hop in ("", "NONE"):
        why = stale(root, plan)
        if why:
            return why
    if idx < 0 or hop in ("", "NONE"):
        return f"next GENERATE {plan[0][0]} {plan[0][1]}"
    if hop == "GENERATE":
        return f"next EXECUTE {plan[idx][0]} {plan[idx][1]}"
    if idx + 1 >= len(plan):
        return "done"
    return f"next GENERATE {plan[idx + 1][0]} {plan[idx + 1][1]}"


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[1] == "--status":
        print(status(sys.argv[2])); return 0
    if len(sys.argv) == 4 and sys.argv[1] == "--exec-due":
        return 0 if _exec_opening_due(sys.argv[2], sys.argv[3]) else 1
    if len(sys.argv) != 4:
        print("usage: autopilot.py <before> <after> <root> | --status <root>", file=sys.stderr)
        return 64
    before = open(sys.argv[1], encoding="utf-8", errors="replace").read()
    after = open(sys.argv[2], encoding="utf-8", errors="replace").read()
    why = decide(before, after, sys.argv[3])
    if why:
        print(f"autopilot: not allowed — {why}", file=sys.stderr)
        return 1
    print("autopilot: allowed edge", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
