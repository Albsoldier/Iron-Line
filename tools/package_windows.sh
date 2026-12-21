#!/usr/bin/env bash
# Packages a built Windows release (docs/PHASE_8_WINDOWS_RELEASE.md). Run after
# tools/build_windows.sh and tools/build_launcher_windows.sh.
#   GODOT=<godot 4.4.1> tools/package_windows.sh [--base-url=https://<downloads host>/iron-line/windows/stable]
# Makes, in build/release/:
#   IronLine-<v>-windows/                the portable folder: game, launcher, manifest,
#                                        guides, credits, licences
#   IronLine-<v>-windows.zip             that folder, zipped: what players download
#   IronLine-<v>-windows-x86_64.zip      the update package (IronLine.exe, .pck,
#                                        README.txt in one folder): what the launcher
#                                        installs, and what Repair also accepts
#   manifest.json                        version manifest: version, update package
#                                        (size, SHA-256, URL if --base-url), game files
#   SHA256SUMS, RELEASE_NOTES.txt
# Nothing is uploaded or signed here.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
godot="${GODOT:-godot}"
base_url=""
for a in "$@"; do
  case "$a" in
    --base-url=*) base_url="${a#--base-url=}";;
    *) echo "unknown argument: $a" >&2; exit 2;;
  esac
done
[[ -n "$base_url" && "$base_url" != https://* ]] && { echo "--base-url must start with https://" >&2; exit 2; }
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$here/game/project.godot" | head -1)"
launcher_version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$here/launcher/project.godot" | head -1)"
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || { echo "bad game version: $version" >&2; exit 1; }
win="$here/build/windows"; lau="$here/build/launcher"; out="$here/build/release"
for f in "$win/IronLine.exe" "$win/IronLine.pck" "$lau/IronLineLauncher.exe" "$lau/IronLineLauncher.pck"; do
  test -f "$f" || { echo "missing $f: build it first" >&2; exit 1; }
done
# The .exe must say the version being packaged (the launcher reads it).
stamped="$(python3 - "$win/IronLine.exe" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
i = d.find(bytes([0xBD, 0x04, 0xEF, 0xFE]))
ms, ls = struct.unpack_from('<II', d, i + 8) if i >= 0 else (0, 0)
print("%d.%d.%d" % (ms >> 16, ms & 0xFFFF, ls >> 16) if i >= 0 else "")
PY
)"
[[ "$stamped" == "$version" ]] || { echo "IronLine.exe says version '$stamped', not $version: rebuild with tools/build_windows.sh" >&2; exit 1; }

portable="IronLine-${version}-windows"
update="IronLine-${version}-windows-x86_64"
rm -rf "$out"; mkdir -p "$out/$portable/LICENSES" "$out/stage/$update"
crlf() { sed -e "s/{VERSION}/$version/g" -e 's/$/\r/' "$1" > "$2"; }

# The update package first (its hash goes in the manifest).
cp "$win/IronLine.exe" "$win/IronLine.pck" "$out/stage/$update/"
crlf "$here/release/README.txt" "$out/stage/$update/README.txt"
touch -d "2026-01-01 00:00:00" "$out/stage/$update" "$out/stage/$update"/*
(cd "$out/stage" && zip -X -r -9 -q "../$update.zip" "$update")

python3 - "$out" "$version" "$update" "$base_url" "$win" > "$out/manifest.json" <<'PY'
import hashlib, json, os, sys, datetime
out, version, update, base, win = sys.argv[1:6]
def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()
z = os.path.join(out, update + '.zip')
# The notes for the launcher: without the title, wrapped lines joined.
raw = open(os.path.join(os.path.dirname(os.path.dirname(out)), 'release', 'RELEASE_NOTES.txt')).read().replace('{VERSION}', version)
lines = []
for line in raw.splitlines()[3:]:
    if line.startswith('  ') and lines and lines[-1] != '':
        lines[-1] += ' ' + line.strip()
    else:
        lines.append(line.rstrip())
notes = '\n'.join(lines).strip()
m = {
  "schema": 1, "product": "iron-line", "channel": "stable", "platform": "windows-x86_64",
  "version": version, "released": datetime.date.today().isoformat(), "min_launcher": "0.1.0",
  "notes": notes,
  "package": {"url": (base.rstrip('/') + '/%s/%s.zip' % (version, update)) if base else "",
              "size": os.path.getsize(z), "sha256": sha(z)},
  "files": [{"path": n, "size": os.path.getsize(os.path.join(win, n)), "sha256": sha(os.path.join(win, n))}
            for n in ("IronLine.exe", "IronLine.pck")],
}
print(json.dumps(m, indent=2))
PY

# The portable folder.
cp "$win/IronLine.exe" "$win/IronLine.pck" "$lau/IronLineLauncher.exe" "$lau/IronLineLauncher.pck" "$out/$portable/"
cp "$out/manifest.json" "$out/$portable/manifest.json"
for t in README INSTALL LAN_GUIDE RELEASE_NOTES; do crlf "$here/release/$t.txt" "$out/$portable/$t.txt"; done
cp "$here/CREDITS.md" "$out/$portable/CREDITS.md"
"$godot" --headless --script "$here/tools/godot_licenses.gd" -- "$out/$portable/LICENSES" > /dev/null 2>&1
test -s "$out/$portable/LICENSES/GODOT_LICENSE.txt"
crlf "$here/release/RELEASE_NOTES.txt" "$out/RELEASE_NOTES.txt"
find "$out/$portable" -exec touch -d "2026-01-01 00:00:00" {} +
(cd "$out" && zip -X -r -9 -q "$portable.zip" "$portable")
rm -rf "$out/stage"

# Checks: the ZIPs are intact, hold only what they should, and match the manifest.
unzip -t -q "$out/$portable.zip" > /dev/null
unzip -t -q "$out/$update.zip" > /dev/null
python3 - "$out" "$portable" "$update" <<'PY'
import hashlib, json, sys, zipfile, os
out, portable, update = sys.argv[1:4]
m = json.load(open(os.path.join(out, 'manifest.json')))
want_update = {update + '/', update + '/IronLine.exe', update + '/IronLine.pck', update + '/README.txt'}
got = set(zipfile.ZipFile(os.path.join(out, update + '.zip')).namelist())
assert got == want_update, ('update package contents', got ^ want_update)
names = set(zipfile.ZipFile(os.path.join(out, portable + '.zip')).namelist())
allowed = {portable + '/' + n for n in ['', 'IronLine.exe', 'IronLine.pck', 'IronLineLauncher.exe', 'IronLineLauncher.pck',
           'manifest.json', 'README.txt', 'INSTALL.txt', 'LAN_GUIDE.txt', 'RELEASE_NOTES.txt', 'CREDITS.md',
           'LICENSES/', 'LICENSES/GODOT_LICENSE.txt', 'LICENSES/GODOT_THIRD_PARTY_NOTICES.txt']}
assert names == allowed, ('portable contents', names ^ allowed)
zp = zipfile.ZipFile(os.path.join(out, portable + '.zip'))
for f in m['files']:
    data = zp.read(portable + '/' + f['path'])
    assert len(data) == f['size'] and hashlib.sha256(data).hexdigest() == f['sha256'], f['path']
z = os.path.join(out, update + '.zip')
assert os.path.getsize(z) == m['package']['size'] and hashlib.sha256(open(z, 'rb').read()).hexdigest() == m['package']['sha256']
print('package checks: ok')
PY
(cd "$out" && sha256sum "$portable.zip" "$update.zip" manifest.json > SHA256SUMS)
echo "Iron Line $version (launcher $launcher_version) packaged in $out:"
ls -l "$out"
cat "$out/SHA256SUMS"
