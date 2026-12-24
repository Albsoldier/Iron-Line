## The Phase 18 weapons' shapes: thirteen original, fictional designs made in code with
## the Phase 15 kit (weapon_kit.gd) and the same conventions as weapon_designs.gd
## (barrel along -Z, grip point at the origin, markers, default parts by attachment id,
## the gun's own iron sights as "base_sight" when it has some). No real weapon is
## copied; each has its own layout so it reads apart at a glance.
## weapon_designs.gd calls these; nothing else should.
extends RefCounted

const WeaponKit := preload("res://scripts/weapons/weapon_kit.gd")


static func build(id: String, d: Dictionary) -> bool:
	match id:
		"ar_bullpup":
			_bullpup(d)
		"ar_battle":
			_battle(d)
		"ar_raider":
			_raider(d)
		"smg_wasp":
			_wasp(d)
		"smg_tunnel":
			_tunnel(d)
		"lmg_anvil":
			_anvil(d)
		"lmg_bulwark":
			_bulwark(d)
		"dmr_warden":
			_warden(d)
		"dmr_ranger":
			_ranger(d)
		"sniper_breaker":
			_breaker(d)
		"shotgun_riot":
			_riot(d)
		"pistol_magnum":
			_magnum(d)
		"pistol_viper":
			_viper(d)
		_:
			return false
	return true


static func _pts(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in a:
		out.append(Vector2(p[0], p[1]))
	return out


static func _part(d: Dictionary, marker: String, id: String) -> void:
	d.parts[marker] = {"id": id}


# --- Shared pieces ----------------------------------------------------------------------

## An angled pistol grip whose front top corner is at (z, y), and its trigger group.
static func _grip(k: WeaponKit, z: float, y: float, finish := "polymer", trigger_z := -1.0) -> void:
	k.profile(finish, _pts([[z, y], [z + 0.04, y], [z + 0.062, y - 0.102], [z + 0.056, y - 0.112], [z + 0.032, y - 0.116],
			[z + 0.024, y - 0.092], [z + 0.014, y - 0.06], [z + 0.006, y - 0.03]]), -0.0145, 0.0145, 0.002)
	var tz := trigger_z if trigger_z > -0.5 else z - 0.008
	k.box("metal", Vector3(-0.0055, y - 0.027, tz - 0.05), Vector3(0.0055, y - 0.021, tz + 0.012))      # guard, bottom
	k.box("metal", Vector3(-0.0055, y - 0.025, tz - 0.054), Vector3(0.0055, y, tz - 0.046))             # its front
	k.profile("steel", _pts([[tz - 0.03, y], [tz - 0.024, y], [tz - 0.021, y - 0.018], [tz - 0.027, y - 0.02]]), -0.0026, 0.0026, 0.0006)


## Iron sights on top of the gun: a rear aperture at z_rear and a front post at z_front,
## their sight line at height y. Returns the sight point (the rear aperture).
## `front_base_y` is where the front sight stands (the barrel's top), when it isn't
## on the same surface as the rear one.
static func _irons(k: WeaponKit, base_y: float, y: float, z_rear: float, z_front: float, post := true, front_base_y := -1.0) -> Vector3:
	var fy := front_base_y if front_base_y > -0.5 else base_y
	k.box("metal", Vector3(-0.008, base_y, z_rear - 0.008), Vector3(0.008, y - 0.006, z_rear + 0.008), 0.0008)
	k.ring("metal", 0.0062, 0.0026, Vector2(0, y), z_rear - 0.0025, z_rear + 0.0025, 12)
	if fy < base_y - 0.004:
		k.box("metal", Vector3(-0.009, fy - 0.004, z_front - 0.01), Vector3(0.009, base_y, z_front + 0.01), 0.001)   # sight base on the barrel
	if post:
		k.box("metal", Vector3(-0.0085, base_y, z_front - 0.006), Vector3(-0.0055, y + 0.004, z_front + 0.006), 0.0005)
		k.box("metal", Vector3(0.0055, base_y, z_front - 0.006), Vector3(0.0085, y + 0.004, z_front + 0.006), 0.0005)
	k.box("steel", Vector3(-0.0012, base_y, z_front - 0.0012), Vector3(0.0012, y, z_front + 0.0012), 0.0003)
	return Vector3(0, y, z_rear)


## A folded bipod under the barrel, from z0 forward to z1.
static func _bipod(k: WeaponKit, y: float, z0: float, z1: float) -> void:
	k.box("metal", Vector3(-0.012, y - 0.012, z0 - 0.012), Vector3(0.012, y, z0 + 0.012), 0.0012)
	for side in [-1.0, 1.0]:
		k.box("metal", Vector3(side * 0.012 - 0.003, y - 0.016, z1), Vector3(side * 0.012 + 0.003, y - 0.009, z0), 0.0006)
		k.box("rubber", Vector3(side * 0.012 - 0.004, y - 0.018, z1 - 0.012), Vector3(side * 0.012 + 0.004, y - 0.007, z1), 0.0008)


# --- BX-3 Bullpup ---------------------------------------------------------------------
# A bullpup: one long polymer shell from the muzzle shroud to the butt, the magazine
# behind the pistol grip, a top rail with a holographic sight.

static func _bullpup(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.045
	k.profile("polymer", _pts([[-0.3, 0.022], [-0.3, 0.07], [0.2, 0.07], [0.235, 0.05], [0.235, -0.09], [0.215, -0.1],
			[0.17, -0.1], [0.16, -0.02], [0.06, -0.02], [0.02, 0.0], [-0.1, -0.005], [-0.26, 0.0]]), -0.021, 0.021, 0.004)
	k.box("rubber", Vector3(-0.022, -0.1, 0.232), Vector3(0.022, 0.07, 0.246), 0.003)                         # butt pad
	k.side_slots(0.021, 0.02, 0.05, -0.27, -0.12)                                                              # handguard vents
	k.side_slots(0.021, -0.06, -0.03, 0.17, 0.215)                                                             # cheek grooves
	k.slot(Vector3(0.0205, 0.025, 0.085), Vector3(0.0215, 0.05, 0.15))                                         # ejection port (right)
	k.box("metal", Vector3(-0.026, 0.05, 0.12), Vector3(-0.02, 0.058, 0.15), 0.0008)                            # charging handle
	_grip(k, 0.0, -0.005, "polymer")
	k.profile("metal", _pts([[0.08, -0.02], [0.14, -0.02], [0.15, -0.09], [0.135, -0.12], [0.1, -0.118], [0.088, -0.07]]), -0.0118, 0.0118, 0.0018)   # magazine (behind the grip)
	k.rail("metal", -0.27, 0.18, 0.072)
	k.tube("steel", 0.009, Vector2(0, bore), -0.42, -0.3)
	_part(d, "OpticMount", "holo")
	_part(d, "Muzzle", "birdcage")
	d.markers = {"OpticMount": Vector3(0, 0.0815, -0.05), "UnderbarrelMount": Vector3(0, -0.005, -0.2),
			"Muzzle": Vector3(0, bore, -0.42), "MagazineSlot": Vector3(0, -0.02, 0.11), "StockSlot": Vector3(0, 0.0, 0.235),
			"CosmeticSlot": Vector3(-0.021, 0.03, 0.05), "EjectionPort": Vector3(0.0215, 0.038, 0.118)}


# --- FR-17 Battle Rifle -----------------------------------------------------------------
# A long, heavy rifle: a milled steel receiver, flat-dark-earth furniture, a 20-round
# box magazine, its own aperture iron sights, a rail section over the receiver.

static func _battle(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.04
	k.profile("metal", _pts([[0.09, 0.012], [0.09, 0.064], [-0.17, 0.064], [-0.17, 0.012]]), -0.015, 0.015, 0.0022)   # receiver
	k.slot(Vector3(0.0145, 0.03, -0.06), Vector3(0.0155, 0.052, 0.02))
	k.box("steel", Vector3(-0.024, 0.04, -0.1), Vector3(-0.015, 0.048, -0.07), 0.0008)                          # charging handle (left)
	k.profile("fde", _pts([[-0.17, 0.0], [-0.45, 0.004], [-0.46, 0.058], [-0.17, 0.064]]), -0.022, 0.022, 0.004) # long handguard
	for i in 7:
		k.side_slots(0.022, 0.028, 0.038, -0.43 + i * 0.038, -0.405 + i * 0.038)
	k.tube("steel", 0.0095, Vector2(0, bore), -0.62, -0.46)
	k.box("metal", Vector3(-0.012, bore - 0.012, -0.54), Vector3(0.012, bore + 0.028, -0.52), 0.001)            # gas block / front sight base
	_grip(k, 0.03, 0.012, "fde", 0.03)
	k.profile("metal", _pts([[-0.04, 0.012], [-0.1, 0.012], [-0.106, -0.075], [-0.098, -0.11], [-0.04, -0.11], [-0.036, -0.075]]), -0.013, 0.013, 0.0018)   # 20-round magazine
	k.box("polymer", Vector3(-0.0135, -0.118, -0.104), Vector3(0.0135, -0.108, -0.034), 0.0012)
	k.profile("fde", _pts([[0.09, 0.064], [0.3, 0.05], [0.305, -0.09], [0.28, -0.098], [0.17, -0.05], [0.09, -0.01]]), -0.019, 0.019, 0.0028)   # fixed stock
	k.box("rubber", Vector3(-0.02, -0.1, 0.302), Vector3(0.02, 0.054, 0.316), 0.002)
	k.rail("metal", -0.16, 0.06, 0.066)
	var sight := _irons(k, 0.064, 0.09, 0.075, -0.53)
	_part(d, "Muzzle", "birdcage")
	d.base_sight = sight
	d.base_eye_relief = 0.24
	d.markers = {"OpticMount": Vector3(0, 0.0755, -0.06), "UnderbarrelMount": Vector3(0, 0.004, -0.36),
			"Muzzle": Vector3(0, bore, -0.62), "MagazineSlot": Vector3(0, 0.012, -0.07), "StockSlot": Vector3(0, 0.0, 0.09),
			"CosmeticSlot": Vector3(-0.015, 0.04, 0.0), "EjectionPort": Vector3(0.0155, 0.041, -0.02)}


# --- T-41 Raider ----------------------------------------------------------------------
# A stamped-steel receiver with a ribbed dust cover, polymer handguards above and below
# the barrel, a curved 30-round magazine, a side-folding skeleton stock, iron sights on
# the dust cover and the gas block.

static func _raider(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.038
	k.profile("metal", _pts([[0.1, -0.005], [0.1, 0.05], [0.06, 0.062], [-0.15, 0.062], [-0.15, -0.005]]), -0.0145, 0.0145, 0.002)
	for i in 5:
		k.box("metal", Vector3(-0.012, 0.062, 0.04 - i * 0.035), Vector3(0.012, 0.0645, 0.05 - i * 0.035), 0.0005)   # dust cover ribs
	k.slot(Vector3(0.0142, 0.02, -0.07), Vector3(0.015, 0.045, 0.0))
	k.box("steel", Vector3(0.0145, 0.035, -0.11), Vector3(0.024, 0.043, -0.09), 0.0008)                         # charging handle (right)
	k.box("steel", Vector3(0.0145, 0.002, -0.02), Vector3(0.017, 0.03, 0.04), 0.0005)                           # selector lever
	k.profile("polymer", _pts([[-0.15, bore - 0.004], [-0.37, bore - 0.004], [-0.37, bore + 0.026], [-0.15, bore + 0.03]]), -0.017, 0.017, 0.003)   # upper handguard
	k.profile("polymer", _pts([[-0.15, -0.005], [-0.38, 0.004], [-0.38, bore - 0.006], [-0.15, bore - 0.006]]), -0.02, 0.02, 0.004)   # lower handguard
	for i in 3:
		k.side_slots(0.02, 0.006, 0.024, -0.35 + i * 0.06, -0.32 + i * 0.06)
	k.tube("steel", 0.0085, Vector2(0, bore), -0.5, -0.37)
	k.box("metal", Vector3(-0.011, bore - 0.01, -0.43), Vector3(0.011, bore + 0.034, -0.41), 0.001)             # front sight block
	_grip(k, 0.03, -0.005, "polymer", 0.035)
	k.profile("metal", _pts([[-0.035, -0.005], [-0.095, -0.005], [-0.11, -0.06], [-0.13, -0.118], [-0.09, -0.13], [-0.07, -0.075], [-0.05, -0.04]]), -0.012, 0.012, 0.0018)   # curved magazine
	for i in 3:
		k.side_slots(0.012, -0.03 - i * 0.03, -0.024 - i * 0.03, -0.085 - i * 0.012, -0.065 - i * 0.012)
	# Side-folding skeleton stock (unfolded).
	k.box("metal", Vector3(-0.006, 0.02, 0.1), Vector3(0.006, 0.032, 0.29), 0.0012)
	k.profile("metal", _pts([[0.1, -0.005], [0.12, -0.005], [0.29, -0.07], [0.29, -0.082], [0.276, -0.082], [0.1, -0.017]]), -0.006, 0.006, 0.0012)
	k.box("rubber", Vector3(-0.015, -0.088, 0.286), Vector3(0.015, 0.036, 0.298), 0.002)
	var sight := _irons(k, 0.0645, 0.082, 0.02, -0.42, true)
	_part(d, "Muzzle", "compensator")
	d.base_sight = sight
	d.base_eye_relief = 0.24
	d.markers = {"OpticMount": Vector3(0, 0.0645, -0.06), "UnderbarrelMount": Vector3(0, 0.002, -0.3),
			"Muzzle": Vector3(0, bore, -0.5), "MagazineSlot": Vector3(0, -0.005, -0.065), "StockSlot": Vector3(0, 0.0, 0.1),
			"CosmeticSlot": Vector3(-0.0145, 0.03, -0.02), "EjectionPort": Vector3(0.015, 0.033, -0.035)}


# --- PD-9 Wasp ------------------------------------------------------------------------
# A personal defence weapon: a rounded bullpup body with a translucent-looking magazine
# lying along its top, an integrated front grip, a mini reflex sight on the rail.

static func _wasp(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.032
	k.profile("polymer", _pts([[-0.22, 0.0], [-0.22, 0.058], [-0.17, 0.07], [0.16, 0.07], [0.2, 0.04], [0.2, -0.09], [0.185, -0.098],
			[0.14, -0.098], [0.13, -0.02], [0.07, -0.02], [0.03, -0.005], [-0.06, -0.005], [-0.08, -0.06], [-0.11, -0.062], [-0.12, -0.005]]), -0.022, 0.022, 0.005)
	k.box("metal", Vector3(-0.016, 0.07, -0.18), Vector3(0.016, 0.084, 0.12), 0.002)                           # magazine along the top
	k.box("glass", Vector3(-0.0165, 0.073, -0.15), Vector3(0.0165, 0.081, 0.08), 0.0)                          # its window (rounds showing)
	k.rail("metal", -0.02, 0.11, 0.0845, 0.018)
	k.side_slots(0.022, 0.01, 0.045, -0.2, -0.12)
	k.box("rubber", Vector3(-0.023, -0.098, 0.198), Vector3(0.023, 0.06, 0.21), 0.003)
	_grip(k, 0.0, -0.005, "polymer")
	k.tube("steel", 0.0075, Vector2(0, bore), -0.25, -0.22)
	_part(d, "OpticMount", "reflex_mini")
	_part(d, "Muzzle", "thread_cap")
	d.markers = {"OpticMount": Vector3(0, 0.0915, 0.03), "UnderbarrelMount": Vector3(0, -0.06, -0.1),
			"Muzzle": Vector3(0, bore, -0.25), "MagazineSlot": Vector3(0, 0.07, -0.03), "StockSlot": Vector3(0, 0.0, 0.2),
			"CosmeticSlot": Vector3(-0.022, 0.03, 0.05), "EjectionPort": Vector3(0.0, -0.098, 0.165)}


# --- M45 Tunnel -----------------------------------------------------------------------
# A tube receiver with a ventilated barrel jacket, a straight 30-round stick magazine,
# a wire stock, a cocking knob on top and simple iron sights.

static func _tunnel(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.03
	k.tube("metal", 0.019, Vector2(0, bore), -0.13, 0.12, 0, 0.002)                                             # receiver tube
	k.tube("metal", 0.016, Vector2(0, bore), -0.3, -0.13, 10, 0.0015)                                           # barrel jacket
	for i in 4:
		k.side_slots(0.0158, bore - 0.005, bore + 0.005, -0.28 + i * 0.035, -0.265 + i * 0.035)
	k.tube("steel", 0.007, Vector2(0, bore), -0.32, -0.3)
	k.tube("steel", 0.006, Vector2.ZERO, 0.0, 0.016, 10, 0.001, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, bore + 0.018, 0.02)))   # cocking knob
	k.profile("metal", _pts([[0.06, 0.012], [-0.08, 0.012], [-0.09, -0.004], [0.06, -0.004]]), -0.012, 0.012, 0.0015)   # trigger housing
	_grip(k, 0.03, -0.004, "rubber", 0.03)
	k.box("metal", Vector3(-0.0115, -0.13, -0.085), Vector3(0.0115, 0.012, -0.055), 0.0016)                      # stick magazine
	k.box("metal", Vector3(-0.013, -0.006, -0.092), Vector3(0.013, 0.012, -0.048), 0.0015)                      # magazine well
	# Wire stock.
	for y in [0.02, -0.05]:
		k.tube("steel", 0.0045, Vector2(0, y), 0.12, 0.31, 8)
	k.box("steel", Vector3(-0.018, -0.07, 0.305), Vector3(0.018, 0.035, 0.315), 0.0012)
	var sight := _irons(k, bore + 0.019, bore + 0.034, 0.1, -0.29, false)
	_part(d, "Muzzle", "thread_cap")
	d.base_sight = sight
	d.base_eye_relief = 0.24
	d.markers = {"OpticMount": Vector3(0, bore + 0.019, -0.03), "UnderbarrelMount": Vector3(0, bore - 0.016, -0.22),
			"Muzzle": Vector3(0, bore, -0.32), "MagazineSlot": Vector3(0, -0.004, -0.07), "StockSlot": Vector3(0, 0.0, 0.12),
			"CosmeticSlot": Vector3(-0.019, bore, -0.05), "EjectionPort": Vector3(0.019, bore, -0.04)}


# --- MG-60 Anvil ----------------------------------------------------------------------
# A belt-fed machine gun: a deep receiver with a hinged feed cover, a box of belted
# rounds on the left, a heavy barrel with a carry handle, a folded bipod, a solid stock.

static func _anvil(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.045
	k.profile("metal", _pts([[0.1, -0.02], [0.1, 0.07], [-0.2, 0.07], [-0.2, -0.02]]), -0.024, 0.024, 0.0028)     # receiver
	k.profile("metal", _pts([[0.06, 0.07], [0.06, 0.085], [-0.16, 0.085], [-0.18, 0.07]]), -0.023, 0.023, 0.0025)  # feed cover
	k.rail("metal", -0.15, 0.05, 0.087, 0.02)
	k.box("metal", Vector3(-0.07, -0.08, -0.15), Vector3(-0.024, 0.03, -0.02), 0.0025)                          # ammunition box (left)
	k.box("od", Vector3(-0.071, -0.07, -0.14), Vector3(-0.069, 0.02, -0.03), 0.0)                                # its label panel
	for i in 6:
		k.box("steel", Vector3(-0.034, 0.03 + i * 0.0001, -0.13 + i * 0.016), Vector3(-0.024, 0.042, -0.122 + i * 0.016), 0.0006)   # belt links
	k.tube("steel", 0.013, Vector2(0, bore), -0.66, -0.2, 0, 0.0015)                                            # heavy barrel
	k.tube("metal", 0.018, Vector2(0, bore), -0.34, -0.2, 10, 0.0015)                                           # barrel collar
	k.box("metal", Vector3(-0.008, bore + 0.018, -0.33), Vector3(0.008, bore + 0.03, -0.31), 0.001)            # carry handle posts
	k.box("metal", Vector3(-0.008, bore + 0.018, -0.24), Vector3(0.008, bore + 0.03, -0.22), 0.001)
	k.box("polymer", Vector3(-0.01, bore + 0.03, -0.335), Vector3(0.01, bore + 0.042, -0.215), 0.002)
	_bipod(k, bore - 0.013, -0.58, -0.38)
	_grip(k, 0.06, -0.02, "polymer", 0.06)
	k.profile("polymer", _pts([[0.1, 0.06], [0.34, 0.05], [0.345, -0.1], [0.32, -0.11], [0.18, -0.06], [0.1, -0.02]]), -0.021, 0.021, 0.003)   # stock
	k.box("rubber", Vector3(-0.022, -0.112, 0.342), Vector3(0.022, 0.055, 0.356), 0.002)
	var sight := _irons(k, 0.087, 0.112, 0.04, -0.62, true, bore + 0.013)
	_part(d, "Muzzle", "birdcage")
	d.base_sight = sight
	d.base_eye_relief = 0.24
	d.markers = {"OpticMount": Vector3(0, 0.0975, -0.06), "UnderbarrelMount": Vector3(0, -0.02, -0.25),
			"Muzzle": Vector3(0, bore, -0.66), "MagazineSlot": Vector3(-0.047, -0.08, -0.085), "StockSlot": Vector3(0, 0.0, 0.1),
			"CosmeticSlot": Vector3(0.024, 0.03, -0.05), "EjectionPort": Vector3(0.0, -0.02, -0.05)}


# --- L-36 Bulwark ---------------------------------------------------------------------
# A drum-fed light machine gun on a rifle-style receiver: a heavy profile barrel, a
# 75-round drum under the receiver, a ribbed handguard, a folded bipod, a holographic sight.

static func _bulwark(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.042
	var top := 0.071
	k.profile("metal", _pts([[0.088, 0.02], [0.088, top], [-0.16, top], [-0.16, 0.02]]), -0.0145, 0.0145, 0.002)
	k.profile("metal", _pts([[0.085, 0.02], [0.085, -0.008], [-0.11, -0.008], [-0.12, 0.02]]), -0.0135, 0.0135, 0.002)
	k.rail("metal", -0.45, 0.088, top + 0.002)
	k.tube("polymer", 0.033, Vector2(0, bore), -0.45, -0.16, 8, 0.003)                                          # handguard
	for i in 5:
		k.box("polymer", Vector3(-0.0345, bore - 0.005, -0.43 + i * 0.05), Vector3(0.0345, bore + 0.005, -0.415 + i * 0.05), 0.0012)   # ribs
	k.tube("steel", 0.0115, Vector2(0, bore), -0.62, -0.45, 0, 0.0012)
	_bipod(k, bore - 0.033, -0.44, -0.26)
	# The drum: two round halves and its feed neck.
	k.box("metal", Vector3(-0.012, -0.05, -0.09), Vector3(0.012, -0.008, -0.035), 0.0015)
	for side in [-1.0, 1.0]:
		k.tube("metal", 0.052, Vector2.ZERO, 0.0, 0.026, 0, 0.003, Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * 0.0, -0.1, -0.06)))
	_grip(k, 0.04, -0.008, "polymer", 0.045)
	k.profile("polymer", _pts([[0.088, 0.06], [0.28, 0.045], [0.285, -0.09], [0.27, -0.096], [0.17, -0.05], [0.088, -0.005]]), -0.018, 0.018, 0.0025)
	k.box("rubber", Vector3(-0.019, -0.098, 0.282), Vector3(0.019, 0.05, 0.296), 0.002)
	_part(d, "OpticMount", "holo")
	_part(d, "Muzzle", "birdcage")
	d.markers = {"OpticMount": Vector3(0, top + 0.0095, -0.04), "UnderbarrelMount": Vector3(0, bore - 0.033, -0.35),
			"Muzzle": Vector3(0, bore, -0.62), "MagazineSlot": Vector3(0, -0.008, -0.06), "StockSlot": Vector3(0, 0.0, 0.088),
			"CosmeticSlot": Vector3(-0.0145, 0.045, 0.0), "EjectionPort": Vector3(0.0145, 0.041, -0.01)}


# --- MR-10 Warden ---------------------------------------------------------------------
# A semi-automatic marksman rifle: a flat-top receiver, a long free-float handguard, a
# fluted barrel, a 15-round magazine, an adjustable precision stock, a 3x scope.

static func _warden(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.042
	var top := 0.071
	k.profile("metal", _pts([[0.088, 0.02], [0.088, top], [-0.155, top], [-0.155, 0.02]]), -0.014, 0.014, 0.002)
	k.profile("metal", _pts([[0.085, 0.02], [0.085, -0.008], [0.05, -0.028], [-0.02, -0.028], [-0.022, -0.05], [-0.09, -0.05], [-0.1, -0.022], [-0.118, 0.02]]), -0.013, 0.013, 0.002)
	k.slot(Vector3(0.0138, 0.031, -0.045), Vector3(0.0146, 0.052, 0.025))
	k.tube("od", 0.03, Vector2(0, bore), -0.5, -0.155, 8, 0.0025)                                              # handguard (olive)
	var z := -0.48
	while z < -0.2:
		k.side_slots(0.0278, bore - 0.006, bore + 0.006, z, z + 0.04)
		z += 0.06
	k.rail("metal", -0.49, 0.088, top + 0.002)
	k.tube("steel", 0.0105, Vector2(0, bore), -0.7, -0.5, 0, 0.0012, Transform3D.IDENTITY, 0.009)              # fluted barrel
	for i in 6:
		var a := TAU * i / 6.0
		k.slot(Vector3(cos(a) * 0.0098 - 0.0012, bore + sin(a) * 0.0098 - 0.0012, -0.66), Vector3(cos(a) * 0.0098 + 0.0012, bore + sin(a) * 0.0098 + 0.0012, -0.54))
	_grip(k, 0.042, -0.026, "polymer", 0.04)
	k.profile("metal", _pts([[0.028, 0.0], [-0.028, 0.0], [-0.032, -0.06], [-0.05, -0.1], [-0.012, -0.108], [0.0, -0.06]]), -0.0118, 0.0118, 0.0018)   # 15-round magazine (on the slot)
	k.profile("polymer", _pts([[0.088, 0.03], [0.32, 0.034], [0.325, -0.095], [0.31, -0.1], [0.2, -0.06], [0.12, -0.04], [0.088, -0.012]]), -0.018, 0.018, 0.0025)
	k.box("polymer", Vector3(-0.016, 0.034, 0.16), Vector3(0.016, 0.05, 0.3), 0.003)                            # cheek riser
	k.box("rubber", Vector3(-0.019, -0.1, 0.322), Vector3(0.019, 0.05, 0.336), 0.002)
	_part(d, "OpticMount", "scope_3x")
	_part(d, "Muzzle", "brake")
	d.markers = {"OpticMount": Vector3(0, top + 0.0095, -0.04), "UnderbarrelMount": Vector3(0, bore - 0.03, -0.38),
			"Muzzle": Vector3(0, bore, -0.7), "MagazineSlot": Vector3(0, -0.03, -0.05), "StockSlot": Vector3(0, 0.0, 0.088),
			"CosmeticSlot": Vector3(-0.014, 0.045, 0.0), "EjectionPort": Vector3(0.0146, 0.041, -0.01)}


# --- DM-7 Ranger ----------------------------------------------------------------------
# A traditional marksman rifle: a full-length flat-dark-earth stock and handguard, a
# steel receiver with a rail section, a 10-round magazine, hooded iron sights.

static func _ranger(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.035
	k.tube("metal", 0.016, Vector2(0, bore), -0.13, 0.11, 0, 0.002)                                             # receiver
	k.rail("metal", -0.12, 0.1, bore + 0.014, 0.02)
	k.profile("fde", _pts([[-0.55, 0.0], [-0.13, -0.03], [0.11, -0.03], [0.12, 0.02], [-0.13, bore + 0.006], [-0.55, bore + 0.002]]), -0.02, 0.02, 0.004)   # stock fore-end
	k.profile("fde", _pts([[0.11, -0.03], [0.34, -0.09], [0.35, -0.11], [0.34, 0.03], [0.2, 0.04], [0.12, 0.03]]), -0.019, 0.019, 0.004)   # butt (one piece with the fore-end)
	k.box("rubber", Vector3(-0.02, -0.11, 0.345), Vector3(0.02, 0.032, 0.36), 0.002)
	k.profile("fde", _pts([[0.05, -0.03], [0.09, -0.03], [0.11, -0.12], [0.1, -0.128], [0.075, -0.128], [0.065, -0.1], [0.056, -0.06]]), -0.016, 0.016, 0.0025)   # wrist grip
	k.box("metal", Vector3(-0.0055, -0.054, 0.0), Vector3(0.0055, -0.048, 0.06))
	k.box("metal", Vector3(-0.0055, -0.052, -0.004), Vector3(0.0055, -0.03, 0.004))
	k.profile("steel", _pts([[0.028, -0.03], [0.034, -0.03], [0.037, -0.046], [0.031, -0.048]]), -0.0026, 0.0026, 0.0006)
	k.box("metal", Vector3(-0.012, -0.075, -0.07), Vector3(0.012, -0.03, -0.02), 0.0016)                         # 10-round magazine
	k.tube("steel", 0.0095, Vector2(0, bore), -0.74, -0.55)
	for side in [-1.0, 1.0]:
		k.box("metal", Vector3(side * 0.007 - 0.002, bore + 0.006, -0.725), Vector3(side * 0.007 + 0.002, bore + 0.03, -0.705), 0.0005)   # front sight hood
	k.box("metal", Vector3(-0.009, bore + 0.03, -0.725), Vector3(0.009, bore + 0.033, -0.705), 0.0005)
	var sight := _irons(k, bore + 0.016, bore + 0.024, 0.09, -0.715, false)
	_part(d, "Muzzle", "thread_cap")
	d.base_sight = sight
	d.base_eye_relief = 0.26
	d.markers = {"OpticMount": Vector3(0, bore + 0.0215, -0.01), "UnderbarrelMount": Vector3(0, -0.005, -0.4),
			"Muzzle": Vector3(0, bore, -0.74), "MagazineSlot": Vector3(0, -0.03, -0.045), "StockSlot": Vector3(0, 0.0, 0.11),
			"CosmeticSlot": Vector3(-0.02, 0.0, -0.3), "EjectionPort": Vector3(0.016, bore, 0.0)}


# --- HX-50 Breaker --------------------------------------------------------------------
# A heavy long-range rifle: a large squared receiver, a thick barrel with a big
# two-chamber brake, a 5-round magazine, a monopod stock, a bipod, an 8x scope.

static func _breaker(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.032
	k.profile("metal", _pts([[0.12, -0.02], [0.12, 0.06], [-0.18, 0.06], [-0.18, -0.02]]), -0.022, 0.022, 0.003)
	k.rail("metal", -0.17, 0.11, 0.062, 0.024)
	k.slot(Vector3(0.0215, 0.01, -0.05), Vector3(0.0225, 0.045, 0.05))
	k.box("steel", Vector3(0.022, 0.024, 0.05), Vector3(0.06, 0.034, 0.064), 0.001)                             # bolt handle
	k.tube("steel", 0.011, Vector2(0.064, 0.029), 0.044, 0.07, 12, 0.002)
	k.tube("steel", 0.014, Vector2(0, bore), -0.82, -0.18, 0, 0.0015)                                           # heavy barrel
	k.box("steel", Vector3(-0.024, bore - 0.021, -0.9), Vector3(0.024, bore + 0.021, -0.82), 0.003)             # muzzle brake
	k.slot(Vector3(0.0235, bore - 0.012, -0.89), Vector3(0.0245, bore + 0.012, -0.87))
	k.slot(Vector3(-0.0245, bore - 0.012, -0.89), Vector3(-0.0235, bore + 0.012, -0.87))
	k.slot(Vector3(0.0235, bore - 0.012, -0.85), Vector3(0.0245, bore + 0.012, -0.83))
	k.slot(Vector3(-0.0245, bore - 0.012, -0.85), Vector3(-0.0235, bore + 0.012, -0.83))
	k.profile("polymer", _pts([[-0.18, -0.02], [-0.4, -0.02], [-0.42, 0.03], [-0.18, 0.04]]), -0.026, 0.026, 0.004)   # fore-end
	_bipod(k, -0.02, -0.38, -0.16)
	_grip(k, 0.05, -0.02, "polymer", 0.06)
	k.box("metal", Vector3(-0.016, -0.09, -0.08), Vector3(0.016, -0.02, -0.01), 0.002)                          # 5-round magazine
	k.profile("polymer", _pts([[0.12, 0.05], [0.4, 0.05], [0.41, -0.11], [0.39, -0.12], [0.26, -0.08], [0.12, -0.02]]), -0.022, 0.022, 0.003)
	k.box("polymer", Vector3(-0.02, 0.05, 0.2), Vector3(0.02, 0.07, 0.36), 0.003)                               # cheek piece
	k.box("metal", Vector3(-0.006, -0.17, 0.33), Vector3(0.006, -0.1, 0.342), 0.001)                            # monopod
	k.box("rubber", Vector3(-0.024, -0.122, 0.405), Vector3(0.024, 0.07, 0.42), 0.002)
	_part(d, "OpticMount", "scope_8x")
	d.markers = {"OpticMount": Vector3(0, 0.0705, -0.03), "UnderbarrelMount": Vector3(0, -0.02, -0.3),
			"Muzzle": Vector3(0, bore, -0.9), "MagazineSlot": Vector3(0, -0.02, -0.045), "StockSlot": Vector3(0, 0.0, 0.12),
			"CosmeticSlot": Vector3(-0.022, 0.02, -0.05), "EjectionPort": Vector3(0.0225, 0.028, 0.0)}


# --- AS-8 Riot ------------------------------------------------------------------------
# A semi-automatic shotgun fed from a box magazine: a long receiver with a rail, a
# ventilated barrel shroud, a pistol grip and an adjustable stock, ghost-ring sights.

static func _riot(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.03
	k.profile("metal", _pts([[0.1, -0.01], [0.1, 0.058], [-0.18, 0.058], [-0.2, 0.03], [-0.2, -0.01]]), -0.018, 0.018, 0.0025)
	k.rail("metal", -0.17, 0.08, 0.06, 0.02)
	k.slot(Vector3(0.0175, 0.012, -0.08), Vector3(0.0185, 0.045, 0.0))
	k.tube("polymer", 0.02, Vector2(0, bore), -0.42, -0.2, 8, 0.002)                                            # barrel shroud
	for i in 5:
		k.side_slots(0.0186, bore - 0.006, bore + 0.006, -0.4 + i * 0.04, -0.385 + i * 0.04)
	k.tube("steel", 0.0115, Vector2(0, bore), -0.52, -0.42)
	_grip(k, 0.03, -0.01, "polymer", 0.03)
	k.box("metal", Vector3(-0.022, -0.12, -0.11), Vector3(0.022, -0.01, -0.035), 0.0025)                         # box magazine
	k.box("polymer", Vector3(-0.024, -0.128, -0.115), Vector3(0.024, -0.118, -0.03), 0.0015)
	k.box("metal", Vector3(-0.007, 0.02, 0.1), Vector3(0.007, 0.034, 0.27), 0.0015)                             # stock tube
	k.profile("polymer", _pts([[0.18, 0.04], [0.28, 0.04], [0.285, -0.085], [0.27, -0.09], [0.18, -0.03]]), -0.018, 0.018, 0.0025)
	k.box("rubber", Vector3(-0.019, -0.092, 0.282), Vector3(0.019, 0.044, 0.294), 0.002)
	var sight := _irons(k, 0.06, 0.078, 0.07, -0.5, true, bore + 0.0115)
	d.base_sight = sight
	d.base_eye_relief = 0.26
	d.markers = {"OpticMount": Vector3(0, 0.069, -0.06), "UnderbarrelMount": Vector3(0, bore - 0.02, -0.3),
			"Muzzle": Vector3(0, bore, -0.52), "MagazineSlot": Vector3(0, -0.01, -0.07), "StockSlot": Vector3(0, 0.0, 0.1),
			"CosmeticSlot": Vector3(-0.018, 0.02, -0.05), "EjectionPort": Vector3(0.0185, 0.028, -0.04)}


# --- R-44 Magnum ----------------------------------------------------------------------
# A heavy revolver: a steel frame, a fluted six-shot cylinder, a long barrel with a top
# rib and an ejector housing below, a hammer, rubber grips, notch-and-post sights.

static func _magnum(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.032
	k.profile("steel", _pts([[0.05, 0.0], [0.05, 0.048], [-0.06, 0.048], [-0.06, 0.0]]), -0.012, 0.012, 0.0018)   # frame
	k.tube("steel", 0.019, Vector2(0, bore - 0.004), -0.045, 0.01, 12, 0.002)                                  # cylinder
	for i in 6:
		var a := TAU * i / 6.0
		k.slot(Vector3(cos(a) * 0.0185 - 0.002, bore - 0.004 + sin(a) * 0.0185 - 0.002, -0.04), Vector3(cos(a) * 0.0185 + 0.002, bore - 0.004 + sin(a) * 0.0185 + 0.002, 0.005))
	k.tube("steel", 0.0085, Vector2(0, bore), -0.21, -0.06, 12, 0.0012)                                         # barrel
	k.box("steel", Vector3(-0.0045, bore + 0.008, -0.21), Vector3(0.0045, bore + 0.014, -0.06), 0.0006)        # top rib
	k.tube("steel", 0.0065, Vector2(0, bore - 0.015), -0.2, -0.06, 10, 0.001)                                   # ejector housing
	k.box("steel", Vector3(-0.0035, bore + 0.006, 0.04), Vector3(0.0035, bore + 0.03, 0.055), 0.0006)          # hammer
	k.profile("rubber", _pts([[0.01, 0.0], [0.05, 0.0], [0.075, -0.095], [0.068, -0.104], [0.04, -0.106], [0.024, -0.06]]), -0.0145, 0.0145, 0.003)
	k.box("steel", Vector3(-0.0055, -0.032, -0.03), Vector3(0.0055, -0.026, 0.012))
	k.box("steel", Vector3(-0.0055, -0.03, -0.034), Vector3(0.0055, 0.0, -0.026))
	k.profile("steel", _pts([[-0.004, 0.0], [0.002, 0.0], [0.005, -0.018], [-0.001, -0.02]]), -0.0024, 0.0024, 0.0005)
	k.box("steel", Vector3(-0.0075, 0.048, 0.03), Vector3(-0.0018, 0.056, 0.042), 0.0005)                      # rear notch
	k.box("steel", Vector3(0.0018, 0.048, 0.03), Vector3(0.0075, 0.056, 0.042), 0.0005)
	k.box("steel", Vector3(-0.0018, bore + 0.014, -0.205), Vector3(0.0018, 0.056, -0.195), 0.0004)            # front post
	d.base_sight = Vector3(0, 0.055, 0.036)
	d.base_eye_relief = 0.32
	d.markers = {"OpticMount": Vector3(0, bore + 0.014, -0.12), "UnderbarrelMount": Vector3(0, bore - 0.022, -0.13),
			"Muzzle": Vector3(0, bore, -0.21), "MagazineSlot": Vector3(0, bore - 0.004, -0.017), "StockSlot": Vector3(0, -0.05, 0.075),
			"CosmeticSlot": Vector3(-0.012, 0.02, -0.02), "EjectionPort": Vector3(0.0, bore, -0.017)}


# --- MP-18 Viper ----------------------------------------------------------------------
# A machine pistol: a long slide, an extended 20-round magazine below the grip, a
# folding front grip under the frame, a selector, three-dot sights.

static func _viper(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.02
	k.profile("metal", _pts([[0.062, 0.004], [0.062, 0.033], [0.054, 0.039], [-0.165, 0.039], [-0.172, 0.033], [-0.172, 0.004]]), -0.012, 0.012, 0.0018)
	for i in 5:
		k.side_slots(0.012, 0.01, 0.032, 0.026 + i * 0.0055, 0.0285 + i * 0.0055)
	k.slot(Vector3(0.002, 0.0385, -0.07), Vector3(0.0116, 0.0395, -0.02))
	k.tube("steel", 0.0062, Vector2(0, bore), -0.18, -0.172, 12, 0.0006)
	k.profile("polymer", _pts([[0.048, 0.004], [-0.165, 0.004], [-0.165, -0.014], [-0.06, -0.018], [0.004, -0.018], [0.03, -0.014]]), -0.0115, 0.0115, 0.0016)
	k.profile("polymer", _pts([[0.012, -0.014], [0.06, -0.01], [0.08, -0.1], [0.074, -0.106], [0.042, -0.108], [0.024, -0.06]]), -0.0142, 0.0142, 0.0022)
	k.profile("metal", _pts([[0.044, -0.1], [0.078, -0.1], [0.094, -0.19], [0.062, -0.194]]), -0.0118, 0.0118, 0.0016)   # extended magazine
	k.box("polymer", Vector3(-0.0058, -0.046, -0.02), Vector3(0.0058, -0.04, 0.022))
	k.box("polymer", Vector3(-0.0058, -0.044, -0.026), Vector3(0.0058, -0.016, -0.018))
	k.profile("steel", _pts([[-0.002, -0.016], [0.004, -0.016], [0.008, -0.034], [0.002, -0.036]]), -0.0024, 0.0024, 0.0005)
	k.profile("polymer", _pts([[-0.14, -0.018], [-0.11, -0.018], [-0.112, -0.075], [-0.138, -0.075]]), -0.0095, 0.0095, 0.0015)   # front grip
	k.box("steel", Vector3(-0.0135, -0.006, 0.006), Vector3(-0.0115, 0.004, 0.02), 0.0003)                      # selector
	k.box("metal", Vector3(-0.0095, 0.039, 0.04), Vector3(-0.0022, 0.0495, 0.052), 0.0006)
	k.box("metal", Vector3(0.0022, 0.039, 0.04), Vector3(0.0095, 0.0495, 0.052), 0.0006)
	k.box("metal", Vector3(-0.0022, 0.039, -0.16), Vector3(0.0022, 0.0495, -0.152), 0.0005)
	d.base_sight = Vector3(0, 0.0485, 0.046)
	d.base_eye_relief = 0.32
	d.markers = {"OpticMount": Vector3(0, 0.039, 0.02), "UnderbarrelMount": Vector3(0, -0.018, -0.1),
			"Muzzle": Vector3(0, bore, -0.18), "MagazineSlot": Vector3(0, -0.19, 0.075), "StockSlot": Vector3(0, -0.05, 0.075),
			"CosmeticSlot": Vector3(-0.012, 0.02, -0.06), "EjectionPort": Vector3(0.007, 0.039, -0.045)}
