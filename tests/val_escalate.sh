#!/usr/bin/env bash
# T152 advisory automatic escalation to full validation.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 -B "$ROOT/tests/lib/val_escalate.py" "$@"
