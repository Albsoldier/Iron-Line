// Iron Line API: request handling, independent of where the database lives.
// src/index.js passes Cloudflare D1; the tests pass a local SQLite database with the
// same interface (test/d1_sqlite.js).
import { ensureSchema } from "./schema.js";
import { RULES, checkMatch, xpForMatch, profileView, levelForXp, maxXp, unlocksForLevel } from "./progression.js";

// PBKDF2 rounds for passwords: moderate, so a login fits a Worker's CPU budget.
export const PASSWORD_ITERATIONS = 20000;
export const SESSION_DAYS = 90;
const MAX_BODY = 32 * 1024;
const MAX_SAVE = 16 * 1024; // characters of save JSON
const LOGIN_WINDOW_MS = 15 * 60 * 1000;
const LOGIN_MAX_FAILURES = 10;
const USERNAME = /^[A-Za-z0-9_-]{3,20}$/;

class HttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

export async function handle(request, env, db, now = Date.now()) {
  const cors = {
    "Access-Control-Allow-Origin": env.ALLOWED_ORIGIN || "*",
    "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization",
    "Access-Control-Max-Age": "86400",
  };
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  const json = (status, data) =>
    new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });

  try {
    const url = new URL(request.url);
    const route = `${request.method} ${url.pathname}`;
    if (route === "GET /api/health") return json(200, { ok: true });
    await ensureSchema(db);
    switch (route) {
      case "POST /api/register":
        return json(201, await register(db, await body(request), now));
      case "POST /api/login":
        return json(200, await login(db, await body(request), now));
      case "POST /api/logout":
        return json(200, await logout(db, request));
      case "GET /api/me":
        return json(200, await me(db, await auth(db, request, now)));
      case "GET /api/save":
        return json(200, await getSave(db, await auth(db, request, now)));
      case "PUT /api/save":
        return json(200, await putSave(db, await auth(db, request, now), await body(request), now));
      case "POST /api/matches":
        return json(200, await reportMatch(db, await auth(db, request, now), await body(request), now));
      case "POST /api/profile/import":
        return json(200, await importProfile(db, await auth(db, request, now), await body(request), now));
    }
    throw new HttpError(404, "not_found");
  } catch (err) {
    if (err instanceof HttpError) return json(err.status, { error: err.code });
    console.error(err);
    return json(500, { error: "server_error" });
  }
}

async function body(request) {
  const text = await request.text();
  if (text.length > MAX_BODY) throw new HttpError(413, "too_large");
  try {
    const data = JSON.parse(text || "null");
    if (data === null || typeof data !== "object" || Array.isArray(data)) throw new Error();
    return data;
  } catch {
    throw new HttpError(400, "bad_json");
  }
}

// --- Accounts -----------------------------------------------------------------------

async function register(db, b, now) {
  const username = typeof b.username === "string" ? b.username.trim() : "";
  const password = typeof b.password === "string" ? b.password : "";
  if (!USERNAME.test(username)) throw new HttpError(400, "bad_username");
  if (password.length < 8 || password.length > 128) throw new HttpError(400, "bad_password");
  const key = username.toLowerCase();
  if (await db.prepare("SELECT 1 FROM accounts WHERE username_key = ?").bind(key).first()) {
    throw new HttpError(409, "username_taken");
  }
  const id = randomId();
  const salt = randomId();
  const hash = await hashPassword(password, salt, PASSWORD_ITERATIONS);
  try {
    await db.batch([
      db.prepare("INSERT INTO accounts (id, username, username_key, password_hash, salt, iterations, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)")
        .bind(id, username, key, hash, salt, PASSWORD_ITERATIONS, now),
      db.prepare("INSERT INTO profiles (account_id, updated_at) VALUES (?, ?)").bind(id, now),
    ]);
  } catch (err) {
    if (String(err).includes("UNIQUE")) throw new HttpError(409, "username_taken");
    throw err;
  }
  const token = await newSession(db, id, now);
  return { token, account: { id, username }, profile: profileView(null) };
}

async function login(db, b, now) {
  const username = typeof b.username === "string" ? b.username.trim() : "";
  const password = typeof b.password === "string" ? b.password : "";
  const key = username.toLowerCase();
  const recent = await db.prepare("SELECT COUNT(*) AS n FROM login_failures WHERE username_key = ? AND at > ?")
    .bind(key, now - LOGIN_WINDOW_MS).first();
  if ((recent?.n ?? 0) >= LOGIN_MAX_FAILURES) throw new HttpError(429, "too_many_attempts");
  const acc = await db.prepare("SELECT * FROM accounts WHERE username_key = ?").bind(key).first();
  const ok = acc && timingSafeEqual(await hashPassword(password, acc.salt, acc.iterations), acc.password_hash);
  if (!ok) {
    await db.prepare("INSERT INTO login_failures (username_key, at) VALUES (?, ?)").bind(key, now).run();
    throw new HttpError(401, "wrong_login");
  }
  await db.prepare("DELETE FROM login_failures WHERE username_key = ?").bind(key).run();
  const token = await newSession(db, acc.id, now);
  return { token, account: { id: acc.id, username: acc.username }, profile: await loadProfile(db, acc.id) };
}

async function logout(db, request) {
  const token = bearer(request);
  if (token) await db.prepare("DELETE FROM sessions WHERE token_hash = ?").bind(await sha256(token)).run();
  return { ok: true };
}

async function newSession(db, accountId, now) {
  const token = randomToken();
  await db.prepare("INSERT INTO sessions (token_hash, account_id, created_at, expires_at) VALUES (?, ?, ?, ?)")
    .bind(await sha256(token), accountId, now, now + SESSION_DAYS * 86400_000).run();
  return token;
}

async function auth(db, request, now) {
  const token = bearer(request);
  if (!token) throw new HttpError(401, "no_token");
  const row = await db.prepare(
    "SELECT a.id, a.username, s.expires_at FROM sessions s JOIN accounts a ON a.id = s.account_id WHERE s.token_hash = ?",
  ).bind(await sha256(token)).first();
  if (!row || row.expires_at < now) throw new HttpError(401, "bad_token");
  return { id: row.id, username: row.username };
}

function bearer(request) {
  const h = request.headers.get("Authorization") || "";
  return h.startsWith("Bearer ") ? h.slice(7).trim() : "";
}

async function me(db, account) {
  return { account, profile: await loadProfile(db, account.id) };
}

// --- Cloud save (settings and preferences) -------------------------------------------

async function getSave(db, account) {
  const row = await db.prepare("SELECT data, saved_at FROM saves WHERE account_id = ?").bind(account.id).first();
  if (!row) return { save: null };
  return { save: { data: JSON.parse(row.data), saved_at: row.saved_at } };
}

// Keeps whichever copy was saved last (saved_at is the game's clock, in ms).
async function putSave(db, account, b, now) {
  const savedAt = b.saved_at;
  if (!Number.isInteger(savedAt) || savedAt < 0) throw new HttpError(400, "bad_saved_at");
  if (b.data === null || typeof b.data !== "object" || Array.isArray(b.data)) throw new HttpError(400, "bad_data");
  const text = JSON.stringify(b.data);
  if (text.length > MAX_SAVE) throw new HttpError(413, "save_too_large");
  const current = await db.prepare("SELECT saved_at FROM saves WHERE account_id = ?").bind(account.id).first();
  if (current && current.saved_at > savedAt) {
    return { stored: false, ...(await getSave(db, account)) };
  }
  await db.prepare(
    "INSERT INTO saves (account_id, data, saved_at, updated_at) VALUES (?, ?, ?, ?) ON CONFLICT(account_id) DO UPDATE SET data = excluded.data, saved_at = excluded.saved_at, updated_at = excluded.updated_at",
  ).bind(account.id, text, savedAt, now).run();
  return { stored: true, save: { data: b.data, saved_at: savedAt } };
}

// --- Progression -----------------------------------------------------------------------

async function loadProfile(db, accountId) {
  const row = await db.prepare("SELECT * FROM profiles WHERE account_id = ?").bind(accountId).first();
  return profileView(row);
}

// A finished match: the server works out the XP; the client never sends XP.
async function reportMatch(db, account, b, now) {
  const checked = checkMatch(b);
  if (checked.error) throw new HttpError(400, checked.error);
  const m = checked.match;
  const recent = await db.prepare("SELECT COUNT(*) AS n FROM matches WHERE account_id = ? AND played_at > ?")
    .bind(account.id, now - 3600_000).first();
  if ((recent?.n ?? 0) >= RULES.limits.max_matches_per_hour) throw new HttpError(429, "too_many_matches");
  const before = await loadProfile(db, account.id);
  const xp = xpForMatch(m);
  await db.batch([
    db.prepare("INSERT INTO matches (id, account_id, mode, difficulty, result, kills, deaths, headshots, xp, played_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
      .bind(randomId(), account.id, m.mode, m.difficulty, m.result, m.kills, m.deaths, m.headshots, xp, now),
    db.prepare(
      `UPDATE profiles SET xp = MIN(xp + ?, ?), matches = matches + 1, wins = wins + ?, draws = draws + ?, losses = losses + ?,
       kills = kills + ?, deaths = deaths + ?, headshots = headshots + ?, updated_at = ? WHERE account_id = ?`,
    ).bind(xp, maxXp(), m.result === "win" ? 1 : 0, m.result === "draw" ? 1 : 0, m.result === "loss" ? 1 : 0,
      m.kills, m.deaths, m.headshots, now, account.id),
  ]);
  const after = await loadProfile(db, account.id);
  const fresh = after.unlocks.filter((u) => !before.unlocks.includes(u));
  return { xp_gained: xp, level_up: after.level > before.level, new_unlocks: fresh, profile: after };
}

// Progress made offline before signing in: accepted once, into an empty profile.
async function importProfile(db, account, b, now) {
  const current = await db.prepare("SELECT * FROM profiles WHERE account_id = ?").bind(account.id).first();
  if (current && (current.matches > 0 || current.xp > 0)) throw new HttpError(409, "profile_not_empty");
  const n = (v, max) => (Number.isInteger(v) && v >= 0 ? Math.min(v, max) : 0);
  const cap = 10000;
  const p = {
    xp: n(b.xp, maxXp()), matches: n(b.matches, cap), wins: n(b.wins, cap), draws: n(b.draws, cap),
    losses: n(b.losses, cap), kills: n(b.kills, cap * 50), deaths: n(b.deaths, cap * 50), headshots: n(b.headshots, cap * 50),
  };
  if (p.wins + p.draws + p.losses > p.matches || p.headshots > p.kills) throw new HttpError(400, "bad_numbers");
  await db.prepare(
    `UPDATE profiles SET xp = ?, matches = ?, wins = ?, draws = ?, losses = ?, kills = ?, deaths = ?, headshots = ?, updated_at = ?
     WHERE account_id = ?`,
  ).bind(p.xp, p.matches, p.wins, p.draws, p.losses, p.kills, p.deaths, p.headshots, now, account.id).run();
  return { profile: await loadProfile(db, account.id) };
}

// --- Crypto -------------------------------------------------------------------------------

function randomBytes(n) {
  const b = new Uint8Array(n);
  crypto.getRandomValues(b);
  return b;
}

function hex(bytes) {
  return [...new Uint8Array(bytes)].map((x) => x.toString(16).padStart(2, "0")).join("");
}

function randomId() {
  return hex(randomBytes(16));
}

function randomToken() {
  return btoa(String.fromCharCode(...randomBytes(32))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function sha256(text) {
  return hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
}

async function hashPassword(password, salt, iterations) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(password), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt: new TextEncoder().encode(salt), iterations },
    key,
    256,
  );
  return hex(bits);
}

function timingSafeEqual(a, b) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export { levelForXp, unlocksForLevel };
