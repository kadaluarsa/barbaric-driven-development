# 05b — `t125-workflow-yaml`: every shipped workflow parses, and lint proves it

Stage 05b, slice `t125-workflow-yaml`, kind bug-fix. Brief: `docs/cascade/05b-briefs.md` (t125). Release 3.5.18.

## Summary

The `control-line` workflow of release 3.5.17 is not valid YAML. GitHub refuses the file and runs none of its jobs:
`eval`, the four `regress` shards and `regress-join`. The cause is one step name that t121 added:

```
      - name: The farm's pack checks are present (t121: the farm skips a missing lint.sh or enforcement.sh)
```

In a YAML plain scalar, `: ` starts a mapping value. Ruby's parser says
`mapping values are not allowed in this context at line 26 column 55`. `install.sh` ships this file to products, so a
product that installs 3.5.17 also gets a workflow that GitHub refuses.

No check found it. The t121 oracle reads workflows as text, `tests/lint.sh` does not parse YAML, and the farm reads
no workflow. This slice fixes the name and adds a YAML parse of every workflow to `tests/lint.sh`. The farm and CI
run lint, so a workflow that does not parse makes them red.

| Fact | Evidence |
|---|---|
| GitHub refused the file | PR #46, push of `0b25d5b`, run 49553025044: "This run likely failed because of a workflow file issue" |
| The parse error | `ruby -ryaml -e 'Psych.parse_stream(File.read(ARGV[0]))' .github/workflows/control-line.yml` → line 26 column 55 |
| The file parsed before t121 | the same check on `git show f571a09:.github/workflows/control-line.yml` passes |
| `pack-self-check.yml` parses | the same check passes |
| Parsers | this machine: Ruby 4.0.9, no PyYAML; `ubuntu-latest`: Ruby 3.2.3, no PyYAML (runner-images Ubuntu 2404 readme) |

## Domain Laws in Force

- **D1** the prompt hook MUST NOT add more than 400 bytes per prompt over release 3.5.6.
  check: `bash tests/inv/D1_context_budget.sh --grow 400`. This slice does not change the prompt hook.

## Changes from the brief

- The brief says "the first parser that is present". This spec makes the order exact: Ruby (`command -v ruby`), then
  python3 when `import yaml` works. Both parse without building objects (Psych `parse_stream`, PyYAML
  `compose_all`), so YAML anchors, aliases and `on:` read as a key do not cause a false error.
- The parse is in a new helper, `tests/lib/workflow_yaml.sh`, and `tests/lint.sh` calls it. The helper can be tested
  alone in about 1 s; a full lint takes about 20 s.
- The helper ships with `tests/lib`. T69 AC9 compares shipped paths with `8d5b269`, so its list of paths accepted
  after t69 gets `tests/lib/workflow_yaml.sh`, as t121 did for `nested.sh`.

## Decisions

- **Default taken:** with no parser, lint prints one notice line and passes. A product machine with neither Ruby nor
  PyYAML must not get a red lint for a tool it does not have. CI (`ubuntu-latest`) and macOS have Ruby, so the pack
  and most products get the check.
- **Default taken:** the helper checks only `.github/workflows/*.yml` and `*.yaml` under the root. Other YAML files are
  not in scope.

## Before vs after

```mermaid
flowchart LR
  A[t121 step name with a colon] --> B[control-line.yml]
  B --> C[GitHub refuses the file]
  C --> D[eval, regress shards and regress-join do not run]
  B --> E[tests/lint.sh]
  E --> F[LINT clean: no YAML parse]
```

```mermaid
flowchart LR
  A[step name without a colon] --> B[control-line.yml]
  B --> C[GitHub runs every job]
  B --> E[tests/lint.sh]
  E --> G[tests/lib/workflow_yaml.sh]
  G --> H[LINT red on a workflow that does not parse]
```

## Benefits and trade-offs

| Change | Benefit | Cost |
|---|---|---|
| Fix the step name | the `control-line` workflow runs on each PR again, in the pack and in products | none |
| Parse workflows in lint | the farm, CI and pre-push catch a workflow that GitHub would refuse | Ruby or PyYAML must be present, else the check only prints a notice |
| Helper file | the parse is tested alone | one more shipped file; T69's list grows by one path |

## Requirements

### R1. The step name (`.github/workflows/control-line.yml`)

1. Change the `eval` step name to
   `- name: The farm's pack checks are present (t121, the farm skips a missing lint.sh or enforcement.sh)`.
2. Do not change its `run:` line:
   `run: ls tests/control-line.sh tests/lint.sh tests/i17_dune.sh tests/enforcement.sh`.
3. Do not change any other line of the file.

### R2. The helper (`tests/lib/workflow_yaml.sh`)

1. Usage: `bash tests/lib/workflow_yaml.sh ROOT`. ROOT can be absolute or relative to the current directory.
2. Files: each `ROOT/.github/workflows/*.yml` and `*.yaml` that is a file. With no such file, print nothing and exit 0.
3. Parser: Ruby when `command -v ruby` finds it. Else python3 when `python3 -c 'import yaml'` exits 0. Use only bash
   builtins and the parser, so that the helper works with a PATH that has only the parser.
4. For each file that does not parse, print one line: `YAML    <path relative to ROOT>:<line>: <message>`.
   - Ruby: parse with `Psych.parse_stream`; on `Psych::SyntaxError` the line is `e.line` and the message starts with
     `e.problem`.
   - Python: parse with `list(yaml.compose_all(<open file>))`; on `yaml.YAMLError` the line is
     `e.problem_mark.line + 1` and the message is `e.problem`.
5. Exit 1 when one or more files do not parse. Else print nothing and exit 0.
6. With no parser, print exactly
   `YAML    no parser (ruby, or python3 with yaml) — .github/workflows/*.yml not parsed` and exit 0.

### R3. Lint (`tests/lint.sh`)

1. Before the last line, run `bash "$ROOT/tests/lib/workflow_yaml.sh" "$ROOT"`. When it exits non-zero, lint is red.
2. The helper's lines appear in lint's output.

### R4. T69's shipped paths (`tests/ac/t69_gradle_tuning.sh`)

1. Add `\./tests/lib/workflow_yaml\.sh` to AC9's list of paths accepted after t69. Record it in the `## Decisions`
   section of `docs/cascade/05b-t69-gradle-tuning.md`.

### R5. Release 3.5.18

1. Set `VERSION`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and `.codex-plugin/plugin.json` to
   3.5.18.
2. Add a `## 3.5.18` CHANGELOG entry that names `control-line.yml`, `tests/lib/workflow_yaml.sh` and `tests/lint.sh`.
   It says that the `control-line.yml` of 3.5.17 is not valid YAML, and that a product on 3.5.17 must upgrade.
3. `README.md` names the current release and `t125 in 3.5.18`.

## In scope this execute

R1 to R5.

## Definition of done

- `bash tests/ac/t125_workflow_yaml.sh` passes; `bash tests/mutants.sh` kills every mutant it selects.
- `bash tests/lint.sh`, `bash tests/enforcement.sh`, `bash tests/regress.sh` and
  `bash tests/inv/D1_context_budget.sh --grow 400` pass.
- After the push, the `control-line` run on PR #46 starts its jobs.

## What the user can do when this slice is done

- Get a red lint (and a red farm and CI) for a workflow file that GitHub would refuse, with the file and the line.
- Install 3.5.18 into a product and get a `control-line` workflow that GitHub runs.

## Acceptance Criteria (Frozen Oracle: `tests/ac/t125_workflow_yaml.sh`)

- **AC1** both pack workflows parse (Ruby, else PyYAML); the `eval` presence step's name has no `: ` and its `run:`
  line is unchanged.
- **AC2** the helper with Ruby: two good files give no output and exit 0; a bad `.yml` gives
  `YAML    .github/workflows/bad.yml:7: mapping values are not allowed…` and exit 1, and a good file next to it is not
  named; a bad `.yaml` is found; two bad files give two lines; no workflow directory gives nothing; the pack's own
  workflows give nothing; a relative ROOT works.
- **AC3** with PATH holding only a python3 that has no site-packages: a stub `yaml` module gives
  `YAML    .github/workflows/bad.yml:5: stub parse error` and exit 1, and good files give nothing; with no `yaml`
  module, the exact notice line and exit 0; with no workflows, nothing.
- **AC4** `tests/lint.sh` on a copy of the pack with a bad workflow is `LINT red` and names
  `.github/workflows/bad.yml:7`; it names neither pack workflow; `tests/lint.sh` calls `lib/workflow_yaml.sh`.
- **AC5** release 3.5.18: VERSION, the three manifests, CHANGELOG and README.

Goal `run:` lines: `bash tests/ac/t125_workflow_yaml.sh` and `bash tests/mutants.sh`.

On the tree before the fix, every AC fails (`T125 AC FAILED (5)`). On a scratch copy with R1–R3 and R5 applied, every
AC passes in about 15 s.

## Out of Scope

actionlint or other workflow schema checks; YAML files outside `.github/workflows/`; a change to the t121 oracle;
prompt-hook changes (D1).

## Evidence limits

- AC3 uses a stub `yaml` module, not PyYAML: neither this machine nor `ubuntu-latest` has PyYAML. The stub has the
  PyYAML names that R2.4 uses (`compose_all`, `YAMLError`, `problem_mark.line`, `problem`).
- A parse proves that GitHub can read the file as YAML. It does not prove that GitHub accepts the workflow schema
  (keys, expressions). The first GitHub run after the push proves that.
