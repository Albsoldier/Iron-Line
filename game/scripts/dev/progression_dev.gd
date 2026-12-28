## Development-only progression tools (Phase 19): grant XP, set the level, set weapon
## mastery, unlock everything, reset, inspect, simulate a match. They work only on an
## isolated test profile: never on the player's own file (profile.gd PATH). Used by
## dev/progression_panel.gd (F9, development builds started with
## `-- --iron-line-dev --iron-line-dev-profile`) and tools/progression_dev.gd (headless).
## Every function returns "" when done, else why it refused.
extends RefCounted

const Profile := preload("res://scripts/profile.gd")
const Progression := preload("res://scripts/progression.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

## The isolated profile the game uses with --iron-line-dev-profile.
const DEV_PROFILE := "user://dev_profile.json"


## Development builds (or --iron-line-dev), as the Phase 16 panel.
static func enabled() -> bool:
	return OS.is_debug_build() or "--iron-line-dev" in OS.get_cmdline_user_args()


## Only an isolated test profile: never the player's own file.
static func allowed(p) -> String:
	if p == null:
		return "no profile"
	if String(Profile.file) == Profile.PATH:
		return "refused: this is the player's own profile (start with --iron-line-dev-profile, or point Profile.file at a test file)"
	if p.read_only:
		return "refused: read-only profile"
	return ""


static func grant_xp(p, amount: int) -> String:
	var why := allowed(p)
	if why != "":
		return why
	p.xp = clampi(int(p.xp) + maxi(amount, 0), 0, Progression.max_xp())
	return _done(p)


static func set_level(p, level: int) -> String:
	var why := allowed(p)
	if why != "":
		return why
	level = clampi(level, 1, Progression.max_level())
	p.xp = int(Progression.levels()[level - 1])
	return _done(p)


## `weapon_id` "all" sets every selectable weapon.
static func set_mastery(p, weapon_id: String, level: int) -> String:
	var why := allowed(p)
	if why != "":
		return why
	level = clampi(level, 1, Progression.max_mastery())
	var ids: Array = (WeaponData.PRIMARIES + WeaponData.SIDEARMS) if weapon_id == "all" else [weapon_id]
	for w in ids:
		if not WeaponData.WEAPONS.has(w):
			return "unknown weapon %s" % w
		var e: Dictionary = p.weapons.get(w, {})
		e.xp = int(Progression.mastery_levels()[level - 1])
		p.weapons[w] = e
	return _done(p)


static func unlock_all(p) -> String:
	var why := allowed(p)
	if why != "":
		return why
	set_level(p, Progression.max_level())
	return set_mastery(p, "all", Progression.max_mastery())


static func reset(p) -> String:
	var why := allowed(p)
	if why != "":
		return why
	p.xp = 0
	for f in Profile.FIELDS + ["assists", "objectives", "lan_matches", "abandoned", "best_rank"]:
		p.set(f, 0)
	p.weapons = {}
	p.processed = []
	p.recent = []
	return _done(p)


## A match with these counts, through the real award (apply_match), saved. Returns
## apply_match()'s result, or {error}.
static func simulate(p, m: Dictionary) -> Dictionary:
	var why := allowed(p)
	if why != "":
		return {"error": why}
	var full := {"match_id": "dev-" + Crypto.new().generate_random_bytes(6).hex_encode(), "mode": "tdm", "map": "compound",
			"difficulty": "normal", "result": "win", "kills": 0, "deaths": 0, "headshots": 0, "assists": 0, "objectives": 0}
	full.merge(m, true)
	var r: Dictionary = p.apply_match(full)
	p.save()
	return r


## Everything about the profile's progression, as text.
static func inspect(p) -> String:
	var lp := Progression.level_progress(int(p.xp))
	var lines := ["file %s" % Profile.file, "level %d (%d XP, %d to next)  rank %s" % [p.level(), int(p.xp),
			(int(lp.next_level_xp) - int(p.xp)) if int(lp.next_level_xp) >= 0 else 0, String(p.rank().name)],
			"matches %d  kills %d  assists %d  objectives %d" % [p.matches, p.kills, p.assists, p.objectives],
			"weapons unlocked: %s" % ", ".join(p.unlocked_weapons)]
	for w in p.weapons:
		var e: Dictionary = p.weapons[w]
		lines.append("  %s: mastery %d (%d XP), kills %d, matches %d" % [w, p.weapon_level(String(w)), int(e.get("xp", 0)), int(e.get("kills", 0)), int(e.get("matches", 0))])
	var n := 0
	for w in p.unlocked_attachments:
		n += (p.unlocked_attachments[w] as Array).size()
	lines.append("attachments unlocked: %d (weapon, attachment pairs)" % n)
	return "\n".join(lines)


static func _done(p) -> String:
	p.validate()
	p.refresh_unlocks()
	return "" if p.save() else "could not save"
