## Screenshots of every map from the same camera positions (Phase 23), for before and
## after comparisons and visual checks of weather and lighting. Needs a display:
##   xvfb-run -a godot --path game [--rendering-driver opengl3 | vulkan] --resolution 1920x1080 \
##     --script res://tools/map_shots.gd -- --out=<dir> [--maps=compound,industrial,woodland]
##     [--weather=map,clear,rain,...] [--quality=high] [--cams=spawn,mid,...]
## A match runs with bots frozen in view, the player and HUD hidden. Files:
## <map>_<camera>_<weather>.png. Weather is ignored by builds without it (before Phase 23).
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")

var main
var _out := "user://map_shots"
var _maps := ["compound", "industrial", "woodland"]
var _weathers := ["map"]
var _quality := "high"
var _cams: Array = []


func _initialize() -> void:
	load("res://scripts/environment_kit.gd").synchronous = true
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--out="):
			_out = v
		elif a.begins_with("--maps="):
			_maps = Array(v.split(","))
		elif a.begins_with("--weather="):
			_weathers = Array(v.split(","))
		elif a.begins_with("--quality="):
			_quality = v
		elif a.begins_with("--cams="):
			_cams = Array(v.split(","))
	Settings.file = "user://test_mapshots_settings.cfg"
	Profile.file = "user://test_mapshots_profile.json"
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Name -> [camera position, point looked at], from the map's own layout.
func _cameras(level) -> Dictionary:
	var h: float = level.half_size()
	var s: Vector3 = level.team_spawns[0][0]
	var z: Dictionary = level.zones
	return {
		"spawn": [s + Vector3(0, 1.7, 0), Vector3(0, 1.2, 0)],
		"mid": [Vector3(z.A.x, 1.7, z.A.z) + Vector3(0, 0, 3), Vector3(z.C.x, 1.2, z.C.z)],
		"zone_b": [Vector3(h * 0.35, 1.7, h * 0.3), Vector3(z.B.x, 1.0, z.B.z)],
		"overview": [Vector3(-h * 1.25, h * 0.75, h * 1.25), Vector3(0, 0, 0)],
		"edge": [Vector3(h - 3.0, 1.8, h * 0.6), Vector3(h - 6.0, 1.2, -h * 0.4)],
	}


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	Settings.graphics_quality = _quality
	for map in _maps:
		for w in _weathers:
			var s := {"mode": "tdm", "map": map, "allies": 3, "enemies": 3, "difficulty": "normal", "score_limit": 50, "time_limit": 900}
			if w != "map":
				s.weather = w
			main.play_match(s)
			await _frames(10)
			main.apply_graphics()
			paused = false
			var level = main.level
			var cams := _cameras(level)
			var spots := [Vector3(-3, 0, 10), Vector3(4, 0, 4), Vector3(-6, 0, -3), Vector3(6, 0, -8), Vector3(-2, 0, 15), Vector3(10, 0, 12)]
			for i in main.skirmish.bots.size():
				var b = main.skirmish.bots[i]
				b.global_position = level.snap_to_mesh(spots[i % spots.size()]) if level.has_method("snap_to_mesh") else spots[i % spots.size()]
				b.process_mode = Node.PROCESS_MODE_DISABLED
			main.player.process_mode = Node.PROCESS_MODE_DISABLED
			main.player.visible = false
			main.hud.visible = false
			var cam := Camera3D.new()
			cam.fov = 75.0
			level.add_child(cam)
			cam.current = true
			await _frames(30)
			for name in cams:
				if not _cams.is_empty() and name not in _cams:
					continue
				var c: Array = cams[name]
				cam.look_at_from_position(c[0], c[1])
				await _frames(8)
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(_out.path_join("%s_%s_%s.png" % [map, name, w]))
			cam.queue_free()
			main.hud.visible = true
			main.player.visible = true
			main.player.process_mode = Node.PROCESS_MODE_INHERIT
			main.back_to_menu()
			await _frames(10)
	print("map shots saved to ", _out)
	quit(0)
