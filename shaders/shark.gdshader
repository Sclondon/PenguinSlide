shader_type spatial;
// The shark (models/items/shark.glb), ridden or in a bubble: one program, opaque, lit like
// the penguin. No depth or screen reads.
//
// It swims the way GameCommon's motion families do (godot/motion-families, swim_core): a wave
// runs back along the body and grows towards the tail, and each slice turns about the body's
// line, so the fins and tail follow it. This is that sum cut down to what the shark needs.
// The middle, from HELD.x to HELD.y metres forward of the origin, never moves: the penguin
// lies there and holds the fin. (The build scripts have the same numbers.)
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.5;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
uniform float tail_reach = 0.25;		// how far the tail swings either way (m)
uniform float head_reach = 0.035;
uniform float tail_turn = 0.34;			// how far the tail and nose bend into a full turn (m)
uniform float head_turn = 0.15;
uniform float arch_reach = 0.22;
uniform float edge = 0.06;				// how soft the cut edge is (m)
uniform float squares_across = 390.0;	// its pattern's squares across the screen's short side

// Each shark's own.
instance uniform float swim_speed = 0.0;	// beats a second, by the shader's own clock (for a bubble)
instance uniform float phase = 0.0;			// beats, added to that (shark_ride.gd moves it, so its speed can change)
instance uniform float turn : hint_range(-1.0, 1.0) = 0.0;	// 1 bends hard right
instance uniform float size = 1.0;			// how big the swing is: 1 as ridden, 0 still
instance uniform float arch : hint_range(-1.0, 1.0) = 0.0;	// 1 nose and tail down, as at the top of a leap
// The ground: its up (xyz, length 1, world space) and minus its height along that (w). Nothing
// below it is drawn. All 0: nothing is cut.
instance uniform vec4 cut = vec4(0.0);

const vec2 HELD = vec2(0.15, 1.15);
const vec2 ENDS = vec2(-1.42, 1.86);
const float LINE = -0.95;			// the height of the body's line

const float BAYER[16] = {
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
};

varying float above;

// How far the body's line is moved, to the right and up, this far forward of the origin.
vec2 line_at(float ahead, float beat) {
	float back = max(0.0, HELD.x - ahead) / (HELD.x - ENDS.x);
	float front = max(0.0, ahead - HELD.y) / (ENDS.y - HELD.y);
	float back2 = back * back;
	float front2 = front * front;
	float side = size * (tail_reach * back2 * (1.35 - 0.35 * back) * sin(beat - back * 2.6)
			+ head_reach * front2 * sin(beat + 1.2))
			+ turn * (tail_turn * back2 + head_turn * front2);
	return vec2(side, -arch * arch_reach * (back2 + 0.8 * front2));
}

void vertex() {
	// whole turns are taken away first, and every speed comes full circle when TIME starts again
	float beat = 6.2831853 * (fract(TIME * round(swim_speed * 3600.0) / 3600.0) + phase);
	float ahead = -VERTEX.z;
	const float NEAR = 0.01;
	vec2 at = line_at(ahead, beat);
	vec2 slope = (line_at(ahead + NEAR, beat) - line_at(ahead - NEAR, beat)) / (2.0 * NEAR);
	// each slice turns to face along the line
	vec2 cs = 1.0 / sqrt(1.0 + slope * slope);
	vec2 sn = slope * cs;
	float up = VERTEX.y - LINE;
	VERTEX = vec3(at.x + VERTEX.x * cs.x, LINE + at.y + up * cs.y, VERTEX.z + VERTEX.x * sn.x + up * sn.y);
	NORMAL = vec3(NORMAL.x * cs.x + NORMAL.z * -sn.x, NORMAL.y, NORMAL.z * cs.x + NORMAL.x * sn.x);
	NORMAL = normalize(vec3(NORMAL.x, NORMAL.y * cs.y - NORMAL.z * sn.y, NORMAL.z * cs.y + NORMAL.y * sn.y));
	above = dot(cut.xyz, cut.xyz) < 0.5 ? 1.0 : dot(cut.xyz, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz) + cut.w;
}

void fragment() {
	if (above < edge) {
		float side = max(1.0, floor(min(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y) / squares_across + 0.5));
		ivec2 cell = ivec2(mod(floor(FRAGCOORD.xy / side), 4.0));
		if (above / edge < (BAYER[cell.y * 4 + cell.x] + 0.5) / 16.0) {
			discard;
		}
	}
	ALBEDO = texture(albedo_tex, UV).rgb;
	ROUGHNESS = roughness_amount;
	METALLIC = 0.0;
	SPECULAR = specular_amount;
}
