## This computer's player profile: XP, match statistics, cosmetics and the last
## matches. Stored only on this computer, in user://profile.json (Windows:
## %APPDATA%\IronLine; browser: IndexedDB), by profile_store.gd (versioned,
## validated, written safely, backed up). Nothing is uploaded.
extends RefCounted

const Progression := preload("res://scripts/progression.gd")
const PATH := "user://profile.json"
## Totals kept for every profile (flat names, as in the version 1 file).
const FIELDS := ["xp", "matches", "wins", "draws", "losses", "kills", "deaths", "headshots"]
const RECENT_MAX := 20
const NAME_MAX := 16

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
## Sleeve colour (viewmodel_arms.gd CAMOS), worn only when unlocked.
var camo := "woodland"
## The last matches, newest last: {at, mode, difficulty, result, kills, deaths, headshots, xp, lan}.
var recent: Array = []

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


## Counts a finished match: {mode, difficulty, result, kills, deaths, headshots,
## lan (optional)}. Returns {xp_gained, level_up, new_unlocks}.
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
	if bool(m.get("lan", false)):
		lan_matches += 1
	recent.append({"at": int(Time.get_unix_time_from_system()), "mode": String(m.mode),
			"difficulty": String(m.difficulty), "result": String(m.result), "kills": int(m.kills),
			"deaths": int(m.deaths), "headshots": int(m.headshots), "xp": gained,
			"lan": bool(m.get("lan", false))})
	validate()
	var fresh := unlocks().filter(func(u: String) -> bool: return u not in before)
	return {"xp_gained": gained, "level_up": level() > old_level, "new_unlocks": fresh}


## Saves through profile_store.gd. Returns false if it couldn't (or mustn't) save.
func save() -> bool:
	return load("res://scripts/profile_store.gd").save(self)


## Loads this computer's profile (recovering or migrating it if needed).
static func load_profile():
	return load("res://scripts/profile_store.gd").load_profile(file)
