## Bot AI debug overlay (Phase 24), for development only: F10 in a match on the
## gameplay authority (single player or the LAN host), in development builds or with
## --iron-line-dev (progression_dev.gd enabled()); never in a normal player's game.
## Shows, per bot: its state, personality, squad (leader marked) and goal, its last
## decision, how often it got stuck, what it is aware of; its path (a line), and the
## cover spot it chose. A corner line gives the bots' AI time and navigation queries.
## Updated five times a second; nothing it shows changes what bots do.
extends Node3D

const BotScript := preload("res://scripts/bot.gd")
const PATH_COLOR := Color(0.3, 0.9, 1.0)
const COVER_COLOR := Color(1.0, 0.8, 0.2)

var skirmish  # skirmish.gd
var _labels := {}   # bot -> Label3D
var _lines: MeshInstance3D
var _mesh := ImmediateMesh.new()
var _corner: Label
var _left := 0.0
var _ai0 := 0
var _nav0 := 0
var _t0 := 0


func _ready() -> void:
	name = "AiDebug"
	_lines = MeshInstance3D.new()
	_lines.mesh = _mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	_lines.material_override = mat
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines)
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	_corner = Label.new()
	_corner.position = Vector2(12, 120)
	_corner.add_theme_font_size_override("font_size", 14)
	_corner.add_theme_color_override("font_color", PATH_COLOR)
	_corner.add_theme_color_override("font_outline_color", Color.BLACK)
	_corner.add_theme_constant_override("outline_size", 4)
	layer.add_child(_corner)
	_ai0 = BotScript.think_usec
	_nav0 = BotScript.nav_queries
	_t0 = Time.get_ticks_msec()


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0 or skirmish == null:
		return
	_left = 0.2
	_mesh.clear_surfaces()
	var any := false
	for b in skirmish.bots:
		if not is_instance_valid(b):
			continue
		var l: Label3D = _labels.get(b)
		if l == null:
			l = Label3D.new()
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.font_size = 28
			l.pixel_size = 0.004
			l.outline_size = 8
			l.modulate = Color(0.85, 1.0, 0.85)
			add_child(l)
			_labels[b] = l
		l.visible = b.alive
		if not b.alive:
			continue
		l.global_position = b.global_position + Vector3(0, 2.35, 0)
		l.text = describe(b)
		var path: PackedVector3Array = b.nav.get_current_navigation_path() if b.is_moving_to_target() else PackedVector3Array()
		if path.size() > 1:
			if not any:
				_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
				any = true
			for i in path.size() - 1:
				_mesh.surface_set_color(PATH_COLOR)
				_mesh.surface_add_vertex(path[i] + Vector3(0, 0.15, 0))
				_mesh.surface_set_color(PATH_COLOR)
				_mesh.surface_add_vertex(path[i + 1] + Vector3(0, 0.15, 0))
		var cover = b.brain.cover_spot
		if cover != null and b.brain.state_name() in ["seek_cover", "in_cover", "reposition"]:
			if not any:
				_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
				any = true
			_mesh.surface_set_color(COVER_COLOR)
			_mesh.surface_add_vertex(cover)
			_mesh.surface_set_color(COVER_COLOR)
			_mesh.surface_add_vertex(cover + Vector3(0, 2.0, 0))
	if any:
		_mesh.surface_end()
	var secs := maxf((Time.get_ticks_msec() - _t0) / 1000.0, 0.001)
	_corner.text = "AI debug (F10)   bots %d   AI %.2f ms/s   nav queries %d/s   squads %d" % [skirmish.bots.size(),
			(BotScript.think_usec - _ai0) / 1000.0 / secs, int((BotScript.nav_queries - _nav0) / secs), skirmish.squads.squads.size()]
	if secs > 5.0:
		_ai0 = BotScript.think_usec
		_nav0 = BotScript.nav_queries
		_t0 = Time.get_ticks_msec()


## One bot's lines: "Name  state  (personality)", "squad 2 * leader  goal B", awareness,
## last decision and stuck count.
static func describe(b) -> String:
	var br = b.brain
	var sq = br.squad
	var squad_txt := "no squad"
	if sq != null:
		squad_txt = "squad %d%s  goal %s" % [sq.id, "  *leader" if sq.leader == b else "", sq.goal_name if sq.goal_name != "" else "-"]
	var aware := 0
	for e in br.awareness:
		if float(br.awareness[e]) > 0.05:
			aware += 1
	return "%s  %s  (%s)\n%s\naware %d  memory %d  stuck %d\n%s" % [b.bot_name, br.state_name().to_upper(), b.personality, squad_txt,
			aware, br.memory.size(), br.stuck_count, br.last_decision]
