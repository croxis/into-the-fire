// A planet's ring (prototype): a flat quad on the planet's equator, cut to
// an annulus here and coloured and made see-through by a 1D profile
// (BodyLook.ring_profile). Lit from both sides, a little less from the far
// side; the planet's shadow falls across it, worked out here from the light
// direction and the planet's size, so no one has to tell the shader where
// the sun is. (The rings' shadow on the planet is planet_body.gdshader's.)
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D ring_profile : source_color, filter_linear_mipmap, repeat_disable;
// Inner and outer edge, in planet radii.
uniform float inner_ratio = 1.3;
uniform float outer_ratio = 2.3;
// The planet's radius in this mesh's units (the quad is outer_ratio across
// the planet's sphere of radius 0.5).
uniform float planet_radius = 0.5;

varying vec3 local_pos;
varying vec3 view_pos;  // light() has no VERTEX
varying vec3 center_view;
varying float radius_view;

void vertex() {
	local_pos = VERTEX;
	view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	center_view = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	radius_view = length((MODELVIEW_MATRIX * vec4(planet_radius, 0.0, 0.0, 0.0)).xyz);
}

void fragment() {
	float r = length(local_pos.xz) / planet_radius;
	float u = (r - inner_ratio) / (outer_ratio - inner_ratio);
	if (u < 0.0 || u > 1.0) {
		discard;
	}
	vec4 p = texture(ring_profile, vec2(u, 0.5));
	ALBEDO = p.rgb;
	ALPHA = p.a;
	ROUGHNESS = 1.0;
}

// 1 in the sun, 0 in the planet's shadow, soft over the edge.
float planet_shadow(vec3 point, vec3 to_light) {
	vec3 oc = point - center_view;
	float b = dot(oc, to_light);
	float c = dot(oc, oc) - radius_view * radius_view;
	float disc = b * b - c;
	if (b >= 0.0 || disc <= 0.0) {
		return 1.0;
	}
	// How deep into the shadow cone the ray passes, 0 at the edge.
	float depth = sqrt(disc) / radius_view;
	return 1.0 - smoothstep(0.0, 0.04, depth);
}

void light() {
	float shadow = planet_shadow(view_pos, LIGHT);
	float side = 0.3 + 0.7 * abs(dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * side * shadow / PI;
}
