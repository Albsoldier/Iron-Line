# Iron Line roadmap

## Choices made (2026-12-18)

| Decision | Choice |
|---|---|
| Setting | Modern military, original names and designs |
| First game mode | Team deathmatch and free-for-all against bots |
| Bot difficulty | Easy, Normal, Hard, Nightmare. Difficulty is bot skill only: no bonus health or damage. |
| Multiplayer | LAN, with one PC hosting. Windows only: browsers can't host or join LAN games. |
| Platforms | Windows and browser, with the GL Compatibility renderer |
| Weapons | Hitscan guns, plus projectiles for grenades and launchers |
| Progression | Unlocks and cloud saves |
| Repository | `Albsoldier/Iron-Line`, separate from Last Light |
| Art (phase 4B) | Quaternius's animated toon soldier for bots, the Ultimate Gun Pack for first-person guns, Poly Haven textures. The realistic Universal Base Characters were considered, but their CC0 animation library has no rifle animations and they come without uniforms. |

## What these choices mean

- **LAN on Windows, bots in the browser.** The browser build is single player.
- **One place decides hits and scores.** In single player that's the local game; in
  LAN games it's the host. LAN then adds networking without rewriting the rules.
- **Cloud saves need a server.** Last Light's API Worker stays untouched. Iron Line gets
  its own small Worker, built on Last Light's design. Deploying it needs the owner's
  approval and Cloudflare account.
- **Releases come later.** Last Light's launcher only handles Last Light. Shipping
  Iron Line through a launcher needs its own decision (a copy of the launcher, or
  changing the existing one). Until then, the browser build and unsigned Windows
  test builds from CI are enough.

## Phases

Each phase ends tested and playable.

| Phase | What gets built | Status |
|---|---|---|
| 0. Setup | Godot project, CI (smoke test, web and Windows exports, screenshots) | **done** |
| 1. Feel | Movement (walk, sprint, crouch, jump), mouse and gamepad look, rifle and pistol (spread, recoil, aiming, reloads), hit markers, a shooting range and movement course, settings | **done** |
| 2. Bots | Greybox arena with a navigation mesh. Bots patrol, hear, see (never through walls), take cover and shoot with deliberately imperfect aim. The player can die and respawn. Difficulty chosen on the main menu. | **done** |
| 3. Match loop | Team deathmatch (allied bots with nameplates) and free-for-all, score limit, timer, scoreboard, end screen, match settings remembered. Hard+ bots call out enemies to teammates. A whole bots-only 4v4 match runs in CI. | **done** |
| 4A. Weapons | SMG, shotgun, sniper rifle (scope), frag grenades, rocket launcher (arena pickup), weapon choice on the menu, bots with mixed weapons and (Hard+) grenades, stairs for players and bots | **done** |
| 4B. Art and sound | CC0 art: animated toon soldiers (team uniforms, their own guns), the Ultimate Gun Pack for first-person guns held by first-person arms and gloved hands, Poly Haven textures, arena props as cover, Kenney footsteps and impacts | **done** |
| 5. Accounts | Iron Line's own Worker (`server/`, Cloudflare D1): accounts, cloud save of settings, server-computed XP, levels 1 to 20 unlocking weapons and sleeve camos, offline progress imported on sign-up, unsent matches queued. Built and tested locally; **not deployed** | **done** (deploy pending) |
| 6. LAN | Host and join on Windows, with bots filling empty slots | next |

## Bot difficulty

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

## Matches

| Setting | Choices |
|---|---|
| Mode | Team deathmatch (Iron vs Red Cell), free-for-all |
| Teams (TDM) | 2v2, 3v3, 4v4, 5v5; you plus allied bots |
| Opponents (FFA) | 3, 5 or 7 bots |
| Score limit | TDM 20, 30 or 50 kills; FFA 10, 15 or 25 |
| Time limit | 5, 10 or 15 minutes; the leader wins, a tie is a draw |

- No friendly fire. Allies have green nameplates, visible through walls.
- In TDM each team respawns on its own side; in FFA anywhere. Both pick the spawn
  point out of enemies' sight and furthest from them.
- In CI, a bots-only 4v4 at Hard plays to the end. To 15 kills it takes about a
  minute of game time, and every bot gets around the arena.

## How the bots work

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

## Known limits of the current build

- Bots don't use the raised platforms on purpose yet, don't jump, and don't pick up
  the launcher.
- Mouse look in a real browser still needs a check by hand (automated browsers can't
  simulate a locked mouse).
- Gunshots and explosions are still synthesised: no CC0 gun recordings were reachable.
  A recorded file at `game/sounds/<name>.ogg` (for example `rifle.ogg`) replaces a
  synthesised sound with no code change.
- The launcher, the range targets and some cover are still simple shapes.
- The bots are toon soldiers with big helmeted heads; their hitboxes match that shape.
- The Windows build doesn't yet stamp its version into `IronLine.exe`.
