## LAN performance under simulated network conditions (not run in CI; a few minutes):
##   godot --headless --path game --script res://tools/lan_net_bench.gd
## For each condition, this process hosts the real game; three client processes
## (lan_sync_client.gd) join through tools/udp_netem.py, a UDP relay that adds
## latency, packet loss or an outage. 4 players + 4 bots, team deathmatch, 10 s of
## play with everyone strafing and the bots fighting. Measured: match startup, host
## and client CPU, host upload and client upload per client, the interpolation delay,
## how smoothly and how accurately a client shows a bot, the client's own prediction
## corrections, and the time for the result to reach a client. The outage conditions
## check that a client rides out a 2 or 3 s interruption and that a 12 s one ends
## cleanly.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Ctl := preload("res://tools/lan_sync_ctl.gd")

const HOST_PORT := 28401
const CONDITIONS := [
	{"label": "normal LAN (relay, no delay)", "delay": 0.0, "loss": 0.0},
	{"label": "+50 ms round trip", "delay": 25.0, "loss": 0.0},
	{"label": "+100 ms round trip", "delay": 50.0, "loss": 0.0},
	{"label": "3% packet loss", "delay": 0.0, "loss": 0.03},
	{"label": "+100 ms and 3% loss", "delay": 50.0, "loss": 0.03},
	{"label": "2 s outage", "delay": 0.0, "loss": 0.0, "outage": 2.0},
	{"label": "3 s outage", "delay": 0.0, "loss": 0.0, "outage": 3.0},
	{"label": "12 s outage (beyond the 10 s timeout)", "delay": 0.0, "loss": 0.0, "outage": 12.0},
]
const CLIENTS := 3
const SECONDS := 10.0

var main
var ctl
var _pids: Array = []
var _results: Array = []
var _netem := -1
var _ids := {}
var _lines: Array = []


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_netbench_host_settings.cfg"
	Profile.file = "user://test_netbench_host_profile.json"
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


static func _cpu_seconds(pid: int) -> float:
	var out := []
	if OS.execute("cat", ["/proc/%d/stat" % pid], out) != 0 or out.is_empty():
		return 0.0
	var fields := String(out[0]).get_slice(")", 1).strip_edges().split(" ")
	return (int(fields[11]) + int(fields[12])) / 100.0


func _report(who: String, action := "report", args := []) -> Dictionary:
	var id: int = _ids[who]
	if ctl.reports.has(id):
		ctl.reports[id].erase("state")
	ctl.act.rpc_id(id, action, args)
	await _until(func() -> bool: return ctl.reports.has(id) and ctl.reports[id].has("state"), 10.0)
	return ctl.reports[id].get("state", {}) if ctl.reports.has(id) else {}


func _run() -> void:
	print("condition                            | startup | host CPU | client CPU | host up KB/s per client | client up KB/s | interp. delay | bot shown: p95 m/s, worst error | own corrections/s, max m | result reaches a client")
	var port := HOST_PORT
	var only := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = int(a.get_slice("=", 1))  # one condition, by its index
	for i in CONDITIONS.size():
		if only < 0 or only == i:
			await _bench(CONDITIONS[i], port)
		port += 20
	print("")
	for l in _lines:
		print(l)
	quit(0)


func _bench(c: Dictionary, port: int) -> void:
	var relay := port + 10
	var outage_file := ProjectSettings.globalize_path("user://test_netbench_outage")
	DirAccess.remove_absolute(outage_file)
	_netem = OS.create_process("python3", [ProjectSettings.globalize_path("res://tools/udp_netem.py"), "--listen=%d" % relay,
			"--target=%d" % port, "--delay-ms=%s" % c.delay, "--loss=%s" % c.loss, "--outage-file=" + outage_file])
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	ctl = Ctl.new()
	main.add_child(ctl)
	await _wait(0.3)
	main.profile.name = "Host"
	main.open_lan()
	main.network.game_port = port
	main.network.discovery_port = port + 1
	main.lan_menu.host_game()
	_pids.clear()
	_results.clear()
	for i in CLIENTS:
		var result := ProjectSettings.globalize_path("user://test_netbench_result_%d.json" % i)
		DirAccess.remove_absolute(result)
		_results.append(result)
		# Clients join the relay's port, never the host's directly.
		_pids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"--script", "res://tools/lan_sync_client.gd", "--", "--iron-line-port=%d" % relay,
				"--iron-line-discovery-port=%d" % (port + 2), "--name=P%d" % i, "--result=" + result]))
	var lobby = main.network.lobby
	if not await _until(func() -> bool: return lobby.players().size() == CLIENTS + 1, 60.0):
		_lines.append("%s: clients couldn't join (%d)" % [c.label, lobby.players().size()])
		await _cleanup()
		return
	_ids.clear()
	for p in lobby.players():
		_ids[String(p.name)] = int(p.id)
	lobby.set_settings({"mode": "tdm", "team_size": 4, "score_limit": 50, "time_limit": 600, "difficulty": "normal", "bots": "fill"})
	var t_start := Time.get_ticks_msec()
	lobby.start_match()
	await _until(func() -> bool: return main.lan_match_running() and main.net_match != null \
			and main.net_match._ready_peers.size() == CLIENTS, 30.0)
	var startup := Time.get_ticks_msec() - t_start
	await _wait(1.5)
	var bot_id: int = main.net_match.soldiers.keys().filter(func(id: int) -> bool: return id < 0)[0]
	for i in CLIENTS:
		ctl.act.rpc_id(_ids["P%d" % i], "strafe", [SECONDS + 4.0])
	ctl.act.rpc_id(_ids.P0, "watch", [bot_id, SECONDS])
	var r0 := await _report("P0")
	var cpu_h0 := _cpu_seconds(OS.get_process_id())
	var cpu_c0 := _pids.map(func(pid: int) -> float: return _cpu_seconds(pid))
	var t0 := Time.get_ticks_usec()
	var bytes0: int = main.net_match.snapshot_bytes + main.net_combat.event_bytes + main.net_combat.shot_bytes
	if c.has("outage"):
		await _wait(3.0)
		var f := FileAccess.open(outage_file, FileAccess.WRITE)
		f.store_string("x")
		f = null
		await _wait(float(c.outage))
		DirAccess.remove_absolute(outage_file)
		await _wait(maxf(SECONDS - 3.0 - float(c.outage), 2.0))
	else:
		await _wait(SECONDS)
	var seconds := (Time.get_ticks_usec() - t0) / 1000000.0
	var host_cpu := (_cpu_seconds(OS.get_process_id()) - cpu_h0) / seconds * 100.0
	var client_cpu := 0.0
	var alive_clients := 0
	for i in _pids.size():
		if OS.is_process_running(_pids[i]):
			client_cpu += (_cpu_seconds(_pids[i]) - float(cpu_c0[i])) / seconds * 100.0
			alive_clients += 1
	client_cpu /= maxf(alive_clients, 1)
	if c.has("outage") and float(c.outage) > 9.0:
		# Beyond ENet's timeout: the clients must have gone back cleanly.
		var ended := []
		for i in _results.size():
			var text := FileAccess.get_file_as_string(_results[i])
			var res = JSON.parse_string(text) if text != "" else null
			ended.append(String(res.get("ended_reason", "?")) if res is Dictionary else "still running")
		var left: int = main.net_match.soldiers.keys().filter(func(id: int) -> bool: return id > 1).size() if main.net_match != null else -1
		_lines.append("%s: clients ended with %s; host has %d client soldiers left; host still hosting: %s" % [c.label, str(ended), left, main.network.is_online()])
		print("%-36s | %5d ms | %6.0f%% | (clients disconnected after the timeout) " % [c.label, startup, host_cpu])
		await _cleanup()
		return
	var bytes: int = main.net_match.snapshot_bytes + main.net_combat.event_bytes + main.net_combat.shot_bytes
	var host_up := (bytes - bytes0) / seconds / CLIENTS / 1024.0
	var r := await _report("P0")
	var st: Dictionary = r.get("stats", {})
	var st0: Dictionary = r0.get("stats", {})
	var client_up := (float(st.get("command_bytes_per_second", 0.0)))  / 1024.0
	var shown: Vector3 = r.get("puppets", {}).get(bot_id, {}).get("pos", Vector3.ZERO)
	var best := INF
	for rec in main.net_combat._history.get(main.net_match.soldiers.get(bot_id), []):
		best = minf(best, (rec[1] as Vector3).distance_to(shown))
	var w: Dictionary = r.get("watch", {}).get(bot_id, {})
	var corr_rate := (float(st.get("corrections", 0)) - float(st0.get("corrections", 0))) / seconds
	var all_in: bool = alive_clients == CLIENTS and main.net_match._ready_peers.size() == CLIENTS
	# The result.
	main.skirmish._end("score")
	var t_end := Time.get_ticks_msec()
	var result_ms := -1
	while Time.get_ticks_msec() - t_end < 10000:
		var rr := await _report("P0")
		if rr.get("results", {}).get("open", false) and rr.get("progress", {}).has("xp_gained"):
			result_ms = Time.get_ticks_msec() - t_end
			break
	var note := ""
	if c.has("outage"):
		note = "  [all %d clients still in after the outage: %s]" % [CLIENTS, all_in]
	print("%-36s | %5d ms | %6.0f%% | %8.0f%% | %23.1f | %14.2f | %10.0f ms | %4.1f, %.2f m | %10.2f, %.2f | %d ms%s" % [c.label, startup,
			host_cpu, client_cpu, host_up, client_up, float(st.get("interpolation_delay", 0.0)) * 1000.0,
			float(w.get("p95", 0.0)), best, corr_rate, float(st.get("max_error", 0.0)), result_ms, note])
	await _cleanup()


func _cleanup() -> void:
	if main.network != null and main.network.is_online():
		main.network.leave()
	await _until(func() -> bool: return _pids.all(func(pid: int) -> bool: return not OS.is_process_running(pid)), 20.0)
	for pid in _pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	OS.kill(_netem)
	main.queue_free()
	await process_frame
	await process_frame
