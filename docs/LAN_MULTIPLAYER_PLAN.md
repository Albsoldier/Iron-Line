# Iron Line: LAN multiplayer plan

A design proposal, written in Phase 0. **Nothing here is implemented.** The current
code (commit `420ecfe`) has no networking at all; see
[OFFLINE_FIRST_ARCHITECTURE.md](OFFLINE_FIRST_ARCHITECTURE.md), section 2.

How to read this document:

- **Verified**: about today's code, checked during the Phase 0 audit.
- **Recommendation**: the design.
- **Assumption**: about Godot or Windows behaviour, believed true from the Godot 4
  documentation but not tested in this project. Each one has a check, mostly a spike
  test in the phase that needs it.

---

## Built in Phase 3 (connection and lobby)

What exists now, and where it differs from the plan below:

| Part | File | Notes |
|---|---|---|
| Session | `scripts/network_manager.gd` | `host()`, `join()`, `leave()`, `drop_peer()`; status OFFLINE / HOSTING / CONNECTING / CONNECTED; 6 s join timeout; ENet peer timeout 5 s; refuses to run in the browser (`is_supported()`) |
| Discovery | `scripts/lan_discovery.gd` | query and reply as in section 5, on port 7778; queries go to `255.255.255.255`, each local /24 broadcast address and `127.0.0.1`; listings expire after 4 s |
| Lobby | `scripts/lan_lobby.gd` | hello with game, protocol (1) and version; host-owned state sent by `@rpc("authority")`; settings validated on the host; clients' requests refused; host-only match start |
| Screens | `scripts/lan_menu.gd` | games list, join by address, lobby, "match running" for clients; LAN button in the main menu (hidden in the browser) |

- **Ports:** 7777 (game) and 7778 (discovery), not 27615/27616.
- **Kick and "ready":** not built yet.
- **Match start:** the host plays the match on its own computer, with bots in every other
  place; clients get the approved configuration and wait in the lobby until it ends.
  Remote players join the fight from Phase 4 (spawning and movement) and Phase 5 (combat).
- **Clients never run a match:** `main.gd` refuses to build one on a client and turns
  the gameplay authority off while connected as a client.
- **Tests:** `tools/lan_test.gd` (one process, several multiplayer branches, real ENet
  and UDP on 127.0.0.1) and `tools/lan_process_test.gd` (a second Godot process).
  Two real Windows PCs: not tested yet.

### Windows Firewall

The first time a Windows PC hosts, Windows asks whether Iron Line may use the network.
Allow it on **private networks**, or other computers can't find or join the game.
Clients only need outgoing traffic, which Windows allows by default. If a game isn't
found, check the firewall on the host and that both PCs are on the same network, or
join by address. Guest Wi-Fi often blocks traffic between devices.

## Built in Phase 6 (bots in LAN matches)

- **Host-run AI:** bots are the single-player `bot.gd` with its unchanged brain
  (`bot_brain.gd`) and difficulty (`bot_skill.gd`), created by the host's match rules
  (`skirmish.gd`) and run only by the host's gameplay authority. Their shots, grenades,
  damage, deaths and respawns go through `game_authority.gd` like everyone's. Clients
  never create `bot.gd`: they show bots as `net_puppet.gd`, interpolated like players
  (the bot test checks there's no bot AI on a client).
- **Which bots:** the lobby's new setting `bots` ("fill" or "none", `LanLobby.PROTOCOL`
  3). `LanLobby.bot_plan()` turns the settings and the players' teams into the bots'
  teams: team deathmatch tops each team up to the team size; free-for-all adds
  `ffa_bots`, each on its own team after the players'. At most 12 soldiers in a match
  (`MAX_SOLDIERS`), checked when settings change, when someone joins and at the start.
  The approved plan travels in the match configuration (`bots`).
- **Identity:** bots get match-scoped ids -1, -2, ... in `NetMatch.soldiers`; peer ids
  are always positive, so the two never meet. Spawn messages mark bots (`bot: true`).
- **Replication:** bots are in the same snapshots as players, with one new value: the
  gun's direction relative to the body (`ENTRY_SIZE` 19), because bots aim one way while
  running another. Aim pitch, crouch, on the ground, aiming (fighting), weapon,
  reload, health, death and respawn all use the existing fields and events.
- **Combat:** everything from Phase 5 applies: players shoot bots, bots shoot players
  and each other, grenades and rockets, friendly fire, kill attribution, scores. Lag
  compensation rewinds bots too (`bot.gd` `hitbox_areas()`).
- **Scoreboard:** bots are rows like players, marked "bot" when more than one person is
  in the match; their names show "[bot]" above them on clients.
- **Disconnects:** a player who leaves is removed; every bot forgets them
  (`bot_brain.gd` `forget()`, and a guard for any freed target); no bot replaces them;
  the scoreboard is sent again.
- **Measured** (one computer, `tools/lan_bots_bench.gd`, each player strafing, bots
  fighting, 10 s):

| Match | Host CPU (one core) | Host physics per frame (avg / 95%) | Bot AI | Per client |
|---|---|---|---|---|
| 2 players + 4 bots | 18% | 4.0 / 6.1 ms | 5.9 ms/s | 20 snapshots/s, 12.6 KB/s |
| 2 players + 8 bots | 22% | 3.4 / 4.7 ms | 11.1 ms/s | 20 snapshots/s, 19.9 KB/s |
| 4 players + 6 bots | 22% | 5.0 / 12.5 ms | 8.8 ms/s | 20 snapshots/s, 19.5 KB/s |
| 5 players + 7 bots (12, the most) | 26% | 4.9 / 7.0 ms | 10.1 ms/s | 20 snapshots/s, 25.3 KB/s |

  Clients showed bots 82 to 93 ms behind the newest snapshot, 95% of frames within
  walking speed. Not measured on real Windows PCs yet.

## Built in Phase 5 (multiplayer combat)

| Part | File | What it does |
|---|---|---|
| Combat events and lag compensation | `scripts/net_combat.gd` (`Main/NetCombat` on every computer) | host: tells clients about shots, damage, deaths, kills, scores, grenades, rockets, explosions, pickups, loadouts, the clock and the result; rewinds hitboxes for clients' shots |
| Client match view | `scripts/net_match_view.gd` | the HUD's scores, scoreboard, timer, kill feed, death screen and result on a client |
| Hooks in the authority | `scripts/game_authority.gd` | `request_sink` now also takes fire and grenade; `trace_rewind`; `spawn_protection`; `projectile_spawned` |

- **No shot request message.** The trigger is a flag in each movement command (with a
  grenade counter and the client's view time). The host's own copy of the player's
  weapon (`weapon.gd`, `scripted`) fires from it with the host's spread and bloom, fire
  rate, ammunition, reload and switch state, from the host's eye position, along the
  view angles in the command. A client never sends an origin, a target or a hit. A
  press seen in any command of a tick counts, so a quick tap isn't lost; a flood of
  trigger commands can't fire faster than the weapon (the arsenal's cooldown).
- **Validation on the host:** the sender is the connection's peer id; dead players'
  commands are zeroed; the weapon must be ready (`Arsenal.fire_blocker()`: reloading,
  switching, empty, cooldown); a weapon switch must be to a slot the player carries; a
  grenade needs a grenade and no throw cooldown and is aimed by the host.
- **Weapons:** each player brings the main weapon chosen in their own menu, from their
  own unlocks (`LanLobby.PROTOCOL` 2 adds `primary` to the hello). The host only checks
  it is one of the game's primaries; it can't see another computer's progression.
  Remote players' loadouts and pickups follow the host (`_loadout`, `_pickups`).
- **Prediction (client):** the first-person weapon shows the shot at once (flash,
  sound, recoil, ammunition count) through `request_sink`; hits, damage and kills come
  only from the host. Ammunition, spare rounds, grenades and health are in each
  snapshot and correct the client, except for 0.3 s after a predicted shot or throw.
- **Hit registration:** the host traces hitscan shots (`GameAuthority.trace_shot()`),
  applies weapon and zone damage and the friendly-fire rule, and announces the result.
- **Lag compensation:** clients see others about 100 ms in the past. For a client's
  shot, the host moves the other players' hitboxes (in the physics server only) to
  where they were at the client's view time: at most 250 ms back, and never later
  than the newest snapshot the host had sent that client. Positions are kept for
  0.6 s. Measured: shooting at a strafing player as seen on the client hit 2 or 3 of 12
  shots without it and 12 of 12 with it (average rewind about 140 ms on this machine).
- **Events:** shots and impacts unreliable (channel 3); damage, kills, scores, grenades
  and rockets (spawn and removal), explosions, pickups, loadouts and the result
  reliable, with a sequence number so a repeat is ignored; the match clock every
  second, unreliable. Clients show grenades and rockets as visual copies that never
  explode on their own (`visual_only`).
- **Deaths and respawns:** the host decides; the death and the killer reach everyone;
  respawns (`_respawn`) restore health and the loadout on every computer. Spawn
  protection: 1 s in LAN matches (off in single player).
- **Scores:** the host's match rules (`skirmish.gd`) count kills, deaths, team and
  free-for-all scores, the timer and the score limit; the scoreboard (with a Score
  column: 100 a kill, 50 more for a headshot kill) goes out on each kill, the clock
  every second. Only the host ends a match; each computer records it in its own
  profile (as a LAN match).
- **Measured (one computer, four players):** combat events about 2 a second (about
  0.2 KB/s), shot events about 3.4 a second (about 0.35 KB/s) during the test, snapshots
  about 7 KB/s per client, a client's shot confirmed by the host about 21 ms after it
  fired (median). Not measured on two real Windows PCs yet.

## Built in Phase 4 (player synchronisation)

| Part | File | What it does |
|---|---|---|
| Match sync | `scripts/net_match.gd` (`Main/NetMatch` on every computer) | host: spawns a soldier per peer, validates commands, steps soldiers, sends snapshots; client: prediction, correction, puppets |
| Remote players | `scripts/net_puppet.gd` | snapshot buffer and interpolation, animated body, nameplate, collider |
| Body | `scripts/bot_model.gd` `pose_net()` | idle, run (walk is a slower run), crouch, jump, landing, current weapon, weapon hidden while switching, lowered while reloading, torso and neck bent with the look pitch |
| Movement step | `scripts/player.gd` `step_movement()` | the one movement function: local play, the host stepping a client's soldier, a client replaying inputs |

**Change from section 3 above: movement is host-authoritative.** The plan recommended
client-run movement checked by the host. Phase 4 follows the owner's brief instead: the
host simulates every player from their commands, and clients predict their own player.

- **Identity:** a soldier's identity is the peer id ENet reported for the connection
  (`multiplayer.get_remote_sender_id()`), never a value inside a message. The host
  creates soldiers only from the match's player list; a client creates its own view of
  each player only from the host's reliable spawn message, never twice.
- **Commands (client to host):** 60 a second, unreliable-ordered on channel 1. Each is
  `[sequence, move x, move y, flags (jump, sprint, crouch, aim), yaw, pitch, weapon
  slot, reloads asked]`, and each packet repeats the last 3 commands. The host rejects
  packets of the wrong size or type, non-finite numbers, out-of-range values,
  sequences jumping more than 600 ahead and anything from a peer without a soldier.
  It drops commands beyond 75 a second (burst 20) or a queue of 10, clamps movement
  to the normal range, steps at most 2 commands per tick, and stands a soldier still
  after 6 ticks without commands. Weapon changes and reloads go through the gameplay
  authority. A client never sends a position.
- **Snapshots (host to clients):** 20 a second by default (`--iron-line-snapshot-rate=N`,
  5 to 60), unreliable-ordered on channel 2: each soldier's position, velocity, yaw,
  pitch, crouch, flags (on floor, sprinting, aiming, alive), weapon, reload and switch
  time left, slot, and the last command the host applied for that player.
- **No ENet throttling:** every connection holds ENet's packet throttle at full
  (`network_manager.gd`, `throttle_configure` with deceleration 0).
  - By default, ENet drops a share of unreliable packets whenever the measured round
    trip jumps, for example on a busy PC or busy Wi-Fi. For a while it can drop all of
    them.
  - Here that dropped snapshots and commands, with gaps of up to 1.5 s: other players
    jumped at 25–216 m/s, and the host stopped moving a player. At about 25 KB/s per
    player, nothing was gained.
  - `lan_sync_test.gd` checks that the throttle never falls below full.
- **Prediction and correction:** a client moves its player at once and keeps what it
  predicted after each command (180 commands of history). When a snapshot says where
  the host put it after command N and that's more than 5 cm away, the client takes the
  host's position, velocity and crouch and replays the commands after N with
  `step_movement()`. The view glides over the difference (`add_view_correction()`), so
  ordinary corrections never jump the camera; over 3 m it's a jump.
- **Interpolation:** other players are shown about 100 ms behind the newest snapshot
  (two intervals at 20 a second), between the two snapshots around that time. The
  playback clock runs with real time, at most 10% faster or slower to keep that
  distance, and resets only after a stall of over 250 ms. Out-of-order snapshots are
  put in order; repeats and late ones are dropped; a gap from a lost one is
  interpolated across; with nothing new it carries on for up to 150 ms, then holds.
- **Reliable events:** spawning everyone (`_spawn_all`, when a client says it's
  ready, which covers clients that finish loading late), respawn positions
  (`_teleport`) and removal (`_despawn`).
- **Shooting:** added in Phase 5 (above). LAN matches have no bots yet (Phase 6) and
  don't pause.
- **Leaving:** a client that disconnects is removed on the host and on every client.
  When the host leaves, clients tear down the match and return to the games list.
  Rejoining a match in progress is refused (Phase 3), so a reconnect waits for the
  next match.

Measured on one computer (four Godot processes, `tools/lan_sync_test.gd`): 20
snapshots a second per client, about 6 KB/s per client down for four players, about
5.5 KB/s up per client (60 commands a second, each repeated three times), others shown
about 93 ms behind, no corrections in ordinary movement. Not measured on two real
Windows PCs yet.

## 1. Goals and limits

- Any player can host from inside the game. Others on the same local network find it
  or type its address. No internet, no external server.
- The host is the authority. Clients send what they want to do; the host decides what
  happens.
- **Single-player runs the same authority code** as a host, with no network.
- Up to 8 humans plus bots (the arena holds 10 soldiers today: `MatchSettings.MAX_BOTS`
  is 9, plus the player).
- Windows desktop first. The browser build stays single-player: LAN menus are hidden
  there (section 12).
- The same game version is required: hosts reject clients with another version
  (section 4).

---

## 2. Building blocks (Godot 4.4)

| Need | Godot feature | Notes |
|---|---|---|
| Transport | `ENetMultiplayerPeer` | `create_server(port, max_clients)`, `create_client(address, port)`; UDP; reliable and unreliable channels |
| Session | `SceneMultiplayer` (`multiplayer`) | signals `peer_connected`, `peer_disconnected`, `connected_to_server`, `connection_failed`, `server_disconnected` |
| Calls | `@rpc` | `"authority"` vs `"any_peer"`, `"call_local"`, `"reliable"` / `"unreliable"` / `"unreliable_ordered"`, channels |
| Spawning | `MultiplayerSpawner` with `spawn_function` | the game builds everything in code (verified: no `.tscn` per soldier), so use a custom spawn function with a data dictionary |
| State | `MultiplayerSynchronizer` | per soldier or projectile, with a `SceneReplicationConfig`; `replication_interval` / `delta_interval` |
| Discovery | `PacketPeerUDP` | `set_broadcast_enabled(true)`, `set_dest_address("255.255.255.255", port)` |
| Single-player | `OfflineMultiplayerPeer` | Godot's default peer; *assumption:* `multiplayer.is_server()` is true and `get_unique_id()` is 1 with it |

Ports (owner's choice, Phase 3): game `7777/udp`, discovery `7778/udp`. Both can be
changed with command-line arguments (`-- --iron-line-port=N --iron-line-discovery-port=N`).

*Assumption:* Windows Defender Firewall prompts the first time the game listens. The
player has to allow private networks, or neither host nor discovery works. Check it on
a clean Windows PC in Phase 3, and add a hint in the lobby when no host is found.

---

## 3. Who runs what

| System | Host (and single-player) | Client |
|---|---|---|
| Match rules: score, timer, result, spawn points, respawns | **runs** (`skirmish.gd` logic) | shows replicated state |
| Bots: brain, navigation, aim, firing | **runs** | shows bots like remote players |
| Damage, health, death, regeneration | **decides** | shows health; plays hit effects from events |
| Hitscan shots (player's) | **validates and traces** the shot request | predicts locally: muzzle flash, sound, tracer, ammo count |
| Projectiles: grenades, rockets | **simulates and explodes** | shows a copy from the spawn data; removes it on the host's explosion event |
| Ammo, reload, weapon switch, pickups | **authoritative** totals and timers | predicts locally; corrected by the host if they disagree |
| Own movement | validates (speed, steps, no walls) | **simulates** (keeps `player.gd` responsiveness) and sends its state |
| Camera, viewmodel, HUD, sound, input | its own player | its own player |
| Profile and XP | its own `profile.json` | its own `profile.json`, from the host's end-of-match line |

### Why client-run movement, validated by the host (recommendation)

- On a LAN, delays are a few milliseconds. Host-run movement with client prediction
  and correction is more work, for little gain over 10 ms.
- `player.gd` already does a full local character controller (stairs, crouch headroom,
  slopes). Re-simulating it on the host for every client doubles that work.
- The host checks each movement update against the soldier's maximum speed (sprint
  7.4 m/s), its last position and the world (a `test_move()` from the last accepted
  position). If an update fails, the host snaps the client back with a reliable RPC.
  This is enough for friends on a LAN; it isn't anti-cheat for strangers.

---

## 4. Connecting

### 4.1 Hosting (host)

1. The main menu gets a **"LAN"** entry (hidden on the web), with **Host game** and
   **Join game**.
2. **Host game** opens the match options (the existing `match_settings.gd` rows) plus
   a server name, and a "bots fill empty slots" switch.
3. `NetSession.host(port, max_players)`: `ENetMultiplayerPeer.create_server()`, then
   `multiplayer.multiplayer_peer = peer`.
4. `LanDiscovery.start_beacon(info)`.
5. The lobby shows the player list; the host can kick players and start the match.

### 4.2 Joining (client)

1. **Join game** lists hosts found by discovery (section 5), plus an **address** field
   (`192.168.1.20` or `192.168.1.20:7777`).
2. `NetSession.join(address, port)`: `create_client()`, with a 5 s timeout. The
   `connection_failed` signal or the timeout shows a clear message.
3. On `connected_to_server`, the client sends `hello` through
   `rpc_id(1, "hello", info)`, with `info = {game: "IronLine", version: config/version,
   protocol: N, name}`.
4. The host checks `game`, `version` and `protocol`. On a mismatch it sends a reason
   through `rpc_id(peer, "rejected", reason)` and disconnects the peer. Otherwise it
   assigns a seat and team and broadcasts the lobby.

### 4.3 Lobby state (host-owned, replicated)

```text
lobby = { host_name, match_settings, started: bool,
          seats: [ { peer_id, name, team, ready, is_bot } ... ] }
```

- Sent through a reliable `@rpc("authority")` on every change; clients only display it.
- **Joining mid-match: not in the first LAN version** (recommendation). The host's
  beacon says `started: true`, and joins are refused with "Match in progress". Added
  later as a stretch goal.

---

## 5. Discovery (UDP broadcast)

**Recommendation: a query-and-reply design.** It's more reliable than a host beacon
alone on computers with several network cards.

- **Client:** every second while the Join screen is open, broadcasts
  `IRONLINE_DISCOVER v1` to `255.255.255.255:7778`, and also to each interface's
  subnet broadcast address (`IP.get_local_interfaces()`).
- **Host:** a `PacketPeerUDP` bound to `7778` answers each query with a JSON packet,
  sent to the sender's address: `{game, version, protocol, name, mode, map,
  players, max_players, port, started}`.
- **Client:** lists replies by address. An entry disappears after 4 s without a
  reply. A host with another version is shown greyed out, with the reason.
- Packets are at most 512 bytes and checked with `JSON.parse_string()`; anything else
  is ignored.
- If nothing is found after 5 s, show: "No games found. Check that the host allowed
  Iron Line through the Windows firewall, or enter its address."

*Assumption:* broadcast to `255.255.255.255` works on typical home routers but is
often blocked on guest Wi-Fi and some corporate networks. The address field is the
fallback.

---

## 6. Spawning and synchronisation

### 6.1 Soldiers

- The host spawns every soldier (humans and bots) through one `MultiplayerSpawner`
  under the level, with `spawn_function(data)`. `data = {kind: "human"|"bot",
  peer_id, name, team, weapon, uniform, transform}`. Each machine builds its own
  node: its own player gets the first-person camera and controls; everyone else gets a
  third-person body (`bot_model.gd`, the toon soldier).
- Node names are deterministic (`Soldier_<seat>`), so RPC paths match on every
  machine.
- Multiplayer authority: own human soldier → that peer (movement state). Everything
  else → the host (1).

### 6.2 Replicated soldier state (`MultiplayerSynchronizer`)

| Property | Who writes | Rate | Mode |
|---|---|---|---|
| `position`, `yaw`, `aim_pitch`, `velocity` (for animation) | owner (the human's peer; the host for bots) | 30 Hz | unreliable_ordered |
| `crouch`, `sprinting`, `weapon_id`, `aiming` | owner | on change | reliable |
| `health`, `alive`, `team` | host | on change | reliable |

- Remote soldiers interpolate between the two latest states, about 100 ms behind, for
  smooth movement.
- Animation is chosen from the replicated state by the existing `bot_model.gd`
  `pose()` (idle, aim, run, crouch, death).

### 6.3 Events (RPCs)

| Event | From → to | Reliable | Contents |
|---|---|---|---|
| `request_fire` | client → host | unreliable_ordered (channel 1) | `shot_id`, `weapon_id`, eye position, aim direction, client time |
| `shot_fx` | host → all | unreliable | shooter, muzzle position, end points (tracers, impacts) |
| `hit_confirm` | host → shooter | reliable | `shot_id`, zone, damage, killed (hit marker) |
| `damaged` | host → victim | reliable | amount, from (red damage indicator) |
| `request_reload`, `request_switch`, `request_grenade` | client → host | reliable | weapon, aim |
| `ammo_state` | host → owner | reliable, only when it differs | mag, reserve per slot |
| `projectile_spawn` | host → all | through the spawner | kind, position, velocity, thrower |
| `explosion` | host → all | reliable | position, radius (effects, sound, shake) |
| `kill` | host → all | reliable | killer, victim, headshot (kill feed, scoreboard) |
| `match_state` | host → all | reliable, 1 Hz + on change | `team_kills`, `time_left`, scoreboard rows |
| `match_over` | host → all | reliable | result, scoreboard, **each peer's own end-of-match line** |

---

## 7. Combat authority

### 7.1 Hitscan

1. The client presses fire. Its weapon plays everything locally at once (muzzle flash,
   sound, recoil, ammo count), then sends `request_fire`.
2. The host checks:
   - the shooter is alive;
   - the weapon is carried, has ammo, and isn't reloading or switching;
   - fire-rate timing (`1 / fire_rate`, with a small tolerance);
   - the aim origin is within 0.5 m of the host's eye position for that soldier.
3. The host traces on its own world, through one shared function used by players and
   bots. That replaces the duplicated code in `weapon.gd` `_trace()` and `bot.gd`
   `_fire()` (verified duplication). Spread is rolled by the host's RNG, from the
   weapon state.
4. The host applies `take_damage()` and sends `hit_confirm`, `damaged`, `kill` and
   `shot_fx`.

**Lag compensation:** not in the first version (recommendation). On a LAN, round
trips are under about 10 ms, so a moving target is off by at most about 7 cm. If tests
show misses, add a 250 ms history of hitbox positions on the host and trace at
`server_time - rtt/2`.

### 7.2 Projectiles and explosions

- Grenades and rockets exist only as host simulations, using the existing
  `grenade.gd` and `rocket.gd`.
- Clients get a spawn with the start position and velocity, and run a visual-only copy
  with physics, but no `explode()`.
- When the host explodes it, it sends `explosion`. Clients remove their copy and play
  the effects at the host's position.
- `Explosives.explode()` runs on the host only. Its `add_shake()` for nearby players
  becomes part of the `explosion` event.

### 7.3 Ammo and reloads

- The host holds the real magazine and reserve per soldier. Clients predict them for
  the HUD.
- If a client fires with an empty magazine, the host refuses and sends `ammo_state`
  back.
- Reload: the client starts the animation and sends `request_reload`. The host runs
  the same timer (`reload_time` from `weapon_data.gd`), then sends `ammo_state`.

### 7.4 Health and respawn

- `take_damage()`, `_regen()` and `respawn_at()` run on the host.
- Clients receive `health` and `alive` through the synchronizer. On death, a human's
  client shows the existing death screen (`hud.gd`), driven by `alive` and the `kill`
  event.

---

## 8. Bots in LAN matches

- Only the host runs `bot_brain.gd` and the bot physics. That's the verified current
  behaviour, unchanged apart from target selection.
- **Verified:** `skirmish.gd` `enemies_of()` already includes every soldier in
  `soldiers`, so humans from other peers become valid targets once they are added to
  that list.
- Bot shots go through the same host trace as human shots (section 7.1).
- "Bots fill empty slots": the host tops up each team to the chosen size with bots. A
  human joining a seat replaces a bot (lobby only, before the match).
- Bot difficulty is chosen by the host and applies to all bots.

---

## 9. Match flow and scores

- The host's `skirmish.gd` runs the clock, scores and result unchanged, after
  generalisation. Today `player`, `player_kills` and `player_match_report()` assume a
  single human (verified). They become per-soldier `stats` (already present) plus a
  `report_for(soldier)` function.
- `match_state` replicates the scoreboard. `hud.gd` `match_status()` and the Tab
  scoreboard read the replicated state instead of the local skirmish.
- At `match_over`, the host sends each peer its own line. Each machine applies it to
  its own profile (OFFLINE_FIRST_ARCHITECTURE.md, section 5.6). **Built in Phase 7:**
  `_match_over` carries the result with the `match_id`, map, length and team scores,
  and an `xp` on each human row (none on bots). A client records only its own row,
  once (the `match_id` is checked against its history), with the XP clamped to what one
  match can earn. See PHASE_7_MATCH_PROGRESSION.md.
- No pause in LAN matches: Esc opens the menu, but the match keeps running.
- **Built in Phase 13 (maps, countdown, Domination):**
  - The host's map choice is validated against `map_catalog.gd`, and every client
    builds the same map. `LanLobby.PROTOCOL` is 4.
  - The countdown: `net_combat._countdown(seconds)` goes out reliably when a client is
    ready and while the countdown runs. Clients hold fire meanwhile, and the host
    refuses their fire (`combat off`) until it ends.
  - Domination's zones are ticked only by the host's `skirmish.gd`:
    - a change of owner goes out reliably (`_zones`);
    - the capture progress goes out 4 times a second, unreliably (`_zones_live`);
    - captures and neutralisations go out as numbered reliable events (`_zone_event`).
  - Clients only display them; a client's forged zone message is refused by the RPC
    mode.
  - Team scores in Domination are points, sent in the existing `_scores` message.
  - See PHASE_13_MAPS_AND_MODES.md.

---

## 10. Disconnects

| Situation | Host does | Clients do |
|---|---|---|
| A client leaves or times out (`peer_disconnected`) | removes the soldier (or swaps in a bot, if "bots fill slots" is on); keeps the scoreboard row marked "left"; broadcasts it | show "<name> left" in the kill feed |
| The host leaves, or the connection to the host drops (`server_disconnected`) | — | the match ends at once with "The host left". **Built (Phase 7):** nothing is recorded, no XP; it isn't counted as abandoned, since the player didn't leave. The host that left counts it as abandoned. |
| A client's connection fails while joining | — | clear message, back to the Join screen |
| The host quits from the menu | sends `match_over` with reason `host_quit` first, then closes the peer | same as "the host left", but with the final scoreboard |

ENet detects a lost peer after its timeout, about 5 to 30 s by default.
**Built (Phase 8):** `set_timeout(32, 6000, 10000)` on every LAN connection. With 2.5
to 5 s, a 2 s interruption dropped every client (measured with `lan_net_bench.gd`);
with 4 to 8 s, a 3 s one still did. At 6 to 10 s, 2 and 3 s interruptions are ridden
out, and a crashed computer is noticed after about 10 to 15 s. A game that closes
normally (Quit or the window's close button) sends its goodbye at once
(`network_manager.gd` `shutdown_now()`), so the others see it immediately; a client
leaving a running match that way counts it as abandoned.

**Loading (Phase 8):** a client that hasn't finished loading the match 30 s after it
starts is removed by the host with a message (its soldier would otherwise stand frozen
in the match), and leaves the lobby at once; a client the host never answers gives up
after 35 s with "Couldn't load the match". `NetMatch.load_timeout`.

---

## 11. Single-player through the same path

**Built in Phase 2:** `game_authority.gd` is the `Authority` below: `request_fire()`,
`request_reload()`, `request_switch()`, `request_grenade()`, `give_weapon()`,
`apply_damage()`, `explode()` and `respawn()`, with events (`shot_fired`, `impact`,
`damage_applied`, `soldier_died`, `soldier_respawned`, `grenade_thrown`, `exploded`)
for clients to replay. `local_input.gd` is the `LocalController`. Verified in
`authority_test.gd`: single player has an `OfflineMultiplayerPeer` with
`is_server()` true and id 1.

```text
Input (keyboard) ──► LocalController ──► Authority.request_fire(...) ──► Simulation
Input (network)  ──► rpc_id(1, ...)  ──► Authority.request_fire(...) ──► Simulation
Bot brain        ───────────────────────► Authority.request_fire(...) ──► Simulation
```

- In single-player, the default `OfflineMultiplayerPeer` makes the local game the
  authority (unique id 1). `Authority` functions are called directly; RPCs that are
  `call_local` also run locally (*assumption*; check it in Phase 2).
- The same tests drive single-player and the host: `match_test.gd` keeps passing
  unchanged through Phases 2 to 7. That's a completion criterion for each phase.

---

## 12. Browser

- **Assumption, from Godot's documentation:** web exports can't use
  `ENetMultiplayerPeer` or `PacketPeerUDP` (browsers have no UDP sockets).
- The LAN menu entries are hidden when `OS.has_feature("web")`.
- No networking code runs at start-up, so the browser build keeps working.
- Check: export the web build each phase, as CI already does, and run a single-player
  match in a browser (Playwright smoke check, as done in earlier phases).

---

## 13. Testing strategy

| Level | How | Runs in CI |
|---|---|---|
| Unit | authority functions called directly with fake soldiers (fire, damage, ammo, scores) | yes |
| Single-player regression | the existing `smoke_test.gd`, `bot_test.gd`, `match_test.gd`, `weapons_test.gd`, `progress_test.gd` | yes |
| Loopback LAN | two or three headless Godot processes on one machine: host on `127.0.0.1`, clients join; scripted players move, shoot and throw; checks on both sides (positions within tolerance, damage only from the host, the same scoreboard) | yes (new `lan_test.gd`, with a `--role host/client` argument) |
| Discovery | host and client processes on one machine; broadcast to `127.255.255.255` or the loopback address | yes, if the CI runner allows broadcast; otherwise manual |
| Disconnects | kill the client process, then the host process, mid-match; check the other side's handling | yes (loopback) |
| Soak | a 20-minute 4v4 with bots and 2 scripted clients; no errors, steady memory | nightly or manual |
| Real LAN | two Windows PCs: host, discovery, firewall prompt, 8 players with bots | manual checklist (Phase 8) |

- Network conditions: ENet can't add latency itself. Test with Windows
  `clumsy` (manual), or a small relay in the test that delays packets (stretch goal).
- Every test uses its own `Settings.file` and profile files, as the current tests do
  (verified pattern).

---

## 14. Open questions

1. Join mid-match: later phase or never?
2. Friendly fire switch for LAN matches?
3. What does a client earn when the host leaves? (OFFLINE_FIRST_ARCHITECTURE.md
   section 6, item 3.)
4. Maximum players: 8 humans, or the arena's 10 soldiers?
5. Voice or text chat: out of scope unless requested.
