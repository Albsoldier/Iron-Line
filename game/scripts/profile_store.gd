## Loading and saving this computer's profile (profile.gd): versioned, validated,
## written safely (safe_file.gd: tmp file, last good copy in .bak), with a daily
## backup, migration from older versions and recovery from damaged files.
##
## The file (version 6, Phase 21; version 5 plus "challenges"):
##   {"version": 6, "profile_id", "created_at", "updated_at", "name", "xp",
##    "stats": {matches, wins, draws, losses, kills, deaths, headshots, lan_matches,
##              abandoned, assists, objectives},
##    "progress": {"best_rank", "schema": 1},
##    "cosmetics": {"camo"},
##    "attachments": {weapon id: {category: attachment id}}   (optional, Phase 16),
##    "weapons": {weapon id: {xp, kills, headshots, assists, objectives, matches,
##                best_level}}                               (Phase 19),
##    "unlocks": {"weapons": [ids], "attachments": {weapon id: [ids]}}   (Phase 19,
##               worked out from the level and mastery; kept for reference),
##    "processed": [match ids already counted, the newest 200]   (Phase 19),
##    "loadouts": {"active": id, "items": [loadouts.gd loadouts]}   (Phase 20),
##    "challenges": {"schema", "stats": {multi_kills, best_streak, flawless,
##                   hard_wins, nightmare_wins}, "sets": {categories, loadouts, maps,
##                   modes: [ids]}, "weapons": {weapon id: {best_streak}},
##                   "completed": {challenge id: {at, claimed, retro}}, "titles",
##                   "title", "medals", "mastery_finishes": {weapon id: [finish ids]}
##                   (for reference: worked out from the completed tiers)}  (Phase 21),
##    "recent": [the last 20 matches: {match_id, at, map, mode, difficulty, duration,
##               result, kills, deaths, headshots, assists, objectives, xp, lan}]}
## Version 5 (Phase 20): no challenges. Read as version 6 with empty challenge counters;
## what the profile's totals already reach (eliminations, matches, each weapon's
## kills...) is completed at once, with titles, medals and finishes but no XP (that past
## was already rewarded); the original is kept as <name>.v5.json.
## Version 4 (Phase 19): no loadouts. Read as version 5 with the six starter classes
## and one "My loadout" made from the weapons chosen in the menu (settings.cfg) and the
## attachments saved for them, active; the original is kept as <name>.v4.json.
## Version 3 (Phase 7 to 18): XP on the 20-level table; no weapon progress. Read as
## version 4 with the XP moved onto the 50-level table at the same level and progress
## (progression.gd migrate_v4_xp); the original is kept as <name>.v3.json.
## Version 2 (Phase 1): no "progress", shorter history entries, and XP on the old scale
## (multiplied by progression.json's migration.v3_xp_scale when read; the original is
## kept as <name>.v2.json). Version 1 (before Phase 1) had no "version": flat totals
## plus "pending" (matches for the old online server, already counted in the totals).
## Static: use it through `const ProfileStore := preload("res://scripts/profile_store.gd")`.
extends RefCounted

const SafeFile := preload("res://scripts/safe_file.gd")
const Settings := preload("res://scripts/settings.gd")
const Progression := preload("res://scripts/progression.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const Challenges := preload("res://scripts/challenges.gd")

const VERSION := 6
## The progression part's own schema number (in "progress"), for later changes.
const PROGRESSION_SCHEMA := 1
const DAILY_BACKUPS := 7
const STATS := ["matches", "wins", "draws", "losses", "kills", "deaths", "headshots", "lan_matches", "abandoned", "assists", "objectives"]
const KNOWN_KEYS := ["version", "profile_id", "created_at", "updated_at", "name", "xp", "stats", "progress", "cosmetics", "attachments",
		"weapons", "unlocks", "processed", "loadouts", "challenges", "recent"]
## Limits on the Phase 19 keys.
const WEAPONS_MAX := 64
## Limits on the optional "attachments" key (Phase 16).
const ATTACHMENT_WEAPONS_MAX := 16
const ATTACHMENT_ENTRIES_MAX := 8


## Loads the profile at `path`: the file, else an interrupted write, else the last
## good copy, else a new profile. Damaged files are kept, never overwritten.
static func load_profile(path: String):
	var p = load("res://scripts/profile.gd").new()
	var got := SafeFile.read_good(path, func(t: String) -> bool: return _is_profile_text(t))
	if got.corrupt:
		var kept := SafeFile.keep_corrupt(path)
		p.notice = "Your profile file was damaged. A copy was kept as %s." % kept
	if got.source == "":
		_new_identity(p)
		p.source = "new"
		if got.corrupt:
			p.notice += " No backup could be read, so this is a new profile."
		return p
	var data: Dictionary = JSON.parse_string(got.text)
	var version := int(data.get("version", 1))
	if version <= 1:
		# Keep the original exactly as it was, once and for good.
		SafeFile.write_once(path.get_basename() + ".v1.json", got.text)
		data = migrate_v3(migrate_v2(migrate_v1(data)))
		p.source = "migrated"
	elif version == 2:
		SafeFile.write_once(path.get_basename() + ".v2.json", got.text)
		data = migrate_v3(migrate_v2(data))
		p.source = "migrated"
	elif version == 3:
		SafeFile.write_once(path.get_basename() + ".v3.json", got.text)
		data = migrate_v3(data)
		p.source = "migrated"
	elif version == 4:
		SafeFile.write_once(path.get_basename() + ".v4.json", got.text)
		p.source = "migrated"
	elif version == 5:
		SafeFile.write_once(path.get_basename() + ".v5.json", got.text)
		p.source = "migrated"
	else:
		p.source = String(got.source)
	if version > VERSION:
		p.read_only = true
		p.notice = "This profile was saved by a newer version of Iron Line. Progress made in this version won't be saved."
	_from_file(p, data)
	if got.source == "backup" and not got.corrupt:
		p.notice = "Your profile was restored from its backup."
	elif got.source == "backup":
		p.notice += " It was restored from its backup."
	return p


## A version 1 file as version 2 (then migrate_v2()). "pending" is dropped: those matches were already
## counted in the totals. The sleeve camo comes from settings.cfg, where version 1
## kept it.
static func migrate_v1(d: Dictionary) -> Dictionary:
	var stats := {}
	for s in STATS:
		stats[s] = _int(d.get(s, 0))
	var now := int(Time.get_unix_time_from_system())
	return {
		"version": 2,
		"profile_id": _random_id(),
		"created_at": now,
		"updated_at": now,
		"name": "Player",
		"xp": _int(d.get("xp", 0)),
		"stats": stats,
		"cosmetics": {"camo": Settings.camo},
		"recent": [],
	}


## A version 2 file as version 3: XP (the total and each history entry's) onto the new
## scale, so the player keeps their level; history entries get an id, the map and an
## unknown (0) duration.
static func migrate_v2(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	var scale := Progression.v3_xp_scale()
	out.version = 3
	out.xp = _int(d.get("xp", 0)) * scale
	var recent := []
	var old = d.get("recent", [])
	if old is Array:
		for i in old.size():
			var r = old[i]
			if not r is Dictionary:
				continue
			var e: Dictionary = r.duplicate()
			e.xp = _int(r.get("xp", 0)) * scale
			e.match_id = "v2-%d-%d" % [_int(r.get("at", 0)), i]
			e.map = "compound"
			e.duration = 0
			recent.append(e)
	out.recent = recent
	out.progress = {"best_rank": 0}  # (worked out again on reading)
	return out


## A version 3 file as version 4 (Phase 19): the XP total onto the 50-level table, at
## the same level and progress; the history's XP stays as earned (it's a record). No
## weapon progress yet: it starts now. Every match in the history counts as processed.
static func migrate_v3(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	out.version = 4
	out.xp = Progression.migrate_v4_xp(_int(d.get("xp", 0)))
	var processed := []
	var recent = d.get("recent", [])
	if recent is Array:
		for r in recent:
			if r is Dictionary and r.get("match_id") is String:
				processed.append(r.match_id)
	out.processed = processed
	out.weapons = {}
	var progress = d.get("progress", {})
	out.progress = (progress.duplicate() if progress is Dictionary else {})
	out.progress.schema = PROGRESSION_SCHEMA
	return out


static func to_file_dict(p) -> Dictionary:
	var stats := {}
	for s in STATS:
		stats[s] = int(p.get(s))
	var d := {
		"version": VERSION,
		"profile_id": p.profile_id,
		"created_at": p.created_at,
		"updated_at": p.updated_at,
		"name": p.name,
		"xp": p.xp,
		"stats": stats,
		"progress": {"best_rank": p.best_rank, "schema": PROGRESSION_SCHEMA},
		"cosmetics": {"camo": p.camo},
		"attachments": p.attachments,
		"weapons": p.weapons,
		"unlocks": {"weapons": p.unlocked_weapons, "attachments": p.unlocked_attachments},
		"processed": p.processed,
		"loadouts": p.loadouts,
		"challenges": _challenges_out(p),
		"recent": p.recent,
	}
	for k in p.extra:
		if k not in d:
			d[k] = p.extra[k]
	return d


## Writes the profile safely, plus the day's backup. False if it mustn't (a newer
## version's file) or couldn't.
static func save(p) -> bool:
	if p.read_only:
		return false
	p.validate()
	p.refresh_unlocks()
	if p.profile_id == "":
		_new_identity(p)
	p.updated_at = int(Time.get_unix_time_from_system())
	var text := JSON.stringify(to_file_dict(p), "\t")
	var path: String = p.file
	if not SafeFile.write_text(path, text, func(t: String) -> bool: return _is_profile_text(t)):
		return false
	_daily_backup(path, text)
	return true


static func _from_file(p, d: Dictionary) -> void:
	p.profile_id = String(d.get("profile_id", ""))
	if p.profile_id.length() != 32 or not p.profile_id.is_valid_hex_number():
		p.profile_id = _random_id()
	p.created_at = _int(d.get("created_at", 0))
	p.updated_at = _int(d.get("updated_at", 0))
	p.name = String(d.get("name", "Player")) if d.get("name") is String else "Player"
	p.xp = _int(d.get("xp", 0))
	var stats = d.get("stats", {})
	if stats is Dictionary:
		for s in STATS:
			p.set(s, _int(stats.get(s, 0)))
	var progress = d.get("progress", {})
	if progress is Dictionary:
		p.best_rank = _int(progress.get("best_rank", 0))
	var cosmetics = d.get("cosmetics", {})
	if cosmetics is Dictionary and cosmetics.get("camo") is String:
		p.camo = cosmetics.camo
	p.attachments = _attachments(d.get("attachments", {}))
	# Phase 19: weapon progress, checked structurally here and in range by validate();
	# a damaged entry is dropped (that weapon starts again), never the whole profile.
	var w = d.get("weapons", {})
	p.weapons = {}
	if w is Dictionary:
		for k in w:
			if p.weapons.size() >= WEAPONS_MAX:
				break
			if k is String and String(k).length() <= 32 and w[k] is Dictionary:
				p.weapons[k] = w[k]
	elif d.has("weapons"):
		p.notice = "Your weapon progress was damaged and has been reset."
	# Phase 20: loadouts. Older files (and a damaged key) get the starter classes, plus
	# one made from the player's chosen weapons and attachments when the file predates
	# loadouts.
	if d.get("loadouts") is Dictionary:
		p.loadouts = Loadouts.sanitize(d.loadouts)
	else:
		var ms: Dictionary = Settings.match_settings
		p.loadouts = Loadouts.sanitize(Loadouts.from_legacy(String(ms.get("primary", "rifle")), String(ms.get("sidearm", "pistol")),
				_attachments(d.get("attachments", {})))) if not d.has("loadouts") and int(d.get("version", VERSION)) < 5 \
				else Loadouts.defaults()
		if d.has("loadouts"):
			p.notice = "Your loadouts were damaged and have been reset."
	# Phase 21: challenges. Older files (and a damaged key) start from empty counters;
	# below, what the totals already reach is completed without XP.
	if d.get("challenges") is Dictionary:
		p.challenges = Challenges.sanitize(d.challenges)
	else:
		p.challenges = Challenges.new_state()
		if d.has("challenges"):
			p.notice = "Your challenge progress was damaged. Totals were kept; streak records were reset."
	var done = d.get("processed", [])
	p.processed = done.duplicate() if done is Array else []
	var recent = d.get("recent", [])
	p.recent = recent if recent is Array else []
	for k in d:
		if k not in KNOWN_KEYS:
			p.extra[k] = d[k]
	p.validate()
	# Phase 21: whatever the profile already reaches (an older file, or challenges added
	# by a newer data file) is completed here, once: titles, medals and finishes, no XP.
	Challenges.evaluate(p, false)
	p.refresh_unlocks()


static func _challenges_out(p) -> Dictionary:
	var c: Dictionary = p.challenges.duplicate(true)
	c.mastery_finishes = Challenges.mastery_finishes(p)
	return c


## The "attachments" key, structurally checked: {String: {String: String}}, within the
## limits; anything else is dropped. Ids aren't checked here (a newer version's ids are
## kept); attachment_catalog.gd checks them before use.
static func _attachments(a) -> Dictionary:
	var out := {}
	if not a is Dictionary:
		return out
	for w in a:
		if out.size() >= ATTACHMENT_WEAPONS_MAX:
			break
		var c = a[w]
		if not (w is String and c is Dictionary) or String(w).length() > 32:
			continue
		var clean := {}
		for k in c:
			if clean.size() >= ATTACHMENT_ENTRIES_MAX:
				break
			if k is String and c[k] is String and String(k).length() <= 32 and String(c[k]).length() <= 32:
				clean[k] = c[k]
		if not clean.is_empty():
			out[w] = clean
	return out


static func _new_identity(p) -> void:
	p.profile_id = _random_id()
	p.created_at = int(Time.get_unix_time_from_system())
	p.updated_at = p.created_at
	p.camo = Settings.camo if Settings.camo != "" else "woodland"
	p.loadouts = Loadouts.defaults()
	p.refresh_unlocks()


## A good profile file: JSON whose top level is a dictionary.
static func _is_profile_text(text: String) -> bool:
	if text.strip_edges() == "":
		return false
	var json := JSON.new()
	if json.parse(text) != OK:
		return false
	return json.data is Dictionary


## One copy a day in backups/, keeping the last DAILY_BACKUPS days.
static func _daily_backup(path: String, text: String) -> void:
	var dir := path.get_base_dir().path_join("backups")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var stem := path.get_file().get_basename()
	var today := Time.get_date_string_from_system()
	SafeFile.write_once(dir.path_join("%s-%s.json" % [stem, today]), text)
	var mine: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.begins_with(stem + "-") and f.ends_with(".json"):
			mine.append(f)
	mine.sort()
	while mine.size() > DAILY_BACKUPS:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(mine.pop_front())))


static func _int(v) -> int:
	if v is int:
		return v
	if v is float and is_finite(v):
		return int(v)
	return 0


static func _random_id() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	return bytes.hex_encode()
