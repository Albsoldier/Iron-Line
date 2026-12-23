## LAN stability across separate Godot processes, run in CI:
##   godot --headless --path game --script res://tools/lan_stability_test.gd
## This process is the host (the real game) and starts client processes
## (lan_sync_client.gd, the real game) as it needs them:
## 1. Lobby: the lobby fills (4 players); a fifth computer is refused, "full"; a
##    player leaves the lobby; no duplicate players.
## 2. Match 1 (bots fill): a client's game is killed (closed unexpectedly): the host
##    notices within ENet's timeout and removes it; the bots, the scores and the other
##    client carry on; the match ends normally; no duplicate bots.
## 3. Match 2: a client leaves at the very moment the match ends: no error, the
##    result is recorded once, the lobby goes on.
## 4. Match 3: a slow-loading client (3 s) joins the running match late, sees
##    everyone; a client that never finishes loading is removed by the host after the
##    load timeout with a message; another is killed while loading. No orphaned
##    soldiers; the match carries on.
## 5. Match 4: consecutive matches with bots keep clean ids, one result each; then the
##    host leaves mid-match and the client goes back to single player.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const NetMatch := preload("res://scripts/net_match.gd")

const PORT := 28301

var main
var ctl
var _failed := false
var _count := 0
var _pids := {}
var _results := {}
var _ids := {}


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_stab_host_settings.cfg"
	Profile.file = "user://test_stab_host_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(400.0).timeout.connect(func() -> void:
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


func _spawn(who: String, extra := []) -> void:
	var result := ProjectSettings.globalize_path("user://test_stab_result_%s.json" % who)
	DirAccess.remove_absolute(result)
	_results[who] = result
	_pids[who] = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
			"--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--result=" + result, "--max-seconds=380"] + extra)


func _result_of(who: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(_results.get(who, ""))
	var r = JSON.parse_string(text) if text != "" else null
	return r if r is Dictionary else {}


func _act(who: String, action: String, args := []) -> Dictionary:
	var id: int = _ids[who]
	if ctl.reports.has(id):
		ctl.reports[id].erase("state")
	ctl.act.rpc_id(id, action, args)
	await _until(func() -> bool: return ctl.reports.has(id) and ctl.reports[id].has("state"), 10.0)
	return ctl.reports[id].get("state", {}) if ctl.reports.has(id) else {}


func _report(who: String) -> Dictionary:
	return await _act(who, "report")


func _lobby():
	return main.network.lobby


func _names() -> Array:
	return _lobby().players().map(func(p: Dictionary) -> String: return String(p.name))


func _refresh_ids() -> void:
	_ids.clear()
	for p in _lobby().players():
		_ids[String(p.name)] = int(p.id)


func _soldier_ids() -> Array:
	var ids: Array = main.net_match.soldiers.keys()
	ids.sort()
	return ids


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
	main.network.max_players = 4
	_check(main.lan_menu.host_game() == "", "the real game hosts, for up to 4 players")
	await _lobby_capacity()
	await _client_crashes_mid_match()
	await _leave_as_match_ends()
	await _slow_and_stuck_loading()
	await _consecutive_then_host_leaves()
	_end()


# --- 1. Lobby ---------------------------------------------------------------------

func _lobby_capacity() -> void:
	for who in ["A", "B", "C"]:
		_spawn(who)
	_check(await _until(func() -> bool: return _lobby().players().size() == 4, 60.0), "three client processes join: the lobby is full (4)")
	_refresh_ids()
	_spawn("D")
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.D), 30.0), "a fifth computer is turned away")
	var rd := _result_of("D")
	_check(String(rd.get("ended_reason", "")).contains("full"), "with a clear message (%s)" % rd.get("ended_reason", ""))
	_check(_lobby().players().size() == 4 and _names().count("D") == 0, "the lobby still has its four players (%s)" % str(_names()))
	# C leaves the lobby.
	ctl.act.rpc_id(_ids.C, "quit", [])
	_check(await _until(func() -> bool: return _lobby().players().size() == 3, 10.0), "C leaves the lobby: three players")
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.C), 10.0), "C's game goes back and exits")
	var ra := await _report("A")
	_check(ra.get("lobby_players", []).size() == 3 and not "C" in ra.lobby_players, "A's lobby shows it too (%s)" % str(ra.get("lobby_players")))
	var names := _names()
	_check(names.size() == names.duplicate().filter(func(n: String) -> bool: return names.count(n) == 1).size(), "no duplicate players")
	_refresh_ids()


func _start(settings: Dictionary, wait_for: int) -> bool:
	var why: String = _lobby().set_settings(settings)
	_check(why == "", "settings %s %s" % [str(settings), why])
	_check(_lobby().start_match() == "", "the host starts the match")
	var ok := await _until(func() -> bool:
		return main.lan_match_running() and main.net_combat != null and not main.skirmish.over \
				and main.net_match._ready_peers.size() >= wait_for, 20.0)
	_check(ok, "the clients are in the match (%d ready)" % (main.net_match._ready_peers.size() if main.net_match != null else -1))
	await _wait(1.5)
	return ok


func _end_and_back(clients: Array) -> void:
	main.skirmish._end("score")
	await _wait(1.0)
	for who in clients:
		if OS.is_process_running(_pids.get(who, -1)):
			await _act(who, "press", ["Return to lobby"])
	main.back_to_menu()
	await _wait(0.5)


# --- 2. A client's game is killed mid-match ----------------------------------------

func _client_crashes_mid_match() -> void:
	await _start({"mode": "tdm", "team_size": 3, "score_limit": 30, "time_limit": 300, "difficulty": "normal", "bots": "fill"}, 2)
	var sk = main.skirmish
	var bots_before: int = sk.bots.size()
	_check(_soldier_ids().size() == 6 and _soldier_ids().filter(func(i: int) -> bool: return i < 0) == [-3, -2, -1],
			"three players and three bots (%s)" % str(_soldier_ids()))
	var b_id: int = _ids.B
	var t0 := Time.get_ticks_msec()
	OS.kill(_pids.B)  # the game closes without a goodbye
	var gone := await _until(func() -> bool: return not main.net_match.soldiers.has(b_id), 25.0)
	var seconds := (Time.get_ticks_msec() - t0) / 1000.0
	# ENet gives up 6 to 10 s after the oldest unanswered packet: about 10 to 15 s after
	# a crash (a normal close is noticed at once: see section 5).
	_check(gone and seconds < 20.0, "the host notices the crashed game and removes it (%.1f s; ENet: 6 to 10 s)" % seconds)
	_check(_lobby().players().size() == 2, "and it leaves the lobby")
	_check(sk.bots.size() == bots_before and _soldier_ids().filter(func(i: int) -> bool: return i < 0).size() == 3,
			"no bot added or duplicated (%s)" % str(_soldier_ids()))
	var ra := await _report("A")
	_check(not ra.puppets.has(b_id) and ra.view.rows.size() == 5, "A's screen and scoreboard drop B (%d rows)" % ra.view.rows.size())
	_check(main.lan_match_running() and not sk.over, "the match carries on")
	_ids.erase("B")
	await _end_and_back(["A"])
	ra = await _report("A")
	_check(ra.in_lobby and ra.matches == 1, "the match ends normally; A records it (%d)" % ra.matches)


# --- 3. Leaving at the moment the match ends ---------------------------------------

func _leave_as_match_ends() -> void:
	_spawn("E")
	_check(await _until(func() -> bool: return _lobby().players().size() == 3, 30.0), "E joins the lobby")
	_refresh_ids()
	await _start({"mode": "ffa", "ffa_bots": 3, "score_limit": 25, "time_limit": 300, "difficulty": "easy", "bots": "fill"}, 2)
	var host_matches: int = main.profile.matches
	ctl.act.rpc_id(_ids.E, "quit", [])
	main.skirmish._end("score")  # the same moment
	await _wait(1.5)
	_check(main.profile.matches == host_matches + 1, "the host records the match once")
	var ra := await _report("A")
	_check(ra.results.open and ra.matches == 2, "A gets the result (%d matches)" % ra.matches)
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.E), 10.0) and _lobby().players().size() == 2,
			"E is gone from the lobby (%s)" % str(_names()))
	await _act("A", "press", ["Return to lobby"])
	main.back_to_menu()
	await _wait(0.5)
	_ids.erase("E")


# --- 4. Slow and stuck loading ------------------------------------------------------

func _slow_and_stuck_loading() -> void:
	main.network.max_players = 5
	_lobby().lobby.max_players = 5  # the lobby keeps its own copy; ENet already allows one connection more
	_spawn("F", ["--load-delay=3"])
	_spawn("G", ["--load-delay=600"])
	_spawn("H", ["--load-delay=600"])
	_check(await _until(func() -> bool: return _lobby().players().size() == 5, 30.0), "F, G and H join (5 players)")
	_refresh_ids()
	NetMatch.load_timeout = 8.0
	var started := Time.get_ticks_msec()
	await _start({"mode": "tdm", "team_size": 5, "score_limit": 30, "time_limit": 300, "difficulty": "normal", "bots": "fill"}, 1)
	_check(_soldier_ids().size() == 10, "five players and five bots in the match (%d)" % _soldier_ids().size())
	OS.kill(_pids.H)  # closed while loading
	_check(await _until(func() -> bool: return main.net_match._ready_peers.has(_ids.F), 10.0), "F, slow to load, gets in late")
	var rf := await _report("F")
	_check(rf.get("puppets", {}).size() >= 8, "and sees the others (%d)" % rf.get("puppets", {}).size())
	_check(int(rf.get("duplicates", -1)) == 0, "with no duplicate spawns")
	_check(await _until(func() -> bool: return not main.net_match.soldiers.has(_ids.H), 12.0), "H, killed while loading, is removed")
	var g_gone := await _until(func() -> bool: return not main.net_match.soldiers.has(_ids.G), 12.0)
	var waited := (Time.get_ticks_msec() - started) / 1000.0
	_check(g_gone and main.net_match.load_dropped >= 1, "G, never loaded, is removed after the load timeout (%.0f s)" % waited)
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.G), 10.0), "G's game is told and goes back")
	var rg := _result_of("G")
	_check(String(rg.get("ended_reason", "")).contains("too long to load"), "with a clear message (%s)" % rg.get("ended_reason", ""))
	_check(await _until(func() -> bool: return _soldier_ids().filter(func(i: int) -> bool: return i > 0).size() == 3 and _lobby().players().size() == 3, 3.0),
			"no orphaned soldiers: host, A and F (%s)" % str(_soldier_ids()))
	var ra := await _report("A")
	_check(not ra.puppets.has(_ids.G) and not ra.puppets.has(_ids.H), "A doesn't show them either")
	_check(main.lan_match_running() and not main.skirmish.over, "the match carries on")
	NetMatch.load_timeout = 30.0
	_ids.erase("G")
	_ids.erase("H")
	await _end_and_back(["A", "F"])


# --- 5. Consecutive matches, then the host leaves -----------------------------------

func _consecutive_then_host_leaves() -> void:
	var ra0 := await _report("A")
	var ids := {}
	for i in 2:
		await _start({"mode": "tdm", "team_size": 4, "score_limit": 30, "time_limit": 300, "difficulty": "hard", "bots": "fill"}, 2)
		var bot_ids: Array = _soldier_ids().filter(func(x: int) -> bool: return x < 0)
		_check(bot_ids == [-5, -4, -3, -2, -1], "match %d: five bots, ids -1 to -5 (%s)" % [i + 1, str(bot_ids)])
		ids[main.skirmish.match_id] = true
		await _end_and_back(["A", "F"])
	var ra := await _report("A")
	_check(ids.size() == 2 and ra.matches == ra0.matches + 2, "two more matches, two ids, two records (%d)" % ra.matches)
	_check(_lobby().players().size() == 3, "the lobby is still together (%s)" % str(_names()))
	await _start({"mode": "tdm", "team_size": 2, "score_limit": 30, "time_limit": 300, "difficulty": "easy", "bots": "fill"}, 2)
	# F closes the game mid-match: the host hears it at once (no timeout), and F's
	# computer counts the match as abandoned.
	var f_id: int = _ids.F
	var t0 := Time.get_ticks_msec()
	ctl.act.rpc_id(f_id, "close_game", [])
	var quick := await _until(func() -> bool: return not main.net_match.soldiers.has(f_id), 5.0)
	_check(quick, "F closes the game: the host removes it at once (%.1f s, no timeout)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_check(await _until(func() -> bool: return not OS.is_process_running(_pids.F), 10.0), "F's game quits")
	var fp = JSON.parse_string(FileAccess.get_file_as_string("user://test_sync_F_profile.json"))
	_check(fp is Dictionary and int(fp.stats.get("abandoned", 0)) == 1, "F's computer saved the match as abandoned")
	_ids.erase("F")
	main.leave_lan_to_menu()
	for who in ["A"]:
		_check(await _until(func() -> bool: return not OS.is_process_running(_pids[who]), 20.0), "the host leaves: %s's game goes back" % who)
		var r := _result_of(who)
		_check(String(r.get("ended_reason", "")) == "The host closed the game." and r.get("mode", "") == "range" and not r.get("net_match", true),
				"%s is back in single player, nothing left over (%s)" % [who, r.get("ended_reason", "")])
	_check(not main.network.is_online() and main.net_match == null, "the host is offline, no match left running")


func _end() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	print("")
	if _failed:
		print("LAN STABILITY TEST FAILED")
		quit(1)
	else:
		print("lan stability test passed: %d checks" % _count)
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
