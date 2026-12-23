## Map soak (Phase 14): long bots-only matches on every map and team mode, headless,
## watching for map problems:
##   godot --headless --path game --fixed-fps 60 --script res://tools/map_soak.gd -- --seconds=120
## Each second it samples every bot. It reports:
## - stuck: alive, in a moving state (patrol, investigate, chase, seek cover), with a
##   path to follow, yet hasn't moved 0.75 m in 12 s (a corner, a doorway, a prop);
## - fell: below the floor (y < -2), through the ground;
## - outside: beyond the map's walls;
## - deaths within 3 s of spawning (spawn camping).
## Prints positions of stuck bots, to find the spot. Writes nothing to the player's files.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")

var seconds := 120.0
var main
var problems := 0


func _initialize() -> void:
	Settings.file = "user://map_soak_settings.cfg"
	Profile.file = "user://map_soak_profile.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seconds="):
			seconds = float(a.get_slice("=", 1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await physics_frame
	print("map        | mode | seconds | kills | stuck | fell | outside | spawn deaths | longest still (moving state)")
	for id in MapCatalog.ORDER:
		for mode in ["tdm", "dom"]:
			await _soak(id, mode)
	print("")
	print("map soak: %d problems" % problems)
	quit(0)


func _soak(id: String, mode: String) -> void:
	main.play_match({"mode": mode, "map": id, "allies": 4, "enemies": 5, "difficulty": "hard", "countdown": 0,
			"score_limit": 9999, "time_limit": 900})
	main.start_playing()
	paused = false
	main.player.process_mode = Node.PROCESS_MODE_DISABLED
	main.player.global_position = Vector3(0, -40, 0)  # (out of the way: bots only)
	var m = main.skirmish
	var half: float = main.level.half_size()
	var history := {}  # bot -> [[time, pos]]
	var spawned_at := {}
	var stuck := {}
	var fell := 0
	var outside := 0
	var spawn_deaths := 0
	var longest := 0.0
	m.kill.connect(func(_k, victim, _h) -> void:
		if spawned_at.has(victim) and m.elapsed - float(spawned_at[victim]) < 3.0:
			spawn_deaths += 1)
	var was_alive := {}
	for t in int(seconds):
		for i in 60:
			await physics_frame
		for b in m.bots:
			if not b.alive:
				was_alive[b] = false
				history.erase(b)
				continue
			if not bool(was_alive.get(b, false)):
				spawned_at[b] = m.elapsed
				was_alive[b] = true
			var p: Vector3 = b.global_position
			if p.y < -2.0:
				fell += 1
			if absf(p.x) > half + 0.5 or absf(p.z) > half + 0.5:
				outside += 1
			var state: String = b.brain.state_name()
			var moving: bool = state in ["patrol", "investigate", "chase", "seek_cover"] and b.is_moving_to_target()
			if not moving:
				history.erase(b)
				continue
			if not history.has(b):
				history[b] = []
			history[b].append([t, p])
			var h: Array = history[b]
			while h.size() > 0 and t - int(h[0][0]) > 12:
				h.pop_front()
			var first: Vector3 = h[0][1]
			var still := float(t - int(h[0][0]))
			if first.distance_to(p) < 0.75:
				longest = maxf(longest, still)
				if still >= 12.0 and not stuck.has(b):
					stuck[b] = p
					print("   stuck: %s on %s (%s) at %s, state %s, target %s" % [b.bot_name, id, mode, str(p.snapped(Vector3.ONE * 0.1)), state,
							str(b.nav.target_position.snapped(Vector3.ONE * 0.1))])
	var kills := 0
	for b in m.bots:
		kills += int(m.stats[b].kills)
	problems += stuck.size() + fell + outside
	print("%-10s | %-4s | %7d | %5d | %5d | %4d | %7d | %12d | %.0f s" % [id, mode, int(seconds), kills, stuck.size(), fell, outside, spawn_deaths, longest])
	main.back_to_menu()
	for i in 10:
		await physics_frame
