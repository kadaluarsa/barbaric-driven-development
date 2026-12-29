#!/usr/bin/env python3
"""T147. Offline, read-only nightly recurring-risk summary, artifact, metrics, and local review helper."""
from __future__ import annotations

import datetime
import json
import os
import re
import subprocess
import sys

import discovery
import discovery_history

START_MARK = "<!-- bdd-law-discovery:start -->"
END_MARK = "<!-- bdd-law-discovery:end -->"
MARK_RE = re.compile(re.escape(START_MARK) + r".*?" + re.escape(END_MARK) + r"\n?", re.S)
CTRL_BIDI_RE = re.compile(r"[\x00-\x08\x0b-\x1f\x7f\u202a-\u202e\u2066-\u2069]")
URI_RE = re.compile(r"(?:https?|ftp|file)://\S+|(?:javascript|data|vbscript):\S+", re.I)
MD_META_RE = re.compile(r"([\\`\[\]()|*_~#])")
SAFE_REF_RE = re.compile(r"^[A-Za-z0-9._/@+-]+(?::[0-9]+)?$")
LEAD_KEY_RE = re.compile(r"\blead:[a-z0-9-]+:[0-9a-f]{12}\b")
DEC_ADD_RE = re.compile(r"^\+DECISION:\s*(\{.*\})\s*$")
STATUS_LABEL = {
    "ok": "FINDINGS PRESENT",
    "empty": "ZERO FINDINGS",
    "incomplete": "INCOMPLETE HISTORY",
    "error": "ERROR",
}


def _git_text(*args: str) -> str:
    return subprocess.check_output(["git", "--literal-pathspecs", *args], text=True, timeout=60)


def _is_ancestor(anc: str, desc: str) -> bool:
    r = subprocess.run(["git", "merge-base", "--is-ancestor", anc, desc], capture_output=True, timeout=30)
    return r.returncode == 0


def _fmt_rate(num: int, den: int) -> str:
    return "unavailable" if den == 0 else f"{num}/{den} ({100.0 * num / den:.1f}%)"


def _escape_md(text: object, max_len: int = 160) -> str:
    s = " ".join(CTRL_BIDI_RE.sub("", str(text)).split())
    s = URI_RE.sub("[external-link-removed]", s)
    s = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    s = MD_META_RE.sub(r"\\\1", s)
    return s[:max_len].rstrip("\\")


def _sanitize_ref(ref: str) -> str:
    s = CTRL_BIDI_RE.sub("", str(ref)).strip()
    if not s or s.startswith("/") or ".." in s or "://" in s or not SAFE_REF_RE.fullmatch(s):
        return "[omitted-unsafe-ref]"
    return f"`{s}`"


def _parse_args(args: list[str]) -> dict:
    cfg = {
        "min": 2,
        "out_dir": "",
        "summary": "",
        "as_of": "",
        "max_bytes": 16384,
        "paths": [],
        "as_json": False,
    }
    i = 1
    while i < len(args):
        tok = args[i]
        if tok == "--json":
            cfg["as_json"] = True
            i += 1
        elif tok == "--min" and i + 1 < len(args) and re.fullmatch(r"[1-9][0-9]*", args[i + 1]):
            cfg["min"] = int(args[i + 1])
            i += 2
        elif tok == "--out-dir" and i + 1 < len(args) and args[i + 1].strip():
            cfg["out_dir"] = args[i + 1]
            i += 2
        elif tok == "--summary" and i + 1 < len(args) and args[i + 1].strip():
            cfg["summary"] = args[i + 1]
            i += 2
        elif tok == "--as-of" and i + 1 < len(args) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", args[i + 1]):
            datetime.date.fromisoformat(args[i + 1])
            cfg["as_of"] = args[i + 1]
            i += 2
        elif tok == "--max-summary-bytes" and i + 1 < len(args) and re.fullmatch(r"[1-9][0-9]*", args[i + 1]) and int(args[i + 1]) >= 512:
            cfg["max_bytes"] = int(args[i + 1])
            i += 2
        elif tok == "--path" and i + 1 < len(args) and args[i + 1].strip().lstrip("./"):
            cfg["paths"].append(args[i + 1].strip().lstrip("./"))
            i += 2
        else:
            raise ValueError(f"invalid nightly argument: {tok}")
    return cfg


def _matches_path(item: dict, prefixes: list[str]) -> bool:
    cands = [item.get("target", "")] + list(item.get("locations", [])) + list(item.get("affected_features", []))
    for c in cands:
        base = str(c).split(":", 1)[0]
        for p in prefixes:
            pt = p.rstrip("/")
            if base == pt or base.startswith(pt + "/"):
                return True
    return False


def _decision_commits() -> dict[str, str]:
    raw = _git_text("log", "--full-history", "--reverse", "--format=\x01%H", "-p", "--unified=0", "--", discovery.DECISIONS)
    out: dict[str, str] = {}
    cur = ""
    for ln in raw.splitlines():
        if ln.startswith("\x01"):
            cur = ln[1:].strip()
            continue
        m = DEC_ADD_RE.match(ln)
        if m and cur:
            did = json.loads(m.group(1)).get("id", "")
            if did:
                out.setdefault(did, cur)
    return out


def _reviewed_advisory_keys(completed: dict[str, dict], reviews: dict) -> set[str]:
    reviewed: set[str] = set()
    for slc in completed:
        for _path, _heading, row in reviews.get(slc, []):
            reason = str(row.get("reason", ""))
            keys = LEAD_KEY_RE.findall(reason)
            if keys and len("".join(LEAD_KEY_RE.sub("", reason).split())) >= 20:
                reviewed.update(keys)
    return reviewed


def _compute_metrics(hist: dict, as_of_str: str, snap: discovery.Snapshot, completed: dict, reviews: dict) -> dict:
    as_of_date = datetime.date.fromisoformat(as_of_str)
    all_decs = discovery.parse_decisions(snap.read(discovery.DECISIONS)) if discovery.DECISIONS in snap.files else []
    decs_by_group: dict[str, list[dict]] = {}
    for d in all_decs:
        decs_by_group.setdefault(d["group"], []).append(d)
    dec_commits = _decision_commits() if all_decs else {}

    actionable = hist["actionable"]
    covered = hist["covered"]
    dismissed = hist["dismissed"]
    leads = hist["leads"]
    props = actionable + covered + dismissed
    act_keys = {r["key"] for r in actionable}

    rev_props = 0
    prom_n = 0
    decl_n = 0
    reop_n = 0
    by_prop: list[dict] = []

    for r in sorted(props, key=lambda x: x["key"]):
        gid = r["key"]
        g_decs = decs_by_group.get(gid, [])
        hist_actions = {d["action"] for d in g_decs}
        if g_decs:
            rev_props += 1
        if "link_law" in hist_actions:
            prom_n += 1
        if "decline" in hist_actions:
            decl_n += 1
        if gid in act_keys and bool(hist_actions & {"link_law", "decline", "redesign"}):
            reop_n += 1

        dec_ld = [d for d in g_decs if d["action"] in ("link_law", "decline")]
        if not dec_ld:
            continue
        dec_ld.sort(key=lambda d: d["date"])
        first_d = dec_ld[0]
        d_act = first_d["action"]
        d_date = first_d["date"]
        d_slices = {d["scope"] for d in dec_ld if d["date"] <= d_date}
        d_sha = dec_commits.get(first_d["id"], "")

        before = 0
        after = 0
        for slc in r["distinct_slices"]:
            s_info = completed[slc]
            s_date = s_info["accept_date"]
            if s_date > d_date:
                after += 1
            elif s_date < d_date:
                before += 1
            elif slc in d_slices:
                before += 1
            elif d_sha and s_info["accept_sha"] != d_sha and _is_ancestor(d_sha, s_info["accept_sha"]):
                after += 1
            else:
                before += 1
        by_prop.append({
            "key": gid,
            "subject": r["subject"],
            "property": r["property"],
            "status": r["status"],
            "decision_action": d_act,
            "decision_date": d_date,
            "slices_before": before,
            "slices_after": after,
            "recurred": after > 0,
        })

    rev_adv_keys = _reviewed_advisory_keys(completed, reviews)
    rev_adv = sum(1 for l in leads if l["key"] in rev_adv_keys)
    total_distinct = len(props) + len(leads)

    pend_dates = sorted(r["first_seen_date"] for r in actionable if r.get("first_seen_date"))
    oldest_age: int | str = (
        max(0, (as_of_date - datetime.date.fromisoformat(pend_dates[0])).days)
        if pend_dates else "unavailable"
    )

    p_rows = [x for x in by_prop if x["decision_action"] == "link_law"]
    d_rows = [x for x in by_prop if x["decision_action"] == "decline"]
    p_rec = sum(1 for x in p_rows if x["recurred"])
    d_rec = sum(1 for x in d_rows if x["recurred"])

    return {
        "as_of": as_of_str,
        "distinct_leads": {"total": total_distinct, "properties": len(props), "advisory_leads": len(leads)},
        "reviewed_leads": {"numerator": rev_props + rev_adv, "denominator": total_distinct, "rate": _fmt_rate(rev_props + rev_adv, total_distinct)},
        "promotions": {"numerator": prom_n, "denominator": rev_props, "rate": _fmt_rate(prom_n, rev_props), "total_decisions": hist["summary"]["promotions"]},
        "declines": {"numerator": decl_n, "denominator": rev_props, "rate": _fmt_rate(decl_n, rev_props), "total_decisions": hist["summary"]["declines"]},
        "reopened": {"numerator": reop_n, "denominator": rev_props, "rate": _fmt_rate(reop_n, rev_props)},
        "oldest_pending_age_days": oldest_age,
        "subsequent_recurrence": {
            "promoted": {"recurred": p_rec, "denominator": len(p_rows), "rate": _fmt_rate(p_rec, len(p_rows))},
            "declined": {"recurred": d_rec, "denominator": len(d_rows), "rate": _fmt_rate(d_rec, len(d_rows))},
            "by_property": by_prop,
        },
        "unknowns": [] if hist["history_status"]["complete"] else ["incomplete-history"],
    }


def _fmt_item_line(r: dict, lim: int = 120, max_refs: int = 3) -> str:
    refs = ", ".join(_sanitize_ref(x) for x in r["locations"][:max_refs])
    if r["kind"] == "property":
        return (
            f"- **{r['status']}** (`{r['impact']}`, {r['slice_count']} slices) "
            f"{_escape_md(r['subject'], lim)}: {_escape_md(r['property'], lim)} — refs: {refs}"
        )
    return (
        f"- **lead** (`{r['lead_type']}`, {r['slice_count']} slices) "
        f"`{r['key']}` {_sanitize_ref(r['target'])} — refs: {refs}"
    )


def _render_header(payload: dict) -> list[str]:
    st = payload["status"]
    hs = payload["history_status"]
    m = payload["metrics"]
    lines = [
        f"## Law Discovery Nightly — {STATUS_LABEL[st]}",
        "",
        f"- Status: `{st}` | Complete history: `{str(hs['complete']).lower()}` | Completed slices: `{hs['completed_slices']}`",
    ]
    if hs["reasons"]:
        lines.append(f"- Incomplete reasons: {', '.join(_escape_md(x, 80) for x in hs['reasons'])}")
    if payload.get("error"):
        lines.append(f"- Error: {_escape_md(payload['error'], 240)}")
        return lines
    sr = m["subsequent_recurrence"]
    lines.extend([
        f"- Distinct leads: `{m['distinct_leads']['total']}` (properties: `{m['distinct_leads']['properties']}`, advisory: `{m['distinct_leads']['advisory_leads']}`)",
        f"- Reviewed: `{m['reviewed_leads']['rate']}` | Promotions: `{m['promotions']['rate']}` | Declines: `{m['declines']['rate']}` | Reopened: `{m['reopened']['rate']}`",
        f"- Oldest pending age (days): `{m['oldest_pending_age_days']}` | Recurrence promoted: `{sr['promoted']['rate']}` | Recurrence declined: `{sr['declined']['rate']}`",
    ])
    if m["unknowns"]:
        lines.append(f"- Unknowns: {', '.join(m['unknowns'])}")
    return lines


def _render_report_md(payload: dict) -> str:
    lines = _render_header(payload)
    if payload["actionable"]:
        lines.extend(["", "### Actionable recurring properties", ""])
        lines.extend(_fmt_item_line(r, 320, 8) for r in payload["actionable"])
    if payload["leads"]:
        lines.extend(["", "### Advisory leads", ""])
        lines.extend(_fmt_item_line(l, 320, 8) for l in payload["leads"])
    return "\n".join(lines) + "\n"


def _render_summary_md(payload: dict, max_bytes: int) -> str:
    head = "\n".join(_render_header(payload))
    items = [_fmt_item_line(r) for r in payload["actionable"]] + [_fmt_item_line(l) for l in payload["leads"]]
    kept: list[str] = []
    trunc_tmpl = (
        f"\n_Truncated: {{rem}} item(s) omitted to stay within {max_bytes} bytes; "
        f"see full artifact report.md / report.json._"
    )
    for idx, line in enumerate(items):
        rem = len(items) - idx - 1
        foot = trunc_tmpl.format(rem=rem) if rem else ""
        body = head + "\n\n" + "\n".join(kept + [line]) + foot
        if len(f"{START_MARK}\n{body}\n{END_MARK}\n".encode("utf-8")) > max_bytes:
            omitted = len(items) - len(kept)
            final_body = head + ("\n\n" + "\n".join(kept) if kept else "") + trunc_tmpl.format(rem=omitted)
            return f"{START_MARK}\n{final_body}\n{END_MARK}\n"
        kept.append(line)
    body = head + ("\n\n" + "\n".join(kept) if kept else "")
    return f"{START_MARK}\n{body}\n{END_MARK}\n"


def _write_outputs(out_dir: str, sum_file: str, payload: dict, summary_md: str, report_md: str) -> None:
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
        with open(os.path.join(out_dir, "report.json"), "w", encoding="utf-8") as fh:
            fh.write(json.dumps(payload, indent=2) + "\n")
        with open(os.path.join(out_dir, "report.md"), "w", encoding="utf-8") as fh:
            fh.write(report_md)
        with open(os.path.join(out_dir, "summary.md"), "w", encoding="utf-8") as fh:
            fh.write(summary_md)
    if sum_file:
        prev = open(sum_file, encoding="utf-8").read() if os.path.isfile(sum_file) else ""
        m = MARK_RE.search(prev)
        if m:
            merged = prev[: m.start()] + summary_md + prev[m.end() :]
        else:
            sep = "" if (not prev or prev.endswith("\n")) else "\n"
            merged = prev + sep + summary_md
        with open(sum_file, "w", encoding="utf-8") as fh:
            fh.write(merged)


def nightly(args: list[str]) -> str:
    cfg = _parse_args(args)
    try:
        raw = discovery_history.history(["history", "--min", str(cfg["min"]), "--json"])
        hist = json.loads(raw)
        as_of = cfg["as_of"] or _git_text("log", "-1", "--format=%cs", "HEAD").strip()
        snap = discovery.Snapshot("HEAD")
        reviews = discovery_history._review_files(snap)
        completed, _, _ = discovery_history._completed_slices(snap, reviews)
        if cfg["paths"]:
            for k in ("actionable", "covered", "dismissed", "leads"):
                hist[k] = [x for x in hist[k] if _matches_path(x, cfg["paths"])]
        metrics = _compute_metrics(hist, as_of, snap, completed, reviews)
        complete = bool(hist["history_status"]["complete"])
        if not complete:
            status = "incomplete"
        elif len(hist["actionable"]) + len(hist["leads"]) == 0:
            status = "empty"
        else:
            status = "ok"
        payload = {
            "version": 1,
            "status": status,
            "history_status": hist["history_status"],
            "actionable": hist["actionable"],
            "covered": hist["covered"],
            "dismissed": hist["dismissed"],
            "leads": hist["leads"],
            "metrics": metrics,
        }
        report_md = _render_report_md(payload)
        summary_md = _render_summary_md(payload, cfg["max_bytes"])
        _write_outputs(cfg["out_dir"], cfg["summary"], payload, summary_md, report_md)
        return json.dumps(payload, indent=2) if cfg["as_json"] else summary_md.rstrip("\n")
    except Exception as exc:  # noqa: BLE001
        payload = {
            "version": 1,
            "status": "error",
            "error": str(exc),
            "history_status": {"complete": False, "completed_slices": 0, "reasons": ["report-error"]},
            "actionable": [],
            "covered": [],
            "dismissed": [],
            "leads": [],
            "metrics": {"unknowns": ["report-error"]},
        }
        report_md = _render_report_md(payload)
        summary_md = _render_summary_md(payload, cfg["max_bytes"])
        _write_outputs(cfg["out_dir"], cfg["summary"], payload, summary_md, report_md)
        print(json.dumps(payload, indent=2) if cfg["as_json"] else summary_md.rstrip("\n"))
        sys.exit(1)
