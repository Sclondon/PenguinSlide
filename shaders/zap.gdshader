shader_type spatial;
// A penguin that has just been stung flicks to an X-ray and back (zap_look.gd). One program
// for all of it, worn only while that lasts: `part` says what is being drawn.
//
//   0 the body. X-ray: only its far side is drawn, at its real depth. The skeleton is inside
//     it, so the ordinary depth test shows the bones in front of it, and hides them behind
//     the track, another racer or anything else in front. Nothing reads the screen or the
//     depth, nothing is blended, sorted or drawn without a depth test.
//   1 the clothes. X-ray: the same flat colour, but moved back to just behind the skeleton
//     (only in depth), so they add to the silhouette and never cover the bones.
//   2 the edge, the next pass of 0 and 1: the mesh a little fatter. Its far side, behind all
//     of that, is the bright line round the silhouette. Its near side is the crackles.
//   3 the skeleton.
//
// Between the two looks the pixels change over in the recovery's own pattern (flash.gdshader).
// A pixel is wholly one look or the other in every part, so there are never any holes.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform int part = 0;
// As the normal material has them (as in flash.gdshader).
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.55;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
uniform bool two_sided = false;
uniform float squares_across = 195.0;

uniform vec3 inside_color : source_color = vec3(0.12, 0.09, 0.40);
uniform vec3 glow_color : source_color = vec3(0.27, 0.26, 0.78);
uniform vec3 edge_color : source_color = vec3(0.80, 0.98, 1.0);
uniform vec3 bone_color : source_color = vec3(1.0, 0.955, 0.82);
uniform vec3 bone_edge : source_color = vec3(0.45, 0.66, 1.0);
// How thick the edge is: a share of the screen's short side, but never more than this (metres).
uniform float edge_share = 0.0072;
uniform float edge_most = 0.034;
// How far behind the penguin's middle its clothes and its edge are drawn (metres, full size).
uniform float clothes_back = 0.25;
uniform float edge_back = 0.40;
uniform float crackle_size = 5.2;

// Each racer's own (it has its own materials): the share of its pixels that are X-ray, how
// strong its crackles are, and the time since the sting. Not instance uniforms: a browser's
// buffer for those can be full (zap_look.gd).
uniform float zap : hint_range(0.0, 1.0) = 0.0;
uniform float crackle : hint_range(0.0, 1.0) = 0.0;
uniform float zap_clock = 0.0;

varying vec3 at;
// Where "just behind the skeleton" is: an upright plane through the penguin, facing the camera.
varying vec3 plane_normal;
varying float plane_at;

const float BAYER[16] = {
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
};

void vertex() {
	at = VERTEX;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 middle = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	vec3 up = normalize((VIEW_MATRIX * vec4(MODEL_MATRIX[1].xyz, 0.0)).xyz);
	vec3 from_eye = normalize(middle);
	// (not quite upright, so it still works from straight above)
	plane_normal = normalize(from_eye - up * dot(from_eye, up) * 0.85);
	plane_at = dot(middle, plane_normal) + size * (part == 2 ? edge_back : clothes_back);
	if (part == 2) {
		float away = max(0.1, -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
		float tall = VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]) * 0.5;
		float thick = edge_share * min(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y) * away / tall;
		// it ripples a little
		float ripple = sin(at.y * 19.0 + at.x * 11.0 - zap_clock * 21.0) * sin(at.z * 13.0 - at.x * 17.0 + zap_clock * 16.0);
		VERTEX += NORMAL * min(thick, edge_most * size) * (1.0 + 0.5 * ripple) / size;
	}
}

// The window depth of a point once it's moved straight back from the eye to the plane, if it
// isn't already past it. Compatibility's depth is reversed, so nearer is more.
float depth_at(vec3 point, vec3 facing, float far_off, mat4 projection) {
	float further = max(1.0, far_off / max(0.0001, dot(point, facing)));
	vec4 clip = projection * vec4(0.0, 0.0, point.z * further, 1.0);
	return 0.5 + 0.5 * clip.z / clip.w;
}

void fragment() {
	float depth = FRAGCOORD.z;
	float side = max(1.0, floor(min(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y) / squares_across + 0.5));
	ivec2 cell = ivec2(mod(floor(FRAGCOORD.xy / side), 4.0));
	bool xray = (BAYER[cell.y * 4 + cell.x] + 0.5) / 16.0 < zap;
	float rim = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);

	// a few thin, curved lines that wander over the surface, each only a short way
	vec3 q = at * crackle_size;
	float t = zap_clock * 2.6;
	float wander = sin(q.x * 1.3 + 2.1 * sin(q.y * 0.9 + t * 1.3) + t)
			+ sin(q.y * 1.5 + 1.8 * sin(q.z * 1.2 - t) - t * 0.8)
			+ sin(q.z * 1.4 + 1.6 * sin(q.x * 1.1 + t * 0.9) + t * 0.7);
	float line = abs(wander) / max(fwidth(wander), 0.0001);
	float lit = smoothstep(0.35, 0.75, sin(q.y * 1.1 + q.x * 0.7 - t * 2.2) * sin(q.z * 1.2 - q.x * 0.8 + t * 1.7));

	vec3 color = inside_color;
	vec3 surface = vec3(0.0);
	float rough = 1.0;
	float spec = 0.0;
	if (IN_SHADOW_PASS) {
		// the shadow stays solid, and is the body's and clothes' own
		if (part >= 2) {
			discard;
		}
	} else if (part == 3) {
		bool hole = UV.x > 0.5;
		float top = 0.5 + 0.5 * NORMAL.y;
		color = hole ? inside_color : mix(bone_color * mix(0.80, 1.0, top), bone_edge, smoothstep(0.45, 0.95, rim));
	} else if (part == 2) {
		if (FRONT_FACING) {
			float spark = crackle * lit * (1.0 - smoothstep(0.7, 2.1, line));
			if (spark < 0.3) {
				discard;
			}
			color = mix(bone_edge, edge_color, smoothstep(0.3, 0.8, spark));
		} else {
			if (!xray) {
				discard;
			}
			color = edge_color;
			depth = min(depth, depth_at(VERTEX, plane_normal, plane_at, PROJECTION_MATRIX));
		}
	} else if (xray) {
		if (part == 0 && FRONT_FACING) {
			discard;
		}
		color = mix(inside_color, glow_color, part == 0 ? rim * rim : 0.0);
		if (part == 1) {
			depth = min(depth, depth_at(VERTEX, plane_normal, plane_at, PROJECTION_MATRIX));
		}
	} else {
		if (!two_sided && !FRONT_FACING) {
			discard;
		}
		surface = texture(albedo_tex, UV).rgb;
		color = vec3(0.0);
		rough = roughness_amount;
		spec = specular_amount;
	}
	ALBEDO = surface;
	EMISSION = color;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = spec;
	DEPTH = depth;
}
