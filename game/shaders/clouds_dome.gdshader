// Phase 23 weather: a cloud layer on a dome round the camera (weather.gd). Unshaded,
// drawn behind everything (no depth write), fading at the horizon. Clouds come from
// the shared noise texture (environment_kit.gd), in two octaves that drift slowly.
// Works in both renderers (Forward+ on Windows, Compatibility in the browser).
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_front, fog_disabled, shadows_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float coverage : hint_range(0.0, 1.0) = 0.5;
uniform float darkness : hint_range(0.0, 1.0) = 0.2;
uniform vec3 light_color : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 dark_color : source_color = vec3(0.42, 0.44, 0.48);

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);
}

void fragment() {
	vec3 d = normalize(dir);
	if (d.y < 0.0) {
		discard;
	}
	// Project onto a flat cloud ceiling.
	vec2 uv = d.xz / (d.y + 0.08) * 0.12;
	float t = TIME * 0.004;
	float n = texture(noise_tex, uv + vec2(t, t * 0.6)).r * 0.65 + texture(noise_tex, uv * 2.7 - vec2(t * 1.7, 0.0)).g * 0.35;
	float c = smoothstep(1.0 - coverage, 1.0 - coverage + 0.32, n);
	c = clamp(c + coverage * coverage * 0.55, 0.0, 1.0);
	float shade = mix(0.0, 1.0, darkness) * (0.6 + 0.4 * n);
	vec3 col = mix(light_color, dark_color, shade);
	// Fade into the haze near the horizon.
	float fade = smoothstep(0.0, 0.22, d.y);
	ALBEDO = col;
	ALPHA = c * fade * 0.96;
}
