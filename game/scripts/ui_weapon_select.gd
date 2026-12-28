## The weapon selection screen (Phase 18), opened from the single player page: the
## whole arsenal by category, a turning 3D preview of the weapon under the cursor, its
## description, statistics and the attachments it accepts. Choosing a weapon makes it
## the primary (or, for a pistol, the sidearm) for matches, LAN games and the training
## ground. Only the weapon being looked at is built (one model at a time), so the
## screen never loads the whole arsenal. Not the Phase 20 loadout editor: attachments
## are only listed here.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Progression := preload("res://scripts/progression.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const Unlocks := preload("res://scripts/unlocks.gd")

## "" is every weapon; then weapon_data.gd CATEGORIES.
const FILTERS := ["", "assault", "smg", "lmg", "dmr", "sniper", "shotgun", "pistol"]
const SLOT_NAMES := {"optic": "Optics", "underbarrel": "Underbarrel", "muzzle": "Muzzle",
		"magazine": "Magazines", "stock": "Stocks", "cosmetic": "Cosmetic"}

## The player chose a weapon: (primary, sidearm).
signal chosen(primary: String, sidearm: String)
signal closed

## The profile's level: a weapon whose unlock level (progression.json) is higher is
## shown locked. Phase 19 adds levels for the new weapons; today they are all open.
var player_level := 99
var weapon_config := {}  # weapon id -> its attachment configuration (for the preview)
## Phase 19: {weapon id: mastery level} and {weapon id: weapon XP} of the profile.
var mastery := {}
var weapon_xp := {}
## For tests: the mastery line and bar of the selected weapon.
var mastery_label: Label
var mastery_bar: ProgressBar

var primary := "rifle"
var sidearm := "pistol"
## For tests and the screenshots: what the screen shows.
var filter := ""
var selected := "rifle"
var filter_buttons := {}
var weapon_buttons := {}
var equip_button: Button
var preview_model: Node3D

var _list: VBoxContainer
var _name: Label
var _category: Label
var _description: Label
var _stats: GridContainer
var _attachments: Label
var _equipped: Label
var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D


func _init() -> void:
	name = "WeaponSelect"
	custom_minimum_size = Vector2(1100, 620)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := UI.label("SELECT WEAPON", UI.SIZE_HEADING, UI.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_equipped = UI.label("", UI.SIZE_SMALL + 1, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_equipped.name = "Equipped"
	head.add_child(_equipped)

	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 4)
	v.add_child(filters)
	for f in FILTERS:
		var b := Button.new()
		b.text = "All weapons" if f == "" else String(WeaponData.CATEGORIES[f])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", UI.SIZE_SMALL)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(set_filter.bind(f))
		filters.add_child(b)
		filter_buttons[f] = b

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(290, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 3)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)

	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 6)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(detail)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UI.box(Color(0.2, 0.21, 0.2, 0.95), UI.EDGE_SOFT, 1, 2, Vector2(0, 0)))
	detail.add_child(frame)
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.custom_minimum_size = Vector2(740, 230)
	frame.add_child(vpc)
	_viewport = SubViewport.new()
	_viewport.name = "Preview"
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("web") else Viewport.MSAA_4X  # (lighter in the browser)
	vpc.add_child(_viewport)
	_build_stage()
	var line := HBoxContainer.new()
	detail.add_child(line)
	_name = UI.label("", UI.SIZE_HEADING - 2, UI.INK)
	_name.name = "WeaponName"
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_name)
	_category = UI.label("", UI.SIZE_SMALL, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	line.add_child(_category)
	# Phase 19: the weapon's mastery (or what unlocks it).
	var mline := HBoxContainer.new()
	mline.add_theme_constant_override("separation", 12)
	detail.add_child(mline)
	mastery_label = UI.label("", UI.SIZE_SMALL + 1, UI.GOLD)
	mastery_label.name = "Mastery"
	mastery_label.custom_minimum_size = Vector2(330, 0)
	mline.add_child(mastery_label)
	mastery_bar = ProgressBar.new()
	mastery_bar.show_percentage = false
	mastery_bar.max_value = 1.0
	mastery_bar.custom_minimum_size = Vector2(240, 10)
	mastery_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mastery_bar.add_theme_stylebox_override("background", UI.box(Color(0.16, 0.17, 0.15, 1.0), Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
	mastery_bar.add_theme_stylebox_override("fill", UI.box(UI.GOLD.darkened(0.15), Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
	mline.add_child(mastery_bar)
	_description = UI.label("", UI.SIZE_SMALL + 1, UI.DIM)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.custom_minimum_size = Vector2(600, 0)
	detail.add_child(_description)
	_stats = GridContainer.new()
	_stats.name = "Stats"
	_stats.columns = 4
	_stats.add_theme_constant_override("h_separation", 12)
	_stats.add_theme_constant_override("v_separation", 3)
	detail.add_child(_stats)
	# (Phase 19: with the locked ones and their requirements the list can be long: it
	# scrolls in a fixed space, so the buttons stay on screen at 1280x720.)
	var att_scroll := ScrollContainer.new()
	att_scroll.name = "AttachmentScroll"
	att_scroll.custom_minimum_size = Vector2(600, 112)
	att_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail.add_child(att_scroll)
	_attachments = UI.label("", UI.SIZE_SMALL, UI.DIM)
	_attachments.name = "Attachments"
	_attachments.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_attachments.custom_minimum_size = Vector2(700, 0)
	_attachments.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	att_scroll.add_child(_attachments)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	actions.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(actions)
	equip_button = UI.button("EQUIP", func() -> void: equip(selected), true, 17)
	equip_button.name = "Equip"
	equip_button.custom_minimum_size = Vector2(260, 42)
	actions.add_child(equip_button)
	var done := UI.button("Done", func() -> void: closed.emit(), false, 17)
	done.custom_minimum_size = Vector2(140, 42)
	actions.add_child(done)


## Shows the screen with the current choice selected. `profile` (optional, Phase 19)
## gives each weapon's mastery.
func open(the_primary: String, the_sidearm: String, level: int, configs: Dictionary, profile = null) -> void:
	primary = the_primary
	sidearm = the_sidearm
	player_level = level
	weapon_config = configs
	mastery = profile.mastery() if profile != null else {}
	weapon_xp = {}
	if profile != null:
		for w in profile.weapons:
			weapon_xp[w] = profile.weapon_xp(String(w))
	filter = ""
	selected = primary
	_refresh()


func set_filter(f: String) -> void:
	filter = f
	if not is_shown(selected):
		var list := WeaponData.in_category(filter)
		if not list.is_empty():
			selected = list[0]
	_refresh()


func is_shown(id: String) -> bool:
	return id in WeaponData.in_category(filter)


func select(id: String) -> void:
	if not WeaponData.WEAPONS.has(id):
		return
	selected = id
	_refresh()


## Whether this profile may take weapon `id` (the original unlocks; Phase 19 adds more).
func unlocked(id: String) -> bool:
	return player_level >= Progression.unlock_level("weapon", id)


## Makes weapon `id` the primary, or the sidearm if it is one. Returns false for a
## locked or unknown weapon.
func equip(id: String) -> bool:
	if not unlocked(id):
		return false
	if id in WeaponData.SIDEARMS:
		sidearm = id
	elif id in WeaponData.PRIMARIES:
		primary = id
	else:
		return false
	chosen.emit(primary, sidearm)
	_refresh()
	return true


var _t := 0.0


func _process(delta: float) -> void:
	if _pivot != null and is_visible_in_tree():
		# A slow sway around the three-quarter view (a full turn would show it end-on).
		_t += delta
		_pivot.rotation.y = sin(_t * 0.45) * 0.45


func _refresh() -> void:
	for f in filter_buttons:
		(filter_buttons[f] as Button).button_pressed = f == filter
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	weapon_buttons.clear()
	for id in WeaponData.in_category(filter):
		var w: Dictionary = WeaponData.WEAPONS[id]
		var b := Button.new()
		b.name = "W_" + id
		b.toggle_mode = true
		b.button_pressed = id == selected
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 34)
		# (Plain text: the game's font has no bullet glyph in the browser.)
		var mark := ""
		if id == primary:
			mark = "  ·  PRIMARY"
		elif id == sidearm:
			mark = "  ·  SIDEARM"
		b.text = "%s%s" % [String(w.name), mark]
		if not unlocked(id):
			b.text = "%s   LOCKED  (Lv %d)" % [String(w.name), Progression.unlock_level("weapon", id)]
			b.add_theme_color_override("font_color", UI.FAINT)
		elif int(mastery.get(id, 1)) > 1:
			b.text += "   M%d" % int(mastery.get(id, 1))
		b.tooltip_text = String(WeaponData.CATEGORIES.get(String(w.get("category", "")), ""))
		b.pressed.connect(select.bind(id))
		_list.add_child(b)
		weapon_buttons[id] = b
	_show_details(selected)
	_equipped.text = "PRIMARY  %s   ·   SIDEARM  %s" % [String(WeaponData.WEAPONS[primary].name).to_upper(),
			String(WeaponData.WEAPONS[sidearm].name).to_upper()]


func _show_details(id: String) -> void:
	var w: Dictionary = WeaponData.WEAPONS[id]
	_name.text = String(w.name).to_upper()
	_category.text = String(WeaponData.CATEGORIES.get(String(w.get("category", "")), "")).to_upper()
	_description.text = String(w.get("description", ""))
	if not unlocked(id):
		var entry := Progression.unlock_entry("weapon", id)
		mastery_label.text = "LOCKED   ·   unlocks at level %d   ·   you are level %d" % [int(entry.get("level", 1)), player_level]
		mastery_label.add_theme_color_override("font_color", UI.WARN)
		mastery_bar.visible = false
	else:
		var wxp := int(weapon_xp.get(id, 0))
		var wp := Progression.weapon_level_progress(wxp)
		mastery_label.add_theme_color_override("font_color", UI.GOLD)
		if int(wp.next_level_xp) < 0:
			mastery_label.text = "MASTERY %d   ·   mastered" % int(wp.level)
		else:
			mastery_label.text = "MASTERY %d   ·   %d / %d XP to %d" % [int(wp.level), wxp - int(wp.level_xp),
					int(wp.next_level_xp) - int(wp.level_xp), int(wp.level) + 1]
		mastery_bar.value = float(wp.progress)
		mastery_bar.visible = true
	for c in _stats.get_children():
		_stats.remove_child(c)
		c.queue_free()
	for row in stat_rows(id):
		var l := UI.label(("%s  %s" % [row[0], row[2]]).strip_edges(), UI.SIZE_SMALL, UI.DIM)
		l.custom_minimum_size = Vector2(130, 0)
		_stats.add_child(l)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = float(row[1])
		bar.custom_minimum_size = Vector2(200, 10)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UI.box(Color(0.16, 0.17, 0.15, 1.0), Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
		bar.add_theme_stylebox_override("fill", UI.box(UI.OLIVE, Color(0, 0, 0, 0), 0, 1, Vector2.ZERO))
		_stats.add_child(bar)
	_attachments.text = "COMPATIBLE ATTACHMENTS\n" + "\n".join(attachment_lines(id))
	if not unlocked(id):
		equip_button.text = "UNLOCKS AT LEVEL %d" % Progression.unlock_level("weapon", id)
		equip_button.disabled = true
	elif id == primary or id == sidearm:
		equip_button.text = "EQUIPPED"
		equip_button.disabled = true
	else:
		equip_button.text = "EQUIP AS SIDEARM" if id in WeaponData.SIDEARMS else "EQUIP AS PRIMARY"
		equip_button.disabled = false
	_show_model(id)


## The attachments weapon `id` takes, by slot: unlocked ones by name, locked ones with
## what unlocks them (Phase 19). Compatibility comes first: a slot lists only what fits.
func attachment_lines(id: String) -> Array:
	var lines := []
	var lv := player_level
	for cat in AttachmentCatalog.categories(id):
		var have := []
		var locked := []
		for a in AttachmentCatalog.choices(id, cat):
			var n := String(AttachmentCatalog.get_def(a).display_name)
			if Unlocks.attachment_unlocked(a, id, lv, mastery):
				have.append(n)
			else:
				locked.append("%s (%s)" % [n, Unlocks.describe(a, id)])
		if have.is_empty() and locked.is_empty():
			continue
		var line := "%s: %s" % [SLOT_NAMES.get(cat, cat), ", ".join(have) if not have.is_empty() else "none yet"]
		if not locked.is_empty():
			line += "   ·   LOCKED: " + ", ".join(locked)
		lines.append(line)
	return lines if not lines.is_empty() else ["None: this weapon takes no attachments."]


## The statistics shown for weapon `id`: [label, 0..1 bar, text]. Bars compare the
## arsenal (the longest-range, fastest, hardest-hitting... at 1).
static func stat_rows(id: String) -> Array:
	var w: Dictionary = WeaponData.WEAPONS[id]
	var shot := float(w.damage) * int(w.get("pellets", 1))
	return [
		["Damage", clampf(shot / 120.0, 0.05, 1.0), "%d" % int(shot)],
		["Fire rate", clampf(float(w.fire_rate) / 16.5, 0.05, 1.0), "%d rpm" % int(float(w.fire_rate) * 60.0)],
		["Range", clampf(float(w.falloff_end) / 220.0, 0.05, 1.0), "%d m" % int(w.falloff_end)],
		["Accuracy", clampf(1.0 - float(w.spread_aim) / 1.0, 0.05, 1.0), ""],
		["Control", clampf(1.0 - float(w.recoil_pitch) / 7.0, 0.05, 1.0), ""],
		["Mobility", clampf((float(w.get("move_mult", 1.0)) - 0.8) / 0.3, 0.05, 1.0), ""],
		["Magazine", clampf(float(w.magazine) / 100.0, 0.05, 1.0), "%d" % int(w.magazine)],
		["Reload", clampf(1.0 - (float(w.reload_time) - 1.4) / 4.4, 0.05, 1.0), "%.1f s" % float(w.reload_time)],
	]


# --- The 3D preview ---------------------------------------------------------------------

func _build_stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.64)
	env.environment.ambient_light_energy = 1.1
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_viewport.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-38), deg_to_rad(65), 0)   # from the camera's side, above
	key.light_energy = 1.6
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(deg_to_rad(-15), deg_to_rad(-120), 0)  # a rim from behind
	rim.light_energy = 0.8
	_viewport.add_child(rim)
	_camera = Camera3D.new()
	_camera.fov = 28.0
	_viewport.add_child(_camera)
	_pivot = Node3D.new()
	_pivot.rotation.y = -0.5
	_viewport.add_child(_pivot)


func _show_model(id: String) -> void:
	if preview_model != null and String(preview_model.get_meta("weapon_id", "")) == id:
		return
	if preview_model != null:
		preview_model.queue_free()
		preview_model = null
	preview_model = WeaponVisuals.build(id, 1, weapon_config.get(id, {}))
	preview_model.set_meta("weapon_id", id)
	var box := WeaponVisuals.bounds(id, 1)
	preview_model.position = -box.get_center()
	_pivot.add_child(preview_model)
	# Frame the weapon from its right side, a little above and behind: its length
	# fills about four fifths of the view (the camera's angle is vertical; the view is
	# about three times wider than tall).
	var length := maxf(box.size.z, box.size.y * 3.4)
	var dir := Vector3(1.0, 0.22, 0.38).normalized()
	_camera.position = dir * length * 1.2
	_camera.look_at(Vector3.ZERO)
