## Bot AI benchmark (Phase 24): bots-only team deathmatch with 4, 8, 12, 16, 24 and 32
## bots (half per team) on a map, headless, CPU only:
##   godot --headless --path game --fixed-fps 60 --script res://tools/ai_bench.gd -- \
##     [--map=industrial] [--seconds=20] [--counts=4,8,12,16,24,32]
## Per count: frame time (average, 99th percentile), bot AI time (ms per
## second of game time, and per bot), navigation queries (where the build counts
## them: Engine meta "ai_nav_queries"), static memory, and movement reliability: distance walked per bot and how
## often a bot that is trying to walk isn't moving ("stalled").
## Above 9 bots (the single-player limit) the extra bots are added directly, for the
## stress test only; the game itself keeps its limits.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const BotScript := preload("res://scripts/bot.gd")

var main
var _map := "industrial"
var _seconds := 20.0
var _counts := [4, 8, 12, 16, 24, 32]
var _difficulty := "regular"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--map="):
			_map = v
		elif a.begins_with("--seconds="):
			_seconds = float(v)
		elif a.begins_with("--counts="):
			_counts = Array(v.split(",")).map(func(x: String) -> int: return int(x))
		elif a.begins_with("--difficulty="):
			_difficulty = v
	Settings.file = "user://ai_bench_settings.cfg"
	Profile.file = "user://ai_bench_profile.json"
	load("res://scripts/environment_kit.gd").synchronous = true
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _add_bots(sk, total: int) -> void:
	# Up to the limit through the match settings; past it, added the way the match adds them.
	var i: int = sk.bots.size()
	while sk.bots.size() < total:
		var team := i % 2
		if sk.has_method("add_bot"):
			sk.add_bot(team)
		else:
			var bot = BotScript.new()
			bot.bot_name = "%s%d" % [sk.NAMES[i % sk.NAMES.size()], i]
			bot.name = "Bot_%d" % i
			bot.team = team
			bot.weapon_id = sk.BOT_WEAPONS[i % sk.BOT_WEAPONS.size()]
			bot.skill = load("res://scripts/bot_skill.gd").get_skill(sk.difficulty)
			bot.skirmish = sk
			bot.rng.seed = hash(bot.bot_name) + i
			sk.level.add_child(bot)
			sk.authority.respawn(bot, sk.pick_spawn(bot.team))
			sk.bots.append(bot)
			sk._join(bot)
		i += 1


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	print("Iron Line AI benchmark, map %s, %s, %.0f s per count, %s (%d threads)" % [_map, _difficulty, _seconds,
			OS.get_processor_name(), OS.get_processor_count()])
	print("bots | frame ms avg | p99   | bot AI ms/s | AI us/bot/frame | nav queries/s | static MB | m walked/bot/min | stalled %")
	for n in _counts:
		var per_team := mini(n / 2, 9)
		main.play_match({"mode": "tdm", "map": _map, "allies": mini(per_team, 8), "enemies": mini(n - mini(per_team, 8), 9), "difficulty": _difficulty,
				"score_limit": 999, "time_limit": 900, "player_plays": false})
		await _frames(10)
		var sk = main.skirmish
		_add_bots(sk, n)
		await _frames(60)
		var frames := int(_seconds * 60.0)
		var times := []
		var ai0: int = BotScript.think_usec
		var nav0: int = int(Engine.get_meta("ai_nav_queries", -1))  # (counted by builds that count them)
		var last := {}
		var walked := 0.0
		var stalled := 0
		var trying := 0
		for b in sk.bots:
			last[b] = b.global_position
		var t0 := Time.get_ticks_usec()
		for f in frames:
			await physics_frame
			var t1 := Time.get_ticks_usec()
			times.append((t1 - t0) / 1000.0)
			t0 = t1
			if f % 30 == 0:
				for b in sk.bots:
					if not is_instance_valid(b) or not b.alive:
						last[b] = b.global_position if is_instance_valid(b) else Vector3.ZERO
						continue
					var d: float = Vector2(b.global_position.x - last[b].x, b.global_position.z - last[b].z).length()
					if d < 6.0:  # (not a respawn)
						walked += d
					last[b] = b.global_position
					if b.is_moving_to_target():
						trying += 1
						if b.horizontal_speed() < 0.3 and not b.crouching:
							stalled += 1
		times.sort()
		var avg := 0.0
		for x in times:
			avg += x
		avg /= times.size()
		var ai_ms := (BotScript.think_usec - ai0) / 1000.0 / _seconds
		var nav_s := "-" if nav0 < 0 else "%d" % int((int(Engine.get_meta("ai_nav_queries", 0)) - nav0) / _seconds)
		print("%4d | %12.3f | %5.2f | %11.2f | %15.1f | %13s | %9.1f | %16.1f | %9.1f" % [sk.bots.size(), avg, times[int(times.size() * 0.99)],
				ai_ms, ai_ms * 1000.0 / 60.0 / sk.bots.size(), nav_s, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
				walked / sk.bots.size() / (_seconds / 60.0), 100.0 * stalled / maxf(trying, 1.0)])
		main.back_to_menu()
		await _frames(10)
	quit(0)
