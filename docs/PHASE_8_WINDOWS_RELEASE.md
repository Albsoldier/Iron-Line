# Phase 8: Windows LAN stability and release preparation

Branch `claude/phase-8-windows-release`, from `main` at `9b9484b` (Phase 7 merged).
Version **0.1.0**. Nothing is published, uploaded, signed or deployed.

**What was and wasn't tested.** All testing below ran in a Linux cloud container:
- automated tests with separate Godot processes on 127.0.0.1;
- a UDP relay that simulates network conditions;
- structural checks of the Windows files.

**No physical Windows PC was available.** Wine couldn't run in the container either
(even `wine cmd` aborts), so `IronLine.exe` and `IronLineLauncher.exe` themselves were
never executed. The exported game data (`IronLine.pck`) was run outside the editor
with the Godot 4.4.1 Linux runtime. Section 9 is the checklist for real PCs.

## 1. Owner decisions for this phase

- **Launcher:** an adapted copy of the Last Light launcher, in `launcher/` in this
  repository:
  - renamed for `IronLine.exe`, with product id `iron-line`;
  - its own icon and a system font;
  - it trusts no signing key yet;
  - Last Light's repository is untouched.
- **Version:** 0.1.0, the first release, stamped into `IronLine.exe`.

## 2. Release package

`tools/package_windows.sh` writes `build/release/`:

| File | What it is |
|---|---|
| `IronLine-0.1.0-windows.zip` (70.4 MB) | **the download for players**: the portable folder below |
| `IronLine-0.1.0-windows-x86_64.zip` (37.1 MB) | the update package: `IronLine-0.1.0-windows-x86_64/` with `IronLine.exe`, `IronLine.pck`, `README.txt`. What the launcher's updater installs; Repair accepts it too. |
| `manifest.json` | version manifest: version, date, release notes, the update package (size, SHA-256, URL if `--base-url` is given), and each game file (size, SHA-256) |
| `SHA256SUMS` | checksums of both ZIPs and the manifest |
| `RELEASE_NOTES.txt` | the notes |

Portable folder, `IronLine-0.1.0-windows/`:

```
IronLine.exe              97.5 MB   the game (Godot 4.4.1 runtime, version 0.1.0 stamped)
IronLine.pck               4.3 MB   the game data
IronLineLauncher.exe      97.5 MB   the launcher (its own version 0.1.0 stamped)
IronLineLauncher.pck       0.1 MB
manifest.json                       this version's checksums (the launcher's Verify)
README.txt  INSTALL.txt  LAN_GUIDE.txt  RELEASE_NOTES.txt   (Windows line endings)
CREDITS.md                          art, sound, engine credits
LICENSES/GODOT_LICENSE.txt          the Godot Engine's MIT licence
LICENSES/GODOT_THIRD_PARTY_NOTICES.txt   the engine's third-party components and licences
```

**Left out:**
- the Git repository;
- source and test scripts (`tools/*` is excluded from both exports);
- development tools, `server/`, keys, credentials and temporary files.

**Checks.** `tools/release_check.py` reads the file lists inside both `.pck` files and
refuses:
- `tools/`, `server/`, `.pem`, `.env` and `export_credentials` entries;
- a real private key anywhere (the engine's own PEM header strings are allowed);
- a Worker address, source files and hidden files.

The package script itself checks:
- both ZIPs are intact (`unzip -t`);
- their exact contents;
- the game files inside the portable ZIP against the manifest;
- the update ZIP's size and SHA-256 against the manifest;
- that `IronLine.exe` says the version being packaged.

**Reproducibility.** Each build produces different hashes, from export timestamps in
the `.pck` and the executables. So never publish two builds as the same version; the
published one is the one whose `SHA256SUMS` is kept.

## 3. Launcher integration (`launcher/`)

What it does:
- Play, the installed version (read from `IronLine.exe`'s version stamp), update status
  and progress, and clear error messages. These come from the Last Light launcher,
  unchanged apart from names and colours.
- **Verify** (new): compares `IronLine.exe` and `IronLine.pck` (size, SHA-256, the
  `.exe`'s version) with `manifest.json` beside the game, or with the launcher's
  record of the last version it installed.
- **Repair...** (new): the player chooses the release ZIP (portable or update package).
  - Only the two game files are taken from it.
  - Both must match the manifest before and after unpacking.
  - Then the updater's own install runs: journal, checked backup, swap, check, and a
    rollback on failure.
  - A missing file is put in place first.
  - Refused: another version, unsafe paths, a non-release or non-ZIP file. Nothing
    changes in those cases.
- **When no update server is configured** (the normal state now), the launcher:
  - says so calmly;
  - shows the installed version's notes from `manifest.json`;
  - explains how to update by hand.

**Updates.** The updater (download, SHA-256, ZIP checks, backup, journal, recovery) is
kept as it was. It stays off until three things exist:
- an update host: `IRON_LINE_MANIFEST_URL` and `IRON_LINE_DOWNLOAD_HOSTS` at build time;
- an Iron Line signing key pair: the public key in `launcher/keys/manifest_public.pem`;
- a tool to sign manifests.

None of these exist; see the blockers.

**Player data.** It is never touched. The launcher writes only `IronLine.exe` and
`IronLine.pck` in the game folder (plus temporary copies) and its own
`%APPDATA%\IronLineLauncher`.

**Unusual paths.** Paths with spaces and non-English characters were tested:
- `Jeux Été/Iron Line 游戏 0.2` in the repair test;
- `Program Files Été/Iron Line 鉄線` in the real-package check;
- the launcher starts the game with `OS.create_process` on the full path, with no shell
  and no quoting.

**Tests** (`launcher/tools/`, all in CI):

| Test | Result |
|---|---|
| `run_launcher_test.sh` (window, states, Play once) | 17/17 |
| `run_update_test.sh` (downloads, bad packages, rollback, player data untouched) | 35/35 |
| `run_reliability_test.sh` (crashes mid-install, recovery) | 21/21 |
| `run_repair_test.sh` (new: Verify and Repair) | 19/19 |
| `package_check.gd` (new: the real package) | 9/9 |

`package_check.gd` covers:
- the installed version;
- Verify on the real package;
- a damaged `.pck` repaired from both real ZIPs;
- the real manifest valid for the launcher;
- the real update package passing every check the updater makes before installing.

Removed from the copy: Last Light's signing tests and their fixtures, which depend on
Last Light's release tool, and two measurement scripts.

## 4. Installing and updating

These are the player's instructions, as shipped in `INSTALL.txt`:
- **Install:**
  1. Extract `IronLine-0.1.0-windows.zip` anywhere.
  2. Open `IronLineLauncher.exe` (or `IronLine.exe`).
  3. SmartScreen asks once, because the program isn't code-signed: More info > Run
     anyway.
  No Godot, tools or internet are needed. Requirements: Windows 10/11 64-bit and OpenGL
  3.3.
- **Update (for now):** close the game, then extract the new ZIP over the folder.
  - Saves are in `%APPDATA%\IronLine`, never in the game folder, so they are kept.
  - A newer version migrates an older profile and keeps the original
    (`profile.v1.json`, `profile.v2.json`).
- **Reinstall:** deleting or replacing the game folder never touches the profile
  (checked: `release_check.py` confirms the user-data folder is `IronLine`, and the
  package holds no save files).
- **Uninstall:** delete the folder; optionally delete `%APPDATA%\IronLine` and
  `%APPDATA%\IronLineLauncher`.

## 5. LAN hosting and joining

The player guide is `LAN_GUIDE.txt`; the design is `docs/LAN_MULTIPLAYER_PLAN.md`.
- **Host:** LAN game > Host a game, set the match, then Start match.
- **Join:** pick the game from the list, or type the host's address.
- **Ports:** UDP 7777 (game) and 7778 (discovery).
- **Firewall:** allow Iron Line on **private** networks.
- **Capacity:** 12 soldiers per match (unchanged; the measurements below gave no
  reason to change it) and 10 players per lobby.

### Stability fixes made in this phase (found by the new tests)

| Problem | Fix |
|---|---|
| A client that never finished loading left a soldier frozen in the match for everyone (a free target) | The host removes it 30 s after the start with a message, and it leaves the lobby at once. A client the host never answers gives up after 35 s ("Couldn't load the match: the host didn't answer"). `NetMatch.load_timeout`. |
| A removed (kicked) player stayed in the lobby until ENet's timeout, so the next match planned bots around a ghost player | `LanLobby.kick()` removes them from the lobby at once |
| After a free-for-all, changing to team deathmatch was checked against everyone's free-for-all teams: a valid 5v5 with 5 players was refused ("Too many soldiers: 5 players and 8 bots") | The check uses the teams the new mode gives (`LanLobby.with_teams()`) |
| Closing the window (or Quit) mid-match said nothing to the others (they waited for a timeout) and didn't count the match as abandoned | `main._before_quit()`: abandoned +1, `network.shutdown_now()` sends the goodbye at once, settings saved. The host now removes a closed client instantly instead of after 7 s. |
| A 2 s network interruption (Wi-Fi hiccup) dropped every client (ENet timeout 2.5–5 s) | ENet timeout 6–10 s: 2 s and 3 s outages are ridden out (measured). Cost: a *crashed* computer is noticed after about 10–15 s instead of 7–9 s. |

### Clearer messages

| Situation | Message |
|---|---|
| Can't connect | "Couldn't connect to <address>. Check the address, that the host's lobby is still open, and that Windows Firewall allows Iron Line on private networks on both computers." |
| Lobby full | "The game is full: the lobby has room for N players." |
| Failed to load | the two loading messages above |
| Unable to save | "Your progress couldn't be saved: Iron Line can't write to its save folder (%APPDATA%\IronLine). Check the disk isn't full and the folder isn't read-only." |

Unchanged, and already clear:
- no games found;
- the host closed the game / lost the connection;
- different game versions;
- the match is full;
- a match in progress.

The main menu shows the version (`v0.1.0`), verified in the browser build.

## 6. Save compatibility

| Requirement | Evidence |
|---|---|
| Existing profiles load; XP, ranks and history are kept | `profile_store_test.gd` (50 checks): v1 → v3 and v2 → v3 fixtures, no double scaling, originals kept, newer versions read-only |
| Corrupted saves recover | `profile_store_test.gd`: truncated file → `.bak`, interrupted write → `.tmp`, daily backups |
| Updating doesn't delete saves | `run_update_test.sh` `player_data_untouched`: a stand-in `%APPDATA%\IronLine` byte for byte unchanged after updates and rollbacks; `run_repair_test.sh` the same after repairs |
| Reinstalling doesn't overwrite profiles | saves live only in the user-data folder (`IronLine`, checked inside the `.pck`); the package contains no save files |
| Each PC keeps its own profile | every LAN test runs each computer with its own profile file; results are recorded once on each (`lan_results_test.gd`, `lan_stability_test.gd`) |

No save format changed in this phase.

## 7. Performance

Measured on one Linux container, with every process on localhost (headless, so client
CPU includes no rendering).

**Match sizes** (`lan_bots_bench.gd`, normal LAN, 10 s of play):

| Players + bots | Host CPU | Host physics ms/frame (avg, p95) | Bot AI ms/s | Host → each client | Interp. delay |
|---|---|---|---|---|---|
| 2 + 0 | 12% | 1.5, 3.0 | 0 | 4.2 KB/s | 93 ms |
| 2 + 4 | 20% | 4.3, 7.8 | 8.1 | 12.2 KB/s | 82 ms |
| 2 + 8 | 26% | 5.6, 9.3 | 14.3 | 19.7 KB/s | 92 ms |
| 4 + 6 | 27% | 5.5, 8.1 | 12.4 | 19.2 KB/s | 80 ms |
| 5 + 7 (12, the maximum) | 31% | 5.8, 9.9 | 13.7 | 24.9 KB/s | 79 ms |

At the match end:
- the host's work takes 7–9 ms, its save about 1.7 ms;
- the result message is 0.8–3 KB per client;
- clients show it within 15–35 ms.

**Network conditions** (`lan_net_bench.gd` with `udp_netem.py`, 4 players + 4 bots):

| Condition | Startup | Host CPU | Client CPU | Host → client | Client → host | Interp. delay | Bot shown (p95 m/s, error) | Result reaches a client |
|---|---|---|---|---|---|---|---|---|
| normal LAN | 311 ms | 22% | 19% | 15.3 KB/s | 6.2 KB/s | 88 ms | 4.2, 0.00 m | 17 ms |
| +50 ms round trip | 373 ms | 23% | 20% | 15.4 | 7.4 | 91 ms | 3.9, 0.00 m | 73 ms |
| +100 ms round trip | 417 ms | 23% | 20% | 15.4 | 7.4 | 92 ms | 4.0, 0.00 m | 122 ms |
| 3% packet loss | 593 ms | 22% | 19% | 15.6 | 6.7 | 59 ms | 4.7, 0.00 m | 33 ms |
| +100 ms and 3% loss | 401 ms | 23% | 20% | 15.4 | 7.4 | 92 ms | 3.7, 0.01 m | 123 ms |
| 2 s outage | 283 ms | 22% | 19% | 15.3 | 6.8 | 71 ms | 3.3, 0.00 m | 18 ms: **all clients stayed in** |
| 3 s outage | 345 ms | 23% | 19% | 15.4 | 6.8 | 61 ms | 3.8, 0.00 m | 26 ms: **all clients stayed in** |
| 12 s outage (beyond the timeout) | 322 ms | 21% | n/a | n/a | n/a | n/a | n/a | clients ended cleanly with "Lost the connection to the host."; the host kept hosting with no leftover soldiers |

How to read the table:
- **Bot shown:** the p95 speed is how smoothly a client draws a bot (a bot runs at about
  5 m/s). The error is the distance from the host's own recent positions.
- **Startup:** from the host pressing Start to every client being in the match.
- **Own corrections:** a client's corrections to its own predicted player stayed at 0
  to 0.2 a second; the largest was 2.7 m, right after an outage.

**Limitations:**
- one machine, the processes competing for its CPU;
- no Wi-Fi;
- the relay delays both directions equally;
- 12 soldiers was measured with 5 humans, not 12 PCs.

## 8. Automated test results (this phase's final code)

| Suite | Result |
|---|---|
| smoke | passed, 83 checks |
| bot | passed, 39 |
| match | passed, 44 |
| weapons | passed, 41 |
| progress | passed, 33 |
| profile_store | passed, 50 |
| authority | passed, 69 |
| results | passed, 69 |
| net_sync_unit | passed, 17 |
| lan | passed, 105 (one check now accepts the longer "The game is full: …" text) |
| lan_process | passed, 15 |
| lan_sync | passed, 71: 7 runs in a row (see below) |
| lan_combat | passed, 77 |
| lan_bots | passed, 58 |
| lan_results | passed, 53 |
| **lan_stability** (new) | passed, 60: 4 runs with the final settings |
| launcher | 17/17 |
| update | 35/35 |
| reliability | 21/21 |
| repair (new) | 19/19 |
| package check (new) | 9/9 |
| `release_check.py` | ok |
| the exported `.pck` run outside the editor | no errors |
| `server/` `npm test` | 12/12 |
| Windows export (stamped `IronLine.exe` and `IronLineLauncher.exe`, 0.1.0) | succeeded |
| Web export | succeeded |
| browser single player | Playwright: menu shows `v0.1.0`, a match starts and fires, no console errors |

**`lan_stability_test.gd`** covers:
- a full lobby (4), and a fifth computer refused with a message;
- a player leaving the lobby;
- no duplicate players;
- a client's game **killed** mid-match: removed in about 14 s, bots unchanged, the
  match carries on;
- a client leaving at the moment the match ends: recorded once;
- a slow-loading client (3 s): gets in late, sees everyone, no duplicate spawns;
- a client that never loads: removed after the load timeout, with a message;
- a client killed while loading: removed;
- no orphaned soldiers;
- consecutive matches with bots: clean bot ids, one record each;
- a client **closing the game** mid-match: removed at once, abandoned +1 on its
  computer;
- the host leaving: clients back in single player, nothing left running.

**Intermittent failure investigated.** In Phase 7, `lan_sync_test`'s "A walks at walking
speed" check failed once in 5 runs (A moved 2.0 m instead of more than 2.5 m).
- **Likely cause** (likely, not proven, since the failure was rare): the test picked A's
  direction with thin rays from A's centre, but A's capsule is about 0.8 m wide, so it
  could catch a corner or another player the rays missed.
- **Fix:** the test now sweeps a sphere of A's width.
- **Result:** 7 passes in a row since. No timeout was raised.

**CI.** The CI job now runs:
- `lan_stability_test`;
- the version-stamped Windows builds of the game and the launcher;
- the four launcher test scripts;
- the package, `release_check.py`, `package_check.gd`;
- an outside-the-editor run of the exported `.pck`.

It uploads `iron-line-windows-release` (the ZIPs, manifest, checksums and notes). The
job's time limit went from 30 to 55 minutes. These new CI steps were run locally
exactly as written; they haven't run on GitHub yet.

## 9. Testing on physical Windows PCs (not done: checklist)

Needed: two Windows 10/11 PCs on the same private network (wired or the main Wi-Fi,
not guest), and the CI artifact `iron-line-windows-release` or a local
`build/release/`.

1. **Install.** On each PC, extract `IronLine-0.1.0-windows.zip` into a folder with
   spaces, e.g. `C:\Games\Iron Line`.
   - Start `IronLineLauncher.exe`. Expected: SmartScreen once; Installed 0.1.0; the
     calm "Automatic updates aren't set up yet" text; release notes shown.
   - Press **Verify**. Expected: "installed correctly".
2. **Play** from the launcher. The game starts and the main menu shows `v0.1.0`. Quit;
   the launcher's Play button comes back.
3. **Firewall.**
   - PC 1: LAN game > Host a game. Expected: the firewall prompt; allow Private.
   - PC 2: LAN game. Expected: PC 1's game in the list within a few seconds.
     If it isn't there, join by the address PC 1 shows.
4. **Lobby.**
   - PC 2 joins; both see two players.
   - The host changes mode, team size and bots; PC 2 sees the changes.
   - PC 2 can't change them.
5. **Matches.** For each, start the match and play to the end; both see the same
   results, and each PC's Profile shows its own XP and history:
   1. 2 players, bots off;
   2. 2 players + 4 bots (3v3);
   3. 2 players + 8 bots (5v5);
   4. (with 4 PCs) 4 players + 6 bots;
   5. (with 5 PCs) the 12-soldier maximum.
   After each, PC 2 presses Return to lobby and the host presses Play again: a new
   match starts.
6. **Disconnects.**
   - PC 2 closes the window mid-match: the host shows it left at once.
   - PC 2 rejoins and plays a match.
   - Pull PC 2's network cable for 2 to 3 s: it stays in.
   - For about 15 s: it gets "Lost the connection to the host" and the host's match
     carries on.
   - The host quits mid-match: PC 2 gets "The host closed the game." and is back in
     single player.
7. **Saves.**
   - Close everything, extract the same ZIP over the folder (Replace), start again:
     profiles unchanged.
   - Rename `IronLine.pck`, then Verify: a problem is found. Repair... with the ZIP:
     fixed.
8. **Different version.** Run a build with another version number on one PC (for
   example a CI build of another branch). Joining is refused with the version message.
9. **Paths.** Copy the folder to a path with non-English characters (e.g.
   `C:\Jeux\Été`); Play and Verify still work.

Record the results (pass, fail, notes) in this file under a new "Physical testing"
heading.

## 10. Known limitations

- **No physical Windows testing yet;** Wine couldn't run here either. The `.exe` files
  are checked structurally only: PE version stamp, icon, product name.
- **Not code-signed:** SmartScreen warns once, and some antivirus programs may flag an
  unsigned Godot executable.
- **No automatic updates yet:** there is no update host, signing key or signing tool
  for Iron Line.
- **Crash detection:** a crashed or unplugged computer is noticed after about 10–15 s.
  A normal close is noticed instantly.
- **No host migration:** if the host leaves, the match ends for everyone.
- **Not reproducible:** builds aren't byte-for-byte reproducible.
- **No soak test:** a 20-minute soak (from the roadmap) wasn't run. The longest
  automated session is about 3 minutes, with 8 matches across the tests.
- **Measurements:** all from one machine (see section 7).

## 11. Remaining release blockers

1. **Testing on real Windows PCs** (section 9): install, launcher, LAN discovery through
   the Windows Firewall, matches, disconnects.
2. **Signed updates (optional for a ZIP-only 0.1.0):** to enable the launcher's
   updates, the owner needs to:
   - create an Iron Line signing key pair on their own PC, and put only the public key
     in `launcher/keys/`;
   - set up a download host;
   - get a manifest-signing tool (Last Light's `release.mjs` could be adapted; not
     done).
3. **Code signing certificate (optional):** to avoid SmartScreen warnings.
4. **The owner's approval** to publish 0.1.0, and where to publish it: a ZIP on a site,
   itch.io, or the update host.
