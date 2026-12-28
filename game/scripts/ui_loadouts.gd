## The Loadouts page (Phase 20), from the main menu: every loadout, the selected one's
## equipment, and what can be done with it: set active, customize, create, duplicate,
## rename, delete (custom only), reset. Changes are saved at once (profile.save) and
## the active loadout becomes the menu's weapons (main.gd apply_active_loadout). The
## customization screen (ui_weapon_customize.gd) opens from here.
extends PanelContainer

const UI := preload("res://scripts/ui_theme.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const Unlocks := preload("res://scripts/unlocks.gd")

signal customize(loadout_id: String)
signal closed

var main
## For tests: the loadout shown, the list's buttons by id, the last message.
var selected := ""
var item_buttons := {}
var message := ""
var action_buttons := {}

var _list: VBoxContainer
var _count: Label
var _active: Label
var _title: Label
var _kind: Label
var _details: VBoxContainer
var _note: Label
var _edit_row: HBoxContainer
var _name_edit: LineEdit
var _confirm_row: HBoxContainer
var _confirm_label: Label
var _confirm_action := Callable()


func _init() -> void:
	name = "Loadouts"
	custom_minimum_size = Vector2(1100, 620)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := UI.label("LOADOUTS", UI.SIZE_HEADING, UI.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_active = UI.label("", UI.SIZE_SMALL + 1, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_active.name = "ActiveLoadout"
	head.add_child(_active)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 3)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_count = UI.label("", UI.SIZE_SMALL, UI.DIM)
	left.add_child(_count)
	var make := HBoxContainer.new()
	make.add_theme_constant_override("separation", 6)
	left.add_child(make)
	_action(make, "new", "New", _on_new)
	_action(make, "duplicate", "Duplicate", _on_duplicate)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	body.add_child(right)
	var tline := HBoxContainer.new()
	right.add_child(tline)
	_title = UI.label("", UI.SIZE_HEADING - 2, UI.INK)
	_title.name = "LoadoutName"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tline.add_child(_title)
	_kind = UI.label("", UI.SIZE_SMALL, UI.OLIVE_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	tline.add_child(_kind)
	_edit_row = HBoxContainer.new()
	_edit_row.add_theme_constant_override("separation", 6)
	_edit_row.visible = false
	right.add_child(_edit_row)
	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.max_length = Loadouts.NAME_MAX
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_rename())
	_edit_row.add_child(_name_edit)
	_edit_row.add_child(UI.button("Save name", _commit_rename, true, 15))
	_edit_row.add_child(UI.button("Cancel", func() -> void: _edit_row.visible = false, false, 15))
	_details = VBoxContainer.new()
	_details.name = "Details"
	_details.add_theme_constant_override("separation", 6)
	_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_details)
	_note = UI.label("", UI.SIZE_SMALL + 1, UI.WARN)
	_note.name = "Note"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(640, 0)
	right.add_child(_note)
	_confirm_row = HBoxContainer.new()
	_confirm_row.add_theme_constant_override("separation", 8)
	_confirm_row.visible = false
	right.add_child(_confirm_row)
	_confirm_label = UI.label("", UI.SIZE_BODY, UI.WARN)
	_confirm_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm_row.add_child(_confirm_label)
	_confirm_row.add_child(UI.button("Confirm", func() -> void:
		_confirm_row.visible = false
		_confirm_action.call(), true, 15))
	_confirm_row.add_child(UI.button("Cancel", func() -> void: _confirm_row.visible = false, false, 15))
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 8)
	right.add_child(acts)
	_action(acts, "activate", "SET ACTIVE", _on_activate, true)
	_action(acts, "customize", "CUSTOMIZE", func() -> void: customize.emit(selected), true)
	_action(acts, "rename", "Rename", _on_rename)
	_action(acts, "reset", "Reset", _on_reset)
	_action(acts, "delete", "Delete", _on_delete)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bottom)
	var back := UI.button("Done", func() -> void: closed.emit(), false, 17)
	back.custom_minimum_size = Vector2(140, 42)
	bottom.add_child(back)


func _action(parent: Control, key: String, text: String, cb: Callable, primary := false) -> void:
	var b := UI.button(text, cb, primary, 15)
	b.name = "Action_" + key
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	action_buttons[key] = b


func _data() -> Dictionary:
	return main.profile.loadouts


## Shows the page with loadout `id` (the active one if "").
func open(the_main, id := "") -> void:
	main = the_main
	main.profile.active_loadout()  # (makes sure the profile has its loadouts)
	selected = id if id != "" and not Loadouts.find(_data(), id).is_empty() else String(_data().active)
	message = ""
	_edit_row.visible = false
	_confirm_row.visible = false
	refresh()


func select(id: String) -> void:
	if Loadouts.find(_data(), id).is_empty():
		return
	selected = id
	_edit_row.visible = false
	_confirm_row.visible = false
	message = ""
	refresh()


func refresh() -> void:
	var data := _data()
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	item_buttons.clear()
	for l in data.items:
		var b := Button.new()
		b.name = "L_" + String(l.id)
		b.toggle_mode = true
		b.button_pressed = String(l.id) == selected
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 36)
		var tag := "CLASS" if l.kind == "default" else "CUSTOM"
		b.text = "%s   ·   %s%s" % [String(l.name), tag, "   ·   ACTIVE" if String(l.id) == String(data.active) else ""]
		b.pressed.connect(select.bind(String(l.id)))
		_list.add_child(b)
		item_buttons[String(l.id)] = b
	_count.text = "Custom loadouts: %d / %d" % [Loadouts.custom_count(data), Loadouts.MAX_CUSTOM]
	_active.text = "ACTIVE  %s" % String(Loadouts.active(data).name).to_upper()
	var l := Loadouts.find(data, selected)
	_title.text = String(l.name).to_upper()
	_kind.text = "STARTER CLASS" if l.kind == "default" else "CUSTOM LOADOUT"
	_show_details(l)
	(action_buttons.delete as Button).disabled = l.kind != "custom"
	(action_buttons.activate as Button).disabled = String(l.id) == String(data.active)
	(action_buttons.new as Button).disabled = Loadouts.custom_count(data) >= Loadouts.MAX_CUSTOM
	(action_buttons.duplicate as Button).disabled = Loadouts.custom_count(data) >= Loadouts.MAX_CUSTOM


func _show_details(l: Dictionary) -> void:
	for c in _details.get_children():
		_details.remove_child(c)
		c.queue_free()
	var u := Loadouts.usable(l, main.profile.level(), main.profile.mastery(), main.profile.earned())
	for slot in Loadouts.SLOTS:
		var w := Loadouts.weapon_of(l, slot)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 1)
		_details.add_child(box)
		box.add_child(UI.section("Primary" if slot == "primary" else "Secondary"))
		var line := HBoxContainer.new()
		box.add_child(line)
		var n := UI.label(String(WeaponData.WEAPONS[w].name), UI.SIZE_BODY + 2, UI.INK)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(n)
		line.add_child(UI.label("Mastery %d" % main.profile.weapon_level(w), UI.SIZE_SMALL, UI.GOLD))
		box.add_child(UI.label(parts_text(w, Loadouts.config_of(l, slot)), UI.SIZE_SMALL, UI.DIM))
	var eq := UI.section("Equipment")
	_details.add_child(eq)
	_details.add_child(UI.label("Grenade: %s x%d   ·   Tactical: none (no tactical equipment in the game yet)" % [
			String(WeaponData.GRENADE.name), int(WeaponData.GRENADE.count)], UI.SIZE_SMALL, UI.DIM))
	var notes := []
	if not (u.locked as Array).is_empty():
		notes.append("Locked now, replaced in matches until unlocked: %s." % ", ".join((u.locked as Array).map(func(x: String) -> String: return _name_of(x))))
	if message != "":
		notes.append(message)
	_note.text = "\n".join(notes)


## "Holographic Sight, Suppressor · Tan finish" (or "Factory parts").
static func parts_text(weapon_id: String, config: Dictionary) -> String:
	var parts := []
	for cat in AttachmentDef.CATEGORIES:
		if config.has(cat):
			var d = AttachmentCatalog.get_def(String(config[cat]))
			parts.append(String(d.display_name) if d != null else String(config[cat]))
	var text := ", ".join(parts) if not parts.is_empty() else "Factory parts"
	return text + "   ·   %s finish" % WeaponFinishes.display_name(WeaponFinishes.of(config))


static func _name_of(id: String) -> String:
	if WeaponData.WEAPONS.has(id):
		return String(WeaponData.WEAPONS[id].name)
	var d = AttachmentCatalog.get_def(id)
	if d != null:
		return String(d.display_name)
	return WeaponFinishes.display_name(id) + " finish" if WeaponFinishes.has(id) else id


# --- Actions -------------------------------------------------------------------------------

func _changed(why: String) -> void:
	message = why
	if why == "":
		main.profile.save()
		main.apply_active_loadout()
	refresh()


func _on_activate() -> void:
	message = main.select_loadout(selected)
	refresh()


func _on_new() -> void:
	var r := Loadouts.create(_data(), "")
	if r.has("id"):
		selected = String(r.id)
	_changed(String(r.get("error", "")))


func _on_duplicate() -> void:
	var r := Loadouts.duplicate_loadout(_data(), selected)
	if r.has("id"):
		selected = String(r.id)
	_changed(String(r.get("error", "")))


func _on_rename() -> void:
	_name_edit.text = String(Loadouts.find(_data(), selected).name)
	_edit_row.visible = true
	_name_edit.grab_focus()


func _commit_rename() -> void:
	_edit_row.visible = false
	_changed(Loadouts.rename(_data(), selected, _name_edit.text))


## (Tests call these directly; the buttons ask first.)
func rename_to(text: String) -> void:
	_name_edit.text = text
	_commit_rename()


func _on_delete() -> void:
	var l := Loadouts.find(_data(), selected)
	_ask("Delete %s?" % String(l.name), func() -> void: delete_selected())


func delete_selected() -> void:
	var why := Loadouts.delete(_data(), selected)
	if why == "":
		selected = String(_data().active)
	_changed(why)


func _on_reset() -> void:
	var l := Loadouts.find(_data(), selected)
	_ask("Reset %s to %s?" % [String(l.name), "its starter setup" if l.kind == "default" else "factory parts and finishes"],
			func() -> void: reset_selected())


func reset_selected() -> void:
	_changed(Loadouts.reset(_data(), selected))


func _ask(text: String, action: Callable) -> void:
	_confirm_label.text = text
	_confirm_action = action
	_confirm_row.visible = true
