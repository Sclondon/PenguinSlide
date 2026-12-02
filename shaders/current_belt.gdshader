shader_type spatial;
// Animated moving-water conveyor belt / current strip along the track.
// Scrolls bright cyan-aqua water ribbons, white foam streaks, and directional chevron ripples.
// Plain uniforms only (WebGL 2 safe).
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque;

uniform vec3 water_deep : source_color = vec3(0.08, 0.58, 0.88);
uniform vec3 water_bright : source_color = vec3(0.32, 0.92, 1.0);
uniform vec3 foam_color : source_color = vec3(0.95, 0.99, 1.0);
uniform float flow_speed = 2.6;

void fragment() {
	// UV.x = across (-1..1 mapped 0..1), UV.y = along the belt (in metres / 4)
	float edge = smoothstep(0.0, 0.14, UV.x) * smoothstep(1.0, 0.86, UV.x);
	float t = TIME * flow_speed;
	float across = abs(UV.x - 0.5) * 2.0;
	// Scrolling directional chevrons pointing forward (+UV.y)
	float chev_phase = fract(UV.y * 0.55 - t + across * 0.65);
	float chev = smoothstep(0.72, 0.86, chev_phase) * (1.0 - smoothstep(0.90, 0.98, chev_phase));
	// Streaming water ripples
	float ripple = 0.5 + 0.5 * sin(UV.y * 5.0 - t * 6.0 + sin(UV.x * 18.0) * 1.4);
	float side_foam = smoothstep(0.76, 0.92, across) * (0.65 + 0.35 * sin(UV.y * 7.0 - t * 8.0));

	vec3 col = mix(water_deep, water_bright, ripple * 0.55 + 0.25);
	col = mix(col, foam_color, clamp(chev * 0.82 + side_foam * 0.72, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(edge * (0.76 + chev * 0.22 + side_foam * 0.2), 0.0, 0.96);
}
