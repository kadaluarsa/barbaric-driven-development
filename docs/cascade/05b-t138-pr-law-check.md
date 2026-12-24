# 05b t138-pr-law-check — the laws a PR can break run on that PR

Brief: `docs/cascade/05b-briefs.md:224` (external review, claim 5). Stage 05b, one slice. Spec v2 (answers critique C1–C8).

## Problem

On a product install, no CI job runs the product's laws on a pull request.

- `.github/workflows/control-line.yml` runs the farm (`tests/barbar.sh`). The farm runs `tests/dsharp_strength.sh`
  only in `merge_gate` (`tests/barbar.sh:68`), and CI does not run the merge gate.
- `.github/workflows/nightly.yml` runs all laws one time each day (`nightly.yml:65`).
- Thus a PR that makes a law RED can merge in the GitHub UI before the nightly run finds it. Only a branch
  protection rule that a human sets by hand stops this, and no shipped job gives that rule a law check to require.

## Before vs after

Before:

```mermaid
flowchart LR
  PR[pull request] --> EV[control-line / eval: farm, no product law]
  PR --> RG[control-line / regress]
  EV --> M[merge in the GitHub UI]
  RG --> M
  N[nightly, once a day] --> ALL[every law]
  M -. a RED law is found later .-> ALL
```

After:

```mermaid
flowchart LR
  PR[pull request] --> EV[control-line / eval]
  PR --> RG[control-line / regress]
  PR --> LW[control-line / laws: tests/pr_laws.sh --base PR base]
  PU[push to main] --> LW2[laws: --base github.event.before]
  LW2 --> B
  LW --> B{base a commit and an ancestor of HEAD?}
  B -- no --> FULL[dsharp_strength.sh: every law]
  B -- yes --> SEL{law file changed, or selector full or failed?}
  SEL -- yes --> FULL
  SEL -- no --> NAR[only the laws the selector names; none when it names none]
  NAR -- part run gave no verdict --> RED[exit 1]
  FULL --> M[merge in the GitHub UI: laws is a required status check]
  NAR --> M
  G["/barbar merge (the merge gate)"] --> GALL[every law, unchanged]
  N[nightly, once a day] --> ALL[every law, unchanged]
```

## Benefits and trade-offs

| Benefit | Trade-off |
|---|---|
| A PR that makes a law RED fails a CI check before a human can merge it in the GitHub UI. | One more CI job per PR. A PR that changes a law file, or a file no law maps, runs every law. |
| A PR that reaches no law runs no law command, so docs-only PRs stay fast. | The narrow set is only as good as the t66 selector; this slice does not change its rules. |
| The narrow run reuses the nightly part scorer (t69) on the same toolchain (Java 21, setup-gradle), so a law is scored by the same code in both. | The narrow run does not do the metadata check; the full set does (Decision 5). |
| USAGE names one status check for branch protection. | The pack cannot set branch protection; the human must. |

## Conflict with a locked decision (C1) — the human decides

t66 locked **S-AL3**: "the merge gate and the nightly job run every check and every Red twin. Selection never
reaches a merge decision" (`docs/cascade/05b-t66-affected-laws.md:14-15`), and **Ask 5**: "`--base` is
report/fixture only" (`:369-371`). The brief makes a selected run, with a `--base`, a required status check for a
merge in the GitHub UI. This spec does not resolve the conflict. It gives two options; the human names one.

- **A (recommended): keep the brief, and amend S-AL3 in writing.** The `laws` check can only refuse a merge. It
  never allows a merge that the merge gate refuses: `/barbar merge` still runs every law (`tests/barbar.sh:68`),
  and the nightly run still runs every law. Today a PR in the GitHub UI meets no law check at all, so a narrow
  refusal-only check is strictly more than today. USAGE §B38 says that a green `laws` check is not the merge bar.
  The amendment line, for the human to sign in t66's spec: "S-AL3 amended by t138: a selected run may refuse a
  merge (the PR `laws` check); it never allows one."
- **B: no selection on a PR.** The `laws` job runs every law on every PR (`tests/dsharp_strength.sh`, cache off).
  No locked decision changes. This drops the brief's "a diff that touches no law runs none" and makes every PR
  pay for the full set.

The oracle below is written for A. For B, the human sends this hop back, and the oracle is re-pinned without
the narrow cases (AC1, AC2, AC4, AC5, AC11, AC13).

**Human decision, 2026-12-22: Option A.** The amendment line is signed in
`docs/cascade/05b-t66-affected-laws.md` under S-AL3.

## Decisions

1. **One new script, `tests/pr_laws.sh`.** Usage: `tests/pr_laws.sh [--root DIR] --base REV`. A missing `--base`,
   a `--base` with no value, or an unknown argument prints the usage line to stderr and exits 64. The script reads
   the repository. It does not edit a tracked file, it does not write `.cascade/verdicts/`, and it does not write
   `.cascade/decisions.log` (it sets `DSHARP_CACHE=off`; Decision 6 covers the log).
2. **The full set.** The script runs every law (`bash tests/dsharp_strength.sh --root ROOT`, cache off) when one of
   these is true. It prints `PR LAWS full — <reason>` first, then the output of `dsharp_strength.sh`, and it exits
   with the exit code of `dsharp_strength.sh`.
   - `REV` is not a commit, or `REV` is not an ancestor of `HEAD`. Reason: `base <REV> is not a commit` or
     `base <rev12> is not an ancestor of HEAD`.
   - The diff from `REV` to the working tree changes `docs/cascade/envelope.md` or a file under
     `docs/cascade/laws/`. Reason: `law file changed: <path>` (the first such path in `git diff --name-only` order).
     `tests/lib/affected.py` treats these files as docs and skips them; this rule is the reason the PR check needs
     its own step before the selector.
   - The diff also counts untracked files: an untracked `docs/cascade/envelope.md` or an untracked file under
     `docs/cascade/laws/` (`git ls-files --others --exclude-standard`) is a law file change (C6).
   - The selector, `python3 -B tests/lib/affected.py ROOT ROOT/docs/cascade/envelope.md --base REV --tsv` (the
     t66 rules), exits with a code that is not 0, gives `M full`, or gives no
     `M` line. Reason: `the selector failed to run (exit <code>)`, the reason from the `M` line, or
     `the selector gave no verdict`. This is the same lock as `tests/affected.sh:52`: a crash is the full set.
   - Departure from the brief (C2): the brief names `tests/affected.sh --shards`. That flag prints law *files*,
     not law ids (`tests/lib/affected.py:474-487`), so it cannot name the laws to run. The spec uses the same
     selector's `--tsv` output, which names each law. The rules that decide "affected" are the same t66 rules.
   - The script unsets `CASCADE_ENVELOPE` before it reads a law, so the plan and the scorer read the same files
     (C3).
3. **No law.** When the selector gives `M narrow` and no `L <id> affected` line, the script prints
   `PR LAWS none — no law guards a file this diff changes (base <rev12>)` and exits 0. It runs no check and no
   break command.
4. **Some laws.** When the selector gives `M narrow` and one or more `L <id> affected` lines, the script writes a
   plan in a temporary directory: one row `<declared index>\t<id>\t<part>` per law that
   `python3 -B tests/lib/laws.py <envelope> --declared --shards docs/cascade/laws` gives, in that order, with part
   `1` for an affected law and part `0` for every other law. It then runs
   `bash tests/dsharp_strength.sh --root ROOT --part <plan> 1 --out <tmp>` (t69, cache off). This reuses the
   scorer that the nightly parts use, so a selected law gets the same verdict as in a full run. The script prints
   `PR LAWS <m> of <n> — <ids, space separated> (base <rev12>)`, then each law line of that run, then
   `PR LAWS <k>/<m>`. It does not print the `DSHARP PART` line. It exits 0 only when `k` equals `m`. `n` is the
   number of declared laws (the plan rows), UNPROVEN laws included (C7).
   **Fail closed (C3).** When the part run prints no `DSHARP PART` line, or prints a line that starts with
   `FATAL`, the script prints that run's output, then `PR LAWS FATAL — the law run gave no verdict`, and exits 1.
5. **Verdicts.** A RED, THEATER or UNPROVEN law that the script runs makes the exit code 1. A GREEN law does not.
   A law that the script does not run has no verdict in its output. The metadata check (`reason:`, `path:`,
   `tier:`, `cases:`) runs only in the full set, as in `dsharp_strength.sh` today. Metadata lives in a law file,
   and a change to a law file always gives the full set (Decision 2). A PR that deletes the file a `path:` names
   makes that law affected, and its check runs. An UNPROVEN law (no check or no break) is never in the narrow set,
   because the selector reads only in-force laws (`tests/lib/affected.py:192-203`). A law becomes UNPROVEN only
   by a change to a law file, which gives the full set, and the full set fails on it (C7).
6. **The decisions log.** `dsharp_strength.sh` writes one line to `.cascade/decisions.log` for each RED, THEATER or
   UNPROVEN law. The script does not prevent this. On a CI runner the file is thrown away. Locally, the line is a
   true record of a law check that ran.
7. **The job.** `.github/workflows/control-line.yml` gets a third top-level job `laws` with `name: laws`,
   `runs-on: ubuntu-latest`, `timeout-minutes: 60`, `actions/checkout@v4` with `fetch-depth: 0`, the nightly
   `laws` job's toolchain (`actions/setup-java@v4` with `distribution: temurin` and `java-version: '21'`, then
   `gradle/actions/setup-gradle@v4`, `nightly.yml:50-54`) so a Gradle law and the selector's module map run as
   they do at night (C4), env
   `DSHARP_CACHE: 'off'`, and one step whose `run:` is
   `bash tests/pr_laws.sh --base "${{ github.event.pull_request.base.sha || github.event.before }}"`.
   On a push to `main` the base is the previous tip; a new branch gives `0000…`, which is not a commit, so the full
   set runs (Decision 2). The full set on one runner can be slow for a large Gradle product; t69 splits the
   nightly for that reason. A PR that changes a law file is rare, and the 60-minute limit fails the check, it does
   not pass it. Splitting the PR full set is out of scope (C4). The job has no `continue-on-error` (t121) and no `if:`. The `eval`, `regress` and
   `regress-join` jobs do not change.
8. **The nightly run does not change.** `.github/workflows/nightly.yml` stays the full sweep, byte for byte.
9. **Shipping.** `install.sh` already copies every `tests/*.sh` and `control-line.yml` (`install.sh:81`,
   `install.sh:98`) and records each one in `.cascade/manifest`. Thus the manifest of a new install names
   `tests/pr_laws.sh`, and `tests/drift.sh` reports `DRIFTED` when a product edits the shipped `laws` job. No
   change to `install.sh` is necessary; the oracle proves the result.
10. **USAGE.md §B38 "Laws on every PR (t138)".** It names the check `laws` (from `control-line`) as the status
    check to require in branch protection, it says that a green `laws` check is not the merge bar and that
    `/barbar merge` still runs every law (C1), it says that the pack does not change GitHub settings, it gives the
    three selection outcomes (full, none, some), and it says that the nightly run stays the full sweep. B3 (or the
    section that covers CI) gets one line that points to B38.
11. **Release 3.5.31.** `VERSION`, the three plugin manifests, the README release line and its slice list, and a
    CHANGELOG entry.

## Out of scope

- I11 and I12. Part of I12 cannot be decided by a script.
- GitHub settings (branch protection itself). USAGE names the check; the human sets the rule.
- `tests/affected.sh` and `tests/dsharp_strength.sh` do not change. The selector rules stay those of t66.

## Acceptance (frozen oracle `tests/ac/t138_pr_law_check.sh`)

A fixture product: a git repo with `tests/` and `tests/lib/` copied from the pack, an envelope with two laws, a
shard directory, and an ignored `.cascade/`.

- D1 — `path: src/a.txt`, check `grep -q ok src/a.txt`, break `grep -q nope src/a.txt`. Its check also touches a
  marker `.cascade/ran-D1`.
- D2 — `path: src/b.txt`, same shape, marker `.cascade/ran-D2`.

| AC | Scenario | Expect |
|---|---|---|
| AC1 | PR changes `src/a.txt` to `bad` | exit 1; `RED       D1`; header `PR LAWS 1 of 2 — D1`; D2 not run (no marker); `PR LAWS 0/1` |
| AC2 | PR changes only `README.md` | exit 0; `PR LAWS none — …`; no marker |
| AC3 | PR edits the envelope (a comment line) | exit 0; `PR LAWS full — law file changed: docs/cascade/envelope.md`; both markers; `DSHARP 2/2` |
| AC3b | PR adds a shard `docs/cascade/laws/x.md` with D3 that has no break | exit 1; `full — law file changed: docs/cascade/laws/x.md`; `UNPROVEN  D3` |
| AC4 | PR changes `src/b.txt` to `ok nope` (the break passes) | exit 1; `THEATER   D2`; D1 not run |
| AC5 | PR changes `src/a.txt` to `ok 2` | exit 0; `PR LAWS 1/1`; D2 not run |
| AC5b | PR adds an unmapped file `src/c.txt` | the selector is full: `PR LAWS full — no law maps src/c.txt`; exit 0 |
| AC6 | `--base 0000…`; `--base` of a commit that is not an ancestor; no `--base`; `--nosuch` | full with reason; full with reason; 64; 64 |
| AC7 | read only | `git status --porcelain` and `HEAD` do not change after every run above; `.cascade/verdicts` does not exist |
| AC8 | the workflow | `control-line.yml` parses (`tests/lib/workflow_yaml.sh`); job `laws` as in Decision 7, with the Java 21 and setup-gradle steps; `eval` still runs the farm; no `continue-on-error`; `nightly.yml` still runs `dsharp_strength.sh --part` and `--join` |
| AC9 | shipping | `install.sh` into a temp product: its manifest names `tests/pr_laws.sh` and `.github/workflows/control-line.yml`; `tests/drift.sh` there passes; with the `laws` job removed from the product's copy, `tests/drift.sh` prints `DRIFTED  .github/workflows/control-line.yml` and exits 1 |
| AC11 | fail closed: the fixture's `dsharp_strength.sh` prints only `FATAL` and exits 1 on `--part`; and `CASCADE_ENVELOPE=/nonexistent` on a narrow run | exit 1, the FATAL line and `PR LAWS FATAL — the law run gave no verdict`; with the variable set, still `PR LAWS 1/1` |
| AC12 | the selector fails: a stub `affected.py` exits 3; a stub prints nothing and exits 0 | `PR LAWS full — the selector failed to run (exit 3)`; `PR LAWS full — the selector gave no verdict` |
| AC13 | PR deletes `src/a.txt` (`git rm`) | D1 runs, RED, exit 1; D2 not run |
| AC14 | an untracked new shard file, not committed | `PR LAWS full — law file changed: docs/cascade/laws/y.md` |
| AC10 | docs and release | USAGE.md §B38 names `laws`, `branch protection`, `nightly`, `not the merge bar`, `/barbar merge`; VERSION ≥ 3.5.31 in all four places; CHANGELOG has 3.5.31 |

The oracle fails on the tree before this slice: `tests/pr_laws.sh` does not exist, and `control-line.yml` has no
`laws` job.

## Goal (EXECUTE)

`tests/ac/t138_pr_law_check.sh`, `tests/mutants.sh`, `tests/ac/t66_affected_laws.sh`, `tests/ac/t121_ci_speed.sh`,
`tests/ac/t125_workflow_yaml.sh`, `tests/inv/D1_context_budget.sh --grow 400`, and the standing lint, enforcement
and regress lines.

## Plan

1. Write `tests/pr_laws.sh` (Decisions 1–6).
2. Add the `laws` job to `control-line.yml` (Decision 7).
3. USAGE §B38 and the pointer line; release 3.5.31.
4. Run the oracle, then `bash tests/loop.sh`.
