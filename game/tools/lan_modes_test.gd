## Phase 13's maps and modes over LAN, across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_modes_test.gd
## This process is the host (the real game) and starts one client process
## (lan_sync_client.gd, the real game). Two matches:
## 1. Domination on the Industrial District with a 3 s countdown and bots: the client
##    loads the host's map; fire is held on both during the countdown, then allowed;
##    the host's captures, capture progress and contested zones reach the client's
##    match view and HUD (chips and the capture banner); the points match the host's;
##    a client can't announce zones itself; the host ends the match at the score
##    limit and the client's result and profile name the map and the mode.
## 2. Team deathmatch on the Woodland Outpost: the client loads it, no zones.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const Domination := preload("res://scripts/domination.gd")

const PORT := 28051

var main
var ctl
var _failed := false
var _count := 0
var _pid := -1
var _result := ""
var _client_id := 0


func _initialize() -> void:
	LanLobby.countdown = 3  # a short "get ready" before the first match
	Settings.file = "user://test_modes_host_settings.cfg"
	Profile.file = "user://test_modes_host_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(300.0).timeout.connect(func() -> void:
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


func _act(action: String, args := []) -> Dictionary:
	if ctl.reports.has(_client_id):
		ctl.reports[_client_id].erase("state")
	ctl.act.rpc_id(_client_id, action, args)
	await _until(func() -> bool: return ctl.reports.has(_client_id) and ctl.reports[_client_id].has("state"), 10.0)
	return ctl.reports[_client_id].get("state", {}) if ctl.reports.has(_client_id) else {}


func _report() -> Dictionary:
	return await _act("report")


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
	_result = ProjectSettings.globalize_path("user://test_modes_result_A.json")
	DirAccess.remove_absolute(_result)
	_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
			"--iron-line-discovery-port=%d" % (PORT + 1), "--name=A", "--result=" + _result])
	var lobby = main.network.lobby
	if not _check(await _until(func() -> bool: return lobby.players().size() == 2, 60.0), "a client process joins"):
		_end()
		return
	for p in lobby.players():
		if String(p.name) == "A":
			_client_id = int(p.id)
	await _domination()
	LanLobby.countdown = 0
	await _woodland_deathmatch()
	_end()


func _start(settings: Dictionary) -> bool:
	var lobby = main.network.lobby
	var why: String = lobby.set_settings(settings)
	_check(why == "", "the host chooses %s on %s %s" % [settings.get("mode", ""), settings.get("map", ""), why])
	_check(lobby.start_match() == "", "the host starts the match")
	var everyone_in := func() -> bool:
		return main.lan_match_running() and main.net_combat != null and main.net_match._ready_peers.size() == 1
	var ok := await _until(everyone_in, 20.0)
	_check(ok, "the client is in the match")
	return ok


func _domination() -> void:
	if not await _start({"mode": "dom", "map": "industrial", "team_size": 3, "score_limit": 100, "time_limit": 600, "bots": "fill", "difficulty": "easy",
			"weather": "light_rain"}):
		return
	var sk = main.skirmish
	var r := await _report()
	_check(r.get("map", "") == "industrial" and main.level.map_id == "industrial", "the client loads the host's map (%s)" % r.get("map", ""))
	# Phase 23: the host's weather, and the same interactive objects, on both.
	_check(main.weather == "light_rain" and String(r.get("weather", "")) == "light_rain", "both have the host's weather (%s)" % r.get("weather", ""))
	var env: Array = r.get("env", [])
	_check(env.size() == main.level.interactive.objects.size() and env.size() > 0, "the client built the same interactive objects (%d)" % env.size())
	var glass: int = main.level.interactive.ids_of("glass")[2]
	var lamp: int = main.level.interactive.ids_of("lamp")[0]
	main.level.interactive.hit(glass)
	main.level.interactive.hit(lamp)
	var env_ok := func() -> bool:
		var e: Array = (await _report()).get("env", [])
		return e.size() > lamp and int(e[glass]) == 1 and int(e[lamp]) == 1
	var synced := false
	for i in 20:
		if await env_ok.call():
			synced = true
			break
		await _wait(0.25)
	_check(synced, "a window and a lamp the host breaks break on the client too")
	var other: Array = (await _report()).get("env", [])
	_check(other.size() > 0 and int(other[main.level.interactive.ids_of("glass")[0]]) == 0, "and nothing else changes")
	_check(sk.countdown_left > 0.5 and not main.authority.combat_enabled, "the host holds fire during the countdown")
	_check(not bool(r.get("combat_enabled", true)) and float(r.get("view", {}).get("countdown", 0.0)) > 0.0,
			"so does the client (%.1f s left)" % float(r.get("view", {}).get("countdown", 0.0)))
	_check(String(r.get("countdown_text", "")) in ["1", "2", "3"], "the client's HUD counts down (%s)" % r.get("countdown_text", ""))
	var client = main.net_match.soldiers.get(_client_id)
	var shots0: int = client.arsenal.shots_fired
	await _act("fire", [0.6])
	await _wait(0.8)
	_check(client.arsenal.shots_fired == shots0, "the client's shots are refused during the countdown")
	_check(await _until(func() -> bool: return main.authority.combat_enabled, 5.0), "the host's match starts after the countdown")
	await _wait(0.4)
	r = await _report()
	_check(bool(r.get("combat_enabled", false)) and float(r.view.countdown) == 0.0, "the client's too")
	# The zones: freeze the bots, so only the two players count.
	for b in sk.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.global_position = Vector3(0, -50, 0)  # (out of every zone)
	_check(r.view.zones.size() == 3 and r.view.zones.map(func(z: Array) -> String: return String(z[0])) == ["A", "B", "C"], "the client knows zones A, B and C")
	var host_p = main.player
	var host_team := int(host_p.team)
	main.authority.respawn(host_p, Transform3D(Basis.IDENTITY, main.level.zones["A"]))
	await _wait(Domination.CAPTURE_TIME * 0.5)
	r = await _report()
	var a_value := float(r.view.zones[0][2])
	_check(absf(a_value - float(sk.zones[0].value)) < 0.2 and absf(a_value) > 0.3, "capture progress reaches the client (%.2f, host %.2f)" % [a_value, sk.zones[0].value])
	await _until(func() -> bool: return int(sk.zones[0].owner) == host_team, Domination.CAPTURE_TIME)
	await _wait(0.5)
	r = await _report()
	_check(int(sk.zones[0].owner) == host_team and int(r.view.zones[0][1]) == host_team, "the host captures A; the client sees it")
	var seen: String = r.get("chips", {}).get("A", {}).get("owner_seen", "")
	_check(seen == ("ally" if int(client.team) == host_team else "enemy"), "the client's HUD colours A by its own side (%s)" % seen)
	_check(String(r.get("banner", "")).contains("CAPTURED A"), "the client's HUD announces it (%s)" % r.get("banner", ""))
	# Contested: both players in zone B.
	main.authority.respawn(host_p, Transform3D(Basis.IDENTITY, main.level.zones["B"] + Vector3(1.5, 0, 0)))
	main.authority.respawn(client, Transform3D(Basis.IDENTITY, main.level.zones["B"] - Vector3(1.5, 0, 0)))
	await _wait(1.0)
	r = await _report()
	_check(bool(sk.zones[1].contested) == (int(client.team) != host_team), "zone B is contested on the host when the teams differ")
	_check(bool(r.view.zones[1][3]) == bool(sk.zones[1].contested), "the client shows the same")
	# Points: the client's scores follow the host's.
	await _wait(Domination.POINT_INTERVAL * 2.0 + 0.5)
	r = await _report()
	var ts: Dictionary = r.view.team_scores
	var host_pts: int = sk.team_score(host_team)
	_check(host_pts >= 2 and absi(int(ts.get(host_team, ts.get(str(host_team), -1))) - host_pts) <= 1, "the client's points follow the host's (%s vs %d)" % [str(ts), host_pts])
	# A client can't announce zones.
	var before: Array = sk.zones.map(func(z: Dictionary) -> int: return int(z.owner))
	await _act("forge_zones")
	await _wait(0.5)
	_check(sk.zones.map(func(z: Dictionary) -> int: return int(z.owner)) == before, "a client's forged zone messages change nothing on the host")
	# The end: points to the limit.
	sk.dom.points[host_team] = 99
	_check(await _until(func() -> bool: return sk.over, Domination.POINT_INTERVAL + 2.0), "the host ends the match at the score limit")
	await _wait(1.5)
	r = await _report()
	_check(r.view.over and int(r.view.result.winner_team) == host_team and r.view.mode == "dom", "the client gets the result: Domination, the host's team wins")
	var won := int(client.team) == host_team
	_check(r.get("last_match", {}).get("map", "") == "industrial" and r.last_match.mode == "dom" and r.last_match.result == ("win" if won else "loss"),
			"the client's profile records the map, the mode and its result (%s)" % str(r.get("last_match", {})))
	await _act("back_to_menu")
	await _wait(1.0)


func _woodland_deathmatch() -> void:
	await _wait(0.5)
	if not await _start({"mode": "tdm", "map": "woodland", "team_size": 2, "score_limit": 20, "time_limit": 300, "bots": "fill", "difficulty": "easy"}):
		return
	await _wait(1.0)
	var r := await _report()
	_check(r.get("map", "") == "woodland", "the client loads the Woodland Outpost")
	_check(r.view.mode == "tdm" and r.view.zones.is_empty() and r.get("chips", {}).is_empty(), "team deathmatch: no zones on the client")
	_check(bool(r.get("combat_enabled", false)), "no countdown when the host has none")
	main.skirmish._end("score")
	await _wait(1.0)
	await _act("back_to_menu")


func _end() -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		ctl.act.rpc_id(_client_id, "quit", [])
		await _wait(1.0)
		if OS.is_process_running(_pid):
			OS.kill(_pid)
	print("")
	if _failed:
		print("LAN MODES TEST FAILED")
		quit(1)
	else:
		print("lan modes test passed: %d checks" % _count)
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
