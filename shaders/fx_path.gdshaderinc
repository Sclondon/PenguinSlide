// Where each spray's racer has just been, so its trail lies along the track through bends, dips
// and crests, and doesn't fly off in a straight line. scripts/fx.gd fills these in (class Trail).
// A trail has POINTS points: the racer now, then one every GAP metres of the way it came.

const int TRAILS = 14;
const int POINTS = 12;
const float GAP = 0.6;

// One row for each trail, and for each point three dots: where, and how much the ground curves
// up to the sides there (m, for each metre out squared); the way the ground faces, and in the
// first point how far it is from there to the second one; the racer's right. A texture, not
// lists of uniforms: those came to over 500 vectors, and WebGL 2 only promises 256 to a vertex
// shader, so the program didn't link and nothing was drawn.
uniform sampler2D trail_points : filter_nearest, repeat_disable;

vec4 trail_dot(int which, int k, int part) {
	return texelFetch(trail_points, ivec2(k * 3 + part, which), 0);
}

// Turns a place along a trail (how far to its right, how high, how far back) into a place in
// the world, and gives the way up there.
vec3 on_trail(int which, vec3 rel, out vec3 up) {
	int first = clamp(which, 0, TRAILS - 1);
	float start = max(trail_dot(first, 0, 1).w, 0.001);
	float back = max(rel.z, 0.0);
	int k = 0;
	float part = back / start;
	if (back > start) {
		float beyond = (back - start) / GAP;
		k = min(1 + int(beyond), POINTS - 2);
		part = beyond - float(k - 1);		// past the last point, it carries straight on
	}
	vec4 a = trail_dot(first, k, 0);
	vec4 b = trail_dot(first, k + 1, 0);
	float held = min(part, 1.0);
	up = normalize(mix(trail_dot(first, k, 1).xyz, trail_dot(first, k + 1, 1).xyz, held));
	vec3 side = normalize(mix(trail_dot(first, k, 2).xyz, trail_dot(first, k + 1, 2).xyz, held));
	vec3 at = mix(a.xyz, b.xyz, part) + cross(side, up) * min(rel.z, 0.0);
	return at + side * rel.x + up * (rel.y + mix(a.w, b.w, held) * rel.x * rel.x);
}
