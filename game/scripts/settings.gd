## Player settings (mouse, gamepad, field of view, volume) and the input map.
## Static: use it through `const Settings := preload("res://scripts/settings.gd")`.
## Saved to user://settings.cfg: %APPDATA%\IronLine on Windows, IndexedDB in a browser.
extends RefCounted

const PATH := "user://settings.cfg"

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
static var volume := 0.8
## Last chosen bot difficulty (see bot_skill.gd).
static var difficulty := "normal"
## Last match settings (see match_settings.gd); checked again when used.
static var match_settings := {}
## The colour of the first-person sleeves (viewmodel_arms.gd CAMOS); unlocked by level.
static var camo := "woodland"
## When the settings last changed (Unix time, ms): the newer copy wins in the cloud.
static var saved_at := 0


static func load_settings(path := "") -> void:
	if path == "":
		path = file
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		mouse_sensitivity = clampf(float(cfg.get_value("input", "mouse_sensitivity", mouse_sensitivity)), SENSITIVITY_MIN, SENSITIVITY_MAX)
		gamepad_sensitivity = clampf(float(cfg.get_value("input", "gamepad_sensitivity", gamepad_sensitivity)), 0.5, 10.0)
		invert_y = bool(cfg.get_value("input", "invert_y", invert_y))
		fov = clampf(float(cfg.get_value("video", "fov", fov)), FOV_MIN, FOV_MAX)
		volume = clampf(float(cfg.get_value("audio", "volume", volume)), 0.0, 1.0)
		var level := String(cfg.get_value("game", "difficulty", difficulty))
		if level in ["easy", "normal", "hard", "nightmare"]:
			difficulty = level
		var saved_match = cfg.get_value("game", "match", {})
		if saved_match is Dictionary:
			match_settings = saved_match
		camo = String(cfg.get_value("game", "camo", camo))
		saved_at = int(cfg.get_value("game", "saved_at", 0))
	_last_written = to_dict()
	apply_audio()


## Writes the settings. `touch`: mark them as changed now if they differ from the last
## write (the cloud copy with the newer time wins).
static func save_settings(path := "", touch := true) -> void:
	if path == "":
		path = file
	if touch:
		var now := to_dict()
		if now != _last_written:
			saved_at = int(Time.get_unix_time_from_system() * 1000.0)
	_last_written = to_dict()
	var cfg := ConfigFile.new()
	cfg.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("input", "gamepad_sensitivity", gamepad_sensitivity)
	cfg.set_value("input", "invert_y", invert_y)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("audio", "volume", volume)
	cfg.set_value("game", "difficulty", difficulty)
	cfg.set_value("game", "match", match_settings)
	cfg.set_value("game", "camo", camo)
	cfg.set_value("game", "saved_at", saved_at)
	cfg.save(path)


## Godot's Camera3D takes a vertical angle; this converts the horizontal setting.
static var _last_written := {}


## The settings that follow the player between devices (cloud save).
static func to_dict() -> Dictionary:
	return {
		"mouse_sensitivity": mouse_sensitivity, "gamepad_sensitivity": gamepad_sensitivity,
		"fov": fov, "invert_y": invert_y, "volume": volume, "difficulty": difficulty,
		"camo": camo, "match": match_settings,
	}


static func from_dict(d: Dictionary) -> void:
	mouse_sensitivity = clampf(float(d.get("mouse_sensitivity", mouse_sensitivity)), SENSITIVITY_MIN, SENSITIVITY_MAX)
	gamepad_sensitivity = clampf(float(d.get("gamepad_sensitivity", gamepad_sensitivity)), 0.5, 10.0)
	fov = clampf(float(d.get("fov", fov)), FOV_MIN, FOV_MAX)
	invert_y = bool(d.get("invert_y", invert_y))
	volume = clampf(float(d.get("volume", volume)), 0.0, 1.0)
	var level := String(d.get("difficulty", difficulty))
	if level in ["easy", "normal", "hard", "nightmare"]:
		difficulty = level
	camo = String(d.get("camo", camo))
	var m = d.get("match", match_settings)
	if m is Dictionary:
		match_settings = m


static func vertical_fov(horizontal: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(horizontal) * 0.5) * 9.0 / 16.0))


static func apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))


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
