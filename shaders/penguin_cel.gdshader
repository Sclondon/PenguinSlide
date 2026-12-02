shader_type spatial;
// Stylized lighting for penguins, clothes, baby chick, and seal.
// Inspired by Gulp/DaughterOfTheWind/frogulizer cel shaders:
//   - cel_mode = 1.0: 1-pixel fwidth-antialiased two-tone + bright core cel ramp,
//     cool painted shadow tint, subtle soft silhouette darkening, sunlit Fresnel rim,
//     and crisp glossy highlight.
//   - cel_mode = 0.0: upgraded smooth stylized lighting (wrapped Half-Lambert with
//     cool shadow tint, sunlit Fresnel rim, and soft sheen) so non-cel looks rich too.
// Supports clean HSV recolouring (hue_shift/sat_mult/val_mult) for outfit colourways.
// Plain uniforms only (never instance uniform) and no discard for full mobile Early-Z speed.
render_mode cull_disabled, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
// Outfit recolour controls (0, 1, 1 = original colours).
uniform float hue_shift = 0.0;
uniform float sat_mult = 1.0;
uniform float val_mult = 1.0;
// 1.0 = crisp cel shading, 0.0 = upgraded smooth stylized shading.
uniform float cel_mode : hint_range(0.0, 1.0) = 1.0;
// Cool painted tint for the shadow side (updated per stage skybox).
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
// Soft interior silhouette darkening (DaughterOfTheWind style) so white bellies pop off snow.
uniform float outline = 0.36;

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

vec3 soft_outline(vec3 col, vec3 nrm, vec3 view_dir) {
	if (outline <= 0.001) {
		return col;
	}
	float facing = abs(dot(normalize(nrm), normalize(view_dir)));
	float turn = fwidth(facing);
	float across = sqrt(max(1.0 - facing * facing, 0.0));
	float radius = across / max(turn * facing, 0.00001);
	float inside = radius * (1.0 - across);
	float wide = min(7.0, radius * 0.26);
	float band = (1.0 - smoothstep(wide * 0.25, wide, inside)) * smoothstep(0.0008, 0.0045, turn);
	return mix(col, col * vec3(0.32, 0.36, 0.52), min(band * outline, 0.65));
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb * tint;
	if (abs(hue_shift) > 0.001 || abs(sat_mult - 1.0) > 0.001 || abs(val_mult - 1.0) > 0.001) {
		vec3 hsv = rgb2hsv(base);
		hsv.x = fract(hsv.x + hue_shift);
		hsv.y = clamp(hsv.y * sat_mult, 0.0, 1.0);
		hsv.z = clamp(hsv.z * val_mult, 0.0, 1.0);
		base = hsv2rgb(hsv);
	}
	float luma = dot(base, vec3(0.299, 0.587, 0.114));
	base = clamp(mix(vec3(luma), base, 1.08), vec3(0.0), vec3(1.0));
	ALBEDO = soft_outline(base, NORMAL, VIEW);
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
	float smooth_core = smoothstep(0.55, 0.95, max(ndl, 0.0)) * reach * 0.14;
	vec3 tone_smooth = mix(shade * 0.42, vec3(0.96), half_lam) + vec3(smooth_core);

	vec3 tone = mix(tone_smooth, tone_cel, cel_mode);
	float strength = mix(reach, 1.0, flatness * cel_mode + 0.25 * (1.0 - cel_mode));
	DIFFUSE_LIGHT += tone * strength * LIGHT_COLOR / PI;

	float graze = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim_cel = cel_cut(graze, 1.0 - rim_width) * smoothstep(-0.15, 0.28, ndl) * smoothstep(0.1, 0.4, reach);
	float rim_smooth = pow(graze, 2.8) * smoothstep(-0.2, 0.45, ndl) * reach * 0.9;
	float rim = mix(rim_smooth, rim_cel, cel_mode);

	float ndh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float spec_cel = cel_cut(pow(ndh, gloss), 0.5) * lit_cel;
	float spec_smooth = pow(ndh, gloss * 0.55) * half_lam * 0.65;
	float spec = mix(spec_smooth, spec_cel, cel_mode);

	SPECULAR_LIGHT += (rim * rim_gain * rim_color + spec * highlight) * strength * LIGHT_COLOR / PI;
}
