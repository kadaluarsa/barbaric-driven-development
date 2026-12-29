# Spec — 05b t147-law-discovery-nightly

## Before vs after

### Before

```mermaid
flowchart LR
  H["T146 local CLI\n(tests/discovery.sh history)"] -. "manual only;\nno scheduled report" .-> U["Human / Agent"]
  N["Optional nightly.yml\n(plan -> laws -> join, regress)"] --> L["DSHARP k/n + regress"]
  G["GENERATE 05b\n(handover.sh + pipeline doc)"] -. "no recurring-lead pointer" .-> S["New 05b spec"]
```

### After

```mermaid
flowchart LR
  subgraph Nightly ["Optional nightly.yml (read-only)"]
    LP["plan -> laws -> join\n(unchanged DSHARP k/n)"]
    RG["regress\n(unchanged)"]
    DJ["Separate discovery job\n(fetch-depth: 0, contents: read)"] --> NL["tests/discovery.sh nightly\n(bounded escaped summary +\nfull report artifact +\nmetrics & recurrence)"]
  end
  HO["handover.sh + Stage 05b doc\n(offline local pointer,\nno seam.py / loop.sh growth)"] --> HI["tests/discovery.sh history --min 2"]
  HI --> RES["Link law / T143 proposal /\nexplain insufficient evidence\n(no duplicate groups)"]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| Surfaces recurring cross-slice product risks on a nightly schedule with bounded, sanitized Markdown summaries, full report artifacts, and explicit `ok` / `empty` / `incomplete` / `error` statuses. | Adds one read-only `discovery` job (~seconds) to `.github/workflows/nightly.yml` and one shipped helper `tests/lib/discovery_nightly.py`. |
| Measures whether recurring leads are useful (reviewed rate, promotion rate, decline rate, reopened rate, oldest pending age, and subsequent recurrence by property) with explicit `unavailable` for zero denominators. | Metrics reflect committed git truth only (`HEAD` reviews, decisions, and completed slices); unrecorded off-repo discussions appear as unreviewed/unknown. |
| Exposes the same offline local review command in `tests/handover.sh` and `product-e2e-gre-pipeline.md` without touching `.claude/hooks/seam.py` (preserving D1 budget) or making nightly a hop dependency. | Agents still explicitly invoke `bash tests/discovery.sh history --min 2` during `GENERATE 05b` rather than receiving automatic prompt history dumps. |
| Isolates report failures completely from the nightly law proof (`plan -> laws -> join`) so an injected discovery failure is visibly red without altering `DSHARP k/n`. | Discovery job failures must be inspected separately from the law proof verdict. |

## Law discovery

```json
{
  "version": 1,
  "slice": "t147-law-discovery-nightly",
  "phase": "design",
  "examined": [
    "tests/lib/discovery.py:1483",
    "tests/lib/discovery_history.py:420",
    ".github/workflows/nightly.yml:1",
    "install.sh:82",
    "tests/handover.sh:1",
    "docs/cascade/product-e2e-gre-pipeline.md:562",
    "docs/cascade/laws/context.md:6",
    "tests/ac/t69_gradle_tuning.sh:374"
  ],
  "laws": ["D1"],
  "interaction": "Adding the separate read-only discovery job to .github/workflows/nightly.yml, dispatching nightly in tests/lib/discovery.py, adding one GENERATE-05b guidance line to tests/handover.sh, and documenting local lead review in product-e2e-gre-pipeline.md interacts with install.sh --with-nightly, existing nightly law proof tests (t65, t66, t69, t78, t107, t138), handover output tests (t90, t103), and the D1 prompt-hook context budget.",
  "verdict": "covered",
  "reason": "D1 (docs/cascade/laws/context.md:6) governs .claude/hooks/seam.py and docs/cascade/skill-binding.md, neither of which this slice touches, keeping prompt growth at +369 <= +400. Placing the discovery job before pack: in .github/workflows/nightly.yml preserves plan/laws/join/regress/pack and install.sh --with-nightly pack-stripping without editing install.sh or dsharp_strength.sh. Emitting the handover discovery pointer only on GENERATE 05b before Last decisions preserves T90 and T103 handover invariants.",
  "findings": [],
  "impact": {
    "digest": "c90e4788f74638203542669d5ba9acb31ef78cf8896e412b5622bc873536cf1f",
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

### 1. CLI interface and read-only guarantees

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
- `--max-summary-bytes N` — strict UTF-8 byte ceiling for `summary.md` and the `--summary` block
  (integer `>= 512`, default `16384`).
- `--json` — print the structured nightly JSON payload to stdout instead of the bounded text/Markdown
  summary.
- Reject unknown flags, missing flag values, non-positive `--min`, malformed `--as-of`, or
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
and committed `05b-*.md` / `05b-*-execution-review.md` reviews:

- `distinct_leads`: `{total, properties, advisory_leads}` where `properties = len(actionable) + len(covered) + len(dismissed)`
  and `advisory_leads = len(leads)` and `total = properties + advisory_leads`.
- `reviewed_leads`: `{numerator, denominator, rate}` where `denominator = distinct_leads.total`. A property
  group counts as reviewed if `decision_ids` is non-empty or `status in {"covered", "dismissed", "reopened"}`.
  An advisory lead counts as reviewed if any committed slice review (`05b-*.md` or `05b-*-execution-review.md`)
  explicitly references its `lead:...` key (e.g. explaining insufficient evidence or citing protection).
  `rate` is `"unavailable"` whenever `denominator == 0`, else `"<num>/<den> (<pct>%)"`.
- `promotions`: `{numerator, denominator, rate, total_decisions}` where `numerator = len(covered)`,
  `denominator = reviewed_properties`, `rate = "unavailable"` when `denominator == 0`, and
  `total_decisions = summary["promotions"]`.
- `declines`: `{numerator, denominator, rate, total_decisions}` where `numerator = len(dismissed)`,
  `denominator = reviewed_properties`, `rate = "unavailable"` when `denominator == 0`, and
  `total_decisions = summary["declines"]`.
- `reopened`: `{numerator, denominator, rate}` where `numerator = summary["reopened"]`,
  `denominator = reviewed_properties`, `rate = "unavailable"` when `denominator == 0`.
- `oldest_pending_age_days`: non-negative integer `(as_of - oldest_pending_date).days` when `actionable > 0`
  and `oldest_pending_date` is a valid `YYYY-MM-DD` date, else `"unavailable"`.
- `subsequent_recurrence`:
  - For each recurring property group `G` that has at least one `link_law` or `decline` decision in
    `docs/cascade/discovery-decisions.md`, take its earliest such decision's `(decision_action, decision_date)`
    and classify each completed slice in `G["distinct_slices"]` as `before` or `after` that decision:
    compare `accept_date` against `decision_date` (`>` is `after`, `<` is `before`); on same-day ties,
    a slice explicitly named by a decision on `G` at or before that date is `before`, otherwise a slice
    whose `accept_sha` is a strict descendant of the commit introducing that decision ID is `after`.
  - Emit `by_property` (sorted by `key`) with `{key, subject, property, status, decision_action, decision_date, slices_before, slices_after, recurred, unknown_dates}`
    plus aggregate buckets `promoted` and `declined`, each `{recurred, denominator, rate}` with `rate = "unavailable"`
    whenever `denominator == 0`.
- `unknowns`: sorted list of machine-readable unknown reasons (e.g. `incomplete-history`,
  `missing-pending-date`, `missing-recurrence-date`).

### 4. Untrusted text escaping, repo-only references, and bounded summaries

All untrusted fields (`subject`, `property`, `question`, `target`, `note`, `slice`, `reason`, error text)
rendered into Markdown (`summary.md`, `--summary`, and `report.md`) pass through strict sanitization:

- Strip ASCII control characters (`\x00-\x1f`, `\x7f`) and Unicode bidi override characters
  (`\u202a-\u202e`, `\u2066-\u2069`), collapsing whitespace/newlines into single spaces so untrusted
  content cannot inject Markdown headings, tables, blockquotes, fenced blocks, or marker comments.
- Strip/defang external URI schemes (`https?://`, `ftp://`, `javascript:`, `data:`, `vbscript:`, `file://`)
  to `[external-link-removed]`.
- Validate evidence references (`locations`, `revisions`, `affected_features`): publish only safe
  repository-relative paths (`path` or `path:line` with no `..`, no leading `/`, no `://`, and no
  whitespace/HTML/Markdown-link metacharacters); replace invalid references with `[omitted-unsafe-ref]`.
  Never emit clickable Markdown links to external URLs.
- Escape HTML (`&`, `<`, `>`) and Markdown metacharacters (`\`, `` ` ``, `[`, `]`, `(`, `)`, `|`, `*`,
  `_`, `~`, `#`) before rendering.
- Bound `summary.md` and the `--summary` block strictly to `<= --max-summary-bytes` UTF-8 bytes
  (including start/end markers and truncation footer). When rows are omitted to fit the budget, emit an
  explicit truncation line stating omitted actionable and lead counts and referencing `report.md` /
  `report.json`. The full artifact `report.md` / `report.json` retains all items (still sanitized).

### 5. Separate read-only nightly job and offline installs

- In `.github/workflows/nightly.yml`, add a separate `discovery:` job before `pack:`:
  - `permissions: contents: read`
  - `runs-on: ubuntu-latest`, `timeout-minutes: 15`
  - `actions/checkout@v4` with `fetch-depth: 0`
  - Step running `bash tests/discovery.sh nightly --min 2 --out-dir .cascade/nightly/discovery --summary "${GITHUB_STEP_SUMMARY:-.cascade/nightly/discovery/summary.md}"`
    without `continue-on-error` (so failures remain visibly red on the `discovery` job).
  - Step `actions/upload-artifact@v4` with `if: always()`, `name: nightly-law-discovery`,
    `path: .cascade/nightly/discovery`, `include-hidden-files: true`.
  - Independent of `plan`, `laws`, `join`, `regress`, and `pack`: neither `needs:` them nor is depended
    on by `join`, preserving the nightly law proof matrix, exit status, and read-only permissions.
- `install.sh --with-nightly` continues to strip `pack:` while shipping `plan`, `laws`, `join`, `regress`,
  and `discovery`, and never overwrites an existing product `nightly.yml`.
- `install.sh` without `--with-nightly` installs no `nightly.yml` while shipping `tests/discovery.sh`,
  `tests/lib/discovery.py`, `tests/lib/discovery_history.py`, `tests/lib/discovery_nightly.py`, and
  `tests/handover.sh` so the full local review path works offline.

### 6. Local review guidance and non-duplicating resolution

- `tests/handover.sh`: when `CURRENT_HOP` is `GENERATE`, `CURRENT_STAGE` is `05b`, and
  `tests/discovery.sh` exists, print one explicit guidance line right after `builders:` (and before
  `Last decisions`):
  `discovery: bash tests/discovery.sh history --min 2  (inspect recurring leads; link law, record t143 proposal, or note insufficient evidence)`
  Never execute `history` inside `handover.sh`, never modify `Last decisions`, and never touch
  `.claude/hooks/seam.py` (preserving D1 budget).
- `docs/cascade/product-e2e-gre-pipeline.md`: under `## Stage 05b`, instruct agents during `GENERATE 05b`
  to inspect `bash tests/discovery.sh history --min 2` offline, reconstruct the failure sequence for
  relevant leads, and either link an existing protection, record a T143 proposal (using the same subject
  and property so it does not duplicate), or explain insufficient evidence — without making nightly
  availability a hop dependency.

## Acceptance criteria

| AC | Requirement |
|---|---|
| AC1 | Fresh full-history checkout with 0 slices emits `status=empty` (`ZERO FINDINGS`) with all zero-denominator rates and `oldest_pending_age_days` as `unavailable`; shallow clone and unobserved-review repo emit `status=incomplete` (`INCOMPLETE HISTORY`) with `unknowns` naming `incomplete-history`; full-history repo with recurring properties, advisory leads, promoted (`link_law`), declined (`decline`), reopened, and subsequent recurrence emits `status=ok` with accurate `distinct_leads`, `reviewed_leads`, `promotions`, `declines`, `reopened`, `oldest_pending_age_days` (`--as-of`), and `subsequent_recurrence` (`promoted` vs `declined` and `by_property`), preserving zero denominators as `unavailable`. |
| AC2 | Malicious Markdown/HTML/script/image/link/external-URL/marker-spoof payloads in untrusted review fields and oversized output (80+ recurring groups) are strictly escaped/defanged (zero raw HTML tags, zero external URLs, zero clickable external links, only validated repo-relative references) and bounded to `<= --max-summary-bytes` with an explicit truncation notice pointing to `report.md`/`report.json`; repeated runs against the same `--out-dir` and `--summary` file (preserving unrelated content outside markers) are idempotent with zero duplicates. |
| AC3 | An injected `discovery_history` failure (unreadable envelope / broken history module) causes `tests/discovery.sh nightly` to exit `1`, emit `status=error` (visibly distinct from `empty` and `incomplete`), and write a sanitized error summary + `report.json` artifact, while the split nightly law proof (`nightly_plan.py` -> `dsharp_strength.sh --part` -> `--join`) still sees every declared law exactly once with unchanged `DSHARP k/n` and exit status; red twin proves a silent/swallowed failure (returning `empty`/exit 0 on error) is caught. |
| AC4 | `.github/workflows/nightly.yml` parses cleanly (`workflow_yaml.sh`), defines a separate read-only `discovery:` job (`contents: read`, `fetch-depth: 0`, `upload-artifact` with `if: always()`, independent of `plan`/`laws`/`join`) while keeping `plan`/`laws`/`join`/`regress`/`pack` intact; `install.sh --with-nightly` ships `discovery` and strips `pack:`; an offline install without `--with-nightly` ships no `nightly.yml` yet runs `history`, `nightly`, and `handover.sh` cleanly; `handover.sh` shows the `discovery:` line only on `GENERATE 05b` (preserving `EXECUTE`/`NONE` and `Last decisions`); `product-e2e-gre-pipeline.md` documents local lead review; `D1` context budget stays green (`<= +400`). |
| AC5 | A subsequent `05b` review resolving a recurring property (via T143 proposal with the same subject/property or human `link_law`/`decline`) or reviewing an advisory `lead:...` key in `reason` updates `reviewed_leads`/`promotions`/`declines`/`subsequent_recurrence` without duplicating any group or lead; invalid CLI flags/values exit non-zero without writing files; default invocation without `--out-dir`/`--summary` leaves index and working tree untouched. |
