extends MeshInstance3D
## Keeps the wave plane centred under the camera, so a modest grid always covers the visible
## sea without needing a horizon-sized mesh.
##
## The waves are a function of WORLD position and TIME, so sliding the mesh does not slide the
## water. Snapping the position to whole quads is the important part: without it the sampling
## grid creeps under the crests and the surface shimmers.

@export_group("Ocean")
## Waterline. The course floor's top surface is y = 0, so this is how deep the ice sits.
@export var water_level: float = -2.0
## Must match the PlaneMesh's size / subdivisions, or the crests will crawl.
@export var quad_size: float = 25.0
## Off leaves the plane parked where it was placed, which is handy while authoring.
@export var follow_camera: bool = true

func _process(_delta: float) -> void:
	if not follow_camera:
		global_position.y = water_level
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	global_position = Vector3(
		snappedf(cam.global_position.x, quad_size),
		water_level,
		snappedf(cam.global_position.z, quad_size))
