// The Compound's ground (environment_kit.gd, Phase 9): dirt, gravel, dry grass and
// rock (Poly Haven, CC0), blended by masks drawn from the play area's layout and a
// shared noise texture (the same formulas as EnvironmentKit.ground_weights(), which
// places the grass tufts). Height-aware blending makes the transitions look natural;
// each layer is sampled twice, the second copy rotated and scaled, to hide tiling; a
// large-scale brightness variation breaks up the ground further.
// Outside the walls (`outer`), rock follows the slope instead.
// GL Compatibility friendly: 9 textures, no derivatives beyond the mipmaps.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D dirt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
// Metres per copy of each layer.
uniform vec4 metres = vec4(3.6, 2.6, 3.2, 4.0);
uniform bool use_normals = true;
uniform bool detile = true;
uniform bool outer = false;
// Phase 23 weather: 0 dry .. 1 soaked (weather.gd sets it for every material).
global uniform float weather_wetness;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// The second, rotated and scaled copy of a layer, mixed in by noise.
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
	vec3 nz = texture(noise_tex, p / 80.0).rgb;
	float n1 = nz.r;
	float n2 = texture(noise_tex, (p * 2.7 + vec2(40.0)) / 80.0).g;
	float bright = texture(noise_tex, p / 23.0).b;
	float mixer = smoothstep(0.3, 0.7, texture(noise_tex, p / 9.0).g);

	float gravel = 0.0;
	float grass;
	float rock;
	if (outer) {
		float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
		rock = smoothstep(0.1, 0.28, slope + (n2 - 0.5) * 0.2);
		grass = smoothstep(0.5, 0.7, n1) * (1.0 - rock);
	} else {
		float path = min(seg_dist(p, vec2(0.0, 28.0), vec2(0.0, -28.0)), seg_dist(p, vec2(-28.0, 0.0), vec2(28.0, 0.0)));
		vec2 q = max(abs(p) - vec2(6.0), vec2(0.0));
		float near = min(path - n2 * 1.5, length(q) - 0.5);
		gravel = 1.0 - smoothstep(1.2, 3.8, near);
		float wall = 30.0 - max(abs(p.x), abs(p.y));
		grass = max(smoothstep(0.55, 0.72, n1), (1.0 - smoothstep(1.0, 4.0, wall)) * smoothstep(0.35, 0.6, n1));
		grass *= 1.0 - gravel;
		rock = smoothstep(0.66, 0.8, n2) * (1.0 - gravel) * (1.0 - grass);
	}

	vec2 uv_d = p / metres.x;
	vec2 uv_g = p / metres.y;
	vec2 uv_s = p / metres.z;
	vec2 uv_r = p / metres.w;
	vec4 c_d = layer(dirt_tex, uv_d, mixer) * vec4(1.04, 0.98, 0.9, 1.0);
	vec4 c_g = outer ? c_d : layer(gravel_tex, uv_g, mixer);  // no gravel outside
	vec4 c_s = layer(grass_tex, uv_s, mixer);
	vec4 c_r = layer(rock_tex, uv_r, mixer);

	// Height blend: brighter (higher) detail wins at the borders.
	vec4 w = vec4(1.0, gravel * 1.6, grass * 1.6, rock * 1.8);
	vec4 h = vec4(dot(c_d.rgb, vec3(0.33)), dot(c_g.rgb, vec3(0.33)), dot(c_s.rgb, vec3(0.33)), dot(c_r.rgb, vec3(0.33)));
	vec4 hw = w + h * 0.6;
	float top = max(max(hw.x, hw.y), max(hw.z, hw.w)) - 0.3;
	vec4 b = max(hw - vec4(top), vec4(0.0)) * step(vec4(0.001), w);
	b /= max(b.x + b.y + b.z + b.w, 0.0001);

	vec3 albedo = c_d.rgb * b.x + c_g.rgb * b.y + c_s.rgb * b.z + c_r.rgb * b.w;
	albedo *= mix(0.8, 1.0, bright);
	if (outer) {
		// The open land in full sun: a little darker and warmer, so it doesn't glare.
		albedo *= vec3(0.78, 0.72, 0.64);
	}
	float rough = dot(b, vec4(0.95, 0.9, 0.97, 0.86));
	// Phase 23: wet ground is darker and smoother; puddles form in the low, flat
	// patches of dirt (none on the slopes outside).
	float wet = clamp(weather_wetness, 0.0, 1.0);
	float puddle = 0.0;
	if (wet > 0.0) {
		float low = texture(noise_tex, p / 17.0 + vec2(0.31, 0.77)).r;
		puddle = smoothstep(0.7, 0.75, low + (n2 - 0.5) * 0.08) * (b.x + b.y) * smoothstep(0.35, 0.9, wet) * 0.85;
		if (outer) {
			puddle = 0.0;
		}
		albedo *= mix(1.0, 0.62, wet);
		albedo = mix(albedo, albedo * vec3(0.55, 0.56, 0.6), puddle);
		rough = mix(rough, 0.5, wet * 0.6);
		rough = mix(rough, 0.1, puddle);
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = mix(0.3, 0.42, wet) * (1.0 - puddle * 0.35);
	if (use_normals) {
		vec3 n_d = layer(dirt_nrm, uv_d, mixer).rgb;
		vec3 n_g = outer ? n_d : layer(gravel_nrm, uv_g, mixer).rgb;
		vec3 n_s = layer(grass_nrm, uv_s, mixer).rgb;
		vec3 n_r = layer(rock_nrm, uv_r, mixer).rgb;
		NORMAL_MAP = mix(n_d * b.x + n_g * b.y + n_s * b.z + n_r * b.w, vec3(0.5, 0.5, 1.0), puddle);
		NORMAL_MAP_DEPTH = 1.0;
	}
}
