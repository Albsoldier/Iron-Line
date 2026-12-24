# Phase 16: modular weapon attachment system

Branch `claude/phase-16-weapon-attachments`, from `main` at `d90d132` (Phase 15 merged).
Version unchanged (0.2.0). Nothing published.

Phase 16 is a **visual** customization foundation. Attachments change what a weapon
looks like, in first and third person, on every computer in a LAN match. They never
change damage, fire rate, ammunition, recoil, reloads, accuracy, movement or the
combat authority. There are no unlocks and no loadout menu yet (Phase 20), and no
functional ADS (Phase 17).

## 1. Summary

| Part | Where | What it does |
|---|---|---|
| Definitions | `game/resources/attachments/<id>.tres` (`attachment_def.gd`), listed in `library.tres` (`attachment_library.gd`) | one resource per attachment: id, name, description, category, compatible weapons, shape, optional scenes and preview, mount, per-weapon offsets, a reserved unlock field |
| Shapes | `game/scripts/weapons/attachment_designs.gd` | every attachment's geometry, built in code like the weapons (Phase 15); the Phase 15 default parts moved here unchanged |
| Catalogue | `attachment_catalog.gd` | lookups, compatibility, the choices per weapon and slot, cleaning configurations from saves and the network |
| Manager | `attachment_manager.gd` | one per soldier: equip, unequip, replace, reset, load; emits `changed(weapon_id)` |
| Visuals | `weapon_visuals.gd` (extended) | builds or changes a weapon wearing a configuration; moves the sight and muzzle references |
| Weapons | `weapon_designs.gd` | each weapon declares its slots (`SLOTS`) and its defaults; sights and muzzle tips now come from the attachments |
| Soldiers | `player.gd`, `bot.gd`, `net_puppet.gd`, `weapon.gd`, `bot_model.gd` | each soldier owns a manager; the first-person and third-person models follow it |
| Saves | `profile.gd`, `profile_store.gd` | optional `attachments` key in the version 3 profile |
| LAN | `lan_lobby.gd`, `net_match.gd`, `lan_menu.gd` | the hello carries the player's configurations, the host cleans them, spawn messages carry them to every computer |
| Test panel | `game/scripts/dev/attachment_panel.gd`, `main.gd` | development-only: F8 on the training ground |
| Tests | `game/tools/attachments_test.gd`, `lan_attachments_test.gd` (CI), `attachment_shots.gd` | |

## 2. Architecture

### Configurations

A **configuration** is what one weapon wears: `{category: attachment id}`.
- **Categories:** `optic`, `underbarrel`, `muzzle`, `magazine`, `stock`, `cosmetic`.
- **Defaults:** a category missing from the configuration wears the weapon's default
  part (the Phase 15 look), or nothing if the weapon has no default there.
- **One per slot:** equipping in a category replaces what was there.
- **Unequip:** brings the default back.

A soldier's attachments are `{weapon id: configuration}`. That one shape is used by
the profile, the lobby, spawn messages and the manager.

### Compatibility

An attachment fits a weapon when all of these hold:
1. it exists in the library;
2. its `compatible_weapons` lists the weapon;
3. the weapon offers its category (`WeaponDesigns.SLOTS`), or it is the weapon's own
   default for that slot.

| Weapon | Slots offered |
|---|---|
| AR-7 Carbine | optic, underbarrel, muzzle, magazine, stock, cosmetic |
| K5 Compact | optic, underbarrel, muzzle, magazine, stock, cosmetic |
| M12 Breacher | optic, underbarrel, cosmetic |
| SR-9 Longbow | muzzle, stock (its scope and box magazine are fixed) |
| P9 Sidearm | optic, underbarrel, muzzle |
| RL-4 Launcher | none |

`AttachmentCatalog.clean()` is the only way a configuration from outside gets in (a
save, a lobby hello, a spawn message). It drops unknown ids, wrong categories,
incompatible parts, malformed values and oversized messages, and counts what it
dropped. A dropped entry means the default shows: that is the fallback for a missing
or unavailable attachment.

### The manager (`attachment_manager.gd`)

| Call | Effect |
|---|---|
| `equip(weapon, id)` | validates; replaces the slot's current part; false and no change if it doesn't fit |
| `unequip(weapon, category)` | the default comes back |
| `reset(weapon)`, `reset_all()` | defaults |
| `load_configs(dict)` | replaces everything with a cleaned copy; returns how many entries were refused |
| `config(weapon)`, `equipped(weapon, category)`, `to_dict()`, `for_weapons(ids)` | reads |
| `apply_to(model)` | makes a built weapon model wear its configuration |
| `random_config(weapon, seed)` (static) | a valid, repeatable look for a bot |

Every change emits `changed(weapon_id)`. The first-person weapon (`weapon.gd`) and the
third-person body (`bot_model.gd`) listen and update only that weapon's model.

### Visuals (`weapon_visuals.gd`)

- `build(weapon, detail, config)` builds a weapon wearing `config`;
  `apply(model, config)` changes one in place.
- **First person:** each part is its own mesh under its marker
  (`Markers/<Mount>/Attachment`, meta `attachment_id`). Only the mounts that change
  are rebuilt, and old parts are freed.
- **Third person:** the gun and everything on it are merged into one mesh with one
  surface per finish (3–4 draw calls). It is cached per configuration and shared by
  every soldier wearing it. A change swaps the mesh. No first-person detail is ever
  shown on other soldiers.
- **References that follow the parts:**
  - `SightAlignment` and `AimReference` move to the fitted optic's sight (or the
    weapon's iron sights when there is no optic);
  - the `muzzle` meta and the third-person `Tip` move to the muzzle device's end (a
    suppressor moves the flash and the tracers' start);
  - `flash_scale` shrinks the flash under a suppressor.
- **Sight reference for Phase 17:** the `sight` meta holds `point`, `eye_relief`,
  `sight_type` and `optic` for the optic fitted. Today's aiming already uses it: it
  centres `sight_height`, which now comes from the fitted optic, so every optic and
  the iron sights line up when aiming. Functional ADS, magnified scopes and reticles
  are not built.
- **Hand-made models:** if a definition has `first_person_scene` or
  `third_person_scene`, that scene is used instead of the built shape. Third-person
  scenes hang on their marker, since they can't be merged.

## 3. Resource structure

`game/resources/attachments/<id>.tres` (script `game/scripts/weapons/attachment_def.gd`):

| Field | Meaning |
|---|---|
| `id` | stable id, used in saves and network messages (never a path); never change it once released |
| `display_name`, `description` | for menus; visual-only effects are said so |
| `category` | one of the six |
| `compatible_weapons` | weapon ids it fits |
| `design` | its shape in `attachment_designs.gd` (used when no scene is given) |
| `first_person_scene`, `third_person_scene` | optional hand-made models (a Node3D in the mount's space) |
| `preview_image` | optional picture for menus (none yet) |
| `mount` | the marker; empty means the category's own (`CATEGORY_MOUNTS`) |
| `weapon_offsets` | weapon id → Transform3D, added on top of the marker |
| `unlock_requirement` | reserved for unlocks; not read |
| `placeholder` | marks a stand-in shape (none in use) |

`game/resources/attachments/library.tres` (`attachment_library.gd`) lists every
definition; the catalogue reads only this list.

Gameplay modifiers, when they come, belong in a separate resource keyed by the same
id and applied by the authority. They don't go in these definitions.

## 4. The attachment library

New in Phase 16 (10):

| Id | Name | Category | Fits |
|---|---|---|---|
| `reflex_mini` | Mini Reflex | optic | AR-7, K5, M12, P9 |
| `vertical_grip` | Vertical Grip | underbarrel | AR-7, K5 |
| `tac_light` | Tactical Light | underbarrel | AR-7, K5, M12, P9 |
| `compensator` | Compensator | muzzle | AR-7, K5, SR-9 |
| `suppressor` | Suppressor | muzzle | AR-7, K5, SR-9, P9 |
| `mag_extended` | Extended Magazine | magazine | AR-7, K5 (shape per weapon) |
| `mag_polymer` | Polymer Magazine | magazine | AR-7, K5 (shape per weapon) |
| `skeleton_stock` | Skeleton Stock | stock | AR-7, K5 (offset on the K5) |
| `precision_stock` | Precision Stock | stock | AR-7, SR-9 (offset on the SR-9) |
| `sling_mount` | Sling Mount | cosmetic | AR-7, K5, M12 |

The Phase 15 default parts (17) are now definitions too. Several can go on other
weapons:

| Id | Category | Default on | Also fits |
|---|---|---|---|
| `red_dot` | optic | AR-7 | K5, M12 |
| `holo` | optic | K5 | AR-7, M12 |
| `scope_8x` | optic | SR-9 | |
| `folding_sight` | optic | RL-4 | |
| `birdcage` | muzzle | AR-7 | K5 |
| `thread_cap` | muzzle | K5 | P9 |
| `brake` | muzzle | SR-9 | AR-7 |
| `choke` | muzzle | M12 | |
| `mag_30`, `mag_smg`, `mag_box`, `mag_pistol` | magazine | AR-7, K5, SR-9, P9 | |
| `carbine_stock`, `folding_stock`, `fixed_stock`, `chassis_stock` | stock | AR-7, K5, M12, SR-9 | |
| `shell_carrier` | cosmetic | M12 | |

That makes three optic variants on the AR-7, K5 and M12, two underbarrel, two new
muzzle devices, two magazines, two stocks and one cosmetic: the brief's starting set
and one more.

Visual only, and the descriptions say so:
- the extended magazine doesn't hold more;
- the suppressor doesn't change the sound or stats, only the flash;
- the light doesn't light anything.

## 5. How to add an attachment

1. **Shape:** add a `match` branch in `AttachmentDesigns.build()` and, if it changes
   the sight or the muzzle, in `AttachmentDesigns.info()` (`sight`, `eye_relief`,
   `sight_type`, `tip`, `flash`). Build it in its mount's space: barrel along -Z, up
   +Y, the marker at the origin. Use the shared finishes (`metal`, `steel`,
   `polymer`, `fde`, `od`, `rubber`, `glass`, `recess`). Or make a scene and set
   `first_person_scene` / `third_person_scene`.
2. **Definition:** create `game/resources/attachments/<id>.tres` (in the editor: New
   Resource → `attachment_def.gd`). Set the id, names, category, compatible weapons,
   `design`, and per-weapon offsets if the shape needs moving on some weapon.
3. **Library:** add it to `library.tres`'s `attachments` list.
4. **Check:** run `attachments_test.gd` (every definition must be complete and build on
   every weapon it lists) and `attachment_shots.gd --only=studio,aim` to see it on
   each weapon and through the sights.

No code outside the shape changes: the manager, the catalogue, the panel and the
network all read the library.

**To let a weapon take a new category**, add it to `WeaponDesigns.SLOTS`, and make
sure the weapon's marker for it sits on the gun.

## 6. Configuring visual markers

Markers are positions in a weapon's space, set in `weapon_designs.gd` (`d.markers`):
`OpticMount` (on the rail or receiver top), `UnderbarrelMount` (under the handguard
or receiver), `Muzzle` (the barrel's end), `MagazineSlot`, `StockSlot`
(the receiver's rear), `CosmeticSlot` (the receiver's left side).

A part is built in its marker's space, so the marker is where the part's origin goes.
If one part needs to sit differently on one weapon, use its definition's
`weapon_offsets`, not the marker. Phase 16 moved one marker: the K5's
`UnderbarrelMount`, from 2.6 cm below the gun up to the underside of the receiver,
because grips and lights floated there.

## 7. Multiplayer synchronization

Authority is unchanged: the host decides what every soldier wears, as it decides
everything else. The flow:

1. **Hello:** each player's hello carries their profile's configurations (`PROTOCOL`
   5). The host cleans them, stores them in the lobby's player entry, and counts what
   it refused (`rejected_attachments`). The host's own come from its profile.
2. **Match start:** the host's soldiers for remote players load the lobby's
   configurations (cleaned again). Bots pick a valid random look from their name.
3. **Spawn messages:** each soldier's entry carries the configurations of the weapons
   it carries. They are sent to each client when it finishes loading, so a client
   that loads late gets everyone's current configuration. Clients clean them again
   and show the default for anything they can't use.
4. **Weapon switches:** these already travel in snapshots (the weapon id). Each
   computer shows that weapon wearing its configuration from the spawn entry. No new
   per-frame data.

The protocol version went from 4 to 5. Older builds are refused by the version check,
as before. Configurations are fixed for the match: they're chosen before it (the
profile), not changed during it.

## 8. Save compatibility

- **Profile format:** `user://profile.json` stays version 3. It gains an optional
  `"attachments": {weapon id: {category: attachment id}}`.
- **Older profiles:** without the key, every weapon shows its defaults. Progress,
  stats and history are untouched (tested).
- **Older game versions:** they keep the unknown key as it was and write it back
  (`profile_store.gd` already keeps unknown keys).
- **Malformed entries:** non-dictionaries, non-strings and over-long names are
  dropped on load. Limits: 16 weapons, 8 entries each, 32 characters.
- **Unknown ids:** they are kept in the file, so a newer version's attachment isn't
  lost when an older one saves. They are ignored in use (the default shows).
- **Saving:** the test panel saves through the normal, safe profile save (temporary
  file, backup, daily copy).

## 9. Asset sources and licences

All attachment shapes are original designs, made in code for Iron Line
(`attachment_designs.gd`), using the Phase 15 materials (Poly Haven "Blue Metal
Plate", CC0). No assets were downloaded, no paid assets were used, and there are no
placeholders: every attachment in the library has its own shape. `preview_image` is
empty for all of them (no menu needs one yet).

## 10. Performance

Before (`main` at `d90d132`) and after, back to back on the same machine. It has no GPU
(Mesa's software renderer): frame times are slow and vary with machine load (±10–15%
between runs). Draw calls, primitives, memory and sizes compare directly.

### First person (`tools/weapon_bench.gd`, range, 1280×720, High)

| Case | Before: draw calls / primitives | After, defaults | After, full configurations |
|---|---|---|---|
| AR-7 at the hip | 325 / 7,797 | 325 / 7,797 | 334 / 8,213 |
| K5 at the hip | 324 / 6,378 | 324 / 6,378 | 329 / 6,862 |
| M12 at the hip | 324 / 5,946 | 323 / 5,941 | 328 / 6,918 |
| SR-9 at the hip | 323 / 7,409 | 323 / 7,413 | 325 / 7,869 |
| P9 at the hip | 318 / 5,124 | 318 / 5,125 | 327 / 6,282 |
| Continuous fire (K5) | 134 / 4,078 | 127 / 3,999 | 136 / 4,538 |
| Video memory | 329.1 MB | 329.1 MB | 329.7 MB |

- **Defaults:** they look and cost exactly what they did; the refactor changed
  nothing.
- **Full configurations:** a weapon wearing all it can costs at most 9 more draw
  calls (one per extra part) and up to 1,160 more primitives in view.
- **Frame times** (same runs, same order): AR-7 at the hip 145 / 155 / 160 ms;
  switching 102 / 119 / 104 ms. Within this renderer's run-to-run noise.

| Building and changing | Time |
|---|---|
| Six weapons with arms, first time | 46 ms before, 54 ms after (the library is read once) |
| Full configurations on six first-person weapons, first time | 14.2 ms |
| The same again (parts cached) | 0.7 ms |
| Five third-person merged meshes, first time | 12.9 ms (then cached, shared by every soldier) |

### Matches (the in-game benchmark, 5v5 bots, High, 1280×720)

Bots now wear random configurations, so third-person guns vary.

| Map | Draw calls before → after | Primitives | VRAM MB |
|---|---|---|---|
| Compound | 907 → 938 | 721k → 727k | 336 → 336 |
| Industrial | 863 → 912 | 181k → 192k | 190 → 190 |
| Woodland | 1,152 → 1,094 | 472k → 464k | 174 → 174 |

Within the benchmark's noise: bots fight differently each run (Phase 15 measured 907
and 954 on the same code). Every third-person gun stays one mesh of 3–4 surfaces
whatever it wears.

### CPU and memory (`perf_bench.gd`, headless, 9 soldiers)

| | Before | After |
|---|---|---|
| Frame time per map and mode | 1.41–1.97 ms | 1.41–2.33 ms (single runs move by ±15% on this machine) |
| Static memory in a match | 278.1–486.4 MB | 279.5–487.7 MB (+1.3–1.6 MB: the library and the part meshes) |
| Leaks over repeated matches | orphan nodes +0 | orphan nodes +0 |

### Packages

| | Before | After |
|---|---|---|
| Windows `IronLine.pck` | 397,380,288 bytes | 397,443,520 bytes (+63 KB) |
| Browser `index.pck` | 66,878,128 bytes | 66,941,360 bytes (+63 KB) |
| `IronLine.exe`, `index.wasm` | unchanged | unchanged |

### Not measured

Frame rates on a real GPU, on Windows or in a browser on real hardware.
`weapon_bench.gd -- --attachments=full` and the in-game benchmark can be run on a
Windows PC for that.

## 11. Tests

### Automated (CI)

- **`attachments_test.gd`** (77 checks, single process):
  - *library:* complete, unique, every part builds on every weapon it fits at both
    levels of detail, each weapon offers its slots, the starting set;
  - *compatibility:* yes and no cases, defaults always fit;
  - *manager:* equip, replace, unequip (default back), reset, refusals (unknown,
    incompatible, wrong slot), loading with bad entries, junk and oversized input;
  - *bots:* configurations always valid (360 tried), varied, repeatable;
  - *first person:* parts under markers, only changed mounts rebuilt, old parts freed,
    sight and aim references follow the optic (P9 iron sights / reflex), muzzle and
    flash follow the suppressor, defaults restored, per-weapon offsets;
  - *third person:* one shared mesh per configuration, 3 surfaces, swapped in place;
  - *saves:* write and read back; an older profile without the key (progress intact);
    malformed entries dropped; unknown ids kept in the file but shown as the default
    (the missing-asset fallback);
  - *in play:* the player's weapons wear their configurations through weapon
    switches; the flash follows the muzzle; every weapon's stats unchanged; one shot,
    one round with a suppressor; a bot wears its valid look; a network puppet shows
    what the host sent, and the defaults for an invalid one;
  - *cleanup:* 100 changes in first and third person leave no nodes; the merged-mesh
    cache grows only per configuration; no orphan nodes after the soldier goes;
  - *test panel:* debug-only, opens, picks a weapon, lists choices (default first),
    equips and saves, shows ids and the preview, unequips, resets, closes.
- **`lan_attachments_test.gd`** (21 checks, host and two client processes):
  - the host keeps A's valid configuration and drops all five of B's bad entries,
    keeping its valid one;
  - the host's soldiers wear the lobby's configurations; bots' are valid;
  - both clients see every other soldier's (players' and bots') configuration as the
    host has it, on the gun they hold;
  - B loads late and still gets everyone's;
  - A switches to the pistol: B sees the pistol wearing A's pistol configuration, its
    muzzle at the suppressor's end;
  - weapon stats unchanged.
- **`weapon_visuals_test.gd`** (Phase 15, 96 checks): still passes after the
  refactor. Default parts, sights, muzzles and budgets are unchanged.
- **Every existing suite**, on the final code, one at a time (LAN suites without a
  fixed clock):

| Suite | Checks | Suite | Checks |
|---|---|---|---|
| smoke | 100 | lan | 105 |
| bot | 39 | lan_process | 15 |
| match | 44 | lan_sync | 75 |
| weapons | 41 | lan_combat | 77 |
| progress | 33 | lan_bots | 58 |
| profile_store | 50 | **lan_attachments (new)** | **21** |
| authority | 69 | lan_results | 53 |
| results | 69 | lan_stability | 60 |
| environment | 41 | lan_modes | 30 |
| ui | 43 | audio | 34 |
| net_sync_unit | 18 | release | 31 |
| maps_modes | 109 | weapon_visuals | 96 |
| **attachments (new)** | **77** | | |

All 25 passed, with no `FAIL`, `SCRIPT ERROR` or `Parse Error` lines.

### Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck`.
- **Browser:** exported and packaged as CI does, then played in Chromium. It reached
  the menu after 32 s with 73.1 MB downloaded. A match ran (1,161 MB of browser
  memory at the menu, 2,176 MB in the match), settings were kept across a reload,
  and there were no errors.
- **Launcher:** unchanged, not rebuilt.

### Visual checks (screenshots, `tools/attachment_shots.gd`; not automated)

- every attachment on every weapon it fits: `docs/images/phase16/*_variants.jpg`;
- aimed through each optic and the iron sights (all centred): `aim.jpg`;
- third person with full configurations: `third_person.jpg`;
- the panel: `panel.jpg`.

![The AR-7's attachments](images/phase16/rifle_variants.jpg)

## 12. Manual testing

These need a person and real machines. They weren't done here (no Windows PC, no
GPU, no second computer).

**On one Windows PC:**
1. Start the game with `IronLine.exe -- --iron-line-dev` (a release build hides the
   panel otherwise), and open the training ground.
2. Press F8. For each weapon and category, equip each attachment, then check:
   - it sits on the gun: no gap, no floating, no overlap with the default part;
   - aiming lines up through it;
   - the flash appears at the muzzle device's end;
   - reload and switching look right.
3. Unequip and reset: the default parts return. Close with F8 or Esc, quit, start
   again: the choices are kept.
4. Change the graphics preset (Low to Ultra): the attachments follow the weapon
   materials.

**On two Windows PCs (LAN):**
1. Give each player a different configuration in the panel. Host on one, join from
   the other.
2. In a match with bots, look at the other player and at the bots (close and at a
   distance): their guns wear their configurations. Switch weapons: the other
   computer shows the other weapon's look.
3. Give one player an attachment the other's build doesn't know. That isn't possible
   between equal versions, and different versions are refused, so this is covered by
   `lan_attachments_test.gd`.

## 13. Known limitations

- **Hands:** they don't move for attachments. A vertical grip sits ahead of the left
  hand rather than in it, because the arms (`viewmodel_arms.gd`) are unchanged, as
  asked.
- **Visual only, by design:** the extended magazine holds the same rounds; the
  suppressor shrinks the flash but not the sound; the light doesn't light.
  Descriptions say so. Gameplay modifiers are a later phase, in their own resource.
- **No changes during a match:** configurations are chosen before a match (profile)
  and fixed for it. The test panel works on the training ground only. The network
  carries configurations at spawn, not live changes.
- **No preview images:** `preview_image` is empty for every attachment. The panel
  shows a live 3D preview instead.
- **Third-person scenes:** a hand-made third-person scene can't be merged into the
  gun's mesh, so it costs its own draw calls. None exist yet.
- **Bot looks are random:** valid, and repeatable by name, but not chosen for the
  bot's role.
- **No GPU measurements** (section 10).

## 14. Phase 17 recommendations (sights and ADS)

- **Aiming position:** take it from the fitted optic. Each weapon model's `sight` meta
  (`point`, `eye_relief`, `sight_type`, `optic`) and its `SightAlignment` and
  `AimReference` markers already follow the optic. Move the camera, or the weapon, so
  the eye sits at `AimReference`, instead of centring `sight_height` alone.
- **Reticles:** add them on the optics' `glass` surfaces (a red-dot and holographic
  reticle shader, emissive, drawn at infinity) per `sight_type`.
- **Magnified scopes:** render the scope view to a texture on the scope's rear lens
  (`scope_8x`), or keep today's full-screen overlay for the SR-9 and add the texture
  method on High and Ultra.
- **Per-optic data:** put zoom, ADS time and field of view in a separate per-optic
  resource keyed by the same ids, applied by the authority if they affect play. Don't
  put them in the visual definitions.
- **Hands:** add per-attachment hand positions (for example the vertical grip) in the
  arms' data, keyed by attachment id.
