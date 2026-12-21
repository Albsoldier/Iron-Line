#!/usr/bin/env bash
# Verify and Repair tests (tools/repair_test.gd), in a scratch folder.
#   tools/run_repair_test.sh [work dir]
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(realpath -m "${1:-$(mktemp -d)}")"
rm -rf "$work"; mkdir -p "$work"
python3 "$here/tools/make_test_packages.py" "$work/packages" > /dev/null
"${GODOT:-godot}" --headless --path "$here" --script res://tools/repair_test.gd -- --dir="$work/packages" --work="$work/run"
