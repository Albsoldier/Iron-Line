# Phase 11: Sound effects and battlefield atmosphere

Branch `claude/phase-11-audio-atmosphere`, from `main` at `1d5b00f` (after Phase 9).
Phase 10 was skipped on purpose: the soldier models and animations are unchanged.
Windows is the primary platform, the browser secondary.

## Summary

- **Sounds:** every sound is now a set of real files, with 2 to 8 variations for the
  frequent ones. There are separate Windows and browser sets.
  - New: footsteps on dirt and on concrete; bullet impacts on concrete, metal and
    dirt; distant versions of gunfire and explosions; recorded reload, pump, bolt
    and equip mechanisms; button clicks; and notifications for match start, match
    end and promotion.
- **Spatial audio:** world sounds are 3D, with distances that suit each kind of sound.
  Far sounds lose their high end, and sounds inside the Compound's building get a
  little reverb.
- **Ambience:** wind with occasional gusts outdoors; room tone indoors, crossfaded as
  you walk in or out; the generator's hum.
- **Audio settings:** Master, Effects, Ambience and Interface volumes, Mute and
  Restore defaults. They are saved in `settings.cfg`, and older settings files still
  load.
- **Performance:** no measurable cost in a 12-soldier battle, alone or on LAN. A cap on
  simultaneous sounds and a limiter on the Master bus prevent pile-ups and clipping.
- **Unchanged:** gameplay, combat timing, network messages, saves, progression, the
  launcher and the Phase 9 graphics.

## 1. Audit of the audio before Phase 11

| Area | Found | Problem |
|---|---|---|
| Files | four Kenney CC0 OGGs (step, land, hurt, metal impact); everything else synthesised at startup at 22 kHz mono | no Windows-quality audio; guns sounded like simple noise bursts |
| Variation | one clip per sound, only the pitch varied | every rifle shot and footstep was the same sample |
| Surfaces | one footstep and one impact sound (metal only) | concrete and dirt hits were silent |
| Buses | everything on Master; one volume setting | no separate levels, nothing against clipping |
| Playback | a new player node per sound, never pooled or capped | a big fight could start hundreds of players |
| 3D | the same `unit_size` 8 and 150 m range for every sound | footsteps carried as far as gunfire; no distance filtering |
| Ambience, UI, notifications | none | silent menus, silent level between shots |
| Music | none | so there is no Music slider |
| Multiplayer | your own shot was already played once (2D) and skipped as a world sound; remote shots and explosions come from replicated events | remote players (puppets) made no footsteps, unlike single-player bots |

A measurement during the phase found one more bottleneck. Starting an Ogg Vorbis
sound costs about **0.7 ms** on the main thread, because the decoder is set up each
time; a WAV costs 0.03 ms. A battle starts about 50 sounds a second, so short effects
are now WAV with QOA compression (section 5).

## 2. Architecture

| File | Role |
|---|---|
| `game/scripts/sfx.gd` (reworked) | Plays sounds, with the same calls as before (`Sfx.play`, `Sfx.play_3d`), plus `Sfx.footstep`, `Sfx.impact` and `Sfx.ui`. It picks a different variation each time, never the same twice in a row. It routes each sound to its bus, sets the 3D distances for each kind of sound, swaps in the distant version past 70 m, and caps voices. A sound with no file falls back to the old synthesis. |
| `game/scripts/audio.gd` (new) | Creates the buses and applies the volumes. |
| `game/scripts/ambience.gd` (new) | The level's ambience node: wind, gusts, room tone, the generator's hum, the indoor crossfade, and the building's reverb area. It is a child of the level, so it stops when the level goes. |
| `game/sounds/manifest.json` (new) | For each sound: how many variations, the file type, whether it loops, and its bus. |
| `tools/audio/build_audio.py` (new) | Downloads the pinned CC0 sources, cuts and mixes them, synthesises guns and blasts, and writes both sets and the manifest. |

### Buses

```
Master  (hard limiter, ceiling -1 dB)
├── SFX        weapons, footsteps, impacts, explosions, being hurt
│   └── Indoor reverb only (wet 0.5), fed by sounds inside the building
├── Ambience   wind, gusts, room tone, hum
└── UI         clicks, hit markers, notifications
```

### Voice cap

At most **48** sounds play at once, with a limit per kind:

| Kind | Limit |
|---|---|
| Footsteps | 10 |
| Impacts | 10 |
| Guns | 18 |
| Explosions | 6 |

Footsteps and impacts give way first: they are refused once 40 voices play. A refused
sound is simply not played; nothing waits.

### 3D distances

| Kind | `unit_size` | Heard up to |
|---|---|---|
| Guns, explosions | 14 | 400 m |
| Impacts | 5 | 60 m |
| Footsteps | 4 | 45 m |

All of them use Godot's air-absorption filter (6 kHz, -18 dB). Past 70 m, guns and
explosions play their duller "far" versions.

### Indoor and outdoor

- **Reverb:** an Area3D covers the building. It is on physics layer 16, which nothing
  else uses, does no monitoring, and has no gameplay effect. 3D sounds inside it are
  sent to the Indoor reverb.
- **Ambience:** when the camera is inside, wind falls from -6 to -15 dB and room tone
  rises from -40 to -10 dB, over about a second.

## 3. Sound list

37 sounds, 97 files per platform. "Var." is the number of variations.

| Sound | Var. | Made from |
|---|---|---|
| `rifle`, `pistol`, `smg` | 4 each | synthesised: crack, body, low thump, action click, early reflections, outdoor tail |
| `shotgun`, `sniper` | 3 each | synthesised, as above |
| `*_far` (all five guns) | 2 each | synthesised, low-passed, mostly tail |
| `launcher` | 2 | thump plus Wyzowl whoosh |
| `explosion` | 3 | synthesised blast, Wyzowl boom, Freesound rubble |
| `explosion_far` | 2 | synthesised, low-passed |
| `reload` | 3 | Wyzowl slider, latch and ratchet mechanisms |
| `pump`, `bolt` | 2 each | Wyzowl mechanisms |
| `dry` | 2 | Wyzowl switch and latch |
| `equip` | 3 | Wyzowl fabric and latch |
| `throw` | 3 | Wyzowl latch and whoosh |
| `step_dirt` | 8 | single steps cut from Freesound boots on grass, plus pitch variants |
| `step_concrete` | 8 | single steps cut from Freesound boots in a concrete corridor |
| `land` | 2 | Kenney land, Freesound dirt thud |
| `impact_concrete` | 4 | Wyzowl hard impacts |
| `impact_dirt` | 4 | Wyzowl soft impacts, Freesound dirt thud |
| `impact_metal` | 4 | Freesound metal hit, Kenney impact |
| `hurt` | 2 | Kenney hurt |
| `hit`, `kill`, `headshot` | 1 each | synthesised tones (crisp, short) |
| `ui_click` | 3 | Wyzowl button and tap clicks |
| `notify_start`, `notify_end`, `notify_promotion` | 1 each | Wyzowl notifications |
| `amb_wind` | 1 | Freesound wind bed, seamless 58 s loop |
| `amb_room` | 1 | Freesound room tone, seamless 44 s loop |
| `amb_hum` | 1 | Freesound ventilation hum, seamless 32 s loop |
| `amb_gust` | 3 | Freesound wind gust, 5.5 s each |

**Levels.** Effects are normalised to set peaks between -1.5 dB (explosions) and
-12 dB (clicks). No file peaks above -1 dBFS (checked on all 97), and the Master
limiter holds the mix under -1 dB however many sounds overlap.

**Ambience.**
- Ambience peaks are -13 to -20 dBFS, and it plays at -6 dB or lower on its own bus,
  at 70% by default.
- Nothing in it sounds like gunfire or explosions. Distant booms and thunder were
  rejected for that reason.
- Gusts come at random every 10 to 24 seconds.
- Each loop starts at a random point and fades in over 3 seconds when a level starts.

**Where sounds are played.**
- **Footsteps** (`Sfx.footstep`): what is underfoot comes from a short ray to the
  collider below, which carries a sound-only `footstep` tag. `level_kit.gd` sets
  "dirt" on the ground, earth and sandbags; everything else, including metal, sounds
  like concrete.
- **Running and crouching:** same rules as before.
  - Your own steps: running is 2 dB louder, crouched is much quieter.
  - Bots and remote players: running is louder, crouched is silent.
- **Impacts** (`Sfx.impact`): metal props sound like metal. A hit low on the ground,
  facing up, sounds like dirt. Everything else sounds like concrete. Hits on soldiers
  and range targets keep their existing feedback.
- **Notifications:**
  - a match starts: `main.gd`;
  - the results screen opens: `results_screen.gd`, once;
  - a promotion: `results_screen.gd`.
- **Clicks:** every button in the game clicks. The HUD connects to each new button.

## 4. Multiplayer

No network message or timing changed. Sounds only follow events that already exist:

| Sound | On the shooter's or owner's computer | On other computers |
|---|---|---|
| Shot | `weapon.gd`, 2D, once (`player.present_shot` still returns early for the local player) | `net_puppet.present_shot` / `player.present_shot`, 3D |
| Explosion | `combat_presenter.gd`, 3D | the same, from the replicated explosion event |
| Impact | `effects.gd` from the authority's impact event | the same event, replicated |
| Footsteps | `player.gd` (your own, 2D); `bot.gd` (host bots, 3D) | **new:** `net_puppet.gd` makes footsteps from the movement already replicated (speed, `on_floor`, crouch), by the same rule as a bot |

- **Puppet footsteps** match single-player, where bots' steps are heard. They reveal
  nothing that isn't already shown: they follow the movement that is drawn on screen,
  stay silent when crouched, and carry 45 m at most.
- **Cleanup:**
  - World sounds belong to the level or the match root, so they go when a match ends
    or the player leaves.
  - Sounds of a remote player who disconnects finish where they were, and are freed.
  - The voice count follows each sound leaving the tree, so it can't drift.
  - Sounds pause and resume with the level, like the rest of the game.

## 5. Windows and browser assets

| | Windows (primary) | Browser (secondary) |
|---|---|---|
| Folder | `game/sounds/win/` | `game/sounds/web/` |
| Short effects | 44.1 kHz 16-bit WAV, imported with QOA compression | 22.05 kHz mono WAV, QOA |
| Ambience loops | Vorbis q5, stereo wind and room tone, streamed | Vorbis q1 mono 22 kHz, streamed |
| In the repository | 7.0 MB | 3.1 MB |
| Imported into the game | 3.05 MB | 1.12 MB |
| Memory with every sound loaded | 4.6 MB | 2.0 MB |
| Load time, all 97 files (at startup, once) | 24 ms | 15 ms |

- **Export filters:**
  - Windows excludes `sounds/web/*`, and the Web export excludes `sounds/win/*`.
  - Checked in the built files: the Windows pck holds all 97 Windows sounds and none
    of the web ones; the web pck holds the reverse.
- **Import:** `[importer_defaults] wav` in `project.godot` sets QOA compression for
  WAV files.
- **High-quality sources** (FLAC and 44.1/48/96 kHz recordings) are never in the
  repository or an export.
  - `build_audio.py` downloads them into `~/.cache/ironline-audio`.
  - It checks them against pinned npm integrity hashes.
  - It is deterministic, with fixed seeds.
- **Rebuilding the sounds:**

```bash
python3 tools/audio/build_audio.py
```

It needs python3 with numpy, ffmpeg with libvorbis, and npm.

## 6. Sources and licences

All third-party audio is **CC0 1.0**. Details per file are in `CREDITS.md`.

| Source | Pinned as | What |
|---|---|---|
| SFX Kit by Wyzowl (github.com/wyzowl/sfx-kit) | npm `@fastmotion/sfx@0.7.0`; `LICENSE-SOUNDS` is CC0 1.0 | impacts, mechanisms, whooshes, booms, foley, clicks, notifications |
| Freesound recordings | npm `com.mavrodiev.asset-library@1.4.0`; each marked CC0 in its `Third Party Notices.md` | footsteps on grass (#521587 Fission9), footsteps in a concrete corridor (#167685 cris), wind bed (#181801 keweldog), wind gust (#352421 joseph.larralde), room tone (#570015 Sheyvan), ventilation hum (#336387 moai15), metal hit (#406562 Anthousai), dirt thud (#504626 leonelmail), rubble (#703247 xkeril) |
| Kenney sound packs | npm `@netforge/asset-library-files@0.2.0` | hurt, land, metal impact (already in the game before Phase 11) |
| Made in code | `build_audio.py` | gunshots, distant gunfire, explosion blasts, hit-marker tones |

**Rejected or avoided:**
- distant booms and thunder, which could be mistaken for explosions;
- files in the Mavrodiev library under its author's CC BY licence;
- the old four sounds in `game/sounds/*.ogg`, which were replaced and deleted (Kenney
  hurt, land and impact are reused inside the new sets).

**No CC0 gun recordings** were reachable, so gunshots are still synthesised, but they
are much richer than before (layers, reflections, tail, variations, distant versions).
To use real recordings later, change `build_audio.py`; nothing else needs to change.

## 7. Settings

The `[audio]` section of `settings.cfg`. Each player keeps their own on their own
computer.

| Key | Setting | Default |
|---|---|---|
| `volume` | Master volume (the existing key) | 0.8 |
| `sfx` | Effects | 1.0 |
| `ambience` | Ambience | 0.7 |
| `ui` | Interface | 0.8 |
| `muted` | Mute | false |

- **In the game:** the pause menu has the four sliders, a Mute box and "Restore audio
  defaults".
- **A level of 0** mutes that bus. Mute silences Master and keeps the levels.
- **Compatibility:**
  - Older settings files have only `volume`, which stays the master volume; the new
    keys take their defaults.
  - Older versions of the game ignore the new keys.
  - The format version is unchanged.
- **The browser** keeps the same keys in local storage, as before.

## 8. Tests and measurements

All in this container: Linux, no GPU (llvmpipe), and **no audio device** (Godot's
dummy audio driver). Nothing here was listened to.

### Automated tests

| Suite | Result |
|---|---|
| `audio_test.gd` (**new**, in CI) | **passed, 33 checks** |
| smoke | passed, 100 checks (was 83: it now checks all 37 sounds load) |
| bot / match / weapons / progress | passed: 39 / 44 / 41 / 33 |
| profile_store / authority / results / environment | passed: 50 / 69 / 69 / 41 |
| net_sync_unit | passed, 18 checks (one new: puppet footsteps when walking, none crouched or in the air) |
| lan / lan_process / lan_bots / lan_combat / lan_stability | passed: 105 / 15 / 58 / 77 / 60 |
| lan_results | passed, 53 checks |
| lan_sync | **flaky on this container**: passed in 2 of 5 runs |

**`lan_sync` is flaky here, and on `main` too.**
- Its failures are timing checks, mainly "A walks on the host at walking speed" and
  "clients show others about 100 ms behind".
- On this branch it passed in 2 of 5 runs. An unchanged copy of `main`, run three
  times the same way, failed the same walking check once.
- So the flakiness predates Phase 11 and comes from this container's timing. Five and
  three runs can't show whether the rate is identical.
- These checks don't involve sound. With and without sound the LAN benchmark measures
  the same.

**CI and 2 cores:** the first CI run of this PR failed `lan_sync` the same way: client B
processed 14.1 snapshots/s instead of about 19.
- Rerun here on 2 CPU cores (`taskset -c 0,1`), four times each way, it failed in 4 of 4
  runs **without** any sound (`IRON_LINE_NO_SOUND=1`, inherited by the client
  processes), and in 2 of 4 runs with sound.
- So the test is sensitive to CPU contention, and the audio isn't what makes it fail.

**On CI, `lan_sync` failed in all three runs of this PR** in the same way: one test
client stalled and processed about 14 snapshots/s instead of about 19.
- Turning sound off in headless processes didn't help: the third run failed the same
  way, so that change was reverted.
- Unchanged `main`, run here on 2 cores, shows the exact symptom: client B at 14.6
  snapshots/s, the other player jumping at up to 216 m/s. It failed in 2 of 3 runs,
  as this branch did.
- **Root cause, fixed in PR 16 (merged into this branch):** ENet's packet throttle was
  dropping snapshots and commands whenever the measured round trip jumped. Every LAN
  connection now holds the throttle at full, and `lan_sync_test.gd` checks it.

**No-sound switch:** `--iron-line-no-sound`, or `IRON_LINE_NO_SOUND=1` in the
environment, silences every sound, ambience included.

**Run in parallel:** `lan_results` failed once when run beside other multi-process
suites, and passed alone. `authority_test` hit its time limit once beside nine other
suites, and passed alone (69 checks).

**What `audio_test.gd` checks:**
- buses and the limiter;
- volumes, mute, defaults, saving, and an older settings file;
- every sound's files on both platforms, and that only the beds loop;
- variations, with no repeat back to back;
- the surface under the ground, the platform and the range floor;
- impacts by surface; distant versions;
- the voice cap with 260 sounds at once, and that no finished sound is left behind;
- ambience playing on its bus, the indoor crossfade (smooth), ambience below gameplay
  levels, and ambience stopping with its level;
- clicks, start and end notifications (once);
- your own shot heard once;
- a 5v5 battle.

### Measurements

| Measurement | Result |
|---|---|
| Main-thread cost of a sound | 65 µs (impact), 75 µs (gunshot), 93 µs (footstep, with the surface ray: 12 µs); it was 350–480 µs with Vorbis effects |
| 12-soldier battle, single player, 20 s, Windows set | frame time mean 6.90 ms either way; p95 10.26 ms with sound against 9.88 ms without; 44 sounds/s, 15.8 voices on average, 37 at most, 98 refused by the cap |
| The same, browser set | p95 10.07 ms with sound against 10.04 ms without; 48 sounds/s, 35 voices at most |
| LAN host, 5 players and 7 bots (12), with sound / without (`--iron-line-no-sound`), run back to back | physics 12.5 / 12.7 ms average, host CPU 34% / 35%, 24.4 / 25.1 KB/s per client: the same within noise |
| Network traffic | unchanged: no new messages |
| Audio mixing cost (audio thread) | **not measurable here** (no audio device) |
| Windows package | `IronLine.pck` 379,554,240 bytes (+3.1 MB, the sounds); update ZIP 411,406,852 bytes |
| Browser `index.pck` | 34,950,720 bytes (+1.1 MB), in two parts under 20 MiB |

**About the LAN figures:**
- The 12-soldier host times are higher than those recorded in Phase 6 (4.9 ms) on
  every configuration, with sound and without, and bot AI time rose by the same
  factor. The container is slower today; sound adds nothing measurable.
- The `Node not found: "Main/NetMatch"` lines between configurations come from a known
  teardown race, documented in Phase 7.

### Exports

- **Windows:** `build_windows.sh release`, the launcher and `package_windows.sh` all
  succeeded. `release_check.py` and the launcher's `package_check.gd` both reported ok.
- **Web:** the export succeeded and every file is under 25 MiB after the CI steps.
  - Headless Chromium loaded it, started a match and played with **no errors**.
  - The browser's standard "AudioContext was not allowed to start" notice appears
    before the first click; sound starts with the first click, as the autoplay rules
    require.

### Pending: needs Windows hardware or a listener

- Listening on Windows with headphones and speakers:
  - levels and balance against gameplay cues;
  - how easy sounds are to locate;
  - the reverb amount;
  - the loops' seams (measured clean here: the jump at the seam is no larger than a
    normal sample step);
  - QOA artefacts.
- Audio-thread mixing cost and dropouts on a real Windows PC, alone and in a
  two-PC LAN match.
- Load time of the installed game on Windows.
- Listening in a real browser.

## 9. Remaining limitations

- **Gunshots are synthesised** until CC0 or licensed recordings are available.
- **Surfaces:** only dirt and concrete footsteps, and dirt, concrete and metal impacts.
  Footsteps on metal props use concrete.
- **Indoor reverb** covers the Compound's central building only. The range has wind
  only.
- **No occlusion:** walls don't muffle sounds. Godot has no built-in occlusion, and
  ray-based occlusion was left out to keep the cost low.
- **Remote players** make no reload, pump or equip sounds: those actions aren't
  replicated events, and they would be new information.
- **Your own shot is 2D**, so it gets no indoor reverb. Other players' shots do.
- **No music**, so there is no Music slider.
