shader_type spatial;
// Boost pad: chevrons running down the track. UV.y runs along the direction of travel.
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec3 hot : source_color = vec3(1.0, 0.86, 0.2);
uniform vec3 base : source_color = vec3(1.0, 0.42, 0.08);

void fragment() {
	vec2 uv = UV;
	float v = uv.y * 3.0 + abs(uv.x - 0.5) * 2.2 - TIME * 2.4;
	float chevron = smoothstep(0.35, 0.5, fract(v)) * (1.0 - smoothstep(0.85, 1.0, fract(v)));
	float edge = smoothstep(0.0, 0.06, uv.x) * smoothstep(0.0, 0.06, 1.0 - uv.x);
	ALBEDO = mix(base, hot, chevron);
	ALPHA = (0.55 + 0.45 * chevron) * edge;
}
