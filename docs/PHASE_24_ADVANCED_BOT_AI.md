# Phase 24 — Advanced bot AI

Branch `claude/phase-24-advanced-bot-ai`, from `main` at `0a59f08` (Phase 23 merged).
Phase 22 (soldier customization) was skipped by the owner's decision; the soldier models
and weapons are unchanged.

## 1. Audit: the AI before Phase 24

| Area | How it worked | Limits found |
|---|---|---|
| Decisions | `bot_brain.gd`: a state machine with six states (patrol, investigate, engage, seek cover, in cover, chase), perception every 0.12 s (staggered per bot) | no idle, alert, retreat, regroup or squad states; no notion of how long to keep doing something |
| Perception | `bot.can_see`: sight range, field of view, a ray to the head or chest past the world | noticing was instant: the first look that passed `can_see` fired the reaction timer |
| Memory | only the last known position of the current target | nothing remembered once a fight ended |
| Hearing, callouts | gunfire within hearing range (70 m noise, capped by skill); Hard+ called out sightings to teammates within 35 m | callouts reached anyone nearby, at once |
| Movement | `NavigationAgent3D`, patrol to random points; `_random_point` made up to 8 path queries each time; `go_to` asked for a new path every time, even to the same place | path queries repeated; stuck recovery was one rule (1.5 s → a random point) |
| Cover | `skirmish.find_cover` (cover points within 20 m hidden from the threat, not claimed) | could go back to the same spot again and again |
| Difficulty | four levels (easy, normal, hard, nightmare): reaction, aim error, turn speed, sight, field of view, hearing, bursts, headshots, cover, strafing, flanking, callouts, grenades | no levels between Hard and Nightmare; difficulty also drives XP (×0.5–×2) and two challenges |
| Teams, modes | team deathmatch, domination (`objective_point` from `domination.gd`), free-for-all | no squads or grouping |
| Spawning | `pick_spawn` scores points: occupied −1000, seen by an enemy −100, distance to enemies | two teammates could spawn on the same spot in quick succession |
| LAN | bots run on the host only (`is_authority`); clients get positions and animation | unchanged by this phase |
| Cost | ≈ 22–26 µs per bot per frame (benchmark below) | perception was the main cost |

## 2. Architecture

```
skirmish.gd ── makes the bots (_make_bot): name, team, weapon, skill, personality
   │            squads.gd (SquadManager): groups, leaders, goals, shared sightings
   │            random_nav_point: reachable places worked out once per match
   │            pick_spawn: + recent spawn penalty, snapped to the navigation mesh
   ▼
bot.gd ─────── body, movement (go_to skips repeated destinations), sight (can_see),
   │            damage through GameAuthority only (auth_take_damage → brain.on_damaged)
   ▼
bot_brain.gd ─ perception (awareness, memory) every 0.12 s, a decision every
                0.22–0.6 s (difficulty), the current state's behaviour every frame
                profile = bot_personality.gd PROFILES[personality]
                skill   = bot_skill.gd SKILLS[difficulty] (or blended: adaptive)
```

The brain is one state machine whose **calm** states (patrol, idle, follow squad,
regroup, objective) are chosen by a small **utility decision**: each option gets a
score from the personality and the situation (distance to the squad leader, the mode's
objective, a recent memory), and the bot switches only when another option beats the
current one by a margin (hysteresis) and after a minimum time in the current state
(`DWELL`, longer for steadier personalities). Fighting states (engage, cover,
reposition, retreat, chase, investigate, alert) are entered by events (a sighting, a
hit, a noise, a report) and run to their own end.

## 3. States

| State | Entered when | Does |
|---|---|---|
| patrol | nothing to do; the squad leader or a lone bot | walks to places in its squad's area (or the map), looks where it walks |
| idle | near its squad leader, or after an alert | stands, scans the area |
| alert | hit by someone it can't see | stops, turns towards the shot, then goes to check (aggressive) or holds |
| investigate | gunfire heard, a callout, a squadmate's report | runs to the (roughly known) place, looks around |
| engage | it noticed an enemy | reaction time, imperfect aim that settles, bursts, strafes/crouches; never fires with a teammate in the line |
| seek cover / in cover | hurt below its personality's threshold (skill allows cover) | runs to a hidden spot not used in the last 8 s, crouches, peeks |
| reposition | fighting too long from one spot (personality: 5–9 s) | moves to cover or a few metres sideways |
| retreat | badly hurt, outnumbered, and cover isn't an option | falls back towards its squad leader (or away), not shooting |
| regroup | far from its squad (> 3× its follow distance), or after a retreat | runs back to its place round the leader |
| follow squad | somewhat behind the leader | walks to its place round the leader |
| chase | lost sight of its target, or a fresh memory | goes to the last known position (Hardened+ round the side); grenades behind cover |
| objective | domination | goes to and holds the zone the match gives it |
| respawn | dead | nothing until the match respawns it |

The first six state numbers are unchanged, so existing tests and tools still work.

## 4. Awareness and memory

- **Only what is in view:** `bot.can_see` (range, field of view, a clear line to the
  head or chest past the world) gates everything. Nothing is ever known through walls.
- **Noticing takes time:** a soldier in view builds up awareness, faster close up and
  in the middle of the view, slower far away and at the edge; within 4 m, someone it is
  already fighting, or someone it saw in the last 1.5 s are noticed at once. Each look
  can be missed (the difficulty's `consistency`). Half-noticed movement makes it glance
  that way. Awareness fades when they're out of view.
- **Memory:** where and when it last saw or was hit by each enemy, kept for the
  difficulty's span (4–12 s) times the personality's factor, then forgotten.
- **Hearing:** gunfire within its hearing (25–70 m) draws it to a rough position (±3 m).
- **Damage:** a hit tells it where the shot came from (not who, unless it can see them).

## 5. Personalities

Same brain, different parameters (`bot_personality.gd`):

| | aggression | caution | cohesion | exploration | awareness | memory | cover below | retreat below | reposition | follow |
|---|---|---|---|---|---|---|---|---|---|---|
| Standard | 0.5 | 0.5 | 0.55 | 0.5 | ×1.0 | ×1.0 | 45 hp | 25 hp | 7 s | 6 m |
| Aggressive | 0.85 | 0.25 | 0.35 | 0.6 | ×1.0 | ×1.2 | 30 | 15 (never retreats) | 5 s | 7.5 m |
| Defensive | 0.25 | 0.8 | 0.6 | 0.2 | ×1.05 | ×1.0 | 60 | 35 | 9 s | 5 m |
| Support | 0.45 | 0.55 | 0.9 | 0.3 | ×1.0 | ×1.1 | 45 | 30 | 7 s | 4.5 m |
| Scout | 0.55 | 0.45 | 0.25 | 0.95 | ×1.2 | ×1.3 | 45 | 25 | 6 s | 9 m |
| Veteran | 0.6 | 0.6 | 0.6 | 0.5 | ×1.15 | ×1.4 | 45 | 25 | 6 s | 6 m |

"Mixed" (the default) picks them by weight (Standard 4, Aggressive 2, Defensive 2,
Support 2, Scout 1, Veteran 1), seeded by the match id; "Standard only" makes every bot
Standard. A personality never changes what a bot can do; the difficulty does.

## 6. Difficulty

Five levels; the old ids map onto them everywhere (settings file, saved match, LAN
lobby, match history, challenges) through `BotSkill.normalize`:

| | Recruit | Regular | Hardened | Veteran | Elite |
|---|---|---|---|---|---|
| was | Easy | Normal | Hard | — (new) | Nightmare |
| reaction | 0.8 s | 0.5 s | 0.3 s | 0.24 s | 0.18 s |
| aim error (first → settled) | 10° → 4.5° | 7° → 2.6° | 5.5° → 2° | 4.5° → 1.4° | 3.5° → 0.9° |
| sight / field of view | 35 m / 100° | 55 m / 120° | 80 m / 130° | 85 m / 135° | 90 m / 140° |
| hearing | 25 m | 40 m | 55 m | 62 m | 70 m |
| decides every | 0.6 s | 0.45 s | 0.35 s | 0.28 s | 0.22 s |
| noticing rate / consistency | ×0.9 / 75 % | ×1.0 / 85 % | ×1.2 / 92 % | ×1.35 / 96 % | ×1.5 / 98 % |
| memory | 4 s | 6 s | 8 s | 10 s | 12 s |
| unsticks after | 2.4 s | 1.8 s | 1.4 s | 1.2 s | 1.0 s |
| squad coordination / report delay | none | 40 % / 0.9 s | 70 % / 0.6 s | 85 % / 0.45 s | 100 % / 0.3 s |
| cover, strafing / flanking, callouts, grenades | no / no | yes / no | yes / yes | yes / yes | yes / yes |
| XP multiplier | ×0.5 | ×1 | ×1.5 | ×1.75 | ×2 |

No level changes health, damage, or what a bot can sense: at most 90 m of sight and
140° of view, a clear line required. The "Hardened" challenge counts wins against
Hardened, Veteran and Elite; "Nightmare Fuel" counts Elite (an old Nightmare win in the
record counts too). `progression.json` keeps the old ids' multipliers as aliases.

## 7. Squads

`squads.gd`, run by the match on the authority, in team modes (free-for-all bots fight
alone), when the "Squads" setting is on (the default):

- **Assignment:** each team's bots into squads of up to 3, round-robin (4 bots → 2 + 2).
  A bot added later joins its team's smallest squad.
- **Leader:** the first member alive, Veteran then Support then Standard first. A dead
  leader is replaced at once.
- **Goals:** in team deathmatch a squad sweeps one area at a time (zones A, B, C and
  the middle) for 11–22 s, preferring areas no other squad of its team holds (no
  overcrowding) and areas where its members saw enemies lately; in domination, the
  mode's own objective for the leader.
- **Movement:** members keep their place round the leader (each at its own angle, at
  its personality's distance), follow when behind, regroup when far; the leader patrols
  the squad's area.
- **Shared awareness:** only what a member really saw: a sighting is passed to each
  squadmate with the difficulty's chance (coordination) after its delay. Recruits pass
  nothing on. A squadmate goes to look, or turns that way.

### Domination: the zones come first

In domination the brain puts the objective ahead of its other habits: bots don't retreat
(they fight for the zone, from cover if need be), take cover only below 35 health, keep
advancing on their zone while firing unless the enemy is within 8 m (cautious ones now
and then hold to fight: decided once per enemy), and noises or squad reports more than
15 m away only make them look that way, also just after a respawn. Without this, one
team could spend whole matches investigating fights away from the zones (found by CI:
in repeated bots-only Woodland matches the losing team sometimes never took a zone).

## 8. Navigation and movement

- `go_to` doesn't ask for a new path for the same destination (within 0.3 m).
- Patrol points come from a list of reachable places worked out once per match (72
  points), shared by all bots: no more 8 path queries each time a bot wants to walk.
- Calm decisions every 0.22–0.6 s; squad places refreshed about once a second.
- **Stuck recovery** (trying to walk, not moving, for the difficulty's 1–2.4 s): back
  onto the navigation mesh if off it; else a step aside; then another destination.
  Counted per bot (debug overlay, tests).
- Cover spots used in the last 8 s are skipped (no ping-ponging).
- Doors (Phase 23) open for bots as for players; the navigation mesh is baked through
  doorways as before.

## 9. Friendly bots

- Same squads, goals and decisions as the enemy team.
- **Make way:** a bot within 1.8 m of a moving human teammate steps aside.
- **No friendly fire:** before each burst (every 0.2 s while fighting) a ray checks the
  line of fire against teammates' bodies and hitboxes; with one in the way it holds
  fire and moves sideways for a clear line.
- In domination they go for the zones like everyone else.

## 10. Spawning

`pick_spawn` (both teams, players and bots): as before (not occupied, not in an enemy's
view, far from enemies), plus a −30 penalty for a spot a teammate spawned on in the
last 5 s, and the point snapped to the navigation mesh. Respawn timers, protection and
team balance are unchanged; no extra soldiers are ever added during a match.

## 11. Match settings and adaptive difficulty

Single player (Single Player page, new "Bot options" row): **friendly bots** (0 up to
the 9-bot limit; the Teams row sets the enemies), **squads** on/off, **personalities**
Mixed/Standard only, **adaptive difficulty** Off / ±1 level / ±2 levels. Defaults:
squads on, Mixed, adaptive off; older saved settings load with these defaults.

LAN lobby (host): "Bot squads" (team modes) and "Personalities" rows. They travel in
the lobby's settings (**LAN protocol 11**); the host runs every bot with them.

**Adaptive difficulty** (`adaptive_difficulty.gd`): single player only, off by default.
After a match the player played: a clear win (K/D ≥ 1.5) +0.25 level, a win +0.1, a
loss −0.1, a clear loss (K/D < 0.7) −0.25, a draw nothing, within the chosen range
round the chosen difficulty. The bots of the next match use a skill blended between two
levels (`BotSkill.blended`). Never during a match; never in LAN (`bot_skill_at` is
forced to −1 there); XP, challenges and the match record always use the difficulty the
player chose; player statistics are never touched. The state is kept in the settings
file, section `[bots]` (an older version ignores it). Choosing another difficulty
starts again from it.

## 12. LAN

- Bots, squads, personalities and decisions run only on the host (`is_authority`);
  clients receive bot positions, animation, deaths, respawns and equipment as before
  (Phase 6) and never control bots.
- The host's difficulty, squads and personality settings apply; adaptive difficulty
  never does.
- Protocol 11: a client of an older build is refused with the usual version message.

## 13. Development tools

- **AI debug overlay** (`scripts/dev/ai_debug.gd`): F10 during a match the game runs
  the bots of (single player or LAN host), only in development builds or with
  `--iron-line-dev`; exported release builds never offer it. Per bot: name, state,
  personality, squad (leader marked), goal, awareness and memory counts, stuck count,
  last decision; its path (blue lines) and chosen cover (yellow post). A corner line
  shows AI time, navigation queries per second and the squad count.
- **`tools/ai_bench.gd`**: the benchmark below.

## 14. Performance

`tools/ai_bench.gd`, headless, bots-only team deathmatch on the Industrial District,
30 s per count (after 1 s to settle), CPU only, Intel Xeon 2.1 GHz, 4 threads (this
cloud machine, not a gaming PC). Above 9 bots (the single-player limit) the extra bots
are added for the stress test only. `main` = before this phase (difficulty Normal),
`branch` = Phase 24 (Regular, the same skill values). AI time is the time spent in the
bots' brains per second of game time.

| bots | frame ms (main → branch) | 99th pct ms | bot AI ms/s | AI µs per bot per frame | nav queries/s (branch) | static memory MB | m walked per bot per min | stalled % |
|---|---|---|---|---|---|---|---|---|
| 4 | 1.062 → 1.079 | 2.62 → 2.49 | 4.81 → 5.57 | 20.0 → 23.2 | 3 | 401.6 → 402.9 | 116.0 → 129.3 | 0.6 → 0.0 |
| 8 | 1.888 → 1.649 | 5.06 → 3.59 | 11.67 → 12.25 | 24.3 → 25.5 | 9 | 404.8 → 406.2 | 90.5 → 107.3 | 0.7 → 0.0 |
| 12 | 2.388 → 2.398 | 5.07 → 5.05 | 17.32 → 21.53 | 24.1 → 29.9 | 24 | 408.1 → 408.6 | 117.3 → 120.6 | 0.4 → 0.4 |
| 16 | 3.081 → 2.897 | 6.76 → 5.51 | 23.98 → 25.70 | 25.0 → 26.8 | 22 | 409.8 → 411.2 | 113.6 → 111.8 | 0.8 → 1.5 |
| 24 | 5.256 → 4.225 | 11.22 → 8.06 | 44.10 → 40.03 | 30.6 → 27.8 | 36 | 412.3 → 414.3 | 98.2 → 116.3 | 2.2 → 0.6 |
| 32 | 7.165 → 5.258 | 12.69 → 8.74 | 57.36 → 47.23 | 29.9 → 24.6 | 35 | 415.1 → 416.9 | 82.5 → 114.8 | 0.1 → 0.9 |

Reading it: up to 16 bots the new brain costs about the same as the old one (a few µs
more per bot for awareness, memory and decisions); from 24 bots it is cheaper, because
patrol points come from the shared list, repeated destinations no longer ask for paths,
out-of-range enemies skip the sight checks, and squad members refresh their place once
a second. Bots walk more (squads keep moving between areas) and stall about as rarely.
The old build didn't count navigation queries ("-" in its run). Numbers vary by ±10 %
between runs on this shared machine; the first optimisation pass showed the new brain
at 82 ms/s for 32 bots before those changes.

**LAN** (`tools/lan_bots_bench.gd`, the real game hosting and real client processes on
this machine, 10 s of play per configuration, `main` → branch):

| configuration | host CPU | host physics ms/frame (avg) | bot AI ms/s | KB/s per client | client delay |
|---|---|---|---|---|---|
| 2 players, no bots | 16 % → 15 % | 1.64 → 1.27 | 0 → 0 | 4.1 → 4.1 | 93 → 93 ms |
| 2 players + 4 bots | 24 % → 24 % | 3.47 → 3.74 | 9.7 → 12.5 | 11.7 → 11.8 | 94 → 93 ms |
| 2 players + 8 bots | 30 % → 33 % | 4.46 → 5.02 | 16.8 → 22.3 | 19.2 → 19.8 | 93 → 93 ms |
| 4 players + 6 bots | 29 % → 33 % | 4.06 → 4.79 | 14.5 → 18.6 | 18.7 → 18.9 | 94 → 93 ms |
| 5 players + 7 bots (12, the most) | 32 % → 37 % | 5.15 → 5.66 | 15.5 → 21.9 | 22.8 → 22.5 | 93 → 93 ms |

With players in the match the bots near them think at the full rate, so their AI time is
about a third higher than before (≈ 22 ms per second for 7 bots: about 2 % of one core);
network traffic and client delay are unchanged (bots send the same state as before;
squads, personalities and memory stay on the host).
The player limit is unchanged (9 bots in single player, 12 soldiers in LAN); 24 and 32
bots are a stress test, not a supported setting.

## 15. Tests

- **`tools/ai_test.gd`** (new, CI): 61 checks: five levels and their ordering, blended
  skills, old names in settings files, saved matches, the lobby, XP multipliers and
  challenges; the lobby's new settings and protocol 11; personalities; adaptive rules,
  persistence, in-game use, LAN exclusion, XP at the chosen difficulty; squads (four
  squads of 2–3, one team each, leaders, different areas), sharing only to squadmates,
  after the delay, never by Recruits or with squads off; free-for-all without squads;
  noticing far (takes time) and near (at once); never through a wall; memory and
  forgetting; reaction to an unseen hit (alert, turns to the shot); holding fire with a
  teammate in the line, firing once clear; decisions that don't flip-flop over 30 s;
  no bot stuck; spawns in quick succession on different, walkable spots; domination
  bots going for zones; the debug overlay on and off.
- Updated for the new names: `bot_test`, `match_test`, `lan_test`, `lan_process_test`,
  `maps_modes_test` (they now expect, e.g., Hardened where they set Hard).
- `bot_test` checks all five levels' accuracy (Veteran at least as accurate as Regular).

Results on this branch (headless Linux, Godot 4.4.1): all 32 suites pass:
smoke 100, bot 40, match 44, weapons 41, progress 33, profile store 50, authority 71,
results 73, environment 41, ui 43, net sync unit 18, maps and modes 109, release 31,
weapon visuals 265, attachments 90, ADS 60, arsenal 57, progression 82, loadout 95,
challenge 95, world 67, **ai 61** (run three times), audio 34, LAN 105, LAN process 15,
LAN sync 75, LAN combat 77, LAN bots 58, LAN attachments 32, LAN results 58, LAN
stability 60, LAN modes 34; the unused server's `npm test`: 12 of 12. `godot --import`
reports no script errors. The Windows release export (`tools/build_windows.sh release`,
version 0.2.0) and the Web export both build; the Web build loads in headless Chromium
(software rendering), starts a match, saves settings and survives a reload with no
errors. Screenshots of the menus at 1280×720 (desktop, OpenGL under xvfb) show the new
Bot options row and the lobby's rows fitting.

## 16. Remaining limitations

- No visual or Windows runtime test was possible here (headless Linux, CPU only); the
  AI is exercised headless and in LAN processes on one machine. The debug overlay was
  checked to build its labels, not looked at on screen.
- Squads share sightings but don't plan coordinated manoeuvres (pincer moves, covering
  fire, suppression); flanking is per bot (Hardened+).
- Sound perception is gunfire only (footsteps aren't heard).
- Cover comes from the level's prepared cover points; bots don't find cover from
  arbitrary geometry, and don't use windows or rooftops on purpose.
- Bots don't use the rocket launcher pickup.
- Adaptive difficulty looks at the result and K/D only, one match at a time.
- Real-network LAN with bots across two Windows PCs wasn't tested in this phase (the
  LAN tests run several processes on one machine).

## 17. Manual tests

1. Single Player → Bot options: set friendly bots to 2, squads on, Mixed personalities;
   play Team deathmatch on the Industrial District at Hardened. Bots should move in small
   groups, take cover when hurt, change position in long fights, and not walk into
   your line of fire or stand in your way.
2. Stand behind a wall near an enemy: it shouldn't react until it sees or hears you.
   Fire a shot: nearby enemies come to look.
3. Hit an enemy from behind: it stops, turns towards you, then comes to check.
4. Recruit vs Elite: Recruits notice you late, miss more, don't share sightings; Elite
   notice quickly, aim well, and their squadmates converge on where you were seen.
5. Adaptive difficulty ±1: win clearly twice; the next match's bots get a little
   better (they react faster); the XP shown is still for the chosen difficulty.
6. Development build: press F10 in a match to see each bot's state, squad, path and
   cover; F10 again hides it.
7. LAN (two PCs): host with Bot squads Off and Standard only; the client should see the
   bots behave as on the host and can't change those settings.
