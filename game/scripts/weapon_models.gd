## First-person weapon models: Iron Line's own designs (Phase 15,
## weapons/weapon_visuals.gd), with the player's arms holding them on request.
## Each model points along -Z with its grip point at the origin; metas: "muzzle"
## (Vector3, the muzzle device's tip), "sight_height" (the sight line above the grip,
## lined up with the centre of the screen when aiming; not on the launcher) and
## "spec" (weapons/weapon_visual_spec.gd: markers and sight references).
extends RefCounted

const ViewmodelArms := preload("res://scripts/viewmodel_arms.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")


## The first-person model of weapon `id`; with_arms adds the player's hands holding it.
static func build(id: String, with_arms := false, camo := "woodland") -> Node3D:
	var m := WeaponVisuals.build(id if id in WeaponVisuals.WeaponDesigns.IDS else "rifle")
	if with_arms:
		ViewmodelArms.add_to(m, id, camo)
	return m
