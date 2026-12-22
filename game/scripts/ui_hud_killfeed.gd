## The kill feed (Phase 12): killer, weapon, victim in team colours, BOT and
## headshot tags; entries fade in, stay, then fade out; at most MAX at once. Plain
## notes (LAN messages) use the same strip. hud.gd keeps the text of each entry, so
## kill_feed_lines() reads as before.
extends VBoxContainer

const UI := preload("res://scripts/ui_theme.gd")
const MAX := 5
const FADE := 0.25

## Rows shown: [{node, time, total}].
var rows: Array = []


func _init() -> void:
	name = "KillFeed"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 3)


func clear_all() -> void:
	for r in rows:
		r.node.queue_free()
	rows.clear()


## One kill. parts: {killer, killer_color, killer_bot, weapon, victim, victim_color,
## victim_bot, headshot, mine}.
func add_kill(parts: Dictionary, seconds: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_cell(row, String(parts.killer), parts.killer_color, bool(parts.killer_bot))
	if String(parts.weapon) != "":
		row.add_child(UI.tag(String(parts.weapon).to_upper(), UI.DIM))
	_name_cell(row, String(parts.victim), parts.victim_color, bool(parts.victim_bot))
	if parts.headshot:
		row.add_child(UI.tag("HEADSHOT", UI.GOLD))
	_add(row, seconds, bool(parts.get("mine", false)))


func add_note(text: String, seconds: float) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(UI.label(text, UI.SIZE_SMALL + 1, UI.INK, HORIZONTAL_ALIGNMENT_LEFT, true))
	_add(row, seconds, false)


func _name_cell(row: HBoxContainer, text: String, color: Color, bot: bool) -> void:
	row.add_child(UI.label(text, UI.SIZE_BODY, color, HORIZONTAL_ALIGNMENT_LEFT, true))
	if bot:
		row.add_child(UI.tag("BOT", UI.FAINT, 10))


func _add(row: HBoxContainer, seconds: float, mine: bool) -> void:
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel", UI.box(Color(0.03, 0.035, 0.03, 0.55 if not mine else 0.75),
			Color(UI.OLIVE, 0.8) if mine else Color(0, 0, 0, 0), 1 if mine else 0, 2, Vector2(8, 2)))
	plate.add_child(row)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	plate.modulate = Color(1, 1, 1, 0)
	add_child(plate)
	rows.append({"node": plate, "time": seconds, "total": seconds})
	while rows.size() > MAX:
		rows.pop_front().node.queue_free()


func _process(delta: float) -> void:
	if rows.is_empty():
		return
	for r in rows:
		r.time -= delta
		var shown_for: float = float(r.total) - float(r.time)
		r.node.modulate.a = clampf(minf(shown_for / FADE, float(r.time) / FADE), 0.0, 1.0)
	var gone := rows.filter(func(r: Dictionary) -> bool: return float(r.time) <= 0.0)
	for r in gone:
		r.node.queue_free()
		rows.erase(r)
