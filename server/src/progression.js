// XP, levels and unlocks, from the rules the game had at Phase 7 (a frozen copy; it was
// game/data/progression.json, shared with scripts/progression.gd).
// Phase 19: a frozen copy of the rules from before the game's unlock progression. The
// server is unused (offline-first); the game now owns game/data/progression.json.
import RULES from "./progression_rules.json" with { type: "json" };

export { RULES };
export const RESULTS = ["win", "draw", "loss"];
export const MODES = ["tdm", "ffa"];
export const DIFFICULTIES = Object.keys(RULES.xp.difficulty_mult);

export function levelForXp(xp) {
  let level = 1;
  for (let i = 0; i < RULES.levels.length; i++) {
    if (xp >= RULES.levels[i]) level = i + 1;
  }
  return level;
}

export function maxXp() {
  return RULES.levels[RULES.levels.length - 1] * 2;
}

export function unlocksForLevel(level) {
  return RULES.unlocks.filter((u) => u.level <= level).map((u) => u.id);
}

// XP for one match: kills, headshots and the result, scaled by difficulty.
export function xpForMatch(m) {
  const x = RULES.xp;
  const base = m.kills * x.kill + m.headshots * x.headshot + x.result[m.result];
  return Math.round(base * x.difficulty_mult[m.difficulty]);
}

// Checks a reported match. Returns the cleaned match, or an error code.
export function checkMatch(body) {
  if (!body || typeof body !== "object") return { error: "bad_match" };
  const { mode, difficulty, result } = body;
  if (!MODES.includes(mode)) return { error: "bad_mode" };
  if (!DIFFICULTIES.includes(difficulty)) return { error: "bad_difficulty" };
  if (!RESULTS.includes(result)) return { error: "bad_result" };
  const L = RULES.limits;
  const n = (v, max) => (Number.isInteger(v) && v >= 0 && v <= max ? v : null);
  const kills = n(body.kills, L.max_kills);
  const deaths = n(body.deaths, L.max_deaths);
  const headshots = n(body.headshots, L.max_headshots);
  if (kills === null || deaths === null || headshots === null || headshots > kills) return { error: "bad_numbers" };
  return { match: { mode, difficulty, result, kills, deaths, headshots } };
}

// What the client sees: totals plus level, progress to the next level and unlocks.
export function profileView(row) {
  const xp = row?.xp ?? 0;
  const level = levelForXp(xp);
  const levels = RULES.levels;
  return {
    xp,
    level,
    level_xp: levels[level - 1],
    next_level_xp: level < levels.length ? levels[level] : null,
    unlocks: unlocksForLevel(level),
    matches: row?.matches ?? 0,
    wins: row?.wins ?? 0,
    draws: row?.draws ?? 0,
    losses: row?.losses ?? 0,
    kills: row?.kills ?? 0,
    deaths: row?.deaths ?? 0,
    headshots: row?.headshots ?? 0,
  };
}
