// Phase 23: the Woodland Outpost's forest floor and the Industrial District's streets
// and yards. Four layers (Poly Haven, CC0), blended by a mask the map paints from its
// own layout (mask_tex: R roads and paths, G hollows and edges, B painted road lines)
// and the shared noise (environment_kit.gd):
//   base   everywhere           (forest ground / worn concrete yards)
//   patch  noise patches        (leaf litter / cracked asphalt)
//   path   mask R               (dirt roads / the asphalt streets)
//   accent mask G and noise     (mud / gravelly concrete)
// Height-aware blending, a rotated second copy of each layer against tiling, a large-
// scale brightness variation, wet ground and puddles from the weather (global
// "weather_wetness"), and painted lines on the streets. Planar world UVs (flat ground).
// Works in both renderers.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D base_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patch_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D accent_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patch_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D accent_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
// The mask's area: x, z of its corner, then its size in metres.
uniform vec4 mask_rect = vec4(-48.0, -48.0, 96.0, 96.0);
// Metres per copy of each layer: base, patch, path, accent.
uniform vec4 metres = vec4(4.0, 3.0, 4.0, 3.0);
// Colour tints for each layer (rgb) and the roughness of each (in the same order).
uniform vec3 base_tint : source_color = vec3(1.0);
uniform vec3 patch_tint : source_color = vec3(1.0);
uniform vec3 path_tint : source_color = vec3(1.0);
uniform vec3 accent_tint : source_color = vec3(1.0);
uniform vec4 roughness4 = vec4(0.95, 0.93, 0.9, 0.92);
// How much of the ground is patches (0..1), and how strong the accent noise is.
uniform float patch_amount = 0.45;
uniform float accent_noise = 0.25;
uniform vec3 line_color : source_color = vec3(0.86, 0.84, 0.76);
uniform bool use_normals = true;
uniform bool detile = true;
global uniform float weather_wetness;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 uv2_of(vec2 uv) {
	return mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.71 + vec2(0.37, 0.11);
}

vec4 layer(sampler2D t, vec2 uv, float mixer) {
	vec4 a = texture(t, uv);
	if (!detile) {
		return a;
	}
	return mix(a, texture(t, uv2_of(uv)), mixer);
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 muv = (p - mask_rect.xy) / mask_rect.zw;
	vec3 mask = texture(mask_tex, clamp(muv, vec2(0.0), vec2(1.0))).rgb;
	float n1 = texture(noise_tex, p / 70.0).r;
	float n2 = texture(noise_tex, (p * 2.3 + vec2(31.0)) / 60.0).g;
	float bright = texture(noise_tex, p / 21.0).b;
	float mixer = smoothstep(0.3, 0.7, texture(noise_tex, p / 9.0).g);

	float path = smoothstep(0.25, 0.75, mask.r + (n2 - 0.5) * 0.35);
	float patch = smoothstep(1.0 - patch_amount, 1.0 - patch_amount + 0.18, n1) * (1.0 - path * 0.6);
	float accent = clamp(mask.g * 1.2 + smoothstep(0.7, 0.85, n2) * accent_noise, 0.0, 1.0) * (1.0 - path * 0.5);

	vec2 uv_b = p / metres.x;
	vec2 uv_p = p / metres.y;
	vec2 uv_r = p / metres.z;
	vec2 uv_a = p / metres.w;
	vec4 c_b = layer(base_tex, uv_b, mixer) * vec4(base_tint, 1.0);
	vec4 c_p = layer(patch_tex, uv_p, mixer) * vec4(patch_tint, 1.0);
	vec4 c_r = layer(path_tex, uv_r, mixer) * vec4(path_tint, 1.0);
	vec4 c_a = layer(accent_tex, uv_a, mixer) * vec4(accent_tint, 1.0);

	// Height blend: brighter (higher) detail wins at the borders.
	vec4 w = vec4(1.0, patch * 1.6, path * 2.2, accent * 1.7);
	vec4 h = vec4(dot(c_b.rgb, vec3(0.33)), dot(c_p.rgb, vec3(0.33)), dot(c_r.rgb, vec3(0.33)), dot(c_a.rgb, vec3(0.33)));
	vec4 hw = w + h * 0.5;
	float top = max(max(hw.x, hw.y), max(hw.z, hw.w)) - 0.3;
	vec4 b = max(hw - vec4(top), vec4(0.0)) * step(vec4(0.001), w);
	b /= max(b.x + b.y + b.z + b.w, 0.0001);

	vec3 albedo = c_b.rgb * b.x + c_p.rgb * b.y + c_r.rgb * b.z + c_a.rgb * b.w;
	albedo *= mix(0.82, 1.06, bright);
	float rough = dot(b, roughness4);
	// Painted lines (worn): mask B.
	float line = mask.b * smoothstep(0.25, 0.55, texture(noise_tex, p / 3.0).g + 0.25);
	albedo = mix(albedo, line_color, line * 0.85);

	// Weather: wet ground darker and smoother; puddles in the hollows (mask G) and the
	// low patches of the paths.
	float wet = clamp(weather_wetness, 0.0, 1.0);
	float puddle = 0.0;
	if (wet > 0.0) {
		float low = texture(noise_tex, p / 15.0 + vec2(0.61, 0.17)).r;
		puddle = smoothstep(0.64, 0.7, low + mask.g * 0.12 + (n2 - 0.5) * 0.06) * smoothstep(0.35, 0.9, wet) * (0.4 + 0.6 * max(path, mask.g));
		albedo *= mix(1.0, 0.6, wet);
		albedo = mix(albedo, albedo * vec3(0.5, 0.52, 0.56), puddle);
		rough = mix(rough, 0.48, wet * 0.6);
		rough = mix(rough, 0.1, puddle);
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = mix(0.32, 0.42, wet) * (1.0 - puddle * 0.35);
	if (use_normals) {
		vec3 n_b = layer(base_nrm, uv_b, mixer).rgb;
		vec3 n_p = layer(patch_nrm, uv_p, mixer).rgb;
		vec3 n_r = layer(path_nrm, uv_r, mixer).rgb;
		vec3 n_a = layer(accent_nrm, uv_a, mixer).rgb;
		vec3 n = n_b * b.x + n_p * b.y + n_r * b.z + n_a * b.w;
		NORMAL_MAP = mix(mix(n, vec3(0.5, 0.5, 1.0), line * 0.6), vec3(0.5, 0.5, 1.0), puddle);
		NORMAL_MAP_DEPTH = 1.0;
	}
}
