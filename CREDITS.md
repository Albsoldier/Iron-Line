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

### Guns: Quaternius, Ultimate Gun Pack

From the **Ultimate Gun Pack** by Quaternius, https://quaternius.itch.io/50-lowpoly-guns.
Licence: **CC0 1.0 Universal**, stated in the pack's `License.txt`.

| File | Original | Used for |
|---|---|---|
| `game/models/weapons/rifle.obj` | `OBJ/AssaultRifle2_1.obj` | AR-7 Carbine |
| `game/models/weapons/smg.obj` | `OBJ/SubmachineGun_1.obj` | K5 Compact |
| `game/models/weapons/shotgun.obj` | `OBJ/Shotgun_1.obj` | M12 Breacher |
| `game/models/weapons/sniper.obj` | `OBJ/SniperRifle_1.obj` | SR-9 Longbow |
| `game/models/weapons/pistol.obj` | `OBJ/Pistol_1.obj` | P9 Sidearm |

The `.mtl` files are the pack's own. Their colours are read as linear values in
`weapon_models.gd`. The RL-4 launcher is still made of simple shapes.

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

### Sounds: Kenney

From the same `@netforge/asset-library-files` bundle, `library/audio/sfx/`. Its
`NOTICE` lists them as Kenney sound packs (https://kenney.nl), each archive's
`License.txt` reading "Creative Commons Zero, CC0".

| File | Used for |
|---|---|
| `game/sounds/step.ogg` | footsteps (player and bots) |
| `game/sounds/land.ogg` | landing from a jump or fall |
| `game/sounds/hurt.ogg` | taking damage |
| `game/sounds/impact.ogg` | bullets hitting metal |

Gunshots, explosions, reloads and hit markers are still synthesised in code
(`game/scripts/sfx.gd`): no CC0 gun recordings were found on the sources available.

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
