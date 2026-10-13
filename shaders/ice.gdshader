shader_type spatial;
// Double-sided, like the snow shader, so the extruded CSGPolygon3D track shows regardless
// of polygon winding.
render_mode cull_disabled, specular_schlick_ggx, diffuse_burley;

#include "res://shaders/noise.gdshaderinc"

// Procedural ice for the slide tracks. Everything is driven from WORLD position, so the
// look is identical no matter how the track is scaled or how the CSG stretches UVs along
// the path — and it never seams between the trough floor and the walls.
//
// The surface is built in layers:
//   1. mottled blue base (deep colour in the dense/thick patches)
//   2. frost patches   -> lighten + roughen, so the ice isn't a uniform mirror
//   3. crack veins     -> thin darker lines through the body of the ice
//   4. fresnel rim     -> glassy sheen at grazing angles (what sells "ice" over "blue plastic")
//   5. sparkle         -> tiny view-dependent glints off the frost
// A faint checkerboard is kept on top (checker_strength) so the track still works as a
// ruler for gauging size and speed; set it to 0.0 for pure ice.

group_uniforms Colour;
uniform vec3 ice_deep : source_color = vec3(0.24, 0.45, 0.68);
uniform vec3 ice_shallow : source_color = vec3(0.78, 0.90, 0.98);
uniform vec3 frost_color : source_color = vec3(0.94, 0.97, 1.0);
uniform vec3 rim_color : source_color = vec3(0.72, 0.90, 1.0);

group_uniforms Surface;
// World-units per noise cell. Smaller = bigger, broader ice patches.
uniform float noise_scale = 0.09;
// How much of the surface is frosted-over vs. clear polished ice.
uniform float frost_amount : hint_range(0.0, 1.0) = 0.45;
// Depth of the crack veins running through the ice.
uniform float crack_amount : hint_range(0.0, 1.0) = 0.35;
uniform float crack_scale = 0.35;
// Polished ice roughness -> frosted roughness.
uniform float rough_clear : hint_range(0.0, 1.0) = 0.04;
uniform float rough_frost : hint_range(0.0, 1.0) = 0.55;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.85;
// Strength of the fake bumpiness derived from the noise gradient.
uniform float bump_strength : hint_range(0.0, 1.0) = 0.25;

group_uniforms Sheen;
uniform float fresnel_power : hint_range(0.5, 8.0) = 3.5;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.7;
uniform float sparkle_amount : hint_range(0.0, 2.0) = 0.8;
uniform float sparkle_scale = 3.0;

group_uniforms Gauge;
// Faint checkerboard kept as a speed/size ruler. 0.0 disables it.
uniform float checker_strength : hint_range(0.0, 1.0) = 0.06;
uniform float square_size = 1.0;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wp = world_pos * noise_scale;

	// --- 1. mottled base -----------------------------------------------------
	float body = fbm(wp);
	// Walls of the trough read a touch deeper than the polished floor, so the
	// channel has some sense of thickness.
	float wall = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	float depth = clamp(body * 1.15 + wall * 0.35, 0.0, 1.0);
	vec3 albedo = mix(ice_shallow, ice_deep, depth);

	// --- 2. frost patches ----------------------------------------------------
	float frost_n = fbm(wp * 0.45 + vec3(11.3, 4.7, 21.9));
	float frost = smoothstep(0.62 - frost_amount * 0.42, 0.78, frost_n);
	albedo = mix(albedo, frost_color, frost * 0.85);

	// --- 3. crack veins ------------------------------------------------------
	float crack = veins(world_pos * crack_scale + vec3(3.1, 7.7, 1.3));
	albedo *= 1.0 - crack * crack_amount * 0.55;

	// --- faint gauge checker -------------------------------------------------
	if (checker_strength > 0.0) {
		albedo *= 1.0 - checker_tint(world_pos, world_normal, square_size) * checker_strength;
	}

	// --- 4. bumpiness from the noise gradient --------------------------------
	// Cheap finite-difference normal perturbation, pushed into view space to match NORMAL.
	float e = 0.35;
	vec3 grad = vec3(
		fbm(wp + vec3(e, 0.0, 0.0)) - body,
		fbm(wp + vec3(0.0, e, 0.0)) - body,
		fbm(wp + vec3(0.0, 0.0, e)) - body);
	vec3 n = normalize(NORMAL - (VIEW_MATRIX * vec4(grad, 0.0)).xyz * bump_strength * 4.0);
	NORMAL = n;

	// --- 5. sheen: fresnel rim + sparkle -------------------------------------
	float fres = pow(1.0 - clamp(dot(n, normalize(VIEW)), 0.0, 1.0), fresnel_power);
	float glint = hash13(floor(world_pos * sparkle_scale));
	float sparkle = smoothstep(0.965, 1.0, glint) * (0.35 + frost) * sparkle_amount;

	ALBEDO = albedo;
	ROUGHNESS = mix(rough_clear, rough_frost, frost);
	METALLIC = 0.0;
	SPECULAR = specular_amount;
	EMISSION = rim_color * fres * rim_strength + vec3(sparkle) * fres;
}
