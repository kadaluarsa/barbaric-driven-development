#!/usr/bin/env bash
# t141 — the code index: what a code at a hop edge means, and the line that defines it (USAGE.md §B41).
#   bash tests/codes.sh D1 I14 T80        one `CODE<TAB>meaning<TAB>path:line` line per code; exit 1 if one is unknown
#   bash tests/codes.sh --annotate        stdin to stdout, each code's first use explained (--short: meaning only)
#   bash tests/codes.sh --check [file…]   the codes in the files (stdin when none) that do not resolve; exit 1 if any
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CODES_ROOT="${CODES_ROOT:-$ROOT}" exec python3 -B "$ROOT/tests/lib/codes.py" "$@"
