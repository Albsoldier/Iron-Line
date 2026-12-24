## Attachment screenshots (Phase 16). Needs a renderer (not --headless); run with
## --fixed-fps 60:
##   godot --path game --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 60 \
##     --script res://tools/attachment_shots.gd -- --out=<dir> [--quality=high] [--only=studio,aim,third,panel]
## - studio: every attachment on every weapon it fits (<weapon>__<attachment>.png), and
##   each weapon with its defaults (<weapon>__default.png);
## - aim: first person, aimed, with each optic a weapon can take (aim_<weapon>__<optic>.png);
## - third: a soldier holding each weapon with a full configuration (third_<weapon>.png);
## - panel: the development panel on the training ground (panel.png).
## Writes nothing to the player's files.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const WeaponVisuals := preload("res://scripts/weapons/weapon_visuals.gd")
const AttachmentCatalog := preload("res://scripts/weapons/attachment_catalog.gd")
const AttachmentDef := preload("res://scripts/weapons/attachment_def.gd")
const AttachmentManager := preload("res://scripts/weapons/attachment_manager.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const IDS := ["rifle", "smg", "shotgun", "sniper", "pistol", "launcher"]
## A full configuration per weapon, for the third-person shots.
const FULL := {
	"rifle": {"optic": "holo", "underbarrel": "vertical_grip", "muzzle": "suppressor", "magazine": "mag_extended", "stock": "skeleton_stock"},
	"smg": {"optic": "reflex_mini", "underbarrel": "tac_light", "muzzle": "compensator", "magazine": "mag_polymer", "stock": "skeleton_stock"},
	"shotgun": {"optic": "red_dot", "underbarrel": "tac_light"},
	"sniper": {"muzzle": "suppressor", "stock": "precision_stock"},
	"pistol": {"optic": "reflex_mini", "underbarrel": "tac_light", "muzzle": "suppressor"},
	"launcher": {},
}

var out := "user://attachment_shots"
var parts := ["studio", "aim", "third", "panel"]
## --weapons=a,b: only these weapons (Phase 18: any of WeaponDesigns.IDS).
var ids: Array = IDS.duplicate()
## --defaults-only: the studio shoots each weapon once, with its default attachments.
var defaults_only := false
var main


func _initialize() -> void:
	Settings.file = "user://shots_attachment_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://shots_attachment_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--quality="):
			Settings.graphics_quality = a.get_slice("=", 1)
		elif a.begins_with("--fov="):
			Settings.fov = float(a.get_slice("=", 1))
		elif a.begins_with("--only="):
			parts = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--weapons="):
			ids = Array(a.get_slice("=", 1).split(","))
		elif a == "--defaults-only":
			defaults_only = true
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _shot(name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	if "studio" in parts:
		await _studio()
	if "aim" in parts or "third" in parts or "panel" in parts:
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		for i in 10:
			await process_frame
		main.start_playing()
		paused = false
	if "aim" in parts:
		await _aim()
	if "third" in parts:
		await _third()
	if "panel" in parts:
		await _panel()
	if "select" in parts:
		await _select()
	quit(0)


func _studio() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.32, 0.33, 0.34)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.56, 0.58)
	env.environment.ambient_light_energy = 0.6
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	stage.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-40), deg_to_rad(-35), 0)
	key.light_energy = 1.3
	stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-15), deg_to_rad(140), 0)
	fill.light_energy = 0.45
	stage.add_child(fill)
	var cam := Camera3D.new()
	cam.fov = 30.0
	stage.add_child(cam)
	cam.make_current()
	for id in ids:
		var shots := [["default", {}]]
		for att in ([] if defaults_only else AttachmentCatalog.all_ids()):
			var d = AttachmentCatalog.get_def(att)
			if AttachmentCatalog.compatible(id, att) and att != AttachmentCatalog.default_id(id, d.category):
				shots.append([att, {d.category: att}])
		for s in shots:
			var m := WeaponVisuals.build(id, 1, s[1])
			stage.add_child(m)
			var box := WeaponVisuals.bounds(id, 1)
			var c := box.get_center()
			var size := box.size.length()
			cam.look_at_from_position(c + Vector3(size * 1.35, size * 0.45, -size * 0.9), c)
			await _shot("%s__%s" % [id, s[0]])
			m.queue_free()
	stage.queue_free()
	await process_frame


func _aim() -> void:
	var p = main.player
	p.global_position = Vector3(0, 0, 6)
	p.rotation.y = 0.0
	# (The HUD stays: it draws the scope, and aimed shots check the crosshair is gone.)
	main.hud.visible = true
	for id in ids:
		p.arsenal.give(id)
	p.weapon.scripted = true
	for id in ids:
		p.arsenal.equip(p.arsenal.slot_index(id))
		if defaults_only:
			# (Phase 18) from the hip, with the arms, then aimed with the default sight.
			p.weapon.aim_held = false
			for i in 40:
				await physics_frame
			await _shot("hip_%s" % id)
		var optics: Array = AttachmentCatalog.choices(id, "optic") + [""] if AttachmentCatalog.categories(id).has("optic") else [""]
		if defaults_only:
			optics = [AttachmentCatalog.default_id(id, "optic")]
		for optic in optics:
			if optic == "":
				p.attachments.unequip(id, "optic")
			else:
				p.attachments.equip(id, optic)
			p.weapon.aim_held = true
			for i in 50:
				await physics_frame
			await _shot("aim_%s__%s" % [id, optic if optic != "" else "none"])
		p.attachments.reset(id)
		p.weapon.aim_held = false
	main.hud.visible = true


func _third() -> void:
	main.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 35.0
	main.add_child(cam)
	cam.make_current()
	var manager := AttachmentManager.new()
	manager.load_configs(FULL)
	var soldier := BotModel.new()
	main.level.add_child(soldier)
	soldier.build(1, "rifle", manager)
	soldier.global_position = main.player.global_position + Vector3(0, 0, 4)
	soldier.global_position.y = main.player.global_position.y
	for id in ids:
		soldier.set_weapon(id)
		for i in 20:
			await physics_frame
		cam.look_at_from_position(soldier.global_position + Vector3(2.3, 1.5, -1.2), soldier.global_position + Vector3(0, 1.05, -0.2))
		await _shot("third_%s" % id)
	soldier.queue_free()
	cam.queue_free()
	main.hud.visible = true


## The weapon selection screen (Phase 18), from the main menu: all weapons, then a few
## categories, each with a different weapon selected.
func _select() -> void:
	if main == null:
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		for i in 10:
			await process_frame
	var hud = main.hud
	hud.open_weapon_select()
	for i in 10:
		await process_frame
	var ws = hud.weapon_select
	for v in [["", "ar_battle"], ["assault", "ar_bullpup"], ["lmg", "lmg_anvil"], ["dmr", "dmr_warden"], ["sniper", "sniper_breaker"],
			["shotgun", "shotgun_riot"], ["pistol", "pistol_magnum"], ["smg", "smg_wasp"]]:
		ws.set_filter(v[0])
		ws.select(v[1])
		for i in 30:
			await process_frame
		await _shot("select_%s" % (v[0] if v[0] != "" else "all"))
	hud.show_menu_page("single")
	for i in 6:
		await process_frame
	await _shot("select_menu_row")


func _panel() -> void:
	main.player.camera.make_current()
	main.hud.visible = true
	main.player.attachments.equip("rifle", "holo")
	main.player.attachments.equip("rifle", "suppressor")
	main.player.arsenal.equip(main.player.arsenal.slot_index("rifle"))
	main.open_attachment_panel()
	for i in 10:
		await physics_frame
	main.attachment_panel.set_aim_preview(true)  # (Phase 17: the aimed view behind the panel)
	for i in 40:
		await physics_frame
	await _shot("panel")
	main.attachment_panel.set_aim_preview(false)
	main.close_attachment_panel()
