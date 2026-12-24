## Another player as a LAN client sees them: the animated soldier body, a nameplate,
## and a collider (so the local player bumps into them as it would on the host).
## It doesn't simulate anything. net_match.gd feeds it the host's snapshots, and it
## shows the player INTERP_DELAY seconds in the past, interpolated between the two
## snapshots around that time, so movement stays smooth through a lost or late packet.
extends CharacterBody3D

const AttachmentManager := preload("res://scripts/weapons/attachment_manager.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const Effects := preload("res://scripts/effects.gd")
const Sfx := preload("res://scripts/sfx.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

## How far behind the newest snapshot remote players are shown (seconds): two
## snapshot intervals at 20 per second, so one lost snapshot is bridged.
const INTERP_DELAY := 0.1
## How long to keep moving along the last velocity when snapshots stop (seconds).
const MAX_EXTRAPOLATION := 0.15
const BUFFER_SIZE := 20

var peer_id := 0
var player_name := ""
## A bot run by the host (match-scoped negative id): marked as such, never run here.
var is_bot := false
var team := 0
## What its weapons wear (Phase 16), from the host.
var attachments := AttachmentManager.new()
var body: BotModel

## {t (host time), pos, vel, yaw, pitch, crouch, on_floor, aiming, sprinting, alive,
##  weapon_id, reloading, switching}, oldest first.
var snapshots: Array = []
## Diagnostics: snapshots that arrived too late or twice, and how far behind the
## newest one the shown state was, on average.
var late_snapshots := 0
var delay_sum := 0.0
var delay_samples := 0
## The state shown last (tests).
var shown := {}

var _weapon_at_start := "rifle"
var _shown_time := -1.0
## Distance walked since the last footstep (Phase 11).
var _step_distance := 0.0
## Footsteps heard from this puppet (tests).
var steps_played := 0
## Alive as the host last said (death events and snapshots).
var alive := true
var health := 100
var _col: CollisionShape3D
var _label: Label3D


## Call before adding it to the tree.
## `attachment_configs`: what the soldier's weapons wear ({weapon id: config}), as
## the host sent it; checked again here, so anything unknown shows the default.
func setup(id: int, display_name: String, team_id: int, xform: Transform3D, weapon_id: String, attachment_configs = {}) -> void:
	attachments.load_configs(attachment_configs)
	peer_id = id
	player_name = display_name
	team = team_id
	name = "Puppet_%d" % id
	transform = xform
	_weapon_at_start = weapon_id


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)
	_col = col
	body = BotModel.new()
	body.build(team, _weapon_at_start, attachments)
	add_child(body)
	var label := Label3D.new()
	label.text = ("%s  [bot]" % player_name) if is_bot else player_name
	label.position.y = 2.15
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0012
	label.font_size = 18
	label.outline_size = 6
	label.modulate = Color(0.95, 0.94, 0.88)
	add_child(label)
	_label = label


func display_name() -> String:
	return player_name


## The host says this player died: the death animation, no collider, no nameplate.
func die() -> void:
	if not alive:
		return
	alive = false
	health = 0
	body.fall(0.0)
	_col.disabled = true
	_label.visible = false


## The host brought this player back.
func revive() -> void:
	alive = true
	health = 100
	body.reset()
	_col.disabled = false
	_label.visible = true


## A shot this player fired, as the host reported it: tracer, flash, gunshot.
func present_shot(ends: Array) -> void:
	var muzzle_pos: Vector3 = body.muzzle.global_position
	var fx_parent := get_parent()
	if not ends.is_empty():
		Effects.tracer(fx_parent, muzzle_pos, ends[0])
	Effects.flash(fx_parent, muzzle_pos)
	var wid := String(shown.get("weapon_id", _weapon_at_start))
	var ws: Dictionary = WeaponData.WEAPONS.get(wid, WeaponData.WEAPONS.rifle)
	Sfx.play_3d(fx_parent, String(ws.sound), muzzle_pos, -1.0, 0.04, float(ws.get("sound_pitch", 1.0)))


## A snapshot from the host. Older than what's already shown, or a repeat: ignored.
func push(st: Dictionary) -> void:
	var t: float = st.t
	if t <= _shown_time:
		late_snapshots += 1
		return
	for i in snapshots.size():
		var other: float = snapshots[i].t
		if is_equal_approx(other, t):
			late_snapshots += 1
			return
		if other > t:
			snapshots.insert(i, st)  # out of order: put it in its place
			return
	snapshots.append(st)
	while snapshots.size() > BUFFER_SIZE:
		snapshots.pop_front()


## Jumps straight to a state (spawn, respawn): no sliding across the map.
func teleport(xform: Transform3D) -> void:
	snapshots.clear()
	transform = xform
	_shown_time = -1.0


## Shows the player at host time `render_time`.
func render(render_time: float, delta: float) -> void:
	if snapshots.is_empty():
		return
	var st: Dictionary
	var newest: Dictionary = snapshots[-1]
	if render_time >= float(newest.t):
		# Nothing newer yet (a lost or late packet): carry on along the last velocity
		# for a moment, then hold.
		var ahead := minf(render_time - float(newest.t), MAX_EXTRAPOLATION)
		st = newest.duplicate()
		st.pos = (newest.pos as Vector3) + (newest.vel as Vector3) * ahead
	elif render_time <= float(snapshots[0].t):
		st = snapshots[0]
	else:
		var i := 1
		while float(snapshots[i].t) < render_time:
			i += 1
		var a: Dictionary = snapshots[i - 1]
		var b: Dictionary = snapshots[i]
		var k := (render_time - float(a.t)) / maxf(float(b.t) - float(a.t), 0.0001)
		st = b.duplicate()
		st.pos = (a.pos as Vector3).lerp(b.pos, k)
		st.vel = (a.vel as Vector3).lerp(b.vel, k)
		st.yaw = lerp_angle(float(a.yaw), float(b.yaw), k)
		st.pitch = lerpf(float(a.pitch), float(b.pitch), k)
		st.crouch = lerpf(float(a.crouch), float(b.crouch), k)
		st.on_floor = a.on_floor if k < 0.5 else b.on_floor
	# Forget snapshots that can't be needed any more (keep one before render_time).
	while snapshots.size() > 2 and float(snapshots[1].t) < render_time:
		snapshots.pop_front()
	_shown_time = minf(render_time, float(newest.t))
	delay_sum += float(newest.t) - render_time
	delay_samples += 1
	global_position = st.pos
	rotation.y = float(st.yaw)
	shown = st
	if not bool(st.alive) and alive:
		die()  # in case the death event is still on its way
	if not alive:
		return
	_footsteps(st, delta)
	body.pose_net(delta, {"aim_yaw": float(st.get("aim_yaw", 0.0)), "pitch": st.pitch, "crouch": st.crouch,
			"speed": Vector2((st.vel as Vector3).x, (st.vel as Vector3).z).length(), "on_floor": st.on_floor,
			"aiming": st.aiming, "weapon_id": st.weapon_id, "reloading": st.reloading, "switching": st.switching})


## Footsteps from the replicated movement (Phase 11), by the same rule as a bot's
## (bot.gd): louder running, silent crouched, none in the air. Nothing a player can't
## already see: the movement shown.
func _footsteps(st: Dictionary, delta: float) -> void:
	var speed := Vector2((st.vel as Vector3).x, (st.vel as Vector3).z).length()
	if not bool(st.on_floor) or speed < 0.8 or float(st.crouch) > 0.5:
		_step_distance = 0.0
		return
	_step_distance += speed * delta
	if _step_distance > 2.0:
		_step_distance = 0.0
		steps_played += 1
		Sfx.footstep(get_parent(), global_position, -6.0 if speed > 3.0 else -14.0, false)


## Average seconds the shown state was behind the newest snapshot.
func average_delay() -> float:
	return delay_sum / delay_samples if delay_samples > 0 else 0.0
