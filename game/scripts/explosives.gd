## Explosions, and the two things that make them: frag grenades and rockets.
## Static helpers: Explosives.explode(), throw_grenade(), fire_rocket(), lob_velocity().
##
## The damage rules of a blast are in game_authority.gd explode(); the effects are
## played by combat_presenter.gd. Grenades and rockets are spawned by the authority.
extends RefCounted

const GrenadeScript := preload("res://scripts/grenade.gd")
const RocketScript := preload("res://scripts/rocket.gd")
const Sfx := preload("res://scripts/sfx.gd")

## How far away bots hear an explosion.
const NOISE_RADIUS := 90.0

## A blast at `pos`, carried out by the gameplay authority (game_authority.gd
## explode()): damage, then the effects. Returns how many it hurt; 0 if `parent`
## isn't in a running game.
## `source`: what caused it, for progression (Phase 19): "launcher" (a rocket) or
## "grenade".
static func explode(parent: Node, pos: Vector3, radius: float, damage: float, attacker, self_mult := 0.6, source := "") -> int:
	if parent == null or not parent.is_inside_tree():
		return 0
	# Found by group, not preloaded: game_authority.gd preloads this script.
	var authority := parent.get_tree().get_first_node_in_group("game_authority")
	if authority == null:
		return 0
	return authority.explode(pos, radius, damage, attacker, self_mult, source)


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
