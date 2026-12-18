## XP, levels and unlocks, from data/progression.json: the same file the server reads
## (server/src/progression.js), so the game and the server always agree.
## Static: use it through `const Progression := preload("res://scripts/progression.gd")`.
extends RefCounted

const PATH := "res://data/progression.json"

static var _rules := {}


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _rules


static func levels() -> Array:
	return rules().levels


static func level_for_xp(xp: int) -> int:
	var level := 1
	var table := levels()
	for i in table.size():
		if xp >= int(table[i]):
			level = i + 1
	return level


static func max_xp() -> int:
	return int(levels()[-1]) * 2


## {level_xp, next_level_xp (-1 at the top), progress 0..1} for a total of `xp`.
static func level_progress(xp: int) -> Dictionary:
	var level := level_for_xp(xp)
	var table := levels()
	var start := int(table[level - 1])
	var next := int(table[level]) if level < table.size() else -1
	var progress := 1.0 if next < 0 else clampf(float(xp - start) / float(next - start), 0.0, 1.0)
	return {"level": level, "level_xp": start, "next_level_xp": next, "progress": progress}


## XP for one match: {mode, difficulty, result ("win"/"draw"/"loss"), kills, deaths, headshots}.
static func xp_for_match(m: Dictionary) -> int:
	var x: Dictionary = rules().xp
	var base := int(m.kills) * int(x.kill) + int(m.headshots) * int(x.headshot) + int(x.result[m.result])
	return int(round(base * float(x.difficulty_mult[m.difficulty])))


static func unlocks() -> Array:
	return rules().unlocks


static func unlocks_for_level(level: int) -> Array:
	return unlocks().filter(func(u: Dictionary) -> bool: return int(u.level) <= level).map(func(u: Dictionary) -> String: return u.id)


## The level that unlocks `item` of `kind` ("weapon" or "camo"); 1 if it isn't locked.
static func unlock_level(kind: String, item: String) -> int:
	for u in unlocks():
		if u.kind == kind and u.item == item:
			return int(u.level)
	return 1


static func unlock_name(id: String) -> String:
	for u in unlocks():
		if u.id == id:
			return String(u.name)
	return id
