## A match in the arena: the player and the bots, their teams (team deathmatch) or
## everyone for themselves (free-for-all), gunfire noise that bots hear, callouts
## between bots, cover spots, safe respawns, kills and deaths, the score limit and
## the timer, and the result.
extends Node

const BotScript := preload("res://scripts/bot.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")

## killer and victim are soldiers (player or bots); killer can be null.
signal kill(killer: Node, victim: Node, headshot: bool)
## The match ended. See `result`.
signal match_over(result: Dictionary)

const PLAYER_RESPAWN := 3.0
const BOT_RESPAWN := 4.0
const GUN_NOISE := 70.0
const CALLOUT_RANGE := 35.0
const NAMES := ["Viper", "Hawk", "Bishop", "Raven", "Saber", "Ghost", "Mako", "Atlas", "Kodiak", "Falcon"]
## The bots' guns, by bot number: mostly rifles, with SMGs, shotguns and snipers.
const BOT_WEAPONS := ["rifle", "smg", "rifle", "shotgun", "sniper", "rifle", "smg", "rifle", "shotgun", "sniper"]
const TEAM_NAMES := {0: "Iron", 1: "Red Cell"}

var level  # arena_level.gd
var player
var settings: Dictionary = MatchSettings.defaults()
var mode := "tdm"
var difficulty := BotSkill.DEFAULT
var bots: Array = []
var soldiers: Array = []

## soldier -> {"kills": int, "deaths": int}
var stats := {}
## team -> kills scored by that team (in FFA every soldier is its own team)
var team_kills := {}
var time_left := 0.0
var over := false
## Set when the match ends: {reason, draw, winner_team, winner_name, player_won, scoreboard}
var result := {}

var player_kills := 0
var player_deaths := 0
var player_headshots := 0  # kills by headshot
var player_respawn_left := 0.0
var last_killer_name := ""

var _bot_respawns := {}  # bot -> seconds left
var _claimed_cover := {}  # bot -> cover point


func setup(arena, the_player, match_settings: Dictionary) -> void:
	level = arena
	player = the_player
	settings = MatchSettings.sanitize(match_settings)
	mode = settings.mode
	difficulty = settings.difficulty


func _ready() -> void:
	time_left = float(settings.time_limit)
	var skill := BotSkill.get_skill(difficulty)
	add_to_group("skirmish")
	if settings.player_plays:
		player.team = 0
		_join(player)
		player.died.connect(_on_died)
		player.weapon.fired.connect(func() -> void: noise(player.global_position, GUN_NOISE, player))
	else:
		_make_spectator()

	var teams: Array[int] = []
	if mode == "tdm":
		for i in int(settings.allies):
			teams.append(0)
		for i in int(settings.enemies):
			teams.append(1)
	else:
		for i in int(settings.ffa_bots):
			teams.append(i + 1)
	for i in teams.size():
		var bot := BotScript.new()
		bot.bot_name = NAMES[i % NAMES.size()]
		bot.name = "Bot_%s" % bot.bot_name
		bot.team = teams[i]
		bot.weapon_id = BOT_WEAPONS[i % BOT_WEAPONS.size()]
		bot.skill = skill
		bot.skirmish = self
		bot.rng.seed = hash(bot.bot_name) + i
		bot.nameplate = settings.player_plays and mode == "tdm" and teams[i] == player.team
		level.add_child(bot)
		bot.respawn_at(pick_spawn(bot.team))  # placed one by one, away from those already placed
		bot.died.connect(_on_died)
		bots.append(bot)
		_join(bot)
	if settings.player_plays:
		player.respawn_at(pick_spawn(player.team))


func _join(soldier) -> void:
	soldiers.append(soldier)
	stats[soldier] = {"kills": 0, "deaths": 0}
	if not team_kills.has(soldier.team):
		team_kills[soldier.team] = 0


func _make_spectator() -> void:
	player.team = -1
	player.alive = false
	player.visible = false
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.collision_layer = 0
	for rid_owner in player.get_children():
		if rid_owner is Area3D:
			rid_owner.collision_layer = 0


func is_team_mode() -> bool:
	return mode == "tdm"


func enemies_of(soldier) -> Array:
	var out := []
	for s in soldiers:
		if s.team != soldier.team and s.is_alive():
			out.append(s)
	return out


func team_name(team: int) -> String:
	return TEAM_NAMES.get(team, "Team %d" % team)


func team_score(team: int) -> int:
	return int(team_kills.get(team, 0))


## Gunfire at `pos`: every bot not on the shooter's team within earshot reacts.
func noise(pos: Vector3, radius: float, source) -> void:
	for b in bots:
		if b.alive and b.team != source.team:
			b.brain.hear(pos, radius)


## A bot that spots an enemy tells nearby teammates where it is (Hard and up).
func callout(bot, enemy_pos: Vector3) -> void:
	if not bool(bot.skill.get("callouts", false)) or mode != "tdm":
		return
	for b in bots:
		if b != bot and b.alive and b.team == bot.team and b.global_position.distance_to(bot.global_position) < CALLOUT_RANGE:
			b.brain.on_callout(enemy_pos)


## The nearest cover spot (within 20 m of the bot) that the threat can't see,
## not right next to the threat and not taken by another bot. Null if none.
func find_cover(bot, threat_eye: Vector3):
	var space: PhysicsDirectSpaceState3D = bot.get_world_3d().direct_space_state
	var best = null
	var best_d := INF
	for p: Vector3 in level.cover_points:
		var d: float = bot.global_position.distance_to(p)
		if d > 20.0 or d >= best_d or p.distance_to(threat_eye) < 6.0:
			continue
		if _taken(p, bot):
			continue
		var q := PhysicsRayQueryParameters3D.create(threat_eye, p + Vector3(0, 1.05, 0), 1)
		if space.intersect_ray(q).is_empty():
			continue
		best = p
		best_d = d
	if best != null:
		_claimed_cover[bot] = best
	return best


func _taken(p: Vector3, bot) -> bool:
	for other in _claimed_cover:
		if other != bot and is_instance_valid(other) and other.alive and _claimed_cover[other].distance_to(p) < 1.5:
			return true
	return false


## Where a soldier of `team` (re)spawns: out of enemies' sight, and far from them.
## Team deathmatch uses the team's own side; free-for-all uses every spawn point.
func pick_spawn(team: int) -> Transform3D:
	var spawns: Array = []
	if mode == "tdm" and team >= 0 and team < level.team_spawns.size():
		spawns = level.team_spawns[team]
	else:
		for side in level.team_spawns:
			spawns.append_array(side)
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var best: Vector3 = spawns[0]
	var best_score := -INF
	for p: Vector3 in spawns:
		var score := 0.0
		var nearest := 60.0
		for e in soldiers:
			if not e.is_alive():
				continue
			var d := p.distance_to(e.global_position)
			if d < 1.5:
				score -= 1000.0  # someone is standing there
			if e.team == team:
				continue
			nearest = minf(nearest, d)
			var q := PhysicsRayQueryParameters3D.create(e.eye_position(), p + Vector3(0, 1.5, 0), 1)
			if space.intersect_ray(q).is_empty():
				score -= 100.0  # an enemy would see you spawn
		score += nearest
		if score > best_score:
			best_score = score
			best = p
	var yaw := atan2(best.x, best.z)  # face the middle of the arena
	return Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), best)


func _on_died(victim, killer, headshot: bool) -> void:
	_claimed_cover.erase(victim)
	stats[victim].deaths += 1
	if killer != null and killer != victim and stats.has(killer):
		stats[killer].kills += 1
		if killer.team != victim.team:
			team_kills[killer.team] = team_score(killer.team) + 1
	if victim == player:
		player_deaths += 1
		player_respawn_left = PLAYER_RESPAWN
		last_killer_name = killer.display_name() if killer != null else ""
	else:
		_bot_respawns[victim] = BOT_RESPAWN
		if killer == player:
			player_kills += 1
			if headshot:
				player_headshots += 1
	kill.emit(killer, victim, headshot)
	if killer != null and team_score(killer.team) >= int(settings.score_limit):
		_end("score")


func _physics_process(delta: float) -> void:
	if over:
		return
	if int(settings.time_limit) > 0:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			_end("time")
			return
	if player_respawn_left > 0.0:
		player_respawn_left -= delta
		if player_respawn_left <= 0.0:
			player.respawn_at(pick_spawn(player.team))
	for b in _bot_respawns.keys():
		_bot_respawns[b] -= delta
		if _bot_respawns[b] <= 0.0:
			_bot_respawns.erase(b)
			b.respawn_at(pick_spawn(b.team))


## Rows for the scoreboard, best first: {name, team, kills, deaths, is_player}.
func scoreboard() -> Array:
	var rows := []
	for s in soldiers:
		rows.append({"name": s.display_name(), "team": s.team, "kills": int(stats[s].kills),
				"deaths": int(stats[s].deaths), "is_player": s == player})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.kills != b.kills:
			return a.kills > b.kills
		return a.deaths < b.deaths)
	return rows


## The team (TDM) or soldier's team (FFA) with the most kills, or -1 on a tie.
func leading_team() -> int:
	var best := -1
	var best_score := -1
	var tie := false
	for team in team_kills:
		var s := team_score(team)
		if s > best_score:
			best = team
			best_score = s
			tie = false
		elif s == best_score:
			tie = true
	return -1 if tie else best


func _end(reason: String) -> void:
	if over:
		return
	over = true
	for b in bots:
		b.trigger = false
	var winner := leading_team()
	var winner_name := ""
	if winner >= 0:
		if mode == "tdm":
			winner_name = team_name(winner)
		else:
			for s in soldiers:
				if s.team == winner:
					winner_name = s.display_name()
	result = {
		"reason": reason,
		"draw": winner < 0,
		"winner_team": winner,
		"winner_name": winner_name,
		"player_won": settings.player_plays and winner >= 0 and winner == player.team,
		"scoreboard": scoreboard(),
	}
	match_over.emit(result)


## The player's match, for progression: {mode, difficulty, result, kills, deaths, headshots}.
func player_match_report() -> Dictionary:
	var outcome := "loss"
	if result.get("draw", false):
		outcome = "draw"
	elif result.get("player_won", false):
		outcome = "win"
	return {"mode": mode, "difficulty": difficulty, "result": outcome,
			"kills": player_kills, "deaths": player_deaths, "headshots": player_headshots}
