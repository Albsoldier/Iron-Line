## What every battle map has in common (Phase 13): the colliders under a navigation
## region, the navigation mesh baked from them when the map loads, cover spots found
## around the obstacles, per-team spawn points, the three Domination zones (A, B, C)
## and the map's bounds. arena_level.gd (Compound), industrial_level.gd and
## woodland_level.gd build their own layout and look on top of this.
##
## A map builds its colliders in _build() with cover() / block() / prop(); the
## navigation mesh, cover points and occluders follow from them. The look (materials
## and visual-only dressing, never a collider) is applied by apply_environment().
extends Node3D

const LevelKit := preload("res://scripts/level_kit.gd")
const Pickup := preload("res://scripts/pickup.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")
const Graphics := preload("res://scripts/graphics.gd")
const Interactive := preload("res://scripts/interactive.gd")

## The play area's half size (metres): the minimap and bounds use it.
const HALF := 30.0

## The map's id (map_catalog.gd).
var map_id := ""
## Per team, the places soldiers (re)spawn.
var team_spawns: Array = [[], []]
var spawn_point := Vector3.ZERO
var spawn_yaw := 0.0
## Spots next to obstacles, on the navigation mesh, for taking cover.
var cover_points: Array[Vector3] = []
## Domination: {id ("A", "B", "C") -> centre (floor level)}, and the capture radius.
var zones := {}
var zone_radius := 4.5
## Fixed places the tests use.
var test_points := {}
## Ambience (ambience.gd): enclosed spaces (room tone and reverb) and humming machines.
var indoor_boxes: Array = []
var hum_points: Array = []

var nav_region: NavigationRegion3D
## The rocket launcher pickup, if the map has one.
var launcher_pickup: Area3D
var _obstacles: Array = []  # [center, size] of things to take cover behind
## Big solid blocks (buildings, walls) that hide what is behind them: occluders.
var _occluder_boxes: Array = []

## The upgraded look is waiting for its assets.
var environment_pending := false
## Phase 23: windows, lamps, breakable crates and doors (interactive.gd).
var interactive: Interactive


func _ready() -> void:
	EnvironmentKit.use_map(map_id)  # this map's look only: the others' assets are released
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region)
	_build()
	_spawn_screens()
	_bake()
	interactive = Interactive.new()
	add_child(interactive)
	_add_interactive()  # (after the bake: doorways stay open in the navigation mesh)
	_find_cover_points()
	_add_occluders()
	_add_pickups()
	apply_environment()


## Phase 23: a concrete blast wall in front of each spawn point (towards the middle,
## SCREEN_AHEAD m out): no spawn looks straight at the other team's spawns, and each has
## cover the moment it spawns. Skipped where it would touch other cover or a wall (the
## navigation mesh is baked afterwards, so bots go round them).
const SCREEN_AHEAD := 2.4
const SCREEN_SIZE := Vector3(3.4, 2.3, 0.7)


func _spawn_screens() -> void:
	var blockers := blocker_boxes()
	var h := half_size()
	for team in team_spawns:
		for p: Vector3 in team:
			var to_mid := Vector3(-p.x * 0.25, 0, -p.z).normalized()
			if to_mid.length() < 0.5:
				continue
			var yaw := atan2(to_mid.x, to_mid.z)
			var side := Vector3(to_mid.z, 0, -to_mid.x)
			var c := Vector3.INF
			var box := AABB()
			# Straight ahead, else a little to one side or the other (other cover nearby).
			for shift in [0.0, 1.4, -1.4, 2.2, -2.2]:
				var cc: Vector3 = p + to_mid * SCREEN_AHEAD + side * shift + Vector3(0, SCREEN_SIZE.y * 0.5, 0)
				var bb := AABB(cc - Vector3(1.9, SCREEN_SIZE.y * 0.5, 1.9), Vector3(3.8, SCREEN_SIZE.y, 3.8))
				if absf(cc.x) > h - 2.0 or absf(cc.z) > h - 1.0:
					continue
				var clash := false
				for b: AABB in blockers:
					if b.grow(0.4).intersects(bb):
						clash = true
						break
				if not clash:
					c = cc
					box = bb
					break
			if c == Vector3.INF:
				continue
			var body := cover(SCREEN_SIZE, c, LevelKit.mat("barrier"))
			body.rotation.y = yaw
			body.set_meta("spawn_screen", true)
			blockers.append(box)


## Phase 23: the map's interactive objects, in a fixed order (their ids).
func _add_interactive() -> void:
	pass


## The map's half size: subclasses with another size override it.
func half_size() -> float:
	return HALF


# --- For subclasses -------------------------------------------------------------------

func _build() -> void:
	pass


func _add_pickups() -> void:
	pass


## Apply the map's look for the current graphics settings (called again when they
## change). Never adds or changes a collider.
func apply_environment() -> void:
	var pending := Graphics.style() == "upgraded" and not EnvironmentKit.assets_ready(map_id)
	EnvironmentKit.apply_style(self, func(kind: String) -> Material: return LevelKit.mat(kind), pending)
	_dress(pending)
	environment_pending = pending
	set_process(pending)
	_indoor_light()


## Phase 23: indoor and outdoor light (Forward+, the upgraded look): a reflection probe
## in each building (its walls and roof reflect and light it, not the open sky), with a
## dimmer interior ambient, so walking in darkens and walking out brightens naturally.
## Updated once (the buildings don't move). None on Compatibility or Classic.
func _indoor_light() -> void:
	var old := get_node_or_null("IndoorLight")
	if old != null:
		remove_child(old)
		old.queue_free()
	if not Graphics.forward_plus() or Graphics.style() != "upgraded":
		return
	var holder := Node3D.new()
	holder.name = "IndoorLight"
	add_child(holder)
	for b: AABB in indoor_boxes:
		var probe := ReflectionProbe.new()
		probe.size = b.size + Vector3(0.6, 0.4, 0.6)
		probe.position = b.get_center()
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.interior = true
		probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		probe.ambient_color = Color(0.32, 0.31, 0.29)
		probe.ambient_color_energy = 0.6
		probe.box_projection = true
		probe.blend_distance = 1.0
		holder.add_child(probe)


## Visual-only ground reaching past the walls (no collision): `kind` is a block
## material, swapped by the upgraded look like the rest.
func outer_ground(kind: String, extent := 400.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "OuterGround"
	var plane := PlaneMesh.new()
	plane.size = Vector2(extent, extent)
	mi.mesh = plane
	mi.material_override = LevelKit.mat(kind)
	mi.position = Vector3(0, -0.03, 0)  # under the playable floor, seen only outside it
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## The map's touch to the shared sky, light and haze (graphics.gd), after they are
## set: fog, light colour, sun angle. The Compound keeps the shared ones.
func adjust_atmosphere(_env: Environment, _sun: DirectionalLight3D) -> void:
	pass


## The visual-only dressing (subclasses).
func _dress(_pending: bool) -> void:
	pass


func _process(_delta: float) -> void:
	if environment_pending and EnvironmentKit.assets_ready(map_id):
		apply_environment()


## Every spawn point, both teams.
func all_spawns() -> Array:
	var out := []
	for side in team_spawns:
		out.append_array(side)
	return out


## Every collider's bounds (world), except the ground: where nothing is drawn on the
## ground.
func blocker_boxes() -> Array:
	var out := []
	for cs: CollisionShape3D in nav_region.find_children("*", "CollisionShape3D", true, false):
		var box := cs.shape as BoxShape3D
		if box == null:
			continue
		var b := cs.global_transform * AABB(-box.size * 0.5, box.size)
		if b.size.x > half_size() * 2.0 or b.end.y < 0.05:
			continue  # the ground
		out.append(b)
	return out


## A block that soldiers can take cover behind.
func cover(size: Vector3, pos: Vector3, material: Material, occluder := false) -> StaticBody3D:
	var body := LevelKit.block(nav_region, size, pos, material)
	_obstacles.append([pos, size])
	if occluder:
		_occluder_boxes.append([pos, size])
	return body


## A block that isn't cover (floors, roofs, ramps, the ground).
func block(size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO, occluder := false) -> StaticBody3D:
	var body := LevelKit.block(nav_region, size, pos, material, rot)
	if occluder:
		_occluder_boxes.append([pos, size])
	return body


func prop(name: String, pos: Vector3, scale: float, yaw: float, tint := Color(0, 0, 0, 0)) -> StaticBody3D:
	var body := LevelKit.prop(nav_region, name, pos, scale, yaw, tint)
	var size: Vector3 = body.get_meta("size")
	if size.y > 0.6:
		_obstacles.append([pos + Vector3(0, size.y * 0.5, 0), size])
	return body


## Occlusion culling (Windows: anything behind a building isn't drawn). One box
## occluder per big solid block, slightly inside it so it never hides what's in front.
func _add_occluders() -> void:
	if _occluder_boxes.is_empty():
		return
	var root := Node3D.new()
	root.name = "Occluders"
	add_child(root)
	for o in _occluder_boxes:
		var size: Vector3 = o[1]
		var oi := OccluderInstance3D.new()
		var box := BoxOccluder3D.new()
		box.size = (size - Vector3(0.2, 0.2, 0.2)).max(Vector3(0.05, 0.05, 0.05))
		oi.occluder = box
		oi.position = o[0]
		root.add_child(oi)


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
			var on_mesh := snap_to_mesh(p)
			if Vector2(on_mesh.x - p.x, on_mesh.z - p.z).length() < 0.35 and on_mesh.y < 1.0:
				cover_points.append(Vector3(on_mesh.x, 0.0, on_mesh.z))


## Closest point on the baked navigation mesh, read from the mesh itself (the
## navigation server only syncs its map on the next physics frame).
func snap_to_mesh(p: Vector3) -> Vector3:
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
