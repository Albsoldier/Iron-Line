## Explosions, and the two things that make them: frag grenades and rockets.
## Static helpers: Explosives.explode(), throw_grenade(), fire_rocket().
##
## A blast hurts every hitbox within its radius that it can reach in a straight line
## (walls and cover protect), less the further away. It never hurts the thrower's
## teammates, and hurts the thrower themselves by `self_mult`.
extends RefCounted

const GrenadeScript := preload("res://scripts/grenade.gd")
const RocketScript := preload("res://scripts/rocket.gd")
const Effects := preload("res://scripts/effects.gd")
const Sfx := preload("res://scripts/sfx.gd")

const NOISE_RADIUS := 90.0


## Damages everything in reach of a blast at `pos`. Returns how many it hurt.
static func explode(parent: Node, pos: Vector3, radius: float, damage: float, attacker, self_mult := 0.6) -> int:
	if parent == null or not parent.is_inside_tree():
		return 0
	var world := (parent as Node3D).get_world_3d() if parent is Node3D else parent.get_viewport().world_3d
	var space := world.direct_space_state
	Effects.explosion(parent, pos, radius)
	Sfx.play_3d(parent, "explosion", pos, 4.0, 0.08)

	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, pos)
	q.collision_mask = 4  # hitboxes
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hurt := {}
	for hit in space.intersect_shape(q, 64):
		var receiver := _receiver(hit.collider)
		if receiver == null or hurt.has(receiver):
			continue
		var point: Vector3 = receiver.chest_position() if receiver.has_method("chest_position") else (hit.collider as Node3D).global_position
		var d := pos.distance_to(point)
		if d > radius:
			continue
		# Walls and cover block the blast.
		var from := pos + Vector3(0, 0.25, 0)
		var ray := PhysicsRayQueryParameters3D.create(from, point, 1)
		if not space.intersect_ray(ray).is_empty():
			continue
		var amount := damage * (1.0 - d / radius)
		if attacker != null and is_instance_valid(attacker) and "team" in receiver and "team" in attacker:
			if receiver == attacker:
				amount *= self_mult
			elif receiver.team == attacker.team:
				continue  # no friendly fire
		var whole := int(round(amount))
		if whole <= 0:
			continue
		hurt[receiver] = true
		receiver.take_damage(whole, "blast", pos, attacker if attacker != null and is_instance_valid(attacker) else null)

	# Everyone nearby feels it; bots hear it from far away.
	var tree := parent.get_tree()
	for p in tree.get_nodes_in_group("player"):
		var d: float = p.global_position.distance_to(pos)
		if d < radius * 3.0:
			p.add_shake(clampf(1.0 - d / (radius * 3.0), 0.0, 1.0))
	var match_node := tree.get_first_node_in_group("skirmish")
	if match_node != null and attacker != null and is_instance_valid(attacker) and "team" in attacker:
		match_node.noise(pos, NOISE_RADIUS, attacker)
	return hurt.size()


static func _receiver(collider: Object) -> Node:
	var node := collider as Node
	while node != null:
		if node.has_method("take_damage"):
			return node
		node = node.get_parent()
	return null


## Throws a live grenade. `velocity` in metres per second.
static func throw_grenade(parent: Node, from: Vector3, velocity: Vector3, thrower, stats: Dictionary) -> Node3D:
	var g := GrenadeScript.new()
	g.thrower = thrower
	g.fuse = float(stats.fuse)
	g.radius = float(stats.blast_radius)
	g.damage = float(stats.damage)
	g.self_mult = float(stats.self_mult)
	parent.add_child(g)
	g.global_position = from
	g.linear_velocity = velocity
	g.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	Sfx.play_3d(parent, "throw", from, -6.0)
	return g


## Fires a rocket from `from` along `dir`. `exclude` are RIDs it passes through
## (the shooter's own body and hitboxes).
static func fire_rocket(parent: Node, from: Vector3, dir: Vector3, shooter, stats: Dictionary, exclude: Array) -> Node3D:
	var r := RocketScript.new()
	r.shooter = shooter
	r.velocity = dir.normalized() * float(stats.projectile_speed)
	r.radius = float(stats.blast_radius)
	r.damage = float(stats.damage)
	r.exclude = exclude
	parent.add_child(r)
	r.global_position = from
	r.look_at(from + dir, Vector3.UP if absf(dir.normalized().y) < 0.99 else Vector3.RIGHT)
	return r


## The launch velocity that lobs something from `from` to land at `to`, leaving at
## `angle_deg` above the horizontal. Zero if it can't reach.
static func lob_velocity(from: Vector3, to: Vector3, angle_deg: float, gravity := 9.8) -> Vector3:
	var flat := Vector3(to.x - from.x, 0, to.z - from.z)
	var d := flat.length()
	if d < 0.5:
		return Vector3.ZERO
	var h := to.y - from.y
	var a := deg_to_rad(angle_deg)
	var denom := 2.0 * cos(a) * cos(a) * (d * tan(a) - h)
	if denom <= 0.0:
		return Vector3.ZERO
	var speed := sqrt(gravity * d * d / denom)
	return flat.normalized() * speed * cos(a) + Vector3.UP * speed * sin(a)
