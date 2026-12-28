#!/usr/bin/env python3
"""Fetches the Phase 23 environment assets from Poly Haven (all CC0 1.0, https://polyhaven.com).

    python3 tools/env/fetch_phase23.py

Same layout and naming as fetch_polyhaven.py (Phase 9 and 13):

  game/textures/env_hq/<set>_albedo.jpg, _normal.jpg, _arm.jpg     Windows (2K; 4K for HQ_4K)
  game/textures/env/<set>_albedo.jpg, _normal.jpg, _rough.jpg      browser (1K)
  game/models/props_hq/<model>/<model>.gltf (+ .bin, textures/)    Windows (full mesh, 1K maps)
  game/models/props_web/<model>/<model>.gltf (+ .bin, textures/)   browser (simplified)

The browser copies of the heavier models are simplified with glTF-Transform (MIT, npm
@gltf-transform/cli) afterwards, with the ratios in WEB_SIMPLIFY:
  npx @gltf-transform/cli simplify <in.gltf> <out.gltf> --ratio <r> --error 0.01
Windows copies listed in HQ_SIMPLIFY are simplified the same way (they are scanned
models of hundreds of thousands of triangles: too heavy to place several).

Files that are already there are kept (delete one to fetch it again). Needs network
access to api.polyhaven.com and dl.polyhaven.org.
"""
import json, os, sys, urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GAME = os.path.join(ROOT, "game")

# Ground layers: the Woodland Outpost's forest floor, then the Industrial District's
# streets and yards.
TEXTURES = [
    "forest_leaves_02",   # leaf litter patches
    "mud_forest",         # muddy ground along the roads and in hollows
    "road_damaged",       # cracked, patched asphalt on the streets
    "gravel_concrete",    # gravelly concrete at the yards' edges
]
# Major terrain layers fetched at 4K (colour and normal) for Windows.
HQ_4K = {"road_damaged"}  # (the forest floor stays 2K: the repository size budget)
# Models: the woods' floor, then the district's street furniture, then the
# Compound's military kit.
MODELS = [
    "fern_02", "dry_branches_medium_01", "dead_tree_trunk", "tree_stump_02",
    "utility_box_01", "utility_box_02", "metal_trash_can", "fire_hydrant", "security_light",
    "exterior_aircon_unit", "covered_car", "cement_bag", "rusted_wheel_rim_01",
    "industrial_caged_sconce", "ammo_box", "portable_generator", "portable_searchlight",
]
# Simplify ratios (glTF-Transform), browser and Windows.
WEB_SIMPLIFY = {
    "dead_tree_trunk": 0.04, "tree_stump_02": 0.06, "fire_hydrant": 0.06, "dry_branches_medium_01": 0.25,
    "exterior_aircon_unit": 0.25, "covered_car": 0.4, "rusted_wheel_rim_01": 0.3, "industrial_caged_sconce": 0.2,
    "portable_generator": 0.25, "portable_searchlight": 0.3, "metal_trash_can": 0.4,
}
HQ_SIMPLIFY = {"dead_tree_trunk": 0.25, "fire_hydrant": 0.25, "tree_stump_02": 0.4}


def get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "IronLine-asset-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=180) as r:
        return r.read()


def save(path: str, data: bytes) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def fetch_texture(name: str) -> None:
    files = json.loads(get("https://api.polyhaven.com/files/%s" % name))
    hq = "4k" if name in HQ_4K else "2k"
    plan = [
        ("env_hq", [("Diffuse", "albedo", hq), ("nor_gl", "normal", hq), ("arm", "arm", "2k")]),
        ("env", [("Diffuse", "albedo", "1k"), ("nor_gl", "normal", "1k"), ("Rough", "rough", "1k")]),
    ]
    for folder, maps in plan:
        for key, suffix, res in maps:
            out = os.path.join(GAME, "textures", folder, "%s_%s.jpg" % (name, suffix))
            if os.path.exists(out) and not (folder == "env_hq" and name in HQ_4K and suffix != "arm" and _width(out) < 4096):
                continue
            if key == "arm" and "arm" not in files:
                _make_arm(files, res, out)  # (some sets have separate AO and roughness maps)
            else:
                save(out, get(files[key][res]["jpg"]["url"]))
            print("  %s (%s)" % (os.path.relpath(out, ROOT), res))


def _make_arm(files: dict, res: str, out: str) -> None:
    """An ARM map (R ambient occlusion, G roughness, B metal = 0) from separate maps."""
    import io
    from PIL import Image
    rough = Image.open(io.BytesIO(get(files["Rough"][res]["jpg"]["url"]))).convert("L")
    ao = Image.open(io.BytesIO(get(files["AO"][res]["jpg"]["url"]))).convert("L") if "AO" in files else Image.new("L", rough.size, 255)
    metal = Image.new("L", rough.size, 0)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    Image.merge("RGB", (ao.resize(rough.size), rough, metal)).save(out, quality=90)


def _width(path: str) -> int:
    try:
        from PIL import Image
        return Image.open(path).size[0]
    except Exception:
        return 0


def fetch_model(name: str) -> None:
    files = json.loads(get("https://api.polyhaven.com/files/%s" % name))
    for folder in ["props_hq", "props_web"]:
        entry = files["gltf"]["1k"]["gltf"]
        base = os.path.join(GAME, "models", folder, name)
        gltf_path = os.path.join(base, "%s.gltf" % name)
        if os.path.exists(gltf_path):
            continue
        save(gltf_path, get(entry["url"]))
        for rel, inc in entry.get("include", {}).items():
            save(os.path.join(base, rel), get(inc["url"]))
        print("  %s" % os.path.relpath(gltf_path, ROOT))


def main() -> int:
    for t in TEXTURES + sorted(HQ_4K - set(TEXTURES)):
        print("texture %s" % t)
        fetch_texture(t)
    for m in MODELS:
        print("model %s" % m)
        fetch_model(m)
    return 0


if __name__ == "__main__":
    sys.exit(main())
