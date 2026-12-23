## The tactical minimap (Phase 12): north-up, the whole Compound. Shows the map's
## boundary and its cover (the level's own colliders, read once), you (an arrow) and
## your living teammates. Never enemies: the game has no rule that reveals them.
## In free-for-all there are no teammates, so only you are shown.
## Markers refresh 10 times a second, not every frame.
extends Control

const UI := preload("res://scripts/ui_theme.gd")
const REFRESH := 0.1

var main
var player
var level
## The map's half-size in metres (the arena's HALF), and its cover, as 2D rects (metres).
var half := 30.0
var cover: Array[Rect2] = []
## Teammates last drawn: [{pos: Vector2 (metres), yaw}] (tests).
var allies: Array = []
var _wait := 0.0


func _init() -> void:
	name = "Minimap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(150, 150)


## Points the map at a level. False (and hidden) for a level without a map (the range).
func bind(the_main, the_player, the_level) -> bool:
	main = the_main
	player = the_player
	level = the_level
	cover.clear()
	allies.clear()
	var ok: bool = level != null and is_instance_valid(level) and level.has_method("blocker_boxes")
	if ok:
		half = float(level.half_size()) if level.has_method("half_size") else 30.0
		for b: AABB in level.blocker_boxes():
			# Walls beyond the edge are the boundary itself: drawn as the frame instead.
			if absf(b.get_center().x) > half or absf(b.get_center().z) > half:
				continue
			cover.append(Rect2(Vector2(b.position.x, b.position.z), Vector2(b.size.x, b.size.z)))
	visible = ok
	queue_redraw()
	return ok


func _process(delta: float) -> void:
	if not visible:
		return
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = REFRESH
	allies = _teammates()
	queue_redraw()


func _zones() -> Array:
	if main == null:
		return []
	if main.skirmish != null and is_instance_valid(main.skirmish):
		return main.skirmish.zones
	if main.lan_view != null and is_instance_valid(main.lan_view):
		return main.lan_view.zones
	return []


## Living teammates (not you): the host's or single player's soldiers, or a LAN client's
## puppets. Nobody in free-for-all.
func _teammates() -> Array:
	var out := []
	if player == null or not is_instance_valid(player) or main == null:
		return out
	var team_mode := false
	var list: Array = []
	if main.skirmish != null and is_instance_valid(main.skirmish):
		team_mode = main.skirmish.is_team_mode()
		list = main.skirmish.soldiers
	elif main.lan_view != null and main.net_match != null:
		team_mode = main.lan_view.is_team_mode()
		list = main.net_match.puppets.values()
	if not team_mode:
		return out
	for s in list:
		if s == player or not is_instance_valid(s) or not bool(s.get("alive")) or int(s.get("team")) != int(player.team):
			continue
		var p: Vector3 = s.global_position
		out.append({"pos": Vector2(p.x, p.z), "yaw": float(s.rotation.y)})
	return out


func _to_map(p: Vector2) -> Vector2:
	var s := size.x / (half * 2.0)
	return size * 0.5 + p * s


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.04, 0.045, 0.04, 0.72))
	var s := size.x / (half * 2.0)
	# Grid every 10 m, then the cover.
	for i in range(-int(half), int(half) + 1, 10):
		var x := size.x * 0.5 + i * s
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(UI.EDGE_SOFT, 0.35), 1.0)
		draw_line(Vector2(0, x), Vector2(size.x, x), Color(UI.EDGE_SOFT, 0.35), 1.0)
	for c in cover:
		draw_rect(Rect2(_to_map(c.position), c.size * s), Color(0.5, 0.52, 0.46, 0.55))
	draw_rect(r, Color(UI.OLIVE, 0.9), false, 1.5)  # the boundary
	# Domination's zones (Phase 13): a ring and a letter in the owner's colour.
	for z in _zones():
		var at := _to_map(Vector2(z.pos.x, z.pos.z))
		var owner := int(z.owner)
		var c: Color = UI.FAINT if owner < 0 else (UI.ALLY if player != null and owner == int(player.team) else UI.ENEMY)
		if bool(z.contested):
			c = UI.WARN
		draw_arc(at, float(z.radius) * s, 0.0, TAU, 20, Color(c, 0.9), 1.5)
		draw_string(get_theme_default_font(), at + Vector2(-3.5, 4.0), String(z.id), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, c)
	# North.
	draw_string(get_theme_default_font(), Vector2(size.x * 0.5 - 4, 13), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.OLIVE_BRIGHT)
	for a in allies:
		var at := _to_map(a.pos)
		draw_circle(at, 3.2, Color(0, 0, 0, 0.6))
		draw_circle(at, 2.5, UI.ALLY)
	if player != null and is_instance_valid(player) and player.alive:
		var p: Vector3 = player.global_position
		_arrow(_to_map(Vector2(p.x, p.z)), float(player.rotation.y), UI.GOLD)


## An arrow pointing where yaw faces (yaw 0 faces -Z: up on the map).
func _arrow(at: Vector2, yaw: float, color: Color) -> void:
	var dir := Vector2(-sin(yaw), -cos(yaw))
	var side := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array([at + dir * 7.0, at - dir * 4.0 + side * 4.5, at - dir * 2.0, at - dir * 4.0 - side * 4.5])
	draw_colored_polygon(pts, Color(0, 0, 0, 0.6))
	draw_colored_polygon(PackedVector2Array([at + dir * 6.0, at - dir * 3.5 + side * 3.8, at - dir * 1.8, at - dir * 3.5 - side * 3.8]), color)
