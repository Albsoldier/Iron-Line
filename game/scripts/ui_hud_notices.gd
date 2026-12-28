## Progression notices (Phase 19): level up, weapon level up, new weapon, new
## attachment, mastery reward. One at a time below the score bar, out of the way of
## the crosshair; the rest wait in a queue, so they never overlap. In the HUD's style:
## a dark panel with an olive edge, a small heading and one line.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const SHOW := 2.6       # seconds each notice stays
const FADE := 0.25
const QUEUE_MAX := 12   # older ones are dropped past this (a burst of unlocks)

## Waiting notices: [{title, detail, color}]. The one shown is `current`.
var queue: Array = []
var current := {}
## Every notice shown since the last clear (tests, the results summary).
var shown: Array = []

var _left := 0.0
var _title: Label
var _detail: Label
var _extra: Label


func _init() -> void:
	name = "Notices"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UI.box(UI.BG, UI.OLIVE, 1, 2, Vector2(16, 8)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	_title = UI.label("", UI.SIZE_SMALL, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_title)
	_detail = UI.label("", UI.SIZE_BODY, UI.INK, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_detail)
	# Phase 21: an optional third line (a challenge's description and reward).
	_extra = UI.label("", UI.SIZE_SMALL, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_extra.visible = false
	v.add_child(_extra)
	visible = false
	modulate.a = 0.0


## Queues a notice. `color` tints the heading (gold for the player's level).
func push(title: String, detail: String, color := UI.OLIVE_BRIGHT, extra := "") -> void:
	queue.append({"title": title, "detail": detail, "color": color, "extra": extra})
	while queue.size() > QUEUE_MAX:
		queue.pop_front()
	if current.is_empty():
		_next()


func clear_all() -> void:
	queue.clear()
	current = {}
	shown.clear()
	visible = false
	modulate.a = 0.0


func busy() -> bool:
	return not current.is_empty() or not queue.is_empty()


func _next() -> void:
	if queue.is_empty():
		current = {}
		visible = false
		return
	current = queue.pop_front()
	shown.append(current)
	_title.text = String(current.title).to_upper()
	_title.add_theme_color_override("font_color", current.color)
	_detail.text = String(current.detail)
	_extra.text = String(current.get("extra", ""))
	_extra.visible = _extra.text != ""
	_left = SHOW + (0.8 if _extra.visible else 0.0)
	visible = true


func _process(delta: float) -> void:
	if current.is_empty():
		return
	_left -= delta
	var t := (SHOW + (0.8 if _extra.visible else 0.0)) - _left
	modulate.a = clampf(minf(t / FADE, _left / FADE), 0.0, 1.0)
	if _left <= 0.0:
		_next()
