# 05b t139-signed-settings — mutants the human answered

| Mutant | Verdict |
|---|---|
| 395dd9a8 | equivalent `patch_hunk` starts with `mine = False`; with `True` only lines before the first `*** <verb> File:` header change side, and a Codex patch has only `*** Begin Patch` there (no `+` or `-` line) |
| 3d089f05 | equivalent with `or`, `--hop-edge` also applies with no accepted autopilot edge or to another file; it only drops `CURRENT_HOP/STAGE/SLICE` lines, and protected-lines refuses any change to those lines outside an accepted edge first |
