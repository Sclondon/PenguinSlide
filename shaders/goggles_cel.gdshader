shader_type spatial;
// Cel/stylized material for the penguin's goggles: keeps the strap & rim solid with exact
// colour/pattern recolouring while making the tinted lens region translucent so eyes show through.
render_mode cull_disabled, blend_mix, depth_draw_opaque, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform int pattern_kind = 0;
uniform vec3 primary_col : source_color = vec3(0.90, 0.24, 0.24);
uniform vec3 accent_col : source_color = vec3(0.98, 0.96, 0.90);
uniform float lens_opacity : hint_range(0.15, 0.98) = 0.28;
uniform vec3 lens_tint : source_color = vec3(0.80, 0.92, 1.0);
uniform float cel_mode : hint_range(0.0, 1.0) = 1.0;
uniform vec3 shade : source_color = vec3(0.54, 0.60, 0.78);
uniform vec3 rim_color : source_color = vec3(0.95, 0.98, 1.0);
uniform float wrap = 0.08;
uniform float core_cut = 0.68;
uniform float core_gain = 0.09;
uniform float flatness = 0.62;
uniform float highlight = 0.36;
uniform float gloss = 44.0;

float cel_cut(float value, float edge) {
	float px = max(fwidth(value), 0.0005);
	return smoothstep(edge - px, edge + px, value);
}

void fragment() {
	vec3 raw = texture(albedo_tex, UV).rgb * tint;
	float raw_luma = dot(raw, vec3(0.299, 0.587, 0.114));
	vec3 base = raw;
	if (pattern_kind > 0) {
		float stitch = clamp(0.72 + (raw_luma - 0.42) * 0.95, 0.65, 1.25);
		vec3 pat = primary_col;
		if (pattern_kind == 2) {
			pat = mix(primary_col, accent_col, step(0.5, fract(UV.y * 28.0)));
		} else if (pattern_kind == 3) {
			vec2 cell = abs(fract(UV * vec2(22.0, 22.0)) - 0.5);
			pat = mix(primary_col, accent_col, step(0.22, cell.x + cell.y) * (1.0 - step(0.42, cell.x + cell.y)));
		} else if (pattern_kind == 4) {
			vec2 cell = fract(UV * vec2(22.0, 22.0)) - 0.5;
			pat = mix(primary_col, accent_col, 1.0 - smoothstep(0.18, 0.24, length(cell)));
		} else if (pattern_kind == 7) {
			vec2 ck = floor(UV * vec2(20.0, 20.0));
			pat = mix(primary_col, accent_col, mod(ck.x + ck.y, 2.0));
		} else if (pattern_kind == 9) {
			pat = mix(primary_col, accent_col, 0.5 + 0.5 * sin(UV.x * 12.0 + UV.y * 10.0));
		}
		base = clamp(pat * stitch, vec3(0.0), vec3(1.0));
	}
	bool is_lens = UV.x > 0.74 && UV.y > 0.438 && UV.y < 0.688;
	if (is_lens) {
		float shine_mark = smoothstep(0.76, 0.88, raw_luma);
		float diag = 1.0 - smoothstep(0.015, 0.045, abs((UV.x - 0.84) - (UV.y - 0.56) * 0.85));
		float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.2);
		vec3 lcol = pattern_kind > 0 ? lens_tint : raw;
		float spec_glare = max(shine_mark * 0.75, diag * step(0.5, lens_opacity) * 0.55);
		ALBEDO = mix(lcol, vec3(1.0), spec_glare);
		ALPHA = clamp(lens_opacity + fres * 0.24 + spec_glare * 0.42, lens_opacity, 0.96);
	} else {
		ALBEDO = base;
		ALPHA = 1.0;
	}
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

	float ndh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float spec_cel = cel_cut(pow(ndh, gloss), 0.5) * lit_cel;
	float spec_smooth = pow(ndh, gloss * 0.55) * half_lam * 0.55;
	float spec = mix(spec_smooth, spec_cel, cel_mode);
	SPECULAR_LIGHT += spec * highlight * strength * LIGHT_COLOR / PI;
}
