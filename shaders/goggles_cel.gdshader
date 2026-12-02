shader_type spatial;
// Cel/stylized material for the penguin's goggles: keeps the strap & rim completely solid
// while making the tinted lens region translucent so the penguin's eyes clearly show through,
// keeping crisp diagonal lens reflections and outfit hue recolouring.
render_mode cull_disabled, blend_mix, depth_draw_opaque, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float hue_shift = 0.0;
uniform float sat_mult = 1.0;
uniform float val_mult = 1.0;
uniform float cel_mode : hint_range(0.0, 1.0) = 1.0;
uniform vec3 shade : source_color = vec3(0.54, 0.60, 0.78);
uniform vec3 rim_color : source_color = vec3(0.95, 0.98, 1.0);
uniform float wrap = 0.08;
uniform float core_cut = 0.66;
uniform float core_gain = 0.16;
uniform float flatness = 0.62;
uniform float rim_gain = 0.48;
uniform float rim_width = 0.24;
uniform float highlight = 0.48;
uniform float gloss = 48.0;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-5)), d / (q.x + 1e-5), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

float cel_cut(float value, float edge) {
	float px = max(fwidth(value), 0.0005);
	return smoothstep(edge - px, edge + px, value);
}

void fragment() {
	vec3 raw = texture(albedo_tex, UV).rgb * tint;
	float raw_luma = dot(raw, vec3(0.299, 0.587, 0.114));
	vec3 base = raw;
	if (abs(hue_shift) > 0.001 || abs(sat_mult - 1.0) > 0.001 || abs(val_mult - 1.0) > 0.001) {
		vec3 hsv = rgb2hsv(base);
		hsv.x = fract(hsv.x + hue_shift);
		hsv.y = clamp(hsv.y * sat_mult, 0.0, 1.0);
		hsv.z = clamp(hsv.z * val_mult, 0.0, 1.0);
		base = hsv2rgb(hsv);
	}
	bool is_lens = UV.x > 0.74 && UV.y > 0.438 && UV.y < 0.688;
	if (is_lens) {
		float shine_mark = smoothstep(0.76, 0.88, raw_luma);
		float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.2);
		ALBEDO = mix(base, vec3(1.0), shine_mark * 0.75);
		ALPHA = clamp(0.30 + fres * 0.28 + shine_mark * 0.56, 0.28, 0.92);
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
	float spec_smooth = pow(ndh, gloss * 0.55) * half_lam * 0.65;
	float spec = mix(spec_smooth, spec_cel, cel_mode);
	SPECULAR_LIGHT += spec * highlight * strength * LIGHT_COLOR / PI;
}
