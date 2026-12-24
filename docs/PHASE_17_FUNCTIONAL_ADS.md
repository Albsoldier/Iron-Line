# Phase 17: functional ADS and optical sights

Branch `claude/phase-17-functional-ads`, from `main` at `6786a57` (Phase 16 merged).
Version unchanged (0.2.0). Nothing published.

Aiming down sights is **presentation**: the camera, the weapon's position, reticles,
the scope overlay and look sensitivity. It doesn't touch the gameplay aim (its time,
the spread when aimed, movement speed while aiming), damage, ammunition, firing rules,
combat or the host's authority. The tests check that.

## 1. Summary

| Part | Where |
|---|---|
| ADS profiles: how each kind of sight looks | `game/resources/ads/<id>.tres` (`scripts/ads/ads_profile.gd`), listed in `library.tres` (`ads_library.gd`) |
| Picking the sight from the weapon and its fitted optic | `scripts/ads/ads_catalog.gd` |
| The reusable reticle (red-dot, reflex, holographic) | `scripts/ads/reticle.gd` |
| The aimed view, its states and resets | `scripts/weapon.gd` |
| Field of view and camera bob follow the aimed view | `scripts/player.gd` |
| Hip crosshair hidden while aimed; scope overlay (drawn, or a profile's picture) | `scripts/hud.gd` |
| Hold or toggle aiming | `scripts/local_input.gd` |
| Settings: aimed and scope sensitivity, aimed zoom, hold/toggle, reticle brightness, the aim key, reset | `scripts/settings.gd`, `scripts/ui_settings_panel.gd` |
| No aimed view or scope under a menu | `scripts/main.gd` (`reset_ads()` when play stops) |
| Flip-up iron sights for the AR-7 and K5 | `scripts/weapons/attachment_designs.gd`, `resources/attachments/iron_sights.tres` |
| The test panel's ADS section | `scripts/dev/attachment_panel.gd` |
| Tests | `tools/ads_test.gd` (new, CI), `tools/lan_attachments_test.gd` (aiming over LAN), `tools/attachment_shots.gd` (`--fov`, scope, HUD shown) |

## 2. Architecture

### Two blends: gameplay and view

- **The gameplay aim** (`weapon.gd` `_aim`, `aim_amount()`): unchanged. It moves over
  the weapon's `aim_time` and decides spread and movement speed. The LAN host runs
  it from each player's commands.
- **The aimed view** (`_ads`, `ads_amount()`): new, local only. It moves over the
  sight's `transition` time, which by default is the weapon's `aim_time`, so the
  picture and the accuracy move together (tested). It drives:
  - the weapon's position;
  - field of view and look sensitivity;
  - camera bob, sway and the visual kick;
  - the hip crosshair, and the scope's overlay and hidden gun.

  Nothing about the view goes over the network.

### States (`ads_state()`)

`hip` → `entering` → `aiming` → `exiting` → `hip`. Three states take the view off the
sights while they last: `reloading`, `sprinting` (aiming stops a sprint, as before)
and `switching`.

| Event | The view |
|---|---|
| Hold aim (or toggle) | enters over the transition time; aiming when it arrives |
| Let go | exits, back to the hip |
| Reload | leaves the sights; comes back if aim is still held |
| Sprint | can't sprint while aiming (existing rule); pressing aim ends the sprint |
| Switch weapon | the new weapon comes up at the hip at once: no scope left over |
| Death | at once to the hip |
| Pause, menus, back to the menu | `reset_ads()`: at once to the hip, aim released |

### Sights (`ads_catalog.gd`)

The fitted optic (`weapon_visuals.gd` meta `sight.optic`, from the attachment
manager) chooses the profile. The most specific match wins:
1. this weapon and this optic;
2. any weapon with this optic;
3. this weapon's own iron sights;
4. the general iron sights.

An optic nothing describes (unknown or invalid) gets the iron-sight view, so aiming
always works. Changing an attachment re-picks the profile and rebuilds the reticle
at once, even while aimed. No restart is needed.

### Lining up the sight

When aimed, the weapon moves so the profile's sight reference (`SightAlignment`, which
Phase 16 moves with the fitted optic, or the gun's iron sights) sits at the screen's
centre. The tests measure every weapon with every optic: the worst error is 0.2 mm in
camera space.
- **Fine adjustment:** `camera_offset` in the profile (or the test panel).
- **Distance from the eye:** the weapon's existing `aim_pos.z`, tuned in earlier
  phases so the gun doesn't clip the camera (near plane 0.03 m).

### The reticle (`reticle.gd`)

A small quad with a generated picture, placed at the optic's sight reference, facing
the eye, sized by the angle it covers (milliradians) from the eye's distance.
- **Inside the window:** it sits inside the optic's window, so it can't appear outside
  it, and it moves with the gun (a sway of the gun moves the reticle with it).
- **Styles:** a dot (red-dot and reflex sights), a ring around a dot (holographic),
  or any texture a profile names.
- **Brightness:** the profile's value times the player's setting.
- **Graphics presets:** on Low the soft glow goes; the reticle stays.
- **Drawing:** unshaded, normal blending, so it reads against a bright sky.

### Scopes

- **Default method:** the HUD's existing overlay (black outside a round view,
  crosshairs) plus a field-of-view zoom. The field of view is divided by the profile's
  `magnification`: 3.6× for the SR-9's scope, the same as before. The gun is hidden.
- **Overlay picture:** a profile can name a `scope_overlay` texture instead of the
  drawn one.
- **Cost:** no second viewport. Rendering the scope view into the lens (a picture in
  a picture) wasn't built; it would mean rendering the world a second time while
  scoped (see section 12).

## 3. Supported sights

| Profile | For | Sight type | Reticle | Field of view when aimed |
|---|---|---|---|---|
| `iron` | any weapon without an optic (M12, P9) | iron | none | the weapon's own zoom |
| `iron_sights_flip` | Flip-up Iron Sights (AR-7, K5) | iron | none | the weapon's own |
| `red_dot` | Tube Red Dot (AR-7, K5, M12) | red_dot | dot, 12 mrad | the weapon's own |
| `reflex_mini` | Mini Reflex (AR-7, K5, M12, P9) | red_dot | dot, 11 mrad, orange-red | the weapon's own |
| `holo` | Holographic Sight (AR-7, K5, M12) | holo | ring and dot, 30 mrad | the weapon's own |
| `scope_8x` | 8x Scope (SR-9) | scope | the HUD's crosshairs | divided by 3.6; the gun hidden |
| `launcher_aperture` | RL-4's folding sight | launcher | none | the weapon's own; its own aim position |

**Iron sights on the AR-7 and K5.** They come with an optic as standard (Phase 15),
and in Phase 16 removing a chosen optic brings that standard optic back. So these two
needed real iron sights to aim without an optic. The **Flip-up Iron Sights** are a
new optic for them: a rear aperture and a front post on the rail. The M12 and P9 have
their own iron sights, used whenever no optic is fitted.

| Weapon | Sights available |
|---|---|
| AR-7 Carbine | red dot (standard), holographic, mini reflex, flip-up iron sights |
| K5 Compact | holographic (standard), red dot, mini reflex, flip-up iron sights |
| M12 Breacher | iron sights (standard), red dot, holographic, mini reflex |
| SR-9 Longbow | 8x scope (fixed) |
| P9 Sidearm | iron sights (standard), mini reflex |
| RL-4 Launcher | folding aperture (fixed) |

## 4. Camera and visual configuration (`ads_profile.gd`)

| Field | Meaning |
|---|---|
| `id`, `weapon_id`, `optic_id` | stable id; what it is for (`""` = any weapon / the iron sights) |
| `sight_type` | `iron`, `red_dot`, `holo`, `scope`, `launcher` |
| `sight_reference` | the weapon model marker lined up with the screen's centre (`SightAlignment`) |
| `camera_offset` | a fine adjustment of the aimed position (metres) |
| `fov_mult` | the aimed field of view as a share of the hip one (0: the weapon's own) |
| `magnification` | scopes: the field of view divided by it |
| `transition` | seconds into and out of the aimed view (0: the weapon's aim time) |
| `reticle_style` / `reticle_texture` | `dot`, `holo`, or a picture |
| `reticle_size_mrad`, `reticle_color`, `reticle_brightness` | the reticle's angle, colour, brightness |
| `scope_overlay` | scopes: a picture for the overlay (null: drawn) |
| `ads_sensitivity_mult`, `scoped_sensitivity_mult` | look speed when aimed / through a scope |
| `hide_weapon` | hide the gun when fully aimed (scopes) |

Visual motion while aimed (existing values, now following the aimed view):
- sway at 15%;
- walking bob at 20% on the gun and 25% on the camera;
- kick at 30–50%.

Recoil recovery is unchanged: it's gameplay.

## 5. Sensitivity and view settings

| Setting | Where | Range | Default |
|---|---|---|---|
| Aimed sensitivity | Controls › Aiming | 20–200% | 100% |
| Scope sensitivity | Controls › Aiming | 20–200% | 100% |
| Aim: Hold / Toggle | Controls › Aiming | | Hold |
| Aim key | Controls › Aiming (press, then a key or mouse button; Esc cancels) | not the left button or the wheel | right click (the gamepad keeps its left trigger) |
| Restore aiming defaults | Controls › Aiming | | |
| Aimed zoom | Gameplay › View | 0–100% of the sight's zoom (scopes always zoom) | 100% |
| Reticle brightness | Gameplay › View | 30–200% | 100% |

- **Look speed when aimed:** the mouse or gamepad sensitivity × the weapon's own aimed
  multiplier (`aim_look_mult`) × the profile's multiplier × the aimed (or scope)
  setting.
- **Saving:** in `settings.cfg` as optional keys (`[input] ads_sensitivity`,
  `scoped_sensitivity`, `aim_toggle`, `aim_binding`; `[video] ads_zoom`,
  `reticle_brightness`). Older files get the defaults, older game versions ignore the
  keys, and bad values are clamped or refused (tested).
- **Profiles are untouched:** the profile file (`profile.json`) doesn't change.

## 6. Multiplayer compatibility

- **Nothing new on the network.** The aimed view is computed on each computer for its
  own player. The aim button already travelled in each player's commands (gameplay
  aim, the host decides), and others already saw "aiming" in snapshots.
- **Tested** (`lan_attachments_test.gd`, host and two client processes):
  - A aims through its own mini reflex;
  - B sees A aiming, with the same optic on A's gun, while A moves (movement sync
    unaffected);
  - the Phase 16 checks still pass: optics synchronized, invalid configurations
    refused by the host, weapon switching shown, bots' configurations valid.
- **Bots** don't aim down sights: they have no first-person view. Their third-person
  guns are unchanged.
- **Every LAN suite passes** (section 9).

## 7. Graphics presets and the browser

- **Low:** the reticle without its glow; the optics' materials follow the weapon
  materials (Phase 15: flat on Low).
- **Medium to Ultra:** the reticle with its glow; detailed optic materials (Phase 15).
- **Browser:** the same code. The reticle is one tiny quad with a small generated
  texture, and the scope is a 2D overlay, so there is nothing to cut back.
- **Screenshots** at three combinations: 1920×1080, field of view 90, Ultra; 1280×720,
  70, Low; 1280×720, 110, Medium (section 10).

## 8. Performance

See section 13.

## 9. Automated tests

- **`ads_test.gd`** (new, CI, 60 checks):
  - *profiles:* complete, unique, real optics;
  - *the sight per weapon and optic:* iron, red dot, holographic, scope, launcher, and
    an unknown optic falling back to iron;
  - *state transitions:* hip, entering, aiming, exiting, hip; the view and the
    gameplay aim move together by default; the hip crosshair hides; the sight is
    centred on every weapon with every optic (worst 0.2 mm);
  - *attachment replacement while aimed:* the new view and reticle at once, one
    reticle; flip-up iron sights; removing optics (back to the standard optic, or the
    P9's iron sights); an invalid optic still aims;
  - *the scope:* overlay up and gun hidden, zoom by magnification, scope sensitivity;
    the overlay gone at once on a weapon switch, and the field of view back;
  - *reloading and sprinting while aimed;*
  - *gameplay untouched:* a slower view doesn't slow the gameplay aim; the spread when
    aimed is the weapon's own; stats unchanged;
  - *the test panel:* preview, alignment, brightness, reset, close;
  - *death while scoped:* the view goes at once; the hip after respawn; back to the
    menu with no aimed view left;
  - *settings:* defaults, save and read back, the aim key moved (right button freed,
    gamepad kept), bad values refused or clamped, the settings screen's options,
    rebinding, refusing the fire button, restoring defaults.
- **`lan_attachments_test.gd`:** now 24 checks (3 for aiming over LAN).
- **Every suite, on the final code:**

| Suite | Checks | Suite | Checks |
|---|---|---|---|
| smoke | 100 | lan | 105 |
| bot | 39 | lan_process | 15 |
| match | 44 | lan_sync | 75 |
| weapons | 41 | lan_combat | 77 |
| progress | 33 | lan_bots | 58 |
| profile_store | 50 | lan_attachments | 24 |
| authority | 69 | lan_results | 53 |
| results | 69 | lan_stability | 60 |
| environment | 41 | lan_modes | 30 |
| ui | 43 | audio | 34 |
| net_sync_unit | 18 | release | 31 |
| maps_modes | 109 | weapon_visuals | 96 |
| attachments | 77 | **ads (new)** | **60** |

All 26 passed.
- **One harness fault, found and fixed before any commit.** In the first full run,
  `lan_combat_test` and `lan_bots_test` failed: the `aim` action I first added to the
  shared test client clashed with its existing `aim` action (point at a target), so
  shots went high. The action is now named `ads`. Both suites, and
  `lan_attachments_test`, passed when run again alone.

## 10. Manual visual tests (inspected)

These were looked at, from screenshots taken with `tools/attachment_shots.gd
--only=aim` (aimed, HUD shown) in a software renderer on Linux, not on Windows or a
GPU:

| Check | Result |
|---|---|
| Sight alignment, every weapon and optic | centred at 1920×1080 / FOV 90 / Ultra, 1280×720 / FOV 70 / Low, 1280×720 / FOV 110 / Medium (`matrix_*.jpg`) |
| Reticle visibility | red dots and holographic ring visible inside their windows at all three; small at 1080p, by design (11–12 mrad) |
| Reticle outside the window | never seen; it is smaller than every window (largest 9 mm against windows of 18–31 mm) |
| Hip crosshair while aimed | hidden in every aimed shot |
| HUD while aimed | health, ammunition and the range statistics stay (`scope.jpg`) |
| Scope overlay | centred, black outside, crosshairs; gun hidden |
| Camera clipping | none seen at FOV 70, 90 or 110 |
| Weapon proportions | as Phase 16 (unchanged models; bigger at FOV 70 as expected) |
| Before and after | `before_after.jpg`: the same alignment, now with reticles |
| The test panel | `panel.jpg`: previewing the holographic sight's aimed view |

Not inspected:
- zoom transitions in motion (stills only);
- weapon switching and reloading in motion (covered by the automated state checks);
- LAN with two screens;
- real resolutions and refresh rates on Windows;
- every graphics preset on a GPU.

The manual checklist (section 14) covers these.

Images: `docs/images/phase17/` (`matrix_1080p_fov90_ultra.jpg`,
`matrix_720p_fov70_low.jpg`, `matrix_720p_fov110_medium.jpg`, `before_after.jpg`,
`scope.jpg`, `panel.jpg`).

![Before and after](images/phase17/before_after.jpg)

## 11. Export results

See section 13.

## 12. Known limitations

- **Reticles are not parallax-free:** they sit in the optic's window and move with the
  gun. Sway is small when aimed (15%), and a real red dot's dot would stay on target.
- **No picture-in-picture scope:** the scope is the full-screen overlay and zoom. A
  lens-rendered scope (a second camera into a texture on the scope's rear lens)
  would cost a second render of the world while scoped, roughly doubling the GPU's
  work on that view. It is the recommended High/Ultra option for later, not built.
- **Hands don't adapt:** they don't move for optics or grips (unchanged arms).
- **Toggle aim:** it lets go on a weapon switch, death or menu. It stays on through a
  reload (the view leaves the sights for the reload and comes back after it).
- **Rebinding covers the aim control only;** the other controls aren't rebindable
  yet.
- **Not tested on Windows or a GPU** (the environment has neither).

## 13. Performance and exports

Before (`main` at `6786a57`) and after, on the same machine. It has no GPU (Mesa's
software renderer): frame times are slow and vary ±10–15% between runs, so the
first-person benchmark was run twice, in opposite orders.

### First person (`tools/weapon_bench.gd`, range, 1280×720, High)

| Case | Draw calls / primitives, before → after | Frame ms, run 1 (before first) | Frame ms, run 2 (after first) |
|---|---|---|---|
| AR-7 at the hip | 325 / 7,797 → 326 / 7,799 | 152 → 174 | 153 → 162 |
| AR-7 aimed (red dot) | 290 / 7,224 → 291 / 7,226 | 167 → 182 | 163 → 180 |
| P9 aimed (iron sights) | 309 / 5,064 → 309 / 5,064 | 162 → 184 | 161 → 173 |
| SR-9 scoped | 182 / 2,791 → 182 / 2,790 | 145 → 167 | |
| RL-4 aimed | 301 / 5,422 → 301 / 5,422 | 180 → 206 | 182 → 194 |
| Continuous fire (K5) | 130 / 4,035 → 123 / 3,957 | 93 → 111 | 110 → 104 |
| Switching, 12 changes | | 100 → 144 | 128 → 128 |

- **Draw calls:** at most one more (the reticle quad, 2 triangles), and only with a
  red-dot or holographic sight.
- **Frame times:** 4–14% higher in both runs, including weapons with no reticle (the
  launcher). Switching moved from +44% in run 1 to 0% in run 2, which is noise.
- **What I changed:** the view looked up its sight marker by name every frame; it
  now finds it once when the sight changes. The second run predates that change.
- **Not measured:** the remaining few percent on a real GPU, where a quad and a
  little CPU work per frame are negligible. Treat it as unmeasured until then.

### Matches (the in-game benchmark, 5v5 bots, High)

| Map | Draw calls before → after | VRAM MB |
|---|---|---|
| Compound | 937 → 917 | 336 → 336 |
| Woodland | 1,160 → 1,161 | 174 → 174 |

Bots don't aim down sights; nothing in a match changed for them.

### CPU and memory (`perf_bench.gd`)

Frame times per map and mode are within the usual ±15% between runs, for example
Compound TDM 1.84 → 1.83 ms and Industrial TDM 1.87 → 2.16 ms. Static memory is
+1.5 MB, the ADS library and the reticle pictures. There are no leaks over repeated
matches (orphan nodes +0).

### Packages

| | Before | After |
|---|---|---|
| Windows `IronLine.pck` | 397,443,520 bytes | 397,473,872 bytes (+30 KB) |
| Browser `index.pck` | 66,941,360 bytes | 66,971,712 bytes (+30 KB) |
| `IronLine.exe`, `index.wasm` | unchanged | unchanged |

### Exports

- **Windows:** `tools/build_windows.sh release` built `IronLine.exe` (version stamp
  0.2.0) and `IronLine.pck`.
- **Browser:** exported, packaged as CI does, and played in Chromium. It reached the
  menu after 33 s with 73.2 MB downloaded. A match ran (1,161 MB of browser memory at
  the menu, 2,070 MB in the match), settings were kept across a reload (the new
  aiming keys included), and there were no errors.
- **After the last change** (the sight marker found once, not every frame): smoke,
  weapons, weapon visuals, attachments, ADS, LAN sync, LAN combat and LAN attachments
  were run again and all passed.
- **Launcher:** unchanged, not rebuilt.

## 14. Manual testing still to do (Windows)

1. For each weapon and optic (the test panel: F8 on the training ground with
   `-- --iron-line-dev`), aim, walk, sprint, reload, switch and fire. Check alignment,
   the reticle, no clipping, smooth zoom, and no stuck aiming.
2. Settings › Controls › Aiming: change the sensitivities, toggle, rebind the aim key
   (a side button), then restore the defaults. Settings › Gameplay: aimed zoom and
   reticle brightness.
3. Resolutions 1280×720 to 3840×2160, field of view 70–110, Low to Ultra.
4. LAN on two PCs: aim, switch, reload and die while aimed; the other screen shows the
   right optic and the aiming pose.

## 15. Adding a new sight

1. If it's a new optic, add the attachment (Phase 16: `attachment_designs.gd`, its
   `.tres`, `library.tres`). In `AttachmentDesigns.info()` give `sight` (the point the
   eye looks through, from the mount), `eye_relief` and `sight_type`.
2. Create `game/resources/ads/<id>.tres` (New Resource → `ads_profile.gd`). Set
   `optic_id` (and `weapon_id` if it's for one weapon only), `sight_type`, and the
   reticle (`reticle_style` or `reticle_texture`, size, colour, brightness) or the
   scope (`magnification`, `scope_overlay`, `hide_weapon`).
3. Add it to `game/resources/ads/library.tres`.
4. Tune it in the test panel (F8 › Aiming: offset, transition, brightness). Copy the
   values shown into the `.tres`.
5. Run `ads_test.gd`, which checks every weapon and optic is centred when aimed, and
   `attachment_shots.gd --only=aim` to look at it.

No camera or weapon code changes.

## 16. Phase 18 recommendations

- **Picture-in-picture scopes on High and Ultra** (the scope's view rendered into its
  lens), keeping the overlay on Low, Medium and in the browser. Measure the second
  render's cost on a real GPU first.
- **Parallax-free reticles:** project the reticle at a distance along the barrel
  instead of on the lens.
- **Per-attachment hand positions** (grips, handguards) in the arms' data.
- **Rebinding for every control,** using the aim key's capture and save.
- **Gameplay effects of optics** (aim speed, zoom-based spread), if wanted, in a
  separate gameplay resource applied by the authority. Never in the ADS profiles.
