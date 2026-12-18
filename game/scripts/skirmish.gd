## A fight in the arena: the player and the bots, who is an enemy of whom, gunfire
## noise that bots hear, cover spots, safe respawns, and the kill and death count.
## Phase 3 turns this into full match rules (teams, score limit, timer).
extends Node

const BotScript := preload("res://scripts/bot.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")

## killer and victim are soldiers (player or bots); killer can be null.
signal kill(killer: Node, victim: Node, headshot: bool)

const PLAYER_RESPAWN := 3.0
const BOT_RESPAWN := 4.0
const GUN_NOISE := 70.0
const NAMES := ["Viper", "Hawk", "Bishop", "Raven", "Saber", "Ghost", "Mako", "Atlas", "Kodiak", "Falcon"]

var level  # arena_level.gd
var player
var difficulty := BotSkill.DEFAULT
var bot_count := 5
var bots: Array = []
var soldiers: Array = []

var player_kills := 0
var player_deaths := 0
var player_respawn_left := 0.0
var last_killer_name := ""

var _bot_respawns := {}  # bot -> seconds left
var _claimed_cover := {}  # bot -> cover point


func setup(arena, the_player, level_name: String, count: int) -> void:
	level = arena
	player = the_player
	difficulty = level_name
	bot_count = count


func _ready() -> void:
	player.team = 0
	soldiers.append(player)
	player.died.connect(_on_died)
	player.weapon.fired.connect(func() -> void: noise(player.global_position, GUN_NOISE, player))
	var skill := BotSkill.get_skill(difficulty)
	for i in bot_count:
		var bot := BotScript.new()
		bot.name = "Bot_%s" % NAMES[i % NAMES.size()]
		bot.bot_name = NAMES[i % NAMES.size()]
		bot.team = 1
		bot.skill = skill
		bot.skirmish = self
		bot.rng.seed = hash(bot.bot_name) + i
		var spawns: Array = level.team_spawns[1]
		bot.position = spawns[i % spawns.size()]
		bot.rotation.y = PI  # face south, towards the other side
		level.add_child(bot)
		bot.died.connect(_on_died)
		bots.append(bot)
		soldiers.append(bot)


func enemies_of(soldier) -> Array:
	var out := []
	for s in soldiers:
		if s.team != soldier.team and s.is_alive():
			out.append(s)
	return out


## Gunfire at `pos`: every bot not on the shooter's team within earshot reacts.
func noise(pos: Vector3, radius: float, source) -> void:
	for b in bots:
		if b.alive and b.team != source.team:
			b.brain.hear(pos, radius)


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
		# Hidden if the threat can't see a crouched head there.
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


## The team's spawn point safest from its enemies: out of their sight, and far away.
func pick_spawn(team: int) -> Transform3D:
	var spawns: Array = level.team_spawns[team]
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var best: Vector3 = spawns[0]
	var best_score := -INF
	for p: Vector3 in spawns:
		var score := 0.0
		var nearest := INF
		for e in soldiers:
			if e.team == team or not e.is_alive():
				continue
			nearest = minf(nearest, p.distance_to(e.global_position))
			var q := PhysicsRayQueryParameters3D.create(e.eye_position(), p + Vector3(0, 1.5, 0), 1)
			if space.intersect_ray(q).is_empty():
				score -= 100.0  # an enemy would see you spawn
		score += minf(nearest, 60.0)
		if score > best_score:
			best_score = score
			best = p
	# Face the middle of the arena.
	var yaw := atan2(best.x, best.z)
	return Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), best)


func _on_died(victim, killer, headshot: bool) -> void:
	_claimed_cover.erase(victim)
	if victim == player:
		player_deaths += 1
		player_respawn_left = PLAYER_RESPAWN
		last_killer_name = killer.display_name() if killer != null else ""
	else:
		_bot_respawns[victim] = BOT_RESPAWN
		if killer == player:
			player_kills += 1
	kill.emit(killer, victim, headshot)


func _physics_process(delta: float) -> void:
	if player_respawn_left > 0.0:
		player_respawn_left -= delta
		if player_respawn_left <= 0.0:
			player.respawn_at(pick_spawn(player.team))
	for b in _bot_respawns.keys():
		_bot_respawns[b] -= delta
		if _bot_respawns[b] <= 0.0:
			_bot_respawns.erase(b)
			b.respawn_at(pick_spawn(b.team))
