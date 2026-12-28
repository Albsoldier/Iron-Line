## Expanded arsenal checks (Phase 18), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/arsenal_test.gd
## - Data: the target count per category, unique ids and names, every weapon complete
##   (stats in range, a sound, a model, hands, a third-person mesh, slots), the original
##   six unchanged, unlock fields ready for Phase 19.
## - Models: every new design builds at both levels of detail with its markers and a
##   sight; the third-person level is lighter.
## - Attachments: defaults fit, offered slots have choices, misfits are refused.
## - Play: each new weapon switches in, fires one round per shot, reloads to full,
##   clicks when empty, aims with its own sight (scoped ones scope); switching, reloading
##   and dying while aimed leave the aimed view.
## - The selection screen: filters, preview (one model at a time, freed), equipping a
##   primary and a sidearm, locked weapons refused; the match and the training ground
##   use the choice.
## - Bots: weapon sets fair between teams, every bot weapon valid, later matches use
##   the new weapons.
## - Host validation and saves: unknown weapons fall back; old match settings (no
##   sidearm) load; a new weapon's attachments save and load.
## It uses its own settings and profile files, never the player's.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const WeaponDesigns := preload("res://scripts/weapons/weapon_designs.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AdsCatalog := preload("res://scripts/ads/ads_catalog.gd")
const ViewmodelArms := preload("res://scripts/viewmodel_arms.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const Sfx := preload("res://scripts/sfx.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const Skirmish := preload("res://scripts/skirmish.gd")

const TARGET := {"assault": 4, "smg": 3, "lmg": 2, "dmr": 2, "sniper": 2, "shotgun": 2, "pistol": 3}
const NEW := ["ar_bullpup", "ar_battle", "ar_raider", "smg_wasp", "smg_tunnel", "lmg_anvil", "lmg_bulwark",
		"dmr_warden", "dmr_ranger", "sniper_breaker", "shotgun_riot", "pistol_magnum", "pistol_viper"]
## The original six's key statistics before Phase 18 (they must not change).
const ORIGINAL := {
	"rifle": [28.0, 11.0, 30, 120, 2.1, 250.0, 0.15, 1.0],
	"pistol": [34.0, 6.5, 12, 48, 1.5, 120.0, 0.3, 1.0],
	"smg": [20.0, 14.0, 32, 160, 1.9, 150.0, 0.5, 1.06],
	"shotgun": [14.0, 1.25, 6, 30, 2.6, 60.0, 0.6, 1.0],
	"sniper": [95.0, 0.8, 5, 25, 3.0, 400.0, 0.0, 0.92],
	"launcher": [125.0, 1.0, 1, 3, 2.8, 200.0, 0.2, 0.9],
}
const NEEDED := ["name", "category", "description", "auto", "damage", "fire_rate", "magazine", "reserve", "reload_time",
		"reload_empty_time", "equip_time", "range", "falloff_start", "falloff_end", "min_damage_mult", "head_mult", "limb_mult",
		"spread_hip", "spread_aim", "spread_move", "spread_air", "spread_per_shot", "spread_max", "spread_recover",
		"recoil_pitch", "recoil_yaw", "recoil_recover", "aim_time", "aim_fov_mult", "aim_look_mult", "hip_pos", "aim_pos", "sound"]

var _failed := false
var _count := 0
var main
var p


func _initialize() -> void:
	Settings.file = "user://test_arsenal_settings.cfg"
	_clear(Settings.file)
	Profile.file = "user://test_arsenal_profile.json"
	_clear(Profile.file)
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _clear(path: String) -> void:
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))


func _run() -> void:
	_data()
	_models()
	_attachments()
	_validation()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _selection_screen()
	main.start_playing()
	await _frames(40)
	p = main.player
	p.scripted = true
	p.weapon.scripted = true
	await _play()
	await _aim_cases()
	await _bots()
	await _saves()
	main.queue_free()
	await process_frame
	_clear(Settings.file)
	_clear(Profile.file)
	print("")
	if _failed:
		print("ARSENAL TEST FAILED")
		quit(1)
	else:
		print("arsenal test passed: %d checks" % _count)
		quit(0)


# --- Data --------------------------------------------------------------------------------

func _data() -> void:
	var counts := {}
	for id in WeaponData.PRIMARIES + WeaponData.SIDEARMS:
		var c := String(WeaponData.WEAPONS[id].get("category", ""))
		counts[c] = int(counts.get(c, 0)) + 1
	_check(counts == TARGET, "the arsenal has the target count per category (%s)" % str(counts))
	_check((WeaponData.PRIMARIES + WeaponData.SIDEARMS).size() == 18, "18 weapons to choose from (and the launcher on the map)")
	var all: Array = WeaponData.WEAPONS.keys()
	var names := {}
	for id in all:
		names[String(WeaponData.WEAPONS[id].name)] = true
	_check(names.size() == all.size(), "every weapon has its own name")
	for id in ["rifle", "pistol", "smg", "shotgun", "sniper", "launcher"]:
		_check(WeaponData.WEAPONS.has(id), "the original id %s is kept" % id)
	var changed := []
	for id in ORIGINAL:
		var w: Dictionary = WeaponData.WEAPONS[id]
		var v: Array = ORIGINAL[id]
		var now := [float(w.damage), float(w.fire_rate), int(w.magazine), int(w.reserve), float(w.reload_time), float(w.range),
				float(w.spread_aim), float(w.get("move_mult", 1.0))]
		if now != v:
			changed.append(id)
	_check(changed.is_empty(), "the original six weapons' statistics are unchanged (not: %s)" % str(changed))
	var incomplete := []
	for id in NEW:
		var w: Dictionary = WeaponData.WEAPONS.get(id, {})
		for k in NEEDED:
			if not w.has(k):
				incomplete.append("%s.%s" % [id, k])
		if w.is_empty():
			continue
		if not (float(w.damage) > 0.0 and float(w.fire_rate) > 0.0 and int(w.magazine) > 0 and float(w.reload_time) > 0.5
				and float(w.falloff_start) < float(w.falloff_end) and float(w.falloff_end) <= float(w.range)
				and float(w.aim_fov_mult) > 0.0 and float(w.aim_fov_mult) <= 1.0):
			incomplete.append("%s: values out of range" % id)
		if not Sfx.has_sound(String(w.sound)):
			incomplete.append("%s: sound %s" % [id, w.sound])
		if not w.get("unlock") is Dictionary:
			incomplete.append("%s: unlock field" % id)
		if id not in WeaponDesigns.IDS or not ViewmodelArms.HANDS.has(id) or not BotModel.GUN_MESHES.has(id) or not WeaponDesigns.SLOTS.has(id):
			incomplete.append("%s: model, hands, third-person mesh or slots" % id)
		if id not in WeaponData.PRIMARIES and id not in WeaponData.SIDEARMS:
			incomplete.append("%s: not selectable" % id)
	_check(incomplete.is_empty(), "every new weapon is complete: stats in range, sound, model, hands, slots, unlock field (not: %s)" % str(incomplete))
	_check(WeaponData.in_category("pistol") == ["pistol", "pistol_magnum", "pistol_viper"] and WeaponData.in_category("").size() == 18,
			"weapons by category, in menu order")
	_check(WeaponData.loadout("ar_battle", "pistol_viper") == ["ar_battle", "pistol_viper"]
			and WeaponData.loadout("nonsense", "rifle") == ["rifle", "pistol"], "a loadout: the primary and the sidearm, unknown ones fall back")


# --- Models ------------------------------------------------------------------------------

func _models() -> void:
	var bad := []
	var heavy := []
	for id in NEW:
		var spec = WeaponVisuals.spec(id)
		for m in ["Muzzle", "OpticMount", "MagazineSlot", "StockSlot", "SightAlignment", "EjectionPort"]:
			if not spec.markers.has(m):
				bad.append("%s missing %s" % [id, m])
		for detail in [1, 0]:
			var model := WeaponVisuals.build(id, detail)
			if model == null or model.get_node_or_null("Markers/Muzzle") == null:
				bad.append("%s detail %d" % [id, detail])
			if model != null:
				model.free()
		var fp := WeaponVisuals.triangles(id, 1)
		var tp := WeaponVisuals.triangles(id, 0)
		if not (tp < fp and fp < 20000):
			heavy.append("%s %d/%d" % [id, fp, tp])
		var box := WeaponVisuals.bounds(id, 1)
		var length := box.size.z
		var want := Vector2(0.2, 0.32) if id.begins_with("pistol") else Vector2(0.4, 1.4)
		if length < want.x or length > want.y:
			bad.append("%s length %.2f m" % [id, length])
	_check(bad.is_empty(), "every new weapon builds in first and third person, with its markers, sight and a plausible length (not: %s)" % str(bad))
	_check(heavy.is_empty(), "first person under 20k triangles; third person lighter (not: %s)" % str(heavy))


# --- Attachments -------------------------------------------------------------------------

func _attachments() -> void:
	var bad := []
	for id in NEW:
		for marker in WeaponDesigns.design_defaults(id):
			var att := String(WeaponDesigns.design_defaults(id)[marker])
			if not AttachmentCatalog.compatible(id, att):
				bad.append("%s default %s" % [id, att])
		for cat in AttachmentCatalog.categories(id):
			if AttachmentCatalog.choices(id, cat).is_empty():
				bad.append("%s offers %s with no choice" % [id, cat])
	_check(bad.is_empty(), "the new weapons' default parts fit, and every slot they offer has a choice (not: %s)" % str(bad))
	_check(not AttachmentCatalog.compatible("pistol_magnum", "suppressor") and not AttachmentCatalog.compatible("smg_wasp", "scope_8x")
			and not AttachmentCatalog.compatible("sniper_breaker", "red_dot") and not AttachmentCatalog.compatible("lmg_anvil", "vertical_grip"),
			"not every attachment fits every weapon (a revolver takes no suppressor, a PDW no 8x scope...)")
	_check(AttachmentCatalog.compatible("dmr_ranger", "scope_8x") and AttachmentCatalog.compatible("ar_raider", "scope_3x")
			and AttachmentCatalog.compatible("pistol_viper", "suppressor") and AttachmentCatalog.compatible("shotgun_riot", "tac_light"),
			"and the ones that should, do")
	var c: Dictionary = AttachmentCatalog.clean_all({"ar_bullpup": {"optic": "scope_8x", "muzzle": "suppressor"}, "pistol_magnum": {"muzzle": "suppressor"}})
	_check(c.configs.get("ar_bullpup", {}) == {"muzzle": "suppressor"} and not c.configs.get("pistol_magnum", {}).has("muzzle") and int(c.rejected) == 2,
			"a configuration with misfits is cleaned: misfits dropped, the rest kept (%s)" % str(c.configs))
	var sight_bad := []
	for id in NEW:
		var optic := AttachmentCatalog.default_id(id, "optic")
		var prof = AdsCatalog.profile_for(id, optic)
		if prof == null:
			sight_bad.append(id)
		elif optic in ["scope_8x", "scope_3x"] and not prof.is_scope():
			sight_bad.append(id + " not a scope")
	_check(sight_bad.is_empty(), "every new weapon has an aiming profile for its default sight (not: %s)" % str(sight_bad))


# --- Host validation ---------------------------------------------------------------------

func _validation() -> void:
	_check(LanLobby.clean_primary("lmg_anvil") == "lmg_anvil" and LanLobby.clean_primary("pistol_magnum") == "rifle"
			and LanLobby.clean_primary("launcher") == "rifle" and LanLobby.clean_primary(12) == "rifle",
			"the host accepts a real primary only (a sidearm, the launcher or junk becomes the AR-7)")
	_check(LanLobby.clean_sidearm("pistol_viper") == "pistol_viper" and LanLobby.clean_sidearm("ar_battle") == "pistol"
			and LanLobby.clean_sidearm(null) == "pistol", "and a real sidearm only (else the P9)")
	_check(LanLobby.PROTOCOL >= 6, "the LAN protocol is bumped: older builds can't join with a different arsenal")


# --- The selection screen ----------------------------------------------------------------

func _selection_screen() -> void:
	# (Phase 19: weapons unlock by level. A level 20 test profile has every weapon used
	# here; the HX-50, level 33, stays locked.)
	main.profile.xp = int(load("res://scripts/progression.gd").levels()[19])
	main.profile.refresh_unlocks()
	var hud = main.hud
	hud.open_weapon_select()
	await _frames(3)
	var ws = hud.weapon_select
	_check(ws.is_visible_in_tree() and hud.menu_page == "weapons", "the main menu opens the weapon selection screen")
	_check(ws.weapon_buttons.size() == 18, "all weapons are listed (%d)" % ws.weapon_buttons.size())
	ws.set_filter("lmg")
	await _frames(2)
	_check(ws.weapon_buttons.keys() == ["lmg_anvil", "lmg_bulwark"] and ws.selected == "lmg_anvil", "a category filter shows only its weapons")
	var shown := 0
	for f in ["", "assault", "smg", "lmg", "dmr", "sniper", "shotgun", "pistol"]:
		ws.set_filter(f)
		shown += ws.weapon_buttons.size()
	_check(shown == 36, "every category together lists each weapon once (and All lists them all)")
	ws.set_filter("")
	ws.select("dmr_warden")
	await _frames(3)
	var first = ws.preview_model
	_check(first != null and String(first.get_meta("weapon_id")) == "dmr_warden", "selecting a weapon shows its 3D preview")
	_check(String(ws._name.text) == "MR-10 WARDEN" and String(ws._attachments.text).contains("Combat Scope 3x"),
			"with its name, description, statistics and compatible attachments")
	_check(ws.stat_rows("lmg_anvil")[6][2] == "100" and ws.stat_rows("sniper_breaker")[0][1] == 1.0, "statistics from the weapon's data")
	ws.select("pistol_magnum")
	await _frames(3)
	_check(not is_instance_valid(first) or first.is_queued_for_deletion(), "the previous preview is freed: one model at a time")
	_check(ws.equip("pistol_magnum") and ws.sidearm == "pistol_magnum", "equipping a pistol makes it the sidearm")
	_check(ws.equip("ar_raider") and ws.primary == "ar_raider", "equipping a rifle makes it the primary")
	_check(not ws.equip("sniper_breaker") and ws.primary == "ar_raider", "a locked weapon can't be equipped (HX-50 at level 33; this profile is level 20)")
	await _frames(2)
	_check(hud._menu_settings.primary == "ar_raider" and hud._menu_settings.sidearm == "pistol_magnum"
			and main.match_settings.primary == "ar_raider", "the menu and the match settings take the choice")
	_check(main.range_loadout() == WeaponData.RANGE_LOADOUT + ["ar_raider", "pistol_magnum"],
			"the training ground adds the chosen weapons after the original six")
	ws.closed.emit()
	await _frames(2)
	_check(hud.menu_page == "single", "Done returns to the single player page")


# --- Playing each new weapon -------------------------------------------------------------

func _play() -> void:
	var w = p.weapon
	for id in NEW:
		p.arsenal.give(id)
	w.spread_scale = 0.0
	var models_before: int = w._models.size()
	var bad := []
	for id in NEW:
		w.switch_to(w.slot_index(id))
		await _frames(1)
		if not w.is_switching():
			bad.append("%s: no equip" % id)
		await _ready(w)
		if w.weapon_id() != id:
			bad.append("%s: not in hand" % id)
			continue
		var mag0: int = w.mag()
		var shots0: int = w.shots_fired
		p.look_at_point(p.global_position + Vector3(0, 1.5, -20))
		w.trigger_held = true
		await _frames(1)
		w.trigger_held = false
		await _frames(int(60.0 / float(WeaponData.WEAPONS[id].fire_rate)) + 3)
		if w.mag() != mag0 - 1 or w.shots_fired != shots0 + 1:
			bad.append("%s: shot %d->%d" % [id, mag0, w.mag()])
		w.reload()
		await _frames(1)
		if not w.is_reloading():
			bad.append("%s: no reload" % id)
		await _ready(w)
		if w.mag() != int(WeaponData.WEAPONS[id].magazine):
			bad.append("%s: reload to %d" % [id, w.mag()])
		# Empty: the trigger clicks, nothing fires.
		p.arsenal.slots[p.arsenal.current].mag = 0
		var shots1: int = w.shots_fired
		w.trigger_held = true
		await _frames(3)
		w.trigger_held = false
		await _frames(2)
		if w.shots_fired != shots1:
			bad.append("%s: fired empty" % id)
		w.reload()
		await _ready(w)
	_check(bad.is_empty(), "every new weapon equips, fires one round a shot, reloads to full and won't fire empty (not: %s)" % str(bad))
	_check(w._models.size() == models_before, "models exist only for weapons carried (%d)" % w._models.size())
	w.spread_scale = 1.0


func _aim_cases() -> void:
	var w = p.weapon
	var bad := []
	for id in NEW:
		w.switch_to(w.slot_index(id))
		await _ready(w)
		w.aim_held = true
		await _frames(int(60 * float(WeaponData.WEAPONS[id].aim_time)) + 20)
		var optic := AttachmentCatalog.default_id(id, "optic")
		if w.ads_amount() < 0.99:
			bad.append("%s: not aimed" % id)
		if w.ads_profile != AdsCatalog.profile_for(id, optic):
			bad.append("%s: wrong sight" % id)
		if (optic in ["scope_8x", "scope_3x"]) != w.is_scoped():
			bad.append("%s: scope %s" % [id, w.is_scoped()])
		w.aim_held = false
		await _frames(25)
	_check(bad.is_empty(), "every new weapon aims with its own sight; scoped ones show the scope (not: %s)" % str(bad))
	# Switching while scoped, reloading while aimed, dying while aimed.
	w.switch_to(w.slot_index("dmr_warden"))
	await _ready(w)
	w.aim_held = true
	await _frames(40)
	var scoped: bool = w.is_scoped()
	w.switch_to(w.slot_index("pistol_viper"))
	await _frames(2)
	_check(scoped and not w.is_scoped() and w.ads_amount() < 0.5, "switching from a scoped Warden: the scope goes at once")
	await _ready(w)
	await _frames(20)
	p.arsenal.slots[p.arsenal.current].mag = 3
	w.reload()
	await _frames(10)
	_check(w.is_reloading() and w.ads_amount() < 0.9, "reloading while aimed lowers the sights")
	w.aim_held = false
	await _ready(w)
	w.switch_to(w.slot_index("sniper_breaker"))
	await _ready(w)
	w.aim_held = true
	await _frames(50)
	_check(w.is_scoped(), "the Breaker scopes")
	main.authority.apply_damage(p, 1000, "body", p.global_position + Vector3.FORWARD, null)
	await _frames(3)
	_check(not p.alive and not w.is_scoped() and w.ads_amount() == 0.0, "dying while scoped: the scope goes at once")
	w.aim_held = false
	p.respawn()
	await _frames(10)
	_check(p.alive and not w.is_scoped(), "after respawning: not scoped")


# --- Bots --------------------------------------------------------------------------------

func _bots() -> void:
	var invalid := Skirmish.BOT_WEAPONS.filter(func(id: String) -> bool: return id not in WeaponData.PRIMARIES)
	_check(invalid.is_empty(), "every bot weapon is a real primary (not: %s)" % str(invalid))
	var used := {}
	for id in Skirmish.BOT_WEAPONS:
		used[String(WeaponData.WEAPONS[id].category)] = true
	_check(used.size() == 6, "bots use every primary category (%s)" % str(used.keys()))
	var sets := []
	for n in 2:
		main.play_match({"mode": "tdm", "allies": 2, "enemies": 3, "difficulty": "normal", "primary": "ar_raider", "sidearm": "pistol_magnum"})
		await _frames(30)
		var loadouts := {0: [], 1: []}
		for b in main.skirmish.bots:
			loadouts[b.team].append(b.weapon_id)
			var model_ok: bool = b.model != null and b.model._gun != null and String(b.model._weapon_id) == b.weapon_id
			if not model_ok:
				_fail("bot %s holds the model of %s" % [b.bot_name, b.weapon_id])
		_check(loadouts[0] == (loadouts[1] as Array).slice(0, loadouts[0].size()), "both teams have the same weapons, by place (%s)" % str(loadouts))
		sets.append(loadouts[1])
		_check(main.player.weapon.weapon_ids() == ["ar_raider", "pistol_magnum"], "the player brings the chosen primary and sidearm (%s)" % str(main.player.weapon.weapon_ids()))
	_check(sets[0] != sets[1] and (sets[0] + sets[1]).any(func(id: String) -> bool: return id in NEW),
			"the next match uses the next weapon set, with new weapons (%s / %s)" % [str(sets[0]), str(sets[1])])


# --- Saves -------------------------------------------------------------------------------

func _saves() -> void:
	var old := {"mode": "tdm", "primary": "smg", "difficulty": "hard"}  # saved before Phase 18: no sidearm
	var m: Dictionary = MatchSettings.sanitize(old)
	_check(m.primary == "smg" and m.sidearm == "pistol", "old match settings load: the primary kept, the P9 as sidearm")
	var odd: Dictionary = MatchSettings.sanitize({"primary": "zz_removed", "sidearm": "ar_battle"})
	_check(odd.primary == "rifle" and odd.sidearm == "pistol", "missing or misplaced weapon ids fall back safely")
	var prof = main.profile
	prof.attachments = {"ar_bullpup": {"optic": "scope_3x", "muzzle": "suppressor"}, "rifle": {"optic": "holo"}}
	_check(prof.save(), "a profile with a new weapon's attachments saves")
	var again = Profile.load_profile()
	_check(again.attachments.get("ar_bullpup", {}) == {"optic": "scope_3x", "muzzle": "suppressor"} and again.attachments.get("rifle", {}) == {"optic": "holo"},
			"and loads back the same, old weapons' configurations too")
	_check(ProjectSettings.globalize_path(Profile.file).ends_with("test_arsenal_profile.json"), "the test used its own profile file")


# --- Helpers -----------------------------------------------------------------------------

func _ready(w) -> void:
	var n := 0
	while (w.is_switching() or w.is_reloading()) and n < 600:
		await physics_frame
		n += 1
	await _frames(2)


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
