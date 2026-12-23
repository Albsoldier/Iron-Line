## Weapon screenshots (Phase 15), for before-and-after comparisons:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/weapon_shots.gd -- --out=<folder> [--quality=high]
## For every weapon: the first-person model alone in a studio light (side and
## three-quarter views), the in-game first-person view at the hip and aimed (the
## training ground), and a soldier holding it (close-up). Also prints each model's
## bounds, muzzle and sight height. Writes nothing to the player's files.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const WeaponModels := preload("res://scripts/weapon_models.gd")
const BotModel := preload("res://scripts/bot_model.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")

var fit_check := false
var IDS := ["rifle", "smg", "shotgun", "sniper", "pistol", "launcher"]

var out := "user://weapon_shots"
var main


func _initialize() -> void:
	Settings.file = "user://weapon_shots_settings.cfg"
	Profile.file = "user://weapon_shots_profile.json"
	Settings.graphics_quality = "high"
	EnvironmentKit.synchronous = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a == "--fit-check":
			fit_check = true
		elif a.begins_with("--only="):
			IDS = a.get_slice("=", 1).split(",")
		elif a.begins_with("--quality="):
			Settings.graphics_quality = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _shot(name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	await _studio()
	await _first_person()
	await _third_person()
	quit(0)


## The model alone: a grey backdrop, a key light and a fill light.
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
	for id in IDS:
		var m: Node3D = WeaponModels.build(id)
		stage.add_child(m)
		var box := _bounds(m)
		var c := box.get_center()
		var size := maxf(box.size.z, box.size.y * 2.0)
		print("%-8s bounds %s  muzzle %s  sight %s" % [id, str(box), str(m.get_meta("muzzle", Vector3.ZERO)), str(m.get_meta("sight_height", "-"))])
		cam.look_at_from_position(c + Vector3(size * 1.9, 0.0, 0.0), c)
		await _shot("%s_side" % id)
		cam.look_at_from_position(c + Vector3(size * 1.35, size * 0.5, -size * 1.0), c)
		await _shot("%s_34" % id)
		m.queue_free()
	stage.queue_free()
	await process_frame


func _first_person() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	main.start_playing()
	paused = false
	var p = main.player
	p.global_position = Vector3(0, 0, 6)
	p.rotation.y = 0.0
	for id in IDS:
		p.arsenal.give(id)
		p.arsenal.equip(p.arsenal.slot_index(id))
		p.weapon.scripted = true  # (no input here: the script holds aim)
		p.weapon.aim_held = false
		for i in 60:
			await physics_frame
		await _shot("%s_fp_hip" % id)
		p.weapon.aim_held = true
		for i in 60:
			await physics_frame
		await _shot("%s_fp_aim" % id)
		p.weapon.aim_held = false
		for i in 40:
			await physics_frame
		# Firing, slowed down so the flash, smoke and casing are caught mid-air.
		# (physics_frame comes before the nodes' own physics step: hold the trigger for
		# two steps so the weapon sees it.)
		# (Run with --fixed-fps 60 so every frame is 1/60 s of game time.)
		main.hud.visible = false
		p.weapon.trigger_held = true
		await physics_frame
		await physics_frame  # (the weapon fired in the step before this resumed)
		Engine.time_scale = 0.0005
		p.weapon.trigger_held = false
		# The flash lasts 0.04 s, less than the frames _shot() waits for the picture:
		# keep it lit for the picture.
		p.weapon._flash_left = 1.0
		await _shot("%s_fp_fire" % id)
		p.weapon._flash_left = 0.0
		# A little later, in small steps of game time: the casing on its way, the smoke
		# spreading (for the shotgun and sniper, after the pump or bolt).
		Engine.time_scale = 1.0
		for i in 26 if id in ["shotgun", "sniper"] else 5:
			await process_frame
		Engine.time_scale = 0.0005
		await _shot("%s_fp_after" % id)
		main.hud.visible = true
		Engine.time_scale = 1.0
		for i in 30:
			await physics_frame
	main.hud.visible = false


## A soldier holding each weapon: a close-up from its right front.
func _third_person() -> void:
	main.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 35.0
	main.add_child(cam)
	cam.make_current()
	var soldier := BotModel.new()
	main.level.add_child(soldier)
	soldier.build(1, "rifle")
	# In the open, behind the firing line (the camera looks back at it).
	soldier.global_position = main.player.global_position + Vector3(0, 0, 4)
	soldier.global_position.y = main.player.global_position.y
	for id in IDS:
		soldier.set_weapon(id)
		for i in 20:
			await physics_frame
		cam.look_at_from_position(soldier.global_position + Vector3(2.3, 1.5, -1.2), soldier.global_position + Vector3(0, 1.05, -0.2))
		await _shot("%s_tp" % id)
		if fit_check:
			# The original gun mesh shown with ours, close up: they should overlap.
			var orig: MeshInstance3D = soldier.find_children(BotModel.GUN_MESHES[id], "MeshInstance3D", true, false)[0]
			orig.visible = true
			var c: Vector3 = orig.global_transform * orig.get_aabb().get_center()
			print("%s fit centre %s" % [id, str(c)])
			cam.look_at_from_position(c + Vector3(0.9, 0.2, -0.3), c)
			var ours: Node3D = soldier._gun
			ours.visible = false
			await _shot("%s_fit_a" % id)
			orig.visible = false
			ours.visible = true
			await _shot("%s_fit_b" % id)


func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box
