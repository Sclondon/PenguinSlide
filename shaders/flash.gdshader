shader_type spatial;
// A penguin that has just been hit and can't be hit again: solid, then up to half its pixels
// left out in an ordered 4x4 pattern. Worn only while that lasts (penguin_look.gd), so the
// normal materials never pay for a discard. Lit like them, and opaque: nothing is blended or
// sorted, and the screen isn't read.
//
// One program for the body and the clothes. A material drawn from both sides would need
// other render modes, and so a second program: instead everything is drawn from both, and
// the backs are left out here unless two_sided says the original shows them.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.55;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
uniform bool two_sided = false;
// How many squares of the pattern fit across the screen's short side, so they are as big on
// a phone of any resolution. It is fixed to the screen, so it doesn't crawl over the body.
uniform float squares_across = 195.0;
// The share of pixels left out, 0 to 0.5. Plain uniform (not instance uniform): WebGL 2 clamps
// the shared instance buffer to 16 KB, and penguin_look.gd toggles the flash material on/off
// cleanly for each blink.
uniform float flash : hint_range(0.0, 0.5) = 0.5;

const float BAYER[16] = {
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
};

void fragment() {
	// (not for the shadow: there the faces are the other way round, so it would be wrong)
	if (!two_sided && !FRONT_FACING && !IN_SHADOW_PASS) {
		discard;
	}
	// the shadow stays solid
	if (!IN_SHADOW_PASS && flash > 0.0) {
		float side = max(1.0, floor(min(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y) / squares_across + 0.5));
		ivec2 cell = ivec2(mod(floor(FRAGCOORD.xy / side), 4.0));
		if ((BAYER[cell.y * 4 + cell.x] + 0.5) / 16.0 < flash) {
			discard;
		}
	}
	ALBEDO = texture(albedo_tex, UV).rgb;
	ROUGHNESS = roughness_amount;
	METALLIC = 0.0;
	SPECULAR = specular_amount;
}
