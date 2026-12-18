## Measures how dangerous bots are at each difficulty: one bot against a standing
## player in the open, for 30 s per level and per distance. Not run in CI; use it
## when tuning bot_skill.gd:
##   godot --headless --path game --script res://tools/bot_aim_bench.gd
extends SceneTree

const Settings := preload("res://scripts/settings.gd")

const BotSkill := preload("res://scripts/bot_skill.gd")


func _initialize() -> void:
	# Use a separate settings file: never touch the player's own settings.
	Settings.file = "user://test_bench_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	# ...and the same for progress and the account.
	load("res://scripts/profile.gd").file = "user://test_bench_profile.json"
	load("res://scripts/account.gd").file = "user://test_bench_account.cfg"
	for f in [load("res://scripts/profile.gd").file, load("res://scripts/account.gd").file]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 5, "score_limit": 100000, "time_limit": 0})
	await _frames(20)
	var skirmish = main.skirmish
	var player = main.player
	player.scripted = true
	player.weapon.scripted = true
	var bot = skirmish.bots[0]
	for i in range(1, skirmish.bots.size()):
		skirmish.bots[i].process_mode = Node.PROCESS_MODE_DISABLED
		skirmish.bots[i].global_position = Vector3(-27 + i * 4, 0, -27)
	var hits := [0]
	player.damaged.connect(func(_a: int, _f: Vector3, _att) -> void:
		hits[0] += 1
		player.health = player.max_health)
	print("level       distance  shots  hits  hit%   hits/s")
	# An open lane at x = -15, from the south spawn northwards.
	for dist in [10.0, 25.0]:
		for level_name in BotSkill.LEVELS:
			bot.skill = BotSkill.get_skill(level_name)
			player.global_position = Vector3(-15, 0, 26)
			bot.respawn_at(Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(-15, 0, 26 - dist)))
			await _frames(2)
			hits[0] = 0
			var shots_before: int = bot.shots_fired
			var seconds := 30.0
			await _frames(int(60 * seconds))
			var shots: int = bot.shots_fired - shots_before
			print("%-10s  %4.0f m   %5d  %4d  %3.0f%%  %5.2f" % [level_name, dist, shots, hits[0],
					100.0 * hits[0] / maxf(shots, 1), hits[0] / seconds])
	quit()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
