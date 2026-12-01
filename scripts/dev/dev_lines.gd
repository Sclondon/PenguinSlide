extends Node3D
## Lines drawn in the world on the dev page. Each kind is off until it's switched on, and is
## only worked out then: the track's own lines (track.lines()), and its solid shapes. Only
## the ground's direction, under the player, is worked out as you go.

const KINDS := {"centre": "Middle of the track", "best": "Best line", "gates": "Gates", "edges": "Edge types",
	"normal": "Which way the ground faces", "flights": "Launch paths", "shapes": "Collision shapes"}
const COLOURS := {"centre": Color.WHITE, "best": Color(0.2, 1.0, 0.3), "gates": Color(1.0, 0.6, 0.1), "flights": Color(0.3, 1.0, 1.0)}
const EDGE_COLOURS := {"wall": Color(0.2, 0.6, 1.0), "soft": Color(1.0, 0.9, 0.3), "rail": Color(1.0, 0.4, 1.0), "drop": Color(1.0, 0.2, 0.1)}

var dev: Node
var on := {}

var _made := {}
var _ground: MeshInstance3D
var _material: StandardMaterial3D


func _ready() -> void:
	for kind: String in KINDS:
		on[kind] = false
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	set_process(false)


func toggle(kind: String) -> void:
	on[kind] = not on[kind]
	rebuild()


## Shows what's on, making anything that hasn't been made for this track yet.
func rebuild() -> void:
	for kind: String in KINDS:
		if on[kind] and kind != "normal" and not _made.has(kind):
			_made[kind] = _shapes() if kind == "shapes" else _track_lines(kind)
		if _made.has(kind):
			_made[kind].visible = on[kind]
	set_process(on["normal"])
	if _ground != null:
		_ground.visible = on["normal"]


## Before another track is loaded.
func clear() -> void:
	for kind: String in _made:
		_made[kind].free()
	_made.clear()


func _node(mesh: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _track_lines(kind: String) -> Node3D:
	var points := PackedVector3Array()
	var colours := PackedColorArray()
	for line: Dictionary in dev.main.track.lines(kind):
		var along: PackedVector3Array = line["points"]
		var colour: Color = EDGE_COLOURS.get(line.get("kind", ""), COLOURS.get(kind, Color.WHITE))
		for k in range(1, along.size()):
			points.append_array([along[k - 1], along[k]])
			colours.append_array([colour, colour])
	var holder := Node3D.new()
	add_child(holder)
	if not points.is_empty():
		holder.add_child(_node(_lines(points, colours)))
	return holder


func _lines(points: PackedVector3Array, colours: PackedColorArray) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


## Every solid shape of the track, as Godot itself would draw it.
func _shapes() -> Node3D:
	var holder := Node3D.new()
	add_child(holder)
	for shape: CollisionShape3D in dev.main.track.find_children("*", "CollisionShape3D", true, false):
		if shape.shape != null:
			var drawn := _node(shape.shape.get_debug_mesh())
			holder.add_child(drawn)
			drawn.global_transform = shape.global_transform
	return holder


func _process(_delta: float) -> void:
	var r: Dictionary = dev.mine()
	if r.is_empty():
		return
	if _ground == null:
		_ground = _node(null)
		add_child(_ground)
	var foot: Vector3 = r["node"].global_position
	var pink := Color(1.0, 0.3, 0.9)
	var yellow := Color(1.0, 1.0, 0.2)
	_ground.mesh = _lines(PackedVector3Array([foot, foot + r["node"].ground_normal * 3.0, foot, foot + dev.main.race.map.normal(r["at"].piece, r["at"].s, r["at"].lat) * 2.0]),
		PackedColorArray([pink, pink, yellow, yellow]))
