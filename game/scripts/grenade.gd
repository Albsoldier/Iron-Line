## A live frag grenade: bounces off the world, explodes when its fuse runs out.
## Made by Explosives.throw_grenade().
extends RigidBody3D

## Loaded when needed: explosives.gd preloads this script.
const EXPLOSIVES_PATH := "res://scripts/explosives.gd"

var thrower
var fuse := 2.6
var radius := 6.5
var damage := 115.0
var self_mult := 0.6
var exploded := false


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1  # bounces off the world, passes soldiers
	mass = 0.4
	continuous_cd = true
	linear_damp = 0.0  # no drag in the air, so a throw lands where it was aimed
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 1.5
	var mat := PhysicsMaterial.new()
	mat.bounce = 0.3
	mat.friction = 0.8
	physics_material_override = mat
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.06
	shape.shape = sphere
	add_child(shape)

	var body := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.055
	mesh.height = 0.12
	mesh.radial_segments = 10
	mesh.rings = 5
	body.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.26, 0.3, 0.2)
	m.roughness = 0.7
	body.material_override = m
	add_child(body)
	var lever := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.015, 0.05, 0.03)
	lever.mesh = box
	lever.position = Vector3(0.03, 0.05, 0)
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.5, 0.5, 0.5)
	lm.metallic = 0.6
	lever.material_override = lm
	add_child(lever)


func _physics_process(delta: float) -> void:
	fuse -= delta
	if fuse <= 0.0 and not exploded:
		exploded = true
		load(EXPLOSIVES_PATH).explode(get_parent(), global_position, radius, damage, thrower, self_mult)
		queue_free()
