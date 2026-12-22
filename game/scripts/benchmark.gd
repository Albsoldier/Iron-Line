## The built-in graphics benchmark (Phase 9), for measuring on real hardware:
##   IronLine.exe -- --iron-line-benchmark            every quality, upgraded and classic
##   IronLine.exe -- --iron-line-benchmark=high       one quality (upgraded and classic)
##   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-seconds=8
##   IronLine.exe -- --iron-line-benchmark --iron-line-benchmark-resolution=2560x1440
## The window is set to 1920x1080 (or the given size) for the run.
## Plays a 5v5 match on the Compound with the bots fighting, holds the camera at six
## fixed views for a few seconds each, and measures every rendered frame: FPS, frame
## time (average, 95th and 99th percentile), draw calls, primitives, video memory
## (VRAM, Godot's own count), RAM (Godot's static memory), and the arena's load
## time. V-Sync is off during the run. The report is printed and saved to
## %APPDATA%\IronLine\benchmark-<date>.txt (browser: not available). Then the game
## quits. Nothing is saved to the profile.
extends Node

const Settings := preload("res://scripts/settings.gd")
const Graphics := preload("res://scripts/graphics.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")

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
var _lines := PackedStringArray()


## True when the command line asks for a benchmark.
static func requested() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--iron-line-benchmark") and not a.begins_with("--iron-line-benchmark-seconds"):
			return true
	return false


func _ready() -> void:
	EnvironmentKit.synchronous = true  # measure the whole load, and the full look
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--iron-line-benchmark="):
			only = a.get_slice("=", 1)
		elif a.begins_with("--iron-line-benchmark-seconds="):
			seconds = clampf(float(a.get_slice("=", 1)), 1.0, 60.0)
		elif a.begins_with("--iron-line-benchmark-resolution="):
			var wh := a.get_slice("=", 1).split("x")
			if wh.size() == 2:
				resolution = Vector2i(clampi(int(wh[0]), 640, 7680), clampi(int(wh[1]), 360, 4320))
	_run.call_deferred()


func _out(line: String) -> void:
	print(line)
	_lines.append(line)


func _run() -> void:
	var saved := [Settings.graphics_quality, Settings.environment_style]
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
	_out("look     | quality | load ms | FPS    | frame ms avg | p95    | p99    | draw calls | primitives | VRAM MB | RAM MB")
	var qualities: Array = [only] if only in Graphics.qualities() else Graphics.qualities()
	for style in ["upgraded", "classic"]:
		for q in qualities:
			await _measure(style, q)
	Settings.graphics_quality = saved[0]
	Settings.environment_style = saved[1]
	var path := "user://benchmark-%s.txt" % Time.get_datetime_string_from_system().replace(":", "-")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines) + "\n")
		f.close()
		print("Saved to ", ProjectSettings.globalize_path(path))
	get_tree().quit()


func _measure(style: String, q: String) -> void:
	Settings.environment_style = style
	Settings.graphics_quality = q
	main.apply_graphics()
	main.load_mode("range")
	await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	main.play_match({"mode": "tdm", "allies": 4, "enemies": 5, "difficulty": "normal", "score_limit": 500, "time_limit": 900})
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
	for name in CAMERAS:
		var c: Array = CAMERAS[name]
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
	_out("%-8s | %-7s | %7.0f | %6.1f | %12.2f | %6.2f | %6.2f | %10.0f | %10.0f | %7.0f | %6.0f" % [style, q, load_ms, 1000.0 / avg, avg,
			frames[int(n * 0.95)], frames[int(n * 0.99)], draws / n, prims / n,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	cam.queue_free()
	main.hud.visible = true
	main.player.visible = true
	main.player.process_mode = Node.PROCESS_MODE_INHERIT
