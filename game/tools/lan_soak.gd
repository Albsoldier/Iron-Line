## LAN soak (Phase 14): continuous LAN play in real time, not in CI:
##   godot --headless --path game --script res://tools/lan_soak.gd -- --minutes=20
## This process hosts the real game; two client processes (lan_sync_client.gd, the
## real game) join. It plays back-to-back 5-minute matches with bots filling 5v5,
## rotating maps and modes (Domination on the Industrial District, team deathmatch on
## the Woodland Outpost, Domination on the Compound, ...), the clients strafing and
## firing now and then, for the given number of minutes. Every minute it records the
## host's memory, objects and nodes, the players connected, and the snapshot rate; after
## each match, that both clients got the result. Reports disconnects and growth.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")

const PORT := 28151
const PLAN := [["industrial", "dom"], ["woodland", "tdm"], ["compound", "dom"], ["industrial", "tdm"], ["woodland", "dom"], ["compound", "tdm"]]

var minutes := 20.0
var main
var ctl
var _pids := {}
var _ids := {}
var _disconnects := 0  # (counted in a lambda: needs to be a member, not a local)
var _problems: Array = []


func _initialize() -> void:
	LanLobby.countdown = 0
	Settings.file = "user://lan_soak_host_settings.cfg"
	Profile.file = "user://lan_soak_host_profile.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--minutes="):
			minutes = float(a.get_slice("=", 1))
	_run.call_deferred()


func _until(cond: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


func _act(who: String, action: String, args := []) -> Dictionary:
	var id: int = _ids[who]
	if ctl.reports.has(id):
		ctl.reports[id].erase("state")
	ctl.act.rpc_id(id, action, args)
	await _until(func() -> bool: return ctl.reports.has(id) and ctl.reports[id].has("state"), 10.0)
	return ctl.reports[id].get("state", {}) if ctl.reports.has(id) else {}


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	await _until(func() -> bool: return false, 0.2)
	main.profile.name = "Host"
	main.open_lan()
	main.network.game_port = PORT
	main.network.discovery_port = PORT + 1
	main.lan_menu.host_game()
	for who in ["A", "B"]:
		_pids[who] = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % PORT,
				"--iron-line-discovery-port=%d" % (PORT + 1), "--name=" + who, "--max-seconds=%d" % int(minutes * 60 + 600)])
	var lobby = main.network.lobby
	if not await _until(func() -> bool: return lobby.players().size() == 3, 60.0):
		print("the clients didn't join")
		_finish()
		return
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)
	main.network.peer_left.connect(func(_id: int) -> void: _disconnects += 1)
	print("minute | match | map        | mode | players | host static MB | objects | nodes | snapshots/s | match time left")
	var start := Time.get_ticks_msec()
	var minute := 0
	var match_no := 0
	var first := {}
	var last := {}
	while (Time.get_ticks_msec() - start) / 60000.0 < minutes:
		var plan: Array = PLAN[match_no % PLAN.size()]
		match_no += 1
		var why: String = lobby.set_settings({"mode": plan[1], "map": plan[0], "team_size": 5, "bots": "fill", "difficulty": "hard",
				"score_limit": 200 if plan[1] == "dom" else 50, "time_limit": 300})
		if why != "" or lobby.start_match() != "":
			_problems.append("match %d didn't start: %s" % [match_no, why])
			break
		if not await _until(func() -> bool: return main.lan_match_running() and main.net_match != null and main.net_match._ready_peers.size() == 2, 30.0):
			_problems.append("match %d: the clients didn't load" % match_no)
			break
		for who in ["A", "B"]:
			_act(who, "strafe", [600.0])
		var sent0: int = main.net_match.snapshots_sent if "snapshots_sent" in main.net_match else 0
		var t0 := Time.get_ticks_msec()
		while main.lan_match_running() and main.skirmish != null and not main.skirmish.over:
			await _until(func() -> bool: return false, 1.0)
			if (Time.get_ticks_msec() - start) / 60000.0 >= minute + 1:
				minute += 1
				var sent: int = main.net_match.snapshots_sent if "snapshots_sent" in main.net_match else 0
				var rate := (sent - sent0) / maxf((Time.get_ticks_msec() - t0) / 1000.0, 0.001)
				var m := {"static": Performance.get_monitor(Performance.MEMORY_STATIC), "objects": Performance.get_monitor(Performance.OBJECT_COUNT),
						"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT)}
				if first.is_empty():
					first = m
				last = m
				print("%6d | %5d | %-10s | %-4s | %7d | %14.1f | %7d | %5d | %11.1f | %.0f s" % [minute, match_no, plan[0], plan[1], lobby.players().size(),
						m.static / 1048576.0, int(m.objects), int(m.nodes), rate, main.skirmish.settings.time_limit - main.skirmish.elapsed])
				if lobby.players().size() != 3:
					_problems.append("minute %d: %d players in the lobby" % [minute, lobby.players().size()])
			if (Time.get_ticks_msec() - start) / 60000.0 >= minutes:
				break
		if main.skirmish != null and not main.skirmish.over:
			main.skirmish._end("time")  # (the soak's time is up)
		await _until(func() -> bool: return false, 2.0)
		for who in ["A", "B"]:
			var r := await _act(who, "report")
			if not bool(r.get("view", {}).get("over", false)):
				_problems.append("match %d: %s didn't get the result" % [match_no, who])
			await _act(who, "back_to_menu")
		await _until(func() -> bool: return not main.lan_match_running(), 10.0)
		await _until(func() -> bool: return false, 1.0)
	print("")
	print("%d matches in %.1f minutes; disconnects %d; host static memory %+.1f MB, objects %+d, nodes %+d (first minute to last)" % [match_no,
			(Time.get_ticks_msec() - start) / 60000.0, _disconnects, (last.get("static", 0.0) - first.get("static", 0.0)) / 1048576.0,
			int(last.get("objects", 0) - first.get("objects", 0)), int(last.get("nodes", 0) - first.get("nodes", 0))])
	print("problems: %s" % ("none" if _problems.is_empty() else "; ".join(_problems)))
	_finish()


func _finish() -> void:
	for who in _pids:
		if OS.is_process_running(_pids[who]):
			OS.kill(_pids[who])
	quit(0)
