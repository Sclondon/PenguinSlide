extends RefCounted
## The shared materials, made once. Every ice is one shader and every snow another, with
## different settings; both read one small noise texture, made once at the start.

const ICE := preload("res://shaders/ice.gdshader")
const SNOW := preload("res://shaders/snow.gdshader")
const OCEAN := preload("res://shaders/ocean.gdshader")
const CLOUD := preload("res://shaders/cloud.gdshader")
const PAD := preload("res://shaders/pad.gdshader")

## Late-afternoon light: world.gd, the sea and the clouds all use these.
const TO_SUN := Vector3(0.45, 0.42, -0.79)
const HORIZON := Color(1.0, 0.8, 0.6)
const NOISE_SIZE := 128

static var _made := {}
static var _noise_tex: Texture2D


static func noise() -> Texture2D:
	if _noise_tex == null:
		var source := FastNoiseLite.new()
		source.seed = 7
		source.frequency = 0.045
		source.fractal_octaves = 4
		var image := source.get_seamless_image(NOISE_SIZE, NOISE_SIZE)
		image.generate_mipmaps()
		_noise_tex = ImageTexture.create_from_image(image)
	return _noise_tex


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
		"noise_tex": noise(), "along_track": true,
		"ice_deep": Color(0.02, 0.36, 0.36), "ice_shallow": Color(0.42, 0.82, 0.74),
	})


static func snow() -> ShaderMaterial:
	return _shader("snow", SNOW, {
		"noise_tex": noise(), "snow_lit": Color(1.0, 0.97, 0.92), "snow_shade": Color(0.68, 0.73, 0.88),
		"noise_scale": 0.05, "drift_amount": 0.6,
	})


## The edges of the slide: the brightest snow, so the line of the course stands out.
static func lip() -> ShaderMaterial:
	return _shader("lip", SNOW, {
		"noise_tex": noise(), "snow_lit": Color(1.0, 0.98, 0.94), "snow_shade": Color(0.86, 0.88, 0.95),
		"noise_scale": 0.08, "drift_amount": 0.5, "glow": 0.22,
	})


## Mountainside: broader drifts and bluer shade, so it reads apart from the track's banks.
static func mountain() -> ShaderMaterial:
	return _shader("mountain", SNOW, {
		"noise_tex": noise(), "snow_lit": Color(0.9, 0.84, 0.82), "snow_shade": Color(0.5, 0.55, 0.76),
		"noise_scale": 0.012, "drift_amount": 1.0,
	})


## Snow on something that moves (snowballs, mounds).
static func snow_object() -> ShaderMaterial:
	return _shader("snowobj", SNOW, {
		"noise_tex": noise(), "snow_lit": Color(1.0, 0.98, 0.95), "snow_shade": Color(0.7, 0.75, 0.88),
		"noise_scale": 0.5, "drift_amount": 0.8, "object_space": true, "glow": 0.15,
	})


static func berg_ice() -> ShaderMaterial:
	return _shader("berg", ICE, {
		"noise_tex": noise(), "ice_deep": Color(0.1, 0.42, 0.5), "ice_shallow": Color(0.66, 0.88, 0.9),
		"noise_scale": 0.012, "frost_amount": 0.45, "rim_strength": 0.5,
	})


static func ocean() -> ShaderMaterial:
	return _shader("ocean", OCEAN, {
		"deep_color": Color(0.06, 0.22, 0.36), "shallow_color": Color(0.18, 0.52, 0.66),
		"horizon_color": HORIZON, "wave_amplitude": 0.55, "wave_length": 34.0,
		"wave_speed": 0.6, "wave_dir_deg": 25.0, "wave_spread_deg": 55.0,
		"sun_direction": TO_SUN, "detail_fade_start": 500.0, "detail_fade_end": 2600.0,
		# no island box to foam against: the mountain meets the sea where it will
		"island_center": Vector2(0, 0), "island_half": Vector2(1, 1), "foam_width": 0.01,
	})


static func cloud() -> ShaderMaterial:
	return _shader("cloud", CLOUD, {
		"shade_color": Color(0.72, 0.62, 0.78), "sun_direction": TO_SUN,
		"rim_strength": 0.2, "form_weight": 0.3, "cloud_base_y": -410.0, "cloud_layer_height": 2000.0,
	})


static func pad() -> ShaderMaterial:
	return _shader("pad", PAD, {})


## A ground material by name (the "look" of a surface in surfaces.gd).
static func named(id: String) -> Material:
	match id:
		"track_ice": return track_ice()
		"lip": return lip()
		"mountain": return mountain()
	return snow()
