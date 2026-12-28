## Match settings: mode, team sizes, difficulty, score and time limits.
## A settings value is a plain Dictionary (easy to save in settings.cfg):
##   mode          "tdm" (team deathmatch), "dom" (domination, Phase 13) or "ffa"
##                 (free-for-all)
##   map           a map_catalog.gd id (Phase 13)
##   difficulty    a bot_skill.gd level
##   allies        TDM: bots on the player's team
##   enemies       TDM: bots on the other team
##   ffa_bots      FFA: how many bots
##   score_limit   kills that win (a team's in TDM, a soldier's in FFA)
##   time_limit    seconds; 0 means no limit
##   primary       the player's main weapon (weapon_data.gd PRIMARIES)
##   sidearm       the player's second weapon (weapon_data.gd SIDEARMS; Phase 18)
##   player_plays  false: bots only, the player watches (used by the CI match test)
##   weather       weather.gd id, or "map" for the map's default (Phase 23)
##   countdown     seconds of "get ready" before the match starts (hold fire, no
##                 clock, no capturing); 0 for none. The menus and the lobby set it.
extends RefCounted

const BotSkill := preload("res://scripts/bot_skill.gd")
const Personality := preload("res://scripts/bot_personality.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const Weather := preload("res://scripts/weather.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

const MODES := ["tdm", "dom", "ffa"]
const MODE_LABELS := {"tdm": "Team deathmatch", "dom": "Domination", "ffa": "Free-for-all"}
## The modes with two teams.
const TEAM_MODES := ["tdm", "dom"]
## The countdown the menus and the lobby use (seconds).
const COUNTDOWN := 5
const TEAM_SIZES := [2, 3, 4, 5]       # per team, the player included
const FFA_BOTS := [3, 5, 7]
## Kills in team deathmatch and free-for-all; points in domination.
const SCORE_LIMITS := {"tdm": [20, 30, 50], "dom": [100, 150, 200], "ffa": [10, 15, 25]}
const TIME_LIMITS := [300, 600, 900]  # seconds
const MAX_BOTS := 9


static func defaults() -> Dictionary:
	return {
		"mode": "tdm",
		"difficulty": BotSkill.DEFAULT,
		"allies": 3,
		"enemies": 4,
		"ffa_bots": 5,
		"score_limit": 30,
		"time_limit": 600,
		"primary": "rifle",
		"sidearm": "pistol",
		"player_plays": true,
		"map": "compound",
		"countdown": 0,
		"weather": "map",
		# Phase 24: bots in squads (team modes), personality variety, and the adaptive
		# difficulty's skill for this match (-1: off; 0..4 between Recruit and Elite;
		# single player only, set by main.gd from the saved adaptive state).
		"squads": true,
		"personalities": "mixed",
		"bot_skill_at": -1.0,
	}


## Fills in anything missing and clamps everything to sane values.
static func sanitize(d: Dictionary) -> Dictionary:
	var out := defaults()
	for key in out:
		if d.has(key) and typeof(d[key]) == typeof(out[key]):
			out[key] = d[key]
		elif d.has(key) and typeof(out[key]) == TYPE_INT and typeof(d[key]) == TYPE_FLOAT:
			out[key] = int(d[key])
	if out.mode not in MODES:
		out.mode = "tdm"
	if not MapCatalog.has(out.map):
		out.map = "compound"
	out.countdown = clampi(out.countdown, 0, 15)
	if out.weather != "map" and not Weather.has(out.weather):
		out.weather = "map"
	if out.primary not in WeaponData.PRIMARIES:
		out.primary = "rifle"
	if out.sidearm not in WeaponData.SIDEARMS:
		out.sidearm = "pistol"
	out.difficulty = BotSkill.normalize(String(out.difficulty))  # (Phase 24: old names mapped)
	if out.personalities not in Personality.VARIETY:
		out.personalities = "mixed"
	out.bot_skill_at = -1.0 if out.bot_skill_at < 0.0 else clampf(out.bot_skill_at, 0.0, float(BotSkill.LEVELS.size() - 1))
	out.allies = clampi(out.allies, 0, MAX_BOTS - 1)
	out.enemies = clampi(out.enemies, 1, MAX_BOTS - out.allies)
	out.ffa_bots = clampi(out.ffa_bots, 1, MAX_BOTS)
	out.score_limit = maxi(out.score_limit, 1)
	out.time_limit = maxi(out.time_limit, 0)
	return out


## Settings for a TDM match of `size` against `size`, the player included.
static func with_team_size(d: Dictionary, size: int) -> Dictionary:
	var out := d.duplicate()
	out.allies = size - 1
	out.enemies = size
	return out


static func team_size(d: Dictionary) -> int:
	return int(d.enemies)


static func describe(d: Dictionary) -> String:
	var who := "%dv%d" % [int(d.allies) + 1, int(d.enemies)] if is_team_mode(String(d.mode)) else "%d bots" % int(d.ffa_bots)
	var time := "no time limit" if int(d.time_limit) == 0 else "%d min" % (int(d.time_limit) / 60)
	return "%s  ·  %s  ·  first to %d%s  ·  %s  ·  %s" % [MODE_LABELS[d.mode], who, int(d.score_limit),
			" points" if d.mode == "dom" else "", time, String(BotSkill.get_skill(d.difficulty).label)]


## Two teams (team deathmatch, domination)?
static func is_team_mode(mode: String) -> bool:
	return mode in TEAM_MODES
