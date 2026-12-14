// Draws a procedural planet's surface map (equirectangular, the layout
// planet_body.gdshader reads) into a SubViewport, once, on the client
// (PlanetBaker). Noise is worked out from each texel's direction on the
// sphere, not its UV, so the map has no seam and nothing pinches at the
// poles. Colours are written as they are (sRGB), as the viewport keeps them.
shader_type canvas_item;

const int ROCKY = 1;
const int GAS_GIANT = 2;

uniform int kind = 1;
uniform vec3 seed_offset = vec3(0.0);
// Palette: low ground (or a gas giant's dark bands), middle, high ground (light bands).
uniform vec4 c_low = vec4(0.35, 0.28, 0.2, 1.0);
uniform vec4 c_mid = vec4(0.55, 0.45, 0.32, 1.0);
uniform vec4 c_high = vec4(0.8, 0.72, 0.6, 1.0);
uniform vec4 c_ocean = vec4(0.05, 0.15, 0.35, 1.0);
// Rocky: how much of the surface is under ocean (0 none, 1 all).
uniform float sea_level : hint_range(0.0, 1.0) = 0.0;
// Rocky: ice from this latitude (0 equator, 1 pole) up; 1 means no ice.
uniform float ice_line : hint_range(0.0, 1.0) = 0.85;
// Gas giant: bands from pole to pole.
uniform float bands = 9.0;
uniform float roughness : hint_range(0.3, 0.8) = 0.5;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
			mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
			mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

float fbm(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 8; i++) {
		sum += amp * vnoise(p);
		p = p * 2.03 + vec3(17.1, 5.7, 11.3);
		amp *= roughness;
	}
	// Close to 0..1 for the default roughness; the callers stretch it.
	return sum / (0.5 * (1.0 - pow(roughness, 8.0)) / (1.0 - roughness));
}

vec3 rocky(vec3 d) {
	float h = fbm(d * 2.2 + seed_offset);
	vec3 color;
	if (h < sea_level) {
		float depth = smoothstep(0.0, sea_level, h);
		color = mix(c_ocean.rgb * 0.5, c_ocean.rgb, depth);
	} else {
		float land = (h - sea_level) / max(1.0 - sea_level, 0.001);
		color = mix(c_low.rgb, c_mid.rgb, smoothstep(0.0, 0.5, land));
		color = mix(color, c_high.rgb, smoothstep(0.5, 1.0, land));
		// Fine detail, so close up it is not flat.
		color *= 0.85 + 0.3 * fbm(d * 18.0 + seed_offset);
	}
	// Ice: more towards the poles, ragged where the ground is high.
	float lat = abs(d.y);
	// The ragged edge reaches past the pole, so 1 (none) is asked for, not reached.
	float ice = ice_line < 1.0 ? smoothstep(ice_line, ice_line + 0.08, lat + (h - 0.5) * 0.25) : 0.0;
	return mix(color, vec3(0.93, 0.96, 1.0), ice);
}

vec3 gas_giant(vec3 d) {
	// Turbulence stretched along the bands.
	vec3 stretch = vec3(1.5, 9.0, 1.5);
	float turbulence = fbm(d * stretch + seed_offset);
	float band = 0.5 + 0.5 * sin((d.y * bands + (turbulence - 0.5) * 2.2) * PI);
	float detail = fbm(d * vec3(6.0, 30.0, 6.0) + seed_offset * 1.7);
	vec3 color = mix(c_low.rgb, c_mid.rgb, smoothstep(0.0, 0.5, band));
	color = mix(color, c_high.rgb, smoothstep(0.5, 1.0, band));
	return color * (0.85 + 0.3 * detail);
}

void fragment() {
	float lon = (UV.x - 0.5) * 2.0 * PI;
	float lat = (0.5 - UV.y) * PI;
	// The inverse of planet_body.gdshader's equirect().
	vec3 d = vec3(-cos(lat) * sin(lon), sin(lat), -cos(lat) * cos(lon));  // As planet_body samples it.
	COLOR = vec4(kind == GAS_GIANT ? gas_giant(d) : rocky(d), 1.0);
}
