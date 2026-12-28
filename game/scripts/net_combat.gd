## Combat in a LAN match, kept the same on every computer. One exists at
## Main/NetCombat in every computer in the match, next to net_match.gd.
##
## Host: the gameplay authority (game_authority.gd) decides every shot, hit, death,
## grenade and score; this tells the clients what it decided:
## - shots with their impacts: unreliable (frequent, only visual; a lost one is just a
##   missing tracer);
## - damage, deaths, kills, scores, grenades and rockets, explosions, pickups, a
##   player's new weapons and the end of the match: reliable and numbered, so a
##   repeated message is never applied twice;
## - the match clock: a short unreliable update every second.
## It also does lag compensation: a client aims at other players as it sees them,
## about 0.1 s in the past, so before the host traces that client's shot it puts the
## other players' hitboxes where they were then (at most MAX_REWIND ago, and never
## later than what the host had sent), and puts them back after.
##
## Client: applies those events to what it shows (its own health and death, other
## players' deaths, the kill feed, scores and timer, grenades and explosions) and
## gives the HUD a match view (net_match_view.gd). It never decides any of it, and
## every message here is host-only (`@rpc("authority")`).
extends Node

const Explosives := preload("res://scripts/explosives.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const NetMatchView := preload("res://scripts/net_match_view.gd")

## The oldest moment a shot may be traced at (seconds).
const MAX_REWIND := 0.25
const HISTORY_SECONDS := 0.6
const CLOCK_INTERVAL := 1.0
## Domination zones' state to clients (unreliable; owner changes also go reliably).
const ZONES_INTERVAL := 0.25
const PICKUP_INTERVAL := 0.25

var main  # main.gd
var net_match  # net_match.gd
var is_host := false
## Host: rewind other players for clients' shots (tests turn it off to measure).
var lag_compensation := true

# --- Host -------------------------------------------------------------------------
var _event_id := 0
var _impacts: Array = []
var _projectile_ids := {}  # node -> id
var _next_projectile := 0
var _history := {}  # soldier -> [[t, position], ...] oldest first
var _rewound: Array = []
var _clock_left := 0.0
var _zones_left := 0.0
var _pickup_left := 0.0
var _pickup_states: Array = []
var _pickup_nodes: Array = []
var skirmish
## The last result sent (tests send it again to check it isn't counted twice).
var _last_result: Array = []
## Host measurements.
var events_sent := 0
var event_bytes := 0
var shot_events_sent := 0
var shot_bytes := 0
var rewinds := 0
var rewind_seconds := 0.0

# --- Client -----------------------------------------------------------------------
var view: NetMatchView
var _last_event := 0
var duplicate_events_ignored := 0
var _visuals := {}  # projectile id -> node
## Client measurements: seconds from a predicted shot to the host's shot event.
var shot_latency: Array = []
var events_received := 0
var projectiles_received := 0
var _started_at := 0.0


func _init() -> void:
	name = "NetCombat"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 20  # after everyone has moved: record positions


func _ready() -> void:
	_started_at = net_match.now()
	if is_host:
		var auth = main.authority
		auth.impact.connect(func(pos: Vector3, normal: Vector3, surface: String) -> void: _impacts.append([pos, normal, surface]))
		auth.shot_fired.connect(_on_shot)
		auth.damage_applied.connect(_on_damage)
		auth.projectile_spawned.connect(_on_projectile)
		auth.exploded.connect(func(pos: Vector3, radius: float, _a: Node) -> void: _send_reliable("_explosion", [pos, radius]))
		auth.trace_rewind = _rewind
		net_match.peer_ready.connect(_on_peer_ready)
		net_match.soldier_removed.connect(func(_id: int) -> void: _send_scores())  # their row goes
		for id in net_match.soldiers:
			var s = net_match.soldiers[id]
			if id != 1:
				s.arsenal.loadout_changed.connect(_on_loadout_changed.bind(id))


## Host: the match rules to report on (before main.gd connects to them, so the result
## goes out before the match is torn down).
func bind_skirmish(sk) -> void:
	skirmish = sk
	sk.kill.connect(_on_kill)
	sk.match_over.connect(_on_over)
	# Phase 13: domination points, zone captures and the countdown's end.
	sk.scores_changed.connect(_send_scores)
	sk.zone_event.connect(func(id: String, kind: String, team: int) -> void:
		_send_numbered("_zone_event", [id, kind, team])
		_send_reliable("_zones", [sk.dom.state() if sk.dom != null else []]))
	sk.match_started.connect(func() -> void: _send_reliable("_countdown", [0.0]))
	# Phase 23: windows, lamps, crates and doors: each change, as it happens.
	if main != null and main.level != null and main.level.get("interactive") != null:
		main.level.interactive.changed.connect(func(id: int, state: int) -> void: _send_reliable("_env", [id, state]))


## Client: the HUD's view of the match.
func make_view(match_settings: Dictionary, match_id := "") -> NetMatchView:
	view = NetMatchView.new()
	view.name = "MatchView"
	view.setup(match_settings, multiplayer.get_unique_id(), match_id)
	add_child(view)
	return view


# --- Host: sending ----------------------------------------------------------------------

func _send_reliable(method: String, args: Array) -> void:
	var size := var_to_bytes(args).size()
	for peer in net_match._ready_peers:
		callv("rpc_id", [peer, method] + args)
		events_sent += 1
		event_bytes += size


func _send_numbered(method: String, args: Array) -> void:
	_event_id += 1
	_send_reliable(method, [_event_id] + args)


func _on_shot(shooter: Node, _origin: Vector3, ends: Array, _hits: Array) -> void:
	var id: int = net_match._id_of(shooter)
	var impacts := _impacts
	_impacts = []
	if id == 0 or net_match._ready_peers.is_empty():
		return
	var points := PackedVector3Array(ends)
	var size := var_to_bytes([id, points, impacts]).size()
	for peer in net_match._ready_peers:
		_shot.rpc_id(peer, id, points, impacts)
		shot_events_sent += 1
		shot_bytes += size


func _on_damage(victim: Node, amount: int, zone: String, from: Vector3, attacker: Node, killed: bool) -> void:
	var vid: int = net_match._id_of(victim)
	if vid == 0:
		return  # not a player (a range target)
	var aid: int = net_match._id_of(attacker) if attacker != null else 0
	_send_numbered("_damage", [vid, aid, amount, int(victim.health), zone, from, killed])


func _on_kill(killer: Node, victim: Node, headshot: bool) -> void:
	var kid: int = net_match._id_of(killer) if killer != null else 0
	_send_numbered("_kill", [kid, net_match._id_of(victim), headshot])
	_send_scores()


func _rows() -> Array:
	var out := []
	for r in skirmish.scoreboard():
		out.append({"id": net_match._id_of(r.soldier), "name": String(r.name), "team": int(r.team), "kills": int(r.kills),
				"deaths": int(r.deaths), "headshots": int(r.headshots), "score": int(r.score), "bot": bool(r.get("bot", false))})
	return out


func _team_scores() -> Dictionary:
	return skirmish.team_scores()


func _send_scores() -> void:
	if skirmish != null:
		_send_reliable("_scores", [_rows(), _team_scores(), skirmish.time_left])


func _on_projectile(kind: String, node: Node, from: Vector3, velocity: Vector3) -> void:
	if node == null:
		return
	_next_projectile += 1
	var pid := _next_projectile
	_projectile_ids[node] = pid
	node.tree_exiting.connect(func() -> void:
		_projectile_ids.erase(node)
		_send_reliable("_projectile_gone", [pid]), CONNECT_ONE_SHOT)
	_send_reliable("_projectile", [pid, kind, from, velocity])


func _on_loadout_changed(id: int) -> void:
	var s = net_match.soldiers.get(id)
	if s != null and is_instance_valid(s) and id in net_match._ready_peers:
		_loadout.rpc_id(id, PackedStringArray(s.arsenal.weapon_ids()))


## The host's final result: the match, the winner, every row, and each human's XP as
## the host computes it (bots have no profile, so no XP). Clients only display it and
## count it once in their own profile.
func _on_over(result: Dictionary) -> void:
	var safe := {"reason": String(result.get("reason", "")), "draw": bool(result.get("draw", false)),
			"winner_team": int(result.get("winner_team", -1)), "winner_name": String(result.get("winner_name", "")),
			"time_left": skirmish.time_left, "match_id": skirmish.match_id, "map": skirmish.map,
			"duration": int(round(skirmish.elapsed)), "team_scores": _team_scores()}
	var rows := _rows()
	for r in rows:
		var s = net_match.soldiers.get(int(r.id))
		if s != null and not r.bot:
			var rep: Dictionary = skirmish.report_for(s)
			r.xp = int(rep.xp)
			# Phase 19: the counts behind the XP, which each computer turns into its own
			# player and weapon XP (the host decides what happened; nobody else counts).
			r.progress = {"assists": int(rep.assists), "objectives": int(rep.objectives), "weapons": rep.weapons,
					"best_streak": int(rep.best_streak), "multi_kills": int(rep.multi_kills)}  # (Phase 21: challenges)
	_last_result = [safe, rows, _team_scores()]
	_send_reliable("_match_over", _last_result)


## A client finished loading: what it missed so far.
func _on_peer_ready(id: int) -> void:
	if skirmish != null:
		_scores.rpc_id(id, _rows(), _team_scores(), skirmish.time_left)
		_countdown.rpc_id(id, skirmish.countdown_left)
		if skirmish.dom != null:
			_zones.rpc_id(id, skirmish.dom.state())
	_pickups.rpc_id(id, _pickup_states)
	if main != null and main.level != null and main.level.get("interactive") != null:
		_env_all.rpc_id(id, main.level.interactive.states())


func _physics_process(delta: float) -> void:
	if not is_host:
		return
	var t: float = net_match.now()
	for s in _history.keys():
		if not is_instance_valid(s):
			_history.erase(s)  # someone who left
	for id in net_match.soldiers:
		var s = net_match.soldiers[id]
		if not is_instance_valid(s):
			continue
		if not _history.has(s):
			_history[s] = []
		var h: Array = _history[s]
		h.append([t, s.global_position])
		while h.size() > 2 and t - float(h[0][0]) > HISTORY_SECONDS:
			h.pop_front()
	_clock_left -= delta
	if _clock_left <= 0.0 and skirmish != null and not skirmish.over:
		_clock_left = CLOCK_INTERVAL
		for peer in net_match._ready_peers:
			_clock.rpc_id(peer, skirmish.time_left)
			if skirmish.countdown_left > 0.0:
				_countdown.rpc_id(peer, skirmish.countdown_left)
	_zones_left -= delta
	if _zones_left <= 0.0 and skirmish != null and skirmish.dom != null and not skirmish.over:
		_zones_left = ZONES_INTERVAL
		var st: Array = skirmish.dom.state()
		for peer in net_match._ready_peers:
			_zones_live.rpc_id(peer, st)
	_pickup_left -= delta
	if _pickup_left <= 0.0:
		_pickup_left = PICKUP_INTERVAL
		if _pickup_nodes.is_empty():
			_pickup_nodes = pickups_in(main.level)
		var states: Array = _pickup_nodes.map(func(n: Node) -> bool: return is_instance_valid(n) and n.available)
		if states != _pickup_states:
			_pickup_states = states
			_send_reliable("_pickups", [states])


# --- Host: lag compensation ---------------------------------------------------------------

## Where `soldier` was at host time `t`, from its recent positions.
func position_at(soldier: Node, t: float):
	var h: Array = _history.get(soldier, [])
	if h.is_empty():
		return null
	if t <= float(h[0][0]):
		return h[0][1]
	for i in range(h.size() - 1, -1, -1):
		if float(h[i][0]) <= t:
			if i == h.size() - 1:
				return h[i][1]
			var a: Array = h[i]
			var b: Array = h[i + 1]
			var k := (t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
			return (a[1] as Vector3).lerp(b[1], k)
	return h[-1][1]


## The time a client's shot is traced at: what it says it saw, but no older than
## MAX_REWIND and no newer than the newest snapshot the host sent it.
func shot_time(shooter: Node) -> float:
	var id: int = net_match._id_of(shooter)
	var t: float = net_match.now()
	if id <= 1 or not net_match._remote.has(id):
		return t  # the host's own player sees everyone as they are
	var seen := float(net_match._remote[id].view_t)
	if seen <= 0.0:
		return t
	return clampf(seen, t - MAX_REWIND, minf(t, net_match.last_snapshot_t))


func _rewind(shooter: Node, on: bool) -> void:
	if not on:
		for area in _rewound:
			if is_instance_valid(area):
				PhysicsServer3D.area_set_transform(area.get_rid(), area.global_transform)
		_rewound.clear()
		return
	if not lag_compensation:
		return
	var now: float = net_match.now()
	var t := shot_time(shooter)
	if now - t < 0.005:
		return
	rewinds += 1
	rewind_seconds += now - t
	for id in net_match.soldiers:
		var s = net_match.soldiers[id]
		if s == shooter or not is_instance_valid(s) or not s.alive:
			continue
		var past = position_at(s, t)
		if past == null:
			continue
		var offset: Vector3 = (past as Vector3) - s.global_position
		if offset.length() < 0.01:
			continue
		for area in s.hitbox_areas():
			PhysicsServer3D.area_set_transform(area.get_rid(), area.global_transform.translated(offset))
			_rewound.append(area)


# --- Client: receiving -----------------------------------------------------------------------

func _fresh(event_id) -> bool:
	events_received += 1
	if int(event_id) <= _last_event:
		duplicate_events_ignored += 1
		return false
	_last_event = int(event_id)
	return true


func _node_of(id: int) -> Node:
	if id == 0:
		return null
	if id == multiplayer.get_unique_id():
		return main.player
	return net_match.puppets.get(id)


@rpc("authority", "reliable")
func _damage(event_id, victim_id, attacker_id, amount, health, zone, from, killed) -> void:
	if is_host or not _fresh(event_id):
		return
	var me := multiplayer.get_unique_id()
	var victim := _node_of(int(victim_id))
	var attacker := _node_of(int(attacker_id))
	if victim == null:
		return
	victim.set_meta("last_hit_zone", String(zone))  # (display only: the kill feed)
	if int(victim_id) == me:
		main.player.net_set_health(int(health), int(amount), from as Vector3 if from is Vector3 else Vector3.ZERO, attacker)
		if killed:
			main.player.net_die(attacker, String(zone) == "head")
	else:
		victim.health = int(health)
		victim.body.hit_react()
		if killed:
			victim.die()
	if int(attacker_id) == me and int(victim_id) != me:
		main.player.weapon.hit.emit({"target": victim, "zone": String(zone), "damage": int(amount), "killed": bool(killed),
				"distance": main.player.global_position.distance_to(victim.global_position)})


@rpc("authority", "reliable")
func _kill(event_id, killer_id, victim_id, headshot) -> void:
	if is_host or not _fresh(event_id) or view == null:
		return
	view.on_kill(_node_of(int(killer_id)), _node_of(int(victim_id)), bool(headshot), int(victim_id) == multiplayer.get_unique_id())


@rpc("authority", "reliable")
func _scores(rows, team_scores, time_left) -> void:
	if is_host or view == null or not (rows is Array and team_scores is Dictionary):
		return
	view.apply_scores(rows, team_scores, float(time_left))


@rpc("authority", "unreliable_ordered", "call_remote", 3)
func _clock(time_left) -> void:
	if not is_host and view != null and not view.over:
		view.time_left = float(time_left)


## Phase 13: the countdown before the match (seconds left; 0: the match is on). The
## client holds fire meanwhile, as the host does.
@rpc("authority", "reliable")
func _countdown(seconds) -> void:
	if is_host or view == null or not (seconds is float or seconds is int):
		return
	view.set_countdown(float(seconds))
	main.authority.combat_enabled = float(seconds) <= 0.0


## Domination zones: [[owner, value, contested], ...] (reliable on a change of owner).
@rpc("authority", "reliable")
func _zones(state) -> void:
	if not is_host and view != null and state is Array:
		view.apply_zones(state)


## The same, several times a second, for the capture progress (unreliable).
@rpc("authority", "unreliable_ordered", "call_remote", 3)
func _zones_live(state) -> void:
	if not is_host and view != null and state is Array:
		view.apply_zones(state)


@rpc("authority", "reliable")
func _zone_event(event_id, id, kind, team) -> void:
	if is_host or not _fresh(event_id) or view == null:
		return
	if id is String and kind is String and (team is int or team is float):
		view.zone_event.emit(String(id), String(kind), int(team))


@rpc("authority", "unreliable_ordered", "call_remote", 3)
func _shot(shooter_id, ends, impacts) -> void:
	if is_host or not (ends is PackedVector3Array and impacts is Array):
		return
	for imp in impacts:
		if imp is Array and imp.size() == 3:
			main.presenter.show_impact(imp[0], imp[1], String(imp[2]))
	if int(shooter_id) == multiplayer.get_unique_id():
		# Measured on single shots only: one predicted shot waiting, one confirmed.
		var now: float = net_match.now()
		var waiting: Array = net_match._shot_times.filter(func(x: float) -> bool: return now - x < 1.0)
		if waiting.size() == 1:
			shot_latency.append(now - float(waiting[0]))
			if shot_latency.size() > 200:
				shot_latency.pop_front()
		net_match._shot_times.clear()
		return
	var puppet = net_match.puppets.get(int(shooter_id))
	if puppet != null and is_instance_valid(puppet) and puppet.alive:
		puppet.present_shot(Array(ends))


@rpc("authority", "reliable")
func _projectile(pid, kind, from, velocity) -> void:
	if is_host or not (from is Vector3 and velocity is Vector3):
		return
	var node: Node
	if String(kind) == "rocket":
		node = Explosives.fire_rocket(main.level, from, (velocity as Vector3).normalized(), null,
				WeaponData.WEAPONS.launcher, [main.player.get_rid()])
	else:
		node = Explosives.throw_grenade(main.level, from, velocity, null, WeaponData.GRENADE)
	node.visual_only = true  # shows the flight; the host's explosion arrives as an event
	_visuals[int(pid)] = node
	projectiles_received += 1


@rpc("authority", "reliable")
func _projectile_gone(pid) -> void:
	if is_host:
		return
	var node = _visuals.get(int(pid))
	_visuals.erase(int(pid))
	if node != null and is_instance_valid(node):
		node.queue_free()


@rpc("authority", "reliable")
func _explosion(pos, radius) -> void:
	if not is_host and pos is Vector3:
		main.presenter.show_explosion(pos, float(radius))


@rpc("authority", "reliable")
func _loadout(ids) -> void:
	if is_host or not ids is PackedStringArray:
		return
	var a = main.player.arsenal
	for id in ids:
		if WeaponData.WEAPONS.has(id) and a.slot_index(id) < 0:
			a.give(id)
	for i in range(a.slots.size() - 1, -1, -1):
		if not String(a.slots[i].id) in ids:
			a.drop(i)


@rpc("authority", "reliable")
func _pickups(states) -> void:
	if is_host or not states is Array:
		return
	if _pickup_nodes.is_empty():
		_pickup_nodes = pickups_in(main.level)
	var nodes := _pickup_nodes
	for i in mini(nodes.size(), states.size()):
		nodes[i].net_set_available(bool(states[i]))


## Phase 23: one interactive object's state (interactive.gd), and all of them (a late
## joiner). Only ids and states (bytes) travel; each computer built the same objects.
@rpc("authority", "reliable")
func _env(id, state) -> void:
	if is_host or not (id is int and state is int) or main == null or main.level == null or main.level.get("interactive") == null:
		return
	main.level.interactive.apply_state(int(id), clampi(int(state), 0, 1))


@rpc("authority", "reliable")
func _env_all(states) -> void:
	if is_host or not states is PackedByteArray or main == null or main.level == null or main.level.get("interactive") == null:
		return
	main.level.interactive.apply_all(states)


@rpc("authority", "reliable")
func _match_over(result, rows, team_scores) -> void:
	if is_host or view == null or not (result is Dictionary and rows is Array and team_scores is Dictionary):
		return
	view.apply_scores(rows, team_scores, float(result.get("time_left", 0.0)))
	var mine := {}
	for r in rows:
		if int(r.id) == multiplayer.get_unique_id():
			mine = r
	result.player_won = not result.get("draw", false) and int(result.get("winner_team", -1)) == int(mine.get("team", -99))
	view.finish(result)


## The weapon pickups in a level, in the same order on every computer.
static func pickups_in(level: Node) -> Array:
	return level.find_children("*", "Area3D", true, false).filter(func(n: Node) -> bool: return n.has_method("net_set_available"))


## Measurements for the logs and tests.
func stats() -> Dictionary:
	var seconds := maxf(net_match.now() - _started_at, 0.001)
	if is_host:
		return {"events_per_second": events_sent / seconds, "event_bytes_per_second": event_bytes / seconds,
				"shot_events_per_second": shot_events_sent / seconds, "shot_bytes_per_second": shot_bytes / seconds,
				"rewinds": rewinds, "average_rewind": rewind_seconds / maxf(rewinds, 1)}
	var sorted := shot_latency.duplicate()
	sorted.sort()
	var median: float = sorted[sorted.size() / 2] if not sorted.is_empty() else 0.0
	return {"events_received": events_received, "duplicate_events_ignored": duplicate_events_ignored,
			"shot_latency": median, "shot_latency_samples": shot_latency.size()}
