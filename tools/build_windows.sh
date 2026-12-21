#!/usr/bin/env bash
# Builds the Windows game: build/windows/IronLine.exe + IronLine.pck
# (docs/PHASE_8_WINDOWS_RELEASE.md). The game's version (config/version in
# game/project.godot) and icon are written into IronLine.exe, where the launcher
# reads the installed version.
#   GODOT=<godot 4.4.1> tools/build_windows.sh [release|debug]
# Needs Godot 4.4.1 with its export templates, and for the version stamp node with
# resedit@2.0.3 and pe-library@1.0.1 on NODE_PATH. Without them the build still
# works, but IronLine.exe keeps Godot's own version details (the launcher then shows
# "unknown version"), so a release build refuses to go on.
set -euo pipefail
mode="${1:-release}"
here="$(cd "$(dirname "$0")/.." && pwd)"
game="$here/game"
out="$here/build/windows"
godot="${GODOT:-godot}"
mkdir -p "$out"
rm -f "$out/IronLine.exe" "$out/IronLine.pck"
"$godot" --headless --path "$game" --import > /dev/null 2>&1 || true
"$godot" --headless --path "$game" "--export-$mode" "Windows Desktop" "$out/IronLine.exe"
test -f "$out/IronLine.exe"
test -f "$out/IronLine.pck"
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$game/project.godot" | head -1)"
if command -v node > /dev/null && node -e "require('resedit'); require('pe-library')" 2> /dev/null; then
  node "$here/tools/set_exe_resources.cjs" "$out/IronLine.exe" "$game/icon.ico" "$version" "Iron Line" IronLine
elif [[ "$mode" == release ]]; then
  echo "node with resedit and pe-library is needed to stamp version $version into IronLine.exe." >&2
  echo "  npm install resedit@2.0.3 pe-library@1.0.1   (then set NODE_PATH to its node_modules)" >&2
  exit 1
else
  echo "Note: IronLine.exe keeps Godot's version details (no resedit)."
fi
ls -l "$out"
echo "Built $out/IronLine.exe and IronLine.pck, version $version ($mode). Ship both files in the same folder."
