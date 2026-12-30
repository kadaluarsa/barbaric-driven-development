#!/usr/bin/env bash
# T149. Read-only validator runtime telemetry report.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 -B "$ROOT/tests/lib/telemetry.py" report "$ROOT" "$@"
