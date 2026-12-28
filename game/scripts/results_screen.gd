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
const MapCatalog := preload("res://scripts/map_catalog.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const Challenges := preload("res://scripts/challenges.gd")

const UI := preload("res://scripts/ui_theme.gd")
const INK := UI.INK
const DIM := UI.DIM
const GOLD := UI.GOLD
const WIN := UI.ALLY
const LOSS := UI.DANGER
const ALLY := UI.ALLY
const ENEMY := UI.ENEMY

var main  # main.gd

## For tests: the heading, the XP lines, and the scoreboard grid.
var title: Label
var grid: GridContainer
var xp_label: Label
var rank_label: Label
var rank_bar: ProgressBar
var promotion_label: Label
## Phase 19: the level and its progress, each weapon's progress, what was unlocked.
var level_label: Label
var level_bar: ProgressBar
var weapons_box: VBoxContainer
var unlocks_label: Label
## Phase 21: challenges completed and progressed, mastery tiers, new titles and medals.
var challenges_box: VBoxContainer
## How long the last build took (ms), for measurements.
var last_build_msec := 0.0

var _box: VBoxContainer
var _sub: Label
var _summary: Label
var _xp_box: VBoxContainer
var _buttons: HBoxContainer


func _ready() -> void:
	color = Color(UI.BG_DEEP, 0.9)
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
	var card := UI.panel(Vector2(30, 20))
	center.add_child(card)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(760, 0)
	_box.add_theme_constant_override("separation", 8)
	card.add_child(_box)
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
	rank_bar.add_theme_stylebox_override("fill", UI.box(UI.GOLD.darkened(0.15), Color(0, 0, 0, 0), 0, 2, Vector2.ZERO))
	_box.add_child(rank_bar)
	level_label = _label(_box, 17)
	level_label.name = "LevelLine"
	level_bar = _bar(_box, UI.OLIVE_BRIGHT, 520)
	weapons_box = VBoxContainer.new()
	weapons_box.name = "WeaponProgress"
	weapons_box.add_theme_constant_override("separation", 2)
	weapons_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(weapons_box)
	unlocks_label = _label(_box, 16)
	unlocks_label.name = "Unlocked"
	unlocks_label.add_theme_color_override("font_color", UI.OLIVE_BRIGHT)
	challenges_box = VBoxContainer.new()
	challenges_box.name = "ChallengeProgress"
	challenges_box.add_theme_constant_override("separation", 2)
	challenges_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(challenges_box)
	var board_title := UI.section("Final scoreboard")
	_box.add_child(board_title)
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
			MapCatalog.name_of(String(res.get("map", "compound"))), length / 60, length % 60]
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
	level_label.text = ""
	level_bar.visible = false
	unlocks_label.text = ""
	_clear(weapons_box)
	_clear(challenges_box)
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
		# Phase 19: every item, in the order it happened in the match.
		lines.append("Eliminations  +%d" % int(b.kills))
		if int(b.get("headshots", 0)) > 0:
			lines.append("Headshot bonus  +%d" % int(b.headshots))
		if int(b.get("assists", 0)) > 0:
			lines.append("Assists  +%d" % int(b.assists))
		if int(b.get("objectives", 0)) > 0:
			lines.append("Objectives (zones captured)  +%d" % int(b.objectives))
		lines.append("Match completion  +%d" % int(b.completion))
		lines.append("%s  +%d" % [{"win": "Victory", "draw": "Draw"}.get(_outcome(r), "Result"), int(b.result)])
		if not is_equal_approx(float(b.multiplier), 1.0):
			lines.append("Bot difficulty  ×%s" % str(b.multiplier))
	for l in lines:
		_line(_xp_box, l, 16, DIM)
	var text := "+%d XP" % int(r.get("xp_gained", 0))
	if int(r.get("challenge_xp", 0)) > 0:
		text += "   ·   +%d XP from challenges" % int(r.challenge_xp)
	if int(r.get("levels_gained", 0)) > 1:
		text += "   ·   LEVEL UP ×%d: level %d" % [int(r.levels_gained), main.profile.level()]
	elif r.get("level_up", false):
		text += "   ·   LEVEL UP: level %d" % main.profile.level()
	if r.get("note", "") != "":
		text += "\n" + String(r.note)
	xp_label.text = text
	_show_level(main.profile.xp)
	_show_weapons(r.get("weapons", []))
	_show_unlocks(r)
	_show_challenges(r)
	if r.get("promoted", false):
		promotion_label.text = "PROMOTED TO %s" % String(r.rank_after.name).to_upper()
		Sfx.ui(self, "notify_promotion")
	_show_rank(main.profile.xp)


func _outcome(r: Dictionary) -> String:
	return String(r.get("result", "loss"))


## The player's level and the way to the next one (Phase 19).
func _show_level(total_xp: int) -> void:
	var lp := Progression.level_progress(total_xp)
	if int(lp.next_level_xp) < 0:
		level_label.text = "Level %d   ·   the highest level" % int(lp.level)
	else:
		level_label.text = "Level %d   ·   %d / %d XP to level %d" % [int(lp.level), total_xp - int(lp.level_xp),
				int(lp.next_level_xp) - int(lp.level_xp), int(lp.level) + 1]
	level_bar.value = float(lp.progress)
	level_bar.visible = true


## Each weapon used: the weapon XP it earned and its mastery level (Phase 19).
func _show_weapons(results: Array) -> void:
	_clear(weapons_box)
	if results.is_empty():
		return
	var head := _label(weapons_box, 15)
	head.text = "WEAPON MASTERY"
	head.add_theme_color_override("font_color", DIM)
	for w in results:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		weapons_box.add_child(row)
		var name := String(WeaponData.WEAPONS.get(String(w.id), {}).get("name", String(w.id)))
		var lv := "Mastery %d" % int(w.level_after)
		if int(w.level_after) > int(w.level_before):
			lv = "Mastery %d → %d" % [int(w.level_before), int(w.level_after)]
		var l := _label(row, 16)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.custom_minimum_size = Vector2(380, 0)
		l.text = "%s   +%d XP   ·   %s" % [name, int(w.xp_gained), lv]
		l.add_theme_color_override("font_color", GOLD if int(w.level_after) > int(w.level_before) else INK)
		var bar := _bar(row, UI.OLIVE, 200)
		bar.value = float(w.progress.progress)


## Phase 21: what the match did for challenges: completed ones (with their rewards),
## new titles, medals and mastery finishes, the closest ones it moved on, and each
## weapon's way to its next mastery tier.
func _show_challenges(r: Dictionary) -> void:
	_clear(challenges_box)
	var done: Array = r.get("challenges", [])
	var prog: Array = r.get("progressed", [])
	if done.is_empty() and prog.is_empty() and (r.get("tiers", []) as Array).is_empty():
		return
	var head := _label(challenges_box, 15)
	head.text = "CHALLENGES   ·   %d completed   ·   %d progressed" % [done.size(), int(r.get("progressed_count", prog.size()))]
	head.add_theme_color_override("font_color", DIM)
	var shown := 0
	for c in done:
		if shown >= 8:
			_line(challenges_box, "and %d more (see Challenges)" % (done.size() - shown), 14, DIM)
			break
		var n := Challenges.notice(c)
		var l := _label(challenges_box, 15)
		l.text = "%s:  %s   ·   %s" % [String(n.title), String(n.detail), String(c.reward_text)]
		l.add_theme_color_override("font_color", GOLD)
		shown += 1
	var extras := []
	if int(r.get("challenge_weapon_xp", 0)) > 0:
		extras.append("+%d weapon XP from challenges" % int(r.challenge_weapon_xp))
	for t in r.get("new_titles", []):
		extras.append("Title: %s" % String(t))
	for m in r.get("new_medals", []):
		extras.append("Medal: %s" % String(m))
	for f in r.get("new_finishes", []):
		extras.append("%s finish: %s" % [Challenges.finish_name(String(f.finish)), Challenges.weapon_name(String(f.weapon))])
	if not extras.is_empty():
		_line(challenges_box, "   ·   ".join(extras), 15, UI.OLIVE_BRIGHT)
	for p in prog.slice(0, 4):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		challenges_box.add_child(row)
		var l := _label(row, 14)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.custom_minimum_size = Vector2(440, 0)
		var who := (Challenges.weapon_name(String(p.weapon)) + "  ") if String(p.weapon) != "" else ""
		l.text = "%s%s   %d / %d" % [who, String(p.name), int(p.value), int(p.target)]
		var bar := _bar(row, UI.OLIVE, 200)
		bar.value = float(p.value) / float(p.target)
	for t in r.get("tiers", []):
		if String(t.next) == "":
			_line(challenges_box, "%s: Master tier reached" % Challenges.weapon_name(String(t.weapon)), 14, GOLD)
			continue
		var parts := []
		for line in t.lines:
			parts.append("%s %d/%d" % [String(line.name), int(line.value), int(line.target)])
		_line(challenges_box, "%s → %s tier:  %s" % [Challenges.weapon_name(String(t.weapon)), String(t.next), "   ".join(parts)], 14, DIM)


## New weapons, attachments and sleeves (Phase 19).
func _show_unlocks(r: Dictionary) -> void:
	var parts := []
	for w in r.get("new_weapons", []):
		parts.append("%s (weapon)" % String(WeaponData.WEAPONS.get(String(w), {}).get("name", w)))
	for u in r.get("new_unlocks", []):
		if String(u).begins_with("camo_"):
			parts.append(Progression.unlock_name(String(u)))
	var by_att := {}
	for a in r.get("new_attachments", []):
		var n := String(AttachmentCatalog.get_def(String(a.id)).display_name) if AttachmentCatalog.get_def(String(a.id)) != null else String(a.id)
		if not by_att.has(n):
			by_att[n] = []
		by_att[n].append(String(WeaponData.WEAPONS.get(String(a.weapon), {}).get("name", a.weapon)).get_slice(" ", 0))
	for n in by_att:
		parts.append("%s (%s)" % [n, ", ".join(by_att[n])])
	unlocks_label.text = ("UNLOCKED   " + "   ·   ".join(parts)) if not parts.is_empty() else ""


func _bar(parent: Control, c: Color, width: int) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(width, 12)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.add_theme_stylebox_override("fill", UI.box(c, Color(0, 0, 0, 0), 0, 2, Vector2.ZERO))
	parent.add_child(bar)
	return bar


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
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _line(parent: Control, text: String, size: int, c: Color) -> void:
	var l := _label(parent, size)
	l.text = text
	l.add_theme_color_override("font_color", c)


func _button(text: String, action: Callable) -> void:
	var b := UI.button(text, action, _buttons.get_child_count() == 0, 20)  # (the first is the main action)
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons.add_child(b)


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
