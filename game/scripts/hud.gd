## The heads-up display: crosshair (its gap shows the real spread), hit markers,
## ammo and weapon, health, range statistics, the "click to play" screen and the
## pause menu with settings.
extends CanvasLayer

const Settings := preload("res://scripts/settings.gd")
const Sfx := preload("res://scripts/sfx.gd")

var main  # main.gd
var player
var weapon

var hit_marker_time := 0.0
var _hit_kind := "hit"

var _draw: Control
var _ammo: Label
var _reserve: Label
var _weapon_name: Label
var _health: Label
var _stats: Label
var _start_panel: Button
var _pause_panel: Control
var _font_big := 44
var _version := ""


func setup(game: Node) -> void:
	main = game
	player = game.player
	weapon = player.weapon
	weapon.hit.connect(_on_hit)


func _ready() -> void:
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

	_ammo = _label(root, _font_big, HORIZONTAL_ALIGNMENT_RIGHT)
	_ammo.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_ammo.offset_left = -260
	_ammo.offset_top = -96
	_ammo.offset_right = -110
	_ammo.offset_bottom = -40
	_reserve = _label(root, 24, HORIZONTAL_ALIGNMENT_LEFT)
	_reserve.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_reserve.offset_left = -104
	_reserve.offset_top = -80
	_reserve.offset_right = -20
	_reserve.offset_bottom = -46
	_weapon_name = _label(root, 18, HORIZONTAL_ALIGNMENT_RIGHT)
	_weapon_name.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_name.offset_left = -360
	_weapon_name.offset_top = -40
	_weapon_name.offset_right = -24
	_weapon_name.offset_bottom = -14

	_health = _label(root, _font_big, HORIZONTAL_ALIGNMENT_LEFT)
	_health.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_health.offset_left = 28
	_health.offset_top = -96
	_health.offset_right = 200
	_health.offset_bottom = -40

	_stats = _label(root, 16, HORIZONTAL_ALIGNMENT_RIGHT)
	_stats.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_stats.offset_left = -420
	_stats.offset_top = 16
	_stats.offset_right = -20
	_stats.offset_bottom = 120

	_build_start_panel(root)
	_build_pause_panel(root)


func _label(parent: Control, size: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.95, 0.94, 0.88))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _build_start_panel(root: Control) -> void:
	_start_panel = Button.new()
	_start_panel.flat = true
	_start_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_start_panel.focus_mode = Control.FOCUS_NONE
	_start_panel.pressed.connect(func() -> void: main.start_playing())
	root.add_child(_start_panel)
	var shade := ColorRect.new()
	shade.color = Color(0.05, 0.06, 0.05, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_panel.add_child(shade)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_panel.add_child(box)
	var title := _label(box, 64, HORIZONTAL_ALIGNMENT_CENTER)
	title.text = "IRON LINE"
	var sub := _label(box, 20, HORIZONTAL_ALIGNMENT_CENTER)
	sub.text = "Training ground   ·   v" + _version
	sub.modulate = Color(0.8, 0.78, 0.68)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 24)
	box.add_child(gap)
	var click := _label(box, 30, HORIZONTAL_ALIGNMENT_CENTER)
	click.text = "Click to play"
	var help := _label(box, 17, HORIZONTAL_ALIGNMENT_CENTER)
	help.text = "WASD move   ·   Mouse look   ·   Left click fire   ·   Right click aim\n" \
			+ "R reload   ·   1 / 2 or wheel switch weapon   ·   Space jump\n" \
			+ "Shift sprint   ·   Ctrl or C crouch   ·   Esc pause\n" \
			+ "Gamepads work too."
	help.modulate = Color(0.85, 0.85, 0.8)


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
	_slider(box, "Volume", 0.0, 1.0, 0.05, Settings.volume,
			func(v: float) -> void:
				Settings.volume = v
				Settings.apply_audio())
	var invert := CheckBox.new()
	invert.text = "Invert look up/down"
	invert.button_pressed = Settings.invert_y
	invert.toggled.connect(func(on: bool) -> void: Settings.invert_y = on)
	box.add_child(invert)

	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(func() -> void: main.start_playing())
	box.add_child(resume)
	var reset := Button.new()
	reset.text = "Reset range statistics"
	reset.pressed.connect(func() -> void: weapon.reset_stats())
	box.add_child(reset)
	if not OS.has_feature("web"):
		var quit := Button.new()
		quit.text = "Quit"
		quit.pressed.connect(func() -> void: main.quit_game())
		box.add_child(quit)


func _slider(parent: Control, text: String, lo: float, hi: float, step: float, value: float, on_change: Callable) -> void:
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


## state: "start" (click to play), "playing" or "paused".
func show_state(state: String) -> void:
	_start_panel.visible = state == "start"
	_pause_panel.visible = state == "paused"


func is_pause_menu_open() -> bool:
	return _pause_panel.visible


func _on_hit(info: Dictionary) -> void:
	hit_marker_time = 0.3
	if info.killed:
		_hit_kind = "kill"
	elif info.zone == "head":
		_hit_kind = "headshot"
	else:
		_hit_kind = "hit"
	Sfx.play(self, _hit_kind, -6.0, 0.0)


func _process(delta: float) -> void:
	if player == null:
		return
	hit_marker_time = maxf(hit_marker_time - delta, 0.0)
	_ammo.text = str(weapon.mag())
	var low: bool = weapon.mag() <= int(weapon.stats().magazine) / 4
	_ammo.add_theme_color_override("font_color", Color(1.0, 0.45, 0.3) if low else Color(0.95, 0.94, 0.88))
	_reserve.text = "/ ∞" if weapon.infinite_reserve else "/ %d" % weapon.reserve()
	_weapon_name.text = ("RELOADING   " if weapon.is_reloading() else "") + weapon.weapon_name().to_upper()
	_health.text = "+ %d" % player.health
	_stats.text = "Shots %d   Hits %d   Accuracy %d%%\nHeadshots %d   Targets down %d" % [
		weapon.shots_fired, weapon.shots_hit, int(round(weapon.accuracy() * 100.0)),
		weapon.headshots, weapon.kills]
	_draw.queue_redraw()


func _on_draw() -> void:
	if player == null:
		return
	var size := _draw.size
	var center := size * 0.5
	var ink := Color(0.97, 0.97, 0.94)
	var outline := Color(0, 0, 0, 0.6)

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
			_draw.draw_line(a, b, Color(outline, outline.a * alpha), 4.0)
			_draw.draw_line(a, b, Color(ink, alpha), 2.0)
		_draw.draw_circle(center, 1.5, Color(ink, alpha))
	elif weapon.aim_amount() > 0.98 and bool(weapon.stats().get("optic", false)):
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
		_draw.draw_rect(Rect2(top, Vector2(w * weapon.reload_progress(), 5)), ink)

	# Health bar
	var bar := Rect2(Vector2(28, size.y - 36), Vector2(200, 8))
	_draw.draw_rect(bar, Color(0, 0, 0, 0.5))
	var hp := float(player.health) / float(player.max_health)
	_draw.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp, bar.size.y)), Color(0.55, 0.85, 0.45) if hp > 0.35 else Color(0.95, 0.35, 0.25))
