## The six weapons' shapes (Phase 15), original designs made in code (weapon_kit.gd):
## AR-7 Carbine, K5 Compact, M12 Breacher, SR-9 Longbow, P9 Sidearm, RL-4 Launcher.
## Fictional designs with conventional proportions: no real weapon is copied.
##
## Each design gives:
## - "base": the gun without its attachments (receiver, barrel, handguard, grip...);
## - "parts": mount marker -> {"id"}: the default attachment on each mount (built by
##   attachment_designs.gd, in the marker's own space, so it can be swapped);
## - "markers": name -> position (weapon space: barrel along -Z, up +Y, the grip point
##   at the origin, the same as the old models, so the arms and aiming still fit);
## - "sight_height", "eye_relief", "sight_type", "muzzle_tip": with the default
##   attachments (the default optic's sight, the default muzzle device's tip);
## - "base_sight", "base_eye_relief", "base_sight_type": the gun's own iron sights,
##   when it has some (used when no optic is fitted);
## - "slots": the attachment categories it accepts besides its defaults
##   (attachment_def.gd).
## `detail` 1 is first person; 0 is the third-person level (fewer sides, no bevels or
## small details: weapon_kit.gd).
extends RefCounted

const WeaponKit := preload("res://scripts/weapons/weapon_kit.gd")
const AttachmentDesigns := preload("res://scripts/weapons/attachment_designs.gd")
const ArsenalDesigns := preload("res://scripts/weapons/arsenal_designs.gd")

const IDS := ["rifle", "smg", "shotgun", "sniper", "pistol", "launcher",
		"ar_bullpup", "ar_battle", "ar_raider", "smg_wasp", "smg_tunnel", "lmg_anvil", "lmg_bulwark",
		"dmr_warden", "dmr_ranger", "sniper_breaker", "shotgun_riot", "pistol_magnum", "pistol_viper"]


## The attachment categories each weapon accepts (attachment_def.gd): a weapon only
## offers the slots listed here, whatever an attachment's own list says.
const SLOTS := {
	"rifle": ["optic", "underbarrel", "muzzle", "magazine", "stock", "cosmetic"],
	"smg": ["optic", "underbarrel", "muzzle", "magazine", "stock", "cosmetic"],
	"shotgun": ["optic", "underbarrel", "cosmetic"],
	"sniper": ["muzzle", "stock"],
	"pistol": ["optic", "underbarrel", "muzzle"],
	"launcher": [],
	# Phase 18 (arsenal_designs.gd). Fixed magazines and stocks are part of these guns.
	"ar_bullpup": ["optic", "underbarrel", "muzzle", "cosmetic"],
	"ar_battle": ["optic", "underbarrel", "muzzle", "cosmetic"],
	"ar_raider": ["optic", "underbarrel", "muzzle", "cosmetic"],
	"smg_wasp": ["optic", "muzzle", "cosmetic"],
	"smg_tunnel": ["optic", "muzzle"],
	"lmg_anvil": ["optic", "muzzle", "cosmetic"],
	"lmg_bulwark": ["optic", "muzzle", "cosmetic"],
	"dmr_warden": ["optic", "underbarrel", "muzzle", "cosmetic"],
	"dmr_ranger": ["optic", "muzzle", "cosmetic"],
	"sniper_breaker": [],
	"shotgun_riot": ["optic", "underbarrel", "cosmetic"],
	"pistol_magnum": ["optic"],
	"pistol_viper": ["optic", "muzzle"],
}


static func design(id: String, detail := 1) -> Dictionary:
	var d := {"base": WeaponKit.new(detail), "parts": {}, "markers": {}, "detail": detail, "id": id,
			"sight_height": 0.0, "eye_relief": 0.3, "sight_type": "iron", "muzzle_tip": Vector3.ZERO,
			"slots": SLOTS.get(id, [])}
	match id:
		"smg":
			_smg(d)
		"shotgun":
			_shotgun(d)
		"sniper":
			_sniper(d)
		"pistol":
			_pistol(d)
		"launcher":
			_launcher(d)
		_:
			if not ArsenalDesigns.build(id, d):
				_rifle(d)
	_finish(d)
	return d


static var _defaults := {}


## Weapon `id`'s default attachments: {mount marker: attachment id} (cached).
static func design_defaults(id: String) -> Dictionary:
	if not _defaults.has(id):
		var d := design(id, 0)
		var out := {}
		for marker in d.parts:
			out[marker] = String(d.parts[marker].id)
		_defaults[id] = out
	return _defaults[id]


## Sets the default attachment on `marker`.
static func _part(d: Dictionary, marker: String, id: String) -> void:
	d.parts[marker] = {"id": id}


## The sight and the muzzle tip with the default attachments: the default optic's sight
## if it has one, else the gun's own iron sights; the muzzle device's tip, else the
## Muzzle marker.
static func _finish(d: Dictionary) -> void:
	var optic: Dictionary = AttachmentDesigns.info(String(d.parts.get("OpticMount", {}).get("id", "")), d.id)
	if optic.has("sight"):
		d.markers["SightAlignment"] = d.markers.OpticMount + optic.sight
		d.sight_height = d.markers.SightAlignment.y
		d.eye_relief = float(optic.eye_relief)
		d.sight_type = String(optic.sight_type)
	elif d.has("base_sight"):
		d.markers["SightAlignment"] = d.base_sight
		d.sight_height = d.base_sight.y
		d.eye_relief = float(d.base_eye_relief)
		d.sight_type = "iron"
	var muzzle: Dictionary = AttachmentDesigns.info(String(d.parts.get("Muzzle", {}).get("id", "")), d.id)
	d.muzzle_tip = d.markers.Muzzle + muzzle.get("tip", Vector3.ZERO)


static func _pts(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in a:
		out.append(Vector2(p[0], p[1]))
	return out


# --- AR-7 Carbine ----------------------------------------------------------------------
# A gas-operated carbine: flat-top upper with a full-length rail, an octagonal free-float
# handguard with slots, a curved magazine, an adjustable stock, a red-dot sight.

static func _rifle(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.042
	var top := 0.071
	# Upper receiver, with its ejection port and forward assist.
	k.profile("metal", _pts([[0.088, 0.02], [0.088, top], [-0.155, top], [-0.155, 0.02]]), -0.0135, 0.0135)
	k.slot(Vector3(0.0134, 0.031, -0.045), Vector3(0.0142, 0.052, 0.025))
	k.box("metal", Vector3(0.0125, 0.046, 0.035), Vector3(0.019, 0.058, 0.065))       # forward assist housing
	k.tube("steel", 0.0042, Vector2(0.019, 0.052), 0.065, 0.075, 10)                  # its button
	k.box("metal", Vector3(-0.0115, 0.05, 0.088), Vector3(0.0115, 0.066, 0.104))       # charging handle
	k.box("metal", Vector3(-0.022, 0.054, 0.094), Vector3(0.022, 0.062, 0.104))        # its latch wings
	# Lower receiver: magazine well, trigger guard, trigger, safety.
	k.profile("metal", _pts([[0.085, 0.02], [0.085, -0.008], [0.05, -0.028], [-0.02, -0.028], [-0.022, -0.052],
			[-0.092, -0.052], [-0.1, -0.022], [-0.118, 0.02]]), -0.0128, 0.0128)
	k.box("metal", Vector3(-0.006, -0.053, 0.002), Vector3(0.006, -0.047, 0.062))      # trigger guard, bottom
	k.box("metal", Vector3(-0.006, -0.05, 0.0), Vector3(0.006, -0.028, 0.008))        # its front post
	k.profile("steel", _pts([[0.034, -0.026], [0.04, -0.026], [0.043, -0.044], [0.037, -0.046]]), -0.0028, 0.0028, 0.0006)   # trigger
	k.box("steel", Vector3(-0.0145, -0.012, 0.055), Vector3(-0.0125, 0.0, 0.07), 0.0005)   # safety lever
	k.slot(Vector3(-0.0138, -0.045, -0.088), Vector3(-0.0128, -0.032, -0.026))         # magazine well flutes
	# Pistol grip (polymer), angled, with finger grooves.
	k.profile("polymer", _pts([[0.042, -0.026], [0.082, -0.026], [0.104, -0.128], [0.098, -0.138], [0.074, -0.142],
			[0.066, -0.118], [0.058, -0.098], [0.052, -0.072], [0.046, -0.05]]), -0.0145, 0.0145, 0.002)
	# Free-float handguard: an octagon with slots on the sides and underneath.
	k.tube("polymer", 0.031, Vector2(0, bore), -0.41, -0.155, 8, 0.0025)
	var z := -0.395
	while z < -0.18:
		k.slot(Vector3(0.0282, bore - 0.008, z), Vector3(0.0295, bore + 0.008, z + 0.03))
		k.slot(Vector3(-0.0295, bore - 0.008, z), Vector3(-0.0282, bore + 0.008, z + 0.03))
		k.slot(Vector3(-0.008, bore - 0.0295, z), Vector3(0.008, bore - 0.0282, z + 0.03))
		z += 0.045
	k.box("metal", Vector3(-0.034, bore - 0.004, -0.17), Vector3(0.034, bore + 0.004, -0.155), 0.0008)   # barrel nut ring
	# Full-length top rail.
	k.rail("metal", -0.405, 0.088, top + 0.002)
	# Barrel, gas block, buffer tube.
	k.tube("steel", 0.0085, Vector2(0, bore), -0.505, -0.405)
	k.box("metal", Vector3(-0.011, bore - 0.012, -0.47), Vector3(0.011, bore + 0.012, -0.452))
	k.tube("metal", 0.0145, Vector2(0, 0.036), 0.088, 0.24, 0)
	k.box("metal", Vector3(-0.013, 0.02, 0.085), Vector3(0.013, 0.05, 0.1))             # end plate
	# Sling mount on the left of the handguard.
	k.box("steel", Vector3(-0.036, bore - 0.006, -0.25), Vector3(-0.031, bore + 0.006, -0.234), 0.0006)

	# Attachments (each in its marker's space).
	_part(d, "Muzzle", "birdcage")        # flash hider
	_part(d, "MagazineSlot", "mag_30")    # a curved 30-round magazine
	_part(d, "StockSlot", "carbine_stock")
	_part(d, "OpticMount", "red_dot")   # a tube red-dot sight on a riser
	d.markers = {
		"OpticMount": Vector3(0, top + 0.0095, -0.03),
		"UnderbarrelMount": Vector3(0, bore - 0.031, -0.33),
		"Muzzle": Vector3(0, bore, -0.505),
		"MagazineSlot": Vector3(0, -0.03, -0.055),
		"StockSlot": Vector3(0, 0.0, 0.03),
		"CosmeticSlot": Vector3(-0.0135, 0.045, 0.0),
		"EjectionPort": Vector3(0.0142, 0.041, -0.01),
	}


# --- K5 Compact --------------------------------------------------------------------
# A compact submachine gun: a short receiver with a top rail, a barrel shroud, a
# straight magazine the left hand holds, a side-folding stock, a holographic sight.

static func _smg(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.035
	var top := 0.062
	k.profile("metal", _pts([[0.14, 0.0], [0.14, top], [-0.2, top], [-0.2, 0.012], [-0.17, 0.0]]), -0.016, 0.016, 0.002)
	k.profile("polymer", _pts([[0.14, 0.0], [0.14, -0.018], [0.105, -0.026], [-0.035, -0.026], [-0.042, -0.046], [-0.096, -0.046], [-0.1, -0.01], [-0.12, 0.0]]), -0.0145, 0.0145, 0.002)
	k.slot(Vector3(0.0158, 0.022, -0.06), Vector3(0.0166, 0.044, 0.0))                 # ejection port
	k.box("steel", Vector3(-0.024, 0.038, -0.16), Vector3(-0.016, 0.046, -0.13), 0.0008)   # charging handle (left)
	k.side_slots(0.016, 0.012, 0.05, -0.19, -0.172)                                    # cocking slot cover lines
	k.rail("metal", -0.19, 0.135, top + 0.001)
	# Barrel shroud with vents, and the threaded barrel end.
	k.tube("polymer", 0.02, Vector2(0, bore), -0.27, -0.2, 8, 0.002)
	for i in 3:
		k.side_slots(0.0186, bore - 0.005, bore + 0.005, -0.262 + i * 0.022, -0.25 + i * 0.022)
	k.tube("steel", 0.0082, Vector2(0, bore), -0.284, -0.27)
	# Pistol grip, trigger guard and trigger.
	k.profile("polymer", _pts([[0.1, -0.02], [0.14, -0.02], [0.158, -0.116], [0.15, -0.124], [0.128, -0.124], [0.118, -0.1], [0.108, -0.06]]), -0.014, 0.014, 0.002)
	k.box("metal", Vector3(-0.0055, -0.052, 0.045), Vector3(0.0055, -0.046, 0.1))
	k.box("metal", Vector3(-0.0055, -0.05, 0.042), Vector3(0.0055, -0.026, 0.05))
	k.profile("steel", _pts([[0.07, -0.024], [0.076, -0.024], [0.078, -0.042], [0.072, -0.044]]), -0.0026, 0.0026, 0.0006)
	k.box("steel", Vector3(-0.0165, -0.012, 0.1), Vector3(-0.0145, 0.0, 0.118), 0.0005)   # selector

	_part(d, "Muzzle", "thread_cap")
	_part(d, "MagazineSlot", "mag_smg")   # straight, the left hand holds it
	_part(d, "StockSlot", "folding_stock")   # folded beside the receiver's rear
	_part(d, "OpticMount", "holo")   # a holographic sight: an open window
	d.markers = {
		"OpticMount": Vector3(0, top + 0.0085, -0.02),
		"UnderbarrelMount": Vector3(0, 0.0, -0.155),   # under the receiver, ahead of the magazine
		"Muzzle": Vector3(0, bore, -0.284),
		"MagazineSlot": Vector3(0, -0.04, -0.068),
		"StockSlot": Vector3(0, 0.03, 0.14),
		"CosmeticSlot": Vector3(-0.016, 0.03, -0.05),
		"EjectionPort": Vector3(0.0166, 0.033, -0.03),
	}


# --- M12 Breacher --------------------------------------------------------------------
# A pump-action shotgun: a steel receiver, a barrel over a magazine tube, a ribbed pump,
# a pistol grip and a fixed stock in flat dark earth, a bead and a notch rear sight.

static func _shotgun(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.022
	k.profile("metal", _pts([[0.1, -0.026], [0.1, 0.03], [0.08, 0.04], [-0.1, 0.04], [-0.1, -0.026]]), -0.016, 0.016, 0.002)
	k.slot(Vector3(0.0156, 0.004, -0.06), Vector3(0.0165, 0.03, 0.02))                  # ejection port
	k.slot(Vector3(-0.009, -0.0268, -0.08), Vector3(0.009, -0.0258, 0.01))               # loading port
	k.tube("steel", 0.011, Vector2(0, bore), -0.54, -0.1)
	k.tube("metal", 0.0105, Vector2(0, -0.011), -0.46, -0.1)
	k.box("metal", Vector3(-0.012, -0.024, -0.47), Vector3(0.012, 0.035, -0.452), 0.0012)  # barrel clamp
	k.tube("metal", 0.012, Vector2(0, -0.011), -0.478, -0.46)                            # magazine cap
	# Rear sight (a notch on the receiver) and the front bead.
	k.box("metal", Vector3(-0.01, 0.04, 0.058), Vector3(-0.0018, 0.056, 0.07), 0.0006)
	k.box("metal", Vector3(0.0018, 0.04, 0.058), Vector3(0.01, 0.056, 0.07), 0.0006)
	k.box("metal", Vector3(-0.003, bore + 0.009, -0.534), Vector3(0.003, 0.05, -0.524), 0.0005)
	k.tube("steel", 0.0029, Vector2(0, 0.0525), -0.532, -0.526, 10)
	# Pistol grip, trigger guard, trigger, safety.
	k.profile("fde", _pts([[0.06, -0.024], [0.1, -0.024], [0.122, -0.118], [0.1, -0.126], [0.084, -0.12], [0.07, -0.07]]), -0.015, 0.015, 0.002)
	k.box("metal", Vector3(-0.0055, -0.05, 0.0), Vector3(0.0055, -0.044, 0.06))
	k.box("metal", Vector3(-0.0055, -0.048, -0.004), Vector3(0.0055, -0.026, 0.004))
	k.profile("steel", _pts([[0.03, -0.026], [0.036, -0.026], [0.039, -0.042], [0.033, -0.044]]), -0.0026, 0.0026, 0.0006)
	k.tube("steel", 0.0035, Vector2(0, 0.036), 0.07, 0.078, 10)   # safety button, behind the receiver
	# The pump: ribbed, around the magazine tube.
	k.profile("fde", _pts([[-0.33, -0.034], [-0.15, -0.034], [-0.145, 0.004], [-0.335, 0.004]]), -0.0195, 0.0195, 0.003)
	var z := -0.32
	while z < -0.16:
		k.side_slots(0.0195, -0.026, -0.004, z, z + 0.006)
		z += 0.016
	k.box("metal", Vector3(-0.004, -0.02, -0.15), Vector3(0.004, 0.004, -0.1), 0.0006)   # action bar

	_part(d, "Muzzle", "choke")
	_part(d, "StockSlot", "fixed_stock")
	_part(d, "CosmeticSlot", "shell_carrier")   # spare shells on the left side
	d.markers = {
		"OpticMount": Vector3(0, 0.04, -0.02),
		"UnderbarrelMount": Vector3(0, -0.034, -0.24),
		"Muzzle": Vector3(0, bore, -0.54),
		"MagazineSlot": Vector3(0, -0.011, -0.46),
		"StockSlot": Vector3(0, 0.0, 0.1),
		"CosmeticSlot": Vector3(-0.0165, 0.006, -0.03),
		"EjectionPort": Vector3(0.0165, 0.017, -0.02),
	}
	d.base_sight = Vector3(0, 0.052, 0.064)   # notch and bead
	d.base_eye_relief = 0.28


# --- SR-9 Longbow --------------------------------------------------------------------
# A bolt-action rifle: a round receiver with a rail, a tapered barrel, a chassis stock
# in flat dark earth, a detachable box magazine, a muzzle brake, a scope on rings.

static func _sniper(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.02
	k.tube("metal", 0.017, Vector2(0, bore), -0.12, 0.105, 0, 0.002)
	k.slot(Vector3(0.0155, 0.012, -0.03), Vector3(0.017, 0.03, 0.04))                   # ejection port
	k.rail("metal", -0.12, 0.1, bore + 0.015, 0.02)
	# The bolt: its body behind the receiver, the handle out to the right, the knob.
	k.tube("steel", 0.0105, Vector2(0, bore), 0.105, 0.14)
	k.box("steel", Vector3(0.0, bore - 0.004, 0.084), Vector3(0.048, bore + 0.004, 0.094), 0.0008)
	k.tube("steel", 0.009, Vector2(0.052, bore), 0.078, 0.1, 12, 0.002)
	k.tube("steel", 0.0105, Vector2(0, bore), -0.72, -0.12, 0, 0.001, Transform3D.IDENTITY, 0.0075)   # tapered barrel (front thinner)
	# The chassis: forend, action bed, pistol grip.
	k.profile("fde", _pts([[-0.5, -0.03], [-0.13, -0.034], [0.12, -0.03], [0.125, 0.004], [-0.13, 0.008], [-0.49, 0.006]]), -0.022, 0.022, 0.003)
	var z := -0.47
	while z < -0.18:
		k.side_slots(0.022, -0.02, -0.006, z, z + 0.04)
		z += 0.06
	k.profile("fde", _pts([[0.118, -0.03], [0.156, -0.03], [0.182, -0.128], [0.176, -0.136], [0.152, -0.138], [0.138, -0.1], [0.126, -0.06]]), -0.0148, 0.0148, 0.002)
	k.box("metal", Vector3(-0.0055, -0.054, 0.05), Vector3(0.0055, -0.048, 0.118))
	k.box("metal", Vector3(-0.0055, -0.052, 0.046), Vector3(0.0055, -0.03, 0.054))
	k.profile("steel", _pts([[0.084, -0.03], [0.09, -0.03], [0.093, -0.046], [0.087, -0.048]]), -0.0026, 0.0026, 0.0006)
	k.box("steel", Vector3(-0.0045, -0.04, -0.32), Vector3(0.0045, -0.03, -0.3), 0.0006)   # sling stud

	_part(d, "Muzzle", "brake")
	_part(d, "MagazineSlot", "mag_box")
	_part(d, "StockSlot", "chassis_stock")
	_part(d, "OpticMount", "scope_8x")
	d.markers = {
		"OpticMount": Vector3(0, bore + 0.0225, -0.01),
		"UnderbarrelMount": Vector3(0, -0.032, -0.4),
		"Muzzle": Vector3(0, bore, -0.72),
		"MagazineSlot": Vector3(0, -0.03, -0.03),
		"StockSlot": Vector3(0, 0.0, 0.135),
		"CosmeticSlot": Vector3(-0.022, -0.012, -0.3),
		"EjectionPort": Vector3(0.017, 0.021, 0.0),
	}


# --- P9 Sidearm ----------------------------------------------------------------------
# A polymer-frame pistol: a steel slide with front and rear serrations, an accessory rail,
# a textured grip, three-dot iron sights.

static func _pistol(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	var bore := 0.019
	k.profile("metal", _pts([[0.062, 0.004], [0.062, 0.031], [0.054, 0.037], [-0.142, 0.037], [-0.15, 0.031], [-0.15, 0.004]]), -0.0122, 0.0122, 0.0018)
	for i in 6:
		k.side_slots(0.0122, 0.009, 0.031, 0.024 + i * 0.0055, 0.0265 + i * 0.0055)       # rear serrations
	for i in 4:
		k.side_slots(0.0122, 0.009, 0.031, -0.13 + i * 0.0055, -0.1275 + i * 0.0055)      # front serrations
	k.slot(Vector3(0.002, 0.0365, -0.06), Vector3(0.0118, 0.0375, -0.01))               # ejection port (top right)
	k.tube("steel", 0.0062, Vector2(0, bore), -0.153, -0.148, 12, 0.0006)                # barrel crown
	k.slot(Vector3(-0.0035, bore - 0.0035, -0.1535), Vector3(0.0035, bore + 0.0035, -0.152))   # the bore
	# Frame with its accessory rail, grip, trigger guard and trigger.
	k.profile("polymer", _pts([[0.048, 0.004], [-0.142, 0.004], [-0.142, -0.012], [-0.06, -0.016], [0.004, -0.016], [0.03, -0.012]]), -0.0115, 0.0115, 0.0016)
	k.box("polymer", Vector3(-0.0085, -0.02, -0.138), Vector3(0.0085, -0.011, -0.074), 0.0008)   # accessory rail
	for i in 3:
		k.side_slots(0.0085, -0.019, -0.0135, -0.132 + i * 0.02, -0.124 + i * 0.02)
	k.profile("polymer", _pts([[0.012, -0.012], [0.06, -0.008], [0.08, -0.1], [0.074, -0.106], [0.042, -0.108], [0.024, -0.06]]), -0.0142, 0.0142, 0.0022)
	k.box("polymer", Vector3(-0.0058, -0.044, -0.02), Vector3(0.0058, -0.038, 0.022))      # trigger guard, bottom
	k.box("polymer", Vector3(-0.0058, -0.042, -0.026), Vector3(0.0058, -0.014, -0.018))    # its front
	k.profile("steel", _pts([[-0.002, -0.014], [0.004, -0.014], [0.008, -0.032], [0.002, -0.034]]), -0.0024, 0.0024, 0.0005)
	k.box("steel", Vector3(-0.0128, -0.006, 0.006), Vector3(-0.0118, 0.002, 0.018), 0.0003)   # slide release
	# Sights: a rear notch and a front post, with their dots.
	k.box("metal", Vector3(-0.0095, 0.037, 0.04), Vector3(-0.0022, 0.0475, 0.052), 0.0006)
	k.box("metal", Vector3(0.0022, 0.037, 0.04), Vector3(0.0095, 0.0475, 0.052), 0.0006)
	k.box("metal", Vector3(-0.0022, 0.037, -0.138), Vector3(0.0022, 0.0475, -0.13), 0.0005)
	k.box("glass", Vector3(-0.0012, 0.0435, -0.1385), Vector3(0.0012, 0.0455, -0.1375), 0.0)
	_part(d, "MagazineSlot", "mag_pistol")   # the base plate below the grip
	d.markers = {
		"OpticMount": Vector3(0, 0.037, 0.02),
		"UnderbarrelMount": Vector3(0, -0.016, -0.11),
		"Muzzle": Vector3(0, bore, -0.153),
		"MagazineSlot": Vector3(0, -0.106, 0.058),
		"StockSlot": Vector3(0, -0.05, 0.075),
		"CosmeticSlot": Vector3(-0.0122, 0.02, -0.05),
		"EjectionPort": Vector3(0.007, 0.037, -0.035),
	}
	d.base_sight = Vector3(0, 0.0465, 0.046)   # three-dot sights
	d.base_eye_relief = 0.32


# --- RL-4 Launcher --------------------------------------------------------------------
# A recoilless launcher: an olive-drab tube with steel bands and end rings, a pistol
# grip and a front grip, a folding sight on the left.

static func _launcher(d: Dictionary) -> void:
	var k: WeaponKit = d.base
	k.tube("od", 0.055, Vector2.ZERO, -0.6, 0.3, 0, 0.003)
	k.ring("metal", 0.063, 0.048, Vector2.ZERO, -0.62, -0.585)
	k.tube("recess", 0.048, Vector2.ZERO, -0.6, -0.59)                                  # inside the muzzle
	k.ring("metal", 0.07, 0.05, Vector2.ZERO, 0.3, 0.37)
	for zz in [-0.42, -0.18, 0.12]:
		k.tube("metal", 0.0575, Vector2.ZERO, zz, zz + 0.022, 0, 0.0015)
	k.box("polymer", Vector3(-0.012, -0.058, -0.12), Vector3(0.012, -0.045, 0.02), 0.002)   # grip mount
	k.profile("polymer", _pts([[-0.085, -0.055], [-0.04, -0.055], [-0.025, -0.165], [-0.05, -0.172], [-0.07, -0.16]]), -0.015, 0.015, 0.0025)
	k.box("metal", Vector3(-0.0055, -0.072, -0.115), Vector3(0.0055, -0.066, -0.06))
	k.box("metal", Vector3(-0.0055, -0.07, -0.12), Vector3(0.0055, -0.055, -0.112))
	k.profile("steel", _pts([[-0.096, -0.056], [-0.09, -0.056], [-0.087, -0.068], [-0.093, -0.07]]), -0.0026, 0.0026, 0.0006)
	k.profile("polymer", _pts([[-0.33, -0.055], [-0.28, -0.055], [-0.282, -0.15], [-0.328, -0.15]]), -0.014, 0.014, 0.0025)   # front grip
	k.box("metal", Vector3(-0.07, 0.03, -0.16), Vector3(-0.04, 0.045, -0.04), 0.0015)   # sight bracket
	k.box("metal", Vector3(-0.048, 0.0, -0.15), Vector3(-0.03, 0.04, -0.05), 0.0015)

	_part(d, "OpticMount", "folding_sight")
	d.markers = {
		"OpticMount": Vector3(-0.06, 0.045, -0.06),
		"UnderbarrelMount": Vector3(0, -0.055, -0.3),
		"Muzzle": Vector3(0, 0, -0.62),
		"MagazineSlot": Vector3(0, 0, 0.37),
		"StockSlot": Vector3(0, -0.06, 0.25),
		"CosmeticSlot": Vector3(0.055, 0.0, -0.2),
		"EjectionPort": Vector3(0, 0, 0.37),
	}
