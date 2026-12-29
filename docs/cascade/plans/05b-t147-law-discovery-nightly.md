# Plan — 05b t147-law-discovery-nightly

## Goal

Deliver T147 (`docs/cascade/law-discovery-spec.md#t147`, `docs/cascade/05b-briefs.md:170`): run T146
(`bash tests/discovery.sh history --min 2`) in a separate read-only job in the optional nightly workflow
with full git history, publish a bounded, sanitized Markdown summary + full report artifact with
distinct statuses (`ok`, `empty`, `incomplete`, `error`) and structured review/promotion/decline/age/recurrence
metrics (preserving zero denominators as `unavailable`), and expose the same offline local review command
in handover and 05b authoring guidance without weakening the nightly law proof, `install.sh`, or D1's
prompt budget.

## In scope this execute

- `tests/lib/discovery_nightly.py` — new offline, read-only nightly summary, artifact, metrics, and
  Markdown sanitization module (`nightly(args)`).
- `tests/lib/discovery.py` — add `nightly` subcommand dispatch to `discovery_nightly.nightly(args)` and
  update the CLI usage line; leave `review`, `review-exec`, `impact`, `pending`, `verify`, and `history`
  unchanged.
- `.github/workflows/nightly.yml` — add a separate read-only `discovery:` job (placed before `pack:` so
  `install.sh --with-nightly` ships it while continuing to strip `pack:`), with `permissions: contents: read`,
  `fetch-depth: 0`, `bash tests/discovery.sh nightly --min 2 --out-dir .cascade/nightly/discovery --summary "$GITHUB_STEP_SUMMARY"`,
  and `actions/upload-artifact@v4` (`if: always()`, `include-hidden-files: true`), leaving `plan`, `laws`,
  `join`, `regress`, and `pack` untouched.
- `tests/handover.sh` — print one read-only `discovery:` guidance line (`bash tests/discovery.sh history --min 2`)
  right after `builders:` (and before `Last decisions`) when `CURRENT_HOP` is `GENERATE`, `CURRENT_STAGE` is
  `05b`, and `tests/discovery.sh` exists, without executing `history` during handover or altering `Last decisions`.
- `docs/cascade/product-e2e-gre-pipeline.md` — add local lead-review guidance under `## Stage 05b` instructing
  agents during `GENERATE 05b` to inspect `bash tests/discovery.sh history --min 2` offline and either link
  an existing protection, record a T143 proposal (same subject/property, no duplicate), or explain
  insufficient evidence without depending on nightly availability.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/lib/discovery_nightly.py` to `expected_install`.
- `USAGE.md` — document `bash tests/discovery.sh nightly`, the optional nightly `discovery` job, status
  semantics, metrics/denominators/recurrence, Markdown escaping, and the offline local review workflow.
- `docs/cascade/05b-t147-law-discovery-nightly-execution-review.md` — T145 execution law discovery review
  committed on EXECUTE.

## Out of scope / must not touch

- `.claude/hooks/seam.py`, `.claude/hooks/preserve.py`, `docs/cascade/skill-binding.md`, `tests/lib/recall.py`
  (keeps `D1` prompt budget untouched and keeps bulky history out of session prompts).
- `tests/loop.sh`, `tests/barbar.sh`, `tests/enforcement.sh`, `tests/dsharp_strength.sh`, `tests/lib/nightly_plan.py`,
  `tests/lib/affected.py`, `tests/lib/discovery_history.py`, `.githooks/*`, `tests/inv/*`, `install.sh`.
- No external messaging, network calls, paid inference, write tokens, or automatic repository edits.

## Implementation steps

1. Implement `tests/lib/discovery_nightly.py`:
   - Strict CLI parsing: `nightly [--min N] [--out-dir DIR] [--summary FILE] [--as-of YYYY-MM-DD] [--max-summary-bytes N] [--json]`, rejecting unknown flags or invalid integer/date values with non-zero exit.
   - Invoke T146 (`discovery_history.history(["history", "--min", str(min_n), "--json"])`) inside a structured
     try/except boundary:
     - On any failure (unreadable registry, git error, corrupt output, or injected failure), build a deterministic
       `status="error"` report with sanitized error summary, write `--summary` and `--out-dir` artifacts if
       requested, print the failure report, and return exit code 1.
     - Otherwise parse the T146 JSON payload and classify `status` distinctly:
       - `incomplete` when `history_status.complete` is `false` (shallow checkout or unobserved slice history)
       - `empty` when `complete` is `true` and both `actionable` and `leads` are empty
       - `ok` when `complete` is `true` and (`actionable` or `leads` is non-empty).
   - Compute deterministic metrics from `HEAD` git truth (never wall-clock unless `--as-of` is explicitly passed;
     default `as_of` is `HEAD`'s commit date `%cs`):
     - `distinct_leads` (`total`, `properties`, `advisory_leads`)
     - `reviewed_leads` (properties with `decision_ids` or `covered`/`dismissed`/`reopened` status, plus advisory
       leads explicitly cited by key in committed reviews) with `numerator`, `denominator`, `rate` (`"unavailable"`
       when `denominator == 0`)
     - `promotions` (`covered` recurring properties / reviewed properties, plus raw `link_law` decision count)
     - `declines` (`dismissed` recurring properties / reviewed properties, plus raw `decline` decision count)
     - `reopened` (`reopened` recurring properties / reviewed properties)
     - `oldest_pending_age_days` (`(as_of - oldest_pending_date).days` clamped `>= 0`, or `"unavailable"` when no
       pending item or missing date)
     - `subsequent_recurrence`: per-property comparison (`slices_before`, `slices_after`, `recurred`,
       `decision_action`, `decision_date`, `unknown_dates`) plus `promoted_recurrence` and `declined_recurrence`
       aggregates (`numerator`, `denominator`, `rate` with `"unavailable"` on zero denominator) and `unknowns`
       (e.g. `incomplete-history`, missing dates).
   - Sanitize all untrusted text before rendering Markdown (`summary.md` and `report.md`):
     - Strip control/bidi characters, collapse whitespace/newlines to single spaces (blocking injected headings,
       tables, code fences, and marker spoofing).
     - Defang/remove external URI schemes (`https?://`, `ftp://`, `javascript:`, `data:`, `vbscript:`) and
       publish only validated repository-relative evidence references (`path:line` or safe repo path/slug,
       rejecting `..`, leading `/`, or URI schemes).
     - Escape HTML (`&`, `<`, `>`) and Markdown metacharacters (`\`, `` ` ``, `[`, `]`, `(`, `)`, `|`, `*`,
       `_`, `~`, `#`).
   - Enforce `--max-summary-bytes` (default `16384`, min `512`) on the bounded Markdown summary with an explicit
     truncation notice naming how many items were omitted and pointing to `report.md` / `report.json`.
   - Write `--out-dir` (`report.json`, `report.md`, `summary.md`) atomically/deterministically (overwrite in place,
     zero duplicates on repeated runs) and write `--summary` idempotently using `<!-- bdd-law-discovery:start -->`
     ... `<!-- bdd-law-discovery:end -->` block replacement (zero duplicates on repeated runs).
2. Wire `nightly` into `tests/lib/discovery.py` `main()` without changing any other subcommand.
3. Add the separate read-only `discovery:` job to `.github/workflows/nightly.yml` before `pack:`, preserving
   `plan`, `laws`, `join`, `regress`, `pack`, workflow YAML validity, and `install.sh --with-nightly` behavior.
4. Add the one-line `discovery:` handover pointer to `tests/handover.sh` (only on `GENERATE 05b`, before
   `Last decisions`) and add the concise GENERATE 05b local review instructions in
   `docs/cascade/product-e2e-gre-pipeline.md`.
5. Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` and document T147 in `USAGE.md`.
6. Verify `t147_law_discovery_nightly.sh`, `t146`, `t65`, `t66`, `t69`, `t78`, `t90`, `t103`, `t107`, `t138`,
   `tests/lint.sh`, `tests/inv/D1_context_budget.sh --grow 400`, `tests/discovery.sh review-exec --head`, and
   `tests/mutants.sh`.
