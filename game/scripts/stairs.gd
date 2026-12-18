## Stepping up stairs and kerbs for CharacterBody3D soldiers (the player and bots).
## move_and_slide() alone treats a step as a wall. Call step_up() just before
## move_and_slide(): if the way ahead is blocked by something no higher than
## MAX_STEP, with room above it, the body is lifted onto it.
extends RefCounted

const MAX_STEP := 0.42


static func step_up(body: CharacterBody3D, delta: float, max_step := MAX_STEP) -> void:
	if not body.is_on_floor():
		return
	var motion := Vector3(body.velocity.x, 0.0, body.velocity.z) * delta
	if motion.length() < 0.0005:
		return
	# Look a little further ahead than one frame, so the capsule's round bottom
	# reaches over the edge.
	var ahead := motion + motion.normalized() * 0.12
	var xf := body.global_transform
	var blocked := KinematicCollision3D.new()
	if not body.test_move(xf, ahead, blocked):
		return  # nothing in the way
	if blocked.get_normal().y > 0.7:
		return  # a slope it can walk up anyway
	var up := Vector3(0.0, max_step, 0.0)
	if body.test_move(xf, up):
		return  # no room above
	var raised := xf.translated(up)
	if body.test_move(raised, ahead):
		return  # still blocked when raised: a wall, not a step
	var down := KinematicCollision3D.new()
	if not body.test_move(raised.translated(ahead), -up - Vector3(0.0, 0.05, 0.0), down):
		return  # nothing to stand on
	if down.get_normal().y < 0.2:
		return
	var rise := max_step + down.get_travel().y
	if rise > 0.02:
		body.global_position.y += rise
