## Before-and-after screenshots of the Compound from identical camera positions, for
## each environment style and graphics quality (Phase 9). Needs a display:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path game --rendering-driver opengl3 \
##     --resolution 1280x720 --script res://tools/environment_shots.gd -- --out=<dir> \
##     [--styles=classic,upgraded] [--qualities=low,medium,high]
## A match is running (bots on both teams, frozen in place) so soldiers show how
## visible they are against the new ground.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")

## Name -> [camera position, point looked at].
const CAMERAS := {
	"a_south_spawn": [Vector3(0, 1.7, 26), Vector3(0, 1.2, 0)],
	"b_building": [Vector3(-9, 1.7, 7), Vector3(2, 1.0, -2)],
	"c_containers": [Vector3(-20, 1.7, -2), Vector3(-10, 1.2, -14)],
	"d_platform": [Vector3(-24, 3.9, 4), Vector3(10, 0.5, -15)],
	"e_wall_view": [Vector3(20, 1.7, 22), Vector3(30, 4.0, 30)],
	"f_overview": [Vector3(-38, 22, 38), Vector3(0, 0, 0)],
	# Outside the walls (players can't go there): the trees and rocks up close.
	"g_outside_trees": [Vector3(44, 2.2, 10), Vector3(60, 2.5, 30)],
}

var main
var _out := "user://env_shots"
var _styles := ["classic", "upgraded"]
var _qualities := ["low", "medium", "high"]


func _initialize() -> void:
	load("res://scripts/environment_kit.gd").synchronous = true  # the full look, at once
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--styles="):
			_styles = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--qualities="):
			_qualities = Array(a.get_slice("=", 1).split(","))
	Settings.file = "user://test_envshots_settings.cfg"
	Profile.file = "user://test_envshots_profile.json"
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.play_match({"mode": "tdm", "allies": 4, "enemies": 5, "difficulty": "normal", "score_limit": 50, "time_limit": 900})
	await _frames(10)
	paused = false
	# Bots stand still at spots on both teams, spread over the views.
	var spots := [Vector3(-3, 0, 16), Vector3(4, 0, 10), Vector3(-1, 0, -3), Vector3(-12, 0, -4), Vector3(-15, 0, -12),
			Vector3(6, 0, -9), Vector3(20, 0, -6), Vector3(-6, 0, 19), Vector3(12, 0, 15)]
	for i in main.skirmish.bots.size():
		var b = main.skirmish.bots[i]
		b.global_position = spots[i % spots.size()]
		b.process_mode = Node.PROCESS_MODE_DISABLED
	main.player.process_mode = Node.PROCESS_MODE_DISABLED
	main.player.visible = false
	main.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 75.0
	main.add_child(cam)
	cam.current = true
	for style in _styles:
		for q in _qualities:
			Settings.environment_style = style
			Settings.graphics_quality = q
			main.apply_graphics()
			await _frames(20)
			for name in CAMERAS:
				var c: Array = CAMERAS[name]
				cam.look_at_from_position(c[0], c[1])
				await _frames(6)
				await RenderingServer.frame_post_draw
				var path: String = _out.path_join("%s_%s_%s.png" % [name, style, q])
				root.get_texture().get_image().save_png(path)
	print("env shots saved to ", _out)
	quit(0)
