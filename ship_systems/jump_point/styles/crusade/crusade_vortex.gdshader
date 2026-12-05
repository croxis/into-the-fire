// Crusade-style jump vortex (owner, 2026-12-05; reference: the Crusade jump in "Babylon 5: A Call to Arms").
// A two-armed spiral of fine strands, white-hot at its deep core, soft at the mouth, on the same cone
// mesh as the Babylon 5 style (jump_vortex_mesh.res, Blender coordinates: X runs tip to mouth).
//
// Strands follow logarithmic spirals: (angle + twist * log(radius)) is constant along one, so a noise
// texture stretched along that coordinate reads as hair-like strands winding into the core. The radius
// is the distance from the cone's axis as a share of the mouth's: looking in, that is the distance from
// the centre on screen.
//
// Cost: up to 3 texture samples (one per strand layer, `layers`) and a few exp/log/atan, the same order
// as the Babylon 5 shader. Fewer layers is the cheap setting (fewer, coarser strands).
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

/** Tileable noise: its red channel makes the strands. */
uniform sampler2D strands : repeat_enable, filter_linear_mipmap;
/** The gas: salmon for an entry, periwinkle for an exit. */
uniform vec3 gas_color : source_color = vec3(1.0, 0.56, 0.45);
uniform vec3 core_color : source_color = vec3(1.0, 0.97, 0.93);
/** Negative: the gas flows inward (entry); positive: outward (exit). */
uniform float flow_speed = -1.0;
/** How tightly the arms wind: radians of turn per e-fold of radius. */
uniform float twist = 1.8;
/** Turns per second of the whole spiral (the sign follows flow_speed). */
uniform float spin_speed = 0.05;
uniform int arms = 2;
/** Higher: darker gaps between the arms. */
uniform float arm_contrast = 1.8;
/** Higher: thinner, sharper strands. */
uniform float strand_contrast = 1.25;
/** Strand layers, 1 to 3: the quality knob. */
uniform int layers : hint_range(1, 3) = 3;
/** The white core's size, as a share of the mouth's radius. */
uniform float core_size = 0.1;
/** The soft white glow round the core, as a share of the mouth's radius. */
uniform float halo_size = 0.33;
uniform float brightness = 1.25;
/** The faint rim at the mouth, where the wall kills (owner: for playtesting). */
uniform float rim_strength = 0.18;
uniform float rim_width = 0.006;
/** 0..1, animated by the style: the close shrinks it to a bright oval. Per instance. */
instance uniform float flare = 0.0;

const float MESH_MIN_X = -0.05885;
const float MESH_MAX_X = 41.998477;
// The mouth's radius in the mesh's units.
const float MESH_MOUTH_R = 4.3745;

varying vec3 blender_local;

void vertex() {
	// glTF stores Blender (x, y, z) as (x, z, -y).
	blender_local = vec3(VERTEX.x, -VERTEX.z, VERTEX.y);
}

// One strand layer: [param scale] strands round (an integer, so it tiles across the angle's seam),
// [param stretch] how long they are, [param speed] how fast they flow.
float strand_layer(float phase, float alt_phase, float log_r, float scale, float stretch, float speed,
		float offset) {
	vec2 uv = vec2(phase * scale, log_r * stretch + TIME * speed + offset);
	// The phase jumps by 1 where the angle wraps round: take the texture's footprint from a copy
	// whose seam is on the far side, or a line of the smallest mip shows there.
	vec2 alt = vec2(alt_phase * scale, uv.y);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec2 adx = dFdx(alt);
	vec2 ady = dFdy(alt);
	if (dot(adx, adx) + dot(ady, ady) < dot(dx, dx) + dot(dy, dy)) {
		dx = adx;
		dy = ady;
	}
	return textureGrad(strands, uv, dx, dy).r;
}

void fragment() {
	vec3 b = blender_local;
	// 0 on the axis, 1 at the mouth's rim.
	float r = clamp(length(b.yz) / MESH_MOUTH_R, 0.0005, 1.0);
	float log_r = log(r);
	float angle = atan(b.z, b.y);
	float flow = sign(flow_speed);

	// Along one spiral arm this is constant; 0..1 round the cone.
	float spin = TIME * spin_speed * flow;
	float phase = (angle + twist * log_r) / TAU + spin;
	float alt_phase = (atan(-b.z, -b.y) + twist * log_r) / TAU + spin + 0.5;

	float arm = 0.5 + 0.5 * cos(TAU * float(arms) * phase);
	arm = mix(0.28, 1.0, pow(arm, arm_contrast));

	// Strands: fine and long, two coarser layers under them. Flowing toward the core for an entry
	// (log_r grows outward, so the pattern moves to smaller log_r).
	float drift = 0.18 * flow_speed;
	float s = strand_layer(phase, alt_phase, log_r, 18.0, 2.2, drift, 0.0);
	float weight = 1.0;
	if (layers >= 2) {
		s += 0.7 * strand_layer(phase, alt_phase, log_r, 9.0, 1.4, drift * 0.7, 0.37);
		weight += 0.7;
	}
	if (layers >= 3) {
		s += 0.5 * strand_layer(phase, alt_phase, log_r, 5.0, 0.8, drift * 0.45, 0.71);
		weight += 0.5;
	}
	s = pow(clamp(s / weight * 1.35, 0.0, 1.0), strand_contrast);

	float density = arm * mix(0.5, 1.0, s);
	// Gas fills the disc, a little brighter inward, gone softly at the mouth (cinematic: no hard edge;
	// the rim below marks the wall).
	float mouth_fade = 1.0 - smoothstep(0.62, 1.0, r);
	float grow = 1.0 + 5.0 * flare;
	float core = exp(-r / (core_size * grow));
	float halo = exp(-r / (halo_size * grow)) * 0.6 * mix(0.6, 1.0, arm);
	float rim = exp(-pow((1.0 - r) / rim_width, 2.0)) * rim_strength;

	vec3 color = gas_color * density * (0.6 + 0.9 * (1.0 - r)) * brightness;
	color = mix(color, core_color * (1.2 + 2.0 * flare), clamp(core * 1.3 + halo, 0.0, 1.0));
	color += gas_color * rim * 1.5;
	ALBEDO = color;
	ALPHA = clamp(density * mouth_fade * 1.6 + core * 1.5 + halo + rim, 0.0, 1.0);
}
