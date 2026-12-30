# Plan — 05b t147-law-discovery-nightly

## Goal

Deliver T147 (`docs/cascade/law-discovery-spec.md#t147`, `docs/cascade/05b-briefs.md:170`): run T146
(`bash tests/discovery.sh history --min 2`) in a separate read-only job in the optional nightly workflow
with full git history, publish a bounded, sanitized Markdown summary + full report artifact (isolated
from the `nightly-*` law-proof download glob) with distinct statuses (`ok`, `empty`, `incomplete`, `error`)
and structured review/promotion/decline/reopened/age/recurrence metrics (preserving zero denominators as
`unavailable`), and expose the bounded offline local review command (`bash tests/discovery.sh nightly --min 2 [--path <prefix>]`)
in handover and 05b authoring guidance without weakening the nightly law proof, `install.sh`, or D1's
prompt budget.

## In scope this execute

- `tests/lib/discovery_nightly.py` — new offline, read-only nightly summary, artifact, metrics, path filter,
  and Markdown sanitization module (`nightly(args)`).
- `tests/lib/discovery.py` — add `nightly` subcommand dispatch to `discovery_nightly.nightly(args)` and
  update the CLI usage line; leave `review`, `review-exec`, `impact`, `pending`, `verify`, and `history`
  unchanged.
- `.github/workflows/nightly.yml` — add a separate read-only `discovery:` job (placed before `pack:` so
  `install.sh --with-nightly` ships it while continuing to strip `pack:`), with `permissions: contents: read`,
  `fetch-depth: 0`, `bash tests/discovery.sh nightly --min 2 --out-dir .cascade/nightly/discovery --summary "${GITHUB_STEP_SUMMARY:-.cascade/nightly/discovery/summary.md}"`,
  and `actions/upload-artifact@v4` (`if: always()`, `name: law-discovery-report` — NOT matching `join`'s
  `nightly-*` glob — `include-hidden-files: true`), leaving `plan`, `laws`, `join`, `regress`, and `pack`
  untouched.
- `tests/handover.sh` — print one read-only `discovery:` guidance line (`bash tests/discovery.sh nightly --min 2 [--path <path>]`)
  right after `builders:` (and before `Last decisions`) when `CURRENT_HOP` is `GENERATE`, `CURRENT_STAGE` is
  `05b`, and `tests/discovery.sh` exists, without executing `history`/`nightly` during handover or altering
  `Last decisions`.
- `docs/cascade/product-e2e-gre-pipeline.md` — add local lead-review guidance under `## Stage 05b` instructing
  agents during `GENERATE 05b` to inspect `bash tests/discovery.sh nightly --min 2 [--path <path>]` (bounded
  offline summary; never bulky raw history and never gated on nightly availability) and either link an
  existing protection, record a T143 proposal (same subject/property, no duplicate), or explain insufficient
  evidence citing the lead key with rationale.
- `tests/ac/t69_gradle_tuning.sh` — add `./tests/lib/discovery_nightly.py` to `expected_install`.
- `USAGE.md` — document `bash tests/discovery.sh nightly`, `--path` scoping, the optional nightly `discovery`
  job (`law-discovery-report` artifact), status semantics, metrics/denominators/recurrence, Markdown escaping,
  and the offline local review workflow.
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
   - Strict CLI parsing: `nightly [--min N] [--out-dir DIR] [--summary FILE] [--as-of YYYY-MM-DD] [--max-summary-bytes N] [--path PREFIX ...] [--json]`,
     rejecting unknown flags or invalid integer/date values with non-zero exit before writing any file.
   - Invoke T146 (`discovery_history.history(["history", "--min", str(min_n), "--json"])`) inside a structured
     try/except boundary:
     - On any failure (unreadable registry, git error, corrupt output, or injected failure), build a deterministic
       `status="error"` report with sanitized error summary, write `--summary` and `--out-dir` artifacts if
       requested, print the failure report, and return exit code 1.
     - Otherwise parse the T146 JSON payload, apply optional `--path` filtering to items matching any prefix in
       `locations`/`affected_features`/`target`, and classify `status` distinctly:
       - `incomplete` when `history_status.complete` is `false` (shallow checkout or unobserved slice history)
       - `empty` when `complete` is `true` and both `actionable` and `leads` are empty
       - `ok` when `complete` is `true` and (`actionable` or `leads` is non-empty).
   - Compute deterministic metrics from `HEAD` git truth (default `as_of` is `HEAD`'s commit date `%cs`):
     - `distinct_leads`: `{total, properties, advisory_leads}`.
     - `reviewed_leads`: `{numerator, denominator, rate}` (`"unavailable"` on zero denominator). A recurring
       property counts as reviewed if it has any historical or active decision in `docs/cascade/discovery-decisions.md`
       or `status in {"covered", "dismissed", "reopened"}`. An advisory lead counts as reviewed ONLY when a
       **completed** slice's committed review cites its `lead:...` key inside `reason` with substantive rationale
       (at least 20 non-whitespace characters beyond the lead keys themselves — never bare key lists or drafts).
     - `promotions`: `{numerator, denominator, rate, total_decisions}` counting recurring properties that have
       a `link_law` decision (preserving promoted properties even when a later slice recurs!) out of
       `reviewed_properties` (`"unavailable"` when `denominator == 0`).
     - `declines`: `{numerator, denominator, rate, total_decisions}` counting recurring properties that have a
       `decline` decision out of `reviewed_properties` (`"unavailable"` when `denominator == 0`).
     - `reopened`: `{numerator, denominator, rate}` counting recurring properties in `actionable` that have
       any prior `link_law`, `decline`, or `redesign` decision (catching both failed promotions and reopened
       declines!) out of `reviewed_properties` (`"unavailable"` when `denominator == 0`).
     - `oldest_pending_age_days`: `(as_of - oldest_pending_date).days` clamped `>= 0`, or `"unavailable"` when
       no actionable item has a date.
     - `subsequent_recurrence`: `{promoted: {recurred, denominator, rate}, declined: {recurred, denominator, rate}, by_property: [...]}`
       comparing pre-decision vs post-decision slice counts per decided property using `accept_date` vs
       `decision_date`, breaking same-day ties deterministically via decision-slice membership and git commit
       ancestry (`git merge-base --is-ancestor`), preserving `"unavailable"` on zero denominators.
     - `unknowns`: sorted list containing `"incomplete-history"` whenever `history_status.complete` is `false`.
   - Sanitize all untrusted text before rendering Markdown (`summary.md`, `--summary`, and `report.md`):
     - Strip ASCII control (`\x00-\x1f`, `\x7f`) and Unicode bidi override (`\u202a-\u202e`, `\u2066-\u2069`)
       characters; collapse whitespace/newlines to single spaces.
     - Strip/defang external URI schemes (`https?://`, `ftp://`, `javascript:`, `data:`, `vbscript:`, `file://`)
       to `[external-link-removed]`.
     - Validate every evidence reference (`locations`, `revisions`, `affected_features`): publish only safe
       repository-relative references (`path` or `path:line` with no `..`, no leading `/`, no `://`, and no
       HTML/Markdown-link/whitespace chars); replace invalid references with `[omitted-unsafe-ref]`.
     - Escape HTML (`&`, `<`, `>`) and Markdown metacharacters (`\`, `` ` ``, `[`, `]`, `(`, `)`, `|`, `*`,
       `_`, `~`, `#`).
   - Bound `summary.md` and the `--summary` block strictly to `<= --max-summary-bytes` (default `16384`, min
     `512`) with an explicit truncation footer naming omitted counts and pointing to `report.md` / `report.json`.
   - Write `--out-dir` (`report.json`, `report.md`, `summary.md`) atomically/in-place and `--summary`
     idempotently using `<!-- bdd-law-discovery:start -->` ... `<!-- bdd-law-discovery:end -->` replacement.
2. Wire `nightly` into `tests/lib/discovery.py` `main()` without changing any other subcommand.
3. Add the separate read-only `discovery:` job to `.github/workflows/nightly.yml` before `pack:`, uploading
   `law-discovery-report` (isolated from `join`'s `nightly-*` glob), preserving `plan`, `laws`, `join`,
   `regress`, `pack`, workflow YAML validity, and `install.sh --with-nightly` behavior.
4. Add the one-line `discovery:` handover pointer (`bash tests/discovery.sh nightly --min 2 [--path <path>]`)
   to `tests/handover.sh` (only on `GENERATE 05b`, before `Last decisions`) and add the concise GENERATE 05b
   local review instructions in `docs/cascade/product-e2e-gre-pipeline.md`.
5. Update `expected_install` in `tests/ac/t69_gradle_tuning.sh` and document T147 in `USAGE.md`.
6. Verify `t147_law_discovery_nightly.sh`, `t146`, `t65`, `t66`, `t69`, `t78`, `t90`, `t103`, `t107`, `t138`,
   `tests/lint.sh`, `tests/inv/D1_context_budget.sh --grow 400`, `tests/discovery.sh review-exec --head`, and
   `tests/mutants.sh`.
