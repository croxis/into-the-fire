shader_type sky;
// Classic Babylon 5 hyperspace (owner's reference video, 2026-12-05): rust-red
// cloud at every scale with near-black holes, drifting slowly, filling the view.
// Drawn as the sky, at infinity, so it needs nothing placed in the huge zone.
//
// Cost: one pass over the screen, octaves x one 3D value noise per pixel. The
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
// Churn: how fast the noise field slides through itself.
uniform vec3 drift_velocity = vec3(0.004, 0.0015, -0.003);
// Where the medium has moved to (a script sets it; later, currents).
uniform vec3 drift_offset = vec3(0.0);
// How much of the sky is hole: the cloud threshold (higher: more black).
uniform float coverage = 0.46;
// How hard the edge between cloud and hole is.
uniform float contrast = 0.3;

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
	float n = fbm(p, layers);
	// A second, much larger field makes whole regions darker or brighter.
	float region = value_noise(EYEDIR * scale * 0.35 + drift_offset * 0.5 + vec3(4.1));
	float cloud = smoothstep(coverage - contrast * 0.5, coverage + contrast * 0.5, n);
	float glow = smoothstep(0.62, 0.85, n) * region;
	vec3 color = mix(dark_color, cloud_color, cloud * mix(0.55, 1.0, region));
	COLOR = mix(color, bright_color, glow);
}
