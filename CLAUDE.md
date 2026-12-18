# Iron Line: rules for Claude Code

Iron Line is a modern military first-person shooter made with Godot 4.4.1 (GL
Compatibility renderer). It ships as a browser game and a Windows game. Plan and
status: `docs/ROADMAP.md`.

| Path | What it is |
|---|---|
| `game/` | the Godot project. Its version is `config/version` in `game/project.godot`. |
| `game/scripts/` | game code, one script per part. Keep scripts focused; don't grow one giant `main.gd`. |
| `game/tools/smoke_test.gd` | headless test of the training ground (CI) |
| `game/tools/bot_test.gd` | headless test of the bots and the arena (CI) |
| `game/tools/match_test.gd` | headless test of matches, with a whole bots-only match (CI) |
| `game/tools/weapons_test.gd` | headless test of weapons, explosives, pickups and stairs (CI) |
| `game/tools/bot_aim_bench.gd` | bot danger per difficulty, for tuning `bot_skill.gd` |
| `game/tools/screenshot.gd` | renders screenshots under xvfb |
| `.github/workflows/ci.yml` | CI: smoke test, web and Windows exports, screenshots |

## Development

- **Testing:** before calling a change complete, run what CI runs:
  - `godot --headless --path game --import`
  - `godot --headless --path game --fixed-fps 60 --script res://tools/smoke_test.gd`, which
    must print `smoke test passed` with no `FAIL`, `SCRIPT ERROR` or `Parse Error` lines;
  - the same for `bot_test.gd` (`bot test passed`), `match_test.gd` (`match test passed`)
    and `weapons_test.gd` (`weapons test passed`);
  - `--fixed-fps 60` makes them fast; measure time in frames, not with the real clock;
  - a successful web export.
- **Add tests:** each new feature gets checks in `smoke_test.gd`, `bot_test.gd`,
  `match_test.gd` or `weapons_test.gd`. Tests and tools set `Settings.file` to their own file first, so they
  never overwrite the player's settings.
- **Bot difficulty is skill only** (`bot_skill.gd`): perception, reaction, aim and
  tactics; never extra health or damage. After changing it, run `bot_aim_bench.gd`
  and keep each level more dangerous than the one below.
- **Check visuals** with `tools/screenshot.gd` (see its header) when changing what the
  game looks like.
- **Browser:** keep it working. LAN play is Windows only.
- **Save data:** settings are in `user://settings.cfg` (Windows: `%APPDATA%\IronLine`;
  browser: IndexedDB). Don't change save formats or locations without discussing
  migration first.
- **Original content only:** names, maps and designs are Iron Line's own; no copies of
  existing games. Third-party assets are CC0 or clearly licensed, and listed in
  `CREDITS.md`.

## GitHub workflow

- The first setup commit went straight to `main` at the owner's request.
- From now on: work on a `claude/<topic>` branch made from `origin/main`, unless the
  owner asks for a direct push.
- Commit and push only when asked. Open pull requests only when asked. Never merge; the
  owner merges.
- Never commit build output (`build/`), `.godot/`, `node_modules/`, credentials, keys or
  `export_credentials.cfg`.
- Never deploy anything to Cloudflare without the owner's explicit approval.

## Versioning

- `MAJOR.MINOR.PATCH`, no leading zeros. Versions only go up; never publish two builds
  under the same version.
- Current development version: **0.0.1**.
