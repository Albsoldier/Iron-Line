## Loadout and weapon customization checks (Phase 20), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/loadout_test.gd
## - The model: starter classes, create, edit, duplicate, rename, delete, reset, the
##   custom limit, the active loadout; weapons, attachments and finishes checked for
##   slot, compatibility, unlocks and one per slot; what a match gets (usable).
## - Saves: save and load, version 4 to 5 migration (and older), corrupted data.
## - Finishes: clean, keyed, applied as shared materials, unlocked by mastery/level.
## - The game: the menus (Loadouts page, customization screen, selectors), a match
##   with a custom loadout, respawning, another match, restarting; bots unchanged.
## - LAN: the host checks a loadout change in the lobby; finishes travel.
## Uses its own settings and profile files, never the player's.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const ProfileStore := preload("res://scripts/profile_store.gd")
const Loadouts := preload("res://scripts/loadouts.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponFinishes := preload("res://scripts/weapons/weapon_finishes.gd")
const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const Unlocks := preload("res://scripts/unlocks.gd")
const Progression := preload("res://scripts/progression.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const Dev := preload("res://scripts/dev/progression_dev.gd")
const Skirmish := preload("res://scripts/skirmish.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_loadout_settings.cfg"
	_clear(Settings.file)
	Profile.file = "user://test_loadout_profile.json"
	_clear(Profile.file)
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _clear(path: String) -> void:
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))
	for v in ["v3", "v4"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path.get_basename() + ".%s.json" % v))


func _run() -> void:
	_model()
	_edits()
	_finishes()
	_saves()
	_corrupted()
	_lan_rules()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _menus()
	await _customize_screen()
	await _match()
	main.queue_free()
	await process_frame
	_clear(Settings.file)
	_clear(Profile.file)
	print("")
	if _failed:
		print("LOADOUT TEST FAILED")
		quit(1)
	else:
		print("loadout test passed: %d checks" % _count)
		quit(0)


# --- The model -----------------------------------------------------------------------------

func _model() -> void:
	var d := Loadouts.defaults()
	_check(d.items.size() == 6 and String(d.active) == "assault", "six starter classes; Assault active")
	var level1 := true
	for l in d.items:
		level1 = level1 and Unlocks.weapon_unlocked(String(l.primary), 1) and Unlocks.weapon_unlocked(String(l.secondary), 1)
	_check(level1, "every starter class uses level-1 weapons")
	var l: Dictionary = d.items[0]
	for k in ["id", "name", "kind", "primary", "secondary", "primary_config", "secondary_config", "grenade", "tactical"]:
		if not l.has(k):
			_fail("a loadout lacks %s" % k)
	_check(l.grenade == "frag" and l.tactical == "" and Loadouts.GRENADES == ["frag"] and Loadouts.TACTICAL == [""],
			"equipment is only what exists: the frag grenade; no tactical equipment")
	var ids := {}
	for i in Loadouts.MAX_CUSTOM:
		var r := Loadouts.create(d, "")
		ids[String(r.get("id", ""))] = true
	_check(Loadouts.custom_count(d) == 10 and ids.size() == 10 and not ids.has(""), "ten custom loadouts, each with its own id")
	_check(Loadouts.create(d, "eleventh").has("error") and Loadouts.custom_count(d) == 10, "an eleventh is refused")


func _edits() -> void:
	var p = Profile.new()
	p.loadouts = Loadouts.defaults()
	var d: Dictionary = p.loadouts
	var made := Loadouts.create(d, "  Night\u0007 Raid  ", "close_quarters")
	var id := String(made.id)
	var l := Loadouts.find(d, id)
	_check(l.kind == "custom" and l.name == "Night Raid" and l.primary == "smg", "create: from a class, a clean name, its weapons")
	_check(Loadouts.rename(d, id, "x".repeat(60)) == "" and String(l.name).length() == Loadouts.NAME_MAX, "rename: kept to %d characters" % Loadouts.NAME_MAX)
	_check(Loadouts.rename(d, id, "   ") == "" and String(l.name).length() == Loadouts.NAME_MAX, "an empty name keeps the old one")
	var dup := Loadouts.duplicate_loadout(d, id)
	_check(dup.has("id") and String(Loadouts.find(d, dup.id).name).ends_with("copy") and String(dup.id) != id, "duplicate: a copy with its own id")
	# Weapons: slot and unlock.
	_check(Loadouts.set_weapon(d, id, "primary", "pistol_viper", 1) != "", "a sidearm can't go in the primary slot")
	_check(Loadouts.set_weapon(d, id, "primary", "lmg_anvil", 1).begins_with("Locked") and l.primary == "smg", "a locked weapon is refused (MG-60 at level 15)")
	_check(Loadouts.set_weapon(d, id, "primary", "lmg_anvil", 15) == "" and l.primary == "lmg_anvil", "and accepted once unlocked")
	# Attachments: fit, unlock, one per slot.
	var m := {"lmg_anvil": 1}
	_check(Loadouts.set_attachment(d, id, "primary", "vertical_grip", 15, {"lmg_anvil": 20}).begins_with("That doesn't fit"), "an incompatible attachment is refused (grip on the MG-60)")
	_check(Loadouts.set_attachment(d, id, "primary", "holo", 15, m).begins_with("Locked"), "a locked attachment is refused (holographic at mastery 1)")
	m.lmg_anvil = 5
	_check(Loadouts.set_attachment(d, id, "primary", "holo", 15, m) == "" and l.primary_config.optic == "holo", "an unlocked, fitting one is fitted")
	m.lmg_anvil = 2
	_check(Loadouts.set_attachment(d, id, "primary", "red_dot", 15, m) == "" and l.primary_config.optic == "red_dot" and l.primary_config.size() == 1,
			"one per slot: the red dot replaces the holographic sight")
	_check(Loadouts.set_attachment(d, id, "primary", "nonexistent", 50, {"lmg_anvil": 20}) != "", "an unknown attachment is refused")
	_check(Loadouts.clear_attachment(d, id, "primary", "optic") == "" and not l.primary_config.has("optic"), "taking a part off shows the factory one")
	# Finishes.
	_check(Loadouts.set_finish(d, id, "primary", "woodland", 15, {"lmg_anvil": 9}).begins_with("Locked"), "a locked finish is refused (woodland at mastery 10)")
	_check(Loadouts.set_finish(d, id, "primary", "woodland", 15, {"lmg_anvil": 10}) == "" and l.primary_config.finish == "woodland", "and fitted once unlocked")
	_check(Loadouts.set_finish(d, id, "primary", "urban", 24, {"lmg_anvil": 20}).begins_with("Locked") and Loadouts.set_finish(d, id, "primary", "urban", 25, {}) == "",
			"a level finish: urban at player level 25")
	_check(Loadouts.set_finish(d, id, "primary", "chrome", 50, {}) != "", "an unknown finish is refused")
	# Switching the weapon starts from factory parts.
	Loadouts.set_weapon(d, id, "primary", "smg", 15)
	_check(l.primary == "smg" and l.primary_config.is_empty(), "changing the weapon starts from factory parts and finish")
	# Active, delete, reset.
	_check(Loadouts.set_active(d, id) == "" and Loadouts.active(d).id == id, "set active")
	_check(Loadouts.delete(d, "assault") != "" and not Loadouts.find(d, "assault").is_empty(), "a starter class can't be deleted")
	_check(Loadouts.delete(d, id) == "" and Loadouts.find(d, id).is_empty() and String(d.active) == "assault", "deleting the active loadout makes Assault active")
	var a := Loadouts.find(d, "assault")
	Loadouts.set_weapon(d, "assault", "primary", "smg", 1)
	Loadouts.set_finish(d, "assault", "primary", "black", 1, {})
	Loadouts.rename(d, "assault", "Mine")
	_check(Loadouts.reset(d, "assault") == "" and a.primary == "rifle" and a.primary_config.is_empty() and a.name == "Assault",
			"reset: a starter class back to its setup")
	var c2 := Loadouts.find(d, String(dup.id))
	Loadouts.set_finish(d, String(dup.id), "primary", "black", 1, {})
	var w2 := String(c2.primary)
	_check(Loadouts.reset(d, String(dup.id)) == "" and c2.primary == w2 and c2.primary_config.is_empty(), "reset: a custom loadout keeps its weapons, loses parts and finishes")
	# Usable: what a match gets now.
	var u := Loadouts.usable({"primary": "ar_battle", "secondary": "pistol_magnum", "primary_config": {"optic": "holo", "finish": "gunmetal"},
			"secondary_config": {"optic": "reflex_mini"}}, 1, {})
	_check(u.primary == "rifle" and u.secondary == "pistol" and u.primary_config.is_empty() and "ar_battle" in u.locked,
			"usable: weapons locked now become the starters, with factory parts")
	var u2 := Loadouts.usable({"primary": "rifle", "secondary": "pistol", "primary_config": {"optic": "holo", "finish": "gunmetal", "muzzle": "compensator"},
			"secondary_config": {}}, 1, {"rifle": 5})
	_check(u2.primary_config == {"optic": "holo"} and "gunmetal" in u2.locked, "and locked parts and finishes are left out (%s)" % str(u2.primary_config))


func _finishes() -> void:
	_check(WeaponFinishes.ids().size() >= 6 and WeaponFinishes.ids()[0] == "default"
			and ["black", "tan", "olive", "woodland"].all(func(f: String) -> bool: return WeaponFinishes.has(f)),
			"finishes: factory, black, tan, olive, woodland and more")
	var c := AttachmentCatalog.clean("rifle", {"optic": "holo", "finish": "tan"})
	_check(c.config == {"optic": "holo", "finish": "tan"} and int(c.rejected) == 0, "a finish travels in the configuration")
	_check(AttachmentCatalog.clean("rifle", {"finish": "default"}).config.is_empty() and int(AttachmentCatalog.clean("rifle", {"finish": "laser"}).rejected) == 1,
			"the default finish needs no entry; an unknown one is dropped")
	_check(AttachmentCatalog.key({"optic": "holo", "finish": "tan"}) == "optic=holo,finish=tan" and AttachmentCatalog.parts_key({"optic": "holo", "finish": "tan"}) == "optic=holo",
			"its key includes the finish; the geometry key doesn't")
	var a := WeaponVisuals.build("shotgun", 1, {"finish": "olive"})
	var b := WeaponVisuals.build("shotgun", 1, {"finish": "olive"})
	var mats := {}
	var same := true
	for pair in [[a, b]]:
		var ma: Array = pair[0].find_children("*", "MeshInstance3D", true, false)
		var mb: Array = pair[1].find_children("*", "MeshInstance3D", true, false)
		for i in ma.size():
			if (ma[i] as MeshInstance3D).mesh != (mb[i] as MeshInstance3D).mesh:
				same = false
			for s in (ma[i] as MeshInstance3D).mesh.get_surface_count():
				var m = (ma[i] as MeshInstance3D).get_surface_override_material(s)
				if m != null:
					mats[m] = true
				if m != (mb[i] as MeshInstance3D).get_surface_override_material(s):
					same = false
	_check(same and String(a.get_meta("finish")) == "olive", "two weapons in one finish share their meshes and materials")
	_check(mats.has(WeaponMaterials.get_material("paint_olive")) and not mats.has(WeaponMaterials.get_material("fde")), "olive paints the furniture")
	WeaponVisuals.apply(a, {})
	var back := false
	for mi in a.find_children("*", "MeshInstance3D", true, false):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			if (mi as MeshInstance3D).get_surface_override_material(s) == WeaponMaterials.get_material("fde"):
				back = true
	_check(back and String(a.get_meta("finish")) == "default", "taking the finish off restores the factory materials")
	a.free()
	b.free()
	var tp := WeaponVisuals.build("rifle", 0, {"finish": "woodland"})
	_check(String(tp.get_meta("finish")) == "woodland", "third person wears finishes too")
	tp.free()
	_check(Unlocks.finish_unlocked("black", "rifle", 1, {}) and not Unlocks.finish_unlocked("tan", "rifle", 1, {"rifle": 2})
			and Unlocks.finish_unlocked("tan", "rifle", 1, {"rifle": 3}) and Unlocks.finish_unlocked("gunmetal", "rifle", 1, {"rifle": 20}),
			"finish unlocks follow mastery (tan 3 ... gunmetal 20)")
	_check(Unlocks.filter_config("rifle", {"finish": "tan"}, 1, {}).config.is_empty() and Unlocks.filter_config("rifle", {"finish": "tan"}, 1, {"rifle": 3}).config == {"finish": "tan"},
			"a locked finish is filtered before use")


# --- Saves ---------------------------------------------------------------------------------

func _saves() -> void:
	_clear(Profile.file)
	var p = Profile.load_profile()
	_check(p.loadouts.items.size() == 6, "a new profile has the starter classes")
	var r := Loadouts.create(p.loadouts, "Saved one", "sniper")
	Loadouts.set_finish(p.loadouts, String(r.id), "secondary", "black", 1, {})
	Loadouts.set_active(p.loadouts, String(r.id))
	_check(p.save(), "saves")
	var q = Profile.load_profile()
	var l := Loadouts.active(q.loadouts)
	_check(l.id == r.id and l.name == "Saved one" and l.primary == "sniper" and l.secondary_config == {"finish": "black"},
			"and loads back: the active loadout, its weapons and finish")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Profile.file))
	_check(int(data.version) >= 5 and data.loadouts.items.size() == 7, "the file (version %d) has the loadouts" % int(data.version))
	# A version 4 profile (Phase 19): one loadout from the chosen weapons and attachments.
	_clear(Profile.file)
	Settings.match_settings = {"primary": "dmr_ranger", "sidearm": "pistol"}
	var v4 := JSON.stringify({"version": 4, "profile_id": "0123456789abcdef0123456789abcdef", "name": "Ada", "xp": 9000,
			"stats": {"matches": 12, "kills": 80}, "progress": {"best_rank": 2, "schema": 1},
			"attachments": {"dmr_ranger": {"optic": "scope_3x"}, "rifle": {"optic": "holo"}},
			"weapons": {"dmr_ranger": {"xp": 2000, "kills": 20, "matches": 4, "best_level": 4}},
			"processed": ["m1", "m2"], "recent": [{"match_id": "m2", "xp": 900}]})
	_write(Profile.file, v4)
	var m = Profile.load_profile()
	var ml := Loadouts.active(m.loadouts)
	_check(m.source == "migrated" and ml.name == "My loadout" and ml.primary == "dmr_ranger" and ml.primary_config == {"optic": "scope_3x"},
			"a version 4 profile gets 'My loadout' from its chosen weapons and their attachments, active")
	_check(m.loadouts.items.size() == 7 and m.xp == 9000 and m.weapon_xp("dmr_ranger") == 2000 and m.has_match("m1") and m.matches == 12
			and m.attachments.rifle == {"optic": "holo"}, "XP, mastery, history, statistics and the old attachments are kept")
	_check(FileAccess.get_file_as_string(Profile.file.get_basename() + ".v4.json") == v4, "the original is kept as .v4.json")
	_check(m.save() and Profile.load_profile().source != "migrated", "converted once")
	Settings.match_settings = {}
	_clear(Profile.file)


func _corrupted() -> void:
	_clear(Profile.file)
	_write(Profile.file, JSON.stringify({"version": 5, "xp": 3000, "name": "Bo", "loadouts": "garbage"}))
	var p = Profile.load_profile()
	_check(p.xp == 3000 and p.loadouts.items.size() == 6 and p.notice.contains("loadouts"), "unreadable loadouts: the starter classes, the rest kept, the player told")
	var junk := {"active": "c-nothere", "items": [
		{"id": "assault", "name": 5, "primary": "bazooka", "secondary": "rifle", "primary_config": {"optic": "scope_8x", "finish": "chrome", "magazine": "holo"}},
		{"id": "c-aaaa", "name": "One", "primary": "smg", "secondary": "pistol_viper", "grenade": "nuke", "tactical": "drone", "primary_config": "x"},
		{"id": "c-aaaa", "name": "Twin"}, {"id": "evil", "name": "Bad id"}, 7, "text"]}
	for i in 12:
		junk.items.append({"id": "c-x%d" % i, "name": "N%d" % i, "primary": "rifle", "secondary": "pistol"})
	var s := Loadouts.sanitize(junk)
	var a := Loadouts.find(s, "assault")
	_check(a.primary == "rifle" and a.secondary == "pistol" and a.primary_config.is_empty() and a.name == "Assault",
			"unknown weapons, misplaced weapons, unfitting parts and unknown finishes fall back safely")
	var one := Loadouts.find(s, "c-aaaa")
	_check(one.grenade == "frag" and one.tactical == "" and one.primary_config.is_empty() and one.secondary == "pistol_viper",
			"unknown equipment is replaced; good parts kept")
	_check(Loadouts.find(s, "evil").is_empty() and s.items.filter(func(l: Dictionary) -> bool: return l.id == "c-aaaa").size() == 1
			and Loadouts.custom_count(s) == Loadouts.MAX_CUSTOM and String(s.active) == "assault", "bad ids, duplicates and extras dropped; the active one exists")
	_clear(Profile.file)


func _lan_rules() -> void:
	var low := LanLobby.allowed_loadout("rifle", "pistol", {"rifle": {"optic": "holo", "finish": "woodland"}}, {"level": 5, "mastery": {"rifle": 3}})
	_check(low.attachments == {} and low.refused == 2, "the host refuses parts and finishes the stated mastery doesn't unlock (%s)" % str(low.attachments))
	var ok := LanLobby.allowed_loadout("rifle", "pistol", {"rifle": {"optic": "holo", "finish": "woodland"}}, {"level": 5, "mastery": {"rifle": 10}})
	_check(ok.attachments == {"rifle": {"optic": "holo", "finish": "woodland"}} and ok.refused == 0, "and accepts what it unlocks")
	_check(LanLobby.PROTOCOL >= 8, "the LAN protocol is bumped (finishes, loadout changes)")


# --- In the game ---------------------------------------------------------------------------

func _menus() -> void:
	var p = main.profile
	Dev.set_level(p, 20)
	Dev.set_mastery(p, "smg", 12)
	Dev.set_mastery(p, "pistol_magnum", 6)
	var hud = main.hud
	hud.show_state("start")
	await _frames(2)
	var nav: Button = hud._menu.find_child("LoadoutsButton", true, false)
	_check(nav != null and nav.visible, "the main menu has a Loadouts entry")
	nav.pressed.emit()
	await _frames(2)
	var page = hud.loadouts_page
	_check(hud.menu_page == "loadouts" and page.is_visible_in_tree() and page.item_buttons.size() == 6, "it opens the Loadouts page with the six classes")
	page.action_buttons.new.pressed.emit()
	await _frames(1)
	var id: String = page.selected
	_check(id.begins_with("c-") and page.item_buttons.size() == 7 and Profile.load_profile().loadouts.items.size() == 7, "New creates a custom loadout, saved at once")
	page.rename_to("Sweeper")
	_check(String(Loadouts.find(p.loadouts, id).name) == "Sweeper", "Rename")
	page.action_buttons.duplicate.pressed.emit()
	await _frames(1)
	_check(page.item_buttons.size() == 8 and page.selected != id, "Duplicate")
	page.delete_selected()
	_check(page.item_buttons.size() == 7, "Delete")
	page.select(id)
	page.action_buttons.activate.pressed.emit()
	await _frames(1)
	_check(String(p.loadouts.active) == id and main.match_settings.primary == Loadouts.find(p.loadouts, id).primary, "Set active: the menu's weapons follow")
	page.select("assault")
	_check((page.action_buttons.delete as Button).disabled, "Delete is off for starter classes")
	var pick: OptionButton = hud._menu.find_child("LoadoutPick", true, false)
	_check(pick != null and pick.item_count == 7, "the single player page has a loadout selector")


func _customize_screen() -> void:
	var p = main.profile
	var hud = main.hud
	var id := String(p.loadouts.active)
	hud.open_customize(id)
	await _frames(3)
	var cz = hud.customize
	_check(cz.visible and main.get_viewport().disable_3d, "the customization screen opens; the game world isn't drawn behind it")
	_check(cz.preview_model != null and cz.preview_model.get_parent() != null and String(cz.preview_model.get_meta("weapon_id")) == "rifle",
			"its preview shows the loadout's weapon, in its own world (%s)" % cz.preview_model.get_viewport().name)
	cz.set_tab("weapon")
	_check(cz.choice_buttons.has("lmg_anvil") and cz.choice_buttons.has("sniper_breaker")
			and String(cz.choice_buttons.sniper_breaker.get_meta("state")) == "locked", "the weapon list shows locked weapons (HX-50 at 33)")
	_check(cz.choose("sniper_breaker") != "" and cz.weapon() == "rifle", "a locked weapon can't be chosen")
	var first = cz.preview_model
	_check(cz.choose("smg") == "" and cz.weapon() == "smg", "choosing the K5")
	await _frames(2)
	_check(not is_instance_valid(first) or first.is_queued_for_deletion(), "the previous preview model is freed: one at a time")
	cz.set_tab("optic")
	_check(String(cz.choice_buttons.get("scope_8x").get_meta("state")) == "unfit" and cz.choose("scope_8x") != "", "an attachment that doesn't fit is shown and refused")
	_check(String(cz.choice_buttons.get("scope_3x").get_meta("state")) in ["unfit", "locked"], "locked or unfitting ones are marked")
	_check(cz.choose("red_dot") == "" and String(cz.config().optic) == "red_dot" and String(cz.choice_buttons.red_dot.get_meta("state")) == "equipped",
			"an unlocked one is equipped, and marked")
	_check(String(cz.preview_model.get_meta("attachment_key")).contains("optic=red_dot"), "the preview wears it")
	_check(cz.choose("holo") == "" and not cz.config().has("optic") and String(cz.choice_buttons.holo.get_meta("state")) == "equipped",
			"choosing the factory part (the K5's holographic) leaves no entry")
	cz.choose("red_dot")
	cz.set_tab("finish")
	_check(cz.choose("woodland") == "" and String(cz.preview_model.get_meta("finish")) == "woodland", "a finish is applied to the preview")
	_check(String(cz.choice_buttons.gunmetal.get_meta("state")) == "locked", "finishes not yet unlocked are marked")
	cz._show_stats("smg", "holo")
	_check(String(cz._compare.text).begins_with("No change"), "attachments show no statistic change (they don't change gameplay)")
	cz.set_tab("weapon")
	cz._show_stats("smg", "smg_wasp")
	_check(String(cz._compare.text).contains("PD-9 Wasp"), "hovering another weapon compares their statistics")
	cz.turn(80, 20)
	cz.set_zoom(0.1)
	_check(is_equal_approx(cz.zoom, cz.ZOOM_MIN) and not is_equal_approx(cz.yaw, -0.6), "the preview turns and zooms, within limits")
	cz.reset_view()
	_check(is_equal_approx(cz.zoom, 1.0) and is_equal_approx(cz.yaw, -0.6), "Reset view")
	# Switching weapons again and again: one model at a time, nothing left behind.
	cz.set_tab("weapon")
	await _frames(2)
	var orphans_before := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes_before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in 30:
		cz.choose("shotgun" if i % 2 == 0 else "smg")
	await _frames(3)
	var orphans_after := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_check(cz._pivot.get_child_count() == 1 and orphans_after <= orphans_before and absi(nodes_after - nodes_before) < 40,
			"30 weapon changes: one preview model, no orphans, no node growth (nodes %d -> %d, orphans %d -> %d)" % [nodes_before, nodes_after, orphans_before, orphans_after])
	cz.choose("smg")
	cz.set_tab("optic")
	cz.choose("red_dot")
	cz.set_tab("finish")
	cz.choose("woodland")
	cz.set_slot("secondary")
	cz.set_tab("weapon")
	_check(cz.choose("pistol_magnum") == "" and cz.weapon() == "pistol_magnum", "the secondary slot: the R-44")
	_check(String(Loadouts.find(Profile.load_profile().loadouts, id).primary_config.get("finish", "")) == "woodland", "every change is saved")
	cz.close()
	await _frames(2)
	_check(not cz.visible and not main.get_viewport().disable_3d and cz.preview_model == null and hud.menu_page == "loadouts",
			"closing frees the preview and draws the world again")


func _match() -> void:
	var p = main.profile
	var id := String(p.loadouts.active)
	var hud = main.hud
	hud.show_menu_page("single")
	await _frames(2)
	_check(hud._menu_settings.primary == "smg" and hud._menu_settings.sidearm == "pistol_magnum", "the menu takes the active loadout's weapons")
	var chosen: Dictionary = hud._menu_settings.duplicate()
	chosen.mode = "tdm"
	chosen.allies = 1
	chosen.enemies = 1
	chosen.score_limit = 50
	main.play_match(chosen)  # (as START MATCH does)
	await _frames(10)
	var w = main.player.weapon
	_check(w.weapon_ids() == ["smg", "pistol_magnum"], "the match gives the loadout's weapons (%s)" % str(w.weapon_ids()))
	_check(main.player.attachments.config("smg") == {"optic": "red_dot", "finish": "woodland"}, "with its attachments and finish")
	var model: Node3D = w._models[w._model_ids.find("smg")]
	_check(String(model.get_meta("finish")) == "woodland" and String(model.get_meta("attachment_key")).contains("optic=red_dot"), "the first-person model shows them")
	_check(main.skirmish.bots.all(func(b) -> bool: return b.weapon_id in Skirmish.BOT_WEAPONS and not b.attachments.config(b.weapon_id).has("finish")),
			"bots keep their default loadouts")
	main.authority.apply_damage(main.player, 1000, "body", main.player.global_position + Vector3.FORWARD, null)
	await _frames(3)
	main.player.respawn()
	await _frames(5)
	_check(w.weapon_ids() == ["smg", "pistol_magnum"] and main.player.attachments.config("smg").get("finish") == "woodland", "after dying and respawning: the same loadout")
	main.back_to_menu()
	await _frames(3)
	main.play_match(chosen)
	await _frames(10)
	_check(main.player.weapon.weapon_ids() == ["smg", "pistol_magnum"] and main.player.attachments.config("smg").get("finish") == "woodland",
			"another match: the same loadout")
	main.back_to_menu()
	await _frames(3)
	# Restarting the game: a new main reads the saved profile.
	var again = Profile.load_profile()
	_check(String(again.loadouts.active) == id and again.usable_loadout().primary == "smg"
			and Loadouts.config_of(Loadouts.active(again.loadouts), "primary") == {"optic": "red_dot", "finish": "woodland"},
			"after restarting: the active loadout and everything in it are still there")
	# Locked since (a lower level): the match gets the starters, the loadout is kept.
	p.xp = 0
	p.weapons = {}
	main.apply_active_loadout()
	main.play_match(hud._menu_settings.duplicate())
	await _frames(10)
	_check(main.player.weapon.weapon_ids() == ["smg", "pistol"] and main.player.attachments.config("smg").is_empty(),
			"content no longer unlocked isn't used: the R-44 becomes the P9, parts and finish the factory ones")
	_check(Loadouts.find(p.loadouts, id).secondary == "pistol_magnum", "and the loadout itself is kept")
	main.back_to_menu()
	await _frames(3)


# --- Helpers -------------------------------------------------------------------------------

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	_count += 1
	if ok:
		print("  ok   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
