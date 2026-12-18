## First-person weapon models. The rifle, SMG, shotgun, sniper rifle and pistol are
## Quaternius's Ultimate Gun Pack (CC0, models/weapons/*.obj); the launcher is still
## built from simple shapes.
## Each model's origin is the receiver; its sight line (the rifle's optic centre, the
## pistol's sight tops) sits at the height that weapon_data.gd's `aim_pos` puts at
## the centre of the screen.
## The muzzle position is stored as the "muzzle" meta.
extends RefCounted

const ViewmodelArms := preload("res://scripts/viewmodel_arms.gd")

static var _materials := {}

## Imported models (model units, barrel along +X): file scale, the grip point placed
## at the model's origin, the height of the sight line, and the muzzle.
const IMPORTED := {
	"rifle": {"scale": 0.165, "grip": Vector2(0.2, 0.45), "sight_y": 0.98, "muzzle": Vector2(3.6, 0.7)},
	"smg": {"scale": 0.165, "grip": Vector2(0.5, 0.2), "sight_y": 1.02, "muzzle": Vector2(2.27, 0.45)},
	"shotgun": {"scale": 0.165, "grip": Vector2(0.4, 0.05), "sight_y": 0.42, "muzzle": Vector2(3.8, 0.2)},
	"sniper": {"scale": 0.165, "grip": Vector2(0.6, 0.2), "sight_y": 0.6, "muzzle": Vector2(5.25, 0.3)},
	"pistol": {"scale": 0.13, "grip": Vector2(0.3, 0.35), "sight_y": 0.75, "muzzle": Vector2(1.48, 0.6)},
}


## The first-person model of weapon `id`; with_arms adds the player's hands holding it.
static func build(id: String, with_arms := false, camo := "woodland") -> Node3D:
	var m := _build(id)
	if with_arms:
		ViewmodelArms.add_to(m, id, camo)
	return m


static func _build(id: String) -> Node3D:
	if IMPORTED.has(id) and ResourceLoader.exists("res://models/weapons/%s.obj" % id):
		return _imported(id)
	match id:
		"pistol":
			return _pistol()
		"smg":
			return _smg()
		"shotgun":
			return _shotgun()
		"sniper":
			return _sniper()
		"launcher":
			return _launcher()
	return _rifle()


## A model from the gun pack, turned to point along -Z with its grip at the origin.
## Meta: "muzzle" (Vector3) and "sight_height" (the sight line above the origin).
static func _imported(id: String) -> Node3D:
	var info: Dictionary = IMPORTED[id]
	var s: float = info.scale
	var grip: Vector2 = info.grip
	var m := Node3D.new()
	m.name = id.capitalize()
	var mi := MeshInstance3D.new()
	mi.mesh = load("res://models/weapons/%s.obj" % id)
	_fix_colours(mi)
	var basis := Basis(Vector3.UP, PI * 0.5).scaled(Vector3.ONE * s)  # +X becomes -Z
	mi.transform = Transform3D(basis, -(basis * Vector3(grip.x, grip.y, 0.0)))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(mi)
	var muzzle: Vector2 = info.muzzle
	m.set_meta("muzzle", basis * Vector3(muzzle.x - grip.x, muzzle.y - grip.y, 0.0))
	m.set_meta("sight_height", (float(info.sight_y) - grip.y) * s)
	return m


## The pack's .mtl colours are linear values; Godot reads material colours as sRGB,
## which made every gun nearly black. Convert them (cached per material).
static var _fixed := {}

static func _fix_colours(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if mat == null:
			continue
		if not _fixed.has(mat):
			var m := mat.duplicate() as BaseMaterial3D
			m.albedo_color = mat.albedo_color.linear_to_srgb()
			m.roughness = 0.75
			m.metallic = 0.0
			_fixed[mat] = m
		mi.set_surface_override_material(i, _fixed[mat])


static func _rifle() -> Node3D:
	var m := Node3D.new()
	m.name = "Rifle"
	var metal := _mat("metal")
	var polymer := _mat("polymer")
	var tan := _mat("tan")
	_box(m, Vector3(0.06, 0.08, 0.32), Vector3(0, 0, 0), metal)                 # receiver
	_box(m, Vector3(0.068, 0.072, 0.22), Vector3(0, 0, -0.27), tan)             # handguard
	_box(m, Vector3(0.03, 0.015, 0.5), Vector3(0, 0.0475, -0.12), metal)        # top rail
	_cyl(m, 0.011, 0.2, Vector3(0, 0.01, -0.48), metal)                         # barrel
	_cyl(m, 0.017, 0.06, Vector3(0, 0.01, -0.6), polymer)                       # muzzle brake
	_box(m, Vector3(0.045, 0.15, 0.075), Vector3(0, -0.1, -0.07), tan, Vector3(0.22, 0, 0))   # magazine
	_box(m, Vector3(0.04, 0.11, 0.05), Vector3(0, -0.08, 0.1), polymer, Vector3(-0.3, 0, 0))  # grip
	_box(m, Vector3(0.05, 0.08, 0.2), Vector3(0, -0.01, 0.26), tan)             # stock
	_box(m, Vector3(0.012, 0.03, 0.02), Vector3(0, -0.035, 0.02), metal)        # trigger
	# Red-dot optic: a short tube whose centre is the sight line, 0.1 m above the
	# receiver. Looking through it, the HUD draws the dot.
	_box(m, Vector3(0.03, 0.02, 0.05), Vector3(0, 0.065, -0.02), metal)         # mount
	_box(m, Vector3(0.052, 0.008, 0.09), Vector3(0, 0.078, -0.02), polymer)     # housing: bottom
	_box(m, Vector3(0.052, 0.008, 0.09), Vector3(0, 0.122, -0.02), polymer)     # top
	_box(m, Vector3(0.008, 0.052, 0.09), Vector3(-0.022, 0.1, -0.02), polymer)  # left
	_box(m, Vector3(0.008, 0.052, 0.09), Vector3(0.022, 0.1, -0.02), polymer)   # right
	m.set_meta("muzzle", Vector3(0, 0.01, -0.64))
	return m


static func _pistol() -> Node3D:
	var m := Node3D.new()
	m.name = "Pistol"
	var metal := _mat("metal")
	var polymer := _mat("polymer")
	_box(m, Vector3(0.034, 0.035, 0.19), Vector3(0, 0, -0.02), metal)           # slide (top 0.0175)
	_box(m, Vector3(0.031, 0.026, 0.17), Vector3(0, -0.03, -0.025), polymer)    # frame
	_box(m, Vector3(0.031, 0.11, 0.05), Vector3(0, -0.09, 0.05), polymer, Vector3(-0.25, 0, 0))  # grip
	_box(m, Vector3(0.008, 0.02, 0.035), Vector3(0, -0.052, -0.01), polymer)    # trigger guard
	_box(m, Vector3(0.011, 0.012, 0.01), Vector3(-0.0095, 0.0235, 0.06), metal)  # rear sight, left of the notch (top 0.0295)
	_box(m, Vector3(0.011, 0.012, 0.01), Vector3(0.0095, 0.0235, 0.06), metal)   # rear sight, right of the notch
	_box(m, Vector3(0.004, 0.012, 0.008), Vector3(0, 0.0235, -0.105), metal)     # front post
	m.set_meta("muzzle", Vector3(0, 0, -0.125))
	return m


static func _smg() -> Node3D:
	var m := Node3D.new()
	m.name = "SMG"
	var metal := _mat("metal")
	var polymer := _mat("polymer")
	_box(m, Vector3(0.055, 0.075, 0.28), Vector3(0, 0, -0.02), polymer)          # receiver
	_box(m, Vector3(0.028, 0.012, 0.22), Vector3(0, 0.044, -0.02), metal)        # rail
	_cyl(m, 0.012, 0.12, Vector3(0, 0.01, -0.22), metal)                         # barrel
	_cyl(m, 0.02, 0.1, Vector3(0, 0.01, -0.3), polymer)                          # suppressor-style shroud
	_box(m, Vector3(0.04, 0.17, 0.05), Vector3(0, -0.12, -0.08), metal, Vector3(0.1, 0, 0))  # magazine
	_box(m, Vector3(0.04, 0.1, 0.05), Vector3(0, -0.08, 0.07), polymer, Vector3(-0.3, 0, 0))  # grip
	_box(m, Vector3(0.03, 0.05, 0.16), Vector3(0, -0.01, 0.2), metal)            # folding stock
	# Red dot: sight line 0.08 above the receiver
	_box(m, Vector3(0.03, 0.012, 0.04), Vector3(0, 0.056, -0.02), metal)
	_box(m, Vector3(0.044, 0.007, 0.06), Vector3(0, 0.0615, -0.02), polymer)
	_box(m, Vector3(0.044, 0.007, 0.06), Vector3(0, 0.0985, -0.02), polymer)
	_box(m, Vector3(0.007, 0.044, 0.06), Vector3(-0.0185, 0.08, -0.02), polymer)
	_box(m, Vector3(0.007, 0.044, 0.06), Vector3(0.0185, 0.08, -0.02), polymer)
	m.set_meta("muzzle", Vector3(0, 0.01, -0.36))
	return m


static func _shotgun() -> Node3D:
	var m := Node3D.new()
	m.name = "Shotgun"
	var metal := _mat("metal")
	var polymer := _mat("polymer")
	var tan := _mat("tan")
	_box(m, Vector3(0.06, 0.08, 0.26), Vector3(0, 0, 0), metal)                  # receiver
	_cyl(m, 0.016, 0.5, Vector3(0, 0.02, -0.38), metal)                          # barrel
	_cyl(m, 0.014, 0.42, Vector3(0, -0.02, -0.34), metal)                        # magazine tube
	_box(m, Vector3(0.06, 0.06, 0.16), Vector3(0, -0.02, -0.3), tan)             # pump
	_box(m, Vector3(0.045, 0.11, 0.05), Vector3(0, -0.08, 0.1), polymer, Vector3(-0.3, 0, 0))  # grip
	_box(m, Vector3(0.05, 0.08, 0.22), Vector3(0, -0.02, 0.24), tan)             # stock
	_box(m, Vector3(0.008, 0.016, 0.008), Vector3(0, 0.052, -0.6), metal)        # bead (top 0.06)
	_box(m, Vector3(0.03, 0.012, 0.02), Vector3(0, 0.046, 0.08), metal)          # rear groove (top 0.052)
	m.set_meta("muzzle", Vector3(0, 0.02, -0.66))
	return m


static func _sniper() -> Node3D:
	var m := Node3D.new()
	m.name = "Sniper"
	var metal := _mat("metal")
	var polymer := _mat("polymer")
	var tan := _mat("tan")
	_box(m, Vector3(0.06, 0.08, 0.34), Vector3(0, 0, 0), metal)                  # receiver
	_cyl(m, 0.013, 0.6, Vector3(0, 0.01, -0.46), metal)                          # barrel
	_cyl(m, 0.02, 0.07, Vector3(0, 0.01, -0.78), polymer)                        # muzzle brake
	_box(m, Vector3(0.07, 0.08, 0.34), Vector3(0, -0.02, -0.28), tan)            # forestock
	_box(m, Vector3(0.04, 0.1, 0.05), Vector3(0, -0.08, 0.12), polymer, Vector3(-0.3, 0, 0))  # grip
	_box(m, Vector3(0.055, 0.1, 0.26), Vector3(0, -0.02, 0.3), tan)              # stock
	_box(m, Vector3(0.04, 0.1, 0.06), Vector3(0, -0.09, -0.06), metal)           # magazine
	_box(m, Vector3(0.012, 0.012, 0.05), Vector3(0.04, 0.03, 0.06), metal)       # bolt handle
	# Scope: tube centred 0.1 above the receiver
	_cyl(m, 0.022, 0.3, Vector3(0, 0.1, -0.02), polymer)
	_cyl(m, 0.03, 0.05, Vector3(0, 0.1, -0.18), polymer)
	_cyl(m, 0.028, 0.04, Vector3(0, 0.1, 0.13), polymer)
	_box(m, Vector3(0.02, 0.06, 0.02), Vector3(0, 0.06, -0.08), metal)           # mounts
	_box(m, Vector3(0.02, 0.06, 0.02), Vector3(0, 0.06, 0.06), metal)
	m.set_meta("muzzle", Vector3(0, 0.01, -0.82))
	return m


static func _launcher() -> Node3D:
	var m := Node3D.new()
	m.name = "Launcher"
	var metal := _mat("metal")
	var polymer := _mat("polymer")
	var tube := _mat("olive")
	_cyl(m, 0.055, 0.95, Vector3(0, 0, -0.15), tube)                             # tube
	_cyl(m, 0.065, 0.08, Vector3(0, 0, -0.62), polymer)                          # front ring
	_cyl(m, 0.07, 0.1, Vector3(0, 0, 0.32), polymer)                             # rear flare
	_box(m, Vector3(0.04, 0.12, 0.05), Vector3(0, -0.1, -0.05), polymer, Vector3(-0.2, 0, 0))  # grip
	_box(m, Vector3(0.04, 0.1, 0.05), Vector3(0, -0.09, -0.3), polymer)          # front grip
	_box(m, Vector3(0.03, 0.05, 0.08), Vector3(-0.06, 0.08, -0.1), metal)        # sight (centre 0.08 up, 0.06 left)
	_box(m, Vector3(0.008, 0.02, 0.008), Vector3(-0.06, 0.1, -0.06), metal)
	m.set_meta("muzzle", Vector3(0, 0, -0.66))
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_add(parent, mesh, pos, rot, mat)


static func _cyl(parent: Node3D, radius: float, length: float, pos: Vector3, mat: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 12
	mesh.rings = 1
	_add(parent, mesh, pos, Vector3(PI * 0.5, 0, 0), mat)


static func _add(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _mat(kind: String) -> StandardMaterial3D:
	if _materials.has(kind):
		return _materials[kind]
	var m := StandardMaterial3D.new()
	match kind:
		"metal":
			m.albedo_color = Color(0.13, 0.135, 0.14)
			m.metallic = 0.35
			m.roughness = 0.55
		"polymer":
			m.albedo_color = Color(0.07, 0.07, 0.07)
			m.roughness = 0.8
		"tan":  # "flat dark earth" furniture
			m.albedo_color = Color(0.5, 0.42, 0.29)
			m.roughness = 0.75
		"olive":
			m.albedo_color = Color(0.3, 0.33, 0.22)
			m.roughness = 0.7
	_materials[kind] = m
	return m
