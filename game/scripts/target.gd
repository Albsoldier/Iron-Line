## A pop-up range target shaped like a soldier: head, body and legs are separate
## hitboxes (zones "head", "body", "limb"). It falls back when its health runs out
## and pops up again after a moment. It can slide from side to side.
extends Node3D

const POP_UP_DELAY := 2.5
const FALL_ANGLE := -1.45

signal knocked_down

var max_health := 100
var health := 100
## Side-to-side travel: half the distance in metres, and speed in metres per second.
var move_span := 0.0
var move_speed := 0.0

var _hinge: Node3D
var _parts: Array[StaticBody3D] = []
var _mat: StandardMaterial3D
var _down_left := 0.0
var _flash := 0.0
var _base_x := 0.0
var _travel := 0.0
var _dir := 1.0

const BASE_COLOR := Color(0.36, 0.39, 0.26)
const HIT_COLOR := Color(0.9, 0.35, 0.2)


func _ready() -> void:
	_base_x = position.x
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = BASE_COLOR
	_mat.roughness = 0.9
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.25, 0.25, 0.27)
	metal.metallic = 0.5
	# Stand and hinge
	var base := MeshInstance3D.new()
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(0.7, 0.12, 0.4)
	base.mesh = base_mesh
	base.material_override = metal
	base.position.y = 0.06
	add_child(base)
	_hinge = Node3D.new()
	_hinge.position.y = 0.12
	add_child(_hinge)
	_part("limb", Vector3(0.42, 0.78, 0.05), Vector3(0, 0.39, 0))
	_part("body", Vector3(0.52, 0.66, 0.06), Vector3(0, 1.11, 0))
	_part("head", Vector3(0.22, 0.25, 0.06), Vector3(0, 1.58, 0))


func _part(zone: String, size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	body.position = pos
	body.set_meta("zone", zone)
	body.set_meta("surface", "target")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = _mat
	body.add_child(mesh)
	_hinge.add_child(body)
	_parts.append(body)


func is_down() -> bool:
	return health <= 0


## Damage from the gameplay authority (game_authority.gd), which finds targets by
## this method. Returns true when this hit knocked the target down.
func auth_take_damage(amount: int, _zone: String, _from: Vector3, _attacker: Node) -> bool:
	if health <= 0:
		return false
	health = maxi(health - amount, 0)
	_flash = 1.0
	if health == 0:
		_down_left = POP_UP_DELAY
		for p in _parts:
			p.collision_layer = 0
		knocked_down.emit()
		return true
	return false


func _physics_process(delta: float) -> void:
	if move_span > 0.0 and health > 0:
		_travel += _dir * move_speed * delta
		if absf(_travel) > move_span:
			_travel = clampf(_travel, -move_span, move_span)
			_dir = -_dir
		position.x = _base_x + _travel
	if health <= 0:
		_down_left -= delta
		if _down_left <= 0.0:
			health = max_health
			for p in _parts:
				p.collision_layer = 4


func _process(delta: float) -> void:
	var target_angle := FALL_ANGLE if health <= 0 else 0.0
	_hinge.rotation.x = move_toward(_hinge.rotation.x, target_angle, delta * 6.0)
	_flash = move_toward(_flash, 0.0, delta * 6.0)
	_mat.albedo_color = BASE_COLOR.lerp(HIT_COLOR, _flash)
