## The built-in graphics benchmark (Phase 9), for measuring on real hardware:
##   IronLine.exe -- --iron-line-benchmark            every quality, upgraded and classic
##   IronLine.exe -- --iron-line-benchmark=high       one quality (upgraded and classic)
##   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-seconds=8
##   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-resolution=2560x1440
##   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-map=woodland   (or "all")
##   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-look=upgraded   (one look)
## The window is set to 1920x1080 (or the given size) for the run.
## Plays a 5v5 match on the Compound (or the map asked for) with the bots fighting,
## holds the camera at six views for a few seconds each (the Compound's are fixed;
## other maps': both bases, the three zones, an overview), and measures every rendered frame: FPS, frame
## time (average, 95th and 99th percentile), draw calls, primitives, video memory
## (VRAM, Godot's own count), RAM (Godot's static memory), and the arena's load
## time. V-Sync is off during the run. The report is printed and saved to
## %APPDATA%\IronLine\benchmark-<date>.txt (browser: not available). Then the game
## quits. Nothing is saved to the profile.
extends Node

const Settings := preload("res://scripts/settings.gd")
const Graphics := preload("res://scripts/graphics.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")

## Name -> [camera position, point looked at]: the same views as the screenshots.
const CAMERAS := {
	"south spawn": [Vector3(0, 1.7, 26), Vector3(0, 1.2, 0)],
	"building": [Vector3(-9, 1.7, 7), Vector3(2, 1.0, -2)],
	"containers": [Vector3(-20, 1.7, -2), Vector3(-10, 1.2, -14)],
	"platform": [Vector3(-24, 3.9, 4), Vector3(10, 0.5, -15)],
	"wall": [Vector3(20, 1.7, 22), Vector3(30, 4.0, 30)],
	"overview": [Vector3(-38, 22, 38), Vector3(0, 0, 0)],
}

var main
var seconds := 5.0
var only := ""
var resolution := Vector2i(1920, 1080)
var maps: Array = ["compound"]
var looks: Array = ["upgraded", "classic"]
var _lines := PackedStringArray()


## True when the command line asks for a benchmark.
static func requested() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--iron-line-benchmark") and not a.begins_with("--iron-line-benchmark-seconds"):
			return true
	return false


func _ready() -> void:
	# Anything saved during the run goes to its own file: the player's settings (and
	# last match) stay as they were. (They were loaded before this node was made.)
	Settings.file = "user://benchmark_settings.cfg"
	EnvironmentKit.synchronous = true  # measure the whole load, and the full look
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--iron-line-benchmark="):
			only = a.get_slice("=", 1)
		elif a.begins_with("--iron-line-benchmark-seconds="):
			seconds = clampf(float(a.get_slice("=", 1)), 1.0, 60.0)
		elif a.begins_with("--iron-line-benchmark-look="):
			var l := a.get_slice("=", 1)
			if l in ["upgraded", "classic"]:
				looks = [l]
		elif a.begins_with("--iron-line-benchmark-map="):
			var m := a.get_slice("=", 1)
			maps = MapCatalog.ORDER.duplicate() if m == "all" else ([m] if MapCatalog.has(m) else ["compound"])
		elif a.begins_with("--iron-line-benchmark-resolution="):
			var wh := a.get_slice("=", 1).split("x")
			if wh.size() == 2:
				resolution = Vector2i(clampi(int(wh[0]), 640, 7680), clampi(int(wh[1]), 360, 4320))
	_run.call_deferred()


func _out(line: String) -> void:
	print(line)
	_lines.append(line)


func _run() -> void:
	var saved := [Settings.graphics_quality, Settings.environment_style, Settings.match_settings.duplicate(true), Settings.difficulty]
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(resolution)
	for i in 5:
		await get_tree().process_frame
	var size := Vector2(DisplayServer.window_get_size())  # the window (what is rendered)
	_out("Iron Line %s graphics benchmark, %s" % [ProjectSettings.get_setting("application/config/version", "?"), Time.get_datetime_string_from_system()])
	_out("CPU: %s (%d threads) | GPU: %s, %s | %s | %s %s | %dx%d, %s assets" % [OS.get_processor_name(), OS.get_processor_count(),
			RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
			RenderingServer.get_video_adapter_api_version(), OS.get_name(), OS.get_version(), int(size.x), int(size.y), Graphics.platform()])
	_out("map        | look     | quality | load ms | FPS    | 1% low FPS | frame ms avg | p95    | p99    | draw calls | primitives | VRAM MB | RAM MB | process MB")
	var qualities: Array = [only] if only in Graphics.qualities() else Graphics.qualities()
	for map in maps:
		for style in looks:
			for q in qualities:
				await _measure(map, style, q)
	Settings.graphics_quality = saved[0]
	Settings.environment_style = saved[1]
	Settings.match_settings = saved[2]  # (its matches mustn't change the player's last match)
	Settings.difficulty = saved[3]
	var path := "user://benchmark-%s.txt" % Time.get_datetime_string_from_system().replace(":", "-")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines) + "\n")
		f.close()
		print("Saved to ", ProjectSettings.globalize_path(path))
	# Leave the match first (its sounds stop with it), then quit: quitting mid-match
	# leaves playing sounds "in use" at exit.
	main.back_to_menu()
	for i in 10:
		await get_tree().process_frame
	get_tree().quit()


## The views for a map: the Compound's fixed ones, else from the map's own layout.
func _views(level) -> Dictionary:
	if level.map_id == "compound":
		return CAMERAS
	var eye := Vector3(0, 1.7, 0)
	var south: Vector3 = level.team_spawns[0][0]
	var north: Vector3 = level.team_spawns[1][0]
	var h: float = level.half_size()
	return {
		"south base": [south + eye, Vector3(0, 1.2, 0)],
		"north base": [north + eye, Vector3(0, 1.2, 0)],
		"zone A": [level.zones["A"] + eye + Vector3(0, 0, 4), level.zones["B"] + Vector3(0, 1.2, 0)],
		"zone B": [level.zones["B"] + eye + Vector3(3, 0, 3), level.zones["C"] + Vector3(0, 1.2, 0)],
		"zone C": [level.zones["C"] + eye + Vector3(0, 0, -4), north + Vector3(0, 1.2, 0)],
		"overview": [Vector3(-h * 1.2, h * 0.6, h * 1.2), Vector3(0, 0, 0)],
	}


func _measure(map: String, style: String, q: String) -> void:
	Settings.environment_style = style
	Settings.graphics_quality = q
	main.apply_graphics()
	main.load_mode("range")
	await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	main.play_match({"mode": "tdm", "map": map, "allies": 4, "enemies": 5, "difficulty": "regular", "score_limit": 500, "time_limit": 900, "countdown": 0})
	var load_ms := (Time.get_ticks_usec() - t0) / 1000.0
	get_tree().paused = false
	main.player.process_mode = Node.PROCESS_MODE_DISABLED
	main.player.visible = false
	main.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 75.0
	main.add_child(cam)
	cam.current = true
	for i in 30:
		await get_tree().process_frame
	var frames: Array = []
	var draws := 0.0
	var prims := 0.0
	var views := _views(main.level)
	for name in views:
		var c: Array = views[name]
		cam.look_at_from_position(c[0], c[1])
		for i in 10:
			await get_tree().process_frame  # settle
		var end := Time.get_ticks_msec() + int(seconds * 1000.0)
		var last := Time.get_ticks_usec()
		while Time.get_ticks_msec() < end:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			frames.append((now - last) / 1000.0)
			last = now
			draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	frames.sort()
	var n := maxi(frames.size(), 1)
	var avg := 0.0
	for f in frames:
		avg += f
	avg /= n
	# 1% low: the frame rate of the slowest 1% of frames (their average time).
	var slow: Array = frames.slice(int(n * 0.99))
	var slow_avg := 0.0
	for f in slow:
		slow_avg += f
	slow_avg /= maxi(slow.size(), 1)
	_out("%-10s | %-8s | %-7s | %7.0f | %6.1f | %10.1f | %12.2f | %6.2f | %6.2f | %10.0f | %10.0f | %7.0f | %6.0f | %10s" % [map, style, q, load_ms, 1000.0 / avg,
			1000.0 / maxf(slow_avg, 0.001), avg, frames[int(n * 0.95)], frames[int(n * 0.99)], draws / n, prims / n,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, _process_mb()])
	cam.queue_free()
	main.hud.visible = true
	main.player.visible = true
	main.player.process_mode = Node.PROCESS_MODE_INHERIT


## The whole process's resident memory (MB), where the system tells it (Linux); "-"
## elsewhere (on Windows, Task Manager shows it).
static func _process_mb() -> String:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return "-"
	while not f.eof_reached():  # (line by line: /proc files report a length of 0)
		var line := f.get_line()
		if line.begins_with("VmRSS:"):
			return "%.0f" % (float(line.split(":")[1].strip_edges().split(" ")[0]) / 1024.0)
	return "-"
