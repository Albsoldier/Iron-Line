## Headless smoke test, run in CI:
##   godot --headless --path game --script res://tools/smoke_test.gd
## Checks every script compiles, then plays the training ground: walks, sprints,
## jumps, crouches through the tunnel, shoots targets (body, head, knock-down,
## falloff), full-auto cadence, recoil, reloads, weapon switching and pausing.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Sfx := preload("res://scripts/sfx.gd")

var _failed := false
var _count := 0


func _initialize() -> void:
	# Use a separate settings file: never touch the player's own settings.
	Settings.file = "user://test_smoke_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	# ...and the same for the profile (and its .tmp / .bak).
	load("res://scripts/profile.gd").file = "user://test_smoke_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(load("res://scripts/profile.gd").file + ext))
	for file in DirAccess.get_files_at("res://scripts"):
		if not file.ends_with(".gd"):
			continue
		var script: GDScript = load("res://scripts/" + file)
		if script == null or not script.can_instantiate():
			_fail("script did not compile: " + file)
	if _failed:
		quit(1)
		return
	create_timer(120.0).timeout.connect(_on_watchdog)
	_run.call_deferred()


func _on_watchdog() -> void:
	_fail("timed out: the test stopped part-way (see errors above)")
	quit(1)


func _run() -> void:
	_settings_round_trip()
	_weapon_data()
	for sound in Sfx.NAMES:
		var st: AudioStream = Sfx.stream(sound)
		# (A UI click is about 10 ms; anything shorter than 5 ms would be a broken file.)
		_check(st != null and st.get_length() > 0.005, "sound '%s' loads (%.2f s)" % [sound, st.get_length() if st else 0.0])

	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	if main.get_script() == null or not ("player" in main) or main.player == null:
		_fail("main scene did not build the player")
		quit(1)
		return
	for action in ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint",
			"crouch", "fire", "aim", "reload", "weapon_next", "pause", "look_left"]:
		_check(InputMap.has_action(action), "input action '%s' exists" % action)

	var level = main.level
	var p = main.player
	var w = p.weapon
	p.scripted = true
	w.scripted = true
	_check(paused and main.hud.is_menu_open(), "the game waits on the main menu")
	main.start_playing()
	_check(main.playing and not paused, "game starts playing after the click")
	await _frames(10)
	_check(p.is_on_floor(), "player stands on the ground at spawn")
	_check(level.targets.size() >= 10, "range has %d targets" % level.targets.size())

	await _movement(p, level)
	await _shooting(p, w, level)
	await _weapons(p, w, level)
	await _pause(main)

	print("")
	if _failed:
		print("SMOKE TEST FAILED")
		quit(1)
	else:
		print("smoke test passed: %d checks" % _count)
		quit(0)


func _settings_round_trip() -> void:
	var path := "user://smoke_settings.cfg"
	var before := Settings.fov
	Settings.fov = 101.0
	Settings.mouse_sensitivity = 3.3
	Settings.save_settings(path)
	Settings.fov = 80.0
	Settings.mouse_sensitivity = 1.0
	Settings.load_settings(path)
	_check(is_equal_approx(Settings.fov, 101.0) and is_equal_approx(Settings.mouse_sensitivity, 3.3), "settings save and load back")
	Settings.fov = before
	Settings.mouse_sensitivity = 2.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _weapon_data() -> void:
	var rifle: Dictionary = WeaponData.WEAPONS.rifle
	_check(is_equal_approx(WeaponData.damage_at(rifle, 5.0), 28.0), "rifle does full damage up close")
	_check(is_equal_approx(WeaponData.damage_at(rifle, 500.0), 28.0 * 0.7), "rifle damage falls off at long range")
	_check(WeaponData.zone_mult(rifle, "head") == 2.0, "headshots do double damage")
	for id in WeaponData.RANGE_LOADOUT:
		_check(WeaponData.WEAPONS.has(id), "training-ground weapon '%s' has stats" % id)


func _movement(p, level) -> void:
	# Walking
	_place(p, level.test_spot)
	await _frames(10)
	var start: Vector3 = p.global_position
	p.move_input = Vector2(0, -1)
	await _frames(60)
	p.move_input = Vector2.ZERO
	var walked: float = start.distance_to(p.global_position)
	_check(walked > 3.5 and walked < 6.0, "walks about 5 m in a second (%.2f m)" % walked)

	# Sprinting
	_place(p, level.test_spot)
	await _frames(5)
	p.sprint_held = true
	p.move_input = Vector2(0, -1)
	await _frames(30)
	var sprint_speed: float = p.horizontal_speed()
	p.sprint_held = false
	p.move_input = Vector2.ZERO
	_check(sprint_speed > 6.8, "sprints faster than walking (%.1f m/s)" % sprint_speed)
	await _frames(20)
	_check(p.horizontal_speed() < 0.1, "stops when the keys are released")

	# Jumping
	var ground_y: float = p.global_position.y
	p.jump_pressed = true
	await _frames(12)
	var air_y: float = p.global_position.y
	_check(air_y > ground_y + 0.6, "jumps (%.2f m up after 0.2 s)" % (air_y - ground_y))
	await _frames(60)
	_check(p.is_on_floor(), "lands again")

	# Crouching through the tunnel, and staying crouched under its roof
	_place(p, level.tunnel_entry)
	await _frames(5)
	p.crouch_held = true
	await _frames(20)
	_check(p.crouch_amount() > 0.99, "crouches")
	p.move_input = Vector2(0, -1)
	var tunnel_z: float = level.tunnel_inside_z
	for i in 240:
		await physics_frame
		if p.global_position.z <= tunnel_z:
			break
	p.move_input = Vector2.ZERO
	_check(p.global_position.z <= tunnel_z + 0.1, "crawls into the tunnel (z %.1f)" % p.global_position.z)
	p.crouch_held = false
	await _frames(30)
	_check(p.crouch_amount() > 0.99, "can't stand up under the tunnel roof")
	_place(p, level.test_spot)
	await _frames(30)
	_check(p.crouch_amount() < 0.01, "stands up again in the open")

	# Looking
	var yaw: float = p.rotation.y
	p.look(Vector2(0.1, 0.0))
	_check(is_equal_approx(p.rotation.y, yaw - 0.1), "mouse look turns the view")
	p.look(Vector2(0.0, -10.0))
	_check(p.head.rotation.x <= p.MAX_PITCH + 0.001, "looking up stops at the top")

	# Falling out of the world puts you back at spawn
	p.global_position = Vector3(0, -60, 0)
	await _frames(3)
	_check(p.global_position.distance_to(level.spawn_point) < 1.0, "falling out of the world respawns")


func _shooting(p, w, level) -> void:
	_place(p, level.spawn_point)
	await _frames(40)  # the respawn above re-issued the weapons: let the rifle come up
	w.spread_scale = 0.0
	var target = _target_at(level, Vector3(0, 0, -10))
	_check(target != null, "a target stands 10 m down the centre lane")
	if target == null:
		return
	var mag_before: int = w.mag()

	# One body shot
	p.look_at_point(target.global_position + Vector3(0, 1.23, 0))
	await _shoot_once(w)
	_check(target.health == 100 - 28, "a body shot does 28 damage (health %d)" % target.health)
	_check(w.mag() == mag_before - 1, "a shot uses one round")
	_check(main_hud().hit_marker_time > 0.0, "the hit marker shows")

	# One headshot
	await _frames(12)
	p.look_at_point(target.global_position + Vector3(0, 1.7, 0))
	await _shoot_once(w)
	_check(target.health == 100 - 28 - 56, "a headshot does 56 damage (health %d)" % target.health)

	# Knock it down
	p.look_at_point(target.global_position + Vector3(0, 1.23, 0))
	for i in 4:
		if target.is_down():
			break
		await _frames(8)
		await _shoot_once(w)
	_check(target.is_down(), "the target goes down")
	_check(w.kills >= 1 and w.headshots >= 1, "range statistics count kills and headshots")
	await _frames(int(60 * 2.8))
	_check(not target.is_down() and target.health == 100, "the target pops back up")

	# Full auto cadence and recoil, aimed at the berm
	w.spread_scale = 1.0
	_place(p, level.spawn_point)
	await _frames(5)
	p.look_at_point(Vector3(10, 1.5, -40))
	var pitch_before: float = p.head.rotation.x
	var fired_before: int = w.shots_fired
	w.trigger_held = true
	await _frames(60)
	var pitch_peak: float = p.head.rotation.x
	w.trigger_held = false
	var burst: int = w.shots_fired - fired_before
	_check(burst >= 9 and burst <= 12, "full auto fires about 11 rounds a second (%d)" % burst)
	_check(pitch_peak > pitch_before + 0.05, "recoil kicks the view up")
	await _frames(60)
	_check(p.head.rotation.x < pitch_peak - 0.03, "recoil recovers after firing")

	# Reload
	w.reload()
	_check(w.is_reloading(), "reload starts")
	await _frames(int(60 * 2.3))
	_check(w.mag() == 30, "reload fills the magazine")

	# Empty magazine: pulling the trigger reloads by itself
	w.slots[w.current].mag = 0
	w.trigger_held = true
	await _frames(2)
	w.trigger_held = false
	_check(w.is_reloading(), "an empty magazine reloads when the trigger is pulled")
	await _frames(int(60 * 2.8))
	_check(w.mag() == 30, "empty reload fills the magazine")

	# A moving target moves
	var mover = null
	for t in level.targets:
		if t.move_span > 0.0:
			mover = t
			break
	var x0: float = mover.position.x
	await _frames(30)
	_check(absf(mover.position.x - x0) > 0.5, "moving targets slide across the lane")
	w.spread_scale = 1.0


func _weapons(p, w, level) -> void:
	_place(p, level.spawn_point)
	w.switch_to(w.slot_index("pistol"))
	_check(w.weapon_id() == "pistol" and w.is_switching(), "switches to the pistol")
	await _frames(25)
	_check(not w.is_switching(), "the pistol is ready after its equip time")
	p.look_at_point(Vector3(-10, 1.5, -40))
	var before: int = w.shots_fired
	w.trigger_held = true
	await _frames(30)
	w.trigger_held = false
	_check(w.shots_fired - before == 1, "the pistol fires once per trigger pull")
	w.aim_held = true
	await _frames(20)
	_check(w.aim_amount() > 0.99, "aims down the sights")
	_check(p.camera.fov < Settings.vertical_fov(Settings.fov) * 0.95, "aiming zooms in (fov %.1f)" % p.camera.fov)
	w.aim_held = false
	w.switch_to(0)
	await _frames(30)
	_check(w.weapon_id() == "rifle", "switches back to the rifle")


func _pause(main) -> void:
	main.pause()
	_check(paused and main.hud.is_pause_menu_open(), "pausing stops the game and opens the menu")
	main.start_playing()
	_check(not paused and main.playing, "resuming continues the game")


# --- helpers ---------------------------------------------------------------------

func main_hud():
	return root.get_node("Main/Hud")


func _place(p, pos: Vector3) -> void:
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.rotation.y = 0.0
	p.head.rotation.x = 0.0


func _target_at(level, pos: Vector3):
	for t in level.targets:
		if t.global_position.distance_to(pos) < 0.5:
			return t
	return null


func _shoot_once(w) -> void:
	w.trigger_held = true
	await physics_frame
	await physics_frame
	w.trigger_held = false
	await physics_frame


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
