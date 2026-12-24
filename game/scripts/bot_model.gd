## A soldier's body: Quaternius's animated toon soldier (models/characters/soldier.glb,
## CC0). Shows only the gun the soldier carries, colours the uniform by team, and
## picks the animation from what the soldier is doing: idle, aiming, running,
## crouching (Duck, held), or dying. The muzzle follows the visible gun.
## The guns (Phase 15) are Iron Line's own models (weapons/weapon_visuals.gd, the
## third-person level), held where the soldier model's own guns were: each sits on
## that gun's bone, its length and position matched to the original's (GUN_FIT), and
## the original meshes stay hidden.
## Human players seen from outside (LAN) use pose_net(), which adds jumping, landing,
## weapon changes, reloads and looking up and down.
extends Node3D

const SOLDIER := preload("res://models/characters/soldier.glb")

## Our weapon ids -> the soldier model's own gun meshes.
## (Phase 18: a new weapon borrows the hand pose of its family's mesh; its own model
## keeps its real length: _fit_gun scales by the family's reference weapon.)
const GUN_MESHES := {
	"rifle": "AK", "smg": "SMG", "shotgun": "Shotgun", "sniper": "Sniper",
	"pistol": "Pistol", "launcher": "RocketLauncher",
	"ar_bullpup": "AK", "ar_battle": "AK", "ar_raider": "AK", "lmg_anvil": "AK", "lmg_bulwark": "AK",
	"dmr_warden": "AK", "dmr_ranger": "AK", "smg_wasp": "SMG", "smg_tunnel": "SMG",
	"sniper_breaker": "Sniper", "shotgun_riot": "Shotgun", "pistol_magnum": "Pistol", "pistol_viper": "Pistol",
}
## The weapon each original mesh was measured against (scale and placement).
const GUN_REFERENCE := {"AK": "rifle", "SMG": "smg", "Shotgun": "shotgun", "Sniper": "sniper",
		"Pistol": "pistol", "RocketLauncher": "launcher"}
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const AttachmentManager := preload("res://scripts/weapons/attachment_manager.gd")

## How each original gun mesh lies in its own space (measured from soldier.glb):
## its long axis is X, 2 units long; [muzzle direction along X, up axis, up sign].
## Iron Line's model (barrel -Z, up +Y) is turned to match and scaled to the same
## length, its bounds centred on the original's.
const GUN_FIT := {
	"AK": [1, Vector3.BACK, 1], "SMG": [-1, Vector3.UP, -1], "Shotgun": [-1, Vector3.UP, -1],
	"Sniper": [1, Vector3.BACK, 1], "Pistol": [1, Vector3.BACK, 1], "RocketLauncher": [1, Vector3.BACK, 1],
}
const ALL_GUNS := ["Revolver", "Sniper", "Revolver_Small", "Pistol", "SMG", "GrenadeLauncher", "ShortCannon",
		"Shotgun", "Sniper_2", "RocketLauncher", "AK", "Shovel", "Knife_2", "Knife_1"]
## Uniform colours by team: 0 is the player's (Iron, woodland), the rest Red Cell (desert).
const UNIFORMS := {
	0: {"main": Color(0.33, 0.4, 0.24), "pants": Color(0.26, 0.3, 0.2)},
	1: {"main": Color(0.62, 0.52, 0.36), "pants": Color(0.5, 0.42, 0.3)},
}
const SCALE := 0.95  # the model is 1.9 m tall; soldiers here are 1.8 m
const ANIM := "CharacterArmature|"
const DUCK_HOLD := 0.55  # the moment of the Duck animation that looks like a crouch

## Where shots and tracers leave the gun (updated every frame).
var muzzle: Node3D

var _root: Node3D
var _anim: AnimationPlayer
var _gun: Node3D  # the gun shown (one of _guns)
var _guns := {}  # weapon id -> its model, made when first carried
var _gun_tip: Node3D  # the shown gun's muzzle tip
## The soldier's attachments (Phase 16): every gun shown wears its configuration and
## follows its changes. Null: defaults.
var attachments: AttachmentManager
var _playing := ""
var _dead := false
var _hit_left := 0.0
var _skeleton: Skeleton3D
var _look: Node  # LookBend: bends the torso and neck to show looking up or down
var _weapon_id := ""
var _land_left := 0.0
var _was_on_floor := true

static var _mats := {}


func build(team: int, weapon_id := "rifle", manager: AttachmentManager = null) -> void:
	attachments = manager
	if attachments != null:
		attachments.changed.connect(_on_attachments_changed)
	_root = SOLDIER.instantiate()
	_root.rotation.y = PI  # the model faces +Z; soldiers here face -Z
	_root.scale = Vector3.ONE * SCALE
	add_child(_root)
	_anim = _root.find_child("AnimationPlayer", true, false)
	for loop_name in ["Idle", "Idle_Shoot", "Run", "Run_Gun", "Jump_Idle"]:
		var a := _anim.get_animation(ANIM + loop_name)
		if a != null:
			a.loop_mode = Animation.LOOP_LINEAR

	var uniform: Dictionary = UNIFORMS.get(team, UNIFORMS[1])
	for mi: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name) not in ALL_GUNS:
			_tint(mi, uniform)
	set_weapon(weapon_id)
	for mi: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	muzzle = Node3D.new()
	muzzle.name = "Muzzle"
	add_child(muzzle)
	muzzle.position = Vector3(0.1, 1.25, -0.8)
	_play("Idle")


## Shows the gun for weapon `id` (weapon_data.gd) and hides the others.
func set_weapon(id: String) -> void:
	if id == _weapon_id:
		return
	_weapon_id = id
	var gun_name: String = GUN_MESHES.get(id, "AK")
	if not GUN_MESHES.has(id):
		id = "rifle"
	for mi: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name) in ALL_GUNS:
			mi.visible = false
			if String(mi.name) == gun_name and not _guns.has(id):
				_guns[id] = _fit_gun(id, mi)
	for gid in _guns:
		_guns[gid].visible = gid == id
	_gun = _guns.get(id)
	_gun_tip = _gun.get_node("Tip") if _gun != null else null


## Iron Line's model of weapon `id`, placed where the original gun mesh `orig` is.
func _fit_gun(id: String, orig: MeshInstance3D) -> Node3D:
	var gun := WeaponVisuals.build(id, 0, attachments.config(id) if attachments != null else {})
	var fit: Array = GUN_FIT.get(String(orig.name), GUN_FIT.AK)
	var back := Vector3.RIGHT * -float(fit[0])     # our +Z (towards the stock)
	var up: Vector3 = fit[1] * float(fit[2])        # our +Y
	var basis := Basis(up.cross(back), up, back)
	var ours := WeaponVisuals.bounds(String(GUN_REFERENCE.get(String(orig.name), id)), 0)
	var theirs := orig.get_aabb()
	var scale := theirs.size.x / ours.size.z
	var b := basis * Basis.from_scale(Vector3.ONE * scale)
	var origin := theirs.get_center() - b * ours.get_center()
	gun.transform = orig.transform * Transform3D(b, origin)
	var tip := Node3D.new()
	tip.name = "Tip"
	tip.position = gun.get_meta("muzzle")
	gun.add_child(tip)
	orig.get_parent().add_child(gun)
	return gun


## A gun's attachments changed: the gun shown for that weapon wears them (its tip moves
## with the muzzle device).
func _on_attachments_changed(weapon_id: String) -> void:
	if _guns.has(weapon_id) and attachments != null:
		attachments.apply_to(_guns[weapon_id])


## Recolours the uniform (the "Character_Main" and "Pants" materials) for the team.
func _tint(mi: MeshInstance3D, uniform: Dictionary) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(i)
		if mat == null:
			continue
		var key := ""
		match String(mat.resource_name):
			"Character_Main":
				key = "main"
			"Pants":
				key = "pants"
		if key == "" or not (mat is BaseMaterial3D):
			continue
		var cache_key := "%s_%s" % [key, (uniform[key] as Color).to_html()]
		if not _mats.has(cache_key):
			var m := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
			m.albedo_color = uniform[key]
			_mats[cache_key] = m
		mi.set_surface_override_material(i, _mats[cache_key])


func _play(anim_name: String, blend := 0.15) -> void:
	if _playing == anim_name:
		return
	_playing = anim_name
	_anim.play(ANIM + anim_name, blend)


## Poses the body. aim_yaw is relative to the body.
func pose(delta: float, aim_yaw: float, _aim_pitch: float, crouch: float, speed: float, fighting := false) -> void:
	if _dead:
		return
	_hit_left = maxf(_hit_left - delta, 0.0)
	if crouch > 0.5:
		if _playing != "Duck":
			_play("Duck", 0.12)
		# Hold the crouched moment of the Duck animation.
		if _anim.current_animation_position > DUCK_HOLD:
			_anim.seek(DUCK_HOLD, true)
		_anim.speed_scale = 1.0
	elif speed > 0.6:
		_play("Run_Gun" if fighting else "Run")
		_anim.speed_scale = clampf(speed / 4.2, 0.5, 1.4)
	else:
		_play("Idle_Shoot" if fighting else "Idle")
		_anim.speed_scale = 1.0
	# Turn towards the aim (the animations hold the gun forward).
	_root.rotation.y = PI + aim_yaw
	_update_muzzle()


## Poses a human player's body (LAN), from its replicated or simulated state:
## {aim_yaw (relative to the body), pitch, crouch, speed, on_floor, aiming,
##  weapon_id, reloading, switching}. Adds jumping and landing to pose(), shows the
## current gun (hidden while switching, lowered while reloading) and bends the
## torso and neck with the look pitch.
func pose_net(delta: float, st: Dictionary) -> void:
	if _dead:
		return
	set_weapon(String(st.get("weapon_id", "rifle")))
	var on_floor: bool = st.get("on_floor", true)
	if on_floor and not _was_on_floor:
		_land_left = 0.25
	_was_on_floor = on_floor
	_land_left = maxf(_land_left - delta, 0.0)
	var speed: float = st.get("speed", 0.0)
	var aiming: bool = st.get("aiming", false) and not st.get("reloading", false)
	if not on_floor:
		_play("Jump_Idle", 0.12)
		_anim.speed_scale = 1.0
	elif _land_left > 0.0 and speed < 3.0:
		_play("Jump_Land", 0.08)
		_anim.speed_scale = 1.0
	else:
		pose(delta, float(st.get("aim_yaw", 0.0)), 0.0, float(st.get("crouch", 0.0)), speed, aiming)
	_root.rotation.y = PI + float(st.get("aim_yaw", 0.0))
	if _gun != null:
		_gun.visible = not st.get("switching", false)
	_bend(float(st.get("pitch", 0.0)) + (-0.35 if st.get("reloading", false) else 0.0))
	_update_muzzle()


## The current animation's name (tests).
func playing() -> String:
	return _playing


func _bend(pitch: float) -> void:
	if _look == null:
		_skeleton = _root.find_children("*", "Skeleton3D", true, false)[0] if not _root.find_children("*", "Skeleton3D", true, false).is_empty() else null
		if _skeleton == null:
			return
		_look = LookBend.new()
		_skeleton.add_child(_look)
	_look.pitch = clampf(pitch, -1.2, 1.2)


## Bends the torso and neck after the animation has posed them, to show where the
## soldier looks (up is positive).
class LookBend extends SkeletonModifier3D:
	var pitch := 0.0

	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null or absf(pitch) < 0.001:
			return
		for bone in [["Torso", 0.55], ["Neck", 0.45]]:
			var i := sk.find_bone(bone[0])
			if i >= 0:
				var q := sk.get_bone_pose_rotation(i)
				sk.set_bone_pose_rotation(i, q * Quaternion(Vector3.RIGHT, -pitch * float(bone[1])))


## The gun's tip: the corner of its bounds furthest along the aim.
func _update_muzzle() -> void:
	if _gun_tip == null or not _gun_tip.is_inside_tree():
		return
	muzzle.global_position = _gun_tip.global_position


## A flinch when hit (doesn't interrupt crouching or dying).
func hit_react() -> void:
	if _dead or _playing == "Duck":
		return
	_hit_left = 0.3


func fall(_delta: float) -> void:
	if _dead:
		return
	_dead = true
	_anim.speed_scale = 1.0
	_playing = "Death"
	_anim.play(ANIM + "Death", 0.1)


func reset() -> void:
	_dead = false
	_playing = ""
	_play("Idle", 0.0)
