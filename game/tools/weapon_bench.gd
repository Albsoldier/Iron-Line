## First-person weapon benchmark (Phase 15), for before-and-after comparisons. Needs a
## renderer (not --headless):
##   godot --path game --rendering-driver opengl3 --resolution 1280x720 \
##     --script res://tools/weapon_bench.gd -- [--quality=high] [--frames=120]
## On the shooting range, with the player's view:
## 1. Each weapon held, at the hip and aimed: frame time, draw calls, primitives.
## 2. Continuous fire (the K5, full auto, 180 frames): frame time and the effects alive.
## 3. Switching through all six weapons, and a reload: frame time.
## 4. The weapons' build time (the first time each is made, then cached).
## 5. (Phase 16) With --attachments=full every weapon wears a full configuration, and
##    the time to change configurations is measured (first time, then cached).
## Prints one line per case. Writes nothing to the player's files.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const WeaponModels := preload("res://scripts/weapon_models.gd")

const IDS := ["rifle", "smg", "shotgun", "sniper", "pistol", "launcher"]
## --weapons=a,b: measure these instead (Phase 18: any of WeaponDesigns.IDS).
var ids: Array = IDS.duplicate()

var main
var frames := 120
var full_attachments := false
## A full configuration per weapon (as tools/attachment_shots.gd).
const FULL := {
	"rifle": {"optic": "holo", "underbarrel": "vertical_grip", "muzzle": "suppressor", "magazine": "mag_extended", "stock": "skeleton_stock", "cosmetic": "sling_mount"},
	"smg": {"optic": "reflex_mini", "underbarrel": "tac_light", "muzzle": "compensator", "magazine": "mag_polymer", "stock": "skeleton_stock"},
	"shotgun": {"optic": "red_dot", "underbarrel": "tac_light"},
	"sniper": {"muzzle": "suppressor", "stock": "precision_stock"},
	"pistol": {"optic": "reflex_mini", "underbarrel": "tac_light", "muzzle": "suppressor"},
}


func _initialize() -> void:
	Settings.file = "user://bench_weapon_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://bench_weapon_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quality="):
			Settings.graphics_quality = a.get_slice("=", 1)
		elif a == "--attachments=full":
			full_attachments = true
		elif a.begins_with("--weapons="):
			ids = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--frames="):
			frames = int(a.get_slice("=", 1))
	_run.call_deferred()


func _run() -> void:
	# 4 first: the cold build, before anything has built a weapon.
	var t := Time.get_ticks_usec()
	for id in ids:
		var m: Node3D = WeaponModels.build(id, true)
		m.free()
	print("BENCH build all %d (cold, with arms): %.1f ms" % [ids.size(), (Time.get_ticks_usec() - t) / 1000.0])
	t = Time.get_ticks_usec()
	for id in ids:
		var m: Node3D = WeaponModels.build(id, true)
		m.free()
	print("BENCH build all %d (cached): %.1f ms" % [ids.size(), (Time.get_ticks_usec() - t) / 1000.0])

	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	main.start_playing()
	paused = false
	if main.has_method("apply_graphics"):
		main.apply_graphics()
	var p = main.player
	p.global_position = Vector3(0, 0, 6)
	p.rotation.y = 0.0
	for id in ids:
		p.arsenal.give(id)
	p.weapon.scripted = true
	if full_attachments:
		var WeaponVisuals = load("res://scripts/weapons/weapon_visuals.gd")
		var t0 := Time.get_ticks_usec()
		p.attachments.load_configs(FULL)
		print("BENCH apply full configurations to six first-person weapons (first time): %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
		p.attachments.reset_all()
		t0 = Time.get_ticks_usec()
		p.attachments.load_configs(FULL)
		print("BENCH the same again (cached parts): %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
		t0 = Time.get_ticks_usec()
		for id in FULL:
			WeaponVisuals.build(id, 0, FULL[id]).free()
		print("BENCH third-person merged meshes for five configurations (first time): %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	for id in ids:
		p.arsenal.equip(p.arsenal.slot_index(id))
		p.weapon.aim_held = false
		await _settle()
		_report("%-8s hip" % id, await _measure(frames))
		p.weapon.aim_held = true
		await _settle()
		_report("%-8s aimed" % id, await _measure(frames))
		p.weapon.aim_held = false

	# Continuous fire with the K5 (full auto).
	p.arsenal.equip(p.arsenal.slot_index("smg"))
	await _settle()
	var shots_before: int = p.weapon.shots_fired
	p.weapon.trigger_held = true
	var peak := [0]
	var res := await _measure(180, func() -> void:
		var n := 0
		for c in p.get_parent().get_children():
			if c is CPUParticles3D:
				n += 1
		peak[0] = maxi(peak[0], n)
		# Keep the magazine from running dry (the frame time is what's measured).
		var slot: Dictionary = p.arsenal.slots[p.arsenal.current]
		slot.mag = maxi(int(slot.mag), 5))
	p.weapon.trigger_held = false
	_report("continuous fire (K5, 180 frames, %d shots, peak %d effects)" % [p.weapon.shots_fired - shots_before, peak[0]], res)

	# Switching through all six, twice.
	var times: Array[float] = []
	for round in 2:
		for id in ids:
			p.arsenal.equip(p.arsenal.slot_index(id))
			var r := await _measure(20)
			times.append(float(r.avg))
	var avg := 0.0
	for x in times:
		avg += x
	print("BENCH switching (%d changes) | frame ms avg %.2f | worst case avg %.2f" % [times.size(), avg / times.size(), times.max()])

	# A reload.
	p.arsenal.equip(p.arsenal.slot_index("rifle"))
	await _settle()
	var slot2: Dictionary = p.arsenal.slots[p.arsenal.current]
	slot2.mag = 1
	p.weapon.reload()
	_report("reload (AR-7)", await _measure(90))
	print("BENCH done")
	quit(0)


func _settle() -> void:
	for i in 40:
		await process_frame


## Frame time (ms; average, 95th percentile), draw calls and primitives over n frames.
func _measure(n: int, each := Callable()) -> Dictionary:
	var ft: Array[float] = []
	var draws := 0.0
	var prims := 0.0
	var last := Time.get_ticks_usec()
	for i in n:
		await process_frame
		var now := Time.get_ticks_usec()
		ft.append((now - last) / 1000.0)
		last = now
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		if each.is_valid():
			each.call()
	ft.sort()
	var sum := 0.0
	for x in ft:
		sum += x
	return {"avg": sum / n, "p95": ft[int(n * 0.95)], "draws": draws / n, "prims": prims / n,
			"vram": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0}


func _report(what: String, r: Dictionary) -> void:
	print("BENCH %s | frame ms avg %.2f p95 %.2f | draw calls %.0f | primitives %.0f | VRAM %.1f MB" % [what, r.avg, r.p95, r.draws, r.prims, r.vram])
