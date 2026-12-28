// Phase 23: the town's buildings beyond the Industrial District's walls (visual only,
// out of reach). A wall texture (brick, cladding or concrete: Poly Haven, CC0) with a
// grid of windows in world space: storeys and bays, dark glass that catches the sky,
// frames, a few lit windows (more under cloud), and a darker roof. Cheap: no extra
// geometry, one material per wall kind. Works in both renderers.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D wall_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 wall_tint : source_color = vec3(1.0);
uniform float metres = 3.0;
uniform float storey = 3.2;
uniform float bay = 3.4;
uniform vec2 window_size = vec2(1.6, 1.7);
uniform float lit = 0.08;
uniform vec3 lit_color : source_color = vec3(1.0, 0.82, 0.55);

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = abs(wnrm);
	if (n.y > 0.6) {
		// Roof: dark felt and gravel.
		vec3 c = texture(wall_tex, wpos.xz / metres).rgb * 0.35;
		ALBEDO = c;
		ROUGHNESS = 0.95;
	} else {
		// Along the wall: x or z, whichever the face runs along.
		float u = n.x > n.z ? wpos.z : wpos.x;
		vec2 uv = vec2(u, wpos.y);
		vec3 wall = texture(wall_tex, uv / metres).rgb * wall_tint;
		vec2 cell = vec2(floor(u / bay), floor((wpos.y - 0.6) / storey));
		vec2 f = vec2(fract(u / bay), fract((wpos.y - 0.6) / storey));
		vec2 half_w = window_size / vec2(bay, storey) * 0.5;
		vec2 d = abs(f - vec2(0.5, 0.45)) - half_w;
		float win = step(max(d.x, d.y), 0.0) * step(0.0, cell.y) * step(0.8, wpos.y);
		float frame = step(max(d.x, d.y), 0.035) * (1.0 - win) * step(0.0, cell.y) * step(0.8, wpos.y);
		float h = hash(cell + vec2(n.x > n.z ? 17.0 : 3.0, floor(wpos.x * 0.01 + wpos.z * 0.013)));
		float on = step(1.0 - lit, h) * win;
		vec3 glass = mix(vec3(0.05, 0.06, 0.07), vec3(0.12, 0.13, 0.15), h);
		vec3 col = mix(wall, glass, win);
		col = mix(col, vec3(0.16, 0.16, 0.17), frame);
		ALBEDO = col;
		ROUGHNESS = mix(0.9, 0.12, win);
		METALLIC = win * 0.2;
		SPECULAR = mix(0.4, 0.7, win);
		EMISSION = lit_color * on * 0.9;
	}
}
