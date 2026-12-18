## Finding LAN games without a server: a query and reply over UDP.
##
## - A host listens on the discovery port (7778 by default) and answers each valid
##   query with a short description of its lobby, sent back to whoever asked.
## - A client looking for games sends a query every second to the broadcast address
##   255.255.255.255, to each local network's broadcast address, and to this computer
##   (a host on the same PC), and lists the hosts that answer. A host that stops
##   answering disappears after STALE_AFTER seconds.
##
## Packets are small JSON objects. Anything that isn't exactly what's expected (too
## big, not JSON, another game, another protocol, wrong types or ranges) is ignored.
## The host's address is taken from where its reply came from, never from the packet.
extends Node

const LanLobby := preload("res://scripts/lan_lobby.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")

## The list of games found changed.
signal games_changed

const GAME_ID := "iron-line"
const PROTOCOL := 1
const MAX_PACKET := 512
const QUERY_INTERVAL := 1.0
const STALE_AFTER := 4.0
const NAME_MAX := 24

var discovery_port := 7778
## Also ask this computer (127.0.0.1): finds a host running on the same PC.
var query_localhost := true
## Also ask the broadcast addresses (the local network). Tests on one machine may turn it off.
var query_broadcast := true

## Found games, by "ip:port": {address, port, name, players, max_players, mode, map,
## state, version, protocol, seen (seconds, engine time)}.
var games := {}

var _socket: PacketPeerUDP
var _mode := ""  # "", "answer" (host) or "browse" (client)
var _info_provider: Callable
var _query_left := 0.0
var _clock := 0.0
## Counters, for tests and diagnostics.
var queries_answered := 0
var packets_ignored := 0


func _init() -> void:
	name = "Discovery"
	process_mode = Node.PROCESS_MODE_ALWAYS


# --- Packets ---------------------------------------------------------------------

static func make_query() -> PackedByteArray:
	return JSON.stringify({"g": GAME_ID, "p": PROTOCOL, "t": "query"}).to_utf8_buffer()


## True if `bytes` is a valid discovery query.
static func is_query(bytes: PackedByteArray) -> bool:
	var d := _decode(bytes)
	return not d.is_empty() and d.get("t") == "query"


## The reply a host sends: only what the list needs.
static func make_reply(info: Dictionary) -> PackedByteArray:
	var d := {"g": GAME_ID, "p": PROTOCOL, "t": "game",
		"name": String(info.get("name", "")).left(NAME_MAX),
		"port": int(info.get("port", 0)),
		"players": int(info.get("players", 0)),
		"max_players": int(info.get("max_players", 0)),
		"mode": String(info.get("mode", "")),
		"map": String(info.get("map", "")),
		"state": String(info.get("state", "")),
		"version": String(info.get("version", "")).left(16)}
	return JSON.stringify(d).to_utf8_buffer()


## A validated reply as a dictionary, or {} if it isn't a valid one.
static func parse_reply(bytes: PackedByteArray) -> Dictionary:
	var d := _decode(bytes)
	if d.is_empty() or d.get("t") != "game":
		return {}
	for key in ["name", "mode", "map", "state", "version"]:
		if not d.get(key) is String:
			return {}
	for key in ["port", "players", "max_players"]:
		var v = d.get(key)
		if not (v is float or v is int) or float(v) != floorf(float(v)):
			return {}
	var port := int(d.port)
	var players := int(d.players)
	var max_players := int(d.max_players)
	if port < 1 or port > 65535 or max_players < 1 or max_players > 64 or players < 0 or players > max_players:
		return {}
	if String(d.mode) not in MatchSettings.MODES or not LanLobby.MAPS.has(String(d.map)):
		return {}
	if String(d.state) not in ["lobby", "in_match"] or String(d.version).length() > 16:
		return {}
	var game_name := LanLobby.clean_name(String(d.name), NAME_MAX)
	if game_name.is_empty():
		return {}
	return {"name": game_name, "port": port, "players": players, "max_players": max_players,
			"mode": String(d.mode), "map": String(d.map), "state": String(d.state), "version": String(d.version)}


## The packet as a dictionary if it is Iron Line's, of our protocol and small; else {}.
static func _decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty() or bytes.size() > MAX_PACKET:
		return {}
	var text := bytes.get_string_from_utf8()
	if text.is_empty() or not text.begins_with("{"):
		return {}
	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary:
		return {}
	var d: Dictionary = parsed
	if d.get("g") != GAME_ID:
		return {}
	var p = d.get("p")
	if not (p is float or p is int) or int(p) != PROTOCOL:
		return {}
	return d


# --- Host: answering --------------------------------------------------------------

## Answers queries with `info_provider.call()` (a dictionary for make_reply()).
func start_answering(info_provider: Callable) -> Error:
	stop()
	_socket = PacketPeerUDP.new()
	var err := _socket.bind(discovery_port)
	if err != OK:
		_socket = null
		return err  # the game can still be joined by address
	_info_provider = info_provider
	_mode = "answer"
	return OK


# --- Client: browsing -------------------------------------------------------------

func start_browsing() -> Error:
	stop()
	_socket = PacketPeerUDP.new()
	_socket.set_broadcast_enabled(true)
	var err := _socket.bind(0)  # any free port: replies come back here
	if err != OK:
		_socket = null
		return err
	_mode = "browse"
	_query_left = 0.0
	return OK


## Sends a query right away (the Refresh button).
func refresh() -> void:
	if _mode == "browse":
		_query_left = 0.0


func is_browsing() -> bool:
	return _mode == "browse"


func is_answering() -> bool:
	return _mode == "answer"


func stop() -> void:
	if _socket != null:
		_socket.close()
	_socket = null
	_mode = ""
	if not games.is_empty():
		games.clear()
		games_changed.emit()


## Where queries go: the general broadcast address, each local network's broadcast
## address (assuming the usual /24 home network), and this computer.
func query_targets() -> Array:
	var out := []
	if query_broadcast:
		out.append("255.255.255.255")
		for a in IP.get_local_addresses():
			if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
				var parts := a.split(".")
				var b := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
				if b not in out:
					out.append(b)
	if query_localhost:
		out.append("127.0.0.1")
	return out


func _process(delta: float) -> void:
	_clock += delta
	if _socket == null:
		return
	if _mode == "browse":
		_query_left -= delta
		if _query_left <= 0.0:
			_query_left = QUERY_INTERVAL
			var q := make_query()
			for target in query_targets():
				_socket.set_dest_address(target, discovery_port)
				_socket.put_packet(q)  # a refused broadcast is fine: the others still go
	while _socket != null and _socket.get_available_packet_count() > 0:
		var bytes := _socket.get_packet()
		var ip := _socket.get_packet_ip()
		var from_port := _socket.get_packet_port()
		if _mode == "answer":
			_answer(bytes, ip, from_port)
		else:
			_take_reply(bytes, ip)
	if _mode == "browse":
		_drop_stale()


func _answer(bytes: PackedByteArray, ip: String, port: int) -> void:
	if not is_query(bytes) or ip.is_empty() or port <= 0:
		packets_ignored += 1
		return
	var info: Dictionary = _info_provider.call()
	_socket.set_dest_address(ip, port)
	_socket.put_packet(make_reply(info))
	queries_answered += 1


func _take_reply(bytes: PackedByteArray, ip: String) -> void:
	var game := parse_reply(bytes)
	if game.is_empty() or ip.is_empty():
		packets_ignored += 1
		return
	# The same host can answer on several addresses (127.0.0.1 and its LAN address).
	var key := "%s:%d" % [ip, int(game.port)]
	game.address = ip
	game.seen = _clock
	var changed := not games.has(key) or _differs(games[key], game)
	games[key] = game
	if changed:
		games_changed.emit()


func _differs(a: Dictionary, b: Dictionary) -> bool:
	for k in ["name", "players", "max_players", "mode", "map", "state", "version"]:
		if a.get(k) != b.get(k):
			return true
	return false


func _drop_stale() -> void:
	var gone := []
	for key in games:
		if _clock - float(games[key].seen) > STALE_AFTER:
			gone.append(key)
	for key in gone:
		games.erase(key)
	if not gone.is_empty():
		games_changed.emit()


## The found games for a list: one entry per host, sorted by name. A host seen on
## both 127.0.0.1 and its LAN address is listed once, by its LAN address.
func game_list() -> Array:
	var by_host := {}
	for key in games:
		var g: Dictionary = games[key]
		var id := "%s|%d|%s" % [g.name, int(g.port), g.version]
		if not by_host.has(id) or String(by_host[id].address).begins_with("127."):
			by_host[id] = g
	var out := by_host.values()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.name) < String(b.name))
	return out
