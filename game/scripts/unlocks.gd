## What a player has unlocked (Phase 19): weapons by player level (progression.json
## "unlocks"), attachments by the requirement in their own resource (attachment_def.gd
## unlock_requirement: player level, the weapon's mastery level, default). Unlocking is
## separate from fitting: an unlocked attachment still only goes on the weapons it is
## compatible with (attachment_catalog.gd).
## Static and cheap: nothing here builds a model. `level` is the player's level;
## `mastery` is {weapon id: mastery level} (missing = 1).
##   const Unlocks := preload("res://scripts/unlocks.gd")
extends RefCounted

const Progression := preload("res://scripts/progression.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")


# --- Weapons -------------------------------------------------------------------------------

static func weapon_level(weapon_id: String) -> int:
	return Progression.unlock_level("weapon", weapon_id)


## Starter weapons: available from the first match.
static func is_default_weapon(weapon_id: String) -> bool:
	return weapon_level(weapon_id) <= 1


## A selectable weapon (a primary or a sidearm) unlocked at `level`. The launcher is a
## map pickup, never part of a loadout.
static func weapon_unlocked(weapon_id: String, level: int) -> bool:
	return (weapon_id in WeaponData.PRIMARIES or weapon_id in WeaponData.SIDEARMS) and level >= weapon_level(weapon_id)


## Every selectable weapon unlocked at `level`, in menu order.
static func unlocked_weapons(level: int) -> Array:
	return (WeaponData.PRIMARIES + WeaponData.SIDEARMS).filter(func(w: String) -> bool: return weapon_unlocked(w, level))


# --- Attachments ---------------------------------------------------------------------------

## The requirement for attachment `att` on weapon `weapon_id`: {default, level, mastery,
## challenge}, with the weapon category's override applied. A weapon's own default part
## is always {default: true}.
static func attachment_requirement(att: String, weapon_id: String) -> Dictionary:
	var out := {"default": false, "level": 1, "mastery": 1, "challenge": ""}
	var def: AttachmentDef = AttachmentCatalog.get_def(att)
	if def == null:
		return {"default": false, "level": 9999, "mastery": 9999, "challenge": "", "unknown": true}
	if AttachmentCatalog.default_id(weapon_id, def.category) == att:
		out.default = true
		return out
	var req: Dictionary = def.unlock_requirement
	var cat := String(WeaponData.WEAPONS.get(weapon_id, {}).get("category", ""))
	var by_cat = req.get("by_category", {})
	if by_cat is Dictionary and by_cat.get(cat) is Dictionary:
		req = by_cat[cat]
	out.default = bool(req.get("default", false))
	out.level = maxi(int(req.get("level", 1)), 1)
	out.mastery = maxi(int(req.get("mastery", 1)), 1)
	out.challenge = String(req.get("challenge", ""))
	if req.is_empty():
		out.default = true
	return out


## Whether attachment `att` is unlocked for weapon `weapon_id` (compatibility is checked
## separately). `challenges`: completed challenge ids (none exist yet).
static func attachment_unlocked(att: String, weapon_id: String, level: int, mastery: Dictionary, challenges: Array = []) -> bool:
	var r := attachment_requirement(att, weapon_id)
	if r.get("unknown", false):
		return false
	if r.default:
		return true
	if String(r.challenge) != "" and String(r.challenge) not in challenges:
		return false
	return level >= int(r.level) and int(mastery.get(weapon_id, 1)) >= int(r.mastery)


# --- Finishes (Phase 20) -------------------------------------------------------------------

## Finish `id`'s requirement on weapon `weapon_id`: {default, level, mastery, challenge
## (Phase 21: a challenge id, "" if none; "{weapon}" in it stands for the weapon)}.
static func finish_requirement(id: String, weapon_id := "") -> Dictionary:
	if not WeaponFinishes.has(id):
		return {"default": false, "level": 9999, "mastery": 9999, "challenge": "", "unknown": true}
	var u: Dictionary = WeaponFinishes.info(id).get("unlock", {})
	return {"default": bool(u.get("default", false)) or u.is_empty(), "level": maxi(int(u.get("level", 1)), 1),
			"mastery": maxi(int(u.get("mastery", 1)), 1), "challenge": String(u.get("challenge", "")).replace("{weapon}", weapon_id)}


## Whether finish `id` may be worn on weapon `weapon_id` (any finish fits any weapon).
## `earned`: completed challenge ids (a Dictionary or an Array; Phase 21 mastery finishes).
static func finish_unlocked(id: String, weapon_id: String, level: int, mastery: Dictionary, earned = {}) -> bool:
	var r := finish_requirement(id, weapon_id)
	if r.get("unknown", false):
		return false
	if r.default:
		return true
	if String(r.challenge) != "" and not earned.has(String(r.challenge)):
		return false
	return level >= int(r.level) and int(mastery.get(weapon_id, 1)) >= int(r.mastery)


## A finish's requirement in words: "Mastery 10", "Level 25", "Available".
static func describe_finish(id: String) -> String:
	var r := finish_requirement(id)
	if r.get("unknown", false):
		return "Unknown"
	if r.default:
		return "Available"
	var tier := String(WeaponFinishes.info(id).get("mastery_tier", ""))
	if tier != "":
		return "%s mastery tier" % tier.capitalize()
	var parts := []
	if int(r.level) > 1:
		parts.append("Level %d" % int(r.level))
	if int(r.mastery) > 1:
		parts.append("Mastery %d" % int(r.mastery))
	return " and ".join(parts)


## Unlocked and compatible: what may actually be fitted on the weapon.
static func can_fit(att: String, weapon_id: String, level: int, mastery: Dictionary) -> bool:
	return AttachmentCatalog.compatible(weapon_id, att) and attachment_unlocked(att, weapon_id, level, mastery)


## A requirement in words: "Mastery 5", "Level 10 and mastery 13", "Available".
static func describe(att: String, weapon_id: String) -> String:
	var r := attachment_requirement(att, weapon_id)
	if r.get("unknown", false):
		return "Unknown"
	if r.default:
		return "Available"
	var parts := []
	if int(r.level) > 1:
		parts.append("Level %d" % int(r.level))
	if int(r.mastery) > 1:
		parts.append("Mastery %d" % int(r.mastery))
	if String(r.challenge) != "":
		parts.append("Challenge")
	return " and ".join(parts) if not parts.is_empty() else "Available"


## A configuration with locked parts taken out (they show the default instead):
## {config, locked: [attachment ids]}. Compatibility is the catalogue's job; this only
## removes what isn't unlocked yet. The saved configuration is left as it was.
static func filter_config(weapon_id: String, config: Dictionary, level: int, mastery: Dictionary, earned = {}) -> Dictionary:
	var out := {}
	var locked := []
	for cat in config:
		var att := String(config[cat])
		var ok := finish_unlocked(att, weapon_id, level, mastery, earned) if cat == WeaponFinishes.KEY \
				else attachment_unlocked(att, weapon_id, level, mastery)
		if ok:
			out[cat] = att
		else:
			locked.append(att)
	return {"config": out, "locked": locked}


## Every weapon's configuration (profile.attachments) filtered the same way.
static func filter_all(configs: Dictionary, level: int, mastery: Dictionary, earned = {}) -> Dictionary:
	var out := {}
	for w in configs:
		if configs[w] is Dictionary:
			var f := filter_config(String(w), configs[w], level, mastery, earned)
			if not (f.config as Dictionary).is_empty():
				out[w] = f.config
	return out


## {weapon id: [attachment ids unlocked and compatible, non-default]} for the weapons
## unlocked at `level`.
static func unlocked_attachments(level: int, mastery: Dictionary) -> Dictionary:
	var out := {}
	for w in unlocked_weapons(level):
		var list := []
		for cat in AttachmentCatalog.categories(w):
			for att in AttachmentCatalog.choices(w, cat):
				if att != AttachmentCatalog.default_id(w, cat) and attachment_unlocked(att, w, level, mastery):
					list.append(att)
		list.sort()
		out[w] = list
	return out
