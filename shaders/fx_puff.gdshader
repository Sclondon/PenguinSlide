shader_type spatial;
// The cloud puffs. They're matte and lit by the course, like the penguin. They're pale on top
// and cool blue underneath, so they look soft and show on white snow. A puff is written once,
// when it's let go. How it moves, grows and shrinks is worked out here from its age.
//
// MODEL_MATRIX isn't a transform. Its columns are: 0 its drift, which dies down, 1 the velocity
// it keeps, 2 the way up (x, z) and when it was let go (below 0 if up points down), 3 where.
// COLOR: its colour and how big. INSTANCE_CUSTOM: how long it lasts (below 0: held, so it
// doesn't change), which way it's turned, how soon the kept velocity dies down, and its trail,
// from 1 (0: none). On a trail, everything is (right, up, back).
render_mode specular_disabled, shadows_disabled, skip_vertex_transform;

#include "fx_path.gdshaderinc"

uniform float bright = 1.0;
uniform float size = 1.0;
uniform float flat_by = 0.8;
// how big it is when it's just puffed up, as a share of its full size: it goes on growing
uniform float first_size = 0.6;
uniform float shade = 1.0;
uniform vec3 under : source_color = vec3(0.6, 0.73, 0.92);
uniform float near_gone = 0.8;		// gone this near the camera, whole from twice as far
// Plain material uniform (not instance uniform): WebGL 2 clamps the shared instance buffer to 16 KB.
uniform float now = 0.0;

varying float v_top;

void vertex() {
	float life = abs(INSTANCE_CUSTOM.x);
	float t = now - abs(MODEL_MATRIX[2].z);
	float age = t / max(life, 0.01);
	float big = COLOR.a * size;
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 up = vec3(MODEL_MATRIX[2].x, 0.0, MODEL_MATRIX[2].y);
	up.y = sqrt(max(0.0, 1.0 - dot(up, up))) * (MODEL_MATRIX[2].z < 0.0 ? -1.0 : 1.0);
	if (INSTANCE_CUSTOM.x > 0.0) {
		big *= age < 0.0 || age > 1.0 ? 0.0 : smoothstep(-0.02, 0.15, age)
				* mix(first_size, 1.0, smoothstep(0.0, 0.6, age)) * (1.0 - smoothstep(0.7, 1.0, age));
		t = clamp(t, 0.0, life);
		at += MODEL_MATRIX[0].xyz * (t - 0.5 * t * t / life);
		if (INSTANCE_CUSTOM.w > 0.5) {
			at += MODEL_MATRIX[1].xyz * t * (1.0 + 0.1 * t);		// falls behind faster and faster
			at = on_trail(int(INSTANCE_CUSTOM.w + 0.5) - 1, at, up);
		} else {
			float drag = max(INSTANCE_CUSTOM.z, 0.01);
			at += MODEL_MATRIX[1].xyz * (1.0 - exp(-drag * t)) / drag;
		}
	}
	vec3 side = normalize(cross(up, abs(up.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)));
	vec3 ahead = cross(side, up);
	float c = cos(INSTANCE_CUSTOM.y);
	float s = sin(INSTANCE_CUSTOM.y);
	mat3 turned = mat3(side * c - ahead * s, up, side * s + ahead * c);
	float close = -(VIEW_MATRIX * vec4(at, 1.0)).z;
	big *= smoothstep(near_gone, near_gone * 2.0, close);
	v_top = NORMAL.y * 0.75 + (VERTEX.y - 0.25) * 1.2;
	VERTEX = (VIEW_MATRIX * vec4(at + turned * (VERTEX * vec3(1.0, flat_by, 1.0)) * big, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (turned * normalize(NORMAL / vec3(1.0, flat_by, 1.0))));
	if (big < 0.001) {
		VERTEX = vec3(0.0, 0.0, 10.0);		// nothing to draw: every corner behind the camera
	}
}

void fragment() {
	float top_t = smoothstep(-0.38, 0.62, v_top);
	float rim = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.2) * 0.18;
	vec3 shaded = COLOR.rgb * mix(mix(vec3(1.0), under, shade * 0.85), vec3(1.04), top_t) * bright;
	ALBEDO = clamp(shaded + vec3(rim), vec3(0.0), vec3(1.0));
	ROUGHNESS = 1.0;
}
