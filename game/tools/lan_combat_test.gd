## LAN combat across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_combat_test.gd
## This process is the host (the real game) and starts three client processes
## (lan_sync_client.gd, also the real game): four players. Three matches:
## 1. Team deathmatch 2v2: hit registration and damage per weapon and zone, ammunition,
##    reloads, switching, friendly fire, kills, deaths and respawns, firing while dead,
##    grenades, team scores, the kill feed, bad and repeated messages, a flood of
##    trigger presses, lag compensation measured, and the score limit ending it.
## 2. Free-for-all: kills and scores per player, the match clock running out.
## 3. Team deathmatch: a client leaving mid-fight, then the host closing mid-fight.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const PlayerScript := preload("res://scripts/player.gd")

const PORT := 27951
const CLIENTS := ["A", "B", "C"]

var main
var ctl
var _failed := false
var _count := 0
var _pids := {}
var _results := {}
var _ids := {}  # name -> peer id
var _damage_log: Array = []  # [victim id, attacker id, amount, zone, killed]


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_combat_host_settings.cfg"
	Profile.file = "user://test_combat_host_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(420.0).timeout.connect(func() -> void:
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


func _act(who: String, action: String, args := []) -> Dictionary:
	var id: int = _ids[who]
	if ctl.reports.has(id):
		ctl.reports[id].erase("state")
	ctl.act.rpc_id(id, action, args)
	await _until(func() -> bool: return ctl.reports.has(id) and ctl.reports[id].has("state"), 10.0)
	return ctl.reports[id].get("state", {}) if ctl.reports.has(id) else {}


func _report(who: String) -> Dictionary:
	return await _act(who, "report")


func _soldier(who: String):
	return main.net_match.soldiers.get(_ids.get(who, -1)) if main.net_match != null else null


func _sk():
	return main.skirmish


## Puts two soldiers face to face `distance` metres apart in an open lane, through
## the authority (as a respawn: everyone sees it), and waits out spawn protection.
func _duel(a_who: String, b_who: String, distance := 10.0) -> void:
	var a = _soldier(a_who) if a_who != "Host" else main.player
	var b = _soldier(b_who) if b_who != "Host" else main.player
	# Everyone else stands well clear first, facing away. Otherwise the last duel's
	# player can still stand where this one puts A: the two overlap, physics pushes them
	# apart at random, and its body can block A's shots (an intermittent failure: A
	# "can't" kill B, or a stray kill).
	var aside := 0
	for s in main.net_match.soldiers.values():
		if s == a or s == b or not is_instance_valid(s):
			continue
		main.authority.respawn(s, Transform3D(Basis.from_euler(Vector3(0, PI * 0.5, 0)), Vector3(14 + 3 * aside, 0, -14)))
		aside += 1
	main.authority.respawn(a, Transform3D(Basis.from_euler(Vector3(0, 0, 0)), Vector3(-3, 0, 22)))
	main.authority.respawn(b, Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-3, 0, 22 - distance)))
	await _wait(main.LAN_SPAWN_PROTECTION + 0.5)


func _hits_on(victim: String, attacker: String) -> Array:
	var v: int = 1 if victim == "Host" else _ids[victim]
	var a: int = 1 if attacker == "Host" else _ids[attacker]
	return _damage_log.filter(func(e: Array) -> bool: return e[0] == v and e[1] == a)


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
		var result := ProjectSettings.globalize_path("user://test_combat_result_%s.json" % who)
		DirAccess.remove_absolute(result)
		_results[who] = result
		_pids[who] = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
				"--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--result=" + result])
	var lobby = main.network.lobby
	if not _check(await _until(func() -> bool: return lobby.players().size() == 4, 60.0), "three client processes join: four players"):
		_end()
		return
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)

	await _team_match()
	await _free_for_all()
	await _leaving_mid_fight()
	_end()


func _start(settings: Dictionary) -> bool:
	var lobby = main.network.lobby
	_check(lobby.set_settings(settings) == "", "settings %s" % str(settings))
	_check(lobby.start_match() == "", "the host starts the match")
	var everyone_in := func() -> bool:
		return main.lan_match_running() and main.net_combat != null \
				and main.net_match._ready_peers.size() == lobby.players().size() - 1
	var ok := await _until(everyone_in, 20.0)
	_check(ok, "every client is in the match")
	main.authority.damage_applied.connect(func(victim: Node, amount: int, zone: String, _f: Vector3, attacker: Node, killed: bool) -> void:
		_damage_log.append([main.net_match._id_of(victim), main.net_match._id_of(attacker) if attacker != null else 0, amount, zone, killed]))
	# Shots go exactly where aimed, so hits can be checked (a test hook on the host).
	for id in main.net_match.soldiers:
		main.net_match.soldiers[id].weapon.spread_scale = 0.0
	await _wait(1.0)
	return ok


# --- Match 1: team deathmatch ------------------------------------------------------------

func _team_match() -> void:
	await _start({"mode": "tdm", "team_size": 2, "score_limit": 20, "time_limit": 300, "bots": "none"})
	var teams := {}
	for who in ["Host"] + CLIENTS:
		teams[who] = (main.player if who == "Host" else _soldier(who)).team
	# Roles from the real teams (they follow joining order): A shoots; E is a client on
	# the other team; F a client on A's team.
	var E := "B" if teams.B != teams.A else "C"
	var F := "Host"
	for who in ["B", "C"]:
		if teams[who] == teams.A:
			F = who
	_check(teams[E] != teams.A and teams[F] == teams.A and teams.values().count(teams.A) == 2,
			"2v2: A and %s against %s (%s)" % [F, E, str(teams)])
	var O := "C" if E == "B" else "B"  # a client watching: the kill feed and scores are everyone's

	# --- Hits and damage per weapon and zone.
	var a = _soldier("A")
	var b = _soldier(E)
	await _duel("A", E, 10.0)
	await _act("A", "aim", [_ids[E], "chest"])
	await _wait(0.4)
	var mag0: int = a.arsenal.mag()
	_damage_log.clear()
	await _act("A", "fire_once")
	await _wait(0.6)
	var hits := _hits_on(E, "A")
	var rifle: Dictionary = WeaponData.WEAPONS.rifle
	var dist: float = a.eye_position().distance_to(b.chest_position())
	var expected := int(round(WeaponData.damage_at(rifle, dist) * WeaponData.zone_mult(rifle, "body")))
	_check(hits.size() == 1, "A shoots B once: the host registers one hit (%d)" % hits.size())
	_check(hits.size() == 1 and absi(int(hits[0][2]) - expected) <= 1 and hits[0][3] == "body",
			"the rifle's body damage at %.0f m (%s, expected %d)" % [dist, str(hits), expected])
	_check(a.arsenal.mag() == mag0 - 1, "one round used on the host")
	var rb := await _report(E)
	var ra := await _report("A")
	_check(rb.health == b.health and b.health == 100 - (int(hits[0][2]) if hits.size() == 1 else 0), "B's own screen shows the host's health (%d)" % rb.health)
	_check(rb.damage_taken > 0, "and B sees the hit (damage direction and flash)")
	_check(ra.hits == 1, "A gets a hit marker")
	_check(ra.mag == a.arsenal.mag(), "A's ammunition matches the host's (%d)" % ra.mag)

	await _act("A", "aim", [_ids[E], "head"])
	await _wait(0.4)
	_damage_log.clear()
	b.health = 100
	await _act("A", "fire_once")
	await _wait(0.6)
	hits = _hits_on(E, "A")
	_check(hits.size() == 1 and hits[0][3] == "head" and int(hits[0][2]) > expected, "a headshot does more (%s)" % str(hits))

	await _act("A", "switch", [1])
	_check(await _until(func() -> bool: return a.arsenal.weapon_id() == "pistol" and not a.arsenal.is_switching(), 4.0), "A switches to the pistol")
	await _act("A", "aim", [_ids[E], "chest"])
	await _wait(0.4)
	_damage_log.clear()
	b.health = 100
	await _act("A", "fire_once")
	await _wait(0.6)
	hits = _hits_on(E, "A")
	var pistol: Dictionary = WeaponData.WEAPONS.pistol
	var p_expected := int(round(WeaponData.damage_at(pistol, a.eye_position().distance_to(b.chest_position())) * WeaponData.zone_mult(pistol, "body")))
	_check(hits.size() == 1 and absi(int(hits[0][2]) - p_expected) <= 1, "the pistol does the pistol's damage (%s, expected %d)" % [str(hits), p_expected])
	var rb2 := await _report(E)
	_check(rb2.puppets[_ids.A].weapon == "pistol", "others see A holding the pistol")
	await _act("A", "switch", [0])
	await _wait(1.0)

	# --- Reload.
	var r0: int = a.arsenal.reserve()
	a.arsenal.slots[0].mag = 4
	await _act("A", "reload")
	_check(await _until(func() -> bool: return a.arsenal.is_reloading(), 3.0), "A reloads on the host")
	await _wait(0.2)
	var rr := await _report("A")
	_check(rr.reloading, "and on A's screen")
	await _until(func() -> bool: return not a.arsenal.is_reloading(), 5.0)
	await _wait(0.5)
	rr = await _report("A")
	_check(a.arsenal.mag() == int(rifle.magazine) and a.arsenal.reserve() == r0 - (int(rifle.magazine) - 4) and rr.mag == a.arsenal.mag(),
			"the magazine is refilled from the reserve, on both (%d/%d)" % [rr.mag, rr.reserve])

	# --- Friendly fire: F (a client, or the host) shoots its teammate A.
	var f = main.player if F == "Host" else _soldier(F)
	await _duel(F, "A", 8.0)
	_damage_log.clear()
	a.health = 100
	var f_shots: int = f.arsenal.shots_fired
	if F == "Host":
		main.player.weapon.scripted = true
		main.player.look_at_point(a.chest_position())
		main.player.weapon.trigger_held = true
		await _wait(0.5)
		main.player.weapon.trigger_held = false
	else:
		await _act(F, "aim", [_ids.A, "chest"])
		await _wait(0.4)
		await _act(F, "fire", [0.5])
	await _wait(0.8)
	_check(_hits_on("A", F).is_empty() and a.health == 100, "teammates can't hurt each other (%s at A)" % F)
	_check(f.arsenal.shots_fired > f_shots, "though the shots were fired")
	if F != "Host":
		await _act(F, "stop_aim")

	# --- A kill, its attribution and team score; death, respawn; firing while dead.
	await _duel("A", E, 10.0)
	b.health = 100
	await _act("A", "aim", [_ids[E], "chest"])
	await _wait(0.4)
	var score0: int = _sk().team_score(teams.A)
	await _act("A", "fire", [2.0])
	_check(await _until(func() -> bool: return not b.alive, 4.0), "A kills B on the host")
	await _act("A", "fire", [0.0])
	await _act("A", "stop_aim")
	_check(_sk().stats[a].kills >= 1 and _sk().stats[b].deaths >= 1, "the kill is A's, the death B's")
	_check(_sk().team_score(teams.A) == score0 + 1, "A's team scores")
	var shots_dead: int = b.arsenal.shots_fired
	await _act(E, "fire", [1.0])
	await _wait(1.0)
	_check(b.arsenal.shots_fired == shots_dead, "B can't fire while dead")
	var dead_b := await _report(E)
	_check(not dead_b.alive and dead_b.health == 0, "B's own screen shows it dead")
	var rc := await _report(O)
	_check(rc.feed.any(func(l: String) -> bool: return l.begins_with("A  killed  " + E)), "%s's kill feed shows A killed %s (%s)" % [O, E, str(rc.feed)])
	_check(int(rc.view.team_scores.get(teams.A, 0)) == score0 + 1, "%s's scores show it" % O)
	var row_a: Array = rc.view.rows.filter(func(r: Dictionary) -> bool: return int(r.id) == _ids.A)
	_check(not row_a.is_empty() and int(row_a[0].kills) >= 1 and int(row_a[0].score) >= 100, "%s's scoreboard: A's kills and score" % O)
	_check(dead_b.view.killer == "A", "B's death screen names A")
	_check(await _until(func() -> bool: return b.alive, 6.0), "B respawns after the respawn time")
	await _wait(0.5)
	var alive_b := await _report(E)
	_check(alive_b.alive and alive_b.health == 100 and alive_b.mag == int(rifle.magazine), "with full health and a full magazine, on its own screen")
	var ra2 := await _report("A")
	_check(ra2.puppets[_ids[E]].pos.distance_to(b.global_position) < 0.5, "others see %s where it respawned" % E)

	# --- Spawn protection: shooting someone the moment they respawn does nothing.
	await _duel("A", E, 8.0)
	await _act("A", "aim", [_ids[E], "chest"])
	await _wait(0.3)
	# Only the target respawns (a respawn re-equips the weapon, which takes a moment).
	# Protection is lengthened for the check so the round trip can't eat the window.
	main.authority.spawn_protection = 2.0
	main.authority.respawn(b, b.global_transform)
	var protected0: int = main.authority.protected_hits
	await _act("A", "fire", [0.5])
	await _wait(0.6)
	await _act("A", "stop_aim")
	main.authority.spawn_protection = main.LAN_SPAWN_PROTECTION
	_check(main.authority.protected_hits > protected0 and b.health == 100,
			"just after respawning, a player can't be hurt for %.0f s (%d hits refused)" % [main.LAN_SPAWN_PROTECTION,
			main.authority.protected_hits - protected0])

	# --- Grenade: A drops one at its own feet with E 1.5 m in front (a thrown grenade
	# rolls a varying distance, so this keeps the check certain).
	await _duel("A", E, 1.5)
	b.health = 100
	var g0: int = _soldier("A").arsenal.grenades
	_damage_log.clear()
	var booms := [0]
	main.authority.exploded.connect(func(p: Vector3, _r: float, _a: Node) -> void:
		booms[0] += 1
		print("  info grenade exploded at %s; target at %s, thrower at %s" % [p, b.global_position, a.global_position]))
	a.health = 100
	await _act("A", "throw_at", [a.global_position.x, 0.0, a.global_position.z - 0.3])
	_check(await _until(func() -> bool: return _soldier("A").arsenal.grenades == g0 - 1, 2.0), "A throws a grenade: one used on the host")
	_check(await _until(func() -> bool: return booms[0] == 1, 5.0), "it explodes on the host")
	await _wait(0.5)
	var hit_b := _hits_on(E, "A")
	_check(hit_b.size() == 1 and hit_b[0][3] == "blast", "the blast hurts %s once (%s)" % [E, str(hit_b)])
	var rgc := await _report("A")
	var rgb := await _report(E)
	_check(rgc.grenades == g0 - 1, "A's screen shows one grenade fewer")
	_check(rgb.health == b.health, "%s's health matches the host's after the blast (%d)" % [E, rgb.health])

	# --- Bad, forged and repeated messages.
	b.health = 100
	await _duel("A", E, 10.0)
	await _act("A", "turn", [0.0, 1.2])  # at the sky: the flood hits nobody
	await _wait(0.3)
	var shots0: int = a.arsenal.shots_fired
	var t0 := Time.get_ticks_msec()
	await _act("A", "forge_fire", [1.0])
	await _wait(1.2)
	var seconds := (Time.get_ticks_msec() - t0) / 1000.0
	var fired: int = a.arsenal.shots_fired - shots0
	_check(fired <= ceili(float(rifle.fire_rate) * seconds) + 2, "a flood of trigger commands fires no faster than the rifle (%d shots in %.1f s)" % [fired, seconds])
	await _until(func() -> bool: return b.alive, 6.0)
	b.health = 100
	await _wait(0.3)
	var hb: int = b.health
	await _act("A", "forge_events", [_ids[E]])
	await _wait(0.6)
	var rfb := await _report(E)
	_check(b.health == hb and rfb.alive and rfb.health == hb, "a client can't send damage or kills, to the host or to others")
	var dup0: int = rfb.combat.duplicate_events_ignored
	main.player.health = 100
	b.health = 100
	await _wait(0.3)
	var eid: int = main.net_combat._event_id
	main.net_combat._damage.rpc_id(_ids[E], eid, _ids[E], 1, 50, 50, "body", Vector3.ZERO, false)
	await _wait(0.5)
	var rdb := await _report(E)
	_check(rdb.combat.duplicate_events_ignored == dup0 + 1 and rdb.health == b.health, "a repeated damage message is ignored")

	# --- Lag compensation, measured: B strafes, A tracks what it sees and fires.
	var rates := {}
	for comp in [false, true]:
		main.net_combat.lag_compensation = comp
		await _duel("A", E, 14.0)
		await _act("A", "aim", [_ids[E], "chest"])
		var log0 := _damage_log.size()
		var keep_alive := func(victim: Node, _a: int, _z: String, _f: Vector3, _at: Node, _k: bool) -> void:
			if victim == b:
				b.health = 100
		main.authority.damage_applied.connect(keep_alive)
		await _act(E, "strafe", [4.0])
		var s0: int = a.arsenal.shots_fired
		for i in 12:
			await _act("A", "fire_once")
			await _wait(0.25)
		main.authority.damage_applied.disconnect(keep_alive)
		var n: int = a.arsenal.shots_fired - s0
		var landed := _damage_log.slice(log0).filter(func(e: Array) -> bool: return e[0] == _ids[E] and e[1] == _ids.A).size()
		rates[comp] = [landed, n]
		await _act("A", "stop_aim")
		await _wait(1.0)
	print("  info lag compensation: off %d/%d hits on a strafing player, on %d/%d (average rewind %.0f ms)" % [
			rates[false][0], rates[false][1], rates[true][0], rates[true][1], main.net_combat.stats().average_rewind * 1000.0])
	_check(rates[true][0] >= rates[false][0] and rates[true][0] >= int(rates[true][1] * 0.6),
			"with lag compensation, shots at what the client saw hit (%d of %d)" % rates[true])
	main.net_combat.lag_compensation = true

	# --- Measurements.
	var hs: Dictionary = main.net_combat.stats()
	var ms: Dictionary = main.net_match.stats()
	var cs: Dictionary = (await _report("A")).combat
	print("  info host: %.1f snapshots/s to 3 clients (%.0f B/s), combat events %.1f/s (%.0f B/s), shot events %.1f/s (%.0f B/s)" % [
			ms.snapshots_per_second, ms.snapshot_bytes_per_second, hs.events_per_second, hs.event_bytes_per_second,
			hs.shot_events_per_second, hs.shot_bytes_per_second])
	print("  info client A: shot confirmation %.0f ms (median) after the predicted shot (%d samples), %d events, %d repeats ignored" % [
			cs.shot_latency * 1000.0, cs.shot_latency_samples, cs.events_received, cs.duplicate_events_ignored])
	_check(cs.shot_latency_samples > 5 and cs.shot_latency < 0.15, "the host confirms shots within 150 ms on this machine")

	# --- The score limit ends the match.
	_sk().settings.score_limit = _sk().team_score(teams.A) + 1
	await _duel("A", E, 10.0)
	b.health = 30
	await _act("A", "aim", [_ids[E], "chest"])
	await _wait(0.3)
	await _act("A", "fire", [1.5])
	_check(await _until(func() -> bool: return _sk().over, 5.0), "reaching the score limit ends the match on the host")
	_check(_sk().result.reason == "score" and _sk().result.winner_team == teams.A, "A's team wins")
	for who in CLIENTS:
		var r := await _report(who)
		var won: bool = teams[who] == teams.A
		_check(r.view.over and r.end_screen and r.view.result.player_won == won,
				"%s sees the end screen: %s" % [who, "victory" if won else "defeat"])
		_check(r.lan_matches == 1 and r.matches == 1 and int(r.progress.get("xp_gained", 0)) > 0,
				"%s's own profile records the LAN match (%d XP)" % [who, int(r.progress.get("xp_gained", 0))])
	_check(main.profile.lan_matches == 1, "so does the host's")
	for who in CLIENTS:
		await _act(who, "back_to_menu")


# --- Match 2: free-for-all, ended by the clock --------------------------------------------

func _free_for_all() -> void:
	await _start({"mode": "ffa", "score_limit": 10, "time_limit": 300, "bots": "none"})
	var all_teams := (["Host"] + CLIENTS).map(func(w: String) -> int: return (main.player if w == "Host" else _soldier(w)).team)
	_check(all_teams.size() == 4 and all_teams.all(func(t: int) -> bool: return all_teams.count(t) == 1), "everyone is on their own (%s)" % str(all_teams))
	var a = _soldier("A")
	var c = _soldier("C")
	await _duel("C", "A", 10.0)
	await _act("C", "aim", [_ids.A, "chest"])
	await _wait(0.3)
	await _act("C", "fire", [2.5])
	_check(await _until(func() -> bool: return not a.alive, 4.0), "C kills A")
	await _act("C", "stop_aim")
	_check(_sk().team_score(c.team) == 1 and _sk().stats[c].kills == 1, "C scores alone")
	var rb := await _report("B")
	var lead: Array = rb.view.rows.filter(func(r: Dictionary) -> bool: return int(r.id) == _ids.C)
	_check(not lead.is_empty() and int(lead[0].kills) == 1, "B's scoreboard shows C's kill")
	var t_before: float = rb.view.time_left
	_sk().time_left = 3.0
	await _wait(1.5)
	var rt := await _report("B")
	_check(rt.view.time_left < 3.0 and rt.view.time_left > 0.5, "clients' clocks follow the host's (%.1f s left)" % rt.view.time_left)
	_check(await _until(func() -> bool: return _sk().over, 5.0), "the match ends when the time runs out")
	_check(_sk().result.reason == "time" and _sk().result.winner_name == "C", "C wins on kills")
	var rc := await _report("C")
	_check(rc.view.over and rc.view.result.player_won and rc.end_screen, "C sees victory")
	var ra := await _report("A")
	_check(ra.view.over and not ra.view.result.player_won, "A sees defeat")
	print("  info free-for-all clock before the test: %.0f s" % t_before)
	for who in CLIENTS:
		await _act(who, "back_to_menu")


# --- Match 3: leaving mid-fight -----------------------------------------------------------------

func _leaving_mid_fight() -> void:
	await _start({"mode": "tdm", "team_size": 2, "score_limit": 20, "time_limit": 300, "bots": "none"})
	await _duel("A", "B", 10.0)
	await _act("A", "aim", [_ids.B, "chest"])
	await _act("A", "fire", [3.0])
	await _wait(0.5)
	var c_id: int = _ids.C
	ctl.act.rpc_id(c_id, "quit", [])
	_check(await _until(func() -> bool: return not main.net_match.soldiers.has(c_id), 10.0), "C leaves mid-fight: removed on the host")
	_check(_sk().humans.size() == 3 and not _sk().over, "the match goes on")
	var rb := await _report("B")
	_check(not rb.puppets.has(c_id), "and C is gone from B's screen")
	main.network.leave()
	for who in ["A", "B", "C"]:
		_check(await _until(func() -> bool: return not OS.is_process_running(_pids[who]), 20.0), "%s's process exits" % who)
	for who in ["A", "B"]:
		var text := FileAccess.get_file_as_string(_results[who])
		var r = JSON.parse_string(text) if text != "" else null
		_check(r is Dictionary and r.ended_reason == "The host closed the game." and not r.client_match and r.mode == "range"
				and r.authority, "%s: the host closing mid-fight ends the match cleanly, back to single player" % who)


func _end() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	print("")
	if _failed:
		print("LAN COMBAT TEST FAILED")
		quit(1)
	else:
		print("lan combat test passed: %d checks" % _count)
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
