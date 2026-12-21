#!/usr/bin/env python3
"""Release checks on a packaged Windows build (docs/PHASE_8_WINDOWS_RELEASE.md):
   python3 tools/release_check.py build/release/IronLine-<v>-windows
- lists the files inside IronLine.pck and IronLineLauncher.pck (Godot 4 PCK format)
  and refuses test scripts, development tools, server code, credentials and keys;
- refuses private keys, .env files and Cloudflare/Worker addresses anywhere in the
  portable folder;
- checks the game's user-data folder name (saves live outside the game folder)."""
import os, re, struct, sys

def pck_files(path):
    with open(path, 'rb') as f:
        d = f.read()
    assert d[:4] == b'GDPC', path + ': not a Godot PCK'
    fmt, major, minor, patch, flags, files_base = struct.unpack_from('<IIIIIQ', d, 4)
    if fmt >= 3:
        dir_off = struct.unpack_from('<Q', d, 4 + 4 * 5 + 8)[0]
        pos = dir_off
    else:
        pos = 4 + 4 * 5 + 8 + 16 * 4
    count = struct.unpack_from('<I', d, pos)[0]; pos += 4
    names = []
    for _ in range(count):
        n = struct.unpack_from('<I', d, pos)[0]; pos += 4
        names.append(d[pos:pos + n].rstrip(b'\0').decode('utf-8')); pos += n
        pos += 8 + 8 + 16 + 4
    return names, d

problems = []
folder = sys.argv[1]
BAD_IN_PCK = [r'^res://tools/', r'^tools/', r'export_credentials', r'^res://server/', r'\.env$', r'\.pem$', r'node_modules', r'\.git/']
for pck in ['IronLine.pck', 'IronLineLauncher.pck']:
    names, data = pck_files(os.path.join(folder, pck))
    for n in names:
        if any(re.search(p, n) for p in BAD_IN_PCK):
            problems.append('%s holds %s' % (pck, n))
    scripts = [n for n in names if n.endswith(('.gd', '.gdc'))]
    print('%s: %d files, %d scripts, no tools/ or secrets: %s' % (pck, len(names), len(scripts), not any(p.startswith(pck) for p in problems)))
    if pck == 'IronLine.pck':
        m = re.search(rb'config/custom_user_dir_name="([^"]*)"', data)
        if m and m.group(1) != b'IronLine':
            problems.append('user data folder is %r, expected IronLine' % m.group(1))
for root, _, files in os.walk(folder):
    for fn in files:
        p = os.path.join(root, fn)
        with open(p, 'rb') as f:
            b = f.read()
        # A real key: the header followed by base64 key data (the engine itself holds
        # the bare header strings, from its TLS library, which is fine).
        if re.search(rb'-----BEGIN (RSA |EC |ENCRYPTED )?PRIVATE KEY-----\r?\n[A-Za-z0-9+/=]{60,}', b):
            problems.append('private key in ' + p)
        if re.search(rb'[a-z0-9-]+\.workers\.dev', b):
            problems.append('a Worker address in ' + p)
        if fn.startswith('.') or fn.endswith(('.gd', '.tscn', '.import', '.cfg')):
            problems.append('source or hidden file ' + p)
if problems:
    print('RELEASE CHECK FAILED'); [print('  ' + p) for p in problems]; sys.exit(1)
print('release check: ok')
