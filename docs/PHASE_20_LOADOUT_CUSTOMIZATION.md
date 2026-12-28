# Phase 20: loadouts and weapon customization

Branch `claude/phase-20-loadout-customization`, from `main` at `43883e0` (Phase 19
merged). Version unchanged (0.2.0). Nothing committed, published or deployed.

## 1. What was built

- **Loadouts:**
  - six starter classes (Assault, Close Quarters, Breacher, Support, Marksman,
    Sniper), all with level-1 weapons; they can be edited and reset, never deleted;
  - up to **10 custom loadouts**: create, duplicate, rename, delete;
  - one is active, chosen on the Loadouts page, on the Single Player page or in the
    LAN lobby.
- **Loadouts page** (main menu → **Loadouts**): the list, the selected loadout's
  contents, and Set active, Customize, New, Duplicate, Rename, Reset and Delete
  (Delete and Reset ask first).
- **Weapon customization screen:**
  - a large 3D preview in its own world (drag to turn, mouse wheel or +/- to zoom,
    Reset view);
  - primary and secondary tabs;
  - per weapon, tabs for Weapon, each attachment slot it offers, and Finish;
  - every choice marked EQUIPPED, available, LOCKED (with what unlocks it) or "doesn't
    fit this weapon";
  - the weapon's statistics, with a comparison when hovering another weapon;
  - mastery, player level and rank, and the equipment.
- **Weapon finishes:** Factory, Black, Tan, Olive, Woodland, Arid, Gunmetal and Urban.
  Cosmetic only; they unlock by weapon mastery (and Urban by player level). They're
  shared materials, so no mesh is duplicated.
- **Saves:** profile version 5, with migration from version 4 (and older). It keeps
  XP, mastery, statistics, settings, history and the old attachment choices.
- **Matches:**
  - the active loadout's weapons, parts and finishes are used in single player, on
    the training ground and in LAN;
  - they're kept through death, respawning, another match and a restart;
  - anything locked since is swapped for the starter weapon or the factory part, while
    the loadout itself is kept;
  - bots are unchanged.
- **LAN (protocol 8):**
  - players pick a loadout in the lobby, and the host checks it against compatibility
    and their stated progression;
  - finishes travel with the attachment identifiers, so everyone sees each player's
    finish;
  - nothing else is sent: no statistics and no profile.

## 2. New files

| File | What |
|---|---|
| `game/scripts/loadouts.gd` | the loadout model: starter classes, sanitizing, every edit (checked), what a match gets (`usable`), migration from version 4 |
| `game/scripts/ui_loadouts.gd` | the Loadouts page |
| `game/scripts/ui_weapon_customize.gd` | the weapon customization screen |
| `game/scripts/weapons/weapon_finishes.gd` | the finish catalogue |
| `game/data/weapon_finishes.json` | the finishes: names, which material each surface takes, unlocks |
| `game/tools/loadout_test.gd` | the loadout test (CI) |
| `docs/PHASE_20_LOADOUT_CUSTOMIZATION.md`, `docs/images/phase20/` | this report |

## 3. Changed files

| File | Change |
|---|---|
| `game/scripts/profile.gd` | `loadouts`; `active_loadout()`, `usable_loadout()`, `loadout_configs()` |
| `game/scripts/profile_store.gd` | version 5: the `loadouts` key; migration from version 4 |
| `game/scripts/main.gd` | `apply_active_loadout()`, `select_loadout()`; the player wears the loadout's configurations |
| `game/scripts/hud.gd` | the Loadouts entry and page, the customization screen, the Single Player loadout selector; the Phase 18 weapon picker now edits the active loadout |
| `game/scripts/lan_menu.gd` | the lobby's loadout selector; sends the loadout's configurations |
| `game/scripts/lan_lobby.gd` | protocol 8; `change_loadout` and the host's check of it |
| `game/scripts/unlocks.gd` | finish requirements; finishes filtered like attachments |
| `game/scripts/weapons/attachment_catalog.gd` | the `finish` entry cleaned and keyed; `parts_key` |
| `game/scripts/weapons/attachment_manager.gd` | `finish()`, `set_finish()` |
| `game/scripts/weapons/weapon_visuals.gd` | `apply_finish()`; the third-person mesh cache ignores finishes |
| `game/scripts/weapons/weapon_materials.gd` | six shared paint materials, three with a camouflage pattern |
| `game/shaders/weapon.gdshader` | an optional camouflage pattern; off (no cost) for every other material |
| `game/tools/lan_attachments_test.gd`, `lan_sync_client.gd`, `profile_store_test.gd`, `progression_test.gd` | loadout-aware; new LAN checks |
| `game/tools/maps_modes_test.gd` | accepts a Domination draw when both teams reach the limit on the same tick (section 10) |
| `.github/workflows/ci.yml` | the loadout test |
| `README.md`, `CLAUDE.md`, `docs/ROADMAP.md` | updated |

## 4. Loadout data

In the profile, under `loadouts`:

```json
{"active": "c-1a2b3c4d",
 "items": [
   {"id": "assault", "name": "Assault", "kind": "default",
    "primary": "rifle", "secondary": "pistol",
    "primary_config": {}, "secondary_config": {},
    "grenade": "frag", "tactical": ""},
   {"id": "c-1a2b3c4d", "name": "Night Raid", "kind": "custom",
    "primary": "smg", "secondary": "pistol_viper",
    "primary_config": {"optic": "red_dot", "finish": "woodland"},
    "secondary_config": {"finish": "black"},
    "grenade": "frag", "tactical": ""}]}
```

- **Ids:** the starter classes' fixed ids; `c-` plus 8 random hex digits for custom
  ones.
- **Configurations:** the Phase 16 format, `{category: attachment id}` with factory
  parts left out, plus an optional `finish`.
- **Grenade and tactical:** only what exists. The frag grenade is the game's only
  grenade, and there is no tactical equipment yet, so `tactical` is always "". These
  fields are ready for when more exists; no placeholder equipment was added.
- **Names:** up to 24 characters, control characters removed.

## 5. Saves and migration

- **Version 5:** version 4 plus the `loadouts` key.
- **From version 4:**
  - the six starter classes, plus "My loadout", made from the primary and sidearm
    chosen in the menu (`settings.cfg`) and the attachments saved for those weapons;
  - "My loadout" is made active, so nothing the player set up is lost;
  - the original file is kept as `profile.v4.json`.
- **Older versions** go through the earlier steps, then this one.
- **Kept as they were:** XP, levels, weapon mastery, statistics, match history,
  processed ids, sleeves and the per-weapon `attachments` (still used for weapons
  outside the loadout, such as the training ground's extras).
- **Damaged or outdated data:**
  - an unreadable `loadouts` key: the starter classes, the rest of the profile kept,
    and the player told;
  - unknown or misplaced weapons: the class's own, or the starters;
  - unknown, misplaced or unfitting parts and finishes: dropped;
  - unknown equipment: the frag grenade and no tactical;
  - bad, duplicate or extra custom entries: dropped;
  - an active id that doesn't exist: Assault.
- **Locked items stay in the save:** something locked now (a lower-level profile, a
  later rules change) isn't removed. In a match it shows as the starter or factory
  part until unlocked (`Loadouts.usable`).

## 6. Attachments in the customization screen

- **Tabs:** each weapon offers the Phase 16 slots its design declares (optic,
  underbarrel, muzzle, magazine, stock, cosmetic), plus Finish.
- **What's listed:** every attachment of a category, including those that don't fit
  this weapon, so the player can see why: "Doesn't fit the AR-7 Carbine".
- **Refused, with the reason shown:** incompatible parts, locked parts (with what
  unlocks them) and unknown ids.
- **One per slot:** choosing a part replaces the one in its category; choosing the
  factory part, or None, removes the entry.
- **Weapons:** locked weapons are refused, and a weapon goes only in its own slot.
  Changing the weapon starts from its factory parts.
- **Where the rules live:** `loadouts.gd`, using `attachment_catalog.gd`
  (compatibility) and `unlocks.gd` (unlocks), the same rules as Phases 16 and 19. The
  screen only displays them.

### Statistics

- **Bars:** the weapon's statistics from `weapon_data.gd` (via the Phase 18 screen's
  `stat_rows`): damage, fire rate, range, accuracy, control (recoil), mobility,
  magazine, reload.
- **Comparing weapons:** hovering another weapon shows the difference for each
  statistic in green or red.
- **Attachments and finishes change no statistic in Iron Line** (Phase 16 rule:
  attachments are visual). Hovering one says "No change" instead of inventing
  numbers.

## 7. Cosmetic system (finishes)

| Finish | Look | Unlock |
|---|---|---|
| Factory | the weapon as designed | always |
| Black | black furniture, phosphate steel | always |
| Tan | flat dark earth furniture, tan-painted steel | mastery 3 |
| Olive | olive drab paint | mastery 6 |
| Woodland | three-colour woodland camouflage | mastery 10 |
| Arid | sand and brown camouflage | mastery 14 |
| Gunmetal | blued steel, black furniture (the mastery finish) | mastery 20 |
| Urban | grey city camouflage | player level 25 |

- **How a finish works:** a finish maps a weapon's surfaces (`metal`, `polymer`,
  `fde`, `od`...) to shared materials (`weapon_materials.gd`). One material exists per
  paint, shared by every weapon and both levels of detail. Applying a finish sets
  surface material overrides; meshes are never copied, and the third-person mesh cache
  ignores finishes.
- **Camouflage:** an optional pattern in the weapon shader: two more colours, in
  blotches from a 3D noise in the weapon's own space, so it needs no UVs or textures.
  It's a uniform branch, off for every other material (tested: other weapons look the
  same).
- **Data-driven:** finishes are defined in `data/weapon_finishes.json`. Adding one
  means adding a paint (or reusing one) and an entry there.
- **Cosmetic only:** finishes never touch statistics. They are worn in first person,
  in third person and in the preview.
- **What a finish can't change:** it recolours a weapon's own surfaces, so a weapon
  that has no tan or olive parts (the AR-7) looks the same in Factory and Black.

![The finishes on the AR-7](images/phase20/finishes.jpg)

## 8. Multiplayer

- **Joining:** the hello carries the active loadout's two weapons and its
  configurations (identifiers only). The host checks it as in Phase 19:
  compatibility first, then the player's stated level and mastery, for parts and now
  finishes.
- **In the lobby:** picking another loadout sends the same identifiers. The host
  checks them against the progression the player stated when joining, updates the
  lobby entry, and everyone sees it.
- **During a match:** changes are refused (counted). A match keeps the loadouts it
  started with, as before.
- **Appearance:** other players see each player's weapons, parts and finish. Finishes
  travel inside the configurations the host already sends at spawn, and each client
  wears what the host accepted.
- **Unchanged:** host-authoritative combat, weapon statistics (never sent) and bots.
- **Limitation (as in Phase 19):** progression is stored on each player's own
  computer, so a modified client can overstate it. The host can only keep loadouts
  consistent with what it states.

## 9. Performance

- **One preview model at a time,** built when shown and freed on change or close.
  Changing parts or a finish updates the model in place instead of rebuilding it.
- **The preview renders only while visible** (its SubViewport updates when visible),
  in its own small world with two lights.
- **The game world behind the screen isn't drawn** while it's open
  (`Viewport.disable_3d`). It's drawn again on close (tested).
- **No duplicated materials:** finishes reuse shared materials (tested: two weapons
  in one finish share meshes and materials).
- **Gameplay is unchanged:** finishes cost nothing in matches (surface overrides
  only), and the camouflage branch is skipped for every other material.
- **No leaks:** switching weapons in the customization screen repeatedly leaves no
  orphan nodes (section 10).

## 10. Tests

![The Loadouts page](images/phase20/loadouts.jpg)

![The customization screen](images/phase20/customize.jpg)

### New: `tools/loadout_test.gd` (CI), 95 checks

| Area | Checks |
|---|---|
| The model | six starter classes with level-1 weapons; only real equipment; ten custom loadouts with unique ids; the eleventh refused |
| Editing | create (from a class, a clean name); rename (24 characters, empty keeps the name); duplicate; weapon slot rules; locked weapons refused and later accepted; incompatible, locked and unknown attachments refused; one per slot; taking a part off; locked and unknown finishes refused, level finishes; a new weapon starts from factory parts; set active; starter classes can't be deleted; deleting the active one falls back; reset for classes and custom loadouts; what a match gets with locked items |
| Finishes | the list; clean and keyed with the configuration; the default needs no entry; unknown dropped; shared meshes and materials; olive paints the furniture; taking it off restores the materials; third person; unlocks by mastery; locked filtered before use |
| Saves | new profile; save and load of the active loadout with weapons and finish; version 5 on disk; a version 4 profile gets "My loadout" from the chosen weapons and their attachments, keeps XP, mastery, history, statistics and old attachments, keeps `.v4.json`, converts once |
| Corrupted data | an unreadable key (starter classes, the player told); unknown or misplaced weapons, unfitting parts, unknown finishes and equipment; bad, duplicate and extra entries; a missing active id |
| LAN rules | the host refuses parts and finishes the stated mastery doesn't unlock, accepts what it does; protocol 8 |
| The menus | the Loadouts entry; the page with the classes; New (saved at once), Rename, Duplicate, Delete, Set active (the menu's weapons follow); Delete off for classes; the Single Player selector |
| The customization screen | opens with the game world not drawn; its preview in its own world; locked weapons shown and refused; choosing a weapon frees the old preview; unfitting parts shown and refused; locked ones marked; an unlocked one equipped, marked and worn by the preview; the factory part leaves no entry; finishes applied, locked ones marked; "No change" for attachments, a comparison for weapons; turn, zoom limits, Reset view; 30 weapon changes without leaks; the secondary slot; every change saved; closing frees the preview and draws the world again |
| Matches | the menu takes the active loadout; the match gives its weapons, parts and finish; the first-person model shows them; bots keep their default loadouts; after dying and respawning; another match; after restarting; content no longer unlocked swapped while the loadout is kept |

### Changed tests

- `lan_attachments_test` (32 checks):
  - A changes loadout in the lobby, the host checks and accepts it, and B's lobby
    shows it (finish included);
  - A goes back to its first loadout;
  - A's first loadout now has a tan finish, so the existing check that each client
    sees every gun with the host's configuration covers finishes in matches.
- `lan_sync_client.gd`:
  - `loadout` and `loadout_active` actions;
  - the lobby entries in its report;
  - its test attachments also go into the active loadout.
- `profile_store_test`: the current version (5).
- `progression_test`: the AR-7's parts come from the active loadout.
- `maps_modes_test` (not caused by this phase): in Domination both teams score on the
  same tick, so both can reach the limit together. The game then ends in a draw,
  which the test now accepts; it had assumed a winner and failed on that tie once in
  this run.

### Results

All 29 game suites (single player with `--fixed-fps 60`, LAN in real time, as CI) and
the server's tests:

| Suite | Checks | | Suite | Checks |
|---|---|---|---|---|
| smoke | 100 | | ADS | 60 |
| bot | 39 | | arsenal | 57 |
| match | 44 | | progression | 82 |
| weapons | 41 | | **loadout (new)** | 95 |
| progress | 33 | | audio | 34 |
| profile store | 50 | | LAN | 105 |
| authority | 69 | | LAN process | 15 |
| results | 73 | | LAN sync | 75 |
| environment | 41 | | LAN combat | 77 |
| UI | 43 | | LAN bots | 58 |
| net sync unit | 18 | | LAN attachments | 32 |
| maps and modes | 109 | | LAN results | 55 |
| release | 31 | | LAN stability | 60 |
| weapon visuals | 265 | | LAN modes | 30 |
| attachments | 90 | | server (`npm test`) | 12 |

- **All passed.**
- **Two suites were rerun:** the loadout test, after its leak check was added
  (95 checks), and maps and modes, after the tie fix (109).
- **Godot import:** `--import` completed with no errors.
- **Automated vs manual:**
  - the screenshots in this report were taken with the real renderer (Mesa software,
    1920×1080) and inspected;
  - a browser session was driven in Chromium;
  - nothing was run on Windows, and no physical LAN test was possible here.

### Performance (`perf_bench.gd`, headless, the player and 9 bots, against `main` at `43883e0`)

| | `main` | This branch |
|---|---|---|
| Frame time, 9 map and mode cases | 1.22–2.71 ms | 1.21–1.96 ms |
| Static memory in a match | 250.2–494.2 MB | 252.2–496.4 MB (+2) |
| Nodes in a match | +~100 (the Loadouts page and customization screen, built once in the menu) | |
| Leaks over repeated matches | orphan nodes +0 | orphan nodes +0 |

- **Within noise:** the 2.71 ms is woodland domination on `main`, the case that varies
  most (an outlier on the branch side in Phase 19).
- **Not measured:** frame times on a real GPU. The customization screen renders one
  small preview world while open, and the game world is off.

## 11. Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck` (397,614,864 bytes, +50 KB). The Windows export
  configuration is unchanged. Not run on Windows here.
- **Browser:** exported (`index.pck` 67,112,800 bytes, +50 KB), packaged as CI does,
  and played in Chromium:
  - reached the menu in 31 s after downloading 73.3 MB;
  - the menu showed the Loadouts entry and the Loadout row;
  - a match started with the active loadout;
  - settings were kept across a reload;
  - no errors in the console;
  - browser memory 1,169 MB at the menu and 2,402 MB in a match.

  The customization screen itself wasn't clicked through in the browser; the headless
  test covers it.
- **Launcher:** unchanged, not rebuilt.

## 12. Known limitations

- **Attachments and finishes are visual:** there are no statistic changes to compare
  (Phase 16 rule). The comparison works between weapons only.
- **Equipment:** one grenade type and no tactical equipment exist, so those fields
  have one value each.
- **Starter classes:** a renamed class keeps its new name until it is reset.
- **Sleeves:** the camo sleeves (Phase 7) stay a profile-wide choice, not part of a
  loadout.
- **No in-match loadout changes:** changes apply to the next match or the next
  respawn in a new match. There is no in-match class menu.
- **Not tested on real hardware:** the 1080p screenshots come from Mesa's software
  renderer; nobody has used the screens with a mouse on Windows yet.

## 13. Manual testing (Windows)

1. Start the game, open **Loadouts** from the main menu.
2. Select **Assault** and press **Customize**: the AR-7 in a large preview. Drag to
   turn it, use the wheel to zoom, press **Reset view**.
3. In **Optic**, try a locked sight: it stays unequipped and the reason shows. Pick
   the Mini Reflex: it appears on the preview, marked EQUIPPED.
4. In **Finish**, pick Black. Tan and later finishes show LOCKED with the mastery that
   unlocks them. (A development build started with
   `-- --iron-line-dev --iron-line-dev-profile` can raise mastery with F9.)
5. Switch to **Secondary**, pick another sidearm if unlocked; press **Done**.
6. On the Loadouts page: **New**, **Rename** it, **Duplicate**, **Delete** the copy,
   **Set active**, and **Reset** a class.
7. Single Player: the Loadout selector shows the active loadout; start a match. The
   weapons, parts and finish in your hands match, also after dying and respawning.
8. Quit and restart the game: the active loadout and its changes are still there.
9. LAN, two PCs: in the lobby, each player picks a loadout (the "as the host accepted
   it" line shows the result). In the match, each sees the other's gun with its parts
   and finish.
10. Check at 1080p and 1440p, windowed and full screen.
