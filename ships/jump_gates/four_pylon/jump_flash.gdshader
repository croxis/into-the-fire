// Camera-facing additive flare for the jump point opening. Node scale is its radius.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform float intensity = 0.0;
/** 1 for the red pylon flashes, 0 for the white central burst. */
instance uniform float redness : hint_range(0.0, 1.0) = 1.0;
/** Every flare at once: lower for the player's Reduce Flashes (FlashSettings). */
uniform float flash_strength = 1.0;

void vertex() {
	float radius = length(MODEL_MATRIX[0].xyz);
	// MODELVIEW_MATRIX, not VIEW_MATRIX * MODEL_MATRIX: the double build works it out
	// precisely, while the product in floats is kilometres off at a gate 1-5 AU out.
	vec4 center = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	// Draw a little in front, so the glow washes over the pylon it sits on.
	float distance_to_eye = length(center.xyz);
	float pull = min(radius * 0.6, distance_to_eye * 0.5);
	float shrink = (distance_to_eye - pull) / distance_to_eye;
	center.xyz *= shrink;
	POSITION = PROJECTION_MATRIX * (center + vec4(VERTEX.xy * radius * shrink, 0.0, 0.0));
}

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.21);
}

// Smooth noise round the circle; `cells` is a whole number, so there is no seam.
float ring_noise(float turn, float cells) {
	float x = turn * cells;
	float i = floor(x);
	float f = smoothstep(0.0, 1.0, x - i);
	return mix(hash(mod(i, cells)), hash(mod(i + 1.0, cells)), f);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float turn = atan(p.y, p.x) / TAU + 0.5;
	// A stronger flash spreads further as well as shining brighter.
	float spread = mix(0.6, 1.0, clamp(intensity / 1.4, 0.0, 1.0));
	float flicker = 1.0 + 0.06 * sin(TIME * 53.0) * sin(TIME * 31.0);

	// Lens-like falloff: hot point, tight bloom, long faint skirt. No hard disc.
	float hot = r / (0.17 * spread);
	float core = exp(-hot * hot) * 3.5;
	float bloom = exp(-r / (0.24 * spread)) * 2.6;
	float skirt = exp(-r / (0.55 * spread)) * 0.3;
	// Thin lens reflection ring with a breath of fill inside it.
	float ring_d = (r - 0.82) / 0.035;
	float ring = (exp(-ring_d * ring_d) * 0.09 + smoothstep(0.84, 0.7, r) * 0.04) * redness;
	// Short, uneven spikes.
	float spikes = pow(ring_noise(turn, 23.0), 5.0) + 0.6 * pow(ring_noise(turn + 0.13, 41.0), 6.0);
	spikes *= exp(-r / (0.24 * spread)) * mix(0.35, 1.8, redness);

	vec3 outer = mix(vec3(0.8, 0.82, 0.9), vec3(1.0, 0.16, 0.12), redness);
	vec3 inner = mix(vec3(1.0), vec3(1.0, 0.45, 0.38), redness);
	vec3 color = vec3(1.0, 0.94, 0.9) * core + inner * (bloom + spikes) + outer * (skirt + ring);
	ALBEDO = color * intensity * flash_strength * flicker * smoothstep(1.0, 0.9, r) * 1.4;
}
