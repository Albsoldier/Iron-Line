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
| 2. Bots | Graybox arena with a navigation mesh. Bots patrol, hear, see (never through walls), take cover and shoot with deliberately imperfect aim. | next |
| 3. Match loop | Team deathmatch and free-for-all, respawns, score, timer, end screen, the four difficulty levels, menus. A headless bot-vs-bot match runs in CI. | |
| 4. Content | SMG, shotgun, sniper rifle, grenades, a launcher; real art and sound for the arena (CC0 packs) | |
| 5. Accounts | Iron Line's own Worker: accounts, cloud saves, unlocks | |
| 6. LAN | Host and join on Windows, with bots filling empty slots | |

## Bot difficulty

| Setting | Easy | Normal | Hard | Nightmare |
|---|---|---|---|---|
| Reaction time | 0.8 s | 0.5 s | 0.3 s | 0.18 s |
| Aim error | large | medium | small | very small |
| How fast aim tracks you | slow | medium | fast | very fast |
| Sight range | short | medium | long | long |
| Tactics | none | uses cover | flanks, grenades | team plays, pre-aims corners |

## Known limits of the current build

- The player can't step up stairs; ramps work. Stairs need step-up code (phase 2 or 4).
- Weapons and the level are made of simple shapes until phase 4.
- The Windows build doesn't yet stamp its version into `IronLine.exe`.
