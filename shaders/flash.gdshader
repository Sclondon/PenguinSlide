shader_type spatial;
// A penguin that has just been hit and can't be hit again: solid, then up to half its pixels
// left out in an ordered 4x4 pattern. Uses the same cel/stylized lighting and outfit HSV recolour
// as penguin_cel.gdshader so blinking never pops to flat PBR or wrong outfit colours.
render_mode cull_disabled, specular_disabled;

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
uniform float rim_gain = 0.52;
uniform float rim_width = 0.24;
uniform float highlight = 0.34;
uniform float gloss = 38.0;
uniform bool two_sided = false;
uniform float squares_across = 195.0;
uniform float flash : hint_range(0.0, 0.5) = 0.5;

const float BAYER[16] = {
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
};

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
	vec3 base = texture(albedo_tex, UV).rgb * tint;
	if (abs(hue_shift) > 0.001 || abs(sat_mult - 1.0) > 0.001 || abs(val_mult - 1.0) > 0.001) {
		vec3 hsv = rgb2hsv(base);
		hsv.x = fract(hsv.x + hue_shift);
		hsv.y = clamp(hsv.y * sat_mult, 0.0, 1.0);
		hsv.z = clamp(hsv.z * val_mult, 0.0, 1.0);
		base = hsv2rgb(hsv);
	}
	float luma = dot(base, vec3(0.299, 0.587, 0.114));
	ALBEDO = clamp(mix(vec3(luma), base, 1.08), vec3(0.0), vec3(1.0));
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
