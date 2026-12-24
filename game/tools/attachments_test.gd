## Weapon attachment checks (Phase 16), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/attachments_test.gd
## - Library: every definition is complete, unique, builds on every weapon it fits
##   (first and third person); each weapon offers its declared slots; the starting set.
## - Compatibility and the manager: equip, unequip (the default comes back), replace
##   (one per slot), reset, invalid ids, wrong categories and junk refused.
## - First-person visuals: parts under their markers; only changed mounts rebuilt; old
##   parts freed; the sight and muzzle references follow the optic and muzzle device.
## - Third person: one merged mesh per configuration, shared, swapped in place.
## - In play: the player's weapons wear their configurations through weapon switches;
##   the flash follows the muzzle; the weapons' behaviour (stats, ammunition, fire
##   rate, damage) is unchanged; bots and network puppets wear valid configurations.
## - Saves: written and read back (isolated test profile); old profiles; unknown and
##   malformed entries (the default shows; unknown ids survive in the file).
## - Cleanup: repeated changes leave no nodes behind; the mesh caches stay bounded.
## - The development panel: opens on the training ground, equips, saves, closes.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const ProfileStore := preload("res://scripts/profile_store.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponDesigns := preload("res://scripts/weapons/weapon_designs.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const WeaponVisualSpec := preload("res://scripts/weapons/weapon_visual_spec.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentManager := preload("res://scripts/weapons/attachment_manager.gd")
const AttachmentPanel := preload("res://scripts/dev/attachment_panel.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const NetPuppet := preload("res://scripts/net_puppet.gd")

## Every weapon with a model (Phase 18: the expanded arsenal too).
const IDS := WeaponDesigns.IDS
## The six weapons the Phase 16 starting set was made for.
const ORIGINAL := ["rifle", "smg", "shotgun", "sniper", "pistol", "launcher"]

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_attachments_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://test_attachments_profile.json"
	_clear_profile()
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _clear_profile() -> void:
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))


func _run() -> void:
	_library()
	_manager()
	_first_person()
	_third_person()
	_saves()
	await _in_play()
	await _cleanup()
	await _panel()
	if _failed:
		print("ATTACHMENTS TEST FAILED")
		quit(1)
	else:
		print("attachments test passed: %d checks" % _count)
		quit(0)


# --- Library ------------------------------------------------------------------------

func _library() -> void:
	var ids := AttachmentCatalog.all_ids()
	_check(ids.size() >= 27, "the library has the defaults and the new variants (%d)" % ids.size())
	var incomplete := []
	var unbuildable := []
	for id in ids:
		var d: AttachmentDef = AttachmentCatalog.get_def(id)
		if d.display_name == "" or d.description == "" or d.category not in AttachmentDef.CATEGORIES \
				or d.compatible_weapons.is_empty() or d.mount_marker() not in WeaponVisualSpec.MOUNTS:
			incomplete.append(id)
		for w in d.compatible_weapons:
			if w not in IDS:
				incomplete.append("%s:%s" % [id, w])
				continue
			for detail in [1, 0]:
				var m := WeaponVisuals.build(w, detail, {d.category: id} if AttachmentCatalog.compatible(w, id) else {})
				if WeaponVisuals.triangles(w, detail, {d.category: id}) <= WeaponVisuals.triangles(w, detail, {}) and AttachmentCatalog.default_id(w, d.category) != id and AttachmentCatalog.compatible(w, id) and AttachmentCatalog.default_id(w, d.category) == "":
					unbuildable.append("%s on %s" % [id, w])
				m.free()
	_check(incomplete.is_empty(), "every definition has a name, description, category, mount and known weapons (not: %s)" % str(incomplete))
	_check(unbuildable.is_empty(), "every attachment builds on every weapon it fits, both levels of detail (not: %s)" % str(unbuildable))
	# The starting set the brief asks for (new variants, besides the defaults).
	var counts := {}
	for id in ids:
		var d: AttachmentDef = AttachmentCatalog.get_def(id)
		var is_default := ORIGINAL.any(func(w: String) -> bool: return AttachmentCatalog.default_id(w, d.category) == id)
		var cat := d.category
		counts[cat] = int(counts.get(cat, 0)) + (1 if not is_default or cat == "optic" else 0)
	_check(int(counts.get("optic", 0)) >= 3 and int(counts.get("underbarrel", 0)) >= 2 and int(counts.get("muzzle", 0)) >= 2
			and int(counts.get("magazine", 0)) >= 2 and int(counts.get("stock", 0)) >= 2 and int(counts.get("cosmetic", 0)) >= 1,
			"the starting set: 3+ optics, 2+ underbarrel, 2+ muzzle, 2+ magazine, 2+ stock, 1+ cosmetic (%s)" % str(counts))
	# Each weapon declares its slots, and offers a choice in each.
	for w in IDS:
		var cats := AttachmentCatalog.categories(w)
		# A choice: something besides the default (where there is no default, the part
		# or an empty mount).
		var empty: Array = cats.filter(func(c: String) -> bool:
			return AttachmentCatalog.choices(w, c).filter(func(a: String) -> bool: return a != AttachmentCatalog.default_id(w, c)).is_empty())
		_check(empty.is_empty(), "%s offers %s, each with a choice (not: %s)" % [w, str(cats), str(empty)])
	_check(AttachmentCatalog.categories("launcher").is_empty(), "the launcher offers no slots (not every weapon takes every slot)")
	# Saved identifiers are ids, never paths.
	_check(ids.all(func(id: String) -> bool: return not id.contains("/") and not id.contains(".") and id.length() <= AttachmentCatalog.ID_MAX),
			"ids are short stable names, not paths")


# --- Compatibility and the manager --------------------------------------------------

func _manager() -> void:
	_check(AttachmentCatalog.compatible("rifle", "holo") and AttachmentCatalog.compatible("pistol", "reflex_mini"), "compatible: a holographic sight on the AR-7, a mini reflex on the P9")
	_check(not AttachmentCatalog.compatible("pistol", "holo") and not AttachmentCatalog.compatible("sniper", "red_dot")
			and not AttachmentCatalog.compatible("launcher", "suppressor") and not AttachmentCatalog.compatible("rifle", "nonexistent"),
			"incompatible: a holographic sight on the P9, a red dot on the SR-9 (no optic slot), a suppressor on the RL-4, an unknown id")
	_check(AttachmentCatalog.compatible("sniper", "scope_8x"), "a weapon's own default always fits it, even without the slot")
	var m := AttachmentManager.new()
	var changes := []
	m.changed.connect(func(w: String) -> void: changes.append(w))
	_check(m.equipped("rifle", "optic") == "red_dot" and m.config("rifle").is_empty(), "a new manager: every weapon wears its defaults")
	_check(m.equip("rifle", "holo") and m.equipped("rifle", "optic") == "holo" and changes == ["rifle"], "equip: the AR-7's optic becomes the holographic sight (one change signal)")
	_check(m.equip("rifle", "reflex_mini") and m.config("rifle") == {"optic": "reflex_mini"}, "replace: equipping another optic replaces it (one per slot)")
	_check(m.equip("rifle", "suppressor") and m.config("rifle") == {"optic": "reflex_mini", "muzzle": "suppressor"}, "different slots don't touch each other")
	var before := m.config("rifle")
	_check(not m.equip("rifle", "scope_8x") and not m.equip("rifle", "bogus") and not m.equip("pistol", "vertical_grip") and m.config("rifle") == before and m.rejected == 3,
			"invalid ones are refused and change nothing (3 refused)")
	m.unequip("rifle", "optic")
	_check(m.equipped("rifle", "optic") == "red_dot" and m.config("rifle") == {"muzzle": "suppressor"}, "unequip: the default optic comes back")
	_check(m.equip("rifle", "red_dot") and m.config("rifle") == {"muzzle": "suppressor"}, "equipping the default is the same as unequipping")
	m.equip("pistol", "reflex_mini")
	m.reset("rifle")
	_check(m.config("rifle").is_empty() and m.config("pistol") == {"optic": "reflex_mini"}, "reset: one weapon back to defaults, the others kept")
	m.unequip("pistol", "optic")
	_check(m.equipped("pistol", "optic") == "" and m.to_dict().is_empty(), "unequipping where there is no default leaves the mount empty")
	var dropped := m.load_configs({"rifle": {"optic": "holo", "muzzle": "holo", "stock": "nope"}, "tank": {}, "smg": 5, "pistol": {"underbarrel": "tac_light"}})
	_check(m.to_dict() == {"rifle": {"optic": "holo"}, "pistol": {"underbarrel": "tac_light"}} and dropped == 4,
			"loading a configuration keeps what is valid and drops the rest (dropped %d)" % dropped)
	_check(AttachmentCatalog.clean_all({}).configs.is_empty() and AttachmentCatalog.clean_all(null).configs.is_empty()
			and AttachmentCatalog.clean_all("junk").rejected == 1 and AttachmentCatalog.clean("rifle", {"optic": "x".repeat(200)}).rejected == 1,
			"junk and oversized ids are refused safely")
	var big := {}
	for i in 100:
		big["w%d" % i] = {}
	_check(AttachmentCatalog.clean_all(big).configs.is_empty(), "an oversized message is refused whole")
	# Bots: always valid, varied, repeatable.
	var all_valid := true
	var looks := {}
	for i in 60:
		for w in IDS:
			var c := AttachmentManager.random_config(w, "Bot%d" % i)
			if AttachmentCatalog.clean(w, c).config != c:
				all_valid = false
			if w == "rifle":
				looks[AttachmentCatalog.key(c)] = true
	_check(all_valid, "bots' random configurations are always valid (360 tried)")
	_check(looks.size() >= 8, "and varied (%d different AR-7 looks in 60 bots)" % looks.size())
	_check(AttachmentManager.random_config("smg", "Viper") == AttachmentManager.random_config("smg", "Viper"), "and the same for the same name")


# --- First person -------------------------------------------------------------------

func _first_person() -> void:
	var w := WeaponVisuals.build("rifle", 1)
	var optic := w.get_node("Markers/OpticMount/Attachment")
	var mag := w.get_node("Markers/MagazineSlot/Attachment")
	var base_sight: float = w.get_meta("sight_height")
	var base_muzzle: Vector3 = w.get_meta("muzzle")
	_check(String(optic.get_meta("attachment_id")) == "red_dot" and w.get_node_or_null("Markers/UnderbarrelMount/Attachment") == null,
			"the AR-7 with defaults: the red dot on its mount, nothing under the barrel")
	_check(WeaponVisuals.apply(w, {"optic": "holo", "underbarrel": "vertical_grip", "muzzle": "suppressor"}), "a new configuration applies")
	var new_optic := w.get_node("Markers/OpticMount/Attachment")
	_check(String(new_optic.get_meta("attachment_id")) == "holo" and optic.is_queued_for_deletion(), "the optic is replaced; the old one is freed")
	_check(w.get_node("Markers/MagazineSlot/Attachment") == mag and not mag.is_queued_for_deletion(), "mounts that didn't change keep their part (not rebuilt)")
	_check(String(w.get_node("Markers/UnderbarrelMount/Attachment").get_meta("attachment_id")) == "vertical_grip", "the grip appears under the barrel")
	var sight: Dictionary = w.get_meta("sight")
	var sa: Vector3 = (w.get_node("Markers/SightAlignment") as Node3D).position
	_check(sight.optic == "holo" and sa.is_equal_approx(sight.point) and is_equal_approx(float(w.get_meta("sight_height")), sa.y) and not is_equal_approx(sa.y, base_sight),
			"the sight reference moves to the holographic sight (for aiming, and for Phase 17): %.4f -> %.4f" % [base_sight, sa.y])
	var ar: Vector3 = (w.get_node("Markers/AimReference") as Node3D).position
	_check(ar.z > sa.z and is_equal_approx(ar.z - sa.z, float(sight.eye_relief)), "the aiming reference sits the optic's eye relief behind it")
	var muzzle: Vector3 = w.get_meta("muzzle")
	_check(muzzle.z < base_muzzle.z - 0.08 and float(w.get_meta("flash_scale")) < 1.0, "the muzzle moves to the suppressor's end (%.3f -> %.3f), with a small flash" % [base_muzzle.z, muzzle.z])
	_check(not WeaponVisuals.apply(w, {"optic": "holo", "underbarrel": "vertical_grip", "muzzle": "suppressor"}), "the same configuration again changes nothing")
	WeaponVisuals.apply(w, {})
	_check(String(w.get_node("Markers/OpticMount/Attachment").get_meta("attachment_id")) == "red_dot"
			and w.get_node_or_null("Markers/UnderbarrelMount/Attachment") == null
			and is_equal_approx(float(w.get_meta("sight_height")), base_sight) and (w.get_meta("muzzle") as Vector3).is_equal_approx(base_muzzle),
			"back to defaults: the default parts, sight and muzzle return")
	w.free()
	# Iron sights: the P9's own, unless an optic is fitted.
	var p := WeaponVisuals.build("pistol", 1)
	var iron: float = p.get_meta("sight_height")
	WeaponVisuals.apply(p, {"optic": "reflex_mini"})
	var dot: float = p.get_meta("sight_height")
	_check(dot > iron and String(p.get_meta("sight").sight_type) == "red_dot", "the P9 aims through its reflex sight when fitted (%.4f > %.4f)" % [dot, iron])
	WeaponVisuals.apply(p, {})
	_check(is_equal_approx(float(p.get_meta("sight_height")), iron) and String(p.get_meta("sight").sight_type) == "iron", "and through its iron sights without")
	p.free()
	# Per-weapon placement: the skeleton stock sits differently on the K5 and the AR-7.
	var smg := WeaponVisuals.build("smg", 1, {"stock": "skeleton_stock"})
	var st := smg.get_node("Markers/StockSlot/Attachment") as Node3D
	_check(st.position.is_equal_approx(Vector3(0, -0.01, -0.05)), "per-weapon offsets place a part on its weapon (the K5's skeleton stock)")
	smg.free()


# --- Third person -------------------------------------------------------------------

func _third_person() -> void:
	var cfg := {"optic": "holo", "muzzle": "suppressor"}
	var a := WeaponVisuals.build("rifle", 0, cfg)
	var b := WeaponVisuals.build("rifle", 0, cfg)
	var c := WeaponVisuals.build("rifle", 0, {})
	var ma: Mesh = (a.get_node("Base") as MeshInstance3D).mesh
	_check(ma == (b.get_node("Base") as MeshInstance3D).mesh and ma != (c.get_node("Base") as MeshInstance3D).mesh,
			"third person: one shared mesh per configuration")
	_check(a.find_children("*", "MeshInstance3D", true, false).size() == 1 and ma.get_surface_count() <= 5,
			"one mesh, %d surfaces (draw calls), whatever it wears" % ma.get_surface_count())
	_check(ma.get_aabb().size.z > (c.get_node("Base") as MeshInstance3D).mesh.get_aabb().size.z + 0.08, "it shows the suppressor (longer)")
	WeaponVisuals.apply(c, cfg)
	_check((c.get_node("Base") as MeshInstance3D).mesh == ma, "applying a configuration swaps in the shared mesh")
	_check(WeaponVisuals.triangles("rifle", 0, cfg) < 2500, "under the third-person budget (%d triangles)" % WeaponVisuals.triangles("rifle", 0, cfg))
	for n in [a, b, c]:
		n.free()


# --- Saves --------------------------------------------------------------------------

func _saves() -> void:
	_clear_profile()
	var p = Profile.load_profile()
	_check(p.attachments.is_empty(), "a new profile: no attachments (defaults)")
	p.attachments = {"rifle": {"optic": "holo"}, "pistol": {"muzzle": "suppressor"}}
	_check(p.save(), "the profile saves")
	var q = Profile.load_profile()
	_check(q.attachments == {"rifle": {"optic": "holo"}, "pistol": {"muzzle": "suppressor"}}, "and loads its attachments back")
	var text := FileAccess.get_file_as_string(Profile.file)
	var d: Dictionary = JSON.parse_string(text)
	_check(int(d.version) == ProfileStore.VERSION and d.has("attachments") and d.has("stats") and d.has("recent"), "the file stays version %d with an added \"attachments\" key" % ProfileStore.VERSION)
	# An older profile (no attachments key) loads with defaults and keeps its progress.
	d.erase("attachments")
	d.xp = 1234
	_write(d)
	var old = Profile.load_profile()
	_check(old.attachments.is_empty() and old.xp == 1234, "an older profile without attachments: defaults, progress intact")
	# Unknown and malformed entries.
	d.attachments = {"rifle": {"optic": "future_scope", "muzzle": "suppressor", "stock": 7}, "smg": "junk", "future_gun": {"optic": "holo"}, "pistol": {"x".repeat(60): "y"}}
	_write(d)
	var odd = Profile.load_profile()
	_check(odd.attachments == {"rifle": {"optic": "future_scope", "muzzle": "suppressor"}, "future_gun": {"optic": "holo"}},
			"malformed entries are dropped on load; unknown ids are kept in the file for a newer version")
	var m := AttachmentManager.new()
	m.load_configs(odd.attachments)
	_check(m.equipped("rifle", "optic") == "red_dot" and m.equipped("rifle", "muzzle") == "suppressor",
			"an unknown attachment shows the default (the missing-asset fallback); the valid one is used")
	odd.save()
	var again: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Profile.file))
	_check(again.attachments.rifle.get("optic") == "future_scope" and int(again.xp) == 1234, "saving again keeps them, and the progress")
	_clear_profile()


func _write(d: Dictionary) -> void:
	var f := FileAccess.open(Profile.file, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()


# --- In play ------------------------------------------------------------------------

func _in_play() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.start_playing()
	paused = false
	await _frames(10)
	var p = main.player
	for id in IDS:
		p.arsenal.give(id)
	p.weapon.scripted = true
	var stats_before := {}
	for id in IDS:
		stats_before[id] = (p.arsenal.slots[p.arsenal.slot_index(id)].stats as Dictionary).duplicate(true)
	p.attachments.equip("rifle", "holo")
	p.attachments.equip("rifle", "suppressor")
	p.attachments.equip("pistol", "reflex_mini")
	await _frames(2)
	var model := func(id: String) -> Node3D:
		return p.weapon._models[p.weapon._model_ids.find(id)]
	_check(String(model.call("rifle").get_meta("attachment_key")) == "optic=holo,muzzle=suppressor"
			and String(model.call("pistol").get_meta("attachment_key")) == "optic=reflex_mini",
			"the player's first-person weapons wear their configurations (even ones not in hand)")
	# Switching weapons keeps each weapon's own look.
	for id in ["pistol", "rifle", "smg", "rifle"]:
		p.arsenal.equip(p.arsenal.slot_index(id))
		await _frames(30)
	_check(String(model.call("rifle").get_meta("attachment_key")) == "optic=holo,muzzle=suppressor" and model.call("rifle").visible
			and String(model.call("smg").get_meta("attachment_key")) == "", "after switching around, each weapon still wears its own (the AR-7 in hand)")
	_check((p.weapon._flash.position as Vector3).is_equal_approx(model.call("rifle").get_meta("muzzle")), "the muzzle flash sits at the suppressor's end")
	# Changing what the weapon in hand wears moves the flash too.
	p.attachments.unequip("rifle", "muzzle")
	await _frames(2)
	_check((p.weapon._flash.position as Vector3).is_equal_approx(model.call("rifle").get_meta("muzzle")), "and follows a change while it's in hand")
	p.attachments.equip("rifle", "suppressor")
	# Behaviour unchanged: the same stats, one round per shot.
	var same := true
	for id in IDS:
		if p.arsenal.slots[p.arsenal.slot_index(id)].stats != stats_before[id]:
			same = false
	_check(same, "every weapon's stats are unchanged by what it wears (damage, fire rate, magazine, recoil, reload, spread)")
	await _frames(30)
	var slot: Dictionary = p.arsenal.slots[p.arsenal.current]
	var ammo := int(slot.mag)
	var shots := int(p.weapon.shots_fired)
	p.weapon.trigger_held = true
	await _frames(2)
	p.weapon.trigger_held = false
	_check(int(p.weapon.shots_fired) == shots + 1 and int(slot.mag) == ammo - 1, "a suppressed shot is still one shot, one round")
	# A bot's look: valid, on its third-person gun.
	var bot = load("res://scripts/bot.gd").new()
	bot.bot_name = "Tester"
	bot.weapon_id = "smg"
	bot.skill = load("res://scripts/bot_skill.gd").get_skill("normal")
	main.level.add_child(bot)
	await _frames(2)
	var bcfg: Dictionary = bot.attachments.config("smg")
	_check(bcfg == AttachmentManager.random_config("smg", "Tester") and String(bot.model._gun.get_meta("attachment_key")) == AttachmentCatalog.key(bcfg),
			"a bot wears its own valid configuration on its gun (%s)" % str(bcfg))
	bot.queue_free()
	# A network puppet: what the host sent, checked again; junk shows the defaults.
	var good := NetPuppet.new()
	good.setup(77, "Ally", 0, Transform3D.IDENTITY, "rifle", {"rifle": {"optic": "reflex_mini"}})
	var bad := NetPuppet.new()
	bad.setup(78, "Odd", 1, Transform3D.IDENTITY, "rifle", {"rifle": {"optic": "orbital_laser"}, "ghost": 1})
	main.level.add_child(good)
	main.level.add_child(bad)
	await _frames(2)
	_check(String(good.body._gun.get_meta("attachment_key")) == "optic=reflex_mini", "another player's soldier shows the configuration the host sent")
	_check(String(bad.body._gun.get_meta("attachment_key")) == "" and bad.attachments.rejected == 2, "an invalid one shows the defaults (2 entries refused)")
	good.queue_free()
	bad.queue_free()
	await _frames(2)


# --- Cleanup ------------------------------------------------------------------------

func _cleanup() -> void:
	var p = main.player
	p.arsenal.equip(p.arsenal.slot_index("rifle"))
	await _frames(10)
	var configs := [{}, {"optic": "holo"}, {"optic": "reflex_mini", "muzzle": "compensator"}, {"magazine": "mag_extended", "stock": "skeleton_stock"},
			{"underbarrel": "tac_light", "muzzle": "suppressor"}]
	await _frames(5)
	var nodes0 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans0 := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var merged0 := WeaponVisuals.merged_cache_size()
	var soldier := BotModel.new()
	var m := AttachmentManager.new()
	main.level.add_child(soldier)
	soldier.build(1, "rifle", m)
	await _frames(2)
	var nodes1 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for round in 20:
		var cfg: Dictionary = configs[round % configs.size()]
		p.attachments.load_configs({"rifle": cfg})
		m.load_configs({"rifle": cfg})
		await process_frame
	await _frames(5)
	var nodes2 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_check(nodes2 <= nodes1 + 2, "100 changes later (first and third person) no nodes are left behind (%d -> %d)" % [nodes1, nodes2])
	_check(WeaponVisuals.merged_cache_size() <= merged0 + configs.size(), "third-person meshes: one per configuration seen (%d new)" % (WeaponVisuals.merged_cache_size() - merged0))
	soldier.queue_free()
	p.attachments.reset_all()
	await _frames(5)
	_check(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) <= nodes0 + 2 and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= orphans0,
			"after the soldier goes, the node count is back (%d -> %d), no orphan nodes" % [nodes0, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])


# --- The development panel ----------------------------------------------------------

func _panel() -> void:
	_check(AttachmentPanel.enabled() == OS.is_debug_build() or "--iron-line-dev" in OS.get_cmdline_user_args(), "the panel is for debug builds (or --iron-line-dev) only")
	main.open_attachment_panel()
	await _frames(3)
	var panel = main.attachment_panel
	_check(panel != null and not main.player.input_enabled, "it opens on the training ground; the player stops")
	panel.weapon_pick.select(panel._weapons.find("smg"))
	panel._weapon_changed()
	await _frames(2)
	_check(main.player.arsenal.weapon_id() == "smg", "picking a weapon holds it, for the preview in the view")
	var cat := -1
	for i in panel.category_pick.item_count:
		if panel.category_pick.get_item_metadata(i) == "muzzle":
			cat = i
	panel.category_pick.select(cat)
	panel._refresh_list()
	var at: int = panel._choices.find("suppressor")
	_check(at >= 0 and panel._choices[0] == "thread_cap", "the list shows what fits, the default first (%s)" % str(panel._choices))
	panel.list.select(at)
	panel._equip_selected()
	_check(main.player.attachments.equipped("smg", "muzzle") == "suppressor" and main.profile.attachments.get("smg", {}).get("muzzle") == "suppressor",
			"equip: on the weapon and saved to the profile")
	_check(panel.equipped_label.text.contains("suppressor") and String(panel._preview_gun.get_meta("attachment_key")).contains("suppressor"),
			"the equipped ids and the preview show it")
	panel._unequip_category()
	_check(main.player.attachments.equipped("smg", "muzzle") == "thread_cap", "unequip: the default is back")
	main.player.attachments.equip("smg", "holo")
	panel._reset_weapon()
	_check(main.player.attachments.config("smg").is_empty() and main.profile.attachments.is_empty(), "reset: defaults, saved")
	main.close_attachment_panel()
	await _frames(2)
	_check(main.attachment_panel == null and main.player.input_enabled, "it closes; the player moves again")
	_clear_profile()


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
