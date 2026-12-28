## The LAN screens, in the main menu's style:
## - Find games: host a game, the games found on the network (each with Join), join
##   by address, Refresh and Back.
## - Lobby: the players (the host marked), free places, the match settings (only the
##   host can change them), Start match (host) and Leave lobby.
## - Match running (clients): the host is playing; back to the lobby when it ends.
## Everything here asks the network manager and lobby; nothing is decided here.
extends CanvasLayer

const MapCatalog := preload("res://scripts/map_catalog.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const Personality := preload("res://scripts/bot_personality.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Challenges := preload("res://scripts/challenges.gd")
const Weather := preload("res://scripts/weather.gd")

const UI := preload("res://scripts/ui_theme.gd")
const INK := UI.INK
const DIM := UI.DIM
const WARN := UI.WARN
const TEAM_NAMES := {0: "Iron", 1: "Red Cell"}
## After this many seconds of looking with nothing found, explain what to check.
const NOTHING_FOUND_AFTER := 5.0

## Phase 20: the lobby's loadout picker (for tests).
var loadout_pick: OptionButton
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
	_panel = UI.backdrop(0.92)
	_panel.theme = UI.theme()  # (a CanvasLayer doesn't pass the window's theme down)
	add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var card := UI.panel(Vector2(30, 22))
	card.custom_minimum_size = Vector2(1080, 0)
	center.add_child(card)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	card.add_child(_box)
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
	network.lobby.my_attachments = main.profile.loadout_configs()  # (19: locked parts left out; 20: the active loadout)
	network.lobby.my_sidearm = main.lan_sidearm()
	network.lobby.my_progress = {"level": main.profile.level(), "mastery": main.profile.mastery(), "tiers": Challenges.earned_tiers(main.profile)}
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
	network.lobby.my_attachments = main.profile.loadout_configs()  # (19: locked parts left out; 20: the active loadout)
	network.lobby.my_sidearm = main.lan_sidearm()
	network.lobby.my_progress = {"level": main.profile.level(), "mastery": main.profile.mastery(), "tiers": Challenges.earned_tiers(main.profile)}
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
	_button(_box, "HOST A GAME", func() -> void: host_game(), true)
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
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_box.add_child(head)
	var title := _label(head, 30)
	title.text = ("%s's game" % String(lobby.lobby.get("host_name", "?"))).to_upper()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var role := UI.tag("YOU ARE THE HOST" if host else "CONNECTED AS CLIENT", UI.GOLD if host else UI.OLIVE_BRIGHT, 12)
	role.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(role)
	if host:
		var addresses: Array = network.local_addresses()
		var where := ", ".join(addresses.map(func(a: String) -> String: return "%s:%d" % [a, network.game_port])) if not addresses.is_empty() else "this computer's address, port %d" % network.game_port
		_text("Others on your network find this game in their list, or join at %s." % where, 15, DIM)
	else:
		_text("Connected to %s. The host chooses the settings and starts the match." % network.joined_address, 15, DIM)

	# The match at a glance.
	var s: Dictionary = lobby.settings()
	var list: Array = lobby.players()
	var bots: int = lobby.bot_count()
	var facts := GridContainer.new()
	facts.columns = 4
	facts.add_theme_constant_override("h_separation", 34)
	_box.add_child(facts)
	for f in [["MAP", String(LanLobby.MAPS.get(s.get("map", ""), "?"))], ["MODE", String(MatchSettings.MODE_LABELS.get(s.get("mode", ""), "?"))],
			["PLAYERS", "%d / %d" % [list.size(), lobby.max_players()]],
			["BOTS", ("%d  ·  %s" % [bots, BotSkill.label(String(s.get("difficulty", "regular")))]) if bots > 0 else "none"]]:
		var cell := VBoxContainer.new()
		cell.add_child(UI.label(f[0], UI.SIZE_SMALL, UI.OLIVE_BRIGHT))
		cell.add_child(UI.label(f[1], 18, INK))
		facts.add_child(cell)
	# The map the host chose: preview and description (Phase 13), the same for everyone.
	var map_id := String(s.get("map", "compound"))
	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 12)
	_box.add_child(map_row)
	var pic := TextureRect.new()
	pic.name = "LobbyMapPreview"
	pic.custom_minimum_size = Vector2(160, 90)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.texture = MapCatalog.preview(map_id)
	map_row.add_child(pic)
	var map_info: Dictionary = MapCatalog.info(map_id)
	var desc := UI.label("%s\n%s   ·   %s" % [String(map_info.description), String(map_info.size), String(map_info.players)], UI.SIZE_SMALL + 1, DIM)
	desc.name = "LobbyMapInfo"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_row.add_child(desc)

	# Two columns: the players (left), the match settings (right).
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 28)
	_box.add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(400, 0)
	left.add_theme_constant_override("separation", 8)
	split.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	split.add_child(right)

	# Players, by team.
	left.add_child(UI.section("Players"))
	var tdm: bool = MatchSettings.is_team_mode(String(s.get("mode", "tdm")))
	var my_id: int = network.my_id()
	var cols := VBoxContainer.new()
	cols.add_theme_constant_override("separation", 12)
	left.add_child(cols)
	var teams: Array = [0, 1] if tdm else [-1]
	for t in teams:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 4)
		cols.add_child(col)
		var my_team := -1
		for p in list:
			if int(p.id) == my_id:
				my_team = int(p.team)
		col.add_child(UI.label(String(TEAM_NAMES.get(t, "")).to_upper() if tdm else "FREE-FOR-ALL", UI.SIZE_SMALL,
				(UI.ALLY if t == my_team else UI.ENEMY) if tdm else UI.DIM))
		for p in list:
			if tdm and int(p.team) != t:
				continue
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var plate := UI.panel(Vector2(10, 5), UI.BG_SOFT)
			plate.add_child(row)
			col.add_child(plate)
			var n := _label(row, 17)
			n.text = String(p.name)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if p.host:
				row.add_child(UI.tag("HOST", UI.GOLD, 10))
			if int(p.id) == my_id:
				row.add_child(UI.tag("YOU", UI.OLIVE_BRIGHT, 10))
			var gun := UI.label(String(WeaponData.WEAPONS.get(String(p.get("primary", "rifle")), WeaponData.WEAPONS.rifle).name), UI.SIZE_SMALL, DIM)
			gun.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(gun)
	var note := UI.label(("%d bots fill the empty places, run by the host. " % bots if bots > 0 else "") + "Teams are balanced automatically.", 14, DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(note)

	right.add_child(UI.section("Match settings" + ("" if host else "  (chosen by the host)")))
	_settings_rows(host, right)
	_text(MatchSettings.describe(LanLobby.to_match_settings(lobby.settings())) + "  ·  " + String(LanLobby.MAPS.get(lobby.settings().get("map", ""), "")), 14, DIM)
	_text("Each player keeps their own progress, on their own computer.", 14, DIM)
	# Phase 20: your loadout for the next match (the host checks it).
	right.add_child(UI.section("Your loadout"))
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 8)
	right.add_child(lrow)
	loadout_pick = OptionButton.new()
	loadout_pick.name = "LobbyLoadout"
	loadout_pick.focus_mode = Control.FOCUS_NONE
	loadout_pick.custom_minimum_size = Vector2(220, 34)
	var data: Dictionary = main.profile.loadouts
	for l in data.get("items", []):
		loadout_pick.add_item(String(l.name))
		loadout_pick.set_item_metadata(loadout_pick.item_count - 1, String(l.id))
		if String(l.id) == String(data.get("active", "")):
			loadout_pick.select(loadout_pick.item_count - 1)
	loadout_pick.item_selected.connect(func(i: int) -> void:
		main.select_loadout(String(loadout_pick.get_item_metadata(i))))
	lrow.add_child(loadout_pick)
	var me: Dictionary = {}
	for p in lobby.players():
		if int(p.id) == multiplayer.get_unique_id():
			me = p
	if not me.is_empty():
		var shown := "%s   ·   %s" % [String(WeaponData.WEAPONS.get(String(me.get("primary", "rifle")), WeaponData.WEAPONS.rifle).name),
				String(WeaponData.WEAPONS.get(String(me.get("sidearm", "pistol")), WeaponData.WEAPONS.pistol).name)]
		lrow.add_child(UI.label(shown + "   (as the host accepted it)", UI.SIZE_SMALL, UI.DIM))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 10)
	_box.add_child(bottom)
	if host:
		start_button = _button(bottom, "START MATCH", func() -> void: start(), true)
		start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		var wait := UI.label("Waiting for the host to start the match...", UI.SIZE_BODY, UI.OLIVE_BRIGHT)
		wait.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bottom.add_child(wait)
	var leave_b := _button(bottom, "Leave lobby", func() -> void: leave())
	leave_b.custom_minimum_size = Vector2(200, 44)
	for line in _notices:
		_text(line, 15, DIM)


func _settings_rows(editable: bool, parent: Control = null) -> void:
	if parent == null:
		parent = _box
	var s: Dictionary = network.lobby.settings()
	if s.is_empty():
		return
	var tdm: bool = MatchSettings.is_team_mode(String(s.mode))
	var rows := [
		["Mode", "mode", MatchSettings.MODES.map(func(m: String) -> Array: return [MatchSettings.MODE_LABELS[m], m])],
		["Map", "map", LanLobby.MAPS.keys().map(func(m: String) -> Array: return [LanLobby.MAPS[m], m])],
		["Teams" if tdm else "Bot count", "team_size" if tdm else "ffa_bots",
				MatchSettings.TEAM_SIZES.map(func(n: int) -> Array: return ["%dv%d" % [n, n], n]) if tdm
				else MatchSettings.FFA_BOTS.map(func(n: int) -> Array: return ["%d bots" % n, n])],
		["Score limit", "score_limit", (MatchSettings.SCORE_LIMITS[s.mode] as Array).map(func(n: int) -> Array: return ["%d %s" % [n, "points" if s.mode == "dom" else "kills"], n])],
		["Time limit", "time_limit", MatchSettings.TIME_LIMITS.map(func(n: int) -> Array: return ["%d min" % (n / 60), n])],
		["Bots", "bots", [["Fill empty places", "fill"], ["None", "none"]]],
		["Bot skill", "difficulty", BotSkill.LEVELS.map(func(l: String) -> Array: return [BotSkill.label(l), l])],
		["Weather", "weather", (["map"] + Weather.IDS).map(func(w: String) -> Array: return [Weather.label(w) if w != "map" else "Map", w])],
	]
	# Phase 24: squads (team modes) and personality variety.
	if tdm:
		rows.append(["Bot squads", "squads", [["On", "on"], ["Off", "off"]]])
	rows.append(["Personalities", "personalities", Personality.VARIETY.map(func(v: String) -> Array: return [String(Personality.VARIETY_LABELS[v]), v])])
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		parent.add_child(row)
		var name_label := _label(row, 16)
		name_label.text = String(r[0])
		name_label.add_theme_color_override("font_color", DIM)
		name_label.custom_minimum_size = Vector2(100, 0)
		var key: String = r[1]
		for opt in r[2]:
			var b := Button.new()
			b.text = String(opt[0])
			b.toggle_mode = true
			b.button_pressed = s.get(key) == opt[1]
			b.disabled = not editable
			b.custom_minimum_size = Vector2(80, 32)
			b.add_theme_font_size_override("font_size", 15)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	var l := UI.label("", size, INK, HORIZONTAL_ALIGNMENT_LEFT)
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(l)
	return l


func _text(text: String, size: int, color: Color) -> Label:
	var l := _label(_box, size)
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", color)
	return l


func _title(text: String) -> void:
	_label(_box, 30).text = text.to_upper()


func _button(parent: Control, text: String, action: Callable, primary := false) -> Button:
	var b := UI.button(text, action, primary, 18)
	b.custom_minimum_size = Vector2(0, 44)
	parent.add_child(b)
	return b
