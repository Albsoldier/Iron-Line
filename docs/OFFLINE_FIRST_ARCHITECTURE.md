# Iron Line: offline-first architecture (Phase 0 audit)

Audit of `main` at commit `420ecfe` ("Merge pull request #5", 2026-12-18), made before
any offline-first or LAN change.

**Update (Phase 1):** the online account flow described in §2.7–§2.8 has been removed
from the game, and the local profile design in §5 is implemented in
`scripts/profile_store.gd` and `scripts/safe_file.gd`. Sections 2–4 still describe the
code as it was at `420ecfe`. `server/` is unchanged and unused.

How to read this document:

- **Verified**: read in the code, or seen in a command's output, during this audit.
  File and function names are exact; line numbers are those at `420ecfe`.
- **Recommendation**: what the audit proposes. Nothing here is implemented yet.
- **Assumption**: believed true but not checked here. Each one says how to check it.

---

## 1. Summary

**Verified**

- Single-player already runs offline in the default build. The repository's
  `game/project.godot` has `iron_line/api_base_url=""`. With an empty address,
  `api.gd` `call_api()` returns `{"error": "offline"}` without opening a connection,
  and `account.gd` keeps progress in `user://profile.json`.
- Online play is still built in and switches on at build time. CI writes the
  repository variable `IRON_LINE_API_URL` into `api_base_url`
  (`.github/workflows/ci.yml`, step "Point the game at the API Worker"). The
  environment variable `IRON_LINE_API_URL` also overrides it at run time
  (`api.gd` `_ready()`).
- When signed in, **the server owns the progression**. `account.gd`
  `_use_server_profile()` replaces the local totals with the server's after
  `/api/me`, `/api/login`, `/api/register` and every `/api/matches` call. This
  contradicts architecture decision 6 ("each computer stores its own local player
  profile").
- **There is no multiplayer or networking code** in the game. No
  `MultiplayerPeer`, `ENetMultiplayerPeer`, `@rpc`, `MultiplayerSpawner`,
  `MultiplayerSynchronizer`, `PacketPeerUDP` or `UDPServer` appears under
  `game/scripts` or `game/tools`.
- Gameplay assumes **one local human**. For example: `skirmish.gd` has `player`,
  `player_kills` and `player_respawn_left`; `weapon.gd` traces from `player.camera`;
  `player.gd` and `weapon.gd` read `Input` directly.
- Local saves have **no version field, no atomic write, no backup and no corruption
  recovery** (`profile.gd` `save()` and `load_profile()`; `settings.gd`
  `save_settings()`).

**Unknown (couldn't be verified from here)**

- Whether the Worker was deployed. `server/wrangler.toml` on `main` still has the
  placeholder `database_id = "00000000-0000-0000-0000-000000000000"`, but a deploy can
  run from an edited local copy.
- Whether the repository variable `IRON_LINE_API_URL` is set. GitHub refused this
  session's request to list Actions variables.

**Check:** the Cloudflare dashboard (Workers and D1), and GitHub → Settings → Secrets
and variables → Actions → Variables.

---

## 2. Current architecture (verified)

### 2.1 Project and start-up

| Item | Value |
|---|---|
| Engine | Godot 4.4.1, renderer `gl_compatibility` (`game/project.godot`) |
| Main scene | `res://scenes/main.tscn`: one `Node3D` named `Main` with `scripts/main.gd` |
| Autoloads | **None**: `project.godot` has no `[autoload]` section |
| Physics | 60 ticks/s; layers 1 `world`, 2 `soldiers`, 3 `hitboxes` (bit value 4) |
| User folder | `config/use_custom_user_dir=true`, `custom_user_dir_name="IronLine"`: `%APPDATA%\IronLine` on Windows |
| Online setting | `[iron_line] api_base_url=""` |
| Version | `config/version="0.0.1"` |

Instead of autoloads, the game uses **static script state** loaded with `preload()`:

- `settings.gd`: settings as `static var`s, the input map
  (`ensure_input_map()`), and loading and saving.
- `progression.gd`: rules from `data/progression.json`, cached in `static var _rules`.
- Static caches in `effects.gd` (`_holes`, materials), `sfx.gd` (`_cache`),
  `bot_model.gd` (`_mats`), `weapon_models.gd` (`_fixed`, `_materials`),
  `level_kit.gd` (`_mats`, `_grid`).

Start-up, in `main.gd` `_ready()` (line 39):

1. `Settings.load_settings()`, then `Settings.ensure_input_map()`.
2. `MatchSettings.sanitize(Settings.match_settings)`.
3. `_build_environment()` (sky, sun, fog).
4. `account = Account.new()`, added as child `Account`. This loads `profile.json` and
   `account.cfg`; if signed in and a server is configured, it calls `refresh()`.
5. `hud = Hud.new()`, added as child `Hud`.
6. `load_mode("range")`, then `_set_state("start")`, which shows the main menu with
   the tree paused.

`load_mode(new_mode, new_difficulty)` (line 61) frees and rebuilds the level, the
player and, in the arena, the `Skirmish`. Everything is built in code: there are no
`.tscn` files for the player, bots, weapons or levels.

States, managed by `main.gd` `_set_state()` (line 189): `start` (main menu),
`playing`, `paused`, `ended`. `get_tree().paused` is true except in `playing`.
`main` and `hud` use `PROCESS_MODE_ALWAYS`; the level, player and skirmish use
`PROCESS_MODE_PAUSABLE`.

### 2.2 Player (`scripts/player.gd`, `extends CharacterBody3D`)

- Builds its collider, `Head`, `Camera` and weapon (`WeaponScript`, `weapon.gd`) in
  `_ready()` (line 79).
- Hitboxes are `Area3D` children on layer 4 with meta `zone` (`body`, `head`):
  `_hitbox()` (line 120), `_place_hitboxes()` (line 136).
- Movement is in `_physics_process()` (line 233): walk, sprint, crouch (with a headroom
  check, `_has_headroom()`), jump, `Stairs.step_up()`, then `move_and_slide()`.
- **Input:** `_read_input()` (line 285) reads `Input` directly, unless `scripted` is
  true. Then tests set `move_input`, `jump_pressed`, `crouch_held` and `sprint_held`
  instead. `_unhandled_input()` (line 169) turns mouse motion into `look()`.
- **Health:** `take_damage(amount, zone, from, attacker) -> bool` (line 346) emits
  `damaged`, and on death calls `_die()`, which emits
  `died(victim, killer, headshot)`. Regeneration: `_regen()` (line 369), after 5 s at
  15 HP/s. `respawn_at(xform)` (line 384) calls `weapon.refill()`.
- The soldier interface, shared with bots: `display_name()`, `is_alive()`,
  `eye_position()`, `chest_position()`, `head_position()`, `hitbox_rids()`,
  `take_damage()`, `team`.

### 2.3 Weapons (`scripts/weapon.gd`, `weapon_data.gd`, `explosives.gd`, `grenade.gd`, `rocket.gd`)

- Stats live in `weapon_data.gd` `WEAPONS` (rifle, pistol, smg, shotgun, sniper,
  launcher) and `GRENADE`. Damage helpers: `damage_at(stats, distance)` and
  `zone_mult(stats, zone)`.
- `weapon.gd` holds `slots` with ammo (`{id, stats, mag, reserve}`) and the
  first-person models; `set_loadout()` is at line 86.
- **Input:** `_physics_process()` (line 318) reads the `fire`, `aim`, `reload` and
  `grenade` actions from `Input` unless `scripted` is true.
- **Hitscan:** `_fire()` (line 370) works out one aim direction, then for each pellet
  calls `_trace()` (line 424). That raycasts from **`player.camera`** with mask
  `1 | 4`, finds the receiver with `_find_receiver()`, skips damage for the same
  `team` (no friendly fire), and calls `receiver.take_damage(...)` **directly, on
  this machine**.
- **Rockets:** `_fire_rocket()` (line 412) calls `Explosives.fire_rocket()`. The
  `rocket.gd` node raycasts each physics step and explodes on contact.
- **Grenades:** `throw_grenade()` (line 264) calls `Explosives.throw_grenade()`.
  `grenade.gd` (`RigidBody3D`) explodes when its fuse runs out.
- **Blasts:** `Explosives.explode()` (static, line 18) does a sphere query on
  hitboxes, a line-of-sight ray (mask 1) and linear falloff. It skips teammates,
  scales self-damage by `self_mult`, calls `add_shake()` on nodes in the `player`
  group, and calls `noise()` on the node in the `skirmish` group.
- **Pickups:** `pickup.gd` (`Area3D`) calls `weapon.give(id)` only for nodes in the
  `player` group.

### 2.4 Bots (`scripts/bot.gd`, `bot_brain.gd`, `bot_model.gd`, `bot_skill.gd`)

- `bot.gd` (`CharacterBody3D`) has the same soldier interface. It owns a
  `NavigationAgent3D`, a `BotModel` (the animated toon soldier) and a `BotBrain`.
- `bot_brain.gd` (`RefCounted`) is the state machine: `PATROL`, `INVESTIGATE`,
  `ENGAGE`, `SEEK_COVER`, `IN_COVER`, `CHASE`. Perception runs in `_perceive()` every
  0.12 s, through `bot.can_see()` and `skirmish.enemies_of()`.
- `bot.gd` `_fire()` (line 376) duplicates the player's ray logic (pellets, friendly
  fire skip, `take_damage()` call). Bot randomness uses `bot.rng`, seeded by
  `skirmish.gd`.
- Difficulty is in `bot_skill.gd` `SKILLS` (Easy to Nightmare).

### 2.5 Matches (`scripts/skirmish.gd`, `match_settings.gd`, `arena_level.gd`, `range_level.gd`)

- `match_settings.gd`: `defaults()`, `sanitize()`. Fields: `mode` (`tdm`/`ffa`),
  `difficulty`, `allies`, `enemies`, `ffa_bots`, `score_limit`, `time_limit`,
  `primary`, `player_plays`.
- `skirmish.gd` (`Node`, in group `skirmish`) builds the bots in `_ready()` (line 60)
  and keeps `soldiers`, `stats` (per soldier), `team_kills`, `time_left`, `over` and
  `result`. Other functions: `pick_spawn()` (line 185), `_on_died()` (line 218),
  `_physics_process()` (line 240: timer and respawns), `_end()` (line 289), which
  emits `match_over`.
- **Single-human assumption:** `player`, `player_kills`, `player_deaths`,
  `player_headshots`, `player_respawn_left` and `last_killer_name`.
  `player_match_report()` (line 316) builds
  `{mode, difficulty, result, kills, deaths, headshots}` for that one player.
- `main.gd` `_on_match_over()` (line 119) passes that report to
  `account.report_match()` and shows the result with `hud.show_progress()`.
- `arena_level.gd` bakes a `NavigationRegion3D` at load, finds cover points and places
  the launcher `Pickup`. `range_level.gd` is the training ground with `target.gd`
  targets.

### 2.6 Progression (verified, shared rules)

`game/data/progression.json` is read by both `progression.gd` (game) and
`server/src/progression.js` (Worker):

- XP per match = (kills × 10 + headshot kills × 5 + result: win 60 / draw 25 /
  loss 10) × difficulty multiplier: easy 0.5, normal 1.0, hard 1.5, nightmare 2.0.
  This is `progression.gd` `xp_for_match()` (line 45) and `progression.js`
  `xpForMatch()`.
- 20 levels: `levels` array, cumulative XP from 0 up to 22,000. XP is capped at
  `max_xp()` = 44,000.
- Unlocks are derived from the level, never stored: `weapon_smg` 2,
  `weapon_shotgun` 3, `camo_desert` 4, `weapon_sniper` 5, `camo_urban` 7,
  `camo_night` 10 (rifle and woodland at 1).
- `limits` (`max_kills`, `max_deaths`, `max_headshots`, `max_matches_per_hour`) are
  only read by the server.

Where unlocks are enforced: `main.gd` `play_match()` (line 107) swaps a locked
primary for the rifle; `load_mode()` swaps a locked camo for woodland; the menu
(`hud.gd` `_refresh_menu()`) and the profile screen (`hud.gd` `_refresh_profile()`)
disable locked choices.

### 2.7 Local saves (verified)

| File | Written by | Format | Contents |
|---|---|---|---|
| `user://settings.cfg` | `settings.gd` `save_settings()` (line 60) | `ConfigFile` | `[input]` mouse and gamepad sensitivity, `invert_y`; `[video]` `fov`; `[audio]` `volume`; `[game]` `difficulty`, `match` (dict), `camo`, `saved_at` |
| `user://profile.json` | `profile.gd` `save()` (line 79) | JSON | `xp`, `matches`, `wins`, `draws`, `losses`, `kills`, `deaths`, `headshots`, `pending` (array of match reports) |
| `user://account.cfg` | `account.gd` `_enter()` and `_forget_session()` | `ConfigFile` | `[account]` `token` (session bearer token), `username` |

Weaknesses (verified):

1. **No `version` field** in any of the three files.
2. **Non-atomic writes.** `profile.gd` `save()` opens the file with
   `FileAccess.WRITE` and writes it in place; `ConfigFile.save()` is the same. A crash
   or power loss during a write can leave a truncated file.
3. **Silent reset on corruption.** If `profile.json` doesn't parse to a
   `Dictionary`, `load_profile()` returns a fresh profile. The next `save()` then
   overwrites the damaged file, losing the progress.
4. **No backup.** Nothing keeps a previous copy.
5. **Validation is per field only.** `set_from()` clamps negatives and caps XP, but
   doesn't check consistency (for example wins + draws + losses ≤ matches).
6. Tests redirect saves with the static `file` variables (`Settings.file`,
   `Profile.file`, `Account.file`).

### 2.8 Online account flow (verified)

`account.gd` (`Node`, `PROCESS_MODE_ALWAYS`) uses `api.gd` (`Node`) for HTTP through
`HTTPRequest`:

- `_ready()` (line 31) loads the profile; if `account.cfg` holds a token, sets
  `signed_in` and calls `refresh()` (`GET /api/me`).
- `create_account()` and `sign_in()` call `_enter()` (line 74): `POST /api/register`
  or `/api/login`, store the token in `account.cfg`, then
  `POST /api/profile/import` (once, only into an empty account), then
  `_use_server_profile()`, `send_pending()` and `_sync_settings()`.
- `report_match()` (line 140): `POST /api/matches`. On success the server's profile
  replaces the local one. If the server is unreachable (status 0 or 5xx), the match
  is applied locally and appended to `profile.pending`. On 401 the session is dropped
  and the match applied locally; on other errors the match isn't counted at all.
- `send_pending()` (line 125) re-sends `pending` in order.
- `push_settings()` (line 175) sends `PUT /api/save` with `Settings.to_dict()` when
  `Settings.saved_at` changed. `_sync_settings()` (line 183) applies a newer cloud
  copy through `Settings.from_dict()`.
- UI: the profile screen in `hud.gd` (`open_profile()`, `_refresh_profile()`,
  `_account_action()`, `friendly_error()`) has the sign-in and create-account fields
  and a "not available in this build" note. `main.gd` `start_playing()` (line 166)
  calls `account.push_settings()`.

### 2.9 Server (`server/`, verified; deployment status unknown)

- Cloudflare Worker `iron-line-api`: `src/index.js`, which calls `handle()` in
  `src/app.js` with `env.DB` (D1).
- Endpoints: `/api/health`, `/api/register`, `/api/login`, `/api/logout`, `/api/me`,
  `/api/save` (GET, PUT), `/api/matches`, `/api/profile/import`.
- Tables: `migrations/0001_init.sql`, mirrored in `src/schema.js` `SCHEMA_SQL`.
- Dependencies: `wrangler` (devDependency in `server/package.json`) and Node's built-in
  `node:sqlite` for tests (`test/d1_sqlite.js`).
- CI (`.github/workflows/ci.yml`): job `server` (`npm ci`, `npm test`,
  `wrangler deploy --dry-run`) and job `online`, which runs `wrangler dev --local`
  with a local D1 and then `game/tools/online_test.gd`. **CI doesn't deploy
  anything.**

### 2.10 Browser build (verified)

- `export_presets.cfg` preset "Web": `variant/thread_support=false`;
  `html/head_include` loads `wasm-gz.js` (from `web/wasm-gz.js`, which unpacks the
  gzipped engine because of Cloudflare Pages' 25 MiB file limit).
- `main.gd` `_process()` (line 215) handles the browser's pointer lock.
  `player.ignore_mouse_until` (set in `start_playing()`) works around the first-frame
  mouse jump.
- `hud.gd` hides "Quit" in the pause menu on the web (`OS.has_feature("web")`, line
  417).
- In a browser, `user://` is IndexedDB.
- CI exports the web build as an artifact, `iron-line-web`. **Nothing deploys it**
  (this repository has no Pages job).

### 2.11 Tests (verified; baseline run during this audit)

| Test | Checks | Result at `420ecfe` |
|---|---|---|
| `game/tools/smoke_test.gd` | 83 | passed |
| `game/tools/bot_test.gd` | 39 | passed |
| `game/tools/match_test.gd` | 44 (includes a full bot-only 4v4) | passed |
| `game/tools/weapons_test.gd` | 41 | passed |
| `game/tools/progress_test.gd` | 32 | passed |
| `server` `npm test` | 12 | passed |
| `game/tools/online_test.gd` | 21 | **not run in this audit** (needs a running Worker; CI runs it) |

The game tests were run with `godot --headless --path game --fixed-fps 60 --script res://tools/<test>.gd`.

---

## 3. Gap analysis

### 3.1 What prevents fully offline single-player

**Verified:** nothing blocks it in a build with an empty `api_base_url`. Single-player
works with no connection today. These are the remaining online paths:

| # | Dependency | Where | Effect if online is configured |
|---|---|---|---|
| O1 | `api_base_url` / `IRON_LINE_API_URL` | `project.godot`, `api.gd` `_ready()`, `ci.yml` | turns every path below on |
| O2 | `refresh()` at start-up | `account.gd` `_ready()` | a network request whenever a token is stored |
| O3 | `report_match()` → `/api/matches` | `account.gd`, called by `main.gd` `_on_match_over()` | the server's XP and totals replace the local ones |
| O4 | `send_pending()` and `profile.pending` | `account.gd`, `profile.gd` | a queue of uploads stored in the local save |
| O5 | `push_settings()` and `_sync_settings()` | `account.gd`; `main.gd` `start_playing()` | settings uploaded and overwritten from the cloud |
| O6 | profile import on first sign-in | `account.gd` `_enter()` | local progress copied to the server |
| O7 | sign-in UI | `hud.gd` `_refresh_profile()`, `_account_action()`, `friendly_error()` | asks for an online account |
| O8 | the token in `account.cfg` | `account.gd` | a stored credential |
| O9 | `Settings.saved_at` and `_last_written` | `settings.gd` | exist only for cloud "newest wins" |
| O10 | the Worker and D1 | `server/` | a server to run and pay for |
| O11 | CI jobs `server` and `online`, and the API-address step | `ci.yml` | Cloudflare tooling in CI |
| O12 | docs describing accounts | `README.md`, `CLAUDE.md`, `docs/ROADMAP.md`, `server/README.md` | describe online accounts as the target |

### 3.2 What prevents independent local progression

**Verified:**

- O3 and `_use_server_profile()` make the server the owner of XP and totals whenever
  signed in.
- `_enter()` imports local progress into an account. Signing in on a second computer
  then overwrites that computer's local totals with the account's.

**Recommendation:** remove O2–O9 from the game. Progression always comes from
`profile.gd` `apply_match()` with the local `Progression` rules.

### 3.3 Remove, replace or isolate (recommendation)

| Item | Action |
|---|---|
| `account.gd`, `api.gd` | Remove from the game, or quarantine first (see the migration risks in 3.5) |
| Profile-screen account section (`hud.gd`) | Remove; keep level, stats, unlocks and sleeves |
| `main.gd` calls to `account` | Replace with a local `ProfileStore` (Phase 1) |
| `profile.pending` | Migrate: already counted locally, so drop it (see 3.5) |
| `settings.gd` `saved_at`, `_last_written`, `to_dict()`, `from_dict()` | Drop `saved_at`; keep `to_dict()` and `from_dict()` for validation and backup |
| `iron_line/api_base_url` in `project.godot` | Remove (needs approval: it's a project setting) |
| `ci.yml` jobs `server`, `online`, and the API-address step | Remove once `server/` is retired |
| `server/` | **Keep untouched for now** (safety rule). Decide later whether to archive it in a branch or delete it, after checking whether it was deployed and holds any real accounts |
| `game/tools/online_test.gd` | Retire together with `account.gd` |
| `progression.json` `limits` | Server-only; harmless, can stay or move to the archive |

### 3.4 What can be reused (verified)

- `progression.gd` and `progression.json`: the XP, level and unlock rules, unchanged.
- `profile.gd`: the fields, `apply_match()`, `has_unlock()` and `unlocks()`; extend it
  with versioning and safe saving.
- `settings.gd`: settings and the input map.
- The soldier interface shared by `player.gd` and `bot.gd`. It's what makes
  host-run combat practical.
- The `scripted` flags and input fields (`player.move_input`, `crouch_held`,
  `sprint_held`, `jump_pressed`; `weapon.trigger_held`, `aim_held`). They are already
  a seam for driving a soldier from something other than the keyboard: a network
  input, or a test.
- `skirmish.gd`'s rules (scores, timer, spawns, result) and bots, `explosives.gd`,
  `weapon_data.gd`.
- The test harness: `--fixed-fps 60`, and the per-test `file` redirection.

### 3.5 Save migration problems (verified facts, recommended handling)

1. **`profile.pending`:** matches in it were already counted locally (`report_match()`
   calls `_apply_locally()` before appending). Dropping `pending` loses nothing
   locally. Re-applying it would double-count.
2. **A profile that came from the server:** on a computer that signed in, the local
   totals are the account's totals, which can include matches played on another
   computer. Under offline-first, that computer keeps those totals as its own local
   profile. No progress is lost; totals can't be split back per computer.
3. **`account.cfg` holds a live session token** (valid for 90 days if the Worker is
   deployed). Recommendation: stop reading it, and keep the file untouched or rename it
   to `account.cfg.legacy` after a backup. Deleting user files needs approval (safety
   rule).
4. **No version field:** a file without `version` is treated as version 1 (the current
   format).
5. **`settings.cfg` `saved_at`:** unused after the change; harmless to leave.
6. **Browser saves:** the same files in IndexedDB; the same migration applies.
   *Assumption:* Godot's web `user://` is persisted after files are written and
   closed. Check it: write, reload the page, read back (Phase 1 test).

### 3.6 Risks to gameplay and the browser build

- **Single-human assumptions** spread through `skirmish.gd`, `hud.gd`
  (`bind(player, skirmish)`), `explosives.gd` (`player` group for shake, the pickup's
  `is_in_group("player")`), and `weapon.gd` `_trace()` from the local camera. Removing
  them touches combat code that the tests cover. Keep tests green after each step.
- **Direct `Input` reads** in `player.gd` `_read_input()` and `weapon.gd`
  `_physics_process()`. Network control needs these behind an input source.
- **Duplicated hit logic** in `weapon.gd` `_trace()` and `bot.gd` `_fire()`: two
  places to make authoritative.
- **Browser:** ENet uses UDP sockets, which browsers don't provide. *Assumption,
  based on Godot's documentation:* `ENetMultiplayerPeer` doesn't work in web exports,
  and `PacketPeerUDP` broadcast discovery is impossible there. Check with a spike: the
  LAN menu must be hidden or disabled when `OS.has_feature("web")`.
- **Static caches** (`effects.gd` `_holes`, materials): per process; fine for LAN,
  where each computer is a separate process.
- **Tests that check the account UI** (`progress_test.gd` "Online accounts aren't
  available...") must change when the account section is removed. That is a Phase 1
  test change, deliberately.

---

## 4. Proposed offline-first architecture (recommendation)

### 4.1 Principles

1. The game never needs a network to start, play, progress or save.
2. One computer = one local profile (`profile.json`) and one settings file.
3. Gameplay rules run in one place, the **authority**. In single-player, the local
   game is the authority. In LAN play, the host is. Clients send intentions and show
   what the authority decides.
4. Rules come from data (`progression.json`, `weapon_data.gd`, `bot_skill.gd`)
   shared by every mode.
5. The browser build is single-player only; LAN code is present but never started
   there.

### 4.2 Layers

```text
Presentation   hud.gd, viewmodel, effects, sfx                (every machine)
Control        input source: keyboard/gamepad | network | bot brain | test
Simulation     soldiers, weapons, projectiles, damage, match   (authority only)
Replication    spawn + state sync + events                     (LAN only)
Persistence    ProfileStore (profile.json), Settings            (every machine, local)
```

### 4.3 New and changed pieces

| Piece | Kind | Purpose |
|---|---|---|
| `profile_store.gd` | new, Phase 1 | versioned, validated, atomic, backed-up `profile.json`; migration from v1 |
| `profile.gd` | changed | no `pending`; adds a `version`, a stable random `profile_id`, cosmetics |
| `account.gd`, `api.gd` | removed from the game | online accounts gone (the server folder is kept until decided) |
| `match_authority.gd` (or a refactored `skirmish.gd`) | Phase 2 | the only code that changes health, ammo, scores; called directly in single-player, through RPC on a LAN host |
| `soldier_input.gd` | Phase 2 | an input source per soldier: local, network, bot, test |
| `net_session.gd` | Phase 3 | ENet host/join, lobby, version check, disconnects |
| `lan_discovery.gd` | Phase 3 | UDP broadcast beacon and listener |

### 4.4 Single-player uses the host's path

**Recommendation:** every gameplay change goes through the authority API, for example
`request_fire(soldier, aim_origin, aim_dir, shot_id)`.

- In single-player there is no network peer. Godot's default `OfflineMultiplayerPeer`
  makes `multiplayer.is_server()` true with unique id 1, so the same code runs as "the
  host".
- *Assumption, from Godot's documentation:* that default behaviour of
  `OfflineMultiplayerPeer`, `is_server()` and `get_unique_id()`. Check it with a
  Phase 2 spike test.
- A LAN client calls the same functions on the host through `rpc_id(1, ...)`.

---

## 5. Local progression design (recommendation, Phase 1)

### 5.1 What a profile holds

The current rules are kept exactly: XP formula, level table, unlock levels, XP cap
(`progression.json`, `progression.gd`). Unlocks stay derived from the level, never
stored, so a save can't hold an unlock it hasn't earned.

`profile.json`, version 2. The `//` comments here are explanations only: the real
file is plain JSON.

```jsonc
{
  "version": 2,
  "profile_id": "7f3c…",            // random, created once; identifies this computer's profile
  "created_at": 1797580000,          // Unix seconds
  "updated_at": 1797590000,
  "name": "Player",                  // shown in LAN lobbies
  "xp": 1240,
  "stats": {
    "matches": 18, "wins": 10, "draws": 2, "losses": 6,
    "kills": 160, "deaths": 90, "headshots": 31,
    "lan_matches": 0,                 // new: counted separately, same XP rules
    "abandoned": 0                    // new: matches ended by the host leaving
  },
  "cosmetics": { "camo": "woodland" },
  "recent": [ { "at": 1797590000, "mode": "tdm", "difficulty": "hard", "result": "win",
               "kills": 9, "deaths": 3, "headshots": 2, "xp": 180, "lan": false } ]
}
```

- `recent` keeps the last 20 matches, for the profile screen and for checking
  consistency. Nothing is uploaded.
- `camo` moves from `settings.cfg` into the profile (it's a cosmetic that belongs to
  progression). The `settings.cfg` value stays readable for migration.

### 5.2 Validation (on load and before every save)

- Types: integers for counts and XP, strings for ids. Anything else counts as invalid.
- Ranges: 0 ≤ `xp` ≤ `Progression.max_xp()`; counts ≥ 0;
  `wins + draws + losses ≤ matches`; `headshots ≤ kills`.
- `camo` must exist in `viewmodel_arms.gd` `CAMOS` and be unlocked at the profile's
  level; otherwise it falls back to `woodland`. The other fields keep their values.
- Unknown keys are kept, so a newer game's file survives being opened by an older one.
  A higher `version` than the game knows: read the known fields and never write the
  file back. Warn instead.

### 5.3 Safe writing

`ProfileStore.save()`:

1. Validate.
2. Write `profile.json.tmp`, then close it.
3. Read it back and parse it. Stop if it doesn't parse.
4. Copy the current `profile.json` to `profile.json.bak`. This is the last good copy.
5. Rename `profile.json.tmp` to `profile.json` (`DirAccess.rename_absolute()`).

On Windows, renaming over an existing file can fail. In that case, remove the target
first, after step 4 made the `.bak`. *Assumption:* Godot's rename replaces existing
files on Windows; check it on Windows in Phase 1.

### 5.4 Recovery on load

1. Read `profile.json`. If it parses and validates, use it.
2. Otherwise read `profile.json.bak`. If it's good, use it, and keep the bad file as
   `profile.corrupt-<unix time>.json`. Never overwrite it.
3. Otherwise start a new profile, keep the bad files, and show a one-line notice on
   the profile screen ("Your profile couldn't be read; a copy was kept as ...").
4. Daily snapshot: on the first save of a day, also copy to
   `backups/profile-<yyyy-mm-dd>.json`, keeping the last 7.

### 5.5 Migrations

`ProfileStore.migrate(data) -> data`, step by step from the file's version:

- **v1 → v2** (v1 = today's file, no `version` field):
  - copy `xp`, `matches`, `wins`, `draws`, `losses`, `kills`, `deaths`, `headshots`;
  - drop `pending` (already counted locally, section 3.5);
  - create `profile_id` and `created_at`;
  - take `camo` from `settings.cfg` if present.

  Before the first v2 write, copy the original to `profile.v1.json`. That's
  permanent, never overwritten.
- `settings.cfg` gets a `[meta] version=2`. The v1 → v2 step ignores `saved_at`.
- `account.cfg` is no longer read (decision 2 in section 6).

### 5.6 LAN matches and the local profile

The host sends each client its own final line:
`{result, kills, deaths, headshots, mode, difficulty, lan: true}`.

- Each computer applies it to **its own** `profile.json` through the same
  `apply_match()`. No profile data travels except a display name.
- Cheating on your own computer only affects yourself; there is nothing to protect.

### 5.7 Settings

`settings.cfg` stays a `ConfigFile`, with the same keys plus `[meta] version`. It's
written with the same tmp → `.bak` → rename routine, validated and clamped on load
(the clamping already exists in `load_settings()`).

### 5.8 Tests (Phase 1)

- Loading v1 fixtures, with and without `pending`.
- A truncated `profile.json` recovers from `.bak`.
- A garbage `profile.json` with no `.bak` gives a new profile, and the corrupt file is
  kept.
- A newer-version file is read but not overwritten.
- Validation clamps; daily backups rotate; a write crash leaves the last good file.
- In the browser, the file survives a page reload (a manual or Playwright check).

---

## 6. Decisions needed from the owner

1. What to do with `server/` and any deployed Worker or D1 database (archive branch,
   delete, or keep).
2. Whether to rename or leave `account.cfg` on players' computers.
3. Whether LAN progress counts the same XP as bot matches, and what an abandoned match
   (host left) counts for.
4. Whether to export and import a profile file (moving progress between computers
   without a server).
