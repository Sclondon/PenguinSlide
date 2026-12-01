shader_type spatial;
// A soap bubble: a smooth sphere that wobbles, with a thin film's colours, that mirrors the
// world round it, and that pops. One program and one draw for every bubble in every state.
//
// The mesh (made by scripts/item_bubble.gd) holds three parts, drawn in this order:
//   UV.x 0  the sphere turned inside out, so only the inside of its far wall shows
//   UV.x 1  the sphere, so only its near wall shows
//   UV.x 2  (first of all) a disc on the ground below, if the game says where that is
// The item is opaque and drawn before any of them, so the depth test puts it between the walls.
//
// Unshaded, no textures, no screen or depth reads, no depth writing; the depth test stays on.
// The world it mirrors is five settings (set_light in the script), the same for every bubble.
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled;

// Set on each bubble by scripts/item_bubble.gd.
instance uniform float jiggle : hint_range(0.0, 1.0) = 0.0;
instance uniform float pop : hint_range(0.0, 1.0) = 0.0;
instance uniform float set_spot : hint_range(0.0, 1.0) = 0.0;
instance uniform float seed = 0.0;
instance uniform vec3 pop_dir = vec3(0.0, 1.0, 0.0);	// from the middle to the hit, in the bubble's space
instance uniform vec3 ground_at = vec3(0.0);			// from the middle to the ground, in metres; zero: none
instance uniform vec3 ground_up = vec3(0.0, 1.0, 0.0);

group_uniforms world;
uniform vec3 sun_dir = vec3(0.45, 0.42, -0.79);			// towards the sun, length 1
uniform vec3 sun_colour : source_color = vec3(1.0, 0.90, 0.74);
uniform vec3 sky_colour : source_color = vec3(0.34, 0.50, 0.78);
uniform vec3 horizon_colour : source_color = vec3(1.0, 0.80, 0.60);
uniform vec3 ground_colour : source_color = vec3(0.72, 0.82, 0.92);
uniform float film_light = 1.0;			// how bright the film's own colours are: lower at night

group_uniforms mirror;
uniform float mirror_middle = 0.045;	// how much it mirrors straight on
uniform float mirror_edge = 0.62;		// and at its edge
uniform float horizon_line = 0.34;		// the bright line where sky meets ground
uniform float sun_size = 0.026;			// 1 minus the cosine of the sun's half width
uniform float sun_shine = 0.95;

group_uniforms wobble;
uniform float rest_wave = 0.040;		// size of the slow waves, as a share of the radius
uniform float rest_stretch = 0.060;		// slow stretching
uniform float rest_speed = 1.0;
uniform float jiggle_wave = 0.085;		// added at jiggle 1
uniform float jiggle_stretch = 0.20;
uniform float jiggle_speed = 13.0;		// radians a second: about 2 wobbles
uniform float inward_limit = 0.075;		// never dents deeper than this share of the radius

group_uniforms film;
uniform float film_alpha = 0.62;		// near the edge
uniform float middle_alpha = 0.030;		// straight on
uniform float patch_alpha = 0.24;		// soft patches further in, mostly near the top
uniform float low_alpha = 0.22;			// the stronger bands near the bottom
uniform float bands = 1.15;				// how many rainbow bands
uniform float drain = 0.85;				// how much the bands crowd together towards the top
uniform float swirl_speed = 0.22;
uniform vec3 edge_tint = vec3(0.58, 0.50, 0.66);	// as seen (sRGB)
uniform float edge_width = 0.42;		// at the sides; much thinner at the top and bottom
uniform float back_wall = 0.62;			// how strong the far wall is next to the near one
uniform float ring_width = 0.085;		// a set spot's band round the bubble
uniform float ring_alpha = 0.84;
uniform float ring_tilt = 0.55;
uniform float ring_speed = 0.8;

group_uniforms ground;
uniform float shadow_alpha = 0.26;
uniform float shadow_size = 0.85;		// in metres, for a bubble at full size

group_uniforms popping;
uniform float swell = 0.09;
uniform float drift = 0.22;				// how far the pieces fly out
uniform float piece_scale = 8.5;		// higher makes smaller pieces

// What changes slowly is worked out at the corners, so each pixel stays cheap.
varying vec3 v_dir;
varying vec4 v_film;		// the swirl, the colour further in, how far the tear has got, the set spot's band
varying vec3 v_shape;		// which part this is, how wide the edge is, how near the bubble's waist

void vertex() {
	v_shape = vec3(UV.x, 0.0, 0.0);
	if (UV.x > 1.5) {
		// the disc: flat on the ground, closed up when there is none or the bubble has gone
		vec3 side = normalize(cross(ground_up, vec3(0.0, 0.3, 1.0)));
		float there = step(0.001, dot(ground_at, ground_at)) * (1.0 - smoothstep(0.0, 0.5, pop));
		float full = length(MODEL_MATRIX[0].xyz);
		v_dir = VERTEX;
		VERTEX = ground_at / full + ground_up * 0.04 / full
				+ (side * VERTEX.x + cross(side, ground_up) * VERTEX.z) * shadow_size * there;
		v_film = vec4(0.0);
	} else {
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

		// the tear runs from the hit round to the far side, through both walls alike
		float tear = clamp((pop - 0.06 - 0.44 * (0.5 - 0.5 * dot(n, pop_dir))) / 0.5, 0.0, 1.0);
		float out_to = 1.0 + h + swell * smoothstep(0.0, 0.14, pop) + drift * tear * tear;
		VERTEX = n * radius * out_to;
		NORMAL = normalize(n * out_to - (g - n * dot(n, g)));

		// the swirl is fixed to the skin, and the bands crowd together where the film drains
		v_dir = n;
		float st = TIME * swirl_speed + seed;
		vec3 q = n * 1.6 + 0.75 * sin(n.yzx * 2.6 + vec3(1.0, 1.3, -0.8) * st + seed);
		q += 0.40 * sin(q.zxy * 2.1 + vec3(-0.9, 0.7, 1.1) * st);
		float flow = 0.42 * q.y + 0.28 * sin(q.x * 1.7 + q.z) + 0.15 * st;
		float patches = 0.5 + 0.5 * sin(q.x * 2.3 - q.z * 1.9 + 1.3 * sin(q.y * 1.6));
		float turn = TIME * ring_speed + seed;
		vec3 pole = normalize(vec3(sin(turn) * ring_tilt, 1.0, cos(turn) * ring_tilt));
		// soft colour further in: patches near the top, stronger bands near the bottom
		float tint = patch_alpha * smoothstep(0.42, 0.85, patches) * (0.35 + 0.65 * smoothstep(-0.5, 0.7, n.y))
				+ low_alpha * smoothstep(0.05, 0.95, -n.y) * (0.45 + 0.55 * patches);
		v_film = vec4(flow + drain * n.y * (0.6 + 0.4 * n.y), tint, tear, dot(n, pole));
		// an uneven edge: widest at the sides, thin at the top and bottom
		float side = 1.0 - n.y * n.y;
		v_shape.yz = vec2(edge_width * (0.38 + 0.62 * side * side) * (0.70 + 0.60 * patches), side);
	}
}

vec3 rainbow(float path) {
	// the three colours repeat together, a third of a turn apart: always a colour, never grey
	return vec3(0.68, 0.64, 0.74) + vec3(0.32, 0.28, 0.26) * cos(6.2832 * (path + vec3(0.0, 0.36, 0.68)));
}

void fragment() {
	if (v_shape.x > 1.5) {
		// a soft shadow with a faint ring of the film's light in it
		float d = length(v_dir.xz);
		float soft = max(0.0, 1.0 - d);
		float ring = soft * d * d * 1.6;
		vec3 light = rainbow(d * 1.6 + 0.2) * film_light;
		float dark = shadow_alpha * soft * soft * (3.0 - 2.0 * soft);
		ALPHA = dark + ring * 0.30;
		ALBEDO = mix(ground_colour * 0.22, light * light, ring * 0.30 / max(ALPHA, 0.001));
	} else {
		bool near = v_shape.x > 0.5;
		float wall = near ? 1.0 : back_wall;
		vec3 n = normalize(NORMAL);
		float turned = dot(n, VIEW);
		float facing = abs(turned);
		float rim = 1.0 - facing;
		float rim2 = rim * rim;

		// the film, fixed to the skin; only a little of its colour comes from the angle.
		// Colour near the middle belongs to the far wall, behind the food.
		vec3 film = rainbow(bands * (v_film.x + 0.22 * rim) + (near ? 0.0 : 0.30));
		float alpha = middle_alpha + film_alpha * rim2 * (0.55 + 0.45 * v_shape.z)
				+ v_film.y * (near ? 0.10 + 1.10 * rim : 0.60 + 0.40 * rim);
		float edge = clamp((v_shape.y - facing) / (v_shape.y * 0.75), 0.0, 1.0);
		film = mix(film, edge_tint * (0.20 + 1.05 * film), edge * 0.85) * film_light;
		alpha = mix(alpha, 0.88, edge * (0.55 + 0.45 * v_shape.z)) * wall;
		film *= film;	// picked by eye in sRGB

		// the world in the film. The far wall is hollow, so there it comes out upside down.
		// (2 n (n.v) - v is the mirrored way; only how far up it points and how near the sun matter)
		vec3 to = 2.0 * turned * n - VIEW;
		float up = dot(to, VIEW_MATRIX[1].xyz);
		vec3 world = mix(horizon_colour, up > 0.0 ? sky_colour : ground_colour, min(1.0, up > 0.0 ? up * 2.4 : up * -7.0));
		float line = max(0.0, 1.0 - abs(up - 0.015) * 14.0);
		float mirror = mirror_middle + mirror_edge * rim2 * rim
				+ horizon_line * line * (near ? 0.12 + 0.88 * rim : 0.55);
		mirror *= (1.0 - 0.60 * edge) * wall;		// or it would wash the edge out on snow and at night
		world += horizon_colour * (line * 0.35);

		// a set spot's band goes right round, in front of the food and behind it
		if (set_spot > 0.5) {
			float off = abs(v_film.w) / ring_width;
			float ring = 1.0 - smoothstep(0.75, 1.0, off);
			vec3 band = rainbow(v_film.x * 0.6 + v_dir.x * 0.5) * (0.80 + 0.35 * smoothstep(0.35, 0.85, off));
			band = mix(band, vec3(1.0, 0.97, 0.94), 0.22) * (near ? 0.96 : 0.78) * mix(1.0, film_light, 0.6);
			film = mix(film, band * band, ring);
			alpha = mix(alpha, ring_alpha, ring);
			mirror *= 1.0 - 0.6 * ring;
		}

		// the sun: big and soft on the near wall, small and the other way up on the far one
		float from_sun = 1.0 - dot(to, (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
		float spot = near ? sun_size : sun_size * 0.45;
		float shine = sun_shine * (1.0 - smoothstep(spot * 0.20, spot, from_sun));
		if (near) {
			shine *= 0.45 + 0.55 * min(1.0, rim * 5.0);		// softer over the food
			shine += 0.22 * max(0.0, 1.0 - from_sun / (spot * 5.0)) * (1.0 - shine);
		}

		// the mirror lies over the film, and the sun over both
		float both = mirror + alpha * (1.0 - mirror);
		film = mix(film, world, mirror / both);
		alpha = shine + both * (1.0 - shine);
		film = mix(film, sun_colour * 1.15, shine / alpha);

		if (pop > 0.0) {
			// the film breaks into pieces that shrink, each with a bright curled edge
			vec3 q = v_dir * piece_scale + seed;
			float piece = 0.5 + 0.34 * dot(sin(q), cos(q.zxy * 1.3));
			float torn = smoothstep(0.0, 0.05, v_film.z);
			piece -= 0.7 * smoothstep(0.70, 1.0, dot(normalize(v_dir), pop_dir)) * smoothstep(0.0, 0.1, v_film.z);	// opens at the hit
			float gone = mix(-0.20, 1.12, v_film.z * (0.55 + 0.45 * v_film.z));
			float curl = 1.0 - smoothstep(gone + 0.05, gone + 0.20, piece);
			alpha = mix(alpha, max(alpha, 0.16 * wall), torn);
			alpha = mix(alpha, 0.88 * wall, curl * torn);
			alpha *= smoothstep(gone, gone + 0.035, piece);
		}

		ALBEDO = film;
		ALPHA = alpha;
	}
}
