## Headless interface test (Phase 12), run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/ui_test.gd
## The theme on every screen; the health and ammunition panels follow the player's
## real values (and warn when low); the kill feed (names, weapon, blast kills, BOT and
## headshot tags, at most 5, fading out); the minimap shows you and living teammates,
## never enemies, nobody in free-for-all; the scoreboard (standing, BOT and YOU tags);
## the main menu's sections; the pause menu's confirmations; the display settings
## saved, and old settings files still loading; panels refresh only on changes.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const UI := preload("res://scripts/ui_theme.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_ui_settings.cfg"
	Profile.file = "user://test_ui_profile.json"
	for f in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out")
		quit(1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	var hud = main.hud
	_check(hud.get_child(0).theme == UI.theme(), "the HUD and its menus use the Iron Line theme")
	await _main_menu(hud)
	await _vitals_and_ammo(hud)
	await _kill_feed(hud)
	await _minimap(hud)
	await _scoreboard(hud)
	await _pause(hud)
	_display_settings()
	main.queue_free()
	await _frames(2)
	print("")
	if _failed:
		print("UI TEST FAILED")
		quit(1)
	else:
		print("ui test passed: %d checks" % _count)
		quit(0)


func _main_menu(hud) -> void:
	_check(hud.is_menu_open() and not hud._hud.visible, "the main menu hides the in-game panels behind it")
	var names := []
	for b in hud._menu.find_children("*", "Button", true, false):
		if b.visible and b.get_parent() == hud.find_child("LanButton", true, false).get_parent():
			names.append(b.text)
	_check(["SINGLE PLAYER", "MULTIPLAYER", "PLAYER PROFILE", "SETTINGS", "CREDITS", "EXIT GAME"].all(func(n: String) -> bool: return n in names),
			"the menu offers Single Player, Multiplayer, Player Profile, Settings, Credits, Exit Game (%s)" % str(names))
	_check(String(hud._menu.find_child("Version", true, false).text).contains(String(ProjectSettings.get_setting("application/config/version"))),
			"the menu shows the game version")
	var corporal_xp: int = load("res://scripts/progression.gd").rank_xp(1) + 100  # a Private, next Corporal (from the rules: Phase 19 changed the scale)
	main.profile.xp = corporal_xp
	hud.show_state("start")
	var xp: Label = hud._menu.find_child("PlayerXP", true, false)
	_check(xp != null and xp.text.begins_with("%d XP" % corporal_xp) and xp.text.contains("Corporal"), "and the player's rank and XP (%s)" % (xp.text if xp else "?"))
	hud.show_menu_page("settings")
	_check(hud._pages.settings.visible and not hud._pages.single.visible, "Settings opens in the menu")
	hud.menu_settings.close()
	_check(hud._pages.single.visible, "and Back returns to Single Player")
	hud.show_menu_page("credits")
	_check(hud._pages.credits.visible, "Credits opens")
	hud.show_menu_page("single")


func _vitals_and_ammo(hud) -> void:
	main.play_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(5)
	main.start_playing()
	paused = false
	for b in main.skirmish.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(3)
	_check(hud._hud.visible and not hud.is_menu_open(), "in a match the panels show")
	var p = main.player
	p.health = 30
	await _frames(2)
	_check(hud.vitals.value_label.text == "30" and hud.vitals.is_low() and hud.vitals.caption.text.contains("LOW"),
			"health shows the player's value, and warns when low (%s)" % hud.vitals.value_label.text)
	await _frames(40)
	# (Health regenerates meanwhile: the bar follows the current value.)
	var ratio := float(p.health) / float(p.max_health)
	_check(absf(hud.vitals.bar.value - ratio) < 0.05, "the bar eases to it (%.2f for %.2f)" % [hud.vitals.bar.value, ratio])
	p.health = 100
	await _frames(60)
	_check(not hud.vitals.is_low() and hud.vitals.bar.value > 0.95, "and back up, warning gone")
	var a = p.arsenal
	var size := int(a.stats().magazine)
	a.slots[a.current].mag = maxi(size / 4, 1)
	await _frames(2)
	_check(hud.ammo.mag_label.text == str(a.mag()) and hud.ammo.warning == "low" and hud.ammo.status_label.text == "LOW AMMO",
			"low magazine: LOW AMMO (%s)" % hud.ammo.mag_label.text)
	a.slots[a.current].mag = 0
	await _frames(2)
	_check(hud.ammo.warning == "empty" and hud.ammo.status_label.text.begins_with("RELOAD"), "empty: RELOAD")
	a.slots[a.current].mag = size
	await _frames(2)
	_check(hud.ammo.warning == "" and hud.ammo.weapon_label.text == String(p.weapon.weapon_name()).to_upper()
			and hud.ammo.grenades_label.text.contains(str(a.grenades)), "a full magazine, the weapon's name and the grenades")
	# Labels change only when values do.
	var before: String = hud.ammo.mag_label.text
	hud.ammo.mag_label.text = "x"
	await _frames(3)
	_check(hud.ammo.mag_label.text == "x", "the ammunition panel doesn't rewrite its labels every frame")
	a.slots[a.current].mag = size - 1
	await _frames(2)
	_check(hud.ammo.mag_label.text == str(size - 1), "only when the weapon changes (%s)" % before)


func _kill_feed(hud) -> void:
	var sk = main.skirmish
	var enemy = sk.bots.filter(func(b) -> bool: return b.team != main.player.team)[0]
	var ally = sk.bots.filter(func(b) -> bool: return b.team == main.player.team)[0]
	hud.killfeed.clear_all()
	hud._feed.clear()
	hud._on_kill(main.player, enemy, true)
	var row: Node = hud.killfeed.rows[-1].node
	var texts: Array = row.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(texts[0] == "You" and String(enemy.display_name()) in texts and "BOT" in texts and "HEADSHOT" in texts
			and String(main.player.arsenal.stats().name).get_slice(" ", 0).to_upper() in texts,
			"a kill: you, the weapon, the victim, BOT and HEADSHOT (%s)" % str(texts))
	enemy.set_meta("last_hit_zone", "blast")
	hud._on_kill(ally, enemy, false)
	texts = hud.killfeed.rows[-1].node.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check("GRENADE" in texts, "a blast kill names the grenade (%s)" % str(texts))
	enemy.set_meta("last_hit_zone", "body")
	for i in 6:
		hud._on_kill(enemy, ally, false)
	_check(hud.killfeed.rows.size() == 5 and hud.kill_feed_lines().size() == 5, "at most 5 entries")
	_check(hud.kill_feed_lines()[-1].begins_with(String(enemy.display_name()) + "  killed"), "kill_feed_lines() reads as before")
	await _frames(6 * 60 + 30)
	_check(hud.killfeed.rows.is_empty(), "entries fade out after a few seconds")


func _minimap(hud) -> void:
	var mm = hud.minimap
	_check(mm.visible and mm.cover.size() > 5, "the Compound's minimap, with its cover (%d)" % mm.cover.size())
	await _frames(10)
	var allies: int = main.skirmish.soldiers.filter(func(s) -> bool: return s != main.player and s.team == main.player.team and s.alive).size()
	_check(mm.allies.size() == allies, "it shows your living teammates (%d of %d)" % [mm.allies.size(), allies])
	var enemy_pos: Array = main.skirmish.soldiers.filter(func(s) -> bool: return s.team != main.player.team).map(
			func(s) -> Vector2: return Vector2(s.global_position.x, s.global_position.z))
	_check(not mm.allies.any(func(x: Dictionary) -> bool: return x.pos in enemy_pos), "and never an enemy")
	main.play_match({"mode": "ffa", "ffa_bots": 3, "difficulty": "easy", "score_limit": 20, "time_limit": 300})
	await _frames(5)
	main.start_playing()
	paused = false
	await _frames(10)
	_check(hud.minimap.allies.is_empty(), "free-for-all: nobody but you")
	main.play("range", "normal")
	await _frames(5)
	_check(not hud.minimap.visible, "no minimap on the training ground")


func _scoreboard(hud) -> void:
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(5)
	main.start_playing()
	paused = false
	hud._fill_score_grid(hud._scoreboard_grid, main.skirmish.scoreboard())
	var cells: Array = hud._scoreboard_grid.get_children()
	_check(cells.size() == 6 * 5, "the scoreboard: a header and four soldiers, six columns")
	var tags: Array = hud._scoreboard_grid.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(tags.count("BOT") == 3 and tags.count("YOU") == 1 and "1" in tags and "4" in tags, "standing, BOT and YOU tags")


func _pause(hud) -> void:
	main.pause()
	_check(hud.is_pause_menu_open() and hud.pause_page() == "card" and hud._leave_button.visible, "the pause menu, with Leave Match")
	hud._ask_leave_match()
	_check(hud.pause_page() == "confirm" and main.skirmish != null, "leaving asks first")
	hud._show_pause_page("card")
	_check(hud.is_pause_menu_open() and not hud.is_menu_open(), "Stay keeps the match")
	hud._ask_leave_match()
	hud.confirm()
	_check(hud.is_menu_open() and not hud._continue_button.visible, "Leave ends it: the main menu, no Continue")
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(5)
	main.start_playing()
	main.pause()
	hud._ask_main_menu()
	_check(hud.is_menu_open() and hud._continue_button.visible, "Main Menu in single player: the match waits (Continue)")
	main.start_playing()
	main.pause()
	hud._show_pause_page("settings")
	_check(hud.pause_page() == "settings" and hud.pause_settings.is_visible_in_tree(), "Settings opens from the pause menu")
	hud.pause_settings.show_tab("audio")
	_check(hud.pause_settings.pages.audio.visible and not hud.pause_settings.pages.graphics.visible, "with its categories")
	hud.pause_settings.close()
	_check(hud.pause_page() == "card", "Back returns to the pause menu")
	hud._show_pause_page("controls")
	var keys: Array = hud._controls_card.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check("R" in keys and "Left click" in keys and keys.any(func(k: String) -> bool: return k.contains("W")), "Controls lists the key bindings")
	main.start_playing()
	_check(not paused, "Resume")


func _display_settings() -> void:
	Settings.fullscreen = true
	Settings.window_size = Vector2i(1920, 1080)
	Settings.vsync = false
	Settings.video_chosen = true
	Settings.save_settings()
	Settings.fullscreen = false
	Settings.window_size = Vector2i(1280, 720)
	Settings.vsync = true
	Settings.video_chosen = false
	Settings.load_settings()
	_check(Settings.fullscreen and Settings.window_size == Vector2i(1920, 1080) and not Settings.vsync and Settings.video_chosen,
			"fullscreen, window size and VSync are saved")
	var f := FileAccess.open(Settings.file, FileAccess.WRITE)
	f.store_string("[meta]\nversion=2\n\n[video]\nfov=95.0\nquality=\"high\"\n")
	f.close()
	Settings.fullscreen = false
	Settings.window_size = Vector2i(1280, 720)
	Settings.vsync = true
	Settings.video_chosen = false
	Settings.load_settings()
	_check(not Settings.video_chosen and not Settings.fullscreen and Settings.vsync and is_equal_approx(Settings.fov, 95.0),
			"a settings file from before Phase 12 loads, display settings at their defaults")
	Settings.save_settings()
	var cfg := ConfigFile.new()
	cfg.load(Settings.file)
	_check(not cfg.has_section_key("video", "window_size"), "and the display isn't written until the player chooses it")
	Settings.window_size = Vector2i(5000, 5000)
	_check(Settings.window_sizes().all(func(v: Vector2i) -> bool: return v in Settings.WINDOW_SIZES), "only listed window sizes are offered")


func _check(ok: bool, what: String) -> void:
	_count += 1
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed = true


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
