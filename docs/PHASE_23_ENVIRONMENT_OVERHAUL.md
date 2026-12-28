# Phase 23: map and environment overhaul

Branch `claude/phase-23-environment-overhaul`, from `main` at `8026ee5` (Phase 21
merged). Phase 22 (soldier customization) was skipped on purpose; the soldiers are
unchanged. Version unchanged (0.2.0). Nothing committed, published or deployed.

**Decisions made with the owner before starting:**
- **Renderer:** Windows renders with **Forward+** (Vulkan or Direct3D 12), with
  Godot's automatic fallback to OpenGL on older GPUs. The browser stays on
  Compatibility.
- **Asset budget:** up to about **150 MB** of new assets.
- **Weather:** a **match setting** (single player and the LAN lobby), "Map default"
  unless chosen.

## 1. Audit (before this phase)

| Area | What there was |
|---|---|
| Maps | Three, built in code on `battle_level.gd`: Compound (60 m), Industrial District and Woodland Outpost (80 m), plus the training ground |
| Terrain | Flat play areas of box colliders. The Compound has a 4-layer blended terrain shader (Phase 9); Industrial and Woodland use one tiled PBR texture per block kind (asphalt, concrete yard, forest floor, dirt road). Land outside is visual only |
| Buildings | Boxes with triplanar PBR materials (2K Poly Haven sets with ARM maps on Windows), collision on the world layer |
| Vegetation | Compound: grass tufts, pebbles, Poly Haven quiver trees, bushes and boulders outside (Phase 9). Woodland: procedural low-poly conifers ("jagged skirts"), MultiMesh |
| Props | Quaternius CC0 models (crates, vehicles...) with box colliders; a few Poly Haven street props (Phase 13), visual only |
| Lighting | One sun with per-quality shadows (2 to 4 splits, up to 8K maps), a procedural sky, depth fog and per-map tweaks (warm afternoon, hazy overcast, misty forest); two omni lights in the warehouses |
| Renderer | GL Compatibility everywhere: no SSAO, SSR, SSIL or volumetric fog |
| Weather | None |
| Interaction | None (nothing breaks or moves) |
| Collision | Box colliders; the navigation mesh is baked from them at load |
| Bots | Navigation mesh, cover points, occluders; tested by `bot_test`, `maps_modes_test`, the LAN bot tests |
| LAN | The host sends the lobby settings (map, mode...); every computer builds the map from code, so geometry needs no network data |
| Map flow (measured) | Direct sightlines between the two teams' spawn points: Compound 14 of 49 pairs, Industrial 12, Woodland 5. All spawns on the navigation mesh |

**What already worked and was kept:** the map construction, collisions, navigation
bake, the Compound's terrain and dressing, the asset split between Windows and the
browser, the graphics presets, and the LAN architecture.

## 2. What was built

### Renderer and graphics (Windows)
- **Forward+ on desktop** (`project.godot`: `rendering_method="forward_plus"`,
  `.web` and `.mobile` stay `gl_compatibility`, `fallback_to_opengl3=true`).
- **New per-quality effects** (`graphics.gd` `apply_effects()`, upgraded look only;
  all are off on Compatibility):

  | Windows | Low | Medium | High | Ultra |
  |---|---|---|---|---|
  | Ambient occlusion (SSAO) | off | on | on | on (high quality) |
  | Screen-space reflections | off | off | on | on |
  | Screen-space indirect light | off | off | off | on |
  | Volumetric fog | off | on | on | on |
  | Glow (subtle) | off | on | on | on |
  | Soft shadow filtering | very low | low | medium | high |

- **Unchanged:** the existing shadow sizes, distances, MSAA, anisotropic filtering
  (up to 16x) and LOD distances. The Low preset and the browser are untouched.
- **Indoor light (Forward+):** a reflection probe in each building (interior mode, a
  dimmer ambient), so walking in darkens and walking out brightens naturally.

### Weather (`weather.gd`)
- **Six weathers:** Clear, Cloudy, Overcast, Light rain, Heavy rain and Fog. Each
  map has a default: Compound clear, Industrial overcast, Woodland fog.
- **What it changes:**
  - a cloud layer (`clouds_dome.gdshader`: a dome round the camera, two drifting
    noise octaves, fading at the horizon);
  - the sky's colours (greyer under cloud), the sun's strength and colour, ambient
    light, softer shadows under cloud;
  - depth fog, plus volumetric fog on Forward+;
  - rain: GPU particle streaks round the camera, none while the camera is inside a
    building;
  - wet ground: a global shader value `weather_wetness`. The ground shaders darken,
    smooth and form puddles in hollows; the shared block materials darken and smooth.
- **Fair play:** depth fog is capped so a soldier 40 m away is at most 40 % hidden, in
  every weather (tested). Rain streaks are faint.
- **Fixed for the match:**
  - it's a match setting (`match_settings.gd` `weather`; the single-player menu has
    a Weather choice beside the map);
  - in LAN, the host chooses in the lobby and it travels with the settings
    (protocol 10);
  - each computer draws its own rain, which is visual only.
- **Classic:** the Classic look has no weather, exactly as before.

### Terrain
- **A new blended ground shader** (`ground_blend.gdshader`) for Woodland and
  Industrial:
  - four Poly Haven layers, blended by a mask each map paints from its own layout
    (roads, verges and hollows, painted lines) and by the shared noise;
  - height-aware blending, a rotated second copy of each layer against tiling,
    large-scale brightness variation, normal maps;
  - wetness and puddles.
- **Woodland:** forest ground, leaf litter, muddy dirt roads, and mud on the verges and
  in hollows (puddles in rain).
- **Industrial:** worn concrete yards, asphalt streets with cracked patches, and
  gravelly concrete in the gutters. Painted road lines: dashed centre lines, edge
  lines, and pedestrian crossings on each arm of the crossroads.
- **Compound** (existing terrain shader): now gets wet ground and puddles.
- **Collision is unchanged:** the ground stays flat box colliders, so walking and
  shooting work as before. Every 4 m of every map was tested to be solid at floor
  level.

### Vegetation (Woodland)
- **New conifers** (`conifer.gd` `mesh_cards()`):
  - drooping branches of crossed, alpha-tested branch cards on 9 to 11 tiers, with
    a darker needle core so crowns aren't see-through;
  - lighter towards the top and the tips, with backlight (translucent needles on
    Forward+);
  - about 1,200 triangles a tree, drawn with MultiMesh;
  - near trees always; the far forest too on High and Ultra.
- **The branch texture** is original, drawn by `tools/env/make_pine_branch.py`.
- **Forest floor:** Poly Haven ferns and dry branches in the woods (seeded, not on the
  roads, near spawns or in zones). They're visual only, so they don't block or hide
  anyone.
- **Fallen logs:** a scanned dead trunk, scaled onto each log's existing collider (the
  cylinder stays in the Classic look).

### Structures and props
- **Spawn blast walls (all maps):** a 3.4 x 2.3 m concrete wall in front of each spawn
  point, towards the middle, shifted aside where other cover is close. Built before
  the navigation bake. **Direct spawn-to-spawn sightlines: 0 on every map** (was 14,
  12 and 5).
- **Compound:**
  - a guard tower outside each corner of the wall (legs, platform, sandbagged rail,
    roof; out of reach, no collision);
  - Poly Haven military kit against the walls: ammunition boxes, a portable
    generator, searchlights on the platforms, cement bags.
- **Industrial District:**
  - **with colliders** (built before the navigation bake): exterior air-conditioning
    units on the warehouses, utility cabinets on the walls, trash cans, a covered
    car, fire hydrants;
  - **visual only, against walls:** cement bags, a rusted wheel rim, security lights
    on the warehouse walls;
  - **the town beyond the walls** is now buildings with windows (`facade.gdshader`):
    storeys and bays, dark glass that catches the sky, frames, a few lit windows, darker
    roofs.
- **Woodland:** doors, windows and lamps on the buildings (interactive environment
  below).

### Interactive environment (`interactive.gd`)
- **Windows:**
  - glass in a frame, on warehouse and woodland walls (dark behind);
  - a shot breaks it: shards stay in the frame and it stops blocking shots;
  - decorative, with the wall behind them, so no new sightlines.
- **Lamps:** the warehouse lights and the lamps over the woodland buildings' doors.
  Shooting the fitting puts the light out.
- **Small crates** on top of cover (Compound, Industrial pallet racks): a shot breaks
  them, leaving splinters. They stop shots until then, and never block movement.
- **Doors:**
  - one on each woodland building's side doorway and each warehouse's back doorway;
  - they open for any soldier within 2.6 m (player or bot) and close 3 s after
    everyone has gone;
  - they block movement and shots only while closed;
  - the navigation mesh is baked with doorways open, so bots path through as before
    (tested: 4.1 m straight through).
- **Who decides:** the gameplay authority (single player, or the LAN host) decides
  every change.
  - Shots reach objects through the host's hitscan (`game_authority.gd`).
  - Doors open when a soldier comes near; the host checks ten times a second, not
    every frame.
  - Each change goes to the clients as one reliable message (`_env`: id, state); a
    late joiner gets all states as bytes (`_env_all`).
  - Every computer builds the same objects in the same order, so ids match.
- **Cheap:** no physics simulation, no debris bodies, no large-scale destruction.

## 3. New and changed files

| File | What |
|---|---|
| `game/scripts/weather.gd` (new) | weather presets, applying them, the cloud dome and rain |
| `game/scripts/interactive.gd` (new) | windows, lamps, crates, doors: states, authority, client application |
| `game/shaders/ground_blend.gdshader` (new) | the Woodland and Industrial ground |
| `game/shaders/clouds_dome.gdshader` (new) | the cloud layer |
| `game/shaders/facade.gdshader` (new) | the Industrial town's buildings |
| `game/tools/world_test.gd` (new) | the world test (CI) |
| `game/tools/map_shots.gd` (new) | screenshots of every map from the same cameras, per weather |
| `tools/env/fetch_phase23.py`, `tools/env/make_pine_branch.py` (new) | asset fetching (Poly Haven) and the branch texture |
| `game/project.godot` | Forward+ on desktop; the `weather_wetness` global shader value |
| `game/scripts/graphics.gd` | Forward+ effects per quality |
| `game/scripts/main.gd` | the match's weather; the interactive environment's authority and soldiers |
| `game/scripts/battle_level.gd` | spawn blast walls; the interactive node; indoor reflection probes |
| `game/scripts/arena_level.gd`, `industrial_level.gd`, `woodland_level.gd` | each map's additions (above) |
| `game/scripts/environment_kit.gd` | blended ground materials and masks; model bounds; per-map asset lists |
| `game/scripts/conifer.gd` | branch-card conifers |
| `game/scripts/game_authority.gd` | shots break interactive objects |
| `game/scripts/net_combat.gd` | interactive states to clients |
| `game/scripts/match_settings.gd`, `map_catalog.gd`, `lan_lobby.gd`, `lan_menu.gd`, `hud.gd` | the weather setting (menu, lobby, protocol 10) |
| `game/shaders/terrain.gdshader` | wet ground and puddles |
| `game/tools/bot_test.gd`, `bot_aim_bench.gd` | their open lanes moved between the new spawn walls (same distances) |
| `game/tools/lan_modes_test.gd`, `lan_sync_client.gd` | weather and interactive states over LAN |
| `.github/workflows/ci.yml` | the world test |
| `README.md`, `CLAUDE.md`, `docs/ROADMAP.md` | updated |

## 4. New assets and licences

**All third-party assets are from Poly Haven, CC0 1.0** (public domain, no
attribution required). Fetched by `tools/env/fetch_phase23.py`.

| Asset | Use | Windows | Browser |
|---|---|---|---|
| road_damaged | Industrial: cracked asphalt | **4K** colour and normal, 2K ARM | 1K |
| forest_leaves_02 | Woodland: leaf litter | 2K colour, normal, ARM | 1K |
| mud_forest | Woodland: mud, hollows | 2K | 1K |
| gravel_concrete | Industrial: gutters, yard edges | 2K (ARM made from its AO and roughness maps) | 1K |
| fern_02, dry_branches_medium_01, dead_tree_trunk, tree_stump_02 | Woodland forest floor, logs | full mesh (the trunk and stump simplified to 25 to 40 %), 1K maps | simplified (4 to 40 %), 512 maps |
| utility_box_01/02, metal_trash_can, fire_hydrant, security_light, exterior_aircon_unit, covered_car, cement_bag, rusted_wheel_rim_01, industrial_caged_sconce | Industrial street furniture | full mesh (the hydrant simplified to 25 %), 1K maps | simplified, 512 maps |
| ammo_box, portable_generator, portable_searchlight | Compound military kit | 1K maps | 512 maps |
| pine_branch_albedo.png | Woodland conifer branches | 1024 x 512 | 512 x 256 |

- **The pine branch texture** is original work made for Iron Line by
  `tools/env/make_pine_branch.py`. No third-party source.
- **Simplification:** glTF-Transform (MIT), `simplify` with the ratios in the fetch
  script.
- **Repository size:** about **128 MB** added (230 files). Within the 150 MB agreed:
  the forest floor stays at its existing 2K, because a 4K copy would have added 36 MB
  more.
- **Platform split:** Windows-only and browser-only copies are kept out of the other
  platform's export by the existing filters (`env_hq`, `props_hq` / `env`,
  `props_web`).

## 5. Texture resolutions

| Material | Windows | Browser |
|---|---|---|
| Compound ground (Phase 9) | 4K main layers, 2K others | 1K |
| Industrial streets (`road_damaged`) | **4K** | 1K |
| Industrial yards and streets' other layers, Woodland forest floor, leaves, mud, roads | 2K | 1K |
| Block materials (walls, containers...) | 2K with ARM | 1K |
| Props | 1K | 512 |

## 6. Lighting

- **Compound:** a clear, warm afternoon (unchanged), now with a thin cloud layer.
- **Industrial:** overcast by default, with grey sky, soft shadows, more ambient light,
  and lit windows in the town.
- **Woodland:** misty by default, with fog capped for visibility, and volumetric fog
  on Forward+.
- **Indoors (Forward+):** reflection probes in the buildings, warehouse lamps, lamps
  over the woodland doors.
- **Forward+ effects:** ambient occlusion, reflections and glow per quality (section 2).
- **Not added:** no baked lightmaps; the maps are generated in code at load, so there
  is nothing to bake ahead.

## 7. Map layout and bot navigation

- **Spawn screens:** one blast wall per spawn point on every map (section 2).
- **Measured after:**
  - spawn-to-spawn sightlines: 0;
  - spawns on the navigation mesh, none inside cover;
  - from each spawn, bots reach every zone and the other team's spawns;
  - in a 12-second bots-only match on each map, every bot moves off its spawn.
- **New colliders (Industrial props, blast walls)** are built before the navigation
  bake, so bots path round them.
- **Doors** are added after the bake (doorways stay open in the mesh) and open for
  anyone approaching.
- **Visual-only dressing** (ferns, branches, clutter against walls, towers outside) has
  no collision, so it neither blocks nor hides anyone.
- **Not changed:** the maps' other cover, buildings, zones, spawn points and routes.

## 8. Performance

Measured with `perf_bench.gd` (headless, CPU only, the player and 9 bots), on this
branch and on `main` at `8026ee5`, on the same machine.

| | `main` | This branch |
|---|---|---|
| Map build and navigation bake (no match) | Compound 1,705 ms, Industrial 810, Woodland 1,185 | 680, 1,563, 1,435 |
| Match load | 493 to 1,100 ms | 674 to 1,474 ms |
| CPU frame time, average (9 map and mode cases) | 1.26 to 1.91 ms | 1.38 to 2.65 ms |
| CPU frame time, 99th percentile | 2.85 to 4.16 ms | 3.01 to 4.88 ms |
| Bot AI, ms per second | 7.1 to 18.1 | 10.3 to 25.8 |
| Leaks over repeated matches | none (orphan nodes +0) | none (orphan nodes +0) |

- **CPU cost:** a match costs 0.1 to 0.7 ms more per frame on the CPU (Woodland
  domination is the highest, at 2.65 ms average), well within a 16.7 ms frame at
  60 fps. The increase comes from:
  - bots pathing round the new blast walls (bot AI time up 1 to 8 ms a second);
  - the new props and dressing;
  - the interactive objects' door check, ten times a second.
- **Load time:** Industrial and Woodland take 0.6 s longer, for the new geometry,
  ground masks, model bounds and textures.
- **Memory is not comparable here.** With the headless renderer, Godot decodes
  textures into ordinary memory, so the new textures count in full: about 135 to
  155 MB more per map (Industrial's 4K road texture alone is about 170 MB uncompressed).
  On a GPU, the Windows textures use VRAM compression (BPTC/S3TC with mipmaps,
  checked by `release_test`), about a quarter of that.
- **GPU cost is not measured:** no real GPU was available. Forward+ was rendered with
  a software Vulkan driver for screenshots only. Its effects follow the quality
  presets, so Low keeps all of them off.
- **What keeps it cheap:**
  - MultiMesh pines, about 1,200 triangles each;
  - shared materials (one ground material per map, one facade material per wall kind);
  - visibility ranges on all dressing;
  - Godot's automatic LOD on the scanned models, and simplified copies in the browser;
  - one cloud dome;
  - rain particles only round the camera, scaled by quality;
  - no physics on decorative or broken objects;
  - the existing occluders and frustum culling.

## 9. Tests

### New: `tools/world_test.gd` (CI), 67 checks

| Area | Checks |
|---|---|
| Weather rules | the six weathers; "map" and unknown values; every map's default; the match setting; the LAN lobby (accepted, carried to the match, unknown refused); protocol 10; the fog cap |
| Weather in game | for each weather on the Compound: soldiers visible at 40 m (fog within the cap); rain only when it rains; wetness as set. Industrial's default (overcast) is darker than a clear sky; Classic has no weather |
| Each map (Compound, Industrial, Woodland) | loads with its interactive objects; the ground solid at floor level everywhere off cover (every 4 m); walls stop shots; the player stands on the ground at spawns; spawns on the navigation mesh, none inside cover; **no spawn-to-spawn sightline**; blast walls present; bots can reach every zone and the other spawns; the blended ground (Industrial, Woodland) with its mask; in a 12-second bots-only domination match every bot moves |
| Interactive | Woodland's 2 doors, 4 windows, 2 lamps; a shot breaks a window (shards), which then stops nothing; a shot puts a lamp out; each breaks once; a door opens for a soldier (stops blocking) and shuts after; the navigation mesh goes through the doorway (4.1 m); a new match has the same objects in the same order, all intact; a client applies the host's states at once and never breaks anything itself |
| Graphics | Forward+ effects per quality as specified (none in the browser); off when not on Forward+ |

### Changed tests

- **`lan_modes_test`** (34 checks, 4 new):
  - both computers have the host's weather;
  - the client built the same interactive objects;
  - a window and a lamp the host breaks break on the client too, and nothing else
    changes.
- **`lan_sync_client.gd`:** reports the weather and the interactive states.
- **`bot_test`, `bot_aim_bench`:** their open-ground lanes were at x = -15 (and one at
  x = 0), now behind or inside the new spawn blast walls. They moved to x = 3, between
  the walls, at the same distances. The checks themselves are unchanged.

### Results

All 31 game suites (single player with `--fixed-fps 60`, LAN in real time, as CI) and
the server's tests:

| Suite | Checks | | Suite | Checks |
|---|---|---|---|---|
| smoke | 100 | | progression | 82 |
| bot | 39 | | loadout | 95 |
| match | 44 | | challenge | 95 |
| weapons | 41 | | **world (new)** | 67 |
| progress | 33 | | audio | 34 |
| profile store | 50 | | LAN | 105 |
| authority | 69 | | LAN process | 15 |
| results | 73 | | LAN sync | 75 |
| environment | 41 | | LAN combat | 77 |
| UI | 43 | | LAN bots | 58 |
| net sync unit | 18 | | LAN attachments | 32 |
| maps and modes | 109 | | LAN results | 58 |
| release | 31 | | LAN stability | 60 |
| weapon visuals | 265 | | LAN modes | 34 |
| attachments | 90 | | server (`npm test`) | 12 |
| ADS | 60 | | | |
| arsenal | 57 | | | |

- **All passed.**
- **The first full run caught three problems, all fixed:**
  - `release_test` found the new Windows textures weren't GPU-compressed with
    mipmaps. Their import settings now match the other Windows assets.
  - `release_test` found the Industrial doors used the woodland plank material, which
    leaked into that map's cache. They now use the map's steel.
  - `lan_modes_test` had a typing error in its new check.

  The release and LAN modes tests were then run again (31 and 34 checks), and so were
  the world and maps-and-modes tests after the door change (67 and 109).
- **Godot import:** `--import` completed with no script errors. The "Parameter "t" is
  null" lines while importing glTF files are Godot's own, seen in earlier phases too.
- **Visual checks:** screenshots of every map from fixed cameras (`map_shots.gd`),
  before and after, inspected:
  - with Compatibility (software OpenGL, 1920x1080);
  - with **Forward+** (software Vulkan, Mesa lavapipe, 1600x900), in clear and heavy
    rain.

  Nothing was run on Windows or a real GPU, and no physical LAN test was possible
  here.

![Industrial, before and after](images/phase23/industrial_before_after.jpg)

![Woodland, before and after](images/phase23/woodland_before_after.jpg)

![Compound, before and after](images/phase23/compound_before_after.jpg)

![Weather (Forward+)](images/phase23/weather_compound.jpg)

![Industrial overcast and Woodland in heavy rain (Forward+)](images/phase23/weather_industrial_woodland.jpg)

![A spawn, before and after the blast wall](images/phase23/spawn_screen.jpg)

## 10. Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck` (539.6 MB; it was 397.7 MB in Phase 21, so about 142 MB
  more: the new Windows textures, GPU-compressed with mipmaps, and models).
  - The export preset is unchanged. The renderer comes from `project.godot`: Forward+,
    with Godot's OpenGL fallback.
  - Not run on Windows here.
- **Browser:** exported (`index.pck` 74.3 MB, up from 67.2 MB), packaged as CI does,
  and played in Chromium:
  - reached the menu in 31 s after downloading 80.1 MB;
  - the menu shows the Weather choice beside the map;
  - a match started;
  - settings were kept across a reload;
  - no errors in the console;
  - browser memory 1.2 GB at the menu and 2.5 GB in a match.
- **A browser size fix during the export:** the first web export was 104 MB, because
  the new browser textures were imported lossless. They now use lossy compression like
  the existing browser textures.
- **The browser renders with Compatibility,** as before: no Forward+ effects, simpler
  models, 512-pixel prop textures.
- **Launcher:** unchanged, not rebuilt.

## 11. Known limitations

- **Forward+ was only tested with a software Vulkan driver** (Mesa lavapipe): the
  screenshots are real Forward+ renders, but no frame rate was measured on a real GPU,
  and nobody has played it on Windows. The OpenGL fallback for GPUs without Vulkan or
  Direct3D 12 is Godot's own; it was not tried on such a GPU.
- **Windows are decorative:** a wall stands behind each one, so breaking it opens
  nothing. Doors exist only where listed.
- **Rain:**
  - no splashes and no rain sound;
  - indoors means inside a map's building boxes, so rain can show under an awning.
- **No baked lighting:** the maps are generated in code.
- **No terrain relief inside the play areas:** they stay flat, to keep collision,
  cover heights and navigation as tested. Relief is outside the walls (Compound).
- **Distant pines:** on Low and Medium the far forest keeps the older conifers.
- **The edited maps** (spawn walls, Industrial props) change cover near the spawns, so
  two bot test lanes were moved (section 9). They haven't been playtested by people.

## 12. Manual testing (Windows)

1. Start the game, Single Player: the **Weather** choice is beside the map. Play each
   map on "Map default", then Heavy rain and Fog.
2. Look for:
   - clouds, and rain streaks that stop indoors;
   - wet, darker ground with puddles;
   - soldiers still visible across the map in fog.
3. **Woodland:** the new pines, ferns and the scanned logs.
4. **Industrial:** road lines, crossings, cracked asphalt, the town's windows, the
   street furniture.
5. **Compound:** the guard towers and the military kit.
6. Walk up to a woodland building's side door, or a warehouse's back door: it opens,
   and closes after you leave. Bots go through too.
7. Shoot a warehouse window (high on the outer walls), a warehouse lamp, the lamp over
   a woodland door, and a small crate on cover.
8. Spawn on each map: a concrete blast wall in front of you, and no view of the other
   spawn.
9. Pause > Graphics: Low to Ultra. Ambient occlusion, reflections and volumetric fog
   should appear as listed in section 2, with a steady frame rate on your GPU.
10. LAN, two PCs: the host picks a weather in the lobby, and both see it. A window one
    player breaks is broken for the other, including a player who joins later.
11. Check at 1080p and 1440p.
