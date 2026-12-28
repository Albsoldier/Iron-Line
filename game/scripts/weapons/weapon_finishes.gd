## Weapon finishes (Phase 20): cosmetic paint schemes, from data/weapon_finishes.json.
## A finish swaps which shared material (weapon_materials.gd) each surface of a weapon
## uses: no mesh is duplicated and nothing about gameplay changes. A weapon wears its
## finish as the "finish" entry of its attachment configuration (attachment_catalog.gd
## cleans it, weapon_visuals.gd applies it), so saves, the LAN and every view carry it
## with the attachments. Unlocks: unlocks.gd finish_unlocked().
##   const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
extends RefCounted

const PATH := "res://data/weapon_finishes.json"
## The configuration key a finish travels under.
const KEY := "finish"
const DEFAULT := "default"

static var _list: Array = []
static var _by_id := {}


static func _load() -> void:
	if not _list.is_empty():
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	for f in d.finishes:
		_list.append(f)
		_by_id[String(f.id)] = f


## Every finish id, in menu order (the default first).
static func ids() -> Array:
	_load()
	return _list.map(func(f: Dictionary) -> String: return String(f.id))


static func has(id: String) -> bool:
	_load()
	return _by_id.has(id)


static func info(id: String) -> Dictionary:
	_load()
	return _by_id.get(id, _by_id.get(DEFAULT, {}))


static func display_name(id: String) -> String:
	return String(info(id).get("name", id))


## The material a surface named `surface` uses with finish `id`.
static func material_for(id: String, surface: String) -> String:
	return String((info(id).get("surfaces", {}) as Dictionary).get(surface, surface))


## The finish id in a configuration (the default if none).
static func of(config: Dictionary) -> String:
	var f = config.get(KEY, DEFAULT)
	return String(f) if f is String and has(String(f)) else DEFAULT
