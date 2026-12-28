## One weapon attachment's definition (Phase 16): a resource in
## resources/attachments/<id>.tres, listed in resources/attachments/library.tres.
## Visual only: nothing here changes how a weapon behaves. Gameplay modifiers, when
## they come, belong in their own resource keyed by the same id, decided by the
## authority, never here.
## Saves and network messages use `id` only, never a path.
extends Resource

## The categories, and the weapon marker each one mounts on (weapon_visual_spec.gd).
const CATEGORIES := ["optic", "underbarrel", "muzzle", "magazine", "stock", "cosmetic"]
const CATEGORY_MOUNTS := {
	"optic": "OpticMount", "underbarrel": "UnderbarrelMount", "muzzle": "Muzzle",
	"magazine": "MagazineSlot", "stock": "StockSlot", "cosmetic": "CosmeticSlot",
}

## Stable id: what saves and network messages use. Never change it once released.
@export var id := ""
@export var display_name := ""
@export_multiline var description := ""
@export_enum("optic", "underbarrel", "muzzle", "magazine", "stock", "cosmetic") var category := "optic"
## The weapons it fits (weapon_data.gd ids). A weapon must also offer the category
## (weapon_designs.gd SLOTS) unless this is that weapon's default for the slot.
@export var compatible_weapons := PackedStringArray()
## Its shape, built in code (attachment_designs.gd), used when no scene is given.
@export var design := ""
## Optional hand-made models (a scene whose root is a Node3D, in the mount marker's
## space). When set they replace `design` in first and third person.
@export var first_person_scene: PackedScene
@export var third_person_scene: PackedScene
## Optional picture for menus (tools/attachment_previews.gd renders them).
@export var preview_image: Texture2D
## The marker it mounts on: empty means the category's (CATEGORY_MOUNTS).
@export var mount := ""
## Per-weapon placement on top of the marker: weapon id -> Transform3D.
@export var weapon_offsets := {}
## When it can be fitted (Phase 19, read by unlocks.gd), separate from which weapons
## it fits:
##   {"default": true}       always available
##   {"mastery": n}          the weapon it goes on has reached mastery level n
##   {"level": n}            the player has reached level n (with "mastery": both)
##   {"challenge": "id"}     a future challenge (none exist yet: stays locked)
##   {"by_category": {weapon category: {...}}}  overrides for some categories
## A weapon's own default parts are always available on that weapon.
@export var unlock_requirement := {}
## A clearly labelled stand-in shape, waiting for a proper model.
@export var placeholder := false


func mount_marker() -> String:
	return mount if mount != "" else String(CATEGORY_MOUNTS.get(category, ""))


func offset_for(weapon_id: String) -> Transform3D:
	var o = weapon_offsets.get(weapon_id)
	return o if o is Transform3D else Transform3D.IDENTITY


func fits(weapon_id: String) -> bool:
	return weapon_id in compatible_weapons
