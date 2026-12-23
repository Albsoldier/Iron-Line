# Phase 14: Final optimization and release testing

Branch `claude/phase-14-release-optimization`, from `main` at `c8122c5` (Phase 13
and the crouch-check fix merged). Version **0.2.0**, release candidate 1. Nothing is
published, uploaded, signed or deployed.

**Where this was measured:** a Linux cloud container (Intel Xeon 2.3 GHz, 4 threads),
with **no graphics card**. Graphics run on llvmpipe, Mesa's software renderer, which
draws on the CPU. Its frame rates are far below any real PC and are only useful
relative to each other. Every number below was measured here; none is estimated.
Real Windows PCs and GPUs are still to be tested (see
[RELEASE_CHECKLIST.md](../RELEASE_CHECKLIST.md)).

**Unchanged:**
- the soldiers, animations, weapons, combat, movement, audio, HUD style, profiles,
  progression, LAN architecture and launcher (Phase 10 stays skipped);
- gameplay and bot behaviour, and their balance;
- save formats.

## Executive summary

**Release readiness: a solid release candidate, pending tests on real Windows
PCs.**
- Every automated suite passes:
  - 22 game suites (14 single-player, 8 LAN), the 4 launcher suites and the package
    check;
  - a 12-minute map soak with bots, with no stuck, falling or escaped bots;
  - a 20-minute LAN soak, with no disconnects and no lost results.
- The Windows and browser builds export and run.

**Biggest change: memory.**
- **Compressed textures:** the Windows textures were imported uncompressed and
  without mipmaps. They are now GPU-compressed with mipmaps, and High and Ultra use
  more anisotropic filtering to keep them sharp. Video memory per map fell by **67 to
  69%** (the Compound on High: 1066 → 333 MB).
- **Faster loading:** a map loads in 0.7 to 1.3 s instead of 1.2 to 8.4 s.
- **Smaller download:** the Windows package shrank by a third (`IronLine.pck` 570 →
  395 MB).
- **Memory released:** a map's assets are released when you play another, and a match
  that has ended is unloaded when you go back to the menu. Before, every map you had
  played stayed in memory.

**CPU:** was not a bottleneck. With the most bots (you + 9), a frame's game logic
costs 0.9 to 1.8 ms of the 16.7 ms a 60 FPS frame allows. Bots think every 0.12 s,
spread over frames. Nothing there needed changing.

**Bugs:** 11 found and fixed: 9 in the game, its build and its tools; 2 in tests. The most visible:
- the in-game benchmark overwrote the player's saved graphics settings;
- finished matches stayed loaded behind the menu;
- two maps loaded some textures in the middle of a match.

**Not verifiable here:** frame rates on real GPUs. On this software renderer,
compressed textures draw 10 to 30% slower, because it decodes every texel in
software. On graphics cards, decoding is done in hardware, and compressed textures
with mipmaps are the standard way to save memory and bandwidth. The benchmark on
real PCs (checklist section 7) will tell.

## Owner decision

**Version:** 0.2.0, labelled "release candidate 1" in the release notes.
- **Why not `0.2.0-rc1`:** the launcher, the package script and the Windows version
  stamp accept three numbers only.
- **If candidate 1 changes,** the next candidate is 0.2.1. No version number is
  reused.
- **The package files keep their standard names** (`IronLine-0.2.0-windows.zip`).
  The launcher and the manifest expect those names, so "RC1" appears in the release
  notes, not in the file names.

## Bugs discovered and fixed

| # | Bug | Found by | Fix |
|---|---|---|---|
| 1 | Running the in-game benchmark changed the player's saved graphics quality (the last preset measured) and remembered match. | The baseline: the settings file changed between runs. | The benchmark saves to its own settings file, and restores the match settings. |
| 2 | Returning to the main menu after a match had ended, or after "Leave match", kept the whole match loaded behind the menu (map, bots, textures) until the next match. The same happened when a LAN host left to the menu. | `release_test.gd`: 7 bots still in the tree after returning. | A match that can't be continued is unloaded, and the training ground goes back behind the menu, as at startup. Pausing, then Main Menu, still keeps the match for Continue. |
| 3 | The upgraded look's caches kept every visited map's materials, models and textures for the rest of the session. | Video memory grew with each map visited (Compound, then Industrial: 1341 MB). | `EnvironmentKit.use_map()` releases the other maps' assets when a map loads or is chosen in the menu. |
| 4 | Background loads started for a map you then didn't play stayed in the loader until another map loaded (25 to 80 resources). | `release_test.gd`'s repeated-match check, which varied from run to run. | `EnvironmentKit.collect_stale()`, called once a second by `main.gd`. |
| 5 | The Woodland Outpost's boulder textures weren't in its asset list, so they loaded synchronously in the middle of a match. A stall like that can drop a LAN connection. | Reading the asset lists. | Added to its list. |
| 6 | The same for the Industrial District's sandbags. | A new `release_test.gd` check: every material kind a map uses must be in its list. | Added. The check now covers every map. |
| 7 | Every Windows-only texture (98) was imported uncompressed and without mipmaps: several times the video memory, and shimmering ground in the distance. Shaders asked for mipmapped sampling that wasn't there. | The baseline: 1 to 1.3 GB of video memory per map. | Compressed with mipmaps; see [Graphics](#graphics-and-memory-optimisation). `release_test.gd` checks every texture. |
| 8 | The launcher's test expected `IronLine.exe` to be 0.1.0, so any version bump would fail CI. | Preparing 0.2.0. | The test reads the game's version (from `game/project.godot`, through its runner), and offers a newer one as the update. |
| 9 | `audio_test.gd`'s "finished sounds are freed" check counted a sound that had finished during the check's frame: it's already queued for freeing but stays in the tree, stopped, until the frame ends. The arena's bots keep firing, so now and then one landed in the snapshot (it failed once under load in Phase 13, and once here). | The final test round. | The check ignores sounds already queued for freeing. 3 of 3 passes after. |
| 10 | Builds differed by machine. The Windows nature models' textures (Phase 9) were extracted from their GLB files by an editor import and git-ignored. A fresh headless checkout, as in CI or on another PC, never extracts them: it embedded them in the models, uncompressed, instead of using the (now compressed) files. A release built in CI would have used more memory than one built here. | Checking that the compression settings survive a fresh checkout (simulated: no import cache, no extracted files). | The extracted textures (69 MB, Windows and browser sets) and their import settings are committed, as Phase 13's props are; `.gitignore` no longer excludes them. `release_test.gd` checks that the models use the files, and fails on a checkout without them (tried). |
| 11 | `lan_combat_test.gd` failed now and then (once here in 4 runs, and in this phase's PR CI; also once in Phase 13). Each duel placed its first player where the previous duel's player could still be standing. The two overlapped, physics pushed them apart at random, and the bystander's body could block the shots: A failed to kill B, or a stray kill happened (in the CI run, the grenade wasn't thrown). | PR CI, then reproduced locally. | Before each duel, everyone else is moved well clear. 6 of 6 passes after. |

**Observed, not reproduced:**
- **Fresh-install errors:** one fresh-install run of the exported game printed two
  engine errors from the headless renderer ("Parameter m is null", "unimplemented
  base type … scene cull"). Five more fresh installs and two existing-profile runs
  printed none. Checklist section 4 includes a first start on real PCs.
- **Industrial memory in the LAN soak:** its second visit used 19 MB more host
  memory than its first, after a Compound match in between. It didn't grow further
  during the match. The repeated-match checks show no growth.

**No stamina:** the game has none (as noted since Phase 12), so there is no stamina
bar to test.

## Graphics and memory optimisation

### Textures (Windows)

98 Windows-only textures: the environment sets (`textures/env_hq`), Phase 9's nature
models (`models/nature_hq`) and Phase 13's props (`models/props_hq`).

| | Before | After |
|---|---|---|
| Import | lossless, no mipmaps (as Phase 9 set it up). Godot's switch to GPU compression on 3D use never applied, because the textures are loaded from code. | GPU-compressed: S3TC (BC1/BC3) for colour, roughness and ARM maps; RGTC (BC5) for normal maps. Mipmaps on all. |
| A 2K colour map in video memory | about 16 MB | about 5.6 MB (with its mipmaps) |
| Anisotropic filtering | 2x on every preset | Low 2x, Medium 4x, High 8x, Ultra 16x (`Graphics.anisotropy()`); the browser 2x |

**Why S3TC rather than BPTC.** BPTC (Godot's "high quality") was tried first, but it
had two costs:
- the import took about 9 minutes, against 9 seconds for S3TC;
- this machine's renderer (and CI's) decodes BPTC so slowly that a single benchmark
  run went from about 2 minutes to over 10.

On these noisy ground and wall textures, S3TC looks the same at play distance.

**Visual comparison:** the map previews, rendered from the same cameras before and
after:
- distant ground is smoother: the old speckle was aliasing, not detail;
- close textures are unchanged;
- on the asphalt, the tiling repeats a little more visibly at a distance.

**The browser keeps its own textures** (1K, lossless and Phase 13's lossy WebP),
unchanged, to keep its download size.

### Releasing assets

- **On map change:** `EnvironmentKit.use_map(map)`, when a map loads or is chosen in
  the menu, drops the other maps' cached materials and models, collects their finished
  background loads, and starts loading this map's.
  - Choosing a map in the menu starts loading it while you set up the rest.
  - Anything still on screen keeps its own reference.
- **In the background:** `collect_stale()`, called by `main.gd` about once a second,
  collects finished background loads: the current map's into the cache, other maps'
  discarded.
- **Back at the menu:** a match that has ended, or that you left, is unloaded.
  - The training ground is rebuilt behind the menu (0.2 s).
  - A paused match stays for Continue.

### Other checks

- **Already efficient, kept:**
  - occlusion culling (box occluders in walls and containers);
  - visibility ranges on dressing and trees;
  - MultiMesh for the pines;
  - Godot's automatic LOD on imported models;
  - boxes-only collision.
- **Particle effects:** muzzle flashes and blasts are short-lived and few; nothing to
  change.
- **Lighting:** the warehouses' lamps cast no shadows.
- **Shadows:** set per preset as before. The far forest casts none (Phase 13).

## Before-and-after measurements

### Graphics, per map and preset

The in-game benchmark (`--iron-line-benchmark`), upgraded look, 1280 x 720, Windows
assets, llvmpipe. Each map and preset ran in its own process: a 5v5 match with the
bots fighting, six views per map, 3 s each. "VRAM" is Godot's own count of video
memory.

| Map | Preset | Load ms before → after | VRAM MB before → after | FPS before → after | 1% low before → after | Draw calls before → after | Primitives before → after |
|---|---|---|---|---|---|---|---|
| Compound | Low | 8,354 → 828 | 1,041 → 308 | 6.0 → 4.8 | 4.4 → 3.8 | 402 → 435 | 98,855 → 97,424 |
| Compound | Medium | 6,141 → 810 | 1,054 → 320 | 2.1 → 1.7 | 1.7 → 1.4 | 495 → 516 | 231,610 → 234,137 |
| Compound | High | 5,184 → 836 | 1,066 → 333 | 1.6 → 1.4 | 1.4 → 1.1 | 964 → 934 | 740,883 → 721,705 |
| Compound | Ultra | 6,035 → 729 | 1,066 → 333 | 1.0 → 1.1 | 0.8 → 0.9 | 1,837 → 1,864 | 2,036,645 → 2,066,699 |
| Industrial | Low | 6,924 → 734 | 1,341* → 162 | 6.6 → 4.9 | 4.9 → 3.8 | 473 → 480 | 76,822 → 80,706 |
| Industrial | Medium | 1,606 → 767 | 595 → 175 | 2.8 → 1.9 | 2.4 → 1.4 | 522 → 505 | 100,178 → 95,583 |
| Industrial | High | 1,744 → 833 | 607 → 187 | 2.4 → 1.9 | 1.8 → 1.6 | 898 → 883 | 183,735 → 180,695 |
| Industrial | Ultra | 1,227 → 715 | 607 → 187 | 2.2 → 1.8 | 1.6 → 1.5 | 991 → 1,015 | 205,932 → 210,095 |
| Woodland | Low | 3,329 → 1,275 | 847* → 146 | 6.3 → 5.3 | 4.8 → 3.9 | 606 → 587 | 175,472 → 168,606 |
| Woodland | Medium | 1,369 → 998 | 509 → 159 | 1.7 → 1.3 | 1.2 → 0.9 | 680 → 628 | 258,698 → 253,249 |
| Woodland | High | 1,635 → 896 | 522 → 171 | 1.2 → 0.9 | 0.9 → 0.7 | 1,177 → 1,229 | 477,293 → 485,572 |
| Woodland | Ultra | 1,736 → 898 | 522 → 171 | 1.0 → 0.9 | 0.7 → 0.8 | 1,306 → 1,333 | 694,578 → 717,191 |

\* Before, the main menu had preloaded the Compound's assets as well, and they stayed
loaded (bug 3).

- **Video memory:** −67 to −69% on every map and preset.
- **Load times:** down by half to nine tenths.
- **Draw calls and primitives:** unchanged, as expected; they don't depend on
  textures.
- **Frame rates here** are 10 to 30% lower, mostly on Low and Medium. That is this
  software renderer decoding compressed texels on the CPU. It isn't a measurement of
  a graphics card; see the executive summary.

**Whole-process memory** (resident, Linux; after):
- Compound: 1.3–1.8 GB;
- Industrial: 0.9–1.0 GB;
- Woodland: 0.9–1.2 GB (it was 1.4–1.6 GB before, on High and Ultra, the only
  "before" figures recorded).

### CPU, per map and mode

`tools/perf_bench.gd`, headless with `--fixed-fps 60`, so frames run back to back and
the real time between frames is what a frame costs. It covers game logic, physics,
navigation and audio mixing, with no drawing. Each match had the most bots single
player allows (you + 9, Hard), measured for 20 s.

| Map | Mode | Frame ms avg before / after | p99 before / after | Bot AI ms per s before / after |
|---|---|---|---|---|
| Compound | TDM | 1.21 / 1.09 | 2.75 / 2.20 | 8.7 / 7.6 |
| Compound | Domination | 1.33 / 1.31 | 3.15 / 3.04 | 9.6 / 9.5 |
| Compound | FFA (7 bots) | 1.39 / 0.96 | 3.17 / 2.17 | 7.8 / 5.5 |
| Industrial | TDM | 1.69 / 1.22 | 3.48 / 2.58 | 11.6 / 9.2 |
| Industrial | Domination | 1.84 / 1.44 | 4.13 / 2.91 | 14.0 / 11.4 |
| Industrial | FFA | 1.34 / 1.03 | 2.85 / 2.25 | 7.5 / 6.2 |
| Woodland | TDM | 1.47 / 1.22 | 3.70 / 2.38 | 12.1 / 10.2 |
| Woodland | Domination | 1.83 / 1.38 | 4.33 / 2.53 | 15.1 / 11.9 |
| Woodland | FFA | 1.31 / 0.97 | 3.17 / 2.04 | 7.5 / 5.7 |

- **Budget:** every case uses under 2 ms of the 16.7 ms a 60 FPS frame allows; p99
  is under 4.4 ms before and under 3.1 ms after.
- **Why "after" is a little lower:** no change this phase targeted game logic. Some of
  the difference is this shared machine's noise: an intermediate run had some cases
  0.3 ms higher. The rest is less memory traffic with smaller textures, a likely but
  unproven cause.
- **Bots:** a bot's decision takes 16 to 33 µs, at most about 8 per frame.

**Empty maps** (the level alone: build and navigation bake, then idle):
- build and bake: 0.5–0.9 s, against 2.3–6.2 s before. The difference is the textures
  loading, not the bake;
- an idle frame: 0.01 ms.

**Static memory** (headless keeps textures in system memory, so this follows texture
size):

| Map | Before | After |
|---|---|---|
| Compound | 1,540 MB | 480 MB |
| Industrial | 1,600 MB | 273 MB |
| Woodland | 1,583 MB | 236 MB |

### Memory over repeated matches

- **`perf_bench.gd`:** 10 consecutive matches, rotating map and mode, back to the
  menu after each:
  - before: static memory +0.0 MB, objects −23, nodes −5, orphan nodes 0, resources
    +0;
  - after: +0.1 MB, +21, +5, 0, +0.

  The match was kept for Continue, the path that existed before. No leak in either.
- **`release_test.gd` (in CI):** 9 matches, leaving each one:
  - no orphan nodes;
  - nodes and objects at the menu flat (at most +2 nodes, +31 objects between visits
    to the same map, varying run to run);
  - resources exactly flat (+0, three runs).
- **LAN soak:** host memory per map stays flat within each match (below).

### Package sizes

| Package | Phase 13 | Phase 14 |
|---|---|---|
| Windows `IronLine.pck` | 570.2 MB | **395.0 MB** |
| Windows update ZIP | 601.4 MB | 363.8 MB |
| Windows portable ZIP | 634.7 MB | 397.1 MB |
| Browser `index.pck` | 67.3 MB | 67.2 MB (unchanged by design), in 4 parts |
| Browser download (measured) | | 73.4 MB |

## Map validation

**`tools/map_soak.gd`:** 120 s of bots-only play (Hard, 4v5) on every map, in team
deathmatch and Domination, sampling every bot each second.

| Map | Mode | Kills | Stuck | Fell through | Outside the walls | Spawn deaths |
|---|---|---|---|---|---|---|
| Compound | TDM | 63 | 0 | 0 | 0 | 0 |
| Compound | Domination | 59 | 0 | 0 | 0 | 0 |
| Industrial | TDM | 40 | 0 | 0 | 0 | 0 |
| Industrial | Domination | 48 | 0 | 0 | 0 | 0 |
| Woodland | TDM | 36 | 0 | 0 | 0 | 0 |
| Woodland | Domination | 41 | 0 | 0 | 0 | 0 |

- **"Stuck":** alive, in a moving state, with a path, but hasn't moved 0.75 m in 12 s.
  The longest still time seen was 8 s, a bot holding a zone.
- **`maps_modes_test.gd` (109 checks)** also checks every map:
  - spawns on the navigation mesh and clear of obstacles;
  - every spawn reaches every zone and the enemy base;
  - balanced route lengths;
  - walled all round;
  - zones on the mesh;
  - the launcher pickup reachable.
- **`release_test.gd`:**
  - every material kind a map uses is preloaded;
  - the exported pack loads every map, in both looks, with nothing missing.
- **Every map supports its modes:** team deathmatch, Domination and free-for-all were
  played on all three in the tests and soaks.

## Multiplayer test results

All on one machine: the real game as host and real game processes as clients, over
127.0.0.1. Final round:

| Suite | Checks | Covers |
|---|---|---|
| `lan_test` | 105 | lobby, settings validation, discovery packets, protocol |
| `lan_process_test` | 15 | separate processes joining, leaving |
| `lan_sync_test` | 75 | spawning, movement, prediction, jumping, crouching, weapons, forgery, pausing |
| `lan_combat_test` | 77 | hits, damage, health, kills, scores, grenades, lag compensation, respawns |
| `lan_bots_test` | 58 | host-run bots, a client leaving, the host leaving |
| `lan_results_test` | 53 | results, XP, abandoning, rejoining |
| `lan_stability_test` | 60 | a full lobby, crashed, slow and stuck clients, closing the game, host leaving |
| `lan_modes_test` | 30 | maps, the countdown, Domination's zones and points |

**`tools/lan_soak.gd -- --minutes=20`** (real time):
- the host plus 2 client processes;
- 5 back-to-back 5-minute matches with bots filling 5v5: Industrial Domination,
  Woodland TDM, Compound Domination, Industrial TDM, Woodland Domination.

Results:
- **0 disconnects;** all 3 players in every minute;
- **20 snapshots per second** per client throughout;
- **both clients got every result;**
- **host memory** per map flat within each match: Industrial 260 MB, Woodland
  241–242 MB, Compound 487 MB. Industrial read 279 MB on its second visit.

**Needs physical PCs:** the Windows Firewall, real Wi-Fi and Ethernet, different
hardware, unplugging a cable, more than 3 machines, and long sessions on real GPUs
(checklist section 6).

## User interface

- **`ui_test.gd`** (43 checks) passes.
- **`ui_shots.gd`** at 1920 x 1080, 2560 x 1080 (21:9), 1280 x 1024 (5:4) and
  1366 x 768: 17 screens each, no errors, and nothing clipped or overlapping. That
  covers the main menu, single-player setup, HUD, scoreboard, pause menu, settings,
  results, profile, LAN browser and lobby, at every size.
- **1280 x 720:** checked in Phase 13 and again in the browser.
- **Presets:** `release_test.gd` checks that each of Low, Medium, High and Ultra
  applies (MSAA, anisotropic filtering, shadow distance) and survives a save and a
  reload.

## Saves and profiles

- **`profile_store_test.gd`** (50 checks) covers:
  - versions 1 and 2 migrating;
  - corrupt, truncated and empty files;
  - backups;
  - the legacy `account.cfg` left alone.
- **Settings:** a damaged `settings.cfg` is kept as a copy, and the defaults load
  (`safe_file.gd`).
- **The exported game:**
  - with an empty data folder (a clean install): it starts with no errors and
    creates its settings;
  - with a version-1 profile in place: it loads, the progress is intact (300 XP, 3
    matches, 2 wins, 30 kills), and the original is kept byte-for-byte as
    `profile.v1.json`;
  - the migrated profile is written at the next save, as designed.
- **Browser:** the settings file is in IndexedDB after a match starts, and is still
  there after a page reload.
- **No save format changed.** Every test used its own files; nothing touched a real
  player's data.

## Automated test results (final round)

All on this phase's final code.

| Suite | Checks | Result |
|---|---|---|
| smoke | 100 | pass |
| bot | 39 | pass |
| match | 44 | pass |
| weapons | 41 | pass |
| progress | 33 | pass |
| profile_store | 50 | pass |
| authority | 69 | pass |
| results | 69 | pass |
| environment | 41 | pass |
| audio | 34 | pass (failed once in the final round, from a race in the test; fixed, then 3 of 3 passes) |
| ui | 43 | pass |
| net_sync_unit | 18 | pass |
| maps_modes | 109 | pass |
| release (new) | 31 | pass |
| lan | 105 | pass |
| lan_process | 15 | pass |
| lan_sync | 75 | pass |
| lan_combat | 77 | pass |
| lan_bots | 58 | pass |
| lan_results | 53 | pass |
| lan_stability | 60 | pass |
| lan_modes | 30 | pass |

**Launcher**, with the 0.2.0 build:

| Suite | Result |
|---|---|
| `launcher_test` | 17/17; it reads 0.2.0 from `IronLine.exe` and offers 0.3.0 as an update |
| `update_test` | 35/35 |
| `reliability_test` | 21/21 |
| `repair_test` | 19/19 |
| `package_check` | 9/9 |

**Tools (not in CI):**
- `map_soak` (12 minutes of game time): 0 problems;
- `lan_soak` (20 minutes): no problems;
- `perf_bench`: no growth.

## Windows export

- **The build:**
  - `tools/build_windows.sh release`, `build_launcher_windows.sh release` and
    `package_windows.sh`;
  - `IronLine.exe` stamped 0.2.0 (the launcher reads it).
- **Release check:** ok. `IronLine.pck` has 679 files and 60 scripts, with no
  `tools/` and no secrets.
- **The exported pack:**
  - it starts headless with no errors;
  - its benchmark loads all three maps, in both looks, with nothing missing and
    nothing left in use at exit;
  - a clean install and an existing profile were both tested (above).
- **Not run here:** `IronLine.exe` itself (no Windows, and Wine doesn't run in this
  container).

## Web export

- **The export:** works; `index.pck` is 67.2 MB in 4 parts, and every file is under
  25 MiB.
- **Headless Chromium** (software WebGL):
  - downloaded 73.4 MB, and reached the menu in about 30 s;
  - a Domination match starts with the countdown and the zone chips;
  - no script errors;
  - settings persist across a reload.
- **Browser memory:** all Chromium processes together used 1.2 GB at the menu and
  2.4 GB in a match. Here the GPU process is software and holds every texture in
  system memory, so a real browser on a real GPU will use less.
- **Audio:** the browser set loads with no errors. Listening wasn't possible here.
- **Input:** mouse lock can't be tested automatically; it is on the checklist.

## Files added and modified

**New:**

| File | What |
|---|---|
| `game/tools/release_test.gd` | release-candidate checks, in CI |
| `game/tools/perf_bench.gd` | CPU and memory benchmark |
| `game/tools/map_soak.gd` | map soak |
| `game/tools/lan_soak.gd` | LAN soak |
| `RELEASE_CHECKLIST.md` | the checklist for the first public Windows release |
| `docs/PHASE_14_RELEASE_OPTIMIZATION.md` | this file |

**Changed:**

| File | Change |
|---|---|
| `game/scripts/environment_kit.gd` | `use_map`, `release_except` and `collect_stale`; the asset-list fixes |
| `game/scripts/battle_level.gd` | `use_map` on load |
| `game/scripts/main.gd` | unloading a finished match at the menu; collecting background loads |
| `game/scripts/hud.gd` | choosing a map loads its look |
| `game/scripts/graphics.gd` | anisotropic filtering per preset |
| `game/scripts/benchmark.gd` | `--iron-line-benchmark-look`, 1% low, process memory, its own settings file |
| `game/project.godot` | 0.2.0 |
| `release/RELEASE_NOTES.txt` | release candidate 1 |
| `launcher/tools/launcher_test.gd`, `run_launcher_test.sh` | test only: the version comes from the game |
| `.github/workflows/ci.yml` | `release_test.gd` |
| `CLAUDE.md`, `README.md`, `docs/ROADMAP.md` | updated |

**Assets:**
- **Import settings only:** the 98 texture `.import` files under
  `game/textures/env_hq`, `game/models/nature_hq` and
  `game/models/props_hq/*/textures`.
- **Re-rendered:** the map previews (`game/textures/maps/`).
- **Now committed:** the nature models' extracted textures (`game/models/nature/`,
  `game/models/nature_hq/`, `.jpg` and `.png` with their `.import` files), and
  `.gitignore` no longer excludes them (bug 10).

## Known limitations

- **No GPU and no Windows here:**
  - frame rates on graphics cards, and the visual result of texture compression on
    real screens, are unmeasured;
  - `IronLine.exe` wasn't executed.
- **Texture quality:** S3TC rather than BPTC; see [Textures](#textures-windows).
  Switching to BPTC later is a change to the import settings only, and costs a
  9-minute import and slower CI screenshots.
- **The browser** loads all three maps' textures in one download (67 MB). Its
  textures have no mipmaps (unchanged).
- **The 19 MB on Industrial's second LAN visit,** and the fresh-install errors seen
  once (above), weren't explained.
- **Inherited from earlier phases:**
  - not code-signed;
  - no automatic updates (no signing key or update host);
  - no host migration;
  - single player allows at most 9 bots.

## Remaining manual tests

All of [RELEASE_CHECKLIST.md](../RELEASE_CHECKLIST.md) sections 4 to 7, on physical
Windows PCs:
- installation, offline play and existing profiles;
- every map and mode, settings and resolutions, and 20 minutes of play;
- LAN through the Windows Firewall, with disconnects, the maximum size and 20 minutes
  of play;
- the benchmark on each PC.

## Release readiness assessment

| Area | State |
|---|---|
| Automated tests | all pass (table above) |
| Stability | no leaks over repeated matches; 20-minute LAN soak clean; no stuck or falling bots |
| Performance (CPU) | well within budget on every map and mode |
| Performance (GPU) | video memory down two thirds; frame rates on real GPUs unmeasured |
| Windows package | builds, stamped 0.2.0, release check ok, launcher suites and package check pass |
| Web | exports, runs, saves; secondary |
| Saves | compatible; tested clean and existing |
| Blockers for a public release | physical Windows testing (checklist 4–7); the owner's approval and choice of where to publish (checklist 8) |

**Recommendation:** 0.2.0 is ready for testing on real Windows PCs. If the checklist
passes without changes, it can become the first public release as 0.2.0. Anything
fixed after testing goes into 0.2.1.
