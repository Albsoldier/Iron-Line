## Headless test of Phase 13's maps and modes, run in CI (fast, with --fixed-fps):
##   godot --headless --path game --fixed-fps 60 --script res://tools/maps_modes_test.gd
## Checks the map catalogue; every map in a real match (spawns on the navigation mesh,
## every spawn reaches every zone and the enemy base, the two teams' routes are
## balanced, nothing blocks a spawn, the arena is closed); the map and mode in the
## match settings and the LAN lobby's validation; the countdown (fire held, then the
## match starts); Domination's rules (capture times, more soldiers capture faster,
## contested zones freeze, neutralising, points per owned zone, events); whole
## bots-only Domination matches on the new maps played to the score limit, with the
## bots going for the zones; the HUD's zone chips, banner and minimap; the results
## and the profile's history; and old saved settings without a map.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const MatchSettings := preload("res://scripts/match_settings.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const Domination := preload("res://scripts/domination.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")

var _failed := false
var _count := 0
var main


## A stand-in soldier for Domination's own checks.
class FakeSoldier extends RefCounted:
	var team := 0
	var alive := true
	var global_position := Vector3.ZERO

	func _init(t: int, p: Vector3) -> void:
		team = t
		global_position = p

	func is_alive() -> bool:
		return alive


func _initialize() -> void:
	Settings.file = "user://test_maps_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://test_maps_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(1500.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_catalogue()
	_settings()
	_domination_rules()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	for id in MapCatalog.ORDER:
		await _map(id)
	await _countdown()
	await _domination_match("industrial")
	await _domination_match("woodland")
	await _player_domination_results()
	await _team_deathmatch_on("woodland")
	_old_settings()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("MAPS AND MODES TEST FAILED")
		quit(1)
	else:
		print("maps and modes test passed: %d checks" % _count)
		quit(0)


# --- Catalogue and settings -------------------------------------------------------

func _catalogue() -> void:
	_check(MapCatalog.ORDER == ["compound", "industrial", "woodland"], "three maps: Compound, Industrial District, Woodland Outpost")
	for id in MapCatalog.ORDER:
		var info: Dictionary = MapCatalog.info(id)
		_check(String(info.name) != "" and String(info.description).length() > 40 and String(info.players) != "" and String(info.size) != "",
				"%s has a name, description, player count and size" % id)
		_check(MapCatalog.preview(id) != null, "%s has a preview image" % id)
		_check(ResourceLoader.exists(String(info.script)), "%s's level script exists" % id)
	_check(MapCatalog.name_of("nowhere") == "Compound", "an unknown map id names the Compound")
	_check(LanLobby.MAPS.keys() == MapCatalog.ORDER, "the LAN lobby offers every map, in menu order")


func _settings() -> void:
	_check("dom" in MatchSettings.MODES and MatchSettings.MODE_LABELS.dom == "Domination", "Domination is a mode")
	_check(MatchSettings.is_team_mode("tdm") and MatchSettings.is_team_mode("dom") and not MatchSettings.is_team_mode("ffa"), "team deathmatch and Domination are team modes")
	var d := MatchSettings.defaults()
	_check(d.map == "compound" and int(d.countdown) == 0, "default: the Compound, no countdown")
	var s := MatchSettings.sanitize({"mode": "dom", "map": "woodland", "score_limit": 150, "countdown": 99})
	_check(s.map == "woodland" and s.mode == "dom" and int(s.score_limit) == 150, "a Domination match on the Woodland Outpost is kept")
	_check(int(s.countdown) == 15, "the countdown is clamped (to %d)" % int(s.countdown))
	_check(MatchSettings.sanitize({"map": "moon"}).map == "compound", "an unknown map falls back to the Compound")
	_check("points" in MatchSettings.describe(s), "Domination is described in points (%s)" % MatchSettings.describe(s))
	# The LAN lobby checks the host's map and mode.
	var base := LanLobby.from_match_settings(MatchSettings.defaults())
	for id in MapCatalog.ORDER:
		var v := base.duplicate()
		v.map = id
		v.mode = "dom"
		v.score_limit = MatchSettings.SCORE_LIMITS.dom[0]
		_check(LanLobby.validate_settings(v).get("error", "") == "", "the lobby accepts Domination on %s" % id)
	var bad := base.duplicate()
	bad.map = "moon"
	_check(LanLobby.validate_settings(bad).get("error", "") != "", "the lobby refuses an unknown map")
	var bad_mode := base.duplicate()
	bad_mode.mode = "ctf"
	_check(LanLobby.validate_settings(bad_mode).get("error", "") != "", "the lobby refuses an unknown mode")
	var ms := LanLobby.to_match_settings(base)
	_check(ms.has("map") and int(ms.countdown) == LanLobby.countdown, "a LAN match gets the map and the countdown")


# --- Domination's rules -------------------------------------------------------------

func _domination_rules() -> void:
	var events := []
	var dom := Domination.new()
	dom.zone_event.connect(func(id: String, kind: String, team: int) -> void: events.append([id, kind, team]))
	dom.setup({"A": Vector3(-20, 0, 0), "B": Vector3(0, 0, 0), "C": Vector3(20, 0, 0)}, 5.0)
	_check(dom.zones.size() == 3 and dom.zones.all(func(z) -> bool: return int(z.owner) == -1), "three neutral zones")
	var one := FakeSoldier.new(0, Vector3(-20, 0, 1))
	var t := _run_until(dom, [one], func() -> bool: return int(dom.zone("A").owner) == 0)
	_check(absf(t - Domination.CAPTURE_TIME) < 0.2, "one soldier captures a neutral zone in %.1f s" % t)
	_check(events.has(["A", "captured", 0]), "the capture is announced")
	# Two soldiers capture faster, but not twice as fast.
	var dom2 := Domination.new()
	dom2.setup({"A": Vector3.ZERO}, 5.0)
	var t2 := _run_until(dom2, [FakeSoldier.new(1, Vector3(1, 0, 0)), FakeSoldier.new(1, Vector3(-1, 0, 0))], func() -> bool: return int(dom2.zone("A").owner) == 1)
	_check(t2 < t and t2 > t * 0.5, "two soldiers capture faster (%.1f s)" % t2)
	# Contested: nothing moves.
	var enemy := FakeSoldier.new(1, Vector3(-19, 0, -1))
	var before: float = dom.zone("A").value
	for i in 120:
		dom.tick(1.0 / 60.0, [one, enemy])
	_check(bool(dom.zone("A").contested) and is_equal_approx(float(dom.zone("A").value), before), "a contested zone holds still")
	# The enemy alone: neutralises, then captures.
	one.alive = false
	_run_until(dom, [enemy], func() -> bool: return int(dom.zone("A").owner) == -1)
	_check(events.has(["A", "neutralized", 1]), "the enemy neutralises the zone first")
	_run_until(dom, [enemy], func() -> bool: return int(dom.zone("A").owner) == 1)
	_check(events.has(["A", "captured", 1]), "...then captures it")
	# Points: one per owned zone every POINT_INTERVAL seconds.
	var p0 := [dom.team_points(0), dom.team_points(1)]
	for i in int(Domination.POINT_INTERVAL * 60.0 * 3.0):
		dom.tick(1.0 / 60.0, [])
	_check(dom.team_points(1) - p0[1] == 3 and dom.team_points(0) == p0[0], "an owned zone scores a point every %d s (%d)" % [int(Domination.POINT_INTERVAL), dom.team_points(1) - p0[1]])
	# Nobody in it: an owned zone stays owned; a part-captured one drifts back.
	var dom3 := Domination.new()
	dom3.setup({"A": Vector3.ZERO}, 5.0)
	for i in 120:
		dom3.tick(1.0 / 60.0, [FakeSoldier.new(0, Vector3.ZERO)])
	var part: float = dom3.zone("A").value
	for i in 120:
		dom3.tick(1.0 / 60.0, [])
	_check(float(dom3.zone("A").value) < part and int(dom3.zone("A").owner) == -1, "an unfinished capture drifts back when left")
	# Above or below the zone doesn't count.
	var dom4 := Domination.new()
	dom4.setup({"A": Vector3.ZERO}, 5.0)
	for i in 120:
		dom4.tick(1.0 / 60.0, [FakeSoldier.new(0, Vector3(0, 6, 0))])
	_check(is_zero_approx(float(dom4.zone("A").value)), "a soldier high above a zone doesn't capture it")
	_check(Domination.progress_for({"value": -0.5}, 1) == 0.5 and Domination.progress_for({"value": -0.5}, 0) == 0.0, "progress is shown per team")


func _run_until(dom, soldiers: Array, done: Callable) -> float:
	var t := 0.0
	while not done.call() and t < 60.0:
		dom.tick(1.0 / 60.0, soldiers)
		t += 1.0 / 60.0
	return t


# --- Each map in a match ----------------------------------------------------------

func _map(id: String) -> void:
	main.play_match({"mode": "tdm", "map": id, "allies": 4, "enemies": 5, "difficulty": "normal", "countdown": 0})
	await _frames(10)
	var level = main.level
	_check(level.map_id == id and level.get_script().resource_path == String(MapCatalog.info(id).script), "%s: loads from the catalogue" % id)
	var half: float = level.half_size()
	var rid: RID = level.get_world_3d().navigation_map
	var spawns: Array = level.all_spawns()
	_check(spawns.size() >= 12 and level.team_spawns[0].size() == level.team_spawns[1].size(), "%s: %d spawns, the same number per team" % [id, spawns.size()])
	var off := 0
	var blocked := 0
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var probe := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.7
	probe.shape = capsule
	probe.collision_mask = 1
	for s: Vector3 in spawns:
		if NavigationServer3D.map_get_closest_point(rid, s).distance_to(s) > 0.8:
			off += 1
		probe.transform = Transform3D(Basis.IDENTITY, s + Vector3(0, 0.95, 0))
		if not space.intersect_shape(probe, 1).is_empty():
			blocked += 1
	_check(off == 0, "%s: every spawn is on the navigation mesh" % id)
	_check(blocked == 0, "%s: nothing stands in a spawn" % id)
	var zone_off := 0
	for z in level.zones:
		var p: Vector3 = level.zones[z]
		var c := NavigationServer3D.map_get_closest_point(rid, p)
		if Vector2(c.x - p.x, c.z - p.z).length() > 1.0:
			zone_off += 1
	_check(level.zones.keys() == ["A", "B", "C"] and zone_off == 0, "%s: zones A, B and C stand on the navigation mesh" % id)
	# Every spawn reaches every zone and the enemy base; both teams' routes are as long.
	var missing := 0
	var lengths := [0.0, 0.0]
	for team in 2:
		var enemy_base: Vector3 = level.team_spawns[1 - team][0]
		for s: Vector3 in level.team_spawns[team]:
			for target: Vector3 in level.zones.values() + [enemy_base]:
				var l := _path_length(rid, s, target)
				if l < 0.0:
					missing += 1
				else:
					lengths[team] += l
	_check(missing == 0, "%s: every spawn reaches every zone and the enemy base" % id)
	var ratio: float = lengths[0] / maxf(lengths[1], 1.0)
	_check(ratio > 0.93 and ratio < 1.07, "%s: both teams' routes are as long (ratio %.3f)" % [id, ratio])
	_check(NavigationServer3D.map_get_closest_point(rid, level.launcher_pickup.global_position).distance_to(level.launcher_pickup.global_position) < 1.0,
			"%s: the launcher pickup can be reached" % id)
	# The arena is closed: a ray outwards from the middle meets a wall before the edge.
	var open := 0
	for k in 16:
		var dir := Vector3(cos(TAU * k / 16.0), 0, sin(TAU * k / 16.0))
		var q := PhysicsRayQueryParameters3D.create(Vector3(0, 1.0, 0) + dir * (half - 2.0), Vector3(0, 1.0, 0) + dir * (half * 1.5 + 6.0), 1)
		if space.intersect_ray(q).is_empty():
			open += 1
	_check(open == 0, "%s: walled all round" % id)
	_check(level.blocker_boxes().size() >= 20 and level.cover_points.size() >= 100, "%s: obstacles for the minimap (%d) and cover spots for bots (%d)" % [id, level.blocker_boxes().size(), level.cover_points.size()])
	if "inner_trees" in level:
		var close := 0
		for t in level.inner_trees:
			for sp: Vector3 in spawns:
				if Vector2(t[0].x - sp.x, t[0].z - sp.z).length() < float(level.SPAWN_CLEARANCE):
					close += 1
		_check(close == 0, "%s: no pine next to a spawn (its branches would blind you)" % id)
	_check(main.skirmish.bots.size() == 9, "%s: the largest single-player match (5v5) starts (%d bots and you)" % [id, main.skirmish.bots.size()])
	# Both teams get the same loadouts (by place in the team; the player has their own).
	var loadouts := [[], []]
	for b in main.skirmish.bots:
		loadouts[b.team].append(b.weapon_id)
	_check(loadouts[1].slice(0, loadouts[0].size()) == loadouts[0], "%s: both teams' bots carry the same guns (%s / %s)" % [id, ",".join(loadouts[0]), ",".join(loadouts[1])])
	main.back_to_menu()
	await _frames(3)


func _path_length(rid: RID, from: Vector3, to: Vector3) -> float:
	var a := NavigationServer3D.map_get_closest_point(rid, from)
	var b := NavigationServer3D.map_get_closest_point(rid, to)
	var path := NavigationServer3D.map_get_path(rid, a, b, true)
	if path.is_empty() or path[path.size() - 1].distance_to(b) > 0.6:
		return -1.0
	var l := 0.0
	for k in range(1, path.size()):
		l += path[k].distance_to(path[k - 1])
	return l


# --- The countdown ---------------------------------------------------------------

func _countdown() -> void:
	var started := [false]
	main.play_match({"mode": "tdm", "map": "industrial", "allies": 1, "enemies": 2, "difficulty": "easy", "countdown": 3})
	main.start_playing()
	paused = false
	await _frames(2)
	var m = main.skirmish
	m.match_started.connect(func() -> void: started[0] = true)
	_check(m.countdown_left > 2.5 and not main.authority.combat_enabled, "a match starts with a countdown, fire held")
	var p = main.player
	var refused: Dictionary = main.authority.request_fire(p, p.eye_position(), -p.global_transform.basis.z, 0.0, 0.0)
	_check(not refused.ok and refused.reason == "combat off", "shooting is refused during the countdown")
	_check(main.hud.find_child("Countdown", true, false).text == "3", "the HUD counts down")
	await _frames(60 * 3 + 5)
	_check(started[0] and main.authority.combat_enabled and m.countdown_left == 0.0, "the match starts after the countdown")
	_check(main.hud.find_child("Countdown", true, false).text == "FIGHT", "the HUD says FIGHT")
	_check(m.elapsed < 0.5, "the match clock only starts after the countdown (%.2f s)" % m.elapsed)
	main.back_to_menu()
	await _frames(3)


# --- Domination matches ------------------------------------------------------------

func _domination_match(id: String) -> void:
	main.play_match({"mode": "dom", "map": id, "allies": 5, "enemies": 5, "difficulty": "normal", "score_limit": 100,
			"time_limit": 600, "player_plays": false, "countdown": 0})
	await _frames(5)
	var m = main.skirmish
	_check(m.dom != null and m.zones.size() == 3, "%s: a Domination match has three zones" % id)
	var captured := {}
	var events := [0]  # (an array: a lambda copies a plain int)
	m.zone_event.connect(func(z: String, kind: String, team: int) -> void:
		events[0] += 1
		if kind == "captured":
			captured[z] = true)
	var with_objective := 0
	var near_zone := 0
	var frames := 0
	while not m.over and frames < 60 * 500:
		await physics_frame
		frames += 1
		if frames == 60 * 20:
			for b in m.bots:
				var obj = m.objective_point(b)
				if obj != null:
					with_objective += 1
					for z in m.zones:
						if Vector2(obj.x - z.pos.x, obj.z - z.pos.z).length() <= float(z.radius) + 0.5:
							near_zone += 1
							break
	_check(with_objective == m.bots.size() and near_zone == with_objective, "%s: every bot is sent to a zone (%d of %d)" % [id, near_zone, m.bots.size()])
	_check(captured.size() == 3, "%s: all three zones are captured during the match (%s)" % [id, ", ".join(captured.keys())])
	_check(m.over and m.result.reason == "score", "%s: the match ends at the score limit (%s, %d s)" % [id, m.result.get("reason", "-"), frames / 60])
	var w := int(m.result.get("winner_team", -1))
	# Both teams score on the same 2-second tick, so both can reach the limit together:
	# then it is a draw (a legitimate result, not a failure).
	var tie: bool = w < 0 and m.result.get("draw", false) and m.team_score(0) == m.team_score(1) and m.team_score(0) >= 100
	_check((w >= 0 and m.team_score(w) >= 100 and m.team_score(1 - w) < 100) or tie,
			"%s: the winner reached 100 points, or both did together for a draw (%d - %d)" % [id, m.team_score(0), m.team_score(1)])
	var shown := w if w >= 0 else 0
	_check(int(m.result.team_scores[shown]) == m.team_score(shown), "%s: the result carries the points" % id)
	var kills := 0
	var per_team := [0, 0]
	for b in m.bots:
		kills += int(m.stats[b].kills)
		per_team[b.team] += int(m.stats[b].kills)
	_check(kills > 0, "%s: kills happen, but don't end it (%d kills)" % [id, kills])
	# (Team kills count kills, not points: 13's first version mixed them up.)
	_check(int(m.team_kills.get(0, 0)) <= per_team[0] and int(m.team_kills.get(1, 0)) <= per_team[1] and int(m.team_kills.get(0, 0)) + int(m.team_kills.get(1, 0)) > 0,
			"%s: team kills are kills (%d - %d), apart from points" % [id, int(m.team_kills.get(0, 0)), int(m.team_kills.get(1, 0))])
	print("  ..   %s: %d - %d points, %d kills, %d zone events, %d s" % [id, m.team_score(0), m.team_score(1), kills, events[0], frames / 60])
	main.back_to_menu()
	await _frames(3)


## With the player: the HUD shows the zones, a capture is announced, and the result
## lands in the profile's history with the map and mode.
func _player_domination_results() -> void:
	main.play_match({"mode": "dom", "map": "industrial", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 100,
			"time_limit": 300, "countdown": 0})
	main.start_playing()
	paused = false
	await _frames(3)
	var m = main.skirmish
	_freeze(m)
	var chips: Control = main.hud.objectives
	_check(chips.visible and chips.chips.size() == 3, "the HUD shows three zone chips")
	var p = main.player
	var a: Vector3 = main.level.zones["A"]
	p.global_position = a + Vector3(0, 0.1, 0)
	await _frames(int(60 * (Domination.CAPTURE_TIME + 0.5)))
	_check(int(m.zones[0].owner) == p.team, "standing in zone A captures it")
	_check(chips.shown().A.owner_seen == "ally", "the HUD shows zone A as yours")
	_check(main.hud.last_banner().contains("CAPTURED A"), "the capture is announced (%s)" % main.hud.last_banner())
	_check(main.hud.match_status().contains("points"), "the score line is in points (%s)" % main.hud.match_status())
	_check(main.hud.minimap._zones().size() == 3, "the minimap draws the zones")
	# Finish it: points to the limit.
	m.dom.points[p.team] = 99
	await _frames(int(60 * (Domination.POINT_INTERVAL + 0.2)))
	_check(m.over and int(m.result.winner_team) == p.team, "the player's team wins at the score limit")
	await _frames(3)
	var last: Dictionary = main.profile.recent[main.profile.recent.size() - 1]
	_check(last.map == "industrial" and last.mode == "dom" and last.result == "win", "the profile records the map, the mode and the win")
	_check(int(last.xp) > 0, "the win earns XP (%d)" % int(last.xp))
	var saved = Profile.load_profile()
	_check(saved.recent.size() == main.profile.recent.size() and String(saved.recent[saved.recent.size() - 1].map) == "industrial", "...and it is saved")
	main.back_to_menu()
	await _frames(3)


func _team_deathmatch_on(id: String) -> void:
	main.play_match({"mode": "tdm", "map": id, "allies": 4, "enemies": 4, "difficulty": "hard", "score_limit": 15, "time_limit": 480,
			"player_plays": false, "countdown": 0})
	await _frames(5)
	var m = main.skirmish
	_check(m.dom == null and m.zones.is_empty(), "%s: team deathmatch has no zones" % id)
	var frames := 0
	while not m.over and frames < 60 * 480:
		await physics_frame
		frames += 1
	_check(m.over and m.result.reason == "score", "%s: team deathmatch ends at 15 kills (%d - %d, %d s)" % [id, m.team_score(0), m.team_score(1), frames / 60])
	var outside := 0
	for b in m.bots:
		var p: Vector3 = b.global_position
		if absf(p.x) > main.level.half_size() or absf(p.z) > main.level.half_size() or p.y < -1.0:
			outside += 1
	_check(outside == 0, "%s: no bot left the map" % id)
	main.back_to_menu()
	await _frames(3)


# --- Saves -------------------------------------------------------------------------

func _old_settings() -> void:
	# A settings file from before Phase 13: a match without map or countdown.
	var cfg := ConfigFile.new()
	cfg.set_value("game", "match", {"mode": "tdm", "allies": 3, "enemies": 4, "difficulty": "hard", "score_limit": 25, "time_limit": 300})
	cfg.save(Settings.file)
	Settings.load_settings()
	var s := MatchSettings.sanitize(Settings.match_settings)
	_check(s.map == "compound" and s.mode == "tdm" and int(s.score_limit) == 25 and s.difficulty == "hardened",
			"old saved match settings load, on the Compound")


# --- helpers ---------------------------------------------------------------------

func _freeze(m) -> void:
	for b in m.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.trigger = false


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
