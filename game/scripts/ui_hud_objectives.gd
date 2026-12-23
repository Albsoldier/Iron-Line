## Domination's zones on the HUD (Phase 13): a chip per zone (A, B, C) in the
## owner's colour as you see it (yours green, theirs red, neutral grey), with a bar
## showing how far your team has it, blinking amber while contested. Reads the zones
## the match gives (skirmish.gd, or a LAN client's match view: the host's state), 10
## times a second. Hidden in other modes.
extends HBoxContainer

const UI := preload("res://scripts/ui_theme.gd")
const Domination := preload("res://scripts/domination.gd")
const REFRESH := 0.1

var source  # skirmish.gd or net_match_view.gd
var player  # whose side the colours show: read live (a LAN client learns its team after the HUD binds)
var my_team: int:
	get:
		return int(player.team) if player != null and is_instance_valid(player) else 0
## Per zone: {panel, letter, bar, style}
var chips := {}
var _wait := 0.0
var _blink := 0.0


func _init() -> void:
	name = "Objectives"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 8)
	visible = false


func bind(the_source, the_player) -> void:
	source = the_source
	player = the_player
	for c in get_children():
		c.queue_free()
	chips.clear()
	var zones: Array = _zones()
	visible = not zones.is_empty()
	for z in zones:
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := UI.box(Color(0.05, 0.055, 0.05, 0.7), UI.FAINT, 2, 3, Vector2(10, 3))
		panel.add_theme_stylebox_override("panel", style)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		panel.add_child(v)
		var letter := UI.label(String(z.id), 18, UI.INK, HORIZONTAL_ALIGNMENT_CENTER, true)
		v.add_child(letter)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.custom_minimum_size = Vector2(38, 4)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := UI.box(UI.ALLY, Color(0, 0, 0, 0), 0, 1, Vector2.ZERO)
		bar.add_theme_stylebox_override("fill", fill)
		v.add_child(bar)
		add_child(panel)
		chips[String(z.id)] = {"panel": panel, "letter": letter, "bar": bar, "style": style, "fill": fill}
	_refresh()


func _zones() -> Array:
	if source == null or not is_instance_valid(source) or not ("zones" in source):
		return []
	return source.zones


## The chips' state as shown (tests): {id: {owner_seen ("ally", "enemy", "neutral"),
## progress, contested}}.
func shown() -> Dictionary:
	var out := {}
	for z in _zones():
		var owner := int(z.owner)
		out[String(z.id)] = {"owner_seen": "neutral" if owner < 0 else ("ally" if owner == my_team else "enemy"),
				"progress": Domination.progress_for(z, my_team), "contested": bool(z.contested)}
	return out


func _process(delta: float) -> void:
	if not visible:
		return
	_blink = fmod(_blink + delta * 4.0, TAU)
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = REFRESH
	_refresh()


func _refresh() -> void:
	for z in _zones():
		var c: Dictionary = chips.get(String(z.id), {})
		if c.is_empty():
			continue
		var owner := int(z.owner)
		var colour: Color = UI.FAINT if owner < 0 else (UI.ALLY if owner == my_team else UI.ENEMY)
		if bool(z.contested):
			colour = UI.WARN.lerp(Color.WHITE, 0.25 + 0.25 * sin(_blink))
		(c.style as StyleBoxFlat).border_color = colour
		(c.letter as Label).add_theme_color_override("font_color", colour if owner >= 0 or bool(z.contested) else UI.INK)
		var mine := Domination.progress_for(z, my_team)
		var theirs := Domination.progress_for(z, 1 - my_team)
		# The bar: how far your team has it (green), or the enemy's hold (red).
		(c.bar as ProgressBar).value = mine if mine > 0.0 else theirs
		(c.fill as StyleBoxFlat).bg_color = UI.ALLY if mine > 0.0 else UI.ENEMY
