#!/usr/bin/env bash
# T150: read-only dependency-aware test selection for enforcement checks and REGRESS: lines.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 -B "$ROOT/tests/lib/test_select.py" "$ROOT" "$@"
