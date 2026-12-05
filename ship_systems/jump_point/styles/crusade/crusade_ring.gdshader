// Crusade-style vortex forming (owner, 2026-12-05; reference: the Crusade jump in "A Call to Arms",
// 0-2 s for an exit, 13-15 s for an entry): crackling filaments round a ring at the mouth, a spark at
// its centre, the ring flickering out and back bigger while the gate's pylons flash.
//
// On a 2 x 2 quad in the mouth's plane, scaled to the mouth's radii: UV (0..1) maps to the ellipse.
// Additive, so it only ever brightens. Cost: two texture samples per pixel of the quad.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

/** Tileable noise: the filaments are its ridges. */
uniform sampler2D crackle : repeat_enable, filter_linear_mipmap;
/** The filaments: orange forming an entry, blue forming an exit. */
uniform vec3 arc_color : source_color = vec3(1.0, 0.62, 0.3);
/** The spark at the centre. */
uniform vec3 spark_color : source_color = vec3(1.0, 0.85, 0.75);
/** How thin the filaments are: higher is thinner. */
uniform float sharpness = 26.0;
/** Turns of spiral the filaments make round the ring. */
uniform float spiral = 0.6;
/** How fast the arm widens: log of radius per radian (0.22: about 4x each turn). */
uniform float arm_growth = 0.22;
uniform float brightness = 3.0;

/** The ring's radius, as a share of the mouth (animated). */
instance uniform float ring_radius = 0.0;
/** The filaments' brightness, 0 off (animated). */
instance uniform float intensity = 0.0;
/** The centre spark's brightness (animated). */
instance uniform float spark = 0.0;

// A thin bright line where the noise crosses its middle: 1 on the ridge, falling off fast.
float ridge(float n) {
	return pow(1.0 - abs(2.0 * n - 1.0), sharpness);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float angle = atan(p.y, p.x) / TAU;
	float t = TIME;

	// The filaments live on one arm of a logarithmic spiral winding in from the ring's radius (as in
	// the reference), wobbling with the noise so it is never clean. Along the arm,
	// angle - log(r / R) / (k * TAU) is constant; its distance from a whole number, times the radial
	// gap between turns (about k * TAU * r), is how far a pixel is from the arm.
	float R = max(ring_radius, 0.001);
	float wobble = textureLod(crackle, vec2(angle * 2.0, t * 0.7), 0.0).r - 0.5;
	float lr = log(max(r, 0.0005) / R) + 0.2 * wobble;
	float turn = angle - lr / (arm_growth * TAU) + t * 0.08;
	float off = abs(fract(turn + 0.5) - 0.5) * arm_growth * TAU * r;
	float band = exp(-pow(off / max(0.008, r * 0.09), 2.0));
	// Gone past the ring's radius and in near the centre.
	band *= (1.0 - smoothstep(0.0, 0.12, lr)) * smoothstep(0.05, 0.3, r / R);
	// A faint circle at the radius: the mouth to be.
	band += 0.35 * exp(-pow((lr) / 0.06, 2.0));

	// A few long filaments run round the ring (along the angle), winding slightly inward, and
	// crawl fast. Coarse noise (one tile round), so only a handful of ridges; textureLod, so the
	// angle's seam leaves no line.
	vec2 uv = vec2(angle + spiral * log(max(r, 0.001)) * 0.2, r * 0.9 - t * 0.45);
	float arcs = ridge(textureLod(crackle, uv, 0.0).r);
	arcs = max(arcs, 0.55 * ridge(textureLod(crackle, uv * vec2(2.0, 1.7) + vec2(0.31, t * 0.3), 0.0).r));
	// Only some stretches of the ring crackle at a time (a slow mask round it), so a few long arcs
	// show rather than a net, over a faint haze where the rest of the ring is.
	float lit = smoothstep(0.45, 0.7, textureLod(crackle, vec2(angle, t * 0.35 + 0.5), 0.0).r);
	arcs = arcs * mix(0.1, 1.0, lit) + 0.025;

	float centre = exp(-r / 0.008) * spark + exp(-r / 0.025) * spark * 0.08;
	// Fade at the quad's edge, so no square ever shows.
	float edge = 1.0 - smoothstep(0.85, 1.0, r);
	vec3 color = arc_color * arcs * band * intensity * brightness + spark_color * centre * 3.0;
	ALBEDO = color * edge;
}
