## The weapons' firing effects (Phase 15): a muzzle flash shaped and sized for each
## weapon, a short light, a smoke puff, and casings thrown from the ejection port.
## Visual only: weapon.gd calls these on shots the authority has already accepted,
## so damage, ammunition, fire rate and authority are untouched. The amount of
## effects follows the graphics quality (QUALITY) and is smaller in the browser.
##   const WeaponFx := preload("res://scripts/weapons/weapon_fx.gd")
extends RefCounted

const Graphics := preload("res://scripts/graphics.gd")
const Effects := preload("res://scripts/effects.gd")

## Weapon -> [flash size, side flame length, light energy, casing ("" none, "case",
## "shell"), casing ejected on the shot (true) or on the pump or bolt (false)].
const STYLE := {
	"rifle": [1.0, 0.16, 1.6, "case", true],
	"smg": [0.8, 0.1, 1.3, "case", true],
	"shotgun": [1.5, 0.2, 2.0, "shell", false],
	"sniper": [1.3, 0.12, 1.8, "case", false],      # the brake throws the flame sideways
	"pistol": [0.75, 0.08, 1.2, "case", true],
	"launcher": [1.8, 0.0, 2.2, "", true],
}
## Quality -> [smoke particles per shot (0: none), casings shown, flash light shown,
## most smoke puffs alive at once (each is a draw call; a firefight makes many)].
const QUALITY := {
	"low": [0, false, true, 0],
	"medium": [3, true, true, 4],
	"high": [5, true, true, 8],
	"ultra": [8, true, true, 16],
}

static var _smoke_alive := 0

static var _side_mat: StandardMaterial3D
static var _smoke_mat: StandardMaterial3D
static var _case_mesh: Mesh
static var _shell_mesh: Mesh


static func style(id: String) -> Array:
	return STYLE.get(id, STYLE.rifle)


static func settings() -> Array:
	var q: Array = QUALITY.get(Graphics.quality(), QUALITY.medium)
	if Graphics.platform() == "web":
		q = [mini(int(q[0]), 2), q[1], q[2], mini(int(q[3]), 4)]
	return q


## The first-person flash: the front star (effects.gd) and two crossed planes along
## the barrel, the flame seen from the side. Placed at the muzzle once per weapon.
static func make_flash() -> Node3D:
	var root := Node3D.new()
	root.name = "MuzzleFlash"
	var star := Effects.muzzle_flash_mesh()
	star.name = "Star"
	root.add_child(star)
	if _side_mat == null:
		_side_mat = StandardMaterial3D.new()
		_side_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_side_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_side_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_side_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_side_mat.albedo_texture = _side_texture()
		_side_mat.albedo_color = Color(1.0, 0.72, 0.38, 0.85)
	for i in 2:
		var mi := MeshInstance3D.new()
		mi.name = "Side%d" % i
		var q := QuadMesh.new()
		q.size = Vector2(0.05, 1.0)
		q.orientation = PlaneMesh.FACE_X if i == 0 else PlaneMesh.FACE_Y
		mi.mesh = q
		mi.material_override = _side_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	root.visible = false
	return root


## Shapes the flash for weapon `id` for one shot (a random roll and length).
static func shape_flash(flash: Node3D, id: String, rng: RandomNumberGenerator) -> void:
	var st := style(id)
	var size := float(st[0]) * rng.randf_range(0.85, 1.15)
	var side := float(st[1]) * rng.randf_range(0.8, 1.2)
	flash.rotation.z = rng.randf() * TAU
	var star: Node3D = flash.get_node("Star")
	star.scale = Vector3.ONE * size
	for i in 2:
		var s: MeshInstance3D = flash.get_node("Side%d" % i)
		s.visible = side > 0.0
		var q: QuadMesh = s.mesh
		# Planes face X or Y and run along Z: their length is the flame.
		if i == 0:
			q.size = Vector2(maxf(side, 0.01), 0.05 * size)
		else:
			q.size = Vector2(0.05 * size, maxf(side, 0.01))
		s.position = Vector3(0, 0, -side * 0.5)


## A puff of grey smoke drifting from `pos` along `dir` (world space, under `parent`).
static func smoke(parent: Node, pos: Vector3, dir: Vector3, amount := -1) -> void:
	var n := amount if amount >= 0 else int(settings()[0])
	if n <= 0 or parent == null or not parent.is_inside_tree() or _smoke_alive >= int(settings()[3]):
		return
	_smoke_alive += 1
	var p := CPUParticles3D.new()
	p.amount = n
	p.one_shot = true
	p.explosiveness = 0.9
	p.lifetime = 1.1
	p.local_coords = false
	p.direction = dir
	p.spread = 18.0
	p.initial_velocity_min = 0.35
	p.initial_velocity_max = 0.8
	p.damping_min = 0.8
	p.damping_max = 1.2
	p.gravity = Vector3(0, 0.25, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.0
	p.scale_amount_curve = _grow_curve()
	p.color_ramp = _fade_ramp()
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	p.mesh = q
	p.material_override = _smoke_material()
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
	p.tree_exiting.connect(func() -> void: _smoke_alive = maxi(_smoke_alive - 1, 0))


## A spent casing (or shotgun shell) thrown out of the ejection port at
## `port` (a global transform: the weapon's own space), to the right and up.
static func eject(parent: Node, port: Transform3D, kind: String) -> void:
	if kind == "" or not bool(settings()[1]) or parent == null or not parent.is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.amount = 1
	p.one_shot = true
	p.explosiveness = 1.0
	p.lifetime = 0.7
	p.local_coords = false
	p.mesh = _shell() if kind == "shell" else _case()
	var right := port.basis.x.normalized()
	var up := port.basis.y.normalized()
	p.direction = (right * 1.0 + up * 0.6 + port.basis.z.normalized() * 0.25).normalized()
	p.spread = 12.0
	p.initial_velocity_min = 1.6
	p.initial_velocity_max = 2.2
	p.gravity = Vector3(0, -9.8, 0)
	p.particle_flag_align_y = true  # the case lies along its flight
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = port.origin
	p.emitting = true
	p.finished.connect(p.queue_free)


static func _case() -> Mesh:
	if _case_mesh == null:
		var c := CylinderMesh.new()
		c.top_radius = 0.0045
		c.bottom_radius = 0.0048
		c.height = 0.03
		c.radial_segments = 8
		c.rings = 1
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.86, 0.64, 0.3)
		m.metallic = 0.55
		m.roughness = 0.4
		c.material = m
		_case_mesh = c
	return _case_mesh


static func _shell() -> Mesh:
	if _shell_mesh == null:
		var c := CylinderMesh.new()
		c.top_radius = 0.0095
		c.bottom_radius = 0.0095
		c.height = 0.06
		c.radial_segments = 8
		c.rings = 1
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.45, 0.1, 0.08)
		m.roughness = 0.6
		c.material = m
		_shell_mesh = c
	return _shell_mesh


static func _smoke_material() -> StandardMaterial3D:
	if _smoke_mat == null:
		_smoke_mat = StandardMaterial3D.new()
		_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_smoke_mat.vertex_color_use_as_albedo = true
		_smoke_mat.albedo_texture = _soft_texture()
		_smoke_mat.albedo_color = Color(0.72, 0.72, 0.7)
	return _smoke_mat


static var _grow: Curve
static var _ramp: Gradient
static var _soft: ImageTexture
static var _side_tex: ImageTexture


static func _grow_curve() -> Curve:
	if _grow == null:
		_grow = Curve.new()
		_grow.add_point(Vector2(0, 0.4))
		_grow.add_point(Vector2(1, 2.2))
	return _grow


static func _fade_ramp() -> Gradient:
	if _ramp == null:
		_ramp = Gradient.new()
		_ramp.set_color(0, Color(1, 1, 1, 0.22))
		_ramp.set_color(1, Color(1, 1, 1, 0.0))
	return _ramp


## A soft round blob (smoke).
static func _soft_texture() -> ImageTexture:
	if _soft == null:
		var size := 32
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := (Vector2(x, y) + Vector2(0.5, 0.5)).distance_to(Vector2(size, size) * 0.5) / (size * 0.5)
				var a := clampf(1.0 - d, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a * a))
		_soft = ImageTexture.create_from_image(img)
	return _soft


## A flame tongue: bright at the muzzle end (v = 1), fading forward, soft at the sides.
static func _side_texture() -> ImageTexture:
	if _side_tex == null:
		var w := 16
		var h := 64
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			for x in w:
				var along := float(y) / float(h - 1)          # 0 far end .. 1 muzzle
				var across := absf((float(x) + 0.5) / float(w) - 0.5) * 2.0
				var width := lerpf(0.25, 1.0, along)
				var a := clampf(1.0 - across / width, 0.0, 1.0) * pow(along, 1.5)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		_side_tex = ImageTexture.create_from_image(img)
	return _side_tex
