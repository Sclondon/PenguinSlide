shader_type spatial;
// Ice, for the slide and for the icebergs. Cheap enough for a phone: three reads of one
// small noise texture, no noise sums. Double-sided, like the snow.
//
// On the slide (along_track), UV.x runs -1..1 across the trough and UV.y is metres along
// it. The floor is deep teal and the walls get paler as they rise, so the shape of a bend
// shows from far off; carved grooves run the way the slide goes; the top edge is frosted.
render_mode cull_disabled, specular_schlick_ggx, diffuse_burley;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform bool along_track = false;

group_uniforms Colour;
uniform vec3 ice_deep : source_color = vec3(0.02, 0.26, 0.33);
uniform vec3 ice_shallow : source_color = vec3(0.3, 0.72, 0.74);
uniform vec3 frost_color : source_color = vec3(0.93, 0.97, 1.0);
uniform vec3 rim_color : source_color = vec3(1.0, 0.8, 0.55);

group_uniforms Surface;
// Noise repeats per metre.
uniform float noise_scale = 0.03;
uniform float frost_amount : hint_range(0.0, 1.0) = 0.25;
uniform float rough_clear : hint_range(0.0, 1.0) = 0.45;
uniform float rough_frost : hint_range(0.0, 1.0) = 0.7;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.3;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.12;

group_uniforms Grooves;
// Grooves from the middle to the edge.
uniform float groove_count = 9.0;
uniform float groove_strength : hint_range(0.0, 1.0) = 0.5;
// Where up the wall the frosted edge starts (0 middle, 1 edge).
uniform float edge_frost : hint_range(0.0, 1.0) = 0.86;
// Along the dips between hills (the mesh says where): a soft band down the middle, so a row
// of hills shows from far off.
uniform vec3 dip_color : source_color = vec3(0.16, 0.24, 0.62);
uniform float dip_strength : hint_range(0.0, 1.0) = 0.55;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float body = texture(noise_tex, (world_pos.xz + world_pos.y * 0.37) * noise_scale).r;
	float patches = texture(noise_tex, world_pos.zx * noise_scale * 0.31 + 0.37).r;
	float frost = smoothstep(1.0 - frost_amount, 1.1 - frost_amount * 0.5, patches);
	vec3 albedo;
	if (along_track) {
		float side = abs(UV.x);
		float wall = smoothstep(0.2, 0.95, side);
		albedo = mix(ice_deep, ice_shallow, clamp(wall * 0.85 + (body - 0.5) * 0.35, 0.0, 1.0));
		// long, uneven scratches down the slide; they fade out before they could shimmer
		float wobble = texture(noise_tex, vec2(UV.x * 0.35, UV.y * 0.006)).r;
		float line = UV.x * groove_count + wobble * 1.6;
		float width = fwidth(line);
		float groove = smoothstep(0.34, 0.5, abs(fract(line) - 0.5));
		groove *= (1.0 - smoothstep(0.25, 0.7, width)) * smoothstep(0.35, 0.6, wobble * 0.5 + body * 0.5);
		albedo = mix(albedo, ice_shallow * 1.15, groove * groove_strength);
		albedo = mix(albedo, dip_color, smoothstep(0.35, 1.0, COLOR.r) * (1.0 - smoothstep(0.35, 0.8, side)) * dip_strength);
		frost = max(frost * 0.4, smoothstep(edge_frost, 1.0, side + (body - 0.5) * 0.12));
	} else {
		float steep = 1.0 - clamp(world_normal.y, 0.0, 1.0);
		albedo = mix(ice_shallow, ice_deep, clamp(body * 0.8 + steep * 0.35, 0.0, 1.0));
	}
	albedo = mix(albedo, frost_color, frost * 0.9);

	float rim = 1.0 - clamp(dot(NORMAL, normalize(VIEW)), 0.0, 1.0);
	ALBEDO = albedo;
	ROUGHNESS = mix(rough_clear, rough_frost, frost);
	METALLIC = 0.0;
	SPECULAR = specular_amount;
	EMISSION = rim_color * rim * rim * rim * rim * rim_strength;
}
