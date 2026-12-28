## Challenge and achievement checks (Phase 21), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/challenge_test.gd
## - Definitions: every weapon's lines and tiers, the general challenges and
##   achievements, all achievable with the game's content.
## - Progress, completion, tiers, weapon tracking, rewards (XP, weapon XP, titles,
##   medals, mastery finishes), never twice.
## - Saves: save and load, version 5 to 6 (and older), corrupted challenge data.
## - Mastery finishes: unlocked by tiers, shared materials, in loadouts and LAN rules.
## - The game: a single-player match counts streaks and multi-eliminations, the HUD
##   announces challenges once, the results screen lists them, the Challenges page and
##   its filters, titles; bots unchanged.
## Uses its own settings and profile files, never the player's.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Challenges := preload("res://scripts/challenges.gd")
const Progression := preload("res://scripts/progression.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const Dev := preload("res://scripts/dev/progression_dev.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_challenge_settings.cfg"
	_clear(Settings.file)
	Profile.file = "user://test_challenge_profile.json"
	_clear(Profile.file)
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _clear(path: String) -> void:
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))
	for v in ["v3", "v4", "v5"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path.get_basename() + ".%s.json" % v))


func _run() -> void:
	_definitions()
	_progress_and_completion()
	_weapon_tiers()
	_rewards_once()
	_achievements()
	_finishes()
	_saves()
	_corrupted()
	_lan_rules()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _match()
	await _menu()
	main.queue_free()
	await process_frame
	_clear(Settings.file)
	_clear(Profile.file)
	print("")
	if _failed:
		print("CHALLENGE TEST FAILED")
		quit(1)
	else:
		print("challenge test passed: %d checks" % _count)
		quit(0)


## A match report as skirmish.gd report_for makes it.
func _m(id: String, extra := {}) -> Dictionary:
	var m := {"match_id": id, "map": "compound", "mode": "tdm", "difficulty": "normal", "result": "loss", "kills": 0,
			"deaths": 1, "headshots": 0, "assists": 0, "objectives": 0, "weapons": {}, "best_streak": 0, "multi_kills": 0}
	m.merge(extra, true)
	return m


func _ids(r: Dictionary) -> Array:
	return (r.get("challenges", []) as Array).map(func(c: Dictionary) -> String: return String(c.id))


# --- Definitions ---------------------------------------------------------------------------

func _definitions() -> void:
	var defs := Challenges.definitions()
	var weapons := Challenges.weapons()
	_check(weapons.size() == WeaponData.PRIMARIES.size() + WeaponData.SIDEARMS.size() and "launcher" not in weapons,
			"every selectable weapon has challenges (%d), the launcher pickup none" % weapons.size())
	_check(Challenges.count("line") == weapons.size() * 4 * 5 and Challenges.count("tier") == weapons.size() * 5,
			"four lines (eliminations, headshots, matches, streak) by five tiers per weapon, and the tiers (%d + %d)"
			% [Challenges.count("line"), Challenges.count("tier")])
	_check(Challenges.tiers().map(func(t: Dictionary) -> String: return t.name) == ["Bronze", "Silver", "Gold", "Platinum", "Master"],
			"tiers: Bronze, Silver, Gold, Platinum, Master")
	var rising := true
	for line in Challenges.data().weapon_lines:
		for i in range(1, 5):
			rising = rising and int(line.targets[i]) > int(line.targets[i - 1]) and int(line.xp[i]) > int(line.xp[i - 1])
	_check(rising, "each tier is harder than the last, and pays more")
	var cats := {}
	for d in defs:
		cats[d.category] = true
	_check(["weapon", "mastery", "combat", "match", "general", "career"].all(func(c: String) -> bool: return cats.has(c)),
			"categories: weapon, mastery, combat, match, general, career (%s)" % str(cats.keys()))
	_check(Challenges.count("achievement") >= 8 and Challenges.count() >= 400, "%d challenges, %d achievements" % [Challenges.count() - Challenges.count("achievement"), Challenges.count("achievement")])
	var ids := {}
	var ok := true
	for d in defs:
		ok = ok and not ids.has(d.id)
		ids[d.id] = true
	_check(ok, "every id is unique")
	# Achievable with the game's content: maps, modes, categories, levels, mastery.
	var known := Challenges.STATS + Challenges.SETS + Challenges.PROFILE_STATS + ["w.kills", "w.headshots", "w.matches", "w.best_streak",
			"d.level", "d.weapons_unlocked", "d.weapons_mastered", "d.best_tier", ""]
	var bad := defs.filter(func(d: Dictionary) -> bool: return String(d.stat) not in known)
	_check(bad.is_empty(), "every counter is one the game tracks (%s)" % str(bad.map(func(d: Dictionary) -> String: return d.id)))
	var d_maps := Challenges.get_def("c:maps_all")
	var d_modes := Challenges.get_def("c:modes_all")
	var d_cats := Challenges.get_def("c:categories_all")
	_check(int(d_maps.target) <= MapCatalog.ORDER.size() and int(d_modes.target) <= 3 and int(d_cats.target) == Challenges.CATEGORIES.size()
			and Challenges.CATEGORIES.all(func(c: String) -> bool: return not WeaponData.in_category(c).is_empty()),
			"maps, modes and categories asked for all exist (%d maps, 3 modes, %d categories)" % [MapCatalog.ORDER.size(), Challenges.CATEGORIES.size()])
	_check(int(Challenges.get_def("a:elite_operator").target) == Progression.max_level()
			and int(Challenges.get_def("a:arsenal").target) == Unlocks.unlocked_weapons(Progression.max_level()).size(),
			"Elite Operator is the top level (%d); Arsenal is every weapon (%d)" % [Progression.max_level(), int(Challenges.get_def("a:arsenal").target)])
	var lim: Dictionary = Progression.rules().limits
	var too_hard := defs.filter(func(d: Dictionary) -> bool:
		return String(d.stat) == "best_streak" and int(d.target) > int(lim.max_kills))
	_check(too_hard.is_empty(), "no streak is longer than a match allows")
	var diffs := {}
	for d in defs:
		if d.kind == "challenge":
			diffs[d.difficulty] = int(diffs.get(d.difficulty, 0)) + 1
	_check(diffs.has("easy") and diffs.has("intermediate") and diffs.has("advanced") and diffs.has("long"),
			"a mix: easy, intermediate, advanced and long-term (%s)" % str(diffs))


# --- Progress and completion ---------------------------------------------------------------

func _progress_and_completion() -> void:
	var p = Profile.new()
	_check(p.challenges.completed.is_empty() and int(p.challenges.stats.best_streak) == 0, "a new profile starts with no progress")
	var d := Challenges.get_def("w:rifle:kills:bronze")
	_check(Challenges.progress(p, d).value == 0 and Challenges.progress(p, d).target == 10, "AR-7 Bronze Eliminations: 0 / 10")
	var r: Dictionary = p.apply_match(_m("p1", {"kills": 6, "headshots": 2, "best_streak": 3, "multi_kills": 1,
			"weapons": {"rifle": {"kills": 6, "headshots": 2, "used": true, "best_streak": 3}}}))
	var pr := Challenges.progress(p, d)
	_check(pr.value == 6 and is_equal_approx(pr.fraction, 0.6) and not pr.done, "after 6 eliminations: 6 / 10, 60%")
	var got := _ids(r)
	_check("c:first_contact" in got and "c:first_headshot" in got and "c:first_multi" in got and "c:streak_3" in got and "c:first_match" in got,
			"the first match completes First Contact, Clean Shot, Double Down, On a Roll, Boots on the Ground (%s)" % str(got))
	_check("w:rifle:streak:bronze" in got and "w:rifle:headshots:bronze" not in got, "weapon lines from its own counts: AR-7 Bronze Streak (3 in a row) yes, Headshots (2 of 3) not yet")
	_check(r.progressed.any(func(x: Dictionary) -> bool: return x.id == "w:rifle:kills:bronze" and int(x.value) == 6 and int(x.before) == 0),
			"the result lists what progressed (AR-7 Eliminations 0 → 6)")
	var r2: Dictionary = p.apply_match(_m("p2", {"kills": 5, "headshots": 1, "weapons": {"rifle": {"kills": 5, "headshots": 1, "used": true}}}))
	_check("w:rifle:kills:bronze" in _ids(r2) and "w:rifle:headshots:bronze" in _ids(r2) and Challenges.progress(p, d).done,
			"the second match completes the AR-7's Bronze Eliminations (11 / 10) and Headshots")
	# Only the weapon that did it.
	_check(Challenges.progress(p, Challenges.get_def("w:smg:kills:bronze")).value == 0, "the K5's challenges don't move")
	# Streak from the counts, kept in range.
	var p3 = Profile.new()
	p3.apply_match(_m("s1", {"kills": 2, "best_streak": 40, "multi_kills": 9, "weapons": {"smg": {"kills": 2, "best_streak": 30}}}))
	_check(int(p3.challenges.stats.best_streak) == 2 and int(p3.challenges.stats.multi_kills) == 1
			and int(p3.challenges.weapons.smg.best_streak) == 2,
			"a report claiming more streak or multi-eliminations than eliminations is clamped (2, 1, 2)")
	# Flawless, hard wins, maps, modes, categories, loadouts.
	var p4 = Profile.new()
	p4.apply_match(_m("f1", {"kills": 5, "deaths": 0, "result": "win", "difficulty": "hard", "map": "industrial", "mode": "dom", "loadout": "assault",
			"weapons": {"rifle": {"kills": 3}, "shotgun": {"kills": 1}, "pistol": {"kills": 1}}}))
	p4.apply_match(_m("f2", {"kills": 4, "deaths": 0, "result": "win", "difficulty": "nightmare", "map": "woodland", "mode": "ffa", "loadout": "c-12345678",
			"weapons": {"sniper": {"kills": 4}}}))
	var st: Dictionary = p4.challenges
	_check(int(st.stats.flawless) == 1 and int(st.stats.hard_wins) == 2 and int(st.stats.nightmare_wins) == 1,
			"flawless (5+ eliminations, no deaths) once; two Hard-or-Nightmare wins, one Nightmare")
	_check(st.sets.maps.size() == 2 and st.sets.modes.size() == 2 and st.sets.categories.size() == 4 and st.sets.loadouts.size() == 2,
			"maps, modes, weapon categories and loadouts used (%s)" % str(st.sets))
	_check(Challenges.is_done(p4, "c:categories_3") and Challenges.is_done(p4, "c:flawless_1") and Challenges.is_done(p4, "c:nightmare_win"),
			"Versatile, Untouched and Nightmare Fuel complete")


func _weapon_tiers() -> void:
	var p = Profile.new()
	# Exactly the four Bronze targets with the K5 in one match.
	var r: Dictionary = {}
	for i in 3:
		r = p.apply_match(_m("t%d" % i, {"kills": 4, "headshots": 1, "best_streak": 2,
				"weapons": {"smg": {"kills": 4, "headshots": 1, "used": true, "best_streak": 2}}}))
	_check(Challenges.weapon_tier(p, "smg") == 1 and Challenges.tier_id("smg", "bronze") in _ids(r),
			"the K5's four Bronze lines done: Bronze tier reached (%s)" % str(_ids(r)))
	_check(r.new_finishes.any(func(f: Dictionary) -> bool: return f.weapon == "smg" and f.finish == "mastery_bronze"), "and its Bronze finish")
	_check(Challenges.weapon_tier(p, "rifle") == 0, "other weapons have no tier")
	_check(r.tiers.any(func(t: Dictionary) -> bool: return t.weapon == "smg" and t.next == "Silver" and t.lines.size() == 4),
			"the result shows the way to the K5's Silver tier")
	# A tier needs all four lines: lots of kills but no streak, no tier.
	var q = Profile.new()
	q.apply_match(_m("n1", {"kills": 60, "headshots": 30, "best_streak": 1, "weapons": {"shotgun": {"kills": 60, "headshots": 30, "used": true, "best_streak": 1}}}))
	_check(Challenges.is_done(q, "w:shotgun:kills:silver") and not Challenges.is_done(q, Challenges.tier_id("shotgun", "bronze")),
			"Silver Eliminations alone is no tier: the Bronze tier needs its streak and matches too")


func _rewards_once() -> void:
	var p = Profile.new()
	var xp0: int = p.xp
	var r: Dictionary = p.apply_match(_m("r1", {"kills": 1, "weapons": {"rifle": {"kills": 1, "used": true}}}))
	var expect := 0
	for c in r.challenges:
		expect += int(Challenges.get_def(String(c.id)).reward.get("xp", 0))
	_check(r.challenge_xp == expect and p.xp == xp0 + int(r.xp_gained) + expect, "challenge XP is added once, on top of the match's (%d)" % expect)
	var again: Dictionary = p.apply_match(_m("r1", {"kills": 1}))
	_check(again.duplicate and again.challenges.is_empty() and p.xp == xp0 + int(r.xp_gained) + expect, "the same match again: nothing, no reward twice")
	var before: int = p.xp
	var none := Challenges.evaluate(p)
	_check(none.is_empty() and p.xp == before, "evaluating again completes nothing and gives nothing")
	# Weapon XP to the line's weapon.
	var q = Profile.new()
	var r2: Dictionary = q.apply_match(_m("w1", {"kills": 10, "weapons": {"pistol": {"kills": 10, "used": true}}}))
	var wx := 0
	for c in r2.challenges:
		if String(c.weapon) == "pistol":
			wx += int(c.reward.get("weapon_xp", 0))
	_check(wx > 0 and q.weapon_xp("pistol") == Progression.weapon_xp({"kills": 10, "used": true}, "normal") + wx,
			"weapon challenges give their weapon XP to that weapon (%d)" % wx)
	# A completed entry can't be completed again even if the counters say so.
	var n: int = q.challenges.completed.size()
	Challenges.evaluate(q)
	_check(q.challenges.completed.size() == n, "completed entries are kept, never repeated")


func _achievements() -> void:
	var p = Profile.new()
	Dev.set_level(p, Progression.max_level())
	var done := Challenges.evaluate(p)
	var ids := done.map(func(c: Dictionary) -> String: return c.id)
	_check("a:elite_operator" in ids and "a:arsenal" in ids, "reaching the top level: Elite Operator and Arsenal")
	_check("Elite Operator" in p.challenges.titles and "Quartermaster" in p.challenges.titles
			and "elite_operator" in p.challenges.medals, "with their titles and medals")
	var xp: int = p.xp
	_check(Challenges.evaluate(p).is_empty() and p.xp == xp, "unlocked only once")
	var q = Profile.new()
	for w in ["rifle", "smg", "shotgun", "sniper", "pistol"]:
		Dev.set_mastery(q, w, Progression.max_mastery())
	var got := Challenges.evaluate(q).map(func(c: Dictionary) -> String: return c.id)
	_check("a:weapon_specialist" in got and "a:master_of_arms" in got, "five weapons at mastery 20: Weapon Specialist and Master of Arms")
	_check(q.set_title("Master of Arms") and q.title() == "Master of Arms" and not q.set_title("Grandmaster") and q.title() == "Master of Arms",
			"an unlocked title can be shown; a locked one can't")


func _finishes() -> void:
	_check(["mastery_bronze", "mastery_silver", "mastery_gold", "mastery_platinum", "mastery_master"].all(func(f: String) -> bool: return WeaponFinishes.has(f)),
			"five mastery finishes")
	var p = Profile.new()
	Dev.set_mastery(p, "rifle", 20)
	_check(not Unlocks.finish_unlocked("mastery_gold", "rifle", 50, p.mastery(), p.earned()), "mastery 20 alone doesn't unlock the Gold finish: it takes the Gold tier")
	for t in ["bronze", "silver", "gold"]:
		p.challenges.completed[Challenges.tier_id("rifle", t)] = {"at": 0, "claimed": true, "retro": false}
	_check(Unlocks.finish_unlocked("mastery_gold", "rifle", 1, {}, p.earned()) and not Unlocks.finish_unlocked("mastery_gold", "smg", 1, {}, p.earned())
			and not Unlocks.finish_unlocked("mastery_platinum", "rifle", 1, {}, p.earned()),
			"the AR-7's Gold tier unlocks Gold on the AR-7 only, not Platinum")
	_check(Unlocks.describe_finish("mastery_gold") == "Gold mastery tier", "its requirement in words")
	var mats := {}
	for f in ["mastery_bronze", "mastery_silver", "mastery_gold", "mastery_platinum", "mastery_master"]:
		var key: String = WeaponFinishes.material_for(f, "polymer")
		mats[key] = WeaponMaterials.get_material(key)
	_check(mats.size() == 5 and mats.keys().all(func(k: String) -> bool: return WeaponMaterials.get_material(k) == mats[k]),
			"each has its own material, shared (the same one every time)")
	var cols := mats.keys().map(func(k: String) -> Color: return WeaponMaterials.FINISHES[k][0])
	var distinct := true
	for i in cols.size():
		for j in range(i + 1, cols.size()):
			var a: Color = cols[i]
			var b: Color = cols[j]
			distinct = distinct and (absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)) > 0.15
	_check(distinct, "and the five look different (base colours apart)")
	# In loadouts: set, then usable only while earned.
	p.loadouts = Loadouts.defaults()
	_check(Loadouts.set_finish(p.loadouts, "assault", "primary", "mastery_gold", 1, {}, p.earned()) == "", "a loadout can wear it")
	_check(Loadouts.set_finish(p.loadouts, "assault", "primary", "mastery_master", 1, {}, p.earned()).begins_with("Locked"), "not one not earned")
	_check(p.usable_loadout().primary_config.get("finish") == "mastery_gold", "and the match gets it")
	var m := WeaponVisuals.build("rifle", 1, {"finish": "mastery_gold"})
	var tp := WeaponVisuals.build("rifle", 0, {"finish": "mastery_gold"})
	var found := false
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			if (mi as MeshInstance3D).get_surface_override_material(s) == WeaponMaterials.get_material("mastery_gold"):
				found = true
	_check(found and String(m.get_meta("finish")) == "mastery_gold" and String(tp.get_meta("finish")) == "mastery_gold",
			"first- and third-person models wear it (shared material)")
	m.free()
	tp.free()


# --- Saves ---------------------------------------------------------------------------------

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _saves() -> void:
	_clear(Profile.file)
	var p = Profile.load_profile()
	p.apply_match(_m("sv1", {"kills": 3, "best_streak": 3, "multi_kills": 1, "loadout": "assault", "weapons": {"rifle": {"kills": 3, "best_streak": 3, "used": true}}}))
	p.challenges.titles.append("Tester")
	p.set_title("Tester")
	_check(p.save(), "saves")
	var q = Profile.load_profile()
	var ka: Array = q.challenges.completed.keys()
	var kb: Array = p.challenges.completed.keys()
	ka.sort()
	kb.sort()
	_check(ka == kb and int(q.challenges.stats.best_streak) == 3
			and q.challenges.sets.loadouts == ["assault"] and q.title() == "Tester" and int(q.challenges.weapons.rifle.best_streak) == 3,
			"and loads back: completed ids, counters, sets, title, weapon streaks (%s / %s / %s / %s)" % [
			str(ka.size()) + " vs " + str(kb.size()), str(q.challenges.sets), q.title(), str(q.challenges.weapons)])
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Profile.file))
	_check(int(data.version) == 6 and data.challenges is Dictionary and data.challenges.has("mastery_finishes"), "the file is version 6 with the challenges")
	# A version 5 profile (Phase 20): past progress counts, without XP.
	_clear(Profile.file)
	var v5 := {"version": 5, "profile_id": "0123456789abcdef0123456789abcdef", "name": "Ada", "xp": 60000,
			"stats": {"matches": 30, "wins": 18, "kills": 250, "headshots": 80, "deaths": 90, "assists": 30, "objectives": 12},
			"progress": {"best_rank": 4, "schema": 1}, "attachments": {"rifle": {"optic": "holo"}},
			"weapons": {"rifle": {"xp": 9000, "kills": 120, "headshots": 45, "matches": 26, "best_level": 10}},
			"processed": ["m1"], "loadouts": Loadouts.defaults(), "recent": [{"match_id": "m1", "xp": 900}]}
	var text := JSON.stringify(v5)
	_write(Profile.file, text)
	var m = Profile.load_profile()
	_check(m.source == "migrated" and m.xp == 60000 and m.level() == Progression.level_for_xp(60000) and m.weapon_xp("rifle") == 9000
			and m.matches == 30 and m.loadouts.items.size() == 6 and m.attachments.rifle == {"optic": "holo"} and m.has_match("m1"),
			"a version 5 profile keeps XP, level, mastery, statistics, loadouts, attachments and history")
	_check(Challenges.is_done(m, "a:veteran") and Challenges.is_done(m, "w:rifle:kills:gold") and Challenges.is_done(m, "w:rifle:matches:gold")
			and not Challenges.is_done(m, "w:rifle:streak:bronze"),
			"its past counts complete what they reach (Veteran, AR-7 Gold eliminations), not streaks it never recorded")
	_check("Veteran" in m.challenges.titles and m.challenges.completed["a:veteran"].retro, "with titles and medals, marked as converted")
	_check(FileAccess.get_file_as_string(Profile.file.get_basename() + ".v5.json") == text, "the original is kept as .v5.json")
	_check(m.save() and Profile.load_profile().xp == 60000, "converted once: no XP for the past, and saving adds none")
	_clear(Profile.file)
	# Older (version 4: no loadouts, no challenges) still goes all the way.
	var v4 := v5.duplicate(true)
	v4.version = 4
	v4.erase("loadouts")
	_write(Profile.file, JSON.stringify(v4))
	var o = Profile.load_profile()
	_check(o.xp == 60000 and o.loadouts.items.size() == 7 and Challenges.is_done(o, "a:veteran"), "a version 4 profile gets loadouts and challenges too")
	_clear(Profile.file)


func _corrupted() -> void:
	_clear(Profile.file)
	_write(Profile.file, JSON.stringify({"version": 6, "xp": 3000, "name": "Bo", "stats": {"matches": 2, "kills": 4}, "challenges": "garbage"}))
	var p = Profile.load_profile()
	_check(p.xp == 3000 and p.notice.contains("challenge") and Challenges.is_done(p, "c:first_contact") and p.xp == 3000,
			"unreadable challenge data: the rest kept, the player told, totals still complete what they reach (no XP)")
	var junk := {"stats": {"best_streak": "lots", "multi_kills": -5, "flawless": 1e12}, "sets": {"maps": ["compound", 7, "compound"], "modes": "x"},
			"weapons": {"rifle": {"best_streak": 3}, "nope": {"best_streak": 9}, "smg": "bad"},
			"completed": {"c:first_contact": {"at": 5}, "c:from_the_future": true, 12: {}}, "titles": ["Veteran", 5, "Veteran"], "title": "Hacker"}
	var s := Challenges.sanitize(junk)
	_check(int(s.stats.best_streak) == 0 and int(s.stats.multi_kills) == 0 and int(s.stats.flawless) <= 1_000_000,
			"bad numbers become 0 or are capped")
	_check(s.sets.maps == ["compound"] and s.sets.modes == [] and s.weapons.keys() == ["rifle"], "bad sets and unknown weapons dropped")
	_check(s.completed.has("c:first_contact") and s.completed.has("c:from_the_future") and s.completed.size() == 2,
			"completed ids kept (a newer version's too), bad keys dropped")
	_check(s.titles == ["Veteran"] and s.title == "", "titles cleaned; a title not unlocked isn't shown")
	_clear(Profile.file)


func _lan_rules() -> void:
	var claim := {"level": 10, "mastery": {"rifle": 5}, "tiers": ["tier:rifle:bronze", "tier:rifle:gold", "tier:nope:gold", "c:first_contact", 7]}
	var clean := LanLobby.clean_progress(claim)
	_check(clean.tiers.keys().size() == 2 and clean.tiers.has("tier:rifle:gold"), "the host keeps only known tier ids from a stated progression")
	var a := LanLobby.allowed_loadout("rifle", "pistol", {"rifle": {"finish": "mastery_gold"}, "pistol": {"finish": "mastery_bronze"}}, clean)
	_check(a.attachments.get("rifle", {}) == {"finish": "mastery_gold"} and not a.attachments.has("pistol") and int(a.refused) == 1,
			"the host accepts a mastery finish the stated tiers unlock, refuses one they don't")
	_check(LanLobby.PROTOCOL >= 9, "the LAN protocol is bumped (stated tiers, streak counts)")


# --- In the game ---------------------------------------------------------------------------

func _match() -> void:
	var p = main.profile
	var hud = main.hud
	hud.show_state("start")
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "score_limit": 50, "primary": "rifle", "sidearm": "pistol"})
	await _frames(10)
	var sk = main.skirmish
	var player = main.player
	var bots: Array = sk.bots.filter(func(b) -> bool: return b.team != player.team)
	hud.notices.clear_all()
	var frames_before := Engine.get_physics_frames()
	# Three kills with the AR-7, quickly: a streak of 3 and a multi-elimination.
	for i in 3:
		var b = bots[i % bots.size()]
		if not b.alive:
			await _frames(300)
		main.authority.damage_source = "rifle"
		main.authority.apply_damage(b, 1000, "head" if i == 0 else "body", b.global_position, player)
		await _frames(2)
	var row: Dictionary = sk.stats[player]
	_check(int(row.kills) == 3 and int(row.best_streak) == 3 and int(row.multi_kills) == 1 and int(row.weapons.rifle.best_streak) == 3,
			"the match counts a streak of 3 and one multi-elimination, with the AR-7 (%d, %d, %d)" % [int(row.kills), int(row.best_streak), int(row.multi_kills)])
	await _frames(5)
	var shown: Array = hud.notices.shown + hud.notices.queue
	var titles := shown.map(func(n: Dictionary) -> String: return String(n.title))
	var details := shown.map(func(n: Dictionary) -> String: return String(n.detail))
	_check("Challenge completed" in titles and "First Contact" in details and "On a Roll" in details and "Double Down" in details,
			"the HUD announces completed challenges (%s)" % str(details))
	_check(details.count("First Contact") == 1, "each once, not for every elimination")
	_check(shown.any(func(n: Dictionary) -> bool: return String(n.get("extra", "")).contains("Reward")), "with its reward")
	_check(Challenges.is_done(p, "c:first_contact") == false, "only a preview: nothing is given before the match ends")
	# Dying ends the streak.
	main.authority.damage_source = "rifle"
	main.authority.apply_damage(player, 1000, "body", player.global_position, bots[0])
	await _frames(3)
	_check(int(sk.stats[player].streak) == 0 and int(sk.stats[player].best_streak) == 3, "dying ends the streak; the best is kept")
	player.respawn()
	await _frames(5)
	sk._end("score")
	for i in 120:
		await process_frame
		if not main.last_match_progress.is_empty():
			break
	var res: Dictionary = main.last_match_progress
	var got := _ids(res)
	_check("c:first_contact" in got and "c:streak_3" in got and "c:first_multi" in got and "a:first_blood" in got,
			"at the end the profile completes them (%s)" % str(got))
	_check(int(p.challenges.stats.best_streak) == 3 and int(p.challenges.weapons.rifle.best_streak) == 3, "and keeps the streak records")
	var rs = hud.results
	var lines: Array = rs.challenges_box.get_children().filter(func(c) -> bool: return c is Label).map(func(c) -> String: return c.text)
	_check(lines.size() > 1 and String(lines[0]).begins_with("CHALLENGES") and lines.any(func(l: String) -> bool: return l.contains("First Contact")),
			"the results screen lists completed challenges")
	_check(rs.challenges_box.get_children().any(func(c) -> bool: return c is Label and c.text.contains("→")),
			"and each weapon's way to its next tier")
	_check(String(rs.xp_label.text).contains("from challenges"), "and the challenge XP (%s)" % rs.xp_label.text)
	_check(sk.bots.all(func(b) -> bool: return b.weapon_id != ""), "bots play as before")
	# Saved: a restart keeps it.
	var again = Profile.load_profile()
	_check(Challenges.is_done(again, "c:first_contact") and int(again.challenges.stats.best_streak) == 3, "after restarting, the progress is there")
	main.back_to_menu()
	await _frames(3)


func _menu() -> void:
	var p = main.profile
	var hud = main.hud
	hud.show_state("start")
	await _frames(2)
	_check(hud.challenges_page == null, "the Challenges page isn't built until opened")
	var nav: Button = hud._menu.find_child("ChallengesButton", true, false)
	_check(nav != null and nav.visible, "the main menu has a Challenges entry")
	nav.pressed.emit()
	await _frames(2)
	var page = hud.challenges_page
	_check(page != null and hud.menu_page == "challenges" and page.is_visible_in_tree(), "it opens the Challenges page")
	_check(page.tab == "weapons" and page.rows.size() >= 4 and page.rows.any(func(r: Dictionary) -> bool: return String(r.id).begins_with("w:rifle:")),
			"weapon mastery first: each weapon's current tier (%d rows)" % page.rows.size())
	page.set_filters("rifle")
	_check(page.rows.size() == 25 and page.rows.all(func(r: Dictionary) -> bool: return String(r.id).contains("rifle")),
			"filter by weapon: the AR-7's 20 challenges and 5 tiers")
	page.set_filters("", "pistol")
	_check(page.rows.all(func(r: Dictionary) -> bool: return String(r.id).contains("pistol")), "filter by weapon category: pistols")
	page.set_filters("", "", "completed")
	_check(not page.rows.is_empty() and page.rows.all(func(r: Dictionary) -> bool: return r.state == "completed"), "filter by status: completed")
	page.set_filters("", "", "locked")
	_check(page.rows.all(func(r: Dictionary) -> bool: return r.state == "locked") and page.rows.any(func(r: Dictionary) -> bool: return String(r.id).contains("sniper_breaker")),
			"locked: weapons not unlocked yet (HX-50)")
	page.set_filters()
	page.set_tab("combat")
	_check(page.rows.any(func(r: Dictionary) -> bool: return r.id == "c:first_contact" and r.state == "completed"), "the Combat tab")
	page.set_filters("", "", "all", "title")
	_check(not page.rows.is_empty() and page.rows.all(func(r: Dictionary) -> bool: return "title" in Challenges.reward_kinds(Challenges.get_def(String(r.id)))),
			"filter by reward: titles")
	page.set_filters()
	page.set_tab("career")
	_check(page.rows.size() == Challenges.count("achievement") and page.rows.any(func(r: Dictionary) -> bool: return r.id == "a:first_blood" and r.state == "completed"),
			"Achievements: all of them, First Blood earned")
	page.set_tab("rewards")
	_check(page.rows.size() == Challenges.count("achievement"), "Rewards: titles, medals and mastery finishes")
	p.challenges.titles.append("Tester")
	_check(page.choose_title("Tester") and Profile.load_profile().title() == "Tester", "a title chosen is shown and saved")
	_check(hud._player_card.find_child("PlayerTitle", true, false) != null, "the player card shows it")
	_check(not page.choose_title("Not mine"), "a title not unlocked can't be chosen")
	page.closed.emit()
	await _frames(1)
	_check(hud.menu_page == "single", "Done goes back")


# --- Helpers -------------------------------------------------------------------------------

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
