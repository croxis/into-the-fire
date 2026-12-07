// The sky of a star system or the title screen (SpaceBackdrop): its background
// nebulae (Nebula), drawn before anything else and at infinity, so nothing
// follows the camera and nothing depends on world coordinates. Metal reflects
// them, and the reflection panorama too, which is reflected but never drawn
// (the star field draws the stars). The maths of where a direction falls on
// a nebula is Nebula.uv_at's: keep the two alike.
shader_type sky;

const int MAX_NEBULAE = 4;  // SpaceBackdrop.MAX_NEBULAE

uniform int nebula_count = 0;
uniform sampler2D nebula_texture[MAX_NEBULAE] : source_color, filter_linear, repeat_disable;
// Each nebula's frame: its centre, up and right.
uniform vec3 nebula_forward[MAX_NEBULAE];
uniform vec3 nebula_up[MAX_NEBULAE];
uniform vec3 nebula_right[MAX_NEBULAE];
// Width and height (radians), edge fade, and whether it wraps round (1).
uniform vec4 nebula_size[MAX_NEBULAE];
// Tint times energy.
uniform vec3 nebula_color[MAX_NEBULAE];

uniform sampler2D reflection : source_color, filter_linear_mipmap;
uniform bool has_reflection = false;
uniform float reflection_energy = 1.0;

vec3 nebula(int i, vec3 dir) {
	float across = atan(dot(dir, nebula_right[i]), dot(dir, nebula_forward[i]));
	float up = asin(clamp(dot(dir, nebula_up[i]), -1.0, 1.0));
	vec2 uv = vec2(0.5 + across / nebula_size[i].x, 0.5 - up / nebula_size[i].y);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec3(0.0);
	}
	float fade = nebula_size[i].z;
	float edge = fade > 0.0 ? smoothstep(0.0, fade, min(uv.y, 1.0 - uv.y)) : 1.0;
	if (nebula_size[i].w < 0.5 && fade > 0.0) {
		edge *= smoothstep(0.0, fade, min(uv.x, 1.0 - uv.x));
	}
	// Level 0: atan jumps where a wrapped band meets itself, and derivatives
	// there would pick a tiny mip, drawing a seam.
	vec4 texel;
	if (i == 0) texel = textureLod(nebula_texture[0], uv, 0.0);
	else if (i == 1) texel = textureLod(nebula_texture[1], uv, 0.0);
	else if (i == 2) texel = textureLod(nebula_texture[2], uv, 0.0);
	else texel = textureLod(nebula_texture[3], uv, 0.0);
	return texel.rgb * texel.a * nebula_color[i] * edge;
}

void sky() {
	vec3 c = vec3(0.0);
	for (int i = 0; i < nebula_count; i++) {
		c += nebula(i, EYEDIR);
	}
	if (AT_CUBEMAP_PASS && has_reflection) {
		c += texture(reflection, SKY_COORDS).rgb * reflection_energy;
	}
	COLOR = c;
}
