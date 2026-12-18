## Headless match test, run in CI (fast, with --fixed-fps):
##   godot --headless --path game --fixed-fps 60 --script res://tools/match_test.gd
## Checks team deathmatch (teams, allies, no friendly fire, spawns, scoring,
## callouts), the score limit and end screen, playing again, the time limit and
## draws, free-for-all, the match settings, and plays a whole 4v4 bot-only match.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const MatchSettings := preload("res://scripts/match_settings.gd")
const Settings := preload("res://scripts/settings.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	# Use a separate settings file: never touch the player's own settings.
	Settings.file = "user://test_match_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	# ...and the same for progress and the account.
	load("res://scripts/profile.gd").file = "user://test_match_profile.json"
	load("res://scripts/account.gd").file = "user://test_match_account.cfg"
	for f in [load("res://scripts/profile.gd").file, load("res://scripts/account.gd").file]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _settings()
	await _team_deathmatch()
	await _score_limit_and_replay()
	await _time_limit_draw()
	await _free_for_all()
	await _bots_only_match()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("MATCH TEST FAILED")
		quit(1)
	else:
		print("match test passed: %d checks" % _count)
		quit(0)


func _settings() -> void:
	var d := MatchSettings.defaults()
	_check(d.mode == "tdm" and int(d.allies) + 1 == int(d.enemies), "default match: team deathmatch, even teams")
	var bad := MatchSettings.sanitize({"mode": "chess", "difficulty": "godlike", "allies": 50, "enemies": -3, "score_limit": 0, "time_limit": -5})
	_check(bad.mode == "tdm" and bad.difficulty == "normal", "unknown mode and difficulty fall back to defaults")
	_check(int(bad.allies) + int(bad.enemies) <= MatchSettings.MAX_BOTS and int(bad.enemies) >= 1, "bot counts are clamped (%d + %d)" % [bad.allies, bad.enemies])
	_check(int(bad.score_limit) >= 1 and int(bad.time_limit) == 0, "limits are clamped")
	var three := MatchSettings.with_team_size(d, 3)
	_check(int(three.allies) == 2 and int(three.enemies) == 3, "a 3v3 is you, 2 allies and 3 enemies")

	var path := "user://match_test_settings.cfg"
	var before := Settings.match_settings
	Settings.match_settings = {"mode": "ffa", "ffa_bots": 7, "score_limit": 25}
	Settings.save_settings(path)
	Settings.match_settings = {}
	Settings.load_settings(path)
	_check(Settings.match_settings.get("mode") == "ffa" and int(Settings.match_settings.get("ffa_bots")) == 7, "match settings are saved and loaded")
	Settings.match_settings = before
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# The menu's choices
	main.back_to_menu()
	var hud = main.hud
	_check(hud.is_menu_open(), "the main menu opens")
	hud._choose("mode", "ffa")
	await process_frame
	_check(hud._menu_settings.mode == "ffa" and int(hud._menu_settings.score_limit) in MatchSettings.SCORE_LIMITS.ffa,
			"choosing free-for-all switches to its score limits (%s, %s)" % [hud._menu_settings.mode, hud._menu_settings.score_limit])
	hud._choose("mode", "tdm")
	hud._choose("size", 5)
	await process_frame
	_check(int(hud._menu_settings.allies) == 4 and int(hud._menu_settings.enemies) == 5, "choosing 5v5 sets the teams")
	_check(hud._menu_summary.text.contains("5v5"), "the menu summarises the match (%s)" % hud._menu_summary.text)


func _team_deathmatch() -> void:
	main.play_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": "normal", "score_limit": 50, "time_limit": 600})
	await _frames(10)
	var m = main.skirmish
	var player = main.player
	player.scripted = true
	player.weapon.scripted = true
	var allies: Array = m.bots.filter(func(b) -> bool: return b.team == 0)
	var enemies: Array = m.bots.filter(func(b) -> bool: return b.team == 1)
	_check(allies.size() == 2 and enemies.size() == 3, "3v3: two allied bots and three enemies")
	_check(allies.all(func(b) -> bool: return b.nameplate) and not enemies.any(func(b) -> bool: return b.nameplate),
			"allies have nameplates, enemies don't")
	_check(m.enemies_of(player).size() == 3 and not m.enemies_of(player).has(allies[0]), "the player's enemies are the other team")
	_check(not m.enemies_of(allies[0]).has(player), "allies don't target the player")
	_check(allies.all(func(b) -> bool: return b.global_position.z > 5.0) and enemies.all(func(b) -> bool: return b.global_position.z < -5.0),
			"each team spawns on its own side")
	_check(player.global_position.z > 5.0, "the player spawns with their team")

	# No friendly fire
	_freeze(m)
	var ally = allies[0]
	ally.respawn_at(Transform3D(Basis.IDENTITY, Vector3(-3, 0, 14)))
	player.global_position = Vector3(-3, 0, 22)
	player.velocity = Vector3.ZERO
	await _frames(40)  # the rifle is still being raised just after spawning
	player.weapon.spread_scale = 0.0
	player.look_at_point(ally.chest_position())
	player.weapon.trigger_held = true
	await _frames(3)
	player.weapon.trigger_held = false
	_check(player.weapon.shots_fired > 0 and ally.health == ally.max_health, "shooting a teammate does no damage")
	player.weapon.spread_scale = 1.0

	# Scoring
	enemies[0].take_damage(999, "body", player.global_position, player)
	_check(m.team_score(0) == 1 and m.player_kills == 1 and m.stats[player].kills == 1, "a kill scores for the player's team")
	ally.take_damage(999, "head", enemies[1].global_position, enemies[1])
	_check(m.team_score(1) == 1 and m.stats[enemies[1]].kills == 1 and m.stats[ally].deaths == 1, "and for the other team")
	await process_frame
	_check(main.hud.match_status().begins_with("Iron  1   —   1  Red Cell"), "the score shows at the top (%s)" % main.hud.match_status())
	var rows: Array = m.scoreboard()
	_check(rows.size() == 6 and rows[0].kills >= rows[rows.size() - 1].kills, "the scoreboard lists everyone, best first")

	# Callouts: at Hard, a bot that sees the player tells a teammate who can't.
	var spotter = enemies[1]
	var mate = enemies[2]
	for b in [spotter, mate]:
		b.skill = preload("res://scripts/bot_skill.gd").get_skill("hard")
		b.process_mode = Node.PROCESS_MODE_INHERIT
	await _frames(int(60 * (m.BOT_RESPAWN + 0.5)))  # let the dead respawn first
	_freeze(m)
	for b in [spotter, mate]:
		b.process_mode = Node.PROCESS_MODE_INHERIT
	player.global_position = Vector3(-3, 0, 22)
	spotter.respawn_at(Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-3, 0, 10)))  # facing the player
	mate.respawn_at(Transform3D(Basis.IDENTITY, Vector3(-14, 0, 6)))  # facing away
	var heard := false
	for i in 90:
		await physics_frame
		if mate.brain.state_name() == "investigate":
			heard = true
			break
	_check(spotter.brain.state_name() == "engage", "the spotter fights the player")
	_check(heard, "its teammate comes to help after the callout (%s)" % mate.brain.state_name())


func _score_limit_and_replay() -> void:
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 3, "time_limit": 600})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	_freeze(m)
	var enemies: Array = m.bots.filter(func(b) -> bool: return b.team == 1)
	for i in 3:
		if not enemies[i % 2].alive:
			enemies[i % 2].respawn_at(m.pick_spawn(1))
		enemies[i % 2].take_damage(999, "body", player.global_position, player)
	await _frames(2)
	_check(m.over and m.result.reason == "score", "reaching the score limit ends the match")
	_check(m.result.player_won and m.result.winner_team == 0, "the player's team wins")
	_check(main.hud.is_end_screen_open() and paused and not main.playing, "the end screen shows and the game stops")
	_check(main.hud._end_title.text == "VICTORY", "it says VICTORY")
	_check(main.hud._end_grid.get_child_count() >= 4 * 5, "with the final scoreboard")

	main.play_match(main.match_settings)
	await _frames(5)
	_check(main.skirmish != m and not main.skirmish.over and main.skirmish.team_score(0) == 0, "Play again starts a fresh match")
	_check(main.playing and not paused and not main.hud.is_end_screen_open(), "and play resumes")


func _time_limit_draw() -> void:
	main.play_match({"mode": "tdm", "allies": 1, "enemies": 2, "difficulty": "easy", "score_limit": 30, "time_limit": 300})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	_freeze(m)
	var enemies: Array = m.bots.filter(func(b) -> bool: return b.team == 1)
	var ally = m.bots.filter(func(b) -> bool: return b.team == 0)[0]
	enemies[0].take_damage(999, "body", player.global_position, player)
	ally.take_damage(999, "body", enemies[1].global_position, enemies[1])
	var t0: float = m.time_left
	await _frames(60)
	_check(absf((t0 - m.time_left) - 1.0) < 0.05, "the clock counts down (%.2f s in one second)" % (t0 - m.time_left))
	m.time_left = 0.1
	await _frames(10)
	_check(m.over and m.result.reason == "time", "the match ends when time is up")
	_check(m.result.draw and main.hud._end_title.text == "DRAW", "a tied score is a draw")


func _free_for_all() -> void:
	main.play_match({"mode": "ffa", "ffa_bots": 5, "difficulty": "hard", "score_limit": 50, "time_limit": 600})
	await _frames(5)
	var m = main.skirmish
	var player = main.player
	player.scripted = true
	player.weapon.scripted = true
	var teams := {}
	for b in m.bots:
		teams[b.team] = true
	_check(teams.size() == 5 and not teams.has(player.team), "free-for-all: every bot for itself")
	_check(m.enemies_of(m.bots[0]).size() == 5, "each bot's enemies are everyone else")
	var spread := true
	for i in m.bots.size():
		for j in range(i + 1, m.bots.size()):
			if m.bots[i].global_position.distance_to(m.bots[j].global_position) < 3.0:
				spread = false
	_check(spread, "they spawn apart, across the whole arena")
	# Keep the player out of it and let the bots fight.
	player.alive = false
	player.global_position = Vector3(0, -30, 0)
	await _frames(60 * 60)
	var bot_kills := 0
	for b in m.bots:
		bot_kills += int(m.stats[b].kills)
	_check(bot_kills >= 3, "bots fight each other (%d kills in a minute)" % bot_kills)
	_check(main.hud.match_status().contains("Leader:"), "the top line shows the leader (%s)" % main.hud.match_status())


func _bots_only_match() -> void:
	# A whole 4v4 match at Hard, bots only, played to the end.
	main.play_match({"mode": "tdm", "allies": 4, "enemies": 4, "difficulty": "hard", "score_limit": 15, "time_limit": 360,
			"player_plays": false})
	await _frames(5)
	var m = main.skirmish
	_check(m.bots.size() == 8 and m.enemies_of(m.bots[0]).size() == 4, "a bots-only 4v4 match starts")
	var start := {}
	var travelled := {}
	for b in m.bots:
		start[b] = b.global_position
		travelled[b] = 0.0
	var frames := 0
	while not m.over and frames < 60 * 400:
		await physics_frame
		frames += 1
		if frames % 30 == 0:
			for b in m.bots:
				travelled[b] = maxf(travelled[b], b.global_position.distance_to(start[b]))
	var seconds := frames / 60.0
	_check(m.over, "the match ends (after %d s of game time, %s)" % [int(seconds), m.result.get("reason", "-")])
	var kills := 0
	for b in m.bots:
		kills += int(m.stats[b].kills)
	_check(kills >= 10, "plenty of fighting (%d kills)" % kills)
	_check(m.team_score(0) > 0 and m.team_score(1) > 0, "both teams score (%d - %d)" % [m.team_score(0), m.team_score(1)])
	var idle := 0
	for b in m.bots:
		if travelled[b] < 8.0:
			idle += 1
	_check(idle == 0, "every bot gets around the arena (%d stayed put)" % idle)
	var outside := 0
	for b in m.bots:
		var p: Vector3 = b.global_position
		if absf(p.x) > 30.0 or absf(p.z) > 30.0 or p.y < -1.0:
			outside += 1
	_check(outside == 0, "no bot left the arena")
	print("  ..   final score: Iron %d - %d Red Cell in %d s" % [m.team_score(0), m.team_score(1), int(seconds)])
	for r in m.scoreboard():
		print("  ..     %-8s %-9s %2d kills  %2d deaths" % [r.name, m.team_name(r.team), r.kills, r.deaths])


# --- helpers ---------------------------------------------------------------------

## Stops every bot (they stay where they are); tests then wake the ones they need.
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
