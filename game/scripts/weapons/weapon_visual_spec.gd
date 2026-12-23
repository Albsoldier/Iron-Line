## What a weapon's visuals offer the systems built on them (Phase 15), one per weapon:
## its named attachment points, its sight and aiming references, and the attachments
## it shows by default. weapon_visuals.gd makes them from weapon_designs.gd; anything
## can read one with WeaponVisuals.spec(id).
## - Phase 16 (attachments): replace the visual under a mount marker (OpticMount,
##   UnderbarrelMount, Muzzle, MagazineSlot, StockSlot, CosmeticSlot) without
##   rebuilding the base model.
## - Phase 17 (sights): the aiming position comes from the equipped optic:
##   `sight_point()` (where the sight line runs, in the weapon's space) plus the
##   optic's own offset; `aim_offset` tunes it per weapon.
extends Resource

## The mount and reference markers, as positions in the weapon's space (metres; the
## barrel along -Z, up +Y, the grip point at the origin).
const MOUNTS := ["OpticMount", "UnderbarrelMount", "Muzzle", "MagazineSlot", "StockSlot", "CosmeticSlot"]
const REFERENCES := ["SightAlignment", "AimReference", "EjectionPort"]

@export var weapon_id := ""
## Marker name -> Transform3D in the weapon's space.
@export var markers := {}
## The sight line's height above the grip point (the centre of the screen when aiming).
@export var sight_height := 0.0
## How far behind the rear sight (or the optic) the eye sits when aiming (metres).
@export var eye_relief := 0.0
## A per-weapon tweak to the aiming position, added after lining up the sights.
@export var aim_offset := Vector3.ZERO
## "red_dot", "iron", "scope" or "launcher": what the default sight is.
@export var sight_type := ""
## Mount marker -> the attachment shown by default ("" for none).
@export var default_attachments := {}
## Where the muzzle flash appears: the tip of the default muzzle device.
@export var muzzle_tip := Vector3.ZERO


func marker(name: String) -> Transform3D:
	return markers.get(name, Transform3D.IDENTITY)


## The point the sight line passes through (the default sight's centre).
func sight_point() -> Vector3:
	return marker("SightAlignment").origin


## Where the eye goes to aim through the default sight, in the weapon's space.
func aim_point() -> Vector3:
	return marker("AimReference").origin + aim_offset
