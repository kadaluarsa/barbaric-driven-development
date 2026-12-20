# 05b Critique — `t135-law-twin-breadth`

critic: codex/gpt-6.3-astra

Independent spec critic on another model family (`codex exec --sandbox read-only`, codex-cli 0.178.0, 2026-12-20). The builder is claude/claude-opus-5-5. Rows below are the critic's words, verbatim.

## Brief

The problem is real. The current parser silently drops earlier twins, and the documented VIP overdraft incident demonstrates the coverage gap. No conflict with locked decisions or D1. Multiple twins improve known-case coverage, while `cases:` remains a self-reported claim.

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | The brief requires t56 to stay green, but its fixture already counts the repository’s D1 shard alongside its synthetic laws. The spec relaxes this acceptance criterion to two permitted failures without an approved change to the brief. | `docs/cascade/05b-briefs.md:190-192`, `tests/ac/t56_dsharp_parallel.sh:47-55`, `tests/dsharp_strength.sh:61-73`, `docs/cascade/05b-t135-law-twin-breadth.md:142-143` |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C2 | high | The retirement guard independently scores a law using only `law["break"]`. With the planned first-twin compatibility field, a failing first twin and passing second twin produce GREEN during retirement despite THEATER in the scorer. This weakens the existing retirement gate. | `tests/lib/retirement_guard.py:102-130,134-136`, `docs/cascade/05b-t135-law-twin-breadth.md:39,193-194` |
| C3 | high | Nightly manifests hash only `--declared`, which will contain the first twin. Changing twin 2 between scoring and joining leaves the hash unchanged. A stale GREEN can therefore be accepted for a law whose new second twin passes. AC9 never changes the law between runs. | `tests/dsharp_strength.sh:86,159,181-185,338`, `tests/ac/t135_law_twin_breadth.sh:120-126` |
| C4 | high | AC6 changes only twin 1, precisely the twin retained by the compatibility field. An implementation that keys exclusively on twin 1 passes this assertion while reusing stale GREEN after twin 2 changes. Neither later-twin file dependencies nor environment dependencies are independently tested. | `tests/ac/t135_law_twin_breadth.sh:89-95`, `tests/lib/verdict_cache.py:274-288,309-312` |
| C5 | high | AC1, AC1b and AC2 exercise exactly two twins. A scorer that runs only the first two passes every scoring fixture. AC11 introduces three twins but tests file discovery only. The central requirement that **every** twin must fail remains unproven. | `tests/ac/t135_law_twin_breadth.sh:55-66,136-141`, `docs/cascade/05b-t135-law-twin-breadth.md:9-11` |
| C6 | medium | Decision 12 incorrectly claims a different scorer key guarantees a goal-cache miss. The goal cache embeds its independently calculated law key and compares the resulting key against its own stored PASS. It never compares that key with the scorer’s stored verdict. Later-twin changes can remain invisible to this mechanism. | `tests/lib/goal_cache.py:95-119,206-231`, `USAGE.md:716-718`, `docs/cascade/05b-t135-law-twin-breadth.md:50` |
| C7 | medium | The pre-commit hook uses `--declared` to authorize new invariant files explicitly named by a law. A new law’s second twin in a separate `tests/inv/` file will be rejected because only twin 1 reaches that hook. The excluded readers are not all reporting-only. | `.githooks/pre-commit:115-131`, `AGENTS.md:55-58`, `docs/cascade/05b-t135-law-twin-breadth.md:193-194` |
| C8 | medium | The oracle never observes execution order or short-circuiting. AC5 passes if both twins run after a failed check, and AC1b passes if the scorer continues after finding a passing twin. The fixture scripts merely return configured exit codes. The after diagram likewise omits the early-stop branch. | `tests/ac/t135_law_twin_breadth.sh:39-40,59-61,84-87`, `docs/cascade/05b-t135-law-twin-breadth.md:41,66-68` |
| C9 | medium | A harness-proven single-twin law bypasses `res_for` and writes a plain GREEN directly. R2 specifies changing `res_for` and harness eligibility but misses this output path. A valid case count can disappear, and AC10 supplies no `cases:` to expose it. | `tests/dsharp_strength.sh:245-251`, `tests/ac/t135_law_twin_breadth.sh:128-134`, `docs/cascade/05b-t135-law-twin-breadth.md:95-98` |
| C10 | medium | AC8 can pass without a lint note if `--notes` mistakenly excludes shards. Its synthetic fixture tests envelope laws only, while the real-repository assertion iterates over the same potentially empty parser output. D1 is the repository’s only active law and lives in a shard. | `tests/ac/t135_law_twin_breadth.sh:107-116`, `docs/cascade/laws/context.md:6-8`, `docs/cascade/05b-t135-law-twin-breadth.md:30-33` |

The oracle’s SHA-256 matches its manifest. I independently confirmed the parser’s last-twin behavior. Runtime verification of the oracle and t56 was blocked by the sandbox approval failure, so their reported baseline results remain independently unverified.
## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | human — the brief says t56 stays green; t56 is red on main before this slice (its fixture counts this repo's shard law D1). Spec v2 keeps it at its two pre-slice failures and asks: fix t56 in a later slice, or sign a change to `tests/ac/t56_dsharp_parallel.sh` now? (spec, Ask 1) |
| C2 | fixed — Decision 13, R5b: `retirement_guard.verdict` runs twins 2 to n after the twin-1 run (whose text t68's red twin pins). AC13: twin 2 of 3 passes → THEATER; all fail → GREEN. Fails on main (GREEN). |
| C3 | fixed — Decision 7b: `LAWS_SHA` hashes `--declared`, `--twins` and `--cases` together. AC9b: twin 2 of 3 changed between `--part` and `--join` → `scored other laws than these`, exit 1. |
| C4 | fixed — AC6 now uses three twins and changes twin 2 (neither the first, which `--declared` keeps, nor the last, which today's parser keeps): THEATER `red twin 2 of 3`, not `(cached)`. Files named only by a twin: a file no law names is in the global part of every key (`verdict_cache.py` `glob_paths`), so it cannot reuse a stale GREEN; env names come from the whole joined break string (`env_part`), which AC6 proves carries twin 2. |
| C5 | fixed — AC1, AC1b and AC2 use three twins: `red twin 3 of 3`, `red twin 1 of 3`, `(twins 3/3)`. |
| C6 | fixed — Decision 12 reversed: `goal_cache.law_keys` passes the RS-joined twins (R5b). AC14: twin 2 of 3 changed → a different 64-hex key. Same key on main. |
| C7 | fixed — Decision 14, R5b: the pre-commit hook reads `--twins` with `--declared` and matches every line of the id. AC15 runs the real hook: a new file named only by twin 2 of 3 commits; a file no command names is refused. On main the first is refused. The hook change is raised to the human (spec, Ask 2). |
| C8 | fixed — each twin script logs its name; AC1 and AC2 assert the order `b1 b2 b3`, AC1b asserts only `b1` ran (early stop), AC5 asserts no twin ran. The after diagram shows the early stop. |
| C9 | fixed — Decision 15: a harness GREEN prints through `res_for`. AC10's one-twin law has `cases: 5` and expects `GREEN     D2  one twin  (cases 5)`. |
| C10 | fixed — AC8 puts D4 (noted) and D5 (cases) in a shard and calls `--notes --shards`; the repo assertion uses `--shards` and needs at least one noted id (this repo's D1 is a shard law). |
