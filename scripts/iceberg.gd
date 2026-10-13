extends Node3D
## A procedurally built iceberg: an irregular polygon extruded into a faceted block of ice with
## a snow cap on top.
##
## The silhouette is a jittered N-gon sampled at three heights — a keel below the waterline, the
## widest ring at the waterline, and a tapered, unevenly-raised top. Triangles are emitted with
## unshared vertices and per-face normals, so it shades hard-edged and low-poly to match the
## rest of the game's look rather than coming out smooth and blobby.
##
## Built at runtime rather than as a @tool, so generated geometry never gets baked into the
## saved scene.

@export_group("Shape")
## Sides of the polygon. Few is craggy, many is rounded.
@export_range(4, 16) var sides: int = 7
@export var radius: float = 12.0
## Per-vertex radius jitter, as a fraction of radius.
@export_range(0.0, 0.9) var radius_jitter: float = 0.35
## Height above the waterline.
@export var height: float = 9.0
## Per-vertex height jitter on the cap, which is what makes the top read as a jagged peak
## rather than a flat lid.
@export_range(0.0, 1.0) var height_jitter: float = 0.45
## How far the keel drops below the waterline. Mostly hidden, but it matters when the camera
## dips under the sea.
@export var depth: float = 6.0
## Top radius as a fraction of the waterline radius.
@export_range(0.05, 1.0) var taper: float = 0.55
@export var random_seed: int = 0

@export_group("Physics")
## Give this berg collision so it can be crashed into and landed on. Distant scenery bergs
## leave this off and are pure visuals.
@export var solid: bool = false

@export_group("Materials")
@export var ice_material: Material
@export var snow_material: Material

func _ready() -> void:
	rebuild()

func rebuild() -> void:
	for c in get_children():
		c.queue_free()

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed

	# Three rings of the same polygon: keel, waterline, cap.
	var keel := PackedVector3Array()
	var waist := PackedVector3Array()
	var crown := PackedVector3Array()
	for i in sides:
		var a: float = TAU * float(i) / float(sides)
		var r: float = radius * (1.0 + rng.randf_range(-radius_jitter, radius_jitter))
		var dir := Vector3(cos(a), 0.0, sin(a))
		waist.append(dir * r)
		# Keel pinches in toward a rough point, so the underwater half tapers like a real berg.
		keel.append(dir * r * rng.randf_range(0.25, 0.55) + Vector3.DOWN * depth)
		var ch: float = height * (1.0 - rng.randf_range(0.0, height_jitter))
		crown.append(dir * r * taper * rng.randf_range(0.8, 1.15) + Vector3.UP * ch)

	var hull := _build_hull(keel, waist, crown)
	hull.name = "Ice"
	if ice_material != null:
		hull.material_override = ice_material
	add_child(hull)

	var cap := _build_cap(crown)
	cap.name = "Cap"
	if snow_material != null:
		cap.material_override = snow_material
	add_child(cap)

	if solid:
		var body := StaticBody3D.new()
		body.name = "Body"
		var shape := CollisionShape3D.new()
		var convex := ConvexPolygonShape3D.new()
		# Convex hull over every ring. A berg isn't strictly convex, but for something you
		# glance off or land on top of, the hull is both accurate enough and far cheaper than
		# a trimesh.
		var pts := PackedVector3Array()
		pts.append_array(keel)
		pts.append_array(waist)
		pts.append_array(crown)
		convex.points = pts
		shape.shape = convex
		body.add_child(shape)
		add_child(body)

## Sides and underside: keel ring -> waterline ring -> crown ring, plus a bottom fan.
func _build_hull(keel: PackedVector3Array, waist: PackedVector3Array, crown: PackedVector3Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = waist.size()
	for i in n:
		var j: int = (i + 1) % n
		# Lower band (keel -> waist).
		_add_quad(st, keel[i], keel[j], waist[j], waist[i])
		# Upper band (waist -> crown).
		_add_quad(st, waist[i], waist[j], crown[j], crown[i])
	# Bottom fan, so the berg is closed when seen from below the water.
	var base := Vector3.ZERO
	for p in keel:
		base += p
	base /= float(n)
	for i in n:
		var j: int = (i + 1) % n
		_add_tri(st, base, keel[j], keel[i])
	return _finish(st)

func _build_cap(crown: PackedVector3Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = crown.size()
	var centre := Vector3.ZERO
	for p in crown:
		centre += p
	centre /= float(n)
	# Lift the centre so the cap peaks instead of sagging into a flat disc.
	centre.y += 1.0
	for i in n:
		var j: int = (i + 1) % n
		_add_tri(st, centre, crown[i], crown[j])
	return _finish(st)

func _finish(st: SurfaceTool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	return mi

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_add_tri(st, a, b, c)
	_add_tri(st, a, c, d)

## Emit one triangle with its own face normal and unshared vertices — that is what gives the
## hard faceted shading.
func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var nrm: Vector3 = (b - a).cross(c - a)
	if nrm.length() < 1e-6:
		return
	nrm = nrm.normalized()
	st.set_normal(nrm)
	st.add_vertex(a)
	st.set_normal(nrm)
	st.add_vertex(b)
	st.set_normal(nrm)
	st.add_vertex(c)
