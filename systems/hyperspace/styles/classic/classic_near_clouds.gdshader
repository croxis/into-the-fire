shader_type spatial;
// Classic hyperspace's near cloud banks (NearClouds): soft dark billboards,
// wrapped into a cube around the camera. Instance custom data: xyz its place
// in the cube, w its size. Unshaded: the flash and dark spells come in as
// uniforms (ClassicHyperspace), like the sky's. Not fogged: fog would paint
// them the sky's colour behind them and hide them; they fade by distance
// themselves (far_fade), darker than the sky, so they read as passing banks.
render_mode unshaded, fog_disabled, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform float box_size = 4000.0;
// The camera's place in the cube (NearClouds.wrap_offset).
uniform vec3 wrap_offset = vec3(0.0);
uniform vec3 dark_color : source_color = vec3(0.035, 0.007, 0.004);
uniform vec3 lit_color : source_color = vec3(0.45, 0.2, 0.18);
uniform float opacity = 0.7;
// Faded out nearer than this (metres), so the camera never sits in a quad.
uniform float near_fade = 250.0;
// Gone by this distance (metres), like the fog's end.
uniform float far_fade = 1800.0;
uniform float flash = 0.0;
uniform float dim = 1.0;

varying float v_fade;
varying vec2 v_seed;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1, 0)), f.x),
			mix(hash2(i + vec2(0, 1)), hash2(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	// The node sits on the camera; wrap this cloud into the cube around it.
	vec3 local = mod(INSTANCE_CUSTOM.xyz - wrap_offset, box_size) - box_size * 0.5;
	vec3 center = (MODELVIEW_MATRIX * vec4(local, 1.0)).xyz;
	VERTEX = center + vec3(VERTEX.xy * INSTANCE_CUSTOM.w, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	float d = length(center);
	// In near the camera, out before the cube's edge (where it wraps).
	v_fade = smoothstep(near_fade * 0.5, near_fade * 1.5, d)
			* (1.0 - smoothstep(far_fade * 0.3, far_fade, d))
			* (1.0 - smoothstep(box_size * 0.38, box_size * 0.48, length(local)));
	v_seed = INSTANCE_CUSTOM.xy * 0.001;
}

void fragment() {
	vec2 uv = UV - 0.5;
	float r = length(uv) * 2.0;
	vec2 p = uv * 3.0 + v_seed;
	float n = noise2(p) * 0.55 + noise2(p * 2.1 + 7.3) * 0.3 + noise2(p * 4.3 + 1.9) * 0.15;
	// Noise eats the disc's edge, so it reads as a wisp, not a ball.
	float a = smoothstep(0.15, 0.55, n * 1.2 - r * 0.75);
	float f = clamp(flash, 0.0, 1.0);
	ALBEDO = mix(dark_color, lit_color, f * f) * dim;
	ALPHA = a * opacity * v_fade;
}
