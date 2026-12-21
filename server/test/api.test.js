import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { handle, SESSION_DAYS } from "../src/app.js";
import { SCHEMA_SQL } from "../src/schema.js";
import { RULES, xpForMatch, levelForXp } from "../src/progression.js";
import { localD1 } from "./d1_sqlite.js";

const NOW = Date.UTC(2026, 11, 18, 12, 0, 0);
let db;

beforeEach(() => {
  db = localD1(); // empty: the Worker must create its own tables
});

async function call(method, path, { body, token, now = NOW, raw, env = {} } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  const req = new Request(`https://api.test${path}`, {
    method,
    headers,
    body: raw ?? (body === undefined ? undefined : JSON.stringify(body)),
  });
  const res = await handle(req, env, db, now);
  const text = await res.text();
  return { status: res.status, data: text ? JSON.parse(text) : null, headers: res.headers };
}

async function register(username = "Ada", password = "correct horse") {
  return (await call("POST", "/api/register", { body: { username, password } })).data;
}

const MATCH = { mode: "tdm", difficulty: "normal", result: "win", kills: 12, deaths: 4, headshots: 3 };

test("the migration file and the Worker's schema are the same SQL", () => {
  const file = readFileSync(new URL("../migrations/0001_init.sql", import.meta.url), "utf8");
  assert.equal(SCHEMA_SQL, file);
});

test("health check, CORS and unknown routes", async () => {
  assert.equal((await call("GET", "/api/health")).status, 200);
  const pre = await call("OPTIONS", "/api/me", { env: { ALLOWED_ORIGIN: "https://game.example" } });
  assert.equal(pre.status, 204);
  assert.equal(pre.headers.get("Access-Control-Allow-Origin"), "https://game.example");
  assert.equal((await call("GET", "/api/nothing")).data.error, "not_found");
});

test("registering creates an account, a session and an empty profile", async () => {
  const r = await call("POST", "/api/register", { body: { username: "Ada_99", password: "correct horse" } });
  assert.equal(r.status, 201);
  assert.ok(r.data.token.length >= 40);
  assert.equal(r.data.account.username, "Ada_99");
  assert.equal(r.data.profile.level, 1);
  assert.deepEqual(r.data.profile.unlocks, ["weapon_rifle", "camo_woodland"]);
  const me = await call("GET", "/api/me", { token: r.data.token });
  assert.equal(me.status, 200);
  assert.equal(me.data.account.username, "Ada_99");
});

test("register checks the username and password", async () => {
  for (const [username, password, code] of [
    ["ab", "correct horse", "bad_username"],
    ["has space", "correct horse", "bad_username"],
    ["x".repeat(21), "correct horse", "bad_username"],
    ["Ada", "short", "bad_password"],
    ["Ada", "x".repeat(129), "bad_password"],
  ]) {
    const r = await call("POST", "/api/register", { body: { username, password } });
    assert.equal(r.status, 400);
    assert.equal(r.data.error, code);
  }
  await register("Ada");
  const dup = await call("POST", "/api/register", { body: { username: "ADA", password: "another one" } });
  assert.equal(dup.status, 409, "usernames are unique whatever their case");
  assert.equal((await call("POST", "/api/register", { raw: "{not json" })).data.error, "bad_json");
  assert.equal((await call("POST", "/api/register", { raw: "x".repeat(40000) })).status, 413);
});

test("passwords are stored hashed and salted, never as sent", async () => {
  await register("Ada", "correct horse");
  await register("Bob", "correct horse");
  const rows = db.raw.prepare("SELECT password_hash, salt FROM accounts").all();
  assert.equal(rows.length, 2);
  for (const r of rows) assert.ok(!r.password_hash.includes("correct"));
  assert.notEqual(rows[0].password_hash, rows[1].password_hash, "the same password hashes differently with different salts");
  const sessions = db.raw.prepare("SELECT token_hash FROM sessions").all();
  assert.equal(sessions.length, 2);
  assert.match(sessions[0].token_hash, /^[0-9a-f]{64}$/);
});

test("login, wrong passwords and too many attempts", async () => {
  await register("Ada", "correct horse");
  const ok = await call("POST", "/api/login", { body: { username: "ada", password: "correct horse" } });
  assert.equal(ok.status, 200);
  assert.equal(ok.data.account.username, "Ada");
  const bad = await call("POST", "/api/login", { body: { username: "Ada", password: "wrong horse" } });
  assert.equal(bad.status, 401);
  assert.equal(bad.data.error, "wrong_login");
  const nobody = await call("POST", "/api/login", { body: { username: "Nobody", password: "whatever1" } });
  assert.equal(nobody.data.error, "wrong_login", "unknown users get the same answer");
  for (let i = 0; i < 10; i++) await call("POST", "/api/login", { body: { username: "Ada", password: "nope nope" } });
  const locked = await call("POST", "/api/login", { body: { username: "Ada", password: "correct horse" } });
  assert.equal(locked.status, 429);
  const later = await call("POST", "/api/login", { body: { username: "Ada", password: "correct horse" }, now: NOW + 16 * 60_000 });
  assert.equal(later.status, 200, "the lock lifts after 15 minutes");
});

test("tokens: required, logout ends the session, sessions expire", async () => {
  const { token } = await register();
  assert.equal((await call("GET", "/api/me")).data.error, "no_token");
  assert.equal((await call("GET", "/api/me", { token: "made-up" })).data.error, "bad_token");
  const later = NOW + (SESSION_DAYS + 1) * 86400_000;
  assert.equal((await call("GET", "/api/me", { token, now: later })).status, 401);
  assert.equal((await call("POST", "/api/logout", { token })).status, 200);
  assert.equal((await call("GET", "/api/me", { token })).status, 401);
});

test("cloud save: stored, read back, and the newer copy wins", async () => {
  const { token } = await register();
  assert.deepEqual((await call("GET", "/api/save", { token })).data, { save: null });
  const put = await call("PUT", "/api/save", { token, body: { saved_at: 1000, data: { fov: 95, camo: "desert" } } });
  assert.equal(put.data.stored, true);
  const got = await call("GET", "/api/save", { token });
  assert.deepEqual(got.data.save, { data: { fov: 95, camo: "desert" }, saved_at: 1000 });
  const older = await call("PUT", "/api/save", { token, body: { saved_at: 500, data: { fov: 70 } } });
  assert.equal(older.data.stored, false);
  assert.equal(older.data.save.data.fov, 95, "an older copy doesn't overwrite a newer one");
  assert.equal((await call("PUT", "/api/save", { token, body: { saved_at: 2000, data: { big: "x".repeat(20000) } } })).status, 413);
  assert.equal((await call("PUT", "/api/save", { token, body: { saved_at: -1, data: {} } })).status, 400);
  assert.equal((await call("PUT", "/api/save", { token, body: { saved_at: 3000, data: [1] } })).status, 400);
});

test("a match gives XP worked out by the server, and stats", async () => {
  const { token } = await register();
  const r = await call("POST", "/api/matches", { token, body: { ...MATCH, xp: 999999 } });
  assert.equal(r.status, 200);
  const expected = 12 * RULES.xp.kill + 3 * RULES.xp.headshot + RULES.xp.result.win;
  assert.equal(r.data.xp_gained, expected, "the client can't choose its XP");
  assert.equal(r.data.profile.xp, expected);
  assert.equal(r.data.profile.matches, 1);
  assert.equal(r.data.profile.wins, 1);
  assert.equal(r.data.profile.kills, 12);
  assert.equal(r.data.level_up, true);
  assert.ok(r.data.new_unlocks.includes("weapon_smg"), "level 2 unlocks the SMG");
  const hard = xpForMatch({ ...MATCH, difficulty: "hard" });
  assert.equal(hard, Math.round(expected * 1.5));
});

test("matches are checked and rate-limited", async () => {
  const { token } = await register();
  for (const [patch, code] of [
    [{ mode: "ctf" }, "bad_mode"],
    [{ difficulty: "god" }, "bad_difficulty"],
    [{ result: "victory" }, "bad_result"],
    [{ kills: -1 }, "bad_numbers"],
    [{ kills: 1.5 }, "bad_numbers"],
    [{ kills: 9999 }, "bad_numbers"],
    [{ kills: 2, headshots: 3 }, "bad_numbers"],
  ]) {
    const r = await call("POST", "/api/matches", { token, body: { ...MATCH, ...patch } });
    assert.equal(r.status, 400, JSON.stringify(patch));
    assert.equal(r.data.error, code);
  }
  const limit = RULES.limits.max_matches_per_hour;
  for (let i = 0; i < limit; i++) {
    assert.equal((await call("POST", "/api/matches", { token, body: MATCH, now: NOW + i * 1000 })).status, 200);
  }
  const spam = await call("POST", "/api/matches", { token, body: MATCH, now: NOW + limit * 1000 });
  assert.equal(spam.status, 429, `at most ${limit} matches an hour`);
  assert.equal(spam.data.error, "too_many_matches");
  assert.equal((await call("POST", "/api/matches", { token, body: MATCH, now: NOW + 3601_000 })).status, 200, "an hour later it's fine again");
  assert.equal((await call("POST", "/api/matches", { body: MATCH })).status, 401);
});

test("levels go up through the table and unlock in order", async () => {
  const { token } = await register();
  let t = NOW;
  let profile;
  for (let i = 0; i < 40; i++) {
    t += 300_000;
    profile = (await call("POST", "/api/matches", { token, now: t, body: { ...MATCH, difficulty: "nightmare", kills: 40, headshots: 10 } })).data.profile;
  }
  assert.ok(profile.level >= 10, `level ${profile.level}`);
  for (const u of RULES.unlocks) {
    assert.equal(profile.unlocks.includes(u.id), u.level <= profile.level, u.id);
  }
  assert.ok(profile.next_level_xp === null || profile.next_level_xp > profile.xp);
});

test("offline progress imports once, into an empty profile", async () => {
  const { token } = await register();
  const imp = await call("POST", "/api/profile/import", { token, body: { xp: 300, matches: 3, wins: 2, losses: 1, kills: 30, deaths: 10, headshots: 5 } });
  assert.equal(imp.status, 200);
  assert.equal(imp.data.profile.xp, 300);
  assert.equal(imp.data.profile.level, levelForXp(300));  // from the shared rules (game/data/progression.json)
  const again = await call("POST", "/api/profile/import", { token, body: { xp: 50000 } });
  assert.equal(again.status, 409);
  const other = await register("Bob");
  const silly = await call("POST", "/api/profile/import", { token: other.token, body: { xp: 10, matches: 1, wins: 5 } });
  assert.equal(silly.status, 400);
  const huge = await call("POST", "/api/profile/import", { token: other.token, body: { xp: 1e12 } });
  assert.ok(huge.data.profile.xp <= RULES.levels.at(-1) * 2, "imported XP is capped");
});
