## Shot effects: bullet holes, dust, spark or blood puffs, tracers, muzzle flashes,
## explosions.
## Static helpers; bullet holes are capped so long sessions don't pile them up.
extends RefCounted

const Sfx := preload("res://scripts/sfx.gd")

const MAX_HOLES := 96

static var _holes: Array = []
static var _hole_mesh: QuadMesh
static var _hole_mat: StandardMaterial3D
static var _puff_mats := {}


static func impact(parent: Node, pos: Vector3, normal: Vector3, surface: String) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if surface != "target" and surface != "flesh":
		_bullet_hole(parent, pos, normal)
	_puff(parent, pos, normal, surface)
	Sfx.impact(parent, pos, normal, surface)  # metal, concrete or dirt (Phase 11)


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
	# Holes vanish with their level when a match is rebuilt: forget those.
	_holes = _holes.filter(func(h) -> bool: return is_instance_valid(h))
	_holes.append(hole)
	while _holes.size() > MAX_HOLES:
		var old = _holes.pop_front()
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
	var key := "dust"
	if surface in ["metal", "target"]:
		key = "spark"
	elif surface == "flesh":
		key = "flesh"
	if _puff_mats.has(key):
		return _puff_mats[key]
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match key:
		"spark":
			m.albedo_color = Color(1.0, 0.8, 0.4, 0.95)
		"flesh":
			m.albedo_color = Color(0.45, 0.08, 0.06, 0.85)
		_:
			m.albedo_color = Color(0.62, 0.6, 0.55, 0.7)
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
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_flash_mat.albedo_texture = _flash_texture()
		_flash_mat.albedo_color = Color(1.0, 0.8, 0.45)
	mi.material_override = _flash_mat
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


static var _tracer_mat: StandardMaterial3D
static var _flash_mat: StandardMaterial3D


## A brief streak of light along a shot, so you can see where fire comes from.
static func tracer(parent: Node, from: Vector3, to: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var length := from.distance_to(to)
	if length < 1.0:
		return
	if _tracer_mat == null:
		_tracer_mat = StandardMaterial3D.new()
		_tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tracer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_tracer_mat.albedo_color = Color(1.0, 0.85, 0.5, 0.8)
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	# A short bright segment, a little ahead of the muzzle.
	var seg := minf(length * 0.5, 6.0)
	box.size = Vector3(0.025, 0.025, seg)
	mi.mesh = box
	mi.material_override = _tracer_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var dir := (to - from).normalized()
	var mid := from + dir * minf(length * 0.35 + seg * 0.5, length - seg * 0.5)
	mi.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT), mid)
	mi.get_tree().create_timer(0.05).timeout.connect(mi.queue_free)


## A muzzle flash out in the world (bots' guns).
static func flash(parent: Node, pos: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var mi := muzzle_flash_mesh()
	mi.scale = Vector3.ONE * 2.2
	parent.add_child(mi)
	mi.global_position = pos
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.4)
	light.omni_range = 4.0
	light.light_energy = 1.5
	mi.add_child(light)
	mi.get_tree().create_timer(0.05).timeout.connect(mi.queue_free)
	# A little smoke (Phase 15; none on Low). Loaded here, not preloaded: weapon_fx.gd
	# preloads this script.
	var fx = load("res://scripts/weapons/weapon_fx.gd")
	fx.smoke(parent, pos, Vector3.UP, int(fx.settings()[0]) / 2)


static var _fire_mat: StandardMaterial3D
static var _smoke_mat: StandardMaterial3D


## A fireball, a flash of light, smoke and flying debris.
static func explosion(parent: Node, pos: Vector3, radius: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if _fire_mat == null:
		_fire_mat = StandardMaterial3D.new()
		_fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_fire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_fire_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_fire_mat.albedo_color = Color(1.0, 0.6, 0.25, 0.9)
		_smoke_mat = StandardMaterial3D.new()
		_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_smoke_mat.albedo_color = Color(0.3, 0.29, 0.27, 0.6)
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos

	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	ball.mesh = sphere
	ball.material_override = _fire_mat.duplicate()
	ball.scale = Vector3.ONE * 0.3
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ball)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.35)
	light.omni_range = radius * 2.5
	light.light_energy = 6.0
	root.add_child(light)

	var smoke := CPUParticles3D.new()
	smoke.one_shot = true
	smoke.amount = 24
	smoke.lifetime = 1.6
	smoke.explosiveness = 0.9
	smoke.direction = Vector3.UP
	smoke.spread = 80.0
	smoke.initial_velocity_min = 1.5
	smoke.initial_velocity_max = 4.0
	smoke.gravity = Vector3(0, 0.8, 0)
	smoke.damping_min = 2.0
	smoke.damping_max = 3.0
	smoke.scale_amount_min = 4.0
	smoke.scale_amount_max = 8.0
	var quad := QuadMesh.new()
	quad.size = Vector2(0.3, 0.3)
	smoke.mesh = quad
	smoke.material_override = _smoke_mat
	root.add_child(smoke)
	smoke.emitting = true

	var debris := CPUParticles3D.new()
	debris.one_shot = true
	debris.amount = 20
	debris.lifetime = 0.9
	debris.explosiveness = 1.0
	debris.direction = Vector3.UP
	debris.spread = 70.0
	debris.initial_velocity_min = 5.0
	debris.initial_velocity_max = 11.0
	debris.gravity = Vector3(0, -12, 0)
	var dq := QuadMesh.new()
	dq.size = Vector2(0.06, 0.06)
	debris.mesh = dq
	debris.material_override = _puff_material("metal")
	root.add_child(debris)
	debris.emitting = true

	var tween := root.create_tween()
	tween.set_parallel(true)
	tween.tween_property(ball, "scale", Vector3.ONE * radius * 0.45, 0.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tween.tween_property(ball.material_override, "albedo_color:a", 0.0, 0.35)
	tween.tween_property(light, "light_energy", 0.0, 0.4)
	root.get_tree().create_timer(2.0).timeout.connect(root.queue_free)
