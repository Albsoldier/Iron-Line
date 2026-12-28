## The Compound's upgraded environment, Phase 9 (docs/PHASE_9_ENVIRONMENT_UPGRADE.md):
## physically based materials for its blocks, a blended terrain material for its
## ground, and "dressing": grass tufts, pebbles, the land outside the walls, quiver
## trees, dead trunks, bushes and boulders. All Poly Haven, CC0.
##
## Two asset sets (graphics.gd platform()): Windows, the primary platform, uses
## textures/env_hq (2K PBR with ambient occlusion, 4K for the two main ground layers)
## and models/nature_hq (Poly Haven's models at full detail, with Godot's automatic
## LOD), switching to the simplified models/nature copies far away. The browser uses
## textures/env (1K/512) and the simplified models only.
##
## Visual only. The dressing has no physics bodies at all, so collision, shots, the
## navigation mesh (baked from colliders) and spawns are exactly as before; blocks
## keep their colliders and only change material. Every placement is seeded, so
## every computer shows the same scene. Static helpers, like level_kit.gd.
extends RefCounted

const Graphics := preload("res://scripts/graphics.gd")

## Plants and rocks outside: model names (models/nature_hq/<name>.glb at full detail,
## models/nature/<name>.glb simplified), and the height range they're scaled to (m).
const PLANTS := {
	"quiver": [["quiver_tree_01", "quiver_tree_02"], 3.5, 6.5],
	"trunk": [["dead_quiver_trunk"], 1.6, 2.8],
	"bush": [["wild_rooibos_bush"], 0.6, 1.3],
	"boulder": [["namaqualand_boulder_02", "namaqualand_boulder_04", "rock_07"], 0.6, 3.2],
}
## Block kind (level_kit.gd COLORS) -> [texture set, metres per copy, albedo tint
## (multiplies the texture), metallic, roughness scale, and optionally the specular level (default 0.5)].
const KINDS := {
	"concrete": ["concrete_wall_003", 3.0, Color(0.64, 0.62, 0.58), 0.0, 1.0],
	"concrete_dark": ["preconcrete_wall_001", 4.0, Color(0.74, 0.72, 0.68), 0.0, 1.0],
	"barrier": ["concrete_wall_003", 2.2, Color(0.76, 0.75, 0.71), 0.0, 1.0],
	"metal": ["rusty_metal_02", 2.0, Color(0.78, 0.78, 0.78), 0.55, 1.0],
	"sandbag": ["withered_grass", 1.4, Color(0.66, 0.6, 0.5), 0.0, 1.0],
	"container_green": ["worn_corrugated_iron", 2.6, Color(0.55, 0.72, 0.5), 0.35, 0.9],
	"container_red": ["worn_corrugated_iron", 2.6, Color(0.95, 0.5, 0.4), 0.35, 0.9],
	"container_blue": ["worn_corrugated_iron", 2.6, Color(0.5, 0.65, 0.9), 0.35, 0.9],
	"container_tan": ["worn_corrugated_iron", 2.6, Color(1.0, 0.86, 0.6), 0.35, 0.9],
	# Phase 13: Industrial District
	"asphalt": ["asphalt_02", 4.0, Color(0.52, 0.52, 0.54), 0.0, 1.0, 0.3],
	# (polished concrete: a low specular level, or it mirrors the sky)
	"yard": ["concrete_floor_worn_001", 4.0, Color(0.8, 0.76, 0.68), 0.0, 1.0, 0.12],
	"brick": ["factory_brick", 3.0, Color(0.88, 0.84, 0.8), 0.0, 1.0],
	"cladding": ["box_profile_metal_sheet", 2.5, Color(0.6, 0.64, 0.68), 0.3, 0.9],
	"steel": ["metal_plate", 2.0, Color(0.82, 0.82, 0.82), 0.6, 0.9],
	# Phase 13: Woodland Outpost
	"forest_floor": ["forest_ground_04", 4.0, Color(0.56, 0.58, 0.48), 0.0, 1.0],
	"dirt_road": ["brown_mud_leaves_01", 3.0, Color(0.7, 0.66, 0.6), 0.0, 1.0],
	"planks": ["weathered_planks", 2.0, Color(0.86, 0.8, 0.74), 0.0, 1.0],
	"bark": ["pine_bark", 1.2, Color(0.9, 0.86, 0.82), 0.0, 1.0],
}
## Phase 23: blended ground (shaders/ground_blend.gdshader) for these block kinds:
## the layers [base, patch, path, accent] (Poly Haven sets), metres per copy, tints,
## roughness, how much is patches and accent noise. The map paints the mask
## (set_ground_mask). Kinds of one map share one material.
const GROUNDS := {
	"woodland": {"kinds": ["forest_floor", "dirt_road"],
			"layers": ["forest_ground_04", "forest_leaves_02", "brown_mud_leaves_01", "mud_forest"],
			"metres": Vector4(4.0, 3.0, 3.0, 3.2), "patch_amount": 0.5, "accent_noise": 0.35,
			"tints": [Color(0.62, 0.64, 0.54), Color(0.78, 0.72, 0.62), Color(0.72, 0.68, 0.62), Color(0.66, 0.62, 0.56)],
			"roughness": Vector4(0.96, 0.92, 0.94, 0.9)},
	"industrial": {"kinds": ["asphalt", "yard"],
			"layers": ["concrete_floor_worn_001", "road_damaged", "asphalt_02", "gravel_concrete"],
			"metres": Vector4(4.0, 5.0, 4.0, 3.0), "patch_amount": 0.32, "accent_noise": 0.2,
			"tints": [Color(0.8, 0.76, 0.68), Color(0.62, 0.62, 0.64), Color(0.55, 0.55, 0.57), Color(0.78, 0.76, 0.72)],
			"roughness": Vector4(0.86, 0.92, 0.95, 0.94)},
}

## Which block kinds and models each map's upgraded look needs (Phase 13): a map waits
## only for its own assets.
const MAP_KINDS := {
	"compound": ["concrete", "concrete_dark", "barrier", "metal", "sandbag", "container_green", "container_red", "container_blue", "container_tan"],
	"industrial": ["concrete", "concrete_dark", "barrier", "metal", "sandbag", "container_green", "container_red", "container_blue", "container_tan",
			"asphalt", "yard", "brick", "cladding", "steel"],
	"woodland": ["concrete", "barrier", "metal", "sandbag", "container_green", "forest_floor", "dirt_road", "planks", "bark"],
}
const MAP_MODELS := {
	"compound": ["ammo_box", "portable_generator", "portable_searchlight", "cement_bag"],
	"industrial": ["street_lamp_02", "concrete_road_barrier_02", "barrel_03", "old_tyre", "propane_tank",
			"utility_box_01", "utility_box_02", "metal_trash_can", "fire_hydrant", "security_light", "exterior_aircon_unit",
			"covered_car", "cement_bag", "rusted_wheel_rim_01", "industrial_caged_sconce"],
	"woodland": ["rock_moss_set_01", "rock_moss_set_02", "tree_stump_01",
			"fern_02", "dry_branches_medium_01", "dead_tree_trunk", "tree_stump_02", "security_light"],
}
## The play area's half size (the inside of the perimeter wall) and the ground block's.
const HALF := 30.0
const GROUND_HALF := 35.0
const SEED := 7031

static var _mats := {}
static var _terrains := {}  # platform + inner/outer -> ShaderMaterial
static var _heights := {}  # model path -> height of its bounds
## Loaded models, kept for the next match (the full-detail ones take seconds to load;
## a few hundred MB on Windows is fine).
static var _scenes := {}
static var _noise: Image
static var _noise_tex: ImageTexture
static var _quality_built := ""


# --- Materials ------------------------------------------------------------------------

## The texture folder for this platform.
static func env_dir() -> String:
	return "res://textures/env_hq/" if Graphics.high_detail() else "res://textures/env/"

## The upgraded material for a block kind, or null if the kind keeps its classic one
## (wood crates, paint).
static func mat(kind: String, colour: Color) -> Material:
	if kind == "ground":
		return terrain_material()
	for map in GROUNDS:
		if kind in GROUNDS[map].kinds and _ground_masks.has(map):
			return ground_material(map)
	if not KINDS.has(kind):
		return null
	var key := Graphics.platform() + "/" + kind
	if _mats.has(key):
		return _mats[key]
	var k: Array = KINDS[kind]
	var m := StandardMaterial3D.new()
	m.resource_name = kind
	var set_name: String = k[0]
	var dir := env_dir()
	m.albedo_texture = load(dir + set_name + "_albedo.jpg")
	m.albedo_color = k[2]
	m.normal_enabled = bool(Graphics.preset().terrain_normals)
	m.normal_texture = load(dir + set_name + "_normal.jpg")
	if Graphics.high_detail():
		# ARM: ambient occlusion (R), roughness (G), metal (B; the kind's value is used).
		var arm: Texture2D = load(dir + set_name + "_arm.jpg")
		m.ao_enabled = true
		m.ao_texture = arm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.ao_light_affect = 0.3
		m.roughness_texture = arm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	else:
		m.roughness_texture = load(dir + set_name + "_rough.jpg")
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness = float(k[4])
	m.metallic = float(k[3])
	m.metallic_specular = float(k[5]) if k.size() > 5 else 0.5  # (optional sixth value)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true  # the same scale on every box, whatever its size
	m.uv1_scale = Vector3.ONE / float(k[1])
	m.uv1_triplanar_sharpness = 4.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m


## Phase 23: the map's ground mask (R roads and paths, G hollows and edges, B painted
## lines), painted by the map when it is built, over `rect` (x, z, width, depth).
static var _ground_masks := {}
static var _grounds := {}


static func set_ground_mask(map: String, image: Image, rect: Rect2) -> void:
	var tex := ImageTexture.create_from_image(image)
	_ground_masks[map] = [tex, rect]
	var key := Graphics.platform() + "/" + map
	if _grounds.has(key):
		_grounds[key].set_shader_parameter("mask_tex", tex)
		_grounds[key].set_shader_parameter("mask_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))


## The blended ground material of `map` (GROUNDS): one per map and platform.
static func ground_material(map: String) -> ShaderMaterial:
	var key := Graphics.platform() + "/" + map
	if _grounds.has(key):
		return _grounds[key]
	noise_image()
	var g: Dictionary = GROUNDS[map]
	var m := ShaderMaterial.new()
	m.resource_name = String(g.kinds[0])
	m.shader = load("res://shaders/ground_blend.gdshader")
	var names := ["base", "patch", "path", "accent"]
	for i in 4:
		m.set_shader_parameter(names[i] + "_tex", load(env_dir() + String(g.layers[i]) + "_albedo.jpg"))
		m.set_shader_parameter(names[i] + "_nrm", load(env_dir() + String(g.layers[i]) + "_normal.jpg"))
		m.set_shader_parameter(names[i] + "_tint", g.tints[i])
	m.set_shader_parameter("metres", g.metres)
	m.set_shader_parameter("roughness4", g.roughness)
	m.set_shader_parameter("patch_amount", float(g.patch_amount))
	m.set_shader_parameter("accent_noise", float(g.accent_noise))
	m.set_shader_parameter("noise_tex", _noise_tex)
	if _ground_masks.has(map):
		var r: Rect2 = _ground_masks[map][1]
		m.set_shader_parameter("mask_tex", _ground_masks[map][0])
		m.set_shader_parameter("mask_rect", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	_apply_ground_quality(m)
	_grounds[key] = m
	return m


static func _apply_ground_quality(m: ShaderMaterial) -> void:
	var p := Graphics.preset()
	m.set_shader_parameter("use_normals", bool(p.terrain_normals))
	m.set_shader_parameter("detile", bool(p.terrain_detile))


## A mask image for set_ground_mask: `size` pixels over `rect`. paint(rect, colour)
## through the returned painter fills world rectangles (x, z, width, depth).
static func mask_painter(size: int, rect: Rect2) -> MaskPainter:
	return MaskPainter.new(size, rect)


class MaskPainter extends RefCounted:
	var image: Image
	var rect: Rect2
	var _scale: float

	func _init(size: int, r: Rect2) -> void:
		image = Image.create(size, size, false, Image.FORMAT_RGB8)
		image.fill(Color(0, 0, 0))
		rect = r
		_scale = float(size) / r.size.x

	## Fills world rectangle `r` (x, z, width, depth) with `c`.
	func paint(r: Rect2, c: Color) -> void:
		var px := Rect2i(int(floor((r.position.x - rect.position.x) * _scale)), int(floor((r.position.y - rect.position.y) * _scale)),
				maxi(int(ceil(r.size.x * _scale)), 1), maxi(int(ceil(r.size.y * _scale)), 1))
		image.fill_rect(px.intersection(Rect2i(Vector2i.ZERO, image.get_size())), c)


## The shared noise as a texture (Phase 23: the weather's clouds use it too).
static func noise_texture() -> ImageTexture:
	noise_image()
	return _noise_tex


## A seamless noise image shared by the terrain shader and the dressing placement, so
## grass grows where the ground shows grass. R: patches, G: breakup, B: brightness.
static func noise_image() -> Image:
	if _noise != null:
		return _noise
	var size := 256
	var layers := []
	for i in 3:
		var n := FastNoiseLite.new()
		n.seed = SEED + i * 101
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = [0.012, 0.03, 0.05][i]
		n.fractal_octaves = [4, 3, 2][i]
		layers.append(n.get_seamless_image(size, size, false, false, 0.1, true))
	_noise = Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			_noise.set_pixel(x, y, Color(layers[0].get_pixel(x, y).r, layers[1].get_pixel(x, y).r, layers[2].get_pixel(x, y).r))
	_noise_tex = ImageTexture.create_from_image(_noise)
	return _noise


## The noise at a world position, bilinear and wrapping like the shader's texture().
static func noise_at(p: Vector2, scale: float) -> Color:
	var img := noise_image()
	var size := img.get_width()
	var u := p * scale * size - Vector2(0.5, 0.5)
	var x0 := floori(u.x)
	var y0 := floori(u.y)
	var fx := u.x - x0
	var fy := u.y - y0
	var c00 := img.get_pixel(posmod(x0, size), posmod(y0, size))
	var c10 := img.get_pixel(posmod(x0 + 1, size), posmod(y0, size))
	var c01 := img.get_pixel(posmod(x0, size), posmod(y0 + 1, size))
	var c11 := img.get_pixel(posmod(x0 + 1, size), posmod(y0 + 1, size))
	return c00.lerp(c10, fx).lerp(c01.lerp(c11, fx), fy)


## Ground layer weights inside the Compound: {gravel, grass, rock} (dirt is the rest).
## The same formulas as the terrain shader's `compound_weights()`.
static func ground_weights(p: Vector2) -> Dictionary:
	var n1 := noise_at(p, 1.0 / 80.0).r
	var n2 := noise_at(p * 2.7 + Vector2(40, 40), 1.0 / 80.0).g
	var path := minf(_seg_dist(p, Vector2(0, 28), Vector2(0, -28)), _seg_dist(p, Vector2(-28, 0), Vector2(28, 0)))
	var q := Vector2(maxf(absf(p.x) - 6.0, 0.0), maxf(absf(p.y) - 6.0, 0.0))
	var near := minf(path - n2 * 1.5, q.length() - 0.5)
	var gravel := 1.0 - smoothstep(1.2, 3.8, near)
	var wall := HALF - maxf(absf(p.x), absf(p.y))
	var grass := maxf(smoothstep(0.55, 0.72, n1), (1.0 - smoothstep(1.0, 4.0, wall)) * smoothstep(0.35, 0.6, n1))
	grass *= 1.0 - gravel
	var rock := smoothstep(0.66, 0.8, n2) * (1.0 - gravel) * (1.0 - grass)
	return {"gravel": gravel, "grass": grass, "rock": rock}


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()


static func terrain_material() -> ShaderMaterial:
	return _terrain_for(false)


static func _terrain_for(outer: bool) -> ShaderMaterial:
	var key := "%s/%s" % [Graphics.platform(), "outer" if outer else "inner"]
	if not _terrains.has(key):
		_terrains[key] = _make_terrain(outer)
	return _terrains[key]


static func _make_terrain(outer: bool) -> ShaderMaterial:
	noise_image()
	var m := ShaderMaterial.new()
	m.resource_name = "ground"
	m.shader = load("res://shaders/terrain.gdshader")
	var layers := {"dirt": "dry_ground_01", "gravel": "gravelly_sand", "grass": "withered_grass", "rock": "dry_ground_rocks"}
	for key in layers:
		m.set_shader_parameter(key + "_tex", load(env_dir() + layers[key] + "_albedo.jpg"))
		m.set_shader_parameter(key + "_nrm", load(env_dir() + layers[key] + "_normal.jpg"))
	m.set_shader_parameter("noise_tex", _noise_tex)
	m.set_shader_parameter("outer", outer)
	_apply_terrain_quality(m)
	return m


static func _apply_terrain_quality(m: ShaderMaterial) -> void:
	var p := Graphics.preset()
	# The land outside is far away: no normal maps or second copies there, whatever
	# the quality (they cost the most where it covers half the screen).
	var outer: bool = m.get_shader_parameter("outer")
	m.set_shader_parameter("use_normals", bool(p.terrain_normals) and not outer)
	m.set_shader_parameter("detile", bool(p.terrain_detile) and not outer)


## A quality change: the shared materials follow at once.
static func apply_quality() -> void:
	for key in _terrains:
		_apply_terrain_quality(_terrains[key])
	for key in _grounds:
		_apply_ground_quality(_grounds[key])
	for key in _mats:
		(_mats[key] as StandardMaterial3D).normal_enabled = bool(Graphics.preset().terrain_normals) or key.ends_with("_rock")


# --- Applying a style to a built level -------------------------------------------------

## Switches every block of `level` between its classic and upgraded material, by the
## material's name (level_kit.gd names them by kind). Colliders aren't touched.
static func apply_style(level: Node, classic_mat: Callable, pending := false) -> void:
	var upgraded := Graphics.style() == "upgraded" and not pending
	for mi: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
		var current := mi.material_override
		if current == null or mi.has_meta("dressing"):
			continue
		var kind := String(current.resource_name)
		if kind == "":
			continue
		var classic: Material = classic_mat.call(kind)
		var wanted: Material = classic
		if upgraded:
			var up := mat(kind, (classic as BaseMaterial3D).albedo_color if classic is BaseMaterial3D else Color.WHITE)
			if up != null:
				wanted = up
		if wanted != null and wanted != current:
			mi.material_override = wanted


# --- Dressing ---------------------------------------------------------------------------

## Builds (or rebuilds) the visual-only dressing of the Compound under `level`, for the
## current style and quality. `blockers`: AABBs (world) to keep clear (obstacles);
## `keep_clear`: points to keep clear (spawns).
static func dress_compound(level: Node3D, blockers: Array, keep_clear: Array, pending := false) -> Node3D:
	var old := level.get_node_or_null("Dressing")
	if old != null:
		level.remove_child(old)
		old.queue_free()
	var root := Node3D.new()
	root.name = "Dressing"
	level.add_child(root)
	if Graphics.style() != "upgraded" or pending:
		return root
	var p := Graphics.preset()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	_grass(root, rng, float(p.grass), float(p.detail_range), blockers, keep_clear)
	rng.seed = SEED + 1
	_pebbles(root, rng, float(p.pebbles), float(p.detail_range), blockers)
	_outer_land(root)
	rng.seed = SEED + 2
	_outer_plants(root, rng, p)
	return root


static func _blocked(p: Vector3, blockers: Array, margin: float) -> bool:
	for b: AABB in blockers:
		if p.x > b.position.x - margin and p.x < b.end.x + margin and p.z > b.position.z - margin and p.z < b.end.z + margin \
				and b.position.y < 0.6:
			return true
	return false


static func _near_any(p: Vector3, points: Array, r: float) -> bool:
	for q: Vector3 in points:
		if Vector2(p.x - q.x, p.z - q.z).length() < r:
			return true
	return false


## Short dry grass where the ground is grassy. Chunks of 10 x 10 m, each its own
## MultiMesh, so what's off screen or far away isn't drawn.
static func _grass(root: Node3D, rng: RandomNumberGenerator, density: float, range_m: float, blockers: Array, keep_clear: Array) -> void:
	if density <= 0.0 or range_m <= 0.0:
		return
	var mesh := tuft_mesh()
	var mat := grass_material(range_m)
	var step := 0.42
	var chunks := {}
	var z := -HALF + 0.4
	while z < HALF - 0.4:
		var x := -HALF + 0.4
		while x < HALF - 0.4:
			var p := Vector3(x + rng.randf_range(-0.18, 0.18), 0.0, z + rng.randf_range(-0.18, 0.18))
			var w: float = ground_weights(Vector2(p.x, p.z)).grass
			var keep := rng.randf() < w * w * density * 1.1
			if keep and not _blocked(p, blockers, 0.15) and not _near_any(p, keep_clear, 1.3):
				var key := Vector2i(floori((p.x + HALF) / 10.0), floori((p.z + HALF) / 10.0))
				if not chunks.has(key):
					chunks[key] = []
				var s := rng.randf_range(0.7, 1.25) * lerpf(0.75, 1.0, w)
				var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.2), s)), p)
				chunks[key].append(xf)
			x += step
		z += step
	for key in chunks:
		_multimesh(root, "Grass", mesh, chunks[key], mat, range_m, false)


## Small stones on gravel and rocky ground.
static func _pebbles(root: Node3D, rng: RandomNumberGenerator, density: float, range_m: float, blockers: Array) -> void:
	if density <= 0.0 or range_m <= 0.0:
		return
	var mesh := rock_mesh(rng, 1)
	var mat := rock_material()
	var chunks := {}
	var tries := int(2600 * density)
	for i in tries:
		var p := Vector3(rng.randf_range(-HALF + 0.5, HALF - 0.5), 0.0, rng.randf_range(-HALF + 0.5, HALF - 0.5))
		var w: Dictionary = ground_weights(Vector2(p.x, p.z))
		if rng.randf() > float(w.gravel) * 0.6 + float(w.rock) and rng.randf() > 0.08:
			continue
		if _blocked(p, blockers, 0.1):
			continue
		var s := rng.randf_range(0.04, 0.13)
		p.y = -s * 0.25
		var key := Vector2i(floori((p.x + HALF) / 10.0), floori((p.z + HALF) / 10.0))
		if not chunks.has(key):
			chunks[key] = []
		var b := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)).scaled(Vector3(s * rng.randf_range(0.8, 1.4), s * rng.randf_range(0.5, 0.8), s))
		chunks[key].append(Transform3D(b, p))
	for key in chunks:
		_multimesh(root, "Pebbles", mesh, chunks[key], mat, range_m, false)


## The land outside the walls: gentle ground rising into hills, then a ridge on the
## horizon. No collision (nobody can get there).
static func _outer_land(root: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 96
	var extent := 650.0
	var heights := PackedFloat32Array()
	heights.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			var x := -extent + 2.0 * extent * i / n
			var z := -extent + 2.0 * extent * j / n
			heights[j * (n + 1) + i] = outer_height(Vector2(x, z))
	for j in n:
		for i in n:
			var corners := []
			for c in [[0, 0], [1, 0], [1, 1], [0, 1]]:
				var ii: int = i + c[0]
				var jj: int = j + c[1]
				var x := -extent + 2.0 * extent * ii / n
				var z := -extent + 2.0 * extent * jj / n
				corners.append(Vector3(x, heights[jj * (n + 1) + ii], z))
			# Skip cells entirely under the Compound's own ground block.
			var inside := true
			for v: Vector3 in corners:
				if maxf(absf(v.x), absf(v.z)) > GROUND_HALF - 0.5:
					inside = false
			if inside:
				continue
			for t in [[0, 1, 2], [0, 2, 3]]:  # clockwise seen from above: facing up
				for k in t:
					var v: Vector3 = corners[k]
					st.set_uv(Vector2(v.x, v.z))
					st.add_vertex(v)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "OuterLand"
	mi.mesh = st.commit()
	mi.material_override = _terrain_for(true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("dressing", true)
	root.add_child(mi)


## The height of the land outside: flat by the wall, hills from about 45 m, a higher
## ridge far away. Below the Compound's ground (y 0) inside it.
static func outer_height(p: Vector2) -> float:
	var r := maxf(absf(p.x), absf(p.y))
	if r < GROUND_HALF:
		return -0.05
	var n := noise_at(p, 1.0 / 300.0).r
	var hills := smoothstep(45.0, 140.0, r) * maxf(n - 0.32, 0.0) * 55.0
	# A smooth ridge on the horizon (very low frequency, so no jagged edges).
	var big := noise_at(p, 1.0 / 1400.0).r
	var ridge := smoothstep(300.0, 560.0, p.length()) * (22.0 + big * 40.0)
	return maxf(-0.05, hills + ridge) * smoothstep(GROUND_HALF, 42.0, r) - 0.05


## Quiver trees, dead trunks, bushes and boulders outside the walls, seen over them.
## Windows: each is its full-detail model up close (Godot picks its LOD by distance)
## and its simplified copy beyond `hq_range`, so only nearby ones cost much. Browser:
## the simplified models, batched (MultiMesh: a few draw calls for all of them).
static func _outer_plants(root: Node3D, rng: RandomNumberGenerator, p: Dictionary) -> void:
	var density := float(p.plants)
	if density <= 0.0:
		return
	var counts := {"quiver": 28, "trunk": 14, "bush": 45, "boulder": 45}
	for kind in counts:
		var spec: Array = PLANTS[kind]
		var names: Array = spec[0]
		var placed := {}  # model name -> [Transform3D]
		var want := int(counts[kind] * density)
		var got := 0
		var tries := 0
		while got < want and tries < want * 20:
			tries += 1
			var ang := rng.randf() * TAU
			var dist := rng.randf_range(34.0, 170.0) if kind != "boulder" else rng.randf_range(33.0, 220.0)
			var p2 := Vector2(cos(ang), sin(ang)) * dist
			if maxf(absf(p2.x), absf(p2.y)) < 33.5:
				continue
			var model: String = names[rng.randi() % names.size()]
			var height := rng.randf_range(float(spec[1]), float(spec[2]))
			var s := height / _model_height(model)
			var b := Basis(Vector3.UP, rng.randf() * TAU)
			var pos := Vector3(p2.x, outer_height(p2) - 0.05, p2.y)
			if kind == "boulder":
				b = Basis.from_euler(Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2)))
				pos.y -= height * 0.15
			if not placed.has(model):
				placed[model] = []
			placed[model].append(Transform3D(b.scaled(Vector3.ONE * s), pos))
			got += 1
		# Bushes are small: not drawn as far.
		var far_range := minf(float(p.plant_range), 120.0) if kind == "bush" else float(p.plant_range)
		var shadows: bool = bool(p.plant_shadows) and (kind != "bush" or Graphics.quality() in ["high", "ultra"])
		for model in placed:
			if Graphics.high_detail():
				_place_hlod(root, kind.capitalize(), model, placed[model], float(p.hq_range), far_range, shadows)
			else:
				_multimesh_model(root, kind.capitalize(), "res://models/nature/%s.glb" % model, placed[model], far_range, shadows)


## The height of a model's bounds (its own scale), measured once.
static func _model_height(model: String) -> float:
	var path := "res://models/nature/%s.glb" % model
	if not _heights.has(path):
		var scene: Node3D = load(path).instantiate()
		var aabb := AABB()
		var first := true
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var b := _scene_transform(scene, mi) * mi.get_aabb()
			aabb = b if first else aabb.merge(b)
			first = false
		_heights[path] = maxf(aabb.size.y, 0.01)
		scene.free()
	return _heights[path]


static func _scene_transform(scene: Node, mi: Node3D) -> Transform3D:
	var local := Transform3D.IDENTITY
	var n: Node = mi
	while n != scene:
		local = (n as Node3D).transform * local
		n = n.get_parent()
	return local


## Windows: per placement, the full-detail model within `near_m` of the camera and the
## simplified one from there to `far_m` (visibility ranges, with a little overlap so
## nothing pops out). The full-detail model's own LODs cover the distances between.
static func _place_hlod(root: Node3D, name: String, model: String, xforms: Array, near_m: float, far_m: float, shadows: bool) -> void:
	var hq := _scene("res://models/nature_hq/%s.glb" % model)
	var lq := _scene("res://models/nature/%s.glb" % model)
	for x: Transform3D in xforms:
		for pair in [[hq, 0.0, near_m], [lq, near_m, far_m]]:
			if float(pair[2]) <= float(pair[1]):
				continue
			var inst: Node3D = (pair[0] as PackedScene).instantiate()
			inst.transform = x
			inst.set_meta("dressing", true)
			inst.set_meta("kind", name)
			for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
				_fix_leaves(mi.mesh)
				mi.visibility_range_begin = float(pair[1])
				mi.visibility_range_begin_margin = 3.0 if float(pair[1]) > 0.0 else 0.0
				mi.visibility_range_end = float(pair[2])
				mi.visibility_range_end_margin = 3.0
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.set_meta("dressing", true)
			root.add_child(inst)


## Tests, screenshots and the benchmark: load everything at once (the game itself
## never waits for the environment's assets; see assets_ready()).
static var synchronous := false


## Every asset file the upgraded look uses on this platform.
## A Poly Haven model for map dressing (Phase 13): the Windows copy (2K textures) or
## the browser's (1K).
## Phase 23: the bounds of a Poly Haven prop model (real-world metres), cached: for the
## colliders a map gives the props it places.
static var _aabbs := {}


static func model_aabb(model: String) -> AABB:
	var path := prop_model_path(model)
	if _aabbs.has(path):
		return _aabbs[path]
	var box := AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	if ResourceLoader.exists(path):
		var inst: Node3D = (load(path) as PackedScene).instantiate()
		var first := true
		for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
			var t := _scene_transform(inst, mi)
			var b: AABB = t * mi.get_aabb()
			box = b if first else box.merge(b)
			first = false
		inst.free()
	_aabbs[path] = box
	return box


static func prop_model_path(model: String) -> String:
	return "res://models/%s/%s/%s.gltf" % ["props_hq" if Graphics.high_detail() else "props_web", model, model]


static func asset_paths(map := "compound") -> Array:
	var paths := []
	var hq := Graphics.high_detail()
	if map != "compound":
		return _map_asset_paths(map)
	for kind in PLANTS:
		for model in PLANTS[kind][0]:
			paths.append("res://models/nature/%s.glb" % model)
			if hq:
				paths.append("res://models/nature_hq/%s.glb" % model)
	# Ground layers (terrain shader, rocks): colour and normal maps.
	for set_name in ["dry_ground_01", "gravelly_sand", "withered_grass", "dry_ground_rocks"]:
		for layer in ["albedo", "normal"]:
			paths.append(env_dir() + "%s_%s.jpg" % [set_name, layer])
	# Block materials: colour, normal, and ARM (Windows) or roughness (browser).
	var sets := {}
	for kind in MAP_KINDS.compound:
		sets[KINDS[kind][0]] = true
	for set_name in sets:
		for layer in ["albedo", "normal", "arm" if hq else "rough"]:
			var path := env_dir() + "%s_%s.jpg" % [set_name, layer]
			if not path in paths:
				paths.append(path)
	for model in MAP_MODELS.compound:  # (Phase 23)
		paths.append(prop_model_path(model))
	return paths


## Phase 13 maps: their block materials and dressing models.
static func _map_asset_paths(map: String) -> Array:
	var paths := []
	var hq := Graphics.high_detail()
	var sets := {}
	for kind in MAP_KINDS.get(map, []):
		sets[KINDS[kind][0]] = true
	for set_name in sets:
		for m in ["albedo", "normal", "arm" if hq else "rough"]:
			paths.append(env_dir() + "%s_%s.jpg" % [set_name, m])
	# Phase 23: the blended ground's layers.
	for set_name in GROUNDS.get(map, {}).get("layers", []):
		for m in ["albedo", "normal"]:
			var path := env_dir() + "%s_%s.jpg" % [set_name, m]
			if not path in paths:
				paths.append(path)
	if map == "woodland":
		# The boulders' rock material (rock_material()).
		for m in ["albedo", "normal"]:
			paths.append(env_dir() + "dry_ground_rocks_%s.jpg" % m)
	for model in MAP_MODELS.get(map, []):
		paths.append(prop_model_path(model))
	return paths


## Starts loading the upgraded look's assets in the background (at the main menu), so
## a match rarely has to wait for them.
static func preload_assets(map := "compound") -> void:
	if Graphics.style() != "upgraded":
		return
	for path in asset_paths(map):
		if ResourceLoader.exists(path) and not ResourceLoader.has_cached(path) \
				and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path)
			_requested[path] = true


## Background loads started by preload_assets(): collected by release_except() when
## they're for another map (until collected, the loader keeps them in memory).
static var _requested := {}


## The map that is (or is about to be) played: keeps its upgraded assets, releases
## the other maps' (Phase 14: they used to stay cached, so after visiting every map all
## their textures stayed in video memory), and starts loading its own.
static func use_map(map: String) -> void:
	_current_map = map
	release_except(map)
	preload_assets(map)


static var _current_map := "compound"


## Collects finished background loads: the current map's go into the cache, ready for
## its next match; other maps' (a map you chose, then changed your mind about) are
## dropped, so they don't wait in the loader until the next map loads. Cheap: main.gd
## calls it about once a second.
static func collect_stale() -> void:
	if _requested.is_empty():
		return
	var keep := {}
	for path in asset_paths(_current_map):
		keep[path] = true
	for path in _requested.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var res = ResourceLoader.load_threaded_get(path)
			if keep.has(path):
				_scenes[path] = res  # this map's: kept, ready for its next match
			_requested.erase(path)
		elif status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_requested.erase(path)


## Drops the cached materials and models of every map but `map`. Anything still on
## screen keeps its own reference, so nothing visible is freed; the rest is freed once
## unreferenced.
static func release_except(map: String) -> void:
	var keep := {}
	for path in asset_paths(map):
		keep[path] = true
	for path in _scenes.keys():
		if not keep.has(path):
			_scenes.erase(path)
	var kinds: Array = MAP_KINDS.get(map, [])
	for key: String in _mats.keys():
		var kind := key.get_slice("/", 1)
		if kind == "_rock":
			if map == "industrial":
				_mats.erase(key)  # (the Compound's pebbles, the Woodland's boulders)
		elif kind not in kinds:
			_mats.erase(key)
	if map != "compound":
		_terrains.clear()  # the Compound's ground shader and its textures
	for path in _requested.keys():
		if keep.has(path):
			continue
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(path)  # collected, then dropped
			_requested.erase(path)
		elif status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_requested.erase(path)
	# (A load still in progress is collected on the next call.)


## True once every asset is loaded (and starts loading what isn't). A level shows its
## original look until then: loading the high-detail assets takes seconds on a cold
## start, and a match must never stall for them (a computer that stops answering for
## that long can lose its LAN connection).
static func assets_ready(map := "compound") -> bool:
	if synchronous:
		return true
	preload_assets(map)
	for path in asset_paths(map):
		if ResourceLoader.has_cached(path):
			continue
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_scenes[path] = ResourceLoader.load_threaded_get(path)  # keep it
			continue
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and status != ResourceLoader.THREAD_LOAD_FAILED:
			return false
	return true


static func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		# (If preload_assets() started it, this waits for that load to finish.)
		_scenes[path] = load(path)
	return _scenes[path]


## Leaves: alpha scissor instead of blending (no sorting problems, casts shadows).
static func _fix_leaves(mesh: Mesh) -> void:
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s) as BaseMaterial3D
		if m == null:
			continue
		if m.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## One MultiMeshInstance3D per mesh of a model, so many copies cost a few draw calls.
static func _multimesh_model(root: Node3D, name: String, path: String, xforms: Array, range_m: float, shadows: bool) -> void:
	if xforms.is_empty():
		return
	var scene: Node3D = load(path).instantiate()
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var local := _scene_transform(scene, mi)
		var placed := xforms.map(func(x: Transform3D) -> Transform3D: return x * local)
		_fix_leaves(mi.mesh)
		_multimesh(root, name, mi.mesh, placed, null, range_m, shadows)
	scene.free()


static func _multimesh(root: Node3D, name: String, mesh: Mesh, xforms: Array, mat: Material, range_m: float, shadows: bool) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if range_m > 0.0:
		mmi.visibility_range_end = range_m
		mmi.visibility_range_end_margin = 4.0
	mmi.set_meta("dressing", true)
	mmi.set_meta("kind", name)  # (node names get made unique, so tests go by this)
	root.add_child(mmi)


# --- Meshes made in code -----------------------------------------------------------------

## A tuft of dry grass: a few thin blades leaning out, coloured from a darker base to
## pale straw tips (vertex colours; no texture).
static func tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 5
	for i in 9:
		var ang := TAU * i / 9.0 + rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(ang), 0, sin(ang))
		var side := dir.cross(Vector3.UP).normalized() * rng.randf_range(0.012, 0.02)
		var h := rng.randf_range(0.16, 0.34)
		var lean := dir * rng.randf_range(0.05, 0.14)
		var base := dir * rng.randf_range(0.0, 0.05)
		var tip := base + lean + Vector3(0, h, 0)
		var low := Color(0.3, 0.28, 0.17)
		var high := Color(0.66, 0.6, 0.4).lerp(Color(0.52, 0.53, 0.32), rng.randf() * 0.6)
		for v in [[base - side, low], [base + side, low], [tip, high]]:
			st.set_color(v[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	return st.commit()


static func grass_material(range_m: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.resource_name = "grass"
	m.shader = load("res://shaders/grass.gdshader")
	m.set_shader_parameter("fade_end", range_m)
	return m


## A rough stone: a squashed, dented sphere (subdivision 1 for pebbles, 2 for boulders).
static func rock_mesh(rng: RandomNumberGenerator, detail: int) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radial_segments = 8 * detail + 2
	sm.rings = 4 * detail + 2
	var arrays := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var dents := []
	for i in 6:
		dents.append([Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.1, 0.3)])
	for i in verts.size():
		var v := verts[i]
		var d := v.normalized()
		var r := 1.0
		for dent in dents:
			r -= dent[1] * maxf(0.0, d.dot(dent[0]) - 0.6) * 2.0
		verts[i] = d * r * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in idx:
		var v := verts[i]
		st.set_uv(Vector2(v.x + v.y, v.z + v.y))
		st.add_vertex(v)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func rock_material() -> StandardMaterial3D:
	var key := Graphics.platform() + "/_rock"
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.resource_name = "_rock"
	m.albedo_texture = load(env_dir() + "dry_ground_rocks_albedo.jpg")
	m.albedo_color = Color(0.92, 0.88, 0.82)
	m.normal_enabled = true
	m.normal_texture = load(env_dir() + "dry_ground_rocks_normal.jpg")
	m.roughness = 0.9
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.8
	_mats[key] = m
	return m
