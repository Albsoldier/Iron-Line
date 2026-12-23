# Phase 13: New maps and game modes

Branch `claude/phase-13-maps-modes`, from `main` at `34be393` (after Phase 12 and the
`lan_sync` fixes). Windows is the primary platform, the browser secondary.

**Unchanged:**
- Phase 10 (character models) was skipped: the soldiers and their animations are as
  they were.
- Weapons, movement, combat rules, the gameplay authority and the LAN architecture.
- The Compound's layout and look.
- The Phase 11 audio and the Phase 12 interface style.
- Save formats.

## Summary

- **Two new maps**, both 80 x 80 m and point-symmetric, so neither team has the
  better side:
  - *Industrial District*: two streets crossing between brick warehouses (with
    interiors) and container yards;
  - *Woodland Outpost*: a fenced outpost in a misty pine forest.
- **Team deathmatch is complete:**
  - a "get ready" countdown before the match (5 s), with fire held;
  - team scores, the time and the score limit on the HUD;
  - the winner announced on the results screen.
- **A new mode, Domination:**
  - three zones, A, B and C, with neutral, friendly and enemy states;
  - capture progress; contested zones freeze;
  - each zone a team holds scores points;
  - first to the score limit, or the leader when time runs out.
- **Map and mode selection:** in single player and in the LAN lobby, with a preview
  picture, a description, the size and player counts. Only the host chooses.
- **The HUD**, extended rather than redesigned:
  - the countdown;
  - A/B/C zone chips with capture progress;
  - capture announcements;
  - the zones on the minimap.
- **Bots** go for the zones in Domination:
  - they spread over the zones, hold them and look around;
  - they fight near enemies normally;
  - they keep going for a zone past far ones.
- **Everything is decided by the host** (or by single player's own match): captures,
  points, the countdown and the end. LAN clients only show what the host sends.
- **Tests:** `maps_modes_test.gd` (109 checks) and `lan_modes_test.gd` (30 checks), both
  in CI.
- **Three bugs found and fixed** along the way; see [Bugs found and fixed](#bugs-found-and-fixed).

**No stamina bar:** the game has no stamina (as reported in Phase 12). Health,
ammunition, the minimap, the kill feed and the scoreboard keep their Phase 12 look.

## The maps

Every map extends `scripts/battle_level.gd`, a base class taken out of the old arena
script. It provides:
- collision blocks under the navigation region, through `cover()` and `block()`;
- the navigation mesh bake;
- cover spots for bots;
- box occluders for occlusion culling;
- the upgraded-look material swap.

Each map adds:
- team spawns and zones A, B and C;
- its size (`half_size()`);
- `indoor_boxes` and `hum_points` for the ambience;
- visual-only dressing.

`scripts/map_catalog.gd` lists the maps: name, description, players, size, preview and
script. The menu, the lobby (which validates the host's choice against it), the results
screen and the profile history all read it.

| | Compound | Industrial District | Woodland Outpost |
|---|---|---|---|
| Size | 60 x 60 m | 80 x 80 m | 80 x 80 m |
| Players | 2 to 12 (best 6 to 10) | 4 to 12 (best 8 to 12) | 4 to 12 (best 8 to 12) |
| Spawns per team | 7 | 7 | 7 |
| Longest route between bases | 64 m | 102 m | 78 m |
| Cover spots for bots | 354 | 723 | 554 |
| Collision bodies | 54 | 93 | 176 |
| Occluders | 18 | 44 | 25 |

### Industrial District (`scripts/industrial_level.gd`)

**Layout.** Two asphalt streets cross in the middle. Concrete yards fill the four
corners:
- **North-west and south-east:** a brick warehouse, 20 x 16 m with 6 m walls and a roof.
  It has two loading bays onto the street, a side door to the crossroads and a back
  door. Inside are pallet racks and crates, lit by warm lamps.
- **North-east and south-west:** a container yard, with lanes between the rows and
  one container stacked two high.
- **Around it:** a 5 m concrete perimeter wall.

**Routes between the bases:**
- the west street (zone A);
- the crossroads (zone B, with barriers, a truck and a kiosk);
- the east street (zone C);
- the flanks, through a warehouse or a container yard.

**Landmarks:** two 20 m factory chimneys, the loading bays, and the kiosks at the
crossroads.

**Atmosphere:** a hazy, overcast afternoon. A ring of distant factory halls and blocks
of flats beyond the walls is visual only (no collision, no shadows).

**Upgraded look (Poly Haven):**
- textures: asphalt, worn concrete, factory brick, box-profile cladding, metal plate;
- along the walls and in the corners: street lamps, spare concrete barriers, barrels,
  tyres and gas bottles, all visual only.

### Woodland Outpost (`scripts/woodland_level.gd`)

**Layout.** A clearing in a pine forest, inside a log palisade. Dirt roads cross it
north-south and east-west. In the middle is a fenced outpost:
- an HQ and a barracks, 8 x 7 m plank buildings with two doors each;
- two guard towers, with a 3 m platform, parapets and stairs;
- sandbags round the courtyard;
- a flagpole, two radio masts, and generators (their hum is in the ambience).

Storage sheds stand by the west and east roads.

**The woods** in the corners hold:
- 52 pines with trunk colliders (cover from bullets, and holes in the navigation mesh);
- boulders and fallen logs, which are cover.

They are placed by a fixed seed in the north half and mirrored into the south.

**Routes between the bases:**
- the west road (zone A, by a shed);
- the courtyard (zone B);
- the east road (zone C);
- the woods on both flanks.

**Landmarks:** the flagpole, the guard towers and the radio masts.

**Atmosphere:**
- mist (fog density 0.0075) and a low, warm sun;
- a forest of 160 to 420 pines beyond the palisade, depending on the quality preset.

**The pines** are made in code (`scripts/conifer.gd`), 148 triangles each, in 4
variants, drawn with MultiMesh. Poly Haven's pine and fir models are 7.8 and 17 million
triangles each, far too heavy.

**Upgraded look (Poly Haven):**
- textures: forest floor, muddy leaves for the roads, weathered planks, pine bark;
- outside the palisade: mossy rocks and tree stumps, visual only.

### Checked on every map (`maps_modes_test.gd`)

- Every spawn is on the navigation mesh, and nothing stands in it (a capsule test).
- Zones A, B and C stand on the navigation mesh.
- Every spawn reaches every zone and the enemy base.
- The two teams' total route lengths are within 7% of each other. The maps are
  point-symmetric, so they are nearly equal.
- The launcher pickup can be reached.
- The arena is walled all round: rays outwards in 16 directions all hit a wall.
- Enough obstacles for the minimap and cover spots for the bots.
- A 5v5 starts, and both teams' bots carry the same guns.
- On the Woodland: no pine within 8 m of a spawn. A pine's lowest branches reach
  4.5 m out, and an early version spawned players facing straight into one.

## Game modes

| Mode | Teams | Score | Score limits | Ends |
|---|---|---|---|---|
| Team deathmatch | 2 (Iron, Red Cell) | team kills | 20, 30, 50 kills | score limit, or time (leader wins; tie = draw) |
| Domination | 2 | zone points | 100, 150, 200 points | score limit, or time (leader wins; tie = draw) |
| Free-for-all | each soldier alone | kills | 10, 15, 25 kills | score limit, or time |

Time limits stay 5, 10 or 15 minutes. Kills never end a Domination match.

### The countdown (every mode)

- A match started from the menu or the LAN lobby begins with a 5 s countdown
  (`MatchSettings.COUNTDOWN`, `LanLobby.countdown`).
- The HUD shows "GET READY" and the seconds, then "FIGHT".
- Soldiers may move, but the gameplay authority refuses every shot and grenade
  (`combat_enabled = false`). A LAN host refuses clients' fire the same way.
- The match clock starts only when the countdown ends.
- A setting of 0 means no countdown. The tests and the benchmark use 0.

### Domination rules (`scripts/domination.gd`)

**Zones:**
- three zones, A, B and C, each a circle of 5 m (4.5 m on the Compound);
- a soldier counts as in a zone within 3 m above or below its centre.

**Capturing:**
- One soldier takes a neutral zone in **8 s**.
- Each extra teammate adds 25%, up to twice as fast (2 soldiers 6.4 s, 3 soldiers 5.3 s).
- An enemy zone must first be **neutralised**, then captured: 16 s for one soldier
  from full enemy hold.

**Contested:** soldiers of both teams in a zone freeze its progress.

**An empty zone:**
- an owned one returns to full hold slowly (0.15 per second);
- an unfinished capture drifts back to neutral at the same rate.

**Scoring:** each owned zone gives its team **1 point every 2 s**.

**Announcements:** captures and neutralisations, as a HUD banner, a sound and a line
in the feed.

### Bots in Domination (`scripts/bot_brain.gd`, `domination.gd`)

- **Choosing a zone:** each bot scores the three zones:
  - +100 if its team doesn't hold the zone;
  - +60 if the zone is contested;
  - −0.8 per metre of distance;
  - −35 for each teammate already heading there.

  It picks the best and runs to a random point inside it, snapped to the navigation
  mesh.
- **Holding:** a bot keeps its choice for 8 to 16 s of match time. It leaves a quiet
  held zone early if its team lacks one.
- **In the zone:** it holds and looks around for whoever comes.
- **Fighting:** enemies within 22 m are fought normally (strafing, cover, closing in
  with short-range guns). Farther enemies are shot at on the way to the zone.
- **Distractions:** it ignores gunfire heard more than 15 m away, and doesn't chase a
  lost enemy away from its zone.
- **Other modes:** without zones, bots patrol and fight as before. Single-player bot
  behaviour in team deathmatch and free-for-all is unchanged.

## Architecture

| Concern | Where |
|---|---|
| Map list and info | `map_catalog.gd` |
| Map building | `battle_level.gd` (base), `arena_level.gd` (Compound), `industrial_level.gd`, `woodland_level.gd`, `conifer.gd` |
| Mode list, limits, countdown | `match_settings.gd` (`MODES`, `TEAM_MODES`, `SCORE_LIMITS.dom`, `COUNTDOWN`, `is_team_mode()`) |
| Match rules | `skirmish.gd`: countdown, team scores, Domination ticking, the end |
| Zone rules | `domination.gd` (no networking, no nodes) |
| Fire held during the countdown | `game_authority.gd` `combat_enabled` (existing), set by `skirmish.gd` or, on a client, by `net_combat.gd` |
| LAN | `net_combat.gd`: `_countdown` and `_zones` (reliable), `_zones_live` (4 per second, unreliable), `_zone_event` (numbered, reliable) |
| Client view | `net_match_view.gd`: `zones`, `countdown_left`, `zone_event`, `match_started` |
| HUD | `ui_hud_objectives.gd` (zone chips), `hud.gd` (countdown, banner, score line), `ui_hud_minimap.gd` (zones) |
| Menus | `hud.gd` (single player: the Map row and preview), `lan_menu.gd` (lobby preview), `lan_lobby.gd` (validation; `PROTOCOL` 4) |
| Per-map look | `battle_level.adjust_atmosphere()` (fog, sun), `EnvironmentKit.MAP_KINDS`/`MAP_MODELS` (each map loads only its own assets) |

### Authority over LAN

- **The host decides everything:** its `skirmish.gd` ticks Domination, ends the
  countdown and ends the match.
- **Clients receive the state:**
  - every change of owner, reliably (`_zones`);
  - the capture progress 4 times a second, unreliably (`_zones_live`);
  - captures as numbered reliable events, so a repeat is ignored;
  - the countdown on joining and while it runs.
- **Clients only display it.** Every one of these messages is `@rpc("authority")`, so
  a client can't send them: `lan_modes_test.gd` checks that a forged capture changes
  nothing.
- **Each client colours the zones by its own side,** reading its team live; a LAN
  client learns its team after the HUD is built.
- **The lobby** validates the host's map and mode against the catalogue. Clients
  receive and show the host's choice, with its preview.
- `LanLobby.PROTOCOL` went from 3 to 4. A Phase 12 game can't join a Phase 13 host;
  it is told the versions differ.

## Bugs found and fixed

1. **Team kills in Domination** (new in this phase). `skirmish.gd` added a kill onto
   `team_score()`, which in Domination is zone points, so the team kill counts were
   wrong.
   - Fixed: team kills count kills in every mode.
   - Tested in `maps_modes_test.gd`.
2. **Uneven bot loadouts** (older than this phase). Bots took guns from one list in
   creation order, so in a 4v4 team 0 had rifle, SMG, rifle, shotgun and team 1
   sniper, rifle, SMG, rifle. On the 80 m maps the sniper team won most bots-only
   matches.
   - Fixed: in team modes each team gets the same loadouts, by place in the team.
     Free-for-all keeps the old order.
   - Tested.
3. **The zone colours on a LAN client** (new in this phase). The HUD took the player's
   team when it was built, before a LAN client learns its team, so an enemy zone could
   show as yours.
   - Fixed: the team is read live.
   - Tested in `lan_modes_test.gd`.

**Balance after the fixes:** 11 bots-only 4v4 Domination matches on the new maps, with
random bot seeds. Team 1 won 7 and team 0 won 4, with kills about even (for example
13–11, 12–12, 10–18). With 11 matches that is within chance, but it should be watched
with more matches or players.

## Changed files

### New

| File | What |
|---|---|
| `game/scripts/battle_level.gd` | base class for every map |
| `game/scripts/map_catalog.gd` | the map list |
| `game/scripts/industrial_level.gd` | Industrial District |
| `game/scripts/woodland_level.gd` | Woodland Outpost |
| `game/scripts/conifer.gd` | procedural pines |
| `game/scripts/domination.gd` | Domination's rules |
| `game/scripts/ui_hud_objectives.gd` | the HUD's zone chips |
| `game/textures/maps/*.jpg` | map previews (640 x 360), rendered by `tools/map_previews.gd` |
| `game/textures/env_hq/…`, `game/textures/env/…` | 9 Poly Haven texture sets: Windows 2K with ARM maps; browser 1K, lossy WebP, with roughness maps |
| `game/models/props_hq/…`, `game/models/props_web/…` | 8 Poly Haven props: Windows full detail; browser simplified to 2,000–5,000 triangles. Both with 1K textures |
| `game/tools/maps_modes_test.gd` | 109 checks |
| `game/tools/lan_modes_test.gd` | 30 checks, two processes |
| `game/tools/map_previews.gd` | renders the previews |
| `tools/env/fetch_polyhaven.py` | fetches the new assets |
| `docs/PHASE_13_MAPS_AND_MODES.md` | this file |

### Changed

**Game scripts:**

| File | Change |
|---|---|
| `arena_level.gd` | now extends `battle_level.gd`; zones; same layout |
| `match_settings.gd` | maps, Domination, the countdown |
| `skirmish.gd` | countdown, Domination, team scores; the two bug fixes |
| `bot_brain.gd` | objectives |
| `net_combat.gd`, `net_match.gd`, `net_match_view.gd` | zones and the countdown over LAN |
| `lan_lobby.gd` | maps from the catalogue; protocol 4 |
| `lan_menu.gd` | the preview |
| `hud.gd` | countdown, zones, banner, Map row |
| `ui_hud_minimap.gd` | zones; each map's size |
| `results_screen.gd` | map names |
| `main.gd` | builds the chosen map; per-map atmosphere |
| `ambience.gd` | several indoor areas and machines per map |
| `environment_kit.gd` | per-map assets; the new materials |
| `level_kit.gd` | classic colours for the new materials |
| `benchmark.gd` | `--iron-line-benchmark-map=` |

**Tests and tools:**
- `lan_sync_client.gd`: reports zones, the countdown and the map; a forged-zone action.
- `lan_*_test.gd` and the LAN benches: no countdown (they fire at once).
- `lan_bots_bench.gd`: `--map=` and `--mode=dom`.

**Configuration and docs:**
- `export_presets.cfg`: the props kept to their platform.
- `ci.yml`: the two new tests.
- `CLAUDE.md`, `CREDITS.md`, `README.md`, `docs/ROADMAP.md`.

## Asset sources and licences

All third-party assets are from [Poly Haven](https://polyhaven.com), **CC0 1.0**.
They were downloaded on 2026-12-22 by `tools/env/fetch_polyhaven.py`, and are listed
with their authors in `CREDITS.md`.

- **Textures:**
  - Industrial District: Asphalt 02, Concrete Floor Worn 001, Factory Brick, Box
    Profile Metal Sheet, Metal Plate;
  - Woodland Outpost: Forest Ground 04, Brown Mud Leaves 01, Weathered Planks, Pine
    Bark.
- **Models:** Street Lamp 02, Concrete Road Barrier 02, Barrel 03, Old Tyre, Propane
  Tank, Rock Moss Set 01 and 02, Tree Stump 01.
- **Browser copies of the models:** simplified with glTF-Transform (MIT).
- **Made in code:** the pines, boulders and logs, and the distant town.

**Windows and browser assets:**

| | Windows | Browser |
|---|---|---|
| Ground and wall textures | 2K, with ARM maps | 1K, lossy WebP (quality 0.8), with roughness maps |
| Props | full detail (1,500 to 63,000 triangles) | 2,000 to 5,000 triangles |
| Props' textures | 1K (they are small objects) | 1K |

`export_presets.cfg` keeps each platform's copies out of the other's export.

## Performance

**No GPU here:** this machine renders with llvmpipe, Mesa's software renderer on the
CPU (Intel Xeon 2.1 GHz, 4 threads). Frame rates are therefore far below any real
graphics card, and only useful **relative to each other**. Draw calls and primitives
don't depend on the hardware. Measuring on a Windows PC is still to do (see
[Manual testing](#manual-testing-two-windows-pcs)):

```
IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-map=all
```

**In-game benchmark** at 1280 x 720 with Windows assets. A 5v5 match with the bots
fighting; six views per map (both bases, the three zones, an overview), 3 s each.

| Map | Look | Quality | FPS | Frame ms avg / p95 | Draw calls | Primitives | Load ms |
|---|---|---|---|---|---|---|---|
| Compound | upgraded | Low | 4.5 | 220 / 275 | 443 | 105,470 | 11,889 |
| Compound | classic | Low | 11.9 | 84 / 100 | 316 | 43,172 | 503 |
| Industrial | upgraded | Low | 5.0 | 198 / 229 | 490 | 82,735 | 7,069 |
| Industrial | classic | Low | 9.9 | 101 / 120 | 430 | 46,186 | 1,527 |
| Woodland | upgraded | Low | 5.0 | 200 / 231 | 575 | 170,441 | 5,256 |
| Woodland | classic | Low | 7.7 | 129 / 156 | 533 | 110,733 | 1,219 |
| Compound | upgraded | High | 1.2 | 817 / 883 | 913 | 722,135 | 12,213 |
| Compound | classic | High | 6.0 | 165 / 198 | 492 | 68,624 | 373 |
| Industrial | upgraded | High | 1.9 | 517 / 595 | 879 | 183,273 | 5,571 |
| Industrial | classic | High | 4.4 | 229 / 274 | 731 | 88,670 | 893 |
| Woodland | upgraded | High | 1.0 | 965 / 1,251 | 1,134 | 465,632 | 5,112 |
| Woodland | classic | High | 1.6 | 606 / 905 | 898 | 228,921 | 1,315 |

**Optimisation, and its effect on Woodland:**
- the far forest casts no shadows;
- the number of rocks and stumps scales with quality (18 on Low to 60 on Ultra);
- the browser's props are simplified.

| Woodland | Before | After |
|---|---|---|
| upgraded, Low | 333,560 primitives | 170,441 |
| upgraded, High | 729,530 primitives | 465,632 |
| classic, High | 410,875 primitives | 228,921 |

On High, the Woodland's upgraded look draws fewer primitives than the Compound's.

**What keeps the maps cheap:**
- **Occlusion:** box occluders in every large wall and container.
- **Visibility ranges:** on the dressing and the trees, scaled by the quality preset.
- **Instancing:** MultiMesh for the pines.
- **LOD:** Godot's automatic mesh LOD on the Poly Haven models.
- **Collision:** boxes only.
- **No waiting:** a map loads only its own upgraded assets, and never waits for them.

**Load times** include loading the high-detail textures synchronously, which the
benchmark forces. In normal play they load in the background at the main menu, and
the map shows its classic look until they are ready.

**Simulation on the LAN host:** `lan_bots_bench.gd`, with the host and its client
processes on the same 4-thread machine. "Physics" is the host's ms per physics frame
(60 Hz, so 16.7 ms is the budget).

| Map, mode | Configuration | Host CPU | Physics avg / p95 | Bot AI ms/s | KB/s per client |
|---|---|---|---|---|---|
| Compound, TDM | 2 players + 8 bots | 32% | 5.45 / 7.83 | 18.3 | 19.7 |
| Compound, FFA | 5 players + 7 bots | 37% | 6.69 / 8.53 | 18.4 | 24.7 |
| Industrial, Domination | 2 players + 8 bots | 32% | 5.07 / 7.00 | 20.2 | 20.5 |
| Industrial, Domination | 4 players + 6 bots | 31% | 4.80 / 5.49 | 15.7 | 19.1 |
| Industrial, FFA | 5 players + 7 bots | 33% | 7.43 / 12.37 | 14.2 | 24.2 |
| Woodland, Domination | 2 players + 8 bots | 38% | 7.35 / 13.91 | 27.4 | 19.8 |
| Woodland, Domination | 4 players + 6 bots | 36% | 5.76 / 8.48 | 20.5 | 19.2 |
| Woodland, FFA | 5 players + 7 bots | 34% | 6.57 / 9.65 | 14.0 | 23.1 |

- Domination's zone messages add no measurable bandwidth.
- Snapshots stay at 20 per second per client, and clients show others about 93 ms
  behind.
- The Woodland is the most expensive to simulate: its trees and logs make the bots'
  sight and navigation checks costlier. It stays within the 60 Hz budget.

**Package sizes:**

| Package | Phase 12 | Phase 13 |
|---|---|---|
| Windows `IronLine.pck` | 379.6 MB | 570.2 MB (+190.6 MB: 2K textures for two maps, props) |
| Windows update ZIP | 411.4 MB | 601.4 MB |
| Windows portable ZIP | — | 634.7 MB |
| Browser `index.pck` | 35.0 MB | 67.3 MB (+32.3 MB), in 4 parts under 20 MiB |

The browser's new textures started out lossless (92.7 MB). They are now lossy WebP,
which loads to the same memory.

## Tests

### Automated

**`maps_modes_test.gd`** (109 checks, in CI, `--fixed-fps 60`, about 1 minute):
- the catalogue and the previews;
- the settings: map, mode, countdown, unknown values, the lobby's validation;
- Domination's rules on their own:
  - capture times, and more soldiers capturing faster;
  - contested zones freezing, neutralising, points every 2 s;
  - drift when a zone is left, and the height limit;
- every map in a real match: navigation, balance, walls, spawns, loadouts;
- the countdown: fire refused, the HUD counting, the match clock;
- whole bots-only Domination matches on both new maps to 100 points: every bot sent to
  a zone, every zone captured, kills that don't end the match, team kills;
- the player capturing a zone: the HUD chips, the banner, the score line in points,
  the minimap's zones;
- the result and the profile history: map, mode, win, XP, saved;
- team deathmatch on the Woodland played to the score limit;
- old saved settings without a map.

**`lan_modes_test.gd`** (30 checks, in CI): the real game as host and a client
process:
- the client loads the host's map;
- the countdown holds fire on both, then the match starts on both;
- capture progress, ownership and contested state reach the client;
- the client's HUD colours zones by its own side, and announces the capture;
- its points follow the host's;
- a forged capture from the client changes nothing;
- the result reaches the client, and its profile records the map and the mode;
- team deathmatch on the Woodland with no zones.

**All existing suites pass:**

| Suite | Checks |
|---|---|
| smoke | 100 |
| bot | 39 |
| match | 44 |
| weapons | 41 |
| progress | 33 |
| profile_store | 50 |
| authority | 69 |
| results | 69 |
| environment | 41 |
| audio | 34 |
| ui | 43 |
| net_sync_unit | 18 |
| lan | 105 |
| lan_process | 15 |
| lan_sync | 75 |
| lan_combat | 77 |
| lan_bots | 58 |
| lan_results | 53 |
| lan_stability | 60 |

**Two flakes, both under heavy load:**
- `lan_combat_test` failed once while it shared the CPU with other work. It then
  passed twice on its own.
- `audio_test` failed one check once, with 13 suites running in parallel. It waits in
  real seconds. It then passed twice on its own.

CI runs the suites one after another.

### Other fixes made while testing

- **The single-player card at 1280 x 720:** the first version with the map row pushed
  START MATCH off the bottom of the screen. The map is now an ordinary option row with
  a one-line description and a small preview, and the card fits (checked in the
  browser at 1280 x 720).
- **The benchmark's exit:** it quit in the middle of a match, so sounds still playing
  were reported as "resources still in use at exit". It now leaves the match first.
- **The Woodland's crates** are olive drab (the model's own colours are plastic lilac).

### Exports

- **Windows:** the release build, launcher and package.
  - `tools/release_check.py`: ok (`IronLine.pck`: 679 files, 60 scripts, no tools or
    secrets).
  - The launcher's `package_check.gd`: 9/9.
- **The exported `IronLine.pck`** ran headless with no errors. Its benchmark loaded
  all three maps in both looks from the exported files, with no missing asset.
- **Web:**
  - the export works, and every file is under 25 MiB after the CI steps;
  - headless Chromium loads the game with no script errors;
  - a Domination match on the Woodland starts from the menu: the countdown, the zone
    chips, a capture banner and the kill feed all show. (The automated browser's
    click turns the camera to the sky; mouse look in a real browser still needs a
    check by hand, as noted since Phase 12.)

### Save compatibility

- **No format change.** The remembered match settings gain two keys, `map` and
  `countdown`; `sanitize()` fills them in for older settings files (tested).
- **The profile history** already stored the map (Phase 7). It now names the
  Industrial District and the Woodland Outpost.
- **The profile file** (format 3) is untouched.

## Manual testing (two Windows PCs)

Not done here: there are no Windows PCs or GPUs in this environment.

1. **Hosting:** on PC 1, host a LAN game. Choose Domination on the Industrial District,
   3v3, bots filling. On PC 2, find and join it.
   - PC 2 shows the map's preview and description in the lobby.
   - PC 2 can't change the settings.
2. **The countdown:** start the match.
   - Both see "GET READY" and 5 seconds, can move but can't shoot, then "FIGHT".
3. **Capturing:** stand in zone A on PC 1.
   - After about 8 s, both see A captured.
   - PC 1's chip is green; PC 2's is green if on the same team, red if not.
   - Both see the banner, and the points rise on both.
4. **Contested:** both players stand in zone B. The chip blinks amber on both, and the
   progress stops.
5. **Bots:** watch the bots:
   - they spread over the zones, defend held ones and retake lost ones;
   - none get stuck on the warehouse doors, the container lanes, the tower stairs, the
     fences or the logs.
6. **The end:** play to the score limit.
   - Both see the same result.
   - Each PC's Player Profile lists the match with the map and "Domination".
7. **The other maps:** repeat a short team deathmatch on the Woodland Outpost and on the
   Compound.
8. **Benchmark:** run the benchmark on each PC and attach the report:
   ```
   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-map=all
   ```
9. **Look:** check on Low and on Ultra:
   - the woodland's mist and trees;
   - the warehouses' interiors and lamps;
   - the distant town.

## Known limitations

- **The pines are simple**, made in code, which suits the toon soldiers. More
  realistic trees would need lighter models than Poly Haven's.
- **The distant town** around the Industrial District is plain textured boxes.
- **Domination bots don't coordinate** beyond spreading over the zones. They don't
  call out zones or defend in groups.
- **Single player allows at most 9 bots** (5v5 with you), as before. 12 soldiers is
  the LAN limit.
- **The Woodland's guard towers** can be climbed. Bots don't use them on purpose, as
  with the Compound's platforms.
- **Browser size:** the browser's 67 MB of data loads all three maps' textures, even
  if only one is played.
- **Phase 9's environment textures**, like the new Windows ones, are imported
  lossless without mipmaps (the project's existing import settings). Switching them
  to GPU compression with mipmaps would cut sizes and improve distant sampling, but it
  changes the Phase 9 look and belongs in its own change.
- **No hardware measurements yet:** the figures above are from a software renderer.
  Real GPU numbers need the benchmark on a Windows PC.

## Remaining work

- Hardware benchmarks, and the two-PC test above.
- More balance data for Domination (matches with people).
- More maps can be added through `map_catalog.gd` and a script that extends
  `battle_level.gd`, with a preview rendered by `tools/map_previews.gd`.
