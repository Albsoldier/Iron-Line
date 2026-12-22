## The health panel (Phase 12): a bar that eases to the current value, the number,
## and a warning when health is low. Reads the player's existing health (regenerated
## by the gameplay authority); changes nothing.
##
## Iron Line has no stamina: sprinting is unlimited. No stamina bar is shown: one
## would need a new gameplay rule (docs/PHASE_12_UI_POLISH.md).
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const LOW := 0.35  # below this share of max health: the warning

var player
var bar: ProgressBar
var value_label: Label
var caption: Label
## The bar's eased value (0..1), and the health it is easing towards.
var shown := 1.0
var _target := 1.0
var _last_health := -1
var _pulse := 0.0
var _fill: StyleBoxFlat


func _init() -> void:
	name = "Vitals"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UI.box(Color(0.05, 0.055, 0.05, 0.62), Color(UI.EDGE, 0.55), 1, 3, Vector2(12, 8)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	caption = UI.label("HEALTH", UI.SIZE_SMALL, UI.DIM)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(caption)
	value_label = UI.label("100", 30, UI.INK, HORIZONTAL_ALIGNMENT_RIGHT, true)
	value_label.name = "HealthValue"
	top.add_child(value_label)
	bar = ProgressBar.new()
	bar.name = "HealthBar"
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.custom_minimum_size = Vector2(210, 10)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill = UI.box(UI.ALLY, Color(0, 0, 0, 0), 0, 2, Vector2.ZERO)
	bar.add_theme_stylebox_override("fill", _fill)
	v.add_child(bar)


func bind(the_player) -> void:
	player = the_player
	_last_health = -1
	shown = _ratio()
	_refresh()


func _ratio() -> float:
	if player == null or not is_instance_valid(player):
		return 0.0
	return clampf(float(player.health) / maxf(float(player.max_health), 1.0), 0.0, 1.0)


## True while health is low (the warning shows).
func is_low() -> bool:
	return _target < LOW


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var h := int(player.health)
	if h != _last_health:
		_last_health = h
		_target = _ratio()
		value_label.text = str(maxi(h, 0))
		var color := UI.DANGER if _target < LOW else (UI.WARN if _target < 0.6 else UI.ALLY)
		_fill.bg_color = color
		caption.text = "HEALTH  LOW" if _target < LOW else "HEALTH"
		caption.add_theme_color_override("font_color", UI.DANGER if _target < LOW else UI.DIM)
	# Ease the bar (fast down, slower up), and pulse the number when low.
	if absf(shown - _target) > 0.001:
		var speed := 6.0 if _target < shown else 2.5
		shown = move_toward(shown, _target, maxf(absf(_target - shown) * speed, 0.15) * delta)
		bar.value = shown
	if _target < LOW and player.alive:
		_pulse = fmod(_pulse + delta * 2.2, TAU)
		value_label.modulate = Color(1, 1, 1, 0.65 + 0.35 * cos(_pulse))
		value_label.add_theme_color_override("font_color", UI.DANGER)
	elif _pulse != 0.0 or value_label.modulate.a < 1.0:
		_pulse = 0.0
		value_label.modulate = Color.WHITE
		value_label.add_theme_color_override("font_color", UI.INK)


func _refresh() -> void:
	_target = _ratio()
	bar.value = shown
