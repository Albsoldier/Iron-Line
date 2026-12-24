## Bots in LAN matches across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_bots_test.gd
## This process is the host (the real game) and starts two client processes
## (lan_sync_client.gd, the real game). Three matches:
## 1. Team deathmatch 3v3 with bots filling the places, on Hard: spawning, ids, teams,
##    no AI on clients, movement against the host's own history, bots finding and
##    shooting a human, a human killing a bot, bots fighting bots, a bot's grenade,
##    death and respawn, the scoreboard, repeated spawns, clients forging bot messages.
## 2. Free-for-all with bots on Easy: everyone on their own team, the difficulty, a
##    client leaving while the bots keep going.
## 3. No bots: players only; then the host closes the game mid-match.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const BotScript := preload("res://scripts/bot.gd")

const PORT := 28001
const CLIENTS := ["A", "B"]

var main
var ctl
var _failed := false
var _count := 0
var _pids := {}
var _results := {}
var _ids := {}
var _damage_log: Array = []  # [victim id, attacker id, amount, killed]


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_bots_host_settings.cfg"
	Profile.file = "user://test_bots_host_profile.json"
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


func _sk():
	return main.skirmish


func _bot_ids() -> Array:
	return main.net_match.soldiers.keys().filter(func(id: int) -> bool: return id < 0)


func _puppet_matches(p: Dictionary, id: int) -> bool:
	return p.bot and p.team == _soldier(id).team and p.name == _soldier(id).bot_name


func _soldier(id: int):
	return main.net_match.soldiers.get(id)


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
		var result := ProjectSettings.globalize_path("user://test_bots_result_%s.json" % who)
		DirAccess.remove_absolute(result)
		_results[who] = result
		_pids[who] = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
				"--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--result=" + result])
	var lobby = main.network.lobby
	if not _check(await _until(func() -> bool: return lobby.players().size() == 3, 60.0), "two client processes join: three players"):
		_end()
		return
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)

	await _team_match_with_bots()
	await _free_for_all_with_bots()
	await _no_bots_then_host_leaves()
	_end()


func _start(settings: Dictionary) -> bool:
	var lobby = main.network.lobby
	var why: String = lobby.set_settings(settings)
	_check(why == "", "settings %s %s" % [str(settings), why])
	_check(lobby.start_match() == "", "the host starts the match")
	var everyone_in := func() -> bool:
		return main.lan_match_running() and main.net_combat != null \
				and main.net_match._ready_peers.size() == lobby.players().size() - 1
	var ok := await _until(everyone_in, 20.0)
	_check(ok, "every client is in the match")
	_damage_log.clear()
	main.authority.damage_applied.connect(func(victim: Node, amount: int, _z: String, _f: Vector3, attacker: Node, killed: bool) -> void:
		if main.net_match == null:
			return  # the match is over
		_damage_log.append([main.net_match._id_of(victim), main.net_match._id_of(attacker) if attacker != null else 0, amount, killed]))
	await _wait(1.0)
	return ok


func _end_match() -> void:
	_sk()._end("score")
	await _wait(1.0)
	for who in _ids:
		if who != "Host" and OS.is_process_running(_pids.get(who, -1)):
			await _act(who, "back_to_menu")
	await _wait(0.5)


# --- Match 1 ----------------------------------------------------------------------

func _team_match_with_bots() -> void:
	await _start({"mode": "tdm", "team_size": 3, "score_limit": 50, "time_limit": 300, "difficulty": "hard", "bots": "fill"})
	var sk = _sk()
	var bot_ids := _bot_ids()
	var human_teams := {}
	for p in main.network.lobby.players():
		human_teams[int(p.id)] = int(p.team)
	var expected: Array = main.network.lobby.bot_plan(main.network.lobby.settings(), main.network.lobby.players())
	_check(sk.bots.size() == 3 and expected.size() == 3, "3v3 with three players: three bots fill the places (%d)" % sk.bots.size())
	var bot_teams: Array = sk.bots.map(func(b) -> int: return b.team)
	bot_teams.sort()
	expected.sort()
	_check(bot_teams == expected, "on the teams with places free (%s)" % str(bot_teams))
	for team in [0, 1]:
		_check(sk.soldiers.filter(func(s) -> bool: return s.team == team).size() == 3, "team %d has three soldiers" % team)
	bot_ids.sort()
	_check(bot_ids == [-3, -2, -1], "bots get match ids -1, -2, -3, never a peer's (%s)" % str(bot_ids))
	var names: Array = sk.bots.map(func(b) -> String: return b.bot_name)
	_check(names.size() == 3 and names.all(func(n: String) -> bool: return names.count(n) == 1), "with different names (%s)" % str(names))
	_check(sk.bots.all(func(b) -> bool: return b.skill == BotSkill.get_skill("hard")), "on the lobby's difficulty (Hard)")
	_check(main.net_match.soldiers.size() == 6, "the host has six soldiers: three players, three bots")

	for who in CLIENTS:
		var r := await _act(who, "count_ai")
		var bots_seen: Array = r.puppets.keys().filter(func(id: int) -> bool: return id < 0)
		bots_seen.sort()
		_check(bots_seen == [-3, -2, -1] and r.puppets.size() == 5, "%s sees the three bots and the other two players" % who)
		_check(bots_seen.all(func(id: int) -> bool: return _puppet_matches(r.puppets[id], id)),
				"%s: bots marked as bots, with the host's names and teams" % who)
		_check(r.ai_nodes == 0, "%s runs no bot AI at all (%d bots here)" % [who, r.ai_nodes])
		var rows: Array = r.view.rows
		_check(rows.size() == 6 and rows.filter(func(row: Dictionary) -> bool: return row.bot).size() == 3,
				"%s's scoreboard lists the bots, marked (%d rows)" % [who, rows.size()])

	# Movement: what A shows of each bot matches where the host had it a moment ago.
	var moved := {}
	for id in bot_ids:
		moved[id] = _soldier(id).global_position
	await _act("A", "watch", [bot_ids[0], 3.0])
	await _wait(3.0)
	var ra := await _report("A")
	var worst := 0.0
	for id in bot_ids:
		var shown: Vector3 = ra.puppets[id].pos
		var best := INF
		for rec in main.net_combat._history.get(_soldier(id), []):
			best = minf(best, (rec[1] as Vector3).distance_to(shown))
		worst = maxf(worst, best)
	_check(worst < 0.3, "A shows every bot where the host had it a moment before (worst %.2f m)" % worst)
	var travelled := bot_ids.map(func(id: int) -> float: return _soldier(id).global_position.distance_to(moved[id]))
	_check(travelled.any(func(d: float) -> bool: return d > 1.0), "the bots move on the host (%s m)" % str(travelled))
	var w: Dictionary = ra.watch[bot_ids[0]]
	_check(int(w.frames) > 60 and float(w.p95) < 6.0, "smoothly on A's screen (95%% within %.1f m/s)" % float(w.p95))

	# A bot finds and shoots a human (bot against human).
	var a = main.net_match.soldiers[_ids.A]
	var enemy_bot = sk.bots.filter(func(b) -> bool: return b.team != a.team)[0]
	var eid: int = main.net_match._id_of(enemy_bot)
	# Everyone else stands well clear first, facing away (as lan_combat_test's duels).
	# Otherwise a frozen bot, the host's player or B can stand between the two, and the
	# bot's shots hit them instead of A (its line of sight looks only for walls): an
	# intermittent "the bot never hits A".
	var aside := 0
	for s in main.net_match.soldiers.values():
		if s == a or s == enemy_bot or not is_instance_valid(s):
			continue
		main.authority.respawn(s, Transform3D(Basis.from_euler(Vector3(0, PI * 0.5, 0)), Vector3(14 + 3 * aside, 0, -14)))
		aside += 1
	for b in sk.bots:
		if b != enemy_bot:
			b.process_mode = Node.PROCESS_MODE_DISABLED  # the others wait
	main.player.process_mode = Node.PROCESS_MODE_DISABLED
	main.authority.respawn(a, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 22)))
	main.authority.respawn(enemy_bot, Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-3, 0, 10)))
	await _wait(main.LAN_SPAWN_PROTECTION + 0.2)
	var keep_alive := func(victim: Node, _amt: int, _z: String, _f: Vector3, _at: Node, _k: bool) -> void:
		if victim == a:
			a.health = 100
	main.authority.damage_applied.connect(keep_alive)
	# What the bot does meanwhile (printed if it never hits A, to find out why).
	var trace := []
	var shots0: int = enemy_bot.shots_fired
	var sampler := func() -> void:
		if trace.size() < 40 and Engine.get_process_frames() % 15 == 0:
			trace.append("%s/%s/%s" % [enemy_bot.brain.state_name(), "A" if enemy_bot.brain.target == a else str(enemy_bot.brain.target),
					str(enemy_bot.global_position.snapped(Vector3.ONE * 0.1))])
	process_frame.connect(sampler)
	var ticks0 := Engine.get_physics_frames()
	var hit_a: bool = await _until(func() -> bool: return _damage_log.any(func(e: Array) -> bool: return e[0] == _ids.A and e[1] == eid), 8.0)
	process_frame.disconnect(sampler)
	print("  info game time while waiting: %.1f s" % ((Engine.get_physics_frames() - ticks0) / 60.0))
	if not hit_a:
		print("  info the bot (%s, %s, mag %d, alive %s, health %d) fired %d shots; A at %s (alive %s); states: %s" % [
				enemy_bot.bot_name, enemy_bot.arsenal.weapon_id(), int(enemy_bot.arsenal.slots[enemy_bot.arsenal.current].mag),
				str(enemy_bot.alive), int(enemy_bot.health), enemy_bot.shots_fired - shots0, str(a.global_position.snapped(Vector3.ONE * 0.1)),
				str(a.alive), ", ".join(trace)])
	_check(hit_a, "a Hard bot spots A and shoots it, through the host's authority")
	enemy_bot.process_mode = Node.PROCESS_MODE_DISABLED  # it stops (and stands still for the next part)
	main.authority.damage_applied.disconnect(keep_alive)
	a.health = 100
	var ra2 := await _report("A")
	_check(ra2.damage_taken > 0, "A's screen shows the hits")

	# A kills that bot (human against bot); it dies and respawns everywhere.
	await _act("B", "watch", [eid, 7.0])
	# A frozen node is out of the physics world (it couldn't be hit), so the bot stays
	# live but nearly blind: it doesn't fight back while A shoots it.
	var blind: Dictionary = enemy_bot.skill.duplicate()
	blind.sight_range = 0.5
	enemy_bot.skill = blind
	enemy_bot.process_mode = Node.PROCESS_MODE_INHERIT
	main.authority.respawn(a, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 22)))
	main.authority.respawn(enemy_bot, Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-3, 0, 12)))
	await _wait(main.LAN_SPAWN_PROTECTION + 0.2)
	a.weapon.spread_scale = 0.0
	await _act("A", "aim", [eid, "chest"])
	await _wait(0.4)
	var shots_a: int = a.arsenal.shots_fired
	await _act("A", "fire", [2.5])
	var killed_it := await _until(func() -> bool: return not enemy_bot.alive, 5.0)
	_check(killed_it, "A kills the bot")
	await _act("A", "stop_aim")
	_check(_damage_log.any(func(e: Array) -> bool: return e[0] == eid and e[1] == _ids.A and e[3]), "the kill is A's")
	_check(sk.stats[a].kills >= 1 and sk.stats[enemy_bot].deaths >= 1, "the scores count it")
	enemy_bot.skill = BotSkill.get_skill("hard")
	_check(await _until(func() -> bool: return enemy_bot.alive, 6.0), "the bot respawns on the host")
	await _wait(0.8)
	var rb := await _report("B")
	_check(rb.watch[eid].get("died", false) and rb.watch[eid].get("revived", false), "B saw the bot die and come back")
	_check(rb.feed.any(func(l: String) -> bool: return l.begins_with("A  killed  " + enemy_bot.bot_name)), "B's kill feed: A killed %s" % enemy_bot.bot_name)
	var row: Array = rb.view.rows.filter(func(r: Dictionary) -> bool: return int(r.id) == eid)
	_check(not row.is_empty() and int(row[0].deaths) >= 1 and row[0].bot, "B's scoreboard shows the bot's death")

	# A bot throws a grenade: clients see it and its explosion; the host applies the damage.
	var projectiles0: int = (await _report("B")).projectiles
	var booms := [0]
	main.authority.exploded.connect(func(_p: Vector3, _r: float, by: Node) -> void:
		if by == enemy_bot:
			booms[0] += 1)
	await _wait(main.LAN_SPAWN_PROTECTION)
	main.authority.respawn(enemy_bot, Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-3, 0, 12)))
	await _wait(0.2)
	_check(enemy_bot.throw_grenade_at(a.global_position), "the bot throws a grenade at A (on the host)")
	_check(await _until(func() -> bool: return booms[0] == 1, 5.0), "it explodes on the host")
	var rb2 := await _report("B")
	_check(rb2.projectiles > projectiles0, "B was shown the bot's grenade")

	# Bots against bots.
	for b in sk.bots:
		b.process_mode = Node.PROCESS_MODE_INHERIT
	var b_ally = sk.bots.filter(func(b) -> bool: return b.team == a.team)[0]
	main.authority.respawn(b_ally, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 22)))
	main.authority.respawn(enemy_bot, Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-3, 0, 10)))
	main.authority.respawn(a, Transform3D(Basis.IDENTITY, Vector3(25, 0, -25)))
	var fought := await _until(func() -> bool: return _damage_log.any(func(e: Array) -> bool: return e[0] < 0 and e[1] < 0), 25.0)
	if not fought:
		for bot in sk.bots:
			print("  info bot %s team %d alive %s at %s state %s target %s skill sight %.0f" % [bot.bot_name, bot.team, bot.alive,
					bot.global_position, bot.brain.state_name(), bot.brain.target.display_name() if bot.brain.target != null else "-",
					float(bot.skill.sight_range)])
	_check(fought, "bots fight bots")
	main.player.process_mode = Node.PROCESS_MODE_INHERIT

	# Repeated spawns and forged messages about bots.
	var entries := []
	for id in main.net_match.soldiers:
		entries.append(main.net_match._spawn_entry(id))
	main.net_match._spawn_all.rpc_id(_ids.A, entries)
	await _wait(0.5)
	var rdup := await _report("A")
	_check(rdup.puppets.size() == 5 and rdup.duplicates >= 5, "sending everyone again creates no duplicate bots")
	var watched = _soldier(bot_ids[1])
	for b in sk.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED  # no fighting while this is checked
	if not watched.alive:
		main.authority.respawn(watched, Transform3D(Basis.IDENTITY, Vector3(20, 0, -20)))
	watched.health = 100
	await _wait(0.3)
	var pos0: Vector3 = watched.global_position
	await _act("A", "impersonate", [_ids.B])  # forged host messages, as in the sync test
	var nm_a = null
	main.net_combat._damage.rpc_id(_ids.B, main.net_combat._event_id, bot_ids[1], 0, 1, 0, "body", Vector3.ZERO, true)  # a repeat
	ctl.act.rpc_id(_ids.A, "forge_events", [bot_ids[1]])
	await _wait(0.8)
	_check(watched.global_position.distance_to(pos0) < 0.01 and watched.alive and watched.health == 100,
			"clients can't move, hurt or kill a bot on the host")
	var rb3 := await _report("B")
	_check(rb3.puppets[bot_ids[1]].alive, "or on another client")
	for b in sk.bots:
		b.process_mode = Node.PROCESS_MODE_INHERIT

	# Performance with this match running.
	var t0 := Time.get_ticks_usec()
	var calls0 := BotScript.think_calls
	var usec0 := BotScript.think_usec
	await _wait(3.0)
	var seconds := (Time.get_ticks_usec() - t0) / 1000000.0
	var ms: Dictionary = main.net_match.stats()
	print("  info 3 players + 3 bots: bot decisions %.0f/s taking %.2f ms per second of play; host physics %.2f ms/frame; %.1f snapshots/s per client, %.0f B/s per client" % [
			(BotScript.think_calls - calls0) / seconds, (BotScript.think_usec - usec0) / 1000.0 / seconds,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, ms.snapshots_per_second / 2.0,
			ms.snapshot_bytes_per_second / 2.0])
	await _end_match()


# --- Match 2 ----------------------------------------------------------------------

func _free_for_all_with_bots() -> void:
	await _start({"mode": "ffa", "ffa_bots": 3, "score_limit": 10, "time_limit": 300, "difficulty": "easy", "bots": "fill"})
	var sk = _sk()
	var teams: Array = sk.soldiers.map(func(s) -> int: return s.team)
	_check(sk.bots.size() == 3 and teams.size() == 6 and teams.all(func(t: int) -> bool: return teams.count(t) == 1),
			"free-for-all: three players and three bots, each on their own (%s)" % str(teams))
	_check(sk.bots.all(func(b) -> bool: return b.skill == BotSkill.get_skill("easy")), "the bots are on Easy")
	var ra := await _report("A")
	_check(ra.view.mode == "ffa" and ra.puppets.keys().filter(func(id: int) -> bool: return id < 0).size() == 3, "A sees the free-for-all and its bots")

	# B leaves while the bots are fighting: its soldier goes, the bots carry on.
	await _wait(3.0)
	var b_id: int = _ids.B
	var calls0 := BotScript.think_calls
	ctl.act.rpc_id(b_id, "quit", [])
	_check(await _until(func() -> bool: return not main.net_match.soldiers.has(b_id), 10.0), "B leaves: removed on the host")
	_check(sk.bots.all(func(b) -> bool: return b.brain.target == null or is_instance_valid(b.brain.target)),
			"no bot is left aiming at someone who left")
	await _wait(2.0)
	_check(BotScript.think_calls > calls0 + 20 and sk.bots.size() == 3, "the bots keep thinking (no replacement for B)")
	var ra2 := await _report("A")
	_check(not ra2.puppets.has(b_id) and ra2.view.rows.size() == 5, "A's screen and scoreboard drop B")
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.B), 10.0), "B's process exits")
	_ids.erase("B")
	await _end_match()


# --- Match 3 ----------------------------------------------------------------------

func _no_bots_then_host_leaves() -> void:
	await _start({"mode": "tdm", "team_size": 2, "score_limit": 20, "time_limit": 300, "bots": "none"})
	_check(_sk().bots.is_empty() and _bot_ids().is_empty(), "with bots off, the match has none")
	var ra := await _report("A")
	_check(ra.puppets.keys().filter(func(id: int) -> bool: return id < 0).is_empty() and ra.puppets.size() == 1,
			"and A sees only the host")
	main.network.leave()
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.A), 20.0), "the host closes the game: A's process exits")
	var text := FileAccess.get_file_as_string(_results.A)
	var r = JSON.parse_string(text) if text != "" else null
	_check(r is Dictionary and r.ended_reason == "The host closed the game." and not r.client_match and r.mode == "range",
			"A goes back to single player cleanly")


func _end() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	print("")
	if _failed:
		print("LAN BOTS TEST FAILED")
		quit(1)
	else:
		print("lan bots test passed: %d checks" % _count)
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
