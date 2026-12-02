shader_type spatial;
// Shimmering dust: every speck of every effect, in one draw. One instance of the MultiMesh is a
// pinch of specks let go together (SPECKS in scripts/fx.gd). Everything they do after that is
// worked out here from their age, so the processor moves nothing.
//
// Each speck is a tiny, uneven facet with four corners that tumbles. It catches the light for a
// moment each time it turns the right way, at its own time.
//
// MODEL_MATRIX isn't a transform. Its columns are: 0 the racer's velocity (for a ring, where the
// next part of it ends up), 1 the push, 2 the way up (x, z) and when it was let go (below 0 if
// up points down), 3 where. COLOR: its colour, and the share of its specks that are drawn.
// INSTANCE_CUSTOM: which effect, from 1, plus 64 for each ground (below 0: part of a ring); its
// size (below 0 if it keeps its colour as it glints); its own random number; and how many
// seconds its specks take to be let go (below 0: they go at once, and reach this many times as
// far). If column 2's x is 2 or more, it's 1 more than its trail's number (from 1), and
// everything is (right, up, back).
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "fx_path.gdshaderinc"

// Each effect's numbers, one column each, in a texture (lists of uniforms would be too many for
// phones). Row 0: seconds it lasts; how fast it spreads (m/s); how far round it starts (m); how
// fast it falls (m/s2). Row 1: how soon the push dies down; share of the racer's speed it's
// given; how soon that dies down; how flat the spread is (0 all round, 1 only along the ground).
// Row 2: speck size (a share of the usual); how much longer than wide; how far it wanders (m); 1
// if it stays above the ground. Row 3: share that glint; how fast they turn (radians a second);
// how solid; 1 if it starts as a shell. Row 4, one column for each ground: what it multiplies the
// glints and the fall by, and how far it ignores the light.
uniform sampler2D dust_table : filter_nearest, repeat_disable;


// the course's light. Compatibility draws colours as they are, so nothing here is converted
uniform vec4 light_tint : source_color = vec4(1.0);
uniform float bright = 1.0;
uniform float amount = 1.0;
uniform float size_by = 1.0;
// How big they can look, as px on a screen whose shorter side is 390: the fine ones' least and
// most, then the bold ones'. A glint can be half as big again (12).
uniform vec4 limits = vec4(2.1, 4.3, 3.1, 6.5);
// share of them that are fine: the haze between the others
uniform float fine = 0.42;
uniform float near_gone = 0.7;		// metres from the camera: gone nearer than this...
uniform float near_whole = 2.2;		// ...and whole from here on
// Plain material uniform (not instance uniform): WebGL 2 clamps the shared instance buffer to 16 KB.
uniform float now = 0.0;

varying flat vec4 v_paint;
varying flat float v_tilt;
varying flat vec2 v_style;
varying vec2 v_at;

vec4 dice(vec4 p) {
	p = fract(p * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p += dot(p, p.wzxy + 33.33);
	return fract((p.xxyz + p.yzzw) * p.zywx);
}

void vertex() {
	// VERTEX: the corner (x, y) and which speck it is (z). UV: which corner, each -1 or 1.
	float id = VERTEX.z;
	float seed = INSTANCE_CUSTOM.z * 97.0;
	vec4 a = dice(vec4(id, seed, id * 1.7 + 3.0, seed + 11.0));
	vec4 b = dice(vec4(seed + 5.0, id + 19.0, seed * 1.3, id * 2.1));
	bool ring = INSTANCE_CUSTOM.x < 0.0;
	int code = max(int(abs(INSTANCE_CUSTOM.x) + 0.5) - 1, 0);	// 0 in the program for things that are not instanced
	int kind = code % 64;
	vec4 ground = texelFetch(dust_table, ivec2(code / 64, 4), 0);
	vec4 move = texelFetch(dust_table, ivec2(kind, 0), 0);
	vec4 slow = texelFetch(dust_table, ivec2(kind, 1), 0);
	vec4 shape = texelFetch(dust_table, ivec2(kind, 2), 0);
	vec4 shine = texelFetch(dust_table, ivec2(kind, 3), 0);

	int trail = MODEL_MATRIX[2].x > 1.5 ? int(MODEL_MATRIX[2].x - 0.5) : 0;
	vec3 up = trail > 0 ? vec3(0.0) : vec3(MODEL_MATRIX[2].x, 0.0, MODEL_MATRIX[2].y);
	up.y = sqrt(max(0.0, 1.0 - dot(up, up))) * (MODEL_MATRIX[2].z < 0.0 ? -1.0 : 1.0);
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 velocity = MODEL_MATRIX[0].xyz;
	vec3 push = MODEL_MATRIX[1].xyz;

	// spread out over the emitter's movement, so a fast trail has no gaps in it
	move.yz *= INSTANCE_CUSTOM.w < 0.0 ? -INSTANCE_CUSTOM.w : 1.0;
	float late = ring ? 0.0 : a.w * max(INSTANCE_CUSTOM.w, 0.0);
	float t = now - abs(MODEL_MATRIX[2].z) - late;
	float age = t / (move.x * mix(0.65, 1.0, b.x));
	bool on = age >= 0.0 && age < 1.0 && b.w < COLOR.a * amount;
	t = max(t, 0.0);

	// (a ring's a.x is already where it is round the ring: used for both, the specks bunch up)
	float turn = (ring ? fract(b.z * 7.0 + b.x) : a.x) * TAU;
	float high = a.y * 2.0 - 1.0;
	float wide = sqrt(1.0 - high * high);
	vec3 out_way = vec3(cos(turn) * wide, high, sin(turn) * wide);
	out_way -= up * dot(out_way, up) * slow.w;
	float far = mix(sqrt(a.z), mix(0.8, 1.05, a.z), shine.w);

	vec3 rel;
	if (ring) {
		// between where this part ends up and where the next one does, along the ground's curve
		vec3 to = mix(push, velocity, a.x);
		float rise = dot(to, up);
		vec3 along = to - up * rise;
		float reach = mix(length(push - up * dot(push, up)), length(velocity - up * dot(velocity, up)), a.x);
		float grown = (1.0 - (1.0 - age) * (1.0 - age)) * mix(0.72, 1.0, sqrt(a.y));
		at += along * (reach * grown / max(length(along), 0.001)) + up * rise * grown * grown;
		rel = out_way * shape.z + up * (0.04 + 0.3 * b.y * b.y * (1.0 - age));
		push = along;
		velocity = vec3(0.0);
	} else {
		float pushed = (1.0 - exp(-slow.x * t)) / slow.x;
		float carried = (1.0 - exp(-slow.z * t)) / slow.z;
		at += trail > 0 ? vec3(0.0) : velocity * late;
		rel = out_way * far * (move.z + move.y * pushed) + push * mix(0.35, 1.0, b.y) * pushed;
		// it soon stops speeding up, as dust does
		float fall = move.w * ground.y / slow.x * (t - pushed) * mix(0.5, 1.2, b.z);
		rel.y -= fall;
		float w = 2.0 + 3.0 * a.z;
		rel += vec3(sin(t * w + a.x * 20.0), 0.6 * sin(t * w * 0.8 + a.y * 20.0), cos(t * w * 1.1 + b.x * 20.0)) * shape.z * min(t * 2.0, 1.0);
		rel += up * max(0.0, 0.02 + 0.07 * b.z - dot(rel, up)) * shape.w;
		if (trail > 0) {
			vec3 up_there;
			rel += at + velocity * t * (1.0 + 0.1 * t);		// the same as the puffs
			at = on_trail(trail - 1, rel, up_there);
			rel = vec3(0.0);
			velocity = vec3(0.0);
			push = cross(up_there, vec3(1.0, 0.0, 0.0));
		} else {
			rel += velocity * slow.y * carried;
		}
	}
	vec3 mid = (VIEW_MATRIX * vec4(at + rel, 1.0)).xyz;
	float close = max(-mid.z, 0.05);

	// edge on, then flat, and bright for a moment as it passes the light
	float spin = t * shine.y * mix(0.6, 1.4, b.y) + a.z * TAU;
	float facing = abs(cos(spin));
	// most are fine and faint, and make the haze. The rest are bigger, and do the glinting
	float big = smoothstep(fine, 1.0, b.z);
	bool bold = b.z > fine;
	float glint = pow(max(0.0, cos(spin + 0.5)), 7.0) * step(1.0 - shine.x * ground.x, fract(b.z * 13.7)) * (bold ? 1.0 : 0.35);

	// how much of the screen's shorter side 1 m covers here
	float short_side = min(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y);
	float scale = abs(PROJECTION_MATRIX[1][1]) * 0.5 * VIEWPORT_SIZE.y / short_side / close;
	float by = shape.x * abs(INSTANCE_CUSTOM.y);
	float size = (bold ? mix(0.034, 0.07, big) : mix(0.018, 0.028, b.x)) * by;
	vec2 ends = (bold ? limits.zw : limits.xy) / 390.0;
	size = clamp(size * scale, max(ends.x, 1.5 / short_side), ends.y * max(1.0, by)) * (1.0 + 0.65 * glint) * size_by / scale;
	size *= shape.y > 1.0 ? 1.0 / sqrt(shape.y) : 1.0;		// long ones are thinner

	float lean = a.y * TAU + t * (a.x - 0.5) * 4.0;
	vec2 dir = vec2(cos(lean), sin(lean));
	vec2 corner = VERTEX.xy * vec2(mix(0.55, 1.05, facing), mix(1.15, 1.3, a.z));
	if (shape.y > 1.0) {
		// along the way it goes past the racer, as that looks on the screen
		vec3 past = mat3(VIEW_MATRIX) * (push * exp(-slow.x * t) + velocity * (slow.y * exp(-slow.z * t) - 1.0));
		vec2 seen = past.xy * close + mid.xy * past.z;
		dir = length(seen) > 0.001 ? normalize(seen).yx * vec2(1.0, -1.0) : dir;
		corner.y *= shape.y;
	}
	corner = vec2(corner.x * dir.x - corner.y * dir.y, corner.x * dir.y + corner.y * dir.x);
	VERTEX = mid + vec3(corner * size, 0.0);

	float fade = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.65, 1.0, age)) * smoothstep(near_gone, near_whole, close);
	// some sides are in shade. Those show on snow, and the others on dark ice
	vec3 lit = COLOR.rgb * mix(light_tint.rgb, vec3(1.0), ground.z) * bright;
	vec3 tone = lit * mix(vec3(0.74, 0.86, 0.98), vec3(1.0), smoothstep(0.2, 0.9, facing * mix(0.5, 1.0, b.y)));
	// pure light, or the dust's own colour but brighter
	vec3 flash = INSTANCE_CUSTOM.y < 0.0 ? mix(COLOR.rgb, vec3(1.0), 0.3) : mix(vec3(1.0), light_tint.rgb, 0.1);
	flash *= max(bright, min(1.0, bright * 2.0));
	float solid = min(1.0, shine.z * min(bright, 1.5) * mix(0.7, 1.0, facing) * (bold ? 0.8 : 0.65));
	v_paint = vec4(mix(tone, flash, glint), fade * mix(solid, 1.0, glint));
	// one side is bluer and darker, even in a glint, so it shows on snow
	v_tilt = bold ? mix(0.2, 0.06, glint) : 0.1;
	v_style = vec2(glint, shape.y);
	v_at = UV;
	if (!on || v_paint.a < 0.01) {
		VERTEX = vec3(0.0, 0.0, 10.0);		// nothing to draw: every corner behind the camera
	}
}

void fragment() {
	vec2 p = v_at;
	float r = length(p);
	// Soft feathery round flake/droplet by default (zero blocky squares!)
	float soft_disc = 1.0 - smoothstep(0.22, 0.98, r);
	float core = 1.0 - smoothstep(0.0, 0.45, r);
	// Crisp 4-point diamond star shape for glints, trick sparkles, and boost stars!
	float star_h = exp(-abs(p.y) * 6.2) * (1.0 - smoothstep(0.15, 0.98, abs(p.x)));
	float star_v = exp(-abs(p.x) * 6.2) * (1.0 - smoothstep(0.15, 0.98, abs(p.y)));
	float star = clamp(star_h + star_v + core * 0.85, 0.0, 1.0);
	// Sleek tapered streak for elongated rooster-tails and speed lines
	float streak = 1.0 - smoothstep(0.18, 0.98, length(vec2(p.x * 1.25, p.y * 0.92)));
	float is_streak = smoothstep(1.15, 1.45, v_style.y);
	float is_star = smoothstep(0.20, 0.55, v_style.x);
	float shape_a = mix(mix(soft_disc, streak, is_streak), star, is_star);
	// Luminous bright core on sparkles & subtle cool facet depth on snow/ice flakes
	vec3 col = v_paint.rgb * (1.0 - v_tilt * vec3(0.75, 0.35, 0.05) * smoothstep(-0.2, 0.6, p.y));
	col = mix(col, mix(col, vec3(1.0), 0.72), core * (0.28 + 0.65 * is_star));
	ALBEDO = col;
	ALPHA = v_paint.a * shape_a;
}
