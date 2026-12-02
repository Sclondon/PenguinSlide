shader_type spatial;
// Short, soft down, drawn as shells. After Felt Mouse's felt shader, where each shell is the
// skin pushed out along its normals and cut into fibres by a lattice, so that a tuft stands
// in the same place on every shell. Here:
//  - every shell is in one mesh (scripts/chick.gd makes it), so it is one draw and is
//    skinned once. CUSTOM0 holds the point before it was posed, so the tufts don't swim as
//    he moves, and which shell it is (w, up to 1 at the tips).
//  - the paint is the body's own picture, and the light settings are the body's.
//  - it shrinks to nothing as the camera moves away, so it can be hidden with no pop.
// It is opaque: pixels between the tufts are left out, nothing is blended or sorted, and the
// screen and its depth aren't read.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.7;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
// How far the longest tufts stand off him (metres). UV2.x shortens it by the eyes and goggles.
uniform float fluff_length : hint_range(0.0, 0.1) = 0.018;
// How far the tips hang down, as a share of that.
uniform float droop : hint_range(0.0, 2.0) = 0.45;
// Tufts to a metre. Fewer are bigger and softer, and shimmer less when he is small on screen.
uniform float tufts : hint_range(20.0, 400.0) = 75.0;
// How wide a tuft is at its root, in lattice squares, and how much is left of that at its tip.
uniform float root_size : hint_range(0.1, 1.0) = 0.78;
uniform float tip_share : hint_range(0.0, 1.0) = 0.5;
// Darker at the roots and lighter at the tips, by this much.
uniform float shade : hint_range(0.0, 0.5) = 0.07;
// It starts to shrink this far from the camera, and is gone by the second (metres).
uniform float fade_from = 8.0;
uniform float fade_to = 13.0;

varying vec3 rest;
varying float up_tuft;
varying float tall;
varying float keep;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	rest = CUSTOM0.xyz;
	up_tuft = CUSTOM0.w;
	tall = UV2.x;
	keep = 1.0 - smoothstep(fade_from, fade_to, distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD));
	float reach = fluff_length * tall * keep * up_tuft;
	VERTEX += NORMAL * reach - vec3(0.0, reach * droop * up_tuft, 0.0);
}

void fragment() {
	// bent, so no flat part of him lines up with a whole sheet of the lattice
	vec3 p = (rest + 0.010 * sin(rest.yzx * 41.0) + 0.007 * sin(rest.zxy * 67.0 + 1.7)) * tufts;
	vec3 cell = floor(p);
	float h = hash(cell);
	float h2 = hash(cell + 17.0);
	vec3 off = fract(p) - 0.5 - (vec3(h2, h, fract(h2 * 7.0)) - 0.5) * 0.3;
	float top = 0.55 + 0.45 * h;
	float size = root_size * mix(1.0, tip_share, up_tuft / top) * smoothstep(0.02, 0.2, tall) * keep;
	if (up_tuft > top + 0.001 || dot(off, off) > size * size) {
		discard;
	}
	float tone = 1.0 + shade * keep * (2.0 * up_tuft - 0.9 + 0.7 * (h2 - 0.5));
	ALBEDO = texture(albedo_tex, UV).rgb * tone;
	ROUGHNESS = roughness_amount;
	METALLIC = 0.0;
	SPECULAR = specular_amount;
}
