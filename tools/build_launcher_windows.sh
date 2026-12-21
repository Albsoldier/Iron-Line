#!/usr/bin/env bash
# Builds the Windows launcher: build/launcher/IronLineLauncher.exe + .pck
# (docs/PHASE_8_WINDOWS_RELEASE.md). Its own version is config/version in
# launcher/project.godot (separate from the game's; it changes only when the
# launcher changes).
#   GODOT=<godot 4.4.1> tools/build_launcher_windows.sh [release|debug]
# Online updates stay off unless IRON_LINE_MANIFEST_URL (https://...) and
# IRON_LINE_DOWNLOAD_HOSTS (comma-separated) are given for this build, and an Iron
# Line public key is in launcher/keys/manifest_public.pem. Neither exists yet.
set -euo pipefail
mode="${1:-release}"
here="$(cd "$(dirname "$0")/.." && pwd)"
proj="$here/launcher"
out="$here/build/launcher"
godot="${GODOT:-godot}"
url="${IRON_LINE_MANIFEST_URL:-}"
hosts="${IRON_LINE_DOWNLOAD_HOSTS:-}"
[[ -n "$url" && "$url" != https://* ]] && { echo "IRON_LINE_MANIFEST_URL must start with https://" >&2; exit 1; }
if grep -rlE -- "-----BEGIN (RSA |EC |ENCRYPTED )?PRIVATE KEY-----" "$proj" > /dev/null 2>&1; then
  echo "A PRIVATE key is inside launcher/. Remove it before building." >&2; exit 1
fi
if [[ -n "$url" && ! -f "$proj/keys/manifest_public.pem" ]]; then
  echo "WARNING: launcher/keys/manifest_public.pem is missing: this launcher will refuse every update." >&2
fi
mkdir -p "$out"
rm -f "$out/IronLineLauncher.exe" "$out/IronLineLauncher.pck"
cp "$proj/project.godot" "$out/.project.godot.bak"
restore() { cp "$out/.project.godot.bak" "$proj/project.godot"; rm -f "$out/.project.godot.bak"; }
trap restore EXIT
if [[ -n "$url" ]]; then
  sed -i.tmp "s|^manifest_url=.*|manifest_url=\"$url\"|" "$proj/project.godot"; rm -f "$proj/project.godot.tmp"
fi
if [[ -n "$hosts" ]]; then
  list="$(echo "$hosts" | sed 's/[[:space:]]//g; s/,/", "/g')"
  sed -i.tmp "s|^allowed_hosts=.*|allowed_hosts=PackedStringArray(\"$list\")|" "$proj/project.godot"; rm -f "$proj/project.godot.tmp"
fi
"$godot" --headless --path "$proj" --import > /dev/null 2>&1 || true
"$godot" --headless --path "$proj" "--export-$mode" "Windows Desktop" "$out/IronLineLauncher.exe"
test -f "$out/IronLineLauncher.exe" && test -f "$out/IronLineLauncher.pck"
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$proj/project.godot" | head -1)"
if command -v node > /dev/null && node -e "require('resedit'); require('pe-library')" 2> /dev/null; then
  node "$here/tools/set_exe_resources.cjs" "$out/IronLineLauncher.exe" "$proj/icon.ico" "$version" "Iron Line Launcher" IronLineLauncher
elif [[ "$mode" == release ]]; then
  echo "node with resedit and pe-library is needed to stamp IronLineLauncher.exe." >&2; exit 1
fi
ls -l "$out"
echo "Built $out/IronLineLauncher.exe and .pck, launcher $version ($mode)."
