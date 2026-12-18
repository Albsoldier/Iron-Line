## A soldier's body, built from simple shapes until real models arrive: legs that
## swing when walking, an upper body that turns and tilts with the aim and lowers
## when crouching, a helmet and a rifle. Falls over when killed.
extends Node3D

const UNIFORMS := {
	0: {"cloth": Color(0.3, 0.35, 0.24), "vest": Color(0.2, 0.23, 0.16)},   # woodland (the player's team)
	1: {"cloth": Color(0.56, 0.49, 0.36), "vest": Color(0.37, 0.33, 0.24)},  # desert (opposing team)
}

var upper: Node3D       # torso, head, arms and rifle; turns with the aim
var muzzle: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _arms: Node3D
var _walk := 0.0
var _dead := 0.0


func build(team: int) -> void:
	var uniform: Dictionary = UNIFORMS.get(team, UNIFORMS[1])
	var cloth := _mat(uniform.cloth, 0.95)
	var vest := _mat(uniform.vest, 0.9)
	var skin := _mat(Color(0.6, 0.46, 0.36), 0.8)
	var boots := _mat(Color(0.12, 0.11, 0.1), 0.8)
	var gun := _mat(Color(0.1, 0.1, 0.11), 0.6)

	_leg_l = _pivot(self, Vector3(-0.11, 0.92, 0))
	_leg_r = _pivot(self, Vector3(0.11, 0.92, 0))
	for leg in [_leg_l, _leg_r]:
		_box(leg, Vector3(0.16, 0.82, 0.18), Vector3(0, -0.41, 0), cloth)
		_box(leg, Vector3(0.17, 0.12, 0.28), Vector3(0, -0.86, -0.04), boots)

	upper = _pivot(self, Vector3(0, 0.92, 0))
	_box(upper, Vector3(0.38, 0.2, 0.22), Vector3(0, 0.08, 0), cloth)        # hips
	_box(upper, Vector3(0.42, 0.42, 0.24), Vector3(0, 0.36, 0), cloth)       # chest
	_box(upper, Vector3(0.46, 0.36, 0.3), Vector3(0, 0.38, 0), vest)         # plate carrier
	_box(upper, Vector3(0.12, 0.1, 0.12), Vector3(0, 0.62, 0), skin)         # neck
	_box(upper, Vector3(0.21, 0.23, 0.23), Vector3(0, 0.76, 0), skin)        # head
	_box(upper, Vector3(0.27, 0.13, 0.29), Vector3(0, 0.87, 0.01), vest)     # helmet
	_box(upper, Vector3(0.22, 0.05, 0.05), Vector3(0, 0.77, -0.12), _mat(Color(0.08, 0.08, 0.08), 0.4))  # eye protection

	_arms = _pivot(upper, Vector3(0, 0.48, 0))
	_box(_arms, Vector3(0.11, 0.11, 0.42), Vector3(0.2, -0.04, -0.18), cloth, Vector3(0, 0.25, 0))   # right arm
	_box(_arms, Vector3(0.11, 0.11, 0.48), Vector3(-0.12, -0.04, -0.26), cloth, Vector3(0, -0.45, 0))  # left arm
	_box(_arms, Vector3(0.06, 0.09, 0.62), Vector3(0.08, 0.0, -0.42), gun)   # rifle
	_box(_arms, Vector3(0.04, 0.12, 0.06), Vector3(0.08, -0.09, -0.4), gun, Vector3(0.25, 0, 0))  # magazine
	muzzle = Node3D.new()
	muzzle.position = Vector3(0.08, 0.0, -0.76)
	_arms.add_child(muzzle)


## Poses the body. aim_yaw is relative to the body; crouch and speed blend the legs.
func pose(delta: float, aim_yaw: float, aim_pitch: float, crouch: float, speed: float) -> void:
	if _dead > 0.0:
		return
	_walk += delta * speed * 2.4
	var swing := sin(_walk) * clampf(speed / 4.5, 0.0, 1.0) * 0.6
	# Crouching folds the legs down (shorter), and leans the upper body forward.
	_leg_l.rotation.x = swing * (1.0 - crouch)
	_leg_r.rotation.x = -swing * (1.0 - crouch)
	_leg_l.scale.y = 1.0 - crouch * 0.46
	_leg_r.scale.y = 1.0 - crouch * 0.46
	upper.position.y = 0.92 - crouch * 0.42
	upper.rotation.y = aim_yaw
	_arms.rotation.x = aim_pitch
	upper.rotation.x = -crouch * 0.2


func fall(delta: float) -> void:
	_dead = minf(_dead + delta * 2.2, 1.0)
	rotation.x = -1.45 * ease(_dead, 0.4)
	position.y = -0.1 * _dead


func reset() -> void:
	_dead = 0.0
	rotation = Vector3.ZERO
	position = Vector3.ZERO


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)


static var _mats := {}

static func _mat(color: Color, roughness: float) -> StandardMaterial3D:
	var key := color.to_html() + str(roughness)
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = roughness
		_mats[key] = m
	return _mats[key]
