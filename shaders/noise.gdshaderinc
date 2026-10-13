// Shared procedural noise for the ice and snow surface shaders.
// No shader_type here — this is included into a shader that declares its own.

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Trilinear value noise. 3D rather than triplanar, so a trough floor and its walls share
// one continuous field with no projection seams where they meet.
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z);
}

float fbm(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int k = 0; k < 4; k++) {
		sum += amp * vnoise(p);
		p *= 2.03;
		amp *= 0.5;
	}
	return sum;
}

// Ridged noise: sharp valleys where the field crosses 0.5 -> reads as cracks / veins.
float veins(vec3 p) {
	float n = fbm(p);
	return 1.0 - smoothstep(0.0, 0.12, abs(n - 0.5));
}

// World-space checkerboard, projected from the dominant normal axis. Kept on both surface
// shaders at low strength so the course still works as a ruler for gauging size and speed.
float checker_tint(vec3 wp, vec3 wn, float square_size) {
	vec3 an = abs(wn);
	vec2 uv;
	if (an.y >= an.x && an.y >= an.z) {
		uv = wp.xz;
	} else if (an.x >= an.z) {
		uv = wp.zy;
	} else {
		uv = wp.xy;
	}
	vec2 cell = floor(uv / square_size);
	return mod(cell.x + cell.y, 2.0);
}
