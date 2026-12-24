## The attachments' shapes (Phase 16), original designs made in code (weapon_kit.gd),
## each built in its mount marker's own space (barrel along -Z, up +Y, the marker at
## the origin). The weapons' default parts (Phase 15) and the new variants are all
## here, so any of them can go on any weapon whose definition allows it
## (resources/attachments/*.tres, attachment_def.gd).
##   AttachmentDesigns.build("red_dot", "rifle", 1)
## returns {"kit": WeaponKit, ...} plus what the attachment changes on the weapon:
## - "sight": the sight line's point, from the mount (optics);
## - "eye_relief", "sight_type" (optics);
## - "tip": the muzzle's new tip, from the mount (muzzle devices);
## - "flash": the muzzle flash's size factor (1.0; a suppressor makes it small).
## Magazines and stocks can take a shape per weapon (`weapon_id`).
## Unknown ids return an empty dictionary.
extends RefCounted

const WeaponKit := preload("res://scripts/weapons/weapon_kit.gd")


## What attachment `id` changes on weapon `weapon_id` (no geometry is built): see the
## keys above. Empty for unknown ids.
static func info(id: String, weapon_id: String) -> Dictionary:
	match id:
		"red_dot":
			return {"sight": Vector3(0, 0.036, 0), "eye_relief": 0.26, "sight_type": "red_dot"}
		"holo":
			return {"sight": Vector3(0, 0.031, -0.029), "eye_relief": 0.24, "sight_type": "red_dot"}
		"reflex_mini":
			return {"sight": Vector3(0, 0.017, -0.012), "eye_relief": 0.3, "sight_type": "red_dot"}
		"scope_8x":
			return {"sight": Vector3(0, 0.04, 0), "eye_relief": 0.36, "sight_type": "scope"}
		"folding_sight":
			return {"sight": Vector3(0, 0.025, 0), "eye_relief": 0.3, "sight_type": "launcher"}
		"scope_3x":
			return {"sight": Vector3(0, 0.038, 0), "eye_relief": 0.3, "sight_type": "scope"}
		"iron_sights":
			# The rear aperture's centre; the front post lines up with it (Phase 17).
			return {"sight": Vector3(0, 0.0205, _iron_rear(weapon_id)), "eye_relief": 0.2, "sight_type": "iron"}
		"birdcage":
			return {"tip": Vector3(0, 0, -0.052)}
		"thread_cap":
			return {"tip": Vector3(0, 0, -0.02)}
		"choke":
			return {"tip": Vector3(0, 0, -0.016)}
		"brake":
			return {"tip": Vector3(0, 0, -0.05)}
		"compensator":
			return {"tip": Vector3(0, 0, -0.046)}
		"suppressor":
			return {"tip": Vector3(0, 0, -_suppressor_length(weapon_id)), "flash": 0.3}
	return {}


static func _suppressor_length(weapon_id: String) -> float:
	return 0.11 if weapon_id in SMALL_BORE else 0.16


static func build(id: String, weapon_id: String, detail := 1) -> Dictionary:
	var k := WeaponKit.new(detail)
	var out := info(id, weapon_id)
	out["kit"] = k
	match id:
		# Optics.
		"red_dot":
			_red_dot(k)
		"holo":
			_holo(k)
		"reflex_mini":
			_reflex_mini(k)
		"scope_8x":
			_scope_8x(k)
		"folding_sight":
			_folding_sight(k)
		"scope_3x":
			_scope_3x(k)
		"iron_sights":
			_iron_sights(k, weapon_id)
		# Underbarrel.
		"vertical_grip":
			_vertical_grip(k)
		"tac_light":
			_tac_light(k)
		# Muzzle devices.
		"birdcage":
			_birdcage(k)
		"thread_cap":
			k.tube("steel", 0.0098, Vector2.ZERO, -0.02, 0.0, 0, 0.0012)
		"choke":
			k.tube("steel", 0.0122, Vector2.ZERO, -0.016, 0.0, 0, 0.0015)
		"brake":
			_brake(k)
		"compensator":
			_compensator(k)
		"suppressor":
			_suppressor(k, _suppressor_length(weapon_id), 0.0145 if weapon_id in SMALL_BORE else 0.017)
		# Magazines.
		"mag_30":
			_mag_curved(k, "metal", 1.0)
		"mag_smg":
			_mag_straight(k, "metal", 1.0)
		"mag_box":
			k.box("metal", Vector3(-0.012, -0.05, -0.034), Vector3(0.012, 0.0, 0.034), 0.0016)
			k.box("polymer", Vector3(-0.013, -0.058, -0.037), Vector3(0.013, -0.048, 0.037), 0.0012)
		"mag_pistol":
			k.profile("polymer", _pts([[-0.018, 0.0], [0.016, 0.0], [0.02, -0.008], [-0.018, -0.008]]), -0.013, 0.013, 0.0012)
		"mag_extended":
			if weapon_id == "smg":
				_mag_straight(k, "metal", 1.4)
			else:
				_mag_curved(k, "metal", 1.35)
		"mag_polymer":
			if weapon_id == "smg":
				_mag_straight(k, "fde", 1.0)
			else:
				_mag_curved(k, "fde", 1.0)
		# Stocks.
		"carbine_stock":
			k.profile("polymer", _pts([[0.055, 0.03], [0.198, 0.03], [0.2, -0.086], [0.188, -0.092], [0.13, -0.05], [0.07, -0.022], [0.055, -0.012]]), -0.017, 0.017, 0.0022)
			k.box("rubber", Vector3(-0.018, -0.094, 0.198), Vector3(0.018, 0.034, 0.212), 0.002)   # butt pad
			k.slot(Vector3(-0.0178, -0.03, 0.1), Vector3(0.0178, 0.012, 0.17))
		"folding_stock":
			k.tube("metal", 0.006, Vector2(0.0, 0.004), 0.0, 0.118, 8)
			k.tube("metal", 0.006, Vector2(0.0, -0.045), 0.0, 0.118, 8)
			k.box("polymer", Vector3(-0.014, -0.064, 0.112), Vector3(0.014, 0.02, 0.128), 0.002)
			k.box("rubber", Vector3(-0.015, -0.066, 0.126), Vector3(0.015, 0.022, 0.134), 0.0015)
		"fixed_stock":
			k.profile("fde", _pts([[0.0, 0.03], [0.0, -0.024], [0.03, -0.036], [0.19, -0.094], [0.2, -0.096], [0.2, -0.012], [0.07, 0.004], [0.03, 0.012], [0.012, 0.026]]), -0.017, 0.017, 0.0025)
			k.box("rubber", Vector3(-0.018, -0.098, 0.198), Vector3(0.018, 0.0, 0.214), 0.002)
			k.side_slots(0.017, -0.04, -0.02, 0.08, 0.15)
		"chassis_stock":
			k.profile("fde", _pts([[0.0, 0.008], [0.29, 0.012], [0.3, -0.098], [0.284, -0.104], [0.2, -0.074], [0.11, -0.06], [0.06, -0.044], [0.0, -0.034]]), -0.019, 0.019, 0.0025)
			k.box("fde", Vector3(-0.017, 0.012, 0.1), Vector3(0.017, 0.03, 0.24), 0.003)     # cheek rest
			k.box("rubber", Vector3(-0.02, -0.106, 0.298), Vector3(0.02, 0.016, 0.314), 0.002)
			k.side_slots(0.019, -0.05, -0.02, 0.15, 0.24)
		"skeleton_stock":
			_skeleton_stock(k)
		"precision_stock":
			_precision_stock(k)
		# Cosmetic.
		"sling_mount":
			_sling_mount(k)
		"shell_carrier":
			for i in 4:
				k.tube("fde", 0.0055, Vector2.ZERO, -0.03 + i * 0.014, -0.03 + i * 0.014 + 0.012, 8, 0.0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.006, 0.0, 0.0)))
			k.box("polymer", Vector3(-0.004, -0.014, -0.034), Vector3(0.0, 0.014, 0.024), 0.001)
		_:
			return {}
	return out


static func _pts(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in a:
		out.append(Vector2(p[0], p[1]))
	return out


# --- Optics -------------------------------------------------------------------------

## A tube red-dot sight on a riser (the AR-7's default).
static func _red_dot(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.0115, 0.0, -0.022), Vector3(0.0115, 0.016, 0.022))
	k.ring("metal", 0.019, 0.0155, Vector2(0, 0.036), -0.034, 0.03)
	k.ring("metal", 0.0205, 0.0155, Vector2(0, 0.036), -0.036, -0.026)          # objective bell
	k.box("metal", Vector3(0.017, 0.028, -0.008), Vector3(0.026, 0.044, 0.012))   # turret
	k.ring("glass", 0.0156, 0.0138, Vector2(0, 0.036), -0.0255, -0.0245)        # the lens's coated rim (the view stays clear)


## A holographic sight: an open window on a long base (the K5's default).
static func _holo(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.017, 0.0, -0.036), Vector3(0.017, 0.013, 0.03), 0.0015)
	k.box("metal", Vector3(-0.018, 0.013, -0.036), Vector3(-0.0145, 0.05, -0.022), 0.001)   # window frame: left
	k.box("metal", Vector3(0.0145, 0.013, -0.036), Vector3(0.018, 0.05, -0.022), 0.001)     # right
	k.box("metal", Vector3(-0.018, 0.046, -0.036), Vector3(0.018, 0.051, -0.022), 0.001)    # top
	k.box("glass", Vector3(-0.0145, 0.013, -0.0305), Vector3(0.0145, 0.0155, -0.0295), 0.0)    # the window's lower edge
	k.box("metal", Vector3(0.017, 0.004, -0.006), Vector3(0.024, 0.012, 0.02), 0.001)        # buttons


## A small open reflex sight (new): a low plate and a hood around a tilted lens. Fits
## a rail and the P9's slide.
static func _reflex_mini(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.0115, 0.0, -0.024), Vector3(0.0115, 0.007, 0.012), 0.0012)       # plate
	k.box("metal", Vector3(-0.0125, 0.007, -0.024), Vector3(-0.0095, 0.029, -0.016), 0.0008)    # hood: left
	k.box("metal", Vector3(0.0095, 0.007, -0.024), Vector3(0.0125, 0.029, -0.016), 0.0008)      # right
	k.box("metal", Vector3(-0.0125, 0.027, -0.024), Vector3(0.0125, 0.0305, -0.016), 0.0008)    # top
	k.box("glass", Vector3(-0.0095, 0.007, -0.0205), Vector3(0.0095, 0.0085, -0.0195), 0.0)     # the lens's lower edge
	k.box("metal", Vector3(-0.009, 0.007, 0.0), Vector3(0.009, 0.011, 0.012), 0.0008)           # emitter housing
	k.box("steel", Vector3(0.0115, 0.002, -0.006), Vector3(0.0145, 0.008, 0.004), 0.0004)       # adjuster


## A scope on rings with turrets (the SR-9's default).
static func _scope_8x(k: WeaponKit) -> void:
	for zz in [-0.06, 0.05]:
		k.box("metal", Vector3(-0.011, 0.0, zz - 0.009), Vector3(0.011, 0.03, zz + 0.009), 0.0012)   # rings' bases
		k.ring("metal", 0.016, 0.013, Vector2(0, 0.04), zz - 0.009, zz + 0.009)
	k.tube("metal", 0.0128, Vector2(0, 0.04), -0.13, 0.12)
	k.tube("metal", 0.022, Vector2(0, 0.04), -0.19, -0.13, 0, 0.002, Transform3D.IDENTITY, 0.0128)   # objective bell
	k.tube("metal", 0.024, Vector2(0, 0.04), -0.205, -0.19, 0, 0.0015)
	k.tube("glass", 0.02, Vector2(0, 0.04), -0.2065, -0.205)
	k.tube("metal", 0.017, Vector2(0, 0.04), 0.12, 0.175, 0, 0.002, Transform3D.IDENTITY, 0.019)  # eyepiece
	k.tube("glass", 0.0165, Vector2(0, 0.04), 0.175, 0.1765)
	k.tube("metal", 0.0095, Vector2.ZERO, 0.0, 0.016, 12, 0.0015, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.0525, 0.0)))   # elevation turret (up)
	k.tube("metal", 0.0085, Vector2.ZERO, 0.0, 0.014, 12, 0.0015, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0125, 0.04, 0.0)))    # windage turret (right)


## The RL-4's folding aperture sight (its default).
static func _folding_sight(k: WeaponKit) -> void:
	k.ring("metal", 0.012, 0.0085, Vector2(0, 0.025), -0.004, 0.004, 12)          # rear aperture
	k.box("metal", Vector3(-0.003, 0.0, -0.003), Vector3(0.003, 0.014, 0.003), 0.0005)
	k.box("metal", Vector3(-0.0015, 0.016, -0.084), Vector3(0.0015, 0.031, -0.08), 0.0004)   # front post
	k.box("metal", Vector3(-0.004, 0.0, -0.086), Vector3(0.004, 0.017, -0.078), 0.0005)


## A compact 3x combat scope (Phase 18): a short, squared body on an integrated mount,
## an objective and an eyepiece, a small turret on top.
static func _scope_3x(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.012, 0.0, -0.035), Vector3(0.012, 0.012, 0.03), 0.0012)            # mount
	k.box("metal", Vector3(-0.017, 0.012, -0.05), Vector3(0.017, 0.058, 0.04), 0.004)            # body
	k.tube("metal", 0.0165, Vector2(0, 0.038), -0.075, -0.05, 0, 0.002, Transform3D.IDENTITY, 0.016)   # objective
	k.tube("glass", 0.0145, Vector2(0, 0.038), -0.0755, -0.0745)
	k.tube("metal", 0.0135, Vector2(0, 0.038), 0.04, 0.075, 0, 0.002, Transform3D.IDENTITY, 0.015)   # eyepiece
	k.tube("glass", 0.0125, Vector2(0, 0.038), 0.0745, 0.0755)
	k.box("metal", Vector3(-0.007, 0.058, -0.012), Vector3(0.007, 0.066, 0.006), 0.001)          # turret
	k.box("rubber", Vector3(-0.0175, 0.02, 0.0), Vector3(0.0175, 0.05, 0.012), 0.002)            # armour band


## Flip-up iron sights on the top rail (Phase 17): a rear aperture near the back of the
## rail and a front post near its front, both standing up. Fits the AR-7 and the K5,
## whose standard optic otherwise covers the rail. Distances from the mount, along Z.
const IRON_SPAN := {"rifle": [0.09, -0.355], "smg": [0.13, -0.16],
		"ar_bullpup": [0.15, -0.2], "lmg_bulwark": [0.11, -0.38], "dmr_warden": [0.11, -0.42]}
## Handguns take the short, slim suppressor.
const SMALL_BORE := ["pistol", "pistol_viper"]


static func _iron_rear(weapon_id: String) -> float:
	return float(IRON_SPAN.get(weapon_id, IRON_SPAN.rifle)[0])


static func _iron_sights(k: WeaponKit, weapon_id: String) -> void:
	var span: Array = IRON_SPAN.get(weapon_id, IRON_SPAN.rifle)
	var rear := float(span[0])
	var front := float(span[1])
	# Rear: a clamp, a standing leaf and the aperture ring.
	k.box("metal", Vector3(-0.009, 0.0, rear - 0.01), Vector3(0.009, 0.006, rear + 0.01), 0.0008)
	k.box("metal", Vector3(-0.009, 0.006, rear - 0.003), Vector3(0.009, 0.014, rear + 0.003), 0.0006)
	k.ring("metal", 0.0065, 0.0028, Vector2(0, 0.0205), rear - 0.0025, rear + 0.0025, 12)
	# Front: a clamp, two protective ears and the post between them.
	k.box("metal", Vector3(-0.009, 0.0, front - 0.009), Vector3(0.009, 0.006, front + 0.009), 0.0008)
	k.box("metal", Vector3(-0.0095, 0.006, front - 0.003), Vector3(-0.006, 0.026, front + 0.003), 0.0005)
	k.box("metal", Vector3(0.006, 0.006, front - 0.003), Vector3(0.0095, 0.026, front + 0.003), 0.0005)
	k.box("steel", Vector3(-0.0012, 0.006, front - 0.0012), Vector3(0.0012, 0.0205, front + 0.0012), 0.0003)


# --- Underbarrel (new) ----------------------------------------------------------------

## A vertical foregrip on a rail clamp, hanging below the handguard.
static func _vertical_grip(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.011, -0.008, -0.022), Vector3(0.011, 0.0, 0.022), 0.0012)        # clamp
	k.box("steel", Vector3(0.011, -0.006, -0.006), Vector3(0.014, -0.002, 0.006), 0.0004)      # clamp screw
	k.profile("polymer", _pts([[-0.018, -0.008], [0.018, -0.008], [0.016, -0.07], [0.012, -0.076], [-0.012, -0.076], [-0.016, -0.07]]), -0.0125, 0.0125, 0.002)
	for i in 3:
		k.side_slots(0.0125, -0.062 + i * 0.016, -0.056 + i * 0.016, -0.012, 0.012)            # grip ridges
	k.box("rubber", Vector3(-0.013, -0.08, -0.013), Vector3(0.013, -0.075, 0.013), 0.0012)    # end cap


## A tactical light: a clamp and a short body with its lens, under the barrel.
static func _tac_light(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.01, -0.007, -0.018), Vector3(0.01, 0.0, 0.018), 0.001)          # clamp
	k.tube("metal", 0.0115, Vector2(0, -0.019), -0.03, 0.026, 0, 0.0012)                      # body
	k.tube("metal", 0.0135, Vector2(0, -0.019), -0.042, -0.03, 0, 0.0012)                     # head
	k.tube("glass", 0.0112, Vector2(0, -0.019), -0.0425, -0.0415)                             # lens
	k.box("rubber", Vector3(-0.004, -0.034, 0.012), Vector3(0.004, -0.029, 0.022), 0.0008)    # switch


# --- Muzzle devices -------------------------------------------------------------------

## A birdcage flash hider (the AR-7's default).
static func _birdcage(k: WeaponKit) -> void:
	k.tube("steel", 0.011, Vector2.ZERO, -0.052, 0.0, 0, 0.0015)
	if k.detail >= 1:
		for a in 4:
			var ang := TAU * a / 4.0 + 0.4
			var c := Vector3(cos(ang), sin(ang), 0) * 0.0108
			k.slot(c + Vector3(-0.0022, -0.0022, -0.04), c + Vector3(0.0022, 0.0022, -0.014))


## The SR-9's muzzle brake (its default).
static func _brake(k: WeaponKit) -> void:
	k.box("steel", Vector3(-0.012, -0.011, -0.05), Vector3(0.012, 0.011, 0.0), 0.0018)
	for i in 3:
		k.side_slots(0.012, -0.006, 0.006, -0.044 + i * 0.014, -0.036 + i * 0.014)


## A compensator (new): a short block with ports on top and on the sides.
static func _compensator(k: WeaponKit) -> void:
	k.tube("steel", 0.0115, Vector2.ZERO, -0.046, 0.0, 8, 0.0015)
	if k.detail >= 1:
		for i in 3:
			var z := -0.04 + i * 0.012
			k.slot(Vector3(-0.004, 0.0108, z), Vector3(0.004, 0.0122, z + 0.006))      # top ports
			k.side_slots(0.0106, -0.003, 0.003, z, z + 0.006)


## A suppressor (new): a long can with a front cap and a ring of flats.
static func _suppressor(k: WeaponKit, length: float, r: float) -> void:
	k.tube("metal", r * 0.75, Vector2.ZERO, -0.012, 0.0, 0, 0.001)                # mount collar
	k.tube("metal", r, Vector2.ZERO, -length + 0.008, -0.012, 0, 0.002)            # body
	k.tube("steel", r * 0.94, Vector2.ZERO, -length, -length + 0.008, 0, 0.0015)   # front cap
	k.tube("recess", r * 0.3, Vector2.ZERO, -length - 0.0005, -length + 0.001)     # bore
	if k.detail >= 1:
		k.side_slots(r * 0.98, -r * 0.3, r * 0.3, -0.03, -0.022)                   # wrench flats


# --- Magazines --------------------------------------------------------------------------

## A curved rifle magazine; `scale` stretches it downwards (1.35: the 40-round look).
static func _mag_curved(k: WeaponKit, finish: String, scale: float) -> void:
	var pts := [[0.031, 0.0], [-0.031, 0.0], [-0.036, -0.03], [-0.045, -0.062], [-0.058, -0.094], [-0.074, -0.124],
			[-0.03, -0.138], [-0.017, -0.106], [-0.006, -0.074], [0.003, -0.044], [0.012, -0.02]]
	var shaped := []
	for p in pts:
		shaped.append([p[0] * lerpf(1.0, 1.15, scale - 1.0), p[1] * scale])
	k.profile(finish, _pts(shaped), -0.0115, 0.0115, 0.0018)
	var bottom := -0.138 * scale
	var back := -0.074 * lerpf(1.0, 1.15, scale - 1.0)
	k.profile("polymer", _pts([[back - 0.005, bottom + 0.016], [-0.026, bottom - 0.002], [-0.023, bottom - 0.01], [back - 0.007, bottom + 0.008]]), -0.0125, 0.0125, 0.0012)   # floor plate
	for i in int(round(3 * scale)):
		k.side_slots(0.0115, -0.034 - i * 0.03, -0.028 - i * 0.03, -0.028 - i * 0.012, -0.008 - i * 0.011)   # ribs


## A straight SMG magazine; `scale` lengthens it.
static func _mag_straight(k: WeaponKit, finish: String, scale: float) -> void:
	var bottom := -0.118 * scale
	k.box(finish, Vector3(-0.0105, bottom, -0.019), Vector3(0.0105, 0.0, 0.019), 0.0016)
	k.box("polymer", Vector3(-0.0118, bottom - 0.008, -0.023), Vector3(0.0118, bottom + 0.002, 0.023), 0.0012)
	for i in int(round(3 * scale)):
		k.side_slots(0.0105, -0.03 - i * 0.03, -0.024 - i * 0.03, -0.012, 0.012)


# --- Cosmetic (new) -------------------------------------------------------------------

## A sling mount on the receiver's left side: a swivel and a short strap stub.
static func _sling_mount(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.004, -0.008, -0.012), Vector3(0.0, 0.008, 0.012), 0.0008)       # plate
	k.ring("steel", 0.008, 0.0055, Vector2(0, 0), -0.0025, 0.0025, 12, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-0.0075, 0.0, 0.0)))   # swivel loop
	k.box("polymer", Vector3(-0.013, -0.006, -0.002), Vector3(-0.011, 0.006, 0.07), 0.0006)  # strap stub, running back


# --- Stocks (new) --------------------------------------------------------------------

## A skeleton stock: a light open frame and a butt plate. In the AR-7's stock space
## (the K5's definition moves it to its receiver's rear).
static func _skeleton_stock(k: WeaponKit) -> void:
	k.box("metal", Vector3(-0.007, 0.018, 0.05), Vector3(0.007, 0.03, 0.2), 0.0015)            # top bar
	k.profile("metal", _pts([[0.055, -0.004], [0.07, -0.004], [0.2, -0.07], [0.2, -0.082], [0.188, -0.082], [0.055, -0.014]]), -0.007, 0.007, 0.0015)   # lower bar
	k.box("metal", Vector3(-0.007, -0.01, 0.05), Vector3(0.007, 0.03, 0.062), 0.0012)          # front post
	k.box("polymer", Vector3(-0.016, -0.09, 0.196), Vector3(0.016, 0.034, 0.21), 0.002)        # butt plate
	k.box("rubber", Vector3(-0.017, -0.092, 0.21), Vector3(0.017, 0.036, 0.218), 0.0015)


## A precision stock: a solid, adjustable stock with a raised cheek piece.
static func _precision_stock(k: WeaponKit) -> void:
	k.profile("polymer", _pts([[0.05, 0.03], [0.24, 0.032], [0.245, -0.096], [0.23, -0.104], [0.15, -0.07], [0.09, -0.048], [0.05, -0.02]]), -0.018, 0.018, 0.0025)
	k.box("polymer", Vector3(-0.016, 0.03, 0.09), Vector3(0.016, 0.046, 0.215), 0.003)        # cheek piece
	k.box("steel", Vector3(-0.004, 0.032, 0.1), Vector3(0.004, 0.036, 0.11), 0.0004)          # its adjuster
	k.side_slots(0.018, -0.04, -0.01, 0.12, 0.2)
	k.box("rubber", Vector3(-0.019, -0.106, 0.243), Vector3(0.019, 0.034, 0.258), 0.002)
