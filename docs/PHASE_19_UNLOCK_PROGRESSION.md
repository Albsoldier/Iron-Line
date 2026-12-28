# Phase 19: weapon and attachment unlock progression

Branch `claude/phase-19-unlock-progression`, from `main` at `023d199` (Phase 18 merged).
Version unchanged (0.2.0). Nothing published, deployed or bought.

Offline progression for players and weapons:

- 50 player levels, earned from real match events;
- 20 mastery levels per weapon;
- weapons unlock by player level, attachments by weapon mastery (and some by level);
- a once-only award at the end of each match;
- notices during the match and a full breakdown at the end.

Everything stays on the player's computer. The LAN host counts what happened; each
computer works out its own XP.

## Your decisions (asked during this phase)

| Question | Decision |
|---|---|
| XP scale | The brief's values: kill 100, assist 50, objective 150, completion 250, victory 500 (draw 250, loss 0), headshot +50. A 50-level curve. Existing profiles converted once, keeping their level. |
| Starter weapons | One per category at level 1: AR-7, K5, M12, SR-9, P9 (as today), plus the L-36 Bulwark (LMG) and DM-7 Ranger (marksman). |
| The unused `server/` | It now reads a frozen copy of the old rules (`server/src/progression_rules.json`; one import line changed). Its tests pass unchanged; the game owns `game/data/progression.json`. |

## 1. Summary

| Part | Where |
|---|---|
| Rules: XP per event, 50 levels, ranks, weapon unlocks, mastery levels, weapon XP, limits, migration table | `game/data/progression.json` |
| Rule functions: breakdowns, level and mastery tables, conversion of old totals | `game/scripts/progression.gd` |
| What is unlocked (weapons, attachments, filtering, requirements in words) | `game/scripts/unlocks.gd` (new) |
| Attachment unlock requirements | `unlock_requirement` in each `game/resources/attachments/*.tres` (documented in `attachment_def.gd`) |
| Match events: kills by the weapon that dealt them, assists, captures, weapons fired | `game/scripts/skirmish.gd`; `game_authority.gd` (`damage_source`), `explosives.gd`, `rocket.gd`, `grenade.gd` |
| Awarding once, weapon progress, unlock lists | `game/scripts/profile.gd` (`apply_match`, `weapons`, `processed`, `refresh_unlocks`) |
| Save format version 4 and conversion from version 3 | `game/scripts/profile_store.gd` |
| Locked items never reach a match | `main.gd` (loadout, `usable_attachments`), `lan_menu.gd`, `lan_lobby.gd` (host checks) |
| LAN: the host sends counts; clients wear what the host accepted | `net_combat.gd`, `net_match_view.gd`, `net_match.gd`, `lan_lobby.gd` (protocol 7) |
| In-match notices | `progress_preview.gd` (new), `ui_hud_notices.gd` (new), `hud.gd`, `main.gd` |
| Results screen | `results_screen.gd` |
| Weapon selection screen | `ui_weapon_select.gd` |
| Development tools (test profiles only) | `scripts/dev/progression_dev.gd`, `scripts/dev/progression_panel.gd`, `tools/progression_dev.gd` (all new) |
| Tests | `tools/progression_test.gd` (new, CI) and updates to the results, progress, profile store, arsenal, LAN attachments and LAN results tests |

## 2. Player XP

All values live in `progression.json` (`xp`); nothing is hard-coded in gameplay
scripts.

| Event | XP | Rule |
|---|---|---|
| Elimination | 100 | the soldier who dealt the killing damage |
| Headshot bonus | +50 | the killing hit was to the head |
| Assist | 50 | damaged the victim in the 10 s (`assist_window`) before someone else killed it; not the killer, not a teammate; once per death |
| Objective | 150 | alive inside a domination zone when it is captured for your team |
| Match completion | 250 | the match reached its end |
| Victory / draw / defeat | 500 / 250 / 0 | |
| Bot difficulty | ×0.5 / ×1 / ×1.5 / ×2 | Easy / Normal / Hard / Nightmare, on the total |

- **Only from legitimate events:** every count comes from the gameplay authority's own
  events (`damage_applied`, `soldier_died`, the domination zones), never from a
  client.
- **Never negative, capped:** counts are clamped to the limits (150 kills, 150
  assists, 60 objectives, 8 weapons a match) and XP never goes below zero or above
  the top.
- **No duplicates:** a match id is refused once counted. Ids are kept in `processed`
  (the last 200), so a match that has left the 20-match history is still refused.
- **Interrupted matches:** leaving before the end (single player, LAN client or host)
  earns nothing; a LAN match left early still counts as abandoned, as before.
- **Practice:** the training ground earns nothing.
- **Victory and defeat:** both earn completion and their events; the result adds 500,
  250 or 0.
- **Example:** a Normal win with 3 kills, one a headshot: 300 + 50 + 250 + 500 = 1,100
  XP.

## 3. Player levels

50 levels. The XP to the next level starts at 1,500 and grows by 300 each level, so
level 50 is at 426,300 XP. A player at Normal who earns about 1,500 XP a match reaches
level 10 after about 25 matches and level 50 after about 280. Several levels can come
from one match (tested). `Progression.level_table()` gives every level's required and
cumulative XP and its rewards.

Ranks still group the levels. Three were added above Colonel: Brigadier (25), Major
General (35) and General (45).

<details><summary>All 50 levels</summary>

| Level | XP from the previous level | Cumulative XP | Rank | Rewards |
|---|---|---|---|---|
| 1 | 0 | 0 | Recruit | AR-7 Carbine, K5 Compact, M12 Breacher, SR-9 Longbow, P9 Sidearm, L-36 Bulwark, DM-7 Ranger, Woodland sleeves |
| 2 | 1,500 | 1,500 |  |  |
| 3 | 1,800 | 3,300 | Private | T-41 Raider |
| 4 | 2,100 | 5,400 |  | Desert sleeves |
| 5 | 2,400 | 7,800 | Corporal | MP-18 Viper |
| 6 | 2,700 | 10,500 |  |  |
| 7 | 3,000 | 13,500 | Sergeant | PD-9 Wasp, Urban sleeves |
| 8 | 3,300 | 16,800 |  |  |
| 9 | 3,600 | 20,400 |  | BX-3 Bullpup |
| 10 | 3,900 | 24,300 | Lieutenant | Night sleeves |
| 11 | 4,200 | 28,500 |  |  |
| 12 | 4,500 | 33,000 |  | AS-8 Riot |
| 13 | 4,800 | 37,800 | Captain |  |
| 14 | 5,100 | 42,900 |  |  |
| 15 | 5,400 | 48,300 |  | MG-60 Anvil |
| 16 | 5,700 | 54,000 | Major |  |
| 17 | 6,000 | 60,000 |  |  |
| 18 | 6,300 | 66,300 |  | R-44 Magnum |
| 19 | 6,600 | 72,900 | Colonel |  |
| 20 | 6,900 | 79,800 |  |  |
| 21 | 7,200 | 87,000 |  | MR-10 Warden |
| 22 | 7,500 | 94,500 |  |  |
| 23 | 7,800 | 102,300 |  |  |
| 24 | 8,100 | 110,400 |  | M45 Tunnel |
| 25 | 8,400 | 118,800 | Brigadier |  |
| 26 | 8,700 | 127,500 |  |  |
| 27 | 9,000 | 136,500 |  |  |
| 28 | 9,300 | 145,800 |  | FR-17 Battle Rifle |
| 29 | 9,600 | 155,400 |  |  |
| 30 | 9,900 | 165,300 |  |  |
| 31 | 10,200 | 175,500 |  |  |
| 32 | 10,500 | 186,000 |  |  |
| 33 | 10,800 | 196,800 |  | HX-50 Breaker |
| 34 | 11,100 | 207,900 |  |  |
| 35 | 11,400 | 219,300 | Major General |  |
| 36 | 11,700 | 231,000 |  |  |
| 37 | 12,000 | 243,000 |  |  |
| 38 | 12,300 | 255,300 |  |  |
| 39 | 12,600 | 267,900 |  |  |
| 40 | 12,900 | 280,800 |  |  |
| 41 | 13,200 | 294,000 |  |  |
| 42 | 13,500 | 307,500 |  |  |
| 43 | 13,800 | 321,300 |  |  |
| 44 | 14,100 | 335,400 |  |  |
| 45 | 14,400 | 349,800 | General |  |
| 46 | 14,700 | 364,500 |  |  |
| 47 | 15,000 | 379,500 |  |  |
| 48 | 15,300 | 394,800 |  |  |
| 49 | 15,600 | 410,400 |  |  |
| 50 | 15,900 | 426,300 |  |  |

</details>

## 4. Weapon mastery

Each weapon has its own XP and 20 mastery levels (300 XP for level 2, then 150 more
each level; mastery 20 at 31,350 XP). Weapon XP goes only to the weapon an event
belongs to:

| Event | Weapon XP | Which weapon |
|---|---|---|
| Elimination | 100 | the weapon that dealt the killing damage (a rocket counts for the RL-4; grenades for none) |
| Headshot | +50 | the same |
| Assist | 50 | the weapon the player last damaged the victim with |
| Objective | 100 | the weapon in hand at the capture |
| Used in a completed match | 100 | each weapon fired at least once |

The bot difficulty multiplies it, as player XP. Saved per weapon:

- XP;
- kills, headshots, assists, objectives;
- matches used;
- highest mastery level reached.

<details><summary>Mastery levels</summary>

| Mastery | XP from the previous | Cumulative |
|---|---|---|
| 1 | 0 | 0 |
| 2 | 300 | 300 |
| 3 | 450 | 750 |
| 4 | 600 | 1,350 |
| 5 | 750 | 2,100 |
| 6 | 900 | 3,000 |
| 7 | 1,050 | 4,050 |
| 8 | 1,200 | 5,250 |
| 9 | 1,350 | 6,600 |
| 10 | 1,500 | 8,100 |
| 11 | 1,650 | 9,750 |
| 12 | 1,800 | 11,550 |
| 13 | 1,950 | 13,500 |
| 14 | 2,100 | 15,600 |
| 15 | 2,250 | 17,850 |
| 16 | 2,400 | 20,250 |
| 17 | 2,550 | 22,800 |
| 18 | 2,700 | 25,500 |
| 19 | 2,850 | 28,350 |
| 20 | 3,000 | 31,350 |

</details>

## 5. Weapon unlocks

Each weapon has a stable id and an entry in `progression.json` with its level, name,
description and whether it's a starter. A starter is a default, available from the
first match.

| Weapon | Category | Level | Starter |
|---|---|---|---|
| AR-7 Carbine (`rifle`) | assault | 1 | yes |
| K5 Compact (`smg`) | smg | 1 | yes |
| M12 Breacher (`shotgun`) | shotgun | 1 | yes |
| SR-9 Longbow (`sniper`) | sniper | 1 | yes |
| P9 Sidearm (`pistol`) | pistol | 1 | yes |
| L-36 Bulwark (`lmg_bulwark`) | lmg | 1 | yes |
| DM-7 Ranger (`dmr_ranger`) | dmr | 1 | yes |
| T-41 Raider (`ar_raider`) | assault | 3 |  |
| MP-18 Viper (`pistol_viper`) | pistol | 5 |  |
| PD-9 Wasp (`smg_wasp`) | smg | 7 |  |
| BX-3 Bullpup (`ar_bullpup`) | assault | 9 |  |
| AS-8 Riot (`shotgun_riot`) | shotgun | 12 |  |
| MG-60 Anvil (`lmg_anvil`) | lmg | 15 |  |
| R-44 Magnum (`pistol_magnum`) | pistol | 18 |  |
| MR-10 Warden (`dmr_warden`) | dmr | 21 |  |
| M45 Tunnel (`smg_tunnel`) | smg | 24 |  |
| FR-17 Battle Rifle (`ar_battle`) | assault | 28 |  |
| HX-50 Breaker (`sniper_breaker`) | sniper | 33 |  |

- **Locked weapons can't be used:** they can't be equipped in the selection screen,
  aren't taken into a match (the AR-7 or P9 instead), and are refused by the LAN host.
- **Existing saves:** no id was removed or renamed. A remembered choice that is now
  locked falls back to a starter until it unlocks.
- **Unlocked earlier:** the K5 (level 2 before), M12 (3) and SR-9 (5) are now
  starters.
- **Locked again:** the Phase 18 weapons were all open for testing; most now unlock by
  level.
- **The launcher:** a map pickup, never a loadout weapon.

## 6. Attachment unlocks

Each attachment's own resource says when it can be fitted (`unlock_requirement`):

- `{"default": true}`;
- `{"mastery": n}`: the weapon it goes on has reached mastery level n;
- `{"level": n}`: the player has reached level n;
- both level and mastery together;
- `{"challenge": "id"}`, ready for future challenges: there are none yet, so such an
  attachment stays locked;
- `{"by_category": {...}}` to change the rule for a weapon category.

A weapon's own default parts are always available on it. **Unlocked is separate from
compatible:** an unlocked attachment still goes only on the weapons it fits.
`Unlocks.can_fit` checks both; `arsenal_test` and `progression_test` check examples
both ways.

| Attachment | Category | Requirement |
|---|---|---|
| Flash Hider (`birdcage`) | muzzle | `{"mastery": 6}` |
| Muzzle Brake (`brake`) | muzzle | `{"mastery": 11}` |
| Carbine Stock (`carbine_stock`) | stock | `{"default": true}` |
| Chassis Stock (`chassis_stock`) | stock | `{"default": true}` |
| Choke (`choke`) | muzzle | `{"default": true}` |
| Compensator (`compensator`) | muzzle | `{"mastery": 10}` |
| Fixed Stock (`fixed_stock`) | stock | `{"default": true}` |
| Folding Sight (`folding_sight`) | optic | `{"default": true}` |
| Folding Stock (`folding_stock`) | stock | `{"default": true}` |
| Holographic Sight (`holo`) | optic | `{"mastery": 5}` |
| Flip-up Iron Sights (`iron_sights`) | optic | `{"default": true}` |
| 30-Round Magazine (`mag_30`) | magazine | `{"default": true}` |
| Box Magazine (`mag_box`) | magazine | `{"default": true}` |
| Extended Magazine (`mag_extended`) | magazine | `{"mastery": 8}` |
| Pistol Magazine (`mag_pistol`) | magazine | `{"default": true}` |
| Polymer Magazine (`mag_polymer`) | magazine | `{"mastery": 7}` |
| SMG Magazine (`mag_smg`) | magazine | `{"default": true}` |
| Precision Stock (`precision_stock`) | stock | `{"mastery": 12}` |
| Tube Red Dot (`red_dot`) | optic | `{"mastery": 2}` |
| Mini Reflex (`reflex_mini`) | optic | `{"mastery": 2}` |
| Combat Scope 3x (`scope_3x`) | optic | `{"by_category": {"dmr": {"mastery": 5}}, "mastery": 15}` |
| 8x Scope (`scope_8x`) | optic | `{"mastery": 15}` |
| Shell Carrier (`shell_carrier`) | cosmetic | `{"mastery": 20}` |
| Skeleton Stock (`skeleton_stock`) | stock | `{"mastery": 9}` |
| Sling Mount (`sling_mount`) | cosmetic | `{"mastery": 20}` |
| Suppressor (`suppressor`) | muzzle | `{"by_category": {"pistol": {"mastery": 8}, "sniper": {"mastery": 10}}, "level": 10, "mastery": 13}` |
| Tactical Light (`tac_light`) | underbarrel | `{"mastery": 4}` |
| Thread Protector (`thread_cap`) | muzzle | `{"mastery": 6}` |
| Vertical Grip (`vertical_grip`) | underbarrel | `{"mastery": 3}` |


This follows the brief's example ladder: red dot at mastery 2, grip 3, holographic 5,
alternate magazines 7–8, a muzzle accessory 10, magnified optics 15, the mastery
cosmetic (sling mount) 20.

Adjusted per category:

- the suppressor needs mastery 8 on pistols and 10 on sniper rifles, and elsewhere
  level 10 plus mastery 13;
- the 3x scope unlocks at mastery 5 on marksman rifles (15 elsewhere).

No attachment changes any statistic (Phase 16 rule, unchanged).

### Locked parts in saved configurations

- **Kept in the save:** configurations saved before Phase 19, when everything was open,
  may hold parts that are now locked. They stay in the save.
- **Not worn until unlocked:** `profile.usable_attachments()` leaves them out, and
  they appear once unlocked (tested).

## 7. Notices during the match

- **When:** a kill, an assist or a capture that passes a level or a weapon's mastery
  level, or unlocks a weapon or an attachment, queues a notice. Mastery 20 adds a
  "Mastery reward" notice.
- **Where:** below the score bar, in the HUD's panel style, one at a time for 2.6 s.
- **No overlap:** the rest wait in a queue of up to 12.
- **A preview only:** `progress_preview.gd` works it out from the events so far.
  Nothing is saved until the end of the match, which adds completion and the result.
- **Where it runs:** in single player and on the LAN host. LAN clients see the full
  summary on their results screen.

![A notice in a match](images/phase19/notice.jpg)

## 8. Results screen

The results screen now shows:

- every XP item: eliminations, headshot bonus, assists, objectives, match completion,
  and victory, draw or result;
- the difficulty multiplier;
- the total, and LEVEL UP (×n for several levels);
- the rank bar, plus the player's level with its own bar;
- each weapon used, with its XP, its mastery (before → after) and a progress bar;
- what was unlocked: weapons, attachments by weapon, sleeves.

Processed once: showing it again, or a result arriving twice, awards nothing (tested in
single player and over LAN).

![Results](images/phase19/results.jpg)

## 9. Weapon selection screen

- **The list:** a locked weapon shows "LOCKED (Lv n)" and can't be equipped; an
  unlocked one shows its mastery (M4).
- **The selected weapon:** its mastery and XP to the next level, with a bar, or for a
  locked weapon the level that unlocks it and the player's level.
- **Attachments:** by slot, unlocked ones by name, then the locked ones with what
  unlocks each. The list scrolls in a fixed space, so the buttons stay on screen at
  1280×720.
- **Not the Phase 20 editor:** attachments are still only listed here.

| An unlocked weapon | A locked weapon |
|---|---|
| ![](images/phase19/select_rifle.jpg) | ![](images/phase19/select_locked.jpg) |

## 10. Saves and migration

Profile format **version 4**:

- **New keys:** `weapons` (per-weapon progress), `unlocks` (the unlocked weapons and
  attachments as of the last save, worked out again on reading), `processed` (match ids
  counted) and `progress.schema`;
- **New totals:** `assists` and `objectives` in `stats`.

Everything else is as in version 3.

**From version 3** (Phase 7 to 18):

- **XP:** the total moves onto the 50-level table at the same level and the same
  fraction of the way to the next. XP past the old top (level 20) counts as progress
  towards level 21, never a whole level: nobody gains or loses a level from the
  conversion.
- **Kept as they were:** statistics, name, sleeves, attachment configurations, the
  history and settings.
- **History:** its matches count as processed.
- **Weapon progress:** starts empty.
- **The original file:** kept as `profile.v3.json`.

Versions 1 and 2 go through the earlier steps and then this one.

**Damaged progression:**

- **Whole key unreadable** (for example `weapons` isn't a dictionary): weapon progress
  is reset, the rest of the profile kept, and the player told.
- **Bad values** are put in range, and unknown weapon ids dropped.
- **Unchanged from before:** the `.tmp` / `.bak` / daily backup handling, and a newer
  version's file stays read-only.

**Writes:** once at the end of a match (as before), never during it; the notices don't
write.

## 11. Multiplayer (LAN)

Protocol **7**.

- **What players state:** each player states its level and mastery levels in its hello
  (`my_progress`).
- **The host checks what each player brings** against that statement
  (`allowed_loadout`): a locked primary becomes the AR-7, a locked sidearm the P9, and
  locked attachments are dropped. The host's own entry goes through the same check.
  Compatibility is checked first, as in Phase 16.
- **Clients follow the host:** a client wears the configuration the host accepted for
  its own soldier, so every screen agrees.
- **Rewards:** at the end the host sends each human's counts (assists, objectives, and
  per weapon: kills, headshots, assists, objectives, used) with the result. Each
  computer turns them into XP and weapon XP with the same rules, once per match id.
  Clients never count events themselves; bots get nothing.
- **Duplicates:** a resent result, a reconnection, or a match left and joined again
  can't count twice. Match ids are processed once and a match left early is
  abandoned.

**Limitation of local progression in a peer-hosted game:** each player's progression
lives on their own computer, so the host can't verify it. A modified client can state
any level or mastery, and the host can only keep it in range and make the loadout match
it. This is inherent to offline-first LAN play with no accounts or server. It affects
what a player may use, not what anyone else earns, and every player's XP still comes
only from the host's counts.

## 12. Development tools

Development builds only: debug builds, or `-- --iron-line-dev`. Every action works only
on an isolated test profile and refuses the player's own `user://profile.json`.

- **In the game:** start with `-- --iron-line-dev --iron-line-dev-profile` (the game
  then uses `user://dev_profile.json`). F9 in the menu or on the training ground opens
  the panel: +1,000 XP, level +1, level 50, mastery +1 for the weapon in hand, all
  mastery 20, unlock everything, reset, simulate a win, and an inspect view.
- **Headless:** run this:

  ```bash
  godot --headless --path game --script res://tools/progression_dev.gd -- --profile=user://dev_profile.json --reset --grant-xp=5000 --set-level=12 --set-mastery=rifle:10 --unlock-all --simulate=kills:12,assists:4,result:win,weapon:rifle --inspect
  ```

  Steps run in order; it refuses `user://profile.json`.

## 13. Tests

### New: `tools/progression_test.gd` (CI), 82 checks

| Area | Checks |
|---|---|
| Player XP and levels | at least 50 levels, the curve, rewards per level, one match to level 2, several levels from one match, the top, never negative |
| Weapon XP and mastery | the formula, the difficulty multiplier, only the weapon of each event, kills and matches per weapon, carried across matches, junk ignored |
| Weapon unlocks | a starter in every category, an entry with a description for every weapon, default flags, exact levels, the launcher excluded |
| Attachment unlocks | default parts, mastery, level and mastery together, category overrides, unknown ids, unlocked but incompatible refused, filtering, every category covered, the example ladder |
| Duplicates | refused after leaving the 20-match history; attachment unlocks reported |
| Saves | save and load of weapon progress, assists, processed ids, attachments, the schema version; a version 3 profile keeps its level, statistics, name, sleeves and attachments, its matches count as processed, the original is kept, converted once; damaged weapon progress reset with a notice; bad values put in range |
| LAN host validation | stated progression kept in range; locked weapons and attachments refused; unlocked ones accepted; protocol 7 |
| Development tools | refuse the player's own profile; level, mastery, unlock all, simulate, inspect, reset on a test profile |
| In the game: rejection | locked weapons and attachments never reach a match; the saved configuration untouched; worn once unlocked |
| In the game: a real match | damage and kills through the authority: kills to the weapon that dealt them, a headshot, an assist (and not for the killer), the exact XP (1,050), weapon XP per weapon, the results screen (level, weapons, breakdown), saved, recording again awards nothing |
| In the game: domination | a capture credits the player in the zone and the weapon in hand; not the other team; not outside the zone |
| No XP | a match left early, the training ground; no web requests anywhere |
| Notices | a level, a mastery level and an attachment announced once each; the HUD shows one and queues the rest |

### Updated tests

These suites had the Phase 7 numbers built in; they now use the Phase 19 values
(computed from the rules where possible):

- `results_test` (73 checks): XP values, the breakdown text, eleven ranks, LAN counts
  instead of a sent XP figure.
- `progress_test` (33): 50 levels, the new starters, the T-41 at level 3, eleven
  locked weapons in the selection screen.
- `profile_store_test` (50): version 4; old files keep their level through both
  conversions.
- `ui_test` (43): the menu's rank line.
- `arsenal_test` (57): a level 20 test profile, because weapons now unlock.
- `lan_results_test` (55): the new XP values. The host sends A's two kills with its
  weapon, A's computer turns them into weapon XP, and a resent result counts nothing,
  weapon XP included.
- `lan_attachments_test` (29): the host and A have full progression; B states less
  than it has and sends a locked attachment, which the host refuses. Each client wears
  what the host accepted.
- `lan_sync_client.gd`: `--progress=`, `--claim=` (a stated progression with
  unfiltered attachments) and weapon XP in its report.

### Results

All 28 game suites, one at a time on the final code (single player with `--fixed-fps
60`, LAN in real time, as CI), and the server's tests:

| Suite | Checks | | Suite | Checks |
|---|---|---|---|---|
| smoke | 100 | | weapon visuals | 265 |
| bot | 39 | | attachments | 90 |
| match | 44 | | ADS | 60 |
| weapons | 41 | | arsenal | 57 |
| progress | 33 | | **progression (new)** | 82 |
| profile store | 50 | | audio | 34 |
| authority | 69 | | LAN | 105 |
| results | 73 | | LAN process | 15 |
| environment | 41 | | LAN sync | 75 |
| UI | 43 | | LAN combat | 77 |
| net sync unit | 18 | | LAN bots | 58 |
| maps and modes | 109 | | LAN attachments | 29 |
| release | 31 | | LAN results | 55 |
| server (`npm test`) | 12 | | LAN stability | 60 |
| | | | LAN modes | 30 |

- **All passed.** The UI suite was fixed after the full run (its rank line) and
  passed when rerun.
- **What testing found:**
  - a client's own player wore its local configuration instead of the host's (fixed in
    `net_match.gd`);
  - the map's launcher counted as an unlocked loadout weapon (fixed);
  - the attachment list could push the selection screen's buttons off a 1280×720
    screen (now it scrolls).
- **Automated vs manual:**
  - all of the above is automated and headless;
  - the screenshots were taken with the real renderer (Mesa software) and inspected;
  - a browser session was driven in Chromium;
  - no Windows or physical LAN testing was possible here.

## 14. Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck` (397,564,864 bytes, +41 KB from Phase 18). Not run on
  Windows here.
- **Browser:** exported (`index.pck` 67,062,704 bytes, +41 KB), packaged as CI does,
  and played in Chromium:
  - reached the menu in 32 s after downloading 73.3 MB;
  - the selection screen showed locked weapons, mastery and locked attachments;
  - a match started;
  - settings were kept across a reload;
  - no errors in the console;
  - browser memory 1,159 MB at the menu and 2,278 MB in a match, against 1,167 and
    2,330 MB in Phase 18.
- **Launcher:** unchanged, not rebuilt.

## 15. Performance

Measured on this machine (4 threads, no GPU), against `main` at `023d199`.

**Progression work (headless timings):**

| Operation | Time | When |
|---|---|---|
| Processing a match result (`apply_match`, with the unlock lists) | 3.9 ms | once, at the end of a match |
| Working out every attachment unlock | 1.9 ms | after a match, on loading, when a preview passes a level |
| The notices' preview, per event | 0.02 ms | on a kill, an assist or a capture, never every frame |
| Saving the profile | 7.5 ms (a 9.4 KB file) | once, at the end of a match; never during one |

- **No models:** unlock checks build none. They read the rules, the attachment
  definitions and the compatibility lists.
- **LAN traffic:** the counts travel inside the existing end-of-match message
  (a few hundred bytes a player). There are no new messages during a match.

**CPU and memory (`perf_bench.gd`, headless, the player and 9 bots, 8 s each):**

| | `main` | This branch |
|---|---|---|
| Frame time, 9 map and mode cases | 1.30–1.95 ms | 1.26–1.97 ms |
| Static memory in a match | 248.6–493.0 MB | 250.1–494.4 MB (+1.2 to +1.5) |
| Leaks over repeated matches | orphan nodes +0 | orphan nodes +0 |

- **Woodland domination:** the first run measured 2.48 ms on the branch against
  1.95 ms. Two more runs each, alternating, gave 1.97 and 2.00 ms on the branch and
  1.95 and 1.93 ms on `main`: the first figure was an outlier. (Phase 18's report saw
  the same case jump once.)
- **Not measured:** frame times on a real GPU. The work added is CPU work on events,
  measured above.

## 16. Files

**New:**

- `game/scripts/unlocks.gd`, `progress_preview.gd`, `ui_hud_notices.gd`;
- `game/scripts/dev/progression_dev.gd`, `progression_panel.gd`;
- `game/tools/progression_test.gd`, `progression_dev.gd`;
- `server/src/progression_rules.json` (the frozen copy);
- this report and `docs/images/phase19/`.

**Changed:**

- **Data:** `game/data/progression.json`; every attachment `.tres` (`unlock_requirement`).
- **Scripts:**
  - progression and saves: `progression.gd`, `profile.gd`, `profile_store.gd`;
  - match events: `skirmish.gd`, `game_authority.gd`, `explosives.gd`, `rocket.gd`,
    `grenade.gd`, `weapons/attachment_def.gd` (its comment);
  - menus and screens: `main.gd`, `hud.gd`, `results_screen.gd`, `ui_weapon_select.gd`;
  - LAN: `lan_lobby.gd`, `lan_menu.gd`, `net_combat.gd`, `net_match.gd`,
    `net_match_view.gd`.
- **Tests:** `results_test`, `progress_test`, `profile_store_test`, `arsenal_test`,
  `lan_attachments_test`, `lan_results_test`, `lan_sync_client`.
- **Elsewhere:**
  - `server/src/progression.js` (one import line and its comment);
  - `.github/workflows/ci.yml`;
  - `README.md`, `CLAUDE.md`, `docs/ROADMAP.md`.

**Not changed:**

- soldier models, weapon graphics, animations, ADS and sights, attachment visuals;
- weapon statistics, maps, modes, movement, the HUD's style, audio;
- the LAN architecture and the launcher.

## 17. Known limitations

- **Local progression in LAN** can be overstated by a modified client (section 11).
- **No challenges yet:** the requirement type exists, but no challenge does.
- **Notices on LAN clients:** only at the end, on the results screen. They aren't
  shown during the match.
- **Assists:** only from damage (no spotting or suppression assists). Grenade damage
  gives player XP but no weapon XP.
- **Unlock pacing is a first estimate**, not playtested.
- **History XP:** the 20-match history keeps the XP figures as earned before the
  conversion.
- **Not tested here:** nobody has played this on Windows, in a browser by hand, or on
  a physical LAN.

## 18. Recommendations for Phase 20 (loadout customisation)

- **Build the editor on `unlocks.gd`:** `can_fit` (unlocked and compatible),
  `attachment_lines` and `describe` already answer "can I fit this, and if not, why".
- **Save from the editor into `profile.attachments`:** locked parts can be shown
  greyed with their requirement. Never delete them from the save (they unlock later).
- **Let the editor change the weapon in hand on the training ground** for a live view.
  Keep the dev panel separate.
- **Consider loadout presets** (several per player) as a new optional profile key, with
  the same migration care.
- **Challenges:** if wanted, add them to `progression.json` and a `challenges` list to
  the profile. The requirement type is ready.
