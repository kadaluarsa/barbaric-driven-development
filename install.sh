#!/usr/bin/env bash
# Wire this pack into a product repo. Idempotent.
#   bash /path/to/barbaric-driven-development/install.sh [target-repo]
#   bash /path/to/barbaric-driven-development/install.sh --check [target-repo]   # drift: exit 1 if any
#   shipped file differs from the pack (a softened hook, a deleted test), or the pack version changed
#   bash /path/to/barbaric-driven-development/install.sh --with-nightly [target-repo]   # t69: also the split nightly
#   law run (.github/workflows/nightly.yml), copied once and yours after — never overwriting one you have
set -euo pipefail
NIGHTLY=0; args=(); for a in "$@"; do if [[ "$a" == --with-nightly ]]; then NIGHTLY=1; else args+=("$a"); fi; done
set -- "${args[@]:-}"; [[ "${1:-}" == "" && $# -eq 1 ]] && set --
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Same repository, not same path: a linked worktree of the pack resolves to a different working
# tree but the same common git dir. Comparing paths once let an install strip Layer 2 out of the
# pack's own repo — see T54.
repo_id() { git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || echo "$1"; }
MODE=install; [[ "${1:-}" == "--check" ]] && { MODE=check; shift; }
# Plugin mode: the bdd plugin already wires hooks, commands and the skill machine-wide, so the repo gets only
# the durable layers (git hooks, tests, envelope, rules). Detected automatically; force with --plugin / --no-plugin.
PLUGIN=auto; case "${1:-}" in --plugin) PLUGIN=1; shift ;; --no-plugin) PLUGIN=0; shift ;; esac
DST="$(cd "${1:-.}" && pwd)"
git -C "$DST" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "not a git repo: $DST" >&2; exit 1; }   # worktrees have a .git *file*
VERSION="$(cat "$SRC/VERSION" 2>/dev/null || echo unknown)"
if [[ "$PLUGIN" == auto ]]; then
  if [[ -n "${BDD_PLUGIN_ROOT:-}" ]] || ls -d "$HOME"/.claude/plugins/cache/*/bdd* >/dev/null 2>&1 || grep -q '"bdd' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null; then PLUGIN=1; else PLUGIN=0; fi
fi
MANIFEST="$DST/.cascade/manifest"
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
shipped=()
record() { local rel="$1"; if [[ -d "$DST/$rel" ]]; then while IFS= read -r f; do shipped+=("${f#"$DST"/}"); done < <(find "$DST/$rel" -type f | sort); else shipped+=("$rel"); fi; }

if [[ "$MODE" == check ]]; then
  if [[ -f "$DST/.cascade/disabled/state.json" ]]; then
    echo "DISABLED: BDD is stood down in this repo — Layers 1 and 2 are off on purpose, not drifted."
    echo "  Layer 0 (CI + branch protection) is untouched: this work still goes red in CI and cannot merge."
    echo "  Re-enable with:  bdd enable"
    exit 0
  fi
  [[ -f "$MANIFEST" ]] || { echo "DRIFT: no $MANIFEST — run install.sh first"; exit 1; }
  installed_v="$(head -1 "$MANIFEST" | sed -n 's/^version //p')"
  rc=0
  [[ "$installed_v" == "$VERSION" ]] || { echo "VERSION: this repo has $installed_v, the pack is $VERSION — refresh with:"; echo "  bash $SRC/install.sh . && git add -A && git commit -m 'cascade: update pack to $VERSION'"; rc=1; }
  mode="$(sed -n 's/^mode //p' "$MANIFEST" | head -1)"
  while IFS=' ' read -r want rel; do
    [[ "$want" == version || "$want" == mode || "$want" == plugin_root ]] && continue
    if [[ ! -f "$DST/$rel" ]]; then echo "MISSING  $rel"; rc=1
    elif [[ "$(sha "$DST/$rel")" != "$want" ]]; then echo "DRIFTED  $rel"; rc=1; fi
  done < "$MANIFEST"
  for rel in .githooks .claude/hooks .claude/settings.json tests/lib .cascade; do
    if ( cd "$DST" && git check-ignore -q "$rel" 2>/dev/null ); then echo "IGNORED  $rel (gitignored — not in the repo, not in CI)"; rc=1; fi
  done
  if [[ "$mode" == plugin ]]; then :   # hooks come from the plugin, not this repo
  elif ! python3 -B -c "import json,sys; d=json.load(open(sys.argv[1])); h=d.get('hooks',{}); sys.exit(0 if all(any('.claude/hooks/'+n in json.dumps(h.get(e,[])) for n in ns) for e,ns in {'PreToolUse':['hop_guard.py','bash_guard.py'],'Stop':['stop_guard.py'],'SessionStart':['preserve.py'],'UserPromptSubmit':['seam.py']}.items()) else 1)" "$DST/.claude/settings.json" 2>/dev/null; then
    echo "UNWIRED  .claude/settings.json is missing a cascade hook entry — Layer 2 is off"; rc=1
  fi
  [[ "$rc" -eq 0 ]] && echo "CASCADE $VERSION ($mode): no drift in $(grep -cE '^[0-9a-f]{64} ' "$MANIFEST") shipped files; hooks $([[ "$mode" == plugin ]] && echo 'from the plugin' || echo wired); nothing gitignored" || echo "CASCADE drift detected — a shipped enforcement file changed, vanished, is unwired, or is gitignored (I18)"
  exit "$rc"
fi

# The shared Agent Skills path is product-owned if it already exists. Detect a
# collision before the installer replaces any pack-owned files.
SHARED_SKILL=.agents/skills/bdd-work/SKILL.md
# t96: SHA-256 of each earlier pack copy. The file is not in the manifest, because a product may own it, so these
# hashes are how an untouched old copy is told from a user edit. A release that changes the skill adds the old hash here.
SHARED_SKILL_EARLIER="b38daec5cd3e223cdca859efac98e0603aa926ecf64442e1e2abd1a530a8da21"
SHARED_SKILL_REPLACE=0
if [[ "$PLUGIN" == 0 && ( -e "$DST/$SHARED_SKILL" || -L "$DST/$SHARED_SKILL" ) ]] && ! cmp -s "$SRC/$SHARED_SKILL" "$DST/$SHARED_SKILL"; then
  if [[ ! -L "$DST/$SHARED_SKILL" && " $SHARED_SKILL_EARLIER " == *" $(sha "$DST/$SHARED_SKILL") "* ]]; then
    SHARED_SKILL_REPLACE=1
  else
    echo "CONFLICT: $SHARED_SKILL differs from the pack; existing file preserved" >&2
    exit 1
  fi
fi

# Pack-owned files: replaced on every install (idempotent; a re-run never nests dirs or leaves stale files).
copy() { mkdir -p "$DST/$(dirname "$1")"; rm -rf "${DST:?}/$1"; cp -RL "$SRC/$1" "$DST/$1"; echo "  + $1"; record "$1"; }   # -L: the pack keeps commands/ and skills/ as links
# Templates the product owns after install (envelope, goal, shims, settings): copied once, never in the manifest.
keep() { if [[ -e "$DST/$1" ]]; then echo "  = $1 (kept)"; else mkdir -p "$DST/$(dirname "$1")"; cp -R "$SRC/$1" "$DST/$1"; echo "  + $1 (yours now)"; fi; }

echo "Layer 0 — CI + branch protection"
copy .github/workflows/control-line.yml
if [[ "$NIGHTLY" == 1 ]]; then
  # The pack's nightly without its pack-only job (the enforcement suite and Gradle stress belong to the pack repo).
  if [[ -e "$DST/.github/workflows/nightly.yml" ]]; then echo "  = .github/workflows/nightly.yml (kept — yours)"
  else
    mkdir -p "$DST/.github/workflows"
    python3 -B - "$SRC/.github/workflows/nightly.yml" "$DST/.github/workflows/nightly.yml" <<'PYNIGHTLY'
import re, sys
text = open(sys.argv[1]).read()
text = re.sub(r"\n  pack:\n(?:    .*\n|\s*\n)*", "\n", text)   # drop the `pack` job, up to the next job or the end
open(sys.argv[2], "w").write(text.rstrip("\n") + "\n")
PYNIGHTLY
    echo "  + .github/workflows/nightly.yml (yours now — the split nightly law run, t69)"
  fi
fi
echo "Layer 1 — git hooks (every agent)"
copy .githooks; copy tests/lib
for f in "$SRC"/tests/*.sh "$SRC"/tests/*.py; do copy "tests/$(basename "$f")"; done   # every script, so a new one is never forgotten
copy evals/hops; copy evals/fixtures; copy evals/README.md   # the farm's fixtures — not the pack's spike or recorded probe runs
( cd "$DST" && git config core.hooksPath .githooks ) && echo "  git config core.hooksPath .githooks"
echo "Layer 2 — agent hooks (Claude Code)"
if [[ "$PLUGIN" == 1 && ( "$DST" == "$SRC" || "$(repo_id "$DST")" == "$(repo_id "$SRC")" ) ]]; then
  # The pack repo is Layer 2's source, not a consumer of it: .claude/hooks/*.py are the files packaged into
  # the plugin. Stripping them here deletes the product — every later plugin install would ship no Layer 2,
  # standalone installs would have nothing to copy, and the pack could no longer test itself.
  echo "  = this is the pack itself — Layer 2 stays; plugin mode strips hooks from products, never from the source"
elif [[ "$PLUGIN" == 1 ]]; then
  echo "  = hooks provided by the bdd plugin — none wired into this repo"
  # A repo installed standalone earlier: strip our hook entries so the same call is not judged twice; keep theirs.
  rm -rf "$DST/.claude/hooks" "$DST/.claude/skills/cascade-farm"
  copy .claude/commands   # the plugin namespaces its own as /bdd:barbar; this repo copy makes plain /barbar work
  if [[ -f "$DST/.claude/settings.json" ]]; then python3 -B - "$DST/.claude/settings.json" <<'PYSTRIP'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); hooks = d.get("hooks", {}); n = 0
for ev in list(hooks):
    keep = [e for e in hooks[ev] if not any(".claude/hooks/" in h.get("command", "") and "cascade" not in h.get("command", "") and any(x in h.get("command", "") for x in ("hop_guard", "bash_guard", "stop_guard", "preserve.py", "seam.py", "sign_ok")) for h in e.get("hooks", []))]
    n += len(hooks[ev]) - len(keep); hooks[ev] = keep
    if not hooks[ev]: del hooks[ev]
if not hooks: d.pop("hooks", None)
json.dump(d, open(p, "w"), indent=2); open(p, "a").write("\n")
print(f"  ~ .claude/settings.json ({n} project-level cascade hook entries removed; the plugin provides them)")
PYSTRIP
  fi
else
copy .claude/hooks; copy .claude/commands
# A product usually already has .claude/settings.json: merge our hook entries in, never overwrite, never skip.
python3 - "$SRC/.claude/settings.json" "$DST/.claude/settings.json" <<'PYMERGE'
import json, os, sys
src, dst = sys.argv[1], sys.argv[2]
ours = json.load(open(src))
try: theirs = json.load(open(dst))
except (OSError, ValueError): theirs = {}
hooks = theirs.setdefault("hooks", {})
added = 0
raised = 0
for event, entries in ours.get("hooks", {}).items():
    have = {h.get("command") for e in hooks.get(event, []) for h in e.get("hooks", [])}
    for entry in entries:
        if any(h.get("command") not in have for h in entry.get("hooks", [])):
            hooks.setdefault(event, []).append(entry); added += 1
            continue
        # t99: an entry already there (an older install) gets our timeout when it has none or a smaller one; a larger
        # one is the user's and is kept. hop_guard reads this value to size the autopilot gate's wait.
        for h in entry.get("hooks", []):
            want = h.get("timeout")
            if not isinstance(want, int):
                continue
            for e in hooks.get(event, []):
                for t in e.get("hooks", []):
                    cur = t.get("timeout")
                    if t.get("command") == h.get("command") and (not isinstance(cur, int) or cur < want):
                        t["timeout"] = want; raised += 1
os.makedirs(os.path.dirname(dst), exist_ok=True)
json.dump(theirs, open(dst, "w"), indent=2); open(dst, "a").write("\n")
print(f"  ~ .claude/settings.json (merged: {added} hook entries added, {raised} timeouts raised, existing settings kept)")
PYMERGE
fi
[[ "$PLUGIN" == 1 ]] || copy .claude/skills
if [[ "$PLUGIN" == 0 ]]; then
  if [[ "$SHARED_SKILL_REPLACE" == 1 ]]; then
    cp "$SRC/$SHARED_SKILL" "$DST/$SHARED_SKILL"
    echo "  + $SHARED_SKILL (replaced an earlier pack copy)"
  elif [[ -e "$DST/$SHARED_SKILL" || -L "$DST/$SHARED_SKILL" ]]; then
    echo "  = $SHARED_SKILL (identical; kept)"
  else
    mkdir -p "$DST/$(dirname "$SHARED_SKILL")"
    cp "$SRC/$SHARED_SKILL" "$DST/$SHARED_SKILL"
    echo "  + $SHARED_SKILL (yours now)"
  fi
fi
echo "Layer 3 — rules (every agent)"
# An existing AGENTS.md is the product's own: append the cascade rules rather than keeping a file the agent
# reads instead of them (a repo that already had AGENTS.md never received the hop law).
if [[ -f "$DST/AGENTS.md" ]]; then
  if grep -q 'Barbaric Driven Development' "$DST/AGENTS.md"; then echo "  = AGENTS.md (already carries the cascade rules)"
  else { echo; echo "---"; echo; cat "$SRC/AGENTS.md"; } >> "$DST/AGENTS.md"; echo "  ~ AGENTS.md (cascade rules appended; your own rules kept above)"; fi
else copy AGENTS.md; fi
keep .github/copilot-instructions.md; keep .cursor/rules/cascade.mdc
# Existing CLAUDE.md / GEMINI.md: append the import rather than keeping a file that never loads the rules.
for shim in CLAUDE.md GEMINI.md; do
  if [[ -f "$DST/$shim" ]]; then
    grep -q '@AGENTS.md' "$DST/$shim" && echo "  = $shim (already imports AGENTS.md)" || { printf '\n@AGENTS.md\n' >> "$DST/$shim"; echo "  ~ $shim (appended @AGENTS.md)"; }
  else keep "$shim"; fi   # product-owned from the first install: never in the manifest
done
copy CONTROL-LINE.md; copy docs/cascade/mutation-types.md; copy docs/cascade/product-e2e-cascade.md; for st in "$SRC"/docs/cascade/stages/*.md; do copy "docs/cascade/stages/$(basename "$st")"; done; copy docs/cascade/product-e2e-gre-pipeline.md; copy docs/cascade/skill-binding.md   # pack-owned: the seam and T36 read it, so it must track the pack
fresh_envelope=0; [[ -e "$DST/docs/cascade/envelope.md" ]] || fresh_envelope=1
keep docs/cascade/envelope.md
# t107: the pack's envelope indexes the pack's own law shards, which are not shipped; a new repo's index starts empty.
if [[ "$fresh_envelope" -eq 1 ]]; then
  python3 -B - "$DST" <<'EOF'
import os, re, sys
dst = sys.argv[1]
p = os.path.join(dst, "docs", "cascade", "envelope.md")
s = open(p, encoding="utf-8").read()
m = re.search(r"^## Law shards\b.*?(?=^## |\Z)", s, re.S | re.M)
if m:
    def drop(line):
        f = re.search(r"\|\s*(?:docs/cascade/)?laws/([\w.-]+\.md)\s*\|", line)
        return f is not None and not os.path.isfile(os.path.join(dst, "docs", "cascade", "laws", f.group(1)))
    sec = "".join(l for l in m.group(0).splitlines(True) if not drop(l))
    open(p, "w", encoding="utf-8").write(s[:m.start()] + sec + s[m.end():])
EOF
fi
# t77: the goal is seeded from the template, never from the pack's own live goal (every release from 2.0.0 shipped
# that, so new repos started with the pack's validators). The template is pack-owned and tracks the pack.
copy docs/cascade/goal.template.md
seed() { if [[ -e "$DST/$1" ]]; then echo "  = $1 (kept)"; else mkdir -p "$DST/$(dirname "$1")"; cp "$SRC/$2" "$DST/$1"; echo "  + $1 (yours now, from $(basename "$2"))"; fi; }
seed docs/cascade/goal.md docs/cascade/goal.template.md
# t78: the regression suite starts empty; an existing one is the product's and is kept.
copy docs/cascade/regress.template.md
seed docs/cascade/regress.md docs/cascade/regress.template.md
keep docs/cascade/laws/README.md   # law shards are optional (t67): the layout, never a law
# Hop state moved out of the envelope so the law history stays readable. Creating hop-state.md in a repo
# whose envelope still carries CURRENT_HOP would silently reset a running hop to NONE — the readers fall
# back to the envelope when the file is absent, so an existing repo is safest left exactly as it is.
if grep -q '^CURRENT_HOP:' "$DST/docs/cascade/envelope.md" 2>/dev/null; then
  echo "  = docs/cascade/envelope.md still holds the hop state (pre-split repo) — left as is, everything reads it"
  echo "    to split it later: move the CURRENT_HOP/STAGE/SLICE and AUTOPILOT lines into docs/cascade/hop-state.md"
  echo "    between hops, and sign that commit (bash tests/sign.sh)"
else
  # t96: a new repo starts idle. The pack's own hop-state.md is the pack's work, never the product's.
  copy docs/cascade/hop-state.template.md
  seed docs/cascade/hop-state.md docs/cascade/hop-state.template.md
fi

# Enforcement that git ignores never reaches teammates or CI. Say so, loudly, and in --check.
ignored_warn() {
  local bad=0
  for rel in .githooks .claude/hooks .claude/commands .claude/settings.json tests/lib .cascade docs/cascade/envelope.md; do
    if ( cd "$DST" && git check-ignore -q "$rel" 2>/dev/null ); then echo "  ! IGNORED by .gitignore: $rel — this layer will not be committed (I18). Un-ignore it."; bad=1; fi
  done
  return "$bad"
}
ignored_warn || true
# Python bytecode from hooks/lib must never be staged (a stray .pyc once tripped the EDIT scan).
# The decision log is a local record, never committed: an autopilot run must not dirty the tree it audits.
echo "OpenCode v2 — commands, skills, references"
if [[ -d "$SRC/.opencode" ]]; then
  copy .opencode
  echo "  + opencode commands: /loop /barbar /audit /doctor /dsharp /critique /diverge /enforce"
fi
if [[ -f "$SRC/opencode.jsonc" ]]; then
  copy opencode.jsonc
fi
# OpenCode v2 auto-discovers .claude/skills/ and reads AGENTS.md — no extra config needed

for pat in '__pycache__/' '*.pyc' '.cascade/decisions.log' '.cascade/loop-receipt' '.cascade/loop-history' '.cascade/builders' '.cascade/punch-rounds' '.cascade/telemetry.tsv' '.cascade/telemetry.lock' '.cascade/shadow/' '.cascade/selective-suspensions.jsonl' '.cascade/selective-history.jsonl' '.cascade/loop/' '.cascade/regress/' '.cascade/gradle/' '.cascade/verdicts/' '.cascade/goal-verdicts/' 'evals/fixtures/*/.cascade/'; do grep -qxF "$pat" "$DST/.gitignore" 2>/dev/null || echo "$pat" >> "$DST/.gitignore"; done
find "$DST/.claude/hooks" "$DST/tests/lib" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null || true
# t96: a farm run in the source tree leaves logs here. They are residue, git ignores them, and the manifest must not list them.
find "$DST/evals/fixtures" -name .cascade -type d -prune -exec rm -rf {} + 2>/dev/null || true
mkdir -p "$DST/.cascade"
{ echo "version $VERSION"; echo "mode $([[ "$PLUGIN" == 1 ]] && echo plugin || echo standalone)"; [[ "$PLUGIN" == 1 ]] && echo "plugin_root $SRC"; for rel in "${shipped[@]}"; do [[ -f "$DST/$rel" ]] && echo "$(sha "$DST/$rel") $rel"; done; } > "$MANIFEST"
echo "  + .cascade/manifest ($VERSION, $([[ "$PLUGIN" == 1 ]] && echo plugin || echo standalone) mode, ${#shipped[@]} shipped files) — verify later with: install.sh --check"
echo
echo "Next:"
echo "  1. Name your laws: run /barbar init (or: bdd init) to scan this repo and get proposals in docs/cascade/proposals.md,"
echo "     then copy the ones you accept into docs/cascade/envelope.md and commit with CASCADE_HUMAN=1."
echo "  2. Protect main (see INTEGRATION.md, Layer 0)."
echo "  3. bash tests/barbar.sh   -> BARBAR n/n"
echo "  4. On OpenCode v2: /loop /barbar /audit /doctor /dsharp commands in .opencode/commands/;"
echo "     opencode.jsonc provides cascade references; AGENTS.md is auto-discovered as instructions."
