// The database schema. migrations/0001_init.sql holds the same SQL, for
// `wrangler d1 migrations apply`; a test checks the two match. The Worker also runs
// these statements (all CREATE ... IF NOT EXISTS) on its first request, so a
// database works even if the migration was never applied.
export const SCHEMA_SQL = `-- Iron Line API: accounts, sessions, profiles, cloud saves and the match log.
-- Applied with 'wrangler d1 migrations apply DB'. The Worker also creates any
-- missing table on its first request (src/schema.js), from the same statements.

CREATE TABLE IF NOT EXISTS accounts (
  id            TEXT PRIMARY KEY,
  username      TEXT NOT NULL,
  username_key  TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  salt          TEXT NOT NULL,
  iterations    INTEGER NOT NULL,
  created_at    INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
  token_hash  TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL REFERENCES accounts(id),
  created_at  INTEGER NOT NULL,
  expires_at  INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_account ON sessions (account_id);

CREATE TABLE IF NOT EXISTS profiles (
  account_id  TEXT PRIMARY KEY REFERENCES accounts(id),
  xp          INTEGER NOT NULL DEFAULT 0,
  matches     INTEGER NOT NULL DEFAULT 0,
  wins        INTEGER NOT NULL DEFAULT 0,
  draws       INTEGER NOT NULL DEFAULT 0,
  losses      INTEGER NOT NULL DEFAULT 0,
  kills       INTEGER NOT NULL DEFAULT 0,
  deaths      INTEGER NOT NULL DEFAULT 0,
  headshots   INTEGER NOT NULL DEFAULT 0,
  updated_at  INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS saves (
  account_id  TEXT PRIMARY KEY REFERENCES accounts(id),
  data        TEXT NOT NULL,
  saved_at    INTEGER NOT NULL,
  updated_at  INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS matches (
  id          TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL REFERENCES accounts(id),
  mode        TEXT NOT NULL,
  difficulty  TEXT NOT NULL,
  result      TEXT NOT NULL,
  kills       INTEGER NOT NULL,
  deaths      INTEGER NOT NULL,
  headshots   INTEGER NOT NULL,
  xp          INTEGER NOT NULL,
  played_at   INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS matches_account ON matches (account_id, played_at);

CREATE TABLE IF NOT EXISTS login_failures (
  username_key TEXT NOT NULL,
  at           INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS login_failures_key ON login_failures (username_key, at);
`;

export const STATEMENTS = SCHEMA_SQL
  .split(";")
  .map((s) => s.replace(/--[^\n]*/g, "").trim())
  .filter((s) => s.length > 0);

const ready = new WeakMap();

export function ensureSchema(db) {
  if (!ready.has(db)) {
    const p = db.batch(STATEMENTS.map((s) => db.prepare(s))).catch((err) => {
      ready.delete(db);
      throw err;
    });
    ready.set(db, p);
  }
  return ready.get(db);
}
