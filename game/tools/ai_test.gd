## Headless bot AI test (Phase 24), run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/ai_test.gd
## Checks the five difficulties and the old names' mapping (settings, lobby, XP,
## challenges), personalities, squads (building, leaders, shared sightings only from
## what a member saw, with the difficulty's delay), noticing (takes time far away, at
## once up close, never through walls), memory, reactions to damage, holding fire with
## a teammate in the way, cover before retreat, decisions that don't flip-flop, stuck
## recovery, spawning, domination objectives, adaptive difficulty (single player only,
## between matches) and the development overlay.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const Personality := preload("res://scripts/bot_personality.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const Adaptive := preload("res://scripts/adaptive_difficulty.gd")
const Progression := preload("res://scripts/progression.gd")
const Challenges := preload("res://scripts/challenges.gd")

var _failed := false
var _count := 0
var main
var skirmish
var player


func _initialize() -> void:
	Settings.file = "user://test_ai_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://test_ai_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_difficulty_levels()
	_old_names()
	_personalities()
	_adaptive_rules()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _squads_and_sharing()
	await _perception()
	await _reactions()
	await _bots_match()
	await _domination()
	await _adaptive_in_game()
	main.queue_free()
	await _frames(2)
	print("ai test %s: %d checks" % ["FAILED" if _failed else "passed", _count])
	quit(1 if _failed else 0)


# --- Data -------------------------------------------------------------------------

func _difficulty_levels() -> void:
	_check(BotSkill.LEVELS == ["recruit", "regular", "hardened", "veteran", "elite"], "five difficulty levels, Recruit to Elite")
	_check(BotSkill.DEFAULT == "regular", "Regular is the default")
	var keys: Array = BotSkill.SKILLS.recruit.keys()
	var rising := true
	var falling := true
	for i in BotSkill.LEVELS.size():
		var s: Dictionary = BotSkill.SKILLS[BotSkill.LEVELS[i]]
		if s.keys() != keys:
			_fail("%s has every skill key" % BotSkill.LEVELS[i])
		if i > 0:
			var p: Dictionary = BotSkill.SKILLS[BotSkill.LEVELS[i - 1]]
			for k in ["sight_range", "fov", "hearing", "turn_speed", "notice", "consistency", "memory", "coordination", "head_chance"]:
				rising = rising and float(s[k]) >= float(p[k])
			for k in ["reaction", "aim_error", "aim_error_min", "decide", "unstick", "share_delay"]:
				falling = falling and float(s[k]) <= float(p[k])
	_check(rising and falling, "each level is at least as capable as the one below in every respect")
	var at := BotSkill.blended(2.5)
	_check(absf(float(at.reaction) - (0.3 + 0.24) / 2.0) < 0.001 and bool(at.flanks), "a blended skill sits between two levels (adaptive)")
	_check(BotSkill.blended(9.0).label == "Elite" and BotSkill.blended(-3.0).label == "Recruit", "and never past Elite or below Recruit")
	# No level is given anything beyond seeing, hearing and being told: health and damage
	# aren't skill keys, and the sight range stays within the game's longest (90 m).
	_check(not keys.has("health") and not keys.has("damage") and float(BotSkill.SKILLS.elite.sight_range) <= 90.0,
			"difficulty never changes health, damage or sight beyond 90 m")


func _old_names() -> void:
	var ok := true
	for pair in [["easy", "recruit"], ["normal", "regular"], ["hard", "hardened"], ["nightmare", "elite"], ["veteran", "veteran"], ["bogus", "regular"]]:
		ok = ok and BotSkill.normalize(pair[0]) == pair[1]
	_check(ok, "old difficulty names map to the new ones (easy, normal, hard, nightmare)")
	_check(MatchSettings.sanitize({"difficulty": "nightmare"}).difficulty == "elite", "a saved match with Nightmare becomes Elite")
	# The settings file of an older version.
	var cfg := ConfigFile.new()
	cfg.set_value("game", "difficulty", "hard")
	cfg.save(Settings.file)
	Settings.load_settings()
	_check(Settings.difficulty == "hardened", "an older settings file's Hard difficulty loads as Hardened")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Settings.difficulty = "regular"
	# The lobby: an old name is accepted and mapped; new settings checked.
	var s := LanLobby.default_settings()
	s.difficulty = "hard"
	var v := LanLobby.validate_settings(s)
	_check(v.ok and v.settings.difficulty == "hardened", "a LAN lobby with Hard plays at Hardened")
	s.difficulty = "veteran"
	s.squads = "maybe"
	_check(not LanLobby.validate_settings(s).ok, "the lobby refuses an unknown squads value")
	s.squads = "off"
	s.personalities = "chaos"
	_check(not LanLobby.validate_settings(s).ok, "and an unknown personality setting")
	s.personalities = "standard"
	v = LanLobby.validate_settings(s)
	var m := LanLobby.to_match_settings(v.settings)
	_check(v.ok and m.squads == false and m.personalities == "standard" and float(m.bot_skill_at) < 0.0,
			"lobby settings reach the match (squads off, Standard only) and adaptive difficulty never applies in LAN")
	_check(LanLobby.PROTOCOL == 11, "the LAN protocol is 11 (older builds can't join)")
	# XP: the same multipliers as before for the old names, Veteran between Hardened and Elite.
	var xp: Dictionary = Progression.rules().xp.difficulty_mult
	_check(float(xp.recruit) == 0.5 and float(xp.regular) == 1.0 and float(xp.hardened) == 1.5 and float(xp.veteran) == 1.75
			and float(xp.elite) == 2.0 and float(xp.nightmare) == 2.0 and float(xp.easy) == 0.5, "XP multipliers: ×0.5, ×1, ×1.5, ×1.75, ×2 (old names kept)")
	# Challenges: wins against Hardened and up count as hard wins, Elite as nightmare wins.
	var p = Profile.new()
	for d in ["hard", "veteran", "elite", "regular", "nightmare"]:
		Challenges.record_match(p, {"difficulty": d, "result": "win", "kills": 0, "deaths": 0, "map": "compound", "mode": "tdm"})
	_check(int(p.challenges.stats.hard_wins) == 4 and int(p.challenges.stats.nightmare_wins) == 2,
			"challenge wins: Hardened, Veteran and Elite count as hard; Elite (or an old Nightmare) as nightmare")


func _personalities() -> void:
	var keys: Array = Personality.PROFILES.standard.keys()
	var same := true
	for id in Personality.IDS:
		same = same and Personality.PROFILES[id].keys() == keys
	_check(Personality.IDS.size() == 6 and same, "six personalities, all with the same parameters (one shared brain)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var seen := {}
	for i in 200:
		seen[Personality.pick("mixed", rng)] = true
	_check(seen.size() == 6, "a mixed team uses every personality")
	_check(Personality.pick("standard", rng) == "standard", "\"Standard only\" gives every bot the Standard personality")


func _adaptive_rules() -> void:
	Settings.adaptive_range = 0
	_check(Adaptive.skill_at(Settings, "hardened") < 0.0, "adaptive difficulty is off by default")
	Settings.adaptive_range = 1
	Settings.adaptive_base = ""
	_check(Adaptive.skill_at(Settings, "hardened") == 2.0, "turned on, it starts from the chosen difficulty")
	for i in 8:
		Adaptive.after_match(Settings, "hardened", {"result": "win", "kills": 20, "deaths": 2})
	_check(Adaptive.skill_at(Settings, "hardened") == 3.0, "clear wins move it up, but only as far as its range (±1 level)")
	Adaptive.after_match(Settings, "hardened", {"result": "loss", "kills": 2, "deaths": 12})
	_check(absf(Adaptive.skill_at(Settings, "hardened") - 2.75) < 0.001, "a clear loss moves it down a little (gradually)")
	Adaptive.after_match(Settings, "hardened", {"result": "draw", "kills": 5, "deaths": 5})
	_check(absf(Adaptive.skill_at(Settings, "hardened") - 2.75) < 0.001, "a draw leaves it where it is")
	_check(Adaptive.skill_at(Settings, "recruit") == 0.0, "choosing another difficulty starts again from that one")
	Settings.save_settings()
	Settings.adaptive_range = 0
	Settings.adaptive_at = -1.0
	Settings.load_settings()
	_check(Settings.adaptive_range == 1 and absf(Settings.adaptive_at - 2.75) < 0.001, "its state is kept in the settings file")
	Settings.adaptive_range = 0
	Settings.adaptive_base = ""
	Settings.adaptive_at = -1.0
	Settings.save_settings()


# --- In a match --------------------------------------------------------------------

func _start(settings: Dictionary) -> void:
	var s := {"mode": "tdm", "map": "compound", "allies": 4, "enemies": 5, "difficulty": "hardened", "score_limit": 100000,
			"time_limit": 0, "player_plays": false}
	s.merge(settings, true)
	main.play_match(s)
	await _frames(30)
	skirmish = main.skirmish
	player = main.player


func _squads_and_sharing() -> void:
	await _start({})
	var sq = skirmish.squads
	var all_in := true
	var max_size := 0
	var teams_ok := true
	for b in skirmish.bots:
		all_in = all_in and b.brain.squad != null
	for s in sq.squads:
		max_size = maxi(max_size, s.members.size())
		for m in s.members:
			teams_ok = teams_ok and m.team == s.team
	_check(all_in and max_size <= 3 and sq.squads.size() == 4, "nine bots form four squads of two or three (%s)" % str(sq.describe()))
	_check(teams_ok, "a squad is one team's")
	var leaders := true
	for s in sq.squads:
		leaders = leaders and s.leader != null and s.leader in s.members
	_check(leaders, "each squad has a leader from its members")
	await _frames(60)
	var goals := {}
	for s in sq.squads:
		if s.goal_name != "":
			goals[str(s.team) + s.goal_name] = int(goals.get(str(s.team) + s.goal_name, 0)) + 1
	var crowded := false
	for k in goals:
		crowded = crowded or int(goals[k]) > 1
	_check(goals.size() >= 3 and not crowded, "squads of a team go to different areas (%s)" % str(goals))

	# A sighting reaches the reporter's squadmates only, after the difficulty's delay.
	var s0 = sq.squads[0]
	var reporter = s0.members[0]
	var mate = s0.members[1]
	var other = sq.squads[1].members[0]
	for b in skirmish.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	mate.process_mode = Node.PROCESS_MODE_INHERIT
	other.process_mode = Node.PROCESS_MODE_INHERIT
	mate.brain.reset()
	other.brain.reset()
	var far := Vector3(20, 0, 20)
	reporter.skill = BotSkill.get_skill("elite")  # (full coordination: always passed on)
	mate.brain.last_report = null
	other.brain.last_report = null
	sq._pending.clear()
	sq.report(reporter, far)
	await _frames(int(60 * float(reporter.skill.share_delay) * 0.5))
	_check(mate.brain.last_report == null, "a squadmate doesn't hear of a sighting at once")
	await _frames(int(60 * float(reporter.skill.share_delay)))
	_check(mate.brain.last_report != null and (mate.brain.last_report as Vector3).distance_to(far) < 0.01,
			"but after the difficulty's delay it does (and goes to look, or turns that way: %s)" % mate.brain.state_name())
	_check(other.brain.last_report == null, "another squad doesn't hear of it")
	# Recruits don't pass sightings on; nor does anyone with squads turned off.
	reporter.skill = BotSkill.get_skill("recruit")
	var pending: int = sq._pending.size()
	sq.report(reporter, far)
	_check(sq._pending.size() == pending, "Recruit bots don't share what they see")
	reporter.skill = BotSkill.get_skill("elite")
	sq.enabled = false
	sq.report(reporter, far)
	_check(sq._pending.size() == pending, "and with squads off nobody does")
	sq.enabled = true
	main.back_to_menu()
	await _frames(5)
	await _start({"mode": "ffa", "ffa_bots": 5})
	_check(skirmish.squads.squads.is_empty(), "free-for-all bots fight alone (no squads)")
	main.back_to_menu()
	await _frames(5)


func _only(bots: Array) -> void:
	var corners := [Vector3(-27, 0, -27), Vector3(27, 0, -27), Vector3(-27, 0, 27), Vector3(27, 0, 27), Vector3(0, 0, -28),
			Vector3(-27, 0, 0), Vector3(27, 0, 0), Vector3(-12, 0, -27), Vector3(12, 0, -27)]
	for i in skirmish.bots.size():
		var b = skirmish.bots[i]
		if b in bots:
			b.process_mode = Node.PROCESS_MODE_INHERIT
		else:
			b.process_mode = Node.PROCESS_MODE_DISABLED
			b.trigger = false
			b.global_position = corners[i % corners.size()]


func _place(b, pos: Vector3, yaw: float) -> void:
	b.respawn_at(Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), pos))


func _perception() -> void:
	await _start({"allies": 0, "enemies": 2, "player_plays": true, "difficulty": "regular", "squads": false})
	player.scripted = true
	player.weapon.scripted = true
	var bot = skirmish.bots[0]
	_only([bot])
	player.damaged.connect(func(_a: int, _f: Vector3, _att) -> void: player.health = player.max_health)
	bot.skill = BotSkill.get_skill("regular")
	bot.brain.set_personality("standard")
	# Farther away (18 m, in the open lane between the spawn blast walls): noticing takes a moment.
	player.global_position = Vector3(3, 0, 24.5)
	player.health = player.max_health
	_place(bot, Vector3(3, 0, 6), PI)
	await _frames(1)
	var first := -1
	for i in 180:
		await physics_frame
		if bot.brain.target == player:
			first = i
			break
	_check(first > 6, "at 18 m it takes a moment to notice someone (%.2f s)" % (first / 60.0))
	_check(first >= 0 and first < 150, "but it does notice them")
	# Up close: at once.
	player.global_position = Vector3(3, 0, 0)
	_place(bot, Vector3(3, 0, -3), PI)
	var near := -1
	for i in 30:
		await physics_frame
		if bot.brain.target == player:
			near = i
			break
	_check(near >= 0 and near <= 10, "within a few metres it notices at once (%d frames)" % near)
	# Never through a wall: behind solid cover it never notices, however long.
	var wall_spot = null
	for c in main.level.cover_points:
		var behind: Vector3 = c
		player.global_position = behind
		await _frames(1)
		var eye: Vector3 = bot.eye_position()
		if not bot.line_clear(eye, player.head_position()) and not bot.line_clear(eye, player.chest_position()) \
				and bot.global_position.distance_to(behind) < 25.0:
			wall_spot = behind
			break
	if wall_spot == null:
		_fail("found a spot hidden from the bot to test walls")
	else:
		bot.brain.reset()
		bot.brain.memory.clear()
		bot.set_physics_process(false)  # standing still, looking right at the wall
		bot.aim_yaw = atan2(-(wall_spot.x - bot.global_position.x), -(wall_spot.z - bot.global_position.z))
		var noticed := false
		for i in 240:
			await physics_frame
			if i % 7 == 0:
				bot.brain._perceive()
			noticed = noticed or bot.brain.target == player or float(bot.brain.awareness.get(player, 0.0)) > 0.0
		bot.set_physics_process(true)
		_check(not noticed, "it never notices anyone through a wall, even looking straight at them")
	# Memory: it remembers a sighting for the difficulty's span, then forgets.
	bot.brain.remember(player, Vector3(1, 0, 1), "seen")
	_check(not bot.brain.recent_memory().is_empty(), "it remembers where it saw someone")
	bot.brain._clock += float(bot.skill.memory) + 1.0
	_check(bot.brain.recent_memory().is_empty(), "and forgets after its memory span (%.0f s at Regular)" % float(bot.skill.memory))
	main.back_to_menu()
	await _frames(5)


func _reactions() -> void:
	await _start({"allies": 1, "enemies": 1, "player_plays": false, "difficulty": "regular", "squads": false})
	var ally = skirmish.bots.filter(func(b) -> bool: return b.team == 0)[0]
	var enemy = skirmish.bots.filter(func(b) -> bool: return b.team == 1)[0]
	# Hit from behind by someone it can't see: it stops and turns to the shot.
	_only([enemy])
	_place(enemy, Vector3(3, 0, 0), 0.0)  # facing -z
	_place(ally, Vector3(3, 0, 12), PI)   # behind it
	await _frames(10)
	enemy.brain.reset()
	enemy.take_damage(10, "chest", ally.eye_position(), ally)
	await _frames(2)
	_check(enemy.brain.state_name() in ["alert", "engage"], "hit from behind, it stops and turns (%s)" % enemy.brain.state_name())
	await _frames(40)
	var to: Vector3 = ally.global_position - enemy.global_position
	var facing: Vector3 = Basis.from_euler(Vector3(0, enemy.aim_yaw, 0)) * Vector3.FORWARD
	_check(facing.angle_to(Vector3(to.x, 0, to.z).normalized()) < deg_to_rad(40.0), "towards where the shot came from")
	_check(enemy.health == enemy.max_health - 10 or enemy.health < enemy.max_health, "and the damage went through the gameplay authority (%d)" % enemy.health)
	main.back_to_menu()
	await _frames(5)

	# Friendly fire: a teammate in the line of fire, it holds its fire.
	await _start({"allies": 2, "enemies": 1, "player_plays": false, "difficulty": "elite", "squads": false})
	var allies: Array = skirmish.bots.filter(func(b) -> bool: return b.team == 0)
	var shooter = allies[0]
	var blocker = allies[1]
	var target = skirmish.bots.filter(func(b) -> bool: return b.team == 1)[0]
	_only([shooter])
	_place(shooter, Vector3(3, 0, 22), 0.0)
	_place(blocker, Vector3(3, 0, 15), 0.0)
	_place(target, Vector3(3, 0, 7), PI)
	# In the world (hitboxes and all) but not thinking or moving: a paused node would be
	# taken out of the physics world altogether.
	for b in [blocker, target]:
		b.process_mode = Node.PROCESS_MODE_INHERIT
		b.set_physics_process(false)
	shooter.brain.reset()
	shooter.brain._acquire(target)
	shooter.brain.awareness[target] = 1.0
	var shots: int = shooter.shots_fired
	for i in 150:
		await physics_frame
		# The teammate keeps in the line of fire (the shooter steps aside to get a clear shot).
		var mid: Vector3 = shooter.global_position.lerp(target.global_position, 0.5)
		blocker.global_position = Vector3(mid.x, shooter.global_position.y, mid.z)
	_check(shooter.shots_fired == shots, "with a teammate in the line of fire it holds its fire")
	_check(blocker.health == blocker.max_health, "and the teammate isn't hurt")
	blocker.global_position = Vector3(-20, 0, -20)
	await _frames(120)
	_check(shooter.shots_fired > shots, "with the line clear it fires")
	main.back_to_menu()
	await _frames(5)


## A bots-only match for a while: decisions don't flip-flop, nobody stays stuck, and
## bots spawn on walkable ground, not on top of each other.
func _bots_match() -> void:
	await _start({"allies": 4, "enemies": 5, "map": "industrial", "difficulty": "veteran"})
	var changes := {}
	var last := {}
	var stuck := {}
	var worst := 0.0
	var seconds := 30
	for f in 60 * seconds:
		await physics_frame
		for b in skirmish.bots:
			var s: String = b.brain.state_name()
			if last.has(b) and last[b] != s and s in ["patrol", "idle", "follow_squad", "regroup", "objective"] \
					and last[b] in ["patrol", "idle", "follow_squad", "regroup", "objective"]:
				changes[b] = int(changes.get(b, 0)) + 1
			last[b] = s
			if b.alive and b.is_moving_to_target() and b.horizontal_speed() < 0.3 and not b.crouching:
				stuck[b] = float(stuck.get(b, 0.0)) + 1.0 / 60.0
				worst = maxf(worst, stuck[b])
			else:
				stuck[b] = 0.0
	var most := 0
	for b in changes:
		most = maxi(most, int(changes[b]))
	_check(most <= seconds / 2, "calm decisions don't flip-flop (at most %d changes in %d s)" % [most, seconds])
	_check(worst < 6.0, "no bot stays stuck (longest %.1f s trying to walk without moving)" % worst)
	var recoveries := 0
	for b in skirmish.bots:
		recoveries += b.brain.stuck_count
	print("  ..   stuck recoveries in %d s: %d" % [seconds, recoveries])
	var states := {}
	for b in skirmish.bots:
		states[b.brain.state_name()] = true
	print("  ..   states seen at the end: %s" % str(states.keys()))
	# Spawns: on the navigation mesh and not on one spot twice in a row.
	var spots := []
	for i in 6:
		spots.append(skirmish.pick_spawn(0).origin)
	var repeats := 0
	for i in range(1, spots.size()):
		if spots[i].distance_to(spots[i - 1]) < 1.0:
			repeats += 1
	_check(repeats == 0, "a team's spawns in quick succession are different spots")
	var map: RID = main.level.get_world_3d().navigation_map
	var on_mesh := true
	for p in spots:
		var c := NavigationServer3D.map_get_closest_point(map, p)
		on_mesh = on_mesh and Vector2(c.x - p.x, c.z - p.z).length() < 0.6
	_check(on_mesh, "spawn points are on walkable ground")
	# Development overlay: available in development builds, and off unless asked for.
	_check(skirmish.get_node_or_null("AiDebug") == null, "the AI debug overlay is off by default")
	_check(main.toggle_ai_debug() and skirmish.get_node_or_null("AiDebug") != null, "F10 turns it on (development builds)")
	await _frames(20)
	var dbg = skirmish.get_node_or_null("AiDebug")
	_check(dbg != null and dbg._labels.size() > 0, "it labels the bots (%s)" % (dbg.describe(skirmish.bots[0]).replace("\n", " | ") if dbg != null else "-"))
	main.toggle_ai_debug()
	await _frames(2)
	_check(skirmish.get_node_or_null("AiDebug") == null, "and off again")
	main.back_to_menu()
	await _frames(5)


func _domination() -> void:
	await _start({"mode": "dom", "allies": 4, "enemies": 5, "score_limit": 200, "difficulty": "regular"})
	await _frames(60 * 6)
	var heading := 0
	for b in skirmish.bots:
		if b.brain.state_name() in ["objective", "engage", "seek_cover", "in_cover", "investigate", "chase", "reposition", "retreat"]:
			heading += 1
	_check(heading >= 7, "in domination bots go for the zones (%d of %d)" % [heading, skirmish.bots.size()])
	main.back_to_menu()
	await _frames(5)


## Adaptive difficulty in a real single-player match: the bots use the adapted skill,
## XP and the record stay at the chosen difficulty.
func _adaptive_in_game() -> void:
	Settings.adaptive_range = 1
	Settings.adaptive_base = "regular"
	Settings.adaptive_at = 1.5
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 2, "difficulty": "regular", "score_limit": 100000, "time_limit": 0})
	await _frames(20)
	skirmish = main.skirmish
	var b = skirmish.bots[0]
	_check(absf(float(b.skill.reaction) - (0.5 + 0.3) / 2.0) < 0.001, "with adaptive on, the bots play between Regular and Hardened")
	_check(String(skirmish.difficulty) == "regular" and String(skirmish.report_for(main.player).difficulty) == "regular",
			"but the match counts as Regular (XP and statistics unchanged)")
	_check(not Settings.match_settings.has("bot_skill_at"), "the adapted skill isn't saved as a match setting")
	main.back_to_menu()
	await _frames(5)
	Settings.adaptive_range = 0
	Settings.adaptive_base = ""
	Settings.adaptive_at = -1.0
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 2, "difficulty": "regular", "score_limit": 100000, "time_limit": 0})
	await _frames(20)
	_check(main.skirmish.bots[0].skill == BotSkill.SKILLS.regular, "with it off, the bots play the chosen difficulty exactly")
	main.back_to_menu()
	await _frames(5)


# --- Helpers ----------------------------------------------------------------------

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
