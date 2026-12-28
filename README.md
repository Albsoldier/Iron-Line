# Iron Line

A modern military first-person shooter, made with **Godot 4.4.1**. Play single player
against bots at five difficulty levels, or with friends over LAN. It runs on Windows
and in the browser.

**Status: offline-first, Phase 6 (bots in LAN matches) of [docs/ROADMAP.md](docs/ROADMAP.md).**
Matches earn XP over 50 levels, and each weapon has its own mastery (20 levels): levels
unlock weapons and sleeve camos, mastery unlocks attachments. Progress
is saved on your computer only: no account and no internet needed. Bots are animated toon
soldiers, the guns are real models held in your gloved hands, and the arena has
textures and props: all CC0, listed in [CREDITS.md](CREDITS.md). The main menu has
**Single Player**, **Multiplayer** (LAN, desktop only), **Player Profile**, **Settings**,
**Credits** and **Exit Game**, with your rank and XP in the corner. Under Single
Player:

- **Training Ground:** a shooting range and a movement course (crates, a crawl
  tunnel, a ramp, stairs), with every weapon and unlimited ammo.
- **Arena match** on one of three maps, chosen with a preview:
  - **Compound** (60 x 60 m): a walled desert yard with a central building,
    containers, sandbags and raised platforms;
  - **Industrial District** (80 x 80 m): two streets crossing between brick
    warehouses you can enter and container yards;
  - **Woodland Outpost** (80 x 80 m): a fenced outpost with an HQ, a barracks and
    guard towers, in a misty pine forest.

  Modes:
  - **Team deathmatch:** your team, Iron (you and allied bots, with green
    nameplates), against Red Cell. Teams of 2v2 to 5v5.
  - **Domination:** capture and hold zones A, B and C; each zone your team holds
    scores a point every 2 seconds. First to 100, 150 or 200 points.
  - **Free-for-all:** you against 3, 5 or 7 bots, every soldier for themselves.
  - Each match starts with a 5-second "get ready" countdown; nobody can shoot until it
    ends.
  - Score limit, time limit (5, 10 or 15 minutes) and bot difficulty (Recruit, Regular,
    Hardened, Veteran, Elite; before Phase 24 these were Easy, Normal, Hard and
    Nightmare, and saved choices carry over), the bots' options (friendly bots, squads,
    personalities, adaptive difficulty), and your weapons: **Choose weapons** opens the weapon selection
    screen (all 18 weapons by category, a 3D preview, statistics and the attachments
    each takes). The menu remembers your last match.
  - A rocket launcher waits in the central building: walk over it to pick it up. It
    comes back 30 seconds after someone takes it.

  In play: your health (bottom left), ammunition, reload, grenades and weapons
  (bottom right), the kill feed (top left), the score and timer (top, with the zones'
  chips in Domination), and a minimap of the map with you, your teammates and the
  zones (top right; never enemies). Hold
  **Tab** for the scoreboard. When you die you respawn after 3 seconds; health
  regenerates after 5 seconds without damage. The match ends at the score limit or
  when time is up, with the final scoreboard.

LAN play comes next: see
[docs/ROADMAP.md](docs/ROADMAP.md).

## Weapons

| Weapon | Kind | Notes |
|---|---|---|
| AR-7 Carbine | assault rifle, full auto | red-dot sight; 28 a hit |
| K5 Compact | SMG, full auto | fast, light (move faster), weak at range |
| M12 Breacher | pump shotgun | 8 pellets, deadly up close |
| SR-9 Longbow | bolt-action sniper rifle | 4x scope; a headshot kills, a body shot leaves 5 health |
| P9 Sidearm | pistol | the default sidearm |
| BX-3 Bullpup | bullpup assault rifle | fast-firing, short; holographic sight |
| FR-17 Battle Rifle | battle rifle | 40 a hit, 20-round magazine, iron sights |
| T-41 Raider | assault rifle | steady, side-folding stock, iron sights |
| PD-9 Wasp | personal defence weapon | 40 rounds, very fast, weak at range |
| M45 Tunnel | SMG | slower, harder-hitting, wire stock |
| MG-60 Anvil | belt-fed light machine gun | 100 rounds; slow to aim and reload; slows you down |
| L-36 Bulwark | drum-fed light machine gun | 75 rounds, lighter than the Anvil |
| MR-10 Warden | semi-automatic marksman rifle | 3x combat scope; 52 a hit |
| DM-7 Ranger | semi-automatic marksman rifle | iron sights; 60 a hit; takes scopes |
| HX-50 Breaker | heavy sniper rifle | 8x scope; one body hit at any range |
| AS-8 Riot | semi-automatic shotgun | 8-shell box magazine |
| R-44 Magnum | revolver (sidearm) | six rounds of 55 |
| MP-18 Viper | machine pistol (sidearm) | full auto, 20 rounds |
| RL-4 Launcher | rocket launcher | pick it up in the arena; blast radius 5 m; hurts you too |
| Frag grenade | thrown (G) | two each life; bounces; 2.6 s fuse; walls and cover block the blast |

In a match you carry the primary and the sidearm you chose, and two grenades. All the
weapons are fictional designs made for Iron Line (Phase 18 added thirteen: see
[docs/PHASE_18_EXPANDED_ARSENAL.md](docs/PHASE_18_EXPANDED_ARSENAL.md)). Bots carry a
mix from the whole arsenal (each match the next set); on Hard and Nightmare they also
throw grenades at where they last saw you.

## Play the development build

- **In Godot:** open `game/project.godot` in Godot 4.4.1 and press F5.
- **From CI:** every push builds a browser version (`iron-line-web`) and the Windows
  release package (`iron-line-windows-release`: the portable ZIP with the game and the
  launcher, the update package, `manifest.json`, `SHA256SUMS`). Download them from the
  run's artifacts on the repository's Actions tab. The Windows build is unsigned;
  Windows SmartScreen may warn before it starts.

## Windows release (0.2.0, release candidate 1)

Nothing has been published yet. 0.2.0 is the first release candidate (Phase 14): see
[RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) for everything that has to pass before
the first public release, and
[docs/PHASE_14_RELEASE_OPTIMIZATION.md](docs/PHASE_14_RELEASE_OPTIMIZATION.md) for the
measurements and test results.

`IronLine-<version>-windows.zip` is a portable package: extract it anywhere (paths with
spaces or non-English letters are fine) and open `IronLineLauncher.exe` (Play,
installed version, Verify, Repair) or `IronLine.exe`. No Godot or other tools needed.
Saves stay in `%APPDATA%\IronLine`, outside the game folder, so extracting a new
version over it keeps them. Details: `INSTALL.txt` and `LAN_GUIDE.txt` in the package
(from `release/`), and [docs/PHASE_8_WINDOWS_RELEASE.md](docs/PHASE_8_WINDOWS_RELEASE.md).

Build it (Godot 4.4.1 with export templates; node with `resedit@2.0.3` and
`pe-library@1.0.1` on `NODE_PATH`, to stamp the version into the `.exe`):

```bash
tools/build_windows.sh release
```

```bash
tools/build_launcher_windows.sh release
```

```bash
tools/package_windows.sh
```

The result is in `build/release/`. Nothing is uploaded or signed.

## Graphics

Settings > **Graphics** (from the main menu or the pause menu): Low, Medium, High and,
on Windows, Ultra; on the desktop also Windowed or Fullscreen, the window size and
VSync. **Arena look**:
Upgraded (Phase 9: realistic desert terrain, PBR materials, grass, trees and hills
outside the walls) or Classic (the original look). Windows, the primary platform, uses
high-detail assets (2K and 4K textures, Poly Haven models at full detail); the browser
uses lighter copies, and its download doesn't include the Windows ones.

Measure it on your PC:

```bash
IronLine.exe -- --iron-line-benchmark
```

It plays a 5v5 match at 1920 × 1080 at every quality and saves FPS, frame times, draw
calls and memory to `%APPDATA%\IronLine\benchmark-<date>.txt`. Details:
[docs/PHASE_9_ENVIRONMENT_UPGRADE.md](docs/PHASE_9_ENVIRONMENT_UPGRADE.md).

## Controls

| Action | Keyboard and mouse | Gamepad |
|---|---|---|
| Move | WASD or arrow keys | Left stick |
| Look | Mouse | Right stick |
| Fire | Left click | Right trigger |
| Aim down sights | Right click | Left trigger |
| Reload | R | X |
| Switch weapon | 1 to 6, mouse wheel | Y |
| Throw grenade | G | Right shoulder |
| Jump | Space | A |
| Sprint | Shift | Left stick click |
| Crouch | Ctrl or C | B |
| Scoreboard (hold) | Tab | Back / View |
| Pause and settings | Esc or P | Start |

Movement keys follow the key's position, so on an AZERTY keyboard they are ZQSD.

## LAN games (Windows)

**Multiplayer** on the main menu (not in the browser) opens the LAN screen:

- **Host a game:** opens your lobby. You choose the mode, map, team size or bot count,
  whether bots fill the empty places, bot skill, time limit and score limit; only the
  host can change them. A match holds at most 12 soldiers, players and bots together. Others see the
  same lobby, with who is in it, who hosts, and how many places are left.
- **Games on your network:** found automatically. Pick one and press **Join**.
- **Join by address:** type the host's IP address (shown in the host's lobby), like
  `192.168.1.20`, or `192.168.1.20:7777` for another port.
- **Start match** (host only): everyone in the lobby fights in the same arena, team
  deathmatch or free-for-all, with their own primary and sidearm (chosen in their menu
  from their own unlocks) and grenades. Kills, deaths, scores and the timer are
  the same on every screen (Tab shows the scoreboard). Bots fill the places players
  don't (unless the host turns them off); the host's computer runs them, and everyone
  sees them marked as bots. When the match ends, everyone sees the result, and each
  computer adds it to its own profile.

The host runs the match: each player's computer sends its controls (including the
trigger), and the host moves every player, fires every weapon, decides every hit and
sends everyone the result. Your own player and gun react at once (predicted) and are
quietly corrected if the host disagrees; other players are shown smoothly, about a
tenth of a second behind, and the host checks your shots against where you saw them.
After respawning you can't be hurt for a second.

| Port | Used for |
|---|---|
| 7777/udp | the game (ENet) |
| 7778/udp | finding games on the network |

Both can be changed when starting the game:
`IronLine.exe -- --iron-line-port=7777 --iron-line-discovery-port=7778`. The host can
also set how often it sends player positions (5 to 60 a second, default 20):
`-- --iron-line-snapshot-rate=30`. The host sends each player about 4 KB/s with no
bots and about 25 KB/s in a full match of 12 soldiers; each player sends about 7 KB/s.
A connection that stops answering is dropped after 6 to 10 s (a short interruption of
2 to 3 s is ridden out); a game that closes normally tells the others at once.

**Windows Firewall:** the first time you host, Windows asks whether Iron Line may use the
network. Allow it on **private networks**, or others can't find or join your game. If a
game doesn't appear in the list, check that, check that both PCs are on the same
network (guest Wi-Fi often blocks this), or join by address. Both players need the same
game version; a different version is refused with a message.

No internet, account or server is needed. Each computer keeps its own profile.

## Progress and saves

- **XP** for every match you finish (Phase 19): 100 a kill, 50 more for a headshot
  kill, 50 an assist (you damaged a soldier someone else then killed, within 10
  seconds), 150 for each domination zone captured with you in it, 250 for completing
  the match and 500 for a win (250 a draw, 0 a loss). Then ×0.5 on Easy, ×1 Normal,
  ×1.5 Hard, ×2 Nightmare. Leaving a match before it ends, and the training ground, earn
  nothing.
- **Weapon mastery:** each weapon earns its own XP from its own kills, headshots,
  assists and captures, plus 100 for every completed match it fired in. 20 mastery
  levels per weapon; they unlock attachments for that weapon (red dot at mastery 2,
  grip 3, holographic 5 ... magnified optics 15, cosmetics 20).
- **Ranks**, Recruit, Private, Corporal, Sergeant, Lieutenant, Captain, Major, Colonel,
  Brigadier, Major General, General, group the levels (Private from level 3 ... General
  from level 45).
- **Loadouts** (main menu → Loadouts): six starter classes and up to 10 custom
  loadouts, each with a primary and a secondary, their attachments and finishes. The
  customization screen shows the weapon in a 3D preview you can turn and zoom, every
  attachment and finish with its unlock requirement, and the weapon's statistics. Pick
  the loadout for a match on the Single Player page or in the LAN lobby. Finishes
  (Black, Tan, Olive, Woodland, Arid, Gunmetal, Urban) are cosmetic and unlock with
  weapon mastery. Details:
  [docs/PHASE_20_LOADOUT_CUSTOMIZATION.md](docs/PHASE_20_LOADOUT_CUSTOMIZATION.md).
- **Weather and environment** (Phase 23): each match has a weather (Clear, Cloudy,
  Overcast, Light rain, Heavy rain, Fog, or the map's default), with clouds, rain, wet
  ground and fog that never hides a soldier 40 m away. Windows renders with Forward+
  (ambient occlusion, reflections, volumetric fog). New ground, pines, street furniture
  and buildings; windows, lamps and small crates break when shot, and doors open as
  you approach (decided by the host in LAN). Details:
  [docs/PHASE_23_ENVIRONMENT_OVERHAUL.md](docs/PHASE_23_ENVIRONMENT_OVERHAUL.md).
- **Bot AI** (Phase 24): bots notice you only when you're in their view (it takes them
  a moment far away), remember where they saw you for a while, hear gunfire, react to
  being hit, take cover, change position, fall back when outnumbered, and move in
  squads that share only what a member really saw. Six personalities (Standard,
  Aggressive, Defensive, Support, Scout, Veteran) and five difficulties change how
  they play, never their health or damage. Optional adaptive difficulty (single player,
  off by default) nudges the bots between matches. Details:
  [docs/PHASE_24_ADVANCED_BOT_AI.md](docs/PHASE_24_ADVANCED_BOT_AI.md).
- **Challenges** (main menu → Challenges): every weapon has Bronze to Master tiers of
  elimination, headshot, match and streak challenges, and each tier reached unlocks a
  mastery finish (Bronze, Silver, Gold, Platinum, Master) for that weapon. There are
  also combat, match and general challenges and 12 career achievements with medals
  and titles. Progress is counted from completed matches, announced during play and
  listed on the results screen. Details:
  [docs/PHASE_21_MASTERY_CHALLENGES.md](docs/PHASE_21_MASTERY_CHALLENGES.md).
- **Results screen** at the end of every match: victory, defeat or draw, the team
  scores, your kills, deaths and K/D, the XP item by item, your rank and a promotion,
  your level and its progress, each weapon's XP and mastery, what you unlocked, and the
  final scoreboard. During a match, small notices say when you pass a level or a
  mastery level, or unlock something. In LAN the host counts what happened; each
  computer works out its own XP from that and saves it, once per match.
- **Levels** 1 to 50. Level 1 has a starter in every category (AR-7, K5, L-36, DM-7,
  SR-9, M12, P9); the others unlock from level 3 (T-41 Raider) to level 33 (HX-50
  Breaker), with desert, urban and night sleeves at 4, 7 and 10. Locked weapons and
  attachments show what unlocks them in the weapon selection screen. The training ground
  has the six original weapons (keys 1 to 6) plus the primary and sidearm you chose.
  Details: [docs/PHASE_19_UNLOCK_PROGRESSION.md](docs/PHASE_19_UNLOCK_PROGRESSION.md).
- **Player Profile** on the main menu: your name, rank, level, stats, recent matches, unlocks
  and sleeves. It is
  saved on this computer only; nothing is sent online.

Settings (main menu or pause menu) are in four categories: Graphics (quality, arena
look, display), Audio (master, effects, ambience and interface volumes, mute),
Controls (mouse sensitivity, gamepad look speed, invert look, the key bindings) and
Gameplay (field of view). The pause menu also has Controls, Leave Match and Main Menu
(both ask first); in a LAN match it never pauses the game for the others. The match
options are under Single Player. On your computer:

| File | Holds |
|---|---|
| `profile.json` | your profile (format version 6): name, XP, totals, highest rank, sleeves, loadouts, attachment choices, each weapon's mastery, challenges and achievements, the last 20 matches |
| `profile.json.bak` | the previous save, used if `profile.json` is ever damaged |
| `backups/profile-<date>.json` | one copy a day, the last 7 days |
| `profile.v1.json` | your original profile from before version 2, kept unchanged |
| `profile.v2.json` | your profile from before version 3 (Phase 7: XP ×5 to fit the new thresholds), kept unchanged |
| `profile.v3.json` | your profile from before version 4 (Phase 19: XP moved onto the 50-level table at the same level), kept unchanged |
| `profile.v4.json` | your profile from before version 5 (Phase 20: loadouts added, "My loadout" made from your weapon choice), kept unchanged |
| `profile.v5.json` | your profile from before version 6 (Phase 21: challenges added, past progress completed without XP), kept unchanged |
| `settings.cfg` (+ `.bak`) | settings and the last match options |
| `account.cfg` | left over from the old online accounts; no longer used, never changed |

in `%APPDATA%\IronLine` on Windows, and the site's local storage (IndexedDB) in a
browser. A damaged file is kept as `<name>.corrupt-<time>` and the backup is used; the
game tells you when that happens.

## Development

| Path | What it is |
|---|---|
| `game/` | the Godot project |
| `game/scripts/` | the game code: one script per part (player, weapon, level, HUD...) |
| `game/tools/smoke_test.gd` | headless test of the training ground (CI runs it) |
| `game/tools/bot_test.gd` | headless test of the bots and the arena (CI runs it) |
| `game/tools/match_test.gd` | headless test of matches, including a whole bots-only 4v4 (CI runs it) |
| `game/tools/weapons_test.gd` | headless test of the weapons, explosives, pickups and stairs (CI runs it) |
| `game/tools/ai_test.gd` | the bot AI: difficulties and old names, personalities, squads, noticing, memory, reactions, friendly fire, spawning, adaptive difficulty, debug overlay (CI) |
| `game/tools/ai_bench.gd` | bot AI benchmark with 4 to 32 bots: frame time, AI time, navigation queries, memory, movement (not in CI) |
| `game/tools/bot_aim_bench.gd` | measures how dangerous bots are at each difficulty (for tuning; not in CI) |
| `game/tools/screenshot.gd` | renders screenshots (CI uploads them) |
| `web/wasm-gz.js` | lets the browser build load a gzipped engine (Cloudflare Pages has a 25 MiB file limit) |
| `.github/workflows/ci.yml` | CI: game tests, server tests, web and Windows exports, screenshots |
| `docs/ROADMAP.md` | the plan and the choices made for it |
| `game/data/progression.json` | XP, level and unlock rules |
| `server/` | the old accounts Worker; kept but **not used by the game** since Phase 1 (see `server/README.md`) |
| `game/tools/progress_test.gd` | headless test of progression and unlocks (CI) |
| `game/tools/profile_store_test.gd` | headless test of local saves: migration, damaged files, backups (CI) |
| `game/tools/authority_test.gd` | headless test of the gameplay authority: validation, bots, two humans in one match (CI) |
| `game/scripts/network_manager.gd`, `lan_discovery.gd`, `lan_lobby.gd`, `lan_menu.gd` | LAN: the ENet session, finding games, the lobby, and its screens |
| `game/tools/lan_test.gd` | headless LAN test: host, clients, lobby, settings, discovery on 127.0.0.1 (CI) |
| `game/tools/lan_process_test.gd` | LAN test with a second Godot process as the client (CI) |
| `game/scripts/net_match.gd`, `net_puppet.gd` | LAN match: commands, snapshots, prediction, correction, remote players |
| `game/tools/lan_sync_test.gd` | LAN player sync with a host and three client processes (CI) |
| `game/tools/net_sync_unit_test.gd` | interpolation with lost and late snapshots, command checks (CI) |
| `game/scripts/net_combat.gd`, `net_match_view.gd` | LAN combat: shot, damage, kill, score and grenade events, lag compensation; the client's match view |
| `game/tools/lan_combat_test.gd` | LAN combat with a host and three client processes, three matches (CI) |
| `game/tools/lan_bots_test.gd` | bots in LAN matches with a host and two client processes (CI) |
| `game/tools/lan_bots_bench.gd` | LAN performance with bots and at the match end, five match sizes (for tuning; not in CI) |
| `game/tools/lan_stability_test.gd` | LAN stability: a full lobby, crashed, slow and stuck clients, closing the game, consecutive matches (CI) |
| `game/tools/lan_net_bench.gd`, `udp_netem.py` | LAN under simulated latency, packet loss and outages (not in CI) |
| `launcher/` | the Windows launcher (its own Godot project; tests in `launcher/tools/`) |
| `tools/` | Windows release builds and packaging (`build_windows.sh`, `build_launcher_windows.sh`, `package_windows.sh`, `release_check.py`) |
| `release/` | the guides shipped in the Windows package |
| `docs/PHASE_8_WINDOWS_RELEASE.md` | Phase 8: the Windows release, launcher, measurements, testing on real PCs |
| `game/scripts/graphics.gd`, `environment_kit.gd`, `benchmark.gd` | graphics settings and platform assets, the upgraded Compound, the built-in benchmark |
| `game/tools/environment_test.gd` | the upgraded Compound plays exactly like the original (CI) |
| `game/tools/environment_shots.gd` | before-and-after screenshots from fixed cameras |
| `docs/PHASE_9_ENVIRONMENT_UPGRADE.md` | Phase 9: graphics audit, assets, settings, measurements |
| `game/scripts/map_catalog.gd`, `battle_level.gd`, `industrial_level.gd`, `woodland_level.gd`, `conifer.gd` | the maps: the catalogue, the base every map extends, the two new maps, procedural pines |
| `game/scripts/domination.gd`, `ui_hud_objectives.gd` | Domination's rules; the HUD's zone chips |
| `game/tools/maps_modes_test.gd` | every map's navigation and balance, Domination, the countdown (CI) |
| `game/tools/lan_modes_test.gd` | Domination and the new maps over LAN, with a client process (CI) |
| `game/tools/map_previews.gd` | renders the maps' preview pictures |
| `docs/PHASE_13_MAPS_AND_MODES.md` | Phase 13: maps, modes, measurements, testing on real PCs |
| `game/tools/release_test.gd` | release-candidate checks: texture imports, resource cleanup, repeated matches, graphics presets (CI) |
| `game/tools/perf_bench.gd`, `map_soak.gd`, `lan_soak.gd` | CPU and memory benchmark, map soak (stuck or falling bots), 20-minute LAN soak (not in CI) |
| `RELEASE_CHECKLIST.md`, `docs/PHASE_14_RELEASE_OPTIMIZATION.md` | the checklist for the first public Windows release; Phase 14's measurements and tests |
| `game/scripts/weapons/` | the weapons' look (Phase 15): `weapon_designs.gd` (the six models, made in code), `weapon_kit.gd` (the shapes), `weapon_visuals.gd` (builds a weapon, its markers and attachments), `weapon_visual_spec.gd` (markers and sight references), `weapon_materials.gd` and `game/shaders/weapon.gdshader` (finishes and wear), `weapon_fx.gd` (flash, smoke, casings) |
| `game/tools/weapon_visuals_test.gd` | weapon models, markers, attachments, firing effects, third person (CI) |
| `game/tools/weapon_shots.gd`, `weapon_bench.gd` | weapon screenshots (studio, first person, firing, third person); first-person weapon benchmark |
| `tools/weapons/fetch_textures.py` | fetches and packs the weapons' detail texture (Poly Haven, CC0) |
| `docs/PHASE_15_WEAPON_GRAPHICS.md` | Phase 15: weapon audit, new models, materials, attachment and sight architecture, measurements |
| `game/resources/attachments/` | weapon attachment definitions (Phase 16): one `.tres` per attachment, listed in `library.tres` |
| `game/scripts/weapons/attachment_*.gd` | attachments: definition (`attachment_def.gd`), library, catalogue and checks, the per-soldier manager, their shapes (`attachment_designs.gd`) |
| `game/scripts/dev/attachment_panel.gd` | the development-only attachment test panel (F8 on the training ground; debug builds or `-- --iron-line-dev`) |
| `game/tools/attachments_test.gd`, `lan_attachments_test.gd` | attachments: library, manager, visuals, saves, cleanup, panel; over LAN with two client processes (CI) |
| `game/tools/attachment_shots.gd` | screenshots of every attachment on every weapon, through the sights, in third person |
| `docs/PHASE_16_WEAPON_ATTACHMENTS.md` | Phase 16: attachment architecture, library, adding attachments, LAN sync, saves, measurements |
| `game/resources/ads/` | aiming-down-sights profiles (Phase 17): one `.tres` per kind of sight, listed in `library.tres` |
| `game/scripts/ads/` | aiming down sights: the profile (`ads_profile.gd`), library, catalogue (picks the sight from the fitted optic), the reusable reticle (`reticle.gd`) |
| `game/tools/ads_test.gd` | aiming down sights: sights per optic, states, scope, interruptions, settings, the test panel (CI) |
| `docs/PHASE_17_FUNCTIONAL_ADS.md` | Phase 17: ADS architecture, sights, settings, measurements, visual checks |
| `game/scripts/weapons/arsenal_designs.gd` | the thirteen Phase 18 weapons' shapes, made in code |
| `game/scripts/ui_weapon_select.gd` | the weapon selection screen (Phase 18): category filters, 3D preview, statistics, attachments |
| `game/tools/arsenal_test.gd` | the expanded arsenal: data, models, attachments, sights, play, selection screen, bots, saves (CI) |
| `docs/PHASE_18_EXPANDED_ARSENAL.md` | Phase 18: the expanded arsenal, weapon list, compatibility, measurements |
| `game/scripts/unlocks.gd` | what is unlocked: weapons by level, attachments by mastery and level (Phase 19) |
| `game/scripts/progress_preview.gd`, `ui_hud_notices.gd` | in-match progression notices (Phase 19) |
| `game/scripts/dev/progression_dev.gd`, `progression_panel.gd`, `game/tools/progression_dev.gd` | development-only progression tools, test profiles only (F9 with `-- --iron-line-dev --iron-line-dev-profile`) |
| `game/tools/progression_test.gd` | unlock progression: XP, levels, mastery, unlocks, real match events, saves, LAN validation (CI) |
| `docs/PHASE_19_UNLOCK_PROGRESSION.md` | Phase 19: XP, levels, weapon mastery, unlock tables, save migration, LAN validation |
| `game/scripts/loadouts.gd`, `ui_loadouts.gd`, `ui_weapon_customize.gd` | loadouts (Phase 20): the model, the Loadouts page, the customization screen |
| `game/scripts/weapons/weapon_finishes.gd`, `game/data/weapon_finishes.json` | cosmetic weapon finishes (shared materials) |
| `game/tools/loadout_test.gd` | loadouts, customization, finishes, saves, matches, LAN rules (CI) |
| `docs/PHASE_20_LOADOUT_CUSTOMIZATION.md` | Phase 20: loadouts, customization screen, finishes, save migration, LAN validation |
| `game/scripts/challenges.gd`, `game/data/challenges.json`, `ui_challenges.gd` | challenges and achievements (Phase 21): the manager, the definitions, the Challenges page |
| `game/tools/challenge_test.gd` | challenges, tiers, achievements, rewards, mastery finishes, saves, matches, menu, LAN rules (CI) |
| `docs/PHASE_21_MASTERY_CHALLENGES.md` | Phase 21: challenge architecture, definitions, rewards, mastery finishes, save migration, LAN validation |
| `game/tools/results_test.gd` | headless test of XP, ranks, history and the results screen (CI runs it) |
| `game/tools/lan_results_test.gd` | LAN match results with a host and two client processes (CI) |
| `game/scripts/results_screen.gd` | the end-of-match results screen |
| `docs/PHASE_7_MATCH_PROGRESSION.md` | Phase 7: results, XP, ranks, save format v3, tests and measurements |
| `game/scripts/game_authority.gd` | decides all combat: shots, reloads, grenades, damage, deaths, respawns (single player now, the LAN host later) |
| `docs/OFFLINE_FIRST_ARCHITECTURE.md` | how the game works and the offline-first design |
| `docs/LAN_MULTIPLAYER_PLAN.md` | the LAN multiplayer design |

Run the tests the way CI does:

```bash
godot --headless --path game --import
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/smoke_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/bot_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/match_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/weapons_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/progress_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/profile_store_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/authority_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_process_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_sync_test.gd
```

```bash
godot --headless --path game --script res://tools/net_sync_unit_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_combat_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_bots_test.gd
```

```bash
godot --headless --path game --fixed-fps 60 --script res://tools/results_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_results_test.gd
```

```bash
godot --headless --path game --script res://tools/lan_stability_test.gd
```

`--fixed-fps 60` runs game time as fast as the machine allows (a whole match takes
seconds); the tests also pass without it, in real time. They must end with
`smoke test passed`, `bot test passed`, `match test passed`, `weapons test passed` and
`progress test passed`,
and print no `FAIL`,
`SCRIPT ERROR` or `Parse Error` lines. The tests use their own settings files, so
they never change your settings.

Export the builds:

```bash
godot --headless --path game --export-release "Web" ../build/web/index.html
godot --headless --path game --export-release "Windows Desktop" ../build/windows/IronLine.exe
```

Art and sound sources are listed in [CREDITS.md](CREDITS.md).
