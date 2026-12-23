## The bot arena "Compound": a 60 x 60 m walled yard. A roofless central building
## with four doorways, shipping containers, sandbag lines (half cover), concrete
## barriers, and two raised platforms with ramps. Team 0 spawns in the south,
## team 1 in the north.
##
## The navigation mesh, cover points and occluders come from battle_level.gd.
extends "res://scripts/battle_level.gd"


func _init() -> void:
	map_id = "compound"
	team_spawns = [
		[Vector3(-15, 0, 25), Vector3(-6, 0, 26), Vector3(0, 0, 25), Vector3(6, 0, 26), Vector3(15, 0, 25), Vector3(-24, 0, 14), Vector3(24, 0, 14)],
		[Vector3(-15, 0, -25), Vector3(-6, 0, -26), Vector3(0, 0, -25), Vector3(6, 0, -26), Vector3(15, 0, -25), Vector3(-24, 0, -14), Vector3(24, 0, -14)],
	]
	spawn_point = Vector3(0, 0, 25)
	indoor_boxes = [AABB(Vector3(-4.85, 0.0, -4.85), Vector3(9.7, 3.2, 9.7))]  # the central building
	hum_points = [Vector3(-10.0, 0.6, -21.0)]  # the generator
	# Domination (Phase 13): the west yard, the central building, the east yard.
	zones = {"A": Vector3(-17.5, 0, 2), "B": Vector3(0, 0, 0), "C": Vector3(17.5, 0, -2)}
	test_points = {
		"open_a": Vector3(-3, 0, 22),        # open ground in the south
		"open_b": Vector3(-3, 0, 10),        # 12 m north of open_a, nothing between
		"inside": Vector3(3, 0, 0),          # inside the central building
		"outside_wall": Vector3(3, 0, -8),   # north of the building's north wall, not in line with the doorway
		"stairs_bottom": Vector3(-24, 0, -5.6),  # the foot of the west platform's stairs
		"stairs_top": Vector3(-24, 2, 3),        # on the west platform
	}


func _add_pickups() -> void:
	launcher_pickup = Pickup.new()
	launcher_pickup.name = "LauncherPickup"
	launcher_pickup.weapon_id = "launcher"
	launcher_pickup.position = Vector3(0, 0, 0)
	add_child(launcher_pickup)


## Phase 9: the visual-only dressing for the current graphics settings.
func _dress(pending: bool) -> void:
	EnvironmentKit.dress_compound(self, blocker_boxes(), all_spawns(), pending)


func _build() -> void:
	var g := nav_region
	LevelKit.block(g, Vector3(70, 1, 70), Vector3(0, -0.5, 0), LevelKit.mat("ground"))
	var wall := LevelKit.mat("concrete_dark")
	for side in [-1.0, 1.0]:
		block(Vector3(0.6, 4.0, 61.2), Vector3(side * (HALF + 0.3), 2.0, 0), wall, Vector3.ZERO, true)
		block(Vector3(61.2, 4.0, 0.6), Vector3(0, 2.0, side * (HALF + 0.3)), wall, Vector3.ZERO, true)

	# Central building: 10 x 10 m, walls 3.2 m high, a 2 m doorway in each side.
	var concrete := LevelKit.mat("concrete")
	for side in [-1.0, 1.0]:
		for half in [-1.0, 1.0]:
			cover(Vector3(4.0, 3.2, 0.3), Vector3(half * 3.0, 1.6, side * 5.0), concrete, true)  # north and south walls
			cover(Vector3(0.3, 3.2, 4.0), Vector3(side * 5.0, 1.6, half * 3.0), concrete, true)  # east and west walls
	cover(Vector3(2.0, 1.0, 1.0), Vector3(-2.5, 0.5, -2.5), LevelKit.mat("crate"))
	cover(Vector3(1.0, 1.0, 1.0), Vector3(2.8, 0.5, 2.6), LevelKit.mat("crate"))

	# Shipping containers
	cover(Vector3(2.4, 2.6, 6.0), Vector3(-14, 1.3, -8), LevelKit.mat("container_green"), true)
	cover(Vector3(2.4, 2.6, 6.0), Vector3(14, 1.3, 8), LevelKit.mat("container_red"), true)
	cover(Vector3(6.0, 2.6, 2.4), Vector3(-8, 1.3, 15), LevelKit.mat("container_blue"), true)
	cover(Vector3(6.0, 2.6, 2.4), Vector3(8, 1.3, -15), LevelKit.mat("container_tan"), true)
	cover(Vector3(2.4, 2.6, 6.0), Vector3(20, 1.3, -20), LevelKit.mat("container_blue"), true)
	cover(Vector3(2.4, 2.6, 6.0), Vector3(-20, 1.3, 20), LevelKit.mat("container_tan"), true)

	# Sandbags: half cover, crouch behind them.
	var bags := LevelKit.mat("sandbag")
	cover(Vector3(4.0, 0.9, 0.7), Vector3(0, 0.45, -12), bags)
	cover(Vector3(4.0, 0.9, 0.7), Vector3(0, 0.45, 12), bags)
	cover(Vector3(0.7, 0.9, 4.0), Vector3(-12, 0.45, 0), bags)
	cover(Vector3(0.7, 0.9, 4.0), Vector3(12, 0.45, 0), bags)
	cover(Vector3(3.0, 0.9, 0.7), Vector3(-19, 0.45, -5), bags)
	cover(Vector3(3.0, 0.9, 0.7), Vector3(22, 0.45, 5), bags)

	# Concrete barriers
	var barrier := LevelKit.mat("barrier")
	cover(Vector3(3.0, 1.2, 0.5), Vector3(-6, 0.6, -20), barrier)
	cover(Vector3(3.0, 1.2, 0.5), Vector3(6, 0.6, 20), barrier)
	cover(Vector3(0.5, 1.2, 3.0), Vector3(-18, 0.6, 9), barrier)
	cover(Vector3(0.5, 1.2, 3.0), Vector3(18, 0.6, -9), barrier)

	# Raised platforms (2 m): a ramp up to the east one, stairs up to the west one.
	var ramp_len := sqrt(25.0 + 4.0)
	var slope := atan(2.0 / 5.0)
	cover(Vector3(4, 2, 8), Vector3(24, 1, -2), concrete)
	LevelKit.block(g, Vector3(3, 0.2, ramp_len), Vector3(24, 0.9, 4.5), concrete, Vector3(slope, 0, 0))
	cover(Vector3(4, 2, 8), Vector3(-24, 1, 2), concrete)
	LevelKit.stairs(g, Vector3(-24, 0, -4.8), Vector3.BACK, 7, 0.25, 0.4, 3.0, concrete)  # west: stairs
	# Low parapets on the platforms
	LevelKit.block(g, Vector3(4, 0.8, 0.2), Vector3(24, 2.4, -5.9), LevelKit.mat("metal"))
	LevelKit.block(g, Vector3(4, 0.8, 0.2), Vector3(-24, 2.4, 5.9), LevelKit.mat("metal"))

	# Props (cover too). Kept clear of the spawn points, the corners and the open
	# lanes the tests use.
	prop("crate", Vector3(10, 0, -22), 1.9, 0.3)
	prop("crate", Vector3(11.3, 0, -21.2), 1.9, -0.2)
	prop("crate", Vector3(10.5, 0.7, -21.6), 1.9, 1.4)
	prop("generator", Vector3(-10, 0, -21), 2.4, 0.5)
	prop("barrels", Vector3(17, 0, 3), 2.4, 0.0)
	prop("barrels", Vector3(-8.5, 0, 26.5), 2.4, 1.2)
	prop("barrel", Vector3(3.5, 0, 27.5), 3.6, 0.0)
	prop("tent", Vector3(23.5, 0, 23.5), 4.0, -0.6, Color(0.42, 0.45, 0.3))
	prop("suv", Vector3(-20, 0, -18.5), 1.0, 1.2)
	prop("truck_flat", Vector3(25.5, 0, -20.5), 1.0, 0.1)
	prop("satellite_dish", Vector3(-27.5, 0, 8), 3.0, 1.0)


