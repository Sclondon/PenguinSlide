shader_type spatial;
// The jellies' soft light on the penguin they circle: a second, see-through draw of its own
// meshes (material_overlay), so its own materials don't change. Only for the player's penguin.
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled;

// Where each jelly is in the world, and how bright (0: none). Set by scripts/jelly_guard.gd.
uniform vec4 lamps[3];
uniform vec3 light_colour : source_color = vec3(0.50, 0.62, 1.0);
uniform float amount : hint_range(0.0, 4.0) = 1.0;

varying float lit;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	lit = 0.0;
	for (int k = 0; k < 3; k++) {
		vec3 to = lamps[k].xyz - at;
		float far = length(to);
		float faces = max(0.0, 0.25 + 0.75 * dot(n, to / max(far, 0.001)));
		lit += lamps[k].w * faces * faces / (0.35 + far * far);
	}
}

void fragment() {
	ALBEDO = light_colour;
	ALPHA = min(0.7, lit * 0.42 * amount);
}
