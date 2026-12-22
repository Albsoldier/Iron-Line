# Phase 12: HUD, menus and interface polish

Branch `claude/phase-12-ui-polish`, from `main` at `fba278e` (after Phase 11 and its
fixes). Windows is the primary platform, the browser secondary.

**Unchanged:**
- Phase 10 (character models) was skipped: the soldier models and animations are as
  they were.
- The Phase 9 environments and the Phase 11 audio.
- Gameplay, multiplayer authority and network messages.
- Saves and progression.

## Summary

- **One military style for every screen:**
  - dark charcoal panels with thin metal-grey edges;
  - olive accents for chosen and main actions;
  - off-white text;
  - gold for you, your rank and XP;
  - green and red for allies and enemies;
  - amber and red for warnings.

  It is one Theme (`scripts/ui_theme.gd`) plus small shared factories.
- **The HUD:**
  - a health panel with an easing bar and a low-health warning;
  - an ammunition panel: magazine, reserve, weapon, reload bar, grenades and weapon
    slots, with "LOW AMMO" and "RELOAD" warnings;
  - a north-up minimap of the Compound showing you and your living teammates, never
    enemies;
  - a kill feed: killer, weapon, victim, team colours, and BOT and HEADSHOT tags,
    fading in and out, at most 5 entries;
  - the score and timer in a compact panel.
- **The main menu:**
  - the Iron Line logo and version;
  - Single Player, Multiplayer, Player Profile, Settings, Credits and Exit Game;
  - a player card with name, rank, XP and progress to the next rank;
  - the in-game panels no longer show through behind it.
- **The pause menu:** Resume, Settings, Controls, Leave Match and Main Menu.
  - Leaving asks first, with a message that says what leaving costs.
  - In a LAN match it never pauses the game for the others (now tested).
- **Settings in four categories:** Graphics, Audio, Controls and Gameplay.
  - New on the desktop: Windowed or Fullscreen, window size, and VSync.
- **The LAN lobby:**
  - a header with the host's name and a HOST or CLIENT tag;
  - the map, mode, player count and bots at a glance;
  - players listed by team with HOST and YOU tags;
  - the settings in a second column;
  - Start Match for the host, "Waiting for the host" for clients.
- **The scoreboard:** standing (#), BOT and YOU tags, team colours.
- **Results and profile:** restyled; the content is the same as before.

**Not added: a stamina bar.** Iron Line has no stamina, so sprinting is unlimited. A
stamina bar would need a new gameplay rule, which the brief excluded ("do not change
health, stamina or regeneration mechanics").

## 1. Audit (before)

| Screen | Found |
|---|---|
| Main menu | The HUD and the training ground's statistics showed through behind it. All match options sat in one centred column. No player rank or XP. No settings or credits. |
| HUD | Bare outlined text for health and ammunition. A thin health bar drawn by hand. No warnings except the ammunition number turning red. The kill feed was plain text. No minimap. |
| Pause menu | Every setting (sliders, audio, graphics) in one long list, with Resume, Main Menu and Quit below. No confirmation before leaving. |
| Settings | Not grouped. No display options: window size, fullscreen and VSync couldn't be changed in the game. |
| Scoreboard | A see-through grid without a frame. No standing. Bots were marked only with "· bot" text. |
| LAN lobby | A single long column, with players and settings mixed. The host was marked only by a "HOST" label. |
| Results, profile | Readable, but each in its own style (different colours, outlines and buttons). |
| Styling | No shared theme: each screen made its own labels, colours and buttons, Godot's default grey and black included. |

Screenshots before and after are in `docs/images/phase12/` (section 8).

## 2. Architecture and changed files

| File | What |
|---|---|
| `game/scripts/ui_theme.gd` (new) | The palette, the Theme (buttons, toggles, panels, sliders, bars, check boxes with drawn icons, text fields, tabs, scroll bars) and factories: `label`, `section`, `panel`, `button`, `tag`, `backdrop`, `team_color`. |
| `game/scripts/ui_hud_vitals.gd` (new) | The health panel. |
| `game/scripts/ui_hud_ammo.gd` (new) | The ammunition panel. |
| `game/scripts/ui_hud_minimap.gd` (new) | The minimap. |
| `game/scripts/ui_hud_killfeed.gd` (new) | The kill feed strip. |
| `game/scripts/ui_settings_panel.gd` (new) | The settings screen. The main menu and the pause menu each have one. |
| `game/scripts/hud.gd` (rewritten) | The HUD layout from the components above; the main menu, pause menu, confirmation, controls page, scoreboard and profile screen. The crosshair, scope, hit markers and damage direction are unchanged. |
| `game/scripts/lan_menu.gd` | Theme, card, lobby header, facts, team columns, two-column layout. |
| `game/scripts/results_screen.gd` | Theme, palette, card, section title, buttons (the first is the main action). |
| `game/scripts/settings.gd` | Fullscreen, window size and VSync: saved, loaded and applied (section 5). |
| `game/scripts/main.gd` | Sets the theme; applies chosen display settings at startup. |
| `game/scripts/game_authority.gd`, `net_combat.gd` | One line each: record the zone of a victim's last hit as metadata (display only), so the kill feed can tell a blast kill. |
| `game/tools/ui_test.gd` (new, in CI) | Section 7. |
| `game/tools/ui_shots.gd` (new) | Screenshots of every screen at any resolution. |
| `game/tools/ui_bench.gd` (new) | Section 6. |
| `game/tools/lan_sync_test.gd`, `lan_sync_client.gd` | Pause-menu checks in a LAN match. |
| `.github/workflows/ci.yml` | The interface test. |
| Docs | `README.md`, `CLAUDE.md`, `docs/ROADMAP.md`, this file, `docs/images/phase12/`. |

**The names the tests and other scripts use are kept.** These include `hud.results`,
`_menu_settings`, `_choose`, `_option_rows`, `_menu_summary`, `match_status()`,
`kill_feed_lines()`, `add_note()`, the open, close and is-open functions, the
`LanButton` node, `graphics_buttons`, `audio_sliders`, `mute_box` and
`restore_audio_defaults()`.

**The theme on canvas layers:** Godot doesn't pass a window's theme through a
`CanvasLayer`. So the theme is set on the root Control of the HUD's layer and of the
LAN screen's layer, as well as on the window.

## 3. The theme

| Role | Colour |
|---|---|
| Panels | charcoal `#131413` at 94% |
| Buttons | `#1c1f1b` with a metal edge `#3d413b`; hover `#292d25` with an olive edge |
| Accent: chosen and main actions | olive `#788a4a`, bright olive `#a3b866`, dark olive fill `#454f2b` |
| Text | off-white `#edebdb`; secondary `#a8a899`; faint `#73756b` |
| You, ranks, XP | gold `#fad16b` |
| Allies, enemies | green `#94cc80`, red `#ed8066` |
| Warnings | amber `#f2ad40` (low ammunition, notices), red `#eb5442` (low health, empty) |

- **Text sizes** are set for the 1280×720 base: small 13, body 16, buttons 17,
  headings 24, titles 30 to 54.
- **Scaling:** the window scales the whole interface (`canvas_items`, aspect
  `expand`). Text is drawn at the final resolution, so it stays sharp at 4K.
- **Animations are restrained:** the health bar eases, the low-health number pulses
  gently, and kill feed entries fade in and out.

## 4. HUD components

| Component | Shows | Updates |
|---|---|---|
| Health (bottom left) | HEALTH, the number, a bar. Amber below 60%; red with "HEALTH LOW" and a pulsing number below 35%. The red screen edges at low health are kept. | When health changes. The bar eases (fast down, slower up). Reads the player's health, which the authority regenerates. |
| Ammunition (bottom right) | Weapon name, magazine / reserve (∞ on the range), a reload bar, "RELOADING", "LOW AMMO" (a quarter of the magazine or less), "RELOAD (R)" or "NO AMMO" when empty, grenades, weapon slots | When the magazine, reserve, slot, grenades or reload state change (plain numbers compared each frame). The reload bar moves while reloading. |
| Minimap (top right, arena only) | The boundary, the cover (the level's own colliders), a 10 m grid, N, you (an arrow), living teammates (dots) | 10 times a second. Cover is read once per level. |
| Kill feed (top left) | Killer · weapon · victim in team colours, BOT tags, HEADSHOT; your kills and deaths framed in olive; LAN notes | On each kill. Fades in over 0.25 s, stays 6 s, fades out. At most 5. |
| Score and timer (top) | Team scores or your score and the leader's; the timer, red in the last 30 s | 10 times a second, only when the text changes |
| Statistics | K / D and bot skill in a match; accuracy on the range | 10 times a second, when changed |

**The minimap's information rule:**
- **Teammates:** in team deathmatch it shows living soldiers of your team, from the
  host's soldiers or, on a LAN client, from the puppets already replicated.
- **Enemies:** never shown. The game has no rule that reveals them.
- **Free-for-all:** only you.
- **The training ground:** no minimap; it isn't a map to navigate.

**The kill feed's weapon:**
- the weapon in the killer's hands (`arsenal.weapon_id()`, or a puppet's replicated
  weapon);
- for a blast kill, "Grenade", or the launcher if the killer holds it. The authority
  and the client's damage event record the last hit's zone on the victim, as display
  metadata. No new network message.

## 5. Menus and settings

**Main menu:**
- **Single Player:** the arena match setup (mode, teams or opponents, score limit,
  time limit, bot difficulty, weapon, with locks shown as "K5  (Lv 2)"), START MATCH
  and Training Ground.
- **Multiplayer:** the LAN screen; hidden in the browser, which can't open UDP sockets.
- **Player Profile.**
- **Settings.**
- **Credits:** engine, art and sound sources; the full list is `CREDITS.md`.
- **Exit Game:** desktop only.
- **Continue** shows while a match is paused behind the menu.
- **Background:** the level behind it, darkened towards the left.

**Pause menu and confirmations:**

| Button | Single player | LAN client | LAN host |
|---|---|---|---|
| Leave Match | asks; ends the match, no XP, no Continue | asks; leaves the LAN game, counts as abandoned | labelled "End Match for Everyone"; asks; everyone back to the lobby, counts as abandoned |
| Main Menu | the match waits (Continue), no question | asks; leaves the LAN game | asks; leaves the LAN game |

- **Every page:** Resume, Settings and Controls (the key bindings).
- **The training ground** also has "Reset range statistics".
- **In a LAN match** the pause menu never pauses the game tree. This was already so;
  it is now tested on the host and on a client (`lan_sync_test.gd`).

**Settings:**

| Category | Settings |
|---|---|
| Graphics | Graphics Low, Medium, High (+ Ultra on Windows); Arena look Upgraded or Classic. **Desktop only:** Display mode Windowed or Fullscreen; Window size 1280×720, 1600×900, 1920×1080, 2560×1440, 3840×2160 (only sizes that fit the screen); VSync. |
| Audio | Master, Sound effects, Ambience, Interface (as percentages); Mute; Restore audio defaults |
| Controls | Mouse sensitivity, Gamepad look speed, Invert look; the key bindings (read-only: the game has no rebinding) |
| Gameplay | Field of view (difficulty and limits are chosen per match) |

**Display settings, stored as new optional keys:**
- `settings.cfg` `[video]` gains `fullscreen`, `window_size` and `vsync`.
- They are written only once the player chooses one, and applied at startup only then,
  never over a `--resolution` or fullscreen given on the command line (the tools and
  CI use those).
- Older settings files load as before: the display stays as it was.
- Older versions of the game ignore the new keys.
- The format version is unchanged. Profiles and progression are untouched.

**In the browser** the page sets the game's size, so the display options aren't shown.
A note points to the browser's own fullscreen.

## 6. Performance

All measured in this container: Linux, no GPU (llvmpipe software rendering).

| Measurement | Result |
|---|---|
| Building the HUD and every menu (once, at startup) | 37–44 ms, 406 nodes, **5.2 MB** (best of three, after the Phase 9 assets finished loading). Before: 9 ms, 115 nodes, 1.3 MB. |
| Opening the main menu | 7–13 ms (it refreshes the match options and the player card) |
| Opening the pause menu | about 1 ms |
| HUD cost in a 12-soldier battle, headless, 15 s with the HUD on then off | mean frame time 6.90 ms both ways; p95 +0.3–0.5 ms. The old HUD measured the same way: +0.27 ms mean. |
| 12-soldier LAN host (5 players and 7 bots) | physics 12.6 ms mean (Phase 11: 12.5), host CPU 36%, 20 snapshots/s and 24.6 KB/s per client: unchanged |
| Drawing cost with the HUD on and off, rendered at 1080p | **not measurable here**: software rendering takes about 1.1 s per frame for the 3D scene, which swamps the HUD |
| Results screen built | 13–15 ms (limit 100 ms; 170 ms once with ten test suites and a 4K render running at once) |
| Exports | Windows `IronLine.pck` 379,596,720 bytes (+42 KB); browser `index.pck` 34,992,848 bytes (+42 KB) |

**What keeps the HUD cheap:**
- The first version cost 0.47 ms a frame. It rebuilt the score line and statistics
  every frame (in free-for-all that sorts the scoreboard), and the ammunition panel
  built strings and arrays to detect changes.
- That text now refreshes 10 times a second and only when it changes. The ammunition
  check compares plain numbers. The minimap redraws 10 times a second.
- The crosshair keeps redrawing every frame, as before.

## 7. Tests

**New `ui_test.gd` (in CI): 43 checks.**
- the theme;
- the menu sections, version, rank and XP, and the menu hiding the HUD;
- health following the player and warning when low, with the bar easing;
- LOW AMMO and RELOAD;
- labels not rewritten every frame;
- the kill feed's names, weapon, BOT and HEADSHOT tags, the grenade on blast kills,
  at most 5 entries, and fading out;
- the minimap's teammates, never enemies, nobody in free-for-all, none on the range;
- the scoreboard's standing and tags;
- the pause menu's confirmations (Stay, Leave, Main Menu with Continue), the settings
  categories and Controls;
- display settings saved, an older settings file loading, and nothing written until
  chosen.

**All suites (run here):**

| Suite | Result |
|---|---|
| ui (new) | passed, 43 |
| smoke | passed, 100 |
| bot, match, weapons | passed: 39, 44, 41 |
| progress, profile_store | passed: 33, 50 |
| authority, results | passed: 69, 69 |
| environment, audio | passed: 41, 34 |
| net_sync_unit | passed, 18 |
| lan, lan_process | passed: 105, 15 |
| lan_sync | passed, **75** (3 new pause-menu checks) |
| lan_combat, lan_bots | passed: 77, 58 |
| lan_results, lan_stability | passed: 53, 60 |

**Exports:**
- **Windows:** the release build, launcher and package all build. `release_check.py`
  and the launcher's `package_check.gd` (9/9) pass. The exported game exits cleanly
  (CI's exported-game check, twice).
- **Web:** the export works and every file is under 25 MiB. Headless Chromium loaded
  it, started a match from the new menu and played, with no errors.

## 8. Screenshots

The same steps before and after (`tools/ui_shots.gd`), at 1920×1080, reduced to 1280
wide, in `docs/images/phase12/`:

| Screen | Before | After |
|---|---|---|
| Main menu | `before_01_main_menu.jpg` | `after_01_main_menu.jpg` |
| HUD | `before_02_hud.jpg` | `after_02_hud.jpg` |
| Scoreboard | `before_03_scoreboard.jpg` | `after_03_scoreboard.jpg` |
| Pause | `before_04_pause.jpg` | `after_04_pause.jpg` |
| Results | `before_06_results.jpg` | `after_06_results.jpg` |
| Profile | `before_07_profile.jpg` | `after_07_profile.jpg` |
| LAN lobby | `before_09_lan_lobby.jpg` | `after_09_lan_lobby.jpg` |

New screens, after only:
- `after_01b_menu_credits.jpg`;
- `after_05_settings_graphics.jpg`, `after_05_settings_audio.jpg`,
  `after_05_settings_controls.jpg`;
- `after_05e_controls.jpg`, `after_05f_confirm_leave.jpg`;
- `after_05g_hud_low.jpg` (low ammunition and the health bar in amber).

**Resolutions checked**, every screen, with no overlap, clipping or unreadable text:
- **1280×720:** every screen. A new player's menu showed three locked weapons with
  long names and ran off the card, so locked weapons now show a short name and level,
  and option buttons trim long text with "…".
- **1920×1080, 2560×1440:** every screen.
- **3840×2160:** 13 of 17 screens. The run stopped at its 10-minute limit under
  software rendering; the results, profile and LAN screens weren't captured at 4K.
  The layout scales from the same 1280×720 base, so those match their passing
  720p, 1080p and 1440p versions.
- **Browser, 1280×720:** the menu and the HUD.

## 9. Known limitations

- **No stamina bar:** there's no stamina in the game (section 1). Adding stamina would
  be a gameplay change for a future phase.
- **No team selection in the lobby:** the lobby assigns teams automatically, and
  letting players choose is a new lobby rule and message. The lobby shows the teams
  clearly instead.
- **No ready status:** the game has none.
- **Scoreboard "rank" is the standing (#1, #2…).** Other players' military ranks
  aren't sent over LAN, and sending them would be a protocol change. Your own rank
  shows on the menu, the profile and the results.
- **The kill feed's weapon is the weapon in hand** (or the grenade or launcher for a
  blast). A kill landed just before switching weapons shows the new weapon.
- **Key bindings are shown, not rebindable:** the game has no rebinding.
- **The minimap** covers the Compound only. It is north-up and doesn't rotate.
- **Display settings** were tested here only under a virtual X screen. Fullscreen,
  window sizes on real monitors, and VSync need checking on Windows.
- **Not measured here:** drawing cost on a real GPU, and how the interface looks on
  real 1440p and 4K Windows screens. Both are pending on Windows hardware.
