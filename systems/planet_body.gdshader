// A planet or moon seen from space (prototype): a textured sphere lit by the
// system's sun, with a rim of atmosphere. Put it on a SphereMesh.
//
// The texture is looked up by direction from the planet's centre, not by the
// mesh's UVs, so the poles do not pinch and the same maths takes a cubemap
// later (procedural planets). The direction is in the mesh's own space, so
// turning the node turns the planet (axial tilt, spin).
shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);

// Rim: the atmosphere seen edge-on, strongest on the sunlit limb.
uniform vec3 atmosphere_color : source_color = vec3(0.45, 0.65, 1.0);
uniform float atmosphere_strength : hint_range(0.0, 4.0) = 1.0;
uniform float atmosphere_power : hint_range(0.5, 8.0) = 3.0;

// Lights on the night side (cities); a black map means none.
uniform sampler2D night_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float night_energy : hint_range(0.0, 8.0) = 1.0;

// Rings (BodyLook.ring_*): they shade the planet. ring_outer 0 means none.
uniform sampler2D ring_profile : source_color, filter_linear, repeat_disable, hint_default_transparent;
uniform float ring_inner = 0.0;
uniform float ring_outer = 0.0;

varying vec3 local_dir;
varying vec3 view_pos;  // light() has no VERTEX
varying vec3 center_view;
varying vec3 axis_view;
varying float radius_view;
varying vec3 night_lights;  // set in fragment(), used by light()

void vertex() {
	local_dir = normalize(VERTEX);
	view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	center_view = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	axis_view = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	radius_view = length((MODELVIEW_MATRIX * vec4(0.5, 0.0, 0.0, 0.0)).xyz);
}

// How much of the sun the rings let through at [param point] (view space):
// follow the ray to the sun to the ring plane and read the ring there.
float ring_light(vec3 point, vec3 to_light) {
	if (ring_outer <= 0.0) {
		return 1.0;
	}
	float along = dot(to_light, axis_view);
	if (abs(along) < 1e-4) {
		return 1.0;
	}
	float t = dot(center_view - point, axis_view) / along;
	if (t <= 0.0) {
		return 1.0;
	}
	float r = length(point + to_light * t - center_view) / radius_view;
	float u = (r - ring_inner) / (ring_outer - ring_inner);
	if (u < 0.0 || u > 1.0) {
		return 1.0;
	}
	return 1.0 - textureLod(ring_profile, vec2(u, 0.5), 0.0).a;
}

// Longitude and latitude as a texture coordinate. The map's middle is at -Z,
// and east is to the right seen from outside (towards -X there).
vec2 equirect(vec3 d) {
	return vec2(0.5 + atan(-d.x, -d.z) / (2.0 * PI), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / PI);
}

void fragment() {
	vec2 uv = equirect(normalize(local_dir));
	// atan jumps from 1 to 0 at longitude 180, and the derivatives there
	// would pick the smallest mip and draw a seam. Take the smaller of the
	// derivatives of u and of u shifted half a turn (it has its jump
	// elsewhere), the same fix the sky shader uses for wrapped nebulae.
	float u2 = fract(uv.x + 0.5);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (abs(dFdx(u2)) < abs(dx.x)) {
		dx.x = dFdx(u2);
	}
	if (abs(dFdy(u2)) < abs(dy.x)) {
		dy.x = dFdy(u2);
	}
	ALBEDO = textureGrad(albedo_map, uv, dx, dy).rgb * tint;
	ROUGHNESS = 1.0;
	night_lights = textureGrad(night_map, uv, dx, dy).rgb * night_energy;
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * max(facing, 0.0) * ring_light(view_pos, LIGHT) / PI;
	// Night lights show where the sun does not shine.
	SPECULAR_LIGHT += night_lights * (1.0 - smoothstep(-0.1, 0.1, facing));
	// The rim glows where the surface turns away from the eye and the sun
	// shines on it, and fades softly over the terminator.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), atmosphere_power);
	float sunlit = smoothstep(-0.15, 0.35, facing);
	SPECULAR_LIGHT += atmosphere_color * LIGHT_COLOR * ATTENUATION * rim * sunlit * atmosphere_strength / PI;
}
