#!/usr/bin/env bash
# Machine-wide install: /barbar, /loop, /audit in every Claude Code session on this machine, and a `bdd` terminal
# command. Project-level files (install.sh) still give a repo its layers; this only makes the commands reachable
# from anywhere and tells you when a repo has no BDD yet.
#   bash install-global.sh            # uses this pack checkout as the pack path
#   BDD_PACK=/path bash install-global.sh
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACK="${BDD_PACK:-$SRC}"
CMDS="$HOME/.claude/commands"; BIN="$HOME/.local/bin"; CFG="$HOME/.config/bdd"
mkdir -p "$CMDS" "$BIN" "$CFG"
printf '%s\n' "$PACK" > "$CFG/pack"

# With the bdd plugin installed, /barbar /loop /audit come from the plugin; user-level copies would shadow them.
if ls -d "$HOME"/.claude/plugins/cache/*/bdd >/dev/null 2>&1 || grep -q '"bdd@' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null; then
  for c in barbar loop audit; do rm -f "$CMDS/$c.md"; done
  echo "  = /barbar /loop /audit provided by the bdd plugin (user-level copies removed to avoid shadowing)"
  SKIP_CMDS=1
fi
# User-level commands are thin delegators: the repo's own .claude/commands/<name>.md is always the source of truth,
# so a project upgrade never fights a stale machine-wide copy (a stale global /barbar once shadowed a new /barbar init).
for c in barbar loop audit; do
  [[ "${SKIP_CMDS:-0}" -eq 1 ]] && break
  desc="$(sed -n '2p' "$SRC/.claude/commands/$c.md")"
  cat > "$CMDS/$c.md" <<DELEGATE
---
$desc
---
This is the machine-wide /$c. The repo decides what it does:

1. If \`.claude/commands/$c.md\` exists in the current repo: read it and follow it exactly, with the same arguments (\`\$ARGUMENTS\`). Stop when it says to stop.
2. Otherwise, if \`tests/barbar.sh\` exists (older install): run the matching script — \`bash tests/barbar.sh \$ARGUMENTS\` for barbar, \`bash tests/loop.sh\` for loop, \`bash tests/audit.sh\` for audit — report verbatim, never compose a score, stop.
3. Otherwise say exactly: "BDD is not installed in this repo — run \`bdd install .\` (or \`bash $PACK/install.sh .\`), commit with \`CASCADE_HUMAN=1\`, then restart the session." and do nothing else.
DELEGATE
  echo "  + ~/.claude/commands/$c.md (delegates to the repo's own command)"
done

cat > "$BIN/bdd" <<'BDD'
#!/usr/bin/env bash
# bdd — Barbaric Driven Development from the terminal.
#   bdd install [repo]   wire the pack into a repo        bdd check [repo]   drift / wiring / gitignore
#   bdd farm             BARBAR k/n                       bdd merge          the gate
#   bdd loop             LOOP k/n (this hop)              bdd audit          AUDIT k/n (stage 10)
#   bdd status           autopilot status                 bdd auto           run the signed list headless (nohup, logs to autopilot.log)
#   bdd doctor           DOCTOR k/n — is the pipeline working, not just installed
#   bdd upgrade          git pull the pack                bdd pack           print the pack path
#   bdd init             scan the repo, propose laws + audit rows into docs/cascade/proposals.md (you sign)
#   bdd disable [repo]   stand L1+L2 down while you debug        bdd enable [repo]  put them back
#                        L0 (CI, branch protection) is never disabled — disabled work still cannot merge
set -euo pipefail
PACK="$(cat "$HOME/.config/bdd/pack" 2>/dev/null || true)"
[[ -d "$PACK" ]] || { echo "bdd: pack path missing — re-run install-global.sh" >&2; exit 1; }
here() { [[ -f tests/barbar.sh ]] || { echo "bdd: no BDD in $(pwd) — run: bdd install ." >&2; exit 1; }; }
case "${1:-help}" in
  install) bash "$PACK/install.sh" "${2:-.}" ;;
  check)   bash "$PACK/install.sh" --check "${2:-.}" ;;
  farm)    here; bash tests/barbar.sh ;;
  merge)   here; bash tests/barbar.sh merge ;;
  loop)    here; bash tests/loop.sh ;;
  audit)   here; bash tests/audit.sh ;;
  doctor)  here; bash tests/doctor.sh ;;
  status)  here
           if [[ -f .cascade/disabled/state.json ]]; then echo "BDD DISABLED — L1+L2 stood down, L0 still enforcing"; fi
           python3 tests/lib/autopilot.py --status . ;;
  disable) here; python3 tests/lib/disable.py "${2:-.}" --disable ;;
  enable)  here; python3 tests/lib/disable.py "${2:-.}" --enable ;;
  init)    here; command -v claude >/dev/null || { echo "bdd init needs Claude Code (claude) on PATH" >&2; exit 1; }
           claude -p "/barbar init" --dangerously-skip-permissions && echo "-> read docs/cascade/proposals.md, sign what you accept" ;;
  auto)    here; command -v claude >/dev/null || { echo "bdd auto needs Claude Code (claude) on PATH" >&2; exit 1; }
           echo "autopilot: $(python3 tests/lib/autopilot.py --status .) — logging to autopilot.log"
           nohup claude -p "/barbar auto" --dangerously-skip-permissions > autopilot.log 2>&1 &
           echo "started (pid $!). Ends at list end, AUTOPILOT HALT, or the cap. tail -f autopilot.log" ;;
  upgrade) git -C "$PACK" pull --ff-only && echo "pack at $(git -C "$PACK" log --oneline -1)" ;;
  pack)    echo "$PACK" ;;
  canvas)  [[ -d "$PACK/canvas" ]] || { echo "bdd: optional canvas companion not present in $PACK" >&2; exit 1; }
           PYTHONPATH="$PACK${PYTHONPATH:+:$PYTHONPATH}" exec python3 -m canvas "${@:2}" ;;
  *)       sed -n '2,9p' "$0" ;;
esac
BDD
chmod +x "$BIN/bdd"; echo "  + ~/.local/bin/bdd"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "  ! add to PATH:  export PATH=\"\$HOME/.local/bin:\$PATH\"  (in ~/.zshrc)";; esac
echo; echo "Pack: $PACK ($(git -C "$PACK" log --oneline -1 2>/dev/null || echo 'not a git checkout'))"
echo "Restart Claude Code sessions to pick up the user-level commands. Inside a repo with BDD: /barbar, /loop, /audit. Elsewhere they tell you to install."
