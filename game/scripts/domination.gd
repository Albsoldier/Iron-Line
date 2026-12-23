## Domination (Phase 13): the rules of the three capture zones, A, B and C. Owned by
## skirmish.gd, so it runs only where the gameplay authority runs (single player, a
## LAN host); a LAN client only shows what the host sends (net_combat.gd).
##
## Each zone has a value from -1 to +1: +1 owned by team 0, -1 owned by team 1, 0
## neutral. Alive soldiers within the zone's radius (and at most 3 m above or below
## it) count:
## - one team alone pushes the value towards itself: an enemy zone is neutralised
##   first (it turns neutral at 0), then captured (owned at ±1). Alone it takes
##   CAPTURE_TIME per half; each extra soldier adds 25% speed, up to double;
## - both teams present: contested, nothing moves;
## - nobody: an owned zone settles back to full; a neutral one drifts back to 0.
## Every POINT_INTERVAL seconds each owned zone gives its team a point. Kills score no
## points in domination.
extends RefCounted

const CAPTURE_TIME := 8.0
const POINT_INTERVAL := 2.0
const SETTLE_RATE := 0.15  # value per second, with nobody in the zone
const HEIGHT := 3.0

## A zone changed hands: kind "captured" (team now owns it) or "neutralized" (team
## took it from its owner, now neutral).
signal zone_event(id: String, kind: String, team: int)

var _clock := 0.0  # seconds of match time (tick), for the bots' objective holds

## [{id, pos (Vector3), radius, value, owner (-1, 0, 1), contested, counts [n0, n1]}],
## in A, B, C order.
var zones: Array = []
## team -> points
var points := {0: 0, 1: 0}
var _point_left := POINT_INTERVAL
## Objectives the bots chose: bot -> {zone, point, until}.
var _objectives := {}


func setup(level_zones: Dictionary, radius: float) -> void:
	zones.clear()
	var ids := level_zones.keys()
	ids.sort()
	for id in ids:
		zones.append({"id": String(id), "pos": level_zones[id], "radius": radius, "value": 0.0, "owner": -1,
				"contested": false, "counts": [0, 0]})


func zone(id: String) -> Dictionary:
	for z in zones:
		if z.id == id:
			return z
	return {}


func team_points(team: int) -> int:
	return int(points.get(team, 0))


## Advances the zones by `delta` seconds with these soldiers in the match. Returns
## true if any team's points changed.
func tick(delta: float, soldiers: Array) -> bool:
	for z in zones:
		var counts := [0, 0]
		for s in soldiers:
			if not is_instance_valid(s) or not s.is_alive():
				continue
			var t := int(s.team)
			if t < 0 or t > 1:
				continue
			var p: Vector3 = s.global_position
			var c: Vector3 = z.pos
			if absf(p.y - c.y) <= HEIGHT and Vector2(p.x - c.x, p.z - c.z).length() <= float(z.radius):
				counts[t] += 1
		z.counts = counts
		z.contested = counts[0] > 0 and counts[1] > 0
		if z.contested:
			continue
		var before: float = z.value
		if counts[0] > 0 or counts[1] > 0:
			var team := 0 if counts[0] > 0 else 1
			var n: int = counts[team]
			var rate := minf(1.0 + 0.25 * (n - 1), 2.0) / CAPTURE_TIME
			var target := 1.0 if team == 0 else -1.0
			z.value = move_toward(before, target, rate * delta)
			_update_owner(z, before, team)
		elif int(z.owner) >= 0:
			z.value = move_toward(before, 1.0 if int(z.owner) == 0 else -1.0, SETTLE_RATE * delta)
		else:
			z.value = move_toward(before, 0.0, SETTLE_RATE * delta)
	_clock += delta
	_point_left -= delta
	if _point_left > 0.0:
		return false
	_point_left += POINT_INTERVAL
	var changed := false
	for z in zones:
		if int(z.owner) >= 0:
			points[int(z.owner)] = team_points(int(z.owner)) + 1
			changed = true
	return changed


func _update_owner(z: Dictionary, _before: float, team: int) -> void:
	var v: float = z.value
	var owner: int = z.owner
	# Neutralised: the value came back to zero from the owner's side.
	if owner >= 0 and owner != team and ((owner == 0 and v <= 0.0) or (owner == 1 and v >= 0.0)):
		z.owner = -1
		zone_event.emit(String(z.id), "neutralized", team)
	# Captured: the value reached the team's full side.
	if int(z.owner) != team and ((team == 0 and v >= 1.0) or (team == 1 and v <= -1.0)):
		z.owner = team
		zone_event.emit(String(z.id), "captured", team)


## How far a zone is towards `team` (0..1), for the HUD: 1 owned, 0 neutral or the
## other side's.
static func progress_for(z: Dictionary, team: int) -> float:
	var v := float(z.value)
	return clampf(v if team == 0 else -v, 0.0, 1.0)


## The zones a team owns.
func owned_by(team: int) -> int:
	return zones.filter(func(z: Dictionary) -> bool: return int(z.owner) == team).size()


# --- Bot objectives ---------------------------------------------------------------------

## Where `bot` should go for its team: a zone it doesn't hold (the nearest, spreading
## the team out), or one it holds that is contested; with every zone held, the
## nearest held zone (defending). A point inside the zone, kept for a while.
func objective_point(bot, rng: RandomNumberGenerator, level) -> Vector3:
	var now := int(_clock * 1000.0)  # game time: holds last as long at any speed
	var current: Dictionary = _objectives.get(bot, {})
	if not current.is_empty():
		var z := zone(String(current.zone))
		var held: bool = int(z.owner) == int(bot.team) and not bool(z.contested)
		var expired: bool = now > int(current.until)
		if not (held and expired) and not (held and _team_needs_elsewhere(bot)):
			return current.point
	var best := ""
	var best_score := -INF
	for z in zones:
		var score := 0.0
		var mine: bool = int(z.owner) == int(bot.team)
		if not mine:
			score += 100.0
		if bool(z.contested):
			score += 60.0
		score -= bot.global_position.distance_to(z.pos) * 0.8
		# Spread the team: fewer points for a zone teammates already head to.
		for other in _objectives:
			if other != bot and is_instance_valid(other) and other.alive and int(other.team) == int(bot.team) \
					and String(_objectives[other].zone) == String(z.id):
				score -= 35.0
		if score > best_score:
			best_score = score
			best = String(z.id)
	var target := zone(best)
	var r: float = float(target.radius) * 0.6
	var offset := Vector3(rng.randf_range(-r, r), 0.0, rng.randf_range(-r, r))
	var p: Vector3 = target.pos + offset
	if level != null and level.has_method("snap_to_mesh"):
		var on_mesh: Vector3 = level.snap_to_mesh(p)
		if on_mesh.x < INF:
			p = Vector3(on_mesh.x, target.pos.y, on_mesh.z)
	_objectives[bot] = {"zone": best, "point": p, "until": now + rng.randi_range(8000, 16000)}
	return p


## True if the bot's team lacks a zone (so a defender may leave a quiet held zone).
func _team_needs_elsewhere(bot) -> bool:
	for z in zones:
		if int(z.owner) != int(bot.team):
			return true
	return false


func objective_of(bot) -> String:
	return String(_objectives.get(bot, {}).get("zone", ""))


func forget(bot) -> void:
	_objectives.erase(bot)


## The zones' state as the host sends it: [[owner, value, contested], ...] in order.
func state() -> Array:
	return zones.map(func(z: Dictionary) -> Array: return [int(z.owner), float(z.value), bool(z.contested)])
