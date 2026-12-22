## The heads-up display: crosshair (its gap shows the real spread), hit markers,
## ammo and weapon, health, damage direction markers, the kill feed, the death
## screen, range or arena statistics, the main menu (mode and difficulty) and the
## pause menu with settings.
extends CanvasLayer

const Settings := preload("res://scripts/settings.gd")
const Graphics := preload("res://scripts/graphics.gd")
const BotSkill := preload("res://scripts/bot_skill.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Progression := preload("res://scripts/progression.gd")
const ViewmodelArms := preload("res://scripts/viewmodel_arms.gd")
const Sfx := preload("res://scripts/sfx.gd")

const INK := Color(0.95, 0.94, 0.88)
const FEED_TIME := 6.0

var main  # main.gd
var player
var weapon
var skirmish  # null outside the arena

var hit_marker_time := 0.0
var _hit_kind := "hit"
var _damage_marks: Array = []   # {from: Vector3, time: float}
var _hurt_flash := 0.0
var _feed: Array = []           # {text: String, time: float, mine: bool}

var _draw: Control
var _ammo: Label
var _reserve: Label
var _weapon_name: Label
var _health: Label
var _slots_label: Label
var _grenades_label: Label
var _stats: Label
var _feed_label: Label
var _death_title: Label
var _death_sub: Label
var _menu: Control
var _continue_button: Button
var _option_rows := {}
var _menu_settings := {}
var _menu_summary: Label
var _match_label: Label
var _timer_label: Label
var _scoreboard: Control
var _scoreboard_grid: GridContainer
var _scoreboard_title: Label
var _scoreboard_refresh := 0.0
## The match results screen (results_screen.gd).
var results
var _profile_panel: Control
var _profile_box: VBoxContainer
var _pause_panel: Control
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
	_feed.clear()
	_damage_marks.clear()
	_hurt_flash = 0.0
	hit_marker_time = 0.0


func _ready() -> void:
	get_tree().node_added.connect(_click_on_press)
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_version = String(ProjectSettings.get_setting("application/config/version", ""))
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_on_draw)
	root.add_child(_draw)

	_ammo = _placed(root, 44, HORIZONTAL_ALIGNMENT_RIGHT, Control.PRESET_BOTTOM_RIGHT, Rect2(-260, -96, 150, 56))
	_reserve = _placed(root, 24, HORIZONTAL_ALIGNMENT_LEFT, Control.PRESET_BOTTOM_RIGHT, Rect2(-104, -80, 84, 34))
	_weapon_name = _placed(root, 18, HORIZONTAL_ALIGNMENT_RIGHT, Control.PRESET_BOTTOM_RIGHT, Rect2(-360, -40, 336, 26))
	_health = _placed(root, 44, HORIZONTAL_ALIGNMENT_LEFT, Control.PRESET_BOTTOM_LEFT, Rect2(28, -96, 172, 56))
	_slots_label = _placed(root, 15, HORIZONTAL_ALIGNMENT_RIGHT, Control.PRESET_BOTTOM_RIGHT, Rect2(-620, -124, 600, 24))
	_grenades_label = _placed(root, 18, HORIZONTAL_ALIGNMENT_RIGHT, Control.PRESET_BOTTOM_RIGHT, Rect2(-400, -150, 380, 26))
	_stats = _placed(root, 16, HORIZONTAL_ALIGNMENT_RIGHT, Control.PRESET_TOP_RIGHT, Rect2(-420, 16, 400, 104))
	_feed_label = _placed(root, 16, HORIZONTAL_ALIGNMENT_LEFT, Control.PRESET_TOP_LEFT, Rect2(20, 16, 460, 140))

	_death_title = _label(root, 40, HORIZONTAL_ALIGNMENT_CENTER)
	_death_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_death_title.offset_left = -400
	_death_title.offset_right = 400
	_death_title.offset_top = -120
	_death_title.offset_bottom = -70
	_death_title.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
	_death_sub = _label(root, 20, HORIZONTAL_ALIGNMENT_CENTER)
	_death_sub.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_death_sub.offset_left = -400
	_death_sub.offset_right = 400
	_death_sub.offset_top = -66
	_death_sub.offset_bottom = -36

	_match_label = _label(root, 22, HORIZONTAL_ALIGNMENT_CENTER)
	_match_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_match_label.offset_left = -300
	_match_label.offset_right = 300
	_match_label.offset_top = 12
	_match_label.offset_bottom = 42
	_timer_label = _label(root, 18, HORIZONTAL_ALIGNMENT_CENTER)
	_timer_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_timer_label.offset_left = -100
	_timer_label.offset_right = 100
	_timer_label.offset_top = 42
	_timer_label.offset_bottom = 66

	_build_scoreboard(root)
	_build_menu(root)
	_build_pause_panel(root)
	results = load("res://scripts/results_screen.gd").new()
	results.name = "Results"
	results.main = main
	root.add_child(results)
	_build_profile_panel(root)


func _label(parent: Control, size: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## A label anchored to a screen corner; rect is (offset left, top, width, height).
func _placed(parent: Control, size: int, align: HorizontalAlignment, preset: Control.LayoutPreset, rect: Rect2) -> Label:
	var l := _label(parent, size, align)
	l.set_anchors_and_offsets_preset(preset)
	l.offset_left = rect.position.x
	l.offset_top = rect.position.y
	l.offset_right = rect.position.x + rect.size.x
	l.offset_bottom = rect.position.y + rect.size.y
	return l


# --- Menus -------------------------------------------------------------------------

func _build_menu(root: Control) -> void:
	_menu = ColorRect.new()
	(_menu as ColorRect).color = Color(0.05, 0.06, 0.05, 0.8)
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_menu)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(660, 0)
	_menu.add_child(box)

	var title := _label(box, 48, HORIZONTAL_ALIGNMENT_CENTER)
	title.text = "IRON LINE"
	var sub := _label(box, 15, HORIZONTAL_ALIGNMENT_CENTER)
	sub.text = "v" + _version
	sub.modulate = Color(0.8, 0.78, 0.68)

	_continue_button = _menu_button(box, "Continue", func() -> void: main.start_playing())
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)
	var training := _menu_button(top, "Training ground", func() -> void: main.play("range", main.difficulty))
	training.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var prof := _menu_button(top, "Profile", func() -> void: open_profile())
	prof.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# LAN play: desktop only (the browser can't open UDP sockets).
	var lan := _menu_button(top, "LAN game", func() -> void: main.open_lan())
	lan.name = "LanButton"
	lan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan.visible = main != null and main.lan_available()

	var match_title := _label(box, 20, HORIZONTAL_ALIGNMENT_CENTER)
	match_title.text = "Arena match  ·  Compound"
	for key in ["mode", "size", "score", "time", "difficulty", "primary"]:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)
		_option_rows[key] = row
	_menu_summary = _label(box, 15, HORIZONTAL_ALIGNMENT_CENTER)
	_menu_summary.modulate = Color(0.8, 0.78, 0.68)
	_menu_button(box, "Start match", func() -> void: main.play_match(_menu_settings))

	var help := _label(box, 14, HORIZONTAL_ALIGNMENT_CENTER)
	help.text = "WASD move  ·  Mouse look  ·  Left click fire  ·  Right click aim  ·  R reload  ·  1–6 or wheel weapons\n" \
			+ "Space jump  ·  Shift sprint  ·  Ctrl or C crouch  ·  G grenade  ·  Tab scores  ·  Esc pause  ·  Gamepads too"
	help.modulate = Color(0.85, 0.85, 0.8)


func _build_scoreboard(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(520, 0)
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	_scoreboard = panel
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_scoreboard_title = _label(box, 20, HORIZONTAL_ALIGNMENT_CENTER)
	_scoreboard_grid = _score_grid(box)


func _score_grid(parent: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(grid)
	return grid


## Fills a score grid: name, team, kills, deaths, score; the player's row highlighted.
func _fill_score_grid(grid: GridContainer, rows: Array) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	var team_mode: bool = skirmish != null and skirmish.is_team_mode()
	for h in ["Soldier", "Team" if team_mode else "", "Kills", "Deaths", "Score"]:
		var l := _label(grid, 15, HORIZONTAL_ALIGNMENT_LEFT)
		l.text = h
		l.modulate = Color(0.75, 0.73, 0.65)
	for r in rows:
		var color := Color(1.0, 0.85, 0.4) if r.is_player else INK
		if team_mode and not r.is_player:
			color = Color(0.6, 0.85, 0.55) if int(r.team) == int(player.team) else Color(0.95, 0.55, 0.45)
		# With other people in the match, bots are marked.
		var name_cell := String(r.name) + ("  · bot" if r.get("bot", false) and _humans_in_match() > 1 else "")
		var cells := [name_cell, skirmish.team_name(int(r.team)) if team_mode else "", str(r.kills), str(r.deaths),
				str(r.get("score", int(r.kills) * 100))]
		for c in cells:
			var l := _label(grid, 17, HORIZONTAL_ALIGNMENT_LEFT)
			l.text = c
			l.add_theme_color_override("font_color", color)


func _humans_in_match() -> int:
	if skirmish == null:
		return 1
	if "humans" in skirmish:
		return skirmish.humans.size()
	return skirmish.rows.filter(func(r: Dictionary) -> bool: return not r.get("bot", false)).size()


func _refresh_menu() -> void:
	var s := _menu_settings
	var tdm: bool = s.mode == "tdm"
	var options := {
		"mode": ["Mode", MatchSettings.MODES.map(func(m: String) -> Array: return [MatchSettings.MODE_LABELS[m], m, s.mode == m])],
		"size": ["Teams" if tdm else "Opponents",
				MatchSettings.TEAM_SIZES.map(func(n: int) -> Array: return ["%dv%d" % [n, n], n, int(s.enemies) == n and int(s.allies) == n - 1]) if tdm
				else MatchSettings.FFA_BOTS.map(func(n: int) -> Array: return ["%d bots" % n, n, int(s.ffa_bots) == n])],
		"score": ["Score limit", (MatchSettings.SCORE_LIMITS[s.mode] as Array).map(func(n: int) -> Array: return ["%d kills" % n, n, int(s.score_limit) == n])],
		"time": ["Time limit", MatchSettings.TIME_LIMITS.map(func(n: int) -> Array: return ["%d min" % (n / 60), n, int(s.time_limit) == n])],
		"difficulty": ["Bots", BotSkill.LEVELS.map(func(l: String) -> Array: return [String(BotSkill.SKILLS[l].label), l, s.difficulty == l])],
		"primary": ["Your weapon", WeaponData.PRIMARIES.map(func(w: String) -> Array: return [String(WeaponData.WEAPONS[w].name), w, s.primary == w, Progression.unlock_level("weapon", w)])],
	}
	for key in options:
		var row: HBoxContainer = _option_rows[key]
		for child in row.get_children():
			row.remove_child(child)
			child.queue_free()
		var name_label := _label(row, 17, HORIZONTAL_ALIGNMENT_RIGHT)
		name_label.text = String(options[key][0])
		name_label.custom_minimum_size = Vector2(130, 0)
		for opt in options[key][1]:
			var b := Button.new()
			b.text = String(opt[0])
			b.toggle_mode = true
			b.button_pressed = bool(opt[2])
			if opt.size() > 3 and main != null and main.profile.level() < int(opt[3]):
				# Not unlocked yet: shown, with the level that unlocks it.
				b.text = "%s  (Lv %d)" % [b.text, int(opt[3])]
				b.disabled = true
				b.button_pressed = false
			b.custom_minimum_size = Vector2(118, 34)
			b.focus_mode = Control.FOCUS_NONE
			var value = opt[1]
			b.pressed.connect(func() -> void: _choose(key, value))
			row.add_child(b)
	_menu_summary.text = MatchSettings.describe(s)


func _choose(key: String, value) -> void:
	var s := _menu_settings
	match key:
		"mode":
			s.mode = value
			var limits: Array = MatchSettings.SCORE_LIMITS[value]
			if int(s.score_limit) not in limits:
				s.score_limit = limits[1]
		"size":
			if s.mode == "tdm":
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
		"primary":
			s.primary = value
	_refresh_menu.call_deferred()  # not while the pressed button is handling its signal


func _menu_button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", 22)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _build_pause_panel(root: Control) -> void:
	_pause_panel = ColorRect.new()
	(_pause_panel as ColorRect).color = Color(0.04, 0.05, 0.04, 0.8)
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.visible = false
	root.add_child(_pause_panel)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(460, 0)
	_pause_panel.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := _label(box, 36, HORIZONTAL_ALIGNMENT_CENTER)
	title.text = "Paused"

	_slider(box, "Mouse sensitivity", Settings.SENSITIVITY_MIN, Settings.SENSITIVITY_MAX, 0.1,
			Settings.mouse_sensitivity, func(v: float) -> void: Settings.mouse_sensitivity = v)
	_slider(box, "Gamepad look speed", 0.5, 10.0, 0.1,
			Settings.gamepad_sensitivity, func(v: float) -> void: Settings.gamepad_sensitivity = v)
	_slider(box, "Field of view", Settings.FOV_MIN, Settings.FOV_MAX, 1.0,
			Settings.fov, func(v: float) -> void: Settings.fov = v)
	# Audio (Phase 11): a level per bus, mute, and the defaults back.
	for row in [["Master volume", "volume"], ["Effects", "sfx_volume"], ["Ambience", "ambience_volume"], ["Interface", "ui_volume"]]:
		var key: String = row[1]
		audio_sliders[key] = _slider(box, row[0], 0.0, 1.0, 0.05, _audio_get(key), func(v: float) -> void:
			_audio_set(key, v)
			Settings.apply_audio())
	var audio_row := HBoxContainer.new()
	box.add_child(audio_row)
	mute_box = CheckBox.new()
	mute_box.text = "Mute"
	mute_box.button_pressed = Settings.muted
	mute_box.toggled.connect(func(on: bool) -> void:
		Settings.muted = on
		Settings.apply_audio())
	audio_row.add_child(mute_box)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_row.add_child(spacer)
	var defaults := Button.new()
	defaults.text = "Restore audio defaults"
	defaults.pressed.connect(restore_audio_defaults)
	audio_row.add_child(defaults)
	var invert := CheckBox.new()
	invert.text = "Invert look up/down"
	invert.button_pressed = Settings.invert_y
	invert.toggled.connect(func(on: bool) -> void: Settings.invert_y = on)
	box.add_child(invert)
	# Graphics (Phase 9): applied at once, saved with the other settings.
	var qualities := Graphics.qualities()
	_choice_row(box, "Graphics", qualities.map(func(q: String) -> String: return Graphics.QUALITY_LABELS[q]),
			qualities.find(Graphics.quality()), func(i: int) -> void:
				Settings.graphics_quality = qualities[i]
				_graphics_changed())
	_choice_row(box, "Arena look", ["Upgraded", "Classic"], 0 if Graphics.style() == "upgraded" else 1, func(i: int) -> void:
		Settings.environment_style = Graphics.STYLES[i]
		_graphics_changed())

	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(func() -> void: main.start_playing())
	box.add_child(resume)
	var reset := Button.new()
	reset.text = "Reset range statistics"
	reset.pressed.connect(func() -> void: weapon.reset_stats())
	box.add_child(reset)
	var menu := Button.new()
	menu.text = "Main menu"
	menu.pressed.connect(func() -> void: main.back_to_menu())
	box.add_child(menu)
	if not OS.has_feature("web"):
		var quit := Button.new()
		quit.text = "Quit"
		quit.pressed.connect(func() -> void: main.quit_game())
		box.add_child(quit)


## For tests: the graphics buttons, by label.
var graphics_buttons := {}
## The audio sliders (by settings key) and the mute box.
var audio_sliders := {}
var mute_box: CheckBox


func restore_audio_defaults() -> void:
	Settings.restore_audio_defaults()
	for key in audio_sliders:
		(audio_sliders[key] as HSlider).set_value_no_signal(_audio_get(key))
		audio_sliders[key].value_changed.emit(_audio_get(key))  # (updates the number shown)
	mute_box.set_pressed_no_signal(Settings.muted)
	Settings.save_settings()


static func _audio_get(key: String) -> float:
	match key:
		"sfx_volume":
			return Settings.sfx_volume
		"ambience_volume":
			return Settings.ambience_volume
		"ui_volume":
			return Settings.ui_volume
	return Settings.volume


static func _audio_set(key: String, v: float) -> void:
	match key:
		"sfx_volume":
			Settings.sfx_volume = v
		"ambience_volume":
			Settings.ambience_volume = v
		"ui_volume":
			Settings.ui_volume = v
		_:
			Settings.volume = v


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


## A row of buttons, one pressed at a time.
func _choice_row(parent: Control, text: String, labels: Array, selected: int, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var name_label := Label.new()
	name_label.text = text
	name_label.custom_minimum_size = Vector2(190, 0)
	row.add_child(name_label)
	var group := ButtonGroup.new()
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: on_pick.call(i))
		row.add_child(b)
		graphics_buttons[labels[i]] = b


func _slider(parent: Control, text: String, lo: float, hi: float, step: float, value: float, on_change: Callable) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var name_label := Label.new()
	name_label.text = text
	name_label.custom_minimum_size = Vector2(190, 0)
	row.add_child(name_label)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(52, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.text = str(snappedf(value, step))
	row.add_child(value_label)
	slider.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		value_label.text = str(snappedf(v, step)))
	return slider


## state: "start" (main menu), "playing" or "paused".
func show_state(state: String) -> void:
	if state != "start":
		_profile_panel.visible = false
	_menu.visible = state == "start"
	_pause_panel.visible = state == "paused"
	if state != "ended":
		results.close()
	if state == "start" and main != null:
		var finished: bool = skirmish != null and skirmish.over
		_continue_button.visible = main.started and not finished
		_menu_settings = main.match_settings.duplicate()
		_menu_settings.player_plays = true
		_refresh_menu()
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


func _on_kill(killer, victim, headshot: bool) -> void:
	var who: String = killer.display_name() if killer != null else "The world"
	var text := "%s  killed  %s" % [who, victim.display_name()]
	if headshot:
		text += "  (headshot)"
	_feed.append({"text": text, "time": FEED_TIME, "mine": killer == player or victim == player})
	if _feed.size() > 5:
		_feed.pop_front()


## A line of information in the kill feed (LAN notes), shown for `seconds`.
func add_note(text: String, seconds := 12.0) -> void:
	_feed.append({"text": text, "time": seconds, "mine": false})
	if _feed.size() > 5:
		_feed.pop_front()


## The line at the top of the screen: team scores, or your score and the leader's.
func match_status() -> String:
	if skirmish == null:
		return ""
	var limit := int(skirmish.settings.score_limit)
	if skirmish.is_team_mode():
		return "%s  %d   —   %d  %s      (first to %d)" % [skirmish.team_name(0), skirmish.team_score(0),
				skirmish.team_score(1), skirmish.team_name(1), limit]
	var rows: Array = skirmish.scoreboard()
	var lead: Dictionary = rows[0] if not rows.is_empty() else {}
	var lead_text := "Leader: %s %d" % [lead.name, lead.kills] if not lead.is_empty() else ""
	if skirmish.settings.player_plays:
		return "You %d   ·   %s      (first to %d)" % [skirmish.player_kills, lead_text, limit]
	return "%s      (first to %d)" % [lead_text, limit]


func kill_feed_lines() -> Array:
	return _feed.map(func(e: Dictionary) -> String: return e.text)


# --- Every frame --------------------------------------------------------------------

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

	_ammo.text = str(weapon.mag())
	var low: bool = weapon.mag() <= int(weapon.stats().magazine) / 4
	_ammo.add_theme_color_override("font_color", Color(1.0, 0.45, 0.3) if low else INK)
	_reserve.text = "/ ∞" if weapon.infinite_reserve else "/ %d" % weapon.reserve()
	_weapon_name.text = ("RELOADING   " if weapon.is_reloading() else "") + weapon.weapon_name().to_upper()
	_health.text = "+ %d" % player.health
	var names: Array = []
	var ids: Array = weapon.weapon_ids()
	for i in ids.size():
		var short := String(WeaponData.WEAPONS[ids[i]].name).get_slice(" ", 0)
		names.append(("[%d %s]" if i == weapon.current else "%d %s") % [i + 1, short])
	_slots_label.text = "   ".join(names)
	# Plain digits: the browser build's font has no bullet symbols.
	_grenades_label.text = "Grenades %d   (G)" % weapon.grenades

	_match_label.visible = skirmish != null
	_timer_label.visible = skirmish != null and int(skirmish.settings.time_limit) > 0
	_scoreboard.visible = false
	if skirmish != null:
		_stats.text = "Kills %d   Deaths %d\nBots: %s" % [skirmish.player_kills, skirmish.player_deaths,
				String(BotSkill.get_skill(skirmish.difficulty).label)]
		_match_label.text = match_status()
		var t := ceili(skirmish.time_left)
		_timer_label.text = "%d:%02d" % [t / 60, t % 60]
		_timer_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.35) if t <= 30 else INK)
		if main.playing and Input.is_action_pressed("scoreboard"):
			_scoreboard.visible = true
			_scoreboard_refresh -= delta
			if _scoreboard_refresh <= 0.0:
				_scoreboard_refresh = 0.25
				_scoreboard_title.text = MatchSettings.describe(skirmish.settings)
				if int(skirmish.settings.time_limit) > 0 and not skirmish.over:
					var left := ceili(maxf(skirmish.time_left, 0.0))
					_scoreboard_title.text += "   ·   %d:%02d left" % [left / 60, left % 60]
				_fill_score_grid(_scoreboard_grid, skirmish.scoreboard())
		else:
			_scoreboard_refresh = 0.0
	else:
		_stats.text = "Shots %d   Hits %d   Accuracy %d%%\nHeadshots %d   Targets down %d" % [
			weapon.shots_fired, weapon.shots_hit, int(round(weapon.accuracy() * 100.0)),
			weapon.headshots, weapon.kills]
	_feed_label.text = "\n".join(kill_feed_lines())

	var dead: bool = not player.alive
	_death_title.visible = dead
	_death_sub.visible = dead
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
	var alpha: float = 1.0 - weapon.aim_amount()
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
	elif weapon.aim_amount() > 0.98 and bool(weapon.stats().get("optic", false)) and not weapon.is_scoped():
		_draw.draw_circle(center, 4.0, Color(1.0, 0.2, 0.1, 0.25))  # red dot sight: glow...
		_draw.draw_circle(center, 2.2, Color(1.0, 0.3, 0.2, 0.95))  # ...and dot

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
		_draw.draw_rect(Rect2(top, Vector2(w, 5)), Color(0, 0, 0, 0.5))
		_draw.draw_rect(Rect2(top, Vector2(w * weapon.reload_progress(), 5)), INK)

	# Health bar
	var bar := Rect2(Vector2(28, size.y - 36), Vector2(200, 8))
	_draw.draw_rect(bar, Color(0, 0, 0, 0.5))
	_draw.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp, bar.size.y)), Color(0.55, 0.85, 0.45) if hp > 0.35 else Color(0.95, 0.35, 0.25))


# --- Progress and the profile screen ----------------------------------------------------

## What a finished match earned, shown on the end screen.
## What the match earned, for the results screen.
func show_progress(res: Dictionary) -> void:
	results.show_progress(res)

func _build_profile_panel(root: Control) -> void:
	_profile_panel = ColorRect.new()
	(_profile_panel as ColorRect).color = Color(0.04, 0.05, 0.04, 0.92)
	_profile_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	_profile_box = VBoxContainer.new()
	_profile_box.custom_minimum_size = Vector2(620, 0)
	_profile_box.add_theme_constant_override("separation", 8)
	center.add_child(_profile_box)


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
	var title := _label(_profile_box, 32, HORIZONTAL_ALIGNMENT_CENTER)
	title.text = "Profile"

	var rk := Progression.rank_info(p.xp)
	var rank_line := _label(_profile_box, 26, HORIZONTAL_ALIGNMENT_CENTER)
	rank_line.name = "RankLine"
	rank_line.text = String(rk.name).to_upper() + ("" if rk.next_xp < 0 else "   ·   %d XP to %s" % [int(rk.next_xp) - p.xp, rk.next_name])
	rank_line.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	var lp := Progression.level_progress(p.xp)
	var level_line := _label(_profile_box, 22, HORIZONTAL_ALIGNMENT_CENTER)
	level_line.text = "Level %d   ·   %d XP" % [p.level(), p.xp] + ("" if int(lp.next_level_xp) < 0 else "   ·   next level at %d" % int(lp.next_level_xp))
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = float(lp.progress)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	_profile_box.add_child(bar)
	var stats := _label(_profile_box, 16, HORIZONTAL_ALIGNMENT_CENTER)
	stats.text = "Matches %d   ·   Wins %d   ·   Draws %d   ·   Losses %d\nKills %d   ·   Deaths %d   ·   Headshot kills %d   ·   Highest rank %s" % [
		p.matches, p.wins, p.draws, p.losses, p.kills, p.deaths, p.headshots, String(Progression.ranks()[p.best_rank].name)]
	stats.modulate = Color(0.85, 0.85, 0.8)
	if not p.recent.is_empty():
		var hist_title := _label(_profile_box, 18, HORIZONTAL_ALIGNMENT_LEFT)
		hist_title.text = "Recent matches"
		for i in range(p.recent.size() - 1, maxi(p.recent.size() - 6, -1), -1):
			var e: Dictionary = p.recent[i]
			var line := _label(_profile_box, 15, HORIZONTAL_ALIGNMENT_LEFT)
			var d := int(e.get("duration", 0))
			line.text = "%s   ·   %s%s   ·   %s   ·   %d kills, %d deaths   ·   +%d XP" % [
				Time.get_date_string_from_unix_time(int(e.get("at", 0))), MatchSettings.MODE_LABELS.get(String(e.get("mode", "")), "?"),
				"" if d <= 0 else " (%d:%02d)" % [d / 60, d % 60], String(e.get("result", "")).capitalize(),
				int(e.get("kills", 0)), int(e.get("deaths", 0)), int(e.get("xp", 0))]
			line.modulate = Color(0.8, 0.8, 0.75)

	var unlock_title := _label(_profile_box, 18, HORIZONTAL_ALIGNMENT_LEFT)
	unlock_title.text = "Unlocks"
	var grid := GridContainer.new()
	grid.columns = 4  # two unlocks per row
	grid.add_theme_constant_override("h_separation", 28)
	_profile_box.add_child(grid)
	for u in Progression.unlocks():
		var name_label := _label(grid, 16, HORIZONTAL_ALIGNMENT_LEFT)
		name_label.text = String(u.name)
		var state := _label(grid, 16, HORIZONTAL_ALIGNMENT_LEFT)
		var have: bool = p.level() >= int(u.level)
		state.text = "unlocked" if have else "at level %d" % int(u.level)
		state.add_theme_color_override("font_color", Color(0.6, 0.9, 0.5) if have else Color(0.75, 0.72, 0.65))

	var camo_title := _label(_profile_box, 18, HORIZONTAL_ALIGNMENT_LEFT)
	camo_title.text = "Sleeves"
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
		b.custom_minimum_size = Vector2(140, 34)
		var chosen: String = camo
		b.pressed.connect(func() -> void:
			p.camo = chosen
			p.save()
			_refresh_profile.call_deferred())
		row.add_child(b)

	var name_title := _label(_profile_box, 18, HORIZONTAL_ALIGNMENT_LEFT)
	name_title.text = "Name"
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

	var where := _label(_profile_box, 15, HORIZONTAL_ALIGNMENT_LEFT)
	where.text = "Your profile is saved on this computer only, with a backup copy. Nothing is sent online."
	where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	where.modulate = Color(0.8, 0.8, 0.75)
	var notices: Array = [p.notice, Settings.notice].filter(func(n: String) -> bool: return n != "")
	if not notices.is_empty():
		var warn := _label(_profile_box, 15, HORIZONTAL_ALIGNMENT_LEFT)
		warn.text = " ".join(notices)
		warn.add_theme_color_override("font_color", Color(1.0, 0.6, 0.45))
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_menu_button(_profile_box, "Back", func() -> void: close_profile())
