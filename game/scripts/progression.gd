## XP, levels, ranks, unlocks and weapon mastery, from data/progression.json (the only
## place to change them). Ranks group the levels: each starts at a level, so there is
## one XP curve. Attachment unlocks: unlocks.gd. Phase 19: 50 levels, XP for assists
## and objectives, weapon mastery (20 levels per weapon).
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


## Every level: [{level, required (XP from the previous level), cumulative, rewards
## (unlock ids reached at that level)}].
static func level_table() -> Array:
	var table := levels()
	var out := []
	for i in table.size():
		var lv := i + 1
		out.append({"level": lv, "required": int(table[i]) - (int(table[i - 1]) if i > 0 else 0), "cumulative": int(table[i]),
				"rewards": unlocks().filter(func(u: Dictionary) -> bool: return int(u.level) == lv).map(func(u: Dictionary) -> String: return u.id)})
	return out


static func max_level() -> int:
	return levels().size()


## XP for one completed match, item by item: {completion, kills, headshots, assists,
## objectives, result, multiplier (bot difficulty), total}. `m`: {difficulty, result
## ("win"/"draw"/"loss"), kills, headshots, assists, objectives}. Counts are clamped to
## the rules' limits; an unknown result or difficulty counts as a loss on Normal. Never
## negative.
static func xp_breakdown(m: Dictionary) -> Dictionary:
	var x: Dictionary = rules().xp
	var lim: Dictionary = rules().limits
	var k := clampi(int(m.get("kills", 0)), 0, int(lim.max_kills))
	var h := clampi(int(m.get("headshots", 0)), 0, mini(k, int(lim.max_headshots)))
	var a := clampi(int(m.get("assists", 0)), 0, int(lim.get("max_assists", 0)))
	var o := clampi(int(m.get("objectives", 0)), 0, int(lim.get("max_objectives", 0)))
	var result_xp := maxi(int(x.result.get(String(m.get("result", "loss")), x.result.loss)), 0)
	var mult := maxf(float(x.difficulty_mult.get(String(m.get("difficulty", "normal")), 1.0)), 0.0)
	var parts := {"completion": int(x.get("completion", 0)), "kills": k * int(x.kill), "headshots": h * int(x.headshot),
			"assists": a * int(x.get("assist", 0)), "objectives": o * int(x.get("objective", 0)), "result": result_xp}
	var base: int = parts.completion + parts.kills + parts.headshots + parts.assists + parts.objectives + parts.result
	parts.multiplier = mult
	parts.total = maxi(int(round(base * mult)), 0)
	return parts


# --- Weapon mastery (Phase 19) ------------------------------------------------------------

static func mastery_levels() -> Array:
	return rules().weapon_mastery.levels


static func max_mastery() -> int:
	return mastery_levels().size()


static func weapon_max_xp() -> int:
	return int(mastery_levels()[-1])


static func weapon_level_for_xp(wxp: int) -> int:
	var level := 1
	var table := mastery_levels()
	for i in table.size():
		if wxp >= int(table[i]):
			level = i + 1
	return level


## {level, level_xp, next_level_xp (-1 at the top), progress 0..1} for weapon XP `wxp`.
static func weapon_level_progress(wxp: int) -> Dictionary:
	var level := weapon_level_for_xp(wxp)
	var table := mastery_levels()
	var start := int(table[level - 1])
	var next := int(table[level]) if level < table.size() else -1
	return {"level": level, "level_xp": start, "next_level_xp": next,
			"progress": 1.0 if next < 0 else clampf(float(wxp - start) / float(next - start), 0.0, 1.0)}


## One weapon's XP from one match: `w` {kills, headshots, assists, objectives, used},
## times the bot difficulty. Counts are clamped; never negative.
static func weapon_xp(w: Dictionary, difficulty: String) -> int:
	var x: Dictionary = rules().weapon_mastery.xp
	var lim: Dictionary = rules().limits
	var k := clampi(int(w.get("kills", 0)), 0, int(lim.max_kills))
	var h := clampi(int(w.get("headshots", 0)), 0, k)
	var a := clampi(int(w.get("assists", 0)), 0, int(lim.get("max_assists", 0)))
	var o := clampi(int(w.get("objectives", 0)), 0, int(lim.get("max_objectives", 0)))
	var base := k * int(x.kill) + h * int(x.headshot) + a * int(x.assist) + o * int(x.objective) + (int(x.used) if bool(w.get("used", false)) else 0)
	var mult := maxf(float(rules().xp.difficulty_mult.get(difficulty, 1.0)), 0.0)
	return maxi(int(round(base * mult)), 0)


static func xp_for_match(m: Dictionary) -> int:
	return int(xp_breakdown(m).total)


## XP totals saved before Phase 7 (profile version 2) are multiplied by this once, to
## stay at the same level on the scaled thresholds.
static func v3_xp_scale() -> int:
	return int(rules().get("migration", {}).get("v3_xp_scale", 1))


## A total saved before Phase 19 (profile version 3, on the old 20-level table) on the
## new table: the same level and the same fraction of the way to the next one. XP past
## the old top level (it went up to twice its threshold) counts as progress towards
## level 21, never a whole level: nobody gains a level from the conversion.
static func migrate_v4_xp(old_xp: int) -> int:
	var old: Array = rules().get("migration", {}).get("v4_old_levels", [])
	if old.is_empty():
		return maxi(old_xp, 0)
	old_xp = maxi(old_xp, 0)
	var lv := 1
	for i in old.size():
		if old_xp >= int(old[i]):
			lv = i + 1
	var table := levels()
	var start_new := int(table[lv - 1])
	if lv < old.size():
		var span_old := float(int(old[lv]) - int(old[lv - 1]))
		var frac := float(old_xp - int(old[lv - 1])) / span_old
		return start_new + int(floor(frac * float(int(table[lv]) - start_new)))
	# Past the old top: towards the next level, as a share of the old top's range
	# (threshold to twice the threshold), stopping just short of it.
	var extra := float(old_xp - int(old[-1])) / float(int(old[-1]))
	var step := float(int(table[lv]) - start_new) if lv < table.size() else 0.0
	return start_new + int(floor(clampf(extra, 0.0, 0.99) * step))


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


## Unlock ids reached between two levels (both included in `to`, not in `from`).
static func unlocks_between(from_level: int, to_level: int) -> Array:
	return unlocks().filter(func(u: Dictionary) -> bool: return int(u.level) > from_level and int(u.level) <= to_level)


## The unlock entry for `item` of `kind`, or {}.
static func unlock_entry(kind: String, item: String) -> Dictionary:
	for u in unlocks():
		if u.kind == kind and u.item == item:
			return u
	return {}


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
