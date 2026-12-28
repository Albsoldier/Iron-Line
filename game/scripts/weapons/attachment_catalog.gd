## Looks up attachment definitions and checks configurations (Phase 16). Static:
##   const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
## A configuration is what a weapon wears: {category: attachment id}. A category not in
## it wears the weapon's default. Everything that reads a configuration from a save
## or the network goes through `clean()`: unknown, incompatible or malformed entries
## are dropped (the default shows instead).
extends RefCounted

const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponDesigns := preload("res://scripts/weapons/weapon_designs.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const LIBRARY_PATH := "res://resources/attachments/library.tres"
## The longest attachment id accepted from a save or the network.
const ID_MAX := 32

static var _defs := {}
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var lib = load(LIBRARY_PATH)
	if lib == null:
		push_error("attachment library missing: " + LIBRARY_PATH)
		return
	for d in lib.attachments:
		if d is AttachmentDef and d.id != "" and not _defs.has(d.id):
			_defs[d.id] = d


static func get_def(id: String) -> AttachmentDef:
	_load()
	return _defs.get(id)


static func all_ids() -> Array:
	_load()
	var ids := _defs.keys()
	ids.sort()
	return ids


## The weapon's default attachment in `category` ("" if it has none).
static func default_id(weapon_id: String, category: String) -> String:
	var d := WeaponDesigns.design_defaults(weapon_id)
	return String(d.get(AttachmentDef.CATEGORY_MOUNTS.get(category, ""), ""))


## The categories weapon `weapon_id` offers (its declared slots).
static func categories(weapon_id: String) -> Array:
	return WeaponDesigns.SLOTS.get(weapon_id, [])


## Whether attachment `id` may go on weapon `weapon_id`: it exists, lists the weapon,
## and the weapon offers its category (or it is the weapon's own default).
static func compatible(weapon_id: String, id: String) -> bool:
	var d := get_def(id)
	if d == null or not d.fits(weapon_id):
		return false
	return d.category in categories(weapon_id) or default_id(weapon_id, d.category) == id


## Every attachment weapon `weapon_id` can wear in `category`, default first.
static func choices(weapon_id: String, category: String) -> Array:
	_load()
	var out := []
	var def_id := default_id(weapon_id, category)
	if def_id != "":
		out.append(def_id)
	for id in all_ids():
		var d: AttachmentDef = _defs[id]
		if d.category == category and id != def_id and compatible(weapon_id, id):
			out.append(id)
	return out


## A configuration made safe: keeps only {category: id} pairs that are compatible and
## in the right category; drops the rest. Returns {"config", "rejected"} where
## `rejected` counts what was dropped.
static func clean(weapon_id: String, config) -> Dictionary:
	var out := {}
	var rejected := 0
	if not config is Dictionary:
		return {"config": out, "rejected": 0 if config == null else 1}
	if config.size() > AttachmentDef.CATEGORIES.size() * 2:
		return {"config": out, "rejected": config.size()}  # (not a real configuration)
	for category in config:
		var id = config[category]
		if not (category is String and id is String) or String(id).length() > ID_MAX:
			rejected += 1
			continue
		# Phase 20: the weapon's cosmetic finish travels with its attachments.
		if category == WeaponFinishes.KEY:
			if not WeaponFinishes.has(id):
				rejected += 1
			elif id != WeaponFinishes.DEFAULT:
				out[category] = id
			continue
		var d := get_def(id)
		if d == null or d.category != category or not compatible(weapon_id, id):
			rejected += 1
			continue
		if default_id(weapon_id, category) == id:
			continue  # the default needs no entry
		out[category] = id
	return {"config": out, "rejected": rejected}


## Every weapon's configuration made safe: {weapon id: config}. Unknown weapons and
## empty configurations are dropped.
static func clean_all(configs) -> Dictionary:
	var out := {}
	var rejected := 0
	if not configs is Dictionary:
		return {"configs": out, "rejected": 0 if configs == null else 1}
	if configs.size() > WeaponDesigns.IDS.size() * 2:
		return {"configs": out, "rejected": configs.size()}  # (not a real save or message)
	for w in configs:
		if not w is String or w not in WeaponDesigns.IDS:
			rejected += 1
			continue
		var c := clean(w, configs[w])
		rejected += int(c.rejected)
		if not (c.config as Dictionary).is_empty():
			out[w] = c.config
	return {"configs": out, "rejected": rejected}


## What weapon `weapon_id` wears with `config`: {mount marker: attachment id}, every
## mount with something on it (defaults included). `config` must be clean.
static func resolve(weapon_id: String, config: Dictionary) -> Dictionary:
	var out := {}
	for category in AttachmentDef.CATEGORIES:
		var id := String(config.get(category, default_id(weapon_id, category)))
		if id != "":
			out[get_mount(id, category)] = id
	return out


static func get_mount(id: String, category: String) -> String:
	var d := get_def(id)
	return d.mount_marker() if d != null else String(AttachmentDef.CATEGORY_MOUNTS.get(category, ""))


## A short text key for a configuration (caches, logs): "optic=holo,muzzle=suppressor",
## with ",finish=tan" at the end when it has a finish (Phase 20).
static func key(config: Dictionary) -> String:
	var k := parts_key(config)
	if config.has(WeaponFinishes.KEY):
		k += ("," if k != "" else "") + "finish=%s" % config[WeaponFinishes.KEY]
	return k


## The key of the parts alone (the geometry; a finish only changes materials).
static func parts_key(config: Dictionary) -> String:
	var parts := []
	for category in AttachmentDef.CATEGORIES:
		if config.has(category):
			parts.append("%s=%s" % [category, config[category]])
	return ",".join(parts)
