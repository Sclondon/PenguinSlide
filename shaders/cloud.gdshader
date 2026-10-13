shader_type spatial;
// Opaque and unshaded. Opaque is the whole trick for a cluster of overlapping spheres: they
// union into one solid mass with zero sorting cost, where transparency would give sorting
// artifacts everywhere the puffs overlap. Unshaded because the toon banding is done by hand
// from `sun_direction`, which keeps it exact and consistent.
render_mode unshaded, cull_back;

// Stylized fluffy cloud, for the puffs of a MultiMesh cloud field.

group_uniforms Colour;
uniform vec3 lit_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 shade_color : source_color = vec3(0.58, 0.68, 0.86);
uniform vec3 rim_color : source_color = vec3(1.0, 0.98, 0.92);
// Direction TOWARD the sun. Defaults to match the Playground's Sun node.
uniform vec3 sun_direction = vec3(0.0, 0.55, -0.83);
uniform int bands : hint_range(2, 8) = 3;
uniform float rim_power = 2.5;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.35;

group_uniforms Mass;
// How much of the shading comes from the individual sphere's own normal rather than from the
// cloud layer's vertical gradient. Keep this a minority share — push it up and the separate
// balls reassert themselves instead of reading as one mass.
uniform float form_weight : hint_range(0.0, 1.0) = 0.3;
// Should track the cloud field's altitude band.
uniform float cloud_base_y = 82.0;
uniform float cloud_layer_height = 26.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 tint;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	tint = COLOR.rgb;  // per-instance tint from the MultiMesh
}

void fragment() {
	// Height within the cloud LAYER, not within this sphere. Shading every puff from one
	// shared vertical gradient is the single thing that stops a sphere cluster reading as a
	// bag of marbles: they all get the same bright-top / blue-underside ramp.
	float mass_up = clamp((world_pos.y - cloud_base_y) / max(1.0, cloud_layer_height), 0.0, 1.0);
	float ndl = dot(world_normal, normalize(sun_direction)) * 0.5 + 0.5;
	// Blend a minority of the per-sphere term back in so the mass still has some form.
	float lit = mix(mass_up, ndl, form_weight);

	// floor(x*n + 0.5)/n keeps a band centred on both 0 and 1, so there are no half-width
	// bands at the extremes — which is very visible at only 3 bands.
	float band = floor(lit * float(bands) + 0.5) / float(bands);
	vec3 col = mix(shade_color, lit_color, band) * tint;

	// Rim lighten: a cheap stand-in for light scattering through the cloud's edge.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
	col += rim_color * pow(1.0 - clamp(dot(world_normal, view_dir), 0.0, 1.0), rim_power) * rim_strength;

	ALBEDO = col;
}
