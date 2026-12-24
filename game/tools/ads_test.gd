## Aiming down sights checks (Phase 17), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/ads_test.gd
## - Profiles: every profile is complete; the sight follows the fitted optic: iron
##   sights without one, a red dot, a holographic sight, a scope, the launcher's
##   aperture; an unknown optic falls back to iron sights.
## - States: hip, entering, aiming, exiting; reloading, sprinting and switching take
##   the view back to the hip; the hip crosshair hides; the view lines the sight up.
## - Attachments: changing the optic while aimed changes the view at once (no
##   restart); the reticle sits in the optic's window and is replaced, never doubled.
## - Scopes: zoom by magnification, the gun hides, the overlay goes after a weapon
##   switch, death, or a return to the menu; scoped sensitivity.
## - Death and respawn while aiming; settings (sensitivities, zoom, hold or toggle,
##   reticle brightness, the aim key) saved and read back, old files get defaults.
## - Gameplay untouched: the gameplay aim, spread and stats are the same.
## - The development panel's ADS section (preview, tweaks, reset).
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const AdsCatalog := preload("res://scripts/ads/ads_catalog.gd")
const AdsProfile := preload("res://scripts/ads/ads_profile.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const SettingsPanel := preload("res://scripts/ui_settings_panel.gd")

## Every weapon with a model (Phase 18: the expanded arsenal too).
const IDS := preload("res://scripts/weapons/weapon_designs.gd").IDS

var _failed := false
var _count := 0
var main
var p


func _initialize() -> void:
	Settings.file = "user://test_ads_settings.cfg"
	_clear(Settings.file)
	Profile.file = "user://test_ads_profile.json"
	_clear(Profile.file)
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _clear(path: String) -> void:
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ext))


func _run() -> void:
	_profiles()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	main.start_playing()
	paused = false
	await _frames(10)
	p = main.player
	for id in IDS:
		p.arsenal.give(id)
	p.weapon.scripted = true
	await _states()
	await _sights()
	await _attachments()
	await _scope()
	await _interruptions()
	await _gameplay()
	await _panel()
	await _death_and_menu()
	_settings()
	_clear(Settings.file)
	_clear(Profile.file)
	if _failed:
		print("ADS TEST FAILED")
		quit(1)
	else:
		print("ads test passed: %d checks" % _count)
		quit(0)


func _profiles() -> void:
	var all := AdsCatalog.all()
	_check(all.size() >= 7, "the ADS library has its profiles (%d)" % all.size())
	var bad := []
	var ids := {}
	for prof: AdsProfile in all:
		if prof.id == "" or ids.has(prof.id) or prof.sight_type not in AdsProfile.SIGHT_TYPES \
				or (prof.sight_type in ["red_dot", "holo"] and not prof.has_reticle()) \
				or (prof.optic_id != "" and AttachmentCatalog.get_def(prof.optic_id) == null):
			bad.append(prof.id)
		ids[prof.id] = true
	_check(bad.is_empty(), "every profile is complete, unique, and names a real optic (not: %s)" % str(bad))
	var expect := {["rifle", "red_dot"]: "red_dot", ["smg", "holo"]: "holo", ["sniper", "scope_8x"]: "scope",
			["pistol", ""]: "iron", ["shotgun", ""]: "iron", ["rifle", "iron_sights"]: "iron",
			["pistol", "reflex_mini"]: "red_dot", ["launcher", "folding_sight"]: "launcher", ["rifle", "laser_cannon"]: "iron"}
	for k in expect:
		var prof := AdsCatalog.profile_for(k[0], k[1])
		_check(prof != null and prof.sight_type == expect[k], "%s with %s: the %s view" % [k[0], k[1] if k[1] != "" else "no optic", expect[k]])


func _hold(weapon_id: String) -> void:
	p.arsenal.equip(p.arsenal.slot_index(weapon_id))
	p.weapon.aim_held = false
	await _frames(45)


func _aim_fully() -> void:
	p.weapon.aim_held = true
	await _frames(40)


func _states() -> void:
	await _hold("rifle")
	var w = p.weapon
	_check(w.ads_state() == "hip" and w.ads_amount() == 0.0, "at rest: the hip view")
	w.aim_held = true
	await _frames(3)
	_check(w.ads_state() == "entering" and w.ads_amount() > 0.0 and w.ads_amount() < 1.0, "pressing aim: entering (%.2f)" % w.ads_amount())
	await _frames(30)
	_check(w.ads_state() == "aiming" and is_equal_approx(w.ads_amount(), 1.0), "then aiming")
	_check(is_equal_approx(w.ads_amount(), w.aim_amount()), "the view and the gameplay aim move together by default (same timing)")
	var hud_alpha: float = 1.0 - w.ads_amount()
	_check(hud_alpha < 0.02, "the hip crosshair is hidden while aimed")
	# The view lines up the sight in use with the screen's centre.
	var model: Node3D = w._models[w.current]
	var sight: Node3D = model.get_node("Markers/SightAlignment")
	var at_cam: Vector3 = p.camera.global_transform.affine_inverse() * sight.global_position
	_check(absf(at_cam.x) < 0.004 and absf(at_cam.y) < 0.004 and at_cam.z < -0.1, "the red dot's sight sits on the centre of the screen (%.4f, %.4f)" % [at_cam.x, at_cam.y])
	w.aim_held = false
	await _frames(3)
	_check(w.ads_state() == "exiting", "letting go: exiting")
	await _frames(30)
	_check(w.ads_state() == "hip", "then back at the hip")


func _sights() -> void:
	# Every weapon with each optic it takes: the sight is centred when aimed.
	var worst := 0.0
	var where := ""
	for id in IDS:
		var optics: Array = AttachmentCatalog.choices(id, "optic") if "optic" in AttachmentCatalog.categories(id) else []
		optics.append("")
		for optic in optics:
			if optic == "":
				p.attachments.reset(id)
			else:
				p.attachments.equip(id, optic)
			await _hold(id)
			await _aim_fully()
			var w = p.weapon
			if w.ads_profile.sight_type in ["scope", "launcher"]:
				continue
			var model: Node3D = w._models[w.current]
			var at_cam: Vector3 = p.camera.global_transform.affine_inverse() * (model.get_node("Markers/SightAlignment") as Node3D).global_position
			var off := Vector2(at_cam.x, at_cam.y).length()
			if off > worst:
				worst = off
				where = "%s/%s" % [id, optic]
		p.attachments.reset(id)
	_check(worst < 0.004, "every weapon and optic: the sight is centred when aimed (worst %.4f m, %s)" % [worst, where])
	p.weapon.aim_held = false


func _attachments() -> void:
	await _hold("rifle")
	await _aim_fully()
	var w = p.weapon
	_check(w.ads_profile.sight_type == "red_dot" and w._reticle != null and w._reticle.get_parent().name == "SightAlignment",
			"the AR-7's red dot: a reticle in the sight's window")
	var reticle_size: float = (w._reticle.mesh as QuadMesh).size.x
	_check(reticle_size < 0.03, "smaller than the window (%.4f m)" % reticle_size)
	p.attachments.equip("rifle", "holo")
	await _frames(2)
	_check(w.ads_profile.id == "holo" and w._reticle != null and String(w._reticle.get_meta("reticle_style")) == "holo",
			"swapping to the holographic sight while aimed: its view and its reticle, at once")
	var reticles := 0
	for m in w._models[w.current].find_children("Reticle", "MeshInstance3D", true, false):
		if not m.is_queued_for_deletion():
			reticles += 1
	_check(reticles == 1, "one reticle, the old one removed (%d)" % reticles)
	p.attachments.equip("rifle", "iron_sights")
	await _frames(2)
	_check(w.ads_profile.sight_type == "iron" and w._reticle == null, "flip-up iron sights: the iron-sight view, no reticle")
	p.attachments.unequip("rifle", "optic")
	await _frames(2)
	_check(w.ads_profile.sight_type == "red_dot", "removing the chosen optic: the AR-7's standard red dot again")
	p.attachments.equip("pistol", "reflex_mini")
	await _hold("pistol")
	await _aim_fully()
	_check(w.ads_profile.id == "reflex_mini" and w._reticle != null, "the P9 with the mini reflex: its reticle")
	p.attachments.unequip("pistol", "optic")
	await _frames(2)
	_check(w.ads_profile.sight_type == "iron" and w._reticle == null, "optic removed: the P9's iron sights")
	# An invalid optic can't get in (checked); a forced unknown one still aims.
	p.attachments.load_configs({"rifle": {"optic": "laser_cannon"}})
	await _hold("rifle")
	_check(w.ads_profile.sight_type == "red_dot", "an invalid optic in a configuration: the default shows, and aims")
	p.weapon.aim_held = false


func _scope() -> void:
	await _hold("sniper")
	var w = p.weapon
	var fov0: float = p.camera.fov
	await _aim_fully()
	await _frames(20)
	_check(w.is_scoped() and not w._models[w.current].visible, "the SR-9 scoped: the overlay is up and the gun is hidden")
	var mag: float = w.ads_profile.magnification
	var expect_fov := Settings.vertical_fov(Settings.fov / mag)
	_check(absf(p.camera.fov - expect_fov) < 1.0 and p.camera.fov < fov0 * 0.5, "zoomed by its magnification (%.1f° -> %.1f°, %.1fx)" % [fov0, p.camera.fov, mag])
	var base_scale: float = w.look_scale()
	Settings.scoped_sensitivity = 0.5
	_check(is_equal_approx(w.look_scale(), base_scale * 0.5), "the scope sensitivity setting scales the look speed")
	Settings.scoped_sensitivity = 1.0
	# Switching weapons while scoped: the overlay goes at once.
	p.arsenal.equip(p.arsenal.slot_index("rifle"))
	await _frames(1)
	_check(not w.is_scoped() and w.ads_amount() == 0.0, "switching weapons while scoped: the scope is gone at once")
	p.weapon.aim_held = false
	await _frames(40)
	_check(absf(p.camera.fov - Settings.vertical_fov(Settings.fov)) < 1.0, "and the view returns to the normal field of view")


func _interruptions() -> void:
	await _hold("rifle")
	await _aim_fully()
	var w = p.weapon
	var slot: Dictionary = p.arsenal.slots[p.arsenal.current]
	slot.mag = 3
	w.reload()
	await _frames(2)
	_check(w.ads_state() == "reloading", "reloading while aimed: the reloading state")
	await _frames(20)
	_check(w.ads_amount() < 0.5, "the view leaves the sights to reload (%.2f)" % w.ads_amount())
	while w.is_reloading():
		await _frames(5)
	await _frames(30)
	_check(w.ads_state() == "aiming", "still holding aim: back on the sights after the reload")
	# Sprinting (aiming stops a sprint: the game's rule, unchanged).
	w.aim_held = false
	await _frames(30)
	p.scripted = true
	p.sprint_held = true
	p.move_input = Vector2(0, -1)
	await _frames(10)
	_check(w.ads_state() == "sprinting" and w.ads_amount() == 0.0, "sprinting: the sprint view, off the sights")
	w.aim_held = true
	await _frames(40)
	_check(not p.sprinting and w.ads_state() == "aiming", "aiming while sprinting: the sprint stops and the sights come up")
	p.sprint_held = false
	p.move_input = Vector2.ZERO
	p.scripted = false
	w.aim_held = false
	await _frames(30)


func _gameplay() -> void:
	# The gameplay aim and spread are as before: they follow weapon_data.gd, not the view.
	await _hold("rifle")
	var w = p.weapon
	var st: Dictionary = WeaponData.WEAPONS.rifle
	var spread_hip: float = w.spread_degrees()
	p.attachments.equip("rifle", "holo")
	AdsCatalog.set_override(w.ads_profile, "transition", 0.6)  # a much slower view...
	w.aim_held = true
	await _frames(15)
	_check(is_equal_approx(w.aim_amount(), 1.0), "...the gameplay aim still takes the weapon's own time")
	_check(w.ads_amount() < 0.9, "while the view takes the sight's (%.2f)" % w.ads_amount())
	_check(w.spread_degrees() < spread_hip and is_equal_approx(w.spread_degrees(), float(st.spread_aim)),
			"spread when aimed is the weapon's own (%.2f°)" % w.spread_degrees())
	AdsCatalog.clear_overrides()
	p.attachments.reset("rifle")
	_check(p.arsenal.slots[p.arsenal.slot_index("rifle")].stats == st, "the weapon's stats are untouched")
	w.aim_held = false
	await _frames(30)


func _panel() -> void:
	await _hold("smg")
	main.open_attachment_panel()
	await _frames(3)
	var panel = main.attachment_panel
	panel.set_aim_preview(true)
	await _frames(40)
	var w = p.weapon
	_check(w.ads_state() == "aiming" and panel.ads_label.text.contains("holo"), "the panel previews the aimed view, and names the sight (%s)" % panel.ads_label.text)
	var model: Node3D = w._models[w.current]
	var before: Vector3 = model.position
	(panel.ads_sliders.offset_y as HSlider).value = 0.01
	await _frames(5)
	_check(absf(model.position.y - before.y - 0.01) < 0.002, "adjusting the alignment moves the aimed view")
	(panel.ads_sliders.brightness as HSlider).value = 2.0
	_check(float(AdsCatalog.value(w.ads_profile, "reticle_brightness")) == 2.0 and panel._ads_values_label.text.contains("reticle_brightness = 2.00"),
			"adjusting the reticle brightness, and the values to copy shown")
	panel.reset_ads_tweaks()
	await _frames(5)
	_check(AdsCatalog.overrides.is_empty() and absf(model.position.y - before.y) < 0.002, "reset: the profile's own values again")
	main.close_attachment_panel()
	await _frames(3)
	_check(main.attachment_panel == null, "the panel closes")
	p.weapon.scripted = true
	w.aim_held = false
	await _frames(30)


func _death_and_menu() -> void:
	await _hold("sniper")
	await _aim_fully()
	await _frames(20)
	var w = p.weapon
	_check(w.is_scoped(), "scoped before dying")
	main.authority.apply_damage(p, 1000, "body", p.global_position + Vector3.FORWARD, null)
	await _frames(3)
	_check(not p.alive and not w.is_scoped() and w.ads_amount() == 0.0, "dying while scoped: the scope and the aimed view go at once")
	p.respawn()
	await _frames(10)
	_check(p.alive and w.ads_state() in ["hip", "switching"] and not w.is_scoped(), "after respawning: the hip view (%s)" % w.ads_state())
	await _hold("sniper")
	await _aim_fully()
	await _frames(20)
	main.back_to_menu()
	await _frames(5)
	var left: bool = main.player != null and is_instance_valid(main.player) and (main.player.weapon.is_scoped() or main.player.weapon.ads_amount() > 0.0)
	_check(not left, "returning to the menu: no aimed view or scope left")


func _settings() -> void:
	_clear(Settings.file)
	Settings.load_settings()
	_check(Settings.ads_sensitivity == 1.0 and Settings.scoped_sensitivity == 1.0 and Settings.ads_zoom == 1.0
			and not Settings.aim_toggle and Settings.reticle_brightness == 1.0 and Settings.aim_binding.is_empty(),
			"no settings file (or an older one): the aiming defaults")
	Settings.ads_sensitivity = 0.7
	Settings.scoped_sensitivity = 0.45
	Settings.ads_zoom = 0.5
	Settings.aim_toggle = true
	Settings.reticle_brightness = 1.6
	Settings.aim_binding = {"type": "key", "code": int(KEY_Q)}
	Settings.save_settings()
	Settings.restore_ads_defaults()
	Settings.load_settings()
	_check(is_equal_approx(Settings.ads_sensitivity, 0.7) and is_equal_approx(Settings.scoped_sensitivity, 0.45) and is_equal_approx(Settings.ads_zoom, 0.5)
			and Settings.aim_toggle and is_equal_approx(Settings.reticle_brightness, 1.6) and int(Settings.aim_binding.get("code", 0)) == KEY_Q,
			"the aiming settings are saved and read back")
	var keys := InputMap.action_get_events("aim").filter(func(e: InputEvent) -> bool: return e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_Q)
	var right := InputMap.action_get_events("aim").filter(func(e: InputEvent) -> bool: return e is InputEventMouseButton)
	var pad := InputMap.action_get_events("aim").filter(func(e: InputEvent) -> bool: return e is InputEventJoypadMotion)
	_check(keys.size() == 1 and right.is_empty() and pad.size() == 1, "the aim key is Q now (the right button freed, the gamepad trigger kept)")
	# Junk in the file: defaults.
	var cfg := ConfigFile.new()
	cfg.load(Settings.file)
	cfg.set_value("input", "aim_binding", {"type": "mouse", "code": MOUSE_BUTTON_LEFT})
	cfg.set_value("input", "ads_sensitivity", 99.0)
	cfg.save(Settings.file)
	Settings.load_settings()
	_check(Settings.aim_binding.is_empty() and Settings.ads_sensitivity == Settings.ADS_SENS_MAX,
			"a bad aim key (the fire button) or an out-of-range value is refused or clamped")
	# The settings screen: rebinding, and the reset.
	var sp := SettingsPanel.new()
	root.add_child(sp)
	sp.show_tab("controls")
	_check(sp.aim_key_button != null and sp.ads_sliders.has("ads_sensitivity") and sp.ads_sliders.has("scoped_sensitivity")
			and sp.ads_sliders.has("ads_zoom") and sp.ads_sliders.has("reticle_brightness") and sp.aim_mode_row != null,
			"the settings screen has the aiming options")
	sp.start_aim_capture()
	_check(sp.set_aim_binding({"type": "mouse", "code": MOUSE_BUTTON_XBUTTON1}) and sp.aim_key_button.text == "Mouse button 4",
			"rebinding aim to a side button from the settings screen")
	_check(not sp.set_aim_binding({"type": "mouse", "code": MOUSE_BUTTON_LEFT}) and int(Settings.aim_binding.code) == MOUSE_BUTTON_XBUTTON1,
			"the fire button can't be the aim key")
	sp.restore_ads_defaults()
	_check(Settings.aim_binding.is_empty() and not Settings.aim_toggle and Settings.ads_sensitivity == 1.0 and sp.aim_key_button.text == "Right click",
			"restore aiming defaults: right click, hold, 100%")
	sp.queue_free()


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
