// Jump point vortex, ported from the Blender 2.7 material in C@rtman's freeware "Jump Point".
// Apply to the VortexOut mesh's "VortexOutMat" surface. All maths is done in the
// mesh's original Blender coordinates (X runs along the tunnel, far tip to mouth).
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform sampler2D streaks : source_color, repeat_enable, filter_linear;
uniform sampler2D edge_fade : repeat_disable, filter_linear;
uniform vec3 base_color = vec3(0.0, 0.0, 0.564);
uniform vec3 streak_color_1 = vec3(0.504, 1.0, 1.0);
uniform vec3 streak_color_2 = vec3(0.063, 0.551, 1.0);
uniform float brightness = 1.3;
/** Positive: the swirl flows out of the mouth (blue exit); negative: inward (yellow entry). */
uniform float swirl_speed = 1.0;
/** Along the funnel (0 tip, 1 mouth): black below the first, full colour above the second. */
uniform float core_black = 0.08;
uniform float core_edge = 0.68;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
/** Negative: animate from TIME. Otherwise freeze at this Blender frame (for comparing). */
uniform float frozen_frame = -1.0;

const float FPS = 25.0;
const float MESH_MIN_X = -0.05885;
const float MESH_MAX_X = 41.998477;
const float SWIRL_SCALE = 2.4047;
// The swirl pattern repeats every this many units of travel.
const float TRAVEL_PERIOD = 12.0235;

varying vec3 blender_local;

void vertex() {
	// glTF stores Blender (x, y, z) as (x, z, -y).
	blender_local = vec3(VERTEX.x, -VERTEX.z, VERTEX.y);
}

// Blender 2.79 texture brightness / contrast.
float bricont(float v, float bright, float contrast) {
	return clamp((v - 0.5) * contrast + bright - 0.5, 0.0, 1.0);
}

vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

float streak(vec2 swirl_uv, vec2 scale) {
	vec2 uv = (swirl_uv - 0.5) * scale + 0.5;
	// textureLod: no mip seam where the angle wraps round.
	return bricont(textureLod(streaks, vec2(uv.x, 1.0 - uv.y), 0.0).r, 1.1587, 0.5736);
}

void fragment() {
	vec3 b = blender_local;
	// Where the mesh sat in the original scene when fully open.
	vec3 world = vec3(0.9994 * b.x - 24.4103, -1.2841 * b.z + 0.2188, 0.954 * b.y);

	// The original drove the texture from a helper object sliding and turning steadily.
	float frame = frozen_frame < 0.0 ? 1.0 + TIME * FPS * swirl_speed : frozen_frame;
	float travel = mod(0.175 * (frame - 1.0), TRAVEL_PERIOD);
	float angle = 1.570796 + 0.043633 * (frame - 1.0);
	float c = cos(angle);
	float s = sin(angle);
	vec3 e = vec3(world.x - (-23.0 + travel),
			c * world.y + s * world.z,
			-s * world.y + c * world.z) / SWIRL_SCALE;

	vec2 tube = vec2(0.5 - atan(e.z, e.y) / TAU, (e.x + 1.0) * 0.5);
	vec3 color = mix(base_color, streak_color_1, streak(tube, vec2(3.0, -0.4)));
	color = mix(color, streak_color_2, clamp(streak(tube, vec2(5.0, -0.4)) * 0.748, 0.0, 1.0));

	// 0 at the far tip, 1 at the mouth.
	float along = (b.x - MESH_MIN_X) / (MESH_MAX_X - MESH_MIN_X);
	// Dark far end: sizes matched by eye to the on-screen jump point.
	float glow = 0.761 * smoothstep(core_black, core_edge, along);
	// Soft mouth.
	float alpha = bricont(textureLod(edge_fade, vec2(along), 0.0).r, 0.9365, 1.0);

	// The Blender reference was displayed without an sRGB curve; match it.
	ALBEDO = to_linear(clamp(color * glow * brightness, 0.0, 1.0));
	ALPHA = pow(alpha, 2.2) * opacity;
}
