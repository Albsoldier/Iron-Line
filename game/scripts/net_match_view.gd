## A LAN client's view of the match, for the HUD: the same questions the match rules
## (skirmish.gd) answer in single player and on the host, answered from what the host
## sends (net_combat.gd): scores, the scoreboard, the timer, the kill feed, the death
## screen and the result. It decides nothing.
extends Node

const MatchSettings := preload("res://scripts/match_settings.gd")

## Same signals as skirmish.gd, for the HUD.
signal kill(killer: Node, victim: Node, headshot: bool)
signal match_over(result: Dictionary)

const TEAM_NAMES := {0: "Iron", 1: "Red Cell"}
const PLAYER_RESPAWN := 3.0

var settings: Dictionary = MatchSettings.defaults()
var mode := "tdm"
var difficulty := "normal"
var time_left := 0.0
var over := false
var result := {}
## No bots in LAN matches yet; the HUD may ask.
var bots: Array = []
## This computer's peer id, and the rows the host sent:
## [{id, name, team, kills, deaths, headshots, score}].
var my_id := 0
var rows: Array = []
var team_scores := {}
var player_respawn_left := 0.0
var last_killer_name := ""


func setup(match_settings: Dictionary, id: int) -> void:
	settings = MatchSettings.sanitize(match_settings)
	settings.player_plays = true
	mode = settings.mode
	difficulty = settings.difficulty
	time_left = float(settings.time_limit)
	my_id = id


func _process(delta: float) -> void:
	if not over and time_left > 0.0:
		time_left = maxf(time_left - delta, 0.0)  # the host corrects it with each update
	player_respawn_left = maxf(player_respawn_left - delta, 0.0)


func is_team_mode() -> bool:
	return mode == "tdm"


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


## The host ended the match.
func finish(new_result: Dictionary) -> void:
	if over:
		return
	over = true
	time_left = maxf(float(new_result.get("time_left", time_left)), 0.0)
	result = new_result
	result.scoreboard = scoreboard()
	match_over.emit(result)


## This computer's match for its own profile: {mode, difficulty, result, kills,
## deaths, headshots, lan}.
func report() -> Dictionary:
	var outcome := "loss"
	if result.get("draw", false):
		outcome = "draw"
	elif int(result.get("winner_team", -1)) == int(_my_row().get("team", -99)):
		outcome = "win"
	return {"mode": mode, "difficulty": difficulty, "result": outcome, "kills": player_kills,
			"deaths": player_deaths, "headshots": player_headshots, "lan": true}
