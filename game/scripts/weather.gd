## Weather (Phase 23): Clear, Cloudy, Overcast, Light rain, Heavy rain and Fog, applied
## on top of the map's own lighting (graphics.gd, then the map's adjust_atmosphere).
## A match's weather is a match setting ("weather", match_settings.gd): "map" means the
## map's default (map_catalog.gd "weather"). It is chosen before the match (the host
## chooses in LAN and sends it with the settings) and never changes during it, so
## every computer shows the same weather. Visual only: nothing here touches collision,
## damage, movement, bots or the network.
##
## What it changes:
## - sky: a cloud layer (a dome round the camera: clouds_dome.gdshader), the sky's
##   colours (greyer under cloud), the sun's strength and colour, ambient light;
## - fog: depth fog (both renderers), and volumetric fog on Forward+ (Windows, Medium
##   and up); capped so a soldier 40 m away is always seen (fair play: VISIBILITY);
## - rain: streaks round the camera (GPU particles), none while the camera is indoors
##   (the map's indoor_boxes);
## - wet ground: the global shader value "weather_wetness" (the terrain shader darkens
##   and smooths, with puddles) and the shared block materials (darker, smoother).
## Static: const Weather := preload("res://scripts/weather.gd")
extends RefCounted

const Graphics := preload("res://scripts/graphics.gd")

const IDS := ["clear", "cloudy", "overcast", "light_rain", "heavy_rain", "fog"]
const LABELS := {"map": "Map default", "clear": "Clear", "cloudy": "Cloudy", "overcast": "Overcast",
		"light_rain": "Light rain", "heavy_rain": "Heavy rain", "fog": "Fog"}
## What each weather sets. clouds: cover 0..1; dark: how grey the clouds are; sun:
## the sun's strength (x the map's); ambient: ambient light (x); sky_grey: how far the
## sky's colours go to grey; fog_add: extra depth fog density; vol_fog: volumetric
## fog density (Forward+); rain: drops per second (High quality); wet: wetness.
const PRESETS := {
	"clear": {"clouds": 0.12, "dark": 0.0, "sun": 1.0, "ambient": 1.0, "sky_grey": 0.0, "fog_add": 0.0, "vol_fog": 0.004, "rain": 0, "wet": 0.0},
	"cloudy": {"clouds": 0.5, "dark": 0.2, "sun": 0.85, "ambient": 1.05, "sky_grey": 0.25, "fog_add": 0.0005, "vol_fog": 0.006, "rain": 0, "wet": 0.0},
	"overcast": {"clouds": 0.92, "dark": 0.45, "sun": 0.38, "ambient": 1.35, "sky_grey": 0.7, "fog_add": 0.0015, "vol_fog": 0.01, "rain": 0, "wet": 0.15},
	"light_rain": {"clouds": 0.88, "dark": 0.5, "sun": 0.42, "ambient": 1.3, "sky_grey": 0.75, "fog_add": 0.003, "vol_fog": 0.014, "rain": 2500, "wet": 0.65},
	"heavy_rain": {"clouds": 1.0, "dark": 0.72, "sun": 0.28, "ambient": 1.25, "sky_grey": 0.85, "fog_add": 0.006, "vol_fog": 0.022, "rain": 7000, "wet": 1.0},
	"fog": {"clouds": 0.75, "dark": 0.3, "sun": 0.5, "ambient": 1.3, "sky_grey": 0.65, "fog_add": 0.011, "vol_fog": 0.03, "rain": 0, "wet": 0.25},
}
## Fair play: at this distance (m), depth fog hides at most MAX_FOG of a soldier.
const VISIBILITY := 40.0
const MAX_FOG := 0.4
## Rain by graphics quality (x the preset's drops).
const RAIN_SCALE := {"low": 0.35, "medium": 0.6, "high": 1.0, "ultra": 1.3}

static var current := "clear"
## The wetness last set (also the global shader value "weather_wetness").
static var wetness := 0.0


static func has(id: String) -> bool:
	return id in IDS


static func label(id: String) -> String:
	return String(LABELS.get(id, id.capitalize()))


## The weather a match uses: its setting, or the map's default for "map" (or an
## unknown value).
static func resolve(setting: String, map_default: String) -> String:
	if has(setting):
		return setting
	return map_default if has(map_default) else "clear"


static func preset(id: String) -> Dictionary:
	return PRESETS.get(id, PRESETS.clear)


## The densest depth fog allowed (exponential fog: 1 - exp(-density x distance)).
static func max_fog_density() -> float:
	return -log(1.0 - MAX_FOG) / VISIBILITY


## How much fog hides at `distance` with this environment's depth fog.
static func fog_at(env: Environment, distance: float) -> float:
	if not env.fog_enabled:
		return 0.0
	return 1.0 - exp(-env.fog_density * distance)


## Applies weather `id` to the environment and sun, after the map's own atmosphere.
## Classic style keeps the original look: no weather at all.
static func apply(env: Environment, sun: DirectionalLight3D, id: String) -> void:
	current = id if has(id) else "clear"
	var w := preset(current)
	var classic := Graphics.style() == "classic"
	if classic:
		w = PRESETS.clear
	var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
	if sky_mat != null and not classic:
		var grey := float(w.sky_grey)
		var g := Color(0.55, 0.57, 0.6)
		sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(g * 0.85, grey)
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(g * 1.1, grey)
		sky_mat.ground_horizon_color = sky_mat.ground_horizon_color.lerp(g, grey * 0.8)
		sky_mat.sun_curve = 0.15 if grey < 0.5 else 0.03
		sky_mat.sun_angle_max = sky_mat.sun_angle_max * (1.0 - 0.7 * grey)
	sun.light_energy *= float(w.sun)
	if float(w.sky_grey) > 0.5:
		sun.light_color = sun.light_color.lerp(Color(0.85, 0.88, 0.95), 0.5)
	env.ambient_light_energy *= float(w.ambient)
	env.fog_enabled = true
	var fog_col := Color(0.62, 0.64, 0.67) if float(w.sky_grey) > 0.4 else env.fog_light_color
	env.fog_light_color = env.fog_light_color.lerp(fog_col, clampf(float(w.sky_grey), 0.0, 1.0))
	env.fog_density = minf(env.fog_density + float(w.fog_add), max_fog_density())
	# Overcast light is soft: shadows fade (they stay for depth).
	sun.shadow_opacity = lerpf(1.0, 0.55, clampf(float(w.sky_grey), 0.0, 1.0))
	# Volumetric fog: Forward+ only (Windows, Medium and up).
	var vol: bool = Graphics.forward_plus() and Graphics.preset().get("volumetric_fog", false) and not classic
	env.volumetric_fog_enabled = vol
	if vol:
		env.volumetric_fog_density = float(w.vol_fog)
		env.volumetric_fog_albedo = env.fog_light_color
		env.volumetric_fog_length = 96.0
		env.volumetric_fog_anisotropy = 0.35
		env.volumetric_fog_sky_affect = 0.0
		env.volumetric_fog_ambient_inject = 0.6
	wetness = float(w.wet)
	RenderingServer.global_shader_parameter_set("weather_wetness", wetness)
	_wet_materials(float(w.wet))


## Wet surfaces: the shared block materials get darker and smoother (their dry values
## are kept in meta, so weather can change back). The terrain shader reads the global
## "weather_wetness" itself.
static func _wet_materials(wet: float) -> void:
	var kits := [load("res://scripts/level_kit.gd"), load("res://scripts/environment_kit.gd")]
	for kit in kits:
		for m in kit._mats.values():
			if not m is StandardMaterial3D:
				continue
			var sm := m as StandardMaterial3D
			if not sm.has_meta("dry_roughness"):
				sm.set_meta("dry_roughness", sm.roughness)
				sm.set_meta("dry_albedo", sm.albedo_color)
			var dry_r := float(sm.get_meta("dry_roughness"))
			var dry_a: Color = sm.get_meta("dry_albedo")
			sm.roughness = lerpf(dry_r, minf(dry_r, 0.3), wet * 0.75)
			sm.albedo_color = Color(dry_a.r * (1.0 - 0.22 * wet), dry_a.g * (1.0 - 0.22 * wet), dry_a.b * (1.0 - 0.2 * wet), dry_a.a)


## The weather's scene part for a map: the cloud dome and the rain (both follow the
## camera). Added to the level; freed with it.
static func make_node(id: String, indoor_boxes: Array) -> Node3D:
	var n := WeatherNode.new()
	n.setup(id, indoor_boxes)
	return n


class WeatherNode extends Node3D:
	var weather := "clear"
	var indoor: Array = []
	var rain: GPUParticles3D
	var dome: MeshInstance3D
	var rain_rate := 0.0

	func setup(id: String, boxes: Array) -> void:
		name = "Weather"
		weather = id
		indoor = boxes
		var w: Dictionary = PRESETS.get(id, PRESETS.clear)
		var classic: bool = Graphics.style() == "classic"
		if not classic and float(w.clouds) > 0.0:
			dome = MeshInstance3D.new()
			dome.name = "Clouds"
			var sphere := SphereMesh.new()
			sphere.radius = 900.0
			sphere.height = 1800.0
			sphere.radial_segments = 32
			sphere.rings = 16
			sphere.flip_faces = true
			dome.mesh = sphere
			var m := ShaderMaterial.new()
			m.shader = load("res://shaders/clouds_dome.gdshader")
			m.set_shader_parameter("coverage", float(w.clouds))
			m.set_shader_parameter("darkness", float(w.dark))
			m.set_shader_parameter("noise_tex", load("res://scripts/environment_kit.gd").noise_texture())
			dome.material_override = m
			dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dome.extra_cull_margin = 2000.0
			add_child(dome)
		rain_rate = float(w.rain) * float(RAIN_SCALE.get(Graphics.quality(), 1.0))
		if not classic and rain_rate > 0.0:
			rain = GPUParticles3D.new()
			rain.name = "Rain"
			rain.amount = int(rain_rate * 1.1)
			rain.lifetime = 1.1
			rain.preprocess = 1.0
			rain.visibility_aabb = AABB(Vector3(-24, -30, -24), Vector3(48, 40, 48))
			rain.local_coords = false
			var pm := ParticleProcessMaterial.new()
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(22, 1, 22)
			pm.direction = Vector3(0.08, -1, 0.04)
			pm.spread = 3.0
			pm.initial_velocity_min = 17.0
			pm.initial_velocity_max = 22.0
			pm.gravity = Vector3(0, -9.8, 0)
			rain.process_material = pm
			var q := QuadMesh.new()
			q.size = Vector2(0.012, 0.5 if weather == "heavy_rain" else 0.38)
			# A faint streak, turned to the camera round its vertical axis.
			var rm := StandardMaterial3D.new()
			rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			rm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			rm.billboard_keep_scale = true
			rm.cull_mode = BaseMaterial3D.CULL_DISABLED
			rm.disable_receive_shadows = true
			var grad := Gradient.new()
			grad.set_color(0, Color(0.8, 0.84, 0.9, 0.0))
			grad.set_color(1, Color(0.8, 0.84, 0.9, 0.26 if weather == "heavy_rain" else 0.18))
			var gt := GradientTexture2D.new()
			gt.gradient = grad
			gt.width = 4
			gt.height = 32
			gt.fill_from = Vector2(0, 1)
			gt.fill_to = Vector2(0, 0)
			rm.albedo_texture = gt
			q.material = rm
			rain.draw_pass_1 = q
			rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(rain)

	func _process(_delta: float) -> void:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		var p := cam.global_position
		if dome != null:
			dome.global_position = p
		if rain != null:
			rain.global_position = p + Vector3(0, 12, 0)
			var inside := false
			for b in indoor:
				if (b as AABB).grow(0.3).has_point(p):
					inside = true
					break
			rain.emitting = not inside
