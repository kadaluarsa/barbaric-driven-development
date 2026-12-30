# Spec — 05b t147-law-discovery-nightly

## Before vs after

### Before

```mermaid
flowchart LR
  H["T146 local CLI\n(tests/discovery.sh history,\n114 KB unfiltered on this repo)"] -. "manual only;\nno scheduled report" .-> U["Human / Agent"]
  N["Optional nightly.yml\n(plan -> laws -> join, regress)"] --> L["DSHARP k/n + regress"]
  G["GENERATE 05b\n(handover.sh + pipeline doc)"] -. "no recurring-lead pointer" .-> S["New 05b spec"]
```

### After

```mermaid
flowchart LR
  subgraph Nightly ["Optional nightly.yml (read-only)"]
    LP["plan -> laws -> join\n(downloads nightly-* only;\nunchanged DSHARP k/n)"]
    RG["regress\n(unchanged)"]
    DJ["Separate discovery job\n(fetch-depth: 0, contents: read)"] --> NL["tests/discovery.sh nightly\n(bounded escaped summary +\nlaw-discovery-report artifact +\nmetrics & recurrence)"]
  end
  HO["handover.sh + Stage 05b doc\n(offline bounded pointer,\nno seam.py / loop.sh growth)"] --> HI["tests/discovery.sh nightly --min 2\n[--path <prefix>]"]
  HI --> RES["Link law / T143 proposal /\nsubstantive lead citation\n(no duplicate groups)"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Surfaces recurring cross-slice product risks on a nightly schedule with bounded, sanitized Markdown summaries, a `law-discovery-report` artifact (outside `join`'s `nightly-*` download glob), and explicit `ok` / `empty` / `incomplete` / `error` statuses. | Adds one read-only `discovery` job to `.github/workflows/nightly.yml` and one shipped helper `tests/lib/discovery_nightly.py`. |
| Measures whether recurring leads are useful (reviewed rate, promotion rate, decline rate, reopened rate including failed promotions, oldest pending age, and subsequent recurrence by property) with explicit `unavailable` for zero denominators. | On this pack repo's starting baseline (0 recurring properties, no `discovery-decisions.md`, 111 `shared-file` leads), nightly reports `FINDINGS PRESENT` from file churn with promotion/decline rates `unavailable` until decisions accumulate (grouping tuning is deferred until ten completed slices per `law-discovery-spec.md:207`). |
| Exposes a bounded, path-filterable local command (`bash tests/discovery.sh nightly --min 2 [--path <prefix>]`, `<= 16 KB` default) in `tests/handover.sh` and `product-e2e-gre-pipeline.md` instead of dumping 114 KB of raw `history` output, without touching `.claude/hooks/seam.py` (preserving D1 budget) or making nightly a hop dependency. | Agents explicitly invoke the bounded command during `GENERATE 05b` and pass `--path` to focus on planned paths rather than receiving automatic prompt history dumps. |
| Keeps report failures visibly red on the separate `discovery` job while isolating the artifact name (`law-discovery-report`) and job graph from `plan -> laws -> join` so `DSHARP k/n` and its downloaded inputs never change. | Discovery job failures must be inspected separately from the law proof verdict. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t147-law-discovery-nightly",
  "phase": "design",
  "examined": [
    "tests/lib/discovery.py:1483",
    "tests/lib/discovery_history.py:420",
    ".github/workflows/nightly.yml:82",
    "install.sh:82",
    "tests/handover.sh:1",
    "docs/cascade/product-e2e-gre-pipeline.md:562",
    "docs/cascade/laws/context.md:6",
    "tests/ac/t69_gradle_tuning.sh:374"
  ],
  "laws": ["D1"],
  "interaction": "Three cross-feature interactions exist: (1) nightly.yml join downloads artifacts matching pattern nightly-* (nightly.yml:82), so naming the discovery artifact nightly-* would collide with join's downloads; (2) recommending raw discovery.sh history --min 2 in handover.sh and Stage 05b injects 114 KB into agent context on this repo, whereas pointing to bounded discovery.sh nightly --min 2 [--path <prefix>] keeps local review output <= 16 KB while leaving .claude/hooks/seam.py untouched for D1; (3) install.sh --with-nightly strips only pack: (install.sh:88) and handover.sh output is asserted by T90/T103.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) governs .claude/hooks/seam.py and docs/cascade/skill-binding.md, neither of which this slice touches (+369 <= +400). Naming the discovery artifact law-discovery-report avoids join's nightly-* glob (nightly.yml:82); placing discovery before pack: preserves plan/laws/join/regress/pack and install.sh --with-nightly; using bounded discovery.sh nightly --min 2 [--path <prefix>] prevents 114 KB prompt bloat; emitting the handover line only on GENERATE 05b before Last decisions preserves T90 and T103. All non-D1 guarantees (nightly isolation, metric accuracy, escaping, red twin) are enforced by T147 AC1-AC5 plus T65/T66/T69/T78/T90/T103/T107/T138.",
  "findings": [],
  "impact": {
    "digest": "e837ba5453550888b99b4372488432565445b3f50d2b7ec43565227137e1e593",
    "dispositions": {
      "IMP-070c72cf": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t143-law-discovery-decisions.md:1", "tests/lib/discovery.py:1483"],
        "reason": "T143 decision parsing and append-only ownership rules stay untouched; discovery_nightly reads committed decisions read-only and never auto-signs or mutates proposals."
      },
      "IMP-a3395866": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t144-law-discovery-impact.md:1", "tests/lib/discovery.py:1483"],
        "reason": "T144 impact --plan code and schema stay untouched; discovery.py adds only the nightly subcommand dispatch."
      },
      "IMP-5d389650": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t145-law-discovery-execution.md:1", "tests/lib/discovery.py:1483"],
        "reason": "T145 review-exec and impact --diff stay untouched; T147 adds no blocking execution gate."
      },
      "IMP-4814bb63": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t146-law-discovery-history.md:1", "tests/lib/discovery_history.py:420"],
        "reason": "T146 discovery_history.py is reused read-only without modification, preserving its byte-identical output and JSON schema."
      },
      "IMP-dfd06c9c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t148-discovery-exempt-rename.md:1", "tests/lib/discovery.py:1483"],
        "reason": "T148 exempt-rename handling in _changed_entries is untouched by the nightly subcommand dispatch."
      },
      "IMP-76e85f01": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t149-validator-runtime-telemetry.md:1", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "Shares only t69 expected_install and USAGE.md; telemetry behavior and files are untouched."
      },
      "IMP-4fef6274": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t150-dependency-aware-test-selection.md:1", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "Shares only t69 expected_install and USAGE.md; T150 selection and affected.py are untouched."
      },
      "IMP-d0d3cd3b": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t151-shadow-validation.md:1", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "Shares only t69 expected_install and USAGE.md; T151 shadow validation is untouched."
      },
      "IMP-defd119c": {
        "status": "covered",
        "evidence": ["docs/cascade/05b-t152-validation-escalation.md:1", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "Shares only t69 expected_install and USAGE.md; T152 escalation logic is untouched."
      },
      "IMP-83fd6614": {
        "status": "covered",
        "evidence": ["docs/cascade/regress.md:178", "tests/ac/t69_gradle_tuning.sh:374"],
        "reason": "t69_gradle_tuning.sh is in regress.md; updating expected_install for ./tests/lib/discovery_nightly.py and preserving plan/laws/join/--with-nightly keeps T69 green."
      },
      "UNK-a4303ca1": {
        "status": "scope_reviewed",
        "reason": "Non-Gradle pack repo; manually checked all nightly workflow assertions across t65, t66, t69, t78, t107, t138, workflow_yaml.sh, plus t90/t103 handover assertions and D1 context budget."
      },
      "UNK-3ae25b72": {
        "status": "scope_reviewed",
        "reason": "141 trailing advisory text hints above the 100-row cap were truncated; all 10 required direct/dependency rows and all nightly/handover tests were inspected directly."
      }
    }
  }
}
```

## Contract

### 1. CLI interface, path scoping, and read-only guarantees

Add `bash tests/discovery.sh nightly [options]` dispatched by `tests/lib/discovery.py` to
`tests/lib/discovery_nightly.py`:

- `--min N` — minimum distinct completed slices per recurring item (positive integer, default `2`).
- `--out-dir DIR` — optional directory where deterministic full artifacts are written (`report.json`,
  `report.md`, `summary.md`), overwritten in place so repeated runs create zero duplicates.
- `--summary FILE` — optional Markdown summary file (e.g. `$GITHUB_STEP_SUMMARY`) updated idempotently
  via `<!-- bdd-law-discovery:start -->` ... `<!-- bdd-law-discovery:end -->` markers. If the markers
  already exist in `FILE`, that block is replaced in place; otherwise the marked block is appended while
  preserving unrelated content outside the markers.
- `--as-of YYYY-MM-DD` — optional reference date for `oldest_pending_age_days`; defaults to the `HEAD`
  commit date (`git log -1 --format=%cs HEAD`) so identical git snapshots yield byte-identical output
  offline.
- `--max-summary-bytes N` — strict UTF-8 byte ceiling for `summary.md`, stdout bounded summary, and the
  `--summary` block (integer `>= 512`, default `16384`).
- `--path PREFIX` (repeatable, non-empty) — optional local-review scope filter restricting `actionable`,
  `covered`, `dismissed`, and `leads` to items whose `locations`, `affected_features`, or `target` match
  any supplied repo-relative path prefix (keeping local `GENERATE 05b` reviews concise and relevant).
- `--json` — print the structured nightly JSON payload to stdout instead of the bounded Markdown summary.
- Reject unknown flags, missing/empty flag values, non-positive `--min`, malformed `--as-of`, or
  `--max-summary-bytes < 512` with a non-zero exit code before writing any file.
- When neither `--out-dir` nor `--summary` is provided, write no files and leave both the git index and
  working tree untouched. Never access the network, invoke any model, send external messages, or modify
  tracked repository files.

### 2. Four distinct report statuses

Every nightly run classifies its outcome into exactly one of four mutually exclusive statuses:

1. `error` (exit code `1`): underlying T146 `discovery_history.history(...)` failed (e.g. unreadable
   envelope/law registry, git error, corrupt output, or injected failure). Writes the bounded, escaped
   error summary to `--summary` (if set) and `report.json`/`report.md`/`summary.md` to `--out-dir`
   (if set), visibly labeled `ERROR` with the sanitized reason, distinct from `empty` and `incomplete`.
2. `incomplete` (exit code `0`): `history` succeeded with `history_status.complete == false` (shallow
   repository or committed review files lacking completion history). Visibly labeled `INCOMPLETE HISTORY`
   with explicit `reasons`, distinct from `empty` and `error`.
3. `empty` (exit code `0`): `history` succeeded with `history_status.complete == true`, zero actionable
   items, and zero advisory leads. Visibly labeled `ZERO FINDINGS`, distinct from `incomplete` and `error`.
4. `ok` (exit code `0`): `history` succeeded with `history_status.complete == true` and at least one
   actionable item or advisory lead. Visibly labeled `FINDINGS PRESENT`.

### 3. Metrics, denominators, unknowns, and recurrence by property

Computed deterministically from committed `HEAD` state, T146 history JSON, `docs/cascade/discovery-decisions.md`,
and completed slices' committed reviews:

- `distinct_leads`: `{total, properties, advisory_leads}` where `properties = len(actionable) + len(covered) + len(dismissed)`
  and `advisory_leads = len(leads)` and `total = properties + advisory_leads`.
- `reviewed_leads`: `{numerator, denominator, rate}` where `denominator = distinct_leads.total`:
  - A recurring property group counts as reviewed if it has at least one decision (`link_law`, `decline`,
    or `redesign`) in `docs/cascade/discovery-decisions.md` or `status in {"covered", "dismissed", "reopened"}`.
  - An advisory lead counts as reviewed ONLY when a **completed** slice's committed review (`05b-<S>.md` or
    `05b-<S>-execution-review.md` where `S` is a completed slice) explicitly cites its `lead:...` key inside
    the review JSON `reason` field alongside substantive rationale (at least 20 non-whitespace characters
    remaining after stripping all `lead:...` keys — preventing uncompleted drafts or bare pasted key lists
    from inflating the metric).
  - `rate` is `"unavailable"` whenever `denominator == 0`, else `"<num>/<den> (<pct>%)"`.
- `promotions`: `{numerator, denominator, rate, total_decisions}` where `numerator` is the count of
  recurring property groups that have a `link_law` decision (preserving promoted properties even when a
  later slice recurs instead of dropping them!), `denominator = reviewed_properties`, `rate = "unavailable"`
  when `denominator == 0`, and `total_decisions = summary["promotions"]`.
- `declines`: `{numerator, denominator, rate, total_decisions}` where `numerator` is the count of recurring
  property groups that have a `decline` decision, `denominator = reviewed_properties`, `rate = "unavailable"`
  when `denominator == 0`, and `total_decisions = summary["declines"]`.
- `reopened`: `{numerator, denominator, rate}` where `numerator` is the count of recurring property groups
  in `actionable` that have ANY prior `link_law`, `decline`, or `redesign` decision (surfacing both failed
  promotions and reopened declines!), `denominator = reviewed_properties`, and `rate = "unavailable"` when
  `denominator == 0`.
- `oldest_pending_age_days`: non-negative integer `(as_of - oldest_pending_date).days` when `actionable > 0`
  and `oldest_pending_date` is a valid `YYYY-MM-DD` date, else `"unavailable"`.
- `subsequent_recurrence`:
  - For each recurring property group `G` that has at least one `link_law` or `decline` decision in
    `docs/cascade/discovery-decisions.md`, take its earliest such decision's `(decision_action, decision_date)`
    and classify each completed slice in `G["distinct_slices"]` as `before` or `after` that decision:
    compare `accept_date` against `decision_date` (`>` is `after`, `<` is `before`); on same-day ties,
    a slice explicitly named by a decision on `G` at or before that date is `before`, otherwise a slice
    whose `accept_sha` is a strict descendant of the commit introducing that decision ID
    (`git merge-base --is-ancestor dec_sha accept_sha` with `dec_sha != accept_sha`) is `after`.
  - Emit `by_property` (sorted by `key`) with `{key, subject, property, status, decision_action, decision_date, slices_before, slices_after, recurred}`
    plus aggregate buckets `promoted` and `declined`, each `{recurred, denominator, rate}` with
    `rate = "unavailable"` whenever `denominator == 0`.
- `unknowns`: sorted list containing `"incomplete-history"` whenever `history_status.complete == false`.

### 4. Untrusted text escaping, repo-only references, and bounded summaries

All untrusted fields (`subject`, `property`, `question`, `target`, `note`, `slice`, `reason`, error text)
rendered into Markdown (`summary.md`, `--summary`, stdout summary, and `report.md`) pass through strict
sanitization:

- Strip ASCII control characters (`\x00-\x1f`, `\x7f`) and Unicode bidi override characters
  (`\u202a-\u202e`, `\u2066-\u2069`), collapsing whitespace/newlines into single spaces so untrusted
  content cannot inject Markdown headings, tables, blockquotes, fenced blocks, or marker comments.
- Strip/defang external URI schemes (`https?://`, `ftp://`, `javascript:`, `data:`, `vbscript:`, `file://`)
  to `[external-link-removed]`.
- Validate evidence references (`locations`, `revisions`, `affected_features`): publish only safe
  repository-relative paths (`path` or `path:line` with no `..`, no leading `/`, no `://`, and no
  whitespace/control/HTML/Markdown-link metacharacters); replace invalid references with `[omitted-unsafe-ref]`.
  Never emit clickable Markdown links to external URLs.
- Escape HTML (`&`, `<`, `>`) and Markdown metacharacters (`\`, `` ` ``, `[`, `]`, `(`, `)`, `|`, `*`,
  `_`, `~`, `#`) before rendering.
- Bound stdout summary, `summary.md`, and the `--summary` block strictly to `<= --max-summary-bytes` UTF-8
  bytes (default `16384`, min `512`, including start/end markers and truncation footer). When rows are
  omitted to fit the budget, emit an explicit truncation line stating omitted actionable and lead counts
  and referencing `report.md` / `report.json`. The full artifact `report.md` / `report.json` retains all
  items (still sanitized).

### 5. Separate read-only nightly job and offline installs

- In `.github/workflows/nightly.yml`, add a separate `discovery:` job before `pack:`:
  - `permissions: contents: read`
  - `runs-on: ubuntu-latest`, `timeout-minutes: 15`
  - `actions/checkout@v4` with `fetch-depth: 0`
  - Step running `bash tests/discovery.sh nightly --min 2 --out-dir .cascade/nightly/discovery --summary "${GITHUB_STEP_SUMMARY:-.cascade/nightly/discovery/summary.md}"`
    without `continue-on-error` (so failures remain visibly red on the `discovery` job).
  - Step `actions/upload-artifact@v4` with `if: always()`, `name: law-discovery-report` (explicitly outside
    `join`'s `pattern: nightly-*` download glob!), `path: .cascade/nightly/discovery`,
    `include-hidden-files: true`.
  - Independent of `plan`, `laws`, `join`, `regress`, and `pack`: neither `needs:` them nor is depended
    on by `join`, preserving the nightly law proof matrix, downloaded artifacts, exit status, and read-only
    permissions.
- `install.sh --with-nightly` continues to strip `pack:` while shipping `plan`, `laws`, `join`, `regress`,
  and `discovery`, and never overwrites an existing product `nightly.yml`.
- `install.sh` without `--with-nightly` installs no `nightly.yml` while shipping `tests/discovery.sh`,
  `tests/lib/discovery.py`, `tests/lib/discovery_history.py`, `tests/lib/discovery_nightly.py`, and
  `tests/handover.sh` so the full local review path works offline.

### 6. Local review guidance and non-duplicating resolution

- `tests/handover.sh`: when `CURRENT_HOP` is `GENERATE`, `CURRENT_STAGE` is `05b`, and
  `tests/discovery.sh` exists, print one explicit guidance line right after `builders:` (and before
  `Last decisions`):
  `discovery: bash tests/discovery.sh nightly --min 2 [--path <path>]  (bounded recurring leads; link law, record t143 proposal, or note insufficient evidence)`
  Never execute `history`/`nightly` inside `handover.sh`, never modify `Last decisions`, and never touch
  `.claude/hooks/seam.py` (preserving D1 budget).
- `docs/cascade/product-e2e-gre-pipeline.md`: under `## Stage 05b`, instruct agents during `GENERATE 05b`
  to inspect `bash tests/discovery.sh nightly --min 2 [--path <path>]` offline (bounded summary, never
  bulky raw history and never gated on nightly availability), reconstruct the failure sequence for relevant
  leads, and either link an existing protection, record a T143 proposal (using the same subject and property
  so it does not duplicate), or explain insufficient evidence citing the lead key with substantive rationale.

## Acceptance criteria

| AC | Requirement |
|---|---|
| AC1 | Fresh full-history checkout with 0 slices emits `status=empty` (`ZERO FINDINGS`) with all zero-denominator rates and `oldest_pending_age_days` as `unavailable`; shallow clone and unobserved-review repo emit `status=incomplete` (`INCOMPLETE HISTORY`) with `unknowns` naming `incomplete-history`; full-history repo with recurring properties, advisory leads, non-recurring promoted (`link_law`), recurring promoted (`link_law` followed by a later slice — counted in `promotions`, `reopened`, and `subsequent_recurrence.promoted.recurred`), declined (`decline`), reopened declined, same-day tie + strict-descendant ordering, and zero-promoted denominator emits `status=ok` with accurate metrics, `oldest_pending_age_days` (`--as-of`), and `subsequent_recurrence` (`promoted` vs `declined` and `by_property`), preserving zero denominators as `unavailable`. |
| AC2 | Malicious Markdown/HTML/script/image/link/all-URI-schemes (`http:`, `https:`, `ftp:`, `javascript:`, `data:`, `vbscript:`, `file:`)/control+bidi-char/marker-spoof payloads, unsafe evidence references (`../secret`, external URL -> `[omitted-unsafe-ref]`), and oversized output (80+ recurring groups) are strictly escaped/defanged and bounded to `<= --max-summary-bytes` with an explicit truncation notice pointing to `report.md`/`report.json`; repeated runs against the same `--out-dir` and `--summary` file (preserving unrelated content outside markers) are idempotent with zero duplicates. |
| AC3 | An injected `discovery_history` failure (broken history module / missing envelope) causes `tests/discovery.sh nightly` to exit `1`, emit `status=error` (visibly distinct from `empty` and `incomplete`), and write a sanitized error summary + `report.json` artifact, while the split nightly law proof (`nightly_plan.py` -> `dsharp_strength.sh --part` -> `--join`) still sees every declared law exactly once with unchanged `DSHARP k/n` and exit status; red twin runs the exact same failure-visibility checker against a mutated silent-`empty`/exit-0 `discovery_nightly.py` and proves the checker rejects it. |
| AC4 | `.github/workflows/nightly.yml` parses cleanly (`workflow_yaml.sh`), defines a separate read-only `discovery:` job (`contents: read`, `fetch-depth: 0`, `upload-artifact` with `if: always()` and artifact name NOT matching `join`'s `nightly-*` glob, independent of `plan`/`laws`/`join`) while keeping `plan`/`laws`/`join`/`regress`/`pack` intact; `install.sh --with-nightly` ships `discovery` and strips `pack:`; an offline install without `--with-nightly` ships no `nightly.yml` yet runs `history`, `nightly`, and `handover.sh` cleanly; `handover.sh` shows the bounded `discovery.sh nightly --min 2` line only on `GENERATE 05b` (preserving `EXECUTE`/`NONE` and `Last decisions`); live repo `discovery.sh nightly --min 2` stays `<= 16384` bytes and `--path` filters relevant leads; `product-e2e-gre-pipeline.md` documents local lead review; `D1` context budget stays green (`<= +400`). |
| AC5 | A subsequent completed `05b` review addressing a recurring property (via T143 proposal or human `link_law`/`decline`) or citing an advisory `lead:...` key in `reason` with substantive rationale updates `reviewed_leads`/`promotions`/`declines`/`subsequent_recurrence` without duplicating any group or lead; uncompleted drafts and bare pasted lead keys do NOT inflate `reviewed_leads`; invalid CLI flags/values exit non-zero without writing files; default invocation without `--out-dir`/`--summary` leaves index and working tree untouched. |
