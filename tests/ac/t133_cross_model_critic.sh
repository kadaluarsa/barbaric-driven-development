#!/usr/bin/env bash
# AC tests for 05b t133-cross-model-critic (frozen oracle, t89). With `- CRITIC_CROSS_MODEL: on` inside <EDIT> in
# the envelope (at HEAD or in the working tree: on wins), tests/critique.sh requires exactly one
# `critic: <host>/<model>` line above `## Brief`, the same in the commit that added the critic's rows, whose model
# family (the id up to its first `-`) is not the family of any builder of this GENERATE hop (.cascade/builders,
# tests/lib/builders.py). Without the setting it prints a NOTE and counts nothing new.
# A failing fixture has exactly one FAIL line, which carries its cause's text (spec Decision 5).
#   AC1  on; critic codex/gpt-5-codex; builder claude/claude-opus-5-5: exit 0, n/n, PASS with the critic and (family gpt)
#   AC1b on; builders claude + gemini, critic gpt: exit 0
#   AC2  on; critic of the builder's family: `critic family claude is a builder's family`
#   AC3  on; no critic: line (AC3b no host, AC3c two lines): `line is missing or malformed`
#   AC4  on; the line added with the answers (AC4b changed with the answers): `not in the rows commit`
#   AC5  on; no builder for this hop (AC5b only claude/unknown): `handover.sh`
#   AC6  on; critic model unknown: `has no model family`
#   AC7  on; builders of two families, critic of one: `critic family gpt is a builder's family`
#   AC8  on only in the working tree (AC8b on at HEAD, removed in the working tree), same family: exit 1
#   AC9  no setting, same family: exit 0, NOTE names critic and builders, no PASS/FAIL names family/builder/the model,
#        n as with no critic: line (C8: the NOTE is the only trace of the feature when off)
#   AC11 on; builders module raises on import: `builders cannot be read`
#   AC10 release 3.5.26 or later; USAGE.md names CRITIC_CROSS_MODEL, `critic:` and `codex exec`; CHANGELOG names t133
# v2, after the critic (C1–C10, codex/gpt-6.3-astra): exact cause texts and one FAIL (C8, C9); AC1b, AC3b, AC3c, AC4b,
# AC5b, AC8b, AC11 (C9, C10, C5); AC8 flipped: on wins in either place (C5); AC9 names no check (C8).
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR \
      CASCADE_ENVELOPE CASCADE_HOPSTATE CASCADE_GATE_HOP CASCADE_GATE_ROOT CASCADE_HUMAN BDD_MODEL BDD_HOOK_HOST
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# fixture <dir> <setting: on|wt|headonly|none> <critic lines at rows commit> <critic lines at answers: same|...> <builder>...
#   critic lines are separated by `;`. builder is host/model, `other:host/model` (another slice), or `broken` (the
#   builders module raises on import).
fixture() {
  local d="$1" setting="$2" crows="$3" cans="$4"; shift 4
  mkdir -p "$d/docs/cascade" "$d/tests" "$d/.cascade"
  cp -R "$ROOT/tests/lib" "$d/tests/lib"; cp "$ROOT/tests/critique.sh" "$d/tests/critique.sh"
  rm -rf "$d/tests/lib/__pycache__"
  printf 'CURRENT_HOP: GENERATE\nCURRENT_STAGE: 05b\nCURRENT_SLICE: fx\n' > "$d/docs/cascade/hop-state.md"
  env_file() {
    { echo '# Envelope'; echo; echo '<EDIT>'; [[ "$1" == on ]] && echo '- CRITIC_CROSS_MODEL: on'; echo '</EDIT>'; } \
      > "$d/docs/cascade/envelope.md"
  }
  case "$setting" in on|headonly) env_file on ;; *) env_file off ;; esac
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
    [[ -n "$crows" ]] && { tr ';' '\n' <<<"$crows"; echo; }
    echo '## Brief'; echo
    echo '| C# | severity | finding | evidence |'; echo '|---|---|---|---|'
    echo '| C1 | medium | the brief says X | `docs/cascade/05b-fx.md:3` |'; echo
    echo '## Spec'; echo
    echo '| C# | severity | finding | evidence |'; echo '|---|---|---|---|'
    echo '| C2 | high | the plan misses Y | `docs/cascade/05b-fx.md:12` |'
  } > "$d/docs/cascade/05b-fx-critique.md"
  ( cd "$d" && git init -q && git add -A && git commit -qm "open hop; raw critique" )
  local now b host model slug
  now="$(( $(date +%s) + 1 ))"
  : > "$d/.cascade/builders"
  for b in "$@"; do
    if [[ "$b" == broken ]]; then printf 'raise RuntimeError("broken builders")\n' > "$d/tests/lib/builders.py"; continue; fi
    slug=fx
    if [[ "$b" == other:* ]]; then b="${b#other:}"; slug=old; fi
    host="${b%%/*}"; model="${b#*/}"
    printf '%s\t%s\t%s\t%s\tGENERATE\t05b\t%s\tabc1234\thook\n' "$now" "$host" "$model" s1 "$slug" >> "$d/.cascade/builders"
  done
  if [[ "$cans" != same ]]; then
    python3 - "$d/docs/cascade/05b-fx-critique.md" "$cans" <<'PY2'
import sys
p, lines = sys.argv[1], sys.argv[2]
t = open(p, encoding="utf-8").read()
top, rest = t.split("## Brief", 1)
top = "\n".join(l for l in top.splitlines() if not l.startswith("critic:")).rstrip() + "\n\n"
new = "\n".join(lines.split(";")) + "\n\n" if lines else ""
open(p, "w", encoding="utf-8").write(top + new + "## Brief" + rest)
PY2
  fi
  {
    echo; echo '## Dispositions'; echo
    echo '| C# | DISPOSITION |'; echo '|---|---|'
    echo '| C1 | rejected the brief is deliberate |'
    echo '| C2 | fixed PLAN step 1 |'
  } >> "$d/docs/cascade/05b-fx-critique.md"
  ( cd "$d" && git add docs && git commit -qm answers )
  case "$setting" in wt) env_file on ;; headonly) env_file off ;; esac
  return 0
}
score() { ( cd "$1" && bash tests/critique.sh ) > "$TMP/out" 2>&1; echo $?; }
kn() { grep -oE '^CRITIQUE [0-9]+/[0-9]+' "$TMP/out" | head -1; }
nn() { kn | sed -E 's#.*/##'; }
show() { sed 's/^/    /' "$TMP/out"; }
# red <id> <rc> <text> <what>: exit 1, exactly one FAIL line, and it carries <text>.
red() {
  local ok=0 nf
  nf="$(grep -c '^FAIL' "$TMP/out")"
  [[ "$2" -ne 0 && "$nf" -eq 1 ]] && grep '^FAIL' "$TMP/out" | grep -qF -- "$3" && ok=1
  [[ "$ok" -eq 1 ]] || show
  t "$1" "$ok" "$4"
}

OPUS='claude/claude-opus-5-5'; GPT='codex/gpt-5-codex'; GEM='gemini/gemini-3-pro'

# AC1 — on, a critic of another family passes and is named.
fixture "$TMP/a1" on "critic: $GPT" same "$OPUS"
rc="$(score "$TMP/a1")"
ok=0
[[ "$rc" -eq 0 ]] && grep -qE '^CRITIQUE ([0-9]+)/\1$' "$TMP/out" \
  && grep -E '^PASS' "$TMP/out" | grep -F "$GPT" | grep -qF '(family gpt)' && ok=1
[[ "$ok" -eq 1 ]] || show
t AC1 "$ok" "on: critic $GPT, builder $OPUS: exit 0, n/n, a PASS line with the critic and (family gpt)"

# AC1b — on, two builder families, a critic of a third family passes.
fixture "$TMP/a1b" on "critic: $GPT" same "$OPUS" "$GEM"
rc="$(score "$TMP/a1b")"
ok=0; [[ "$rc" -eq 0 ]] && grep -E '^PASS' "$TMP/out" | grep -qF '(family gpt)' && ok=1
[[ "$ok" -eq 1 ]] || show
t AC1b "$ok" "on: builders claude and gemini, critic gpt: exit 0"

fixture "$TMP/a2" on "critic: claude/claude-sonnet-5-5" same "$OPUS"
red AC2 "$(score "$TMP/a2")" "critic family claude is a builder's family" "on: a critic of the builder's family fails"

fixture "$TMP/a3" on "" same "$OPUS"
red AC3 "$(score "$TMP/a3")" "line is missing or malformed" "on: no critic: line fails"
fixture "$TMP/a3b" on "critic: gpt-5" same "$OPUS"
red AC3b "$(score "$TMP/a3b")" "line is missing or malformed" "on: critic: with no host fails"
fixture "$TMP/a3c" on "critic: $GPT;critic: $GEM" same "$OPUS"
red AC3c "$(score "$TMP/a3c")" "line is missing or malformed" "on: two critic: lines fail"

fixture "$TMP/a4" on "" "critic: $GPT" "$OPUS"
red AC4 "$(score "$TMP/a4")" "not in the rows commit" "on: a critic: line added with the answers fails"
fixture "$TMP/a4b" on "critic: $GPT" "critic: $GEM" "$OPUS"
red AC4b "$(score "$TMP/a4b")" "not in the rows commit" "on: a critic: line changed with the answers fails"

fixture "$TMP/a5" on "critic: $GPT" same "other:$OPUS"
red AC5 "$(score "$TMP/a5")" "handover.sh" "on: no builder for this hop fails and names handover.sh"
fixture "$TMP/a5b" on "critic: $GPT" same "claude/unknown"
red AC5b "$(score "$TMP/a5b")" "handover.sh" "on: only a builder of no family fails and names handover.sh"

fixture "$TMP/a6" on "critic: codex/unknown" same "$OPUS"
red AC6 "$(score "$TMP/a6")" "has no model family" "on: a critic of model unknown fails"

fixture "$TMP/a7" on "critic: $GPT" same "$OPUS" "$GPT"
red AC7 "$(score "$TMP/a7")" "critic family gpt is a builder's family" "on: a critic of any builder's family fails"

fixture "$TMP/a8" wt "critic: claude/claude-sonnet-5-5" same "$OPUS"
red AC8 "$(score "$TMP/a8")" "critic family claude is a builder's family" "on only in the working tree: on wins"
fixture "$TMP/a8b" headonly "critic: claude/claude-sonnet-5-5" same "$OPUS"
red AC8b "$(score "$TMP/a8b")" "critic family claude is a builder's family" "on at HEAD, removed in the working tree: still on"

fixture "$TMP/a11" on "critic: $GPT" same "$OPUS" broken
red AC11 "$(score "$TMP/a11")" "builders cannot be read" "on: a builders module that raises fails closed"

# AC9 — no setting: a NOTE, never a new check.
fixture "$TMP/base" none "" same "$OPUS"
score "$TMP/base" >/dev/null; base_n="$(nn)"
fixture "$TMP/a9" none "critic: claude/claude-sonnet-5-5" same "$OPUS"
rc="$(score "$TMP/a9")"
ok=0; [[ "$rc" -eq 0 && -n "$base_n" && "$(nn)" == "$base_n" ]] && ok=1
[[ "$ok" -eq 1 ]] || { echo "  baseline n: $base_n"; show; }
t AC9 "$ok" "no setting: exit 0, n as with no critic: line ($base_n)"
ok=0
grep -E '^NOTE' "$TMP/out" | grep -F 'claude/claude-sonnet-5-5' | grep -qF "$OPUS" \
  && ! grep -E '^(PASS|FAIL)' "$TMP/out" | grep -qiE 'family|builder|claude-sonnet-5-5' && ok=1
[[ "$ok" -eq 1 ]] || show
t AC9b "$ok" "no setting: a NOTE line names the critic and the builders; no PASS/FAIL line names them"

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
