## The ammunition panel (Phase 12): weapon name, magazine / reserve, a reload bar,
## grenades and the weapon slots, with quiet warnings when the magazine runs low or
## empty. Reads the weapon's existing state; labels change only when it does.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

var weapon
var weapon_label: Label
var mag_label: Label
var reserve_label: Label
var status_label: Label
var grenades_label: Label
var slots_label: Label
var reload_bar: ProgressBar
var _last := []
## "", "low" or "empty": the magazine warning showing (tests).
var warning := ""


func _init() -> void:
	name = "Ammo"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UI.box(Color(0.05, 0.055, 0.05, 0.62), Color(UI.EDGE, 0.55), 1, 3, Vector2(12, 8)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	add_child(v)
	weapon_label = UI.label("", UI.SIZE_SMALL, UI.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	v.add_child(weapon_label)
	var counts := HBoxContainer.new()
	counts.alignment = BoxContainer.ALIGNMENT_END
	counts.add_theme_constant_override("separation", 4)
	v.add_child(counts)
	status_label = UI.label("", UI.SIZE_SMALL, UI.WARN)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	counts.add_child(status_label)
	mag_label = UI.label("0", 34, UI.INK, HORIZONTAL_ALIGNMENT_RIGHT, true)
	mag_label.name = "Magazine"
	counts.add_child(mag_label)
	reserve_label = UI.label("/ 0", 18, UI.DIM, HORIZONTAL_ALIGNMENT_LEFT, true)
	reserve_label.name = "Reserve"
	reserve_label.size_flags_vertical = Control.SIZE_SHRINK_END
	counts.add_child(reserve_label)
	reload_bar = ProgressBar.new()
	reload_bar.show_percentage = false
	reload_bar.max_value = 1.0
	reload_bar.custom_minimum_size = Vector2(220, 4)
	reload_bar.modulate = Color(1, 1, 1, 0)
	reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(reload_bar)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 10)
	v.add_child(bottom)
	slots_label = UI.label("", UI.SIZE_SMALL, UI.DIM)
	slots_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(slots_label)
	grenades_label = UI.label("", UI.SIZE_SMALL, UI.INK, HORIZONTAL_ALIGNMENT_RIGHT)
	grenades_label.name = "Grenades"
	bottom.add_child(grenades_label)


func bind(the_weapon) -> void:
	weapon = the_weapon
	_last = []


func _process(_delta: float) -> void:
	if weapon == null or not is_instance_valid(weapon):
		return
	var reloading: bool = weapon.is_reloading()
	# Plain numbers only (no strings or arrays built each frame).
	var state := [weapon.mag(), weapon.reserve(), weapon.current, weapon.grenades, reloading,
			weapon.infinite_reserve, weapon.player.arsenal.slots.size() if "player" in weapon else 0]
	if state != _last:
		_last = state
		_update(reloading)
	if reloading:
		reload_bar.value = weapon.reload_progress()


func _update(reloading: bool) -> void:
	var mag: int = weapon.mag()
	var size: int = maxi(int(weapon.stats().magazine), 1)
	var reserve: int = weapon.reserve()
	weapon_label.text = String(weapon.weapon_name()).to_upper()
	mag_label.text = str(mag)
	reserve_label.text = "/ ∞" if weapon.infinite_reserve else "/ %d" % reserve
	warning = "empty" if mag == 0 else ("low" if mag <= size / 4 else "")
	mag_label.add_theme_color_override("font_color", UI.DANGER if warning == "empty" else (UI.WARN if warning == "low" else UI.INK))
	if reloading:
		status_label.text = "RELOADING"
		status_label.add_theme_color_override("font_color", UI.OLIVE_BRIGHT)
	elif warning == "empty":
		status_label.text = "RELOAD  (R)" if (reserve > 0 or weapon.infinite_reserve) else "NO AMMO"
		status_label.add_theme_color_override("font_color", UI.DANGER)
	elif warning == "low":
		status_label.text = "LOW AMMO"
		status_label.add_theme_color_override("font_color", UI.WARN)
	else:
		status_label.text = ""
	reload_bar.modulate = Color(1, 1, 1, 1 if reloading else 0)
	reload_bar.value = weapon.reload_progress() if reloading else 0.0
	grenades_label.text = "GRENADES  %d  (G)" % weapon.grenades
	grenades_label.add_theme_color_override("font_color", UI.INK if weapon.grenades > 0 else UI.FAINT)
	var names: Array = []
	var ids: Array = weapon.weapon_ids()
	for i in ids.size():
		var short := String(WeaponData.WEAPONS[ids[i]].name).get_slice(" ", 0)
		names.append(("[%d %s]" if i == weapon.current else "%d %s") % [i + 1, short])
	slots_label.text = "  ".join(names)
