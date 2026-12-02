shader_type spatial;
// Invincibility dither blink shader matching penguin_cel.gdshader's exact colours, patterns, and lighting.
render_mode cull_disabled, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform int pattern_kind = 0;
uniform vec3 primary_col : source_color = vec3(0.90, 0.24, 0.24);
uniform vec3 accent_col : source_color = vec3(0.98, 0.96, 0.90);
uniform float cel_mode : hint_range(0.0, 1.0) = 1.0;
uniform vec3 shade : source_color = vec3(0.54, 0.60, 0.78);
uniform vec3 rim_color : source_color = vec3(0.95, 0.98, 1.0);
uniform float wrap = 0.08;
uniform float core_cut = 0.68;
uniform float core_gain = 0.09;
uniform float flatness = 0.62;
uniform float rim_gain = 0.24;
uniform float rim_width = 0.20;
uniform float highlight = 0.08;
uniform float gloss = 28.0;
uniform bool two_sided = false;
uniform float squares_across = 195.0;
uniform float flash : hint_range(0.0, 0.5) = 0.5;

const float BAYER[16] = {
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
};

float cel_cut(float value, float edge) {
	float px = max(fwidth(value), 0.0005);
	return smoothstep(edge - px, edge + px, value);
}

void fragment() {
	if (!two_sided && !FRONT_FACING && !IN_SHADOW_PASS) {
		discard;
	}
	if (!IN_SHADOW_PASS && flash > 0.0) {
		float side = max(1.0, floor(min(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y) / squares_across + 0.5));
		ivec2 cell = ivec2(mod(floor(FRAGCOORD.xy / side), 4.0));
		if ((BAYER[cell.y * 4 + cell.x] + 0.5) / 16.0 < flash) {
			discard;
		}
	}
	vec3 raw = texture(albedo_tex, UV).rgb * tint;
	vec3 base = raw;
	if (pattern_kind > 0) {
		float luma = dot(raw, vec3(0.299, 0.587, 0.114));
		float stitch = clamp(0.68 + (luma - 0.38) * 1.15, 0.62, 1.26);
		vec3 pat = primary_col;
		if (pattern_kind == 2) {
			pat = mix(primary_col, accent_col, step(0.5, fract(UV.y * 22.0)));
		} else if (pattern_kind == 3) {
			vec2 cell = abs(fract(UV * vec2(18.0, 18.0)) - 0.5);
			pat = mix(primary_col, accent_col, step(0.22, cell.x + cell.y) * (1.0 - step(0.42, cell.x + cell.y)));
		} else if (pattern_kind == 4) {
			vec2 cell = fract(UV * vec2(20.0, 20.0)) - 0.5;
			pat = mix(primary_col, accent_col, 1.0 - smoothstep(0.18, 0.24, length(cell)));
		}
		base = clamp(pat * stitch, vec3(0.0), vec3(1.0));
	}
	ALBEDO = base;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float reach = clamp(ATTENUATION, 0.0, 1.0);
	float ndl = dot(NORMAL, LIGHT);
	float facing = (ndl + wrap) / (1.0 + wrap);
	float amount = facing * smoothstep(0.12, 0.55, reach);

	float lit_cel = cel_cut(amount, 0.04);
	float core_cel = cel_cut(amount, core_cut) * lit_cel;
	vec3 tone_cel = mix(shade * 0.36, vec3(0.92), lit_cel) + vec3(core_cel * core_gain);

	float half_lam = pow(clamp(ndl * 0.5 + 0.5, 0.0, 1.0), 1.35) * mix(0.25, 1.0, reach);
	vec3 tone_smooth = mix(shade * 0.42, vec3(0.96), half_lam);

	vec3 tone = mix(tone_smooth, tone_cel, cel_mode);
	float strength = mix(reach, 1.0, flatness * cel_mode + 0.25 * (1.0 - cel_mode));
	DIFFUSE_LIGHT += tone * strength * LIGHT_COLOR / PI;

	float graze = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim_cel = cel_cut(graze, 1.0 - rim_width) * smoothstep(-0.15, 0.28, ndl) * smoothstep(0.1, 0.4, reach);
	float rim_smooth = pow(graze, 2.8) * smoothstep(-0.2, 0.45, ndl) * reach * 0.8;
	float rim = mix(rim_smooth, rim_cel, cel_mode);

	float ndh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float spec_cel = cel_cut(pow(ndh, gloss), 0.5) * lit_cel;
	float spec_smooth = pow(ndh, gloss * 0.55) * half_lam * 0.55;
	float spec = mix(spec_smooth, spec_cel, cel_mode);

	SPECULAR_LIGHT += (rim * rim_gain * rim_color + spec * highlight) * strength * LIGHT_COLOR / PI;
}
