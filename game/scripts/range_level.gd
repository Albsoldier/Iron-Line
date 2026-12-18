## The training ground: a shooting range with pop-up targets from 10 to 100 m,
## and behind the firing line a movement course (crates to jump on, a crawl tunnel,
## a ramp to a platform, containers and sandbags for cover). Greybox for now:
## simple shapes with a 1 m grid, so distances are easy to read.
##
## Layout (metres; the player faces -Z from the spawn):
##   z = 0          firing-line counter
##   z = -10..-100  target lanes, berm at z = -112
##   z = 4..46      movement course
##   x = -20..20    boundary walls
extends Node3D

const TargetScript := preload("res://scripts/target.gd")
const LevelKit := preload("res://scripts/level_kit.gd")

var spawn_point := Vector3(0, 0, 6)
var spawn_yaw := 0.0
## A clear stretch for tests: 12 m of open floor in front of it (towards -Z).
var test_spot := Vector3(0, 0, 42)
## The foot of the stairs to the lookout platform (2 m up), climbing towards +x.
var stairs_bottom := Vector3(6.0, 0, 24)
## Inside the crawl tunnel (roof 1.3 m high).
var tunnel_entry := Vector3(-8, 0, 18)
var tunnel_inside_z := 13.0

var targets: Array = []



func _ready() -> void:
	_ground()
	_walls()
	_firing_line()
	_targets()
	_course()


func _ground() -> void:
	var size := Vector3(80, 1, 200)
	_block(size, Vector3(0, -0.5, -40), _grid_mat())


func _walls() -> void:
	var concrete := _mat("concrete")
	_block(Vector3(0.6, 3.0, 162), Vector3(-20.3, 1.5, -34), concrete)
	_block(Vector3(0.6, 3.0, 162), Vector3(20.3, 1.5, -34), concrete)
	_block(Vector3(41.2, 3.0, 0.6), Vector3(0, 1.5, 47.3), concrete)
	# Berm behind the targets: a sloped earth bank, then a high wall.
	_block(Vector3(41.2, 6.0, 4.0), Vector3(0, 3.0, -114), _mat("earth"))
	_block(Vector3(40, 3.0, 6.0), Vector3(0, 0.6, -110), _mat("earth"), Vector3(0.5, 0, 0))


func _firing_line() -> void:
	var wood := _mat("wood")
	_block(Vector3(20, 1.0, 0.4), Vector3(0, 0.5, 0), _mat("concrete"))
	_block(Vector3(20, 0.06, 0.7), Vector3(0, 1.03, -0.05), wood)
	# Lane dividers at the firing line
	for x in [-7.5, -2.5, 2.5, 7.5]:
		_block(Vector3(0.1, 1.6, 0.9), Vector3(x, 1.8, -0.1), wood)
	# Overhead cover
	_block(Vector3(20, 0.2, 3.0), Vector3(0, 3.4, 0.8), _mat("metal"))
	for x in [-9.9, 9.9]:
		_block(Vector3(0.2, 2.4, 0.2), Vector3(x, 2.2, 2.0), _mat("metal"))


func _targets() -> void:
	# [x, distance, side-to-side span, speed]
	var layout := [
		[0.0, 10.0, 0.0, 0.0], [-5.0, 10.0, 0.0, 0.0], [5.0, 10.0, 0.0, 0.0],
		[-5.0, 25.0, 0.0, 0.0], [5.0, 25.0, 0.0, 0.0],
		[0.0, 20.0, 7.0, 2.5],
		[-6.0, 50.0, 0.0, 0.0], [0.0, 50.0, 0.0, 0.0], [6.0, 50.0, 0.0, 0.0],
		[0.0, 40.0, 9.0, 4.5],
		[-4.0, 75.0, 0.0, 0.0], [4.0, 75.0, 0.0, 0.0],
		[0.0, 100.0, 0.0, 0.0],
	]
	for t in layout:
		var target := TargetScript.new()
		target.position = Vector3(t[0], 0, -t[1])
		target.move_span = t[2]
		target.move_speed = t[3]
		add_child(target)
		targets.append(target)
	for d in [10, 25, 50, 75, 100]:
		_sign("%d m" % d, Vector3(-11, 0.02, -d), true)
		_block(Vector3(18, 0.02, 0.12), Vector3(0, 0.01, -d), _mat("paint"))


func _course() -> void:
	var crate := _mat("crate")
	# Crates to jump on: 0.8 m, then 1 m, then a 2 m stack.
	_block(Vector3(0.8, 0.8, 0.8), Vector3(6.5, 0.4, 10), crate)
	_block(Vector3(1.0, 1.0, 1.0), Vector3(7.8, 0.5, 10.6), crate)
	_block(Vector3(1.0, 1.0, 1.0), Vector3(9.0, 0.5, 11.2), crate)
	_block(Vector3(1.0, 1.0, 1.0), Vector3(9.0, 1.5, 11.2), crate)
	_sign("JUMP", Vector3(6.5, 1.6, 8.6), false)

	# Crawl tunnel: crouch to get through (roof underside at 1.3 m).
	var concrete := _mat("concrete")
	_block(Vector3(0.3, 1.3, 6.0), Vector3(-9.2, 0.65, 13), concrete)
	_block(Vector3(0.3, 1.3, 6.0), Vector3(-6.8, 0.65, 13), concrete)
	_block(Vector3(2.7, 0.3, 6.0), Vector3(-8.0, 1.45, 13), concrete)
	_sign("CROUCH", Vector3(-8, 2.0, 16.2), false)

	# Ramp up to a lookout platform 2 m high.
	_block(Vector3(5, 2, 5), Vector3(12, 1, 24), concrete)
	var ramp_len := sqrt(25.0 + 4.0)
	_block(Vector3(3, 0.2, ramp_len), Vector3(12, 0.9, 29), concrete, Vector3(atan(2.0 / 5.0), 0, 0))
	_block(Vector3(5, 1.0, 0.2), Vector3(12, 2.5, 21.6), _mat("metal"))
	# ...and stairs up its other side.
	LevelKit.stairs(self, Vector3(6.7, 0, 24), Vector3.RIGHT, 7, 0.25, 0.4, 3.0, concrete)
	_sign("STAIRS", Vector3(5.6, 1.6, 24), false)

	# Containers and sandbags for cover practice.
	_block(Vector3(2.4, 2.6, 6.0), Vector3(-12, 1.3, 26), _mat("container_green"))
	_block(Vector3(6.0, 2.6, 2.4), Vector3(-14, 1.3, 36), _mat("container_red"))
	_block(Vector3(2.4, 2.6, 6.0), Vector3(15, 1.3, 38), _mat("container_blue"))
	var bags := _mat("sandbag")
	_block(Vector3(3.0, 0.9, 0.6), Vector3(4, 0.45, 18), bags)
	_block(Vector3(3.0, 0.9, 0.6), Vector3(-6.5, 0.45, 36), bags)
	_block(Vector3(0.6, 0.9, 3.0), Vector3(7, 0.45, 32), bags)


func _block(size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO) -> StaticBody3D:
	return LevelKit.block(self, size, pos, material, rot)


func _sign(text: String, pos: Vector3, flat: bool) -> void:
	LevelKit.make_sign(self, text, pos, flat)


func _mat(kind: String) -> StandardMaterial3D:
	return LevelKit.mat(kind)


func _grid_mat() -> ShaderMaterial:
	return LevelKit.grid_mat()
