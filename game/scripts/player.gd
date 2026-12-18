## The player's soldier: first-person movement and look.
## Walk, sprint, crouch (with a headroom check), jump, mouse and gamepad look,
## head bob, landing dip, recoil kick and recovery. The camera carries the weapon.
extends CharacterBody3D

const Settings := preload("res://scripts/settings.gd")
const WeaponScript := preload("res://scripts/weapon.gd")

signal damaged(amount: int)
signal died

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
var max_health := 100
var health := 100
## False while the game is paused or waiting for the click that captures the mouse.
var input_enabled := true

## Tests (and later the bots' shared movement code) set these instead of the keyboard.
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
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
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
	camera.current = true

	weapon = WeaponScript.new()
	weapon.name = "Weapon"
	weapon.player = self
	camera.add_child(weapon)
	spawn_transform = global_transform


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		if Time.get_ticks_msec() < ignore_mouse_until:
			return
		# screen_relative is the real mouse movement, unaffected by the window's stretch.
		var motion: Vector2 = event.screen_relative
		look(motion * Settings.mouse_sensitivity * 0.001 * weapon.look_scale())


## Turns the view by `delta` radians (x: right, y: down).
func look(delta: Vector2) -> void:
	rotate_y(-delta.x)
	var dy := -delta.y if Settings.invert_y else delta.y
	head.rotation.x = clampf(head.rotation.x - dy, -MAX_PITCH, MAX_PITCH)
	if dy > 0.0:
		# Pulling down against recoil counts as recovering it.
		_recoil_debt = maxf(_recoil_debt - dy, 0.0)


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
	if not scripted:
		_read_input()
	var on_floor := is_on_floor()

	var want_crouch := crouch_held
	if not want_crouch and _crouch > 0.0 and not _has_headroom():
		want_crouch = true  # can't stand up under something low
	_crouch = move_toward(_crouch, 1.0 if want_crouch else 0.0, CROUCH_RATE * delta)
	var height := lerpf(STAND_HEIGHT, CROUCH_HEIGHT, _crouch)
	_shape.height = height
	_collider.position.y = height * 0.5

	sprinting = sprint_held and move_input.y < -0.3 and _crouch < 0.5 \
			and not weapon.wants_aim() and not weapon.trigger_held
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	speed = lerpf(speed, CROUCH_SPEED, _crouch)
	speed *= lerpf(1.0, AIM_SPEED_MULT, weapon.aim_amount())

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
	move_and_slide()
	if is_on_floor() and not on_floor and fall_speed < -2.0:
		_land_dip = clampf(-fall_speed * 0.012, 0.0, 0.12)

	_update_recoil(delta)
	_update_camera(delta, height)
	if global_position.y < KILL_HEIGHT:
		respawn()


func _read_input() -> void:
	if not input_enabled:
		move_input = Vector2.ZERO
		crouch_held = false
		sprint_held = false
		return
	move_input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if Input.is_action_just_pressed("jump"):
		jump_pressed = true
	crouch_held = Input.is_action_pressed("crouch")
	sprint_held = Input.is_action_pressed("sprint")
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if stick != Vector2.ZERO:
		# Squared response: fine aim near the centre, fast turns at full tilt.
		look(stick * stick.length() * Settings.gamepad_sensitivity * weapon.look_scale() * get_physics_process_delta_time())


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
	var amp := clampf(hspeed / WALK_SPEED, 0.0, 1.5) * 0.022 * lerpf(1.0, 0.25, weapon.aim_amount())
	_land_dip = move_toward(_land_dip, 0.0, delta * 0.5)
	head.position.y = height - EYE_BELOW_TOP
	camera.position = Vector3(cos(_bob) * amp * 0.6, sin(_bob * 2.0) * amp - _land_dip, 0.0)
	var hfov: float = Settings.fov * lerpf(1.0, weapon.aim_fov_mult(), weapon.aim_amount())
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


## Damage from a hit. Returns true when it killed. (Used once bots shoot back.)
func take_damage(amount: int, _zone: String, _from: Vector3, _attacker: Node) -> bool:
	if health <= 0:
		return false
	health = maxi(health - amount, 0)
	damaged.emit(amount)
	if health == 0:
		died.emit()
		return true
	return false


func respawn() -> void:
	global_transform = spawn_transform
	velocity = Vector3.ZERO
	head.rotation.x = 0.0
	health = max_health
	_recoil_debt = 0.0
