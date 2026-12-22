## Interface measurements (Phase 12, docs/PHASE_12_UI_POLISH.md):
##   godot --headless --path game --script res://tools/ui_bench.gd
##   (or with a window, to include drawing: xvfb-run ... godot --path game
##    --rendering-driver opengl3 --resolution 1920x1080 --script res://tools/ui_bench.gd)
## The HUD and menus' build time and memory, opening the menus, and a 12-soldier
## battle (5 allies, 6 enemies and you, hard bots) for 15 s with the HUD running,
## then 15 s with it switched off (process and visibility), back to back.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const SECONDS := 15.0


func _initialize() -> void:
	Settings.file = "user://bench_ui_settings.cfg"
	Profile.file = "user://bench_ui_profile.json"
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	# The environment's assets load in the background at startup (Phase 9): wait, so
	# their memory isn't counted. Then a second HUD, built alone, three times: its build
	# time and memory (the smallest reading).
	var EnvironmentKit = load("res://scripts/environment_kit.gd")
	var waited := 0
	while not EnvironmentKit.assets_ready() and waited < 3000:
		await process_frame
		waited += 1
	for i in 30:
		await process_frame
	var best_ms := INF
	var best_mem := INF
	var nodes := 0
	for i in 3:
		var mem0 := OS.get_static_memory_usage()
		var t1 := Time.get_ticks_usec()
		var hud2: CanvasLayer = load("res://scripts/hud.gd").new()
		hud2.main = main
		root.add_child(hud2)
		best_ms = minf(best_ms, (Time.get_ticks_usec() - t1) / 1000.0)
		best_mem = minf(best_mem, (OS.get_static_memory_usage() - mem0) / 1048576.0)
		nodes = hud2.find_children("*", "", true, false).size()
		hud2.free()
		for j in 5:
			await process_frame
	print("BENCH hud and menus: built in %.1f ms, %.2f MB, %d nodes" % [best_ms, best_mem, nodes])
	var t0 := Time.get_ticks_usec()
	t0 = Time.get_ticks_usec()
	main.hud.show_state("start")
	var menu_ms := (Time.get_ticks_usec() - t0) / 1000.0
	main.play_match({"mode": "tdm", "allies": 5, "enemies": 6, "difficulty": "hard", "score_limit": 500, "time_limit": 900})
	for i in 10:
		await process_frame
	main.start_playing()
	paused = false
	t0 = Time.get_ticks_usec()
	main.pause()
	var pause_ms := (Time.get_ticks_usec() - t0) / 1000.0
	main.start_playing()
	paused = false
	print("BENCH opening the main menu %.2f ms, the pause menu %.2f ms" % [menu_ms, pause_ms])
	for on in [true, false]:
		main.hud.process_mode = Node.PROCESS_MODE_ALWAYS if on else Node.PROCESS_MODE_DISABLED
		if "_hud" in main.hud:
			main.hud._hud.visible = on
		else:
			main.hud.get_child(0).visible = on
		for i in 30:
			await process_frame
		var times: Array = []
		var start := Time.get_ticks_usec()
		var last := start
		while Time.get_ticks_usec() - start < int(SECONDS * 1e6):
			await process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		times.sort()
		var mean: float = times.reduce(func(a, b): return a + b, 0.0) / times.size()
		print("BENCH 12 soldiers, HUD %s: %d frames, mean %.2f ms, p95 %.2f ms, p99 %.2f ms" % [
				"on " if on else "off", times.size(), mean, times[int(times.size() * 0.95)], times[int(times.size() * 0.99)]])
	quit(0)
