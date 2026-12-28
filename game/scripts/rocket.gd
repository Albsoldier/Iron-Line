## A rocket: flies straight, leaving a smoke trail, and explodes on the first thing
## it touches (the world or a hitbox), or after 5 seconds.
## Made by Explosives.fire_rocket().
extends Node3D

## Loaded when needed: explosives.gd preloads this script.
const EXPLOSIVES_PATH := "res://scripts/explosives.gd"

const LIFETIME := 5.0

var shooter
var velocity := Vector3.ZERO
var radius := 5.0
var damage := 125.0
var exclude: Array = []
var exploded := false
## A LAN client's copy: it only shows the flight; the host's rocket explodes.
var visual_only := false
var _age := 0.0


func _ready() -> void:
	var body := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.035
	mesh.bottom_radius = 0.045
	mesh.height = 0.5
	mesh.radial_segments = 8
	body.mesh = mesh
	body.rotation.x = PI * 0.5
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.33, 0.22)
	body.material_override = m
	add_child(body)
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.07
	fm.height = 0.14
	flame.mesh = fm
	flame.position.z = 0.3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.7, 0.3)
	flame.material_override = mat
	add_child(flame)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.omni_range = 5.0
	light.light_energy = 1.5
	light.position.z = 0.35
	add_child(light)
	var smoke := CPUParticles3D.new()
	smoke.amount = 40
	smoke.lifetime = 0.9
	smoke.local_coords = false
	smoke.direction = Vector3(0, 0, 1)
	smoke.spread = 12.0
	smoke.initial_velocity_min = 0.5
	smoke.initial_velocity_max = 1.5
	smoke.gravity = Vector3(0, 0.6, 0)
	smoke.scale_amount_min = 1.0
	smoke.scale_amount_max = 2.5
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	smoke.mesh = quad
	var sm := StandardMaterial3D.new()
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.75, 0.74, 0.72, 0.45)
	smoke.material_override = sm
	smoke.position.z = 0.35
	add_child(smoke)


func _physics_process(delta: float) -> void:
	if exploded:
		return
	_age += delta
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4, exclude)
	q.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_explode(hit.position - velocity.normalized() * 0.15)
		return
	global_position = to
	if _age > LIFETIME:
		_explode(global_position)


func _explode(at: Vector3) -> void:
	exploded = true
	if visual_only:
		global_position = at
		visible = false  # the host's explosion arrives as an event
		return
	load(EXPLOSIVES_PATH).explode(get_parent(), at, radius, damage, shooter, 0.6, "launcher")
	queue_free()
