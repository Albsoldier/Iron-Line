# Iron Line API (Cloudflare Worker)

Accounts, cloud saves of settings, and progression (XP, levels, unlocks) for Iron
Line. A Cloudflare Worker (`iron-line-api`) with a Cloudflare D1 database. The game
plays fully offline without it; see "How the game uses it" below.

**Not deployed yet.** Deploying needs the owner's approval and Cloudflare account.
Nothing in CI deploys it.

## Endpoints

| Method and path | Auth | What it does |
|---|---|---|
| `GET /api/health` | | `{ok: true}` |
| `POST /api/register` | | `{username, password}` creates an account; returns `{token, account, profile}` |
| `POST /api/login` | | `{username, password}`; returns `{token, account, profile}` |
| `POST /api/logout` | token | ends this session |
| `GET /api/me` | token | `{account, profile}` |
| `GET /api/save` | token | the settings saved online, `{save: {data, saved_at}}` or `{save: null}` |
| `PUT /api/save` | token | `{saved_at, data}`: kept only if newer than the stored copy |
| `POST /api/matches` | token | `{mode, difficulty, result, kills, deaths, headshots}`; the **server** works out the XP; returns `{xp_gained, level_up, new_unlocks, profile}` |
| `POST /api/profile/import` | token | progress made offline, accepted once into an empty profile |

"token" means `Authorization: Bearer <token>`. Errors are `{error: "<code>"}`.

## Security

- **Passwords:** PBKDF2-SHA-256 with a random salt per account (20,000 rounds, to fit a
  Worker's CPU budget), compared in constant time. Never stored or logged as sent.
- **Sessions:** 32 random bytes, stored only as a SHA-256 hash; they expire after 90
  days; logging out deletes them.
- **Login rate limit:** 10 failed logins for a username in 15 minutes lock it for the
  rest of that window. Unknown usernames get the same answer as wrong passwords.
- **Abuse limits:** bodies up to 32 KB, saves up to 16 KB. Matches are checked (known
  mode, difficulty and result, whole numbers within limits, no more headshots than
  kills), and an account can report at most 30 matches an hour. The client never
  sends XP.
- **CORS:** `ALLOWED_ORIGIN` in `wrangler.toml` (`*` for now). Set it to the game's web
  address once the game is hosted.

Matches are reported by the player's own game, so a determined player could still
send invented results. The checks above keep those within believable limits; full
protection needs server-run matches (LAN and online play).

## Rules

XP, levels and unlocks are in `game/data/progression.json`, read by both the game and
this Worker, so the two always agree. Change them there only.

## Develop and test

```bash
npm ci
```

```bash
npm test
```

`npm test` runs the API against a real SQLite database (Node's built-in `node:sqlite`,
behind the same interface as D1: `test/d1_sqlite.js`).

Run the Worker locally, on Cloudflare's runtime with a local D1 database:

```bash
npx wrangler d1 migrations apply DB --local
```

```bash
npx wrangler dev --local --ip 127.0.0.1 --port 8787
```

Then play or test the game against it:

```bash
IRON_LINE_API_URL=http://127.0.0.1:8787 godot --headless --path ../game --script res://tools/online_test.gd
```

## Deploying (the owner, with approval)

1. Create the database, and put the `database_id` it prints into `wrangler.toml`:

   ```bash
   npx wrangler d1 create iron-line
   ```

2. Create the tables:

   ```bash
   npx wrangler d1 migrations apply DB --remote
   ```

3. Deploy the Worker:

   ```bash
   npx wrangler deploy
   ```

4. Set the GitHub repository variable `IRON_LINE_API_URL` to `https://<api worker host>`.
   CI then builds the web and Windows versions pointed at it. Don't commit the
   address: it contains the Cloudflare account name.

## Data

| Table | Holds |
|---|---|
| `accounts` | username, password hash, salt, rounds |
| `sessions` | hashed session tokens and expiry |
| `profiles` | XP and match totals |
| `saves` | the player's settings (JSON) and when they were saved |
| `matches` | one row per reported match |
| `login_failures` | recent failed logins, for the rate limit |

The schema is `migrations/0001_init.sql`. The Worker also creates missing tables on
its first request (`src/schema.js`, the same SQL; a test checks they match).
