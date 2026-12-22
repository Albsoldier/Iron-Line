## The LAN session: hosts or joins a game with ENet (Godot's high-level multiplayer),
## tracks the connection, and reports peers arriving and leaving, failures and the
## host shutting down. The lobby (lan_lobby.gd) and discovery (lan_discovery.gd)
## are its children.
##
## The host is peer 1 and the only one that may become the gameplay authority;
## clients never run a match of their own. Single player never creates this node and
## keeps Godot's offline peer.
##
## LAN play is for the Windows (desktop) build. The browser can't open UDP sockets,
## so this refuses to start there (`is_supported()`).
extends Node

const LanLobby := preload("res://scripts/lan_lobby.gd")
const LanDiscovery := preload("res://scripts/lan_discovery.gd")

## The session changed state (see Status).
signal status_changed(status: int)
## A client finished connecting at the transport level (host only).
signal peer_joined(id: int)
signal peer_left(id: int)
## Joining didn't work: no answer, refused, wrong address. `reason` is for the player.
signal connection_failed(reason: String)
## The session ended: we left, or the host closed or dropped. `reason` is for the player.
signal session_ended(reason: String)

enum Status { OFFLINE, HOSTING, CONNECTING, CONNECTED }

const DEFAULT_GAME_PORT := 7777
const DEFAULT_DISCOVERY_PORT := 7778
const DEFAULT_MAX_PLAYERS := 10
const MAX_PLAYERS_LIMIT := 16
## Seconds to wait for a host to answer a join.
const CONNECT_TIMEOUT := 6.0
## Milliseconds without hearing from the other side before ENet gives up (LAN): 6 to
## 10 s. Long enough to ride out a 3 s interruption (a Wi-Fi hiccup; with 4 s, a 3 s
## outage dropped players). A game that closes normally says goodbye and is noticed
## at once (shutdown_now()); only a crashed or unplugged computer takes this long.
## Measured in docs/PHASE_8_WINDOWS_RELEASE.md (tools/lan_net_bench.gd).
const PEER_TIMEOUT_MIN_MS := 6000
const PEER_TIMEOUT_MS := 10000
## How often ENet re-measures the connection for its throttle (its default).
const THROTTLE_INTERVAL_MS := 5000

## Ports and size: change them before hosting or joining. The command line can set
## the ports too: `-- --iron-line-port=7777 --iron-line-discovery-port=7778`.
var game_port := DEFAULT_GAME_PORT
var discovery_port := DEFAULT_DISCOVERY_PORT
var max_players := DEFAULT_MAX_PLAYERS
## Player snapshots per second during a LAN match (host). `--iron-line-snapshot-rate=N`.
var snapshot_rate := 20.0

var status := Status.OFFLINE
## The address we joined (client), for messages.
var joined_address := ""
var lobby: LanLobby
var discovery: LanDiscovery

var _peer: MultiplayerPeer
var _connect_left := 0.0
var _ending := false


## True where LAN play can work: desktop builds with ENet.
static func is_supported() -> bool:
	return not OS.has_feature("web") and ClassDB.class_exists("ENetMultiplayerPeer")


func _init() -> void:
	name = "Network"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_read_command_line()


func _ready() -> void:
	lobby = LanLobby.new()
	lobby.network = self
	add_child(lobby)
	discovery = LanDiscovery.new()
	discovery.discovery_port = discovery_port
	add_child(discovery)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	if status != Status.OFFLINE:
		_close_peer()


func _read_command_line() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--iron-line-port="):
			var p := int(arg.get_slice("=", 1))
			if p > 0 and p < 65536:
				game_port = p
		elif arg.begins_with("--iron-line-discovery-port="):
			var p := int(arg.get_slice("=", 1))
			if p > 0 and p < 65536:
				discovery_port = p
		elif arg.begins_with("--iron-line-snapshot-rate="):
			snapshot_rate = clampf(float(arg.get_slice("=", 1)), 5.0, 60.0)


# --- Reading ---------------------------------------------------------------------

func is_host() -> bool:
	return status == Status.HOSTING


func is_client() -> bool:
	return status == Status.CONNECTING or status == Status.CONNECTED


func is_online() -> bool:
	return status != Status.OFFLINE


## This machine's peer id (1 on the host), or 0 offline.
func my_id() -> int:
	return multiplayer.get_unique_id() if status in [Status.HOSTING, Status.CONNECTED] else 0


## The other peers we're connected to (the host sees every client; a client sees the host).
func peer_ids() -> Array:
	return Array(multiplayer.get_peers()) if is_online() else []


## This computer's IPv4 addresses on the local network, to tell friends where to join.
static func local_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	out.sort()
	return out


## "192.168.1.20", "192.168.1.20:7777", "localhost" or "my-pc:7777" ->
## {host, port}; {} if it isn't a usable address.
static func parse_address(text: String, default_port: int) -> Dictionary:
	var t := text.strip_edges()
	if t.is_empty() or t.length() > 253:
		return {}
	var host := t
	var port := default_port
	if t.count(":") == 1:  # host:port (an IPv6 address has several colons)
		host = t.get_slice(":", 0)
		var p := t.get_slice(":", 1)
		if not p.is_valid_int() or int(p) < 1 or int(p) > 65535:
			return {}
		port = int(p)
	if host.is_valid_ip_address():
		return {"host": host, "port": port}
	var name_ok := RegEx.create_from_string("^[A-Za-z0-9]([A-Za-z0-9-]{0,62})(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,62}))*$")
	if name_ok.search(host) == null or host.is_valid_float():
		return {}
	return {"host": host, "port": port}


# --- Hosting and joining -----------------------------------------------------------

## Starts hosting on `game_port` for up to `max_players` players (the host included).
## Returns OK, or an error if LAN play isn't available or the port is taken.
func host(player_name: String, settings: Dictionary, primary := "rifle") -> Error:
	if not is_supported():
		return ERR_UNAVAILABLE
	if is_online():
		return ERR_ALREADY_IN_USE
	max_players = clampi(max_players, 2, MAX_PLAYERS_LIMIT)
	var peer: Object = ClassDB.instantiate("ENetMultiplayerPeer")
	# One more connection than places, so a player who finds the game full is told
	# so by the lobby instead of getting no answer.
	var err: Error = peer.create_server(game_port, max_players)
	if err != OK:
		return err
	_peer = peer
	multiplayer.multiplayer_peer = peer
	_set_status(Status.HOSTING)
	lobby.open_as_host(player_name, settings, primary)
	discovery.discovery_port = discovery_port
	discovery.start_answering(lobby.discovery_info)
	return OK


## Joins the game at `address` ("192.168.1.20", "host:port"). The result comes later:
## the lobby fills in, or `connection_failed` is emitted.
func join(address: String, player_name: String, primary := "rifle") -> Error:
	if not is_supported():
		return ERR_UNAVAILABLE
	if is_online():
		return ERR_ALREADY_IN_USE
	var target := parse_address(address, game_port)
	if target.is_empty():
		return ERR_INVALID_PARAMETER
	var peer: Object = ClassDB.instantiate("ENetMultiplayerPeer")
	var err: Error = peer.create_client(String(target.host), int(target.port))
	if err != OK:
		return err
	_peer = peer
	joined_address = "%s:%d" % [target.host, target.port]
	multiplayer.multiplayer_peer = peer
	lobby.prepare_as_client(player_name, primary)
	_connect_left = CONNECT_TIMEOUT
	_set_status(Status.CONNECTING)
	return OK


## Leaves the session. The host tells everyone the game is closing first.
func leave(reason := "You left the game.") -> void:
	if not is_online() or _ending:
		return
	_ending = true
	if is_host():
		lobby.announce_closing()
		# Let the goodbye reach the clients before the connection closes.
		await get_tree().create_timer(0.15, true, false, true).timeout
	_close_peer()
	_ending = false
	session_ended.emit(reason)


## The game is closing: no time to wait. The host's goodbye is sent at once (so the
## others see "The host closed the game." instead of waiting for a timeout), then
## the connection closes, which also tells the host a client left.
func shutdown_now() -> void:
	if not is_online():
		return
	if is_host():
		lobby.announce_closing()
	if _peer != null and "host" in _peer and _peer.host != null:
		_peer.host.flush()
	_close_peer()


## Disconnects one client (the host refusing or removing a player).
func drop_peer(id: int) -> void:
	if is_host() and id in multiplayer.get_peers():
		(_peer as Object).disconnect_peer(id)


func _close_peer() -> void:
	discovery.stop()
	lobby.reset()
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	joined_address = ""
	_set_status(Status.OFFLINE)


func _set_status(s: Status) -> void:
	if status == s:
		return
	status = s
	status_changed.emit(s)


func _process(delta: float) -> void:
	if status == Status.CONNECTING:
		_connect_left -= delta
		if _connect_left <= 0.0:
			_fail("No answer from %s. Check the address, that the host is in its lobby, and that Windows Firewall allows Iron Line on private networks." % joined_address)


# --- Events ----------------------------------------------------------------------

## A LAN drops a dead peer after a few seconds instead of ENet's default 30.
## And ENet's packet throttle is held at full: by default, when the measured round trip
## jumps (a busy PC, busy Wi-Fi), ENet drops a share of unreliable packets, up to all of
## them for a while. Here those are the snapshots and the movement commands, each
## superseding the last, at about 25 KB/s a player: dropping them saves nothing on a LAN
## and makes players jump or stall (it made lan_sync_test.gd fail on busy machines).
func _short_timeout(id: int) -> void:
	var p: Object = (_peer as Object).get_peer(id) if _peer != null else null
	if p != null:
		p.set_timeout(32, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MS)
		p.throttle_configure(THROTTLE_INTERVAL_MS, 2, 0)  # (never slows down: deceleration 0)


func _on_peer_connected(id: int) -> void:
	if is_host():
		_short_timeout(id)
		peer_joined.emit(id)
		lobby.on_peer_connected(id)


func _on_peer_disconnected(id: int) -> void:
	if is_host():
		lobby.on_peer_disconnected(id)
		peer_left.emit(id)


func _on_connected() -> void:
	if status != Status.CONNECTING:
		return
	_short_timeout(1)
	_set_status(Status.CONNECTED)
	lobby.send_hello()


func _on_connection_failed() -> void:
	if status == Status.CONNECTING:
		_fail("Couldn't connect to %s. Check the address, that the host's lobby is still open, and that Windows Firewall allows Iron Line on private networks on both computers." % joined_address)


func _on_server_disconnected() -> void:
	if not is_client():
		return
	var reason := lobby.leave_reason if lobby.leave_reason != "" else "Lost the connection to the host."
	if not lobby.joined:
		_fail(reason)  # refused before getting in (full, match running, other version)
		return
	_close_peer()
	session_ended.emit(reason)


## A join that didn't work, or was refused by the host.
func _fail(reason: String) -> void:
	_close_peer()
	connection_failed.emit(reason)
