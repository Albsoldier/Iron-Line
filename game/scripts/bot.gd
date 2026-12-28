## A bot soldier: the body, movement along the navigation mesh, aiming at its
## real turn speed, its gun, and perception (sight with line of sight and a field
## of view; hearing comes through the skirmish). Decisions are in bot_brain.gd.
##
## Bots think and act only on the gameplay authority (game_authority.gd). Like the
## player, a bot *requests* its shots and grenades from the authority, which checks
## them against its arsenal (arsenal.gd) and applies damage; deaths, health
## regeneration and respawns are the authority's too. Methods starting with `auth_`
## are called only by it.
extends CharacterBody3D

const WeaponData := preload("res://scripts/weapon_data.gd")
const Effects := preload("res://scripts/effects.gd")
const Sfx := preload("res://scripts/sfx.gd")
const AttachmentManager := preload("res://scripts/weapons/attachment_manager.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const BotBrain := preload("res://scripts/bot_brain.gd")
const Stairs := preload("res://scripts/stairs.gd")
const Explosives := preload("res://scripts/explosives.gd")
const Arsenal := preload("res://scripts/arsenal.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")

signal died(victim: Node, killer: Node, headshot: bool)
signal damaged(amount: int, from: Vector3, attacker: Node)

const RUN_SPEED := 4.6
const WALK_SPEED := 2.2
const CROUCH_SPEED := 1.8
const ACCEL := 30.0
const HEIGHT := 1.8
const RADIUS := 0.35
const EYE_STAND := 1.58
const EYE_CROUCH := 1.2
const RELOAD_MULT := 1.15  # bots reload a little slower than the player
const GRENADES := 1

var team := 1
var bot_name := "Bot"
## What its weapon wears (Phase 16, visual only). Unless set before it enters the tree
## (or `random_attachments` is off), it picks a valid random look from its name.
var attachments := AttachmentManager.new()
var random_attachments := true
## Show this bot's name above its head (the player's teammates).
var nameplate := false
var skill: Dictionary = {}
var skirmish  # skirmish.gd
var brain: BotBrain
## Phase 24: its personality (bot_personality.gd id); the brain reads the profile.
var personality := "standard"
var rng := RandomNumberGenerator.new()

var max_health := 100
var health := 100
var alive := true
## Seconds since the last damage, and partial health regenerated (the authority's).
var since_damage := 99.0
var regen_carry := 0.0

## Movement, set by the brain.
var move_speed := RUN_SPEED
var crouching := false
## World-space point the bot is trying to aim at; aim swings towards it.
var aim_target := Vector3.ZERO
## World yaw and pitch the gun is pointing at right now.
var aim_yaw := 0.0
var aim_pitch := 0.0
## Held by the brain; fires as fast as the rifle allows while true.
var trigger := false

## The bot's gun (weapon_data.gd id); set before it enters the tree.
var weapon_id := "rifle"
var gun_stats: Dictionary = WeaponData.WEAPONS.rifle
## The gun's ammunition and timers, and grenades: run by the authority. Bots fire a
## little slower than the player, reload a little slower, never run out of spare
## magazines and reload by themselves when empty.
var arsenal: Arsenal = Arsenal.new()
var mag: int:
	get: return arsenal.mag()
var shots_fired: int:
	get: return arsenal.shots_fired
var grenades: int:
	get: return arsenal.grenades
	set(value): arsenal.grenades = value
var grenades_thrown: int:
	get: return arsenal.grenades_thrown

var model: BotModel
var nav: NavigationAgent3D
var _collider: CollisionShape3D
var _hitboxes := {}  # zone -> Area3D
var _has_move_target := false
var _crouch := 0.0
var _step_distance := 0.0
var _authority: Node
## Time spent in all bots' decisions (microseconds) and how many decisions: for
## measuring AI cost (tools).
static var think_usec := 0
static var think_calls := 0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 2
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(46.0)
	var shape := CapsuleShape3D.new()
	shape.radius = RADIUS
	shape.height = HEIGHT
	_collider = CollisionShape3D.new()
	_collider.shape = shape
	_collider.position.y = HEIGHT * 0.5
	add_child(_collider)

	if not WeaponData.WEAPONS.has(weapon_id):
		weapon_id = "rifle"
	gun_stats = WeaponData.WEAPONS[weapon_id]
	arsenal.fire_rate_mult = 0.85
	arsenal.reload_mult = RELOAD_MULT
	arsenal.empty_reload_time = false
	arsenal.infinite_reserve = true
	arsenal.auto_reload = true
	arsenal.equip_delay = false
	arsenal.grenade_count = GRENADES
	arsenal.set_loadout([weapon_id])
	if random_attachments and attachments.to_dict().is_empty():
		# (Phase 16) a valid look of its own, the same for the same name.
		attachments.load_configs({weapon_id: AttachmentManager.random_config(weapon_id, bot_name)})
	model = BotModel.new()
	model.build(team, weapon_id, attachments)
	add_child(model)

	# Sized to the toon soldier: short legs, a stocky body and a big helmeted head.
	_hitboxes["limb"] = _hitbox("limb", Vector3(0.42, 0.66, 0.42))
	_hitboxes["body"] = _hitbox("body", Vector3(0.5, 0.62, 0.46))
	_hitboxes["head"] = _hitbox("head", Vector3(0.42, 0.42, 0.42))
	_place_hitboxes()

	nav = NavigationAgent3D.new()
	nav.path_desired_distance = 0.7
	nav.target_desired_distance = 0.9
	nav.radius = RADIUS
	nav.height = HEIGHT
	nav.avoidance_enabled = false
	add_child(nav)

	if nameplate:
		var label := Label3D.new()
		label.text = bot_name
		label.position.y = 2.15
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true  # teammates' names show through walls
		label.fixed_size = true
		label.pixel_size = 0.0012
		label.font_size = 18
		label.outline_size = 6
		label.modulate = Color(0.55, 0.9, 0.5)
		add_child(label)

	aim_yaw = rotation.y
	aim_target = eye_position() + Basis.from_euler(Vector3(0, aim_yaw, 0)) * Vector3.FORWARD * 10.0
	brain = BotBrain.new(self)
	brain.set_personality(personality)
	_authority = GameAuthority.find(self)
	if _authority != null:
		_authority.register(self)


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


func _place_hitboxes() -> void:
	var drop := _crouch * 0.35
	_hitboxes.limb.position.y = 0.33 - _crouch * 0.08
	(_hitboxes.limb.get_child(0).shape as BoxShape3D).size.y = 0.66 - _crouch * 0.2
	_hitboxes.body.position.y = 0.97 - drop
	_hitboxes.head.position.y = 1.57 - drop


# --- What other code asks of any soldier (the player answers the same) -----------

func display_name() -> String:
	return bot_name


func is_alive() -> bool:
	return alive


func eye_position() -> Vector3:
	return global_position + Vector3(0, lerpf(EYE_STAND, EYE_CROUCH, _crouch), 0)


func chest_position() -> Vector3:
	return global_position + Vector3(0, 1.02 - _crouch * 0.35, 0)


func head_position() -> Vector3:
	return global_position + Vector3(0, 1.57 - _crouch * 0.35, 0)


func crouch_amount() -> float:
	return _crouch


## The hitbox areas (a LAN host moves them back in time for lag compensation).
func hitbox_areas() -> Array:
	return _hitboxes.values()


func hitbox_rids() -> Array[RID]:
	var rids: Array[RID] = [get_rid()]
	for area in _hitboxes.values():
		rids.append(area.get_rid())
	return rids


## Damage from a hit, carried out by the gameplay authority. Returns true when it killed.
func take_damage(amount: int, zone: String, from: Vector3, attacker: Node) -> bool:
	if _authority == null:
		push_error("No gameplay authority: damage ignored")
		return false
	return _authority.apply_damage(self, amount, zone, from, attacker)


## The authority applies damage. Returns true when it killed.
func auth_take_damage(amount: int, zone: String, from: Vector3, attacker: Node) -> bool:
	if not alive:
		return false
	health = maxi(health - amount, 0)
	damaged.emit(amount, from, attacker)
	brain.on_damaged(from, attacker)
	model.hit_react()
	if health == 0:
		_die(attacker, zone == "head")
		return true
	return false


func _die(killer: Node, headshot: bool) -> void:
	alive = false
	trigger = false
	brain.on_died()
	velocity = Vector3.ZERO
	collision_layer = 0
	for area in _hitboxes.values():
		area.collision_layer = 0
	died.emit(self, killer, headshot)


## Asks the authority to bring this bot back at `xform`.
func respawn_at(xform: Transform3D) -> void:
	if _authority != null:
		_authority.respawn(self, xform)


## The authority brings the bot back (it refills the arsenal itself).
func auth_respawn(xform: Transform3D) -> void:
	global_transform = xform
	velocity = Vector3.ZERO
	health = max_health
	alive = true
	crouching = false
	_crouch = 0.0
	collision_layer = 2
	for area in _hitboxes.values():
		area.collision_layer = 4
	model.reset()
	aim_yaw = rotation.y
	aim_pitch = 0.0
	aim_target = eye_position() + Basis.from_euler(Vector3(0, aim_yaw, 0)) * Vector3.FORWARD * 10.0
	_has_move_target = false
	brain.reset()


# --- Perception ------------------------------------------------------------------

## True if `target` is alive, in range, inside the field of view (or very close),
## and its head or chest can be seen past the walls.
func can_see(target) -> bool:
	if not target.is_alive():
		return false
	var eye := eye_position()
	var to: Vector3 = target.chest_position() - eye
	var dist := to.length()
	if dist > float(skill.sight_range):
		return false
	if dist > 3.0:
		var look := Basis.from_euler(Vector3(0, aim_yaw, 0)) * Vector3.FORWARD
		var flat := Vector3(to.x, 0, to.z)
		if flat.length() > 0.01 and rad_to_deg(look.angle_to(flat.normalized())) > float(skill.fov) * 0.5:
			return false
	return line_clear(eye, target.head_position()) or line_clear(eye, target.chest_position())


## True if nothing solid (the world layer) is between the two points.
func line_clear(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# --- Movement --------------------------------------------------------------------

## Phase 24: the same destination again (within a few centimetres, still on its way)
## doesn't ask the navigation server for a new path.
func go_to(point: Vector3, speed: float = RUN_SPEED) -> void:
	move_speed = speed
	if _has_move_target and nav.target_position.distance_to(point) < 0.3 and not nav.is_navigation_finished():
		return
	nav.target_position = point
	_has_move_target = true
	count_nav_query()


## Phase 24: navigation queries made for bots (the AI benchmark reads them).
static var nav_queries := 0


func count_nav_query() -> void:
	nav_queries += 1
	Engine.set_meta("ai_nav_queries", nav_queries)


func stop_moving() -> void:
	_has_move_target = false


func is_moving_to_target() -> bool:
	return _has_move_target and not nav.is_navigation_finished()


func arrived() -> bool:
	return not _has_move_target or nav.is_navigation_finished()


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func _physics_process(delta: float) -> void:
	if not alive:
		if not is_on_floor():
			velocity.y -= _gravity * delta
			move_and_slide()
		model.fall(delta)
		return

	if _authority == null or not _authority.is_authority:
		return  # bots are simulated only by the authority
	var started := Time.get_ticks_usec()
	brain.think(delta)
	think_usec += Time.get_ticks_usec() - started
	think_calls += 1

	var desired := Vector3.ZERO
	if _has_move_target and not nav.is_navigation_finished():
		var next := nav.get_next_path_position()
		var to := next - global_position
		to.y = 0.0
		if to.length() > 0.05:
			var speed := CROUCH_SPEED if crouching else move_speed
			desired = to.normalized() * speed
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(desired.x, desired.z), ACCEL * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	if not is_on_floor():
		velocity.y -= _gravity * delta
	Stairs.step_up(self, delta)
	move_and_slide()

	_crouch = move_toward(_crouch, 1.0 if crouching else 0.0, delta * 5.0)
	(_collider.shape as CapsuleShape3D).height = lerpf(HEIGHT, 1.2, _crouch)
	_collider.position.y = lerpf(HEIGHT, 1.2, _crouch) * 0.5
	_place_hitboxes()

	_update_aim(delta)
	# The body faces where it walks, or where it aims when it isn't walking.
	var face := aim_yaw
	if hv.length() > 0.5 and not brain.is_fighting():
		face = atan2(-hv.x, -hv.y)
	rotation.y = lerp_angle(rotation.y, face, 1.0 - exp(-delta * 8.0))
	model.pose(delta, wrapf(aim_yaw - rotation.y, -PI, PI), aim_pitch, _crouch, hv.length(), brain.is_fighting())

	_update_gun()
	# Footsteps you can hear: louder running, silent crouching.
	if is_on_floor() and hv.length() > 0.8 and not crouching:
		_step_distance += hv.length() * delta
		if _step_distance > 2.0:
			_step_distance = 0.0
			Sfx.footstep(get_parent(), global_position, -6.0 if hv.length() > 3.0 else -14.0, false)


## Swings the aim towards aim_target, no faster than this bot's turn speed.
func _update_aim(delta: float) -> void:
	var d := aim_target - eye_position()
	if d.length() < 0.01:
		return
	d = d.normalized()
	var want_yaw := atan2(-d.x, -d.z)
	var want_pitch := asin(clampf(d.y, -1.0, 1.0))
	var step := deg_to_rad(float(skill.turn_speed)) * delta
	var dy := wrapf(want_yaw - aim_yaw, -PI, PI)
	var dp := want_pitch - aim_pitch
	var total := sqrt(dy * dy + dp * dp)
	if total <= step:
		aim_yaw = want_yaw
		aim_pitch = want_pitch
	else:
		aim_yaw = wrapf(aim_yaw + dy / total * step, -PI, PI)
		aim_pitch += dp / total * step


## How far, in degrees, the gun points from aim_target.
func aim_offset_degrees() -> float:
	var d := (aim_target - eye_position()).normalized()
	return rad_to_deg(aim_direction().angle_to(d))


func aim_direction() -> Vector3:
	return Basis.from_euler(Vector3(aim_pitch, aim_yaw, 0)) * Vector3.FORWARD


func is_reloading() -> bool:
	return arsenal.is_reloading()


## Holding the trigger: asks the authority for a shot whenever the gun is ready.
func _update_gun() -> void:
	if not trigger or arsenal.fire_blocker() != "":
		return
	# The gun's own small spread on top of the bot's aim.
	var cone := deg_to_rad(float(gun_stats.spread_aim) + (0.6 if horizontal_speed() > 0.5 else 0.2))
	_authority.request_fire(self, eye_position(), aim_direction(), cone,
			deg_to_rad(float(gun_stats.get("pellet_spread", 0.0))))


## Shows a shot the authority fired for this bot: tracer, muzzle flash, gunshot.
func present_shot(ends: Array) -> void:
	var fx_parent := get_parent()
	var muzzle_pos: Vector3 = model.muzzle.global_position
	if not ends.is_empty():
		Effects.tracer(fx_parent, muzzle_pos, ends[0])
	Effects.flash(fx_parent, muzzle_pos)
	Sfx.play_3d(fx_parent, String(gun_stats.sound), muzzle_pos, -1.0, 0.04, float(gun_stats.get("sound_pitch", 1.0)))


## Lobs a grenade to land at `point`, at the flattest angle whose arc clears walls
## and cover on the way. False if it has none or no arc gets there.
func throw_grenade_at(point: Vector3) -> bool:
	if arsenal.grenades <= 0 or not alive:
		return false
	var from := eye_position() + Vector3(0, 0.2, 0)
	var v := Vector3.ZERO
	for angle in [35.0, 48.0, 60.0, 70.0]:
		var candidate := Explosives.lob_velocity(from, point, angle)
		if candidate != Vector3.ZERO and candidate.length() <= 25.0 and _arc_clear(from, candidate, point):
			v = candidate
			break
	if v == Vector3.ZERO or _authority == null:
		return false
	return _authority.request_grenade(self, from, v)


## True if a throw from `from` at velocity `v` gets within 1.5 m of `point` before
## touching the world.
func _arc_clear(from: Vector3, v: Vector3, point: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var prev := from
	var step := 0.06
	for i in 100:
		var t := step * (i + 1)
		var p := from + v * t + Vector3(0, -0.5 * _gravity * t * t, 0)
		if p.distance_to(point) < 1.5:
			return true
		var q := PhysicsRayQueryParameters3D.create(prev, p, 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			return (hit.position as Vector3).distance_to(point) < 1.5
		prev = p
	return false
