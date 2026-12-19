#!/usr/bin/env bash
# AC tests for 05b t133-cross-model-critic (frozen oracle, t89). With a signed `- CRITIC_CROSS_MODEL: on` inside
# <EDIT> in the envelope, tests/critique.sh requires a `critic: <host>/<model>` line, committed with the critic's
# rows, whose model family (the id up to its first `-`) is not the family of any builder of this GENERATE hop
# (.cascade/builders, tests/lib/builders.py). Without the signed line it prints a NOTE and counts nothing new.
#   AC1  on; critic codex/gpt-5-codex; builder claude/claude-opus-5-5: exit 0, n/n, PASS names the critic and `gpt`
#   AC2  on; critic of the builder's family: exit 1, FAIL names `claude`
#   AC3  on; no critic: line: exit 1, FAIL names `critic:`
#   AC4  on; the critic: line is added with the answers, not with the rows: exit 1
#   AC5  on; no builder for this hop: exit 1, FAIL names handover.sh
#   AC6  on; critic model unknown: exit 1
#   AC7  on; builders of two families, critic of one of them: exit 1
#   AC8  setting in the working tree only: exit 0, NOTE, k/n as with no setting
#   AC9  no setting, same family: exit 0, NOTE names critic and builders, n as with no critic: line
#   AC10 release 3.5.26 or later; USAGE.md names CRITIC_CROSS_MODEL, `critic:` and `codex exec`; CHANGELOG names t133
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_GATE_HOP CASCADE_GATE_ROOT CASCADE_HUMAN BDD_MODEL BDD_HOOK_HOST
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# fixture <dir> <setting: on|wt|none> <critic line or ''> <critic-when: rows|answers> <builder>...
#   builder is host/model, or `other:host/model` for a line recorded for another slice.
fixture() {
  local d="$1" setting="$2" critic="$3" when="$4"; shift 4
  mkdir -p "$d/docs/cascade" "$d/tests" "$d/.cascade"
  cp -R "$ROOT/tests/lib" "$d/tests/lib"; cp "$ROOT/tests/critique.sh" "$d/tests/critique.sh"
  rm -rf "$d/tests/lib/__pycache__"
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: fx\n' > "$d/docs/cascade/hop-state.md"
  {
    echo '# Envelope'; echo
    echo '<EDIT>'
    [[ "$setting" == on ]] && echo '- CRITIC_CROSS_MODEL: on'
    echo '</EDIT>'
  } > "$d/docs/cascade/envelope.md"
  {
    echo '# Stage 05b — fx — SPEC'; echo
    echo '## Before vs after'; echo
    echo '```mermaid'; echo 'flowchart TD'; echo '  A --> B'; echo '```'; echo
    echo '```mermaid'; echo 'flowchart TD'; echo '  A --> C --> B'; echo '```'; echo
    echo '## Benefits and trade-offs'; echo
    echo '| | gain | cost |'; echo '|---|---|---|'; echo '| x | a | b |'; echo
    echo '## PLAN'; echo; echo '1. build it'
  } > "$d/docs/cascade/05b-fx.md"
  {
    echo '# Critique — 05b fx'; echo
    [[ -n "$critic" && "$when" == rows ]] && { echo "$critic"; echo; }
    echo '## Brief'; echo
    echo '| C# | severity | finding | evidence |'; echo '|---|---|---|---|'
    echo '| C1 | medium | the brief says X | `docs/cascade/05b-fx.md:3` |'; echo
    echo '## Spec'; echo
    echo '| C# | severity | finding | evidence |'; echo '|---|---|---|---|'
    echo '| C2 | high | the plan misses Y | `docs/cascade/05b-fx.md:12` |'
  } > "$d/docs/cascade/05b-fx-critique.md"
  ( cd "$d" && git init -q && git add -A && git commit -qm "open hop; raw critique" )
  local now; now="$(( $(date +%s) + 1 ))"
  local b host model slug
  : > "$d/.cascade/builders"
  for b in "$@"; do
    slug=fx
    if [[ "$b" == other:* ]]; then b="${b#other:}"; slug=old; fi
    host="${b%%/*}"; model="${b#*/}"
    printf '%s\t%s\t%s\t%s\tGENERATE\t05b\t%s\tabc1234\thook\n' "$now" "$host" "$model" s1 "$slug" >> "$d/.cascade/builders"
  done
  if [[ -n "$critic" && "$when" == answers ]]; then
    python3 - "$d/docs/cascade/05b-fx-critique.md" "$critic" <<'PY'
import sys
p, line = sys.argv[1], sys.argv[2]
t = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(t.replace("## Brief", line + "\n\n## Brief", 1))
PY
  fi
  {
    echo; echo '## Dispositions'; echo
    echo '| C# | DISPOSITION |'; echo '|---|---|'
    echo '| C1 | rejected the brief is deliberate |'
    echo '| C2 | fixed PLAN step 1 |'
  } >> "$d/docs/cascade/05b-fx-critique.md"
  ( cd "$d" && git add docs && git commit -qm answers )
  if [[ "$setting" == wt ]]; then
    printf '# Envelope\n\n<EDIT>\n- CRITIC_CROSS_MODEL: on\n</EDIT>\n' > "$d/docs/cascade/envelope.md"
  fi
  return 0
}
score() { ( cd "$1" && bash tests/critique.sh ) > "$TMP/out" 2>&1; echo $?; }
kn() { grep -oE '^CRITIQUE [0-9]+/[0-9]+' "$TMP/out" | head -1; }
nn() { kn | sed -E 's#.*/##'; }
show() { sed 's/^/    /' "$TMP/out"; }

OPUS='claude/claude-opus-5-5'; GPT='codex/gpt-5-codex'

# AC1 — on, a critic of another family passes and is named.
fixture "$TMP/a1" on "critic: $GPT" rows "$OPUS"
rc="$(score "$TMP/a1")"
ok=0
[[ "$rc" -eq 0 ]] && grep -qE '^CRITIQUE ([0-9]+)/\1$' "$TMP/out" \
  && grep -E '^PASS' "$TMP/out" | grep -F "$GPT" | grep -qw gpt && ok=1
[[ "$ok" -eq 1 ]] || show
t AC1 "$ok" "on: critic $GPT, builder $OPUS: exit 0, n/n, a PASS line names the critic and family gpt"

# AC2 — on, the builder's own family fails.
fixture "$TMP/a2" on "critic: claude/claude-sonnet-5-5" rows "$OPUS"
rc="$(score "$TMP/a2")"
ok=0; [[ "$rc" -ne 0 ]] && grep -E '^FAIL' "$TMP/out" | grep -qw claude && ok=1
[[ "$ok" -eq 1 ]] || show
t AC2 "$ok" "on: critic of the builder's family fails and names family claude"

# AC3 — on, no critic: line.
fixture "$TMP/a3" on "" rows "$OPUS"
rc="$(score "$TMP/a3")"
ok=0; [[ "$rc" -ne 0 ]] && grep -E '^FAIL' "$TMP/out" | grep -qF 'critic:' && ok=1
[[ "$ok" -eq 1 ]] || show
t AC3 "$ok" "on: no critic: line fails and names critic:"

# AC4 — on, the critic: line arrives with the answers, not with the rows.
fixture "$TMP/a4" on "critic: $GPT" answers "$OPUS"
rc="$(score "$TMP/a4")"
ok=0; [[ "$rc" -ne 0 ]] && grep -q '^FAIL' "$TMP/out" && ok=1
[[ "$ok" -eq 1 ]] || show
t AC4 "$ok" "on: a critic: line not in the rows commit fails"

# AC5 — on, no builder recorded for this hop.
fixture "$TMP/a5" on "critic: $GPT" rows "other:$OPUS"
rc="$(score "$TMP/a5")"
ok=0; [[ "$rc" -ne 0 ]] && grep -E '^FAIL' "$TMP/out" | grep -qF 'handover.sh' && ok=1
[[ "$ok" -eq 1 ]] || show
t AC5 "$ok" "on: no builder for this hop fails and names handover.sh"

# AC6 — on, the critic's model is unknown.
fixture "$TMP/a6" on "critic: codex/unknown" rows "$OPUS"
rc="$(score "$TMP/a6")"
ok=0; [[ "$rc" -ne 0 ]] && grep -q '^FAIL' "$TMP/out" && ok=1
[[ "$ok" -eq 1 ]] || show
t AC6 "$ok" "on: critic model unknown fails"

# AC7 — on, two builders of two families; the critic shares one of them.
fixture "$TMP/a7" on "critic: $GPT" rows "$OPUS" "$GPT"
rc="$(score "$TMP/a7")"
ok=0; [[ "$rc" -ne 0 ]] && grep -q '^FAIL' "$TMP/out" && ok=1
[[ "$ok" -eq 1 ]] || show
t AC7 "$ok" "on: a critic of any builder's family fails"

# Baseline: no setting, no critic line.
fixture "$TMP/base" none "" rows "$OPUS"
score "$TMP/base" >/dev/null; base_kn="$(kn)"; base_n="$(nn)"

# AC8 — the setting only in the working tree is not signed: off.
fixture "$TMP/a8" wt "critic: claude/claude-sonnet-5-5" rows "$OPUS"
rc="$(score "$TMP/a8")"
ok=0; [[ "$rc" -eq 0 && -n "$base_kn" && "$(kn)" == "$base_kn" ]] && ok=1
[[ "$ok" -eq 1 ]] || { echo "  baseline: $base_kn"; show; }
t AC8 "$ok" "setting in the working tree only: exit 0, k/n as with no setting ($base_kn)"
ok=0; grep -q '^NOTE' "$TMP/out" && ok=1
t AC8b "$ok" "setting in the working tree only: a NOTE line"

# AC9 — no setting: a NOTE, never a new check.
fixture "$TMP/a9" none "critic: claude/claude-sonnet-5-5" rows "$OPUS"
rc="$(score "$TMP/a9")"
ok=0; [[ "$rc" -eq 0 && -n "$base_n" && "$(nn)" == "$base_n" ]] && ok=1
[[ "$ok" -eq 1 ]] || { echo "  baseline n: $base_n"; show; }
t AC9 "$ok" "no setting: exit 0, n as with no critic: line ($base_n)"
ok=0; grep -E '^NOTE' "$TMP/out" | grep -F 'claude/claude-sonnet-5-5' | grep -qF "$OPUS" && ok=1
[[ "$ok" -eq 1 ]] || show
t AC9b "$ok" "no setting: the NOTE line names the critic and the builders"

# AC10 — release and docs.
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
newer() { python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,26] else 1)' "$1" 2>/dev/null; }
ok=1; newer "$ver" || ok=0
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qF "\"$ver\"" "$ROOT/$m" || ok=0
done
grep -qF "**$ver**" "$ROOT/README.md" || ok=0
t AC10 "$ok" "release $ver >= 3.5.26 in VERSION, the three manifests and README"
ok=0
grep -qF 'CRITIC_CROSS_MODEL' "$ROOT/USAGE.md" && grep -qF 'critic:' "$ROOT/USAGE.md" \
  && grep -qF 'codex exec' "$ROOT/USAGE.md" && grep -q 't133' "$ROOT/CHANGELOG.md" && ok=1
t AC10b "$ok" "USAGE.md names CRITIC_CROSS_MODEL, critic: and codex exec; CHANGELOG.md names t133"

exit "$fail"
