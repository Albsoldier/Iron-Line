## Shared building blocks for levels: solid boxes with collision, textured materials
## (Poly Haven, CC0: textures/*.jpg), props (Quaternius, CC0: models/props/*.glb)
## with collision boxes, the 1 m grid floor and painted signs. Static helpers.
extends RefCounted

const COLORS := {
	"concrete": Color(0.46, 0.46, 0.44),
	"concrete_dark": Color(0.36, 0.36, 0.35),
	"earth": Color(0.42, 0.34, 0.24),
	"wood": Color(0.45, 0.33, 0.2),
	"metal": Color(0.32, 0.34, 0.36),
	"paint": Color(0.85, 0.82, 0.7),
	"crate": Color(0.52, 0.44, 0.3),
	"sandbag": Color(0.48, 0.43, 0.32),
	"barrier": Color(0.62, 0.6, 0.55),
	"container_green": Color(0.27, 0.36, 0.25),
	"container_red": Color(0.5, 0.22, 0.16),
	"container_blue": Color(0.2, 0.3, 0.42),
	"container_tan": Color(0.55, 0.45, 0.3),
	"ground": Color(0.6, 0.58, 0.54),
	# Phase 13 maps (the classic look's colours; the upgraded look textures them).
	"asphalt": Color(0.22, 0.22, 0.23),
	"yard": Color(0.5, 0.5, 0.48),
	"brick": Color(0.5, 0.3, 0.24),
	"cladding": Color(0.42, 0.47, 0.52),
	"steel": Color(0.38, 0.4, 0.42),
	"roof": Color(0.3, 0.32, 0.34),
	"forest_floor": Color(0.27, 0.3, 0.18),
	"dirt_road": Color(0.4, 0.32, 0.22),
	"planks": Color(0.45, 0.36, 0.26),
	"bark": Color(0.3, 0.22, 0.15),
	"stripe": Color(0.85, 0.75, 0.25),
}

## Material kind -> texture (textures/*.jpg) and how many metres one copy covers.
## The texture is tinted by the kind's colour, so one texture serves several kinds.
const TEXTURES := {
	"concrete": ["concrete_wall", 3.0],
	"concrete_dark": ["perimeter_wall", 4.0],
	"barrier": ["concrete_wall", 2.0],
	"earth": ["ground", 4.0],
	"ground": ["ground", 6.0],
	"metal": ["metal", 2.0],
	"crate": ["wood", 1.5],
	"wood": ["wood", 1.5],
	"container_green": ["container", 2.6],
	"container_red": ["container", 2.6],
	"container_blue": ["container", 2.6],
	"container_tan": ["container", 2.6],
}

static var _mats := {}
static var _grid: ShaderMaterial


## A solid box: collision on the world layer (1), plus its mesh.
static func block(parent: Node, size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation = rot
	var surface := "concrete"
	var kind := String(material.resource_name)
	if kind == "metal" or kind.begins_with("container"):
		surface = "metal"
	body.set_meta("surface", surface)
	if kind in ["ground", "earth", "sandbag"]:
		body.set_meta("footstep", "dirt")  # (sound only: sfx.gd footsteps)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = material
	body.add_child(mesh)
	parent.add_child(body)
	return body


## A flight of solid steps. `start` is the middle of the bottom edge on the floor,
## `dir` the horizontal direction it climbs (along x or z), each step `rise` high and
## `run` deep. The last step stops one rise short of the top, so it meets a platform
## of height steps + 1 rises.
static func stairs(parent: Node, start: Vector3, dir: Vector3, steps: int, rise: float, run: float, width: float, material: Material) -> void:
	var along_x := absf(dir.x) > absf(dir.z)
	for k in range(1, steps + 1):
		var h := k * rise
		var size := Vector3(run, h, width) if along_x else Vector3(width, h, run)
		block(parent, size, start + dir * (run * (k - 0.5)) + Vector3(0, h * 0.5, 0), material)


static func mat(kind: String) -> StandardMaterial3D:
	if _mats.has(kind):
		return _mats[kind]
	var m := StandardMaterial3D.new()
	m.resource_name = kind
	m.albedo_color = COLORS.get(kind, Color.MAGENTA)
	var shiny := kind == "metal" or kind.begins_with("container")
	m.roughness = 0.6 if shiny else 0.92
	m.metallic = 0.3 if shiny else 0.0
	m.uv1_triplanar = true
	if TEXTURES.has(kind):
		var tex_name: String = TEXTURES[kind][0]
		var metres: float = TEXTURES[kind][1]
		var path := "res://textures/%s.jpg" % tex_name
		if ResourceLoader.exists(path):
			m.albedo_texture = load(path)
			m.uv1_world_triplanar = true  # the same scale on every box, whatever its size
			m.uv1_scale = Vector3.ONE / metres
			# The texture is multiplied by the kind's colour, pulled towards white so
			# the texture's own colour still shows (less for the pale ground).
			var keep := 0.9 if kind == "ground" else (0.6 if kind.begins_with("container") or kind == "metal" else 0.3)
			m.albedo_color = Color(1, 1, 1).lerp(m.albedo_color, keep)
			var normal_path := "res://textures/%s_normal.jpg" % tex_name
			if ResourceLoader.exists(normal_path):
				m.normal_enabled = true
				m.normal_texture = load(normal_path)
				m.normal_scale = 1.0
	_mats[kind] = m
	return m


## A prop from models/props: scaled, turned, with one box collider around it (the
## world layer, so it blocks shots and soldiers and counts for the navigation mesh).
## Returns the StaticBody3D; its meta "size" is the collider's size.
static func prop(parent: Node, name: String, pos: Vector3, scale := 1.0, yaw := 0.0, tint := Color(0, 0, 0, 0)) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = yaw
	body.set_meta("surface", "metal" if name in ["barrel", "barrels", "generator", "truck_flat", "suv", "satellite_dish", "tank"] else "concrete")
	parent.add_child(body)
	var model: Node3D = load("res://models/props/%s.glb" % name).instantiate()
	model.scale = Vector3.ONE * scale
	body.add_child(model)
	if tint.a > 0.0:
		_tint_model(model, tint)
	var aabb := _local_aabb(model)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = aabb.size
	shape.shape = box
	shape.position = aabb.get_center()
	body.add_child(shape)
	body.set_meta("size", aabb.size)
	return body


## Repaints a model's materials towards `tint`, keeping their light and dark.
static func _tint_model(model: Node3D, tint: Color) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if mat == null:
				continue
			var m := mat.duplicate() as BaseMaterial3D
			var v := mat.albedo_color.get_luminance()
			m.albedo_color = tint * (0.6 + v * 0.8)
			m.albedo_color.a = 1.0
			mi.set_surface_override_material(i, m)


## The bounds of every mesh under `node`, in `node`'s parent's space.
static func _local_aabb(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var xf := node.transform
		var n: Node = mi
		var chain := Transform3D.IDENTITY
		while n != node:
			chain = (n as Node3D).transform * chain
			n = n.get_parent()
		var b: AABB = (xf * chain) * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


static func make_sign(parent: Node, text: String, pos: Vector3, flat: bool) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = 0.01
	label.modulate = Color(0.95, 0.92, 0.8)
	label.outline_size = 12
	label.position = pos
	if flat:
		label.rotation.x = -PI * 0.5
	parent.add_child(label)
	return label


## Concrete floor with 1 m grid lines and a stronger line every 5 m.
static func grid_mat() -> ShaderMaterial:
	if _grid != null:
		return _grid
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode diffuse_burley;
varying vec3 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float grid_line(vec2 p, float width) {
	vec2 g = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	return 1.0 - clamp(min(g.x, g.y) - width, 0.0, 1.0);
}
void fragment() {
	vec3 base = vec3(0.34, 0.34, 0.32);
	float minor = grid_line(world_pos.xz, 0.0);
	float major = grid_line(world_pos.xz / 5.0, 0.5);
	vec3 col = mix(base, base * 0.78, minor * 0.6);
	col = mix(col, base * 0.6, major * 0.8);
	ALBEDO = col;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
"""
	_grid = ShaderMaterial.new()
	_grid.resource_name = "grid"
	_grid.shader = shader
	return _grid
