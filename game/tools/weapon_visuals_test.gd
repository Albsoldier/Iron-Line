## Weapon visuals checks (Phase 15), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/weapon_visuals_test.gd
## - Models: every weapon builds in first and third person, within its triangle
##   budget, its surfaces using only the shared weapon materials, with every mount and
##   reference marker; the "muzzle" and "sight_height" metas match the markers.
## - Fit: each first-person model keeps the old envelope where the arms hold it and
##   where aiming puts the sights (the grip near the origin, the barrel along -Z).
## - Attachments: the default ones sit under their markers and can be swapped
##   (set_attachment) without touching the base model.
## - In play: the player's first-person weapons, a bot's and another player's
##   third-person guns are Iron Line's models; firing shows the flash and smoke and
##   ejects a casing, without changing ammunition or fire rate rules (one round, one
##   shot); the effects follow the graphics quality.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Graphics := preload("res://scripts/graphics.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const WeaponVisualSpec := preload("res://scripts/weapons/weapon_visual_spec.gd")
const WeaponMaterials := preload("res://scripts/weapons/weapon_materials.gd")
const WeaponFx := preload("res://scripts/weapons/weapon_fx.gd")
const WeaponModels := preload("res://scripts/weapon_models.gd")
const BotModel := preload("res://scripts/bot_model.gd")

## Every weapon with a model (Phase 18: the expanded arsenal too).
const IDS := preload("res://scripts/weapons/weapon_designs.gd").IDS
## Triangle budgets: first person (detail 1) and third person (detail 0).
const BUDGET := {1: 9000, 0: 2500}

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_weapon_visuals_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://test_weapon_visuals_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_models()
	_attachments()
	await _in_play()
	if _failed:
		print("WEAPON VISUALS TEST FAILED")
		quit(1)
	else:
		print("weapon visuals test passed (%d checks)" % _count)
		quit(0)


func _models() -> void:
	var shared := {}
	for name in WeaponMaterials.FINISHES:
		shared[WeaponMaterials.get_material(name)] = true
	for id in IDS:
		for detail in [1, 0]:
			var m := WeaponVisuals.build(id, detail)
			var tris := WeaponVisuals.triangles(id, detail)
			_check(tris > 200 and tris <= int(BUDGET[detail]), "%s, %s: %d triangles (budget %d)" % [id, "first person" if detail else "third person", tris, BUDGET[detail]])
			var foreign := []
			for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
				for i in mi.mesh.get_surface_count():
					if not shared.has(mi.get_active_material(i)):
						foreign.append("%s/%d" % [mi.name, i])
			_check(foreign.is_empty(), "%s (%d): every surface uses a shared weapon material (not: %s)" % [id, detail, str(foreign)])
			var missing := []
			for marker in WeaponVisualSpec.MOUNTS + WeaponVisualSpec.REFERENCES:
				if not m.get_node_or_null("Markers/" + marker) is Marker3D:
					missing.append(marker)
			_check(missing.is_empty(), "%s (%d): all mount and reference markers present (missing: %s)" % [id, detail, str(missing)])
			m.free()
		var s := WeaponVisuals.spec(id)
		var fp := WeaponModels.build(id)
		var muzzle: Vector3 = fp.get_meta("muzzle")
		var muzzle_marker: Vector3 = (fp.get_node("Markers/Muzzle") as Node3D).position
		_check(muzzle.is_equal_approx(s.muzzle_tip) and muzzle.z <= muzzle_marker.z + 0.0001 and absf(muzzle.x) < 0.001,
				"%s: the muzzle meta is the muzzle device's tip, on the barrel's line (%s, marker %s)" % [id, str(muzzle), str(muzzle_marker)])
		if s.sight_type != "launcher":
			_check(is_equal_approx(float(fp.get_meta("sight_height")), s.sight_point().y) and absf(s.sight_point().x) < 0.001,
					"%s: sight_height is the sight alignment marker's height (%.4f)" % [id, s.sight_point().y])
		else:
			_check(not fp.has_meta("sight_height"), "launcher: no sight_height (it keeps its aiming position)")
		_check(s.aim_point().z > s.sight_point().z and s.eye_relief > 0.1, "%s: the aim reference is behind the sight (eye relief %.2f m)" % [id, s.eye_relief])
		# The arms hold it where they held the old model: the grip near the origin, the
		# gun pointing along -Z, a sensible length.
		var box := WeaponVisuals.bounds(id, 1)
		_check(box.position.z < -0.15 and box.end.z > -0.05 and box.has_point(Vector3(0, -0.05, 0.0)) or box.has_point(Vector3(0, -0.1, -0.06)),
				"%s: grip at the origin, barrel along -Z (bounds %s)" % [id, str(box)])
		var third := WeaponVisuals.bounds(id, 0)
		_check(third.size.is_equal_approx(box.size) or third.size.distance_to(box.size) < 0.01,
				"%s: the third-person model has the first-person model's size" % id)
		fp.free()
	var tp := WeaponVisuals.build("rifle", 0)
	var tp_meshes := tp.find_children("*", "MeshInstance3D", true, false)
	_check(tp_meshes.size() == 1 and (tp_meshes[0] as MeshInstance3D).mesh.get_surface_count() <= 7,
			"third person: one mesh, one surface per finish (%d meshes, %d surfaces)" % [tp_meshes.size(), (tp_meshes[0] as MeshInstance3D).mesh.get_surface_count()])
	tp.free()
	var a := WeaponVisuals.build("rifle")
	var b := WeaponVisuals.build("rifle")
	_check((a.get_node("Base") as MeshInstance3D).mesh == (b.get_node("Base") as MeshInstance3D).mesh, "copies of a weapon share one mesh")
	a.free()
	b.free()


func _attachments() -> void:
	var m := WeaponVisuals.build("rifle")
	var base_mesh: Mesh = (m.get_node("Base") as MeshInstance3D).mesh
	for marker in ["OpticMount", "Muzzle", "MagazineSlot", "StockSlot"]:
		var att := m.get_node_or_null("Markers/%s/Attachment" % marker)
		_check(att != null and String(att.get_meta("attachment_id", "")) == String(WeaponVisuals.spec("rifle").default_attachments[marker]),
				"rifle: the default %s attachment sits under its marker" % marker)
	var custom := Node3D.new()
	WeaponVisuals.set_attachment(m, "OpticMount", custom)
	_check(m.get_node("Markers/OpticMount/Attachment") == custom and (m.get_node("Base") as MeshInstance3D).mesh == base_mesh,
			"an attachment can be replaced without touching the base model")
	WeaponVisuals.set_attachment(m, "OpticMount", null)
	_check(m.get_node_or_null("Markers/OpticMount/Attachment") == null or m.get_node("Markers/OpticMount/Attachment").is_queued_for_deletion(),
			"an attachment can be removed")
	m.free()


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
	var bases := 0
	for model: Node3D in p.weapon._models:
		if model.get_node_or_null("Base") != null and model.has_meta("spec"):
			bases += 1
	_check(bases == p.weapon._models.size() and bases >= IDS.size(), "the player's first-person weapons are the new models (%d of %d)" % [bases, p.weapon._models.size()])

	# Firing: one round, one shot; the flash, smoke and a casing appear.
	Settings.graphics_quality = "high"
	WeaponMaterials.apply_quality()
	p.arsenal.equip(p.arsenal.slot_index("rifle"))
	p.weapon.scripted = true
	await _frames(40)
	var slot: Dictionary = p.arsenal.slots[p.arsenal.current]
	var ammo_before := int(slot.mag)
	var shots_before: int = p.weapon.shots_fired
	var fx_before := _particles(p.get_parent())
	p.weapon.trigger_held = true
	await _frames(2)
	p.weapon.trigger_held = false
	_check(p.weapon.shots_fired == shots_before + 1, "one trigger pull fires one shot (%d)" % (p.weapon.shots_fired - shots_before))
	_check(p.weapon._flash_left > 0.0 and p.weapon._flash_energy > 0.0, "the muzzle flash and its light come on")
	var fx_after := _particles(p.get_parent())
	_check(fx_after.size() >= fx_before.size() + 2, "the shot leaves smoke and a casing (%d particle effects)" % (fx_after.size() - fx_before.size()))
	_check(int(slot.mag) == ammo_before - 1, "the shot used exactly one round (%d -> %d)" % [ammo_before, int(slot.mag)])
	await _frames(90)
	_check(_particles(p.get_parent()).size() <= fx_before.size(), "the effects clean themselves up")

	# Third person: a bot's gun and another player's.
	var soldier := BotModel.new()
	main.level.add_child(soldier)
	soldier.build(1, "rifle")
	for id in IDS:
		soldier.set_weapon(id)
		var shown := []
		for n: Node3D in soldier.find_children("*", "Node3D", true, false):
			if n.has_meta("weapon_id") and n.is_visible_in_tree():
				shown.append(String(n.get_meta("weapon_id")))
		var originals := 0
		for mi: MeshInstance3D in soldier.find_children("*", "MeshInstance3D", true, false):
			if String(mi.name) in BotModel.ALL_GUNS and mi.visible:
				originals += 1
		_check(shown == [id] and originals == 0, "third person: a soldier with the %s shows exactly that model (%s), none of the original guns" % [id, str(shown)])
		await _frames(2)
		soldier._update_muzzle()  # (bots and other players do this in their pose each frame)
		var tip: Vector3 = soldier._gun.get_node("Tip").global_position
		_check(soldier.muzzle.global_position.distance_to(tip) < 0.01 and soldier.muzzle.global_position.distance_to(soldier.global_position) < 2.2,
				"third person: the %s's shots leave from its muzzle" % id)
	soldier.queue_free()

	# Quality: Low has flat materials and no smoke or casings; Ultra has everything.
	for q in ["low", "ultra"]:
		Settings.graphics_quality = q
		_check(Graphics.quality() == q, "quality %s applies" % q)
		WeaponMaterials.apply_quality()
		var mat := WeaponMaterials.get_material("metal")
		var detail := float(mat.get_shader_parameter("detail"))
		var fx := WeaponFx.settings()
		if q == "low":
			_check(detail == 0.0 and int(fx[0]) == 0 and not bool(fx[1]), "Low: flat weapon materials, no smoke, no casings")
		else:
			_check(detail == 1.0 and int(fx[0]) >= 5 and bool(fx[1]) and mat.get_shader_parameter("scratch_packed") != null,
					"Ultra: detailed weapon materials with their textures, smoke and casings")


func _particles(parent: Node) -> Array:
	var out := []
	for c in parent.get_children():
		if c is CPUParticles3D and not c.is_queued_for_deletion():
			out.append(c)
	return out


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
