## The heads-up display and the menus around it (Phase 12 restyle,
## docs/PHASE_12_UI_POLISH.md):
## - in play: crosshair (its gap shows the real spread), hit markers, damage
##   direction, the health and ammunition panels, the minimap, the kill feed, the
##   match score and timer, the death screen and the scoreboard (Tab);
## - the main menu (Single Player, Multiplayer, Player Profile, Settings, Credits,
##   Exit Game), the pause menu (with confirmations before leaving), the settings
##   screen, the profile screen and the results screen.
## Gameplay panels update when their values change; the minimap 10 times a second.
extends CanvasLayer

const Settings := preload("res://scripts/settings.gd")
const Graphics := preload("res://scripts/graphics.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const Personality := preload("res://scripts/bot_personality.gd")
const Adaptive := preload("res://scripts/adaptive_difficulty.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Progression := preload("res://scripts/progression.gd")
const ViewmodelArms := preload("res://scripts/viewmodel_arms.gd")
const Sfx := preload("res://scripts/sfx.gd")
const UI := preload("res://scripts/ui_theme.gd")
const Vitals := preload("res://scripts/ui_hud_vitals.gd")
const Ammo := preload("res://scripts/ui_hud_ammo.gd")
const Minimap := preload("res://scripts/ui_hud_minimap.gd")
const KillFeed := preload("res://scripts/ui_hud_killfeed.gd")
const Notices := preload("res://scripts/ui_hud_notices.gd")
const SettingsPanel := preload("res://scripts/ui_settings_panel.gd")
const WeaponSelect := preload("res://scripts/ui_weapon_select.gd")
const LoadoutsPage := preload("res://scripts/ui_loadouts.gd")
const ChallengesPage := preload("res://scripts/ui_challenges.gd")
const WeaponCustomize := preload("res://scripts/ui_weapon_customize.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const Objectives := preload("res://scripts/ui_hud_objectives.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const Weather := preload("res://scripts/weather.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")

const INK := UI.INK
const FEED_TIME := 6.0

var main  # main.gd
var player
var weapon
var skirmish  # null outside the arena (a LAN client's match view stands in for it)

var hit_marker_time := 0.0
var _hit_kind := "hit"
var _damage_marks: Array = []   # {from: Vector3, time: float}
var _hurt_flash := 0.0
var _feed: Array = []           # {text: String, time: float, mine: bool} (kill_feed_lines)

## In play.
var _hud: Control  # every gameplay panel (hidden under the menus)
var _draw: Control
var vitals: Vitals
var ammo: Ammo
var minimap: Minimap
var killfeed: KillFeed
## Progression notices (Phase 19): level up, weapon level up, unlocks.
var notices: Notices
var _stats: Label
var _match_panel: PanelContainer
var _match_label: Label
var _map_preview: TextureRect
var _map_info: Label
## Phase 23: the match's weather.
var weather_pick: OptionButton
var _timer_label: Label
## Phase 13: domination's zones, the countdown, and capture announcements.
var objectives: Objectives
var _countdown_label: Label
var _countdown_sub: Label
var _banner: Label
var _banner_time := 0.0
var _fight_time := 0.0
var _death_box: Control
var _death_title: Label
var _death_sub: Label
var _last_status := ""
var _last_timer := -1
var _last_stats := ""
## The score line, timer and statistics refresh 10 times a second, not every frame.
const TEXT_REFRESH := 0.1
var _text_wait := 0.0

## The scoreboard (Tab).
var _scoreboard: Control
var _scoreboard_grid: GridContainer
var _scoreboard_title: Label
var _scoreboard_refresh := 0.0

## The main menu.
var _menu: Control
var _continue_button: Button
var _nav := {}  # page -> its button
var _pages := {}  # "single", "settings", "credits" -> Control
var _option_rows := {}
var _menu_settings := {}
var _menu_summary: Label
var _player_card: VBoxContainer
var menu_page := "single"

## The pause menu.
var _pause_panel: Control
var _pause_card: PanelContainer
var _pause_title: Label
var _pause_sub: Label
var _leave_button: Button
var _reset_button: Button
var _confirm: PanelContainer
var _confirm_text: Label
var _confirm_action: Callable
var _controls_card: PanelContainer
var pause_settings: SettingsPanel
var menu_settings: SettingsPanel
## The weapon selection screen (Phase 18): a page of the main menu.
var weapon_select: WeaponSelect
## Phase 20: the Loadouts page and the weapon customization screen.
var loadouts_page: LoadoutsPage
## Phase 21: the Challenges page (made the first time it opens).
var challenges_page: ChallengesPage
var customize: WeaponCustomize

var results
var _profile_panel: Control
var _profile_box: VBoxContainer
var _version := ""


## Points the HUD at the current player (and the arena fight, if any).
func bind(the_player, the_skirmish) -> void:
	player = the_player
	weapon = player.weapon
	skirmish = the_skirmish
	weapon.hit.connect(_on_hit)
	player.damaged.connect(_on_damaged)
	if skirmish != null:
		skirmish.kill.connect(_on_kill)
		if skirmish.has_signal("zone_event"):
			skirmish.zone_event.connect(_on_zone_event)
		if skirmish.has_signal("match_started"):
			skirmish.match_started.connect(func() -> void:
				_fight_time = 1.2
				Sfx.ui(self, "notify_start"))
	objectives.bind(skirmish, player)
	_banner_time = 0.0
	_fight_time = 0.0
	_feed.clear()
	killfeed.clear_all()
	notices.clear_all()
	_damage_marks.clear()
	_hurt_flash = 0.0
	hit_marker_time = 0.0
	vitals.bind(player)
	ammo.bind(weapon)
	minimap.bind(main, player, main.level if main != null else null)
	_last_status = ""
	_last_timer = -1
	_last_stats = ""


func _ready() -> void:
	get_tree().node_added.connect(_click_on_press)
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_version = String(ProjectSettings.get_setting("application/config/version", ""))
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.theme = UI.theme()  # (a CanvasLayer doesn't pass the window's theme down)
	_build_hud(root)
	_build_scoreboard(root)
	_build_menu(root)
	_build_pause_panel(root)
	results = load("res://scripts/results_screen.gd").new()
	results.name = "Results"
	results.main = main
	root.add_child(results)
	_build_profile_panel(root)


func _label(parent: Control, size: int, align: HorizontalAlignment) -> Label:
	var l := UI.label("", size, INK, align, true)
	parent.add_child(l)
	return l


## A control anchored to a screen corner; rect is (offset left, top, width, height).
func _place(c: Control, preset: Control.LayoutPreset, rect: Rect2) -> void:
	c.set_anchors_and_offsets_preset(preset)
	c.offset_left = rect.position.x
	c.offset_top = rect.position.y
	c.offset_right = rect.position.x + rect.size.x
	c.offset_bottom = rect.position.y + rect.size.y


# --- In play -------------------------------------------------------------------------

func _build_hud(root: Control) -> void:
	_hud = Control.new()
	_hud.name = "Hud"
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hud)
	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_on_draw)
	_hud.add_child(_draw)

	vitals = Vitals.new()
	_hud.add_child(vitals)
	_place(vitals, Control.PRESET_BOTTOM_LEFT, Rect2(20, -86, 250, 66))
	vitals.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ammo = Ammo.new()
	_hud.add_child(ammo)
	_place(ammo, Control.PRESET_BOTTOM_RIGHT, Rect2(-290, -104, 270, 84))
	ammo.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ammo.grow_vertical = Control.GROW_DIRECTION_BEGIN

	notices = Notices.new()
	_hud.add_child(notices)
	_place(notices, Control.PRESET_CENTER_TOP, Rect2(-5, 112, 10, 10))  # (below the score; grows to its text)
	notices.grow_horizontal = Control.GROW_DIRECTION_BOTH
	killfeed = KillFeed.new()
	_hud.add_child(killfeed)
	_place(killfeed, Control.PRESET_TOP_LEFT, Rect2(18, 16, 520, 200))

	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_BEGIN
	right.add_theme_constant_override("separation", 6)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(right)
	_place(right, Control.PRESET_TOP_RIGHT, Rect2(-420, 16, 400, 260))
	minimap = Minimap.new()
	minimap.size_flags_horizontal = Control.SIZE_SHRINK_END
	minimap.visible = false
	right.add_child(minimap)
	_stats = UI.label("", UI.SIZE_SMALL + 1, INK, HORIZONTAL_ALIGNMENT_RIGHT, true)
	right.add_child(_stats)

	_match_panel = PanelContainer.new()
	_match_panel.add_theme_stylebox_override("panel", UI.box(Color(0.04, 0.045, 0.04, 0.6), Color(UI.EDGE, 0.5), 1, 3, Vector2(16, 4)))
	_match_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_match_panel)
	_place(_match_panel, Control.PRESET_CENTER_TOP, Rect2(-5, 10, 10, 10))  # (grows to its text, centred)
	_match_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 0)
	_match_panel.add_child(mv)
	_match_label = UI.label("", 20, INK, HORIZONTAL_ALIGNMENT_CENTER, true)
	mv.add_child(_match_label)
	_timer_label = UI.label("", UI.SIZE_BODY, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER, true)
	mv.add_child(_timer_label)
	objectives = Objectives.new()
	mv.add_child(objectives)

	# The countdown before a match, and capture announcements (Phase 13).
	var cd := VBoxContainer.new()
	cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(cd)
	_place(cd, Control.PRESET_CENTER, Rect2(-300, -200, 600, 120))
	_countdown_sub = UI.label("", UI.SIZE_HEADING, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, true)
	cd.add_child(_countdown_sub)
	_countdown_label = UI.label("", 64, INK, HORIZONTAL_ALIGNMENT_CENTER, true)
	_countdown_label.name = "Countdown"
	cd.add_child(_countdown_label)
	_banner = UI.label("", 26, INK, HORIZONTAL_ALIGNMENT_CENTER, true)
	_banner.name = "Banner"
	_hud.add_child(_banner)
	_place(_banner, Control.PRESET_CENTER_TOP, Rect2(-400, 118, 800, 40))

	_death_box = VBoxContainer.new()
	_death_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_death_box)
	_place(_death_box, Control.PRESET_CENTER, Rect2(-420, -130, 840, 100))
	_death_title = UI.label("", 38, UI.DANGER, HORIZONTAL_ALIGNMENT_CENTER, true)
	_death_box.add_child(_death_title)
	_death_sub = UI.label("", 18, INK, HORIZONTAL_ALIGNMENT_CENTER, true)
	_death_box.add_child(_death_sub)
	_death_box.visible = false


func _build_scoreboard(root: Control) -> void:
	var panel := UI.panel(Vector2(24, 16))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(640, 0)
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	_scoreboard = panel
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(UI.label("SCOREBOARD", UI.SIZE_SMALL, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER))
	_scoreboard_title = UI.label("", 18, INK, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_scoreboard_title)
	_scoreboard_grid = _score_grid(box)


func _score_grid(parent: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 5)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(grid)
	return grid


## Fills a score grid: standing, name (with BOT and YOU tags), team, kills, deaths,
## score; your row in gold, teams in their colours.
func _fill_score_grid(grid: GridContainer, rows: Array) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	var team_mode: bool = skirmish != null and skirmish.is_team_mode()
	for h in ["#", "Soldier", "Team" if team_mode else "", "Kills", "Deaths", "Score"]:
		grid.add_child(UI.label(h.to_upper(), UI.SIZE_SMALL, UI.DIM))
	var humans := _humans_in_match()
	for i in rows.size():
		var r: Dictionary = rows[i]
		var color: Color = UI.GOLD if r.is_player else UI.team_color(int(r.team), int(player.team), team_mode)
		grid.add_child(UI.label(str(i + 1), UI.SIZE_BODY, UI.DIM))
		var name_cell := HBoxContainer.new()
		name_cell.add_theme_constant_override("separation", 6)
		name_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var shown := String(r.name)
		if r.get("bot", false) and humans > 1:
			shown += "  · bot"  # (the text tests and plain logs read)
		var n := UI.label(String(r.name), 17, color)
		n.set_meta("text", shown)
		name_cell.add_child(n)
		if r.get("bot", false):
			name_cell.add_child(UI.tag("BOT", UI.FAINT, 10))
		if r.is_player:
			name_cell.add_child(UI.tag("YOU", UI.GOLD, 10))
		grid.add_child(name_cell)
		grid.add_child(UI.label(skirmish.team_name(int(r.team)) if team_mode else "", 17, color))
		grid.add_child(UI.label(str(r.kills), 17, color, HORIZONTAL_ALIGNMENT_RIGHT))
		grid.add_child(UI.label(str(r.deaths), 17, color, HORIZONTAL_ALIGNMENT_RIGHT))
		grid.add_child(UI.label(str(r.get("score", int(r.kills) * 100)), 17, color, HORIZONTAL_ALIGNMENT_RIGHT))


func _humans_in_match() -> int:
	if skirmish == null:
		return 1
	if "humans" in skirmish:
		return skirmish.humans.size()
	return skirmish.rows.filter(func(r: Dictionary) -> bool: return not r.get("bot", false)).size()


# --- The main menu --------------------------------------------------------------------

func _build_menu(root: Control) -> void:
	_menu = Control.new()
	_menu.name = "MainMenu"
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_menu)
	# The 3D view behind stays visible, darker on the left where the menu is.
	var shade := TextureRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.025, 0.02, 0.96))
	grad.set_color(1, Color(0.02, 0.025, 0.02, 0.62))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 64
	gt.height = 4
	shade.texture = gt
	_menu.add_child(shade)

	# Left: the logo and the sections.
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation", 8)
	_menu.add_child(nav)
	_place(nav, Control.PRESET_LEFT_WIDE, Rect2(56, 48, 300, -96))
	var logo := UI.label("IRON LINE", 54, INK)
	logo.add_theme_constant_override("outline_size", 0)
	nav.add_child(logo)
	var stripe := ColorRect.new()
	stripe.color = UI.OLIVE
	stripe.custom_minimum_size = Vector2(120, 3)
	stripe.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nav.add_child(stripe)
	nav.add_child(UI.label("TACTICAL SHOOTER  ·  OFFLINE AND LAN", UI.SIZE_SMALL, UI.OLIVE_BRIGHT))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	nav.add_child(gap)
	_continue_button = _nav_button(nav, "Continue", func() -> void: main.start_playing())
	_continue_button.name = "Continue"
	_nav.single = _nav_button(nav, "Single Player", func() -> void: show_menu_page("single"))
	_nav.loadouts = _nav_button(nav, "Loadouts", func() -> void: open_loadouts())
	_nav.loadouts.name = "LoadoutsButton"
	_nav.challenges = _nav_button(nav, "Challenges", func() -> void: open_challenges())
	_nav.challenges.name = "ChallengesButton"
	var lan := _nav_button(nav, "Multiplayer", func() -> void: main.open_lan())
	lan.name = "LanButton"
	lan.visible = main != null and main.lan_available()  # LAN needs the desktop build (UDP)
	_nav_button(nav, "Player Profile", func() -> void: open_profile())
	_nav.settings = _nav_button(nav, "Settings", func() -> void: show_menu_page("settings"))
	_nav.credits = _nav_button(nav, "Credits", func() -> void: show_menu_page("credits"))
	if not OS.has_feature("web"):
		_nav_button(nav, "Exit Game", func() -> void: main.quit_game()).name = "ExitGame"
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nav.add_child(fill)
	var ver := UI.label("VERSION %s" % _version, UI.SIZE_SMALL, UI.FAINT)
	ver.name = "Version"
	nav.add_child(ver)

	# Top right: who is playing.
	var card := UI.panel(Vector2(16, 10))
	_menu.add_child(card)
	_place(card, Control.PRESET_TOP_RIGHT, Rect2(-360, 40, 320, 80))
	card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_player_card = VBoxContainer.new()
	_player_card.add_theme_constant_override("separation", 3)
	card.add_child(_player_card)

	# Right: the section's page.
	var area := Control.new()
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(area)
	_place(area, Control.PRESET_FULL_RECT, Rect2(400, 150, -440, -190))
	_pages.single = _build_single_page(area)
	menu_settings = SettingsPanel.new()
	menu_settings.graphics_changed.connect(_graphics_changed)
	menu_settings.closed.connect(func() -> void: show_menu_page("single"))
	_pages.settings = _centered(area, menu_settings)
	_pages.credits = _build_credits(area)
	# The weapon selection screen covers the whole menu (it needs the room).
	weapon_select = WeaponSelect.new()
	weapon_select.chosen.connect(_weapons_chosen)
	weapon_select.closed.connect(func() -> void: show_menu_page("single"))
	var cover := UI.backdrop(0.82)
	cover.name = "WeaponsPage"
	_menu.add_child(cover)
	_centered(cover, weapon_select)
	_pages.weapons = cover
	# Phase 20: the Loadouts page (over the menu, like the weapons page) and the
	# customization screen (the whole window, opaque).
	loadouts_page = LoadoutsPage.new()
	loadouts_page.closed.connect(func() -> void: show_menu_page("single"))
	loadouts_page.customize.connect(func(id: String) -> void: open_customize(id))
	var lcover := UI.backdrop(0.86)
	lcover.name = "LoadoutsPage"
	_menu.add_child(lcover)
	_centered(lcover, loadouts_page)
	_pages.loadouts = lcover
	customize = WeaponCustomize.new()
	customize.closed.connect(func() -> void:
		if main != null:
			loadouts_page.open(main, customize.loadout_id)
		show_menu_page("loadouts"))
	_menu.add_child(customize)
	show_menu_page("single")


func _nav_button(parent: Control, text: String, action: Callable) -> Button:
	var b := UI.button(text.to_upper(), action, false, 18)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 44)
	parent.add_child(b)
	return b


func _centered(area: Control, c: Control) -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(center)
	center.add_child(c)
	return center


func show_menu_page(page: String) -> void:
	menu_page = page
	for k in _pages:
		_pages[k].visible = k == page
	for k in _nav:
		(_nav[k] as Button).add_theme_color_override("font_color", UI.OLIVE_BRIGHT if k == page else UI.INK)


func _build_single_page(area: Control) -> Control:
	var card := UI.panel(Vector2(26, 14))
	card.custom_minimum_size = Vector2(760, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)  # (Phase 24: room for the bot options row at 720 p)
	card.add_child(box)
	box.add_child(UI.label("SINGLE PLAYER  ·  ARENA MATCH AGAINST BOTS", UI.SIZE_HEADING, INK))
	for key in ["map", "mode", "size", "score", "time", "difficulty", "bot_options", "weapons"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)
		_option_rows[key] = row
		if key == "map":
			# The chosen map: a small preview, its description, size and players (Phase 13).
			var map_box := HBoxContainer.new()
			map_box.add_theme_constant_override("separation", 10)
			box.add_child(map_box)
			var pad := Control.new()
			pad.custom_minimum_size = Vector2(120, 0)  # (under the row labels)
			map_box.add_child(pad)
			_map_preview = TextureRect.new()
			_map_preview.name = "MapPreview"
			_map_preview.custom_minimum_size = Vector2(112, 63)
			_map_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_map_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			map_box.add_child(_map_preview)
			_map_info = UI.label("", UI.SIZE_SMALL, UI.DIM)
			_map_info.name = "MapInfo"
			_map_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_map_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_map_info.custom_minimum_size = Vector2(300, 0)
			map_box.add_child(_map_info)
			# Phase 23: the weather (the map's default, or a choice), beside the map.
			var wbox := VBoxContainer.new()
			wbox.add_theme_constant_override("separation", 2)
			map_box.add_child(wbox)
			wbox.add_child(UI.label("Weather", UI.SIZE_SMALL, UI.DIM))
			weather_pick = OptionButton.new()
			weather_pick.name = "WeatherPick"
			weather_pick.focus_mode = Control.FOCUS_NONE
			weather_pick.custom_minimum_size = Vector2(170, 30)
			weather_pick.add_theme_font_size_override("font_size", 14)
			for w in ["map"] + Weather.IDS:
				weather_pick.add_item(Weather.label(w))
				weather_pick.set_item_metadata(weather_pick.item_count - 1, w)
			weather_pick.item_selected.connect(func(i: int) -> void: _choose("weather", String(weather_pick.get_item_metadata(i))))
			wbox.add_child(weather_pick)
	_menu_summary = UI.label("", UI.SIZE_SMALL + 1, UI.DIM)
	box.add_child(_menu_summary)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	box.add_child(actions)
	var start := UI.button("START MATCH", func() -> void:
		var chosen := _menu_settings.duplicate()
		chosen.countdown = MatchSettings.COUNTDOWN  # "get ready" before the shooting starts
		main.play_match(chosen), true, 19)
	start.name = "StartMatch"
	start.custom_minimum_size = Vector2(0, 46)
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(start)
	var range_b := UI.button("Training Ground", func() -> void: main.play("range", main.difficulty), false, 17)
	range_b.name = "TrainingGround"
	range_b.custom_minimum_size = Vector2(220, 46)
	actions.add_child(range_b)
	var help := UI.label("WASD move  ·  Mouse look  ·  Left click fire  ·  Right click aim  ·  R reload  ·  G grenade  ·  Tab scores  ·  Esc pause",
			UI.SIZE_SMALL, UI.FAINT)
	box.add_child(help)
	return _centered(area, card)


func _build_credits(area: Control) -> Control:
	var card := UI.panel(Vector2(26, 20))
	card.custom_minimum_size = Vector2(700, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	box.add_child(UI.label("CREDITS", UI.SIZE_HEADING, INK))
	for part in [
		["Game", "Iron Line: original design, code, levels and synthesised sounds."],
		["Engine", "Godot Engine 4.4 (MIT licence)."],
		["Art", "Kenney and Quaternius models and textures, Poly Haven textures, trees and rocks (CC0)."],
		["Sound", "SFX Kit by Wyzowl, Freesound recordings and Kenney sound packs (CC0)."],
		["Details", "Every asset, author and licence is listed in CREDITS.md, shipped with the game's source."],
	]:
		box.add_child(UI.section(part[0]))
		var l := UI.label(part[1], UI.SIZE_BODY, INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)
	var back := UI.button("Back", func() -> void: show_menu_page("single"), true)
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	back.custom_minimum_size = Vector2(160, 40)
	box.add_child(back)
	return _centered(area, card)


func _refresh_player_card() -> void:
	for c in _player_card.get_children():
		_player_card.remove_child(c)
		c.queue_free()
	if main == null or main.profile == null:
		return
	var p = main.profile
	var rk := Progression.rank_info(p.xp)
	var top := HBoxContainer.new()
	_player_card.add_child(top)
	var n := UI.label(String(p.name), 18, INK)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(n)
	top.add_child(UI.tag(String(rk.name).to_upper(), UI.GOLD, 11))
	if p.title() != "":
		var tl := UI.label(p.title(), UI.SIZE_SMALL, UI.OLIVE_BRIGHT)
		tl.name = "PlayerTitle"
		_player_card.add_child(tl)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = float(rk.progress)
	bar.custom_minimum_size = Vector2(0, 6)
	_player_card.add_child(bar)
	var xp_text := "%d XP" % p.xp + ("" if int(rk.next_xp) < 0 else "   ·   %d to %s" % [int(rk.next_xp) - p.xp, rk.next_name])
	var xl := UI.label(xp_text, UI.SIZE_SMALL, UI.DIM)
	xl.name = "PlayerXP"
	_player_card.add_child(xl)


func _refresh_menu() -> void:
	var s := _menu_settings
	var tdm: bool = MatchSettings.is_team_mode(String(s.mode))
	var options := {
		"map": ["Map", MapCatalog.ORDER.map(func(m: String) -> Array: return [MapCatalog.name_of(m), m, String(s.get("map", "compound")) == m])],
		"mode": ["Mode", MatchSettings.MODES.map(func(m: String) -> Array: return [MatchSettings.MODE_LABELS[m], m, s.mode == m])],
		"size": ["Teams" if tdm else "Opponents",
				MatchSettings.TEAM_SIZES.map(func(n: int) -> Array: return ["%dv%d" % [n, n], n, int(s.enemies) == n]) if tdm
				else MatchSettings.FFA_BOTS.map(func(n: int) -> Array: return ["%d bots" % n, n, int(s.ffa_bots) == n])],
		"score": ["Score limit", (MatchSettings.SCORE_LIMITS[s.mode] as Array).map(func(n: int) -> Array: return ["%d %s" % [n, "points" if s.mode == "dom" else "kills"], n, int(s.score_limit) == n])],
		"time": ["Time limit", MatchSettings.TIME_LIMITS.map(func(n: int) -> Array: return ["%d min" % (n / 60), n, int(s.time_limit) == n])],
		"difficulty": ["Bots", BotSkill.LEVELS.map(func(l: String) -> Array: return [BotSkill.label(l), l, s.difficulty == l])],
	}
	_bot_options_row(_option_rows.bot_options)
	for key in options:
		var row: HBoxContainer = _option_rows[key]
		for child in row.get_children():
			row.remove_child(child)
			child.queue_free()
		var name_label := UI.label(String(options[key][0]), UI.SIZE_BODY, UI.DIM)
		name_label.custom_minimum_size = Vector2(120, 0)
		row.add_child(name_label)
		for opt in options[key][1]:
			var b := Button.new()
			b.text = String(opt[0])
			b.toggle_mode = true
			b.button_pressed = bool(opt[2])
			if opt.size() > 3 and main != null and main.profile.level() < int(opt[3]):
				# Not unlocked yet: shown (short name), with the level that unlocks it.
				b.text = "%s  (Lv %d)" % [b.text.get_slice(" ", 0), int(opt[3])]
				b.tooltip_text = "%s unlocks at level %d" % [String(opt[0]), int(opt[3])]
				b.disabled = true
				b.button_pressed = false
			b.custom_minimum_size = Vector2(80, 32)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.clip_text = true  # (never wider than the card: long names end in "…")
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			b.focus_mode = Control.FOCUS_NONE
			var value = opt[1]
			b.pressed.connect(func() -> void: _choose(key, value))
			row.add_child(b)
	_weapons_row(_option_rows.weapons)
	_menu_summary.text = MatchSettings.describe(s)
	var map_id := String(s.get("map", "compound"))
	var info: Dictionary = MapCatalog.info(map_id)
	_map_info.text = "%s\n%s   ·   %s" % [String(info.description), String(info.size), String(info.players)]
	_map_preview.texture = MapCatalog.preview(map_id)
	if weather_pick != null:
		var wid := String(s.get("weather", "map"))
		weather_pick.set_item_text(0, "Map default (%s)" % Weather.label(MapCatalog.weather_of(map_id)))
		for i in weather_pick.item_count:
			if String(weather_pick.get_item_metadata(i)) == wid:
				weather_pick.select(i)


## Phase 24: the bots' options: friendly bots (team modes; the Teams row sets the
## enemies), squads, personality variety and adaptive difficulty (single player).
func _bot_options_row(row: HBoxContainer) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	var s := _menu_settings
	var tdm: bool = MatchSettings.is_team_mode(String(s.mode))
	var name_label := UI.label("Bot options", UI.SIZE_BODY, UI.DIM)
	name_label.custom_minimum_size = Vector2(120, 0)
	row.add_child(name_label)
	var picks := []
	if tdm:
		var allies := []
		for n in range(0, mini(MatchSettings.MAX_BOTS - int(s.enemies), 6) + 1):
			allies.append(["%d friendly" % n, n])
		picks.append(["BotAllies", "allies", allies, int(s.allies)])
		picks.append(["BotSquads", "squads", [["Squads on", true], ["Squads off", false]], bool(s.get("squads", true))])
	picks.append(["BotPersonalities", "personalities", Personality.VARIETY.map(func(v: String) -> Array: return [
			"Mixed bots" if v == "mixed" else "Standard bots", v]), String(s.get("personalities", "mixed"))])
	picks.append(["BotAdaptive", "adaptive", Adaptive.RANGES.map(func(r: int) -> Array: return [
			"Adaptive off" if r == 0 else "Adaptive %s" % Adaptive.RANGE_LABELS[r], r]), Settings.adaptive_range])
	for p in picks:
		var pick := OptionButton.new()
		pick.name = String(p[0])
		pick.focus_mode = Control.FOCUS_NONE
		pick.custom_minimum_size = Vector2(0, 32)
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.clip_text = true
		for opt in p[2]:
			pick.add_item(String(opt[0]))
			pick.set_item_metadata(pick.item_count - 1, opt[1])
			if opt[1] == p[3]:
				pick.select(pick.item_count - 1)
		pick.tooltip_text = {"allies": "Bots on your team", "squads": "Bots move and share sightings in small squads",
				"personalities": "Mixed: bots with different personalities (aggressive, defensive, support, scout, veteran); Standard: all alike",
				"adaptive": "Adaptive difficulty: between matches, nudges the bots towards how you're doing"}.get(String(p[1]), "")
		var key := String(p[1])
		pick.item_selected.connect(func(i: int) -> void: _choose(key, pick.get_item_metadata(i)))
		row.add_child(pick)
	if Settings.adaptive_range > 0:
		row.tooltip_text = "Adaptive difficulty: the bots get a little better after a clear win and a little easier after a clear loss, between matches only, within the range chosen. XP is always for the difficulty you chose."


## The "Weapons" row (Phase 18): the chosen primary and sidearm, and the button that
## opens the weapon selection screen.
func _weapons_row(row: HBoxContainer) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	var name_label := UI.label("Loadout", UI.SIZE_BODY, UI.DIM)
	name_label.custom_minimum_size = Vector2(120, 0)
	row.add_child(name_label)
	# Phase 20: which loadout to take into the match (the active one).
	if main != null:
		var pick := OptionButton.new()
		pick.name = "LoadoutPick"
		pick.focus_mode = Control.FOCUS_NONE
		pick.custom_minimum_size = Vector2(190, 32)
		var data: Dictionary = main.profile.loadouts
		for l in data.get("items", []):
			pick.add_item(String(l.name))
			pick.set_item_metadata(pick.item_count - 1, String(l.id))
			if String(l.id) == String(data.get("active", "")):
				pick.select(pick.item_count - 1)
		pick.item_selected.connect(func(i: int) -> void:
			main.select_loadout(String(pick.get_item_metadata(i))))
		row.add_child(pick)
	var s := _menu_settings
	var chosen := UI.label("%s   ·   %s" % [String(WeaponData.WEAPONS[String(s.primary)].name), String(WeaponData.WEAPONS[String(s.get("sidearm", "pistol"))].name)],
			UI.SIZE_BODY, UI.INK)
	chosen.name = "ChosenWeapons"
	chosen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(chosen)
	var b := UI.button("Choose weapons", open_weapon_select, false, 15)
	b.name = "ChooseWeapons"
	b.custom_minimum_size = Vector2(150, 32)
	row.add_child(b)
	var lb := UI.button("Loadouts", open_loadouts, false, 15)
	lb.name = "OpenLoadouts"
	lb.custom_minimum_size = Vector2(110, 32)
	row.add_child(lb)


## Phase 21: the Challenges page, built the first time (not at startup, never in a
## match), over the menu like the Loadouts page.
func open_challenges(which := "") -> void:
	if main == null:
		return
	if challenges_page == null:
		challenges_page = ChallengesPage.new()
		challenges_page.closed.connect(func() -> void: show_menu_page("single"))
		var cover := UI.backdrop(0.86)
		cover.name = "ChallengesPage"
		_menu.add_child(cover)
		_centered(cover, challenges_page)
		_pages.challenges = cover
	challenges_page.open(main, which)
	show_menu_page("challenges")


func refresh_player_card() -> void:
	_refresh_player_card()


## Phase 20: the Loadouts page.
func open_loadouts(id := "") -> void:
	if main == null:
		return
	loadouts_page.open(main, id)
	show_menu_page("loadouts")


## Phase 20: the customization screen for loadout `id`.
func open_customize(id: String, slot := "primary") -> void:
	if main == null:
		return
	customize.open(main, id, slot)


## Phase 20: the active loadout changed (main.gd apply_active_loadout): the menu shows
## its weapons.
func loadout_changed() -> void:
	if main == null:
		return
	_menu_settings.primary = main.match_settings.primary
	_menu_settings.sidearm = main.match_settings.sidearm
	if _option_rows.has("weapons"):
		_refresh_menu.call_deferred()


func open_weapon_select() -> void:
	var s := _menu_settings
	weapon_select.open(String(s.primary), String(s.get("sidearm", "pistol")),
			main.profile.level() if main != null else 99, main.profile.loadout_configs() if main != null else {},
			main.profile if main != null else null)
	show_menu_page("weapons")


func _weapons_chosen(primary: String, sidearm: String) -> void:
	_menu_settings.primary = primary
	_menu_settings.sidearm = sidearm
	if main != null:
		# Phase 20: the choice goes into the active loadout (saved).
		var data: Dictionary = main.profile.loadouts
		var id := String(Loadouts.active(data).id)
		Loadouts.set_weapon(data, id, "primary", primary, main.profile.level())
		Loadouts.set_weapon(data, id, "secondary", sidearm, main.profile.level())
		main.profile.save()
		# The training ground uses the remembered choice too.
		main.match_settings.primary = primary
		main.match_settings.sidearm = sidearm
		var remembered: Dictionary = Settings.match_settings.duplicate()
		remembered.primary = primary
		remembered.sidearm = sidearm
		Settings.match_settings = remembered
	_refresh_menu.call_deferred()


func _choose(key: String, value) -> void:
	var s := _menu_settings
	match key:
		"map":
			s.map = value
			EnvironmentKit.use_map(String(value))  # load its look while you choose the rest
		"mode":
			s.mode = value
			var limits: Array = MatchSettings.SCORE_LIMITS[value]
			if int(s.score_limit) not in limits:
				s.score_limit = limits[1]
		"size":
			if MatchSettings.is_team_mode(String(s.mode)):
				s.merge(MatchSettings.with_team_size(s, int(value)), true)
			else:
				s.ffa_bots = int(value)
		"score":
			s.score_limit = int(value)
		"time":
			s.time_limit = int(value)
		"difficulty":
			s.difficulty = value
			main.difficulty = value
		"weather":
			s.weather = value
		"allies":
			s.allies = clampi(int(value), 0, MatchSettings.MAX_BOTS - int(s.enemies))
		"squads":
			s.squads = bool(value)
		"personalities":
			s.personalities = String(value)
		"adaptive":
			Settings.adaptive_range = int(value)
			Settings.save_settings()
	_refresh_menu.call_deferred()  # not while the pressed button is handling its signal


func _menu_button(parent: Control, text: String, action: Callable, primary := false) -> Button:
	var b := UI.button(text, action, primary, 18)
	b.custom_minimum_size = Vector2(0, 44)
	parent.add_child(b)
	return b


# --- The pause menu -------------------------------------------------------------------

func _build_pause_panel(root: Control) -> void:
	_pause_panel = UI.backdrop(0.72)
	_pause_panel.name = "PauseMenu"
	_pause_panel.visible = false
	root.add_child(_pause_panel)

	_pause_card = UI.panel(Vector2(28, 22))
	_pause_card.custom_minimum_size = Vector2(400, 0)
	_centered(_pause_panel, _pause_card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 9)
	_pause_card.add_child(box)
	_pause_title = UI.label("PAUSED", 30, INK, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_pause_title)
	_pause_sub = UI.label("", UI.SIZE_SMALL, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_pause_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_pause_sub)
	_menu_button(box, "Resume", func() -> void: main.start_playing(), true).name = "Resume"
	_menu_button(box, "Settings", func() -> void: _show_pause_page("settings")).name = "PauseSettings"
	_menu_button(box, "Controls", func() -> void: _show_pause_page("controls")).name = "PauseControls"
	_reset_button = _menu_button(box, "Reset range statistics", func() -> void: weapon.reset_stats())
	_leave_button = _menu_button(box, "Leave Match", func() -> void: _ask_leave_match())
	_leave_button.name = "LeaveMatch"
	_menu_button(box, "Main Menu", func() -> void: _ask_main_menu()).name = "PauseMainMenu"

	pause_settings = SettingsPanel.new()
	pause_settings.graphics_changed.connect(_graphics_changed)
	pause_settings.closed.connect(func() -> void: _show_pause_page("card"))
	_centered(_pause_panel, pause_settings)

	_controls_card = UI.panel(Vector2(26, 20))
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 12)
	_controls_card.add_child(cv)
	cv.add_child(UI.label("CONTROLS", UI.SIZE_HEADING, INK))
	cv.add_child(SettingsPanel.controls_grid())
	cv.add_child(UI.label("Gamepads work too. Sensitivity and invert look are in Settings  ›  Controls.", UI.SIZE_SMALL, UI.DIM))
	var cb := UI.button("Back", func() -> void: _show_pause_page("card"), true)
	cb.size_flags_horizontal = Control.SIZE_SHRINK_END
	cb.custom_minimum_size = Vector2(160, 40)
	cv.add_child(cb)
	_centered(_pause_panel, _controls_card)

	_confirm = UI.panel(Vector2(28, 22))
	_confirm.name = "Confirm"
	_confirm.custom_minimum_size = Vector2(460, 0)
	var fv := VBoxContainer.new()
	fv.add_theme_constant_override("separation", 14)
	_confirm.add_child(fv)
	fv.add_child(UI.label("ARE YOU SURE?", UI.SIZE_HEADING, UI.WARN))
	_confirm_text = UI.label("", UI.SIZE_BODY, INK)
	_confirm_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_text.custom_minimum_size = Vector2(400, 0)
	fv.add_child(_confirm_text)
	var fb := HBoxContainer.new()
	fb.add_theme_constant_override("separation", 10)
	fv.add_child(fb)
	var stay := UI.button("Stay", func() -> void: _show_pause_page("card"), true)
	stay.name = "ConfirmStay"
	stay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fb.add_child(stay)
	var go := UI.button("Leave", func() -> void: confirm())
	go.name = "ConfirmLeave"
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.add_theme_color_override("font_color", UI.DANGER)
	fb.add_child(go)
	_centered(_pause_panel, _confirm)
	_show_pause_page("card")


## "card", "settings", "controls" or "confirm".
func _show_pause_page(page: String) -> void:
	_pause_card.get_parent().visible = page == "card"
	pause_settings.get_parent().visible = page == "settings"
	_controls_card.get_parent().visible = page == "controls"
	_confirm.get_parent().visible = page == "confirm"


func pause_page() -> String:
	for pair in [["card", _pause_card], ["settings", pause_settings], ["controls", _controls_card], ["confirm", _confirm]]:
		if (pair[1] as Control).get_parent().visible:
			return pair[0]
	return ""


func _in_match() -> bool:
	return main != null and (skirmish != null or main.lan_client_match)


func _refresh_pause() -> void:
	var lan_client: bool = main.lan_client_match
	var lan_host: bool = main.network != null and main.network.is_online() and not lan_client
	_reset_button.visible = skirmish == null and not lan_client
	_leave_button.visible = _in_match()
	_leave_button.text = "End Match for Everyone" if lan_host and main.lan_match_running() else "Leave Match"
	if lan_client or lan_host:
		_pause_sub.text = "The match keeps running for the others while this menu is open."
	elif skirmish != null:
		_pause_sub.text = MatchSettings.describe(skirmish.settings)
	else:
		_pause_sub.text = "Training ground"


func _ask(text: String, action: Callable) -> void:
	_confirm_text.text = text
	_confirm_action = action
	_show_pause_page("confirm")


## Confirms the question showing (tests press this too).
func confirm() -> void:
	var a := _confirm_action
	_confirm_action = Callable()
	_show_pause_page("card")
	if a.is_valid():
		a.call()


func _ask_leave_match() -> void:
	if main.lan_client_match:
		_ask("Leave the match? You leave this LAN game, earn no XP for the match, and it counts as abandoned in your profile.",
				func() -> void: main.back_to_menu())
	elif main.network != null and main.network.is_online() and main.lan_match_running():
		_ask("End the match for everyone? All players go back to the lobby. It counts as abandoned in your profile.",
				func() -> void: main.back_to_menu())
	else:
		_ask("Leave this match? It ends here and earns no XP.", func() -> void:
			main.started = false  # (no "Continue" back into it)
			main.back_to_menu())


func _ask_main_menu() -> void:
	var lan: bool = main.network != null and main.network.is_online()
	if lan:
		_ask("Go back to the main menu? You leave the LAN game%s." % (
				" and this match, which counts as abandoned in your profile" if main.lan_client_match or main.lan_match_running() else ""),
				func() -> void: main.leave_lan_to_menu())
	else:
		main.back_to_menu()  # the match waits: Continue picks it up


## For tests: the graphics buttons by label, the audio sliders, the mute box
## (the pause menu's settings screen).
var graphics_buttons: Dictionary:
	get:
		return pause_settings.graphics_buttons
var audio_sliders: Dictionary:
	get:
		return pause_settings.audio_sliders
var mute_box: CheckBox:
	get:
		return pause_settings.mute_box


func restore_audio_defaults() -> void:
	pause_settings.restore_audio_defaults()


## Every button in the game clicks (UI bus), whenever it's made.
func _click_on_press(n: Node) -> void:
	if n is BaseButton and not n.has_meta("clicks"):
		n.set_meta("clicks", true)
		(n as BaseButton).pressed.connect(func() -> void:
			if is_inside_tree():
				Sfx.ui(self, "ui_click"))


func _graphics_changed() -> void:
	if main != null:
		main.apply_graphics()
	Settings.save_settings()


## state: "start" (main menu), "playing", "paused", "ended", "lan".
func show_state(state: String) -> void:
	if state != "start":
		_profile_panel.visible = false
	_menu.visible = state == "start"
	_pause_panel.visible = state == "paused"
	_hud.visible = state in ["playing", "paused", "ended"]
	if state == "paused":
		_show_pause_page("card")
		_refresh_pause()
	if state != "ended":
		results.close()
	if state == "start" and main != null:
		var finished: bool = skirmish != null and skirmish.over
		_continue_button.visible = main.started and not finished
		_menu_settings = main.match_settings.duplicate()
		_menu_settings.player_plays = true
		_refresh_menu()
		_refresh_player_card()
		show_menu_page("single")
	if state == "ended" and skirmish != null:
		results.open(skirmish.result, skirmish, player)


func is_end_screen_open() -> bool:
	return results.is_open()


func is_menu_open() -> bool:
	return _menu.visible


func is_pause_menu_open() -> bool:
	return _pause_panel.visible


# --- Events -------------------------------------------------------------------------

func _on_hit(info: Dictionary) -> void:
	hit_marker_time = 0.3
	if info.killed:
		_hit_kind = "kill"
	elif info.zone == "head":
		_hit_kind = "headshot"
	else:
		_hit_kind = "hit"
	Sfx.ui(self, _hit_kind, -6.0)


func _on_damaged(_amount: int, from: Vector3, _attacker) -> void:
	_damage_marks.append({"from": from, "time": 1.4})
	if _damage_marks.size() > 6:
		_damage_marks.pop_front()
	_hurt_flash = 1.0
	Sfx.play(self, "hurt", -4.0, 0.1)


## Domination: a zone captured or neutralised: a banner, a sound, a line in the feed.
func _on_zone_event(id: String, kind: String, team: int) -> void:
	var who: String = skirmish.team_name(team) if skirmish != null else "Team %d" % team
	var text := "%s %s %s" % [who, "captured" if kind == "captured" else "neutralized", id]
	_banner.text = text.to_upper()
	_banner.add_theme_color_override("font_color", UI.ALLY if team == int(player.team) else UI.ENEMY)
	_banner_time = 2.5
	_banner.modulate.a = 1.0
	Sfx.ui(self, "notify_promotion" if team == int(player.team) and kind == "captured" else "notify_end", -4.0)
	add_note(text, 6.0)


func last_banner() -> String:
	return _banner.text if _banner_time > 0.0 else ""


func _on_kill(killer, victim, headshot: bool) -> void:
	var who: String = killer.display_name() if killer != null else "The world"
	var text := "%s  killed  %s" % [who, victim.display_name()]
	if headshot:
		text += "  (headshot)"
	var mine: bool = killer == player or victim == player
	_feed.append({"text": text, "time": FEED_TIME, "mine": mine})
	if _feed.size() > KillFeed.MAX:
		_feed.pop_front()
	var team_mode: bool = skirmish != null and skirmish.is_team_mode()
	var my_team: int = int(player.team) if player != null else 0
	killfeed.add_kill({
		"killer": "You" if killer == player else who,
		"killer_color": UI.GOLD if killer == player else (UI.team_color(int(killer.team), my_team, team_mode) if killer != null and "team" in killer else UI.DIM),
		"killer_bot": _is_bot(killer),
		"weapon": kill_weapon(killer, victim),
		"victim": "You" if victim == player else String(victim.display_name()),
		"victim_color": UI.GOLD if victim == player else (UI.team_color(int(victim.team), my_team, team_mode) if "team" in victim else INK),
		"victim_bot": _is_bot(victim),
		"headshot": headshot, "mine": mine}, FEED_TIME)


func _is_bot(s) -> bool:
	if s == null or not is_instance_valid(s):
		return false
	if "is_bot" in s:
		return bool(s.is_bot)
	return "brain" in s


## The weapon named in the kill feed: an explosive for a blast kill (the zone the
## authority recorded), otherwise the weapon the killer is holding.
func kill_weapon(killer, victim) -> String:
	if killer == null or not is_instance_valid(killer):
		return ""
	var id := ""
	if "arsenal" in killer and killer.arsenal != null:
		id = String(killer.arsenal.weapon_id())
	elif "shown" in killer:
		id = String(killer.shown.get("weapon_id", ""))
	if victim != null and is_instance_valid(victim) and String(victim.get_meta("last_hit_zone", "")) == "blast":
		return String(WeaponData.WEAPONS[id].name).get_slice(" ", 0) if id == "launcher" else "Grenade"
	if id == "" or not WeaponData.WEAPONS.has(id):
		return ""
	return String(WeaponData.WEAPONS[id].name).get_slice(" ", 0)


## A line of information in the kill feed (LAN notes), shown for `seconds`.
func add_note(text: String, seconds := 12.0) -> void:
	_feed.append({"text": text, "time": seconds, "mine": false})
	if _feed.size() > KillFeed.MAX:
		_feed.pop_front()
	killfeed.add_note(text, seconds)


## The line at the top of the screen: team scores, or your score and the leader's.
func match_status() -> String:
	if skirmish == null:
		return ""
	var limit := int(skirmish.settings.score_limit)
	if skirmish.is_team_mode():
		return "%s  %d   —   %d  %s      (first to %d%s)" % [skirmish.team_name(0), skirmish.team_score(0),
				skirmish.team_score(1), skirmish.team_name(1), limit, " points" if skirmish.mode == "dom" else ""]
	var rows: Array = skirmish.scoreboard()
	var lead: Dictionary = rows[0] if not rows.is_empty() else {}
	var lead_text := "Leader: %s %d" % [lead.name, lead.kills] if not lead.is_empty() else ""
	if skirmish.settings.player_plays:
		return "You %d   ·   %s      (first to %d)" % [skirmish.player_kills, lead_text, limit]
	return "%s      (first to %d)" % [lead_text, limit]


func kill_feed_lines() -> Array:
	return _feed.map(func(e: Dictionary) -> String: return e.text)


# --- Every frame (cheap: text changes only when its value does) -------------------------

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	hit_marker_time = maxf(hit_marker_time - delta, 0.0)
	_hurt_flash = maxf(_hurt_flash - delta * 2.5, 0.0)
	for m in _damage_marks:
		m.time -= delta
	_damage_marks = _damage_marks.filter(func(m: Dictionary) -> bool: return m.time > 0.0)
	for e in _feed:
		e.time -= delta
	_feed = _feed.filter(func(e: Dictionary) -> bool: return e.time > 0.0)

	_match_panel.visible = skirmish != null
	_scoreboard.visible = false
	_text_wait -= delta
	var refresh_text := _text_wait <= 0.0
	if refresh_text:
		_text_wait = TEXT_REFRESH
	var stats := _last_stats
	if skirmish != null and refresh_text:
		stats = "K %d   D %d   ·   Bots %s" % [skirmish.player_kills, skirmish.player_deaths,
				String(BotSkill.get_skill(skirmish.difficulty).label)]
		var status := match_status()
		if status != _last_status:
			_last_status = status
			_match_label.text = status
		var t := ceili(skirmish.time_left)
		_timer_label.visible = int(skirmish.settings.time_limit) > 0
		if _timer_label.visible and t != _last_timer:
			_last_timer = t
			_timer_label.text = "%d:%02d" % [t / 60, t % 60]
			_timer_label.add_theme_color_override("font_color", UI.DANGER if t <= 30 else UI.DIM)
	if skirmish != null:
		var timed: bool = int(skirmish.settings.time_limit) > 0
		if main.playing and Input.is_action_pressed("scoreboard"):
			_scoreboard.visible = true
			_scoreboard_refresh -= delta
			if _scoreboard_refresh <= 0.0:
				_scoreboard_refresh = 0.25
				_scoreboard_title.text = MatchSettings.describe(skirmish.settings)
				if timed and not skirmish.over:
					var left := ceili(maxf(skirmish.time_left, 0.0))
					_scoreboard_title.text += "   ·   %d:%02d left" % [left / 60, left % 60]
				_fill_score_grid(_scoreboard_grid, skirmish.scoreboard())
		else:
			_scoreboard_refresh = 0.0
	elif skirmish == null and refresh_text:
		stats = "Shots %d   Hits %d   Accuracy %d%%\nHeadshots %d   Targets down %d" % [
			weapon.shots_fired, weapon.shots_hit, int(round(weapon.accuracy() * 100.0)),
			weapon.headshots, weapon.kills]
	if stats != _last_stats:
		_last_stats = stats
		_stats.text = stats

	# The countdown before the match, then FIGHT for a moment (Phase 13).
	var cd: float = float(skirmish.countdown_left) if skirmish != null and "countdown_left" in skirmish else 0.0
	_fight_time = maxf(_fight_time - delta, 0.0)
	if cd > 0.0:
		_countdown_sub.text = "GET READY"
		_countdown_label.text = str(ceili(cd))
	elif _fight_time > 0.0:
		_countdown_sub.text = ""
		_countdown_label.text = "FIGHT"
		_countdown_label.modulate.a = clampf(_fight_time / 0.4, 0.0, 1.0)
	else:
		_countdown_sub.text = ""
		_countdown_label.text = ""
		_countdown_label.modulate.a = 1.0
	if _banner_time > 0.0:
		_banner_time = maxf(_banner_time - delta, 0.0)
		_banner.modulate.a = clampf(_banner_time / 0.5, 0.0, 1.0)
	var dead: bool = not player.alive
	_death_box.visible = dead
	if dead and skirmish != null:
		_death_title.text = ("KILLED BY " + skirmish.last_killer_name.to_upper()) if skirmish.last_killer_name != "" else "KILLED"
		_death_sub.text = "Respawning in %d" % ceili(maxf(skirmish.player_respawn_left, 0.0))
	_draw.queue_redraw()


func _on_draw() -> void:
	if player == null or not is_instance_valid(player):
		return
	var size := _draw.size
	var center := size * 0.5

	# Red edges: a flash when hit, and a steady glow when health is low.
	var hp := float(player.health) / float(player.max_health)
	var red := maxf(_hurt_flash * 0.28, (1.0 - hp / 0.5) * 0.3 if hp < 0.5 else 0.0)
	if red > 0.01:
		# A soft edge: thin frames, stronger towards the screen's border.
		var steps := 8
		var band := size.y * 0.16
		for i in steps:
			var t := float(i) / steps
			var inset := band * t
			var w := band / steps
			var c := Color(0.75, 0.05, 0.03, red * (1.0 - t) * 0.6)
			_draw.draw_rect(Rect2(inset, inset, size.x - inset * 2.0, w), c)
			_draw.draw_rect(Rect2(inset, size.y - inset - w, size.x - inset * 2.0, w), c)
			_draw.draw_rect(Rect2(inset, inset + w, w, size.y - (inset + w) * 2.0), c)
			_draw.draw_rect(Rect2(size.x - inset - w, inset + w, w, size.y - (inset + w) * 2.0), c)

	if not player.alive:
		return

	# Where damage came from: a red wedge around the crosshair pointing at the shooter.
	for m in _damage_marks:
		var to: Vector3 = m.from - player.global_position
		var local: Vector3 = player.global_basis.inverse() * to
		var ang := atan2(local.x, -local.z)
		var dir := Vector2(sin(ang), -cos(ang))
		var side := Vector2(-dir.y, dir.x)
		var tip := center + dir * 130.0
		var alpha := clampf(float(m.time) / 1.4, 0.0, 1.0) * 0.85
		_draw.draw_colored_polygon(PackedVector2Array([tip, center + dir * 100.0 + side * 22.0, center + dir * 100.0 - side * 22.0]),
				Color(0.95, 0.15, 0.1, alpha))

	# Sniper scope: black around a round view, with fine crosshairs.
	if weapon.is_scoped():
		var r := size.y * 0.46
		# (Phase 17) a scope's own overlay picture, when its ADS profile has one.
		var overlay: Texture2D = weapon.ads_profile.scope_overlay if weapon.ads_profile != null else null
		if overlay != null:
			_draw.draw_rect(Rect2(0, 0, center.x - r, size.y), Color.BLACK)
			_draw.draw_rect(Rect2(center.x + r, 0, size.x - center.x - r, size.y), Color.BLACK)
			_draw.draw_texture_rect(overlay, Rect2(center - Vector2(r, r), Vector2(r, r) * 2.0), false)
	if weapon.is_scoped() and (weapon.ads_profile == null or weapon.ads_profile.scope_overlay == null):
		var r := size.y * 0.46
		var ring := PackedVector2Array()
		for i in 65:
			ring.append(center + Vector2.from_angle(TAU * i / 64.0) * r)
		var black := Color(0.0, 0.0, 0.0, 1.0)
		_draw.draw_rect(Rect2(0, 0, center.x - r, size.y), black)
		_draw.draw_rect(Rect2(center.x + r, 0, size.x - center.x - r, size.y), black)
		# The corners between the circle and the side bars
		for side in [-1.0, 1.0]:
			for vert in [-1.0, 1.0]:
				var pts := PackedVector2Array()
				pts.append(center + Vector2(side * r, vert * size.y))
				for i in 17:
					var a := (PI * 0.5) * i / 16.0
					pts.append(center + Vector2(side * cos(a), vert * sin(a)) * r)
				pts.append(center + Vector2(0, vert * size.y))
				_draw.draw_colored_polygon(pts, black)
		_draw.draw_polyline(ring, Color(0, 0, 0, 1), 6.0)
		var line := Color(0.05, 0.05, 0.05, 0.9)
		_draw.draw_line(center - Vector2(r, 0), center + Vector2(r, 0), line, 1.5)
		_draw.draw_line(center - Vector2(0, r), center + Vector2(0, r), line, 1.5)
		_draw.draw_line(center - Vector2(r, 0), center - Vector2(r * 0.12, 0), line, 4.0)
		_draw.draw_line(center + Vector2(r * 0.12, 0), center + Vector2(r, 0), line, 4.0)
		_draw.draw_line(center + Vector2(0, r * 0.12), center + Vector2(0, r), line, 4.0)
		_draw.draw_circle(center, 1.6, Color(0.9, 0.15, 0.1, 0.9))

	# Crosshair: the gap matches the weapon's current cone of fire on screen.
	var alpha: float = 1.0 - weapon.ads_amount()  # (Phase 17) hidden while aiming down sights
	if player.sprinting:
		alpha *= 0.3
	if alpha > 0.02:
		var cam: Camera3D = player.camera
		var half_fov := deg_to_rad(cam.fov) * 0.5
		var gap: float = tan(deg_to_rad(weapon.spread_degrees())) / tan(half_fov) * size.y * 0.5
		gap = clampf(gap, 4.0, 120.0)
		var length := 9.0
		for dir in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			var a: Vector2 = center + dir * gap
			var b: Vector2 = center + dir * (gap + length)
			_draw.draw_line(a, b, Color(0, 0, 0, 0.6 * alpha), 4.0)
			_draw.draw_line(a, b, Color(INK, alpha), 2.0)
		_draw.draw_circle(center, 1.5, Color(INK, alpha))

	# Hit marker
	if hit_marker_time > 0.0:
		var k := hit_marker_time / 0.3
		var color := Color(1, 1, 1, k)
		var width := 2.5
		match _hit_kind:
			"kill":
				color = Color(1.0, 0.3, 0.25, k)
				width = 3.5
			"headshot":
				color = Color(1.0, 0.85, 0.3, k)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dir: Vector2 = d.normalized()
			_draw.draw_line(center + dir * 7.0, center + dir * 15.0, color, width)

	# Reload progress under the crosshair
	if weapon.is_reloading():
		var w := 80.0
		var top := center + Vector2(-w * 0.5, 34)
		_draw.draw_rect(Rect2(top, Vector2(w, 4)), Color(0, 0, 0, 0.5))
		_draw.draw_rect(Rect2(top, Vector2(w * weapon.reload_progress(), 4)), UI.OLIVE_BRIGHT)


# --- Progress and the profile screen ----------------------------------------------------

## What the match earned, for the results screen.
func show_progress(res: Dictionary) -> void:
	results.show_progress(res)


func _build_profile_panel(root: Control) -> void:
	_profile_panel = UI.backdrop(0.9)
	_profile_panel.name = "Profile"
	_profile_panel.visible = false
	root.add_child(_profile_panel)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_profile_panel.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var card := UI.panel(Vector2(30, 22))
	center.add_child(card)
	_profile_box = VBoxContainer.new()
	_profile_box.custom_minimum_size = Vector2(700, 0)
	_profile_box.add_theme_constant_override("separation", 8)
	card.add_child(_profile_box)


func open_profile() -> void:
	_profile_panel.visible = true
	_menu.visible = false
	_refresh_profile()


func close_profile() -> void:
	_profile_panel.visible = false
	main.back_to_menu()


func is_profile_open() -> bool:
	return _profile_panel.visible


func _refresh_profile() -> void:
	if not _profile_panel.visible:
		return
	for c in _profile_box.get_children():
		_profile_box.remove_child(c)
		c.queue_free()
	var p = main.profile
	_profile_box.add_child(UI.label("PLAYER PROFILE", UI.SIZE_HEADING, INK))

	var rk := Progression.rank_info(p.xp)
	var rank_line := UI.label(String(rk.name).to_upper() + ("" if rk.next_xp < 0 else "   ·   %d XP to %s" % [int(rk.next_xp) - p.xp, rk.next_name]),
			22, UI.GOLD)
	rank_line.name = "RankLine"
	_profile_box.add_child(rank_line)
	var lp := Progression.level_progress(p.xp)
	_profile_box.add_child(UI.label("Level %d   ·   %d XP" % [p.level(), p.xp] + ("" if int(lp.next_level_xp) < 0 else "   ·   next level at %d" % int(lp.next_level_xp)),
			UI.SIZE_BODY, INK))
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = float(lp.progress)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 10)
	_profile_box.add_child(bar)
	_profile_box.add_child(UI.section("Service record"))
	var stats := UI.label("Matches %d   ·   Wins %d   ·   Draws %d   ·   Losses %d\nKills %d   ·   Deaths %d   ·   Headshot kills %d   ·   Highest rank %s" % [
		p.matches, p.wins, p.draws, p.losses, p.kills, p.deaths, p.headshots, String(Progression.ranks()[p.best_rank].name)], UI.SIZE_BODY, UI.DIM)
	_profile_box.add_child(stats)
	if not p.recent.is_empty():
		_profile_box.add_child(UI.section("Recent matches"))
		for i in range(p.recent.size() - 1, maxi(p.recent.size() - 6, -1), -1):
			var e: Dictionary = p.recent[i]
			var d := int(e.get("duration", 0))
			_profile_box.add_child(UI.label("%s   ·   %s%s   ·   %s   ·   %d kills, %d deaths   ·   +%d XP" % [
				Time.get_date_string_from_unix_time(int(e.get("at", 0))), MatchSettings.MODE_LABELS.get(String(e.get("mode", "")), "?"),
				"" if d <= 0 else " (%d:%02d)" % [d / 60, d % 60], String(e.get("result", "")).capitalize(),
				int(e.get("kills", 0)), int(e.get("deaths", 0)), int(e.get("xp", 0))], UI.SIZE_SMALL + 1, UI.DIM))

	_profile_box.add_child(UI.section("Unlocks"))
	var grid := GridContainer.new()
	grid.columns = 4  # two unlocks per row
	grid.add_theme_constant_override("h_separation", 28)
	_profile_box.add_child(grid)
	for u in Progression.unlocks():
		grid.add_child(UI.label(String(u.name), UI.SIZE_BODY, INK))
		var have: bool = p.level() >= int(u.level)
		grid.add_child(UI.label("unlocked" if have else "at level %d" % int(u.level), UI.SIZE_BODY, UI.ALLY if have else UI.FAINT))

	_profile_box.add_child(UI.section("Sleeves"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_profile_box.add_child(row)
	for camo in ViewmodelArms.CAMOS:
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		var need := Progression.unlock_level("camo", camo)
		b.text = camo.capitalize() if p.level() >= need else "%s  (Lv %d)" % [camo.capitalize(), need]
		b.disabled = p.level() < need
		b.button_pressed = p.camo == camo and not b.disabled
		b.custom_minimum_size = Vector2(150, 34)
		var chosen: String = camo
		b.pressed.connect(func() -> void:
			p.camo = chosen
			p.save()
			_refresh_profile.call_deferred())
		row.add_child(b)

	_profile_box.add_child(UI.section("Name"))
	var name_edit := LineEdit.new()
	name_edit.name = "PlayerName"
	name_edit.text = p.name
	name_edit.max_length = p.NAME_MAX
	name_edit.placeholder_text = "Your name in LAN games"
	name_edit.text_submitted.connect(func(_t: String) -> void: name_edit.release_focus())
	name_edit.focus_exited.connect(func() -> void:
		var clean: String = p.clean_name(name_edit.text)
		if clean != p.name:
			p.name = clean
			p.save()
		name_edit.text = clean)
	_profile_box.add_child(name_edit)

	var where := UI.label("Your profile is saved on this computer only, with a backup copy. Nothing is sent online.", UI.SIZE_SMALL + 1, UI.DIM)
	where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_box.add_child(where)
	var notices: Array = [p.notice, Settings.notice].filter(func(n: String) -> bool: return n != "")
	if not notices.is_empty():
		var warn := UI.label(" ".join(notices), UI.SIZE_SMALL + 1, UI.WARN)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_profile_box.add_child(warn)
	var back := UI.button("Back", func() -> void: close_profile(), true)
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	back.custom_minimum_size = Vector2(160, 40)
	_profile_box.add_child(back)
