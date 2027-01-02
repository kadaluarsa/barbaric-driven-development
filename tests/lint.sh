#!/usr/bin/env bash
# Static checks for everything that enforces: bash syntax under /bin/bash (3.2 on macOS), shellcheck when
# present, and python byte-compilation of every hook and helper. Exit non-zero on any finding.
set -uo pipefail
# Git exports GIT_DIR/GIT_WORK_TREE to hooks. Inherited by a script that runs `git init` in a temp dir, they
# redirect it at the real repo (this once flipped a product to core.bare=true and re-pointed a worktree's HEAD).
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
shopt -s nullglob
for f in "$ROOT"/tests/*.sh "$ROOT"/tests/lib/*.sh "$ROOT"/.githooks/* "$ROOT"/install.sh "$ROOT"/evals/spike/*.sh; do
  [[ -f "$f" ]] || continue
  bash -n "$f" || { echo "SYNTAX  $f"; fail=1; }
  [[ -x /bin/bash ]] && /bin/bash -n "$f" 2>/dev/null || { [[ -x /bin/bash ]] && { echo "BASH3   $f"; fail=1; }; }
done
files=()
for f in "$ROOT"/tests/*.sh "$ROOT"/tests/lib/*.sh "$ROOT"/.githooks/* "$ROOT"/install.sh; do [[ -f "$f" ]] && files+=("$f"); done   # products have no install.sh
# Static analysis is most of this script's cost, and most of the pre-push gate's. In fast mode check only what
# this push actually changes: anything you are not pushing was linted when it was. CI, `barbar merge` and a
# plain `bash tests/lint.sh` still check everything. Falls back to the full set whenever git cannot say.
if [[ -n "${CASCADE_FAST:-}" ]] && command -v git >/dev/null 2>&1; then
  base="$(git -C "$ROOT" rev-parse --verify -q "@{upstream}" 2>/dev/null || git -C "$ROOT" rev-parse --verify -q origin/HEAD 2>/dev/null || true)"
  if [[ -n "$base" ]]; then
    changed=()
    while IFS= read -r rel; do
      [[ -n "$rel" && -f "$ROOT/$rel" ]] || continue
      for f in "${files[@]}"; do [[ "$f" == "$ROOT/$rel" ]] && changed+=("$f"); done
    done < <(git -C "$ROOT" diff --name-only --diff-filter=ACMR "$base" -- 'tests/*.sh' 'tests/lib/*.sh' '.githooks/*' 'install.sh' 2>/dev/null)
    # `files=("${changed[@]}")` is an unbound-variable error in bash 3.2 when nothing matched — the very
    # dialect this script exists to police — and it killed the gate on every push from a branch level with
    # its upstream. Assign only when there is something to assign.
    if [[ ${#changed[@]} -gt 0 ]]; then
      files=("${changed[@]}")
    else
      files=()
      echo "shellcheck: nothing shell-shaped changed since $base — skipped (CI lints everything)"
    fi
  fi
fi
if [[ ${#files[@]} -gt 0 ]] && command -v shellcheck >/dev/null 2>&1; then
  shellcheck -S warning "${files[@]}" 2>&1 | sed 's/^/  /' | head -40
  shellcheck -S warning "${files[@]}" >/dev/null 2>&1 || { echo "SHELLCHECK findings"; fail=1; }
elif [[ ${#files[@]} -gt 0 ]]; then
  echo "shellcheck not installed — skipped (CI has it)"
fi
python3 - "$ROOT" <<'PY' || fail=1
import py_compile, sys, glob, os
root = sys.argv[1]; bad = 0
for f in glob.glob(os.path.join(root, ".claude/hooks/*.py")) + glob.glob(os.path.join(root, "tests/**/*.py"), recursive=True):
    try: py_compile.compile(f, doraise=True)
    except Exception as e: print(f"PYTHON  {f}: {e}"); bad = 1
sys.exit(bad)
PY
# A T-range written in prose is a claim about the test suite that nothing checks, and it goes stale
# silently: README said "T1–T36" five releases after T41 existed, and a CONTROL-LINE edit anchored on a
# range that had already moved was a no-op nobody noticed. Same defect class as a stale shipped file —
# it reads as true. The enforcement suite starts at T8, so only ranges beginning there must end at its
# last test; T1–T7 is the separate I17 suite and is correct as written.
# (The ranges use an en dash: a bracket expression with a multibyte character does not match under
# macOS grep, so the extraction is done in python.)
if [[ -f "$ROOT/tests/enforcement.sh" && -f "$ROOT/CONTROL-LINE.md" ]]; then
  maxt="$(grep -oE '^t T[0-9]+' "$ROOT/tests/enforcement.sh" | grep -oE '[0-9]+' | sort -n | tail -1)"
  if [[ -n "$maxt" ]]; then
    for d in README.md CONTROL-LINE.md AUDIT.md tests/enforcement.sh; do   # the suite's own header and final line too (t74)
      [[ -f "$ROOT/$d" ]] || continue
      while IFS= read -r claimed; do
        [[ -z "$claimed" || "$claimed" == "$maxt" ]] || { echo "STALE   $d claims T8-T$claimed; the suite defines up to T$maxt"; fail=1; }
      done < <(python3 -c '
import re, sys
print("\n".join(m.group(1) for m in re.finditer(r"T8[\u2013-]T([0-9]+)", open(sys.argv[1], encoding="utf-8").read())))
' "$ROOT/$d")
    done
    grep -q "^| T$maxt |" "$ROOT/CONTROL-LINE.md" || { echo "STALE   CONTROL-LINE.md has no row for T$maxt — the newest test is undocumented"; fail=1; }
  fi
fi


# The reads: manifest is prose that claims something about the cascade's shape, and prose rots
# silently. Same defect class as the stale T-range above.
for m in reads_manifest stage_templates; do
  [[ -f "$ROOT/tests/$m.sh" ]] || continue
  bash "$ROOT/tests/$m.sh" | sed 's/^/  /'
  bash "$ROOT/tests/$m.sh" >/dev/null 2>&1 || fail=1
done

# Law shards (t67). Reading never trusts the index (every docs/cascade/laws/*.md but README.md is read), so the
# index can only rot — and a human reviewing laws reads it. Every shard on disk must be listed, inside <EDIT>, in
# the envelope's `## Law shards` section, and every listed file must exist. A locked decision belongs in the
# envelope; one written in a shard is not read, which reads as true and is not.
python3 - "$ROOT" <<'PY' || fail=1
import glob, os, re, sys
root = sys.argv[1]
shards = sorted(os.path.basename(f) for f in glob.glob(os.path.join(root, "docs/cascade/laws/*.md"))
                if os.path.basename(f) != "README.md")
env = os.path.join(root, "docs/cascade/envelope.md")
text = open(env, encoding="utf-8", errors="replace").read() if os.path.isfile(env) else ""
sec = re.search(r"^## Law shards\b(.*?)(?=^## |\Z)", text, re.S | re.M)
listed = set()
for block in re.findall(r"<EDIT>(.*?)</EDIT>", sec.group(1) if sec else "", re.S):
    listed |= set(re.findall(r"(?:docs/cascade/)?laws/([\w.-]+\.md)", block)) - {"README.md"}
bad = 0
for f in shards:
    if f not in listed:
        print(f"SHARDS  docs/cascade/laws/{f} is not in the envelope's signed `## Law shards` index (its laws are still read)"); bad = 1
for f in sorted(listed - set(shards)):
    print(f"SHARDS  the envelope's `## Law shards` index names laws/{f}, which does not exist"); bad = 1
DEC = re.compile(r"^\s*-\s*(DSHARP_GRADLE_HARNESS|AFFECTED_SHARED_MODULES|DSHARP_CACHE_SCOPE|DSHARP_GRADLE_BUILD_CACHE_URL|LOOP_GRADLE_MERGE)\s*:")
for f in shards:
    for n, line in enumerate(open(os.path.join(root, "docs/cascade/laws", f), encoding="utf-8", errors="replace"), 1):
        m = DEC.match(line)
        if m:
            print(f"SHARDS  docs/cascade/laws/{f}:{n} holds the locked decision {m.group(1)}; decisions are read only from the envelope"); bad = 1
sys.exit(bad)
PY

# t125: every GitHub workflow parses as YAML. GitHub runs none of the jobs of a workflow it cannot parse.
bash "$ROOT/tests/lib/workflow_yaml.sh" "$ROOT" || fail=1

# t126: no line of docs/cascade/05b-briefs.md is longer than 1800 characters: a file-read tool that cuts long lines
# would hide the end of the brief (its Done when, Out of scope and send-back notes).
python3 -B "$ROOT/tests/lib/briefs.py" "$ROOT" lines || fail=1

# t135: a law with one red twin and no cases: proves its check can fail on one input. A note, never a failure.
python3 -B "$ROOT/tests/lib/laws.py" "$ROOT/docs/cascade/envelope.md" --notes --shards "$ROOT/docs/cascade/laws" 2>/dev/null \
  | while IFS='|' read -r nid nlaw nwhy; do
      [[ -n "$nid" ]] && echo "NOTE    $nid  $nlaw — $nwhy: one failing input (USAGE.md §B35)"
    done

# t141: every pipeline code (I#, T#, §B#, S-…) that a hook or tests/loop.sh prints resolves in the code index, so
# the human reviewer can read its meaning and open its line. A product repo without the pack's index skips this.
if [[ -f "$ROOT/tests/lib/codes.py" ]]; then
  codes_out="$(CODES_ROOT="$ROOT" python3 -B "$ROOT/tests/lib/codes.py" --check-sources 2>&1)" \
    || { echo "$codes_out" | sed -n 's/^UNKNOWN /CODES   unknown code in a printed message: /p'; fail=1; }
fi

# t156 (F01): exact inventory equality between docs/cascade/regress.md / tests/enforcement.sh and
# tests/lib/select_deps.json in the BDD pack repo (identified independently of governed inputs so deleting
# select_deps.json or regress.md fails lint, while installed product repos skip this check cleanly).
if [[ -f "$ROOT/install.sh" && -d "$ROOT/tests/ac" ]] && grep -q 'Wire this pack into a product repo' "$ROOT/install.sh"; then
  python3 -B "$ROOT/tests/lib/test_select.py" --root "$ROOT" --check-inventory >/dev/null || fail=1
fi

[[ "$fail" -eq 0 ]] && echo "LINT clean" || { echo "LINT red"; exit 1; }
