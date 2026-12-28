## Loadouts (Phase 20): named sets of equipment the player takes into a match. Six
## starter classes (editable, can be reset, never deleted) and up to MAX_CUSTOM custom
## ones (created, duplicated, renamed, deleted). One is active. Stored in the profile
## (profile.gd `loadouts`, profile version 5).
##
## A loadout: {id, name, kind ("default"/"custom"), primary, secondary,
##   primary_config, secondary_config (attachment configurations: {category: attachment
##   id, "finish": finish id}), grenade, tactical}.
## Only equipment that exists in the game: the grenade is the frag (the only kind);
## there is no tactical equipment yet ("" is the only value).
##
## Every edit is checked: weapons must be unlocked and in the right slot; attachments
## compatible with the weapon, unlocked, one per slot; finishes unlocked. What a
## loadout holds is always clean (attachment_catalog.gd), and before a match usable()
## swaps anything locked since for the starter or the default part.
## Static: `const Loadouts := preload("res://scripts/loadouts.gd")`.
extends RefCounted

const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const Unlocks := preload("res://scripts/unlocks.gd")

const MAX_CUSTOM := 10
const NAME_MAX := 24
## Equipment that exists (WeaponData.GRENADE is the frag grenade).
const GRENADES := ["frag"]
const TACTICAL := [""]
const SLOTS := ["primary", "secondary"]

## The starter classes, all with level-1 weapons.
const DEFAULTS := [
	{"id": "assault", "name": "Assault", "primary": "rifle", "secondary": "pistol"},
	{"id": "close_quarters", "name": "Close Quarters", "primary": "smg", "secondary": "pistol"},
	{"id": "breacher", "name": "Breacher", "primary": "shotgun", "secondary": "pistol"},
	{"id": "support", "name": "Support", "primary": "lmg_bulwark", "secondary": "pistol"},
	{"id": "marksman", "name": "Marksman", "primary": "dmr_ranger", "secondary": "pistol"},
	{"id": "sniper", "name": "Sniper", "primary": "sniper", "secondary": "pistol"},
]
const DEFAULT_ACTIVE := "assault"


static func _template(id: String) -> Dictionary:
	for d in DEFAULTS:
		if String(d.id) == id:
			return d
	return {}


## A loadout made from a template: factory configurations.
static func make(id: String, name: String, kind: String, primary: String, secondary: String) -> Dictionary:
	return {"id": id, "name": name, "kind": kind, "primary": primary, "secondary": secondary,
			"primary_config": {}, "secondary_config": {}, "grenade": "frag", "tactical": ""}


static func defaults() -> Dictionary:
	var items := []
	for d in DEFAULTS:
		items.append(make(String(d.id), String(d.name), "default", String(d.primary), String(d.secondary)))
	return {"active": DEFAULT_ACTIVE, "items": items}


static func clean_name(text, fallback := "Loadout") -> String:
	var out := ""
	if text is String:
		for c in String(text).strip_edges():
			if c.unicode_at(0) >= 32 and c.unicode_at(0) != 127:
				out += c
	out = out.strip_edges().left(NAME_MAX)
	return out if out != "" else fallback


## One loadout made safe: known weapons in their slots (else the template's or the
## starters), clean configurations, the frag grenade, no tactical. Unlocks are not
## checked here (usable() does, before a match), so a save never loses anything.
static func sanitize_one(l, kind: String, id: String) -> Dictionary:
	var t := _template(id)
	var src: Dictionary = l if l is Dictionary else {}
	var name_fallback := String(t.get("name", "Loadout"))
	var out := make(id, clean_name(src.get("name", name_fallback), name_fallback), kind,
			String(t.get("primary", "rifle")), String(t.get("secondary", "pistol")))
	var p = src.get("primary")
	if p is String and String(p) in WeaponData.PRIMARIES:
		out.primary = p
	var s = src.get("secondary")
	if s is String and String(s) in WeaponData.SIDEARMS:
		out.secondary = s
	out.primary_config = AttachmentCatalog.clean(out.primary, src.get("primary_config", {})).config
	out.secondary_config = AttachmentCatalog.clean(out.secondary, src.get("secondary_config", {})).config
	var g = src.get("grenade", "frag")
	out.grenade = g if g is String and String(g) in GRENADES else "frag"
	var tac = src.get("tactical", "")
	out.tactical = tac if tac is String and String(tac) in TACTICAL else ""
	return out


## The profile's loadouts made safe: every starter class present (in order), at most
## MAX_CUSTOM custom ones with unique ids, an active one that exists.
static func sanitize(data) -> Dictionary:
	var d: Dictionary = data if data is Dictionary else {}
	var given := {}
	var custom := []
	var items = d.get("items", [])
	if items is Array:
		for l in items:
			if not l is Dictionary or not l.get("id") is String:
				continue
			var id := String(l.id)
			if not _template(id).is_empty():
				given[id] = l
			elif custom.size() < MAX_CUSTOM and id.begins_with("c-") and id.length() <= 24 \
					and not custom.any(func(c: Dictionary) -> bool: return c.id == id):
				custom.append(sanitize_one(l, "custom", id))
	var out := []
	for t in DEFAULTS:
		out.append(sanitize_one(given.get(String(t.id), {}), "default", String(t.id)))
	out.append_array(custom)
	var active = d.get("active", DEFAULT_ACTIVE)
	if not (active is String and out.any(func(l: Dictionary) -> bool: return l.id == active)):
		active = DEFAULT_ACTIVE
	return {"active": active, "items": out}


# --- Reading -------------------------------------------------------------------------------

static func find(data: Dictionary, id: String) -> Dictionary:
	for l in data.get("items", []):
		if String(l.id) == id:
			return l
	return {}


static func active(data: Dictionary) -> Dictionary:
	var l := find(data, String(data.get("active", DEFAULT_ACTIVE)))
	return l if not l.is_empty() else find(data, DEFAULT_ACTIVE)


static func custom_count(data: Dictionary) -> int:
	return data.get("items", []).filter(func(l: Dictionary) -> bool: return l.kind == "custom").size()


static func weapon_of(l: Dictionary, slot: String) -> String:
	return String(l.get(slot, "rifle" if slot == "primary" else "pistol"))


static func config_of(l: Dictionary, slot: String) -> Dictionary:
	return l.get(slot + "_config", {})


## What the loadout actually gives at this level and mastery: a locked weapon becomes the
## starter (AR-7, P9) with factory parts, locked parts the defaults. Returns {primary,
## secondary, primary_config, secondary_config, grenade, tactical, locked: [what was
## swapped]}.
static func usable(l: Dictionary, level: int, mastery: Dictionary, earned = {}) -> Dictionary:
	var out := l.duplicate(true)
	var locked := []
	for slot in SLOTS:
		var w := weapon_of(l, slot)
		if not Unlocks.weapon_unlocked(w, level):
			locked.append(w)
			out[slot] = "rifle" if slot == "primary" else "pistol"
			out[slot + "_config"] = {}
			continue
		var f := Unlocks.filter_config(w, config_of(l, slot), level, mastery, earned)
		out[slot + "_config"] = f.config
		locked.append_array(f.locked)
	out.locked = locked
	return out


## {weapon id: configuration} of a usable loadout (for the attachment manager and LAN).
static func configs(u: Dictionary) -> Dictionary:
	var out := {}
	for slot in SLOTS:
		var c: Dictionary = u.get(slot + "_config", {})
		if not c.is_empty():
			out[weapon_of(u, slot)] = c
	return out


# --- Editing (each returns "" when done, else why not) ------------------------------------

static func _new_id(data: Dictionary) -> String:
	var id := ""
	while id == "" or not find(data, id).is_empty():
		id = "c-" + Crypto.new().generate_random_bytes(4).hex_encode()
	return id


## A new custom loadout (from the active one, or the given template). Returns its id
## in "id", or "error".
static func create(data: Dictionary, name := "", from_id := "") -> Dictionary:
	if custom_count(data) >= MAX_CUSTOM:
		return {"error": "You can have %d custom loadouts. Delete one first." % MAX_CUSTOM}
	var src := find(data, from_id) if from_id != "" else active(data)
	var id := _new_id(data)
	var l := src.duplicate(true)
	l.id = id
	l.kind = "custom"
	l.name = clean_name(name, "Custom %d" % (custom_count(data) + 1))
	(data.items as Array).append(l)
	return {"id": id}


static func duplicate_loadout(data: Dictionary, id: String) -> Dictionary:
	var src := find(data, id)
	if src.is_empty():
		return {"error": "No such loadout."}
	return create(data, String(src.name).left(NAME_MAX - 5) + " copy", id)


static func rename(data: Dictionary, id: String, name: String) -> String:
	var l := find(data, id)
	if l.is_empty():
		return "No such loadout."
	l.name = clean_name(name, String(l.name))
	return ""


static func delete(data: Dictionary, id: String) -> String:
	var l := find(data, id)
	if l.is_empty():
		return "No such loadout."
	if l.kind != "custom":
		return "Starter classes can't be deleted (reset them instead)."
	(data.items as Array).erase(l)
	if String(data.active) == id:
		data.active = DEFAULT_ACTIVE
	return ""


static func set_active(data: Dictionary, id: String) -> String:
	if find(data, id).is_empty():
		return "No such loadout."
	data.active = id
	return ""


## A starter class back to its template; a custom loadout keeps its weapons and name,
## with factory parts and finishes.
static func reset(data: Dictionary, id: String) -> String:
	var l := find(data, id)
	if l.is_empty():
		return "No such loadout."
	if l.kind == "default":
		var t := _template(id)
		l.merge(make(id, String(t.name), "default", String(t.primary), String(t.secondary)), true)
	else:
		l.primary_config = {}
		l.secondary_config = {}
		l.grenade = "frag"
		l.tactical = ""
	return ""


## Puts weapon `weapon_id` in `slot`: it must belong there and be unlocked. Its parts
## start from the factory configuration.
static func set_weapon(data: Dictionary, id: String, slot: String, weapon_id: String, level: int) -> String:
	var l := find(data, id)
	if l.is_empty() or slot not in SLOTS:
		return "No such loadout or slot."
	var allowed: Array = WeaponData.PRIMARIES if slot == "primary" else WeaponData.SIDEARMS
	if weapon_id not in allowed:
		return "That weapon doesn't go in the %s slot." % slot
	if not Unlocks.weapon_unlocked(weapon_id, level):
		return "Locked: unlocks at level %d." % Unlocks.weapon_level(weapon_id)
	if weapon_of(l, slot) != weapon_id:
		l[slot] = weapon_id
		l[slot + "_config"] = {}
	return ""


## Fits attachment `att` on the weapon in `slot`, replacing what was in its category
## (one per slot). Refused if it doesn't fit or isn't unlocked.
static func set_attachment(data: Dictionary, id: String, slot: String, att: String, level: int, mastery: Dictionary) -> String:
	var l := find(data, id)
	if l.is_empty() or slot not in SLOTS:
		return "No such loadout or slot."
	var w := weapon_of(l, slot)
	var def = AttachmentCatalog.get_def(att)
	if def == null or not AttachmentCatalog.compatible(w, att):
		return "That doesn't fit the %s." % String(WeaponData.WEAPONS[w].name)
	if not Unlocks.attachment_unlocked(att, w, level, mastery):
		return "Locked: %s." % Unlocks.describe(att, w)
	var c: Dictionary = config_of(l, slot).duplicate()
	if AttachmentCatalog.default_id(w, def.category) == att:
		c.erase(def.category)
	else:
		c[def.category] = att
	l[slot + "_config"] = AttachmentCatalog.clean(w, c).config
	return ""


## Takes the part in `category` off (the default shows again).
static func clear_attachment(data: Dictionary, id: String, slot: String, category: String) -> String:
	var l := find(data, id)
	if l.is_empty() or slot not in SLOTS:
		return "No such loadout or slot."
	var c: Dictionary = config_of(l, slot).duplicate()
	c.erase(category)
	l[slot + "_config"] = c
	return ""


static func set_finish(data: Dictionary, id: String, slot: String, finish: String, level: int, mastery: Dictionary, earned = {}) -> String:
	var l := find(data, id)
	if l.is_empty() or slot not in SLOTS:
		return "No such loadout or slot."
	var w := weapon_of(l, slot)
	if not WeaponFinishes.has(finish):
		return "No such finish."
	if not Unlocks.finish_unlocked(finish, w, level, mastery, earned):
		return "Locked: %s." % Unlocks.describe_finish(finish)
	var c: Dictionary = config_of(l, slot).duplicate()
	if finish == WeaponFinishes.DEFAULT:
		c.erase(WeaponFinishes.KEY)
	else:
		c[WeaponFinishes.KEY] = finish
	l[slot + "_config"] = c
	return ""


## Phase 19 and earlier saves: one loadout from the weapons the player chose and the
## attachments they saved for them (profile version 4 to 5).
static func from_legacy(primary: String, secondary: String, attachments: Dictionary) -> Dictionary:
	var data := defaults()
	var l := sanitize_one({"name": "My loadout", "primary": primary, "secondary": secondary,
			"primary_config": attachments.get(primary, {}), "secondary_config": attachments.get(secondary, {})}, "custom", "c-legacy01")
	(data.items as Array).append(l)
	data.active = l.id
	return data
