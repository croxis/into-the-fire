// Veil over the whole view when a jump point flashes near the camera: a soft haze
// round the gate that grows into a whiteout. Fades out with distance.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

instance uniform float intensity = 0.0;
/** Full strength nearer than this, gone beyond `far_distance` (metres). */
uniform float near_distance = 12000.0;
uniform float far_distance = 35000.0;
/** Lower for the player's Reduce Flashes (FlashSettings). */
uniform float flash_strength = 1.0;

varying vec2 clip_pos;
varying vec2 gate_pos;
varying float strength;

void vertex() {
	// MODELVIEW_MATRIX: precise in the double build (see jump_flash.gdshader).
	vec4 view = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	gate_pos = clip.w > 0.0 ? clip.xy / clip.w : vec2(0.0);
	float distance_to_eye = length(view.xyz);
	// Weaker when the camera faces away from the gate.
	float facing = smoothstep(-0.3, 0.7, -view.z / max(distance_to_eye, 1.0));
	strength = (1.0 - smoothstep(near_distance, far_distance, distance_to_eye)) * mix(0.25, 1.0, facing);
	clip_pos = VERTEX.xy;
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 d = (clip_pos - gate_pos) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
	float haze = exp(-dot(d, d) * 3.5);
	float power = pow(intensity, 1.5);
	float veil = mix(haze * 0.75, mix(0.4, 1.0, haze), power * power * power);
	ALBEDO = vec3(0.88, 0.89, 0.95) * power * veil * strength * flash_strength;
}
