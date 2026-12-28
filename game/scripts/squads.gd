## Bot squads (Phase 24): the match's bots in small groups per team, each with a
## leader, a shared goal (a part of the map, or the mode's objective) and shared
## sightings. Run by the match (skirmish.gd) on the gameplay authority only (single
## player, or the LAN host): clients never run bots.
##
## What squads share is only what one of them really saw: a member that spots an
## enemy reports where; the report reaches its squadmates after a delay set by the
## difficulty (bot_skill.gd share_delay), and only if the difficulty's coordination
## and the match's "squads" setting allow it. No squad knows anything its members
## haven't seen or heard.
##
## Goals: in team deathmatch each squad sweeps one area at a time (the map's zones A,
## B and C, and the middle), preferring areas no other squad of its team holds and
## where its members last saw enemies; in domination the leader's objective (the
## mode's own zone choice, domination.gd). Members follow the leader at their
## personality's distance, each at its own place round it, so they don't crowd.
extends RefCounted

const SIZE := 3
## Seconds a squad holds an area before choosing another (sooner if it is quiet).
const AREA_HOLD := 22.0
const AREA_ARRIVED := 6.0

class Squad extends RefCounted:
	var id := 0
	var team := 0
	var members: Array = []
	var leader = null
	var goal = null          # Vector3, or null
	var goal_name := ""
	var goal_time := 0.0
	var sightings: Array = []  # [{pos, time}]

	func alive_members() -> Array:
		return members.filter(func(b) -> bool: return is_instance_valid(b) and b.alive)

	## A member's place round the leader (so they don't stand on each other).
	func slot_of(bot) -> int:
		return maxi(members.find(bot), 0)


var squads: Array = []
var enabled := true
var level  # battle_level.gd
var _pending: Array = []  # [{to, pos, at}]
var _clock := 0.0


## Puts `bots` (one match's) into squads of up to SIZE, per team, in order.
func build(bots: Array, the_level, on: bool) -> void:
	level = the_level
	enabled = on
	squads.clear()
	var by_team := {}
	for b in bots:
		if not by_team.has(b.team):
			by_team[b.team] = []
		by_team[b.team].append(b)
	var next_id := 1
	for team in by_team:
		var list: Array = by_team[team]
		var count := ceili(float(list.size()) / SIZE)
		for i in count:
			var s := Squad.new()
			s.id = next_id
			s.team = int(team)
			next_id += 1
			squads.append(s)
		for i in list.size():
			# Round-robin: squads of even size (4 bots: 2 and 2, not 3 and 1).
			var s: Squad = squads[squads.size() - count + (i % count)]
			s.members.append(list[i])
			list[i].brain.squad = s
	for s in squads:
		_pick_leader(s)


## A bot added after the start (a stress test, or a LAN bot plan): its team's smallest squad.
func add(bot) -> void:
	var best: Squad = null
	for s in squads:
		if s.team == bot.team and s.members.size() < SIZE and (best == null or s.members.size() < best.members.size()):
			best = s
	if best == null:
		best = Squad.new()
		best.id = squads.size() + 1
		best.team = bot.team
		squads.append(best)
	best.members.append(bot)
	bot.brain.squad = best
	_pick_leader(best)


func remove(bot) -> void:
	for s in squads:
		if bot in s.members:
			s.members.erase(bot)
			if s.leader == bot:
				_pick_leader(s)


## The leader: the first member alive (the most experienced personality first).
func _pick_leader(s: Squad) -> void:
	var alive := s.alive_members()
	if alive.is_empty():
		s.leader = null
		return
	alive.sort_custom(func(a, b) -> bool: return _rank(a) > _rank(b) or (_rank(a) == _rank(b) and s.members.find(a) < s.members.find(b)))
	s.leader = alive[0]


static func _rank(bot) -> int:
	return {"veteran": 3, "support": 2, "standard": 1}.get(String(bot.personality), 0)


## A member saw an enemy at `pos`: its squadmates hear of it after the delay (if
## coordination allows; nothing is shared otherwise).
func report(bot, pos: Vector3) -> void:
	var s = bot.brain.squad
	if not enabled or s == null:
		return
	var coord := float(bot.skill.get("coordination", 0.0))
	if coord <= 0.0:
		return
	s.sightings.append({"pos": pos, "time": _clock})
	if s.sightings.size() > 6:
		s.sightings.pop_front()
	for m in s.members:
		if m == bot or not is_instance_valid(m) or not m.alive:
			continue
		if bot.rng.randf() > coord:
			continue  # (lower difficulties don't always pass it on)
		_pending.append({"to": m, "pos": pos, "at": _clock + float(bot.skill.get("share_delay", 1.0))})


## Each physics frame (the authority): reports due, leaders, goals. Cheap: a few bots.
func process(delta: float, skirmish) -> void:
	_clock += delta
	var i := 0
	while i < _pending.size():
		var p: Dictionary = _pending[i]
		if _clock >= float(p.at):
			if is_instance_valid(p.to) and p.to.alive:
				p.to.brain.on_squad_report(p.pos)
			_pending.remove_at(i)
		else:
			i += 1
	for s in squads:
		if s.leader == null or not is_instance_valid(s.leader) or not s.leader.alive:
			_pick_leader(s)
		_update_goal(s, skirmish)


func _update_goal(s: Squad, skirmish) -> void:
	if s.leader == null:
		return
	if skirmish.dom != null:
		var obj = skirmish.objective_point(s.leader)
		if obj != null:
			s.goal = obj
			s.goal_name = "objective"
		return
	var near: bool = s.goal != null and s.leader.global_position.distance_to(s.goal) < AREA_ARRIVED
	if s.goal == null or _clock - s.goal_time > AREA_HOLD or (near and _clock - s.goal_time > AREA_HOLD * 0.5):
		_choose_area(s, skirmish)


## The next area for a squad: the zones and the middle; not one another squad of its
## team holds; recent sightings of its own pull it; not the one it just held.
func _choose_area(s: Squad, skirmish) -> void:
	var areas := {}
	if level != null and "zones" in level:
		for k in level.zones:
			areas[String(k)] = level.zones[k]
	areas["middle"] = Vector3.ZERO
	var best := ""
	var best_score := -INF
	for name in areas:
		var p: Vector3 = areas[name]
		var score: float = s.leader.rng.randf() * 3.0
		if name == s.goal_name:
			score -= 8.0
		for o in squads:
			if o != s and o.team == s.team and o.goal_name == name:
				score -= 6.0  # (spread out: no two squads in one place)
		for sight in s.sightings:
			if _clock - float(sight.time) < 20.0 and (sight.pos as Vector3).distance_to(p) < 18.0:
				score += 4.0
		score -= s.leader.global_position.distance_to(p) * 0.04
		if score > best_score:
			best_score = score
			best = name
	s.goal_name = best
	s.goal = areas[best] if best != "" else null
	s.goal_time = _clock


## For the debug overlay and tests: {squad id: {team, leader, members, goal}}.
func describe() -> Dictionary:
	var out := {}
	for s in squads:
		out[s.id] = {"team": s.team, "leader": s.leader.bot_name if s.leader != null and is_instance_valid(s.leader) else "",
				"members": s.members.filter(func(b) -> bool: return is_instance_valid(b)).map(func(b) -> String: return b.bot_name),
				"goal": s.goal_name}
	return out
