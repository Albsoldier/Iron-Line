## XP, levels, ranks and unlocks, from data/progression.json (the only place to change
## them). Ranks group the levels: each starts at a level, so there is one XP curve.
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


## XP for one completed match, item by item: {completion, kills, headshots, result,
## multiplier (bot difficulty), total}. `m`: {difficulty, result ("win"/"draw"/"loss"),
## kills, headshots}. Counts are clamped to the rules' limits; an unknown result or
## difficulty counts as a loss on Normal.
static func xp_breakdown(m: Dictionary) -> Dictionary:
	var x: Dictionary = rules().xp
	var lim: Dictionary = rules().limits
	var k := clampi(int(m.get("kills", 0)), 0, int(lim.max_kills))
	var h := clampi(int(m.get("headshots", 0)), 0, mini(k, int(lim.max_headshots)))
	var result_xp := int(x.result.get(String(m.get("result", "loss")), x.result.loss))
	var mult := float(x.difficulty_mult.get(String(m.get("difficulty", "normal")), 1.0))
	var parts := {"completion": int(x.get("completion", 0)), "kills": k * int(x.kill), "headshots": h * int(x.headshot),
			"result": result_xp}
	var base: int = parts.completion + parts.kills + parts.headshots + parts.result
	parts.multiplier = mult
	parts.total = int(round(base * mult))
	return parts


static func xp_for_match(m: Dictionary) -> int:
	return int(xp_breakdown(m).total)


## XP totals saved before Phase 7 (profile version 2) are multiplied by this once, to
## stay at the same level on the scaled thresholds.
static func v3_xp_scale() -> int:
	return int(rules().get("migration", {}).get("v3_xp_scale", 1))


static func ranks() -> Array:
	return rules().ranks


## The XP a rank starts at: its first level's threshold.
static func rank_xp(index: int) -> int:
	return int(levels()[int(ranks()[index].level) - 1])


static func rank_index_for_xp(xp: int) -> int:
	var index := 0
	for i in ranks().size():
		if xp >= rank_xp(i):
			index = i
	return index


## {index, name, xp_start, next_name ("" at the top), next_xp (-1 at the top),
## progress 0..1 towards the next rank} for a total of `xp`.
static func rank_info(xp: int) -> Dictionary:
	var i := rank_index_for_xp(xp)
	var start := rank_xp(i)
	var top := i >= ranks().size() - 1
	var next := -1 if top else rank_xp(i + 1)
	return {"index": i, "name": String(ranks()[i].name), "xp_start": start,
			"next_name": "" if top else String(ranks()[i + 1].name), "next_xp": next,
			"progress": 1.0 if top else clampf(float(xp - start) / float(next - start), 0.0, 1.0)}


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
