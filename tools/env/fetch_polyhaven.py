#!/usr/bin/env python3
"""Fetches the Phase 13 map assets from Poly Haven (all CC0 1.0, https://polyhaven.com).

    python3 tools/env/fetch_polyhaven.py

Windows (primary) gets 2K maps with ARM (ambient occlusion, roughness, metal) and the
models at full detail; the browser (secondary) gets 1K maps with a roughness map and
the models simplified (WEB_SIMPLIFY below). The models are small props, so
both use their 1K textures. Same naming as Phase 9:

  game/textures/env_hq/<set>_albedo.jpg, _normal.jpg, _arm.jpg     Windows
  game/textures/env/<set>_albedo.jpg, _normal.jpg, _rough.jpg      browser
  game/models/props_hq/<model>/<model>.gltf (+ .bin, textures/)    Windows (full mesh)
  game/models/props_web/<model>/<model>.gltf (+ .bin, textures/)   browser (simplified)

The browser copies are then simplified with glTF-Transform (MIT, npm
@gltf-transform/cli), as the Phase 9 nature models were:
  npx @gltf-transform/cli simplify <in.gltf> <out.gltf> --ratio <r> --error 0.01
with the ratios in WEB_SIMPLIFY (to about 2,000 to 5,000 triangles each).

The export presets keep each platform's copies out of the other's export. Files that
are already there are kept. Needs python3 and network access to api.polyhaven.com and
dl.polyhaven.org.
"""
import json, os, sys, urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GAME = os.path.join(ROOT, "game")

# Texture sets: Industrial District, then Woodland Outpost.
TEXTURES = [
    "asphalt_02",               # streets
    "concrete_floor_worn_001",  # yards and floors
    "factory_brick",            # warehouse walls
    "box_profile_metal_sheet",  # cladding, roller doors
    "metal_plate",              # loading docks, walkways
    "forest_ground_04",         # the forest floor
    "brown_mud_leaves_01",      # dirt roads
    "weathered_planks",         # wooden buildings, towers, palisade
    "pine_bark",                # tree trunks
]
# Models (small enough to place several): industrial props, then woodland ones.
MODELS = [
    "street_lamp_02", "concrete_road_barrier_02", "barrel_03", "old_tyre", "propane_tank",
    "rock_moss_set_01", "rock_moss_set_02", "tree_stump_01",
]


# glTF-Transform simplify ratios for the browser copies (models not listed are kept).
WEB_SIMPLIFY = {
    "rock_moss_set_01": 0.05, "rock_moss_set_02": 0.05, "tree_stump_01": 0.07,
    "street_lamp_02": 0.15, "concrete_road_barrier_02": 0.1, "propane_tank": 0.4,
}


def get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "IronLine-asset-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def save(path: str, data: bytes) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def fetch_texture(name: str) -> None:
    files = json.loads(get("https://api.polyhaven.com/files/%s" % name))
    plan = [
        ("env_hq", "2k", [("Diffuse", "albedo"), ("nor_gl", "normal"), ("arm", "arm")]),
        ("env", "1k", [("Diffuse", "albedo"), ("nor_gl", "normal"), ("Rough", "rough")]),
    ]
    for folder, res, maps in plan:
        for key, suffix in maps:
            out = os.path.join(GAME, "textures", folder, "%s_%s.jpg" % (name, suffix))
            if os.path.exists(out):
                continue
            url = files[key][res]["jpg"]["url"]
            save(out, get(url))
            print("  %s" % os.path.relpath(out, ROOT))


def fetch_model(name: str) -> None:
    files = json.loads(get("https://api.polyhaven.com/files/%s" % name))
    for folder, res in [("props_hq", "1k"), ("props_web", "1k")]:
        entry = files["gltf"][res]["gltf"]
        base = os.path.join(GAME, "models", folder, name)
        gltf_path = os.path.join(base, "%s.gltf" % name)
        if os.path.exists(gltf_path):
            continue
        save(gltf_path, get(entry["url"]))
        for rel, inc in entry.get("include", {}).items():
            save(os.path.join(base, rel), get(inc["url"]))
        print("  %s" % os.path.relpath(gltf_path, ROOT))


def main() -> int:
    for t in TEXTURES:
        print("texture %s" % t)
        fetch_texture(t)
    for m in MODELS:
        print("model %s" % m)
        fetch_model(m)
    return 0


if __name__ == "__main__":
    sys.exit(main())
