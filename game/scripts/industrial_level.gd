## "Industrial District" (Phase 13): an 80 x 80 m block of a modern industrial town.
## Two streets cross in the middle; two brick warehouses (enterable: loading bays, side
## doors, pallet racks inside, lit) and two container yards fill the corners. The
## layout is point-symmetric (each piece has a twin turned 180 degrees about the
## centre), so neither team has the better side. Team 0 spawns in the south, team 1 in
## the north.
##
## Routes between the bases: the west street (zone A), the crossroads (zone B), the
## east street (zone C), and the flanks through a warehouse or a container yard.
## Landmarks: the two factory chimneys, the warehouses' loading bays, the kiosks at
## the crossroads.
extends "res://scripts/battle_level.gd"

const HALF_SIZE := 40.0
const WALL_H := 6.0


func _init() -> void:
	map_id = "industrial"
	zone_radius = 5.0
	team_spawns = [
		[Vector3(-28, 0, 35), Vector3(-16, 0, 36), Vector3(-6, 0, 34.5), Vector3(6, 0, 34.5), Vector3(16, 0, 36), Vector3(28, 0, 35), Vector3(0, 0, 37)],
		[],
	]
	for p: Vector3 in team_spawns[0]:
		team_spawns[1].append(Vector3(-p.x, p.y, -p.z))
	spawn_point = team_spawns[0][6]
	zones = {"A": Vector3(-24, 0, 0), "B": Vector3(0, 0, 0), "C": Vector3(24, 0, 0)}
	indoor_boxes = [AABB(Vector3(-34, 0, -28), Vector3(20, WALL_H, 16)), AABB(Vector3(14, 0, 12), Vector3(20, WALL_H, 16))]
	hum_points = [Vector3(-32.5, 1.0, -26.5), Vector3(32.5, 1.0, 26.5)]  # the warehouses' ventilation
	test_points = {"inside_west_warehouse": Vector3(-24, 0, -20), "crossroads": Vector3(0, 0, 0)}


func half_size() -> float:
	return HALF_SIZE


# --- Symmetry ------------------------------------------------------------------------

static func _twin(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, -p.z)


## A cover block and its twin.
func _cover2(size: Vector3, pos: Vector3, kind: String, occluder := false) -> void:
	cover(size, pos, LevelKit.mat(kind), occluder)
	cover(size, _twin(pos), LevelKit.mat(kind), occluder)


## A non-cover block (lintels, roofs) and its twin.
func _block2(size: Vector3, pos: Vector3, kind: String, occluder := false) -> void:
	block(size, pos, LevelKit.mat(kind), Vector3.ZERO, occluder)
	block(size, _twin(pos), LevelKit.mat(kind), Vector3.ZERO, occluder)


func _prop2(name: String, pos: Vector3, scale: float, yaw: float, tint := Color(0, 0, 0, 0)) -> void:
	prop(name, pos, scale, yaw, tint)
	prop(name, _twin(pos), scale, yaw + PI, tint)


# --- The layout ----------------------------------------------------------------------

func _build() -> void:
	var g := nav_region
	# Ground: the streets (asphalt) and the four yards (concrete), side by side.
	LevelKit.block(g, Vector3(92, 1, 8), Vector3(0, -0.5, 0), LevelKit.mat("asphalt"))
	LevelKit.block(g, Vector3(8, 1, 42), Vector3(0, -0.5, -25), LevelKit.mat("asphalt"))
	LevelKit.block(g, Vector3(8, 1, 42), Vector3(0, -0.5, 25), LevelKit.mat("asphalt"))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			LevelKit.block(g, Vector3(42, 1, 42), Vector3(sx * 25, -0.5, sz * 25), LevelKit.mat("yard"))
	# Perimeter: tall concrete walls.
	var wall := LevelKit.mat("concrete_dark")
	for side in [-1.0, 1.0]:
		block(Vector3(0.6, 5.0, 81.2), Vector3(side * (HALF_SIZE + 0.3), 2.5, 0), wall, Vector3.ZERO, true)
		block(Vector3(81.2, 5.0, 0.6), Vector3(0, 2.5, side * (HALF_SIZE + 0.3)), wall, Vector3.ZERO, true)

	_warehouse()
	_container_yard()
	_crossroads()
	_street_cover()
	_spawn_cover()
	# Landmarks: a factory chimney in each warehouse's far corner.
	_cover2(Vector3(2.4, 20.0, 2.4), Vector3(-37.4, 10.0, -36.0), "brick", true)
	outer_ground("asphalt")
	_skyline()


## The town beyond the walls: factory halls and blocks of flats, visual only (no
## collision, no shadows), so the horizon isn't empty.
func _skyline() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7311
	var kinds := ["brick", "cladding", "concrete_dark", "concrete"]
	for i in 26:
		var a := TAU * i / 26.0 + rng.randf_range(-0.08, 0.08)
		var r := rng.randf_range(58.0, 95.0)
		var size := Vector3(rng.randf_range(12.0, 26.0), rng.randf_range(7.0, 22.0), rng.randf_range(10.0, 20.0))
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = size
		mi.mesh = box
		mi.material_override = LevelKit.mat(kinds[i % kinds.size()])
		mi.position = Vector3(cos(a) * r, size.y * 0.5, sin(a) * r)
		mi.rotation.y = -a
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


## The north-west warehouse (its twin is the south-east one): 20 x 16 m, 6 m walls, a
## roof, two loading bays onto the street, a side door to the crossroads and a back
## door to the north; pallet racks and crates inside.
func _warehouse() -> void:
	var t := 0.4
	var h := WALL_H
	var y := h * 0.5
	# North wall (back door 2.5 m), south wall (two 4 m bays), west wall, east wall (3 m door).
	_cover2(Vector3(8.75, h, t), Vector3(-29.625, y, -28), "brick", true)
	_cover2(Vector3(8.75, h, t), Vector3(-18.375, y, -28), "brick", true)
	_cover2(Vector3(4.0, h, t), Vector3(-32.0, y, -12), "brick", true)
	_cover2(Vector3(4.0, h, t), Vector3(-24.0, y, -12), "brick", true)
	_cover2(Vector3(4.0, h, t), Vector3(-16.0, y, -12), "brick", true)
	_cover2(Vector3(t, h, 16.4), Vector3(-34, y, -20), "brick", true)
	_cover2(Vector3(t, h, 6.5), Vector3(-14, y, -24.75), "brick", true)
	_cover2(Vector3(t, h, 6.5), Vector3(-14, y, -15.25), "brick", true)
	# Lintels over the openings (doors 3 m high, bays 4 m).
	_block2(Vector3(2.5, h - 3.0, t), Vector3(-24.0, 3.0 + (h - 3.0) * 0.5, -28), "brick", true)
	_block2(Vector3(4.0, h - 4.0, t), Vector3(-28.0, 4.0 + (h - 4.0) * 0.5, -12), "cladding")
	_block2(Vector3(4.0, h - 4.0, t), Vector3(-20.0, 4.0 + (h - 4.0) * 0.5, -12), "cladding")
	_block2(Vector3(t, h - 3.0, 3.0), Vector3(-14, 3.0 + (h - 3.0) * 0.5, -20), "brick", true)
	# Roof.
	_block2(Vector3(20.8, 0.4, 16.8), Vector3(-24, h + 0.2, -20), "cladding", true)
	# Inside: two pallet racks (cover, lanes around them) and crates.
	_cover2(Vector3(8.0, 2.4, 1.2), Vector3(-27.5, 1.2, -23.5), "steel")
	_cover2(Vector3(8.0, 2.4, 1.2), Vector3(-20.5, 1.2, -17.0), "steel")
	_prop2("crate", Vector3(-31.5, 0, -15.0), 2.0, 0.3)
	_prop2("crate", Vector3(-17.0, 0, -25.5), 2.0, -0.4)
	_prop2("barrels", Vector3(-32.5, 0, -26.0), 2.4, 0.0)
	# Outside the bays: pallet stacks (half cover).
	_cover2(Vector3(1.6, 1.1, 1.2), Vector3(-30.0, 0.55, -9.0), "crate")
	_cover2(Vector3(1.6, 1.1, 1.2), Vector3(-17.5, 0.55, -8.6), "crate")


## The north-east container yard (its twin is the south-west one): rows of
## containers with lanes between them, one stacked two high.
func _container_yard() -> void:
	var along_x := Vector3(6.0, 2.6, 2.4)
	var along_z := Vector3(2.4, 2.6, 6.0)
	_cover2(along_x, Vector3(14, 1.3, -27), "container_blue", true)
	_cover2(along_x, Vector3(22, 1.3, -27), "container_green", true)
	_cover2(along_x, Vector3(30, 1.3, -27), "container_red", true)
	_block2(along_x, Vector3(22, 3.9, -27), "container_tan", true)  # stacked
	_cover2(along_z, Vector3(16, 1.3, -18), "container_tan", true)
	_cover2(along_z, Vector3(25, 1.3, -17), "container_red", true)
	_cover2(along_z, Vector3(33, 1.3, -19), "container_green", true)
	_prop2("generator", Vector3(29, 0, -12.5), 2.4, 0.4)


## Zone B, the crossroads: concrete barriers, a wrecked truck, kiosks on two corners.
func _crossroads() -> void:
	_cover2(Vector3(0.6, 1.1, 3.0), Vector3(3.0, 0.55, -1.0), "barrier")
	_cover2(Vector3(3.0, 1.1, 0.6), Vector3(-1.2, 0.55, -3.0), "barrier")
	_prop2("truck_flat", Vector3(6.5, 0, 6.8), 1.0, 0.9)
	_cover2(Vector3(2.4, 2.6, 2.4), Vector3(7.0, 1.3, -7.0), "cladding", true)  # kiosk


## Zones A and C, on the street: barriers, a parked SUV, pallets.
func _street_cover() -> void:
	_cover2(Vector3(3.0, 1.1, 0.6), Vector3(-21.0, 0.55, 2.4), "barrier")
	_cover2(Vector3(3.0, 1.1, 0.6), Vector3(-27.0, 0.55, -2.4), "barrier")
	_prop2("suv", Vector3(-33.0, 0, 1.6), 1.0, 1.57)
	_cover2(Vector3(1.6, 1.1, 1.2), Vector3(-17.0, 0.55, -2.8), "crate")
	# Between the zones and the crossroads: half cover on the street.
	_cover2(Vector3(2.0, 0.9, 0.7), Vector3(-12.0, 0.45, 2.6), "sandbag")


## Low walls in front of each team's spawn.
func _spawn_cover() -> void:
	_cover2(Vector3(4.0, 1.2, 0.6), Vector3(-10.0, 0.6, 29.5), "barrier")
	_cover2(Vector3(4.0, 1.2, 0.6), Vector3(11.0, 0.6, 30.5), "barrier")
	_cover2(Vector3(0.6, 1.2, 3.0), Vector3(-22.0, 0.6, 31.5), "barrier")


func _add_pickups() -> void:
	# The rocket launcher in the middle of the crossroads.
	launcher_pickup = Pickup.new()
	launcher_pickup.name = "LauncherPickup"
	launcher_pickup.weapon_id = "launcher"
	launcher_pickup.position = Vector3(-1.5, 0, 1.5)
	add_child(launcher_pickup)


# --- Look ----------------------------------------------------------------------------

## Warm lamps inside the warehouses (no shadows: cheap), with the level in every style.
func _ready() -> void:
	super()
	for c in [Vector3(-24, 5.2, -20), _twin(Vector3(-24, 5.2, -20))]:
		var lamp := OmniLight3D.new()
		lamp.position = c
		lamp.omni_range = 15.0
		lamp.light_energy = 1.1
		lamp.light_color = Color(1.0, 0.86, 0.66)
		lamp.shadow_enabled = false
		add_child(lamp)


## A hazy, overcast afternoon over the district.
func adjust_atmosphere(env: Environment, sun: DirectionalLight3D) -> void:
	env.fog_light_color = Color(0.62, 0.64, 0.66)
	env.fog_density = 0.0024
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(-32.0), 0.0)
	sun.light_energy = 1.0
	sun.light_color = Color(0.98, 0.96, 0.92)


## Upgraded look: street lamps along the walls, barrels, tyres and gas bottles against
## the walls and in the warehouse corners (visual only: no colliders, out of the lanes).
func _dress(pending: bool) -> void:
	var old := get_node_or_null("Dressing")
	if old != null:
		remove_child(old)
		old.queue_free()
	var root := Node3D.new()
	root.name = "Dressing"
	add_child(root)
	if Graphics.style() != "upgraded" or pending:
		return
	var far := float(Graphics.preset().detail_range) * 2.0
	var lamps := []
	for x in [-34.0, -18.0, 18.0, 34.0]:
		lamps.append(Transform3D(Basis.from_euler(Vector3(0, PI * 0.5, 0)), Vector3(x, 0, -4.6)))
		lamps.append(Transform3D(Basis.from_euler(Vector3(0, -PI * 0.5, 0)), Vector3(-x, 0, 4.6)))
	for z in [-34.0, -18.0, 18.0, 34.0]:
		lamps.append(Transform3D(Basis.IDENTITY, Vector3(4.6, 0, z)))
	_models(root, "street_lamp_02", lamps, 1.0, far)
	var clutter := {
		"barrel_03": [Vector3(-39.0, 0, -30.0), Vector3(-39.0, 0, -31.2), Vector3(-33.0, 0, -27.0), Vector3(-15.0, 0, -27.0)],
		"old_tyre": [Vector3(-39.2, 0, 10.0), Vector3(-38.8, 0, 11.0), Vector3(-15.2, 0, -12.8)],
		"propane_tank": [Vector3(-33.2, 0, -13.0), Vector3(-39.0, 0, -8.0)],
		"concrete_road_barrier_02": [Vector3(-39.0, 0, 20.0), Vector3(-39.0, 0, 22.5)],
	}
	for model in clutter:
		var xforms := []
		for p: Vector3 in clutter[model]:
			xforms.append(Transform3D(Basis.from_euler(Vector3(0, fposmod(p.x * 1.7 + p.z, TAU), 0)), p))
			xforms.append(Transform3D(Basis.from_euler(Vector3(0, fposmod(p.z * 1.3 - p.x, TAU), 0)), _twin(p)))
		_models(root, model, xforms, 1.0, far)


## Copies of a Poly Haven model (Godot's automatic LOD; hidden beyond `range_m`).
func _models(root: Node3D, model: String, xforms: Array, scale: float, range_m: float) -> void:
	var path: String = EnvironmentKit.prop_model_path(model)
	if not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	for x: Transform3D in xforms:
		var inst: Node3D = scene.instantiate()
		inst.transform = x.scaled_local(Vector3.ONE * scale)
		inst.set_meta("dressing", true)
		for gi: GeometryInstance3D in inst.find_children("*", "GeometryInstance3D", true, false):
			gi.visibility_range_end = range_m
			gi.visibility_range_end_margin = 4.0
			gi.set_meta("dressing", true)
		root.add_child(inst)
