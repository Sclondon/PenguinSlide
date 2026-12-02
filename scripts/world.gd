extends Node3D
## Everything around a course that isn't the course: sky, sun, fill light, sea, clouds, icebergs.
## The sea, cloud and iceberg scripts and shaders are the prototype's. New stages use painted
## 2:1 skies and light tables from textures/sky/skies.json.

const JellyLook := preload("res://scripts/jelly_look.gd")
const Mats := preload("res://scripts/mats.gd")
const Bubble := preload("res://scripts/item_bubble.gd")
const PenguinLook := preload("res://scripts/penguin_look.gd")
const OceanScript := preload("res://scripts/ocean.gd")
const CloudScript := preload("res://scripts/cloud_field.gd")
const BergField := preload("res://scripts/iceberg_field.gd")
const Berg := preload("res://scripts/iceberg.gd")

const SKIES_PATH := "res://textures/sky/skies.json"
const DEFAULT_SKY_TOP := Color(0.34, 0.5, 0.78)
const DEFAULT_GROUND := Color(0.72, 0.72, 0.86)
const DEFAULT_SUN_COLOR := Color(1.0, 0.82, 0.6)

var _ocean: MeshInstance3D
var _bergs: Node3D
var _clouds: MultiMeshInstance3D
var _env: Environment
var _default_sky: Sky
var _sun: DirectionalLight3D
var _fill: DirectionalLight3D
var _fill_elevation := 18.0
var _skies := {}
var _current_sky := ""


func _ready() -> void:
	# Update the fill light after chase_cam moves the camera.
	process_priority = 10
	_load_skies()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = DEFAULT_SKY_TOP
	sky_material.sky_horizon_color = Mats.HORIZON
	sky_material.ground_bottom_color = DEFAULT_GROUND
	sky_material.ground_horizon_color = Mats.HORIZON
	_default_sky = Sky.new()
	_default_sky.sky_material = sky_material

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = _default_sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.5
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_light_color = Mats.HORIZON
	_env.fog_density = 1.0
	_env.fog_sky_affect = 0.0
	_env.fog_depth_begin = 500.0
	_env.fog_depth_end = 3200.0
	var holder := WorldEnvironment.new()
	holder.environment = _env
	add_child(holder)

	_sun = DirectionalLight3D.new()
	_sun.basis = Basis.looking_at(-Mats.TO_SUN, Vector3.UP)
	_sun.light_color = DEFAULT_SUN_COLOR
	_sun.light_energy = 1.1
	# a low sun ahead would white out the ice
	_sun.light_specular = 0.15
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 140.0
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(_sun)

	# Hero 3/4 key light following the camera on layer 2 (racers, chick, seal, items) so
	# characters always get crisp cel light/shadow contrast and specular/rim pop without blowing out the track.
	_fill = DirectionalLight3D.new()
	_fill.shadow_enabled = false
	_fill.light_specular = 0.85
	_fill.light_cull_mask = 2
	_fill.visible = false
	add_child(_fill)

	Bubble.set_light(Mats.TO_SUN, _sun.light_color, DEFAULT_SKY_TOP, Mats.HORIZON, DEFAULT_GROUND)
	JellyLook.set_light(Mats.TO_SUN, _sun.light_color, DEFAULT_SKY_TOP, Mats.HORIZON, DEFAULT_GROUND)

	var plane := PlaneMesh.new()
	plane.size = Vector2(6000, 6000)
	plane.subdivide_width = 100
	plane.subdivide_depth = 100
	plane.material = Mats.ocean()
	var ocean := MeshInstance3D.new()
	_ocean = ocean
	ocean.mesh = plane
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ocean.extra_cull_margin = 15.0
	ocean.set_script(OceanScript)
	ocean.set(&"quad_size", 6000.0 / 101.0)
	add_child(ocean)


func _load_skies() -> void:
	var json := load(SKIES_PATH) as JSON
	if json != null and json.data is Dictionary and json.data.has("skies"):
		_skies = json.data["skies"]


func _process(_delta: float) -> void:
	if _fill == null or not _fill.visible:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var fwd := -cam.global_basis.z
	if fwd.x * fwd.x + fwd.z * fwd.z < 0.0001:
		return
	# 3/4 studio hero key angle (39 deg off to upper-side behind camera) for crisp cel & smooth form.
	var az := atan2(fwd.x, -fwd.z) + PI - 0.68
	var el := deg_to_rad(maxf(34.0, _fill_elevation + 16.0))
	var to_fill := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	_fill.basis = Basis.looking_at(-to_fill, Vector3.UP)


static func _color(arr: Array, fallback := Color.WHITE) -> Color:
	return Color(float(arr[0]), float(arr[1]), float(arr[2])) if arr.size() >= 3 else fallback


static func _dir_from_deg(az_deg: float, el_deg: float) -> Vector3:
	var az := deg_to_rad(az_deg)
	var el := deg_to_rad(el_deg)
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)).normalized()


## Applies a stage's painted sky and lights (from skies.json), or restores the default sunset sky.
func set_sky(course_id: String, track_node: Node3D = null) -> void:
	var key := course_id if _skies.has(course_id) else ""
	if key == "":
		if _current_sky != "":
			_current_sky = ""
			_env.sky = _default_sky
			_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			_env.ambient_light_energy = 0.5
			_env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
			_env.fog_light_color = Mats.HORIZON
			_env.fog_depth_begin = 500.0
			_env.fog_depth_end = 3200.0
			_sun.basis = Basis.looking_at(-Mats.TO_SUN, Vector3.UP)
			_sun.light_color = DEFAULT_SUN_COLOR
			_sun.light_energy = 1.1
			_fill.visible = false
			Mats.ocean().set_shader_parameter("horizon_color", Mats.HORIZON)
			Mats.ocean().set_shader_parameter("sun_direction", Mats.TO_SUN)
			Bubble.set_light(Mats.TO_SUN, DEFAULT_SUN_COLOR, DEFAULT_SKY_TOP, Mats.HORIZON, DEFAULT_GROUND)
			JellyLook.set_light(Mats.TO_SUN, DEFAULT_SUN_COLOR, DEFAULT_SKY_TOP, Mats.HORIZON, DEFAULT_GROUND)
			PenguinLook.set_stage_light(Color(0.52, 0.58, 0.78), Color(1.0, 0.94, 0.88))
		return
	var entry: Dictionary = _skies[key]
	if key != _current_sky:
		_current_sky = key
		var tex_path := str(entry.get("texture", ""))
		var tex := load(tex_path) as Texture2D if tex_path != "" and ResourceLoader.exists(tex_path) else null
		if tex != null:
			var pano := PanoramaSkyMaterial.new()
			pano.panorama = tex
			pano.filter = true
			pano.energy_multiplier = 1.0
			var sky := Sky.new()
			sky.sky_material = pano
			_env.sky = sky
		else:
			_env.sky = _default_sky
	var sun_cfg: Dictionary = entry["sun"]
	var amb_cfg: Dictionary = entry["ambient"]
	var fill_cfg: Dictionary = entry["fill"]
	var fog_cfg: Dictionary = entry["fog"]
	var to_sun := _dir_from_deg(float(sun_cfg["azimuth_deg"]), float(sun_cfg["elevation_deg"]))
	var sun_col := _color(sun_cfg["color"], DEFAULT_SUN_COLOR)
	var amb_col := _color(amb_cfg["color"], DEFAULT_SKY_TOP)
	var fog_col := _color(fog_cfg["color"], Mats.HORIZON)
	var sea_col := _color(entry.get("sea", []), DEFAULT_GROUND)

	_env.background_mode = Environment.BG_SKY
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = amb_col
	_env.ambient_light_energy = float(amb_cfg["energy"])
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_light_color = fog_col
	_env.fog_density = 1.0
	_env.fog_sky_affect = 0.0
	_env.fog_depth_begin = float(fog_cfg.get("begin", 500.0))
	_env.fog_depth_end = float(fog_cfg.get("end", 3200.0))

	var sun_up := Vector3.BACK if absf(to_sun.y) > 0.99 else Vector3.UP
	_sun.basis = Basis.looking_at(-to_sun, sun_up)
	_sun.light_color = sun_col
	_sun.light_energy = float(sun_cfg["energy"])

	_fill.visible = true
	_fill.light_color = _color(fill_cfg["color"], Color.WHITE)
	_fill.light_energy = float(fill_cfg["energy"]) * 0.68
	_fill_elevation = float(fill_cfg.get("elevation_deg", 18.0))

	Mats.ocean().set_shader_parameter("horizon_color", fog_col)
	Mats.ocean().set_shader_parameter("sun_direction", to_sun)
	Bubble.set_light(to_sun, sun_col, amb_col, fog_col, sea_col)
	JellyLook.set_light(to_sun, sun_col, amb_col, fog_col, sea_col)
	var cool_shade := Color(amb_col.r * 0.60, amb_col.g * 0.66, minf(1.0, amb_col.b * 0.86))
	var rim_tint := sun_col.lerp(Color.WHITE, 0.45)
	PenguinLook.set_stage_light(cool_shade, rim_tint)
	if track_node != null and track_node.has_method(&"set_sea_color") and entry.has("sea"):
		track_node.call(&"set_sea_color", sea_col)


## Sets the far scenery round a course: clouds above its top, icebergs clear of its mountain.
## The plain new tracks have only their own sea.
func hide_far() -> void:
	_ocean.visible = false
	if is_instance_valid(_clouds):
		_clouds.visible = false
	if is_instance_valid(_bergs):
		_bergs.visible = false


func show_far() -> void:
	_ocean.visible = true
	if is_instance_valid(_clouds):
		_clouds.visible = true
	if is_instance_valid(_bergs):
		_bergs.visible = true


func dress(course: Node3D) -> void:
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	for point: Vector3 in course.centers:
		low = low.min(point)
		high = high.max(point)
	var middle := (low + high) * 0.5
	if _clouds:
		_clouds.queue_free()
	var puff := SphereMesh.new()
	puff.radius = 1.0
	puff.height = 2.0
	puff.radial_segments = 12
	puff.rings = 6
	puff.material = Mats.cloud()
	# shade the clouds as one layer: mostly lit, bluer underneath
	Mats.cloud().set_shader_parameter("cloud_base_y", high.y + 330.0 - 700.0)
	Mats.cloud().set_shader_parameter("cloud_layer_height", 950.0)
	_clouds = MultiMeshInstance3D.new()
	_clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_clouds.set_script(CloudScript)
	_clouds.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for pair: Array in [
		["cloud_count", 22], ["puffs_per_cloud", 16], ["field_center", Vector3(middle.x, high.y + 330.0, middle.z)],
		["field_size", Vector3(3200, 420, 3200)], ["random_seed", 235234671], ["puff_mesh", puff],
		["cloud_radius", 44.0], ["cloud_radius_variance", 1.0], ["puff_spread", Vector3(2, 1, 2)],
		["puff_radius_center", 0.97], ["puff_radius_edge", 0.1], ["wind", Vector3(5, 0, 5)], ["wind_variance", 1.0],
		["reshape_speed", 0.075], ["reshape_amount", 1.0], ["reshape_scale", 1.0], ["tint_variance", 0.079],
	]:
		_clouds.set(pair[0], pair[1])
	add_child(_clouds)

	if _bergs:
		_bergs.queue_free()
	_bergs = Node3D.new()
	_bergs.set_script(BergField)
	var half: Vector2 = Vector2(high.x - low.x, high.z - low.z) * 0.5 + Vector2.ONE * course.TERRAIN_MARGIN
	for pair: Array in [
		["count", 34], ["inner_radius", minf(half.x, half.y)], ["outer_radius", maxf(half.x, half.y) + 1300.0],
		["field_center", Vector3(middle.x, 0, middle.z)], ["island_center", Vector2(middle.x, middle.z)],
		["island_half", half], ["island_margin", 30.0], ["radius_min", 10.0], ["radius_max", 44.0],
		["solid_within", 0.0], ["ice_material", Mats.berg_ice()], ["snow_material", Mats.snow()], ["iceberg_script", Berg],
	]:
		_bergs.set(pair[0], pair[1])
	add_child(_bergs)
