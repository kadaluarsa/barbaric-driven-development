# Hop state

> 🧑 **HUMAN-OWNED FILE.** Every `CURRENT_HOP`, `CURRENT_STAGE`, `CURRENT_SLICE`, and `AUTOPILOT:` line
> is yours. The agent proposes changes; you approve in the permission dialog — that click is your signature.
> Works from any Claude Code client (Remote, web included) — no terminal needed.
> Fallback for plain git: `bash tests/sign.sh`.

This file turns over three or four times per slice — that is the hop
counter ticking, not drift. It is kept apart from `envelope.md` so your laws keep a readable history:
`git log docs/cascade/envelope.md` shows decisions, this one shows movement.

---

## 🧑 HUMAN: Decision points in this file

| Line | What you decide | How |
|---|---|---|
| `CURRENT_HOP:` | Whether a cascade is running | `NONE` = idle. `GENERATE` or `EXECUTE` = hop in progress. |
| `CURRENT_STAGE:` | Which stage is active | Agent proposes; you approve the edge. |
| `CURRENT_SLICE:` | Which slice is active | Agent proposes; you approve. |
| `AUTOPILOT:` | Pre-sign a list of slices | Fill inside `<EDIT>` — agent advances automatically. |

---

## Where are we?

```
CURRENT_HOP: GENERATE
CURRENT_STAGE: 05b
CURRENT_SLICE: t150-dependency-aware-test-selection
```

`NONE` means no cascade is running. `GENERATE` writes spec, plan and (on 05b) the slice's frozen oracle; `EXECUTE` builds one named
slice. One hop per reply, and you s``tand on every edge between them.

---

## Overnight list

<EDIT>
AUTOPILOT: 05b t143-law-discovery-decisions, 05b t144-law-discovery-impact, 05b t145-law-discovery-execution, 05b t149-validator-runtime-telemetry, 05b t148-discovery-exempt-rename, 05b t150-dependency-aware-test-selection, 05b t151-shadow-validation, 05b t152-validation-escalation, 05b t146-law-discovery-history, 05b t147-law-discovery-nightly, 05b t153-selective-acceptance
</EDIT>

Empty means you take every hop edge yourself. Sign a list — `AUTOPILOT: 05b checkout, 05b refunds,
10 audit` — and the agent advances along it while every law stays green, halting the moment one does not.
Stage 11 and the merge can never be listed. See USAGE.md §B3.

---

## 🤖 AGENT: Rules for reading this file

| Rule | Detail |
|---|---|
| `CURRENT_HOP` | Determines what you may do: `NONE` = idle. `GENERATE` = spec+plan only. `EXECUTE` = build only. |
| `AUTOPILOT:` | Only advance to the next entry on the list, or take the autopilot send-back edge `EXECUTE X -> GENERATE X` when its computed trigger holds, up to `SENDBACK_AUTO_MAX` (t130). Never skip entries. Never add new ones. |
| `<EDIT>` block | Never write inside it. If `AUTOPILOT:` is still inside `<EDIT>`, the list is unsigned. |
| Edge lines | After every hop, print `STITCH NEEDED: ...` and stop. |
