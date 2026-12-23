# Phase 15: weapon graphics overhaul

Branch `claude/phase-15-weapon-graphics`, from `main` at `489e4fc` (Phase 14 merged).
Version unchanged (0.2.0). Nothing published.

**Owner's decision:** "Original models in code". No free source has six consistent,
realistic weapons. So all six were modelled in Godot code as original, fictional
designs, with materials from a CC0 Poly Haven texture. No third-party gun designs are
used.

**Measurement caveat:** this environment has no GPU. Every frame time below comes from
Mesa's software renderer (llvmpipe), which is much slower than any GPU and weights the
costs differently. Draw calls, primitives, memory and sizes don't depend on the GPU and
can be compared directly.

## 1. Audit (before)

### First person

| Weapon | Model | Triangles | Materials (draw calls) | Textures |
|---|---|---|---|---|
| AR-7 Carbine | Quaternius Ultimate Gun Pack, `rifle.obj` (CC0) | 1,930 | 3 | none (flat colours from `.mtl`) |
| K5 Compact | same pack, `smg.obj` | 1,164 | 4 | none |
| M12 Breacher | `shotgun.obj` | 1,270 | 4 | none |
| SR-9 Longbow | `sniper.obj` | 1,382 | 5 | none |
| P9 Sidearm | `pistol.obj` | 1,040 | 5 | none |
| RL-4 Launcher | built from Godot primitives (7 nodes) | 264 | 3 | none |

- **Materials:** StandardMaterial3D with flat colours, roughness 0.75, metallic 0. The
  `.mtl` colours were read as linear values.
- **Look:** the guns looked bluish-grey in game, because a grey, fully rough material
  picks up the blue sky ambient. There were no metal or polymer differences, no wear
  and no surface detail.
- **Sights:** a low-poly carry-handle sight on the rifle and blocky iron sights; no
  optics, except the sniper's scope, a plain cylinder.
- **Arms and aiming:** the hands (`viewmodel_arms.gd`) are placed per weapon in model
  space. Aiming lines up the model's `sight_height` meta with the screen centre.
- **Effects:** a single billboard star flash (0.05 s) and a 2.5-energy light. No smoke
  and no casings.

### Third person

- **Soldier:** Quaternius's soldier (`soldier.glb`, CC0) carries its own toon guns:
  AK 1,122 triangles, SMG 1,006, Shotgun 1,264, Sniper 1,441, Pistol 990, Rocket
  launcher 1,228.
- **Style:** saturated blue and white toon colours. They didn't match the first-person
  guns.
- **Attachment:** each gun is a mesh under a BoneAttachment3D of the same name. The
  muzzle was found from the gun's bounding box every frame.

### Animation compatibility, performance, licensing

- **Animation:** first-person motion is procedural (`weapon.gd`): hip/aim blend,
  sprint pose, reload dip, switch lowering, kick, sway. No walk bob. Third-person
  guns follow the soldier's animated bones.
- **Performance:** cheap: under 2,000 triangles per gun and 3–5 draw calls.
- **Licensing:** CC0 throughout; no restrictions.

### Possible improvements found

- realistic proportions and mechanical detail (rails, ports, controls);
- materials that separate metal, polymer and paint, with wear;
- real optics;
- the same style in first and third person;
- modular parts for attachments;
- better firing effects.

## 2. What was built

### Six original models (`game/scripts/weapons/weapon_designs.gd`)

Each is built from extruded side profiles with bevelled edges, tubes and boxes
(`weapon_kit.gd`). The arms and aiming keep working because the old envelope is kept:
barrel along -Z, grip point at the origin, about the same length and height.

| Weapon | Design | First person: triangles / draw calls | Third person: triangles / draw calls |
|---|---|---|---|
| AR-7 Carbine | flat-top carbine: full-length rail, octagonal slotted handguard, curved 30-round magazine, adjustable stock, flash hider, tube red dot on a riser | 3,456 / 14 | 700 / 3 |
| K5 Compact | compact SMG: vented barrel shroud, straight magazine, side-folding stock, open-window holographic sight | 2,104 / 13 | 432 / 3 |
| M12 Breacher | pump shotgun: steel receiver, barrel over a magazine tube, ribbed pump, FDE furniture, bead and notch sights, side shell carrier | 1,544 / 10 | 536 / 4 |
| SR-9 Longbow | bolt-action rifle: round receiver, tapered barrel, FDE chassis with cheek rest, box magazine, muzzle brake, scope on rings with turrets | 3,124 / 13 | 800 / 4 |
| P9 Sidearm | polymer-frame pistol: steel slide with front and rear serrations, accessory rail, three-dot sights | 828 / 6 | 228 / 3 |
| RL-4 Launcher | recoilless tube in olive drab: steel bands and end rings, pistol and front grips, folding aperture sight | 1,372 / 6 | 520 / 4 |

- **Edges:** every edge is chamfered in first person. The chamfers are marked in the
  vertex colour, so the shader can wear the paint there.
- **Recesses:** slots, ports and grooves are dark recessed faces.
- **Third person:** fewer sides, no bevels or small details, and each gun merged into
  one mesh with one surface per finish.

Before-and-after sheets, one per weapon (studio, first person at the hip, aimed,
firing, third person): `docs/images/phase15/rifle.jpg`, `smg.jpg`, `shotgun.jpg`,
`sniper.jpg`, `pistol.jpg`, `launcher.jpg`.

![AR-7 before and after](images/phase15/rifle.jpg)

### Materials (`weapon_materials.gd`, `game/shaders/weapon.gdshader`)

Eight shared finishes, used by every weapon in first and third person:
- `metal`: phosphate-black painted steel;
- `steel`: bare steel;
- `polymer`: matte black;
- `fde`: flat dark earth polymer;
- `od`: olive-drab paint;
- `rubber`;
- `glass`: optic lenses;
- `recess`: the inside of slots and ports.

A mesh surface is named after its finish, so a part picks its finish by name. Each
finish sets its colour, metallic, roughness, what shows through when worn, and how much
wear and grain it has.

The shader:
- **Micro detail:** the normal and roughness of Poly Haven's "Blue Metal Plate"
  (scratched paint), packed into one texture (red and green: the normal; blue:
  roughness). It is sampled triplanar in the model's own space, since the parts have no
  UV maps.
- **Polymer grain:** generated noise, read only by finishes that have grain.
- **Edge wear:** only on the chamfered edges, broken up by the scratches. Paint wears
  through to lighter, smoother, metallic steel; never across flat faces.
- **Recesses:** darkened like ambient occlusion.
- **No excessive shine:** painted surfaces are almost non-metallic (metallic 0.1,
  roughness 0.56, specular 0.28). That also fixed the old blue tint from the sky.

### Graphics presets

| Preset | Weapon materials | Smoke per shot | Casings | Smoke puffs alive at once |
|---|---|---|---|---|
| Low | flat colours (no texture reads) | none | no | 0 |
| Medium | detail; edge wear at 80% | 3 particles | yes | 4 |
| High | full detail and wear, stronger normal detail | 5 | yes | 8 |
| Ultra | as High | 8 | yes | 16 |
| Browser | as its preset, with the 1K texture; round parts with 12 sides instead of 16 | at most 2 | yes | at most 4 |

- **Texture filtering:** the detail texture uses mipmapped filtering without
  anisotropy. On this renderer, anisotropy made first-person frames about 15% slower,
  for detail too small to benefit.

### Textures, Windows and browser

| | File | Size on disk | In memory |
|---|---|---|---|
| Windows | `assets/weapons/textures_hq/scratched_paint_packed.jpg`, 2048² | 282 KB | S3TC with mipmaps, 2.7 MB |
| Browser | `assets/weapons/textures/scratched_paint_packed.jpg`, 1024² | 75 KB | lossy with mipmaps |

- **Export filters:** each set is excluded from the other platform's export
  (`export_presets.cfg`). Checked in the built packages: each holds only its own
  imported texture.
- **Import checks:** `release_test.gd` now also checks the Windows weapon texture is
  GPU-compressed with mipmaps. It isn't imported as a normal map, because the blue
  channel holds roughness.
- **Fetching:** `tools/weapons/fetch_textures.py` downloads and packs the textures.

### Third person (`bot_model.gd`)

- **Placement:** the soldier model's own guns are hidden. Iron Line's model of the
  same weapon is placed on that gun's bone, turned and scaled to the original's length
  and bounds (`GUN_FIT`). Each gun's direction was measured from the mesh and checked
  visually.
- **Who uses it:** bots, other LAN players (`net_puppet.gd`) and the player's own body
  as others see it all use `bot_model.gd`.
- **Synchronisation:** they show the weapon id they already sync. No new network data
  was added.
- **Muzzle:** shots now leave from a "Tip" node at the model's muzzle, instead of a
  bounding-box corner searched every frame.

### Modular architecture: markers and attachments

Every weapon has a `Markers` node with Marker3D children:
- **Mounts:** `OpticMount`, `UnderbarrelMount`, `Muzzle`, `MagazineSlot`, `StockSlot`,
  `CosmeticSlot`.
- **References:** `SightAlignment`, `AimReference`, `EjectionPort`.

The default attachments are separate meshes under their mount (each with meta
`attachment_id`):

| Weapon | Optic | Muzzle | Magazine | Stock | Cosmetic |
|---|---|---|---|---|---|
| AR-7 | `red_dot` | `birdcage` | `mag_30` | `carbine_stock` | |
| K5 | `holo` | `thread_cap` | `mag_smg` | `folding_stock` | |
| M12 | (iron sights on the receiver) | `choke` | (tube, in the base) | `fixed_stock` | `shell_carrier` |
| SR-9 | `scope_8x` | `brake` | `mag_box` | `chassis_stock` | |
| P9 | (iron sights on the slide) | | `mag_pistol` | | |
| RL-4 | `folding_sight` | | | | |

- **Swapping:** `WeaponVisuals.set_attachment(weapon, marker, node)` replaces or clears
  one without touching the base model (tested).
- **Third person:** guns are merged for speed. Changing a third-person attachment will
  mean rebuilding that merged mesh. The markers are kept for it.
- **Not built (by the brief):** the attachment system itself, unlocks, the loadout menu
  and attachment sync. Phase 16 can sync an attachment id per mount over the existing
  weapon-state messages.

### Sights, prepared for Phase 17 (`weapon_visual_spec.gd`)

A `WeaponVisualSpec` resource per weapon (`WeaponVisuals.spec(id)`) holds:
- the markers' transforms;
- `sight_height`: the sight line;
- `eye_relief`: how far behind the sight the eye sits;
- `aim_offset`: a per-weapon tweak;
- `sight_type`: `red_dot`, `iron`, `scope` or `launcher`;
- `default_attachments` and `muzzle_tip`;
- helpers `sight_point()` and `aim_point()`.

Aiming is unchanged: `weapon.gd` still centres the `sight_height` meta, which now comes
from the `SightAlignment` marker. So the new red dot, holographic sight and iron sights
are lined up when aiming. Full ADS, optic cameras and reticles are left to Phase 17.

### Effects (`weapon_fx.gd`)

- **Muzzle flash:** a star plus two crossed planes along the barrel, so it reads from
  the side. Sized by weapon (pistol 0.75 to launcher 1.8), randomly rolled and
  stretched. It lasts 0.04 s, down from 0.05.
- **Flash light:** energy by weapon, 1.2–2.2, down from 2.5; range 4 m.
- **Smoke:** a puff at the muzzle, by preset. Bots' and other players' shots get half
  as much. The number alive at once is capped, since each is a draw call.
- **Casings:** brass cases (AR-7, K5, P9, on the shot) and red shells (M12 after the
  pump; SR-9 cases after the bolt) from the `EjectionPort` marker, to the right. They
  aren't shown on Low.
- **What they don't change:** all of this runs only on shots the authority has already
  accepted. Damage, ammunition, fire rate and authority are untouched. One trigger pull
  still uses exactly one round (tested).

### Animation polish (`weapon.gd`)

- a walking bob (a small figure-eight; less when aiming, none in the air), faster when
  sprinting;
- slow breathing when standing still;
- a slight random roll on each kick.

The camera doesn't move: no camera shake was added.

## 3. Performance

Measured on the same machine, before (`main` at `489e4fc`) and after, back to back.
Software rendering, no GPU. Frame times vary about ±10% between runs.

### First person (`tools/weapon_bench.gd`, range, 1280×720, High)

| Case | Before: frame ms / draw calls / primitives | After |
|---|---|---|
| AR-7 at the hip | 109.9 / 314 / 6,270 | 116.0 / 325 / 7,795 |
| AR-7 aimed | 123.0 / 284 / 5,814 | 127.2 / 290 / 7,224 |
| K5 at the hip | 109.1 / 315 / 5,421 | 102.3 / 324 / 6,368 |
| M12 at the hip | 105.4 / 317 / 5,668 | 97.7 / 323 / 5,942 |
| SR-9 at the hip | 97.6 / 316 / 5,672 | 102.1 / 324 / 7,420 |
| SR-9 aimed (scope view) | 105.3 / 183 / 2,795 | 91.7 / 182 / 2,782 |
| P9 at the hip | 104.9 / 318 / 5,355 | 96.2 / 318 / 5,141 |
| RL-4 at the hip | 111.4 / 320 / 4,662 | 109.4 / 319 / 5,770 |
| Continuous fire (K5, 180 frames, ~150 shots) | 69.7 / 138 / 3,262 | 70.1 / 155 / 4,291; up to 17 effects alive |
| Switching (12 changes), average frame | 78.6 | 76.5 |
| Reload (AR-7) | 96.3 / 321 / 6,096 | 91.4 / 326 / 7,502 |
| Video memory | 326.4 MB | 329.3 MB (+2.9) |
| Building all six weapons with arms, first time | 9.7 ms | 32.4 ms (cached afterwards: 2.5 ms) |

- **First-person cost:** at most 11 more draw calls and about 1,500 more primitives in
  view; frame times within the run-to-run noise.
- **Earlier runs:** the shader cost about 40% more per frame on this renderer, before
  the packed texture, the grain branch and dropping anisotropy brought it back. At
  Low (flat materials) before and after were equal from the start.

### Matches (the in-game benchmark, 5v5 with bots fighting, High, 1280×720)

| Map | Draw calls before → after | Primitives | VRAM MB | FPS |
|---|---|---|---|---|
| Compound | 954 → 912 | 732k → 720k | 333 → 336 | 1.3 → 1.4 |
| Industrial | 886 → 894 | 184k → 195k | 187 → 190 | 1.6 → 1.6 |
| Woodland | 1,136 → 1,145 | 462k → 473k | 171 → 174 | 1.0 → 0.9 |

- **Noise:** the bots fight differently each run. `main` alone measured 907 and 954
  draw calls on the Compound in two runs, so these differences are within the noise.
- **Merging mattered:** before merging the third-person guns and capping smoke, the
  Compound measured 1,038.

### CPU and memory (`perf_bench.gd`, headless, 9 soldiers, 8 s each)

| | Before | After |
|---|---|---|
| Frame time per map and mode | 0.90–1.37 ms | 0.93–1.39 ms (on average about 4% more) |
| Bot decision time | unchanged within noise | |
| Static memory in a match | 272.5–480.5 MB | 278.2–486.9 MB (+6 MB) |
| Nodes in a match | +150 to +170 (each weapon's 9 markers and its tip) | |
| Leaks over repeated matches | none (orphan nodes +0) | none (orphan nodes +0) |

- **Memory breakdown:** the 6 MB is the weapon meshes, cached once (about 3 MB), and,
  in this headless run, the 2K detail texture's data. On a real renderer the texture
  lives in video memory. Releasing the geometry build buffers after building cut this
  from 18 MB.
- **Level build:** `MapCatalog.make_level` was timed twice per map in one process, on
  both branches. It's the same: Compound about 400 ms cold and 205 ms warm, Industrial
  about 640 ms, Woodland about 850 ms. Weapon pickups build their model from the
  cache. One `perf_bench` run's empty-map line showed slower builds after, which this
  direct measurement didn't reproduce: machine load.

### Package sizes

| | Before | After |
|---|---|---|
| Windows `IronLine.pck` | 394.9 MB | 397.4 MB (+2.4 MB: the 2K detail texture) |
| Windows `IronLine.exe` | 97.5 MB | 97.5 MB |
| Browser `index.pck` | 67.23 MB | 66.88 MB (−0.35 MB: the gun pack removed) |
| Browser `index.wasm` | 43.7 MB | 43.7 MB |

### Not measured

- FPS and frame time on a real GPU, Windows or browser;
- loading time in an exported build on real hardware;
- any Windows machine.

`weapon_bench.gd` and the in-game benchmark (`--iron-line-benchmark`) can be run on a
Windows PC for that.

## 4. Tests

- **New: `game/tools/weapon_visuals_test.gd` (CI, 96 checks):**
  - every weapon builds in first and third person within its triangle budget (9,000 /
    2,500), using only shared materials, with all nine markers;
  - the muzzle meta is the muzzle device's tip on the barrel line, and `sight_height`
    is the alignment marker's height;
  - the grip is at the origin and the barrel along -Z; third-person size equals
    first-person size; copies share one mesh; third person is one mesh;
  - default attachments sit under their markers and can be replaced or removed without
    touching the base;
  - in play: the player's weapons are the new models; one trigger pull fires one shot
    and uses one round; the flash, light, smoke and casing appear and clean themselves
    up;
  - a soldier shows exactly the weapon it carries and none of the original guns, and
    its shots leave from the model's muzzle;
  - Low and Ultra apply.
- **Updated: `release_test.gd`:** the Windows weapon texture is checked with the other
  Windows textures.
- **Isolation:** every test sets its own settings and profile files; no real save is
  touched.

**Results on the final code** (headless, one suite at a time; LAN suites without a fixed
clock):

| Suite | Checks | Suite | Checks |
|---|---|---|---|
| smoke | 100 | lan | 105 |
| bot | 39 | lan_process | 15 |
| match | 44 | lan_sync | 75 |
| weapons | 41 | lan_combat | 77 |
| progress | 33 | lan_bots | 58 |
| profile_store | 50 | lan_results | 53 |
| authority | 69 | lan_stability | 60 |
| results | 69 | lan_modes | 30 |
| environment | 41 | audio | 34 |
| ui | 43 | release | 31 |
| net_sync_unit | 18 | **weapon_visuals (new)** | **96** |
| maps_modes | 109 | | |

All 23 passed, with no `FAIL`, `SCRIPT ERROR` or `Parse Error` lines. In the first
full run (before the last optimisations), `lan_bots_test` failed two checks once ("a
Hard bot spots A and shoots it"); it passed on the immediate rerun and in the final run
(section 7).

**Exports:**
- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck`.
- **Browser:** exported and packaged as CI does (gzipped wasm, data in 20 MB parts).
- **Browser check:** served locally and played in Chromium (`p14.js`, as in Phase 14).
  It reached the menu after 31 s, with 73.1 MB downloaded. It started a match with the
  new AR-7 on screen, with 1,165 MB of browser memory at the menu and 2,305 MB in the
  match. Settings were kept across a reload; no errors.
- **Launcher:** not rebuilt. It is unchanged and doesn't depend on the game's content.

## 5. Files

### New

- `game/scripts/weapons/`: `weapon_kit.gd`, `weapon_designs.gd`, `weapon_visuals.gd`,
  `weapon_visual_spec.gd`, `weapon_materials.gd`, `weapon_fx.gd`
- `game/shaders/weapon.gdshader`
- `game/assets/weapons/textures/` and `textures_hq/`: `scratched_paint_packed.jpg`
- `game/tools/weapon_visuals_test.gd`, `weapon_bench.gd`, `weapon_shots.gd`
- `tools/weapons/fetch_textures.py`
- `docs/PHASE_15_WEAPON_GRAPHICS.md`, `docs/images/phase15/*.jpg`

### Changed

- `game/scripts/weapon_models.gd`: now a thin wrapper; the gun-pack loading and the
  primitive launcher were removed.
- `game/scripts/bot_model.gd`: Iron Line's guns on the soldier's gun bones; the muzzle
  from the model's tip.
- `game/scripts/weapon.gd`: new effects, casing on the shot or the pump/bolt, the bob,
  breathing and kick roll.
- `game/scripts/effects.gd`: a little smoke on others' shots.
- `game/scripts/main.gd`: weapon materials follow the graphics settings.
- `game/export_presets.cfg`: each weapon texture set is kept out of the other
  platform's export.
- `game/tools/release_test.gd`, `.github/workflows/ci.yml`: the new test in CI.
- `CLAUDE.md`, `README.md`, `CREDITS.md`, `docs/ROADMAP.md`.

### Removed

- `game/models/weapons/*.obj`, `*.mtl` and their `.import` files (the Ultimate Gun
  Pack).

### Not changed

Soldiers, character animations, maps, modes, movement, combat rules and balance,
progression and profiles, save formats, LAN architecture and messages, the HUD, audio,
the launcher.

## 6. Asset sources and licences

| Asset | Source | Licence |
|---|---|---|
| Six weapon models, flash, smoke, casings, polymer grain | made in code for Iron Line | the project's own |
| Scratch detail (normal and roughness) | "Blue Metal Plate" by Rob Tuytel, Poly Haven, https://polyhaven.com/a/blue_metal_plate | CC0 1.0 |
| Soldier (holds the guns in third person) | Quaternius, `soldier.glb` (unchanged) | CC0 1.0 |

No paid assets; nothing extracted from commercial games. Listed in `CREDITS.md`.

## 7. Known limitations

- **Realism:** the guns are clearly more detailed and consistent, but they are built
  from extruded profiles, boxes and tubes in code, not sculpted and baked models. Up
  close they read as clean low-to-mid-poly game models, not photographic ones. A next
  step would be hand-made models (Blender) using the same markers.
- **Materials:** micro detail is triplanar and procedural edge wear. There are no
  painted texture details (markings, logos, unique wear patterns).
- **Third-person fit:** the soldier model's toon guns are oversized. The new guns
  match those sizes, so they look a little large in the soldiers' hands. The SMG and
  pistol follow the angle the original meshes were held at.
- **Casings:** they fly through geometry (no collision), as is common, and from the
  hip they are partly hidden behind the gun, since the port is on the far side.
- **GPU numbers:** frame times are from a software renderer (see section 3).
- **Flaky LAN test:** `lan_bots_test` failed once in the first full run ("a Hard bot
  spots A and shoots it", with an 8 s limit) and passed on the rerun and in the final
  run. Bots use the muzzle only to place effects, and the gun models have no
  collision, so it's most likely timing in a LAN test without a fixed clock. Not
  investigated further.

## 8. Recommendations for Phase 16 (attachments)

- **Data:** define attachments as data: id, mount, mesh builder or model, and stat
  changes decided by the authority, not by the visual.
- **Visuals:** replace visuals with `WeaponVisuals.set_attachment`. For third person,
  rebuild the merged mesh from the chosen parts (`_merge` already takes them).
- **Sync:** sync one attachment id per mount with the soldier's weapon state; the
  host validates against the player's unlocks.
- **Phase 17 sights:** move the aiming position from `sight_height` to `spec.aim_point()`
  plus the optic's own offset; add reticles on the `glass` surfaces of the red dot and
  holographic sight.
- **Hand-made models:** if wanted later, keep the marker names and conventions so
  nothing else changes.
