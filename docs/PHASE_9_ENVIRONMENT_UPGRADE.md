# Phase 9: environment graphics and realism

Branch `claude/phase-9-environment-upgrade`, from `main` at `2673be0` (Phase 8 merged).

**Platforms:** Windows is the primary platform; the browser is secondary. Windows gets
the high-detail assets and the best look the desktop can afford. The browser gets
optimised copies, and none of the Windows-only assets are in its download.

## 1. Graphics audit (before this phase)

| Area | What there was |
|---|---|
| Maps | Two, built in code: the training ground (`range_level.gd`) and the arena "Compound" (`arena_level.gd`), the only map for matches and LAN |
| Terrain | None: a flat 70 × 70 m box under a 60 × 60 m walled yard; nothing outside the walls (sky below the horizon) |
| Buildings | Boxes (`level_kit.gd`), triplanar Poly Haven textures tinted by colour; a normal map on 2 of 6 textures; no roughness or AO maps |
| Vegetation | None |
| Props | Quaternius CC0 models (crates, barrels, vehicles, tent...) |
| Lighting | One sun, 2-split shadows to 70 m, 2048 shadow map; a procedural sky; ambient light from the sky; light fog; filmic tonemapping |
| Renderer | GL Compatibility: no SSAO, SSR or SDFGI; MSAA 2x |
| Graphics settings | None (only field of view) |
| Bottlenecks | Few: about 300–500 draw calls and 40,000–75,000 primitives; nothing was costly |

**Selected map: the Compound.** It's the only map used by matches and LAN. The
training ground is unchanged.

## 2. What changed

| Part | Windows (primary) | Browser (secondary) |
|---|---|---|
| Ground | A terrain shader blending cracked earth, gravelly sand, withered grass and stony ground (paths, the area round the building, grassy patches, rocks) with height-aware blending, a rotated second copy of each layer against tiling, large-scale brightness variation, normal maps. **4K** for the two main layers, **2K** for the others. | Same shader, 1K textures; Low turns off normal maps and the anti-tiling |
| Buildings, walls, containers, barriers, sandbags, parapets | Physically based materials: **2K** colour, normal and **ARM** (ambient occlusion and roughness) maps | 1K colour, 512 normal and roughness maps |
| Grass | Short dry grass tufts (made in code, wind sway, no collision) where the ground is grassy: about 2,100 (Low) to 5,500 (Ultra) | None on Low, about 2,600 (Medium) and 4,900 (High) |
| Pebbles | Small stones on gravel and stony ground | Medium and High |
| Outside the walls | Land rising into hills and a ridge on the horizon; quiver trees, dead trunks, bushes and boulders. **Poly Haven's full-detail models** (15,000 to 150,000 triangles, 2K textures) near the camera, with Godot's automatic LOD; simplified copies (about 900 to 1,600 triangles) beyond a quality-dependent distance | The simplified models only, batched (MultiMesh) |
| Sky and light | A deeper sky, a lower and warmer sun (longer shadows), dusty haze, warm bounce light in the shade, slightly more contrast | Same |

**Unchanged:**
- the layout, every collider and the navigation mesh;
- spawn points, cover points, props and the character models;
- weapons, networking and gameplay.

All dressing (grass, pebbles, land, plants, rocks) has **no physics bodies at all**.
Everything is placed from fixed seeds, so every computer shows the same scene.

## 3. Graphics settings

Pause menu > **Graphics** (and **Arena look**: Upgraded or Classic). Applied at once,
saved in `settings.cfg` (`[video] quality`, `environment`).

| Windows | Low | Medium (default) | High | Ultra |
|---|---|---|---|---|
| Shadow map, distance, splits | 2048, 50 m, 2 | 2048, 70 m, 2 | 4096, 110 m, 4 | 8192, 170 m, 4 |
| MSAA | off | 2x | 4x | 8x |
| Grass density, draw distance | 0.4, 25 m | 0.8, 40 m | 1.15, 55 m | 1.6, 75 m |
| Plants and rocks outside | 0.6, to 260 m | 0.85, to 380 m | 1.0, to 520 m | 1.4, to 650 m |
| Full-detail models within | 45 m | 80 m | 130 m | 220 m |
| Plant shadows | off | trees and rocks | + bushes | + bushes |
| Terrain normal maps, anti-tiling | on, off | on, on | on, on | on, on |

| Browser | Low (default) | Medium | High |
|---|---|---|---|
| Shadow map, distance | 1024, 40 m, 1 | 2048, 70 m, 2 | 4096, 100 m, 4 |
| MSAA | off | 2x | 4x |
| Grass | none | 0.5, 28 m | 1.0, 45 m |
| Plants outside | 0.35, to 140 m | 0.7, to 220 m | 1.0, to 400 m |
| Terrain normal maps, anti-tiling | off | on | on |

- **Choosing the set:** the platform's assets are picked automatically (`OS.has_feature("web")`).
- **Ultra from Windows in a browser:** a `settings.cfg` saying Ultra, copied to a browser, means High.
- **Classic at Medium** is exactly the look before Phase 9 (tested: sky, sun, fog, shadows, MSAA, materials).
- **Command line** (for screenshots and benchmarks): `--iron-line-quality=<q>`,
  `--iron-line-environment=classic|upgraded`, `--iron-line-assets=web` (the browser
  set on the desktop).

## 4. Platform-specific assets

| Folder | Platform | Contents | Git size |
|---|---|---|---|
| `game/textures/env_hq/` | Windows | 8 Poly Haven texture sets: 2K (4K colour and normal for dry ground and gravelly sand), ARM maps for the 5 block materials | 53.5 MB |
| `game/models/nature_hq/` | Windows | 7 Poly Haven models at full detail with 2K textures | 78.0 MB |
| `game/textures/env/` | browser | the same 8 sets at 1K/512, roughness maps | 5.0 MB |
| `game/models/nature/` | browser, and Windows' distant copies | the same 7 models simplified (glTF-Transform) to about 900–1,600 triangles, 512 px textures | 2.2 MB |

**Export filters** (`export_presets.cfg`, checked by `environment_test.gd`): the Web
preset excludes `textures/env_hq/*` and `models/nature_hq/*`; the Windows preset
excludes `textures/env/*`.

**Model fixes:**
- **The bush:** Poly Haven's glTF uses a JPEG colour map for its leaf cards, so they
  rendered as solid quads. Poly Haven's separate alpha map was merged into a PNG, and
  the leaves set to alpha masking (cheaper than blending, and they cast shadows).
- **Quiver tree 01:** its leaves are geometry, so blending was turned off (opaque).

Textures Godot extracts from the GLB files on import are not in Git: they're made
again on every import, and the GLB files are the source (`.gitignore`).

| Build | Phase 8 | Phase 9 |
|---|---|---|
| `IronLine.pck` (Windows) | 4.3 MB | 358.9 MB |
| Windows portable ZIP | 70 MB | 421.3 MB (update package 389.5 MB) |
| `index.pck` (browser) | 4.3 MB | 32.2 MB; no Windows-only file inside (checked) |

**Browser data over Cloudflare's limit:** the browser's `index.pck` (33.8 MB) is over
Cloudflare Pages' 25 MiB per-file limit, and its compressed textures don't gzip
(32.2 to 31.8 MB). CI splits it into parts under 20 MiB (`index.pck.000`, `.001`,
plus `index.pck.parts`), and `web/wasm-gz.js` joins them in the browser. Godot gets
the identical file, so this works whatever the size. Tested with the real web build
in a browser.

Most of the Windows size is GPU-compressed textures with their mipmaps. The four 4K
ground maps are about 100 MB; the models' 2K textures are most of the rest.

**Sources and licences:** Poly Haven, CC0 1.0. Every asset, with its authors and
links, is in `CREDITS.md`.

## 5. Loading without stalling

On a cold start, loading the Windows assets takes seconds (measured: about 2 s for the
4K terrain textures, 1.3 s for the block textures, 3.9 s for the full-detail models).
A computer whose main thread stops that long can lose its LAN connection (the timeout
is 6 to 10 s). This was seen in testing.

**Fix:**
- **At the menu:** loading starts in the background (`EnvironmentKit.preload_assets()`).
- **In a match:** a level is built at once with the original look. Collision,
  navigation and gameplay are ready immediately; the upgraded look switches in when
  its assets are loaded (`arena_level.gd` `apply_environment()`, `_process`).
- **Measured on the cloud machine:**
  - first match straight after start-up: about 8.3 s (synchronously; now the match
    starts and the look follows);
  - first match after 10 s at the menu: 1.0 s;
  - building the arena once everything is loaded: 0.7 s.
- **Kept in memory:** loaded models stay cached for later matches.
- **Exceptions:** tests, screenshots and the benchmark load synchronously
  (`EnvironmentKit.synchronous`).

## 6. Performance

### How it was measured

- **Machine:** the cloud container. Intel Xeon @ 2.10 GHz, 4 threads, **no GPU**:
  llvmpipe (Mesa 25.2.8, OpenGL 4.5) software rendering under Xvfb. Window
  1920 × 1080, V-Sync off.
- **What it means:** frame times here say nothing about a gaming PC; only the
  comparisons (classic and upgraded, one quality and the next) and the counts (draw
  calls, primitives) carry over. llvmpipe's "video memory" also doesn't predict a
  real GPU: it reports about 580 MB even for the classic look, which on a GPU uses
  little.
- **Real hardware:** with no Windows PC or GPU available, there are no real FPS or
  VRAM numbers yet. Run the built-in benchmark on your PC (section 7).

### Windows assets (`--iron-line-benchmark`, 5v5 match, six fixed views, 3 s each)

| Look | Quality | FPS | Frame ms avg | p95 | p99 | Draw calls | Primitives | "VRAM" (llvmpipe) | RAM (Godot static) |
|---|---|---|---|---|---|---|---|---|---|
| upgraded | Low | 5.6 | 179.6 | 211.8 | 224.2 | 427 | 98,017 | 1,043 MB | 56 MB |
| upgraded | Medium | 1.9 | 531.6 | 607.5 | 608.6 | 518 | 231,818 | 1,055 MB | 59 MB |
| upgraded | High | 1.6 | 642.1 | 706.9 | 803.5 | 947 | 723,599 | 1,062 MB | 58 MB |
| upgraded | Ultra | 1.0 | 975.9 | 1,152.2 | 1,216.5 | 1,873 | 2,036,814 | 1,062 MB | 60 MB |
| classic | Low | 16.6 | 60.2 | 73.2 | 79.3 | 353 | 43,436 | 564 MB | 54 MB |
| classic | Medium | 10.3 | 97.3 | 124.5 | 156.0 | 371 | 47,427 | 576 MB | 54 MB |
| classic | High | 8.2 | 122.5 | 149.5 | 153.0 | 532 | 72,067 | 588 MB | 54 MB |
| classic | Ultra | 6.7 | 148.3 | 172.4 | 177.0 | 573 | 76,013 | 588 MB | 54 MB |

### Browser assets (`--iron-line-assets=web`, same conditions)

| Look | Quality | FPS | Frame ms avg | p95 | Draw calls | Primitives | "VRAM" | Load (first) |
|---|---|---|---|---|---|---|---|---|
| upgraded | Low | 10.2 | 97.7 | 123.7 | 346 | 87,378 | 124 MB | 1.3 s |
| upgraded | Medium | 3.3 | 307.5 | 348.4 | 416 | 143,337 | 136 MB | 0.7 s |
| upgraded | High | 2.5 | 404.7 | 454.9 | 679 | 479,149 | 149 MB | 0.7 s |
| classic | Low | 19.3 | 51.9 | 65.5 | 326 | 42,475 | 89 MB | 0.3 s |
| classic | Medium | 9.4 | 106.1 | 128.2 | 345 | 44,584 | 101 MB | 0.3 s |
| classic | High | 7.6 | 132.2 | 168.8 | 524 | 75,226 | 114 MB | 0.3 s |

### Reading the numbers

- **Measured:** upgraded Windows Medium draws about 520 calls and 230,000 primitives;
  Ultra about 1,900 calls and 2.0 million primitives. Shadow passes are counted; Ultra
  draws four shadow splits of the full-detail trees.
- **Measured (llvmpipe only):** where the software renderer's time goes, upgraded
  Medium, browser assets:
  - MSAA: about half;
  - the dressing: about half;
  - the terrain shader's normal maps and anti-tiling: about 10%;
  - the outer land: the largest part of the dressing, because it covers much of the
    screen. It now skips normal maps and the second sample.
- **Estimate, not measured:** these counts are well within what current gaming GPUs
  draw at 1080p and 60 FPS. GL Compatibility's per-draw-call cost makes about 1,900
  draws on Ultra the part most worth checking on real hardware. If Ultra misses 60
  FPS, the first levers are its 8x MSAA, 8192 shadow map and 220 m full-detail range.
- **LAN host CPU:** measured with `lan_bots_bench.gd`, headless (dressing is never
  rendered there); the clients run the classic look, so they don't compete for this
  machine's 4 cores while loading their own assets.

  | Players + bots | 2 + 0 | 2 + 4 | 2 + 8 | 4 + 6 | 5 + 7 (12) |
  |---|---|---|---|---|---|
  | Host classic | 12% | 20% | 28% | 25% | 29% |
  | Host upgraded, Windows assets | 52% | 23% | 29% | 28% | 32% |
  | Physics ms/frame (classic, upgraded) | 1.1, 1.4 | 4.2, 5.0 | 5.0, 4.4 | 5.1, 4.7 | 5.5, 5.2 |

  The 52% is the first match after start-up: the host is loading the Windows assets in
  the background while it plays. After that the upgraded host costs the same as the
  classic one, within run-to-run noise.

  With every client also loading the Windows assets at once on the same 4-core machine,
  the host's physics time doubled in the larger matches, from CPU contention. That
  doesn't happen on separate PCs.

## 7. Measuring on your Windows PC

```
IronLine.exe -- --iron-line-benchmark
```

- **What it runs:** every quality, upgraded then classic, 5 s per view, at a
  1920 × 1080 window.
- **Options:** `--iron-line-benchmark=ultra` (one quality),
  `--iron-line-benchmark-seconds=8`, `--iron-line-benchmark-resolution=2560x1440`.
- **Output:** the CPU and GPU names, FPS, frame time (average, 95th and 99th
  percentile), draw calls, primitives, VRAM and RAM. It's printed and saved to
  `%APPDATA%\IronLine\benchmark-<date>.txt`, then the game quits. It never changes the
  profile or the saved settings.
- **Better VRAM numbers:** the VRAM figure is Godot's own count; for the driver's
  view, watch Task Manager > Performance > GPU > Dedicated memory during the run.

## 8. Tests

| Suite | Result |
|---|---|
| smoke | 83 checks passed |
| bot | 39 |
| match | 44 |
| weapons | 41 |
| progress | 33 |
| profile_store | 50 |
| authority | 69 |
| results | 69 |
| **environment** (new, in CI) | 41 |
| net_sync_unit | 17 |
| lan | 105 |
| lan_process | 15 |
| lan_sync | 71 |
| lan_combat | 77 |
| lan_bots | 58 (12-soldier matches) |
| lan_results | 53 |
| lan_stability | 60 (twice) |

All the game suites ran with the upgraded look as the default.

**`environment_test.gd`** checks:
- **Gameplay unchanged:**
  - the same 55 colliders in classic and upgraded, on both asset sets;
  - the same navigation mesh: 384 vertices, 404 polygons, identical hash;
  - the same spawn and 354 cover points;
  - no physics in the dressing;
  - no blocked spawn point;
  - no grass on spawns;
  - deterministic placement.
- **Looks and assets:**
  - every asset loads;
  - the classic look is the original;
  - switching style mid-match changes no collider;
  - a level waiting for its assets shows the original look;
  - Windows uses 4K/2K and ARM textures and the full-detail models;
  - the browser never loads them;
  - the export filters keep the two sets apart.
- **Settings:**
  - per-quality dressing and settings, applied in a running game;
  - Ultra on Windows and High in the browser;
  - settings saved and loaded;
  - an older `settings.cfg` without the new keys still loads.

**Multiplayer:**
- the LAN suites pass on the upgraded map (2 players, players and bots, 12 soldiers);
- a classic host with upgraded clients played through `lan_bots_bench.gd`;
- the look is local to each computer.

**Exports and the package:**

| Check | Result |
|---|---|
| Windows build and package (`package_windows.sh`) | succeeded; package checks pass |
| `server/` `npm test` | 12/12 |
| `release_check.py` (no test scripts or secrets in the `.pck` files) | ok |
| The launcher against the real package | passes |
| Web export | succeeded |
| Browser (Playwright, the real web build) | a match starts on the upgraded Compound; no errors |

## 9. Before and after

In `docs/images/phase9/`, from identical camera positions (rendered with llvmpipe at
1280 × 720):
- `*_classic_vs_windows_high.jpg`: classic (left) and upgraded Windows High (right),
  for all seven views;
- `*_windows_low_medium_high_ultra.jpg` and `*_browser_low_medium_high.jpg`: the
  quality levels;
- re-render any of them with `tools/environment_shots.gd` (see its header).

## 10. Changed files

**New:**
- `game/scripts/graphics.gd`, `environment_kit.gd`, `benchmark.gd`;
- `game/shaders/terrain.gdshader`, `grass.gdshader`;
- `game/textures/env/`, `env_hq/`, `game/models/nature/`, `nature_hq/`;
- `game/tools/environment_test.gd`, `environment_shots.gd`;
- `docs/PHASE_9_ENVIRONMENT_UPGRADE.md`, `docs/images/phase9/`.

**Changed:**
- `game/scripts/arena_level.gd`: `apply_environment()`, after the unchanged build;
- `main.gd`: `apply_graphics()`, background preloading, the benchmark switch;
- `hud.gd`: the Graphics and Arena look rows;
- `settings.gd`: two `[video]` keys;
- `game/export_presets.cfg`: platform filters;
- `game/tools/screenshot.gd`: synchronous loading;
- `.github/workflows/ci.yml`: the environment test, a longer time limit;
- `.gitignore`: textures extracted on import;
- `CREDITS.md`, `README.md`, `CLAUDE.md`, `docs/ROADMAP.md`.

## 11. Limitations and open items

- **No real hardware measurements:** no Windows PC or GPU was available. Real
  1080p/60 FPS, VRAM and RAM numbers need the built-in benchmark on a gaming PC.
  Ultra is untested on real hardware and may need tuning (section 6).
- **Repository size:** about 140 MB of new assets, most of them Windows-only. Git LFS
  would keep clones lighter; not set up.
- **Windows download:** 421 MB. That follows the Windows-first priority: the
  quality wasn't reduced to shrink the ZIP.
- **Cold first match:** the very first match after starting the game can show the
  original look for a few seconds while the Windows assets finish loading (never a
  stall).
- **Buildings:** the building shapes are the same boxes, since the layout and colliders
  may not change. Only their materials are new. Detailed trim, such as door frames or
  roof edges, would need care to stay non-colliding; not done.
- **Inside the walls:** no trees or bushes, because they would hide players without
  stopping bullets. Only short grass and pebbles.
- **Not upgraded:** the training ground keeps its look (only the shared sky and
  lighting change with the style).
- **Renderer:** GL Compatibility (no SSAO or screen-space effects) is kept for the
  browser and the existing setup. A separate Forward+ Windows renderer would allow
  more; that's a larger decision.
