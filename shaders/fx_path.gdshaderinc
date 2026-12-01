// Where each spray's racer has just been, so its trail lies along the track through bends, dips
// and crests, and doesn't fly off in a straight line. scripts/fx.gd fills these in (class Trail).
// A trail has POINTS points: the racer now, then one every GAP metres of the way it came.

const int TRAILS = 14;
const int POINTS = 12;
const float GAP = 0.6;

// where, and how much the ground curves up to the sides there (m, for each metre out squared)
uniform vec4 trail_at[168];
// the way the ground faces; in the first point, how far it is from there to the second one
uniform vec4 trail_up[168];
// the racer's right
uniform vec4 trail_side[168];

// Turns a place along a trail (how far to its right, how high, how far back) into a place in
// the world, and gives the way up there.
vec3 on_trail(int which, vec3 rel, out vec3 up) {
	int first = clamp(which, 0, TRAILS - 1) * POINTS;
	float start = max(trail_up[first].w, 0.001);
	float back = max(rel.z, 0.0);
	int k = 0;
	float part = back / start;
	if (back > start) {
		float beyond = (back - start) / GAP;
		k = min(1 + int(beyond), POINTS - 2);
		part = beyond - float(k - 1);		// past the last point, it carries straight on
	}
	vec4 a = trail_at[first + k];
	vec4 b = trail_at[first + k + 1];
	float held = min(part, 1.0);
	up = normalize(mix(trail_up[first + k].xyz, trail_up[first + k + 1].xyz, held));
	vec3 side = normalize(mix(trail_side[first + k].xyz, trail_side[first + k + 1].xyz, held));
	vec3 at = mix(a.xyz, b.xyz, part) + cross(side, up) * min(rel.z, 0.0);
	return at + side * rel.x + up * (rel.y + mix(a.w, b.w, held) * rel.x * rel.x);
}
