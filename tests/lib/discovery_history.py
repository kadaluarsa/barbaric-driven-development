#!/usr/bin/env python3
"""T146. Deterministic, offline, HEAD-only recurring-risk discovery across distinct completed slices."""
from __future__ import annotations

import hashlib
import json
import re
import subprocess

import discovery

SEND_BACK_RE = re.compile(r"^(?:cascade:\s*(?:autopilot\s+)?)?send[\s-]+back\b", re.I)
STATE_EVENT_RE = re.compile(r"\bstate:([A-Za-z0-9_.-]+)\s+event:([A-Za-z0-9_.-]+)\b", re.I)
TRANSITION_RE = re.compile(r"\btransition:\s*([^\n]+)", re.I)
SURV_RE = re.compile(r"^\|\s*([0-9a-f]{8})\s*\|", re.M)
SW_RE = re.compile(r"^\|\s*(R\d+)\s*\|", re.M)
LESSON_RE = re.compile(r"^LESSON\s+L\d+:", re.M)
DOC_FILES = {".gitignore", "README.md", "CHANGELOG.md", "USAGE.md", "AGENTS.md", "CLAUDE.md", "CONTROL-LINE.md", "LICENSE"}
INVERSE_EVENT = {
    "debit": "refund", "refund": "debit",
    "lock": "unlock", "unlock": "lock",
    "open": "close", "close": "open",
    "reserve": "release", "release": "reserve",
    "create": "delete", "delete": "create",
    "start": "stop", "stop": "start",
}
IMPACT_RANK = {"critical": 3, "advisory": 2, "incompatible-decisions": 2, "unpaired-state-transition": 1, "shared-file": 0, "repeated-test-target": 0}


def _git_text(*args: str) -> str:
    return subprocess.check_output(["git", "--literal-pathspecs", *args], text=True, timeout=60)


def _sha12(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:12]


def _is_doc(path: str) -> bool:
    return path.startswith(("docs/", ".cascade/")) or path in DOC_FILES


def _review_files(snap: discovery.Snapshot) -> dict[str, list[tuple[str, str, dict]]]:
    by_slug: dict[str, list[tuple[str, str, dict]]] = {}
    for path in sorted(snap.files):
        m_ex = re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)-execution-review\.md", path)
        m_ds = None if m_ex else re.fullmatch(r"docs/cascade/05b-([A-Za-z0-9._-]+)\.md", path)
        if not m_ex and not m_ds:
            continue
        slug = (m_ex or m_ds).group(1)
        heading = "## Execution law discovery" if m_ex else "## Law discovery"
        try:
            row = discovery.section(snap.read(path), optional=True, heading=heading)
        except ValueError:
            row = None
        if isinstance(row, dict) and row.get("slice") == slug:
            by_slug.setdefault(slug, []).append((path, heading, row))
    return by_slug


def _completed_slices(snap: discovery.Snapshot, reviews_by_slug: dict) -> tuple[dict[str, dict], bool, list[str]]:
    raw = _git_text(
        "log", "--full-history", "--reverse", "--topo-order", "--format=\x01%H %cs %s", "-p", "--unified=0",
        "--", discovery.STATE, discovery.ENVELOPE,
    )
    state = {"CURRENT_HOP": "", "CURRENT_STAGE": "", "CURRENT_SLICE": ""}
    versions: list[tuple[str, str, str, tuple[str, str, str]]] = []
    cur_meta: tuple[str, str, str] | None = None
    for ln in raw.splitlines():
        if ln.startswith("\x01"):
            if cur_meta is not None:
                versions.append((cur_meta[0], cur_meta[1], cur_meta[2], (state["CURRENT_HOP"].upper(), state["CURRENT_STAGE"], state["CURRENT_SLICE"])))
            parts = ln[1:].split(" ", 2)
            cur_meta = (parts[0], parts[1] if len(parts) > 1 else "", parts[2] if len(parts) > 2 else "")
            continue
        m = re.match(r"^\+(CURRENT_HOP|CURRENT_STAGE|CURRENT_SLICE):[ \t]*(.*?)\s*$", ln)
        if m:
            state[m.group(1)] = m.group(2)
    if cur_meta is not None:
        versions.append((cur_meta[0], cur_meta[1], cur_meta[2], (state["CURRENT_HOP"].upper(), state["CURRENT_STAGE"], state["CURRENT_SLICE"])))

    completed: dict[str, dict] = {}
    sendbacks: dict[str, list[str]] = {}
    first_open: dict[str, tuple[str, str]] = {}
    for idx, (sha, dt, subj, trip) in enumerate(versions):
        hop, stg, slc = trip
        if stg == "05b" and slc:
            first_open.setdefault(slc, (sha, dt))
        if idx == 0:
            continue
        _, _, _, prev = versions[idx - 1]
        if prev[0] == "EXECUTE" and prev[1] == "05b" and prev[2]:
            pslc = prev[2]
            if trip == ("GENERATE", "05b", pslc):
                sendbacks.setdefault(pslc, []).append(sha[:7])
            elif not (trip[1:] == ("05b", pslc) and trip[0] in ("GENERATE", "EXECUTE")):
                info = completed.setdefault(pslc, {"open_sha": first_open.get(pslc, (sha, dt))[0], "accept_sha": sha, "accept_date": dt, "sendbacks": []})
                info["accept_sha"], info["accept_date"] = sha, dt
        if SEND_BACK_RE.search(subj) and slc:
            sendbacks.setdefault(slc, []).append(sha[:7])

    for slc, info in completed.items():
        info["sendbacks"] = sorted(set(sendbacks.get(slc, [])))

    head_st = snap.state()
    open_now = head_st[2] if head_st[0] in ("GENERATE", "EXECUTE") and head_st[1] == "05b" else ""
    reasons: list[str] = []
    if _git_text("rev-parse", "--is-shallow-repository").strip() == "true":
        reasons.append("shallow-repository")
    for slc in sorted(reviews_by_slug):
        if slc not in completed and slc != open_now:
            reasons.append(f"unobserved-slice-history:{slc}")
    return completed, (not reasons), reasons


def _parse_all_decisions(snap: discovery.Snapshot) -> tuple[list[dict], list[dict], set[str]]:
    if discovery.DECISIONS not in snap.files:
        return [], [], set()
    text = snap.read(discovery.DECISIONS)
    active = discovery.parse_decisions(text)
    all_recs = [
        json.loads(ln.strip()[len("DECISION:"):].strip())
        for blk in discovery.EDIT_RE.findall(text)
        for ln in blk.splitlines()
        if ln.strip().startswith("DECISION:")
    ]
    superseded = {r["supersedes"] for r in all_recs if r.get("supersedes")}
    return all_recs, active, superseded


def _regress_by_slice(snap: discovery.Snapshot) -> dict[str, list[str]]:
    if discovery.REGRESS not in snap.files:
        return {}
    out: dict[str, list[str]] = {}
    cur = ""
    for ln in snap.read(discovery.REGRESS).splitlines():
        if ln.startswith("### "):
            cur = ln[4:].strip()
        elif ln.startswith("REGRESS:") and cur:
            cmd = ln[len("REGRESS:"):].strip()
            if cmd:
                out.setdefault(cur, []).append(cmd)
    return out


def _slice_survivors(snap: discovery.Snapshot, slug: str) -> list[str]:
    refs: list[str] = []
    mp = f"docs/cascade/05b-{slug}-mutants.md"
    if mp in snap.files:
        refs.extend(f"mutant:{m}" for m in SURV_RE.findall(snap.read(mp)))
    sp = f"docs/cascade/05b-{slug}-switch-review.md"
    if sp in snap.files:
        refs.extend(f"switch:{r}" for r in SW_RE.findall(snap.read(sp)))
    ep = "docs/cascade/shadow-evidence.jsonl"
    if ep in snap.files:
        refs.extend(
            f"shadow-miss:{m['miss_id']}"
            for ln in snap.read(ep).splitlines() if ln.strip()
            for obj in (json.loads(ln),) if obj.get("slice") == slug
            for m in obj.get("misses", [])
        )
    return sorted(set(refs))


def _slice_touched_files(open_sha: str, accept_sha: str) -> list[str]:
    out = _git_text("diff", "--name-only", f"{open_sha}..{accept_sha}")
    return sorted({p for p in out.splitlines() if p and not _is_doc(p)})


def _rev_meta(path: str) -> tuple[str, str]:
    line = _git_text("log", "-1", "--format=%H %cs", "--", path).strip()
    parts = line.split(" ", 1)
    return (parts[0], parts[1]) if len(parts) == 2 else ("", "")


def _build_leads(
    snap: discovery.Snapshot,
    completed: dict[str, dict],
    reg_by_slice: dict[str, list[str]],
    prop_groups: dict[str, dict],
    min_n: int,
) -> list[dict]:
    leads: list[dict] = []

    # 1. Shared-file leads (non-doc files modified or cited across >= min_n distinct completed slices)
    file_slices: dict[str, set[str]] = {}
    for slc, info in completed.items():
        for fp in info["touched_files"]:
            file_slices.setdefault(fp, set()).add(slc)
    for fp, slcs in sorted(file_slices.items()):
        if len(slcs) >= min_n:
            sl = sorted(slcs)
            leads.append({
                "key": f"lead:shared-file:{_sha12(fp)}",
                "kind": "lead",
                "lead_type": "shared-file",
                "impact": "shared-file",
                "target": fp,
                "distinct_slices": sl,
                "slice_count": len(sl),
                "revisions": sorted({completed[s]["accept_sha"][:7] for s in sl}),
                "locations": [f"{fp}:1"],
                "affected_features": sl,
                "coverage": sorted({cmd for s in sl for cmd in reg_by_slice.get(s, [])}),
                "state_label": "",
                "event_label": "",
                "question": f"Does shared file {fp} hide an unspoken cross-slice invariant across {', '.join(sl)}?",
                "note": "lead only (not proof)",
            })

    # 2. Repeated test targets across >= min_n distinct completed slices in regress.md
    cmd_slices: dict[str, set[str]] = {}
    for slc in completed:
        for cmd in reg_by_slice.get(slc, []):
            cmd_slices.setdefault(cmd, set()).add(slc)
    for cmd, slcs in sorted(cmd_slices.items()):
        if len(slcs) >= min_n:
            sl = sorted(slcs)
            leads.append({
                "key": f"lead:repeated-test-target:{_sha12(cmd)}",
                "kind": "lead",
                "lead_type": "repeated-test-target",
                "impact": "repeated-test-target",
                "target": cmd,
                "distinct_slices": sl,
                "slice_count": len(sl),
                "revisions": sorted({completed[s]["accept_sha"][:7] for s in sl}),
                "locations": [discovery.REGRESS + ":1"],
                "affected_features": sl,
                "coverage": [cmd],
                "state_label": "",
                "event_label": "",
                "question": f"Why does regression target `{cmd}` recur across {', '.join(sl)} — is an underlying law missing?",
                "note": "lead only (not proof)",
            })

    # 3. Unpaired state transitions: explicit `state:<S> event:<E>` paired strictly per (file, state); unlabeled `transition:` -> unknown
    events_by_file_state: dict[tuple[str, str], dict[str, set[str]]] = {}
    unknown_trans_slices: dict[str, set[str]] = {}
    for slc, info in completed.items():
        seq_by_file: dict[str, list[str]] = {}
        for item in info["findings"]:
            for fp in sorted({r.rpartition(":")[0] for r in item["evidence"]}):
                seq_by_file.setdefault(fp, []).append(item["sequence"])
        for fp in sorted(set(info["touched_files"]) | set(seq_by_file)):
            blob = (snap.read(fp) if fp in snap.files else "") + "\n" + "\n".join(seq_by_file.get(fp, ()))
            explicit = STATE_EVENT_RE.findall(blob)
            for st_lbl, ev_lbl in explicit:
                events_by_file_state.setdefault((fp, st_lbl.lower()), {}).setdefault(ev_lbl.lower(), set()).add(slc)
            if not explicit and TRANSITION_RE.search(blob):
                unknown_trans_slices.setdefault(fp, set()).add(slc)

    for (fp, st_lbl), ev_map in sorted(events_by_file_state.items()):
        for ev_lbl, slcs in sorted(ev_map.items()):
            inv = INVERSE_EVENT.get(ev_lbl, "")
            if inv and inv in ev_map:
                continue
            if len(slcs) >= min_n:
                sl = sorted(slcs)
                leads.append({
                    "key": f"lead:unpaired-state-transition:{_sha12(f'{fp}|{st_lbl}|{ev_lbl}')}",
                    "kind": "lead",
                    "lead_type": "unpaired-state-transition",
                    "impact": "unpaired-state-transition",
                    "target": f"{fp} ({st_lbl}:{ev_lbl})",
                    "distinct_slices": sl,
                    "slice_count": len(sl),
                    "revisions": sorted({completed[s]["accept_sha"][:7] for s in sl}),
                    "locations": [f"{fp}:1"],
                    "affected_features": sl,
                    "coverage": sorted({cmd for s in sl for cmd in reg_by_slice.get(s, [])}),
                    "state_label": st_lbl,
                    "event_label": ev_lbl,
                    "question": f"Does state={st_lbl} event={ev_lbl} in {fp} lack a paired inverse ({inv or 'counter-event'}) across {', '.join(sl)}?",
                    "note": "lead only (not proof)",
                })
    for fp, slcs in sorted(unknown_trans_slices.items()):
        if len(slcs) >= min_n:
            sl = sorted(slcs)
            leads.append({
                "key": f"lead:unpaired-state-transition:{_sha12(f'{fp}|unknown|unknown')}",
                "kind": "lead",
                "lead_type": "unpaired-state-transition",
                "impact": "unpaired-state-transition",
                "target": f"{fp} (unknown:unknown)",
                "distinct_slices": sl,
                "slice_count": len(sl),
                "revisions": sorted({completed[s]["accept_sha"][:7] for s in sl}),
                "locations": [f"{fp}:1"],
                "affected_features": sl,
                "coverage": sorted({cmd for s in sl for cmd in reg_by_slice.get(s, [])}),
                "state_label": "unknown",
                "event_label": "unknown",
                "question": f"Transition markers in {fp} across {', '.join(sl)} omit explicit state/event labels — add explicit state:/event: evidence?",
                "note": "lead only (not proof)",
            })

    # 4. Incompatible non-superseded active decisions across slices of the same property group
    for gid, g in sorted(prop_groups.items()):
        if g["incompatible"] and g["slice_count"] >= min_n:
            leads.append({
                "key": f"lead:incompatible-decisions:{_sha12(gid)}",
                "kind": "lead",
                "lead_type": "incompatible-decisions",
                "impact": "incompatible-decisions",
                "target": f"{g['subject']} ({gid})",
                "distinct_slices": g["distinct_slices"],
                "slice_count": g["slice_count"],
                "revisions": g["revisions"],
                "locations": g["locations"],
                "affected_features": g["affected_features"],
                "coverage": g["coverage"],
                "state_label": "",
                "event_label": "",
                "question": f"Reconcile conflicting decisions ({', '.join(g['decision_ids'])}) for {g['subject']}: {g['property']}?",
                "note": "lead only (not proof)",
            })

    leads.sort(key=lambda l: (-IMPACT_RANK.get(l["impact"], 0), -l["slice_count"], l["key"]))
    return leads


def history(args: list[str]) -> str:
    min_n = 2
    as_json = False
    i = 1
    while i < len(args):
        tok = args[i]
        if tok == "--min" and i + 1 < len(args) and re.fullmatch(r"[1-9][0-9]*", args[i + 1]):
            min_n = int(args[i + 1])
            i += 2
        elif tok == "--json":
            as_json = True
            i += 1
        else:
            raise ValueError("usage: history [--min N] [--json]")

    snap = discovery.Snapshot("HEAD")
    active_laws = snap.active_laws()
    reviews_by_slug = _review_files(snap)
    completed, complete, inc_reasons = _completed_slices(snap, reviews_by_slug)
    all_decs, active_decs, _ = _parse_all_decisions(snap)
    reg_by_slice = _regress_by_slice(snap)
    lessons_excluded = len(LESSON_RE.findall(snap.read("docs/cascade/lessons.md"))) if "docs/cascade/lessons.md" in snap.files else 0

    snap_cache: dict[str, discovery.Snapshot] = {"HEAD": snap}

    def get_snap(rev: str) -> discovery.Snapshot:
        return snap_cache.setdefault(rev, discovery.Snapshot(rev))

    for slc, info in completed.items():
        info["touched_files"] = _slice_touched_files(info["open_sha"], info["accept_sha"])
        info["survivors"] = _slice_survivors(snap, slc)
        info["findings"] = []
        info["occurrences"] = []
        for rpath, _, row in reviews_by_slug.get(slc, []):
            rev_sha, rev_date = _rev_meta(rpath)
            for item in row.get("findings", []):
                info["findings"].append(item)
                gid = discovery.finding_group(item)
                info["occurrences"].append({
                    "slice": slc, "group": gid, "row": row, "item": item,
                    "rev_sha": rev_sha, "rev": rev_sha[:7], "date": rev_date,
                })

    group_revs: dict[str, set[str]] = {}
    for slc, info in completed.items():
        for occ in info["occurrences"]:
            group_revs.setdefault(occ["group"], {"HEAD"}).update((occ["rev_sha"], info["accept_sha"]))

    active_by_sg: dict[tuple[str, str], list[dict]] = {}
    for d in active_decs:
        active_by_sg.setdefault((d["scope"], d["group"]), []).append(d)
    hist_by_group: dict[str, list[dict]] = {}
    for d in all_decs:
        hist_by_group.setdefault(d["group"], []).append(d)

    grouped: dict[str, dict] = {}
    for slc in sorted(completed):
        info = completed[slc]
        for occ in info["occurrences"]:
            gid, item, row = occ["group"], occ["item"], occ["row"]
            g = grouped.setdefault(gid, {
                "key": gid, "kind": "property", "subject": discovery.norm_text(item["subject"]),
                "property": discovery.norm_text(item["property"]), "severities": set(),
                "slices": set(), "revisions": set(), "locations": set(), "features": set(),
                "reg_refs": set(), "sb_refs": set(), "surv_refs": set(),
                "laws": set(), "dec_ids": set(), "dec_dates": set(), "dates": set(),
                "occ_states": [], "active_actions": set(),
            })
            g["severities"].add(item["severity"])
            g["slices"].add(slc)
            g["revisions"].add(occ["rev"])
            g["locations"].update(item["evidence"])
            g["features"].add(slc)
            g["features"].update(r.rpartition(":")[0] for r in item["evidence"])
            g["reg_refs"].update(reg_by_slice.get(slc, []))
            g["sb_refs"].update(info["sendbacks"])
            g["surv_refs"].update(info["survivors"])
            g["dates"].add(occ["date"])
            cand = active_by_sg.get((slc, gid), [])
            digests = (
                {discovery.finding_digest(discovery.finding_payload(get_snap(rv), slc, row, item, allow_missing=True))
                 for rv in group_revs[gid]}
                if cand else set()
            )
            matches = [d for d in cand if d["digest"] in digests]
            if matches:
                d = matches[-1]
                g["dec_ids"].add(d["id"])
                g["dec_dates"].add(d["date"])
                g["active_actions"].add(d["action"])
                if d["action"] == "link_law" and d["law"] in active_laws:
                    g["laws"].add(d["law"])
                    g["occ_states"].append("linked")
                elif d["action"] == "decline":
                    g["occ_states"].append("declined")
                else:
                    g["occ_states"].append("open")
            else:
                g["occ_states"].append("open")

    actionable: list[dict] = []
    covered: list[dict] = []
    dismissed: list[dict] = []
    prop_meta: dict[str, dict] = {}

    for gid, g in sorted(grouped.items()):
        sl = sorted(g["slices"])
        if len(sl) < min_n:
            continue
        hist_actions = {d["action"] for d in hist_by_group.get(gid, [])}
        occ_st = set(g["occ_states"])
        incompatible = ("decline" in g["active_actions"]) and bool(g["active_actions"] & {"link_law", "redesign"})
        if occ_st == {"linked"}:
            status = "covered"
        elif occ_st == {"declined"}:
            status = "dismissed"
        elif incompatible or bool(hist_actions & {"decline", "redesign"}):
            status = "reopened"
        else:
            status = "unresolved"
        impact = "critical" if "critical" in g["severities"] else "advisory"
        dates = sorted(d for d in g["dates"] if d)
        cov_list = sorted(g["laws"]) + sorted(g["reg_refs"])
        rec = {
            "key": gid,
            "kind": "property",
            "status": status,
            "impact": impact,
            "subject": g["subject"],
            "property": g["property"],
            "distinct_slices": sl,
            "slice_count": len(sl),
            "revisions": sorted(g["revisions"]),
            "locations": sorted(g["locations"]),
            "affected_features": sorted(g["features"]),
            "regression_refs": sorted(g["reg_refs"]),
            "sendback_refs": sorted(g["sb_refs"]),
            "survivor_refs": sorted(g["surv_refs"]),
            "coverage": cov_list,
            "decision_ids": sorted(g["dec_ids"]),
            "decision_dates": sorted(g["dec_dates"]),
            "first_seen_date": dates[0] if dates else "",
            "last_seen_date": dates[-1] if dates else "",
            "question": f"Should '{g['subject']}: {g['property']}' become a signed D# law across {', '.join(sl)}, or be declined with scope?",
        }
        prop_meta[gid] = {**rec, "incompatible": incompatible}
        (covered if status == "covered" else dismissed if status == "dismissed" else actionable).append(rec)

    rank_fn = lambda r: (-IMPACT_RANK.get(r["impact"], 0), -r["slice_count"], r["key"])  # noqa: E731
    actionable.sort(key=rank_fn)
    covered.sort(key=rank_fn)
    dismissed.sort(key=rank_fn)
    leads = _build_leads(snap, completed, reg_by_slice, prop_meta, min_n)

    unres_n = sum(1 for r in actionable if r["status"] == "unresolved")
    reop_n = len(actionable) - unres_n
    pend_dates = sorted(r["first_seen_date"] for r in actionable if r["first_seen_date"])
    summary = {
        "actionable": len(actionable),
        "unresolved": unres_n,
        "reopened": reop_n,
        "covered": len(covered),
        "dismissed": len(dismissed),
        "leads": len(leads),
        "completed_slices": len(completed),
        "min": min_n,
        "complete": complete,
        "process_lessons_excluded": lessons_excluded,
        "promotions": sum(1 for d in active_decs if d["action"] == "link_law"),
        "declines": sum(1 for d in active_decs if d["action"] == "decline"),
        "oldest_pending_date": pend_dates[0] if pend_dates else "",
    }
    payload = {
        "version": 1,
        "history_status": {"complete": complete, "completed_slices": len(completed), "reasons": inc_reasons},
        "actionable": actionable,
        "covered": covered,
        "dismissed": dismissed,
        "leads": leads,
        "summary": summary,
    }
    if as_json:
        return json.dumps(payload, indent=2)

    lines = [
        f"HISTORY_STATUS  complete={'true' if complete else 'false'}  completed_slices={len(completed)}  reasons={','.join(inc_reasons) if inc_reasons else 'none'}"
    ]
    for tag, bucket in (("ACTION", actionable), ("COVERED", covered), ("DISMISSED", dismissed)):
        for r in bucket:
            extra = ([f"  sendbacks: {','.join(r['sendback_refs'])}"] if r["sendback_refs"] else []) + (
                [f"  survivors: {','.join(r['survivor_refs'])}"] if r["survivor_refs"] else []
            )
            lines.extend([
                f"{tag}  {r['key']}  status={r['status']}  impact={r['impact']}  slices={r['slice_count']} ({','.join(r['distinct_slices'])})",
                f"  subject: {r['subject']}",
                f"  property: {r['property']}",
                f"  revisions: {','.join(r['revisions'])}",
                f"  locations: {','.join(r['locations'])}",
                f"  features: {','.join(r['affected_features'])}",
                f"  coverage: {', '.join(r['coverage']) if r['coverage'] else 'none'}",
                *extra,
                f"  question: {r['question']}",
            ])
    for l in leads:
        st_ln = [f"  state_label: {l['state_label']}  event_label: {l['event_label']}"] if (l["state_label"] or l["event_label"]) else []
        lines.extend([
            f"LEAD  {l['key']}  type={l['lead_type']}  impact={l['impact']}  slices={l['slice_count']} ({','.join(l['distinct_slices'])})",
            f"  target: {l['target']}",
            f"  revisions: {','.join(l['revisions'])}",
            f"  locations: {','.join(l['locations'])}",
            f"  features: {','.join(l['affected_features'])}",
            f"  coverage: {', '.join(l['coverage']) if l['coverage'] else 'none'}",
            *st_ln,
            f"  question: {l['question']}",
            f"  note: {l['note']}",
        ])
    lines.append(
        f"HISTORY_SUMMARY  actionable={summary['actionable']}  unresolved={unres_n}  reopened={reop_n}"
        f"  covered={summary['covered']}  dismissed={summary['dismissed']}  leads={summary['leads']}"
        f"  completed_slices={summary['completed_slices']}  min={min_n}  complete={'true' if complete else 'false'}"
        f"  process_lessons_excluded={lessons_excluded}"
    )
    return "\n".join(lines)
