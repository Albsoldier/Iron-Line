## Screenshots of every screen of the interface (Phase 12, docs/PHASE_12_UI_POLISH.md).
## Needs a display (xvfb in a container):
##   godot --path game --rendering-driver opengl3 --resolution 1920x1080 \
##       --script res://tools/ui_shots.gd -- --out=<folder>
## Uses its own profile and settings files, never the player's.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")

var main
var out := "user://ui_shots"
var size_tag := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	Settings.file = "user://ui_shots_settings.cfg"
	Profile.file = "user://ui_shots_profile.json"
	for f in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f + ext))
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(300.0).timeout.connect(func() -> void: quit(1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(4)
	var img := root.get_texture().get_image()
	size_tag = "%dx%d" % [img.get_width(), img.get_height()]
	img.save_png("%s/%s.png" % [out, name])
	print("SHOT %s/%s.png" % [out, name])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	# A profile with some history, so the menu, profile and results have something to show.
	main.profile.name = "Ana"
	main.profile.xp = 2600
	if main.hud.has_method("show_menu_page"):
		main.hud.show_state("start")
	await _shot("01_main_menu")
	if main.hud.has_method("show_menu_page"):
		main.hud.show_menu_page("credits")
		await _shot("01b_menu_credits")
		main.hud.show_menu_page("settings")
		await _shot("01c_menu_settings")
		main.hud.show_menu_page("single")

	main.play_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": "normal", "score_limit": 30, "time_limit": 300})
	await _frames(10)
	main.start_playing()
	paused = false
	for b in main.skirmish.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	main.player.health = 28
	main.hud.add_note("Mako  killed  Bishop  (headshot)")
	if main.hud.has_method("_on_kill") and main.skirmish.bots.size() >= 2:
		main.hud._on_kill(main.player, main.skirmish.bots[-1], true)
		main.hud._on_kill(main.skirmish.bots[0], main.skirmish.bots[-2], false)
	await _frames(20)
	await _shot("02_hud")

	Input.action_press("scoreboard")
	await _frames(10)
	await _shot("03_scoreboard")
	Input.action_release("scoreboard")

	main.pause()
	await _frames(10)
	await _shot("04_pause")
	if main.hud.has_method("_show_pause_page"):
		for tab in ["graphics", "audio", "controls", "gameplay"]:
			main.hud._show_pause_page("settings")
			main.hud.pause_settings.show_tab(tab)
			await _shot("05_settings_" + tab)
		main.hud._show_pause_page("controls")
		await _shot("05e_controls")
		main.hud._ask_leave_match()
		await _shot("05f_confirm_leave")
		main.hud._show_pause_page("card")
	main.player.health = 22
	main.player.arsenal.slots[main.player.arsenal.current].mag = 4
	main.start_playing()
	paused = false
	await _frames(15)
	await _shot("05g_hud_low")

	main.start_playing()
	paused = false
	main.skirmish.time_left = 0.05
	await _frames(30)
	await _shot("06_results")

	main.back_to_menu()
	await _frames(10)
	main.hud.open_profile()
	await _frames(5)
	await _shot("07_profile")
	main.hud.close_profile()

	main.profile.name = "Ana"
	main.open_lan()
	await _frames(5)
	await _shot("08_lan_browse")
	main.network.game_port = 27911
	main.network.discovery_port = 27912
	main.lan_menu.host_game()
	await _frames(20)
	await _shot("09_lan_lobby")
	main.lan_menu.leave()
	await _frames(10)
	print("UI_SHOTS_DONE %s" % size_tag)
	quit(0)
