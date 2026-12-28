## "Woodland Outpost" (Phase 13): an 80 x 80 m clearing in a pine forest, closed by a
## log palisade. In the middle a fenced military outpost: an HQ and a barracks (both
## enterable), two guard towers with stairs, sandbags round the courtyard. Dirt roads
## cross it north-south and east-west; storage sheds stand by the roads in the west
## and the east; the corners are woods (trees, boulders, fallen logs). Point-symmetric
## (each piece has a twin turned 180 degrees about the centre). Team 0 spawns in the
## south, team 1 in the north.
##
## Routes: the west road (zone A, by a shed), the outpost's courtyard (zone B), the
## east road (zone C), and the woods on both flanks. Landmarks: the flagpole in the
## courtyard, the guard towers, the radio masts at two corners of the outpost.
extends "res://scripts/battle_level.gd"

const Conifer := preload("res://scripts/conifer.gd")
const HALF_SIZE := 40.0
const SEED := 4417
## Military crates (the crate model's own colours are plastic lilac and white).
const OLIVE_DRAB := Color(0.5, 0.56, 0.36)
## No pine within this of a spawn (a pine's lowest branches reach up to 4.5 m out;
## spawning inside one blinds you).
const SPAWN_CLEARANCE := 8.0
## Pines farther than this from the middle never cast shadows.
const SHADOW_RING := 50.0
## How many Poly Haven rocks and stumps stand outside the palisade (upgraded look).
const PROPS_BY_QUALITY := {"low": 18, "medium": 30, "high": 45, "ultra": 60}

## Trees inside the palisade (with trunk colliders): [Vector3 base, height, variant].
var inner_trees: Array = []
## Boulders (with colliders): [Vector3 centre, size].
var boulders: Array = []


func _init() -> void:
	map_id = "woodland"
	zone_radius = 5.0
	team_spawns = [
		[Vector3(-12, 0, 35), Vector3(-6, 0, 34), Vector3(0, 0, 36), Vector3(6, 0, 34), Vector3(12, 0, 35), Vector3(-21, 0, 34), Vector3(21, 0, 34)],
		[],
	]
	for p: Vector3 in team_spawns[0]:
		team_spawns[1].append(_twin(p))
	spawn_point = team_spawns[0][2]
	zones = {"A": Vector3(-26, 0, 0), "B": Vector3(0, 0, 0), "C": Vector3(26, 0, 0)}
	indoor_boxes = [AABB(Vector3(3.5, 0, -11.5), Vector3(8, 3.4, 7)), AABB(Vector3(-11.5, 0, 4.5), Vector3(8, 3.4, 7))]
	hum_points = [Vector3(10.5, 0.6, -1.8), Vector3(-10.5, 0.6, 1.8)]  # generators by the HQ and the barracks
	test_points = {"courtyard": Vector3(0, 0, 0), "tower_top": Vector3(-9.5, 3.0, -9.5)}


func half_size() -> float:
	return HALF_SIZE


static func _twin(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, -p.z)


func _cover2(size: Vector3, pos: Vector3, kind: String, occluder := false) -> void:
	cover(size, pos, LevelKit.mat(kind), occluder)
	cover(size, _twin(pos), LevelKit.mat(kind), occluder)


func _block2(size: Vector3, pos: Vector3, kind: String, occluder := false) -> void:
	block(size, pos, LevelKit.mat(kind), Vector3.ZERO, occluder)
	block(size, _twin(pos), LevelKit.mat(kind), Vector3.ZERO, occluder)


func _prop2(name: String, pos: Vector3, scale: float, yaw: float, tint := Color(0, 0, 0, 0)) -> void:
	prop(name, pos, scale, yaw, tint)
	prop(name, _twin(pos), scale, yaw + PI, tint)


# --- The layout ----------------------------------------------------------------------

func _build() -> void:
	var g := nav_region
	# Ground: dirt roads (north-south, east-west) and the forest floor between them.
	LevelKit.block(g, Vector3(6, 1, 92), Vector3(0, -0.5, 0), LevelKit.mat("dirt_road"))
	for sx in [-1.0, 1.0]:
		LevelKit.block(g, Vector3(43, 1, 6), Vector3(sx * 24.5, -0.5, 0), LevelKit.mat("dirt_road"))
		for sz in [-1.0, 1.0]:
			LevelKit.block(g, Vector3(43, 1, 43), Vector3(sx * 24.5, -0.5, sz * 24.5), LevelKit.mat("forest_floor"))
	# The palisade.
	var logs := LevelKit.mat("planks")
	for side in [-1.0, 1.0]:
		block(Vector3(0.6, 3.5, 81.2), Vector3(side * (HALF_SIZE + 0.3), 1.75, 0), logs, Vector3.ZERO, true)
		block(Vector3(81.2, 3.5, 0.6), Vector3(0, 1.75, side * (HALF_SIZE + 0.3)), logs, Vector3.ZERO, true)
	outer_ground("forest_floor")
	_outpost()
	_buildings()
	_towers()
	_sheds()
	_woods()
	_paint_ground()


## The outpost's fence (waist-high planks, a gate on each road), the courtyard's
## sandbags and flagpole, the radio masts and generators.
func _outpost() -> void:
	for s in [-1.0, 1.0]:
		cover(Vector3(9.5, 1.2, 0.3), Vector3(s * 8.25, 0.6, -13), LevelKit.mat("planks"))
		cover(Vector3(9.5, 1.2, 0.3), Vector3(s * 8.25, 0.6, 13), LevelKit.mat("planks"))
		cover(Vector3(0.3, 1.2, 9.5), Vector3(-13, 0.6, s * 8.25), LevelKit.mat("planks"))
		cover(Vector3(0.3, 1.2, 9.5), Vector3(13, 0.6, s * 8.25), LevelKit.mat("planks"))
	_cover2(Vector3(3.0, 0.9, 0.7), Vector3(0.0, 0.45, -3.6), "sandbag")
	_cover2(Vector3(0.7, 0.9, 2.4), Vector3(3.8, 0.45, 1.2), "sandbag")
	cover(Vector3(0.2, 8.0, 0.2), Vector3(0, 4.0, 0), LevelKit.mat("metal"))  # the flagpole
	_cover2(Vector3(0.5, 14.0, 0.5), Vector3(12.2, 7.0, -12.2), "metal", false)  # radio masts
	_prop2("generator", Vector3(10.5, 0, -1.8), 2.4, 1.57)


## The HQ (north-east corner of the outpost) and the barracks (its twin, south-west):
## 8 x 7 m, plank walls 3.4 m high, a roof, a door in two sides; crates inside.
func _buildings() -> void:
	var h := 3.4
	var y := h * 0.5
	var t := 0.3
	_cover2(Vector3(8.3, h, t), Vector3(7.5, y, -11.5), "planks", true)
	_cover2(Vector3(t, h, 7.3), Vector3(11.5, y, -8.0), "planks", true)
	_cover2(Vector3(3.0, h, t), Vector3(5.0, y, -4.5), "planks", true)
	_cover2(Vector3(3.0, h, t), Vector3(10.0, y, -4.5), "planks", true)
	_cover2(Vector3(t, h, 2.5), Vector3(3.5, y, -10.25), "planks", true)
	_cover2(Vector3(t, h, 2.5), Vector3(3.5, y, -5.75), "planks", true)
	_block2(Vector3(2.0, h - 2.4, t), Vector3(7.5, 2.4 + (h - 2.4) * 0.5, -4.5), "planks")
	_block2(Vector3(t, h - 2.4, 2.0), Vector3(3.5, 2.4 + (h - 2.4) * 0.5, -8.0), "planks")
	_block2(Vector3(8.6, 0.3, 7.6), Vector3(7.5, h + 0.15, -8.0), "metal", true)
	_prop2("crate", Vector3(9.6, 0, -10.0), 1.9, 0.2, OLIVE_DRAB)
	_prop2("barrel", Vector3(10.6, 0, -5.6), 3.2, 0.0)


## Two guard towers (north-west and south-east corners of the outpost): a 3 x 3 m
## platform 3 m up on posts, parapets, stairs up from the courtyard side.
func _towers() -> void:
	var c := Vector3(-9.5, 0, -9.5)
	_block2(Vector3(3.0, 0.3, 3.0), Vector3(c.x, 2.85, c.z), "planks")
	for dx in [-1.35, 1.35]:
		for dz in [-1.35, 1.35]:
			_cover2(Vector3(0.3, 2.7, 0.3), Vector3(c.x + dx, 1.35, c.z + dz), "bark")
	_block2(Vector3(3.0, 0.9, 0.15), Vector3(c.x, 3.45, c.z - 1.45), "planks")
	_block2(Vector3(0.15, 0.9, 3.0), Vector3(c.x - 1.45, 3.45, c.z), "planks")
	_block2(Vector3(0.15, 0.9, 3.0), Vector3(c.x + 1.45, 3.45, c.z), "planks")
	LevelKit.stairs(nav_region, Vector3(c.x, 0, c.z + 1.5 + 12 * 0.4), Vector3.FORWARD, 12, 0.25, 0.4, 1.2, LevelKit.mat("planks"))
	LevelKit.stairs(nav_region, _twin(Vector3(c.x, 0, c.z + 1.5 + 12 * 0.4)), Vector3.BACK, 12, 0.25, 0.4, 1.2, LevelKit.mat("planks"))


## Storage sheds by the roads: west (zone A, north of the road) and its twin east
## (zone C, south of the road): three walls and a roof, open to the road; crates, and a
## container (west) or a truck (east) of the same size beside it.
func _sheds() -> void:
	var h := 3.2
	_cover2(Vector3(7.0, h, 0.3), Vector3(-26.5, h * 0.5, -9.0), "planks", true)
	_cover2(Vector3(0.3, h, 4.0), Vector3(-30.0, h * 0.5, -7.0), "planks", true)
	_cover2(Vector3(0.3, h, 4.0), Vector3(-23.0, h * 0.5, -7.0), "planks", true)
	_block2(Vector3(7.4, 0.25, 4.6), Vector3(-26.5, h + 0.12, -7.0), "metal")
	_prop2("crate", Vector3(-28.4, 0, -7.6), 1.9, 0.5, OLIVE_DRAB)
	_prop2("barrels", Vector3(-24.6, 0, -7.8), 2.4, 0.0)
	cover(Vector3(6.0, 2.6, 2.4), Vector3(-20.0, 1.3, 5.6), LevelKit.mat("container_green"), true)
	prop("truck_flat", Vector3(20.0, 0, -5.8), 1.0, 1.57)
	_cover2(Vector3(2.4, 0.9, 0.7), Vector3(-26.0, 0.45, 3.6), "sandbag")


## The woods in the corners: pines (trunk colliders), boulders and fallen logs, placed
## by a fixed seed in the north half and twinned into the south half.
func _woods() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var keep_clear := all_spawns()
	var tries := 0
	var trees := []
	while trees.size() < 26 and tries < 2000:
		tries += 1
		var p := Vector3(rng.randf_range(-38.0, 38.0), 0, rng.randf_range(-38.0, -14.5))
		if absf(p.x) < 6.0 or (absf(p.x) < 16.0 and p.z > -15.0):
			continue  # the north road, and the outpost's fence
		if _near_any(p, keep_clear, SPAWN_CLEARANCE) or _near_any(p, trees, 3.2) or _near_any(p, zones.values(), 7.0):
			continue
		if p.x < -21.0 and p.z > -11.0:
			continue  # the west shed
		trees.append(p)
	for p in trees:
		var height := rng.randf_range(9.0, 15.0)
		var variant := rng.randi_range(0, Conifer.VARIANTS - 1)
		for q in [p, _twin(p)]:
			inner_trees.append([q, height, variant])
			# The trunk: a thin collider (cover from bullets, and a hole in the navigation
			# mesh); the tree mesh (_dress) draws it.
			_hide_mesh(block(Vector3(0.5, 3.0, 0.5), q + Vector3(0, 1.5, 0), LevelKit.mat("bark")))
	# Boulders and fallen logs: cover in the woods.
	var placed := []
	tries = 0
	while placed.size() < 9 and tries < 2000:
		tries += 1
		var p := Vector3(rng.randf_range(-36.0, 36.0), 0, rng.randf_range(-36.0, -6.0))
		if absf(p.x) < 6.0 or absf(p.z) < 5.0 or (absf(p.x) < 15.5 and p.z > -15.5):
			continue
		if _near_any(p, keep_clear, 5.0) or _near_any(p, trees, 2.4) or _near_any(p, placed, 6.0) or _near_any(p, zones.values(), 6.0):
			continue
		if p.x < -21.0 and p.z > -11.0:
			continue
		placed.append(p)
	for i in placed.size():
		var p: Vector3 = placed[i]
		if i % 3 == 2:
			# A fallen log.
			var yaw := rng.randf() * PI
			for q in [p, _twin(p)]:
				_hide_mesh(block(Vector3(4.2, 0.7, 0.7), q + Vector3(0, 0.35, 0), LevelKit.mat("bark"), Vector3(0, yaw, 0)))
				_obstacles.append([q + Vector3(0, 0.35, 0), Vector3(3.0, 0.7, 3.0)])
				var log := MeshInstance3D.new()
				var cyl := CylinderMesh.new()
				cyl.top_radius = 0.36
				cyl.bottom_radius = 0.4
				cyl.height = 4.2
				cyl.radial_segments = 10
				log.mesh = cyl
				log.material_override = LevelKit.mat("bark")  # (the style switch textures it)
				log.position = q + Vector3(0, 0.36, 0)
				log.rotation = Vector3(0, yaw, PI * 0.5)
				log.set_meta("log_yaw", yaw)  # (Phase 23: a scanned trunk in the upgraded look)
				add_child(log)
		else:
			var size := Vector3(rng.randf_range(1.6, 2.6), rng.randf_range(1.0, 1.6), rng.randf_range(1.4, 2.4))
			for q in [p, _twin(p)]:
				var body := cover(size, q + Vector3(0, size.y * 0.5, 0), _boulder_proxy_material())
				body.set_meta("boulder", true)
				_hide_mesh(body)
				boulders.append([q + Vector3(0, size.y * 0.5, 0), size])


## Phase 23: a door on each building's side doorway (the front stays open), small high
## windows on the buildings' back walls, a lamp over each front door that can be shot
## out, crates on the courtyard's sandbags.
func _add_interactive() -> void:
	for twin in [false, true]:
		var t := func(p: Vector3) -> Vector3: return _twin(p) if twin else p
		var along := Vector3.FORWARD if twin else Vector3.BACK
		interactive.add_door(Vector3(2.0, 2.4, 0.08), t.call(Vector3(3.5, 0, -9.0)), along)
		for x in [5.5, 9.5]:
			interactive.add_glass(Vector2(1.0, 0.55), t.call(Vector3(x, 2.55, -11.68)), Vector3.FORWARD if not twin else Vector3.BACK)
		var light := OmniLight3D.new()
		light.position = t.call(Vector3(7.5, 2.75, -4.1))
		light.omni_range = 7.0
		light.light_energy = 0.8
		light.light_color = Color(1.0, 0.84, 0.6)
		add_child(light)
		interactive.add_lamp(t.call(Vector3(7.5, 2.95, -4.3)), light, Vector3(0.3, 0.2, 0.3))


## Phase 23: the ground's mask (environment_kit.gd GROUNDS): R the dirt roads, G the
## muddy verges and hollows (where puddles form in rain), nothing painted elsewhere
## (the forest floor and its leaf litter follow the noise).
func _paint_ground() -> void:
	var painter := EnvironmentKit.mask_painter(512, Rect2(-48, -48, 96, 96))
	var verge := Color(0, 1, 0)
	painter.paint(Rect2(-4.4, -46, 8.8, 92), verge)
	painter.paint(Rect2(-46, -4.4, 92, 8.8), verge)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 23
	for i in 14:
		var c := Vector2(rng.randf_range(-36, 36), rng.randf_range(-36, 36))
		var s := rng.randf_range(2.0, 4.5)
		painter.paint(Rect2(c.x - s * 0.5, c.y - s * 0.35, s, s * 0.7), verge)
		painter.paint(Rect2(-c.x - s * 0.5, -c.y - s * 0.35, s, s * 0.7), verge)
	var road := Color(1, 0, 0)
	painter.paint(Rect2(-3, -46, 6, 92), road)
	painter.paint(Rect2(-46, -3, 92, 6), road)
	EnvironmentKit.set_ground_mask("woodland", painter.image, painter.rect)


## A collider whose own box isn't drawn (a mesh over it is).
static func _hide_mesh(body: Node) -> void:
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		mi.visible = false
		mi.set_meta("dressing", true)  # (the style switch leaves it alone)


static var _proxy_mat: StandardMaterial3D


## Boulder colliders draw nothing themselves: the rock mesh over them does (_dress).
static func _boulder_proxy_material() -> StandardMaterial3D:
	if _proxy_mat == null:
		_proxy_mat = StandardMaterial3D.new()
		_proxy_mat.resource_name = "boulder_proxy"
		_proxy_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_proxy_mat.albedo_color = Color(0, 0, 0, 0)
	return _proxy_mat


static func _near_any(p: Vector3, points: Array, r: float) -> bool:
	for q in points:
		if Vector2(p.x - q.x, p.z - q.z).length() < r:
			return true
	return false


func _add_pickups() -> void:
	launcher_pickup = Pickup.new()
	launcher_pickup.name = "LauncherPickup"
	launcher_pickup.weapon_id = "launcher"
	launcher_pickup.position = Vector3(1.6, 0, -1.6)
	add_child(launcher_pickup)


# --- Look ----------------------------------------------------------------------------

## Mist in the trees, a low warm sun through it.
func adjust_atmosphere(env: Environment, sun: DirectionalLight3D) -> void:
	env.fog_light_color = Color(0.58, 0.64, 0.62)
	env.fog_density = 0.0075
	env.fog_sky_affect = 0.6
	env.ambient_light_energy = 0.4
	env.ambient_light_color = Color(0.5, 0.56, 0.5)
	sun.rotation = Vector3(deg_to_rad(-34.0), deg_to_rad(58.0), 0.0)
	sun.light_energy = 0.8
	sun.light_color = Color(1.0, 0.92, 0.8)


## Trees (both styles: they are where the trunk colliders are), boulder meshes over
## their colliders, the forest outside the palisade, and in the upgraded look mossy
## rocks and stumps (Poly Haven) outside and along the palisade.
func _dress(pending: bool) -> void:
	for n in ["Dressing", "Trees"]:
		var old := get_node_or_null(n)
		if old != null:
			remove_child(old)
			old.queue_free()
	var upgraded := Graphics.style() == "upgraded" and not pending
	var bark: Material = EnvironmentKit.mat("bark", LevelKit.mat("bark").albedo_color) if upgraded else LevelKit.mat("bark")
	var trees := Node3D.new()
	trees.name = "Trees"
	add_child(trees)
	var p := Graphics.preset()
	# Pines grouped by variant, and by whether they cast shadows: those inside the
	# palisade and just outside it do (on presets with plant shadows); the far forest
	# never does (its shadows fall outside the map, and cost a pass per cascade).
	var by_variant := {}
	for t in inner_trees:
		var v: int = t[2]
		if not by_variant.has(v):
			by_variant[v] = []
		by_variant[v].append(Transform3D(Basis.from_euler(Vector3(0, fposmod(t[0].x * 2.3 + t[0].z, TAU), 0)).scaled(Vector3.ONE * float(t[1])), t[0]))
	# The forest beyond the palisade: denser on the higher presets.
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 7
	var outer := int(lerpf(160.0, 420.0, clampf(float(p.plant_range) / 650.0, 0.0, 1.0)))
	for i in outer:
		var a := rng.randf() * TAU
		var r := rng.randf_range(42.0, 78.0)
		var pos := Vector3(cos(a) * r, 0, sin(a) * r)
		if maxf(absf(pos.x), absf(pos.z)) < 41.5:
			continue
		var v := rng.randi_range(0, Conifer.VARIANTS - 1)
		var key := v + (Conifer.VARIANTS if r > SHADOW_RING else 0)  # (far: no shadows)
		if not by_variant.has(key):
			by_variant[key] = []
		by_variant[key].append(Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)).scaled(Vector3.ONE * rng.randf_range(10.0, 18.0)), pos))
	for key in by_variant:
		var v: int = int(key) % Conifer.VARIANTS
		var shadows: bool = bool(p.plant_shadows) and int(key) < Conifer.VARIANTS
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Conifer.mesh(v, bark)
		mm.instance_count = by_variant[key].size()
		for i in by_variant[key].size():
			mm.set_instance_transform(i, by_variant[key][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Pines%d%s" % [v, "" if shadows else "_far"]
		mmi.multimesh = mm
		if upgraded and (bool(p.get("ssr", false)) or int(key) < Conifer.VARIANTS):
			# Phase 23: branch cards (near trees always; the far forest on High and Ultra).
			mm.mesh = Conifer.mesh_cards(v, bark, EnvironmentKit.env_dir())
		mmi.visibility_range_end = float(p.plant_range)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.set_meta("dressing", true)
		trees.add_child(mmi)
	# Boulders: a rough rock mesh over each collider.
	var rock_rng := RandomNumberGenerator.new()
	rock_rng.seed = SEED + 3
	var rock_mat: Material = EnvironmentKit.rock_material() if upgraded else LevelKit.mat("concrete")
	for b in boulders:
		var mi := MeshInstance3D.new()
		mi.mesh = EnvironmentKit.rock_mesh(rock_rng, 2)
		mi.material_override = rock_mat
		mi.scale = (b[1] as Vector3) * Vector3(1.12, 1.3, 1.12)
		mi.position = (b[0] as Vector3) - Vector3(0, (b[1] as Vector3).y * 0.12, 0)
		mi.set_meta("dressing", true)
		trees.add_child(mi)

	# Phase 23: the fallen logs as a scanned trunk (the cylinder in the classic look).
	for log in get_children():
		if log is MeshInstance3D and log.has_meta("log_yaw"):
			log.visible = not upgraded
	var root := Node3D.new()
	root.name = "Dressing"
	add_child(root)
	if not upgraded:
		return
	_forest_floor(root, rng)
	var props := {"rock_moss_set_01": [], "rock_moss_set_02": [], "tree_stump_01": []}
	for i in int(PROPS_BY_QUALITY.get(Graphics.quality(), 30)):
		var a := rng.randf() * TAU
		var r := rng.randf_range(43.0, 60.0)
		var pos := Vector3(cos(a) * r, 0, sin(a) * r)
		if maxf(absf(pos.x), absf(pos.z)) < 41.5:
			continue
		var key: String = ["rock_moss_set_01", "rock_moss_set_02", "tree_stump_01"][i % 3]
		props[key].append(Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)).scaled(Vector3.ONE * rng.randf_range(1.2, 2.2)), pos))
	for key in props:
		_models(root, key, props[key], float(p.plant_range) * 0.4)


## Phase 23: the forest floor inside the palisade: ferns and dry branches in the woods
## (not on the roads, round the spawns or in the zones; visual only, nothing you can
## stand on or hide behind), and the fallen logs as scanned trunks.
func _forest_floor(root: Node3D, rng: RandomNumberGenerator) -> void:
	var p := Graphics.preset()
	var range_m := float(p.detail_range) * 1.6
	var logs := []
	for log in get_children():
		if log is MeshInstance3D and log.has_meta("log_yaw"):
			logs.append(log)
	var trunk_box: AABB = EnvironmentKit.model_aabb("dead_tree_trunk")
	var long_x := trunk_box.size.x >= trunk_box.size.z
	var trunk_len := maxf(trunk_box.size.x, trunk_box.size.z)
	var xforms := []
	for log in logs:
		var s := 4.4 / maxf(trunk_len, 0.1)
		var yaw := float(log.get_meta("log_yaw")) + (0.0 if long_x else PI * 0.5)
		var c := Basis.from_euler(Vector3(0, yaw, 0)) * (trunk_box.get_center() * s)
		xforms.append(Transform3D(Basis.from_euler(Vector3(0, yaw, 0)).scaled(Vector3.ONE * s),
				Vector3(log.position.x - c.x, 0.0, log.position.z - c.z)))
	_models(root, "dead_tree_trunk", xforms, float(p.plant_range) * 0.4)
	var keep_clear := all_spawns()
	var ferns := []
	var branches := []
	var count := int(90 * float(p.grass))
	var tries := 0
	while ferns.size() + branches.size() < count and tries < count * 20:
		tries += 1
		var q := Vector3(rng.randf_range(-38.0, 38.0), 0, rng.randf_range(-38.0, -6.0))
		if absf(q.x) < 4.5 or absf(q.z) < 4.5 or (absf(q.x) < 16.0 and q.z > -15.0):
			continue  # the roads and the outpost
		if _near_any(q, keep_clear, 3.0) or _near_any(q, zones.values(), 6.0):
			continue
		var list: Array = ferns if rng.randf() < 0.65 else branches
		var sc := rng.randf_range(0.8, 1.4) if list == ferns else rng.randf_range(0.9, 1.3)
		for w in [q, _twin(q)]:
			list.append(Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)).scaled(Vector3.ONE * sc), w))
	_models(root, "fern_02", ferns, range_m)
	_models(root, "dry_branches_medium_01", branches, range_m * 0.8)


## Copies of a Poly Haven model (Godot's automatic LOD; hidden beyond `range_m`).
func _models(root: Node3D, model: String, xforms: Array, range_m: float) -> void:
	var path: String = EnvironmentKit.prop_model_path(model)
	if not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	for x: Transform3D in xforms:
		var inst: Node3D = scene.instantiate()
		inst.transform = x
		inst.set_meta("dressing", true)
		for gi: GeometryInstance3D in inst.find_children("*", "GeometryInstance3D", true, false):
			gi.visibility_range_end = range_m
			gi.visibility_range_end_margin = 4.0
			gi.set_meta("dressing", true)
		root.add_child(inst)
