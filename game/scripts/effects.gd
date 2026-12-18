## Shot effects: bullet holes, dust or spark puffs, and the muzzle flash mesh.
## Static helpers; bullet holes are capped so long sessions don't pile them up.
extends RefCounted

const MAX_HOLES := 96

static var _holes: Array[Node3D] = []
static var _hole_mesh: QuadMesh
static var _hole_mat: StandardMaterial3D
static var _puff_mats := {}


static func impact(parent: Node, pos: Vector3, normal: Vector3, surface: String) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if surface != "target":
		_bullet_hole(parent, pos, normal)
	_puff(parent, pos, normal, surface)


static func _bullet_hole(parent: Node, pos: Vector3, normal: Vector3) -> void:
	if _hole_mesh == null:
		_hole_mesh = QuadMesh.new()
		_hole_mesh.size = Vector2(0.06, 0.06)
		_hole_mat = StandardMaterial3D.new()
		_hole_mat.albedo_color = Color(0.05, 0.05, 0.05, 0.85)
		_hole_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hole_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var hole := MeshInstance3D.new()
	hole.mesh = _hole_mesh
	hole.material_override = _hole_mat
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(hole)
	hole.global_transform = Transform3D(_facing(normal), pos + normal * 0.004)
	_holes.append(hole)
	while _holes.size() > MAX_HOLES:
		var old: Node3D = _holes.pop_front()
		if is_instance_valid(old):
			old.queue_free()


static func _puff(parent: Node, pos: Vector3, normal: Vector3, surface: String) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 10
	p.lifetime = 0.45
	p.explosiveness = 0.95
	p.direction = Vector3(0, 0, 1)
	p.spread = 35.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, -6.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	p.mesh = quad
	p.material_override = _puff_material(surface)
	parent.add_child(p)
	p.global_transform = Transform3D(_facing(normal), pos + normal * 0.02)
	p.emitting = true
	p.get_tree().create_timer(1.0).timeout.connect(p.queue_free)


static func _puff_material(surface: String) -> StandardMaterial3D:
	var key := "spark" if surface in ["metal", "target"] else "dust"
	if _puff_mats.has(key):
		return _puff_mats[key]
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.8, 0.4, 0.95) if key == "spark" else Color(0.62, 0.6, 0.55, 0.7)
	_puff_mats[key] = m
	return m


## A basis whose +Z points along `normal` (QuadMesh faces +Z).
static func _facing(normal: Vector3) -> Basis:
	var up := Vector3.UP if absf(normal.y) < 0.99 else Vector3.RIGHT
	return Basis.looking_at(-normal, up)


static func muzzle_flash_mesh() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.14, 0.14)
	mi.mesh = quad
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = _flash_texture()
	m.albedo_color = Color(1.0, 0.8, 0.45)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A small star-shaped glow, drawn once.
static func _flash_texture() -> ImageTexture:
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := (Vector2(x, y) + Vector2(0.5, 0.5) - c) / c.x
			var r := d.length()
			var ang := atan2(d.y, d.x)
			var star := 0.55 + 0.45 * absf(cos(ang * 3.0))
			var a := clampf(1.0 - r / star, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)
