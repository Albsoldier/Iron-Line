## Bot skill per difficulty. Difficulty changes how well bots perceive, react and
## aim, and how they fight; never their health or damage.
## Angles in degrees, times in seconds, distances in metres.
extends RefCounted

const LEVELS := ["easy", "normal", "hard", "nightmare"]
const DEFAULT := "normal"

const SKILLS := {
	"easy": {
		"label": "Easy",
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
		"callouts": false,        # tells nearby teammates where it saw you (team deathmatch)
		"grenades": false,        # throws grenades where it last saw you
	},
	"normal": {
		"label": "Normal",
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
	},
	"hard": {
		"label": "Hard",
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
	},
	"nightmare": {
		"label": "Nightmare",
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
	},
}


static func get_skill(level: String) -> Dictionary:
	return SKILLS.get(level, SKILLS[DEFAULT])
