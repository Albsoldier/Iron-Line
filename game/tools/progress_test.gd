## Headless progression test, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/progress_test.gd
## Checks the XP/level/unlock rules, the local profile, unlocks gating the menu and
## matches, XP and level-ups from a real match end saved on this computer, sleeve
## camos kept in the profile, safe settings files, and the profile screen.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Progression := preload("res://scripts/progression.gd")
const Profile := preload("res://scripts/profile.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_progress_settings.cfg"
	Profile.file = "user://test_progress_profile.json"
	for f in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_rules()
	_settings_tracking()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _fresh_profile_and_gating()
	await _match_xp()
	await _camo()
	await _profile_screen()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("PROGRESS TEST FAILED")
		quit(1)
	else:
		print("progress test passed: %d checks" % _count)
		quit(0)


func _rules() -> void:
	var levels: Array = Progression.levels()
	_check(levels.size() == 50 and int(levels[0]) == 0, "50 levels, starting at 0 XP (Phase 19)")
	var rising := true
	for i in range(1, levels.size()):
		rising = rising and int(levels[i]) > int(levels[i - 1])
	_check(rising, "each level needs more XP than the last")
	_check(Progression.level_for_xp(0) == 1 and Progression.level_for_xp(1499) == 1 and Progression.level_for_xp(1500) == 2, "1,500 XP reaches level 2")
	_check(Progression.level_for_xp(10_000_000) == 50, "level 50 is the top")
	var m := {"mode": "tdm", "difficulty": "hard", "result": "win", "kills": 10, "deaths": 3, "headshots": 2}
	_check(Progression.xp_for_match(m) == int(round((250 + 10 * 100 + 2 * 50 + 500) * 1.5)), "XP: completion, kills, headshots and the result, times difficulty (%d)" % Progression.xp_for_match(m))
	_check(Progression.unlock_level("weapon", "smg") == 1 and Progression.unlock_level("weapon", "sniper") == 1
			and Progression.unlock_level("weapon", "ar_raider") == 3 and Progression.unlock_level("weapon", "sniper_breaker") == 33,
			"starters at level 1 (K5, SR-9...); the T-41 at 3, the HX-50 at 33")
	_check(Progression.unlock_level("weapon", "pistol") == 1, "the P9 is a starter")
	var lp := Progression.level_progress(2400)
	_check(lp.level == 2 and is_equal_approx(float(lp.progress), 0.5), "progress bar: halfway from level 2 to 3 at 2,400 XP")


func _settings_tracking() -> void:
	Settings.load_settings()
	Settings.fov = 101.0
	Settings.save_settings()
	var cfg := ConfigFile.new()
	_check(cfg.load(Settings.file) == OK and int(cfg.get_value("meta", "version", 0)) == Settings.VERSION, "settings are saved with their version")
	_check(not cfg.has_section_key("game", "saved_at"), "no cloud-sync time is written any more")
	Settings.fov = 95.0
	Settings.save_settings()
	var bak := ConfigFile.new()
	_check(bak.load(Settings.file + ".bak") == OK and is_equal_approx(float(bak.get_value("video", "fov", 0.0)), 101.0), "the previous settings are kept as a backup")
	var d := Settings.to_dict()
	Settings.fov = 80.0
	Settings.from_dict(d)
	_check(is_equal_approx(Settings.fov, 95.0), "settings travel as a dictionary")
	Settings.from_dict({"fov": 999.0, "difficulty": "godlike"})
	_check(Settings.fov <= Settings.FOV_MAX and Settings.difficulty != "godlike", "values are checked")
	Settings.fov = 90.0
	Settings.save_settings()


func _fresh_profile_and_gating() -> void:
	var p = main.profile
	_check(p.level() == 1 and p.xp == 0, "a new player starts at level 1")
	_check(main.get_node_or_null("Account") == null and not ResourceLoader.exists("res://scripts/account.gd"), "no online account code in the game")
	_check(p.has_unlock("weapon", "rifle") and p.has_unlock("weapon", "shotgun") and not p.has_unlock("weapon", "ar_raider"),
			"the starters are ready (AR-7, M12...), the T-41 isn't")
	main.back_to_menu()
	await _frames(3)
	# (Phase 18: the weapons are chosen in the weapon selection screen.)
	main.hud.open_weapon_select()
	await _frames(2)
	var ws = main.hud.weapon_select
	var locked := 0
	for id in ws.weapon_buttons:
		if String(ws.weapon_buttons[id].text).contains("(Lv "):
			locked += 1
	_check(locked == 11 and not ws.equip("ar_raider"), "the weapon screen shows 11 locked weapons with their level, and won't equip them (%d)" % locked)
	main.hud.show_menu_page("single")
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "primary": "lmg_anvil", "score_limit": 50, "time_limit": 600})
	await _frames(5)
	_check(main.player.weapon.weapon_ids()[0] == "rifle", "a locked weapon can't be taken into a match")


func _match_xp() -> void:
	# Win a 1v1 by two kills, one a headshot.
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "normal", "score_limit": 2, "time_limit": 600})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	var bot = m.bots[0]
	bot.process_mode = Node.PROCESS_MODE_DISABLED
	bot.take_damage(999, "head", player.global_position, player)
	await _frames(int(60 * (m.BOT_RESPAWN + 0.5)))
	bot.take_damage(999, "body", player.global_position, player)
	for i in 60:
		await process_frame
		if not main.last_match_progress.is_empty():
			break
	var res: Dictionary = main.last_match_progress
	var expected := Progression.xp_for_match({"mode": "tdm", "difficulty": "normal", "result": "win", "kills": 2, "deaths": 0, "headshots": 1})
	_check(not res.is_empty() and int(res.xp_gained) == expected, "a won match earns XP (%s of %d)" % [res.get("xp_gained"), expected])
	_check(res.get("saved") == true and res.get("note") == "", "saved on this computer")
	var p = main.profile
	_check(p.matches == 1 and p.wins == 1 and p.kills == 2 and p.headshots == 1, "the profile counts the match, the win, the kills and the headshot")
	_check(main.hud.results.xp_label.text.contains("+%d XP" % expected), "the end screen shows the XP (%s)" % main.hud.results.xp_label.text)
	var reloaded = Profile.load_profile()
	_check(reloaded.xp == p.xp and reloaded.matches == 1, "progress is saved on this device")

	# Over the line to level 3: the T-41 unlocks.
	p.xp = int(Progression.levels()[2]) - 25
	var r: Dictionary = main.record_match({"mode": "ffa", "difficulty": "easy", "result": "loss", "kills": 1, "deaths": 5, "headshots": 0})
	_check(r.level_up and "weapon_ar_raider" in r.new_unlocks and "ar_raider" in r.new_weapons, "reaching level 3 unlocks the T-41 (%s)" % [r.new_unlocks])
	main.hud.show_progress(r)
	_check(main.hud.results.xp_label.text.contains("LEVEL UP") and main.hud.results.unlocks_label.text.contains("T-41 Raider"), "the end screen announces it")


func _camo() -> void:
	var p = main.profile
	p.camo = "night"  # level 10
	main.play("range", "normal")
	await _frames(5)
	_check(main.player.weapon.camo == "woodland", "locked sleeves aren't worn")
	p.xp = 200000
	main.play("range", "normal")
	await _frames(5)
	_check(main.player.weapon.camo == "night", "unlocked sleeves are")
	var arms: Node3D = main.player.weapon._models[0].get_node("Arms")
	var found := false
	for mi in arms.find_children("*", "MeshInstance3D", true, false):
		if mi.material_override is StandardMaterial3D and (mi.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Color(0.12, 0.13, 0.15)):
			found = true
	_check(found, "the sleeves are the night colour")
	p.camo = "woodland"


func _profile_screen() -> void:
	main.back_to_menu()
	await _frames(2)
	main.hud.open_profile()
	await _frames(3)
	_check(main.hud.is_profile_open() and not main.hud.is_menu_open(), "the profile screen opens from the menu")
	var text := _all_text(main.hud._profile_box)
	_check(text.contains("Level %d" % main.profile.level()), "it shows the level")
	_check(text.contains("saved on this computer only") and not text.contains("Sign in"), "and says the profile stays on this computer, with no sign-in")
	_check(text.contains("SR-9 Longbow") and text.contains("unlocked"), "and lists the unlocks")
	main.hud.close_profile()
	await _frames(2)
	_check(not main.hud.is_profile_open() and main.hud.is_menu_open(), "Back returns to the menu")


func _all_text(node: Node) -> String:
	var out := ""
	for c in node.find_children("*", "Label", true, false):
		out += String(c.text) + "\n"
	return out


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
