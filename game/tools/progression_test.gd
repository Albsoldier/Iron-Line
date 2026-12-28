## Unlock progression checks (Phase 19), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/progression_test.gd
## - Player XP and levels: the rules, one level, several levels from one match, the top.
## - Weapon mastery: weapon XP from each weapon's own events, 20 levels, carried over.
## - Unlocks: weapons by level (a starter in each category), attachments by mastery,
##   level and category overrides; default parts always; unlocked isn't compatible.
## - Rejection: locked weapons and attachments never reach a match.
## - Real match events: kills credited to the weapon that dealt them, assists, a zone
##   capture, weapons used; processed once; results screen and notices.
## - Saves: save and load, version 3 migration (level kept), damaged progression,
##   duplicates beyond the history.
## - LAN host validation of stated progression; dev tools only on test profiles;
##   interrupted matches and the training ground give nothing.
## Uses its own settings and profile files, never the player's.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const ProfileStore := preload("res://scripts/profile_store.gd")
const Progression := preload("res://scripts/progression.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const Dev := preload("res://scripts/dev/progression_dev.gd")
const ProgressPreview := preload("res://scripts/progress_preview.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_progression_settings.cfg"
	_clear(Settings.file)
	Profile.file = "user://test_progression_profile.json"
	_clear(Profile.file)
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _clear(path: String) -> void:
	for ext in ["", ".tmp", ".bak", ".v3.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))
	var base := path.get_basename()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(base + ".v3.json"))


func _run() -> void:
	_levels()
	_mastery()
	_weapon_unlocks()
	_attachment_unlocks()
	_awards()
	_saves()
	_lan_validation()
	_dev_tools()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _rejection()
	await _real_match()
	await _domination_capture()
	await _no_xp_cases()
	_notices()
	main.queue_free()
	await process_frame
	_clear(Settings.file)
	_clear(Profile.file)
	print("")
	if _failed:
		print("PROGRESSION TEST FAILED")
		quit(1)
	else:
		print("progression test passed: %d checks" % _count)
		quit(0)


# --- Rules ---------------------------------------------------------------------------------

func _levels() -> void:
	var t := Progression.level_table()
	_check(t.size() >= 50 and int(t[0].cumulative) == 0 and int(t[1].cumulative) == 1500, "at least 50 levels; level 2 at 1,500 XP (%d levels)" % t.size())
	var rising := true
	for i in range(2, t.size()):
		rising = rising and int(t[i].required) > int(t[i - 1].required) and int(t[i].cumulative) == int(t[i - 1].cumulative) + int(t[i].required)
	_check(rising, "each level needs a little more than the last; cumulative = the sum")
	_check(t[2].rewards.has("weapon_ar_raider") and t[0].rewards.has("weapon_rifle"), "each level lists its rewards (T-41 at 3, the starters at 1)")
	var p = Profile.new()
	var r: Dictionary = p.apply_match(_m("lv1", {"result": "win", "kills": 12, "headshots": 3}))
	# (Phase 21: completing challenges adds their own XP on top: challenge_xp.)
	_check(r.xp_gained == 250 + 1200 + 150 + 500 and p.xp == 2100 + int(r.challenge_xp)
			and r.level_after == Progression.level_for_xp(2100 + int(r.challenge_xp)) and r.levels_gained == r.level_after - 1,
			"one match: +2,100 XP, plus %d from first challenges (level %d)" % [int(r.challenge_xp), int(r.level_after)])
	var big: Dictionary = p.apply_match(_m("lv2", {"result": "win", "difficulty": "nightmare", "kills": 40, "headshots": 20, "assists": 20, "objectives": 10}))
	_check(big.levels_gained >= 3 and big.level_after == p.level(), "one big match can give several levels (+%d)" % big.levels_gained)
	p.xp = Progression.max_xp()
	_check(p.level() == Progression.max_level(), "the top level is %d" % Progression.max_level())
	var none: Dictionary = p.apply_match(_m("lv3", {"result": "loss"}))
	_check(none.xp_gained >= 0 and p.xp == Progression.max_xp(), "XP never passes the top, never goes negative")


func _mastery() -> void:
	_check(Progression.max_mastery() >= 20 and int(Progression.mastery_levels()[0]) == 0, "at least 20 mastery levels per weapon")
	var w := {"kills": 5, "headshots": 2, "assists": 3, "objectives": 1, "used": true}
	_check(Progression.weapon_xp(w, "normal") == 500 + 100 + 150 + 100 + 100, "weapon XP: kills, headshots, assists, objectives, use (%d)" % Progression.weapon_xp(w, "normal"))
	_check(Progression.weapon_xp(w, "hard") == int(round(950 * 1.5)), "times the bot difficulty, like player XP")
	_check(Progression.weapon_xp({"kills": -4, "used": false}, "normal") == 0, "never negative")
	var p = Profile.new()
	var r: Dictionary = p.apply_match(_m("w1", {"kills": 7, "weapons": {"smg": {"kills": 5, "used": true}, "pistol": {"kills": 2, "used": true}, "shotgun": {"used": false}}}))
	_check(p.weapon_xp("smg") == 600 and p.weapon_xp("pistol") == 300 and p.weapon_xp("shotgun") == 0,
			"each weapon gets only its own events (K5 600, P9 300, M12 0)")
	_check(p.weapons.smg.kills == 5 and p.weapons.smg.matches == 1 and not p.weapons.shotgun.matches, "kills and matches used, per weapon")
	_check(r.weapons.size() == 3 and r.weapons.any(func(x: Dictionary) -> bool: return x.id == "smg" and x.level_after == 2), "the result lists each weapon's progress")
	p.apply_match(_m("w2", {"weapons": {"smg": {"kills": 20, "used": true}}}))
	_check(p.weapon_level("smg") == Progression.weapon_level_for_xp(600 + 2100) and p.weapons.smg.best_level == p.weapon_level("smg"),
			"mastery continues across matches (level %d)" % p.weapon_level("smg"))
	p.apply_match(_m("w3", {"weapons": {"bazooka9000": {"kills": 99}, "smg": "junk"}}))
	_check(not p.weapons.has("bazooka9000"), "unknown weapons and junk are ignored")


func _weapon_unlocks() -> void:
	var cats := {}
	for w in Unlocks.unlocked_weapons(1):
		cats[String(WeaponData.WEAPONS[w].category)] = true
	_check(cats.size() == 7, "a starter in every category at level 1 (%s)" % str(cats.keys()))
	for w in WeaponData.PRIMARIES + WeaponData.SIDEARMS:
		var e := Progression.unlock_entry("weapon", w)
		if e.is_empty() or String(e.get("description", "")) == "":
			_fail("%s has no unlock entry with a description" % w)
	_check(Unlocks.is_default_weapon("dmr_ranger") and not Unlocks.is_default_weapon("dmr_warden"), "default availability is marked")
	_check(Unlocks.weapon_unlocked("ar_battle", 28) and not Unlocks.weapon_unlocked("ar_battle", 27), "the FR-17 at level 28 exactly")
	_check(Unlocks.unlocked_weapons(50).size() == 18, "all 18 by level 50 (by 33 in fact)")
	_check(not Unlocks.weapon_unlocked("launcher", 50), "the map's launcher is never a loadout weapon")


func _attachment_unlocks() -> void:
	var no := {}
	_check(Unlocks.attachment_unlocked("red_dot", "rifle", 1, no), "a weapon's own default part is always available (AR-7 red dot)")
	_check(not Unlocks.attachment_unlocked("red_dot", "smg", 1, no) and Unlocks.attachment_unlocked("red_dot", "smg", 1, {"smg": 2}),
			"mastery 2 unlocks the red dot on another weapon (K5)")
	_check(not Unlocks.attachment_unlocked("holo", "rifle", 1, {"rifle": 4}) and Unlocks.attachment_unlocked("holo", "rifle", 1, {"rifle": 5}),
			"the holographic sight at mastery 5")
	_check(not Unlocks.attachment_unlocked("suppressor", "rifle", 9, {"rifle": 20}) and Unlocks.attachment_unlocked("suppressor", "rifle", 10, {"rifle": 13}),
			"player level and mastery together: the suppressor (level 10, mastery 13)")
	_check(Unlocks.attachment_unlocked("suppressor", "pistol", 1, {"pistol": 8}), "a category override: on a pistol, mastery 8 only")
	_check(Unlocks.attachment_unlocked("scope_3x", "dmr_ranger", 1, {"dmr_ranger": 5}) and not Unlocks.attachment_unlocked("scope_3x", "rifle", 1, {"rifle": 5}),
			"the 3x scope early on marksman rifles, later on others")
	_check(Unlocks.attachment_unlocked("iron_sights", "rifle", 1, no), "flip-up irons are always available")
	_check(not Unlocks.attachment_unlocked("laser_cannon", "rifle", 50, {"rifle": 20}), "an unknown attachment is never unlocked")
	# Unlocked isn't compatible.
	_check(Unlocks.attachment_unlocked("vertical_grip", "lmg_anvil", 50, {"lmg_anvil": 20}) and not Unlocks.can_fit("vertical_grip", "lmg_anvil", 50, {"lmg_anvil": 20}),
			"unlocked but incompatible still can't be fitted (a grip on the belt-fed MG-60)")
	var f := Unlocks.filter_config("rifle", {"optic": "holo", "muzzle": "suppressor", "underbarrel": "vertical_grip"}, 1, {"rifle": 3})
	_check(f.config == {"underbarrel": "vertical_grip"} and f.locked.size() == 2, "a configuration keeps only what is unlocked (%s)" % str(f.config))
	var cats := {}
	for a in AttachmentCatalog.all_ids():
		var d = AttachmentCatalog.get_def(a)
		if not d.unlock_requirement.is_empty():
			cats[d.category] = true
	_check(cats.size() == 6, "every attachment category has unlock requirements (%s)" % str(cats.keys()))
	var steps := {}
	for a in ["red_dot", "vertical_grip", "holo", "mag_extended", "compensator", "scope_3x", "sling_mount"]:
		steps[a] = int(AttachmentCatalog.get_def(a).unlock_requirement.get("mastery", 0))
	_check(steps.red_dot == 2 and steps.vertical_grip == 3 and steps.holo == 5 and steps.compensator == 10 and steps.scope_3x == 15
			and steps.sling_mount == 20, "the example ladder: red dot 2, grip 3, holo 5, muzzle 10, magnified 15, cosmetic 20 (%s)" % str(steps))


func _awards() -> void:
	var p = Profile.new()
	var r: Dictionary = p.apply_match(_m("dupe", {"kills": 3, "weapons": {"rifle": {"kills": 3, "used": true}}}))
	var xp: int = p.xp
	var wxp: int = p.weapon_xp("rifle")
	for i in 30:
		p.apply_match(_m("fill%d" % i, {}))
	var again: Dictionary = p.apply_match(_m("dupe", {"kills": 3, "weapons": {"rifle": {"kills": 3, "used": true}}}))
	_check(again.duplicate and p.weapon_xp("rifle") == wxp and p.recent.size() == 20, "a match id is refused even after it left the 20-match history")
	_check(p.matches == 31 and p.xp >= xp, "the other matches all counted")
	var lvl: Dictionary = p.apply_match(_m("unl", {"weapons": {"rifle": {"kills": 40, "used": true}}}))
	_check(lvl.new_attachments.any(func(a: Dictionary) -> bool: return a.weapon == "rifle" and a.id == "holo"),
			"new attachment unlocks are reported (AR-7 holographic)")


# --- Saves ---------------------------------------------------------------------------------

func _saves() -> void:
	_clear(Profile.file)
	var p = Profile.load_profile()
	p.apply_match(_m("s1", {"kills": 9, "assists": 2, "weapons": {"smg": {"kills": 9, "assists": 2, "used": true}}}))
	p.attachments = {"smg": {"optic": "red_dot"}}
	_check(p.save(), "a profile with weapon progress saves")
	var q = Profile.load_profile()
	_check(q.weapon_xp("smg") == p.weapon_xp("smg") and q.weapons.smg.kills == 9 and q.assists == 2 and q.has_match("s1")
			and q.attachments == {"smg": {"optic": "red_dot"}}, "and loads back: weapon XP, kills, assists, processed ids, attachments")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Profile.file))
	_check(int(data.version) == ProfileStore.VERSION and int(data.progress.schema) == ProfileStore.PROGRESSION_SCHEMA
			and data.unlocks.weapons.has("smg") and data.has("processed"), "the file holds the schema version, unlocks and processed ids")
	# A version 3 file (before Phase 19).
	_clear(Profile.file)
	var v3 := JSON.stringify({"version": 3, "profile_id": "0123456789abcdef0123456789abcdef", "name": "Ada", "xp": 16000,
			"stats": {"matches": 40, "wins": 25, "draws": 3, "losses": 12, "kills": 300, "deaths": 120, "headshots": 50, "lan_matches": 4, "abandoned": 1},
			"progress": {"best_rank": 4}, "cosmetics": {"camo": "night"}, "attachments": {"rifle": {"optic": "holo"}},
			"recent": [{"match_id": "old1", "at": 1, "map": "compound", "mode": "tdm", "difficulty": "normal", "duration": 300, "result": "win", "kills": 9, "deaths": 2, "headshots": 1, "xp": 400, "lan": false}]})
	_write(Profile.file, v3)
	var m = Profile.load_profile()
	_check(m.source == "migrated" and m.level() == 10 and m.xp == Progression.migrate_v4_xp(16000),
			"a version 3 profile keeps its level (10) on the new table (%d XP)" % m.xp)
	_check(m.matches == 40 and m.kills == 300 and m.abandoned == 1 and m.camo == "night" and m.name == "Ada"
			and m.attachments == {"rifle": {"optic": "holo"}} and m.best_rank >= 4, "statistics, name, sleeves and attachment configurations are kept")
	_check(m.has_match("old1") and m.weapons.is_empty(), "its matches count as processed; weapon progress starts now")
	_check(FileAccess.get_file_as_string(Profile.file.get_basename() + ".v3.json") == v3, "the original is kept exactly, as .v3.json")
	_check(m.save() and Profile.load_profile().source != "migrated" and Profile.load_profile().xp == m.xp, "converted once")
	# Damaged progression.
	_clear(Profile.file)
	_write(Profile.file, JSON.stringify({"version": 4, "xp": 5000, "name": "Bo", "stats": {"matches": 3},
			"weapons": "garbage", "processed": 42}))
	var d = Profile.load_profile()
	_check(d.xp == 5000 and d.name == "Bo" and d.weapons.is_empty() and d.processed.is_empty() and d.notice.contains("weapon progress"),
			"damaged weapon progress is reset, the rest kept, and the player told (%s)" % d.notice)
	_clear(Profile.file)
	_write(Profile.file, JSON.stringify({"version": 4, "xp": 100, "weapons": {"rifle": {"xp": -50, "kills": "x", "headshots": 9},
			"nonsense": {"xp": 1}, "smg": {"xp": 99999999}}}))
	var e = Profile.load_profile()
	_check(e.weapon_xp("rifle") == 0 and e.weapons.rifle.headshots == 0 and not e.weapons.has("nonsense") and e.weapon_xp("smg") == Progression.weapon_max_xp(),
			"bad weapon values are put in range; unknown weapons dropped")
	_clear(Profile.file)


func _lan_validation() -> void:
	var claim := LanLobby.clean_progress({"level": 9999, "mastery": {"rifle": 77, "nope": 5, "smg": "x"}})
	_check(claim.level == Progression.max_level() and claim.mastery == {"rifle": Progression.max_mastery()}, "a stated progression is kept in range (%s)" % str(claim))
	_check(LanLobby.clean_progress("junk").level == 1, "junk counts as level 1")
	var low := LanLobby.allowed_loadout("ar_battle", "pistol_magnum", {"rifle": {"optic": "holo", "muzzle": "birdcage"}}, {"level": 5, "mastery": {"rifle": 3}})
	_check(low.primary == "rifle" and low.sidearm == "pistol" and low.attachments == {"rifle": {"muzzle": "birdcage"}} and low.refused == 3,
			"the host refuses weapons and attachments the stated progression doesn't unlock (%s)" % str(low))
	var high := LanLobby.allowed_loadout("ar_battle", "pistol_magnum", {"rifle": {"optic": "holo"}}, {"level": 30, "mastery": {"rifle": 5}})
	_check(high.primary == "ar_battle" and high.sidearm == "pistol_magnum" and high.attachments == {"rifle": {"optic": "holo"}} and high.refused == 0,
			"and accepts what it does")
	_check(LanLobby.PROTOCOL >= 7, "the LAN protocol is bumped for stated progression")


func _dev_tools() -> void:
	var p = Profile.new()
	var real: String = Profile.file
	Profile.file = Profile.PATH
	_check(Dev.grant_xp(p, 500).begins_with("refused") and p.xp == 0, "the dev tools refuse the player's own profile")
	Profile.file = real
	_check(Dev.set_level(p, 12) == "" and p.level() == 12, "set a level (test profile)")
	_check(Dev.set_mastery(p, "rifle", 7) == "" and p.weapon_level("rifle") == 7, "set a weapon's mastery")
	_check(Dev.unlock_all(p) == "" and p.unlocked_weapons.size() == 18 and p.weapon_level("pistol_viper") == Progression.max_mastery(), "unlock everything")
	var r := Dev.simulate(p, {"kills": 3, "result": "win"})
	_check(not r.has("error") and int(r.xp_gained) >= 0, "simulate a match through the real award")
	_check(Dev.inspect(p).contains("level 50"), "inspect")
	_check(Dev.reset(p) == "" and p.xp == 0 and p.weapons.is_empty(), "reset")
	_clear(Profile.file)


# --- In the game ---------------------------------------------------------------------------

func _rejection() -> void:
	var p = main.profile
	p.xp = 0
	p.weapons = {}
	p.attachments = {"rifle": {"optic": "holo", "underbarrel": "vertical_grip"}, "smg": {"optic": "red_dot"}}
	# (Phase 20: the active loadout's configuration is what the AR-7 wears.)
	p.loadouts = load("res://scripts/loadouts.gd").defaults()
	p.loadouts.items[0].primary_config = {"optic": "holo", "underbarrel": "vertical_grip"}
	p.refresh_unlocks()
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "primary": "ar_battle", "sidearm": "pistol_magnum", "score_limit": 50, "time_limit": 600})
	await _frames(5)
	_check(main.player.weapon.weapon_ids() == ["rifle", "pistol"], "locked weapons never reach a match: the starters instead (%s)" % str(main.player.weapon.weapon_ids()))
	_check(main.player.attachments.config("rifle").is_empty() and main.player.attachments.config("smg").is_empty(),
			"locked attachments aren't worn (holo, grip, red dot at mastery 1)")
	_check(p.attachments.rifle == {"optic": "holo", "underbarrel": "vertical_grip"} and p.loadouts.items[0].primary_config.size() == 2,
			"and the saved configurations are left as they were")
	p.weapons = {"rifle": {"xp": int(Progression.mastery_levels()[4])}}
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "easy", "primary": "rifle", "score_limit": 50, "time_limit": 600})
	await _frames(5)
	_check(main.player.attachments.config("rifle") == {"optic": "holo", "underbarrel": "vertical_grip"}, "once unlocked (mastery 5), they are worn")
	main.back_to_menu()
	await _frames(3)


## A real match: damage and kills through the gameplay authority, so the weapon in
## each event is the one the authority saw.
func _real_match() -> void:
	var p = main.profile
	p.xp = 0
	p.weapons = {}
	p.attachments = {}
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 1, "difficulty": "normal", "score_limit": 3, "time_limit": 600})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	var ally = m.bots.filter(func(b) -> bool: return b.team == player.team)[0]
	var enemy = m.bots.filter(func(b) -> bool: return b.team != player.team)[0]
	for b in m.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	m.countdown_left = 0.0
	main.authority.combat_enabled = true
	var auth = main.authority
	auth.spawn_protection = 0.0
	# 1. The player wounds the enemy with the K5; the ally finishes it: an assist (K5).
	auth.damage_source = "smg"
	auth.apply_damage(enemy, 30, "body", player.global_position, player)
	auth.damage_source = "rifle"
	auth.apply_damage(enemy, 999, "body", ally.global_position, ally)
	auth.damage_source = ""
	await _frames(int(60 * (m.BOT_RESPAWN + 0.5)))
	# 2. Two kills by the player: a headshot with the AR-7, then the P9.
	auth.damage_source = "rifle"
	auth.apply_damage(enemy, 999, "head", player.global_position, player)
	auth.damage_source = ""
	await _frames(int(60 * (m.BOT_RESPAWN + 0.5)))
	auth.damage_source = "pistol"
	auth.apply_damage(enemy, 999, "body", player.global_position, player)
	auth.damage_source = ""
	var row: Dictionary = m.stats[player]
	_check(int(row.kills) == 2 and int(row.headshots) == 1 and int(row.assists) == 1, "the match counts 2 kills, 1 headshot, 1 assist (%s)" % str(row))
	_check(row.weapons.rifle.kills == 1 and row.weapons.rifle.headshots == 1 and row.weapons.pistol.kills == 1
			and row.weapons.smg.assists == 1 and int(row.weapons.smg.get("kills", 0)) == 0, "each event is credited to the weapon that dealt it")
	_check(int(m.stats[ally].kills) == 1 and int(m.stats[ally].assists) == 0, "the killer gets the kill, not an assist")
	# The third kill (by the ally) ends it at 3.
	await _frames(int(60 * (m.BOT_RESPAWN + 0.5)))
	auth.damage_source = "rifle"
	auth.apply_damage(enemy, 999, "body", ally.global_position, ally)
	auth.damage_source = ""
	for i in 120:
		await process_frame
		if not main.last_match_progress.is_empty():
			break
	var res: Dictionary = main.last_match_progress
	_check(not res.is_empty() and not res.duplicate and res.result == "win", "the match ends in a win and is recorded")
	var b: Dictionary = res.get("breakdown", {})
	_check(int(b.kills) == 200 and int(b.headshots) == 50 and int(b.assists) == 50 and int(b.completion) == 250 and int(b.result) == 500
			and int(res.xp_gained) == 1050, "player XP: eliminations 200, headshot 50, assist 50, completion 250, victory 500 = 1,050 (%d)" % int(res.get("xp_gained", 0)))
	_check(p.weapon_xp("rifle") == 100 + 50 and p.weapon_xp("pistol") == 100 and p.weapon_xp("smg") == 50,
			"weapon XP to each weapon: AR-7 150, P9 100, K5 50 (%s)" % str(p.weapons))
	var rs = main.hud.results
	_check(rs.level_label.text.begins_with("Level %d" % p.level()) and rs.level_bar.visible, "the results screen shows the level and its progress (%s)" % rs.level_label.text)
	_check(rs.weapons_box.get_child_count() >= 4, "and each weapon's XP and mastery")
	var text := ""
	for c in rs._xp_box.get_children():
		text += c.text + "\n"
	_check(text.contains("Eliminations  +200") and text.contains("Assists  +50") and text.contains("Match completion  +250") and text.contains("Victory  +500"),
			"the XP breakdown, item by item (%s)" % text.replace("\n", " | "))
	var saved = Profile.load_profile()
	_check(saved.xp == p.xp and saved.weapon_xp("rifle") == 150, "saved on this computer")
	# Returning to the results screen awards nothing more.
	var xp: int = p.xp
	var dup: Dictionary = main.record_match(m.player_match_report())
	main.hud.show_progress(dup)
	_check(dup.duplicate and p.xp == xp and p.weapon_xp("rifle") == 150 and p.matches == 1, "recording it again awards nothing")
	main.back_to_menu()
	await _frames(3)


func _domination_capture() -> void:
	var p = main.profile
	main.play_match({"mode": "dom", "allies": 0, "enemies": 1, "difficulty": "normal", "score_limit": 200, "time_limit": 600})
	await _frames(5)
	var m = main.skirmish
	for b in m.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	var z: Dictionary = m.dom.zones[0]
	main.player.global_position = z.pos + Vector3(0.5, 0.0, 0.5)
	await _frames(2)
	m._on_zone_event(String(z.id), "captured", main.player.team)
	var row: Dictionary = m.stats[main.player]
	var w := String(main.player.arsenal.weapon_id())
	_check(int(row.objectives) == 1 and int(row.weapons[w].objectives) == 1, "a capture credits the player in the zone, and the weapon in hand")
	m.bots[0].global_position = z.pos
	m._on_zone_event(String(z.id), "captured", m.bots[0].team)
	_check(int(m.stats[m.bots[0]].objectives) == 1 and int(row.objectives) == 1, "only the capturing team's soldiers")
	main.player.global_position = z.pos + Vector3(40, 0, 0)
	m._on_zone_event(String(z.id), "captured", main.player.team)
	_check(int(row.objectives) == 1, "not when outside the zone")
	main.back_to_menu()
	await _frames(3)


func _no_xp_cases() -> void:
	var p = main.profile
	var before: int = p.xp
	var matches: int = p.matches
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 1, "difficulty": "normal", "score_limit": 50, "time_limit": 600})
	await _frames(5)
	var enemy = main.skirmish.bots[0]
	main.authority.spawn_protection = 0.0
	main.skirmish.countdown_left = 0.0
	main.authority.combat_enabled = true
	main.authority.damage_source = "rifle"
	main.authority.apply_damage(enemy, 999, "body", main.player.global_position, main.player)
	main.authority.damage_source = ""
	main.back_to_menu()  # left before the end
	await _frames(3)
	_check(p.xp == before and p.matches == matches, "a match left before it ends gives no XP")
	main.play("range", "normal")
	await _frames(10)
	main.back_to_menu()
	await _frames(3)
	_check(p.xp == before and p.matches == matches, "the training ground gives no XP")
	_check(root.find_children("*", "HTTPRequest", true, false).is_empty(), "progression is offline: no web requests anywhere")


func _notices() -> void:
	var p = Profile.new()
	p.xp = int(Progression.levels()[1]) - 100
	p.weapons = {"rifle": {"xp": int(Progression.mastery_levels()[3]) - 50}}
	var pv := ProgressPreview.new()
	pv.start(p, "normal")
	var n := pv.update({"kills": 1, "headshots": 0, "weapons": {"rifle": {"kills": 1}}})
	var kinds := n.map(func(x: Dictionary) -> String: return String(x.kind))
	_check("level" in kinds and "weapon_level" in kinds and "attachment" in kinds, "a kill that passes a level and a mastery level announces both, and the new attachment (%s)" % str(kinds))
	_check(pv.update({"kills": 1, "headshots": 0, "weapons": {"rifle": {"kills": 1}}}).is_empty(), "each only once")
	var hud = main.hud
	hud.notices.clear_all()
	for x in n:
		hud.notices.push(String(x.title), String(x.detail))
	_check(hud.notices.visible and hud.notices.shown.size() == 1 and hud.notices.queue.size() == n.size() - 1,
			"the HUD shows one notice at a time; the rest wait in a queue")


# --- Helpers -------------------------------------------------------------------------------

func _m(id: String, extra: Dictionary) -> Dictionary:
	var m := {"match_id": id, "mode": "tdm", "map": "compound", "difficulty": "normal", "result": "loss", "kills": 0, "deaths": 0, "headshots": 0}
	m.merge(extra, true)
	return m


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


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
