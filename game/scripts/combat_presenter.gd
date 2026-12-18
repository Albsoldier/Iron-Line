## Shows what the gameplay authority decided: bullet impacts, explosions (effect,
## sound and view shake), and other soldiers' shots (tracer, muzzle flash, sound).
## It changes no gameplay state. In single player it listens to the local authority;
## a LAN client will drive the same functions from the host's events.
extends Node

const Effects := preload("res://scripts/effects.gd")
const Sfx := preload("res://scripts/sfx.gd")

## Where effects are added (the level, so they go away with it).
var fx_parent: Node


func bind(authority: Node, parent: Node) -> void:
	fx_parent = parent
	authority.impact.connect(show_impact)
	authority.exploded.connect(func(pos: Vector3, radius: float, _attacker: Node) -> void: show_explosion(pos, radius))
	authority.shot_fired.connect(show_shot)


func show_impact(pos: Vector3, normal: Vector3, surface: String) -> void:
	Effects.impact(fx_parent, pos, normal, surface)


func show_explosion(pos: Vector3, radius: float) -> void:
	if fx_parent == null or not fx_parent.is_inside_tree():
		return
	Effects.explosion(fx_parent, pos, radius)
	Sfx.play_3d(fx_parent, "explosion", pos, 4.0, 0.08)
	# Everyone nearby feels it.
	for p in fx_parent.get_tree().get_nodes_in_group("player"):
		var d: float = p.global_position.distance_to(pos)
		if d < radius * 3.0:
			p.add_shake(clampf(1.0 - d / (radius * 3.0), 0.0, 1.0))


## A soldier seen from outside (a bot) shows its own shot; the first-person weapon
## shows the player's.
func show_shot(shooter: Node, _origin: Vector3, ends: Array, _hits: Array) -> void:
	if is_instance_valid(shooter) and shooter.has_method("present_shot"):
		shooter.present_shot(ends)
