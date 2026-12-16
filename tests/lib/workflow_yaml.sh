#!/usr/bin/env bash
# t125: parse each GitHub workflow under ROOT as YAML, so a workflow that GitHub refuses cannot pass tests/lint.sh.
# usage: tests/lib/workflow_yaml.sh ROOT
# Prints `YAML    <file>:<line>: <message>` for each .github/workflows/*.yml or *.yaml that does not parse and exits 1;
# else prints nothing and exits 0. Parser: Ruby's Psych, else python3's yaml; with neither it prints one notice line
# and exits 0. Only bash builtins and the parser run, so it works with a bare PATH.
set -uo pipefail
root="${1:-.}"
files=()
for f in "$root"/.github/workflows/*.yml "$root"/.github/workflows/*.yaml; do
  [[ -f "$f" ]] && files+=("${f#"$root"/}")
done
[[ ${#files[@]} -gt 0 ]] || exit 0
cd "$root" || exit 1
if command -v ruby >/dev/null 2>&1 && ruby -ryaml -e 'exit 0' >/dev/null 2>&1; then
  ruby -ryaml - "${files[@]}" <<'RB'
bad = 0
ARGV.each do |f|
  begin
    Psych.parse_stream(File.read(f), filename: f)
  rescue Psych::SyntaxError => e
    puts "YAML    #{f}:#{e.line}: #{e.problem} (column #{e.column})"
    bad = 1
  rescue StandardError => e
    puts "YAML    #{f}:?: #{e.message}"
    bad = 1
  end
end
exit bad
RB
elif command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
  python3 - "${files[@]}" <<'PY'
import sys, yaml
bad = 0
for f in sys.argv[1:]:
    try:
        list(yaml.compose_all(open(f, encoding="utf-8")))
    except Exception as e:
        mark = getattr(e, "problem_mark", None)
        line = mark.line + 1 if mark is not None else "?"
        print(f"YAML    {f}:{line}: {getattr(e, 'problem', None) or e}")
        bad = 1
sys.exit(bad)
PY
else
  echo "YAML    no parser (ruby, or python3 with yaml) — .github/workflows/*.yml not parsed"
fi
