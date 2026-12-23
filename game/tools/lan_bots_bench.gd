## Performance of LAN matches with bots (not run in CI; it takes a few minutes):
##   godot --headless --path game --script res://tools/lan_bots_bench.gd
## For each configuration, this process hosts the real game and starts client
## processes (lan_sync_client.gd), plays 10 seconds with everyone strafing and the
## bots fighting, and measures the host's CPU, physics time per frame, bot decision
## time, snapshots and bandwidth per client, and a client's interpolation. Then the
## host ends the match and it measures the match end: the host's work, its save and
## results screen, the size of the result sent, and how soon a client shows it.
## `-- --map=industrial` plays another map (Phase 13); `-- --mode=dom` plays the team
## configurations as Domination.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")
const BotScript := preload("res://scripts/bot.gd")

const PORT := 28101
const CONFIGS := [
	{"label": "2 players, no bots", "clients": 1, "settings": {"mode": "tdm", "team_size": 2, "bots": "none"}},
	{"label": "2 players + 4 bots", "clients": 1, "settings": {"mode": "tdm", "team_size": 3}},
	{"label": "2 players + 8 bots", "clients": 1, "settings": {"mode": "tdm", "team_size": 5}},
	{"label": "4 players + 6 bots", "clients": 3, "settings": {"mode": "tdm", "team_size": 5}},
	{"label": "5 players + 7 bots (most a match allows: 12)", "clients": 4, "settings": {"mode": "ffa", "ffa_bots": 7, "score_limit": 25}},
]
const SECONDS := 10.0

var main
var ctl
var _pids: Array = []
var _ids := {}
var _end_lines: Array = []


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_bench_host_settings.cfg"
	Profile.file = "user://test_bench_host_profile.json"
	_run.call_deferred()


func _until(cond: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


## This process's CPU time so far (seconds), from Linux's /proc (0 elsewhere).
func _cpu_seconds() -> float:
	# /proc files report a size of 0, so read it with cat.
	var out := []
	if OS.execute("cat", ["/proc/%d/stat" % OS.get_process_id()], out) != 0 or out.is_empty():
		return 0.0
	var stat := String(out[0])
	var fields := stat.get_slice(")", 1).strip_edges().split(" ")
	return (int(fields[11]) + int(fields[12])) / 100.0  # utime + stime, in clock ticks


## `--clients-environment=classic` runs the clients with the classic look (so the
## host's own cost can be measured on one machine, without the clients loading the
## high-detail assets at the same time).
func _client_args() -> Array:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clients-environment="):
			return ["--iron-line-environment=" + a.get_slice("=", 1)]
	return []


func _run() -> void:
	print("configuration                                | host CPU | physics ms/frame | bot AI ms/s | snapshots/s per client | KB/s per client | client delay | client p95 m/s")
	var port := PORT
	for cfg in CONFIGS:
		await _bench(cfg, port)
		port += 10
	print("")
	print("match end                                    | host end ms | host save ms | host screen ms | result KB per client | client shows it | client save ms | client screen ms")
	for l in _end_lines:
		print(l)
	quit(0)


func _bench(cfg: Dictionary, port: int) -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	await _until(func() -> bool: return false, 0.2)
	main.profile.name = "Host"
	main.open_lan()
	main.network.game_port = port
	main.network.discovery_port = port + 1
	main.lan_menu.host_game()
	_pids.clear()
	for i in int(cfg.clients):
		_pids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % port,
				"--iron-line-discovery-port=%d" % (port + 1), "--name=P%d" % i] + _client_args()))
	var lobby = main.network.lobby
	await _until(func() -> bool: return lobby.players().size() == int(cfg.clients) + 1, 60.0)
	_ids.clear()
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)
	var s: Dictionary = cfg.settings.duplicate()
	s.merge({"time_limit": 600, "difficulty": "normal", "bots": "fill"})
	if s.mode == "tdm":
		s.score_limit = 50
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			s.map = a.get_slice("=", 1)
		elif a == "--mode=dom" and s.mode == "tdm":
			s.mode = "dom"
			s.score_limit = 200
	lobby.set_settings(s)
	lobby.start_match()
	await _until(func() -> bool: return main.lan_match_running() and main.net_match != null \
			and main.net_match._ready_peers.size() == int(cfg.clients), 30.0)
	await _until(func() -> bool: return false, 2.0)
	# Watch a bot, or with none the other player.
	var others: Array = main.net_match.soldiers.keys().filter(func(id: int) -> bool: return id < 0)
	if others.is_empty():
		others = main.net_match.soldiers.keys().filter(func(id: int) -> bool: return id != 1 and id != _ids.P0)
	if others.is_empty():
		others = [1]
	var bot_id: int = others[0]
	for name in _ids:
		if name != "Host":
			ctl.act.rpc_id(_ids[name], "strafe", [SECONDS + 2.0])
	ctl.act.rpc_id(_ids.P0, "watch", [bot_id, SECONDS])
	var cpu0 := _cpu_seconds()
	var t0 := Time.get_ticks_usec()
	var ai0 := BotScript.think_usec
	var snaps0: int = main.net_match.snapshots_sent
	var bytes0: int = main.net_match.snapshot_bytes + main.net_combat.event_bytes + main.net_combat.shot_bytes
	var physics := []
	var tick := func() -> void: physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	physics_frame.connect(tick)
	await _until(func() -> bool: return false, SECONDS)
	physics_frame.disconnect(tick)
	var seconds := (Time.get_ticks_usec() - t0) / 1000000.0
	var clients := float(cfg.clients)
	var cpu: float = (_cpu_seconds() - cpu0) / seconds * 100.0
	var ai: float = (BotScript.think_usec - ai0) / 1000.0 / seconds
	var snaps: float = (main.net_match.snapshots_sent - snaps0) / seconds / clients
	var bytes: int = main.net_match.snapshot_bytes + main.net_combat.event_bytes + main.net_combat.shot_bytes
	var kbs: float = (bytes - bytes0) / seconds / clients / 1024.0
	physics.sort()
	var phys_avg := 0.0
	for x in physics:
		phys_avg += x
	phys_avg /= maxf(physics.size(), 1)
	ctl.reports.erase(_ids.P0)
	ctl.act.rpc_id(_ids.P0, "report", [])
	await _until(func() -> bool: return ctl.reports.has(_ids.P0) and ctl.reports[_ids.P0].has("state"), 10.0)
	var r: Dictionary = ctl.reports.get(_ids.P0, {}).get("state", {})
	var delay: float = r.get("stats", {}).get("interpolation_delay", 0.0)
	var p95: float = r.get("watch", {}).get(bot_id, {}).get("p95", 0.0)
	print("%-44s | %6.0f%% | avg %.2f, p95 %.2f | %10.2f | %22.1f | %15.1f | %9.0f ms | %.1f" % [cfg.label, cpu, phys_avg,
			physics[int(physics.size() * 0.95)] if not physics.is_empty() else 0.0, ai, snaps, kbs, delay * 1000.0, p95])
	# The match end.
	var nc = main.net_combat
	var e0 := Time.get_ticks_usec()
	main.skirmish._end("score")
	var host_end_ms := (Time.get_ticks_usec() - e0) / 1000.0
	var result_kb := var_to_bytes(nc._last_result).size() / 1024.0
	var shown_at := Time.get_ticks_msec()
	var rc := {}
	while Time.get_ticks_msec() - shown_at < 10000:
		ctl.reports.erase(_ids.P0)
		ctl.act.rpc_id(_ids.P0, "report", [])
		await _until(func() -> bool: return ctl.reports.has(_ids.P0) and ctl.reports[_ids.P0].has("state"), 10.0)
		rc = ctl.reports.get(_ids.P0, {}).get("state", {})
		if rc.get("results", {}).get("open", false) and rc.get("progress", {}).has("xp_gained"):
			break
	var client_ms := Time.get_ticks_msec() - shown_at
	_end_lines.append("%-44s | %11.2f | %12.2f | %14.2f | %20.2f | %11d ms | %14.2f | %16.2f" % [cfg.label, host_end_ms,
			main.last_save_msec, main.hud.results.last_build_msec, result_kb, client_ms,
			float(rc.get("results", {}).get("save_ms", 0.0)), float(rc.get("results", {}).get("build_ms", 0.0))])
	main.network.leave()
	await _until(func() -> bool: return _pids.all(func(pid: int) -> bool: return not OS.is_process_running(pid)), 20.0)
	for pid in _pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	main.queue_free()
	await process_frame
	await process_frame
