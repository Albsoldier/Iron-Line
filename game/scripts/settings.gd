## Player settings (mouse, gamepad, field of view, volume) and the input map.
## Static: use it through `const Settings := preload("res://scripts/settings.gd")`.
## Saved to user://settings.cfg: %APPDATA%\IronLine on Windows, IndexedDB in a browser,
## written safely (safe_file.gd).
extends RefCounted

const PATH := "user://settings.cfg"
## The settings file's format: 1 had no [meta] section (before Phase 1).
const VERSION := 2
const SafeFile := preload("res://scripts/safe_file.gd")

## Where settings are read and written. Tests point this at their own file so
## they never change the player's settings.
static var file := PATH

const SENSITIVITY_MIN := 0.2
const SENSITIVITY_MAX := 8.0
const FOV_MIN := 70.0
const FOV_MAX := 110.0

## Mouse look, in milliradians per pixel of mouse movement.
static var mouse_sensitivity := 2.0
## Gamepad look at full stick, in radians per second.
static var gamepad_sensitivity := 3.2
## Horizontal field of view in degrees, as on a 16:9 screen. Wider screens see more
## at the sides, not less at the top ("Hor+").
static var fov := 90.0
static var invert_y := false
## Graphics quality: "low", "medium", "high" or (Windows) "ultra" (graphics.gd). "" until chosen: the
## default then depends on the platform (Graphics.default_quality()).
static var graphics_quality := ""
## The look of the Compound arena: "upgraded" (Phase 9) or "classic" (the original).
static var environment_style := "upgraded"
## Phase 12, desktop only (the browser sizes its own page): fullscreen (borderless,
## at the screen's own resolution), the window size when windowed, and VSync. Older
## settings files don't have them and get these defaults.
static var fullscreen := false
static var window_size := Vector2i(1280, 720)
static var vsync := true
## True once the player has chosen display settings (saved in the file): only then does
## the game apply them at startup (not over --resolution, the tests' and tools' sizes).
static var video_chosen := false
const WINDOW_SIZES := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
## Master volume (0 to 1; the [audio] volume key, as before Phase 11).
static var volume := 0.8
## Phase 11: per-bus volumes and mute (audio.gd). Older settings files don't have them
## and get these defaults; older versions of the game ignore them.
static var sfx_volume := 1.0
static var ambience_volume := 0.7
static var ui_volume := 0.8
static var muted := false
const AUDIO_DEFAULTS := {"volume": 0.8, "sfx_volume": 1.0, "ambience_volume": 0.7, "ui_volume": 0.8, "muted": false}
## Last chosen bot difficulty (see bot_skill.gd).
static var difficulty := "regular"
## Last match settings (see match_settings.gd); checked again when used.
static var match_settings := {}
## Phase 24: adaptive bot difficulty (adaptive_difficulty.gd), single player only:
## the range (0 = off), the difficulty it was adapting from and where it got to.
static var adaptive_range := 0
static var adaptive_base := ""
static var adaptive_at := -1.0
## The sleeve camo from a version 1 settings file, for migrating the profile only:
## the profile owns the camo now (profile.gd).
static var camo := "woodland"
## Phase 17, aiming down sights. Older settings files don't have them and get these
## defaults (ADS_DEFAULTS); older versions of the game ignore them.
## Look sensitivity while aimed and through a scope (times the mouse/gamepad one).
static var ads_sensitivity := 1.0
static var scoped_sensitivity := 1.0
## How much of a sight's zoom to use when aimed (1: all; 0: none). Scopes always zoom.
static var ads_zoom := 1.0
## Aiming: hold the button (false) or press once to aim and again to stop (true).
static var aim_toggle := false
## Reticle brightness for red-dot and holographic sights (1: normal).
static var reticle_brightness := 1.0
## The aim control on keyboard and mouse: {"type": "mouse"|"key", "code": int}
## ({} = the default, the right mouse button). The gamepad keeps its left trigger.
static var aim_binding := {}
const ADS_DEFAULTS := {"ads_sensitivity": 1.0, "scoped_sensitivity": 1.0, "ads_zoom": 1.0, "aim_toggle": false,
		"reticle_brightness": 1.0}
const ADS_SENS_MIN := 0.2
const ADS_SENS_MAX := 2.0
## Set by load_settings() when a damaged file was recovered or replaced.
static var notice := ""


static func load_settings(path := "") -> void:
	if path == "":
		path = file
	notice = ""
	var got := SafeFile.read_good(path, func(t: String) -> bool: return _is_config_text(t))
	if got.corrupt:
		notice = "Your settings file was damaged (a copy was kept as %s)." % SafeFile.keep_corrupt(path)
	var cfg := ConfigFile.new()
	if got.source != "" and cfg.parse(got.text) == OK:
		mouse_sensitivity = clampf(float(cfg.get_value("input", "mouse_sensitivity", mouse_sensitivity)), SENSITIVITY_MIN, SENSITIVITY_MAX)
		gamepad_sensitivity = clampf(float(cfg.get_value("input", "gamepad_sensitivity", gamepad_sensitivity)), 0.5, 10.0)
		invert_y = bool(cfg.get_value("input", "invert_y", invert_y))
		fov = clampf(float(cfg.get_value("video", "fov", fov)), FOV_MIN, FOV_MAX)
		# (Added in Phase 9: older files simply don't have them, and older versions of
		# the game ignore them.)
		var q := String(cfg.get_value("video", "quality", graphics_quality))
		if q in ["low", "medium", "high", "ultra"]:
			graphics_quality = q
		video_chosen = cfg.has_section_key("video", "window_size")
		fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
		vsync = bool(cfg.get_value("video", "vsync", vsync))
		var ws = cfg.get_value("video", "window_size", window_size)
		if ws is Vector2i and ws in WINDOW_SIZES:
			window_size = ws
		var style := String(cfg.get_value("video", "environment", environment_style))
		if style in ["upgraded", "classic"]:
			environment_style = style
		ads_sensitivity = clampf(float(cfg.get_value("input", "ads_sensitivity", ads_sensitivity)), ADS_SENS_MIN, ADS_SENS_MAX)
		scoped_sensitivity = clampf(float(cfg.get_value("input", "scoped_sensitivity", scoped_sensitivity)), ADS_SENS_MIN, ADS_SENS_MAX)
		aim_toggle = bool(cfg.get_value("input", "aim_toggle", aim_toggle))
		var ab = cfg.get_value("input", "aim_binding", aim_binding)
		aim_binding = ab if valid_binding(ab) else {}
		ads_zoom = clampf(float(cfg.get_value("video", "ads_zoom", ads_zoom)), 0.0, 1.0)
		reticle_brightness = clampf(float(cfg.get_value("video", "reticle_brightness", reticle_brightness)), 0.3, 2.0)
		volume = clampf(float(cfg.get_value("audio", "volume", volume)), 0.0, 1.0)
		sfx_volume = clampf(float(cfg.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
		ambience_volume = clampf(float(cfg.get_value("audio", "ambience", ambience_volume)), 0.0, 1.0)
		ui_volume = clampf(float(cfg.get_value("audio", "ui", ui_volume)), 0.0, 1.0)
		muted = bool(cfg.get_value("audio", "muted", muted))
		var level := String(cfg.get_value("game", "difficulty", difficulty))
		if load("res://scripts/bot_skill.gd").is_level(level):
			difficulty = load("res://scripts/bot_skill.gd").normalize(level)  # (Phase 24: old names mapped)
		# (Phase 24: an older version of the game ignores this section.)
		adaptive_range = clampi(int(cfg.get_value("bots", "adaptive_range", adaptive_range)), 0, 2)
		adaptive_base = String(cfg.get_value("bots", "adaptive_base", adaptive_base))
		adaptive_at = clampf(float(cfg.get_value("bots", "adaptive_at", adaptive_at)), -1.0, 4.0)
		var saved_match = cfg.get_value("game", "match", {})
		if saved_match is Dictionary:
			match_settings = saved_match
		# Version 1 kept the sleeve camo here; the profile owns it now (profile_store.gd
		# migrate_v1 reads it from here once).
		var old_camo = cfg.get_value("game", "camo", camo)
		if old_camo is String:
			camo = old_camo
		if got.source == "backup" and notice == "":
			notice = "Your settings were restored from their backup."
	apply_audio()
	apply_aim_binding()


## Writes the settings safely (safe_file.gd): a crash can't lose the last good copy.
static func save_settings(path := "") -> void:
	if path == "":
		path = file
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", VERSION)
	cfg.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("input", "gamepad_sensitivity", gamepad_sensitivity)
	cfg.set_value("input", "invert_y", invert_y)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("input", "ads_sensitivity", ads_sensitivity)
	cfg.set_value("input", "scoped_sensitivity", scoped_sensitivity)
	cfg.set_value("input", "aim_toggle", aim_toggle)
	if not aim_binding.is_empty():
		cfg.set_value("input", "aim_binding", aim_binding)
	cfg.set_value("video", "ads_zoom", ads_zoom)
	cfg.set_value("video", "reticle_brightness", reticle_brightness)
	if graphics_quality != "":
		cfg.set_value("video", "quality", graphics_quality)
	cfg.set_value("video", "environment", environment_style)
	if video_chosen:
		cfg.set_value("video", "fullscreen", fullscreen)
		cfg.set_value("video", "window_size", window_size)
		cfg.set_value("video", "vsync", vsync)
	cfg.set_value("audio", "volume", volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("audio", "ambience", ambience_volume)
	cfg.set_value("audio", "ui", ui_volume)
	cfg.set_value("audio", "muted", muted)
	cfg.set_value("game", "difficulty", difficulty)
	cfg.set_value("game", "match", match_settings)
	if adaptive_range > 0 or adaptive_base != "":
		cfg.set_value("bots", "adaptive_range", adaptive_range)
		cfg.set_value("bots", "adaptive_base", adaptive_base)
		cfg.set_value("bots", "adaptive_at", adaptive_at)
	SafeFile.write_text(path, cfg.encode_to_text(), func(t: String) -> bool: return _is_config_text(t))


static func _is_config_text(text: String) -> bool:
	if text.strip_edges() == "":
		return false
	return ConfigFile.new().parse(text) == OK


## The settings as a dictionary (for checks and tests).
static func to_dict() -> Dictionary:
	return {
		"mouse_sensitivity": mouse_sensitivity, "gamepad_sensitivity": gamepad_sensitivity,
		"fov": fov, "invert_y": invert_y, "volume": volume, "difficulty": difficulty,
		"sfx_volume": sfx_volume, "ambience_volume": ambience_volume, "ui_volume": ui_volume, "muted": muted,
		"match": match_settings,
	}


## Takes settings from a dictionary, checking every value.
static func from_dict(d: Dictionary) -> void:
	mouse_sensitivity = clampf(float(d.get("mouse_sensitivity", mouse_sensitivity)), SENSITIVITY_MIN, SENSITIVITY_MAX)
	gamepad_sensitivity = clampf(float(d.get("gamepad_sensitivity", gamepad_sensitivity)), 0.5, 10.0)
	fov = clampf(float(d.get("fov", fov)), FOV_MIN, FOV_MAX)
	invert_y = bool(d.get("invert_y", invert_y))
	volume = clampf(float(d.get("volume", volume)), 0.0, 1.0)
	sfx_volume = clampf(float(d.get("sfx_volume", sfx_volume)), 0.0, 1.0)
	ambience_volume = clampf(float(d.get("ambience_volume", ambience_volume)), 0.0, 1.0)
	ui_volume = clampf(float(d.get("ui_volume", ui_volume)), 0.0, 1.0)
	muted = bool(d.get("muted", muted))
	var level := String(d.get("difficulty", difficulty))
	if load("res://scripts/bot_skill.gd").is_level(level):
		difficulty = load("res://scripts/bot_skill.gd").normalize(level)
	var m = d.get("match", match_settings)
	if m is Dictionary:
		match_settings = m


static func vertical_fov(horizontal: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(horizontal) * 0.5) * 9.0 / 16.0))


static func apply_audio() -> void:
	load("res://scripts/audio.gd").apply_volumes(volume, sfx_volume, ambience_volume, ui_volume, muted)


## The audio settings back to their defaults (and applied).
static func restore_audio_defaults() -> void:
	volume = AUDIO_DEFAULTS.volume
	sfx_volume = AUDIO_DEFAULTS.sfx_volume
	ambience_volume = AUDIO_DEFAULTS.ambience_volume
	ui_volume = AUDIO_DEFAULTS.ui_volume
	muted = AUDIO_DEFAULTS.muted
	apply_audio()


## Registers every action the game uses. Bound to physical keys, so WASD stays in the
## same place on AZERTY and other layouts. Actions already defined are left alone.
static func ensure_input_map() -> void:
	_bind("move_forward", [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)])
	_bind("move_back", [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)])
	_bind("move_left", [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_bind("move_right", [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)])
	_bind("look_up", [_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_bind("look_down", [_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_bind("look_left", [_axis(JOY_AXIS_RIGHT_X, -1.0)])
	_bind("look_right", [_axis(JOY_AXIS_RIGHT_X, 1.0)])
	_bind("jump", [_key(KEY_SPACE), _button(JOY_BUTTON_A)])
	_bind("sprint", [_key(KEY_SHIFT), _button(JOY_BUTTON_LEFT_STICK)])
	_bind("crouch", [_key(KEY_CTRL), _key(KEY_C), _button(JOY_BUTTON_B)])
	_bind("fire", [_mouse(MOUSE_BUTTON_LEFT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_bind("aim", [_mouse(MOUSE_BUTTON_RIGHT), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	apply_aim_binding()  # (Phase 17: the player's own aim control, if they chose one)
	_bind("reload", [_key(KEY_R), _button(JOY_BUTTON_X)])
	_bind("weapon_next", [_mouse(MOUSE_BUTTON_WHEEL_DOWN), _button(JOY_BUTTON_Y)])
	_bind("weapon_prev", [_mouse(MOUSE_BUTTON_WHEEL_UP)])
	_bind("weapon_1", [_key(KEY_1)])
	_bind("weapon_2", [_key(KEY_2)])
	_bind("weapon_3", [_key(KEY_3)])
	_bind("weapon_4", [_key(KEY_4)])
	_bind("weapon_5", [_key(KEY_5)])
	_bind("weapon_6", [_key(KEY_6)])
	_bind("grenade", [_key(KEY_G), _button(JOY_BUTTON_RIGHT_SHOULDER)])
	_bind("pause", [_key(KEY_ESCAPE), _key(KEY_P), _button(JOY_BUTTON_START)])
	_bind("scoreboard", [_key(KEY_TAB), _button(JOY_BUTTON_BACK)])


## Puts the aim control on `aim_binding` (keyboard and mouse); the gamepad's trigger
## stays. Called at startup and when the player rebinds it.
static func apply_aim_binding() -> void:
	if not InputMap.has_action("aim"):
		return
	for e in InputMap.action_get_events("aim"):
		if e is InputEventKey or e is InputEventMouseButton:
			InputMap.action_erase_event("aim", e)
	InputMap.action_add_event("aim", binding_event(aim_binding))


## The input event for a binding ({} = the right mouse button).
static func binding_event(b: Dictionary) -> InputEvent:
	if valid_binding(b) and not b.is_empty():
		if String(b.type) == "key":
			return _key(int(b.code))
		return _mouse(int(b.code))
	return _mouse(MOUSE_BUTTON_RIGHT)


static func valid_binding(b) -> bool:
	if not b is Dictionary:
		return false
	if b.is_empty():
		return true
	if not (b.get("type") in ["mouse", "key"] and (b.get("code") is int or b.get("code") is float)):
		return false
	var code := int(b.code)
	if String(b.type) == "mouse":
		return code >= MOUSE_BUTTON_LEFT and code <= MOUSE_BUTTON_XBUTTON2 and code not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
	return code > 0 and code not in [KEY_ESCAPE]


## A binding as text ("Right click", "Q"...).
static func binding_text(b: Dictionary) -> String:
	var e := binding_event(b)
	if e is InputEventKey:
		return OS.get_keycode_string((e as InputEventKey).physical_keycode)
	return {MOUSE_BUTTON_RIGHT: "Right click", MOUSE_BUTTON_MIDDLE: "Middle click", MOUSE_BUTTON_XBUTTON1: "Mouse button 4",
			MOUSE_BUTTON_XBUTTON2: "Mouse button 5"}.get((e as InputEventMouseButton).button_index, "Mouse button %d" % (e as InputEventMouseButton).button_index)


## The ADS settings back to their defaults (and the aim control to the right button).
static func restore_ads_defaults() -> void:
	ads_sensitivity = ADS_DEFAULTS.ads_sensitivity
	scoped_sensitivity = ADS_DEFAULTS.scoped_sensitivity
	ads_zoom = ADS_DEFAULTS.ads_zoom
	aim_toggle = ADS_DEFAULTS.aim_toggle
	reticle_brightness = ADS_DEFAULTS.reticle_brightness
	aim_binding = {}
	apply_aim_binding()


static func _bind(action: StringName, events: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for event in events:
		InputMap.action_add_event(action, event)


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


static func _mouse(button: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	return e


static func _button(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	return e


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e


## The display (Phase 12): fullscreen or a window of window_size, and VSync. Desktop
## only: in a browser, or without a window (headless), nothing happens.
static func apply_video() -> void:
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var want := Vector2i(mini(window_size.x, screen.size.x), mini(window_size.y, screen.size.y))
	DisplayServer.window_set_size(want)
	DisplayServer.window_set_position(screen.position + (screen.size - want) / 2)


## Window sizes that fit this screen (all of them in a browser or headless).
static func window_sizes() -> Array:
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return WINDOW_SIZES.duplicate()
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var out := WINDOW_SIZES.filter(func(v: Vector2i) -> bool: return v.x <= screen.x and v.y <= screen.y)
	return out if not out.is_empty() else [WINDOW_SIZES[0]]


## At startup: the display settings the player chose, unless the command line sets a
## size or fullscreen itself.
static func apply_video_at_start() -> void:
	if not video_chosen:
		return
	for a in OS.get_cmdline_args():
		if a in ["--resolution", "--fullscreen", "-f", "--windowed", "-w"] or a.begins_with("--resolution"):
			return
	apply_video()
