## The player's first-person arms: sleeves, cuffs and gloved hands holding each gun,
## built from simple low-poly shapes. They are added to each weapon's model, so they
## move with it (aiming, recoil, reloads, switching, sway) and hide behind a scope.
##
## Per weapon, in the weapon model's space (metres; the gun points along -Z and its
## grip point is at the origin): where the right hand grips, where the left hand
## supports, and how the left hand holds ("under" a handguard, or "wrap" around
## the right hand for a two-handed pistol grip).
extends RefCounted

const HANDS := {
	"rifle": {"right": Vector3(0.0, -0.07, 0.06), "left": Vector3(0.0, -0.014, -0.27), "left_style": "under"},
	"smg": {"right": Vector3(0.0, -0.05, 0.12), "left": Vector3(-0.004, -0.085, -0.066), "left_style": "wrap"},
	"shotgun": {"right": Vector3(0.0, -0.03, 0.08), "left": Vector3(0.0, -0.022, -0.24), "left_style": "under"},
	"sniper": {"right": Vector3(0.0, -0.074, 0.157), "left": Vector3(0.0, -0.042, -0.2), "left_style": "under"},
	"pistol": {"right": Vector3(0.0, -0.058, 0.05), "left": Vector3(-0.02, -0.066, 0.044), "left_style": "wrap"},
	"launcher": {"right": Vector3(0.0, -0.13, -0.05), "left": Vector3(0.0, -0.12, -0.3), "left_style": "under"},
	# Phase 18 (arsenal_designs.gd).
	"ar_bullpup": {"right": Vector3(0.0, -0.049, 0.018), "left": Vector3(0.0, -0.026, -0.2), "left_style": "under"},
	"ar_battle": {"right": Vector3(0.0, -0.032, 0.048), "left": Vector3(0.0, -0.019, -0.33), "left_style": "under"},
	"ar_raider": {"right": Vector3(0.0, -0.049, 0.048), "left": Vector3(0.0, -0.023, -0.28), "left_style": "under"},
	"smg_wasp": {"right": Vector3(0.0, -0.049, 0.018), "left": Vector3(0.0, -0.06, -0.1), "left_style": "under"},
	"smg_tunnel": {"right": Vector3(0.0, -0.048, 0.048), "left": Vector3(0.0, -0.012, -0.2), "left_style": "under"},
	"lmg_anvil": {"right": Vector3(0.0, -0.064, 0.078), "left": Vector3(0.0, 0.004, -0.27), "left_style": "under"},
	"lmg_bulwark": {"right": Vector3(0.0, -0.052, 0.058), "left": Vector3(0.0, -0.014, -0.3), "left_style": "under"},
	"dmr_warden": {"right": Vector3(0.0, -0.07, 0.06), "left": Vector3(0.0, -0.011, -0.32), "left_style": "under"},
	"dmr_ranger": {"right": Vector3(0.0, -0.074, 0.075), "left": Vector3(0.0, -0.04, -0.35), "left_style": "under"},
	"sniper_breaker": {"right": Vector3(0.0, -0.064, 0.068), "left": Vector3(0.0, -0.043, -0.28), "left_style": "under"},
	"shotgun_riot": {"right": Vector3(0.0, -0.054, 0.048), "left": Vector3(0.0, -0.013, -0.3), "left_style": "under"},
	"pistol_magnum": {"right": Vector3(0.0, -0.045, 0.035), "left": Vector3(-0.02, -0.053, 0.03), "left_style": "wrap"},
	"pistol_viper": {"right": Vector3(0.0, -0.06, 0.04), "left": Vector3(0.0, -0.05, -0.125), "left_style": "wrap"},
}

## Where each elbow sits relative to its hand (down, back and out, towards the
## bottom of the screen), and the shoulder beyond it.
const RIGHT_ELBOW := Vector3(0.15, -0.22, 0.24)
const LEFT_ELBOW := Vector3(-0.2, -0.2, 0.22)
const UPPER_ARM := Vector3(0.05, -0.14, 0.26)

const SLEEVE := Color(0.27, 0.31, 0.21)
## Sleeve colours, unlocked by level (data/progression.json): id -> [sleeve, cuff].
const CAMOS := {
	"woodland": [Color(0.27, 0.31, 0.21), Color(0.21, 0.24, 0.17)],
	"desert": [Color(0.56, 0.48, 0.34), Color(0.44, 0.37, 0.26)],
	"urban": [Color(0.42, 0.43, 0.45), Color(0.3, 0.31, 0.33)],
	"night": [Color(0.12, 0.13, 0.15), Color(0.07, 0.08, 0.09)],
}
const CUFF := Color(0.21, 0.24, 0.17)
const GLOVE := Color(0.13, 0.12, 0.11)

static var _mats := {}


## Adds arms holding weapon `id` to its first-person `model`.
static func add_to(model: Node3D, id: String, camo := "woodland") -> void:
	if not HANDS.has(id):
		return
	var colours: Array = CAMOS.get(camo, CAMOS.woodland)
	var sleeve := _mat("sleeve_" + camo, colours[0])
	var cuff := _mat("cuff_" + camo, colours[1])
	var info: Dictionary = HANDS[id]
	var arms := Node3D.new()
	arms.name = "Arms"
	model.add_child(arms)
	var right: Vector3 = info.right
	var left: Vector3 = info.left
	_arm(arms, right, right + RIGHT_ELBOW, sleeve, cuff)
	_fist(arms, right, 1.0)
	_arm(arms, left, left + LEFT_ELBOW, sleeve, cuff)
	if String(info.left_style) == "wrap":
		_fist(arms, left, -1.0)
	else:
		_support_hand(arms, left)


## A forearm from the wrist to the elbow, then the upper arm going off screen.
static func _arm(parent: Node3D, hand: Vector3, elbow: Vector3, sleeve: Material, cuff: Material) -> void:
	var wrist := hand + (elbow - hand).normalized() * 0.05
	_limb(parent, hand, wrist, 0.024, 0.026, _mat("glove", GLOVE))                     # wrist
	_limb(parent, wrist, wrist + (elbow - wrist).normalized() * 0.045, 0.03, 0.032, cuff)
	_limb(parent, wrist + (elbow - wrist).normalized() * 0.04, elbow, 0.032, 0.04, sleeve)
	_limb(parent, elbow, elbow + UPPER_ARM, 0.04, 0.048, sleeve)
	_sphere(parent, elbow, 0.04, sleeve)


## A gloved fist around a pistol grip: the back of the hand, curled fingers in front
## of the grip, and a thumb along its side. `side` is 1 for the right hand, -1 left.
static func _fist(parent: Node3D, at: Vector3, side: float) -> void:
	var glove := _mat("glove", GLOVE)
	var hand := Node3D.new()
	hand.position = at
	hand.rotation.x = 0.28  # grips lean back
	parent.add_child(hand)
	_box(hand, Vector3(0.026, 0.085, 0.075), Vector3(side * 0.03, 0.0, 0.0), glove)       # back of the hand
	_box(hand, Vector3(0.075, 0.08, 0.024), Vector3(0.0, -0.002, -0.04), glove)           # fingers, front of the grip
	_box(hand, Vector3(0.07, 0.022, 0.07), Vector3(0.0, -0.045, -0.005), glove)          # little finger, under
	_box(hand, Vector3(0.02, 0.022, 0.06), Vector3(-side * 0.03, 0.035, -0.015), glove, Vector3(0.0, 0.0, side * 0.3))  # thumb


## A gloved hand cupping a handguard from below: palm under it, fingers curling up
## one side and the thumb up the other.
static func _support_hand(parent: Node3D, at: Vector3) -> void:
	var glove := _mat("glove", GLOVE)
	var hand := Node3D.new()
	hand.position = at
	parent.add_child(hand)
	_box(hand, Vector3(0.07, 0.026, 0.1), Vector3(0.0, -0.012, 0.0), glove)             # palm
	_box(hand, Vector3(0.02, 0.05, 0.085), Vector3(0.043, 0.012, -0.004), glove)         # fingers, far side
	_box(hand, Vector3(0.018, 0.04, 0.06), Vector3(-0.042, 0.01, 0.015), glove)          # thumb, near side


static func _limb(parent: Node3D, a: Vector3, b: Vector3, r_a: float, r_b: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_a
	mesh.bottom_radius = r_b
	mesh.height = a.distance_to(b)
	mesh.radial_segments = 8
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The cylinder runs along its local +Y: point +Y from b to a.
	var y := (a - b).normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	parent.add_child(mi)


static func _sphere(parent: Node3D, at: Vector3, r: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _mat(key: String, color: Color) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		_mats[key] = m
	return _mats[key]
