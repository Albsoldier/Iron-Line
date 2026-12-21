## Headless test of the gameplay authority (game_authority.gd, arsenal.gd), run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/authority_test.gd
## Checks that every combat action goes through the authority and is validated
## there (fire, reload, switch, grenades, damage, friendly fire, deaths, respawns,
## regeneration); that bots only think and shoot where the authority runs, at every
## difficulty; that two human soldiers can fight each other in one match, with
## scores and match reports for each; and that no gameplay code uses networking.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")
const PlayerScript := preload("res://scripts/player.gd")
const ArenaLevel := preload("res://scripts/arena_level.gd")
const Skirmish := preload("res://scripts/skirmish.gd")
const CombatPresenter := preload("res://scripts/combat_presenter.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	# Never touch the player's own settings or profile.
	Settings.file = "user://test_authority_settings.cfg"
	Profile.file = "user://test_authority_profile.json"
	for path in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_no_networking_in_gameplay()
	_auth_methods_only_called_by_authority()
	_offline_peer()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.start_playing()
	await _frames(40)
	await _requests_in_range()
	await _ammo_and_reload()
	await _grenades_and_damage()
	await _client_runs_nothing()
	await _lan_boundaries()
	await _bots_at_every_difficulty()
	main.queue_free()
	await process_frame
	await _two_humans()
	print("")
	if _failed:
		print("AUTHORITY TEST FAILED")
		quit(1)
	else:
		print("authority test passed: %d checks" % _count)
		quit(0)


# --- Static checks ------------------------------------------------------------------

func _script_texts() -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at("res://scripts"):
		if f.ends_with(".gd"):
			# Code only: comments may talk about LAN plans.
			var code := PackedStringArray()
			for line in FileAccess.get_file_as_string("res://scripts/" + f).split("\n"):
				code.append(line.get_slice("#", 0))
			out[f] = "\n".join(code)
	return out


func _no_networking_in_gameplay() -> void:
	var found := []
	var re := RegEx.create_from_string("\\b(multiplayer|rpc|rpc_id|ENetMultiplayerPeer|MultiplayerPeer|MultiplayerSpawner|MultiplayerSynchronizer|PacketPeerUDP|StreamPeerTCP|HTTPRequest|HTTPClient|WebSocketPeer)\\b|@rpc")
	var texts := _script_texts()
	# Networking lives only in the LAN session, discovery, lobby, its screen, and the
	# match synchronisation.
	var network_files := ["network_manager.gd", "lan_discovery.gd", "lan_lobby.gd", "lan_menu.gd", "net_match.gd", "net_puppet.gd", "net_combat.gd"]
	for f in texts:
		if f not in network_files and re.search(texts[f]) != null:
			found.append(f)
	_check(found.is_empty(), "no gameplay script uses networking: only the LAN files do (%s)" % ", ".join(found))
	var reads_input := []
	for f in ["player.gd", "weapon.gd", "bot.gd", "bot_brain.gd", "game_authority.gd", "arsenal.gd", "skirmish.gd"]:
		if texts[f].contains("Input.is_action") or texts[f].contains("Input.get_vector"):
			reads_input.append(f)
	_check(reads_input.is_empty(), "soldiers and the authority don't read the keyboard; local_input.gd does (%s)" % ", ".join(reads_input))


func _auth_methods_only_called_by_authority() -> void:
	var bad := []
	var call := RegEx.create_from_string("\\.auth_[a-z_]+\\(")
	var texts := _script_texts()
	for f in texts:
		if f != "game_authority.gd" and call.search(texts[f]) != null:
			bad.append(f)
	_check(bad.is_empty(), "auth_ methods are called only by game_authority.gd (%s)" % ", ".join(bad))


## Godot's default peer, which a single-player game has: it is its own server (id 1).
## A LAN host will be too, so the same authority code runs in both.
func _offline_peer() -> void:
	var mp := root.multiplayer
	_check(mp.multiplayer_peer is OfflineMultiplayerPeer, "single player has Godot's offline multiplayer peer")
	_check(mp.is_server() and mp.get_unique_id() == 1, "which is the server, id 1 (as a LAN host will be)")


# --- The range: requests --------------------------------------------------------------

func _requests_in_range() -> void:
	var auth = main.authority
	var p = main.player
	var w = p.weapon
	w.scripted = true
	w.spread_scale = 0.0
	_check(auth != null and GameAuthority.find(p) == auth, "the training ground runs through a gameplay authority")
	_check(p in auth.soldiers, "the player is registered with it")
	await _frames(40)  # finish the switch-in at start
	var a = p.arsenal
	var eye: Vector3 = p.eye_position()
	var fwd: Vector3 = -p.camera.global_basis.z

	var shots := []
	var on_shot := func(shooter: Node, _o: Vector3, _e: Array, _h: Array) -> void: shots.append(shooter)
	auth.shot_fired.connect(on_shot)
	var mag0: int = a.mag()
	var res: Dictionary = auth.request_fire(p, eye, fwd, 0.0, 0.0)
	_check(res.ok and a.mag() == mag0 - 1 and shots == [p], "a valid shot is fired, uses one round, and is announced")
	res = auth.request_fire(p, eye, fwd, 0.0, 0.0)
	_check(not res.ok and res.reason == "cooldown" and a.mag() == mag0 - 1, "a second shot in the same instant is refused (%s)" % res.reason)
	await _frames(30)
	res = auth.request_fire(p, eye + Vector3(0, 0, 5), fwd, 0.0, 0.0)
	_check(not res.ok and res.reason == "bad origin" and a.mag() == mag0 - 1, "a shot from somewhere the soldier isn't is refused")
	var stranger := Node3D.new()
	root.add_child(stranger)
	res = auth.request_fire(stranger, eye, fwd, 0.0, 0.0)
	_check(not res.ok and res.reason == "unknown soldier", "a shot from something that isn't a registered soldier is refused")
	stranger.queue_free()
	auth.shot_fired.disconnect(on_shot)

	_check(auth.request_switch(p, 1) and a.current == 1 and a.is_switching(), "switching weapons goes through the authority")
	res = auth.request_fire(p, p.eye_position(), fwd, 0.0, 0.0)
	_check(not res.ok and res.reason == "switching", "no shot while switching")
	_check(not auth.request_switch(p, 99), "switching to a weapon you don't carry is refused")
	await _frames(60)
	w.switch_to(0)
	await _frames(60)

	# A range target is hit through the authority's shared trace.
	var damaged := []
	var on_damage := func(victim: Node, amount: int, _z: String, _f: Vector3, _a: Node, _k: bool) -> void: damaged.append([victim, amount])
	auth.damage_applied.connect(on_damage)
	p.look_at_point(_nearest_target_head(p))
	await _frames(2)
	w.trigger_held = true
	await _frames(3)
	w.trigger_held = false
	await _frames(5)
	_check(damaged.size() > 0 and damaged[0][0] != p and not damaged[0][0] in auth.soldiers,
			"the player's shot damages a range target through the authority")
	auth.damage_applied.disconnect(on_damage)
	w.scripted = false


func _nearest_target_head(p) -> Vector3:
	var best := Vector3.ZERO
	var best_d := INF
	for n in main.level.find_children("*", "", true, false):
		if n.has_method("auth_take_damage") and n is Node3D:
			var d: float = n.global_position.distance_to(p.global_position)
			if d < best_d:
				best_d = d
				best = n.global_position + Vector3(0, 1.7, 0)
	return best


# --- A match: ammunition, reloads, grenades and damage -----------------------------------

func _start_match(settings: Dictionary) -> void:
	main.play_match(settings)
	await _frames(20)


## Freezes every bot except `keep` far away (they stay registered but do nothing).
func _freeze_bots(keep: Array = []) -> void:
	var corners := [Vector3(-27, 0, -27), Vector3(27, 0, -27), Vector3(-27, 0, 27), Vector3(27, 0, 27)]
	var i := 0
	for b in main.skirmish.bots:
		if b in keep:
			continue
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.trigger = false
		b.global_position = corners[i % corners.size()]
		i += 1


func _ammo_and_reload() -> void:
	await _start_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 30, "time_limit": 600})
	_freeze_bots()
	var auth = main.authority
	var p = main.player
	p.scripted = true
	p.weapon.scripted = true
	var a = p.arsenal
	await _frames(40)
	var s: Dictionary = a.stats()
	a.slots[a.current].mag = 0
	var res: Dictionary = auth.request_fire(p, p.eye_position(), -p.camera.global_basis.z, 0.0, 0.0)
	_check(not res.ok and res.reason == "empty", "no shot with an empty magazine")
	var reserve0: int = a.reserve()
	_check(auth.request_reload(p) and a.is_reloading(), "a reload is started by the authority")
	res = auth.request_fire(p, p.eye_position(), -p.camera.global_basis.z, 0.0, 0.0)
	_check(not res.ok and res.reason == "reloading", "no shot while reloading")
	_check(not auth.request_reload(p), "a second reload request is refused")
	var reload_frames := int(float(s.reload_empty_time) * 60.0)
	await _frames(reload_frames - 6)
	_check(a.is_reloading() and a.mag() == 0, "the reload takes the weapon's empty-reload time")
	await _frames(12)
	var filled: int = int(s.magazine)
	_check(not a.is_reloading() and a.mag() == filled and a.reserve() == reserve0 - filled,
			"then the magazine is full and the spare rounds drop by as many (%d, %d)" % [a.mag(), a.reserve()])


func _grenades_and_damage() -> void:
	var auth = main.authority
	var p = main.player
	var a = p.arsenal
	var eye: Vector3 = p.eye_position()
	_check(not auth.request_grenade(p, eye, Vector3(0, 0, -90)), "an impossible throw is refused")
	var g0: int = a.grenades
	var booms := []
	var on_boom := func(pos: Vector3, _r: float, by: Node) -> void: booms.append(by)
	auth.exploded.connect(on_boom)
	_check(auth.request_grenade(p, eye, Vector3(0, 6, -8)) and a.grenades == g0 - 1, "a grenade throw uses a grenade")
	_check(not auth.request_grenade(p, eye, Vector3(0, 6, -8)), "a second throw in the same instant is refused")
	await _frames(int(60 * (float(WeaponData.GRENADE.fuse) + 0.3)))
	_check(booms == [p], "the grenade's explosion is carried out by the authority")
	auth.exploded.disconnect(on_boom)

	# Friendly fire and damage.
	var ally = main.skirmish.bots.filter(func(b) -> bool: return b.team == p.team)[0]
	var enemy = main.skirmish.bots.filter(func(b) -> bool: return b.team != p.team)[0]
	_check(not auth.can_damage(p, ally) and auth.can_damage(p, enemy) and auth.can_damage(p, p), "teammates can't hurt each other; enemies and yourself can")
	p.health = p.max_health
	ally.health = ally.max_health
	ally.global_position = p.global_position + Vector3(0, 0, -6)
	p.look_at_point(ally.chest_position())
	await _frames(40)
	p.weapon.spread_scale = 0.0
	var res: Dictionary = auth.request_fire(p, p.eye_position(), (ally.chest_position() - p.eye_position()).normalized(), 0.0, 0.0)
	_check(res.ok and res.hits.is_empty() and ally.health == ally.max_health, "a shot at a teammate does no damage")

	var deaths := []
	var on_death := func(victim: Node, killer: Node, _h: bool) -> void: deaths.append([victim, killer])
	auth.soldier_died.connect(on_death)
	enemy.health = enemy.max_health
	var kills0: int = main.skirmish.player_kills
	_check(enemy.take_damage(40, "body", p.global_position, p) == false and enemy.health == 60, "damage lowers health")
	_check(enemy.take_damage(80, "head", p.global_position, p) and not enemy.alive, "and kills at zero")
	_check(deaths == [[enemy, p]], "the death is announced once, with the killer")
	_check(main.skirmish.player_kills == kills0 + 1 and main.skirmish.player_headshots >= 1, "the match counts the kill and the headshot")
	_check(not enemy.take_damage(50, "body", p.global_position, p) and deaths.size() == 1, "a dead soldier takes no more damage")
	auth.soldier_died.disconnect(on_death)
	var since_at_death: float = enemy.since_damage
	enemy.process_mode = Node.PROCESS_MODE_INHERIT
	await _frames(int(60 * (main.skirmish.BOT_RESPAWN + 0.3)))
	_check(enemy.since_damage < since_at_death + 0.5, "time spent dead doesn't count towards health regeneration")
	_check(enemy.alive and enemy.health == enemy.max_health and enemy.arsenal.mag() == int(enemy.gun_stats.magazine),
			"the match respawns it through the authority, with full health and a full magazine")
	enemy.process_mode = Node.PROCESS_MODE_DISABLED

	p.health = 100
	p.take_damage(50, "body", Vector3.ZERO, null)
	await _frames(int(60 * 6.5))
	_check(p.health > 60, "health regenerates through the authority after a few seconds (%d)" % p.health)
	p.scripted = false
	p.weapon.scripted = false
	p.weapon.spread_scale = 1.0


# --- Where the authority isn't (a future LAN client) -------------------------------------

func _client_runs_nothing() -> void:
	await _start_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": "hard", "score_limit": 50, "time_limit": 600,
			"player_plays": false})
	var auth = main.authority
	await _frames(60)
	auth.is_authority = false
	var shots := {}
	for b in main.skirmish.bots:
		shots[b] = b.shots_fired
	var states: Array = main.skirmish.bots.map(func(b) -> String: return b.brain.state_name())
	await _frames(240)
	var fired: Array = main.skirmish.bots.filter(func(b) -> bool: return b.shots_fired != shots[b])
	_check(fired.is_empty(), "with is_authority off, no bot fires")
	var b0 = main.skirmish.bots[0]
	_check(auth.request_fire(b0, b0.eye_position(), b0.aim_direction(), 0.0, 0.0).reason == "not the authority",
			"and requests are refused: they would go to the host")
	_check(main.skirmish.bots.map(func(b) -> String: return b.brain.state_name()) == states, "and no bot changes its mind")
	auth.is_authority = true


# --- What a LAN client's requests and a LAN host's hooks can and can't do --------------------

func _lan_boundaries() -> void:
	await _start_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 30, "time_limit": 600})
	_freeze_bots()
	var auth = main.authority
	var p = main.player
	p.scripted = true
	p.weapon.scripted = true
	await _frames(40)
	var a = p.arsenal

	# A client: not the authority. With no host link, requests are simply refused.
	auth.is_authority = false
	var mag0: int = a.mag()
	var res: Dictionary = auth.request_fire(p, p.eye_position(), -p.camera.global_basis.z, 0.0, 0.0)
	_check(not res.ok and a.mag() == mag0, "a client without a host link can't fire")
	_check(not auth.request_grenade(p, p.eye_position(), Vector3(0, 5, -5)), "or throw")
	# With a link (net_match.gd), requests go to it; nothing is applied here.
	var asked := []
	auth.request_sink = func(kind: String, _s: Node, _v): asked.append(kind); return {"ok": true, "reason": "predicted", "hits": [], "best": {}} if kind == "fire" else true
	res = auth.request_fire(p, p.eye_position(), -p.camera.global_basis.z, 0.0, 0.0)
	var g0: int = a.grenades
	auth.request_grenade(p, p.eye_position(), Vector3(0, 5, -5))
	auth.request_reload(p)
	auth.request_switch(p, 1)
	_check(asked == ["fire", "grenade", "reload", "switch"], "a client's fire, grenade, reload and switch go to the host link (%s)" % str(asked))
	_check(res.ok and res.reason == "predicted" and res.hits.is_empty() and a.mag() == mag0 and a.grenades == g0 and a.current == 0,
			"and nothing is decided or changed by the authority on the client")
	auth.request_sink = Callable()
	auth.is_authority = true

	# The lag-compensation hook wraps exactly the traces of a hitscan shot.
	var calls := []
	auth.trace_rewind = func(shooter: Node, on: bool) -> void: calls.append([shooter, on])
	await _frames(20)
	res = auth.request_fire(p, p.eye_position(), -p.camera.global_basis.z, 0.0, 0.0)
	_check(res.ok and calls == [[p, true], [p, false]], "the host's rewind hook is called before and after a shot's trace")
	auth.trace_rewind = Callable()

	# Grenades are announced as projectiles (a LAN host shows them to clients).
	var spawned := []
	auth.projectile_spawned.connect(func(kind: String, node: Node, _f: Vector3, _v: Vector3) -> void: spawned.append([kind, node]))
	await _frames(60)
	_check(auth.request_grenade(p, p.eye_position(), Vector3(0, 5, -5)) and spawned.size() == 1 and spawned[0][0] == "grenade"
			and is_instance_valid(spawned[0][1]), "a thrown grenade is announced with its node")

	# Spawn protection: off in single player; on, it stops others' damage but not your own.
	var enemy = main.skirmish.bots.filter(func(b) -> bool: return b.team != p.team)[0]
	_check(auth.spawn_protection == 0.0, "single player has no spawn protection")
	auth.spawn_protection = 1.0
	p.health = 100
	p.spawned_at = Time.get_ticks_msec()
	_check(not p.take_damage(30, "body", enemy.global_position, enemy) and p.health == 100 and auth.protected_hits >= 1,
			"just respawned: an enemy's damage is refused")
	_check(not p.take_damage(10, "blast", p.global_position, p) and p.health == 90, "your own blast still counts")
	p.spawned_at = Time.get_ticks_msec() - 2000
	p.take_damage(30, "body", enemy.global_position, enemy)
	_check(p.health == 60, "after the protection time, damage counts")
	auth.spawn_protection = 0.0
	p.health = 100
	p.scripted = false
	p.weapon.scripted = false

	# Lag-compensation history: positions in between are interpolated; never further back than kept.
	var NetCombat = load("res://scripts/net_combat.gd")
	var nc = NetCombat.new()
	nc._history[p] = [[10.0, Vector3(0, 0, 0)], [10.1, Vector3(1, 0, 0)], [10.2, Vector3(2, 0, 0)]]
	_check((nc.position_at(p, 10.15) as Vector3).is_equal_approx(Vector3(1.5, 0, 0)), "a past position is interpolated between records")
	_check((nc.position_at(p, 9.0) as Vector3) == Vector3.ZERO and (nc.position_at(p, 11.0) as Vector3) == Vector3(2, 0, 0),
			"and held at the ends of what is kept")
	nc.free()


# --- Bots at every difficulty --------------------------------------------------------------

func _bots_at_every_difficulty() -> void:
	for level_name in BotSkill.LEVELS:
		await _start_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": level_name, "score_limit": 50,
				"time_limit": 600, "player_plays": false})
		var auth = main.authority
		# Counted in a dictionary: lambdas capture plain locals by value.
		var n := {"shots": 0, "damage": 0, "died": 0}
		var on_shot := func(_s: Node, _o: Vector3, _e: Array, _h: Array) -> void: n.shots += 1
		var on_damage := func(_v: Node, amount: int, _z: String, _f: Vector3, _a: Node, _k: bool) -> void: n.damage += amount
		var on_death := func(_v: Node, _k: Node, _h: bool) -> void: n.died += 1
		auth.shot_fired.connect(on_shot)
		auth.damage_applied.connect(on_damage)
		auth.soldier_died.connect(on_death)
		var before := 0
		for b in main.skirmish.bots:
			before += b.shots_fired
		await _frames(60 * 30)
		var after := 0
		for b in main.skirmish.bots:
			after += b.shots_fired
		var deaths := 0
		for s in main.skirmish.stats.values():
			deaths += int(s.deaths)
		_check(n.shots > 0 and n.shots == after - before,
				"%s bots fight, every shot through the authority (%d shots)" % [level_name, n.shots])
		_check(n.damage > 0 and n.died == deaths,
				"%s: damage and deaths all come from the authority (%d damage, %d deaths)" % [level_name, n.damage, n.died])
		auth.shot_fired.disconnect(on_shot)
		auth.damage_applied.disconnect(on_damage)
		auth.soldier_died.disconnect(on_death)


# --- Two human soldiers, no main scene, no HUD -----------------------------------------------

func _two_humans() -> void:
	var world := Node3D.new()
	world.name = "TwoHumans"
	root.add_child(world)
	var auth := GameAuthority.new()
	world.add_child(auth)
	var level := ArenaLevel.new()
	world.add_child(level)
	var presenter := CombatPresenter.new()
	world.add_child(presenter)
	presenter.bind(auth, level)
	var a := PlayerScript.new()
	a.name = "HumanA"
	world.add_child(a)
	var b := PlayerScript.new()
	b.name = "HumanB"
	b.local = false
	b.team = 1
	world.add_child(b)
	var sk := Skirmish.new()
	sk.setup(level, a, {"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 20, "time_limit": 600}, [b])
	world.add_child(sk)
	sk.settings.score_limit = 2
	await _frames(10)
	for bot in sk.bots:
		bot.process_mode = Node.PROCESS_MODE_DISABLED
		bot.global_position = Vector3(27, 0, -27)
	_check(sk.humans == [a, b] and a in auth.soldiers and b in auth.soldiers, "two human soldiers join one match")
	_check(a.team != b.team, "on opposite teams")
	for h in [a, b]:
		h.scripted = true
		h.weapon.scripted = true
		h.weapon.spread_scale = 0.0
	# Face each other in the open.
	auth.respawn(a, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 22)))
	auth.respawn(b, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 10)))
	await _frames(60)

	# B shoots A once: the authority applies it.
	b.look_at_point(a.chest_position())
	await _frames(2)
	b.weapon.trigger_held = true
	await _frames(1)
	b.weapon.trigger_held = false
	await _frames(5)
	_check(a.health < a.max_health and b.weapon.shots_hit == 1, "human B hits human A")

	# A kills B: aim for the head and hold the trigger.
	for round_i in 2:
		a.look_at_point(b.head_position())
		await _frames(2)
		a.weapon.trigger_held = true
		for i in 120:
			await physics_frame
			if not b.alive:
				break
			a.look_at_point(b.head_position())
		a.weapon.trigger_held = false
		if round_i == 0:
			_check(not b.alive and sk.stats[a].kills == 1 and sk.stats[b].deaths == 1, "human A kills human B; the match counts it")
			_check(sk.team_score(a.team) == 1, "and scores for A's team")
			_check(sk.player_respawn_left == 0.0 and sk._respawns.has(b), "B waits to respawn (A doesn't)")
			await _frames(int(60 * (sk.PLAYER_RESPAWN + 0.3)))
			_check(b.alive and b.health == b.max_health, "B respawns after the human respawn time")
			auth.respawn(b, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 10)))
			await _frames(20)
	_check(sk.over and sk.result.winner_team == a.team, "the match ends at the score limit, A's team winning")
	var ra: Dictionary = sk.report_for(a)
	var rb: Dictionary = sk.report_for(b)
	_check(ra.result == "win" and ra.kills == 2 and ra.headshots == 2 and rb.result == "loss" and rb.deaths == 2,
			"each human gets their own match report (%s / %s)" % [ra, rb])

	# A's report goes into a local profile, as at the end of a real match.
	var p = Profile.load_profile()
	var xp0: int = p.xp
	p.apply_match(ra)
	_check(p.save(), "the report is saved to the local profile")
	var q = Profile.load_profile()
	_check(q.xp > xp0 and q.matches == 1 and q.kills == 2, "and reads back (xp %d, matches %d)" % [q.xp, q.matches])
	world.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
