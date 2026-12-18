## Headless weapons test, run in CI (fast, with --fixed-fps):
##   godot --headless --path game --fixed-fps 60 --script res://tools/weapons_test.gd
## Checks the SMG, shotgun (pellets), sniper rifle (scope, one-shot headshots),
## rocket launcher (rockets, blasts), frag grenades (bouncing, fuse, blast falloff,
## walls blocking blasts, self-damage), the arena's launcher pickup, loadouts after
## respawn, stairs for the player and bots, bots' weapons and bots' grenades.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Explosives := preload("res://scripts/explosives.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	# Use a separate settings file: never touch the player's own settings.
	Settings.file = "user://test_weapons_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	# ...and the same for progress and the account.
	load("res://scripts/profile.gd").file = "user://test_weapons_profile.json"
	load("res://scripts/account.gd").file = "user://test_weapons_account.cfg"
	for f in [load("res://scripts/profile.gd").file, load("res://scripts/account.gd").file]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.start_playing()
	await _frames(40)
	await _guns()
	await _launcher()
	await _grenades()
	await _stairs_player()
	await _arena()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("WEAPONS TEST FAILED")
		quit(1)
	else:
		print("weapons test passed: %d checks" % _count)
		quit(0)


func _guns() -> void:
	var p = main.player
	var w = p.weapon
	var level = main.level
	p.scripted = true
	w.scripted = true
	_check(w.weapon_ids() == WeaponData.RANGE_LOADOUT, "the training ground hands out all six weapons (%s)" % [w.weapon_ids()])
	_check(w.grenades == int(WeaponData.GRENADE.count), "and two grenades")
	var with_hands := 0
	for m in w._models:
		if m.get_node_or_null("Arms") != null and m.get_node("Arms").get_child_count() >= 6:
			with_hands += 1
	_check(with_hands == w._models.size(), "every weapon is held by both hands (%d of %d)" % [with_hands, w._models.size()])
	var target = _target_at(level, Vector3(0, 0, -10))
	w.spread_scale = 0.0

	# SMG: 20 a hit up close, and faster to move with than the sniper rifle
	_select(w, "smg")
	await _ready_weapon(w)
	_place(p, level.spawn_point)
	await _shot_at(p, w, target.global_position + Vector3(0, 1.23, 0))
	var smg_hit := int(round(WeaponData.damage_at(WeaponData.WEAPONS.smg, 16.0)))
	_check(target.health == 100 - smg_hit, "the SMG does %d a hit at 16 m (health %d)" % [smg_hit, target.health])
	var smg_speed: float = w.move_mult()
	_select(w, "sniper")
	await _ready_weapon(w)
	_check(smg_speed > w.move_mult(), "you move faster with the SMG than the sniper rifle")
	await _frames(int(60 * 3))  # the target pops back up if it went down
	target.health = target.max_health

	# Shotgun: 8 pellets; with no spread they all land
	_select(w, "shotgun")
	await _ready_weapon(w)
	var hits := [0]
	var count_hits := func(info: Dictionary) -> void: hits[0] = int(info.damage)
	w.hit.connect(count_hits)
	await _shot_at(p, w, target.global_position + Vector3(0, 1.23, 0))
	var expected := int(round(WeaponData.damage_at(WeaponData.WEAPONS.shotgun, 16.0))) * 8
	_check(hits[0] == expected, "a shotgun blast lands all 8 pellets up close (%d of %d)" % [hits[0], expected])
	w.hit.disconnect(count_hits)
	_check(w.mag() == 5, "a blast uses one shell")
	await _frames(int(60 * 3))
	target.health = target.max_health

	# Shotgun pellets spread out with normal spread: at 31 m most miss.
	w.spread_scale = 1.0
	var far_target = _target_at(level, Vector3(5, 0, -25))  # a clear line, past the 10 m targets
	far_target.health = far_target.max_health
	await _frames(60)
	await _shot_at(p, w, far_target.global_position + Vector3(0, 1.23, 0))
	var lost: int = far_target.max_health - far_target.health
	_check(lost < 8 * int(round(WeaponData.damage_at(WeaponData.WEAPONS.shotgun, 31.0))), "at 31 m most pellets miss (target lost %d)" % lost)
	w.spread_scale = 0.0
	target.health = target.max_health

	# Sniper: a scope, a body shot leaves 5, a headshot kills
	_select(w, "sniper")
	await _ready_weapon(w)
	w.aim_held = true
	await _frames(40)
	_check(w.is_scoped(), "the sniper rifle aims through a scope")
	_check(p.camera.fov < Settings.vertical_fov(Settings.fov) * 0.4, "the scope magnifies (fov %.1f)" % p.camera.fov)
	_check(not w.get_child(w.current).visible if w.get_child_count() > w.current else true, "the gun is hidden behind the scope")
	await _shot_at(p, w, target.global_position + Vector3(0, 1.23, 0))
	_check(target.health == 5, "a sniper body shot leaves 5 health (%d)" % target.health)
	await _frames(int(60 * 1.5))
	await _shot_at(p, w, target.global_position + Vector3(0, 1.7, 0))
	_check(target.is_down(), "a sniper headshot kills")
	w.aim_held = false
	await _frames(int(60 * 3))
	w.spread_scale = 1.0


func _launcher() -> void:
	var p = main.player
	var w = p.weapon
	var level = main.level
	_select(w, "launcher")
	await _ready_weapon(w)
	_place(p, level.spawn_point)
	var a = _target_at(level, Vector3(-5, 0, -25))
	var b = _target_at(level, Vector3(5, 0, -25))
	var c = _target_at(level, Vector3(0, 0, -10))
	for t in [a, b, c]:
		t.health = t.max_health
	# Aim at the floor 1.5 m from target a; the rocket's path misses the near targets.
	w.spread_scale = 0.0
	var fired: int = w.rockets_fired
	await _shot_at(p, w, Vector3(-3.5, 0.2, -25))
	_check(w.rockets_fired == fired + 1, "the launcher fires a rocket")
	var rocket_seen := false
	for n in main.level.get_parent().get_children():
		if n.get_script() == load("res://scripts/rocket.gd"):
			rocket_seen = true
	_check(rocket_seen, "the rocket flies")
	await _frames(90)
	_check(a.health < a.max_health, "its blast hurts the target next to it (%d left)" % a.health)
	_check(b.health == b.max_health and c.health == c.max_health, "and not targets out of its reach")
	w.spread_scale = 1.0

	# Self-damage: a rocket into a wall right in front of you
	p.health = p.max_health
	_place(p, Vector3(18.5, 0, 40))
	await _frames(5)
	w.reload()
	await _frames(int(60 * 3.0))
	w.spread_scale = 0.0
	await _shot_at(p, w, Vector3(19.9, 1.0, 40))
	await _frames(10)
	_check(p.health < p.max_health and p.health > 0, "your own rocket hurts you, but less (health %d)" % p.health)
	w.spread_scale = 1.0
	p.health = p.max_health


func _grenades() -> void:
	var p = main.player
	var w = p.weapon
	var level = main.level
	_place(p, Vector3(0, 0, 2))
	await _frames(5)
	var t = _target_at(level, Vector3(0, 0, -10))
	t.health = t.max_health
	var before: int = w.grenades
	p.look_at_point(Vector3(0, 3.0, -10))
	_check(w.throw_grenade(), "throws a grenade")
	_check(w.grenades == before - 1, "one fewer grenade")
	var g = null
	for n in main.get_children():
		if n.get_script() == load("res://scripts/grenade.gd"):
			g = n
	_check(g != null, "the grenade is in the world")
	var start: Vector3 = g.global_position
	await _frames(int(60 * 1.0))
	_check(is_instance_valid(g) and g.global_position.distance_to(start) > 4.0, "it flies forward")
	await _frames(int(60 * 2.0))
	_check(not is_instance_valid(g), "it explodes when the fuse runs out")

	# Falloff, walls, self-damage, using blasts placed exactly.
	var near = _target_at(level, Vector3(-5, 0, -10))
	near.health = near.max_health
	var d := Explosives.explode(main, Vector3(-5, 0.3, -11.5), 6.5, 115.0, p)
	_check(d >= 1 and near.health < 60, "a blast close to a target does heavy damage (%d left)" % near.health)
	var mid = _target_at(level, Vector3(5, 0, -10))
	mid.health = mid.max_health
	Explosives.explode(main, Vector3(5, 0.3, -15), 6.5, 115.0, p)
	_check(mid.health > 60 and mid.health < 100, "a blast further away does less (%d left)" % mid.health)

	# The firing-line counter (1 m high) shields a soldier behind it.
	p.global_position = Vector3(0, 0, -1.5)
	p.health = p.max_health
	await _frames(3)
	Explosives.explode(main, Vector3(0, 0.3, 1.0), 6.5, 115.0, null)
	_check(p.health == p.max_health, "cover blocks a blast")
	p.global_position = Vector3(0, 0, 2.5)
	await _frames(3)
	Explosives.explode(main, Vector3(0, 0.3, 1.0), 6.5, 115.0, p)
	_check(p.health < p.max_health, "your own grenade hurts you")
	p.health = p.max_health
	await _frames(int(60 * 3))


func _stairs_player() -> void:
	var p = main.player
	var level = main.level
	p.global_position = level.stairs_bottom
	p.velocity = Vector3.ZERO
	p.rotation.y = -PI * 0.5  # face +x, up the stairs
	p.head.rotation.x = 0.0
	await _frames(5)
	p.move_input = Vector2(0, -1)
	var top := false
	for i in 60 * 3:
		await physics_frame
		if p.global_position.y > 1.9:
			top = true
			break
	p.move_input = Vector2.ZERO
	_check(top, "the player walks up stairs (y %.2f)" % p.global_position.y)


func _arena() -> void:
	main.account.profile.xp = 50000  # everything unlocked
	main.play_match({"mode": "tdm", "allies": 0, "enemies": 5, "difficulty": "hard", "score_limit": 1000, "time_limit": 0, "primary": "shotgun"})
	await _frames(10)
	var m = main.skirmish
	var p = main.player
	var w = p.weapon
	p.scripted = true
	w.scripted = true
	_check(w.weapon_ids() == ["shotgun", "pistol"], "a match gives the chosen weapon and the pistol (%s)" % [w.weapon_ids()])
	for b in m.bots:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.trigger = false
	var guns := {}
	for b in m.bots:
		guns[b.weapon_id] = true
	_check(guns.size() >= 3, "bots carry different weapons (%s)" % [guns.keys()])

	# The launcher pickup
	var pickup = main.level.launcher_pickup
	_check(pickup != null and pickup.available, "the arena has a rocket launcher to pick up")
	p.global_position = Vector3(0, 0, 0.3)
	await _frames(10)
	_check(w.slot_index("launcher") >= 0 and w.weapon_id() == "launcher", "walking over it picks it up")
	_check(not pickup.available, "and it is gone for a while")
	p.global_position = Vector3(3, 0, 3)
	await _frames(int(60 * (pickup.respawn_time + 0.5)))
	_check(pickup.available, "it comes back")
	p.take_damage(500, "body", Vector3.ZERO, null)
	await _frames(int(60 * (m.PLAYER_RESPAWN + 0.5)))
	_check(p.alive and w.weapon_ids() == ["shotgun", "pistol"] and w.grenades == 2, "after respawning: the starting weapons and grenades again")

	# Bots climb stairs
	var bot = m.bots[0]
	bot.process_mode = Node.PROCESS_MODE_INHERIT
	p.alive = false  # nothing to fight
	bot.respawn_at(Transform3D(Basis.IDENTITY, main.level.test_points.stairs_bottom))
	await _frames(3)
	bot.brain.state = 1  # INVESTIGATE: keep the brain from overriding the order
	bot.go_to(main.level.test_points.stairs_top, 4.6)
	var up := false
	for i in 60 * 8:
		await physics_frame
		bot.brain._state_time = 0.0
		if bot.global_position.y > 1.9:
			up = true
			break
	_check(up, "a bot walks up the stairs to the platform (y %.2f)" % bot.global_position.y)
	p.alive = true

	# Bot grenades: a Hard bot that lost sight of the player behind a wall throws one.
	bot.respawn_at(Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(3, 0, -16)))
	p.global_position = Vector3(3, 0, 0)  # inside the building, behind its north wall
	await _frames(3)
	bot.brain.last_known = p.global_position
	bot.brain.has_last_known = true
	bot.brain.state = 5  # CHASE
	bot.brain._state_time = 1.0
	var thrown: int = bot.grenades_thrown
	_check(bot.brain.maybe_grenade(), "a Hard bot throws a grenade at a hidden enemy")
	_check(bot.grenades_thrown == thrown + 1 and bot.grenades == 0, "it had one")
	_check(not bot.brain.maybe_grenade(), "and doesn't throw another straight away")
	p.health = p.max_health
	await _frames(int(60 * 3.0))
	_check(p.health < p.max_health, "the grenade lands near its target (health %d)" % p.health)
	var normal_bot = m.bots[1]
	normal_bot.skill = BotSkill.get_skill("normal")
	normal_bot.brain.reset()
	normal_bot.brain.last_known = p.global_position
	normal_bot.brain.has_last_known = true
	normal_bot.brain._state_time = 1.0
	_check(not normal_bot.brain.maybe_grenade(), "Normal bots don't throw grenades")


# --- helpers ---------------------------------------------------------------------

func _select(w, id: String) -> void:
	w.switch_to(w.slot_index(id))


func _ready_weapon(w) -> void:
	while w.is_switching() or w.is_reloading():
		await physics_frame
	await _frames(2)


func _shot_at(p, w, point: Vector3) -> void:
	p.look_at_point(point)
	await _frames(2)
	p.look_at_point(point)
	w.trigger_held = true
	await _frames(2)
	w.trigger_held = false
	await _frames(2)


func _place(p, pos: Vector3) -> void:
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.rotation.y = 0.0
	p.head.rotation.x = 0.0


func _target_at(level, pos: Vector3):
	for t in level.targets:
		if Vector3(t.global_position.x, 0, t.global_position.z).distance_to(pos) < 0.5:
			return t
	return null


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
