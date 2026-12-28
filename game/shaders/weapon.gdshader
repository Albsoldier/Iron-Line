// Weapon materials (Phase 15): painted or bare metal, polymer, rubber, glass. One
// shader for every weapon part; each material sets its colours and values.
// - Micro detail: a scratched-paint normal and roughness map (Poly Haven, CC0), packed
//   in one texture (red, green: the normal's X and Y; blue: roughness), and a fine
//   polymer grain, sampled triplanar in the model's own space (the parts have no UV
//   maps): 3 texture reads a pixel, 6 on grained polymer. Off on the Low preset
//   (`detail` 0).
// - Edge wear: vertex colour R marks the chamfered edges (weapon_kit.gd); the paint
//   wears through to bare metal only there, broken up by the scratch map, never
//   across flat faces.
// - Recesses: vertex colour G darkens slots and ports, like ambient occlusion.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 albedo : source_color = vec3(0.08);
uniform float metallic : hint_range(0.0, 1.0) = 0.3;
uniform float roughness : hint_range(0.0, 1.0) = 0.55;
// Worn edges: what shows through the paint.
uniform vec3 wear_albedo : source_color = vec3(0.38);
uniform float wear_metallic : hint_range(0.0, 1.0) = 0.9;
uniform float wear_roughness : hint_range(0.0, 1.0) = 0.35;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.4;
// Micro detail.
uniform sampler2D scratch_packed : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float scratch_scale = 6.0;   // copies per metre
uniform float scratch_normal_strength : hint_range(0.0, 1.0) = 0.25;
uniform float grain_amount : hint_range(0.0, 1.0) = 0.0;   // polymer stipple
uniform float grain_scale = 40.0;
uniform float detail : hint_range(0.0, 1.0) = 1.0;   // 0: Low preset (flat colours)
// Phase 20: camouflage finishes. 0 (every other material): no pattern, no cost (a
// uniform branch). Two more colours over `albedo`, in blotches from a value noise in
// the model's own space, so a pattern wraps the weapon without UVs or textures.
uniform float camo_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 camo_b : source_color = vec3(0.17, 0.13, 0.08);
uniform vec3 camo_c : source_color = vec3(0.07, 0.08, 0.06);
uniform float camo_scale = 9.0;

varying vec3 obj_pos;
varying vec3 obj_normal;

vec3 triplanar_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / max(w.x + w.y + w.z, 0.0001);
}

float camo_hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float camo_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(camo_hash(i), camo_hash(i + vec3(1, 0, 0)), f.x), mix(camo_hash(i + vec3(0, 1, 0)), camo_hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(camo_hash(i + vec3(0, 0, 1)), camo_hash(i + vec3(1, 0, 1)), f.x), mix(camo_hash(i + vec3(0, 1, 1)), camo_hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	obj_pos = VERTEX;
	obj_normal = NORMAL;
}

void fragment() {
	vec3 w = triplanar_weights(obj_normal);
	vec3 p = obj_pos * scratch_scale;
	float rough_map = 1.0;
	vec3 n_obj = normalize(obj_normal);
	float g = 0.5;
	if (detail > 0.5) {
		vec3 sx = texture(scratch_packed, p.zy).rgb;
		vec3 sy = texture(scratch_packed, p.xz).rgb;
		vec3 sz = texture(scratch_packed, p.xy).rgb;
		rough_map = sx.b * w.x + sy.b * w.y + sz.b * w.z;
		// Each plane's normal (Z rebuilt from X and Y), blended in the model's space.
		vec3 tx = vec3((sx.rg * 2.0 - 1.0) * scratch_normal_strength, 1.0);
		vec3 ty = vec3((sy.rg * 2.0 - 1.0) * scratch_normal_strength, 1.0);
		vec3 tz = vec3((sz.rg * 2.0 - 1.0) * scratch_normal_strength, 1.0);
		vec3 sn = sign(n_obj);
		vec3 nx = vec3(tx.z * sn.x, tx.y, tx.x);
		vec3 ny = vec3(ty.x, ty.z * sn.y, ty.y);
		vec3 nz = vec3(tz.x, tz.y, tz.z * sn.z);
		n_obj = normalize(mix(n_obj, normalize(nx * w.x + ny * w.y + nz * w.z), 0.9));
		if (grain_amount > 0.0) {  // (a uniform: the same branch for every pixel)
			g = texture(grain, obj_pos.zy * grain_scale).r * w.x + texture(grain, obj_pos.xz * grain_scale).r * w.y + texture(grain, obj_pos.xy * grain_scale).r * w.z;
		}
		NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(n_obj, 0.0))).xyz);
	}
	// Edge wear, only where the geometry marks an edge, broken up by the scratches.
	float edge = COLOR.r;
	float wear = smoothstep(0.62, 0.8, edge * wear_amount * (0.7 + 0.6 * rough_map) * 1.6) * detail;
	float recess = COLOR.g;
	vec3 base_col = albedo;
	if (camo_amount > 0.0) {
		vec3 cp = obj_pos * camo_scale;
		float n1 = camo_noise(cp) * 0.65 + camo_noise(cp * 2.1 + 7.0) * 0.35;
		float n2 = camo_noise(cp * 1.3 + 31.0) * 0.65 + camo_noise(cp * 2.7 + 13.0) * 0.35;
		base_col = mix(base_col, camo_b, step(0.55, n1) * camo_amount);
		base_col = mix(base_col, camo_c, step(0.62, n2) * camo_amount);
	}
	vec3 base = base_col * mix(1.0, 0.85 + 0.3 * g, grain_amount * detail);
	ALBEDO = mix(base, wear_albedo, wear) * mix(1.0, 0.3, recess);
	METALLIC = mix(metallic, wear_metallic, wear);
	ROUGHNESS = clamp(mix(roughness * mix(1.0, 0.75 + 0.5 * rough_map, detail), wear_roughness, wear) + (g - 0.5) * 0.15 * grain_amount, 0.04, 1.0);
	AO = 1.0 - recess * 0.7;
	SPECULAR = 0.28;
}
