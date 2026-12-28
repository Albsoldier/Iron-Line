## The challenge manager (Phase 21): weapon challenges and mastery tiers, combat, match
## and general challenges, and career achievements, all defined in
## data/challenges.json (the only place to change them).
##
## How it works:
## - Every challenge is a counter compared with a target. Counters come from completed
##   matches, as the authority counted them (single player: this computer's match; LAN:
##   the host's figures), through record_match(), once per match (profile.gd
##   apply_match refuses a match twice). Nothing here runs per frame or reads the world.
## - Most counters are the profile's own totals (kills, wins, each weapon's kills...):
##   one source of truth, so older profiles start with their progress. The few that only
##   challenges need (streaks, multi-eliminations, flawless matches, hard wins, the
##   weapon categories, loadouts, maps and modes used) live in profile.challenges.
## - evaluate() completes what has reached its target and gives its reward once: XP,
##   weapon XP, titles, medals; mastery finishes are unlocked by the completed tier
##   itself (weapon_finishes.json "challenge"). A completed id is never completed again.
## - preview() says what a match in progress would complete, for the HUD's notices; it
##   changes nothing.
## Static: const Challenges := preload("res://scripts/challenges.gd")
extends RefCounted

const Progression := preload("res://scripts/progression.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")

const PATH := "res://data/challenges.json"
const SCHEMA := 1
## Counters kept only for challenges (the others are the profile's totals).
const STATS := ["multi_kills", "best_streak", "flawless", "hard_wins", "nightmare_wins"]
## Sets of things used, kept as lists of ids (their size is the counter).
const SETS := ["categories", "loadouts", "maps", "modes"]
## Counters read from the profile's own totals.
const PROFILE_STATS := ["kills", "headshots", "matches", "wins", "assists", "objectives", "lan_matches", "deaths"]
## Per-weapon counters read from profile.weapons (best_streak is kept here).
const WEAPON_PROFILE_STATS := ["kills", "headshots", "matches", "assists", "objectives"]
## Two eliminations this close together (seconds) are a multi-elimination.
const MULTI_WINDOW := 4.0
## A flawless match: no deaths and at least this many eliminations.
const FLAWLESS_KILLS := 5
## Sizes kept in the save, against damaged or hostile files.
const SET_MAX := 64
const TITLES_MAX := 64
const COMPLETED_MAX := 2048
const CATEGORIES := ["assault", "smg", "shotgun", "sniper", "pistol", "lmg", "dmr"]

static var _data := {}
static var _defs: Array = []
static var _by_id := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _data


static func tiers() -> Array:
	return data().tiers


static func tier_index(id: String) -> int:
	for i in tiers().size():
		if String(tiers()[i].id) == id:
			return i
	return -1


## Every weapon with challenges: the selectable ones (primaries and sidearms).
static func weapons() -> Array:
	return WeaponData.PRIMARIES + WeaponData.SIDEARMS


static func weapon_name(w: String) -> String:
	return String(WeaponData.WEAPONS.get(w, {}).get("name", w))


# --- Definitions ---------------------------------------------------------------------------

## Every challenge and achievement, built once from the data: [{id, kind ("line",
## "tier", "challenge", "achievement"), category ("weapon", "mastery", "combat", "match",
## "general", "career"), name, description, stat, weapon, tier (index, -1 if none),
## line, target, difficulty, reward {xp, weapon_xp, finish, title, medal}}].
static func definitions() -> Array:
	if not _defs.is_empty():
		return _defs
	var d := data()
	var lines: Array = d.weapon_lines
	var tier_list: Array = d.tiers
	for w in weapons():
		var wname := weapon_name(w)
		var cat := String(WeaponData.WEAPONS[w].get("category", ""))
		for t in tier_list.size():
			for line in lines:
				var target := int(line.targets[t])
				_add({"id": "w:%s:%s:%s" % [w, line.id, tier_list[t].id], "kind": "line", "category": "weapon",
						"name": "%s %s" % [String(tier_list[t].name), String(line.name)], "weapon": w, "weapon_category": cat,
						"description": String(line.verb) % [target, wname], "stat": String(line.stat), "line": String(line.id),
						"tier": t, "target": target, "difficulty": _tier_difficulty(t),
						"reward": {"xp": int(line.xp[t]), "weapon_xp": int(line.weapon_xp[t])}})
			_add({"id": tier_id(w, String(tier_list[t].id)), "kind": "tier", "category": "mastery",
					"name": "%s %s" % [wname, String(tier_list[t].name)], "weapon": w, "weapon_category": cat,
					"description": "Complete every %s challenge of the %s" % [String(tier_list[t].name), wname],
					"stat": "", "line": "", "tier": t, "target": lines.size(), "difficulty": _tier_difficulty(t),
					"reward": {"xp": int(d.tier_xp[t]), "finish": String(tier_list[t].finish), "badge": String(tier_list[t].id)}})
	for c in d.challenges:
		_add({"id": "c:" + String(c.id), "kind": "challenge", "category": String(c.category), "name": String(c.name),
				"description": String(c.description), "stat": String(c.stat), "weapon": "", "weapon_category": "", "line": "", "tier": -1,
				"target": _target(c.target), "difficulty": String(c.get("difficulty", "intermediate")), "reward": _reward(c.get("reward", {}))})
	for a in d.achievements:
		_add({"id": "a:" + String(a.id), "kind": "achievement", "category": "career", "name": String(a.name),
				"description": String(a.description), "stat": String(a.stat), "weapon": "", "weapon_category": "", "line": "", "tier": -1,
				"target": _target(a.target), "difficulty": "long", "reward": _reward(a.get("reward", {}))})
	return _defs


static func _add(def: Dictionary) -> void:
	_defs.append(def)
	_by_id[def.id] = def


static func _target(t) -> int:
	if t is String and t == "all":
		return weapons().size()
	return maxi(int(t), 1)


static func _reward(r: Dictionary) -> Dictionary:
	var out := {}
	for k in ["xp", "weapon_xp"]:
		if r.has(k):
			out[k] = maxi(int(r[k]), 0)
	for k in ["finish", "title", "medal", "badge"]:
		if r.has(k):
			out[k] = String(r[k])
	return out


static func _tier_difficulty(t: int) -> String:
	return ["easy", "intermediate", "intermediate", "advanced", "long"][clampi(t, 0, 4)]


static func get_def(id: String) -> Dictionary:
	definitions()
	return _by_id.get(id, {})


static func tier_id(weapon: String, tier: String) -> String:
	return "tier:%s:%s" % [weapon, tier]


static func count(kind := "") -> int:
	return definitions().filter(func(d: Dictionary) -> bool: return kind == "" or d.kind == kind).size()


# --- State ---------------------------------------------------------------------------------

## A new, empty challenge state (profile.challenges).
static func new_state() -> Dictionary:
	var stats := {}
	for s in STATS:
		stats[s] = 0
	var sets := {}
	for s in SETS:
		sets[s] = []
	return {"schema": SCHEMA, "stats": stats, "sets": sets, "weapons": {}, "completed": {}, "titles": [], "title": "", "medals": []}


## A state from a file, made safe: unknown or damaged entries dropped, numbers in range,
## sizes limited. Completed ids this version doesn't know are kept (a newer version's).
static func sanitize(s) -> Dictionary:
	var out := new_state()
	if not s is Dictionary:
		return out
	var st = s.get("stats", {})
	if st is Dictionary:
		for k in STATS:
			out.stats[k] = _count(st.get(k, 0))
	var sets = s.get("sets", {})
	if sets is Dictionary:
		for k in SETS:
			var v = sets.get(k, [])
			if v is Array:
				var seen := []
				for i in v:
					if i is String and String(i).length() <= 32 and i not in seen and seen.size() < SET_MAX:
						seen.append(i)
				out.sets[k] = seen
	var ws = s.get("weapons", {})
	if ws is Dictionary:
		for w in ws:
			if w is String and WeaponData.WEAPONS.has(w) and ws[w] is Dictionary:
				out.weapons[w] = {"best_streak": _count(ws[w].get("best_streak", 0))}
	var done = s.get("completed", {})
	if done is Dictionary:
		for id in done:
			if out.completed.size() >= COMPLETED_MAX:
				break
			if id is String and String(id).length() <= 64:
				var e = done[id]
				out.completed[id] = {"at": _count(e.get("at", 0)) if e is Dictionary else 0, "claimed": true,
						"retro": bool(e.get("retro", false)) if e is Dictionary else false}
	for k in ["titles", "medals"]:
		var v = s.get(k, [])
		if v is Array:
			for i in v:
				if i is String and String(i).length() <= 32 and i not in out[k] and out[k].size() < TITLES_MAX:
					out[k].append(i)
	var t = s.get("title", "")
	out.title = String(t) if t is String and String(t) in out.titles else ""
	return out


static func _count(v) -> int:
	return clampi(int(v), 0, 1_000_000) if (v is int or v is float) else 0


static func is_done(profile, id: String) -> bool:
	return profile.challenges.get("completed", {}).has(id)


## Completed challenge ids (for unlocks: mastery finishes).
static func earned(profile) -> Dictionary:
	return profile.challenges.get("completed", {})


# --- Counters ------------------------------------------------------------------------------

## A counter's value for `def` (its weapon, for weapon lines), plus `overlay`: a match in
## progress (preview) as {kills, headshots, assists, objectives, multi_kills,
## best_streak, weapons: {id: {kills, headshots, best_streak}}, categories: [], loadout}.
static func value(profile, def: Dictionary, overlay := {}) -> int:
	var stat := String(def.stat)
	var st: Dictionary = profile.challenges
	if def.kind == "tier":
		return _tier_lines_done(profile, String(def.weapon), int(def.tier), overlay)
	if stat.begins_with("w."):
		var f := stat.substr(2)
		var w := String(def.weapon)
		var ov: Dictionary = overlay.get("weapons", {}).get(w, {}) if overlay.get("weapons", {}) is Dictionary else {}
		if f == "best_streak":
			return maxi(int(st.weapons.get(w, {}).get("best_streak", 0)), int(ov.get("best_streak", 0)))
		return int(profile.weapons.get(w, {}).get(f, 0)) + int(ov.get(f, 0))
	if stat.begins_with("d."):
		match stat:
			"d.level":
				return profile.level()
			"d.weapons_unlocked":
				return Unlocks.unlocked_weapons(profile.level()).size()
			"d.weapons_mastered":
				var n := 0
				for w in profile.weapons:
					if profile.weapon_level(String(w)) >= Progression.max_mastery():
						n += 1
				return n
			"d.best_tier":
				var best := 0
				for w in weapons():
					for t in range(tiers().size() - 1, -1, -1):
						if st.completed.has(tier_id(w, String(tiers()[t].id))):
							best = maxi(best, t + 1)
							break
				return best
		return 0
	if stat in SETS:
		var have: Array = st.sets.get(stat, [])
		var n := have.size()
		var extra := []
		if stat == "categories":
			extra = overlay.get("categories", [])
		elif stat == "loadouts" and int(overlay.get("kills", 0)) > 0 and String(overlay.get("loadout", "")) != "":
			extra = [String(overlay.loadout)]
		for e in extra:
			if e not in have:
				n += 1
		return n
	if stat == "best_streak":
		return maxi(int(st.stats.get("best_streak", 0)), int(overlay.get("best_streak", 0)))
	if stat in STATS:
		return int(st.stats.get(stat, 0)) + int(overlay.get(stat, 0))
	if stat in PROFILE_STATS:
		return int(profile.get(stat)) + int(overlay.get(stat, 0))
	return 0


static func _tier_lines_done(profile, w: String, t: int, overlay := {}) -> int:
	var n := 0
	for line in data().weapon_lines:
		var id := "w:%s:%s:%s" % [w, line.id, tiers()[t].id]
		if profile.challenges.completed.has(id):
			n += 1
		elif not overlay.is_empty() and value(profile, get_def(id), overlay) >= int(get_def(id).target):
			n += 1
	return n


## {value, target, fraction 0..1, done} for `def`.
static func progress(profile, def: Dictionary) -> Dictionary:
	var done := is_done(profile, String(def.id))
	var v := value(profile, def)
	var t := int(def.target)
	if done:
		v = maxi(v, t)
	return {"value": mini(v, t), "target": t, "fraction": clampf(float(v) / float(t), 0.0, 1.0), "done": done}


## The match's own counts as checked counters: a clamped copy of what the authority
## reported (single player: skirmish.gd report_for; LAN: the host's row). Nothing here
## trusts more than the profile already does: values are kept in range and consistent
## (no more headshots or streak than eliminations).
static func match_counts(report: Dictionary) -> Dictionary:
	var lim: Dictionary = Progression.rules().limits
	var kills := clampi(_count(report.get("kills", 0)), 0, int(lim.max_kills))
	var out := {"kills": kills, "headshots": clampi(_count(report.get("headshots", 0)), 0, kills),
			"deaths": clampi(_count(report.get("deaths", 0)), 0, int(lim.max_deaths)),
			"assists": clampi(_count(report.get("assists", 0)), 0, int(lim.get("max_assists", 0))),
			"objectives": clampi(_count(report.get("objectives", 0)), 0, int(lim.get("max_objectives", 0))),
			"multi_kills": clampi(_count(report.get("multi_kills", 0)), 0, kills / 2),
			"best_streak": clampi(_count(report.get("best_streak", 0)), 0, kills),
			"weapons": {}, "categories": []}
	var ws = report.get("weapons", {})
	if ws is Dictionary:
		for w in ws:
			if not (w is String and WeaponData.WEAPONS.has(w) and ws[w] is Dictionary):
				continue
			var k := clampi(_count(ws[w].get("kills", 0)), 0, kills)
			out.weapons[w] = {"kills": k, "headshots": clampi(_count(ws[w].get("headshots", 0)), 0, k),
					"best_streak": clampi(_count(ws[w].get("best_streak", 0)), 0, k)}
			var cat := String(WeaponData.WEAPONS[w].get("category", ""))
			if k > 0 and cat in CATEGORIES and cat not in out.categories:
				out.categories.append(cat)
	var lo = report.get("loadout", "")
	out.loadout = String(lo) if lo is String and String(lo).length() <= 32 else ""
	return out


## Adds one completed match's counts to the challenge counters (profile.apply_match calls
## this once per match, after the profile's own totals). `report`: the match as recorded
## (profile.gd apply_match's `m`).
static func record_match(profile, report: Dictionary) -> void:
	var st: Dictionary = profile.challenges
	var c := match_counts(report)
	st.stats.multi_kills = int(st.stats.multi_kills) + int(c.multi_kills)
	st.stats.best_streak = maxi(int(st.stats.best_streak), int(c.best_streak))
	if int(c.deaths) == 0 and int(c.kills) >= FLAWLESS_KILLS:
		st.stats.flawless = int(st.stats.flawless) + 1
	var won := String(report.get("result", "")) == "win"
	var diff := String(report.get("difficulty", "normal"))
	var level := BotSkill.normalize(diff) if BotSkill.is_level(diff) else ""
	if won and level in ["hardened", "veteran", "elite"]:
		st.stats.hard_wins = int(st.stats.hard_wins) + 1
	if won and level == "elite":
		st.stats.nightmare_wins = int(st.stats.nightmare_wins) + 1
	for w in c.weapons:
		var e: Dictionary = st.weapons.get(w, {"best_streak": 0})
		e.best_streak = maxi(int(e.best_streak), int(c.weapons[w].best_streak))
		st.weapons[w] = e
	_add_to_set(st, "categories", c.categories)
	if int(c.kills) > 0 and String(c.loadout) != "":
		_add_to_set(st, "loadouts", [c.loadout])
	var map := String(report.get("map", ""))
	if MapCatalog.has(map):
		_add_to_set(st, "maps", [map])
	var mode := String(report.get("mode", ""))
	if MatchSettings.MODE_LABELS.has(mode):
		_add_to_set(st, "modes", [mode])


static func _add_to_set(st: Dictionary, key: String, items: Array) -> void:
	var have: Array = st.sets[key]
	for i in items:
		if i not in have and have.size() < SET_MAX:
			have.append(i)


# --- Completing and rewarding --------------------------------------------------------------

## Completes every challenge that has reached its target and gives its reward, once.
## Rewards can complete more (XP: a level achievement; weapon XP: a mastery one), so it
## goes round until nothing changes. `grant_xp` false (a profile converted from an older
## version: its past was already rewarded with XP) marks them done and gives titles,
## medals and finishes, but no XP. Returns what completed: [{id, kind, category, name,
## description, weapon, tier, reward, reward_text}], in order.
static func evaluate(profile, grant_xp := true) -> Array:
	var st: Dictionary = profile.challenges
	var out := []
	var now := int(Time.get_unix_time_from_system())
	for _pass in 4:
		var fresh := []
		# Lines first, so a tier sees this pass's lines.
		for def in definitions():
			if def.kind == "tier" or st.completed.has(def.id):
				continue
			if value(profile, def) >= int(def.target):
				fresh.append(def)
		for def in fresh:
			_complete(profile, def, grant_xp, now, out)
		var tiers_done := []
		for def in definitions():
			if def.kind == "tier" and not st.completed.has(def.id) and value(profile, def) >= int(def.target):
				tiers_done.append(def)
		for def in tiers_done:
			_complete(profile, def, grant_xp, now, out)
		if fresh.is_empty() and tiers_done.is_empty():
			break
	return out


static func _complete(profile, def: Dictionary, grant_xp: bool, now: int, out: Array) -> void:
	var st: Dictionary = profile.challenges
	if st.completed.has(def.id):
		return  # (never twice)
	st.completed[def.id] = {"at": now, "claimed": true, "retro": not grant_xp}
	var r: Dictionary = def.reward
	var given := {}
	if grant_xp and int(r.get("xp", 0)) > 0:
		profile.xp = mini(int(profile.xp) + int(r.xp), Progression.max_xp())
		given.xp = int(r.xp)
	if grant_xp and int(r.get("weapon_xp", 0)) > 0 and String(def.weapon) != "":
		var w := String(def.weapon)
		var e: Dictionary = profile.weapons.get(w, {})
		for f in profile.WEAPON_FIELDS:
			e[f] = int(e.get(f, 0))
		e.xp = mini(int(e.xp) + int(r.weapon_xp), Progression.weapon_max_xp())
		e.best_level = maxi(int(e.best_level), Progression.weapon_level_for_xp(int(e.xp)))
		profile.weapons[w] = e
		given.weapon_xp = int(r.weapon_xp)
	if r.has("title") and String(r.title) not in st.titles:
		st.titles.append(String(r.title))
		given.title = String(r.title)
	if r.has("medal") and String(r.medal) not in st.medals:
		st.medals.append(String(r.medal))
		given.medal = String(r.medal)
	if r.has("finish"):
		given.finish = String(r.finish)
	out.append({"id": def.id, "kind": def.kind, "category": def.category, "name": def.name, "description": def.description,
			"weapon": def.weapon, "tier": def.tier, "target": def.target, "reward": given, "retro": not grant_xp,
			"reward_text": reward_text(def, grant_xp)})


## A reward in words: "+1,000 XP · +600 weapon XP", "Gold finish · +2,000 XP", "Title:
## Veteran". `with_xp` false leaves XP out (a converted profile's past).
static func reward_text(def: Dictionary, with_xp := true) -> String:
	var r: Dictionary = def.reward
	var parts := []
	if r.has("finish"):
		parts.append("%s finish" % finish_name(String(r.finish)))
	if with_xp and int(r.get("xp", 0)) > 0:
		parts.append("+%s XP" % _thousands(int(r.xp)))
	if with_xp and int(r.get("weapon_xp", 0)) > 0:
		parts.append("+%s weapon XP" % _thousands(int(r.weapon_xp)))
	if r.has("title"):
		parts.append("Title: %s" % String(r.title))
	if r.has("medal"):
		parts.append("Medal")
	return "   ·   ".join(parts) if not parts.is_empty() else "—"


## What kind of reward a challenge gives (for filters): "finish", "title", "medal" or "xp".
static func reward_kinds(def: Dictionary) -> Array:
	var r: Dictionary = def.reward
	var out := []
	for k in ["finish", "title", "medal"]:
		if r.has(k):
			out.append(k)
	if int(r.get("xp", 0)) > 0 or int(r.get("weapon_xp", 0)) > 0:
		out.append("xp")
	return out


static func finish_name(id: String) -> String:
	return WeaponFinishes.display_name(id)


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## A completed challenge as a notice: {title, detail, extra}.
static func notice(c: Dictionary) -> Dictionary:
	var title := "Challenge completed"
	match String(c.kind):
		"achievement":
			title = "Achievement unlocked"
		"tier":
			title = "Mastery tier reached"
	var detail := String(c.name)
	if String(c.kind) == "line":
		detail = "%s   ·   %s" % [weapon_name(String(c.weapon)), String(c.name)]
	return {"title": title, "detail": detail, "extra": "%s   ·   Reward: %s" % [String(c.description), String(c.reward_text)]}


# --- Preview (a match in progress) ---------------------------------------------------------

## What the match so far would complete, without changing anything: [{id, kind, name,
## weapon, description, reward_text}]. `overlay`: the match's counts (match_counts()).
## Only counters a match changes while it runs (eliminations, headshots, assists,
## captures, streaks, categories, the loadout) are looked at; completing a match comes at
## the end.
static func preview(profile, overlay: Dictionary) -> Array:
	var out := []
	var st: Dictionary = profile.challenges
	var used: Dictionary = overlay.get("weapons", {}) if overlay.get("weapons", {}) is Dictionary else {}
	for def in definitions():
		if st.completed.has(def.id):
			continue
		# A weapon's challenges only move when the match used it (most of the list).
		if String(def.weapon) != "" and not used.has(def.weapon):
			continue
		if def.kind != "tier" and not _match_stat(String(def.stat)):
			continue
		if value(profile, def, overlay) >= int(def.target):
			out.append({"id": def.id, "kind": def.kind, "category": def.category, "name": def.name, "weapon": def.weapon,
					"description": def.description, "tier": def.tier, "target": def.target, "reward_text": reward_text(def)})
	return out


static func _match_stat(stat: String) -> bool:
	return stat in ["kills", "headshots", "assists", "objectives", "multi_kills", "best_streak", "categories", "loadouts",
			"w.kills", "w.headshots", "w.best_streak"]


# --- For the menus -------------------------------------------------------------------------

## A weapon's current tier: 0 (none) to 5 (Master).
static func weapon_tier(profile, w: String) -> int:
	var n := 0
	for t in tiers().size():
		if is_done(profile, tier_id(w, String(tiers()[t].id))):
			n = t + 1
	return n


## {weapon id: [mastery finish ids unlocked]}: for the save's reference and the menus.
static func mastery_finishes(profile) -> Dictionary:
	var out := {}
	for w in weapons():
		var t := weapon_tier(profile, w)
		if t > 0:
			out[w] = tiers().slice(0, t).map(func(x: Dictionary) -> String: return String(x.finish))
	return out


## Tier ids completed (sent to a LAN host with the stated progression, for finishes).
static func earned_tiers(profile) -> Array:
	var out := []
	for id in profile.challenges.get("completed", {}):
		if String(id).begins_with("tier:"):
			out.append(id)
	return out


## Stated tier ids made safe (LAN host): known weapons and tiers only, at most one list.
static func clean_tiers(v) -> Dictionary:
	var out := {}
	if not v is Array:
		return out
	for id in v:
		if out.size() >= weapons().size() * tiers().size():
			break
		if id is String and not get_def(id).is_empty() and String(id).begins_with("tier:"):
			out[id] = true
	return out


## {done, total} for a list of definitions.
static func tally(profile, defs: Array) -> Dictionary:
	var done := 0
	for d in defs:
		if is_done(profile, String(d.id)):
			done += 1
	return {"done": done, "total": defs.size()}
