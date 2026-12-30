#!/usr/bin/env bash
# Keep the caller's index (including git commit --only).
set -eu
cd "$(dirname "$0")/.."
exec python3 -B tests/lib/discovery.py "$@"
