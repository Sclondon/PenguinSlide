shader_type spatial;
// Double-sided so an extruded CSGPolygon3D track shows regardless of polygon winding.
render_mode cull_disabled;
// World-space checkerboard. Squares are computed from world position (triplanar:
// the projection plane is chosen from the dominant world-normal axis), so every
// surface — flat floor, vertical wall, tilted ramp — shows the same real-world
// square size regardless of how the box is scaled. Handy as a ruler for gauging
// distance and speed.

uniform float square_size = 1.0;
uniform vec3 color_a : source_color = vec3(0.85, 0.85, 0.88);
uniform vec3 color_b : source_color = vec3(0.35, 0.36, 0.40);
uniform float rough = 0.7;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 uv;
	if (n.y >= n.x && n.y >= n.z) {
		uv = world_pos.xz;      // floors / tops
	} else if (n.x >= n.z) {
		uv = world_pos.zy;      // x-facing walls
	} else {
		uv = world_pos.xy;      // z-facing walls
	}
	vec2 cell = floor(uv / square_size);
	float checker = mod(cell.x + cell.y, 2.0);
	ALBEDO = mix(color_a, color_b, checker);
	ROUGHNESS = rough;
}
