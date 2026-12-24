## Development-only attachment test panel (Phase 16). Not the loadout menu (Phase 20).
## Opens with F8 on the training ground when the game runs as a debug build or with
## `-- --iron-line-dev` (main.gd). Pick a weapon and a category, see what fits,
## equip, unequip (back to the default) or reset; the preview and the weapon in hand
## show the result, and the choice is saved to the profile.
extends CanvasLayer

const UI := preload("res://scripts/ui_theme.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")

signal closed

var main
var weapon_pick: OptionButton
var category_pick: OptionButton
var list: ItemList
var equipped_label: Label
var status_label: Label
var _weapons: Array = []
var _choices: Array = []
var _preview_world: Node3D
var _preview_gun: Node3D
var _preview_holder: Node3D


## Whether the panel may be used: a debug build, or the --iron-line-dev flag.
static func enabled() -> bool:
	return OS.is_debug_build() or "--iron-line-dev" in OS.get_cmdline_user_args()


func setup(main_node) -> void:
	main = main_node
	layer = 20
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()  # (a CanvasLayer doesn't pass the window's theme down)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var panel := UI.panel(Vector2(14, 12))
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -420
	panel.offset_right = -16
	panel.offset_top = 16
	panel.anchor_bottom = 1.0
	panel.offset_bottom = -16
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(UI.label("ATTACHMENT TEST PANEL", UI.SIZE_HEADING))
	box.add_child(UI.label("Development only: not the loadout menu. F8 or Esc closes it.", UI.SIZE_SMALL, UI.WARN))

	weapon_pick = OptionButton.new()
	for id in WeaponData.WEAPONS:
		_weapons.append(id)
		weapon_pick.add_item(String(WeaponData.WEAPONS[id].name))
	weapon_pick.item_selected.connect(func(_i: int) -> void: _weapon_changed())
	box.add_child(UI.label("Weapon", UI.SIZE_SMALL, UI.DIM))
	box.add_child(weapon_pick)

	category_pick = OptionButton.new()
	category_pick.item_selected.connect(func(_i: int) -> void: _refresh_list())
	box.add_child(UI.label("Category", UI.SIZE_SMALL, UI.DIM))
	box.add_child(category_pick)

	list = ItemList.new()
	list.custom_minimum_size = Vector2(0, 104)
	list.item_activated.connect(func(_i: int) -> void: _equip_selected())
	box.add_child(UI.label("Compatible attachments", UI.SIZE_SMALL, UI.DIM))
	box.add_child(list)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(UI.button("Equip", _equip_selected, true, UI.SIZE_BODY))
	row.add_child(UI.button("Unequip", _unequip_category, false, UI.SIZE_BODY))
	row.add_child(UI.button("Reset weapon", _reset_weapon, false, UI.SIZE_BODY))
	box.add_child(row)

	var view := SubViewportContainer.new()
	view.custom_minimum_size = Vector2(388, 110)
	view.stretch = true
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = false
	view.add_child(vp)
	box.add_child(view)
	_build_preview_stage(vp)

	equipped_label = UI.label("", UI.SIZE_SMALL, UI.INK)
	equipped_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(equipped_label)
	status_label = UI.label("", UI.SIZE_SMALL, UI.DIM)
	box.add_child(status_label)
	_select_weapon_in_hand()


func manager():
	return main.player.attachments


## Weapon shown: the one in hand if it's in the list.
func _select_weapon_in_hand() -> void:
	var held: String = main.player.arsenal.weapon_id()
	var at := _weapons.find(held)
	weapon_pick.select(maxi(at, 0))
	_weapon_changed()


func weapon_id() -> String:
	return String(_weapons[weapon_pick.selected])


func _weapon_changed() -> void:
	category_pick.clear()
	for c in AttachmentDef.CATEGORIES:
		if AttachmentCatalog.choices(weapon_id(), c).size() > 0:
			category_pick.add_item(c.capitalize())
			category_pick.set_item_metadata(category_pick.item_count - 1, c)
	# Hold that weapon (the range carries all six), so the view shows it.
	var slot: int = main.player.arsenal.slot_index(weapon_id())
	if slot >= 0 and main.player.arsenal.current != slot:
		main.player.arsenal.equip(slot)
	_refresh_list()


func category() -> String:
	if category_pick.item_count == 0:
		return ""
	return String(category_pick.get_item_metadata(category_pick.selected))


func _refresh_list() -> void:
	list.clear()
	_choices = AttachmentCatalog.choices(weapon_id(), category()) if category() != "" else []
	var worn: String = manager().equipped(weapon_id(), category()) if category() != "" else ""
	for id in _choices:
		var d = AttachmentCatalog.get_def(id)
		var text := "%s  (%s)" % [d.display_name, id]
		if id == AttachmentCatalog.default_id(weapon_id(), category()):
			text += "  [default]"
		if id == worn:
			text += "  ✓"
		list.add_item(text)
		list.set_item_tooltip(list.item_count - 1, d.description)
	_refresh_info()


func _refresh_info() -> void:
	var cfg: Dictionary = manager().config(weapon_id())
	var lines := []
	for c in AttachmentCatalog.categories(weapon_id()):
		lines.append("%s %s%s" % [c, manager().equipped(weapon_id(), c), "" if cfg.has(c) else "*"])
	equipped_label.text = "Equipped on %s (* default): %s" % [weapon_id(), ",  ".join(lines) if not lines.is_empty() else "no attachment slots"]
	_update_preview()


func _equip_selected() -> void:
	var sel := list.get_selected_items()
	if sel.is_empty():
		status_label.text = "Pick an attachment first."
		return
	var id := String(_choices[sel[0]])
	var ok: bool = manager().equip(weapon_id(), id)
	status_label.text = ("Equipped %s." % id) if ok else ("Refused: %s doesn't fit the %s." % [id, weapon_id()])
	_save()
	_refresh_list()


func _unequip_category() -> void:
	manager().unequip(weapon_id(), category())
	status_label.text = "%s back to default." % category()
	_save()
	_refresh_list()


func _reset_weapon() -> void:
	manager().reset(weapon_id())
	status_label.text = "%s reset." % weapon_id()
	_save()
	_refresh_list()


func _save() -> void:
	main.profile.attachments = manager().to_dict()
	main.profile.save()


# --- Preview ------------------------------------------------------------------------

func _build_preview_stage(vp: SubViewport) -> void:
	_preview_world = Node3D.new()
	vp.add_child(_preview_world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.21, 0.2)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.56, 0.58)
	env.environment.ambient_light_energy = 0.6
	_preview_world.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-40), deg_to_rad(-35), 0)
	key.light_energy = 1.3
	_preview_world.add_child(key)
	var cam := Camera3D.new()
	cam.fov = 30.0
	_preview_world.add_child(cam)
	cam.look_at_from_position(Vector3(1.9, 0.35, -0.2), Vector3(0, 0, -0.2))
	cam.current = true
	_preview_holder = Node3D.new()
	_preview_world.add_child(_preview_holder)


func _update_preview() -> void:
	if _preview_holder == null:
		return
	if _preview_gun == null or String(_preview_gun.get_meta("weapon_id", "")) != weapon_id():
		if _preview_gun != null:
			_preview_gun.queue_free()
		_preview_gun = WeaponVisuals.build(weapon_id(), 1, manager().config(weapon_id()))
		_preview_holder.add_child(_preview_gun)
	else:
		WeaponVisuals.apply(_preview_gun, manager().config(weapon_id()))
	# Frame the gun: centre it and fit its length.
	var box := WeaponVisuals.bounds(weapon_id(), 1)
	var s := 1.0 / maxf(box.size.z, 0.2)
	_preview_holder.scale = Vector3.ONE * s
	_preview_holder.position = -box.get_center() * s + Vector3(0, 0, -0.2)
