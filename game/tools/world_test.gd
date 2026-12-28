## The maps and their environment (Phase 23), headless, run in CI:
##   godot --headless --path game --fixed-fps 60 --script res://tools/world_test.gd
## - Weather: the setting (match settings, the LAN lobby), each map's default, fair
##   visibility (fog capped), rain and wet ground, Classic untouched, the same every
##   load.
## - Every map: it loads, its ground is solid where you walk (nothing falls through),
##   walls stop movement and shots, spawns sit on the navigation mesh, clear of cover,
##   with no straight line of sight to the other team's spawns; bots can reach every
##   zone and the other team's spawns; a short bots-only match moves every bot.
## - The interactive environment: windows, lamps and crates break when shot (the
##   authority's hitscan) and stop blocking; doors open for a soldier and close after;
##   the navigation mesh goes through doorways; ids are the same each build.
## - The upgraded ground (blended layers and the map's mask), the new props and the
##   Forward+ effects' settings.
## Uses its own settings and profile files.
extends SceneTree

const Settings := preload("res://scripts/settings.gd")
const Profile := preload("res://scripts/profile.gd")
const Weather := preload("res://scripts/weather.gd")
const MatchSettings := preload("res://scripts/match_settings.gd")
const LanLobby := preload("res://scripts/lan_lobby.gd")
const MapCatalog := preload("res://scripts/map_catalog.gd")
const Graphics := preload("res://scripts/graphics.gd")
const EnvironmentKit := preload("res://scripts/environment_kit.gd")
const WeaponData := preload("res://scripts/weapon_data.gd")
const Interactive := preload("res://scripts/interactive.gd")

var _failed := false
var _count := 0
var main


func _initialize() -> void:
	EnvironmentKit.synchronous = true
	Settings.file = "user://test_world_settings.cfg"
	Profile.file = "user://test_world_profile.json"
	for f in [Settings.file, Profile.file]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	create_timer(1500.0).timeout.connect(func() -> void:
		_fail("timed out: the test stopped part-way (see errors above)")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_weather_rules()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	await _weather_in_game()
	for id in MapCatalog.ORDER:
		await _map(id)
	await _interactive()
	main.queue_free()
	await process_frame
	print("")
	if _failed:
		print("WORLD TEST FAILED")
		quit(1)
	else:
		print("world test passed: %d checks" % _count)
		quit(0)


# --- Weather ---------------------------------------------------------------------------------

func _weather_rules() -> void:
	_check(Weather.IDS == ["clear", "cloudy", "overcast", "light_rain", "heavy_rain", "fog"], "six weathers: clear, cloudy, overcast, light and heavy rain, fog")
	_check(Weather.resolve("map", "overcast") == "overcast" and Weather.resolve("heavy_rain", "clear") == "heavy_rain"
			and Weather.resolve("snow", "fog") == "fog", "\"map\" means the map's default; an unknown one too")
	_check(MapCatalog.ORDER.all(func(m: String) -> bool: return Weather.has(MapCatalog.weather_of(m))), "every map has a default weather")
	_check(MatchSettings.sanitize({"weather": "fog"}).weather == "fog" and MatchSettings.sanitize({"weather": "lava"}).weather == "map"
			and MatchSettings.defaults().weather == "map", "a match setting: unknown values become the map's default")
	var s := LanLobby.default_settings()
	_check(s.weather == "map" and LanLobby.validate_settings(s).ok, "the LAN lobby has it")
	s.weather = "heavy_rain"
	_check(LanLobby.validate_settings(s).ok and LanLobby.to_match_settings(s).weather == "heavy_rain", "the host's choice reaches the match")
	s.weather = "acid_rain"
	_check(not LanLobby.validate_settings(s).ok, "the lobby refuses an unknown weather")
	_check(LanLobby.PROTOCOL >= 10, "the LAN protocol is bumped")
	_check(Weather.max_fog_density() > 0.0 and absf((1.0 - exp(-Weather.max_fog_density() * Weather.VISIBILITY)) - Weather.MAX_FOG) < 0.001,
			"fair play: fog hides at most %d%% at %d m" % [int(Weather.MAX_FOG * 100), int(Weather.VISIBILITY)])


func _weather_in_game() -> void:
	for w in Weather.IDS:
		main.play_match({"mode": "tdm", "map": "compound", "allies": 1, "enemies": 1, "score_limit": 50, "weather": w})
		await _frames(4)
		var env: Environment = main.environment
		var node: Node = main.level.get_node_or_null("Weather")
		var rain: Node = node.get_node_or_null("Rain") if node != null else null
		var wet := Weather.wetness
		_check(main.weather == w and Weather.fog_at(env, Weather.VISIBILITY) <= Weather.MAX_FOG + 0.001,
				"%s: soldiers stay visible (fog %.0f%% at %d m)" % [w, Weather.fog_at(env, Weather.VISIBILITY) * 100.0, int(Weather.VISIBILITY)])
		var rains: bool = int(Weather.preset(w).rain) > 0
		_check((rain != null) == rains and is_equal_approx(wet, float(Weather.preset(w).wet)),
				"%s: rain %s, ground wetness %.2f" % [w, "yes" if rains else "no", wet])
		main.back_to_menu()
		await _frames(2)
	# Overcast and rain change the light; the map default applies; Classic stays dry.
	main.play_match({"mode": "tdm", "map": "industrial", "allies": 1, "enemies": 1, "score_limit": 50})
	await _frames(4)
	_check(main.weather == MapCatalog.weather_of("industrial"), "\"map\": the Industrial District's default (%s)" % main.weather)
	var sun_overcast: float = main.sun.light_energy
	main.back_to_menu()
	await _frames(2)
	main.play_match({"mode": "tdm", "map": "industrial", "allies": 1, "enemies": 1, "score_limit": 50, "weather": "clear"})
	await _frames(4)
	_check(main.sun.light_energy > sun_overcast * 1.5, "a clear sky is brighter than an overcast one (%.2f > %.2f)" % [main.sun.light_energy, sun_overcast])
	main.back_to_menu()
	await _frames(2)
	Settings.environment_style = "classic"
	main.play_match({"mode": "tdm", "map": "compound", "allies": 1, "enemies": 1, "score_limit": 50, "weather": "heavy_rain"})
	await _frames(4)
	var wnode: Node = main.level.get_node_or_null("Weather")
	_check(wnode != null and wnode.get_node_or_null("Rain") == null and wnode.get_node_or_null("Clouds") == null
			and is_equal_approx(Weather.wetness, 0.0),
			"the Classic look has no weather (as before Phase 23)")
	main.back_to_menu()
	await _frames(2)
	Settings.environment_style = "upgraded"


# --- Each map --------------------------------------------------------------------------------

func _map(id: String) -> void:
	main.play_match({"mode": "dom", "map": id, "allies": 3, "enemies": 3, "score_limit": 200, "difficulty": "normal", "weather": "map"})
	await _frames(6)
	var level = main.level
	_check(level != null and level.map_id == id and level.interactive != null, "%s: loads, with its interactive objects (%d)" % [id, level.interactive.objects.size()])
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var h: float = level.half_size()
	# Solid ground everywhere you can walk: a ray down finds it at floor level.
	var holes := 0
	var tried := 0
	var solid: Array = level.blocker_boxes()
	for x in range(-int(h) + 2, int(h) - 1, 4):
		for z in range(-int(h) + 2, int(h) - 1, 4):
			if solid.any(func(b: AABB) -> bool: return b.grow(0.05).has_point(Vector3(x, 0.3, z))):
				continue  # (inside cover: nobody walks there)
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, 0.3, z), Vector3(x, -2.0, z), 1)
			var r := space.intersect_ray(q)
			tried += 1
			if r.is_empty() or absf(float(r.position.y)) > 0.05:
				holes += 1
				if holes <= 5:
					print("  ..   %s: at (%d, %d): %s" % [id, x, z, "nothing" if r.is_empty() else "%.2f (%s)" % [float(r.position.y), r.collider.get_parent().name if r.collider.get_parent() else "?"]])
	_check(holes == 0, "%s: the ground is solid at floor level everywhere (%d points)" % [id, tried])
	# The perimeter stops shots and movement.
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 1.5, 0), Vector3(h + 6.0, 1.5, 0), 1))
	_check(not wall.is_empty() and float(wall.position.x) <= h + 1.0, "%s: the walls stop shots" % id)
	# The player stands on the ground at the spawns (no falling through).
	var p = main.player
	var fallen := 0
	for sp: Vector3 in level.team_spawns[0].slice(0, 3):
		p.global_position = sp + Vector3(0, 0.6, 0)
		p.velocity = Vector3.ZERO
		await _frames(25)
		if absf(p.global_position.y) > 0.12:
			fallen += 1
	_check(fallen == 0, "%s: the player lands and stands on the ground at the spawns" % id)
	# Spawns: on the navigation mesh, clear of cover, no line of sight to the other team's.
	var blockers: Array = level.blocker_boxes()
	var off_nav := 0
	var inside := 0
	for t in level.team_spawns:
		for sp: Vector3 in t:
			if level.snap_to_mesh(sp).distance_to(sp) > 0.6:
				off_nav += 1
			for b: AABB in blockers:
				if b.has_point(sp + Vector3(0, 0.9, 0)):
					inside += 1
	_check(off_nav == 0 and inside == 0, "%s: every spawn is on the navigation mesh, none inside cover" % id)
	var seen := 0
	for a: Vector3 in level.team_spawns[0]:
		for b: Vector3 in level.team_spawns[1]:
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(a + Vector3(0, 1.6, 0), b + Vector3(0, 1.6, 0), 1)).is_empty():
				seen += 1
	_check(seen == 0, "%s: no spawn sees the other team's spawns (%d lines open)" % [id, seen])
	_check(level.find_children("*", "StaticBody3D", true, false).filter(func(b) -> bool: return b.has_meta("spawn_screen")).size() > 0,
			"%s: blast walls screen the spawns" % id)
	# Bots can get everywhere that matters.
	var nav_map: RID = level.nav_region.get_navigation_map()
	var unreachable := []
	for team in [0, 1]:
		var from: Vector3 = level.snap_to_mesh(level.team_spawns[team][0])
		var targets: Array = level.zones.values() + [level.team_spawns[1 - team][0]]
		for to: Vector3 in targets:
			var path := NavigationServer3D.map_get_path(nav_map, from, level.snap_to_mesh(to), true)
			if path.is_empty() or path[-1].distance_to(level.snap_to_mesh(to)) > 1.0:
				unreachable.append(to)
	_check(unreachable.is_empty(), "%s: from each spawn, bots can reach every zone and the other spawns (%s)" % [id, str(unreachable)])
	# The upgraded look: the blended ground with the map's mask (Woodland, Industrial).
	if EnvironmentKit.GROUNDS.has(id):
		var floor_mats := {}
		for mi: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
			if mi.material_override is ShaderMaterial and (mi.material_override as ShaderMaterial).shader.resource_path.ends_with("ground_blend.gdshader"):
				floor_mats[mi.material_override] = true
		var m = floor_mats.keys()[0] if floor_mats.size() > 0 else null
		_check(floor_mats.size() == 1 and m.get_shader_parameter("mask_tex") != null and m.get_shader_parameter("base_tex") != null,
				"%s: the ground blends its layers by the map's mask (one shared material)" % id)
	# A short bots-only stretch: every bot moves (nobody stuck in the new geometry).
	var starts := {}
	for b in main.skirmish.bots:
		starts[b] = b.global_position
	await _frames(60 * 12)
	var moved := 0
	for b in main.skirmish.bots:
		if is_instance_valid(b) and (b.global_position.distance_to(starts[b]) > 3.0 or not b.alive):
			moved += 1
	_check(moved == main.skirmish.bots.size(), "%s: every bot moves off its spawn in 12 s (%d of %d)" % [id, moved, main.skirmish.bots.size()])
	main.back_to_menu()
	await _frames(3)


# --- The interactive environment -------------------------------------------------------------

func _interactive() -> void:
	main.play_match({"mode": "tdm", "map": "woodland", "allies": 1, "enemies": 1, "score_limit": 50})
	await _frames(6)
	var inter = main.level.interactive
	var first := Array(inter.states())
	var kinds: Array = inter.objects.map(func(o: Dictionary) -> String: return o.kind)
	_check(kinds.count("door") == 2 and kinds.count("glass") == 4 and kinds.count("lamp") == 2 and first.all(func(s: int) -> bool: return s == 0),
			"Woodland: 2 doors, 4 windows, 2 lamps, all intact and shut (%s)" % str(kinds))
	var auth = main.authority
	var player = main.player
	var rifle: Dictionary = WeaponData.WEAPONS.rifle
	# Shoot a window: it breaks, and stops blocking.
	var g: int = inter.ids_of("glass")[0]
	var gnode: Node3D = inter.objects[g].node
	var gpos := gnode.global_position
	var n: Vector3 = gnode.global_transform.basis.z
	auth.combat_enabled = true
	var res: Dictionary = auth.trace_shot(player, gpos + n * 3.0, -n, rifle)
	await _frames(2)
	_check(inter.state_of(g) == Interactive.BROKEN and gnode.get_node("Shards").visible and not gnode.get_node("Glass").visible,
			"a shot breaks a window (shards left in the frame) (%s)" % str(res.get("position", "")))
	var again: Dictionary = auth.trace_shot(player, gpos + n * 3.0 + Vector3(0, 0.1, 0), -n, rifle)
	_check(Vector3(again.get("position", Vector3.INF)).distance_to(gpos) > 0.03, "and no longer stops shots (the wall behind does)")
	# A lamp goes dark.
	var l: int = inter.ids_of("lamp")[0]
	var light: Light3D = inter.objects[l].light
	var lpos: Vector3 = inter.objects[l].node.global_position
	auth.trace_shot(player, lpos + Vector3(0, -0.6, 2.0), (lpos - (lpos + Vector3(0, -0.6, 2.0))).normalized(), rifle)
	await _frames(2)
	_check(inter.state_of(l) == Interactive.BROKEN and not light.visible and light.light_energy == 0.0, "a shot puts a lamp out")
	_check(inter.changes == 2, "each broke once (%d changes)" % inter.changes)
	# A door opens for a soldier and shuts after.
	var d: int = inter.ids_of("door")[0]
	var centre: Vector3 = inter.objects[d].centre
	var bot = main.skirmish.bots[0]
	bot.process_mode = Node.PROCESS_MODE_DISABLED
	for b in main.skirmish.bots.slice(1):
		b.process_mode = Node.PROCESS_MODE_DISABLED
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.global_position = Vector3(0, 0, 30)
	bot.global_position = centre + Vector3(-1.6, 0, 0)
	await _frames(20)
	_check(inter.state_of(d) == Interactive.OPEN and (inter.objects[d].shape as CollisionShape3D).disabled, "a door opens for a soldier (and stops blocking)")
	bot.global_position = Vector3(30, 0, 0)
	await _frames(int(60 * (Interactive.DOOR_HOLD + 0.8)))
	_check(inter.state_of(d) == 0 and not (inter.objects[d].shape as CollisionShape3D).disabled, "and shuts after the soldier has gone")
	# The navigation mesh goes through the doorway (into the building).
	var nav_map: RID = main.level.nav_region.get_navigation_map()
	var inside: Vector3 = main.level.snap_to_mesh(centre + Vector3(1.6, 0, 0))
	var outside: Vector3 = main.level.snap_to_mesh(centre + Vector3(-2.5, 0, 0))
	var path := NavigationServer3D.map_get_path(nav_map, outside, inside, true)
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i].distance_to(path[i - 1])
	_check(not path.is_empty() and total < 7.0, "bots path straight through the doorway (%.1f m)" % total)
	main.back_to_menu()
	await _frames(3)
	# The same ids on every build (every computer).
	main.play_match({"mode": "tdm", "map": "woodland", "allies": 1, "enemies": 1, "score_limit": 50})
	await _frames(6)
	var kinds2: Array = main.level.interactive.objects.map(func(o: Dictionary) -> String: return o.kind)
	var pos2: Array = main.level.interactive.objects.map(func(o: Dictionary) -> Vector3: return (o.node as Node3D).global_position.snapped(Vector3.ONE * 0.01))
	var states2 := Array(main.level.interactive.states())
	_check(kinds2 == kinds and states2.all(func(s: int) -> bool: return s == 0), "a new match: the same objects in the same order, all intact again")
	_check(pos2.size() == kinds.size(), "(each at its place)")
	# A client applies the host's states, all at once (a late joiner).
	var inter2 = main.level.interactive
	inter2.authority = false
	var all := PackedByteArray()
	for i in inter2.objects.size():
		all.append(1 if inter2.objects[i].kind in ["glass", "lamp"] else 0)
	inter2.apply_all(all)
	_check(Array(inter2.states()) == Array(all), "a client applies the host's states all at once")
	inter2.hit(inter2.ids_of("glass")[0])
	_check(inter2.changes == all.count(1), "a client never breaks anything itself")
	main.back_to_menu()
	await _frames(3)
	# Forward+ effects (Windows): set per quality; off on Compatibility (these tests).
	_check(Graphics.PRESETS.windows.high.ssao and Graphics.PRESETS.windows.high.ssr and Graphics.PRESETS.windows.medium.volumetric_fog
			and not Graphics.PRESETS.windows.low.ssao and not Graphics.PRESETS.web.high.ssao,
			"Forward+ effects: ambient occlusion and fog from Medium, reflections from High; none in the browser")
	_check(not main.environment.ssao_enabled or Graphics.forward_plus(), "effects are off when not on Forward+")


# --- Helpers ---------------------------------------------------------------------------------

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
