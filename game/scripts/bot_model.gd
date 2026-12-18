## A soldier's body: Quaternius's animated toon soldier (models/characters/soldier.glb,
## CC0). Shows only the gun the soldier carries, colours the uniform by team, and
## picks the animation from what the soldier is doing: idle, aiming, running,
## crouching (Duck, held), or dying. The muzzle follows the visible gun.
extends Node3D

const SOLDIER := preload("res://models/characters/soldier.glb")

## Our weapon ids -> the soldier model's own gun meshes.
const GUN_MESHES := {
	"rifle": "AK", "smg": "SMG", "shotgun": "Shotgun", "sniper": "Sniper",
	"pistol": "Pistol", "launcher": "RocketLauncher",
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
var _gun: MeshInstance3D
var _playing := ""
var _dead := false
var _hit_left := 0.0

static var _mats := {}


func build(team: int, weapon_id := "rifle") -> void:
	_root = SOLDIER.instantiate()
	_root.rotation.y = PI  # the model faces +Z; soldiers here face -Z
	_root.scale = Vector3.ONE * SCALE
	add_child(_root)
	_anim = _root.find_child("AnimationPlayer", true, false)
	for loop_name in ["Idle", "Idle_Shoot", "Run", "Run_Gun"]:
		var a := _anim.get_animation(ANIM + loop_name)
		if a != null:
			a.loop_mode = Animation.LOOP_LINEAR

	var gun_name: String = GUN_MESHES.get(weapon_id, "AK")
	var uniform: Dictionary = UNIFORMS.get(team, UNIFORMS[1])
	for mi: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name) in ALL_GUNS:
			mi.visible = String(mi.name) == gun_name
			if mi.visible:
				_gun = mi
			continue
		_tint(mi, uniform)
	for mi: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	muzzle = Node3D.new()
	muzzle.name = "Muzzle"
	add_child(muzzle)
	muzzle.position = Vector3(0.1, 1.25, -0.8)
	_play("Idle")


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


## The gun's tip: the corner of its bounds furthest along the aim.
func _update_muzzle() -> void:
	if _gun == null or not _gun.is_inside_tree():
		return
	var forward := (global_basis * Vector3.FORWARD).rotated(Vector3.UP, _root.rotation.y - PI).normalized()
	var aabb := _gun.get_aabb()
	var xf := _gun.global_transform
	var best := xf * aabb.get_center()
	var best_d := -INF
	for i in 8:
		var p := xf * aabb.get_endpoint(i)
		var d := p.dot(forward)
		if d > best_d:
			best_d = d
			best = p
	muzzle.global_position = best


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
