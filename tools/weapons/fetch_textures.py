#!/usr/bin/env python3
"""Fetches the weapon materials' micro-detail textures from Poly Haven (CC0 1.0).

    python3 tools/weapons/fetch_textures.py

From "Blue Metal Plate" (scratched painted steel sheet,
https://polyhaven.com/a/blue_metal_plate) only its normal and roughness maps are used:
the scratches and fine wear. Its blue colour isn't used; each weapon finish sets its
own colour (game/scripts/weapons/weapon_materials.gd).

The two maps are packed into one texture, so the shader reads one texture per plane:
red and green are the normal's X and Y (OpenGL convention; the shader rebuilds Z),
blue is the roughness.

  game/assets/weapons/textures_hq/scratched_paint_packed.jpg   Windows, 2K
  game/assets/weapons/textures/scratched_paint_packed.jpg      browser, 1K

Files already there are kept. Needs network access to api.polyhaven.com and
dl.polyhaven.org, and Pillow.
"""
import json, os, sys, urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = {"textures_hq": "2k", "textures": "1k"}
MAPS = {"nor_gl": "normal", "Rough": "rough"}


def get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "IronLine-asset-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def main() -> int:
    import io
    from PIL import Image
    files = None
    for folder, res in OUT.items():
        out = os.path.join(ROOT, "game", "assets", "weapons", folder, "scratched_paint_packed.jpg")
        if os.path.exists(out):
            continue
        if files is None:
            files = json.loads(get("https://api.polyhaven.com/files/blue_metal_plate"))
        maps = {}
        for key, name in MAPS.items():
            maps[name] = Image.open(io.BytesIO(get(files[key][res]["jpg"]["url"])))
        nr, ng, _ = maps["normal"].convert("RGB").split()
        rough = maps["rough"].convert("L").resize(maps["normal"].size)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        Image.merge("RGB", (nr, ng, rough)).save(out, quality=92)
        print(os.path.relpath(out, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
