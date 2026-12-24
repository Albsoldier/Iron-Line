# Credits

## Engine

- [Godot Engine](https://godotengine.org) 4.4.1, MIT licence.

## Art and sound

Every third-party asset is released under **CC0 1.0** (public domain dedication):
free for any use, commercial included, no attribution required. Credit is given
anyway. The licence of each source was checked when it was added (2026-12-18).

### Soldiers and props: Quaternius, via the `@netforge/asset-library-files` CC0 bundle

Source: the npm package
[`@netforge/asset-library-files`](https://registry.npmjs.org/@netforge/asset-library-files)
0.2.0, `library/lowpoly/`. Its `NOTICE` lists these as Quaternius models
(https://quaternius.com), CC0 1.0, from Quaternius's own Poly Pizza uploads
(https://poly.pizza/u/Quaternius). Each was decompressed (meshopt) and dequantized with
glTF-Transform so Godot can import it; the geometry is unchanged. Godot stores the
embedded textures of some of them next to the model (`*_colormap.png`).

| File | Used for | Changes in code |
|---|---|---|
| `game/models/characters/soldier.glb` | every bot (animated toon soldier) | one gun shown, uniform recoloured by team, scaled to 1.8 m |
| `game/models/props/grenade.glb` | thrown frag grenades | scaled |
| `game/models/props/crate.glb`, `barrel.glb`, `barrels.glb`, `generator.glb`, `tent.glb`, `satellite_dish.glb`, `truck_flat.glb`, `suv.glb` | arena props and cover | scaled; the tent recoloured olive |

### Guns: Iron Line's own models (Phase 15)

The six weapons (AR-7 Carbine, K5 Compact, M12 Breacher, SR-9 Longbow, P9 Sidearm,
RL-4 Launcher) are **original designs built in code** (`game/scripts/weapons/`), not
copied from any real weapon, game or asset pack. They replace Quaternius's Ultimate
Gun Pack models (CC0), which were removed in Phase 15. In third person they are held
on the bones of Quaternius's soldier (`soldier.glb`), whose own guns are hidden.

Their material detail (scratches, fine wear) uses the normal and roughness maps of
**Blue Metal Plate** by Rob Tuytel, [Poly Haven](https://polyhaven.com/a/blue_metal_plate),
CC0 1.0. Its blue colour isn't used. Fetched by `tools/weapons/fetch_textures.py`.

| File | Original | Used for |
|---|---|---|
| `game/assets/weapons/textures_hq/scratched_paint_normal.jpg`, `scratched_paint_rough.jpg` | `blue_metal_plate`, normal (OpenGL) and roughness, 2K | weapon materials, Windows |
| `game/assets/weapons/textures/scratched_paint_normal.jpg`, `scratched_paint_rough.jpg` | the same, 1K | weapon materials, browser |

The polymer grain, muzzle flash, smoke and casings are generated in code.

The weapon attachments (Phase 16: optics, grips, lights, muzzle devices, magazines,
stocks, the sling mount; `game/scripts/weapons/attachment_designs.gd`) are original
designs built in code too, using the same materials. No other assets.

### Textures: Poly Haven

From [Poly Haven](https://polyhaven.com), CC0 1.0. Colour (and two normal) maps at
1K, downscaled with Pillow where noted.

| File | Original | Author |
|---|---|---|
| `game/textures/ground.jpg` | Dirty Concrete (`dirty_concrete`), 1024 px | Rob Tuytel |
| `game/textures/concrete_wall.jpg`, `concrete_wall_normal.jpg` | Concrete Wall 006 (`concrete_wall_006`), 512 px | Poly Haven |
| `game/textures/perimeter_wall.jpg` | Preconcrete Wall 001 (`preconcrete_wall_001`), 512 px | Poly Haven |
| `game/textures/container.jpg`, `container_normal.jpg` | Container Side (`container_side`), 512 px | Poly Haven |
| `game/textures/metal.jpg` | Rusty Metal 02 (`rusty_metal_02`), 512 px | Poly Haven |
| `game/textures/wood.jpg` | Wood Planks Dirt (`wood_planks_dirt`), 512 px | Poly Haven |

### Sounds (Phase 11)

Every sound in `game/sounds/win/` and `game/sounds/web/` is made by
`tools/audio/build_audio.py` from the CC0 sources below, cut, layered and
mixed. Details: [docs/PHASE_11_AUDIO_ATMOSPHERE.md](docs/PHASE_11_AUDIO_ATMOSPHERE.md).

**SFX Kit by Wyzowl** (https://github.com/wyzowl/sfx-kit), through npm
`@fastmotion/sfx@0.7.0`, whose `LICENSE-SOUNDS` is CC0 1.0. Used for: impacts
(concrete, dirt), weapon mechanisms (reload, pump, bolt, dry fire, equip), whooshes
(throw, launcher), booms (explosions), fabric foley, button clicks, notifications.

**Freesound recordings**, through npm `com.mavrodiev.asset-library@1.4.0`; each is
marked CC0 in the package's `Third Party Notices.md`:

| Freesound | Author | Used for |
|---|---|---|
| #521587 | Fission9 | footsteps on dirt (boots on grass) |
| #167685 | cris | footsteps on concrete (corridor) |
| #181801 | keweldog | wind ambience |
| #352421 | joseph.larralde | wind gusts |
| #570015 | Sheyvan | indoor room tone |
| #336387 | moai15 | the generator's hum |
| #406562 | Anthousai | metal impacts |
| #504626 | leonelmail | dirt impacts, landing |
| #703247 | xkeril | explosion debris |

**Kenney** sound packs (https://kenney.nl), through the `@netforge/asset-library-files`
bundle above, `library/audio/sfx/` ("Creative Commons Zero, CC0"): being hurt,
landing, metal impacts.

Gunshots, distant gunfire, the explosions' blast and the hit-marker tones are
synthesised by `build_audio.py`: no CC0 gun recordings were available.

### Made in code

The player's first-person arms and gloved hands (`game/scripts/viewmodel_arms.gd`),
the training-range targets, the launcher, the 1 m grid floor of the training ground
and the remaining blocks are made in code.

## The Windows launcher and the release package

- `launcher/` (IronLineLauncher.exe) is adapted from the launcher the owner wrote for
  their game Last Light (same owner, same code base); no third-party code. It uses
  Iron Line's own icon and a system font (no font file is bundled).
- The Windows package ships the Godot Engine's licence and its third-party notices in
  `LICENSES/` (written by `tools/godot_licenses.gd` from the engine itself), as the
  engine's MIT licence requires, and this file as `CREDITS.md`.
- `game/icon.ico` and `launcher/icon.ico` are made from `game/icon.svg` (Iron Line's
  own icon).

## The upgraded Compound (Phase 9): Poly Haven, CC0

All from [Poly Haven](https://polyhaven.com), released under **CC0 1.0** (public
domain): free for any use, no attribution required. Credited anyway, with each
asset's authors as Poly Haven lists them. Downloaded on 2026-12-21.

Textures (`game/textures/env_hq/`: Windows, 2K, the first two at 4K, with ARM maps;
`game/textures/env/`: browser, 1K and smaller, with roughness maps). Re-encoded as
JPEG; nothing else changed.

| Texture | Authors | Used for |
|---|---|---|
| [Dry Ground 01](https://polyhaven.com/a/dry_ground_01) | Rob Tuytel | ground (cracked earth); sandbag tint base |
| [Gravelly Sand](https://polyhaven.com/a/gravelly_sand) | Dario Barresi | ground (paths, around the building) |
| [Withered Grass](https://polyhaven.com/a/withered_grass) | Charlotte Baglioni | ground (grassy patches); sandbags |
| [Dry Ground Rocks](https://polyhaven.com/a/dry_ground_rocks) | Rob Tuytel | ground (stony patches); pebbles |
| [Preconcrete Wall 001](https://polyhaven.com/a/preconcrete_wall_001) | Dimitrios Savva, Rico Cilliers | the perimeter wall |
| [Concrete Wall 003](https://polyhaven.com/a/concrete_wall_003) | Dimitrios Savva, Rico Cilliers | the building, platforms, barriers |
| [Worn Corrugated Iron](https://polyhaven.com/a/worn_corrugated_iron) | Jenelle van Heerden, Dimitrios Savva | shipping containers (tinted) |
| [Rusty Metal 02](https://polyhaven.com/a/rusty_metal_02) | Rob Tuytel | platform parapets |

Models (`game/models/nature_hq/`: Windows, Poly Haven's full-detail models with 2K
textures; `game/models/nature/`: browser and distant copies, simplified with
glTF-Transform (MIT) to about 900 to 1,600 triangles with 512 px textures). For the
bush, Poly Haven's separate alpha map was merged into the colour texture (PNG) and
its leaves set to alpha masking; the quiver tree 01's solid leaves were made opaque.

| Model | Authors |
|---|---|
| [Quiver Tree 01](https://polyhaven.com/a/quiver_tree_01) | James Ray Cock, Dario Barresi, Rico Cilliers |
| [Quiver Tree 02](https://polyhaven.com/a/quiver_tree_02) | Dario Barresi, Rico Cilliers |
| [Dead Quiver Trunk](https://polyhaven.com/a/dead_quiver_trunk) | James Ray Cock, Dario Barresi, Rico Cilliers |
| [Wild Rooibos Bush](https://polyhaven.com/a/wild_rooibos_bush) | James Ray Cock, Jenelle van Heerden |
| [Namaqualand Boulder 02](https://polyhaven.com/a/namaqualand_boulder_02) | Greg Zaal, Rico Cilliers |
| [Namaqualand Boulder 04](https://polyhaven.com/a/namaqualand_boulder_04) | Jenelle van Heerden |
| [Rock 07](https://polyhaven.com/a/rock_07) | Jenelle van Heerden |

Made in code (Phase 9): the terrain blend shader (`game/shaders/terrain.gdshader`),
the grass tufts and their shader (`game/shaders/grass.gdshader`), the pebbles, and the
land and hills outside the walls (`game/scripts/environment_kit.gd`).

## Industrial District and Woodland Outpost (Phase 13): Poly Haven, CC0

All from [Poly Haven](https://polyhaven.com), released under **CC0 1.0** (public
domain): free for any use, no attribution required. Credited anyway, with each
asset's authors as Poly Haven lists them. Downloaded on 2026-12-22 by
`tools/env/fetch_polyhaven.py`, unchanged.

Textures (`game/textures/env_hq/`: Windows, 2K with ARM maps; `game/textures/env/`:
browser, 1K with roughness maps).

| Texture | Authors | Used for |
|---|---|---|
| [Asphalt 02](https://polyhaven.com/a/asphalt_02) | Rob Tuytel | Industrial District: the streets, the ground outside |
| [Concrete Floor Worn 001](https://polyhaven.com/a/concrete_floor_worn_001) | Dimitrios Savva, Rico Cilliers | Industrial District: the yards |
| [Factory Brick](https://polyhaven.com/a/factory_brick) | Rob Tuytel | Industrial District: warehouses, chimneys, distant buildings |
| [Box Profile Metal Sheet](https://polyhaven.com/a/box_profile_metal_sheet) | Amal Kumar | Industrial District: roofs, bay doors, kiosks |
| [Metal Plate](https://polyhaven.com/a/metal_plate) | Rob Tuytel | Industrial District: pallet racks |
| [Forest Ground 04](https://polyhaven.com/a/forest_ground_04) | Rob Tuytel, Rico Cilliers | Woodland Outpost: the forest floor |
| [Brown Mud Leaves 01](https://polyhaven.com/a/brown_mud_leaves_01) | Rob Tuytel | Woodland Outpost: the dirt roads |
| [Weathered Planks](https://polyhaven.com/a/weathered_planks) | Dario Barresi, Dimitrios Savva | Woodland Outpost: buildings, towers, fences, palisade |
| [Pine Bark](https://polyhaven.com/a/pine_bark) | Dimitrios Savva | Woodland Outpost: tree trunks, fallen logs, tower posts |

Models (`game/models/props_hq/`: Windows, with 2K textures; `game/models/props_web/`:
browser, with 1K textures). Visual only: placed against walls and outside the play
area, without collision.

| Model | Authors | Used for |
|---|---|---|
| [Street Lamp 02](https://polyhaven.com/a/street_lamp_02) | Josh Dean | Industrial District: street lamps |
| [Concrete Road Barrier 02](https://polyhaven.com/a/concrete_road_barrier_02) | Amal Kumar | Industrial District: spare barriers by the walls |
| [Barrel 03](https://polyhaven.com/a/barrel_03) | Serhii Khromov | Industrial District: barrels in corners |
| [Old Tyre](https://polyhaven.com/a/old_tyre) | MP | Industrial District: tyres by the walls |
| [Propane Tank](https://polyhaven.com/a/propane_tank) | Slinc | Industrial District: gas bottles |
| [Rock Moss Set 01](https://polyhaven.com/a/rock_moss_set_01) | Kless Gyzen | Woodland Outpost: mossy rocks outside the palisade |
| [Rock Moss Set 02](https://polyhaven.com/a/rock_moss_set_02) | Kless Gyzen | Woodland Outpost: mossy rocks outside the palisade |
| [Tree Stump 01](https://polyhaven.com/a/tree_stump_01) | Rob Tuytel | Woodland Outpost: stumps outside the palisade |

Made in code (Phase 13): the pine trees (`game/scripts/conifer.gd`), the boulders and
fallen logs in the woods, the distant town around the Industrial District, and the
map preview pictures (`game/textures/maps/`, rendered from the game by
`game/tools/map_previews.gd`).
