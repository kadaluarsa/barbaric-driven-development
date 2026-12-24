# 05b t135-law-twin-breadth — equivalent mutants

Human-owned (t109). A row answers one `tests/mutants.sh` survivor whose change keeps the program's behaviour. Rows
come from EXECUTE 1 (`MUTANTS 32/40 killed`, build `t135-build-1`, `1d6072c`); the four survivors that are not
equivalent are oracle gaps that send-back 1 closes with new checks (spec, `## Send-back 1`).

| id | answer |
|---|---|
| 1ff1ca25 | equivalent deleting `return 0` after `--cases` in `laws.py main` falls through to the final loop, which prints only for `--declared`, `--in-force` and `--unproven`, then returns 0: same output, same exit (run on this repo's laws) |
| 40d44762 | equivalent deleting `return 0` after `--twins` in `laws.py main`: the same fall-through, same output, same exit |
| 696a6025 | equivalent deleting `return 0` after `--notes` in `laws.py main`: the same fall-through, same output, same exit |
| 57fc3ed7 | equivalent `or true` to `and true` (the shell operators) at the end of the `--twins` pipeline inside `done < <(…)` in `dsharp_strength.sh`: bash never reads a process substitution's exit status, so the loop reads the same lines either way |
