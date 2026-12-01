extends Node3D
## Everything around a course that isn't the course: sky, sun, sea, clouds, icebergs.
## The sea, cloud and iceberg scripts and shaders are the prototype's.

const JellyLook := preload("res://scripts/jelly_look.gd")
const Mats := preload("res://scripts/mats.gd")
const Bubble := preload("res://scripts/item_bubble.gd")
const OceanScript := preload("res://scripts/ocean.gd")
const CloudScript := preload("res://scripts/cloud_field.gd")
const BergField := preload("res://scripts/iceberg_field.gd")
const Berg := preload("res://scripts/iceberg.gd")

var _ocean: MeshInstance3D
var _bergs: Node3D
var _clouds: MultiMeshInstance3D


func _ready() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.34, 0.5, 0.78)
	sky_material.sky_horizon_color = Mats.HORIZON
	sky_material.ground_bottom_color = Color(0.72, 0.72, 0.86)
	sky_material.ground_horizon_color = Mats.HORIZON
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.5
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Mats.HORIZON
	environment.fog_density = 1.0
	environment.fog_sky_affect = 0.0
	environment.fog_depth_begin = 500.0
	environment.fog_depth_end = 3200.0
	var holder := WorldEnvironment.new()
	holder.environment = environment
	add_child(holder)

	var sun := DirectionalLight3D.new()
	sun.basis = Basis.looking_at(-Mats.TO_SUN, Vector3.UP)
	sun.light_color = Color(1.0, 0.82, 0.6)
	sun.light_energy = 1.1
	# a low sun ahead would white out the ice
	sun.light_specular = 0.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	Bubble.set_light(Mats.TO_SUN, sun.light_color, sky_material.sky_top_color, Mats.HORIZON, sky_material.ground_bottom_color)
	JellyLook.set_light(Mats.TO_SUN, sun.light_color, sky_material.sky_top_color, Mats.HORIZON, sky_material.ground_bottom_color)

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


## Sets the far scenery round a course: clouds above its top, icebergs clear of its mountain.
## The plain new tracks have only their own sea.
func hide_far() -> void:
	_ocean.visible = false
	if is_instance_valid(_clouds):
		_clouds.visible = false


func show_far() -> void:
	_ocean.visible = true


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
