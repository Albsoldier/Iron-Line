## LAN player synchronisation across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_sync_test.gd
## This process is the host (the real game). It starts three client processes
## (lan_sync_client.gd, also the real game), so four players are in the match. It
## drives them through TestCtl (lan_sync_ctl.gd) and checks the host's authoritative
## soldiers against what each client predicts and shows: spawning, identities,
## ownership, walking, running, jumping, turning, crouching, weapons, interpolation,
## prediction and correction, bad and forged messages, leaving and the host closing.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const PlayerScript := preload("res://scripts/player.gd")

const PORT := 27901
const CLIENTS := ["A", "B", "C"]

var main
var ctl
var _failed := false
var _count := 0
var _pids := {}
var _results := {}
var _max_remote_speed := 0.0
var _ids := {}  # name -> peer id


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_sync_host_settings.cfg"
	Profile.file = "user://test_sync_host_profile.json"
	create_timer(240.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		_end())
	_run.call_deferred()


func _until(cond: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


func _wait(seconds: float) -> void:
	await _until(func() -> bool: return false, seconds)


## Asks client `who` to do something, and waits for its fresh report.
func _act(who: String, action: String, args := []) -> Dictionary:
	var id: int = _ids[who]
	if ctl.reports.has(id):
		ctl.reports[id].erase("state")
	ctl.act.rpc_id(id, action, args)
	await _until(func() -> bool: return ctl.reports.has(id) and ctl.reports[id].has("state"), 10.0)
	return ctl.reports[id].get("state", {}) if ctl.reports.has(id) else {}


func _report(who: String) -> Dictionary:
	return await _act(who, "report")


## Asks `who` for reports until its view of player `id` is within `tolerance` of
## `target` (a client may be a few frames behind). Returns [distance, seconds taken].
func _converges(who: String, id: int, target: Callable, tolerance: float, seconds := 2.0) -> Array:
	var start := Time.get_ticks_msec()
	var d := INF
	while Time.get_ticks_msec() - start < int(seconds * 1000.0):
		var r := await _report(who)
		var seen = r.get("puppets", {}).get(id, {}).get("pos") if id != _ids[who] else r.get("pos")
		if seen is Vector3:
			d = (seen as Vector3).distance_to(target.call())
			if d < tolerance:
				break
	return [d, (Time.get_ticks_msec() - start) / 1000.0]


## A direction with `distance` metres of open ground in front of `soldier` (from the
## host's world), so movement checks don't walk into cover. Returns a yaw.
func _open_yaw(soldier, distance := 9.0) -> float:
	var space: PhysicsDirectSpaceState3D = soldier.get_world_3d().direct_space_state
	for i in 24:
		var yaw: float = soldier.rotation.y + i * TAU / 24.0
		var dir := Basis.from_euler(Vector3(0, yaw, 0)) * Vector3.FORWARD
		# A sphere as wide as the soldier, swept along the way (a thin ray from the
		# centre missed corners and other players at the edge of the capsule).
		var clear := true
		var ball := SphereShape3D.new()
		ball.radius = 0.55
		for h in [0.6, 1.3]:
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = ball
			q.transform = Transform3D(Basis.IDENTITY, soldier.global_position + Vector3(0, h, 0))
			q.motion = dir * distance
			q.collision_mask = 1 | 2
			q.exclude = [soldier.get_rid()]
			if space.cast_motion(q)[0] < 1.0:
				clear = false
		if clear:
			return wrapf(yaw, -PI, PI)
	return soldier.rotation.y


func _soldier(who: String):
	return main.net_match.soldiers.get(_ids.get(who, -1))


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	await _wait(0.2)
	main.profile.name = "Host"
	main.open_lan()
	main.network.game_port = PORT
	main.network.discovery_port = PORT + 1
	_check(main.lan_menu.host_game() == "", "the real game hosts")

	for who in CLIENTS:
		var result := ProjectSettings.globalize_path("user://test_sync_result_%s.json" % who)
		DirAccess.remove_absolute(result)
		_results[who] = result
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tools/lan_sync_client.gd",
				"--", "--iron-line-port=%d" % PORT, "--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--result=" + result]
		_pids[who] = OS.create_process(OS.get_executable_path(), args)
	var lobby = main.network.lobby
	if not _check(await _until(func() -> bool: return lobby.players().size() == 4, 60.0), "three client processes join: four players"):
		_end()
		return
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)
	physics_frame.connect(_sample_throttle)
	_check(lobby.set_settings({"team_size": 2, "time_limit": 300, "bots": "none"}) == "", "2v2, five minutes")
	main.lan_menu.start()
	_check(await _until(func() -> bool: return main.lan_match_running() and main.net_match != null, 10.0), "the host starts the match")
	physics_frame.connect(_track_speed)

	await _spawning()
	await _movement()
	await _animation_state()
	await _prediction()
	await _security()
	await _pause_menus()
	await _measurements()
	await _leaving()
	_end()


func _track_speed() -> void:
	if main == null or main.net_match == null:
		return
	for id in main.net_match.soldiers:
		var s = main.net_match.soldiers[id]
		if id != 1 and is_instance_valid(s):
			_max_remote_speed = maxf(_max_remote_speed, s.horizontal_speed())


# --- Spawning, identity, ownership ---------------------------------------------------------

func _spawning() -> void:
	var nm = main.net_match
	var ok := await _until(func() -> bool: return nm._ready_peers.size() == 3, 20.0)
	_check(ok, "every client builds the match and says it's ready (late joiners get everyone)")
	var lobby_ids: Array = main.network.lobby.players().map(func(p: Dictionary) -> int: return int(p.id))
	var soldier_ids: Array = nm.soldiers.keys()
	lobby_ids.sort()
	soldier_ids.sort()
	_check(soldier_ids == lobby_ids, "the host has exactly one soldier per player, keyed by peer id (%s)" % str(soldier_ids))
	_check(nm.soldiers[1] == main.player and main.player.local and not main.player.net_driven, "the host's own player is its local one")
	var remote_ok := true
	for who in CLIENTS:
		var s = _soldier(who)
		remote_ok = remote_ok and s != null and not s.local and s.net_driven and s.player_name == who and s.body != null \
				and not s.camera.current and not s.weapon.visible
	_check(remote_ok, "clients' soldiers on the host: driven by their commands, third-person bodies, no camera in use")
	_check(main.skirmish.humans.size() == 4 and main.skirmish.bots.is_empty(), "the match rules have four humans and no bots")

	var reports := {}
	for who in CLIENTS:
		reports[who] = await _until(func() -> bool: return true, 0.0)
		var r := await _report(who)
		await _until(func() -> bool: return r.get("spawned", false), 0.0)
		reports[who] = r
	for who in CLIENTS:
		var r: Dictionary = reports[who]
		var others: Array = _ids.values().filter(func(i: int) -> bool: return i != _ids[who])
		others.sort()
		var seen: Array = r.get("puppets", {}).keys()
		seen.sort()
		_check(r.get("spawned", false) and r.get("id") == _ids[who], "%s: spawned as itself (peer %d)" % [who, _ids[who]])
		_check(seen == others, "%s: sees the other three players, once each (%s)" % [who, str(seen)])
		_check(not r.get("authority", true) and not r.get("skirmish", true) and r.get("client_match", false),
				"%s: not the gameplay authority, no match rules of its own" % who)
		var s = _soldier(who)
		_check(s != null and (r.pos as Vector3).distance_to(s.global_position) < 0.2 and r.get("team") == s.team,
				"%s: starts where the host placed it, on its team" % who)
	var names: Array = reports.A.puppets.values().map(func(p: Dictionary) -> String: return String(p.name))
	names.sort()
	_check(names == ["B", "C", "Host"], "players show the right names (%s)" % str(names))

	# The host sends A everyone again: nothing is created twice.
	var entries := []
	for id in nm.soldiers:
		entries.append(nm._spawn_entry(id))
	nm._spawn_all.rpc_id(_ids.A, entries)
	await _wait(0.4)
	var r := await _report("A")
	_check(r.puppets.size() == 3 and r.duplicates >= 3, "spawning everyone again creates no duplicates (%d ignored)" % r.duplicates)


# --- Movement ---------------------------------------------------------------------------

func _movement() -> void:
	var a = _soldier("A")
	await _act("A", "turn", [_open_yaw(a), 0.0])
	await _wait(0.3)
	var start: Vector3 = a.global_position
	await _act("B", "watch", [_ids.A, 2.2])
	var peak := [0.0]
	var peak_a := func() -> void: peak[0] = maxf(peak[0], a.horizontal_speed())
	physics_frame.connect(peak_a)
	await _act("A", "move", [0.0, -1.0, false])  # forward, towards the middle
	await _wait(1.2)
	await _act("A", "stop")
	await _wait(0.8)
	physics_frame.disconnect(peak_a)
	var moved: float = _flat(a.global_position - start).length()
	_check(moved > 2.5 and absf(peak[0] - PlayerScript.WALK_SPEED) < 0.2,
			"A walks on the host at walking speed (%.1f m, %.2f m/s)" % [moved, peak[0]])
	var own := await _converges("A", _ids.A, func() -> Vector3: return a.global_position, 0.15)
	_check(own[0] < 0.15, "A's own prediction ends where the host put it (%.3f m)" % own[0])
	var other := await _converges("B", _ids.A, func() -> Vector3: return a.global_position, 0.25)
	_check(other[0] < 0.25, "B sees A arrive there too (%.3f m, %.2f s)" % other)
	var rb := await _report("B")
	var w: Dictionary = rb.watch[_ids.A]
	# The host moves A one physics tick per command it gets. On a busy PC commands come
	# bunched, so a snapshot (3 ticks at 60 ticks/s and 20 snapshots/s) can carry 4 ticks
	# of walking: 4/3 of the speed. With the render clock's catch-up (up to +10%), even
	# walking shows within 1.5 times walking speed. The jumps this check exists for were
	# far beyond: 25 to 216 m/s when ENet throttled snapshots (network_manager.gd).
	_check(float(w.p95) < PlayerScript.WALK_SPEED * 1.5 and int(w.frames) > 30,
			"B sees A move smoothly: 95%% of frames within walking speed (95th percentile %.2f m/s, fastest %.2f m/s)" % [
			float(w.p95), float(w.max_step)])
	_check("Run" in w.anims and "Idle" in w.anims, "B sees A's walking and standing animations (%s)" % str(w.anims))

	# The host moves; every client sees it.
	var hp = main.player
	hp.scripted = true
	var h0: Vector3 = hp.global_position
	hp.move_input = Vector2(1.0, 0.0)
	await _wait(1.0)
	hp.move_input = Vector2.ZERO
	await _wait(0.6)
	_check(_flat(hp.global_position - h0).length() > 3.0, "the host's player moves")
	for who in ["A", "C"]:
		var seen := await _converges(who, 1, func() -> Vector3: return hp.global_position, 0.25)
		_check(seen[0] < 0.25, "%s sees the host's player where it is (%.3f m, %.2f s)" % [who, seen[0], seen[1]])

	# Running.
	var c = _soldier("C")
	await _act("C", "turn", [_open_yaw(c, 10.0), 0.0])
	await _wait(0.3)
	_max_remote_speed = 0.0
	var top_speed := [0.0]
	var peak_c := func() -> void: top_speed[0] = maxf(top_speed[0], c.horizontal_speed())
	physics_frame.connect(peak_c)
	await _act("C", "move", [0.0, -1.0, true])
	await _wait(1.0)
	await _act("C", "stop")
	physics_frame.disconnect(peak_c)
	var run_speed: float = top_speed[0]
	_check(run_speed > 6.8 and run_speed < 7.6, "C sprints at sprint speed on the host (%.2f m/s)" % run_speed)
	_check(_max_remote_speed <= PlayerScript.SPRINT_SPEED + 0.05, "nobody moves faster than sprinting (%.2f m/s)" % _max_remote_speed)

	# Jumping, seen from A.
	await _wait(0.6)
	var b = _soldier("B")
	var y0: float = b.global_position.y
	var top := [y0]
	var watcher := func() -> void: top[0] = maxf(top[0], b.global_position.y)
	physics_frame.connect(watcher)
	await _act("A", "watch", [_ids.B, 1.6])
	await _act("B", "jump")
	await _wait(1.6)
	physics_frame.disconnect(watcher)
	_check(top[0] > y0 + 0.8, "B jumps on the host (%.2f m)" % (top[0] - y0))
	var rw: Dictionary = (await _report("A")).watch[_ids.B]
	_check(float(rw.max_y) > y0 + 0.7 and rw.airborne, "A sees B in the air (%.2f m)" % (float(rw.max_y) - y0))
	_check("Jump_Idle" in rw.anims, "with the jump animation (%s)" % str(rw.anims))

	# Turning and looking.
	await _act("A", "turn", [1.2, 0.4])
	await _wait(0.6)
	_check(absf(wrapf(a.rotation.y - 1.2, -PI, PI)) < 0.01 and absf(a.head.rotation.x - 0.4) < 0.01, "A turns and looks up on the host")
	# C shows others about 100 ms behind: wait (2 s at most) for the turn to show, like
	# the position checks (_converges), and say what C saw.
	var seen := [INF, INF]
	var turn_at := Time.get_ticks_msec()
	while Time.get_ticks_msec() - turn_at < 2000:
		var rc := await _report("C")
		var pa: Dictionary = rc.get("puppets", {}).get(_ids.A, {})
		seen = [float(pa.get("yaw", INF)), float(pa.get("pitch", INF))]
		if absf(wrapf(seen[0] - 1.2, -PI, PI)) < 0.05 and absf(seen[1] - 0.4) < 0.05:
			break
	_check(absf(wrapf(seen[0] - 1.2, -PI, PI)) < 0.05 and absf(seen[1] - 0.4) < 0.05,
			"C sees A facing that way and looking up (yaw %.2f, pitch %.2f, after %.2f s)" % [seen[0], seen[1], (Time.get_ticks_msec() - turn_at) / 1000.0 + 0.6])

	# Crouching.
	await _act("C", "crouch", [true])
	await _wait(0.6)
	_check(c.crouch_amount() > 0.95, "C crouches on the host")
	# A shows C about 100 ms behind and the crouch eases in: wait (2 s at most) for it
	# to show, like the turn above, and say what A saw.
	var crouch_seen := [0.0, ""]
	var crouch_at := Time.get_ticks_msec()
	while Time.get_ticks_msec() - crouch_at < 2000:
		var rcr := await _report("A")
		var pc: Dictionary = rcr.get("puppets", {}).get(_ids.C, {})
		crouch_seen = [float(pc.get("crouch", 0.0)), String(pc.get("anim", ""))]
		if crouch_seen[0] > 0.9 and crouch_seen[1] == "Duck":
			break
	_check(crouch_seen[0] > 0.9 and crouch_seen[1] == "Duck", "A sees C crouching (%.2f, %s, after %.2f s)" % [crouch_seen[0], crouch_seen[1], (Time.get_ticks_msec() - crouch_at) / 1000.0 + 0.6])
	await _act("C", "crouch", [false])


# --- Weapons (no shooting yet) -----------------------------------------------------------

func _animation_state() -> void:
	var a = _soldier("A")
	await _act("B", "watch", [_ids.A, 3.0])
	await _act("A", "switch", [1])
	_check(await _until(func() -> bool: return a.arsenal.current == 1, 3.0), "A switches weapon on the host (through the authority)")
	await _wait(1.0)
	var ra := await _report("A")
	_check(ra.slot == 1, "A's own view shows the pistol")
	a.arsenal.slots[1].mag = 3  # used rounds, so a reload makes sense
	await _act("A", "reload")
	_check(await _until(func() -> bool: return a.arsenal.is_reloading(), 3.0), "A reloads on the host")
	await _wait(0.8)
	var rb := await _report("B")
	var w: Dictionary = rb.watch[_ids.A]
	_check(rb.puppets[_ids.A].weapon == "pistol" and "pistol" in w.weapons and "rifle" in w.weapons, "B sees A change weapon (%s)" % str(w.weapons))
	_check(w.switching and w.reloading, "and the switching and reloading")
	_check(main.authority.combat_enabled, "shooting is on in LAN matches (Phase 5)")


# --- Prediction and correction ------------------------------------------------------------

func _prediction() -> void:
	var a = _soldier("A")
	await _wait(1.0)
	var before := await _report("A")
	var corrections0: int = before.stats.corrections
	await _act("A", "nudge", [1.5])  # A's own prediction goes wrong by 1.5 m
	await _wait(0.6)
	var after := await _report("A")
	_check(int(after.stats.corrections) > corrections0, "a wrong prediction is corrected (%d corrections before it, %d after)" % [
			corrections0, int(after.stats.corrections)])
	_check((after.pos as Vector3).distance_to(a.global_position) < 0.1, "A ends up where the host says (%.3f m)" %
			(after.pos as Vector3).distance_to(a.global_position))
	_check(int(after.stats.reconcile_checks) > 100, "the host confirms A's commands continuously (%d checks)" % int(after.stats.reconcile_checks))


# --- Bad and forged messages ---------------------------------------------------------------

func _security() -> void:
	var nm = main.net_match
	var a = _soldier("A")
	var b = _soldier("B")
	var rejected0: int = nm.commands_rejected
	var dropped0: int = nm.commands_dropped
	_max_remote_speed = 0.0
	await _act("A", "bad_commands")
	await _wait(1.0)
	_check(nm.commands_rejected >= rejected0 + 4, "malformed commands are rejected (%d)" % (nm.commands_rejected - rejected0))
	_check(nm.commands_dropped > dropped0 + 50, "a flood of commands is cut down to a normal rate (%d dropped)" % (nm.commands_dropped - dropped0))
	_check(_max_remote_speed <= PlayerScript.SPRINT_SPEED + 0.05, "no command made anyone faster than sprinting (%.2f m/s)" % _max_remote_speed)
	await _act("A", "stop")

	var b_pos: Vector3 = b.global_position
	var r := await _act("A", "impersonate", [_ids.B])
	await _wait(1.0)
	_check(b.global_position.distance_to(b_pos) < 0.05, "A can't move B's soldier on the host")
	var rb := await _report("B")
	_check((rb.pos as Vector3).distance_to(b.global_position) < 0.15 and (rb.pos as Vector3).y < 5.0, "or on B's own computer")
	_check(rb.puppets.has(1) and not rb.puppets.has(4242) and rb.puppets.size() == 3, "A can't remove or invent players on B")
	_check(nm.soldiers.size() == 4, "the host still has four soldiers")


# --- Measurements -----------------------------------------------------------------------

## The lowest ENet packet throttle seen on any of the host's connections (full is
## ENetPacketPeer.PACKET_THROTTLE_SCALE: below it, ENet drops unreliable packets).
var _min_throttle := ENetPacketPeer.PACKET_THROTTLE_SCALE


func _sample_throttle() -> void:
	var mp: MultiplayerPeer = main.multiplayer.multiplayer_peer
	if not (mp is ENetMultiplayerPeer):
		return
	for id in _ids.values():
		var ep: ENetPacketPeer = (mp as ENetMultiplayerPeer).get_peer(int(id)) if int(id) != 1 else null
		if ep != null:
			_min_throttle = mini(_min_throttle, int(ep.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE)))


## A player's pause menu doesn't pause the LAN match (Phase 12): not on the host, not
## on a client; others keep moving.
func _pause_menus() -> void:
	main.pause()
	_check(main.hud.is_pause_menu_open() and not paused, "the host's pause menu: the match keeps running")
	var a = _soldier("A")
	var start: Vector3 = a.global_position
	await _act("A", "turn", [_open_yaw(a), 0.0])
	await _act("A", "move", [0.0, -1.0, false])
	await _wait(0.6)
	await _act("A", "stop")
	_check(_flat(a.global_position - start).length() > 1.0, "others keep moving meanwhile (%.1f m)" % _flat(a.global_position - start).length())
	main.start_playing()
	await _act("B", "pause")
	var rb := await _report("B")
	_check(bool(rb.get("pause_menu")) and not bool(rb.get("tree_paused")), "a client's pause menu: its game keeps running")
	await _act("B", "resume")
	await _wait(0.3)


func _measurements() -> void:
	_check(_min_throttle == ENetPacketPeer.PACKET_THROTTLE_SCALE,
			"ENet never throttles (drops) snapshots to a client (lowest throttle %d of %d)" % [_min_throttle, ENetPacketPeer.PACKET_THROTTLE_SCALE])
	var hs: Dictionary = main.net_match.stats()
	var cs: Dictionary = (await _report("B")).stats
	print("  info host: %.1f snapshots/s to 3 clients, %.0f bytes/s (%.0f B/s per client), players %d" % [
			hs.snapshots_per_second, hs.snapshot_bytes_per_second, hs.snapshot_bytes_per_second / 3.0, hs.players])
	print("  info client B: %.1f commands/s (%.0f B/s up), %.1f snapshots/s (%.0f B/s down), interpolation delay %.0f ms, %d corrections (%.2f/s), largest error %.3f m" % [
			cs.commands_per_second, cs.command_bytes_per_second, cs.snapshots_per_second, cs.snapshot_bytes_per_second,
			cs.interpolation_delay * 1000.0, cs.corrections, cs.corrections_per_second, cs.max_error])
	_check(hs.snapshots_per_second > 40.0 and hs.snapshots_per_second < 70.0, "about 20 snapshots a second to each of 3 clients")
	_check(cs.snapshots_per_second > 15.0 and cs.interpolation_delay > 0.05 and cs.interpolation_delay < 0.2,
			"clients get them and show others about 100 ms behind")
	_check(cs.commands_per_second > 50.0 and cs.commands_per_second < 70.0, "clients send a command each physics tick")
	_check(hs.snapshot_bytes_per_second / 3.0 < 20000.0, "under 20 KB/s per client")


# --- Leaving -----------------------------------------------------------------------------

func _leaving() -> void:
	var nm = main.net_match
	var c_id: int = _ids.C
	ctl.act.rpc_id(c_id, "quit", [])
	_check(await _until(func() -> bool: return not nm.soldiers.has(c_id), 10.0), "C leaves: its soldier is removed on the host")
	_check(main.skirmish.humans.size() == 3, "and from the match")
	await _wait(0.5)
	var ra := await _report("A")
	_check(not ra.puppets.has(c_id) and ra.puppets.size() == 2, "and from A's screen")
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.C), 10.0), "C's process exits")

	main.network.leave()
	for who in ["A", "B"]:
		_check(await _until(func() -> bool: return not OS.is_process_running(_pids[who]), 20.0), "%s exits after the host closes" % who)
	for who in ["A", "B", "C"]:
		var text := FileAccess.get_file_as_string(_results[who])
		var r = JSON.parse_string(text) if text != "" else null
		if not r is Dictionary:
			_fail("%s wrote no result" % who)
			continue
		if who == "C":
			_check(r.ended_reason == "You left the game." and not r.client_match and not r.net_match, "C cleaned up after leaving")
			continue
		_check(r.ended_reason == "The host closed the game.", "%s was told the host closed the game" % who)
		_check(not r.client_match and not r.net_match and r.mode == "range" and r.authority and r.browse,
				"%s's match was torn down: back to the games list, single player again" % who)


func _end() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	print("")
	if _failed:
		print("LAN SYNC TEST FAILED")
		quit(1)
	else:
		print("lan sync test passed: %d checks" % _count)
		quit(0)


func _check(ok: bool, what: String) -> bool:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)
	return ok


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
