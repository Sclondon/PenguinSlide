extends Node3D
## One course in the world: its data, its map (all the calls a race makes), and its plain
## meshes and collision. README.md beside this file lists the calls.

const TrackData := preload("res://scripts/track/track_data.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const TrackMesh := preload("res://scripts/track/track_mesh.gd")

## How far below the lowest track the plain sea is.
const SEA_BELOW := 14.0

var data: TrackData
var map: TrackMap
var sea_level := 0.0

var _mesh: TrackMesh


## [{id, name, fingerprint, ready}] for every course, in order.
static func courses() -> Array:
	return TrackData.list()


## The id of the first course (empty if there are none).
static func first_course() -> String:
	var all := courses()
	return str(all[0]["id"]) if not all.is_empty() else ""


## Loads and builds a course. False if there isn't one called that.
func build(course_id: String, path := TrackData.PATH) -> bool:
	data = TrackData.load_course(course_id, path)
	if data == null:
		return false
	map = TrackMap.new(data)
	_mesh = TrackMesh.new()
	_mesh.build(map, self)
	sea_level = data.bounds.position.y - SEA_BELOW
	_add_sea()
	return true


## Everything the course covers.
func bounds() -> AABB:
	return data.bounds


## Opens or closes the slip road from the start platform (it starts open).
func set_slip_open(open: bool) -> void:
	if _mesh.slip_gate != null:
		_mesh.slip_gate.set_deferred(&"disabled", open)


func _add_sea() -> void:
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.1, 0.28, 0.42)
	plane.material = material
	sea.mesh = plane
	var middle := data.bounds.get_center()
	sea.position = Vector3(middle.x, sea_level, middle.z)
	add_child(sea)
