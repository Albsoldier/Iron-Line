// Dry grass tufts (environment_kit.gd, Phase 9): vertex colours, a gentle sway in the
// wind (tips only), and blades shrinking away near the end of their draw range so
// they don't pop. No texture, no transparency.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

uniform float fade_end = 40.0;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float tip = clamp(VERTEX.y / 0.3, 0.0, 1.0);
	float sway = sin(TIME * 1.7 + wp.x * 0.35 + wp.z * 0.21) * 0.025 + sin(TIME * 3.1 + wp.z * 0.9) * 0.01;
	VERTEX.x += sway * tip;
	VERTEX.z += sway * 0.6 * tip;
	float d = length(wp - (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	VERTEX.y *= 1.0 - smoothstep(fade_end * 0.65, fade_end, d);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	// Light from both sides of a blade.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
