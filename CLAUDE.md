# Iron Line: rules for Claude Code

Iron Line is a modern military first-person shooter made with Godot 4.4.1 (Forward+
on Windows since Phase 23, with Godot's automatic OpenGL fallback; GL Compatibility in
the browser). Keep every shader working in both renderers. It ships as a browser game and a Windows game. Plan and
status: `docs/ROADMAP.md`.

| Path | What it is |
|---|---|
| `game/` | the Godot project. Its version is `config/version` in `game/project.godot`. |
| `game/scripts/` | game code, one script per part. Keep scripts focused; don't grow one giant `main.gd`. |
| `game/scripts/game_authority.gd`, `arsenal.gd`, `local_input.gd`, `combat_presenter.gd` | gameplay authority, per-soldier weapon state, local input, effects (see "Gameplay authority" below) |
| `game/tools/smoke_test.gd` | headless test of the training ground (CI) |
| `game/tools/bot_test.gd` | headless test of the bots and the arena (CI) |
| `game/tools/match_test.gd` | headless test of matches, with a whole bots-only match (CI) |
| `game/tools/weapons_test.gd` | headless test of weapons, explosives, pickups and stairs (CI) |
| `game/tools/bot_aim_bench.gd` | bot danger per difficulty, for tuning `bot_skill.gd` |
| `game/tools/screenshot.gd` | renders screenshots under xvfb |
| `.github/workflows/ci.yml` | CI: game tests, server tests, web and Windows exports, screenshots |
| `server/` | the old accounts Worker `iron-line-api`. **Kept but unused**: the game is offline-first and never contacts it. Don't build on it or delete it without the owner's decision. Since Phase 19 it reads a frozen copy of the old rules (`server/src/progression_rules.json`), not the game's. |
| `game/data/progression.json` | XP, levels, weapon unlocks and weapon mastery; change them only here (attachment unlock requirements: in each attachment's `.tres`) |
| `game/scripts/profile_store.gd`, `safe_file.gd` | local profile saving: versions, migration, validation, safe writes, backups |
| `docs/OFFLINE_FIRST_ARCHITECTURE.md`, `docs/LAN_MULTIPLAYER_PLAN.md` | the architecture and the LAN plan; follow them |
| `launcher/` | the Windows launcher, `IronLineLauncher.exe` (separate Godot project, its own `config/version`): Play, installed version, Verify, Repair, and updates once a signed update server exists. Adapted from the owner's Last Light launcher. |
| `tools/build_windows.sh`, `tools/build_launcher_windows.sh` | Windows builds of the game and launcher, version-stamped (`tools/set_exe_resources.cjs`) |
| `tools/package_windows.sh`, `tools/release_check.py`, `tools/godot_licenses.gd` | the portable release package, manifest and checksums; release content checks; Godot's licence texts |
| `release/` | the player guides shipped in the package (`{VERSION}` is filled in) |
| `game/scripts/graphics.gd`, `environment_kit.gd`, `benchmark.gd`, `game/shaders/` | Phase 9: graphics quality and platform asset sets, the upgraded Compound (materials, terrain, visual-only dressing), the built-in benchmark |
| `game/textures/env_hq/`, `game/models/nature_hq/` | **Windows-only** high-detail assets (2K/4K PBR, full-detail Poly Haven models); excluded from the Web export |
| `game/textures/env/`, `game/models/nature/` | the browser's optimised assets (and Windows' distant copies of the models) |
| `docs/PHASE_9_ENVIRONMENT_UPGRADE.md` | Phase 9: platforms, assets, settings, measurements |
| `game/scripts/weather.gd`, `interactive.gd`, `game/shaders/ground_blend.gdshader` | Phase 23: weather (a match setting; visual only, fog capped for fair play), the interactive environment (windows, lamps, crates, doors: the authority decides, clients apply), blended ground. Details: `docs/PHASE_23_ENVIRONMENT_OVERHAUL.md` |
| `game/scripts/bot_brain.gd`, `bot_personality.gd`, `squads.gd`, `bot_skill.gd`, `adaptive_difficulty.gd`, `game/scripts/dev/ai_debug.gd` | Phase 24: the bot AI (states chosen by a small utility decision, noticing, memory), personalities, squads (shared sightings only), the five difficulties (old ids mapped by `BotSkill.normalize`), adaptive difficulty (single player only), the development overlay (F10). Details: `docs/PHASE_24_ADVANCED_BOT_AI.md` |
| `game/tools/world_test.gd`, `game/tools/map_shots.gd` | the world test (CI); screenshots of every map per weather |
| `docs/PHASE_8_WINDOWS_RELEASE.md` | the Windows release: package, launcher, installing, updating, LAN testing on real PCs, measurements |

## Development

- **Testing:** before calling a change complete, run what CI runs:
  - `godot --headless --path game --import`
  - `godot --headless --path game --fixed-fps 60 --script res://tools/smoke_test.gd`, which
    must print `smoke test passed` with no `FAIL`, `SCRIPT ERROR` or `Parse Error` lines;
  - the same for `bot_test.gd` (`bot test passed`), `match_test.gd` (`match test passed`)
    and `weapons_test.gd` (`weapons test passed`);
  - the same for `progress_test.gd` (`progress test passed`),
    `profile_store_test.gd` (`profile store test passed`), `authority_test.gd`
    (`authority test passed`), `results_test.gd` (`results test passed`) and
    `environment_test.gd` (`environment test passed`), `maps_modes_test.gd`
    (`maps and modes test passed`), `release_test.gd` (`release test passed`) and
    `weapon_visuals_test.gd` (`weapon visuals test passed`) and `attachments_test.gd`
    (`attachments test passed`) and `ads_test.gd` (`ads test passed`);
  - `lan_test.gd` (`lan test passed`), `lan_process_test.gd` (`lan process test
    passed`), `lan_sync_test.gd` (`lan sync test passed`), `net_sync_unit_test.gd`
    (`net sync unit test passed`), `lan_combat_test.gd` (`lan combat test passed`) and
    `lan_bots_test.gd` (`lan bots test passed`), `lan_attachments_test.gd` (`lan attachments test passed`), `lan_results_test.gd` (`lan results
    test passed`), `lan_stability_test.gd` (`lan stability test passed`) and
    `lan_modes_test.gd` (`lan modes test passed`), without
    `--fixed-fps`;
  - for the launcher or release tooling: `launcher/tools/run_launcher_test.sh <IronLine.exe>`,
    `run_update_test.sh`, `run_reliability_test.sh`, `run_repair_test.sh`, then
    `tools/package_windows.sh`, `python3 tools/release_check.py build/release/IronLine-<v>-windows`
    and `launcher/tools/package_check.gd` (see CI for the exact commands);
  - `--fixed-fps 60` makes them fast; measure time in frames, not with the real clock;
  - `npm test` in `server/` (CI still runs it while the folder is kept);
  - a successful web export.
- **Add tests:** each new feature gets checks in `smoke_test.gd`, `bot_test.gd`,
  `match_test.gd` or `weapons_test.gd`. Tests and tools set `Settings.file` to their own file first, so they
  never overwrite the player's settings.
- **Bot difficulty is skill only** (`bot_skill.gd`): perception, reaction, aim and
  tactics; never extra health or damage. After changing it, run `bot_aim_bench.gd`
  and keep each level more dangerous than the one below.
- **Check visuals** with `tools/screenshot.gd` (see its header) when changing what the
  game looks like.
- **Browser:** keep it working. LAN play is Windows only: the LAN button is hidden in the
  browser and `network_manager.gd` refuses to start there. Never load the LAN scripts
  from code that runs in the browser before checking `NetworkManager.is_supported()`.
- **LAN:** networking code lives only in `network_manager.gd`, `lan_discovery.gd`,
  `lan_lobby.gd`, `lan_menu.gd`, `net_match.gd`, `net_puppet.gd` and `net_combat.gd` (the
  authority test checks this). Combat: clients never send shots, targets or hits, only
  the trigger in their commands; the host's weapon fires and the host's authority
  decides hits, damage, deaths and scores, then tells clients with numbered reliable
  events (visual shots unreliable). Lag compensation rewinds hitboxes only, at most
  250 ms, never past what the host sent. Don't change weapon balance for networking.
  Bots in LAN matches run only on the host (the single-player AI, unchanged), with ids
  -1, -2... in `NetMatch.soldiers` (never a peer id); clients only show them. Keep
  single-player bot behaviour identical. In a match the host simulates every player from validated commands
  (identity = the connection's peer id, never a value in a message); clients only
  predict their own player and show the rest. Keep one movement function,
  `player.gd` `step_movement()`, for local play, the host and client replays. Frequent
  state goes unreliable-ordered; spawns, respawns and removals reliable. The host (peer 1)
  owns the lobby and is the only gameplay authority; host-to-client messages are
  `@rpc("authority")`; anything a client sends is validated on the host. Ports: 7777
  (game) and 7778 (discovery). Bump `LanLobby.PROTOCOL` when lobby or game messages
  change incompatibly. Run `lan_test.gd` and `lan_process_test.gd` after LAN changes
  (no `--fixed-fps`: they use real time).
- **Gameplay authority:** every change to gameplay state goes through
  `game_authority.gd`. Soldiers and weapons *request* actions (`request_fire`,
  `request_reload`, `request_switch`, `request_grenade`, `give_weapon`); damage goes
  through `apply_damage` / `explode`, respawns through `respawn`. Methods named
  `auth_*` are called only by the authority. Soldiers never read `Input` (only
  `local_input.gd` does); effects come from the authority's events
  (`combat_presenter.gd`, `present_shot`). Bots think and shoot only where
  `is_authority` is true. No networking code until Phase 3; `authority_test.gd`
  checks all of this.
- **Match results and XP:** XP, levels and ranks come only from
  `game/data/progression.json` (through `progression.gd`). A match is recorded through
  `main.record_match()` → `profile.apply_match()`, which refuses a `match_id` already
  in the history (Phase 19: or in `processed`, the last 200 ids). In LAN the host alone
  counts what happened (kills by weapon, assists, captures) and sends the counts; each
  computer turns them into its own XP. Unlocks: `unlocks.gd` only (weapons by level in
  `progression.json`, attachments by the `unlock_requirement` in their resource);
  locked items are filtered before use, never deleted from the save. See
  `docs/PHASE_7_MATCH_PROGRESSION.md` and `docs/PHASE_19_UNLOCK_PROGRESSION.md`.
- **Platforms and graphics:** Windows is the primary platform (best look, Low to
  Ultra, high-detail assets); the browser is secondary (optimised assets, Low to
  High). Don't reduce Windows quality for the browser's sake: give the browser its own
  copy instead, and keep Windows-only assets out of the Web export
  (`export_presets.cfg`; `environment_test.gd` checks it). Environment dressing must
  never have collision, and the upgraded look must never change colliders, spawns or
  the navigation mesh (`environment_test.gd`). A match must never wait for visual
  assets (`EnvironmentKit.assets_ready()`): a stalled main thread can drop a LAN
  connection. Windows-only textures (`textures/env_hq`, `models/nature_hq`,
  `models/props_hq`) are imported GPU-compressed (S3TC, normal maps RGTC) with
  mipmaps; `release_test.gd` checks every one. Textures Godot extracts from a model
  (GLB) are committed with their `.import` files: a fresh headless import doesn't
  extract them, and would embed them uncompressed. (BPTC looks marginally better but takes
  about 10 minutes to import and is decoded in software by CI's renderer.) A map's
  look loads through `EnvironmentKit.use_map()`, which releases the other maps'
  assets; list every material kind and model a map uses in `MAP_KINDS`/`MAP_MODELS`.
- **Weapon visuals (Phase 15):** the weapons are original designs built in code
  (`scripts/weapons/weapon_designs.gd`); never copy a real weapon's or another game's
  design. Keep the conventions the arms, aiming and effects rely on: barrel along -Z,
  grip point at the origin, the `muzzle` and `sight_height` metas taken from the
  markers, every mount and reference marker present (`weapon_visuals_test.gd`).
  Default attachments are separate parts under their markers (first person); third
  person merges each gun into one mesh. Every surface uses a shared finish
  (`weapon_materials.gd`). Visuals and effects never change damage, ammunition, fire
  rate or authority. `assets/weapons/textures_hq` is Windows-only; its detail texture
  is GPU-compressed with mipmaps but not imported as a normal map (its blue channel is
  roughness). Run `weapon_shots.gd` with `--fixed-fps 60` so effects are caught.
- **Weapon attachments (Phase 16):** definitions are resources in
  `resources/attachments/` listed in `library.tres`; saves and network messages use
  their `id` only, never a path, and an id never changes once released. Anything read
  from a save or the network goes through `AttachmentCatalog.clean()` (unknown or
  incompatible entries show the default). Attachments are visual only: never put
  gameplay modifiers in `attachment_def.gd` (a separate resource, applied by the
  authority, when they come). The profile's `attachments` key is optional (profile
  version 3 kept); keep unknown ids in the file. The LAN protocol is 11 (Phase 24: five
  bot difficulties, squads and personality variety in the lobby).
  **Bot AI (Phase 24):** bots run only on the gameplay authority; give them nothing a
  soldier couldn't see, hear or be told by a squadmate (`bot.can_see`, `hear`,
  `squads.report`), and never touch health or damage outside `GameAuthority`. Bot
  difficulty ids are `recruit`, `regular`, `hardened`, `veteran`, `elite`; always pass
  a difficulty read from a save or the network through `BotSkill.normalize` (the old
  `easy`/`normal`/`hard`/`nightmare` map onto them).
  Challenges (Phase 21, `challenges.gd`, `data/challenges.json`) are completed only in
  `profile.apply_match` from the authority's counts, and rewarded once per id; add
  challenges in the data file, not in code. Since Phase 20
  a weapon's cosmetic finish travels as the `finish` entry of its configuration
  (`weapon_finishes.gd`); finishes are materials only, never statistics. Loadouts
  (`loadouts.gd`) are the source of the player's weapons and configurations: edit them
  only through its checked functions. The test panel
  (`dev/attachment_panel.gd`) stays development-only.
- **Aiming down sights (Phase 17):** presentation only. The gameplay aim (`_aim`,
  `aim_time`, spread, movement speed while aiming) stays in `weapon.gd`/`weapon_data.gd`
  and is untouched; the view has its own blend (`ads_amount()`). How a sight looks
  comes from ADS profiles (`resources/ads/`, `ads_profile.gd`) picked by
  `AdsCatalog.profile_for(weapon, optic)`: never write per-weapon or per-optic numbers
  into the camera or weapon code. The view must return to the hip on weapon switch,
  death, pause and menus (`reset_ads()`). New settings are optional keys with
  defaults (`Settings.ADS_DEFAULTS`); the aim key can't be the fire button.
  Returning to the main menu unloads a match that can't be continued. Measure with
  `tools/perf_bench.gd` (CPU, memory, repeated matches), `tools/map_soak.gd` (stuck or
  falling bots) and the in-game benchmark (`--iron-line-benchmark-map=all`).
- **Interface:** one style for every screen: `scripts/ui_theme.gd` (palette, Theme,
  factories). Set the theme on each CanvasLayer's root Control (a CanvasLayer doesn't
  pass the window's theme down). HUD panels (`ui_hud_*.gd`) update when their values
  change, not by rebuilding text every frame. Show only settings that work, and only
  information the rules allow (the minimap never shows enemies). Keep the names the
  tests use (`hud.gd`'s `_menu_settings`, `_option_rows`, `LanButton`...). See
  `docs/PHASE_12_UI_POLISH.md`.
- **Audio:** sounds are made by `tools/audio/build_audio.py` (CC0 sources only,
  pinned and credited in `CREDITS.md`). Don't edit `game/sounds/` by hand; change the
  script and rerun it. Keep the Windows set (`sounds/win/`) and the browser set
  (`sounds/web/`) apart in the export filters, and keep the high-quality sources out of
  the repository. Short effects are WAV (QOA): starting an Ogg costs about 0.7 ms.
  Sounds only follow events that already exist: never add a sound that reveals
  something a player couldn't otherwise know, nor ambience that resembles gunfire. See
  `docs/PHASE_11_AUDIO_ATMOSPHERE.md`.
- **Windows release:** never publish, upload or sign anything without the owner's
  explicit approval. The launcher never touches player data (`%APPDATA%\IronLine`); it
  writes only `IronLine.exe`/`.pck` in the game folder and its own
  `%APPDATA%\IronLineLauncher`. It trusts no signing key yet (`launcher/keys/` is
  empty): never copy Last Light's key into it. Don't change `launcher/` beyond what a
  task asks.
- **Offline-first:** single player and LAN must work with no internet. No accounts,
  cloud saves or required servers.
- **Save data:** `user://profile.json` (format version 6, written by
  `profile_store.gd`), its `.bak`, `backups/`, `profile.v1.json` to `profile.v5.json`,
  and
  `user://settings.cfg` (Windows: `%APPDATA%\IronLine`; browser: IndexedDB). Always
  write through `safe_file.gd`. Never read, change or delete the legacy
  `user://account.cfg`. Don't change save formats or locations without discussing
  migration first; a format change bumps `ProfileStore.VERSION`, adds a migration and
  fixture tests in `profile_store_test.gd`.
- **Maps and modes:** every map is listed in `scripts/map_catalog.gd` (name,
  description, players, size, preview, script) and built by a script that extends
  `battle_level.gd`: collision blocks through `cover()` / `block()` under the navigation
  region, team spawns, Domination zones A/B/C on the navigation mesh, `half_size()`,
  `indoor_boxes` and `hum_points` for the ambience, and visual-only dressing in
  `_dress()`. Keep maps point-symmetric so neither team has the better side, and
  render a new preview with `tools/map_previews.gd`. Modes are in
  `match_settings.gd` (`MODES`, `TEAM_MODES`); the match rules in `skirmish.gd`, with
  Domination's zones in `domination.gd`. Only the host's (or single player's)
  `skirmish.gd` decides captures, points, the countdown and the end; LAN clients get
  them from `net_combat.gd`. `maps_modes_test.gd` checks every map's navigation and
  balance. See `docs/PHASE_13_MAPS_AND_MODES.md`.
- **Original content only:** names, maps and designs are Iron Line's own; no copies of
  existing games. Third-party assets are CC0 or clearly licensed, and listed in
  `CREDITS.md`.

## GitHub workflow

- The first setup commit went straight to `main` at the owner's request.
- From now on: work on a `claude/<topic>` branch made from `origin/main`, unless the
  owner asks for a direct push.
- Commit and push only when asked. Open pull requests only when asked. Never merge; the
  owner merges.
- Never commit build output (`build/`), `.godot/`, `node_modules/`, credentials, keys or
  `export_credentials.cfg`.
- Never deploy anything to Cloudflare without the owner's explicit approval: no
  `wrangler deploy`, no `--remote` database commands.
- Never commit the deployed Worker's address (it contains the Cloudflare account name),
  `server/.wrangler/` or any Cloudflare token. Write `<api worker host>` instead.

## Versioning

- `MAJOR.MINOR.PATCH`, no leading zeros. Versions only go up; never publish two builds
  under the same version.
- Current version: **0.2.0**, release candidate 1 (`game/project.godot`; nothing
  published yet). A release candidate's label goes in `release/RELEASE_NOTES.txt`, not
  in the version: the launcher, the package script and the Windows version stamp take
  three numbers only. If a candidate changes, the next one is a new version (0.2.1). The Windows
  build stamps it into `IronLine.exe`, where the launcher reads it; the package script
  refuses an `.exe` whose stamp differs.
- The launcher's own version is `config/version` in `launcher/project.godot` (0.1.0);
  it changes only when the launcher changes.
