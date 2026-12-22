## The match results screen, in the menus' style: the outcome, the winning team and
## final team scores, the match's map, mode and length, your kills, deaths and K/D,
## the XP you earned item by item, your rank with its progress bar (and a promotion
## banner), and the final scoreboard with bots marked. Scrolls when it doesn't fit.
## The HUD (hud.gd) opens it; main.gd's play_again(), back_to_menu() and
## leave_lan_to_menu() are its buttons.
extends ColorRect

const MatchSettings := preload("res://scripts/match_settings.gd")
const Progression := preload("res://scripts/progression.gd")
const Sfx := preload("res://scripts/sfx.gd")
const LanMaps := {"compound": "Compound"}

const INK := Color(0.95, 0.94, 0.88)
const DIM := Color(0.75, 0.73, 0.65)
const GOLD := Color(1.0, 0.85, 0.45)
const WIN := Color(0.6, 0.9, 0.5)
const LOSS := Color(1.0, 0.5, 0.4)
const ALLY := Color(0.6, 0.85, 0.55)
const ENEMY := Color(0.95, 0.55, 0.45)

var main  # main.gd

## For tests: the heading, the XP lines, and the scoreboard grid.
var title: Label
var grid: GridContainer
var xp_label: Label
var rank_label: Label
var rank_bar: ProgressBar
var promotion_label: Label
## How long the last build took (ms), for measurements.
var last_build_msec := 0.0

var _box: VBoxContainer
var _sub: Label
var _summary: Label
var _xp_box: VBoxContainer
var _buttons: HBoxContainer


func _ready() -> void:
	color = Color(0.05, 0.06, 0.04, 0.9)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	# The results scroll; the buttons stay at the bottom, always in view.
	var outer := VBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.offset_top = 12
	outer.offset_bottom = -16
	add_child(outer)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(760, 0)
	_box.add_theme_constant_override("separation", 8)
	center.add_child(_box)
	title = _label(_box, 52)
	_sub = _label(_box, 18)
	_sub.add_theme_color_override("font_color", DIM)
	_summary = _label(_box, 20)
	promotion_label = _label(_box, 26)
	promotion_label.add_theme_color_override("font_color", GOLD)
	_xp_box = VBoxContainer.new()
	_xp_box.add_theme_constant_override("separation", 2)
	_box.add_child(_xp_box)
	xp_label = _label(_box, 17)
	xp_label.add_theme_color_override("font_color", GOLD)
	rank_label = _label(_box, 18)
	rank_bar = ProgressBar.new()
	rank_bar.custom_minimum_size = Vector2(520, 16)
	rank_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rank_bar.show_percentage = false
	rank_bar.max_value = 1.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.78, 0.66, 0.3)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.15, 0.16, 0.12)
	rank_bar.add_theme_stylebox_override("fill", fill)
	rank_bar.add_theme_stylebox_override("background", back)
	_box.add_child(rank_bar)
	var board_title := _label(_box, 20)
	board_title.text = "Final scoreboard"
	grid = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(grid)
	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 8)
	_buttons.custom_minimum_size = Vector2(760, 0)
	_buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	outer.add_child(_buttons)


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false


## Shows the result. `match` answers like skirmish.gd (the host, single player) or
## net_match_view.gd (a LAN client); `player` is this computer's.
func open(res: Dictionary, match_rules, player) -> void:
	if not visible:
		Sfx.ui(self, "notify_end")
	var started := Time.get_ticks_usec()
	visible = true
	var team_mode: bool = match_rules.is_team_mode()
	var my_team: int = int(player.team)
	# Heading and the winner.
	if res.get("draw", false):
		title.text = "DRAW"
		title.add_theme_color_override("font_color", GOLD)
	elif match_rules.settings.get("player_plays", true):
		var won := bool(res.get("player_won", false))
		title.text = "VICTORY" if won else "DEFEAT"
		title.add_theme_color_override("font_color", WIN if won else LOSS)
	else:
		title.text = String(res.get("winner_name", "")).to_upper() + " WIN"
		title.add_theme_color_override("font_color", INK)
	var why := "Time's up" if res.get("reason", "") == "time" else "Score limit reached"
	var length := int(res.get("duration", 0))
	_sub.text = "%s   ·   %s   ·   %s   ·   %d:%02d" % [why, MatchSettings.MODE_LABELS.get(match_rules.mode, match_rules.mode),
			LanMaps.get(String(res.get("map", "compound")), "Compound"), length / 60, length % 60]
	var scores: Dictionary = res.get("team_scores", {})
	if team_mode:
		var winner := "Draw" if res.get("draw", false) else "%s win" % match_rules.team_name(int(res.get("winner_team", 0)))
		_summary.text = "%s   ·   %s %d  —  %d %s" % [winner, match_rules.team_name(0), int(scores.get(0, match_rules.team_score(0))),
				int(scores.get(1, match_rules.team_score(1))), match_rules.team_name(1)]
	else:
		_summary.text = "Draw" if res.get("draw", false) else "%s wins" % String(res.get("winner_name", ""))
	# Your match.
	var kills: int = match_rules.player_kills
	var deaths: int = match_rules.player_deaths
	var kd := ("%.2f" % (float(kills) / deaths)) if deaths > 0 else ("%d.00 (no deaths)" % kills)
	_clear(_xp_box)
	_line(_xp_box, "Kills %d   ·   Deaths %d   ·   K/D %s   ·   Headshot kills %d" % [kills, deaths, kd,
			match_rules.player_headshots], 19, INK)
	xp_label.text = "Saving your progress..." if match_rules.settings.get("player_plays", true) else ""
	promotion_label.text = ""
	_show_rank(main.profile.xp if main != null else 0)
	# Scoreboard: bots marked once other people play.
	_fill_grid(match_rules.scoreboard(), team_mode, my_team, match_rules)
	_make_buttons()
	last_build_msec = (Time.get_ticks_usec() - started) / 1000.0


## What the match earned (main.gd record_match()): the XP item by item, the rank, a
## promotion, new unlocks, or why nothing was counted.
func show_progress(r: Dictionary) -> void:
	if r.is_empty():
		xp_label.text = ""
		return
	if r.get("duplicate", false):
		xp_label.text = "This match was already counted."
		return
	var b: Dictionary = r.get("breakdown", {})
	var lines := []
	if not b.is_empty():
		lines.append("Completing the match  +%d" % int(b.completion))
		lines.append("Kills  +%d" % int(b.kills))
		if int(b.headshots) > 0:
			lines.append("Headshot kills  +%d" % int(b.headshots))
		lines.append("Result  +%d" % int(b.result))
		if not is_equal_approx(float(b.multiplier), 1.0):
			lines.append("Bot difficulty  ×%s" % str(b.multiplier))
	for l in lines:
		_line(_xp_box, l, 16, DIM)
	var text := "+%d XP" % int(r.get("xp_gained", 0))
	if r.get("level_up", false):
		text += "   ·   LEVEL UP: level %d" % main.profile.level()
	var unlocked: Array = r.get("new_unlocks", [])
	if not unlocked.is_empty():
		text += "   ·   Unlocked: " + ", ".join(unlocked.map(func(id: String) -> String: return Progression.unlock_name(id)))
	if r.get("note", "") != "":
		text += "\n" + String(r.note)
	xp_label.text = text
	if r.get("promoted", false):
		promotion_label.text = "PROMOTED TO %s" % String(r.rank_after.name).to_upper()
		Sfx.ui(self, "notify_promotion")
	_show_rank(main.profile.xp)


func _show_rank(total_xp: int) -> void:
	var info := Progression.rank_info(total_xp)
	if info.next_xp < 0:
		rank_label.text = "%s   ·   %d XP   ·   the highest rank" % [info.name, total_xp]
	else:
		rank_label.text = "%s   ·   %d XP   ·   %d XP to %s" % [info.name, total_xp, int(info.next_xp) - total_xp, info.next_name]
	rank_bar.value = float(info.progress)


func _fill_grid(rows: Array, team_mode: bool, my_team: int, match_rules) -> void:
	_clear(grid)
	for h in ["Soldier", "Team" if team_mode else "", "Kills", "Deaths", "Score"]:
		var l := _label(grid, 15)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.text = h
		l.add_theme_color_override("font_color", DIM)
	var humans := rows.filter(func(r: Dictionary) -> bool: return not r.get("bot", false)).size()
	for r in rows:
		var bot: bool = r.get("bot", false)
		var color := GOLD if r.is_player else INK
		if team_mode and not r.is_player:
			color = ALLY if int(r.team) == my_team else ENEMY
		if bot and humans > 1:
			color = color.darkened(0.25)
		var name := String(r.name) + ("  · bot" if bot and humans > 1 else "")
		for c in [name, match_rules.team_name(int(r.team)) if team_mode else "", str(r.kills), str(r.deaths),
				str(r.get("score", int(r.kills) * 100))]:
			var l := _label(grid, 17)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			l.text = c
			l.add_theme_color_override("font_color", color)


func _make_buttons() -> void:
	_clear(_buttons)
	if main == null:
		return
	var lan_client: bool = main.lan_client_match
	var lan_host: bool = main.network != null and main.network.is_host()
	if lan_client:
		_button("Return to lobby", func() -> void: main.back_to_menu())
	else:
		_button("Play again", func() -> void: main.play_again())
		if lan_host:
			_button("Return to lobby", func() -> void: main.back_to_menu())
	_button("Main menu", func() -> void:
		if lan_client or lan_host:
			main.leave_lan_to_menu()
		else:
			main.back_to_menu())


# --- Widgets (the menus' look) ------------------------------------------------------

func _label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if parent == _box else TextServer.AUTOWRAP_OFF
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _line(parent: Control, text: String, size: int, c: Color) -> void:
	var l := _label(parent, size)
	l.text = text
	l.add_theme_color_override("font_color", c)


func _button(text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 22)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	_buttons.add_child(b)


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
