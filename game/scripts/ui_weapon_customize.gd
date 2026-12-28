## The weapon customization screen (Phase 20), opened from the Loadouts page for one
## loadout. Primary and secondary tabs; the weapon in a large 3D preview of its own
## (a SubViewport with its own world: drag to turn, wheel to zoom, Reset view); its
## slots, each with every attachment of that category: equipped, available, locked
## (with what unlocks it) or not fitting this weapon; finishes; the weapon's statistics
## from weapon_data.gd, with the difference a hovered choice would make; mastery and
## level. Every change goes through loadouts.gd (compatible, unlocked, one per slot)
## and is saved at once. While it is open the game world behind isn't drawn.
extends Control

const UI := preload("res://scripts/ui_theme.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const Progression := preload("res://scripts/progression.gd")
const WeaponSelect := preload("res://scripts/ui_weapon_select.gd")

const SLOT_NAMES := {"optic": "Optic", "underbarrel": "Underbarrel", "muzzle": "Muzzle",
		"magazine": "Magazine", "stock": "Stock", "cosmetic": "Cosmetic", "finish": "Finish", "weapon": "Weapon"}
const ZOOM_MIN := 0.45
const ZOOM_MAX := 1.8

signal closed

var main
var loadout_id := ""
var slot := "primary"
## The tab shown: "weapon", an attachment category, or "finish".
var tab := "weapon"
## For tests: the rows of the current tab by id, the preview model, the message.
var choice_buttons := {}
var preview_model: Node3D
var message := ""
var tab_buttons := {}
var zoom := 1.0
var yaw := -0.6
var pitch := 0.12

var _title: Label
var _sub: Label
var _slot_buttons := {}
var _tabs: HFlowContainer
var _choices: VBoxContainer
var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _weapon_name: Label
var _mastery: Label
var _mastery_bar: ProgressBar
var _info: Label
var _stats: GridContainer
var _compare: Label
var _note: Label
var _dragging := false
var _length := 1.0


func _init() -> void:
	name = "WeaponCustomize"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.06, 0.055, 1.0)   # opaque: the game world isn't drawn behind
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)
	# Header: the loadout, the slot tabs, the player's level.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var htext := VBoxContainer.new()
	htext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(htext)
	_title = UI.label("", UI.SIZE_HEADING, UI.INK)
	_title.name = "Title"
	htext.add_child(_title)
	_sub = UI.label("", UI.SIZE_SMALL, UI.OLIVE_BRIGHT)
	htext.add_child(_sub)
	for s in Loadouts.SLOTS:
		var b := Button.new()
		b.text = s.to_upper()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(130, 38)
		b.pressed.connect(set_slot.bind(s))
		head.add_child(b)
		_slot_buttons[s] = b
	var done := UI.button("Done", close, true, 16)
	done.custom_minimum_size = Vector2(130, 40)
	head.add_child(done)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	# Left: the tabs and the choices.
	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", UI.box(UI.BG, UI.EDGE_SOFT, 1, 2, Vector2(12, 10)))
	# (Sized for the 1280x720 layout the UI scales from: 1080p and 1440p scale it up.)
	left.custom_minimum_size = Vector2(340, 0)
	left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	body.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	left.add_child(lv)
	_tabs = HFlowContainer.new()   # (wraps: a weapon can offer up to eight tabs)
	_tabs.add_theme_constant_override("h_separation", 4)
	_tabs.add_theme_constant_override("v_separation", 4)
	lv.add_child(_tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(scroll)
	_choices = VBoxContainer.new()
	_choices.name = "Choices"
	_choices.add_theme_constant_override("separation", 3)
	_choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_choices)
	# Centre: the preview.
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 6)
	body.add_child(mid)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UI.box(Color(0.16, 0.17, 0.16, 1.0), UI.EDGE_SOFT, 1, 2, Vector2.ZERO))
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(frame)
	var vpc := SubViewportContainer.new()
	vpc.name = "PreviewView"
	vpc.stretch = true
	vpc.custom_minimum_size = Vector2(420, 300)
	vpc.mouse_filter = Control.MOUSE_FILTER_STOP
	vpc.gui_input.connect(_on_preview_input)
	frame.add_child(vpc)
	_viewport = SubViewport.new()
	_viewport.name = "Preview"
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("web") else Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vpc.add_child(_viewport)
	_build_stage()
	var vbar := HBoxContainer.new()
	vbar.add_theme_constant_override("separation", 8)
	mid.add_child(vbar)
	vbar.add_child(UI.label("Drag to turn   ·   Mouse wheel to zoom", UI.SIZE_SMALL, UI.FAINT))
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbar.add_child(fill)
	vbar.add_child(UI.button("-", func() -> void: set_zoom(zoom * 1.15), false, 15))
	vbar.add_child(UI.button("+", func() -> void: set_zoom(zoom / 1.15), false, 15))
	vbar.add_child(UI.button("Reset view", reset_view, false, 15))
	_note = UI.label("", UI.SIZE_SMALL + 1, UI.WARN)
	_note.name = "Note"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mid.add_child(_note)
	# Right: the weapon, its mastery, its statistics.
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", UI.box(UI.BG, UI.EDGE_SOFT, 1, 2, Vector2(14, 12)))
	right.custom_minimum_size = Vector2(330, 0)
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	body.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	_weapon_name = UI.label("", UI.SIZE_HEADING - 4, UI.INK)
	_weapon_name.name = "WeaponName"
	rv.add_child(_weapon_name)
	_mastery = UI.label("", UI.SIZE_SMALL + 1, UI.GOLD)
	_mastery.name = "Mastery"
	rv.add_child(_mastery)
	_mastery_bar = ProgressBar.new()
	_mastery_bar.show_percentage = false
	_mastery_bar.max_value = 1.0
	_mastery_bar.custom_minimum_size = Vector2(300, 8)
	_mastery_bar.add_theme_stylebox_override("background", UI.box(Color(0.16, 0.17, 0.15, 1.0), Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
	_mastery_bar.add_theme_stylebox_override("fill", UI.box(UI.GOLD.darkened(0.15), Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
	rv.add_child(_mastery_bar)
	_info = UI.label("", UI.SIZE_SMALL, UI.DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(300, 0)
	rv.add_child(_info)
	rv.add_child(UI.section("Statistics"))
	_stats = GridContainer.new()
	_stats.name = "Stats"
	_stats.columns = 3
	_stats.add_theme_constant_override("h_separation", 8)
	_stats.add_theme_constant_override("v_separation", 3)
	rv.add_child(_stats)
	_compare = UI.label("", UI.SIZE_SMALL, UI.DIM)
	_compare.name = "Compare"
	_compare.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_compare.custom_minimum_size = Vector2(300, 0)
	rv.add_child(_compare)
	rv.add_child(UI.section("Equipment"))
	rv.add_child(UI.label("Grenade: %s x%d\nTactical: none in the game yet" % [String(WeaponData.GRENADE.name), int(WeaponData.GRENADE.count)],
			UI.SIZE_SMALL, UI.DIM))


# --- Opening and closing -------------------------------------------------------------------

func open(the_main, id: String, the_slot := "primary") -> void:
	main = the_main
	loadout_id = id
	slot = the_slot
	tab = "weapon"
	message = ""
	visible = true
	# Nothing of the game world behind this screen needs drawing.
	get_viewport().disable_3d = true
	_rebuild_model()
	refresh()


func close() -> void:
	visible = false
	if is_inside_tree():
		get_viewport().disable_3d = false
	_free_model()
	closed.emit()


func _loadout() -> Dictionary:
	return Loadouts.find(main.profile.loadouts, loadout_id)


func weapon() -> String:
	return Loadouts.weapon_of(_loadout(), slot)


func config() -> Dictionary:
	return Loadouts.config_of(_loadout(), slot)


func set_slot(s: String) -> void:
	slot = s
	tab = "weapon"
	message = ""
	_rebuild_model()
	refresh()


func set_tab(t: String) -> void:
	tab = t
	refresh()


# --- The list of choices -------------------------------------------------------------------

func refresh() -> void:
	var l := _loadout()
	var w := weapon()
	var p = main.profile
	_title.text = "CUSTOMIZE   ·   %s" % String(l.name).to_upper()
	_sub.text = "PLAYER LEVEL %d   ·   %s" % [p.level(), String(p.rank().name).to_upper()]
	for s in _slot_buttons:
		(_slot_buttons[s] as Button).button_pressed = s == slot
	# Tabs: the weapon, each slot it offers, the finish.
	for c in _tabs.get_children():
		_tabs.remove_child(c)
		c.queue_free()
	tab_buttons.clear()
	var tabs := ["weapon"] + AttachmentCatalog.categories(w) + ["finish"]
	if tab not in tabs:
		tab = "weapon"
	for t in tabs:
		var b := Button.new()
		b.text = SLOT_NAMES.get(t, t)
		b.toggle_mode = true
		b.button_pressed = t == tab
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", UI.SIZE_SMALL)
		b.pressed.connect(set_tab.bind(t))
		_tabs.add_child(b)
		tab_buttons[t] = b
	for c in _choices.get_children():
		_choices.remove_child(c)
		c.queue_free()
	choice_buttons.clear()
	for row in choices():
		_add_choice(row)
	_show_weapon(w)
	_show_stats(w, "")
	_note.text = message


## The rows of the current tab: [{id, label, state ("equipped", "available", "locked",
## "unfit"), reason}]. Every attachment of the category is listed, fitting or not.
func choices() -> Array:
	var w := weapon()
	var p = main.profile
	var lv: int = p.level()
	var mastery: Dictionary = p.mastery()
	var out := []
	if tab == "weapon":
		var list: Array = WeaponData.PRIMARIES if slot == "primary" else WeaponData.SIDEARMS
		for id in list:
			var ok := Unlocks.weapon_unlocked(id, lv)
			out.append({"id": id, "label": String(WeaponData.WEAPONS[id].name) + ("   M%d" % p.weapon_level(id) if ok and p.weapon_level(id) > 1 else ""),
					"state": "equipped" if id == w else ("available" if ok else "locked"),
					"reason": "" if ok else "Unlocks at level %d" % Unlocks.weapon_level(id)})
	elif tab == "finish":
		var cur := WeaponFinishes.of(config())
		for id in WeaponFinishes.ids():
			var ok := Unlocks.finish_unlocked(id, w, lv, mastery, p.earned())
			out.append({"id": id, "label": WeaponFinishes.display_name(id), "state": "equipped" if id == cur else ("available" if ok else "locked"),
					"reason": "" if ok else Unlocks.describe_finish(id)})
	else:
		var cur := String(config().get(tab, AttachmentCatalog.default_id(w, tab)))
		var def_id := AttachmentCatalog.default_id(w, tab)
		if def_id == "":
			out.append({"id": "", "label": "None", "state": "equipped" if cur == "" else "available", "reason": ""})
		var ids: Array = AttachmentCatalog.choices(w, tab)
		for a in AttachmentCatalog.all_ids():
			var d = AttachmentCatalog.get_def(a)
			if d.category == tab and a not in ids:
				ids.append(a)
		for a in ids:
			var d = AttachmentCatalog.get_def(a)
			var fits := AttachmentCatalog.compatible(w, a)
			var ok: bool = fits and Unlocks.attachment_unlocked(a, w, lv, mastery)
			var state := "equipped" if a == cur else ("available" if ok else ("locked" if fits else "unfit"))
			var reason := ""
			if not fits:
				reason = "Doesn't fit the %s" % String(WeaponData.WEAPONS[w].name)
			elif not ok:
				reason = Unlocks.describe(a, w)
			out.append({"id": a, "label": String(d.display_name) + ("   (factory)" if a == def_id else ""), "state": state, "reason": reason})
	return out


func _add_choice(row: Dictionary) -> void:
	var b := Button.new()
	b.name = "C_" + (String(row.id) if String(row.id) != "" else "none")
	b.toggle_mode = true
	b.button_pressed = row.state == "equipped"
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(310, 32)
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var text := String(row.label)
	match String(row.state):
		"equipped":
			text = "EQUIPPED   " + text
		"locked":
			text += "   LOCKED · " + String(row.reason)
			b.add_theme_color_override("font_color", UI.FAINT)
		"unfit":
			text += "   · " + String(row.reason)
			b.add_theme_color_override("font_color", UI.FAINT)
	b.text = text
	b.tooltip_text = text  # (the whole line, if it is trimmed)
	b.set_meta("state", row.state)
	b.pressed.connect(choose.bind(String(row.id)))
	b.mouse_entered.connect(func() -> void: _show_stats(weapon(), String(row.id)))
	b.mouse_exited.connect(func() -> void: _show_stats(weapon(), ""))
	_choices.add_child(b)
	choice_buttons[String(row.id)] = b


## Picks `id` in the current tab. Refused (with the reason shown) if it is locked or
## doesn't fit. Returns "" when done.
func choose(id: String) -> String:
	var data: Dictionary = main.profile.loadouts
	var p = main.profile
	var why := ""
	var old_weapon := weapon()
	if tab == "weapon":
		why = Loadouts.set_weapon(data, loadout_id, slot, id, p.level())
	elif tab == "finish":
		why = Loadouts.set_finish(data, loadout_id, slot, id, p.level(), p.mastery(), p.earned())
	elif id == "":
		why = Loadouts.clear_attachment(data, loadout_id, slot, tab)
	else:
		why = Loadouts.set_attachment(data, loadout_id, slot, id, p.level(), p.mastery())
	message = why
	if why == "":
		p.save()
		main.apply_active_loadout()
		if weapon() != old_weapon:
			_rebuild_model()
		elif preview_model != null:
			WeaponVisuals.apply(preview_model, config())
	refresh()
	return why


# --- Weapon information and statistics -----------------------------------------------------

func _show_weapon(w: String) -> void:
	var d: Dictionary = WeaponData.WEAPONS[w]
	var p = main.profile
	_weapon_name.text = String(d.name).to_upper()
	var wxp: int = p.weapon_xp(w)
	var wp := Progression.weapon_level_progress(wxp)
	_mastery.text = ("MASTERY %d   ·   mastered" % int(wp.level)) if int(wp.next_level_xp) < 0 else \
			"MASTERY %d   ·   %d / %d XP to %d" % [int(wp.level), wxp - int(wp.level_xp), int(wp.next_level_xp) - int(wp.level_xp), int(wp.level) + 1]
	_mastery_bar.value = float(wp.progress)
	_info.text = "%s\n%s   ·   %s" % [String(d.get("description", "")), String(WeaponData.CATEGORIES.get(String(d.get("category", "")), "")),
			WeaponFinishes.display_name(WeaponFinishes.of(config())) + " finish"]


## The weapon's statistics (WeaponSelect.stat_rows: from weapon_data.gd), and with
## `hover` a choice under the mouse: another weapon shows the difference; attachments
## and finishes change no statistic (they are visual in Iron Line), and it says so.
func _show_stats(w: String, hover: String) -> void:
	for c in _stats.get_children():
		_stats.remove_child(c)
		c.queue_free()
	var compare_to := hover if tab == "weapon" and hover != "" and hover != w and WeaponData.WEAPONS.has(hover) else ""
	var mine := WeaponSelect.stat_rows(w)
	var theirs := WeaponSelect.stat_rows(compare_to) if compare_to != "" else []
	for i in mine.size():
		var row: Array = mine[i]
		var l := UI.label(("%s  %s" % [row[0], row[2]]).strip_edges(), UI.SIZE_SMALL, UI.DIM)
		l.custom_minimum_size = Vector2(110, 0)
		_stats.add_child(l)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = float(row[1])
		bar.custom_minimum_size = Vector2(130, 9)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UI.box(Color(0.16, 0.17, 0.15, 1.0), Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
		bar.add_theme_stylebox_override("fill", UI.box(UI.OLIVE, Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
		_stats.add_child(bar)
		var delta := UI.label("", UI.SIZE_SMALL, UI.DIM)
		delta.custom_minimum_size = Vector2(54, 0)
		if not theirs.is_empty():
			var dv := float(theirs[i][1]) - float(row[1])
			if absf(dv) >= 0.005:
				delta.text = "%+d%%" % int(round(dv * 100.0))
				delta.add_theme_color_override("font_color", UI.ALLY if dv > 0 else UI.ENEMY)
			else:
				delta.text = "="
		_stats.add_child(delta)
	if compare_to != "":
		_compare.text = "Compared with %s (bars relative to the arsenal)." % String(WeaponData.WEAPONS[compare_to].name)
	elif hover != "" and tab != "weapon":
		_compare.text = "No change: attachments and finishes are visual in Iron Line; the statistics stay the same."
	else:
		_compare.text = "Hover a weapon to compare. Attachments and finishes don't change statistics."


# --- The preview ---------------------------------------------------------------------------

func _build_stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.16, 0.17, 0.16)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.64)
	env.environment.ambient_light_energy = 1.1
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_viewport.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-38), deg_to_rad(65), 0)
	key.light_energy = 1.6
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(deg_to_rad(-15), deg_to_rad(-120), 0)
	rim.light_energy = 0.8
	_viewport.add_child(rim)
	_camera = Camera3D.new()
	_camera.fov = 30.0
	_viewport.add_child(_camera)
	_pivot = Node3D.new()
	_viewport.add_child(_pivot)


func _free_model() -> void:
	if preview_model != null and is_instance_valid(preview_model):
		preview_model.queue_free()
	preview_model = null


## One model at a time: the weapon in the current slot, wearing the loadout's
## configuration. The previous one is freed.
func _rebuild_model() -> void:
	_free_model()
	if main == null:
		return
	var w := weapon()
	preview_model = WeaponVisuals.build(w, 1, config())
	var box := WeaponVisuals.bounds(w, 1)
	preview_model.position = -box.get_center()
	_pivot.add_child(preview_model)
	_length = maxf(box.size.z, box.size.y * 3.4)
	_place_camera()


func _place_camera() -> void:
	_pivot.rotation = Vector3(pitch, yaw, 0)
	_camera.position = Vector3(0, 0, _length * 1.25 * zoom)
	_camera.look_at(Vector3.ZERO)


func set_zoom(z: float) -> void:
	zoom = clampf(z, ZOOM_MIN, ZOOM_MAX)
	_place_camera()


func reset_view() -> void:
	zoom = 1.0
	yaw = -0.6
	pitch = 0.12
	_place_camera()


func turn(dx: float, dy: float) -> void:
	yaw += dx * 0.01
	pitch = clampf(pitch + dy * 0.01, -1.2, 1.2)
	_place_camera()


func _on_preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom(zoom / 1.1)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom(zoom * 1.1)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		turn(mm.relative.x, mm.relative.y)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()
