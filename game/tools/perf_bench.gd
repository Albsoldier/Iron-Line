## CPU and memory benchmark (Phase 14), headless, for before-and-after comparisons:
##   godot --headless --path game --fixed-fps 60 --script res://tools/perf_bench.gd
##   ... -- --seconds=20 --cycles=10
## 1. Each map, empty: the level alone (build and navigation bake time, then physics).
## 2. Each map and mode with the most bots single player allows (you + 9): the real
##    time each frame takes (all game logic: bots, physics, match rules, HUD), bot
##    decision time, frame time, nodes, objects, memory, and the match's load time.
## 3. Consecutive matches: plays N short matches on alternating maps and modes, going
##    back to the main menu after each, and records memory, objects, nodes and orphan
##    nodes at the menu every time: growth means something isn't released.
## The headless renderer draws nothing, so this measures the CPU side only (GPU numbers
## come from the in-game benchmark, benchmark.gd). Writes nothing to the player's files.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const BotScript := preload("res://scripts/bot.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")

var seconds := 20.0
var cycles := 10
var main


func _initialize() -> void:
	Settings.file = "user://perf_bench_settings.cfg"
	Profile.file = "user://perf_bench_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	EnvironmentKit.synchronous = true  # load the full look up front (measured with the map)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			seconds = float(a.get_slice("=", 1))
		elif a.begins_with("--cycles="):
			cycles = int(a.get_slice("=", 1))
	_run.call_deferred()


func _mb(v: float) -> String:
	return "%.1f" % (v / 1048576.0)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await physics_frame
	print("Iron Line %s CPU benchmark, %s, %s (%d threads)" % [ProjectSettings.get_setting("application/config/version"),
			Time.get_datetime_string_from_system(), OS.get_processor_name(), OS.get_processor_count()])
	await _empty_maps()
	await _matches()
	await _cycles()
	quit(0)


func _empty_maps() -> void:
	print("")
	print("empty map   | build+bake ms | frame ms avg | p99  | nodes | static MB")
	for id in MapCatalog.ORDER:
		var t0 := Time.get_ticks_usec()
		var level: Node3D = MapCatalog.make_level(id)
		root.add_child(level)
		var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
		var frames := await _sample(3.0)
		print("%-11s | %13.0f | %12.3f | %.3f | %5d | %s" % [id, build_ms, frames.avg, frames.p99,
				int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), _mb(Performance.get_monitor(Performance.MEMORY_STATIC))])
		level.queue_free()
		for i in 5:
			await physics_frame


func _matches() -> void:
	print("")
	print("map        | mode | load ms | frame ms avg | p95   | p99   | bot AI ms/s | bot AI us/think | nodes | objects | static MB")
	for id in MapCatalog.ORDER:
		for mode in ["tdm", "dom", "ffa"]:
			var s := {"mode": mode, "map": id, "difficulty": "hard", "countdown": 0, "score_limit": 500, "time_limit": 900}
			if mode == "ffa":
				s.ffa_bots = 7
			else:
				s.allies = 4
				s.enemies = 5
			var t0 := Time.get_ticks_usec()
			main.play_match(s)
			var load_ms := (Time.get_ticks_usec() - t0) / 1000.0
			main.start_playing()
			paused = false
			main.player.process_mode = Node.PROCESS_MODE_DISABLED  # (no input here: bots only)
			for i in 30:
				await physics_frame
			var ai0 := BotScript.think_usec
			var calls0 := BotScript.think_calls
			var game0 := Time.get_ticks_usec()
			var frames := await _sample(seconds)
			var real := (Time.get_ticks_usec() - game0) / 1000000.0
			var ai := (BotScript.think_usec - ai0) / 1000.0 / seconds  # per second of game time
			var per_think := float(BotScript.think_usec - ai0) / maxf(BotScript.think_calls - calls0, 1)
			print("%-10s | %-4s | %7.0f | %12.3f | %.3f | %.3f | %11.2f | %15.1f | %5d | %7d | %s" % [id, mode, load_ms, frames.avg, frames.p95, frames.p99,
					ai, per_think, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_COUNT)),
					_mb(Performance.get_monitor(Performance.MEMORY_STATIC))])
			main.back_to_menu()
			for i in 10:
				await physics_frame


func _cycles() -> void:
	print("")
	print("cycle | map        | mode | at the menu: static MB | objects | nodes | orphan nodes | resources")
	var first := {}
	var last := {}
	for c in cycles:
		var id: String = MapCatalog.ORDER[c % MapCatalog.ORDER.size()]
		var mode: String = ["tdm", "dom", "ffa"][(c / MapCatalog.ORDER.size()) % 3]
		var s := {"mode": mode, "map": id, "difficulty": "normal", "countdown": 0, "score_limit": 500, "time_limit": 900}
		if mode == "ffa":
			s.ffa_bots = 7
		else:
			s.allies = 4
			s.enemies = 5
		main.play_match(s)
		main.start_playing()
		paused = false
		main.player.process_mode = Node.PROCESS_MODE_DISABLED
		for i in 60 * 8:
			await physics_frame
		main.back_to_menu()
		for i in 30:
			await physics_frame
		var m := {"static": Performance.get_monitor(Performance.MEMORY_STATIC), "objects": Performance.get_monitor(Performance.OBJECT_COUNT),
				"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT), "orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}
		if c == 0:
			first = m
		last = m
		print("%5d | %-10s | %-4s | %22s | %7d | %5d | %12d | %9d" % [c + 1, id, mode, _mb(m.static), int(m.objects), int(m.nodes), int(m.orphans), int(m.resources)])
	print("growth from cycle 1 to %d: static %+.1f MB, objects %+d, nodes %+d, orphan nodes %+d, resources %+d" % [cycles,
			(last.static - first.static) / 1048576.0, int(last.objects - first.objects), int(last.nodes - first.nodes),
			int(last.orphans - first.orphans), int(last.resources - first.resources)])


## Physics frame times over `secs` of game time: {avg, p95, p99} in ms.
func _sample(secs: float) -> Dictionary:
	# With --fixed-fps the engine runs frames back to back, so the real time between
	# two frames is what one frame costs (game logic, physics, navigation, audio mixing;
	# no drawing headless). (The TIME_PHYSICS_PROCESS monitor isn't updated per frame
	# in a script run like this one.)
	var times: Array = []
	await physics_frame
	var last := Time.get_ticks_usec()
	for i in int(secs * 60.0):
		await physics_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	times.sort()
	var n := maxi(times.size(), 1)
	var total := 0.0
	for t in times:
		total += t
	return {"avg": total / n, "p95": times[int(n * 0.95)], "p99": times[int(n * 0.99)]}
