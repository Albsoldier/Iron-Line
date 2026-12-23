#!/usr/bin/env bash
# Runs launcher/tools/launcher_test.gd with a local web server for its manifests.
#   GODOT=/path/to/godot launcher/tools/run_launcher_test.sh <path to a IronLine.exe> [out dir]
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="$(realpath "${1:?a IronLine.exe (build/windows/IronLine.exe)}")"
dir="${2:-$(mktemp -d)}"
mkdir -p "$dir"
(cd "$dir" && exec python3 -m http.server 8870 --bind 127.0.0.1 > /dev/null 2>&1) &
srv=$!
sleep 1
# The version the build stamped into IronLine.exe: the game's (game/project.godot).
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$here/../game/project.godot" | head -1)"
"${GODOT:-godot}" --headless --path "$here" --script res://tools/launcher_test.gd -- --dir="$dir" --exe="$exe" --dev --expect-version="$version"
code=$?
kill "$srv" 2> /dev/null
exit $code
