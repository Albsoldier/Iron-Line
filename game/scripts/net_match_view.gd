## A LAN client's view of the match, for the HUD: the same questions the match rules
## (skirmish.gd) answer in single player and on the host, answered from what the host
## sends (net_combat.gd): scores, the scoreboard, the timer, the kill feed, the death
## screen and the result. It decides nothing.
extends Node

const MatchSettings := preload("res://scripts/match_settings.gd")

## Same signals as skirmish.gd, for the HUD.
signal kill(killer: Node, victim: Node, headshot: bool)
signal match_over(result: Dictionary)
signal zone_event(id: String, kind: String, team: int)
signal match_started

const TEAM_NAMES := {0: "Iron", 1: "Red Cell"}
const PLAYER_RESPAWN := 3.0

var settings: Dictionary = MatchSettings.defaults()
var mode := "tdm"
var difficulty := "regular"
var time_left := 0.0
var over := false
var result := {}
## No bots in LAN matches yet; the HUD may ask.
var bots: Array = []
## This computer's peer id, and the rows the host sent:
## [{id, name, team, kills, deaths, headshots, score}].
var my_id := 0
## The match's id (the lobby's): a result for any other match is ignored.
var match_id := ""
var rows: Array = []
var team_scores := {}
var player_respawn_left := 0.0
var last_killer_name := ""
## Phase 13: the countdown the host runs, and domination's zones as the host sends
## them: [{id, pos, radius, owner, value, contested}] (positions from the map).
var countdown_left := 0.0
var zones: Array = []


func setup(match_settings: Dictionary, id: int, the_match_id := "") -> void:
	match_id = the_match_id
	settings = MatchSettings.sanitize(match_settings)
	settings.player_plays = true
	mode = settings.mode
	difficulty = settings.difficulty
	time_left = float(settings.time_limit)
	my_id = id


func _process(delta: float) -> void:
	if countdown_left > 0.0:
		countdown_left = maxf(countdown_left - delta, 0.0)  # the host's own count follows
		return
	if not over and time_left > 0.0:
		time_left = maxf(time_left - delta, 0.0)  # the host corrects it with each update
	player_respawn_left = maxf(player_respawn_left - delta, 0.0)


func is_team_mode() -> bool:
	return MatchSettings.is_team_mode(mode)


func team_name(team: int) -> String:
	return TEAM_NAMES.get(team, "Team %d" % team)


func team_score(team: int) -> int:
	return int(team_scores.get(team, 0))


func _my_row() -> Dictionary:
	for r in rows:
		if int(r.id) == my_id:
			return r
	return {}


var player_kills: int:
	get: return int(_my_row().get("kills", 0))
var player_deaths: int:
	get: return int(_my_row().get("deaths", 0))
var player_headshots: int:
	get: return int(_my_row().get("headshots", 0))


## Rows for the scoreboard, best first, as the HUD wants them.
func scoreboard() -> Array:
	var out := []
	for r in rows:
		out.append({"name": String(r.name), "team": int(r.team), "kills": int(r.kills), "deaths": int(r.deaths),
				"headshots": int(r.get("headshots", 0)), "score": int(r.get("score", 0)), "is_player": int(r.id) == my_id,
				"is_human": not r.get("bot", false), "bot": bool(r.get("bot", false))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.kills != b.kills:
			return a.kills > b.kills
		return a.deaths < b.deaths)
	return out


## The map's zones (from the level, the same on every computer), before the host's
## state arrives.
func set_zones(level_zones: Dictionary, radius: float) -> void:
	zones.clear()
	var ids := level_zones.keys()
	ids.sort()
	for id in ids:
		zones.append({"id": String(id), "pos": level_zones[id], "radius": radius, "owner": -1, "value": 0.0, "contested": false})


func apply_zones(state: Array) -> void:
	for i in mini(state.size(), zones.size()):
		var z = state[i]
		if z is Array and z.size() == 3:
			zones[i].owner = clampi(int(z[0]), -1, 1)
			zones[i].value = clampf(float(z[1]), -1.0, 1.0)
			zones[i].contested = bool(z[2])


func set_countdown(seconds: float) -> void:
	var was := countdown_left
	countdown_left = maxf(seconds, 0.0)
	if was > 0.0 and countdown_left <= 0.0:
		match_started.emit()


## The host's scores, team totals and remaining time.
func apply_scores(new_rows: Array, new_team_scores: Dictionary, new_time_left: float) -> void:
	rows = new_rows
	team_scores = new_team_scores
	if not over:
		time_left = new_time_left


func on_kill(killer: Node, victim: Node, headshot: bool, victim_is_me: bool) -> void:
	if victim_is_me:
		last_killer_name = killer.display_name() if killer != null else ""
		player_respawn_left = PLAYER_RESPAWN
	kill.emit(killer, victim, headshot)


## The host ended the match. A result for another match, or a repeat, is ignored.
func finish(new_result: Dictionary) -> void:
	if over:
		return
	if match_id != "" and String(new_result.get("match_id", match_id)) != match_id:
		return
	over = true
	time_left = maxf(float(new_result.get("time_left", time_left)), 0.0)
	result = new_result
	result.scoreboard = scoreboard()
	match_over.emit(result)


## This computer's match for its own profile, with the host's figures and the host's
## XP award: {match_id, map, duration, mode, difficulty, result, kills, deaths,
## headshots, lan, xp}.
func report() -> Dictionary:
	var me := _my_row()
	var outcome := "loss"
	if result.get("draw", false):
		outcome = "draw"
	elif int(result.get("winner_team", -1)) == int(me.get("team", -99)):
		outcome = "win"
	var r := {"match_id": match_id, "map": String(result.get("map", "compound")), "duration": int(result.get("duration", 0)),
			"mode": mode, "difficulty": difficulty, "result": outcome, "kills": player_kills, "deaths": player_deaths,
			"headshots": player_headshots, "lan": true}
	if me.has("xp"):
		r.xp = int(me.xp)
	# Phase 19: the host's counts of this player's assists, objectives and weapons
	# (profile.gd apply_match keeps them in range and ignores unknown weapons).
	var prog = me.get("progress", {})
	if prog is Dictionary:
		r.assists = int(prog.get("assists", 0)) if (prog.get("assists", 0) is int or prog.get("assists", 0) is float) else 0
		r.objectives = int(prog.get("objectives", 0)) if (prog.get("objectives", 0) is int or prog.get("objectives", 0) is float) else 0
		r.weapons = prog.get("weapons", {}) if prog.get("weapons", {}) is Dictionary else {}
		# Phase 21: the host's streak and multi-elimination counts (challenges.gd
		# match_counts keeps them in range).
		for k in ["best_streak", "multi_kills"]:
			r[k] = int(prog.get(k, 0)) if (prog.get(k, 0) is int or prog.get(k, 0) is float) else 0
	return r
