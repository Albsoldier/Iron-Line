## A soldier's weapon attachments (Phase 16): what each of their weapons wears, and the
## rules for changing it. One per soldier (player.gd, bot.gd, net_puppet.gd); the
## weapon models read it (weapon.gd first person, bot_model.gd third person).
## Visual only: nothing here reaches damage, ammunition, fire rate, recoil, reloads,
## accuracy, movement or the authority.
##   var m := AttachmentManager.new()
##   m.equip("rifle", "holo")               # replaces the rifle's optic
##   m.unequip("rifle", "optic")            # back to the default optic
##   m.reset("rifle")                       # every slot back to default
##   m.load_configs(saved)                  # a save or a network message (cleaned)
##   m.config("rifle")                      # {category: attachment id}
## A configuration lists only what differs from the defaults; one attachment per
## category, so equipping in a taken category replaces what was there.
extends RefCounted

const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")

## A weapon's configuration changed (the models that show it update).
signal changed(weapon_id: String)

var _configs := {}  # weapon id -> {category: attachment id}
## Entries refused so far (unknown, incompatible or malformed).
var rejected := 0


## What weapon `weapon_id` wears: {category: attachment id}, defaults left out.
func config(weapon_id: String) -> Dictionary:
	return (_configs.get(weapon_id, {}) as Dictionary).duplicate()


## The attachment weapon `weapon_id` wears in `category` (its default if none chosen).
func equipped(weapon_id: String, category: String) -> String:
	return String(_configs.get(weapon_id, {}).get(category, AttachmentCatalog.default_id(weapon_id, category)))


## Puts attachment `id` on weapon `weapon_id`, replacing what was in its category.
## False (and nothing changes) if it doesn't fit.
func equip(weapon_id: String, id: String) -> bool:
	if not AttachmentCatalog.compatible(weapon_id, id):
		rejected += 1
		return false
	var category: String = AttachmentCatalog.get_def(id).category
	var c: Dictionary = _configs.get(weapon_id, {})
	if AttachmentCatalog.default_id(weapon_id, category) == id:
		if not c.has(category):
			return true
		c.erase(category)
	elif c.get(category) == id:
		return true
	else:
		c[category] = id
	_store(weapon_id, c)
	return true


## Phase 20: the cosmetic finish weapon `weapon_id` wears ("default" if none).
func finish(weapon_id: String) -> String:
	return WeaponFinishes.of(_configs.get(weapon_id, {}))


## Sets weapon `weapon_id`'s finish; the default clears it. False for an unknown finish.
func set_finish(weapon_id: String, id: String) -> bool:
	if not WeaponFinishes.has(id):
		rejected += 1
		return false
	var c: Dictionary = _configs.get(weapon_id, {})
	if id == WeaponFinishes.DEFAULT:
		if not c.has(WeaponFinishes.KEY):
			return true
		c.erase(WeaponFinishes.KEY)
	elif c.get(WeaponFinishes.KEY) == id:
		return true
	else:
		c[WeaponFinishes.KEY] = id
	_store(weapon_id, c)
	return true


## Takes the chosen attachment off `category`: the default part shows again (or the
## mount is empty, if the weapon has no default there).
func unequip(weapon_id: String, category: String) -> void:
	var c: Dictionary = _configs.get(weapon_id, {})
	if c.has(category):
		c.erase(category)
		_store(weapon_id, c)


## Every slot of weapon `weapon_id` back to default.
func reset(weapon_id: String) -> void:
	if _configs.has(weapon_id):
		_configs.erase(weapon_id)
		changed.emit(weapon_id)


func reset_all() -> void:
	var ids := _configs.keys()
	_configs.clear()
	for w in ids:
		changed.emit(w)


## Replaces every configuration with `configs` ({weapon id: config}) from a save or a
## network message: cleaned first, so anything unknown or incompatible is dropped and
## the default shows instead. Returns how many entries were dropped.
func load_configs(configs) -> int:
	var c := AttachmentCatalog.clean_all(configs)
	var before := _configs.keys()
	_configs = c.configs
	rejected += int(c.rejected)
	for w in before + _configs.keys():
		changed.emit(w)
	return int(c.rejected)


## Every configuration, ready to save or send: {weapon id: config} (defaults left out).
func to_dict() -> Dictionary:
	return _configs.duplicate(true)


## Only the weapons in `weapon_ids` (what a soldier carries), for network messages.
func for_weapons(weapon_ids: Array) -> Dictionary:
	var out := {}
	for w in weapon_ids:
		if _configs.has(w):
			out[w] = (_configs[w] as Dictionary).duplicate()
	return out


## Makes built weapon model `model` (weapon_visuals.gd) wear its configuration.
func apply_to(model: Node3D) -> bool:
	if model == null or not model.has_meta("weapon_id"):
		return false
	return WeaponVisuals.apply(model, config(String(model.get_meta("weapon_id"))))


func _store(weapon_id: String, c: Dictionary) -> void:
	if c.is_empty():
		_configs.erase(weapon_id)
	else:
		_configs[weapon_id] = c
	changed.emit(weapon_id)


## A valid configuration for a bot (bots show variety): each slot the weapon offers
## keeps its default half the time, else takes one of its choices. `seed_text` makes
## it repeatable (the bot's name).
static func random_config(weapon_id: String, seed_text: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/%s" % [seed_text, weapon_id])
	var out := {}
	for category in AttachmentCatalog.categories(weapon_id):
		var options := AttachmentCatalog.choices(weapon_id, category)
		if options.size() < 2 or rng.randf() < 0.5:
			continue
		var pick := String(options[rng.randi_range(0, options.size() - 1)])
		if pick != AttachmentCatalog.default_id(weapon_id, category):
			out[category] = pick
	return out
