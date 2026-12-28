## A match in the arena: its rules. The human players and the bots, their teams
## (team deathmatch) or everyone for themselves (free-for-all), gunfire noise that
## bots hear, callouts between bots, cover spots, safe respawns, kills and deaths,
## the score limit and the timer, and the result.
##
## It runs where the gameplay authority runs (game_authority.gd): it learns about
## shots, explosions and deaths from the authority's events, and respawns soldiers
## through it. Any number of human soldiers can play (`humans`); `player` is the one
## on this computer, which the HUD and progression report on.
extends Node

const BotScript := preload("res://scripts/bot.gd")
const GameAuthority := preload("res://scripts/game_authority.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const Progression := preload("res://scripts/progression.gd")
const Explosives := preload("res://scripts/explosives.gd")
const Domination := preload("res://scripts/domination.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Challenges := preload("res://scripts/challenges.gd")
const Squads := preload("res://scripts/squads.gd")
const Personality := preload("res://scripts/bot_personality.gd")

## killer and victim are soldiers (player or bots); killer can be null.
signal kill(killer: Node, victim: Node, headshot: bool)
## The match ended. See `result`.
signal match_over(result: Dictionary)
## A soldier's progression counts changed (Phase 19): a kill, an assist or a capture.
signal progress_counted(soldier: Node)
## Domination (Phase 13): a zone was captured or neutralised by `team`.
signal zone_event(id: String, kind: String, team: int)
## Team scores changed without a kill (domination points).
signal scores_changed
## The countdown before the match ended: the match is on.
signal match_started

const PLAYER_RESPAWN := 3.0
const BOT_RESPAWN := 4.0
const GUN_NOISE := 70.0
const CALLOUT_RANGE := 35.0
const NAMES := ["Viper", "Hawk", "Bishop", "Raven", "Saber", "Ghost", "Mako", "Atlas", "Kodiak", "Falcon"]
## The bots' guns, by bot number: mostly rifles, with SMGs, shotguns and snipers.
## Bots' weapons, by place in the team (the same on both teams: fair). Phase 18: four
## sets of five from the expanded arsenal; each match on this computer uses the next set
## (the first match the original one), so every weapon turns up with bots.
const BOT_WEAPONS := ["rifle", "smg", "rifle", "shotgun", "sniper",
		"ar_raider", "smg_wasp", "lmg_bulwark", "dmr_warden", "shotgun_riot",
		"ar_bullpup", "smg_tunnel", "lmg_anvil", "dmr_ranger", "sniper_breaker",
		"ar_battle", "smg", "ar_raider", "shotgun_riot", "dmr_warden"]
const BOT_WEAPON_SET := 5
## Matches started in this run of the game (picks the bots' weapon set).
static var matches_started := 0
const TEAM_NAMES := {0: "Iron", 1: "Red Cell"}

var level  # arena_level.gd
## This computer's player (the HUD's, and the one whose match is recorded).
var player
## Every human soldier in the match (player.gd), this computer's first.
var humans: Array = []
var authority  # game_authority.gd
var settings: Dictionary = MatchSettings.defaults()
var mode := "tdm"
var difficulty := BotSkill.DEFAULT
var bots: Array = []
var soldiers: Array = []

## soldier -> {"kills": int, "deaths": int, "headshots": int (kills by headshot)}
var stats := {}
## team -> kills scored by that team (in FFA every soldier is its own team)
var team_kills := {}
var time_left := 0.0
var over := false
## Seconds of "get ready" left (settings.countdown): no firing, no clock, no capturing.
var countdown_left := 0.0
## Domination's zones and points (domination.gd); null in other modes.
var dom: Domination
## This match, for results and the profile's history: a random id (a LAN match uses
## the lobby's), the map, and seconds played so far.
var match_id := ""
var map := "compound"
var elapsed := 0.0
## Set when the match ends: {reason, draw, winner_team, winner_name, player_won, scoreboard}
var result := {}

## This computer's player, for the HUD and progression.
var player_kills: int:
	get: return int(stats[player].kills) if stats.has(player) else 0
var player_deaths: int:
	get: return int(stats[player].deaths) if stats.has(player) else 0
var player_headshots: int:
	get: return int(stats[player].headshots) if stats.has(player) else 0
var player_respawn_left: float:
	get: return float(_respawns.get(player, 0.0))
var last_killer_name: String:
	get: return String(_last_killer.get(player, ""))

## False: no bots.
var spawn_bots := true
## LAN matches: the bots' teams, decided by the lobby (lan_lobby.gd bot_plan()). Empty:
## single player's own rule from the settings.
var bot_plan: Array = []

## Phase 24: the bots' squads (squads.gd), the skill they all use (the difficulty, or
## the adaptive one), reachable places for patrols (worked out once per match), and
## each team's last spawn points (not the same spot twice in a row).
var squads: Squads = Squads.new()
var bot_skill: Dictionary = {}
var _nav_points: Array = []
var _last_spawns := {}  # team -> [[point, elapsed]]
var _respawns := {}  # soldier -> seconds left before it respawns
var _last_killer := {}  # soldier -> name of whoever killed it last
var _claimed_cover := {}  # bot -> cover point


## `the_player` is this computer's player; `other_humans` more human soldiers (with
## their teams set), for tests now and LAN later.
func setup(arena, the_player, match_settings: Dictionary, other_humans: Array = []) -> void:
	level = arena
	player = the_player
	settings = MatchSettings.sanitize(match_settings)
	mode = settings.mode
	difficulty = settings.difficulty
	map = String(settings.map)
	humans = other_humans.duplicate()


func _ready() -> void:
	time_left = float(settings.time_limit)
	countdown_left = float(settings.countdown)
	if mode == "dom":
		dom = Domination.new()
		dom.setup(level.zones, float(level.zone_radius))
		dom.zone_event.connect(func(id: String, kind: String, team: int) -> void: zone_event.emit(id, kind, team))
	if match_id == "":
		match_id = Crypto.new().generate_random_bytes(8).hex_encode()
	var skill := BotSkill.get_skill(difficulty)
	# Phase 24: adaptive difficulty (single player only; main.gd sets it before the match).
	if settings.has("bot_skill_at") and float(settings.bot_skill_at) >= 0.0:
		skill = BotSkill.blended(float(settings.bot_skill_at))
	bot_skill = skill
	add_to_group("skirmish")
	authority = GameAuthority.find(self)
	authority.damage_applied.connect(_on_damage)
	authority.soldier_died.connect(_on_died)
	authority.shot_fired.connect(func(shooter: Node, _o: Vector3, _e: Array, _h: Array) -> void:
		if stats.has(shooter):
			_weapon_row(shooter, String(shooter.arsenal.weapon_id())).used = true)
	if dom != null:
		dom.zone_event.connect(_on_zone_event)
	authority.shot_fired.connect(func(shooter: Node, _o: Vector3, _e: Array, _h: Array) -> void:
		noise(shooter.global_position, GUN_NOISE, shooter))
	authority.exploded.connect(func(pos: Vector3, _r: float, attacker: Node) -> void:
		if attacker != null and is_instance_valid(attacker) and "team" in attacker:
			noise(pos, Explosives.NOISE_RADIUS, attacker))
	if settings.player_plays:
		player.team = 0
		humans.push_front(player)
	else:
		_make_spectator()
	for h in humans:
		_join(h)

	var teams: Array[int] = []
	if not spawn_bots:
		pass
	elif not bot_plan.is_empty():
		for t in bot_plan:
			teams.append(int(t))
	elif MatchSettings.is_team_mode(mode):
		for i in int(settings.allies):
			teams.append(0)
		for i in int(settings.enemies):
			teams.append(1)
	else:
		for i in int(settings.ffa_bots):
			teams.append(i + 1)
	_weapon_set = (matches_started % (BOT_WEAPONS.size() / BOT_WEAPON_SET)) * BOT_WEAPON_SET
	matches_started += 1
	_personality_rng.seed = hash(match_id) if String(settings.get("personalities", "mixed")) == "mixed" else 1
	for i in teams.size():
		_make_bot(teams[i], i)
	# Phase 24: squads (per team; free-for-all bots each fight alone).
	squads.build(bots if is_team_mode() else [], level, is_team_mode() and bool(settings.get("squads", true)))
	for h in humans:
		authority.respawn(h, pick_spawn(h.team))
	if countdown_left > 0.0:
		authority.combat_enabled = false  # hold fire until the countdown ends


var _in_team := {}  # how many bots each team has so far
var _weapon_set := 0
var _personality_rng := RandomNumberGenerator.new()


## One bot: name, team, weapon (the same loadouts on both teams, by place in the team;
## free-for-all by order), the match's skill, a personality (the match's variety
## setting), placed at a spawn.
func _make_bot(team: int, i: int):
	var bot := BotScript.new()
	bot.bot_name = NAMES[i % NAMES.size()] if i < NAMES.size() else "%s %d" % [NAMES[i % NAMES.size()], i / NAMES.size() + 1]
	bot.name = "Bot_%s" % bot.bot_name.replace(" ", "")
	bot.team = team
	var k: int = int(_in_team.get(team, 0)) if is_team_mode() else i
	_in_team[team] = k + 1
	bot.weapon_id = BOT_WEAPONS[(_weapon_set + k) % BOT_WEAPONS.size()]
	bot.skill = bot_skill
	bot.skirmish = self
	bot.rng.seed = hash(bot.bot_name) + i
	bot.personality = Personality.pick(String(settings.get("personalities", "mixed")), _personality_rng)
	bot.nameplate = settings.player_plays and is_team_mode() and team == player.team
	level.add_child(bot)
	authority.respawn(bot, pick_spawn(bot.team))  # placed one by one, away from those already placed
	bots.append(bot)
	_join(bot)
	return bot


## Phase 24: a bot added after the start (the AI benchmark's stress test): joins its
## team's squads like the others.
func add_bot(team: int):
	var bot = _make_bot(team, bots.size())
	if is_team_mode():
		squads.add(bot)
	return bot


## Phase 24: a random reachable place for a patrol, from a list worked out once per
## match (shared by every bot: no path queries each time a bot wants to walk).
func random_nav_point(rng: RandomNumberGenerator):
	if _nav_points.is_empty():
		_build_nav_points()
	if _nav_points.is_empty():
		return null
	return _nav_points[rng.randi() % _nav_points.size()]


func _build_nav_points() -> void:
	var map: RID = level.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0 or level.team_spawns.is_empty() or level.team_spawns[0].is_empty():
		return
	var from: Vector3 = NavigationServer3D.map_get_closest_point(map, level.team_spawns[0][0])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(map_id_of_level()) + 99
	for i in 160:
		if _nav_points.size() >= 72:
			break
		var p := NavigationServer3D.map_get_random_point(map, 1, false)
		var path := NavigationServer3D.map_get_path(map, from, p, true)
		if path.size() > 1 and path[path.size() - 1].distance_to(p) < 1.0:
			_nav_points.append(p)


func map_id_of_level() -> String:
	return String(level.get("map_id")) if level != null and level.get("map_id") != null else map


func _join(soldier) -> void:
	soldiers.append(soldier)
	stats[soldier] = {"kills": 0, "deaths": 0, "headshots": 0, "assists": 0, "objectives": 0, "weapons": {},
			"streak": 0, "best_streak": 0, "multi_kills": 0, "chain": 0, "last_kill": -100.0}
	if not team_kills.has(soldier.team):
		team_kills[soldier.team] = 0


## A soldier leaves the match (a LAN player disconnecting): off the scoreboard and
## out of the respawn queue. Team scores keep its kills.
func remove_soldier(soldier) -> void:
	for b in bots:
		if is_instance_valid(b):
			b.brain.forget(soldier)  # no bot keeps chasing someone who left
	soldiers.erase(soldier)
	humans.erase(soldier)
	stats.erase(soldier)
	if dom != null:
		dom.forget(soldier)
	_respawns.erase(soldier)
	_last_killer.erase(soldier)
	_claimed_cover.erase(soldier)


func _make_spectator() -> void:
	player.team = -1
	player.alive = false
	player.visible = false
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.collision_layer = 0
	for rid_owner in player.get_children():
		if rid_owner is Area3D:
			rid_owner.collision_layer = 0


func is_team_mode() -> bool:
	return MatchSettings.is_team_mode(mode)


func enemies_of(soldier) -> Array:
	var out := []
	for s in soldiers:
		if s.team != soldier.team and s.is_alive():
			out.append(s)
	return out


func team_name(team: int) -> String:
	return TEAM_NAMES.get(team, "Team %d" % team)


## A team's score: its kills, or in domination its points.
func team_score(team: int) -> int:
	if dom != null:
		return dom.team_points(team)
	return int(team_kills.get(team, 0))


## Every team's score: {team: score}.
func team_scores() -> Dictionary:
	var out := {}
	for team in team_kills:
		out[int(team)] = team_score(int(team))
	return out


## Domination's zones for the HUD and the client: [{id, pos, owner, value, contested}]
## (empty in other modes).
var zones: Array:
	get: return dom.zones if dom != null else []


## Domination: where a bot of this match should head (see domination.gd), or null.
func objective_point(bot):
	if dom == null:
		return null
	return dom.objective_point(bot, bot.rng, level)


## Gunfire at `pos`: every bot not on the shooter's team within earshot reacts.
func noise(pos: Vector3, radius: float, source) -> void:
	for b in bots:
		if b.alive and b.team != source.team:
			b.brain.hear(pos, radius)


## A bot that spots an enemy tells nearby teammates where it is (Hard and up).
func callout(bot, enemy_pos: Vector3) -> void:
	if not bool(bot.skill.get("callouts", false)) or not is_team_mode():
		return
	for b in bots:
		if b != bot and b.alive and b.team == bot.team and b.global_position.distance_to(bot.global_position) < CALLOUT_RANGE:
			b.brain.on_callout(enemy_pos)


## The nearest cover spot (within 20 m of the bot) that the threat can't see,
## not right next to the threat and not taken by another bot. Null if none.
func find_cover(bot, threat_eye: Vector3):
	var space: PhysicsDirectSpaceState3D = bot.get_world_3d().direct_space_state
	var best = null
	var best_d := INF
	for p: Vector3 in level.cover_points:
		var d: float = bot.global_position.distance_to(p)
		if d > 20.0 or d >= best_d or p.distance_to(threat_eye) < 6.0:
			continue
		if _taken(p, bot):
			continue
		var q := PhysicsRayQueryParameters3D.create(threat_eye, p + Vector3(0, 1.05, 0), 1)
		if space.intersect_ray(q).is_empty():
			continue
		best = p
		best_d = d
	if best != null:
		_claimed_cover[bot] = best
	return best


func _taken(p: Vector3, bot) -> bool:
	for other in _claimed_cover:
		if other != bot and is_instance_valid(other) and other.alive and _claimed_cover[other].distance_to(p) < 1.5:
			return true
	return false


## Where a soldier of `team` (re)spawns: out of enemies' sight, and far from them.
## Team deathmatch uses the team's own side; free-for-all uses every spawn point.
func pick_spawn(team: int) -> Transform3D:
	var spawns: Array = []
	if is_team_mode() and team >= 0 and team < level.team_spawns.size():
		spawns = level.team_spawns[team]
	else:
		for side in level.team_spawns:
			spawns.append_array(side)
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var best: Vector3 = spawns[0]
	var best_score := -INF
	var recent: Array = (_last_spawns.get(team, []) as Array).filter(func(e: Array) -> bool: return elapsed - float(e[1]) < 5.0)
	for p: Vector3 in spawns:
		var score := 0.0
		var nearest := 60.0
		# Phase 24: not the spot a teammate just spawned on (they'd stand on each other).
		for e in recent:
			if (e[0] as Vector3).distance_to(p) < 1.0:
				score -= 30.0
		for e in soldiers:
			if not e.is_alive():
				continue
			var d := p.distance_to(e.global_position)
			if d < 1.5:
				score -= 1000.0  # someone is standing there
			if e.team == team:
				continue
			nearest = minf(nearest, d)
			var q := PhysicsRayQueryParameters3D.create(e.eye_position(), p + Vector3(0, 1.5, 0), 1)
			if space.intersect_ray(q).is_empty():
				score -= 100.0  # an enemy would see you spawn
		score += nearest
		if score > best_score:
			best_score = score
			best = p
	var yaw := atan2(best.x, best.z)  # face the middle of the arena
	recent.append([best, elapsed])
	_last_spawns[team] = recent
	# Phase 24: on walkable ground (the navigation mesh), never inside something.
	if level.has_method("snap_to_mesh"):
		var on_mesh: Vector3 = level.snap_to_mesh(best)
		if on_mesh.distance_to(best) < 1.0:
			best = Vector3(on_mesh.x, best.y, on_mesh.z)
	return Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), best)


# --- Progression events (Phase 19) -----------------------------------------------------
# Who damaged whom (for assists), the weapon behind each kill, captures. Counted for
# every soldier; only humans' counts become XP (report_for).

## victim -> {attacker: [match time, damage source]}
var _damage_log := {}


## A soldier's counts for one weapon (made on first use).
func _weapon_row(soldier, weapon_id: String) -> Dictionary:
	var ws: Dictionary = stats[soldier].weapons
	if not ws.has(weapon_id):
		ws[weapon_id] = {"kills": 0, "headshots": 0, "assists": 0, "objectives": 0, "used": false, "streak": 0, "best_streak": 0}
	return ws[weapon_id]


static func _is_weapon(source: String) -> bool:
	return source != "" and WeaponData.WEAPONS.has(source)


func _on_damage(victim: Node, _amount: int, _zone: String, _from: Vector3, attacker: Node, _killed: bool) -> void:
	if over or attacker == null or attacker == victim or not stats.has(attacker) or not stats.has(victim):
		return
	if "team" in attacker and "team" in victim and attacker.team == victim.team:
		return
	if not _damage_log.has(victim):
		_damage_log[victim] = {}
	_damage_log[victim][attacker] = [elapsed, authority.damage_source]


## Assists: everyone (not the killer, not the victim's teammate) who damaged the victim
## within the window before it died. Once per victim's death.
func _credit_assists(victim, killer) -> void:
	var by: Dictionary = _damage_log.get(victim, {})
	_damage_log.erase(victim)
	var window := float(Progression.rules().xp.get("assist_window", 10.0))
	for a in by:
		if a == killer or not is_instance_valid(a) or not stats.has(a):
			continue
		if elapsed - float(by[a][0]) > window:
			continue
		stats[a].assists += 1
		var src := String(by[a][1])
		if _is_weapon(src):
			_weapon_row(a, src).assists += 1
		progress_counted.emit(a)


## Domination: a zone captured for `team` credits each of its soldiers alive inside it
## (and the weapon in their hands).
func _on_zone_event(id: String, kind: String, team: int) -> void:
	if kind != "captured" or over:
		return
	for z in dom.zones:
		if String(z.id) != id:
			continue
		var c: Vector3 = z.pos
		for s in soldiers:
			if not is_instance_valid(s) or not s.alive or s.team != team or not stats.has(s):
				continue
			var p: Vector3 = s.global_position
			if absf(p.y - c.y) <= Domination.HEIGHT and Vector2(p.x - c.x, p.z - c.z).length() <= float(z.radius):
				stats[s].objectives += 1
				var w := String(s.arsenal.weapon_id())
				if _is_weapon(w):
					_weapon_row(s, w).objectives += 1
				progress_counted.emit(s)


## Phase 21: eliminations in a row without dying, and multi-eliminations (another
## within challenges.gd MULTI_WINDOW seconds of the last: counted once per chain).
func _count_streak(row: Dictionary) -> void:
	row.streak = int(row.get("streak", 0)) + 1
	row.best_streak = maxi(int(row.get("best_streak", 0)), int(row.streak))
	if elapsed - float(row.get("last_kill", -100.0)) <= Challenges.MULTI_WINDOW:
		row.chain = int(row.get("chain", 0)) + 1
		if int(row.chain) == 2:
			row.multi_kills = int(row.get("multi_kills", 0)) + 1
	else:
		row.chain = 1
	row.last_kill = elapsed


## A soldier's weapon rows as reported: counts and best streaks (not the running ones).
static func _weapons_report(ws: Dictionary) -> Dictionary:
	var out := {}
	for w in ws:
		var r: Dictionary = (ws[w] as Dictionary).duplicate()
		r.erase("streak")
		out[w] = r
	return out


func _on_died(victim, killer, headshot: bool) -> void:
	if not stats.has(victim):
		return
	_claimed_cover.erase(victim)
	stats[victim].deaths += 1
	# Phase 21: a death ends the victim's streaks (overall and with each weapon).
	stats[victim].streak = 0
	stats[victim].chain = 0
	for w in stats[victim].weapons:
		stats[victim].weapons[w].streak = 0
	_credit_assists(victim, killer)
	if killer != null and killer != victim and stats.has(killer):
		stats[killer].kills += 1
		if headshot:
			stats[killer].headshots += 1
		_count_streak(stats[killer])
		var src := String(authority.damage_source)
		if _is_weapon(src):
			var wr := _weapon_row(killer, src)
			wr.kills += 1
			if headshot:
				wr.headshots += 1
			wr.streak = int(wr.streak) + 1
			wr.best_streak = maxi(int(wr.best_streak), int(wr.streak))
		progress_counted.emit(killer)
		if killer.team != victim.team:
			team_kills[killer.team] = int(team_kills.get(killer.team, 0)) + 1  # (kills, in every mode)
	_respawns[victim] = PLAYER_RESPAWN if victim in humans else BOT_RESPAWN
	_last_killer[victim] = killer.display_name() if killer != null else ""
	kill.emit(killer, victim, headshot)
	if dom == null and killer != null and team_score(killer.team) >= int(settings.score_limit):
		_end("score")


func _physics_process(delta: float) -> void:
	if over:
		return
	if countdown_left > 0.0:
		countdown_left = maxf(countdown_left - delta, 0.0)
		if countdown_left <= 0.0:
			authority.combat_enabled = true
			match_started.emit()
		else:
			_tick_respawns(delta)
			return
	elapsed += delta
	if int(settings.time_limit) > 0:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			_end("time")
			return
	_tick_respawns(delta)
	squads.process(delta, self)
	if dom != null and dom.tick(delta, soldiers):
		scores_changed.emit()
		for team in [0, 1]:
			if dom.team_points(team) >= int(settings.score_limit):
				_end("score")
				return


func _tick_respawns(delta: float) -> void:
	for s in _respawns.keys():
		_respawns[s] -= delta
		if _respawns[s] <= 0.0:
			_respawns.erase(s)
			authority.respawn(s, pick_spawn(s.team))


## A soldier's score: 100 a kill, 50 more for a headshot kill.
static func score_of(kills: int, headshots: int) -> int:
	return kills * 100 + headshots * 50


## Rows for the scoreboard, best first: {name, team, kills, deaths, headshots, score,
## is_player, is_human}.
func scoreboard() -> Array:
	var rows := []
	for s in soldiers:
		rows.append({"name": s.display_name(), "team": s.team, "kills": int(stats[s].kills),
				"deaths": int(stats[s].deaths), "headshots": int(stats[s].headshots),
				"score": score_of(int(stats[s].kills), int(stats[s].headshots)),
				"is_player": s == player, "is_human": s in humans, "bot": s in bots, "soldier": s})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.kills != b.kills:
			return a.kills > b.kills
		return a.deaths < b.deaths)
	return rows


## The team (TDM) or soldier's team (FFA) with the most kills, or -1 on a tie.
func leading_team() -> int:
	var best := -1
	var best_score := -1
	var tie := false
	for team in team_kills:
		var s := team_score(team)
		if s > best_score:
			best = team
			best_score = s
			tie = false
		elif s == best_score:
			tie = true
	return -1 if tie else best


func _end(reason: String) -> void:
	if over:
		return
	over = true
	for b in bots:
		b.trigger = false
	var winner := leading_team()
	var winner_name := ""
	if winner >= 0:
		if is_team_mode():
			winner_name = team_name(winner)
		else:
			for s in soldiers:
				if s.team == winner:
					winner_name = s.display_name()
	result = {
		"reason": reason,
		"draw": winner < 0,
		"winner_team": winner,
		"winner_name": winner_name,
		"player_won": settings.player_plays and winner >= 0 and winner == player.team,
		"scoreboard": scoreboard(),
		"match_id": match_id,
		"duration": int(round(elapsed)),
		"team_scores": team_scores(),
	}
	match_over.emit(result)


## A human's match, for progression: {mode, difficulty, result, kills, deaths, headshots}.
## Only for humans: bots have no profile. Includes the XP the host awards, itemised.
func report_for(soldier) -> Dictionary:
	var outcome := "loss"
	if result.get("draw", false):
		outcome = "draw"
	elif int(result.get("winner_team", -1)) == soldier.team:
		outcome = "win"
	var row: Dictionary = stats.get(soldier, {"kills": 0, "deaths": 0, "headshots": 0, "assists": 0, "objectives": 0, "weapons": {}})
	var report := {"match_id": match_id, "map": map, "duration": int(round(elapsed)), "mode": mode,
			"difficulty": difficulty, "result": outcome, "kills": int(row.kills), "deaths": int(row.deaths),
			"headshots": int(row.headshots), "assists": int(row.get("assists", 0)), "objectives": int(row.get("objectives", 0)),
			"weapons": _weapons_report(row.get("weapons", {})),
			"best_streak": int(row.get("best_streak", 0)), "multi_kills": int(row.get("multi_kills", 0))}
	report.breakdown = Progression.xp_breakdown(report)
	report.xp = int(report.breakdown.total)
	return report


## This computer's player's match, for its profile.
func player_match_report() -> Dictionary:
	return report_for(player)
