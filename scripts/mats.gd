extends RefCounted
## The shared materials, made once. The shaders are the prototype's (shaders/), with the
## settings its island used.

const ICE := preload("res://shaders/ice.gdshader")
const SNOW := preload("res://shaders/snow.gdshader")
const OCEAN := preload("res://shaders/ocean.gdshader")
const CLOUD := preload("res://shaders/cloud.gdshader")
const PAD := preload("res://shaders/pad.gdshader")

static var _made := {}


static func _shader(key: String, shader: Shader, params: Dictionary) -> ShaderMaterial:
	if _made.has(key):
		return _made[key]
	var material := ShaderMaterial.new()
	material.shader = shader
	for name: String in params:
		material.set_shader_parameter(name, params[name])
	_made[key] = material
	return material


static func flat(color: Color, rough := 0.6, glow := 0.0) -> StandardMaterial3D:
	var key := "flat%s%.2f%.2f" % [color.to_html(), rough, glow]
	if _made.has(key):
		return _made[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = rough
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	_made[key] = material
	return material


static func track_ice() -> ShaderMaterial:
	return _shader("track", ICE, {
		"ice_deep": Color(0.13, 0.36, 0.66), "ice_shallow": Color(0.5, 0.74, 0.92),
		"noise_scale": 0.13, "frost_amount": 0.6, "crack_amount": 0.23, "crack_scale": 0.35,
		"rough_clear": 0.22, "rough_frost": 0.6, "specular_amount": 0.5, "bump_strength": 0.45,
		"fresnel_power": 0.92, "rim_strength": 0.11, "sparkle_amount": 0.63, "sparkle_scale": 3.0,
		"checker_strength": 0.0,
	})


static func snow() -> ShaderMaterial:
	return _shader("snow", SNOW, {
		"snow_lit": Color(0.9, 0.93, 0.97), "snow_shade": Color(0.66, 0.75, 0.88),
		"noise_scale": 0.3, "drift_amount": 0.45, "roughness_amount": 0.9, "bump_strength": 0.4,
		"sparkle_amount": 1.1, "sparkle_scale": 6.0, "sparkle_threshold": 0.972, "checker_strength": 0.0,
	})


## Mountainside: broader drifts and bluer shade, so it reads apart from the track's banks.
static func mountain() -> ShaderMaterial:
	return _shader("mountain", SNOW, {
		"snow_lit": Color(0.88, 0.91, 0.96), "snow_shade": Color(0.6, 0.7, 0.86),
		"noise_scale": 0.05, "drift_amount": 0.6, "roughness_amount": 0.92, "bump_strength": 0.6,
		"sparkle_amount": 0.7, "sparkle_scale": 4.0, "sparkle_threshold": 0.98, "checker_strength": 0.0,
	})


## Snow on something that moves (snowballs, mounds).
static func snow_object() -> ShaderMaterial:
	return _shader("snowobj", SNOW, {
		"snow_lit": Color(0.97, 0.98, 1.0), "snow_shade": Color(0.62, 0.71, 0.85),
		"noise_scale": 3.0, "drift_amount": 0.6, "bump_strength": 0.4, "object_space": true,
		"sparkle_amount": 1.1, "sparkle_scale": 14.0, "checker_strength": 0.0,
	})


static func berg_ice() -> ShaderMaterial:
	return _shader("berg", ICE, {
		"ice_deep": Color(0.16, 0.38, 0.6), "ice_shallow": Color(0.7, 0.86, 0.96),
		"noise_scale": 0.06, "frost_amount": 0.55, "crack_amount": 0.45, "crack_scale": 0.22,
		"rough_clear": 0.08, "rough_frost": 0.6, "specular_amount": 0.8, "bump_strength": 0.2,
		"fresnel_power": 3.5, "rim_strength": 0.6, "sparkle_amount": 0.7, "sparkle_scale": 2.0,
		"checker_strength": 0.0,
	})


static func ocean() -> ShaderMaterial:
	return _shader("ocean", OCEAN, {
		"deep_color": Color(0.06, 0.22, 0.36), "shallow_color": Color(0.18, 0.52, 0.66),
		"horizon_color": Color(0.75, 0.85, 0.95), "wave_amplitude": 0.55, "wave_length": 34.0,
		"wave_speed": 0.6, "wave_dir_deg": 25.0, "wave_spread_deg": 55.0,
		"sun_direction": Vector3(0, 0.55, -0.83), "detail_fade_start": 500.0, "detail_fade_end": 2600.0,
		# no island box to foam against: the mountain meets the sea where it will
		"island_center": Vector2(0, 0), "island_half": Vector2(1, 1), "foam_width": 0.01,
	})


static func cloud() -> ShaderMaterial:
	return _shader("cloud", CLOUD, {
		"shade_color": Color(0.58, 0.68, 0.86), "sun_direction": Vector3(0, 0.55, -0.83),
		"rim_strength": 0.2, "form_weight": 0.3, "cloud_base_y": -410.0, "cloud_layer_height": 2000.0,
	})


static func pad() -> ShaderMaterial:
	return _shader("pad", PAD, {})
