## This computer's player profile: XP, match statistics, cosmetics and the last
## matches. Stored only on this computer, in user://profile.json (Windows:
## %APPDATA%\IronLine; browser: IndexedDB), by profile_store.gd (versioned,
## validated, written safely, backed up). Nothing is uploaded.
extends RefCounted

const Progression := preload("res://scripts/progression.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const Challenges := preload("res://scripts/challenges.gd")
const PATH := "user://profile.json"
## Totals kept for every profile (flat names, as in the version 1 file).
const FIELDS := ["xp", "matches", "wins", "draws", "losses", "kills", "deaths", "headshots"]
const RECENT_MAX := 20
const NAME_MAX := 16
## Match ids already counted (Phase 19): kept longer than the history, so no match is
## ever counted twice.
const PROCESSED_MAX := 200
## Per-weapon progress fields (Phase 19).
const WEAPON_FIELDS := ["xp", "kills", "headshots", "assists", "objectives", "matches", "best_level"]

## Tests point this at their own file.
static var file := PATH

var profile_id := ""
var created_at := 0
var updated_at := 0
var name := "Player"
var xp := 0
var matches := 0
var wins := 0
var draws := 0
var losses := 0
var kills := 0
var deaths := 0
var headshots := 0
var lan_matches := 0
var abandoned := 0
## The highest rank reached (an index into progression.json's ranks).
var best_rank := 0
## Sleeve colour (viewmodel_arms.gd CAMOS), worn only when unlocked.
var camo := "woodland"
## What each weapon wears (Phase 16, visual only): {weapon id: {category: attachment
## id}}, defaults left out. Kept as read (an id this version doesn't know survives for
## a newer one); attachment_catalog.gd checks it before use.
var attachments := {}
## The last matches, newest last: {at, mode, difficulty, result, kills, deaths, headshots, xp, lan}.
var recent: Array = []
## Phase 19: assists and objectives (zone captures) over all matches.
var assists := 0
var objectives := 0
## Phase 19: each weapon's progress: {weapon id: {xp, kills, headshots, assists,
## objectives, matches, best_level}}. Weapons never used are left out.
var weapons := {}
## Phase 19: match ids already counted (the newest PROCESSED_MAX).
var processed: Array = []
## Phase 19: what is unlocked, as of the last save (worked out from the level and the
## mastery levels; kept in the file for reference and to spot new unlocks).
var unlocked_weapons: Array = []
var unlocked_attachments := {}
## Phase 20: the player's loadouts (loadouts.gd): {"active": id, "items": [...]}.
var loadouts := {}
## Phase 21: challenges and achievements (challenges.gd new_state()): the counters only
## challenges need, what is completed (and rewarded), titles, the title shown, medals.
var challenges := Challenges.new_state()

## Set by profile_store.gd when loading:
## where it came from ("file", "tmp", "backup", "migrated", "new"), a message for the
## player if something was recovered, and whether it may be saved (false when a newer
## version of the game wrote it).
var source := "new"
var notice := ""
var read_only := false
## Keys from a newer version, kept as they were.
var extra := {}


func level() -> int:
	return Progression.level_for_xp(xp)


func unlocks() -> Array:
	return Progression.unlocks_for_level(level())


func has_unlock(kind: String, item: String) -> bool:
	return level() >= Progression.unlock_level(kind, item)


# --- Weapon mastery (Phase 19) ------------------------------------------------------------

func weapon_xp(weapon_id: String) -> int:
	return int(weapons.get(weapon_id, {}).get("xp", 0))


func weapon_level(weapon_id: String) -> int:
	return Progression.weapon_level_for_xp(weapon_xp(weapon_id))


## {weapon id: mastery level} for every weapon with progress (others are level 1).
func mastery() -> Dictionary:
	var out := {}
	for w in weapons:
		out[w] = weapon_level(String(w))
	return out


## Completed challenge ids (Phase 21): what unlocks mastery finishes.
func earned() -> Dictionary:
	if challenges.is_empty():
		challenges = Challenges.new_state()
	return challenges.completed


## The title shown with the player's name ("" for none).
func title() -> String:
	return String(challenges.get("title", ""))


## Shows an unlocked title ("" for none). False if it isn't unlocked.
func set_title(t: String) -> bool:
	if t != "" and t not in challenges.get("titles", []):
		return false
	challenges.title = t
	return true


## Whether attachment `att` is unlocked for weapon `weapon_id` on this profile.
func has_attachment(att: String, weapon_id: String) -> bool:
	return Unlocks.attachment_unlocked(att, weapon_id, level(), mastery())


## The attachment configurations that may be worn: saved ones with locked parts left
## out (the saved configuration itself is kept as it was).
func usable_attachments() -> Dictionary:
	return Unlocks.filter_all(attachments, level(), mastery(), earned())


# --- Loadouts (Phase 20) -------------------------------------------------------------------

func active_loadout() -> Dictionary:
	if loadouts.is_empty():
		loadouts = Loadouts.defaults()
	return Loadouts.active(loadouts)


## The active loadout as it can be used now (locked items swapped: loadouts.gd usable()).
func usable_loadout() -> Dictionary:
	return Loadouts.usable(active_loadout(), level(), mastery(), earned())


## What the player's weapons wear: the saved per-weapon configurations (Phase 16) with
## the active loadout's two weapons as the loadout says, locked parts left out.
func loadout_configs() -> Dictionary:
	var out := usable_attachments()
	var u := usable_loadout()
	for slot in Loadouts.SLOTS:
		out[Loadouts.weapon_of(u, slot)] = Loadouts.config_of(u, slot)
	return out


## Works out the unlock lists again (after a level or a mastery level changed).
func refresh_unlocks() -> void:
	unlocked_weapons = Unlocks.unlocked_weapons(level())
	unlocked_attachments = Unlocks.unlocked_attachments(level(), mastery())


func has_progress() -> bool:
	return xp > 0 or matches > 0


## The totals as a flat dictionary.
func to_dict() -> Dictionary:
	var d := {}
	for f in FIELDS:
		d[f] = get(f)
	return d


## Takes totals from a flat dictionary, then checks them.
func set_from(d: Dictionary) -> void:
	for f in FIELDS:
		if d.has(f):
			set(f, int(d[f]))
	validate()


## Puts every value in range and keeps the totals consistent.
## Returns the names of the fields it had to fix.
func validate() -> Array:
	var fixed := []
	for f in FIELDS + ["lan_matches", "abandoned"]:
		if int(get(f)) < 0:
			set(f, 0)
			fixed.append(f)
	if xp > Progression.max_xp():
		xp = Progression.max_xp()
		fixed.append("xp")
	if wins + draws + losses > matches:
		matches = wins + draws + losses
		fixed.append("matches")
	if headshots > kills:
		headshots = kills
		fixed.append("headshots")
	if lan_matches > matches:
		lan_matches = matches
		fixed.append("lan_matches")
	var clean := clean_name(name)
	if clean != name:
		name = clean
		fixed.append("name")
	var camos: Array = load("res://scripts/viewmodel_arms.gd").CAMOS.keys()
	if camo not in camos:
		camo = "woodland"
		fixed.append("camo")
	recent = recent.filter(func(r) -> bool: return r is Dictionary)
	if recent.size() > RECENT_MAX:
		recent = recent.slice(recent.size() - RECENT_MAX)
	for f in ["assists", "objectives"]:
		if int(get(f)) < 0:
			set(f, 0)
			fixed.append(f)
	# Weapon progress: known weapons only, whole numbers in range (Phase 19).
	var clean_weapons := {}
	for w in weapons:
		var e = weapons[w]
		if not (w is String and WeaponData.WEAPONS.has(w) and e is Dictionary):
			fixed.append("weapons")
			continue
		var c := {}
		for f in WEAPON_FIELDS:
			c[f] = maxi(int(e.get(f, 0)) if (e.get(f, 0) is int or e.get(f, 0) is float) else 0, 0)
		c.xp = mini(c.xp, Progression.weapon_max_xp())
		c.headshots = mini(c.headshots, c.kills)
		c.best_level = clampi(maxi(c.best_level, Progression.weapon_level_for_xp(c.xp)), 1, Progression.max_mastery())
		if c != e:
			fixed.append("weapons")
		clean_weapons[w] = c
	weapons = clean_weapons
	processed = processed.filter(func(i) -> bool: return i is String and String(i).length() <= 64)
	loadouts = Loadouts.sanitize(loadouts if not loadouts.is_empty() else Loadouts.defaults())
	challenges = Challenges.sanitize(challenges) if not challenges.is_empty() else Challenges.new_state()
	if processed.size() > PROCESSED_MAX:
		processed = processed.slice(processed.size() - PROCESSED_MAX)
	var top: int = Progression.ranks().size() - 1
	var reached := Progression.rank_index_for_xp(xp)
	if best_rank < reached or best_rank > top or best_rank < 0:
		best_rank = clampi(maxi(best_rank, reached), 0, top)
		fixed.append("best_rank")
	return fixed


static func clean_name(text: String) -> String:
	var out := ""
	for c in text.strip_edges():
		if c.unicode_at(0) >= 32 and c.unicode_at(0) != 127:
			out += c
	out = out.strip_edges().left(NAME_MAX)
	return out if out != "" else "Player"


## The camo actually worn: the chosen one if unlocked, else woodland.
func worn_camo() -> String:
	return camo if has_unlock("camo", camo) else "woodland"


## Counts a completed match, once: a match id already counted is refused (results
## arriving twice, a reopened results screen, a reconnection). `m`: {match_id, mode,
## map, difficulty, result, kills, deaths, headshots, assists, objectives, duration
## (seconds), lan, weapons: {weapon id: {kills, headshots, assists, objectives, used}}}.
## In a LAN match these counts are the host's. XP follows progression.json: player XP
## from the totals, weapon XP to each weapon from its own counts. Returns {duplicate,
## xp_gained, breakdown, level_before, level_after, level_up, levels_gained,
## new_unlocks, new_weapons, new_attachments [{weapon, id}], weapons [{id, xp_gained,
## level_before, level_after, progress}], rank_before, rank_after, promoted}.
func apply_match(m: Dictionary) -> Dictionary:
	var id := String(m.get("match_id", ""))
	if id != "" and has_match(id):
		return {"duplicate": true, "xp_gained": 0, "breakdown": {}, "level_before": level(), "level_after": level(),
				"level_up": false, "levels_gained": 0, "new_unlocks": [], "new_weapons": [], "new_attachments": [], "weapons": [],
				"rank_before": Progression.rank_info(xp), "rank_after": Progression.rank_info(xp), "promoted": false,
				"challenges": [], "challenge_xp": 0, "challenge_weapon_xp": 0, "progressed": [], "tiers": [], "new_titles": [],
				"new_medals": [], "new_finishes": []}
	if challenges.is_empty():
		challenges = Challenges.new_state()
	var before := unlocks()
	# Phase 21: where every challenge stood before this match (for "progressed").
	var values_before := {}
	for def in Challenges.definitions():
		if def.kind != "tier" and not Challenges.is_done(self, String(def.id)):
			values_before[def.id] = Challenges.value(self, def)
	var old_level := level()
	var old_mastery := mastery()
	var old_attachments := Unlocks.unlocked_attachments(old_level, old_mastery)
	var rank_before := Progression.rank_info(xp)
	var lim: Dictionary = Progression.rules().limits
	var report := m.duplicate()
	report.kills = clampi(int(m.get("kills", 0)), 0, int(lim.max_kills))
	report.headshots = clampi(int(m.get("headshots", 0)), 0, int(report.kills))
	report.deaths = clampi(int(m.get("deaths", 0)), 0, int(lim.max_deaths))
	report.assists = clampi(int(m.get("assists", 0)), 0, int(lim.get("max_assists", 0)))
	report.objectives = clampi(int(m.get("objectives", 0)), 0, int(lim.get("max_objectives", 0)))
	var breakdown := Progression.xp_breakdown(report)
	var gained := int(breakdown.total)
	xp = mini(xp + gained, Progression.max_xp())
	matches += 1
	match String(m.get("result", "loss")):
		"win":
			wins += 1
		"draw":
			draws += 1
		_:
			losses += 1
	kills += int(report.kills)
	deaths += int(report.deaths)
	headshots += int(report.headshots)
	assists += int(report.assists)
	objectives += int(report.objectives)
	if bool(m.get("lan", false)):
		lan_matches += 1
	# Weapon XP: only to the weapon each event belongs to.
	var weapon_results := []
	var counts = m.get("weapons", {})
	if counts is Dictionary:
		var n := 0
		for w in counts:
			if n >= int(lim.get("max_weapons_per_match", 8)):
				break
			var c = counts[w]
			if not (w is String and WeaponData.WEAPONS.has(w) and c is Dictionary):
				continue
			n += 1
			var e: Dictionary = weapons.get(w, {})
			for f in WEAPON_FIELDS:
				e[f] = int(e.get(f, 0))
			var lv_before := Progression.weapon_level_for_xp(int(e.xp))
			var wg := Progression.weapon_xp(c, String(m.get("difficulty", "normal")))
			e.xp = mini(int(e.xp) + wg, Progression.weapon_max_xp())
			var k := clampi(int(c.get("kills", 0)), 0, int(lim.max_kills))
			e.kills += k
			e.headshots += clampi(int(c.get("headshots", 0)), 0, k)
			e.assists += clampi(int(c.get("assists", 0)), 0, int(lim.get("max_assists", 0)))
			e.objectives += clampi(int(c.get("objectives", 0)), 0, int(lim.get("max_objectives", 0)))
			if bool(c.get("used", false)) or k > 0:
				e.matches += 1
			var lv_after := Progression.weapon_level_for_xp(int(e.xp))
			e.best_level = maxi(int(e.best_level), lv_after)
			weapons[w] = e
			weapon_results.append({"id": w, "xp_gained": wg, "level_before": lv_before, "level_after": lv_after,
					"progress": Progression.weapon_level_progress(int(e.xp))})
	# Phase 21: the match's counts into the challenge counters, then what that completes
	# (and the rewards, once). After the totals and weapon progress above, before the
	# level and unlocks below (challenge XP can raise them).
	Challenges.record_match(self, m)
	var completed := Challenges.evaluate(self)
	var ch_xp := 0
	var ch_wxp := 0
	var new_titles := []
	var new_medals := []
	var new_finishes := []
	for c in completed:
		ch_xp += int(c.reward.get("xp", 0))
		ch_wxp += int(c.reward.get("weapon_xp", 0))
		if c.reward.has("title"):
			new_titles.append(String(c.reward.title))
		if c.reward.has("medal"):
			new_medals.append(String(c.name))
		if c.reward.has("finish"):
			new_finishes.append({"weapon": String(c.weapon), "finish": String(c.reward.finish)})
	var progressed := []
	for cid in values_before:
		if Challenges.is_done(self, String(cid)):
			continue
		var def := Challenges.get_def(String(cid))
		var now_v := Challenges.value(self, def)
		if now_v > int(values_before[cid]):
			progressed.append({"id": cid, "name": def.name, "weapon": def.weapon, "kind": def.kind, "before": int(values_before[cid]),
					"value": mini(now_v, int(def.target)), "target": int(def.target), "description": def.description,
					"reward_text": Challenges.reward_text(def)})
	progressed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.value) / float(a.target) > float(b.value) / float(b.target))
	# Each weapon used: its next mastery tier and how far each line of it is.
	var tier_progress := []
	for wr in weapon_results:
		var w := String(wr.id)
		if w not in Challenges.weapons():
			continue
		var t := Challenges.weapon_tier(self, w)
		var entry := {"weapon": w, "tier": t, "next": "" if t >= Challenges.tiers().size() else String(Challenges.tiers()[t].name), "lines": []}
		if t < Challenges.tiers().size():
			for line in Challenges.data().weapon_lines:
				var d2 := Challenges.get_def("w:%s:%s:%s" % [w, line.id, Challenges.tiers()[t].id])
				entry.lines.append({"name": String(line.name), "value": mini(Challenges.value(self, d2), int(d2.target)), "target": int(d2.target),
						"done": Challenges.is_done(self, String(d2.id))})
		tier_progress.append(entry)
		# (challenge weapon XP may have moved the weapon on)
		wr.level_after = Progression.weapon_level_for_xp(weapon_xp(w))
		wr.progress = Progression.weapon_level_progress(weapon_xp(w))
	var mid := id if id != "" else _new_match_id()
	recent.append({"match_id": mid, "at": int(Time.get_unix_time_from_system()),
			"map": String(m.get("map", "compound")), "mode": String(m.get("mode", "tdm")), "difficulty": String(m.get("difficulty", "normal")),
			"duration": int(m.get("duration", 0)), "result": String(m.get("result", "loss")), "kills": int(report.kills),
			"deaths": int(report.deaths), "headshots": int(report.headshots), "assists": int(report.assists),
			"objectives": int(report.objectives), "xp": gained, "lan": bool(m.get("lan", false))})
	processed.append(mid)
	validate()
	refresh_unlocks()
	var rank_after := Progression.rank_info(xp)
	var fresh := unlocks().filter(func(u: String) -> bool: return u not in before)
	var new_weapons := Progression.unlocks_between(old_level, level()).filter(func(u: Dictionary) -> bool: return u.kind == "weapon").map(func(u: Dictionary) -> String: return String(u.item))
	var new_attachments := []
	for w in unlocked_attachments:
		for att in unlocked_attachments[w]:
			if att not in old_attachments.get(w, []):
				new_attachments.append({"weapon": w, "id": att})
	return {"duplicate": false, "result": String(m.get("result", "loss")), "xp_gained": gained, "breakdown": breakdown,
			"level_before": old_level, "level_after": level(),
			"level_up": level() > old_level, "levels_gained": level() - old_level, "new_unlocks": fresh,
			"new_weapons": new_weapons, "new_attachments": new_attachments, "weapons": weapon_results,
			"rank_before": rank_before, "rank_after": rank_after, "promoted": int(rank_after.index) > int(rank_before.index),
			"challenges": completed, "challenge_xp": ch_xp, "challenge_weapon_xp": ch_wxp, "progressed": progressed.slice(0, 8),
			"progressed_count": progressed.size(), "tiers": tier_progress, "new_titles": new_titles, "new_medals": new_medals,
			"new_finishes": new_finishes}


## True if match `id` is already counted (it's in the recent history).
func has_match(id: String) -> bool:
	return id in processed or recent.any(func(r: Dictionary) -> bool: return String(r.get("match_id", "")) == id)


## A LAN match left before it ended: counted, but no XP.
func record_abandoned() -> void:
	abandoned += 1


## The most XP one match can give.
static func max_match_xp() -> int:
	var lim: Dictionary = Progression.rules().limits
	return Progression.xp_for_match({"difficulty": "nightmare", "result": "win", "kills": int(lim.max_kills),
			"headshots": int(lim.max_headshots), "assists": int(lim.get("max_assists", 0)), "objectives": int(lim.get("max_objectives", 0))})


func rank() -> Dictionary:
	return Progression.rank_info(xp)


static func _new_match_id() -> String:
	var c := Crypto.new()
	return c.generate_random_bytes(8).hex_encode()


## Saves through profile_store.gd. Returns false if it couldn't (or mustn't) save.
func save() -> bool:
	return load("res://scripts/profile_store.gd").save(self)


## Loads this computer's profile (recovering or migrating it if needed).
static func load_profile():
	return load("res://scripts/profile_store.gd").load_profile(file)
