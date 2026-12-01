shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Packed snow for everything that isn't ice: matte and bright where ice is deep and glassy,
// so the two read apart at once. Cheap enough for a phone: two reads of one noise texture.
//
// Set object_space on something that moves (a snowball), so the texture stays put on it.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform bool object_space = false;

group_uniforms Colour;
uniform vec3 snow_lit : source_color = vec3(1.0, 0.97, 0.92);
uniform vec3 snow_shade : source_color = vec3(0.62, 0.68, 0.85);

group_uniforms Surface;
// Noise repeats per metre.
uniform float noise_scale = 0.06;
// Contrast of the drifts.
uniform float drift_amount : hint_range(0.0, 2.0) = 0.8;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.9;
// Brightens the snow a little, for the edges of the slide.
uniform float glow : hint_range(0.0, 1.0) = 0.0;

varying vec3 source_pos;

void vertex() {
	source_pos = object_space ? VERTEX : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = (source_pos.xz + source_pos.y * vec2(0.41, 0.27)) * noise_scale;
	float drift = texture(noise_tex, at).r * 0.65 + texture(noise_tex, at * 4.3 + 0.21).r * 0.35;
	vec3 albedo = mix(snow_shade, snow_lit, clamp((drift - 0.5) * drift_amount * 2.0 + 0.65, 0.0, 1.0));
	ALBEDO = albedo;
	ROUGHNESS = roughness_amount;
	METALLIC = 0.0;
	SPECULAR = 0.2;
	EMISSION = albedo * glow;
}
