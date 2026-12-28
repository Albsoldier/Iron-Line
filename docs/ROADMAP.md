# Iron Line roadmap

Updated 2026-12-18 by the Phase 0 audit. The project has moved to an **offline-first**
plan: single-player and LAN play with no internet, no accounts and no cloud saves.
See [OFFLINE_FIRST_ARCHITECTURE.md](OFFLINE_FIRST_ARCHITECTURE.md) and
[LAN_MULTIPLAYER_PLAN.md](LAN_MULTIPLAYER_PLAN.md).

## Architecture decisions (owner, 2026-12-18)

1. The game is completely offline-first.
2. Single-player works without an internet connection.
3. LAN multiplayer works without external servers or internet.
4. Any player can host a LAN match from inside the game.
5. Godot's multiplayer architecture, with the host as the authority.
6. Each computer stores its own local player profile and progression.
7. Single-player and LAN share gameplay systems.
8. No mandatory online accounts, Cloudflare Workers, D1 database or cloud saves.
9. Browser single-player compatibility is kept where possible.
10. LAN multiplayer is primarily a Windows feature.

Still in force from the earlier choices: modern military setting with original names;
team deathmatch and free-for-all; bot difficulty Easy to Nightmare as skill only;
hitscan guns plus projectile grenades and launchers; Windows plus browser builds with
the GL Compatibility renderer; CC0 art (toon soldiers, Ultimate Gun Pack, Poly Haven).

## Already built (the earlier roadmap)

These were the earlier phase numbers. They're listed here so the new numbering below
doesn't get confused with them.

| Earlier phase | What was built | Status at `420ecfe` |
|---|---|---|
| Setup | Godot project, CI, smoke test, web and Windows exports | done |
| Feel | movement, look, rifle and pistol, training ground, settings | done |
| Bots | arena with navigation mesh, bot AI, death and respawn | done |
| Match loop | team deathmatch, free-for-all, score limit, timer, scoreboard, end screen | done |
| Weapons (4A) | SMG, shotgun, sniper, grenades, launcher pickup, stairs | done |
| Art and sound (4B) | toon soldiers, gun models, first-person hands, textures, props, CC0 sounds | done |
| Accounts (5) | `server/` Worker and D1, accounts, cloud saves, server-side XP | built and tested; **superseded** by decision 8; deployment status unknown |

## Phases (offline-first plan)

Every phase keeps single-player playable and the existing tests green (smoke, bot,
match, weapons, progress), and adds its own tests. A test change that removes a check
must say why in the pull request.

### Phase 0 — Architecture audit

Status: **done** (this document set)

**Objectives**

- Document the current architecture, every online dependency, the save formats and the risks.
- Design the local progression system and the LAN architecture.
- Update this roadmap.

**Expected code areas**

- `docs/OFFLINE_FIRST_ARCHITECTURE.md`, `docs/LAN_MULTIPLAYER_PLAN.md`, `docs/ROADMAP.md` only.

**Dependencies**

- None.

**Risks**

- Designs based on Godot behaviour not yet tested here (marked as assumptions in the documents).

**Testing**

- The baseline tests were run on `420ecfe`: smoke 83, bot 39, match 44, weapons 41, progress 32, server 12, all passing. `online_test.gd` wasn't run (it needs a running Worker).

**Completion criteria**

- The three documents exist; no other file changed; the owner approves the plan.

### Phase 1 — Offline local profiles and progression

Status: **done** (merged in Albsoldier/Iron-Line#6). Owner decisions,
2026-12-18: `server/` is kept but unused (its CI test job stays); `user://account.cfg` is
left untouched and never read; profile export and import come later.

**Objectives**

- Remove online accounts from the game: no sign-in, no uploads, no cloud settings.
- Make `profile.json` versioned (v2), validated, written atomically, with `.bak`, daily backups and corruption recovery.
- Migrate v1 profiles safely: drop `pending`, which is already counted; keep a permanent copy of the original.
- Move the sleeve camo into the profile; keep every XP, level and unlock rule unchanged.
- Give settings the same safe writing and a version.

**Expected code areas**

- New `game/scripts/profile_store.gd`; `profile.gd`, `settings.gd`, `main.gd` (calls to `account`), `hud.gd` (profile screen without the account section).
- Removing `account.gd` and `api.gd` from the game (the files stay in an archive branch, or are deleted, as the owner chooses).
- `progress_test.gd` updated; new `profile_store_test.gd` with saved fixtures.
- `ci.yml`: drop the `online` job and the API-address step. The `server` job stays until the owner decides about `server/`.
- `project.godot`: remove `[iron_line] api_base_url` (a project-setting change, approved with this phase).

**Dependencies**

- Phase 0 approval.
- Owner decisions: what happens to `server/` and any deployed Worker; `account.cfg` handling; profile export and import.

**Risks**

- Losing progress during migration: mitigated by the permanent `profile.v1.json` copy and fixture tests.
- Rename behaviour on Windows, and IndexedDB persistence in the browser: tested in this phase.
- Breaking the browser build: CI web export plus a manual browser check.

**Testing**

- Fixture tests: v1 with and without `pending`, truncated, garbage, newer version, missing file.
- A crash between writes leaves the last good profile.
- Every existing test passes; a manual Windows check that `%APPDATA%\IronLine` holds `profile.json`, `.bak` and `backups/`.
- Browser: progress survives a page reload.

**Completion criteria**

- No code path in the game opens a network connection.
- Progression rules are unchanged (the `progress_test.gd` XP and level checks still pass).
- Corruption and migration tests pass; the docs (README, CLAUDE.md) describe offline profiles.

### Phase 2 — Shared gameplay authority

Status: **done** (merged in Albsoldier/Iron-Line#7). What was
built: `game_authority.gd` (requests, validation, the one hitscan trace, damage,
friendly fire, deaths, regeneration, explosions, respawns), `arsenal.gd` (per-soldier
ammunition and timers), `local_input.gd` (keyboard, mouse and gamepad), and
`combat_presenter.gd` (effects from the authority's events). `skirmish.gd` takes any
number of human soldiers. `authority_test.gd` covers it, including two humans
fighting and the `OfflineMultiplayerPeer` check. The match authority stays in
`skirmish.gd` rather than a new `match_authority.gd`.

**Objectives**

- Put every gameplay change behind one authority API: fire, reload, switch, grenade, damage, death, respawn, pickups, scores.
- Merge the duplicated hit code (`weapon.gd` `_trace()`, `bot.gd` `_fire()`) into one function.
- Put input behind an input source per soldier (local, bot, test; network later).
- Generalise `skirmish.gd` from one `player` to any number of human soldiers (per-soldier reports and respawns).
- Still no networking: single-player runs entirely through the authority.

**Expected code areas**

- New `match_authority.gd` (or a refactored `skirmish.gd`) and `soldier_input.gd`; `player.gd`, `weapon.gd`, `bot.gd`, `explosives.gd`, `pickup.gd`, `hud.gd` (bind to a soldier and to match state).

**Dependencies**

- Phase 1 (clean local persistence to report results into).

**Risks**

- Regressions in feel (input latency, recoil) or bot behaviour: guarded by the existing tests and the aim benchmark.
- A large refactor: done in small pull requests, each with every test green.

**Testing**

- The existing suites unchanged and passing.
- New unit tests on the authority API with two human soldiers in one process.
- `bot_aim_bench.gd` results within ±15% of the previous ones.
- A spike test confirming `OfflineMultiplayerPeer` behaviour (`is_server()`, `call_local`).

**Completion criteria**

- Single-player behaves as before.
- No gameplay state is changed outside the authority.
- Two local human soldiers can fight in a test.

### Phase 3 — LAN hosting and lobby

Status: **done** (merged in Albsoldier/Iron-Line#8). Built:
`network_manager.gd`, `lan_discovery.gd`, `lan_lobby.gd`, `lan_menu.gd`; ports 7777 and
7778 (owner's choice); host-only settings and match start; version check; tests
`lan_test.gd` and `lan_process_test.gd`. Not built: kick and "ready". Not tested: two
real Windows PCs. The host's match is still its own, with bots; remote players join the
fight in Phases 4 and 5.

**Objectives**

- Host and join with `ENetMultiplayerPeer`.
- LAN discovery (UDP query and reply) with a manual-address fallback.
- Version and protocol check; a lobby with the player list, teams, kick, ready, and the host's match settings.
- Disconnect handling in the lobby; LAN menus hidden in the browser.

**Expected code areas**

- New `net_session.gd`, `lan_discovery.gd`; menu and lobby screens in `hud.gd` (or a new `lobby_ui.gd`); settings for ports and player name.

**Dependencies**

- Phase 2 (the authority API that clients will call).

**Risks**

- Windows firewall prompts; broadcast blocked on some networks; several network cards.
- Browser build accidentally starting networking.

**Testing**

- Loopback tests: host plus two clients in separate headless processes; discovery on one machine; a version mismatch refused; a client leaving the lobby; the host closing.
- Manual: two Windows PCs on one router, firewall prompt accepted.

**Completion criteria**

- Two Windows PCs can find each other, join, see the same lobby, and leave cleanly.
- A different game version is refused with a clear message.
- The browser build is unchanged.

### Phase 4 — Player synchronization

Status: **done** (merged in Albsoldier/Iron-Line#9). Built:
`net_match.gd`, `net_puppet.gd`, `player.gd` `step_movement()`, `bot_model.gd`
`pose_net()`; host-authoritative movement with client prediction and correction,
interpolated remote players, animation and weapon-state sync. Tests:
`lan_sync_test.gd` (host plus three client processes) and `net_sync_unit_test.gd`.
Shooting is off in LAN matches and there are no bots in them yet. Not tested: two real
Windows PCs.

**Objectives**

- Spawn every soldier on every machine (`MultiplayerSpawner` with a custom spawn function).
- Replicate movement (owner-written, host-validated) with interpolation.
- Replicate aim, crouch, weapon and animation state; show remote humans with the toon soldier body.

**Expected code areas**

- `player.gd` (a remote-view mode), `bot_model.gd` (driven by replicated state), the spawner and synchronizer setup, `arena_level.gd` spawn points.

**Dependencies**

- Phase 3.

**Risks**

- Jitter or rubber-banding; the host's movement validation rejecting valid moves (stairs, slopes).

**Testing**

- Loopback test: a scripted client walks a route (stairs included); the host's copy stays within 0.3 m; teleport attempts are refused.
- Interpolation smoothness checked in screenshots or recordings.

**Completion criteria**

- Players see each other move, crouch, aim and switch weapons smoothly on a real LAN.

### Phase 5 — Multiplayer combat

Status: **done** (merged in Albsoldier/Iron-Line#10). Built:
`net_combat.gd`, `net_match_view.gd`; the trigger, grenades and view time in the
commands; host-run weapons, hit registration, damage, deaths, respawns with spawn
protection, grenades and rockets, scores, the clock and the result; bounded lag
compensation; each player's own main weapon. Tests: `lan_combat_test.gd` (host plus
three client processes, three matches) and new checks in `authority_test.gd`. Not
tested: two real Windows PCs.

**Objectives**

- Host-authoritative hitscan from client fire requests, with client-side prediction of effects and ammo.
- Grenades and rockets simulated on the host; explosions as events; ammo, reload and pickup authority.
- Health, death, respawn, kill feed and hit markers from host events.

**Expected code areas**

- `match_authority.gd`, `weapon.gd` (prediction and requests), `explosives.gd`, `grenade.gd`, `rocket.gd`, `pickup.gd`, `hud.gd`.

**Dependencies**

- Phase 4.

**Risks**

- Shots that look like hits but don't count (no lag compensation at first).
- Duplicated or missing effects; double-counted kills.

**Testing**

- Loopback tests: client shoots host and host shoots client (exact damage, head and limb zones); a grenade over a wall; an empty magazine refused; the launcher pickup taken by one player only; a kill counted once on every machine.

**Completion criteria**

- Two players can fight a full match on a LAN with correct damage, kills and scores on both machines.

### Phase 6 — Multiplayer bot integration

Status: **done** (merged in Albsoldier/Iron-Line#11). Built:
host-run bots in LAN matches (the single-player AI, unchanged), the lobby's `bots`
setting and bot plan, match-scoped bot ids, bots in snapshots, combat and the
scoreboard, bots forgetting players who leave. Tests: `lan_bots_test.gd` (host plus two
client processes, three matches); measurements: `lan_bots_bench.gd`. Not tested: two
real Windows PCs.

**Objectives**

- Host-run bots fight humans from every peer.
- 'Bots fill empty slots', and bots replace leaving players when enabled.
- Bot shots through the shared host trace.

**Expected code areas**

- `skirmish.gd` / `match_authority.gd` (seats, teams), `bot.gd`, `bot_brain.gd` (targets on every peer).

**Dependencies**

- Phase 5.

**Risks**

- Host CPU with 8 humans plus bots; bots seeing and aiming at replicated positions correctly.

**Testing**

- Loopback 2v2 humans plus 3v3 bots to the score limit; the bots-only CI match still passes; host frame time measured.

**Completion criteria**

- A mixed human and bot LAN match plays to the end with sensible bot behaviour.

### Phase 7 — Match results and local persistence

Status: **done** (merged in Albsoldier/Iron-Line#12). Details: [PHASE_7_MATCH_PROGRESSION.md](PHASE_7_MATCH_PROGRESSION.md).

**Objectives**

- The host sends each peer its own end-of-match line; each machine records it in its own profile.
- LAN and abandoned-match statistics; the end screen with LAN results and XP.
- What a host leaving counts for (owner decision).

**Expected code areas**

- `match_authority.gd` (reports), `profile_store.gd` / `profile.gd` (`lan_matches`, `abandoned`), `hud.gd` (end screen).

**Dependencies**

- Phases 1 and 5.

**Risks**

- Results applied twice, or lost when the host leaves at the end.

**Testing**

- Loopback: a finished match, XP equal to `Progression.xp_for_match()` on each peer; the host quitting mid-match; a client quitting; a profile write failure recovered.

**Completion criteria**

- Every human's local profile is updated exactly once, correctly, after every LAN match outcome.

### Phase 8 — LAN stability and Windows release

Status: **built, awaiting review** (branch `claude/phase-8-windows-release`). Built:
version 0.1.0 stamped into `IronLine.exe`; the Iron Line launcher (adapted from the
owner's Last Light launcher) with Verify and Repair; the portable Windows package,
manifest, checksums and player guides; LAN fixes (stuck loading, a kicked player left
in the lobby, capacity checked with the wrong teams after a free-for-all, closing the
game without a goodbye, a 2 s interruption dropping everyone); `lan_stability_test.gd`,
`lan_net_bench.gd`. Release channel chosen: a portable ZIP plus the launcher. Details:
[PHASE_8_WINDOWS_RELEASE.md](PHASE_8_WINDOWS_RELEASE.md). **Not done:** testing on real
Windows PCs (none available to the cloud session), a 20-minute soak, code signing,
an update server.

**Objectives**

- Soak and stress testing; timeout and bandwidth tuning; error messages.
- Windows build with the version stamp, firewall guidance, a release checklist.
- Decide the release channel (itch.io, a zip, or a launcher).

**Expected code areas**

- `ci.yml` (Windows export, the version stamp), `README.md`, a release guide; any fixes found.

**Dependencies**

- Phases 1 to 7.

**Risks**

- Problems only seen on real networks (Wi-Fi loss, sleep, firewalls); antivirus false positives on an unsigned exe.

**Testing**

- A 20-minute soak with bots and scripted clients; a manual 4 to 8 PC LAN session checklist; clean install on a fresh Windows PC; the browser single-player check.

**Completion criteria**

- A Windows release that strangers on one LAN can install, host, find, join and finish matches with, with no internet.

### Phase 9 — Environment graphics and realism

Status: **built, awaiting review** (branch `claude/phase-9-environment-upgrade`).
Windows is the primary platform, the browser secondary. Built:
- the upgraded Compound: PBR materials, a blended terrain, grass, pebbles, hills,
  Poly Haven trees, bushes and boulders;
- Windows high-detail assets (2K/4K textures, full-detail models with distance
  switching) and browser copies, kept apart by the export filters;
- Low/Medium/High (+ Ultra on Windows);
- a Classic switch, a built-in benchmark, and `environment_test.gd`.

Layout, collision, navigation and gameplay are unchanged. Details:
[PHASE_9_ENVIRONMENT_UPGRADE.md](PHASE_9_ENVIRONMENT_UPGRADE.md). **Not done:**
measurements on real GPUs (needs the benchmark on a Windows PC).

### Phase 10 — Character models

Skipped on purpose (owner, 2026-12-22): the current soldiers and animations stay.

### Phase 11 — Sound effects and battlefield atmosphere

Status: **done** (merged).
Built:
- real sound files with variations, in a Windows set and a smaller browser set;
- footsteps and impacts by surface, distant gunfire and explosions;
- buses with a limiter, a voice cap, and indoor reverb;
- wind, gusts, room tone and hum, crossfaded indoors;
- clicks and match notifications; footsteps for remote players;
- Master, Effects, Ambience and Interface volumes, Mute and Restore defaults;
- `audio_test.gd`, now in CI.

Gameplay, network messages and saves are unchanged. Details:
[PHASE_11_AUDIO_ATMOSPHERE.md](PHASE_11_AUDIO_ATMOSPHERE.md). **Not done:**
listening, and audio-thread measurements, on a Windows PC.

### Phase 12 — HUD, menus and interface polish

Status: **done** (merged).
Built:
- one military theme for every screen;
- health and ammunition panels with warnings; a minimap of you and your teammates;
- a kill feed with weapons, team colours and BOT and headshot tags;
- a new main menu (Single Player, Multiplayer, Player Profile, Settings, Credits,
  Exit Game; your rank and XP);
- a pause menu with Controls and confirmations;
- settings in four categories, with fullscreen, window size and VSync on the desktop;
- the LAN lobby in two columns with teams; the scoreboard with standings and BOT tags;
- `ui_test.gd`, now in CI.

No stamina bar: the game has no stamina. Details:
[PHASE_12_UI_POLISH.md](PHASE_12_UI_POLISH.md). **Not done:** checking it on real
Windows screens and GPUs.

### Phase 13 — New maps and game modes

Status: **done** (merged).
Built:
- two new 80 x 80 m maps, Industrial District and Woodland Outpost: point-symmetric,
  with interiors, landmarks, several routes and Poly Haven textures (2K on Windows);
- a map catalogue, and a base class every map extends (`battle_level.gd`);
- a "get ready" countdown before matches, with fire held;
- Domination: zones A, B and C, capture progress, contested zones, points per held
  zone; bots that go for the zones;
- map and mode selection with previews, in single player and the LAN lobby (host
  only); zones, captures and the countdown synchronised over LAN by the host;
- HUD zone chips, capture announcements, zones on the minimap;
- fixes: team kills in Domination, equal bot loadouts per team, zone colours on LAN
  clients;
- `maps_modes_test.gd` and `lan_modes_test.gd`, now in CI.

Details: [PHASE_13_MAPS_AND_MODES.md](PHASE_13_MAPS_AND_MODES.md). **Not done:**
hardware benchmarks and a two-PC test on Windows.

### Phase 14 — Final optimization and release testing

Status: **built, awaiting review** (branch `claude/phase-14-release-optimization`).
Version **0.2.0**, release candidate 1 (nothing published).
Built:
- measurements before and after: CPU per frame and bot time per map and mode, memory
  over repeated matches, the in-game benchmark on every map and preset;
- the Windows textures GPU-compressed with mipmaps, with anisotropic filtering by
  preset: video memory down by about two thirds, the package by about a third;
- a map's assets released when another map is played, and a finished match unloaded
  when you return to the main menu;
- fixes found by the new checks: the benchmark changing the player's settings,
  assets loaded mid-match on two maps, background loads left in memory;
- `release_test.gd` (CI), `perf_bench.gd`, `map_soak.gd`, `lan_soak.gd`;
- `RELEASE_CHECKLIST.md` for the first public Windows release.

Details: [PHASE_14_RELEASE_OPTIMIZATION.md](PHASE_14_RELEASE_OPTIMIZATION.md).
**Not done:** testing on physical Windows PCs and GPUs (the checklist).

### Phase 15 — Weapon graphics overhaul

Status: **built, awaiting review** (branch `claude/phase-15-weapon-graphics`).
Built:
- six original weapon models made in code (the AR-7, K5, M12, SR-9, P9 and RL-4),
  replacing the low-poly gun pack in first person and the soldier model's own guns in
  third person (a lighter level of detail, one mesh per gun);
- shared materials with scratch detail and edge wear (one shader, by graphics preset);
  2K detail texture on Windows, 1K in the browser;
- mount markers on every weapon (optic, underbarrel, muzzle, magazine, stock,
  cosmetic) with the default attachments as separate parts, and sight references
  (alignment, aiming point, eye relief) for Phase 17;
- muzzle flash by weapon, smoke, ejected casings and shells; a walking bob and
  breathing for the held weapon;
- `weapon_visuals_test.gd` (CI) and `weapon_bench.gd`.

Details: [PHASE_15_WEAPON_GRAPHICS.md](PHASE_15_WEAPON_GRAPHICS.md). **Not done:**
measurements on a real GPU (this environment renders in software).

### Phase 16 — Modular weapon attachment system

Status: **built, awaiting review** (branch `claude/phase-16-weapon-attachments`).
Visual only: no gameplay effects, unlocks or loadout menu yet. Built:
- attachment definitions as resources (`game/resources/attachments/`), a catalogue
  that checks compatibility and cleans configurations, and a manager per soldier
  (equip, unequip, replace, reset, defaults);
- 27 attachments in six categories: the Phase 15 default parts plus 10 new ones
  (Mini Reflex, Vertical Grip, Tactical Light, Compensator, Suppressor, Extended
  and Polymer magazines, Skeleton and Precision stocks, Sling Mount);
- first person (parts on the markers; the sight and muzzle follow the optic and
  muzzle device) and third person (one merged mesh per configuration);
- saved in the profile (optional key, version 3 kept), synced over LAN (validated by
  the host), valid random looks for bots;
- a development-only test panel (F8 on the training ground);
- `attachments_test.gd` and `lan_attachments_test.gd` (CI).

Details: [PHASE_16_WEAPON_ATTACHMENTS.md](PHASE_16_WEAPON_ATTACHMENTS.md).

### Phase 17 — Functional ADS and optical sights

Status: **built, awaiting review** (branch `claude/phase-17-functional-ads`).
Presentation only: the gameplay aim, spread, damage and authority are unchanged.
Built:
- aiming down sights driven by ADS profiles (`game/resources/ads/`), picked from the
  fitted optic: iron sights, red-dot and holographic reticles, a scope (overlay and
  magnification), the launcher's aperture; an unknown optic falls back to iron sights;
- a reusable reticle drawn inside the optic's window; flip-up iron sights for the
  AR-7 and K5 (whose standard optic otherwise covers the rail);
- view states (hip, entering, aiming, exiting, reloading, sprinting, switching), with
  the view reset on weapon switch, death, pause and menus;
- settings: aimed and scope sensitivity, aimed zoom, hold or toggle, reticle
  brightness, a rebindable aim key, and a reset;
- the test panel's ADS section (preview, alignment, transition, brightness);
- `ads_test.gd` (CI); LAN checks for aiming added to `lan_attachments_test.gd`.

Details: [PHASE_17_FUNCTIONAL_ADS.md](PHASE_17_FUNCTIONAL_ADS.md).

### Phase 18 — Expanded weapon arsenal

Status: **built, awaiting review** (branch `claude/phase-18-expanded-arsenal`).
Built:
- 13 new fictional weapons made in code (`arsenal_designs.gd`), for 18 to choose
  from: 4 assault rifles, 3 SMGs, 2 LMGs, 2 marksman rifles, 2 sniper rifles,
  2 shotguns, 3 pistols; the original six unchanged;
- each with statistics, hands, a third-person model, attachment slots and
  compatibility, sights (Phase 17) and a pitched gunshot; a new Combat Scope 3x;
- a weapon selection screen (category filters, 3D preview, statistics, compatible
  attachments) and a chosen sidearm, in matches, LAN (protocol 6) and the training
  ground;
- bots use the whole arsenal (a weapon set per match, fair between teams);
- unlock fields ready for Phase 19 (all new weapons available for now);
- `arsenal_test.gd` (CI); the attachment, ADS and visuals tests cover all 19 weapons.

Details: [PHASE_18_EXPANDED_ARSENAL.md](PHASE_18_EXPANDED_ARSENAL.md).

### Phase 19 — Weapon and attachment unlock progression

Status: **built, awaiting review** (branch `claude/phase-19-unlock-progression`).
Built:
- player XP from real match events (kills, headshots, assists, zone captures,
  completion, the result) over 50 levels; existing profiles converted once, keeping
  their level (profile version 4);
- weapon mastery: 20 levels per weapon, weapon XP only to the weapon an event belongs
  to;
- weapon unlocks by level (a starter in every category at level 1), attachment unlocks
  by mastery and level in each attachment's resource, kept separate from
  compatibility;
- in-match notices, a fuller results screen, mastery and locks in the weapon
  selection screen;
- LAN protocol 7: the host checks what players bring against their stated progression
  and sends each player's counts; awards once per match;
- development tools on isolated test profiles; `progression_test.gd` (CI);
- the unused server reads a frozen copy of the old rules.

Details: [PHASE_19_UNLOCK_PROGRESSION.md](PHASE_19_UNLOCK_PROGRESSION.md).

### Phase 20 — Loadouts and weapon customization

Status: **done** (merged).
Built:
- six starter classes and up to 10 custom loadouts (create, edit, duplicate, rename,
  delete, set active, reset), in the profile (version 5, migrated from version 4);
- a Loadouts page and a customization screen: an interactive 3D preview in its own
  world, slots with equipped, locked and unfitting states, statistics with weapon
  comparison, mastery and unlocks;
- cosmetic weapon finishes as shared materials, unlocked by mastery or level;
- the active loadout used in single player, on the training ground and in LAN; a
  lobby loadout selector checked by the host (protocol 8);
- `loadout_test.gd` (CI); LAN checks for lobby changes and finishes.

Details: [PHASE_20_LOADOUT_CUSTOMIZATION.md](PHASE_20_LOADOUT_CUSTOMIZATION.md).

### Phase 21 — Weapon mastery challenges and achievements

Status: **done** (merged).
Built:
- a data-driven challenge manager: 483 challenges (four lines in five tiers for each of
  18 weapons, the tiers themselves, 33 combat, match and general challenges) and 12
  achievements;
- rewards given once: XP, weapon XP, 20 titles, medals, and five mastery finishes per
  weapon (Bronze to Master);
- streaks and multi-eliminations counted by the authority; challenge notices during
  matches; a challenges section on the results screen; the Challenges page with
  filters; titles on the player card;
- profile version 6 (migrated from version 5, past progress completed without XP); LAN
  protocol 9 (stated tiers checked by the host);
- `challenge_test.gd` (CI); LAN checks for challenges from the host's counts.

Details: [PHASE_21_MASTERY_CHALLENGES.md](PHASE_21_MASTERY_CHALLENGES.md).

## Reference: current game systems

These describe the game as built at `420ecfe` and stay valid until the phases above
change them.

### Bot difficulty

Bots differ only in skill (`game/scripts/bot_skill.gd`), never in health or damage.

| Setting | Easy | Normal | Hard | Nightmare |
|---|---|---|---|---|
| Reaction time | 0.8 s | 0.5 s | 0.3 s | 0.18 s |
| Aim error when it first sees you | 10° | 7° | 5.5° | 3.5° |
| ...after tracking you a while | 4.5° | 2.6° | 2° | 0.9° |
| Aim turn speed | 140°/s | 220°/s | 320°/s | 450°/s |
| Sight range / field of view | 35 m / 100° | 55 m / 120° | 80 m / 130° | 90 m / 140° |
| Hearing gunfire | 25 m | 40 m | 55 m | 70 m |
| Aims for the head | never | 10% | 20% | 35% |
| Tactics | stands and shoots | strafes, crouches at range, takes cover when hurt | also flanks when it loses you, and calls out your position to teammates | same as Hard |

Measured with `game/tools/bot_aim_bench.gd` (one bot against a player standing still in
the open, the worst case; 30 s each). A rifle hit does 28 damage; 100 health.

| Hits per second | Easy | Normal | Hard | Nightmare |
|---|---|---|---|---|
| at 10 m | 0.5 | 1.1 | 2.8 | 3.1 |
| at 25 m | 0.2 | 0.3 | 0.9 | 2.3 |

Hard and Nightmare bots also throw grenades: when they lose sight of you, at 8 to 28 m,
they lob one at your last known position, picking an arc that clears walls (one per
life, at most one every 15 s). Short-range guns close in first: shotgun bots to about
12 m, SMG bots to about 20 m.

Still to come: pre-aiming corners.

### Matches

| Setting | Choices |
|---|---|
| Map | Compound (60 x 60 m), Industrial District, Woodland Outpost (80 x 80 m) |
| Mode | Team deathmatch (Iron vs Red Cell), Domination (zones A, B, C), free-for-all |
| Teams (TDM) | 2v2, 3v3, 4v4, 5v5; you plus allied bots |
| Opponents (FFA) | 3, 5 or 7 bots |
| Score limit | TDM 20, 30 or 50 kills; Domination 100, 150 or 200 points; FFA 10, 15 or 25 |
| Time limit | 5, 10 or 15 minutes; the leader wins, a tie is a draw |

- A 5 s "get ready" countdown starts each match; nobody can shoot until it ends.
- No friendly fire. Allies have green nameplates, visible through walls.
- In TDM each team respawns on its own side; in FFA anywhere. Both pick the spawn
  point out of enemies' sight and furthest from them.
- In CI, a bots-only 4v4 at Hard plays to the end. To 15 kills it takes about a
  minute of game time, and every bot gets around the arena.

### How the bots work

- **Navigation:** the arena bakes a navigation mesh from its collision when it loads;
  bots follow paths on it.
- **Sight:** a bot sees you if you're within its range and field of view (or within
  3 m), and a ray from its eyes reaches your head or chest past the walls.
- **Hearing:** gunfire within its hearing range draws it towards a rough guess of
  where the shot came from.
- **States:** patrol, investigate, engage, seek cover, in cover, chase
  (`game/scripts/bot_brain.gd`).
- **Aim:** after its reaction time, it aims at your chest (sometimes your head) plus an
  error spread over a disc. The error shrinks the longer it keeps you in sight, and
  grows while it moves. It fires in bursts, and only when its gun is roughly on you.
- **Cover:** cover spots are found around obstacles when the arena loads. A hurt bot
  runs to the nearest one you can't see, crouches, then peeks out.
- **Respawns:** at its team's spawn point that is out of enemies' sight and furthest
  from them.

### Known limits of the current build

- Bots don't use the raised platforms on purpose yet, don't jump, and don't pick up
  the launcher.
- Mouse look in a real browser still needs a check by hand (automated browsers can't
  simulate a locked mouse).
- Gunshots are still synthesised: no CC0 gun recordings were reachable. They are
  built by `tools/audio/build_audio.py`; replacing them with recordings is a change
  there only.
- The launcher, the range targets and some cover are still simple shapes.
- The bots are toon soldiers with big helmeted heads; their hitboxes match that shape.
- The Windows build doesn't yet stamp its version into `IronLine.exe`.
- No multiplayer yet: LAN play is Phases 3 to 8.
- When signed in, progression comes from the server (`account.gd`); Phase 1 removes
  that.

### Phase 22 — Soldier customization

Status: **skipped** (the owner's decision); the soldiers are unchanged.

### Phase 23 — Map and environment overhaul

Status: **built, awaiting review** (branch `claude/phase-23-environment-overhaul`).
Built:
- Forward+ on Windows (OpenGL fallback; the browser stays on Compatibility), with
  ambient occlusion, reflections, volumetric fog and glow per quality;
- weather as a match setting (six kinds; fog capped for fair play; LAN protocol 10);
- blended ground for Woodland and Industrial, branch-card pines, forest floor, street
  furniture, the town's facades, guard towers; about 128 MB of CC0 Poly Haven assets;
- an interactive environment (windows, lamps, crates, doors) decided by the authority
  and synchronised over LAN;
- blast walls at the spawns: no spawn-to-spawn sightlines on any map;
- `world_test.gd` (CI) and LAN checks.

Details: [PHASE_23_ENVIRONMENT_OVERHAUL.md](PHASE_23_ENVIRONMENT_OVERHAUL.md).

### Phase 24 — Advanced bot AI

Status: **built, awaiting review** (branch `claude/phase-24-advanced-bot-ai`).
Built:
- a bot brain with 14 states, calm states chosen by a small utility decision at the
  difficulty's pace, with minimum dwell times (no flip-flopping);
- noticing that takes time (only what is in view; never through walls), memory of
  sightings, reactions to unseen hits, cover before retreat, repositioning, friendly-fire
  avoidance and making way for human teammates;
- six personalities over one brain; squads with leaders, area goals and shared
  sightings (only what a member saw, with a delay);
- five difficulties (Recruit to Elite; the old four mapped; Veteran new, XP ×1.75);
- bot options in single player and the LAN lobby (protocol 11); adaptive difficulty
  (single player only, between matches, off by default);
- a development-only AI overlay (F10), `ai_test.gd` (CI) and `ai_bench.gd`.

Details: [PHASE_24_ADVANCED_BOT_AI.md](PHASE_24_ADVANCED_BOT_AI.md).
