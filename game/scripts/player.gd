## The player's soldier: first-person movement and look.
## Walk, sprint, crouch (with a headroom check), jump, mouse and gamepad look,
## head bob, landing dip, recoil kick and recovery. The camera carries the weapon.
## As a soldier it has a team, hitboxes (head and body), health, an arsenal
## (arsenal.gd), and death and respawn.
##
## Commands come from local_input.gd (or tests, with `scripted`), or in a LAN match
## from the owner's computer: the host then steps the soldier itself
## (`net_driven`, step_movement()) and a client replays its own inputs with the same
## function after a correction (net_match.gd). Players seen from outside (`local`
## off) show the animated soldier body instead of the first-person view. Damage, health
## regeneration, deaths, respawns and the arsenal are run by the gameplay authority
## (game_authority.gd); methods starting with `auth_` are called only by it.
extends CharacterBody3D

const Settings := preload("res://scripts/settings.gd")
const WeaponScript := preload("res://scripts/weapon.gd")
const Arsenal := preload("res://scripts/arsenal.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentManager := preload("res://scripts/weapons/attachment_manager.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const Effects := preload("res://scripts/effects.gd")
const Stairs := preload("res://scripts/stairs.gd")
const Sfx := preload("res://scripts/sfx.gd")

signal damaged(amount: int, from: Vector3, attacker: Node)
signal died(victim: Node, killer: Node, headshot: bool)

const WALK_SPEED := 5.0
const SPRINT_SPEED := 7.4
const CROUCH_SPEED := 2.4
const AIM_SPEED_MULT := 0.6
const GROUND_ACCEL := 50.0
const GROUND_DECEL := 40.0
const AIR_ACCEL := 10.0
const JUMP_VELOCITY := 4.9
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.15
const RADIUS := 0.35
const EYE_BELOW_TOP := 0.14
const CROUCH_RATE := 7.0
const MAX_PITCH := 1.53  # about 88 degrees
const KILL_HEIGHT := -40.0

var head: Node3D
var camera: Camera3D
var weapon: WeaponScript
var team := 0
var max_health := 100
var health := 100
var alive := true
## Seconds since the last damage, and partial health regenerated (the authority's).
var since_damage := 99.0
var regen_carry := 0.0
## Weapons and ammunition, run by the authority.
var arsenal: Arsenal = Arsenal.new()
## What each weapon wears (Phase 16, visual only): the profile's choices for this
## computer's player, the lobby's for LAN players (validated by the host).
var attachments := AttachmentManager.new()
## Shot spread is rolled by the authority with this soldier's generator.
var rng := RandomNumberGenerator.new()
## The player this computer controls: its camera is the one in use. Other players
## (a LAN host's copies of its clients) show a third-person body instead.
var local := true
## Name shown on scoreboards and nameplates ("You" for this computer's player).
var player_name := "You"
## LAN host: moved only by net_match.gd, one step per command from its owner.
var net_driven := false
## When it last (re)spawned (msec), for spawn protection in LAN matches.
var spawned_at := 0
## The third-person body (players that aren't `local`).
var body: BotModel
## False while the game is paused or waiting for the click that captures the mouse.
var input_enabled := true
## Weapons to start with (weapon_data.gd ids); set before the node enters the tree.
var loadout: Array = []
## Sleeve camo for the first-person arms.
var camo := "woodland"

## Movement commands, set by local_input.gd, or by tests when `scripted` is on.
var scripted := false
var move_input := Vector2.ZERO
var jump_pressed := false
var crouch_held := false
var sprint_held := false

## Browsers can report one huge jump of the mouse just after the pointer locks;
## mouse look ignores movement until this time (milliseconds).
var ignore_mouse_until := 0

var spawn_transform := Transform3D.IDENTITY
var sprinting := false

var _shape: CapsuleShape3D
var _collider: CollisionShape3D
var _probe := CapsuleShape3D.new()
var _crouch := 0.0
var _bob := 0.0
var _land_dip := 0.0
var _recoil_debt := 0.0
var _body_box: Area3D
var _head_box: Area3D
var _shake := 0.0
var _step_distance := 0.0
var _dead_time := 0.0
var _height := STAND_HEIGHT
## LAN: how far the view lags behind the body after a correction (world space);
## shrinks to nothing so corrections never jump the camera.
var _view_offset := Vector3.ZERO
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1 | 2  # the world, and other soldiers
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(46.0)
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = STAND_HEIGHT
	_collider = CollisionShape3D.new()
	_collider.shape = _shape
	_collider.position.y = STAND_HEIGHT * 0.5
	add_child(_collider)
	_probe.radius = RADIUS * 0.95
	_probe.height = STAND_HEIGHT

	head = Node3D.new()
	head.name = "Head"
	head.position.y = STAND_HEIGHT - EYE_BELOW_TOP
	add_child(head)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = Settings.vertical_fov(Settings.fov)
	camera.near = 0.03
	camera.far = 600.0
	head.add_child(camera)
	camera.current = local

	_body_box = _hitbox("body", Vector3(0.5, 1.5, 0.5))
	_head_box = _hitbox("head", Vector3(0.26, 0.28, 0.28))
	_place_hitboxes(STAND_HEIGHT)

	rng.randomize()
	arsenal.set_loadout(loadout if not loadout.is_empty() else WeaponData.loadout("rifle"))
	weapon = WeaponScript.new()
	weapon.name = "Weapon"
	weapon.player = self
	weapon.camo = camo
	camera.add_child(weapon)
	weapon.visible = local
	if not local:
		body = BotModel.new()
		body.build(team, arsenal.weapon_id(), attachments)
		add_child(body)
	spawn_transform = global_transform
	var authority := GameAuthority.find(self)
	if authority != null:
		authority.register(self)


func _hitbox(zone: String, size: Vector3) -> Area3D:
	var area := Area3D.new()
	area.collision_layer = 4
	area.collision_mask = 0
	area.monitoring = false
	area.set_meta("zone", zone)
	area.set_meta("surface", "flesh")
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	area.add_child(cs)
	add_child(area)
	return area


func _place_hitboxes(height: float) -> void:
	var body_h := height - 0.3
	(_body_box.get_child(0).shape as BoxShape3D).size.y = body_h
	_body_box.position.y = body_h * 0.5
	_head_box.position.y = height - 0.16


# --- What other code asks of any soldier (bots answer the same) --------------------

func display_name() -> String:
	return player_name


func is_alive() -> bool:
	return alive


func eye_position() -> Vector3:
	return camera.global_position


func chest_position() -> Vector3:
	return global_position + Vector3(0, _shape.height * 0.7, 0)


func head_position() -> Vector3:
	return global_position + Vector3(0, _shape.height - 0.16, 0)


func hitbox_rids() -> Array[RID]:
	return [get_rid(), _body_box.get_rid(), _head_box.get_rid()]


## Turns the view by `delta` radians (x: right, y: down).
func look(delta: Vector2) -> void:
	rotate_y(-delta.x)
	var dy := -delta.y if Settings.invert_y else delta.y
	head.rotation.x = clampf(head.rotation.x - dy, -MAX_PITCH, MAX_PITCH)
	if dy > 0.0:
		# Pulling down against recoil counts as recovering it.
		_recoil_debt = maxf(_recoil_debt - dy, 0.0)


## A footstep every stride: further apart when sprinting, quieter when crouching.
func _footsteps(delta: float) -> void:
	if not is_on_floor() or not alive:
		return
	var hspeed := horizontal_speed()
	if hspeed < 0.5:
		_step_distance = 0.0
		return
	_step_distance += hspeed * delta
	var stride := 2.3 if sprinting else 1.8
	if _step_distance >= stride:
		_step_distance -= stride
		# Your own steps: on the surface underfoot, louder running, much quieter crouched.
		Sfx.footstep(self, global_position, lerpf(-12.0, -22.0, _crouch) + (2.0 if sprinting else 0.0), true)


## A nearby explosion shakes the view (0 to 1).
func add_shake(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.0)


## Points the camera at a world position (used by tests and spawn points).
func look_at_point(target: Vector3) -> void:
	var d := target - camera.global_position
	rotation.y = atan2(-d.x, -d.z)
	head.rotation.x = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -MAX_PITCH, MAX_PITCH)


## Recoil from a shot, in radians: the view kicks up (and a little sideways), and most
## of the vertical kick comes back on its own once firing stops.
func add_recoil(pitch: float, yaw: float) -> void:
	head.rotation.x = clampf(head.rotation.x + pitch, -MAX_PITCH, MAX_PITCH)
	rotate_y(yaw)
	_recoil_debt += pitch * 0.75


func crouch_amount() -> float:
	return _crouch


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func _physics_process(delta: float) -> void:
	if net_driven:
		return  # the LAN host steps it, one command at a time
	step_movement(delta)
	_update_recoil(delta)
	_update_camera(delta, _height)


## One movement step from the current commands: crouching, walking, sprinting,
## jumping, gravity, stairs. `presentation` off skips sounds and the landing dip (a
## LAN host stepping someone else's soldier, or a client replaying inputs).
func step_movement(delta: float, presentation := true) -> void:
	var on_floor := is_on_floor()

	var want_crouch := crouch_held
	if not want_crouch and _crouch > 0.0 and not _has_headroom():
		want_crouch = true  # can't stand up under something low
	_crouch = move_toward(_crouch, 1.0 if want_crouch else 0.0, CROUCH_RATE * delta)
	var height := lerpf(STAND_HEIGHT, CROUCH_HEIGHT, _crouch)
	_height = height
	_shape.height = height
	_collider.position.y = height * 0.5
	_place_hitboxes(height)

	sprinting = sprint_held and move_input.y < -0.3 and _crouch < 0.5 \
			and not weapon.wants_aim() and not weapon.trigger_held
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	speed = lerpf(speed, CROUCH_SPEED, _crouch)
	speed *= lerpf(1.0, AIM_SPEED_MULT, weapon.aim_amount())
	speed *= weapon.move_mult()

	var wish := global_basis * Vector3(move_input.x, 0.0, move_input.y)
	wish.y = 0.0
	var target := Vector2(wish.x, wish.z).limit_length(1.0) * speed
	var hv := Vector2(velocity.x, velocity.z)
	var accel := AIR_ACCEL
	if on_floor:
		accel = GROUND_ACCEL if target.length() > 0.01 else GROUND_DECEL
	hv = hv.move_toward(target, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	if not on_floor:
		velocity.y -= _gravity * delta
	if jump_pressed and on_floor and _crouch < 0.3:
		velocity.y = JUMP_VELOCITY
	jump_pressed = false

	var fall_speed := velocity.y
	Stairs.step_up(self, delta)
	move_and_slide()
	if presentation:
		if is_on_floor() and not on_floor and fall_speed < -2.0:
			_land_dip = clampf(-fall_speed * 0.012, 0.0, 0.12)
			Sfx.play(self, "land", -8.0)
		_footsteps(delta)
	if global_position.y < KILL_HEIGHT and presentation:
		respawn()


## Shows a shot from outside (a LAN host's copy of someone else's player): tracer,
## muzzle flash and the gunshot where it happened. This computer's own player shows
## its shots through the first-person weapon instead.
func present_shot(ends: Array) -> void:
	if local or body == null:
		return
	var fx_parent := get_parent()
	var muzzle_pos: Vector3 = body.muzzle.global_position
	if not ends.is_empty():
		Effects.tracer(fx_parent, muzzle_pos, ends[0])
	Effects.flash(fx_parent, muzzle_pos)
	Sfx.play_3d(fx_parent, String(arsenal.stats().sound), muzzle_pos, -1.0, 0.04, float(arsenal.stats().get("sound_pitch", 1.0)))


## LAN client: the host changed this computer's player's health (net_combat.gd).
## Only the host decides; this shows it: the HUD's hurt flash and damage direction.
func net_set_health(new_health: int, amount: int, from: Vector3, attacker: Node) -> void:
	health = clampi(new_health, 0, max_health)
	if amount > 0:
		damaged.emit(amount, from, attacker)


## LAN client: the host says this computer's player died.
func net_die(killer: Node, headshot: bool) -> void:
	if alive:
		health = 0
		_die(killer, headshot)


## LAN client: the host brought this computer's player back.
func net_respawn(xform: Transform3D) -> void:
	auth_respawn(xform)
	arsenal.refill()
	spawned_at = Time.get_ticks_msec()


## The hitbox areas (the host moves them back in time for lag compensation).
func hitbox_areas() -> Array:
	return [_body_box, _head_box]


## Movement state a LAN client corrects to: {pos, vel, crouch}.
func movement_state() -> Dictionary:
	return {"pos": global_position, "vel": velocity, "crouch": _crouch}


func set_movement_state(st: Dictionary) -> void:
	global_position = st.pos
	velocity = st.vel
	_crouch = float(st.crouch)


## LAN: after a correction moved the body by -`offset`, the view starts `offset`
## away and glides back, so the camera never jumps.
func add_view_correction(offset: Vector3) -> void:
	_view_offset += offset


func _process(delta: float) -> void:
	if body == null:
		return
	var a = arsenal
	body.pose_net(delta, {"aim_yaw": 0.0, "pitch": head.rotation.x, "crouch": _crouch, "speed": horizontal_speed(),
			"on_floor": is_on_floor(), "aiming": weapon.aim_held, "weapon_id": a.weapon_id(),
			"reloading": a.is_reloading(), "switching": a.is_switching()})


func _update_recoil(delta: float) -> void:
	if _recoil_debt <= 0.0 or weapon.time_since_shot() < 0.08:
		return
	var rate := deg_to_rad(weapon.recoil_recover())
	var step := minf(_recoil_debt, rate * delta)
	head.rotation.x = clampf(head.rotation.x - step, -MAX_PITCH, MAX_PITCH)
	_recoil_debt -= step


func _update_camera(delta: float, height: float) -> void:
	var hspeed := horizontal_speed()
	if is_on_floor() and hspeed > 0.5:
		_bob += delta * hspeed * 2.2
	var amp := clampf(hspeed / WALK_SPEED, 0.0, 1.5) * 0.022 * lerpf(1.0, 0.25, weapon.ads_amount())
	_land_dip = move_toward(_land_dip, 0.0, delta * 0.5)
	head.position = Vector3(0.0, height - EYE_BELOW_TOP, 0.0)
	if _view_offset.length_squared() > 0.000001:
		head.position += global_basis.inverse() * _view_offset
		_view_offset *= exp(-delta * 15.0)
	if not alive:
		# Dead: the view sinks to the ground and tilts.
		_dead_time += delta
		var k := ease(minf(_dead_time * 2.0, 1.0), 0.4)
		head.position.y = lerpf(height - EYE_BELOW_TOP, 0.35, k)
		camera.rotation.z = 0.5 * k
	camera.position = Vector3(cos(_bob) * amp * 0.6, sin(_bob * 2.0) * amp - _land_dip, 0.0)
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 2.5, 0.0)
		var k := _shake * _shake * 0.08
		camera.position += Vector3(randf_range(-k, k), randf_range(-k, k), 0.0)
	# (Phase 17) the aimed view's zoom follows the view's own blend; a scope snaps to
	# its magnification while the overlay hides the change.
	var hfov: float = Settings.fov * lerpf(1.0, weapon.aim_fov_mult(), weapon.ads_amount())
	if sprinting:
		hfov += 6.0
	var target_fov := Settings.vertical_fov(hfov)
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-delta * 14.0))


func _has_headroom() -> bool:
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _probe
	params.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, STAND_HEIGHT * 0.5 + 0.03, 0.0))
	params.collision_mask = 1
	params.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty()


## Damage from a hit, carried out by the gameplay authority. Returns true when it killed.
func take_damage(amount: int, zone: String, from: Vector3, attacker: Node) -> bool:
	var authority := GameAuthority.find(self)
	if authority == null:
		push_error("No gameplay authority: damage ignored")
		return false
	return authority.apply_damage(self, amount, zone, from, attacker)


## The authority applies damage. Returns true when it killed.
func auth_take_damage(amount: int, zone: String, from: Vector3, attacker: Node) -> bool:
	if not alive:
		return false
	health = maxi(health - amount, 0)
	damaged.emit(amount, from, attacker)
	if health == 0:
		_die(attacker, zone == "head")
		return true
	return false


func _die(killer: Node, headshot: bool) -> void:
	alive = false
	_dead_time = 0.0
	move_input = Vector2.ZERO
	weapon.visible = false
	weapon.trigger_held = false
	if body != null:
		body.fall(0.0)
	_body_box.collision_layer = 0
	_head_box.collision_layer = 0
	died.emit(self, killer, headshot)


## Back to the spawn point (falling out of the world).
func respawn() -> void:
	respawn_at(spawn_transform)


## Asks the authority to bring this soldier back at `xform`.
func respawn_at(xform: Transform3D) -> void:
	var authority := GameAuthority.find(self)
	if authority != null:
		authority.respawn(self, xform)


## The authority brings the soldier back (it refills the arsenal itself).
func auth_respawn(xform: Transform3D) -> void:
	global_transform = Transform3D(Basis.from_euler(Vector3(0, xform.basis.get_euler().y, 0)), xform.origin)
	velocity = Vector3.ZERO
	head.rotation.x = 0.0
	camera.rotation.z = 0.0
	health = max_health
	alive = true
	_recoil_debt = 0.0
	_view_offset = Vector3.ZERO
	weapon.visible = local
	if body != null:
		body.reset()
	_body_box.collision_layer = 4
	_head_box.collision_layer = 4
