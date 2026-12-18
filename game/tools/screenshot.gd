## Renders screenshots of the training ground (needs a display; in CI it runs under
## xvfb with software OpenGL):
##   godot --path game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/screenshot.gd
## Images go to $SHOT_DIR, or user://shots.
extends SceneTree

var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(10)
	await _shot("00_start_screen")
	var p = main.player
	var w = p.weapon
	p.scripted = true
	w.scripted = true
	main.start_playing()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	p.global_position = main.level.spawn_point
	p.look_at_point(Vector3(0, 1.2, -25))
	await _frames(40)
	await _shot("01_range_hip")

	w.aim_held = true
	await _frames(30)
	p.look_at_point(Vector3(0, 1.3, -10))
	await _frames(5)
	await _shot("02_range_aim")
	w.aim_held = false

	p.look_at_point(Vector3(0, 1.23, -10))
	await _frames(20)
	w.trigger_held = true
	await _frames(2)
	await _shot("03_firing")
	w.trigger_held = false
	await _frames(30)

	p.global_position = Vector3(2, 0, 44)
	p.rotation.y = 0.35
	p.head.rotation.x = -0.05
	await _frames(30)
	await _shot("04_course")

	w.switch_to(1)
	await _frames(40)
	p.global_position = Vector3(-8, 0, 22)
	p.look_at_point(Vector3(-8, 1.0, 13))
	await _frames(20)
	await _shot("05_pistol_tunnel")

	main.pause()
	await _frames(5)
	await _shot("06_pause_menu")
	quit(0)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _dir.path_join(name + ".png")
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
