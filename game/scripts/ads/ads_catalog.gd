## Picks the ADS profile for a weapon and its fitted optic (Phase 17). Static:
##   const AdsCatalog := preload("res://scripts/ads/ads_catalog.gd")
##   AdsCatalog.profile_for("rifle", "holo")
## The most specific profile wins: this weapon with this optic, then any weapon with
## this optic, then this weapon's iron sights, then the general iron sights. An optic
## nothing describes (an unknown or invalid one) gets its weapon's iron-sight view,
## so aiming always works.
## Development tweaks (the test panel) are kept apart in `overrides` and never saved.
extends RefCounted

const AdsProfile := preload("res://scripts/ads/ads_profile.gd")
const LIBRARY_PATH := "res://resources/ads/library.tres"

static var _profiles: Array = []
static var _loaded := false
## Test panel only: profile id -> {"camera_offset", "transition", "reticle_brightness"}.
static var overrides := {}


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var lib = load(LIBRARY_PATH)
	if lib == null:
		push_error("ADS library missing: " + LIBRARY_PATH)
		return
	for p in lib.profiles:
		if p is AdsProfile and p.id != "":
			_profiles.append(p)


static func all() -> Array:
	_load()
	return _profiles


static func get_profile(id: String) -> AdsProfile:
	for p in all():
		if p.id == id:
			return p
	return null


static func profile_for(weapon_id: String, optic_id: String) -> AdsProfile:
	var best: AdsProfile = null
	var best_score := -1
	for p: AdsProfile in all():
		var score := -1
		if p.optic_id == optic_id and p.weapon_id == weapon_id:
			score = 4
		elif p.optic_id == optic_id and p.weapon_id == "" and optic_id != "":
			score = 3
		elif p.optic_id == "" and p.weapon_id == weapon_id:
			score = 2
		elif p.optic_id == "" and p.weapon_id == "":
			score = 1
		if score > best_score:
			best = p
			best_score = score
	return best


## A profile's value with the test panel's tweak, if any.
static func value(p: AdsProfile, key: String):
	var o: Dictionary = overrides.get(p.id, {})
	return o.get(key, p.get(key))


static func set_override(p: AdsProfile, key: String, v) -> void:
	var o: Dictionary = overrides.get(p.id, {})
	o[key] = v
	overrides[p.id] = o


static func clear_overrides() -> void:
	overrides.clear()
