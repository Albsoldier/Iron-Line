## Graphics quality and the Compound's environment style ("upgraded" or "classic"),
## Phase 9 (docs/PHASE_9_ENVIRONMENT_UPGRADE.md).
## Static: use it through `const Graphics := preload("res://scripts/graphics.gd")`.
## The choices are kept in settings.cfg ([video] quality, environment).
##
## **Windows is the primary platform**: it uses the high-detail assets (2K and 4K PBR
## textures, Poly Haven models at full detail, textures/env_hq and models/nature_hq)
## and has Low, Medium, High and Ultra. The browser is secondary: optimised assets
## (textures/env, models/nature), Low, Medium and High. The export presets keep the
## Windows-only assets out of the browser download.
##
## Classic at Medium is exactly the look before Phase 9: the same sky, sun, fog,
## shadows (2048, two splits, 70 m) and 2x MSAA, and no dressing.
## Nothing here touches gameplay: no collision, spawn, navigation or network code.
extends RefCounted

const Settings := preload("res://scripts/settings.gd")

const QUALITY_LABELS := {"low": "Low", "medium": "Medium", "high": "High", "ultra": "Ultra"}
const STYLES := ["upgraded", "classic"]

## Per platform, what each quality sets. Shadow "splits": 1 = orthogonal, 2 or 4 =
## PSSM. grass/pebbles/plants: how much of the dressing is placed (1 = the base
## amount). detail_range: how far grass and pebbles are drawn (m); plant_range: trees,
## bushes, rocks outside; hq_range (Windows): within it, plants are the full-detail
## models (with Godot's automatic LOD), beyond it the simplified ones.
const PRESETS := {
	"windows": {
		"low": {"shadow_size": 2048, "shadow_distance": 50.0, "shadow_splits": 2, "shadow_blur": 1.0,
				"msaa": Viewport.MSAA_DISABLED, "grass": 0.4, "pebbles": 0.4, "plants": 0.6,
				"detail_range": 25.0, "plant_range": 260.0, "hq_range": 45.0, "plant_shadows": false,
				"terrain_normals": true, "terrain_detile": false,
				"ssao": false, "ssr": false, "ssil": false, "volumetric_fog": false, "glow": false, "soft_shadows": 1},
		"medium": {"shadow_size": 2048, "shadow_distance": 70.0, "shadow_splits": 2, "shadow_blur": 1.5,
				"msaa": Viewport.MSAA_2X, "grass": 0.8, "pebbles": 0.7, "plants": 0.85,
				"detail_range": 40.0, "plant_range": 380.0, "hq_range": 80.0, "plant_shadows": true,
				"terrain_normals": true, "terrain_detile": true,
				"ssao": true, "ssr": false, "ssil": false, "volumetric_fog": true, "glow": true, "soft_shadows": 2},
		"high": {"shadow_size": 4096, "shadow_distance": 110.0, "shadow_splits": 4, "shadow_blur": 1.5,
				"msaa": Viewport.MSAA_4X, "grass": 1.15, "pebbles": 1.0, "plants": 1.0,
				"detail_range": 55.0, "plant_range": 520.0, "hq_range": 130.0, "plant_shadows": true,
				"terrain_normals": true, "terrain_detile": true,
				"ssao": true, "ssr": true, "ssil": false, "volumetric_fog": true, "glow": true, "soft_shadows": 3},
		"ultra": {"shadow_size": 8192, "shadow_distance": 170.0, "shadow_splits": 4, "shadow_blur": 2.0,
				"msaa": Viewport.MSAA_8X, "grass": 1.6, "pebbles": 1.5, "plants": 1.4,
				"detail_range": 75.0, "plant_range": 650.0, "hq_range": 220.0, "plant_shadows": true,
				"terrain_normals": true, "terrain_detile": true,
				"ssao": true, "ssr": true, "ssil": true, "volumetric_fog": true, "glow": true, "soft_shadows": 4},
	},
	"web": {
		"low": {"shadow_size": 1024, "shadow_distance": 40.0, "shadow_splits": 1, "shadow_blur": 1.0,
				"msaa": Viewport.MSAA_DISABLED, "grass": 0.0, "pebbles": 0.0, "plants": 0.35,
				"detail_range": 0.0, "plant_range": 140.0, "hq_range": 0.0, "plant_shadows": false,
				"terrain_normals": false, "terrain_detile": false,
				"ssao": false, "ssr": false, "ssil": false, "volumetric_fog": false, "glow": false, "soft_shadows": 1},
		"medium": {"shadow_size": 2048, "shadow_distance": 70.0, "shadow_splits": 2, "shadow_blur": 1.5,
				"msaa": Viewport.MSAA_2X, "grass": 0.5, "pebbles": 0.5, "plants": 0.7,
				"detail_range": 28.0, "plant_range": 220.0, "hq_range": 0.0, "plant_shadows": true,
				"terrain_normals": true, "terrain_detile": true,
				"ssao": false, "ssr": false, "ssil": false, "volumetric_fog": false, "glow": false, "soft_shadows": 1},
		"high": {"shadow_size": 4096, "shadow_distance": 100.0, "shadow_splits": 4, "shadow_blur": 1.5,
				"msaa": Viewport.MSAA_4X, "grass": 1.0, "pebbles": 1.0, "plants": 1.0,
				"detail_range": 45.0, "plant_range": 400.0, "hq_range": 0.0, "plant_shadows": true,
				"terrain_normals": true, "terrain_detile": true,
				"ssao": false, "ssr": false, "ssil": false, "volumetric_fog": false, "glow": false, "soft_shadows": 1},
	},
}

## Phase 23: the screen-space and volumetric effects above (ssao, ssr, ssil,
## volumetric_fog, glow, soft_shadows) need Forward+, which Windows uses; on
## Compatibility (the browser, or a GPU without Vulkan or Direct3D 12, where Godot
## falls back to OpenGL) they are simply off.

## Tests: pretend to be this platform ("windows" or "web"); "" = the real one.
static var forced_platform := ""


## "web" in a browser, "windows" on the desktop (the editor, tests and Linux builds
## use the Windows assets too). `--iron-line-assets=web` forces the browser set.
static func platform() -> String:
	if forced_platform != "":
		return forced_platform
	for a in OS.get_cmdline_user_args():
		if a == "--iron-line-assets=web":
			return "web"
	return "web" if OS.has_feature("web") else "windows"


static func qualities() -> Array:
	return PRESETS[platform()].keys()


## The browser starts on Low (WebGL and unknown GPUs), Windows on Medium.
static func default_quality() -> String:
	return "low" if platform() == "web" else "medium"


static func quality() -> String:
	var q := Settings.graphics_quality
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--iron-line-quality="):
			q = a.get_slice("=", 1)  # for screenshots and benchmarks
	if q == "ultra" and platform() == "web":
		q = "high"  # a settings file from Windows, copied to a browser
	return q if q in qualities() else default_quality()


static func style() -> String:
	var s := Settings.environment_style
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--iron-line-environment="):
			s = a.get_slice("=", 1)
	return s if s in STYLES else "upgraded"


static func preset() -> Dictionary:
	return PRESETS[platform()][quality()]


## Whether the game is rendering with Forward+ (Windows; not the browser, nor the
## OpenGL fallback on older GPUs).
static func forward_plus() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


## Phase 23: the Forward+ effects for the current quality (upgraded look only; the
## Classic look stays as it was). Ambient occlusion, screen-space reflections and
## indirect light, a little glow, soft shadow filtering. Off on Compatibility.
static func apply_effects(env: Environment) -> void:
	var p := preset()
	var on := forward_plus() and style() != "classic"
	env.ssao_enabled = on and bool(p.get("ssao", false))
	if env.ssao_enabled:
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.6
		env.ssao_power = 1.4
		env.ssao_detail = 0.5
		env.ssao_light_affect = 0.0
	env.ssr_enabled = on and bool(p.get("ssr", false))
	if env.ssr_enabled:
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
		env.ssr_depth_tolerance = 0.3
	env.ssil_enabled = on and bool(p.get("ssil", false))
	if env.ssil_enabled:
		env.ssil_radius = 4.0
		env.ssil_intensity = 0.8
	env.glow_enabled = on and bool(p.get("glow", false))
	if env.glow_enabled:
		env.glow_intensity = 0.35
		env.glow_strength = 0.8
		env.glow_bloom = 0.02
		env.glow_hdr_threshold = 1.2
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	if forward_plus():
		var soft := int(p.get("soft_shadows", 1)) if style() != "classic" else 1
		var q: RenderingServer.ShadowQuality = [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
				RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][clampi(soft, 0, 4)]
		RenderingServer.directional_soft_shadow_filter_set_quality(q)
		RenderingServer.positional_soft_shadow_filter_set_quality(q)
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM if quality() != "ultra" else RenderingServer.ENV_SSAO_QUALITY_HIGH,
				true, 0.5, 2, 50, 300)
		RenderingServer.environment_set_volumetric_fog_volume_size(64 if quality() in ["low", "medium"] else 128, 64)
		RenderingServer.environment_set_volumetric_fog_filter_active(true)


## The high-detail (Windows) assets are used.
static func high_detail() -> bool:
	return platform() == "windows"


## Multisampling and the shadow map size, for the whole window.
static func apply_viewport(viewport: Viewport) -> void:
	var p := preset()
	viewport.msaa_3d = p.msaa
	viewport.anisotropic_filtering_level = anisotropy()
	RenderingServer.directional_shadow_atlas_set_size(int(p.shadow_size), true)


## Anisotropic filtering for the current quality (Phase 14): textures seen at a low
## angle (the ground ahead, long walls) stay sharp. The Windows textures have mipmaps
## since Phase 14; this keeps the ground's detail as they shrink with distance.
## Low 2x (Godot's default), Medium 4x, High 8x, Ultra 16x; the browser keeps 2x.
static func anisotropy() -> Viewport.AnisotropicFiltering:
	if platform() == "web":
		return Viewport.ANISOTROPY_2X
	return {"low": Viewport.ANISOTROPY_2X, "medium": Viewport.ANISOTROPY_4X, "high": Viewport.ANISOTROPY_8X,
			"ultra": Viewport.ANISOTROPY_16X}.get(quality(), Viewport.ANISOTROPY_2X)


## The sun's shadows for the current quality (both styles).
static func apply_sun_shadows(sun: DirectionalLight3D) -> void:
	var p := preset()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = float(p.shadow_distance)
	sun.shadow_blur = float(p.shadow_blur)
	sun.directional_shadow_mode = {1: DirectionalLight3D.SHADOW_ORTHOGONAL, 2: DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
			4: DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS}[int(p.shadow_splits)]


## Sky, sun and atmosphere for a style. Classic is the original, value for value.
static func apply_atmosphere(env: Environment, sun: DirectionalLight3D) -> void:
	var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
	if style() == "classic":
		sky_mat.sky_top_color = Color(0.24, 0.4, 0.66)
		sky_mat.sky_horizon_color = Color(0.6, 0.67, 0.74)
		sky_mat.ground_horizon_color = Color(0.6, 0.6, 0.58)
		sky_mat.ground_bottom_color = Color(0.3, 0.29, 0.27)
		sky_mat.sun_angle_max = 20.0
		sky_mat.sky_curve = 0.15
		env.ambient_light_energy = 0.4
		env.ambient_light_sky_contribution = 1.0
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.0
		env.fog_light_color = Color(0.7, 0.72, 0.72)
		env.fog_density = 0.002
		env.fog_sun_scatter = 0.0
		env.fog_sky_affect = 1.0
		env.adjustment_enabled = false
		env.glow_enabled = false
		sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(35.0), 0.0)
		sun.light_energy = 0.95
		sun.light_color = Color(1.0, 0.96, 0.88)
	else:
		# A dry, clear afternoon: a deeper sky, a warmer and lower sun (longer
		# shadows), dusty haze towards the horizon, a little more contrast.
		sky_mat.sky_top_color = Color(0.18, 0.36, 0.68)
		sky_mat.sky_horizon_color = Color(0.62, 0.68, 0.74)
		sky_mat.ground_horizon_color = Color(0.64, 0.6, 0.53)
		sky_mat.ground_bottom_color = Color(0.34, 0.3, 0.25)
		sky_mat.sun_angle_max = 30.0
		sky_mat.sky_curve = 0.12
		env.ambient_light_energy = 0.5
		# Less of the blue sky in the shade, a little warm bounce light instead.
		env.ambient_light_sky_contribution = 0.65
		env.ambient_light_color = Color(0.62, 0.57, 0.5)
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 0.95
		env.fog_light_color = Color(0.66, 0.67, 0.66)
		env.fog_density = 0.0011
		env.fog_sky_affect = 0.35
		env.fog_sun_scatter = 0.08
		env.adjustment_enabled = true
		env.adjustment_contrast = 1.08
		env.adjustment_saturation = 1.06
		env.glow_enabled = false
		sun.rotation = Vector3(deg_to_rad(-40.0), deg_to_rad(28.0), 0.0)
		sun.light_energy = 1.15
		sun.light_color = Color(1.0, 0.94, 0.84)
