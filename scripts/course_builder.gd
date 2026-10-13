extends Node3D
## Procedurally builds the icy slide from a list of (length, pitch) segments.
## The course runs toward -Z and descends, with varying grade so speed clearly
## builds on the steep middle and bleeds off on the flat runout.
##
## START must match the penguin's start position in Slide.tscn.

const START := Vector3(0.0, 12.0, 10.0)
const WIDTH := 8.0
const THICK := 1.0
const RAIL_H := 1.4
const RAIL_T := 0.5

# Each entry: x = surface length, y = pitch in degrees. Gentle -> steep -> flat.
const SEGMENTS := [
	Vector2(10.0, 12.0),   # gentle intro
	Vector2(12.0, 28.0),   # steepening
	Vector2(14.0, 41.0),   # steep drop (speed spikes here)
	Vector2(16.0, 20.0),   # sweeping section
	Vector2(24.0, 4.0),    # flat runout (speed bleeds off)
]

func _ready() -> void:
	_build()

func _build() -> void:
	var ice := _mat(Color(0.72, 0.86, 0.95), 0.1, 0.2)
	var rail := _mat(Color(0.20, 0.45, 0.75), 0.5, 0.0)
	var a := START
	for i in SEGMENTS.size():
		var seg: Vector2 = SEGMENTS[i]
		var s: float = seg.x
		var theta: float = deg_to_rad(seg.y)
		var d := Vector3(0.0, -sin(theta), -cos(theta))    # down-slope tangent
		var n := Vector3(0.0, cos(theta), -sin(theta))     # surface normal (points up)
		var x_axis := Vector3(1.0, 0.0, 0.0)
		var z_axis := Vector3(0.0, sin(theta), cos(theta)) # up-slope (= -d)
		var seg_basis := Basis(x_axis, n, z_axis)
		var mid := a + d * (s * 0.5)
		var center := mid - n * (THICK * 0.5)              # box sits below the surface line
		_make_box("Ramp%d" % i, Transform3D(seg_basis, center), Vector3(WIDTH, THICK, s), ice, true)
		# Side rails on top of the surface, one per side.
		for side: float in [-1.0, 1.0]:
			var rc: Vector3 = mid + x_axis * side * (WIDTH * 0.5 - RAIL_T * 0.5) + n * (RAIL_H * 0.5)
			_make_box("Rail%d_%s" % [i, "L" if side < 0.0 else "R"],
				Transform3D(seg_basis, rc), Vector3(RAIL_T, RAIL_H, s), rail, true)
		a += d * s

	# Finish banner (visual only for now).
	var fin := _mat(Color(1.0, 0.82, 0.15), 0.4, 0.0)
	_make_box("Finish", Transform3D(Basis(), a + Vector3(0.0, 1.6, -2.0)),
		Vector3(WIDTH, 3.2, 0.4), fin, false)

	# Big snowy floor under the runout so the penguin lands rather than falling forever.
	var snow := _mat(Color(0.92, 0.95, 1.0), 0.95, 0.0)
	_make_box("SnowFloor", Transform3D(Basis(), Vector3(0.0, a.y - 3.0, a.z - 24.0)),
		Vector3(140.0, 1.0, 180.0), snow, true)

func _make_box(nm: String, xform: Transform3D, size: Vector3, material: StandardMaterial3D, collide: bool) -> void:
	var body := StaticBody3D.new()
	body.name = nm
	body.transform = xform
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = material
	mi.mesh = bm
	body.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		var shp := BoxShape3D.new()
		shp.size = size
		cs.shape = shp
		body.add_child(cs)
	add_child(body)

func _mat(col: Color, rough: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metallic
	return m
