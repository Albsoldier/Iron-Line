## Weapon stats, one entry per weapon. Tuning the guns means editing this file.
## Distances are in metres, angles in degrees, times in seconds, damage in hit points
## (a soldier has 100).
extends RefCounted

## Primary weapons a soldier can choose; everyone also carries the pistol and grenades.
const PRIMARIES := ["rifle", "smg", "shotgun", "sniper"]
## The training ground hands out everything, in slot order (keys 1 to 6).
const RANGE_LOADOUT := ["rifle", "smg", "shotgun", "sniper", "pistol", "launcher"]
## A match loadout: the chosen primary, then the pistol.
static func loadout(primary: String) -> Array:
	return [primary if primary in PRIMARIES else "rifle", "pistol"]

## Optional stats (default when missing):
##   pellets (1)          shots per trigger pull, each with its own spread (shotgun)
##   pellet_spread (0)    extra cone for each pellet, degrees, even when aiming
##   scope (false)        a magnified scope: the HUD draws it and hides the gun
##   optic (false)        a red-dot sight: the HUD draws the dot when aimed
##   projectile ("")      fires a projectile ("rocket") instead of a hitscan shot
##   move_mult (1.0)      walking speed while carrying it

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
	"smg": {
		"name": "K5 Compact",
		"auto": true,
		"damage": 20.0,
		"fire_rate": 14.0,
		"magazine": 32,
		"reserve": 160,
		"reload_time": 1.9,
		"reload_empty_time": 2.3,
		"equip_time": 0.35,
		"range": 150.0,
		"falloff_start": 12.0,
		"falloff_end": 35.0,
		"min_damage_mult": 0.55,
		"head_mult": 1.8,
		"limb_mult": 0.8,
		"spread_hip": 2.2,
		"spread_aim": 0.5,
		"spread_move": 0.8,
		"spread_air": 3.0,
		"spread_per_shot": 0.25,
		"spread_max": 2.8,
		"spread_recover": 9.0,
		"recoil_pitch": 0.45,
		"recoil_yaw": 0.35,
		"recoil_recover": 10.0,
		"aim_time": 0.15,
		"aim_fov_mult": 0.82,
		"aim_look_mult": 0.8,
		"hip_pos": Vector3(0.14, -0.16, -0.4),
		"aim_pos": Vector3(0.0, -0.08, -0.3),
		"sound": "smg",
		"optic": true,
		"move_mult": 1.06,
	},
	"shotgun": {
		"name": "M12 Breacher",
		"auto": false,
		"damage": 14.0,             # per pellet; 8 pellets
		"pellets": 8,
		"pellet_spread": 2.6,
		"fire_rate": 1.25,          # pump action
		"magazine": 6,
		"reserve": 30,
		"reload_time": 2.6,
		"reload_empty_time": 3.0,
		"equip_time": 0.5,
		"range": 60.0,
		"falloff_start": 6.0,
		"falloff_end": 22.0,
		"min_damage_mult": 0.2,
		"head_mult": 1.5,
		"limb_mult": 0.8,
		"spread_hip": 1.5,
		"spread_aim": 0.6,
		"spread_move": 0.6,
		"spread_air": 2.0,
		"spread_per_shot": 0.0,
		"spread_max": 0.0,
		"spread_recover": 10.0,
		"recoil_pitch": 4.0,
		"recoil_yaw": 1.0,
		"recoil_recover": 14.0,
		"aim_time": 0.2,
		"aim_fov_mult": 0.88,
		"aim_look_mult": 0.85,
		"hip_pos": Vector3(0.15, -0.17, -0.46),
		"aim_pos": Vector3(0.0, -0.06, -0.34),
		"sound": "shotgun",
	},
	"sniper": {
		"name": "SR-9 Longbow",
		"auto": false,
		"damage": 95.0,
		"fire_rate": 0.8,           # bolt action
		"magazine": 5,
		"reserve": 25,
		"reload_time": 3.0,
		"reload_empty_time": 3.4,
		"equip_time": 0.6,
		"range": 400.0,
		"falloff_start": 300.0,
		"falloff_end": 400.0,
		"min_damage_mult": 1.0,
		"head_mult": 2.5,
		"limb_mult": 0.7,
		"spread_hip": 5.0,          # don't fire from the hip
		"spread_aim": 0.0,
		"spread_move": 3.0,
		"spread_air": 6.0,
		"spread_per_shot": 0.0,
		"spread_max": 0.0,
		"spread_recover": 10.0,
		"recoil_pitch": 5.0,
		"recoil_yaw": 0.8,
		"recoil_recover": 10.0,
		"aim_time": 0.32,
		"aim_fov_mult": 0.28,       # about 4x
		"aim_look_mult": 0.32,
		"hip_pos": Vector3(0.15, -0.17, -0.5),
		"aim_pos": Vector3(0.0, -0.1, -0.22),
		"sound": "sniper",
		"scope": true,
		"move_mult": 0.92,
	},
	"launcher": {
		"name": "RL-4 Launcher",
		"auto": false,
		"damage": 125.0,            # at the centre of the blast
		"projectile": "rocket",
		"blast_radius": 5.0,
		"projectile_speed": 42.0,
		"fire_rate": 1.0,
		"magazine": 1,
		"reserve": 3,
		"reload_time": 2.8,
		"reload_empty_time": 2.8,
		"equip_time": 0.7,
		"range": 200.0,
		"falloff_start": 999.0,
		"falloff_end": 1000.0,
		"min_damage_mult": 1.0,
		"head_mult": 1.0,
		"limb_mult": 1.0,
		"spread_hip": 1.0,
		"spread_aim": 0.2,
		"spread_move": 1.0,
		"spread_air": 2.0,
		"spread_per_shot": 0.0,
		"spread_max": 0.0,
		"spread_recover": 10.0,
		"recoil_pitch": 3.0,
		"recoil_yaw": 0.5,
		"recoil_recover": 8.0,
		"aim_time": 0.3,
		"aim_fov_mult": 0.8,
		"aim_look_mult": 0.8,
		"hip_pos": Vector3(0.17, -0.12, -0.4),
		"aim_pos": Vector3(0.06, -0.08, -0.36),
		"sound": "launcher",
		"move_mult": 0.9,
	},
}

## Frag grenades: thrown with G, everyone carries two.
const GRENADE := {
	"name": "Frag grenade",
	"count": 2,
	"fuse": 2.6,              # seconds from the throw
	"throw_speed": 17.0,
	"damage": 115.0,          # at the centre, falling to nothing at the edge
	"blast_radius": 6.5,
	"self_mult": 0.6,         # your own explosives hurt you this much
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
