## The LAN lobby: who is in the game, the host's match settings, and the start of a
## match. The host (peer 1) owns all of it; clients only display what it sends.
##
## - A client that connects says hello (game, protocol, version, name). The host
##   checks it and either adds the player or refuses with a reason and disconnects it.
## - The host's state (players, settings, lobby or in a match) goes to every client
##   through an "authority" RPC, which Godot only accepts from the host.
## - Clients asking to change settings or start the match are refused: only the host
##   can, and the host validates every setting before using it.
## - Starting a match: the host checks the lobby and sends every client the same
##   approved match configuration.
extends Node

const MatchSettings := preload("res://scripts/match_settings.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const Progression := preload("res://scripts/progression.gd")
const Challenges := preload("res://scripts/challenges.gd")
const Weather := preload("res://scripts/weather.gd")

## The lobby changed: players, settings, or lobby/in-match.
signal changed
## Something for the players to read: joins, leaves, refusals.
signal notice(text: String)
## The host started a match with this approved configuration (host and clients).
signal match_starting(config: Dictionary)
## The host's match finished and everyone is back in the lobby.
signal match_finished

const GAME_ID := "iron-line"
## Bumped whenever lobby or game messages change in a way older builds can't read.
const PROTOCOL := 11  # 2: players bring their main weapon (Phase 5); 3: the "bots" setting (Phase 6);
		# 4: maps, domination and the countdown (Phase 13); 5: weapon attachments (Phase 16);
		# 6: the expanded arsenal and a chosen sidearm (Phase 18); 7: unlock progression:
		# players state their level and mastery, the host checks what they bring and sends
		# each player's event counts at the end (Phase 19); 8: weapon finishes in
		# configurations, and loadout changes in the lobby (Phase 20); 9: the mastery tiers
		# players state (mastery finishes), streak counts at the end (Phase 21); 10: the
		# match's weather, and the interactive environment's state (Phase 23); 11: five
		# bot difficulties, bot squads and personality variety (Phase 24)
## The most soldiers (players and bots) in one LAN match.
const MAX_SOLDIERS := 12
## "fill": bots take the places players don't; "none": players only.
const BOT_CHOICES := ["fill", "none"]
## The maps a match can be played on (map_catalog.gd).
const MapCatalog := preload("res://scripts/map_catalog.gd")
static var MAPS: Dictionary = MapCatalog.names()
## The countdown before a LAN match (seconds). Tests set it to 0.
static var countdown := MatchSettings.COUNTDOWN
const NAME_MAX := 16
## A client that connects must say hello within this many seconds.
const HELLO_TIMEOUT := 5.0
## The lobby's settings: everything the host chooses for the match.
const SETTING_KEYS := ["mode", "map", "team_size", "ffa_bots", "score_limit", "time_limit", "difficulty", "bots", "weather",
		"squads", "personalities"]
## Phase 24: bot squads on or off (team modes).
const SQUAD_CHOICES := ["on", "off"]
const Personality := preload("res://scripts/bot_personality.gd")

var network  # network_manager.gd

## The lobby as the host sends it:
## {host_name, state ("lobby" or "in_match"), settings, max_players, version,
##  players: [{id, name, team, host}] in joining order}
var lobby := {}
## Client: true once the host has let us in.
var joined := false
## Client: why the host ended our session (refused, closing), for the message.
var leave_reason := ""
## The last match configuration received (host and clients).
var last_match_config := {}
## Host: requests from clients that only the host may make (tests count them).
var refused_requests := 0
## Attachment entries the host dropped from players' hellos (unknown or incompatible).
var rejected_attachments := 0
## What this computer's weapons wear ({weapon id: config}), sent in the hello; the menu
## sets it from the profile before hosting or joining (Phase 16).
var my_attachments := {}

## This computer's sidearm (Phase 18); the menu sets it before hosting or joining.
var my_sidearm := "pistol"
## This computer's progression as stated to the host (Phase 19): {level, mastery:
## {weapon id: level}}. The menu sets it before hosting or joining.
var my_progress := {"level": 1, "mastery": {}, "tiers": []}
## Host: weapons and attachments refused because the player's stated level or mastery
## doesn't unlock them (Phase 19; for tests and the logs).
var refused_locked := 0
## Host: each player's stated progression (from their hello), to check later loadout
## changes against (Phase 20).
var _progress := {}
## Host: loadout changes refused because a match was running (Phase 20).
var refused_mid_match := 0

var _my_name := ""
var _my_primary := "rifle"


## A main weapon a player may bring: one of the game's primaries, else the rifle.
## (Unlocks are each computer's own progression: the menu only offers unlocked ones.)
static func clean_primary(id) -> String:
	return String(id) if id is String and String(id) in WeaponData.PRIMARIES else "rifle"


## A sidearm a player may bring (Phase 18): one of the game's sidearms, else the P9.
static func clean_sidearm(id) -> String:
	return String(id) if id is String and String(id) in WeaponData.SIDEARMS else "pistol"


## A player's stated progression, made safe (Phase 19): {level 1..max, mastery:
## {known weapon id: 1..max}}. It is the player's own computer's figure: the host can't
## check it against anything, only keep it in range and make what the player brings
## agree with it.
static func clean_progress(p) -> Dictionary:
	var out := {"level": 1, "mastery": {}, "tiers": {}}
	if not p is Dictionary:
		return out
	var lv = p.get("level", 1)
	out.level = clampi(int(lv) if (lv is int or lv is float) else 1, 1, Progression.max_level())
	var m = p.get("mastery", {})
	if m is Dictionary:
		for w in m:
			if out.mastery.size() >= 64:
				break
			var v = m[w]
			if w is String and WeaponData.WEAPONS.has(w) and (v is int or v is float):
				out.mastery[w] = clampi(int(v), 1, Progression.max_mastery())
	# Phase 21: the mastery tiers it states (they unlock mastery finishes): known ids only.
	out.tiers = Challenges.clean_tiers(p.get("tiers", []))
	return out


## What a player brings, checked against their stated progression (Phase 19): a locked
## primary or sidearm becomes the starter (AR-7, P9); locked attachments show the
## default. Returns {primary, sidearm, attachments, refused}.
static func allowed_loadout(primary: String, sidearm: String, configs: Dictionary, progress: Dictionary) -> Dictionary:
	var refused := 0
	var lv := int(progress.get("level", 1))
	var mastery: Dictionary = progress.get("mastery", {})
	if not Unlocks.weapon_unlocked(primary, lv):
		primary = "rifle"
		refused += 1
	if not Unlocks.weapon_unlocked(sidearm, lv):
		sidearm = "pistol"
		refused += 1
	var kept := Unlocks.filter_all(configs, lv, mastery, progress.get("tiers", {}))
	for w in configs:
		refused += (configs[w] as Dictionary).size() - (kept.get(w, {}) as Dictionary).size()
	return {"primary": primary, "sidearm": sidearm, "attachments": kept, "refused": refused}
var _pending := {}  # host: peer id -> seconds left to say hello


func _init() -> void:
	name = "Lobby"
	process_mode = Node.PROCESS_MODE_ALWAYS


# --- Helpers ------------------------------------------------------------------------

static func game_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", ""))


## A name safe to show: printable, trimmed, at most `max_len` characters.
static func clean_name(text: String, max_len := NAME_MAX) -> String:
	var out := ""
	for c in text.strip_edges():
		var code := c.unicode_at(0)
		if code >= 32 and code != 127:
			out += c
	return out.strip_edges().left(max_len).strip_edges()


static func default_settings() -> Dictionary:
	return {"mode": "tdm", "map": "compound", "team_size": 4, "ffa_bots": 5, "score_limit": 30,
			"time_limit": 600, "difficulty": BotSkill.DEFAULT, "bots": "fill", "weather": "map", "squads": "on",
			"personalities": "mixed"}


## Lobby settings from the single-player menu's (match_settings.gd) ones.
static func from_match_settings(m: Dictionary) -> Dictionary:
	var s := default_settings()
	var clean := MatchSettings.sanitize(m)
	s.mode = clean.mode
	s.map = clean.map
	s.team_size = int(clean.enemies) if int(clean.enemies) in MatchSettings.TEAM_SIZES else 4
	s.ffa_bots = int(clean.ffa_bots) if int(clean.ffa_bots) in MatchSettings.FFA_BOTS else 5
	s.score_limit = int(clean.score_limit)
	s.time_limit = int(clean.time_limit)
	s.difficulty = clean.difficulty
	s.bots = "fill"
	s.weather = String(clean.get("weather", "map"))
	s.squads = "on" if bool(clean.get("squads", true)) else "off"
	s.personalities = String(clean.get("personalities", "mixed"))
	var v := validate_settings(s)
	return v.settings if v.ok else default_settings()


## Checks a full set of lobby settings. {ok, settings (cleaned), error (for people)}.
## Every key must be present, known and one of the menu's choices.
static func validate_settings(d) -> Dictionary:
	var bad := func(why: String) -> Dictionary: return {"ok": false, "settings": {}, "error": why}
	if not d is Dictionary:
		return bad.call("Settings must be a dictionary.")
	for key in d:
		if not key in SETTING_KEYS:
			return bad.call("Unknown setting: %s." % str(key))
	for key in SETTING_KEYS:
		if not d.has(key):
			return bad.call("Missing setting: %s." % key)
	for key in ["mode", "map", "difficulty", "bots", "weather", "squads", "personalities"]:
		if not d[key] is String:
			return bad.call("Bad value for %s." % key)
	for key in ["team_size", "ffa_bots", "score_limit", "time_limit"]:
		var v = d[key]
		if not (v is int or (v is float and v == floorf(v))):
			return bad.call("Bad value for %s." % key)
	var s := {"mode": String(d.mode), "map": String(d.map), "team_size": int(d.team_size),
			"ffa_bots": int(d.ffa_bots), "score_limit": int(d.score_limit), "time_limit": int(d.time_limit),
			"difficulty": String(d.difficulty), "bots": String(d.bots), "weather": String(d.weather),
			"squads": String(d.squads), "personalities": String(d.personalities)}
	if s.mode not in MatchSettings.MODES:
		return bad.call("Unknown game mode.")
	if not MAPS.has(s.map):
		return bad.call("Unknown map.")
	if s.team_size not in MatchSettings.TEAM_SIZES:
		return bad.call("Team size must be one of %s." % str(MatchSettings.TEAM_SIZES))
	if s.ffa_bots not in MatchSettings.FFA_BOTS:
		return bad.call("Bot count must be one of %s." % str(MatchSettings.FFA_BOTS))
	if s.score_limit not in MatchSettings.SCORE_LIMITS[s.mode]:
		return bad.call("That score limit isn't available for this mode.")
	if s.time_limit not in MatchSettings.TIME_LIMITS:
		return bad.call("That time limit isn't available.")
	if not BotSkill.is_level(s.difficulty):
		return bad.call("Unknown bot difficulty.")
	s.difficulty = BotSkill.normalize(s.difficulty)  # (Phase 24: a pre-Phase 24 name is mapped)
	if s.bots not in BOT_CHOICES:
		return bad.call("Bots must be one of %s." % str(BOT_CHOICES))
	if s.weather != "map" and not Weather.has(s.weather):
		return bad.call("Unknown weather.")
	if s.squads not in SQUAD_CHOICES:
		return bad.call("Squads must be on or off.")
	if s.personalities not in Personality.VARIETY:
		return bad.call("Unknown bot personality setting.")
	return {"ok": true, "settings": s, "error": ""}


## The bots a match gets, as their teams, for `s` (lobby settings) and the players
## (with their teams). Team deathmatch: each team is topped up to team_size. Free-for-
## all: ffa_bots bots, each on its own team after the players'. None with "bots" off.
static func bot_plan(s: Dictionary, the_players: Array) -> Array:
	var out := []
	if s.get("bots", "fill") == "none":
		return out
	if MatchSettings.is_team_mode(String(s.mode)):
		for team in [0, 1]:
			var humans := the_players.filter(func(p: Dictionary) -> bool: return int(p.team) == team).size()
			for i in maxi(int(s.team_size) - humans, 0):
				out.append(team)
	else:
		var next := 0
		for p in the_players:
			next = maxi(next, int(p.team) + 1)
		for i in int(s.ffa_bots):
			out.append(next + i)
	return out


## Whether the players and the bots `s` adds fit in one match: "" or why not.
static func fits(s: Dictionary, the_players: Array) -> String:
	if MatchSettings.is_team_mode(String(s.mode)) and int(s.team_size) * 2 < the_players.size():
		return "Too many players for %dv%d." % [s.team_size, s.team_size]
	var total := the_players.size() + bot_plan(s, the_players).size()
	if total > MAX_SOLDIERS:
		return "Too many soldiers: %d players and %d bots (at most %d in a match). Choose fewer bots." % [
				the_players.size(), total - the_players.size(), MAX_SOLDIERS]
	return ""


## The single-player match settings (match_settings.gd) for a lobby's settings: the
## host's match is built from these.
static func to_match_settings(s: Dictionary) -> Dictionary:
	return {"mode": s.mode, "allies": int(s.team_size) - 1, "enemies": int(s.team_size), "ffa_bots": int(s.ffa_bots),
			"score_limit": int(s.score_limit), "time_limit": int(s.time_limit), "difficulty": s.difficulty,
			"player_plays": true, "map": String(s.get("map", "compound")), "countdown": countdown,
			"weather": String(s.get("weather", "map")), "squads": String(s.get("squads", "on")) == "on",
			"personalities": String(s.get("personalities", "mixed")),
			"bot_skill_at": -1.0}  # (Phase 24: adaptive difficulty never applies to a LAN match)


func is_host() -> bool:
	return network != null and network.is_host()


func players() -> Array:
	return lobby.get("players", [])


func settings() -> Dictionary:
	return lobby.get("settings", {})


func in_match() -> bool:
	return lobby.get("state", "") == "in_match"


func max_players() -> int:
	return int(lobby.get("max_players", 0))


## How many people the chosen settings fit: a team deathmatch is two teams of
## team_size; free-for-all fits up to max_players.
func capacity() -> int:
	var s := settings()
	if s.is_empty():
		return max_players()
	if MatchSettings.is_team_mode(String(s.mode)):
		return mini(int(s.team_size) * 2, max_players())
	return max_players()


## Bots the match would get with the current players.
func bot_count() -> int:
	var s := settings()
	return 0 if s.is_empty() else bot_plan(s, players()).size()


func reset() -> void:
	lobby = {}
	joined = false
	_pending.clear()
	_progress.clear()
	changed.emit()


# --- Host ---------------------------------------------------------------------------

func open_as_host(player_name: String, start_settings: Dictionary, primary := "rifle") -> void:
	_my_primary = clean_primary(primary)
	_my_name = clean_name(player_name)
	if _my_name.is_empty():
		_my_name = "Host"
	var v := validate_settings(start_settings)
	leave_reason = ""
	refused_requests = 0
	lobby = {"host_name": _my_name, "state": "lobby", "settings": v.settings if v.ok else default_settings(),
			"max_players": network.max_players, "version": game_version(),
			"players": [_host_entry()]}
	joined = true
	changed.emit()


## What discovery tells people looking for games.
func discovery_info() -> Dictionary:
	var s := settings()
	return {"name": String(lobby.get("host_name", "")), "port": network.game_port, "players": players().size(),
			"max_players": max_players(), "mode": s.get("mode", "tdm"), "map": s.get("map", "compound"),
			"state": lobby.get("state", "lobby"), "version": game_version()}


func on_peer_connected(id: int) -> void:
	_pending[id] = HELLO_TIMEOUT


func on_peer_disconnected(id: int) -> void:
	_pending.erase(id)
	var who := _find(id)
	if who.is_empty():
		return
	players().erase(who)
	_assign_teams()
	_broadcast()
	_say("%s left the game." % who.name)


## The host changes settings: `changes` are merged into the current ones, and the
## whole set must be valid. Returns "" or why it was refused.
func set_settings(changes: Dictionary) -> String:
	if not is_host():
		return "Only the host can change the match settings."
	if in_match():
		return "Wait for the match to end."
	var merged := settings().duplicate()
	merged.merge(changes, true)
	var v := validate_settings(merged)
	if not v.ok:
		return v.error
	# Checked with the teams the new mode gives (after a free-for-all, everyone is
	# still on their own team until the new settings are taken).
	var why := fits(v.settings, with_teams(players(), String(v.settings.mode)))
	if why != "":
		return why
	lobby.settings = v.settings
	_assign_teams()
	_broadcast()
	return ""


## The host starts the match. Returns "" or why it can't start.
func start_match() -> String:
	if not is_host():
		return "Only the host can start the match."
	if in_match():
		return "A match is already running."
	if not _pending.is_empty():
		return "Wait: someone is still joining."
	var v := validate_settings(settings())
	if not v.ok:
		return v.error
	var peers: Array = Array(multiplayer.get_peers())
	for p in players():
		if int(p.id) != 1 and int(p.id) not in peers:
			return "%s isn't connected any more." % p.name
	if players().is_empty() or players().size() > capacity():
		return "There are more players than places in this match."
	var why := fits(v.settings, players())
	if why != "":
		return why
	var config := {"match_id": "%08x%08x" % [randi(), randi()], "protocol": PROTOCOL, "map": v.settings.map,
			"settings": v.settings, "match_settings": to_match_settings(v.settings),
			"players": players().duplicate(true), "bots": bot_plan(v.settings, players())}
	lobby.state = "in_match"
	_broadcast()
	_match_start.rpc(config)
	_receive_match(config)
	return ""


## The host's match ended (or it went back to the lobby): everyone returns to the lobby.
func end_match() -> void:
	if not is_host() or not in_match():
		return
	lobby.state = "lobby"
	_broadcast()
	_finish_match.rpc()
	match_finished.emit()


func announce_closing() -> void:
	if is_host():
		_closing.rpc("The host closed the game.")


func _process(delta: float) -> void:
	if _pending.is_empty() or not is_host():
		return
	for id in _pending.keys():
		_pending[id] -= delta
		if _pending[id] <= 0.0:
			_pending.erase(id)
			network.drop_peer(id)  # connected but never said hello: not Iron Line


func _find(id: int) -> Dictionary:
	for p in players():
		if int(p.id) == id:
			return p
	return {}


## Teams by joining order: alternate in a team deathmatch (the host on Iron); everyone
## alone in free-for-all.
func _assign_teams() -> void:
	var list := players()
	var placed := with_teams(list, String(settings().get("mode", "tdm")))
	for i in list.size():
		list[i].team = placed[i].team


## A copy of `the_players` with the teams `mode` gives them: alternating in team
## deathmatch, each on their own in free-for-all.
static func with_teams(the_players: Array, mode: String) -> Array:
	var out := []
	for i in the_players.size():
		var p: Dictionary = the_players[i].duplicate()
		p.team = i % 2 if MatchSettings.is_team_mode(String(mode)) else i
		out.append(p)
	return out


func _unique_name(wanted: String) -> String:
	var taken := players().map(func(p: Dictionary) -> String: return String(p.name).to_lower())
	if wanted.to_lower() not in taken:
		return wanted
	for n in range(2, 99):
		var candidate := "%s %d" % [wanted.left(NAME_MAX - 3), n]
		if candidate.to_lower() not in taken:
			return candidate
	return wanted


## Host: removes a player with a message (e.g. a match they couldn't load).
func kick(id: int, reason: String) -> void:
	if is_host():
		_refuse(id, reason)
		# Out of the lobby now: a computer that crashed would otherwise stay listed
		# until ENet's timeout (up to 10 s), and the next match would plan for it.
		on_peer_disconnected(id)


func _refuse(id: int, reason: String) -> void:
	_pending.erase(id)
	_refused.rpc_id(id, reason)
	# Give the message a moment to arrive, then disconnect.
	get_tree().create_timer(0.2, true, false, true).timeout.connect(func() -> void:
		if network != null and network.is_host():
			network.drop_peer(id))


func _broadcast() -> void:
	if is_host():
		_state.rpc(lobby)
		changed.emit()


func _say(text: String) -> void:
	if is_host():
		_notice.rpc(text)
	notice.emit(text)


# --- Client -------------------------------------------------------------------------

## Phase 20: this player picked another loadout in the lobby. The host checks it like
## a hello (compatibility, then the stated progression) and tells everyone; a client
## asks the host. Only between matches: a match keeps the loadouts it started with.
func change_loadout(primary: String, sidearm: String, configs: Dictionary) -> void:
	_my_primary = clean_primary(primary)
	my_sidearm = clean_sidearm(sidearm)
	my_attachments = configs.duplicate(true)
	if in_match():
		return
	if is_host():
		var me := _find(1)
		if not me.is_empty():
			me.merge(_host_entry(), true)
			_broadcast()
	elif joined:
		_change_loadout.rpc_id(1, {"primary": _my_primary, "sidearm": my_sidearm, "attachments": my_attachments})


@rpc("any_peer", "reliable")
func _change_loadout(info) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	var entry := _find(id)
	if entry.is_empty() or not info is Dictionary:
		return
	if in_match():
		refused_mid_match += 1
		return
	var att := AttachmentCatalog.clean_all(info.get("attachments", {}))
	rejected_attachments += int(att.rejected)
	var allowed := allowed_loadout(clean_primary(info.get("primary")), clean_sidearm(info.get("sidearm")), att.configs,
			_progress.get(id, {"level": 1, "mastery": {}}))
	refused_locked += int(allowed.refused)
	entry.primary = allowed.primary
	entry.sidearm = allowed.sidearm
	entry.attachments = allowed.attachments
	_broadcast()


## The host's own lobby entry, checked the same way as everyone's (Phase 19).
func _host_entry() -> Dictionary:
	var progress := clean_progress(my_progress)
	var allowed := allowed_loadout(_my_primary, clean_sidearm(my_sidearm), AttachmentCatalog.clean_all(my_attachments).configs, progress)
	return {"id": 1, "name": _my_name, "team": 0, "host": true, "primary": allowed.primary, "sidearm": allowed.sidearm,
			"attachments": allowed.attachments, "level": int(progress.level)}


func prepare_as_client(player_name: String, primary := "rifle") -> void:
	_my_primary = clean_primary(primary)
	_my_name = clean_name(player_name)
	if _my_name.is_empty():
		_my_name = "Player"
	lobby = {}
	joined = false
	leave_reason = ""


func send_hello() -> void:
	_hello.rpc_id(1, {"game": GAME_ID, "protocol": PROTOCOL, "version": game_version(), "name": _my_name,
			"primary": _my_primary, "sidearm": clean_sidearm(my_sidearm), "attachments": my_attachments,
			"progress": my_progress})


## Asks the host to change settings: the host refuses (only it may), and says so.
func request_settings(changes: Dictionary) -> void:
	if is_host():
		set_settings(changes)
	else:
		_request_settings.rpc_id(1, changes)


## Asks the host to start: refused unless we are the host.
func request_start() -> void:
	if is_host():
		start_match()
	else:
		_request_start.rpc_id(1)


# --- Messages -------------------------------------------------------------------------

@rpc("any_peer", "reliable")
func _hello(info) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _pending.has(id):
		return  # already in, or unknown
	if not info is Dictionary or info.get("game") != GAME_ID:
		_refuse(id, "That isn't an Iron Line game.")
		return
	var protocol = info.get("protocol")
	if not (protocol is int or protocol is float) or int(protocol) != PROTOCOL or info.get("version") != game_version():
		_refuse(id, "Different game versions: the host has %s, you have %s. Update both to the same version." % [
				game_version(), str(info.get("version", "?"))])
		return
	if in_match():
		_refuse(id, "A match is in progress. Join again when it ends.")
		return
	if not fits(settings(), players() + [{"id": id, "team": players().size() % 2 if MatchSettings.is_team_mode(String(settings().get("mode", ""))) else players().size()}]).is_empty():
		_refuse(id, "The match is full: the host's settings leave no place for another player.")
		return
	if players().size() >= max_players():
		_refuse(id, "The game is full: the lobby has room for %d players." % max_players())
		return
	var player_name := clean_name(String(info.get("name", ""))) if info.get("name") is String else ""
	if player_name.is_empty():
		player_name = "Player"
	player_name = _unique_name(player_name)
	_pending.erase(id)
	# Attachments: only what exists and fits; the rest shows as the default (Phase 16).
	var att := AttachmentCatalog.clean_all(info.get("attachments", {}))
	rejected_attachments += int(att.rejected)
	# Phase 19: only what the player's stated progression unlocks.
	var progress := clean_progress(info.get("progress"))
	_progress[id] = progress
	var allowed := allowed_loadout(clean_primary(info.get("primary")), clean_sidearm(info.get("sidearm")), att.configs, progress)
	refused_locked += int(allowed.refused)
	players().append({"id": id, "name": player_name, "team": 0, "host": false,
			"primary": allowed.primary, "sidearm": allowed.sidearm, "attachments": allowed.attachments,
			"level": int(progress.level)})
	_assign_teams()
	_broadcast()
	_say("%s joined." % player_name)


@rpc("any_peer", "reliable")
func _request_settings(_changes) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	refused_requests += 1
	_notice.rpc_id(id, "Only the host can change the match settings.")


@rpc("any_peer", "reliable")
func _request_start() -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	refused_requests += 1
	_notice.rpc_id(id, "Only the host can start the match.")


@rpc("authority", "reliable")
func _state(new_lobby) -> void:
	if is_host() or not new_lobby is Dictionary:
		return
	if not (new_lobby.get("players") is Array and new_lobby.get("settings") is Dictionary):
		return
	var first := not joined
	lobby = new_lobby
	joined = true
	changed.emit()
	if first:
		notice.emit("Joined %s's game." % String(lobby.get("host_name", "?")))


@rpc("authority", "reliable")
func _notice(text) -> void:
	if text is String:
		notice.emit(clean_name(text, 160))


@rpc("authority", "reliable")
func _refused(reason) -> void:
	leave_reason = clean_name(String(reason), 200) if reason is String else "The host refused the connection."


@rpc("authority", "reliable")
func _closing(reason) -> void:
	leave_reason = clean_name(String(reason), 200) if reason is String else "The host closed the game."


@rpc("authority", "reliable")
func _match_start(config) -> void:
	if is_host() or not config is Dictionary:
		return
	if not validate_settings(config.get("settings")).ok:
		return
	_receive_match(config)


@rpc("authority", "reliable")
func _finish_match() -> void:
	if not is_host():
		match_finished.emit()


func _receive_match(config: Dictionary) -> void:
	last_match_config = config
	match_starting.emit(config)
