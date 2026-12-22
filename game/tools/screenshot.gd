## Renders screenshots of the training ground (needs a display; in CI it runs under
## xvfb with software OpenGL):
##   godot --path game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/screenshot.gd
## Images go to $SHOT_DIR, or user://shots.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")

var _dir := ""


func _initialize() -> void:
	load("res://scripts/environment_kit.gd").synchronous = true  # the full look, at once
	# Use a separate settings file: never touch the player's own settings.
	Settings.file = "user://test_screenshot_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	# ...and the same for the profile (and its .tmp / .bak).
	load("res://scripts/profile.gd").file = "user://test_screenshot_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(load("res://scripts/profile.gd").file + ext))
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

	w.switch_to(w.slot_index("pistol"))
	await _frames(40)
	p.global_position = Vector3(-8, 0, 22)
	p.look_at_point(Vector3(-8, 1.0, 13))
	await _frames(20)
	await _shot("05_pistol_tunnel")

	main.pause()
	await _frames(5)
	await _shot("06_pause_menu")

	# Phase 4 weapons
	main.start_playing()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	p.global_position = main.level.spawn_point
	p.look_at_point(Vector3(0, 1.2, -25))
	for id in ["smg", "shotgun", "launcher"]:
		w.switch_to(w.slot_index(id))
		await create_timer(1.0).timeout
		await _shot("15_weapon_" + id)
	w.switch_to(w.slot_index("sniper"))
	await create_timer(1.0).timeout
	w.aim_held = true
	p.look_at_point(Vector3(0, 1.4, -50))
	await create_timer(0.8).timeout
	await _shot("16_sniper_scope")
	w.aim_held = false
	await create_timer(0.5).timeout
	# An explosion among the 25 m targets
	load("res://scripts/explosives.gd").explode(main, Vector3(-3.5, 0.3, -25), 5.0, 125.0, p)
	await create_timer(0.12).timeout
	await _shot("17_explosion")
	# Stairs on the course
	p.global_position = Vector3(2.5, 0, 27)
	p.look_at_point(Vector3(9.5, 1.0, 24))
	await create_timer(0.6).timeout
	await _shot("18_stairs")
	main.pause()
	await _frames(3)

	# The bot arena
	main.play_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": "normal", "score_limit": 30, "time_limit": 600})
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames(10)
	p = main.player
	w = p.weapon
	p.scripted = true
	w.scripted = true
	var allies: Array = main.skirmish.bots.filter(func(b) -> bool: return b.team == 0)
	var bots: Array = main.skirmish.bots.filter(func(b) -> bool: return b.team == 1)
	for b in allies:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	for b in bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	# Line up three bots in view, in different poses.
	var poses := [Vector3(-4, 0, 14), Vector3(0, 0, 11), Vector3(4, 0, 15)]
	for i in 3:
		bots[i].process_mode = Node.PROCESS_MODE_INHERIT
		bots[i].respawn_at(Transform3D(Basis.from_euler(Vector3(0, PI + (i - 1) * 0.5, 0)), poses[i]))
		bots[i].brain.state = 0
		bots[i].skill = bots[i].skill.duplicate()
		bots[i].skill.sight_range = 0.0  # pose only: don't fight back
	bots[2].crouching = true
	p.global_position = Vector3(0, 0, 24)
	p.look_at_point(Vector3(0, 1.0, 10))
	await _frames(30)
	await _shot("07_arena_bots")

	p.global_position = Vector3(1.5, 0, 13.5)
	p.look_at_point(bots[1].head_position())
	await _frames(20)
	await _shot("08_bot_close")

	p.global_position = Vector3(-26, 0, 27)
	p.look_at_point(Vector3(10, 1.5, -10))
	allies[0].global_position = Vector3(-18, 0, 17)
	allies[0].rotation.y = 2.4
	await _frames(20)
	await _shot("09_arena_overview_ally")

	# A firefight: bots shoot back (the player can't die here).
	for i in 3:
		bots[i].skill = main.skirmish.bots[i].skill.duplicate()
		bots[i].skill.sight_range = 60.0
	var keep_alive := func(_a: int, _f: Vector3, _att) -> void: p.health = maxi(p.health, 35)
	p.damaged.connect(keep_alive)
	p.global_position = Vector3(0, 0, 24)
	p.look_at_point(Vector3(0, 1.2, 10))
	await _frames(150)
	await _shot("10_under_fire")

	p.damaged.disconnect(keep_alive)
	p.take_damage(500, "head", bots[1].global_position, bots[1])
	await create_timer(0.8).timeout  # game time: slow software rendering runs several physics steps a frame
	await _shot("11_killed")

	# Scoreboard (Tab) and the end of the match
	var m = main.skirmish
	for i in 4:
		bots[i % bots.size()].take_damage(999, "body", p.global_position, allies[i % allies.size()] if i % 2 else p)
	await create_timer(3.5).timeout
	Input.action_press("scoreboard")
	await _frames(5)
	await _shot("12_scoreboard")
	Input.action_release("scoreboard")
	m.time_left = 0.05
	await _frames(10)
	await _shot("13_end_screen")
	main.back_to_menu()
	await _frames(5)
	await _shot("14_menu_after_match")
	# The launcher pickup in the central building
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "score_limit": 50, "time_limit": 600})
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames(5)
	main.skirmish.bots[0].process_mode = Node.PROCESS_MODE_DISABLED
	main.player.scripted = true
	main.player.global_position = Vector3(0, 0, 4.0)
	main.player.look_at_point(Vector3(0, 1.0, 0))
	await create_timer(0.8).timeout
	await _shot("19_launcher_pickup")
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
