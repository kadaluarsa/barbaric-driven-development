---
description: Run the optional canvas companion from the BDD pack — `/canvas <subcommand>` (status, serve, start, probe, publish, …). Started by the human only; prints the JSON verbatim; never signs, approves or changes hop state.
argument-hint: <subcommand> [args…]
disable-model-invocation: true
---
Run the canvas companion with the user's arguments. Do exactly this:

1. Run the block below once, from the repository root, with the user's arguments in place of `$ARGUMENTS`. Do not add, remove or change any argument or flag.
2. Print its output verbatim. Each subcommand prints JSON on stdout and exits non-zero on error. If it fails, print the error and stop. Do not retry with other arguments.

```bash
case "$ARGUMENTS" in approve|approve\ *) echo "canvas: approve is not available through /canvas — answer the request in the canvas browser view, or run bdd canvas approve in your own terminal" >&2; exit 2 ;; esac
P=""
for c in "${CLAUDE_PLUGIN_ROOT}" "$(bdd pack 2>/dev/null)" "$(python3 -c 'import json, os
d = json.load(open(os.path.expanduser("~/.claude/plugins/installed_plugins.json")))
print(next(e["installPath"] for e in d["plugins"]["bdd@bdd"] if os.path.isdir(e.get("installPath", ""))))' 2>/dev/null)" "$PWD"; do
  if [ -n "$c" ] && [ -f "$c/canvas/__main__.py" ]; then P="$c"; break; fi
done
if [ -z "$P" ]; then echo "canvas: companion not found — standalone: run bash <pack>/install-global.sh, then bdd canvas; plugin: claude plugin install bdd@bdd" >&2; exit 1; fi
PYTHONPATH="$P${PYTHONPATH:+:$PYTHONPATH}" python3 -B -m canvas $ARGUMENTS
```

The block finds the companion in this order: the plugin root, the pack that `bdd pack` prints, the `bdd@bdd` install path in Claude Code's plugin record, and the current directory when it is a pack checkout.

This command never signs, approves or changes hop state. It refuses `approve`: a permission request of the managed session is answered in the canvas browser view, or by the human with `bdd canvas approve` in their own terminal. Hop edges, laws and approvals stay in the BDD terminal and dialog flow (USAGE.md §B30).

This is not a hop. Do not print the invariant block or an edge line unless a hop was already open.
