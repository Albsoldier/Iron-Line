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
## A LAN client's copy: it only shows the throw; the host's grenade explodes.
var visual_only := false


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

	# Quaternius's grenade (CC0), 12 cm tall.
	var model: Node3D = load("res://models/props/grenade.glb").instantiate()
	model.scale = Vector3.ONE * 0.5
	model.position.y = -0.06
	add_child(model)


func _physics_process(delta: float) -> void:
	fuse -= delta
	if fuse <= 0.0 and not exploded:
		exploded = true
		if visual_only:
			return  # the host's explosion arrives as an event; net_combat.gd removes this
		load(EXPLOSIVES_PATH).explode(get_parent(), global_position, radius, damage, thrower, self_mult, "grenade")
		queue_free()
