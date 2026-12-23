# Iron Line: checklist for the first public Windows release

For the first public release of Iron Line on Windows, starting from release
candidate 1 (version **0.2.0**, Phase 14). Work through it in order. Tick each item
and write the result next to it (pass, fail, notes, who, date).

**Mark of automation:**
- **[auto]:** the cloud session or CI can do it.
- **[PC]:** needs a physical Windows computer and a person.
- **[owner]:** a decision or an action only the owner takes (keys, approvals,
  publishing).

Nothing in this checklist publishes anything until section 8, and section 8 needs the
owner's explicit approval for each step.

## 1. Code and version

- [ ] **[auto]** `main` is at the commit to release, with a clean working tree, and
      the release branch is merged.
- [ ] **[auto]** `config/version` in `game/project.godot` is the release version:
      three numbers, higher than anything published before. No version number is
      ever reused: if the candidate changes after testing, the next one is 0.2.1.
- [ ] **[auto]** `release/RELEASE_NOTES.txt` describes this release. For the final
      release, remove the "Release candidate" line.
- [ ] **[auto]** The launcher's own version (`launcher/project.godot`) is unchanged
      unless the launcher changed.
- [ ] **[auto]** `CREDITS.md` lists every third-party asset, and all are CC0 or
      clearly licensed.

## 2. Automated tests (all must pass)

- [ ] **[auto]** CI is green on the release commit: the server tests, "Smoke test and
      exports" (every game test suite, the web export, the Windows build, the launcher
      tests, the package check) and the screenshots.
- [ ] **[auto]** Locally, the same suites one after another (they are listed in
      `CLAUDE.md`), including `maps_modes_test.gd`, `release_test.gd` and every
      `lan_*_test.gd`.
- [ ] **[auto]** `tools/map_soak.gd -- --seconds=300`: 0 problems on every map and
      mode.
- [ ] **[auto]** `tools/lan_soak.gd -- --minutes=20`: no disconnects, every result
      delivered, host memory flat.
- [ ] **[auto]** `tools/perf_bench.gd`: no growth over the consecutive matches.

## 3. Build and package

- [ ] **[auto]** Build: `tools/build_windows.sh release`, then
      `tools/build_launcher_windows.sh release`, then `tools/package_windows.sh`.
      The version is stamped into `IronLine.exe` and `IronLineLauncher.exe`; the
      package script refuses a mismatch.
- [ ] **[auto]** `python3 tools/release_check.py build/release/IronLine-<v>-windows`
      prints `release check: ok`: no `tools/`, `server/`, keys or credentials inside.
- [ ] **[auto]** The launcher's `package_check.gd` passes 9/9.
- [ ] **[auto]** The exported `IronLine.pck` starts headless with no errors. The
      benchmark from the exported files loads every map, in both looks.
- [ ] **[auto]** Keep `manifest.json`, `SHA256SUMS` and `RELEASE_NOTES.txt` with the
      release records.
- [ ] **[owner]** Decide whether the official build is made in CI (the
      `iron-line-windows-release` artifact) or on the owner's PC, and use that one
      build for every test below. Never test one build and publish another.

## 4. Installation [PC]

Test on at least two Windows 10/11 PCs, ideally:
- one with a dedicated graphics card (NVIDIA or AMD);
- one with integrated graphics (Intel).

- [ ] **Clean install:** extract `IronLine-<v>-windows.zip` into a new folder with
      spaces in its path (e.g. `C:\Games\Iron Line`).
      - [ ] `IronLineLauncher.exe` starts. SmartScreen asks once (not code-signed): More
            info, then Run anyway.
      - [ ] The launcher shows the installed version `<v>` and the release notes.
      - [ ] **Verify:** "installed correctly".
- [ ] **First start** from the launcher's Play:
      - [ ] the game shows the main menu with `VERSION <v>`;
      - [ ] the graphics preset chosen for this PC is sensible;
      - [ ] no error dialogs.
- [ ] **Offline:** with the network unplugged or Wi-Fi off, the game starts and a
      single-player match plays to the end. Nothing asks for an account or the
      internet.
- [ ] **Existing player data:** on a PC that ran an earlier build, the profile (XP,
      rank, history) and settings are kept. `%APPDATA%\IronLine` still holds
      `profile.json`, its backups, and any `profile.v1.json` or `profile.v2.json` from
      an older format.
- [ ] **Update by ZIP:** extract the new ZIP over an older install (Replace). The
      profile and settings are unchanged, and the launcher shows the new version.
- [ ] **Repair:** rename `IronLine.pck`, then Verify: a problem is found. Repair
      with the ZIP fixes it.
- [ ] **Unusual path:** the folder copied to a path with non-English characters
      (e.g. `C:\Jeux\Été`): Play and Verify still work.
- [ ] **Uninstall:** delete the folder. Player data stays in `%APPDATA%\IronLine`;
      this is documented in INSTALL.txt.

## 5. Single player [PC]

- [ ] **Each map** (Compound, Industrial District, Woodland Outpost) in team
      deathmatch and in Domination, at least one full match each, to the score limit
      or the time limit:
      - [ ] the countdown;
      - [ ] the zones;
      - [ ] the results screen;
      - [ ] XP added in Player Profile.
- [ ] **Free-for-all** on one map.
- [ ] **Bot difficulty:** Easy is clearly easier than Nightmare.
- [ ] **Training Ground:** every weapon, the movement course.
- [ ] **Movement:** walking, sprinting, jumping, crouching, stairs, tower stairs (on
      the Woodland Outpost), and inside the warehouses (on the Industrial District).
      Never stuck, never through a wall or the ground.
- [ ] **Weapons:** reloading, switching, ammunition counts, grenades, and the
      launcher pickup.
- [ ] **Health:** damage, death, respawn, health regeneration. (There is no
      stamina.)
- [ ] **Menus:**
      - [ ] the pause menu: Resume, Settings, Controls, Leave Match, Main Menu;
      - [ ] Continue after Main Menu;
      - [ ] after Leave Match, Continue is gone.
- [ ] **Settings:** every setting changes something and is still set after a restart:
      - [ ] graphics: Low, Medium, High, Ultra; the upgraded and classic looks;
      - [ ] video: fullscreen, window size, V-Sync;
      - [ ] audio: every volume, mute;
      - [ ] controls: sensitivity, field of view, invert.
- [ ] **Resolutions:** play once at 1920 x 1080 and once at the PC's other common
      size. The menus and HUD fit, nothing is clipped.
- [ ] **Long play:** at least 20 minutes of continuous play, several matches back to
      back. No slow-down, no growing memory in Task Manager, no crash.

## 6. LAN multiplayer [PC]

Two (better: three or more) PCs on the same private network (wired or main Wi-Fi,
not a guest network). Follow `release/LAN_GUIDE.txt`.

- [ ] **Firewall:** the first time a PC hosts, Windows asks. Allow on Private
      networks.
- [ ] **Discovery:** the other PC sees the host's game within a few seconds. If it
      doesn't, joining by the address the host shows works.
- [ ] **Lobby:**
      - [ ] players and teams are shown;
      - [ ] the host changes map, mode, team size, bots and limits, and everyone sees
            the change and the map preview;
      - [ ] a client can't change them.
- [ ] **Team deathmatch with bots** on each map, played to the end. On both PCs:
      - [ ] the same players and bots, moving smoothly;
      - [ ] the same scores and timer;
      - [ ] hits, deaths and respawns;
      - [ ] the same results;
      - [ ] each PC's own XP in its profile.
- [ ] **Domination** on each map. Both PCs see the same:
      - [ ] zone colours (each from its own side);
      - [ ] capture progress, contested zones and capture announcements;
      - [ ] points;
      - [ ] winner.
- [ ] **Maximum size:** the 12-soldier maximum (as many PCs as available, bots fill
      the rest) for a whole match.
- [ ] **Consecutive matches:** Return to lobby, then Play again, three times in a
      row. No duplicates and no missing players.
- [ ] **Disconnects:**
      - [ ] a client closes the game mid-match: the host shows it left, and the match
            goes on;
      - [ ] it rejoins and plays the next match;
      - [ ] network cable out for 2 to 3 s: it stays in;
      - [ ] network cable out for about 15 s: "Lost the connection to the host", and
            the match goes on for the others;
      - [ ] the host quits mid-match: clients get "The host closed the game." and are
            back in single player.
- [ ] **Version mismatch:** a build with a different version can't join, with a clear
      message.
- [ ] **Long play:** at least 20 minutes of continuous LAN play with bots. No
      disconnects, no desynchronisation, no crash.

## 7. Performance [PC]

On each test PC:

- [ ] **Run the benchmark** and attach its report (saved in `%APPDATA%\IronLine`):

  ```
  IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-map=all
  ```

- [ ] **Targets:** the default preset holds 60 FPS on a mid-range PC, and Low holds
      it on integrated graphics. If not, note which map and view.
- [ ] **Task Manager:** memory doesn't grow over consecutive matches, and video
      memory (GPU tab) stays within the card's memory on Ultra.
- [ ] **Looks:** on High and Ultra, textures are sharp near and far, with no
      shimmering on the ground. The Woodland Outpost's mist and trees, and the
      Industrial District's warehouses and distant town, look right.

## 8. Publishing [owner]

Only after sections 1 to 7 pass, and only with the owner's explicit approval for each
step.

- [ ] **[owner]** Decide where Iron Line is published (a website download, itch.io,
      or an update host for the launcher) and the release date.
- [ ] **[owner]** Optional, for the launcher's automatic updates:
      - [ ] create an Iron Line signing key pair on the owner's own PC, never in the
            repository or a cloud session;
      - [ ] commit only the public key to `launcher/keys/`, through a reviewed change;
      - [ ] set up a download host;
      - [ ] prepare a manifest-signing tool. (Last Light's `release.mjs` could be
            adapted; not done.)
      - [ ] Until all of these exist, updates are by ZIP only, which is what the 0.2.0
            launcher expects.
- [ ] **[owner]** Optional: a code-signing certificate, to avoid SmartScreen
      warnings.
- [ ] **[owner]** For the final release (not a candidate):
      - [ ] set the final version, for example 0.2.0 if candidate 1 is approved
            unchanged;
      - [ ] update the release notes;
      - [ ] rebuild, and rerun sections 2 and 3.
- [ ] **[owner]** Upload the portable ZIP (and the update ZIP, manifest and
      checksums if using the launcher's updates). Never overwrite a published
      version.
- [ ] **[owner]** Download the published ZIP back and compare its SHA-256 with
      `SHA256SUMS`.
- [ ] **[owner]** Install from the published download on a clean PC (section 4)
      before announcing it.
- [ ] **[owner]** The web build, if it is published too: export it separately (CI
      does), and check it in Chrome, Firefox and Edge on a desktop. Deploying it is a
      separate decision.

## 9. After release

- [ ] Tag the release commit (for example `v0.2.0`) and keep the release records:
      manifest, checksums, notes, test results.
- [ ] Record the test results of sections 4 to 7 in `docs/` (a "Physical testing"
      section of the phase report).
- [ ] Open issues for anything found but not fixed, with the build it was found in.
