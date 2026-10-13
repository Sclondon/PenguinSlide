shader_type spatial;
// Unshaded: all the toon shading is done by hand from `sun_direction`, so the banding is
// exact and predictable rather than at the mercy of the lighting pipeline. cull_disabled so
// the surface still draws when the camera drops below the waterline.
render_mode unshaded, cull_disabled;

#include "res://shaders/noise.gdshaderinc"

// Stylized ocean surrounding the ice island.
//
// Waves are a sum of directional sines with VERTICAL displacement only. That choice is what
// makes the whole thing cheap and clean: because xz is untouched by the displacement, the
// height field can be re-evaluated in the fragment stage at the interpolated world xz and
// the analytic gradient there is EXACTLY right — normal quality is completely decoupled from
// how finely the plane is tessellated. (Gerstner waves displace xz too, which breaks that.)
//
// Shoreline foam needs no depth texture — Compatibility has none. The island is a known
// axis-aligned box, so a 2D box SDF gives exact distance-to-shore for free.

group_uniforms Colour;
uniform vec3 deep_color : source_color = vec3(0.06, 0.22, 0.36);
uniform vec3 shallow_color : source_color = vec3(0.18, 0.52, 0.66);
uniform vec3 foam_color : source_color = vec3(0.96, 0.99, 1.0);
// Match the sky's horizon colour so the far edge of the plane dissolves instead of ending.
uniform vec3 horizon_color : source_color = vec3(0.75, 0.85, 0.95);
uniform vec3 underwater_color : source_color = vec3(0.05, 0.15, 0.26);
// How dark the unlit side of the toon terminator goes.
uniform float shadow_tint : hint_range(0.0, 1.0) = 0.82;
uniform float toon_terminator : hint_range(-1.0, 1.0) = 0.25;
uniform int color_bands : hint_range(2, 8) = 4;

group_uniforms Waves;
uniform float wave_amplitude = 0.55;
uniform float wave_length = 34.0;
uniform float wave_speed = 0.6;
uniform float wave_dir_deg = 25.0;
// Each octave turns this far from the previous one, so the swell isn't a single ridge.
uniform float wave_spread_deg = 55.0;
uniform float wave_gain : hint_range(0.0, 1.0) = 0.55;
uniform float wave_lacunarity = 1.9;
// Pushes crests pointy and troughs flat. Most of the "stylized" lives here.
uniform float wave_sharpen : hint_range(0.0, 1.0) = 0.35;

group_uniforms Foam;
// Island footprint in world XZ — must match the Course/Floor CSGBox.
uniform vec2 island_center = vec2(0.0, 102.5);
uniform vec2 island_half = vec2(80.0, 142.5);
uniform float foam_width = 6.0;
// Surf running up and back down the ice.
uniform float foam_pulse = 0.7;
// Breaks the rectangle's outline so the shore doesn't read as a box.
uniform float foam_break = 3.5;
uniform float foam_noise_scale = 0.06;
// Wave height above which a crest foams over.
uniform float foam_crest_height = 0.42;
uniform float foam_crest_amount : hint_range(0.0, 1.0) = 0.85;

group_uniforms Sheen;
// Direction TOWARD the sun. Defaults to match the Playground's Sun node.
uniform vec3 sun_direction = vec3(0.0, 0.55, -0.83);
uniform float fresnel_power = 4.0;
uniform float fresnel_strength : hint_range(0.0, 1.0) = 0.85;
uniform float glint_power = 90.0;
uniform float glint_threshold : hint_range(0.0, 1.0) = 0.35;
uniform float glint_strength : hint_range(0.0, 2.0) = 0.6;
uniform vec3 glint_color : source_color = vec3(1.0, 0.98, 0.9);

group_uniforms Distance;
// Wave detail fades out with distance. Without this the far ocean aliases into a field of
// sparkling noise, because one pixel covers many wavelengths. Flattening it instead makes the
// distance read as calm open water, which is what then blends cleanly into the horizon.
uniform float detail_fade_start = 500.0;
uniform float detail_fade_end = 2600.0;

varying vec3 world_pos;

// Fixed count: a const bound keeps this safe on the older GL drivers Compatibility exists
// to support.
const int WAVE_OCTAVES = 4;

// Water height at world xz, plus its exact gradient (dh/dx, dh/dz). Evaluated identically in
// vertex (for displacement) and fragment (for the normal), so the two can never disagree.
float ocean_height(vec2 p, float t, out vec2 grad) {
	float amp = wave_amplitude;
	float len = wave_length;
	float ang = radians(wave_dir_deg);
	float h = 0.0;
	grad = vec2(0.0);
	for (int i = 0; i < WAVE_OCTAVES; i++) {
		vec2 d = vec2(cos(ang), sin(ang));
		float k = TAU / max(0.5, len);
		// Deep-water dispersion, so long swells travel faster than short chop.
		float w = sqrt(9.81 * k) * wave_speed;
		float ph = dot(d, p) * k + t * w;
		float e = mix(1.0, 2.5, wave_sharpen);
		// max() guards pow(0, e-1) going non-finite if sharpen is ever dialled below 1.
		float b = max(sin(ph) * 0.5 + 0.5, 1e-4);
		float u = pow(b, e);
		float du = e * pow(b, e - 1.0) * 0.5 * cos(ph);  // d(u)/d(phase)
		h += amp * (u - 0.5);
		grad += amp * du * k * d;
		amp *= wave_gain;
		len /= wave_lacunarity;
		ang += radians(wave_spread_deg);
	}
	return h;
}

void vertex() {
	// The ocean plane is never rotated or scaled, so local y and world y are the same axis
	// and we can displace VERTEX directly without inverting the model matrix.
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 g;
	float h = ocean_height(wp.xz, TIME, g);
	VERTEX.y += h;
	world_pos = vec3(wp.x, wp.y + h, wp.z);
}

void fragment() {
	// Re-evaluate at this fragment's world xz: exact normal, independent of tessellation.
	vec2 g;
	float h = ocean_height(world_pos.xz, TIME, g);

	// Flatten both the height and its gradient with distance, so far water goes smooth and
	// mid-toned rather than shimmering. Scaling h too means the toon bands and crest foam fade
	// out along with the normals, instead of banding hard against calm water.
	float cam_dist = length(CAMERA_POSITION_WORLD - world_pos);
	float detail = 1.0 - smoothstep(detail_fade_start, detail_fade_end, cam_dist);
	h *= detail;
	g *= detail;

	vec3 n = normalize(vec3(-g.x, 1.0, -g.y));
	if (!FRONT_FACING) {
		n = -n;
	}

	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 sun = normalize(sun_direction);

	// --- toon body -----------------------------------------------------------
	// Band on WAVE HEIGHT, not on the light term: bands locked to the height field travel
	// along with the crests, whereas bands on N.L slide around as the camera moves.
	float hn = clamp(h / max(0.01, wave_amplitude * 1.6) * 0.5 + 0.5, 0.0, 1.0);
	float band = floor(hn * float(color_bands)) / max(1.0, float(color_bands - 1));
	vec3 col = mix(deep_color, shallow_color, band);

	// One hard toon terminator from the sun on top of that.
	col *= mix(shadow_tint, 1.0, step(toon_terminator, dot(n, sun)));

	// --- foam ----------------------------------------------------------------
	// 2D box SDF: distance from this fragment to the island's footprint.
	vec2 d2 = abs(world_pos.xz - island_center) - island_half;
	float shore = length(max(d2, vec2(0.0))) + min(max(d2.x, d2.y), 0.0);

	float foam = 0.0;
	// Only pay for fbm inside the surf band. It's 4 octaves of 8 hashes and easily the most
	// expensive thing here, and this branch is spatially coherent so it costs nothing.
	if (shore < foam_width * 2.5) {
		float breathe = 0.6 + 0.4 * sin(TIME * foam_pulse - shore * 0.12);
		float broken = (fbm(vec3(world_pos.xz * foam_noise_scale, TIME * 0.04)) - 0.5) * foam_break;
		float edge = max(0.2, foam_width * breathe + broken);
		foam = 1.0 - smoothstep(edge * 0.75, edge, shore);
		foam = step(0.5, foam);  // hard toon edge
	}
	// Crest foam wherever the swell tops out, stepped the same way so the two foams match.
	foam = max(foam, step(foam_crest_height, h) * foam_crest_amount);
	col = mix(col, foam_color, clamp(foam, 0.0, 1.0));

	// --- horizon + glint -----------------------------------------------------
	// Fresnel toward the sky's horizon colour, so the plane fades upward into the sky.
	float fres = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), fresnel_power);
	col = mix(col, horizon_color, clamp(fres * fresnel_strength, 0.0, 1.0));

	// Stepped sun glint: a hard sparkle patch rather than a plastic highlight.
	vec3 half_vec = normalize(sun + view_dir);
	col += glint_color * step(glint_threshold, pow(max(dot(n, half_vec), 0.0), glint_power)) * glint_strength;

	if (!FRONT_FACING) {
		col = underwater_color;
	}
	// Unshaded: ALBEDO is the final colour.
	ALBEDO = col;
}
