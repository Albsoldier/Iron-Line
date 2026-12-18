## Weapon stats, one entry per weapon. Tuning the guns means editing this file.
## Distances are in metres, angles in degrees, times in seconds, damage in hit points
## (a soldier has 100).
extends RefCounted

## The weapons the player carries, in slot order (keys 1, 2, ...).
const LOADOUT := ["rifle", "pistol"]

const WEAPONS := {
	"rifle": {
		"name": "AR-7 Carbine",
		"auto": true,
		"damage": 28.0,
		"fire_rate": 11.0,          # rounds per second
		"magazine": 30,
		"reserve": 120,
		"reload_time": 2.1,
		"reload_empty_time": 2.6,   # empty magazine: also chamber a round
		"equip_time": 0.45,
		"range": 250.0,
		"falloff_start": 30.0,      # full damage up to here...
		"falloff_end": 80.0,        # ...dropping to min_damage_mult from here on
		"min_damage_mult": 0.7,
		"head_mult": 2.0,
		"limb_mult": 0.8,
		"spread_hip": 2.0,          # cone half-angle from the hip
		"spread_aim": 0.15,         # ...and aiming down sights
		"spread_move": 1.6,         # extra at full walking speed
		"spread_air": 4.0,          # extra while airborne
		"spread_per_shot": 0.35,    # bloom added by each shot
		"spread_max": 3.0,          # most bloom
		"spread_recover": 7.0,      # bloom recovered per second
		"recoil_pitch": 0.75,       # camera kick up per shot
		"recoil_yaw": 0.3,          # random sideways kick, either way
		"recoil_recover": 9.0,      # kick recovered per second once firing stops
		"aim_time": 0.2,
		"aim_fov_mult": 0.72,
		"aim_look_mult": 0.75,      # mouse sensitivity while aiming
		"hip_pos": Vector3(0.15, -0.18, -0.48),
		"aim_pos": Vector3(0.0, -0.1, -0.3),
		"sound": "rifle",
		"optic": true,              # red-dot sight: the HUD draws the dot when aimed
	},
	"pistol": {
		"name": "P9 Sidearm",
		"auto": false,
		"damage": 34.0,
		"fire_rate": 6.5,
		"magazine": 12,
		"reserve": 48,
		"reload_time": 1.5,
		"reload_empty_time": 1.8,
		"equip_time": 0.3,
		"range": 120.0,
		"falloff_start": 15.0,
		"falloff_end": 45.0,
		"min_damage_mult": 0.6,
		"head_mult": 2.0,
		"limb_mult": 0.8,
		"spread_hip": 1.3,
		"spread_aim": 0.3,
		"spread_move": 1.0,
		"spread_air": 3.0,
		"spread_per_shot": 0.6,
		"spread_max": 2.5,
		"spread_recover": 9.0,
		"recoil_pitch": 1.6,
		"recoil_yaw": 0.4,
		"recoil_recover": 12.0,
		"aim_time": 0.15,
		"aim_fov_mult": 0.85,
		"aim_look_mult": 0.85,
		"hip_pos": Vector3(0.14, -0.15, -0.42),
		"aim_pos": Vector3(0.0, -0.0295, -0.36),
		"sound": "pistol",
	},
}


## Damage of one hit at `distance` metres, before the head or limb multiplier.
static func damage_at(stats: Dictionary, distance: float) -> float:
	var start: float = stats.falloff_start
	var end: float = stats.falloff_end
	var t := clampf((distance - start) / maxf(end - start, 0.001), 0.0, 1.0)
	return float(stats.damage) * lerpf(1.0, float(stats.min_damage_mult), t)


## Multiplier for the body part that was hit ("head", "body" or "limb").
static func zone_mult(stats: Dictionary, zone: String) -> float:
	match zone:
		"head":
			return float(stats.head_mult)
		"limb":
			return float(stats.limb_mult)
	return 1.0
