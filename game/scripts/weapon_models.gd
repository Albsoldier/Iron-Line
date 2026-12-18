## First-person weapon models, built from simple shapes until real models arrive.
## Each model's origin is the receiver; its sight line (the rifle's optic centre, the
## pistol's sight tops) sits at the height that weapon_data.gd's `aim_pos` puts at
## the centre of the screen.
## The muzzle position is stored as the "muzzle" meta.
extends RefCounted

static var _materials := {}


static func build(id: String) -> Node3D:
	match id:
		"pistol":
			return _pistol()
	return _rifle()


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
	_materials[kind] = m
	return m
