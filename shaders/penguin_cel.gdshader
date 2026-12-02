shader_type spatial;
// Stylized lighting for penguins, clothes, baby chick, seal, and seagull.
// - Soft cel shading (cel_mode = 1.0) or upgraded smooth stylized shading (cel_mode = 0.0)
// - Subtle plush downy feather fuzziness (fuzz_amount) + velvety edge softness
// - Exact per-accessory recolour & knit-preserving patterns (solid, stripes, Nordic diamonds, dots)
// Plain uniforms only (never instance uniform) and no discard for full mobile Early-Z speed.
render_mode cull_disabled, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
// Exact accessory recolour & pattern (pattern_kind: 0=original, 1=solid, 2=stripes, 3=diamonds, 4=dots).
uniform int pattern_kind = 0;
uniform vec3 primary_col : source_color = vec3(0.90, 0.24, 0.24);
uniform vec3 accent_col : source_color = vec3(0.98, 0.96, 0.90);
// Subtle plush feather/fabric fuzziness (0 = off, 0.06 = soft downy feathers).
uniform float fuzz_amount = 0.06;
// Live penguin facial expressions (enabled only on penguin body materials).
uniform bool has_face = false;
uniform float beak_open : hint_range(0.0, 1.0) = 0.0;
// 0=normal, 1=happy (^ ^), 2=focused/determined, 3=surprised/panic (O O), 4=sleepy (- -)
uniform int eye_expr = 0;
uniform float blink : hint_range(0.0, 1.0) = 0.0;
// 1.0 = crisp cel shading, 0.0 = upgraded smooth stylized shading.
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
uniform float outline = 0.32;

varying vec3 model_pos;

float hash3(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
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

vec3 apply_pattern(vec3 raw, vec2 uv) {
	if (pattern_kind <= 0) {
		return raw;
	}
	// Preserve knit stitch / shading contrast from the original fabric texture.
	float luma = dot(raw, vec3(0.299, 0.587, 0.114));
	float stitch = clamp(0.68 + (luma - 0.38) * 1.15, 0.62, 1.26);
	vec3 pat = primary_col;
	if (pattern_kind == 2) {
		// Crisp rugby / candy horizontal stripes
		float st = step(0.5, fract(uv.y * 22.0));
		pat = mix(primary_col, accent_col, st);
	} else if (pattern_kind == 3) {
		// Nordic fair-isle diamond argyle pattern
		vec2 cell = abs(fract(uv * vec2(18.0, 18.0)) - 0.5);
		float d = cell.x + cell.y;
		float ring = step(0.22, d) * (1.0 - step(0.42, d));
		pat = mix(primary_col, accent_col, ring);
	} else if (pattern_kind == 4) {
		// Crisp polka dots / stars
		vec2 cell = fract(uv * vec2(20.0, 20.0)) - 0.5;
		float dot_m = 1.0 - smoothstep(0.18, 0.24, length(cell));
		pat = mix(primary_col, accent_col, dot_m);
	} else if (pattern_kind == 5) {
		// Quilted Puffer Jacket: horizontal puffed baffles + subtle nylon sheen + center zip!
		float baffle = sin(uv.y * 38.0);
		float seam = 1.0 - smoothstep(0.0, 0.12, abs(fract(uv.y * 6.0) - 0.5));
		float puff_shade = 0.84 + 0.28 * max(baffle, 0.0) - seam * 0.28;
		float zip = 1.0 - smoothstep(0.008, 0.018, abs(uv.x - 0.5));
		pat = mix(primary_col * puff_shade, accent_col, zip * 0.85);
		return clamp(pat, vec3(0.0), vec3(1.0));
	} else if (pattern_kind == 6) {
		// Tartan Plaid cross-weave
		float sx = step(0.65, fract(uv.x * 14.0));
		float sy = step(0.65, fract(uv.y * 14.0));
		float thin = step(0.90, fract(uv.x * 14.0 + 0.35)) + step(0.90, fract(uv.y * 14.0 + 0.35));
		pat = mix(primary_col, accent_col, clamp((sx + sy) * 0.5, 0.0, 1.0));
		pat = mix(pat, vec3(0.98, 0.86, 0.34), clamp(thin, 0.0, 1.0) * 0.75);
	} else if (pattern_kind == 7) {
		// Checkered Racing Flag
		vec2 ck = floor(uv * vec2(18.0, 18.0));
		float m = mod(ck.x + ck.y, 2.0);
		pat = mix(primary_col, accent_col, m);
	} else if (pattern_kind == 8) {
		// Sporty Varsity / Streetwear bold colourblock bands
		float band = step(0.72, fract(uv.y * 4.5)) + (1.0 - step(0.14, fract(uv.y * 4.5)));
		pat = mix(primary_col, accent_col, clamp(band, 0.0, 1.0));
	} else if (pattern_kind == 9) {
		// Iridescent Aurora Shimmer gradient
		float wave = 0.5 + 0.5 * sin(uv.x * 10.0 + uv.y * 12.0);
		pat = mix(primary_col, accent_col, wave);
	}
	return clamp(pat * stitch, vec3(0.0), vec3(1.0));
}

void vertex() {
	if (has_face && beak_open > 0.001 && UV.x >= 0.75 && UV.x <= 0.97 && UV.y >= 0.19 && UV.y < 0.34) {
		float tip_t = smoothstep(0.76, 0.93, UV.x);
		float mouth_v = 0.274 + tip_t * 0.015;
		float lower_m = smoothstep(mouth_v - 0.008, mouth_v + 0.012, UV.y);
		float upper_m = 1.0 - smoothstep(mouth_v - 0.012, mouth_v + 0.006, UV.y);
		VERTEX += NORMAL * ((0.085 * lower_m + 0.025 * upper_m) * beak_open * tip_t);
	}
	model_pos = VERTEX;
}

vec3 apply_face(vec3 col, vec2 uv) {
	if (!has_face || uv.x < 0.75 || uv.x > 0.97) {
		return col;
	}
	// Expressive cartoon eyes (UV box x in 0.75..0.97, y in 0.0..0.19).
	if (uv.y < 0.19) {
		vec2 ep = (uv - vec2(0.86, 0.095)) / vec2(0.078, 0.064);
		vec3 lid_col = texture(albedo_tex, vec2(0.28, 0.14)).rgb;
		if (eye_expr == 1) {
			// Joyful curved ^ ^ smiling eyes!
			float curve_y = -0.18 + ep.x * ep.x * 0.58;
			float line_m = 1.0 - smoothstep(0.16, 0.28, abs(ep.y - curve_y));
			float span = 1.0 - smoothstep(0.72, 0.92, abs(ep.x));
			float smile = line_m * span;
			vec3 warm_lid = mix(lid_col, vec3(0.95, 0.88, 0.86), 0.16);
			return mix(warm_lid, vec3(0.05, 0.05, 0.07), smile);
		} else if (eye_expr == 2) {
			// Focused / determined angled brow + sharp glint!
			float brow = -0.14 + abs(ep.x) * 0.34;
			if (ep.y < brow) {
				float rim = 1.0 - smoothstep(0.0, 0.16, brow - ep.y);
				return mix(lid_col, vec3(0.04, 0.04, 0.06), rim * 0.85);
			}
			// Crisp bright catchlight lower-center
			float glint = 1.0 - smoothstep(0.18, 0.30, length(ep - vec2(0.18, 0.12)));
			return mix(col, vec3(1.0, 0.99, 0.96), glint * 0.95);
		} else if (eye_expr == 3) {
			// Surprised / panic wide white cartoon eyes (O O) with tiny dark pupil!
			float r = length(ep);
			vec3 sclera = vec3(0.97, 0.98, 1.0);
			float pupil = 1.0 - smoothstep(0.26, 0.35, length(ep - vec2(0.0, 0.04)));
			float glint = 1.0 - smoothstep(0.09, 0.15, length(ep - vec2(0.14, -0.12)));
			float edge = smoothstep(0.84, 1.02, r);
			vec3 eye_c = mix(sclera, vec3(0.05, 0.05, 0.07), pupil);
			eye_c = mix(eye_c, vec3(1.0), glint);
			return mix(eye_c, vec3(0.06, 0.06, 0.08), edge * 0.8);
		} else if (eye_expr == 4) {
			// Sleepy / dozing closed curved u u eyes!
			float curve_y = 0.18 - ep.x * ep.x * 0.42;
			float line_m = 1.0 - smoothstep(0.14, 0.25, abs(ep.y - curve_y));
			float span = 1.0 - smoothstep(0.70, 0.90, abs(ep.x));
			return mix(lid_col, vec3(0.05, 0.05, 0.07), line_m * span);
		} else if (blink > 0.01) {
			// Smooth natural blink closing from top & bottom toward center.
			float open_half = max(0.0, 1.0 - blink);
			if (abs(ep.y) > open_half) {
				float lash = 1.0 - smoothstep(0.0, 0.22, abs(ep.y) - open_half);
				return mix(lid_col, vec3(0.04, 0.04, 0.06), lash * 0.85);
			}
		}
	} else if (uv.y < 0.34 && beak_open > 0.02) {
		// Opened beak mouth interior + cute pink tongue!
		float tip_t = clamp((uv.x - 0.76) / 0.17, 0.0, 1.0);
		float mouth_v = 0.274 + tip_t * 0.015;
		float half_gap = beak_open * 0.032 * smoothstep(0.02, 0.42, tip_t) * (1.0 - smoothstep(0.86, 1.02, tip_t));
		float dy = uv.y - mouth_v;
		if (abs(dy) < half_gap) {
			vec3 inside = vec3(0.30, 0.05, 0.09);
			vec3 tongue = vec3(0.92, 0.38, 0.46);
			float tongue_m = smoothstep(-0.002, half_gap * 0.45, dy) * (1.0 - smoothstep(0.25, 0.78, tip_t));
			vec3 mouth_c = mix(inside, tongue, tongue_m * 0.9);
			float lip = smoothstep(half_gap * 0.72, half_gap, abs(dy));
			return mix(mouth_c, col * 0.42, lip * 0.8);
		}
	}
	return col;
}

void fragment() {
	vec3 raw = texture(albedo_tex, UV).rgb * tint;
	vec3 base = apply_pattern(raw, UV);
	base = apply_face(base, UV);
	// Subtle plush downy fuzziness texture (fades out at distance so it never shimmers).
	if (fuzz_amount > 0.001) {
		vec3 fp = model_pos * 95.0;
		float fw = fwidth(fp.x) + fwidth(fp.y) + fwidth(fp.z);
		float near_fade = 1.0 - smoothstep(0.6, 2.2, fw);
		float n1 = hash3(floor(fp)) - 0.5;
		float n2 = hash3(floor(fp * 0.5 + 13.7)) - 0.5;
		float grain = (n1 * 0.65 + n2 * 0.35) * near_fade * fuzz_amount * 2.2;
		float velvet = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.1) * fuzz_amount * 1.1;
		base = clamp(base * (1.0 + grain) + vec3(velvet * 0.45), vec3(0.0), vec3(1.0));
	}
	float luma = dot(base, vec3(0.299, 0.587, 0.114));
	base = clamp(mix(vec3(luma), base, 1.06), vec3(0.0), vec3(1.0));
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
	float smooth_core = smoothstep(0.55, 0.95, max(ndl, 0.0)) * reach * 0.10;
	vec3 tone_smooth = mix(shade * 0.42, vec3(0.96), half_lam) + vec3(smooth_core);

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
