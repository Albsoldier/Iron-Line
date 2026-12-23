## Procedural conifers for the Woodland Outpost (Phase 13): a tapered trunk with bark
## and tiers of drooping, jagged needle skirts, in a few variants. Made in code
## (Poly Haven's pine and fir models are millions of triangles); each tree is a few
## hundred triangles, drawn with MultiMeshInstance3D so a forest stays cheap.
##   const Conifer := preload("res://scripts/conifer.gd")
extends RefCounted

const VARIANTS := 4
const SIDES := 11  # around each tier

static var _meshes := {}
static var _foliage: StandardMaterial3D


## Tree `variant` (0..VARIANTS-1), about 1 m tall (scale it): surface 0 the trunk,
## surface 1 the needles. The trunk gets `bark`.
static func mesh(variant: int, bark: Material) -> ArrayMesh:
	var key := "%d/%s" % [variant, bark.resource_name if bark != null else ""]
	if _meshes.has(key):
		return _meshes[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = 9100 + variant * 31
	var m := ArrayMesh.new()
	_add_trunk(m, rng)
	m.surface_set_material(0, bark)
	_add_needles(m, rng, variant)
	m.surface_set_material(1, foliage_material())
	_meshes[key] = m
	return m


static func foliage_material() -> StandardMaterial3D:
	if _foliage != null:
		return _foliage
	var f := StandardMaterial3D.new()
	f.resource_name = "conifer_needles"
	f.vertex_color_use_as_albedo = true
	f.albedo_color = Color(1, 1, 1)
	f.roughness = 0.88
	f.metallic_specular = 0.25
	_foliage = f
	return f


static func _add_trunk(m: ArrayMesh, rng: RandomNumberGenerator) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 8
	var r0 := 0.022 + rng.randf() * 0.004
	var r1 := 0.006
	var top := 0.92
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var b0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		var t0 := Vector3(cos(a0) * r1, top, sin(a0) * r1)
		var t1 := Vector3(cos(a1) * r1, top, sin(a1) * r1)
		for v in [b0, t0, t1, b0, t1, b1]:
			st.set_uv(Vector2(atan2(v.z, v.x) / TAU * 4.0, v.y * 14.0))
			st.add_vertex(v)
	st.generate_normals()
	st.generate_tangents()
	st.commit(m)


## Tiers from the bottom of the crown to the top: each a jagged cone skirt whose rim
## droops below its base, darker inside and lower down.
static func _add_needles(m: ArrayMesh, rng: RandomNumberGenerator, variant: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := 6 + variant % 3
	var crown_base := 0.16 + rng.randf() * 0.06
	var hue := rng.randf_range(-0.02, 0.02)
	for k in tiers:
		var t := float(k) / tiers
		var y := lerpf(crown_base, 0.86, t)
		var radius := lerpf(0.29, 0.07, t) * rng.randf_range(0.9, 1.1)
		var height := lerpf(0.24, 0.17, t)
		var droop := radius * 0.42
		var apex := Vector3(rng.randf_range(-0.01, 0.01), y + height, rng.randf_range(-0.01, 0.01))
		var phase := rng.randf() * TAU
		var rim: Array[Vector3] = []
		for i in SIDES:
			var a := phase + TAU * i / SIDES
			var r := radius * rng.randf_range(0.78, 1.12)
			rim.append(Vector3(cos(a) * r, y - droop * rng.randf_range(0.7, 1.2), sin(a) * r))
		var light := lerpf(0.55, 0.95, t)
		var base_col := Color.from_hsv(0.29 + hue, 0.55, 0.26 * light)
		var tip_col := Color.from_hsv(0.27 + hue, 0.48, 0.36 * light)
		for i in SIDES:
			var a: Vector3 = rim[i]
			var b: Vector3 = rim[(i + 1) % SIDES]
			# Outside of the skirt.
			st.set_color(tip_col)
			st.add_vertex(apex)
			st.set_color(base_col)
			st.add_vertex(b)
			st.add_vertex(a)
			# Underside (seen from below), darker.
			var under := Vector3(0, y - droop * 0.2, 0)
			st.set_color(base_col.darkened(0.45))
			st.add_vertex(under)
			st.add_vertex(a)
			st.add_vertex(b)
	st.generate_normals()
	st.commit(m)
