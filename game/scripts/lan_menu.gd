## The LAN screens, in the main menu's style:
## - Find games: host a game, the games found on the network (each with Join), join
##   by address, Refresh and Back.
## - Lobby: the players (the host marked), free places, the match settings (only the
##   host can change them), Start match (host) and Leave lobby.
## - Match running (clients): the host is playing; back to the lobby when it ends.
## Everything here asks the network manager and lobby; nothing is decided here.
extends CanvasLayer

const MatchSettings := preload("res://scripts/match_settings.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

const INK := Color(0.95, 0.94, 0.88)
const DIM := Color(0.8, 0.78, 0.68)
const WARN := Color(1.0, 0.72, 0.45)
const TEAM_NAMES := {0: "Iron", 1: "Red Cell"}
## After this many seconds of looking with nothing found, explain what to check.
const NOTHING_FOUND_AFTER := 5.0

var main  # main.gd
var network  # network_manager.gd

## "browse", "lobby" or "match"
var view := "browse"
var address_edit: LineEdit
var status_label: Label
var start_button: Button

var _panel: ColorRect
var _box: VBoxContainer
var _notices: Array[String] = []
var _browse_time := 0.0
var _games_box: VBoxContainer
var _games_hint: Label


func _init() -> void:
	layer = 11
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_panel = ColorRect.new()
	_panel.color = Color(0.04, 0.05, 0.04, 0.92)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(700, 0)
	_box.add_theme_constant_override("separation", 8)
	center.add_child(_box)
	visible = false
	network.lobby.changed.connect(_on_lobby_changed)
	network.lobby.notice.connect(_add_notice)
	network.lobby.match_starting.connect(_on_match_starting)
	network.lobby.match_finished.connect(func() -> void:
		if visible:
			_show("lobby"))
	network.discovery.games_changed.connect(func() -> void:
		if view == "browse" and visible:
			_fill_games())
	network.connection_failed.connect(func(reason: String) -> void: _back_to_browse(reason))
	network.session_ended.connect(func(reason: String) -> void: _back_to_browse(reason))


# --- Opening and switching views ------------------------------------------------------

func open() -> void:
	visible = true
	if network.is_online():
		_show("match" if network.lobby.in_match() and not network.is_host() else "lobby")
	else:
		_show("browse")


func close() -> void:
	if network.discovery.is_browsing():
		network.discovery.stop()  # a host keeps answering, even during its match
	visible = false


func _show(new_view: String) -> void:
	view = new_view
	if view == "browse":
		_browse_time = 0.0
		network.discovery.start_browsing()
	elif network.discovery.is_browsing():
		network.discovery.stop()
	_rebuild()


func _back_to_browse(reason: String) -> void:
	_notices.clear()
	if main != null and main.lan_match_running() and not network.is_host():
		return
	if visible or (main != null and main.lan_open):
		_show("browse")
		_set_status(reason, true)


func _on_lobby_changed() -> void:
	if not visible:
		return
	if view == "browse" and network.lobby.joined:
		_show("lobby")
	elif view == "lobby" and network.is_online() and not network.lobby.settings().is_empty():
		_rebuild()


func _on_match_starting(config: Dictionary) -> void:
	if network.is_host():
		main.start_lan_match(config)
	else:
		main.start_lan_client_match(config)


## Shows the games list with a message (the session ended during a match).
func show_reason(reason: String) -> void:
	_show("browse")
	_set_status(reason, true)


func _add_notice(text: String) -> void:
	_notices.append(text)
	while _notices.size() > 4:
		_notices.pop_front()
	if visible and view != "browse":
		_rebuild()


func _set_status(text: String, warn := false) -> void:
	if status_label != null:
		status_label.text = text
		status_label.add_theme_color_override("font_color", WARN if warn else DIM)


# --- Actions -----------------------------------------------------------------------

func host_game() -> String:
	var err: Error = network.host(main.profile.name, LanLobby.from_match_settings(main.match_settings), main.lan_primary())
	if err != OK:
		var why := "Couldn't host on port %d: it may be in use by another program (error %d)." % [network.game_port, err]
		_set_status(why, true)
		return why
	_notices.clear()
	_show("lobby")
	return ""


func join_address(text: String) -> String:
	var target: Dictionary = network.parse_address(text, network.game_port)
	if target.is_empty():
		var why := "That isn't an address. Type the host's IP address, like 192.168.1.20 (or 192.168.1.20:7777)."
		_set_status(why, true)
		return why
	var err: Error = network.join("%s:%d" % [target.host, target.port], main.profile.name, main.lan_primary())
	if err != OK:
		var why := "Couldn't start joining (error %d)." % err
		_set_status(why, true)
		return why
	_set_status("Joining %s:%d..." % [target.host, target.port])
	return ""


func join_game(game: Dictionary) -> String:
	return join_address("%s:%d" % [game.address, int(game.port)])


func leave() -> void:
	network.leave()


func start() -> void:
	var why: String = network.lobby.start_match()
	if why != "":
		_add_notice(why)


func choose(key: String, value) -> void:
	var lobby = network.lobby
	var changes := {key: value}
	if key == "mode":
		var limits: Array = MatchSettings.SCORE_LIMITS[value]
		if int(lobby.settings().get("score_limit", 0)) not in limits:
			changes.score_limit = limits[1]
	var why: String = lobby.set_settings(changes)
	if why != "":
		_add_notice(why)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if view == "browse":
			main.close_lan()


func _process(delta: float) -> void:
	if visible and view == "browse":
		var before := _browse_time
		_browse_time += delta
		if before < NOTHING_FOUND_AFTER and _browse_time >= NOTHING_FOUND_AFTER:
			_fill_games()


# --- Building the views -------------------------------------------------------------

func _rebuild() -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	address_edit = null
	start_button = null
	match view:
		"browse":
			_build_browse()
		"lobby":
			_build_lobby()
		"match":
			_build_match()


func _build_browse() -> void:
	_title("LAN GAME")
	_text("Play with others on the same network, no internet needed. Your name: %s (change it in Profile)." % main.profile.name, 16, DIM)
	_button(_box, "Host a game", func() -> void: host_game())
	_text("Games on your network", 20, INK)
	_games_box = VBoxContainer.new()
	_games_box.add_theme_constant_override("separation", 6)
	_box.add_child(_games_box)
	_games_hint = _text("", 15, DIM)
	_text("Or join by address", 20, INK)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_box.add_child(row)
	address_edit = LineEdit.new()
	address_edit.name = "Address"
	address_edit.placeholder_text = "Host's IP address, e.g. 192.168.1.20 or 192.168.1.20:%d" % network.game_port
	address_edit.custom_minimum_size = Vector2(0, 44)
	address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address_edit.add_theme_font_size_override("font_size", 18)
	address_edit.text_submitted.connect(func(t: String) -> void: join_address(t))
	row.add_child(address_edit)
	var join := _button(row, "Join", func() -> void: join_address(address_edit.text))
	join.custom_minimum_size = Vector2(140, 44)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	_box.add_child(bottom)
	_button(bottom, "Refresh", func() -> void:
		network.discovery.refresh()
		_browse_time = 0.0
		_fill_games()).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(bottom, "Back", func() -> void: main.close_lan()).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label = _text("", 16, DIM)
	_fill_games()


func _fill_games() -> void:
	if _games_box == null or not is_instance_valid(_games_box):
		return
	for c in _games_box.get_children():
		_games_box.remove_child(c)
		c.queue_free()
	var games: Array = network.discovery.game_list()
	for g in games:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_games_box.add_child(row)
		var info := _label(row, 17)
		info.text = "%s's game  ·  %s  ·  %s  ·  %d / %d" % [g.name, MatchSettings.MODE_LABELS.get(g.mode, g.mode),
				LanLobby.MAPS.get(g.map, g.map), int(g.players), int(g.max_players)]
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var why := ""
		if g.version != LanLobby.game_version():
			why = "Version %s" % g.version
		elif g.state == "in_match":
			why = "In a match"
		elif int(g.players) >= int(g.max_players):
			why = "Full"
		var b := _button(row, "Join" if why == "" else why, func() -> void: join_game(g))
		b.custom_minimum_size = Vector2(150, 40)
		b.disabled = why != ""
	if games.is_empty():
		_games_hint.text = ("Looking for games..." if _browse_time < NOTHING_FOUND_AFTER else
				"No games found. Check that the host has a game open and allowed Iron Line through Windows Firewall (private networks), or join by address below.")
	else:
		_games_hint.text = ""


func _build_lobby() -> void:
	var lobby = network.lobby
	if lobby.settings().is_empty():
		_text("Joining...", 18, DIM)
		return
	var host: bool = network.is_host()
	_title("%s's game" % String(lobby.lobby.get("host_name", "?")))
	if host:
		var addresses: Array = network.local_addresses()
		var where := ", ".join(addresses.map(func(a: String) -> String: return "%s:%d" % [a, network.game_port])) if not addresses.is_empty() else "this computer's address, port %d" % network.game_port
		_text("You are the host. Others on your network find this game in their list, or join at %s." % where, 15, DIM)
	else:
		_text("Connected to %s. The host chooses the settings and starts the match." % network.joined_address, 15, DIM)

	var list: Array = lobby.players()
	var bots: int = lobby.bot_count()
	_text("Players  %d / %d  ·  %s" % [list.size(), lobby.max_players(),
			("%d bots join them" % bots) if bots > 0 else "no bots"], 18, INK)
	var tdm: bool = lobby.settings().get("mode", "tdm") == "tdm"
	var my_id: int = network.my_id()
	for p in list:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_box.add_child(row)
		var n := _label(row, 18)
		n.text = String(p.name) + ("  (you)" if int(p.id) == my_id else "")
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var team := _label(row, 16)
		team.text = TEAM_NAMES.get(int(p.team), "") if tdm else "Free-for-all"
		team.custom_minimum_size = Vector2(140, 0)
		var gun := _label(row, 15)
		gun.text = String(WeaponData.WEAPONS.get(String(p.get("primary", "rifle")), WeaponData.WEAPONS.rifle).name)
		gun.custom_minimum_size = Vector2(150, 0)
		gun.add_theme_color_override("font_color", DIM)
		var tag := _label(row, 16)
		tag.text = "HOST" if p.host else ""
		tag.custom_minimum_size = Vector2(70, 0)
		tag.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))

	_text("Match settings" + ("" if host else " (chosen by the host)"), 20, INK)
	_settings_rows(host)
	_text(MatchSettings.describe(LanLobby.to_match_settings(lobby.settings())) + "  ·  " + String(LanLobby.MAPS.get(lobby.settings().get("map", ""), "")), 15, DIM)
	_text("Bots are run by the host. Each player keeps their own progress.", 14, DIM)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	_box.add_child(bottom)
	if host:
		start_button = _button(bottom, "Start match", func() -> void: start())
		start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(bottom, "Leave lobby", func() -> void: leave()).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for line in _notices:
		_text(line, 15, DIM)


func _settings_rows(editable: bool) -> void:
	var s: Dictionary = network.lobby.settings()
	if s.is_empty():
		return
	var tdm: bool = s.mode == "tdm"
	var rows := [
		["Mode", "mode", MatchSettings.MODES.map(func(m: String) -> Array: return [MatchSettings.MODE_LABELS[m], m])],
		["Map", "map", LanLobby.MAPS.keys().map(func(m: String) -> Array: return [LanLobby.MAPS[m], m])],
		["Teams" if tdm else "Bot count", "team_size" if tdm else "ffa_bots",
				MatchSettings.TEAM_SIZES.map(func(n: int) -> Array: return ["%dv%d" % [n, n], n]) if tdm
				else MatchSettings.FFA_BOTS.map(func(n: int) -> Array: return ["%d bots" % n, n])],
		["Score limit", "score_limit", (MatchSettings.SCORE_LIMITS[s.mode] as Array).map(func(n: int) -> Array: return ["%d kills" % n, n])],
		["Time limit", "time_limit", MatchSettings.TIME_LIMITS.map(func(n: int) -> Array: return ["%d min" % (n / 60), n])],
		["Bots", "bots", [["Fill empty places", "fill"], ["None", "none"]]],
		["Bot skill", "difficulty", BotSkill.LEVELS.map(func(l: String) -> Array: return [String(BotSkill.SKILLS[l].label), l])],
	]
	for r in rows:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 6)
		_box.add_child(row)
		var name_label := _label(row, 17)
		name_label.text = String(r[0])
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		name_label.custom_minimum_size = Vector2(120, 0)
		var key: String = r[1]
		for opt in r[2]:
			var b := Button.new()
			b.text = String(opt[0])
			b.toggle_mode = true
			b.button_pressed = s.get(key) == opt[1]
			b.disabled = not editable
			b.custom_minimum_size = Vector2(112, 34)
			b.focus_mode = Control.FOCUS_NONE
			var value = opt[1]
			b.pressed.connect(func() -> void: (func() -> void: choose(key, value)).call_deferred())
			row.add_child(b)


func _build_match() -> void:
	var config: Dictionary = network.lobby.last_match_config
	_title("MATCH RUNNING")
	var s: Dictionary = config.get("settings", network.lobby.settings())
	_text("The host started the match: %s on %s." % [MatchSettings.describe(LanLobby.to_match_settings(s)),
			LanLobby.MAPS.get(s.get("map", ""), "")], 18, INK)
	_text("Playing together over LAN isn't ready yet: for now the match runs on the host's computer only. You'll be back in the lobby when it ends.", 16, WARN)
	_button(_box, "Leave lobby", func() -> void: leave())
	for line in _notices:
		_text(line, 15, DIM)


# --- Widgets (the main menu's look) --------------------------------------------------

func _label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _text(text: String, size: int, color: Color) -> Label:
	var l := _label(_box, size)
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", color)
	return l


func _title(text: String) -> void:
	_label(_box, 40).text = text


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 46)
	b.add_theme_font_size_override("font_size", 20)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	parent.add_child(b)
	return b
