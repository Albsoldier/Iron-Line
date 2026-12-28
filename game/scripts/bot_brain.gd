## A bot's decisions (Phase 24): a state machine whose calm states are chosen by a
## small utility decision, made every few tenths of a second (the difficulty's
## "decide"), never every frame. Shared by every bot; personalities (bot_personality.gd)
## and the difficulty (bot_skill.gd) only change its numbers.
##
## States (the first six keep their numbers from before Phase 24):
##   PATROL        walk to places in its squad's area (or the map), looking where it goes
##   INVESTIGATE   go to a noise, a hit or a squadmate's report, look around
##   ENGAGE        an enemy is in sight: react, aim (imperfectly at first), fire bursts,
##                 strafe or crouch (skill), never through a teammate
##   SEEK_COVER    hurt: run to a spot the enemy can't see
##   IN_COVER      crouch and wait, then peek out
##   CHASE         lost sight: go to the last known position (Hardened+ round it)
##   IDLE          stand and look around (between areas, holding a position)
##   ALERT         hit or startled by something unseen: stop and scan towards it
##   REPOSITION    fighting too long from one spot: move to another
##   RETREAT       badly hurt and outnumbered: fall back towards its squad
##   REGROUP       go back to its squad (after a retreat, or when far from it)
##   FOLLOW_SQUAD  keep with its squad leader, at its own place round them
##   OBJECTIVE     go to and hold the mode's objective (domination zones)
##   RESPAWN       dead, waiting to respawn
##
## Awareness: it can only notice someone in its field of view, in range and with a
## clear line (bot.gd can_see); noticing takes time (more far away and at the edge
## of its view), and is surer at higher difficulty. It remembers a sighting for a
## while, hears gunfire within its hearing, feels where a hit came from, and hears
## its squadmates' reports (squads.gd). Nothing else: no wallhacks, no omniscience.
## Avoiding flip-flopping: each calm state is kept for a minimum time, and a decision
## only switches when the new choice is clearly better.
extends RefCounted

const Personality := preload("res://scripts/bot_personality.gd")

enum State { PATROL, INVESTIGATE, ENGAGE, SEEK_COVER, IN_COVER, CHASE, IDLE, ALERT, REPOSITION, RETREAT, REGROUP,
		FOLLOW_SQUAD, OBJECTIVE, RESPAWN }

const THINK_INTERVAL := 0.12
const RUN := 4.6
const WALK := 2.2
const STATE_NAMES := ["patrol", "investigate", "engage", "seek_cover", "in_cover", "chase", "idle", "alert", "reposition",
		"retreat", "regroup", "follow_squad", "objective", "respawn"]
## The states its decisions choose between (the others run to their own end).
const CALM := [State.PATROL, State.IDLE, State.FOLLOW_SQUAD, State.REGROUP, State.OBJECTIVE]
## Minimum seconds in a calm state before a decision may change it.
const DWELL := {State.PATROL: 1.5, State.IDLE: 1.0, State.FOLLOW_SQUAD: 1.2, State.REGROUP: 2.0, State.OBJECTIVE: 1.5}
## Within this, anyone in view is noticed at once; perception runs every other tick
## for a bot farther than FAR_FROM_HUMANS from every human and not fighting.
const POINT_BLANK := 4.0
const FAR_FROM_HUMANS := 60.0

var bot  # bot.gd
var state := State.PATROL
var target = null           # the enemy being fought
var last_known := Vector3.ZERO
var has_last_known := false
## Phase 24: its squad (squads.gd), its personality profile, what it remembers.
var squad = null
var profile: Dictionary = Personality.get_profile("standard")
## enemy -> {pos, time, how ("seen", "hit", "heard", "squad")}
var memory := {}
## enemy -> 0..1: how close it is to noticing someone in view
var awareness := {}
## For the debug overlay and tests.
var last_decision := ""
var stuck_count := 0
var cover_spot = null
## The last squadmate's sighting that reached it (debug overlay, tests).
var last_report = null

var _think_left := 0.0
var _decide_left := 0.0
var _clock := 0.0
var _tick := 0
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
var _fight_spot := Vector3.INF
var _fight_time := 0.0
var _ally_check := 0.0
var _ally_blocking := false
var _recent_cover: Array = []  # [[spot, time]]: not the same spot again at once
var _idle_until := 0.0
var _glance_until := 0.0
var _replace_left := 0.0
var _press_objective := true
var _objective_left := 0.0
## Domination (Phase 13): the objective point it is heading to or holding.
var _objective = null


func _init(owner_bot) -> void:
	bot = owner_bot
	_think_left = bot.rng.randf() * THINK_INTERVAL  # spread the bots' thinking over frames
	_decide_left = bot.rng.randf() * 0.5


func reset() -> void:
	state = State.PATROL
	target = null
	has_last_known = false
	_burst_left = 0
	_pause_left = 0.0
	_state_time = 0.0
	_cover_cooldown = 0.0
	_objective = null
	_decide_left = 0.0
	_fight_spot = Vector3.INF
	memory.clear()
	awareness.clear()
	cover_spot = null
	bot.trigger = false


func state_name() -> String:
	return STATE_NAMES[state]


func is_fighting() -> bool:
	return state == State.ENGAGE or state == State.IN_COVER


func set_personality(id: String) -> void:
	profile = Personality.get_profile(id)


## Someone left the match: stop fighting or chasing them.
func forget(soldier) -> void:
	memory.erase(soldier)
	awareness.erase(soldier)
	if target == soldier:
		target = null
		if state in [State.ENGAGE, State.SEEK_COVER, State.IN_COVER, State.CHASE, State.REPOSITION]:
			_set_state(State.PATROL)


## Dead: nothing to do until it respawns (the match calls reset() then).
func on_died() -> void:
	_set_state(State.RESPAWN)
	target = null
	bot.trigger = false


func think(delta: float) -> void:
	if target != null and not is_instance_valid(target):
		target = null  # gone from the match
	if state == State.RESPAWN:
		_set_state(State.PATROL)
	_clock += delta
	_state_time += delta
	_cover_cooldown = maxf(_cover_cooldown - delta, 0.0)
	_grenade_cooldown = maxf(_grenade_cooldown - delta, 0.0)
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left += THINK_INTERVAL
		_tick += 1
		# Far from every human and not fighting: look half as often (cheaper, unseen).
		if _tick % 2 == 0 or is_fighting() or _near_humans():
			_perceive()
	_decide_left -= delta
	if _decide_left <= 0.0:
		_decide_left = float(bot.skill.get("decide", 0.4)) * bot.rng.randf_range(0.85, 1.15)
		_decide()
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
		State.IDLE:
			_idle(delta)
		State.ALERT:
			_alert(delta)
		State.REPOSITION:
			_reposition(delta)
		State.RETREAT:
			_retreat(delta)
		State.REGROUP, State.FOLLOW_SQUAD:
			_with_squad(delta)
		State.OBJECTIVE:
			_objective_state(delta)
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

func _near_humans() -> bool:
	if bot.skirmish == null or bot.skirmish.humans.is_empty():
		return true  # (bots-only matches: everyone counts)
	for h in bot.skirmish.humans:
		if is_instance_valid(h) and h.global_position.distance_to(bot.global_position) < FAR_FROM_HUMANS:
			return true
	return false


## Noticing: someone in view builds up awareness until it notices them (at once up
## close); out of view it fades. Only can_see() decides what is in view.
func _perceive() -> void:
	var seen = null
	var best := INF
	if bot.skirmish != null:
		var sight := float(bot.skill.sight_range)
		var rate_base := 6.0 * float(bot.skill.get("notice", 1.0)) * float(profile.awareness)
		var attentive: bool = bot.rng.randf() <= float(bot.skill.get("consistency", 1.0))
		var look := Basis.from_euler(Vector3(0, bot.aim_yaw, 0)) * Vector3.FORWARD
		var reach := (sight + 1.0) * (sight + 1.0)
		var here: Vector3 = bot.global_position
		for s in bot.skirmish.enemies_of(bot):
			# (Out of range: no need for the sight checks, nor anything to fade.)
			if here.distance_squared_to(s.global_position) > reach:
				if awareness.has(s):
					awareness.erase(s)
				continue
			if not bot.can_see(s):
				awareness[s] = maxf(float(awareness.get(s, 0.0)) - 0.6 * THINK_INTERVAL, 0.0)
				continue
			var d: float = bot.global_position.distance_to(s.global_position)
			var a := float(awareness.get(s, 0.0))
			if d < POINT_BLANK or s == target or _remembers(s, 1.5):
				a = 1.0  # up close, or someone it is already fighting or just saw
			elif attentive:
				var far := clampf(1.0 - (d - 12.0) / maxf(sight - 12.0, 1.0) * 0.65, 0.35, 1.0)
				var flat := Vector3(s.global_position.x - bot.global_position.x, 0, s.global_position.z - bot.global_position.z)
				var edge := 1.0 if flat.length() < 0.01 or rad_to_deg(look.angle_to(flat.normalized())) < 25.0 else 0.6
				a += rate_base * far * edge * THINK_INTERVAL
			awareness[s] = minf(a, 1.0)
			if a < 1.0:
				# Half-noticed (movement at the edge of its view): it glances that way.
				if a > 0.25 and state in CALM:
					bot.aim_target = s.chest_position()
					_glance_until = _clock + 0.8
				continue
			remember(s, s.global_position, "seen")
			if s == target:
				d *= 0.6  # keep fighting the same enemy unless another is much closer
			if d < best:
				best = d
				seen = s
	if seen != null:
		if seen != target or state not in [State.ENGAGE, State.SEEK_COVER, State.IN_COVER, State.REPOSITION, State.RETREAT]:
			_acquire(seen)
		last_known = seen.global_position
		has_last_known = true
		_lost_time = 0.0
		# (Domination: the zones come first: bots hide only when badly hurt.)
		var hurt: bool = bot.health < (mini(int(profile.cover_health), 35) if _objective_mode() else int(profile.cover_health))
		# Hurt: cover first; badly hurt and outnumbered with no cover to go to: fall back.
		if bool(bot.skill.uses_cover) and hurt and _cover_cooldown <= 0.0 and state == State.ENGAGE:
			_set_state(State.SEEK_COVER)
			_start_seek_cover()
		elif state in [State.ENGAGE, State.REPOSITION] and _cover_cooldown > 0.0 and _should_retreat():
			_start_retreat()
		elif state in [State.PATROL, State.INVESTIGATE, State.CHASE, State.IDLE, State.ALERT, State.REGROUP, State.FOLLOW_SQUAD, State.OBJECTIVE]:
			_set_state(State.ENGAGE)
	elif state == State.ENGAGE:
		_lost_time += THINK_INTERVAL
		if _lost_time > 0.4:
			target = null
			_start_chase()


func remember(enemy, pos: Vector3, how: String) -> void:
	memory[enemy] = {"pos": pos, "time": _clock, "how": how}


## Whether it saw `enemy` within the last `seconds`.
func _remembers(enemy, seconds: float) -> bool:
	var m = memory.get(enemy)
	return m != null and String(m.how) == "seen" and _clock - float(m.time) < seconds


## The freshest memory still kept (the difficulty's and personality's memory span), or {}.
func recent_memory() -> Dictionary:
	var span := float(bot.skill.get("memory", 6.0)) * float(profile.memory)
	var best := {}
	for e in memory.keys():
		var m: Dictionary = memory[e]
		if _clock - float(m.time) > span or not is_instance_valid(e) or not e.is_alive():
			memory.erase(e)
			continue
		if best.is_empty() or float(m.time) > float(best.time):
			best = m
	return best


func _acquire(enemy) -> void:
	if enemy != target and bot.skirmish != null:
		bot.skirmish.callout(bot, enemy.global_position)
		if bot.skirmish.get("squads") != null:
			bot.skirmish.squads.report(bot, enemy.global_position)
	if enemy != target:
		_seen_time = 0.0
		_reaction_left = float(bot.skill.reaction) * bot.rng.randf_range(0.85, 1.25)
		_burst_left = 0
		_pause_left = 0.0
		_aim_head = bot.rng.randf() < float(bot.skill.head_chance)
		_new_error_dir()
		_fight_spot = bot.global_position
		_fight_time = 0.0
		_press_objective = bot.rng.randf() < 0.5 + 0.5 * float(profile.aggression)
	target = enemy


## A noise: gunfire within hearing range draws it in, unless it's already fighting.
func hear(pos: Vector3, radius: float) -> void:
	if not bot.alive or state in [State.ENGAGE, State.SEEK_COVER, State.IN_COVER, State.REPOSITION, State.RETREAT]:
		return
	var reach := minf(radius, float(bot.skill.hearing))
	if bot.global_position.distance_to(pos) > reach:
		return
	# People can only roughly tell where a shot came from.
	_investigate(pos, 3.0)


## A teammate called out an enemy's position.
func on_callout(pos: Vector3) -> void:
	if not bot.alive or state not in [State.PATROL, State.INVESTIGATE, State.IDLE, State.FOLLOW_SQUAD, State.REGROUP]:
		return
	_investigate(pos, 1.5)


## A squadmate's sighting reached it (squads.gd, after the difficulty's delay). Calm
## bots go and look, keener ones (aggression, exploration) more often; the rest just
## turn that way.
func on_squad_report(pos: Vector3) -> void:
	if not bot.alive:
		return
	last_report = pos
	remember_report(pos)
	if state not in CALM:
		return
	if state == State.OBJECTIVE or _objective_mode():
		# Domination: it keeps to the zones and only looks that way.
		bot.aim_target = pos + Vector3(0, 1.4, 0)
		_glance_until = _clock + 1.5
		return
	if bot.rng.randf() < 0.35 + 0.4 * float(profile.aggression) + 0.2 * float(profile.exploration):
		_investigate(pos, 2.5)
	else:
		bot.aim_target = pos + Vector3(0, 1.4, 0)
		_glance_until = _clock + 1.5


## A squadmate's report is kept as the last known position if it has nothing fresher.
func remember_report(pos: Vector3) -> void:
	if not has_last_known or state not in [State.ENGAGE, State.CHASE]:
		last_known = pos
		has_last_known = true


func _investigate(pos: Vector3, uncertainty: float) -> void:
	# Domination: a far noise doesn't pull it off the zones (also just after a respawn,
	# before it has been given one).
	if (_objective_needed() or _objective_mode()) and bot.global_position.distance_to(pos) > 15.0:
		return
	var guess := pos + Vector3(bot.rng.randf_range(-uncertainty, uncertainty), 0, bot.rng.randf_range(-uncertainty, uncertainty))
	last_known = guess
	has_last_known = true
	_set_state(State.INVESTIGATE)
	_state_time = 0.0
	bot.go_to(_reachable(guess), RUN)
	bot.aim_target = pos + Vector3(0, 1.4, 0)


## Hit (game_authority.gd applied the damage; this only reacts). If it can see who
## did it, it fights back at once; if not, it stops and looks towards the shot
## (ALERT), then goes to check. Badly hurt and outnumbered, it falls back.
func on_damaged(from: Vector3, attacker) -> void:
	if not bot.alive:
		return
	if attacker != null and is_instance_valid(attacker) and attacker != bot and "team" in attacker and attacker.team != bot.team:
		var visible: bool = bot.can_see(attacker)
		remember(attacker, attacker.global_position if visible else from, "hit")
		if visible:
			awareness[attacker] = 1.0
	if state in [State.PATROL, State.INVESTIGATE, State.CHASE, State.IDLE, State.FOLLOW_SQUAD, State.REGROUP, State.OBJECTIVE, State.ALERT]:
		# Turn to face where the shot came from; the next look will likely spot them.
		bot.aim_target = from
		last_known = from
		has_last_known = true
		if state in [State.PATROL, State.IDLE, State.FOLLOW_SQUAD, State.REGROUP]:
			_set_state(State.ALERT)
			bot.stop_moving()
	elif state == State.IN_COVER:
		_cover_wait = minf(_cover_wait, 0.3)  # pinned: peek out sooner to fight back
	if state in [State.ENGAGE, State.REPOSITION] and (_cover_cooldown > 0.0 or not bool(bot.skill.uses_cover)) and _should_retreat():
		_start_retreat()


# --- Deciding (calm states) ------------------------------------------------------

## What to do when not fighting: the best-scoring of a few options, kept for a minimum
## time (DWELL) and only changed for a clearly better one.
func _decide() -> void:
	if not bot.alive or state not in CALM:
		return
	_avoid_blocking_humans()
	if _state_time < float(DWELL.get(state, 1.0)) * (0.7 + 0.6 * float(profile.steadiness)):
		return
	var scores := {}
	var obj = bot.skirmish.objective_point(bot) if bot.skirmish != null and bot.skirmish.has_method("objective_point") else null
	if obj != null:
		scores[State.OBJECTIVE] = 0.6 + 0.5 * float(profile.objective)
	var with_squad := _squads_on()
	var leader = squad.leader if squad != null else null
	if with_squad and leader != null and is_instance_valid(leader) and leader != bot and leader.alive and obj == null:
		var d: float = bot.global_position.distance_to(leader.global_position)
		var follow := float(profile.follow)
		if d > follow * 3.0:
			scores[State.REGROUP] = 0.7 + 0.6 * float(profile.cohesion)
		elif d > follow * 1.4:
			scores[State.FOLLOW_SQUAD] = 0.45 + 0.6 * float(profile.cohesion)
		else:
			scores[State.IDLE] = 0.35 + 0.3 * float(profile.cohesion)
	if obj == null:
		scores[State.PATROL] = 0.4 + 0.4 * float(profile.exploration) + (0.25 if leader == bot or not with_squad else 0.0)
	if state == State.IDLE and _clock < _idle_until:
		scores[State.IDLE] = maxf(float(scores.get(State.IDLE, 0.0)), 1.0)
	# A recent memory of an enemy: go and look (keener personalities more).
	var m := recent_memory()
	var chase := 0.3 + 0.6 * float(profile.aggression) if not m.is_empty() and obj == null else 0.0
	var best = state
	var best_score := float(scores.get(state, 0.0)) + 0.15  # (hysteresis: keep doing this unless clearly better)
	for k in scores:
		var v: float = float(scores[k]) + bot.rng.randf() * 0.15 * (1.0 - float(profile.steadiness))
		if v > best_score:
			best_score = v
			best = k
	if chase > best_score:
		last_known = m.pos
		has_last_known = true
		last_decision = "chase memory"
		_start_chase()
		return
	if best == state:
		return
	last_decision = STATE_NAMES[best]
	_set_state(best)
	match best:
		State.OBJECTIVE:
			_objective = obj
			bot.go_to(obj, RUN)
		State.REGROUP, State.FOLLOW_SQUAD:
			bot.go_to(_squad_place(), RUN if best == State.REGROUP else WALK * 1.4)
		State.IDLE:
			bot.stop_moving()
			_idle_until = _clock + bot.rng.randf_range(1.5, 3.5) * (0.6 + float(profile.caution))
		State.PATROL:
			bot.go_to(_patrol_point(), WALK)


func _squads_on() -> bool:
	return squad != null and bot.skirmish != null and bot.skirmish.get("squads") != null and bot.skirmish.squads.enabled


## Friendly bots don't stand in a human teammate's way: one within 1.8 m of a moving
## teammate steps aside.
func _avoid_blocking_humans() -> void:
	if bot.skirmish == null:
		return
	for h in bot.skirmish.humans:
		if not is_instance_valid(h) or h.team != bot.team or not h.is_alive():
			continue
		var to: Vector3 = bot.global_position - h.global_position
		to.y = 0.0
		if to.length() < 1.8 and Vector2(h.velocity.x, h.velocity.z).length() > 1.0:
			var side := Vector3(-h.velocity.z, 0, h.velocity.x).normalized()
			if side.dot(to) < 0.0:
				side = -side
			bot.go_to(_reachable(bot.global_position + side * 2.5), WALK * 1.5)
			last_decision = "make way"
			return


## Its place near the squad leader: round them at its personality's distance, each
## member at its own angle (no crowding on one spot).
func _squad_place() -> Vector3:
	var leader = squad.leader if squad != null else null
	if leader == null or not is_instance_valid(leader):
		return bot.global_position
	var slot: int = squad.slot_of(bot)
	var a := TAU * float(slot) / 3.0 + 0.6
	var r := float(profile.follow) * 0.8
	return _reachable(leader.global_position + Vector3(cos(a) * r, 0, sin(a) * r))


## Where to walk: in its squad's area (a random reachable spot near it), farther out
## for explorers, or anywhere on the map with no squad.
func _patrol_point() -> Vector3:
	var goal = squad.goal if _squads_on() else null
	if goal != null:
		var r := 4.0 + 10.0 * float(profile.exploration)
		var near: Vector3 = goal + Vector3(bot.rng.randf_range(-r, r), 0, bot.rng.randf_range(-r, r))
		return _reachable(near)
	return _random_point()


# --- States -----------------------------------------------------------------------

func _patrol(delta: float) -> void:
	# Domination: the match gives an objective (a capture zone) instead of a random walk
	# (asked a few times a second, not every frame).
	_objective_left -= delta
	var obj = null
	if _objective_left <= 0.0:
		_objective_left = 0.3
		obj = bot.skirmish.objective_point(bot) if bot.skirmish != null and bot.skirmish.has_method("objective_point") else null
	if obj != null:
		_set_state(State.OBJECTIVE)
		_objective = obj
		bot.go_to(obj, RUN)
		return
	_objective = null
	if bot.arrived() or _state_time > 25.0:
		_state_time = 0.0
		bot.go_to(_patrol_point(), WALK)
	_look_where_walking()


## Domination: go to the zone the match gives it and hold it, looking around.
func _objective_state(delta: float) -> void:
	var obj = bot.skirmish.objective_point(bot) if bot.skirmish != null and bot.skirmish.has_method("objective_point") else null
	if obj == null:
		_set_state(State.PATROL)
		return
	var far: bool = bot.global_position.distance_to(obj) > 1.5
	if _objective == null or (obj as Vector3).distance_to(_objective) > 0.5 or (far and not bot.is_moving_to_target()):
		_objective = obj
		bot.go_to(obj, RUN)
	if far:
		_look_where_walking()
	else:
		_scan(delta, 0.8, 1.6, 2.4)


func _idle(delta: float) -> void:
	bot.stop_moving()
	_scan(delta, 0.9, 1.8, 2.2)


func _with_squad(delta: float) -> void:
	var leader = squad.leader if squad != null else null
	if leader == null or not is_instance_valid(leader) or leader == bot or not leader.alive:
		_set_state(State.PATROL)
		return
	var d: float = bot.global_position.distance_to(leader.global_position)
	if d < float(profile.follow) * 1.1 and state == State.REGROUP:
		_set_state(State.FOLLOW_SQUAD)
	# A new place near the leader every second or so (it moves), not every frame.
	_replace_left -= delta
	if _replace_left <= 0.0:
		_replace_left = bot.rng.randf_range(0.9, 1.3)
		var place := _squad_place()
		if place.distance_to(bot.global_position) > 1.2:
			bot.go_to(place, RUN if state == State.REGROUP else WALK * 1.4)
		else:
			bot.stop_moving()
	_look_where_walking()


## Startled (a hit from someone unseen): stop and scan towards it, then go and check.
func _alert(_delta: float) -> void:
	bot.stop_moving()
	if has_last_known:
		bot.aim_target = last_known + Vector3(0, 1.4, 0)
	if _state_time > 1.2 + 0.8 * float(profile.caution):
		if has_last_known and float(profile.aggression) + bot.rng.randf() * 0.5 > 0.45:
			_investigate(last_known, 2.0)
		else:
			_set_state(State.IDLE)
			_idle_until = _clock + 1.5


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
	_scan(delta, 0.6, 1.2, 2.2)
	if _state_time > 6.0 and bot.arrived():
		_set_state(State.PATROL)


func _engage(delta: float) -> void:
	if target == null or not target.is_alive():
		target = null
		bot.trigger = false
		_set_state(State.PATROL)
		return
	_seen_time += delta
	_fight_time += delta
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

	# Too long fighting from one spot (and able to use cover): move to another.
	if bool(skill.uses_cover) and _fight_time > float(profile.reposition) and _fight_spot != Vector3.INF \
			and bot.global_position.distance_to(_fight_spot) < 3.0 and _cover_cooldown <= 0.0:
		_start_reposition()
		return

	# Movement while fighting: short-range guns close in first; aggressive bots press.
	var cat := String(bot.gun_stats.get("category", ""))
	var preferred := 12.0 if cat == "shotgun" else (20.0 if cat == "smg" else 999.0)
	preferred *= lerpf(1.25, 0.75, float(profile.aggression))
	if _objective_needed() and (dist > OBJECTIVE_FIGHT_RANGE or (dist > 8.0 and _press_objective)):
		# Domination: the zone comes first: it keeps advancing on it and shoots on the
		# way, unless the enemy is close (or, for the cautious now and then, it holds to
		# fight: decided once per enemy, not every frame).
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
	elif bool(skill.strafes) or _ally_blocking:
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = bot.rng.randf_range(0.8, 1.8)
			if dist > 18.0 and bot.rng.randf() < 0.35 * (0.5 + float(profile.caution)) and not _ally_blocking:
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

	# Trigger: wait out the reaction time, then fire in bursts with pauses; never with
	# a teammate in the line of fire.
	if _reaction_left > 0.0:
		_reaction_left -= delta
		bot.trigger = false
		return
	if bot.is_reloading():
		bot.trigger = false
		return
	_ally_check -= delta
	if _ally_check <= 0.0:
		_ally_check = 0.2
		_ally_blocking = _teammate_in_line(aim_point)
	if _ally_blocking:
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


## A teammate (bot or player) between it and where it aims: their whole body (the
## soldiers' collision layer, 2) as well as their hitboxes (4), so a line through the
## gap between two hitboxes still counts.
func _teammate_in_line(aim_point: Vector3) -> bool:
	if bot.skirmish == null:
		return false
	var q := PhysicsRayQueryParameters3D.create(bot.eye_position(), aim_point, 2 | 4, bot.hitbox_rids())
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hit: Dictionary = bot.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return false
	var node = hit.collider
	while node != null and not ("team" in node):
		node = node.get_parent()
	return node != null and node != target and node.team == bot.team


func _start_seek_cover() -> void:
	var threat: Vector3 = target.eye_position() if target != null else last_known + Vector3(0, 1.6, 0)
	var spot = bot.skirmish.find_cover(bot, threat) if bot.skirmish != null else null
	if spot != null and _recently_used(spot):
		spot = null
	if spot == null:
		_cover_cooldown = 4.0
		_set_state(State.ENGAGE)
		return
	cover_spot = spot
	_recent_cover.append([spot, _clock])
	bot.crouching = false
	bot.go_to(spot, RUN)


func _recently_used(spot: Vector3) -> bool:
	_recent_cover = _recent_cover.filter(func(e: Array) -> bool: return _clock - float(e[1]) < 8.0)
	for e in _recent_cover:
		if (e[0] as Vector3).distance_to(spot) < 1.5:
			return true
	return false


func _seek_cover(_delta: float) -> void:
	bot.trigger = false
	if target != null and target.is_alive():
		bot.aim_target = target.chest_position()
	if bot.arrived() or _state_time > 6.0:
		_set_state(State.IN_COVER)
		bot.crouching = true
		_cover_wait = bot.rng.randf_range(1.5, 3.0) * (0.7 + 0.6 * float(profile.caution))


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
		_fight_spot = bot.global_position
		_fight_time = 0.0
	else:
		_start_chase()


## Move to a different fighting position: a cover spot, else a few metres sideways.
func _start_reposition() -> void:
	var threat: Vector3 = target.eye_position() if target != null else last_known + Vector3(0, 1.6, 0)
	var spot = bot.skirmish.find_cover(bot, threat) if bot.skirmish != null else null
	if spot == null or _recently_used(spot) or (spot as Vector3).distance_to(bot.global_position) < 2.5:
		var side: Vector3 = (threat - bot.global_position).cross(Vector3.UP).normalized() * (1.0 if bot.rng.randf() < 0.5 else -1.0)
		spot = _reachable(bot.global_position + side * bot.rng.randf_range(4.0, 7.0))
	cover_spot = spot
	_recent_cover.append([spot, _clock])
	_cover_cooldown = 3.0
	_set_state(State.REPOSITION)
	bot.trigger = false
	bot.go_to(spot, RUN)
	last_decision = "reposition"


func _reposition(_delta: float) -> void:
	if target != null and target.is_alive():
		bot.aim_target = target.chest_position()
	if bot.arrived() or _state_time > 5.0:
		_fight_spot = bot.global_position
		_fight_time = 0.0
		_set_state(State.ENGAGE if target != null and target.is_alive() else State.IDLE)


## Badly hurt and outnumbered (enemies it has just seen nearby against teammates
## near it): fall back, unless very aggressive.
func _should_retreat() -> bool:
	if bot.health >= int(profile.retreat_health) or state == State.RETREAT or bot.skirmish == null:
		return false
	if _objective_mode():
		return false  # (domination: it fights for the zone, from cover if need be)
	if float(profile.aggression) >= 0.8:
		return false
	var enemies := 0
	for e in memory:
		if is_instance_valid(e) and _remembers(e, 3.0) and e.global_position.distance_to(bot.global_position) < 30.0:
			enemies += 1
	var allies := 0
	for b in bot.skirmish.bots:
		if b != bot and is_instance_valid(b) and b.alive and b.team == bot.team and b.global_position.distance_to(bot.global_position) < 15.0:
			allies += 1
	return enemies > allies


## Fall back towards its squad leader, or away from the enemy, not shooting.
func _start_retreat() -> void:
	_set_state(State.RETREAT)
	bot.trigger = false
	var leader = squad.leader if squad != null else null
	var goal: Vector3
	if leader != null and is_instance_valid(leader) and leader != bot and leader.alive:
		goal = leader.global_position
	else:
		var away: Vector3 = bot.global_position - (last_known if has_last_known else bot.global_position + Vector3.FORWARD)
		away.y = 0.0
		goal = bot.global_position + away.normalized() * 12.0
	bot.go_to(_reachable(goal), RUN)
	last_decision = "retreat"


func _retreat(_delta: float) -> void:
	bot.trigger = false
	_look_where_walking()
	if bot.arrived() or _state_time > 6.0:
		_set_state(State.REGROUP if _squads_on() else State.IDLE)
		_cover_cooldown = 4.0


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


## Hardened and up: lob a grenade at where the enemy was last seen, if it's out of
## sight behind something and at a sensible distance.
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

func _scan(delta: float, lo: float, hi: float, swing: float) -> void:
	if _clock < _glance_until:
		return
	_look_timer -= delta
	if _look_timer <= 0.0:
		_look_timer = bot.rng.randf_range(lo, hi)
		var yaw: float = bot.aim_yaw + bot.rng.randf_range(-swing, swing)
		bot.aim_target = bot.eye_position() + Basis.from_euler(Vector3(0, yaw, 0)) * Vector3.FORWARD * 10.0


func _new_error_dir() -> void:
	# A new random point on the error disc every few tenths of a second, spread
	# evenly over the disc's area: sometimes close to dead on, sometimes at the edge.
	_error_timer = bot.rng.randf_range(0.2, 0.45)
	_error = Vector2.from_angle(bot.rng.randf() * TAU) * sqrt(bot.rng.randf())


func _look_where_walking() -> void:
	if _clock < _glance_until:
		return  # (looking at something it half-noticed)
	var v: Vector3 = bot.velocity
	v.y = 0.0
	if v.length() > 0.3:
		bot.aim_target = bot.eye_position() + v.normalized() * 10.0


## A random place it can walk to: from the match's shared list of reachable points
## (computed once, skirmish.gd random_nav_point), else checked here (the tops of
## containers are on the navigation mesh too, but nothing leads up there).
func _random_point() -> Vector3:
	if bot.skirmish != null and bot.skirmish.has_method("random_nav_point"):
		var p = bot.skirmish.random_nav_point(bot.rng)
		if p != null:
			return p
	var map: RID = bot.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return bot.global_position  # the map isn't ready in the first frame
	var from: Vector3 = bot.global_position
	for i in 8:
		var p := NavigationServer3D.map_get_random_point(map, 1, false)
		var path := NavigationServer3D.map_get_path(map, from, p, true)
		bot.count_nav_query()
		if path.size() > 1 and path[path.size() - 1].distance_to(p) < 1.0:
			return p
	return from


func _reachable(p: Vector3) -> Vector3:
	var map: RID = bot.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return p
	bot.count_nav_query()
	return NavigationServer3D.map_get_closest_point(map, p)


## Stuck recovery: trying to walk but not moving for the difficulty's "unstick"
## seconds: if it is off the navigation mesh it goes back onto it, else it steps
## aside and, if that fails too, picks another destination. Counted (debug, tests).
func _check_stuck(delta: float) -> void:
	if bot.is_moving_to_target() and bot.horizontal_speed() < 0.3 and not bot.crouching:
		_stuck_time += delta
		var limit := float(bot.skill.get("unstick", 1.5))
		if _stuck_time > limit:
			_stuck_time = 0.0
			stuck_count += 1
			var on_mesh := _reachable(bot.global_position)
			if on_mesh.distance_to(bot.global_position) > 0.6:
				bot.go_to(on_mesh, WALK)  # back onto walkable ground
				last_decision = "unstick: back on the mesh"
			elif state == State.ENGAGE:
				bot.stop_moving()
			elif stuck_count % 2 == 1:
				var side := Vector3(bot.rng.randf_range(-1, 1), 0, bot.rng.randf_range(-1, 1)).normalized()
				bot.go_to(_reachable(bot.global_position + side * 2.5), bot.move_speed)
				last_decision = "unstick: step aside"
			else:
				bot.go_to(_patrol_point(), bot.move_speed)
				last_decision = "unstick: another way"
	else:
		_stuck_time = 0.0


## Domination: closer enemies than this are fought where the bot stands (cover,
## strafing); farther ones are shot at on the way to the zone.
const OBJECTIVE_FIGHT_RANGE := 22.0


## The match has objectives (domination).
func _objective_mode() -> bool:
	return bot.skirmish != null and bot.skirmish.get("dom") != null


## Domination: it has an objective point and isn't there yet (more than 3 m away).
func _objective_needed() -> bool:
	if _objective == null or bot.skirmish == null or not bot.skirmish.has_method("objective_point"):
		return false
	var obj = bot.skirmish.objective_point(bot)
	if obj == null:
		return false
	_objective = obj
	return bot.global_position.distance_to(obj) > 3.0
