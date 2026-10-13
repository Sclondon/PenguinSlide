shader_type spatial;
render_mode cull_disabled, diffuse_burley;

#include "res://shaders/noise.gdshaderinc"

// Procedural packed snow for every non-ice surface. Matte and bright where ice is glassy
// and dark, so the two surfaces read apart instantly — which matters now that they have
// very different friction (see snow_friction in penguin.gd).
//
// Set object_space when the material is on something that MOVES (a snowball). The noise is
// world-driven by default, which is right for static ground but makes the texture swim if
// the mesh travels through it.

group_uniforms Colour;
uniform vec3 snow_lit : source_color = vec3(0.97, 0.98, 1.0);
uniform vec3 snow_shade : source_color = vec3(0.62, 0.71, 0.85);

group_uniforms Surface;
uniform float noise_scale = 0.35;
// Contrast of the drifts / packed lumps in the surface.
uniform float drift_amount : hint_range(0.0, 1.0) = 0.5;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.88;
uniform float bump_strength : hint_range(0.0, 1.0) = 0.35;
// Sample the noise in model space instead of world space, for moving objects.
uniform bool object_space = false;

group_uniforms Sparkle;
// The giveaway of fresh snow: tiny hard glints that pop as the view moves.
uniform float sparkle_amount : hint_range(0.0, 3.0) = 1.1;
uniform float sparkle_scale = 6.0;
uniform float sparkle_threshold : hint_range(0.8, 1.0) = 0.972;

group_uniforms Gauge;
uniform float checker_strength : hint_range(0.0, 1.0) = 0.05;
uniform float square_size = 1.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 object_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	object_pos = VERTEX;
}

void fragment() {
	vec3 src = object_space ? object_pos : world_pos;
	vec3 p = src * noise_scale;

	// Drifts: broad lumps of packed snow, lit crests into blue-grey hollows.
	float drift = fbm(p);
	float shade = clamp((drift - 0.5) * drift_amount * 2.0 + 0.5, 0.0, 1.0);
	vec3 albedo = mix(snow_shade, snow_lit, shade);

	// Faint gauge checker (skipped on moving objects, where it would swim).
	if (checker_strength > 0.0 && !object_space) {
		albedo *= 1.0 - checker_tint(world_pos, world_normal, square_size) * checker_strength;
	}

	// Bumpiness from the noise gradient, pushed into view space to match NORMAL.
	float e = 0.6;
	vec3 grad = vec3(
		fbm(p + vec3(e, 0.0, 0.0)) - drift,
		fbm(p + vec3(0.0, e, 0.0)) - drift,
		fbm(p + vec3(0.0, 0.0, e)) - drift);
	vec3 n = normalize(NORMAL - (VIEW_MATRIX * vec4(grad, 0.0)).xyz * bump_strength * 4.0);
	NORMAL = n;

	// Sparkle: sparse hard glints that only fire near grazing angles.
	float glint = hash13(floor(src * sparkle_scale));
	float facing = clamp(dot(n, normalize(VIEW)), 0.0, 1.0);
	float sparkle = smoothstep(sparkle_threshold, 1.0, glint) * sparkle_amount * (0.35 + 0.65 * facing);

	ALBEDO = albedo;
	ROUGHNESS = roughness_amount;
	METALLIC = 0.0;
	SPECULAR = 0.25;
	EMISSION = vec3(sparkle);
}
