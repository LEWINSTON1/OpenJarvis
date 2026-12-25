#!/usr/bin/env bash
# Runs the full automated test suite headless.
#   GODOT=/path/to/godot tests/run_tests.sh [--filter=text]
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
# Make sure imports (translations, icons) and the class cache exist.
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . res://tests/test_runner.tscn -- "$@"
