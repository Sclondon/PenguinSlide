shader_type spatial;
// A soap bubble: a smooth sphere that wobbles, with a thin film's colours, and that pops.
// One program for every bubble in every state. Unshaded, front faces only, no textures, no
// screen or depth reads, no depth writing; the depth test stays on. The colours and the wobble
// are sums of a few sine waves. The swirl is worked out per vertex, so each pixel stays cheap.
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled;

// Set on each bubble by scripts/item_bubble.gd.
instance uniform float jiggle : hint_range(0.0, 1.0) = 0.0;
instance uniform float pop : hint_range(0.0, 1.0) = 0.0;
instance uniform float set_spot : hint_range(0.0, 1.0) = 0.0;
instance uniform float seed = 0.0;
instance uniform vec3 pop_dir = vec3(0.0, 1.0, 0.0);	// from the middle to the hit, in the bubble's space

group_uniforms wobble;
uniform float rest_wave = 0.040;		// size of the slow waves, as a share of the radius
uniform float rest_stretch = 0.060;		// slow stretching
uniform float rest_speed = 1.0;
uniform float jiggle_wave = 0.085;		// added at jiggle 1
uniform float jiggle_stretch = 0.20;
uniform float jiggle_speed = 13.0;		// radians a second: about 2 wobbles
uniform float inward_limit = 0.075;		// never dents deeper than this share of the radius

group_uniforms film;
uniform float film_alpha = 0.80;		// near the edge
uniform float middle_alpha = 0.035;		// straight on
uniform float film_falloff = 2.1;		// higher keeps the colour nearer the edge
uniform float bands = 1.15;				// how many rainbow bands
uniform float swirl_speed = 0.22;
uniform vec3 edge_tint = vec3(0.58, 0.50, 0.66);	// as seen (sRGB)
uniform float edge_width = 0.42;
uniform float highlight = 0.90;
uniform float set_ring_at = 0.79;		// how far out the set spot's ring is: 0 middle, 1 edge
uniform float set_ring_width = 0.050;
uniform float set_ring_alpha = 0.88;

group_uniforms popping;
uniform float swell = 0.09;
uniform float drift = 0.22;				// how far the pieces fly out
uniform float piece_scale = 8.5;		// higher makes smaller pieces

varying vec3 v_dir;
varying float v_flow;
varying float v_tear;

void vertex() {
	float radius = length(VERTEX);
	vec3 n = VERTEX / radius;
	float t = TIME * rest_speed + seed;
	float jt = TIME * jiggle_speed + seed * 3.0;
	const vec3 k1 = vec3(2.1, 1.3, -0.7);
	const vec3 k2 = vec3(-1.1, 2.3, 1.5);
	const vec3 k3 = vec3(1.7, -1.2, 2.2);

	// h: how far the skin is out, g: its slope
	vec3 a = vec3(dot(n, k1), dot(n, k2), dot(n, k3)) + vec3(1.15, -0.85, 0.62) * t + seed * vec3(1.0, 1.7, 2.3);
	vec3 size = rest_wave * vec3(0.45, 0.33, 0.22);
	vec3 s = size * sin(a);
	vec3 c = size * cos(a);
	float h = s.x + s.y + s.z;
	vec3 g = c.x * k1 + c.y * k2 + c.z * k3;

	vec2 b = vec2(dot(n, k3), dot(n, k1)) * 1.25 + vec2(1.0, -0.77) * jt;
	vec2 bs = jiggle * jiggle_wave * vec2(0.55, 0.45);
	h += dot(bs, sin(b));
	g += 1.25 * (bs.x * cos(b.x) * k3 + bs.y * cos(b.y) * k1);

	vec3 axis = normalize(vec3(sin(t * 0.31), 1.1, cos(t * 0.23 + seed)));
	float stretch = rest_stretch * sin(t * 1.6) + jiggle * jiggle_stretch * sin(jt * 1.08);
	float d = dot(n, axis);
	h += stretch * (d * d - 0.3333);
	g += 2.0 * stretch * d * axis;

	// dents level off before they reach the food
	float soft = exp(min(h, 0.0) / inward_limit);
	h = max(h, 0.0) - inward_limit * (1.0 - soft);
	g *= soft;

	// the tear runs from the hit round to the far side
	v_tear = clamp((pop - 0.06 - 0.44 * (0.5 - 0.5 * dot(n, pop_dir))) / 0.5, 0.0, 1.0);
	float out_to = 1.0 + h + swell * smoothstep(0.0, 0.14, pop) + drift * v_tear * v_tear;
	VERTEX = n * radius * out_to;
	NORMAL = normalize(n * out_to - (g - n * dot(n, g)));

	v_dir = n;
	float st = TIME * swirl_speed + seed;
	vec3 q = n * 1.6 + 0.75 * sin(n.yzx * 2.6 + vec3(1.0, 1.3, -0.8) * st + seed);
	q += 0.40 * sin(q.zxy * 2.1 + vec3(-0.9, 0.7, 1.1) * st);
	v_flow = 0.42 * q.y + 0.28 * sin(q.x * 1.7 + q.z) + 0.15 * st;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float facing = clamp(dot(n, v), 0.0, 1.0);
	float rim = 1.0 - facing;
	// where on the round outline this is: 0 in the middle, 1 at the edge
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), v));
	vec2 at = vec2(dot(n, right), dot(n, cross(v, right)));
	float r = length(at);

	// thin film: the path through it changes with the angle. The three colours repeat together,
	// a third of a turn apart, so it is always a colour and never grey or black.
	float path = bands * (v_flow + 0.85 * rim);
	vec3 film = vec3(0.68, 0.64, 0.74) + vec3(0.32, 0.28, 0.26) * cos(6.2832 * (path + vec3(0.0, 0.36, 0.68)));
	float alpha = middle_alpha + film_alpha * pow(rim, film_falloff);

	// a thin, darker edge of the same film
	float edge = 1.0 - smoothstep(edge_width * 0.3, edge_width, facing);
	film = mix(film, edge_tint * (0.20 + 1.05 * film), edge * 0.9);
	alpha = mix(alpha, 0.85, edge);

	// a set spot's second ring
	float ring = set_spot * (1.0 - smoothstep(0.55, 1.0, abs(r - set_ring_at) / set_ring_width));
	film = mix(film, film * vec3(0.90, 0.78, 0.92), ring);
	alpha = mix(alpha, set_ring_alpha, ring);

	// two soft highlights that slide with the skin
	vec2 spot = vec2((r - 0.74) / 0.060, (at.x + at.y) * 0.707 / 0.23);
	float shine = at.y > at.x
			? 1.0 - smoothstep(0.25, 1.0, length(spot))
			: 0.7 - 0.7 * smoothstep(0.2, 1.0, length(spot * vec2(1.3, 2.1)));
	shine *= highlight;
	float both = shine + alpha * (1.0 - shine);
	film = mix(film, vec3(1.0), shine / both);
	alpha = both;

	if (pop > 0.0) {
		// the film breaks into pieces that shrink, each with a bright curled edge
		vec3 q = v_dir * piece_scale + seed;
		float piece = 0.5 + 0.34 * dot(sin(q), cos(q.zxy * 1.3));
		piece -= 0.7 * smoothstep(0.70, 1.0, dot(normalize(v_dir), pop_dir)) * smoothstep(0.0, 0.1, v_tear);	// opens at the hit
		float gone = mix(-0.20, 1.12, v_tear * (0.55 + 0.45 * v_tear));
		float torn = smoothstep(0.0, 0.05, v_tear);
		float curl = 1.0 - smoothstep(gone + 0.05, gone + 0.20, piece);
		alpha = mix(alpha, max(alpha, 0.16), torn);
		alpha = mix(alpha, 0.88, curl * torn);
		alpha *= smoothstep(gone, gone + 0.035, piece);
	}

	ALBEDO = film * film;	// picked by eye in sRGB
	ALPHA = alpha;
}
