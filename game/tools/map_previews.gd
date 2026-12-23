## Renders the map preview pictures for the menus (Phase 13): each map in the
## upgraded look at High quality, from a raised camera over a team's base, saved as
## textures/maps/<id>.jpg (640 x 360). Needs a display and a GPU driver:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/map_previews.gd
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")

## Camera position and the point it looks at, per map.
const VIEWS := {
	"compound": [Vector3(-22, 17, 29), Vector3(2, 0, -2)],
	"industrial": [Vector3(-30, 24, 38), Vector3(4, 0, -6)],
	"woodland": [Vector3(-26, 19, 34), Vector3(2, 1, -4)],
}


func _initialize() -> void:
	Settings.file = "user://previews_settings.cfg"
	Profile.file = "user://previews_profile.json"
	Settings.graphics_quality = "high"
	Settings.environment_style = "upgraded"
	EnvironmentKit.synchronous = true
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://textures/maps"))
	for id in MapCatalog.ORDER:
		main.play_match({"mode": "tdm", "map": id, "allies": 0, "enemies": 1, "difficulty": "easy", "player_plays": false, "countdown": 30})
		main.hud.visible = false
		paused = false
		var cam := Camera3D.new()
		cam.fov = 62.0
		main.add_child(cam)
		var view: Array = VIEWS[id]
		if "--eye" in OS.get_cmdline_user_args():
			var from: Vector3 = main.level.spawn_point + Vector3(0, 1.7, -3)
			view = [from, Vector3(0, 1.2, 0)]
		cam.look_at_from_position(view[0], view[1])
		cam.make_current()
		for b in main.skirmish.bots:
			b.visible = false
		for i in 40:
			await process_frame
		var img := root.get_texture().get_image()
		img.resize(640, 360, Image.INTERPOLATE_LANCZOS)
		var out := "res://textures/maps/%s.jpg" % id
		if "--eye" in OS.get_cmdline_user_args():
			out = "user://eye_%s.jpg" % id
		img.save_jpg(ProjectSettings.globalize_path(out), 0.88)
		print("saved ", out)
		cam.queue_free()
	quit(0)
