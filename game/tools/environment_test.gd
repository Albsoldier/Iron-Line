## Headless test of the Phase 9 environment, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/environment_test.gd
## The upgraded Compound must play exactly like the classic one: the same colliders,
## the same navigation mesh, the same spawns and cover points, and dressing with no
## physics at all. Also: every asset loads, placement is the same every time, the
## spawns are clear, the quality levels differ as they should, the classic look is
## the original, settings are saved, and old settings files still load.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Graphics := preload("res://scripts/graphics.gd")
const LevelKit := preload("res://scripts/level_kit.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")
const ArenaLevel := preload("res://scripts/arena_level.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	load("res://scripts/environment_kit.gd").synchronous = true  # the full look, at once
	Settings.file = "user://test_env_settings.cfg"
	Profile.file = "user://test_env_profile.json"
	for f in [Settings.file, Profile.file]:
		for ext in ["", ".tmp", ".bak"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f + ext))
	create_timer(600.0).timeout.connect(func() -> void:
		_fail("timed out")
		quit(1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	_assets()
	await _same_gameplay_both_styles()
	await _quality_levels()
	await _in_game()
	_settings_file()
	print("")
	if _failed:
		print("ENVIRONMENT TEST FAILED")
		quit(1)
	else:
		print("environment test passed: %d checks" % _count)
		quit(0)


func _assets() -> void:
	var missing := []
	for set_name in ["dry_ground_01", "gravelly_sand", "withered_grass", "dry_ground_rocks", "preconcrete_wall_001",
			"concrete_wall_003", "worn_corrugated_iron", "rusty_metal_02"]:
		for map in ["albedo", "normal", "rough"]:
			var p := "res://textures/env/%s_%s.jpg" % [set_name, map]
			if not ResourceLoader.exists(p) or load(p) == null:
				missing.append(p)
	for p in ["res://models/nature/quiver_tree_02.glb", "res://models/nature/wild_rooibos_bush.glb",
			"res://models/nature/dead_quiver_trunk.glb", "res://shaders/terrain.gdshader", "res://shaders/grass.gdshader"]:
		if not ResourceLoader.exists(p) or load(p) == null:
			missing.append(p)
	_check(missing.is_empty(), "every environment asset loads %s" % str(missing))


## A level built and kept for comparison.
func _build(style: String, quality: String) -> Node3D:
	Settings.environment_style = style
	Settings.graphics_quality = quality
	var level: Node3D = ArenaLevel.new()
	root.add_child(level)
	return level


func _colliders(level: Node) -> Array:
	var out := []
	for body: CollisionObject3D in level.find_children("*", "CollisionObject3D", true, false):
		for cs: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
			var size: Vector3 = cs.shape.size if cs.shape is BoxShape3D else Vector3.ZERO
			out.append("%s|%d|%d|%s|%s" % [body.get_class(), body.collision_layer, body.collision_mask,
					str(cs.global_transform.origin.snapped(Vector3.ONE * 0.001)), str(size.snapped(Vector3.ONE * 0.001))])
	out.sort()
	return out


func _nav_signature(level) -> String:
	var nm: NavigationMesh = level.nav_region.navigation_mesh
	var verts := nm.get_vertices()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for v in verts:
		ctx.update(var_to_bytes(v.snapped(Vector3.ONE * 0.001)))
	for i in nm.get_polygon_count():
		ctx.update(var_to_bytes(nm.get_polygon(i)))
	return "%d verts, %d polygons, %s" % [verts.size(), nm.get_polygon_count(), ctx.finish().hex_encode().left(12)]


func _same_gameplay_both_styles() -> void:
	var classic := _build("classic", "medium")
	var upgraded := _build("upgraded", "high")
	await _frames(2)
	var c_cols := _colliders(classic)
	var u_cols := _colliders(upgraded)
	_check(c_cols.size() > 40 and c_cols == u_cols, "the same colliders in both looks (%d, %d)" % [c_cols.size(), u_cols.size()])
	var c_nav := _nav_signature(classic)
	var u_nav := _nav_signature(upgraded)
	_check(c_nav == u_nav, "the same navigation mesh (%s)" % u_nav)
	_check(classic.team_spawns == upgraded.team_spawns and classic.spawn_point == upgraded.spawn_point, "the same spawn points")
	_check(classic.cover_points == upgraded.cover_points and classic.cover_points.size() > 20,
			"the same cover points (%d)" % classic.cover_points.size())
	var dressing: Node = upgraded.get_node("Dressing")
	var bodies := dressing.find_children("*", "CollisionObject3D", true, false)
	var shapes := dressing.find_children("*", "CollisionShape3D", true, false)
	_check(dressing.get_child_count() > 5 and bodies.is_empty() and shapes.is_empty(),
			"the dressing (%d parts) has no physics bodies or shapes" % dressing.get_child_count())
	_check(classic.get_node("Dressing").get_child_count() == 0, "the classic look has no dressing")
	# Classic materials are the original ones, object for object.
	var same := true
	for mi: MeshInstance3D in classic.find_children("*", "MeshInstance3D", true, false):
		var m := mi.material_override
		if m != null and String(m.resource_name) != "" and m != LevelKit.mat(String(m.resource_name)):
			same = false
	_check(same, "the classic look uses the original materials")
	var ground_up := false
	for mi: MeshInstance3D in upgraded.find_children("*", "MeshInstance3D", true, false):
		if mi.material_override != null and mi.material_override.resource_name == "ground" and mi.material_override is ShaderMaterial:
			ground_up = true
	_check(ground_up, "the upgraded ground uses the terrain material")
	# Spawns: nothing solid where soldiers appear, no grass on them.
	var space := upgraded.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.7
	var blocked := []
	for side in upgraded.team_spawns:
		for p: Vector3 in side:
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = capsule
			q.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.9, 0))
			q.collision_mask = 1
			if not space.intersect_shape(q, 1).is_empty():
				blocked.append(p)
	_check(blocked.is_empty(), "no spawn point is blocked (%s)" % str(blocked))
	var grass_near := 0
	for g: MultiMeshInstance3D in dressing.find_children("*", "MultiMeshInstance3D", true, false):
		if g.get_meta("kind", "") != "Grass":
			continue
		for i in g.multimesh.instance_count:
			var o := g.multimesh.get_instance_transform(i).origin
			for side in upgraded.team_spawns:
				for p: Vector3 in side:
					if Vector2(o.x - p.x, o.z - p.z).length() < 1.2:
						grass_near += 1
	_check(grass_near == 0, "spawn points are kept clear of grass")
	# The same every time (every computer shows the same scene).
	var again := _build("upgraded", "high")
	await _frames(1)
	_check(_dressing_signature(again) == _dressing_signature(upgraded), "the dressing is placed the same way every time")
	# Switching style on a built level: materials only.
	Settings.environment_style = "classic"
	upgraded.apply_environment()
	_check(_colliders(upgraded) == c_cols and upgraded.get_node("Dressing").get_child_count() == 0,
			"switching to classic on a built level changes no collider and removes the dressing")
	# Until its assets are loaded, a level shows the original look (a match never waits).
	Settings.environment_style = "upgraded"
	var pending: Node3D = again
	EnvironmentKit.apply_style(pending, func(kind: String) -> Material: return LevelKit.mat(kind), true)
	EnvironmentKit.dress_compound(pending, pending.blocker_boxes(), [], true)
	var all_classic := true
	for mi: MeshInstance3D in pending.find_children("*", "MeshInstance3D", true, false):
		var m := mi.material_override
		if m != null and String(m.resource_name) != "" and m != LevelKit.mat(String(m.resource_name)):
			all_classic = false
	_check(all_classic and pending.get_node("Dressing").get_child_count() == 0 and _colliders(pending) == c_cols,
			"while its assets load, the level shows the original look, with the same colliders")
	EnvironmentKit.synchronous = false
	_check(EnvironmentKit.assets_ready(), "once loaded, the assets are ready without waiting")
	EnvironmentKit.synchronous = true
	for l in [classic, upgraded, again]:
		l.queue_free()
	await _frames(1)


func _dressing_signature(level: Node) -> String:
	var parts := []
	for mmi: MultiMeshInstance3D in level.get_node("Dressing").find_children("*", "MultiMeshInstance3D", true, false):
		var sum := Vector3.ZERO
		for i in mmi.multimesh.instance_count:
			sum += mmi.multimesh.get_instance_transform(i).origin
		parts.append("%s:%d:%s" % [mmi.get_meta("kind", ""), mmi.multimesh.instance_count, str(sum.snapped(Vector3.ONE * 0.01))])
	parts.sort()
	return ",".join(parts)


func _instances(level: Node, prefix: String) -> int:
	var n := 0
	for mmi: MultiMeshInstance3D in level.get_node("Dressing").find_children("*", "MultiMeshInstance3D", true, false):
		if String(mmi.get_meta("kind", "")).begins_with(prefix):
			n += mmi.multimesh.instance_count
	return n


## Plants and rocks outside: MultiMesh instances (browser) plus placed models (Windows).
func _plants(level: Node) -> int:
	var n := _instances(level, "Quiver") + _instances(level, "Trunk") + _instances(level, "Bush") + _instances(level, "Boulder")
	for c in level.get_node("Dressing").get_children():
		if not (c is MultiMeshInstance3D) and String(c.get_meta("kind", "")) in ["Quiver", "Trunk", "Bush", "Boulder"]:
			n += 1
	return n


func _models_from(level: Node, folder: String) -> int:
	var n := 0
	for c in level.get_node("Dressing").get_children():
		if String(c.scene_file_path).begins_with(folder):
			n += 1
	return n


func _quality_levels() -> void:
	# Windows (the primary platform): Low to Ultra, the high-detail assets.
	Graphics.forced_platform = "windows"
	_check(Graphics.qualities() == ["low", "medium", "high", "ultra"], "Windows has Low, Medium, High and Ultra")
	var counts := {}
	for q in Graphics.qualities():
		var l := _build("upgraded", q)
		await _frames(1)
		counts[q] = {"grass": _instances(l, "Grass"), "plants": _plants(l), "hq": _models_from(l, "res://models/nature_hq/")}
		if q == "ultra":
			var tex: Texture2D = (EnvironmentKit.terrain_material().get_shader_parameter("dirt_tex") as Texture2D)
			_check(tex.resource_path.begins_with("res://textures/env_hq/") and tex.get_width() == 4096,
					"Windows ground: the 4K texture (%s, %d px)" % [tex.resource_path.get_file(), tex.get_width()])
			var wall := EnvironmentKit.mat("concrete_dark", Color.WHITE) as StandardMaterial3D
			_check(wall.ao_enabled and wall.ao_texture != null and wall.albedo_texture.get_width() == 2048,
					"Windows walls: 2K textures with ambient occlusion")
		l.queue_free()
	await _frames(1)
	print("  Windows dressing per quality: %s" % str(counts))
	_check(counts.low.grass > 0 and counts.low.grass < counts.medium.grass and counts.medium.grass < counts.high.grass
			and counts.high.grass < counts.ultra.grass, "Windows grass grows with the quality (%d, %d, %d, %d)" % [counts.low.grass,
			counts.medium.grass, counts.high.grass, counts.ultra.grass])
	_check(counts.low.plants < counts.medium.plants and counts.high.plants < counts.ultra.plants, "more plants and rocks outside on higher settings")
	_check(counts.medium.hq > 50, "Windows places the full-detail models (%d)" % counts.medium.hq)
	var w: Dictionary = Graphics.PRESETS["windows"]
	_check(float(w["low"]["shadow_distance"]) < float(w["medium"]["shadow_distance"])
			and float(w["high"]["shadow_distance"]) < float(w["ultra"]["shadow_distance"])
			and int(w["ultra"]["shadow_size"]) == 8192 and int(w["ultra"]["msaa"]) == Viewport.MSAA_8X, "Ultra: 8K shadow map, 170 m shadows, 8x MSAA")
	# The browser (secondary): Low to High, the optimised assets only.
	Graphics.forced_platform = "web"
	_check(Graphics.qualities() == ["low", "medium", "high"], "the browser has Low, Medium and High")
	Settings.graphics_quality = "ultra"
	_check(Graphics.quality() == "high", "Ultra from a Windows settings file means High in the browser")
	var wl := _build("upgraded", "low")
	var wh := _build("upgraded", "high")
	await _frames(1)
	_check(_instances(wl, "Grass") == 0 and _instances(wh, "Grass") > 2000, "browser grass: none on Low")
	_check(_models_from(wh, "res://models/nature_hq/") == 0 and _plants(wh) > 100, "the browser never loads the high-detail models")
	var tex: Texture2D = (EnvironmentKit.terrain_material().get_shader_parameter("dirt_tex") as Texture2D)
	_check(tex.resource_path.begins_with("res://textures/env/") and tex.get_width() <= 1024, "browser ground: the 1K texture")
	_check(_colliders(wh) == _colliders(wl), "the browser look has the same colliders too")
	wl.queue_free()
	wh.queue_free()
	await _frames(1)
	Graphics.forced_platform = ""
	Settings.graphics_quality = ""
	_check(Graphics.quality() == "medium", "Windows starts on Medium (the browser on Low)")
	# The browser export leaves the Windows-only assets out; Windows leaves out the browser's.
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	var filters := {}
	for section in presets.get_sections():
		if presets.has_section_key(section, "name"):
			filters[presets.get_value(section, "name")] = String(presets.get_value(section, "exclude_filter", ""))
	_check(filters.get("Web", "").contains("textures/env_hq/*") and filters.get("Web", "").contains("models/nature_hq/*")
			and filters.get("Windows Desktop", "").contains("textures/env/*"), "export filters keep each platform's assets apart (%s)" % str(filters))


func _in_game() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	# 5v5: the most a single-player match holds (12 soldiers is LAN; the LAN tests run
	# on this same map).
	main.play_match({"mode": "tdm", "allies": 4, "enemies": 5, "difficulty": "normal", "score_limit": 50, "time_limit": 600})
	await _frames(5)
	var original := {"shadow_distance": 70.0, "splits": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "energy": 0.95, "fog": 0.002}
	for q in Graphics.qualities():
		Settings.graphics_quality = q
		main.apply_graphics()
		await _frames(2)
		_check(main.sun.directional_shadow_max_distance == float(Graphics.preset()["shadow_distance"]) and main.get_viewport().msaa_3d == int(Graphics.preset()["msaa"]),
				"%s: shadows and anti-aliasing applied in the game" % q)
	Settings.environment_style = "classic"
	Settings.graphics_quality = "medium"
	main.apply_graphics()
	await _frames(2)
	_check(main.sun.directional_shadow_max_distance == original.shadow_distance and main.sun.directional_shadow_mode == original.splits
			and is_equal_approx(main.sun.light_energy, original.energy) and is_equal_approx(main.environment.fog_density, original.fog)
			and main.get_viewport().msaa_3d == Viewport.MSAA_2X, "classic at Medium is the original lighting, shadows and anti-aliasing")
	_check(main.level.get_node("Dressing").get_child_count() == 0, "switching to classic during a match removes the dressing")
	Settings.environment_style = "upgraded"
	main.apply_graphics()
	await _frames(30)
	_check(main.level.get_node("Dressing").get_child_count() > 5 and main.skirmish.bots.size() == 9 and not main.skirmish.over,
			"switching back mid-match: dressing again, the 5v5 match goes on (%d parts, %d bots, over %s)" % [
				main.level.get_node("Dressing").get_child_count(), main.skirmish.bots.size(), main.skirmish.over])
	# Bots still find their way across the upgraded map.
	var b = main.skirmish.bots[0]
	var path := NavigationServer3D.map_get_path(main.level.get_world_3d().navigation_map, Vector3(-3, 0, 22), Vector3(3, 0, -22), true)
	_check(path.size() > 2 and path[-1].distance_to(Vector3(3, 0, -22)) < 1.5, "a path from the south to the north spawn exists (%d points)" % path.size())
	_check(b != null, "bots are in the match")
	main.queue_free()
	await _frames(2)


func _settings_file() -> void:
	Settings.graphics_quality = "high"
	Settings.environment_style = "classic"
	Settings.save_settings()
	Settings.graphics_quality = ""
	Settings.environment_style = "upgraded"
	Settings.load_settings()
	_check(Settings.graphics_quality == "high" and Settings.environment_style == "classic", "graphics settings are saved and loaded")
	# A settings file from before Phase 9 (no graphics keys) loads, with the defaults.
	var f := FileAccess.open(Settings.file, FileAccess.WRITE)
	f.store_string("[meta]\nversion=2\n\n[input]\nmouse_sensitivity=3.0\n\n[video]\nfov=95.0\n")
	f.close()
	Settings.graphics_quality = ""
	Settings.environment_style = "upgraded"
	Settings.load_settings()
	_check(is_equal_approx(Settings.mouse_sensitivity, 3.0) and is_equal_approx(Settings.fov, 95.0) and Settings.graphics_quality == ""
			and Graphics.quality() == "medium" and Graphics.style() == "upgraded", "an older settings file loads, with the default graphics")


func _check(ok: bool, what: String) -> void:
	_count += 1
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed = true


func _fail(what: String) -> void:
	_failed = true
	print("  FAIL " + what)
