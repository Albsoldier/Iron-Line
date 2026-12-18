## Shared building blocks for greybox levels: solid boxes with collision, materials,
## the 1 m grid floor and painted signs. Static helpers.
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
	m.roughness = 0.5 if shiny else 0.9
	m.metallic = 0.4 if shiny else 0.0
	m.uv1_triplanar = true
	_mats[kind] = m
	return m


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
