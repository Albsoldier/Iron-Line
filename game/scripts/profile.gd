## The player's progress: XP and match statistics. Kept on this device in
## user://profile.json (Windows: %APPDATA%\IronLine; browser: IndexedDB), so it works
## offline. When signed in, the server's copy is the real one and this is its cache.
extends RefCounted

const Progression := preload("res://scripts/progression.gd")

const PATH := "user://profile.json"
const FIELDS := ["xp", "matches", "wins", "draws", "losses", "kills", "deaths", "headshots"]

## Tests point this at their own file.
static var file := PATH

var xp := 0
var matches := 0
var wins := 0
var draws := 0
var losses := 0
var kills := 0
var deaths := 0
var headshots := 0
## Matches played while signed in but unable to reach the server: sent later.
var pending: Array = []


func level() -> int:
	return Progression.level_for_xp(xp)


func unlocks() -> Array:
	return Progression.unlocks_for_level(level())


func has_unlock(kind: String, item: String) -> bool:
	return level() >= Progression.unlock_level(kind, item)


func has_progress() -> bool:
	return xp > 0 or matches > 0


func to_dict() -> Dictionary:
	var d := {}
	for f in FIELDS:
		d[f] = get(f)
	return d


## Takes totals from a dictionary (this file, or the server's profile).
func set_from(d: Dictionary) -> void:
	for f in FIELDS:
		if d.has(f):
			set(f, maxi(int(d[f]), 0))
	xp = mini(xp, Progression.max_xp())


## Applies a finished match here (offline, or as the cache when the server is unreachable).
## Returns {xp_gained, level_up, new_unlocks}.
func apply_match(m: Dictionary) -> Dictionary:
	var before := unlocks()
	var old_level := level()
	var gained := Progression.xp_for_match(m)
	xp = mini(xp + gained, Progression.max_xp())
	matches += 1
	match String(m.result):
		"win":
			wins += 1
		"draw":
			draws += 1
		_:
			losses += 1
	kills += int(m.kills)
	deaths += int(m.deaths)
	headshots += int(m.headshots)
	var fresh := unlocks().filter(func(u: String) -> bool: return u not in before)
	return {"xp_gained": gained, "level_up": level() > old_level, "new_unlocks": fresh}


func save() -> void:
	var d := to_dict()
	d.pending = pending
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d))


static func load_profile():
	var p = load("res://scripts/profile.gd").new()
	if FileAccess.file_exists(file):
		var data = JSON.parse_string(FileAccess.get_file_as_string(file))
		if data is Dictionary:
			p.set_from(data)
			if data.get("pending") is Array:
				p.pending = (data.pending as Array).filter(func(m) -> bool: return m is Dictionary)
	return p
