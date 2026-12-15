# 05b Critique — `t125-workflow-yaml`

Independent spec critic (fresh read-only subagent, 2026-12-15). Rows below are the critic's words, verbatim.

## Brief

| C# | severity | finding | evidence |
|---|---|---|---|
| C1 | medium | The bug is real, and the brief breaks no law or locked decision (only D1 is in force, and no locked decisions exist). But PR #46 has a second red check that no brief covers. On the same push, `pack-self-check` failed in its `verdict_cache.sh` leg. t121 round 2 moved that script into a new matrix leg, and it passed as one job at `f571a09`. The brief says only that `pack-self-check.yml` "parses", so PR #46 stays red after t125. | `gh run view 49553035537 --json jobs --jq '.jobs[] \| "\(.name) \(.conclusion)"'`; `git diff f571a09 0b25d5b -- .github/workflows/pack-self-check.yml` |
| C2 | low | The bar "the run starts its jobs" accepts a red run. The 4 regress shards, `regress-join` and the presence step came in the same commit that broke the YAML (`7416216`), so they have never run on GitHub. t121 was accepted without any CI evidence. If the first run is red, no slice owns it. | `git show 7416216:.github/workflows/control-line.yml \| ruby -ryaml -e 'Psych.parse_stream($stdin.read)'` fails; at `4c565b8` it parses; `docs/cascade/05b-briefs.md:116` "starts its jobs" |

## Spec

| C# | severity | finding | evidence |
|---|---|---|---|
| C3 | medium | The oracle does not test "parse without building objects" (spec lines 37–39, R2.4). No fixture and no pack workflow has an anchor or alias. On a scratch copy, a helper that uses `YAML.load_file(f)` gave `T125 AC all PASS`. That helper fails a valid workflow with an alias (`Psych::AliasesNotEnabled`), and GitHub accepts aliases. | `ruby -ryaml -e 'YAML.load("a: &x 1\nb: *x\n")'` raises AliasesNotEnabled; `ruby -ryaml -e 'Psych.parse_stream("a: &x 1\nb: *x\n")'` passes; fixtures at `tests/ac/t125_workflow_yaml.sh:27-28` |
| C4 | medium | R2.3 picks Ruby on `command -v ruby` alone. Python is probed with `import yaml`, but Ruby is not probed with `-ryaml`. A Ruby that cannot load yaml then exits non-zero with no `YAML` line, and lint, the farm and pre-push go red. Examples are an rbenv shim with an uninstalled version, or Ruby 3.2+ built without libyaml. This goes against the spec's own decision at lines 47–49. R2 also does not say what to do on errors that are not syntax errors. | `docs/cascade/05b-t125-workflow-yaml.md:95` "Ruby when `command -v ruby` finds it"; on a scratch build, a stub `ruby` on PATH that exits 1 gave helper rc 1 with no YAML line |
| C5 | low | Two brief items are tested on the helper only, never through lint: "lint still passes with no parser and says so", and R3.2 "the helper's lines appear in lint's output". AC4 runs lint only with Ruby present and a bad file. A `lint.sh` that prints the helper's output only on failure passes the oracle and hides the notice. | `grep -n 'lint.sh' tests/ac/t125_workflow_yaml.sh` gives only lines 141 and 145 |
| C6 | low | R4 changes another slice's acceptance test (the T69 AC9 allowlist) as a routine step. Earlier changes to this list were recorded as human decisions. Under AUTOPILOT, no human sees R4 before EXECUTE. The spec should ask for that sign. | `tests/ac/t69_gradle_tuning.sh:366` "(human decision 2026-12-13)"; `git log --format='%h %s' -- tests/ac/t69_gradle_tuning.sh \| grep 'human decision'` |
| C7 | low | The Python fallback is under-specified. R2.4 reads `e.problem_mark.line` for any `yaml.YAMLError`, but `yaml.ReaderError` (for example a control byte) has no `problem_mark`, so the helper crashes. Also, AC3 loads its stub through `PYTHONPATH`. R2.3 does not forbid `python3 -I` or `-E`, and a helper that uses either fails AC3 for the wrong reason. | `python3 -c 'import yaml; print(hasattr(yaml.reader.ReaderError("f",0,1,"utf-8","x"),"problem_mark"))'` (needs PyYAML) prints False; `tests/ac/t125_workflow_yaml.sh:118` |
| C8 | low | The Evidence limits overclaim. "A parse proves that GitHub can read the file as YAML" is not true: duplicate mapping keys pass `parse_stream` and `compose_all`, and GitHub refuses a workflow with a duplicate key. | `ruby -ryaml -e 'Psych.parse_stream("s:\n  name: one\n  name: two\n"); puts :ok'` prints ok; `docs/cascade/05b-t125-workflow-yaml.md:169` |
| C9 | low | Products get `lint.sh` and `tests/lib`, so lint will now parse workflows that the product owns. A product that upgrades with a workflow that libyaml rejects gets a red farm and a blocked pre-push. R5.2 does not ask the CHANGELOG to say this. | `install.sh:97-98`; `docs/cascade/05b-t125-workflow-yaml.md:50-51`, `:120-121` |
| C10 | low | The "after" diagram does not fully match the plan. It has no branch for the no-parser notice (R2.6, which passes lint). It also has no farm, CI or `install.sh` path, but the Summary and Benefits depend on those paths. R4 and R5 are not shown, which is acceptable. | `docs/cascade/05b-t125-workflow-yaml.md:64-71` vs `:19-20`, `:47-49`, `:78` |

## Dispositions

| C# | DISPOSITION |
|---|---|
| C1 | human The red `pack-self-check` job (`verdict_cache.sh`, green at `f571a09` in run 49489529134, red at `0b25d5b` since t121 gave it its own matrix job) is a different defect from this slice, with a cause still to find. Recommended: a new bug-fix brief after t125, so that PR #46 goes green; or widen t125? Spec `## Out of Scope` names it. |
| C2 | fixed spec `## Definition of done`: after `LOOP n/n` EXECUTE pushes `feature/canvas`, waits for the `control-line` run, and the hop report names each job with its result; a red job whose cause is not in R1–R3 gets its own brief. |
| C3 | fixed oracle AC2: a valid workflow with an anchor and an alias must give no output and exit 0 (a `YAML.load_file` helper now fails AC2, checked on a scratch copy). |
| C4 | fixed spec R2.3 (Ruby only when `ruby -ryaml -e 'exit 0'` exits 0) and R2.4 (any other error: line `?`, the error's message); oracle AC3 runs each case again with a `ruby` on PATH that exits 1, and AC2 names an unreadable file with `?` (a helper with no probe now fails AC3). |
| C5 | fixed oracle AC4: lint on a copy of the pack with no parser on PATH must be `LINT clean` and print the exact notice line (a lint that drops the helper's output now fails AC4). |
| C6 | human Sign the T69 AC9 list change (`tests/lib/workflow_yaml.sh` as a shipped path accepted after t69), as for t102, t104, t110 and t118? Recommended: yes. Spec R4 and `## Decisions` name it. |
| C7 | fixed spec R2.3 (python3 runs with no `-I`, `-E` or `-S`) and R2.4 (no `problem_mark`: line `?`; no `problem`: `str(e)`; any exception counts); oracle AC3 stub raises an error with no mark (a helper that reads `problem_mark` alone now fails AC3). |
| C8 | fixed spec `## Evidence limits` (a parse proves YAML syntax only; duplicate keys and the workflow schema are not checked) and `## Out of Scope`. |
| C9 | fixed spec R5.2 (the CHANGELOG says that lint now parses a product's own workflows); oracle AC5 needs that phrase. |
| C10 | fixed spec `## Before vs after`: the after diagram has the no-parser notice, the farm, CI and pre-push, and `install.sh` shipping the helper. |
