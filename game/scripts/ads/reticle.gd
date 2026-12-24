## The optic reticle (Phase 17), reusable: a small glowing quad placed in an optic's
## window, facing the eye, sized by the angle it covers. It sits inside the window, so
## it can't show outside it, and it moves with the gun. Styles are drawn here once and
## shared: "dot" (red-dot and reflex sights), "holo" (a ring around a dot), or a
## texture from the ADS profile.
##   var r := Reticle.make(profile, eye_distance)    # a MeshInstance3D
##   Reticle.set_brightness(r, 1.2)
extends RefCounted

const Graphics := preload("res://scripts/graphics.gd")
const AdsProfile := preload("res://scripts/ads/ads_profile.gd")

static var _textures := {}
static var _shader: Shader


## A reticle for `profile`, seen from `eye_distance` metres (it is sized so it covers
## the profile's angle from there).
static func make(profile: AdsProfile, eye_distance: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Reticle"
	var q := QuadMesh.new()
	var size := maxf(eye_distance, 0.05) * float(profile.reticle_size_mrad) * 0.001
	q.size = Vector2(size, size)
	mi.mesh = q
	var m := ShaderMaterial.new()
	m.shader = _get_shader()
	m.set_shader_parameter("reticle", profile.reticle_texture if profile.reticle_texture != null else texture(profile.reticle_style))
	m.set_shader_parameter("tint", profile.reticle_color)
	m.render_priority = 2
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("reticle_style", profile.reticle_style)
	set_brightness(mi, float(profile.reticle_brightness))
	return mi


## Brightness: 1 normal. Low quality drops the soft glow around the reticle (the
## reticle itself always stays).
static func set_brightness(mi: MeshInstance3D, b: float) -> void:
	var m := mi.material_override as ShaderMaterial
	m.set_shader_parameter("brightness", b)
	m.set_shader_parameter("glow", 0.0 if Graphics.quality() == "low" else 1.0)


static func _get_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D reticle : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0, 0.2, 0.1, 1.0);
uniform float brightness = 1.0;
uniform float glow = 1.0;
void fragment() {
	vec4 t = texture(reticle, UV);
	// R: the reticle's core (solid, it reads against a bright sky); G: its soft glow.
	float core = clamp(t.r * 1.4, 0.0, 1.0);
	float halo = t.g * 0.3 * glow;
	// The core goes towards white when bright, like a lit emitter.
	vec3 hot = mix(tint.rgb, vec3(1.0, 0.85, 0.8), clamp(core * (brightness - 0.6) * 0.5, 0.0, 0.6));
	ALBEDO = mix(tint.rgb, hot, core);
	ALPHA = clamp((core + halo) * clamp(brightness, 0.0, 1.5), 0.0, 1.0);
}
"""
	return _shader


## A style's picture (drawn once): red is the reticle's core, green its glow.
static func texture(style: String) -> Texture2D:
	if _textures.has(style):
		return _textures[style]
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var d := (Vector2(x, y) + Vector2(0.5, 0.5)).distance_to(c) / (n * 0.5)   # 0 centre .. 1 edge
			var core := 0.0
			var glow := 0.0
			match style:
				"holo":
					# A ring (65% out) and a centre dot, each with a soft edge.
					core = maxf(_band(d, 0.0, 0.07), _band(absf(d - 0.66), 0.0, 0.035))
					glow = maxf(_band(d, 0.0, 0.18), _band(absf(d - 0.66), 0.0, 0.11)) * 0.8
				_:
					# A dot, filling the centre third, and its halo.
					core = _band(d, 0.0, 0.34)
					glow = _band(d, 0.0, 0.9) * 0.7
			img.set_pixel(x, y, Color(core, glow, 0.0, maxf(core, glow)))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_textures[style] = t
	return t


## 1 inside `inner`, fading to 0 at `outer`.
static func _band(d: float, inner: float, outer: float) -> float:
	return 1.0 - smoothstep(inner, outer, d)
