## The bot arena "Compound": a 60 x 60 m walled yard. A roofless central building
## with four doorways, shipping containers, sandbag lines (half cover), concrete
## barriers, and two raised platforms with ramps. Team 0 spawns in the south,
## team 1 in the north. Greybox for now.
##
## The navigation mesh is baked from the level's collision when it loads, and
## cover spots are found around the obstacles.
extends Node3D

const LevelKit := preload("res://scripts/level_kit.gd")
const Pickup := preload("res://scripts/pickup.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")
const Graphics := preload("res://scripts/graphics.gd")

const HALF := 30.0

## Per team, the places soldiers (re)spawn.
var team_spawns: Array = [
	[Vector3(-15, 0, 25), Vector3(-6, 0, 26), Vector3(0, 0, 25), Vector3(6, 0, 26), Vector3(15, 0, 25), Vector3(-24, 0, 14), Vector3(24, 0, 14)],
	[Vector3(-15, 0, -25), Vector3(-6, 0, -26), Vector3(0, 0, -25), Vector3(6, 0, -26), Vector3(15, 0, -25), Vector3(-24, 0, -14), Vector3(24, 0, -14)],
]
var spawn_point := Vector3(0, 0, 25)
var spawn_yaw := 0.0
## Spots next to obstacles, on the navigation mesh, for taking cover.
var cover_points: Array[Vector3] = []

## Fixed places the tests use.
var test_points := {
	"open_a": Vector3(-3, 0, 22),        # open ground in the south
	"open_b": Vector3(-3, 0, 10),        # 12 m north of open_a, nothing between
	"inside": Vector3(3, 0, 0),          # inside the central building
	"outside_wall": Vector3(3, 0, -8),   # north of the building's north wall, not in line with the doorway
	"stairs_bottom": Vector3(-24, 0, -5.6),  # the foot of the west platform's stairs
	"stairs_top": Vector3(-24, 2, 3),        # on the west platform
}

var nav_region: NavigationRegion3D
## The rocket launcher, in the middle of the central building.
var launcher_pickup: Area3D
var _obstacles: Array = []  # [center, size] of things to take cover behind


func _ready() -> void:
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region)
	_build()
	_bake()
	_find_cover_points()
	launcher_pickup = Pickup.new()
	launcher_pickup.name = "LauncherPickup"
	launcher_pickup.weapon_id = "launcher"
	launcher_pickup.position = Vector3(0, 0, 0)
	add_child(launcher_pickup)
	apply_environment()


## Phase 9: the look (upgraded or classic materials, and the visual-only dressing) for
## the current graphics settings. Called again when they change. It never adds or
## changes a collider: the layout, navigation and spawns stay as built above.
func apply_environment() -> void:
	# Until the upgraded assets are loaded (seconds, on a cold start), the original look:
	# the level itself is ready at once, and the look follows (_process).
	var pending := Graphics.style() == "upgraded" and not EnvironmentKit.assets_ready()
	EnvironmentKit.apply_style(self, func(kind: String) -> Material: return LevelKit.mat(kind), pending)
	var spawns: Array = []
	for side in team_spawns:
		spawns.append_array(side)
	EnvironmentKit.dress_compound(self, blocker_boxes(), spawns, pending)
	environment_pending = pending
	set_process(pending)


## The upgraded look is waiting for its assets.
var environment_pending := false


func _process(_delta: float) -> void:
	if environment_pending and EnvironmentKit.assets_ready():
		apply_environment()


## Every collider's bounds (world), except the ground: where nothing is drawn on the
## ground.
func blocker_boxes() -> Array:
	var out := []
	for cs: CollisionShape3D in nav_region.find_children("*", "CollisionShape3D", true, false):
		var box := cs.shape as BoxShape3D
		if box == null:
			continue
		var b := cs.global_transform * AABB(-box.size * 0.5, box.size)
		if b.size.x > 60.0 or b.end.y < 0.05:
			continue  # the ground block
		out.append(b)
	return out


func _build() -> void:
	var g := nav_region
	LevelKit.block(g, Vector3(70, 1, 70), Vector3(0, -0.5, 0), LevelKit.mat("ground"))
	var wall := LevelKit.mat("concrete_dark")
	for side in [-1.0, 1.0]:
		LevelKit.block(g, Vector3(0.6, 4.0, 61.2), Vector3(side * (HALF + 0.3), 2.0, 0), wall)
		LevelKit.block(g, Vector3(61.2, 4.0, 0.6), Vector3(0, 2.0, side * (HALF + 0.3)), wall)

	# Central building: 10 x 10 m, walls 3.2 m high, a 2 m doorway in each side.
	var concrete := LevelKit.mat("concrete")
	for side in [-1.0, 1.0]:
		for half in [-1.0, 1.0]:
			_cover(Vector3(4.0, 3.2, 0.3), Vector3(half * 3.0, 1.6, side * 5.0), concrete)  # north and south walls
			_cover(Vector3(0.3, 3.2, 4.0), Vector3(side * 5.0, 1.6, half * 3.0), concrete)  # east and west walls
	_cover(Vector3(2.0, 1.0, 1.0), Vector3(-2.5, 0.5, -2.5), LevelKit.mat("crate"))
	_cover(Vector3(1.0, 1.0, 1.0), Vector3(2.8, 0.5, 2.6), LevelKit.mat("crate"))

	# Shipping containers
	_cover(Vector3(2.4, 2.6, 6.0), Vector3(-14, 1.3, -8), LevelKit.mat("container_green"))
	_cover(Vector3(2.4, 2.6, 6.0), Vector3(14, 1.3, 8), LevelKit.mat("container_red"))
	_cover(Vector3(6.0, 2.6, 2.4), Vector3(-8, 1.3, 15), LevelKit.mat("container_blue"))
	_cover(Vector3(6.0, 2.6, 2.4), Vector3(8, 1.3, -15), LevelKit.mat("container_tan"))
	_cover(Vector3(2.4, 2.6, 6.0), Vector3(20, 1.3, -20), LevelKit.mat("container_blue"))
	_cover(Vector3(2.4, 2.6, 6.0), Vector3(-20, 1.3, 20), LevelKit.mat("container_tan"))

	# Sandbags: half cover, crouch behind them.
	var bags := LevelKit.mat("sandbag")
	_cover(Vector3(4.0, 0.9, 0.7), Vector3(0, 0.45, -12), bags)
	_cover(Vector3(4.0, 0.9, 0.7), Vector3(0, 0.45, 12), bags)
	_cover(Vector3(0.7, 0.9, 4.0), Vector3(-12, 0.45, 0), bags)
	_cover(Vector3(0.7, 0.9, 4.0), Vector3(12, 0.45, 0), bags)
	_cover(Vector3(3.0, 0.9, 0.7), Vector3(-19, 0.45, -5), bags)
	_cover(Vector3(3.0, 0.9, 0.7), Vector3(22, 0.45, 5), bags)

	# Concrete barriers
	var barrier := LevelKit.mat("barrier")
	_cover(Vector3(3.0, 1.2, 0.5), Vector3(-6, 0.6, -20), barrier)
	_cover(Vector3(3.0, 1.2, 0.5), Vector3(6, 0.6, 20), barrier)
	_cover(Vector3(0.5, 1.2, 3.0), Vector3(-18, 0.6, 9), barrier)
	_cover(Vector3(0.5, 1.2, 3.0), Vector3(18, 0.6, -9), barrier)

	# Raised platforms (2 m): a ramp up to the east one, stairs up to the west one.
	var ramp_len := sqrt(25.0 + 4.0)
	var slope := atan(2.0 / 5.0)
	_cover(Vector3(4, 2, 8), Vector3(24, 1, -2), concrete)
	LevelKit.block(g, Vector3(3, 0.2, ramp_len), Vector3(24, 0.9, 4.5), concrete, Vector3(slope, 0, 0))
	_cover(Vector3(4, 2, 8), Vector3(-24, 1, 2), concrete)
	LevelKit.stairs(g, Vector3(-24, 0, -4.8), Vector3.BACK, 7, 0.25, 0.4, 3.0, concrete)  # west: stairs
	# Low parapets on the platforms
	LevelKit.block(g, Vector3(4, 0.8, 0.2), Vector3(24, 2.4, -5.9), LevelKit.mat("metal"))
	LevelKit.block(g, Vector3(4, 0.8, 0.2), Vector3(-24, 2.4, 5.9), LevelKit.mat("metal"))

	# Props (cover too). Kept clear of the spawn points, the corners and the open
	# lanes the tests use.
	_prop("crate", Vector3(10, 0, -22), 1.9, 0.3)
	_prop("crate", Vector3(11.3, 0, -21.2), 1.9, -0.2)
	_prop("crate", Vector3(10.5, 0.7, -21.6), 1.9, 1.4)
	_prop("generator", Vector3(-10, 0, -21), 2.4, 0.5)
	_prop("barrels", Vector3(17, 0, 3), 2.4, 0.0)
	_prop("barrels", Vector3(-8.5, 0, 26.5), 2.4, 1.2)
	_prop("barrel", Vector3(3.5, 0, 27.5), 3.6, 0.0)
	_prop("tent", Vector3(23.5, 0, 23.5), 4.0, -0.6, Color(0.42, 0.45, 0.3))
	_prop("suv", Vector3(-20, 0, -18.5), 1.0, 1.2)
	_prop("truck_flat", Vector3(25.5, 0, -20.5), 1.0, 0.1)
	_prop("satellite_dish", Vector3(-27.5, 0, 8), 3.0, 1.0)


func _prop(name: String, pos: Vector3, scale: float, yaw: float, tint := Color(0, 0, 0, 0)) -> void:
	var body := LevelKit.prop(nav_region, name, pos, scale, yaw, tint)
	var size: Vector3 = body.get_meta("size")
	if size.y > 0.6:
		_obstacles.append([pos + Vector3(0, size.y * 0.5, 0), size])


func _cover(size: Vector3, pos: Vector3, material: Material) -> void:
	LevelKit.block(nav_region, size, pos, material)
	_obstacles.append([pos, size])


func _bake() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.75
	nm.agent_radius = 0.5
	nm.agent_max_climb = 0.5  # stairs: 0.25 m steps
	nm.agent_max_slope = 45.0
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)


## Spots just outside each obstacle, every ~1.6 m around it, kept if they are on
## the navigation mesh at ground level. (Recast lifts the mesh surface about half
## a metre above the floor, so "ground level" is below 1 m; spots are stored at
## floor height.)
func _find_cover_points() -> void:
	for o in _obstacles:
		var center: Vector3 = o[0]
		var size: Vector3 = o[1]
		if center.y - size.y * 0.5 > 0.5:
			continue  # raised things aren't cover from the ground
		var hx := size.x * 0.5 + 0.8
		var hz := size.z * 0.5 + 0.8
		var points: Array[Vector3] = []
		for side in [-1.0, 1.0]:
			var nx := maxi(1, int(size.x / 1.6))
			for i in nx + 1:
				var x := lerpf(-size.x * 0.5, size.x * 0.5, float(i) / nx)
				points.append(Vector3(center.x + x, 0, center.z + side * hz))
			var nz := maxi(1, int(size.z / 1.6))
			for i in nz + 1:
				var z := lerpf(-size.z * 0.5, size.z * 0.5, float(i) / nz)
				points.append(Vector3(center.x + side * hx, 0, center.z + z))
		for p in points:
			var on_mesh := _snap_local(p)
			if Vector2(on_mesh.x - p.x, on_mesh.z - p.z).length() < 0.35 and on_mesh.y < 1.0:
				cover_points.append(Vector3(on_mesh.x, 0.0, on_mesh.z))


## Closest point on the baked navigation mesh, read from the mesh itself (the
## navigation server only syncs its map on the next physics frame).
func _snap_local(p: Vector3) -> Vector3:
	var nm := nav_region.navigation_mesh
	var verts := nm.get_vertices()
	var best := Vector3(INF, INF, INF)
	var best_d := INF
	for i in nm.get_polygon_count():
		var poly := nm.get_polygon(i)
		for t in range(1, poly.size() - 1):
			var q := _closest_on_triangle(p, verts[poly[0]], verts[poly[t]], verts[poly[t + 1]])
			var d := q.distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = q
	return best


static func _closest_on_triangle(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var res := Geometry3D.get_closest_point_to_segment(p, a, b)
	var plane := Plane(a, b, c)
	var proj := plane.project(p)
	if Geometry3D.ray_intersects_triangle(proj + plane.normal, -plane.normal, a, b, c) != null:
		return proj
	for seg in [[b, c], [c, a]]:
		var q := Geometry3D.get_closest_point_to_segment(p, seg[0], seg[1])
		if q.distance_squared_to(p) < res.distance_squared_to(p):
			res = q
	return res
