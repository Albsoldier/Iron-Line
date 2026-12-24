# Phase 18: expanded weapon arsenal

Branch `claude/phase-18-expanded-arsenal`, from `main` at `aa8c290` (Phase 17 and the
`lan_bots_test` fix merged). Version unchanged (0.2.0). Nothing published, nothing
purchased or downloaded.

Thirteen new weapons, for a playable selection of 18 (and the RL-4 launcher picked up
on the map). Every new weapon is an original, fictional design made in code with the
Phase 15 weapon kit: no third-party models, textures or sounds were added. They use
the Phase 16 attachments and the Phase 17 sights. A new weapon selection screen
replaces the single row of weapon buttons, and players now choose a sidearm too.

## 1. Summary

| Part | Where |
|---|---|
| The new weapons' statistics, categories, descriptions, unlock field | `game/scripts/weapon_data.gd` |
| Their models (13 designs, first and third person) | `game/scripts/weapons/arsenal_designs.gd` (new), registered in `weapon_designs.gd` |
| A new attachment: Combat Scope 3x (shape, definition, sight profile) | `attachment_designs.gd`, `resources/attachments/scope_3x.tres`, `resources/ads/scope_3x.tres` |
| Attachment compatibility for the new weapons | the `compatible_weapons` of 13 existing definitions; `WeaponDesigns.SLOTS` |
| First-person hands | `game/scripts/viewmodel_arms.gd` |
| Third-person guns | `game/scripts/bot_model.gd` |
| Gunshot pitch per weapon; pump and bolt sounds from the data | `game/scripts/sfx.gd`, `weapon.gd`, `player.gd`, `bot.gd`, `net_puppet.gd` |
| The weapon selection screen | `game/scripts/ui_weapon_select.gd` (new), opened from `hud.gd` |
| The sidearm choice (menus, matches, LAN, training ground) | `match_settings.gd`, `main.gd`, `lan_lobby.gd`, `lan_menu.gd`, `net_match.gd` |
| Bots from the whole arsenal | `game/scripts/skirmish.gd`, `bot_brain.gd` |
| Tests | `tools/arsenal_test.gd` (new, CI); `attachments_test`, `ads_test`, `weapon_visuals_test` now cover all 19 weapons; `lan_attachments_test` (a client with new weapons); `progress_test` (locked weapons in the new screen) |

## 2. Audit: the arsenal before Phase 18

Six weapons, all made in code in Phase 15 (`weapon_designs.gd`), with the Phase 15
materials (`weapon_materials.gd`, the shader, the CC0 Poly Haven scratch texture).

| Id | Name | Category | First / third-person triangles | Hands | Sounds | Attachment slots | Sight (Phase 17) |
|---|---|---|---|---|---|---|---|
| `rifle` | AR-7 Carbine | assault rifle | 3,456 / 700 | under the handguard | `rifle`, `rifle_far` | optic, underbarrel, muzzle, magazine, stock, cosmetic | red dot (or flip-up irons) |
| `smg` | K5 Compact | SMG | 2,104 / 432 | on the magazine | `smg`, `smg_far` | all six | holographic |
| `shotgun` | M12 Breacher | shotgun | 1,544 / 536 | under the pump | `shotgun`, `pump` | optic, underbarrel, cosmetic | notch and bead |
| `sniper` | SR-9 Longbow | sniper rifle | 3,124 / 800 | under the fore-end | `sniper`, `bolt` | muzzle, stock | 8x scope |
| `pistol` | P9 Sidearm | pistol | 828 / 228 | two-handed | `pistol` | optic, underbarrel, muzzle | three-dot irons |
| `launcher` | RL-4 Launcher | launcher (map pickup) | 1,372 / 520 | under the tube | `launcher` | none | folding sight |

- **Animation:** all weapons share `weapon.gd`'s procedural presentation: idle sway,
  walking and sprinting bob, recoil kick, reload dip, equip and unequip, the aimed
  view. No per-weapon animation files exist or are needed.
- **Third person:** the Quaternius soldier holds each gun in its family's pose
  (`AK`, `SMG`, `Shotgun`, `Sniper`, `Pistol`, `RocketLauncher` meshes); Iron Line's own
  model replaces the mesh.
- **Sounds:** gunshots, distant variants, pump, bolt, reload, equip and dry fire, from
  the Phase 11 CC0 sets (Kenney, Sonniss GDC bundles and generated ones; see
  `game/sounds/manifest.json` and `CREDITS.md`).
- **Needed for the targets:** 3 assault rifles, 2 SMGs, 2 LMGs, 2 marksman rifles,
  1 sniper rifle, 1 shotgun and 2 pistols: 13 new weapons.

## 3. The arsenal after Phase 18

| Category | Count | Weapons (new in **bold**) |
|---|---|---|
| Assault rifles | 4 | AR-7 Carbine, **BX-3 Bullpup**, **FR-17 Battle Rifle**, **T-41 Raider** |
| Submachine guns | 3 | K5 Compact, **PD-9 Wasp**, **M45 Tunnel** |
| Light machine guns | 2 | **MG-60 Anvil**, **L-36 Bulwark** |
| Marksman rifles | 2 | **MR-10 Warden**, **DM-7 Ranger** |
| Sniper rifles | 2 | SR-9 Longbow, **HX-50 Breaker** |
| Shotguns | 2 | M12 Breacher, **AS-8 Riot** |
| Pistols | 3 | P9 Sidearm, **R-44 Magnum**, **MP-18 Viper** |

18 to choose from, as the brief's targets. The RL-4 stays a map pickup. The six
original ids are unchanged, and so are their statistics (checked by `arsenal_test`).

### New weapons

| Id | Name | Design | Damage | Rounds/min | Magazine | Reload s | Full damage to / falloff to (m) | Move | Gunshot (pitch) |
|---|---|---|---|---|---|---|---|---|---|
| `ar_bullpup` | BX-3 Bullpup | one polymer shell, magazine behind the grip, holographic sight | 25 | 750 | 30 | 2.4 | 28 / 75 | 1.00 | rifle (1.08) |
| `ar_battle` | FR-17 Battle Rifle | milled steel receiver, flat dark earth furniture, aperture irons, 20-round box | 40 | 390 | 20 | 2.5 | 40 / 110 | 0.96 | rifle (0.86) |
| `ar_raider` | T-41 Raider | stamped receiver with ribbed cover, curved magazine, side-folding skeleton stock, irons | 30 | 600 | 30 | 2.3 | 30 / 80 | 1.00 | rifle (0.95) |
| `smg_wasp` | PD-9 Wasp | rounded bullpup PDW, magazine along the top with a window, mini reflex | 17 | 990 | 40 | 2.1 | 10 / 30 | 1.08 | smg (1.12) |
| `smg_tunnel` | M45 Tunnel | tube receiver, ventilated jacket, stick magazine, wire stock, irons | 24 | 630 | 30 | 2.0 | 14 / 40 | 1.05 | smg (0.88) |
| `lmg_anvil` | MG-60 Anvil | belt-fed: feed cover, ammunition box with belt, heavy barrel, carry handle, bipod | 30 | 600 | 100 | 5.2 | 35 / 100 | 0.85 | rifle (0.80) |
| `lmg_bulwark` | L-36 Bulwark | rifle-style receiver, 75-round drum, ribbed handguard, bipod, holographic sight | 27 | 690 | 75 | 4.2 | 32 / 90 | 0.88 | rifle (0.90) |
| `dmr_warden` | MR-10 Warden | flat-top, olive free-float handguard, fluted barrel, precision stock, 3x scope | 52 | 270 | 15 | 2.4 | 60 / 200 | 0.95 | rifle (0.78) |
| `dmr_ranger` | DM-7 Ranger | full-length flat dark earth stock, hooded front sight, 10-round magazine | 60 | 210 | 10 | 2.6 | 70 / 220 | 0.95 | sniper (1.15) |
| `sniper_breaker` | HX-50 Breaker | big squared receiver, two-chamber brake, monopod, bipod, 8x scope | 120 | 36 | 5 | 3.8 | 400 / 500 | 0.85 | sniper (0.80) |
| `shotgun_riot` | AS-8 Riot | semi-automatic, box magazine, ventilated shroud, ghost-ring sights | 11 × 8 | 180 | 8 | 2.8 | 5 / 18 | 1.00 | shotgun (1.10) |
| `pistol_magnum` | R-44 Magnum | revolver: fluted six-shot cylinder, top rib, ejector housing, hammer | 55 | 132 | 6 | 2.6 | 20 / 60 | 1.00 | pistol (0.78) |
| `pistol_viper` | MP-18 Viper | machine pistol: long slide, extended magazine, folding front grip | 18 | 900 | 20 | 1.7 | 8 / 25 | 1.03 | pistol (1.15) |

Each weapon also has its own spread (hip, aimed, moving, airborne, per shot),
recoil, aim time, aimed zoom and look scaling, all configurable in `weapon_data.gd`.
All fictional names, chosen not to match real products.

**Statistics are first estimates**, tuned only on paper: for example, time to kill
against the AR-7 and a role for each weapon. They are not playtested. See section 12.

### Optional fields added to `weapon_data.gd`

| Field | Meaning |
|---|---|
| `category` | `assault`, `smg`, `lmg`, `dmr`, `sniper`, `shotgun`, `pistol` (also on the original six; the RL-4 is `launcher`) |
| `description` | one sentence for the selection screen |
| `sound_pitch` | the gunshot's pitch, so weapons sharing a sound family sound apart |
| `cycle` | `"pump"` or `"bolt"`: the sound and casing after each shot (the M12, SR-9 and HX-50; it replaces a hard-coded list) |
| `unlock` | reserved for Phase 19 (`{}` for now: every new weapon is available) |

`PRIMARIES` (15), `SIDEARMS` (3) and `CATEGORIES` list them; `loadout(primary,
sidearm)` falls back to the AR-7 and the P9 for anything unknown.

## 4. Graphics

![The thirteen new weapons](images/phase18/studio_new.jpg)

- **Made like Phase 15's:** each design is extruded side profiles with bevelled
  edges, tubes, rails with teeth, slots and recesses (the shader darkens them),
  separate parts for attachments, and the Phase 15 materials: painted metal, bare
  steel, polymer, rubber, glass, and flat dark earth and olive drab furniture.
- **Distinct silhouettes:** a bullpup shell, a long FDE battle rifle, a ribbed cover
  and folding stock, a top-fed PDW, a tube SMG with a wire stock, a belt box and carry
  handle, a drum, a fluted barrel under an olive handguard, a full-length wooden-style
  stock, a huge brake and monopod, a box-fed shotgun, a revolver cylinder, a machine
  pistol with a front grip.
- **Two levels of detail:** first person (bevels, 16-sided round parts on Windows, 12
  in the browser) and third person (no bevels, 8 sides, small details left out),
  exactly as Phase 15.

| Weapon | First-person triangles | Third-person triangles | Length (m) |
|---|---|---|---|
| BX-3 Bullpup | 2,140 | 312 | 0.72 |
| FR-17 Battle Rifle | 1,736 | 408 | 0.99 |
| T-41 Raider | 1,276 | 476 | 0.84 |
| PD-9 Wasp | 1,180 | 328 | 0.48 |
| M45 Tunnel | 1,176 | 472 | 0.65 |
| MG-60 Anvil | 1,912 | 596 | 1.07 |
| L-36 Bulwark | 2,868 | 508 | 0.97 |
| MR-10 Warden | 3,128 | 448 | 1.09 |
| DM-7 Ranger | 1,544 | 400 | 1.12 |
| HX-50 Breaker | 2,984 | 784 | 1.32 |
| AS-8 Riot | 1,616 | 388 | 0.81 |
| R-44 Magnum | 640 | 264 | 0.28 |
| MP-18 Viper | 612 | 216 | 0.27 |

With their default attachments. The original six are 828 to 3,456 first person.

- **Consistent scale:** the same grip point and units as the original six. Lengths are
  checked by `arsenal_test`: 0.2–0.32 m for pistols, 0.4–1.4 m for the rest.
- **Markers:** every new weapon has the Phase 16 markers (`OpticMount`,
  `UnderbarrelMount`, `Muzzle`, `MagazineSlot`, `StockSlot`, `CosmeticSlot`,
  `EjectionPort`) and a `SightAlignment` (its optic's, or its own iron sights').
- **Effects:** the Phase 15 muzzle flash, smoke, tracer and casing at each weapon's
  muzzle and ejection port, scaled by the fitted muzzle device.
- **Windows High and Ultra:** the full first-person meshes, the packed detail texture
  and the Phase 15 material shader, as for the original six.
- **Browser:** 12-sided round parts and the browser's material settings; no new
  textures. The arsenal adds about 25 KB of scripts and resources to the browser
  package (section 9).

### Views

| First person, from the hip | Aimed (default sight) | Third person |
|---|---|---|
| ![](images/phase18/hip_sheet.jpg) | ![](images/phase18/aim_sheet.jpg) | ![](images/phase18/third_sheet.jpg) |

## 5. Animation and audio

- **Presentation:** the new weapons reuse `weapon.gd`'s procedural presentation, as
  the original six: idle sway, walking and sprinting bob, firing kick and recoil,
  reload (with the empty-magazine time), equip and unequip, the aimed view, and the dry
  click when empty. Each weapon's `equip_time`, `reload_time`, `reload_empty_time`,
  `aim_time` and recoil tune it. `arsenal_test` checks equipping, firing, reloading
  and the empty click on every new weapon.
- **Hands:** each new weapon has its grip and support positions in
  `viewmodel_arms.gd`, with a support hand under the handguard, or two hands on the
  revolver and the machine pistol's front grip.
- **Third person:** each new weapon borrows its family's hand pose on the soldier model
  (`GUN_MESHES`), but keeps its own length: it's scaled by the family's reference
  weapon, so the MG-60 is longer than the AR-7 in a soldier's hands.
- **Audio:** distinct but reused. No new sound files were added: no properly licensed
  free set of thirteen consistent gunshots was available to this session.
  - Each new weapon plays its family's CC0 gunshot (rifle, SMG, sniper, shotgun,
    pistol) and distant variant, at its own pitch (`sound_pitch` 0.78–1.15). For
    example, the MG-60 is lower and heavier, and the PD-9 is higher and snappier.
  - The HX-50 works its bolt like the SR-9.
  - Reload, equip and dry fire are the shared Phase 11 sounds.

## 6. Attachment compatibility

New attachment: **Combat Scope 3x** (`scope_3x`), a compact squared scope with an
integrated mount, the MR-10 Warden's standard optic. It has its own aiming profile
(`resources/ads/scope_3x.tres`: a scope, magnification 1.9 in this game's scale, where
the 8x is 3.6), and fits the AR-7, the three new assault rifles, both LMGs and both
marksman rifles.

| Weapon | Slots offered | Defaults | Choices |
|---|---|---|---|
| BX-3 Bullpup | optic, underbarrel, muzzle, cosmetic | holographic, flash hider | optics: holographic, red dot, mini reflex, flip-up irons, 3x; grip, light; flash hider, compensator, suppressor; sling |
| FR-17 Battle Rifle | optic, underbarrel, muzzle, cosmetic | own irons, flash hider | red dot, holographic, mini reflex, 3x; grip, light; flash hider, brake, compensator, suppressor; sling |
| T-41 Raider | optic, underbarrel, muzzle, cosmetic | own irons, compensator | red dot, holographic, mini reflex, 3x; grip, light; compensator, flash hider, suppressor; sling |
| PD-9 Wasp | optic, muzzle, cosmetic | mini reflex, thread cap | red dot, holographic; compensator, suppressor; sling |
| M45 Tunnel | optic, muzzle | own irons, thread cap | red dot, holographic, mini reflex; compensator, suppressor |
| MG-60 Anvil | optic, muzzle, cosmetic | own irons, flash hider | red dot, holographic, mini reflex, 3x; brake; sling |
| L-36 Bulwark | optic, muzzle, cosmetic | holographic, flash hider | red dot, mini reflex, flip-up irons, 3x; compensator; sling |
| MR-10 Warden | optic, underbarrel, muzzle, cosmetic | 3x scope, brake | red dot, holographic, mini reflex, flip-up irons, 8x; grip, light; flash hider, suppressor; sling |
| DM-7 Ranger | optic, muzzle, cosmetic | own irons, thread cap | red dot, holographic, mini reflex, 3x, 8x; brake, suppressor; sling |
| HX-50 Breaker | none | 8x scope | none: a fixed configuration |
| AS-8 Riot | optic, underbarrel, cosmetic | own ghost-ring sights | red dot, holographic, mini reflex; light; sling |
| R-44 Magnum | optic | own notch and post | mini reflex |
| MP-18 Viper | optic, muzzle | own three-dot sights | mini reflex; suppressor (the short pistol one), thread cap |

- **Fixed magazines and stocks:** the new weapons' magazines and stocks are part of
  their design (a belt box, a drum, a revolver cylinder, a bullpup shell), so they
  offer no magazine or stock slot.
- **Not everything fits:** for example, no suppressor on the revolver, no 8x scope on
  the PDW, no grip on the belt-fed MG-60. `arsenal_test` checks a sample both ways.
- **Unchanged from Phase 16:** removing an attachment restores the default part, the
  host cleans every configuration (`AttachmentCatalog.clean_all`), first and third
  person are built from the same configuration, and nothing changes the weapon's
  statistics. `attachments_test` now builds every attachment on every one of the 19
  weapons it fits, at both levels of detail.

## 7. Sights (Phase 17)

- **Every new weapon aims with its sight:** its own iron sights (aperture, ghost ring,
  notch and post, three-dot), its default optic, or any compatible red dot,
  holographic, mini reflex, flip-up irons, 3x or 8x scope. The fitted optic picks the
  aiming profile (`AdsCatalog.profile_for`).
- **Centred, measured:** `ads_test` now aims every one of the 19 weapons with every
  optic it takes, plus its own sights, and measures how far the sight is from the
  screen's centre. The worst case is under 4 mm (the test's limit).
- **Interruptions:** `arsenal_test` aims each new weapon (scoped ones show the scope),
  switches away from a scoped MR-10, reloads an MP-18 while aimed, and dies with the
  HX-50 scoped, then respawns. The aimed view and the scope go at once each time.

## 8. Weapon selection screen

![The weapon selection screen](images/phase18/select_all.jpg)

**Single Player → Weapons → Choose weapons** opens it, over the whole menu.

- **Filters:** All weapons, Assault rifles, Submachine guns, Light machine guns,
  Marksman rifles, Sniper rifles, Shotguns, Pistols.
- **The list:** every weapon's name; your primary and sidearm are marked; locked ones
  show the level that unlocks them.
- **The selected weapon:**
  - a slowly swaying 3D preview, lit on its own stage, with your saved attachments;
  - its name, category and description;
  - eight statistics as bars with values: damage, fire rate, range, accuracy, control,
    mobility, magazine, reload;
  - its compatible attachments by slot.
- **Equip:** a pistol becomes the sidearm, anything else the primary. A locked weapon
  can't be equipped.
- **What uses the choice:** the menu's summary, the next match, LAN games and the
  training ground (which hands out the six original weapons on keys 1 to 6, then the
  chosen primary and sidearm). The choice is remembered with the match settings.
- **One model at a time:** only the weapon looked at is built for the preview; the
  previous one is freed.
- **Fits 1280×720:** checked by screenshot; it also fits larger screens.
- **Not the Phase 20 loadout menu:** attachments are listed here, not changed.

| Light machine guns | Pistols | Sniper rifles | The menu's new Weapons row |
|---|---|---|---|
| ![](images/phase18/select_lmg.jpg) | ![](images/phase18/select_pistol.jpg) | ![](images/phase18/select_sniper.jpg) | ![](images/phase18/select_menu_row.jpg) |

## 9. Multiplayer and bots

- **LAN protocol 6:** the hello and the lobby carry a `sidearm`, and weapon ids in
  snapshots index the larger weapon table. Builds from before Phase 18 are refused
  with the usual "different version" message instead of mixing arsenals.
- **The host decides:**
  - `clean_primary` accepts only a real primary;
  - `clean_sidearm` accepts only a real sidearm (the P9 otherwise);
  - attachments are cleaned as in Phase 16;
  - each player's unlocks stay their own computer's, as before.
- **Combat:** the new weapons fire through the host's authority (`game_authority.gd`)
  like the others. No combat code changed.
- **Late joiners:** `lan_attachments_test` has a client join late with the MG-60 and
  the MP-18. The host gives it exactly those, the lobby lists them, the other client
  sees it holding the MG-60, and both see the switch to the MP-18.
- **Bots:**
  - Bot weapons come in four sets of five (`skirmish.gd` `BOT_WEAPONS`), the same on
    both teams by place, so teams stay fair.
  - The first match of a session uses the original set; each later match uses the
    next set. That way every category (assault, SMG, LMG, marksman, sniper, shotgun)
    turns up with bots.
  - A bot's preferred distance now comes from its weapon's category: shotguns close
    in, SMGs keep mid range.
  - Bots hold their weapon's own third-person model.
  - `arsenal_test` plays two matches and checks all of this.
- **Third-person models load lazily:** a soldier builds a gun's third-person model
  only when it first holds it (Phase 16), so a match never builds the whole arsenal.

## 10. Progression and saves

- **Stable ids:** the new ids (`ar_bullpup` ... `pistol_viper`) are what saves and the
  network use. The six original ids are unchanged.
- **Unlocks, Phase 19:** each new weapon has an `unlock` field (`{}` for now), and
  `progression.json` has no entry for them, so they're all available.
  `Progression.unlock_level` and the selection screen already handle any level that
  Phase 19 adds.
- **Saves:** the save format is unchanged.
  - The match settings in `settings.cfg` gain an optional `sidearm` key. A file
    without it loads with the P9.
  - Unknown or misplaced weapon ids fall back to the AR-7 and the P9.
  - Profiles store attachments per weapon id, as in Phase 16: a new weapon's
    configuration saves and loads, and old configurations are untouched.
  - `arsenal_test` checks all of these, with its own profile and settings files.

## 11. Tests

### New: `tools/arsenal_test.gd` (CI), 57 checks

| Area | Checks |
|---|---|
| Data | category counts match the brief; 18 selectable; unique names; the original ids and statistics unchanged; every new weapon complete (statistics in range, sound, model, hands, third-person mesh, slots, unlock field); categories and loadouts |
| Models | first and third person build with all markers and a sight; triangle budget; third person lighter; plausible lengths |
| Attachments | defaults fit; every offered slot has a choice; misfits refused and fits accepted; a configuration with misfits cleaned; an aiming profile for every default sight |
| Host validation | primaries, sidearms and junk; the protocol bumped |
| Selection screen | opens from the menu; filters; the preview (one model at a time, freed); details and statistics; equipping a primary and a sidearm; locked refused; the menu, match settings and training ground take the choice |
| Play (each new weapon) | equips, fires one round a shot, reloads to full, won't fire empty; models only for weapons carried |
| Sights | each aims with its sight, scopes scope; switching, reloading and dying while aimed |
| Bots | real primaries, every category used, fair between teams, the right third-person model, the next set next match, the player's chosen primary and sidearm |
| Saves | old match settings, missing ids, a new weapon's attachments saved and loaded, the test's own files |

### Changed tests

- `attachments_test`, `ads_test`, `weapon_visuals_test`: their weapon lists are now
  `WeaponDesigns.IDS`, so all 19 weapons get every check. That raised the
  weapon-visuals checks from 96 to 265. The Phase 16 "starting set" count stays on
  the original six.
- `lan_attachments_test`: client B brings the MG-60 and MP-18 (four new checks). The
  comparison of what each client sees now expects only the carried weapons'
  configurations, which is what the protocol sends (Phase 16); before, every player
  carried the rifle.
- `progress_test`: locked weapons are counted in the new screen.
- `tools/lan_sync_client.gd`: `--weapons=primary,sidearm`.
- `tools/attachment_shots.gd`: `--weapons=`, `--defaults-only`, and the `select`
  screenshots.
- `tools/weapon_bench.gd`: `--weapons=`.

### Results

All 27 suites, one at a time, on the final code (single player with `--fixed-fps
60`, LAN in real time, as CI):

| Suite | Checks | | Suite | Checks |
|---|---|---|---|---|
| smoke | 100 | | weapon visuals | 265 |
| bot | 39 | | attachments | 90 |
| match | 44 | | ADS | 60 |
| weapons | 41 | | **arsenal (new)** | 57 |
| progress | 33 | | audio | 34 |
| profile store | 50 | | LAN | 105 |
| authority | 69 | | LAN process | 15 |
| results | 69 | | LAN sync | 75 |
| environment | 41 | | LAN combat | 77 |
| UI | 43 | | LAN bots | 58 |
| net sync unit | 18 | | LAN attachments | 28 |
| maps and modes | 109 | | LAN results | 53 |
| release | 31 | | LAN stability | 60 |
| | | | LAN modes | 30 |

- **All passed:** no `FAIL`, `SCRIPT ERROR` or `Parse Error` lines.
- **During the work, the tests found:**
  - the attachments test's Phase 16 count needed to stay on the original six;
  - the LAN attachments comparison assumed everyone carries the rifle;
  - the progress test still read the old weapon row (a script error, fixed);
  - the pump and bolt sounds were hard-coded to two weapons (now the `cycle` field).
- **Automated vs manual:**
  - everything above is automated, headless;
  - the screenshots in sections 4 and 8 were taken with the real renderer (Mesa
    software) and inspected by eye;
  - a browser session was driven in Chromium (section 13);
  - no physical LAN test between two Windows PCs was possible here.

## 12. Performance

Before (`main` at `aa8c290`) and after, on the same machine, back to back. It has no
GPU (Mesa's software renderer, 4 CPU threads): frame times are slow and vary ±10–15%
between runs. Measured results only; nothing here is estimated.

### First person (`tools/weapon_bench.gd`, training ground, 1280×720, High)

The original six, before → after:

| Case | Draw calls / primitives | Frame ms |
|---|---|---|
| AR-7 hip / aimed | 327 / 7,802 → same; 291 / 7,226 → same | 153.0 → 153.2; 169.0 → 168.8 |
| K5 hip / aimed | 325 / 6,371 → same | 149.3 → 149.1; 156.1 → 161.1 |
| M12 hip / aimed | 324 / 5,944 → same | 147.4 → 144.2; 157.2 → 164.4 |
| SR-9 hip / scoped | 324 / 7,416 → same; 183 / 2,793 → 183 / 2,794 | 148.1 → 153.1; 136.4 → 135.4 |
| P9 hip / aimed | 318 / 5,131 → 318 / 5,132 | 141.0 → 134.2; 155.1 → 151.0 |
| RL-4 hip / aimed | 320 / 5,774 → same | 162.6 → 152.3; 183.5 → 166.4 |
| Continuous fire (K5, 180 frames) | 130 / 4,027 → 131 / 4,038 | 93.4 → 91.1 |
| Switching, 12 changes | | 109.2 → 102.6 |
| Reload (AR-7) | | 133.0 → 125.2 |
| Video memory | | 329.5 → 330.7 MB |
| Building the six with arms (cold / cached) | | 46.9 → 56.1 ms / 3.8 → 5.7 ms |

The new thirteen (after only; 60 frames each):

| Weapon | Hip: frame ms, draw calls, primitives | Aimed |
|---|---|---|
| BX-3 Bullpup | 153.8, 324, 6,704 | 164.5, 296, 6,244 |
| FR-17 Battle Rifle | 151.1, 325, 6,484 | 170.4, 286, 5,800 |
| T-41 Raider | 143.6, 321, 5,836 | 162.1, 289, 5,328 |
| PD-9 Wasp | 153.9, 325, 5,738 | 162.8, 313, 5,542 |
| M45 Tunnel | 150.1, 318, 5,723 | 164.7, 306, 5,562 |
| MG-60 Anvil | 152.7, 319, 6,416 | 165.6, 286, 5,932 |
| L-36 Bulwark | 148.2, 323, 7,432 | 160.2, 288, 6,888 |
| MR-10 Warden | 154.1, 327, 7,818 | 139.8 (scoped), 245, 3,688 |
| DM-7 Ranger | 145.0, 321, 6,232 | 165.7, 265, 5,344 |
| HX-50 Breaker | 153.0, 321, 7,544 | 138.9 (scoped), 182, 2,943 |
| AS-8 Riot | 145.4, 319, 6,168 | 162.7, 309, 5,996 |
| R-44 Magnum | 139.7, 317, 5,160 | 149.8, 307, 5,060 |
| MP-18 Viper | 137.4, 318, 5,136 | 148.6, 308, 5,036 |
| Switching through all 13, twice (26 changes) | 106.6 average | |
| Building all 13 with arms (cold / cached) | 94.0 / 7.2 ms | |

- **The original six are unchanged:** the same draw calls and primitives. Their frame
  times moved by −10% to +5%, which is this machine's noise.
- **The new weapons cost the same as the old ones:** 137–154 ms from the hip against
  141–163 ms for the original six, with draw calls and primitives in the same range.
- **Video memory:** +1.2 MB.

### CPU and memory (`tools/perf_bench.gd`, headless, the player and 9 bots, 8 s each, 8 menu cycles)

| | Before | After |
|---|---|---|
| Frame time per map and mode (9 cases) | 1.27–2.02 ms | 1.30–2.44 ms |
| Bot decision time | 7.2–19.7 ms/s | 7.8–23.3 ms/s |
| Static memory in a match | 244.1–489.3 MB | 248.8–493.1 MB (+1.5 to +4.6) |
| Static memory at the menu | 244.0–489.4 MB | 248.8–494.2 MB (+4.8) |
| Nodes at the menu | 1,701–2,385 | 1,740–2,422 (+37: the selection screen) |
| Leaks over 8 matches | orphan nodes +0 | orphan nodes +0 |

- **Frame time:** six of nine cases are equal or lower after. Woodland domination is
  higher (2.02 → 2.44 ms), and its bot time too (19.7 → 23.3 ms/s). Bots there now
  carry the second weapon set (LMGs and marksman rifles: longer fights). That case
  varies most between runs in earlier phases as well; it wasn't re-run.
- **Memory:** the larger weapon table, the selection screen (built once in the menu)
  and the new weapons' cached meshes, once they're used.
- **One model at a time:** the screen builds only the weapon looked at and frees the
  previous one (`arsenal_test`). A soldier builds only the weapons it carries (first
  person: its loadout; third person: on first use).

### Packages

| | Before | After |
|---|---|---|
| Windows `IronLine.pck` | 397,473,872 bytes | 397,523,504 bytes (+48 KB) |
| Browser `index.pck` | 66,971,712 bytes | 67,021,344 bytes (+48 KB) |
| `IronLine.exe`, `index.wasm` | unchanged | unchanged |

The new weapons are code, so they add scripts and resources only: no textures, meshes
or sounds.

### Not measured

- Frame times on a real GPU, in Windows or a browser.
- A full LAN match with 12 soldiers on real hardware; the LAN tests ran three game
  processes on one machine.
- Loading the selection screen on real hardware. Here it opens within a frame or two
  in the tests; building a preview model takes milliseconds (about 7 ms for all 13
  when cached).

## 13. Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck`. Not run on Windows here.
- **Browser:** exported, packaged as CI does (gzipped wasm, the pack in 20 MB parts),
  served locally and played in Chromium (software WebGL):
  - reached the menu in 32 s, after downloading 73.2 MB;
  - opened the weapon selection screen: the 3D preview renders, and a new weapon (the
    FR-17) was equipped;
  - started a match carrying it (the HUD showed the FR-17 with its 20-round magazine,
    held by the arms);
  - the choice was remembered after a reload;
  - no errors in the console.
  - Browser memory was 1,167 MB at the menu and 2,330 MB in the match, against 1,161
    and 2,070 MB in Phase 17. The match figure varies with what's on screen.
- **Browser fix:** that session showed a missing-glyph box where the list marked the
  equipped weapon (a "●" the browser font lacks). It now says "· PRIMARY" or
  "· SIDEARM" in plain text.
- **Launcher:** unchanged, not rebuilt.

## 14. Asset sources and licences

| Asset | Source | Licence |
|---|---|---|
| Thirteen weapon models, the Combat Scope 3x | made in code for Iron Line (`arsenal_designs.gd`, `attachment_designs.gd`) | the project's own |
| Materials and detail texture | unchanged from Phase 15 (Poly Haven "Blue Metal Plate", CC0) | CC0 1.0 |
| Gunshots and handling sounds | unchanged from Phase 11 (pitched per weapon) | CC0 (see `CREDITS.md`) |
| Soldier model (third person) | Quaternius, unchanged | CC0 1.0 |

No new third-party assets, nothing paid, nothing downloaded. `CREDITS.md` needs no
change.

## 15. Missing assets and limitations

- **Sounds:** there are no new recorded sounds. Each new weapon reuses its family's
  gunshot at its own pitch. A real recording per weapon, especially the belt-fed
  MG-60, the revolver and the .50-style HX-50, would be the biggest audio
  improvement. Distinct reload sounds per weapon are also missing (the shared reload
  sound plays).
- **No per-weapon reload animation:** reloads are the shared procedural dip, as for
  the original six. A drum swap, a belt reload or a revolver's cylinder aren't shown.
- **Third-person poses:** the soldier model has six gun poses. New weapons borrow
  their family's (the LMGs and marksman rifles use the rifle pose; the bullpup is held
  like a rifle, so its grip sits further forward than a real bullpup's).
- **Statistics are not playtested:** they were set on paper (roles, time to kill
  against the AR-7). Balance needs real matches, ideally with players.
- **Bots don't choose:** they get the next set of five each match; they don't pick a
  weapon for the map or the mode.
- **The training ground:** keys 1 to 6 are the original six. The chosen primary and
  sidearm come after them, on the mouse wheel.
- **Not measured on real hardware:** no GPU here; frame times are from Mesa's
  software renderer (section 12).
- **Visual checks:** screenshots of every new weapon from the hip, aimed and in third
  person were inspected (section 4). Nobody has played them on a Windows PC yet.

## 16. Manual testing still to do

- On Windows (High and Ultra): every new weapon from the hip, aimed, reloading,
  sprinting; the selection screen with a mouse; frame times on a real GPU.
- In the browser: the selection screen's preview, a match with the new weapons.
- Real LAN with two Windows PCs: one player with an LMG, one with a marksman rifle
  and the revolver; a late joiner; bots on the second match (new weapon set).
- Balance: a few matches with each category.

## 17. Recommendations for Phase 19 (weapon unlocks)

- **Where unlocks go:** add `weapon` entries to `data/progression.json` for the new
  ids. `Progression.unlock_level`, the menu, the LAN lobby (each computer's own
  unlocks) and the selection screen already respect them.
- **What a pending unlock should show:** the weapon's `unlock` field can carry extra
  conditions, such as kills with a category, if Phase 19 wants more than levels. The
  screen shows a level only.
- **Keep starter weapons per category:** one assault rifle, one SMG and one pistol
  open at level 1, so a new player still has a choice.
- **Bots shouldn't depend on unlocks:** they use their weapon sets regardless.
- **Feedback:** use the results screen's promotion line for "new weapon unlocked", and
  mark new weapons in the selection screen.
- **Recordings:** if sound recordings for the new weapons become available, set each
  weapon's `sound` to its own family in `sfx.gd` and drop its `sound_pitch`.
