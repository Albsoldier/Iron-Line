# Iron Line

A modern military first-person shooter, made with **Godot 4.4.1**. Play single player
against bots at four difficulty levels, or with friends over LAN. It runs on Windows
and in the browser.

**Status: Phase 1, the training ground.** You can move, shoot two weapons and practise
on a shooting range and a movement course. Bots, matches and LAN play come next: see
[docs/ROADMAP.md](docs/ROADMAP.md).

## Play the development build

- **In Godot:** open `game/project.godot` in Godot 4.4.1 and press F5.
- **From CI:** every push builds a browser version (`iron-line-web`) and a Windows
  version (`iron-line-windows`). Download them from the run's artifacts on the
  repository's Actions tab. The Windows build is unsigned; Windows SmartScreen may warn
  before it starts.

## Controls

| Action | Keyboard and mouse | Gamepad |
|---|---|---|
| Move | WASD or arrow keys | Left stick |
| Look | Mouse | Right stick |
| Fire | Left click | Right trigger |
| Aim down sights | Right click | Left trigger |
| Reload | R | X |
| Switch weapon | 1 / 2, mouse wheel | Y |
| Jump | Space | A |
| Sprint | Shift | Left stick click |
| Crouch | Ctrl or C | B |
| Pause and settings | Esc or P | Start |

Movement keys follow the key's position, so on an AZERTY keyboard they are ZQSD.

## Settings and saves

Settings (mouse sensitivity, gamepad look speed, field of view, volume, invert look)
are in the pause menu. They are saved to `settings.cfg` in:

- Windows: `%APPDATA%\IronLine`
- Browser: the site's local storage (IndexedDB)

## Development

| Path | What it is |
|---|---|
| `game/` | the Godot project |
| `game/scripts/` | the game code: one script per part (player, weapon, level, HUD...) |
| `game/tools/smoke_test.gd` | the headless test CI runs |
| `game/tools/screenshot.gd` | renders screenshots (CI uploads them) |
| `web/wasm-gz.js` | lets the browser build load a gzipped engine (Cloudflare Pages has a 25 MiB file limit) |
| `.github/workflows/ci.yml` | CI: smoke test, web and Windows exports, screenshots |
| `docs/ROADMAP.md` | the plan and the choices made for it |

Run the test the way CI does:

```bash
godot --headless --path game --import
godot --headless --path game --script res://tools/smoke_test.gd
```

It must end with `smoke test passed` and print no `FAIL`, `SCRIPT ERROR` or
`Parse Error` lines.

Export the builds:

```bash
godot --headless --path game --export-release "Web" ../build/web/index.html
godot --headless --path game --export-release "Windows Desktop" ../build/windows/IronLine.exe
```

Art and sound sources are listed in [CREDITS.md](CREDITS.md).
