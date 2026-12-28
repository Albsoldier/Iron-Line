## Bot skill per difficulty (Phase 24: five levels). Difficulty changes how well bots
## perceive, react, decide, aim, move and work together; never their health, damage
## or what they can know (they only ever see, hear and are told what is really there).
## Angles in degrees, times in seconds, distances in metres.
##
## The four levels before Phase 24 map onto these (saved settings, LAN lobbies, match
## history, tests): easy -> recruit, normal -> regular, hard -> hardened, nightmare ->
## elite. Veteran is new, between Hardened and Elite. normalize() does the mapping.
extends RefCounted

const LEVELS := ["recruit", "regular", "hardened", "veteran", "elite"]
const DEFAULT := "regular"
## Names used before Phase 24.
const ALIASES := {"easy": "recruit", "normal": "regular", "hard": "hardened", "nightmare": "elite"}

const SKILLS := {
	"recruit": {
		"label": "Recruit",
		"reaction": 0.8,          # from first sight to first shot
		"aim_error": 10.0,        # aim error when it first sees you...
		"aim_error_min": 4.5,     # ...shrinking to this while it keeps tracking you
		"aim_settle": 2.0,        # how fast the error shrinks (time constant)
		"turn_speed": 140.0,      # how fast its aim can swing, degrees per second
		"sight_range": 35.0,
		"fov": 100.0,
		"hearing": 25.0,
		"burst": Vector2i(2, 3),  # shots per burst (min, max)
		"burst_pause": Vector2(0.8, 1.4),
		"head_chance": 0.0,       # how often it aims for the head
		"uses_cover": false,
		"strafes": false,
		"flanks": false,
		"callouts": false,        # tells nearby teammates where it saw you (team modes)
		"grenades": false,        # throws grenades where it last saw you
		# Phase 24: deciding, noticing, remembering, moving, teamwork.
		"decide": 0.6,            # seconds between decisions (what to do next)
		"notice": 0.9,            # how fast it notices someone in view (x the base rate)
		"consistency": 0.75,      # chance per look that it pays attention at all
		"memory": 4.0,            # seconds it remembers where it last saw someone
		"unstick": 2.4,           # seconds stuck before it finds another way
		"coordination": 0.0,      # 0 none .. 1 full: sharing sightings with its squad
		"share_delay": 1.2,       # seconds before a squadmate's sighting reaches it
	},
	"regular": {
		"label": "Regular",
		"reaction": 0.5,
		"aim_error": 7.0,
		"aim_error_min": 2.6,
		"aim_settle": 1.3,
		"turn_speed": 220.0,
		"sight_range": 55.0,
		"fov": 120.0,
		"hearing": 40.0,
		"burst": Vector2i(3, 6),
		"burst_pause": Vector2(0.45, 0.8),
		"head_chance": 0.1,
		"uses_cover": true,
		"strafes": true,
		"flanks": false,
		"callouts": false,
		"grenades": false,
		"decide": 0.45,
		"notice": 1.0,
		"consistency": 0.85,
		"memory": 6.0,
		"unstick": 1.8,
		"coordination": 0.4,
		"share_delay": 0.9,
	},
	"hardened": {
		"label": "Hardened",
		"reaction": 0.3,
		"aim_error": 5.5,
		"aim_error_min": 2.0,
		"aim_settle": 1.0,
		"turn_speed": 320.0,
		"sight_range": 80.0,
		"fov": 130.0,
		"hearing": 55.0,
		"burst": Vector2i(4, 8),
		"burst_pause": Vector2(0.3, 0.55),
		"head_chance": 0.2,
		"uses_cover": true,
		"strafes": true,
		"flanks": true,
		"callouts": true,
		"grenades": true,
		"decide": 0.35,
		"notice": 1.2,
		"consistency": 0.92,
		"memory": 8.0,
		"unstick": 1.4,
		"coordination": 0.7,
		"share_delay": 0.6,
	},
	"veteran": {
		"label": "Veteran",
		"reaction": 0.24,
		"aim_error": 4.5,
		"aim_error_min": 1.4,
		"aim_settle": 0.8,
		"turn_speed": 380.0,
		"sight_range": 85.0,
		"fov": 135.0,
		"hearing": 62.0,
		"burst": Vector2i(4, 9),
		"burst_pause": Vector2(0.25, 0.48),
		"head_chance": 0.28,
		"uses_cover": true,
		"strafes": true,
		"flanks": true,
		"callouts": true,
		"grenades": true,
		"decide": 0.28,
		"notice": 1.35,
		"consistency": 0.96,
		"memory": 10.0,
		"unstick": 1.2,
		"coordination": 0.85,
		"share_delay": 0.45,
	},
	"elite": {
		"label": "Elite",
		"reaction": 0.18,
		"aim_error": 3.5,
		"aim_error_min": 0.9,
		"aim_settle": 0.6,
		"turn_speed": 450.0,
		"sight_range": 90.0,
		"fov": 140.0,
		"hearing": 70.0,
		"burst": Vector2i(5, 10),
		"burst_pause": Vector2(0.2, 0.4),
		"head_chance": 0.35,
		"uses_cover": true,
		"strafes": true,
		"flanks": true,
		"callouts": true,
		"grenades": true,
		"decide": 0.22,
		"notice": 1.5,
		"consistency": 0.98,
		"memory": 12.0,
		"unstick": 1.0,
		"coordination": 1.0,
		"share_delay": 0.3,
	},
}


## A level id from any name (old or new); unknown ones become the default.
static func normalize(level: String) -> String:
	var l := String(ALIASES.get(level, level))
	return l if l in LEVELS else DEFAULT


static func is_level(level: String) -> bool:
	return level in LEVELS or ALIASES.has(level)


static func label(level: String) -> String:
	return String(SKILLS[normalize(level)].label)


## A level's position, 0 (Recruit) to 4 (Elite).
static func index(level: String) -> int:
	return LEVELS.find(normalize(level))


static func get_skill(level: String) -> Dictionary:
	return SKILLS[normalize(level)]


## Phase 24, adaptive difficulty: a skill between two levels, `at` from 0 (Recruit) to
## 4 (Elite) in steps as fine as wanted (2.5 is halfway from Hardened to Veteran).
## Numbers are interpolated; yes/no abilities come from the nearer level; never past
## Elite or below Recruit.
static func blended(at: float) -> Dictionary:
	at = clampf(at, 0.0, float(LEVELS.size() - 1))
	var lo := int(floor(at))
	var hi := mini(lo + 1, LEVELS.size() - 1)
	var t := at - float(lo)
	var a: Dictionary = SKILLS[LEVELS[lo]]
	var b: Dictionary = SKILLS[LEVELS[hi]]
	var out := {}
	for k in a:
		var va = a[k]
		var vb = b[k]
		if va is float and vb is float:
			out[k] = lerpf(va, vb, t)
		elif va is Vector2 and vb is Vector2:
			out[k] = va.lerp(vb, t)
		elif va is Vector2i and vb is Vector2i:
			out[k] = Vector2i(roundi(lerpf(va.x, vb.x, t)), roundi(lerpf(va.y, vb.y, t)))
		else:
			out[k] = va if t < 0.5 else vb
	out.label = String(a.label) if t < 0.5 else String(b.label)
	return out
