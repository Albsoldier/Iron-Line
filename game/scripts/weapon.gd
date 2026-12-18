## The player's weapons: hitscan shots with spread and bloom, recoil, aiming down
## sights, magazines and reloads, switching, a first-person model with sway and kick,
## muzzle flash, impacts and sounds. Stats come from weapon_data.gd.
## Sits under the player's camera.
extends Node3D

const Settings := preload("res://scripts/settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponModels := preload("res://scripts/weapon_models.gd")
const Effects := preload("res://scripts/effects.gd")
const Sfx := preload("res://scripts/sfx.gd")

signal fired
## {target, zone, damage, killed, distance}
signal hit(info: Dictionary)

const HIT_MASK := 1 | 4  # world + hitboxes

var player  # player.gd

## Tests set `scripted` and drive these instead of the mouse.
var scripted := false
var trigger_held := false
var aim_held := false
## The range gives unlimited spare ammo; matches won't.
var infinite_reserve := false
## 0 makes every shot go dead centre (tests).
var spread_scale := 1.0

## Range statistics.
var shots_fired := 0
var shots_hit := 0
var headshots := 0
var kills := 0

var slots: Array[Dictionary] = []  # {id, stats, mag, reserve}
var current := 0

var _cooldown := 0.0
var _reload_left := 0.0
var _reload_total := 1.0
var _switch_left := 0.0
var _aim := 0.0
var _bloom := 0.0
var _since_shot := 99.0
var _trigger_was := false
var _sprint_blend := 0.0
var _kick := 0.0
var _sway := Vector2.ZERO
var _last_look := Vector2.ZERO
var _flash_left := 0.0
var _models: Array[Node3D] = []
var _flash: MeshInstance3D
var _flash_light: OmniLight3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for id in WeaponData.LOADOUT:
		var stats: Dictionary = WeaponData.WEAPONS[id]
		slots.append({"id": id, "stats": stats, "mag": int(stats.magazine), "reserve": int(stats.reserve)})
		var model := WeaponModels.build(id)
		model.visible = false
		add_child(model)
		_models.append(model)
	_flash = Effects.muzzle_flash_mesh()
	_flash.visible = false
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.75, 0.4)
	_flash_light.omni_range = 5.0
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	_equip(0)


# --- Queries ------------------------------------------------------------------

func stats() -> Dictionary:
	return slots[current].stats


func weapon_id() -> String:
	return slots[current].id


func weapon_name() -> String:
	return String(stats().name)


func mag() -> int:
	return slots[current].mag


func reserve() -> int:
	return slots[current].reserve


func is_reloading() -> bool:
	return _reload_left > 0.0


func reload_progress() -> float:
	return 1.0 - _reload_left / _reload_total if is_reloading() else 0.0


func is_switching() -> bool:
	return _switch_left > 0.0


func wants_aim() -> bool:
	return aim_held


func aim_amount() -> float:
	return _aim


func aim_fov_mult() -> float:
	return float(stats().aim_fov_mult)


func look_scale() -> float:
	return lerpf(1.0, float(stats().aim_look_mult), _aim)


func recoil_recover() -> float:
	return float(stats().recoil_recover)


func time_since_shot() -> float:
	return _since_shot


## Current cone half-angle in degrees: stance, movement, air and bloom.
func spread_degrees() -> float:
	var s := stats()
	var spread := lerpf(float(s.spread_hip), float(s.spread_aim), _aim)
	var moving := clampf(player.horizontal_speed() / 5.0, 0.0, 1.5)
	spread += float(s.spread_move) * moving * (1.0 - _aim * 0.7)
	if not player.is_on_floor():
		spread += float(s.spread_air)
	spread *= lerpf(1.0, 0.7, player.crouch_amount())
	return (spread + _bloom) * spread_scale


func accuracy() -> float:
	return float(shots_hit) / shots_fired if shots_fired > 0 else 0.0


func reset_stats() -> void:
	shots_fired = 0
	shots_hit = 0
	headshots = 0
	kills = 0


# --- Actions -------------------------------------------------------------------

func reload() -> void:
	var slot := slots[current]
	if is_reloading() or is_switching() or slot.mag >= int(stats().magazine):
		return
	if slot.reserve <= 0 and not infinite_reserve:
		return
	_reload_total = float(stats().reload_empty_time if slot.mag == 0 else stats().reload_time)
	_reload_left = _reload_total
	Sfx.play(self, "reload", -4.0)


## Full magazines and spare ammunition again (on respawn).
func refill() -> void:
	for slot in slots:
		slot.mag = int(slot.stats.magazine)
		slot.reserve = int(slot.stats.reserve)
	_reload_left = 0.0
	_bloom = 0.0


func switch_to(index: int) -> void:
	if index == current or index < 0 or index >= slots.size():
		return
	_equip(index)


func _equip(index: int) -> void:
	_reload_left = 0.0
	_bloom = 0.0
	current = index
	for i in _models.size():
		_models[i].visible = i == index
	var model := _models[index]
	if _flash.get_parent():
		_flash.get_parent().remove_child(_flash)
		_flash_light.get_parent().remove_child(_flash_light)
	model.add_child(_flash)
	model.add_child(_flash_light)
	var muzzle: Vector3 = model.get_meta("muzzle")
	_flash.position = muzzle
	_flash_light.position = muzzle
	_switch_left = float(stats().equip_time)
	Sfx.play(self, "equip", -8.0)


func _unhandled_input(event: InputEvent) -> void:
	if scripted or not player.input_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("weapon_next"):
		switch_to((current + 1) % slots.size())
	elif event.is_action_pressed("weapon_prev"):
		switch_to((current + slots.size() - 1) % slots.size())
	elif event.is_action_pressed("weapon_1"):
		switch_to(0)
	elif event.is_action_pressed("weapon_2"):
		switch_to(1)


func _physics_process(delta: float) -> void:
	if not player.alive:
		trigger_held = false
		aim_held = false
	elif not scripted:
		var active: bool = player.input_enabled
		trigger_held = active and Input.is_action_pressed("fire")
		aim_held = active and Input.is_action_pressed("aim")
		if active and Input.is_action_just_pressed("reload"):
			reload()
	var s := stats()
	_since_shot += delta
	_cooldown = maxf(_cooldown - delta, 0.0)
	_bloom = move_toward(_bloom, 0.0, float(s.spread_recover) * delta)
	if _switch_left > 0.0:
		_switch_left = maxf(_switch_left - delta, 0.0)
	if _reload_left > 0.0:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_finish_reload()

	var can_aim: bool = aim_held and not player.sprinting and not is_reloading() and not is_switching()
	_aim = move_toward(_aim, 1.0 if can_aim else 0.0, delta / float(s.aim_time))

	var pulled := trigger_held and not _trigger_was
	if trigger_held and (bool(s.auto) or pulled):
		if mag() > 0:
			if _cooldown <= 0.0 and not is_reloading() and not is_switching():
				_fire()
		elif pulled and not is_reloading():
			Sfx.play(self, "dry", -6.0)
			reload()
	_trigger_was = trigger_held


func _finish_reload() -> void:
	_reload_left = 0.0
	var slot := slots[current]
	var need: int = int(stats().magazine) - slot.mag
	var take: int = need if infinite_reserve else mini(need, slot.reserve)
	slot.mag += take
	if not infinite_reserve:
		slot.reserve -= take


func _fire() -> void:
	var s := stats()
	slots[current].mag -= 1
	_cooldown += 1.0 / float(s.fire_rate)
	_since_shot = 0.0
	shots_fired += 1
	var result := _trace(s)
	if not result.is_empty() and result.has("target"):
		shots_hit += 1
		if result.zone == "head":
			headshots += 1
		if result.killed:
			kills += 1
		hit.emit(result)
	_bloom = minf(_bloom + float(s.spread_per_shot), float(s.spread_max))
	var kick := lerpf(1.0, 0.65, _aim)
	player.add_recoil(deg_to_rad(float(s.recoil_pitch) * kick), deg_to_rad(_rng.randf_range(-1.0, 1.0) * float(s.recoil_yaw) * kick))
	_kick = 1.0
	_flash_left = 0.05
	_flash.rotation.z = _rng.randf() * TAU
	Sfx.play(self, String(s.sound), -2.0, 0.06)
	fired.emit()


## Casts one shot from the centre of the screen. Returns what it hit.
func _trace(s: Dictionary) -> Dictionary:
	var cam: Camera3D = player.camera
	var origin := cam.global_position
	var dir := _spread_dir(cam.global_basis, deg_to_rad(spread_degrees()))
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * float(s.range), HIT_MASK, player.hitbox_rids())
	query.collide_with_areas = true
	var res: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	if res.is_empty():
		return {}
	var pos: Vector3 = res.position
	var normal: Vector3 = res.normal
	var distance := origin.distance_to(pos)
	var collider: Object = res.collider
	var receiver := _find_receiver(collider)
	var fx_parent: Node = player.get_parent()
	if receiver == null:
		Effects.impact(fx_parent, pos, normal, String(collider.get_meta("surface", "concrete")) if collider else "concrete")
		return {"position": pos}
	var zone := String(collider.get_meta("zone", "body"))
	if "team" in receiver and receiver.team == player.team:
		Effects.impact(fx_parent, pos, normal, "flesh")
		return {"position": pos}  # no friendly fire
	var damage := int(round(WeaponData.damage_at(s, distance) * WeaponData.zone_mult(s, zone)))
	var killed: bool = receiver.take_damage(damage, zone, origin, player)
	Effects.impact(fx_parent, pos, normal, String(collider.get_meta("surface", "target")))
	return {"target": receiver, "zone": zone, "damage": damage, "killed": killed, "distance": distance, "position": pos}


func _find_receiver(collider: Object) -> Node:
	var node := collider as Node
	while node != null:
		if node.has_method("take_damage"):
			return node
		node = node.get_parent()
	return null


## A random direction within `cone` radians of the view's forward direction,
## spread evenly over the cone's area.
func _spread_dir(basis: Basis, cone: float) -> Vector3:
	var forward := -basis.z
	if cone <= 0.0:
		return forward
	var r := tan(cone) * sqrt(_rng.randf())
	var a := _rng.randf() * TAU
	return (forward + basis.x * r * cos(a) + basis.y * r * sin(a)).normalized()


# --- First-person model --------------------------------------------------------

func _process(delta: float) -> void:
	var s := stats()
	var model := _models[current]
	var aim_e := ease(_aim, -2.0)
	var pos: Vector3 = (s.hip_pos as Vector3).lerp(s.aim_pos as Vector3, aim_e)
	var rot := Vector3.ZERO

	_sprint_blend = move_toward(_sprint_blend, 1.0 if player.sprinting else 0.0, delta * 6.0)
	pos += Vector3(-0.05, -0.04, 0.03) * _sprint_blend
	rot += Vector3(-0.3, 0.7, 0.25) * _sprint_blend

	if is_reloading():
		var d := sin(reload_progress() * PI)
		pos.y -= 0.07 * d
		rot += Vector3(-0.45, 0.0, 0.5) * d
	if is_switching():
		var k := _switch_left / float(s.equip_time)
		pos.y -= 0.25 * k
		rot.x -= 0.7 * k

	_kick = move_toward(_kick, 0.0, delta * 12.0)
	pos.z += 0.045 * _kick * lerpf(1.0, 0.5, _aim)
	rot.x += 0.07 * _kick * lerpf(1.0, 0.3, _aim)

	# Sway: the gun lags a little behind fast turns.
	var look := Vector2(player.rotation.y, player.head.rotation.x)
	var turn := Vector2(wrapf(look.x - _last_look.x, -PI, PI), look.y - _last_look.y)
	_last_look = look
	var target_sway := (turn / maxf(delta, 0.001) * 0.012).limit_length(0.06)
	_sway = _sway.lerp(target_sway, 1.0 - exp(-delta * 10.0))
	var sway_scale := lerpf(1.0, 0.15, _aim)
	pos.x += _sway.x * sway_scale
	pos.y -= _sway.y * sway_scale
	rot.y -= _sway.x * sway_scale * 2.0

	model.position = pos
	model.rotation = rot

	_flash_left -= delta
	_flash.visible = _flash_left > 0.0
	_flash_light.light_energy = 2.5 if _flash_left > 0.0 else 0.0
