# Phase 7: match results and local progression

Branch `claude/phase-7-match-progression`, from `main` at `fa24641` (Phase 6 merged).
Offline-first: no accounts, no cloud, no server. Every computer keeps its own profile.

## 1. What it does

- **Results screen** (`scripts/results_screen.gd`), shown when any match ends, in
  single player and LAN:
  - the heading: VICTORY, DEFEAT or DRAW (or "<team> WIN" in a bots-only match);
  - why it ended, the mode, the map and the match length;
  - the winning team and the final team scores (free-for-all: the winner's name);
  - your kills, deaths, K/D ("3.00 (no deaths)" when you didn't die) and headshot kills;
  - the XP earned item by item, the total, a level-up and new unlocks;
  - a "PROMOTED TO <RANK>" banner, and your rank with a progress bar to the next one;
  - the final scoreboard. With more than one human, bots are marked "· bot" and dimmed;
  - buttons, always in view at the bottom: **Play again** (single player, LAN host),
    **Return to lobby** (LAN host and clients), **Main menu**.
  It scrolls when it doesn't fit (checked at 1280×720 and 1024×768).
- **XP** from the shared rules in `game/data/progression.json`, with the owner's values
  (section 3).
- **Ranks**, Recruit to Colonel, as spans of the existing 20 levels (section 4).
- **Statistics** per profile: matches, wins, losses, draws, kills, deaths, headshots,
  LAN matches, abandoned matches, total XP and the highest rank reached.
- **History**: the latest 20 completed matches, each with a unique match id.
- **Profile screen**: the rank line, the highest rank, and the last 5 matches.

## 2. Architecture

| Step | Where | What |
|---|---|---|
| The match ends | `skirmish.gd` `_end()` | single player, or the LAN host. Each match has a `match_id` (16 hex characters; in LAN the lobby's id, the same on every computer), a `map` and the `elapsed` time. |
| The award | `skirmish.gd` `report_for(soldier)` | `{match_id, map, duration, mode, difficulty, result, kills, deaths, headshots, breakdown, xp}`, from `Progression.xp_breakdown()` |
| LAN: the result is sent | `net_combat.gd` `_on_over()` | `_match_over` (reliable) carries the result, the scoreboard rows, the team scores, and an `xp` on each **human** row. Bots' rows have none. |
| LAN: a client receives it | `net_combat.gd` `_match_over()` → `net_match_view.gd` `finish()` | ignored if the view is already over or the `match_id` differs; `report()` builds the same report as the host's, with the host's `xp` for this player |
| Recorded once | `main.gd` `record_match()` → `profile.gd` `apply_match()` | a `match_id` already in the history is refused ("This match was already counted."). A host's `xp` is used, clamped to 0..`max_match_xp()` (the most one match can earn on Nightmare). Saves and times the save. |
| Left before the end | `main.gd` `_abandon_lan_match()` | `abandoned` +1, saved; no XP, no match, no kills |
| Shown | `hud.gd` → `results_screen.gd` `open()`, `show_progress()` | |

**Authority.**
- The host alone decides when a match ends, the final scores, the winner, every
  player's statistics and XP.
- Clients never send scores or XP. A client only reads its own row from the host's
  result and saves it in its own profile.
- Bots' progression is never saved anywhere.

**No duplicate rewards.** A match counts once per profile because its id is checked
against the history:
- a result that arrives again;
- the results screen reopened;
- a client that reconnects;
- the same result recorded twice.

`net_match_view.gd` also ignores a second result for a match it has already finished.

**Incomplete matches earn nothing:**
- **single player:** leaving mid-match records nothing;
- **a client leaving a running LAN match** (Main menu, closing the game): `abandoned`
  +1, no XP;
- **the host leaving a running LAN match:** the host's own `abandoned` +1. Its clients
  get "The host closed the game." and record nothing; it wasn't their choice.

**Lobby flow.** After a LAN match:
- the LAN session stays open;
- clients press **Return to lobby** (the screen stays until they do);
- the host presses **Play again** (starts the next match from the lobby with the same
  settings) or **Return to lobby**;
- a new match has a new id and starts every statistic at zero;
- profiles and XP carry on.

## 3. XP rules

All in `game/data/progression.json` → `xp`. Change them only there.

| Item | XP |
|---|---|
| Completing the match | 100 |
| Each kill | 25 |
| Each headshot kill (extra) | 25 |
| Victory | 150 |
| Draw | 100 |
| Defeat | 50 |

The total is multiplied by the bot difficulty: Easy ×0.5, Normal ×1, Hard ×1.5,
Nightmare ×2.

Example: a win with 4 kills, 1 of them a headshot, on Normal = 100 + 100 + 25 + 150 =
**375 XP**.

- Kills and headshots are capped by `limits` (150 each).
- An unknown result or difficulty counts as a defeat on Normal.

**Owner decision.** The level thresholds were multiplied by 5, so unlocks keep their
pace (about 5 to 7 times more XP per match than before).

## 4. Levels and ranks

The 20 levels (XP needed):

| Levels | XP needed |
|---|---|
| 1–5 | 0, 500, 1250, 2250, 3500 |
| 6–10 | 5000, 7000, 9500, 12500, 16000 |
| 11–15 | 20000, 25000, 31000, 38000, 46000 |
| 16–20 | 55000, 65000, 77500, 92500, 110000 |

Unlocks are unchanged: K5 Compact level 2, M12 Breacher 3, SR-9 Longbow 5, and
desert, urban and night sleeves at 4, 7 and 10.

Ranks group the levels (`ranks` in `progression.json`: name and starting level):

| Rank | From level | XP |
|---|---|---|
| Recruit | 1 | 0 |
| Private | 3 | 1250 |
| Corporal | 5 | 3500 |
| Sergeant | 7 | 7000 |
| Lieutenant | 10 | 16000 |
| Captain | 13 | 31000 |
| Major | 16 | 55000 |
| Colonel | 19 | 92500 |

## 5. Save format (profile version 3)

`user://profile.json`:
- Windows: `%APPDATA%\IronLine`;
- browser: IndexedDB.

It is written by `profile_store.gd` through `safe_file.gd`, as before: an atomic write,
`.bak`, daily backups and corruption recovery are unchanged.

New in version 3:
- `progress.best_rank`: the highest rank index reached;
- each `recent` entry gains `match_id`, `map` and `duration` (and keeps `at`, `mode`,
  `difficulty`, `result`, `kills`, `deaths`, `headshots`, `xp`, `lan`);
- `recent` is still capped at 20.

**Migration**, on first load:
- **v2 → v3:**
  - the original is first kept unchanged as `profile.v2.json`;
  - XP is multiplied by 5 (`migration.v3_xp_scale`), so every player stays on the same
    level and keeps the same unlocks; the same for each history entry's XP;
  - old entries get the ids `v2-<time>-<n>`, map `compound` and duration 0;
  - `best_rank` starts at the current rank.
- **v1 → v2 → v3:**
  - the original is kept as `profile.v1.json`, as before;
  - then both steps run.

The migration runs once: the next load reads version 3 and doesn't scale again
(tested). A file from a newer version is still read-only and never overwritten.

## 6. Network synchronisation

| Message | Direction | Mode | Content |
|---|---|---|---|
| `_match_over` | host → all | reliable | result (`reason`, `draw`, `winner_team`, `winner_name`, `time_left`, `match_id`, `map`, `duration`, `team_scores`), scoreboard rows (humans with `xp`), team scores |

- About 1.5 to 3 KB, once per match.
- Clients check the types and the `match_id`. Each client saves only its own row.

The host stops its match nodes right after sending. Clients may still send a few
movement commands in that moment, which the host logs as `Node not found:
"Main/NetMatch"` errors and ignores. This already happened before Phase 7 (it also
shows in `lan_process_test`, `lan_combat_test` and `lan_bots_test`) and is harmless.

## 7. Tests

| Suite | Result |
|---|---|
| `smoke_test.gd` | passed, 83 checks |
| `bot_test.gd` | passed, 39 |
| `match_test.gd` | passed, 44 (updated for the new screen) |
| `weapons_test.gd` | passed, 41 |
| `progress_test.gd` | passed, 33 (updated: new XP values and thresholds) |
| `profile_store_test.gd` | passed, 50 (was 42): version 3, v2 → v3 migration, v1 chain, newer version |
| `authority_test.gd` | passed, 69 |
| **`results_test.gd`** (new) | passed, 69; 3 runs |
| `net_sync_unit_test.gd` | passed, 17 |
| `lan_test.gd` | passed, 105 |
| `lan_process_test.gd` | passed, 15 |
| `lan_sync_test.gd` | passed, 71, in 4 of 5 runs (see below) |
| `lan_combat_test.gd` | passed, 77 |
| `lan_bots_test.gd` | passed, 58 |
| **`lan_results_test.gd`** (new) | passed, 53; 5 runs |
| `server/` `npm test` | passed, 12 |

**`results_test.gd`** covers:
- XP for victory, defeat and draw, difficulty, caps and unknown values;
- the eight ranks and their thresholds, progress, the top rank;
- zero kills and zero deaths;
- duplicate match ids, before and after a save and load;
- the LAN award clamp, never negative;
- the 20-match history with every field;
- unique ids; `abandoned`;
- real matches:
  - victory with a promotion, defeat, draw, free-for-all;
  - the screen covering the window, with its buttons;
  - recording twice and reopening count nothing;
  - three consecutive matches;
  - leaving mid-match earns nothing.

**`lan_results_test.gd`** runs a host and two separate client processes, four matches:
- A's team wins and B's loses: VICTORY and DEFEAT on their screens;
- the host awards A 300 XP and B 150; bots get none;
- A saves the host's award and is promoted to Private;
- the result delivered twice more counts once;
- Return to lobby keeps the session;
- the host's Play again starts a new match id, with statistics at zero;
- a draw;
- A leaves the lobby and joins again with a new peer id, and still earns the next match;
- B leaves mid-match: abandoned, no XP or match on B's computer;
- the host leaves mid-match: the host's abandoned +1, and A earns nothing.

**Intermittent failure.** `lan_sync_test.gd` failed once in 5 runs this phase:
- the check was "A walks on the host at walking speed" (A moved 2.0 m instead of more
  than 2.5 m);
- the next 3 runs passed;
- Phase 7 doesn't touch `player.gd`, `net_match.gd` or `net_puppet.gd`;
- reported here, not hidden; the timeouts were not raised.

**Other changes:**
- `server/test/api.test.js` now takes one expected level from the shared rules instead
  of a fixed number, since `server/` reads the same `progression.json` (a test-only
  change; `server/` is otherwise untouched).
- `weapons_test.gd` sets enough XP for every unlock on the new scale.

## 8. Performance

Measured with `tools/lan_bots_bench.gd`:
- localhost, headless, one Linux container;
- the host plus client processes on the same machine;
- not two real Windows PCs.

| Match end | Host's match-end work | Host save | Host screen build | Result size per client | A client shows it | Client save | Client screen build |
|---|---|---|---|---|---|---|---|
| 2 players + 4 bots | 9.9 ms | 1.5 ms | 7.1 ms | 1.5 KB | 18 ms | 0.4 ms | 6.3 ms |
| 2 players + 8 bots | 6.9 ms | 1.3 ms | 4.5 ms | 2.3 KB | 32 ms | 0.5 ms | 7.3 ms |
| 4 players + 6 bots | 8.3 ms | 1.7 ms | 5.1 ms | 2.3 KB | 22 ms | 0.6 ms | 7.4 ms |
| 5 players + 7 bots | 8.2 ms | 1.7 ms | 5.0 ms | 3.0 KB | 21 ms | 0.6 ms | 9.0 ms |

"A client shows it" is polled from the host. It includes a report's round trip, so the
real delay is shorter.

During play (10 s, everyone moving, bots fighting):

| Config | Host CPU | Physics ms/frame | Bot AI ms/s | Snapshots/s per client | KB/s per client |
|---|---|---|---|---|---|
| 2 + 4 | 19% | 3.7 | 7.1 | 20 | 12.3 |
| 2 + 8 | 24% | 4.5 | 12.3 | 20 | 20.0 |
| 4 + 6 | 23% | 4.1 | 9.9 | 20 | 19.2 |
| 5 + 7 | 26% | 4.4 | 11.0 | 20 | 24.6 |

Results add one message of 1.5 to 3 KB per client per match; nothing per frame.

Single player:
- the results screen builds in about 5 to 6 ms;
- the save takes about 0.6 ms.

## 9. Exports

- **Windows** (`IronLine.exe` + `.pck`) and **Web**: both exported without errors.
- **Browser:**
  - the web build was served locally and checked with Playwright: it starts a match and
    fires, with no console errors;
  - the version 3 save uses the same storage path as before;
  - migration in the browser itself was not separately exercised. It is the same code,
    tested headless.
- **Screenshots** at 1280×720 and 1024×768 (under Xvfb, OpenGL):
  - the results screen and the profile screen;
  - they found the screen at zero size in a real window (fixed; `results_test` now
    checks its size).

## 10. Known limitations

- **No real Windows LAN test:** two physical Windows PCs were not available.
  Everything LAN was tested with separate processes on localhost.
- **A client whose host drops at the very end:** if the host drops after the match ends
  but before `_match_over` arrives, that client records nothing. There is no
  "provisional" result.
- **Old history entries:** entries migrated from version 2 have no map or duration
  (shown without a length).
- **Ids from before Phase 7:** a LAN match id from a lobby running an earlier build is
  8 characters. Mixed versions are refused by the lobby protocol anyway.
- **Pace:** progression keeps its pace because of the ×5 scaling. Level 20 now needs
  110,000 XP.
- **`lan_sync_test`:** the intermittent walking-distance check above.
