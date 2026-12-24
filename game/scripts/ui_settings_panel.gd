## The settings screen (Phase 12), used by the main menu and the pause menu: GRAPHICS,
## AUDIO, CONTROLS, GAMEPLAY. Only settings that work are shown: the display options
## (fullscreen, window size, VSync) only on the desktop, where the game controls its
## window. Changes apply at once and are saved when the screen closes.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const Settings := preload("res://scripts/settings.gd")
const Graphics := preload("res://scripts/graphics.gd")

const TABS := ["graphics", "audio", "controls", "gameplay"]
## The key bindings shown, by action (the aim control can be changed: Phase 17).
const CONTROLS := [
	["Move", ["move_forward", "move_left", "move_back", "move_right"]], ["Look", []], ["Fire", ["fire"]], ["Aim", ["aim"]],
	["Reload", ["reload"]], ["Jump", ["jump"]], ["Sprint", ["sprint"]], ["Crouch", ["crouch"]], ["Grenade", ["grenade"]],
	["Next / previous weapon", ["weapon_next", "weapon_prev"]], ["Weapon 1 to 6", ["weapon_1", "weapon_6"]],
	["Scoreboard", ["scoreboard"]], ["Pause", ["pause"]],
]

signal closed
signal graphics_changed
## The reticle brightness setting moved (the weapon in hand updates its reticle).
signal reticle_brightness_changed

var tab_bar: TabBar
var pages := {}
## For tests: buttons by label, the audio sliders by settings key, the mute box.
var graphics_buttons := {}
var audio_sliders := {}
var mute_box: CheckBox
var vsync_box: CheckBox
var _size_row: HBoxContainer
## Phase 17 (for tests too): the aiming controls, and the aim key being rebound.
var ads_sliders := {}
var aim_mode_row: HBoxContainer
var aim_key_button: Button
var _capturing_aim := false


func _init() -> void:
	name = "Settings"
	custom_minimum_size = Vector2(700, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	add_child(v)
	v.add_child(UI.label("SETTINGS", UI.SIZE_HEADING, UI.INK))
	tab_bar = TabBar.new()
	tab_bar.focus_mode = Control.FOCUS_NONE
	for t in TABS:
		tab_bar.add_tab(t.to_upper())
	v.add_child(tab_bar)
	var stack := MarginContainer.new()
	stack.custom_minimum_size = Vector2(0, 330)
	v.add_child(stack)
	for t in TABS:
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 10)
		page.visible = false
		stack.add_child(page)
		pages[t] = page
	_build_graphics(pages.graphics)
	_build_audio(pages.audio)
	_build_controls(pages.controls)
	_build_gameplay(pages.gameplay)
	tab_bar.tab_changed.connect(func(i: int) -> void: show_tab(TABS[i]))
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bottom)
	var back := UI.button("Back", func() -> void: close(), true)
	back.name = "SettingsBack"
	back.custom_minimum_size = Vector2(160, 40)
	bottom.add_child(back)
	show_tab("graphics")


func show_tab(t: String) -> void:
	for k in pages:
		pages[k].visible = k == t
	if tab_bar.current_tab != TABS.find(t):
		tab_bar.set_current_tab(TABS.find(t))


func close() -> void:
	Settings.save_settings()
	closed.emit()


# --- Pages ----------------------------------------------------------------------------

func _build_graphics(p: VBoxContainer) -> void:
	p.add_child(UI.section("Quality"))
	var qualities := Graphics.qualities()
	_choice_row(p, "Graphics", qualities.map(func(q: String) -> String: return Graphics.QUALITY_LABELS[q]),
			qualities.find(Graphics.quality()), func(i: int) -> void:
				Settings.graphics_quality = qualities[i]
				graphics_changed.emit())
	_choice_row(p, "Arena look", ["Upgraded", "Classic"], 0 if Graphics.style() == "upgraded" else 1, func(i: int) -> void:
		Settings.environment_style = Graphics.STYLES[i]
		graphics_changed.emit())
	if OS.has_feature("web"):
		p.add_child(UI.label("In a browser the page sets the size: use the browser's own fullscreen.", UI.SIZE_SMALL, UI.DIM))
		return
	p.add_child(UI.section("Display"))
	_choice_row(p, "Display mode", ["Windowed", "Fullscreen"], 1 if Settings.fullscreen else 0, func(i: int) -> void:
		Settings.fullscreen = i == 1
		Settings.video_chosen = true
		_size_row.modulate.a = 0.45 if Settings.fullscreen else 1.0
		Settings.apply_video())
	var sizes: Array = Settings.window_sizes()
	_size_row = _choice_row(p, "Window size", sizes.map(func(v: Vector2i) -> String: return "%dx%d" % [v.x, v.y]),
			sizes.find(Settings.window_size), func(i: int) -> void:
				Settings.window_size = sizes[i]
				Settings.video_chosen = true
				Settings.apply_video())
	_size_row.modulate.a = 0.45 if Settings.fullscreen else 1.0
	vsync_box = _check(p, "VSync (no tearing; frame rate capped at the screen's)", Settings.vsync, func(on: bool) -> void:
		Settings.vsync = on
		Settings.video_chosen = true
		Settings.apply_video())


func _build_audio(p: VBoxContainer) -> void:
	p.add_child(UI.section("Volume"))
	for row in [["Master", "volume"], ["Sound effects", "sfx_volume"], ["Ambience", "ambience_volume"], ["Interface", "ui_volume"]]:
		var key: String = row[1]
		audio_sliders[key] = _slider(p, row[0], 0.0, 1.0, 0.05, audio_get(key), func(v: float) -> void:
			audio_set(key, v)
			Settings.apply_audio(), true)
	var r := HBoxContainer.new()
	p.add_child(r)
	mute_box = _check(r, "Mute", Settings.muted, func(on: bool) -> void:
		Settings.muted = on
		Settings.apply_audio())
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(spacer)
	r.add_child(UI.button("Restore audio defaults", func() -> void: restore_audio_defaults()))


func _build_controls(p: VBoxContainer) -> void:
	p.add_child(UI.section("Mouse and gamepad"))
	_slider(p, "Mouse sensitivity", Settings.SENSITIVITY_MIN, Settings.SENSITIVITY_MAX, 0.1,
			Settings.mouse_sensitivity, func(v: float) -> void: Settings.mouse_sensitivity = v)
	_slider(p, "Gamepad look speed", 0.5, 10.0, 0.1, Settings.gamepad_sensitivity,
			func(v: float) -> void: Settings.gamepad_sensitivity = v)
	_check(p, "Invert look up / down", Settings.invert_y, func(on: bool) -> void: Settings.invert_y = on)
	# Aiming down sights (Phase 17).
	p.add_child(UI.section("Aiming"))
	ads_sliders["ads_sensitivity"] = _slider(p, "Aimed sensitivity", Settings.ADS_SENS_MIN, Settings.ADS_SENS_MAX, 0.05,
			Settings.ads_sensitivity, func(v: float) -> void: Settings.ads_sensitivity = v, true)
	ads_sliders["scoped_sensitivity"] = _slider(p, "Scope sensitivity", Settings.ADS_SENS_MIN, Settings.ADS_SENS_MAX, 0.05,
			Settings.scoped_sensitivity, func(v: float) -> void: Settings.scoped_sensitivity = v, true)
	aim_mode_row = _choice_row(p, "Aim", ["Hold", "Toggle"], 1 if Settings.aim_toggle else 0,
			func(i: int) -> void: Settings.aim_toggle = i == 1)
	var key_row := HBoxContainer.new()
	p.add_child(key_row)
	_name(key_row, "Aim key")
	aim_key_button = UI.button(Settings.binding_text(Settings.aim_binding), func() -> void: start_aim_capture())
	aim_key_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_row.add_child(aim_key_button)
	var reset := HBoxContainer.new()
	p.add_child(reset)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.add_child(spacer)
	reset.add_child(UI.button("Restore aiming defaults", func() -> void: restore_ads_defaults()))
	p.add_child(UI.section("Keys"))
	p.add_child(controls_grid())


func _build_gameplay(p: VBoxContainer) -> void:
	p.add_child(UI.section("View"))
	_slider(p, "Field of view", Settings.FOV_MIN, Settings.FOV_MAX, 1.0, Settings.fov,
			func(v: float) -> void: Settings.fov = v)
	# Phase 17: how much sights zoom when aimed (scopes always do), and reticles.
	ads_sliders["ads_zoom"] = _slider(p, "Aimed zoom", 0.0, 1.0, 0.05, Settings.ads_zoom,
			func(v: float) -> void: Settings.ads_zoom = v, true)
	ads_sliders["reticle_brightness"] = _slider(p, "Reticle brightness", 0.3, 2.0, 0.05, Settings.reticle_brightness,
			func(v: float) -> void:
				Settings.reticle_brightness = v
				reticle_brightness_changed.emit(), true)
	p.add_child(UI.label("Bot difficulty, teams and limits are chosen for each match on the Single Player screen, or by the host in a LAN lobby.",
			UI.SIZE_SMALL, UI.DIM))
	(p.get_child(p.get_child_count() - 1) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## The key bindings, two columns (also the pause menu's Controls page).
static func controls_grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 4)
	for c in CONTROLS:
		g.add_child(UI.label(String(c[0]), UI.SIZE_SMALL + 1, UI.DIM))
		var text := "Mouse  ·  right stick" if c[0] == "Look" else _keys_text(c[1])
		g.add_child(UI.label(text, UI.SIZE_SMALL + 1, UI.INK))
	return g


static func _keys_text(actions: Array) -> String:
	if actions.size() == 2 and String(actions[0]).begins_with("weapon_") and String(actions[0]).ends_with("1"):
		return "1 – 6"
	var names := []
	for a in actions:
		for e in InputMap.action_get_events(a) if InputMap.has_action(a) else []:
			var t := ""
			if e is InputEventKey:
				t = OS.get_keycode_string((e as InputEventKey).physical_keycode if (e as InputEventKey).keycode == 0 else (e as InputEventKey).keycode)
			elif e is InputEventMouseButton:
				t = {MOUSE_BUTTON_LEFT: "Left click", MOUSE_BUTTON_RIGHT: "Right click", MOUSE_BUTTON_WHEEL_UP: "Wheel",
						MOUSE_BUTTON_WHEEL_DOWN: "Wheel"}.get((e as InputEventMouseButton).button_index, "")
			if t != "" and t not in names and not t in ["Up", "Down", "Left", "Right"]:
				names.append(t)
	return "  ·  ".join(names) if not names.is_empty() else "—"


# --- Aiming (Phase 17) --------------------------------------------------------------

## Waits for the next key or mouse button and makes it the aim control (Esc cancels;
## the left button fires, so it can't aim).
func start_aim_capture() -> void:
	_capturing_aim = true
	aim_key_button.text = "Press a key or mouse button…  (Esc cancels)"


func _input(event: InputEvent) -> void:
	if not _capturing_aim or not event.is_pressed() or event.is_echo():
		return
	var b := {}
	if event is InputEventKey:
		var code := (event as InputEventKey).physical_keycode
		if code == KEY_ESCAPE:
			_end_capture()
			get_viewport().set_input_as_handled()
			return
		b = {"type": "key", "code": int(code)}
	elif event is InputEventMouseButton:
		b = {"type": "mouse", "code": int((event as InputEventMouseButton).button_index)}
	else:
		return
	get_viewport().set_input_as_handled()
	set_aim_binding(b)


## Uses binding `b` for aiming, if it may be (not the fire button or the wheel).
func set_aim_binding(b: Dictionary) -> bool:
	var ok := Settings.valid_binding(b) and not b.is_empty()
	if ok:
		Settings.aim_binding = {} if Settings.binding_event(b).is_match(Settings.binding_event({})) else b
		Settings.apply_aim_binding()
		Settings.save_settings()
	_end_capture()
	return ok


func _end_capture() -> void:
	_capturing_aim = false
	aim_key_button.text = Settings.binding_text(Settings.aim_binding)


func restore_ads_defaults() -> void:
	Settings.restore_ads_defaults()
	for key in ads_sliders:
		(ads_sliders[key] as HSlider).value = float(Settings.ADS_DEFAULTS[key])
	for b in aim_mode_row.get_children():
		if b is Button:
			(b as Button).button_pressed = (b as Button).text == "Hold"
	_end_capture()
	reticle_brightness_changed.emit()
	Settings.save_settings()


# --- Audio helpers (the same keys as Settings) ---------------------------------------

func restore_audio_defaults() -> void:
	Settings.restore_audio_defaults()
	for key in audio_sliders:
		(audio_sliders[key] as HSlider).set_value_no_signal(audio_get(key))
		audio_sliders[key].value_changed.emit(audio_get(key))  # (updates the number shown)
	mute_box.set_pressed_no_signal(Settings.muted)
	Settings.save_settings()


static func audio_get(key: String) -> float:
	match key:
		"sfx_volume":
			return Settings.sfx_volume
		"ambience_volume":
			return Settings.ambience_volume
		"ui_volume":
			return Settings.ui_volume
	return Settings.volume


static func audio_set(key: String, v: float) -> void:
	match key:
		"sfx_volume":
			Settings.sfx_volume = v
		"ambience_volume":
			Settings.ambience_volume = v
		"ui_volume":
			Settings.ui_volume = v
		_:
			Settings.volume = v


# --- Rows -------------------------------------------------------------------------------

func _name(row: HBoxContainer, text: String) -> void:
	var l := UI.label(text, UI.SIZE_BODY, UI.INK)
	l.custom_minimum_size = Vector2(190, 0)
	row.add_child(l)


## A row of buttons, one pressed at a time.
func _choice_row(parent: Control, text: String, labels: Array, selected: int, on_pick: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	_name(row, text)
	var group := ButtonGroup.new()
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: on_pick.call(i))
		row.add_child(b)
		graphics_buttons[labels[i]] = b
	return row


func _slider(parent: Control, text: String, lo: float, hi: float, step: float, value: float, on_change: Callable, percent := false) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_name(row, text)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var value_label := UI.label("", UI.SIZE_BODY, UI.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	value_label.custom_minimum_size = Vector2(60, 0)
	var fmt := func(v: float) -> String: return "%d%%" % roundi(v * 100.0) if percent else str(snappedf(v, step))
	value_label.text = fmt.call(value)
	row.add_child(value_label)
	slider.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		value_label.text = fmt.call(v))
	return slider


func _check(parent: Control, text: String, on: bool, on_toggle: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(on_toggle)
	parent.add_child(c)
	return c
