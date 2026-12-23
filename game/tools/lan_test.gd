## Headless test of LAN hosting, joining, discovery and the lobby, run in CI:
##   godot --headless --path game --script res://tools/lan_test.gd
## Real ENet and UDP on this computer (127.0.0.1): one host and several clients run in
## this process, each in its own multiplayer branch, as if on separate computers.
## lan_process_test.gd does the same with a second Godot process.
## Uses ports 27770-27799 so it doesn't disturb a real game.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const NetworkManager := preload("res://scripts/network_manager.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const LanDiscovery := preload("res://scripts/lan_discovery.gd")

const PORT := 27771
const DISCOVERY_PORT := 27772

var _failed := false
var _count := 0


func _initialize() -> void:
	load("res://scripts/lan_lobby.gd").countdown = 0  # (no "get ready" countdown: these tests fire at once)
	Settings.file = "user://test_lan_settings.cfg"
	Profile.file = "user://test_lan_profile.json"
	for path in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_addresses()
	_settings_validation()
	_discovery_packets()
	await _sessions()
	await _full_and_failures()
	await _discovery_on_this_computer()
	await _menus_and_match_start()
	print("")
	if _failed:
		print("LAN TEST FAILED")
		quit(1)
	else:
		print("lan test passed: %d checks" % _count)
		quit(0)


# --- Peers in one process --------------------------------------------------------------

## A "computer": a branch of the tree with its own multiplayer, and a network manager.
## `wrap` puts it under a node named Main, as in the real game (paths must match).
func _computer(label: String, port := PORT, wrap := false) -> Node:
	var holder := Node.new()
	holder.name = label
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	var parent: Node = holder
	if wrap:
		parent = Node.new()
		parent.name = "Main"
		holder.add_child(parent)
	var net := NetworkManager.new()
	net.game_port = port
	net.discovery_port = DISCOVERY_PORT
	parent.add_child(net)
	return net


func _remove(net: Node) -> void:
	var holder := net.get_parent()
	while holder.get_parent() != root:
		holder = holder.get_parent()
	holder.queue_free()
	await process_frame


## Waits until `cond` is true, up to `seconds` of real time. Returns whether it became true.
func _until(cond: Callable, seconds := 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


func _names(net: Node) -> Array:
	return net.lobby.players().map(func(p: Dictionary) -> String: return String(p.name))


# --- Pure checks -------------------------------------------------------------------------

func _addresses() -> void:
	var pa := func(t: String) -> Dictionary: return NetworkManager.parse_address(t, 7777)
	_check(pa.call("192.168.1.20") == {"host": "192.168.1.20", "port": 7777}, "an IP address uses the default port")
	_check(pa.call("192.168.1.20:8000") == {"host": "192.168.1.20", "port": 8000}, "an address can name a port")
	_check(pa.call(" localhost ") == {"host": "localhost", "port": 7777} and pa.call("my-pc:7777").host == "my-pc",
			"a computer name works too")
	var bad := ["", "   ", "not an address!!", "1.2.3.4:99999", "1.2.3.4:x", "http://1.2.3.4", "a:b:c:d:e:z", "-pc"]
	_check(bad.all(func(t: String) -> bool: return pa.call(t).is_empty()), "anything else is refused")
	_check(NetworkManager.is_supported(), "LAN play is available in this (desktop) build")


func _settings_validation() -> void:
	var d := LanLobby.default_settings()
	_check(LanLobby.validate_settings(d).ok, "the default lobby settings are valid")
	var cases := {
		"unknown key": _with(d, "cheats", true),
		"missing key": _without(d, "time_limit"),
		"team size 7": _with(d, "team_size", 7),
		"team size as text": _with(d, "team_size", "4"),
		"team size 4.5": _with(d, "team_size", 4.5),
		"score limit of another mode": _with(d, "score_limit", 15),
		"bot skill 'god'": _with(d, "difficulty", "god"),
		"map 'moon'": _with(d, "map", "moon"),
		"mode 'ctf'": _with(d, "mode", "ctf"),
		"not a dictionary": [1, 2],
	}
	var accepted := []
	for why in cases:
		if LanLobby.validate_settings(cases[why]).ok:
			accepted.append(why)
	_check(accepted.is_empty(), "invalid settings are refused (%s)" % ", ".join(accepted))
	_check(LanLobby.validate_settings(_with(d, "team_size", 4.0)).ok, "a whole number sent as 4.0 is fine")
	var ms := LanLobby.to_match_settings(_with(d, "team_size", 3))
	_check(ms.allies == 2 and ms.enemies == 3 and ms.player_plays, "lobby settings become match settings (3v3: 2 allies, 3 enemies)")


func _with(d: Dictionary, k: String, v) -> Dictionary:
	var out := d.duplicate()
	out[k] = v
	return out


func _without(d: Dictionary, k: String) -> Dictionary:
	var out := d.duplicate()
	out.erase(k)
	return out


func _discovery_packets() -> void:
	_check(LanDiscovery.is_query(LanDiscovery.make_query()), "a discovery query is recognised")
	var info := {"name": "Ana", "port": 7777, "players": 2, "max_players": 10, "mode": "tdm", "map": "compound",
			"state": "lobby", "version": "0.1.0"}
	var reply := LanDiscovery.parse_reply(LanDiscovery.make_reply(info))
	_check(reply.name == "Ana" and reply.port == 7777 and reply.players == 2, "a host's reply reads back")
	var js := func(d) -> PackedByteArray: return JSON.stringify(d).to_utf8_buffer()
	var base := {"g": "iron-line", "p": 1, "t": "game", "name": "Ana", "port": 7777, "players": 2, "max_players": 10,
			"mode": "tdm", "map": "compound", "state": "lobby", "version": "0.1.0"}
	var bad := {
		"garbage": "hello there".to_utf8_buffer(),
		"empty": PackedByteArray(),
		"not an object": js.call([1, 2, 3]),
		"another game": js.call(_with(base, "g", "other-game")),
		"another protocol": js.call(_with(base, "p", 2)),
		"too big": js.call(_with(base, "name", "x".repeat(600))),
		"port 0": js.call(_with(base, "port", 0)),
		"port as text": js.call(_with(base, "port", "7777")),
		"more players than places": js.call(_with(base, "players", 11)),
		"unknown mode": js.call(_with(base, "mode", "ctf")),
		"unknown map": js.call(_with(base, "map", "moon")),
		"empty name": js.call(_with(base, "name", "  ")),
		"bad state": js.call(_with(base, "state", "hacked")),
		"fractional count": js.call(_with(base, "players", 1.5)),
	}
	var taken := []
	for why in bad:
		if not LanDiscovery.parse_reply(bad[why]).is_empty():
			taken.append(why)
	_check(taken.is_empty(), "malformed or foreign discovery replies are ignored (%s)" % ", ".join(taken))
	_check(not LanDiscovery.is_query("IRONLINE".to_utf8_buffer()) and not LanDiscovery.is_query(js.call(_with(base, "t", "game"))),
			"only real queries get an answer")
	var odd := LanDiscovery.parse_reply(js.call(_with(base, "name", "Ana\u0007\u0001 Smith")))
	_check(odd.name == "Ana Smith", "control characters are stripped from names (%s)" % odd.get("name", ""))


# --- Sessions -----------------------------------------------------------------------------

func _sessions() -> void:
	var host := _computer("HostPC")
	var settings := LanLobby.default_settings()
	_check(host.host("Ana", settings) == OK, "a game can be hosted")
	_check(host.is_host() and host.my_id() == 1 and _names(host) == ["Ana"] and host.lobby.players()[0].host,
			"the host is peer 1 and the first player, marked as host")
	_check(host.discovery.is_answering(), "and answers discovery queries")
	var other := _computer("OtherPC")
	_check(other.host("Zed", settings) != OK and not other.is_online(), "a second game can't take the same port")
	await _remove(other)

	# Clients join by address (the manual fallback): IP, IP:port, and a computer name.
	var c1 := _computer("PC1")
	var c2 := _computer("PC2")
	var c3 := _computer("PC3")
	_check(c1.join("127.0.0.1:%d" % PORT, "Ben") == OK and c1.status == NetworkManager.Status.CONNECTING, "a client starts joining by IP:port")
	_check(await _until(func() -> bool: return c1.lobby.joined), "and gets into the lobby")
	_check(c1.status == NetworkManager.Status.CONNECTED and c1.my_id() > 1, "connected, with its own peer id")
	c2.game_port = PORT
	c2.join("127.0.0.1", "Ben")  # default port
	c3.join("localhost:%d" % PORT, "Cy")
	_check(await _until(func() -> bool: return c2.lobby.joined and c3.lobby.joined), "more clients join (by IP, and by computer name)")
	_check(await _until(func() -> bool: return _names(c1).size() == 4), "every client sees every player")
	_check(_names(host) == ["Ana", "Ben", "Ben 2", "Cy"], "in joining order, a repeated name made unique (%s)" % str(_names(host)))
	_check(c3.lobby.players()[0].host and not c3.lobby.players()[1].host, "clients see who the host is")
	_check(_names(c1) == _names(host) and _names(c2) == _names(host), "everyone has the same player list")
	var teams: Array = host.lobby.players().map(func(p: Dictionary) -> int: return int(p.team))
	_check(teams == [0, 1, 0, 1], "team deathmatch alternates teams (%s)" % str(teams))
	_check(c1.lobby.max_players() == 10 and c1.lobby.capacity() == 8 and c1.lobby.bot_count() == 4,
			"clients see the places: 10 players max, 8 in a 4v4, 4 of them bots")

	# Settings: the host changes them; clients receive them.
	_check(host.lobby.set_settings({"team_size": 5, "difficulty": "hard", "time_limit": 300}) == "", "the host changes settings")
	_check(await _until(func() -> bool: return c3.lobby.settings().get("team_size") == 5),
			"clients receive the host's settings")
	_check(c1.lobby.settings() == host.lobby.settings() and c2.lobby.settings() == host.lobby.settings(), "all of them")

	# Only the host: clients' requests are refused, and forged host messages ignored.
	var notices := []
	c1.lobby.notice.connect(func(t: String) -> void: notices.append(t))
	var before: Dictionary = host.lobby.settings().duplicate()
	c1.lobby.request_settings({"team_size": 2})
	_check(c1.lobby.set_settings({"team_size": 2}) != "", "a client can't change settings itself")
	_check(await _until(func() -> bool: return host.lobby.refused_requests == 1), "the host refuses a client's settings request")
	_check(await _until(func() -> bool: return notices.has("Only the host can change the match settings.")), "and tells that client")
	var fake: Dictionary = host.lobby.lobby.duplicate(true)
	fake.settings.team_size = 2
	fake.players = []
	c1.lobby._state.rpc_id(1, fake)  # pretending to be the host
	c1.lobby.request_start()
	_check(await _until(func() -> bool: return host.lobby.refused_requests == 2), "the host refuses a client's start request")
	await _until(func() -> bool: return false, 0.4)
	_check(host.lobby.settings() == before and host.lobby.players().size() == 4 and not host.lobby.in_match(),
			"a client pretending to be the host changes nothing")
	_check(c2.lobby.settings() == before, "for anyone")

	# Invalid settings, even from the host, are refused.
	for bad in [{"team_size": 7}, {"difficulty": "god"}, {"cheats": 1}, {"mode": "ffa", "score_limit": 50}, {"map": "moon"}]:
		_check(host.lobby.set_settings(bad) != "", "the host's invalid setting %s is refused" % str(bad))
	host.lobby.players().append({"id": 999, "name": "Ghost", "team": 0, "host": false})
	_check(host.lobby.set_settings({"team_size": 2}).begins_with("Too many players"), "2v2 is refused with 5 players")
	host.lobby.players().pop_back()
	_check(host.lobby.settings() == before, "and the settings stay as they were")

	# Starting the match.
	var configs := {}
	for net in [host, c1, c2, c3]:
		net.lobby.match_starting.connect(func(cfg: Dictionary) -> void: configs[net] = cfg)
	_check(host.lobby.start_match() == "", "the host starts the match")
	_check(await _until(func() -> bool: return configs.size() == 4), "everyone receives the match")
	var ids := configs.values().map(func(c: Dictionary) -> String: return String(c.match_id))
	_check(ids.all(func(i: String) -> bool: return i == ids[0]) and configs[c2].settings == configs[host].settings
			and configs[c3].players.size() == 4, "the same approved configuration (match %s)" % ids[0])
	_check(configs[c1].match_settings.enemies == 5 and configs[c1].match_settings.difficulty == "hard", "with the host's settings")
	_check(await _until(func() -> bool: return c1.lobby.in_match()) and c2.lobby.in_match(), "clients see the match running")
	_check(host.lobby.start_match() != "", "a second start is refused while it runs")
	_check(host.lobby.set_settings({"team_size": 3}) != "", "settings can't change during the match")
	var late := _computer("LatePC")
	var late_reason := [""]
	late.connection_failed.connect(func(r: String) -> void: late_reason[0] = r)
	late.join("127.0.0.1:%d" % PORT, "Dee")
	_check(await _until(func() -> bool: return late_reason[0] != ""), "joining during a match is refused")
	_check(late_reason[0].contains("match is in progress"), "with a clear reason (%s)" % late_reason[0])
	_check(host.lobby.players().size() == 4, "and the late player isn't added")
	await _remove(late)
	var finished := [0]
	c2.lobby.match_finished.connect(func() -> void: finished[0] += 1)
	host.lobby.end_match()
	_check(await _until(func() -> bool: return not c2.lobby.in_match() and finished[0] == 1), "when the host's match ends, everyone is back in the lobby")

	# A client from another version is refused with a reason.
	var old := _computer("OldPC")
	old.multiplayer.connected_to_server.disconnect(old._on_connected)
	var old_reason := [""]
	old.connection_failed.connect(func(r: String) -> void: old_reason[0] = r)
	old.join("127.0.0.1:%d" % PORT, "Old")
	old.multiplayer.connected_to_server.connect(func() -> void:
		old._set_status(NetworkManager.Status.CONNECTED)
		old.lobby._hello.rpc_id(1, {"game": "iron-line", "protocol": 1, "version": "0.0.1-old", "name": "Old"}))
	_check(await _until(func() -> bool: return old_reason[0] != ""), "a client with another game version is refused")
	_check(old_reason[0].contains("Different game versions"), "with a reason to show (%s)" % old_reason[0])
	_check(host.lobby.players().size() == 4, "and isn't added")
	await _remove(old)

	# A client leaves.
	var left_notice := []
	c1.lobby.notice.connect(func(t: String) -> void: left_notice.append(t))
	var c3_reason := [""]
	c3.session_ended.connect(func(r: String) -> void: c3_reason[0] = r)
	c3.leave()
	_check(await _until(func() -> bool: return host.lobby.players().size() == 3), "a client leaving is removed from the lobby")
	_check(await _until(func() -> bool: return _names(c1) == ["Ana", "Ben", "Ben 2"]), "for every client")
	_check(await _until(func() -> bool: return left_notice.has("Cy left the game.")), "who are told")
	_check(c3.status == NetworkManager.Status.OFFLINE and c3_reason[0] == "You left the game.", "the leaver is offline again")
	_check(c3.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "with the offline peer back")
	await _remove(c3)

	# A client disappears without saying goodbye.
	var c2_id: int = c2.my_id()
	await _remove(c2)
	_check(await _until(func() -> bool: return host.lobby.players().size() == 2, 12.0), "a client that vanishes is dropped (peer %d)" % c2_id)

	# The host closes the game.
	var reason := [""]
	c1.session_ended.connect(func(r: String) -> void: reason[0] = r)
	host.leave()
	_check(await _until(func() -> bool: return reason[0] != ""), "when the host closes the game, clients are told")
	_check(reason[0] == "The host closed the game." and c1.status == NetworkManager.Status.OFFLINE,
			"with the reason, and are offline (%s)" % reason[0])
	_check(host.status == NetworkManager.Status.OFFLINE and host.lobby.players().is_empty() and not host.discovery.is_answering(),
			"the host is offline and stops answering discovery")
	await _remove(host)
	await _remove(c1)


func _full_and_failures() -> void:
	# A game for two: the third person can't get in.
	var host := _computer("SmallHost", PORT + 10)
	host.max_players = 2
	host.host("Ana", LanLobby.default_settings())
	var c1 := _computer("Small1", PORT + 10)
	var c2 := _computer("Small2", PORT + 10)
	c1.join("127.0.0.1", "Ben")
	_check(await _until(func() -> bool: return c1.lobby.joined), "a game for two takes one client")
	var why := [""]
	c2.connection_failed.connect(func(r: String) -> void: why[0] = r)
	c2.join("127.0.0.1", "Cy")
	_check(await _until(func() -> bool: return why[0] != "", 10.0) and why[0].begins_with("The game is full"),
			"a third player can't join a full game, and is told why (%s)" % why[0])
	_check(host.lobby.players().size() == 2, "the lobby stays at two")
	host.leave()
	await _until(func() -> bool: return not c1.is_online())
	for n in [host, c1, c2]:
		await _remove(n)

	# Nobody there.
	var lonely := _computer("Lonely", PORT + 20)
	var fail := [""]
	lonely.connection_failed.connect(func(r: String) -> void: fail[0] = r)
	_check(lonely.join("not an address!!", "Ben") == ERR_INVALID_PARAMETER, "joining something that isn't an address is refused at once")
	lonely.join("127.0.0.1", "Ben")
	_check(await _until(func() -> bool: return fail[0] != "", 10.0), "joining where nobody hosts fails")
	_check(fail[0].contains("Windows Firewall") or fail[0].contains("Couldn't connect"), "with advice (%s)" % fail[0])
	_check(not lonely.is_online(), "and leaves the player offline")
	await _remove(lonely)


func _discovery_on_this_computer() -> void:
	var host := _computer("DiscoHost")
	host.host("Ana", LanLobby.default_settings())
	var finder := LanDiscovery.new()
	finder.discovery_port = DISCOVERY_PORT
	finder.query_broadcast = false  # this computer only: no LAN in the test machine
	root.add_child(finder)
	_check(finder.start_browsing() == OK, "a client starts looking for games")
	_check(await _until(func() -> bool: return not finder.game_list().is_empty()), "it finds the host on this computer")
	var g: Dictionary = finder.game_list()[0] if not finder.game_list().is_empty() else {}
	_check(g.get("name") == "Ana" and g.get("port") == PORT and g.get("address") == "127.0.0.1" and g.get("players") == 1,
			"with its name, address, port and players (%s)" % str(g))
	_check(host.discovery.queries_answered > 0, "the host answered")

	# Junk sent to the host's discovery port, and to the client, is ignored.
	var junk := PacketPeerUDP.new()
	junk.bind(0)
	junk.set_dest_address("127.0.0.1", DISCOVERY_PORT)
	for packet in ["hello", "{}", "[1,2]", JSON.stringify({"g": "other", "p": 1, "t": "query"})]:
		junk.put_packet(packet.to_utf8_buffer())
	var answered: int = host.discovery.queries_answered
	await _until(func() -> bool: return host.discovery.packets_ignored >= 4, 2.0)
	_check(host.discovery.packets_ignored >= 4, "malformed queries are ignored by the host (%d)" % host.discovery.packets_ignored)
	_check(junk.get_available_packet_count() == 0, "and get no answer")

	# A joining client follows the found game.
	var c := _computer("DiscoClient")
	c.join("%s:%d" % [g.address, g.port], "Ben")
	_check(await _until(func() -> bool: return c.lobby.joined), "joining a found game works")
	_check(await _until(func() -> bool: return finder.game_list().size() == 1 and finder.game_list()[0].players == 2),
			"the list shows the new player count")

	# Broadcast: try it, and report what this machine allows.
	var broad := LanDiscovery.new()
	broad.discovery_port = DISCOVERY_PORT
	broad.query_localhost = false
	root.add_child(broad)
	broad.start_browsing()
	await _until(func() -> bool: return not broad.game_list().is_empty(), 3.0)
	print("  info broadcast discovery on this machine: %s (targets %s)" % [
			"found the host" if not broad.game_list().is_empty() else "nothing (no broadcast here)", str(broad.query_targets())])
	broad.stop()
	broad.queue_free()

	# The host goes away: its listing goes stale and disappears.
	c.leave()
	host.leave()
	_check(await _until(func() -> bool: return finder.game_list().is_empty(), LanDiscovery.STALE_AFTER + 3.0),
			"a host that stops answering disappears from the list")
	finder.stop()
	_check(not finder.is_browsing() and finder.games.is_empty(), "looking for games stops cleanly")
	finder.queue_free()
	junk.close()
	await _remove(host)
	await _remove(c)


# --- The real game: menus, hosting, match start --------------------------------------------

func _menus_and_match_start() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _until(func() -> bool: return false, 0.2)
	_check(main.lan_available() and main.hud.find_child("LanButton", true, false).visible, "the main menu offers LAN play")
	main.open_lan()
	var menu = main.lan_menu
	main.network.game_port = PORT + 30
	main.network.discovery_port = DISCOVERY_PORT + 30
	_check(menu.visible and menu.view == "browse" and menu.address_edit != null, "the LAN screen opens on the games list, with an address field")
	_check(main.network.discovery.is_browsing(), "and looks for games")
	_check(menu.join_address("no way") != "" and menu.status_label.text.contains("isn't an address"), "a bad address gets a clear message")
	_check(menu.host_game() == "" and menu.view == "lobby" and main.network.is_host(), "Host a game opens the lobby")
	_check(menu.start_button != null and not main.network.discovery.is_browsing() and main.network.discovery.is_answering(),
			"with Start match, answering discovery")

	# A client joins the real game's host (paths match: Main/Network/Lobby).
	var c := _computer("GuestPC", PORT + 30, true)
	c.join("127.0.0.1", "Ben")
	_check(await _until(func() -> bool: return c.lobby.joined and main.network.lobby.players().size() == 2), "a client joins the host's lobby")
	_check(await _until(func() -> bool: return menu._box.find_children("*", "Label", true, false).any(
			func(l: Label) -> bool: return l.text.begins_with("Ben"))), "the host's lobby lists the new player")
	menu.choose("difficulty", "nightmare")
	_check(await _until(func() -> bool: return c.lobby.settings().get("difficulty") == "nightmare"), "the host's lobby buttons change the settings for everyone")
	var single_player_before: Dictionary = main.match_settings.duplicate()

	var got := [{}]
	c.lobby.match_starting.connect(func(cfg: Dictionary) -> void: got[0] = cfg)
	menu.start()
	_check(await _until(func() -> bool: return main.playing and main.skirmish != null), "Start match: the host plays the match")
	_check(main.authority.is_authority and main.lan_match_running(), "as the gameplay authority")
	_check(main.skirmish.difficulty == "nightmare" and main.skirmish.settings.enemies == 4, "with the lobby's settings")
	_check(await _until(func() -> bool: return not got[0].is_empty()) and got[0].settings == main.network.lobby.settings(),
			"the client receives the same configuration")
	_check(main.network.discovery.is_answering(), "the host still answers discovery (\"in a match\")")
	_check(main.match_settings == single_player_before, "the single-player menu's settings are untouched")

	main.skirmish._end("score")
	await process_frame
	_check(await _until(func() -> bool: return not c.lobby.in_match()), "when the host's match ends, the client is back in the lobby")
	_check(not main.network.lobby.in_match(), "and so is the host's lobby")
	main.back_to_menu()
	_check(main.lan_open and menu.visible and menu.view == "lobby", "Main menu after a LAN match returns the host to its lobby")

	menu.leave()
	_check(await _until(func() -> bool: return not c.is_online()), "Leave lobby closes the game for the client")
	_check(await _until(func() -> bool: return menu.view == "browse"), "and the host goes back to the games list")
	main.close_lan()
	_check(not main.lan_open and main.hud.is_menu_open() and main.authority.is_authority, "Back returns to the main menu; single player is untouched")
	await _remove(c)
	main.queue_free()
	await process_frame


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
