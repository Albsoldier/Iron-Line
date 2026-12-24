## A bot's decisions, as a small state machine:
##   PATROL       walk between random places, looking where it goes
##   INVESTIGATE  go to a noise (gunfire) or to where it was shot from, look around
##   ENGAGE       an enemy is in sight: react, aim (imperfectly at first), fire bursts,
##                strafe or crouch depending on skill
##   SEEK_COVER   hurt: run to a spot the enemy can't see
##   IN_COVER     crouch and wait, then peek out
##   CHASE        lost sight: go to the last known position (Hard+ go around it)
## Perception runs a few times a second, not every frame, like a person's attention.
extends RefCounted

enum State { PATROL, INVESTIGATE, ENGAGE, SEEK_COVER, IN_COVER, CHASE }

const THINK_INTERVAL := 0.12
const RUN := 4.6
const WALK := 2.2
const STATE_NAMES := ["patrol", "investigate", "engage", "seek_cover", "in_cover", "chase"]

var bot  # bot.gd
var state := State.PATROL
var target = null           # the enemy being fought
var last_known := Vector3.ZERO
var has_last_known := false

var _think_left := 0.0
var _seen_time := 0.0       # how long the current target has been tracked
var _reaction_left := 0.0
var _burst_left := 0
var _pause_left := 0.0
var _error := Vector2.ZERO     # aim error on a disc around the target, radius 1 = full error
var _error_timer := 0.0
var _aim_head := false
var _strafe_timer := 0.0
var _state_time := 0.0
var _look_timer := 0.0
var _stuck_time := 0.0
var _cover_cooldown := 0.0
var _cover_wait := 0.0
var _lost_time := 0.0
var _shots_at_burst := 0
var _grenade_cooldown := 0.0
## Domination (Phase 13): the objective point it is heading to or holding.
var _objective = null


func _init(owner_bot) -> void:
	bot = owner_bot
	_think_left = bot.rng.randf() * THINK_INTERVAL  # spread the bots' thinking over frames


func reset() -> void:
	state = State.PATROL
	target = null
	has_last_known = false
	_burst_left = 0
	_pause_left = 0.0
	_state_time = 0.0
	_cover_cooldown = 0.0
	_objective = null
	bot.trigger = false


func state_name() -> String:
	return STATE_NAMES[state]


func is_fighting() -> bool:
	return state == State.ENGAGE or state == State.IN_COVER


## Someone left the match: stop fighting or chasing them.
func forget(soldier) -> void:
	if target == soldier:
		target = null
		if state in [State.ENGAGE, State.SEEK_COVER, State.IN_COVER, State.CHASE]:
			_set_state(State.PATROL)


func think(delta: float) -> void:
	if target != null and not is_instance_valid(target):
		target = null  # gone from the match
	_state_time += delta
	_cover_cooldown = maxf(_cover_cooldown - delta, 0.0)
	_grenade_cooldown = maxf(_grenade_cooldown - delta, 0.0)
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left += THINK_INTERVAL
		_perceive()
	match state:
		State.PATROL:
			_patrol(delta)
		State.INVESTIGATE, State.CHASE:
			_search(delta)
		State.ENGAGE:
			_engage(delta)
		State.SEEK_COVER:
			_seek_cover(delta)
		State.IN_COVER:
			_in_cover(delta)
	_check_stuck(delta)


func _set_state(s: State) -> void:
	if s == state:
		return
	state = s
	_state_time = 0.0
	if s != State.ENGAGE:
		bot.trigger = false
	if s != State.IN_COVER and s != State.ENGAGE:
		bot.crouching = false


# --- Perception -------------------------------------------------------------------

func _perceive() -> void:
	var seen = null
	var best := INF
	if bot.skirmish != null:
		for s in bot.skirmish.enemies_of(bot):
			if bot.can_see(s):
				var d: float = bot.global_position.distance_to(s.global_position)
				if s == target:
					d *= 0.6  # keep fighting the same enemy unless another is much closer
				if d < best:
					best = d
					seen = s
	if seen != null:
		if seen != target or state not in [State.ENGAGE, State.SEEK_COVER, State.IN_COVER]:
			_acquire(seen)
		last_known = seen.global_position
		has_last_known = true
		_lost_time = 0.0
		var hurt: bool = bot.health < 45
		if bool(bot.skill.uses_cover) and hurt and _cover_cooldown <= 0.0 and state == State.ENGAGE:
			_set_state(State.SEEK_COVER)
			_start_seek_cover()
		elif state in [State.PATROL, State.INVESTIGATE, State.CHASE]:
			_set_state(State.ENGAGE)
	elif state == State.ENGAGE:
		_lost_time += THINK_INTERVAL
		if _lost_time > 0.4:
			target = null
			_start_chase()


func _acquire(enemy) -> void:
	if enemy != target and bot.skirmish != null:
		bot.skirmish.callout(bot, enemy.global_position)
	if enemy != target:
		_seen_time = 0.0
		_reaction_left = float(bot.skill.reaction) * bot.rng.randf_range(0.85, 1.25)
		_burst_left = 0
		_pause_left = 0.0
		_aim_head = bot.rng.randf() < float(bot.skill.head_chance)
		_new_error_dir()
	target = enemy


## A noise: gunfire within hearing range draws it in, unless it's already fighting.
func hear(pos: Vector3, radius: float) -> void:
	if not bot.alive or state in [State.ENGAGE, State.SEEK_COVER, State.IN_COVER]:
		return
	var reach := minf(radius, float(bot.skill.hearing))
	if bot.global_position.distance_to(pos) > reach:
		return
	# People can only roughly tell where a shot came from.
	_investigate(pos, 3.0)


## A teammate called out an enemy's position.
func on_callout(pos: Vector3) -> void:
	if not bot.alive or state not in [State.PATROL, State.INVESTIGATE]:
		return
	_investigate(pos, 1.5)


func _investigate(pos: Vector3, uncertainty: float) -> void:
	# Domination: a far noise doesn't pull it off its objective.
	if _objective_needed() and bot.global_position.distance_to(pos) > 15.0:
		return
	var guess := pos + Vector3(bot.rng.randf_range(-uncertainty, uncertainty), 0, bot.rng.randf_range(-uncertainty, uncertainty))
	last_known = guess
	has_last_known = true
	_set_state(State.INVESTIGATE)
	_state_time = 0.0
	bot.go_to(_reachable(guess), RUN)
	bot.aim_target = pos + Vector3(0, 1.4, 0)


func on_damaged(from: Vector3, attacker) -> void:
	if not bot.alive:
		return
	if state in [State.PATROL, State.INVESTIGATE, State.CHASE]:
		# Turn to face where the shot came from; the next look will likely spot them.
		bot.aim_target = from
		last_known = from
		has_last_known = true
		if state == State.PATROL:
			_set_state(State.INVESTIGATE)
			bot.go_to(_reachable(from), RUN)
	elif state == State.IN_COVER:
		_cover_wait = minf(_cover_wait, 0.3)  # pinned: peek out sooner to fight back


# --- States -----------------------------------------------------------------------

func _patrol(delta: float) -> void:
	# Domination: the match gives an objective (a capture zone) instead of a random walk.
	var obj = bot.skirmish.objective_point(bot) if bot.skirmish != null and bot.skirmish.has_method("objective_point") else null
	if obj != null:
		var far: bool = bot.global_position.distance_to(obj) > 1.5
		if _objective == null or (obj as Vector3).distance_to(_objective) > 0.5 or (far and not bot.is_moving_to_target()):
			_objective = obj
			bot.go_to(obj, RUN)
		if far:
			_look_where_walking()
		else:
			# Holding the zone: look around for whoever comes.
			_look_timer -= delta
			if _look_timer <= 0.0:
				_look_timer = bot.rng.randf_range(0.8, 1.6)
				var yaw: float = bot.aim_yaw + bot.rng.randf_range(-2.4, 2.4)
				bot.aim_target = bot.eye_position() + Basis.from_euler(Vector3(0, yaw, 0)) * Vector3.FORWARD * 10.0
		return
	_objective = null
	if bot.arrived() or _state_time > 25.0:
		_state_time = 0.0
		bot.go_to(_random_point(), WALK)
	_look_where_walking()


func _search(delta: float) -> void:
	if state == State.CHASE:
		maybe_grenade()
	if not bot.arrived():
		if state == State.CHASE and has_last_known:
			bot.aim_target = last_known + Vector3(0, 1.4, 0)
		elif state == State.INVESTIGATE and _state_time > 0.8:
			_look_where_walking()
		return
	# Arrived: look around for a few seconds, then go back to patrolling.
	_look_timer -= delta
	if _look_timer <= 0.0:
		_look_timer = bot.rng.randf_range(0.6, 1.2)
		var yaw: float = bot.aim_yaw + bot.rng.randf_range(-2.2, 2.2)
		bot.aim_target = bot.eye_position() + Basis.from_euler(Vector3(0, yaw, 0)) * Vector3.FORWARD * 10.0
	if _state_time > 6.0 and bot.arrived():
		_set_state(State.PATROL)


func _engage(delta: float) -> void:
	if target == null or not target.is_alive():
		target = null
		bot.trigger = false
		_set_state(State.PATROL)
		return
	_seen_time += delta
	var skill: Dictionary = bot.skill

	# Aim: at the chest (or head), plus an error that shrinks the longer it tracks.
	_error_timer -= delta
	if _error_timer <= 0.0:
		_new_error_dir()
	var aim_point: Vector3 = target.head_position() if _aim_head else target.chest_position()
	var dist: float = bot.eye_position().distance_to(aim_point)
	var err_deg := lerpf(float(skill.aim_error_min), float(skill.aim_error), exp(-_seen_time / float(skill.aim_settle)))
	if bot.horizontal_speed() > 0.5:
		err_deg *= 1.3
	var to_target: Vector3 = (aim_point - bot.eye_position()).normalized()
	var right: Vector3 = to_target.cross(Vector3.UP).normalized()
	var up: Vector3 = right.cross(to_target)
	var offset: Vector3 = (right * _error.x + up * _error.y) * dist * tan(deg_to_rad(err_deg))
	bot.aim_target = aim_point + offset

	# Movement while fighting: short-range guns close in first.
	var cat := String(bot.gun_stats.get("category", ""))
	var preferred := 12.0 if cat == "shotgun" else (20.0 if cat == "smg" else 999.0)
	if dist > OBJECTIVE_FIGHT_RANGE and _objective_needed():
		# Domination: a far enemy doesn't stop it going for its zone (it shoots on the way).
		bot.crouching = false
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = 0.6
			bot.go_to(_objective, RUN * 0.75)
	elif dist > preferred:
		bot.crouching = false
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = 0.6
			var closer: Vector3 = aim_point.lerp(bot.global_position, (preferred * 0.7) / dist)
			bot.go_to(_reachable(closer), RUN)
	elif bool(skill.strafes):
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = bot.rng.randf_range(0.8, 1.8)
			if dist > 18.0 and bot.rng.randf() < 0.35:
				bot.crouching = true
				bot.stop_moving()
			else:
				bot.crouching = false
				var side: Vector3 = (aim_point - bot.global_position).cross(Vector3.UP).normalized()
				if bot.rng.randf() < 0.5:
					side = -side
				bot.go_to(_reachable(bot.global_position + side * bot.rng.randf_range(1.5, 3.5)), RUN * 0.7)
	else:
		bot.stop_moving()

	# Trigger: wait out the reaction time, then fire in bursts with pauses.
	if _reaction_left > 0.0:
		_reaction_left -= delta
		bot.trigger = false
		return
	if bot.is_reloading():
		bot.trigger = false
		return
	if _burst_left <= 0:
		bot.trigger = false
		_pause_left -= delta
		if _pause_left <= 0.0:
			var b: Vector2i = skill.burst
			_burst_left = bot.rng.randi_range(b.x, b.y)
			_shots_at_burst = bot.shots_fired
	else:
		# Only shoot once the gun is roughly on target.
		bot.trigger = bot.aim_offset_degrees() < 6.0
		if bot.shots_fired - _shots_at_burst >= _burst_left:
			_burst_left = 0
			var p: Vector2 = skill.burst_pause
			_pause_left = bot.rng.randf_range(p.x, p.y)


func _start_seek_cover() -> void:
	var threat: Vector3 = target.eye_position() if target != null else last_known + Vector3(0, 1.6, 0)
	var spot = bot.skirmish.find_cover(bot, threat) if bot.skirmish != null else null
	if spot == null:
		_cover_cooldown = 4.0
		_set_state(State.ENGAGE)
		return
	bot.crouching = false
	bot.go_to(spot, RUN)


func _seek_cover(_delta: float) -> void:
	bot.trigger = false
	if target != null and target.is_alive():
		bot.aim_target = target.chest_position()
	if bot.arrived() or _state_time > 6.0:
		_set_state(State.IN_COVER)
		bot.crouching = true
		_cover_wait = bot.rng.randf_range(1.5, 3.0)


func _in_cover(delta: float) -> void:
	bot.trigger = false
	bot.stop_moving()
	_cover_wait -= delta
	if _cover_wait > 0.0:
		return
	# Peek: stand and fight again.
	bot.crouching = false
	_cover_cooldown = 6.0
	if target != null and target.is_alive():
		_set_state(State.ENGAGE)
		_reaction_left = float(bot.skill.reaction) * 0.5
	else:
		_start_chase()


func _start_chase() -> void:
	bot.trigger = false
	if not has_last_known or _objective_needed():  # (domination: back to the objective)
		_set_state(State.PATROL)
		return
	_set_state(State.CHASE)
	var goal := last_known
	if bool(bot.skill.flanks):
		# Come at the last known position from the side instead of straight on.
		var from_dir: Vector3 = (last_known - bot.global_position)
		from_dir.y = 0.0
		if from_dir.length() > 6.0:
			var side := from_dir.normalized().cross(Vector3.UP) * (8.0 if bot.rng.randf() < 0.5 else -8.0)
			goal = last_known + side - from_dir.normalized() * 3.0
	bot.go_to(_reachable(goal), RUN)


## Hard and up: lob a grenade at where the enemy was last seen, if it's out of sight
## behind something and at a sensible distance.
func maybe_grenade() -> bool:
	if not bool(bot.skill.get("grenades", false)) or not has_last_known or _grenade_cooldown > 0.0:
		return false
	if _state_time < 0.5 or _state_time > 5.0:
		return false
	var d: float = bot.global_position.distance_to(last_known)
	if d < 8.0 or d > 28.0:
		return false
	if bot.line_clear(bot.eye_position(), last_known + Vector3(0, 1.0, 0)):
		return false  # in plain sight: no point, it would be seen
	_grenade_cooldown = 15.0
	return bot.throw_grenade_at(last_known)


# --- Helpers ------------------------------------------------------------------------

func _new_error_dir() -> void:
	# A new random point on the error disc every few tenths of a second, spread
	# evenly over the disc's area: sometimes close to dead on, sometimes at the edge.
	_error_timer = bot.rng.randf_range(0.2, 0.45)
	_error = Vector2.from_angle(bot.rng.randf() * TAU) * sqrt(bot.rng.randf())


func _look_where_walking() -> void:
	var v: Vector3 = bot.velocity
	v.y = 0.0
	if v.length() > 0.3:
		bot.aim_target = bot.eye_position() + v.normalized() * 10.0


## A random place it can walk to (the tops of containers are on the navigation mesh
## too, but nothing leads up there).
func _random_point() -> Vector3:
	var map: RID = bot.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return bot.global_position  # the map isn't ready in the first frame
	var from: Vector3 = bot.global_position
	for i in 8:
		var p := NavigationServer3D.map_get_random_point(map, 1, false)
		var path := NavigationServer3D.map_get_path(map, from, p, true)
		if path.size() > 1 and path[path.size() - 1].distance_to(p) < 1.0:
			return p
	return from


func _reachable(p: Vector3) -> Vector3:
	var map: RID = bot.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return p
	return NavigationServer3D.map_get_closest_point(map, p)


## If it is trying to walk but hasn't moved for a while, pick somewhere else.
func _check_stuck(delta: float) -> void:
	if bot.is_moving_to_target() and bot.horizontal_speed() < 0.3 and not bot.crouching:
		_stuck_time += delta
		if _stuck_time > 1.5:
			_stuck_time = 0.0
			if state == State.ENGAGE:
				bot.stop_moving()
			else:
				bot.go_to(_random_point(), bot.move_speed)
	else:
		_stuck_time = 0.0


## Domination: closer enemies than this are fought where the bot stands (cover,
## strafing); farther ones are shot at on the way to the zone.
const OBJECTIVE_FIGHT_RANGE := 22.0


## Domination: it has an objective point and isn't there yet (more than 3 m away).
func _objective_needed() -> bool:
	if _objective == null or bot.skirmish == null or not bot.skirmish.has_method("objective_point"):
		return false
	var obj = bot.skirmish.objective_point(bot)
	if obj == null:
		return false
	_objective = obj
	return bot.global_position.distance_to(obj) > 3.0
