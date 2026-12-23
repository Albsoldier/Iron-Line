## Release-candidate checks (Phase 14), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/release_test.gd
## - Startup: the game starts at the main menu with a profile, and the version is
##   three numbers (what the launcher and the Windows build require).
## - Resource cleanup: back at the menu after a match, no match node is left (bots,
##   match rules, the arena), and the upgraded look's caches hold only the map being
##   played (Phase 14: they used to keep every map's textures).
## - Repeated matches: 9 matches on every map and team mode, back to the menu each
##   time; objects, nodes and resources at the menu stay flat, with no orphan nodes.
## - Graphics presets: each quality applies (MSAA, anisotropic filtering, shadows) and
##   is saved and loaded again.
## Prints "  ok   ..." or "  FAIL ..." per check; CI fails on any FAIL line.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Graphics := preload("res://scripts/graphics.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	Settings.file = "user://test_release_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.file))
	Profile.file = "user://test_release_profile.json"
	for ext in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.file + ext))
	create_timer(900.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	_startup()
	_texture_imports()
	await _cleanup()
	await _cycles()
	await _presets()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("RELEASE TEST FAILED")
		quit(1)
	else:
		print("release test passed: %d checks" % _count)
		quit(0)


func _startup() -> void:
	var v := String(ProjectSettings.get_setting("application/config/version", ""))
	var parts := v.split(".")
	_check(parts.size() == 3 and Array(parts).all(func(p: String) -> bool: return p.is_valid_int() and (p == "0" or not p.begins_with("0"))),
			"the version is MAJOR.MINOR.PATCH (%s)" % v)
	_check(main.mode == "range" and main.hud.menu_page != "" and main.profile != null, "the game starts at the main menu with a profile")
	_check(main.skirmish == null and main.player != null, "no match runs at the menu (the training ground waits behind it)")


## The Windows-only textures (environment, nature and prop models) are GPU-compressed
## with mipmaps (Phase 14): imported uncompressed, they took several times the video
## memory and shimmered in the distance. Normal maps use two-channel compression.
func _texture_imports() -> void:
	var bad: Array = []
	var total := 0
	for dir in ["res://textures/env_hq", "res://models/nature_hq", "res://assets/weapons/textures_hq"] + _subdirs("res://models/props_hq", "textures"):
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".import"):
				continue
			var text := FileAccess.get_file_as_string(dir.path_join(f))
			if not text.contains('importer="texture"'):
				continue
			total += 1
			var normal := f.contains("_normal") or f.contains("_nor_gl")
			if not (text.contains("compress/mode=2") and text.contains("mipmaps/generate=true")
					and text.contains("compress/normal_map=%d" % (1 if normal else 2))):
				bad.append(f)
	_check(total >= 70 and bad.is_empty(), "the %d Windows-only textures are GPU-compressed with mipmaps (not: %s)" % [total, str(bad)])
	# The nature models use their extracted, committed texture files (compressed as
	# above), not copies embedded in the model (uncompressed): a fresh checkout must
	# build the same game as this one.
	var embedded: Array = []
	for f in DirAccess.get_files_at("res://models/nature_hq"):
		if not f.ends_with(".glb"):
			continue
		var n: Node = (load("res://models/nature_hq/" + f) as PackedScene).instantiate()
		for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var m := mi.get_active_material(i) as BaseMaterial3D
				if m != null and m.albedo_texture != null and not m.albedo_texture.resource_path.get_file().ends_with((".jpg")) \
						and not m.albedo_texture.resource_path.get_file().ends_with(".png"):
					embedded.append(f)
		n.free()
	_check(embedded.is_empty(), "the nature models use their committed texture files, not embedded copies (%s)" % str(embedded))


func _subdirs(root_dir: String, leaf: String) -> Array:
	var out: Array = []
	for d in DirAccess.get_directories_at(root_dir):
		out.append(root_dir.path_join(d).path_join(leaf))
	return out


func _cleanup() -> void:
	for id in ["woodland", "industrial", "compound"]:
		main.play_match({"mode": "dom", "map": id, "allies": 3, "enemies": 4, "difficulty": "normal", "countdown": 0})
		await _frames(60)
		_check(main.skirmish != null and main.level.map_id == id, "%s: the match runs" % id)
		var others: Array = MapCatalog.ORDER.filter(func(m: String) -> bool: return m != id)
		var foreign: Array = []
		var own := {}
		for p in EnvironmentKit.asset_paths(id):
			own[p] = true
		for p in EnvironmentKit._scenes:
			if not own.has(p):
				foreign.append(p)
		for key: String in EnvironmentKit._mats:
			var kind := key.get_slice("/", 1)
			if kind != "_rock" and kind not in EnvironmentKit.MAP_KINDS.get(id, []):
				foreign.append(key)
		_check(foreign.is_empty() and (id == "compound" or EnvironmentKit._terrains.is_empty()),
				"%s: the look's caches hold only this map's assets (from %s: %s)" % [id, ", ".join(others), str(foreign)])
		# Every block kind the map uses is in its asset list, so its look loads in the
		# background, never mid-match.
		var used := {}
		for mi: MeshInstance3D in main.level.find_children("*", "MeshInstance3D", true, false):
			var m := mi.material_override
			if m != null and EnvironmentKit.KINDS.has(String(m.resource_name)):
				used[String(m.resource_name)] = true
		var missing: Array = used.keys().filter(func(k: String) -> bool: return k not in EnvironmentKit.MAP_KINDS.get(id, []))
		_check(missing.is_empty(), "%s: every material kind it uses is preloaded (missing: %s)" % [id, str(missing)])
		# Pausing to the menu keeps the match (Continue)...
		main.back_to_menu()
		await _frames(5)
		_check(main.skirmish != null and main.level.map_id == id, "%s: the pause menu's Main Menu keeps the match for Continue" % id)
		# ...leaving it (Leave match), or finishing it, frees it.
		if id == "woodland":
			main.started = false  # (what Leave match does)
		else:
			main.skirmish._end("time")
			await _frames(5)
		main.back_to_menu()
		await _frames(10)
		var bots: int = root.find_children("Bot_*", "CharacterBody3D", true, false).size()
		_check(main.skirmish == null and bots == 0 and main.level.get_script().resource_path.ends_with("range_level.gd"),
				"%s: after %s, back at the menu the match is gone (bots left: %d)" % [id, "leaving" if id == "woodland" else "the end", bots])


func _cycles() -> void:
	var samples: Array = []
	for c in 9:
		var id: String = MapCatalog.ORDER[c % 3]
		# Each map always with the same mode, so its three visits are alike: the Compound
		# team deathmatch, the Industrial District Domination, the Woodland free-for-all.
		main.play_match({"mode": ["tdm", "dom", "ffa"][c % 3], "map": id, "allies": 4, "enemies": 5, "ffa_bots": 7,
				"difficulty": "hard", "countdown": 0, "score_limit": 500, "time_limit": 900})
		main.start_playing()
		paused = false
		await _frames(60 * 4)
		main.started = false  # (leave it: freed at the menu)
		main.back_to_menu()
		await _frames(20)
		# Wait for the look's background loads to finish (their resources count while
		# they load), so samples compare like with like.
		var waited := 0
		while waited < 600 and EnvironmentKit._requested.keys().any(func(p: String) -> bool:
				return ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_IN_PROGRESS):
			await process_frame
			waited += 1
		await _frames(70)  # (main.gd collects finished background loads once a second)
		if OS.get_environment("RELEASE_TEST_VERBOSE") != "":
			var trace := []
			for k in 6:
				trace.append(int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)))
				await _frames(60)
			print("  ..   cycle %d (%s): resources over 5 s at the menu: %s" % [c + 1, id, str(trace)])
		samples.append({"objects": Performance.get_monitor(Performance.OBJECT_COUNT), "nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), "resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)})
	if OS.get_environment("RELEASE_TEST_VERBOSE") != "":
		for i in samples.size():
			print("  ..   cycle %d: objects %d, nodes %d, resources %d" % [i + 1, int(samples[i].objects), int(samples[i].nodes), int(samples[i].resources)])
	# Compare the same map's visits (cycles 1, 4, 7 are all the Compound...).
	var grow_obj := 0
	var grow_nodes := 0
	var grow_res := 0
	for i in 3:
		grow_obj = maxi(grow_obj, int(samples[i + 6].objects - samples[i].objects))
		grow_nodes = maxi(grow_nodes, int(samples[i + 6].nodes - samples[i].nodes))
		grow_res = maxi(grow_res, int(samples[i + 6].resources - samples[i].resources))
	_check(samples.all(func(s: Dictionary) -> bool: return int(s.orphans) == 0), "no orphan nodes at the menu after any of 9 matches")
	_check(grow_nodes <= 20 and grow_obj <= 150, "nodes and objects at the menu stay flat over 9 matches (at most +%d nodes, +%d objects)" % [grow_nodes, grow_obj])
	# (Before main.gd collected finished background loads, a map you had left could
	# keep 25 to 80 resources in the loader until the next map loaded.)
	_check(grow_res <= 5, "resources at the menu stay flat (at most +%d)" % grow_res)


func _presets() -> void:
	var expect := {"low": [Viewport.MSAA_DISABLED, Viewport.ANISOTROPY_2X], "medium": [Viewport.MSAA_2X, Viewport.ANISOTROPY_4X],
			"high": [Viewport.MSAA_4X, Viewport.ANISOTROPY_8X], "ultra": [Viewport.MSAA_8X, Viewport.ANISOTROPY_16X]}
	for q in Graphics.qualities():
		Settings.graphics_quality = q
		main.apply_graphics()
		var vp := root.get_viewport()
		var p: Dictionary = Graphics.preset()
		_check(vp.msaa_3d == expect[q][0] and vp.anisotropic_filtering_level == expect[q][1]
				and is_equal_approx(main.sun.directional_shadow_max_distance, float(p.shadow_distance)),
				"%s: applies MSAA, anisotropic filtering %dx and %.0f m of shadows" % [q, 1 << int(vp.anisotropic_filtering_level), main.sun.directional_shadow_max_distance])
		Settings.save_settings()
		Settings.graphics_quality = ""
		Settings.load_settings()
		_check(Settings.graphics_quality == q, "%s: saved and loaded again" % q)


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
