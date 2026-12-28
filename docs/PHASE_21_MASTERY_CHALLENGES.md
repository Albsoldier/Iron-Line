# Phase 21: weapon mastery challenges and achievements

Branch `claude/phase-21-mastery-challenges`, from `main` at `74c79b3` (Phase 20
merged). Version unchanged (0.2.0). Nothing committed, published or deployed.

## 1. What was built

- **A central challenge manager** (`scripts/challenges.gd`) with every challenge and
  achievement defined as data in `data/challenges.json`. Adding a challenge means adding
  an entry; no code.
- **Weapon challenges for all 18 selectable weapons:** four lines (Eliminations,
  Headshots, Matches, Streak) in five tiers (Bronze, Silver, Gold, Platinum, Master),
  each harder and better paid than the last. A weapon reaches a tier when all four
  lines of that tier are done. The same template serves every weapon; there is no
  per-weapon code.
- **33 combat, match and general challenges:** first elimination, first headshot,
  first multi-elimination, streaks of 3, 5, 10 and 15, career eliminations and
  headshots, kills with 3 or all 7 weapon categories, kills with 3 saved loadouts,
  matches, wins, flawless matches, Hard and Nightmare wins, every map, every mode,
  zone captures, assists and LAN matches.
- **12 career achievements:** the eight in the brief plus Centurion, Conqueror, Gold
  Standard and Grandmaster. Each gives a medal and, all but First Blood, a title.
- **Rewards:** player XP, weapon XP, titles (20), medals (12), tier badges, and
  **five mastery finishes** (Bronze, Silver, Gold, Platinum, Master) per weapon. Each
  reward is given once, when its challenge completes.
- **Challenges page** (main menu → Challenges):
  - tabs: Weapon mastery, Combat, Match, General, Achievements, Rewards;
  - filters: weapon, weapon category, status (active, completed, locked) and reward
    type;
  - progress bars with "value / target · %", rewards, state tags and metallic tier
    badges;
  - a title selector; the chosen title shows on the main menu's player card.
- **In-match notices:** "Challenge completed", "Mastery tier reached" or "Achievement
  unlocked" with the name and a third line for the description and reward. They are
  queued, fade by themselves, and each appears once per match.
- **Results screen:** challenges completed (with rewards), XP from challenges, new
  titles, medals and finishes, the closest challenges progressed, and each weapon
  used with its next tier's four lines.
- **Saves:** profile version 6, migrated from version 5 and older.
- **LAN (protocol 9):** progress comes only from the host's counts; mastery finishes
  are checked by the host and seen by everyone.

![The Challenges page](images/phase21/challenges_weapons.jpg)

## 2. New files

| File | What |
|---|---|
| `game/data/challenges.json` | tiers, weapon lines, challenges, achievements, rewards |
| `game/scripts/challenges.gd` | the challenge manager: definitions, counters, completion, rewards, preview |
| `game/scripts/ui_challenges.gd` | the Challenges page |
| `game/tools/challenge_test.gd` | the challenge test (CI) |
| `docs/PHASE_21_MASTERY_CHALLENGES.md`, `docs/images/phase21/` | this report |

## 3. Changed files

| File | Change |
|---|---|
| `game/scripts/profile.gd` | `challenges` state; `apply_match` records the match into challenge counters, completes and rewards challenges, and reports them; `earned()`, `title()`, `set_title()`; unlock checks pass completed tiers |
| `game/scripts/profile_store.gd` | version 6 with the `challenges` key; migration from version 5; evaluation without XP on load |
| `game/scripts/skirmish.gd` | streaks (overall and per weapon) and multi-eliminations, reset on death; added to the match report |
| `game/scripts/net_combat.gd`, `net_match_view.gd` | the host sends streaks and multi-eliminations with each player's counts; clients read them |
| `game/scripts/progress_preview.gd` | previews challenges during the match, once each |
| `game/scripts/ui_hud_notices.gd` | an optional third line |
| `game/scripts/main.gd` | challenge notices; the loadout used goes into the match report |
| `game/scripts/results_screen.gd` | the challenges section |
| `game/scripts/hud.gd` | the Challenges entry and page (built on first open); the title on the player card |
| `game/scripts/unlocks.gd` | finishes can require a completed challenge; `earned` passed through the filters |
| `game/scripts/loadouts.gd`, `ui_loadouts.gd`, `ui_weapon_customize.gd` | pass earned tiers to finish checks |
| `game/scripts/lan_lobby.gd`, `lan_menu.gd` | protocol 9: players state their earned tiers; the host keeps known ids and checks finishes against them |
| `game/data/weapon_finishes.json`, `game/scripts/weapons/weapon_materials.gd` | five mastery finishes and their shared materials |
| `game/tools/progression_test.gd`, `results_test.gd`, `loadout_test.gd`, `lan_results_test.gd`, `lan_sync_client.gd` | account for challenge XP; new LAN checks |
| `.github/workflows/ci.yml` | the challenge test |
| `README.md`, `CLAUDE.md`, `docs/ROADMAP.md` | updated |

## 4. Architecture

```
match (authority) ── kill / death / assist / capture events ──► skirmish.gd stats
   │   (streaks and multi-eliminations counted on the kill event, reset on death)
   │
   ├─ during the match: progress_counted ──► progress_preview.gd ──► Challenges.preview()
   │                                                    └──► HUD notices (once each)
   └─ at the end: report_for() ──► profile.apply_match(report)   (LAN: the host's row)
                                         ├─ totals and weapon progress (Phase 19)
                                         ├─ Challenges.record_match(): challenge counters
                                         ├─ Challenges.evaluate(): complete + reward once
                                         └─ level, unlocks, result for the results screen
```

- **Event-driven:** nothing runs per frame or reads the world.
  - Counters change on events the authority already raises: a kill, a death, an
    assist, a capture.
  - The preview runs on the player's own events only. It evaluates about 500
    definitions with dictionary lookups, and builds nothing.
  - Completion runs once per match, at the end.
- **One source of truth:** most counters are the profile's own totals (eliminations,
  headshots, matches, wins, assists, captures, LAN matches, each weapon's kills,
  headshots and matches). Only what challenges alone need is stored with them:
  - best streak overall and per weapon;
  - multi-eliminations, flawless matches, Hard and Nightmare wins;
  - the sets of categories, loadouts, maps and modes used.
- **Derived values:** player level, weapons unlocked, weapons at mastery 20, and the
  best tier reached.
- **Saving:** the profile is saved once, at the end of the match, as before. Nothing
  is written during combat.

### Definitions

| Kind | Id | Count |
|---|---|---|
| Weapon line | `w:<weapon>:<line>:<tier>` | 18 weapons × 4 lines × 5 tiers = 360 |
| Mastery tier | `tier:<weapon>:<tier>` | 18 × 5 = 90 |
| Combat / match / general | `c:<id>` | 15 + 10 + 8 = 33 |
| Achievement | `a:<id>` | 12 |

**483 challenges and 12 achievements.**

| Line | Bronze | Silver | Gold | Platinum | Master | XP (weapon XP) per tier |
|---|---|---|---|---|---|---|
| Eliminations | 10 | 50 | 100 | 250 | 500 | 150 (75) to 2,500 (1,200) |
| Headshots | 3 | 15 | 40 | 100 | 200 | 150 (75) to 2,500 (1,200) |
| Matches | 3 | 10 | 25 | 50 | 100 | 100 (50) to 1,600 (800) |
| Streak (in a row without dying) | 2 | 3 | 5 | 7 | 10 | 150 (75) to 2,500 (1,200) |
| **Tier reached** | finish | finish | finish | finish | finish | 300 to 5,000 |

- **Definitions of terms:**
  - a multi-elimination is two eliminations within 4 seconds, counted once per chain;
  - a flawless match is one with at least 5 eliminations and no deaths.
- **Achievable with what exists:** every counter is one the game tracks (tested). The
  three maps, three modes, seven categories, level 50 and all 18 weapons exist, and no
  streak target exceeds a match's limit.
- **A mix of difficulties:** easy introductory challenges, intermediate, advanced and
  long-term (tested).

## 5. Achievements

| Achievement | Requirement | Reward |
|---|---|---|
| First Blood | first elimination | medal |
| Veteran | 25 matches | medal, title, 2,000 XP |
| Arsenal | every weapon unlocked (level 33) | medal, "Quartermaster", 5,000 XP |
| Sharpshooter | 100 headshot eliminations | medal, title, 3,000 XP |
| Weapon Specialist | one weapon at mastery 20 | medal, "Specialist", 3,000 XP |
| Master of Arms | five weapons at mastery 20 | medal, title, 10,000 XP |
| Iron Veteran | 100 matches | medal, title, 8,000 XP |
| Elite Operator | level 50 (the top) | medal, title |
| Centurion | 1,000 eliminations | medal, title, 6,000 XP |
| Conqueror | 100 wins | medal, title, 8,000 XP |
| Gold Standard | Gold tier with any weapon | medal, title, 4,000 XP |
| Grandmaster | Master tier with any weapon | medal, title, 10,000 XP |

The brief's requirements map onto the game's progression: "master a weapon" means
mastery 20, the top of Phase 19's mastery scale.

## 6. Rewards

- **Given once:** a completed id is recorded with its time and never completed again.
  Also:
  - the same match id is refused (Phase 19), so a resent LAN result or a reopened
    results screen gives nothing;
  - evaluating again completes nothing (tested).
- **XP:** added to the player's XP, capped at the top. Challenge XP can raise the
  level, so level achievements are checked in the same pass.
- **Weapon XP:** goes to the line's weapon only, capped at mastery 20.
- **Titles and medals:** stored in the profile. The chosen title shows on the main
  menu's player card.
- **Finishes:** unlocked by the completed tier itself (`weapon_finishes.json`
  `"challenge": "tier:{weapon}:gold"`). The unlock lives in one place, with no separate
  flag to fall out of step.
- **No paid or online rewards.**
- **Balance:** across all 18 weapons up to Master, weapon challenges give about a third
  as much XP as the matches needed to earn them. Mastery from challenges is at most a
  quarter of a weapon's scale.

## 7. Mastery finishes

| Finish | Look | Unlocked by |
|---|---|---|
| Bronze | warm bronze plating | the weapon's Bronze tier |
| Silver | grey silver plating | Silver tier |
| Gold | polished gold | Gold tier |
| Platinum | bright, slightly blue platinum, smoothest | Platinum tier |
| Master | black chrome with gold veins (the Phase 20 camouflage pattern) | Master tier |

- **Built on the Phase 20 finish system:**
  - one shared material each, with no duplicated meshes (tested);
  - shown in the customization screen and its preview, and in first and third person
    (tested);
  - over LAN, finishes travel inside the weapon configuration as before.
- **Cosmetic only:** no statistic changes.
- **Rendering:** metallic is kept below 1 so the plating reads under any sky,
  including the preview's small world. Fully metallic gold and platinum rendered nearly
  black there.

![Mastery finishes](images/phase21/mastery_finishes.jpg)

## 8. Saves and migration

- **Version 6:** version 5 plus `challenges`:
  `{schema, stats, sets, weapons, completed: {id: {at, claimed, retro}}, titles, title,
  medals, mastery_finishes}`. `mastery_finishes` is written for reference and worked
  out from the completed tiers.
- **From version 5 (and older, through the earlier steps):**
  - the challenge state starts empty;
  - what the totals already reach is completed at once, for example Veteran from 25
    matches or the AR-7's Gold Eliminations from 120 kills;
  - titles, medals and finishes are given, but **no XP**, since those matches already
    gave theirs and players keep their level;
  - streaks and other counters never recorded before start at 0;
  - the original is kept as `profile.v5.json`.
- **Kept:** XP, level, weapon mastery, loadouts, unlocks, attachments, settings and
  history (tested).
- **Damaged challenge data:**
  - the rest of the profile is kept, with a notice;
  - counters are rebuilt from the totals (no XP);
  - bad numbers become 0 or are capped; unknown weapons, bad set entries and bad
    keys are dropped;
  - completed ids are kept, including a newer version's;
  - a title that isn't unlocked isn't shown.
- **On every load:** whatever the profile already reaches is completed without XP. This
  covers a newer data file adding challenges, or deleting the completed list to farm
  XP again.

## 9. Multiplayer

- **The host decides what happened:** streaks and multi-eliminations are counted where
  kills are counted, on the host. They travel with the counts the host already sends
  at the end (Phase 19).
- **Clients can't award themselves progress:**
  - a client's challenge progress comes only from the host's figures for it;
  - `match_counts()` clamps them: no more headshots, streak or multi-eliminations
    than eliminations.
- **Duplicates:** a result resent twice more counts once, challenges included
  (tested).
- **Mastery finishes over LAN:**
  - each player states the tiers they have earned along with their level and mastery;
  - the host keeps only known tier ids and refuses finishes those tiers don't unlock;
  - everyone sees each player's finish.
- **Profiles stay private:** only tier ids are sent, as with level and mastery.
- **Limitation (as in Phase 19):** progress is stored on each player's computer, so a
  modified client can overstate it. The host can only keep what it brings consistent
  with what it states.
- **Unchanged:** combat, the host's authority, and bots.

## 10. Performance

- **No per-frame work.** The preview runs on the player's own events (0.63 ms each);
  completion runs once per match (about 10 ms).
- **No disk writes during combat:** one save at the end of the match, as before.
- **The Challenges page is built the first time it's opened** (tested), and its list
  shows at most 80 rows.
- **Shared materials only** for finishes.

## 11. Tests

### New: `tools/challenge_test.gd` (CI), 95 checks

| Area | Checks |
|---|---|
| Definitions | every selectable weapon (not the launcher pickup); 4 lines × 5 tiers each, and the tiers; tier names; each tier harder and better paid; the six categories; 483 challenges and 12 achievements; unique ids; every counter one the game tracks; maps, modes and categories that exist; Elite Operator at the top level, Arsenal at every weapon; no streak beyond a match's limit; a mix of difficulties |
| Progress and completion | a new profile at zero; progress value, target and percentage; the first match completes the first challenges; weapon lines from that weapon's counts only; what progressed (before → after); completion on the next match; reports claiming too much clamped; flawless, Hard and Nightmare wins; maps, modes, categories and loadouts used |
| Tiers | four Bronze lines complete the Bronze tier and unlock its finish; other weapons unaffected; the way to the next tier; one line alone is no tier |
| Rewards | challenge XP once on top of the match's; the same match again gives nothing; evaluating again gives nothing; weapon XP to the line's weapon; completed entries never repeated |
| Achievements | Elite Operator and Arsenal at the top level, with titles and medals; only once; Weapon Specialist and Master of Arms; showing an unlocked title, refusing a locked one |
| Mastery finishes | five exist; mastery 20 alone isn't enough; a tier unlocks its finish on its weapon only; requirement in words; one shared material each; visually distinct; in loadouts (and refused when not earned); used in a match; on first- and third-person models |
| Saves | save and load of completed ids, counters, sets, title and weapon streaks; version 6 on disk; a version 5 profile keeps XP, level, mastery, statistics, loadouts, attachments and history; its past completes what it reaches, without XP and with titles; `.v5.json` kept; converted once; version 4 through to 6 |
| Corrupted data | an unreadable key (the rest kept, the player told, no XP); bad numbers, sets, weapons and keys; a newer version's ids kept; titles cleaned |
| LAN rules | the host keeps only known tier ids; accepts a mastery finish the stated tiers unlock and refuses others; protocol 9 |
| A match | streak 3 and a multi-elimination counted by the match, per weapon too; the HUD announces First Contact, On a Roll and Double Down once each, with the reward; nothing given before the end; dying ends the streak, the best is kept; the end completes them; streak records kept; the results screen lists completed challenges, each weapon's next tier, and challenge XP; bots as before; kept after restarting |
| The menu | the page isn't built until opened; the Challenges entry; weapon mastery first; filters by weapon (25 rows for the AR-7), category, status (completed, locked) and reward; Combat, Achievements and Rewards tabs; choosing a title (saved, on the player card); refusing a locked one; Done |

### Changed tests

- `lan_results_test` (58 checks, 3 new):
  - the host sends A's streak (2), overall and with its weapon;
  - A's computer completes First Contact, Victory, First Blood and its weapon's Bronze
    Streak from those counts;
  - A's results screen lists them;
  - a result resent twice more counts once, challenges included.
- XP expectations in `progression_test`, `results_test`, `lan_results_test` and
  `loadout_test`: the profile's XP now includes `challenge_xp` from the first
  challenges. The match's own XP (`xp_gained`) is unchanged.

### Results

All 30 game suites (single player with `--fixed-fps 60`, LAN in real time, as CI) and
the server's tests:

| Suite | Checks | | Suite | Checks |
|---|---|---|---|---|
| smoke | 100 | | progression | 82 |
| bot | 39 | | loadout | 95 |
| match | 44 | | **challenge (new)** | 95 |
| weapons | 41 | | audio | 34 |
| progress | 33 | | LAN | 105 |
| profile store | 50 | | LAN process | 15 |
| authority | 69 | | LAN sync | 75 |
| results | 73 | | LAN combat | 77 |
| environment | 41 | | LAN bots | 58 |
| UI | 43 | | LAN attachments | 32 |
| net sync unit | 18 | | LAN results | 58 |
| maps and modes | 109 | | LAN stability | 60 |
| release | 31 | | LAN modes | 30 |
| weapon visuals | 265 | | server (`npm test`) | 12 |
| attachments | 90 | | | |
| ADS | 60 | | | |
| arsenal | 57 | | | |

- **All passed.**
- **One change after the full run:** the preview now skips unused weapons (section 10).
  The challenge and progression tests were run again after it and passed.
- **Godot import:** `--import` completed with no errors.
- **Automated vs manual:**
  - the screenshots in this report were taken with the real renderer (Mesa software,
    1920×1080) and inspected;
  - a browser session was driven in Chromium;
  - nothing was run on Windows, and no physical LAN test was possible here.

### Performance

- **Challenge preview:** measured with 483 definitions and a match using two weapons.
  It took 2.8 ms per event, so it now skips weapons the match hasn't used, which
  brings it to **0.63 ms**. It runs only on the player's own kill, assist or capture.
- **Processing a match** (totals, challenges, rewards, the "progressed" list): about
  10 ms, once, at the end.
- **`perf_bench.gd`** (headless, the player and 9 bots, against `main` at `74c79b3`):

  | | `main` | This branch |
  |---|---|---|
  | Frame time, 9 map and mode cases | 1.20–1.87 ms | 1.20–2.01 ms |
  | Static memory | 252.3–496.4 MB | 253.2–497.4 MB (+1) |
  | Orphan nodes over repeated matches | +0 | +0 |

- **Within noise:** woodland domination, the case that varies most, was 2.01 ms on the
  branch against 1.87 ms on `main`.

## 12. Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck` (397,667,152 bytes, +52 KB). Not run on Windows here.
- **Browser:** exported (`index.pck` 67,164,992 bytes, +52 KB), packaged as CI does,
  and played in Chromium:
  - reached the menu in 32 s after downloading 73.3 MB;
  - the menu shows the new Challenges entry;
  - a match started;
  - settings were kept across a reload;
  - no errors in the console.

  The Challenges page wasn't clicked through in the browser; the headless test covers
  it.
- **Launcher:** unchanged, not rebuilt.

![Results screen](images/phase21/results.jpg)

## 13. Known limitations

- **No live notices on LAN clients:** a client has no per-weapon counts mid-match, so
  its notices come from the results screen. The host and single player get them
  during the match.
- **Titles aren't shown to other players** over LAN; they stay on this computer.
- **Medals are shown as names** on the Achievements and Rewards tabs, not as
  illustrated icons.
- **Converted profiles start their streak, multi-elimination, flawless and Hard-win
  records at zero**, since earlier versions never recorded them.
- **Not tested on real hardware:** the screenshots come from Mesa's software
  renderer, and nobody has used the page with a mouse on Windows, at 1440p, or over a
  real LAN yet.

## 14. Manual testing (Windows)

1. Start the game: the main menu has **Challenges**. Open it.
2. **Weapon mastery:** each weapon with its tier badge and next tier's four
   challenges. Choose a weapon in the first filter: its 20 challenges and 5 tiers.
   Try the category, status and reward filters.
3. Look through **Combat**, **Match**, **General**, **Achievements** and **Rewards**.
4. Play a single-player match on Normal and get 3 eliminations quickly without
   dying: notices for First Contact, Double Down and On a Roll appear one at a time
   and fade away.
5. At the end, the results screen lists them under CHALLENGES, with XP from
   challenges and each weapon's way to its next tier.
6. Back in Challenges, they show COMPLETED. When a title is unlocked (25 matches:
   Veteran), choose it at the top: it appears on the player card.
7. With a development build (`-- --iron-line-dev --iron-line-dev-profile`, F9), raise
   progress to reach a weapon's Bronze tier. Its Bronze finish appears in Loadouts →
   Customize → Finish, then in first person in a match.
8. Quit and restart: everything is still there.
9. LAN, two PCs: play a match; each player's results list their challenges. A player
   with a mastery finish shows it to the other.
10. Check at 1080p and 1440p.
