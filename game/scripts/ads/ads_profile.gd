## How aiming down sights looks for one kind of sight (Phase 17): a resource in
## resources/ads/<id>.tres, listed in resources/ads/library.tres. The camera and the
## weapon read these; nothing per weapon is written in their code.
## Presentation only: the gameplay aim (its time, spread and movement speed,
## weapon_data.gd) is untouched. Ids are stable; the sight is picked from the weapon
## and its fitted optic (ads_catalog.gd).
extends Resource

## "iron" (sights on the gun), "red_dot", "holo" (a reticle in a window), "scope" (the
## scope overlay and zoom; the gun is hidden), "launcher" (its own aperture).
const SIGHT_TYPES := ["iron", "red_dot", "holo", "scope", "launcher"]

@export var id := ""
## The weapon it is for ("" = any weapon).
@export var weapon_id := ""
## The optic it is for (an attachment id; "" = the gun's own iron sights).
@export var optic_id := ""
@export_enum("iron", "red_dot", "holo", "scope", "launcher") var sight_type := "iron"
## The weapon model's sight marker it lines up with the centre of the screen
## (weapon_visuals.gd: the fitted optic's sight, or the iron sights).
@export var sight_reference := "SightAlignment"
## A fine adjustment of where the weapon sits when aimed (metres, in camera space).
@export var camera_offset := Vector3.ZERO
## Field of view while aimed, as a share of the hip one. 0: the weapon's own
## (weapon_data.gd aim_fov_mult). Scopes use `magnification` instead.
@export_range(0.0, 1.0) var fov_mult := 0.0
## Scopes: how much closer things look (field of view divided by it).
@export_range(1.0, 12.0) var magnification := 1.0
## Seconds to go into and out of the aimed view. 0: the weapon's own aim time (the
## same as the gameplay aim, so the picture and the accuracy move together).
@export_range(0.0, 1.0) var transition := 0.0
## The reticle: a style ("dot", "holo", "crosshair") drawn by reticle.gd, or a texture.
@export var reticle_style := ""
@export var reticle_texture: Texture2D
## Its size: the angle it covers (milliradians: 1 mrad is 1 cm at 10 m).
@export_range(0.5, 40.0) var reticle_size_mrad := 2.0
@export var reticle_color := Color(1.0, 0.18, 0.12)
## Brightness (1: normal). Scaled again by the player's setting.
@export_range(0.0, 4.0) var reticle_brightness := 1.0
## Scopes: the overlay's picture (null: drawn by the HUD, a black ring).
@export var scope_overlay: Texture2D
## Look sensitivity while aimed (times the weapon's own and the player's setting).
@export_range(0.1, 2.0) var ads_sensitivity_mult := 1.0
## Look sensitivity while looking through a scope (times the player's scoped setting).
@export_range(0.05, 2.0) var scoped_sensitivity_mult := 1.0
## Hide the weapon model when fully aimed (scopes).
@export var hide_weapon := false


func is_scope() -> bool:
	return sight_type == "scope"


func has_reticle() -> bool:
	return sight_type in ["red_dot", "holo"] and (reticle_style != "" or reticle_texture != null)
