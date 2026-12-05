shader_type sky;
// Classic Babylon 5 hyperspace (owner's reference video, 2026-12-05): rust-red
// cloud at every scale with near-black holes, drifting slowly, filling the view.
// Drawn as the sky, at infinity, so it needs nothing placed in the huge zone.
//
// Cost: one pass over the screen, octaves + 4 3D value noises per pixel. The
// radiance cubemap (aerial-perspective fog, reflections) is drawn with fewer
// octaves (AT_CUBEMAP_PASS), as it is blurred anyway.

// Hole, cloud and bright-cloud colours.
uniform vec3 dark_color : source_color = vec3(0.035, 0.008, 0.004);
uniform vec3 cloud_color : source_color = vec3(0.42, 0.09, 0.03);
uniform vec3 bright_color : source_color = vec3(0.75, 0.25, 0.12);
// Size of the largest cloud features (higher: smaller clouds).
uniform float scale = 6.0;
// The quality knob: noise layers in the view (each adds finer detail).
uniform int octaves : hint_range(1, 8) = 5;
// Noise layers in the radiance cubemap.
uniform int cubemap_octaves : hint_range(1, 8) = 3;
// How fast the cloud field slides past (noise units a second).
uniform vec3 drift_velocity = vec3(0.6, 0.25, -0.45);
// Boiling: how fast the clouds change shape, and how far the warp pushes them.
uniform float boil_speed = 1.6;
uniform float boil_amount = 0.4;
// How fast the large light and dark regions sweep across.
uniform vec3 region_velocity = vec3(-0.35, 0.15, 0.25);
// Where the medium has moved to (a script sets it; later, currents).
uniform vec3 drift_offset = vec3(0.0);
// How much of the sky is hole: the cloud threshold (higher: more black).
uniform float coverage = 0.46;
// How hard the edge between cloud and hole is.
uniform float contrast = 0.3;
// Lightning (ClassicHyperspace sets these): 0 none, 1 a strong flash's peak,
// when the whole medium glows pale pink and its holes show as soft shadow.
uniform float flash = 0.0;
uniform vec3 flash_color : source_color = vec3(0.95, 0.55, 0.5);
// Dark spells: 1 normal, lower dims everything.
uniform float dim = 1.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float value_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i + vec3(0, 0, 0)), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p, int layers) {
	float sum = 0.0;
	float amp = 0.5;
	float norm = 0.0;
	for (int i = 0; i < layers; i++) {
		sum += value_noise(p) * amp;
		norm += amp;
		p = p * 2.03 + vec3(1.7, 9.2, 5.3);
		amp *= 0.5;
	}
	return sum / norm;
}

void sky() {
	int layers = AT_CUBEMAP_PASS ? cubemap_octaves : octaves;
	vec3 p = EYEDIR * scale + drift_offset + drift_velocity * TIME;
	// Boil: warp the field by a slow, coarse noise that itself moves on.
	vec3 q = p * 0.45;
	float t = TIME * boil_speed;
	vec3 warp = vec3(value_noise(q + vec3(0.0, 0.0, t)),
			value_noise(q + vec3(5.2, 1.3, -t)),
			value_noise(q + vec3(t, 8.7, 2.9))) - 0.5;
	float n = fbm(p + warp * boil_amount * 2.0, layers);
	// A second, much larger field makes whole regions darker or brighter.
	float region = value_noise(EYEDIR * scale * 0.35 + drift_offset * 0.5 + region_velocity * TIME + vec3(4.1));
	float cloud = smoothstep(coverage - contrast * 0.5, coverage + contrast * 0.5, n);
	float glow = smoothstep(0.62, 0.85, n) * region;
	vec3 color = mix(dark_color, cloud_color, cloud * mix(0.55, 1.0, region));
	color = mix(color, bright_color, glow);
	vec3 lit = flash_color * mix(0.45, 1.0, smoothstep(0.2, 0.8, n));
	// Squared: colour mixes in linear light, where 0.3 already looks half lit.
	float f = clamp(flash, 0.0, 1.0);
	COLOR = mix(color, lit, f * f) * dim;
}
