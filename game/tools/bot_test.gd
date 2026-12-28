## Headless bot test, run in CI:
##   godot --headless --path game --script res://tools/bot_test.gd
## Loads the bot arena and checks the navigation mesh, cover spots, bot movement,
## sight (field of view, walls), hearing, reaction time, accuracy by difficulty,
## killing and respawning bots, cover, the player's death and respawn, health
## regeneration, and a free-for-all fight.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")

const BotSkill := preload("res://scripts/bot_skill.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")

var _failed := false
var _count := 0
var main
var level
var skirmish
var player


func _initialize() -> void:
	# Use a separate settings file: never touch the player's own settings.
	Settings.file = "user://test_bot_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	# ...and the same for the profile (and its .tmp / .bak).
	load("res://scripts/profile.gd").file = "user://test_bot_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(load("res://scripts/profile.gd").file + ext))
	create_timer(240.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	# The player alone against 5 bots, with no score or time limit.
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 5, "difficulty": "normal",
			"score_limit": 100000, "time_limit": 0})
	await _frames(20)
	level = main.level
	skirmish = main.skirmish
	player = main.player
	player.scripted = true
	player.weapon.scripted = true
	_check(main.mode == "arena" and skirmish != null, "the bot arena loads")

	await _navigation()
	await _sight_and_hearing()
	await _reaction_and_accuracy()
	await _kill_and_respawn()
	await _cover()
	await _player_death()
	await _free_for_all()

	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("BOT TEST FAILED")
		quit(1)
	else:
		print("bot test passed: %d checks" % _count)
		quit(0)


func _navigation() -> void:
	var nm: NavigationMesh = level.nav_region.navigation_mesh
	_check(nm.get_polygon_count() > 50, "navigation mesh baked (%d polygons)" % nm.get_polygon_count())
	var map: RID = level.get_world_3d().navigation_map
	var a: Vector3 = level.team_spawns[0][2]
	var b: Vector3 = level.team_spawns[1][2]
	var path := NavigationServer3D.map_get_path(map, a, b, true)
	_check(path.size() >= 2 and path[path.size() - 1].distance_to(b) < 1.0, "a path leads from one base to the other")
	var top := NavigationServer3D.map_get_closest_point(map, Vector3(24, 2, -2))
	_check(top.y > 1.8, "the raised platforms are on the navigation mesh (y %.2f)" % top.y)
	_check(level.cover_points.size() > 30, "cover spots found around obstacles (%d)" % level.cover_points.size())

	_check(skirmish.bots.size() == 5, "5 bots in the arena")
	var on_floor := 0
	for bot in skirmish.bots:
		if bot.is_on_floor() and bot.alive:
			on_floor += 1
	_check(on_floor == 5, "all bots stand on the ground (%d)" % on_floor)

	var bot = _only(0)
	_place_bot(bot, Vector3(-10, 0, 20), 0.0)
	_place_player(Vector3(25, 0, 27))
	player.alive = false  # nothing to fight: just walk
	await _frames(5)
	var goal := Vector3(10, 0, 18)
	bot.go_to(goal, 4.6)
	bot.brain.state = 1  # INVESTIGATE: keep the brain from overriding the order
	bot.brain.has_last_known = false
	var reached := false
	for i in 60 * 8:
		await physics_frame
		bot.brain._state_time = 0.0
		if bot.global_position.distance_to(goal) < 1.5:
			reached = true
			break
	_check(reached, "a bot walks to a point 20 m away (%.1f m left)" % bot.global_position.distance_to(goal))
	player.alive = true


func _sight_and_hearing() -> void:
	var bot = _only(0)
	# In the open, facing the player
	_place_player(level.test_points.open_b)
	_place_bot(bot, level.test_points.open_a, 0.0)  # yaw 0 faces north, towards open_b
	await _frames(3)
	_check(bot.can_see(player), "a bot sees the player in front of it in the open")
	_place_bot(bot, level.test_points.open_a, PI)  # facing away
	await _frames(3)
	_check(not bot.can_see(player), "a bot doesn't see the player behind it")
	# Through a wall
	_place_player(level.test_points.inside)
	_place_bot(bot, level.test_points.outside_wall, PI)  # facing south, at the wall
	await _frames(3)
	_check(not bot.can_see(player), "a bot can't see the player through a wall")

	# Hearing: gunfire out of sight draws it in
	_place_bot(bot, Vector3(-20, 0, -20), PI * 0.5)
	bot.brain.reset()
	_place_player(Vector3(-20, 0, 6))
	player.alive = false  # only hearing here: once it turns, it must not spot the player and stop to fight
	await _frames(3)
	skirmish.noise(player.global_position, skirmish.GUN_NOISE, player)
	_check(bot.brain.state_name() == "investigate", "a bot investigates gunfire it hears (%s)" % bot.brain.state_name())
	var start: Vector3 = bot.global_position
	await _frames(60)
	_check(bot.global_position.distance_to(player.global_position) < start.distance_to(player.global_position) - 2.0,
			"it moves towards the sound")
	bot.brain.reset()
	_place_bot(bot, Vector3(-20, 0, -20), 0.0)
	skirmish.noise(Vector3(20, 0, 25), skirmish.GUN_NOISE, player)
	_check(bot.brain.state_name() == "patrol", "it doesn't hear gunfire beyond its hearing range")
	player.alive = true


func _reaction_and_accuracy() -> void:
	var bot = _only(0)
	var hits := [0]
	var on_hit := func(_a: int, _f: Vector3, _att) -> void:
		hits[0] += 1
		player.health = player.max_health  # keep the player alive for the measurement
	player.damaged.connect(on_hit)

	# Reaction time: no shot before the bot's reaction time has passed.
	_set_skill(bot, "regular")
	# (Phase 23: in the lane between two spawn blast walls, so nothing is in the way.)
	_place_player(Vector3(3, 0, 24.5))
	_place_bot(bot, Vector3(3, 0, 12.5), PI)  # 12 m away in the open, facing the player
	var fired_before: int = bot.shots_fired
	var first_shot := -1.0
	for i in 60 * 3:
		await physics_frame
		if bot.shots_fired > fired_before:
			first_shot = (i + 1) / 60.0  # game time, also under --fixed-fps
			break
	_check(first_shot >= 0.0, "a Regular bot opens fire on a player in sight")
	_check(first_shot >= 0.4, "it waits for its reaction time first (%.2f s)" % first_shot)
	_check(bot.brain.state_name() == "engage", "it is engaging")

	# Accuracy at 20 m: Elite hits more often than Recruit.
	var rates := {}
	for level_name in BotSkill.LEVELS:
		_set_skill(bot, level_name)
		_place_player(Vector3(3, 0, 24.5))
		_place_bot(bot, Vector3(3, 0, 6), PI)
		bot.rng.seed = 12345
		await _frames(2)
		hits[0] = 0
		var shots_before: int = bot.shots_fired
		await _frames(60 * 5)
		var shots: int = bot.shots_fired - shots_before
		rates[level_name] = float(hits[0]) / maxf(shots, 1.0)
		print("  ..   %s bot at 20 m: %d hits from %d shots" % [level_name, hits[0], shots])
	_check(rates.elite > rates.recruit, "Elite bots hit more often than Recruit ones (%.0f%% vs %.0f%%)" % [rates.elite * 100.0, rates.recruit * 100.0])
	_check(rates.recruit < 0.6, "Recruit bots miss a good share of their shots")
	_check(rates.elite > 0.35, "Elite bots are dangerous")
	_check(rates.veteran >= rates.regular, "Veteran bots hit at least as often as Regular ones (%.0f%% vs %.0f%%)" % [rates.veteran * 100.0, rates.regular * 100.0])
	player.damaged.disconnect(on_hit)
	_set_skill(bot, "regular")


func _kill_and_respawn() -> void:
	var bot = _only(0)
	_set_skill(bot, "recruit")
	_place_bot(bot, Vector3(3, 0, 10), PI)
	_place_player(Vector3(3, 0, 21))
	await _frames(3)
	var w = player.weapon
	w.spread_scale = 0.0
	var kills_before: int = skirmish.player_kills
	for i in 12:
		if not bot.alive:
			break
		player.health = player.max_health
		player.look_at_point(bot.chest_position())
		w.trigger_held = true
		await _frames(2)
		w.trigger_held = false
		await _frames(5)
	w.spread_scale = 1.0
	_check(not bot.alive, "the player can kill a bot")
	_check(skirmish.player_kills == kills_before + 1, "the kill is counted")
	var feed: Array = main.hud.kill_feed_lines()
	_check(feed.size() > 0 and String(feed[-1]).begins_with("You  killed  " + bot.bot_name), "the kill feed shows it (%s)" % ("" if feed.is_empty() else feed[-1]))
	await _frames(int(60 * (skirmish.BOT_RESPAWN + 0.5)))
	_check(bot.alive and bot.health == bot.max_health, "the bot respawns")
	var at_spawn := false
	for p in level.team_spawns[1]:
		if bot.global_position.distance_to(p) < 1.5:
			at_spawn = true
	_check(at_spawn, "at one of its team's spawn points")


func _cover() -> void:
	var bot = _only(0)
	_set_skill(bot, "regular")
	_place_player(Vector3(-3, 0, 22))
	_place_bot(bot, Vector3(-3, 0, 10), PI)
	await _frames(2)
	var spot = skirmish.find_cover(bot, player.eye_position())
	_check(spot != null, "there is cover near the bot")
	if spot != null:
		_check(not bot.line_clear(player.eye_position(), spot + Vector3(0, 1.05, 0)), "the player can't see that cover spot")
	# Hurt it while it fights: it should go for cover.
	var keep_alive := func(_a: int, _f: Vector3, _att) -> void: player.health = player.max_health
	player.damaged.connect(keep_alive)
	await _frames(60)
	bot.health = 30
	var went := false
	for i in 60 * 4:
		await physics_frame
		if bot.brain.state_name() in ["seek_cover", "in_cover"]:
			went = true
			break
	_check(went, "a hurt Regular bot runs for cover (%s)" % bot.brain.state_name())
	player.damaged.disconnect(keep_alive)


func _player_death() -> void:
	_only(-1)
	_place_player(level.team_spawns[0][2])
	await _frames(2)
	var deaths: int = skirmish.player_deaths
	player.take_damage(150, "body", Vector3.ZERO, skirmish.bots[0])
	await _frames(5)
	_check(not player.alive, "the player can die")
	_check(skirmish.player_deaths == deaths + 1, "the death is counted")
	_check(main.hud._death_title.visible and main.hud._death_title.text.contains(skirmish.bots[0].bot_name.to_upper()),
			"the death screen names the killer")
	await _frames(int(60 * (skirmish.PLAYER_RESPAWN + 0.4)))
	_check(player.alive and player.health == player.max_health, "the player respawns with full health")
	var at_spawn := false
	for p in level.team_spawns[0]:
		if player.global_position.distance_to(p) < 1.0:
			at_spawn = true
	_check(at_spawn, "at a spawn point")
	_check(player.weapon.mag() == int(player.weapon.stats().magazine), "with a full magazine")

	player.take_damage(50, "body", Vector3.ZERO, null)
	_check(player.health == 50, "damage lowers health")
	await _frames(int(60 * 6.5))
	_check(player.health > 60, "health regenerates after a few seconds (%d)" % player.health)


func _free_for_all() -> void:
	# Everyone at Hard, for 15 seconds, with the player standing in the middle.
	for bot in skirmish.bots:
		bot.process_mode = Node.PROCESS_MODE_INHERIT
		_set_skill(bot, "hardened")
	for i in skirmish.bots.size():
		skirmish.bots[i].respawn_at(skirmish.pick_spawn(1))
	_place_player(Vector3(0, 0, 14))
	var keep_alive := func(_a: int, _f: Vector3, _att) -> void: player.health = player.max_health
	player.damaged.connect(keep_alive)
	var start_pos := []
	var shots := 0
	for bot in skirmish.bots:
		start_pos.append(bot.global_position)
		shots += bot.shots_fired
	await _frames(60 * 15)
	var moved := 0
	var shots_after := 0
	for i in skirmish.bots.size():
		var bot = skirmish.bots[i]
		shots_after += bot.shots_fired
		if bot.global_position.distance_to(start_pos[i]) > 4.0:
			moved += 1
	_check(moved >= 4, "bots move around the arena (%d of 5)" % moved)
	_check(shots_after > shots, "bots find and shoot the player (%d shots)" % (shots_after - shots))
	var stuck_outside := 0
	for bot in skirmish.bots:
		var p: Vector3 = bot.global_position
		if absf(p.x) > 30.0 or absf(p.z) > 30.0 or p.y < -1.0:
			stuck_outside += 1
	_check(stuck_outside == 0, "no bot left the arena")
	player.damaged.disconnect(keep_alive)


# --- helpers ---------------------------------------------------------------------

## Leaves only bot `index` running (-1: none); parks the others in the far corners.
func _only(index: int):
	var corners := [Vector3(-27, 0, -27), Vector3(27, 0, -27), Vector3(-27, 0, 27), Vector3(27, 0, 27), Vector3(0, 0, -28)]
	for i in skirmish.bots.size():
		var bot = skirmish.bots[i]
		if i == index:
			bot.process_mode = Node.PROCESS_MODE_INHERIT
			if not bot.alive:
				bot.respawn_at(Transform3D(Basis.IDENTITY, bot.global_position))
		else:
			bot.process_mode = Node.PROCESS_MODE_DISABLED
			bot.trigger = false
			bot.global_position = corners[i % corners.size()] + Vector3(0, 0, 0)
	return skirmish.bots[index] if index >= 0 else null


func _place_bot(bot, pos: Vector3, yaw: float) -> void:
	bot.respawn_at(Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), pos))


func _place_player(pos: Vector3) -> void:
	player.global_position = pos
	player.velocity = Vector3.ZERO
	player.health = player.max_health


func _set_skill(bot, level_name: String) -> void:
	bot.skill = BotSkill.get_skill(level_name)
	bot.brain.reset()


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
