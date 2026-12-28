## A LAN match in progress: player characters kept in step between computers.
## One of these exists on every computer in the match, at Main/NetMatch.
##
## Host (the authority):
## - Spawns one soldier (player.gd) for every player in the match, identified by
##   the peer id the connection itself reported, never by anything in a message.
##   Its own player is the normal local one; the others are `net_driven`.
## - Receives each client's movement commands, checks them (sender, size, numbers,
##   ranges, order, rate) and steps that client's soldier once per command with the
##   same movement code the client runs. A client never sends a position.
## - Sends snapshots of every soldier SNAPSHOT_RATE times a second (unreliable,
##   ordered; the newest replaces the rest), and spawns, moves (respawns) and
##   removes players with reliable messages.
## Client:
## - Moves its own player at once from its own input (prediction) and sends the
##   numbered commands to the host, each packet repeating the last few in case one
##   is lost. When a snapshot shows where the host put it after command N, it compares
##   with where it had predicted; if they differ it takes the host's state, replays
##   the commands after N, and lets the view glide over the difference.
## - Shows everyone else as net_puppet.gd, interpolated between snapshots.
## Combat (Phase 5): the trigger is part of each command, so the host's own copy of the
## player's weapon fires, with the host's spread, fire rate and ammunition, from where
## the host has the player. Clients predict only how their own shot looks and feels.
## Hits, damage, deaths, grenades and scores come back as events (net_combat.gd).
## Bots (Phase 6): the host runs them (bot.gd and its brain, unchanged) and they join
## `soldiers` under negative ids (-1, -2...), which can never be a peer's (peers are
## positive). Snapshots, spawns and combat events treat them like players; clients
## show them as puppets and never run their AI.
extends Node

const PlayerScript := preload("res://scripts/player.gd")
const NetPuppet := preload("res://scripts/net_puppet.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

## Host: a client finished loading the match and has been sent everyone.
signal peer_ready(id: int)
## Host: a player left and their soldier was removed.
signal soldier_removed(id: int)

const DEFAULT_SNAPSHOT_RATE := 20.0
## One command: [sequence, move x, move y, flags, yaw, pitch, weapon slot, reloads asked,
## grenades thrown, view time (the host time of what the player saw)].
const CMD_SIZE := 10
## Each packet repeats this many of the latest commands, so a lost packet costs nothing.
const CMD_REDUNDANCY := 3
const FLAG_JUMP := 1
const FLAG_SPRINT := 2
const FLAG_CROUCH := 4
const FLAG_AIM := 8
const FLAG_FIRE := 16
## Host limits per client.
const MAX_QUEUE := 10
const MAX_STEPS_PER_TICK := 2
const COMMANDS_PER_SECOND := 75.0
const COMMAND_BURST := 20.0
const MAX_SEQ_JUMP := 600
## A client that sends nothing for this many ticks has its soldier stand still (gravity still applies).
const STARVE_TICKS := 6
## Snapshot of one soldier: position, velocity, yaw, pitch, crouch, flags, weapon,
## reload and switch time left, current slot, rounds in the magazine, spare rounds,
## grenades, health, and where the gun points relative to the body (bots aim one way
## while running another).
const ENTRY_SIZE := 19
const SNAP_ON_FLOOR := 1
const SNAP_SPRINTING := 2
const SNAP_AIMING := 4
const SNAP_ALIVE := 8
## Prediction: differences smaller than this (metres) are left alone; larger than
## SNAP_DISTANCE are a jump, not a glide.
const RECONCILE_EPS := 0.05
const SNAP_DISTANCE := 3.0
const HISTORY := 180

var main  # main.gd
var network  # network_manager.gd
var is_host := false
var snapshot_rate := DEFAULT_SNAPSHOT_RATE

# --- Host -------------------------------------------------------------------------
## peer id -> soldier (the host's own player is id 1); bots under negative ids.
var soldiers := {}
var _next_bot_id := -1
var _remote := {}  # peer id -> {queue, last_queued, last_seq, starved, tokens, reloads, last}
var _ready_peers := {}
## Loading the match: a client that hasn't loaded it this long after it started is
## removed by the host (its soldier would otherwise stand frozen in the match), and a
## client the host never answers gives up a few seconds later. Tests shorten it.
static var load_timeout := 30.0
## Tests: a client that takes this long to load (seconds).
static var test_ready_delay := 0.0
var load_dropped := 0
var _load_checked := false
var _gave_up := false
var _snapshot_left := 0.0
## Host time of the newest snapshot sent: no client can have seen later than this.
var last_snapshot_t := 0.0
## Host measurements.
var snapshots_sent := 0
var snapshot_bytes := 0
var commands_received := 0
var commands_rejected := 0
var commands_dropped := 0
var spawns_sent := 0

# --- Client -----------------------------------------------------------------------
## peer id -> net_puppet.gd (everyone but this computer's player).
var puppets := {}
var my_id := 0
var spawned := false
var _seq := 0
var _pending: Array = []  # commands sent but not yet confirmed: {seq, cmd}
var _history := {}  # seq -> predicted movement state after that command
## Interpolation clock: host time at which other players are shown. It runs with
## real time, a little faster or slower (at most 10%) to stay INTERP_DELAY behind the
## newest snapshot, and only jumps after a long stall.
var _newest_t := -1.0
var _render_t := -1.0
var _desired_slot := -1
var _desired_at := 0.0
var _reloads := 0
var _grenades := 0
## When this client last fired or threw (predicted): the host's ammunition count is
## trusted again once its confirmation has had time to arrive.
var _predicted_at := -10.0
## Combat measurements (client): time from a predicted shot to the host's events.
var shots_predicted := 0
var _shot_times: Array = []
## Client measurements.
var commands_sent := 0
var command_bytes := 0
var snapshots_received := 0
var snapshot_bytes_received := 0
var reconcile_checks := 0
var corrections := 0
var max_error := 0.0
var duplicate_spawns_ignored := 0
var _started_at := 0.0

var _after_step: Node


static func now() -> float:
	return Time.get_ticks_usec() / 1000000.0


func _init() -> void:
	name = "NetMatch"
	process_mode = Node.PROCESS_MODE_ALWAYS
	# After the authority's timers and the local input, before the players move.
	process_physics_priority = -4


func _ready() -> void:
	snapshot_rate = float(network.snapshot_rate) if network != null and "snapshot_rate" in network else DEFAULT_SNAPSHOT_RATE
	_started_at = now()
	_after_step = AfterStep.new()
	_after_step.net_match = self
	add_child(_after_step)
	if is_host:
		network.peer_left.connect(remove_peer)
		main.authority.soldier_respawned.connect(_on_respawned)
	else:
		my_id = multiplayer.get_unique_id()
		main.authority.request_sink = _on_request
		_desired_slot = main.player.arsenal.current
		if test_ready_delay > 0.0:
			await get_tree().create_timer(test_ready_delay).timeout
			if not is_inside_tree() or multiplayer.multiplayer_peer == null:
				return
		_client_ready.rpc_id(1)


func _exit_tree() -> void:
	if not is_host and main != null and main.authority != null and is_instance_valid(main.authority):
		main.authority.request_sink = Callable()


# --- Host: spawning -------------------------------------------------------------------

## Creates a soldier for every other player in the match configuration (before the
## match starts) and returns them, for the match rules (skirmish.gd).
func host_spawn_remotes(config: Dictionary, level: Node) -> Array:
	var out := []
	soldiers[1] = main.player
	for p in config.get("players", []):
		var id := int(p.id)
		if id == 1 or soldiers.has(id):
			continue  # never twice
		if id not in Array(multiplayer.get_peers()):
			continue  # left before the match started
		var s := PlayerScript.new()
		s.name = "Player_%d" % id
		s.local = false
		s.net_driven = true
		s.scripted = true
		s.player_name = String(p.name)
		s.team = int(p.team)
		s.loadout = WeaponData.loadout(String(p.get("primary", "rifle")), String(p.get("sidearm", "pistol")))
		s.attachments.load_configs(p.get("attachments", {}))  # (cleaned again: Phase 16)
		s.position = level.spawn_point
		level.add_child(s)
		s.weapon.scripted = true
		soldiers[id] = s
		_remote[id] = {"queue": [], "last_queued": 0, "last_seq": 0, "starved": 0, "tokens": COMMAND_BURST,
				"reloads": 0, "grenades": 0, "trigger": false, "pressed": false, "view_t": -1.0,
				"last": PackedFloat32Array()}
		out.append(s)
	return out


## Gives each of the match's bots a match-scoped id (-1, -2...), once. Host only.
func host_register_bots(bots: Array) -> void:
	for b in bots:
		if _id_of(b) != 0:
			continue  # never twice
		soldiers[_next_bot_id] = b
		_next_bot_id -= 1


static func is_bot(soldier) -> bool:
	return soldier != null and "brain" in soldier


func _id_of(soldier: Node) -> int:
	for id in soldiers:
		if soldiers[id] == soldier:
			return id
	return 0


func _spawn_entry(id: int) -> Dictionary:
	var s = soldiers[id]
	var bot := is_bot(s)
	var player_name: String = s.bot_name if bot else (s.player_name if id != 1 else String(network.lobby.lobby.get("host_name", "Host")))
	return {"id": id, "name": player_name, "team": int(s.team), "xform": s.global_transform,
			"weapon_id": s.arsenal.weapon_id(), "bot": bot, "alive": bool(s.alive),
			"attachments": s.attachments.for_weapons(s.arsenal.weapon_ids())}


## A player left: their soldier goes, everywhere.
func remove_peer(id: int) -> void:
	_ready_peers.erase(id)
	_remote.erase(id)
	if not soldiers.has(id) or id == 1:
		return
	var s = soldiers[id]
	soldiers.erase(id)
	if main.skirmish != null:
		main.skirmish.remove_soldier(s)
	if is_instance_valid(s):
		s.queue_free()
	for peer in _ready_peers:
		_despawn.rpc_id(peer, id)
	soldier_removed.emit(id)


func _on_respawned(soldier: Node) -> void:
	var id := _id_of(soldier)
	if id == 0:
		return
	for peer in _ready_peers:
		_respawn.rpc_id(peer, id, soldier.global_transform)


@rpc("any_peer", "reliable")
func _client_ready() -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if not soldiers.has(id):
		return  # not a player in this match
	_ready_peers[id] = true
	var entries := []
	for sid in soldiers:
		entries.append(_spawn_entry(sid))
	_spawn_all.rpc_id(id, entries)
	spawns_sent += 1
	peer_ready.emit(id)


# --- Host: commands ---------------------------------------------------------------

@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func _cmds(packed) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()  # who sent it: the only identity trusted
	if not _remote.has(id):
		commands_rejected += 1
		return
	if not packed is PackedFloat32Array or packed.size() == 0 or packed.size() % CMD_SIZE != 0 \
			or packed.size() > CMD_SIZE * CMD_REDUNDANCY:
		commands_rejected += 1
		return
	var r: Dictionary = _remote[id]
	for i in range(0, packed.size(), CMD_SIZE):
		var c: PackedFloat32Array = packed.slice(i, i + CMD_SIZE)
		if not valid_command(c):
			commands_rejected += 1
			continue
		var seq := int(c[0])
		if seq <= int(r.last_queued):
			continue  # a repeat (redundancy) or old
		if seq > int(r.last_queued) + MAX_SEQ_JUMP:
			commands_rejected += 1
			continue
		if float(r.tokens) < 1.0 or r.queue.size() >= MAX_QUEUE:
			commands_dropped += 1  # faster than a game runs
			r.last_queued = seq
			continue
		r.tokens = float(r.tokens) - 1.0
		r.queue.append(c)
		r.last_queued = seq
		commands_received += 1


## True if `c` is a well-formed command: finite numbers, whole numbers where needed,
## everything in range.
static func valid_command(c: PackedFloat32Array) -> bool:
	if c.size() != CMD_SIZE:
		return false
	for v in c:
		if is_nan(v) or is_inf(v):
			return false
	for k in [0, 3, 6, 7, 8]:
		if c[k] != floorf(c[k]):
			return false
	if c[0] < 1.0 or c[3] < 0.0 or c[3] > 31.0 or c[6] < 0.0 or c[6] > 15.0 or c[7] < 0.0 or c[8] < 0.0 or c[9] < 0.0:
		return false
	if absf(c[1]) > 1.5 or absf(c[2]) > 1.5 or absf(c[4]) > 10.0 or absf(c[5]) > 3.0:
		return false
	return true


func _host_tick(delta: float) -> void:
	for id in _remote:
		var s = soldiers.get(id)
		if s == null or not is_instance_valid(s):
			continue
		var r: Dictionary = _remote[id]
		r.tokens = minf(float(r.tokens) + COMMANDS_PER_SECOND * delta, COMMAND_BURST)
		var steps := 0
		while steps < MAX_STEPS_PER_TICK and not r.queue.is_empty():
			var c: PackedFloat32Array = r.queue.pop_front()
			_apply_command(s, r, c)
			s.step_movement(delta, false)
			r.last_seq = int(c[0])
			steps += 1
		if steps > 0:
			r.starved = 0
		else:
			r.starved = int(r.starved) + 1
			if int(r.starved) > STARVE_TICKS:
				s.move_input = Vector2.ZERO
				s.jump_pressed = false
				r.trigger = false
				s.step_movement(delta, false)
		# The weapon (weapon.gd, run by the host) fires from this: a press seen in any
		# command this tick counts, so a quick tap is never lost.
		s.weapon.trigger_held = s.alive and (bool(r.pressed) or bool(r.trigger))
		r.pressed = false
	_snapshot_left -= delta
	if _snapshot_left <= 0.0 and network.is_online():
		_snapshot_left += 1.0 / maxf(snapshot_rate, 1.0)
		_send_snapshots()


## Puts a validated command into the soldier's controls. Movement is clamped to the
## normal range; weapon changes and reloads go through the gameplay authority.
func _apply_command(s: Node, r: Dictionary, c: PackedFloat32Array) -> void:
	var move := Vector2(c[1], c[2]).limit_length(1.0)
	var flags := int(c[3])
	if not s.alive:
		move = Vector2.ZERO
		flags = 0
	s.move_input = move
	r.trigger = flags & FLAG_FIRE != 0
	if r.trigger:
		r.pressed = true
	r.view_t = c[9]
	s.jump_pressed = flags & FLAG_JUMP != 0
	s.sprint_held = flags & FLAG_SPRINT != 0
	s.crouch_held = flags & FLAG_CROUCH != 0
	s.weapon.aim_held = flags & FLAG_AIM != 0
	s.rotation.y = wrapf(c[4], -PI, PI)
	s.head.rotation.x = clampf(c[5], -PlayerScript.MAX_PITCH, PlayerScript.MAX_PITCH)
	var slot := int(c[6])
	if slot != s.arsenal.current and slot < s.arsenal.slots.size():
		main.authority.request_switch(s, slot)
	var reloads := int(c[7])
	if reloads > int(r.reloads):
		r.reloads = reloads
		main.authority.request_reload(s)
	var grenades := int(c[8])
	if grenades > int(r.grenades):
		# One throw per new count, aimed by the host from where it has the player.
		r.grenades = grenades
		if s.alive:
			s.weapon.throw_grenade()
	r.last = c


func _send_snapshots() -> void:
	if _ready_peers.is_empty():
		return
	var ids := PackedInt32Array()
	var seqs := PackedInt32Array()
	var data := PackedFloat32Array()
	for id in soldiers:
		var s = soldiers[id]
		if not is_instance_valid(s):
			continue
		ids.append(id)
		seqs.append(int(_remote[id].last_seq) if _remote.has(id) else 0)
		var a = s.arsenal
		var bot := is_bot(s)
		var aiming: bool = s.brain.is_fighting() if bot else s.weapon.aim_held
		var sprinting: bool = false if bot else s.sprinting
		var pitch: float = s.aim_pitch if bot else s.head.rotation.x
		var aim_rel: float = wrapf(s.aim_yaw - s.rotation.y, -PI, PI) if bot else 0.0
		var flags := (SNAP_ON_FLOOR if s.is_on_floor() else 0) | (SNAP_SPRINTING if sprinting else 0) \
				| (SNAP_AIMING if aiming else 0) | (SNAP_ALIVE if s.alive else 0)
		var p: Vector3 = s.global_position
		var v: Vector3 = s.velocity
		data.append_array([p.x, p.y, p.z, v.x, v.y, v.z, s.rotation.y, pitch, s.crouch_amount(),
				flags, WeaponData.WEAPONS.keys().find(a.weapon_id()), a.reload_left, a.switch_left, a.current,
				a.mag(), a.reserve(), a.grenades, s.health, aim_rel])
	var t := now()
	last_snapshot_t = t
	var size := var_to_bytes([t, ids, seqs, data]).size()
	for peer in _ready_peers:
		_snap.rpc_id(peer, t, ids, seqs, data)
		snapshots_sent += 1
		snapshot_bytes += size


# --- Client: sending commands ------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_check_loading()
	if is_host:
		_host_tick(delta)
	else:
		_client_tick()


func _check_loading() -> void:
	if is_host:
		if _load_checked or now() - _started_at < load_timeout:
			return
		_load_checked = true
		for id in soldiers.keys():
			if id > 1 and not _ready_peers.has(id):
				load_dropped += 1
				network.lobby.kick(id, "Your game took too long to load the match (over %d seconds), so the host removed you from it. Join the lobby again." % int(load_timeout))
				remove_peer(id)
	elif not spawned and not _gave_up and now() - _started_at > load_timeout + 5.0:
		_gave_up = true
		network.leave("Couldn't load the match: the host didn't answer. Check the connection and join again.")


func _client_tick() -> void:
	var p = main.player
	if not spawned or p == null or not is_instance_valid(p):
		return
	if main.lan_view != null and main.lan_view.over:
		return  # the match is over: nothing more to send
	_seq += 1
	var flags := (FLAG_JUMP if p.jump_pressed else 0) | (FLAG_SPRINT if p.sprint_held else 0) \
			| (FLAG_CROUCH if p.crouch_held else 0) | (FLAG_AIM if p.weapon.aim_held else 0) \
			| (FLAG_FIRE if p.weapon.trigger_held and p.alive else 0)
	var c := PackedFloat32Array([_seq, p.move_input.x, p.move_input.y, flags, p.rotation.y, p.head.rotation.x,
			_desired_slot if _desired_slot >= 0 else p.arsenal.current, _reloads, _grenades, maxf(_render_t, 0.0)])
	_pending.append({"seq": _seq, "cmd": c})
	while _pending.size() > HISTORY:
		_pending.pop_front()
	var packed := PackedFloat32Array()
	for e in _pending.slice(maxi(_pending.size() - CMD_REDUNDANCY, 0)):
		packed.append_array(e.cmd)
	send_commands(packed)


## Sends a packet of commands to the host (tests use it to send bad ones too).
func send_commands(packed: PackedFloat32Array) -> void:
	_cmds.rpc_id(1, packed)
	commands_sent += 1
	command_bytes += var_to_bytes(packed).size()


## After the player has moved this tick: remember where the prediction put it.
func _after_physics(delta: float) -> void:
	if is_host or not spawned or not is_inside_tree():
		return
	var p = main.player
	if p == null or not is_instance_valid(p) or not p.is_inside_tree():
		return
	_history[_seq] = p.movement_state()
	if _history.size() > HISTORY:
		_history.erase(_history.keys().min())
	p.arsenal.tick(delta)  # weapon timers for the view; the host's snapshots correct them


## The local weapon asked the authority for something it can't do here: pass it on.
## Firing and throwing are predicted for the look and feel only; the trigger and the
## grenade count travel in the commands, and the host decides what really happens.
func _on_request(kind: String, _soldier: Node, value):
	var p = main.player
	var a = p.arsenal
	match kind:
		"fire":
			var why: String = a.fire_blocker() if p.alive and spawned else "dead"
			if why == "" and not main.authority.combat_enabled:
				why = "combat off"  # the countdown (Phase 13): the host holds fire too
			if why != "":
				return {"ok": false, "reason": why, "hits": [], "best": {}}
			a.consume_shot()
			_predicted_at = now()
			shots_predicted += 1
			_shot_times.append(now())
			if _shot_times.size() > 64:
				_shot_times.pop_front()
			return {"ok": true, "reason": "predicted", "hits": [], "best": {}}
		"grenade":
			if not p.alive or a.grenades <= 0 or a.throw_cooldown > 0.0 or not main.authority.combat_enabled:
				return false
			_grenades += 1
			a.grenades -= 1
			a.throw_cooldown = 0.9
			_predicted_at = now()
			return true
		"switch":
			var i := int(value)
			if i >= 0 and i < a.slots.size() and i != a.current:
				_desired_slot = i
				_desired_at = now()
				a.equip(i)  # predicted; the host confirms
		"reload":
			_reloads += 1
			a.start_reload()  # predicted


# --- Client: receiving ------------------------------------------------------------------

@rpc("authority", "reliable")
func _spawn_all(entries) -> void:
	if is_host or not entries is Array:
		return
	for e in entries:
		if e is Dictionary:
			_spawn_one(e)


func _spawn_one(e: Dictionary) -> void:
	var id := int(e.get("id", 0))
	var xform: Transform3D = e.get("xform", Transform3D.IDENTITY) if e.get("xform") is Transform3D else Transform3D.IDENTITY
	if id == my_id:
		var p = main.player
		p.team = int(e.get("team", 0))
		# Phase 19: wear what the host accepted (it checked the attachments against this
		# player's stated progression), so every screen shows the same.
		if e.get("attachments") is Dictionary:
			p.attachments.load_configs(e.attachments)
		_place_local(xform)
		spawned = true
		return
	if id == 0 or puppets.has(id):
		duplicate_spawns_ignored += 1
		return
	var puppet := NetPuppet.new()
	puppet.setup(id, String(e.get("name", "?")), int(e.get("team", 0)), xform, String(e.get("weapon_id", "rifle")),
			e.get("attachments", {}))
	puppet.is_bot = bool(e.get("bot", false)) and id < 0
	main.level.add_child(puppet)
	puppets[id] = puppet
	if not bool(e.get("alive", true)):
		puppet.die()


func _place_local(xform: Transform3D) -> void:
	var p = main.player
	p.global_transform = Transform3D(Basis.from_euler(Vector3(0, xform.basis.get_euler().y, 0)), xform.origin)
	p.velocity = Vector3.ZERO
	_pending.clear()
	_history.clear()


## The host (re)spawned a player: full health, its loadout, at `xform`.
@rpc("authority", "reliable")
func _respawn(id, xform) -> void:
	if is_host or not xform is Transform3D:
		return
	if int(id) == my_id:
		main.player.net_respawn(xform)
		_place_local(xform)
	elif puppets.has(int(id)):
		puppets[int(id)].teleport(xform)
		puppets[int(id)].revive()


@rpc("authority", "reliable")
func _despawn(id) -> void:
	if is_host:
		return
	var puppet = puppets.get(int(id))
	puppets.erase(int(id))
	if puppet != null and is_instance_valid(puppet):
		puppet.queue_free()


@rpc("authority", "unreliable_ordered", "call_remote", 2)
func _snap(t, ids, seqs, data) -> void:
	if is_host or not (t is float and ids is PackedInt32Array and seqs is PackedInt32Array and data is PackedFloat32Array):
		return
	if ids.size() != seqs.size() or data.size() != ids.size() * ENTRY_SIZE:
		return
	snapshots_received += 1
	snapshot_bytes_received += var_to_bytes([t, ids, seqs, data]).size()
	_newest_t = maxf(_newest_t, t)
	for i in ids.size():
		var st := decode(data, i)
		st.t = t
		var id: int = ids[i]
		if id == my_id:
			_reconcile(seqs[i], st)
		elif puppets.has(id):
			puppets[id].push(st)


static func decode(data: PackedFloat32Array, i: int) -> Dictionary:
	var o := i * ENTRY_SIZE
	var flags := int(data[o + 9])
	var w := int(data[o + 10])
	var keys: Array = WeaponData.WEAPONS.keys()
	return {"pos": Vector3(data[o], data[o + 1], data[o + 2]), "vel": Vector3(data[o + 3], data[o + 4], data[o + 5]),
			"yaw": data[o + 6], "pitch": data[o + 7], "crouch": data[o + 8],
			"on_floor": flags & SNAP_ON_FLOOR != 0, "sprinting": flags & SNAP_SPRINTING != 0,
			"aiming": flags & SNAP_AIMING != 0, "alive": flags & SNAP_ALIVE != 0,
			"weapon_id": keys[w] if w >= 0 and w < keys.size() else "rifle",
			"reload_left": data[o + 11], "reloading": data[o + 11] > 0.0,
			"switch_left": data[o + 12], "switching": data[o + 12] > 0.0, "slot": int(data[o + 13]),
			"mag": int(data[o + 14]), "reserve": int(data[o + 15]), "grenades": int(data[o + 16]),
			"health": int(data[o + 17]), "aim_yaw": data[o + 18]}


## Compares the host's state after command `ack` with what was predicted then; if
## they differ, takes the host's state and replays the commands since.
func _reconcile(ack: int, st: Dictionary) -> void:
	var p = main.player
	_mirror_weapon(p, st)
	if ack <= 0 or not _history.has(ack):
		return
	var predicted: Dictionary = _history[ack]
	var err: Vector3 = (st.pos as Vector3) - (predicted.pos as Vector3)
	reconcile_checks += 1
	max_error = maxf(max_error, err.length())
	while not _pending.is_empty() and int(_pending[0].seq) <= ack:
		_pending.pop_front()
	for s in _history.keys():
		if int(s) < ack:
			_history.erase(s)
	if err.length() < RECONCILE_EPS:
		return
	corrections += 1
	var before: Vector3 = p.global_position
	var keep := {"move": p.move_input, "jump": p.jump_pressed, "crouch": p.crouch_held, "sprint": p.sprint_held,
			"yaw": p.rotation.y, "pitch": p.head.rotation.x}
	p.set_movement_state({"pos": st.pos, "vel": st.vel, "crouch": st.crouch})
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for e in _pending:
		var c: PackedFloat32Array = e.cmd
		p.move_input = Vector2(c[1], c[2])
		p.jump_pressed = int(c[3]) & FLAG_JUMP != 0
		p.sprint_held = int(c[3]) & FLAG_SPRINT != 0
		p.crouch_held = int(c[3]) & FLAG_CROUCH != 0
		p.rotation.y = c[4]
		p.step_movement(dt, false)
		_history[int(e.seq)] = p.movement_state()
	p.move_input = keep.move
	p.jump_pressed = keep.jump
	p.crouch_held = keep.crouch
	p.sprint_held = keep.sprint
	p.rotation.y = keep.yaw
	p.head.rotation.x = keep.pitch
	var offset: Vector3 = before - p.global_position
	if offset.length() < SNAP_DISTANCE:
		p.add_view_correction(offset)


## The weapon as the host has it: slot, reload and switch timers.
func _mirror_weapon(p: Node, st: Dictionary) -> void:
	var a = p.arsenal
	var slot := int(st.slot)
	if slot >= 0 and slot < a.slots.size():
		if slot == _desired_slot or now() - _desired_at > 0.5:
			_desired_slot = slot
			if a.current != slot:
				a.equip(slot)
			a.switch_left = float(st.switch_left)
	if float(st.reload_left) > 0.0 and not a.is_reloading():
		a.reload_total = maxf(float(st.reload_left), 0.1)
	a.reload_left = float(st.reload_left)
	# Ammunition and grenades are the host's; a just-predicted shot or throw keeps the
	# local count until the host has seen it.
	if now() - _predicted_at > 0.3 and slot == a.current:
		a.slots[a.current].mag = int(st.mag)
		a.slots[a.current].reserve = int(st.reserve)
		a.grenades = int(st.grenades)
	if p.alive and int(st.health) > 0:
		p.health = int(st.health)


func _process(delta: float) -> void:
	if is_host or _newest_t < 0.0:
		return
	var target := _newest_t - NetPuppet.INTERP_DELAY
	if _render_t < 0.0 or absf(target - _render_t) > 0.25:
		_render_t = target
	else:
		_render_t += delta * clampf(1.0 + (target - _render_t) * 2.0, 0.9, 1.1)
	var render_time := _render_t
	for id in puppets:
		var puppet = puppets[id]
		if is_instance_valid(puppet) and puppet.is_inside_tree():
			puppet.render(render_time, delta)


## Measurements for the logs and tests.
func stats() -> Dictionary:
	var seconds := maxf(now() - _started_at, 0.001)
	if is_host:
		return {"snapshots_per_second": snapshots_sent / seconds,
				"snapshot_bytes_per_second": snapshot_bytes / seconds,
				"commands_received": commands_received, "commands_rejected": commands_rejected,
				"commands_dropped": commands_dropped, "players": soldiers.size()}
	var delays := puppets.values().filter(func(p) -> bool: return is_instance_valid(p) and p.delay_samples > 0) \
			.map(func(p) -> float: return p.average_delay())
	return {"commands_per_second": commands_sent / seconds, "command_bytes_per_second": command_bytes / seconds,
			"snapshots_per_second": snapshots_received / seconds,
			"snapshot_bytes_per_second": snapshot_bytes_received / seconds,
			"interpolation_delay": delays.reduce(func(a: float, b: float) -> float: return a + b, 0.0) / maxf(delays.size(), 1.0),
			"corrections": corrections, "corrections_per_second": corrections / seconds,
			"reconcile_checks": reconcile_checks, "max_error": max_error}


## Runs right after the players have moved each physics tick.
class AfterStep extends Node:
	var net_match

	func _init() -> void:
		process_physics_priority = 10
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _physics_process(delta: float) -> void:
		net_match._after_physics(delta)
