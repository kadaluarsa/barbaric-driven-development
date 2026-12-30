#!/usr/bin/env bash
# T151 shadow validation CLI: predict, compare, promote, report, selector-version, verify-committed.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 -B "$ROOT/tests/lib/shadow_val.py" "$@"
